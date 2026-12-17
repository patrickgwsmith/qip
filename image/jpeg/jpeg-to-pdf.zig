//! Wrap one JPEG in a one-page PDF without decoding or re-encoding it.
//!
//! PDF readers decode baseline and progressive JPEG themselves through the
//! `DCTDecode` filter, so the JPEG bytes are copied into the image XObject
//! unchanged. The component only reads the JPEG headers:
//!
//! - SOF0, SOF1 or SOF2 for width, height and component count.
//! - JFIF APP0 density for the page size. Without it, one pixel is one point
//!   (72 dpi).
//! - EXIF APP1 orientation, applied with the page transform so phone photos
//!   are upright.
//! - Adobe APP14, so Adobe CMYK JPEGs are not drawn as a negative.
//!
//! Input that is not a JPEG this component can wrap is rejected recoverably;
//! the failure value is the input byte offset of the problem.

const std = @import("std");

const INPUT_CAP: usize = 24 * 1024 * 1024;
const PDF_OVERHEAD_CAP: usize = 4096;
const OUTPUT_CAP: usize = INPUT_CAP + PDF_OVERHEAD_CAP;
const INPUT_CONTENT_TYPE = "image/jpeg";
const OUTPUT_CONTENT_TYPE = "application/pdf";

// PDF 1.4 viewers may reject pages outside 3 to 14400 units on a side.
const PAGE_MIN_MILLI: u64 = 3_000;
const PAGE_MAX_MILLI: u64 = 14_400_000;

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

const OutputError = error{OutputOverflow};

const ColorSpace = enum { gray, rgb, cmyk };

const JpegInfo = struct {
    width: u32,
    height: u32,
    color: ColorSpace,
    adobe: bool,
    orientation: u8,
    // Pixels per inch scaled by 1000, or 0 when the JPEG gives no density.
    x_density_milli: u64,
    y_density_milli: u64,
};

const ScanResult = union(enum) {
    ok: JpegInfo,
    rejected_at: usize,
};

fn readU16BE(input: []const u8, pos: usize) ?u16 {
    if (pos + 2 > input.len) return null;
    return (@as(u16, input[pos]) << 8) | input[pos + 1];
}

fn readU16Endian(input: []const u8, pos: usize, little: bool) ?u16 {
    if (pos + 2 > input.len) return null;
    if (little) return @as(u16, input[pos]) | (@as(u16, input[pos + 1]) << 8);
    return (@as(u16, input[pos]) << 8) | input[pos + 1];
}

fn readU32Endian(input: []const u8, pos: usize, little: bool) ?u32 {
    if (pos + 4 > input.len) return null;
    if (little) {
        return @as(u32, input[pos]) |
            (@as(u32, input[pos + 1]) << 8) |
            (@as(u32, input[pos + 2]) << 16) |
            (@as(u32, input[pos + 3]) << 24);
    }
    return (@as(u32, input[pos]) << 24) |
        (@as(u32, input[pos + 1]) << 16) |
        (@as(u32, input[pos + 2]) << 8) |
        input[pos + 3];
}

/// Returns the EXIF orientation (1 to 8), or 1 when the EXIF data has no
/// usable orientation. Malformed EXIF does not reject the JPEG, because the
/// image data itself is still valid.
fn exifOrientation(payload: []const u8) u8 {
    if (payload.len < 14) return 1;
    if (!std.mem.eql(u8, payload[0..6], "Exif\x00\x00")) return 1;
    const tiff = payload[6..];
    const little = if (std.mem.eql(u8, tiff[0..2], "II"))
        true
    else if (std.mem.eql(u8, tiff[0..2], "MM"))
        false
    else
        return 1;
    if ((readU16Endian(tiff, 2, little) orelse return 1) != 42) return 1;
    const ifd0 = readU32Endian(tiff, 4, little) orelse return 1;
    if (ifd0 > tiff.len) return 1;
    const ifd0_pos: usize = @intCast(ifd0);
    const count = readU16Endian(tiff, ifd0_pos, little) orelse return 1;
    var entry = ifd0_pos + 2;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        if (entry + 12 > tiff.len) return 1;
        const tag = readU16Endian(tiff, entry, little) orelse return 1;
        if (tag == 0x0112) {
            const kind = readU16Endian(tiff, entry + 2, little) orelse return 1;
            if (kind != 3) return 1;
            const value = readU16Endian(tiff, entry + 8, little) orelse return 1;
            if (value < 1 or value > 8) return 1;
            return @intCast(value);
        }
        entry += 12;
    }
    return 1;
}

fn scanJpeg(input: []const u8) ScanResult {
    if (input.len < 4 or input[0] != 0xff or input[1] != 0xd8) return .{ .rejected_at = 0 };

    var info = JpegInfo{
        .width = 0,
        .height = 0,
        .color = .rgb,
        .adobe = false,
        .orientation = 1,
        .x_density_milli = 0,
        .y_density_milli = 0,
    };
    var have_frame = false;
    var have_jfif = false;
    var have_exif = false;
    var pos: usize = 2;

    while (pos < input.len) {
        if (input[pos] != 0xff) return .{ .rejected_at = pos };
        var marker_pos = pos;
        while (marker_pos < input.len and input[marker_pos] == 0xff) marker_pos += 1;
        if (marker_pos >= input.len) return .{ .rejected_at = pos };
        const marker = input[marker_pos];
        pos = marker_pos + 1;

        if ((marker >= 0xd0 and marker <= 0xd7) or marker == 0x01) continue;
        if (marker == 0xd8 or marker == 0xd9) return .{ .rejected_at = marker_pos };

        const len = readU16BE(input, pos) orelse return .{ .rejected_at = pos };
        if (len < 2) return .{ .rejected_at = pos };
        const segment_end = pos + @as(usize, len);
        if (segment_end > input.len) return .{ .rejected_at = pos };
        const payload = input[pos + 2 .. segment_end];

        if (marker == 0xda) {
            if (!have_frame) return .{ .rejected_at = marker_pos };
            return .{ .ok = info };
        }

        switch (marker) {
            // Baseline, extended sequential and progressive Huffman frames.
            0xc0, 0xc1, 0xc2 => {
                if (have_frame) return .{ .rejected_at = marker_pos };
                if (payload.len < 6) return .{ .rejected_at = pos };
                // PDF DCTDecode accepts only 8-bit samples.
                if (payload[0] != 8) return .{ .rejected_at = pos + 2 };
                const height = readU16BE(payload, 1).?;
                const width = readU16BE(payload, 3).?;
                // Height 0 means a DNL marker gives it later; PDF needs it here.
                if (height == 0) return .{ .rejected_at = pos + 3 };
                if (width == 0) return .{ .rejected_at = pos + 5 };
                info.height = height;
                info.width = width;
                info.color = switch (payload[5]) {
                    1 => .gray,
                    3 => .rgb,
                    4 => .cmyk,
                    else => return .{ .rejected_at = pos + 7 },
                };
                have_frame = true;
            },
            // Lossless, hierarchical and arithmetic-coded frames.
            0xc3, 0xc5, 0xc6, 0xc7, 0xc9, 0xca, 0xcb, 0xcd, 0xce, 0xcf => {
                return .{ .rejected_at = marker_pos };
            },
            0xe0 => {
                if (!have_jfif and payload.len >= 12 and std.mem.eql(u8, payload[0..5], "JFIF\x00")) {
                    have_jfif = true;
                    const units = payload[7];
                    const xd: u64 = readU16BE(payload, 8).?;
                    const yd: u64 = readU16BE(payload, 10).?;
                    if (xd != 0 and yd != 0) {
                        if (units == 1) {
                            info.x_density_milli = xd * 1000;
                            info.y_density_milli = yd * 1000;
                        } else if (units == 2) {
                            // Dots per centimetre: 2.54 cm per inch.
                            info.x_density_milli = xd * 2540;
                            info.y_density_milli = yd * 2540;
                        }
                    }
                }
            },
            0xe1 => {
                if (!have_exif and payload.len >= 6 and std.mem.eql(u8, payload[0..6], "Exif\x00\x00")) {
                    have_exif = true;
                    info.orientation = exifOrientation(payload);
                }
            },
            0xee => {
                if (payload.len >= 5 and std.mem.eql(u8, payload[0..5], "Adobe")) info.adobe = true;
            },
            else => {},
        }
        pos = segment_end;
    }
    return .{ .rejected_at = input.len };
}

fn append(output: []u8, offset: *usize, bytes: []const u8) OutputError!void {
    if (offset.* + bytes.len > output.len) return error.OutputOverflow;
    @memcpy(output[offset.* .. offset.* + bytes.len], bytes);
    offset.* += bytes.len;
}

fn appendDecimal(output: []u8, offset: *usize, value: u64) OutputError!void {
    var digits: [20]u8 = undefined;
    var n = value;
    var count: usize = 0;
    while (true) {
        digits[digits.len - 1 - count] = @intCast('0' + n % 10);
        count += 1;
        n /= 10;
        if (n == 0) break;
    }
    try append(output, offset, digits[digits.len - count ..]);
}

fn appendPaddedDecimal(output: []u8, offset: *usize, value: u64, width: usize) OutputError!void {
    var digits: [20]u8 = undefined;
    if (width > digits.len) return error.OutputOverflow;
    var n = value;
    var i: usize = 0;
    while (i < width) : (i += 1) {
        digits[width - 1 - i] = @intCast('0' + n % 10);
        n /= 10;
    }
    if (n != 0) return error.OutputOverflow;
    try append(output, offset, digits[0..width]);
}

/// Writes a value given in thousandths as a PDF real, such as `612` or `-0.5`.
fn appendMilli(output: []u8, offset: *usize, value: i64) OutputError!void {
    if (value < 0) try append(output, offset, "-");
    const magnitude: u64 = @abs(value);
    try appendDecimal(output, offset, magnitude / 1000);
    var fraction = magnitude % 1000;
    if (fraction == 0) return;
    var width: usize = 3;
    while (fraction % 10 == 0) {
        fraction /= 10;
        width -= 1;
    }
    try append(output, offset, ".");
    try appendPaddedDecimal(output, offset, fraction, width);
}

/// Page size in thousandths of a point for one image axis.
fn axisMilli(pixels: u32, density_milli: u64) u64 {
    const px: u64 = pixels;
    if (density_milli == 0) return px * 1000;
    // points = pixels * 72 / dpi; scaled by 1000 and rounded to nearest.
    return (px * 72_000_000 + density_milli / 2) / density_milli;
}

const PageSize = struct { width: u64, height: u64 };

fn pageSize(info: JpegInfo) PageSize {
    var w = axisMilli(info.width, info.x_density_milli);
    var h = axisMilli(info.height, info.y_density_milli);
    if (w == 0) w = 1;
    if (h == 0) h = 1;
    const largest = @max(w, h);
    if (largest > PAGE_MAX_MILLI) {
        w = @max(1, (w * PAGE_MAX_MILLI + largest / 2) / largest);
        h = @max(1, (h * PAGE_MAX_MILLI + largest / 2) / largest);
    }
    const smallest = @min(w, h);
    if (smallest < PAGE_MIN_MILLI) {
        // Scaling up the short side cannot push the long side past the
        // maximum unless the aspect ratio exceeds 4800:1; clamp it anyway.
        w = @min(PAGE_MAX_MILLI, (w * PAGE_MIN_MILLI + smallest / 2) / smallest);
        h = @min(PAGE_MAX_MILLI, (h * PAGE_MIN_MILLI + smallest / 2) / smallest);
    }
    // EXIF orientations 5 to 8 turn the image a quarter turn.
    if (info.orientation >= 5) return .{ .width = h, .height = w };
    return .{ .width = w, .height = h };
}

/// The `cm` matrix that maps the image unit square onto the page, upright.
fn imageMatrix(orientation: u8, page: PageSize) [6]i64 {
    const w: i64 = @intCast(page.width);
    const h: i64 = @intCast(page.height);
    return switch (orientation) {
        2 => .{ -w, 0, 0, h, w, 0 },
        3 => .{ -w, 0, 0, -h, w, h },
        4 => .{ w, 0, 0, -h, 0, h },
        5 => .{ 0, -h, -w, 0, w, h },
        6 => .{ 0, -h, w, 0, 0, h },
        7 => .{ 0, h, w, 0, 0, 0 },
        8 => .{ 0, h, -w, 0, w, 0 },
        else => .{ w, 0, 0, h, 0, 0 },
    };
}

fn writePdf(jpeg: []const u8, info: JpegInfo, output: []u8) OutputError!usize {
    const page = pageSize(info);
    var offsets: [6]usize = undefined;
    var out: usize = 0;

    try append(output, &out, "%PDF-1.4\n%\xE2\xE3\xCF\xD3\n");

    offsets[1] = out;
    try append(output, &out, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");

    offsets[2] = out;
    try append(output, &out, "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n");

    offsets[3] = out;
    try append(output, &out, "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ");
    try appendMilli(output, &out, @intCast(page.width));
    try append(output, &out, " ");
    try appendMilli(output, &out, @intCast(page.height));
    try append(output, &out, "] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>\nendobj\n");

    offsets[4] = out;
    try append(output, &out, "4 0 obj\n<< /Type /XObject /Subtype /Image /Width ");
    try appendDecimal(output, &out, info.width);
    try append(output, &out, " /Height ");
    try appendDecimal(output, &out, info.height);
    try append(output, &out, switch (info.color) {
        .gray => " /ColorSpace /DeviceGray",
        .rgb => " /ColorSpace /DeviceRGB",
        .cmyk => " /ColorSpace /DeviceCMYK",
    });
    // Adobe applications write CMYK JPEGs with inverted samples.
    if (info.color == .cmyk and info.adobe) try append(output, &out, " /Decode [1 0 1 0 1 0 1 0]");
    try append(output, &out, " /BitsPerComponent 8 /Filter /DCTDecode /Length ");
    try appendDecimal(output, &out, jpeg.len);
    try append(output, &out, " >>\nstream\n");
    try append(output, &out, jpeg);
    try append(output, &out, "\nendstream\nendobj\n");

    var content_buf: [256]u8 = undefined;
    var content_len: usize = 0;
    try append(&content_buf, &content_len, "q ");
    const matrix = imageMatrix(info.orientation, page);
    for (matrix) |value| {
        try appendMilli(&content_buf, &content_len, value);
        try append(&content_buf, &content_len, " ");
    }
    try append(&content_buf, &content_len, "cm /Im0 Do Q\n");

    offsets[5] = out;
    try append(output, &out, "5 0 obj\n<< /Length ");
    try appendDecimal(output, &out, content_len);
    try append(output, &out, " >>\nstream\n");
    try append(output, &out, content_buf[0..content_len]);
    try append(output, &out, "endstream\nendobj\n");

    const xref = out;
    try append(output, &out, "xref\n0 6\n0000000000 65535 f \n");
    var i: usize = 1;
    while (i < offsets.len) : (i += 1) {
        try appendPaddedDecimal(output, &out, offsets[i], 10);
        try append(output, &out, " 00000 n \n");
    }
    try append(output, &out, "trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n");
    try appendDecimal(output, &out, xref);
    try append(output, &out, "\n%%EOF\n");
    return out;
}

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();
    const jpeg = input_buf[0..@as(usize, @intCast(input_size))];
    switch (scanJpeg(jpeg)) {
        .rejected_at => |offset| return .{
            .output_size_or_failure = @intCast(offset),
            .output_ptr = 0,
            .failed = 1,
        },
        .ok => |info| {
            // The fixed PDF overhead fits in PDF_OVERHEAD_CAP, so overflow
            // here is a bug rather than a property of the input.
            const size = writePdf(jpeg, info, output_buf[0..]) catch @trap();
            return .{
                .output_size_or_failure = @intCast(size),
                .output_ptr = @intFromPtr(&output_buf),
                .failed = 0,
            };
        },
    }
}

export fn input_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(&input_buf)));
}

export fn input_bytes_cap() u32 {
    return @as(u32, @intCast(INPUT_CAP));
}

export fn output_bytes_cap() u32 {
    return @as(u32, @intCast(OUTPUT_CAP));
}

export fn input_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr)));
}

export fn input_content_type_size() u32 {
    return @as(u32, @intCast(INPUT_CONTENT_TYPE.len));
}

export fn output_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr)));
}

export fn output_content_type_size() u32 {
    return @as(u32, @intCast(OUTPUT_CONTENT_TYPE.len));
}

export fn failure_modes_per_input_offset() u32 {
    return 1;
}

export fn render(input_size: u32) RenderResult {
    const outcome = renderOutcome(input_size);
    return .{
        .output_size_or_failure = outcome.output_size_or_failure,
        .output_ptr = if (outcome.failed == 1) 0 else @intCast(outcome.output_ptr),
        .failed = outcome.failed,
    };
}

const testing = std.testing;

fn tinyJpeg(comptime components: u8, comptime app: []const u8) []const u8 {
    return &[_]u8{ 0xff, 0xd8 } ++ app ++ [_]u8{
        0xff, 0xc0, 0x00, 0x0b, 0x08, 0x00, 0x10, 0x00, 0x20, components, 0x01, 0x11, 0x00,
        0xff, 0xda, 0x00, 0x02, 0x12, 0x34, 0xff, 0xd9,
    };
}

fn renderBytes(input: []const u8) RenderOutcome {
    @memcpy(input_buf[0..input.len], input);
    return renderOutcome(@intCast(input.len));
}

test "wraps a baseline jpeg at 72 dpi" {
    const outcome = renderBytes(tinyJpeg(3, ""));
    try testing.expectEqual(@as(u1, 0), outcome.failed);
    const pdf = output_buf[0..outcome.output_size_or_failure];
    try testing.expect(std.mem.startsWith(u8, pdf, "%PDF-1.4\n"));
    try testing.expect(std.mem.endsWith(u8, pdf, "%%EOF\n"));
    try testing.expect(std.mem.indexOf(u8, pdf, "/MediaBox [0 0 32 16]") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "/Width 32 /Height 16 /ColorSpace /DeviceRGB") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "q 32 0 0 16 0 0 cm /Im0 Do Q") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, tinyJpeg(3, "")) != null);
}

test "xref offsets point at objects" {
    const outcome = renderBytes(tinyJpeg(1, ""));
    const pdf = output_buf[0..outcome.output_size_or_failure];
    const startxref = std.mem.lastIndexOf(u8, pdf, "startxref\n").? + "startxref\n".len;
    const xref_end = std.mem.indexOfScalarPos(u8, pdf, startxref, '\n').?;
    const xref = try std.fmt.parseInt(usize, pdf[startxref..xref_end], 10);
    try testing.expect(std.mem.startsWith(u8, pdf[xref..], "xref\n0 6\n"));
    var line = xref + "xref\n0 6\n".len + 20;
    var object: usize = 1;
    while (object < 6) : (object += 1) {
        const offset = try std.fmt.parseInt(usize, pdf[line .. line + 10], 10);
        var expected: [16]u8 = undefined;
        const header = try std.fmt.bufPrint(&expected, "{d} 0 obj\n", .{object});
        try testing.expect(std.mem.startsWith(u8, pdf[offset..], header));
        line += 20;
    }
}

test "uses jfif density for page size" {
    // 300 dpi: 32 px is 7.68 pt, 16 px is 3.84 pt.
    const jfif = [_]u8{ 0xff, 0xe0, 0x00, 0x10, 'J', 'F', 'I', 'F', 0x00, 0x01, 0x02, 0x01, 0x01, 0x2c, 0x01, 0x2c, 0x00, 0x00 };
    const outcome = renderBytes(tinyJpeg(3, &jfif));
    const pdf = output_buf[0..outcome.output_size_or_failure];
    try testing.expect(std.mem.indexOf(u8, pdf, "/MediaBox [0 0 7.68 3.84]") != null);
}

test "applies exif orientation 6" {
    const exif = [_]u8{
        0xff, 0xe1, 0x00, 0x22, 'E',  'x',  'i',  'f',  0x00, 0x00,
        'M',  'M',  0x00, 0x2a, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01,
        0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    const outcome = renderBytes(tinyJpeg(3, &exif));
    try testing.expectEqual(@as(u1, 0), outcome.failed);
    const pdf = output_buf[0..outcome.output_size_or_failure];
    try testing.expect(std.mem.indexOf(u8, pdf, "/MediaBox [0 0 16 32]") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "q 0 -32 16 0 0 32 cm") != null);
}

test "inverts adobe cmyk" {
    const adobe = [_]u8{ 0xff, 0xee, 0x00, 0x0e, 'A', 'd', 'o', 'b', 'e', 0x00, 0x64, 0x00, 0x00, 0x00, 0x00, 0x02 };
    const outcome = renderBytes(tinyJpeg(4, &adobe));
    const pdf = output_buf[0..outcome.output_size_or_failure];
    try testing.expect(std.mem.indexOf(u8, pdf, "/ColorSpace /DeviceCMYK /Decode [1 0 1 0 1 0 1 0]") != null);
}

test "rejects non-jpeg input at offset 0" {
    const outcome = renderBytes("%PDF-1.4");
    try testing.expectEqual(@as(u1, 1), outcome.failed);
    try testing.expectEqual(@as(u32, 0), outcome.output_size_or_failure);
}

test "rejects 12-bit precision" {
    const source = comptime tinyJpeg(3, "");
    var jpeg: [source.len]u8 = undefined;
    @memcpy(&jpeg, source);
    jpeg[6] = 12;
    const outcome = renderBytes(&jpeg);
    try testing.expectEqual(@as(u1, 1), outcome.failed);
    try testing.expectEqual(@as(u32, 6), outcome.output_size_or_failure);
}

test "rejects scan before frame" {
    const outcome = renderBytes(&[_]u8{ 0xff, 0xd8, 0xff, 0xda, 0x00, 0x02, 0xff, 0xd9 });
    try testing.expectEqual(@as(u1, 1), outcome.failed);
    try testing.expectEqual(@as(u32, 3), outcome.output_size_or_failure);
}

test "recovers after a rejection" {
    _ = renderBytes("nope");
    const outcome = renderBytes(tinyJpeg(3, ""));
    try testing.expectEqual(@as(u1, 0), outcome.failed);
}

test "formats thousandths" {
    var buf: [32]u8 = undefined;
    var n: usize = 0;
    try appendMilli(&buf, &n, -7_680);
    try append(&buf, &n, " ");
    try appendMilli(&buf, &n, 3_005);
    try append(&buf, &n, " ");
    try appendMilli(&buf, &n, 612_000);
    try testing.expectEqualStrings("-7.68 3.005 612", buf[0..n]);
}

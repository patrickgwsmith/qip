//! # SVG to PDF with Caller-Supplied Fonts
//!
//! Converts a strict SVG vector subset and its `font/ttf` (or TrueType-outline
//! `font/otf`) font parts into a single-page PDF/A-2b document. It writes PDF
//! vector paths and text operators, never rasterizing SVG input. PDF/A-2b
//! retains native PDF transparency and requires a PDF 1.7 header.
//!
//! Unlike `svg-to-pdf-inter-font.wasm`, this component embeds no font data in
//! the Wasm module itself. Its input is `multipart/related`: the root part is
//! `image/svg+xml`, and each later part is a raw static TrueType SFNT font
//! (`font/ttf` or `font/otf`). Every font face actually used by `<text>` is
//! embedded completely as a PDF CIDFontType2 with `/ToUnicode` mappings so text
//! stays selectable, searchable, and independent of host-installed fonts.
//!
//! Colour is explicit sRGB, not PDF `DeviceRGB`: the component embeds the ICC
//! sRGB v2 profile from the International Color Consortium (`sRGB2014.icc`,
//! SHA-256 `384b832de3412066743b52a75ee906b6fb9fb8d9e09e936fc2c43223815c6e0a`)
//! as both its paint colour space and its PDF/A-2b output intent.
//!
//! Input:
//! `multipart/related;type="image/svg+xml";boundary=uuid-00000000-0000-0000-0000-000000000000`
//! Output: `application/pdf`.
//!
//! ```sh
//! qip run -i doc.svg \
//!   -F 'regular=@fixtures/inter-4.1/ttf/InterDisplay-Regular.ttf;type=font/ttf' \
//!   -F 'bold=@fixtures/inter-4.1/ttf/InterDisplay-Bold.ttf;type=font/ttf' \
//!   -o doc.pdf -- \
//!   image/svg+xml/svg-to-pdf-with-fonts.wasm
//! ```

const std = @import("std");
const ttf = @import("ttf");
const SRGB_ICC = @embedFile("sRGB2014.icc");

const INPUT_CAP: usize = 16 * 1024 * 1024;
const OUTPUT_CAP: usize = 16 * 1024 * 1024;
const CONTENT_CAP: usize = 1024 * 1024;
const CMAP_CAP: usize = 128 * 1024;
const MAX_FONTS: usize = 32;
const MAX_NAME_BYTES: usize = 128;
const MAX_ATTRIBUTES: usize = 24;
const MAX_GLYPHS: usize = 8192;
const MAX_GROUP_DEPTH: usize = 32;
const MAX_GRADIENTS: usize = 32;
const MAX_SVG_GRADIENT_STOPS: usize = 16;
const MAX_GRADIENT_STOPS: usize = MAX_SVG_GRADIENT_STOPS + 2;
const MAX_FORMS: usize = 32;
const MAX_OPACITY_STATES: usize = 64;
const MAX_PDF_OBJECTS: usize = 512;

const RELATED_PREFIX = "multipart/related;type=\"image/svg+xml\";boundary=";
const DEFAULT_BOUNDARY = "uuid-00000000-0000-0000-0000-000000000000";
const OUTPUT_CONTENT_TYPE = "application/pdf";

const METADATA_OBJECT: usize = 5;
const SRGB_ICC_OBJECT: usize = 6;
const FIRST_DYNAMIC_OBJECT: usize = 7;
const XMP_METADATA =
    "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n" ++
    "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\" x:xmptk=\"QIP\">\n" ++
    "<rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n" ++
    "<rdf:Description rdf:about=\"\" xmlns:pdfaid=\"http://www.aiim.org/pdfa/ns/id/\" pdfaid:part=\"2\" pdfaid:conformance=\"B\"/>\n" ++
    "<rdf:Description rdf:about=\"\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:format>application/pdf</dc:format></rdf:Description>\n" ++
    "</rdf:RDF>\n</x:xmpmeta>\n<?xpacket end=\"w\"?>";

const Error = error{
    InvalidMultipart,
    InvalidFont,
    UnsupportedFont,
    InvalidSvg,
    UnsupportedSvg,
    OutputOverflow,
    TooManyGlyphs,
};

const Attr = struct { name: []const u8, value: []const u8 };
const Tag = struct {
    name: []const u8,
    closing: bool,
    self_closing: bool,
    attrs: [MAX_ATTRIBUTES]Attr = undefined,
    attr_count: usize = 0,

    fn value(self: *const Tag, name: []const u8) Error!?[]const u8 {
        var result: ?[]const u8 = null;
        for (self.attrs[0..self.attr_count]) |attribute| {
            if (std.mem.eql(u8, attribute.name, name)) {
                if (result != null) return error.InvalidSvg;
                result = attribute.value;
            }
        }
        return result;
    }
};

const Color = struct { red: f32, green: f32, blue: f32 };
const Paint = union(enum) { none, color: Color, gradient: usize };
const TextAnchor = enum { start, middle, end };
const FontStyle = enum { normal, italic, oblique };
const LineCap = enum(u8) { butt = 0, round = 1, square = 2 };
const LineJoin = enum(u8) { miter = 0, round = 1, bevel = 2 };
const Style = struct {
    fill: Paint = .{ .color = .{ .red = 0, .green = 0, .blue = 0 } },
    stroke: Paint = .none,
    stroke_width: f32 = 1,
    stroke_linecap: LineCap = .butt,
    stroke_linejoin: LineJoin = .miter,
    fill_opacity: f32 = 1,
    stroke_opacity: f32 = 1,
    font_family: ?[]const u8 = null,
    font_weight: u16 = 400,
    font_style: FontStyle = .normal,
    font_size: ?f32 = null,
    text_anchor: TextAnchor = .start,
};

const GradientKind = enum { linear, radial };
const GradientStop = struct { offset: f32, color: Color };
const Gradient = struct {
    id: []const u8,
    kind: GradientKind,
    x1: f32 = 0,
    y1: f32 = 0,
    x2: f32 = 0,
    y2: f32 = 0,
    radius: f32 = 0,
    stops: [MAX_GRADIENT_STOPS]GradientStop = undefined,
    stop_count: usize = 0,
    used: bool = false,
};

const Mat = struct { a: f32 = 1, b: f32 = 0, c: f32 = 0, d: f32 = 1, e: f32 = 0, f: f32 = 0 };
const Context = struct {
    style: Style,
    is_group: bool,
    form_index: ?usize = null,
    transform: Mat = .{},
    opacity: f32 = 1,
};

const Form = struct { scratch_start: usize, offset: usize = 0, size: usize = 0 };
const OpacityState = struct { fill: f32, stroke: f32 };
const GlyphMapping = struct { face_index: u8, glyph_id: u16, codepoint: u32 };
const Page = struct { width: f32, height: f32 };

const ShortName = struct {
    buf: [MAX_NAME_BYTES]u8 = undefined,
    len: usize = 0,

    fn slice(self: *const ShortName) []const u8 {
        return self.buf[0..self.len];
    }
};

const LoadedFont = struct {
    bytes: []const u8,
    font: ttf.Font,
    family_name: ShortName = .{},
    typo_family_name: ShortName = .{},
    ps_name: ShortName = .{},
    pdf_name: ShortName = .{},
    weight: u16 = 400,
    style: FontStyle = .normal,
    italic_angle: f32 = 0,
    pdf_flags: u32 = 32,
    bbox_xmin: i32 = -200,
    bbox_ymin: i32 = -500,
    bbox_xmax: i32 = 1500,
    bbox_ymax: i32 = 1200,
    ascent: i32 = 800,
    descent: i32 = -200,
    cap_height: i32 = 700,
    stem_v: i32 = 80,

    fn primaryFamily(self: *const LoadedFont) []const u8 {
        if (self.typo_family_name.len != 0) return self.typo_family_name.slice();
        return self.family_name.slice();
    }
};

// The boundary UUID slot is writable through input_content_type_ptr so hosts
// may replace it before each render call.
var input_content_type = (RELATED_PREFIX ++ DEFAULT_BOUNDARY).*;
var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;
var content_buf: [CONTENT_CAP]u8 = undefined;
var form_content_buf: [CONTENT_CAP]u8 = undefined;
var form_scratch_buf: [CONTENT_CAP]u8 = undefined;
var cmap_buf: [CMAP_CAP]u8 = undefined;

var loaded_fonts: [MAX_FONTS]LoadedFont = undefined;
var loaded_font_count: usize = 0;
var face_used: [MAX_FONTS]bool = .{false} ** MAX_FONTS;
var glyph_mappings: [MAX_GLYPHS]GlyphMapping = undefined;
var glyph_mapping_count: usize = 0;
var gradients: [MAX_GRADIENTS]Gradient = undefined;
var gradient_count: usize = 0;
var forms: [MAX_FORMS]Form = undefined;
var form_writers: [MAX_FORMS]Writer = undefined;
var form_count: usize = 0;
var form_content_size: usize = 0;
var opacity_states: [MAX_OPACITY_STATES]OpacityState = undefined;
var opacity_state_count: usize = 0;

const Writer = struct {
    bytes: []u8,
    index: usize = 0,

    fn write(self: *Writer, value: []const u8) Error!void {
        if (value.len > self.bytes.len - self.index) return error.OutputOverflow;
        @memcpy(self.bytes[self.index..][0..value.len], value);
        self.index += value.len;
    }

    fn byte(self: *Writer, value: u8) Error!void {
        if (self.index == self.bytes.len) return error.OutputOverflow;
        self.bytes[self.index] = value;
        self.index += 1;
    }

    fn uint(self: *Writer, value: u64) Error!void {
        var digits: [20]u8 = undefined;
        var start: usize = digits.len;
        var remaining = value;
        while (true) {
            start -= 1;
            digits[start] = '0' + @as(u8, @intCast(remaining % 10));
            remaining /= 10;
            if (remaining == 0) break;
        }
        try self.write(digits[start..]);
    }

    fn integer(self: *Writer, value: anytype) Error!void {
        const T = @TypeOf(value);
        const info = @typeInfo(T);
        if (info == .int and info.int.signedness == .signed) {
            const signed_val: i64 = @intCast(value);
            if (signed_val < 0) {
                try self.byte('-');
                const magnitude: u64 = @as(u64, @intCast(-(signed_val + 1))) + 1;
                try self.uint(magnitude);
            } else {
                try self.uint(@intCast(signed_val));
            }
        } else {
            try self.uint(@intCast(value));
        }
    }

    fn padded10(self: *Writer, value: usize) Error!void {
        if (value > 9_999_999_999) return error.OutputOverflow;
        var digits: [10]u8 = .{'0'} ** 10;
        var remaining = value;
        var pos: usize = 10;
        while (pos > 0) {
            pos -= 1;
            digits[pos] = '0' + @as(u8, @intCast(remaining % 10));
            remaining /= 10;
        }
        try self.write(&digits);
    }

    fn float(self: *Writer, value: f32) Error!void {
        if (!std.math.isFinite(value)) return error.InvalidSvg;
        const scaled_f = @round(@as(f64, value) * 1000.0);
        if (scaled_f > 9e15 or scaled_f < -9e15) return error.InvalidSvg;
        const scaled: i64 = @intFromFloat(scaled_f);
        if (scaled < 0) try self.byte('-');
        const abs_scaled: u64 = if (scaled < 0) @intCast(-scaled) else @intCast(scaled);
        const whole = abs_scaled / 1000;
        const frac = abs_scaled % 1000;
        try self.uint(whole);
        try self.byte('.');
        try self.byte('0' + @as(u8, @intCast((frac / 100) % 10)));
        try self.byte('0' + @as(u8, @intCast((frac / 10) % 10)));
        try self.byte('0' + @as(u8, @intCast(frac % 10)));
    }

    fn hex16(self: *Writer, value: u16) Error!void {
        const digits = "0123456789ABCDEF";
        try self.byte(digits[(value >> 12) & 0xf]);
        try self.byte(digits[(value >> 8) & 0xf]);
        try self.byte(digits[(value >> 4) & 0xf]);
        try self.byte(digits[value & 0xf]);
    }
};

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_bytes_cap() u32 {
    return @intCast(OUTPUT_CAP);
}

export fn failure_modes_per_input_offset() u32 {
    return 0;
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(&input_content_type));
}

export fn input_content_type_size() u32 {
    return input_content_type.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

export fn render(input_size_u32: u32) packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
} {
    const input_size: usize = input_size_u32;
    if (input_size > input_buf.len) @trap();
    const output_size = renderMultipart(input_buf[0..input_size], &output_buf) catch {
        return .{ .output_size_or_failure = 0, .output_ptr = 0, .failed = 1 };
    };
    return .{
        .output_size_or_failure = @intCast(output_size),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

// ---------------------------------------------------------------------------
// Multipart/related parsing

fn readBoundary(out: *[DEFAULT_BOUNDARY.len]u8) ?[]const u8 {
    // Volatile loads: the host may replace the boundary UUID before render.
    const slot = input_content_type[RELATED_PREFIX.len..];
    for (slot, 0..) |*byte, i| out[i] = @as(*volatile u8, @ptrCast(byte)).*;
    if (!std.mem.startsWith(u8, out, "uuid-")) return null;
    for (out[5..], 0..) |byte, i| {
        if (i == 8 or i == 13 or i == 18 or i == 23) {
            if (byte != '-') return null;
        } else if (!((byte >= '0' and byte <= '9') or (byte >= 'a' and byte <= 'f'))) return null;
    }
    return out;
}

const PartKind = enum { svg, font };

fn parsePartHeaders(headers: []const u8, is_root: bool) Error!PartKind {
    var content_types: usize = 0;
    var kind: ?PartKind = null;
    var start: usize = 0;
    while (start <= headers.len) {
        const line_end = std.mem.indexOfPos(u8, headers, start, "\r\n") orelse headers.len;
        const line = headers[start..line_end];
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.InvalidMultipart;
        const name = std.mem.trim(u8, line[0..colon], " \t");
        if (name.len == 0) return error.InvalidMultipart;
        if (std.ascii.eqlIgnoreCase(name, "content-transfer-encoding")) return error.InvalidMultipart;
        if (std.ascii.eqlIgnoreCase(name, "content-type")) {
            content_types += 1;
            const raw_value = line[colon + 1 ..];
            const semi = std.mem.indexOfScalar(u8, raw_value, ';') orelse raw_value.len;
            const media = std.mem.trim(u8, raw_value[0..semi], " \t");
            if (is_root) {
                if (!std.ascii.eqlIgnoreCase(media, "image/svg+xml")) return error.InvalidMultipart;
                kind = .svg;
            } else {
                if (std.ascii.eqlIgnoreCase(media, "font/ttf") or std.ascii.eqlIgnoreCase(media, "font/otf")) {
                    kind = .font;
                } else {
                    return error.InvalidMultipart;
                }
            }
        }
        if (line_end == headers.len) break;
        start = line_end + 2;
    }
    if (content_types != 1) return error.InvalidMultipart;
    return kind orelse error.InvalidMultipart;
}

const ParsedMultipart = struct {
    svg: []const u8,
    font_parts: [MAX_FONTS][]const u8 = undefined,
    font_part_count: usize = 0,
};

fn parseMultipart(input: []const u8) Error!ParsedMultipart {
    var boundary_buf: [DEFAULT_BOUNDARY.len]u8 = undefined;
    const boundary = readBoundary(&boundary_buf) orelse return error.InvalidMultipart;

    var opening: [2 + DEFAULT_BOUNDARY.len + 2]u8 = undefined;
    opening[0..2].* = "--".*;
    @memcpy(opening[2..][0..boundary.len], boundary);
    opening[opening.len - 2 ..][0..2].* = "\r\n".*;

    var marker: [4 + DEFAULT_BOUNDARY.len]u8 = undefined;
    marker[0..4].* = "\r\n--".*;
    @memcpy(marker[4..], boundary);

    if (!std.mem.startsWith(u8, input, &opening)) return error.InvalidMultipart;

    var result = ParsedMultipart{ .svg = "" };
    var part_index: usize = 0;
    var cursor: usize = opening.len;
    while (true) {
        if (part_index > MAX_FONTS) return error.InvalidMultipart;
        const header_end = std.mem.indexOfPos(u8, input, cursor, "\r\n\r\n") orelse return error.InvalidMultipart;
        const kind = try parsePartHeaders(input[cursor..header_end], part_index == 0);
        const body_start = header_end + 4;

        var search = body_start;
        const body_end = while (std.mem.indexOfPos(u8, input, search, &marker)) |at| {
            const after = at + marker.len;
            if (after + 2 <= input.len and
                (std.mem.eql(u8, input[after..][0..2], "\r\n") or
                    std.mem.eql(u8, input[after..][0..2], "--")))
            {
                break at;
            }
            search = at + 1;
        } else return error.InvalidMultipart;

        const body = input[body_start..body_end];
        switch (kind) {
            .svg => result.svg = body,
            .font => {
                if (result.font_part_count >= MAX_FONTS) return error.InvalidMultipart;
                result.font_parts[result.font_part_count] = body;
                result.font_part_count += 1;
            },
        }
        part_index += 1;

        cursor = body_end + marker.len;
        const closing = std.mem.eql(u8, input[cursor..][0..2], "--");
        cursor += 2;
        if (!closing) continue;

        const rest = input[cursor..];
        if (!(rest.len == 0 or std.mem.eql(u8, rest, "\r\n"))) return error.InvalidMultipart;
        break;
    }

    if (part_index == 0) return error.InvalidMultipart;
    if (!std.unicode.utf8ValidateSlice(result.svg)) return error.InvalidSvg;
    return result;
}

// ---------------------------------------------------------------------------
// SFNT font loading & metadata extraction

fn sfntBeU16(bytes: []const u8, offset: usize) Error!u16 {
    if (offset > bytes.len or 2 > bytes.len - offset) return error.InvalidFont;
    return std.mem.readInt(u16, bytes[offset..][0..2], .big);
}

fn sfntBeI16(bytes: []const u8, offset: usize) Error!i16 {
    return @bitCast(try sfntBeU16(bytes, offset));
}

fn sfntBeU32(bytes: []const u8, offset: usize) Error!u32 {
    if (offset > bytes.len or 4 > bytes.len - offset) return error.InvalidFont;
    return std.mem.readInt(u32, bytes[offset..][0..4], .big);
}

fn sfntBeI32(bytes: []const u8, offset: usize) Error!i32 {
    return @bitCast(try sfntBeU32(bytes, offset));
}

fn findSfntTable(bytes: []const u8, tag: *const [4]u8) Error!?[]const u8 {
    if (bytes.len < 12) return error.InvalidFont;
    const count = try sfntBeU16(bytes, 4);
    if (12 + @as(usize, count) * 16 > bytes.len) return error.InvalidFont;
    var index: usize = 0;
    while (index < count) : (index += 1) {
        const record = 12 + index * 16;
        if (!std.mem.eql(u8, bytes[record..][0..4], tag)) continue;
        const offset: usize = @intCast(try sfntBeU32(bytes, record + 8));
        const length: usize = @intCast(try sfntBeU32(bytes, record + 12));
        if (offset > bytes.len or length > bytes.len - offset) return error.InvalidFont;
        return bytes[offset..][0..length];
    }
    return null;
}

fn scaleTo1000(value: i32, units_per_em: u16) i32 {
    const upm: f64 = @floatFromInt(units_per_em);
    return @intFromFloat(@round(@as(f64, @floatFromInt(value)) * 1000.0 / upm));
}

fn decodeNameRecord(raw: []const u8, is_utf16: bool, dst: *[MAX_NAME_BYTES]u8) usize {
    var out_len: usize = 0;
    if (is_utf16) {
        var i: usize = 0;
        while (i + 1 < raw.len) : (i += 2) {
            const unit = std.mem.readInt(u16, raw[i..][0..2], .big);
            var codepoint: u21 = unit;
            if (unit >= 0xd800 and unit <= 0xdbff and i + 3 < raw.len) {
                const low = std.mem.readInt(u16, raw[i + 2 ..][0..2], .big);
                if (low >= 0xdc00 and low <= 0xdfff) {
                    codepoint = 0x10000 + (@as(u21, unit - 0xd800) << 10) + @as(u21, low - 0xdc00);
                    i += 2;
                } else {
                    continue;
                }
            } else if (unit >= 0xd800 and unit <= 0xdfff) {
                continue;
            }
            var encoded: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(codepoint, &encoded) catch continue;
            if (out_len + n > dst.len) break;
            @memcpy(dst[out_len..][0..n], encoded[0..n]);
            out_len += n;
        }
    } else {
        for (raw) |b| {
            if (b < 0x20 or b >= 0x7f) continue;
            if (out_len >= dst.len) break;
            dst[out_len] = b;
            out_len += 1;
        }
    }
    return out_len;
}

fn extractNameString(name_table: []const u8, target_id: u16, dst: *[MAX_NAME_BYTES]u8) Error!usize {
    if (name_table.len < 6) return 0;
    const count = try sfntBeU16(name_table, 2);
    const string_offset: usize = try sfntBeU16(name_table, 4);
    if (6 + @as(usize, count) * 12 > name_table.len or string_offset > name_table.len) return error.InvalidFont;

    var best_score: u8 = 0;
    var best_raw: []const u8 = "";
    var best_utf16: bool = false;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        const rec = 6 + i * 12;
        const pid = try sfntBeU16(name_table, rec);
        const eid = try sfntBeU16(name_table, rec + 2);
        const lid = try sfntBeU16(name_table, rec + 4);
        const nid = try sfntBeU16(name_table, rec + 6);
        if (nid != target_id) continue;
        const len: usize = try sfntBeU16(name_table, rec + 8);
        const off: usize = try sfntBeU16(name_table, rec + 10);
        if (off > name_table.len - string_offset or len > name_table.len - string_offset - off) continue;

        var score: u8 = 0;
        var is_utf16 = false;
        if (pid == 3 and (eid == 1 or eid == 10)) {
            score = if (lid == 0x0409) 6 else 5;
            is_utf16 = true;
        } else if (pid == 0) {
            score = 4;
            is_utf16 = true;
        } else if (pid == 1 and eid == 0) {
            score = if (lid == 0) 3 else 2;
            is_utf16 = false;
        } else continue;

        if (score > best_score and len > 0) {
            best_score = score;
            best_raw = name_table[string_offset + off ..][0..len];
            best_utf16 = is_utf16;
        }
    }

    if (best_score == 0) return 0;
    return decodeNameRecord(best_raw, best_utf16, dst);
}

fn isPdfNameSafe(byte: u8) bool {
    if (byte <= 0x20 or byte >= 0x7f) return false;
    return switch (byte) {
        '(', ')', '<', '>', '[', ']', '{', '}', '/', '%', '#' => false,
        else => true,
    };
}

fn sanitizePdfName(raw: []const u8, fallback_index: usize, dst: *[MAX_NAME_BYTES]u8) usize {
    var len: usize = 0;
    for (raw) |byte| {
        if (!isPdfNameSafe(byte)) continue;
        if (len >= MAX_NAME_BYTES - 8) break;
        dst[len] = byte;
        len += 1;
    }
    if (len == 0) {
        var w = Writer{ .bytes = dst };
        w.write("Font") catch unreachable;
        w.uint(fallback_index + 1) catch unreachable;
        return w.index;
    }
    return len;
}

fn loadFont(bytes: []const u8, index: usize) Error!LoadedFont {
    const parsed = ttf.Font.init(bytes) catch |err| switch (err) {
        error.UnsupportedOutlineFormat, error.UnsupportedCmap => return error.UnsupportedFont,
        else => return error.InvalidFont,
    };
    // Reject OpenType variable fonts: PDF/A-2b requires static outlines.
    if (try findSfntTable(bytes, "fvar") != null) return error.UnsupportedFont;

    var loaded = LoadedFont{
        .bytes = bytes,
        .font = parsed,
    };

    const head = (try findSfntTable(bytes, "head")) orelse return error.InvalidFont;
    if (head.len < 54) return error.InvalidFont;
    const x_min = try sfntBeI16(head, 36);
    const y_min = try sfntBeI16(head, 38);
    const x_max = try sfntBeI16(head, 40);
    const y_max = try sfntBeI16(head, 42);
    const mac_style = try sfntBeU16(head, 44);

    loaded.bbox_xmin = scaleTo1000(x_min, parsed.units_per_em);
    loaded.bbox_ymin = scaleTo1000(y_min, parsed.units_per_em);
    loaded.bbox_xmax = scaleTo1000(x_max, parsed.units_per_em);
    loaded.bbox_ymax = scaleTo1000(y_max, parsed.units_per_em);
    loaded.ascent = scaleTo1000(parsed.ascender, parsed.units_per_em);
    loaded.descent = @min(@as(i32, 0), scaleTo1000(parsed.descender, parsed.units_per_em));
    loaded.cap_height = @divTrunc(loaded.ascent * 7, 10);

    const os2_table = try findSfntTable(bytes, "OS/2");
    if (os2_table != null and os2_table.?.len >= 64) {
        const os2 = os2_table.?;
        const w = try sfntBeU16(os2, 4);
        loaded.weight = if (w == 0) 400 else @min(w, @as(u16, 1000));
        const fs_selection = try sfntBeU16(os2, 62);
        // Bit 9 = OBLIQUE, Bit 0 = ITALIC.
        loaded.style = if ((fs_selection & 0x0200) != 0)
            .oblique
        else if ((fs_selection & 0x0001) != 0)
            .italic
        else
            .normal;
        const version = try sfntBeU16(os2, 0);
        if (version >= 2 and os2.len >= 90) {
            const raw_cap = try sfntBeI16(os2, 88);
            if (raw_cap > 0) loaded.cap_height = scaleTo1000(raw_cap, parsed.units_per_em);
        }
    } else {
        loaded.weight = if ((mac_style & 1) != 0) 700 else 400;
        loaded.style = if ((mac_style & 2) != 0) .italic else .normal;
    }

    var is_fixed_pitch = false;
    if (try findSfntTable(bytes, "post")) |post| {
        if (post.len >= 16) {
            const fixed_angle = try sfntBeI32(post, 4);
            loaded.italic_angle = @as(f32, @floatFromInt(fixed_angle)) / 65536.0;
            is_fixed_pitch = (try sfntBeU32(post, 12)) != 0;
        }
    }

    var flags: u32 = 32; // Nonsymbolic
    if (is_fixed_pitch) flags |= 1; // FixedPitch
    if (loaded.style != .normal) flags |= 64; // Italic
    loaded.pdf_flags = flags;
    loaded.stem_v = if (loaded.weight >= 700) 120 else if (loaded.weight >= 500) 96 else 80;

    if (try findSfntTable(bytes, "name")) |name_table| {
        loaded.family_name.len = try extractNameString(name_table, 1, &loaded.family_name.buf);
        loaded.typo_family_name.len = try extractNameString(name_table, 16, &loaded.typo_family_name.buf);
        loaded.ps_name.len = try extractNameString(name_table, 6, &loaded.ps_name.buf);
    }
    loaded.pdf_name.len = sanitizePdfName(loaded.ps_name.slice(), index, &loaded.pdf_name.buf);
    ensureUniquePdfName(&loaded.pdf_name, index);

    return loaded;
}

fn pdfNameCollides(candidate: []const u8, count: usize) bool {
    for (loaded_fonts[0..count]) |*prev| {
        if (std.mem.eql(u8, prev.pdf_name.slice(), candidate)) return true;
    }
    return false;
}

fn ensureUniquePdfName(name: *ShortName, count: usize) void {
    if (!pdfNameCollides(name.slice(), count)) return;
    const base_len = @min(name.len, MAX_NAME_BYTES - 8);
    var base: [MAX_NAME_BYTES]u8 = undefined;
    @memcpy(base[0..base_len], name.buf[0..base_len]);
    var suffix: usize = 2;
    while (suffix <= MAX_FONTS + 2) : (suffix += 1) {
        @memcpy(name.buf[0..base_len], base[0..base_len]);
        var w = Writer{ .bytes = &name.buf, .index = base_len };
        w.byte('_') catch unreachable;
        w.uint(suffix) catch unreachable;
        name.len = w.index;
        if (!pdfNameCollides(name.slice(), count)) return;
    }
}

// ---------------------------------------------------------------------------
// CSS-style font matching

fn fontMatchesFamily(font: *const LoadedFont, target: []const u8) bool {
    if (target.len == 0) return false;
    if (font.typo_family_name.len != 0 and std.ascii.eqlIgnoreCase(font.typo_family_name.slice(), target)) return true;
    if (font.family_name.len != 0 and std.ascii.eqlIgnoreCase(font.family_name.slice(), target)) return true;
    if (font.ps_name.len != 0 and std.ascii.eqlIgnoreCase(font.ps_name.slice(), target)) return true;
    return false;
}

fn cssWeightDistance(candidate: u16, requested: u16) u32 {
    if (candidate == requested) return 0;
    if (requested > 500) {
        if (candidate > requested) return 1000 + @as(u32, candidate - requested);
        return 3000 + @as(u32, requested - candidate);
    }
    if (requested < 400) {
        if (candidate < requested) return 1000 + @as(u32, requested - candidate);
        return 3000 + @as(u32, candidate - requested);
    }
    // 400 <= requested <= 500 (inclusive per CSS Fonts 4 section 5.2).
    if (candidate > requested and candidate <= 500) return 1000 + @as(u32, candidate - requested);
    if (candidate < requested) return 2000 + @as(u32, requested - candidate);
    return 3000 + @as(u32, candidate - 500);
}

fn cssStylePenalty(candidate: FontStyle, requested: FontStyle) u32 {
    if (candidate == requested) return 0;
    return switch (requested) {
        .italic => if (candidate == .oblique) 100_000 else 200_000,
        .oblique => if (candidate == .italic) 100_000 else 200_000,
        .normal => if (candidate == .oblique) 100_000 else 200_000,
    };
}

fn faceScore(font: *const LoadedFont, requested_weight: u16, requested_style: FontStyle) u32 {
    return cssStylePenalty(font.style, requested_style) + cssWeightDistance(font.weight, requested_weight);
}

fn bestMatchingFamily(target: []const u8, requested_weight: u16, requested_style: FontStyle) ?usize {
    var best_index: ?usize = null;
    var best_score: u32 = std.math.maxInt(u32);
    for (loaded_fonts[0..loaded_font_count], 0..) |*font, index| {
        if (!fontMatchesFamily(font, target)) continue;
        const score = faceScore(font, requested_weight, requested_style);
        if (score < best_score) {
            best_score = score;
            best_index = index;
        }
    }
    return best_index;
}

fn decodeAttrEntities(raw: []const u8, dst: []u8) Error![]const u8 {
    var cursor: usize = 0;
    var out_len: usize = 0;
    while (cursor < raw.len) {
        const codepoint = try readTextCodepoint(raw, &cursor);
        var encoded: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(@intCast(codepoint), &encoded) catch return error.InvalidSvg;
        if (out_len + n > dst.len) return error.InvalidSvg;
        @memcpy(dst[out_len..][0..n], encoded[0..n]);
        out_len += n;
    }
    return dst[0..out_len];
}

fn selectFont(family_list: ?[]const u8, requested_weight: u16, requested_style: FontStyle) Error!usize {
    if (loaded_font_count == 0) return error.UnsupportedSvg;
    if (family_list) |raw_list| {
        var decoded_buf: [512]u8 = undefined;
        const list = if (std.mem.indexOfScalar(u8, raw_list, '&') != null)
            try decodeAttrEntities(raw_list, &decoded_buf)
        else
            raw_list;
        var cursor: usize = 0;
        while (cursor < list.len) {
            var comma = cursor;
            var quote: u8 = 0;
            while (comma < list.len) : (comma += 1) {
                const ch = list[comma];
                if (quote != 0) {
                    if (ch == quote) quote = 0;
                } else if (ch == '\'' or ch == '\"') {
                    quote = ch;
                } else if (ch == ',') {
                    break;
                }
            }
            var item = std.mem.trim(u8, list[cursor..comma], " \t\r\n");
            if (item.len >= 2 and ((item[0] == '\'' and item[item.len - 1] == '\'') or (item[0] == '\"' and item[item.len - 1] == '\"'))) {
                item = std.mem.trim(u8, item[1 .. item.len - 1], " \t\r\n");
            }
            if (item.len != 0) {
                if (bestMatchingFamily(item, requested_weight, requested_style)) |matched| {
                    return matched;
                }
            }
            if (comma == list.len) break;
            cursor = comma + 1;
        }
    }

    // Fallback: pick best style/weight within the first supplied font's family
    // if named, otherwise across all supplied fonts.
    const default_family = loaded_fonts[0].primaryFamily();
    if (default_family.len != 0) {
        if (bestMatchingFamily(default_family, requested_weight, requested_style)) |matched| {
            return matched;
        }
    }
    var best_index: usize = 0;
    var best_score: u32 = std.math.maxInt(u32);
    for (loaded_fonts[0..loaded_font_count], 0..) |*font, index| {
        const score = faceScore(font, requested_weight, requested_style);
        if (score < best_score) {
            best_score = score;
            best_index = index;
        }
    }
    return best_index;
}

// ---------------------------------------------------------------------------
// Top-level render pipeline

fn renderMultipart(input: []const u8, output: []u8) Error!usize {
    const parts = try parseMultipart(input);
    loaded_font_count = 0;
    for (parts.font_parts[0..parts.font_part_count], 0..) |font_bytes, i| {
        loaded_fonts[i] = try loadFont(font_bytes, i);
        loaded_font_count = i + 1;
    }
    return renderSvg(parts.svg, output);
}

fn renderSvg(input: []const u8, output: []u8) Error!usize {
    glyph_mapping_count = 0;
    face_used = .{false} ** MAX_FONTS;
    gradient_count = 0;
    form_count = 0;
    form_content_size = 0;
    opacity_state_count = 0;
    try collectGradients(input);
    var content = Writer{ .bytes = &content_buf };
    const page = try svgContent(input, &content);
    return writePdf(output, page, content.bytes[0..content.index]);
}

// ---------------------------------------------------------------------------
// Form XObject (isolated transparency group) helpers

fn currentForm(contexts: *const [MAX_GROUP_DEPTH]Context, context_count: usize) ?usize {
    var index = context_count;
    while (index > 0) {
        index -= 1;
        if (contexts[index].form_index) |form_index| return form_index;
    }
    return null;
}

fn currentWriter(content: *Writer, contexts: *const [MAX_GROUP_DEPTH]Context, context_count: usize) *Writer {
    if (currentForm(contexts, context_count)) |form_index| return &form_writers[form_index];
    return content;
}

fn nextFormScratchStart(contexts: *const [MAX_GROUP_DEPTH]Context, context_count: usize) usize {
    if (currentForm(contexts, context_count)) |form_index| return forms[form_index].scratch_start + form_writers[form_index].index;
    return 0;
}

fn beginForm(scratch_start: usize) Error!usize {
    if (form_count == forms.len or scratch_start >= form_scratch_buf.len) return error.OutputOverflow;
    const index = form_count;
    form_count += 1;
    forms[index] = .{ .scratch_start = scratch_start };
    form_writers[index] = .{ .bytes = form_scratch_buf[scratch_start..] };
    return index;
}

fn finishForm(index: usize) Error!void {
    const size = form_writers[index].index;
    if (size > form_content_buf.len - form_content_size) return error.OutputOverflow;
    @memcpy(form_content_buf[form_content_size..][0..size], form_writers[index].bytes[0..size]);
    forms[index].offset = form_content_size;
    forms[index].size = size;
    form_content_size += size;
}

fn writeFormInvocation(out: *Writer, transform: Mat, opacity: f32, form_index: usize) Error!void {
    try beginTransform(out, transform);
    try applyOpacity(out, opacity, opacity);
    try out.write("/X");
    try out.integer(form_index + 1);
    try out.write(" Do\nQ\n");
}

// ---------------------------------------------------------------------------
// SVG traversal and drawing

fn skipXmlDeclaration(input: []const u8, cursor: *usize) Error!void {
    skipWhitespace(input, cursor);
    if (cursor.* + 5 <= input.len and std.mem.eql(u8, input[cursor.*..][0..5], "<?xml")) {
        const after = cursor.* + 5;
        if (after < input.len and (input[after] == ' ' or input[after] == '\t' or input[after] == '\r' or input[after] == '\n' or input[after] == '?')) {
            const end = std.mem.indexOfPos(u8, input, after, "?>") orelse return error.InvalidSvg;
            cursor.* = end + 2;
        }
    }
}

fn svgContent(input: []const u8, content: *Writer) Error!Page {
    var cursor: usize = 0;
    try skipXmlDeclaration(input, &cursor);
    var root_seen = false;
    var root_closed = false;
    var page: Page = undefined;
    var contexts: [MAX_GROUP_DEPTH]Context = undefined;
    var context_count: usize = 0;
    var defs_depth: usize = 0;

    while (cursor < input.len) {
        if (input[cursor] != '<') {
            const start = cursor;
            while (cursor < input.len and input[cursor] != '<') : (cursor += 1) {}
            if (!onlyWhitespace(input[start..cursor])) return error.UnsupportedSvg;
            continue;
        }
        const maybe_tag = try readTagOrComment(input, &cursor);
        const tag = maybe_tag orelse continue;
        if (std.mem.eql(u8, tag.name, "svg")) {
            if (tag.closing) {
                if (!root_seen or root_closed) return error.InvalidSvg;
                if (context_count != 1 or defs_depth != 0) return error.InvalidSvg;
                root_closed = true;
                try content.write("Q\n");
                continue;
            }
            if (root_seen) return error.InvalidSvg;
            if (try tag.value("transform") != null or try tag.value("opacity") != null) return error.UnsupportedSvg;
            page = try pageFromRoot(&tag);
            root_seen = true;
            contexts[0] = .{ .style = try styleFromTag(&tag, Style{}), .is_group = false };
            context_count = 1;
            try content.write("q\n0.75 0 0 -0.75 0 ");
            try content.float(page.height);
            try content.write(" cm\n");
            if (tag.self_closing) {
                root_closed = true;
                try content.write("Q\n");
            }
            continue;
        }
        if (!root_seen or root_closed) return error.InvalidSvg;
        if (defs_depth != 0) {
            if (std.mem.eql(u8, tag.name, "defs")) {
                if (tag.closing) {
                    defs_depth -= 1;
                } else if (!tag.self_closing) {
                    defs_depth += 1;
                }
            } else if (std.mem.eql(u8, tag.name, "linearGradient") or
                std.mem.eql(u8, tag.name, "radialGradient") or
                std.mem.eql(u8, tag.name, "stop"))
            {
                // Validated and collected by collectGradients.
            } else {
                return error.UnsupportedSvg;
            }
            continue;
        }
        if (std.mem.eql(u8, tag.name, "defs")) {
            if (tag.closing) return error.InvalidSvg;
            if (!tag.self_closing) defs_depth = 1;
            continue;
        }
        if (std.mem.eql(u8, tag.name, "g")) {
            if (tag.closing) {
                if (context_count <= 1 or !contexts[context_count - 1].is_group) return error.InvalidSvg;
                const group = contexts[context_count - 1];
                if (group.form_index) |form_index| {
                    try finishForm(form_index);
                    context_count -= 1;
                    try writeFormInvocation(currentWriter(content, &contexts, context_count), group.transform, group.opacity, form_index);
                } else {
                    try currentWriter(content, &contexts, context_count).write("Q\n");
                    context_count -= 1;
                }
            } else {
                if (tag.self_closing or context_count == contexts.len) return error.InvalidSvg;
                const style = try styleFromTag(&tag, contexts[context_count - 1].style);
                const transform = try transformFromTag(&tag);
                const opacity = try opacityFromTag(&tag);
                const form_index = if (opacity == 1) null else try beginForm(nextFormScratchStart(&contexts, context_count));
                contexts[context_count] = .{ .style = style, .is_group = true, .form_index = form_index, .transform = transform, .opacity = opacity };
                context_count += 1;
                if (form_index == null) try beginTransform(currentWriter(content, &contexts, context_count), transform);
            }
            continue;
        }
        if (tag.closing) return error.UnsupportedSvg;
        const style = contexts[context_count - 1].style;
        if (std.mem.eql(u8, tag.name, "text")) {
            if (tag.self_closing) return error.InvalidSvg;
            const text_start = cursor;
            while (cursor < input.len and input[cursor] != '<') : (cursor += 1) {}
            if (cursor == input.len) return error.InvalidSvg;
            const text_end = cursor;
            const close = (try readTagOrComment(input, &cursor)) orelse return error.UnsupportedSvg;
            if (!close.closing or !std.mem.eql(u8, close.name, "text")) return error.UnsupportedSvg;
            const transform = try transformFromTag(&tag);
            const opacity = try opacityFromTag(&tag);
            if (opacity == 1) {
                const out = currentWriter(content, &contexts, context_count);
                try beginTransform(out, transform);
                try writeText(out, &tag, input[text_start..text_end], style);
                try out.write("Q\n");
            } else {
                const form_index = try beginForm(nextFormScratchStart(&contexts, context_count));
                try writeText(&form_writers[form_index], &tag, input[text_start..text_end], style);
                try finishForm(form_index);
                try writeFormInvocation(currentWriter(content, &contexts, context_count), transform, opacity, form_index);
            }
            continue;
        }
        if (!tag.self_closing) return error.UnsupportedSvg;
        const transform = try transformFromTag(&tag);
        const opacity = try opacityFromTag(&tag);
        const form_index = if (opacity == 1) null else try beginForm(nextFormScratchStart(&contexts, context_count));
        const out = if (form_index) |index| &form_writers[index] else currentWriter(content, &contexts, context_count);
        if (form_index == null) try beginTransform(out, transform);
        if (std.mem.eql(u8, tag.name, "rect")) {
            try writeRect(out, &tag, style);
        } else if (std.mem.eql(u8, tag.name, "circle")) {
            try writeCircle(out, &tag, style);
        } else if (std.mem.eql(u8, tag.name, "ellipse")) {
            try writeEllipse(out, &tag, style);
        } else if (std.mem.eql(u8, tag.name, "line")) {
            try writeLine(out, &tag, style);
        } else if (std.mem.eql(u8, tag.name, "polyline") or std.mem.eql(u8, tag.name, "polygon")) {
            try writePoly(out, &tag, std.mem.eql(u8, tag.name, "polygon"), style);
        } else if (std.mem.eql(u8, tag.name, "path")) {
            try writePath(out, &tag, style);
        } else {
            return error.UnsupportedSvg;
        }
        if (form_index) |index| {
            try finishForm(index);
            try writeFormInvocation(currentWriter(content, &contexts, context_count), transform, opacity, index);
        } else {
            try out.write("Q\n");
        }
    }
    if (!root_seen or !root_closed) return error.InvalidSvg;
    return page;
}

fn readTagOrComment(input: []const u8, cursor: *usize) Error!?Tag {
    if (cursor.* >= input.len or input[cursor.*] != '<') return error.InvalidSvg;
    cursor.* += 1;
    if (cursor.* + 3 <= input.len and std.mem.eql(u8, input[cursor.*..][0..3], "!--")) {
        cursor.* += 3;
        while (cursor.* + 3 <= input.len and !std.mem.eql(u8, input[cursor.*..][0..3], "-->")) : (cursor.* += 1) {}
        if (cursor.* + 3 > input.len) return error.InvalidSvg;
        cursor.* += 3;
        return null;
    }
    if (cursor.* < input.len and (input[cursor.*] == '?' or input[cursor.*] == '!')) return error.UnsupportedSvg;
    var tag = Tag{ .name = undefined, .closing = false, .self_closing = false };
    skipWhitespace(input, cursor);
    if (cursor.* < input.len and input[cursor.*] == '/') {
        tag.closing = true;
        cursor.* += 1;
        skipWhitespace(input, cursor);
    }
    tag.name = readName(input, cursor);
    if (tag.name.len == 0) return error.InvalidSvg;
    while (true) {
        skipWhitespace(input, cursor);
        if (cursor.* >= input.len) return error.InvalidSvg;
        if (input[cursor.*] == '>') {
            cursor.* += 1;
            return tag;
        }
        if (input[cursor.*] == '/') {
            if (tag.closing or cursor.* + 1 >= input.len or input[cursor.* + 1] != '>') return error.InvalidSvg;
            tag.self_closing = true;
            cursor.* += 2;
            return tag;
        }
        if (tag.closing or tag.attr_count == tag.attrs.len) return error.InvalidSvg;
        const name = readName(input, cursor);
        if (name.len == 0) return error.InvalidSvg;
        skipWhitespace(input, cursor);
        if (cursor.* >= input.len or input[cursor.*] != '=') return error.InvalidSvg;
        cursor.* += 1;
        skipWhitespace(input, cursor);
        if (cursor.* >= input.len or (input[cursor.*] != '\"' and input[cursor.*] != '\'')) return error.InvalidSvg;
        const quote = input[cursor.*];
        cursor.* += 1;
        const value_start = cursor.*;
        while (cursor.* < input.len and input[cursor.*] != quote) : (cursor.* += 1) {}
        if (cursor.* == input.len) return error.InvalidSvg;
        tag.attrs[tag.attr_count] = .{ .name = name, .value = input[value_start..cursor.*] };
        tag.attr_count += 1;
        cursor.* += 1;
    }
}

fn pageFromRoot(tag: *const Tag) Error!Page {
    const width = try requiredNumber(tag, "width");
    const height = try requiredNumber(tag, "height");
    if (width <= 0 or height <= 0 or width > 16384 or height > 16384) return error.InvalidSvg;
    if (try tag.value("viewBox")) |view_box| {
        var cursor: usize = 0;
        const x = try readNumber(view_box, &cursor);
        const y = try readNumber(view_box, &cursor);
        const view_width = try readNumber(view_box, &cursor);
        const view_height = try readNumber(view_box, &cursor);
        skipNumberSeparators(view_box, &cursor);
        if (cursor != view_box.len or x != 0 or y != 0 or view_width != width or view_height != height) return error.UnsupportedSvg;
    }
    return .{ .width = width * 0.75, .height = height * 0.75 };
}

fn writeRect(out: *Writer, tag: *const Tag, inherited: Style) Error!void {
    const x = try optionalNumber(tag, "x", 0);
    const y = try optionalNumber(tag, "y", 0);
    const width = try requiredNumber(tag, "width");
    const height = try requiredNumber(tag, "height");
    if (width < 0 or height < 0) return error.InvalidSvg;

    const raw_rx = try tag.value("rx");
    const raw_ry = try tag.value("ry");
    var rx: f32 = if (raw_rx) |v| try parseLength(v) else -1;
    var ry: f32 = if (raw_ry) |v| try parseLength(v) else -1;
    if (raw_rx != null and rx < 0) return error.InvalidSvg;
    if (raw_ry != null and ry < 0) return error.InvalidSvg;
    if (raw_rx == null and raw_ry == null) {
        rx = 0;
        ry = 0;
    } else if (raw_rx == null) {
        rx = ry;
    } else if (raw_ry == null) {
        ry = rx;
    }
    rx = @min(rx, width * 0.5);
    ry = @min(ry, height * 0.5);

    if (rx == 0 or ry == 0) {
        try point(out, x, y, " m\n");
        try point(out, x + width, y, " l\n");
        try point(out, x + width, y + height, " l\n");
        try point(out, x, y + height, " l\n");
        try out.write("h\n");
    } else {
        const k: f32 = 0.55228475;
        const kx = rx * k;
        const ky = ry * k;
        const x1 = x + width;
        const y1 = y + height;
        try point(out, x + rx, y, " m\n");
        try point(out, x1 - rx, y, " l\n");
        try curve(out, x1 - rx + kx, y, x1, y + ry - ky, x1, y + ry);
        try point(out, x1, y1 - ry, " l\n");
        try curve(out, x1, y1 - ry + ky, x1 - rx + kx, y1, x1 - rx, y1);
        try point(out, x + rx, y1, " l\n");
        try curve(out, x + rx - kx, y1, x, y1 - ry + ky, x, y1 - ry);
        try point(out, x, y + ry, " l\n");
        try curve(out, x, y + ry - ky, x + rx - kx, y, x + rx, y);
        try out.write("h\n");
    }
    try paint(out, try styleFromTag(tag, inherited));
}

fn writeCircle(out: *Writer, tag: *const Tag, inherited: Style) Error!void {
    const cx = try requiredNumber(tag, "cx");
    const cy = try requiredNumber(tag, "cy");
    const radius = try requiredNumber(tag, "r");
    if (radius < 0) return error.InvalidSvg;
    try writeEllipseGeometry(out, cx, cy, radius, radius);
    try paint(out, try styleFromTag(tag, inherited));
}

fn writeEllipse(out: *Writer, tag: *const Tag, inherited: Style) Error!void {
    const cx = try requiredNumber(tag, "cx");
    const cy = try requiredNumber(tag, "cy");
    const rx = try requiredNumber(tag, "rx");
    const ry = try requiredNumber(tag, "ry");
    if (rx < 0 or ry < 0) return error.InvalidSvg;
    try writeEllipseGeometry(out, cx, cy, rx, ry);
    try paint(out, try styleFromTag(tag, inherited));
}

fn writeEllipseGeometry(out: *Writer, cx: f32, cy: f32, rx: f32, ry: f32) Error!void {
    const k: f32 = 0.55228475;
    try point(out, cx + rx, cy, " m\n");
    try curve(out, cx + rx, cy + ry * k, cx + rx * k, cy + ry, cx, cy + ry);
    try curve(out, cx - rx * k, cy + ry, cx - rx, cy + ry * k, cx - rx, cy);
    try curve(out, cx - rx, cy - ry * k, cx - rx * k, cy - ry, cx, cy - ry);
    try curve(out, cx + rx * k, cy - ry, cx + rx, cy - ry * k, cx + rx, cy);
    try out.write("h\n");
}

fn writeLine(out: *Writer, tag: *const Tag, inherited: Style) Error!void {
    try point(out, try requiredNumber(tag, "x1"), try requiredNumber(tag, "y1"), " m\n");
    try point(out, try requiredNumber(tag, "x2"), try requiredNumber(tag, "y2"), " l\n");
    var style = try styleFromTag(tag, inherited);
    style.fill = .none;
    try paint(out, style);
}

fn writePoly(out: *Writer, tag: *const Tag, closed: bool, inherited: Style) Error!void {
    const points = (try tag.value("points")) orelse return error.InvalidSvg;
    var cursor: usize = 0;
    var count: usize = 0;
    while (true) {
        skipNumberSeparators(points, &cursor);
        if (cursor == points.len) break;
        const x = try readNumber(points, &cursor);
        const y = try readNumber(points, &cursor);
        try point(out, x, y, if (count == 0) " m\n" else " l\n");
        count += 1;
    }
    if (count < 2 or (closed and count < 3)) return error.InvalidSvg;
    if (closed) try out.write("h\n");
    var style = try styleFromTag(tag, inherited);
    if (!closed) style.fill = .none;
    try paint(out, style);
}

fn writePath(out: *Writer, tag: *const Tag, inherited: Style) Error!void {
    const data = (try tag.value("d")) orelse return error.InvalidSvg;
    try writePathData(out, data);
    try paint(out, try styleFromTag(tag, inherited));
}

fn writePathData(out: *Writer, data: []const u8) Error!void {
    var cursor: usize = 0;
    var command: u8 = 0;
    var x: f32 = 0;
    var y: f32 = 0;
    var start_x: f32 = 0;
    var start_y: f32 = 0;
    while (true) {
        skipNumberSeparators(data, &cursor);
        if (cursor == data.len) break;
        if (isPathCommand(data[cursor])) {
            command = data[cursor];
            cursor += 1;
        } else if (command == 0) {
            return error.InvalidSvg;
        }
        const relative = command >= 'a' and command <= 'z';
        switch (std.ascii.toLower(command)) {
            'm' => {
                var first = true;
                while (hasNumber(data, cursor)) {
                    var px = try readNumber(data, &cursor);
                    var py = try readNumber(data, &cursor);
                    if (relative) {
                        px += x;
                        py += y;
                    }
                    if (first) {
                        try point(out, px, py, " m\n");
                        start_x = px;
                        start_y = py;
                        first = false;
                    } else {
                        try point(out, px, py, " l\n");
                    }
                    x = px;
                    y = py;
                }
                if (first) return error.InvalidSvg;
            },
            'l' => while (hasNumber(data, cursor)) {
                var px = try readNumber(data, &cursor);
                var py = try readNumber(data, &cursor);
                if (relative) {
                    px += x;
                    py += y;
                }
                try point(out, px, py, " l\n");
                x = px;
                y = py;
            },
            'h' => while (hasNumber(data, cursor)) {
                var px = try readNumber(data, &cursor);
                if (relative) px += x;
                try point(out, px, y, " l\n");
                x = px;
            },
            'v' => while (hasNumber(data, cursor)) {
                var py = try readNumber(data, &cursor);
                if (relative) py += y;
                try point(out, x, py, " l\n");
                y = py;
            },
            'c' => while (hasNumber(data, cursor)) {
                var x1 = try readNumber(data, &cursor);
                var y1 = try readNumber(data, &cursor);
                var x2 = try readNumber(data, &cursor);
                var y2 = try readNumber(data, &cursor);
                var px = try readNumber(data, &cursor);
                var py = try readNumber(data, &cursor);
                if (relative) {
                    x1 += x;
                    y1 += y;
                    x2 += x;
                    y2 += y;
                    px += x;
                    py += y;
                }
                try curve(out, x1, y1, x2, y2, px, py);
                x = px;
                y = py;
            },
            'q' => while (hasNumber(data, cursor)) {
                var control_x = try readNumber(data, &cursor);
                var control_y = try readNumber(data, &cursor);
                var px = try readNumber(data, &cursor);
                var py = try readNumber(data, &cursor);
                if (relative) {
                    control_x += x;
                    control_y += y;
                    px += x;
                    py += y;
                }
                try curve(out, x + (control_x - x) * (2.0 / 3.0), y + (control_y - y) * (2.0 / 3.0), px + (control_x - px) * (2.0 / 3.0), py + (control_y - py) * (2.0 / 3.0), px, py);
                x = px;
                y = py;
            },
            'z' => {
                try out.write("h\n");
                x = start_x;
                y = start_y;
                command = 0;
            },
            else => return error.UnsupportedSvg,
        }
    }
}

const GlyphInfo = struct { glyph_id: u16, advance: f32 };

fn lookupGlyph(font: *const ttf.Font, codepoint: u32, size: f32) Error!GlyphInfo {
    const glyph_id = (font.glyphIndex(codepoint) catch return error.UnsupportedSvg) orelse return error.UnsupportedSvg;
    const metrics = font.metrics(glyph_id) catch return error.UnsupportedSvg;
    return .{
        .glyph_id = glyph_id,
        .advance = size * @as(f32, @floatFromInt(metrics.advance_x)) / @as(f32, @floatFromInt(font.units_per_em)),
    };
}

fn writeText(out: *Writer, tag: *const Tag, text: []const u8, inherited: Style) Error!void {
    const style = try styleFromTag(tag, inherited);
    const face_index = try selectFont(style.font_family, style.font_weight, style.font_style);
    const loaded = &loaded_fonts[face_index];
    const font = &loaded.font;

    const x = try optionalNumber(tag, "x", 0);
    const y = try optionalNumber(tag, "y", 0);
    const size = style.font_size orelse return error.InvalidSvg;
    if (size <= 0) return error.InvalidSvg;

    if (style.stroke != .none) return error.UnsupportedSvg;
    const color = switch (style.fill) {
        .none, .gradient => return error.UnsupportedSvg,
        .color => |value| value,
    };

    if (text.len == 0) return;

    // Measure total advance width for text-anchor alignment.
    var total_advance: f32 = 0;
    if (style.text_anchor != .start) {
        var measure_cursor: usize = 0;
        while (measure_cursor < text.len) {
            const codepoint = try readTextCodepoint(text, &measure_cursor);
            total_advance += (try lookupGlyph(font, codepoint, size)).advance;
        }
    }

    var pen_x = switch (style.text_anchor) {
        .start => x,
        .middle => x - total_advance * 0.5,
        .end => x - total_advance,
    };

    face_used[face_index] = true;
    try applyOpacity(out, style.fill_opacity, 1);
    try setFillColor(out, color);

    var cursor: usize = 0;
    while (cursor < text.len) {
        const codepoint = try readTextCodepoint(text, &cursor);
        const glyph = try lookupGlyph(font, codepoint, size);
        try recordGlyph(@intCast(face_index), glyph.glyph_id, codepoint);
        try out.write("BT /F");
        try out.integer(face_index + 1);
        try out.byte(' ');
        try out.float(size);
        try out.write(" Tf 1 0 0 -1 ");
        try out.float(pen_x);
        try out.byte(' ');
        try out.float(y);
        try out.write(" Tm <");
        try out.hex16(glyph.glyph_id);
        try out.write("> Tj ET\n");
        pen_x += glyph.advance;
    }
}

fn recordGlyph(face_index: u8, glyph_id: u16, codepoint: u32) Error!void {
    for (glyph_mappings[0..glyph_mapping_count]) |mapping| {
        if (mapping.face_index == face_index and mapping.glyph_id == glyph_id) {
            if (mapping.codepoint != codepoint) return error.UnsupportedSvg;
            return;
        }
    }
    if (glyph_mapping_count == glyph_mappings.len) return error.TooManyGlyphs;
    glyph_mappings[glyph_mapping_count] = .{ .face_index = face_index, .glyph_id = glyph_id, .codepoint = codepoint };
    glyph_mapping_count += 1;
}

// ---------------------------------------------------------------------------
// PDF/A-2b writer

fn writeToUnicodeCMap(out: *Writer, face_index: u8) Error!void {
    try out.write("/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /QIP-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n");
    var start: usize = 0;
    while (start < glyph_mapping_count) {
        var count: usize = 0;
        var index = start;
        while (index < glyph_mapping_count and count < 100) : (index += 1) {
            if (glyph_mappings[index].face_index == face_index) count += 1;
        }
        if (count == 0) break;
        try out.integer(count);
        try out.write(" beginbfchar\n");
        var emitted: usize = 0;
        while (start < glyph_mapping_count and emitted < count) : (start += 1) {
            const mapping = glyph_mappings[start];
            if (mapping.face_index != face_index) continue;
            try out.byte('<');
            try out.hex16(mapping.glyph_id);
            try out.write("> <");
            try writeUtf16Hex(out, mapping.codepoint);
            try out.write(">\n");
            emitted += 1;
        }
        try out.write("endbfchar\n");
    }
    try out.write("endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n");
}

fn writeCidWidths(out: *Writer, font: *const ttf.Font, face_index: u8) Error!void {
    try out.write(" /W [");
    for (glyph_mappings[0..glyph_mapping_count]) |mapping| {
        if (mapping.face_index != face_index) continue;
        const metrics = font.metrics(mapping.glyph_id) catch return error.UnsupportedSvg;
        const width: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(metrics.advance_x)) * 1000.0 / @as(f32, @floatFromInt(font.units_per_em))));
        try out.integer(mapping.glyph_id);
        try out.write(" [");
        try out.integer(width);
        try out.write("] ");
    }
    try out.write("]");
}

fn writeUtf16Hex(out: *Writer, codepoint: u32) Error!void {
    if (codepoint <= 0xffff) return out.hex16(@intCast(codepoint));
    if (codepoint > 0x10ffff) return error.InvalidSvg;
    const value = codepoint - 0x10000;
    try out.hex16(@intCast(0xd800 + (value >> 10)));
    try out.hex16(@intCast(0xdc00 + (value & 0x3ff)));
}

const FontObjects = struct {
    descriptor: usize,
    type0: usize,
    font_file: usize,
    cid: usize,
    cmap: usize,
};
const GradientObjects = struct { function: usize, shading: usize };

const PdfResources = struct {
    fonts: [MAX_FONTS]?FontObjects = .{null} ** MAX_FONTS,
    gradients: [MAX_GRADIENTS]?GradientObjects = .{null} ** MAX_GRADIENTS,
    opacities: [MAX_OPACITY_STATES]?usize = .{null} ** MAX_OPACITY_STATES,
    forms: [MAX_FORMS]?usize = .{null} ** MAX_FORMS,
};

const PdfWriter = struct {
    out: Writer,
    offsets: [MAX_PDF_OBJECTS]usize = undefined,

    fn beginObject(self: *PdfWriter, number: usize) Error!void {
        self.offsets[number] = self.out.index;
        try self.out.integer(number);
        try self.out.write(" 0 obj\n");
    }

    fn object(self: *PdfWriter, number: usize, body: []const u8) Error!void {
        try self.beginObject(number);
        try self.out.write(body);
        try self.out.write("endobj\n");
    }

    fn streamObject(self: *PdfWriter, number: usize, contents: []const u8) Error!void {
        try self.beginObject(number);
        try self.out.write("<< /Length ");
        try self.out.integer(contents.len);
        try self.out.write(" >>\nstream\n");
        try self.out.write(contents);
        try self.out.write("\nendstream\nendobj\n");
    }
};

fn writePdf(output: []u8, page: Page, content: []const u8) Error!usize {
    var pdf = PdfWriter{ .out = .{ .bytes = output } };
    var resources = PdfResources{};
    var next_object: usize = FIRST_DYNAMIC_OBJECT;

    for (0..opacity_state_count) |index| {
        resources.opacities[index] = next_object;
        next_object += 1;
    }
    for (0..form_count) |index| {
        resources.forms[index] = next_object;
        next_object += 1;
    }
    for (gradients[0..gradient_count], 0..) |gradient, index| {
        if (!gradient.used) continue;
        resources.gradients[index] = .{ .function = next_object, .shading = next_object + 1 };
        next_object += 2;
    }
    for (0..loaded_font_count) |index| {
        if (!face_used[index]) continue;
        resources.fonts[index] = .{
            .descriptor = next_object,
            .type0 = next_object + 1,
            .font_file = next_object + 2,
            .cid = next_object + 3,
            .cmap = next_object + 4,
        };
        next_object += 5;
    }
    if (next_object > MAX_PDF_OBJECTS) return error.OutputOverflow;

    try pdf.out.write("%PDF-1.7\n%\xE2\xE3\xCF\xD3\n");
    try pdf.beginObject(1);
    try pdf.out.write("<< /Type /Catalog /Pages 2 0 R /Metadata ");
    try pdf.out.integer(METADATA_OBJECT);
    try pdf.out.write(" 0 R /OutputIntents [<< /Type /OutputIntent /S /GTS_PDFA1 /OutputConditionIdentifier (sRGB IEC61966-2.1) /Info (sRGB IEC61966-2.1) /DestOutputProfile ");
    try pdf.out.integer(SRGB_ICC_OBJECT);
    try pdf.out.write(" 0 R >>] >>\nendobj\n");
    try pdf.object(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>\n");
    try metadataObject(&pdf, METADATA_OBJECT);
    try iccObject(&pdf, SRGB_ICC_OBJECT);
    try pdf.beginObject(3);
    try pdf.out.write("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ");
    try pdf.out.float(page.width);
    try pdf.out.byte(' ');
    try pdf.out.float(page.height);
    try pdf.out.write("] /Resources ");
    try writeResources(&pdf.out, &resources, null);
    try pdf.out.write(" /Contents 4 0 R >>\nendobj\n");
    try pdf.streamObject(4, content);

    for (0..opacity_state_count) |index| {
        const object_number = resources.opacities[index] orelse unreachable;
        try writeOpacityObject(&pdf, object_number, opacity_states[index]);
    }
    for (0..form_count) |index| {
        const object_number = resources.forms[index] orelse unreachable;
        try writeFormObject(&pdf, object_number, page, index, &resources);
    }
    for (resources.gradients[0..gradient_count], 0..) |maybe_ids, index| {
        const ids = maybe_ids orelse continue;
        try writeGradientFunction(&pdf, ids.function, gradients[index]);
        try writeGradientShading(&pdf, ids.shading, ids.function, gradients[index]);
    }
    for (0..loaded_font_count) |index| {
        const ids = resources.fonts[index] orelse continue;
        const loaded = &loaded_fonts[index];
        const pdf_name = loaded.pdf_name.slice();

        try pdf.beginObject(ids.descriptor);
        try pdf.out.write("<< /Type /FontDescriptor /FontName /");
        try pdf.out.write(pdf_name);
        try pdf.out.write(" /Flags ");
        try pdf.out.integer(loaded.pdf_flags);
        try pdf.out.write(" /FontBBox [");
        try pdf.out.integer(loaded.bbox_xmin);
        try pdf.out.byte(' ');
        try pdf.out.integer(loaded.bbox_ymin);
        try pdf.out.byte(' ');
        try pdf.out.integer(loaded.bbox_xmax);
        try pdf.out.byte(' ');
        try pdf.out.integer(loaded.bbox_ymax);
        try pdf.out.write("] /ItalicAngle ");
        if (loaded.italic_angle == 0) {
            try pdf.out.byte('0');
        } else {
            try pdf.out.float(loaded.italic_angle);
        }
        try pdf.out.write(" /Ascent ");
        try pdf.out.integer(loaded.ascent);
        try pdf.out.write(" /Descent ");
        try pdf.out.integer(loaded.descent);
        try pdf.out.write(" /CapHeight ");
        try pdf.out.integer(loaded.cap_height);
        try pdf.out.write(" /StemV ");
        try pdf.out.integer(loaded.stem_v);
        try pdf.out.write(" /FontFile2 ");
        try pdf.out.integer(ids.font_file);
        try pdf.out.write(" 0 R >>\nendobj\n");

        try pdf.beginObject(ids.type0);
        try pdf.out.write("<< /Type /Font /Subtype /Type0 /BaseFont /");
        try pdf.out.write(pdf_name);
        try pdf.out.write(" /Encoding /Identity-H /DescendantFonts [");
        try pdf.out.integer(ids.cid);
        try pdf.out.write(" 0 R] /ToUnicode ");
        try pdf.out.integer(ids.cmap);
        try pdf.out.write(" 0 R >>\nendobj\n");

        try pdf.beginObject(ids.font_file);
        try pdf.out.write("<< /Length ");
        try pdf.out.integer(loaded.bytes.len);
        try pdf.out.write(" /Length1 ");
        try pdf.out.integer(loaded.bytes.len);
        try pdf.out.write(" >>\nstream\n");
        try pdf.out.write(loaded.bytes);
        try pdf.out.write("\nendstream\nendobj\n");

        try pdf.beginObject(ids.cid);
        try pdf.out.write("<< /Type /Font /Subtype /CIDFontType2 /BaseFont /");
        try pdf.out.write(pdf_name);
        try pdf.out.write(" /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor ");
        try pdf.out.integer(ids.descriptor);
        try pdf.out.write(" 0 R /DW 1000");
        try writeCidWidths(&pdf.out, &loaded.font, @intCast(index));
        try pdf.out.write(" /CIDToGIDMap /Identity >>\nendobj\n");

        var cmap = Writer{ .bytes = &cmap_buf };
        try writeToUnicodeCMap(&cmap, @intCast(index));
        try pdf.streamObject(ids.cmap, cmap.bytes[0..cmap.index]);
    }

    const xref = pdf.out.index;
    try pdf.out.write("xref\n0 ");
    try pdf.out.integer(next_object);
    try pdf.out.write("\n0000000000 65535 f \n");
    var object_number: usize = 1;
    while (object_number < next_object) : (object_number += 1) {
        try pdf.out.padded10(pdf.offsets[object_number]);
        try pdf.out.write(" 00000 n \n");
    }
    try pdf.out.write("trailer\n<< /Size ");
    try pdf.out.integer(next_object);
    try pdf.out.write(" /Root 1 0 R /ID [<5149502D5356472D504446412D3242> <5149502D5356472D504446412D3242>] >>\nstartxref\n");
    try pdf.out.integer(xref);
    try pdf.out.write("\n%%EOF\n");
    return pdf.out.index;
}

fn writeResources(out: *Writer, resources: *const PdfResources, form_source: ?usize) Error!void {
    try out.write("<< /ColorSpace << /CS0 [/ICCBased ");
    try out.integer(SRGB_ICC_OBJECT);
    try out.write(" 0 R] >>");
    var has_fonts = false;
    for (resources.fonts[0..loaded_font_count], 0..) |maybe_font, index| {
        const font = maybe_font orelse continue;
        if (!has_fonts) {
            try out.write(" /Font <<");
            has_fonts = true;
        }
        try out.write(" /F");
        try out.integer(index + 1);
        try out.byte(' ');
        try out.integer(font.type0);
        try out.write(" 0 R");
    }
    if (has_fonts) try out.write(" >>");
    var has_shadings = false;
    for (resources.gradients[0..gradient_count], 0..) |maybe_ids, index| {
        const ids = maybe_ids orelse continue;
        if (!has_shadings) {
            try out.write(" /Shading <<");
            has_shadings = true;
        }
        try out.write(" /G");
        try out.integer(index + 1);
        try out.byte(' ');
        try out.integer(ids.shading);
        try out.write(" 0 R");
    }
    if (has_shadings) try out.write(" >>");
    var has_opacity = false;
    for (resources.opacities[0..opacity_state_count], 0..) |maybe_object, index| {
        const object_number = maybe_object orelse continue;
        if (!has_opacity) {
            try out.write(" /ExtGState <<");
            has_opacity = true;
        }
        try out.write(" /GS");
        try out.integer(index + 1);
        try out.byte(' ');
        try out.integer(object_number);
        try out.write(" 0 R");
    }
    if (has_opacity) try out.write(" >>");
    var has_forms = false;
    for (resources.forms[0..form_count], 0..) |maybe_object, index| {
        const object_number = maybe_object orelse continue;
        if (form_source) |source| if (!formReferences(source, index)) continue;
        if (!has_forms) {
            try out.write(" /XObject <<");
            has_forms = true;
        }
        try out.write(" /X");
        try out.integer(index + 1);
        try out.byte(' ');
        try out.integer(object_number);
        try out.write(" 0 R");
    }
    if (has_forms) try out.write(" >>");
    try out.write(" >>");
}

fn formReferences(source: usize, target: usize) bool {
    var needle_buf: [32]u8 = undefined;
    var w = Writer{ .bytes = &needle_buf };
    w.write("/X") catch return false;
    w.uint(target + 1) catch return false;
    w.write(" Do") catch return false;
    const form = forms[source];
    return std.mem.indexOf(u8, form_content_buf[form.offset..][0..form.size], needle_buf[0..w.index]) != null;
}

fn writeOpacityObject(pdf: *PdfWriter, number: usize, state: OpacityState) Error!void {
    try pdf.beginObject(number);
    try pdf.out.write("<< /Type /ExtGState /ca ");
    try pdf.out.float(state.fill);
    try pdf.out.write(" /CA ");
    try pdf.out.float(state.stroke);
    try pdf.out.write(" >>\nendobj\n");
}

fn writeFormObject(pdf: *PdfWriter, number: usize, page: Page, form_index: usize, resources: *const PdfResources) Error!void {
    const form = forms[form_index];
    try pdf.beginObject(number);
    try pdf.out.write("<< /Type /XObject /Subtype /Form /FormType 1 /BBox [0 0 ");
    try pdf.out.float(page.width / 0.75);
    try pdf.out.byte(' ');
    try pdf.out.float(page.height / 0.75);
    try pdf.out.write("] /Group << /S /Transparency /CS [/ICCBased ");
    try pdf.out.integer(SRGB_ICC_OBJECT);
    try pdf.out.write(" 0 R] /I true /K false >> /Resources ");
    try writeResources(&pdf.out, resources, form_index);
    try pdf.out.write(" /Length ");
    try pdf.out.integer(form.size);
    try pdf.out.write(" >>\nstream\n");
    try pdf.out.write(form_content_buf[form.offset..][0..form.size]);
    try pdf.out.write("\nendstream\nendobj\n");
}

fn writeGradientFunction(pdf: *PdfWriter, number: usize, gradient: Gradient) Error!void {
    try pdf.beginObject(number);
    if (gradient.stop_count == 2) {
        try pdf.out.write("<< /FunctionType 2 /Domain [0 1] /C0 ");
        try writeColorArray(&pdf.out, gradient.stops[0].color);
        try pdf.out.write(" /C1 ");
        try writeColorArray(&pdf.out, gradient.stops[1].color);
        try pdf.out.write(" /N 1 >>\n");
    } else {
        try pdf.out.write("<< /FunctionType 3 /Domain [0 1] /Functions [");
        for (gradient.stops[0 .. gradient.stop_count - 1], 0..) |stop, index| {
            try pdf.out.write(" << /FunctionType 2 /Domain [0 1] /C0 ");
            try writeColorArray(&pdf.out, stop.color);
            try pdf.out.write(" /C1 ");
            try writeColorArray(&pdf.out, gradient.stops[index + 1].color);
            try pdf.out.write(" /N 1 >>");
        }
        try pdf.out.write(" ] /Bounds [");
        for (gradient.stops[1 .. gradient.stop_count - 1]) |stop| {
            try pdf.out.float(stop.offset);
            try pdf.out.byte(' ');
        }
        try pdf.out.write("] /Encode [");
        for (gradient.stops[0 .. gradient.stop_count - 1]) |_| try pdf.out.write("0 1 ");
        try pdf.out.write("] >>\n");
    }
    try pdf.out.write("endobj\n");
}

fn writeGradientShading(pdf: *PdfWriter, number: usize, function: usize, gradient: Gradient) Error!void {
    try pdf.beginObject(number);
    try pdf.out.write("<< /ShadingType ");
    switch (gradient.kind) {
        .linear => {
            try pdf.out.write("2 /ColorSpace [/ICCBased ");
            try pdf.out.integer(SRGB_ICC_OBJECT);
            try pdf.out.write(" 0 R] /Coords [");
            try pdf.out.float(gradient.x1);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.y1);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.x2);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.y2);
        },
        .radial => {
            try pdf.out.write("3 /ColorSpace [/ICCBased ");
            try pdf.out.integer(SRGB_ICC_OBJECT);
            try pdf.out.write(" 0 R] /Coords [");
            try pdf.out.float(gradient.x1);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.y1);
            try pdf.out.write(" 0 ");
            try pdf.out.float(gradient.x2);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.y2);
            try pdf.out.byte(' ');
            try pdf.out.float(gradient.radius);
        },
    }
    try pdf.out.write("] /Function ");
    try pdf.out.integer(function);
    try pdf.out.write(" 0 R /Extend [true true] >>\nendobj\n");
}

fn writeColorArray(out: *Writer, color: Color) Error!void {
    try out.write("[");
    try out.float(color.red);
    try out.byte(' ');
    try out.float(color.green);
    try out.byte(' ');
    try out.float(color.blue);
    try out.write("]");
}

fn metadataObject(pdf: *PdfWriter, number: usize) Error!void {
    try pdf.beginObject(number);
    try pdf.out.write("<< /Type /Metadata /Subtype /XML /Length ");
    try pdf.out.integer(XMP_METADATA.len);
    try pdf.out.write(" >>\nstream\n");
    try pdf.out.write(XMP_METADATA);
    try pdf.out.write("\nendstream\nendobj\n");
}

fn iccObject(pdf: *PdfWriter, number: usize) Error!void {
    try pdf.beginObject(number);
    try pdf.out.write("<< /N 3 /Length ");
    try pdf.out.integer(SRGB_ICC.len);
    try pdf.out.write(" >>\nstream\n");
    try pdf.out.write(SRGB_ICC);
    try pdf.out.write("\nendstream\nendobj\n");
}

// ---------------------------------------------------------------------------
// Gradients, style, transforms, and SVG value parsing

fn collectGradients(input: []const u8) Error!void {
    var cursor: usize = 0;
    try skipXmlDeclaration(input, &cursor);
    var active: ?usize = null;
    while (cursor < input.len) {
        if (input[cursor] != '<') {
            cursor += 1;
            continue;
        }
        const maybe_tag = try readTagOrComment(input, &cursor);
        const tag = maybe_tag orelse continue;
        if (std.mem.eql(u8, tag.name, "linearGradient") or std.mem.eql(u8, tag.name, "radialGradient")) {
            if (tag.closing) {
                const index = active orelse return error.InvalidSvg;
                const expected = switch (gradients[index].kind) {
                    .linear => "linearGradient",
                    .radial => "radialGradient",
                };
                if (!std.mem.eql(u8, tag.name, expected)) return error.UnsupportedSvg;
                try normalizeGradientStops(&gradients[index]);
                active = null;
            } else {
                if (active != null or tag.self_closing or gradient_count == gradients.len) return error.InvalidSvg;
                const kind: GradientKind = if (std.mem.eql(u8, tag.name, "linearGradient")) .linear else .radial;
                const id = (try tag.value("id")) orelse return error.InvalidSvg;
                if (id.len == 0 or try tag.value("href") != null or try tag.value("gradientTransform") != null) return error.UnsupportedSvg;
                const units = (try tag.value("gradientUnits")) orelse return error.UnsupportedSvg;
                if (!std.mem.eql(u8, units, "userSpaceOnUse")) return error.UnsupportedSvg;
                for (gradients[0..gradient_count]) |gradient| if (std.mem.eql(u8, gradient.id, id)) return error.InvalidSvg;
                var gradient = Gradient{ .id = id, .kind = kind };
                switch (kind) {
                    .linear => {
                        gradient.x1 = try requiredNumber(&tag, "x1");
                        gradient.y1 = try requiredNumber(&tag, "y1");
                        gradient.x2 = try requiredNumber(&tag, "x2");
                        gradient.y2 = try requiredNumber(&tag, "y2");
                    },
                    .radial => {
                        gradient.x1 = try requiredNumber(&tag, "cx");
                        gradient.y1 = try requiredNumber(&tag, "cy");
                        gradient.x2 = gradient.x1;
                        gradient.y2 = gradient.y1;
                        gradient.radius = try requiredNumber(&tag, "r");
                        if (gradient.radius < 0) return error.InvalidSvg;
                        if (try tag.value("fx")) |value| if (try parseLength(value) != gradient.x1) return error.UnsupportedSvg;
                        if (try tag.value("fy")) |value| if (try parseLength(value) != gradient.y1) return error.UnsupportedSvg;
                    },
                }
                gradients[gradient_count] = gradient;
                active = gradient_count;
                gradient_count += 1;
            }
            continue;
        }
        if (std.mem.eql(u8, tag.name, "stop")) {
            const index = active orelse continue;
            if (tag.closing or !tag.self_closing or try tag.value("style") != null or try tag.value("stop-opacity") != null) return error.UnsupportedSvg;
            var gradient = &gradients[index];
            if (gradient.stop_count == MAX_SVG_GRADIENT_STOPS) return error.UnsupportedSvg;
            const offset = try parseGradientOffset((try tag.value("offset")) orelse return error.InvalidSvg);
            if (gradient.stop_count != 0 and offset <= gradient.stops[gradient.stop_count - 1].offset) return error.UnsupportedSvg;
            gradient.stops[gradient.stop_count] = .{ .offset = offset, .color = try parseColor((try tag.value("stop-color")) orelse return error.InvalidSvg) };
            gradient.stop_count += 1;
            continue;
        }
        if (active != null and !tag.closing) return error.UnsupportedSvg;
    }
    if (active != null) return error.InvalidSvg;
}

fn parseGradientOffset(value: []const u8) Error!f32 {
    const percent = std.mem.endsWith(u8, value, "%");
    const number = try parseLength(if (percent) value[0 .. value.len - 1] else value);
    const offset = if (percent) number / 100.0 else number;
    if (offset < 0 or offset > 1) return error.InvalidSvg;
    return offset;
}

fn normalizeGradientStops(gradient: *Gradient) Error!void {
    if (gradient.stop_count == 0) return error.UnsupportedSvg;
    if (gradient.stops[0].offset > 0) {
        var index = gradient.stop_count;
        while (index > 0) {
            index -= 1;
            gradient.stops[index + 1] = gradient.stops[index];
        }
        gradient.stops[0] = .{ .offset = 0, .color = gradient.stops[1].color };
        gradient.stop_count += 1;
    }
    if (gradient.stops[gradient.stop_count - 1].offset < 1) {
        gradient.stops[gradient.stop_count] = .{ .offset = 1, .color = gradient.stops[gradient.stop_count - 1].color };
        gradient.stop_count += 1;
    }
    if (gradient.stop_count == 1) return error.UnsupportedSvg;
}

fn parseFontWeight(value: []const u8) Error!u16 {
    if (std.mem.eql(u8, value, "normal")) return 400;
    if (std.mem.eql(u8, value, "bold")) return 700;
    const parsed = std.fmt.parseInt(u16, value, 10) catch return error.UnsupportedSvg;
    if (parsed < 1 or parsed > 1000) return error.UnsupportedSvg;
    return parsed;
}

fn parseFontStyle(value: []const u8) Error!FontStyle {
    if (std.mem.eql(u8, value, "normal")) return .normal;
    if (std.mem.eql(u8, value, "italic")) return .italic;
    if (std.mem.eql(u8, value, "oblique")) return .oblique;
    return error.UnsupportedSvg;
}

fn parseTextAnchor(value: []const u8) Error!TextAnchor {
    if (std.mem.eql(u8, value, "start")) return .start;
    if (std.mem.eql(u8, value, "middle")) return .middle;
    if (std.mem.eql(u8, value, "end")) return .end;
    return error.UnsupportedSvg;
}

fn parseLineCap(value: []const u8) Error!LineCap {
    if (std.mem.eql(u8, value, "butt")) return .butt;
    if (std.mem.eql(u8, value, "round")) return .round;
    if (std.mem.eql(u8, value, "square")) return .square;
    return error.UnsupportedSvg;
}

fn parseLineJoin(value: []const u8) Error!LineJoin {
    if (std.mem.eql(u8, value, "miter")) return .miter;
    if (std.mem.eql(u8, value, "round")) return .round;
    if (std.mem.eql(u8, value, "bevel")) return .bevel;
    return error.UnsupportedSvg;
}

fn styleFromTag(tag: *const Tag, inherited: Style) Error!Style {
    if (try tag.value("style") != null or
        try tag.value("filter") != null or
        try tag.value("mask") != null or
        try tag.value("clip-path") != null or
        try tag.value("letter-spacing") != null) return error.UnsupportedSvg;
    var style = inherited;
    if (try tag.value("fill")) |value| style.fill = try parsePaint(value);
    if (try tag.value("stroke")) |value| style.stroke = try parsePaint(value);
    if (try tag.value("stroke-width")) |value| style.stroke_width = try parseLength(value);
    if (try tag.value("stroke-linecap")) |value| style.stroke_linecap = try parseLineCap(value);
    if (try tag.value("stroke-linejoin")) |value| style.stroke_linejoin = try parseLineJoin(value);
    if (try tag.value("fill-opacity")) |value| style.fill_opacity = try parseOpacity(value);
    if (try tag.value("stroke-opacity")) |value| style.stroke_opacity = try parseOpacity(value);
    if (try tag.value("font-family")) |value| style.font_family = value;
    if (try tag.value("font-weight")) |value| style.font_weight = try parseFontWeight(value);
    if (try tag.value("font-style")) |value| style.font_style = try parseFontStyle(value);
    if (try tag.value("font-size")) |value| style.font_size = try parseLength(value);
    if (try tag.value("text-anchor")) |value| style.text_anchor = try parseTextAnchor(value);
    if (style.stroke_width < 0) return error.InvalidSvg;
    return style;
}

fn paint(out: *Writer, style: Style) Error!void {
    try applyOpacity(out, style.fill_opacity, style.stroke_opacity);
    switch (style.fill) {
        .none, .gradient => {},
        .color => |color| try setFillColor(out, color),
    }
    switch (style.stroke) {
        .none => {},
        .color => |color| {
            try setStrokeColor(out, color);
            try out.float(style.stroke_width);
            try out.write(" w\n");
            if (style.stroke_linecap != .butt) {
                try out.integer(@intFromEnum(style.stroke_linecap));
                try out.write(" J\n");
            }
            if (style.stroke_linejoin != .miter) {
                try out.integer(@intFromEnum(style.stroke_linejoin));
                try out.write(" j\n");
            }
        },
        .gradient => return error.UnsupportedSvg,
    }
    switch (style.fill) {
        .none => switch (style.stroke) {
            .none => try out.write("n\n"),
            .color => try out.write("S\n"),
            .gradient => return error.UnsupportedSvg,
        },
        .color => switch (style.stroke) {
            .none => try out.write("f\n"),
            .color => try out.write("B\n"),
            .gradient => return error.UnsupportedSvg,
        },
        .gradient => |index| {
            switch (style.stroke) {
                .none => {},
                else => return error.UnsupportedSvg,
            }
            gradients[index].used = true;
            try out.write("q\nW n\n/G");
            try out.integer(index + 1);
            try out.write(" sh\nQ\n");
        },
    }
}

fn opacityFromTag(tag: *const Tag) Error!f32 {
    return if (try tag.value("opacity")) |value| parseOpacity(value) else 1;
}

fn parseOpacity(value: []const u8) Error!f32 {
    const percent = std.mem.endsWith(u8, value, "%");
    const opacity = try parseLength(if (percent) value[0 .. value.len - 1] else value);
    const result = if (percent) opacity / 100.0 else opacity;
    if (result < 0 or result > 1) return error.InvalidSvg;
    return result;
}

fn applyOpacity(out: *Writer, fill: f32, stroke: f32) Error!void {
    if (fill == 1 and stroke == 1) return;
    const index = try opacityState(fill, stroke);
    try out.write("/GS");
    try out.integer(index + 1);
    try out.write(" gs\n");
}

fn opacityState(fill: f32, stroke: f32) Error!usize {
    for (opacity_states[0..opacity_state_count], 0..) |state, index| {
        if (state.fill == fill and state.stroke == stroke) return index;
    }
    if (opacity_state_count == opacity_states.len) return error.UnsupportedSvg;
    const index = opacity_state_count;
    opacity_states[index] = .{ .fill = fill, .stroke = stroke };
    opacity_state_count += 1;
    return index;
}

fn setColor(out: *Writer, color: Color, cs_op: []const u8, scn_op: []const u8) Error!void {
    try out.write(cs_op);
    try out.float(color.red);
    try out.byte(' ');
    try out.float(color.green);
    try out.byte(' ');
    try out.float(color.blue);
    try out.write(scn_op);
}

fn setFillColor(out: *Writer, color: Color) Error!void {
    try setColor(out, color, "/CS0 cs\n", " scn\n");
}

fn setStrokeColor(out: *Writer, color: Color) Error!void {
    try setColor(out, color, "/CS0 CS\n", " SCN\n");
}

fn parsePaint(value: []const u8) Error!Paint {
    if (std.mem.eql(u8, value, "none")) return .none;
    if (value.len >= 7 and std.mem.startsWith(u8, value, "url(#") and value[value.len - 1] == ')') {
        const id = value[5 .. value.len - 1];
        for (gradients[0..gradient_count], 0..) |gradient, index| if (std.mem.eql(u8, gradient.id, id)) return .{ .gradient = index };
        return error.UnsupportedSvg;
    }
    return .{ .color = try parseColor(value) };
}

fn beginTransform(out: *Writer, mat: Mat) Error!void {
    try out.write("q\n");
    try out.float(mat.a);
    try out.byte(' ');
    try out.float(mat.b);
    try out.byte(' ');
    try out.float(mat.c);
    try out.byte(' ');
    try out.float(mat.d);
    try out.byte(' ');
    try out.float(mat.e);
    try out.byte(' ');
    try out.float(mat.f);
    try out.write(" cm\n");
}

fn transformFromTag(tag: *const Tag) Error!Mat {
    const value = (try tag.value("transform")) orelse return .{};
    var cursor: usize = 0;
    var result = Mat{};
    while (true) {
        skipWhitespace(value, &cursor);
        if (cursor == value.len) break;
        const name = readName(value, &cursor);
        if (name.len == 0) return error.InvalidSvg;
        skipWhitespace(value, &cursor);
        if (cursor == value.len or value[cursor] != '(') return error.InvalidSvg;
        cursor += 1;
        var args: [6]f32 = undefined;
        var count: usize = 0;
        while (true) {
            skipNumberSeparators(value, &cursor);
            if (cursor == value.len) return error.InvalidSvg;
            if (value[cursor] == ')') {
                cursor += 1;
                break;
            }
            if (count == args.len) return error.InvalidSvg;
            args[count] = try readNumber(value, &cursor);
            count += 1;
        }
        const next: Mat = if (std.mem.eql(u8, name, "matrix") and count == 6)
            .{ .a = args[0], .b = args[1], .c = args[2], .d = args[3], .e = args[4], .f = args[5] }
        else if (std.mem.eql(u8, name, "translate") and (count == 1 or count == 2))
            .{ .e = args[0], .f = if (count == 2) args[1] else 0 }
        else if (std.mem.eql(u8, name, "scale") and (count == 1 or count == 2))
            .{ .a = args[0], .d = if (count == 2) args[1] else args[0] }
        else if (std.mem.eql(u8, name, "rotate") and (count == 1 or count == 3)) blk: {
            const radians = args[0] * std.math.pi / 180.0;
            const rotation = Mat{ .a = std.math.cos(radians), .b = std.math.sin(radians), .c = -std.math.sin(radians), .d = std.math.cos(radians) };
            if (count == 1) break :blk rotation;
            break :blk matMultiply(matMultiply(.{ .e = args[1], .f = args[2] }, rotation), .{ .e = -args[1], .f = -args[2] });
        } else return error.UnsupportedSvg;
        result = matMultiply(result, next);
    }
    return result;
}

fn matMultiply(left: Mat, right: Mat) Mat {
    return .{
        .a = left.a * right.a + left.c * right.b,
        .b = left.b * right.a + left.d * right.b,
        .c = left.a * right.c + left.c * right.d,
        .d = left.b * right.c + left.d * right.d,
        .e = left.a * right.e + left.c * right.f + left.e,
        .f = left.b * right.e + left.d * right.f + left.f,
    };
}

fn parseColor(value: []const u8) Error!Color {
    if (value.len == 4 and value[0] == '#') {
        return .{ .red = @as(f32, @floatFromInt(try hex(value[1]))) / 15.0, .green = @as(f32, @floatFromInt(try hex(value[2]))) / 15.0, .blue = @as(f32, @floatFromInt(try hex(value[3]))) / 15.0 };
    }
    if (value.len != 7 or value[0] != '#') return error.UnsupportedSvg;
    return .{ .red = @as(f32, @floatFromInt((try hex(value[1])) * 16 + try hex(value[2]))) / 255.0, .green = @as(f32, @floatFromInt((try hex(value[3])) * 16 + try hex(value[4]))) / 255.0, .blue = @as(f32, @floatFromInt((try hex(value[5])) * 16 + try hex(value[6]))) / 255.0 };
}

fn hex(value: u8) Error!u8 {
    return switch (value) {
        '0'...'9' => value - '0',
        'a'...'f' => value - 'a' + 10,
        'A'...'F' => value - 'A' + 10,
        else => error.InvalidSvg,
    };
}

fn point(out: *Writer, x: f32, y: f32, suffix: []const u8) Error!void {
    try out.float(x);
    try out.byte(' ');
    try out.float(y);
    try out.write(suffix);
}

fn curve(out: *Writer, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) Error!void {
    try out.float(x1);
    try out.byte(' ');
    try out.float(y1);
    try out.byte(' ');
    try out.float(x2);
    try out.byte(' ');
    try out.float(y2);
    try out.byte(' ');
    try out.float(x);
    try out.byte(' ');
    try out.float(y);
    try out.write(" c\n");
}

fn requiredNumber(tag: *const Tag, name: []const u8) Error!f32 {
    return parseLength((try tag.value(name)) orelse return error.InvalidSvg);
}

fn optionalNumber(tag: *const Tag, name: []const u8, fallback: f32) Error!f32 {
    return if (try tag.value(name)) |value| parseLength(value) else fallback;
}

fn parseLength(value: []const u8) Error!f32 {
    const number = std.fmt.parseFloat(f32, if (std.mem.endsWith(u8, value, "px")) value[0 .. value.len - 2] else value) catch return error.InvalidSvg;
    if (!std.math.isFinite(number)) return error.InvalidSvg;
    return number;
}

fn readNumber(input: []const u8, cursor: *usize) Error!f32 {
    skipNumberSeparators(input, cursor);
    const start = cursor.*;
    if (cursor.* < input.len and (input[cursor.*] == '+' or input[cursor.*] == '-')) cursor.* += 1;
    var digits = false;
    while (cursor.* < input.len and input[cursor.*] >= '0' and input[cursor.*] <= '9') : (cursor.* += 1) digits = true;
    if (cursor.* < input.len and input[cursor.*] == '.') {
        cursor.* += 1;
        while (cursor.* < input.len and input[cursor.*] >= '0' and input[cursor.*] <= '9') : (cursor.* += 1) digits = true;
    }
    if (!digits) return error.InvalidSvg;
    if (cursor.* < input.len and (input[cursor.*] == 'e' or input[cursor.*] == 'E')) {
        cursor.* += 1;
        if (cursor.* < input.len and (input[cursor.*] == '+' or input[cursor.*] == '-')) cursor.* += 1;
        const exponent_start = cursor.*;
        while (cursor.* < input.len and input[cursor.*] >= '0' and input[cursor.*] <= '9') : (cursor.* += 1) {}
        if (cursor.* == exponent_start) return error.InvalidSvg;
    }
    const value = std.fmt.parseFloat(f32, input[start..cursor.*]) catch return error.InvalidSvg;
    if (!std.math.isFinite(value)) return error.InvalidSvg;
    return value;
}

fn readTextCodepoint(input: []const u8, cursor: *usize) Error!u32 {
    if (input[cursor.*] == '&') {
        if (cursor.* + 3 < input.len and input[cursor.* + 1] == '#') {
            const semi = std.mem.indexOfScalarPos(u8, input, cursor.* + 2, ';') orelse return error.InvalidSvg;
            const digits = input[cursor.* + 2 .. semi];
            if (digits.len == 0) return error.InvalidSvg;
            const codepoint = if (digits[0] == 'x' or digits[0] == 'X')
                std.fmt.parseInt(u32, digits[1..], 16) catch return error.InvalidSvg
            else
                std.fmt.parseInt(u32, digits, 10) catch return error.InvalidSvg;
            if (codepoint == 0 or codepoint > 0x10ffff or (codepoint >= 0xd800 and codepoint <= 0xdfff)) return error.InvalidSvg;
            cursor.* = semi + 1;
            return codepoint;
        }
        const entities = [_]struct { text: []const u8, codepoint: u32 }{
            .{ .text = "&amp;", .codepoint = '&' },
            .{ .text = "&lt;", .codepoint = '<' },
            .{ .text = "&gt;", .codepoint = '>' },
            .{ .text = "&quot;", .codepoint = '\"' },
            .{ .text = "&apos;", .codepoint = '\'' },
        };
        for (entities) |entity| if (cursor.* + entity.text.len <= input.len and std.mem.eql(u8, input[cursor.*..][0..entity.text.len], entity.text)) {
            cursor.* += entity.text.len;
            return entity.codepoint;
        };
        return error.UnsupportedSvg;
    }
    const sequence = std.unicode.utf8ByteSequenceLength(input[cursor.*]) catch return error.InvalidSvg;
    if (cursor.* + sequence > input.len) return error.InvalidSvg;
    const codepoint = std.unicode.utf8Decode(input[cursor.*..][0..sequence]) catch return error.InvalidSvg;
    cursor.* += sequence;
    return codepoint;
}

fn onlyWhitespace(input: []const u8) bool {
    for (input) |byte| if (byte != ' ' and byte != '\n' and byte != '\r' and byte != '\t') return false;
    return true;
}

fn skipWhitespace(input: []const u8, cursor: *usize) void {
    while (cursor.* < input.len and (input[cursor.*] == ' ' or input[cursor.*] == '\n' or input[cursor.*] == '\r' or input[cursor.*] == '\t')) : (cursor.* += 1) {}
}

fn skipNumberSeparators(input: []const u8, cursor: *usize) void {
    while (cursor.* < input.len and (input[cursor.*] == ' ' or input[cursor.*] == '\n' or input[cursor.*] == '\r' or input[cursor.*] == '\t' or input[cursor.*] == ',')) : (cursor.* += 1) {}
}

fn readName(input: []const u8, cursor: *usize) []const u8 {
    const start = cursor.*;
    while (cursor.* < input.len and ((input[cursor.*] >= 'a' and input[cursor.*] <= 'z') or (input[cursor.*] >= 'A' and input[cursor.*] <= 'Z') or (input[cursor.*] >= '0' and input[cursor.*] <= '9') or input[cursor.*] == '-' or input[cursor.*] == '_' or input[cursor.*] == ':')) : (cursor.* += 1) {}
    return input[start..cursor.*];
}

fn isPathCommand(value: u8) bool {
    return switch (value) {
        'M', 'm', 'L', 'l', 'H', 'h', 'V', 'v', 'C', 'c', 'Q', 'q', 'Z', 'z', 'S', 's', 'T', 't', 'A', 'a' => true,
        else => false,
    };
}

fn hasNumber(input: []const u8, position: usize) bool {
    var cursor = position;
    skipNumberSeparators(input, &cursor);
    return cursor < input.len and ((input[cursor] >= '0' and input[cursor] <= '9') or input[cursor] == '+' or input[cursor] == '-' or input[cursor] == '.');
}

// ---------------------------------------------------------------------------
// Tests

const testing = std.testing;

fn writeMultipartTestBody(parts: []const [2][]const u8, closing_crlf: bool) usize {
    const boundary = input_content_type[RELATED_PREFIX.len..];
    var n: usize = 0;
    for (parts) |part| {
        for ([_][]const u8{ "--", boundary, "\r\n", part[0], "\r\n\r\n", part[1], "\r\n" }) |piece| {
            @memcpy(input_buf[n..][0..piece.len], piece);
            n += piece.len;
        }
    }
    for ([_][]const u8{ "--", boundary, "--", if (closing_crlf) "\r\n" else "" }) |piece| {
        @memcpy(input_buf[n..][0..piece.len], piece);
        n += piece.len;
    }
    return n;
}

fn setTestBoundary(uuid: []const u8) void {
    @memcpy(input_content_type[RELATED_PREFIX.len + 5 ..], uuid);
}

test "converts vector-only SVG without font parts" {
    const svg = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><svg width=\"96\" height=\"48\"><rect x=\"4\" y=\"4\" width=\"88\" height=\"40\" rx=\"8\" fill=\"#fed\" stroke=\"#123\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>";
    const n = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", svg }}, true);
    const size = try renderMultipart(input_buf[0..n], &output_buf);
    const pdf = output_buf[0..size];
    try testing.expect(std.mem.startsWith(u8, pdf, "%PDF-1.7\n"));
    try testing.expect(std.mem.indexOf(u8, pdf, "/S /GTS_PDFA1") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "/ICCBased 6 0 R") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "1 J\n1 j\n") != null);
    try testing.expect(std.mem.indexOf(u8, pdf, "/FontFile2") == null);
    try testing.expect(std.mem.indexOf(u8, pdf, "/DeviceRGB") == null);
}

test "reads replaced boundary UUID and rejects mismatched framing" {
    const svg = "<svg width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" fill=\"#000\"/></svg>";
    setTestBoundary("12345678-90ab-cdef-1234-567890abcdef");
    defer setTestBoundary("00000000-0000-0000-0000-000000000000");
    const n = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", svg }}, false);
    const size = try renderMultipart(input_buf[0..n], &output_buf);
    try testing.expect(size > 100);

    setTestBoundary("ffffffff-90ab-cdef-1234-567890abcdef");
    try testing.expectError(error.InvalidMultipart, renderMultipart(input_buf[0..n], &output_buf));
}

test "rejects text without supplied fonts and recovers on next valid call" {
    const svg_text = "<svg width=\"96\" height=\"48\"><text x=\"10\" y=\"30\" font-size=\"12\">Hi</text></svg>";
    const n1 = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", svg_text }}, true);
    try testing.expectError(error.UnsupportedSvg, renderMultipart(input_buf[0..n1], &output_buf));

    const svg_ok = "<svg width=\"96\" height=\"48\"><circle cx=\"24\" cy=\"24\" r=\"12\" fill=\"#f00\"/></svg>";
    const n2 = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", svg_ok }}, true);
    const size = try renderMultipart(input_buf[0..n2], &output_buf);
    try testing.expect(std.mem.startsWith(u8, output_buf[0..size], "%PDF-1.7\n"));
}

test "rejects bad multipart headers, Content-Transfer-Encoding, and invalid font bytes" {
    const svg = "<svg width=\"10\" height=\"10\"/>";
    const bad_root = writeMultipartTestBody(&.{.{ "Content-Type: text/html", svg }}, true);
    try testing.expectError(error.InvalidMultipart, renderMultipart(input_buf[0..bad_root], &output_buf));

    const bad_cte = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml\r\nContent-Transfer-Encoding: base64", svg }}, true);
    try testing.expectError(error.InvalidMultipart, renderMultipart(input_buf[0..bad_cte], &output_buf));

    const bad_part_type = writeMultipartTestBody(&.{ .{ "Content-Type: image/svg+xml", svg }, .{ "Content-Type: font/woff2", "wOF2" } }, true);
    try testing.expectError(error.InvalidMultipart, renderMultipart(input_buf[0..bad_part_type], &output_buf));

    const bad_font = writeMultipartTestBody(&.{ .{ "Content-Type: image/svg+xml", svg }, .{ "Content-Type: font/ttf", "not a font" } }, true);
    try testing.expectError(error.InvalidFont, renderMultipart(input_buf[0..bad_font], &output_buf));
}

test "formats negative fractional floats accurately" {
    var buf: [32]u8 = undefined;
    var w = Writer{ .bytes = &buf };
    try w.float(-0.5);
    try testing.expectEqualStrings("-0.500", buf[0..w.index]);
    w.index = 0;
    try w.float(-0.0001);
    try testing.expectEqualStrings("0.000", buf[0..w.index]);
    w.index = 0;
    try w.float(123.4567);
    try testing.expectEqualStrings("123.457", buf[0..w.index]);
}

test "CSS Fonts 4 weight distance ranks weights per section 5.2" {
    // Exact match always wins.
    try testing.expectEqual(@as(u32, 0), cssWeightDistance(400, 400));
    try testing.expectEqual(@as(u32, 0), cssWeightDistance(500, 500));
    try testing.expectEqual(@as(u32, 0), cssWeightDistance(700, 700));
    // [400, 500] inclusive:
    // For 400 (normal): 401..500 ascending, then <400 descending, then >500 ascending.
    try testing.expect(cssWeightDistance(500, 400) < cssWeightDistance(300, 400));
    try testing.expect(cssWeightDistance(300, 400) < cssWeightDistance(600, 400));
    try testing.expect(cssWeightDistance(611, 400) < cssWeightDistance(800, 400));
    // For 500: <500 descending beats >500 ascending.
    try testing.expect(cssWeightDistance(400, 500) < cssWeightDistance(600, 500));
    try testing.expect(cssWeightDistance(450, 500) < cssWeightDistance(400, 500));
    // For 450: 451..500 ascending, then <450 descending, then >500 ascending.
    try testing.expect(cssWeightDistance(500, 450) < cssWeightDistance(400, 450));
    try testing.expect(cssWeightDistance(400, 450) < cssWeightDistance(600, 450));
    // For <400: lighter beats heavier.
    try testing.expect(cssWeightDistance(200, 300) < cssWeightDistance(400, 300));
    // For >500: heavier beats lighter (Shantell Sans Regular 611 vs Bold 800).
    try testing.expect(cssWeightDistance(800, 700) < cssWeightDistance(611, 700));
}

test "CSS style ranking distinguishes italic and oblique independently of order" {
    try testing.expect(cssStylePenalty(.italic, .italic) < cssStylePenalty(.oblique, .italic));
    try testing.expect(cssStylePenalty(.oblique, .italic) < cssStylePenalty(.normal, .italic));
    try testing.expect(cssStylePenalty(.oblique, .oblique) < cssStylePenalty(.italic, .oblique));
    try testing.expect(cssStylePenalty(.italic, .oblique) < cssStylePenalty(.normal, .oblique));
    try testing.expect(cssStylePenalty(.normal, .normal) < cssStylePenalty(.oblique, .normal));
    try testing.expect(cssStylePenalty(.oblique, .normal) < cssStylePenalty(.italic, .normal));
}

test "PDF name deduplication avoids existing suffixed names without polluting matching" {
    loaded_fonts[0] = .{ .bytes = "", .font = undefined };
    @memcpy(loaded_fonts[0].pdf_name.buf[0..3], "Foo");
    loaded_fonts[0].pdf_name.len = 3;
    @memcpy(loaded_fonts[0].ps_name.buf[0..3], "Foo");
    loaded_fonts[0].ps_name.len = 3;

    loaded_fonts[1] = .{ .bytes = "", .font = undefined };
    @memcpy(loaded_fonts[1].pdf_name.buf[0..5], "Foo_2");
    loaded_fonts[1].pdf_name.len = 5;

    var third = ShortName{};
    @memcpy(third.buf[0..3], "Foo");
    third.len = 3;
    ensureUniquePdfName(&third, 2);
    try testing.expectEqualStrings("Foo_3", third.slice());

    // Fabricated or deduplicated pdf_name must not match font-family lookup.
    try testing.expect(!fontMatchesFamily(&loaded_fonts[1], "Foo_2"));
    try testing.expect(fontMatchesFamily(&loaded_fonts[0], "Foo"));
}

test "accepts self-closing root svg and rejects unsupported defs and attributes" {
    const empty_svg = "<svg width=\"10\" height=\"10\"/>";
    const n_ok = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", empty_svg }}, true);
    const size = try renderMultipart(input_buf[0..n_ok], &output_buf);
    try testing.expect(std.mem.startsWith(u8, output_buf[0..size], "%PDF-1.7\n"));

    const trailing_svg = "<svg width=\"10\" height=\"10\"/><rect width=\"5\" height=\"5\"/>";
    const n_trail = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", trailing_svg }}, true);
    try testing.expectError(error.InvalidSvg, renderMultipart(input_buf[0..n_trail], &output_buf));

    const unsupported_cases = [_][]const u8{
        "<svg width=\"10\" height=\"10\"><defs><filter id=\"f\"/></defs></svg>",
        "<svg width=\"10\" height=\"10\"><defs><mask id=\"m\"/></defs></svg>",
        "<svg width=\"10\" height=\"10\"><defs><clipPath id=\"c\"/></defs></svg>",
        "<svg width=\"10\" height=\"10\"><rect width=\"5\" height=\"5\" filter=\"url(#f)\"/></svg>",
        "<svg width=\"10\" height=\"10\"><rect width=\"5\" height=\"5\" mask=\"url(#m)\"/></svg>",
        "<svg width=\"10\" height=\"10\"><rect width=\"5\" height=\"5\" clip-path=\"url(#c)\"/></svg>",
        "<svg width=\"10\" height=\"10\" letter-spacing=\"1\"><rect width=\"5\" height=\"5\"/></svg>",
        "<svg width=\"10\" height=\"10\"><g letter-spacing=\"1\"><rect width=\"5\" height=\"5\"/></g></svg>",
    };
    for (unsupported_cases) |svg| {
        const n = writeMultipartTestBody(&.{.{ "Content-Type: image/svg+xml", svg }}, true);
        try testing.expectError(error.UnsupportedSvg, renderMultipart(input_buf[0..n], &output_buf));
    }
}

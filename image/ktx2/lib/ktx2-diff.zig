//! Shared `multipart/related` KTX2 pair parser, pixel comparison helpers, and
//! direct JSON formatting utilities for canonical RGBA8 sRGB KTX2 diff
//! components.

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");

pub const INPUT_CAP: usize = 64 * 1024 * 1024;
pub const MAX_NEIGHBORHOOD_RADIUS: u32 = 2;
pub const FAILURE_MODES: u32 = 2;

pub const MODE_MALFORMED: u32 = 0;
pub const MODE_DIMENSION_MISMATCH: u32 = 1;

pub const RELATED_PREFIX = "multipart/related;type=\"image/ktx2\";boundary=";
pub const DEFAULT_BOUNDARY = "uuid-00000000-0000-0000-0000-000000000000";
pub const DEFAULT_INPUT_CONTENT_TYPE = RELATED_PREFIX ++ DEFAULT_BOUNDARY;
pub const KTX2_MEDIA_TYPE = "image/ktx2";

pub const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

pub const Failure = struct {
    offset: usize,
    mode: u32,

    pub fn encode(self: Failure) u32 {
        return @intCast(self.offset * FAILURE_MODES + self.mode);
    }
};

pub const Pair = struct {
    width: usize,
    height: usize,
    actual_bytes: []u8,
    expected_bytes: []const u8,
    actual_pixels: []u8,
    expected_pixels: []const u8,
};

pub const PairOutcome = union(enum) {
    ok: Pair,
    failed: Failure,
};

pub const Rgba = [4]u8;

pub const PixelClass = enum {
    exact,
    within_tolerance,
    aa_tolerated,
    mismatch,
};

pub const PixelVerdict = struct {
    class: PixelClass,
    direct_diff: u8,
    neighborhood_diff: u8,
};

fn isLowerHex(byte: u8) bool {
    return (byte >= '0' and byte <= '9') or (byte >= 'a' and byte <= 'f');
}

fn toLowerAscii(byte: u8) u8 {
    return if (byte >= 'A' and byte <= 'Z') byte + ('a' - 'A') else byte;
}

fn eqlBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn eqlIgnoreCaseAscii(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (toLowerAscii(a[i]) != toLowerAscii(b[i])) return false;
    }
    return true;
}

fn matchesAt(haystack: []const u8, pos: usize, needle: []const u8) bool {
    if (pos > haystack.len or needle.len > haystack.len - pos) return false;
    var mismatches: usize = 0;
    var i: usize = 0;
    while (i < needle.len) : (i += 1) {
        if (haystack[pos + i] != needle[i]) mismatches += 1;
    }
    return mismatches == 0;
}

fn trimAsciiSpace(bytes: []const u8) []const u8 {
    var start: usize = 0;
    while (start < bytes.len) : (start += 1) {
        if (bytes[start] != ' ' and bytes[start] != '\t') break;
    }
    var end: usize = bytes.len;
    while (end > start) : (end -= 1) {
        if (bytes[end - 1] != ' ' and bytes[end - 1] != '\t') break;
    }
    return bytes[start..end];
}

fn findByte(bytes: []const u8, target: u8) ?usize {
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        if (bytes[i] == target) return i;
    }
    return null;
}

/// Reads the host-writable boundary slot from `content_type` using volatile
/// loads so a host-patched UUID is observed on every `render` call.
pub fn readBoundary(content_type: []u8, out: *[DEFAULT_BOUNDARY.len]u8) ?[]const u8 {
    if (content_type.len != DEFAULT_INPUT_CONTENT_TYPE.len) return null;
    const slot = content_type[RELATED_PREFIX.len..];
    var i: usize = 0;
    while (i < DEFAULT_BOUNDARY.len) : (i += 1) {
        out[i] = @as(*volatile u8, @ptrCast(&slot[i])).*;
    }
    if (!eqlBytes(out[0..5], "uuid-")) return null;
    var j: usize = 0;
    while (j < 36) : (j += 1) {
        const byte = out[5 + j];
        if (j == 8 or j == 13 or j == 18 or j == 23) {
            if (byte != '-') return null;
        } else if (!isLowerHex(byte)) {
            return null;
        }
    }
    return out;
}

/// Validates a part header block. Every part must declare exactly one
/// `Content-Type` whose media type is `image/ktx2` (optional profile parameters
/// allowed) and must not include `Content-Transfer-Encoding`.
fn headersValid(headers: []const u8) bool {
    var content_types: usize = 0;
    var line_start: usize = 0;
    var skip_next = false;
    const n = headers.len;
    var i: usize = 0;
    while (i <= n) : (i += 1) {
        if (skip_next) {
            skip_next = false;
            line_start = i + 1;
            continue;
        }
        const at_end = i == n;
        const at_crlf = !at_end and i + 1 < n and headers[i] == '\r' and headers[i + 1] == '\n';
        if (!at_end and !at_crlf) continue;

        const line = headers[line_start..i];
        const colon = findByte(line, ':') orelse return false;
        const name = trimAsciiSpace(line[0..colon]);
        if (eqlIgnoreCaseAscii(name, "content-transfer-encoding")) return false;
        if (eqlIgnoreCaseAscii(name, "content-type")) {
            content_types += 1;
            const value = line[colon + 1 ..];
            const semi = findByte(value, ';') orelse value.len;
            const media = trimAsciiSpace(value[0..semi]);
            if (!eqlIgnoreCaseAscii(media, KTX2_MEDIA_TYPE)) return false;
        }

        if (at_crlf) {
            skip_next = true;
        } else {
            line_start = n;
        }
    }
    return content_types == 1;
}

noinline fn findHeaderEnd(input: []const u8, start: usize) ?usize {
    if (start > input.len) return null;
    var i: usize = start;
    while (i < input.len) : (i += 1) {
        if (input[i] == '\r' and i + 3 < input.len and
            input[i + 1] == '\n' and input[i + 2] == '\r' and input[i + 3] == '\n')
        {
            return i;
        }
    }
    return null;
}

noinline fn findDelimiter(input: []const u8, start: usize, marker: []const u8) ?usize {
    if (start > input.len) return null;
    var i: usize = start;
    while (i < input.len) : (i += 1) {
        if (input[i] == '\r' and matchesAt(input, i, marker)) {
            const after = i + marker.len;
            if (after + 2 <= input.len and
                ((input[after] == '\r' and input[after + 1] == '\n') or
                    (input[after] == '-' and input[after + 1] == '-')))
            {
                return i;
            }
        }
    }
    return null;
}

/// Parses a two-part `multipart/related` message whose parts are canonical
/// `VK_FORMAT_R8G8B8A8_SRGB` KTX2 images with identical dimensions.
pub fn parsePair(input: []u8, content_type: []u8) PairOutcome {
    var boundary_buf: [DEFAULT_BOUNDARY.len]u8 = undefined;
    const boundary = readBoundary(content_type, &boundary_buf) orelse
        return .{ .failed = .{ .offset = 0, .mode = MODE_MALFORMED } };

    var opening: [2 + DEFAULT_BOUNDARY.len + 2]u8 = undefined;
    opening[0] = '-';
    opening[1] = '-';
    @memcpy(opening[2..][0..boundary.len], boundary);
    opening[opening.len - 2] = '\r';
    opening[opening.len - 1] = '\n';

    var marker: [4 + DEFAULT_BOUNDARY.len]u8 = undefined;
    marker[0] = '\r';
    marker[1] = '\n';
    marker[2] = '-';
    marker[3] = '-';
    @memcpy(marker[4..], boundary);

    if (!matchesAt(input, 0, &opening)) {
        return .{ .failed = .{ .offset = 0, .mode = MODE_MALFORMED } };
    }

    var bodies: [2][]u8 = undefined;
    var body_starts: [2]usize = undefined;
    var cursor: usize = opening.len;
    var closed = false;

    var part_index: usize = 0;
    while (part_index < 2) : (part_index += 1) {
        const header_end = findHeaderEnd(input, cursor) orelse
            return .{ .failed = .{ .offset = cursor, .mode = MODE_MALFORMED } };
        if (!headersValid(input[cursor..header_end])) {
            return .{ .failed = .{ .offset = cursor, .mode = MODE_MALFORMED } };
        }
        const body_start = header_end + 4;
        const body_end = findDelimiter(input, body_start, &marker) orelse
            return .{ .failed = .{ .offset = body_start, .mode = MODE_MALFORMED } };
        bodies[part_index] = input[body_start..body_end];
        body_starts[part_index] = body_start;

        cursor = body_end + marker.len;
        const is_closing = input[cursor] == '-' and input[cursor + 1] == '-';
        cursor += 2;

        if (part_index == 0) {
            if (is_closing) {
                return .{ .failed = .{ .offset = input.len, .mode = MODE_MALFORMED } };
            }
        } else {
            if (!is_closing) {
                return .{ .failed = .{ .offset = cursor, .mode = MODE_MALFORMED } };
            }
            const rest = input[cursor..];
            if (!(rest.len == 0 or (rest.len == 2 and rest[0] == '\r' and rest[1] == '\n'))) {
                return .{ .failed = .{ .offset = cursor, .mode = MODE_MALFORMED } };
            }
            closed = true;
        }
    }
    if (!closed) {
        return .{ .failed = .{ .offset = input.len, .mode = MODE_MALFORMED } };
    }

    const actual = ktx.parse(bodies[0]) orelse
        return .{ .failed = .{ .offset = body_starts[0], .mode = MODE_MALFORMED } };
    const expected = ktx.parse(bodies[1]) orelse
        return .{ .failed = .{ .offset = body_starts[1], .mode = MODE_MALFORMED } };

    if (actual.width != expected.width or actual.height != expected.height) {
        return .{ .failed = .{ .offset = body_starts[1], .mode = MODE_DIMENSION_MISMATCH } };
    }

    return .{ .ok = .{
        .width = actual.width,
        .height = actual.height,
        .actual_bytes = bodies[0],
        .expected_bytes = bodies[1],
        .actual_pixels = actual.pixels,
        .expected_pixels = expected.pixels,
    } };
}

pub inline fn loadPixel(pixels: []const u8, width: usize, x: usize, y: usize, premultiply: bool) Rgba {
    const off = (y * width + x) * 4;
    const r = pixels[off];
    const g = pixels[off + 1];
    const b = pixels[off + 2];
    const a = pixels[off + 3];
    if (!premultiply) return .{ r, g, b, a };
    if (a == 255) return .{ r, g, b, 255 };
    if (a == 0) return .{ 0, 0, 0, 0 };
    const a32: u32 = a;
    return .{
        @intCast((@as(u32, r) * a32 + 127) / 255),
        @intCast((@as(u32, g) * a32 + 127) / 255),
        @intCast((@as(u32, b) * a32 + 127) / 255),
        a,
    };
}

pub inline fn absDiffU8(a: u8, b: u8) u8 {
    return if (a >= b) a - b else b - a;
}

pub inline fn maxChannelDiff(a: Rgba, b: Rgba) u8 {
    const dr = absDiffU8(a[0], b[0]);
    const dg = absDiffU8(a[1], b[1]);
    const db = absDiffU8(a[2], b[2]);
    const da = absDiffU8(a[3], b[3]);
    return @max(@max(dr, dg), @max(db, da));
}

/// Computes how far `px` falls outside the per-channel `[min, max]` envelope of
/// `other_pixels` in the `(2 * radius + 1)` square around `(x, y)`.
fn neighborhoodDistanceOneWay(
    px: Rgba,
    other_pixels: []const u8,
    width: usize,
    height: usize,
    x: usize,
    y: usize,
    radius: usize,
    premultiply: bool,
) u8 {
    const x_min = if (x > radius) x - radius else 0;
    const y_min = if (y > radius) y - radius else 0;
    const x_max = @min(width - 1, x + radius);
    const y_max = @min(height - 1, y + radius);

    var min_c: Rgba = .{ 255, 255, 255, 255 };
    var max_c: Rgba = .{ 0, 0, 0, 0 };

    var ny: usize = y_min;
    while (ny <= y_max) : (ny += 1) {
        var nx: usize = x_min;
        while (nx <= x_max) : (nx += 1) {
            const p = loadPixel(other_pixels, width, nx, ny, premultiply);
            inline for (0..4) |c| {
                if (p[c] < min_c[c]) min_c[c] = p[c];
                if (p[c] > max_c[c]) max_c[c] = p[c];
            }
        }
    }

    var worst: u8 = 0;
    inline for (0..4) |c| {
        const d: u8 = if (px[c] < min_c[c])
            min_c[c] - px[c]
        else if (px[c] > max_c[c])
            px[c] - max_c[c]
        else
            0;
        if (d > worst) worst = d;
    }
    return worst;
}

/// Classifies pixel `(x, y)` using direct channel tolerance and, when
/// `neighborhood_radius > 0`, a symmetric neighborhood range check.
pub fn classifyPixel(
    actual_pixels: []const u8,
    expected_pixels: []const u8,
    width: usize,
    height: usize,
    x: usize,
    y: usize,
    channel_tolerance: u8,
    neighborhood_radius: usize,
    premultiply: bool,
) PixelVerdict {
    const pa = loadPixel(actual_pixels, width, x, y, premultiply);
    const pb = loadPixel(expected_pixels, width, x, y, premultiply);
    const direct_diff = maxChannelDiff(pa, pb);

    if (direct_diff == 0) {
        return .{ .class = .exact, .direct_diff = 0, .neighborhood_diff = 0 };
    }
    if (direct_diff <= channel_tolerance) {
        return .{ .class = .within_tolerance, .direct_diff = direct_diff, .neighborhood_diff = 0 };
    }
    if (neighborhood_radius == 0) {
        return .{ .class = .mismatch, .direct_diff = direct_diff, .neighborhood_diff = direct_diff };
    }

    const d1 = neighborhoodDistanceOneWay(pa, expected_pixels, width, height, x, y, neighborhood_radius, premultiply);
    const d2 = neighborhoodDistanceOneWay(pb, actual_pixels, width, height, x, y, neighborhood_radius, premultiply);
    const nb_diff = @max(d1, d2);
    if (nb_diff <= channel_tolerance) {
        return .{ .class = .aa_tolerated, .direct_diff = direct_diff, .neighborhood_diff = nb_diff };
    }
    return .{ .class = .mismatch, .direct_diff = direct_diff, .neighborhood_diff = nb_diff };
}

/// Direct fixed-buffer JSON writer with no `std.Io.Writer` indirect calls.
pub const JsonWriter = struct {
    buf: []u8,
    len: usize = 0,

    pub const Error = error{OutputOverflow};

    pub fn append(self: *JsonWriter, bytes: []const u8) Error!void {
        if (self.len > self.buf.len or bytes.len > self.buf.len - self.len) {
            return error.OutputOverflow;
        }
        @memcpy(self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    pub fn appendByte(self: *JsonWriter, byte: u8) Error!void {
        if (self.len >= self.buf.len) return error.OutputOverflow;
        self.buf[self.len] = byte;
        self.len += 1;
    }

    pub fn appendBool(self: *JsonWriter, value: bool) Error!void {
        try self.append(if (value) "true" else "false");
    }

    pub fn appendU64(self: *JsonWriter, value: u64) Error!void {
        var digits: [20]u8 = undefined;
        var count: usize = 0;
        var remaining = value;
        var step: usize = 0;
        while (step < 20) : (step += 1) {
            digits[19 - count] = @intCast('0' + (remaining % 10));
            count += 1;
            remaining /= 10;
            if (remaining == 0) break;
        }
        try self.append(digits[20 - count ..]);
    }

    /// Formats a bounded finite `f64` with up to 6 fractional digits, trimming
    /// trailing zeros. Values must satisfy `|value| <= 1e12`.
    pub fn appendFixed6(self: *JsonWriter, value: f64) Error!void {
        if (!std.math.isFinite(value)) return error.OutputOverflow;
        const scale: f64 = 1_000_000.0;
        const negative = value < 0.0;
        const mag = if (negative) -value else value;
        const clamped = @min(mag, 1_000_000_000_000.0);
        const scaled: u64 = @intFromFloat(@floor(clamped * scale + 0.5));
        if (scaled == 0) {
            try self.appendByte('0');
            return;
        }
        if (negative) try self.appendByte('-');
        const whole = scaled / 1_000_000;
        const frac = scaled % 1_000_000;
        try self.appendU64(whole);
        if (frac == 0) return;

        var frac_digits: [6]u8 = undefined;
        var rem = frac;
        inline for (0..6) |k| {
            frac_digits[5 - k] = @intCast('0' + (rem % 10));
            rem /= 10;
        }
        var end: usize = 6;
        inline for (0..6) |k| {
            const pos = 5 - k;
            if (end == pos + 1 and frac_digits[pos] == '0') end = pos;
        }
        try self.appendByte('.');
        try self.append(frac_digits[0..end]);
    }

    pub fn appendJsonString(self: *JsonWriter, value: []const u8) Error!void {
        try self.appendByte('"');
        var i: usize = 0;
        while (i < value.len) : (i += 1) {
            const c = value[i];
            switch (c) {
                '"' => try self.append("\\\""),
                '\\' => try self.append("\\\\"),
                '\n' => try self.append("\\n"),
                '\r' => try self.append("\\r"),
                '\t' => try self.append("\\t"),
                0x00...0x08, 0x0b, 0x0c, 0x0e...0x1f => {
                    const hex = "0123456789abcdef";
                    try self.append("\\u00");
                    try self.appendByte(hex[c >> 4]);
                    try self.appendByte(hex[c & 0x0f]);
                },
                else => try self.appendByte(c),
            }
        }
        try self.appendByte('"');
    }
};

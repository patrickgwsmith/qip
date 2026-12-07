//! Converts canonical VK_FORMAT_R8G8B8A8_SRGB KTX2 to Kitty graphics protocol
//! escape sequences. Write the output to a terminal that supports the protocol
//! (Kitty, Ghostty, WezTerm, Konsole) to display the image at the cursor.
//!
//! The output transmits raw RGBA (`f=32`) as base64 in 4096-byte chunks with
//! `a=T` (transmit and display) and `q=2` (no terminal replies), so replies do
//! not reach the shell as stray input. The cursor moves past the image, like
//! `kitten icat`. Set the `columns` uniform to scale the image to that many
//! terminal cells wide; 0 (the default) shows it at one image pixel per screen
//! pixel.

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");

/// Base64 characters per escape sequence; the protocol's maximum chunk size.
const CHUNK: usize = 4096;
const MAX_COLUMNS: u32 = 10_000;
const DEFAULT_COLUMNS: u32 = 0;

const MAX_BASE64: usize = (ktx.MAX_PIXELS * 4 + 2) / 3 * 4;
const MAX_CHUNKS: usize = (MAX_BASE64 + CHUNK - 1) / CHUNK;
/// "\x1b_G" + longest first control data + ";" + "\x1b\\".
const MAX_FIRST_OVERHEAD: usize = 3 + "a=T,f=32,s=8192,v=8192,c=10000,q=2,m=1".len + 1 + 2;
/// "\x1b_G" + "m=1;" + "\x1b\\".
const CONTINUATION_OVERHEAD: usize = 3 + 4 + 2;

const INPUT_CAP: usize = ktx.MAX_FILE_SIZE;
const OUTPUT_CAP: usize = MAX_BASE64 + MAX_FIRST_OVERHEAD + (MAX_CHUNKS - 1) * CONTINUATION_OVERHEAD;
const INPUT_CONTENT_TYPE = ktx.CONTENT_TYPE;

const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;
var columns: u32 = DEFAULT_COLUMNS;

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}
export fn input_bytes_cap() u32 {
    return INPUT_CAP;
}
export fn output_utf8_cap() u32 {
    return OUTPUT_CAP;
}
export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr));
}
export fn input_content_type_size() u32 {
    return INPUT_CONTENT_TYPE.len;
}

export fn uniform_set_columns(value: u32) u32 {
    columns = @min(value, MAX_COLUMNS);
    return columns;
}

const Writer = struct {
    index: usize = 0,

    fn bytes(self: *Writer, value: []const u8) void {
        @memcpy(output_buf[self.index..][0..value.len], value);
        self.index += value.len;
    }

    fn decimal(self: *Writer, value: usize) void {
        var digits: [20]u8 = undefined;
        var n = value;
        var count: usize = 0;
        while (true) {
            digits[digits.len - 1 - count] = '0' + @as(u8, @intCast(n % 10));
            count += 1;
            n /= 10;
            if (n == 0) break;
        }
        self.bytes(digits[digits.len - count ..]);
    }
};

/// Encodes three-byte groups starting at `group` into four base64 characters
/// each, padding the final group.
fn encodeGroups(w: *Writer, data: []const u8, first_group: usize, group_count: usize) void {
    var group = first_group;
    const end = first_group + group_count;
    while (group < end) : (group += 1) {
        const offset = group * 3;
        const remaining = data.len - offset;
        const b0: u32 = data[offset];
        const b1: u32 = if (remaining > 1) data[offset + 1] else 0;
        const b2: u32 = if (remaining > 2) data[offset + 2] else 0;
        const triple = (b0 << 16) | (b1 << 8) | b2;
        output_buf[w.index] = ALPHABET[(triple >> 18) & 63];
        output_buf[w.index + 1] = ALPHABET[(triple >> 12) & 63];
        output_buf[w.index + 2] = if (remaining > 1) ALPHABET[(triple >> 6) & 63] else '=';
        output_buf[w.index + 3] = if (remaining > 2) ALPHABET[triple & 63] else '=';
        w.index += 4;
    }
}

fn renderImpl(input_size_in: u32) usize {
    const input_size: usize = input_size_in;
    if (input_size > INPUT_CAP) @trap();
    const image = ktx.parse(input_buf[0..input_size]) orelse @trap();

    const groups_total = (image.pixels.len + 2) / 3;
    const groups_per_chunk = CHUNK / 4;
    const chunk_count = (groups_total + groups_per_chunk - 1) / groups_per_chunk;

    var w: Writer = .{};
    var chunk: usize = 0;
    while (chunk < chunk_count) : (chunk += 1) {
        const first_group = chunk * groups_per_chunk;
        const group_count = @min(groups_per_chunk, groups_total - first_group);
        const more = chunk + 1 < chunk_count;
        w.bytes("\x1b_G");
        if (chunk == 0) {
            w.bytes("a=T,f=32,s=");
            w.decimal(image.width);
            w.bytes(",v=");
            w.decimal(image.height);
            if (columns > 0) {
                w.bytes(",c=");
                w.decimal(columns);
            }
            w.bytes(",q=2,");
        }
        w.bytes(if (more) "m=1;" else "m=0;");
        encodeGroups(&w, image.pixels, first_group, group_count);
        w.bytes("\x1b\\");
    }
    return w.index;
}

/// Renders once, then resets uniforms to their defaults for the next call.
fn renderOnce(input_size_in: u32) usize {
    defer columns = DEFAULT_COLUMNS;
    return renderImpl(input_size_in);
}

export fn render(input_size_in: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    return .{
        .output_size = @intCast(renderOnce(input_size_in)),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

fn loadImage(width: usize, height: usize, pixels: []const u8) u32 {
    const size = ktx.writeHeader(input_buf[0..], width, height) orelse unreachable;
    @memcpy(input_buf[ktx.HEADER_SIZE..size], pixels);
    return @intCast(size);
}

test "writes one escape sequence for a small image" {
    const size = loadImage(2, 1, &[_]u8{ 255, 0, 0, 255, 0, 0, 255, 128 });
    const written = renderImpl(size);
    try std.testing.expectEqualStrings("\x1b_Ga=T,f=32,s=2,v=1,q=2,m=0;/wAA/wAA/4A=\x1b\\", output_buf[0..written]);
}

test "columns uniform adds c and resets after render" {
    const size = loadImage(1, 1, &[_]u8{ 1, 2, 3, 4 });
    try std.testing.expectEqual(@as(u32, 40), uniform_set_columns(40));
    const written = renderOnce(size);
    try std.testing.expectEqualStrings("\x1b_Ga=T,f=32,s=1,v=1,c=40,q=2,m=0;AQIDBA==\x1b\\", output_buf[0..written]);
    try std.testing.expectEqual(DEFAULT_COLUMNS, columns);
}

test "splits large payloads into 4096-character chunks" {
    // 32x32 RGBA is 4096 bytes, which is 5464 base64 characters: two chunks.
    var pixels: [32 * 32 * 4]u8 = undefined;
    for (&pixels, 0..) |*p, i| p.* = @truncate(i * 7);
    const size = loadImage(32, 32, &pixels);
    const out = output_buf[0..renderImpl(size)];

    const first_prefix = "\x1b_Ga=T,f=32,s=32,v=32,q=2,m=1;";
    try std.testing.expect(std.mem.startsWith(u8, out, first_prefix));
    const first_end = first_prefix.len + CHUNK;
    try std.testing.expectEqualStrings("\x1b\\\x1b_Gm=0;", out[first_end .. first_end + 9]);
    try std.testing.expect(std.mem.endsWith(u8, out, "\x1b\\"));

    var decoded: [pixels.len]u8 = undefined;
    var b64: [5464]u8 = undefined;
    @memcpy(b64[0..CHUNK], out[first_prefix.len..first_end]);
    @memcpy(b64[CHUNK..], out[first_end + 9 .. out.len - 2]);
    try std.base64.standard.Decoder.decode(&decoded, &b64);
    try std.testing.expectEqualSlices(u8, &pixels, &decoded);
}

test "output capacity covers the largest image" {
    const width = 5000;
    const height = 5000;
    const groups = (width * height * 4 + 2) / 3;
    const chunks = (groups + CHUNK / 4 - 1) / (CHUNK / 4);
    try std.testing.expect(groups * 4 + MAX_FIRST_OVERHEAD + (chunks - 1) * CONTINUATION_OVERHEAD <= OUTPUT_CAP);
}

//! Block-based Structural Similarity (SSIM) diff for canonical RGBA8 sRGB KTX2
//! pairs sent as `multipart/related`. Evaluates Rec.709 luminance (`Y`), chroma
//! (`Cb`, `Cr`), and alpha (`A`) over tiled blocks and outputs deterministic JSON
//! including the global `score` (`clamp(ssim, 0, 1)`) and the worst local block.
//!
//! Failure modes per input offset (`failure_modes_per_input_offset() == 2`):
//! - mode 0: malformed `multipart/related` framing or invalid KTX2 part
//! - mode 1: actual and expected KTX2 images have different dimensions

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");
const diff = @import("ktx2_diff");

const INPUT_CAP = diff.INPUT_CAP;
const OUTPUT_CAP: usize = 1024;
const OUTPUT_CONTENT_TYPE = "application/json";

const DEFAULT_WINDOW_SIZE: u32 = 8;
const MIN_WINDOW_SIZE: u32 = 2;
const MAX_WINDOW_SIZE: u32 = 16;
const DEFAULT_PREMULTIPLY_ALPHA: u32 = 1;

const C1: f64 = 6.5025; // (0.01 * 255)^2
const C2: f64 = 58.5225; // (0.03 * 255)^2

var input_content_type = diff.DEFAULT_INPUT_CONTENT_TYPE.*;
var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

var uniform_window_size: u32 = DEFAULT_WINDOW_SIZE;
var uniform_premultiply_alpha: u32 = DEFAULT_PREMULTIPLY_ALPHA;

fn resetUniforms() void {
    uniform_window_size = DEFAULT_WINDOW_SIZE;
    uniform_premultiply_alpha = DEFAULT_PREMULTIPLY_ALPHA;
}

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_utf8_cap() u32 {
    return @intCast(OUTPUT_CAP);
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

export fn failure_modes_per_input_offset() u32 {
    return diff.FAILURE_MODES;
}

export fn uniform_set_window_size(value: u32) u32 {
    uniform_window_size = @max(MIN_WINDOW_SIZE, @min(value, MAX_WINDOW_SIZE));
    return uniform_window_size;
}

export fn uniform_set_premultiply_alpha(value: u32) u32 {
    uniform_premultiply_alpha = if (value != 0) 1 else 0;
    return uniform_premultiply_alpha;
}

const ChannelStats = struct {
    sum_a: f64 = 0.0,
    sum_b: f64 = 0.0,
    sum_aa: f64 = 0.0,
    sum_bb: f64 = 0.0,
    sum_ab: f64 = 0.0,

    fn add(self: *ChannelStats, a: f64, b: f64) void {
        self.sum_a += a;
        self.sum_b += b;
        self.sum_aa += a * a;
        self.sum_bb += b * b;
        self.sum_ab += a * b;
    }

    fn ssim(self: ChannelStats, inv_n: f64) f64 {
        const mu_a = self.sum_a * inv_n;
        const mu_b = self.sum_b * inv_n;
        const var_a = @max(0.0, self.sum_aa * inv_n - mu_a * mu_a);
        const var_b = @max(0.0, self.sum_bb * inv_n - mu_b * mu_b);
        const cov_ab = self.sum_ab * inv_n - mu_a * mu_b;
        const num = (2.0 * mu_a * mu_b + C1) * (2.0 * cov_ab + C2);
        const den = (mu_a * mu_a + mu_b * mu_b + C1) * (var_a + var_b + C2);
        return @max(-1.0, @min(1.0, num / den));
    }
};

fn rgbaToYCbCrA(px: diff.Rgba) [4]f64 {
    const r: f64 = @floatFromInt(px[0]);
    const g: f64 = @floatFromInt(px[1]);
    const b: f64 = @floatFromInt(px[2]);
    const a: f64 = @floatFromInt(px[3]);
    const y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    const cb = 128.0 - 0.114572 * r - 0.385428 * g + 0.5 * b;
    const cr = 128.0 + 0.5 * r - 0.454153 * g - 0.045847 * b;
    return .{ y, cb, cr, a };
}

const Outcome = union(enum) {
    ok: []const u8,
    failed: diff.Failure,
};

fn ceilDivWindow(n: usize, ws: u32) usize {
    return switch (ws) {
        2 => (n + 1) / 2,
        3 => (n + 2) / 3,
        4 => (n + 3) / 4,
        5 => (n + 4) / 5,
        6 => (n + 5) / 6,
        7 => (n + 6) / 7,
        8 => (n + 7) / 8,
        9 => (n + 8) / 9,
        10 => (n + 9) / 10,
        11 => (n + 10) / 11,
        12 => (n + 11) / 12,
        13 => (n + 12) / 13,
        14 => (n + 13) / 14,
        15 => (n + 14) / 15,
        else => (n + 15) / 16,
    };
}

fn computeSsim(input: []u8) Outcome {
    const pair = switch (diff.parsePair(input, &input_content_type)) {
        .ok => |p| p,
        .failed => |f| return .{ .failed = f },
    };

    const ws_u32: u32 = @max(MIN_WINDOW_SIZE, @min(uniform_window_size, MAX_WINDOW_SIZE));
    const ws: usize = @intCast(ws_u32);
    const premultiply = uniform_premultiply_alpha != 0;

    const blocks_x = ceilDivWindow(pair.width, ws_u32);
    const blocks_y = ceilDivWindow(pair.height, ws_u32);

    var sum_ssim: f64 = 0.0;
    var sum_luma: f64 = 0.0;
    var sum_chroma: f64 = 0.0;
    var sum_alpha: f64 = 0.0;
    var min_block_ssim: f64 = 2.0;
    var worst_block_x: usize = 0;
    var worst_block_y: usize = 0;

    var by_idx: usize = 0;
    while (by_idx < blocks_y) : (by_idx += 1) {
        const y0 = by_idx * ws;
        const y1 = @min(pair.height, y0 + ws);
        var bx_idx: usize = 0;
        while (bx_idx < blocks_x) : (bx_idx += 1) {
            const x0 = bx_idx * ws;
            const x1 = @min(pair.width, x0 + ws);

            var stats = [_]ChannelStats{.{}} ** 4;
            var count: usize = 0;
            var y: usize = y0;
            while (y < y1) : (y += 1) {
                var x: usize = x0;
                while (x < x1) : (x += 1) {
                    const pa = rgbaToYCbCrA(diff.loadPixel(pair.actual_pixels, pair.width, x, y, premultiply));
                    const pb = rgbaToYCbCrA(diff.loadPixel(pair.expected_pixels, pair.width, x, y, premultiply));
                    inline for (0..4) |c| {
                        stats[c].add(pa[c], pb[c]);
                    }
                    count += 1;
                }
            }

            const inv_n = 1.0 / @as(f64, @floatFromInt(count));
            const s_y = stats[0].ssim(inv_n);
            const s_cb = stats[1].ssim(inv_n);
            const s_cr = stats[2].ssim(inv_n);
            const s_a = stats[3].ssim(inv_n);
            const s_chroma = 0.5 * (s_cb + s_cr);
            const s_block = 0.6 * s_y + 0.15 * s_cb + 0.15 * s_cr + 0.1 * s_a;

            sum_ssim += s_block;
            sum_luma += s_y;
            sum_chroma += s_chroma;
            sum_alpha += s_a;

            if (s_block < min_block_ssim) {
                min_block_ssim = s_block;
                worst_block_x = x0;
                worst_block_y = y0;
            }
        }
    }

    const block_count: u64 = @as(u64, blocks_x) * @as(u64, blocks_y);
    const inv_blocks = 1.0 / @as(f64, @floatFromInt(block_count));
    const ssim = sum_ssim * inv_blocks;
    const ssim_luma = sum_luma * inv_blocks;
    const ssim_chroma = sum_chroma * inv_blocks;
    const ssim_alpha = sum_alpha * inv_blocks;
    const score = @max(0.0, @min(1.0, ssim));

    var w = diff.JsonWriter{ .buf = &output_buf };
    w.append("{\"metric\":\"ssim\",\"score\":") catch @trap();
    w.appendFixed6(score) catch @trap();
    w.append(",\"width\":") catch @trap();
    w.appendU64(pair.width) catch @trap();
    w.append(",\"height\":") catch @trap();
    w.appendU64(pair.height) catch @trap();
    w.append(",\"window_size\":") catch @trap();
    w.appendU64(ws) catch @trap();
    w.append(",\"block_count\":") catch @trap();
    w.appendU64(block_count) catch @trap();
    w.append(",\"ssim\":") catch @trap();
    w.appendFixed6(ssim) catch @trap();
    w.append(",\"ssim_luma\":") catch @trap();
    w.appendFixed6(ssim_luma) catch @trap();
    w.append(",\"ssim_chroma\":") catch @trap();
    w.appendFixed6(ssim_chroma) catch @trap();
    w.append(",\"ssim_alpha\":") catch @trap();
    w.appendFixed6(ssim_alpha) catch @trap();
    w.append(",\"min_block_ssim\":") catch @trap();
    w.appendFixed6(min_block_ssim) catch @trap();
    w.append(",\"worst_block_x\":") catch @trap();
    w.appendU64(worst_block_x) catch @trap();
    w.append(",\"worst_block_y\":") catch @trap();
    w.appendU64(worst_block_y) catch @trap();
    w.appendByte('}') catch @trap();

    return .{ .ok = output_buf[0..w.len] };
}

export fn render(input_size: u32) diff.RenderResult {
    defer resetUniforms();
    if (input_size > INPUT_CAP) @trap();
    return switch (computeSsim(input_buf[0..input_size])) {
        .ok => |out| .{
            .output_size_or_failure = @intCast(out.len),
            .output_ptr = @intCast(@intFromPtr(out.ptr)),
            .failed = 0,
        },
        .failed => |failure| .{
            .output_size_or_failure = failure.encode(),
            .output_ptr = 0,
            .failed = 1,
        },
    };
}

// ---------------------------------------------------------------------------
// Tests

const testing = std.testing;

fn makeKtx2(buf: []u8, width: usize, height: usize, pixels: []const u8) []u8 {
    const size = ktx.writeHeader(buf, width, height) orelse unreachable;
    @memcpy(buf[ktx.HEADER_SIZE..size], pixels);
    return buf[0..size];
}

fn writeRelated(part_a: []const u8, part_b: []const u8) usize {
    const boundary = input_content_type[diff.RELATED_PREFIX.len..];
    var n: usize = 0;
    const parts = [_][]const u8{ part_a, part_b };
    for (parts) |body| {
        for ([_][]const u8{ "--", boundary, "\r\nContent-Type: image/ktx2\r\n\r\n", body, "\r\n" }) |piece| {
            @memcpy(input_buf[n..][0..piece.len], piece);
            n += piece.len;
        }
    }
    for ([_][]const u8{ "--", boundary, "--\r\n" }) |piece| {
        @memcpy(input_buf[n..][0..piece.len], piece);
        n += piece.len;
    }
    return n;
}

test "identical images produce SSIM 1" {
    var a_buf: [2048]u8 = undefined;
    var b_buf: [2048]u8 = undefined;
    var px: [16 * 16 * 4]u8 = undefined;
    for (0..256) |i| {
        px[i * 4] = @truncate(i);
        px[i * 4 + 1] = @truncate(255 - i);
        px[i * 4 + 2] = @truncate((i * 7) & 0xff);
        px[i * 4 + 3] = 255;
    }
    const n = writeRelated(makeKtx2(&a_buf, 16, 16, &px), makeKtx2(&b_buf, 16, 16, &px));
    const out = computeSsim(input_buf[0..n]).ok;
    try testing.expect(std.mem.indexOf(u8, out, "\"score\":1,") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"block_count\":4") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"min_block_ssim\":1") != null);
}

test "local glitch pinpoints worst_block_x and worst_block_y" {
    var a_buf: [2048]u8 = undefined;
    var b_buf: [2048]u8 = undefined;
    var expected = [_]u8{200} ** (16 * 16 * 4);
    var actual = expected;
    // Corrupt only the bottom-right 8x8 block (x in 8..16, y in 8..16).
    for (8..16) |y| {
        for (8..16) |x| {
            const off = (y * 16 + x) * 4;
            actual[off] = 0;
            actual[off + 1] = 0;
            actual[off + 2] = 0;
            actual[off + 3] = 255;
        }
    }
    const n = writeRelated(makeKtx2(&a_buf, 16, 16, &actual), makeKtx2(&b_buf, 16, 16, &expected));
    const out = computeSsim(input_buf[0..n]).ok;
    try testing.expect(std.mem.indexOf(u8, out, "\"worst_block_x\":8") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"worst_block_y\":8") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"score\":1,") == null);
}

test "color shift at equal luminance still lowers ssim_chroma" {
    var a_buf: [512]u8 = undefined;
    var b_buf: [512]u8 = undefined;
    // Red (255, 0, 0) vs Green-ish / Blue-ish with similar luma.
    const red = [_]u8{ 255, 0, 0, 255 } ** 4;
    const blue = [_]u8{ 0, 76, 0, 255 } ** 4;
    const n = writeRelated(makeKtx2(&a_buf, 2, 2, &red), makeKtx2(&b_buf, 2, 2, &blue));
    const out = computeSsim(input_buf[0..n]).ok;
    try testing.expect(std.mem.indexOf(u8, out, "\"ssim_chroma\":1") == null);
}

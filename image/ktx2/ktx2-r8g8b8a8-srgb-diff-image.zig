//! Visual diff image generator for canonical RGBA8 sRGB KTX2 pairs sent as
//! `multipart/related`. Writes a canonical RGBA8 sRGB KTX2 image in place
//! (using a small rolling row buffer so neighborhood reads never see overwritten
//! rows) that can be piped directly into a PNG or WebP encoder.
//!
//! Modes (`mode` uniform):
//! - 0 (default): classified overlay — dimmed grayscale reference for matching
//!   pixels, cyan for AA-tolerated edge pixels, bright magenta/red for real
//!   mismatches.
//! - 1: amplified absolute channel diff (`|a - b| * amplify`, with alpha diff
//!   folded into RGB so transparent mismatches remain visible).
//! - 2: binary mismatch mask (black for passing pixels, white for mismatches).
//!
//! Failure modes per input offset (`failure_modes_per_input_offset() == 2`):
//! - mode 0: malformed `multipart/related` framing or invalid KTX2 part
//! - mode 1: actual and expected KTX2 images have different dimensions

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");
const diff = @import("ktx2_diff");

const INPUT_CAP = diff.INPUT_CAP;
const OUTPUT_CONTENT_TYPE = ktx.CONTENT_TYPE;

const DEFAULT_MODE: u32 = 0;
const MAX_MODE: u32 = 2;
const DEFAULT_CHANNEL_TOLERANCE: u32 = 2;
const DEFAULT_NEIGHBORHOOD_RADIUS: u32 = 1;
const DEFAULT_PREMULTIPLY_ALPHA: u32 = 1;
const DEFAULT_AMPLIFY: u32 = 4;

var input_content_type = diff.DEFAULT_INPUT_CONTENT_TYPE.*;
var input_buf: [INPUT_CAP]u8 = undefined;
// Rolling staging rows (power-of-two ring of 4 slots, covering radius 0..2) so
// we can overwrite `actual_pixels` in place without clobbering neighbors needed
// by later rows.
var out_ring: [4][ktx.MAX_DIMENSION * 4]u8 = undefined;

var uniform_mode: u32 = DEFAULT_MODE;
var uniform_channel_tolerance: u32 = DEFAULT_CHANNEL_TOLERANCE;
var uniform_neighborhood_radius: u32 = DEFAULT_NEIGHBORHOOD_RADIUS;
var uniform_premultiply_alpha: u32 = DEFAULT_PREMULTIPLY_ALPHA;
var uniform_amplify: u32 = DEFAULT_AMPLIFY;

fn resetUniforms() void {
    uniform_mode = DEFAULT_MODE;
    uniform_channel_tolerance = DEFAULT_CHANNEL_TOLERANCE;
    uniform_neighborhood_radius = DEFAULT_NEIGHBORHOOD_RADIUS;
    uniform_premultiply_alpha = DEFAULT_PREMULTIPLY_ALPHA;
    uniform_amplify = DEFAULT_AMPLIFY;
}

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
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

export fn uniform_set_mode(value: u32) u32 {
    uniform_mode = @min(value, MAX_MODE);
    return uniform_mode;
}

export fn uniform_set_channel_tolerance(value: u32) u32 {
    uniform_channel_tolerance = @min(value, 255);
    return uniform_channel_tolerance;
}

export fn uniform_set_neighborhood_radius(value: u32) u32 {
    uniform_neighborhood_radius = @min(value, diff.MAX_NEIGHBORHOOD_RADIUS);
    return uniform_neighborhood_radius;
}

export fn uniform_set_premultiply_alpha(value: u32) u32 {
    uniform_premultiply_alpha = if (value != 0) 1 else 0;
    return uniform_premultiply_alpha;
}

export fn uniform_set_amplify(value: u32) u32 {
    uniform_amplify = @max(1, @min(value, 64));
    return uniform_amplify;
}

const Outcome = union(enum) {
    ok: []u8,
    failed: diff.Failure,
};

fn renderOverlayPixel(expected_px: diff.Rgba, verdict: diff.PixelVerdict) diff.Rgba {
    switch (verdict.class) {
        .exact, .within_tolerance => {
            // Dimmed grayscale reference over dark slate so both light and
            // transparent areas give quiet spatial context.
            const luma: u32 = (@as(u32, expected_px[0]) * 77 +
                @as(u32, expected_px[1]) * 150 +
                @as(u32, expected_px[2]) * 29) >> 8;
            const a: u32 = expected_px[3];
            const r: u8 = @intCast(18 + ((luma * 96 + 127) / 255) * a / 255);
            const g: u8 = @intCast(22 + ((luma * 96 + 127) / 255) * a / 255);
            const b: u8 = @intCast(28 + ((luma * 96 + 127) / 255) * a / 255);
            return .{ r, g, b, 255 };
        },
        .aa_tolerated => {
            // Muted cyan highlights anti-aliased edge pixels forgiven by the
            // neighborhood envelope.
            const boost: u32 = @min(48, @as(u32, verdict.direct_diff) / 4);
            return .{
                @intCast(32 + boost / 2),
                @intCast(175 + boost),
                @intCast(175 + boost),
                255,
            };
        },
        .mismatch => {
            // Vivid magenta scaling toward pure red as error grows.
            const severity: u32 = @min(160, @as(u32, verdict.neighborhood_diff));
            return .{
                255,
                @intCast(56 - severity / 4),
                @intCast(180 - severity),
                255,
            };
        },
    }
}

fn renderAmplifiedPixel(pa: diff.Rgba, pb: diff.Rgba, amp: u32) diff.Rgba {
    const dr: u32 = diff.absDiffU8(pa[0], pb[0]);
    const dg: u32 = diff.absDiffU8(pa[1], pb[1]);
    const db: u32 = diff.absDiffU8(pa[2], pb[2]);
    const da: u32 = diff.absDiffU8(pa[3], pb[3]);
    return .{
        @intCast(@min(255, @max(dr, da) * amp)),
        @intCast(@min(255, @max(dg, da) * amp)),
        @intCast(@min(255, @max(db, da) * amp)),
        255,
    };
}

noinline fn renderPixel(
    pair: diff.Pair,
    x: usize,
    y: usize,
    mode: u32,
    tol: u8,
    radius: usize,
    premultiply: bool,
    amp: u32,
) diff.Rgba {
    return switch (mode) {
        0 => blk: {
            const verdict = diff.classifyPixel(
                pair.actual_pixels,
                pair.expected_pixels,
                pair.width,
                pair.height,
                x,
                y,
                tol,
                radius,
                premultiply,
            );
            const exp_px = diff.loadPixel(pair.expected_pixels, pair.width, x, y, false);
            break :blk renderOverlayPixel(exp_px, verdict);
        },
        1 => blk: {
            const pa = diff.loadPixel(pair.actual_pixels, pair.width, x, y, premultiply);
            const pb = diff.loadPixel(pair.expected_pixels, pair.width, x, y, premultiply);
            break :blk renderAmplifiedPixel(pa, pb, amp);
        },
        else => blk: {
            const verdict = diff.classifyPixel(
                pair.actual_pixels,
                pair.expected_pixels,
                pair.width,
                pair.height,
                x,
                y,
                tol,
                radius,
                premultiply,
            );
            break :blk if (verdict.class == .mismatch)
                .{ 255, 255, 255, 255 }
            else
                .{ 0, 0, 0, 255 };
        },
    };
}

fn renderDiffImage(input: []u8) Outcome {
    const pair = switch (diff.parsePair(input, &input_content_type)) {
        .ok => |p| p,
        .failed => |f| return .{ .failed = f },
    };

    const mode = uniform_mode;
    const tol: u8 = @intCast(uniform_channel_tolerance);
    const radius: usize = @intCast(uniform_neighborhood_radius);
    const premultiply = uniform_premultiply_alpha != 0;
    const amp = uniform_amplify;
    const row_bytes = pair.width * 4;

    var y: usize = 0;
    while (y < pair.height) : (y += 1) {
        const slot = y & 3;
        const dst_row = out_ring[slot][0..row_bytes];

        var x: usize = 0;
        while (x < pair.width) : (x += 1) {
            const out_px = renderPixel(pair, x, y, mode, tol, radius, premultiply, amp);
            const off = x * 4;
            dst_row[off] = out_px[0];
            dst_row[off + 1] = out_px[1];
            dst_row[off + 2] = out_px[2];
            dst_row[off + 3] = out_px[3];
        }

        if (y >= radius) {
            const flush_y = y - radius;
            const flush_slot = flush_y & 3;
            @memcpy(pair.actual_pixels[flush_y * row_bytes ..][0..row_bytes], out_ring[flush_slot][0..row_bytes]);
        }
    }

    const tail_start = if (pair.height > radius) pair.height - radius else 0;
    inline for (0..diff.MAX_NEIGHBORHOOD_RADIUS) |tk| {
        const fy = tail_start + tk;
        if (fy < pair.height) {
            const flush_slot = fy & 3;
            @memcpy(pair.actual_pixels[fy * row_bytes ..][0..row_bytes], out_ring[flush_slot][0..row_bytes]);
        }
    }

    return .{ .ok = pair.actual_bytes };
}

export fn render(input_size: u32) diff.RenderResult {
    defer resetUniforms();
    if (input_size > INPUT_CAP) @trap();
    return switch (renderDiffImage(input_buf[0..input_size])) {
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

test "mode 0 highlights AA edges in cyan and mismatches in magenta/red" {
    var a_buf: [1024]u8 = undefined;
    var b_buf: [1024]u8 = undefined;
    const expected_px = [_]u8{
        0,   0,   0,   255, // match
        110, 110, 110, 255, // AA edge
        255, 255, 255, 255, // match
        255, 0,   0,   255, // red pixel
    };
    const actual_px = [_]u8{
        0,   0,   0,   255,
        145, 145, 145, 255,
        255, 255, 255, 255,
        255, 255, 255, 255, // missing red pixel -> mismatch
    };
    const n = writeRelated(makeKtx2(&a_buf, 4, 1, &actual_px), makeKtx2(&b_buf, 4, 1, &expected_px));
    const out = renderDiffImage(input_buf[0..n]).ok;
    const parsed = ktx.parse(out).?;
    try testing.expectEqual(@as(usize, 4), parsed.width);
    try testing.expectEqual(@as(usize, 1), parsed.height);
    // Pixel 0 (match): dimmed dark gray
    try testing.expect(parsed.pixels[0] < 40);
    // Pixel 1 (AA tolerated): cyan (G and B high, R low)
    try testing.expect(parsed.pixels[4] < 80 and parsed.pixels[5] > 160 and parsed.pixels[6] > 160);
    // Pixel 3 (mismatch): bright magenta/red (R = 255)
    try testing.expectEqual(@as(u8, 255), parsed.pixels[12]);
}

test "mode 1 amplifies channel diffs and mode 2 outputs binary mask" {
    var a_buf: [512]u8 = undefined;
    var b_buf: [512]u8 = undefined;
    const a_px = [_]u8{ 10, 20, 30, 255, 0, 0, 0, 255 };
    const b_px = [_]u8{ 20, 20, 30, 255, 0, 0, 0, 255 };

    const n1 = writeRelated(makeKtx2(&a_buf, 2, 1, &a_px), makeKtx2(&b_buf, 2, 1, &b_px));
    _ = uniform_set_mode(1);
    _ = uniform_set_amplify(5);
    const out1 = renderDiffImage(input_buf[0..n1]).ok;
    resetUniforms();
    const p1 = ktx.parse(out1).?;
    try testing.expectEqualSlices(u8, &[_]u8{ 50, 0, 0, 255, 0, 0, 0, 255 }, p1.pixels);

    const n2 = writeRelated(makeKtx2(&a_buf, 2, 1, &a_px), makeKtx2(&b_buf, 2, 1, &b_px));
    _ = uniform_set_mode(2);
    _ = uniform_set_neighborhood_radius(0);
    const out2 = renderDiffImage(input_buf[0..n2]).ok;
    resetUniforms();
    const p2 = ktx.parse(out2).?;
    try testing.expectEqualSlices(u8, &[_]u8{ 255, 255, 255, 255, 0, 0, 0, 255 }, p2.pixels);
}

test "rolling row buffer preserves unread rows across radius 2" {
    var a_buf: [2048]u8 = undefined;
    var b_buf: [2048]u8 = undefined;
    var a_px = [_]u8{255} ** (4 * 6 * 4);
    const b_px = a_px;
    // Put a single black pixel at (2, 3) in actual only -> mismatch.
    const off = (3 * 4 + 2) * 4;
    a_px[off] = 0;
    a_px[off + 1] = 0;
    a_px[off + 2] = 0;

    const n = writeRelated(makeKtx2(&a_buf, 4, 6, &a_px), makeKtx2(&b_buf, 4, 6, &b_px));
    _ = uniform_set_mode(2);
    _ = uniform_set_neighborhood_radius(2);
    const out = renderDiffImage(input_buf[0..n]).ok;
    resetUniforms();
    const p = ktx.parse(out).?;
    var white_count: usize = 0;
    for (0..24) |i| {
        if (p.pixels[i * 4] == 255) white_count += 1;
    }
    try testing.expectEqual(@as(usize, 1), white_count);
    try testing.expectEqual(@as(u8, 255), p.pixels[off]);
}

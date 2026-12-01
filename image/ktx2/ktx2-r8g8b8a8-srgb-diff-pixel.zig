//! Pixel and anti-aliasing neighborhood diff for canonical RGBA8 sRGB KTX2
//! pairs sent as `multipart/related`. Outputs deterministic JSON metrics and a
//! normalized `[0, 1]` similarity score (`score = 1 - mismatch_ratio`).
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

const DEFAULT_CHANNEL_TOLERANCE: u32 = 2;
const DEFAULT_NEIGHBORHOOD_RADIUS: u32 = 1;
const DEFAULT_PREMULTIPLY_ALPHA: u32 = 1;

var input_content_type = diff.DEFAULT_INPUT_CONTENT_TYPE.*;
var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

var uniform_channel_tolerance: u32 = DEFAULT_CHANNEL_TOLERANCE;
var uniform_neighborhood_radius: u32 = DEFAULT_NEIGHBORHOOD_RADIUS;
var uniform_premultiply_alpha: u32 = DEFAULT_PREMULTIPLY_ALPHA;

fn resetUniforms() void {
    uniform_channel_tolerance = DEFAULT_CHANNEL_TOLERANCE;
    uniform_neighborhood_radius = DEFAULT_NEIGHBORHOOD_RADIUS;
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

const Outcome = union(enum) {
    ok: []const u8,
    failed: diff.Failure,
};

fn computePixelDiff(input: []u8) Outcome {
    const pair = switch (diff.parsePair(input, &input_content_type)) {
        .ok => |p| p,
        .failed => |f| return .{ .failed = f },
    };

    const tol: u8 = @intCast(uniform_channel_tolerance);
    const radius: usize = @intCast(uniform_neighborhood_radius);
    const premultiply = uniform_premultiply_alpha != 0;

    var exact_bytes_match = true;
    var different_pixels: u64 = 0;
    var within_tolerance_pixels: u64 = 0;
    var aa_tolerated_pixels: u64 = 0;
    var mismatched_pixels: u64 = 0;
    var has_first_mismatch = false;
    var first_mismatch_x: usize = 0;
    var first_mismatch_y: usize = 0;
    var max_channel_diff: u8 = 0;
    var max_neighborhood_diff: u8 = 0;
    var sum_abs: u64 = 0;
    var sum_sq: u64 = 0;

    var y: usize = 0;
    while (y < pair.height) : (y += 1) {
        var x: usize = 0;
        while (x < pair.width) : (x += 1) {
            const off = (y * pair.width + x) * 4;
            if (pair.actual_pixels[off] != pair.expected_pixels[off] or
                pair.actual_pixels[off + 1] != pair.expected_pixels[off + 1] or
                pair.actual_pixels[off + 2] != pair.expected_pixels[off + 2] or
                pair.actual_pixels[off + 3] != pair.expected_pixels[off + 3])
            {
                exact_bytes_match = false;
            }

            const pa = diff.loadPixel(pair.actual_pixels, pair.width, x, y, premultiply);
            const pb = diff.loadPixel(pair.expected_pixels, pair.width, x, y, premultiply);
            inline for (0..4) |c| {
                const d: u64 = diff.absDiffU8(pa[c], pb[c]);
                sum_abs += d;
                sum_sq += d * d;
            }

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
            if (verdict.direct_diff > max_channel_diff) max_channel_diff = verdict.direct_diff;
            if (verdict.neighborhood_diff > max_neighborhood_diff) max_neighborhood_diff = verdict.neighborhood_diff;

            switch (verdict.class) {
                .exact => {},
                .within_tolerance => {
                    different_pixels += 1;
                    within_tolerance_pixels += 1;
                },
                .aa_tolerated => {
                    different_pixels += 1;
                    aa_tolerated_pixels += 1;
                },
                .mismatch => {
                    different_pixels += 1;
                    mismatched_pixels += 1;
                    if (!has_first_mismatch) {
                        has_first_mismatch = true;
                        first_mismatch_x = x;
                        first_mismatch_y = y;
                    }
                },
            }
        }
    }

    const pixel_count: u64 = @as(u64, pair.width) * @as(u64, pair.height);
    const channel_count: f64 = @floatFromInt(pixel_count * 4);
    const pixel_count_f: f64 = @floatFromInt(pixel_count);
    const mismatch_ratio: f64 = @as(f64, @floatFromInt(mismatched_pixels)) / pixel_count_f;
    const score: f64 = @max(0.0, @min(1.0, 1.0 - mismatch_ratio));
    const mae: f64 = @as(f64, @floatFromInt(sum_abs)) / channel_count;
    const mse: f64 = @as(f64, @floatFromInt(sum_sq)) / channel_count;
    const rmse: f64 = @sqrt(mse);

    var w = diff.JsonWriter{ .buf = &output_buf };
    w.append("{\"metric\":\"pixel_aa\",\"score\":") catch @trap();
    w.appendFixed6(score) catch @trap();
    w.append(",\"width\":") catch @trap();
    w.appendU64(pair.width) catch @trap();
    w.append(",\"height\":") catch @trap();
    w.appendU64(pair.height) catch @trap();
    w.append(",\"pixel_count\":") catch @trap();
    w.appendU64(pixel_count) catch @trap();
    w.append(",\"exact_bytes_match\":") catch @trap();
    w.appendBool(exact_bytes_match) catch @trap();
    w.append(",\"different_pixels\":") catch @trap();
    w.appendU64(different_pixels) catch @trap();
    w.append(",\"within_tolerance_pixels\":") catch @trap();
    w.appendU64(within_tolerance_pixels) catch @trap();
    w.append(",\"aa_tolerated_pixels\":") catch @trap();
    w.appendU64(aa_tolerated_pixels) catch @trap();
    w.append(",\"mismatched_pixels\":") catch @trap();
    w.appendU64(mismatched_pixels) catch @trap();
    w.append(",\"mismatch_ratio\":") catch @trap();
    w.appendFixed6(mismatch_ratio) catch @trap();
    w.append(",\"first_mismatch_x\":") catch @trap();
    if (has_first_mismatch) {
        w.appendU64(first_mismatch_x) catch @trap();
    } else {
        w.append("null") catch @trap();
    }
    w.append(",\"first_mismatch_y\":") catch @trap();
    if (has_first_mismatch) {
        w.appendU64(first_mismatch_y) catch @trap();
    } else {
        w.append("null") catch @trap();
    }
    w.append(",\"max_channel_diff\":") catch @trap();
    w.appendU64(max_channel_diff) catch @trap();
    w.append(",\"max_neighborhood_diff\":") catch @trap();
    w.appendU64(max_neighborhood_diff) catch @trap();
    w.append(",\"mae\":") catch @trap();
    w.appendFixed6(mae) catch @trap();
    w.append(",\"rmse\":") catch @trap();
    w.appendFixed6(rmse) catch @trap();
    w.append(",\"psnr_db\":") catch @trap();
    if (sum_sq == 0) {
        w.append("null") catch @trap();
    } else {
        const psnr = 20.0 * @log10(255.0 / rmse);
        w.appendFixed6(psnr) catch @trap();
    }
    w.appendByte('}') catch @trap();

    return .{ .ok = output_buf[0..w.len] };
}

export fn render(input_size: u32) diff.RenderResult {
    defer resetUniforms();
    if (input_size > INPUT_CAP) @trap();
    return switch (computePixelDiff(input_buf[0..input_size])) {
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

test "identical images score 1 with exact_bytes_match true" {
    var a_buf: [512]u8 = undefined;
    var b_buf: [512]u8 = undefined;
    const px = [_]u8{
        255, 0,   0, 255, 0,   255, 0, 255,
        0,   0, 255, 255, 255, 255, 0, 128,
    };
    const n = writeRelated(makeKtx2(&a_buf, 2, 2, &px), makeKtx2(&b_buf, 2, 2, &px));
    defer resetUniforms();
    const out = computePixelDiff(input_buf[0..n]).ok;
    try testing.expect(std.mem.indexOf(u8, out, "\"score\":1,") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"exact_bytes_match\":true") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"psnr_db\":null") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"mismatched_pixels\":0") != null);
}

test "3x3 neighborhood tolerates anti-aliased edge but catches missing stroke" {
    var a_buf: [1024]u8 = undefined;
    var b_buf: [1024]u8 = undefined;
    // 4x1 edge: black, mid-gray AA, white, white.
    const expected_px = [_]u8{
        0,   0,   0,   255,
        110, 110, 110, 255,
        255, 255, 255, 255,
        255, 255, 255, 255,
    };
    // Slightly different AA coverage on pixel 1 (145 instead of 110).
    const aa_px = [_]u8{
        0,   0,   0,   255,
        145, 145, 145, 255,
        255, 255, 255, 255,
        255, 255, 255, 255,
    };
    const n1 = writeRelated(makeKtx2(&a_buf, 4, 1, &aa_px), makeKtx2(&b_buf, 4, 1, &expected_px));
    const out1 = computePixelDiff(input_buf[0..n1]).ok;
    try testing.expect(std.mem.indexOf(u8, out1, "\"aa_tolerated_pixels\":1") != null);
    try testing.expect(std.mem.indexOf(u8, out1, "\"mismatched_pixels\":0") != null);
    try testing.expect(std.mem.indexOf(u8, out1, "\"score\":1,") != null);

    // Turning off neighborhood radius flags that pixel as mismatched.
    _ = uniform_set_neighborhood_radius(0);
    const out_strict = computePixelDiff(input_buf[0..n1]).ok;
    resetUniforms();
    try testing.expect(std.mem.indexOf(u8, out_strict, "\"mismatched_pixels\":1") != null);
    try testing.expect(std.mem.indexOf(u8, out_strict, "\"first_mismatch_x\":1") != null);

    // Symmetric check catches a missing 1px red pixel on white background.
    const red_dot = [_]u8{
        255, 255, 255, 255,
        255, 0,   0,   255,
        255, 255, 255, 255,
        255, 255, 255, 255,
    };
    const all_white = [_]u8{255} ** 16;
    const n2 = writeRelated(makeKtx2(&a_buf, 4, 1, &all_white), makeKtx2(&b_buf, 4, 1, &red_dot));
    const out2 = computePixelDiff(input_buf[0..n2]).ok;
    try testing.expect(std.mem.indexOf(u8, out2, "\"mismatched_pixels\":1") != null);
    try testing.expect(std.mem.indexOf(u8, out2, "\"max_neighborhood_diff\":255") != null);
}

test "premultiply_alpha ignores hidden RGB in transparent pixels when enabled" {
    var a_buf: [512]u8 = undefined;
    var b_buf: [512]u8 = undefined;
    const px_a = [_]u8{ 255, 0, 0, 0 };
    const px_b = [_]u8{ 0, 0, 0, 0 };
    const n = writeRelated(makeKtx2(&a_buf, 1, 1, &px_a), makeKtx2(&b_buf, 1, 1, &px_b));

    const out_premul = computePixelDiff(input_buf[0..n]).ok;
    try testing.expect(std.mem.indexOf(u8, out_premul, "\"exact_bytes_match\":false") != null);
    try testing.expect(std.mem.indexOf(u8, out_premul, "\"mismatched_pixels\":0") != null);

    _ = uniform_set_premultiply_alpha(0);
    const out_raw = computePixelDiff(input_buf[0..n]).ok;
    resetUniforms();
    try testing.expect(std.mem.indexOf(u8, out_raw, "\"mismatched_pixels\":1") != null);
}

test "dimension mismatch rejects with mode 1 and keeps instance usable" {
    var a_buf: [512]u8 = undefined;
    var b_buf: [512]u8 = undefined;
    const px1 = [_]u8{ 0, 0, 0, 255 };
    const px2 = [_]u8{ 0, 0, 0, 255, 0, 0, 0, 255 };
    const n_bad = writeRelated(makeKtx2(&a_buf, 1, 1, &px1), makeKtx2(&b_buf, 2, 1, &px2));
    const fail = computePixelDiff(input_buf[0..n_bad]).failed;
    try testing.expectEqual(diff.MODE_DIMENSION_MISMATCH, fail.mode);

    const n_ok = writeRelated(makeKtx2(&a_buf, 1, 1, &px1), makeKtx2(&b_buf, 1, 1, &px1));
    try testing.expect(computePixelDiff(input_buf[0..n_ok]) == .ok);
}

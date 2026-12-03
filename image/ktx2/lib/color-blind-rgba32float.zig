//! Linear BT.709 RGBA32F KTX2 color vision deficiency (CVD) simulation.
//!
//! Protan and deutan use the Machado, Oliveira & Fernandes (2009) physiologically
//! based model, interpolating across its 11 precomputed 3x3 linear-RGB matrices
//! (severity 0.0 to 1.0 in 0.1 steps).
//!
//! Tritan uses the Brettel, Viénot & Mollon (1997) two-half-plane projection in
//! Smith & Pokorny (1975) LMS space with Judd-Vos BT.709 primaries and RGB white
//! as the neutral axis (matching DaltonLens), blended linearly with the input by
//! `severity` in [0, 1].
//!
//! Alpha and the KTX2 container bytes are preserved. Output values are left
//! unclamped in linear float32 so HDR headroom is retained and downstream sRGB
//! converters clamp once at the display boundary.

const std = @import("std");
const ktx = @import("ktx2_rgba32float");

pub const CAP: usize = ktx.MAX_FILE_SIZE;
pub const CONTENT_TYPE = ktx.CONTENT_TYPE;

pub const Deficiency = enum {
    protan,
    deutan,
    tritan,
};

pub const RenderResult = packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
};

const Color = @Vector(3, f32);
const Matrix3 = [3][3]f32;
const Matrix3F64 = [3][3]f64;
const Vec3F64 = [3]f64;

const IDENTITY: Matrix3 = .{
    .{ 1.0, 0.0, 0.0 },
    .{ 0.0, 1.0, 0.0 },
    .{ 0.0, 0.0, 1.0 },
};

// Machado, Oliveira & Fernandes (2009), Table 1 (severity 0.0 .. 1.0 by 0.1).
const MACHADO_PROTAN: [11]Matrix3 = .{
    IDENTITY,
    .{
        .{ 0.856167, 0.182038, -0.038205 },
        .{ 0.029342, 0.955115, 0.015544 },
        .{ -0.002880, -0.001563, 1.004443 },
    },
    .{
        .{ 0.734766, 0.334872, -0.069637 },
        .{ 0.051840, 0.919198, 0.028963 },
        .{ -0.004928, -0.004209, 1.009137 },
    },
    .{
        .{ 0.630323, 0.465641, -0.095964 },
        .{ 0.069181, 0.890046, 0.040773 },
        .{ -0.006308, -0.007724, 1.014032 },
    },
    .{
        .{ 0.539009, 0.579343, -0.118352 },
        .{ 0.082546, 0.866121, 0.051332 },
        .{ -0.007136, -0.011959, 1.019095 },
    },
    .{
        .{ 0.458064, 0.679578, -0.137642 },
        .{ 0.092785, 0.846313, 0.060902 },
        .{ -0.007494, -0.016807, 1.024301 },
    },
    .{
        .{ 0.385450, 0.769005, -0.154455 },
        .{ 0.100526, 0.829802, 0.069673 },
        .{ -0.007442, -0.022190, 1.029632 },
    },
    .{
        .{ 0.319627, 0.849633, -0.169261 },
        .{ 0.106241, 0.815969, 0.077790 },
        .{ -0.007025, -0.028051, 1.035076 },
    },
    .{
        .{ 0.259411, 0.923008, -0.182420 },
        .{ 0.110296, 0.804340, 0.085364 },
        .{ -0.006276, -0.034346, 1.040622 },
    },
    .{
        .{ 0.203876, 0.990338, -0.194214 },
        .{ 0.112975, 0.794542, 0.092483 },
        .{ -0.005222, -0.041043, 1.046265 },
    },
    .{
        .{ 0.152286, 1.052583, -0.204868 },
        .{ 0.114503, 0.786281, 0.099216 },
        .{ -0.003882, -0.048116, 1.051998 },
    },
};

const MACHADO_DEUTAN: [11]Matrix3 = .{
    IDENTITY,
    .{
        .{ 0.866435, 0.177704, -0.044139 },
        .{ 0.049567, 0.939063, 0.011370 },
        .{ -0.003453, 0.007233, 0.996220 },
    },
    .{
        .{ 0.760729, 0.319078, -0.079807 },
        .{ 0.090568, 0.889315, 0.020117 },
        .{ -0.006027, 0.013325, 0.992702 },
    },
    .{
        .{ 0.675425, 0.433850, -0.109275 },
        .{ 0.125303, 0.847755, 0.026942 },
        .{ -0.007950, 0.018572, 0.989378 },
    },
    .{
        .{ 0.605511, 0.528560, -0.134071 },
        .{ 0.155318, 0.812366, 0.032316 },
        .{ -0.009376, 0.023176, 0.986200 },
    },
    .{
        .{ 0.547494, 0.607765, -0.155259 },
        .{ 0.181692, 0.781742, 0.036566 },
        .{ -0.010410, 0.027275, 0.983136 },
    },
    .{
        .{ 0.498864, 0.674741, -0.173604 },
        .{ 0.205199, 0.754872, 0.039929 },
        .{ -0.011131, 0.030969, 0.980162 },
    },
    .{
        .{ 0.457771, 0.731899, -0.189670 },
        .{ 0.226409, 0.731012, 0.042579 },
        .{ -0.011595, 0.034333, 0.977261 },
    },
    .{
        .{ 0.422823, 0.781057, -0.203881 },
        .{ 0.245752, 0.709602, 0.044646 },
        .{ -0.011843, 0.037423, 0.974421 },
    },
    .{
        .{ 0.392952, 0.823610, -0.216562 },
        .{ 0.263559, 0.690210, 0.046232 },
        .{ -0.011910, 0.040281, 0.971630 },
    },
    .{
        .{ 0.367322, 0.860646, -0.227968 },
        .{ 0.280085, 0.672501, 0.047413 },
        .{ -0.011820, 0.042940, 0.968881 },
    },
};

const BrettelParams = struct {
    plane1: Matrix3,
    plane2: Matrix3,
    sep_normal: Color,
};

fn matMulF64(a: Matrix3F64, b: Matrix3F64) Matrix3F64 {
    var out: Matrix3F64 = undefined;
    for (0..3) |r| {
        for (0..3) |c| {
            out[r][c] = a[r][0] * b[0][c] + a[r][1] * b[1][c] + a[r][2] * b[2][c];
        }
    }
    return out;
}

fn matVecF64(m: Matrix3F64, v: Vec3F64) Vec3F64 {
    return .{
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    };
}

fn crossF64(a: Vec3F64, b: Vec3F64) Vec3F64 {
    return .{
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    };
}

fn dotF64(a: Vec3F64, b: Vec3F64) f64 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}

fn matInvF64(m: Matrix3F64) Matrix3F64 {
    const a = m[0][0];
    const b = m[0][1];
    const c = m[0][2];
    const d = m[1][0];
    const e = m[1][1];
    const f = m[1][2];
    const g = m[2][0];
    const h = m[2][1];
    const i = m[2][2];
    const det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    return .{
        .{ (e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det },
        .{ (f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det },
        .{ (d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det },
    };
}

fn toMatrix3F32(m: Matrix3F64) Matrix3 {
    var out: Matrix3 = undefined;
    for (0..3) |r| {
        for (0..3) |c| {
            out[r][c] = @floatCast(m[r][c]);
        }
    }
    return out;
}

// Precomputed at comptime in f64 from Smith & Pokorny (1975) LMS, Viénot et al.
// (1999) Judd-Vos BT.709 primaries, and Judd-Vos 485nm / 660nm invariant anchors.
const BRETTEL_TRITAN: BrettelParams = blk: {
    const lms_from_xyz: Matrix3F64 = .{
        .{ 0.15514, 0.54312, -0.03286 },
        .{ -0.15514, 0.45684, 0.03286 },
        .{ 0.0, 0.0, 0.01608 },
    };
    const xyz_from_rgb: Matrix3F64 = .{
        .{ 0.409568, 0.355041, 0.179167 },
        .{ 0.213389, 0.706743, 0.0798680 },
        .{ 0.0186297, 0.114620, 0.912367 },
    };
    const lms_from_rgb = matMulF64(lms_from_xyz, xyz_from_rgb);
    const rgb_from_lms = matInvF64(lms_from_rgb);

    const xyz_485: Vec3F64 = .{ 0.05699, 0.16987, 0.5864 };
    const xyz_660: Vec3F64 = .{ 0.16161, 0.061, 0.00001 };

    const lms_white = matVecF64(lms_from_rgb, .{ 1.0, 1.0, 1.0 });
    const lms_485 = matVecF64(lms_from_xyz, xyz_485);
    const lms_660 = matVecF64(lms_from_xyz, xyz_660);

    var n1 = crossF64(lms_white, lms_485);
    var n2 = crossF64(lms_white, lms_660);
    const n_sep_lms = crossF64(lms_white, .{ 0.0, 0.0, 1.0 });
    if (dotF64(n_sep_lms, lms_485) < 0.0) {
        const tmp = n1;
        n1 = n2;
        n2 = tmp;
    }

    const h1: Matrix3F64 = .{
        .{ 1.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0 },
        .{ -n1[0] / n1[2], -n1[1] / n1[2], 0.0 },
    };
    const h2: Matrix3F64 = .{
        .{ 1.0, 0.0, 0.0 },
        .{ 0.0, 1.0, 0.0 },
        .{ -n2[0] / n2[2], -n2[1] / n2[2], 0.0 },
    };

    const t1 = matMulF64(rgb_from_lms, matMulF64(h1, lms_from_rgb));
    const t2 = matMulF64(rgb_from_lms, matMulF64(h2, lms_from_rgb));

    var n_sep_rgb: Vec3F64 = .{ 0.0, 0.0, 0.0 };
    for (0..3) |j| {
        n_sep_rgb[j] = n_sep_lms[0] * lms_from_rgb[0][j] +
            n_sep_lms[1] * lms_from_rgb[1][j] +
            n_sep_lms[2] * lms_from_rgb[2][j];
    }

    break :blk .{
        .plane1 = toMatrix3F32(t1),
        .plane2 = toMatrix3F32(t2),
        .sep_normal = .{
            @floatCast(n_sep_rgb[0]),
            @floatCast(n_sep_rgb[1]),
            @floatCast(n_sep_rgb[2]),
        },
    };
};

var input_buf: [CAP]u8 = undefined;
var output_buf: [CAP]u8 = undefined;
var severity: f32 = 1.0;

pub fn inputPtr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

pub fn inputBytesCap() u32 {
    return CAP;
}

pub fn outputBytesCap() u32 {
    return CAP;
}

pub fn setSeverity(value: f32) f32 {
    severity = if (std.math.isFinite(value)) @min(1.0, @max(0.0, value)) else 1.0;
    return severity;
}

fn lerpMatrix(a: Matrix3, b: Matrix3, t: f32) Matrix3 {
    const inv = 1.0 - t;
    var out: Matrix3 = undefined;
    inline for (0..3) |r| {
        inline for (0..3) |c| {
            out[r][c] = a[r][c] * inv + b[r][c] * t;
        }
    }
    return out;
}

fn machadoMatrix(comptime table: [11]Matrix3, amount: f32) Matrix3 {
    const scaled = amount * 10.0;
    const lower: usize = @min(@as(usize, @intFromFloat(@floor(scaled))), 10);
    const upper: usize = @min(lower + 1, 10);
    const frac = scaled - @as(f32, @floatFromInt(lower));
    return lerpMatrix(table[lower], table[upper], frac);
}

fn mulMatrix(m: Matrix3, color: Color) Color {
    return .{
        m[0][0] * color[0] + m[0][1] * color[1] + m[0][2] * color[2],
        m[1][0] * color[0] + m[1][1] * color[1] + m[1][2] * color[2],
        m[2][0] * color[0] + m[2][1] * color[1] + m[2][2] * color[2],
    };
}

pub fn simulateColor(comptime deficiency: Deficiency, color: Color, amount: f32) Color {
    const clamped = if (std.math.isFinite(amount)) @min(1.0, @max(0.0, amount)) else 1.0;
    if (clamped == 0.0) return color;
    return switch (deficiency) {
        .protan => mulMatrix(machadoMatrix(MACHADO_PROTAN, clamped), color),
        .deutan => mulMatrix(machadoMatrix(MACHADO_DEUTAN, clamped), color),
        .tritan => blk: {
            const n = BRETTEL_TRITAN.sep_normal;
            const dot = color[0] * n[0] + color[1] * n[1] + color[2] * n[2];
            const m = lerpMatrix(
                IDENTITY,
                if (dot >= 0.0) BRETTEL_TRITAN.plane1 else BRETTEL_TRITAN.plane2,
                clamped,
            );
            break :blk mulMatrix(m, color);
        },
    };
}

fn renderImpl(input_size_in: u32, comptime deficiency: Deficiency) u32 {
    const amount = severity;
    defer severity = 1.0;

    const input_size: usize = input_size_in;
    if (input_size > CAP) @trap();
    const input_image = ktx.parse(input_buf[0..input_size]) orelse @trap();
    _ = ktx.writeHeader(&output_buf, input_image.width, input_image.height) orelse @trap();
    const output_image = ktx.parse(output_buf[0..input_size]) orelse @trap();

    const pixel_count = input_image.width * input_image.height;

    switch (deficiency) {
        .protan, .deutan => {
            const table = if (deficiency == .protan) MACHADO_PROTAN else MACHADO_DEUTAN;
            const matrix = machadoMatrix(table, amount);
            var pixel: usize = 0;
            while (pixel < pixel_count) : (pixel += 1) {
                const offset = pixel * 4;
                const original = Color{
                    input_image.pixels[offset],
                    input_image.pixels[offset + 1],
                    input_image.pixels[offset + 2],
                };
                if (!std.math.isFinite(original[0]) or !std.math.isFinite(original[1]) or !std.math.isFinite(original[2])) @trap();
                const result = if (amount == 0.0) original else mulMatrix(matrix, original);
                output_image.pixels[offset] = result[0];
                output_image.pixels[offset + 1] = result[1];
                output_image.pixels[offset + 2] = result[2];
                output_image.pixels[offset + 3] = input_image.pixels[offset + 3];
            }
        },
        .tritan => {
            const m1 = lerpMatrix(IDENTITY, BRETTEL_TRITAN.plane1, amount);
            const m2 = lerpMatrix(IDENTITY, BRETTEL_TRITAN.plane2, amount);
            const n = BRETTEL_TRITAN.sep_normal;
            var pixel: usize = 0;
            while (pixel < pixel_count) : (pixel += 1) {
                const offset = pixel * 4;
                const original = Color{
                    input_image.pixels[offset],
                    input_image.pixels[offset + 1],
                    input_image.pixels[offset + 2],
                };
                if (!std.math.isFinite(original[0]) or !std.math.isFinite(original[1]) or !std.math.isFinite(original[2])) @trap();
                const result = if (amount == 0.0)
                    original
                else blk: {
                    const dot = original[0] * n[0] + original[1] * n[1] + original[2] * n[2];
                    break :blk mulMatrix(if (dot >= 0.0) m1 else m2, original);
                };
                output_image.pixels[offset] = result[0];
                output_image.pixels[offset + 1] = result[1];
                output_image.pixels[offset + 2] = result[2];
                output_image.pixels[offset + 3] = input_image.pixels[offset + 3];
            }
        },
    }

    return input_size_in;
}

pub fn render(input_size_in: u32, comptime deficiency: Deficiency) RenderResult {
    const output_size = renderImpl(input_size_in, deficiency);
    if (output_size > CAP) @trap();
    return .{
        .output_size = output_size,
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

test "Brettel 1997 tritan parameters match DaltonLens reference" {
    const expected_p1 = [3][3]f32{
        .{ 1.01277, 0.13548, -0.14826 },
        .{ -0.01243, 0.86812, 0.14431 },
        .{ 0.07589, 0.80500, 0.11911 },
    };
    const expected_p2 = [3][3]f32{
        .{ 0.93678, 0.18979, -0.12657 },
        .{ 0.06154, 0.81526, 0.12320 },
        .{ -0.37562, 1.12767, 0.24796 },
    };
    const expected_n = Color{ 0.03901, -0.02788, -0.01113 };

    for (0..3) |r| {
        for (0..3) |c| {
            try std.testing.expectApproxEqAbs(expected_p1[r][c], BRETTEL_TRITAN.plane1[r][c], 1e-5);
            try std.testing.expectApproxEqAbs(expected_p2[r][c], BRETTEL_TRITAN.plane2[r][c], 1e-5);
        }
        try std.testing.expectApproxEqAbs(expected_n[r], BRETTEL_TRITAN.sep_normal[r], 1e-5);
    }
}

test "all three simulations preserve neutral grays and exact identity at severity 0" {
    const grays = [_]f32{ 0.0, 0.18, 0.5, 1.0, 2.5 };
    inline for (.{ Deficiency.protan, Deficiency.deutan, Deficiency.tritan }) |deficiency| {
        for (grays) |g| {
            const neutral = Color{ g, g, g };
            const full = simulateColor(deficiency, neutral, 1.0);
            try std.testing.expectApproxEqAbs(g, full[0], 1e-5);
            try std.testing.expectApproxEqAbs(g, full[1], 1e-5);
            try std.testing.expectApproxEqAbs(g, full[2], 1e-5);
        }
        const sample = Color{ 0.8, 0.25, 1.4 };
        const id = simulateColor(deficiency, sample, 0.0);
        try std.testing.expectEqual(sample[0], id[0]);
        try std.testing.expectEqual(sample[1], id[1]);
        try std.testing.expectEqual(sample[2], id[2]);
    }
}

test "Machado 2009 severity interpolation is continuous across 0.1 steps" {
    const red = Color{ 1.0, 0.0, 0.0 };
    const at_02 = simulateColor(.protan, red, 0.2);
    const at_025 = simulateColor(.protan, red, 0.25);
    const at_03 = simulateColor(.protan, red, 0.3);
    try std.testing.expectApproxEqAbs((at_02[0] + at_03[0]) * 0.5, at_025[0], 1e-6);
    try std.testing.expectApproxEqAbs((at_02[1] + at_03[1]) * 0.5, at_025[1], 1e-6);
    try std.testing.expectApproxEqAbs((at_02[2] + at_03[2]) * 0.5, at_025[2], 1e-6);

    const below = simulateColor(.deutan, red, 0.2999);
    const exact = simulateColor(.deutan, red, 0.3);
    try std.testing.expectApproxEqAbs(exact[0], below[0], 1e-4);
}

test "render writes disjoint output, preserves alpha, and resets severity" {
    const size = ktx.writeHeader(&input_buf, 2, 1) orelse unreachable;
    const in_img = ktx.parse(input_buf[0..size]) orelse unreachable;
    // Pixel 0: pure red, alpha 0.25; Pixel 1: pure blue, alpha 0.75.
    in_img.pixels[0] = 1.0;
    in_img.pixels[1] = 0.0;
    in_img.pixels[2] = 0.0;
    in_img.pixels[3] = 0.25;
    in_img.pixels[4] = 0.0;
    in_img.pixels[5] = 0.0;
    in_img.pixels[6] = 1.0;
    in_img.pixels[7] = 0.75;

    // Clamping and non-finite fallback on uniform setter.
    try std.testing.expectEqual(@as(f32, 0.0), setSeverity(-2.0));
    try std.testing.expectEqual(@as(f32, 1.0), setSeverity(5.0));
    try std.testing.expectEqual(@as(f32, 1.0), setSeverity(std.math.nan(f32)));

    // Render with severity 0 -> exact pass-through, and severity resets to 1.0.
    try std.testing.expectEqual(@as(f32, 0.0), setSeverity(0.0));
    const out0 = renderImpl(@intCast(size), .protan);
    try std.testing.expectEqual(@as(u32, @intCast(size)), out0);
    try std.testing.expectEqual(@as(f32, 1.0), severity);
    const out_img0 = ktx.parse(output_buf[0..out0]) orelse unreachable;
    try std.testing.expectEqual(@as(f32, 1.0), out_img0.pixels[0]);
    try std.testing.expectEqual(@as(f32, 0.25), out_img0.pixels[3]);
    try std.testing.expectEqual(@as(f32, 0.75), out_img0.pixels[7]);

    // Next render without setting severity uses default 1.0 (full protanopia).
    const out1 = renderImpl(@intCast(size), .protan);
    const out_img1 = ktx.parse(output_buf[0..out1]) orelse unreachable;
    try std.testing.expectApproxEqAbs(@as(f32, 0.152286), out_img1.pixels[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.114503), out_img1.pixels[1], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, -0.003882), out_img1.pixels[2], 1e-6);
    try std.testing.expectEqual(@as(f32, 0.25), out_img1.pixels[3]);
    try std.testing.expectEqual(@as(f32, 0.75), out_img1.pixels[7]);
}

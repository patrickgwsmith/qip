// Simulates protanopia and protanomaly (red-cone deficiency)
// on linear BT.709 RGBA32F pixels with the Machado, Oliveira & Fernandes (2009)
// model. A WGSL port of
// image/ktx2/ktx2-rgba32float-color-blind-protan.wasm: same math, same f32
// results, but on raw pixels with no KTX2 header.
//
// severity: 0 = unchanged, 1 = protanopia (default). Values between pick a
// milder form (protanomaly) by interpolating Machado's 0.1-step matrices.
// The value is clamped to [0, 1]; NaN means 1. Alpha is kept, and results are
// not clamped, so HDR values keep their headroom.
override severity: f32 = 1.0;

// Machado 2009, Table 1: one 3x3 linear RGB matrix per 0.1 of severity, as
// three rows each.
const MACHADO = array<vec3f, 33>(
  // 0.0 (identity)
  vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0),
  // 0.1
  vec3f(0.856167, 0.182038, -0.038205), vec3f(0.029342, 0.955115, 0.015544), vec3f(-0.002880, -0.001563, 1.004443),
  // 0.2
  vec3f(0.734766, 0.334872, -0.069637), vec3f(0.051840, 0.919198, 0.028963), vec3f(-0.004928, -0.004209, 1.009137),
  // 0.3
  vec3f(0.630323, 0.465641, -0.095964), vec3f(0.069181, 0.890046, 0.040773), vec3f(-0.006308, -0.007724, 1.014032),
  // 0.4
  vec3f(0.539009, 0.579343, -0.118352), vec3f(0.082546, 0.866121, 0.051332), vec3f(-0.007136, -0.011959, 1.019095),
  // 0.5
  vec3f(0.458064, 0.679578, -0.137642), vec3f(0.092785, 0.846313, 0.060902), vec3f(-0.007494, -0.016807, 1.024301),
  // 0.6
  vec3f(0.385450, 0.769005, -0.154455), vec3f(0.100526, 0.829802, 0.069673), vec3f(-0.007442, -0.022190, 1.029632),
  // 0.7
  vec3f(0.319627, 0.849633, -0.169261), vec3f(0.106241, 0.815969, 0.077790), vec3f(-0.007025, -0.028051, 1.035076),
  // 0.8
  vec3f(0.259411, 0.923008, -0.182420), vec3f(0.110296, 0.804340, 0.085364), vec3f(-0.006276, -0.034346, 1.040622),
  // 0.9
  vec3f(0.203876, 0.990338, -0.194214), vec3f(0.112975, 0.794542, 0.092483), vec3f(-0.005222, -0.041043, 1.046265),
  // 1.0
  vec3f(0.152286, 1.052583, -0.204868), vec3f(0.114503, 0.786281, 0.099216), vec3f(-0.003882, -0.048116, 1.051998),
);

@group(0) @binding(0) var<storage, read> src: array<vec4f>;
@group(0) @binding(1) var<storage, read_write> dst: array<vec4f>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
  let c = src[id.x];
  let s = select(1.0, clamp(severity, 0.0, 1.0), severity == severity);
  if s == 0.0 {
    dst[id.x] = c;
    return;
  }

  // Interpolate between the two nearest tables.
  let scaled = s * 10.0;
  let lower = min(u32(floor(scaled)), 10u);
  let upper = min(lower + 1u, 10u);
  let t = scaled - f32(lower);
  let k = 1.0 - t;
  let r0 = MACHADO[lower * 3u] * k + MACHADO[upper * 3u] * t;
  let r1 = MACHADO[lower * 3u + 1u] * k + MACHADO[upper * 3u + 1u] * t;
  let r2 = MACHADO[lower * 3u + 2u] * k + MACHADO[upper * 3u + 2u] * t;

  dst[id.x] = vec4f(
    r0.x * c.r + r0.y * c.g + r0.z * c.b,
    r1.x * c.r + r1.y * c.g + r1.z * c.b,
    r2.x * c.r + r2.y * c.g + r2.z * c.b,
    c.a
  );
}

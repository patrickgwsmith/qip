// Simulates deuteranopia and deuteranomaly (green-cone deficiency)
// on linear BT.709 RGBA32F pixels with the Machado, Oliveira & Fernandes (2009)
// model. A WGSL port of
// image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm: same math, same f32
// results, but on raw pixels with no KTX2 header.
//
// severity: 0 = unchanged, 1 = deuteranopia (default). Values between pick a
// milder form (deuteranomaly) by interpolating Machado's 0.1-step matrices.
// The value is clamped to [0, 1]; NaN means 1. Alpha is kept, and results are
// not clamped, so HDR values keep their headroom.
override severity: f32 = 1.0;

// Machado 2009, Table 1: one 3x3 linear RGB matrix per 0.1 of severity, as
// three rows each.
const MACHADO = array<vec3f, 33>(
  // 0.0 (identity)
  vec3f(1.0, 0.0, 0.0), vec3f(0.0, 1.0, 0.0), vec3f(0.0, 0.0, 1.0),
  // 0.1
  vec3f(0.866435, 0.177704, -0.044139), vec3f(0.049567, 0.939063, 0.011370), vec3f(-0.003453, 0.007233, 0.996220),
  // 0.2
  vec3f(0.760729, 0.319078, -0.079807), vec3f(0.090568, 0.889315, 0.020117), vec3f(-0.006027, 0.013325, 0.992702),
  // 0.3
  vec3f(0.675425, 0.433850, -0.109275), vec3f(0.125303, 0.847755, 0.026942), vec3f(-0.007950, 0.018572, 0.989378),
  // 0.4
  vec3f(0.605511, 0.528560, -0.134071), vec3f(0.155318, 0.812366, 0.032316), vec3f(-0.009376, 0.023176, 0.986200),
  // 0.5
  vec3f(0.547494, 0.607765, -0.155259), vec3f(0.181692, 0.781742, 0.036566), vec3f(-0.010410, 0.027275, 0.983136),
  // 0.6
  vec3f(0.498864, 0.674741, -0.173604), vec3f(0.205199, 0.754872, 0.039929), vec3f(-0.011131, 0.030969, 0.980162),
  // 0.7
  vec3f(0.457771, 0.731899, -0.189670), vec3f(0.226409, 0.731012, 0.042579), vec3f(-0.011595, 0.034333, 0.977261),
  // 0.8
  vec3f(0.422823, 0.781057, -0.203881), vec3f(0.245752, 0.709602, 0.044646), vec3f(-0.011843, 0.037423, 0.974421),
  // 0.9
  vec3f(0.392952, 0.823610, -0.216562), vec3f(0.263559, 0.690210, 0.046232), vec3f(-0.011910, 0.040281, 0.971630),
  // 1.0
  vec3f(0.367322, 0.860646, -0.227968), vec3f(0.280085, 0.672501, 0.047413), vec3f(-0.011820, 0.042940, 0.968881),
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

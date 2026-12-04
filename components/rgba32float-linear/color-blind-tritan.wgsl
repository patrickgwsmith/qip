// Simulates tritanopia and tritanomaly (blue-cone deficiency) on linear BT.709
// RGBA32F pixels with the Brettel, Viénot & Mollon (1997) two-half-plane model.
// A WGSL port of image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm: same
// math, same f32 results, but on raw pixels with no KTX2 header.
//
// severity: 0 = unchanged, 1 = tritanopia (default). Values between blend the
// projection with the original. The value is clamped to [0, 1]; NaN means 1.
// Alpha is kept, and results are not clamped, so HDR values keep their
// headroom.
override severity: f32 = 1.0;

// Precomputed by the Zig component at comptime, in f64 and rounded to f32: Smith
// & Pokorny (1975) LMS, Judd-Vos BT.709 primaries, RGB white as the neutral
// axis, and 485 nm / 660 nm anchors, in linear RGB.
// Rows 0-2: half-plane 1; rows 3-5: half-plane 2; row 6: normal of the plane
// that separates them.
const BRETTEL = array<vec3f, 7>(
  vec3f(1.0127727, 0.13548459, -0.14825726),
  vec3f(-0.012432794, 0.86812055, 0.14431222),
  vec3f(0.075890765, 0.8050025, 0.119106755),
  vec3f(0.9367812, 0.18978985, -0.1265711),
  vec3f(0.061536532, 0.81526035, 0.12320311),
  vec3f(-0.37562388, 1.1276655, 0.24795839),
  vec3f(0.039014608, -0.027880758, -0.01113385)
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

  let n = BRETTEL[6];
  let side = c.r * n.x + c.g * n.y + c.b * n.z;
  let plane = select(3u, 0u, side >= 0.0);
  let p0 = BRETTEL[plane];
  let p1 = BRETTEL[plane + 1u];
  let p2 = BRETTEL[plane + 2u];

  // Blend the projection with the identity by severity.
  let k = 1.0 - s;
  let r0 = vec3f(1.0, 0.0, 0.0) * k + p0 * s;
  let r1 = vec3f(0.0, 1.0, 0.0) * k + p1 * s;
  let r2 = vec3f(0.0, 0.0, 1.0) * k + p2 * s;

  dst[id.x] = vec4f(
    r0.x * c.r + r0.y * c.g + r0.z * c.b,
    r1.x * c.r + r1.y * c.g + r1.z * c.b,
    r2.x * c.r + r2.y * c.g + r2.z * c.b,
    c.a
  );
}

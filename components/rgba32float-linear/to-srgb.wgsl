// Encodes linear-light RGBA32F pixels (BT.709 primaries) with the sRGB
// transfer curve, ready for display or 8-bit output. The inverse of
// components/rgba32float-srgb/to-linear.wgsl.
//
// Uses the piecewise sRGB curve (IEC 61966-2-1). Alpha is kept. Nothing is
// clamped: values above 1 follow the same curve, and negative values are
// mirrored through zero, so HDR and out-of-gamut values survive a round trip.
// Clamp to [0, 1] afterwards if the destination needs it.

@group(0) @binding(0) var<storage, read> src: array<vec4f>;
@group(0) @binding(1) var<storage, read_write> dst: array<vec4f>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
  let c = src[id.x];
  let m = abs(c.rgb);
  let p = 1.055 * pow(m, vec3f(1.0 / 2.4)) - 0.055;
  let e = vec3f(
    select(p.x, m.x * 12.92, m.x <= 0.0031308),
    select(p.y, m.y * 12.92, m.y <= 0.0031308),
    select(p.z, m.z * 12.92, m.z <= 0.0031308)
  );
  dst[id.x] = vec4f(sign(c.rgb) * e, c.a);
}

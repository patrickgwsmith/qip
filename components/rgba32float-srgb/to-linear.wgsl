// Decodes sRGB-encoded RGBA32F pixels to linear light (BT.709 primaries), so
// filters that work in linear light, such as
// components/rgba32float-linear/color-blind-*.wgsl, can run on them. Undo it
// with components/rgba32float-linear/to-srgb.wgsl.
//
// Uses the piecewise sRGB curve (IEC 61966-2-1). Alpha is kept. Nothing is
// clamped: values above 1 follow the same curve, and negative values are
// mirrored through zero, so HDR and out-of-gamut values survive a round trip.

@group(0) @binding(0) var<storage, read> src: array<vec4f>;
@group(0) @binding(1) var<storage, read_write> dst: array<vec4f>;

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3u) {
  let c = src[id.x];
  let m = abs(c.rgb);
  let p = pow((m + 0.055) / 1.055, vec3f(2.4));
  let l = vec3f(
    select(p.x, m.x / 12.92, m.x <= 0.04045),
    select(p.y, m.y / 12.92, m.y <= 0.04045),
    select(p.z, m.z / 12.92, m.z <= 0.04045)
  );
  dst[id.x] = vec4f(sign(c.rgb) * l, c.a);
}

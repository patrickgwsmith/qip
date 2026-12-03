// Colour levels in [2, 16].
override levels: f32 = 4.0;
// Edges weaker than this, in [0, 0.99], are not outlined.
override edge_threshold: f32 = 0.25;
// How dark outlines are, in [0, 1].
override edge_strength: f32 = 0.7;

// Posterized colour, darkened along Sobel edges of the luma.
fn cutout(c: vec4f) -> vec4f {
  let luma = vec3f(0.299, 0.587, 0.114);
  let a00 = dot(sample(-1, -1).rgb, luma);
  let a01 = dot(sample(0, -1).rgb, luma);
  let a02 = dot(sample(1, -1).rgb, luma);
  let a10 = dot(sample(-1, 0).rgb, luma);
  let a12 = dot(sample(1, 0).rgb, luma);
  let a20 = dot(sample(-1, 1).rgb, luma);
  let a21 = dot(sample(0, 1).rgb, luma);
  let a22 = dot(sample(1, 1).rgb, luma);
  let gx = (a02 + a12 * 2.0 + a22) - (a00 + a10 * 2.0 + a20);
  let gy = (a20 + a21 * 2.0 + a22) - (a00 + a01 * 2.0 + a02);
  let edge = clamp((abs(gx) + abs(gy)) * 0.125, 0.0, 1.0);
  let t = clamp(edge_threshold, 0.0, 0.99);
  var mask = 0.0;
  if edge > t { mask = clamp((edge - t) / (1.0 - t), 0.0, 1.0); }
  let darken = 1.0 - clamp(edge_strength, 0.0, 1.0) * mask;

  let steps = clamp(levels, 2.0, 16.0) - 1.0;
  let q = clamp(round(c.rgb * steps) / steps, vec3f(0.0), vec3f(1.0));
  return vec4f(q * darken, c.a);
}

// Sobel edges per channel: white where flat, darker along edges.
fn edges(c: vec4f) -> vec4f {
  let a00 = sample(-1, -1);
  let a01 = sample(0, -1);
  let a02 = sample(1, -1);
  let a10 = sample(-1, 0);
  let a12 = sample(1, 0);
  let a20 = sample(-1, 1);
  let a21 = sample(0, 1);
  let a22 = sample(1, 1);
  let gx = (a02 + a12 * 2.0 + a22) - (a00 + a10 * 2.0 + a20);
  let gy = (a20 + a21 * 2.0 + a22) - (a00 + a01 * 2.0 + a02);
  let edge = clamp((abs(gx) + abs(gy)) * 0.2, vec4f(0.0), vec4f(1.0));
  return vec4f(1.0 - edge.rgb, c.a);
}

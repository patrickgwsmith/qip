// Contrast in [-1, 1]. Positive increases contrast, negative reduces it.
override contrast: f32 = 0.0;

fn pixel(c: vec4f) -> vec4f {
  let k = clamp(contrast, -0.999, 0.999);
  let factor = select(1.0 + k, 1.0 / (1.0 - k), k >= 0.0);
  return vec4f(clamp((c.rgb - 0.5) * factor + 0.5, vec3f(0.0), vec3f(1.0)), c.a);
}

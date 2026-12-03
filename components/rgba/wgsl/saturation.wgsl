// Saturation in [-1, 1]. -1 = grayscale, 0 = unchanged, +1 = 2x saturation.
override saturation: f32 = 0.0;

fn pixel(c: vec4f) -> vec4f {
  let f = 1.0 + clamp(saturation, -1.0, 1.0);
  let luma = dot(c.rgb, vec3f(0.2126, 0.7152, 0.0722));
  return vec4f(clamp(luma + (c.rgb - luma) * f, vec3f(0.0), vec3f(1.0)), c.a);
}

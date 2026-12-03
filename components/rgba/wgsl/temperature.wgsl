// Temperature in [-1, 1]. -1 cools, +1 warms.
override temperature: f32 = 0.0;

fn pixel(c: vec4f) -> vec4f {
  let t = clamp(temperature, -1.0, 1.0);
  let scale = vec3f(1.0 + t * 0.10, 1.0 + t * 0.05, 1.0 - t * 0.10);
  return vec4f(clamp(c.rgb * scale, vec3f(0.0), vec3f(1.0)), c.a);
}

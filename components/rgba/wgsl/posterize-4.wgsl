// Rounds each colour channel to one of 4 levels.
fn pixel(c: vec4f) -> vec4f {
  return vec4f(round(c.rgb * 3.0) / 3.0, c.a);
}

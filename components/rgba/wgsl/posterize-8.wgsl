// Rounds each colour channel to one of 8 levels.
fn pixel(c: vec4f) -> vec4f {
  return vec4f(round(c.rgb * 7.0) / 7.0, c.a);
}

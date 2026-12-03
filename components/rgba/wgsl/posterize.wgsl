// Rounds each colour channel to one of levels_count levels, at most 255.
override levels_count: u32 = 8;

fn pixel(c: vec4f) -> vec4f {
  let steps = max(1.0, f32(min(levels_count, 255u)) - 1.0);
  return vec4f(round(c.rgb * steps) / steps, c.a);
}

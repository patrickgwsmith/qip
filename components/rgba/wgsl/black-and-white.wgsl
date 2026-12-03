// Rec. 601 luma in every colour channel.
fn pixel(c: vec4f) -> vec4f {
  let luma = dot(c.rgb, vec3f(0.299, 0.587, 0.114));
  return vec4f(vec3f(luma), c.a);
}

// Box-blur radius in pixels, at most 12. 0 = no-op. Three passes each way
// approximate a Gaussian.
override radius: f32 = 2.0;

fn blur_h0(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -12, 12), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v0(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -12, 12));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_h1(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -12, 12), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v1(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -12, 12));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_h2(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -12, 12), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v2(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 12.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 24; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -12, 12));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

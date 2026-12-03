// Radius in pixels of the underlying blur, at most 10. 0 = no-op.
override radius: f32 = 2.0;
// Amount in [0, 2].
override amount: f32 = 0.6;
// Threshold in [0, 1]. Smaller differences from the blur are kept as is.
override threshold: f32 = 0.02;

fn blur_h0(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -10, 10), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v0(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -10, 10));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_h1(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -10, 10), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v1(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -10, 10));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_h2(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(clamp(j - r, -10, 10), 0);
  }
  return sum * (1.0 / f32(2 * r + 1));
}

fn blur_v2(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 10.0));
  if r <= 0 { return c; }
  var sum = vec4f(0.0);
  for (var j = 0; j <= 20; j++) {
    if j > 2 * r { break; }
    sum += sample(0, clamp(j - r, -10, 10));
  }
  return sum * (1.0 / f32(2 * r + 1));
}

// Pushes the input away from its blur where they differ by the threshold.
fn sharpen(c: vec4f) -> vec4f {
  let original = input_pixel();
  let diff = original.rgb - c.rgb;
  let sharp = original.rgb + diff * clamp(amount, 0.0, 2.0);
  let changed = step(vec3f(clamp(threshold, 0.0, 1.0)), abs(diff));
  return vec4f(clamp(mix(original.rgb, sharp, changed), vec3f(0.0), vec3f(1.0)), original.a);
}

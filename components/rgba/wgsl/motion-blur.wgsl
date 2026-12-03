// Radius in pixels, at most 32. 0 = no-op.
override radius: f32 = 8.0;
// Direction in degrees.
override angle: f32 = 0.0;

// The mean of 2 * radius + 1 pixels along a line through this one.
fn motion(c: vec4f) -> vec4f {
  let r = i32(clamp(radius, 0.0, 32.0));
  if r <= 0 { return c; }
  // sin and cos by the WAT filter's polynomials.
  var x = angle * 0.017453292;
  x = x - floor(x / 6.2831855) * 6.2831855;
  if x > 3.1415927 { x = x - 6.2831855; }
  var cos_sign = 1.0;
  if x > 1.5707964 {
    x = 3.1415927 - x;
    cos_sign = -1.0;
  }
  if x < -1.5707964 {
    x = -3.1415927 - x;
    cos_sign = -1.0;
  }
  let x2 = x * x;
  let x4 = x2 * x2;
  let sn = x + (x2 * x * -0.16666667 + x4 * x * 0.008333334);
  let cs = (1.0 + (x2 * -0.5 + x4 * 0.041666668)) * cos_sign;

  // Offsets round the same wherever the pixel is. (The WAT filter rounds
  // tile-relative positions, so it can round a tie the other way.)
  var sum = vec4f(0.0);
  for (var j = 0; j <= 64; j++) {
    if j > 2 * r { break; }
    let d = f32(j - r);
    sum += sample(clamp(i32(round(d * cs)), -32, 32), clamp(i32(round(d * sn)), -32, 32));
  }
  return clamp(sum * (1.0 / f32(2 * r + 1)), vec4f(0.0), vec4f(1.0));
}

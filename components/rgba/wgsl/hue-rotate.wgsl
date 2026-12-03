// Hue rotation in degrees. Any value is accepted; it's wrapped to [-180, 180].
override hue_degrees: f32 = 0.0;

fn pixel(c: vec4f) -> vec4f {
  // sin and cos by the WAT filter's fifth- and fourth-order polynomials.
  var x = hue_degrees * 0.017453292;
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
  let x3 = x2 * x;
  let x4 = x2 * x2;
  let x5 = x4 * x;
  let s = x + (x3 * -0.16666667 + x5 * 0.008333334);
  let k = (1.0 + (x2 * -0.5 + x4 * 0.041666668)) * cos_sign;

  // SVG/CSS hue rotation matrix with Rec. 709 luma coefficients, by column.
  let from_r = vec3f(0.213 + k * 0.787 + s * -0.213, 0.213 - k * 0.213 + s * 0.143, 0.213 - k * 0.213 + s * -0.787);
  let from_g = vec3f(0.715 - k * 0.715 + s * -0.715, 0.715 + k * 0.285 + s * 0.140, 0.715 - k * 0.715 + s * 0.715);
  let from_b = vec3f(0.072 - k * 0.072 + s * 0.928, 0.072 - k * 0.072 + s * -0.283, 0.072 + k * 0.928 + s * 0.072);
  let rgb = c.r * from_r + c.g * from_g + c.b * from_b;
  return vec4f(clamp(rgb, vec3f(0.0), vec3f(1.0)), c.a);
}

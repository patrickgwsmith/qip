// CMYK halftone: a screen of dots per ink, each at its own angle.
// Max dot radius in pixels, in [1, 24].
override max_radius: f32 = 6.0;
// Screen angles in degrees.
override angle_c: f32 = 0.0;
override angle_m: f32 = 0.0;
override angle_y: f32 = 0.0;
override angle_k: f32 = 0.0;

fn halftone(c: vec4f) -> vec4f {
  // sin and cos of the four angles, one ink per lane, by the WAT filter's
  // polynomials. mix(a, b, t) with t of 0 or 1 is exactly a or b.
  var x = vec4f(angle_c, angle_m, angle_y, angle_k) * 0.017453292;
  x = x - floor(x / 6.2831855) * 6.2831855;
  x = mix(x, x - 6.2831855, 1.0 - step(x, vec4f(3.1415927)));
  let over = 1.0 - step(x, vec4f(1.5707964));
  x = mix(x, 3.1415927 - x, over);
  var cos_sign = mix(vec4f(1.0), vec4f(-1.0), over);
  let under = 1.0 - step(vec4f(-1.5707964), x);
  x = mix(x, -3.1415927 - x, under);
  cos_sign = mix(cos_sign, vec4f(-1.0), under);
  let x2 = x * x;
  let x4 = x2 * x2;
  let sn = x + (x2 * x * -0.16666667 + x4 * x * 0.008333334);
  let cs = (1.0 + (x2 * -0.5 + x4 * 0.041666668)) * cos_sign;

  // Ink amounts, with black taken out of cyan, magenta and yellow.
  let cmy = 1.0 - c.rgb;
  let k = min(cmy.r, min(cmy.g, cmy.b));
  let den = 1.0 - k;
  let ink = vec4f(select(vec3f(0.0), (cmy - k) / den, den > 0.00001), k);

  // Each ink's dot: the centre of its rotated cell, and a radius by amount.
  let cell = clamp(max_radius, 1.0, 24.0) * 2.0;
  let cell_inv = 1.0 / cell;
  let p = pixel_position();
  let u = p.x * cs - p.y * sn;
  let v = p.x * sn + p.y * cs;
  let du = u - (floor(u * cell_inv) + 0.5) * cell;
  let dv = v - (floor(v * cell_inv) + 0.5) * cell;
  let r = cell * 0.5 * ink;
  let inside = step(du * du + dv * dv, r * r) * (1.0 - step(ink, vec4f(0.0)));
  return vec4f(1.0 - min(vec3f(1.0), inside.rgb + inside.aaa), c.a);
}

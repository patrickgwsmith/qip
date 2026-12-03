// Amount in [0, 1]. 0 = none, 1 = full strength.
override amount: f32 = 0.5;
// Midpoint in [0, 1]. 1.0 means no vignette.
override midpoint: f32 = 0.75;
// Feather in [0, 1]. 0 = hard edge, 1 = very soft.
override feather: f32 = 0.5;

fn pixel(c: vec4f) -> vec4f {
  let size = image_size();
  if size.x <= 0.0 || size.y <= 0.0 { return c; }
  let aspect = size.x / size.y;
  let inv_max_dist = 1.0 / sqrt(aspect * aspect + 1.0);
  let a = clamp(amount, 0.0, 1.0);
  let mid = clamp(midpoint, 0.0, 0.999);
  let edge = mid + clamp(feather, 0.0, 1.0) * (1.0 - mid);

  let p = pixel_position();
  let dx = (p.x * (1.0 / size.x) - 0.5) * 2.0 * aspect;
  let dy = (p.y * (1.0 / size.y) - 0.5) * 2.0;
  let dist = sqrt(dx * dx + dy * dy) * inv_max_dist;
  var t = select(0.0, 1.0, dist >= mid);
  if edge > mid { t = clamp((dist - mid) / (edge - mid), 0.0, 1.0); }
  let smooth = t * t * (3.0 - 2.0 * t);
  return vec4f(c.rgb * (1.0 - a * smooth), c.a);
}

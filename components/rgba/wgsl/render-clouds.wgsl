// Grayscale fractal value noise; keeps alpha.
// Feature size in pixels, in [8, 512].
override scale: f32 = 96.0;
// Amplitude kept per octave, in [0, 0.95].
override persistence: f32 = 0.5;
// In [0.1, 2.5].
override contrast: f32 = 1.2;
// Octaves of noise, 1 to 8.
override octaves: f32 = 4.0;
override seed: f32 = 0.0;

fn clouds(c: vec4f) -> vec4f {
  let at = (pixel_position() - 0.5) * (1.0 / clamp(scale, 8.0, 512.0));
  let count = clamp(i32(octaves), 1, 8);
  let salt = u32(i32(seed)) * 1442695041u;
  let keep = clamp(persistence, 0.0, 0.95);
  var sum = 0.0;
  var amp = 1.0;
  var total = 0.0;
  var freq = 1.0;
  for (var i = 0; i < 8; i++) {
    if i >= count { break; }
    let x = at.x * freq;
    let y = at.y * freq;
    let xi = i32(floor(x));
    let yi = i32(floor(y));
    let xf = x - f32(xi);
    let yf = y - f32(yi);
    let hx0 = u32(xi) * 374761393u;
    let hx1 = u32(xi + 1) * 374761393u;
    let hy0 = u32(yi) * 668265263u + salt;
    let hy1 = u32(yi + 1) * 668265263u + salt;
    // The hash of each corner, as h ^= h >> 13; h *= K; h ^= h >> 16.
    var h00 = hx0 + hy0;
    var h10 = hx1 + hy0;
    var h01 = hx0 + hy1;
    var h11 = hx1 + hy1;
    h00 = (h00 ^ (h00 >> 13u)) * 1274126177u;
    h10 = (h10 ^ (h10 >> 13u)) * 1274126177u;
    h01 = (h01 ^ (h01 >> 13u)) * 1274126177u;
    h11 = (h11 ^ (h11 >> 13u)) * 1274126177u;
    let v00 = f32((h00 ^ (h00 >> 16u)) & 0x7fffffffu) / 2147483647.0;
    let v10 = f32((h10 ^ (h10 >> 16u)) & 0x7fffffffu) / 2147483647.0;
    let v01 = f32((h01 ^ (h01 >> 16u)) & 0x7fffffffu) / 2147483647.0;
    let v11 = f32((h11 ^ (h11 >> 16u)) & 0x7fffffffu) / 2147483647.0;
    let u = xf * (xf * (3.0 - 2.0 * xf));
    let v = yf * (yf * (3.0 - 2.0 * yf));
    let x1 = v00 + u * (v10 - v00);
    let x2 = v01 + u * (v11 - v01);
    sum = sum + (x1 + v * (x2 - x1)) * amp;
    total = total + amp;
    amp = amp * keep;
    freq = freq * 2.0;
  }
  var n = 0.0;
  if total > 0.0 { n = sum / total; }
  let g = clamp(0.5 + (n - 0.5) * clamp(contrast, 0.1, 2.5), 0.0, 1.0);
  return vec4f(vec3f(g), c.a);
}

// Runs components/rgba Tile filters the way the host does, for
// test/rgba-wgsl-ports.mjs and tools/benchmark-rgba-wgsl-ports.mjs.

import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

export const PORTS = [
  { name: "black-and-white" },
  { name: "contrast", uniforms: { contrast: 0.4 } },
  { name: "contrast", uniforms: { contrast: -0.5 } },
  { name: "hue-rotate", uniforms: { hue_degrees: 75 } },
  { name: "hue-rotate", uniforms: { hue_degrees: -200 } },
  { name: "posterize", uniforms: { levels_count: 5 } },
  { name: "posterize-4" },
  // The WAT build's tile function takes one i32, its input pointer.
  { name: "posterize-8", watTile: "pointer" },
  { name: "saturation", uniforms: { saturation: 0.6 } },
  { name: "temperature", uniforms: { temperature: 0.7 } },
  { name: "tint", uniforms: { tint: -0.6 } },
  { name: "vignette", uniforms: { amount: 0.8, midpoint: 0.5, feather: 0.7 } },
  { name: "render-clouds", uniforms: { scale: 40, octaves: 6, seed: 7, persistence: 0.6, contrast: 1.4 } },
  { name: "color-halftone", uniforms: { max_radius: 4, angle_c: 15, angle_m: 75, angle_y: 0, angle_k: 45 } },
  { name: "find-edges", edges: "tile" },
  { name: "cutout", uniforms: { levels: 5, edge_threshold: 0.1, edge_strength: 0.8 }, edges: "tile" },
  // At angles where i * sin or i * cos lands near a half, the WAT filter can
  // round a tie the other way (see motion-blur.wgsl).
  { name: "motion-blur", uniforms: { radius: 6, angle: 0 }, edges: "image" },
  { name: "motion-blur", uniforms: { radius: 9, angle: 90 }, edges: "image" },
  { name: "motion-blur", uniforms: { radius: 6, angle: 45 }, edges: "image" },
  { name: "motion-blur", uniforms: { radius: 5, angle: 160 }, edges: "image" },
  { name: "gaussian-blur", uniforms: { radius: 3 }, edges: "image" },
  { name: "unsharp-mask", uniforms: { radius: 2, amount: 1.2, threshold: 0.03 }, edges: "image" },
];

export async function instantiate(path, uniforms = {}) {
  const { instance } = await WebAssembly.instantiate(await readFile(path));
  const e = instance.exports;
  for (const [name, value] of Object.entries(uniforms)) e[`uniform_set_${name}`](value);
  return e;
}

// Runs an image through a Tile component and returns the result. With
// `pointer`, the tile function takes the input pointer instead of x and y.
export function runImage(e, pixels, width, height, tileArgs = "position") {
  e.uniform_set_width_and_height?.(width, height);
  const halo = Math.max(0, e.calculate_halo_px?.() ?? 0);
  const span = 64 + 2 * halo;
  assert.ok(e.input_bytes_cap() >= span * span * 16, "tile fits");
  const view = new Float32Array(e.memory.buffer, e.input_ptr(), span * span * 4);
  const out = new Float32Array(pixels.length);
  const clamp = (v, max) => Math.min(Math.max(v, 0), max - 1);
  for (let y = 0; y < height; y += 64) {
    for (let x = 0; x < width; x += 64) {
      for (let row = 0; row < span; row++) {
        const sy = clamp(y + row - halo, height) * width;
        for (let col = 0; col < span; col++) {
          const s = (sy + clamp(x + col - halo, width)) * 4;
          view.set(pixels.subarray(s, s + 4), (row * span + col) * 4);
        }
      }
      if (tileArgs === "pointer") e.tile_rgba32float_64x64(e.input_ptr());
      else e.tile_rgba32float_64x64(x - halo, y - halo);
      for (let row = 0; row < Math.min(64, height - y); row++) {
        for (let col = 0; col < Math.min(64, width - x); col++) {
          const s = ((row + halo) * span + col + halo) * 4;
          out.set(view.subarray(s, s + 4), ((y + row) * width + x + col) * 4);
        }
      }
    }
  }
  return out;
}

// A deterministic test image: gradients, hard-edged shapes and noise, in
// 8-bit steps as the host decodes them, with varying alpha.
export function testImage(width, height) {
  const px = new Float32Array(width * height * 4);
  let state = 0x9e3779b9;
  const noise = () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 0xffffffff;
  };
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = (y * width + x) * 4;
      const box = (x > 40 && x < 120 && y > 30 && y < 110) || (x - 220) ** 2 + (y - 120) ** 2 < 50 ** 2;
      const rgb = [x / width, y / height, box ? 0.9 : 0.2].map((v) => v * 0.8 + noise() * 0.2);
      for (let lane = 0; lane < 3; lane++) px[i + lane] = Math.round(Math.min(1, rgb[lane]) * 255) / 255;
      px[i + 3] = Math.round((0.5 + 0.5 * ((x + y) % 7) / 6) * 255) / 255;
    }
  }
  return px;
}

// Pixels whose result may differ: within `reach` of a tile edge, for WAT
// filters that clamp to the tile, or of the image edge, for those that
// clamp each pass to the padded tile.
export function mayDiffer(edges, x, y, width, height, reach) {
  if (edges === "tile") {
    const tx = x % 64;
    const ty = y % 64;
    const tileEdge = tx < reach || tx >= 64 - reach || ty < reach || ty >= 64 - reach;
    // The image edge is clamped the same way by both.
    return tileEdge;
  }
  if (edges === "image") return x < reach || y < reach || x >= width - reach || y >= height - reach;
  return false;
}

export function reachOf(port) {
  const u = port.uniforms ?? {};
  if (port.name === "gaussian-blur") return 3 * u.radius;
  if (port.name === "unsharp-mask") return 3 * u.radius;
  if (port.name === "motion-blur") return u.radius;
  return 1;
}


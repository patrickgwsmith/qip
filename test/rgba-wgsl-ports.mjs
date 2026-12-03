// Compares each components/rgba WAT filter with its WGSL port in
// components/rgba/wgsl, running both through the Tile ABI as the host does:
// 64x64 tiles, each padded by the module's own halo with edge-clamped pixels.
//
// Point filters must match bit for bit. Filters that sample neighbors may
// differ only where the WAT filter clamps to something other than the image:
// find-edges and cutout clamp to the 64x64 tile (they export no halo), and
// the box blurs clamp each pass to the padded tile rather than the image.

import assert from "node:assert/strict";
import { join } from "node:path";
import test from "node:test";

import { PORTS, instantiate, mayDiffer, reachOf, runImage, testImage } from "./lib/rgba-tile-harness.mjs";

const root = process.cwd();

const WIDTH = 300;
const HEIGHT = 200;

for (const port of PORTS) {
  const label = `${port.name} ${JSON.stringify(port.uniforms ?? {})}`;
  test(`WGSL port matches the WAT filter: ${label}`, async () => {
    const image = testImage(WIDTH, HEIGHT);
    const wat = runImage(
      await instantiate(join(root, `components/rgba/${port.name}.wasm`), port.uniforms),
      image,
      WIDTH,
      HEIGHT,
      port.watTile,
    );
    const wgsl = runImage(await instantiate(join(root, `components/rgba/wgsl/${port.name}.wasm`), port.uniforms), image, WIDTH, HEIGHT);
    const a = new Uint32Array(wat.buffer);
    const b = new Uint32Array(wgsl.buffer);
    const reach = reachOf(port);
    let differ = 0;
    let first = -1;
    for (let i = 0; i < a.length; i++) {
      if (a[i] === b[i]) continue;
      const p = i >> 2;
      const x = p % WIDTH;
      const y = Math.floor(p / WIDTH);
      if (port.edges && mayDiffer(port.edges, x, y, WIDTH, HEIGHT, reach)) continue;
      differ++;
      if (first < 0) first = i;
    }
    const at = first >> 2;
    assert.equal(
      differ,
      0,
      `${differ} lanes differ; first pixel (${at % WIDTH}, ${Math.floor(at / WIDTH)}) lane ${first & 3}: WAT ${wat[first]}, WGSL ${wgsl[first]}`,
    );
  });
}

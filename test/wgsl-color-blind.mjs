// Checks that the WGSL ports in components/rgba32float-linear give the same
// f32 bits as the Zig KTX2 color blindness components they port, for every
// severity tried, including HDR and negative values, both tritan half-planes,
// and out-of-range or NaN severities.

import { renderSize, renderedOutputPointer } from "./lib/content-component-host.mjs";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { access, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { constants } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { promisify } from "node:util";

const execFileP = promisify(execFile);
const root = process.cwd();
const qip = join(root, "qip");
const bmpToKtx = join(root, "image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.wasm");
const checkers = [
  "application/wasm/wasm-validate-core-2.0.wasm",
  "application/wasm/wasm-strict-profile.wasm",
  "application/wasm/wasm-bounded-loops.wasm",
  "application/wasm/wasm-nontrapping-divides.wasm",
].map((path) => join(root, path));

const KINDS = ["protan", "deutan", "tritan"].map((name) => ({
  name,
  zig: join(root, `image/ktx2/ktx2-rgba32float-color-blind-${name}.wasm`),
  wgsl: join(root, `components/rgba32float-linear/color-blind-${name}.wasm`),
}));

const SEVERITIES = [0, 0.05, 0.1, 0.25, 0.3, 0.37, 0.5, 0.73, 0.9, 0.99, 1, -0.5, 2, Number.NaN];
const KTX2_PIXELS_OFFSET = 224;
const WIDTH = 32;
const HEIGHT = 16;

async function ensureBuilt(t) {
  try {
    await access(qip, constants.X_OK);
    await access(bmpToKtx, constants.R_OK);
    for (const kind of KINDS) {
      await access(kind.zig, constants.R_OK);
      await access(kind.wgsl, constants.R_OK);
    }
  } catch {
    t.skip("build ./qip, the KTX2 color blind components and components-wgsl-wasm first");
    return false;
  }
  return true;
}

// A blank WIDTH x HEIGHT KTX2 RGBA32F image, from a BMP through the converter.
async function ktx2Template() {
  const dir = await mkdtemp(join(tmpdir(), "qip-wgsl-cvd-"));
  try {
    const stride = WIDTH * 4;
    const bmp = Buffer.alloc(54 + stride * HEIGHT);
    bmp.write("BM", 0, "ascii");
    bmp.writeUInt32LE(bmp.length, 2);
    bmp.writeUInt32LE(54, 10);
    bmp.writeUInt32LE(40, 14);
    bmp.writeInt32LE(WIDTH, 18);
    bmp.writeInt32LE(HEIGHT, 22);
    bmp.writeUInt16LE(1, 26);
    bmp.writeUInt16LE(32, 28);
    await writeFile(join(dir, "in.bmp"), bmp);
    await execFileP(qip, ["run", "-i", join(dir, "in.bmp"), "-o", join(dir, "out.ktx2"), bmpToKtx]);
    return await readFile(join(dir, "out.ktx2"));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}

// Primaries, grays, HDR and negative values, then pseudo-random colors.
function testPixels() {
  const fixed = [
    [1, 0, 0, 1],
    [0, 1, 0, 0.5],
    [0, 0, 1, 0.25],
    [1, 1, 0, 1],
    [0, 1, 1, 1],
    [1, 0, 1, 1],
    [0, 0, 0, 0],
    [0.18, 0.18, 0.18, 1],
    [1, 1, 1, 1],
    [2.5, 2.5, 2.5, 1],
    [4, 0.2, 0.1, 1],
    [-0.05, 0.3, 1.2, 1],
  ];
  const pixels = new Float32Array(WIDTH * HEIGHT * 4);
  let seed = 12345;
  const random = () => {
    seed = (Math.imul(seed, 1103515245) + 12345) >>> 0;
    return seed / 2 ** 32;
  };
  for (let i = 0; i < WIDTH * HEIGHT; i++) {
    const p = i < fixed.length ? fixed[i] : [random() * 1.5 - 0.1, random() * 1.5 - 0.1, random() * 1.5 - 0.1, random()];
    pixels.set(p, i * 4);
  }
  return pixels;
}

async function instantiate(path) {
  const { instance } = await WebAssembly.instantiate(await readFile(path));
  return instance.exports;
}

function run(exports, input, severity) {
  exports.uniform_set_severity(severity);
  new Uint8Array(exports.memory.buffer).set(input, exports.input_ptr());
  const size = renderSize(exports, input.length);
  assert.equal(size, input.length);
  const ptr = renderedOutputPointer(exports);
  return new Uint8Array(exports.memory.buffer, ptr, size).slice();
}

test("WGSL color blind ports match the Zig KTX2 components bit for bit", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const pixels = new Uint8Array(testPixels().buffer);
  const ktx2 = await ktx2Template();
  assert.equal(ktx2.length, KTX2_PIXELS_OFFSET + pixels.length);
  ktx2.set(pixels, KTX2_PIXELS_OFFSET);

  for (const kind of KINDS) {
    const zig = await instantiate(kind.zig);
    const wgsl = await instantiate(kind.wgsl);
    for (const severity of SEVERITIES) {
      const expected = new Uint32Array(run(zig, ktx2, severity).subarray(KTX2_PIXELS_OFFSET).slice().buffer);
      const actual = new Uint32Array(run(wgsl, pixels, severity).buffer);
      let first = -1;
      let differ = 0;
      for (let i = 0; i < expected.length; i++) {
        if (expected[i] === actual[i]) continue;
        differ++;
        if (first < 0) first = i;
      }
      assert.equal(differ, 0, `${kind.name} severity ${severity}: ${differ} lanes differ, first at pixel ${first >> 2} lane ${first & 3}`);
      if (severity === 0) assert.deepEqual(actual, new Uint32Array(pixels.buffer), `${kind.name}: severity 0 is exact`);
    }
  }
});

test("tritan pixels cover both Brettel half-planes", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const n = [0.039014608, -0.027880758, -0.01113385];
  const pixels = testPixels();
  let positive = 0;
  let negative = 0;
  for (let i = 0; i < pixels.length; i += 4) {
    const side = pixels[i] * n[0] + pixels[i + 1] * n[1] + pixels[i + 2] * n[2];
    if (side >= 0) positive++;
    else negative++;
  }
  assert.ok(positive > 10 && negative > 10, `half-plane coverage ${positive}/${negative}`);
});

test("WGSL color blind ports pass Core 2.0, strict profile, bounded loops and non-trapping divides", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const dir = await mkdtemp(join(tmpdir(), "qip-wgsl-cvd-check-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  for (const kind of KINDS) {
    const out = join(dir, `${kind.name}.wasm`);
    await execFileP(qip, ["run", "-i", kind.wgsl, "-o", out, "--", ...checkers]);
    assert.deepEqual(await readFile(out), await readFile(kind.wgsl), `${kind.name}: checks pass bytes through`);
  }
});

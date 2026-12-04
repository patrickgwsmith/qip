// Checks the WGSL sRGB transfer pair: components/rgba32float-srgb/to-linear
// decodes like the Zig BMP-to-KTX2 converter and the sRGB formula, and
// components/rgba32float-linear/to-srgb undoes it, including for HDR and
// negative values. Also checks that the pair wraps a linear-light filter.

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
const toLinear = join(root, "components/rgba32float-srgb/to-linear.wasm");
const toSrgb = join(root, "components/rgba32float-linear/to-srgb.wasm");
const deutan = join(root, "components/rgba32float-linear/color-blind-deutan.wasm");
const checkers = [
  "application/wasm/wasm-validate-core-2.0.wasm",
  "application/wasm/wasm-strict-profile.wasm",
  "application/wasm/wasm-bounded-loops.wasm",
  "application/wasm/wasm-nontrapping-divides.wasm",
].map((path) => join(root, path));
const KTX2_PIXELS_OFFSET = 224;

async function ensureBuilt(t) {
  try {
    await access(qip, constants.X_OK);
    for (const path of [bmpToKtx, toLinear, toSrgb, deutan]) await access(path, constants.R_OK);
  } catch {
    t.skip("build ./qip, the BMP to KTX2 converter and components-wgsl-wasm first");
    return false;
  }
  return true;
}

async function instantiate(path) {
  const { instance } = await WebAssembly.instantiate(await readFile(path));
  return instance.exports;
}

function run(exports, floats, uniforms = {}) {
  for (const [name, value] of Object.entries(uniforms)) exports[`uniform_set_${name}`](value);
  const input = new Uint8Array(floats.buffer, floats.byteOffset, floats.byteLength);
  new Uint8Array(exports.memory.buffer).set(input, exports.input_ptr());
  const size = renderSize(exports, input.length);
  assert.equal(size, input.length);
  const ptr = renderedOutputPointer(exports);
  return new Float32Array(new Uint8Array(exports.memory.buffer, ptr, size).slice().buffer);
}

const decode = (v) => Math.sign(v) * (Math.abs(v) <= 0.04045 ? Math.abs(v) / 12.92 : ((Math.abs(v) + 0.055) / 1.055) ** 2.4);
const encode = (v) => Math.sign(v) * (Math.abs(v) <= 0.0031308 ? Math.abs(v) * 12.92 : 1.055 * Math.abs(v) ** (1 / 2.4) - 0.055);

function assertClose(actual, expected, tolerance, label) {
  const limit = tolerance * Math.max(1, Math.abs(expected));
  assert.ok(Math.abs(actual - expected) <= limit, `${label}: got ${actual}, expected ${expected}`);
}

// Every 8-bit level as gray, with alpha = level / 255.
function levels() {
  const pixels = new Float32Array(256 * 4);
  for (let i = 0; i < 256; i++) pixels.fill(i / 255, i * 4, i * 4 + 4);
  return pixels;
}

// 8-bit range, both sides of each curve's knee, HDR and negative values.
function widePixels() {
  const values = [0, 0.001, 0.003, 0.0031308, 0.0032, 0.04, 0.04045, 0.041, 0.18, 0.5, 1, 1.5, 4, 16, -0.001, -0.02, -0.25, -1, -3];
  const pixels = new Float32Array(values.length * 4);
  values.forEach((v, i) => pixels.set([v, values[(i + 5) % values.length], values[(i + 11) % values.length], i / values.length], i * 4));
  return pixels;
}

test("to-linear matches the Zig BMP to KTX2 converter on all 256 levels", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const dir = await mkdtemp(join(tmpdir(), "qip-wgsl-srgb-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const bmp = Buffer.alloc(54 + 256 * 4);
  bmp.write("BM", 0, "ascii");
  bmp.writeUInt32LE(bmp.length, 2);
  bmp.writeUInt32LE(54, 10);
  bmp.writeUInt32LE(40, 14);
  bmp.writeInt32LE(256, 18);
  bmp.writeInt32LE(1, 22);
  bmp.writeUInt16LE(1, 26);
  bmp.writeUInt16LE(32, 28);
  for (let i = 0; i < 256; i++) bmp.fill(i, 54 + i * 4, 54 + i * 4 + 4);
  await writeFile(join(dir, "in.bmp"), bmp);
  await execFileP(qip, ["run", "-i", join(dir, "in.bmp"), "-o", join(dir, "out.ktx2"), bmpToKtx]);
  const ktx2 = await readFile(join(dir, "out.ktx2"));
  assert.equal(ktx2.length, KTX2_PIXELS_OFFSET + 256 * 16);
  const expected = new Float32Array(new Uint8Array(ktx2.subarray(KTX2_PIXELS_OFFSET)).buffer);

  const actual = run(await instantiate(toLinear), levels());
  for (let i = 0; i < 256; i++) {
    for (let lane = 0; lane < 3; lane++) assertClose(actual[i * 4 + lane], expected[i * 4 + lane], 2e-6, `level ${i} lane ${lane}`);
    assert.equal(actual[i * 4 + 3], expected[i * 4 + 3], `level ${i} alpha`);
  }
  assert.equal(actual[0], 0);
  assertClose(actual[255 * 4], 1, 1e-6, "white");
});

test("to-linear and to-srgb follow the sRGB formula, mirror negatives and keep alpha", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const input = widePixels();
  const linear = run(await instantiate(toLinear), input);
  const encoded = run(await instantiate(toSrgb), input);
  for (let i = 0; i < input.length; i++) {
    if ((i & 3) === 3) {
      assert.equal(linear[i], input[i], `to-linear alpha ${i >> 2}`);
      assert.equal(encoded[i], input[i], `to-srgb alpha ${i >> 2}`);
      continue;
    }
    assertClose(linear[i], decode(input[i]), 4e-6, `to-linear ${input[i]}`);
    assertClose(encoded[i], encode(input[i]), 4e-6, `to-srgb ${input[i]}`);
  }
});

test("to-srgb undoes to-linear, and the 8-bit levels survive exactly after rounding", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const decoder = await instantiate(toLinear);
  const encoder = await instantiate(toSrgb);

  const wide = widePixels();
  const back = run(encoder, run(decoder, wide));
  for (let i = 0; i < wide.length; i++) assertClose(back[i], wide[i], 1e-5, `round trip of ${wide[i]}`);

  const bytes = run(encoder, run(decoder, levels()));
  for (let i = 0; i < 256; i++) {
    for (let lane = 0; lane < 4; lane++) assert.equal(Math.round(bytes[i * 4 + lane] * 255), i, `level ${i} lane ${lane}`);
  }
});

test("the pair wraps a linear-light filter for sRGB pixels", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const decoder = await instantiate(toLinear);
  const encoder = await instantiate(toSrgb);
  const filter = await instantiate(deutan);
  // sRGB red, green, mid gray and white.
  const input = new Float32Array([1, 0, 0, 1, 0, 1, 0, 1, 0.5, 0.5, 0.5, 0.5, 1, 1, 1, 1]);

  const unchanged = run(encoder, run(filter, run(decoder, input), { severity: 0 }));
  for (let i = 0; i < input.length; i++) assertClose(unchanged[i], input[i], 1e-5, `severity 0 lane ${i}`);

  const simulated = run(encoder, run(filter, run(decoder, input), { severity: 1 }));
  // Machado 2009 deuteranopia row sums are 1, so grays stay gray.
  for (const pixel of [2, 3]) {
    for (let lane = 0; lane < 3; lane++) assertClose(simulated[pixel * 4 + lane], input[pixel * 4 + lane], 1e-4, `gray pixel ${pixel} lane ${lane}`);
  }
  // Red and green move toward each other: red gains green, green gains red.
  assert.ok(simulated[1] > 0.5, `red gains green: ${simulated[1]}`);
  assert.ok(simulated[4] > 0.5, `green gains red: ${simulated[4]}`);
  // Filtering the sRGB values directly, without the pair, gives a different answer.
  const direct = run(filter, input, { severity: 1 });
  assert.ok(Math.abs(direct[1] - simulated[1]) > 0.05, `linear light matters: ${direct[1]} vs ${simulated[1]}`);
});

test("the qip CLI chains to-linear, a filter and to-srgb", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const dir = await mkdtemp(join(tmpdir(), "qip-wgsl-srgb-cli-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const input = levels();
  await writeFile(join(dir, "in.rgba32f"), new Uint8Array(input.buffer));
  await execFileP(qip, ["run", "-i", join(dir, "in.rgba32f"), "-o", join(dir, "out.rgba32f"), "--", toLinear, deutan, toSrgb]);
  const file = await readFile(join(dir, "out.rgba32f"));
  const output = new Float32Array(new Uint8Array(file).buffer);
  assert.equal(output.length, input.length);
  for (let i = 0; i < input.length; i++) assertClose(output[i], input[i], 1e-4, `gray lane ${i}`);
});

test("the sRGB transfer pair passes Core 2.0, strict profile, bounded loops and non-trapping divides", async (t) => {
  if (!(await ensureBuilt(t))) return;
  const dir = await mkdtemp(join(tmpdir(), "qip-wgsl-srgb-check-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  for (const [name, path] of [["to-linear", toLinear], ["to-srgb", toSrgb]]) {
    const out = join(dir, `${name}.wasm`);
    await execFileP(qip, ["run", "-i", path, "-o", out, "--", ...checkers]);
    assert.deepEqual(await readFile(out), await readFile(path), `${name}: checks pass bytes through`);
  }
});

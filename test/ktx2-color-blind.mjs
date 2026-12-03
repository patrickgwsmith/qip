import {
  renderSize as qipRenderSize,
  renderedOutputPointer as qipRenderedOutputPointer,
} from "./lib/content-component-host.mjs";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { access, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { constants } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const execFileP = promisify(execFile);
const qip = fileURLToPath(new URL("../qip", import.meta.url));
const bmpToKtx = fileURLToPath(
  new URL("../image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.wasm", import.meta.url),
);
const ktxToBmp = fileURLToPath(
  new URL("../image/ktx2/ktx2-rgba32float-to-bmp-b8g8r8a8-srgb.wasm", import.meta.url),
);
const protanWasm = fileURLToPath(
  new URL("../image/ktx2/ktx2-rgba32float-color-blind-protan.wasm", import.meta.url),
);
const deutanWasm = fileURLToPath(
  new URL("../image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm", import.meta.url),
);
const tritanWasm = fileURLToPath(
  new URL("../image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm", import.meta.url),
);
const rgba8Resize = fileURLToPath(
  new URL("../image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3.wasm", import.meta.url),
);
const core20Validator = fileURLToPath(
  new URL("../application/wasm/wasm-validate-core-2.0.wasm", import.meta.url),
);
const strictProfile = fileURLToPath(
  new URL("../application/wasm/wasm-strict-profile.wasm", import.meta.url),
);
const boundedLoops = fileURLToPath(
  new URL("../application/wasm/wasm-bounded-loops.wasm", import.meta.url),
);
const memoryResumable = fileURLToPath(
  new URL("../application/wasm/wasm-memory-resumable.wasm", import.meta.url),
);

const ALL_MODULES = [
  { name: "protan", path: protanWasm },
  { name: "deutan", path: deutanWasm },
  { name: "tritan", path: tritanWasm },
];

const EXPECTED_CONTENT_TYPE =
  "image/ktx2;vkFormat=R32G32B32A32_SFLOAT;colorPrimaries=BT709;transferFunction=LINEAR";

async function ensurePrerequisites(t) {
  try {
    await access(qip, constants.X_OK);
    await access(bmpToKtx, constants.R_OK);
    await access(ktxToBmp, constants.R_OK);
    for (const mod of ALL_MODULES) {
      await access(mod.path, constants.R_OK);
    }
  } catch {
    t.skip("build ./qip and the KTX2 color blind components first");
  }
}

function buildBMP(width, height, pixelAt) {
  const stride = width * 4;
  const bmp = Buffer.alloc(54 + stride * height);
  bmp.write("BM", 0, "ascii");
  bmp.writeUInt32LE(bmp.length, 2);
  bmp.writeUInt32LE(54, 10);
  bmp.writeUInt32LE(40, 14);
  bmp.writeInt32LE(width, 18);
  bmp.writeInt32LE(height, 22);
  bmp.writeUInt16LE(1, 26);
  bmp.writeUInt16LE(32, 28);
  for (let y = 0; y < height; y += 1) {
    const storedY = height - 1 - y;
    for (let x = 0; x < width; x += 1) {
      const [r, g, b, a] = pixelAt(x, y);
      bmp.set([b, g, r, a], 54 + storedY * stride + x * 4);
    }
  }
  return bmp;
}

function logicalPixels(bmp) {
  const width = bmp.readInt32LE(18);
  const signedHeight = bmp.readInt32LE(22);
  const height = Math.abs(signedHeight);
  const offset = bmp.readUInt32LE(10);
  const result = [];
  for (let y = 0; y < height; y += 1) {
    const storedY = signedHeight < 0 ? y : height - 1 - y;
    for (let x = 0; x < width; x += 1) {
      const p = offset + (storedY * width + x) * 4;
      result.push([bmp[p + 2], bmp[p + 1], bmp[p], bmp[p + 3]]);
    }
  }
  return result;
}

function readKtxFloatPixels(ktx) {
  const width = ktx.readUInt32LE(20);
  const height = ktx.readUInt32LE(24);
  const pixels = [];
  for (let i = 0; i < width * height; i += 1) {
    const base = 224 + i * 16;
    pixels.push([
      ktx.readFloatLE(base),
      ktx.readFloatLE(base + 4),
      ktx.readFloatLE(base + 8),
      ktx.readFloatLE(base + 12),
    ]);
  }
  return pixels;
}

function writeKtxFloatPixels(templateKtx, pixels) {
  const copy = Buffer.from(templateKtx);
  for (let i = 0; i < pixels.length; i += 1) {
    const base = 224 + i * 16;
    copy.writeFloatLE(pixels[i][0], base);
    copy.writeFloatLE(pixels[i][1], base + 4);
    copy.writeFloatLE(pixels[i][2], base + 8);
    copy.writeFloatLE(pixels[i][3], base + 12);
  }
  return copy;
}

function assertApproxPixel(actual, expected, eps, label) {
  for (let c = 0; c < 4; c += 1) {
    assert.ok(
      Math.abs(actual[c] - expected[c]) <= eps,
      `${label}[${c}]: expected ${expected[c]}, got ${actual[c]}`,
    );
  }
}

async function runPipeline(args, inputPath, outputPath) {
  await execFileP(qip, ["run", "-i", inputPath, "-o", outputPath, "--", ...args]);
  return readFile(outputPath);
}

test("protan, deutan, and tritan match Machado 2009 and Brettel 1997 linear RGB math", async (t) => {
  await ensurePrerequisites(t);
  const dir = await mkdtemp(join(tmpdir(), "qip-ktx2-cvd-"));
  t.after(() => rm(dir, { recursive: true, force: true }));

  // 5 pixels: red, green, blue, white, HDR orange with distinct alphas.
  const bmpPath = join(dir, "in.bmp");
  await writeFile(
    bmpPath,
    buildBMP(5, 1, (x) => [x * 50, 0, 0, 255]),
  );
  const baseKtx = await runPipeline([bmpToKtx], bmpPath, join(dir, "base.ktx2"));
  const testPixels = [
    [1.0, 0.0, 0.0, 0.25], // pure red (tritan plane 1: dot > 0)
    [0.0, 1.0, 0.0, 0.5], // pure green (tritan plane 2: dot < 0)
    [0.0, 0.0, 1.0, 0.75], // pure blue (tritan plane 2: dot < 0)
    [0.5, 0.5, 0.5, 1.0], // neutral gray
    [2.0, 2.0, 0.0, 0.875], // HDR bright yellow
  ];
  const ktxPath = join(dir, "pixels.ktx2");
  await writeFile(ktxPath, writeKtxFloatPixels(baseKtx, testPixels));

  // Protan (Machado 2009 severity=1.0 default)
  const protanFull = readKtxFloatPixels(
    await runPipeline([protanWasm], ktxPath, join(dir, "protan-1.ktx2")),
  );
  assertApproxPixel(protanFull[0], [0.152286, 0.114503, -0.003882, 0.25], 1e-5, "protan red");
  assertApproxPixel(protanFull[1], [1.052583, 0.786281, -0.048116, 0.5], 1e-5, "protan green");
  assertApproxPixel(protanFull[2], [-0.204868, 0.099216, 1.051998, 0.75], 1e-5, "protan blue");
  assertApproxPixel(protanFull[3], [0.5, 0.5, 0.5, 1.0], 1e-5, "protan gray");
  assert.ok(protanFull[4][0] > 2.0 && protanFull[4][3] === 0.875, "protan HDR preserves headroom and alpha");

  // Protan interpolated severity=0.25 (midpoint of Machado 0.2 and 0.3)
  const protan25 = readKtxFloatPixels(
    await runPipeline([protanWasm, "-u", "severity=0.25"], ktxPath, join(dir, "protan-025.ktx2")),
  );
  assertApproxPixel(
    protan25[0],
    [(0.734766 + 0.630323) / 2, (0.05184 + 0.069181) / 2, (-0.004928 - 0.006308) / 2, 0.25],
    1e-5,
    "protan severity=0.25 red",
  );

  // Deutan (Machado 2009 severity=1.0 default)
  const deutanFull = readKtxFloatPixels(
    await runPipeline([deutanWasm], ktxPath, join(dir, "deutan-1.ktx2")),
  );
  assertApproxPixel(deutanFull[0], [0.367322, 0.280085, -0.01182, 0.25], 1e-5, "deutan red");
  assertApproxPixel(deutanFull[1], [0.860646, 0.672501, 0.04294, 0.5], 1e-5, "deutan green");
  assertApproxPixel(deutanFull[2], [-0.227968, 0.047413, 0.968881, 0.75], 1e-5, "deutan blue");
  assertApproxPixel(deutanFull[3], [0.5, 0.5, 0.5, 1.0], 1e-5, "deutan gray");

  // Deutan severity=0.5 (exact Machado 0.5 matrix)
  const deutan50 = readKtxFloatPixels(
    await runPipeline([deutanWasm, "-u", "severity=0.5"], ktxPath, join(dir, "deutan-05.ktx2")),
  );
  assertApproxPixel(deutan50[0], [0.547494, 0.181692, -0.01041, 0.25], 1e-5, "deutan severity=0.5 red");

  // Tritan (Brettel 1997 severity=1.0 default, both half-planes)
  const tritanFull = readKtxFloatPixels(
    await runPipeline([tritanWasm], ktxPath, join(dir, "tritan-1.ktx2")),
  );
  // Pure red -> plane 1 (dot = +0.03901 >= 0)
  assertApproxPixel(tritanFull[0], [1.01277, -0.01243, 0.07589, 0.25], 2e-5, "tritan plane 1 red");
  // Pure green -> plane 2 (dot = -0.02788 < 0)
  assertApproxPixel(tritanFull[1], [0.18979, 0.81526, 1.12767, 0.5], 2e-5, "tritan plane 2 green");
  // Pure blue -> plane 2 (dot = -0.01113 < 0)
  assertApproxPixel(tritanFull[2], [-0.12657, 0.1232, 0.24796, 0.75], 2e-5, "tritan plane 2 blue");
  // Neutral gray stays gray
  assertApproxPixel(tritanFull[3], [0.5, 0.5, 0.5, 1.0], 1e-5, "tritan gray");

  // Tritan severity=0.5 (linear interpolation between identity and Brettel 1997)
  const tritan50 = readKtxFloatPixels(
    await runPipeline([tritanWasm, "-u", "severity=0.5"], ktxPath, join(dir, "tritan-05.ktx2")),
  );
  assertApproxPixel(
    tritan50[0],
    [(1.0 + 1.01277) / 2, -0.01243 / 2, 0.07589 / 2, 0.25],
    2e-5,
    "tritan severity=0.5 red",
  );
  assertApproxPixel(
    tritan50[2],
    [-0.12657 / 2, 0.1232 / 2, (1.0 + 0.24796) / 2, 0.75],
    2e-5,
    "tritan severity=0.5 blue",
  );
});

test("BMP round-trip is pixel-exact at severity=0 and preserves alpha at severity=1", async (t) => {
  await ensurePrerequisites(t);
  const dir = await mkdtemp(join(tmpdir(), "qip-ktx2-cvd-bmp-"));
  t.after(() => rm(dir, { recursive: true, force: true }));

  const bmp = buildBMP(4, 1, (x) => [
    [220, 40, 30, 40],
    [40, 210, 50, 120],
    [30, 60, 230, 200],
    [128, 128, 128, 255],
  ][x]);
  const inputPath = join(dir, "in.bmp");
  await writeFile(inputPath, bmp);
  const before = logicalPixels(bmp);

  for (const mod of ALL_MODULES) {
    const idBmp = await runPipeline(
      [bmpToKtx, mod.path, "-u", "severity=0", ktxToBmp],
      inputPath,
      join(dir, `${mod.name}-id.bmp`),
    );
    assert.deepEqual(logicalPixels(idBmp), before, `${mod.name}: severity=0 must be pixel-exact`);

    const fullBmp = await runPipeline(
      [bmpToKtx, mod.path, ktxToBmp],
      inputPath,
      join(dir, `${mod.name}-full.bmp`),
    );
    const after = logicalPixels(fullBmp);
    assert.notDeepEqual(after, before, `${mod.name}: severity=1 should alter chromatic pixels`);
    assert.deepEqual(
      after.map((p) => p[3]),
      before.map((p) => p[3]),
      `${mod.name}: alpha must be preserved`,
    );
    assert.deepEqual(after[3], before[3], `${mod.name}: neutral gray must be unchanged`);
  }
});

test("ABI exports, disjoint output buffer, uniform clamping, and reset after render", async (t) => {
  await ensurePrerequisites(t);
  const dir = await mkdtemp(join(tmpdir(), "qip-ktx2-cvd-abi-"));
  t.after(() => rm(dir, { recursive: true, force: true }));

  const bmpPath = join(dir, "in.bmp");
  await writeFile(bmpPath, buildBMP(1, 1, () => [255, 0, 0, 200]));
  const input = await runPipeline([bmpToKtx], bmpPath, join(dir, "in.ktx2"));

  for (const mod of ALL_MODULES) {
    const bytes = await readFile(mod.path);
    const { instance } = await WebAssembly.instantiate(bytes, {});
    const exp = instance.exports;
    const mem = new Uint8Array(exp.memory.buffer);
    const decoder = new TextDecoder();

    const inType = decoder.decode(
      mem.subarray(exp.input_content_type_ptr(), exp.input_content_type_ptr() + exp.input_content_type_size()),
    );
    const outType = decoder.decode(
      mem.subarray(exp.output_content_type_ptr(), exp.output_content_type_ptr() + exp.output_content_type_size()),
    );
    assert.equal(inType, EXPECTED_CONTENT_TYPE, `${mod.name}: input content type`);
    assert.equal(outType, EXPECTED_CONTENT_TYPE, `${mod.name}: output content type`);
    assert.equal(exp.input_bytes_cap(), exp.output_bytes_cap(), `${mod.name}: matching caps`);

    // Uniform clamping and NaN fallback.
    assert.equal(exp.uniform_set_severity(-0.5), 0);
    assert.equal(exp.uniform_set_severity(2.5), 1);
    assert.equal(exp.uniform_set_severity(Number.NaN), 1);

    // First render with severity=0 -> identity and disjoint buffer.
    assert.equal(exp.uniform_set_severity(0), 0);
    mem.set(input, exp.input_ptr());
    const size0 = qipRenderSize(exp, input.length);
    const outPtr0 = qipRenderedOutputPointer(exp);
    assert.equal(size0, input.length);
    assert.notEqual(exp.input_ptr(), outPtr0, `${mod.name}: output buffer must be disjoint`);
    const out0 = Buffer.from(mem.subarray(outPtr0, outPtr0 + size0));
    assert.deepEqual(out0, input, `${mod.name}: severity=0 returns exact input bytes`);

    // Second render WITHOUT calling uniform_set_severity -> must have reset to 1.0.
    mem.set(input, exp.input_ptr());
    const size1 = qipRenderSize(exp, input.length);
    const outPtr1 = qipRenderedOutputPointer(exp);
    const out1 = Buffer.from(mem.subarray(outPtr1, outPtr1 + size1));
    assert.notDeepEqual(out1, input, `${mod.name}: severity must reset to 1.0 after render`);
  }
});

test("traps on profile mismatch and non-finite pixels, and pipeline rejects RGBA8 input", async (t) => {
  await ensurePrerequisites(t);
  const dir = await mkdtemp(join(tmpdir(), "qip-ktx2-cvd-err-"));
  t.after(() => rm(dir, { recursive: true, force: true }));

  const bmpPath = join(dir, "in.bmp");
  await writeFile(bmpPath, buildBMP(1, 1, () => [128, 64, 32, 255]));
  const validKtx = await runPipeline([bmpToKtx], bmpPath, join(dir, "valid.ktx2"));

  const badFormat = Buffer.from(validKtx);
  badFormat.writeUInt32LE(97, 12); // VK_FORMAT_R16G16B16A16_SFLOAT
  const badFormatPath = join(dir, "bad-format.ktx2");
  await writeFile(badFormatPath, badFormat);

  const nanKtx = writeKtxFloatPixels(validKtx, [[Number.NaN, 0.5, 0.5, 1.0]]);
  const nanPath = join(dir, "nan.ktx2");
  await writeFile(nanPath, nanKtx);

  for (const mod of ALL_MODULES) {
    await assert.rejects(
      execFileP(qip, ["run", "-i", badFormatPath, "-o", join(dir, `${mod.name}-bad.ktx2`), "--", mod.path]),
      `${mod.name}: must trap on mismatched KTX2 format`,
    );
    await assert.rejects(
      execFileP(qip, ["run", "-i", nanPath, "-o", join(dir, `${mod.name}-nan.ktx2`), "--", mod.path]),
      `${mod.name}: must trap on non-finite RGB`,
    );
    await assert.rejects(
      execFileP(qip, ["dry", "run", rgba8Resize, mod.path]),
      `${mod.name}: pipeline must reject RGBA8 sRGB input before running`,
    );
  }
});

test("compiled wasm modules pass Core 2.0, strict profile, bounded loops, and memory resumable checks", async (t) => {
  await ensurePrerequisites(t);
  for (const checker of [core20Validator, strictProfile, boundedLoops, memoryResumable]) {
    try {
      await access(checker, constants.R_OK);
    } catch {
      t.skip("build Wasm checker components first");
      return;
    }
  }
  const dir = await mkdtemp(join(tmpdir(), "qip-ktx2-cvd-wasm-"));
  t.after(() => rm(dir, { recursive: true, force: true }));

  for (const mod of ALL_MODULES) {
    const out = await runPipeline(
      [core20Validator, strictProfile, boundedLoops, memoryResumable],
      mod.path,
      join(dir, `${mod.name}.checked.wasm`),
    );
    const original = await readFile(mod.path);
    assert.equal(out.length, original.length, `${mod.name}: strict checks should pass bytes through`);
  }
});

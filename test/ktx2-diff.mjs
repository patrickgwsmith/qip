// Integration tests for the composable KTX2 image diff components and JSON
// score combiner:
//   - image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.wasm
//   - image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.wasm
//   - image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.wasm
//   - application/json/diff-score-combine.wasm
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

const QIP = process.env.QIP_BIN ?? "./qip";
const DEFAULT_UUID = "00000000-0000-0000-0000-000000000000";
const RELATED_KTX2_TYPE = `multipart/related;type="image/ktx2";boundary=uuid-${DEFAULT_UUID}`;
const CANONICAL_KTX2_TYPE = "image/ktx2;vkFormat=R8G8B8A8_SRGB;colorPrimaries=BT709;transferFunction=SRGB";

const DIFF_PIXEL = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.wasm";
const DIFF_SSIM = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.wasm";
const DIFF_IMAGE = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.wasm";
const SCORE_COMBINE = "application/json/diff-score-combine.wasm";
const KTX2_TO_PNG = "image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm";
const THORVG = "image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm";
const ZIG_SIMD_SVG = "image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.wasm";
const TIGER_SVG = "test/fixtures/svg/ghostscript-tiger.svg";

async function load(path) {
  const { instance } = await WebAssembly.instantiate(readFileSync(path), {});
  return instance.exports;
}

function readString(ex, ptr, size) {
  return Buffer.from(new Uint8Array(ex.memory.buffer, ptr, size)).toString("utf8");
}

function decodeResult(raw) {
  const bits = BigInt.asUintN(64, raw);
  return {
    failed: Number(bits >> 63n),
    ptr: Number((bits >> 32n) & 0x7fff_ffffn),
    sizeOrFailure: Number(bits & 0xffff_ffffn),
  };
}

function relatedBody(uuid, parts) {
  const chunks = [];
  for (const [type, body] of parts) {
    chunks.push(Buffer.from(`--uuid-${uuid}\r\nContent-Type: ${type}\r\n\r\n`), body, Buffer.from("\r\n"));
  }
  chunks.push(Buffer.from(`--uuid-${uuid}--\r\n`));
  return Buffer.concat(chunks);
}

function patchBoundary(ex, uuid) {
  const typePtr = ex.input_content_type_ptr();
  const typeSize = ex.input_content_type_size();
  new Uint8Array(ex.memory.buffer, typePtr + typeSize - 36, 36).set(Buffer.from(uuid));
}

function runRelated(ex, parts, { uuid = DEFAULT_UUID } = {}) {
  patchBoundary(ex, uuid);
  const body = relatedBody(uuid, parts);
  assert.ok(body.length <= ex.input_bytes_cap());
  new Uint8Array(ex.memory.buffer, ex.input_ptr(), body.length).set(body);
  const res = decodeResult(ex.render(body.length));
  if (res.failed) {
    const modes = ex.failure_modes_per_input_offset();
    return {
      ok: false,
      offset: Math.floor(res.sizeOrFailure / modes),
      mode: res.sizeOrFailure % modes,
    };
  }
  return {
    ok: true,
    bytes: Buffer.from(new Uint8Array(ex.memory.buffer, res.ptr, res.sizeOrFailure)),
  };
}

function runUtf8(ex, text) {
  const buf = Buffer.from(text, "utf8");
  assert.ok(buf.length <= ex.input_utf8_cap());
  new Uint8Array(ex.memory.buffer, ex.input_ptr(), buf.length).set(buf);
  const res = decodeResult(ex.render(buf.length));
  if (res.failed) {
    const modes = ex.failure_modes_per_input_offset();
    return {
      ok: false,
      offset: Math.floor(res.sizeOrFailure / modes),
      mode: res.sizeOrFailure % modes,
    };
  }
  return {
    ok: true,
    text: readString(ex, res.ptr, res.sizeOrFailure),
  };
}

function makeKtx2(width, height, pixels) {
  const headerSize = 224;
  assert.equal(pixels.length, width * height * 4);
  const buf = Buffer.alloc(headerSize + pixels.length);
  Buffer.from([0xab, 0x4b, 0x54, 0x58, 0x20, 0x32, 0x30, 0xbb, 0x0d, 0x0a, 0x1a, 0x0a]).copy(buf, 0);
  buf.writeUInt32LE(43, 12); // VK_FORMAT_R8G8B8A8_SRGB
  buf.writeUInt32LE(1, 16);
  buf.writeUInt32LE(width, 20);
  buf.writeUInt32LE(height, 24);
  buf.writeUInt32LE(1, 36);
  buf.writeUInt32LE(1, 40);
  buf.writeUInt32LE(104, 48);
  buf.writeUInt32LE(92, 52);
  buf.writeUInt32LE(196, 56);
  buf.writeUInt32LE(24, 60);
  buf.writeBigUInt64LE(BigInt(headerSize), 80);
  buf.writeBigUInt64LE(BigInt(pixels.length), 88);
  buf.writeBigUInt64LE(BigInt(pixels.length), 96);
  const dfd = Buffer.from([
    0x5c, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x58, 0x00, 0x01, 0x01, 0x02, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x07, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00,
    0x08, 0x00, 0x07, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00,
    0x10, 0x00, 0x07, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00,
    0x18, 0x00, 0x07, 0x1f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0x00, 0x00, 0x00,
  ]);
  dfd.copy(buf, 104);
  const kvd = Buffer.from([
    0x12, 0x00, 0x00, 0x00,
    0x4b, 0x54, 0x58, 0x6f, 0x72, 0x69, 0x65, 0x6e,
    0x74, 0x61, 0x74, 0x69, 0x6f, 0x6e, 0x00, 0x72,
    0x64, 0x00, 0x00, 0x00,
  ]);
  kvd.copy(buf, 196);
  pixels.copy(buf, headerSize);
  return buf;
}

test("all four diff components declare expected ABI metadata and zero imports", async () => {
  for (const [path, inType, outType, modes] of [
    [DIFF_PIXEL, RELATED_KTX2_TYPE, "application/json", 2],
    [DIFF_SSIM, RELATED_KTX2_TYPE, "application/json", 2],
    [DIFF_IMAGE, RELATED_KTX2_TYPE, CANONICAL_KTX2_TYPE, 2],
    [SCORE_COMBINE, "application/json", "application/json", 3],
  ]) {
    const mod = await WebAssembly.compile(readFileSync(path));
    assert.deepEqual(WebAssembly.Module.imports(mod), [], `${path} must have no imports`);
    const instance = await WebAssembly.instantiate(mod, {});
    const ex = instance.exports;
    assert.equal(readString(ex, ex.input_content_type_ptr(), ex.input_content_type_size()), inType);
    assert.equal(readString(ex, ex.output_content_type_ptr(), ex.output_content_type_size()), outType);
    assert.equal(ex.failure_modes_per_input_offset(), modes);
  }
});

test("KTX2 diff components read patched boundary, reset uniforms, and recover after rejection", async () => {
  const pixelEx = await load(DIFF_PIXEL);
  const ssimEx = await load(DIFF_SSIM);
  const imageEx = await load(DIFF_IMAGE);

  const a = makeKtx2(4, 1, Buffer.from([
    0, 0, 0, 255,
    145, 145, 145, 255,
    255, 255, 255, 255,
    255, 255, 255, 255,
  ]));
  const b = makeKtx2(4, 1, Buffer.from([
    0, 0, 0, 255,
    110, 110, 110, 255,
    255, 255, 255, 255,
    255, 255, 255, 255,
  ]));
  const small = makeKtx2(2, 1, Buffer.alloc(8, 255));
  const customUuid = "0123abcd-4567-89ef-0123-456789abcdef";

  // Patched boundary + uniform reset on diff-pixel.
  assert.equal(pixelEx.uniform_set_neighborhood_radius(0), 0);
  const strictRes = runRelated(pixelEx, [["image/ktx2", a], [CANONICAL_KTX2_TYPE, b]], { uuid: customUuid });
  assert.equal(strictRes.ok, true);
  assert.equal(JSON.parse(strictRes.bytes.toString()).mismatched_pixels, 1);

  // Next render without setting uniform must reset neighborhood_radius back to 1.
  const defaultRes = runRelated(pixelEx, [["image/ktx2", a], ["image/ktx2", b]], { uuid: customUuid });
  assert.equal(defaultRes.ok, true);
  const defaultJson = JSON.parse(defaultRes.bytes.toString());
  assert.equal(defaultJson.mismatched_pixels, 0);
  assert.equal(defaultJson.aa_tolerated_pixels, 1);

  // Rejections (dimension mismatch mode 1, wrong media type mode 0, CTE header mode 0) and recovery.
  for (const ex of [pixelEx, ssimEx, imageEx]) {
    const dimErr = runRelated(ex, [["image/ktx2", a], ["image/ktx2", small]]);
    assert.equal(dimErr.ok, false);
    assert.equal(dimErr.mode, 1);

    const typeErr = runRelated(ex, [["image/png", a], ["image/ktx2", b]]);
    assert.equal(typeErr.ok, false);
    assert.equal(typeErr.mode, 0);

    const cteErr = runRelated(ex, [["image/ktx2\r\nContent-Transfer-Encoding: base64", a], ["image/ktx2", b]]);
    assert.equal(cteErr.ok, false);
    assert.equal(cteErr.mode, 0);

    // Instance stays usable after rejections.
    const ok = runRelated(ex, [["image/ktx2", a], ["image/ktx2", b]], { uuid: customUuid });
    assert.equal(ok.ok, true);
  }
});

test("oversized input traps and fresh instance renders cleanly", async () => {
  for (const path of [DIFF_PIXEL, DIFF_SSIM, DIFF_IMAGE, SCORE_COMBINE]) {
    const ex1 = await load(path);
    const cap = path === SCORE_COMBINE ? ex1.input_utf8_cap() : ex1.input_bytes_cap();
    assert.throws(() => ex1.render(cap + 1));

    const ex2 = await load(path);
    if (path === SCORE_COMBINE) {
      const ok = runUtf8(ex2, '{"metric":"test","score":0.95}');
      assert.equal(ok.ok, true);
      assert.equal(JSON.parse(ok.text).score, 0.95);
    } else {
      const px = makeKtx2(2, 2, Buffer.alloc(16, 128));
      const ok = runRelated(ex2, [["image/ktx2", px], ["image/ktx2", px]]);
      assert.equal(ok.ok, true);
    }
  }
});

test("diff-score-combine supports single report, multi-report, CLI weights, gating, reset, and nesting", async () => {
  const ex = await load(SCORE_COMBINE);

  // Single report pass-through + min_score gate rejection & uniform reset.
  assert.equal(ex.uniform_set_min_score(0.95), Math.fround(0.95));
  const failRes = runUtf8(ex, '{"metric":"pixel_aa","score":0.9}');
  assert.equal(failRes.ok, false);
  assert.equal(failRes.mode, 1);

  // Uniforms must reset after rejection: next call with default min_score=0 passes.
  const passRes = runUtf8(ex, '{"metric":"pixel_aa","score":0.9}');
  assert.equal(passRes.ok, true);
  assert.equal(JSON.parse(passRes.text).score, 0.9);

  // Combine two reports with weights and compose two combined reports hierarchically.
  ex.uniform_set_w0(0.4);
  ex.uniform_set_w1(0.6);
  const page1 = runUtf8(ex, '[{"metric":"pixel_aa","score":1},{"metric":"ssim","score":0.9}]');
  assert.equal(page1.ok, true);
  assert.equal(JSON.parse(page1.text).score, 0.94);

  ex.uniform_set_mode(2); // geometric mean
  const page2 = runUtf8(ex, '[{"metric":"pixel_aa","score":0.81},{"metric":"ssim","score":1}]');
  assert.equal(page2.ok, true);
  assert.equal(JSON.parse(page2.text).score, 0.9);

  ex.uniform_set_mode(1); // minimum across pages
  const doc = runUtf8(ex, `[${page1.text},${page2.text}]`);
  assert.equal(doc.ok, true);
  const docJson = JSON.parse(doc.text);
  assert.equal(docJson.mode, "minimum");
  assert.equal(docJson.score, 0.9);
  assert.equal(docJson.count, 2);
});

test("real SVG rasterizer comparison (ThorVG vs Zig SIMD on Ghostscript Tiger) through qip and qipx pipelines", () => {
  const dir = mkdtempSync(join(tmpdir(), "qip-ktx2-diff-"));
  try {
    const thorvgPath = join(dir, "tiger-thorvg.ktx2");
    const zigPath = join(dir, "tiger-zig.ktx2");
    const brokenPath = join(dir, "tiger-broken.ktx2");
    const diffPngPath = join(dir, "tiger-diff.png");

    const qip = (...args) => execFileSync(QIP, ["run", ...args], { stdio: ["ignore", "pipe", "pipe"] });

    // Render Ghostscript Tiger at 128x128 with two independent SVG rasterizers.
    qip("-i", TIGER_SVG, "-o", thorvgPath, "--", THORVG, "-u", "width=128", "-u", "height=128");
    qip("-i", TIGER_SVG, "-o", zigPath, "--", ZIG_SIMD_SVG, "-u", "width=128", "-u", "height=128");

    const expectedPart = `expected=@${thorvgPath};type=image/ktx2`;

    // 1. Run pixel+AA diff via Go qip and Node qipx and assert byte-identical JSON.
    const pixelGo = qip("-i", zigPath, "-F", expectedPart, "--", DIFF_PIXEL);
    const pixelNode = execFileSync(
      process.execPath,
      ["npm/qipx/cli.mjs", "run", "-i", zigPath, "-F", expectedPart, "--", DIFF_PIXEL],
      { stdio: ["ignore", "pipe", "pipe"] },
    );
    assert.deepEqual(pixelGo, pixelNode);

    const pixelReport = JSON.parse(pixelGo.toString("utf8"));
    assert.equal(pixelReport.metric, "pixel_aa");
    assert.equal(pixelReport.width, 128);
    assert.equal(pixelReport.height, 128);
    // Independent AA rasterizers differ on many pixels directly, yet the 3x3
    // neighborhood envelope absorbs the vast majority of edge coverage differences.
    assert.ok(pixelReport.different_pixels > 0, "expected AA differences between ThorVG and Zig");
    assert.ok(pixelReport.aa_tolerated_pixels > 0, "expected AA-tolerated pixels");
    assert.ok(pixelReport.mismatched_pixels < pixelReport.different_pixels);
    assert.ok(pixelReport.score > 0.9, `expected high AA-tolerant score on Tiger, got ${pixelReport.score}`);

    // 2. Run SSIM diff on the same pair.
    const ssimGo = qip("-i", zigPath, "-F", expectedPart, "--", DIFF_SSIM);
    const ssimReport = JSON.parse(ssimGo.toString("utf8"));
    assert.equal(ssimReport.metric, "ssim");
    assert.ok(ssimReport.score > 0.85, `expected high SSIM on Tiger, got ${ssimReport.score}`);

    // 3. Direct pipeline: diff-pixel -> diff-score-combine gate (pass).
    const gated = qip(
      "-i", zigPath, "-F", expectedPart, "--",
      DIFF_PIXEL,
      SCORE_COMBINE, "-u", "min_score=0.9",
    );
    assert.equal(JSON.parse(gated.toString("utf8")).score, pixelReport.score);

    // 4. Combine both reports into a single weighted final score via diff-score-combine.
    const combinedRaw = execFileSync(
      QIP,
      ["run", SCORE_COMBINE, "-u", "w0=0.4", "-u", "w1=0.6", "-u", "min_score=0.85"],
      { input: `[${pixelGo.toString("utf8")},${ssimGo.toString("utf8")}]`, stdio: ["pipe", "pipe", "pipe"] },
    );
    const combined = JSON.parse(combinedRaw.toString("utf8"));
    assert.equal(combined.metric, "combined");
    assert.equal(combined.count, 2);
    assert.ok(combined.score >= 0.85);

    // 5. Generate a visual diff PNG by piping diff-image -> ktx2-to-png.
    qip("-i", zigPath, "-F", expectedPart, "-o", diffPngPath, "--", DIFF_IMAGE, KTX2_TO_PNG);
    const png = readFileSync(diffPngPath);
    assert.deepEqual(png.subarray(0, 8), Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]));

    // 6. Corrupt a 32x32 block and confirm diff-pixel, diff-ssim, and gate catch it.
    const broken = Buffer.from(readFileSync(thorvgPath));
    for (let y = 32; y < 64; y += 1) {
      for (let x = 32; x < 64; x += 1) {
        const off = 224 + (y * 128 + x) * 4;
        broken[off] = 0;
        broken[off + 1] = 255;
        broken[off + 2] = 0;
        broken[off + 3] = 255;
      }
    }
    writeFileSync(brokenPath, broken);

    const brokenSsim = JSON.parse(
      qip("-i", brokenPath, "-F", expectedPart, "--", DIFF_SSIM).toString("utf8"),
    );
    assert.ok(brokenSsim.worst_block_x >= 32 && brokenSsim.worst_block_x < 64);
    assert.ok(brokenSsim.worst_block_y >= 32 && brokenSsim.worst_block_y < 64);
    assert.ok(brokenSsim.min_block_ssim < 0.5);

    // Gate rejects the corrupted image with a non-zero exit status.
    const rejected = spawnSync(
      QIP,
      ["run", "-i", brokenPath, "-F", expectedPart, "--", DIFF_PIXEL, SCORE_COMBINE, "-u", "min_score=0.98"],
      { stdio: ["ignore", "pipe", "pipe"] },
    );
    assert.notEqual(rejected.status, 0);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

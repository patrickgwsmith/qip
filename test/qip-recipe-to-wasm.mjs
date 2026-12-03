import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

import { ContentComponentHost } from "./lib/content-component-host.mjs";

const bakerPath = "application/wasm/qip-recipe-to-wasm.wasm";
const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const encoder = new TextEncoder();
const decoder = new TextDecoder();

function multipart(parts, selectedBoundary = boundary) {
  const chunks = [];
  for (const [name, body] of parts) {
    chunks.push(
      Buffer.from(
        `--${selectedBoundary}\r\n` +
        `Content-Disposition: form-data; name="${name}"; filename="${name}"\r\n` +
        "Content-Type: application/octet-stream\r\n\r\n",
      ),
      Buffer.from(body),
      Buffer.from("\r\n"),
    );
  }
  chunks.push(Buffer.from(`--${selectedBoundary}--\r\n`));
  return Buffer.concat(chunks);
}

function uleb(value) {
  const out = [];
  let v = value >>> 0;
  do {
    let b = v & 0x7f;
    v >>>= 7;
    if (v !== 0) b |= 0x80;
    out.push(b);
  } while (v !== 0);
  return out;
}

function sleb(value) {
  const out = [];
  let v = value | 0;
  while (true) {
    let b = v & 0x7f;
    v >>= 7;
    const done = (v === 0 && (b & 0x40) === 0) || (v === -1 && (b & 0x40) !== 0);
    if (!done) b |= 0x80;
    out.push(b);
    if (done) return out;
  }
}

function section(id, body) {
  return [id, ...uleb(body.length), ...body];
}

function vec(items) {
  return [...uleb(items.length), ...items.flat()];
}

function wasmStr(s) {
  const bytes = [...encoder.encode(s)];
  return [...uleb(bytes.length), ...bytes];
}

function buildWasm({
  types = [],
  imports = [],
  funcs = [],
  memory = { min: 1, max: 1 },
  globals = [],
  exports = [],
  start = null,
  bodies = [],
  data = [],
  dataCount = false,
}) {
  const out = [0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00];
  if (types.length) out.push(...section(1, vec(types)));
  if (imports.length) out.push(...section(2, vec(imports)));
  if (funcs.length) out.push(...section(3, vec(funcs.map((t) => uleb(t)))));
  if (memory) {
    const flags = memory.max != null ? 0x01 : 0x00;
    const limits = memory.max != null
      ? [flags, ...uleb(memory.min), ...uleb(memory.max)]
      : [flags, ...uleb(memory.min)];
    out.push(...section(5, vec([limits])));
  }
  if (globals.length) out.push(...section(6, vec(globals)));
  if (exports.length) out.push(...section(7, vec(exports)));
  if (start != null) out.push(...section(8, uleb(start)));
  if (dataCount) out.push(...section(12, uleb(data.length)));
  if (bodies.length) {
    out.push(...section(10, vec(bodies.map((b) => [...uleb(b.length), ...b]))));
  }
  if (data.length) out.push(...section(11, vec(data)));
  return new Uint8Array(out);
}

// Helper: minimal valid strict transform component with customizable memory,
// capacities, content types, and render ops.
function makeSimpleComponent({
  memMin = 1,
  memMax = 1,
  inPtr = 1024,
  inCap = 256,
  outCap = 256,
  inUtf8 = false,
  outUtf8 = false,
  inCt = null,
  outCt = null,
  extraTypes = [],
  extraGlobals = [],
  extraFuncTypes = [],
  extraBodies = [],
  extraData = [],
  renderLocals = [0x00],
  renderOps = [
    // default: echo input verbatim: return (inPtr << 32) | input_size
    0x42, ...sleb(inPtr), 0x42, 32, 0x86, // i64.shl
    0x20, 0x00, 0xad, // i64.extend_i32_u
    0x84, // i64.or
    0x0b,
  ],
} = {}) {
  const types = [
    [0x60, 0x00, 0x01, 0x7f], // 0: () -> i32
    [0x60, 0x01, 0x7f, 0x01, 0x7e], // 1: (i32) -> i64
    ...extraTypes,
  ];
  const funcs = [0, 0, 0, 1];
  const bodies = [
    [0x00, 0x41, ...sleb(inPtr), 0x0b],
    [0x00, 0x41, ...sleb(inCap), 0x0b],
    [0x00, 0x41, ...sleb(outCap), 0x0b],
    [...renderLocals, ...renderOps],
  ];
  const exports = [
    [...wasmStr("memory"), 0x02, 0x00],
    [...wasmStr("input_ptr"), 0x00, 0x00],
    [...wasmStr(inUtf8 ? "input_utf8_cap" : "input_bytes_cap"), 0x00, 0x01],
    [...wasmStr(outUtf8 ? "output_utf8_cap" : "output_bytes_cap"), 0x00, 0x02],
    [...wasmStr("render"), 0x00, 0x03],
  ];
  const data = [...extraData];
  let ctOff = 64;
  if (inCt) {
    const bytes = [...encoder.encode(inCt)];
    const ptrIdx = funcs.length;
    funcs.push(0, 0);
    bodies.push([0x00, 0x41, ...sleb(ctOff), 0x0b]);
    bodies.push([0x00, 0x41, ...sleb(bytes.length), 0x0b]);
    exports.push([...wasmStr("input_content_type_ptr"), 0x00, ...uleb(ptrIdx)]);
    exports.push([...wasmStr("input_content_type_size"), 0x00, ...uleb(ptrIdx + 1)]);
    data.push([0x00, 0x41, ...sleb(ctOff), 0x0b, ...uleb(bytes.length), ...bytes]);
    ctOff += bytes.length + 16;
  }
  if (outCt) {
    const bytes = [...encoder.encode(outCt)];
    const ptrIdx = funcs.length;
    funcs.push(0, 0);
    bodies.push([0x00, 0x41, ...sleb(ctOff), 0x0b]);
    bodies.push([0x00, 0x41, ...sleb(bytes.length), 0x0b]);
    exports.push([...wasmStr("output_content_type_ptr"), 0x00, ...uleb(ptrIdx)]);
    exports.push([...wasmStr("output_content_type_size"), 0x00, ...uleb(ptrIdx + 1)]);
    data.push([0x00, 0x41, ...sleb(ctOff), 0x0b, ...uleb(bytes.length), ...bytes]);
  }
  for (let i = 0; i < extraFuncTypes.length; i += 1) {
    funcs.push(extraFuncTypes[i]);
    bodies.push(extraBodies[i]);
  }
  return buildWasm({
    types,
    funcs,
    memory: { min: memMin, max: memMax },
    globals: extraGlobals,
    exports,
    bodies,
    data,
  });
}

let coreValidatorHost;
let strictProfileHost;
let bakerHost;

async function ensureHosts() {
  if (!bakerHost) {
    const [bakerBytes, coreBytes, strictBytes] = await Promise.all([
      readFile(bakerPath),
      readFile("application/wasm/wasm-validate-core-2.0.wasm"),
      readFile("application/wasm/wasm-strict-profile.wasm"),
    ]);
    bakerHost = new ContentComponentHost(bakerBytes, { label: bakerPath });
    coreValidatorHost = new ContentComponentHost(coreBytes, { label: "wasm-validate-core-2.0.wasm" });
    strictProfileHost = new ContentComponentHost(strictBytes, { label: "wasm-strict-profile.wasm" });
  }
}

function assertValidCore20(wasmBytes, label) {
  const res = coreValidatorHost.run(wasmBytes);
  assert.equal(res.status, "accepted", `${label} must pass wasm-validate-core-2.0.wasm`);
}

function assertStrictProfile(wasmBytes, label) {
  const res = strictProfileHost.run(wasmBytes);
  assert.equal(res.status, "accepted", `${label} must pass wasm-strict-profile.wasm`);
}

function readExportedContentType(instance, prefix) {
  const ptrFn = instance.exports[`${prefix}_content_type_ptr`];
  const sizeFn = instance.exports[`${prefix}_content_type_size`];
  if (!ptrFn && !sizeFn) return null;
  assert.ok(ptrFn && sizeFn, `${prefix} content type exports must come in pairs`);
  const ptr = ptrFn() >>> 0;
  const size = sizeFn() >>> 0;
  return decoder.decode(new Uint8Array(instance.exports.memory.buffer, ptr, size));
}

function runNativeChain(steps, input) {
  let cur = input;
  for (const step of steps) {
    const host = new ContentComponentHost(step.wasm, { label: step.label ?? "step" });
    const res = host.run(cur, { uniforms: step.uniforms ?? {} });
    assert.equal(res.status, "accepted", `native step ${step.label} failed`);
    cur = res.output;
  }
  return cur;
}

test("qip-recipe-to-wasm.wasm itself passes Core 2.0, strict profile, and custom boundary checks", async () => {
  await ensureHosts();
  const [bakerBytes, rgb] = await Promise.all([
    readFile(bakerPath),
    readFile("text/rgb-to-hex.wasm"),
  ]);
  assertValidCore20(bakerBytes, bakerPath);
  assertStrictProfile(bakerBytes, bakerPath);

  // Patch the boundary UUID on a dedicated instance and bake with that custom boundary.
  const customBakerHost = new ContentComponentHost(bakerBytes, { label: `${bakerPath} (custom boundary)` });
  const instance = customBakerHost.instantiate();
  assert.equal(readExportedContentType(instance, "output"), "application/wasm");
  assert.equal(
    readExportedContentType(instance, "input"),
    "multipart/form-data;boundary=uuid-00000000-0000-0000-0000-000000000000",
  );

  const customUuid = "fedcba98-7654-3210-fedc-ba9876543210";
  const inCtPtr = instance.exports.input_content_type_ptr() >>> 0;
  const prefixLen = "multipart/form-data;boundary=uuid-".length;
  new Uint8Array(instance.exports.memory.buffer, inCtPtr + prefixLen, customUuid.length)
    .set(encoder.encode(customUuid));

  const baked = customBakerHost.run(multipart([["component", rgb]], `uuid-${customUuid}`));
  assert.equal(baked.status, "accepted");
  assertValidCore20(baked.output, "single rgb baked");
  assertStrictProfile(baked.output, "single rgb baked");

  const bakedHost = new ContentComponentHost(baked.output, { label: "baked-rgb" });
  const run = bakedHost.run(encoder.encode("rgb(101, 79, 240)"));
  assert.equal(run.status, "accepted");
  assert.equal(decoder.decode(run.output), "#654ff0");
});

test("bakes multi-step pipelines with uniforms, SIMD, compression, and unused tables with exact parity", async () => {
  await ensureHosts();
  const [svgRecolor, sha256, gzipComp, gzipDecomp, trim, rgb, b64Enc, b64DecSimd, textToBmp, bmpDoubleSimd, logoSvg] =
    await Promise.all([
      readFile("image/svg+xml/svg-recolor-current-color.wasm"),
      readFile("bytes/bytes-to-sha256.wasm"),
      readFile("bytes/gzip-compress.wasm"),
      readFile("bytes/gzip-decompress.wasm"),
      readFile("text/trim.wasm"),
      readFile("text/rgb-to-hex.wasm"),
      readFile("bytes/base64-encode.wasm"),
      readFile("text/base64-decode-odin-simd.wasm"),
      readFile("text/text-to-bmp.wasm"),
      readFile("image/bmp/bmp-double-simd.wasm"),
      readFile("qip-logo.svg"),
    ]);

  // 1) 2-step: svg-recolor (with uniform) -> sha256
  {
    const baked = bakerHost.run(multipart([
      ["components[0]", svgRecolor],
      ["uniforms[0][color_rgba]", "0x654ff0ff"],
      ["components[1]", sha256],
    ]));
    assert.equal(baked.status, "accepted");
    assertValidCore20(baked.output, "svg-recolor -> sha256");
    assertStrictProfile(baked.output, "svg-recolor -> sha256");

    const host = new ContentComponentHost(baked.output, { label: "baked-svg-sha256" });
    const inst = host.instantiate();
    assert.equal(readExportedContentType(inst, "input"), "image/svg+xml");
    assert.equal(readExportedContentType(inst, "output"), "image/svg+xml");
    assert.ok(inst.exports.output_bytes_cap, "bytes-to-sha256 outputs raw 32-byte digest");

    const expected = runNativeChain([
      { wasm: svgRecolor, uniforms: { color_rgba: 0x654ff0ff } },
      { wasm: sha256 },
    ], logoSvg);
    const actual = host.run(logoSvg);
    assert.equal(actual.status, "accepted");
    assert.deepEqual(actual.output, expected);
  }

  // 1b) bytes -> UTF-8 with no declared output type clears output_content_type (docs/recipes.md rule 5)
  {
    const baked = bakerHost.run(multipart([
      ["components[0]", svgRecolor],
      ["components[1]", b64Enc],
    ]));
    assert.equal(baked.status, "accepted");
    assertValidCore20(baked.output, "svg-recolor -> base64-encode");
    assertStrictProfile(baked.output, "svg-recolor -> base64-encode");
    const host = new ContentComponentHost(baked.output, { label: "baked-svg-b64" });
    const inst = host.instantiate();
    assert.equal(readExportedContentType(inst, "input"), "image/svg+xml");
    assert.equal(readExportedContentType(inst, "output"), null);
    assert.ok(inst.exports.output_utf8_cap);
  }

  // 2) 4-step: svg-recolor -> gzip-compress -> gzip-decompress -> sha256 (and also check gzip output CT)
  {
    const bakedGz = bakerHost.run(multipart([
      ["components[0]", svgRecolor],
      ["uniforms[0][color_rgba]", "0xff3366ff"],
      ["components[1]", gzipComp],
    ]));
    assert.equal(bakedGz.status, "accepted");
    assertValidCore20(bakedGz.output, "svg-recolor -> gzip");
    assertStrictProfile(bakedGz.output, "svg-recolor -> gzip");
    const gzHost = new ContentComponentHost(bakedGz.output, { label: "baked-svg-gz" });
    const gzInst = gzHost.instantiate();
    assert.equal(readExportedContentType(gzInst, "input"), "image/svg+xml");
    assert.equal(readExportedContentType(gzInst, "output"), "application/gzip");

    const baked4 = bakerHost.run(multipart([
      ["components[0]", svgRecolor],
      ["uniforms[0][color_rgba]", "0xff3366ff"],
      ["components[1]", gzipComp],
      ["components[2]", gzipDecomp],
      ["components[3]", sha256],
    ]));
    assert.equal(baked4.status, "accepted");
    assertValidCore20(baked4.output, "4-step svg -> gz -> ungz -> sha256");
    assertStrictProfile(baked4.output, "4-step svg -> gz -> ungz -> sha256");

    const expected = runNativeChain([
      { wasm: svgRecolor, uniforms: { color_rgba: 0xff3366ff } },
      { wasm: gzipComp },
      { wasm: gzipDecomp },
      { wasm: sha256 },
    ], logoSvg);
    const actual = new ContentComponentHost(baked4.output, { label: "baked-4" }).run(logoSvg);
    assert.equal(actual.status, "accepted");
    assert.deepEqual(actual.output, expected);
  }

  // 3) 5-step mixed UTF-8 / bytes / SIMD: trim -> rgb-to-hex -> base64-encode -> base64-decode-odin-simd -> sha256
  {
    const baked5 = bakerHost.run(multipart([
      ["components[0]", trim],
      ["components[1]", rgb],
      ["components[2]", b64Enc],
      ["components[3]", b64DecSimd],
      ["components[4]", sha256],
    ]));
    assert.equal(baked5.status, "accepted");
    assertValidCore20(baked5.output, "5-step mixed SIMD");
    assertStrictProfile(baked5.output, "5-step mixed SIMD");

    const input = encoder.encode("   rgb(101, 79, 240) \n ");
    const expected = runNativeChain([
      { wasm: trim },
      { wasm: rgb },
      { wasm: b64Enc },
      { wasm: b64DecSimd },
      { wasm: sha256 },
    ], input);
    const actual = new ContentComponentHost(baked5.output, { label: "baked-5" }).run(input);
    assert.equal(actual.status, "accepted");
    assert.deepEqual(actual.output, expected);
  }

  // 4) 5-step with unused Table section (text-to-bmp) + SIMD BMP doubling x2 + uniform
  {
    const bakedBmp = bakerHost.run(multipart([
      ["components[0]", trim],
      ["components[1]", textToBmp],
      ["uniforms[1][cols]", "24"],
      ["components[2]", bmpDoubleSimd],
      ["components[3]", bmpDoubleSimd],
      ["components[4]", sha256],
    ]));
    assert.equal(bakedBmp.status, "accepted");
    assertValidCore20(bakedBmp.output, "trim -> text-to-bmp -> bmp-double x2 -> sha256");
    assertStrictProfile(bakedBmp.output, "trim -> text-to-bmp -> bmp-double x2 -> sha256");

    const input = encoder.encode("  Hello baked QIP recipe!  ");
    const expected = runNativeChain([
      { wasm: trim },
      { wasm: textToBmp, uniforms: { cols: 24 } },
      { wasm: bmpDoubleSimd },
      { wasm: bmpDoubleSimd },
      { wasm: sha256 },
    ], input);
    const actual = new ContentComponentHost(bakedBmp.output, { label: "baked-bmp" }).run(input);
    assert.equal(actual.status, "accepted");
    assert.deepEqual(actual.output, expected);
  }
});

test("bakes i32, i64, f32, f64 uniforms, suffixed setters, and per-step independent uniform values", async () => {
  await ensureHosts();
  const [uniformsFixture, suffixFixture, svgRecolor, sha256, trim] = await Promise.all([
    readFile("test/fixtures/qip-content-interpreter-uniforms.wasm"),
    readFile("test/fixtures/uniform-setter-suffix.wasm"),
    readFile("image/svg+xml/svg-recolor-current-color.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
    readFile("text/trim.wasm"),
  ]);

  // All 4 uniform scalar types in indexed mode (including __suffix on unsigned)
  {
    const baked = bakerHost.run(multipart([
      ["components[0]", uniformsFixture],
      ["uniforms[0][unsigned]", "0x12345678"],
      ["uniforms[0][signed]", "-42"],
      ["uniforms[0][ratio]", "1.5"],
      ["uniforms[0][scale]", "-2.25"],
    ]));
    assert.equal(baked.status, "accepted");
    assertValidCore20(baked.output, "4-type uniforms");
    assertStrictProfile(baked.output, "4-type uniforms");

    const host = new ContentComponentHost(baked.output, { label: "baked-uniforms" });
    const run = host.run(new Uint8Array([0xaa]));
    assert.equal(run.status, "accepted");
    const expected = runNativeChain([{
      wasm: uniformsFixture,
      uniforms: { unsigned: 0x12345678, signed: -42n, ratio: 1.5, scale: -2.25 },
    }], new Uint8Array([0xaa]));
    assert.deepEqual(run.output, expected);
  }

  // Suffixed uniform setter on an inputless generator -> sha256
  {
    const baked = bakerHost.run(multipart([
      ["components[0]", suffixFixture],
      ["uniforms[0][quality]", "80"],
      ["components[1]", sha256],
    ]));
    assert.equal(baked.status, "accepted");
    assertValidCore20(baked.output, "generator suffix uniform -> sha256");

    const host = new ContentComponentHost(baked.output, { label: "baked-gen-suffix" });
    const inst = host.instantiate();
    assert.equal(inst.exports.input_ptr, undefined, "baked generator must omit input_ptr");
    assert.equal(inst.exports.input_bytes_cap, undefined);
    assert.equal(inst.exports.input_utf8_cap, undefined);

    // Run baked generator directly via render(0)
    const bakedRes = BigInt.asUintN(64, inst.exports.render(0));
    assert.equal(bakedRes >> 63n, 0n);
    const bPtr = Number((bakedRes >> 32n) & 0x7fffffffn);
    const bLen = Number(bakedRes & 0xffffffffn);
    const actual = new Uint8Array(inst.exports.memory.buffer.slice(bPtr, bPtr + bLen));

    // Compare against running native suffixFixture (quality=80) -> sha256
    const genInst = new WebAssembly.Instance(new WebAssembly.Module(suffixFixture)).exports;
    genInst.uniform_set_quality__0x64(80);
    const genRes = BigInt.asUintN(64, genInst.render(0));
    const gPtr = Number((genRes >> 32n) & 0x7fffffffn);
    const gLen = Number(genRes & 0xffffffffn);
    const genBytes = new Uint8Array(genInst.memory.buffer.slice(gPtr, gPtr + gLen));
    const expected = runNativeChain([{ wasm: sha256 }], genBytes);
    assert.deepEqual(actual, expected);
  }

  // Sparse uniforms across 3 steps (step 0 and step 2 share key `color_rgba` with different values; step 1 has none)
  {
    const baked = bakerHost.run(multipart([
      ["uniforms[2][color_rgba]", "0x112233ff"],
      ["components[0]", svgRecolor],
      ["components[1]", trim],
      ["components[2]", svgRecolor],
      ["uniforms[0][color_rgba]", "0xaabbccff"],
    ]));
    assert.equal(baked.status, "accepted");
    assertValidCore20(baked.output, "sparse 3-step uniforms");
    assertStrictProfile(baked.output, "sparse 3-step uniforms");

    const svg = encoder.encode('<svg xmlns="http://www.w3.org/2000/svg"><path fill="currentColor" d="M0 0"/></svg>');
    const expected = runNativeChain([
      { wasm: svgRecolor, uniforms: { color_rgba: 0xaabbccff } },
      { wasm: trim },
      { wasm: svgRecolor, uniforms: { color_rgba: 0x112233ff } },
    ], svg);
    const actual = new ContentComponentHost(baked.output, { label: "baked-sparse" }).run(svg);
    assert.equal(actual.status, "accepted");
    assert.deepEqual(actual.output, expected);
  }
});

test("reuses one baked instance cleanly across multiple renders, mutating globals and data segments, and rejections", async () => {
  await ensureHosts();

  // Custom step that:
  // - Reads an active data byte at addr 16 (initial = 7), mutates it to 99!
  // - Reads a mutable global (initial = 10), increments it to 20!
  // - Checks that scratch memory at addr 2048 is 0 (fails if dirty!), then writes 0x55 there!
  // - Outputs 3 bytes at addr 4096: [input[0] + data[16] + global0, input_size, scratch_was_zero]
  const statefulStep = makeSimpleComponent({
    memMin: 1,
    memMax: 1,
    inPtr: 1024,
    inCap: 256,
    outCap: 16,
    extraGlobals: [
      [0x7f, 0x01, 0x41, ...sleb(10), 0x0b], // global 0: (mut i32) = 10
    ],
    extraData: [
      [0x00, 0x41, ...sleb(16), 0x0b, 0x01, 7], // addr 16 = 7
    ],
    renderLocals: [0x01, 0x02, 0x7f], // 2 x i32 locals (local 1, local 2)
    renderOps: [
      // if input_size == 0 => reject
      0x20, 0x00, 0x45, // local.get 0; i32.eqz
      0x04, 0x40,
      0x42, ...sleb(0), 0x42, 63, 0x86, // Wait: use min i64 -> 0x42 0x80..0x7f
      0x1a, // drop dummy
      0x42, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x7f, // min i64
      0x0f, // return
      0x0b,

      // local 1 = mem[1024] + mem[16] + global0
      0x41, ...sleb(1024), 0x2d, 0x00, 0x00, // i32.load8_u
      0x41, ...sleb(16), 0x2d, 0x00, 0x00,
      0x6a,
      0x23, 0x00, // global.get 0
      0x6a,
      0x21, 0x01,

      // local 2 = (mem[2048] == 0) ? 1 : 0
      0x41, ...sleb(2048), 0x2d, 0x00, 0x00,
      0x45, // i32.eqz
      0x21, 0x02,

      // Mutate active data, global 0, and scratch memory!
      0x41, ...sleb(16), 0x41, ...sleb(99), 0x3a, 0x00, 0x00,
      0x41, ...sleb(20), 0x24, 0x00,
      0x41, ...sleb(2048), 0x41, ...sleb(0x55), 0x3a, 0x00, 0x00,

      // Write output [local 1, input_size, local 2] at 4096
      0x41, ...sleb(4096), 0x20, 0x01, 0x3a, 0x00, 0x00,
      0x41, ...sleb(4097), 0x20, 0x00, 0x3a, 0x00, 0x00,
      0x41, ...sleb(4098), 0x20, 0x02, 0x3a, 0x00, 0x00,

      // Return (4096 << 32) | 3
      0x42, ...sleb(4096), 0x42, 32, 0x86,
      0x42, 3, 0x84,
      0x0b,
    ],
  });

  // Chain statefulStep -> statefulStep! Both share memory 0 and mutate addr 16, addr 2048, and their own global 0!
  const baked = bakerHost.run(multipart([
    ["components[0]", statefulStep],
    ["components[1]", statefulStep],
  ]));
  assert.equal(baked.status, "accepted");
  assertValidCore20(baked.output, "stateful x2");
  assertStrictProfile(baked.output, "stateful x2");

  const host = new ContentComponentHost(baked.output, { label: "baked-stateful" });
  const inst = host.instantiate();
  const runOnInstance = (bytes) => {
    const inPtr = inst.exports.input_ptr() >>> 0;
    new Uint8Array(inst.exports.memory.buffer, inPtr, bytes.length).set(bytes);
    const res = BigInt.asUintN(64, inst.exports.render(bytes.length));
    if ((res >> 63n) !== 0n) return { status: "rejected" };
    const ptr = Number((res >> 32n) & 0x7fffffffn);
    const len = Number(res & 0xffffffffn);
    return { status: "accepted", output: new Uint8Array(inst.exports.memory.buffer.slice(ptr, ptr + len)) };
  };

  // Call 1 (input [1, 2, 3, 4]):
  //   step 0 => [1 + 7 + 10 = 18, len=4, clean=1] (3 bytes)
  //   step 1 => [18 + 7 + 10 = 35, len=3, clean=1] (3 bytes)
  const r1 = runOnInstance(new Uint8Array([1, 2, 3, 4]));
  assert.equal(r1.status, "accepted");
  assert.deepEqual([...r1.output], [35, 3, 1]);

  // Call 2 (rejected 0-byte input on SAME instance)
  const r2 = runOnInstance(new Uint8Array(0));
  assert.equal(r2.status, "rejected");

  // Call 3 (shorter valid input [5] on SAME instance — must still have clean globals, data, and zeroed scratch!)
  const r3 = runOnInstance(new Uint8Array([5]));
  assert.equal(r3.status, "accepted");
  assert.deepEqual([...r3.output], [5 + 17 + 17, 3, 1]);
});

test("rewrites memory.size to each step's original page count and remaps multi-value blocktypes", async () => {
  await ensureHosts();

  // Step 0: 1-page memory, writes [memory.size] (1 byte)
  const step0 = makeSimpleComponent({
    memMin: 1,
    memMax: 1,
    inPtr: 1024,
    inCap: 64,
    outCap: 64,
    renderOps: [
      0x41, ...sleb(2048), // dst
      0x3f, 0x00, // memory.size 0 -> must be rewritten to i32.const 1!
      0x3a, 0x00, 0x00, // i32.store8
      0x42, ...sleb(2048), 0x42, 32, 0x86,
      0x42, 1, 0x84,
      0x0b,
    ],
  });

  // Step 1: 4-page memory, uses a multi-value block type (type index 2: () -> (i32, i32))
  // to push (input[0], memory.size), then writes both bytes [step0_pages, step1_pages]!
  const step1 = makeSimpleComponent({
    memMin: 4,
    memMax: 4,
    inPtr: 131072, // page 2 (above step 0's 1-page memory!)
    inCap: 64,
    outCap: 64,
    extraTypes: [
      [0x60, 0x00, 0x02, 0x7f, 0x7f], // type 2: () -> (i32, i32)
    ],
    renderLocals: [0x01, 0x01, 0x7f], // 1 x i32 local
    renderOps: [
      0x02, 0x02, // block (type 2: () -> (i32, i32)) -> must be remapped by step1.type_offset!
        0x41, ...sleb(131072), 0x2d, 0x00, 0x00, // input[0]
        0x3f, 0x00, // memory.size 0 -> must be rewritten to i32.const 4!
      0x0b,
      0x21, 0x01, // local.set 1 (step1_pages)
      // top of stack is step0_pages
      0x41, ...sleb(196608), 0x20, 0x01, 0x3a, 0x00, 0x00, // wait: store step0_pages then step1_pages:
      // Actually save top to mem[196608], store local 1 to mem[196609]:
      // Wait: i32.store8 pops (addr, val), so put addr before val — let's use local 1 cleanly!
      0x1a, // drop (not needed — see corrected ops below)
      0x0b,
    ],
  });
  // Rebuild step1 cleanly without extra drop:
  const step1Clean = makeSimpleComponent({
    memMin: 4,
    memMax: 4,
    inPtr: 131072,
    inCap: 64,
    outCap: 64,
    extraTypes: [
      [0x60, 0x00, 0x02, 0x7f, 0x7f], // type 2: () -> (i32, i32)
    ],
    renderLocals: [0x01, 0x02, 0x7f], // local 1, local 2
    renderOps: [
      0x02, 0x02, // block (type 2)
        0x41, ...sleb(131072), 0x2d, 0x00, 0x00, // input[0]
        0x3f, 0x00, // memory.size 0
      0x0b,
      0x21, 0x02, // local 2 = step1_pages (4)
      0x21, 0x01, // local 1 = step0_pages (1)
      0x41, ...sleb(196608), 0x20, 0x01, 0x3a, 0x00, 0x00,
      0x41, ...sleb(196609), 0x20, 0x02, 0x3a, 0x00, 0x00,
      0x42, ...sleb(196608), 0x42, 32, 0x86,
      0x42, 2, 0x84,
      0x0b,
    ],
  });
  void step1;

  const baked = bakerHost.run(multipart([
    ["components[0]", step0],
    ["components[1]", step1Clean],
  ]));
  assert.equal(baked.status, "accepted");
  assertValidCore20(baked.output, "memory.size + multivalue blocktype");
  assertStrictProfile(baked.output, "memory.size + multivalue blocktype");

  const host = new ContentComponentHost(baked.output, { label: "baked-memsize" });
  const run = host.run(new Uint8Array([0]));
  assert.equal(run.status, "accepted");
  assert.deepEqual([...run.output], [1, 4]);
});

test("propagates host-patched multipart boundary UUID into baked multipart consumer across repeated calls", async () => {
  await ensureHosts();
  const [formToTar, sha256] = await Promise.all([
    readFile("multipart/form-data/form-data-to-tar.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
  ]);

  const baked = bakerHost.run(multipart([
    ["components[0]", formToTar],
    ["components[1]", sha256],
  ]));
  assert.equal(baked.status, "accepted");
  assertValidCore20(baked.output, "form-data-to-tar -> sha256");
  assertStrictProfile(baked.output, "form-data-to-tar -> sha256");

  const host = new ContentComponentHost(baked.output, { label: "baked-multipart" });
  const inst = host.instantiate();
  assert.equal(
    readExportedContentType(inst, "input"),
    "multipart/form-data;boundary=uuid-00000000-0000-0000-0000-000000000000",
  );

  // Patch the baked component's input UUID slot!
  const customUuid = "11112222-3333-4444-5555-666677778888";
  const ctPtr = inst.exports.input_content_type_ptr() >>> 0;
  const prefixLen = "multipart/form-data;boundary=uuid-".length;
  new Uint8Array(inst.exports.memory.buffer, ctPtr + prefixLen, customUuid.length)
    .set(encoder.encode(customUuid));

  const payload = multipart([["hello.txt", "world"]], `uuid-${customUuid}`);

  // Compute expected digest using default boundary on native chain
  const defaultPayload = multipart([["hello.txt", "world"]], boundary);
  const expected = runNativeChain([
    { wasm: formToTar },
    { wasm: sha256 },
  ], defaultPayload);

  for (let call = 0; call < 2; call += 1) {
    const inPtr = inst.exports.input_ptr() >>> 0;
    new Uint8Array(inst.exports.memory.buffer, inPtr, payload.length).set(payload);
    const res = BigInt.asUintN(64, inst.exports.render(payload.length));
    assert.equal(res >> 63n, 0n, `call ${call + 1} should accept custom boundary`);
    const ptr = Number((res >> 32n) & 0x7fffffffn);
    const len = Number(res & 0xffffffffn);
    const out = new Uint8Array(inst.exports.memory.buffer.slice(ptr, ptr + len));
    assert.deepEqual(out, expected);
  }
});

test("rejects runtime intermediate capacity overflow cleanly and recovers on next call", async () => {
  await ensureHosts();
  const bigEcho = makeSimpleComponent({ inCap: 64, outCap: 64 });
  const tinyEcho = makeSimpleComponent({ inCap: 4, outCap: 4 });

  const baked = bakerHost.run(multipart([
    ["components[0]", bigEcho],
    ["components[1]", tinyEcho],
  ]));
  assert.equal(baked.status, "accepted");
  assertValidCore20(baked.output, "bigEcho -> tinyEcho");
  assertStrictProfile(baked.output, "bigEcho -> tinyEcho");

  const host = new ContentComponentHost(baked.output, { label: "baked-cap" });
  const inst = host.instantiate();
  const call = (bytes) => {
    const inPtr = inst.exports.input_ptr() >>> 0;
    new Uint8Array(inst.exports.memory.buffer, inPtr, bytes.length).set(bytes);
    const res = BigInt.asUintN(64, inst.exports.render(bytes.length));
    if ((res >> 63n) !== 0n) return { status: "rejected" };
    const ptr = Number((res >> 32n) & 0x7fffffffn);
    const len = Number(res & 0xffffffffn);
    return { status: "accepted", output: new Uint8Array(inst.exports.memory.buffer.slice(ptr, ptr + len)) };
  };

  assert.equal(call(new Uint8Array([1, 2, 3, 4, 5])).status, "rejected");
  const ok = call(new Uint8Array([9, 8, 7]));
  assert.equal(ok.status, "accepted");
  assert.deepEqual([...ok.output], [9, 8, 7]);
});

test("rejects non-strict modules, invalid recipes, and malformed multipart/uniform requests", async () => {
  await ensureHosts();
  const [indirectFixture, suffixGen, sha256, gzipComp, svgRecolor, trim, rgb, uniformsFixture] = await Promise.all([
    readFile("test/fixtures/qip-component-to-zig-indirect.wasm"),
    readFile("test/fixtures/uniform-setter-suffix.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
    readFile("bytes/gzip-compress.wasm"),
    readFile("image/svg+xml/svg-recolor-current-color.wasm"),
    readFile("text/trim.wasm"),
    readFile("text/rgb-to-hex.wasm"),
    readFile("test/fixtures/qip-content-interpreter-uniforms.wasm"),
  ]);

  // Hand-crafted strict-profile violations:
  const memGrowMod = makeSimpleComponent({
    renderOps: [0x41, 0x00, 0x40, 0x00, 0x1a, 0x42, 0x00, 0x0b], // memory.grow 0
  });
  const recursiveMod = makeSimpleComponent({
    renderOps: [0x20, 0x00, 0x10, 0x03, 0x0b], // calls itself (func 3)
  });
  const noMaxMemMod = buildWasm({
    types: [[0x60, 0x00, 0x01, 0x7f], [0x60, 0x01, 0x7f, 0x01, 0x7e]],
    funcs: [0, 0, 0, 1],
    memory: { min: 1, max: null },
    exports: [
      [...wasmStr("memory"), 0x02, 0x00],
      [...wasmStr("input_ptr"), 0x00, 0x00],
      [...wasmStr("input_bytes_cap"), 0x00, 0x01],
      [...wasmStr("output_bytes_cap"), 0x00, 0x02],
      [...wasmStr("render"), 0x00, 0x03],
    ],
    bodies: [
      [0x00, 0x41, ...sleb(1024), 0x0b],
      [0x00, 0x41, ...sleb(64), 0x0b],
      [0x00, 0x41, ...sleb(64), 0x0b],
      [0x00, 0x42, 0x00, 0x0b],
    ],
  });
  const overlapDataMod = makeSimpleComponent({
    inPtr: 1024,
    inCap: 64,
    extraData: [[0x00, 0x41, ...sleb(1040), 0x0b, 0x01, 0x42]], // overlaps [1024, 1088)
  });

  // KTX2 profile mismatch components
  const ktx2Rgba8Out = makeSimpleComponent({
    outCt: "image/ktx2;vkFormat=R8G8B8A8_SRGB;colorPrimaries=BT709;transferFunction=SRGB",
  });
  const ktx2FloatIn = makeSimpleComponent({
    inCt: "image/ktx2;vkFormat=R32G32B32A32_SFLOAT;colorPrimaries=BT709;transferFunction=LINEAR",
  });

  const rejections = [
    ["call_indirect non-strict module", [["component", indirectFixture]]],
    ["memory.grow non-strict module", [["component", memGrowMod]]],
    ["recursive non-strict module", [["component", recursiveMod]]],
    ["memory without max", [["component", noMaxMemMod]]],
    ["active data overlapping input buffer", [["component", overlapDataMod]]],
    ["inputless generator at step 1", [["components[0]", trim], ["components[1]", suffixGen]]],
    ["bytes -> UTF-8 encoding mismatch", [["components[0]", gzipComp], ["components[1]", trim]]],
    ["content type mismatch", [["components[0]", gzipComp], ["components[1]", svgRecolor]]],
    ["KTX2 profile parameter mismatch", [["components[0]", ktx2Rgba8Out], ["components[1]", ktx2FloatIn]]],
    ["unspecified tracked type into typed step", [["components[0]", trim], ["components[1]", svgRecolor]]],
    ["unexpected input part", [["component", rgb], ["input", "rgb(1, 2, 3)"]]],
    ["repeated single component", [["component", trim], ["component", rgb]]],
    ["mixed single and indexed", [["component", trim], ["components[1]", rgb]]],
    ["non-zero start index", [["components[1]", trim]]],
    ["gapped indices", [["components[0]", trim], ["components[2]", rgb]]],
    ["out-of-order indices", [["components[1]", rgb], ["components[0]", trim]]],
    ["leading zero index", [["components[00]", trim]]],
    ["uniform referencing missing step", [["components[0]", svgRecolor], ["uniforms[1][color_rgba]", "0xffffffff"]]],
    ["duplicate uniform on same step", [
      ["components[0]", svgRecolor],
      ["uniforms[0][color_rgba]", "0x111111ff"],
      ["uniforms[0][color_rgba]", "0x222222ff"],
    ]],
    ["unknown uniform key", [["components[0]", rgb], ["uniforms[0][nope]", "1"]]],
    ["non-finite f64 uniform (NaN)", [["components[0]", uniformsFixture], ["uniforms[0][scale]", "NaN"]]],
    ["non-finite f64 uniform (Inf)", [["components[0]", uniformsFixture], ["uniforms[0][scale]", "Inf"]]],
    ["overflow f32 uniform (1e40)", [["components[0]", uniformsFixture], ["uniforms[0][ratio]", "1e40"]]],
    ["negative i32 uniform", [["components[0]", uniformsFixture], ["uniforms[0][unsigned]", "-1"]]],
  ];

  for (const [label, parts] of rejections) {
    const res = bakerHost.run(multipart(parts));
    assert.equal(res.status, "rejected", `expected rejection for: ${label}`);
  }
});

import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

import { ContentComponentHost } from "./lib/content-component-host.mjs";

const runnerPaths = [
  "application/wasm/qip-content-interpreter.wasm",
  "application/wasm/qip-content-interpreter-odin.wasm",
];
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

function bmp32(width, height, pixels) {
  const bytes = Buffer.alloc(54 + pixels.length);
  bytes.write("BM", 0, "ascii");
  bytes.writeUInt32LE(bytes.length, 2);
  bytes.writeUInt32LE(54, 10);
  bytes.writeUInt32LE(40, 14);
  bytes.writeInt32LE(width, 18);
  bytes.writeInt32LE(height, 22);
  bytes.writeUInt16LE(1, 26);
  bytes.writeUInt16LE(32, 28);
  bytes.writeUInt32LE(pixels.length, 34);
  Buffer.from(pixels).copy(bytes, 54);
  return bytes;
}

async function expectedOutput(component, input) {
  const host = new ContentComponentHost(component, { label: "native target" });
  const result = host.run(input);
  assert.equal(result.status, "accepted");
  return result.output;
}

for (const runnerPath of runnerPaths) {
  test(`${runnerPath}: interprets scalar, indirect-call, float, bulk-memory, and SIMD Content components exactly`, async () => {
    const [runner, rgb, commonmark, bmpDoubleSIMD, sha256, floats, floatSimd, indirect, base64Simd, gzipComp] = await Promise.all([
      readFile(runnerPath),
      readFile("text/rgb-to-hex.wasm"),
      readFile("text/markdown/commonmark.0.31.2.wasm"),
      readFile("image/bmp/bmp-double-simd.wasm"),
      readFile("bytes/bytes-to-sha256.wasm"),
      readFile("test/fixtures/qip-component-to-zig-floats.wasm"),
      readFile("test/fixtures/qip-router-get-float-simd.wasm"),
      readFile("test/fixtures/qip-component-to-zig-indirect.wasm"),
      readFile("text/base64-decode-odin-simd.wasm"),
      readFile("bytes/gzip-compress.wasm"),
    ]);
    const targets = [
      { component: rgb, input: encoder.encode("rgb(101, 79, 240)") },
      { component: commonmark, input: encoder.encode("# Hello from the interpreter\n") },
      {
        component: bmpDoubleSIMD,
        input: bmp32(2, 1, [0x10, 0x20, 0x30, 0xff, 0x40, 0x50, 0x60, 0xff]),
      },
      { component: sha256, input: encoder.encode("The quick brown fox jumps over the lazy dog") },
      { component: floats, input: new Uint8Array([1]) },
      { component: floatSimd, input: new Uint8Array([1]) },
      { component: indirect, input: new Uint8Array([1]) },
      { component: base64Simd, input: encoder.encode("SGVsbG8sIHdvcmxkISBUaGlzIGlzIGEgbG9uZ2VyIFNJTUQgdGVzdCBwYXlsb2FkLg==") },
      { component: gzipComp, input: encoder.encode("hello hello hello hello gzip test payload 1234567890") },
    ];
    const interpreter = new ContentComponentHost(runner, { label: runnerPath });

    for (const target of targets) {
      const expected = await expectedOutput(target.component, target.input);
      const actual = interpreter.run(multipart([
        ["component", target.component],
        ["input", target.input],
      ]));
      assert.equal(actual.status, "accepted");
      assert.deepEqual(actual.output, expected);
    }
  });

  test(`${runnerPath}: uses a host-rewritten multipart boundary`, async () => {
    const [runner, target] = await Promise.all([
      readFile(runnerPath),
      readFile("text/rgb-to-hex.wasm"),
    ]);
    const host = new ContentComponentHost(runner, { label: runnerPath });
    const instance = host.instantiate();
    const uuid = "12345678-90ab-cdef-1234-567890abcdef";
    const typePointer = instance.exports.input_content_type_ptr();
    const prefixLength = "multipart/form-data;boundary=uuid-".length;
    new Uint8Array(instance.exports.memory.buffer, typePointer + prefixLength, uuid.length).set(encoder.encode(uuid));

    const input = encoder.encode("rgb(101, 79, 240)");
    const result = host.run(multipart([
      ["component", target],
      ["input", input],
    ], `uuid-${uuid}`));
    assert.equal(result.status, "accepted");
    assert.equal(decoder.decode(result.output), "#654ff0");
  });

  test(`${runnerPath}: applies prefixed multipart uniforms using the target setter types`, async () => {
    const [runner, target] = await Promise.all([
      readFile(runnerPath),
      readFile("test/fixtures/qip-content-interpreter-uniforms.wasm"),
    ]);
    const native = new ContentComponentHost(target, { label: "native uniform target" }).run(new Uint8Array(), {
      uniforms: { unsigned: 0xffffffff, signed: -42n, ratio: 1.5, scale: -2.25 },
    });
    assert.equal(native.status, "accepted");

    const interpreted = new ContentComponentHost(runner, { label: runnerPath }).run(multipart([
      ["component", target],
      ["uniforms[scale]", Buffer.from("-2.25")],
      ["uniforms[unsigned]", Buffer.from("0xffffffff")],
      ["uniforms[ratio]", Buffer.from("1.5")],
      ["uniforms[signed]", Buffer.from("-42")],
    ]));
    assert.equal(interpreted.status, "accepted");
    assert.deepEqual(interpreted.output, native.output);
  });

  test(`${runnerPath}: rejects unknown, malformed, duplicate, and invalid uniforms`, async () => {
    const [runner, target] = await Promise.all([
      readFile(runnerPath),
      readFile("test/fixtures/qip-content-interpreter-uniforms.wasm"),
    ]);
    const host = new ContentComponentHost(runner, { label: runnerPath });
    for (const parts of [
      [["component", target], ["unsigned", Buffer.from("1")]],
      [["component", target], ["uniforms[bad-key]", Buffer.from("1")]],
      [["component", target], ["uniforms[missing]", Buffer.from("1")]],
      [["component", target], ["uniforms[unsigned]", Buffer.from("-1")]],
      [["component", target], ["uniforms[unsigned]", Buffer.from("1")], ["uniforms[unsigned]", Buffer.from("2")]],
    ]) {
      assert.equal(host.run(multipart(parts)).status, "rejected");
    }
  });

  test(`${runnerPath}: rejects traps, memory.grow, exhausted budgets, and resets the uniform`, async () => {
    const [runner, infiniteLoop, rgb, traps, floatTraps, memGrow] = await Promise.all([
      readFile(runnerPath),
      readFile("text/infinite-loop.wasm"),
      readFile("text/rgb-to-hex.wasm"),
      readFile("test/fixtures/qip-component-to-zig-traps.wasm"),
      readFile("test/fixtures/qip-component-to-zig-float-traps.wasm"),
      readFile("test/fixtures/qipx-rust-memory-grow.wasm"),
    ]);
    const host = new ContentComponentHost(runner, { label: runnerPath });
    const exhausted = host.run(multipart([["component", infiniteLoop]]), {
      uniforms: { instruction_budget: 100 },
    });
    assert.equal(exhausted.status, "rejected");

    for (const bad of [traps, floatTraps, memGrow]) {
      assert.equal(host.run(multipart([["component", bad]])).status, "rejected");
    }

    const recovered = host.run(multipart([
      ["component", rgb],
      ["input", encoder.encode("rgb(101, 79, 240)")],
    ]));
    assert.equal(recovered.status, "accepted");
    assert.equal(decoder.decode(recovered.output), "#654ff0");
  });

  test(`${runnerPath}: declares its dynamic target output as generic bytes`, async () => {
    const runner = await readFile(runnerPath);
    const { instance } = await WebAssembly.instantiate(runner);
    const pointer = instance.exports.output_content_type_ptr();
    const size = instance.exports.output_content_type_size();
    assert.equal(
      decoder.decode(new Uint8Array(instance.exports.memory.buffer, pointer, size)),
      "application/octet-stream",
    );
  });
}

async function expectedPipelineOutput(steps, initialInput) {
  let current = initialInput;
  for (const step of steps) {
    const { instance } = await WebAssembly.instantiate(step.component);
    if (!instance.exports.input_ptr) {
      assert.equal(current.length, 0);
      if (step.uniforms) {
        for (const [key, value] of Object.entries(step.uniforms)) {
          const setter = Object.entries(instance.exports).find(([name]) =>
            name === `uniform_set_${key}` || name.startsWith(`uniform_set_${key}__`),
          );
          assert.ok(setter, `missing uniform setter ${key}`);
          setter[1](value);
        }
      }
      const packed = instance.exports.render(0);
      assert.equal(packed >> 63n, 0n);
      const ptr = Number((packed >> 32n) & 0x7fffffffn);
      const len = Number(packed & 0xffffffffn);
      current = new Uint8Array(instance.exports.memory.buffer, ptr, len).slice();
    } else {
      const host = new ContentComponentHost(step.component, { label: "native pipeline step" });
      const result = host.run(current, step.uniforms ? { uniforms: step.uniforms } : undefined);
      assert.equal(result.status, "accepted");
      current = result.output;
    }
  }
  return current;
}

test("application/wasm/qip-content-interpreter-odin.wasm: runs multi-step pipelines with shared memory and in-place handoff", async () => {
  const [runner, commonmark, gzipComp, gzipDecomp, base64Enc, base64Dec, sha256, bmpDoubleSIMD, solidKtx2] = await Promise.all([
    readFile("application/wasm/qip-content-interpreter-odin.wasm"),
    readFile("text/markdown/commonmark.0.31.2.wasm"),
    readFile("bytes/gzip-compress.wasm"),
    readFile("bytes/gzip-decompress.wasm"),
    readFile("bytes/base64-encode.wasm"),
    readFile("text/base64-decode-odin-simd.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
    readFile("image/bmp/bmp-double-simd.wasm"),
    readFile("image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm"),
  ]);
  const interpreter = new ContentComponentHost(runner, { label: "odin pipeline" });

  // 3-step round trip: markdown -> gzip -> gunzip
  const mdInput = encoder.encode("# Pipeline\n\n- step 1\n- step 2\n- step 3\n");
  const expected3 = await expectedPipelineOutput(
    [{ component: commonmark }, { component: gzipComp }, { component: gzipDecomp }],
    mdInput,
  );
  const actual3 = interpreter.run(multipart([
    ["input", mdInput],
    ["components[0]", commonmark],
    ["components[1]", gzipComp],
    ["components[2]", gzipDecomp],
  ]), { uniforms: { instruction_budget: 5_000_000 } });
  assert.equal(actual3.status, "accepted");
  assert.deepEqual(actual3.output, expected3);

  // 5-step mixed UTF-8 / bytes / SIMD pipeline
  const expected5 = await expectedPipelineOutput(
    [
      { component: commonmark },
      { component: gzipComp },
      { component: base64Enc },
      { component: base64Dec },
      { component: sha256 },
    ],
    mdInput,
  );
  const actual5 = interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", gzipComp],
    ["components[2]", base64Enc],
    ["components[3]", base64Dec],
    ["components[4]", sha256],
    ["input", mdInput],
  ]), { uniforms: { instruction_budget: 5_000_000 } });
  assert.equal(actual5.status, "accepted");
  assert.deepEqual(actual5.output, expected5);

  // Multi-page (> 64 KiB) intermediate handoff with the same component twice (tests
  // partial boundary page zeroing and overlapping in-place memory handoff).
  const widePixels = new Uint8Array(64 * 64 * 4);
  for (let i = 0; i < widePixels.length; i += 1) widePixels[i] = (i * 37) & 0xff;
  const bmpInput = bmp32(64, 64, widePixels); // 16 KiB -> 64 KiB -> 256 KiB -> 32 B SHA-256
  const expectedBmp = await expectedPipelineOutput(
    [{ component: bmpDoubleSIMD }, { component: bmpDoubleSIMD }, { component: sha256 }],
    bmpInput,
  );
  const actualBmp = interpreter.run(multipart([
    ["input", bmpInput],
    ["components[0]", bmpDoubleSIMD],
    ["components[1]", bmpDoubleSIMD],
    ["components[2]", sha256],
  ]), { uniforms: { instruction_budget: 50_000_000 } });
  assert.equal(actualBmp.status, "accepted");
  assert.deepEqual(actualBmp.output, expectedBmp);

  // Inputless generator as step 1 feeding a consumer, sharing the 192 MiB target memory
  const expectedGen = await expectedPipelineOutput(
    [
      { component: solidKtx2, uniforms: { width: 8, height: 8 } },
      { component: sha256 },
    ],
    new Uint8Array(),
  );
  const actualGen = interpreter.run(multipart([
    ["components[0]", solidKtx2],
    ["uniforms[0][width]", Buffer.from("8")],
    ["uniforms[0][height]", Buffer.from("8")],
    ["components[1]", sha256],
  ]), { uniforms: { instruction_budget: 5_000_000 } });
  assert.equal(actualGen.status, "accepted");
  assert.deepEqual(actualGen.output, expectedGen);

  // Empty intermediate output (0 bytes -> 0 bytes -> SHA-256 of empty)
  const expectedEmpty = await expectedPipelineOutput(
    [{ component: commonmark }, { component: sha256 }],
    new Uint8Array(),
  );
  const actualEmpty = interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", sha256],
  ]));
  assert.equal(actualEmpty.status, "accepted");
  assert.deepEqual(actualEmpty.output, expectedEmpty);
});

test("application/wasm/qip-content-interpreter-odin.wasm: binds indexed per-step uniforms and validates ascending component indices", async () => {
  const [runner, svgRecolor, sha256, uniformsFixture] = await Promise.all([
    readFile("application/wasm/qip-content-interpreter-odin.wasm"),
    readFile("image/svg+xml/svg-recolor-current-color.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
    readFile("test/fixtures/qip-content-interpreter-uniforms.wasm"),
  ]);
  const interpreter = new ContentComponentHost(runner, { label: "odin pipeline uniforms" });
  const svg = encoder.encode('<svg xmlns="http://www.w3.org/2000/svg"><path fill="currentColor" d="M0 0"/></svg>');

  // Single-step indexed request (`components[0]` + `uniforms[0][key]`)
  const expectedSingle = await expectedPipelineOutput(
    [{ component: svgRecolor, uniforms: { color_rgba: 0x654ff0ff } }],
    svg,
  );
  const actualSingle = interpreter.run(multipart([
    ["input", svg],
    ["components[0]", svgRecolor],
    ["uniforms[0][color_rgba]", Buffer.from("0x654ff0ff")],
  ]));
  assert.equal(actualSingle.status, "accepted");
  assert.deepEqual(actualSingle.output, expectedSingle);

  // Step 0 uses color_rgba, step 1 has no uniforms
  const expected = await expectedPipelineOutput(
    [
      { component: svgRecolor, uniforms: { color_rgba: 0x654ff0ff } },
      { component: sha256 },
    ],
    svg,
  );
  const actual = interpreter.run(multipart([
    ["input", svg],
    ["components[0]", svgRecolor],
    ["uniforms[0][color_rgba]", Buffer.from("0x654ff0ff")],
    ["components[1]", sha256],
  ]));
  assert.equal(actual.status, "accepted");
  assert.deepEqual(actual.output, expected);

  // Same uniform key `color_rgba` configured independently on steps 0 and 2 (skipping step 1)
  const expected3 = await expectedPipelineOutput(
    [
      { component: svgRecolor, uniforms: { color_rgba: 0x112233ff } },
      { component: svgRecolor },
      { component: svgRecolor, uniforms: { color_rgba: 0x445566ff } },
    ],
    svg,
  );
  const actual3 = interpreter.run(multipart([
    ["input", svg],
    ["components[0]", svgRecolor],
    ["uniforms[0][color_rgba]", Buffer.from("0x112233ff")],
    ["components[1]", svgRecolor],
    ["components[2]", svgRecolor],
    ["uniforms[2][color_rgba]", Buffer.from("0x445566ff")],
  ]));
  assert.equal(actual3.status, "accepted");
  assert.deepEqual(actual3.output, expected3);

  // Indexed uniforms may appear grouped after or before components (ownership is explicit)
  const groupedAfter = interpreter.run(multipart([
    ["components[0]", svgRecolor],
    ["components[1]", svgRecolor],
    ["components[2]", svgRecolor],
    ["uniforms[2][color_rgba]", Buffer.from("0x445566ff")],
    ["uniforms[0][color_rgba]", Buffer.from("0x112233ff")],
    ["input", svg],
  ]));
  assert.equal(groupedAfter.status, "accepted");
  assert.deepEqual(groupedAfter.output, expected3);

  const uniformsBefore = interpreter.run(multipart([
    ["uniforms[0][color_rgba]", Buffer.from("0x112233ff")],
    ["uniforms[2][color_rgba]", Buffer.from("0x445566ff")],
    ["components[0]", svgRecolor],
    ["components[1]", svgRecolor],
    ["components[2]", svgRecolor],
    ["input", svg],
  ]));
  assert.equal(uniformsBefore.status, "accepted");
  assert.deepEqual(uniformsBefore.output, expected3);

  // Single-component backward compatibility: `uniforms[key]` before `component`
  const singleBefore = interpreter.run(multipart([
    ["uniforms[unsigned]", Buffer.from("7")],
    ["component", uniformsFixture],
  ]));
  assert.equal(singleBefore.status, "accepted");

  // Reject invalid indexing, out-of-order/gapped/duplicate components, out-of-range uniforms,
  // duplicate per-step uniforms, repeated `component`, and mixing single + indexed syntax.
  for (const parts of [
    [["component", svgRecolor], ["component", sha256]],
    [["components[1]", svgRecolor]],
    [["components[1]", sha256], ["components[0]", svgRecolor]],
    [["components[0]", svgRecolor], ["components[2]", sha256]],
    [["components[0]", svgRecolor], ["components[0]", sha256]],
    [["components[00]", svgRecolor]],
    [["components[0]", svgRecolor], ["components[01]", sha256]],
    [["components[]", svgRecolor]],
    [["components[-1]", svgRecolor]],
    [["components[+0]", svgRecolor]],
    [["components[a]", svgRecolor]],
    [["components[32]", svgRecolor]],
    [["components[0]", svgRecolor], ["uniforms[1][color_rgba]", Buffer.from("0x654ff0ff")]],
    [["uniforms[0][color_rgba]", Buffer.from("0x654ff0ff")]],
    [["components[0]", svgRecolor], ["uniforms[00][color_rgba]", Buffer.from("0x654ff0ff")]],
    [["components[0]", svgRecolor], ["uniforms[][color_rgba]", Buffer.from("0x654ff0ff")]],
    [["components[0]", svgRecolor], ["uniforms[0][]", Buffer.from("0x654ff0ff")]],
    [["components[0]", svgRecolor], ["uniforms[0]", Buffer.from("0x654ff0ff")]],
    [["components[0]", svgRecolor], ["uniforms[0][color_rgba][x]", Buffer.from("0x654ff0ff")]],
    [
      ["components[0]", svgRecolor],
      ["uniforms[0][color_rgba]", Buffer.from("0x112233ff")],
      ["uniforms[0][color_rgba]", Buffer.from("0x445566ff")],
      ["components[1]", sha256],
    ],
    [["component", svgRecolor], ["components[0]", sha256]],
    [["component", svgRecolor], ["components[1]", sha256]],
    [["components[0]", svgRecolor], ["component", sha256]],
    [["component", svgRecolor], ["uniforms[0][color_rgba]", Buffer.from("0x654ff0ff")]],
    [["uniforms[0][color_rgba]", Buffer.from("0x654ff0ff")], ["component", svgRecolor]],
    [["components[0]", svgRecolor], ["uniforms[color_rgba]", Buffer.from("0x654ff0ff")]],
    [["uniforms[color_rgba]", Buffer.from("0x654ff0ff")], ["components[0]", svgRecolor]],
  ]) {
    assert.equal(interpreter.run(multipart(parts)).status, "rejected");
  }
});

test("application/wasm/qip-content-interpreter-odin.wasm: enforces QIP recipe compatibility and recovers after mid-pipeline failure", async () => {
  const [runner, commonmark, gzipComp, gzipDecomp, base64Enc, base64Dec, sha256, solidKtx2, ktx2Resize, rgb, infiniteLoop, traps] = await Promise.all([
    readFile("application/wasm/qip-content-interpreter-odin.wasm"),
    readFile("text/markdown/commonmark.0.31.2.wasm"),
    readFile("bytes/gzip-compress.wasm"),
    readFile("bytes/gzip-decompress.wasm"),
    readFile("bytes/base64-encode.wasm"),
    readFile("text/base64-decode-odin-simd.wasm"),
    readFile("bytes/bytes-to-sha256.wasm"),
    readFile("image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm"),
    readFile("image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3.wasm"),
    readFile("text/rgb-to-hex.wasm"),
    readFile("text/infinite-loop.wasm"),
    readFile("test/fixtures/qip-component-to-zig-traps.wasm"),
  ]);
  const interpreter = new ContentComponentHost(runner, { label: "odin recipe checks" });
  const md = encoder.encode("# Hello\n");

  // Rule 1: inputless generator after step 1 is rejected
  assert.equal(interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", solidKtx2],
    ["input", md],
  ])).status, "rejected");

  // Rule 2: bytes output cannot enter a UTF-8 input
  assert.equal(interpreter.run(multipart([
    ["components[0]", gzipComp],
    ["components[1]", base64Dec],
    ["input", md],
  ])).status, "rejected");

  // Rule 4: content-type mismatch (text/html -> application/gzip)
  assert.equal(interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", gzipDecomp],
    ["input", md],
  ])).status, "rejected");

  // Rule 4 + Rule 5: bytes -> UTF-8 clears tracked type, so step 5 expecting application/gzip is rejected
  assert.equal(interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", gzipComp],
    ["components[2]", base64Enc],
    ["components[3]", base64Dec],
    ["components[4]", gzipDecomp],
    ["input", md],
  ])).status, "rejected");

  // Rule 4: KTX2 profile parameter mismatch (RGBA32F Display P3 linear -> RGBA8 sRGB BT709)
  assert.equal(interpreter.run(multipart([
    ["components[0]", solidKtx2],
    ["components[1]", ktx2Resize],
  ])).status, "rejected");

  // Pre-validation rejects incompatible recipe BEFORE running step 1 (infinite loop does not hang/burn budget)
  assert.equal(interpreter.run(multipart([
    ["components[0]", infiniteLoop],
    ["components[1]", solidKtx2],
  ])).status, "rejected");

  // Shared budget exhaustion across steps: succeeds with enough budget, fails when budget runs out in step 2
  const tightBudget = interpreter.run(multipart([
    ["components[0]", rgb],
    ["components[1]", sha256],
    ["input", encoder.encode("rgb(101, 79, 240)")],
  ]), { uniforms: { instruction_budget: 200 } });
  assert.equal(tightBudget.status, "rejected");

  // Mid-pipeline trap in step 2
  const midTrap = interpreter.run(multipart([
    ["components[0]", commonmark],
    ["components[1]", traps],
    ["input", md],
  ]));
  assert.equal(midTrap.status, "rejected");

  // Same instance cleanly recovers for both single-component and pipeline runs after failures
  const recoveredSingle = interpreter.run(multipart([
    ["component", rgb],
    ["input", encoder.encode("rgb(101, 79, 240)")],
  ]));
  assert.equal(recoveredSingle.status, "accepted");
  assert.equal(decoder.decode(recoveredSingle.output), "#654ff0");

  const expectedRecovered = await expectedPipelineOutput(
    [{ component: rgb }, { component: sha256 }],
    encoder.encode("rgb(101, 79, 240)"),
  );
  const recoveredPipeline = interpreter.run(multipart([
    ["components[0]", rgb],
    ["components[1]", sha256],
    ["input", encoder.encode("rgb(101, 79, 240)")],
  ]));
  assert.equal(recoveredPipeline.status, "accepted");
  assert.deepEqual(recoveredPipeline.output, expectedRecovered);
});

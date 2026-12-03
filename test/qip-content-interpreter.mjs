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

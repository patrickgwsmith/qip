// Tests bytes/xor.wasm as a memory snapshot diff: XOR a component's memory
// with its fresh-instance memory, gzip it, then undo both and resume the
// component in a new instance.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

const QIP = process.env.QIP_BIN ?? "./qip";
const DEFAULT_UUID = "00000000-0000-0000-0000-000000000000";

const xor = await load("bytes/xor.wasm");

async function load(path) {
  const { instance } = await WebAssembly.instantiate(readFileSync(path), {});
  return instance.exports;
}

function readString(ex, ptr, size) {
  return Buffer.from(new Uint8Array(ex.memory.buffer, ptr, size)).toString("latin1");
}

function relatedBody(uuid, parts) {
  const chunks = [];
  for (const [type, body] of parts) {
    chunks.push(Buffer.from(`--uuid-${uuid}\r\nContent-Type: ${type}\r\n\r\n`), body, Buffer.from("\r\n"));
  }
  chunks.push(Buffer.from(`--uuid-${uuid}--\r\n`));
  return Buffer.concat(chunks);
}

/** Runs bytes/xor.wasm directly; returns the output bytes or null on rejection. */
function runXor(a, b, { uuid = DEFAULT_UUID, types = ["application/octet-stream", "application/octet-stream"] } = {}) {
  const typePtr = xor.input_content_type_ptr();
  const typeSize = xor.input_content_type_size();
  new Uint8Array(xor.memory.buffer, typePtr + typeSize - 36, 36).set(Buffer.from(uuid));
  const body = relatedBody(uuid, [
    [types[0], a],
    [types[1], b],
  ]);
  assert.ok(body.length <= xor.input_bytes_cap());
  new Uint8Array(xor.memory.buffer, xor.input_ptr(), body.length).set(body);
  const result = BigInt.asUintN(64, xor.render(body.length));
  if (result >> 63n) return null;
  const size = Number(result & 0xffff_ffffn);
  const ptr = Number((result >> 32n) & 0x7fff_ffffn);
  return Buffer.from(new Uint8Array(xor.memory.buffer, ptr, size));
}

test("declares multipart/related input and octet-stream output", () => {
  assert.equal(
    readString(xor, xor.input_content_type_ptr(), xor.input_content_type_size()),
    `multipart/related;type="application/octet-stream";boundary=uuid-${DEFAULT_UUID}`,
  );
  assert.equal(readString(xor, xor.output_content_type_ptr(), xor.output_content_type_size()), "application/octet-stream");
  assert.equal(xor.failure_modes_per_input_offset(), 1);
});

test("output has the root's length and undoes itself", () => {
  const baseline = Buffer.from(Array.from({ length: 5000 }, (_, i) => (i * 37 + 11) & 0xff));
  const snapshot = Buffer.concat([baseline, Buffer.alloc(3000, 0x5a)]);
  snapshot[10] ^= 1;
  const diff = runXor(snapshot, baseline);
  assert.equal(diff.length, snapshot.length);
  assert.equal(diff.subarray(0, baseline.length).filter((b) => b !== 0).length, 1);
  assert.deepEqual(diff.subarray(baseline.length), snapshot.subarray(baseline.length));
  assert.deepEqual(runXor(diff, baseline), snapshot);
  // A shorter root truncates the second part.
  assert.deepEqual(runXor(snapshot.subarray(0, 4), baseline), Buffer.from([0, 0, 0, 0]));
});

test("reads the host-replaced boundary and rejects other framing", () => {
  const uuid = "0123abcd-4567-89ef-0123-456789abcdef";
  assert.deepEqual(runXor(Buffer.from([1, 2]), Buffer.from([3]), { uuid }), Buffer.from([2, 2]));
  assert.equal(runXor(Buffer.from([1]), Buffer.from([1]), { types: ["text/plain", "application/octet-stream"] }), null);
  // The instance is still usable after a rejection.
  assert.deepEqual(runXor(Buffer.from([7]), Buffer.from([1])), Buffer.from([6]));
});

const KEY_DOWN = 1;

function snapshotOf(ex) {
  return Buffer.from(new Uint8Array(ex.memory.buffer));
}

function renderSvg(ex) {
  const result = BigInt.asUintN(64, ex.render(0));
  return readString(ex, Number(result >> 32n), Number(result & 0xffff_ffffn));
}

test("qip pipeline: diff, gzip, then restore a GUI component into a fresh instance", async () => {
  const dir = mkdtempSync(join(tmpdir(), "qip-bytes-xor-"));
  try {
    const component = "gui/aces-up.wasm";
    const live = await load(component);
    const baseline = snapshotOf(live);
    renderSvg(live);
    live.begin_update_at(1000n);
    live.key_event(" ".charCodeAt(0), KEY_DOWN);
    live.finish_update();
    live.begin_update_at(10_000n);
    live.finish_update();
    const expected = renderSvg(live);
    const snapshot = snapshotOf(live);

    const paths = Object.fromEntries(
      ["baseline.bin", "snapshot.bin", "diff.gz", "diff.bin", "restored.bin"].map((n) => [n, join(dir, n)]),
    );
    writeFileSync(paths["baseline.bin"], baseline);
    writeFileSync(paths["snapshot.bin"], snapshot);
    const baselinePart = `baseline=@${paths["baseline.bin"]};type=application/octet-stream`;
    const qip = (...args) => execFileSync(QIP, ["run", ...args], { stdio: ["ignore", "pipe", "pipe"] });

    qip("-i", paths["snapshot.bin"], "-F", baselinePart, "-o", paths["diff.gz"], "--", "bytes/xor.wasm", "bytes/gzip-compress.wasm");
    qip("-i", paths["diff.gz"], "-o", paths["diff.bin"], "--", "bytes/gzip-decompress.wasm");
    qip("-i", paths["diff.bin"], "-F", baselinePart, "-o", paths["restored.bin"], "--", "bytes/xor.wasm");

    const compressed = readFileSync(paths["diff.gz"]);
    assert.ok(
      compressed.length * 100 < snapshot.length,
      `compressed diff is ${compressed.length} bytes for a ${snapshot.length}-byte memory`,
    );
    const restored = readFileSync(paths["restored.bin"]);
    assert.deepEqual(restored, snapshot);

    const resumed = await load(component);
    const pageBytes = 65536;
    const missing = restored.length - resumed.memory.buffer.byteLength;
    if (missing > 0) resumed.memory.grow(missing / pageBytes);
    new Uint8Array(resumed.memory.buffer).set(restored);
    assert.equal(renderSvg(resumed), expected);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

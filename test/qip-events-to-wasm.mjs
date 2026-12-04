import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import zlib from "node:zlib";

import { ContentComponentHost } from "./lib/content-component-host.mjs";

const bakerPath = "application/wasm/qip-events-to-wasm.wasm";
const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

const [bakerBytes, coreValidatorBytes, calculatorWasm, snakeWasm, gifPlayerWasm, klondikeWasm, gradientEditorWasm, renderCountsWasm, tetrisWasm, browserSecurityWasm, calendarWasm, trimWasm, moonPhasesWasm, svgPathEditorWasm, sqliteExplorerTuiWasm, logoSvg, countriesSqlite] =
  await Promise.all([
    bakerPath,
    "application/wasm/wasm-validate-core-2.0.wasm",
    "gui/calculator.wasm",
    "gui/snake.wasm",
    "gui/gif-player.wasm",
    "gui/klondike.wasm",
    "gui/svg-gradient-editor.wasm",
    "gui/render-counts.wasm",
    "gui/tetris.wasm",
    "gui/browser-security.wasm",
    "tui/calendar-gregorian.wasm",
    "text/trim.wasm",
    "gui/moon-phases.wasm",
    "gui/svg-path-editor.wasm",
    "tui/sqlite-explorer.wasm",
    "qip-logo.svg",
    "fixtures/sqlite3/countries.sqlite",
  ].map((path) => readFile(path)));
const [epubReaderWasm, smallEpub] = await Promise.all(["tui/epub-reader.wasm", "test/fixtures/tui/epub-reader.epub"].map((path) => readFile(path)));

const coreValidator = new ContentComponentHost(coreValidatorBytes, { label: "wasm-validate-core-2.0.wasm" });
const coreValidatorCap = instantiate(coreValidatorBytes).input_bytes_cap();

function instantiate(bytes) {
  return new WebAssembly.Instance(new WebAssembly.Module(bytes), {}).exports;
}

function exportNames(bytes) {
  return WebAssembly.Module.exports(new WebAssembly.Module(bytes)).map((entry) => entry.name);
}

function multipart(parts, selectedBoundary = boundary) {
  const chunks = [];
  for (const [name, body] of parts) {
    chunks.push(
      Buffer.from(`--${selectedBoundary}\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n`),
      Buffer.from(body),
      Buffer.from("\r\n"),
    );
  }
  chunks.push(Buffer.from(`--${selectedBoundary}--\r\n`));
  return Buffer.concat(chunks);
}

const baker = instantiate(bakerBytes);

// Returns the baked module bytes, or null when the baker rejects the request.
function bake(parts, { budget, exports = baker } = {}) {
  const body = multipart(parts);
  assert.ok(body.length <= exports.input_bytes_cap());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), body.length).set(body);
  if (budget != null) exports.uniform_set_instruction_budget(budget);
  const result = BigInt.asUintN(64, exports.render(body.length));
  if ((result >> 63n) !== 0n) return null;
  const size = Number(result & 0xffff_ffffn);
  const pointer = Number((result >> 32n) & 0x7fff_ffffn);
  assert.ok(size <= exports.output_bytes_cap());
  return Buffer.from(new Uint8Array(exports.memory.buffer, pointer, size));
}

function bakeValid(parts, options) {
  const baked = bake(parts, options);
  assert.notEqual(baked, null, "baker rejected a valid request");
  // wasm-validate-core-2.0.wasm takes at most 8 MiB; larger bakes (a book baked
  // into epub-reader) are checked by the engine's validator instead.
  if (baked.length <= coreValidatorCap) {
    assert.equal(coreValidator.run(baked).status, "accepted", "baked module must pass wasm-validate-core-2.0.wasm");
  } else {
    assert.ok(WebAssembly.validate(baked), "baked module must validate");
  }
  return baked;
}

function renderBytes(exports) {
  const result = BigInt.asUintN(64, exports.render(0));
  assert.equal(result >> 63n, 0n);
  const size = Number(result & 0xffff_ffffn);
  const pointer = Number((result >> 32n) & 0x7fff_ffffn);
  return Buffer.from(new Uint8Array(exports.memory.buffer, pointer, size));
}

function applyEvents(exports, events) {
  for (const event of events) {
    if (event[0] === "key") exports.key_event(event[1], event[2]);
    else if (event[0] === "pointer") exports.pointer_event(event[1], event[2], event[3]);
    else exports[`uniform_set_${event[1]}`](event[2]);
  }
}

// Reference host: runs the original component natively by the rules the baker
// follows. It makes a bootstrap update at 1, and before each logged update it
// runs each scheduled wake that is strictly earlier.
class Reference {
  constructor(bytes, { input, uniforms = {} } = {}) {
    this.exports = instantiate(bytes);
    this.time = 0n;
    this.wake = 0n;
    if (input) new Uint8Array(this.exports.memory.buffer, this.exports.input_ptr(), input.length).set(input);
    for (const key of Object.keys(uniforms).sort()) this.exports[`uniform_set_${key}`](uniforms[key]);
    assert.equal(BigInt.asUintN(64, this.exports.render(input ? input.length : 0)) >> 63n, 0n);
  }

  #one(time, events = []) {
    this.exports.begin_update_at(time);
    applyEvents(this.exports, events);
    const next = this.exports.finish_update();
    this.time = time;
    this.wake = next > time ? next : 0n;
  }

  update(time, events) {
    if (this.time === 0n && time > 1n) this.#one(1n);
    while (this.wake > 0n && this.wake < time) this.#one(this.wake);
    this.#one(time, events);
  }
}

// Updates are [{ t, events: [["key", keysym, flags] | ["pointer", mask, x, y] | ["uniform", name, value]] }].
function eventsCsv(updates) {
  let out = "time_ms,type,keysym,flags,mask,x,y,name,value\r\n";
  for (const update of updates) {
    if (!update.events?.length) out += `${update.t},update,,,,,,,\r\n`;
    for (const event of update.events ?? []) {
      if (event[0] === "key") out += `${update.t},key,${event[1]},${event[2]},,,,,\r\n`;
      else if (event[0] === "pointer") out += `${update.t},pointer,,,${event[1]},${event[2]},${event[3]},,\r\n`;
      else out += `${update.t},uniform,,,,,,${event[1]},${event[2]}\r\n`;
    }
  }
  return out;
}

// Bakes `updates`, then checks the baked module against native replay: the
// first render, and the render after one more update that both receive.
function assertBakeMatchesReplay(bytes, updates, { input, uniforms = {}, next = [] } = {}) {
  const reference = new Reference(bytes, { input, uniforms });
  for (const update of updates) reference.update(update.t, update.events);

  const parts = [["component", bytes]];
  if (input) parts.push(["input", input]);
  for (const [key, value] of Object.entries(uniforms)) parts.push([`uniforms[${key}]`, String(value)]);
  if (updates.length) parts.push(["events", eventsCsv(updates)]);
  const bakedBytes = bakeValid(parts);
  const baked = instantiate(bakedBytes);

  assert.deepEqual(renderBytes(baked), renderBytes(reference.exports), "first render of baked module");

  // The baked clock starts again at 1. The original continues from its last update.
  const offset = reference.time;
  baked.begin_update_at(1n);
  reference.exports.begin_update_at(offset + 1n);
  assert.equal(baked.finish_update(), reference.exports.finish_update() - offset, "bootstrap wake time");

  baked.begin_update_at(250n);
  reference.exports.begin_update_at(offset + 250n);
  applyEvents(baked, next);
  applyEvents(reference.exports, next);
  assert.equal(baked.finish_update(), reference.exports.finish_update() - offset, "later wake time");
  assert.deepEqual(renderBytes(baked), renderBytes(reference.exports), "render after a further update");
  return { bakedBytes, baked };
}

// ---------------------------------------------------------------------------
// Hand-assembled eventful component, to control globals and sections exactly.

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
  let v = BigInt(value);
  while (true) {
    let b = Number(v & 0x7fn);
    v >>= 7n;
    const done = (v === 0n && (b & 0x40) === 0) || (v === -1n && (b & 0x40) !== 0);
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

function name(text) {
  const bytes = [...encoder.encode(text)];
  return [...uleb(bytes.length), ...bytes];
}

function f64Bytes(value) {
  return [...new Uint8Array(new Float64Array([value]).buffer)];
}

// State lives in globals: 0 = clock (i64), 1 = key sum (i32), 2 = gain (f64).
// render writes all three at 64. key_event(666, _) traps.
function counterComponent({ pointerEvent = false } = {}) {
  const types = [
    [0x60, 1, 0x7f, 1, 0x7e], // 0: (i32) -> i64
    [0x60, 1, 0x7e, 0], // 1: (i64) -> ()
    [0x60, 0, 1, 0x7e], // 2: () -> i64
    [0x60, 2, 0x7f, 0x7f, 1, 0x7f], // 3: (i32, i32) -> i32
    [0x60, 0, 1, 0x7f], // 4: () -> i32
    [0x60, 0, 0], // 5: () -> ()
    [0x60, 1, 0x7c, 1, 0x7c], // 6: (f64) -> f64
    [0x60, 3, 0x7f, 0x7f, 0x7f, 1, 0x7f], // 7: (i32, i32, i32) -> i32
  ];
  const funcs = [4, 0, 1, 2, 3, 6, 5];
  const bodies = [
    [0x00, 0x41, ...sleb(24), 0x0b], // output_bytes_cap
    [
      0x00,
      0x41, ...sleb(64), 0x23, 0x01, 0x36, 0x02, 0x00, // i32.store key sum
      0x41, ...sleb(72), 0x23, 0x00, 0x37, 0x03, 0x00, // i64.store clock
      0x41, ...sleb(80), 0x23, 0x02, 0x39, 0x03, 0x00, // f64.store gain
      0x42, ...sleb((64n << 32n) | 24n),
      0x0b,
    ],
    [0x00, 0x20, 0x00, 0x24, 0x00, 0x0b], // begin_update_at
    [0x00, 0x23, 0x00, 0x0b], // finish_update
    [
      0x00,
      0x20, 0x00, 0x41, ...sleb(666), 0x46, 0x04, 0x40, 0x00, 0x0b, // trap on 666
      0x23, 0x01, 0x20, 0x00, 0x6a, 0x24, 0x01,
      0x41, 0x01,
      0x0b,
    ],
    [0x00, 0x20, 0x00, 0x24, 0x02, 0x20, 0x00, 0x0b], // uniform_set_gain
    [0x00, 0xfc, 0x09, 0x00, 0x0b], // never called: data.drop 0 needs DataCount
  ];
  const exports = [
    [...name("memory"), 0x02, 0x00],
    [...name("output_bytes_cap"), 0x00, 0x00],
    [...name("render"), 0x00, 0x01],
    [...name("begin_update_at"), 0x00, 0x02],
    [...name("finish_update"), 0x00, 0x03],
    [...name("key_event"), 0x00, 0x04],
    [...name("uniform_set_gain"), 0x00, 0x05],
  ];
  if (pointerEvent) {
    funcs.push(7);
    bodies.push([0x00, 0x41, 0x00, 0x0b]);
    exports.push([...name("pointer_event"), 0x00, 0x07]);
  }
  const globals = [
    [0x7e, 0x01, 0x42, 0x00, 0x0b],
    [0x7f, 0x01, 0x41, 0x00, 0x0b],
    [0x7c, 0x01, 0x44, ...f64Bytes(1.5), 0x0b],
  ];
  const data = [[0x00, 0x41, ...sleb(16), 0x0b, ...name("seed")]];
  return new Uint8Array([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    ...section(1, vec(types)),
    ...section(3, vec(funcs.map((type) => uleb(type)))),
    ...section(5, vec([[0x01, 0x01, 0x01]])),
    ...section(6, vec(globals)),
    ...section(7, vec(exports)),
    ...section(12, uleb(data.length)),
    ...section(10, vec(bodies.map((body) => [...uleb(body.length), ...body]))),
    ...section(11, vec(data)),
  ]);
}

function readCounter(exports) {
  const bytes = renderBytes(exports);
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  return { sum: view.getInt32(0, true), clock: view.getBigInt64(8, true), gain: view.getFloat64(16, true) };
}

// ---------------------------------------------------------------------------

test("baker is a valid Content component from multipart/form-data to application/wasm", () => {
  assert.equal(coreValidator.run(bakerBytes).status, "accepted");
  const read = (prefix) => decoder.decode(new Uint8Array(
    baker.memory.buffer,
    baker[`${prefix}_content_type_ptr`](),
    baker[`${prefix}_content_type_size`](),
  ));
  assert.equal(read("input"), `multipart/form-data;boundary=${boundary}`);
  assert.equal(read("output"), "application/wasm");
});

test("calculator: baked key events match native replay and keep the exports", () => {
  const updates = [
    { t: 2n, events: [..."12+30="].map((key) => ["key", key.codePointAt(0), 1]) },
    { t: 40n, events: [["pointer", 1, 60, 300]] },
    { t: 55n, events: [["pointer", 0, 60, 300]] },
  ];
  const { bakedBytes } = assertBakeMatchesReplay(calculatorWasm, updates, { next: [["key", "7".codePointAt(0), 1]] });
  assert.deepEqual(exportNames(bakedBytes), exportNames(calculatorWasm));
  // The 1.4 MB frame is rebuilt by render, so it is not baked.
  assert.ok(bakedBytes.length < calculatorWasm.length + 4096, `baked calculator is ${bakedBytes.length} bytes`);
});

test("snake: scheduled wakes run during replay and the baked clock restarts at 1", () => {
  const updates = [
    { t: 500n, events: [["key", 0xff54, 1]] },
    { t: 900n },
    { t: 1300n, events: [["key", 0xff53, 1]] },
  ];
  const { bakedBytes, baked } = assertBakeMatchesReplay(snakeWasm, updates, { next: [["key", 0xff52, 1]] });
  assert.ok(bakedBytes.length < snakeWasm.length + 4096);
  // A time that is not positive is still a contract violation.
  assert.throws(() => baked.begin_update_at(0n), WebAssembly.RuntimeError);

  // The snake moved: the baked frame differs from a fresh game.
  const fresh = instantiate(snakeWasm);
  assert.notDeepEqual(renderBytes(instantiate(bakedBytes)), renderBytes(fresh));
});

test("initialization alone can be baked, with no clock shift", () => {
  const baked = bakeValid([["component", snakeWasm]]);
  const a = instantiate(baked);
  const b = instantiate(snakeWasm);
  assert.deepEqual(renderBytes(a), renderBytes(b));
  for (const time of [1n, 300n, 2000n]) {
    a.begin_update_at(time);
    b.begin_update_at(time);
    assert.equal(a.finish_update(), b.finish_update());
  }
  assert.deepEqual(renderBytes(a), renderBytes(b));
  // No shims: same function count as the original.
  assert.deepEqual(exportNames(baked), exportNames(snakeWasm));
});

test("gif-player: the input part is baked in and the baked module takes no input", () => {
  const gif = Uint8Array.from([
    0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, 0x80, 0, 0,
    0, 0, 0, 255, 0, 0,
    0x21, 0xff, 11, 0x4e, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2e, 0x30, 3, 1, 0, 0, 0,
    0x21, 0xf9, 4, 0, 2, 0, 0, 0,
    0x2c, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 0x01, 0,
    0x21, 0xf9, 4, 0, 3, 0, 0, 0,
    0x2c, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x4c, 0x01, 0,
    0x3b,
  ]);
  const { bakedBytes } = assertBakeMatchesReplay(gifPlayerWasm, [{ t: 10n }, { t: 35n }], { input: gif });
  // The input is closed the way a component without input declares it:
  // input_ptr stays, the capacity is 0, and there is no input content type.
  const removed = ["input_content_type_ptr", "input_content_type_size"];
  assert.deepEqual(exportNames(bakedBytes), exportNames(gifPlayerWasm).filter((entry) => !removed.includes(entry)));
  const baked = instantiate(bakedBytes);
  const original = instantiate(gifPlayerWasm);
  assert.equal(baked.input_bytes_cap(), 0);
  assert.equal(baked.input_ptr(), original.input_ptr());
  assert.equal(original.input_bytes_cap(), 4 * 1024 * 1024);

  // A malformed GIF is rejected by the component, so the bake is rejected.
  assert.equal(bake([["component", gifPlayerWasm], ["input", "not a gif"]]), null);
  // Input for a component that takes none is rejected.
  assert.equal(bake([["component", snakeWasm], ["input", "x"]]), null);
});

test("input: UTF-8 and binary inputs are baked in and checked against the component's contract", () => {
  const cases = [
    // [component, input, capacity export, updates]
    [moonPhasesWasm, encoder.encode("2026-12-04"), "input_utf8_cap", [{ t: 30n }, { t: 400n, events: [["pointer", 1, 60, 60]] }]],
    [svgPathEditorWasm, logoSvg, "input_utf8_cap", [{ t: 30n, events: [["pointer", 1, 60, 60]] }, { t: 45n, events: [["pointer", 0, 60, 60]] }]],
    [sqliteExplorerTuiWasm, countriesSqlite, "input_bytes_cap", [{ t: 30n, events: [["key", 0xff54, 1]] }, { t: 31n, events: [["key", 0xff54, 0]] }]],
  ];
  for (const [component, input, capName, updates] of cases) {
    const { bakedBytes, baked } = assertBakeMatchesReplay(component, updates, { input });
    assert.ok(instantiate(component)[capName]() > 0);
    assert.equal(baked[capName](), 0);
    assert.ok(!exportNames(bakedBytes).includes("input_content_type_ptr"));
    // Baking the input alone, with no events, works too.
    assertBakeMatchesReplay(component, [], { input });
  }

  const moonCap = instantiate(moonPhasesWasm).input_utf8_cap();
  const rejected = {
    "input above the component's capacity": [["component", moonPhasesWasm], ["input", "2".repeat(moonCap + 1)]],
    "input that is not UTF-8 for input_utf8_cap": [["component", moonPhasesWasm], ["input", Buffer.from([0x32, 0xff])]],
    "two input parts": [["component", moonPhasesWasm], ["input", "2026-12-04"], ["input", "2026-12-05"]],
    "input the component rejects": [["component", svgPathEditorWasm], ["input", "not svg"]],
  };
  for (const [label, parts] of Object.entries(rejected)) assert.equal(bake(parts), null, label);
  assert.notEqual(bake([["component", moonPhasesWasm], ["input", "2".repeat(moonCap)]]), null, "input at capacity");
});

// Appends a stored entry of `size` noise bytes after the existing entries of a
// zip, keeping their offsets (and `mimetype` first) unchanged.
function padZip(zip, size) {
  const eocd = zip.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]));
  const cdSize = zip.readUInt32LE(eocd + 12);
  const cdOffset = zip.readUInt32LE(eocd + 16);
  const name = Buffer.from("OEBPS/padding.bin");
  const data = Buffer.alloc(size);
  let x = 0x9e3779b9;
  for (let i = 0; i < size; i++) {
    x ^= x << 13; x ^= x >>> 17; x ^= x << 5;
    data[i] = x & 0xff;
  }
  const crc = zlib.crc32(data);
  const local = Buffer.alloc(30);
  local.writeUInt32LE(0x04034b50, 0);
  local.writeUInt16LE(20, 4);
  local.writeUInt32LE(crc, 14);
  local.writeUInt32LE(size, 18);
  local.writeUInt32LE(size, 22);
  local.writeUInt16LE(name.length, 26);
  const central = Buffer.alloc(46);
  central.writeUInt32LE(0x02014b50, 0);
  central.writeUInt16LE(20, 4);
  central.writeUInt16LE(20, 6);
  central.writeUInt32LE(crc, 16);
  central.writeUInt32LE(size, 20);
  central.writeUInt32LE(size, 24);
  central.writeUInt16LE(name.length, 28);
  central.writeUInt32LE(cdOffset, 42);
  const end = Buffer.from(zip.subarray(eocd));
  end.writeUInt16LE(end.readUInt16LE(8) + 1, 8);
  end.writeUInt16LE(end.readUInt16LE(10) + 1, 10);
  end.writeUInt32LE(cdSize + central.length + name.length, 12);
  end.writeUInt32LE(cdOffset + local.length + name.length + size, 16);
  return Buffer.concat([zip.subarray(0, cdOffset), local, name, data, zip.subarray(cdOffset, cdOffset + cdSize), central, name, end]);
}

test("epub-reader: a 20 MiB book, above the old 8 MiB input limit, bakes in", () => {
  const book = padZip(smallEpub, 20 * 1024 * 1024);
  const original = instantiate(epubReaderWasm);
  assert.equal(original.input_bytes_cap(), 24 * 1024 * 1024);
  assert.ok(book.length > 8 * 1024 * 1024 && book.length <= original.input_bytes_cap());

  const { baked } = assertBakeMatchesReplay(epubReaderWasm, [{ t: 30n, events: [["key", 0xff53, 1]] }, { t: 31n, events: [["key", 0xff53, 0]] }], {
    input: book,
    uniforms: { columns: 80, lines: 8 },
    next: [["key", 0xff51, 1]],
  });
  assert.equal(baked.input_bytes_cap(), 0);
  assert.match(decoder.decode(renderBytes(baked)), /Chapter One/);

  // An input at the component's full 24 MiB capacity fits the baker's input buffer.
  const full = multipart([["component", epubReaderWasm], ["input", Buffer.alloc(original.input_bytes_cap())]]);
  assert.ok(full.length <= baker.input_bytes_cap());
});

test("uniforms: uniforms[key] parts apply before initialization, uniform rows inside an update", () => {
  assertBakeMatchesReplay(klondikeWasm, [{ t: 20n, events: [["pointer", 1, 40, 40]] }, { t: 30n, events: [["pointer", 0, 40, 40]] }], {
    uniforms: { seed: 12345 },
  });
  const seeded = renderBytes(instantiate(bakeValid([["component", klondikeWasm], ["uniforms[seed]", "12345"]])));
  const other = renderBytes(instantiate(bakeValid([["component", klondikeWasm], ["uniforms[seed]", "54321"]])));
  assert.notDeepEqual(seeded, other);

  assertBakeMatchesReplay(gradientEditorWasm, [
    { t: 10n, events: [["uniform", "editing", 1], ["pointer", 1, 120, 80]] },
    { t: 30n, events: [["uniform", "editing", 1], ["pointer", 1, 180, 90]] },
    { t: 50n, events: [["pointer", 0, 180, 90]] },
  ]);
});

test("UTF-8 terminal components bake too", () => {
  assertBakeMatchesReplay(calendarWasm, [{ t: 5n, events: [["key", 0xff53, 1]] }, { t: 9n, events: [["key", 0xff54, 1]] }], {
    next: [["key", 0xff51, 1]],
  });
});

test("render buffers are dropped only when a replay proves that render rebuilds them", () => {
  const updates = [
    { t: 40n, events: [["pointer", 0, 100, 120]] },
    { t: 90n, events: [["pointer", 1, 100, 120], ["key", 0xff54, 1]] },
    { t: 130n, events: [["pointer", 0, 140, 160], ["key", 0xff54, 0]] },
    { t: 700n },
  ];

  // Output and internal canvas are both rebuilt by render: about 2 MB dropped.
  const security = assertBakeMatchesReplay(browserSecurityWasm, updates);
  assert.ok(security.bakedBytes.length < browserSecurityWasm.length + 4096, `browser-security is ${security.bakedBytes.length} bytes`);

  // tetris keeps a canvas between renders: only the output buffer is dropped.
  const tetris = assertBakeMatchesReplay(tetrisWasm, updates);
  assert.ok(tetris.bakedBytes.length > 300_000 && tetris.bakedBytes.length < 400_000, `tetris is ${tetris.bakedBytes.length} bytes`);

  // render-counts changes state on every render: all memory is baked.
  const counts = assertBakeMatchesReplay(renderCountsWasm, updates);
  assert.ok(counts.bakedBytes.length > 500_000, `render-counts is ${counts.bakedBytes.length} bytes`);
});

test("globals are baked as new initial values and DataCount stays valid", () => {
  const component = counterComponent();
  assert.deepEqual(readCounter(instantiate(component)), { sum: 0, clock: 0n, gain: 1.5 });

  const events =
    "time_ms,type,keysym,flags,name,value\r\n" +
    "5,uniform,,,gain,2.25\r\n" +
    "5,key,3,1,,\r\n" +
    "5,key,4,1,,\r\n" +
    "9,key,10,1,,\r\n";
  const bakedBytes = bakeValid([["component", component], ["events", events]]);
  const baked = instantiate(bakedBytes);
  // The component's own clock keeps its replayed value of 9.
  assert.deepEqual(readCounter(baked), { sum: 17, clock: 9n, gain: 2.25 });

  baked.begin_update_at(1n);
  assert.equal(baked.key_event(1, 1), 1);
  assert.equal(baked.finish_update(), 1n);
  assert.deepEqual(readCounter(baked), { sum: 18, clock: 10n, gain: 2.25 });
  assert.equal(decoder.decode(new Uint8Array(baked.memory.buffer, 16, 4)), "seed");
  assert.deepEqual(exportNames(bakedBytes), exportNames(component));

  // Baking a baked module continues from the same state.
  const twice = instantiate(bakeValid([["component", bakedBytes], ["events", "time_ms,type,keysym,flags\n4,key,100,1\n"]]));
  assert.deepEqual(readCounter(twice), { sum: 117, clock: 13n, gain: 2.25 });
  twice.begin_update_at(1n);
  twice.finish_update();
  assert.deepEqual(readCounter(twice), { sum: 117, clock: 14n, gain: 2.25 });
});

test("events CSV accepts any column order, LF or CRLF, quoted fields and hex integers", () => {
  const component = counterComponent({ pointerEvent: true });
  const expected = { sum: 0xff54 + 7, clock: 12n, gain: -0.5 };
  const logs = [
    "time_ms,type,keysym,flags,mask,x,y,name,value\r\n3,uniform,,,,,,gain,-0.5\r\n3,key,0xFF54,1,,,,,\r\n12,key,7,0,,,,,\r\n12,pointer,,,1,-4,9,,\r\n",
    "type,time_ms,flags,keysym,value,name,mask,x,y\nuniform,3,,,-0.5,gain,,,\nkey,3,1,65364,,,,,\nkey,12,0,7,,,,,\npointer,12,,,,,0x1,-4,9\n",
    '"time_ms","type","keysym","flags","name","value"\r\n"3","uniform","","","gain","-0.5"\r\n"3","key","65364","1","",""\r\n12,key,7,0,,',
  ];
  for (const log of logs) {
    const baked = instantiate(bakeValid([["component", component], ["events", log]]));
    assert.deepEqual(readCounter(baked), expected, log);
  }
  // A header alone, or an empty part, is a log with no events.
  for (const log of ["time_ms,type\r\n", ""]) {
    assert.deepEqual(readCounter(instantiate(bakeValid([["component", component], ["events", log]]))), { sum: 0, clock: 0n, gain: 1.5 });
  }
});

test("baker rejects malformed requests and event logs before or during replay", () => {
  const component = counterComponent();
  const header = "time_ms,type,keysym,flags,mask,x,y,name,value\r\n";
  const rejectedLogs = {
    "unknown column": "time_ms,type,keysym,flags,button\r\n1,key,1,1,\r\n",
    "missing time_ms column": "type,keysym,flags\r\nkey,1,1\r\n",
    "missing type column": "time_ms,keysym,flags\r\n1,1,1\r\n",
    "duplicate column": "time_ms,type,keysym,keysym,flags\r\n1,key,1,1,1\r\n",
    "too few fields": header + "1,key,1,1\r\n",
    "too many fields": header + "1,key,1,1,,,,,,\r\n",
    "blank line": header + "1,key,1,1,,,,,\r\n\r\n",
    "bare CR": header + "1,key,1,1,,,,,\r",
    "unterminated quote": header + '1,"key,1,1,,,,,\r\n',
    "quote inside a bare field": header + '1,k"ey,1,1,,,,,\r\n',
    "zero time": header + "0,key,1,1,,,,,\r\n",
    "negative time": header + "-1,key,1,1,,,,,\r\n",
    "time with a sign": header + "+1,key,1,1,,,,,\r\n",
    "time going backwards": header + "5,key,1,1,,,,,\r\n4,key,1,1,,,,,\r\n",
    "unknown type": header + "1,wheel,1,1,,,,,\r\n",
    "key without keysym": header + "1,key,,1,,,,,\r\n",
    "key without flags": header + "1,key,1,,,,,,\r\n",
    "key with pointer fields": header + "1,key,1,1,1,2,3,,\r\n",
    "keysym not a number": header + "1,key,a,1,,,,,\r\n",
    "keysym out of i32 range": header + "1,key,4294967296,1,,,,,\r\n",
    "update with fields": header + "1,update,1,,,,,,\r\n",
    "pointer for a component with no pointer_event": header + "1,pointer,,,1,2,3,,\r\n",
    "uniform after an event in the same update": header + "1,key,1,1,,,,,\r\n1,uniform,,,,,,gain,2\r\n",
    "unknown uniform": header + "1,uniform,,,,,,volume,2\r\n",
    "uniform value of the wrong type": header + "1,uniform,,,,,,gain,loud\r\n",
    "key event that traps": header + "1,key,3,1,,,,,\r\n2,key,666,1,,,,,\r\n",
    "malformed UTF-8": Buffer.concat([Buffer.from(header), Buffer.from([0xff, 0x0a])]),
  };
  for (const [label, log] of Object.entries(rejectedLogs)) {
    assert.equal(bake([["component", component], ["events", log]]), null, label);
  }

  const goodLog = header + "1,key,1,1,,,,,\r\n";
  assert.notEqual(bake([["component", component], ["events", goodLog]]), null);
  const rejectedRequests = {
    "no component": [["events", goodLog]],
    "two components": [["component", component], ["component", component]],
    "two event logs": [["component", component], ["events", goodLog], ["events", goodLog]],
    "unknown part": [["component", component], ["event", goodLog]],
    "indexed component": [["components[0]", component], ["events", goodLog]],
    "unknown initial uniform": [["component", component], ["uniforms[volume]", "1"]],
    "duplicate initial uniform": [["component", component], ["uniforms[gain]", "1"], ["uniforms[gain]", "2"]],
    "not Wasm": [["component", "hello"], ["events", goodLog]],
    "events for a component with no update exports": [["component", trimWasm], ["input", " hi "], ["events", "time_ms,type\r\n1,update\r\n"]],
  };
  for (const [label, parts] of Object.entries(rejectedRequests)) {
    assert.equal(bake(parts), null, label);
  }

  // A Content component with no events still bakes its initialization.
  assert.notEqual(bake([["component", trimWasm], ["input", " hi "]]), null);

  // The instruction budget covers initialization and replay, and resets after each bake.
  const calculatorLog = header + "2,key,49,1,,,,,\r\n";
  assert.equal(bake([["component", calculatorWasm], ["events", calculatorLog]], { budget: 1000 }), null);
  assert.notEqual(bake([["component", calculatorWasm], ["events", calculatorLog]]), null);
});

test("a reused baker instance is deterministic and keeps no state between bakes", () => {
  const snakeParts = [["component", snakeWasm], ["events", "time_ms,type,keysym,flags\r\n500,key,0xFF54,1\r\n900,update,,\r\n"]];
  const counterParts = [["component", counterComponent()], ["events", "time_ms,type,keysym,flags\r\n7,key,9,1\r\n"]];
  const fresh = (parts) => bake(parts, { exports: instantiate(bakerBytes) });

  const first = bake(snakeParts);
  const counter = bake(counterParts);
  assert.equal(bake([["component", calculatorWasm], ["events", "time_ms,type\r\n1,key\r\n"]]), null);
  const again = bake(snakeParts);
  assert.deepEqual(again, first);
  assert.deepEqual(first, fresh(snakeParts));
  assert.deepEqual(counter, fresh(counterParts));
  assert.deepEqual(bake(counterParts), counter);
});

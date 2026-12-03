// Tests the Odin NDJSON components in application/x-ndjson/.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

async function load(name) {
  const { instance } = await WebAssembly.instantiate(readFileSync(`application/x-ndjson/${name}.wasm`), {});
  return instance.exports;
}

const count = await load("ndjson-count");
const validate = await load("ndjson-must-be-valid");
const toArray = await load("ndjson-to-json-array");
const fromArray = await load("json-array-to-ndjson");

function text(ex, ptr, size) {
  return Buffer.from(new Uint8Array(ex.memory.buffer, ptr, size)).toString("utf8");
}

/** Returns the output string, or { offset, mode } on rejection. */
function run(ex, input) {
  const bytes = Buffer.from(input, "utf8");
  assert.ok(bytes.length <= ex.input_utf8_cap());
  new Uint8Array(ex.memory.buffer, ex.input_ptr(), bytes.length).set(bytes);
  const result = BigInt.asUintN(64, ex.render(bytes.length));
  if (result >> 63n) {
    const detail = Number(result & 0xffff_ffffn);
    const n = ex.failure_modes_per_input_offset();
    return { offset: Math.floor(detail / n), mode: detail % n };
  }
  return text(ex, Number(result >> 32n), Number(result & 0xffff_ffffn));
}

const contentType = (ex, dir) => text(ex, ex[`${dir}_content_type_ptr`](), ex[`${dir}_content_type_size`]());

test("declares content types", () => {
  assert.equal(contentType(count, "input"), "application/x-ndjson");
  assert.equal(count.output_content_type_ptr, undefined);
  for (const ex of [validate, toArray]) assert.equal(contentType(ex, "input"), "application/x-ndjson");
  assert.equal(contentType(validate, "output"), "application/x-ndjson");
  assert.equal(contentType(toArray, "output"), "application/json");
  assert.equal(contentType(fromArray, "input"), "application/json");
  assert.equal(contentType(fromArray, "output"), "application/x-ndjson");
});

test("ndjson-count counts non-blank lines", () => {
  assert.equal(run(count, ""), "0\n");
  assert.equal(run(count, "\n \t\r\n"), "0\n");
  assert.equal(run(count, '{"a":1}'), "1\n");
  assert.equal(run(count, '{"a":1}\n\n[2]\r\n  3  \n'), "3\n");
  assert.equal(run(count, "1\n".repeat(12345)), "12345\n");
});

test("ndjson-must-be-valid passes valid input through unchanged", () => {
  const input = '{"a":[1,{"b":"c\\n\\u00e9"}]}\n\n  -1.5e+3 \r\ntrue\nnull\n"é"';
  assert.equal(run(validate, input), input);
  assert.equal(run(validate, ""), "");
});

test("ndjson-must-be-valid rejects with byte offsets", () => {
  assert.deepEqual(run(validate, '{"a":1}\n{"a":\n2}\n'), { offset: 13, mode: 0 });
  assert.deepEqual(run(validate, "1 2\n"), { offset: 2, mode: 0 });
  assert.deepEqual(run(validate, "[1,]\n"), { offset: 3, mode: 0 });
  assert.deepEqual(run(validate, "01\n"), { offset: 1, mode: 0 });
  assert.deepEqual(run(validate, '"a\tb"\n'), { offset: 2, mode: 0 });
  assert.deepEqual(run(validate, '"\\x"\n'), { offset: 2, mode: 0 });
  assert.deepEqual(run(validate, "{'a':1}\n"), { offset: 1, mode: 0 });
  assert.deepEqual(run(validate, "tru\n"), { offset: 3, mode: 0 });
  assert.deepEqual(run(validate, "[".repeat(513) + "]".repeat(513)), { offset: 512, mode: 1 });
  assert.equal(run(validate, "[".repeat(512) + "]".repeat(512)), "[".repeat(512) + "]".repeat(512));
  // The instance is reusable after a rejection.
  assert.equal(run(validate, "{}\n"), "{}\n");
});

test("ndjson-to-json-array wraps records and minifies them", () => {
  assert.equal(run(toArray, ""), "[]\n");
  assert.equal(run(toArray, '{ "a" : [1, 2] }\n\n"x y"\r\n3'), '[{"a":[1,2]},"x y",3]\n');
  assert.deepEqual(run(toArray, "1\n{\n"), { offset: 3, mode: 0 });
});

test("json-array-to-ndjson writes one minified element per line", () => {
  assert.equal(run(fromArray, " [ ] "), "");
  assert.equal(run(fromArray, '[\n {\n  "a": [1, {"b": "c d"}]\n },\n 2e-3, true\n]\n'), '{"a":[1,{"b":"c d"}]}\n2e-3\ntrue\n');
  assert.deepEqual(run(fromArray, '{"a":1}'), { offset: 0, mode: 2 });
  assert.deepEqual(run(fromArray, "[1,2"), { offset: 4, mode: 0 });
  assert.deepEqual(run(fromArray, "[1] x"), { offset: 4, mode: 0 });
  assert.deepEqual(run(fromArray, "{x"), { offset: 1, mode: 0 });
});

test("converters round-trip", () => {
  const ndjson = '{"id":1,"tags":["a","b"]}\n{"id":2,"ok":false}\n';
  const array = run(toArray, ndjson);
  assert.deepEqual(JSON.parse(array), [{ id: 1, tags: ["a", "b"] }, { id: 2, ok: false }]);
  assert.equal(run(fromArray, array), ndjson);
});

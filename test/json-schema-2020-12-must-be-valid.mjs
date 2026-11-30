// Contract edges of the JSON Schema validator that the JSON-Schema-Test-Suite
// oracle does not reach: the envelope layout, remote documents, the accepted
// output bytes, and which failures trap instead of rejecting.
// compliance/json-schema-2020-12.comply.wasm covers the keywords themselves.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const WASM = "application/json/json-schema-2020-12-must-be-valid.wasm";
const module = new WebAssembly.Module(await readFile(WASM));
const encoder = new TextEncoder();

// Joins JSON texts into an envelope without reformatting them.
function envelope({ schema, instance, schemas }) {
  const parts = [];
  if (schemas) parts.push(`"schemas":{${Object.entries(schemas).map(([uri, json]) => `${JSON.stringify(uri)}:${json}`).join(",")}}`);
  if (schema !== undefined) parts.push(`"schema":${schema}`);
  if (instance !== undefined) parts.push(`"instance":${instance}`);
  return `{${parts.join(",")}}`;
}

// Returns { accepted, output } or throws on trap.
function validate(text) {
  const input = encoder.encode(text);
  const { exports } = new WebAssembly.Instance(module, {});
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), input.length).set(input);
  const result = BigInt.asUintN(64, exports.render(input.length));
  if (result >> 63n) return { accepted: false };
  const ptr = Number((result >> 32n) & 0x7fffffffn);
  const size = Number(result & 0xffffffffn);
  return { accepted: true, output: Buffer.from(exports.memory.buffer, ptr, size).toString("utf8") };
}

const check = (schema, instance, schemas) => validate(envelope({ schema: JSON.stringify(schema), instance, schemas }));

test("accepted output is the instance bytes unchanged", () => {
  const instance = '{ "b": 1,\n  "a": [1.50, "\\u00e9"] }';
  const r = check({ type: "object" }, instance);
  assert.deepEqual(r, { accepted: true, output: instance });
});

test("a nonconforming instance is rejected, not trapped", () => {
  assert.deepEqual(check({ type: "string" }, "42"), { accepted: false });
  assert.deepEqual(check(false, "null"), { accepted: false });
});

test("envelope keys may come in any order, with whitespace around them", () => {
  const input = ' {\n  "instance" : 3 ,\n  "schema" : {"minimum": 2}\n}\n';
  assert.deepEqual(validate(input), { accepted: true, output: "3" });
  assert.deepEqual(validate('{"instance": 1, "schemas": {}, "schema": {"minimum": 2}}'), { accepted: false });
});

test("schemas supplies a remote document by URI", () => {
  const schema = { $ref: "https://example.com/defs/positive.json" };
  const schemas = { "https://example.com/defs/positive.json": '{"type": "number", "exclusiveMinimum": 0}' };
  assert.equal(check(schema, "5", schemas).accepted, true);
  assert.equal(check(schema, "-5", schemas).accepted, false);
});

test("a urn key and a remote's own $id also resolve", () => {
  const urn = { "urn:example:even": '{"multipleOf": 2}' };
  assert.equal(check({ $ref: "urn:example:even" }, "4", urn).accepted, true);
  assert.equal(check({ $ref: "urn:example:even" }, "3", urn).accepted, false);
  const byId = { "https://elsewhere.example/x.json": '{"$id": "https://example.com/name.json", "type": "string"}' };
  assert.equal(check({ $ref: "https://example.com/name.json" }, '"hi"', byId).accepted, true);
});

test("the 2020-12 meta-schema is built in", () => {
  const meta = { $ref: "https://json-schema.org/draft/2020-12/schema" };
  assert.equal(check(meta, '{"type": "string", "minLength": 1}').accepted, true);
  assert.equal(check(meta, '{"minLength": -1}').accepted, false);
});

test("pattern is ECMA-262 with the u flag and is not anchored", () => {
  assert.equal(check({ pattern: "\\p{L}{2}\\d" }, '"--πx7--"').accepted, true);
  assert.equal(check({ pattern: "^\\d{3}-\\d{4}$" }, '"555-1234"').accepted, true);
  assert.equal(check({ pattern: "^\\d{3}-\\d{4}$" }, '"555-12345"').accepted, false);
  // A Pike VM: no exponential blowup on the classic catastrophic pattern.
  const started = performance.now();
  assert.equal(check({ pattern: "^(a+)+$" }, JSON.stringify("a".repeat(5000) + "!")).accepted, false);
  assert.ok(performance.now() - started < 2000);
});

test("broken inputs and schemas trap rather than look like invalid instances", () => {
  const traps = {
    "empty envelope": "{}",
    "envelope is not an object": "[]",
    "missing instance": '{"schema": {}}',
    "missing schema": '{"instance": 1}',
    "unknown key": '{"schema": {}, "instance": 1, "notes": "hi"}',
    "repeated key": '{"schema": {}, "instance": 1, "instance": 2}',
    "schemas is not an object": '{"schema": {}, "instance": 1, "schemas": []}',
    "trailing bytes": '{"schema": {}, "instance": 1} {}',
    "invalid instance JSON": '{"schema": {}, "instance": {}',
    "invalid schema JSON": '{"schema": {,}, "instance": 1}',
    "unresolvable $ref": envelope({ schema: '{"$ref": "https://nowhere.example/x"}', instance: "1" }),
    "lookahead in pattern": envelope({ schema: '{"pattern": "(?=a)"}', instance: '"a"' }),
    "unknown required vocabulary": envelope({
      schema: '{"$schema": "https://example.com/meta"}',
      instance: "1",
      schemas: { "https://example.com/meta": '{"$vocabulary": {"https://example.com/vocab/custom": true}}' },
    }),
    "infinite $ref loop": envelope({ schema: '{"$ref": "#"}', instance: "1" }),
  };
  for (const [name, input] of Object.entries(traps)) {
    assert.throws(() => validate(input), WebAssembly.RuntimeError, name);
  }
});

test("one instance rejects and then accepts again", () => {
  const { exports } = new WebAssembly.Instance(module, {});
  const run = (text) => {
    const input = encoder.encode(text);
    new Uint8Array(exports.memory.buffer, exports.input_ptr(), input.length).set(input);
    return BigInt.asUintN(64, exports.render(input.length)) >> 63n === 0n;
  };
  const schema = '{"type": "object", "required": ["a"], "properties": {"a": {"pattern": "^x+$"}}}';
  assert.equal(run(envelope({ schema, instance: '{"b": 1}' })), false);
  assert.equal(run(envelope({ schema, instance: '{"a": "y"}' })), false);
  assert.equal(run(envelope({ schema, instance: '{"a": "xx"}' })), true);
});

test("distinct patterns never share a compiled regex", () => {
  // Over 1 MiB apart in the input, where an address-and-length cache key
  // used to collide.
  const pad = "x".repeat(0x100000);
  const schema = `{"properties": {"x": {"pattern": "a"}, "pad": {"const": "${pad}"}, "y": {"pattern": "bb"}}}`;
  assert.equal(validate(envelope({ schema, instance: '{"x": "a", "y": "a"}' })).accepted, false);
  assert.equal(validate(envelope({ schema, instance: '{"x": "a", "y": "bb"}' })).accepted, true);
});

test("an object's repeated key counts its first value", () => {
  assert.equal(check({ const: { a: 1 } }, '{"a": 1, "a": 2}').accepted, true);
  assert.equal(validate(envelope({ schema: '{"const": {"a": 1, "a": 1}}', instance: '{"a": 1, "b": 999}' })).accepted, false);
  assert.equal(check({ uniqueItems: true }, '[{"a": 1, "b": 999}, {"a": 1, "a": 1}]').accepted, true);
  assert.equal(check({ uniqueItems: true }, '[{"a": 1}, {"a": 1, "a": 2}]').accepted, false);
  assert.equal(validate(envelope({ schema: '{"type": "string", "type": "number"}', instance: '"s"' })).accepted, true);
});

test("a $schema may name a meta-schema later in schemas", () => {
  const meta = '{"$vocabulary": {"https://json-schema.org/draft/2020-12/vocab/core": true, "https://json-schema.org/draft/2020-12/vocab/validation": true}}';
  const doc = '{"$schema": "https://ex/m", "minimum": 2}';
  for (const schemas of [{ "https://ex/a": doc, "https://ex/m": meta }, { "https://ex/m": meta, "https://ex/a": doc }]) {
    assert.equal(check({ $ref: "https://ex/a" }, "3", schemas).accepted, true);
    assert.equal(check({ $ref: "https://ex/a" }, "1", schemas).accepted, false);
  }
});

test("$dynamicRef does not use up the arena as it repeats", () => {
  const schema = `{"allOf": [${Array(250000).fill("{}").join(",")}]}`;
  const meta = '{"$ref": "https://json-schema.org/draft/2020-12/schema"}';
  assert.equal(validate(envelope({ schema: meta, instance: schema })).accepted, true);
});

test("$dynamicRef percent-decodes its fragment like $ref", () => {
  // #%61 is #a: the outermost $dynamicAnchor "a" in scope, root's, wins.
  const schema = '{"$id": "https://ex/root", "$ref": "inner", "$defs": {"o": {"$dynamicAnchor": "a", "type": "string"}}}';
  const schemas = { "https://ex/inner": '{"$id": "https://ex/inner", "$dynamicRef": "#%61", "$defs": {"d": {"$dynamicAnchor": "a", "type": "number"}}}' };
  assert.equal(validate(envelope({ schema, instance: '"s"', schemas })).accepted, true);
  assert.equal(validate(envelope({ schema, instance: "1", schemas })).accepted, false);
});

test("numbers with huge exponents trap instead of comparing inexactly", () => {
  assert.equal(validate(envelope({ schema: '{"maximum": 1e999999999}', instance: "1e999999998" })).accepted, true);
  assert.equal(validate(envelope({ schema: '{"maximum": 1e999999998}', instance: "1e999999999" })).accepted, false);
  assert.equal(validate(envelope({ schema: '{"maximum": 1e999999999}', instance: "1e000000000999999999" })).accepted, true);
  for (const [schema, instance] of [
    ['{"maximum": 1e9999999999}', "1e10000000000"],
    ['{"const": 1e1000000000}', "1e10000000000"],
    ['{"multipleOf": 1e10000000000}', "1e9999999999"],
  ]) {
    assert.throws(() => validate(envelope({ schema, instance })), WebAssembly.RuntimeError, schema);
  }
});

test("regex syntax errors and overflowing escapes trap", () => {
  const patterns = [
    "^a{4294967296}$", "^a{4294967297}$", "^a{1,4294967296}$", "^\\u{200041}$", "^\\u{110000}$",
    "a**", "a+*", "a{1}{2}", "^*", "$+", "\\b*", "\\B?", "[\\d-z]", "[a-\\d]",
  ];
  for (const pattern of patterns) {
    assert.throws(() => check({ pattern }, '"A"'), WebAssembly.RuntimeError, pattern);
  }
  assert.equal(check({ pattern: "^\\u{0000041}$" }, '"A"').accepted, true);
  assert.equal(check({ pattern: "^\\uD800\\u{41}$" }, JSON.stringify("\uD800A")).accepted, true);
  assert.equal(check({ pattern: "^(?:^)*a$" }, '"a"').accepted, true);
  assert.equal(check({ pattern: "^[\\d-]+$" }, '"1-2"').accepted, true);
  assert.equal(check({ pattern: "^a*?b+?$" }, '"aab"').accepted, true);
});

test("keyword values the specification forbids trap", () => {
  const traps = [
    [{ multipleOf: 0 }, "0"],
    [{ multipleOf: -2 }, "4"],
    [{ type: "strng" }, '"s"'],
    [{ type: ["string", "nothing"] }, '"s"'],
    [{ uniqueItems: "yes" }, "[1, 1]"],
    [{ $ref: "#/$defs/a/+0" , $defs: { a: [true] } }, "1"],
    [{ $ref: "#/$defs/a/00", $defs: { a: [true] } }, "1"],
    [{ $ref: "#/$defs/a%+1", $defs: { a: true } }, "1"],
    [{ $ref: "#/$defs/a%4", $defs: { a: true } }, "1"],
  ];
  for (const [schema, instance] of traps) {
    assert.throws(() => check(schema, instance), WebAssembly.RuntimeError, JSON.stringify(schema));
  }
  assert.equal(check({ $ref: "#/$defs/a/0", $defs: { a: [{ type: "number" }] } }, "1").accepted, true);
  assert.equal(check({ $ref: "#/$defs/a%62", $defs: { ab: { type: "number" } } }, '"s"').accepted, false);
});

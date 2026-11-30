// Runs the JavaScript that content-recipe-to-browser-javascript.wasm generates against
// real components: UTF-8 and bytes steps, an inputless generator, rejections with failure
// detail, traps, and the input capacity check. Also checks that every catalog row and the
// finder's recipes generate, so the Recipes page's "Copy JavaScript" always works.
import { decodeRenderResult } from "./lib/content-component-host.mjs";
import { outOfBoundsComponent } from "./lib/out-of-bounds-component.mjs";
import { findRankedRecipes, mediaTypeOf } from "../site/_elements/lib/recipe-finder.js";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });
const header = "path,input_encoding,input_mime,input_capacity_bytes,output_encoding,output_mime,output_capacity_bytes";
const FAILURE_MODES = [
  "invalid_csv", "invalid_header", "empty_recipe", "too_many_rows", "row_too_large", "invalid_path",
  "invalid_encoding", "invalid_content_type", "invalid_capacity", "generator_not_first",
  "encoding_mismatch", "content_type_unspecified", "content_type_mismatch",
];

const generator = await WebAssembly.compile(await readFile(join(
  root,
  "text/csv/content-recipe-to-browser-javascript.wasm",
)));

// Returns { javascript } or { offset, mode } for a rejected recipe; throws on trap.
function generate(csv, { exports } = new WebAssembly.Instance(generator, {})) {
  const input = encoder.encode(csv);
  assert.ok(input.length <= exports.input_utf8_cap());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), input.length).set(input);
  const result = decodeRenderResult(exports.render(input.length));
  if (result.failed) {
    const modes = exports.failure_modes_per_input_offset();
    assert.equal(modes, FAILURE_MODES.length);
    return { offset: Math.floor(result.value / modes), mode: FAILURE_MODES[result.value % modes] };
  }
  return { javascript: decoder.decode(new Uint8Array(exports.memory.buffer, result.outputPointer, result.value)) };
}

function recipeCSV(rows) {
  return `${header}\n${rows.map((row) => row.join(",")).join("\n")}\n`;
}

// Imports generated JavaScript with fetch serving files from the repository, or from
// `extraFiles` (path -> bytes) for modules built by the test.
async function importRecipe(rows, extraFiles = {}) {
  const { javascript, mode } = generate(recipeCSV(rows));
  assert.equal(mode, undefined, `recipe rejected: ${mode}`);
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (source) => {
    const path = String(source);
    assert.ok(path.startsWith("/"));
    return new Response(extraFiles[path] ?? await readFile(join(root, path.slice(1))), {
      headers: { "Content-Type": "application/wasm" },
    });
  };
  try {
    return await import(`data:text/javascript;base64,${Buffer.from(javascript).toString("base64")}`);
  } finally {
    globalThis.fetch = originalFetch;
  }
}

const svgToCSS = [
  ["/image/svg+xml/svg-to-data-uri.wasm", "utf8", "image/svg+xml", 20473, "utf8", "text/uri-list", 61440],
  ["/text/uri-list/data-uri-to-css-url.wasm", "utf8", "text/uri-list", 20477, "utf8", "text/plain", 61440],
];

test("a UTF-8 recipe takes and returns strings", async () => {
  const recipe = await importRecipe(svgToCSS);
  assert.equal(
    recipe.render('<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg>'),
    'url("data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%3E%3Cpath%20d=%22M0%200%22/%3E%3C/svg%3E")',
  );
  assert.equal(recipe.inputContentType, "image/svg+xml");
  assert.equal(recipe.outputContentType, "text/plain");
  assert.throws(() => recipe.render(encoder.encode("<svg/>")), TypeError);
  assert.throws(() => recipe.render("\ud800"), /^TypeError: step 1 \/image\/svg\+xml\/svg-to-data-uri\.wasm expected UTF-8 input/);
});

test("a bytes recipe takes and returns Uint8Array", async () => {
  const recipe = await importRecipe([
    ["/bytes/gzip-compress.wasm", "bytes", "", 16777216, "bytes", "application/gzip", 16777216],
    ["/bytes/gzip-decompress.wasm", "bytes", "application/gzip", 16777216, "bytes", "", 67108864],
  ]);
  const input = encoder.encode("hello hello hello\n".repeat(50));
  const output = recipe.render(input);
  assert.ok(output instanceof Uint8Array);
  assert.deepEqual(output, input);
  assert.equal(recipe.inputContentType, null);
  assert.equal(recipe.outputContentType, "application/gzip");
  assert.throws(() => recipe.render("text"), TypeError);
});

test("an inputless generator starts a recipe", async () => {
  const generatorPath = "/image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm";
  const ktx2 = "image/ktx2;vkFormat=R32G32B32A32_SFLOAT;colorPrimaries=DISPLAYP3;transferFunction=LINEAR";
  const recipe = await importRecipe([
    [generatorPath, "", "", "", "bytes", ktx2, 1048576],
    ["/bytes/bytes-to-sha256.wasm", "bytes", "", 1048576, "bytes", "", 32],
  ]);
  assert.equal(recipe.render.length, 0);
  assert.equal(recipe.inputContentType, null);
  assert.equal(recipe.outputContentType, ktx2);

  const { exports } = new WebAssembly.Instance(new WebAssembly.Module(await readFile(join(root, generatorPath.slice(1)))), {});
  const direct = decodeRenderResult(exports.render(0));
  const image = new Uint8Array(exports.memory.buffer, direct.outputPointer, direct.value);
  const expected = createHash("sha256").update(image).digest();
  const digest = Buffer.from(recipe.render());
  assert.ok(digest.equals(expected) || digest.toString() === expected.toString("hex"));
});

test("a rejection names the step and any reported offset, and the instance stays usable", async () => {
  const luhn = await importRecipe([["/text/luhn.wasm", "utf8", "", 4096, "utf8", "", 4096]]);
  assert.throws(() => luhn.render("12a4"), { message: "step 1 /text/luhn.wasm rejected input at input offset 2" });
  assert.equal(luhn.render("79927398713"), "79927398713");

  // gzip-decompress reports no failure detail, so the message has no offset.
  const recipe = await importRecipe([
    ["/bytes/gzip-decompress.wasm", "bytes", "application/gzip", 16777216, "bytes", "", 67108864],
  ]);
  assert.throws(() => recipe.render(encoder.encode("not gzip")), { message: "step 1 /bytes/gzip-decompress.wasm rejected input" });
  const compressed = new Uint8Array([
    0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0xcb, 0x48, 0xcd, 0xc9, 0xc9, 0x07,
    0x00, 0x86, 0xa6, 0x10, 0x36, 0x05, 0x00, 0x00, 0x00,
  ]);
  assert.equal(decoder.decode(recipe.render(compressed)), "hello");
});

test("a trapped step is replaced with a fresh instance", async () => {
  const recipe = await importRecipe([
    ["/application/json/json-schema-2020-12-must-be-valid.wasm", "bytes", "application/json", 4194304, "utf8", "application/json", 4194304],
  ]);
  const envelope = (schema, instance) => encoder.encode(`{"schema":${schema},"instance":${instance}}`);
  assert.throws(
    () => recipe.render(envelope('{"type":"strng"}', "1")),
    /^Error: step 1 \/application\/json\/json-schema-2020-12-must-be-valid\.wasm trapped: /,
  );
  assert.equal(recipe.render(envelope('{"type":"number"}', "1")), "1");
  assert.throws(() => recipe.render(envelope('{"type":"string"}', "1")), /rejected input$/);
});

test("an output pointer outside the step's memory is refused and the instance replaced", async () => {
  const path = "/test/out-of-bounds.wasm";
  const recipe = await importRecipe([[path, "bytes", "", 1024, "bytes", "", 1024]], { [path]: outOfBoundsComponent() });
  for (let call = 0; call < 2; call += 1) {
    assert.throws(() => recipe.render(new Uint8Array(1)), {
      name: "RangeError",
      message: `step 1 ${path} returned an invalid output length`,
    });
  }
});

test("input beyond a step's capacity is refused with the host message", async () => {
  const recipe = await importRecipe([
    ["/text/markdown/markdown-basic.wasm", "utf8", "text/markdown", 1048576, "utf8", "text/html", 2097152],
  ]);
  assert.throws(
    () => recipe.render("a".repeat(1048577)),
    { name: "RangeError", message: "step 1 /text/markdown/markdown-basic.wasm input is too large (1048577 bytes > 1048576 bytes input capacity)" },
  );
  assert.match(recipe.render("# Hi"), /<h1>Hi<\/h1>/);
});

test("an invalid recipe is a rejection with an offset and mode, not a trap", () => {
  const rows = [
    ["/one.wasm", "utf8", "text/markdown", 10, "utf8", "text/html", 20],
    ["/two.wasm", "utf8", "text/plain", 20, "utf8", "text/html", 30],
  ];
  const csv = recipeCSV(rows);
  assert.deepEqual(generate(csv), { offset: csv.indexOf("text/plain"), mode: "content_type_mismatch" });
  assert.deepEqual(generate(recipeCSV([rows[0], ["/gen.wasm", "", "", "", "utf8", "", 1]])).mode, "generator_not_first");
  assert.deepEqual(generate(recipeCSV([
    ["/a.wasm", "utf8", "", 10, "bytes", "", 20],
    ["/b.wasm", "utf8", "", 20, "utf8", "", 30],
  ])).mode, "encoding_mismatch");
  assert.deepEqual(generate(`${header}\n`).mode, "empty_recipe");
  assert.deepEqual(generate(recipeCSV([
    ["/a.wasm", "bytes", "multipart/form-data;boundary=uuid-12345678-0000-0000-0000-000000000000", 10, "bytes", "", 20],
  ])).mode, "invalid_content_type");
});

test("the generator rejects and then generates on the same instance", () => {
  const instance = new WebAssembly.Instance(generator, {});
  assert.equal(generate(`${header}\n`, instance).mode, "empty_recipe");
  assert.equal(generate("nonsense\n", instance).mode, "invalid_csv");
  const { javascript } = generate(recipeCSV(svgToCSS), instance);
  assert.match(javascript, /export function render\(text\)/);
  assert.equal(instance.exports.output_utf8_cap(), 917504);
});

test("every catalog component generates as a one-step recipe", async () => {
  const lines = (await readFile(join(root, "site/data/component-catalog.csv"), "utf8")).trimEnd().split("\n");
  assert.equal(lines[0], header);
  for (const line of lines.slice(1)) {
    const result = generate(`${header}\n${line}\n`);
    assert.equal(result.mode, undefined, `${line}: ${result.mode}`);
    assert.match(result.javascript, /export function render\(/);
  }
});

test("the finder's recipes generate with their full content types", async () => {
  const lines = (await readFile(join(root, "site/data/component-catalog.csv"), "utf8")).trimEnd().split("\n").slice(1);
  const catalog = lines.map((line) => {
    const [path, inputEncoding, inputContentType, inputCapacity, outputEncoding, outputContentType, outputCapacity] = line.split(",");
    return {
      path, inputEncoding, inputContentType, inputCapacity, outputEncoding, outputContentType, outputCapacity,
      inputMime: mediaTypeOf(inputContentType), outputMime: mediaTypeOf(outputContentType),
    };
  });
  const pairs = [
    ["text/markdown", "text/html"],
    ["image/png", "image/webp"],
    ["image/bmp", "image/x-icon"],
    ["image/svg+xml", "text/plain"],
    ["application/zip", "application/x-tar"],
    ["multipart/related", "image/png"],
  ];
  let checked = 0;
  for (const [from, to] of pairs) {
    for (const recipe of findRankedRecipes(catalog, from, to).slice(0, 5)) {
      const csv = recipeCSV(recipe.map((step) => [
        step.path, step.inputEncoding, step.inputContentType, step.inputCapacity,
        step.outputEncoding, step.outputContentType, step.outputCapacity,
      ]));
      assert.equal(generate(csv).mode, undefined, `${from} -> ${to}: ${recipe.map((step) => step.path).join(" ")}`);
      checked += 1;
    }
  }
  assert.ok(checked >= pairs.length);
});

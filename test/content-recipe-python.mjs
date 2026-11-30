// Runs the Python that content-recipe-to-python.wasm generates against real components
// with Wasmtime: UTF-8 and bytes steps, an inputless generator, rejections with failure
// detail, traps, the input and output checks, and the stdin/stdout program. Also checks
// that every catalog row and the finder's recipes generate, and that Python compiles
// them. Set QIP_TEST_PYTHON to an interpreter that has the wasmtime package; the
// end-to-end tests are skipped when it can't import wasmtime, and the compile check when
// there is no Python at all.
import { decodeRenderResult } from "./lib/content-component-host.mjs";
import { outOfBoundsComponent } from "./lib/out-of-bounds-component.mjs";
import { findRankedRecipes, mediaTypeOf } from "../site/_elements/lib/recipe-finder.js";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test, { after } from "node:test";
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

const generator = await WebAssembly.compile(await readFile(join(root, "text/csv/content-recipe-to-python.wasm")));

const python = process.env.QIP_TEST_PYTHON ?? "python3";
const probe = spawnSync(python, ["-I", "-c", "import wasmtime"], { encoding: "utf8" });
const skip = probe.status === 0 ? false : `${python} cannot import wasmtime; set QIP_TEST_PYTHON`;
const hasPython = spawnSync(python, ["-I", "-c", ""]).status === 0;

const work = await mkdtemp(join(tmpdir(), "qip-recipe-python-"));
after(() => rm(work, { recursive: true, force: true }));
let scripts = 0;

// Returns { python } or { offset, mode } for a rejected recipe; throws on trap.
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
  return { python: decoder.decode(new Uint8Array(exports.memory.buffer, result.outputPointer, result.value)) };
}

function recipeCSV(rows) {
  return `${header}\n${rows.map((row) => row.join(",")).join("\n")}\n`;
}

// Writes the generated script and returns its path. Components load from the
// repository, or from a fresh directory holding `files` (path -> bytes).
async function writeRecipe(rows, files) {
  const { python: source, mode } = generate(recipeCSV(rows));
  assert.equal(mode, undefined, `recipe rejected: ${mode}`);
  const dir = join(work, String(scripts += 1));
  await mkdir(dir);
  const path = join(dir, "recipe.py");
  await writeFile(path, source);
  let componentRoot = root;
  if (files) {
    componentRoot = join(dir, "components");
    for (const [file, bytes] of Object.entries(files)) {
      await mkdir(dirname(join(componentRoot, file)), { recursive: true });
      await writeFile(join(componentRoot, file), bytes);
    }
  }
  return { path, env: { ...process.env, QIP_COMPONENT_ROOT: componentRoot } };
}

// Imports the recipe as `recipe`, runs `code`, and returns what it prints as JSON.
// `check(name, call)` records a call's result or its exception type and message.
async function runPython(rows, code, files) {
  const { path, env } = await writeRecipe(rows, files);
  const driver = `
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("recipe", sys.argv[1])
recipe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(recipe)
results = {}
def check(name, call):
    try:
        value = call()
        results[name] = {"value": value.hex() if isinstance(value, bytes) else value}
    except Exception as error:
        results[name] = {"error": type(error).__name__, "message": str(error)}
${code}
print(json.dumps(results))
`;
  const result = spawnSync(python, ["-I", "-c", driver, path], { env, encoding: "utf8", maxBuffer: 16 << 20 });
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

const svgToCSS = [
  ["/image/svg+xml/svg-to-data-uri.wasm", "utf8", "image/svg+xml", 20473, "utf8", "text/uri-list", 61440],
  ["/text/uri-list/data-uri-to-css-url.wasm", "utf8", "text/uri-list", 20477, "utf8", "text/plain", 61440],
];
const gzipRoundTrip = [
  ["/bytes/gzip-compress.wasm", "bytes", "", 16777216, "bytes", "application/gzip", 16777216],
  ["/bytes/gzip-decompress.wasm", "bytes", "application/gzip", 16777216, "bytes", "", 67108864],
];

test("a UTF-8 recipe takes and returns str", { skip }, async () => {
  const results = await runPython(svgToCSS, `
check("css", lambda: recipe.render('<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0"/></svg>'))
check("types", lambda: [recipe.INPUT_CONTENT_TYPE, recipe.OUTPUT_CONTENT_TYPE])
check("bytes", lambda: recipe.render(b"<svg/>"))
check("surrogate", lambda: recipe.render("\\ud800"))
`);
  assert.deepEqual(results.css, {
    value: 'url("data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%3E%3Cpath%20d=%22M0%200%22/%3E%3C/svg%3E")',
  });
  assert.deepEqual(results.types, { value: ["image/svg+xml", "text/plain"] });
  assert.equal(results.bytes.error, "TypeError");
  assert.deepEqual(results.surrogate, {
    error: "ValueError",
    message: "step 1 /image/svg+xml/svg-to-data-uri.wasm expected UTF-8 input, got a string with an unpaired surrogate",
  });
});

test("a bytes recipe takes and returns bytes", { skip }, async () => {
  const input = "hello hello hello\n".repeat(50);
  const results = await runPython(gzipRoundTrip, `
check("round_trip", lambda: recipe.render(${JSON.stringify(input)}.encode()))
check("bytearray", lambda: recipe.render(bytearray(b"abc")))
check("types", lambda: [recipe.INPUT_CONTENT_TYPE, recipe.OUTPUT_CONTENT_TYPE])
check("str", lambda: recipe.render("text"))
`);
  assert.deepEqual(results.round_trip, { value: Buffer.from(input).toString("hex") });
  assert.deepEqual(results.bytearray, { value: "616263" });
  assert.deepEqual(results.types, { value: [null, "application/gzip"] });
  assert.equal(results.str.error, "TypeError");
});

test("an inputless generator starts a recipe", { skip }, async () => {
  const generatorPath = "/image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm";
  const ktx2 = "image/ktx2;vkFormat=R32G32B32A32_SFLOAT;colorPrimaries=DISPLAYP3;transferFunction=LINEAR";
  const results = await runPython([
    [generatorPath, "", "", "", "bytes", ktx2, 1048576],
    ["/bytes/bytes-to-sha256.wasm", "bytes", "", 1048576, "bytes", "", 32],
  ], `
import inspect
check("parameters", lambda: len(inspect.signature(recipe.render).parameters))
check("digest", recipe.render)
check("types", lambda: [recipe.INPUT_CONTENT_TYPE, recipe.OUTPUT_CONTENT_TYPE])
`);
  assert.deepEqual(results.parameters, { value: 0 });
  assert.deepEqual(results.types, { value: [null, ktx2] });

  // Same digest the browser recipe test accepts: raw or hex, depending on the component.
  const { exports } = new WebAssembly.Instance(new WebAssembly.Module(await readFile(join(root, generatorPath.slice(1)))), {});
  const direct = decodeRenderResult(exports.render(0));
  const image = new Uint8Array(exports.memory.buffer, direct.outputPointer, direct.value);
  const { createHash } = await import("node:crypto");
  const expected = createHash("sha256").update(image).digest();
  const digest = Buffer.from(results.digest.value, "hex");
  assert.ok(digest.equals(expected) || digest.toString() === expected.toString("hex"));
});

test("a rejection names the step and any reported offset, and the instance stays usable", { skip }, async () => {
  const luhn = await runPython([["/text/luhn.wasm", "utf8", "", 4096, "utf8", "", 4096]], `
check("bad", lambda: recipe.render("12a4"))
check("good", lambda: recipe.render("79927398713"))
`);
  assert.deepEqual(luhn.bad, { error: "RecipeError", message: "step 1 /text/luhn.wasm rejected input at input offset 2" });
  assert.deepEqual(luhn.good, { value: "79927398713" });

  // gzip-decompress reports no failure detail, so the message has no offset.
  const gzip = await runPython([gzipRoundTrip[1]], `
check("bad", lambda: recipe.render(b"not gzip"))
check("good", lambda: recipe.render(bytes.fromhex("1f8b08000000000000 03cb48cdc9c90700 86a6103605000000".replace(" ", ""))))
`);
  assert.deepEqual(gzip.bad, { error: "RecipeError", message: "step 1 /bytes/gzip-decompress.wasm rejected input" });
  assert.deepEqual(gzip.good, { value: Buffer.from("hello").toString("hex") });
});

test("a trapped step is replaced with a fresh instance", { skip }, async () => {
  const results = await runPython([
    ["/application/json/json-schema-2020-12-must-be-valid.wasm", "bytes", "application/json", 4194304, "utf8", "application/json", 4194304],
  ], `
envelope = lambda schema, instance: f'{{"schema":{schema},"instance":{instance}}}'.encode()
check("trap", lambda: recipe.render(envelope('{"type":"strng"}', "1")))
try:
    recipe.render(envelope('{"type":"strng"}', "1"))
except recipe.RecipeError as error:
    results["cause"] = {"value": type(error.__cause__).__name__}
check("valid", lambda: recipe.render(envelope('{"type":"number"}', "1")))
check("invalid", lambda: recipe.render(envelope('{"type":"string"}', "1")))
`);
  assert.equal(results.trap.error, "RecipeError");
  assert.match(results.trap.message, /^step 1 \/application\/json\/json-schema-2020-12-must-be-valid\.wasm trapped: /);
  assert.deepEqual(results.cause, { value: "Trap" });
  assert.deepEqual(results.valid, { value: "1" });
  assert.match(results.invalid.message, /rejected input$/);
});

test("an output pointer outside the step's memory is refused and the instance replaced", { skip }, async () => {
  const path = "/test/out-of-bounds.wasm";
  const results = await runPython([[path, "bytes", "", 1024, "bytes", "", 1024]], `
check("first", lambda: recipe.render(b"\\x00"))
check("second", lambda: recipe.render(b"\\x00"))
`, { [path]: outOfBoundsComponent() });
  const expected = { error: "RecipeError", message: `step 1 ${path} returned an invalid output length` };
  assert.deepEqual(results.first, expected);
  assert.deepEqual(results.second, expected);
});

test("input beyond a step's capacity is refused with the host message", { skip }, async () => {
  const results = await runPython([
    ["/text/markdown/markdown-basic.wasm", "utf8", "text/markdown", 1048576, "utf8", "text/html", 2097152],
  ], `
check("large", lambda: recipe.render("a" * 1048577))
check("small", lambda: recipe.render("# Hi"))
`);
  assert.deepEqual(results.large, {
    error: "ValueError",
    message: "step 1 /text/markdown/markdown-basic.wasm input is too large (1048577 bytes > 1048576 bytes input capacity)",
  });
  assert.match(results.small.value, /<h1>Hi<\/h1>/);
});

test("run as a program, the recipe pipes stdin to stdout and exits non-zero on failure", { skip }, async () => {
  const { path, env } = await writeRecipe([["/text/markdown/markdown-basic.wasm", "utf8", "text/markdown", 1048576, "utf8", "text/html", 2097152]]);
  const ok = spawnSync(python, ["-I", path], { env, input: "# Hi\n", encoding: "utf8" });
  assert.equal(ok.status, 0, ok.stderr);
  assert.match(ok.stdout, /<h1>Hi<\/h1>/);

  const luhn = await writeRecipe([["/text/luhn.wasm", "utf8", "", 4096, "utf8", "", 4096]]);
  const bad = spawnSync(python, ["-I", luhn.path], { env: luhn.env, input: "12a4", encoding: "utf8" });
  assert.equal(bad.status, 1);
  assert.equal(bad.stdout, "");
  assert.equal(bad.stderr.trim(), "step 1 /text/luhn.wasm rejected input at input offset 2");

  const invalid = spawnSync(python, ["-I", path], { env, input: Buffer.from([0x23, 0x20, 0xff]) });
  assert.equal(invalid.status, 1);
  assert.equal(invalid.stderr.toString().trim(),
    "step 1 /text/markdown/markdown-basic.wasm expected UTF-8 input, got invalid UTF-8 at input offset 2");

  const input = Buffer.from("hello hello hello\n".repeat(50));
  const gzip = await writeRecipe(gzipRoundTrip);
  const roundTrip = spawnSync(python, ["-I", gzip.path], { env: gzip.env, input });
  assert.equal(roundTrip.status, 0, roundTrip.stderr.toString());
  assert.ok(roundTrip.stdout.equals(input));
});

test("run as a program, an inputless generator writes its output", { skip }, async () => {
  const generatorPath = "/image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm";
  const { path, env } = await writeRecipe([[generatorPath, "", "", "", "bytes", "", 1048576]]);
  const run = spawnSync(python, ["-I", path], { env, input: "", maxBuffer: 16 << 20 });
  assert.equal(run.status, 0, run.stderr.toString());
  assert.deepEqual([...run.stdout.subarray(0, 4)], [0xab, 0x4b, 0x54, 0x58]); // «KTX
});

test("a component path without a leading slash loads from a directory", { skip }, async () => {
  const results = await runPython([["text/luhn.wasm", "utf8", "", 4096, "utf8", "", 4096]], `
check("good", lambda: recipe.render("79927398713"))
`);
  assert.deepEqual(results.good, { value: "79927398713" });
});

test("components load from qip.dev by default, joining paths with one slash", async () => {
  for (const path of ["/text/luhn.wasm", "text/luhn.wasm"]) {
    const { python: source } = generate(recipeCSV([[path, "utf8", "", 4096, "utf8", "", 4096]]));
    assert.match(source, /os\.environ\.get\("QIP_COMPONENT_ROOT"\) or "https:\/\/qip\.dev"/);
    assert.match(source, /f"\{root\.rstrip\('\/'\)\}\/\{path\.lstrip\('\/'\)\}"/);
  }
});

test("an invalid recipe is a rejection with an offset and mode, not a trap", () => {
  const rows = [
    ["/one.wasm", "utf8", "text/markdown", 10, "utf8", "text/html", 20],
    ["/two.wasm", "utf8", "text/plain", 20, "utf8", "text/html", 30],
  ];
  const csv = recipeCSV(rows);
  assert.deepEqual(generate(csv), { offset: csv.indexOf("text/plain"), mode: "content_type_mismatch" });
  assert.equal(generate(recipeCSV([rows[0], ["/gen.wasm", "", "", "", "utf8", "", 1]])).mode, "generator_not_first");
  assert.equal(generate(`${header}\n`).mode, "empty_recipe");
});

test("the generator rejects and then generates on the same instance", () => {
  const instance = new WebAssembly.Instance(generator, {});
  assert.equal(generate(`${header}\n`, instance).mode, "empty_recipe");
  assert.equal(generate("nonsense\n", instance).mode, "invalid_csv");
  assert.match(generate(recipeCSV(svgToCSS), instance).python, /^def render\(text\):$/m);
});

// Writes each script so Python can compile them together, when there is a Python.
async function compileAll(t, sources) {
  if (!hasPython) return t.diagnostic(`${python} not found; skipped compiling the generated scripts`);
  const files = [];
  for (const [index, source] of sources.entries()) {
    const file = join(work, `compile-${scripts += 1}-${index}.py`);
    await writeFile(file, source);
    files.push(file);
  }
  const compile = "import sys\nfor f in sys.argv[1:]:\n    with open(f, encoding='utf-8') as file: compile(file.read(), f, 'exec')";
  const compiled = spawnSync(python, ["-I", "-c", compile, ...files], { encoding: "utf8" });
  assert.equal(compiled.status, 0, compiled.stderr);
}

async function catalogLines() {
  const lines = (await readFile(join(root, "site/data/component-catalog.csv"), "utf8")).trimEnd().split("\n");
  assert.equal(lines[0], header);
  return lines.slice(1);
}

test("every catalog component generates a script Python can compile", async (t) => {
  const scripts = [];
  for (const line of await catalogLines()) {
    const result = generate(`${header}\n${line}\n`);
    assert.equal(result.mode, undefined, `${line}: ${result.mode}`);
    scripts.push(result.python);
  }
  await compileAll(t, scripts);
});

test("the finder's recipes generate scripts Python can compile", async (t) => {
  const catalog = (await catalogLines()).map((line) => {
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
  const scripts = [];
  for (const [from, to] of pairs) {
    for (const recipe of findRankedRecipes(catalog, from, to).slice(0, 5)) {
      const result = generate(recipeCSV(recipe.map((step) => [
        step.path, step.inputEncoding, step.inputContentType, step.inputCapacity,
        step.outputEncoding, step.outputContentType, step.outputCapacity,
      ])));
      assert.equal(result.mode, undefined, `${from} -> ${to}: ${recipe.map((step) => step.path).join(" ")}`);
      scripts.push(result.python);
    }
  }
  assert.ok(scripts.length >= pairs.length);
  await compileAll(t, scripts);
});

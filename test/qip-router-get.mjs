import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";

import { createQIPRouter } from "../npm/qip-router/qip-router.mjs";
import { buildSiteMultipart, collectSiteFiles } from "../tools/site-to-multipart.mjs";
import { ContentComponentHost } from "./lib/content-component-host.mjs";

const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const encoder = new TextEncoder();
const decoder = new TextDecoder();

const MODE = {
  invalidRequest: 0,
  invalidSite: 1,
  httpError: 2,
  recipeFailed: 3,
  budgetExhausted: 4,
  tooLarge: 5,
  invalidHtml: 6,
};

function multipart(parts) {
  const chunks = [];
  const offsets = {};
  let length = 0;
  for (const [name, body] of parts) {
    const head = Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n`);
    chunks.push(head);
    length += head.length;
    offsets[name] = length;
    const bytes = Buffer.from(body);
    chunks.push(bytes, Buffer.from("\r\n"));
    length += bytes.length + 2;
  }
  chunks.push(Buffer.from(`--${boundary}--\r\n`));
  return { bytes: Buffer.concat(chunks), offsets };
}

/** Builds a site multipart body by hand. Parts are `[name, body]` or
 * `[name, body, extraHeaders]`, with names taken literally. Returns the body,
 * each part's offset (its boundary line) and each part body's offset. A
 * repeated name's second offset is keyed `${name}#2`. */
function siteMultipart(parts, siteBoundary = "site-boundary") {
  const chunks = [];
  const offsets = {};
  const bodyOffsets = {};
  let length = 0;
  for (const [name, body, extra = ""] of parts) {
    const head = Buffer.from(`--${siteBoundary}\r\nContent-Disposition: form-data; name="${name}"\r\n${extra}\r\n`);
    const key = name in offsets ? `${name}#2` : name;
    offsets[key] = length;
    bodyOffsets[key] = length + head.length;
    const bytes = Buffer.from(body);
    chunks.push(head, bytes, Buffer.from("\r\n"));
    length += head.length + bytes.length + 2;
  }
  chunks.push(Buffer.from(`--${siteBoundary}--\r\n`));
  return { bytes: Buffer.concat(chunks), offsets, bodyOffsets };
}

/** Builds a site from `{ path, body }` entries, naming each part `/${path}`.
 * Offsets are keyed by `path`. */
function site(entries) {
  const built = siteMultipart(entries.map(({ path, body }) => [`/${path}`, body]));
  const strip = (map) => Object.fromEntries(Object.entries(map).map(([name, offset]) => [name.slice(1), offset]));
  return { bytes: built.bytes, offsets: strip(built.offsets), bodyOffsets: strip(built.bodyOffsets) };
}

async function writeSite(root, files) {
  for (const [path, body] of Object.entries(files)) {
    const filePath = join(root, path);
    await mkdir(dirname(filePath), { recursive: true });
    await writeFile(filePath, body);
  }
}

const host = new ContentComponentHost(await readFile("application/wasm/qip-router-get-body.wasm"), { label: "qip-router-get-body" });
const responseHost = new ContentComponentHost(await readFile("application/wasm/qip-router-get.wasm"), { label: "qip-router-get" });

// Serves the same site entries from a directory with the Node router. Returns
// the response, or { error } when the router throws, which is how it rejects
// a page whose server-rendered block fails.
async function nodeGet(entries, path) {
  const root = await mkdtemp(join(tmpdir(), "qip-router-get-node-"));
  try {
    await writeSite(root, Object.fromEntries(entries.map(({ path: file, body }) => [file, body])));
    const nodeRouter = await createQIPRouter({ contentRoot: root });
    return await nodeRouter.get(path);
  } catch (error) {
    return { error };
  } finally {
    await rm(root, { recursive: true, force: true });
  }
}

// Asserts the Node router gives the same body as qip-router-get-body, or rejects
// where it rejected.
async function assertNodeMatches(entries, path, result, label = path) {
  const response = await nodeGet(entries, path);
  if (result.status === "rejected") {
    assert.ok(response.error || response.status >= 400, `${label}: Node router should reject, rendered ${response.body && decoder.decode(response.body)}`);
    return response.error;
  }
  assert.equal(response.error, undefined, `${label}: ${response.error?.message}`);
  assert.deepEqual(Buffer.from(response.body), Buffer.from(result.output), `${label}: Node router body`);
}

/** Runs qip-router-get-body: the body alone, rejecting statuses of 400 or more. */
function get(siteBytes, path, uniforms = {}) {
  const request = multipart([["site", siteBytes], [":path", path]]);
  const result = host.run(request.bytes, { uniforms: { instruction_budget: 1_000_000_000, ...uniforms } });
  return { result, request };
}

/** Runs qip-router-get: the whole HTTP response, for every status. */
function getResponse(siteBytes, path, uniforms = {}) {
  const request = multipart([["site", siteBytes], [":path", path]]);
  const result = responseHost.run(request.bytes, { uniforms: { instruction_budget: 1_000_000_000, ...uniforms } });
  return { result, request };
}

function parseResponse(bytes) {
  const buffer = Buffer.from(bytes);
  const split = buffer.indexOf("\r\n\r\n");
  const lines = buffer.subarray(0, split).toString("latin1").split("\r\n");
  const headers = new Map();
  for (const line of lines.slice(1)) {
    const colon = line.indexOf(":");
    headers.set(line.slice(0, colon).toLowerCase(), line.slice(colon + 1).trim());
  }
  return { status: Number(lines[0].split(" ")[1]), headers, body: buffer.subarray(split + 4) };
}

const longName = `docs/${"a".repeat(120)}.md`;
const recipes = {
  "_recipes/text/markdown/10-markdown-basic.wasm": "site/_recipes/text/markdown/10-markdown-basic.wasm",
  "_recipes/text/markdown/80-html-page-wrap.wasm": "site/_recipes/text/markdown/80-html-page-wrap.wasm",
  "_recipes/application/warc/05-text-uri-list-to-redirect.wasm": "site/_recipes/application/warc/05-text-uri-list-to-redirect.wasm",
  "_recipes/application/warc/20-apply-main-layout.wasm": "site/_recipes/application/warc/20-apply-main-layout.wasm",
  "_recipes/application/warc/99-add-custom-element-scripts.wasm": "site/_recipes/application/warc/99-add-custom-element-scripts.wasm",
  "_recipes/text/plain/10-float-simd.wasm": "test/fixtures/qip-router-get-float-simd.wasm",
  "_components/text/rgb-to-hex.wasm": "text/rgb-to-hex.wasm",
};
const files = {
  "index.md": "# Home\n\nWelcome to the [docs](/docs).\n",
  "docs/index.md": "# Docs\n\n<qip-main-layout>\n<nav class=\"docs-sidebar\"><a href=\"/docs/router\">Router</a></nav>\n<article><slot></slot></article>\n</qip-main-layout>\n",
  "docs/router.md": "# Router\n\n![Logo](../images/logo.png)\n\n<copy-code></copy-code>\n",
  [longName]: "# Long\n\nA page with a name longer than a tar header holds.\n",
  "start.uri": "# Where to start\n/docs/router\n",
  "images/logo.png": Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]),
  "styles.css": "main { margin: 0 auto; }\n",
  "page.html": "<!doctype html><html><head><link rel=\"stylesheet preload\" href=\"/styles.css\"></head>" +
    "<body><main><p>Hi</p><img src=\"images/logo.png?v=1\"><img src=\"https://example.com/x.png\"></main></body></html>\n",
  "data.txt": Buffer.from(Array.from({ length: 64 }, (_, index) => (index * 4 + 1) & 255)),
  "CNAME": "example.com\n",
  "_elements/copy-code.js": "customElements.define(\"copy-code\", class extends HTMLElement {});\n",
  "_elements/lib/dom.js": "export const ready = true;\n",
  "_recipes/text/markdown/README.txt": "Not a recipe.\n",
  "_recipes/text/markdown/-50-disabled.wasm": "not wasm",
};
for (const [path, source] of Object.entries(recipes)) files[path] = await readFile(source);

const fixtureRoot = await mkdtemp(join(tmpdir(), "qip-router-get-"));
await writeSite(fixtureRoot, files);
const fixtureSite = site(Object.entries(files).map(([path, body]) => ({ path, body }))).bytes;
const router = await createQIPRouter({ contentRoot: fixtureRoot });

test.after(async () => {
  await rm(fixtureRoot, { recursive: true, force: true });
});

test("matches the Node router's get for every kind of route", async () => {
  const paths = [
    "/",
    "/docs",
    "/docs/",
    "/docs/router",
    "/docs/router.md",
    "/docs/./router",
    "/docs/../docs/router?x=1#top",
    `/${longName.slice(0, -3)}`,
    "/start",
    "/start.uri",
    "/images/logo.png",
    "/styles.css",
    "/page",
    "/page.html",
    "/data.txt",
    "/elements/copy-code.js",
    "/elements/lib/dom.js",
    "/text/rgb-to-hex.wasm",
    "/index",
    "/missing",
    "/CNAME",
    "/_recipes/text/markdown/10-markdown-basic.wasm",
    "/a%20b",
    "/%zz",
  ];
  for (const path of paths) {
    const want = await router.get(path);
    const { result } = getResponse(fixtureSite, path);
    assert.equal(result.status, "accepted", `${path}: ${JSON.stringify(result)}`);
    const got = parseResponse(result.output);
    assert.equal(got.status, want.status, `${path} status`);
    assert.equal(got.headers.get("content-type"), want.headers.get("content-type") ?? undefined, `${path} content type`);
    assert.equal(got.headers.get("location"), want.headers.get("location") ?? undefined, `${path} location`);
    assert.equal(decoder.decode(got.body), decoder.decode(want.body), `${path} body`);
    assert.deepEqual(got.body, Buffer.from(want.body), `${path} body bytes`);
  }
});

test("qip-router-get-body writes only the body, and rejects error statuses", async () => {
  const want = await router.get("/docs/router");
  const page = get(fixtureSite, "/docs/router");
  assert.equal(page.result.status, "accepted");
  assert.deepEqual(Buffer.from(page.result.output), Buffer.from(want.body));
  // The application/warc layer ran: it added the element script.
  assert.match(decoder.decode(page.result.output), /\/elements\/copy-code\.js/);

  const missing = get(fixtureSite, "/missing");
  assert.equal(missing.result.status, "rejected");
  assert.equal(missing.result.failureMode, MODE.httpError);
  assert.equal(missing.result.inputOffset, missing.request.offsets[":path"]);

  const bad = get(fixtureSite, "/%zz");
  assert.equal(bad.result.status, "rejected");
  assert.equal(bad.result.failureMode, MODE.httpError);

  // A redirect has an empty body.
  const redirect = get(fixtureSite, "/docs/");
  assert.equal(redirect.result.status, "accepted");
  assert.equal(redirect.result.output.length, 0);
});

test("qip-router-get returns every status as a message/http response, with the body qip-router-get-body writes", () => {
  for (const [path, status] of [["/docs/router", 200], ["/docs/", 308], ["/%zz", 400], ["/missing", 404]]) {
    const { result } = getResponse(fixtureSite, path);
    assert.equal(result.status, "accepted", `${path}: ${JSON.stringify(result)}`);
    const got = parseResponse(result.output);
    assert.equal(got.status, status, path);
    assert.equal(Number(got.headers.get("content-length")), got.body.length, `${path} content length`);
    const body = get(fixtureSite, path).result;
    if (status < 400) assert.deepEqual(got.body, Buffer.from(body.output), `${path} body`);
  }
});

test("declares message/http for qip-router-get and application/octet-stream for qip-router-get-body", async () => {
  const declared = async (file) => {
    const { instance } = await WebAssembly.instantiate(await readFile(file));
    const { memory, output_content_type_ptr: ptr, output_content_type_size: size } = instance.exports;
    return decoder.decode(new Uint8Array(memory.buffer, ptr(), size()));
  };
  assert.equal(await declared("application/wasm/qip-router-get.wasm"), "message/http");
  assert.equal(await declared("application/wasm/qip-router-head.wasm"), "message/http");
  assert.equal(await declared("application/wasm/qip-router-get-body.wasm"), "application/octet-stream");
});

test("qip-router-get has no include_headers uniform", async () => {
  const { instance } = await WebAssembly.instantiate(await readFile("application/wasm/qip-router-get.wasm"));
  assert.equal(instance.exports.uniform_set_include_headers, undefined);
});

const headHost = new ContentComponentHost(await readFile("application/wasm/qip-router-head.wasm"), { label: "qip-router-head" });

function head(siteBytes, path, uniforms = {}) {
  const request = multipart([["site", siteBytes], [":path", path]]);
  const result = headHost.run(request.bytes, { uniforms: { instruction_budget: 1_000_000_000, ...uniforms } });
  return { result, request };
}

test("qip-router-head outputs qip-router-get's response head, matching the Node router's head", async () => {
  const paths = [
    "/",
    "/docs/",
    "/docs/router",
    "/docs/router.md",
    "/docs/../docs/router?x=1#top",
    "/start.uri",
    "/images/logo.png",
    "/styles.css",
    "/elements/copy-code.js",
    "/text/rgb-to-hex.wasm",
    "/missing",
    "/%zz",
  ];
  for (const path of paths) {
    const { result } = head(fixtureSite, path);
    assert.equal(result.status, "accepted", `${path}: ${JSON.stringify(result)}`);
    const output = Buffer.from(result.output);
    assert.equal(output.indexOf("\r\n\r\n"), output.length - 4, `${path}: head ends at the blank line`);

    // Byte for byte the start of qip-router-get's whole response.
    const full = Buffer.from(getResponse(fixtureSite, path).result.output);
    assert.deepEqual(output, full.subarray(0, output.length), `${path}: prefix of get`);
    const got = parseResponse(output);
    assert.equal(Number(got.headers.get("content-length")), full.length - output.length, `${path}: content length`);

    const want = await router.head(path);
    assert.equal(got.status, want.status, `${path} status`);
    for (const name of ["content-type", "location"]) {
      assert.equal(got.headers.get(name), want.headers.get(name) ?? undefined, `${path} ${name}`);
    }
    assert.equal(got.headers.get("content-length"), want.headers.get("content-length"), `${path} content-length`);
    assert.equal(want.body.byteLength, 0, `${path}: Node head has no body`);
  }
});

test("qip-router-head rejects the requests and sites qip-router-get rejects", () => {
  const relative = head(fixtureSite, "docs/router");
  assert.equal(relative.result.status, "rejected");
  assert.equal(relative.result.failureMode, MODE.invalidRequest);
  assert.equal(relative.result.inputOffset, relative.request.offsets[":path"]);

  const notMultipart = head(Buffer.from("not a site"), "/");
  assert.equal(notMultipart.result.status, "rejected");
  assert.equal(notMultipart.result.failureMode, MODE.invalidSite);

  const starved = head(fixtureSite, "/docs/router", { instruction_budget: 1000 });
  assert.equal(starved.result.status, "rejected");
  assert.equal(starved.result.failureMode, MODE.budgetExhausted);
  const starvedGet = get(fixtureSite, "/docs/router", { instruction_budget: 1000 });
  assert.equal(starved.result.inputOffset, starvedGet.result.inputOffset);
});

test("runs float and SIMD instructions as V8 does", async () => {
  const fixture = await readFile("test/fixtures/qip-router-get-float-simd.wasm");
  const native = new ContentComponentHost(fixture, { label: "float SIMD fixture" }).run(files["data.txt"]);
  assert.equal(native.status, "accepted");
  const { result } = get(fixtureSite, "/data.txt");
  assert.equal(result.status, "accepted", JSON.stringify(result));
  assert.equal(result.output.length, native.output.length);
  for (let index = 0; index < native.output.length; index += 4) {
    assert.deepEqual(result.output.subarray(index, index + 4), native.output.subarray(index, index + 4), `bytes ${index}..${index + 4}`);
  }
});

test("rejects invalid requests", () => {
  const noPath = multipart([["site", fixtureSite]]);
  const missing = host.run(noPath.bytes);
  assert.equal(missing.status, "rejected");
  assert.equal(missing.failureMode, MODE.invalidRequest);

  const relative = get(fixtureSite, "docs/router");
  assert.equal(relative.result.status, "rejected");
  assert.equal(relative.result.failureMode, MODE.invalidRequest);
  assert.equal(relative.result.inputOffset, relative.request.offsets[":path"]);

  const extra = multipart([["site", fixtureSite], [":path", "/"], ["method", "GET"]]);
  const unknown = host.run(extra.bytes);
  assert.equal(unknown.status, "rejected");
  assert.equal(unknown.failureMode, MODE.invalidRequest);
  assert.equal(unknown.inputOffset, extra.offsets.method);

  // `path` without the colon is not a field.
  const legacy = multipart([["site", fixtureSite], ["path", "/"]]);
  const unnamed = host.run(legacy.bytes);
  assert.equal(unnamed.status, "rejected");
  assert.equal(unnamed.failureMode, MODE.invalidRequest);
  assert.equal(unnamed.inputOffset, legacy.offsets.path);

  const twice = multipart([["site", fixtureSite], [":path", "/"], [":path", "/docs"]]);
  const repeated = host.run(twice.bytes);
  assert.equal(repeated.status, "rejected");
  assert.equal(repeated.failureMode, MODE.invalidRequest);

  // A tar is not a site.
  const tarLike = Buffer.alloc(1024);
  tarLike.write("index.md", 0, "ascii");
  const notSite = get(tarLike, "/");
  assert.equal(notSite.result.status, "rejected");
  assert.equal(notSite.result.failureMode, MODE.invalidSite);
});

test("site-to-multipart's body serves the same as a hand-built site", async () => {
  const siteFiles = await collectSiteFiles(fixtureRoot);
  for (const file of siteFiles) file.body = await readFile(file.path);
  const built = buildSiteMultipart(siteFiles).body;
  for (const path of ["/", "/docs", "/docs/", "/docs/router", "/start", "/page", "/data.txt", "/images/logo.png", "/elements/copy-code.js", "/text/rgb-to-hex.wasm", "/missing", "/%zz"]) {
    const fromHand = getResponse(fixtureSite, path);
    const fromTool = getResponse(built, path);
    assert.equal(fromTool.result.status, "accepted", `${path}: ${JSON.stringify(fromTool.result)}`);
    assert.deepEqual(Buffer.from(fromTool.result.output), Buffer.from(fromHand.result.output), path);
  }

  // Part order doesn't matter, and filename and Content-Type are ignored.
  const reordered = siteMultipart([
    ["/b.txt", "B", "Content-Type: text/html\r\n"],
    ["/a.txt", "A"],
  ]);
  const b = get(reordered.bytes, "/b.txt");
  assert.equal(b.result.status, "accepted");
  assert.equal(decoder.decode(b.result.output), "B");
});

test("rejects invalid multipart sites at the part that makes them invalid", () => {
  const cases = [
    { name: "repeated name", parts: [["/a.md", "1"], ["/b.md", "2"], ["/a.md", "3"]], at: "/a.md#2" },
    { name: "no leading slash", parts: [["/a.md", "1"], ["b.md", "2"]], at: "b.md" },
    { name: "dot segment", parts: [["/docs/../secret.md", "x"]], at: "/docs/../secret.md" },
    { name: "empty segment", parts: [["//a.md", "x"]], at: "//a.md" },
    { name: "unknown header", parts: [["/a.md", "1"], ["/b.md", "2", "Content-Length: 1\r\n"]], at: "/b.md" },
    { name: "duplicate routes", parts: [["/about.md", "a"], ["/about.html", "b"]], at: "/about.html" },
    { name: "Wasm checks", parts: [["/_wasm_checks/strict.wasm", "x"]], at: "/_wasm_checks/strict.wasm" },
    { name: "recipe filename", parts: [["/_recipes/text/markdown/render.wasm", "x"]], at: "/_recipes/text/markdown/render.wasm" },
    {
      name: "duplicate recipe order",
      parts: [["/_recipes/text/markdown/10-a.wasm", "x"], ["/_recipes/text/markdown/10-b.wasm", "y"]],
      at: "/_recipes/text/markdown/10-b.wasm",
    },
  ];
  for (const { name, parts, at } of cases) {
    const built = siteMultipart(parts);
    const { result, request } = get(built.bytes, "/");
    assert.equal(result.status, "rejected", name);
    assert.equal(result.failureMode, MODE.invalidSite, name);
    assert.equal(result.inputOffset, request.offsets.site + built.offsets[at], name);
  }

  const good = siteMultipart([["/index.md", "# Home\n"]]).bytes;
  const framing = {
    "no closing delimiter": good.subarray(0, good.length - "--site-boundary--\r\n".length),
    "bytes after the closing delimiter": Buffer.concat([good, Buffer.from("x")]),
    "invalid boundary": Buffer.from(good.toString("latin1").replaceAll("site-boundary", "site<boundary"), "latin1"),
    "overlong boundary": Buffer.from(good.toString("latin1").replaceAll("site-boundary", "b".repeat(71)), "latin1"),
    "only a boundary line": Buffer.from("--site-boundary\r\n"),
  };
  for (const [name, bytes] of Object.entries(framing)) {
    const { result } = get(bytes, "/");
    assert.equal(result.status, "rejected", name);
    assert.equal(result.failureMode, MODE.invalidSite, name);
  }
});

test("site-to-multipart writes a deterministic body and refuses unwritable names", () => {
  const files = [
    { name: "/a.md", body: Buffer.from("A") },
    { name: "/b/c.md", body: Buffer.from("") },
  ];
  const first = buildSiteMultipart(files);
  assert.deepEqual(buildSiteMultipart(files).body, first.body);
  assert.match(first.boundary, /^qip-[0-9a-f]{64}$/);
  assert.equal(
    first.body.toString("latin1"),
    `--${first.boundary}\r\nContent-Disposition: form-data; name="/a.md"\r\n\r\nA\r\n` +
      `--${first.boundary}\r\nContent-Disposition: form-data; name="/b/c.md"\r\n\r\n\r\n` +
      `--${first.boundary}--\r\n`,
  );
  assert.throws(() => buildSiteMultipart([{ name: '/a"b.md', body: Buffer.from("") }]), /part name/);
});

test("names the recipe that fails or exhausts the budget", () => {
  const fixture = site(Object.entries(files).map(([path, body]) => ({ path, body })));
  const exhausted = get(fixture.bytes, "/", { instruction_budget: 1000 });
  assert.equal(exhausted.result.status, "rejected");
  assert.equal(exhausted.result.failureMode, MODE.budgetExhausted);
  assert.equal(exhausted.result.inputOffset, exhausted.request.offsets.site + fixture.offsets["_recipes/text/markdown/10-markdown-basic.wasm"]);

  const broken = site([
    { path: "index.md", body: "# Home\n" },
    { path: "_recipes/text/markdown/10-broken.wasm", body: "not wasm" },
  ]);
  const failed = get(broken.bytes, "/", { instruction_budget: 1_000_000_000 });
  assert.equal(failed.result.status, "rejected");
  assert.equal(failed.result.failureMode, MODE.recipeFailed);
  assert.equal(failed.result.inputOffset, failed.request.offsets.site + broken.offsets["_recipes/text/markdown/10-broken.wasm"]);
  // The raw source route does not run the recipe.
  const raw = get(broken.bytes, "/index.md");
  assert.equal(raw.result.status, "accepted");
  assert.equal(decoder.decode(raw.result.output), "# Home\n");
});

test("server-renders <?start ...?>...<?end?> blocks with text, HTML, and multi-step image pipelines", async () => {
  const rgbToHex = await readFile("text/rgb-to-hex.wasm");
  const mustBeAscii = await readFile("text/utf8-must-be-ascii.wasm");
  const uppercase = await readFile("text/unicode-17-uppercase.wasm");
  const commonmark = await readFile("text/markdown/commonmark.0.31.2.wasm");
  const csvToBars = await readFile("text/csv/fiscal-quarter-csv-to-svg-bars.wasm");
  const addMean = await readFile("image/svg+xml/svg-bars-add-rolling-mean.wasm");
  const textToKtx2 = await readFile("text/text-to-ktx2-r8g8b8a8-srgb.wasm");
  const ktx2ToPng = await readFile("image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm");
  const uniformsFixture = await readFile("test/fixtures/qip-content-interpreter-uniforms.wasm");
  const base64Encode = await readFile("bytes/base64-encode.wasm");

  const salesCsv = "fiscal_quarter,revenue\nFY2025Q1,100\nFY2025Q2,140\nFY2025Q3,120\nFY2025Q4,180\n";
  const snippetMd = "Hello **server** <copy-code></copy-code>\n";

  // Native V8 reference outputs.
  const nativeBars = new ContentComponentHost(csvToBars, { label: "csv-to-bars" }).run(encoder.encode(salesCsv), {
    uniforms: { bar_color_rgba: 0x2563ebff },
  });
  assert.equal(nativeBars.status, "accepted");
  const nativeChart = new ContentComponentHost(addMean, { label: "add-mean" }).run(nativeBars.output, {
    uniforms: { window_size: 2, line_color_rgba: 0xff0000ff },
  });
  assert.equal(nativeChart.status, "accepted");

  const nativeKtx2 = new ContentComponentHost(textToKtx2, { label: "text-to-ktx2" }).run(encoder.encode("HI"));
  assert.equal(nativeKtx2.status, "accepted");
  const nativePng = new ContentComponentHost(ktx2ToPng, { label: "ktx2-to-png" }).run(nativeKtx2.output);
  assert.equal(nativePng.status, "accepted");

  const nativeHtml = new ContentComponentHost(commonmark, { label: "commonmark" }).run(encoder.encode(snippetMd));
  assert.equal(nativeHtml.status, "accepted");

  const nativeUniformsRaw = new ContentComponentHost(uniformsFixture, { label: "uniforms" }).run(encoder.encode("x"), {
    uniforms: { unsigned: 7, signed: -3n, ratio: 1.5, scale: 2.25 },
  });
  assert.equal(nativeUniformsRaw.status, "accepted");
  const nativeUniformsB64 = new ContentComponentHost(base64Encode, { label: "base64" }).run(nativeUniformsRaw.output);
  assert.equal(nativeUniformsB64.status, "accepted");

  const pageHtml = [
    "<!doctype html><html><body><main>",
    // 1. Plain text via data: URL
    "<p id=\"hex\"><?start name=\"hex\"?><qip-input src=\"data:text/plain,255,0,170\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?></p>",
    // 2. Inline <input type="hidden"> + <qip-step> alternatives (utf8-must-be-ascii rejects non-ASCII, unicode-17-uppercase accepts it) + HTML escaping
    "<p id=\"alt\"><?start name=\"alt\"?><input type=\"hidden\" name=\"input\" value=\"café &lt;a&gt;\"><qip-step name=\"check\"><source src=\"/text/utf8-must-be-ascii.wasm\" type=\"application/wasm\"><source src=\"/text/unicode-17-uppercase.wasm\" type=\"application/wasm\"></qip-step><?end?></p>",
    // 3. Direct text/html splicing from a site file (emits <copy-code>, which WARC 99-add-custom-element-scripts sees)
    "<div id=\"md\"><?start name=\"md\"?><qip-input src=\"/snippet.md\"></qip-input><qip-step src=\"/text/markdown/commonmark.wasm\"></qip-step><?end?></div>",
    // 4. Multi-step CSV -> SVG chart with uniforms and alt attribute
    "<figure id=\"chart\"><?start name=\"sales\" alt=\"Sales &amp; Mean\"?>",
    "  <qip-input src=\"/data/sales.csv\"></qip-input>",
    "  <qip-step name=\"bars\" src=\"/text/csv/bars.wasm\" data-uniform-bar_color_rgba=\"0x2563ebff\"></qip-step>",
    "  <qip-step name=\"mean\" src=\"/image/svg+xml/mean.wasm\" data-uniform-window_size=\"2\" data-uniform-line_color_rgba=\"0xff0000ff\"></qip-step>",
    "<?end?></figure>",
    // 5. Multi-step binary text -> KTX2 -> PNG from inline <qip-input> -> <img src="data:image/png;base64,...">
    "<div id=\"png\"><?start name=\"badge\" alt=\"HI\"?><qip-input>HI</qip-input><qip-step src=\"/text/to-ktx2.wasm\"></qip-step><qip-step src=\"/image/ktx2-to-png.wasm\"></qip-step><?end?></div>",
    // 6. Step-level uniform defaults overridden by <source>-level uniform, piped to base64
    "<div id=\"u\"><?start name=\"u\"?><qip-input src=\"data:,x\"></qip-input><qip-step data-uniform-unsigned=\"99\" data-uniform-signed=\"-3\" data-uniform-ratio=\"1.5\" data-uniform-scale=\"2.25\"><source src=\"/uniforms.wasm\" data-uniform-unsigned=\"7\"></qip-step><qip-step src=\"/bytes/base64.wasm\"></qip-step><?end?></div>",
    // 7. Ignored inside comments and raw-text elements
    "<!-- <?start?><qip-step src=\"/missing.wasm\"></qip-step><?end?> -->",
    "<textarea><?start?><qip-step src=\"/missing.wasm\"></qip-step><?end?></textarea>",
    "</main></body></html>\n",
  ].join("\n");

  const layoutIndex = "# Docs\n\n<qip-main-layout>\n<aside><?start name=\"badge\"?><qip-input src=\"data:text/plain,0,255,0\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?></aside>\n<article><slot></slot></article>\n</qip-main-layout>\n";

  const siteEntries = [
    { path: "index.html", body: pageHtml },
    { path: "snippet.md", body: snippetMd },
    { path: "data/sales.csv", body: salesCsv },
    { path: "docs/index.md", body: layoutIndex },
    { path: "docs/child.md", body: "# Child\n" },
    { path: "_elements/copy-code.js", body: "customElements.define(\"copy-code\", class extends HTMLElement {});\n" },
    { path: "_recipes/text/markdown/10-markdown-basic.wasm", body: files["_recipes/text/markdown/10-markdown-basic.wasm"] },
    { path: "_recipes/text/markdown/80-html-page-wrap.wasm", body: files["_recipes/text/markdown/80-html-page-wrap.wasm"] },
    { path: "_recipes/application/warc/20-apply-main-layout.wasm", body: files["_recipes/application/warc/20-apply-main-layout.wasm"] },
    { path: "_recipes/application/warc/99-add-custom-element-scripts.wasm", body: files["_recipes/application/warc/99-add-custom-element-scripts.wasm"] },
    { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
    { path: "_components/text/utf8-must-be-ascii.wasm", body: mustBeAscii },
    { path: "_components/text/unicode-17-uppercase.wasm", body: uppercase },
    { path: "_components/text/markdown/commonmark.wasm", body: commonmark },
    { path: "_components/text/csv/bars.wasm", body: csvToBars },
    { path: "_components/image/svg+xml/mean.wasm", body: addMean },
    { path: "_components/text/to-ktx2.wasm", body: textToKtx2 },
    { path: "_components/image/ktx2-to-png.wasm", body: ktx2ToPng },
    { path: "_components/uniforms.wasm", body: uniformsFixture },
    { path: "_components/bytes/base64.wasm", body: base64Encode },
  ];
  const pageSite = site(siteEntries);

  const page = get(pageSite.bytes, "/");
  assert.equal(page.result.status, "accepted", JSON.stringify(page.result));
  const html = decoder.decode(page.result.output);

  assert.match(html, /<p id="hex">#ff00aa<\/p>/i);
  assert.ok(html.includes("<p id=\"alt\">CAFÉ &lt;A&gt;</p>"));
  assert.ok(html.includes(`<div id="md">${decoder.decode(nativeHtml.output)}</div>`));
  // WARC script injection saw <copy-code> produced by the pre-WARC server render.
  assert.match(html, /\/elements\/copy-code\.js/);
  assert.ok(html.includes(`<figure id="chart"><img src="data:image/svg+xml;base64,${Buffer.from(nativeChart.output).toString("base64")}" alt="Sales &amp; Mean"></figure>`));
  assert.ok(html.includes(`<div id="png"><img src="data:image/png;base64,${Buffer.from(nativePng.output).toString("base64")}" alt="HI"></div>`));
  assert.ok(html.includes(`<div id="u">${decoder.decode(nativeUniformsB64.output)}</div>`));
  assert.ok(html.includes("<!-- <?start?><qip-step src=\"/missing.wasm\"></qip-step><?end?> -->"));
  assert.ok(html.includes("<textarea><?start?><qip-step src=\"/missing.wasm\"></qip-step><?end?></textarea>"));

  // Parent layout's <?start?> block rendered before 20-apply-main-layout copied it to /docs/child.
  const child = get(pageSite.bytes, "/docs/child");
  assert.equal(child.result.status, "accepted", JSON.stringify(child.result));
  const childHtml = decoder.decode(child.result.output);
  assert.match(childHtml, /<aside>#00ff00<\/aside>/i);
  assert.ok(!childHtml.includes("<?start"));

  await assertNodeMatches(siteEntries, "/", page.result);
  await assertNodeMatches(siteEntries, "/docs/child", child.result);
});

test("fails closed on invalid <?start ...?> blocks, missing routes, type mismatches, and rejections", async () => {
  const rgbToHex = await readFile("text/rgb-to-hex.wasm");
  const csvToBars = await readFile("text/csv/fiscal-quarter-csv-to-svg-bars.wasm");

  const htmlErrors = [
    { name: "unclosed start", html: "<!doctype html><html><body><?start name=\"a\"?><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step></body></html>" },
    { name: "nested start", html: "<!doctype html><html><body><?start name=\"a\"?><?start name=\"b\"?><?end?><?end?></body></html>" },
    { name: "zero steps", html: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"data:text/plain,1,2,3\"></qip-input><?end?></body></html>" },
    { name: "missing input route", html: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"/nope.txt\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?></body></html>" },
    { name: "missing component route", html: "<!doctype html><html><body><?start name=\"a\"?><qip-step src=\"/nope.wasm\"></qip-step><?end?></body></html>" },
  ];
  for (const { name, html } of htmlErrors) {
    const entries = [
      { path: "index.html", body: html },
      { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
    ];
    const built = site(entries);
    const { result, request } = get(built.bytes, "/");
    const nodeError = await assertNodeMatches(entries, "/", result, name);
    // The Node router names the block's line in the page's file.
    assert.match(nodeError.message, /index\.html:1: /, name);
    assert.equal(result.status, "rejected", name);
    assert.equal(result.failureMode, MODE.invalidHtml, name);
    // Block errors point at the block's `<?start` in the page's source file.
    assert.equal(result.inputOffset, request.offsets.site + built.bodyOffsets["index.html"] + html.indexOf("<?start"), name);
  }

  // Component rejection points at the component's part in the site.
  const rejectedSiteEntries = [
    { path: "index.html", body: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"data:text/csv,bad,csv%0A1,2%0A\"></qip-input><qip-step src=\"/text/csv/bars.wasm\"></qip-step><?end?></body></html>" },
    { path: "_components/text/csv/bars.wasm", body: csvToBars },
  ];
  const rejectedSite = site(rejectedSiteEntries);
  const rejected = get(rejectedSite.bytes, "/");
  await assertNodeMatches(rejectedSiteEntries, "/", rejected.result, "rejected");
  assert.equal(rejected.result.status, "rejected");
  assert.equal(rejected.result.failureMode, MODE.recipeFailed);
  assert.equal(rejected.result.inputOffset, rejected.request.offsets.site + rejectedSite.offsets["_components/text/csv/bars.wasm"]);

  // Unknown uniform points at the component's part in the site.
  const badUniformSiteEntries = [
    { path: "index.html", body: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"data:text/plain,1,2,3\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\" data-uniform-nope=\"1\"></qip-step><?end?></body></html>" },
    { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
  ];
  const badUniformSite = site(badUniformSiteEntries);
  const badUniform = get(badUniformSite.bytes, "/");
  await assertNodeMatches(badUniformSiteEntries, "/", badUniform.result, "badUniform");
  assert.equal(badUniform.result.status, "rejected");
  assert.equal(badUniform.result.failureMode, MODE.recipeFailed);
  assert.equal(badUniform.result.inputOffset, badUniform.request.offsets.site + badUniformSite.offsets["_components/text/rgb-to-hex.wasm"]);

  // Media type mismatch between static input (text/css) and component (text/csv).
  const mismatchSiteEntries = [
    { path: "index.html", body: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"/styles.css\"></qip-input><qip-step src=\"/text/csv/bars.wasm\"></qip-step><?end?></body></html>" },
    { path: "styles.css", body: "body { color: red; }\n" },
    { path: "_components/text/csv/bars.wasm", body: csvToBars },
  ];
  const mismatchSite = site(mismatchSiteEntries);
  const mismatch = get(mismatchSite.bytes, "/");
  await assertNodeMatches(mismatchSiteEntries, "/", mismatch.result, "mismatch");
  assert.equal(mismatch.result.status, "rejected");
  assert.equal(mismatch.result.failureMode, MODE.recipeFailed);
  assert.equal(mismatch.result.inputOffset, mismatch.request.offsets.site + mismatchSite.offsets["_components/text/csv/bars.wasm"]);

  // Budget exhaustion inside a partial step points at the component's part in the site.
  const budgetSite = site([
    { path: "index.html", body: "<!doctype html><html><body><?start name=\"a\"?><qip-input src=\"data:text/plain,255,0,170\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?></body></html>" },
    { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
  ]);
  const exhausted = get(budgetSite.bytes, "/", { instruction_budget: 5 });
  assert.equal(exhausted.result.status, "rejected");
  assert.equal(exhausted.result.failureMode, MODE.budgetExhausted);
  assert.equal(exhausted.result.inputOffset, exhausted.request.offsets.site + budgetSite.offsets["_components/text/rgb-to-hex.wasm"]);

  // Non-UTF-8 binary output without an image/* media type fails closed.
  const sha256 = await readFile("bytes/bytes-to-sha256.wasm");
  const binarySiteEntries = [
    { path: "index.html", body: "<!doctype html><html><body><?start name=\"a\"?><qip-input>abc</qip-input><qip-step src=\"/bytes/sha256.wasm\"></qip-step><?end?></body></html>" },
    { path: "_components/bytes/sha256.wasm", body: sha256 },
  ];
  const binarySite = site(binarySiteEntries);
  const binary = get(binarySite.bytes, "/");
  await assertNodeMatches(binarySiteEntries, "/", binary.result, "binary");
  assert.equal(binary.result.status, "rejected");
  assert.equal(binary.result.failureMode, MODE.recipeFailed);
  assert.equal(binary.result.inputOffset, binary.request.offsets.site + binarySite.offsets["_components/bytes/sha256.wasm"]);
});

test("scans past text `<` and apostrophes, requires unique names, and locates each block", async () => {
  const uppercase = await readFile("text/unicode-17-uppercase.wasm");
  const rgbToHex = await readFile("text/rgb-to-hex.wasm");
  const components = [
    { path: "_components/text/unicode-17-uppercase.wasm", body: uppercase },
    { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
  ];
  const block = (name, input = "a < b's") =>
    `<?start name="${name}"?><qip-input>${input}</qip-input><qip-step src="/text/unicode-17-uppercase.wasm"></qip-step><?end?>`;

  // A `<` followed by a space is text, so the apostrophes around the block
  // must not pair up and hide it. Inline input may contain the same.
  const page = `<!doctype html><p>if a < b it's fine</p><p id="x">${block("x")}</p><p>it's</p>\n`;
  const ok = get(site([{ path: "index.html", body: page }, ...components]).bytes, "/");
  assert.equal(ok.result.status, "accepted", JSON.stringify(ok.result));
  await assertNodeMatches([{ path: "index.html", body: page }, ...components], "/", ok.result);
  assert.equal(decoder.decode(ok.result.output), `<!doctype html><p>if a < b it's fine</p><p id="x">A &lt; B'S</p><p>it's</p>\n`);

  const invalid = [
    { name: "missing name", html: `<p>${block("x").replace(' name="x"', "")}</p>`, at: (html) => html.indexOf("<?start") },
    { name: "empty name", html: `<p>${block("")}</p>`, at: (html) => html.indexOf("<?start") },
    { name: "duplicate name", html: `<p>${block("x")}</p><p>${block("x")}</p>`, at: (html) => html.lastIndexOf("<?start") },
    { name: "stray end", html: `<p>${block("x")}</p><p>done<?end?></p>`, at: (html) => html.lastIndexOf("<?end?>") },
    {
      name: "alt on text output",
      html: `<p>${block("x")}</p><p><?start name="y" alt="no"?><qip-input>b</qip-input><qip-step src="/text/unicode-17-uppercase.wasm"></qip-step><?end?></p>`,
      at: (html) => html.lastIndexOf("<?start"),
    },
    {
      name: "second block's missing route",
      html: `<p>${block("x")}</p><p><?start name="y"?><qip-step src="/nope.wasm"></qip-step><?end?></p>`,
      at: (html) => html.lastIndexOf("<?start"),
    },
  ];
  for (const { name, html, at } of invalid) {
    const built = site([{ path: "index.html", body: html }, ...components]);
    const { result, request } = get(built.bytes, "/");
    assert.equal(result.status, "rejected", name);
    await assertNodeMatches([{ path: "index.html", body: html }, ...components], "/", result, name);
    assert.equal(result.failureMode, MODE.invalidHtml, name);
    assert.equal(result.inputOffset, request.offsets.site + built.bodyOffsets["index.html"] + at(html), name);
  }
});

test("renders multi-line blocks authored in Markdown", async () => {
  const rgbToHex = await readFile("text/rgb-to-hex.wasm");
  const markdown = [
    "# Colours",
    "",
    "Inline in a paragraph: <?start name=\"inline\"?><qip-input src=\"data:text/plain,255,0,170\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?> done.",
    "",
    "<?start name=\"block\"?>",
    "  <qip-input src=\"data:text/plain,0,255,0\"></qip-input>",
    "  <qip-step name=\"hex\" src=\"/text/rgb-to-hex.wasm\"></qip-step>",
    "<?end?>",
    "",
    "<div>",
    "<?start name=\"in-div\"?><qip-input src=\"data:text/plain,0,0,255\"></qip-input><qip-step src=\"/text/rgb-to-hex.wasm\"></qip-step><?end?>",
    "</div>",
    "",
  ].join("\n");
  const entries = [
    { path: "index.md", body: markdown },
    { path: "_recipes/text/markdown/10-markdown-basic.wasm", body: files["_recipes/text/markdown/10-markdown-basic.wasm"] },
    { path: "_components/text/rgb-to-hex.wasm", body: rgbToHex },
  ];
  const built = site(entries);
  const page = get(built.bytes, "/");
  assert.equal(page.result.status, "accepted", JSON.stringify(page.result));
  await assertNodeMatches(entries, "/", page.result);
  const html = decoder.decode(page.result.output);
  assert.ok(!html.includes("<?"), html);
  assert.ok(!html.includes("qip-step"), html);
  for (const hex of ["#ff00aa", "#00ff00", "#0000ff"]) assert.match(html, new RegExp(hex, "i"), html);
});

import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";

import { createQIPRouter } from "../npm/qip-router/qip-router.mjs";
import { ContentComponentHost } from "./lib/content-component-host.mjs";

const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const siteBoundary = "site-boundary";
const decoder = new TextDecoder();

const MODE = { invalidRequest: 0, invalidSite: 1, recipeFailed: 3, budgetExhausted: 4 };

const warcHost = new ContentComponentHost(await readFile("application/wasm/qip-router-warc.wasm"), { label: "qip-router-warc" });

/** A request multipart with the given `[name, body]` parts, and each part body's offset. */
function multipart(parts) {
  const chunks = [];
  const offsets = {};
  let length = 0;
  for (const [name, body] of parts) {
    const head = Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n`);
    offsets[name] = length + head.length;
    const bytes = Buffer.from(body);
    chunks.push(head, bytes, Buffer.from("\r\n"));
    length += head.length + bytes.length + 2;
  }
  chunks.push(Buffer.from(`--${boundary}--\r\n`));
  return { bytes: Buffer.concat(chunks), offsets };
}

/** A site multipart with one part per file, and each part's offset by path. */
function siteMultipart(files) {
  const chunks = [];
  const offsets = {};
  let length = 0;
  for (const [path, body] of Object.entries(files)) {
    const head = Buffer.from(`--${siteBoundary}\r\nContent-Disposition: form-data; name="/${path}"\r\n\r\n`);
    offsets[path] = length;
    const bytes = Buffer.from(body);
    chunks.push(head, bytes, Buffer.from("\r\n"));
    length += head.length + bytes.length + 2;
  }
  chunks.push(Buffer.from(`--${siteBoundary}--\r\n`));
  return { bytes: Buffer.concat(chunks), offsets };
}

function buildWarc(files, uniforms = {}) {
  const site = siteMultipart(files);
  const request = multipart([["site", site.bytes]]);
  const result = warcHost.run(request.bytes, { uniforms: { instruction_budget_millions: 100_000, ...uniforms } });
  const siteOffset = (path) => request.offsets.site + site.offsets[path];
  return { result, request, siteOffset };
}

async function nodeWarc(files) {
  const root = await mkdtemp(join(tmpdir(), "qip-router-warc-"));
  try {
    for (const [path, body] of Object.entries(files)) {
      const filePath = join(root, path);
      await mkdir(dirname(filePath), { recursive: true });
      await writeFile(filePath, body);
    }
    const router = await createQIPRouter({ contentRoot: root });
    return Buffer.from(await router.warc());
  } finally {
    await rm(root, { recursive: true, force: true });
  }
}

function targetURIs(archive) {
  return [...decoder.decode(archive).matchAll(/^WARC-Target-URI: (.*)\r$/gm)].map((match) => match[1]);
}

const recipes = {
  "_recipes/text/markdown/10-markdown-basic.wasm": "site/_recipes/text/markdown/10-markdown-basic.wasm",
  "_recipes/text/markdown/80-html-page-wrap.wasm": "site/_recipes/text/markdown/80-html-page-wrap.wasm",
  "_recipes/application/warc/05-text-uri-list-to-redirect.wasm": "site/_recipes/application/warc/05-text-uri-list-to-redirect.wasm",
  "_recipes/application/warc/20-apply-main-layout.wasm": "site/_recipes/application/warc/20-apply-main-layout.wasm",
  "_recipes/application/warc/30-add-sitemap-xml.wasm": "site/_recipes/application/warc/30-add-sitemap-xml.wasm",
  "_recipes/application/warc/99-add-custom-element-scripts.wasm": "site/_recipes/application/warc/99-add-custom-element-scripts.wasm",
  "_components/text/rgb-to-hex.wasm": "text/rgb-to-hex.wasm",
};
const files = {
  "index.md": "# Home\n\nWelcome to the [docs](/docs).\n",
  "docs/index.md": "# Docs\n\n<qip-main-layout>\n<nav class=\"docs-sidebar\"><a href=\"/docs/router\">Router</a></nav>\n<article><slot></slot></article>\n</qip-main-layout>\n",
  "docs/router.md": "# Router\n\n![Logo](../images/logo.png)\n\n<copy-code></copy-code>\n",
  "start.uri": "# Where to start\n/docs/router\n",
  "images/logo.png": Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]),
  "page.html": "<!doctype html><html><body><main><p>Hi</p></main></body></html>\n",
  "notes/b.txt": "b\n",
  "notes/a.txt": "a\n",
  "_elements/copy-code.js": "customElements.define(\"copy-code\", class extends HTMLElement {});\n",
  "_elements/lib/dom.js": "export const ready = true;\n",
  "_recipes/text/markdown/README.txt": "Not a recipe.\n",
};
for (const [path, source] of Object.entries(recipes)) files[path] = await readFile(source);

test("matches the Node router's warc byte for byte", async () => {
  const { result } = buildWarc(files);
  assert.equal(result.status, "accepted", JSON.stringify(result));
  const want = await nodeWarc(files);
  const got = Buffer.from(result.output);
  assert.deepEqual(targetURIs(got), targetURIs(want));
  assert.ok(targetURIs(got).includes("http://qip.local/sitemap.xml"), "the WARC recipes ran over the whole site");
  assert.ok(got.equals(want), "archive bytes");
});

test("uses the CNAME origin, as the Node router does", async () => {
  const withHost = { ...files, CNAME: "example.com\n" };
  const { result } = buildWarc(withHost);
  assert.equal(result.status, "accepted", JSON.stringify(result));
  const got = Buffer.from(result.output);
  assert.ok(targetURIs(got).every((uri) => uri.startsWith("https://example.com/")));
  assert.ok(got.equals(await nodeWarc(withHost)), "archive bytes");
});

test("without application/warc recipes, outputs each route's record", async () => {
  const plain = Object.fromEntries(Object.entries(files).filter(([path]) => !path.startsWith("_recipes/application/warc/")));
  const { result } = buildWarc(plain);
  assert.equal(result.status, "accepted", JSON.stringify(result));
  assert.ok(Buffer.from(result.output).equals(await nodeWarc(plain)), "archive bytes");
});

test("builds non-ASCII file names, which the Node router's warc cannot", () => {
  // The Node router passes target URIs through Headers, which only takes
  // Latin-1. The archive follows JavaScript string order, where U+1F600 (a
  // surrogate pair from D83D) comes before U+FF21, unlike UTF-8 byte order.
  const { result } = buildWarc({ ...files, "notes/\u{FF21}.txt": "fullwidth\n", "notes/\u{1F600}.txt": "emoji\n" });
  assert.equal(result.status, "accepted", JSON.stringify(result));
  const uris = targetURIs(Buffer.from(result.output));
  const emoji = uris.indexOf("http://qip.local/notes/\u{1F600}.txt");
  const fullwidth = uris.indexOf("http://qip.local/notes/\u{FF21}.txt");
  assert.ok(emoji >= 0 && fullwidth >= 0 && emoji < fullwidth, uris.join("\n"));
});

test("declares application/warc and an instruction budget in millions", () => {
  const exports = warcHost.instance?.exports ?? warcHost.instantiate().exports;
  const memory = new Uint8Array(exports.memory.buffer);
  const type = decoder.decode(memory.subarray(exports.output_content_type_ptr(), exports.output_content_type_ptr() + exports.output_content_type_size()));
  assert.equal(type, "application/warc");
  assert.equal(typeof exports.uniform_set_instruction_budget_millions, "function");
  assert.equal(exports.uniform_set_instruction_budget, undefined);
});

test("rejects a :path part, a bad CNAME, an unreachable file, a failing recipe and an exhausted budget", async () => {
  const site = siteMultipart({ "index.md": "# Home\n" });
  const withPath = multipart([["site", site.bytes], [":path", "/"]]);
  const pathResult = warcHost.run(withPath.bytes);
  assert.equal(pathResult.status, "rejected");
  assert.equal(pathResult.failureMode, MODE.invalidRequest);
  assert.equal(pathResult.inputOffset, withPath.offsets[":path"]);

  const badHost = buildWarc({ "index.md": "# Home\n", CNAME: "example.com/path\n" });
  assert.equal(badHost.result.status, "rejected");
  assert.equal(badHost.result.failureMode, MODE.invalidSite);
  assert.equal(badHost.result.inputOffset, badHost.siteOffset("CNAME"));

  // The canonical path of a%20b.txt is "/a b.txt", which no file serves. The
  // Node router fails its build on it too.
  const unreachable = { ...files, "a%20b.txt": "percent\n" };
  const unreachableResult = buildWarc(unreachable);
  assert.equal(unreachableResult.result.status, "rejected");
  assert.equal(unreachableResult.result.failureMode, MODE.invalidSite);
  assert.equal(unreachableResult.result.inputOffset, unreachableResult.siteOffset("a%20b.txt"));
  await assert.rejects(nodeWarc(unreachable), /disappeared during build/);

  const broken = buildWarc({ "index.md": "# Home\n", "_recipes/application/warc/10-broken.wasm": "not wasm" });
  assert.equal(broken.result.status, "rejected");
  assert.equal(broken.result.failureMode, MODE.recipeFailed);
  assert.equal(broken.result.inputOffset, broken.siteOffset("_recipes/application/warc/10-broken.wasm"));

  const exhausted = buildWarc(files, { instruction_budget_millions: 1 });
  assert.equal(exhausted.result.status, "rejected");
  assert.equal(exhausted.result.failureMode, MODE.budgetExhausted);
});

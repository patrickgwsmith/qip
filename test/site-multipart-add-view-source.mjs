import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

import { buildSiteMultipart } from "../tools/site-to-multipart.mjs";
import { ContentComponentHost } from "./lib/content-component-host.mjs";

const viewSource = new ContentComponentHost(
  await readFile("multipart/form-data/site-multipart-add-view-source.wasm"),
  { label: "site-multipart-add-view-source" },
);
const routerGet = new ContentComponentHost(await readFile("application/wasm/qip-router-get.wasm"), { label: "qip-router-get" });

/** Splits a multipart body into [name, body] pairs, checking its framing. */
function parts(bytes) {
  const buffer = Buffer.from(bytes);
  const delimiter = buffer.subarray(0, buffer.indexOf("\r\n"));
  const marker = Buffer.concat([Buffer.from("\r\n"), delimiter]);
  const out = [];
  let cursor = delimiter.length + 2;
  while (true) {
    const headerEnd = buffer.indexOf("\r\n\r\n", cursor);
    const name = /^Content-Disposition: form-data; name="([^"]*)"$/.exec(buffer.toString("utf8", cursor, headerEnd))[1];
    const end = buffer.indexOf(marker, headerEnd + 4);
    out.push([name, buffer.subarray(headerEnd + 4, end).toString("utf8")]);
    cursor = end + marker.length;
    if (buffer.toString("latin1", cursor, cursor + 2) === "--") {
      assert.equal(cursor + 4, buffer.length, "closing delimiter ends the body");
      return out;
    }
    cursor += 2;
  }
}

function siteOf(files) {
  const entries = Object.entries(files).map(([name, body]) => ({ name, body: Buffer.from(body) }));
  entries.sort((a, b) => Buffer.compare(Buffer.from(a.name), Buffer.from(b.name)));
  return buildSiteMultipart(entries).body;
}

const files = {
  "/index.md": "# Home\n",
  "/docs/guide.md": "# Guide\n",
  "/docs/notes.markdown": "Notes\n",
  "/about.html": "<p>About</p>",
  "/_elements/x-a.js": "export {};",
  "/_recipes/text/markdown/10-markdown-basic.wasm": await readFile("site/_recipes/text/markdown/10-markdown-basic.wasm"),
  "/_recipes/text/markdown/10-markdown-basic.zig": "// recipe source\n",
  "/_recipes/.hidden/secret.zig": "hidden",
  "/_components/text/trim.wasm": "\0asm",
  "/_components/text/trim.zig": "// trim\n",
  "/_components/text/trim.md": "# Trim docs\n",
  "/_components/rust/Cargo.toml": "[package]\n",
  "/_components/rust/src/lib.rs": "// lib\n",
  "/_components/rust/target/debug/out.rs": "// build output\n",
  "/_components/big/data.bin": Buffer.alloc((1 << 20) + 1, 0x61),
  "/_components/big/edge.bin": Buffer.alloc(1 << 20, 0x62),
};

test("keeps the site and appends view-source parts", () => {
  const input = siteOf(files);
  const result = viewSource.run(input);
  assert.equal(result.status, "accepted");
  const output = Buffer.from(result.output);
  const closing = input.lastIndexOf(Buffer.from("--qip-"));
  assert.deepEqual(output.subarray(0, closing), input.subarray(0, closing), "input parts are kept byte for byte");

  const added = parts(output).slice(Object.keys(files).length);
  assert.deepEqual(
    added.map(([name]) => name),
    [
      "/view-source/index.html",
      "/view-source/recipes/text/markdown/10-markdown-basic.wasm",
      "/view-source/recipes/text/markdown/10-markdown-basic.zig",
      "/view-source/components/big/edge.bin",
      "/view-source/components/rust/Cargo.toml",
      "/view-source/components/rust/src/lib.rs",
      "/view-source/components/text/trim.md",
      "/view-source/components/text/trim.zig",
    ],
  );
  const byName = Object.fromEntries(added);
  assert.equal(byName["/view-source/components/text/trim.zig"], "// trim\n");

  const index = byName["/view-source/index.html"];
  const links = [...index.matchAll(/<li><a href="([^"]*)">([^<]*)<\/a><\/li>/g)].map(([, href, label]) => `${href} ${label}`);
  assert.deepEqual(links, [
    "/docs/guide.md /docs/guide.md",
    "/docs/notes.markdown /docs/notes.markdown",
    "/index.md /index.md",
    "/view-source/recipes/text/markdown/10-markdown-basic.wasm text/markdown/10-markdown-basic.wasm",
    "/view-source/recipes/text/markdown/10-markdown-basic.zig text/markdown/10-markdown-basic.zig",
    "/view-source/components/big/edge.bin big/edge.bin",
    "/view-source/components/rust/Cargo.toml rust/Cargo.toml",
    "/view-source/components/rust/src/lib.rs rust/src/lib.rs",
    "/view-source/components/text/trim.md text/trim.md",
    "/text/trim.wasm text/trim.wasm",
    "/view-source/components/text/trim.zig text/trim.zig",
  ]);
  assert.match(index, /<h2>Content<\/h2><ul>.*<h2>Recipes<\/h2><ul>.*<h2>Components<\/h2><ul>/);
});

test("the output is deterministic and independent of part order", () => {
  const sorted = siteOf(files);
  const first = Buffer.from(viewSource.run(sorted).output);
  assert.deepEqual(Buffer.from(viewSource.run(sorted).output), first);

  // A hand-built site with reversed parts lists the same pages in the same order.
  const reversed = Object.entries(files).reverse();
  const chunks = reversed.map(([name, body]) => Buffer.concat([
    Buffer.from(`--rev\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n`),
    Buffer.from(body),
    Buffer.from("\r\n"),
  ]));
  const result = viewSource.run(Buffer.concat([...chunks, Buffer.from("--rev--\r\n")]));
  const index = (output) => parts(output).find(([name]) => name === "/view-source/index.html")[1];
  assert.equal(index(result.output), index(first));
});

test("qip-router-get serves the added pages", () => {
  const site = Buffer.from(viewSource.run(siteOf(files)).output);
  const get = (path) => {
    const boundary = "uuid-00000000-0000-0000-0000-000000000000";
    const request = Buffer.concat([
      Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="site"\r\n\r\n`),
      site,
      Buffer.from(`\r\n--${boundary}\r\nContent-Disposition: form-data; name=":path"\r\n\r\n${path}\r\n--${boundary}--\r\n`),
    ]);
    const result = routerGet.run(request, { uniforms: { instruction_budget: 1_000_000_000 } });
    assert.equal(result.status, "accepted", path);
    const text = Buffer.from(result.output).toString("utf8");
    const split = text.indexOf("\r\n\r\n");
    return { head: text.slice(0, split), body: text.slice(split + 4) };
  };

  const index = get("/view-source");
  assert.match(index.head, /^HTTP\/1\.1 200 OK\r\n/);
  assert.match(index.head, /\r\nContent-Type: text\/html/);
  assert.match(index.body, /<a href="\/view-source\/components\/text\/trim\.zig">text\/trim\.zig<\/a>/);

  const source = get("/view-source/components/text/trim.zig");
  assert.match(source.head, /^HTTP\/1\.1 200 OK/);
  assert.equal(source.body, "// trim\n");

  // A Markdown source is served as written, not rendered.
  assert.equal(get("/view-source/components/text/trim.md").body, "# Trim docs\n");
  assert.match(get("/view-source/components/rust/target/debug/out.rs").head, /^HTTP\/1\.1 404/);
});

test("rejects invalid sites at the part at fault", () => {
  const reject = (input) => {
    const result = viewSource.run(Buffer.from(input));
    assert.equal(result.status, "rejected");
    return result.inputOffset;
  };
  const part = (name, body) => `--b\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n${body}\r\n`;

  assert.equal(reject("not multipart"), 0);
  assert.equal(reject(`${part("/a", "1")}--b`), 0, "missing closing delimiter");
  assert.equal(reject(`${part("/a", "1")}${part("b", "2")}--b--\r\n`), part("/a", "1").length, "name without leading slash");
  assert.equal(reject(`${part("/a", "1")}${part("/a", "2")}--b--\r\n`), part("/a", "1").length, "repeated name");
  assert.equal(reject(`${part("/a", "1")}${part("/view-source/x.html", "")}--b--\r\n`), part("/a", "1").length, "existing view-source file");
  assert.equal(
    reject(`--b\r\nContent-Disposition: form-data; name="/a"\r\nX-Other: 1\r\n\r\n1\r\n--b--\r\n`),
    0,
    "unknown header",
  );
});

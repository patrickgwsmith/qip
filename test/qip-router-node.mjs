import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { execFile } from "node:child_process";
import { copyFile, mkdir, mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";
import test from "node:test";

import { createContentFilter, createQIPRouter } from "../npm/qip-router/qip-router.mjs";

const execFileAsync = promisify(execFile);
const root = process.cwd();
const globalAccessorComponent = Buffer.from(
  "AGFzbQEAAAABCgJgAAF/YAF/AX8DBQQAAAABBQQBAQEBBgYBfwBBAAsHUQYGbWVtb3J5AgAJaW5wdXRfcHRyAwAPaW5wdXRfYnl0ZXNfY2FwAAAKb3V0cHV0X3B0cgABEG91dHB1dF9ieXRlc19jYXAAAgZyZW5kZXIAAwoVBAQAQQELBABBAQsEAEEBCwQAQQAL",
  "base64",
);

async function fixtureSite() {
  const directory = await mkdtemp(join(tmpdir(), "qip-node-router-"));
  await mkdir(join(directory, "docs"));
  await mkdir(join(directory, "_recipes", "text", "markdown"), { recursive: true });
  await mkdir(join(directory, "_components", "demo"), { recursive: true });
  await writeFile(join(directory, "index.md"), "# Home\n");
  await writeFile(join(directory, "docs", "guide.md"), "# Guide\n\nHello from Markdown.\n");
  await writeFile(join(directory, "plain.txt"), "plain text\n");
  const markdown = join(root, "recipes", "text", "markdown", "10-markdown-basic.wasm");
  await copyFile(markdown, join(directory, "_recipes", "text", "markdown", "10-markdown-basic.wasm"));
  await copyFile(markdown, join(directory, "_components", "demo", "markdown.wasm"));
  return directory;
}

test("self-contained Node router serves content recipes, raw Markdown, and component assets", async () => {
  const contentRoot = await fixtureSite();
  const router = await createQIPRouter({ contentRoot });

  const home = await router.resolve("GET", "/");
  assert.equal(home.status, 200);
  assert.equal(home.headers.get("content-type"), "text/html; charset=utf-8");
  assert.equal(new TextDecoder().decode(home.body), "<h1>Home</h1>\n");

  const guide = await router.resolve("GET", "/docs/guide");
  assert.match(new TextDecoder().decode(guide.body), /<h1>Guide<\/h1>/);

  const source = await router.resolve("GET", "/docs/guide.md");
  assert.equal(source.headers.get("content-type"), "text/markdown; charset=utf-8");
  assert.equal(new TextDecoder().decode(source.body), "# Guide\n\nHello from Markdown.\n");

  const component = await router.resolve("GET", "/demo/markdown.wasm");
  assert.equal(component.status, 200);
  assert.equal(component.headers.get("content-type"), "application/wasm");
  assert.ok(component.body.byteLength > 1_000);

  const missingReservedRoute = await router.resolve("GET", "/_recipes/text/markdown/10-markdown-basic.wasm");
  assert.equal(missingReservedRoute.status, 404);
});

test("Node router handles canonical redirects, HEAD, and reload discovery", async () => {
  const contentRoot = await fixtureSite();
  const router = await createQIPRouter({ contentRoot });
  const redirected = await router.resolve("GET", "/docs/guide/");
  assert.equal(redirected.status, 308);
  assert.equal(redirected.headers.get("location"), "/docs/guide");

  const head = await router.resolve("HEAD", "/plain.txt");
  assert.equal(head.status, 200);
  assert.equal(head.headers.get("content-length"), "11");
  assert.equal(head.body.byteLength, 0);

  // Redirects and errors are HEAD responses too: GET's Content-Length, no body.
  for (const [path, status, length] of [["/docs/guide/", 308, "0"], ["/%zz", 400, "12"], ["/nope", 404, "19"]]) {
    const get = await router.resolve("GET", path);
    const response = await router.resolve("HEAD", path);
    assert.equal(response.status, status, path);
    assert.equal(get.body.byteLength, Number(length), `${path} GET body`);
    assert.equal(response.headers.get("content-length"), length, path);
    assert.equal(response.body.byteLength, 0, path);
  }

  await writeFile(join(contentRoot, "new.md"), "# Newly discovered\n");
  assert.equal((await router.resolve("GET", "/new")).status, 404);
  await router.reload();
  const afterReload = await router.resolve("GET", "/new");
  assert.equal(afterReload.status, 200);
  assert.match(new TextDecoder().decode(afterReload.body), /<h1>Newly discovered<\/h1>/);
});

test("Node router prescans focused HTML dependencies for Kindred Routes", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-kindred-"));
  await writeFile(join(contentRoot, "index.html"), "<h1>Home</h1>");
  await writeFile(join(contentRoot, "page.html"), [
    '<!-- <img src="/comment.png"> -->',
    '<p data-src="/data-attribute.png">src="/text.png"</p>',
    '<script>const example = \'</scripture><img src="/script.png">\';</script>',
    '<img src="/hero.png?size=2#preview">',
    '<qip-view src="/tool.wasm"></qip-view>',
    '<link rel="stylesheet" href="/site.css">',
    '<link rel="modulepreload" href="/app.js">',
    '<link rel="prefetch" href="/future.json?one=1&amp;two=2">',
    '<link rel="manifest" href="/app.webmanifest">',
    '<link rel="icon" href="/favicon.ico">',
    '<link rel="canonical" href="/other.html">',
  ].join("\n"));
  for (const path of ["hero.png", "tool.wasm", "site.css", "app.js", "future.json", "app.webmanifest", "favicon.ico", "other.html"]) {
    await writeFile(join(contentRoot, path), path);
  }

  const router = await createQIPRouter({ contentRoot });
  assert.deepEqual(await router.kindred("/page"), [
    { method: "GET", path: "/" },
    { method: "GET", path: "/hero.png" },
    { method: "GET", path: "/tool.wasm" },
    { method: "GET", path: "/site.css" },
    { method: "GET", path: "/app.js" },
    { method: "GET", path: "/future.json" },
    { method: "GET", path: "/app.webmanifest" },
  ]);
});

// Reads a --include-multipart-source body and checks it against the format in
// docs/router-spec.md, recomputing the boundary from the parts.
function readSourceMultipart(contentType, body) {
  const boundary = /^multipart\/form-data; boundary=(qip-[0-9a-f]{64})$/.exec(contentType)?.[1];
  assert.ok(boundary, `content type ${contentType}`);
  const bytes = Buffer.from(body.buffer, body.byteOffset, body.byteLength);
  const delimiter = Buffer.from(`--${boundary}`);
  const parts = [];
  let offset = 0;
  for (;;) {
    assert.ok(bytes.subarray(offset, offset + delimiter.length).equals(delimiter), `delimiter at ${offset}`);
    offset += delimiter.length;
    if (bytes.subarray(offset).toString("latin1") === "--\r\n") break;
    const headerEnd = bytes.indexOf("\r\n\r\n", offset);
    const header = bytes.subarray(offset, headerEnd).toString("utf8");
    const name = /^\r\nContent-Disposition: form-data; name="([^"\r\n]*)"$/.exec(header)?.[1];
    assert.ok(name !== undefined, `part header ${JSON.stringify(header)}`);
    const next = bytes.indexOf(Buffer.concat([Buffer.from("\r\n"), delimiter]), headerEnd + 4);
    parts.push({ name, body: bytes.subarray(headerEnd + 4, next) });
    offset = next + 2;
  }
  const digest = createHash("sha256");
  for (const part of parts) digest.update(part.name).update(`\n${part.body.length}\n`).update(part.body);
  assert.equal(boundary, `qip-${digest.digest("hex")}`);
  return parts.map((part) => ({ name: part.name, body: part.body.toString("utf8") }));
}

test("Node router --include-multipart-source adds /_components.multipart and /_recipes.multipart", async () => {
  const contentRoot = await fixtureSite();
  const components = join(contentRoot, "_components");
  const recipes = join(contentRoot, "_recipes");
  const longDirectory = "d".repeat(60);
  const files = {
    [join(components, "demo", "main.zig")]: "pub fn main() void {}\r\n",
    [join(components, longDirectory, longDirectory, "long-name.txt")]: "long\n",
    [join(components, "café.txt")]: "utf-8\n",
    [join(components, 'quote".txt')]: "quote\n",
    [join(components, "empty.txt")]: "",
    [join(components, "rust", "Cargo.toml")]: "[package]\n",
    [join(components, "rust", "target", "debug", "out")]: "build output\n",
    [join(components, "notcargo", "target", "kept.txt")]: "kept\n",
    [join(components, ".hidden", "skip.txt")]: "hidden\n",
    [join(components, "demo", "main.wasm")]: "not served here\n",
    [join(components, "big.bin")]: "x".repeat((1 << 20) + 1),
    [join(recipes, "README.md")]: "recipes\n",
  };
  for (const [path, body] of Object.entries(files)) {
    await mkdir(join(path, ".."), { recursive: true });
    await writeFile(path, body);
  }
  await writeFile(join(contentRoot, "source.html"), '<a href="/x">x</a><img src="/_recipes.multipart">');

  const router = await createQIPRouter({ contentRoot, includeMultipartSource: true });
  const componentsResponse = await router.get("/_components.multipart");
  assert.equal(componentsResponse.status, 200);
  const componentsType = componentsResponse.headers.get("content-type");
  const componentParts = readSourceMultipart(componentsType, componentsResponse.body);
  // Byte order: '"' (0x22) sorts before letters, and "é" after ASCII.
  assert.deepEqual(componentParts.map((part) => part.name), [
    "café.txt".normalize("NFC") === "café.txt" ? "café.txt" : "café.txt",
    `${longDirectory}/${longDirectory}/long-name.txt`,
    "demo/main.zig",
    "empty.txt",
    "notcargo/target/kept.txt",
    "quote%22.txt",
    "rust/Cargo.toml",
  ].sort((a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b))));
  const byName = Object.fromEntries(componentParts.map((part) => [part.name, part.body]));
  assert.equal(byName["café.txt"], "utf-8\n");
  assert.equal(byName["demo/main.zig"], "pub fn main() void {}\r\n");
  assert.equal(byName["empty.txt"], "");
  assert.equal(byName["quote%22.txt"], "quote\n");

  const recipesResponse = await router.get("/_recipes.multipart");
  const recipeParts = readSourceMultipart(recipesResponse.headers.get("content-type"), recipesResponse.body);
  assert.deepEqual(recipeParts.map((part) => part.name), ["README.md", "text/markdown/10-markdown-basic.wasm"]);

  // The same sources give the same bytes.
  const again = await createQIPRouter({ contentRoot, includeMultipartSource: true });
  const againResponse = await again.get("/_components.multipart");
  assert.deepEqual(againResponse.body, componentsResponse.body);
  assert.equal(againResponse.headers.get("content-type"), componentsType);

  const listed = router.list().filter((entry) => entry.method === "GET" && entry.path.endsWith(".multipart"));
  assert.deepEqual(listed, [
    { method: "GET", path: "/_components.multipart", contentType: "multipart/form-data" },
    { method: "GET", path: "/_recipes.multipart", contentType: "multipart/form-data" },
  ]);
  assert.deepEqual(await router.kindred("/source"), [
    { method: "GET", path: "/" },
    { method: "GET", path: "/_recipes.multipart" },
  ]);
  const archive = Buffer.from(await router.warc()).toString("latin1");
  assert.match(archive, /WARC-Target-URI: http:\/\/qip\.local\/_components\.multipart\r\n/);
  assert.match(archive, /WARC-Target-URI: http:\/\/qip\.local\/_recipes\.multipart\r\n/);
  // The archived response keeps the boundary, or the body can't be parsed.
  assert.ok(archive.includes(`Content-Type: ${componentsType}\r\n`));

  // Opt-in.
  const plain = await createQIPRouter({ contentRoot });
  assert.equal((await plain.get("/_recipes.multipart")).status, 404);
  assert.doesNotMatch(Buffer.from(await plain.warc()).toString("latin1"), /WARC-Target-URI: [^\r]*\.multipart\r\n/);

  // A body is added only when its directory exists.
  const onlyRecipes = await createQIPRouter({ contentRoot, componentsRoot: join(contentRoot, "missing"), includeMultipartSource: true });
  assert.equal((await onlyRecipes.get("/_components.multipart")).status, 404);
  assert.equal((await onlyRecipes.get("/_recipes.multipart")).status, 200);
  const bare = await mkdtemp(join(tmpdir(), "qip-node-router-no-sources-"));
  await assert.rejects(createQIPRouter({ contentRoot: bare, includeMultipartSource: true }), /--include-multipart-source requires/);
});

test("Node router --view-source matches the Go router's /view-source", async () => {
  const contentRoot = await fixtureSite();
  const files = {
    [join(contentRoot, "_recipes", "README.md")]: "recipes\n",
    [join(contentRoot, "_recipes", "notes with space.txt")]: "space\n",
    [join(contentRoot, "_recipes", "query.sql")]: "select 1;\n",
    [join(contentRoot, "_recipes", "Makefile")]: "all:\n",
    [join(contentRoot, "_recipes", "invalid-utf8")]: Buffer.from([0xff, 0xfe, 0x00]),
    [join(contentRoot, "_components", "demo", "main.zig")]: "pub fn main() void {}\n",
    [join(contentRoot, "_components", "demo", "it's <a&b>.txt")]: "escape\n",
    [join(contentRoot, "_components", "café.c")]: "int main;\n",
    [join(contentRoot, "_components", ".hidden", "skip.txt")]: "hidden\n",
    [join(contentRoot, "tools", "tool.wasm")]: globalAccessorComponent,
    [join(contentRoot, "notes.markdown")]: "# Notes\n",
  };
  for (const [path, body] of Object.entries(files)) {
    await mkdir(join(path, ".."), { recursive: true });
    await writeFile(path, body);
  }

  const router = await createQIPRouter({ contentRoot, viewSource: true });
  const index = await router.get("/view-source");
  assert.equal(index.status, 200);
  assert.equal(index.headers.get("content-type"), "text/html; charset=utf-8");
  const html = new TextDecoder().decode(index.body);
  assert.match(html, /<a href="\/docs\/guide\.md">\/docs\/guide\.md<\/a>/);
  assert.match(html, /<a href="\/view-source\/recipes\/notes%20with%20space\.txt">notes with space\.txt<\/a>/);
  // Served modules link to their own path, from components or content.
  assert.match(html, /<a href="\/demo\/markdown\.wasm">demo\/markdown\.wasm<\/a>/);
  assert.match(html, /<a href="\/tools\/tool\.wasm">tools\/tool\.wasm<\/a>/);
  assert.match(html, /<a href="\/view-source\/components\/demo\/it%27s%20%3Ca&amp;b%3E\.txt">demo\/it&#39;s &lt;a&amp;b&gt;\.txt<\/a>/);
  assert.doesNotMatch(html, /hidden/);
  const zig = await router.get("/view-source/components/demo/main.zig");
  assert.equal(zig.headers.get("content-type"), "text/plain; charset=utf-8");
  assert.equal(new TextDecoder().decode(zig.body), "pub fn main() void {}\n");
  assert.equal((await router.get("/view-source/recipes/invalid-utf8")).headers.get("content-type"), "application/octet-stream");
  assert.equal((await router.get("/view-source/components/demo/markdown.wasm")).status, 404);

  const archive = Buffer.from(await router.warc());
  const goWarc = await execFileAsync(join(root, "qip"), ["router", "warc", "-C", contentRoot, "--view-source", "-o", "-"], { encoding: "buffer" });
  assertSameArchive(archive, goWarc.stdout);
  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  const output = join(await mkdtemp(join(tmpdir(), "qip-node-router-view-source-out-")), "site.warc");
  await execFileAsync(process.execPath, [cli, "warc", "-C", contentRoot, "--view-source", "-o", output]);
  assert.deepEqual(await readFile(output), archive);

  // Opt-in, and an error without a recipes directory.
  const plain = await createQIPRouter({ contentRoot });
  assert.equal((await plain.get("/view-source")).status, 404);
  assert.doesNotMatch(Buffer.from(await plain.warc()).toString("latin1"), /view-source/);
  await assert.rejects(createQIPRouter({ contentRoot, recipesRoot: join(contentRoot, "missing"), viewSource: true }), /--view-source requires a recipes directory/);
});

test("Node router renders <?start ...?> blocks before Kindred Routes and the WARC layer", async () => {
  // The full contract is in compliance/qip-router-partial-blocks.comply.wasm,
  // run against this router by test/qip-router-partial-blocks-node.mjs.
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-blocks-"));
  await mkdir(join(contentRoot, "_components"));
  await copyFile(
    join(root, "compliance", "qip-router-partial-blocks-fixtures", "to-html.wasm"),
    join(contentRoot, "_components", "to-html.wasm"),
  );
  await writeFile(join(contentRoot, "snippet.txt"), '<img src="/from-output.png">');
  await writeFile(join(contentRoot, "from-output.png"), "png");
  await writeFile(join(contentRoot, "page.html"), [
    "<h1>Page</h1>",
    '<?start name="snippet"?><qip-input src="/snippet.txt"></qip-input><qip-step src="/to-html.wasm"></qip-step><?end?>',
    "",
  ].join("\n"));

  const router = await createQIPRouter({ contentRoot });
  const page = await router.get("/page");
  assert.equal(new TextDecoder().decode(page.body), '<h1>Page</h1>\n<img src="/from-output.png">\n');
  // The block's own files are Kindred Routes; a link in its output is not.
  assert.deepEqual(await router.kindred("/page"), [
    { method: "GET", path: "/snippet.txt" },
    { method: "GET", path: "/to-html.wasm" },
  ]);
  // The whole-site WARC has the rendered page too.
  const archive = new TextDecoder().decode(await router.warc());
  assert.ok(archive.includes('<h1>Page</h1>\n<img src="/from-output.png">\n'));
  assert.ok(!archive.includes("<?start"));

  // A failing block fails the request and names its line in the page's file.
  await writeFile(join(contentRoot, "broken.html"), [
    "<h1>Broken</h1>",
    "<p>fine</p>",
    '<?start name="missing"?><qip-step src="/missing.wasm"></qip-step><?end?>',
  ].join("\n"));
  await router.reload();
  await assert.rejects(router.get("/broken"), /broken\.html:3: block "missing": step \/missing\.wasm is not a component or file in the site/);
});

test("Node router accepts uppercase HTML names and only follows lowercase dependency markup", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-kindred-case-"));
  await writeFile(join(contentRoot, "svg.html"), [
    '<svg viewBox="0 0 10 10"><defs><linearGradient id="g"><stop offset="0"/></linearGradient>',
    '<marker id="m" refX="1" markerWidth="2"/></defs></svg>',
    '<img src="/hero.png">',
  ].join("\n"));
  await writeFile(join(contentRoot, "upper-tag.html"), '<IMG src="/hero.png">');
  await writeFile(join(contentRoot, "upper-attribute.html"), '<img SRC="/hero.png">');
  await writeFile(join(contentRoot, "upper-relation.html"), '<link rel="STYLESHEET" href="/site.css">');
  await writeFile(join(contentRoot, "hero.png"), "png");
  await writeFile(join(contentRoot, "site.css"), "css");

  const router = await createQIPRouter({ contentRoot });
  assert.deepEqual(await router.kindred("/svg"), [{ method: "GET", path: "/hero.png" }]);
  // Uppercase names are allowed but not matched: src is still read from <IMG>, SRC is not.
  assert.deepEqual(await router.kindred("/upper-tag"), [{ method: "GET", path: "/hero.png" }]);
  assert.deepEqual(await router.kindred("/upper-attribute"), []);
  await assert.rejects(router.kindred("/upper-relation"), /non-lowercase link rel token STYLESHEET/);
});

test("Node router rejects globals used in place of accessor functions", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-global-"));
  const recipeRoot = join(contentRoot, "_recipes", "text", "plain");
  await mkdir(recipeRoot, { recursive: true });
  await writeFile(join(contentRoot, "index.txt"), "hello\n");
  await writeFile(join(recipeRoot, "10-global-accessor.wasm"), globalAccessorComponent);
  await assert.rejects(
    createQIPRouter({ contentRoot }),
    /Wasm module must export input_ptr\(\) -> i32/,
  );
});

test("Node router reports Content component rejection", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-rejection-"));
  const recipeRoot = join(contentRoot, "_recipes", "text", "plain");
  await mkdir(recipeRoot, { recursive: true });
  await writeFile(join(contentRoot, "index.txt"), "49927398717");
  await copyFile(
    join(root, "text", "luhn.wasm"),
    join(recipeRoot, "10-luhn.wasm"),
  );
  const router = await createQIPRouter({ contentRoot });
  await assert.rejects(
    router.resolve("GET", "/index.txt"),
    /text\/plain\/10-luhn\.wasm rejected input at input offset 11/,
  );
});

// From wat2wasm: a WARC recipe that rewrites the first "utf-8" in archives under
// 2000 bytes to "UTF-8", so its output depends on how many records it sees.
const smallArchiveUppercaseCharset = Buffer.from(
  "AGFzbQEAAAABCgJgAAF/YAF/AX4DBgUAAAAAAQUDAQACB1EGBm1lbW9yeQIACWlucHV0X3B0cgAAD2lucHV0X2J5dGVzX2NhcAABCm91dHB1dF9wdHIAAhBvdXRwdXRfYnl0ZXNfY2FwAAMGcmVuZGVyAAQKawUEAEEACwYAQYCABAsEAEEACwYAQYCABAtRAQF/IABB0A9JBEACQANAIAFBBWogAEsNASABKAIAQfXomesCRiABQQRqLQAAQThGcQRAIAFB1aiZ6gI2AgAMAgsgAUEBaiEBDAALCwsgAK0L",
  "base64",
);

// From wat2wasm: a WARC recipe that traps on archives of 1000 to 1999 bytes,
// which here means two records, and passes others through unchanged.
const smallArchiveTrap = Buffer.from(
  "AGFzbQEAAAABCgJgAAF/YAF/AX4DBgUAAAAAAQUDAQACB1EGBm1lbW9yeQIACWlucHV0X3B0cgAAD2lucHV0X2J5dGVzX2NhcAABCm91dHB1dF9wdHIAAhBvdXRwdXRfYnl0ZXNfY2FwAAMGcmVuZGVyAAQKMAUEAEEACwYAQYCABAsEAEEACwYAQYCABAsWACAAQegHTyAAQdAPSXEEQAALIACtCw==",
  "base64",
);

// From wat2wasm: a WARC recipe that loops forever on archives of 1000 to 1999
// bytes, which here means two records, and passes others through unchanged.
const smallArchiveLoop = Buffer.from(
  "AGFzbQEAAAABCgJgAAF/YAF/AX4DBgUAAAAAAQUDAQACB1EGBm1lbW9yeQIACWlucHV0X3B0cgAAD2lucHV0X2J5dGVzX2NhcAABCm91dHB1dF9wdHIAAhBvdXRwdXRfYnl0ZXNfY2FwAAMGcmVuZGVyAAQKNAUEAEEACwYAQYCABAsEAEEACwYAQYCABAsaACAAQegHTyAAQdAPSXEEQANADAALCyAArQs=",
  "base64",
);

async function kindredCheckSite(pageNames, recipe = smallArchiveUppercaseCharset) {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-check-kindred-"));
  const recipeRoot = join(contentRoot, "_recipes", "application", "warc");
  await mkdir(recipeRoot, { recursive: true });
  await writeFile(join(recipeRoot, "10-small-archive-recipe.wasm"), recipe);
  const filler = "<p>" + "x".repeat(200) + "</p>";
  await writeFile(join(contentRoot, "index.html"), `<h1>Home</h1>${filler}`);
  for (const name of pageNames) await writeFile(join(contentRoot, `${name}.html`), `<h1>${name}</h1>${filler}`);
  return contentRoot;
}

// Each Kindred Routes archive starts with "/", so only "/" has its own record
// rewritten. Every .html alias is checked as its own page.
const kindredCheckFailure =
  "1 of 12 pages differ when WARC recipes see only their Kindred Routes:\n" +
  '  /: header content-type is "text/html; charset=utf-8" in whole-site WARC, "text/html; charset=UTF-8" with only Kindred Routes';

test("Node router warc --check-kindred passes when pages match their Kindred Routes output", async () => {
  const router = await createQIPRouter({ contentRoot: await kindredCheckSite([]) });
  const checked = await router.warc({ checkKindred: true });
  assert.deepEqual(checked, await router.warc());
  assert.match(new TextDecoder().decode(checked), /charset=UTF-8/);
});

test("Node router warc --check-kindred reports pages whose output depends on other routes", async () => {
  const router = await createQIPRouter({ contentRoot: await kindredCheckSite(["a", "b", "c", "d", "e"]) });
  assert.doesNotMatch(new TextDecoder().decode(await router.warc()), /charset=UTF-8/);
  await assert.rejects(router.warc({ checkKindred: true }), { message: kindredCheckFailure });
});

test("Node router warc --check-kindred reports every page whose WARC recipes trap", async () => {
  const router = await createQIPRouter({ contentRoot: await kindredCheckSite(["a", "b", "c", "d", "e"], smallArchiveTrap) });
  await router.warc();
  const error = await router.warc({ checkKindred: true }).then(() => null, (failure) => failure);
  const [summary, ...lines] = error.message.split("\n");
  // Only "/" has a one-record Kindred Routes archive, since "/index.html" also
  // gets "/" as its parent. Each trap replaces the worker's instances, so every
  // other page is still checked.
  assert.equal(summary, "11 of 12 pages differ when WARC recipes see only their Kindred Routes:");
  assert.equal(lines.length, 11);
  for (const line of lines) assert.match(line, /^  \/\S+: WARC recipes failed with only Kindred Routes: unreachable$/);
});

test("Node router warc --check-kindred stops the whole check when a page times out", async () => {
  const router = await createQIPRouter({ contentRoot: await kindredCheckSite(["a", "b", "c", "d", "e"], smallArchiveLoop) });
  await router.warc();
  // Only the first page to time out is reported. If a worker were left
  // looping, this test file would never exit.
  await assert.rejects(router.warc({ checkKindred: true, kindredPageTimeoutMs: 200 }), {
    message: /^Kindred Routes check stopped: \/\S+: WARC recipes did not finish within 200ms$/,
  });
});

test("Node router CLI warc --check-kindred exits non-zero on a difference", async () => {
  const contentRoot = await kindredCheckSite(["a", "b", "c", "d", "e"]);
  const output = join(await mkdtemp(join(tmpdir(), "qip-node-router-check-kindred-out-")), "site.warc");
  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  await execFileAsync(process.execPath, [cli, "warc", "-C", contentRoot, "-o", output]);
  await assert.rejects(
    execFileAsync(process.execPath, [cli, "warc", "-C", contentRoot, "--check-kindred", "-o", output]),
    { code: 1, stderr: `${kindredCheckFailure}\n` },
  );
});

test("Node router CLI takes its content directory from -C, --cwd, or the current directory", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-cwd-"));
  await writeFile(join(contentRoot, "about.md"), "# About\n");
  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  const listed = (result) => result.stdout.split("\n").filter(Boolean).map((line) => line.split("\t")[1]);
  assert.deepEqual(listed(await execFileAsync(process.execPath, [cli, "list"], { cwd: contentRoot })), ["/about", "/about", "/about.md", "/about.md"]);
  assert.deepEqual(listed(await execFileAsync(process.execPath, [cli, "list", "-C", contentRoot])), ["/about", "/about", "/about.md", "/about.md"]);
  assert.deepEqual(listed(await execFileAsync(process.execPath, [cli, "list", "--cwd", contentRoot])), ["/about", "/about", "/about.md", "/about.md"]);
  assert.match((await execFileAsync(process.execPath, [cli, "get", "-C", contentRoot, "/about.md"])).stdout, /^# About/);

  for (const [args, suggestion] of [
    [["get", contentRoot, "/about"], `qip-router get -C ${contentRoot} /about`],
    [["get", "."], "qip-router get -C . /"],
    [["list", contentRoot], `qip-router list -C ${contentRoot}`],
    [["warc", contentRoot, "-o", "-"], `qip-router warc -C ${contentRoot}`],
  ]) {
    await assert.rejects(execFileAsync(process.execPath, [cli, ...args], { cwd: contentRoot }), (error) => {
      assert.equal(error.code, 1);
      assert.match(error.stderr, /no longer takes the content directory as an argument/);
      assert.ok(error.stderr.includes(suggestion), error.stderr);
      return true;
    });
  }

  for (const args of [["get", "about"], ["head", "about.md"], ["kindred", "missing/page"]]) {
    await assert.rejects(execFileAsync(process.execPath, [cli, ...args], { cwd: contentRoot }), (error) => {
      assert.equal(error.code, 1);
      assert.ok(error.stderr.includes(`request path must start with "/": "${args[1]}"`), error.stderr);
      return true;
    });
  }
});

test("Node router warc --host sets the origin of every WARC-Target-URI", async () => {
  const contentRoot = await fixtureSite();
  const router = await createQIPRouter({ contentRoot });
  const targets = (archive) => [...new TextDecoder().decode(archive).matchAll(/^WARC-Target-URI: (.*)\r$/gm)].map((match) => match[1]);

  const defaults = targets(await router.warc());
  assert.ok(defaults.length > 0);
  for (const target of defaults) assert.match(target, /^http:\/\/qip\.local\//);

  const https = targets(await router.warc({ host: "https://example.com/" }));
  assert.deepEqual(https, defaults.map((target) => target.replace("http://qip.local", "https://example.com")));
  assert.deepEqual(targets(await router.warc({ host: "example.com" })), defaults.map((target) => target.replace("qip.local", "example.com")));
  for (const host of ["", "example.com/path", "ftp://example.com", "https://example.com/path"]) {
    await assert.rejects(router.warc({ host }), /host/);
  }

  // The Kindred Routes check builds its archives under the same origin.
  const kindred = await createQIPRouter({ contentRoot: await kindredCheckSite([]) });
  assert.deepEqual(await kindred.warc({ host: "https://example.com", checkKindred: true }), await kindred.warc({ host: "https://example.com" }));

  const output = join(await mkdtemp(join(tmpdir(), "qip-node-router-host-out-")), "site.warc");
  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  await execFileAsync(process.execPath, [cli, "warc", "-C", contentRoot, "--host", "https://example.com", "-o", output]);
  assert.deepEqual(targets(await readFile(output)), https);
});

test("Node router warc takes its origin from the site's CNAME file", async () => {
  const contentRoot = await fixtureSite();
  await writeFile(join(contentRoot, "CNAME"), "example.com\n");
  await mkdir(join(contentRoot, "nested"));
  await writeFile(join(contentRoot, "nested", "CNAME"), "nested.example\n");
  const router = await createQIPRouter({ contentRoot });
  const targets = (archive) => [...new TextDecoder().decode(archive).matchAll(/^WARC-Target-URI: (.*)\r$/gm)].map((match) => match[1]);

  // The root CNAME is build metadata, not a route. Nested ones are content.
  const listed = (await router.list()).map((entry) => entry.path);
  assert.ok(!listed.includes("/CNAME"));
  assert.ok(listed.includes("/nested/CNAME"));
  assert.equal((await router.resolve("GET", "/CNAME")).status, 404);

  const archive = await router.warc();
  const cname = targets(archive);
  assert.ok(cname.length > 0);
  for (const target of cname) assert.match(target, /^https:\/\/example\.com\//);
  assert.ok(!cname.includes("https://example.com/CNAME"));
  assert.ok(cname.includes("https://example.com/nested/CNAME"));
  assert.deepEqual(targets(await router.warc({ host: "qip.local" })), cname.map((target) => target.replace("https://example.com", "http://qip.local")));

  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  const output = join(await mkdtemp(join(tmpdir(), "qip-node-router-cname-out-")), "site.warc");
  await execFileAsync(process.execPath, [cli, "warc", "-C", contentRoot, "-o", output]);
  assert.deepEqual(await readFile(output), Buffer.from(archive));
  const goWarc = await execFileAsync(join(root, "qip"), ["router", "warc", "-C", contentRoot, "-o", "-"], { encoding: "buffer" });
  assertSameArchive(Buffer.from(archive), goWarc.stdout);

  await writeFile(join(contentRoot, "CNAME"), "https://example.com\n");
  await assert.rejects(router.warc(), /bare domain/);
});

test("Node and Go routers produce identical page and full-site WARC bytes", async () => {
  const router = await createQIPRouter({ contentRoot: "site", recipesRoot: "recipes" });
  const nodePage = await router.resolve("GET", "/docs/router");
  const goPage = await execFileAsync(
    join(root, "qip"),
    ["router", "get", "-C", "site", "/docs/router", "--recipes", "recipes"],
    { encoding: "buffer", maxBuffer: 2 * 1024 * 1024 },
  );
  assert.deepEqual(Buffer.from(nodePage.body), goPage.stdout);

  const search = await router.resolve("GET", "/search/v1/index/c.csv");
  assert.equal(search.status, 200);
  assert.match(new TextDecoder().decode(search.body), /^term,target,weight\nc,/);

  const nodeWarc = await router.warc();
  const goWarc = await execFileAsync(
    join(root, "qip"),
    ["router", "warc", "-C", "site", "--recipes", "recipes", "-o", "-"],
    { encoding: "buffer", maxBuffer: 128 * 1024 * 1024 },
  );
  assertSameArchive(Buffer.from(nodeWarc), goWarc.stdout);

  // The derived build is cached under qip.local, so another host builds afresh.
  const nodeHostWarc = Buffer.from(await router.warc({ host: "https://example.com" }));
  const goHostWarc = await execFileAsync(
    join(root, "qip"),
    ["router", "warc", "-C", "site", "--recipes", "recipes", "--host", "https://example.com", "-o", "-"],
    { encoding: "buffer", maxBuffer: 128 * 1024 * 1024 },
  );
  assertSameArchive(nodeHostWarc, goHostWarc.stdout);
  assert.match(nodeHostWarc.toString("latin1"), /<meta property="og:image" content="https:\/\/example\.com\//);
  // The site serves the router .wasm files themselves, which hold
  // http://qip.local as their built-in default origin. Every other record
  // must use the requested host.
  const leaks = nodeHostWarc.toString("latin1").split(/(?=WARC\/1\.1\r\n)/)
    .filter((record) => record.includes("http://qip.local"))
    .map((record) => /^WARC-Target-URI: (\S+)\r$/m.exec(record)?.[1] ?? "(no target URI)")
    .filter((target) => !target.endsWith(".wasm"));
  assert.deepEqual(leaks, []);
});

test("Node router waits for the full-site WARC build for missing paths in derived directories", async () => {
  const router = await createQIPRouter({ contentRoot: "site", recipesRoot: "recipes" });
  // /_og/index.png is found from the home page. /_og/docs.png is not, but is
  // in the same directory, so it waits for the full-site build.
  const docs = await router.resolve("GET", "/_og/docs.png");
  assert.equal(docs.status, 200);
  assert.equal(docs.headers.get("content-type"), "image/png");
  assert.deepEqual([...docs.body.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

  const nested = await router.resolve("HEAD", "/_og/docs/comply.png");
  assert.equal(nested.status, 200);
  assert.equal(nested.body.byteLength, 0);

  const missing = await router.resolve("GET", "/_og/nope.png");
  assert.equal(missing.status, 404);
  assert.match(
    new TextDecoder().decode(missing.body),
    /^404 page not found\n\nfull-site WARC build finished in \d+ms without producing \/_og\/nope\.png \(\d+ derived routes\)\n$/,
  );

  const typo = await router.resolve("GET", "/typo");
  assert.equal(typo.status, 404);
  assert.equal(new TextDecoder().decode(typo.body), "404 page not found\n");
});

test("content filter routes include paths minus exclude paths and skips dot paths", () => {
  const filter = createContentFilter({ include: ["blog", "./docs/"], exclude: ["blog/drafts"] });
  const cases = {
    "blog.md": true,
    "blog/post.md": true,
    "blog/drafts.md": false,
    "blog/drafts/wip.md": false,
    "blogroll.md": false,
    "docs/router.md": true,
    "index.md": false,
    "blog/.DS_Store": false,
  };
  for (const [relPath, want] of Object.entries(cases)) assert.equal(filter.allows(relPath), want, relPath);
  assert.equal(createContentFilter({ exclude: ["blog/drafts"] }).allows(".env"), false);
  assert.equal(createContentFilter({ include: [".well-known"] }).allows(".well-known/security.txt"), true);
  assert.equal(createContentFilter().allows(".env"), true);
  assert.throws(() => createContentFilter({ include: ["../x"] }), /must not leave the content root/);
});

test("Node and Go routers filter content but keep filtered-out parent layouts", async () => {
  const contentRoot = await mkdtemp(join(tmpdir(), "qip-node-router-filter-"));
  await mkdir(join(contentRoot, "blog", "drafts"), { recursive: true });
  await writeFile(join(contentRoot, "index.md"), "# Home\n");
  await writeFile(
    join(contentRoot, "blog.md"),
    "# Blog\n\n<qip-main-layout>\n<nav><a href=\"/blog\">Blog</a></nav>\n<slot></slot>\n</qip-main-layout>\n",
  );
  await writeFile(join(contentRoot, "blog", "post.md"), "# Post\n");
  await writeFile(join(contentRoot, "blog", "drafts", "wip.md"), "# Draft\n");
  await writeFile(join(contentRoot, ".env"), "SECRET=1\n");
  const recipesRoot = join(root, "site", "_recipes");
  const router = await createQIPRouter({ contentRoot, recipesRoot, include: ["blog/post"], exclude: ["blog/drafts"] });

  assert.deepEqual(router.list().filter((entry) => entry.method === "GET").map((entry) => entry.path), ["/blog/post", "/blog/post.md"]);
  assert.equal((await router.get("/blog/drafts/wip")).status, 404);
  assert.equal((await router.get("/blog")).status, 404);
  assert.match(new TextDecoder().decode((await router.get("/blog/post")).body), /<qip-main-layout>/);
  assert.deepEqual((await router.kindred("/blog/post")).map((entry) => entry.path), ["/", "/blog"]);

  const nodeWarc = Buffer.from(await router.warc({ checkKindred: true }));
  const text = nodeWarc.toString("latin1");
  assert.match(text, /WARC-Target-URI: http:\/\/qip\.local\/blog\/post\r\n/);
  assert.doesNotMatch(text, /WARC-Target-URI: http:\/\/qip\.local\/blog\r\n/);
  assert.doesNotMatch(text, /Draft|SECRET/);
  const goWarc = await execFileAsync(
    join(root, "qip"),
    ["router", "warc", "-C", contentRoot, "--recipes", recipesRoot, "--include", "blog/post", "--exclude", "blog/drafts", "-o", "-"],
    { encoding: "buffer", maxBuffer: 16 * 1024 * 1024 },
  );
  assertSameArchive(nodeWarc, goWarc.stdout);
});

// assert.deepEqual on two large Buffers renders a full diff and exhausts the heap.
function assertSameArchive(actual, expected) {
  if (actual.equals(expected)) return;
  let offset = 0;
  while (offset < actual.length && actual[offset] === expected[offset]) offset++;
  const recordStart = Math.max(0, actual.lastIndexOf("WARC/1.1\r\n", offset));
  const excerpt = (bytes) => bytes.subarray(recordStart, Math.min(offset + 64, bytes.length)).toString("latin1");
  assert.fail(
    `WARC bytes differ at offset ${offset} (Node ${actual.length} bytes, Go ${expected.length} bytes)\n` +
    `--- Node\n${excerpt(actual)}\n--- Go\n${excerpt(expected)}`,
  );
}

function wasmChecker(name) {
  return join(root, "application", "wasm", `${name}.wasm`);
}

async function addWasmCheck(contentRoot, name, fileName = `${name}.wasm`) {
  await mkdir(join(contentRoot, "_wasm_checks"), { recursive: true });
  await copyFile(wasmChecker(name), join(contentRoot, "_wasm_checks", fileName));
}

test("Node router loads a site whose recipes and components pass its Wasm checks", async () => {
  const contentRoot = await fixtureSite();
  await addWasmCheck(contentRoot, "wasm-memory-resumable");
  // A leading - disables a check that would fail.
  await addWasmCheck(contentRoot, "wasm-bounded-loops", "-wasm-bounded-loops.wasm");
  await writeFile(join(contentRoot, "_wasm_checks", "README.txt"), "not a check\n");
  const router = await createQIPRouter({ contentRoot });
  assert.equal(router.wasmChecksRoot, join(contentRoot, "_wasm_checks"));
  assert.match(new TextDecoder().decode((await router.get("/")).body), /<h1>Home<\/h1>/);
  assert.equal((await router.get("/demo/markdown.wasm")).status, 200);
  assert.equal((await router.get("/_wasm_checks/wasm-memory-resumable.wasm")).status, 404);
  assert.ok(!router.list().some((entry) => entry.path.includes("_wasm_checks")));
});

test("Node router lists every module that fails a Wasm check", async () => {
  const contentRoot = await fixtureSite();
  await addWasmCheck(contentRoot, "wasm-bounded-loops");
  await addWasmCheck(contentRoot, "wasm-strict-profile");
  await addWasmCheck(contentRoot, "wasm-memory-resumable");
  const error = await createQIPRouter({ contentRoot }).then(() => null, (failure) => failure);
  assert.ok(error, "expected the load to fail");
  // Two checks fail for each of the two copies of the Markdown recipe.
  assert.match(error.message, /^4 Wasm check failures in /);
  for (const module of ["_components/demo/markdown.wasm", "_recipes/text/markdown/10-markdown-basic.wasm"]) {
    for (const check of ["wasm-bounded-loops.wasm", "wasm-strict-profile.wasm"]) {
      assert.ok(error.message.includes(`${module}: ${check} rejected input`), `${module} ${check}\n${error.message}`);
      assert.match(error.message, new RegExp(`qip run -i \\S*${module.replaceAll(".", "\\.")} -- \\S*_wasm_checks/${check.replaceAll(".", "\\.")}`));
    }
  }
  assert.doesNotMatch(error.message, /wasm-memory-resumable\.wasm rejected/);
});

test("Node router Wasm checks must pass their input through unchanged", async () => {
  const contentRoot = await fixtureSite();
  await addWasmCheck(contentRoot, "wasm-counts");
  await assert.rejects(
    createQIPRouter({ contentRoot }),
    /wasm-counts\.wasm returned different bytes; a Wasm check must return its input unchanged/,
  );
});

test("Node router rejects Wasm checks that do not load or are nested", async () => {
  const contentRoot = await fixtureSite();
  await mkdir(join(contentRoot, "_wasm_checks"));
  await copyFile(
    join(root, "recipes", "text", "markdown", "10-markdown-basic.wasm"),
    join(contentRoot, "_wasm_checks", "markdown.wasm"),
  );
  await assert.rejects(
    createQIPRouter({ contentRoot }),
    /Wasm check \S*markdown\.wasm does not load: declares input text\/markdown, not application\/wasm/,
  );

  const nested = await fixtureSite();
  await mkdir(join(nested, "_wasm_checks", "recipes"), { recursive: true });
  await assert.rejects(createQIPRouter({ contentRoot: nested }), /must be flat, but has subdirectory recipes/);
});

test("Node router keeps serving when a reload fails its Wasm checks", async () => {
  const contentRoot = await fixtureSite();
  const router = await createQIPRouter({ contentRoot });
  await writeFile(join(contentRoot, "new.md"), "# New\n");
  await addWasmCheck(contentRoot, "wasm-bounded-loops");
  // The checker points at the unproven loop opcode, and the router names its function.
  await assert.rejects(router.reload(), /wasm-bounded-loops\.wasm rejected input at input offset \d+ with mode 0 in function \d+/);
  assert.equal((await router.get("/new")).status, 404, "the failed reload must not replace the routes");
  assert.equal((await router.get("/docs/guide")).status, 200);
});

test("Node router checks a component again when it changes after load", async () => {
  const contentRoot = await fixtureSite();
  await addWasmCheck(contentRoot, "wasm-memory-resumable");
  const router = await createQIPRouter({ contentRoot });
  assert.equal((await router.get("/demo/markdown.wasm")).status, 200);
  // contrast keeps its uniforms in mutable globals, so it is not memory-resumable.
  await copyFile(join(root, "components", "rgba", "contrast.wasm"), join(contentRoot, "_components", "demo", "markdown.wasm"));
  await assert.rejects(router.get("/demo/markdown.wasm"), /wasm-memory-resumable\.wasm rejected input/);
});

test("Node router CLI takes --wasm-checks", async () => {
  const contentRoot = await fixtureSite();
  const checks = await mkdtemp(join(tmpdir(), "qip-node-router-wasm-checks-"));
  await copyFile(wasmChecker("wasm-bounded-loops"), join(checks, "wasm-bounded-loops.wasm"));
  const cli = join(root, "npm", "qip-router", "qip-router.mjs");
  await assert.rejects(
    execFileAsync(process.execPath, [cli, "list", "-C", contentRoot, "--wasm-checks", checks]),
    (error) => /2 Wasm check failures/.test(error.stderr),
  );
  const listed = await execFileAsync(process.execPath, [cli, "list", "-C", contentRoot]);
  assert.match(listed.stdout, /\/demo\/markdown\.wasm/);
});

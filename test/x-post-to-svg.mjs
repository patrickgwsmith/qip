import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { deflateSync } from "node:zlib";
import test from "node:test";
import { decodeRenderResult } from "./lib/content-component-host.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const fixtures = "test/fixtures/x-post-from-html/";
const [extractorWasm, layoutWasm, relatedWasm, imageUrlsWasm, rasterizerWasm, thorvgWasm, fixture, quoteFixture, pollFixture] = await Promise.all([
  readFile("text/html/x-post-from-html.wasm"),
  readFile("application/json/x-post-to-svg.wasm"),
  readFile("multipart/related/x-post-to-svg-inter-paths.wasm"),
  readFile("application/json/x-post-image-urls.wasm"),
  readFile("image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm"),
  readFile("image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm"),
  readFile(`${fixtures}nasa-2119833829389041896.html`),
  readFile(`${fixtures}elonmusk-2119812607117062451-quote.html`),
  readFile(`${fixtures}mattpocockuk-1925021766793019888-poll.html`),
]);

async function load(wasm) {
  return (await WebAssembly.instantiate(wasm, {})).instance.exports;
}

function readString(exports, ptrName, sizeName) {
  return decoder.decode(
    new Uint8Array(exports.memory.buffer, exports[ptrName](), exports[sizeName]()),
  );
}

function run(exports, input) {
  const bytes = typeof input === "string" ? encoder.encode(input) : input;
  assert.ok(bytes.byteLength <= (exports.input_utf8_cap ?? exports.input_bytes_cap)());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), bytes.byteLength).set(bytes);
  const result = decodeRenderResult(exports.render(bytes.byteLength));
  if (result.failed) {
    const modes = exports.failure_modes_per_input_offset();
    return { offset: Math.floor(result.value / modes), mode: result.value % modes };
  }
  return new Uint8Array(exports.memory.buffer, result.outputPointer, result.value).slice();
}

async function postJson(page = fixture) {
  return run(await load(extractorWasm), page);
}

function texts(svg) {
  return [...svg.matchAll(/<text [^>]*>([^<]*)<\/text>/g)].map((m) => m[1]);
}

test("x-post-to-svg declares JSON input and SVG output", async () => {
  const exports = await load(layoutWasm);
  assert.equal(readString(exports, "input_content_type_ptr", "input_content_type_size"), "application/json");
  assert.equal(readString(exports, "output_content_type_ptr", "output_content_type_size"), "image/svg+xml");
  assert.equal(exports.failure_modes_per_input_offset(), 3);
  assert.equal(exports.uniform_set_width(10), 280);
  assert.equal(exports.uniform_set_width(5000), 1200);
  assert.equal(exports.uniform_set_scale(0), 1);
  assert.equal(exports.uniform_set_dark(7), 1);
  assert.equal(exports.uniform_set_utc_offset_minutes(-300n), -300n);
  assert.equal(exports.uniform_set_utc_offset_minutes(5000n), 1440n);
});

test("x-post-to-svg lays out the extracted fixture post", async () => {
  const exports = await load(layoutWasm);
  exports.uniform_set_width(390);
  exports.uniform_set_scale(2);
  const svg = decoder.decode(run(exports, await postJson()));
  assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="780" height="948" viewBox="0 0 390 474"/);
  const texts = [...svg.matchAll(/<text [^>]*>([^<]*)<\/text>/g)].map((m) => m[1]);
  assert.deepEqual(texts.slice(0, 4), [
    "NASA",
    "@NASA",
    "The weekend ends. The mission keeps going.",
    "This is what American ambition looks like.",
  ]);
  assert.ok(texts.includes("4:45 PM · Nov 9, 2026"));
  assert.ok(texts.includes("1.1M"));
  assert.ok(texts.includes("Bookmarks"));
  assert.ok(texts.every((t) => !t.startsWith(" ")));

  // Uniforms reset after each render: the next call uses the defaults.
  const again = decoder.decode(run(exports, await postJson()));
  assert.match(again, /^<svg [^>]*width="550"/);
});

test("x-post-to-svg output rasterizes to a KTX2 frame of the declared size", async () => {
  const layout = await load(layoutWasm);
  layout.uniform_set_width(390);
  layout.uniform_set_scale(2);
  const svg = run(layout, await postJson());
  const ktx2 = run(await load(rasterizerWasm), svg);
  assert.ok(ktx2 instanceof Uint8Array);
  const view = new DataView(ktx2.buffer, ktx2.byteOffset);
  assert.equal(view.getUint32(20, true), 780);
  assert.equal(view.getUint32(24, true), 948);
});

test("x-post-to-svg rejects bad input and recovers", async () => {
  const exports = await load(layoutWasm);
  assert.deepEqual(run(exports, '{"text":"hi",'), { offset: 13, mode: 0 });
  assert.deepEqual(run(exports, '{"text":"hi"}'), { offset: 0, mode: 1 });
  const svg = decoder.decode(run(exports, '{"text":"hi","author":{"screen_name":"a"}}'));
  assert.match(svg, />hi<\/text>/);
});

test("x-post-to-svg draws a quoted post and a poll from real pages", async () => {
  const exports = await load(layoutWasm);
  exports.uniform_set_width(390);
  const quote = texts(decoder.decode(run(exports, await postJson(quoteFixture))));
  assert.ok(quote.includes("Project Crystal Sun"));
  assert.ok(quote.includes("Sawyer Merritt"));
  assert.ok(quote.includes("@SawyerMerritt · Nov 9"));

  exports.uniform_set_utc_offset_minutes(600n);
  const poll = texts(decoder.decode(run(exports, await postJson(pollFixture))));
  assert.ok(poll.includes("Software quality"));
  assert.ok(poll.includes("43.8%"));
  assert.ok(poll.includes("3,289 votes · Final results"));
  // The post was made at 02:52 UTC on May 21, which is 12:52 PM at UTC+10.
  assert.ok(poll.includes("12:52 PM · May 21, 2025"));
});

test("x-post-image-urls lists the images to fetch", async () => {
  const exports = await load(imageUrlsWasm);
  assert.equal(readString(exports, "input_content_type_ptr", "input_content_type_size"), "application/json");
  assert.equal(readString(exports, "output_content_type_ptr", "output_content_type_size"), "text/plain");
  assert.equal(exports.uniform_set_width, undefined);
  const lines = decoder.decode(run(exports, await postJson(quoteFixture))).trimEnd().split("\n");
  assert.deepEqual(lines.map((line) => line.split("\t")[1]), [
    "image/jpeg;role=avatar",
    "image/jpeg;role=quote-avatar",
    "image/jpeg;role=quote-media1",
  ]);
  assert.match(lines[0], /^https:\/\/pbs\.twimg\.com\/profile_images\/.*_reasonably_small\.jpg\t/);
  const nasa = decoder.decode(run(exports, await postJson())).trimEnd().split("\n");
  assert.deepEqual(nasa.slice(2), [
    "https://abs-0.twimg.com/emoji/v2/svg/1f1fa-1f1f8.svg\timage/svg+xml;role=emoji-1f1fa-1f1f8",
    "https://abs-0.twimg.com/emoji/v2/svg/1f680.svg\timage/svg+xml;role=emoji-1f680",
  ]);
});

function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit += 1) crc = crc & 1 ? 0xedb88320 ^ (crc >>> 1) : crc >>> 1;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const out = Buffer.alloc(12 + data.length);
  out.writeUInt32BE(data.length, 0);
  out.write(type, 4, "latin1");
  data.copy(out, 8);
  out.writeUInt32BE(crc32(out.subarray(4, 8 + data.length)), 8 + data.length);
  return out;
}

// A solid RGBA8 PNG.
function solidPng(side, rgba) {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(side, 0);
  header.writeUInt32BE(side, 4);
  header[8] = 8;
  header[9] = 6;
  const row = [0, ...Array.from({ length: side }, () => rgba).flat()];
  const rows = Buffer.from(Array.from({ length: side }, () => row).flat());
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    pngChunk("IHDR", header),
    pngChunk("IDAT", deflateSync(rows)),
    pngChunk("IEND", Buffer.alloc(0)),
  ]);
}

function relatedBody(boundary, root, parts) {
  const chunks = [Buffer.from(`--${boundary}\r\nContent-Type: application/json\r\n\r\n`), Buffer.from(root)];
  for (const [type, bytes] of parts) {
    chunks.push(Buffer.from(`\r\n--${boundary}\r\nContent-Type: ${type}\r\n\r\n`), Buffer.from(bytes));
  }
  chunks.push(Buffer.from(`\r\n--${boundary}--\r\n`));
  return new Uint8Array(Buffer.concat(chunks));
}

test("x-post-to-svg-inter-paths embeds images and draws through ThorVG", async () => {
  const exports = await load(relatedWasm);
  const declared = readString(exports, "input_content_type_ptr", "input_content_type_size");
  assert.equal(declared, 'multipart/related;type="application/json";boundary=uuid-00000000-0000-0000-0000-000000000000');
  assert.equal(exports.input_utf8_cap, undefined);
  assert.equal(readString(exports, "output_content_type_ptr", "output_content_type_size"), "image/svg+xml");

  // Hosts may patch the boundary UUID; the component must read the slot.
  const uuid = "0123abcd-4567-89ef-0123-456789abcdef";
  const slot = exports.input_content_type_ptr() + declared.length - uuid.length;
  new Uint8Array(exports.memory.buffer, slot, uuid.length).set(encoder.encode(uuid));
  const red = solidPng(8, [255, 0, 0, 255]);
  const emoji = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 36 36"><circle cx="18" cy="18" r="18" fill="#00ff00"/></svg>';
  const body = relatedBody(`uuid-${uuid}`, await postJson(), [
    ["image/png;role=avatar", red],
    ["image/svg+xml;role=emoji-1f680", emoji],
  ]);
  exports.uniform_set_width(390);
  exports.uniform_set_scale(2);
  const svg = decoder.decode(run(exports, body));
  assert.doesNotMatch(svg, /<text/);
  assert.match(svg, /<g fill="#0f1419" transform="translate\(/);
  assert.equal(svg.match(/<image /g).length, 2);
  assert.match(svg, /href="data:image\/png;base64,/);
  assert.match(svg, /href="data:image\/svg\+xml;base64,/);

  const thorvg = await load(thorvgWasm);
  const ktx2 = run(thorvg, encoder.encode(svg));
  assert.ok(ktx2 instanceof Uint8Array);
  const view = new DataView(ktx2.buffer, ktx2.byteOffset);
  const width = view.getUint32(20, true);
  assert.equal(width, 780);
  const pixel = (x, y) => Array.from(ktx2.subarray(224 + (y * width + x) * 4, 224 + (y * width + x) * 4 + 4));
  // The avatar is the red PNG; the square avatar's centre is at (36, 32) points.
  assert.deepEqual(pixel(72, 64), [255, 0, 0, 255]);

  // The old boundary no longer frames the input.
  assert.deepEqual(run(exports, relatedBody("uuid-00000000-0000-0000-0000-000000000000", await postJson(), [])), { offset: 0, mode: 0 });
});

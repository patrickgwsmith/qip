import { decodeRenderResult } from "./lib/content-component-host.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const wasmBytes = await readFile(new URL("../application/warc/warc-check-csp.wasm", import.meta.url));

const BLOCKED_URL = 0;
const BLOCKED_INLINE = 1;
const MISSING_POLICY = 2;
const MALFORMED_WARC = 3;

const POLICY =
  "default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://cdn.usefathom.com; " +
  "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https://cdn.usefathom.com; " +
  "media-src 'self' blob:; worker-src 'self' blob:; frame-src 'self' blob:; object-src 'none'; base-uri 'self'";

function response(target, body, { policy = POLICY, status = "200 OK", contentType = "text/html" } = {}) {
  const policyHeader = policy == null ? "" : `Content-Security-Policy: ${policy}\r\n`;
  const payload = Buffer.from(`HTTP/1.1 ${status}\r\nContent-Type: ${contentType}\r\n${policyHeader}\r\n${body}`);
  return Buffer.concat([
    Buffer.from(
      "WARC/1.1\r\n" +
        "WARC-Type: response\r\n" +
        `WARC-Target-URI: ${target}\r\n` +
        "Content-Type: application/http; msgtype=response\r\n" +
        `Content-Length: ${payload.length}\r\n\r\n`,
    ),
    payload,
    Buffer.from("\r\n\r\n"),
  ]);
}

async function instantiate() {
  const { instance } = await WebAssembly.instantiate(wasmBytes);
  return instance.exports;
}

function render(wasm, input) {
  new Uint8Array(wasm.memory.buffer, wasm.input_ptr(), input.length).set(input);
  const result = decodeRenderResult(wasm.render(input.length));
  if (result.failed) {
    const modes = wasm.failure_modes_per_input_offset();
    return { inputOffset: Math.floor(result.value / modes), mode: result.value % modes };
  }
  return { output: Buffer.from(new Uint8Array(wasm.memory.buffer, result.outputPointer, result.value)) };
}

test("declares four failure modes per input offset", async () => {
  const wasm = await instantiate();
  assert.equal(wasm.failure_modes_per_input_offset(), 4);
});

test("returns the archive unchanged when the policy allows every load", async () => {
  const input = Buffer.concat([
    response(
      "https://qip.dev/",
      '<script src="https://cdn.usefathom.com/script.js" defer></script><script>init()</script>' +
        '<link rel="stylesheet" href="/site.css"><img src="data:image/png;base64,AA"><a href="https://example.com/">x</a>',
    ),
    response("https://qip.dev/site.css", "body{}", { policy: null, contentType: "text/css" }),
    response("https://qip.dev/old", "<p>moved</p>", { policy: null, status: "301 Moved Permanently" }),
  ]);
  const result = render(await instantiate(), input);
  assert.deepEqual(result.output, input);
});

for (const [name, body, needle, mode, policy] of [
  ["an external script", '<script src="https://cdn.example/a.js"></script>', "https://cdn.example", BLOCKED_URL],
  ["an object", '<object data="/x.swf"></object>', "/x.swf", BLOCKED_URL],
  ["an inline script", "<script>go()</script>", "go()", BLOCKED_INLINE, "default-src 'self'"],
  ["an event handler", '<b onclick="go()">x</b>', "go()", BLOCKED_INLINE, "default-src 'self'"],
  ["a style attribute", '<b style="color:red">x</b>', "color:red", BLOCKED_INLINE, "default-src 'self'"],
]) {
  test(`rejects ${name} at its value`, async () => {
    const input = response("https://qip.dev/", body, { policy: policy ?? POLICY });
    const result = render(await instantiate(), input);
    assert.deepEqual(result, { inputOffset: input.indexOf(needle), mode });
  });
}

test("rejects an HTML response without a policy at its record", async () => {
  const first = response("https://qip.dev/", "<p>ok</p>");
  const input = Buffer.concat([first, response("https://qip.dev/b", "<p>b</p>", { policy: null })]);
  const result = render(await instantiate(), input);
  assert.deepEqual(result, { inputOffset: first.length, mode: MISSING_POLICY });
});

test("rejects a truncated WARC record at its start", async () => {
  const valid = response("https://qip.dev/", "<p>ok</p>");
  const input = Buffer.concat([valid, Buffer.from("WARC/1.1\r\nContent-Length: 500\r\n\r\nshort")]);
  const result = render(await instantiate(), input);
  assert.deepEqual(result, { inputOffset: valid.length, mode: MALFORMED_WARC });
});

test("accepts valid input on the same instance after a rejection", async () => {
  const wasm = await instantiate();
  assert.equal(render(wasm, response("https://qip.dev/", '<img src="https://x.example/a.png">')).mode, BLOCKED_URL);
  const fixed = response("https://qip.dev/", '<img src="/a.png">');
  assert.deepEqual(render(wasm, fixed).output, fixed);
});

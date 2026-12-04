import { decodeRenderResult } from "./lib/content-component-host.mjs";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const wasmBytes = await readFile(new URL("../application/warc/warc-to-render-yaml.wasm", import.meta.url));
const addCspWasmBytes = await readFile(
  new URL("../recipes/application/warc/50-add-content-security-policy.wasm", import.meta.url),
);

function response(target, status, headers = "", body = "") {
  const payload = Buffer.from(`HTTP/1.1 ${status}\r\n${headers}\r\n${body}`);
  return Buffer.concat([
    Buffer.from(
      "WARC/1.1\r\n" +
        "WARC-Type: response\r\n" +
        "WARC-Date: 2000-01-01T00:00:00Z\r\n" +
        "WARC-Record-ID: <urn:uuid:00000000-0000-4000-8000-000000000001>\r\n" +
        `WARC-Target-URI: ${target}\r\n` +
        "Content-Type: application/http; msgtype=response\r\n" +
        `Content-Length: ${payload.length}\r\n\r\n`,
    ),
    payload,
    Buffer.from("\r\n\r\n"),
  ]);
}

async function run(bytes, input) {
  const { instance } = await WebAssembly.instantiate(bytes);
  const wasm = instance.exports;
  new Uint8Array(wasm.memory.buffer, wasm.input_ptr(), input.length).set(input);
  const result = decodeRenderResult(wasm.render(input.length));
  assert.equal(result.failed, false);
  return Buffer.from(new Uint8Array(wasm.memory.buffer, result.outputPointer, result.value));
}

test("declares WARC input and YAML output", async () => {
  const { instance } = await WebAssembly.instantiate(wasmBytes);
  const wasm = instance.exports;
  const text = (ptr, size) => Buffer.from(new Uint8Array(wasm.memory.buffer, ptr, size)).toString();
  assert.equal(text(wasm.input_content_type_ptr(), wasm.input_content_type_size()), "application/warc");
  assert.equal(text(wasm.output_content_type_ptr(), wasm.output_content_type_size()), "application/yaml");
});

test("derives a wildcard CSP header and redirect routes", async () => {
  const csp = "default-src 'self'";
  const input = Buffer.concat([
    response("https://qip.dev/", "200 OK", `Content-Type: text/html\r\nContent-Security-Policy: ${csp}\r\n`, "<p>hi</p>"),
    response("https://qip.dev/docs/old", "302 Found", "Location: /docs/new#intro\r\n"),
    response("https://qip.dev/style.css", "200 OK", `Content-Security-Policy: ${csp}\r\n`, "p{}"),
  ]);
  assert.equal(
    (await run(wasmBytes, input)).toString(),
    "    headers:\n" +
      '      - path: "/*"\n' +
      "        name: Content-Security-Policy\n" +
      `        value: "${csp}"\n` +
      "    routes:\n" +
      "      - type: redirect\n" +
      '        source: "/docs/old"\n' +
      '        destination: "/docs/new#intro"\n',
  );
});

test("uses the policy stamped by 50-add-content-security-policy", async () => {
  const stamped = await run(
    addCspWasmBytes,
    Buffer.concat([
      response("https://qip.dev/", "200 OK", "Content-Type: text/html\r\n", "<p>hi</p>"),
      response("https://qip.dev/a", "200 OK", "Content-Type: text/html\r\n", "<p>a</p>"),
    ]),
  );
  const yaml = (await run(wasmBytes, stamped)).toString();
  const source = await readFile(
    new URL("../recipes/application/warc/50-add-content-security-policy.zig", import.meta.url),
    "utf8",
  );
  const policy = [...source.match(/pub const POLICY =([\s\S]*?);\n/)[1].matchAll(/"((?:[^"\\]|\\.)*)"/g)]
    .map((m) => m[1])
    .join("");
  assert.equal(yaml, `    headers:\n      - path: "/*"\n        name: Content-Security-Policy\n        value: "${policy}"\n`);
});

test("lists headers per path when values differ", async () => {
  const input = Buffer.concat([
    response("https://qip.dev/a", "200 OK", "X-Frame-Options: DENY\r\n"),
    response("https://qip.dev/b", "200 OK"),
  ]);
  assert.equal(
    (await run(wasmBytes, input)).toString(),
    '    headers:\n      - path: "/a"\n        name: X-Frame-Options\n        value: "DENY"\n',
  );
});

test("traps on a truncated record", async () => {
  const input = response("https://qip.dev/", "200 OK").subarray(0, 60);
  await assert.rejects(run(wasmBytes, input), WebAssembly.RuntimeError);
});

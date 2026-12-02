// Runs the partial-block Compliance oracle against the Node router.
//
// compliance/qip-router-partial-blocks.comply.wasm declares each case as a
// request for qip-router-get-body.wasm: a multipart body with a `site` part (a
// multipart body with one part per file, named `/path`) and a `:path`. This
// adapter writes the site's files into a directory, asks createQIPRouter for
// the path, and compares the body. A thrown error or a status of 400 or
// more is a rejection.
import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { createQIPRouter } from "../npm/qip-router/qip-router.mjs";
import { runComplianceComponent } from "./lib/compliance-harness.mjs";

const oracle = await readFile(new URL("../compliance/qip-router-partial-blocks.comply.wasm", import.meta.url));

function parseMultipart(body) {
  const lineEnd = body.indexOf("\r\n");
  const delimiter = Buffer.concat([Buffer.from("\r\n"), body.subarray(0, lineEnd)]);
  const fields = new Map();
  let cursor = lineEnd + 2;
  while (cursor < body.length) {
    const headerEnd = body.indexOf("\r\n\r\n", cursor);
    const name = /name="([^"]+)"/.exec(body.subarray(cursor, headerEnd).toString("latin1"))[1];
    const next = body.indexOf(delimiter, headerEnd + 4);
    fields.set(name, body.subarray(headerEnd + 4, next));
    cursor = next + delimiter.length;
    if (body.subarray(cursor, cursor + 2).toString() === "--") break;
    cursor += 2;
  }
  return fields;
}

// Writes each part of a site multipart under root, in order. Returns the
// file paths relative to root.
async function writeSiteParts(site, root) {
  const files = [];
  for (const [name, body] of parseMultipart(site)) {
    assert.ok(name.startsWith("/"), `site part name ${name}`);
    const path = join(root, name.slice(1));
    await mkdir(dirname(path), { recursive: true });
    await writeFile(path, body);
    files.push(name.slice(1));
  }
  return files;
}

async function routerGet(input) {
  const fields = parseMultipart(input);
  const root = await mkdtemp(join(tmpdir(), "qip-router-partial-blocks-"));
  let page = "";
  try {
    const [first] = await writeSiteParts(fields.get("site"), root);
    page = `${first}: ${await readFile(join(root, first), "utf8")}`;
    const router = await createQIPRouter({ contentRoot: root });
    const response = await router.get(fields.get(":path").toString("utf8"));
    if (response.status >= 400) return { page, rejected: `status ${response.status}` };
    return { page, body: Buffer.from(response.body) };
  } catch (error) {
    return { page, rejected: error.message ?? String(error) };
  } finally {
    await rm(root, { recursive: true, force: true });
  }
}

test("Node router passes the partial-block Compliance oracle", async () => {
  const { cases } = await runComplianceComponent(oracle);
  assert.equal(cases.length, 98);
  const failures = [];
  for (const entry of cases) {
    const result = await routerGet(entry.input);
    const { page } = result;
    if (entry.expected === null) {
      if (!result.rejected) failures.push(`case ${entry.ordinal} should be rejected but rendered ${JSON.stringify(result.body.toString())}\n  page: ${page}`);
    } else if (result.rejected) {
      failures.push(`case ${entry.ordinal} was rejected: ${result.rejected}\n  page: ${page}`);
    } else if (!result.body.equals(entry.expected)) {
      failures.push(`case ${entry.ordinal} rendered ${JSON.stringify(result.body.toString())}, want ${JSON.stringify(entry.expected.toString())}\n  page: ${page}`);
    }
  }
  assert.deepEqual(failures, []);
});

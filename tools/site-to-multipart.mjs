#!/usr/bin/env node
// Writes a site directory as the multipart/form-data `site` part that
// application/wasm/qip-router-get.wasm reads:
//
//   node tools/site-to-multipart.mjs site > site.multipart
//   qipx run -F site=@site.multipart -F :path=/docs/router application/wasm/qip-router-get.wasm
//
// One part per file, named by its path from the site root with a leading `/`.
// Symlinks are followed. Under `_components`, every `.wasm` file is written,
// plus the component source files that /_components.multipart includes (see
// collectSourceFiles in npm/qip-router/qip-router.mjs): hidden paths, Cargo
// target/ folders and files over 1 MiB are left out. The router serves only
// the `.wasm` files; the sources are there for recipes such as view source,
// which works from the site alone without router help. The body is
// deterministic: parts are in byte order of name, each has only a
// Content-Disposition header, and the boundary is "qip-" plus the SHA-256 of
// every part's name, LF, byte length in decimal, LF and bytes, as in
// "Source Multipart" in docs/router-spec.md.

import { createHash } from "node:crypto";
import { readdir, readFile, realpath, stat } from "node:fs/promises";
import { join } from "node:path";

export async function collectSiteFiles(root) {
  const files = [];
  const active = new Set();
  async function walk(directory, relDirectory) {
    const canonical = await realpath(directory);
    if (active.has(canonical)) throw new Error(`symlink loop at ${directory}`);
    active.add(canonical);
    for (const entry of await readdir(directory, { withFileTypes: true })) {
      const relPath = relDirectory ? `${relDirectory}/${entry.name}` : entry.name;
      const filePath = join(directory, entry.name);
      const info = await stat(filePath);
      if (info.isDirectory()) await walk(filePath, relPath);
      else if (info.isFile()) {
        if (relPath.startsWith("_components/") && !relPath.endsWith(".wasm")) {
          if (!(await isComponentSource(root, relPath.slice("_components/".length), info.size))) continue;
        }
        files.push({ name: `/${relPath}`, path: filePath });
      }
    }
    active.delete(canonical);
  }
  await walk(root, "");
  files.sort((a, b) => Buffer.compare(Buffer.from(a.name), Buffer.from(b.name)));
  return files;
}

const maxSourceFileSize = 1 << 20;

// Same rule as the routers' source multipart, relative to `_components`.
async function isComponentSource(root, relPath, size) {
  if (size > maxSourceFileSize) return false;
  const parts = relPath.split("/");
  if (parts.some((part) => part.startsWith("."))) return false;
  for (let index = 0; index < parts.length - 1; index += 1) {
    if (parts[index] !== "target") continue;
    try {
      if ((await stat(join(root, "_components", ...parts.slice(0, index), "Cargo.toml"))).isFile()) return false;
    } catch (error) {
      if (error?.code !== "ENOENT" && error?.code !== "ENOTDIR") throw error;
    }
  }
  return true;
}

export function buildSiteMultipart(files) {
  const digest = createHash("sha256");
  for (const { name, body } of files) {
    // Names are read literally, so these can't be escaped.
    if (/["\r\n\\]/.test(name)) throw new Error(`cannot write a part name containing ", \\, CR or LF: ${JSON.stringify(name)}`);
    digest.update(Buffer.from(name, "utf8")).update(`\n${body.byteLength}\n`).update(body);
  }
  const boundary = `qip-${digest.digest("hex")}`;
  const delimiter = Buffer.from(`--${boundary}`, "latin1");
  const chunks = [];
  for (const { name, body } of files) {
    if (body.includes(delimiter)) throw new Error(`${name} contains the multipart boundary`);
    chunks.push(delimiter, Buffer.from(`\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n`, "utf8"), body, Buffer.from("\r\n"));
  }
  chunks.push(delimiter, Buffer.from("--\r\n"));
  return { body: Buffer.concat(chunks), boundary };
}

async function main() {
  const [root, ...rest] = process.argv.slice(2);
  if (!root || rest.length) {
    process.stderr.write("usage: node tools/site-to-multipart.mjs <site-dir> > site.multipart\n");
    process.exit(2);
  }
  const files = await collectSiteFiles(root);
  for (const file of files) file.body = await readFile(file.path);
  process.stdout.write(buildSiteMultipart(files).body);
}

if (import.meta.url === `file://${process.argv[1]}`) await main();

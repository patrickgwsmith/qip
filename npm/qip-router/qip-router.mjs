#!/usr/bin/env node

import { createHash } from "node:crypto";
import { createServer, STATUS_CODES } from "node:http";
import { readFileSync, realpathSync, statSync } from "node:fs";
import { readFile, readdir, realpath, stat, writeFile } from "node:fs/promises";
import { availableParallelism } from "node:os";
import { extname, join, posix, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { isMainThread, parentPort, Worker, workerData } from "node:worker_threads";

const decoder = new TextDecoder();
const encoder = new TextEncoder();
// The root CNAME file names the site's domain for warc. Like the project
// directories, it is not content. Keep in sync with internal/router.go.
const hostFile = "CNAME";
const wasmChecksDirectory = "_wasm_checks";
const reservedDirectories = new Set(["_recipes", "_components", "_elements", wasmChecksDirectory, hostFile]);

// Keep in sync with sourceMIMETypes in internal/routing.go.
const mimeTypes = new Map([
  [".apng", "image/apng"],
  [".avif", "image/avif"],
  [".bmp", "image/bmp"],
  [".c", "text/x-c"],
  [".css", "text/css"],
  [".csv", "text/csv"],
  [".gif", "image/gif"],
  [".gz", "application/gzip"],
  [".h", "text/x-c"],
  [".htm", "text/html"],
  [".html", "text/html"],
  [".ico", "image/x-icon"],
  [".jp2", "image/jp2"],
  [".jpeg", "image/jpeg"],
  [".jpg", "image/jpeg"],
  [".jxl", "image/jxl"],
  [".js", "text/javascript"],
  [".json", "application/json"],
  [".ktx2", "image/ktx2"],
  [".md", "text/markdown"],
  [".markdown", "text/markdown"],
  [".mermaid", "text/vnd.mermaid"],
  [".mjs", "text/javascript"],
  [".mmd", "text/vnd.mermaid"],
  [".mp3", "audio/mpeg"],
  [".mp4", "video/mp4"],
  [".ogg", "audio/ogg"],
  [".otf", "font/otf"],
  [".pdf", "application/pdf"],
  [".png", "image/png"],
  [".sqlite", "application/vnd.sqlite3"],
  [".sqlite3", "application/vnd.sqlite3"],
  [".svg", "image/svg+xml"],
  [".swift", "text/x-swift"],
  [".tar", "application/x-tar"],
  [".tif", "image/tiff"],
  [".tiff", "image/tiff"],
  [".ttf", "font/ttf"],
  [".txt", "text/plain"],
  [".uri", "text/uri-list"],
  [".uris", "text/uri-list"],
  [".warc", "application/warc"],
  [".wasm", "application/wasm"],
  [".wav", "audio/wav"],
  [".webm", "video/webm"],
  [".webp", "image/webp"],
  [".woff", "font/woff"],
  [".woff2", "font/woff2"],
  [".xml", "application/xml"],
  [".zig", "text/x-zig"],
  [".zip", "application/zip"],
]);

function sourceMime(filePath) {
  return mimeTypes.get(extname(filePath).toLowerCase()) ?? "application/octet-stream";
}

function responseContentType(type) {
  return type.startsWith("text/") || type === "application/xml"
    ? `${type}; charset=utf-8`
    : type;
}

function bytes(value) {
  if (value instanceof Uint8Array) return value;
  if (typeof value === "string") return encoder.encode(value);
  return new Uint8Array(value);
}

function exportedValue(exports, name) {
  const item = exports[name];
  if (typeof item !== "function") throw new Error(`Wasm module must export ${name}() -> i32`);
  return Number(item()) >>> 0;
}

function declaredType(exports, prefix) {
  const pointer = exports[`${prefix}_content_type_ptr`];
  const size = exports[`${prefix}_content_type_size`];
  if (pointer === undefined && size === undefined) return "";
  if (pointer === undefined || size === undefined) {
    throw new Error(`incomplete ${prefix} content-type exports`);
  }
  const start = exportedValue(exports, `${prefix}_content_type_ptr`);
  const length = exportedValue(exports, `${prefix}_content_type_size`);
  const type = decoder.decode(new Uint8Array(exports.memory.buffer, start, length));
  if (!/^[a-z0-9!#$&^_.+-]+\/[a-z0-9!#$&^_.+-]+$/.test(type)) {
    throw new Error(`invalid declared ${prefix} content type: ${type}`);
  }
  return type;
}

async function loadStage(spec) {
  // Wasm checks read each recipe's bytes first, so compile those same bytes.
  const wasm = spec.bytes ?? await readFile(spec.filePath);
  const module = await WebAssembly.compile(wasm);
  const imports = WebAssembly.Module.imports(module);
  if (imports.length !== 0) {
    throw new Error(`${spec.label} imports ${imports[0].module}.${imports[0].name}`);
  }
  return instantiateStage(spec, module);
}

// Instantiates a compiled stage. Kindred check workers call this with the
// main thread's compiled modules, so each recipe compiles once per process.
function instantiateStage(spec, module) {
  const instance = new WebAssembly.Instance(module);
  const exports = instance.exports;
  if (!(exports.memory instanceof WebAssembly.Memory)) {
    throw new Error(`${spec.label} does not export memory`);
  }
  if (typeof exports.render !== "function") {
    throw new Error(`${spec.label} does not export render`);
  }
  const inputCapName = exports.input_utf8_cap ? "input_utf8_cap" : "input_bytes_cap";
  const outputCapName = exports.output_utf8_cap ? "output_utf8_cap" : "output_bytes_cap";
  exportedValue(exports, "input_ptr");
  exportedValue(exports, inputCapName);
  exportedValue(exports, outputCapName);
  return {
    ...spec,
    module,
    exports,
    inputType: declaredType(exports, "input"),
    outputType: declaredType(exports, "output"),
    inputCapName,
    outputCapName,
    clearsContentType: !!exports.output_utf8_cap && !!exports.input_bytes_cap,
  };
}

// Names the function whose code body holds offset, for rejections from
// components that take application/wasm, such as wasm-bounded-loops. Indices
// count imported functions, as wasm-objdump and wasm-tools do, and a name
// section adds the name. Matches describeWasmOffset in the Go CLI. Returns ""
// when the offset is outside every body or the module doesn't parse.
function describeWasmOffset(module, offset) {
  let off = 8;
  const byte = () => {
    if (off >= module.length) throw new RangeError("malformed wasm");
    return module[off++];
  };
  const uleb = () => {
    let value = 0n;
    for (let shift = 0n; shift < 64n; shift += 7n) {
      const b = byte();
      value |= BigInt(b & 0x7f) << shift;
      if ((b & 0x80) === 0) return Number(value);
    }
    throw new RangeError("malformed wasm");
  };
  const vec = () => {
    const n = uleb();
    if (n > module.length - off) throw new RangeError("malformed wasm");
    const start = off;
    off += n;
    return [start, off];
  };
  const valType = () => {
    const b = byte();
    if (b === 0x63 || b === 0x64) uleb();
  };
  const limits = () => {
    const flags = byte();
    uleb();
    if (flags & 1) uleb();
  };
  try {
    if (module.length < 8 || module[0] !== 0 || module[1] !== 0x61 || module[2] !== 0x73 || module[3] !== 0x6d) return "";
    let imported = 0;
    let found = -1;
    let names = null;
    while (off < module.length) {
      const id = byte();
      const [start, end] = vec();
      const next = end;
      off = start;
      if (id === 0) {
        const [nameStart, nameEnd] = vec();
        if (new TextDecoder().decode(module.subarray(nameStart, nameEnd)) === "name") {
          names = new Map();
          while (off < end) {
            const sub = byte();
            const [subStart, subEnd] = vec();
            if (sub !== 1) continue;
            off = subStart;
            const count = uleb();
            for (let i = 0; i < count && off < subEnd; i++) {
              const index = uleb();
              const [s, e] = vec();
              names.set(index, new TextDecoder().decode(module.subarray(s, e)));
            }
            break;
          }
        }
      } else if (id === 2) {
        const count = uleb();
        for (let i = 0; i < count; i++) {
          vec();
          vec();
          const kind = byte();
          if (kind === 0) { imported++; uleb(); }
          else if (kind === 1) { valType(); limits(); }
          else if (kind === 2) limits();
          else if (kind === 3) { valType(); byte(); }
          else if (kind === 4) { byte(); uleb(); }
          else return "";
        }
      } else if (id === 10) {
        const count = uleb();
        for (let i = 0; i < count; i++) {
          const [s, e] = vec();
          if (offset >= s && offset < e) { found = i; break; }
        }
      }
      off = next;
    }
    if (found < 0) return "";
    const index = imported + found;
    const name = names?.get(index);
    return name ? ` in function ${index} $${name}` : ` in function ${index}`;
  } catch {
    return "";
  }
}

// Writes input into a stage and renders it. beforeRender, when given, runs
// after the input is written, to set uniforms. A rejection throws an error
// with qipRejected set.
function runStage(stage, input, beforeRender) {
  const { exports } = stage;
  const inputPointer = exportedValue(exports, "input_ptr");
  const inputCapacity = exportedValue(exports, stage.inputCapName);
  if (input.byteLength > inputCapacity || inputPointer + input.byteLength > exports.memory.buffer.byteLength) {
    throw new RangeError(`${stage.label} input exceeds its capacity`);
  }
  new Uint8Array(exports.memory.buffer, inputPointer, input.byteLength).set(input);
  beforeRender?.();
  const renderResult = exports.render(input.byteLength);
  if (typeof renderResult !== "bigint") {
    throw new TypeError(`${stage.label} render export must have signature render(i32) -> i64`);
  }
  const bits = BigInt.asUintN(64, renderResult);
  const outputLength = Number(bits & 0xffff_ffffn);
  if ((bits & (1n << 63n)) !== 0n) {
    if (typeof exports.failure_modes_per_input_offset !== "function") {
      throw new TypeError(`${stage.label} returned failure without failure_modes_per_input_offset`);
    }
    const modes = exportedValue(exports, "failure_modes_per_input_offset");
    let error;
    if (modes === 0) error = new Error(`${stage.label} rejected input`);
    else {
      const position = Math.floor(outputLength / modes);
      const mode = outputLength % modes;
      const location = stage.inputType === "application/wasm" ? describeWasmOffset(input, position) : "";
      error = new Error(modes === 1
        ? `${stage.label} rejected input at input offset ${position}${location}`
        : `${stage.label} rejected input at input offset ${position} with mode ${mode}${location}`);
    }
    error.qipRejected = true;
    throw error;
  }
  const outputPointer = Number((bits >> 32n) & 0x7fff_ffffn);
  const outputCapacity = exportedValue(exports, stage.outputCapName);
  if (outputLength > outputCapacity || outputPointer + outputLength > exports.memory.buffer.byteLength) {
    throw new RangeError(`${stage.label} returned an invalid output length`);
  }
  return new Uint8Array(exports.memory.buffer, outputPointer, outputLength).slice();
}

// Request paths of the opt-in source bodies added by --include-multipart-source.
// Keep in sync with loadSourceMultipartAssets in router_state.go.
const componentsSourceMultipartPath = "/_components.multipart";
const recipesSourceMultipartPath = "/_recipes.multipart";
// Skips large generated data files. Matches maxViewSourceFileSize in
// internal/viewsource.go.
const maxSourceFileSize = 1 << 20;

// Builds the --include-multipart-source bodies. Each is added only when its
// directory exists. Values are { body, contentType }.
async function loadSourceMultiparts(componentsRoot, recipesRoot) {
  const [hasComponents, hasRecipes] = await Promise.all([isDirectoryAsync(componentsRoot), isDirectoryAsync(recipesRoot)]);
  if (!hasComponents && !hasRecipes) {
    throw new Error("--include-multipart-source requires a recipes or components directory (--recipes <dir> or --components <dir>)");
  }
  const multiparts = new Map();
  // Component .wasm is already served at its own path.
  if (hasComponents) multiparts.set(componentsSourceMultipartPath, buildSourceMultipart(await collectSourceFiles(componentsRoot, (relPath) => extname(relPath).toLowerCase() !== ".wasm")));
  if (hasRecipes) multiparts.set(recipesSourceMultipartPath, buildSourceMultipart(await collectSourceFiles(recipesRoot, () => true)));
  return multiparts;
}

async function isDirectoryAsync(path) {
  try {
    return (await stat(path)).isDirectory();
  } catch (error) {
    if (error?.code === "ENOENT") return false;
    throw error;
  }
}

// Collects the same files /view-source serves in the Go router: symlinks are
// followed, and hidden paths, Cargo target/ folders and files over 1 MiB are
// skipped. Keep in sync with collectViewSourceAssets in internal/viewsource.go.
async function collectSourceFiles(root, keep) {
  const out = [];
  for (const { relPath, filePath } of await walkFiles(root, { entryKind: "source" })) {
    const info = await stat(filePath);
    if (info.size > maxSourceFileSize) continue;
    if (relPath.split("/").some((part) => part.startsWith("."))) continue;
    if (await isInsideCargoTarget(root, relPath)) continue;
    if (!keep(relPath)) continue;
    out.push({ name: relPath, body: new Uint8Array(await readFile(filePath)) });
  }
  // Byte order, as Go sorts strings.
  return out.sort((a, b) => Buffer.compare(Buffer.from(a.name), Buffer.from(b.name)));
}

async function isInsideCargoTarget(root, relPath) {
  const parts = relPath.split("/");
  for (let index = 0; index < parts.length - 1; index += 1) {
    if (parts[index] !== "target") continue;
    try {
      if ((await stat(join(root, ...parts.slice(0, index), "Cargo.toml"))).isFile()) return true;
    } catch (error) {
      if (error?.code !== "ENOENT" && error?.code !== "ENOTDIR") throw error;
    }
  }
  return false;
}

// Writes a deterministic multipart/form-data body: one part per file, in
// byte order of name, each with only a Content-Disposition header. The
// boundary is "qip-" plus the SHA-256 of every part's escaped name, LF, byte
// length in decimal, LF and bytes. Keep in sync with BuildSourceMultipart in
// internal/viewsource.go and "Source Multipart" in docs/router-spec.md.
function buildSourceMultipart(files) {
  const digest = createHash("sha256");
  const parts = files.map(({ name, body }) => {
    const escaped = Buffer.from(escapeMultipartName(name), "utf8");
    digest.update(escaped).update(`\n${body.byteLength}\n`).update(body);
    return { escaped, body };
  });
  const boundary = `qip-${digest.digest("hex")}`;
  const delimiter = Buffer.from(`--${boundary}`, "latin1");
  const chunks = [];
  for (const { escaped, body } of parts) {
    if (Buffer.from(body.buffer, body.byteOffset, body.byteLength).includes(delimiter)) {
      throw new Error(`source file "${escaped}" contains the multipart boundary "${boundary}"`);
    }
    chunks.push(delimiter, Buffer.from('\r\nContent-Disposition: form-data; name="', "latin1"), escaped, Buffer.from('"\r\n\r\n', "latin1"), body, Buffer.from("\r\n", "latin1"));
  }
  chunks.push(delimiter, Buffer.from("--\r\n", "latin1"));
  return {
    body: concat(chunks.map((chunk) => new Uint8Array(chunk.buffer, chunk.byteOffset, chunk.byteLength))),
    contentType: `multipart/form-data; boundary=${boundary}`,
  };
}

// Escapes a part name as the WHATWG multipart/form-data encoding does.
function escapeMultipartName(name) {
  return name.replace(/[\n\r"]/g, (char) => (char === "\n" ? "%0A" : char === "\r" ? "%0D" : "%22"));
}

const viewSourceIndexPath = "/view-source";
const viewSourceRecipesPrefix = "/view-source/recipes/";
const viewSourceComponentsPrefix = "/view-source/components/";

// Builds the --view-source routes: the /view-source index, then every recipe
// source file, then every component source file except .wasm, which the index
// links at its own path. Values are { body, contentType }, in the order Go
// appends them to a WARC. Keep in sync with buildRecipeSourceWARCRecords in
// cmd/router.go and internal/viewsource.go.
async function loadViewSource(recipesRoot, componentsRoot, sitePaths) {
  if (!(await isDirectoryAsync(recipesRoot))) {
    throw new Error(`--view-source requires a recipes directory (--recipes <dir>): ${recipesRoot} does not exist`);
  }
  const toAssets = (files, prefix) => files.map(({ name, body }) => ({
    requestPath: `${prefix}${name}`,
    body,
    contentType: viewSourceContentType(name, body),
  }));
  const recipeAssets = toAssets(await collectSourceFiles(recipesRoot, () => true), viewSourceRecipesPrefix);
  const componentAssets = (await isDirectoryAsync(componentsRoot))
    ? toAssets(await collectSourceFiles(componentsRoot, (relPath) => goExt(relPath).toLowerCase() !== ".wasm"), viewSourceComponentsPrefix)
    : [];
  const routes = new Map();
  routes.set(viewSourceIndexPath, {
    body: buildViewSourceIndexHTML(recipeAssets, sitePaths, componentAssets),
    contentType: "text/html; charset=utf-8",
  });
  for (const asset of [...recipeAssets, ...componentAssets]) {
    routes.set(asset.requestPath, { body: asset.body, contentType: asset.contentType });
  }
  return routes;
}

// Go's filepath.Ext: the suffix from the last dot in the final element.
function goExt(path) {
  for (let index = path.length - 1; index >= 0 && path[index] !== "/"; index -= 1) {
    if (path[index] === ".") return path.slice(index);
  }
  return "";
}

function compareBytes(a, b) {
  return Buffer.compare(Buffer.from(a), Buffer.from(b));
}

// Lists the Content, Recipes and Components sections of /view-source.
// sitePaths are the archived request paths: their Markdown files are the
// Content section, and their .wasm files join the Components section. Keep in
// sync with BuildViewSourceIndexHTML in internal/viewsource.go.
function buildViewSourceIndexHTML(recipeAssets, sitePaths, componentAssets) {
  const markdownPaths = [...new Set(sitePaths.filter((path) => {
    const extension = goExt(path).toLowerCase();
    return extension === ".md" || extension === ".markdown";
  }).map((path) => (path.startsWith("/") ? path : `/${path}`)))].sort(compareBytes);
  const components = new Map();
  for (const asset of componentAssets) {
    components.set(asset.requestPath.slice(viewSourceComponentsPrefix.length), viewSourceHref(asset.requestPath));
  }
  // A module served at its own path is linked there rather than as source.
  for (const path of sitePaths) {
    if (!path.startsWith("/") || !path.endsWith(".wasm")) continue;
    const clean = posix.normalize(path);
    components.set(clean.slice(1), viewSourceHref(clean));
  }
  const item = (href, label) => `<li><a href="${escapeGoHTML(href)}">${escapeGoHTML(label)}</a></li>`;
  let html = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>/view-source</title><style>" +
    ":root{font-family:system-ui,sans-serif}body{margin:0;padding:1.5rem 1rem;display:flex;justify-content:center}main{width:100%;max-width:44rem;line-height:1.5}h1{margin:0 0 1rem}h2{margin:1.5rem 0 .5rem}ul{padding-left:1.25rem}" +
    "</style></head><body><main><h1>View Source</h1>";
  html += "<h2>Content</h2><ul>";
  for (const path of markdownPaths) html += item(viewSourceHref(path), path);
  html += "</ul><h2>Recipes</h2><ul>";
  for (const asset of recipeAssets) html += item(viewSourceHref(asset.requestPath), asset.requestPath.slice(viewSourceRecipesPrefix.length));
  html += "</ul><h2>Components</h2><ul>";
  for (const label of [...components.keys()].sort(compareBytes)) html += item(components.get(label), label);
  html += "</ul></main></body></html>\n";
  return encoder.encode(html);
}

// Go's html.EscapeString.
function escapeGoHTML(text) {
  return text.replace(/[&'<>"]/g, (char) => ({ "&": "&amp;", "'": "&#39;", "<": "&lt;", ">": "&gt;", '"': "&#34;" })[char]);
}

// Escapes each segment as Go's url.PathEscape does. Keep in sync with
// requestPathForHref in internal/viewsource.go.
function viewSourceHref(requestPath) {
  const path = requestPath.startsWith("/") ? requestPath.slice(1) : requestPath;
  return `/${path.split("/").map((segment) => {
    let out = "";
    for (const byte of Buffer.from(segment, "utf8")) {
      const char = String.fromCharCode(byte);
      out += /[A-Za-z0-9\-_.~$&+:=@]/.test(char) ? char : `%${byte.toString(16).toUpperCase().padStart(2, "0")}`;
    }
    return out;
  }).join("/")}`;
}

// Matches detectViewSourceContentType in internal/viewsource.go, including
// its fallback to Go's mime.TypeByExtension and then UTF-8 sniffing.
function viewSourceContentType(relPath, body) {
  const extension = goExt(relPath).toLowerCase();
  switch (extension) {
    case ".wasm": return "application/wasm";
    case ".zig": return "text/plain; charset=utf-8";
    case ".c": case ".h": return "text/x-c; charset=utf-8";
    case ".css": return "text/css; charset=utf-8";
    case ".js": case ".mjs": return "text/javascript; charset=utf-8";
    case ".json": return "application/json";
    case ".md": case ".markdown": return "text/markdown; charset=utf-8";
    case ".html": case ".htm": return "text/html; charset=utf-8";
  }
  const byExtension = goTypeByExtension(extension);
  if (byExtension) return byExtension;
  try {
    new TextDecoder("utf-8", { fatal: true }).decode(body);
    return "text/plain; charset=utf-8";
  } catch {
    return "application/octet-stream";
  }
}

// Go's builtin MIME table (go1.26 mime/type.go builtinTypesLower).
const goBuiltinMimeTypes = {
  ".ai": "application/postscript", ".apk": "application/vnd.android.package-archive", ".apng": "image/apng",
  ".avif": "image/avif", ".bin": "application/octet-stream", ".bmp": "image/bmp", ".com": "application/octet-stream",
  ".css": "text/css; charset=utf-8", ".csv": "text/csv; charset=utf-8", ".doc": "application/msword",
  ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document", ".ehtml": "text/html; charset=utf-8",
  ".eml": "message/rfc822", ".eps": "application/postscript", ".exe": "application/octet-stream", ".flac": "audio/flac",
  ".gif": "image/gif", ".gz": "application/gzip", ".htm": "text/html; charset=utf-8", ".html": "text/html; charset=utf-8",
  ".ico": "image/vnd.microsoft.icon", ".ics": "text/calendar; charset=utf-8", ".jfif": "image/jpeg", ".jpeg": "image/jpeg",
  ".jpg": "image/jpeg", ".js": "text/javascript; charset=utf-8", ".json": "application/json", ".m4a": "audio/mp4",
  ".mjs": "text/javascript; charset=utf-8", ".mp3": "audio/mpeg", ".mp4": "video/mp4", ".oga": "audio/ogg",
  ".ogg": "audio/ogg", ".ogv": "video/ogg", ".opus": "audio/ogg", ".pdf": "application/pdf", ".pjp": "image/jpeg",
  ".pjpeg": "image/jpeg", ".png": "image/png", ".ppt": "application/vnd.ms-powerpoint",
  ".pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation", ".ps": "application/postscript",
  ".rdf": "application/rdf+xml", ".rtf": "application/rtf", ".shtml": "text/html; charset=utf-8", ".svg": "image/svg+xml",
  ".text": "text/plain; charset=utf-8", ".tif": "image/tiff", ".tiff": "image/tiff", ".txt": "text/plain; charset=utf-8",
  ".vtt": "text/vtt; charset=utf-8", ".wasm": "application/wasm", ".wav": "audio/wav", ".webm": "audio/webm",
  ".webp": "image/webp", ".xbl": "text/xml; charset=utf-8", ".xbm": "image/x-xbitmap", ".xht": "application/xhtml+xml",
  ".xhtml": "application/xhtml+xml", ".xls": "application/vnd.ms-excel",
  ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".xml": "text/xml; charset=utf-8",
  ".xsl": "text/xml; charset=utf-8", ".zip": "application/zip",
};

let goMimeTables;

// Go's mime.TypeByExtension on Unix: the builtin table, then the first
// FreeDesktop globs2 database found, or else every mime.types file, which
// override the builtin types. Like Go, it depends on the machine's files.
function goTypeByExtension(extension) {
  if (!goMimeTables) {
    const exact = new Map(Object.entries(goBuiltinMimeTypes));
    const lower = new Map(exact);
    const setType = (ext, type) => {
      const media = type.split(";")[0].trim();
      if (!/^[!#$%&'*+\-.^_`|~0-9A-Za-z]+\/[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/.test(media) || type.includes(";")) return;
      const value = type.startsWith("text/") ? `${type.toLowerCase()}; charset=utf-8` : type;
      exact.set(ext, value);
      lower.set(ext.toLowerCase(), value);
    };
    const read = (file) => {
      try {
        return readFileSync(file, "utf8");
      } catch {
        return undefined;
      }
    };
    let globs;
    for (const file of ["/usr/local/share/mime/globs2", "/usr/share/mime/globs2"]) {
      if ((globs = read(file)) !== undefined) break;
    }
    if (process.platform === "win32") {
      // Go reads the registry on Windows, which this does not attempt.
    } else if (globs !== undefined) {
      for (const line of globs.split("\n")) {
        const fields = line.split(":");
        if (fields.length < 3 || fields[0].length < 1 || fields[2].length < 3) continue;
        if (fields[0][0] === "#" || fields[2][0] !== "*" || fields[2][1] !== ".") continue;
        const ext = fields[2].slice(1);
        if (/[?*[]/.test(ext) || exact.has(ext)) continue;
        setType(ext, fields[1]);
      }
    } else {
      for (const file of ["/etc/mime.types", "/etc/apache2/mime.types", "/etc/apache/mime.types", "/etc/httpd/conf/mime.types"]) {
        for (const line of (read(file) ?? "").split("\n")) {
          const fields = line.trim().split(/\s+/).filter(Boolean);
          if (fields.length <= 1 || fields[0][0] === "#") continue;
          for (const ext of fields.slice(1)) {
            if (ext[0] === "#") break;
            setType(`.${ext}`, fields[0]);
          }
        }
      }
    }
    goMimeTables = { exact, lower };
  }
  return goMimeTables.exact.get(extension) ?? goMimeTables.lower.get(extension.toLowerCase()) ?? "";
}

async function walkFiles(root, { skipReserved = false, entryKind = "content" } = {}) {
  const files = [];
  const activeDirectories = new Set();
  async function walk(directory, relDirectory) {
    const canonical = await realpath(directory);
    if (activeDirectories.has(canonical)) return;
    activeDirectories.add(canonical);
    try {
      const entries = await readdir(directory, { withFileTypes: true });
      entries.sort((a, b) => a.name.localeCompare(b.name));
      for (const entry of entries) {
        if (skipReserved && relDirectory === "" && reservedDirectories.has(entry.name)) continue;
        const relPath = relDirectory ? `${relDirectory}/${entry.name}` : entry.name;
        const filePath = join(directory, entry.name);
        if (entry.isFile()) files.push({ relPath, filePath });
        else if (entry.isDirectory()) await walk(filePath, relPath);
        else if (entry.isSymbolicLink()) {
          const info = await stat(filePath);
          if (info.isFile()) files.push({ relPath, filePath });
          else if (info.isDirectory()) await walk(filePath, relPath);
          else throw new Error(`${entryKind} entry ${filePath} must be a regular file`);
        } else {
          throw new Error(`${entryKind} entry ${filePath} must be a regular file`);
        }
      }
    } finally {
      activeDirectories.delete(canonical);
    }
  }
  await walk(root, "");
  return files;
}

function routeAliases(relPath) {
  const aliases = [`/${relPath}`];
  const extension = extname(relPath);
  const lower = extension.toLowerCase();
  if (![".html", ".md", ".markdown", ".uri", ".uris"].includes(lower)) return aliases;
  const withoutExtension = relPath.slice(0, -extension.length);
  const parts = withoutExtension.split("/");
  if (parts.at(-1).toLowerCase() === "index") {
    parts.pop();
    const directory = parts.join("/");
    aliases.push(directory ? `/${directory}` : "/");
    if (directory) aliases.push(`/${directory}/`);
  } else {
    aliases.push(`/${withoutExtension}`);
  }
  return [...new Set(aliases)];
}

async function discoverContentRoutes(contentRoot) {
  const routes = new Map();
  for (const file of await walkFiles(contentRoot, { skipReserved: true })) {
    const route = { ...file, sourceType: sourceMime(file.relPath) };
    for (const requestPath of routeAliases(file.relPath)) {
      const previous = routes.get(requestPath);
      if (previous && previous.filePath !== route.filePath) {
        throw new Error(`duplicate route path ${requestPath} for ${previous.relPath} and ${route.relPath}`);
      }
      routes.set(requestPath, route);
    }
  }
  return routes;
}

// Keep in sync with ContentPathFilter in internal/content_filter.go. The
// routed files are the include paths, or every file when there are none, minus
// the exclude paths. An active filter skips dot paths unless an include path
// names them.
export function createContentFilter({ include = [], exclude = [] } = {}) {
  const normalize = (flag, values) => values.map((value) => {
    let path = String(value).trim();
    if (path.includes("\\")) throw new Error(`${flag} ${JSON.stringify(value)} must use / separators`);
    path = path.replace(/^\/+|\/+$/g, "");
    const parts = [];
    for (const part of path.split("/")) {
      if (part === "" || part === ".") continue;
      if (part === "..") {
        if (parts.length === 0) throw new Error(`${flag} ${JSON.stringify(value)} must not leave the content root`);
        parts.pop();
      } else parts.push(part);
    }
    if (parts.length === 0) throw new Error(`${flag} ${JSON.stringify(value)} must name a path inside the content root`);
    return parts.join("/");
  });
  const includes = normalize("--include", include);
  const excludes = normalize("--exclude", exclude);
  const active = includes.length > 0 || excludes.length > 0;
  // Matches whole segments, and the file whose path without its extension is
  // the prefix. Returns the part of relPath below the prefix.
  const match = (relPath, prefix) => {
    const extension = extname(relPath);
    if (relPath === prefix || (extension && relPath.slice(0, -extension.length) === prefix)) return "";
    if (relPath.startsWith(`${prefix}/`)) return relPath.slice(prefix.length + 1);
    return null;
  };
  const hasDotSegment = (relPath) => relPath.split("/").some((segment) => segment.startsWith("."));
  return {
    active,
    allows(relPath) {
      if (!active) return true;
      if (excludes.some((prefix) => match(relPath, prefix) !== null)) return false;
      if (includes.length === 0) return !hasDotSegment(relPath);
      return includes.some((prefix) => {
        const rest = match(relPath, prefix);
        return rest !== null && !hasDotSegment(rest);
      });
    },
  };
}

function filterContentRoutes(routes, filter) {
  if (!filter.active) return routes;
  return new Map([...routes].filter(([, route]) => filter.allows(route.relPath)));
}

async function discoverAssetRoutes(root, requestPrefix, accept) {
  const routes = new Map();
  try {
    for (const file of await walkFiles(root)) {
      if (!accept(file.relPath)) continue;
      routes.set(`${requestPrefix}/${file.relPath}`, file);
    }
  } catch (error) {
    if (error?.code !== "ENOENT") throw error;
  }
  return routes;
}

async function discoverRecipeSpecs(recipesRoot) {
  const specs = new Map();
  let typeEntries;
  try {
    typeEntries = await readdir(recipesRoot, { withFileTypes: true });
  } catch (error) {
    if (error?.code === "ENOENT") return specs;
    throw error;
  }
  for (const typeEntry of typeEntries.sort((a, b) => a.name.localeCompare(b.name))) {
    if (!typeEntry.isDirectory()) continue;
    const typeRoot = join(recipesRoot, typeEntry.name);
    const subtypeEntries = await readdir(typeRoot, { withFileTypes: true });
    for (const subtypeEntry of subtypeEntries.sort((a, b) => a.name.localeCompare(b.name))) {
      if (!subtypeEntry.isDirectory()) continue;
      const sourceType = `${typeEntry.name}/${subtypeEntry.name}`;
      const chainRoot = join(typeRoot, subtypeEntry.name);
      const entries = await readdir(chainRoot, { withFileTypes: true });
      const chain = [];
      const orders = new Map();
      for (const entry of entries) {
        const filePath = join(chainRoot, entry.name);
        const regularFile = entry.isFile() || (entry.isSymbolicLink() && (await stat(filePath)).isFile());
        if (!regularFile || !entry.name.endsWith(".wasm")) continue;
        const match = /^(-?)([0-9]{2})-(.+)\.wasm$/.exec(entry.name);
        if (!match) throw new Error(`invalid recipe filename ${sourceType}/${entry.name}`);
        if (match[1]) continue;
        const order = Number(match[2]);
        if (orders.has(order)) {
          throw new Error(`duplicate recipe step ${match[2]} for ${sourceType}`);
        }
        orders.set(order, entry.name);
        chain.push({
          sourceType,
          order,
          filePath,
          label: `${sourceType}/${entry.name}`,
        });
      }
      chain.sort((a, b) => a.order - b.order || a.label.localeCompare(b.label));
      if (chain.length) specs.set(sourceType, chain);
    }
  }
  return specs;
}

async function createRecipeRuntime(specs) {
  const chains = new Map();
  for (const [sourceType, chainSpecs] of specs) {
    const chain = await Promise.all(chainSpecs.map(loadStage));
    for (const spec of chainSpecs) delete spec.bytes;
    let type = sourceType;
    for (const stage of chain) {
      if (stage.inputType && stage.inputType !== type) {
        throw new Error(`${stage.label} expects ${stage.inputType}, got ${type}`);
      }
      if (stage.outputType) type = stage.outputType;
      else if (stage.clearsContentType) type = "";
    }
    chains.set(sourceType, { stages: chain, outputType: type });
  }
  const queues = new Map();
  return Object.freeze({
    sourceTypes: Object.freeze([...chains.keys()]),
    has(sourceType) {
      return chains.has(sourceType);
    },
    outputType(sourceType) {
      return chains.get(sourceType)?.outputType ?? sourceType;
    },
    render(sourceType, input) {
      const chain = chains.get(sourceType);
      if (!chain) return Promise.reject(new Error(`no recipe for ${sourceType}`));
      const previous = queues.get(sourceType) ?? Promise.resolve();
      const result = previous.then(() => renderChain(chain.stages, sourceType, input));
      queues.set(sourceType, result.catch(() => {}));
      return result;
    },
    // The compiled modules of a chain, for instantiating it in a worker.
    stageSpecs(sourceType) {
      return (chains.get(sourceType)?.stages ?? []).map(({ sourceType, order, label, module }) => ({ sourceType, order, label, module }));
    },
  });
}

function sha256Hex(data) {
  return createHash("sha256").update(data).digest("hex");
}

function displayPath(filePath) {
  const path = relative(process.cwd(), filePath);
  return path && !path.startsWith("..") ? path : filePath;
}

// Lists the active checks in a flat _wasm_checks directory, sorted by
// filename. A leading - disables a check. Subdirectories fail, so a site
// written for scoped checks is never served by a router that skips them.
async function discoverWasmCheckFiles(checksRoot) {
  let entries;
  try {
    entries = await readdir(checksRoot, { withFileTypes: true });
  } catch (error) {
    if (error?.code === "ENOENT") return [];
    throw error;
  }
  const files = [];
  for (const entry of entries.sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))) {
    const filePath = join(checksRoot, entry.name);
    const info = entry.isSymbolicLink() ? await stat(filePath) : entry;
    if (info.isDirectory()) {
      throw new Error(`Wasm checks directory ${displayPath(checksRoot)} must be flat, but has subdirectory ${entry.name}`);
    }
    if (!info.isFile() || !entry.name.endsWith(".wasm") || entry.name.startsWith("-")) continue;
    files.push({ name: entry.name, filePath });
  }
  return files;
}

// Loads the Wasm checks for one generation. Every recipe and component
// module must pass every check: render must succeed and return its input
// unchanged. passes remembers "<check sha256> <module sha256>" pairs that
// passed, shared across reloads, since a verdict depends only on the bytes.
async function loadWasmChecks(checksRoot, { passes, compiled }) {
  const files = await discoverWasmCheckFiles(checksRoot);
  const checks = [];
  for (const file of files) {
    const wasm = new Uint8Array(await readFile(file.filePath));
    const sha = sha256Hex(wasm);
    const spec = { label: file.name, filePath: file.filePath };
    try {
      let module = compiled.get(sha);
      if (!module) {
        module = await WebAssembly.compile(wasm);
        const imports = WebAssembly.Module.imports(module);
        if (imports.length !== 0) throw new Error(`imports ${imports[0].module}.${imports[0].name}`);
        compiled.set(sha, module);
      }
      const stage = instantiateStage(spec, module);
      if (stage.inputType && stage.inputType !== "application/wasm") {
        throw new Error(`declares input ${stage.inputType}, not application/wasm`);
      }
      checks.push({ spec, module, sha, stage });
    } catch (error) {
      throw new Error(`Wasm check ${displayPath(file.filePath)} does not load: ${error.message ?? error}`);
    }
  }

  // Returns an error message, or "" when the check passes the module.
  function run(check, wasm, sha) {
    const key = `${check.sha} ${sha}`;
    if (passes.has(key)) return "";
    let message = "";
    try {
      check.stage ??= instantiateStage(check.spec, check.module);
      const output = runStage(check.stage, wasm);
      if (Buffer.compare(output, wasm) !== 0) {
        message = `${check.spec.label} returned different bytes; a Wasm check must return its input unchanged`;
      }
    } catch (error) {
      message = error instanceof WebAssembly.RuntimeError
        ? `${check.spec.label} trapped: ${error.message}`
        : String(error.message ?? error);
    }
    if (message) {
      // A failure may leave the instance unusable, so start the next run fresh.
      check.stage = null;
      return message;
    }
    passes.add(key);
    return "";
  }

  // Runs every check over every module and throws one error listing every
  // failure. modules holds { filePath, bytes, sha }; identical bytes run once.
  function checkAll(modules) {
    const bySha = new Map();
    for (const module of modules) {
      const group = bySha.get(module.sha);
      if (group) group.paths.push(module.filePath);
      else bySha.set(module.sha, { bytes: module.bytes, paths: [module.filePath] });
    }
    const failures = [];
    for (const check of checks) {
      for (const [sha, { bytes, paths }] of bySha) {
        const message = run(check, bytes, sha);
        if (!message) continue;
        for (const path of paths) failures.push({ path, check, message });
      }
    }
    if (failures.length === 0) return;
    failures.sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0) || (a.check.spec.label < b.check.spec.label ? -1 : 1));
    const lines = failures.map(({ path, check, message }) =>
      `  ${displayPath(path)}: ${message}\n` +
      `    qip run -i ${displayPath(path)} -- ${displayPath(check.spec.filePath)}`);
    const count = failures.length === 1 ? "1 Wasm check failure" : `${failures.length} Wasm check failures`;
    throw new Error(`${count} in ${displayPath(checksRoot)}:\n${lines.join("\n")}`);
  }

  return { active: checks.length > 0, checkAll };
}

function renderChain(stages, sourceType, input) {
  let output = bytes(input);
  let type = sourceType;
  // Hash payloads natively so recipes can read WARC-Payload-Digest instead
  // of hashing in wasm, and so a recipe that leaves a stale digest is named.
  const digester = sourceType === "application/warc" ? createPayloadDigester() : null;
  if (digester) output = digester.apply(output);
  for (const stage of stages) {
    if (stage.inputType && stage.inputType !== type) {
      throw new Error(`${stage.label} expects ${stage.inputType}, got ${type}`);
    }
    output = runStage(stage, output);
    if (digester) {
      try {
        output = digester.apply(output);
      } catch (error) {
        throw new Error(`${stage.label}: ${error.message}`);
      }
    }
    if (stage.outputType) type = stage.outputType;
    else if (stage.clearsContentType) type = "";
  }
  return { bytes: output, contentType: type };
}

// A pool of worker threads that each keep one instance of every
// application/warc recipe step and reuse it for page after page, so a
// recipe's large starting memory is set up once per worker, not per page.
// A page that runs longer than timeoutMs fails the whole check: every worker
// is terminated, which also stops running Wasm, and no page is retried.
function createKindredPool(stageSpecs, size, timeoutMs) {
  const workers = [];
  const idle = [];
  const queue = [];
  let nextID = 0;
  let failure = null;

  function dispatch() {
    while (!failure && idle.length && queue.length) {
      const entry = idle.pop();
      const task = queue.shift();
      entry.task = task;
      entry.worker.postMessage({ id: task.id, targetURI: task.targetURI, archive: task.archive }, [task.archive.buffer]);
      entry.timer = setTimeout(() => {
        fail(new Error(`Kindred Routes check stopped: ${task.pathname}: WARC recipes did not finish within ${timeoutMs}ms`));
      }, timeoutMs);
    }
  }

  function fail(error) {
    if (failure) return;
    failure = error;
    for (const entry of workers) {
      clearTimeout(entry.timer);
      entry.task?.reject(failure);
      entry.task = null;
      entry.worker.terminate();
    }
    for (const task of queue.splice(0)) task.reject(failure);
  }

  for (let index = 0; index < size; index += 1) {
    const worker = new Worker(new URL(import.meta.url), {
      workerData: { qipRouterKindredWorker: true, stageSpecs },
    });
    const entry = { worker, task: null, timer: null };
    worker.on("message", (message) => {
      if (failure) return;
      // Instantiating every step can take a while, so a worker only takes
      // pages, and their timers only start, once it is ready.
      if (message.ready) {
        idle.push(entry);
        dispatch();
        return;
      }
      clearTimeout(entry.timer);
      const task = entry.task;
      entry.task = null;
      idle.push(entry);
      if (message.response) {
        const { status, headers, body } = message.response;
        task.resolve({ response: { status, headers: new Headers(headers), body } });
      } else {
        task.resolve(message);
      }
      dispatch();
    });
    worker.on("error", fail);
    worker.on("exit", (code) => {
      if (code !== 0) fail(new Error(`kindred check worker exited with code ${code}`));
    });
    workers.push(entry);
  }

  return {
    size,
    // Resolves to { response } for the record at targetURI, { missing: true }
    // when the recipes dropped it, or { error } when they failed. Rejects if
    // any page timed out or a worker died.
    run(pathname, targetURI, archive) {
      if (failure) return Promise.reject(failure);
      return new Promise((resolveTask, rejectTask) => {
        queue.push({ id: nextID++, pathname, targetURI, archive, resolve: resolveTask, reject: rejectTask });
        dispatch();
      });
    },
    close() {
      return Promise.all(workers.map((entry) => entry.worker.terminate()));
    },
  };
}

function runKindredWorker({ stageSpecs }) {
  const instantiate = () => stageSpecs.map((spec) => instantiateStage(spec, spec.module));
  let stages = instantiate();
  parentPort.postMessage({ ready: true });
  parentPort.on("message", ({ id, targetURI, archive }) => {
    let reply;
    try {
      const rendered = renderChain(stages, "application/warc", archive);
      const record = parseWarcResponses(rendered.bytes).find((item) => item.targetURI === targetURI);
      if (!record) reply = { id, missing: true };
      else {
        const { status, headers, body } = record.response;
        reply = { id, response: { status, headers: [...headers], body } };
      }
    } catch (error) {
      reply = { id, error: error.message ?? String(error) };
      // A trap can leave an instance's memory half-written, so start over.
      stages = instantiate();
    }
    parentPort.postMessage(reply, reply.response ? [reply.response.body.buffer] : []);
  });
}

function canonicalPath(pathname) {
  let value;
  try {
    value = decodeURI(pathname || "/");
  } catch {
    return null;
  }
  if (!value.startsWith("/")) value = `/${value}`;
  const parts = [];
  for (const part of value.split("/")) {
    if (!part || part === ".") continue;
    if (part === "..") parts.pop();
    else parts.push(part);
  }
  return `/${parts.join("/")}` || "/";
}

function isCustomElementName(name) {
  if (!/^[a-z][a-z0-9._-]*$/.test(name) || !name.includes("-")) return false;
  return !name.toLowerCase().startsWith("xml");
}

function rawMarkdownRequest(pathname, route) {
  if (route.sourceType !== "text/markdown") return false;
  return [".md", ".markdown"].includes(extname(pathname).toLowerCase());
}

function makeResponse(status, contentType, body, headers = {}, addCharset = true) {
  const resultHeaders = new Headers(headers);
  if (contentType) resultHeaders.set("Content-Type", addCharset ? responseContentType(contentType) : contentType);
  return { status, headers: resultHeaders, body: bytes(body) };
}

function headResponse(response) {
  const headers = new Headers(response.headers);
  if (!headers.has("content-length")) headers.set("content-length", String(response.body.byteLength));
  return { ...response, headers, body: new Uint8Array() };
}

function parentPaths(pathname) {
  const parts = pathname.split("/").filter(Boolean);
  const paths = ["/"];
  let current = "";
  for (let index = 0; index < parts.length - 1; index += 1) {
    current += `/${parts[index]}`;
    paths.push(current);
  }
  return [...new Set(paths)].filter((path) => path !== pathname);
}

const rawTextTags = new Set([
  "script",
  "style",
  "textarea",
  "title",
  "xmp",
  "iframe",
  "noembed",
  "noframes",
  "plaintext",
]);
const kindredLinkRelations = new Set([
  "stylesheet",
  "manifest",
  "preload",
  "modulepreload",
  "prefetch",
]);

function htmlSpace(character) {
  return character === " " || character === "\t" || character === "\n" || character === "\r" || character === "\f";
}

function htmlNameCharacter(character) {
  return character !== undefined && /[A-Za-z0-9:_-]/.test(character);
}

function rawTextEnd(html, tagName, offset) {
  const needle = `</${tagName}`;
  while (offset < html.length) {
    const found = html.indexOf(needle, offset);
    if (found === -1) return -1;
    const next = html[found + needle.length];
    if (next === ">" || next === "/" || htmlSpace(next)) return found;
    offset = found + needle.length;
  }
  return -1;
}

function decodeHTMLAttribute(value) {
  return value.replace(/&(?:amp|quot|apos|lt|gt|#(?:[0-9]+|x[0-9a-fA-F]+));/g, (reference) => {
    if (reference === "&amp;") return "&";
    if (reference === "&quot;") return '"';
    if (reference === "&apos;") return "'";
    if (reference === "&lt;") return "<";
    if (reference === "&gt;") return ">";
    const hexadecimal = reference[2] === "x";
    const digits = reference.slice(hexadecimal ? 3 : 2, -1);
    const codePoint = Number.parseInt(digits, hexadecimal ? 16 : 10);
    try {
      return String.fromCodePoint(codePoint);
    } catch {
      return "\ufffd";
    }
  });
}

function htmlDependencyPaths(body, basePath) {
  const html = decoder.decode(body);
  const paths = [];
  const seen = new Set();

  function addPath(reference) {
    if (!reference) return;
    try {
      const url = new URL(decodeHTMLAttribute(reference), `http://qip.local${basePath}`);
      if (url.origin !== "http://qip.local") return;
      const pathname = canonicalPath(url.pathname);
      if (!pathname || seen.has(pathname)) return;
      if (paths.length === 256) throw new Error(`HTML for ${basePath} references more than 256 Kindred Routes`);
      seen.add(pathname);
      paths.push(pathname);
    } catch (error) {
      if (error?.message?.includes("references more than 256 Kindred Routes")) throw error;
      // Invalid browser URLs do not create Kindred Routes.
    }
  }

  let offset = 0;
  while (offset < html.length) {
    const tagStart = html.indexOf("<", offset);
    if (tagStart === -1) break;
    if (html.startsWith("<!--", tagStart)) {
      const commentEnd = html.indexOf("-->", tagStart + 4);
      if (commentEnd === -1) break;
      offset = commentEnd + 3;
      continue;
    }

    let cursor = tagStart + 1;
    while (htmlSpace(html[cursor])) cursor += 1;
    if (html[cursor] === "/" || html[cursor] === "!" || html[cursor] === "?") {
      const tagEnd = html.indexOf(">", cursor + 1);
      if (tagEnd === -1) break;
      offset = tagEnd + 1;
      continue;
    }

    const nameStart = cursor;
    while (htmlNameCharacter(html[cursor])) cursor += 1;
    if (nameStart === cursor) {
      offset = tagStart + 1;
      continue;
    }
    const tagName = html.slice(nameStart, cursor);
    if (/[A-Z]/.test(tagName)) throw new Error(`HTML for ${basePath} has uppercase tag <${tagName}>`);

    const attributes = new Map();
    let complete = false;
    while (cursor < html.length) {
      while (htmlSpace(html[cursor]) || html[cursor] === "/") cursor += 1;
      if (html[cursor] === ">") {
        cursor += 1;
        complete = true;
        break;
      }
      const attributeStart = cursor;
      while (htmlNameCharacter(html[cursor])) cursor += 1;
      if (attributeStart === cursor) {
        cursor += 1;
        continue;
      }
      const attributeName = html.slice(attributeStart, cursor);
      if (/[A-Z]/.test(attributeName)) {
        throw new Error(`HTML for ${basePath} has uppercase attribute ${attributeName} on <${tagName}>`);
      }
      while (htmlSpace(html[cursor])) cursor += 1;
      let value = "";
      if (html[cursor] === "=") {
        cursor += 1;
        while (htmlSpace(html[cursor])) cursor += 1;
        if (html[cursor] === '"' || html[cursor] === "'") {
          const quote = html[cursor];
          cursor += 1;
          const valueStart = cursor;
          while (cursor < html.length && html[cursor] !== quote) cursor += 1;
          if (cursor >= html.length) break;
          value = html.slice(valueStart, cursor);
          cursor += 1;
        } else {
          const valueStart = cursor;
          while (cursor < html.length && !htmlSpace(html[cursor]) && html[cursor] !== ">") cursor += 1;
          value = html.slice(valueStart, cursor);
        }
      }
      if (!attributes.has(attributeName)) attributes.set(attributeName, value);
    }
    if (!complete) break;

    addPath(attributes.get("src"));
    if (tagName === "link" && attributes.has("href") && attributes.has("rel")) {
      const relations = attributes.get("rel").split(/[\t\n\f\r ]+/).filter(Boolean);
      for (const relation of relations) {
        if (!/^[a-z0-9-]+$/.test(relation)) {
          throw new Error(`HTML for ${basePath} has non-lowercase link rel token ${relation}`);
        }
      }
      if (relations.some((relation) => kindredLinkRelations.has(relation))) addPath(attributes.get("href"));
    }

    offset = cursor;
    if (tagName === "plaintext") break;
    if (rawTextTags.has(tagName)) {
      const closingTag = rawTextEnd(html, tagName, offset);
      if (closingTag === -1) break;
      offset = closingTag;
    }
  }
  return paths;
}

// ---------------------------------------------------------------------------
// Server-rendered partial blocks: <?start name="..."?> ... <?end?>
//
// In a 200 text/html content response, each block is replaced with the output
// of its component pipeline, before the application/warc layer. Keep in sync
// with renderPartialUpdates in application/wasm/qip-router-get.zig; the shared
// oracle is compliance/qip-router-partial-blocks.comply.wasm.
//
// The scanner reads the page as latin1, one character per byte, so the bytes
// outside blocks pass through untouched, even when they are not UTF-8.

const maxPartialBlockCacheEntries = 256;

function latin1(bytes) {
  return Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength).toString("latin1");
}

function latin1Bytes(text) {
  return new Uint8Array(Buffer.from(text, "latin1"));
}

function validUTF8(bytes) {
  try {
    new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    return true;
  } catch {
    return false;
  }
}

function asciiLetter(character) {
  return character !== undefined && /[A-Za-z]/.test(character);
}

// decodeHTMLAttribute over latin1 text: numeric references become their UTF-8
// bytes, so the result is latin1 text too.
function decodeLatin1References(value) {
  return value.replace(/&(?:amp|quot|apos|lt|gt|#(?:[0-9]+|x[0-9a-fA-F]+));/g, (reference) => {
    if (reference === "&amp;") return "&";
    if (reference === "&quot;") return '"';
    if (reference === "&apos;") return "'";
    if (reference === "&lt;") return "<";
    if (reference === "&gt;") return ">";
    const hexadecimal = reference[2] === "x";
    const codePoint = Number.parseInt(reference.slice(hexadecimal ? 3 : 2, -1), hexadecimal ? 16 : 10);
    const scalar = codePoint > 0x10ffff || (codePoint >= 0xd800 && codePoint <= 0xdfff) ? 0xfffd : codePoint;
    return Buffer.from(String.fromCodePoint(scalar), "utf8").toString("latin1");
  });
}

function validMediaType(value) {
  return value.length <= 127 && /^[a-z0-9!#$&^_.+-]+\/[a-z0-9!#$&^_.+-]+$/.test(value);
}

function validUniformKey(key) {
  return /^[a-z][a-z0-9_]{0,62}$/.test(key) && !key.endsWith("_") && !key.includes("__");
}

// Resolves a block's src attribute against the page and returns the canonical
// path of a same-origin reference, or null.
function blockReferencePath(raw, basePath) {
  const reference = decoder.decode(latin1Bytes(decodeLatin1References(raw)));
  try {
    const url = new URL(reference, `http://qip.local${basePath}`);
    if (url.origin !== "http://qip.local") return null;
    return canonicalPath(url.pathname);
  } catch {
    return null;
  }
}

// Decodes a data: URL as the Zig router does: an optional lowercase media type,
// percent escapes, or strict padded base64. Returns null when it is invalid.
function decodeDataURL(url) {
  if (url.length < 5 || url.slice(0, 5).toLowerCase() !== "data:") return null;
  const comma = url.indexOf(",", 5);
  if (comma === -1) return null;
  const trim = (value) => value.replace(/^[\t\n\f\r ]+|[\t\n\f\r ]+$/g, "");
  let meta = trim(url.slice(5, comma));
  const payload = url.slice(comma + 1);
  let base64 = false;
  const semicolon = meta.lastIndexOf(";");
  if (semicolon !== -1) {
    if (trim(meta.slice(semicolon + 1)).toLowerCase() === "base64") {
      base64 = true;
      meta = trim(meta.slice(0, semicolon));
    }
  } else if (meta.toLowerCase() === "base64") {
    return null;
  }
  const firstSemicolon = meta.indexOf(";");
  const rawType = trim(meta.slice(0, firstSemicolon === -1 ? meta.length : firstSemicolon));
  let type = "";
  if (rawType) {
    type = rawType.toLowerCase();
    if (!validMediaType(type)) return null;
  }
  if (base64) {
    const cleaned = payload.replace(/[\t\n\f\r ]/g, "");
    if (!/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(cleaned)) return null;
    const decoded = Buffer.from(cleaned, "base64");
    // Unused bits in the last character must be zero.
    if (decoded.toString("base64") !== cleaned) return null;
    return { bytes: new Uint8Array(decoded), type };
  }
  const text = payload.replace(/%([0-9a-fA-F]{2})/g, (_, hex) => String.fromCharCode(Number.parseInt(hex, 16)));
  return { bytes: latin1Bytes(text), type };
}

// Integer uniforms: decimal, 0x hexadecimal (as raw bits) or negative
// decimal, with underscores allowed between digits, as Zig's std.fmt parses
// them. Returns a BigInt of the given width, or null.
function parseUniformInteger(raw, bits) {
  const digits = (value, hex) => {
    const pattern = hex ? /^[0-9a-fA-F]+(?:_+[0-9a-fA-F]+)*$/ : /^[0-9]+(?:_+[0-9]+)*$/;
    return pattern.test(value) ? BigInt(`${hex ? "0x" : ""}${value.replaceAll("_", "")}`) : null;
  };
  const range = 1n << BigInt(bits);
  if (/^0[xX]/.test(raw)) {
    const value = digits(raw.slice(2), true);
    return value !== null && value < range ? BigInt.asIntN(bits, value) : null;
  }
  if (raw.startsWith("-")) {
    const value = digits(raw.slice(1), false);
    return value !== null && value <= range / 2n ? -value : null;
  }
  const value = digits(raw, false);
  return value !== null && value < range ? BigInt.asIntN(bits, value) : null;
}

function parseUniformFloat(raw, single) {
  const decimal = "[0-9]+(?:_[0-9]+)*";
  const hex = "[0-9a-fA-F]+(?:_[0-9a-fA-F]+)*";
  let value = null;
  let match;
  if (new RegExp(`^[+-]?(?:${decimal}(?:\\.(?:${decimal})?)?|\\.${decimal})(?:[eE][+-]?${decimal})?$`).test(raw)) {
    value = Number(raw.replaceAll("_", ""));
  } else if ((match = new RegExp(`^([+-]?)0[xX](?:(${hex})(?:\\.(${hex})?)?|\\.(${hex}))(?:[pP]([+-]?${decimal}))?$`).exec(raw))) {
    const whole = (match[2] ?? "").replaceAll("_", "");
    const fraction = (match[3] ?? match[4] ?? "").replaceAll("_", "");
    const exponent = Number((match[5] ?? "0").replaceAll("_", "")) - 4 * fraction.length;
    value = Number(BigInt(`0x${whole}${fraction}`)) * 2 ** exponent;
    if (match[1] === "-") value = -value;
  }
  if (value === null) return null;
  if (single) value = Math.fround(value);
  return Number.isFinite(value) ? value : null;
}

// The parameter and result types of each exported function, read from the
// type, import, function and export sections. The JS API does not expose
// signatures, and a setter's type decides how its uniform value is parsed.
function exportedFunctionSignatures(wasm) {
  let offset = 8;
  const uleb = () => {
    let value = 0;
    let scale = 1;
    let byte;
    do {
      byte = wasm[offset++];
      if (byte === undefined) throw new Error("truncated Wasm module");
      value += (byte & 0x7f) * scale;
      scale *= 128;
    } while (byte & 0x80);
    return value;
  };
  const types = [];
  const functionTypes = [];
  const exports = [];
  while (offset < wasm.length) {
    const id = wasm[offset++];
    const size = uleb();
    const end = offset + size;
    if (id === 1) {
      for (let count = uleb(); count > 0; count -= 1) {
        if (wasm[offset++] !== 0x60) throw new Error("unsupported Wasm type form");
        const paramCount = uleb();
        const params = [...wasm.subarray(offset, offset + paramCount)];
        offset += paramCount;
        const resultCount = uleb();
        const results = [...wasm.subarray(offset, offset + resultCount)];
        offset += resultCount;
        types.push({ params, results });
      }
    } else if (id === 2) {
      for (let count = uleb(); count > 0; count -= 1) {
        offset += uleb();
        offset += uleb();
        const kind = wasm[offset++];
        if (kind === 0) functionTypes.push(uleb());
        else throw new Error("components must not import");
      }
    } else if (id === 3) {
      for (let count = uleb(); count > 0; count -= 1) functionTypes.push(uleb());
    } else if (id === 7) {
      for (let count = uleb(); count > 0; count -= 1) {
        const length = uleb();
        const name = decoder.decode(wasm.subarray(offset, offset + length));
        offset += length;
        const kind = wasm[offset++];
        const index = uleb();
        exports.push({ name, signature: kind === 0 ? types[functionTypes[index]] ?? null : null });
      }
    }
    offset = end;
  }
  return exports;
}

function escapeHTMLText(text) {
  return text.replace(/[&<>]/g, (character) => (character === "&" ? "&amp;" : character === "<" ? "&lt;" : "&gt;"));
}

function escapeHTMLAttribute(text) {
  return escapeHTMLText(text).replaceAll('"', "&quot;");
}

function isStartPIAt(html, position) {
  if (!html.startsWith("<?start", position)) return false;
  const after = html[position + 7];
  return htmlSpace(after) || (after === "?" && html[position + 8] === ">");
}

function endPILength(html, position) {
  if (!html.startsWith("<?end", position)) return null;
  let cursor = position + 5;
  while (htmlSpace(html[cursor])) cursor += 1;
  return html[cursor] === "?" && html[cursor + 1] === ">" ? cursor + 2 - position : null;
}

// HTML only opens a tag when `<` is followed by a letter, or `</` by a letter.
function tagNameStart(html, lessThan) {
  if (asciiLetter(html[lessThan + 1])) return lessThan + 1;
  if (html[lessThan + 1] === "/" && asciiLetter(html[lessThan + 2])) return lessThan + 2;
  return null;
}

// The offset just past a tag whose name ends at start. A quote only opens a
// value right after `=`, so an apostrophe elsewhere does not swallow markup.
function skipTagRest(html, start) {
  let cursor = start;
  while (cursor < html.length) {
    const character = html[cursor];
    if (character === ">") return cursor + 1;
    cursor += 1;
    if (character !== "=") continue;
    while (htmlSpace(html[cursor])) cursor += 1;
    const quote = html[cursor];
    if (quote === '"' || quote === "'") {
      const close = html.indexOf(quote, cursor + 1);
      if (close === -1) return html.length;
      cursor = close + 1;
    }
  }
  return html.length;
}

// Reads a quoted or unquoted attribute value at cursor, just after a name.
// stop says where an unquoted value ends. Returns null for an unclosed quote.
function readAttributeValue(html, cursor, stop) {
  while (htmlSpace(html[cursor])) cursor += 1;
  if (html[cursor] !== "=") return { value: "", cursor };
  cursor += 1;
  while (htmlSpace(html[cursor])) cursor += 1;
  const quote = html[cursor];
  if (quote === '"' || quote === "'") {
    const close = html.indexOf(quote, cursor + 1);
    if (close === -1) return null;
    return { value: html.slice(cursor + 1, close), cursor: close + 1 };
  }
  const start = cursor;
  while (cursor < html.length && !htmlSpace(html[cursor]) && !stop(cursor)) cursor += 1;
  return { value: html.slice(start, cursor), cursor };
}

function parseStartPI(html, start, fail) {
  let cursor = start + "<?start".length;
  let name = null;
  let alt = null;
  while (cursor < html.length) {
    while (htmlSpace(html[cursor])) cursor += 1;
    if (html[cursor] === "?" && html[cursor + 1] === ">") {
      // The name identifies the block, as in Declarative Partial Updates.
      if (!name) fail("<?start ...?> needs a non-empty name attribute");
      return { name, alt, next: cursor + 2 };
    }
    const attributeStart = cursor;
    while (htmlNameCharacter(html[cursor])) cursor += 1;
    if (attributeStart === cursor) fail("malformed <?start ...?>");
    const attributeName = html.slice(attributeStart, cursor);
    if (/[A-Z]/.test(attributeName)) fail(`uppercase attribute ${attributeName} on <?start ...?>`);
    const read = readAttributeValue(html, cursor, (index) => html[index] === "?" && html[index + 1] === ">");
    if (!read) fail("unclosed attribute value in <?start ...?>");
    cursor = read.cursor;
    if (attributeName === "name") {
      if (name !== null) fail("<?start ...?> has two name attributes");
      name = read.value;
    } else if (attributeName === "alt") {
      if (alt !== null) fail("<?start ...?> has two alt attributes");
      alt = read.value;
    } else {
      fail(`<?start ...?> has unknown attribute ${attributeName}; only name and alt are allowed`);
    }
  }
  fail("unclosed <?start ...?>");
}

function findMatchingEndPI(html, start, fail) {
  let cursor = start;
  while (cursor < html.length) {
    const lessThan = html.indexOf("<", cursor);
    if (lessThan === -1) break;
    if (html.startsWith("<!--", lessThan)) {
      const commentEnd = html.indexOf("-->", lessThan + 4);
      if (commentEnd === -1) fail("unclosed comment inside the block");
      cursor = commentEnd + 3;
      continue;
    }
    const endLength = endPILength(html, lessThan);
    if (endLength !== null) return { start: lessThan, after: lessThan + endLength };
    if (isStartPIAt(html, lessThan)) fail("blocks cannot be nested");
    const nameStart = tagNameStart(html, lessThan);
    if (nameStart === null) {
      cursor = lessThan + 1;
      continue;
    }
    let nameEnd = nameStart;
    while (htmlNameCharacter(html[nameEnd])) nameEnd += 1;
    cursor = skipTagRest(html, nameEnd);
  }
  fail("<?start ...?> has no matching <?end?>");
}

function parseBlockTag(html, start, fail) {
  let cursor = start + 1;
  while (htmlNameCharacter(html[cursor])) cursor += 1;
  if (cursor === start + 1) fail("expected an element inside the block");
  const name = html.slice(start + 1, cursor);
  if (/[A-Z]/.test(name)) fail(`uppercase element <${name}> inside the block`);
  const attributes = new Map();
  while (cursor < html.length) {
    while (htmlSpace(html[cursor])) cursor += 1;
    if (html[cursor] === "/" && html[cursor + 1] === ">") return { name, attributes, selfClosing: true, next: cursor + 2 };
    if (html[cursor] === ">") return { name, attributes, selfClosing: false, next: cursor + 1 };
    const attributeStart = cursor;
    while (htmlNameCharacter(html[cursor])) cursor += 1;
    if (attributeStart === cursor) fail(`malformed <${name}>`);
    const attributeName = html.slice(attributeStart, cursor);
    if (/[A-Z]/.test(attributeName)) fail(`uppercase attribute ${attributeName} on <${name}>`);
    const read = readAttributeValue(html, cursor, (index) => html[index] === ">" || (html[index] === "/" && html[index + 1] === ">"));
    if (!read) fail(`unclosed attribute value on <${name}>`);
    cursor = read.cursor;
    if (attributes.has(attributeName)) fail(`<${name}> has two ${attributeName} attributes`);
    attributes.set(attributeName, read.value);
  }
  fail(`unclosed <${name}>`);
}

function skipSpaceAndComments(html, start, fail) {
  let cursor = start;
  while (cursor < html.length) {
    while (htmlSpace(html[cursor])) cursor += 1;
    if (!html.startsWith("<!--", cursor)) break;
    const commentEnd = html.indexOf("-->", cursor + 4);
    if (commentEnd === -1) fail("unclosed comment inside the block");
    cursor = commentEnd + 3;
  }
  return cursor;
}

// Returns the offset after `</tagName>` at start, or null.
function closingTagEnd(html, start, tagName) {
  if (!html.startsWith(`</${tagName}`, start)) return null;
  let cursor = start + 2 + tagName.length;
  if (htmlNameCharacter(html[cursor])) return null;
  while (htmlSpace(html[cursor])) cursor += 1;
  return html[cursor] === ">" ? cursor + 1 : null;
}

// Adds a tag's data-uniform-* attributes to uniforms, a Map from key to raw
// value. A later attribute with the same key replaces the earlier one.
function collectBlockUniforms(tag, uniforms, fail) {
  for (const [name, value] of tag.attributes) {
    if (!name.startsWith("data-uniform-")) continue;
    const key = name.slice("data-uniform-".length);
    if (!key) fail(`<${tag.name}> has an empty data-uniform- attribute`);
    uniforms.set(key, value);
  }
}

// Parses one block's markup into its input and steps, resolving every src.
async function parsePartialBlock(inner, basePath, host, fail) {
  let input = null;
  const steps = [];
  let cursor = 0;
  const optionalClose = (tag, tagName) => {
    if (tag.selfClosing) return tag.next;
    return closingTagEnd(inner, skipSpaceAndComments(inner, tag.next, fail), tagName) ?? tag.next;
  };
  const resolveStep = async (src) => {
    const pathname = blockReferencePath(src, basePath);
    let component = null;
    try {
      if (pathname !== null) component = await host.component(pathname);
    } catch (error) {
      fail(`step ${src}: ${error.message ?? error}`);
    }
    if (!component) fail(`step ${src} is not a component or file in the site`);
    return component;
  };
  while (true) {
    cursor = skipSpaceAndComments(inner, cursor, fail);
    if (cursor >= inner.length) break;
    if (inner[cursor] !== "<") fail("text inside a block must be in <qip-input>");
    const tag = parseBlockTag(inner, cursor, fail);
    cursor = tag.next;
    if (tag.name === "qip-input") {
      if (input) fail("a block has at most one input");
      for (const name of tag.attributes.keys()) {
        if (name !== "src" && name !== "type" && name !== "name") fail(`<qip-input> has unknown attribute ${name}`);
      }
      const explicitType = tag.attributes.get("type");
      if (explicitType !== undefined && !validMediaType(explicitType)) fail(`<qip-input> has invalid type ${explicitType}`);
      input = { bytes: new Uint8Array(), type: "" };
      const src = tag.attributes.get("src");
      if (src !== undefined) {
        const decoded = decodeLatin1References(src).replace(/^[\t\n\f\r ]+|[\t\n\f\r ]+$/g, "");
        if (decoded.slice(0, 5).toLowerCase() === "data:") {
          input = decodeDataURL(decoded);
          if (!input) fail(`<qip-input> has an invalid data: URL`);
        } else {
          const pathname = blockReferencePath(src, basePath);
          input = pathname === null ? null : await host.file(pathname);
          if (!input) fail(`input ${src} is not a file in the site`);
        }
        cursor = optionalClose(tag, "qip-input");
      } else if (!tag.selfClosing) {
        const close = inner.indexOf("</qip-input", cursor);
        const after = close === -1 ? null : closingTagEnd(inner, close, "qip-input");
        if (after === null) fail("<qip-input> is not closed");
        input.bytes = latin1Bytes(decodeLatin1References(inner.slice(cursor, close)));
        cursor = after;
      }
      if (explicitType !== undefined) input.type = explicitType;
    } else if (tag.name === "input") {
      if (input) fail("a block has at most one input");
      if (tag.attributes.get("name") !== "input") fail(`an <input> in a block must have name="input"`);
      const inputType = tag.attributes.get("type");
      if (inputType !== undefined && inputType !== "hidden" && inputType !== "text") fail(`<input type="${inputType}"> cannot be a block input`);
      input = { bytes: new Uint8Array(), type: "" };
      const dataType = tag.attributes.get("data-type");
      if (dataType !== undefined) {
        if (!validMediaType(dataType)) fail(`<input> has invalid data-type ${dataType}`);
        input.type = dataType;
      }
      const value = tag.attributes.get("value");
      if (value !== undefined) input.bytes = latin1Bytes(decodeLatin1References(value));
    } else if (tag.name === "qip-step") {
      const stepType = tag.attributes.get("type");
      if (stepType !== undefined && stepType !== "application/wasm") fail(`<qip-step> has type ${stepType}, not application/wasm`);
      const defaults = new Map();
      collectBlockUniforms(tag, defaults, fail);
      const sources = [];
      const src = tag.attributes.get("src");
      if (src !== undefined) {
        sources.push({ src, component: await resolveStep(src), uniforms: defaults });
        cursor = optionalClose(tag, "qip-step");
      } else {
        if (tag.selfClosing) fail("<qip-step> needs a src attribute or <source> children");
        while (true) {
          cursor = skipSpaceAndComments(inner, cursor, fail);
          if (cursor >= inner.length) fail("<qip-step> is not closed");
          const after = closingTagEnd(inner, cursor, "qip-step");
          if (after !== null) {
            cursor = after;
            break;
          }
          if (inner[cursor] !== "<") fail("text inside <qip-step>");
          const child = parseBlockTag(inner, cursor, fail);
          cursor = child.next;
          if (child.name !== "source") fail(`<${child.name}> inside <qip-step>; only <source> is allowed`);
          const sourceType = child.attributes.get("type");
          if (sourceType !== undefined && sourceType !== "application/wasm") fail(`<source> has type ${sourceType}, not application/wasm`);
          const childSrc = child.attributes.get("src");
          if (childSrc === undefined) fail("<source> inside <qip-step> needs a src attribute");
          const uniforms = new Map(defaults);
          collectBlockUniforms(child, uniforms, fail);
          sources.push({ src: childSrc, component: await resolveStep(childSrc), uniforms });
        }
        if (sources.length === 0) fail("<qip-step> has no <source>");
      }
      steps.push(sources);
    } else {
      fail(`<${tag.name}> is not allowed in a block; use <qip-input> and <qip-step>`);
    }
  }
  if (steps.length === 0) fail("a block needs at least one <qip-step>");
  return { input: input ?? { bytes: new Uint8Array(), type: "" }, steps };
}

// Sets one data-uniform-* value through the component's uniform_set_<key>
// setter, parsing the value for the setter's parameter type.
function applyBlockUniform(stage, component, key, raw, label) {
  if (!validUniformKey(key)) throw new Error(`${label} has invalid uniform key ${key}`);
  const value = decodeLatin1References(raw).replace(/^[\t\n\f\r ]+|[\t\n\f\r ]+$/g, "");
  if (!value) throw new Error(`${label} uniform ${key} is empty`);
  const prefix = `uniform_set_${key}`;
  const setters = component.exports.filter(({ name }) =>
    name.startsWith(prefix) && (name.length === prefix.length || name.startsWith("__", prefix.length)));
  if (setters.length !== 1) {
    throw new Error(setters.length ? `${label} exports more than one setter for uniform ${key}` : `${label} does not export ${prefix}`);
  }
  const [{ name, signature }] = setters;
  if (!signature || signature.params.length !== 1 || signature.results.length !== 1 ||
    signature.results[0] !== signature.params[0] || typeof stage.exports[name] !== "function") {
    throw new Error(`${label} ${name} must take and return one scalar`);
  }
  let argument = null;
  switch (signature.params[0]) {
    case 0x7f: {
      const parsed = parseUniformInteger(value, 32);
      argument = parsed === null ? null : Number(parsed);
      break;
    }
    case 0x7e: argument = parseUniformInteger(value, 64); break;
    case 0x7d: argument = parseUniformFloat(value, true); break;
    case 0x7c: argument = parseUniformFloat(value, false); break;
  }
  if (argument === null) throw new Error(`${label} uniform ${key} has invalid value ${JSON.stringify(value)}`);
  stage.exports[name](argument);
}

// Runs one <source> of a step in a fresh instance. Returns null when the
// source may be skipped: alternatives are allowed and it rejected the input
// or declares a different input type.
function runBlockSource(source, input, type, allowSkip) {
  const label = `step ${source.src}`;
  const stage = instantiateStage({ label }, source.component.module);
  if (stage.inputType && type && stage.inputType !== type) {
    if (allowSkip) return null;
    throw new Error(`${label} expects ${stage.inputType}, got ${type}`);
  }
  let bytes;
  try {
    bytes = runStage(stage, input, () => {
      for (const [key, raw] of source.uniforms) applyBlockUniform(stage, source.component, key, raw, label);
    });
  } catch (error) {
    if (allowSkip && error?.qipRejected) return null;
    throw error;
  }
  const outputType = stage.outputType || (stage.clearsContentType ? "" : type);
  return { bytes, type: outputType };
}

function runPartialPipeline(input, steps) {
  let current = input;
  for (const [index, sources] of steps.entries()) {
    let accepted = null;
    for (const source of sources) {
      accepted = runBlockSource(source, current.bytes, current.type, sources.length > 1);
      if (accepted) break;
    }
    if (!accepted) throw new Error(`every <source> of step ${index + 1} rejected its input`);
    current = accepted;
  }
  return current;
}

function partialPipelineKey(input, steps) {
  const hash = createHash("sha256").update("qip:partial-block:v1\0").update(input.type).update("\0").update(input.bytes);
  for (const sources of steps) {
    hash.update("\0step");
    for (const source of sources) {
      hash.update(`\0${source.component.sha}`);
      for (const [key, value] of source.uniforms) hash.update(`\0${key}=${value}`);
    }
  }
  return hash.digest("hex");
}

// Turns a pipeline's output into markup: text/html as is, image/* as an
// <img> with a data: URL, and any other UTF-8 as escaped text.
function partialBlockMarkup(output, alt, fail) {
  const isImage = output.type.startsWith("image/");
  if (alt !== null && !isImage) fail(`alt is only allowed when the output is an image, not ${output.type || "untyped bytes"}`);
  if (isImage) {
    let markup = `<img src="data:${output.type};base64,${Buffer.from(output.bytes).toString("base64")}"`;
    if (alt !== null) markup += ` alt="${escapeHTMLAttribute(decodeLatin1References(alt))}"`;
    return `${markup}>`;
  }
  if (!validUTF8(output.bytes)) fail(`output is not UTF-8 and its type ${output.type || "(none)"} is not image/*`);
  const text = latin1(output.bytes);
  return output.type === "text/html" ? text : escapeHTMLText(text);
}

// Resolves block inputs and steps against one router generation, compiles
// each component once, and remembers pipeline results. Components are
// deterministic, so a result depends only on the input, its type, and each
// step's module bytes and uniforms; a block in a parent layout then runs once
// rather than once per child page.
function createPartialBlockHost(current) {
  const modules = new Map();
  const results = new Map();
  return {
    async file(pathname) {
      const component = current.components.get(pathname);
      if (component) return { bytes: new Uint8Array(await readFile(component.filePath)), type: "application/wasm" };
      const element = current.elements.get(pathname);
      if (element) return { bytes: new Uint8Array(await readFile(element.filePath)), type: "text/javascript" };
      // The file as written, before content recipes.
      const route = current.contextRoutes.get(pathname);
      if (route) return { bytes: new Uint8Array(await readFile(route.filePath)), type: route.sourceType };
      return null;
    },
    async component(pathname) {
      const file = current.components.get(pathname) ?? current.contextRoutes.get(pathname);
      if (!file) return null;
      const wasm = new Uint8Array(await readFile(file.filePath));
      const sha = sha256Hex(wasm);
      // Content files are not checked at load, and components may have
      // changed since; passing verdicts are cached, so this is cheap.
      if (current.wasmChecks.active) current.wasmChecks.checkAll([{ filePath: file.filePath, bytes: wasm, sha }]);
      let compiled = modules.get(sha);
      if (!compiled) {
        const module = await WebAssembly.compile(wasm);
        const imports = WebAssembly.Module.imports(module);
        if (imports.length !== 0) throw new Error(`imports ${imports[0].module}.${imports[0].name}`);
        compiled = { module, sha, exports: exportedFunctionSignatures(wasm) };
        modules.set(sha, compiled);
      }
      return compiled;
    },
    run(input, steps) {
      const key = partialPipelineKey(input, steps);
      let output = results.get(key);
      if (!output) {
        output = runPartialPipeline(input, steps);
        if (results.size === maxPartialBlockCacheEntries) results.delete(results.keys().next().value);
        results.set(key, output);
      }
      return output;
    },
  };
}

// Replaces every block in body. host resolves site files and components and
// caches pipeline results; source is the page's file, used to say where a
// failing block is. Returns body itself when it has no block.
async function renderPartialBlocks(body, basePath, host, source) {
  const html = latin1(body);
  if (!html.includes("<?start") && !html.includes("<?end")) return body;
  const sourceText = source ? latin1(source.bytes) : "";
  let sourceCursor = 0;
  // Where a block's opening instruction is in the page's file, when the file
  // contains it verbatim. Blocks keep their order, so the search resumes.
  const locate = (position) => {
    const close = html.indexOf("?>", position);
    const found = close === -1 ? -1 : sourceText.indexOf(html.slice(position, close + 2), sourceCursor);
    if (found === -1) return basePath;
    sourceCursor = found + close + 2 - position;
    const line = sourceText.slice(0, found).split("\n").length;
    return `${displayPath(source.filePath)}:${line}`;
  };
  const parts = [];
  const names = new Set();
  let copied = 0;
  let offset = 0;
  while (offset < html.length) {
    const tagStart = html.indexOf("<", offset);
    if (tagStart === -1) break;
    if (html.startsWith("<!--", tagStart)) {
      const commentEnd = html.indexOf("-->", tagStart + 4);
      if (commentEnd === -1) break;
      offset = commentEnd + 3;
      continue;
    }
    const isStart = isStartPIAt(html, tagStart);
    if (isStart || endPILength(html, tagStart) !== null) {
      const where = locate(tagStart);
      let label = "";
      const fail = (message) => {
        throw new Error(`${where}: ${label}${message}`);
      };
      if (!isStart) fail("<?end?> has no matching <?start ...?>");
      const start = parseStartPI(html, tagStart, fail);
      label = `block ${JSON.stringify(start.name)}: `;
      if (names.has(start.name)) fail("another block on this page has the same name");
      names.add(start.name);
      const end = findMatchingEndPI(html, start.next, fail);
      locate(end.start);
      const block = await parsePartialBlock(html.slice(start.next, end.start), basePath, host, fail);
      let output;
      try {
        output = host.run(block.input, block.steps);
      } catch (error) {
        fail(error instanceof WebAssembly.RuntimeError ? `trapped: ${error.message}` : error.message ?? String(error));
      }
      parts.push(html.slice(copied, tagStart), partialBlockMarkup(output, start.alt, fail));
      copied = end.after;
      offset = end.after;
      continue;
    }
    const lead = html[tagStart + 1];
    if (lead === "!" || lead === "?") {
      const tagEnd = html.indexOf(">", tagStart + 1);
      if (tagEnd === -1) break;
      offset = tagEnd + 1;
      continue;
    }
    const nameStart = tagNameStart(html, tagStart);
    if (nameStart === null) {
      offset = tagStart + 1;
      continue;
    }
    let cursor = nameStart;
    while (htmlNameCharacter(html[cursor])) cursor += 1;
    const tagName = html.slice(nameStart, cursor);
    offset = skipTagRest(html, cursor);
    if (lead === "/") continue;
    if (tagName === "plaintext") break;
    if (rawTextTags.has(tagName)) {
      const closingTag = rawTextEnd(html, tagName, offset);
      if (closingTag === -1) break;
      offset = closingTag;
    }
  }
  parts.push(html.slice(copied));
  return latin1Bytes(parts.join(""));
}

function headerEntries(headers) {
  return [...headers.entries()]
    .map(([name, value]) => [
      name.split("-").map((part) => part ? part[0].toUpperCase() + part.slice(1).toLowerCase() : part).join("-"),
      value,
    ])
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
}

function recordID(targetURI, payload) {
  const hash = createHash("sha256")
    .update("qip:warc-response:v1\0")
    .update(targetURI)
    .update("\0")
    .update(payload)
    .digest()
    .subarray(0, 16);
  hash[6] = (hash[6] & 0x0f) | 0x80;
  hash[8] = (hash[8] & 0x3f) | 0x80;
  const hex = hash.toString("hex");
  return `<urn:uuid:${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}>`;
}

// Keep in sync with PayloadDigest in internal/warc/warc.go.
function payloadDigest(payload) {
  return `sha256:${createHash("sha256").update(payload).digest("hex")}`;
}

function digestValueMatches(value, sum) {
  if (/^[0-9a-fA-F]{64}$/.test(value)) return value.toLowerCase() === sum.toString("hex");
  const trimmed = value.replace(/=+$/, "");
  if (/^[A-Za-z2-7]{52}$/.test(trimmed)) return trimmed.toUpperCase() === base32(sum);
  return trimmed === sum.toString("base64").replace(/=+$/, "") || trimmed === sum.toString("base64url");
}

function base32(data) {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  let output = "";
  let bits = 0;
  let value = 0;
  for (const byte of data) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += alphabet[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) output += alphabet[(value << (5 - bits)) & 31];
  return output;
}

// Keep in sync with PayloadDigester in internal/warc/warc.go: adds a sha256
// WARC-Payload-Digest to response and resource records that lack one, rejects
// stale sha256 digests, and skips rehashing payloads unchanged since the
// previous apply.
function createPayloadDigester() {
  let verified = new Map();
  return {
    apply(archive) {
      const data = Buffer.from(archive.buffer, archive.byteOffset, archive.byteLength);
      const next = new Map();
      const chunks = [];
      let copied = 0;
      let cursor = 0;
      let recordNumber = 0;
      while (cursor < data.byteLength) {
        recordNumber += 1;
        const headerEnd = data.indexOf("\r\n\r\n", cursor);
        if (headerEnd < 0) throw new Error(`WARC record ${recordNumber} is missing its header terminator`);
        let length = -1;
        let warcType = "";
        let targetURI = "";
        let digest = null;
        for (const line of data.toString("latin1", cursor, headerEnd).split("\r\n").slice(1)) {
          const colon = line.indexOf(":");
          if (colon <= 0 || line[0] === " " || line[0] === "\t") continue;
          const name = line.slice(0, colon).trim().toLowerCase();
          const value = line.slice(colon + 1).trim();
          if (name === "content-length") {
            length = /^\d+$/.test(value) ? Number(value) : NaN;
            if (!Number.isSafeInteger(length)) throw new Error(`WARC record ${recordNumber} has invalid Content-Length ${value}`);
          } else if (name === "warc-type") warcType = value.toLowerCase();
          else if (name === "warc-target-uri") targetURI = value;
          else if (name === "warc-payload-digest") digest = value;
        }
        if (length < 0) throw new Error(`WARC record ${recordNumber} is missing content-length`);
        const blockStart = headerEnd + 4;
        const blockEnd = blockStart + length;
        if (blockEnd > data.byteLength) throw new Error(`WARC record ${recordNumber} block exceeds the archive`);
        const following = Math.min(blockEnd + 4, data.byteLength);

        let payload = null;
        if (warcType === "response") {
          const httpEnd = data.indexOf("\r\n\r\n", blockStart);
          if (httpEnd >= 0 && httpEnd + 4 <= blockEnd) payload = data.subarray(httpEnd + 4, blockEnd);
        } else if (warcType === "resource") {
          payload = data.subarray(blockStart, blockEnd);
        }
        if (payload) {
          const colon = digest?.indexOf(":") ?? -1;
          const algorithm = colon >= 0 ? digest.slice(0, colon).toLowerCase() : digest;
          if (digest !== null && algorithm === "sha256") {
            const value = digest.slice(colon + 1).trim();
            const previous = verified.get(value);
            if (!previous || !previous.equals(payload)) {
              const sum = createHash("sha256").update(payload).digest();
              if (!digestValueMatches(value, sum)) {
                throw new Error(`WARC record ${recordNumber} ${targetURI} has a WARC-Payload-Digest that does not match its payload`);
              }
            }
            next.set(value, payload);
          } else if (digest === null) {
            const labelled = payloadDigest(payload);
            next.set(labelled.slice("sha256:".length), payload);
            chunks.push(data.subarray(copied, headerEnd), encoder.encode(`\r\nWARC-Payload-Digest: ${labelled}`));
            copied = headerEnd;
          }
        }
        cursor = following;
      }
      verified = next;
      if (chunks.length === 0) return archive;
      chunks.push(data.subarray(copied));
      return concat(chunks);
    },
  };
}

function concat(chunks) {
  const length = chunks.reduce((sum, chunk) => sum + chunk.byteLength, 0);
  const output = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    output.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return output;
}

function buildWarcRecord(targetURI, response) {
  const headers = new Headers(response.headers);
  headers.delete("transfer-encoding");
  headers.set("content-length", String(response.body.byteLength));
  const statusText = STATUS_CODES[response.status] ?? "Status";
  let httpHead = `HTTP/1.1 ${response.status} ${statusText}\r\n`;
  for (const [name, value] of headerEntries(headers)) httpHead += `${name}: ${value}\r\n`;
  httpHead += "\r\n";
  const payload = concat([encoder.encode(httpHead), response.body]);
  const warcHead =
    `WARC/1.1\r\n` +
    `WARC-Type: response\r\n` +
    `WARC-Target-URI: ${targetURI}\r\n` +
    `WARC-Date: 2000-01-01T00:00:00Z\r\n` +
    `WARC-Record-ID: ${recordID(targetURI, payload)}\r\n` +
    `WARC-Payload-Digest: ${payloadDigest(response.body)}\r\n` +
    `Content-Type: application/http; msgtype=response\r\n` +
    `Content-Length: ${payload.byteLength}\r\n\r\n`;
  return concat([encoder.encode(warcHead), payload, encoder.encode("\r\n\r\n")]);
}

function findHeaderEnd(data, start) {
  for (let index = start; index + 3 < data.byteLength; index += 1) {
    if (data[index] === 13 && data[index + 1] === 10 && data[index + 2] === 13 && data[index + 3] === 10) {
      return index + 4;
    }
  }
  return -1;
}

function parseHeaderBlock(data, start, end) {
  const text = decoder.decode(data.subarray(start, end));
  const lines = text.replace(/\r\n\r\n$/, "").split("\r\n");
  const headers = new Headers();
  for (const line of lines.slice(1)) {
    const colon = line.indexOf(":");
    if (colon <= 0) continue;
    headers.append(line.slice(0, colon), line.slice(colon + 1).trim());
  }
  return { firstLine: lines[0], headers };
}

function parseWarcResponses(archive) {
  const responses = [];
  let cursor = 0;
  while (cursor < archive.byteLength) {
    while (archive[cursor] === 13 || archive[cursor] === 10) cursor += 1;
    if (cursor >= archive.byteLength) break;
    const recordStart = cursor;
    const headerEnd = findHeaderEnd(archive, cursor);
    if (headerEnd < 0) throw new Error("WARC header terminator not found");
    const warcHeader = parseHeaderBlock(archive, cursor, headerEnd);
    if (warcHeader.firstLine !== "WARC/1.1") throw new Error("WARC record must use WARC/1.1");
    const length = Number(warcHeader.headers.get("content-length"));
    if (!Number.isSafeInteger(length) || length < 0) throw new Error("invalid WARC Content-Length");
    const payloadEnd = headerEnd + length;
    if (payloadEnd > archive.byteLength) throw new Error("WARC payload exceeds archive length");
    if (warcHeader.headers.get("warc-type")?.toLowerCase() === "response") {
      const httpHeaderEnd = findHeaderEnd(archive, headerEnd);
      if (httpHeaderEnd < 0 || httpHeaderEnd > payloadEnd) throw new Error("HTTP header terminator not found");
      const httpHeader = parseHeaderBlock(archive, headerEnd, httpHeaderEnd);
      const status = Number(httpHeader.firstLine.split(/\s+/)[1]);
      const body = archive.slice(httpHeaderEnd, payloadEnd);
      const declared = Number(httpHeader.headers.get("content-length"));
      if (declared !== body.byteLength) throw new Error("HTTP Content-Length does not match body");
      responses.push({
        targetURI: warcHeader.headers.get("warc-target-uri") ?? "",
        response: { status, headers: httpHeader.headers, body },
        recordStart,
        recordEnd: Math.min(payloadEnd + 4, archive.byteLength),
      });
    }
    cursor = payloadEnd + 4;
  }
  return responses;
}

function removeWarcResponses(archive, targetURIs) {
  if (targetURIs.size === 0) return archive;
  const parts = [];
  let copied = 0;
  for (const record of parseWarcResponses(archive)) {
    if (!targetURIs.has(record.targetURI)) continue;
    parts.push(archive.subarray(copied, record.recordStart));
    copied = record.recordEnd;
  }
  parts.push(archive.subarray(copied));
  return concat(parts);
}

function isKindredParentResponse(response) {
  return response?.status === 200 && Boolean(response.headers.get("content-type")?.startsWith("text/html"));
}

async function existingDirectory(path, label) {
  try {
    if (!(await stat(path)).isDirectory()) throw new Error(`${label} ${path} is not a directory`);
    return path;
  } catch (error) {
    if (error?.code === "ENOENT" && label !== "content directory") return path;
    throw error;
  }
}

export async function createQIPRouter(options = {}) {
  const contentRoot = resolve(options.contentRoot ?? options.root ?? ".");
  await existingDirectory(contentRoot, "content directory");
  const recipesRoot = resolve(options.recipesRoot ?? join(contentRoot, "_recipes"));
  const componentsRoot = resolve(options.componentsRoot ?? join(contentRoot, "_components"));
  const elementsRoot = resolve(options.elementsRoot ?? join(contentRoot, "_elements"));
  const wasmChecksRoot = resolve(options.wasmChecksRoot ?? join(contentRoot, wasmChecksDirectory));
  await existingDirectory(wasmChecksRoot, "Wasm checks directory");
  // Shared across reloads: passing check verdicts and compiled checks.
  const wasmCheckCache = { passes: new Set(), compiled: new Map() };
  const contentFilter = createContentFilter({ include: options.include, exclude: options.exclude });
  let generation;

  async function loadGeneration() {
    const [contextRoutes, components, elements, recipeSpecs, wasmChecks, sourceMultiparts] = await Promise.all([
      discoverContentRoutes(contentRoot),
      discoverAssetRoutes(componentsRoot, "", (path) => path.endsWith(".wasm")),
      discoverAssetRoutes(elementsRoot, "/elements", (path) => path.endsWith(".js")),
      discoverRecipeSpecs(recipesRoot),
      loadWasmChecks(wasmChecksRoot, wasmCheckCache),
      options.includeMultipartSource ? loadSourceMultiparts(componentsRoot, recipesRoot) : new Map(),
    ]);
    // Check every module before any recipe is instantiated, and compile
    // recipes from the bytes that were checked.
    let checkedComponents = null;
    if (wasmChecks.active) {
      const modules = [];
      for (const chain of recipeSpecs.values()) {
        for (const spec of chain) {
          spec.bytes = new Uint8Array(await readFile(spec.filePath));
          modules.push({ filePath: spec.filePath, bytes: spec.bytes, sha: sha256Hex(spec.bytes) });
        }
      }
      checkedComponents = new Map();
      for (const component of components.values()) {
        const bytes = new Uint8Array(await readFile(component.filePath));
        const sha = sha256Hex(bytes);
        checkedComponents.set(component.filePath, sha);
        modules.push({ filePath: component.filePath, bytes, sha });
      }
      wasmChecks.checkAll(modules);
    }
    const recipes = await createRecipeRuntime(recipeSpecs);
    // routes are the routes the content filter allows. contextRoutes are all
    // content routes: parent pages outside the filter still supply layouts.
    const routes = filterContentRoutes(contextRoutes, contentFilter);
    const current = { routes, contextRoutes, components, elements, sourceMultiparts, viewSource: new Map(), recipes, wasmChecks, checkedComponents, derived: null };
    if (options.viewSource) current.viewSource = await loadViewSource(recipesRoot, componentsRoot, archivePaths(current));
    current.partialBlocks = createPartialBlockHost(current);
    if (recipes.has("application/warc")) {
      const home = await baseResponseForGeneration("/", current, { parent: true });
      if (home) {
        const probe = buildWarcRecord("http://qip.local/", home);
        const rendered = await recipes.render("application/warc", probe);
        const basePaths = archivePaths(current);
        const known = new Set();
        for (const record of parseWarcResponses(rendered.bytes)) {
          const url = new URL(record.targetURI);
          if (url.host === "qip.local" && !url.search && !url.hash && !basePaths.includes(url.pathname)) {
            known.add(url.pathname);
          }
        }
        if (known.size) current.derived = { known, responses: new Map(), buildPromise: null, archive: null };
      }
    }
    return current;
  }

  generation = await loadGeneration();

  async function baseResponseForGeneration(pathname, current, { parent = false } = {}) {
    const component = current.components.get(pathname);
    if (component) {
      const body = await readFile(component.filePath);
      // A component edited since load is checked again before it is served.
      if (current.checkedComponents && current.checkedComponents.get(component.filePath) !== sha256Hex(body)) {
        current.wasmChecks.checkAll([{ filePath: component.filePath, bytes: new Uint8Array(body), sha: sha256Hex(body) }]);
      }
      return makeResponse(200, "application/wasm", body, {}, false);
    }

    // --include-multipart-source bodies are stored bytes, like components.
    const sourceMultipart = current.sourceMultiparts.get(pathname);
    if (sourceMultipart) return makeResponse(200, sourceMultipart.contentType, sourceMultipart.body, {}, false);

    // --view-source pages are stored bytes too, and no recipe renders them.
    const viewSource = current.viewSource.get(pathname);
    if (viewSource) return makeResponse(200, viewSource.contentType, viewSource.body, {}, false);

    const element = current.elements.get(pathname);
    if (element) {
      let body = new Uint8Array(await readFile(element.filePath));
      let type = "text/javascript";
      let renderedElement = false;
      if (current.recipes.has(type)) {
        const rendered = await current.recipes.render(type, body);
        body = rendered.bytes;
        type = rendered.contentType || type;
        renderedElement = true;
      }
      return makeResponse(200, type, body, {}, renderedElement);
    }

    const route = (parent ? current.contextRoutes : current.routes).get(pathname);
    if (!route) return null;
    const source = new Uint8Array(await readFile(route.filePath));
    let body = source;
    let type = route.sourceType;
    if (!rawMarkdownRequest(pathname, route) && current.recipes.has(type)) {
      const rendered = await current.recipes.render(type, body);
      body = rendered.bytes;
      type = rendered.contentType || (route.sourceType === "text/markdown" ? "text/html" : type);
    }
    const response = makeResponse(200, type, body);
    if (type.startsWith("text/html")) {
      const rendered = await renderPartialBlocks(body, pathname, current.partialBlocks, { bytes: source, filePath: route.filePath });
      if (rendered !== body) {
        response.body = rendered;
        // Kindred Routes come from the page as authored: links a component
        // writes into its output are not dependencies of the page.
        response.authoredBody = body;
      }
    }
    return response;
  }

  async function baseResponse(pathname, current = generation, resolveOptions) {
    return baseResponseForGeneration(pathname, current, resolveOptions);
  }

  // Lists the parent pages of paths that exist but that the content filter
  // leaves out. A whole-site WARC includes them while the WARC recipes run,
  // so their layouts apply as they do in dev. Keep in sync with
  // filteredParentPaths in router_kindred.go.
  function filteredParentPaths(current, paths) {
    if (current.routes === current.contextRoutes) return [];
    const out = new Set();
    for (const pathname of paths) {
      for (const parent of parentPaths(pathname)) {
        if (parent !== pathname && !current.routes.has(parent) && current.contextRoutes.has(parent)) out.add(parent);
      }
    }
    return [...out].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
  }

  async function wholeSiteRecords(current, resolveBase, origin = defaultWarcOrigin) {
    const paths = archivePaths(current);
    const contextPaths = new Set(filteredParentPaths(current, paths));
    const records = [];
    const inputPaths = new Set();
    const contextURIs = new Set();
    let missing;
    for (const pathname of [...paths, ...contextPaths].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))) {
      const isContext = contextPaths.has(pathname);
      const response = await resolveBase(pathname, isContext ? { parent: true } : undefined);
      if (!response) {
        if (!isContext) missing ??= pathname;
        continue;
      }
      if (isContext) {
        if (!isKindredParentResponse(response)) continue;
        contextURIs.add(`${origin}${pathname}`);
      }
      inputPaths.add(pathname);
      records.push(buildWarcRecord(`${origin}${pathname}`, response));
    }
    // Like Go, --view-source records follow the sorted site records, so the
    // WARC recipes see them but do not render them as content.
    for (const [pathname, { body, contentType }] of current.viewSource) {
      inputPaths.add(pathname);
      records.push(buildWarcRecord(`${origin}${pathname}`, makeResponse(200, contentType, body, {}, false)));
    }
    return { archive: concat(records), inputPaths, contextURIs, missing };
  }

  function archivePaths(current) {
    const paths = new Set();
    for (const [pathname] of current.routes) paths.add(canonicalPath(pathname));
    for (const [pathname] of current.components) paths.add(pathname);
    for (const [pathname] of current.sourceMultiparts) paths.add(pathname);
    for (const [pathname] of current.elements) paths.add(pathname);
    return [...paths].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
  }

  function startDerivedBuild(current, resolveBase = (pathname, resolveOptions) => baseResponseForGeneration(pathname, current, resolveOptions)) {
    if (!current.derived || current.derived.buildPromise) return current.derived?.buildPromise;
    const startedAt = performance.now();
    current.derived.buildPromise = (async () => {
      const { archive, inputPaths, contextURIs, missing } = await wholeSiteRecords(current, resolveBase);
      if (missing) throw new Error(`full-site route ${missing} disappeared during build`);
      const rendered = await current.recipes.render("application/warc", archive);
      current.derived.archive = rendered.bytes;
      current.derived.contextURIs = contextURIs;
      for (const record of parseWarcResponses(rendered.bytes)) {
        const url = new URL(record.targetURI);
        if (url.host !== "qip.local" || url.search || url.hash || inputPaths.has(url.pathname)) continue;
        current.derived.responses.set(url.pathname, record.response);
      }
      return current.derived.responses;
    })();
    // Requests that do not wait for the build still start it, so record the
    // result here rather than leave a failure unhandled.
    current.derived.buildPromise.then(
      () => { current.derived.durationMs = performance.now() - startedAt; },
      (error) => {
        current.derived.durationMs = performance.now() - startedAt;
        current.derived.error = error;
      },
    );
    return current.derived.buildPromise;
  }

  // Handles a request that matched no other route. If the path is in a
  // directory that the full-site WARC writes to, such as /_og/, it waits for
  // the build and serves the result, so routes that home-page discovery did not
  // see still load. Otherwise it returns null and the caller sends its usual
  // 404. Keep in sync with resolveMissing in router_derived.go.
  async function resolveMissing(current, pathname) {
    if (!current.derived || !derivedCoversDirectory(current.derived, pathname)) return null;
    await startDerivedBuild(current).catch(() => {});
    const derived = current.derived;
    const response = derived.responses.get(pathname);
    if (response) return response;
    const ms = Math.round(derived.durationMs);
    const status = derived.error
      ? `full-site WARC build failed after ${ms}ms: ${derived.error.message}`
      : `full-site WARC build finished in ${ms}ms without producing ${pathname} (${derived.responses.size} derived routes)`;
    return makeResponse(404, "text/plain", `404 page not found\n\n${status}\n`);
  }

  function derivedCoversDirectory(derived, pathname) {
    const dir = posix.dirname(pathname);
    if (dir === "/") return false;
    for (const known of derived.known) {
      const knownDir = posix.dirname(known);
      if (knownDir === "/") continue;
      if (dir === knownDir || dir.startsWith(`${knownDir}/`)) return true;
    }
    return false;
  }

  async function kindredArchive(pathname, target, current, resolveBase = (path, resolveOptions) => baseResponse(path, current, resolveOptions), origin = defaultWarcOrigin) {
    const records = [];
    const seen = new Set([pathname]);
    for (const parent of parentPaths(pathname)) {
      if (seen.has(parent)) continue;
      seen.add(parent);
      const response = await resolveBase(parent, { parent: true });
      if (response?.status === 200 && response.headers.get("content-type")?.startsWith("text/html")) {
        records.push(buildWarcRecord(`${origin}${parent}`, response));
      }
    }
    if (target.status === 200 && target.headers.get("content-type")?.startsWith("text/html")) {
      for (const sourcePath of htmlDependencyPaths(target.authoredBody ?? target.body, pathname)) {
        if (seen.has(sourcePath)) continue;
        seen.add(sourcePath);
        const response = await resolveBase(sourcePath);
        if (response?.status === 200 && !response.headers.get("content-type")?.startsWith("text/html")) {
          records.push(buildWarcRecord(`${origin}${sourcePath}`, response));
        }
      }
    }
    for (const [elementPath] of current.elements) {
      const filename = elementPath.split("/").at(-1);
      const name = filename.endsWith(".js") ? filename.slice(0, -3) : "";
      if (!isCustomElementName(name) || elementPath.slice("/elements/".length).includes("/")) continue;
      if (seen.has(elementPath)) continue;
      const response = await resolveBase(elementPath);
      if (response) records.push(buildWarcRecord(`${origin}${elementPath}`, response));
    }
    records.push(buildWarcRecord(`${origin}${pathname}`, target));
    return concat(records);
  }

  // HEAD is GET without the body. Every response, including redirects and
  // errors, goes through headResponse so it keeps the GET body's
  // Content-Length and returns no body.
  async function resolveRequest(method, requestTarget) {
    if (method !== "GET" && method !== "HEAD") return makeResponse(405, "text/plain", "Method Not Allowed\n");
    const response = await resolveGet(requestTarget);
    return method === "HEAD" ? headResponse(response) : response;
  }

  async function resolveGet(requestTarget) {
    const current = generation;
    const url = new URL(requestTarget, "http://qip.local");
    const canonical = canonicalPath(url.pathname);
    if (canonical === null) return makeResponse(400, "text/plain", "Bad Request\n");
    if (canonical !== url.pathname) {
      const location = canonical + (url.search || "");
      return makeResponse(308, "text/plain", "", { location });
    }
    if (current.derived) {
      const build = startDerivedBuild(current);
      if (current.derived.known.has(canonical)) {
        await build;
        const derived = current.derived.responses.get(canonical);
        if (!derived) throw new Error(`full-site WARC did not produce discovered route ${canonical}`);
        return derived;
      }
    }
    let response = await baseResponse(canonical, current);
    if (!response) {
      const missing = await resolveMissing(current, canonical);
      if (missing) return missing;
      return makeResponse(404, "text/plain", "404 page not found\n");
    }
    if (current.recipes.has("application/warc") && !current.components.has(canonical) && !current.sourceMultiparts.has(canonical) && !current.viewSource.has(canonical) && !current.elements.has(canonical)) {
      const archive = await kindredArchive(canonical, response, current);
      const rendered = await current.recipes.render("application/warc", archive);
      const targetURI = `http://qip.local${canonical}`;
      const transformed = parseWarcResponses(rendered.bytes).find((item) => item.targetURI === targetURI);
      if (!transformed) throw new Error(`application/warc recipe removed ${targetURI}`);
      response = transformed.response;
    }
    return response;
  }

  // Reruns the application/warc recipes for each page with only that page's
  // Kindred Routes, as dev does, and throws if any page differs from its record
  // in the whole-site archive. A difference means a recipe read a record that
  // dev would not have given it. Keep in sync with checkKindredWARC in
  // router_check_kindred.go.
  async function checkKindredWarc(current, fullArchive, resolveBase, pageTimeoutMs, origin) {
    const fullByURI = new Map();
    for (const record of parseWarcResponses(fullArchive)) {
      if (!fullByURI.has(record.targetURI)) fullByURI.set(record.targetURI, record.response);
    }
    const pagePaths = [...new Set([...current.routes.keys()].map(canonicalPath))]
      .filter((pathname) => !current.components.has(pathname) && !current.elements.has(pathname))
      .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
    const details = new Array(pagePaths.length).fill("");
    const pool = createKindredPool(
      current.recipes.stageSpecs("application/warc"),
      Math.min(availableParallelism(), pagePaths.length),
      pageTimeoutMs,
    );
    try {
      // Build archives on this thread a few pages ahead of the workers, so
      // they stay busy without every page's archive being held at once.
      let next = 0;
      const feed = async () => {
        while (next < pagePaths.length) {
          const index = next++;
          const pathname = pagePaths[index];
          const response = await resolveBase(pathname);
          if (!response) continue;
          const archive = await kindredArchive(pathname, response, current, resolveBase, origin);
          const targetURI = `${origin}${pathname}`;
          const result = await pool.run(pathname, targetURI, archive);
          const want = fullByURI.get(targetURI);
          if (result.error !== undefined) details[index] = `WARC recipes failed with only Kindred Routes: ${result.error}`;
          else if (result.missing) details[index] = "WARC recipes with only Kindred Routes returned no record";
          else if (!want) details[index] = "whole-site WARC has no record for this page";
          else details[index] = describeResponseDifference(want, result.response);
        }
      };
      await Promise.all(Array.from({ length: pool.size * 2 }, feed));
    } finally {
      await pool.close();
    }
    const mismatches = details.flatMap((detail, index) => (detail ? [`${pagePaths[index]}: ${detail}`] : []));
    if (mismatches.length === 0) return;
    let message = `${mismatches.length} of ${pagePaths.length} pages differ when WARC recipes see only their Kindred Routes:`;
    for (const [index, mismatch] of mismatches.entries()) {
      if (index === maxReportedKindredMismatches) {
        message += `\n  … and ${mismatches.length - index} more`;
        break;
      }
      message += `\n  ${mismatch}`;
    }
    throw new Error(message);
  }

  const api = {
    contentRoot,
    recipesRoot,
    wasmChecksRoot,
    async reload() {
      const next = await loadGeneration();
      generation = next;
      return api;
    },
    async resolve(method, requestTarget) {
      return resolveRequest(method.toUpperCase(), requestTarget);
    },
    async get(requestTarget) {
      return resolveRequest("GET", requestTarget);
    },
    async head(requestTarget) {
      return resolveRequest("HEAD", requestTarget);
    },
    async kindred(requestTarget) {
      const current = generation;
      const url = new URL(requestTarget, "http://qip.local");
      const canonical = canonicalPath(url.pathname);
      if (canonical === null) throw new Error(`invalid request path ${requestTarget}`);
      const target = await baseResponseForGeneration(canonical, current);
      if (!target) throw new Error(`route not found: ${canonical}`);
      const entries = [];
      const seen = new Set([canonical]);
      for (const parent of parentPaths(canonical)) {
        if (seen.has(parent)) continue;
        seen.add(parent);
        const response = await baseResponseForGeneration(parent, current, { parent: true });
        if (response?.status === 200 && response.headers.get("content-type")?.startsWith("text/html")) {
          entries.push({ method: "GET", path: parent });
        }
      }
      if (target.status === 200 && target.headers.get("content-type")?.startsWith("text/html")) {
        for (const sourcePath of htmlDependencyPaths(target.authoredBody ?? target.body, canonical)) {
          if (seen.has(sourcePath)) continue;
          seen.add(sourcePath);
          const response = await baseResponseForGeneration(sourcePath, current);
          if (response?.status === 200 && !response.headers.get("content-type")?.startsWith("text/html")) {
            entries.push({ method: "GET", path: sourcePath });
          }
        }
      }
      return entries;
    },
    list() {
      const current = generation;
      const entries = new Map();
      for (const [pathname, route] of current.routes) {
        if (pathname.endsWith("/") && pathname !== "/") continue;
        const rendered = !rawMarkdownRequest(pathname, route) && current.recipes.has(route.sourceType);
        const type = rendered ? current.recipes.outputType(route.sourceType) || "text/html" : route.sourceType;
        entries.set(pathname, type);
      }
      for (const [pathname] of current.components) entries.set(pathname, "application/wasm");
      // Media type only, as Go's list does, without the boundary.
      for (const [pathname, { contentType }] of current.sourceMultiparts) entries.set(pathname, contentType.split(";")[0]);
      for (const [pathname] of current.elements) entries.set(pathname, current.recipes.outputType("text/javascript") || "text/javascript");
      return [...entries]
        .sort(([a], [b]) => a.localeCompare(b))
        .flatMap(([path, type]) => [
          { method: "GET", path, contentType: type },
          { method: "HEAD", path, contentType: type },
        ]);
    },
    async warc({ host, checkKindred = false, kindredPageTimeoutMs = defaultKindredPageTimeoutMs } = {}) {
      const current = generation;
      const origin = host === undefined ? await cnameOrigin(contentRoot) ?? defaultWarcOrigin : warcOrigin(host);
      // The check reuses content recipe output from the export, so each route's
      // content recipes run once however many pages list it as a Kindred Route.
      // A filtered-out parent resolves from contextRoutes, so it caches under
      // its own key.
      const cached = new Map();
      const resolveBase = (pathname, resolveOptions) => {
        if (!checkKindred) return baseResponseForGeneration(pathname, current, resolveOptions);
        const key = `${resolveOptions?.parent ? "parent" : "route"} ${pathname}`;
        if (!cached.has(key)) cached.set(key, baseResponseForGeneration(pathname, current, resolveOptions));
        return cached.get(key);
      };
      let archive;
      let contextURIs;
      // The derived build that dev shares is archived under the default
      // origin, so another host builds the archive afresh.
      if (current.derived && origin === defaultWarcOrigin) {
        await startDerivedBuild(current, resolveBase);
        archive = current.derived.archive.slice();
        contextURIs = current.derived.contextURIs;
      } else {
        const records = await wholeSiteRecords(current, resolveBase, origin);
        archive = records.archive;
        contextURIs = records.contextURIs;
        if (current.recipes.has("application/warc")) {
          archive = (await current.recipes.render("application/warc", archive)).bytes;
        }
      }
      if (checkKindred && current.recipes.has("application/warc")) {
        await checkKindredWarc(current, archive, resolveBase, kindredPageTimeoutMs, origin);
      }
      return removeWarcResponses(archive, contextURIs);
    },
    async fetch(request) {
      const cacheControl = request.headers.get("cache-control")?.toLowerCase() ?? "";
      const pragma = request.headers.get("pragma")?.toLowerCase() ?? "";
      const accept = request.headers.get("accept")?.toLowerCase() ?? "";
      const hardReload = (cacheControl.includes("no-cache") || cacheControl.includes("max-age=0") || pragma.includes("no-cache")) &&
        accept.includes("text/html");
      if (hardReload) await api.reload();
      const url = new URL(request.url);
      const result = await resolveRequest(request.method, `${url.pathname}${url.search}`);
      return new Response(request.method === "HEAD" ? null : result.body, {
        status: result.status,
        headers: result.headers,
      });
    },
    async handler(request, response) {
      try {
        const cacheControl = String(request.headers?.["cache-control"] ?? "").toLowerCase();
        const pragma = String(request.headers?.pragma ?? "").toLowerCase();
        const accept = String(request.headers?.accept ?? "").toLowerCase();
        const hardReload = (cacheControl.includes("no-cache") || cacheControl.includes("max-age=0") || pragma.includes("no-cache")) &&
          accept.includes("text/html");
        if (hardReload) await api.reload();
        const result = await resolveRequest(request.method ?? "GET", request.url ?? "/");
        for (const [name, value] of result.headers) response.setHeader(name, value);
        if (!result.headers.has("content-length")) response.setHeader("content-length", result.body.byteLength);
        response.statusCode = result.status;
        response.end(request.method === "HEAD" ? undefined : result.body);
      } catch (error) {
        const body = encoder.encode(`${error.stack ?? error}\n`);
        response.statusCode = 500;
        response.setHeader("content-type", "text/plain; charset=utf-8");
        response.setHeader("content-length", body.byteLength);
        response.end(body);
      }
    },
    listen({ hostname = "127.0.0.1", port = 4000 } = {}) {
      const server = createServer((request, response) => api.handler(request, response));
      return new Promise((resolveListen, reject) => {
        server.once("error", reject);
        server.listen(port, hostname, () => {
          server.off("error", reject);
          resolveListen(server);
        });
      });
    },
  };
  return Object.freeze(api);
}

const maxReportedKindredMismatches = 20;
const defaultWarcOrigin = "http://qip.local";

// Returns the scheme and host that prefix every WARC-Target-URI. A bare host
// such as qip.local gets http://. Keep in sync with parseRouteWARCHost in
// cmd/router.go.
function warcOrigin(raw) {
  const host = String(raw).trim();
  if (host === "") throw new Error("host must not be empty");
  if (!host.includes("://")) {
    if (/[/?#]/.test(host)) throw new Error(`invalid host "${raw}"`);
    return `http://${host}`;
  }
  let url;
  try {
    url = new URL(host);
  } catch {
    throw new Error(`invalid host "${raw}"`);
  }
  if ((url.protocol !== "http:" && url.protocol !== "https:") || !url.host || url.username || url.password ||
    url.pathname !== "/" || url.search || url.hash || /[?#]$/.test(host)) {
    throw new Error(`invalid host "${raw}"`);
  }
  return `${url.protocol}//${url.host}`;
}
// Reads the bare domain in contentRoot's CNAME file as an https:// origin, or
// returns undefined without one. Keep in sync with ReadRouterHostFile in
// internal/router.go.
async function cnameOrigin(contentRoot) {
  const filePath = join(contentRoot, hostFile);
  let text;
  try {
    text = await readFile(filePath, "utf8");
  } catch (error) {
    if (error?.code === "ENOENT") return undefined;
    throw error;
  }
  const domain = text.trim();
  if (domain === "" || /[\s/?#@:]/.test(domain)) {
    throw new Error(`${filePath} must hold a single bare domain such as example.com, got ${JSON.stringify(domain)}`);
  }
  return `https://${domain}`;
}
// Matches defaultRouteWARCTransformTimeout in the Go router.
const defaultKindredPageTimeoutMs = 5000;

// Returns "" when both responses are the same, otherwise a one-line
// description of the first difference.
function describeResponseDifference(want, got) {
  if (want.status !== got.status) {
    return `status ${want.status} in whole-site WARC, ${got.status} with only Kindred Routes`;
  }
  if (Buffer.compare(want.body, got.body) !== 0) {
    let offset = 0;
    while (offset < want.body.byteLength && offset < got.body.byteLength && want.body[offset] === got.body[offset]) offset += 1;
    return `body differs from byte ${offset}: whole-site WARC has ${bodySnippet(want.body, offset)}, ` +
      `only Kindred Routes has ${bodySnippet(got.body, offset)} (${want.body.byteLength} vs ${got.body.byteLength} bytes)`;
  }
  const names = [...new Set([...want.headers.keys(), ...got.headers.keys()])].sort();
  for (const name of names) {
    // Content-Length follows the body, which has already been compared.
    if (name === "content-length") continue;
    if (want.headers.get(name) !== got.headers.get(name)) {
      return `header ${name} is ${JSON.stringify(want.headers.get(name))} in whole-site WARC, ` +
        `${JSON.stringify(got.headers.get(name))} with only Kindred Routes`;
    }
  }
  return "";
}

function bodySnippet(body, offset) {
  if (offset >= body.byteLength) return "end of body";
  return JSON.stringify(decoder.decode(body.subarray(offset, offset + 48)));
}

function usage() {
  return `Usage: qip-router <command> [-C|--cwd <content-directory>] [options]\n\n` +
    `Commands:\n` +
    `  dev      Serve the content directory\n` +
    `  get      Render one request path: get <path>\n` +
    `  head     Print headers for one request path: head <path>\n` +
    `  kindred  List Kindred Route context for one path: kindred <path>\n` +
    `  list     List routed paths\n` +
    `  warc     Write the transformed site WARC\n\n` +
    `Options:\n` +
    `  -C, --cwd <dir>   The content directory. Defaults to the current directory\n` +
    `  --include <path>  Route only content under this path. Repeatable\n` +
    `  --exclude <path>  Do not route content under this path. Repeatable.\n` +
    `                    Routed content is the include paths, or everything,\n` +
    `                    minus the exclude paths. Either flag skips dot paths\n` +
    `                    unless an include path names them\n` +
    `  --host <host>    With dev, the address to listen on. With warc, the\n` +
    `                   origin of every WARC-Target-URI, such as\n` +
    `                   https://example.com. Defaults to https:// plus the\n` +
    `                   domain in the site's CNAME file, or else qip.local\n` +
    `  --wasm-checks <dir>  Check every recipe and component module with the\n` +
    `                   pass-through checkers in this flat directory.\n` +
    `                   Defaults to <content-directory>/_wasm_checks\n` +
    `  --include-multipart-source  Add /_components.multipart and\n` +
    `                   /_recipes.multipart holding the source files of the\n` +
    `                   components and recipes directories\n` +
    `  --view-source    Add /view-source, an index of the site's Markdown,\n` +
    `                   recipes and components, plus the recipe and component\n` +
    `                   source files under /view-source/recipes/ and\n` +
    `                   /view-source/components/\n` +
    `  --check-kindred  With warc, rerun each page's WARC recipes with only its\n` +
    `                   Kindred Routes and fail if any output differs. A page\n` +
    `                   that takes over 5s stops the check and fails it\n\n` +
    `Documentation: https://qip.dev/docs/router\n`;
}

const requestPathCounts = { dev: 0, get: 1, head: 1, kindred: 1, list: 0, warc: 0 };

function parseCLI(argv) {
  const [command, ...rest] = argv;
  if (!command) throw new Error(usage());
  const options = { contentRoot: ".", include: [], exclude: [] };
  const positional = [];
  for (let index = 0; index < rest.length; index += 1) {
    const arg = rest[index];
    if (arg === "-C" || arg === "--cwd") {
      const value = rest[++index];
      if (value === undefined) throw new Error(`${arg} requires a directory`);
      options.contentRoot = value;
    }
    else if (arg.startsWith("--cwd=")) options.contentRoot = arg.slice("--cwd=".length);
    else if (arg === "--recipes") options.recipesRoot = rest[++index];
    else if (arg === "--components") options.componentsRoot = rest[++index];
    else if (arg === "--elements") options.elementsRoot = rest[++index];
    else if (arg === "--wasm-checks") {
      const value = rest[++index];
      if (value === undefined) throw new Error(`${arg} requires a directory`);
      options.wasmChecksRoot = value;
    }
    else if (arg === "--host") options.hostname = rest[++index];
    else if (arg === "--port") options.port = Number(rest[++index]);
    else if (arg === "-o" || arg === "--output") options.output = rest[++index];
    else if (arg === "--check-kindred") options.checkKindred = true;
    else if (arg === "--include-multipart-source") options.includeMultipartSource = true;
    else if (arg === "--view-source") options.viewSource = true;
    else if (arg === "--include" || arg === "--exclude") {
      const value = rest[++index];
      if (value === undefined) throw new Error(`${arg} requires a path`);
      options[arg.slice(2)].push(value);
    }
    else if (arg.startsWith("-")) throw new Error(`unknown option ${arg}`);
    else positional.push(arg);
  }
  checkPositionalContentRoot(command, positional);
  return { command, options, positional };
}

// Rejects the content directory argument that commands took before -C/--cwd.
function checkPositionalContentRoot(command, positional) {
  const requestPaths = requestPathCounts[command];
  if (requestPaths === undefined) return;
  let suggestion;
  if (positional.length > requestPaths) suggestion = positional;
  else {
    const relative = positional.find((arg) => !arg.startsWith("/"));
    if (relative === undefined) return;
    if (!isDirectory(relative)) throw new Error(`qip-router ${command} request path must start with "/": ${JSON.stringify(relative)}`);
    suggestion = [relative, "/"];
  }
  const [contentRoot, ...requestPath] = suggestion;
  throw new Error(
    `qip-router ${command} no longer takes the content directory as an argument; ` +
    `pass it with -C or --cwd (default: current directory):\n` +
    `  ${["qip-router", command, "-C", contentRoot, ...requestPath].join(" ")}`,
  );
}

function isDirectory(arg) {
  try {
    return statSync(arg).isDirectory();
  } catch {
    return false;
  }
}

// Returns a SIGHUP listener that reloads the router like the Go dev server
// does. Signals that arrive during a reload run one more reload afterwards,
// so the last change is always picked up. A failed reload keeps the previous
// generation, so the server keeps serving.
function reloadOnSignal(router) {
  let running = false;
  let pending = false;
  return async () => {
    pending = true;
    if (running) return;
    running = true;
    while (pending) {
      pending = false;
      try {
        await router.reload();
        console.log("qip-router: reloaded after SIGHUP");
      } catch (error) {
        console.error(`qip-router: reload after SIGHUP failed, still serving the previous routes: ${error.message ?? error}`);
      }
    }
    running = false;
  };
}

export async function main(argv = process.argv.slice(2)) {
  if (argv.length === 0 || argv[0] === "--help" || argv[0] === "-h" || argv[0] === "help") {
    console.log(usage());
    return;
  }
  const { command, options, positional } = parseCLI(argv);
  const router = await createQIPRouter(options);
  if (command === "dev") {
    const server = await router.listen({ hostname: options.hostname, port: options.port });
    const address = server.address();
    console.log(`qip-router: serving ${router.contentRoot} at http://${address.address}:${address.port}`);
    if (process.platform !== "win32") {
      process.on("SIGHUP", reloadOnSignal(router));
      console.log(`qip-router: send SIGHUP to reload routes, recipes, components, and elements: kill -HUP ${process.pid}`);
    }
    return;
  }
  if (command === "warc") {
    const archive = await router.warc({ host: options.hostname, checkKindred: options.checkKindred });
    if (!options.output || options.output === "-") process.stdout.write(archive);
    else await writeFile(options.output, archive);
    return;
  }
  if (command === "kindred") {
    const requestPath = positional[0];
    if (!requestPath) throw new Error("kindred requires a request path");
    for (const entry of await router.kindred(requestPath)) console.log(`${entry.method} ${entry.path}`);
    return;
  }
  if (command === "list") {
    for (const entry of router.list()) console.log(`${entry.method}\t${entry.path}\t${entry.contentType}`);
    return;
  }
  if (command === "get" || command === "head") {
    const requestPath = positional[0];
    if (!requestPath) throw new Error(`${command} requires a request path`);
    const response = await router.resolve(command.toUpperCase(), requestPath);
    if (command === "head") {
      console.log(`HTTP/1.1 ${response.status} ${STATUS_CODES[response.status] ?? "Status"}`);
      for (const [name, value] of response.headers) console.log(`${name}: ${value}`);
    } else {
      process.stdout.write(response.body);
    }
    if (response.status >= 400) process.exitCode = 1;
    return;
  }
  throw new Error(`unknown command ${command}\n\n${usage()}`);
}

const invokedPath = process.argv[1] ? realpathSync(resolve(process.argv[1])) : "";
const modulePath = realpathSync(fileURLToPath(import.meta.url));
if (!isMainThread && workerData?.qipRouterKindredWorker) {
  runKindredWorker(workerData);
} else if (isMainThread && invokedPath === modulePath) {
  main().catch((error) => {
    console.error(error.message ?? error);
    process.exitCode = 1;
  });
}

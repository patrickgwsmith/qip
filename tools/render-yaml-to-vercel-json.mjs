// Generates vercel.json from render.yaml so Vercel serves the same headers
// and redirects as Render. render.yaml is itself generated from the site WARC
// by `make render-yaml`, which also runs this script.
//
// usage: node tools/render-yaml-to-vercel-json.mjs render.yaml > vercel.json
//
// It only reads the shape that application/warc/warc-to-render-yaml.wasm
// writes: `headers` entries of path/name/value and `routes` entries of
// type/source/destination, as plain words or double-quoted strings. Anything else under
// those keys is an error rather than silently dropped.
import { readFile } from "node:fs/promises";

const [renderYamlPath] = process.argv.slice(2);
if (!renderYamlPath) {
  console.error("usage: node tools/render-yaml-to-vercel-json.mjs render.yaml");
  process.exit(2);
}

const lines = (await readFile(renderYamlPath, "utf8")).split("\n");

function scalar(text, lineNumber) {
  // Header names and route types are written as plain scalars.
  if (/^[A-Za-z][A-Za-z0-9-]*$/.test(text)) return text;
  if (!/^".*"$/.test(text)) {
    throw new Error(`${renderYamlPath}:${lineNumber}: expected a plain word or double-quoted string, got ${text}`);
  }
  // The YAML double-quoted escapes the generator emits are a subset of JSON's.
  return JSON.parse(text);
}

// Render matches header paths with `*` globs; Vercel uses path-to-regexp.
function vercelHeaderSource(path, lineNumber) {
  if (path === "/*") return "/(.*)";
  if (/[*:()?+{}]/.test(path)) {
    throw new Error(`${renderYamlPath}:${lineNumber}: unsupported header path ${path}`);
  }
  return path;
}

function vercelRedirectSource(source, lineNumber) {
  if (!source.startsWith("/") || /[*:()?+{}\\]/.test(source)) {
    throw new Error(`${renderYamlPath}:${lineNumber}: unsupported redirect source ${source}`);
  }
  return source;
}

const headers = [];
const redirects = [];
let section = null;
let entry = null;

function finishEntry() {
  if (!entry) return;
  const { fields, lineNumber } = entry;
  if (section === "headers") {
    if (!fields.path || !fields.name || fields.value === undefined) {
      throw new Error(`${renderYamlPath}:${lineNumber}: header needs path, name and value`);
    }
    const source = vercelHeaderSource(fields.path, lineNumber);
    let group = headers.find((header) => header.source === source);
    if (!group) {
      group = { source, headers: [] };
      headers.push(group);
    }
    group.headers.push({ key: fields.name, value: fields.value });
  } else {
    if (fields.type !== "redirect" || !fields.source || !fields.destination) {
      throw new Error(`${renderYamlPath}:${lineNumber}: route needs type redirect, source and destination`);
    }
    // Render always answers these with 301, so match it rather than Vercel's 308.
    redirects.push({
      source: vercelRedirectSource(fields.source, lineNumber),
      destination: fields.destination,
      statusCode: 301,
    });
  }
  entry = null;
}

lines.forEach((line, index) => {
  const lineNumber = index + 1;
  const sectionMatch = /^    (headers|routes):\s*$/.exec(line);
  if (sectionMatch) {
    finishEntry();
    section = sectionMatch[1];
    return;
  }
  if (!section) return;
  const field = /^      (- |  )(\w+): (.*)$/.exec(line);
  if (!field) {
    finishEntry();
    section = null;
    return;
  }
  const [, marker, key, rawValue] = field;
  if (marker === "- ") {
    finishEntry();
    entry = { fields: {}, lineNumber };
  }
  if (key in entry.fields) {
    throw new Error(`${renderYamlPath}:${lineNumber}: duplicate ${key}`);
  }
  entry.fields[key] = scalar(rawValue, lineNumber);
});
finishEntry();

if (headers.length === 0) {
  throw new Error(`${renderYamlPath}: no headers found`);
}

const config = {
  $schema: "https://openapi.vercel.sh/vercel.json",
  framework: null,
  installCommand: "",
  buildCommand: "make site-static-node",
  outputDirectory: "site-static",
  cleanUrls: true,
  trailingSlash: false,
  headers,
  redirects,
};

process.stdout.write(`${JSON.stringify(config, null, 2)}\n`);

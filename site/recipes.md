<title>Make a component recipe</title>
<link rel="modulepreload" href="/elements/lib/recipe-finder.js">

# Make a component recipe

Pick an input format and a target format to find compatible WebAssembly pipelines from QIP's component catalog, ranked by tradeoff with ready-to-run CLI, JavaScript, and Python code.

<style>
.recipe-finder {
  margin-block: 1.5rem 2rem;
  display: grid;
  gap: 1.25rem;
}

.recipe-workbench {
  border: 1px solid var(--line);
  border-radius: 10px;
  background: color-mix(in srgb, var(--bg) 92%, black);
  padding: 1.1rem 1.15rem;
  display: grid;
  gap: 1rem;
}

.pipeline-form {
  display: grid;
  gap: 0.75rem;
}

@media (min-width: 720px) {
  .pipeline-form {
    grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr);
    align-items: end;
  }
}

.pipeline-form label {
  display: grid;
  gap: 0.35rem;
  min-width: 0;
}

.pipeline-field-label {
  font-size: 0.78rem;
  text-transform: uppercase;
  letter-spacing: 0.06em;
  color: var(--muted);
}

.pipeline-form select {
  box-sizing: border-box;
  width: 100%;
  padding: 0.55rem 0.7rem;
  border: 1px solid var(--line);
  border-radius: 7px;
  background: var(--bg);
  color: var(--text);
  font: inherit;
  font-size: 0.92rem;
  cursor: pointer;
}

.pipeline-form select:hover,
.pipeline-form select:focus-visible {
  border-color: var(--link);
  outline: none;
}

.pipeline-swap {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 2.4rem;
  height: 2.4rem;
  border: 1px solid var(--line);
  border-radius: 7px;
  background: color-mix(in srgb, var(--bg) 88%, var(--text));
  color: var(--text);
  font: inherit;
  font-size: 1.1rem;
  cursor: pointer;
  justify-self: center;
  transition: border-color 120ms ease, color 120ms ease, background-color 120ms ease;
}

.pipeline-swap:hover:not(:disabled) {
  border-color: var(--link);
  color: var(--link);
}

.pipeline-swap:disabled {
  opacity: 0.35;
  cursor: not-allowed;
}

.recipe-subbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  padding-top: 0.85rem;
  border-top: 1px solid color-mix(in srgb, var(--line) 70%, transparent);
}

.recipe-pref-group {
  display: inline-flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.35rem;
}

.recipe-pref-pills {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.25rem;
  padding: 0.2rem;
  border: 1px solid var(--line);
  border-radius: 8px;
  background: var(--bg);
}

.recipe-pref-pills button {
  padding: 0.3rem 0.65rem;
  border: 1px solid transparent;
  border-radius: 6px;
  background: transparent;
  color: var(--muted);
  font: inherit;
  font-size: 0.82rem;
  cursor: pointer;
  transition: color 120ms ease, background-color 120ms ease, border-color 120ms ease;
}

.recipe-pref-pills button:hover {
  color: var(--text);
}

.recipe-pref-pills button[aria-pressed="true"] {
  border-color: color-mix(in srgb, var(--link) 65%, var(--line));
  background: color-mix(in srgb, var(--link) 18%, var(--bg));
  color: var(--link);
}

.recipe-reach {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.35rem;
}

.recipe-chip {
  padding: 0.22rem 0.55rem;
  border: 1px solid var(--line);
  border-radius: 999px;
  background: var(--bg);
  color: var(--muted);
  font: inherit;
  font-size: 0.78rem;
  cursor: pointer;
  transition: border-color 120ms ease, color 120ms ease, background-color 120ms ease;
}

.recipe-chip:hover {
  border-color: var(--link);
  color: var(--text);
}

.recipe-chip[aria-pressed="true"] {
  border-color: var(--link);
  background: color-mix(in srgb, var(--link) 16%, var(--bg));
  color: var(--link);
}

.recipe-presets {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.4rem;
}

.recipe-status-bar {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 0.5rem;
}

#pipeline-status {
  margin: 0;
  color: var(--muted);
  font-size: 0.9rem;
}

.pipeline-results {
  margin: 0;
  padding: 0;
  list-style: none;
  display: grid;
  gap: 1rem;
}

.pipeline-result {
  border: 1px solid var(--line);
  border-radius: 10px;
  background: color-mix(in srgb, var(--bg) 95%, black);
  padding: 1rem 1.1rem;
  display: grid;
  gap: 0.85rem;
}

.pipeline-result.is-recommended {
  border-color: color-mix(in srgb, var(--link) 55%, var(--line));
  box-shadow: inset 3px 0 0 var(--link);
}

.pipeline-card-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
}

.pipeline-card-title {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.5rem;
}

.pipeline-result h2 {
  margin: 0;
  font-size: 0.98rem;
  font-weight: 600;
}

.pipeline-badges {
  display: flex;
  flex-wrap: wrap;
  gap: 0.35rem;
}

.pipeline-badge {
  display: inline-flex;
  align-items: center;
  padding: 0.14rem 0.48rem;
  border: 1px solid var(--line);
  border-radius: 999px;
  font-size: 0.74rem;
  line-height: 1.3;
  color: var(--muted);
  background: var(--bg);
}

.pipeline-badge.is-accent {
  border-color: color-mix(in srgb, var(--link) 60%, var(--line));
  background: color-mix(in srgb, var(--link) 16%, var(--bg));
  color: var(--link);
}

.pipeline-badge.is-good {
  border-color: color-mix(in oklch, oklch(76% 0.14 145) 50%, var(--line));
  color: oklch(80% 0.12 145);
}

.pipeline-badge.is-warn {
  border-color: color-mix(in oklch, oklch(78% 0.15 75) 55%, var(--line));
  color: oklch(82% 0.13 75);
}

.pipeline-flow {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.4rem;
  padding: 0.65rem 0.75rem;
  border: 1px solid color-mix(in srgb, var(--line) 65%, transparent);
  border-radius: 8px;
  background: var(--bg);
  font-size: 0.84rem;
}

.flow-mime {
  display: inline-flex;
  align-items: center;
  gap: 0.3rem;
  padding: 0.18rem 0.5rem;
  border-radius: 5px;
  background: color-mix(in srgb, var(--text) 8%, var(--bg));
  color: var(--text);
  font-weight: 600;
}

.flow-mime-profile {
  font-weight: 400;
  font-size: 0.72rem;
  color: var(--muted);
}

.flow-arrow {
  color: var(--muted);
  user-select: none;
}

.flow-step {
  display: inline-flex;
  align-items: center;
  gap: 0.35rem;
  padding: 0.18rem 0.55rem;
  border: 1px dashed color-mix(in srgb, var(--line) 85%, transparent);
  border-radius: 6px;
  background: color-mix(in srgb, var(--bg) 92%, var(--link));
}

.flow-step a {
  overflow-wrap: anywhere;
  text-decoration: none;
}

.flow-step a:hover {
  text-decoration: underline;
}

.flow-step-meta {
  font-size: 0.72rem;
  color: var(--muted);
}

.flow-step.is-added {
  border-style: solid;
  border-color: color-mix(in srgb, var(--link) 55%, var(--line));
}

.flow-step-remove {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 1.15rem;
  height: 1.15rem;
  padding: 0;
  border: none;
  border-radius: 4px;
  background: transparent;
  color: var(--muted);
  font: inherit;
  font-size: 0.9rem;
  line-height: 1;
  cursor: pointer;
}

.flow-step-remove:hover {
  background: color-mix(in srgb, var(--text) 14%, transparent);
  color: var(--text);
}

.flow-add-select {
  padding: 0.18rem 0.5rem;
  border: 1px dashed var(--line);
  border-radius: 6px;
  background: transparent;
  color: var(--muted);
  font: inherit;
  font-size: 0.78rem;
  max-width: 16rem;
  cursor: pointer;
  transition: border-color 120ms ease, color 120ms ease;
}

.flow-add-select:hover,
.flow-add-select:focus-visible {
  border-color: var(--link);
  color: var(--link);
  outline: none;
}

.pipeline-codebar-actions {
  display: inline-flex;
  align-items: center;
  gap: 0.35rem;
}

.pipeline-try-btn {
  padding: 0.24rem 0.65rem;
  border: 1px solid color-mix(in srgb, var(--link) 60%, var(--line));
  border-radius: 5px;
  background: color-mix(in srgb, var(--link) 16%, var(--bg));
  color: var(--link);
  font: inherit;
  font-size: 0.78rem;
  cursor: pointer;
  transition: background-color 120ms ease, color 120ms ease;
}

.pipeline-try-btn:hover {
  background: color-mix(in srgb, var(--link) 26%, var(--bg));
  color: var(--link-hover);
}

.pipeline-try-btn[aria-expanded="true"] {
  background: var(--link);
  color: var(--bg);
}

.pipeline-playground {
  border: 1px solid color-mix(in srgb, var(--link) 45%, var(--line));
  border-radius: 8px;
  background: color-mix(in srgb, var(--bg) 94%, black);
  padding: 0.85rem;
  display: grid;
  gap: 0.75rem;
}

@media (min-width: 760px) {
  .pipeline-playground-grid {
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  }
}

.pipeline-playground-grid {
  display: grid;
  gap: 0.75rem;
}

.playground-pane {
  display: grid;
  grid-template-rows: auto 1fr;
  gap: 0.4rem;
  min-width: 0;
}

.playground-pane-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.4rem;
  font-size: 0.78rem;
  color: var(--muted);
}

.playground-pane-actions {
  display: inline-flex;
  align-items: center;
  gap: 0.35rem;
}

.playground-mini-btn,
.playground-download {
  padding: 0.14rem 0.45rem;
  border: 1px solid var(--line);
  border-radius: 5px;
  background: var(--bg);
  color: var(--text);
  font: inherit;
  font-size: 0.74rem;
  text-decoration: none;
  cursor: pointer;
}

.playground-mini-btn:hover,
.playground-download:hover {
  border-color: var(--link);
  color: var(--link);
  text-decoration: none;
}

.playground-input {
  width: 100%;
  min-height: 11rem;
  padding: 0.65rem 0.75rem;
  border: 1px solid var(--line);
  border-radius: 7px;
  background: var(--bg);
  color: var(--text);
  font: inherit;
  font-size: 0.8rem;
  line-height: 1.45;
  resize: vertical;
}

.playground-input:focus-visible {
  border-color: var(--link);
  outline: none;
}

.playground-output {
  min-height: 11rem;
  max-height: 22rem;
  border: 1px solid var(--line);
  border-radius: 7px;
  background: var(--bg);
  overflow: auto;
  display: grid;
  place-items: stretch;
}

.playground-output pre {
  margin: 0;
  padding: 0.65rem 0.75rem;
  font-size: 0.8rem;
  line-height: 1.45;
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  border: none;
  background: transparent;
}

.playground-image-wrap {
  display: grid;
  place-items: center;
  padding: 0.75rem;
  gap: 0.45rem;
  background:
    repeating-conic-gradient(
      color-mix(in srgb, var(--line) 35%, var(--bg)) 0% 25%,
      var(--bg) 0% 50%
    ) 50% / 16px 16px;
}

.playground-image-wrap img {
  max-width: 100%;
  max-height: 17rem;
  height: auto;
  display: block;
  border-radius: 4px;
}

.playground-image-meta {
  font-size: 0.74rem;
  color: var(--muted);
  background: color-mix(in srgb, var(--bg) 88%, transparent);
  padding: 0.1rem 0.45rem;
  border-radius: 4px;
}

.playground-iframe {
  width: 100%;
  min-height: 11rem;
  border: none;
  background: #fff;
}

.playground-error {
  padding: 0.75rem;
  color: oklch(78% 0.16 25);
  font-size: 0.82rem;
}

.pipeline-codebox {
  border: 1px solid var(--line);
  border-radius: 8px;
  overflow: hidden;
  background: var(--bg);
}

.pipeline-codebar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
  padding: 0.35rem 0.55rem;
  border-bottom: 1px solid color-mix(in srgb, var(--line) 75%, transparent);
  background: color-mix(in srgb, var(--bg) 90%, black);
}

.pipeline-tabs {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.2rem;
}

.pipeline-tabs button {
  padding: 0.24rem 0.55rem;
  border: 1px solid transparent;
  border-radius: 5px;
  background: transparent;
  color: var(--muted);
  font: inherit;
  font-size: 0.78rem;
  cursor: pointer;
}

.pipeline-tabs button:hover {
  color: var(--text);
}

.pipeline-tabs button[aria-selected="true"] {
  border-color: var(--line);
  background: var(--bg);
  color: var(--link);
}

.pipeline-copy-btn {
  padding: 0.24rem 0.62rem;
  border: 1px solid var(--line);
  border-radius: 5px;
  background: color-mix(in srgb, var(--bg) 88%, var(--text));
  color: var(--text);
  font: inherit;
  font-size: 0.78rem;
  cursor: pointer;
}

.pipeline-copy-btn:hover:not(:disabled) {
  border-color: var(--link);
  color: var(--link);
}

.pipeline-codebox pre {
  margin: 0;
  padding: 0.75rem 0.85rem;
  overflow-x: auto;
  max-height: 20rem;
  font-size: 0.82rem;
  line-height: 1.45;
  border: none;
  background: transparent;
}

.pipeline-more-wrap {
  display: flex;
  justify-content: center;
}

.pipeline-more-btn {
  padding: 0.45rem 1rem;
  border: 1px solid var(--line);
  border-radius: 7px;
  background: color-mix(in srgb, var(--bg) 90%, var(--text));
  color: var(--text);
  font: inherit;
  font-size: 0.86rem;
  cursor: pointer;
}

.pipeline-more-btn:hover {
  border-color: var(--link);
  color: var(--link);
}

.recipe-notes {
  margin-top: 2rem;
  padding-top: 1.25rem;
  border-top: 1px solid var(--line);
  color: var(--muted);
  font-size: 0.86rem;
  display: grid;
  gap: 0.65rem;
}

.recipe-notes p {
  margin: 0;
}
</style>

<div class="recipe-finder">
  <div class="recipe-workbench">
    <form class="pipeline-form" id="pipeline-form">
      <label>
        <span class="pipeline-field-label">Input format</span>
        <select id="pipeline-input" name="from" aria-describedby="pipeline-status"></select>
      </label>
      <button type="button" id="pipeline-swap" class="pipeline-swap" title="Swap input and output formats" aria-label="Swap input and output formats">⇄</button>
      <label>
        <span class="pipeline-field-label">Output format</span>
        <select id="pipeline-output" name="to" aria-describedby="pipeline-status"></select>
      </label>
      <select id="pipeline-preference" name="preference" class="visually-hidden" aria-label="Ranking preference">
        <option value="balanced" selected>Balanced results</option>
        <option value="quality">Lossless and high fidelity</option>
        <option value="smallest">Smallest likely output</option>
        <option value="fastest">Fewest and fastest stages</option>
      </select>
    </form>

    <div class="recipe-subbar">
      <div class="recipe-pref-group">
        <span class="pipeline-field-label">Rank by</span>
        <div class="recipe-pref-pills" id="pipeline-pref-pills" role="group" aria-label="Ranking preference">
          <button type="button" data-pref="balanced" aria-pressed="true">Balanced</button>
          <button type="button" data-pref="quality" aria-pressed="false">Quality</button>
          <button type="button" data-pref="smallest" aria-pressed="false">Smallest</button>
          <button type="button" data-pref="fastest" aria-pressed="false">Fastest</button>
        </div>
      </div>
      <div class="recipe-reach" id="pipeline-reach" aria-label="Reachable output formats"></div>
    </div>

    <div class="recipe-presets" id="pipeline-presets" aria-label="Popular conversions">
      <span class="pipeline-field-label">Try</span>
      <button type="button" class="recipe-chip" data-from="image/svg+xml" data-to="image/webp">SVG → WebP</button>
      <button type="button" class="recipe-chip" data-from="image/png" data-to="image/avif">PNG → AVIF</button>
      <button type="button" class="recipe-chip" data-from="image/jpeg" data-to="image/svg+xml">JPEG → SVG</button>
      <button type="button" class="recipe-chip" data-from="text/markdown" data-to="text/html">Markdown → HTML</button>
      <button type="button" class="recipe-chip" data-from="text/uri-list" data-to="image/png">URL → QR PNG</button>
      <button type="button" class="recipe-chip" data-from="application/pdf" data-to="text/plain">PDF → Text</button>
      <button type="button" class="recipe-chip" data-from="audio/wav" data-to="audio/mpeg">WAV → MP3</button>
      <button type="button" class="recipe-chip" data-from="application/vnd.sqlite3" data-to="text/csv">SQLite → CSV</button>
    </div>
  </div>

  <div class="recipe-status-bar">
    <p id="pipeline-status" role="status">Loading the component catalog…</p>
  </div>

  <ol id="pipeline-results" class="pipeline-results"></ol>
  <div id="pipeline-more-wrap" class="pipeline-more-wrap" hidden>
    <button type="button" id="pipeline-more" class="pipeline-more-btn"></button>
  </div>
</div>

<script type="module">
import { findRankedRecipes, mediaTypeOf, nextCompatibleComponents, outputRole, parseContentType, PREFERENCES, profileFromParameters, reachableOutputMimes } from "/elements/lib/recipe-finder.js";

const CATALOG_URL = "/data/component-catalog.csv";
const JS_GENERATOR_URL = "/text/csv/content-recipe-to-browser-javascript.wasm";
const PY_GENERATOR_URL = "/text/csv/content-recipe-to-python.wasm";
const CATALOG_HEADER = "path,input_encoding,input_mime,input_capacity_bytes,output_encoding,output_mime,output_capacity_bytes";
const INITIAL_VISIBLE_RECIPES = 4;

const MIME_LABELS = {
  "application/design-tokens+json": "Design tokens JSON",
  "application/dns-message": "DNS message",
  "application/json": "JSON",
  "application/octet-stream": "Binary data",
  "application/pdf": "PDF",
  "application/tzif": "TZif time zone",
  "application/vnd.sqlite3": "SQLite database",
  "application/warc": "WARC web archive",
  "application/wasm": "WebAssembly module",
  "application/x-tar": "TAR archive",
  "application/x-www-form-urlencoded": "URL-encoded form",
  "application/xml": "XML",
  "application/zip": "ZIP archive",
  "audio/mpeg": "MP3 audio",
  "audio/wav": "WAV audio",
  "font/ttf": "TrueType font",
  "image/avif": "AVIF image",
  "image/bmp": "BMP image",
  "image/jp2": "JPEG 2000 image",
  "image/jpeg": "JPEG image",
  "image/jxl": "JPEG XL image",
  "image/ktx2": "KTX2 working image",
  "image/png": "PNG image",
  "image/svg+xml": "SVG image",
  "image/webp": "WebP image",
  "image/x-icon": "ICO favicon",
  "multipart/form-data": "Multipart form data",
  "multipart/related": "Multipart related",
  "text/csv": "CSV",
  "text/html": "HTML",
  "text/javascript": "JavaScript",
  "text/markdown": "Markdown",
  "text/plain": "Plain text",
  "text/uri-list": "URI list",
  "text/vnd.mermaid": "Mermaid diagram",
  "text/wgsl": "WGSL shader",
  "text/x-c": "C source",
  "text/x-swift": "Swift source",
  "text/x-zig": "Zig source",
};

const SHORT_LABELS = {
  "application/design-tokens+json": "Tokens",
  "application/dns-message": "DNS",
  "application/octet-stream": "Bytes",
  "application/vnd.sqlite3": "SQLite",
  "application/warc": "WARC",
  "application/wasm": "Wasm",
  "application/x-tar": "TAR",
  "application/x-www-form-urlencoded": "Form",
  "application/zip": "ZIP",
  "audio/mpeg": "MP3",
  "audio/wav": "WAV",
  "font/ttf": "TTF",
  "image/avif": "AVIF",
  "image/bmp": "BMP",
  "image/jp2": "JP2",
  "image/jpeg": "JPEG",
  "image/jxl": "JXL",
  "image/ktx2": "KTX2",
  "image/png": "PNG",
  "image/svg+xml": "SVG",
  "image/webp": "WebP",
  "image/x-icon": "ICO",
  "multipart/form-data": "Form-data",
  "multipart/related": "Multipart",
  "text/javascript": "JS",
  "text/plain": "Text",
  "text/uri-list": "URI",
  "text/vnd.mermaid": "Mermaid",
  "text/wgsl": "WGSL",
  "text/x-c": "C",
  "text/x-swift": "Swift",
  "text/x-zig": "Zig",
};

const FILE_EXTENSIONS = {
  "application/design-tokens+json": "tokens.json",
  "application/dns-message": "dns",
  "application/json": "json",
  "application/pdf": "pdf",
  "application/tzif": "tzif",
  "application/vnd.sqlite3": "sqlite",
  "application/warc": "warc",
  "application/wasm": "wasm",
  "application/x-tar": "tar",
  "application/x-www-form-urlencoded": "form",
  "application/xml": "xml",
  "application/zip": "zip",
  "audio/mpeg": "mp3",
  "audio/wav": "wav",
  "font/ttf": "ttf",
  "image/avif": "avif",
  "image/bmp": "bmp",
  "image/jp2": "jp2",
  "image/jpeg": "jpg",
  "image/jxl": "jxl",
  "image/ktx2": "ktx2",
  "image/png": "png",
  "image/svg+xml": "svg",
  "image/webp": "webp",
  "image/x-icon": "ico",
  "multipart/form-data": "multipart",
  "multipart/related": "mht",
  "text/csv": "csv",
  "text/html": "html",
  "text/javascript": "js",
  "text/markdown": "md",
  "text/plain": "txt",
  "text/uri-list": "txt",
  "text/vnd.mermaid": "mmd",
  "text/wgsl": "wgsl",
  "text/x-c": "c",
  "text/x-swift": "swift",
  "text/x-zig": "zig",
};

const PROFILE_LABELS = {
  "ktx2-r8g8b8a8-srgb": "RGBA8 sRGB",
  "ktx2-b8g8r8a8-srgb": "BGRA8 sRGB",
  "ktx2-rgba32float-bt709-linear": "RGBA32F Linear",
  "ktx2-rgba32float-display-p3-linear": "P3 Linear",
  "ktx2-rgba32float-display-p3": "P3 sRGB",
};

const form = document.getElementById("pipeline-form");
const inputSelect = document.getElementById("pipeline-input");
const outputSelect = document.getElementById("pipeline-output");
const preferenceSelect = document.getElementById("pipeline-preference");
const swapButton = document.getElementById("pipeline-swap");
const prefPills = document.getElementById("pipeline-pref-pills");
const reachBar = document.getElementById("pipeline-reach");
const presetsBar = document.getElementById("pipeline-presets");
const status = document.getElementById("pipeline-status");
const resultsElement = document.getElementById("pipeline-results");
const moreWrap = document.getElementById("pipeline-more-wrap");
const moreButton = document.getElementById("pipeline-more");

function labelFor(mime) {
  return MIME_LABELS[mime] ?? mime;
}

function shortLabelFor(mime) {
  return SHORT_LABELS[mime] ?? labelFor(mime);
}

function formatBytes(bytes) {
  if (bytes >= 1024 * 1024) {
    const mb = bytes / (1024 * 1024);
    return `${mb >= 10 || Number.isInteger(mb) ? Math.round(mb) : mb.toFixed(1)} MB`;
  }
  if (bytes >= 1024) return `${Math.round(bytes / 1024)} KB`;
  return `${bytes} B`;
}

function profileHint(component) {
  if (component.outputMime !== "image/ktx2") return "";
  const fromParams = profileFromParameters(parseContentType(component.outputContentType).params);
  if (fromParams && PROFILE_LABELS[fromParams]) return PROFILE_LABELS[fromParams];
  if (component.path.includes("rgba32float")) return "RGBA32F";
  if (component.path.includes("r8g8b8a8-srgb")) return "RGBA8 sRGB";
  return "";
}

function parseCSV(csv) {
  if (!csv.endsWith("\n") || csv.includes("\r")) throw new Error("CSV must use LF lines and end with a newline.");
  const rows = [];
  let row = [];
  let field = "";
  let quoted = false;
  let closedQuote = false;
  for (let index = 0; index < csv.length; index += 1) {
    const character = csv[index];
    if (quoted) {
      if (character !== '"') {
        if (character === "\n") throw new Error("CSV fields must not contain newlines.");
        field += character;
      } else if (csv[index + 1] === '"') {
        field += '"';
        index += 1;
      } else {
        quoted = false;
        closedQuote = true;
      }
      continue;
    }
    if (closedQuote && character !== "," && character !== "\n") throw new Error("Invalid character after a quoted CSV field.");
    if (character === '"') {
      if (field.length !== 0 || closedQuote) throw new Error("Invalid quote in CSV field.");
      quoted = true;
    } else if (character === "," || character === "\n") {
      row.push(field);
      field = "";
      closedQuote = false;
      if (character === "\n") {
        rows.push(row);
        row = [];
      }
    } else {
      field += character;
    }
  }
  if (quoted || row.length !== 0 || field.length !== 0) throw new Error("Invalid final CSV row.");
  return rows;
}

function parseCatalog(csv) {
  const rows = parseCSV(csv);
  if (rows.shift()?.join(",") !== CATALOG_HEADER) throw new Error("The component catalog has an unexpected header.");
  return rows.map((fields, index) => {
    if (fields.length !== 7 || fields.some((field) => field.length === 0)) {
      throw new Error(`Invalid component catalog row ${index + 2}.`);
    }
    const [path, inputEncoding, inputMime, inputCapacityText, outputEncoding, outputMime, outputCapacityText] = fields;
    if (![inputEncoding, outputEncoding].every((encoding) => encoding === "utf8" || encoding === "bytes")) {
      throw new Error(`Invalid component catalog encoding on row ${index + 2}.`);
    }
    if (![inputCapacityText, outputCapacityText].every((capacity) => /^(0|[1-9][0-9]*)$/.test(capacity))) {
      throw new Error(`Invalid component catalog capacity on row ${index + 2}.`);
    }
    const inputCapacity = Number(inputCapacityText);
    const outputCapacity = Number(outputCapacityText);
    if (![inputCapacity, outputCapacity].every((capacity) => Number.isSafeInteger(capacity) && capacity <= 0xffffffff)) {
      throw new Error(`Component catalog capacity exceeds uint32 on row ${index + 2}.`);
    }
    return {
      path,
      inputEncoding,
      inputMime: mediaTypeOf(inputMime),
      inputContentType: inputMime,
      inputCapacity,
      outputEncoding,
      outputMime: mediaTypeOf(outputMime),
      outputContentType: outputMime,
      outputCapacity,
    };
  });
}

function commandFor(recipe, inputMime, outputMime) {
  const inputExtension = FILE_EXTENSIONS[inputMime] ?? "input";
  const outputExtension = FILE_EXTENSIONS[outputMime] ?? "output";
  const paths = recipe.map((step) => step.path.replace(/^\//, "")).join(" \\\n  ");
  return `npx qipdo qip.dev -i input.${inputExtension} -o output.${outputExtension} -- \\\n  ${paths}`;
}

function csvField(value) {
  const text = String(value);
  return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}

function contentRecipeCSV(recipe) {
  const rows = recipe.map((component) => [
    component.path,
    component.inputEncoding,
    component.inputContentType,
    component.inputCapacity,
    component.outputEncoding,
    component.outputContentType,
    component.outputCapacity,
  ].map(csvField).join(","));
  return `${CATALOG_HEADER}\n${rows.join("\n")}\n`;
}

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder("utf-8", { fatal: true });
const generatorPromises = new Map();

async function runRecipeGenerator(url, label, recipe) {
  if (!generatorPromises.has(url)) {
    generatorPromises.set(url, WebAssembly.instantiateStreaming(fetch(url)));
  }
  const { instance } = await generatorPromises.get(url);
  const exports = instance.exports;
  const input = textEncoder.encode(contentRecipeCSV(recipe));
  const inputCapacity = exports.input_utf8_cap();
  if (input.length > inputCapacity) throw new RangeError(`Content Recipe CSV is too large: ${input.length} > ${inputCapacity}`);
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), input.length).set(input);
  const result = BigInt.asUintN(64, exports.render(input.length));
  if ((result >> 63n) !== 0n) {
    const offset = Math.floor(Number(result & 0xffff_ffffn) / exports.failure_modes_per_input_offset());
    throw new Error(`The ${label} generator rejected this recipe at CSV offset ${offset}.`);
  }
  const outputLength = Number(result & 0xffff_ffffn);
  const outputPointer = Number((result >> 32n) & 0x7fff_ffffn);
  return textDecoder.decode(new Uint8Array(exports.memory.buffer, outputPointer, outputLength));
}

async function browserJavaScriptFor(recipe) {
  return runRecipeGenerator(JS_GENERATOR_URL, "JavaScript", recipe);
}

async function pythonFor(recipe) {
  return runRecipeGenerator(PY_GENERATOR_URL, "Python", recipe);
}

const IMAGE_PREVIEW_MIMES = new Set([
  "image/png",
  "image/webp",
  "image/jpeg",
  "image/avif",
  "image/bmp",
  "image/x-icon",
  "image/svg+xml",
]);

const SAMPLE_INPUTS = {
  "image/svg+xml": `<svg xmlns="http://www.w3.org/2000/svg" width="240" height="160" viewBox="0 0 240 160">
  <rect width="240" height="160" rx="18" fill="#1d1815"/>
  <circle cx="80" cy="80" r="42" fill="#f08c42"/>
  <rect x="112" y="42" width="84" height="76" rx="14" fill="#6cc9a4" opacity="0.92"/>
  <circle cx="154" cy="80" r="18" fill="#1d1815"/>
</svg>`,
  "text/markdown": `# Hello from QIP

Run **WebAssembly** pipelines directly in the browser:

- Zero server round-trips
- Deterministic output
- Composable \`MIME\` stages
`,
  "text/html": `<main>
  <h1>QIP Recipes</h1>
  <p>Inspect semantic structure from HTML.</p>
  <button type="button">Run pipeline</button>
</main>`,
  "text/uri-list": "https://qip.dev/recipes\n",
  "text/plain": "Hello, QIP!",
  "text/vnd.mermaid": `graph LR
  Input --> Wasm --> Output
`,
  "application/x-www-form-urlencoded": "title=QIP+Recipes&subtitle=Composable+WebAssembly+pipelines",
  "text/javascript": `const greeting = "Hello, QIP";\nconsole.log(greeting);\n`,
  "text/x-c": `int add(int a, int b) {\n  return a + b;\n}\n`,
  "text/wgsl": `@compute @workgroup_size(1)\nfn main() {}\n`,
};

function sampleInputFor(mime) {
  return SAMPLE_INPUTS[mime] ?? `Sample ${labelFor(mime)} input`;
}

function hexPreview(bytes, limit = 96) {
  const slice = bytes.subarray(0, limit);
  const lines = [];
  for (let offset = 0; offset < slice.length; offset += 16) {
    const chunk = slice.subarray(offset, offset + 16);
    const hex = [...chunk].map((b) => b.toString(16).padStart(2, "0")).join(" ");
    const ascii = [...chunk].map((b) => (b >= 32 && b < 127 ? String.fromCharCode(b) : ".")).join("");
    lines.push(`${offset.toString(16).padStart(4, "0")}  ${hex.padEnd(47, " ")}  ${ascii}`);
  }
  if (bytes.length > limit) lines.push(`… (${formatBytes(bytes.length - limit)} more)`);
  return lines.join("\n");
}

const compiledModules = new Map();

async function getCompiledModule(path) {
  if (!compiledModules.has(path)) {
    compiledModules.set(path, WebAssembly.compileStreaming(fetch(path)));
  }
  return compiledModules.get(path);
}

async function runPipeline(steps, textInput) {
  let payload = textEncoder.encode(textInput);
  const inputBytes = payload.length;
  const started = performance.now();

  for (let index = 0; index < steps.length; index += 1) {
    const step = steps[index];
    const module = await getCompiledModule(step.path);
    const instance = await WebAssembly.instantiate(module, {});
    const exports = instance.exports;
    const capFn = step.inputEncoding === "utf8"
      ? (exports.input_utf8_cap ?? exports.input_bytes_cap)
      : (exports.input_bytes_cap ?? exports.input_utf8_cap);
    const inputCap = capFn ? Number(capFn()) : step.inputCapacity;
    if (payload.length > inputCap) {
      throw new RangeError(`Stage ${index + 1} (${step.path.split("/").pop()}) accepts at most ${formatBytes(inputCap)}, got ${formatBytes(payload.length)}.`);
    }
    const inPtr = Number(exports.input_ptr());
    new Uint8Array(exports.memory.buffer, inPtr, payload.length).set(payload);
    const raw = BigInt.asUintN(64, exports.render(payload.length));
    if ((raw >> 63n) !== 0n) {
      const detail = Number(raw & 0xffff_ffffn);
      throw new Error(`Stage ${index + 1} (${step.path.split("/").pop()}) rejected the input (code ${detail}).`);
    }
    const outLen = Number(raw & 0xffff_ffffn);
    const outPtr = Number((raw >> 32n) & 0x7fff_ffffn);
    payload = new Uint8Array(exports.memory.buffer, outPtr, outLen).slice();
  }

  return {
    bytes: payload,
    inputBytes,
    elapsedMs: performance.now() - started,
    outputMime: steps[steps.length - 1].outputMime,
    outputEncoding: steps[steps.length - 1].outputEncoding,
  };
}

async function copyText(button, defaultLabel, makeText) {
  button.disabled = true;
  try {
    await navigator.clipboard.writeText(await makeText());
    button.textContent = "Copied";
  } catch (error) {
    status.textContent = error instanceof Error ? error.message : String(error);
    button.textContent = "Copy failed";
  }
  window.setTimeout(() => {
    button.textContent = defaultLabel;
    button.disabled = false;
  }, 1500);
}

function addMimeOptions(catalog, selectedInput, selectedOutput) {
  const mimes = [...new Set(catalog.flatMap((component) => [component.inputMime, component.outputMime]))]
    .sort((left, right) => labelFor(left).localeCompare(labelFor(right)) || left.localeCompare(right));

  for (const mime of mimes) {
    const text = `${labelFor(mime)} — ${mime}`;
    inputSelect.add(new Option(text, mime, false, mime === selectedInput));
  }
  for (const role of ["deliverable", "working"]) {
    const roleMimes = mimes.filter((mime) => outputRole(mime) === role);
    if (roleMimes.length === 0) continue;
    const group = document.createElement("optgroup");
    group.label = role === "working" ? "Intermediate and working formats" : "Output formats";
    for (const mime of roleMimes) {
      const suffix = role === "working" ? " — for QIP pipelines" : "";
      group.append(new Option(`${labelFor(mime)} — ${mime}${suffix}`, mime, false, mime === selectedOutput));
    }
    outputSelect.append(group);
  }
}

function updateOutputOptions(inputMime, selectFallback) {
  const reachable = reachableOutputMimes(catalog, inputMime);
  for (const option of outputSelect.options) option.disabled = !reachable.has(option.value);

  if (!selectFallback || reachable.has(outputSelect.value)) return;

  const options = [...outputSelect.options];
  const fallback = options.find((option) => !option.disabled && outputRole(option.value) === "deliverable" && option.value !== inputMime)
    ?? options.find((option) => !option.disabled && outputRole(option.value) === "deliverable")
    ?? options.find((option) => !option.disabled);
  if (fallback) outputSelect.value = fallback.value;
}

function syncPreferencePills() {
  const current = preferenceSelect.value;
  for (const btn of prefPills.querySelectorAll("button[data-pref]")) {
    btn.setAttribute("aria-pressed", String(btn.dataset.pref === current));
  }
}

function renderReachChips(inputMime, outputMime) {
  reachBar.replaceChildren();
  const reachable = [...reachableOutputMimes(catalog, inputMime)]
    .filter((mime) => mime !== inputMime)
    .sort((a, b) => {
      const roleDiff = (outputRole(a) === "working" ? 1 : 0) - (outputRole(b) === "working" ? 1 : 0);
      return roleDiff || shortLabelFor(a).localeCompare(shortLabelFor(b));
    });
  if (reachable.length === 0) return;

  const label = document.createElement("span");
  label.className = "pipeline-field-label";
  label.textContent = "Convert to";
  reachBar.append(label);

  const visible = reachable.slice(0, 8);
  if (!visible.includes(outputMime) && reachable.includes(outputMime)) {
    visible[visible.length - 1] = outputMime;
  }
  for (const mime of visible) {
    const chip = document.createElement("button");
    chip.type = "button";
    chip.className = "recipe-chip";
    chip.textContent = shortLabelFor(mime);
    chip.title = `${labelFor(mime)} (${mime})`;
    chip.setAttribute("aria-pressed", String(mime === outputMime));
    chip.addEventListener("click", () => {
      outputSelect.value = mime;
      render();
    });
    reachBar.append(chip);
  }
}

function updateSwapState(inputMime, outputMime) {
  if (inputMime === outputMime) {
    swapButton.disabled = true;
    return;
  }
  const reverseReachable = reachableOutputMimes(catalog, outputMime);
  swapButton.disabled = !reverseReachable.has(inputMime);
}

function analyzeRecipe(recipe) {
  const isLossy = recipe.some((step) => step.path.includes("-lossy"));
  const isLossless = !isLossy && recipe.some((step) => step.path.includes("-lossless") || step.outputMime === "image/png");
  const usesSimd = recipe.some((step) => step.path.includes("-simd"));
  const usesKtx2Bridge = recipe.slice(0, -1).some((step) => step.outputMime === "image/ktx2");
  const maxInputBytes = recipe[0]?.inputCapacity ?? 0;
  return { isLossy, isLossless, usesSimd, usesKtx2Bridge, maxInputBytes };
}

function makeBadge(text, variant = "") {
  const span = document.createElement("span");
  span.className = variant ? `pipeline-badge ${variant}` : "pipeline-badge";
  span.textContent = text;
  return span;
}

function renderRecipe(baseRecipe, inputMime, baseOutputMime, rank) {
  const item = document.createElement("li");
  item.className = rank === 0 ? "pipeline-result is-recommended" : "pipeline-result";

  let steps = [...baseRecipe];
  const baseLength = baseRecipe.length;
  const canTryText = steps[0]?.inputEncoding === "utf8";

  const head = document.createElement("div");
  head.className = "pipeline-card-head";
  const flow = document.createElement("div");
  flow.className = "pipeline-flow";
  flow.setAttribute("aria-label", "Pipeline stages");

  // Code viewer state
  const codeCache = new Map();
  let activeFormat = "cli";
  let codeGenerationSeq = 0;

  const codebox = document.createElement("div");
  codebox.className = "pipeline-codebox";
  const codebar = document.createElement("div");
  codebar.className = "pipeline-codebar";
  const tabs = document.createElement("div");
  tabs.className = "pipeline-tabs";
  tabs.setAttribute("role", "tablist");
  const codeActions = document.createElement("div");
  codeActions.className = "pipeline-codebar-actions";

  const pre = document.createElement("pre");
  const code = document.createElement("code");
  pre.append(code);

  const tabDefs = [
    { id: "cli", label: "CLI" },
    { id: "javascript", label: "JavaScript" },
    { id: "python", label: "Python" },
    { id: "csv", label: "Recipe CSV" },
  ];

  function currentOutputMime() {
    return steps[steps.length - 1]?.outputMime ?? baseOutputMime;
  }

  async function resolveCode(format) {
    if (codeCache.has(format)) return codeCache.get(format);
    let text;
    if (format === "cli") {
      text = commandFor(steps, inputMime, currentOutputMime());
    } else if (format === "csv") {
      text = contentRecipeCSV(steps);
    } else if (format === "javascript") {
      text = await browserJavaScriptFor(steps);
    } else {
      text = await pythonFor(steps);
    }
    codeCache.set(format, text);
    return text;
  }

  async function renderCodeTab() {
    const seq = ++codeGenerationSeq;
    const def = tabDefs.find((d) => d.id === activeFormat);
    if (codeCache.has(activeFormat)) {
      code.textContent = codeCache.get(activeFormat);
      return;
    }
    if (activeFormat === "cli" || activeFormat === "csv") {
      code.textContent = await resolveCode(activeFormat);
      return;
    }
    code.textContent = `Generating ${def.label} with WebAssembly…`;
    try {
      const text = await resolveCode(activeFormat);
      if (seq === codeGenerationSeq) code.textContent = text;
    } catch (error) {
      if (seq === codeGenerationSeq) {
        code.textContent = error instanceof Error ? error.message : String(error);
      }
    }
  }

  for (const def of tabDefs) {
    const tab = document.createElement("button");
    tab.type = "button";
    tab.setAttribute("role", "tab");
    tab.setAttribute("aria-selected", String(def.id === activeFormat));
    tab.textContent = def.label;
    tab.addEventListener("click", () => {
      activeFormat = def.id;
      for (const other of tabs.querySelectorAll("button")) {
        other.setAttribute("aria-selected", String(other === tab));
      }
      renderCodeTab();
    });
    tabs.append(tab);
  }

  const copyBtn = document.createElement("button");
  copyBtn.type = "button";
  copyBtn.className = "pipeline-copy-btn";
  copyBtn.textContent = "Copy";
  copyBtn.addEventListener("click", () => {
    copyText(copyBtn, "Copy", () => resolveCode(activeFormat));
  });

  // Optional live playground for UTF-8 text-input recipes
  let playground = null;
  let tryBtn = null;
  let runPlayground = null;
  let activeObjectUrl = "";

  if (canTryText) {
    tryBtn = document.createElement("button");
    tryBtn.type = "button";
    tryBtn.className = "pipeline-try-btn";
    tryBtn.setAttribute("aria-expanded", "false");
    tryBtn.textContent = "▶ Try it";

    playground = document.createElement("div");
    playground.className = "pipeline-playground";
    playground.hidden = true;

    const grid = document.createElement("div");
    grid.className = "pipeline-playground-grid";

    const inPane = document.createElement("div");
    inPane.className = "playground-pane";
    const inHead = document.createElement("div");
    inHead.className = "playground-pane-head";
    const inLabel = document.createElement("span");
    inLabel.textContent = `Input · ${labelFor(inputMime)}`;
    const inActions = document.createElement("div");
    inActions.className = "playground-pane-actions";
    const resetBtn = document.createElement("button");
    resetBtn.type = "button";
    resetBtn.className = "playground-mini-btn";
    resetBtn.textContent = "Reset";
    const runBtn = document.createElement("button");
    runBtn.type = "button";
    runBtn.className = "playground-mini-btn";
    runBtn.textContent = "Run";
    inActions.append(resetBtn, runBtn);
    inHead.append(inLabel, inActions);

    const textarea = document.createElement("textarea");
    textarea.className = "playground-input";
    textarea.spellcheck = false;
    textarea.setAttribute("aria-label", `${labelFor(inputMime)} input`);
    textarea.value = sampleInputFor(inputMime);
    inPane.append(inHead, textarea);

    const outPane = document.createElement("div");
    outPane.className = "playground-pane";
    const outHead = document.createElement("div");
    outHead.className = "playground-pane-head";
    const outMeta = document.createElement("span");
    outMeta.textContent = "Output";
    const outActions = document.createElement("div");
    outActions.className = "playground-pane-actions";
    outHead.append(outMeta, outActions);

    const outBox = document.createElement("div");
    outBox.className = "playground-output";
    outPane.append(outHead, outBox);

    grid.append(inPane, outPane);
    playground.append(grid);

    let runSeq = 0;
    let debounceTimer = 0;
    let htmlShowSource = false;

    runPlayground = async () => {
      const seq = ++runSeq;
      outMeta.textContent = "Running WebAssembly…";
      outActions.replaceChildren();
      try {
        const result = await runPipeline(steps, textarea.value);
        if (seq !== runSeq) return;

        if (activeObjectUrl) {
          URL.revokeObjectURL(activeObjectUrl);
          activeObjectUrl = "";
        }

        const outMime = result.outputMime;
        const ext = FILE_EXTENSIONS[outMime] ?? "bin";
        const blob = new Blob([result.bytes], { type: outMime });
        activeObjectUrl = URL.createObjectURL(blob);

        outMeta.textContent = `${shortLabelFor(outMime)} · ${formatBytes(result.inputBytes)} → ${formatBytes(result.bytes.length)} in ${Math.max(1, Math.round(result.elapsedMs))} ms`;

        const downloadLink = document.createElement("a");
        downloadLink.className = "playground-download";
        downloadLink.href = activeObjectUrl;
        downloadLink.download = `output.${ext}`;
        downloadLink.textContent = "Download";

        outBox.replaceChildren();

        if (IMAGE_PREVIEW_MIMES.has(outMime)) {
          const wrap = document.createElement("div");
          wrap.className = "playground-image-wrap";
          const img = document.createElement("img");
          img.alt = `${labelFor(outMime)} output`;
          img.src = activeObjectUrl;
          const dimLabel = document.createElement("span");
          dimLabel.className = "playground-image-meta";
          dimLabel.textContent = `${labelFor(outMime)} · ${formatBytes(result.bytes.length)}`;
          img.addEventListener("load", () => {
            if (img.naturalWidth > 0) {
              dimLabel.textContent = `${img.naturalWidth} × ${img.naturalHeight} px · ${formatBytes(result.bytes.length)}`;
            }
          });
          wrap.append(img, dimLabel);
          outBox.append(wrap);
          outActions.append(downloadLink);
        } else if (outMime === "text/html") {
          const htmlText = textDecoder.decode(result.bytes);
          const renderHtml = () => {
            outBox.replaceChildren();
            if (htmlShowSource) {
              const outPre = document.createElement("pre");
              outPre.textContent = htmlText;
              outBox.append(outPre);
            } else {
              const iframe = document.createElement("iframe");
              iframe.className = "playground-iframe";
              iframe.setAttribute("sandbox", "");
              iframe.title = "Rendered HTML preview";
              iframe.srcdoc = htmlText;
              outBox.append(iframe);
            }
          };
          const toggleView = document.createElement("button");
          toggleView.type = "button";
          toggleView.className = "playground-mini-btn";
          toggleView.textContent = htmlShowSource ? "Preview" : "Source";
          toggleView.addEventListener("click", () => {
            htmlShowSource = !htmlShowSource;
            toggleView.textContent = htmlShowSource ? "Preview" : "Source";
            renderHtml();
          });
          const copyOut = document.createElement("button");
          copyOut.type = "button";
          copyOut.className = "playground-mini-btn";
          copyOut.textContent = "Copy";
          copyOut.addEventListener("click", () => copyText(copyOut, "Copy", () => htmlText));
          outActions.append(toggleView, copyOut, downloadLink);
          renderHtml();
        } else if (result.outputEncoding === "utf8") {
          const outText = textDecoder.decode(result.bytes);
          const outPre = document.createElement("pre");
          outPre.textContent = outText;
          outBox.append(outPre);
          const copyOut = document.createElement("button");
          copyOut.type = "button";
          copyOut.className = "playground-mini-btn";
          copyOut.textContent = "Copy";
          copyOut.addEventListener("click", () => copyText(copyOut, "Copy", () => outText));
          outActions.append(copyOut, downloadLink);
        } else {
          const outPre = document.createElement("pre");
          outPre.textContent = `${labelFor(outMime)} (${outMime})\n\n${hexPreview(result.bytes)}`;
          outBox.append(outPre);
          outActions.append(downloadLink);
        }
      } catch (error) {
        if (seq !== runSeq) return;
        outMeta.textContent = "Execution failed";
        outBox.replaceChildren();
        const err = document.createElement("div");
        err.className = "playground-error";
        err.textContent = error instanceof Error ? error.message : String(error);
        outBox.append(err);
      }
    };

    tryBtn.addEventListener("click", () => {
      const opening = playground.hidden;
      playground.hidden = !opening;
      tryBtn.setAttribute("aria-expanded", String(opening));
      tryBtn.textContent = opening ? "Hide playground" : "▶ Try it";
      if (opening) runPlayground();
    });

    runBtn.addEventListener("click", () => runPlayground());
    resetBtn.addEventListener("click", () => {
      textarea.value = sampleInputFor(inputMime);
      runPlayground();
    });
    textarea.addEventListener("input", () => {
      window.clearTimeout(debounceTimer);
      debounceTimer = window.setTimeout(() => runPlayground(), 200);
    });

    codeActions.append(tryBtn);
  }

  codeActions.append(copyBtn);
  codebar.append(tabs, codeActions);
  codebox.append(codebar, pre);

  function refreshCard() {
    codeCache.clear();

    // Header & badges
    head.replaceChildren();
    const info = analyzeRecipe(steps);
    const addedCount = steps.length - baseLength;

    const titleWrap = document.createElement("div");
    titleWrap.className = "pipeline-card-title";
    const title = document.createElement("h2");
    title.textContent = rank === 0
      ? `Best match · ${steps.length} ${steps.length === 1 ? "stage" : "stages"}`
      : `Option ${rank + 1} · ${steps.length} ${steps.length === 1 ? "stage" : "stages"}`;
    titleWrap.append(title);
    if (rank === 0 && addedCount === 0) titleWrap.append(makeBadge("Recommended", "is-accent"));
    if (addedCount > 0) titleWrap.append(makeBadge(`Custom +${addedCount}`, "is-accent"));

    const badges = document.createElement("div");
    badges.className = "pipeline-badges";
    if (info.isLossless) badges.append(makeBadge("Lossless", "is-good"));
    if (info.isLossy) badges.append(makeBadge("Lossy", "is-warn"));
    if (info.usesSimd) badges.append(makeBadge("SIMD", "is-good"));
    if (info.usesKtx2Bridge) badges.append(makeBadge("KTX2 bridge"));
    if (info.maxInputBytes > 0) badges.append(makeBadge(`≤ ${formatBytes(info.maxInputBytes)} input`));
    head.append(titleWrap, badges);

    // Visual step-by-step flow + inline "+ Add step"
    flow.replaceChildren();
    const startNode = document.createElement("span");
    startNode.className = "flow-mime";
    startNode.textContent = shortLabelFor(inputMime);
    startNode.title = `${labelFor(inputMime)} (${inputMime})`;
    flow.append(startNode);

    steps.forEach((component, index) => {
      const arrowIn = document.createElement("span");
      arrowIn.className = "flow-arrow";
      arrowIn.setAttribute("aria-hidden", "true");
      arrowIn.textContent = "→";
      flow.append(arrowIn);

      const stepChip = document.createElement("span");
      stepChip.className = index >= baseLength ? "flow-step is-added" : "flow-step";
      const link = document.createElement("a");
      link.href = component.path;
      link.textContent = component.path.split("/").pop();
      link.title = component.path.replace(/^\//, "");
      stepChip.append(link);

      if (index >= baseLength) {
        const removeBtn = document.createElement("button");
        removeBtn.type = "button";
        removeBtn.className = "flow-step-remove";
        removeBtn.title = "Remove this added step";
        removeBtn.setAttribute("aria-label", `Remove ${component.path.split("/").pop()}`);
        removeBtn.textContent = "×";
        removeBtn.addEventListener("click", () => {
          steps = steps.slice(0, index);
          refreshCard();
        });
        stepChip.append(removeBtn);
      }
      flow.append(stepChip);

      const arrowOut = document.createElement("span");
      arrowOut.className = "flow-arrow";
      arrowOut.setAttribute("aria-hidden", "true");
      arrowOut.textContent = "→";
      flow.append(arrowOut);

      const outNode = document.createElement("span");
      outNode.className = "flow-mime";
      outNode.textContent = shortLabelFor(component.outputMime);
      outNode.title = component.outputContentType;
      const hint = profileHint(component);
      if (hint) {
        const prof = document.createElement("span");
        prof.className = "flow-mime-profile";
        prof.textContent = hint;
        outNode.append(prof);
      }
      flow.append(outNode);
    });

    const compatibleNext = nextCompatibleComponents(catalog, steps)
      .sort((a, b) => shortLabelFor(a.outputMime).localeCompare(shortLabelFor(b.outputMime)) || a.path.localeCompare(b.path));

    if (compatibleNext.length > 0) {
      const addSelect = document.createElement("select");
      addSelect.className = "flow-add-select";
      addSelect.setAttribute("aria-label", "Add another compatible step to this recipe");
      addSelect.add(new Option("+ Add step…", "", true, true));
      for (const nextComponent of compatibleNext) {
        const name = nextComponent.path.split("/").pop();
        const outLabel = shortLabelFor(nextComponent.outputMime);
        const hint = profileHint(nextComponent);
        const target = hint ? `${outLabel} (${hint})` : outLabel;
        addSelect.add(new Option(`→ ${target} · ${name}`, nextComponent.path));
      }
      addSelect.addEventListener("change", () => {
        const chosen = compatibleNext.find((c) => c.path === addSelect.value);
        if (!chosen) return;
        steps = [...steps, chosen];
        refreshCard();
      });
      flow.append(addSelect);
    }

    renderCodeTab();
    if (playground && !playground.hidden && runPlayground) {
      runPlayground();
    }
  }

  item.append(head, flow);
  if (playground) item.append(playground);
  item.append(codebox);
  refreshCard();
  return item;
}

let catalog = [];
let showAllRecipes = false;

function recipeForAgent(recipe, inputMime, outputMime) {
  return {
    components: recipe.map((component) => component.path),
    command: commandFor(recipe, inputMime, outputMime),
  };
}

function render(resetLimit = true) {
  if (resetLimit) showAllRecipes = false;
  const inputMime = inputSelect.value;
  const outputMime = outputSelect.value;
  const preference = preferenceSelect.value;
  syncPreferencePills();
  updateSwapState(inputMime, outputMime);
  renderReachChips(inputMime, outputMime);

  const recipes = findRankedRecipes(catalog, inputMime, outputMime, preference);
  const params = new URLSearchParams({ from: inputMime, to: outputMime, preference });
  history.replaceState(null, "", `${location.pathname}?${params}`);
  resultsElement.replaceChildren();
  moreWrap.hidden = true;

  if (inputMime === outputMime) {
    status.textContent = "Input and output formats are the same. Pick a destination above to see conversion recipes.";
    return;
  }
  if (recipes.length === 0) {
    status.textContent = `No component pipeline converts ${labelFor(inputMime)} to ${labelFor(outputMime)}.`;
    return;
  }

  const ktx2Note = outputMime === "image/ktx2"
    ? " KTX2 is a QIP working format for downstream components."
    : "";
  status.textContent = `${recipes.length} ${recipes.length === 1 ? "recipe" : "recipes"} from ${labelFor(inputMime)} to ${labelFor(outputMime)}, ranked for ${preference}.${ktx2Note}`;

  const visibleCount = showAllRecipes ? recipes.length : Math.min(recipes.length, INITIAL_VISIBLE_RECIPES);
  const fragment = document.createDocumentFragment();
  for (let rank = 0; rank < visibleCount; rank += 1) {
    fragment.append(renderRecipe(recipes[rank], inputMime, outputMime, rank));
  }
  resultsElement.append(fragment);

  const hiddenCount = recipes.length - visibleCount;
  if (hiddenCount > 0) {
    moreButton.textContent = `Show ${hiddenCount} more ${hiddenCount === 1 ? "recipe" : "recipes"}`;
    moreWrap.hidden = false;
  }
}

function chooseRecipe(inputMime, outputMime, preference, recipeIndex) {
  if (!PREFERENCES.has(preference)) throw new RangeError(`Unsupported preference: ${preference}`);
  const recipes = findRankedRecipes(catalog, inputMime, outputMime, preference);
  if (!Number.isInteger(recipeIndex) || recipeIndex < 0 || recipeIndex >= recipes.length) {
    throw new RangeError(`Recipe index ${recipeIndex} is unavailable for this conversion.`);
  }
  return recipes[recipeIndex];
}

async function registerWebMCPTools(knownMimes) {
  if (!document.modelContext?.registerTool) return;
  const mimeSchema = {
    type: "string",
    enum: [...knownMimes].sort(),
  };
  const preferenceSchema = {
    type: "string",
    enum: [...PREFERENCES],
    default: "balanced",
  };
  const commonProperties = {
    from: { ...mimeSchema, description: "Input MIME type." },
    to: { ...mimeSchema, description: "Desired output MIME type." },
    preference: { ...preferenceSchema, description: "Rank valid recipes by this tradeoff." },
  };

  const tools = [
    {
      name: "list_content_types",
      title: "List QIP content types",
      description: "List MIME types in the QIP component catalog, marking working formats that are mainly for component pipelines.",
      inputSchema: { type: "object", additionalProperties: false },
      annotations: { readOnlyHint: true, untrustedContentHint: false },
      execute: async () => JSON.stringify([...knownMimes].sort().map((mime) => ({
        mime,
        label: labelFor(mime),
        role: outputRole(mime),
      }))),
    },
    {
      name: "find_component_recipes",
      title: "Find QIP component recipes",
      description: "Find compatible, ranked QIP component pipelines between two MIME types. The finder updates visibly for the user and returns the five best recipes.",
      inputSchema: {
        type: "object",
        properties: commonProperties,
        required: ["from", "to"],
        additionalProperties: false,
      },
      annotations: { readOnlyHint: true, untrustedContentHint: false },
      execute: async ({ from, to, preference = "balanced" }, { signal } = {}) => {
        signal?.throwIfAborted();
        if (!knownMimes.has(from) || !knownMimes.has(to)) throw new RangeError("Unknown MIME type.");
        if (!PREFERENCES.has(preference)) throw new RangeError("Unsupported preference.");
        inputSelect.value = from;
        updateOutputOptions(from, false);
        outputSelect.value = to;
        preferenceSelect.value = preference;
        render();
        const recipes = findRankedRecipes(catalog, from, to, preference);
        return JSON.stringify({
          from,
          to,
          preference,
          output_role: outputRole(to),
          recipe_count: recipes.length,
          recipes: recipes.slice(0, 5).map((recipe) => recipeForAgent(recipe, from, to)),
        });
      },
    },
    {
      name: "get_recipe_code",
      title: "Get QIP recipe code",
      description: "Return CLI, browser JavaScript, or Python code for one ranked QIP component recipe. Use a recipe index returned by find_component_recipes.",
      inputSchema: {
        type: "object",
        properties: {
          ...commonProperties,
          recipe_index: { type: "integer", minimum: 0, description: "Zero-based index in the ranked recipe list." },
          format: { type: "string", enum: ["cli", "javascript", "python"], description: "Requested code format." },
        },
        required: ["from", "to", "recipe_index", "format"],
        additionalProperties: false,
      },
      annotations: { readOnlyHint: true, untrustedContentHint: false },
      execute: async ({ from, to, preference = "balanced", recipe_index: recipeIndex, format }, { signal } = {}) => {
        signal?.throwIfAborted();
        if (!knownMimes.has(from) || !knownMimes.has(to)) throw new RangeError("Unknown MIME type.");
        if (format !== "cli" && format !== "javascript" && format !== "python") throw new RangeError("Unsupported code format.");
        const recipe = chooseRecipe(from, to, preference, recipeIndex);
        inputSelect.value = from;
        updateOutputOptions(from, false);
        outputSelect.value = to;
        preferenceSelect.value = preference;
        render();
        const code = format === "cli"
          ? commandFor(recipe, from, to)
          : format === "python"
            ? await pythonFor(recipe)
            : await browserJavaScriptFor(recipe);
        return JSON.stringify({ format, recipe: recipeForAgent(recipe, from, to), code });
      },
    },
  ];

  await Promise.all(tools.map((tool) => document.modelContext.registerTool(tool)));
}

try {
  const response = await fetch(CATALOG_URL);
  if (!response.ok) throw new Error(`The component catalog returned HTTP ${response.status}.`);
  catalog = parseCatalog(await response.text());
  const params = new URLSearchParams(location.search);
  const knownMimes = new Set(catalog.flatMap((component) => [component.inputMime, component.outputMime]));
  const requestedInput = params.get("from");
  const requestedOutput = params.get("to");
  const requestedPreference = params.get("preference");
  const selectedInput = knownMimes.has(requestedInput) ? requestedInput : "image/svg+xml";
  const selectedOutput = knownMimes.has(requestedOutput) ? requestedOutput : "image/webp";
  addMimeOptions(catalog, selectedInput, selectedOutput);
  preferenceSelect.value = PREFERENCES.has(requestedPreference) ? requestedPreference : "balanced";
  updateOutputOptions(inputSelect.value, false);

  form.addEventListener("submit", (event) => event.preventDefault());
  inputSelect.addEventListener("change", () => {
    updateOutputOptions(inputSelect.value, true);
    render();
  });
  outputSelect.addEventListener("change", () => render());
  preferenceSelect.addEventListener("change", () => render());

  swapButton.addEventListener("click", () => {
    const prevInput = inputSelect.value;
    const prevOutput = outputSelect.value;
    inputSelect.value = prevOutput;
    updateOutputOptions(prevOutput, false);
    outputSelect.value = prevInput;
    render();
  });

  prefPills.addEventListener("click", (event) => {
    const button = event.target.closest("button[data-pref]");
    if (!button) return;
    preferenceSelect.value = button.dataset.pref;
    render();
  });

  presetsBar.addEventListener("click", (event) => {
    const chip = event.target.closest("button[data-from][data-to]");
    if (!chip) return;
    const { from, to } = chip.dataset;
    if (!knownMimes.has(from) || !knownMimes.has(to)) return;
    inputSelect.value = from;
    updateOutputOptions(from, false);
    outputSelect.value = to;
    render();
  });

  moreButton.addEventListener("click", () => {
    showAllRecipes = true;
    render(false);
  });

  render();
  try {
    await registerWebMCPTools(knownMimes);
  } catch (error) {
    console.warn("WebMCP tools were not registered:", error);
  }
} catch (error) {
  status.textContent = error instanceof Error ? error.message : String(error);
}
</script>

<div class="recipe-notes">
  <p>This finder lists non-repeating, profile-compatible pipelines through QIP's typed component catalog and ranks them for the selected tradeoff. KTX2 is grouped under working formats because QIP uses it primarily as an intermediate image representation between components.</p>
  <p>The catalog covers components whose input and output MIME types differ; it omits generic byte transforms and same-type tools such as validators, formatters, and image filters. The finder verifies MIME, encoding, and KTX2 pixel-profile compatibility; run <code>qip dry run</code> when you need full capacity and encoding diagnostics.</p>
  <p>A selected KTX2 input assumes QIP's canonical RGBA8 sRGB profile. When you need linear float or Display P3 data, choose a component path that declares that profile explicitly.</p>
</div>

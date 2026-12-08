<title>QIP: a new way to render</title>
<meta property="og:image" content="/_og/index.png?primary=A+new+way+to+render">

<style>
nav > a  {
    text-align: center;
    display: inline-block;
    margin-bottom: var(--paragraph-leading);
    padding: 0.5lh 1.5em;
    border: 1px solid currentColor;
    border-radius: 10000px;
    text-decoration: none;

    &:hover {
        background: rgba(255, 255, 255, 0.125);
    }
}

qip-edit source { display: none }

.browser-preview-demo {
    gap: 0.5lh;
}

.browser-preview-view {
    display: contents;
    gap: 0.5lh;
}

.browser-preview-output {
    display: block;
    padding: 0;
    overflow: auto;
}

.browser-preview-output pre {
    margin: 0;
    padding: 0.5rlh 1em;
    max-height: 8lh;
}

.browser-preview-output iframe {
    display: block;
    width: 100%;
    height: 100%;
    border: 0;
    background: white;
}

.qip-boundary-figure {
    margin: 1.25rlh 0;
    --diagram-surface: color-mix(in srgb, var(--text) 4%, var(--bg));
    --diagram-accent-bg: color-mix(in srgb, var(--link) 10%, var(--bg));
    --diagram-block: color-mix(in srgb, var(--link) 55%, #d94b4b);
}

.qip-boundary-figure svg {
    display: block;
    width: 100%;
    height: auto;
    margin: 0 auto;
    font-family: ui-monospace, monospace;
}

.qip-boundary-figure .qip-diagram-tall {
    display: none;
}

@media (max-width: 40em) {
    .qip-boundary-figure .qip-diagram-wide {
        display: none;
    }

    .qip-boundary-figure .qip-diagram-tall {
        display: block;
        max-width: 420px;
    }
}

.qip-boundary-figure .d-host-box {
    fill: var(--diagram-surface);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 5 4;
}

.qip-boundary-figure .d-wasm-box {
    fill: var(--diagram-surface);
    stroke: var(--link);
    stroke-width: 2;
}

.qip-boundary-figure .d-mem-box {
    fill: var(--bg);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
}

.qip-boundary-figure .d-buf-box {
    fill: var(--diagram-surface);
    stroke: var(--line);
    stroke-width: 1.25;
}

.qip-boundary-figure .d-render-box {
    fill: var(--diagram-accent-bg);
    stroke: var(--link);
    stroke-width: 1.5;
}

.qip-boundary-figure .d-io-box {
    fill: var(--diagram-surface);
    stroke: var(--link);
    stroke-width: 1.5;
}

.qip-boundary-figure .d-opt-box {
    fill: var(--bg);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
}

.qip-boundary-figure .d-wall {
    stroke: var(--diagram-block);
    stroke-width: 1.5;
    stroke-dasharray: 6 4;
}

.qip-boundary-figure .d-wall-stub {
    stroke: var(--diagram-block);
    stroke-width: 1.25;
    stroke-dasharray: 3 3;
    opacity: 0.75;
}

.qip-boundary-figure .d-wall-pill {
    fill: var(--bg);
    stroke: var(--diagram-block);
    stroke-width: 1.5;
}

.qip-boundary-figure .d-wall-text {
    fill: var(--diagram-block);
    font-size: 12px;
    font-weight: 700;
}

.qip-boundary-figure .d-flow {
    fill: none;
    stroke: var(--link);
    stroke-width: 2;
}

.qip-boundary-figure .d-flow-opt {
    fill: none;
    stroke: var(--muted);
    stroke-width: 1.5;
    stroke-dasharray: 4 3;
}

.qip-boundary-figure .d-title {
    fill: var(--text);
    font-size: 13.5px;
    font-weight: 700;
}

.qip-boundary-figure .d-label {
    fill: var(--text);
    font-size: 12.5px;
    font-weight: 700;
}

.qip-boundary-figure .d-accent {
    fill: var(--link);
    font-size: 11.5px;
    font-weight: 700;
}

.qip-boundary-figure .d-muted {
    fill: var(--muted);
    font-size: 11.5px;
}

.qip-boundary-figure .d-small {
    fill: var(--muted);
    font-size: 10.5px;
}

.qip-boundary-figure .d-step {
    fill: var(--link);
    font-size: 10.5px;
    font-weight: 700;
}

.qip-boundary-figure .d-badge {
    fill: var(--link);
}

.qip-boundary-figure .d-badge-num {
    fill: var(--bg);
    font-size: 10px;
    font-weight: 700;
}

.qip-boundary-figure .d-footer {
    fill: var(--muted);
    font-size: 11.5px;
}
.qip-pipeline-figure .d-brick-a {
    fill: var(--diagram-surface);
    stroke: var(--link);
    stroke-width: 1.5;
    stroke-linejoin: round;
}

.qip-pipeline-figure .d-brick-b {
    fill: var(--diagram-accent-bg);
    stroke: var(--link);
    stroke-width: 1.5;
    stroke-linejoin: round;
}

.qip-pipeline-figure .d-seam-pill {
    fill: var(--bg);
    stroke: var(--link);
    stroke-width: 1.5;
}

.qip-pipeline-figure .d-name {
    fill: var(--text);
    font-size: 10.5px;
    font-weight: 700;
}

.code-tabs-bar:not([hidden]) {
    display: flex;
    gap: 0.2rem;
    margin-bottom: 0.4rem;
}

.code-tabs-bar button {
    padding: 0.24rem 0.65rem;
    border: 1px solid transparent;
    border-radius: 5px;
    background: transparent;
    color: var(--muted);
    font: inherit;
    font-size: 0.85rem;
    cursor: pointer;
}

.code-tabs-bar button:hover {
    color: var(--text);
}

.code-tabs-bar button[aria-selected="true"] {
    border-color: var(--line);
    color: var(--link);
}

.code-tabs-panel > pre {
    margin-top: 0;
}
</style>

<h1><em>Quick Isolated Portable</em></h1>

QIP components are fast to create with coding agents and fast for users to run.

Users get small `.wasm` modules that load quickly. You get code small enough to review.

Render across browser, server, mobile, native, CLI, and CI. Same input, same output everywhere.

---

## Works on everyone’s machine

**WebAssembly components that render identically everywhere.**

Just like the web is `request -> response`, QIP components are `input -> output`, for any MIME type, not just HTML or JavaScript.

<figure class="qip-boundary-figure" id="component-boundary">
<svg class="qip-diagram-wide" viewBox="0 0 840 356" role="img" aria-labelledby="qip-boundary-title qip-boundary-desc">
<title id="qip-boundary-title">How a QIP component boundary works</title>
<desc id="qip-boundary-desc">The host owns files, network, clock, environment variables, secrets, and syscalls, separated from component.wasm by a zero-import barrier. The host writes explicit input bytes with a MIME type into linear memory, optionally sets numeric uniforms, calls render(input_size), and reads the returned output slice with a MIME type or receives a recoverable rejection. Execution is deterministic with bounded memory and zero runtime dependencies.</desc>
<defs>
<marker id="qip-arrow-accent" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="qip-arrow-muted" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-host-box" x="12" y="10" width="816" height="54" rx="8" />
<text class="d-label" x="420" y="32" text-anchor="middle">HOST <tspan class="d-muted" font-weight="400">· browser · server · CLI · native app · CI</tspan></text>
<text class="d-muted" x="420" y="51" text-anchor="middle">files · network · clock · env · secrets · syscalls</text>
<line class="d-wall-stub" x1="248" y1="64" x2="248" y2="85" />
<line class="d-wall-stub" x1="592" y1="64" x2="592" y2="85" />
<line class="d-wall" x1="200" y1="90" x2="640" y2="90" />
<path d="M244,86 L252,94 M252,86 L244,94 M588,86 L596,94 M596,86 L588,94" stroke="var(--diagram-block)" stroke-width="1.75" stroke-linecap="round" />
<rect class="d-wall-pill" x="280" y="77" width="280" height="26" rx="13" />
<text class="d-wall-text" x="420" y="94" text-anchor="middle">zero imports with zero host access</text>
<rect class="d-io-box" x="12" y="159" width="144" height="76" rx="7" />
<text class="d-label" x="84" y="182" text-anchor="middle">input bytes</text>
<text class="d-accent" x="84" y="201" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="84" y="220" text-anchor="middle">text/markdown, svg</text>
<rect class="d-opt-box" x="12" y="247" width="144" height="52" rx="7" />
<text class="d-label" x="84" y="269" text-anchor="middle">uniforms</text>
<text class="d-small" x="84" y="287" text-anchor="middle">optional settings</text>
<rect class="d-wasm-box" x="200" y="114" width="440" height="202" rx="10" />
<text class="d-title" x="216" y="136">component.wasm</text>
<text class="d-small" x="624" y="136" text-anchor="end">isolated sandbox</text>
<rect class="d-mem-box" x="216" y="148" width="408" height="86" rx="7" />
<text class="d-small" x="228" y="165">linear memory</text>
<text class="d-small" x="612" y="165" text-anchor="end">fixed byte cap</text>
<rect class="d-buf-box" x="228" y="174" width="166" height="46" rx="5" />
<text class="d-label" x="311" y="194" text-anchor="middle">input buffer</text>
<text class="d-small" x="311" y="211" text-anchor="middle">input_ptr · cap</text>
<rect class="d-buf-box" x="446" y="174" width="166" height="46" rx="5" />
<text class="d-label" x="529" y="194" text-anchor="middle">output buffer</text>
<text class="d-small" x="529" y="211" text-anchor="middle">ptr, size · cap</text>
<rect class="d-render-box" x="266" y="247" width="308" height="52" rx="7" />
<text class="d-label" x="420" y="269" text-anchor="middle">render(input_size)</text>
<circle class="d-badge" cx="334" cy="265" r="7.5" /><text class="d-badge-num" x="334" y="268.5" text-anchor="middle">2</text>
<text class="d-small" x="420" y="287" text-anchor="middle">pure code · loops · SIMD · scratch</text>
<line class="d-flow" x1="326" y1="220" x2="326" y2="245" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="514" y1="247" x2="514" y2="222" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="156" y1="197" x2="226" y2="197" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="178" y="189" text-anchor="middle">write</text>
<circle class="d-badge" cx="178" cy="170" r="7.5" /><text class="d-badge-num" x="178" y="173.5" text-anchor="middle">1</text>
<line class="d-flow-opt" x1="156" y1="273" x2="264" y2="273" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="178" y="265" text-anchor="middle">set</text>
<line class="d-flow" x1="612" y1="197" x2="682" y2="197" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="662" y="189" text-anchor="middle">read</text>
<circle class="d-badge" cx="662" cy="170" r="7.5" /><text class="d-badge-num" x="662" y="173.5" text-anchor="middle">4</text>
<line class="d-flow-opt" x1="574" y1="273" x2="682" y2="273" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="662" y="265" text-anchor="middle">reject</text>
<circle class="d-badge" cx="662" cy="246" r="7.5" /><text class="d-badge-num" x="662" y="249.5" text-anchor="middle">3</text>
<rect class="d-io-box" x="684" y="159" width="144" height="76" rx="7" />
<text class="d-label" x="756" y="182" text-anchor="middle">output bytes</text>
<text class="d-accent" x="756" y="201" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="756" y="220" text-anchor="middle">text/html, ktx2</text>
<rect class="d-opt-box" x="684" y="247" width="144" height="52" rx="7" />
<text class="d-label" x="756" y="269" text-anchor="middle">or rejection</text>
<text class="d-small" x="756" y="287" text-anchor="middle">invalid input</text>
<text class="d-footer" x="420" y="342" text-anchor="middle">deterministic (same input → same output) · bounded memory · zero dependencies</text>
</svg>
<svg class="qip-diagram-tall" viewBox="0 0 360 568" role="img" aria-labelledby="qip-boundary-title-m qip-boundary-desc-m">
<title id="qip-boundary-title-m">How a QIP component boundary works</title>
<desc id="qip-boundary-desc-m">The host owns files, network, clock, environment variables, secrets, and syscalls, separated from component.wasm by a zero-import barrier. The host writes explicit input bytes with a MIME type into linear memory, optionally sets numeric uniforms, calls render(input_size), and reads the returned output slice with a MIME type or receives a recoverable rejection. Execution is deterministic with bounded memory and zero runtime dependencies.</desc>
<defs>
<marker id="qip-m-arrow-accent" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="qip-m-arrow-muted" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-host-box" x="6" y="8" width="348" height="52" rx="8" />
<text class="d-label" x="180" y="29" text-anchor="middle">HOST <tspan class="d-small" font-weight="400">· browser · server · CLI · native</tspan></text>
<text class="d-small" x="180" y="48" text-anchor="middle">files · network · clock · env · secrets · syscalls</text>
<line class="d-wall-stub" x1="36" y1="60" x2="36" y2="79" />
<line class="d-wall-stub" x1="324" y1="60" x2="324" y2="79" />
<line class="d-wall" x1="12" y1="84" x2="348" y2="84" />
<path d="M32,80 L40,88 M40,80 L32,88 M320,80 L328,88 M328,80 L320,88" stroke="var(--diagram-block)" stroke-width="1.75" stroke-linecap="round" />
<rect class="d-wall-pill" x="46" y="71" width="268" height="26" rx="13" />
<text class="d-wall-text" x="180" y="88" text-anchor="middle">zero imports with zero host access</text>
<rect class="d-io-box" x="6" y="110" width="204" height="62" rx="7" />
<text class="d-label" x="108" y="130" text-anchor="middle">input bytes</text>
<text class="d-accent" x="108" y="147" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="108" y="163" text-anchor="middle">text/markdown, svg</text>
<rect class="d-opt-box" x="220" y="110" width="134" height="62" rx="7" />
<text class="d-label" x="287" y="136" text-anchor="middle">uniforms</text>
<text class="d-small" x="287" y="154" text-anchor="middle">optional settings</text>
<rect class="d-wasm-box" x="6" y="198" width="348" height="236" rx="10" />
<text class="d-title" x="180" y="218" text-anchor="middle">component.wasm</text>
<rect class="d-mem-box" x="18" y="230" width="166" height="192" rx="7" />
<rect class="d-buf-box" x="28" y="242" width="146" height="54" rx="5" />
<text class="d-label" x="101" y="265" text-anchor="middle">input buffer</text>
<text class="d-small" x="101" y="282" text-anchor="middle">input_ptr · cap</text>
<text class="d-small" x="101" y="322" text-anchor="middle">linear memory</text>
<text class="d-small" x="101" y="338" text-anchor="middle">fixed byte cap</text>
<rect class="d-buf-box" x="28" y="356" width="146" height="54" rx="5" />
<text class="d-label" x="101" y="379" text-anchor="middle">output buffer</text>
<text class="d-small" x="101" y="396" text-anchor="middle">ptr, size · cap</text>
<rect class="d-render-box" x="208" y="260" width="134" height="134" rx="7" />
<text class="d-label" x="275" y="308" text-anchor="middle">render()</text>
<circle class="d-badge" cx="275" cy="283" r="7.5" /><text class="d-badge-num" x="275" y="286.5" text-anchor="middle">2</text>
<text class="d-small" x="275" y="328" text-anchor="middle">pure code</text>
<text class="d-small" x="275" y="344" text-anchor="middle">loops · SIMD</text>
<text class="d-small" x="275" y="360" text-anchor="middle">scratch</text>
<line class="d-flow" x1="101" y1="172" x2="101" y2="240" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="117" cy="185" r="7.5" /><text class="d-badge-num" x="117" y="188.5" text-anchor="middle">1</text>
<text class="d-step" x="129" y="189">write</text>
<line class="d-flow-opt" x1="275" y1="172" x2="275" y2="258" marker-end="url(#qip-m-arrow-muted)" />
<text class="d-small" x="283" y="189">set</text>
<line class="d-flow" x1="174" y1="278" x2="206" y2="278" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="208" y1="376" x2="176" y2="376" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="101" y1="410" x2="101" y2="458" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="117" cy="446" r="7.5" /><text class="d-badge-num" x="117" y="449.5" text-anchor="middle">4</text>
<text class="d-step" x="129" y="450">read</text>
<line class="d-flow-opt" x1="275" y1="394" x2="275" y2="458" marker-end="url(#qip-m-arrow-muted)" />
<circle class="d-badge" cx="291" cy="446" r="7.5" /><text class="d-badge-num" x="291" y="449.5" text-anchor="middle">3</text>
<text class="d-small" x="303" y="450">reject</text>
<rect class="d-io-box" x="6" y="460" width="204" height="62" rx="7" />
<text class="d-label" x="108" y="480" text-anchor="middle">output bytes</text>
<text class="d-accent" x="108" y="497" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="108" y="513" text-anchor="middle">text/html, ktx2</text>
<rect class="d-opt-box" x="220" y="460" width="134" height="62" rx="7" />
<text class="d-label" x="287" y="486" text-anchor="middle">or rejection</text>
<text class="d-small" x="287" y="504" text-anchor="middle">invalid input</text>
<text class="d-footer" x="180" y="544" text-anchor="middle">deterministic (same input → same output)</text>
<text class="d-footer" x="180" y="560" text-anchor="middle">bounded memory · zero dependencies</text>
</svg>
</figure>

No SDK required: the ABI is light enough to call by hand. Load the `.wasm` directly, then follow the numbered steps from the diagram: write your input into its memory, call `render`, check for a rejection, and read the output back.

<div class="code-tabs" id="no-sdk-snippet">
<div class="code-tabs-bar" role="tablist" aria-label="Language" hidden>
<button type="button" role="tab" id="no-sdk-tab-js" aria-controls="no-sdk-panel-js" aria-selected="true">JavaScript</button>
<button type="button" role="tab" id="no-sdk-tab-python" aria-controls="no-sdk-panel-python" aria-selected="false" tabindex="-1">Python</button>
</div>
<div class="code-tabs-panel" role="tabpanel" id="no-sdk-panel-js" aria-labelledby="no-sdk-tab-js">

```js
import {
  memory,
  input_ptr,
  input_utf8_cap,
  render,
} from "/text/markdown/gfm-commonmark.0.31.2.wasm";

export function markdownToHTML(markdown) {
  // ① write: input bytes → input buffer (input_ptr · cap)
  const input = new Uint8Array(memory.buffer, input_ptr(), input_utf8_cap());
  const { read, written } = new TextEncoder().encodeInto(markdown, input);
  if (read !== markdown.length) throw new RangeError("Markdown too large");

  // ② render(input_size)
  const result = BigInt.asUintN(64, render(written));

  // ③ reject: the top bit flags invalid input
  if (result >> 63n) throw new Error("rejected input");

  // ④ read: output buffer (ptr, size) → output bytes
  const ptr = Number((result >> 32n) & 0x7fff_ffffn);
  const size = Number(result & 0xffff_ffffn);
  return new TextDecoder().decode(new Uint8Array(memory.buffer, ptr, size));
}

markdownToHTML("# No SDK _required_");
// <h1>No SDK <em>required</em></h1>
```

</div>
<div class="code-tabs-panel" role="tabpanel" id="no-sdk-panel-python" aria-labelledby="no-sdk-tab-python">

```python
from wasmtime import Instance, Module, Store

store = Store()
module = Module.from_file(store.engine, "gfm-commonmark.0.31.2.wasm")
exports = Instance(store, module, []).exports(store)
memory, input_ptr, input_utf8_cap, render = (
    exports[name] for name in ("memory", "input_ptr", "input_utf8_cap", "render")
)


def markdown_to_html(markdown: str) -> str:
    # ① write: input bytes → input buffer (input_ptr · cap)
    source = markdown.encode()
    if len(source) > input_utf8_cap(store):
        raise ValueError("Markdown too large")
    memory.write(store, source, input_ptr(store))

    # ② render(input_size)
    result = render(store, len(source)) & 0xFFFF_FFFF_FFFF_FFFF

    # ③ reject: the top bit flags invalid input
    if result >> 63:
        raise ValueError("rejected input")

    # ④ read: output buffer (ptr, size) → output bytes
    ptr = (result >> 32) & 0x7FFF_FFFF
    size = result & 0xFFFF_FFFF
    return memory.read(store, ptr, ptr + size).decode()


markdown_to_html("# No SDK _required_")
# <h1>No SDK <em>required</em></h1>
```

</div>
</div>

<script type="module">
const root = document.getElementById("no-sdk-snippet");
const bar = root.querySelector(".code-tabs-bar");
const tabs = [...bar.querySelectorAll('[role="tab"]')];
function select(tab, focus = false) {
  for (const other of tabs) {
    const selected = other === tab;
    other.setAttribute("aria-selected", String(selected));
    other.tabIndex = selected ? 0 : -1;
    document.getElementById(other.getAttribute("aria-controls")).hidden = !selected;
  }
  if (focus) tab.focus();
}
bar.addEventListener("click", (event) => {
  const tab = event.target.closest('[role="tab"]');
  if (tab) select(tab);
});
bar.addEventListener("keydown", (event) => {
  const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key];
  if (!step) return;
  const index = tabs.indexOf(document.activeElement);
  select(tabs[(index + step + tabs.length) % tabs.length], true);
  event.preventDefault();
});
bar.hidden = false;
select(tabs[0]);
</script>

That function is the whole integration: four exports, no generated glue, no QIP SDK, and nothing for the module to import. Browsers and Node have a WebAssembly runtime built in; Python only needs [Wasmtime](https://github.com/bytecodealliance/wasmtime-py). See [Running QIP in JavaScript](/docs/running-in-javascript) or [Python](/docs/running-in-python) for more, or the same few lines in [Go](/docs/running-in-go), [Swift](/docs/running-in-swift), [Java](/docs/running-in-java), [.NET](/docs/running-in-dotnet), and [Ruby](/docs/running-in-ruby).

Your components can render Markdown into HTML, URLs into QR codes, SVG into bitmap images, SQLite databases into CSV, or WARC archives into deployable websites. Missing something? Prompt a small component and add it to your collection.

```bash
echo "# A Markdown renderer that works _identically_ on any platform" \
| npx qipdo qip.dev text/markdown/gfm-commonmark.0.31.2.wasm
# <h1>A Markdown renderer that works <em>identically</em> on any platform</h1>
```

You can render the same QIP components in the browser:

<form class="browser-preview-demo" aria-label="Markdown to HTML">
    <qip-edit>
        <source src="/text/markdown/gfm-commonmark.0.31.2.wasm" type="application/wasm" />
        <source src="/text/html/html-code-syntax-highlight-tsx.wasm" type="application/wasm" />
        <source src="/text/html/html-add-highlight-stylesheet-night-owl.wasm" type="application/wasm" />
        <label class="browser-preview-view">
            <strong>Markdown input</strong>
            <textarea name="input" rows="5"># Markdown with highlighted code&#10;```tsx&#10;const pi: number = 3.14;&#10;```</textarea>
        </label>
        <section class="browser-preview-view" aria-labelledby="home-html-preview-heading">
            <strong id="home-html-preview-heading">HTML output</strong>
            <output name="output" class="browser-preview-output">
                <iframe title="Rendered HTML preview" sandbox></iframe>
            </output>
        </section>
    </qip-edit>
</form>

Use the `<qip-edit>` custom element to render a series of QIP components with user `<input>`.

<pre><code class="language-html">&lt;form aria-label=&quot;Markdown to HTML&quot;&gt;
    &lt;qip-edit&gt;
        &lt;source src=&quot;/text/markdown/gfm-commonmark.0.31.2.wasm&quot; type=&quot;application/wasm&quot; /&gt;
        &lt;source src=&quot;/text/html/html-code-syntax-highlight-tsx.wasm&quot; type=&quot;application/wasm&quot; /&gt;
        &lt;textarea name=&quot;input&quot; rows=&quot;5&quot;&gt;# Markdown with highlighted code
```tsx
const pi: number = 3.14;
```&lt;/textarea&gt;
        &lt;output name=&quot;output&quot;&gt;&lt;iframe title=&quot;Rendered HTML preview&quot; sandbox&gt;&lt;/iframe&gt;&lt;/output&gt;
    &lt;/qip-edit&gt;
&lt;/form&gt;
</code></pre>

Browse the [text](/text), [image](/image), [audio](/audio), [TUI](/tui), and [GUI](/gui) component collections.

## NoGPU `<canvas>` components

QIP GUI Components receive keyboard and pointer events and render pixels.

They are pure WebAssembly, with no WebGL or WebGPU required. The same pixels come out in every browser, in CI and on a server, so snapshot tests are exact and server rendering runs on cheap CPUs.

Use `<qip-play>` to render them in the browser, or use our SDK to render them in Swift.

<div style="display:flex;flex-wrap:wrap;gap:24px;align-items:flex-start">
  <qip-play canvas-width="100%" canvas-height="auto" touch-action="pan-y" style="flex:0 1 285px;min-width:0;cursor:grab">
    <source class="home-chronograph-source" src="/gui/chronograph.wasm" type="application/wasm" data-uniform-current_seconds="0" data-uniform-hdr="0" />
  </qip-play>
  <qip-play canvas-width="100%" canvas-height="auto" touch-action="pan-y" style="flex:0 1 285px;min-width:0;cursor:grab">
    <source class="home-chronograph-source" src="/gui/chronograph.wasm" type="application/wasm" data-uniform-current_seconds="0" data-uniform-hdr="1" />
  </qip-play>
</div>

<script type="module">
const currentSeconds = String((Date.now() / 1000) % 60);
for (const source of document.querySelectorAll(".home-chronograph-source")) {
  source.setAttribute("data-uniform-current_seconds", currentSeconds);
}
</script>

Both watches are the same component. The one on the right sets one uniform, `hdr=1`, and returns linear Display P3 float pixels instead of 8-bit sRGB. On an HDR display, in a browser with float canvases, its lume and highlights glow up to eight times brighter than white. Elsewhere they clip to the display's range.

SVG and CSS colours can reach Display P3, but they stop at white. A component that returns pixels can go past it.

---

A component can also keep state between frames. This port of the Mac OS X
Flurry screensaver keeps 3,600 smoke particles and its last frame in memory.
Every 20 ms it fades the previous frame and draws the new smoke on top, as the
original OpenGL version does.

<qip-play canvas-width="min(928px, 100%)" canvas-height="auto">
  <source src="/gui/flurry.wasm" type="application/wasm" />
</qip-play>

See [`/flurry`](/flurry) for how it works, and a stateless WGSL version that
runs on both WebGPU and WebAssembly.

---

<qip-play canvas-width="820px" canvas-height="auto">
  <source src="/gui/openai-anthropic-arr.wasm" type="application/wasm" />
</qip-play>

---

See [`/play`](/play) for more interactive examples, or [`/charts`](/charts) for chart-focused components.

## QIP cuts out moving parts on purpose

Today we grant every line of code the world. Most software is built with layers of frameworks, packages, platforms, and operating-system features. It means even a tiny calculation assumes availability of installed packages, environment variables, filesystem layout, network services, locale, clocks, and the exact setup of the machine around it.

Containers can precisely package that environment. This is useful for full applications, but for a text/image transformation, validator, calculation, or small interactive tool, it is often more machinery than the work requires. Our defaults expand the security boundary that every line of code gets and now AI coding raises the stakes.

QIP uses a narrower boundary: explicit input, output, memory, and zero host access. That makes small components easier to create, test, and review — including code written by coding agents.

QIP has no WASI, no WebAssembly Component Model, no streaming I/O, no network protocols, no file I/O, no `async`/`await`, and no ambient operating-system APIs. A component is a plain **Core WebAssembly** module that the host calls synchronously over bounded byte buffers.

Your existing application keeps ownership of databases, auth, network requests, files, concurrency, and native UI. You embed QIP components inside that application where a narrow, explicit byte boundary helps:

- **Quarantine without container overhead:** zero host imports shrink the blast radius to the input bytes and a fixed memory cap, with no Docker daemon or VM. That lets you run untrusted input or agent-generated code without giving it access to secrets, files, or sockets.
- **Same bytes everywhere:** with no ambient clock, locale, filesystem, or host library inside the module, one `.wasm` binary returns identical bytes in browsers, Node, Go, Rust, Swift, Python, Java, .NET, Ruby, CLI, and CI.
- **Static checks before execution:** small, import-free Core WebAssembly can be inspected before a host runs it—checking core validity, strict instruction profiles, non-trapping divides, provably bounded loops, and memory-only state.
- **Zero dependency bitrot:** a compiled `.wasm` carries no runtime packages and keeps producing the same output years later without framework or OS upgrades.

**When not to use QIP:** keep code in normal host code when it needs streaming I/O, sockets or network protocols, direct file I/O, live database queries, `async`/`await` concurrency, unbounded datasets, secrets, or native OS frameworks.

## Portable pipelines of purity

You can pipe one component into another step-by-step like a recipe. A component's output bytes become the next component's input bytes, so components snap together wherever one's output MIME type is the next one's input MIME type.

<figure class="qip-boundary-figure qip-pipeline-figure" id="pipeline-bricks">
<svg class="qip-diagram-wide" viewBox="0 0 840 196" role="img" aria-labelledby="qip-pipeline-title qip-pipeline-desc">
<title id="qip-pipeline-title">Four components snapped together into one pipeline</title>
<desc id="qip-pipeline-desc">Four components drawn as interlocking bricks. gfm-commonmark takes text/markdown and returns text/html, html-to-svg-inter-paths takes text/html and returns image/svg+xml, svg-rasterize-to-ktx2-r8g8b8a8-srgb takes image/svg+xml and returns image/ktx2, and ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png takes image/ktx2 and returns image/png. Each brick's output studs fit the next brick's input sockets, labelled with the MIME type they share.</desc>
<defs>
<path id="qip-brick-wide" d="M0,0 H175 V24 h12 v16 h-12 V52 h12 v16 h-12 V80 H0 V68 h12 v-16 h-12 V40 h12 v-16 h-12 Z" />
</defs>
<use href="#qip-brick-wide" x="595" y="70" class="d-brick-b" />
<use href="#qip-brick-wide" x="420" y="70" class="d-brick-a" />
<use href="#qip-brick-wide" x="245" y="70" class="d-brick-b" />
<use href="#qip-brick-wide" x="70" y="70" class="d-brick-a" />
<circle class="d-badge" cx="164" cy="96" r="7.5" /><text class="d-badge-num" x="164" y="99.5" text-anchor="middle">1</text>
<text class="d-name" x="164" y="128" text-anchor="middle">gfm-commonmark</text>
<circle class="d-badge" cx="339" cy="96" r="7.5" /><text class="d-badge-num" x="339" y="99.5" text-anchor="middle">2</text>
<text class="d-name" x="339" y="128" text-anchor="middle">html-to-svg-inter-paths</text>
<circle class="d-badge" cx="514" cy="96" r="7.5" /><text class="d-badge-num" x="514" y="99.5" text-anchor="middle">3</text>
<text class="d-name" x="514" y="121" text-anchor="middle">svg-rasterize-to-</text>
<text class="d-name" x="514" y="135" text-anchor="middle">ktx2-r8g8b8a8-srgb</text>
<circle class="d-badge" cx="689" cy="96" r="7.5" /><text class="d-badge-num" x="689" y="99.5" text-anchor="middle">4</text>
<text class="d-name" x="689" y="121" text-anchor="middle">ktx2-r8g8b8a8-or-</text>
<text class="d-name" x="689" y="135" text-anchor="middle">b8g8r8a8-srgb-to-png</text>
<text class="d-small" x="70" y="48" text-anchor="middle">input</text>
<rect class="d-seam-pill" x="12" y="59" width="116" height="22" rx="11" />
<text class="d-accent" x="70" y="74" text-anchor="middle">text/markdown</text>
<text class="d-small" x="245" y="48" text-anchor="middle">output = next input</text>
<rect class="d-seam-pill" x="187" y="59" width="116" height="22" rx="11" />
<text class="d-accent" x="245" y="74" text-anchor="middle">text/html</text>
<text class="d-small" x="420" y="48" text-anchor="middle">output = next input</text>
<rect class="d-seam-pill" x="362" y="59" width="116" height="22" rx="11" />
<text class="d-accent" x="420" y="74" text-anchor="middle">image/svg+xml</text>
<text class="d-small" x="595" y="48" text-anchor="middle">output = next input</text>
<rect class="d-seam-pill" x="537" y="59" width="116" height="22" rx="11" />
<text class="d-accent" x="595" y="74" text-anchor="middle">image/ktx2</text>
<text class="d-small" x="770" y="48" text-anchor="middle">output</text>
<rect class="d-seam-pill" x="712" y="59" width="116" height="22" rx="11" />
<text class="d-accent" x="770" y="74" text-anchor="middle">image/png</text>
<text class="d-footer" x="420" y="182" text-anchor="middle">every seam is plain bytes + a MIME type · swap any brick for another with the same ends</text>
</svg>
<svg class="qip-diagram-tall" viewBox="0 0 360 374" role="img" aria-labelledby="qip-pipeline-title-m qip-pipeline-desc-m">
<title id="qip-pipeline-title-m">Four components snapped together into one pipeline</title>
<desc id="qip-pipeline-desc-m">Four components drawn as interlocking bricks. gfm-commonmark takes text/markdown and returns text/html, html-to-svg-inter-paths takes text/html and returns image/svg+xml, svg-rasterize-to-ktx2-r8g8b8a8-srgb takes image/svg+xml and returns image/ktx2, and ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png takes image/ktx2 and returns image/png. Each brick's output studs fit the next brick's input sockets, labelled with the MIME type they share.</desc>
<defs>
<path id="qip-brick-tall" d="M0,0 H30 v12 h24 v-12 H246 v12 h24 v-12 H300 V70 H270 v12 h-24 v-12 H54 v12 h-24 v-12 H0 Z" />
</defs>
<use href="#qip-brick-tall" x="30" y="232" class="d-brick-b" />
<use href="#qip-brick-tall" x="30" y="162" class="d-brick-a" />
<use href="#qip-brick-tall" x="30" y="92" class="d-brick-b" />
<use href="#qip-brick-tall" x="30" y="22" class="d-brick-a" />
<circle class="d-badge" cx="180" cy="49" r="7.5" /><text class="d-badge-num" x="180" y="52.5" text-anchor="middle">1</text>
<text class="d-name" x="180" y="74" text-anchor="middle">gfm-commonmark</text>
<circle class="d-badge" cx="180" cy="119" r="7.5" /><text class="d-badge-num" x="180" y="122.5" text-anchor="middle">2</text>
<text class="d-name" x="180" y="144" text-anchor="middle">html-to-svg-inter-paths</text>
<circle class="d-badge" cx="180" cy="189" r="7.5" /><text class="d-badge-num" x="180" y="192.5" text-anchor="middle">3</text>
<text class="d-name" x="180" y="214" text-anchor="middle">svg-rasterize-to-ktx2-r8g8b8a8-srgb</text>
<circle class="d-badge" cx="180" cy="259" r="7.5" /><text class="d-badge-num" x="180" y="262.5" text-anchor="middle">4</text>
<text class="d-name" x="180" y="284" text-anchor="middle">ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png</text>
<rect class="d-seam-pill" x="122" y="11" width="116" height="22" rx="11" />
<text class="d-accent" x="180" y="26" text-anchor="middle">text/markdown</text>
<rect class="d-seam-pill" x="122" y="81" width="116" height="22" rx="11" />
<text class="d-accent" x="180" y="96" text-anchor="middle">text/html</text>
<rect class="d-seam-pill" x="122" y="151" width="116" height="22" rx="11" />
<text class="d-accent" x="180" y="166" text-anchor="middle">image/svg+xml</text>
<rect class="d-seam-pill" x="122" y="221" width="116" height="22" rx="11" />
<text class="d-accent" x="180" y="236" text-anchor="middle">image/ktx2</text>
<rect class="d-seam-pill" x="122" y="291" width="116" height="22" rx="11" />
<text class="d-accent" x="180" y="306" text-anchor="middle">image/png</text>
<text class="d-footer" x="180" y="346" text-anchor="middle">each output is the next input</text>
<text class="d-footer" x="180" y="362" text-anchor="middle">plain bytes + a MIME type at every seam</text>
</svg>
</figure>

Here is that recipe as one command. Four components take Markdown to HTML, lay the HTML out as SVG, rasterize the SVG to pixels, and encode the pixels as a PNG:

```bash
printf '%s\n' \
  '# Portable pipelines' \
  '' \
  'One recipe with four components:' \
  '' \
  '- Markdown to HTML' \
  '- HTML to SVG' \
  '- SVG to pixels' \
  '- pixels to PNG' \
| npx qipdo qip.dev -o pipeline.png \
  text/markdown/gfm-commonmark.0.31.2.wasm \
  text/html/html-to-svg-inter-paths.wasm \
  image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm \
  image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm

# pipeline.png: a 390×844 PNG of the rendered page
```

Every brick is replaceable. Stop after the second one and you have an SVG. Swap the last one for `image/ktx2/ktx2-r8g8b8a8-srgb-to-kitty.wasm` and the page draws in your terminal instead.

Make a recipe you like? It will work identically on mobile, in a browser, in your CI pipeline, or on Windows. You can be confident if it works here, it works there.

## The website router without bitrot

Markdown… Recipes… We can compose this into a static website generator. Each file gets rendered by a recipe of QIP components based on its MIME type. These become the HTTP response bodies.

Every component is replaceable. Don’t like the Markdown renderer? Swap it out.

And every page route becomes combined into a `.warc` Web Archive. This allows you to do site-wide transforms. Need a plugin to generate OG images? Vibe-code one.

First, create a folder of Markdown and images files and use `qip router` to render a website:

```txt
site/
  index.md
  about.md
  docs/index.md
  docs/install.md
  _recipes/text/markdown/10-commonmark.0.31.2.wasm
```

```bash
# Run a dev server on port 4114
qip router dev -C ./site -p 4114

# Make a HEAD request to the /about page
qip router head -C ./site /about

# Make a GET request to the /about page
# This works even with no dev server running, letting your coding agent test things
qip router get -C ./site /about

# Copy a component to syntax highlight bash code
cp html-code-syntax-highlight-bash.wasm ./site/_recipes/text/markdown/20-html-code-syntax-highlight-bash.wasm

# Generate an archive of the entire site with view source enabled to share your components
qip router warc -C ./site --view-source
```

The same components that you use to render the static site can run in the browser via JavaScript. There’s no such thing as a “server component” or “client component”: they are the same component.

Because components are self-contained, maintenance becomes a breeze. Don't worry about needing to update your dependencies every few months so your site still builds. Your site is content plus some `.wasm` files and a little bit of glue to connect the two. Bitrot be gone!

## Tools without the trackers

Ever need to generate a favicon or decode base64 and find yourself on a site with more ad banners than inputs? Browse the [local-first QIP tools](/tools) to run open-source utilities in your browser or download each `.wasm` to run locally.

- [Markdown to HTML](/markdown-to-html)
- [QR code](/image/qr)
- [Mermaid renderer](/mermaid)
- [Base64 encoder and decoder](/base64)
- [Currency formatter](/currency)
- [Unicode transforms](/unicode)
- [JSON prettifier](/json-prettify)
- [CSS minifier](/css-minifier)

Want another? Request me to make one.

## Tests that outlive implementations

Because a QIP component only exchanges bytes and MIME types, its tests do not need to share a language, framework, or codebase with the implementation.

A Compliance oracle (`*.comply.wasm`) packages an executable specification as WebAssembly. Run one oracle against implementations in WAT, C, Odin, Zig, or Rust, and swap `.wasm` binaries whenever a faster or smaller build passes every case:

```bash
npx qipok \
  text/base64-decode-simd.wasm \
  text/base64-decode-c-simd.wasm \
  text/base64-decode-odin-simd.wasm \
  text/base64-decode-zig-simd.wasm \
  --suite compliance/base64-decode.comply.wasm
```

You can also pipe a component's `.wasm` bytes through static bytecode checkers before any host runs it—verifying its instruction profile, loop bounds, non-trapping divides, and memory-only state:

```bash
curl -s https://qip.dev/text/base64-decode-simd.wasm \
| npx qipdo qip.dev -o /dev/null \
  application/wasm/wasm-strict-profile.wasm \
  application/wasm/wasm-bounded-loops.wasm \
  application/wasm/wasm-nontrapping-divides.wasm \
  application/wasm/wasm-memory-resumable.wasm
```

The specification and static checks stay fixed while implementations—written by hand or generated by a coding agent—compete on speed, memory, and binary size. Read [Compliance oracles](/docs/comply) and [Hard Limits](/docs/hard-limits) for how these checks work.

## FAQ

### What motivated a new component ABI?

I found existing uses of WebAssembly verbose or tied to specific hosts. For example, WASI is very large and still as of late 2026, isn’t stable, which makes it difficult to build upon. It also imports a lot of context from its environment which breaks a key goal of QIP, which is determinism. Another goal is platform-agnosticism, and I saw solutions like Emscripten were coupled to a JavaScript host which meant that JavaScript would have to be run on the server or on native, whereas I wanted to be able to choose the host runtime technology. Through this process of designing and evolving the ABI was to keep it small, this lets a range of language implement it, it makes the boilerplate required small, and its small surface area is hopefully easy to support long term.

### How is QIP different from WASI?

WASI and the WebAssembly Component Model help WebAssembly programs behave like portable OS or server processes with file descriptors, streams, sockets, environment variables, clocks, and `async`/`await`. QIP deliberately omits all of that. A QIP component is plain Core WebAssembly that runs synchronously over bounded byte buffers supplied by the host: it cannot access the filesystem, network protocols, streams, environment, clock, or secrets.

That smaller contract lets components run identically in browsers, mobile apps, servers, CI, and native hosts with minimal host glue. It also keeps the attack surface narrow and lets hosts verify a module's bytecode statically before running it.

### How is QIP different from React?

React has become the default choice for making web apps and many native apps. Adopting React usually means adopting JavaScript full-stack. QIP is platform- and language-agnostic: you can write QIP components in any language that compiles to Core WebAssembly and run them in any modern host. Because QIP components are plain WebAssembly, they embed cleanly inside React apps—see [Adopting QIP in React](/docs/adopting-qip-in-react).

### How is QIP different from Flutter?

Flutter follows the write-once, run-anywhere philosophy. QIP is also write-once, run-anywhere but is designed to be embedded inside existing apps. You don’t have to port your entire app to QIP and WebAssembly.

This means you can make the most of native tooling and frameworks with proper UI controls and tight integration with the target platform. And then you sprinkle in QIP components where they make sense for their cross-platform or security benefit.

Flutter helps you write one app for many platforms. QIP helps you write one component for many apps.

## Learn more

- [Why QIP](/docs)
- [Adopting QIP in React](/docs/adopting-qip-in-react)
- [How QIP Works](/docs/how-it-works)
- [QIP Component Contract](/docs/component-contract)
- [Router Specification](/docs/router-spec)

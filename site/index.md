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
    container-type: inline-size;
    --diagram-surface: color-mix(in srgb, var(--text) 4%, var(--bg));
    --diagram-host-bg: #fff;
    --diagram-wasm-bg: #fff;
    --diagram-accent-bg: color-mix(in srgb, var(--link) 10%, var(--bg));
    --diagram-render-bg: color-mix(in srgb, var(--link) 26%, var(--bg));
    --diagram-block: color-mix(in srgb, var(--link) 30%, #d94b4b);
    --diagram-wall: #b3269e;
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

@container (max-width: 839px) {
    .qip-boundary-figure .qip-diagram-wide {
        display: none;
    }

    .qip-boundary-figure .qip-diagram-tall {
        display: block;
        max-width: 360px;
    }
}

.qip-boundary-figure .d-host-box {
    fill: var(--diagram-host-bg);
    stroke: var(--line);
    stroke-width: 1.5;
}

.qip-boundary-figure .d-sys-box {
    fill: var(--diagram-surface);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
}

.qip-boundary-figure .d-wasm-box {
    fill: var(--diagram-wasm-bg);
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
    fill: var(--diagram-render-bg);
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

.qip-boundary-figure .d-wall-band {
    fill: var(--diagram-wall);
}

.qip-boundary-figure .d-wall-x {
    fill: none;
    stroke: #fff;
    stroke-width: 2;
    stroke-linecap: round;
}

.qip-boundary-figure .d-wall-text {
    fill: #fff;
    font-size: 16px;
    font-weight: 700;
    letter-spacing: 0.02em;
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
    font-size: 18px;
    font-weight: 700;
}

.qip-boundary-figure .d-label {
    fill: var(--text);
    font-size: 16px;
    font-weight: 700;
}

.qip-boundary-figure .d-accent {
    fill: var(--link);
    font-size: 16px;
    font-weight: 700;
}

.qip-boundary-figure .d-muted {
    fill: var(--muted);
    font-size: 16px;
}

.qip-boundary-figure .d-small {
    fill: var(--muted);
    font-size: 16px;
}

.qip-boundary-figure .d-step {
    fill: var(--link);
    font-size: 16px;
    font-weight: 700;
}

.qip-boundary-figure .d-badge {
    fill: var(--link);
}

.qip-boundary-figure .d-badge-num {
    fill: var(--bg);
    font-size: 16px;
    font-weight: 700;
}

.qip-boundary-figure .d-footer {
    fill: var(--muted);
    font-size: 16px;
}

.qip-boundary-figure .d-on-white.d-label,
.qip-boundary-figure .d-on-white.d-title {
    fill: var(--text-light);
}

.qip-boundary-figure .d-on-white.d-muted,
.qip-boundary-figure .d-on-white.d-small {
    fill: var(--muted-light);
}

.qip-boundary-figure .d-on-white.d-accent,
.qip-boundary-figure .d-on-white.d-step {
    fill: var(--link-light);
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
    font-size: 16px;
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

<h1 style="text-align: center"><em>Quick Isolated Portable:</em> deterministic components you can sprinkle everywhere.</h1>

<figure class="qip-boundary-figure" id="component-overview">
<svg class="qip-diagram-wide" viewBox="0 0 840 280" role="img" aria-labelledby="qip-overview-title qip-overview-desc">
<title id="qip-overview-title">A QIP component at a glance</title>
<desc id="qip-overview-desc">The host (browser, server, CLI, or native app) can access files, network, clock, environment variables, secrets, and syscalls. A zero-import barrier separates it from component.wasm, which cannot. Inside the component box are two square boxes, input bytes and output bytes: the host writes the input bytes, calls render(), and reads the output bytes. The component has bounded memory and is fully deterministic.</desc>
<defs>
<marker id="qip-overview-arrow" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<text class="d-small" x="420" y="18" text-anchor="middle">the host can access files, network, clock, env, syscalls</text>
<rect class="d-host-box" x="12" y="28" width="816" height="56" rx="8" />
<text class="d-label d-on-white" x="420" y="51" text-anchor="middle">HOST</text>
<text class="d-muted d-on-white" x="420" y="73" text-anchor="middle">browser/server/native/cli in javascript/rust/swift/python/go</text>
<rect class="d-wall-band" x="210" y="98" width="420" height="32" rx="6" />
<text class="d-wall-text" x="420" y="120" text-anchor="middle">zero imports: no host access</text>
<rect class="d-wasm-box" x="12" y="144" width="816" height="128" rx="10" />
<rect class="d-io-box" x="28" y="160" width="96" height="96" rx="7" />
<text class="d-label" x="76" y="204" text-anchor="middle">input</text>
<text class="d-label" x="76" y="224" text-anchor="middle">bytes</text>
<line class="d-flow" x1="76" y1="84" x2="76" y2="158" marker-end="url(#qip-overview-arrow)" />
<text class="d-small" x="86" y="120">host writes</text>
<line class="d-flow" x1="124" y1="208" x2="322" y2="208" marker-end="url(#qip-overview-arrow)" />
<text class="d-title d-on-white" x="420" y="182" text-anchor="middle">component.wasm</text>
<text class="d-small d-on-white" x="420" y="213" text-anchor="middle">host calls render()</text>
<text class="d-accent d-on-white" x="420" y="246" text-anchor="middle">fixed memory and fully deterministic</text>
<line class="d-flow" x1="518" y1="208" x2="714" y2="208" marker-end="url(#qip-overview-arrow)" />
<rect class="d-io-box" x="716" y="160" width="96" height="96" rx="7" />
<text class="d-label" x="764" y="204" text-anchor="middle">output</text>
<text class="d-label" x="764" y="224" text-anchor="middle">bytes</text>
<line class="d-flow" x1="764" y1="160" x2="764" y2="86" marker-end="url(#qip-overview-arrow)" />
<text class="d-small" x="754" y="120" text-anchor="end">host reads</text>
</svg>
<svg class="qip-diagram-tall" viewBox="0 0 328 474" role="img" aria-labelledby="qip-overview-title-m qip-overview-desc-m">
<title id="qip-overview-title-m">A QIP component at a glance</title>
<desc id="qip-overview-desc-m">The host (browser, server, CLI, or native app) can access files, network, clock, environment variables, secrets, and syscalls. A zero-import barrier separates it from component.wasm, which cannot. Inside the component box are two square boxes, input bytes and output bytes: the host writes the input bytes, calls render(), and reads the output bytes. The component has bounded memory and is fully deterministic.</desc>
<defs>
<marker id="qip-overview-m-arrow" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<text class="d-small" x="164" y="18" text-anchor="middle">the host can access</text>
<text class="d-small" x="164" y="38" text-anchor="middle">files, network, clock, env,</text>
<text class="d-small" x="164" y="58" text-anchor="middle">syscalls</text>
<rect class="d-host-box" x="4" y="68" width="320" height="56" rx="8" />
<text class="d-label d-on-white" x="164" y="91" text-anchor="middle">HOST</text>
<text class="d-small d-on-white" x="164" y="113" text-anchor="middle">browser/server/native/cli</text>
<text class="d-small" x="74" y="146">host</text>
<text class="d-small" x="74" y="166">writes</text>
<text class="d-small" x="254" y="146" text-anchor="end">host</text>
<text class="d-small" x="254" y="166" text-anchor="end">reads</text>
<rect class="d-wall-band" x="84" y="176" width="160" height="52" rx="6" />
<text class="d-wall-text" x="164" y="198" text-anchor="middle">zero imports:</text>
<text class="d-wall-text" x="164" y="218" text-anchor="middle">no host access</text>
<rect class="d-wasm-box" x="4" y="242" width="320" height="224" rx="10" />
<rect class="d-io-box" x="16" y="254" width="96" height="96" rx="7" />
<text class="d-label" x="64" y="298" text-anchor="middle">input</text>
<text class="d-label" x="64" y="318" text-anchor="middle">bytes</text>
<line class="d-flow" x1="64" y1="124" x2="64" y2="252" marker-end="url(#qip-overview-m-arrow)" />
<line class="d-flow" x1="112" y1="302" x2="214" y2="302" marker-end="url(#qip-overview-m-arrow)" />
<rect class="d-io-box" x="216" y="254" width="96" height="96" rx="7" />
<text class="d-label" x="264" y="298" text-anchor="middle">output</text>
<text class="d-label" x="264" y="318" text-anchor="middle">bytes</text>
<line class="d-flow" x1="264" y1="254" x2="264" y2="126" marker-end="url(#qip-overview-m-arrow)" />
<text class="d-title d-on-white" x="164" y="378" text-anchor="middle">component.wasm</text>
<text class="d-small d-on-white" x="164" y="404" text-anchor="middle">host calls render()</text>
<text class="d-accent d-on-white" x="164" y="430" text-anchor="middle">bounded memory and</text>
<text class="d-accent d-on-white" x="164" y="450" text-anchor="middle">fully deterministic</text>
</svg>
</figure>

- No SDK required: Core WebAssembly without trampolines or bridges.
- Components have zero network or file-system access.
- Fast & lightweight sandboxing.
- Fixed-size memory.
- Export a handful of functions: `render`, `input_ptr`, `input_bytes_cap`.
- Fast for coding agents to create.
- Small downloads for users.
- Cross-platform pipelines that run identically everywhere.

## Coding agents should write stricter code than humans

Human programmers work together in teams with multiple stakeholders, importing code written by colleagues or people they have never met who shared libraries on the internet.

Humans want memory management, so they can allocate on-the-fly with a garbage collector or compiler that frees it for them.

Humans want standard libraries with built-in convenience APIs to create data structures, open files, and fetch from the network.

Humans want frameworks and SDKs that let them move quickly without having to write boilerplate or solve all the edge cases.

Humans want code that doesn’t repeat (DRY) modeled as objects (OO) or functions (FP) in files that are easy to navigate with consistent code style.

Humans want novelty, flexibility, callbacks, and escape hatches. These same things weaken security.

Coding agents don’t need any of this. They can write in assembly just as well as they write TypeScript. So why not pick WebAssembly, the low-level bytecode that runs isolated like a browser tab?

We can force the agents to have zero access to the system at runtime. This is not just great for security but unlocks a property called determinism which means your code will work identically everywhere. It doesn’t matter what time of day it is, whether it’s running on Windows or Mac or in the cloud, whether you have twenty cores or one, whether us-east-1 is down — your code will work exactly the same as it did yesterday.

You can choose your language: Rust, C, C++, Zig, Odin, raw WebAssembly, or another future language.

What matters is the contract between your code and where it runs. QIP picks a simple yet flexible interface, exporting a handful of functions. The component’s job is to turn one buffer of bytes into another, with optional MIME types.

This is the same shape as a HTTP request turns into a response, or a command line app turns stdin into stdout. QIP components are reusable building blocks that can plug into a range of existing systems and applications.

Users get small `.wasm` modules that load quickly. You get code small enough to review.

## Render across browser, server, mobile, native, CLI, and CI. Same input, same output everywhere.

## An airlock between your code and the outside world

**WebAssembly components that render identically everywhere.**

Just like the web is `request -> response`, QIP components are `input -> output`, for any MIME type, not just HTML or JavaScript.

<figure class="qip-boundary-figure" id="component-boundary">
<svg class="qip-diagram-wide" viewBox="0 0 840 566" role="img" aria-labelledby="qip-boundary-title qip-boundary-desc">
<title id="qip-boundary-title">How a QIP component boundary works</title>
<desc id="qip-boundary-desc">System capabilities (files, network, clock, environment variables, secrets, and syscalls) are available to the host (browser, server, CLI, CI, or native app). The host runs component.wasm across a zero-import barrier. The host provides the input bytes and writes them into linear memory, optionally sets numeric uniforms, calls render(input_size), and reads the returned output slice or receives a recoverable rejection. The input and output MIME types, such as text/markdown and text/html, are constants declared by the component, not supplied by the host. Execution is deterministic with bounded memory and zero runtime dependencies.</desc>
<defs>
<marker id="qip-arrow-accent" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="qip-arrow-muted" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-sys-box" x="190" y="4" width="460" height="52" rx="6" />
<text class="d-label" x="420" y="24" text-anchor="middle">host can access</text>
<text class="d-muted" x="420" y="45" text-anchor="middle">files, network, clock, env, secrets, syscalls</text>
<rect class="d-host-box" x="8" y="64" width="824" height="56" rx="8" />
<text class="d-label d-on-white" x="420" y="87" text-anchor="middle">HOST</text>
<text class="d-muted d-on-white" x="420" y="109" text-anchor="middle">browser/server/native/CLI/CI</text>
<rect class="d-wall-band" x="222" y="134" width="396" height="32" rx="6" />
<path class="d-wall-x" d="M236,146 L244,154 M244,146 L236,154 M596,146 L604,154 M604,146 L596,154" />
<text class="d-wall-text" x="420" y="156" text-anchor="middle">zero imports: no host access</text>
<rect class="d-io-box" x="8" y="250" width="144" height="72" rx="7" />
<text class="d-label" x="80" y="291" text-anchor="middle">input bytes</text>
<line class="d-flow" x1="80" y1="120" x2="80" y2="248" marker-end="url(#qip-arrow-accent)" />
<text class="d-small" x="90" y="190">host writes</text>
<rect class="d-opt-box" x="8" y="350" width="144" height="76" rx="7" />
<text class="d-label" x="80" y="374" text-anchor="middle">uniforms</text>
<text class="d-small" x="80" y="396" text-anchor="middle">optional</text>
<text class="d-small" x="80" y="416" text-anchor="middle">settings</text>
<rect class="d-wasm-box" x="222" y="180" width="396" height="350" rx="10" />
<text class="d-title d-on-white" x="238" y="206">component.wasm</text>
<text class="d-small d-on-white" x="602" y="206" text-anchor="end">isolated sandbox</text>
<rect class="d-mem-box" x="238" y="220" width="364" height="110" rx="7" />
<text class="d-small" x="250" y="242">linear memory</text>
<text class="d-small" x="590" y="242" text-anchor="end">fixed byte cap</text>
<rect class="d-buf-box" x="248" y="254" width="166" height="64" rx="5" />
<text class="d-label" x="331" y="279" text-anchor="middle">input buffer</text>
<text class="d-small" x="331" y="301" text-anchor="middle">input_ptr · cap</text>
<rect class="d-buf-box" x="426" y="254" width="166" height="64" rx="5" />
<text class="d-label" x="509" y="279" text-anchor="middle">output buffer</text>
<text class="d-small" x="509" y="301" text-anchor="middle">ptr, size · cap</text>
<rect class="d-render-box" x="238" y="356" width="364" height="64" rx="7" />
<text class="d-label" x="420" y="382" text-anchor="middle">render(input_size)</text>
<circle class="d-badge" cx="310" cy="377" r="11" /><text class="d-badge-num" x="310" y="382.5" text-anchor="middle">2</text>
<text class="d-small" x="420" y="404" text-anchor="middle">pure code · loops · SIMD · scratch</text>
<rect class="d-buf-box" x="238" y="434" width="364" height="84" rx="5" />
<text class="d-small" x="250" y="456">constants</text>
<text class="d-small" x="590" y="456" text-anchor="end">set by the component</text>
<text class="d-accent" x="250" y="480">input MIME type</text>
<text class="d-accent" x="590" y="480" text-anchor="end">output MIME type</text>
<text class="d-small" x="250" y="502">e.g. text/markdown</text>
<text class="d-small" x="590" y="502" text-anchor="end">e.g. text/html</text>
<line class="d-flow" x1="331" y1="318" x2="331" y2="354" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="509" y1="356" x2="509" y2="320" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="152" y1="286" x2="246" y2="286" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="187" y="276" text-anchor="middle">write</text>
<circle class="d-badge" cx="187" cy="248" r="11" /><text class="d-badge-num" x="187" y="253.5" text-anchor="middle">1</text>
<line class="d-flow-opt" x1="152" y1="388" x2="236" y2="388" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="187" y="378" text-anchor="middle">set</text>
<line class="d-flow" x1="592" y1="286" x2="686" y2="286" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="653" y="276" text-anchor="middle">read</text>
<circle class="d-badge" cx="653" cy="248" r="11" /><text class="d-badge-num" x="653" y="253.5" text-anchor="middle">4</text>
<line class="d-flow-opt" x1="602" y1="388" x2="686" y2="388" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="653" y="378" text-anchor="middle">reject</text>
<circle class="d-badge" cx="653" cy="350" r="11" /><text class="d-badge-num" x="653" y="355.5" text-anchor="middle">3</text>
<rect class="d-io-box" x="688" y="250" width="144" height="72" rx="7" />
<text class="d-label" x="760" y="291" text-anchor="middle">output bytes</text>
<line class="d-flow" x1="760" y1="250" x2="760" y2="122" marker-end="url(#qip-arrow-accent)" />
<text class="d-small" x="750" y="190" text-anchor="end">host reads</text>
<rect class="d-opt-box" x="688" y="350" width="144" height="76" rx="7" />
<text class="d-label" x="760" y="382" text-anchor="middle">or rejection</text>
<text class="d-small" x="760" y="404" text-anchor="middle">invalid input</text>
<text class="d-footer" x="420" y="554" text-anchor="middle">deterministic (same input → same output) · bounded memory · zero dependencies</text>
</svg>
<svg class="qip-diagram-tall" viewBox="0 0 328 882" role="img" aria-labelledby="qip-boundary-title-m qip-boundary-desc-m">
<title id="qip-boundary-title-m">How a QIP component boundary works</title>
<desc id="qip-boundary-desc-m">System capabilities (files, network, clock, environment variables, secrets, and syscalls) are available to the host (browser, server, CLI, CI, or native app). The host runs component.wasm across a zero-import barrier. The host provides the input bytes and writes them into linear memory, optionally sets numeric uniforms, calls render(input_size), and reads the returned output slice or receives a recoverable rejection. The input and output MIME types, such as text/markdown and text/html, are constants declared by the component, not supplied by the host. Execution is deterministic with bounded memory and zero runtime dependencies.</desc>
<defs>
<marker id="qip-m-arrow-accent" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="qip-m-arrow-muted" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-sys-box" x="4" y="4" width="320" height="70" rx="6" />
<text class="d-label" x="164" y="24" text-anchor="middle">host can access</text>
<text class="d-small" x="164" y="44" text-anchor="middle">files, network, clock, env,</text>
<text class="d-small" x="164" y="64" text-anchor="middle">secrets, syscalls</text>
<rect class="d-host-box" x="4" y="82" width="320" height="56" rx="8" />
<text class="d-label d-on-white" x="164" y="105" text-anchor="middle">HOST</text>
<text class="d-small d-on-white" x="164" y="127" text-anchor="middle">browser/server/native/CLI/CI</text>
<rect class="d-wall-band" x="170" y="150" width="154" height="52" rx="6" />
<text class="d-wall-text" x="247" y="172" text-anchor="middle">zero imports:</text>
<text class="d-wall-text" x="247" y="192" text-anchor="middle">no host access</text>
<line class="d-flow" x1="40" y1="138" x2="40" y2="212" marker-end="url(#qip-m-arrow-accent)" />
<text class="d-small" x="49" y="181">host writes</text>
<path class="d-flow" d="M40,758 L40,776 L10,776 L10,140" marker-end="url(#qip-m-arrow-accent)" />
<text class="d-small" x="50" y="781">host reads</text>
<rect class="d-io-box" x="24" y="214" width="142" height="80" rx="7" />
<text class="d-label" x="95" y="259" text-anchor="middle">input bytes</text>
<rect class="d-opt-box" x="176" y="214" width="148" height="80" rx="7" />
<text class="d-label" x="250" y="238" text-anchor="middle">uniforms</text>
<text class="d-small" x="250" y="260" text-anchor="middle">optional</text>
<text class="d-small" x="250" y="280" text-anchor="middle">settings</text>
<rect class="d-wasm-box" x="22" y="326" width="302" height="328" rx="10" />
<text class="d-title d-on-white" x="174" y="352" text-anchor="middle">component.wasm</text>
<text class="d-accent d-on-white" x="174" y="376" text-anchor="middle">constant MIME types</text>
<text class="d-small d-on-white" x="174" y="396" text-anchor="middle">set by the component</text>
<rect class="d-mem-box" x="32" y="410" width="154" height="234" rx="7" />
<rect class="d-buf-box" x="38" y="420" width="142" height="76" rx="5" />
<text class="d-label" x="109" y="444" text-anchor="middle">input buffer</text>
<text class="d-small" x="109" y="466" text-anchor="middle">input_ptr</text>
<text class="d-small" x="109" y="486" text-anchor="middle">cap</text>
<text class="d-small" x="109" y="522" text-anchor="middle">linear memory</text>
<text class="d-small" x="109" y="542" text-anchor="middle">fixed byte cap</text>
<rect class="d-buf-box" x="38" y="558" width="142" height="76" rx="5" />
<text class="d-label" x="109" y="582" text-anchor="middle">output buffer</text>
<text class="d-small" x="109" y="604" text-anchor="middle">ptr, size</text>
<text class="d-small" x="109" y="624" text-anchor="middle">cap</text>
<rect class="d-render-box" x="206" y="448" width="108" height="152" rx="7" />
<circle class="d-badge" cx="260" cy="468" r="11" /><text class="d-badge-num" x="260" y="473.5" text-anchor="middle">2</text>
<text class="d-label" x="260" y="498" text-anchor="middle">render()</text>
<text class="d-small" x="260" y="522" text-anchor="middle">pure code</text>
<text class="d-small" x="260" y="542" text-anchor="middle">loops</text>
<text class="d-small" x="260" y="562" text-anchor="middle">SIMD</text>
<text class="d-small" x="260" y="582" text-anchor="middle">scratch</text>
<line class="d-flow" x1="52" y1="294" x2="52" y2="418" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="72" cy="310" r="11" /><text class="d-badge-num" x="72" y="315.5" text-anchor="middle">1</text>
<text class="d-step" x="89" y="315">write</text>
<line class="d-flow-opt" x1="296" y1="294" x2="296" y2="446" marker-end="url(#qip-m-arrow-muted)" />
<text class="d-small" x="286" y="315" text-anchor="end">set</text>
<line class="d-flow" x1="180" y1="458" x2="204" y2="458" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="206" y1="592" x2="182" y2="592" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="52" y1="634" x2="52" y2="684" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="72" cy="670" r="11" /><text class="d-badge-num" x="72" y="675.5" text-anchor="middle">4</text>
<text class="d-step" x="89" y="675">read</text>
<line class="d-flow-opt" x1="296" y1="600" x2="296" y2="684" marker-end="url(#qip-m-arrow-muted)" />
<circle class="d-badge" cx="208" cy="670" r="11" /><text class="d-badge-num" x="208" y="675.5" text-anchor="middle">3</text>
<text class="d-small" x="286" y="675" text-anchor="end">reject</text>
<rect class="d-io-box" x="24" y="686" width="142" height="72" rx="7" />
<text class="d-label" x="95" y="727" text-anchor="middle">output bytes</text>
<rect class="d-opt-box" x="176" y="686" width="148" height="72" rx="7" />
<text class="d-label" x="250" y="716" text-anchor="middle">or rejection</text>
<text class="d-small" x="250" y="738" text-anchor="middle">invalid input</text>
<text class="d-footer" x="164" y="812" text-anchor="middle">deterministic</text>
<text class="d-footer" x="164" y="832" text-anchor="middle">(same input → same output)</text>
<text class="d-footer" x="164" y="852" text-anchor="middle">bounded memory</text>
<text class="d-footer" x="164" y="872" text-anchor="middle">zero dependencies</text>
</svg>
</figure>

No SDK required: the ABI is light enough to call by hand. Load the `.wasm` directly, then follow the numbered steps from the diagram: write your input into its memory, call `render`, check for a rejection, and read the output back.

<div class="code-tabs" id="no-sdk-snippet">
<div class="code-tabs-bar" role="tablist" aria-label="Language" hidden>
<button type="button" role="tab" id="no-sdk-tab-js" aria-controls="no-sdk-panel-js" aria-selected="true">JavaScript</button>
<button type="button" role="tab" id="no-sdk-tab-python" aria-controls="no-sdk-panel-python" aria-selected="false" tabindex="-1">Python</button>
<button type="button" role="tab" id="no-sdk-tab-rust" aria-controls="no-sdk-panel-rust" aria-selected="false" tabindex="-1">Rust</button>
<button type="button" role="tab" id="no-sdk-tab-kotlin" aria-controls="no-sdk-panel-kotlin" aria-selected="false" tabindex="-1">Kotlin</button>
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
<div class="code-tabs-panel" role="tabpanel" id="no-sdk-panel-rust" aria-labelledby="no-sdk-tab-rust">

```rust
use wasmtime::{bail, Engine, Instance, Module, Result, Store};

fn main() -> Result<()> {
    let engine = Engine::default();
    let module = Module::from_file(&engine, "gfm-commonmark.0.31.2.wasm")?;
    let mut store = Store::new(&engine, ());
    let instance = Instance::new(&mut store, &module, &[])?;
    let memory = instance.get_memory(&mut store, "memory").unwrap();
    let input_ptr = instance.get_typed_func::<(), u32>(&mut store, "input_ptr")?;
    let input_utf8_cap = instance.get_typed_func::<(), u32>(&mut store, "input_utf8_cap")?;
    let render = instance.get_typed_func::<u32, u64>(&mut store, "render")?;

    let mut markdown_to_html = |markdown: &str| -> Result<String> {
        // ① write: input bytes → input buffer (input_ptr · cap)
        let source = markdown.as_bytes();
        if source.len() > input_utf8_cap.call(&mut store, ())? as usize {
            bail!("Markdown too large");
        }
        let input = input_ptr.call(&mut store, ())? as usize;
        memory.write(&mut store, input, source)?;

        // ② render(input_size)
        let result = render.call(&mut store, source.len() as u32)?;

        // ③ reject: the top bit flags invalid input
        if result >> 63 != 0 {
            bail!("rejected input");
        }

        // ④ read: output buffer (ptr, size) → output bytes
        let ptr = (result >> 32 & 0x7FFF_FFFF) as usize;
        let size = (result & 0xFFFF_FFFF) as usize;
        Ok(std::str::from_utf8(&memory.data(&store)[ptr..ptr + size])?.to_owned())
    };

    println!("{}", markdown_to_html("# No SDK _required_")?);
    // <h1>No SDK <em>required</em></h1>
    Ok(())
}
```

</div>
<div class="code-tabs-panel" role="tabpanel" id="no-sdk-panel-kotlin" aria-labelledby="no-sdk-tab-kotlin">

```kotlin
import com.dylibso.chicory.runtime.Instance
import com.dylibso.chicory.wasm.Parser
import java.io.File

val module = Parser.parse(File("gfm-commonmark.0.31.2.wasm"))
val instance = Instance.builder(module).build()
val memory = instance.memory()
val inputPtr = instance.export("input_ptr")
val inputUtf8Cap = instance.export("input_utf8_cap")
val render = instance.export("render")

fun markdownToHtml(markdown: String): String {
    // ① write: input bytes → input buffer (input_ptr · cap)
    val source = markdown.encodeToByteArray()
    require(source.size <= inputUtf8Cap.apply()[0]) { "Markdown too large" }
    memory.write(inputPtr.apply()[0].toInt(), source)

    // ② render(input_size)
    val result = render.apply(source.size.toLong())[0]

    // ③ reject: the top bit flags invalid input
    require(result ushr 63 == 0L) { "rejected input" }

    // ④ read: output buffer (ptr, size) → output bytes
    val ptr = (result ushr 32 and 0x7FFF_FFFF).toInt()
    val size = (result and 0xFFFF_FFFF).toInt()
    return memory.readBytes(ptr, size).decodeToString()
}

fun main() {
    println(markdownToHtml("# No SDK _required_"))
    // <h1>No SDK <em>required</em></h1>
}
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

That function is the whole integration: four exports, no generated glue, no QIP SDK, and nothing for the module to import. Browsers and Node have a WebAssembly runtime built in; Python and Rust only need [Wasmtime](https://wasmtime.dev), and Kotlin only needs [Chicory](https://chicory.dev). See [Running QIP in JavaScript](/docs/running-in-javascript), [Python](/docs/running-in-python), [Rust](/docs/running-in-rust), or [Java and Kotlin](/docs/running-in-java) for more, or the same few lines in [Go](/docs/running-in-go), [Swift](/docs/running-in-swift), [.NET](/docs/running-in-dotnet), and [Ruby](/docs/running-in-ruby).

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
<svg class="qip-diagram-wide" viewBox="0 0 840 230" role="img" aria-labelledby="qip-pipeline-title qip-pipeline-desc">
<title id="qip-pipeline-title">Four components snapped together into one pipeline</title>
<desc id="qip-pipeline-desc">Four components drawn as interlocking bricks. gfm-commonmark takes text/markdown and returns text/html, html-to-svg-inter-paths takes text/html and returns image/svg+xml, svg-rasterize-to-ktx2-r8g8b8a8-srgb takes image/svg+xml and returns image/ktx2, and ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png takes image/ktx2 and returns image/png. Each brick's output studs fit the next brick's input sockets, labelled with the MIME type they share.</desc>
<defs>
<path id="qip-brick-wide" d="M0,0 H171 V32 h12 v16 h-12 V64 h12 v16 h-12 V112 H0 V80 h12 v-16 h-12 V48 h12 v-16 h-12 Z" />
</defs>
<use href="#qip-brick-wide" x="591" y="56" class="d-brick-b" />
<use href="#qip-brick-wide" x="420" y="56" class="d-brick-a" />
<use href="#qip-brick-wide" x="249" y="56" class="d-brick-b" />
<use href="#qip-brick-wide" x="78" y="56" class="d-brick-a" />
<circle class="d-badge" cx="169.5" cy="87" r="11" /><text class="d-badge-num" x="169.5" y="92.5" text-anchor="middle">1</text>
<text class="d-name" x="169.5" y="138" text-anchor="middle">gfm-commonmark</text>
<circle class="d-badge" cx="340.5" cy="87" r="11" /><text class="d-badge-num" x="340.5" y="92.5" text-anchor="middle">2</text>
<text class="d-name" x="340.5" y="128" text-anchor="middle">html-to-svg-</text>
<text class="d-name" x="340.5" y="148" text-anchor="middle">inter-paths</text>
<circle class="d-badge" cx="511.5" cy="87" r="11" /><text class="d-badge-num" x="511.5" y="92.5" text-anchor="middle">3</text>
<text class="d-name" x="511.5" y="118" text-anchor="middle">svg-rasterize-</text>
<text class="d-name" x="511.5" y="138" text-anchor="middle">to-ktx2-</text>
<text class="d-name" x="511.5" y="158" text-anchor="middle">r8g8b8a8-srgb</text>
<circle class="d-badge" cx="682.5" cy="87" r="11" /><text class="d-badge-num" x="682.5" y="92.5" text-anchor="middle">4</text>
<text class="d-name" x="682.5" y="118" text-anchor="middle">ktx2-r8g8b8a8-</text>
<text class="d-name" x="682.5" y="138" text-anchor="middle">or-b8g8r8a8-</text>
<text class="d-name" x="682.5" y="158" text-anchor="middle">srgb-to-png</text>
<text class="d-small" x="78" y="28" text-anchor="middle">input</text>
<rect class="d-seam-pill" x="3" y="40" width="150" height="30" rx="15" />
<text class="d-accent" x="78" y="60.5" text-anchor="middle">text/markdown</text>
<text class="d-small" x="249" y="28" text-anchor="middle">output = input</text>
<rect class="d-seam-pill" x="174" y="40" width="150" height="30" rx="15" />
<text class="d-accent" x="249" y="60.5" text-anchor="middle">text/html</text>
<text class="d-small" x="420" y="28" text-anchor="middle">output = input</text>
<rect class="d-seam-pill" x="345" y="40" width="150" height="30" rx="15" />
<text class="d-accent" x="420" y="60.5" text-anchor="middle">image/svg+xml</text>
<text class="d-small" x="591" y="28" text-anchor="middle">output = input</text>
<rect class="d-seam-pill" x="516" y="40" width="150" height="30" rx="15" />
<text class="d-accent" x="591" y="60.5" text-anchor="middle">image/ktx2</text>
<text class="d-small" x="762" y="28" text-anchor="middle">output</text>
<rect class="d-seam-pill" x="687" y="40" width="150" height="30" rx="15" />
<text class="d-accent" x="762" y="60.5" text-anchor="middle">image/png</text>
<text class="d-footer" x="420" y="198" text-anchor="middle">every seam is plain bytes + a MIME type</text>
<text class="d-footer" x="420" y="218" text-anchor="middle">swap any brick for another with the same ends</text>
</svg>
<svg class="qip-diagram-tall" viewBox="0 0 328 484" role="img" aria-labelledby="qip-pipeline-title-m qip-pipeline-desc-m">
<title id="qip-pipeline-title-m">Four components snapped together into one pipeline</title>
<desc id="qip-pipeline-desc-m">Four components drawn as interlocking bricks. gfm-commonmark takes text/markdown and returns text/html, html-to-svg-inter-paths takes text/html and returns image/svg+xml, svg-rasterize-to-ktx2-r8g8b8a8-srgb takes image/svg+xml and returns image/ktx2, and ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png takes image/ktx2 and returns image/png. Each brick's output studs fit the next brick's input sockets, labelled with the MIME type they share.</desc>
<defs>
<path id="qip-brick-tall" d="M0,0 H30 v12 h24 v-12 H226 v12 h24 v-12 H280 V92 H250 v12 h-24 v-12 H54 v12 h-24 v-12 H0 Z" />
</defs>
<use href="#qip-brick-tall" x="24" y="296" class="d-brick-b" />
<use href="#qip-brick-tall" x="24" y="204" class="d-brick-a" />
<use href="#qip-brick-tall" x="24" y="112" class="d-brick-b" />
<use href="#qip-brick-tall" x="24" y="20" class="d-brick-a" />
<circle class="d-badge" cx="40" cy="66" r="11" /><text class="d-badge-num" x="40" y="71.5" text-anchor="middle">1</text>
<text class="d-name" x="172" y="72" text-anchor="middle">gfm-commonmark</text>
<circle class="d-badge" cx="40" cy="158" r="11" /><text class="d-badge-num" x="40" y="163.5" text-anchor="middle">2</text>
<text class="d-name" x="172" y="164" text-anchor="middle">html-to-svg-inter-paths</text>
<circle class="d-badge" cx="40" cy="250" r="11" /><text class="d-badge-num" x="40" y="255.5" text-anchor="middle">3</text>
<text class="d-name" x="172" y="246" text-anchor="middle">svg-rasterize-to-</text>
<text class="d-name" x="172" y="266" text-anchor="middle">ktx2-r8g8b8a8-srgb</text>
<circle class="d-badge" cx="40" cy="342" r="11" /><text class="d-badge-num" x="40" y="347.5" text-anchor="middle">4</text>
<text class="d-name" x="172" y="338" text-anchor="middle">ktx2-r8g8b8a8-or-</text>
<text class="d-name" x="172" y="358" text-anchor="middle">b8g8r8a8-srgb-to-png</text>
<rect class="d-seam-pill" x="89" y="5" width="150" height="30" rx="15" />
<text class="d-accent" x="164" y="25.5" text-anchor="middle">text/markdown</text>
<rect class="d-seam-pill" x="89" y="97" width="150" height="30" rx="15" />
<text class="d-accent" x="164" y="117.5" text-anchor="middle">text/html</text>
<rect class="d-seam-pill" x="89" y="189" width="150" height="30" rx="15" />
<text class="d-accent" x="164" y="209.5" text-anchor="middle">image/svg+xml</text>
<rect class="d-seam-pill" x="89" y="281" width="150" height="30" rx="15" />
<text class="d-accent" x="164" y="301.5" text-anchor="middle">image/ktx2</text>
<rect class="d-seam-pill" x="89" y="373" width="150" height="30" rx="15" />
<text class="d-accent" x="164" y="393.5" text-anchor="middle">image/png</text>
<text class="d-footer" x="164" y="432" text-anchor="middle">each output is the next input</text>
<text class="d-footer" x="164" y="452" text-anchor="middle">plain bytes + a MIME type</text>
<text class="d-footer" x="164" y="472" text-anchor="middle">at every seam</text>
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

<title>How QIP works</title>

<style>
.how-diagram {
    container-type: inline-size;
    margin: 1.25rlh 0;
    --d-surface: color-mix(in srgb, var(--text) 4.5%, var(--bg));
    --d-surface-hi: color-mix(in srgb, var(--text) 8%, var(--bg));
    --d-accent-bg: color-mix(in srgb, var(--link) 11%, var(--bg));
    --d-ok: color-mix(in srgb, var(--text) 25%, #6ec872);
    --d-ok-bg: color-mix(in srgb, var(--d-ok) 11%, var(--bg));
    --d-warn: color-mix(in srgb, var(--link) 55%, #e6b84c);
    --d-warn-bg: color-mix(in srgb, var(--d-warn) 11%, var(--bg));
    --d-block: color-mix(in srgb, var(--link) 45%, #ef6461);
    --d-block-bg: color-mix(in srgb, var(--d-block) 11%, var(--bg));
}

.how-diagram svg {
    display: block;
    width: 100%;
    height: auto;
    margin: 0 auto;
    font-family: ui-monospace, monospace;
}

.how-diagram .how-diagram-tall {
    display: none;
}

@container (max-width: 34em) {
    .how-diagram .how-diagram-wide {
        display: none;
    }

    .how-diagram .how-diagram-tall {
        display: block;
        max-width: 420px;
    }
}

.how-diagram .d-host-box {
    fill: var(--d-surface);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 5 4;
}

.how-diagram .d-wasm-box {
    fill: var(--d-surface);
    stroke: var(--link);
    stroke-width: 2;
}

.how-diagram .d-wasm-soft {
    fill: var(--d-surface);
    stroke: var(--link);
    stroke-width: 1.5;
}

.how-diagram .d-mem-box {
    fill: var(--bg);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
}

.how-diagram .d-buf-box {
    fill: var(--d-surface);
    stroke: var(--line);
    stroke-width: 1.25;
}

.how-diagram .d-render-box {
    fill: var(--d-accent-bg);
    stroke: var(--link);
    stroke-width: 1.5;
}

.how-diagram .d-io-box {
    fill: var(--d-surface);
    stroke: var(--link);
    stroke-width: 1.5;
}

.how-diagram .d-opt-box {
    fill: var(--bg);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
}

.how-diagram .d-pill {
    fill: var(--bg);
    stroke: var(--line);
    stroke-width: 1.25;
}

.how-diagram .d-pill-accent {
    fill: var(--bg);
    stroke: var(--link);
    stroke-width: 1.5;
}

.how-diagram .d-ok-box {
    fill: var(--d-ok-bg);
    stroke: var(--d-ok);
    stroke-width: 1.5;
}

.how-diagram .d-warn-box {
    fill: var(--d-warn-bg);
    stroke: var(--d-warn);
    stroke-width: 1.5;
}

.how-diagram .d-block-box {
    fill: var(--d-block-bg);
    stroke: var(--d-block);
    stroke-width: 1.5;
}

.how-diagram .d-flow {
    fill: none;
    stroke: var(--link);
    stroke-width: 1.85;
}

.how-diagram .d-flow-opt {
    fill: none;
    stroke: var(--muted);
    stroke-width: 1.4;
    stroke-dasharray: 4 3;
}

.how-diagram .d-flow-ok {
    fill: none;
    stroke: var(--d-ok);
    stroke-width: 1.85;
}

.how-diagram .d-flow-warn {
    fill: none;
    stroke: var(--d-warn);
    stroke-width: 1.85;
}

.how-diagram .d-flow-block {
    fill: none;
    stroke: var(--d-block);
    stroke-width: 1.85;
}

.how-diagram .d-flow-block-dash {
    fill: none;
    stroke: var(--d-block);
    stroke-width: 1.6;
    stroke-dasharray: 5 3;
}

.how-diagram .d-lifeline {
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 4;
}

.how-diagram .d-divider {
    stroke: var(--line);
    stroke-width: 1;
    stroke-dasharray: 4 4;
}

.how-diagram .d-badge-bg {
    fill: var(--d-accent-bg);
    stroke: var(--link);
    stroke-width: 1.25;
}

.how-diagram .d-title {
    fill: var(--text);
    font-size: 13px;
    font-weight: 700;
}

.how-diagram .d-label {
    fill: var(--text);
    font-size: 12.5px;
    font-weight: 700;
}

.how-diagram .d-body {
    fill: var(--text);
    font-size: 11.5px;
}

.how-diagram .d-accent {
    fill: var(--link);
    font-size: 11.5px;
    font-weight: 700;
}

.how-diagram .d-ok-text {
    fill: var(--d-ok);
    font-size: 11.5px;
    font-weight: 700;
}

.how-diagram .d-warn-text {
    fill: var(--d-warn);
    font-size: 11.5px;
    font-weight: 700;
}

.how-diagram .d-block-text {
    fill: var(--d-block);
    font-size: 11.5px;
    font-weight: 700;
}

.how-diagram .d-muted {
    fill: var(--muted);
    font-size: 11px;
}

.how-diagram .d-small {
    fill: var(--muted);
    font-size: 10.5px;
}

.how-diagram .d-step {
    fill: var(--link);
    font-size: 10.5px;
    font-weight: 700;
}
</style>

# How QIP works

QIP runs small **Core WebAssembly** components behind explicit byte contracts.
The host owns files, network access, clocks, windows, terminals, concurrency,
and application state. A component receives only the bytes and capabilities
that the host passes to it, and runs synchronously to completion over bounded
buffers.

QIP purposefully omits WASI, the WebAssembly Component Model, streaming I/O,
network protocols, file I/O, and `async`/`await`. Keeping every component
synchronous, import-free, and bounded lets one `.wasm` binary embed inside any
existing app, produce identical bytes across hosts, pass static bytecode checks
before execution, and be verified by tests that outlive its implementation.

The usual component is an isolated computation over bytes:

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 220" role="img" aria-labelledby="hw1w-title hw1w-desc">
<title id="hw1w-title">Isolated QIP component computation over bytes</title>
<desc id="hw1w-desc">Input bytes with a MIME type and optional uniforms enter a Core WebAssembly component behind a composable deterministic contract. Inside, isolated imperative computation runs over bounded mutable linear memory with loops and SIMD and zero host imports, returning output bytes with a MIME type or a recoverable rejection.</desc>
<defs>
<marker id="hw1w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw1w-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-io-box" x="12" y="34" width="152" height="72" rx="7" />
<text class="d-label" x="88" y="57" text-anchor="middle">input bytes</text>
<text class="d-accent" x="88" y="75" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="88" y="93" text-anchor="middle">text/markdown, ktx2</text>
<rect class="d-opt-box" x="12" y="120" width="152" height="52" rx="7" />
<text class="d-label" x="88" y="142" text-anchor="middle">uniforms</text>
<text class="d-small" x="88" y="159" text-anchor="middle">optional settings</text>
<rect class="d-wasm-box" x="212" y="20" width="336" height="162" rx="10" />
<rect class="d-pill-accent" x="248" y="7" width="264" height="26" rx="13" />
<text class="d-accent" x="380" y="24" text-anchor="middle">composable deterministic contract</text>
<rect class="d-render-box" x="230" y="48" width="300" height="74" rx="7" />
<text class="d-label" x="380" y="76" text-anchor="middle">isolated imperative computation</text>
<text class="d-muted" x="380" y="98" text-anchor="middle">mutable memory · loops · SIMD</text>
<rect class="d-mem-box" x="230" y="134" width="300" height="34" rx="5" />
<text class="d-small" x="380" y="155" text-anchor="middle">zero imports · bounded linear memory</text>
<line class="d-flow" x1="164" y1="70" x2="210" y2="70" marker-end="url(#hw1w-arr)" />
<line class="d-flow-opt" x1="164" y1="146" x2="210" y2="146" marker-end="url(#hw1w-arr-m)" />
<line class="d-flow" x1="548" y1="70" x2="594" y2="70" marker-end="url(#hw1w-arr)" />
<line class="d-flow-opt" x1="548" y1="146" x2="594" y2="146" marker-end="url(#hw1w-arr-m)" />
<rect class="d-io-box" x="596" y="34" width="152" height="72" rx="7" />
<text class="d-label" x="672" y="57" text-anchor="middle">output bytes</text>
<text class="d-accent" x="672" y="75" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="672" y="93" text-anchor="middle">text/html, ktx2</text>
<rect class="d-opt-box" x="596" y="120" width="152" height="52" rx="7" />
<text class="d-label" x="672" y="142" text-anchor="middle">or rejection</text>
<text class="d-small" x="672" y="159" text-anchor="middle">recoverable error</text>
<text class="d-muted" x="380" y="206" text-anchor="middle">same input + uniforms → identical output bytes on every host</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 374" role="img" aria-labelledby="hw1t-title hw1t-desc">
<title id="hw1t-title">Isolated QIP component computation over bytes</title>
<desc id="hw1t-desc">Input bytes with a MIME type and optional uniforms enter a Core WebAssembly component behind a composable deterministic contract. Inside, isolated imperative computation runs over bounded mutable linear memory with loops and SIMD and zero host imports, returning output bytes with a MIME type or a recoverable rejection.</desc>
<defs>
<marker id="hw1t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw1t-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-io-box" x="10" y="10" width="194" height="60" rx="7" />
<text class="d-label" x="107" y="31" text-anchor="middle">input bytes</text>
<text class="d-accent" x="107" y="48" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="107" y="63" text-anchor="middle">text/markdown, ktx2</text>
<rect class="d-opt-box" x="216" y="10" width="134" height="60" rx="7" />
<text class="d-label" x="283" y="35" text-anchor="middle">uniforms</text>
<text class="d-small" x="283" y="53" text-anchor="middle">optional settings</text>
<line class="d-flow" x1="107" y1="70" x2="107" y2="95" marker-end="url(#hw1t-arr)" />
<line class="d-flow-opt" x1="283" y1="70" x2="283" y2="95" marker-end="url(#hw1t-arr-m)" />
<rect class="d-wasm-box" x="10" y="110" width="340" height="148" rx="10" />
<rect class="d-pill-accent" x="42" y="97" width="276" height="24" rx="12" />
<text class="d-accent" x="180" y="113" text-anchor="middle">composable deterministic contract</text>
<rect class="d-render-box" x="24" y="132" width="312" height="68" rx="7" />
<text class="d-label" x="180" y="159" text-anchor="middle">isolated imperative computation</text>
<text class="d-muted" x="180" y="180" text-anchor="middle">mutable memory · loops · SIMD</text>
<rect class="d-mem-box" x="24" y="210" width="312" height="34" rx="5" />
<text class="d-small" x="180" y="231" text-anchor="middle">zero imports · bounded linear memory</text>
<line class="d-flow" x1="107" y1="258" x2="107" y2="286" marker-end="url(#hw1t-arr)" />
<line class="d-flow-opt" x1="283" y1="258" x2="283" y2="286" marker-end="url(#hw1t-arr-m)" />
<rect class="d-io-box" x="10" y="288" width="194" height="58" rx="7" />
<text class="d-label" x="107" y="309" text-anchor="middle">output bytes</text>
<text class="d-accent" x="107" y="326" text-anchor="middle">+ MIME type</text>
<text class="d-small" x="107" y="340" text-anchor="middle">text/html, ktx2</text>
<rect class="d-opt-box" x="216" y="288" width="134" height="58" rx="7" />
<text class="d-label" x="283" y="312" text-anchor="middle">or rejection</text>
<text class="d-small" x="283" y="330" text-anchor="middle">recoverable</text>
<text class="d-small" x="180" y="365" text-anchor="middle">same input + uniforms → identical output bytes</text>
</svg>
</figure>

The implementation inside the box can use ordinary imperative techniques. The
boundary stays small enough for different hosts and components to agree on.

## The host and the component

The host loads and instantiates the component. It decides where input comes
from and where output goes. It also enforces memory bounds, checks bytecode
before loading, and manages concurrency or subprocess deadlines.

The component owns one computation. It is plain Core WebAssembly with linear
memory and exported functions, zero imports, and no ambient filesystem,
network, streaming I/O, `async`/`await`, environment, clock, DOM, database, or
package graph. A contract can add an explicit input capability, such as time or
keyboard events, without exposing the rest of the host.

This division keeps normal application work normal. A web app can query its
database, authorize a request, pass selected bytes to a component, and decide
whether to store or return the output.

## One component call

A finite transform uses the [Content component contract](/docs/content-component):

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 392" role="img" aria-labelledby="hw2w-title hw2w-desc">
<title id="hw2w-title">Sequence of one Content component call</title>
<desc id="hw2w-desc">Six steps between host and component.wasm: 1, the host inspects input and output capacities; 2, copies input bytes into linear memory at input_ptr; 3, optionally sets uniforms; 4, calls render(input_size) synchronously, which reads the input buffer and writes the output buffer; 5, receives the returned output pointer and byte size or a rejection; 6, reads exactly that slice back from linear memory.</desc>
<defs>
<marker id="hw2w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw2w-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-wasm-box" x="318" y="10" width="430" height="370" rx="10" />
<text class="d-title" x="336" y="31">component.wasm</text>
<text class="d-small" x="732" y="31" text-anchor="end">zero host imports</text>
<rect class="d-host-box" x="22" y="44" width="148" height="40" rx="6" />
<text class="d-label" x="96" y="61" text-anchor="middle">host</text>
<text class="d-small" x="96" y="76" text-anchor="middle">caller</text>
<rect class="d-buf-box" x="342" y="44" width="160" height="40" rx="6" />
<text class="d-label" x="422" y="61" text-anchor="middle">linear memory</text>
<text class="d-small" x="422" y="76" text-anchor="middle">bounded buffers</text>
<rect class="d-buf-box" x="562" y="44" width="166" height="40" rx="6" />
<text class="d-label" x="645" y="61" text-anchor="middle">exports / compute</text>
<text class="d-small" x="645" y="76" text-anchor="middle">synchronous Wasm</text>
<line class="d-lifeline" x1="96" y1="84" x2="96" y2="368" />
<line class="d-lifeline" x1="422" y1="84" x2="422" y2="368" />
<line class="d-lifeline" x1="645" y1="84" x2="645" y2="368" />
<circle class="d-badge-bg" cx="64" cy="116" r="10" />
<text class="d-step" x="64" y="120" text-anchor="middle">1</text>
<text class="d-body" x="110" y="108">inspect capacities</text>
<rect fill="var(--d-surface)" x="438" y="96" width="186" height="16" rx="3" />
<text class="d-small" x="531" y="108" text-anchor="middle">input_*_cap, output_*_cap</text>
<line class="d-flow-opt" x1="96" y1="116" x2="643" y2="116" marker-end="url(#hw2w-arr-m)" />
<circle class="d-badge-bg" cx="64" cy="162" r="10" />
<text class="d-step" x="64" y="166" text-anchor="middle">2</text>
<text class="d-body" x="110" y="154">copy input → <tspan class="d-accent">input_ptr</tspan></text>
<rect class="d-buf-box" x="415" y="150" width="14" height="24" rx="3" />
<text class="d-small" x="438" y="166">input buffer</text>
<line class="d-flow" x1="96" y1="162" x2="413" y2="162" marker-end="url(#hw2w-arr)" />
<circle class="d-badge-bg" cx="64" cy="206" r="10" />
<text class="d-step" x="64" y="210" text-anchor="middle">3</text>
<text class="d-body" x="110" y="198">set uniforms <tspan class="d-small">(optional)</tspan></text>
<line class="d-flow-opt" x1="96" y1="206" x2="643" y2="206" marker-end="url(#hw2w-arr-m)" />
<circle class="d-badge-bg" cx="64" cy="252" r="10" />
<text class="d-step" x="64" y="256" text-anchor="middle">4</text>
<text class="d-label" x="110" y="244">render(input_size)</text>
<rect fill="var(--d-surface)" x="488" y="232" width="86" height="16" rx="3" />
<text class="d-small" x="531" y="244" text-anchor="middle">synchronous</text>
<line class="d-flow" x1="96" y1="252" x2="635" y2="252" marker-end="url(#hw2w-arr)" />
<rect class="d-render-box" x="637" y="246" width="16" height="62" rx="4" />
<rect class="d-buf-box" x="415" y="264" width="14" height="30" rx="3" />
<line class="d-flow-opt" x1="431" y1="272" x2="635" y2="272" marker-end="url(#hw2w-arr-m)" />
<line class="d-flow-opt" x1="635" y1="286" x2="431" y2="286" marker-end="url(#hw2w-arr-m)" />
<rect fill="var(--d-surface)" x="466" y="262" width="134" height="32" rx="3" />
<text class="d-small" x="533" y="275" text-anchor="middle">reads input buffer</text>
<text class="d-small" x="533" y="289" text-anchor="middle">writes output buffer</text>
<circle class="d-badge-bg" cx="64" cy="306" r="10" />
<text class="d-step" x="64" y="310" text-anchor="middle">5</text>
<text class="d-body" x="110" y="298">return <tspan class="d-accent">ptr, size</tspan> <tspan class="d-small">/ reject</tspan></text>
<line class="d-flow" x1="637" y1="306" x2="98" y2="306" marker-end="url(#hw2w-arr)" />
<circle class="d-badge-bg" cx="64" cy="352" r="10" />
<text class="d-step" x="64" y="356" text-anchor="middle">6</text>
<text class="d-body" x="110" y="344">read <tspan class="d-accent">[ptr .. ptr + size]</tspan></text>
<rect class="d-buf-box" x="415" y="340" width="14" height="24" rx="3" />
<text class="d-small" x="438" y="356">output slice</text>
<line class="d-flow" x1="415" y1="352" x2="98" y2="352" marker-end="url(#hw2w-arr)" />
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 398" role="img" aria-labelledby="hw2t-title hw2t-desc">
<title id="hw2t-title">Sequence of one Content component call</title>
<desc id="hw2t-desc">Six steps between host and component.wasm: 1, the host inspects capacities; 2, copies input bytes to input_ptr in linear memory; 3, optionally sets uniforms; 4, calls render(input_size) synchronously; 5, receives the output pointer and byte size or a rejection; 6, reads that exact range from linear memory.</desc>
<defs>
<marker id="hw2t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw2t-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-host-box" x="10" y="32" width="84" height="36" rx="6" />
<text class="d-label" x="52" y="54" text-anchor="middle">host</text>
<rect class="d-wasm-box" x="118" y="8" width="232" height="66" rx="9" />
<text class="d-accent" x="234" y="25" text-anchor="middle">component.wasm</text>
<rect class="d-buf-box" x="128" y="34" width="100" height="30" rx="5" />
<text class="d-body" x="178" y="53" text-anchor="middle">memory</text>
<rect class="d-buf-box" x="240" y="34" width="100" height="30" rx="5" />
<text class="d-body" x="290" y="53" text-anchor="middle">compute</text>
<line class="d-lifeline" x1="52" y1="68" x2="52" y2="384" />
<line class="d-lifeline" x1="178" y1="74" x2="178" y2="384" />
<line class="d-lifeline" x1="290" y1="74" x2="290" y2="384" />
<circle class="d-badge-bg" cx="24" cy="112" r="9" />
<text class="d-step" x="24" y="116" text-anchor="middle">1</text>
<rect fill="var(--bg)" x="62" y="90" width="136" height="16" rx="3" />
<text class="d-small" x="66" y="102">inspect capacities</text>
<line class="d-flow-opt" x1="52" y1="112" x2="288" y2="112" marker-end="url(#hw2t-arr-m)" />
<circle class="d-badge-bg" cx="24" cy="160" r="9" />
<text class="d-step" x="24" y="164" text-anchor="middle">2</text>
<text class="d-small" x="66" y="150">copy → input_ptr</text>
<rect class="d-buf-box" x="172" y="149" width="12" height="22" rx="3" />
<line class="d-flow" x1="52" y1="160" x2="170" y2="160" marker-end="url(#hw2t-arr)" />
<circle class="d-badge-bg" cx="24" cy="208" r="9" />
<text class="d-step" x="24" y="212" text-anchor="middle">3</text>
<rect fill="var(--bg)" x="62" y="186" width="136" height="16" rx="3" />
<text class="d-small" x="66" y="198">set uniforms (opt)</text>
<line class="d-flow-opt" x1="52" y1="208" x2="288" y2="208" marker-end="url(#hw2t-arr-m)" />
<circle class="d-badge-bg" cx="24" cy="256" r="9" />
<text class="d-step" x="24" y="260" text-anchor="middle">4</text>
<rect fill="var(--bg)" x="62" y="234" width="138" height="16" rx="3" />
<text class="d-accent" x="66" y="246">render(input_size)</text>
<line class="d-flow" x1="52" y1="256" x2="281" y2="256" marker-end="url(#hw2t-arr)" />
<rect class="d-render-box" x="283" y="250" width="14" height="64" rx="4" />
<rect class="d-buf-box" x="172" y="268" width="12" height="28" rx="3" />
<line class="d-flow-opt" x1="186" y1="282" x2="281" y2="282" marker-end="url(#hw2t-arr-m)" />
<text class="d-small" x="234" y="276" text-anchor="middle">compute</text>
<circle class="d-badge-bg" cx="24" cy="312" r="9" />
<text class="d-step" x="24" y="316" text-anchor="middle">5</text>
<rect fill="var(--bg)" x="62" y="290" width="194" height="16" rx="3" />
<text class="d-small" x="66" y="302">output ptr, size (or reject)</text>
<line class="d-flow" x1="283" y1="312" x2="54" y2="312" marker-end="url(#hw2t-arr)" />
<circle class="d-badge-bg" cx="24" cy="362" r="9" />
<text class="d-step" x="24" y="366" text-anchor="middle">6</text>
<text class="d-small" x="66" y="352">read exact slice</text>
<rect class="d-buf-box" x="172" y="351" width="12" height="22" rx="3" />
<line class="d-flow" x1="172" y1="362" x2="54" y2="362" marker-end="url(#hw2t-arr)" />
</svg>
</figure>

The component declares whether its input and output are UTF-8 or arbitrary
bytes. It can also declare exact MIME types such as `text/markdown`,
`text/html`, or `image/ktx2`.

`render` runs synchronously and returns the output location and byte count. A
successful call may produce an empty output. A fallible component can instead
return a recoverable rejection, optionally with an input offset. A trap means
the caller broke a precondition or the component has a defect; the host
discards that instance.

For the exact exports and result bits, use the
[Content component contract](/docs/content-component).

## Pipelines connect compatible formats

A pipeline passes one component's output bytes to the next component. The host
tracks the current MIME type and rejects a stage whose declared input type is
incompatible.

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 228" role="img" aria-labelledby="hw3w-title hw3w-desc">
<title id="hw3w-title">Pipeline connecting compatible MIME formats</title>
<desc id="hw3w-desc">The host calls two components in order and performs the byte copies between them without stages calling each other. page.md as text/markdown passes into the Markdown renderer, which outputs fragment HTML as text/html. The host verifies the MIME type match and passes it into the page wrapper, producing complete HTML as text/html for the application response, file, or next stage.</desc>
<defs>
<marker id="hw3w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw3w-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-host-box" x="12" y="10" width="736" height="44" rx="8" />
<text class="d-label" x="380" y="29" text-anchor="middle">HOST <tspan class="d-muted" font-weight="400">· runs stages in order · checks MIME compatibility · copies bytes</tspan></text>
<text class="d-small" x="380" y="45" text-anchor="middle">stages never call each other</text>
<line class="d-flow-opt" x1="232" y1="54" x2="232" y2="96" marker-end="url(#hw3w-arr-m)" />
<text class="d-small" x="240" y="79">call 1</text>
<line class="d-flow-opt" x1="536" y1="54" x2="536" y2="96" marker-end="url(#hw3w-arr-m)" />
<text class="d-small" x="544" y="79">call 2</text>
<rect class="d-io-box" x="12" y="104" width="116" height="76" rx="7" />
<text class="d-label" x="70" y="128" text-anchor="middle">page.md</text>
<rect class="d-pill" x="20" y="140" width="100" height="22" rx="4" />
<text class="d-small" x="70" y="155" text-anchor="middle">text/markdown</text>
<line class="d-flow" x1="128" y1="142" x2="158" y2="142" marker-end="url(#hw3w-arr)" />
<rect class="d-wasm-box" x="160" y="98" width="144" height="88" rx="9" />
<text class="d-label" x="232" y="122" text-anchor="middle">Markdown</text>
<text class="d-label" x="232" y="139" text-anchor="middle">renderer</text>
<text class="d-small" x="232" y="160" text-anchor="middle">commonmark.wasm</text>
<text class="d-small" x="232" y="176" text-anchor="middle">md → fragment</text>
<line class="d-flow" x1="304" y1="142" x2="328" y2="142" marker-end="url(#hw3w-arr)" />
<text class="d-ok-text" x="384" y="92" text-anchor="middle">MIME match ✓</text>
<rect class="d-buf-box" x="330" y="102" width="108" height="80" rx="7" />
<text class="d-label" x="384" y="124" text-anchor="middle">fragment</text>
<text class="d-label" x="384" y="139" text-anchor="middle">HTML</text>
<rect class="d-pill" x="342" y="149" width="84" height="22" rx="4" />
<text class="d-small" x="384" y="164" text-anchor="middle">text/html</text>
<line class="d-flow" x1="438" y1="142" x2="462" y2="142" marker-end="url(#hw3w-arr)" />
<rect class="d-wasm-box" x="464" y="98" width="144" height="88" rx="9" />
<text class="d-label" x="536" y="122" text-anchor="middle">page</text>
<text class="d-label" x="536" y="139" text-anchor="middle">wrapper</text>
<text class="d-small" x="536" y="160" text-anchor="middle">html-page-wrap</text>
<text class="d-small" x="536" y="176" text-anchor="middle">fragment → page</text>
<line class="d-flow" x1="608" y1="142" x2="632" y2="142" marker-end="url(#hw3w-arr)" />
<rect class="d-io-box" x="634" y="102" width="114" height="80" rx="7" />
<text class="d-label" x="691" y="123" text-anchor="middle">complete HTML</text>
<rect class="d-pill" x="649" y="132" width="84" height="20" rx="4" />
<text class="d-small" x="691" y="146" text-anchor="middle">text/html</text>
<text class="d-small" x="691" y="170" text-anchor="middle">response / file</text>
<text class="d-muted" x="380" y="213" text-anchor="middle">the host rejects any stage whose declared input MIME type does not match</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 472" role="img" aria-labelledby="hw3t-title hw3t-desc">
<title id="hw3t-title">Pipeline connecting compatible MIME formats</title>
<desc id="hw3t-desc">The host runs the Markdown renderer and page wrapper in order, checking MIME compatibility and performing copies between page.md, fragment HTML, and complete HTML.</desc>
<defs>
<marker id="hw3t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<rect class="d-host-box" x="10" y="10" width="340" height="44" rx="8" />
<text class="d-label" x="180" y="29" text-anchor="middle">HOST <tspan class="d-small" font-weight="400">· checks MIME · copies bytes</tspan></text>
<text class="d-small" x="180" y="45" text-anchor="middle">stages run in order and never call each other</text>
<rect class="d-io-box" x="56" y="70" width="248" height="46" rx="7" />
<text class="d-label" x="180" y="90" text-anchor="middle">page.md</text>
<text class="d-accent" x="180" y="107" text-anchor="middle">text/markdown</text>
<line class="d-flow" x1="180" y1="116" x2="180" y2="144" marker-end="url(#hw3t-arr)" />
<rect class="d-wasm-box" x="34" y="146" width="292" height="58" rx="9" />
<text class="d-label" x="180" y="170" text-anchor="middle">Markdown renderer</text>
<text class="d-small" x="180" y="190" text-anchor="middle">commonmark.wasm · md → fragment</text>
<line class="d-flow" x1="180" y1="204" x2="180" y2="232" marker-end="url(#hw3t-arr)" />
<text class="d-ok-text" x="190" y="222">MIME match ✓</text>
<rect class="d-buf-box" x="56" y="234" width="248" height="46" rx="7" />
<text class="d-label" x="180" y="254" text-anchor="middle">fragment HTML</text>
<text class="d-accent" x="180" y="271" text-anchor="middle">text/html</text>
<line class="d-flow" x1="180" y1="280" x2="180" y2="308" marker-end="url(#hw3t-arr)" />
<rect class="d-wasm-box" x="34" y="310" width="292" height="58" rx="9" />
<text class="d-label" x="180" y="334" text-anchor="middle">page wrapper</text>
<text class="d-small" x="180" y="354" text-anchor="middle">html-page-wrap.wasm · fragment → page</text>
<line class="d-flow" x1="180" y1="368" x2="180" y2="396" marker-end="url(#hw3t-arr)" />
<rect class="d-io-box" x="34" y="398" width="292" height="60" rx="7" />
<text class="d-label" x="180" y="418" text-anchor="middle">complete HTML <tspan class="d-accent">text/html</tspan></text>
<text class="d-small" x="180" y="440" text-anchor="middle">application response, file, or next stage</text>
</svg>
</figure>

The stages do not call each other. The host calls them in order and performs
the copies. This keeps composition visible in a command, recipe, or host
program:

```bash
npx qipdo qip.dev text/markdown/commonmark.0.31.2.wasm \
  text/html/html-page-wrap.wasm < page.md
```

Some boundaries carry more than one item. QIP uses KTX2 for canonical raster
images, `multipart/related` for a root document with raw sibling parts such as
fonts or a baseline buffer, WARC for a routed collection of web responses, and
WebAssembly itself for components that inspect or transform other components.
See [Formats and Encodings](/docs/formats) for these choices.

## State, time, and events

A component can retain mutable state after its initial Content render. The
[Time and Events contract](/docs/time-and-events) lets the host advance that
state with a monotonic time and deliver explicit input events.

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 226" role="img" aria-labelledby="hw4w-title hw4w-desc">
<title id="hw4w-title">State transitions over monotonic time and events</title>
<desc id="hw4w-desc">Along a monotonic millisecond timeline at 0, 120, 455, and 900 ms, component state advances from S0 to S1 on a scheduled wake at 120 ms, from S1 to S2 on an earlier user event at 455 ms, and from S2 to S3 on the next scheduled wake at 900 ms.</desc>
<defs>
<marker id="hw4w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw4w-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<text class="d-small" x="50" y="16">monotonic time (now_ms)</text>
<line stroke="var(--muted)" stroke-width="1.5" x1="50" y1="50" x2="722" y2="50" marker-end="url(#hw4w-arr-m)" />
<line stroke="var(--line)" stroke-width="1.5" x1="80" y1="43" x2="80" y2="57" />
<line stroke="var(--line)" stroke-width="1.5" x1="220" y1="43" x2="220" y2="57" />
<line stroke="var(--link)" stroke-width="1.75" x1="430" y1="43" x2="430" y2="57" />
<line stroke="var(--line)" stroke-width="1.5" x1="680" y1="43" x2="680" y2="57" />
<text class="d-body" x="80" y="37" text-anchor="middle">0 ms</text>
<text class="d-body" x="220" y="37" text-anchor="middle">120 ms</text>
<text class="d-accent" x="430" y="37" text-anchor="middle">455 ms</text>
<text class="d-body" x="680" y="37" text-anchor="middle">900 ms</text>
<path class="d-flow-opt" d="M 98 112 Q 150 72 202 110" marker-end="url(#hw4w-arr-m)" />
<text class="d-small" x="150" y="80" text-anchor="middle">wake 120</text>
<path class="d-flow-opt" d="M 448 112 Q 555 72 662 110" marker-end="url(#hw4w-arr-m)" />
<text class="d-small" x="555" y="80" text-anchor="middle">next wake 900</text>
<line class="d-flow" x1="104" y1="132" x2="194" y2="132" marker-end="url(#hw4w-arr)" />
<line class="d-flow" x1="244" y1="132" x2="404" y2="132" marker-end="url(#hw4w-arr)" />
<line class="d-flow" x1="454" y1="132" x2="654" y2="132" marker-end="url(#hw4w-arr)" />
<circle class="d-buf-box" cx="80" cy="132" r="24" />
<text class="d-title" x="80" y="137" text-anchor="middle">S₀</text>
<circle class="d-buf-box" cx="220" cy="132" r="24" />
<text class="d-title" x="220" y="137" text-anchor="middle">S₁</text>
<circle class="d-render-box" cx="430" cy="132" r="24" />
<text class="d-title" x="430" y="137" text-anchor="middle">S₂</text>
<circle class="d-buf-box" cx="680" cy="132" r="24" />
<text class="d-title" x="680" y="137" text-anchor="middle">S₃</text>
<text class="d-muted" x="80" y="179" text-anchor="middle">initial render</text>
<text class="d-muted" x="220" y="179" text-anchor="middle">scheduled wake</text>
<line class="d-flow" x1="430" y1="184" x2="430" y2="158" marker-end="url(#hw4w-arr)" />
<rect class="d-pill-accent" x="376" y="184" width="108" height="24" rx="12" />
<text class="d-accent" x="430" y="200" text-anchor="middle">user event</text>
<text class="d-small" x="430" y="221" text-anchor="middle">triggers earlier update</text>
<text class="d-muted" x="680" y="179" text-anchor="middle">scheduled wake</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 326" role="img" aria-labelledby="hw4t-title hw4t-desc">
<title id="hw4t-title">State transitions over monotonic time and events</title>
<desc id="hw4t-desc">Along a monotonic millisecond timeline at 0, 120, 455, and 900 ms, component state advances from S0 to S1 on a scheduled wake, to S2 on an earlier user event, and to S3 on the next scheduled wake.</desc>
<defs>
<marker id="hw4t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<text class="d-small" x="14" y="20">now_ms</text>
<text class="d-small" x="122" y="20" text-anchor="middle">state</text>
<text class="d-small" x="172" y="20">trigger</text>
<line class="d-lifeline" x1="76" y1="34" x2="76" y2="308" />
<line class="d-flow" x1="122" y1="74" x2="122" y2="104" marker-end="url(#hw4t-arr)" />
<line class="d-flow" x1="122" y1="150" x2="122" y2="180" marker-end="url(#hw4t-arr)" />
<line class="d-flow" x1="122" y1="226" x2="122" y2="256" marker-end="url(#hw4t-arr)" />
<text class="d-body" x="66" y="56" text-anchor="end">0 ms</text>
<circle class="d-buf-box" cx="122" cy="52" r="22" />
<text class="d-title" x="122" y="57" text-anchor="middle">S₀</text>
<text class="d-body" x="172" y="50">initial render</text>
<text class="d-small" x="172" y="65">requests wake at 120 ms</text>
<text class="d-body" x="66" y="132" text-anchor="end">120 ms</text>
<circle class="d-buf-box" cx="122" cy="128" r="22" />
<text class="d-title" x="122" y="133" text-anchor="middle">S₁</text>
<text class="d-body" x="172" y="126">scheduled wake</text>
<text class="d-small" x="172" y="141">advances animation / timer</text>
<text class="d-accent" x="66" y="208" text-anchor="end">455 ms</text>
<circle class="d-render-box" cx="122" cy="204" r="22" />
<text class="d-title" x="122" y="209" text-anchor="middle">S₂</text>
<rect class="d-pill-accent" x="170" y="186" width="100" height="22" rx="11" />
<text class="d-accent" x="220" y="201" text-anchor="middle">user event</text>
<text class="d-small" x="172" y="222">earlier update · wake 900</text>
<text class="d-body" x="66" y="284" text-anchor="end">900 ms</text>
<circle class="d-buf-box" cx="122" cy="280" r="22" />
<text class="d-title" x="122" y="285" text-anchor="middle">S₃</text>
<text class="d-body" x="172" y="278">scheduled wake</text>
<text class="d-small" x="172" y="293">deterministic transition</text>
</svg>
</figure>

The host opens an update at a time, supplies any uniform overrides, sends
events, and finishes the update. The component returns the next time at which
it wants to wake. An event can cause an earlier update.

Updating and rendering are separate operations:

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 272" role="img" aria-labelledby="hw5w-title hw5w-desc">
<title id="hw5w-title">Separation of state updates and rendering</title>
<desc id="hw5w-desc">Inside component.wasm, updating and rendering are separate operations. Time, events, and optional update uniforms drive update state to produce committed state in memory and return a next wake time without touching the output buffer. Separately, render reads committed state and presentation uniforms to write KTX2, text, ANSI, or SVG bytes to the output buffer.</desc>
<defs>
<marker id="hw5w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw5w-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-wasm-box" x="208" y="12" width="356" height="248" rx="10" />
<text class="d-title" x="224" y="34">component.wasm</text>
<text class="d-small" x="548" y="34" text-anchor="end">separate operations</text>
<rect class="d-io-box" x="12" y="54" width="154" height="66" rx="7" />
<text class="d-label" x="89" y="75" text-anchor="middle">time + events</text>
<text class="d-small" x="89" y="93" text-anchor="middle">now_ms, key, pointer</text>
<text class="d-small" x="89" y="109" text-anchor="middle">+ update uniforms</text>
<line class="d-flow" x1="166" y1="87" x2="226" y2="87" marker-end="url(#hw5w-arr)" />
<rect class="d-buf-box" x="228" y="52" width="144" height="70" rx="7" />
<text class="d-label" x="300" y="75" text-anchor="middle">update state</text>
<text class="d-small" x="300" y="93" text-anchor="middle">begin_update_at</text>
<text class="d-small" x="300" y="109" text-anchor="middle">→ finish_update</text>
<line class="d-flow" x1="372" y1="87" x2="404" y2="87" marker-end="url(#hw5w-arr)" />
<rect class="d-mem-box" x="406" y="52" width="142" height="70" rx="7" />
<text class="d-label" x="477" y="77" text-anchor="middle">committed state</text>
<text class="d-small" x="477" y="95" text-anchor="middle">retained in memory</text>
<text class="d-small" x="477" y="111" text-anchor="middle">output untouched</text>
<line class="d-flow-opt" x1="548" y1="87" x2="600" y2="87" marker-end="url(#hw5w-arr-m)" />
<rect class="d-opt-box" x="602" y="60" width="146" height="54" rx="7" />
<text class="d-label" x="675" y="83" text-anchor="middle">next wake time</text>
<text class="d-small" x="675" y="101" text-anchor="middle">i64 timestamp</text>
<line class="d-divider" x1="224" y1="144" x2="548" y2="144" />
<line class="d-flow" x1="477" y1="122" x2="477" y2="164" marker-end="url(#hw5w-arr)" />
<rect fill="var(--d-surface)" x="486" y="136" width="62" height="16" rx="3" />
<text class="d-small" x="489" y="148">read-only</text>
<rect class="d-opt-box" x="12" y="176" width="154" height="58" rx="7" />
<text class="d-label" x="89" y="199" text-anchor="middle">presentation</text>
<text class="d-small" x="89" y="217" text-anchor="middle">uniforms (size, HDR)</text>
<line class="d-flow-opt" x1="166" y1="205" x2="348" y2="205" marker-end="url(#hw5w-arr-m)" />
<rect class="d-render-box" x="350" y="166" width="198" height="74" rx="7" />
<text class="d-label" x="449" y="191" text-anchor="middle">render()</text>
<text class="d-small" x="449" y="209" text-anchor="middle">reads committed state</text>
<text class="d-accent" x="449" y="227" text-anchor="middle">writes output buffer</text>
<line class="d-flow" x1="548" y1="203" x2="600" y2="203" marker-end="url(#hw5w-arr)" />
<rect class="d-io-box" x="602" y="169" width="146" height="68" rx="7" />
<text class="d-label" x="675" y="192" text-anchor="middle">output frame</text>
<text class="d-accent" x="675" y="210" text-anchor="middle">KTX2 · text</text>
<text class="d-accent" x="675" y="226" text-anchor="middle">ANSI · SVG…</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 462" role="img" aria-labelledby="hw5t-title hw5t-desc">
<title id="hw5t-title">Separation of state updates and rendering</title>
<desc id="hw5t-desc">Time and events update mutable state into committed state without touching the output buffer, returning the next wake time. Separately, render reads committed state and presentation uniforms to write KTX2, text, ANSI, or SVG output.</desc>
<defs>
<marker id="hw5t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
<marker id="hw5t-arr-m" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--muted)" />
</marker>
</defs>
<rect class="d-io-box" x="34" y="10" width="292" height="50" rx="7" />
<text class="d-label" x="180" y="31" text-anchor="middle">time + events</text>
<text class="d-small" x="180" y="49" text-anchor="middle">now_ms · key/pointer · update uniforms</text>
<line class="d-flow" x1="180" y1="60" x2="180" y2="86" marker-end="url(#hw5t-arr)" />
<rect class="d-wasm-box" x="10" y="88" width="340" height="284" rx="10" />
<text class="d-small" x="24" y="107">component.wasm</text>
<text class="d-small" x="336" y="107" text-anchor="end">separate operations</text>
<rect class="d-buf-box" x="24" y="118" width="192" height="54" rx="7" />
<text class="d-label" x="120" y="140" text-anchor="middle">update state</text>
<text class="d-small" x="120" y="158" text-anchor="middle">begin_update_at → finish</text>
<line class="d-flow-opt" x1="216" y1="145" x2="238" y2="145" marker-end="url(#hw5t-arr-m)" />
<rect class="d-opt-box" x="240" y="122" width="96" height="46" rx="6" />
<text class="d-body" x="288" y="141" text-anchor="middle">next wake</text>
<text class="d-small" x="288" y="157" text-anchor="middle">i64 ms</text>
<line class="d-flow" x1="120" y1="172" x2="120" y2="196" marker-end="url(#hw5t-arr)" />
<rect class="d-mem-box" x="24" y="198" width="312" height="48" rx="7" />
<text class="d-label" x="180" y="219" text-anchor="middle">committed state</text>
<text class="d-small" x="180" y="236" text-anchor="middle">retained in memory · output untouched</text>
<line class="d-divider" x1="24" y1="262" x2="336" y2="262" />
<line class="d-flow" x1="94" y1="246" x2="94" y2="306" marker-end="url(#hw5t-arr)" />
<rect fill="var(--d-surface)" x="102" y="268" width="60" height="16" rx="3" />
<text class="d-small" x="105" y="280">read-only</text>
<rect class="d-opt-box" x="180" y="256" width="156" height="30" rx="5" />
<text class="d-small" x="258" y="275" text-anchor="middle">presentation uniforms</text>
<line class="d-flow-opt" x1="258" y1="286" x2="258" y2="306" marker-end="url(#hw5t-arr-m)" />
<rect class="d-render-box" x="24" y="308" width="312" height="50" rx="7" />
<text class="d-label" x="180" y="329" text-anchor="middle">render()</text>
<text class="d-accent" x="180" y="347" text-anchor="middle">only render writes output buffer</text>
<line class="d-flow" x1="180" y1="372" x2="180" y2="398" marker-end="url(#hw5t-arr)" />
<rect class="d-io-box" x="34" y="400" width="292" height="50" rx="7" />
<text class="d-label" x="180" y="421" text-anchor="middle">output frame</text>
<text class="d-accent" x="180" y="439" text-anchor="middle">KTX2 · text · ANSI · SVG…</text>
</svg>
</figure>

Only `render` changes the output buffer. Given the same initial input,
uniforms, update times, and events, a conforming component produces the same
state transitions and rendered bytes.

[GUI components](/docs/gui-components) render KTX2 frames.
[TUI components](/docs/tui-components) render UTF-8 or ANSI frames. Both use
the same state-update model.

## The same contract in different hosts

The component contract does not prescribe an application framework. Each host
maps its own environment onto the same calls.

| Host | What the host owns | What the component does |
| --- | --- | --- |
| `qipdo` or `qipx` | Files, standard input and output, pipeline order | Performs finite Content transforms |
| Browser or native app | Windows, input devices, clocks, display surfaces | Updates state and renders GUI or TUI output |
| QIP Router | Paths, source files, HTTP metadata, response delivery | Transforms one response or a complete WARC archive |
| CI or compliance host | Fixtures, policies, deadlines, expected behavior | Runs the implementation or declares compliance cases |

The host may retain an instance for repeated calls. It must replace an
instance after a trap. Instance ownership and concurrency remain host choices.

## Failures stop at the boundary

QIP distinguishes expected invalid input from broken execution:

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 246" role="img" aria-labelledby="hw6w-title hw6w-desc">
<title id="hw6w-title">How accepted inputs, rejections, and traps stop at the component boundary</title>
<desc id="hw6w-desc">Three outcome lanes across the component boundary: accepted input causes render() to succeed with bit 63 clear, returning output bytes while the host can reuse the instance; invalid input causes render() to return a recoverable rejection with bit 63 set and an optional offset, also leaving the instance reusable; a bad call or component defect triggers a WebAssembly trap that stops at the boundary, so the host reads no output and discards the instance.</desc>
<defs>
<marker id="hw6w-arr-ok" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--d-ok)" />
</marker>
<marker id="hw6w-arr-warn" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--d-warn)" />
</marker>
<marker id="hw6w-arr-blk" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--d-block)" />
</marker>
</defs>
<text class="d-small" x="114" y="22" text-anchor="middle">INPUT / CALL</text>
<text class="d-small" x="368" y="22" text-anchor="middle">COMPONENT BOUNDARY</text>
<text class="d-small" x="629" y="22" text-anchor="middle">HOST OUTCOME</text>
<rect class="d-mem-box" x="262" y="34" width="212" height="202" rx="10" />
<rect class="d-buf-box" x="12" y="48" width="204" height="50" rx="7" />
<text class="d-label" x="114" y="69" text-anchor="middle">accepted input</text>
<text class="d-small" x="114" y="87" text-anchor="middle">valid bytes within cap</text>
<line class="d-flow-ok" x1="216" y1="73" x2="276" y2="73" marker-end="url(#hw6w-arr-ok)" />
<rect class="d-ok-box" x="278" y="48" width="180" height="50" rx="7" />
<text class="d-ok-text" x="368" y="69" text-anchor="middle">render() succeeds</text>
<text class="d-small" x="368" y="87" text-anchor="middle">bit 63 = 0 · ptr, size</text>
<line class="d-flow-ok" x1="458" y1="73" x2="508" y2="73" marker-end="url(#hw6w-arr-ok)" />
<rect class="d-ok-box" x="510" y="48" width="238" height="50" rx="7" />
<text class="d-label" x="629" y="69" text-anchor="middle">successful output</text>
<text class="d-ok-text" x="629" y="87" text-anchor="middle">read slice · reuse instance</text>
<rect class="d-buf-box" x="12" y="112" width="204" height="50" rx="7" />
<text class="d-label" x="114" y="133" text-anchor="middle">invalid input</text>
<text class="d-small" x="114" y="151" text-anchor="middle">e.g. malformed syntax</text>
<line class="d-flow-warn" x1="216" y1="137" x2="276" y2="137" marker-end="url(#hw6w-arr-warn)" />
<rect class="d-warn-box" x="278" y="112" width="180" height="50" rx="7" />
<text class="d-warn-text" x="368" y="133" text-anchor="middle">render() rejects</text>
<text class="d-small" x="368" y="151" text-anchor="middle">bit 63 = 1 · opt offset</text>
<line class="d-flow-warn" x1="458" y1="137" x2="508" y2="137" marker-end="url(#hw6w-arr-warn)" />
<rect class="d-warn-box" x="510" y="112" width="238" height="50" rx="7" />
<text class="d-label" x="629" y="133" text-anchor="middle">recoverable rejection</text>
<text class="d-warn-text" x="629" y="151" text-anchor="middle">no output · reuse instance</text>
<rect class="d-buf-box" x="12" y="176" width="204" height="50" rx="7" />
<text class="d-label" x="114" y="197" text-anchor="middle">bad call / defect</text>
<text class="d-small" x="114" y="215" text-anchor="middle">cap overflow, invariant fail</text>
<line class="d-flow-block" x1="216" y1="201" x2="276" y2="201" marker-end="url(#hw6w-arr-blk)" />
<rect class="d-block-box" x="278" y="176" width="180" height="50" rx="7" />
<text class="d-block-text" x="368" y="197" text-anchor="middle">WebAssembly trap</text>
<text class="d-small" x="368" y="215" text-anchor="middle">stops at boundary</text>
<line class="d-flow-block-dash" x1="458" y1="201" x2="508" y2="201" marker-end="url(#hw6w-arr-blk)" />
<rect class="d-block-box" x="510" y="176" width="238" height="50" rx="7" />
<text class="d-label" x="629" y="197" text-anchor="middle">discard instance</text>
<text class="d-block-text" x="629" y="215" text-anchor="middle">read nothing · replace</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 314" role="img" aria-labelledby="hw6t-title hw6t-desc">
<title id="hw6t-title">How accepted inputs, rejections, and traps stop at the component boundary</title>
<desc id="hw6t-desc">Accepted input yields output bytes and reuses the instance. Invalid input yields a recoverable rejection and reuses the instance. A bad call or defect traps at the boundary and discards the instance.</desc>
<rect class="d-ok-box" x="10" y="10" width="340" height="88" rx="8" />
<text class="d-label" x="26" y="34">accepted input → successful output</text>
<text class="d-small" x="26" y="55">render() succeeds (bit 63 = 0 · ptr, size)</text>
<text class="d-ok-text" x="26" y="80">read slice · reuse instance</text>
<rect class="d-warn-box" x="10" y="112" width="340" height="88" rx="8" />
<text class="d-label" x="26" y="136">invalid input → recoverable rejection</text>
<text class="d-small" x="26" y="157">render() rejects (bit 63 = 1 · opt offset)</text>
<text class="d-warn-text" x="26" y="182">read no output · reuse instance</text>
<rect class="d-block-box" x="10" y="214" width="340" height="88" rx="8" />
<text class="d-label" x="26" y="238">bad call / defect → Wasm trap</text>
<text class="d-small" x="26" y="259">stops at boundary (overflow or invariant fail)</text>
<text class="d-block-text" x="26" y="284">read nothing · discard &amp; replace instance</text>
</svg>
</figure>

Capacity checks protect input and output copies. Fixed memory prevents an
ordinary component from growing without a declared bound. A host can also
kill a subprocess after a deadline. These controls constrain resource use; they
do not prove that output is correct or safe for its eventual use.

## Static checks and independent tests

Keeping the contract small and import-free unlocks two verification layers that
work independently of the source language inside a component.

### Static bytecode checks before execution

Pass-through `application/wasm` components inspect a `.wasm` binary before any
host instantiates it—checking its instruction profile, loop termination bounds,
non-trapping divides, and whether all persistent state lives in linear memory.
This pipeline runs four checkers on a base64 decoder:

```bash
qipdo -i text/base64-decode-simd.wasm -o /dev/null -- \
  application/wasm/wasm-strict-profile.wasm \
  application/wasm/wasm-bounded-loops.wasm \
  application/wasm/wasm-nontrapping-divides.wasm \
  application/wasm/wasm-memory-resumable.wasm
```

### Tests that outlive implementations

Because a component only exchanges bytes and MIME types, a Compliance oracle
(`*.comply.wasm`) packages an executable specification that does not share code
with the implementation. The same oracle verifies WAT, C, Odin, and Zig SIMD
decoders, so any faster or smaller build can replace an earlier one once every
case passes:

```bash
npx qipok \
  text/base64-decode-simd.wasm \
  text/base64-decode-c-simd.wasm \
  text/base64-decode-odin-simd.wasm \
  text/base64-decode-zig-simd.wasm \
  --suite compliance/base64-decode.comply.wasm
```

Read [Hard Limits](/docs/hard-limits) for the static checkers and execution
policy, and [Compliance oracles](/docs/comply) for building and running Compliance
oracles.

## Follow a site build

QIP Router applies the same model at two scales:

<figure class="how-diagram">
<svg class="how-diagram-wide" viewBox="0 0 760 340" role="img" aria-labelledby="hw7w-title hw7w-desc">
<title id="hw7w-title">QIP Router applying the component model at per-route and whole-site scales</title>
<desc id="hw7w-desc">QIP Router acts as the host at two scales. At scale 1 per route, source files pass through a route-selected Content recipe from Markdown to HTML fragment to complete HTML. The router packages all routed responses as application/warc. At scale 2 whole site, whole-site components transform the WARC bytes through links, metadata, and sitemap stages to emit static files. No component receives filesystem or network access.</desc>
<defs>
<marker id="hw7w-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<rect class="d-host-box" x="12" y="10" width="736" height="320" rx="10" />
<text class="d-title" x="28" y="33">QIP Router (host) <tspan class="d-muted" font-weight="400">· reads site tree · runs recipes · writes output</tspan></text>
<rect class="d-mem-box" x="28" y="48" width="704" height="92" rx="8" />
<text class="d-accent" x="42" y="66">SCALE 1 · per route</text>
<text class="d-small" x="718" y="66" text-anchor="end">route-selected Content recipe · sees one response</text>
<rect class="d-io-box" x="42" y="78" width="114" height="48" rx="6" />
<text class="d-label" x="99" y="99" text-anchor="middle">source file</text>
<text class="d-small" x="99" y="116" text-anchor="middle">page.md</text>
<line class="d-flow" x1="156" y1="102" x2="184" y2="102" marker-end="url(#hw7w-arr)" />
<rect class="d-wasm-soft" x="186" y="74" width="532" height="56" rx="7" />
<rect class="d-render-box" x="198" y="82" width="136" height="40" rx="5" />
<text class="d-label" x="266" y="100" text-anchor="middle">Markdown</text>
<text class="d-small" x="266" y="115" text-anchor="middle">text/markdown</text>
<line class="d-flow" x1="334" y1="102" x2="364" y2="102" marker-end="url(#hw7w-arr)" />
<rect class="d-render-box" x="366" y="82" width="154" height="40" rx="5" />
<text class="d-label" x="443" y="100" text-anchor="middle">HTML fragment</text>
<text class="d-small" x="443" y="115" text-anchor="middle">text/html</text>
<line class="d-flow" x1="520" y1="102" x2="550" y2="102" marker-end="url(#hw7w-arr)" />
<rect class="d-render-box" x="552" y="82" width="154" height="40" rx="5" />
<text class="d-label" x="629" y="100" text-anchor="middle">complete HTML</text>
<text class="d-small" x="629" y="115" text-anchor="middle">text/html</text>
<line class="d-flow" x1="380" y1="140" x2="380" y2="196" marker-end="url(#hw7w-arr)" />
<rect class="d-pill-accent" x="218" y="153" width="324" height="24" rx="12" />
<text class="d-accent" x="380" y="169" text-anchor="middle">routed responses as application/warc</text>
<rect class="d-mem-box" x="28" y="198" width="704" height="92" rx="8" />
<text class="d-accent" x="42" y="216">SCALE 2 · whole site</text>
<text class="d-small" x="718" y="216" text-anchor="end">whole-site components · see only WARC bytes</text>
<rect class="d-wasm-soft" x="42" y="224" width="528" height="56" rx="7" />
<rect class="d-render-box" x="54" y="232" width="144" height="40" rx="5" />
<text class="d-label" x="126" y="250" text-anchor="middle">links</text>
<text class="d-small" x="126" y="265" text-anchor="middle">check URLs</text>
<line class="d-flow" x1="198" y1="252" x2="226" y2="252" marker-end="url(#hw7w-arr)" />
<rect class="d-render-box" x="228" y="232" width="150" height="40" rx="5" />
<text class="d-label" x="303" y="250" text-anchor="middle">metadata</text>
<text class="d-small" x="303" y="265" text-anchor="middle">head &amp; OG tags</text>
<line class="d-flow" x1="378" y1="252" x2="406" y2="252" marker-end="url(#hw7w-arr)" />
<rect class="d-render-box" x="408" y="232" width="150" height="40" rx="5" />
<text class="d-label" x="483" y="250" text-anchor="middle">sitemap</text>
<text class="d-small" x="483" y="265" text-anchor="middle">site routes</text>
<line class="d-flow" x1="570" y1="252" x2="596" y2="252" marker-end="url(#hw7w-arr)" />
<rect class="d-io-box" x="598" y="228" width="120" height="48" rx="6" />
<text class="d-label" x="658" y="249" text-anchor="middle">static files</text>
<text class="d-small" x="658" y="266" text-anchor="middle">tar / deploy</text>
<text class="d-muted" x="380" y="315" text-anchor="middle">neither per-route nor whole-site components receive filesystem or network access</text>
</svg>
<svg class="how-diagram-tall" viewBox="0 0 360 490" role="img" aria-labelledby="hw7t-title hw7t-desc">
<title id="hw7t-title">QIP Router applying the component model at per-route and whole-site scales</title>
<desc id="hw7t-desc">QIP Router runs route-selected Content recipes from source files to complete HTML, packages routed responses as application/warc, and runs whole-site components for links, metadata, and sitemap to produce static files without filesystem or network access.</desc>
<defs>
<marker id="hw7t-arr" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" orient="auto">
<path d="M0,1 L7,4 L0,7 Z" fill="var(--link)" />
</marker>
</defs>
<rect class="d-host-box" x="8" y="8" width="344" height="474" rx="10" />
<text class="d-title" x="180" y="30" text-anchor="middle">QIP Router (host)</text>
<rect class="d-mem-box" x="20" y="42" width="320" height="168" rx="8" />
<text class="d-accent" x="32" y="60">SCALE 1 · per route</text>
<rect class="d-io-box" x="76" y="70" width="208" height="36" rx="6" />
<text class="d-label" x="180" y="92" text-anchor="middle">source file (page.md)</text>
<line class="d-flow" x1="180" y1="106" x2="180" y2="130" marker-end="url(#hw7t-arr)" />
<rect class="d-wasm-soft" x="30" y="132" width="300" height="66" rx="7" />
<text class="d-small" x="180" y="149" text-anchor="middle">route-selected Content recipe</text>
<rect class="d-render-box" x="38" y="157" width="80" height="32" rx="5" />
<text class="d-small" x="78" y="177" text-anchor="middle">Markdown</text>
<line class="d-flow" x1="118" y1="173" x2="138" y2="173" marker-end="url(#hw7t-arr)" />
<rect class="d-render-box" x="140" y="157" width="80" height="32" rx="5" />
<text class="d-small" x="180" y="177" text-anchor="middle">fragment</text>
<line class="d-flow" x1="220" y1="173" x2="240" y2="173" marker-end="url(#hw7t-arr)" />
<rect class="d-render-box" x="242" y="157" width="80" height="32" rx="5" />
<text class="d-small" x="282" y="177" text-anchor="middle">full HTML</text>
<line class="d-flow" x1="180" y1="210" x2="180" y2="266" marker-end="url(#hw7t-arr)" />
<rect class="d-pill-accent" x="36" y="223" width="288" height="24" rx="12" />
<text class="d-accent" x="180" y="239" text-anchor="middle">responses as application/warc</text>
<rect class="d-mem-box" x="20" y="268" width="320" height="176" rx="8" />
<text class="d-accent" x="32" y="286">SCALE 2 · whole site</text>
<rect class="d-wasm-soft" x="30" y="296" width="300" height="66" rx="7" />
<text class="d-small" x="180" y="313" text-anchor="middle">whole-site WARC components</text>
<rect class="d-render-box" x="38" y="321" width="80" height="32" rx="5" />
<text class="d-small" x="78" y="341" text-anchor="middle">links</text>
<line class="d-flow" x1="118" y1="337" x2="138" y2="337" marker-end="url(#hw7t-arr)" />
<rect class="d-render-box" x="140" y="321" width="80" height="32" rx="5" />
<text class="d-small" x="180" y="341" text-anchor="middle">metadata</text>
<line class="d-flow" x1="220" y1="337" x2="240" y2="337" marker-end="url(#hw7t-arr)" />
<rect class="d-render-box" x="242" y="321" width="80" height="32" rx="5" />
<text class="d-small" x="282" y="341" text-anchor="middle">sitemap</text>
<line class="d-flow" x1="180" y1="362" x2="180" y2="390" marker-end="url(#hw7t-arr)" />
<rect class="d-io-box" x="76" y="392" width="208" height="38" rx="6" />
<text class="d-label" x="180" y="415" text-anchor="middle">static files (tar / deploy)</text>
<text class="d-small" x="180" y="465" text-anchor="middle">no component gets filesystem or network access</text>
</svg>
</figure>

The router can read the site tree because it is the host. A response recipe
sees the current response bytes. A whole-site component sees the WARC bytes
that the host deliberately supplies. Neither component receives filesystem or
network access.

See the [Router Specification](/docs/router-spec) for path resolution and
[Recipes](/docs/recipes) for selection, ordering, and whole-site processing.

## What QIP gives up

QIP deliberately gives up streaming I/O, network protocols, direct file I/O,
`async`/`await`, dynamic ambient access, and full operating-system APIs. Keep
work in normal host code when it needs live sockets, database connections,
background jobs, unbounded datasets, secrets, or native platform frameworks.

## Where to go next

- [QIP Component Contracts](/docs/component-contract) helps you choose the
  contract for a component.
- [Adopting QIP in React](/docs/adopting-qip-in-react) shows one component in
  Next.js Server and Client Components.
- [Architecture and boundaries](/docs/architecture-boundaries) explains where
  to put the boundary in a larger system.
- [Writing QIP Components in Zig](/docs/zig-components) shows how to build a
  component with fixed buffers and memory limits.

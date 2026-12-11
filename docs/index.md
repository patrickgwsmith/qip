# QIP docs

A QIP component is a self-contained **Core WebAssembly** module with zero host imports and a strict byte contract. Your host application writes bounded input bytes (plus optional numeric uniforms, or explicit time and input events for interactive views) into linear memory, calls a synchronous export such as `render(input_size)`, and reads back the output bytes and MIME type.

<style>
.qip-boundary-figure {
    margin: 1.25rlh 0;
    --diagram-surface: color-mix(in srgb, var(--text) 4%, var(--bg));
    --diagram-accent-bg: color-mix(in srgb, var(--link) 10%, var(--bg));
    --diagram-block: color-mix(in srgb, var(--link) 30%, #d94b4b);
    --diagram-wall: #b3261e;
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
    stroke-width: 1.5;
}

.qip-boundary-figure .d-sys-box {
    fill: var(--diagram-surface);
    stroke: var(--line);
    stroke-width: 1.25;
    stroke-dasharray: 4 3;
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
    font-size: 12px;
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
</style>

<figure class="qip-boundary-figure" id="component-boundary">
<svg class="qip-diagram-wide" viewBox="0 0 840 445" role="img" aria-labelledby="qip-boundary-title qip-boundary-desc">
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
<rect class="d-sys-box" x="200" y="4" width="440" height="40" rx="6" />
<text class="d-label" x="420" y="19" text-anchor="middle">host can access</text>
<text class="d-muted" x="420" y="35" text-anchor="middle">files, network, clock, env, secrets, syscalls</text>
<rect class="d-host-box" x="12" y="50" width="816" height="46" rx="8" />
<text class="d-label" x="420" y="69" text-anchor="middle">HOST</text>
<text class="d-muted" x="420" y="87" text-anchor="middle">browser/server/native/CLI/CI</text>
<rect class="d-wall-band" x="200" y="108" width="440" height="24" rx="6" />
<path class="d-wall-x" d="M244,116 L252,124 M252,116 L244,124 M588,116 L596,124 M596,116 L588,124" />
<text class="d-wall-text" x="420" y="124" text-anchor="middle">zero imports with zero host access</text>
<rect class="d-io-box" x="12" y="189" width="144" height="76" rx="7" />
<text class="d-label" x="84" y="231" text-anchor="middle">input bytes</text>
<line class="d-flow" x1="84" y1="96" x2="84" y2="187" marker-end="url(#qip-arrow-accent)" />
<text class="d-small" x="92" y="146">host writes</text>
<rect class="d-opt-box" x="12" y="277" width="144" height="52" rx="7" />
<text class="d-label" x="84" y="299" text-anchor="middle">uniforms</text>
<text class="d-small" x="84" y="317" text-anchor="middle">optional settings</text>
<rect class="d-wasm-box" x="200" y="144" width="440" height="261" rx="10" />
<text class="d-title" x="216" y="166">component.wasm</text>
<text class="d-small" x="624" y="166" text-anchor="end">isolated sandbox</text>
<rect class="d-mem-box" x="216" y="178" width="408" height="86" rx="7" />
<text class="d-small" x="228" y="195">linear memory</text>
<text class="d-small" x="612" y="195" text-anchor="end">fixed byte cap</text>
<rect class="d-buf-box" x="228" y="204" width="166" height="46" rx="5" />
<text class="d-label" x="311" y="224" text-anchor="middle">input buffer</text>
<text class="d-small" x="311" y="241" text-anchor="middle">input_ptr · cap</text>
<rect class="d-buf-box" x="446" y="204" width="166" height="46" rx="5" />
<text class="d-label" x="529" y="224" text-anchor="middle">output buffer</text>
<text class="d-small" x="529" y="241" text-anchor="middle">ptr, size · cap</text>
<rect class="d-render-box" x="266" y="277" width="308" height="52" rx="7" />
<text class="d-label" x="420" y="299" text-anchor="middle">render(input_size)</text>
<circle class="d-badge" cx="334" cy="295" r="7.5" /><text class="d-badge-num" x="334" y="298.5" text-anchor="middle">2</text>
<text class="d-small" x="420" y="317" text-anchor="middle">pure code · loops · SIMD · scratch</text>
<rect class="d-buf-box" x="216" y="337" width="408" height="56" rx="5" />
<text class="d-small" x="228" y="353">constants</text>
<text class="d-small" x="612" y="353" text-anchor="end">declared by the component</text>
<text class="d-accent" x="228" y="370">input MIME type</text>
<text class="d-accent" x="612" y="370" text-anchor="end">output MIME type</text>
<text class="d-small" x="228" y="385">e.g. text/markdown</text>
<text class="d-small" x="612" y="385" text-anchor="end">e.g. text/html</text>
<line class="d-flow" x1="326" y1="250" x2="326" y2="275" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="514" y1="277" x2="514" y2="252" marker-end="url(#qip-arrow-accent)" />
<line class="d-flow" x1="156" y1="227" x2="226" y2="227" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="178" y="219" text-anchor="middle">write</text>
<circle class="d-badge" cx="178" cy="200" r="7.5" /><text class="d-badge-num" x="178" y="203.5" text-anchor="middle">1</text>
<line class="d-flow-opt" x1="156" y1="303" x2="264" y2="303" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="178" y="295" text-anchor="middle">set</text>
<line class="d-flow" x1="612" y1="227" x2="682" y2="227" marker-end="url(#qip-arrow-accent)" />
<text class="d-step" x="662" y="219" text-anchor="middle">read</text>
<circle class="d-badge" cx="662" cy="200" r="7.5" /><text class="d-badge-num" x="662" y="203.5" text-anchor="middle">4</text>
<line class="d-flow-opt" x1="574" y1="303" x2="682" y2="303" marker-end="url(#qip-arrow-muted)" />
<text class="d-small" x="662" y="295" text-anchor="middle">reject</text>
<circle class="d-badge" cx="662" cy="276" r="7.5" /><text class="d-badge-num" x="662" y="279.5" text-anchor="middle">3</text>
<rect class="d-io-box" x="684" y="189" width="144" height="76" rx="7" />
<text class="d-label" x="756" y="231" text-anchor="middle">output bytes</text>
<line class="d-flow" x1="756" y1="189" x2="756" y2="98" marker-end="url(#qip-arrow-accent)" />
<text class="d-small" x="748" y="146" text-anchor="end">host reads</text>
<rect class="d-opt-box" x="684" y="277" width="144" height="52" rx="7" />
<text class="d-label" x="756" y="299" text-anchor="middle">or rejection</text>
<text class="d-small" x="756" y="317" text-anchor="middle">invalid input</text>
<text class="d-footer" x="420" y="431" text-anchor="middle">deterministic (same input → same output) · bounded memory · zero dependencies</text>
</svg>
<svg class="qip-diagram-tall" viewBox="-24 0 384 642" role="img" aria-labelledby="qip-boundary-title-m qip-boundary-desc-m">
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
<rect class="d-sys-box" x="0" y="4" width="336" height="40" rx="6" />
<text class="d-label" x="168" y="19" text-anchor="middle">host can access</text>
<text class="d-small" x="168" y="35" text-anchor="middle">files, network, clock, env, secrets, syscalls</text>
<rect class="d-host-box" x="-18" y="50" width="372" height="44" rx="8" />
<text class="d-label" x="168" y="68" text-anchor="middle">HOST</text>
<text class="d-small" x="168" y="85" text-anchor="middle">browser/server/native/CLI/CI</text>
<rect class="d-wall-band" x="50" y="100" width="300" height="24" rx="6" />
<path class="d-wall-x" d="M58,108 L66,116 M66,108 L58,116 M334,108 L342,116 M342,108 L334,116" />
<text class="d-wall-text" x="200" y="116" text-anchor="middle">zero imports with zero host access</text>
<line class="d-flow" x1="28" y1="94" x2="28" y2="150" marker-end="url(#qip-m-arrow-accent)" />
<text class="d-small" x="36" y="142">host writes</text>
<path class="d-flow" d="M6,565 L-6,565 L-6,96" marker-end="url(#qip-m-arrow-accent)" />
<text class="d-small" transform="translate(-12,330) rotate(-90)" text-anchor="middle">host reads</text>
<g transform="translate(0,14)">
<rect class="d-io-box" x="6" y="138" width="204" height="62" rx="7" />
<text class="d-label" x="108" y="173" text-anchor="middle">input bytes</text>
<rect class="d-opt-box" x="220" y="138" width="134" height="62" rx="7" />
<text class="d-label" x="287" y="164" text-anchor="middle">uniforms</text>
<text class="d-small" x="287" y="182" text-anchor="middle">optional settings</text>
<rect class="d-wasm-box" x="6" y="226" width="348" height="268" rx="10" />
<text class="d-title" x="188" y="246" text-anchor="middle">component.wasm</text>
<text class="d-accent" x="188" y="263" text-anchor="middle">constant MIME types</text>
<text class="d-small" x="188" y="278" text-anchor="middle">set by the component</text>
<rect class="d-mem-box" x="18" y="290" width="166" height="192" rx="7" />
<rect class="d-buf-box" x="28" y="302" width="146" height="54" rx="5" />
<text class="d-label" x="101" y="325" text-anchor="middle">input buffer</text>
<text class="d-small" x="101" y="342" text-anchor="middle">input_ptr · cap</text>
<text class="d-small" x="101" y="382" text-anchor="middle">linear memory</text>
<text class="d-small" x="101" y="398" text-anchor="middle">fixed byte cap</text>
<rect class="d-buf-box" x="28" y="416" width="146" height="54" rx="5" />
<text class="d-label" x="101" y="439" text-anchor="middle">output buffer</text>
<text class="d-small" x="101" y="456" text-anchor="middle">ptr, size · cap</text>
<rect class="d-render-box" x="208" y="320" width="134" height="134" rx="7" />
<text class="d-label" x="275" y="368" text-anchor="middle">render()</text>
<circle class="d-badge" cx="275" cy="343" r="7.5" /><text class="d-badge-num" x="275" y="346.5" text-anchor="middle">2</text>
<text class="d-small" x="275" y="388" text-anchor="middle">pure code</text>
<text class="d-small" x="275" y="404" text-anchor="middle">loops · SIMD</text>
<text class="d-small" x="275" y="420" text-anchor="middle">scratch</text>
<line class="d-flow" x1="101" y1="200" x2="101" y2="300" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="117" cy="213" r="7.5" /><text class="d-badge-num" x="117" y="216.5" text-anchor="middle">1</text>
<text class="d-step" x="129" y="217">write</text>
<line class="d-flow-opt" x1="275" y1="200" x2="275" y2="318" marker-end="url(#qip-m-arrow-muted)" />
<text class="d-small" x="283" y="217">set</text>
<line class="d-flow" x1="174" y1="338" x2="206" y2="338" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="208" y1="436" x2="176" y2="436" marker-end="url(#qip-m-arrow-accent)" />
<line class="d-flow" x1="101" y1="470" x2="101" y2="518" marker-end="url(#qip-m-arrow-accent)" />
<circle class="d-badge" cx="117" cy="506" r="7.5" /><text class="d-badge-num" x="117" y="509.5" text-anchor="middle">4</text>
<text class="d-step" x="129" y="510">read</text>
<line class="d-flow-opt" x1="275" y1="454" x2="275" y2="518" marker-end="url(#qip-m-arrow-muted)" />
<circle class="d-badge" cx="291" cy="506" r="7.5" /><text class="d-badge-num" x="291" y="509.5" text-anchor="middle">3</text>
<text class="d-small" x="303" y="510">reject</text>
<rect class="d-io-box" x="6" y="520" width="204" height="62" rx="7" />
<text class="d-label" x="108" y="555" text-anchor="middle">output bytes</text>
<rect class="d-opt-box" x="220" y="520" width="134" height="62" rx="7" />
<text class="d-label" x="287" y="546" text-anchor="middle">or rejection</text>
<text class="d-small" x="287" y="564" text-anchor="middle">invalid input</text>
<text class="d-footer" x="180" y="604" text-anchor="middle">deterministic (same input → same output)</text>
<text class="d-footer" x="180" y="620" text-anchor="middle">bounded memory · zero dependencies</text>
</g>
</svg>
</figure>

## A complete component in WebAssembly text

Here is a whole QIP component, written by hand in the WebAssembly text format. It uppercases ASCII `text/plain` and rejects any other byte. The numbered comments match the steps in the diagram.

```wat
(module
  ;; Fixed linear memory: one 64 KiB page that never grows
  (memory (export "memory") 1 1)

  ;; Constants declared by the component: input and output MIME types
  (data (i32.const 0) "text/plain")
  (func (export "input_content_type_ptr") (result i32) (i32.const 0))
  (func (export "input_content_type_size") (result i32) (i32.const 10))
  (func (export "output_content_type_ptr") (result i32) (i32.const 0))
  (func (export "output_content_type_size") (result i32) (i32.const 10))

  ;; ① write: the host writes input bytes here (input_ptr · cap)
  (func (export "input_ptr") (result i32) (i32.const 1024))
  (func (export "input_utf8_cap") (result i32) (i32.const 16384))

  ;; ④ read: the output buffer lives here (ptr, size · cap)
  (func (export "output_utf8_cap") (result i32) (i32.const 16384))

  ;; ③ reject: no failure detail, just the rejection bit
  (func (export "failure_modes_per_input_offset") (result i32) (i32.const 0))

  ;; ② render(input_size): uppercase ASCII, reject anything else
  (func (export "render") (param $size i32) (result i64)
    (local $i i32)
    (local $byte i32)
    (block $done
      (loop $next
        (br_if $done (i32.ge_u (local.get $i) (local.get $size)))
        (local.set $byte (i32.load8_u offset=1024 (local.get $i)))
        ;; ③ reject: set the top bit when a byte isn't ASCII
        (if (i32.ge_u (local.get $byte) (i32.const 0x80))
          (then (return (i64.const 0x8000000000000000))))
        ;; a–z becomes A–Z
        (if (i32.lt_u (i32.sub (local.get $byte) (i32.const 0x61)) (i32.const 26))
          (then (local.set $byte (i32.sub (local.get $byte) (i32.const 0x20)))))
        (i32.store8 offset=17408 (local.get $i) (local.get $byte))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $next)))
    ;; ④ read: return output pointer (high 32 bits) and size (low 32 bits)
    (i64.or
      (i64.shl (i64.const 17408) (i64.const 32))
      (i64.extend_i32_u (local.get $size))))
)
```

That is all a component is: exported memory, a few constant getters, and `render`. It has no imports, so it cannot reach anything but the bytes the host writes into it. It compiles to a 406-byte `.wasm`, and any host runs it:

```sh
wat2wasm upper-ascii.wat -o upper-ascii.wasm
printf 'hello, qip' | npx qipdo upper-ascii.wasm
# HELLO, QIP
printf 'héllo' | npx qipdo upper-ascii.wasm
# qipdo: step 1 upper-ascii.wasm rejected input
```

The `é` isn't ASCII, so `render` sets the rejection bit and `qipdo` exits with status 1 without writing any output.

The [Content Component Contract](/docs/content-component) defines each export and the result bits. [Writing QIP Components In Zig](/docs/zig-components) and [Building C Libraries As QIP Components](/docs/c-wasm-toolchains) produce the same exports from higher-level languages.

QIP is designed to embed inside an existing application, not replace it. Your app keeps files, databases, network requests, auth, concurrency, and platform UI. QIP isolates the bounded transforms, validators, encoders, renderers, and self-contained interactive views so they run identically in browsers, servers, native apps, CLI tools, and CI—and keep working for years with zero runtime dependencies.

## Purpose and philosophy

Most modern software gives every dependency ambient access to the process, filesystem, network, environment variables, and clock. Running untrusted data or AI-generated code inside that environment expands the blast radius to everything the process can touch.

QIP makes a deliberate narrowing trade: **plain Core WebAssembly with synchronous calls over bounded byte buffers**. QIP purposefully does not adopt WASI or the WebAssembly Component Model, and purposefully omits streaming I/O, network protocols, file I/O, `async`/`await`, and ambient operating-system APIs.

Giving those up unlocks five concrete goals:

1. **Quarantine without container overhead:** zero imports and fixed memory caps shrink what a component can reach to the exact bytes you pass in, making small modules safer to run even when generated by coding agents.
2. **Same bytes everywhere:** with no ambient clock, locale, filesystem, or host library, one `.wasm` binary produces byte-identical output across browsers, Node, Go, Rust, Swift, Python, Java, .NET, Ruby, CLI, and CI.
3. **Static verification before execution:** small, import-free Core WebAssembly lets hosts inspect a module before running it—checking core validity, strict instruction profiles, non-trapping divides, provably bounded loops, and memory-only state.
4. **Tests that outlive implementations:** because the contract is only `bytes + MIME -> bytes + MIME`, an executable Compliance oracle (`*.comply.wasm`) stays independent of the source language inside the box. Implementations in C, Zig, Odin, Rust, WAT, or WGSL can compete on speed, memory, and size and swap in place whenever every case passes.
5. **Zero dependency bitrot:** a compiled `.wasm` carries no runtime packages, so working components and pipelines keep producing the same output years later without package or OS upgrades.

## What these docs cover

These docs cover four things:

- **The QIP contract:** the component types and the rules hosts and components agree on, including Content, GUI and TUI components, time and events, uniforms, formats, hard limits, and compliance.
- **Hosts:** the browser custom elements such as `<qip-play>`, `<qip-edit>` and `<qip-tui>`, and the `qipdo`, `qipx`, `qiptui` and `qipgui` [command-line hosts](/docs/cli).
- **Running components in other languages:** embedding QIP components in JavaScript, Swift, Java, Python, Go, .NET and Ruby apps.
- **Authoring components:** writing components in Zig or C, building GUI and TUI components, testing, benchmarking, uniforms, and the router.

Individual components are not part of the docs. That includes analysis and debugging tools such as qipdb and `wasm-counts`. Each one has its own page with the other [tools](/tools). The native-source translators are the exception: [Translating To Native Source](/docs/qip-component-to-native) is in the docs because it is a way to run any component inside an application.

## Principles

- **Quarantined:** components run in a deterministic sandbox with zero access to the host: no filesystem, no network, no environment, no clock, and no secrets.
- **Synchronous and bounded:** every call runs synchronously over fixed byte capacities, with no streaming I/O and no `async`/`await` inside the module.
- **Reproducible:** same component, same input, uniforms, and events produce the same output bytes.
- **Portable:** the same `.wasm` runs in the browser, server, CLI, native apps, CI, mobile, and edge.
- **Inspectable:** small, import-free Core WebAssembly can be checked statically before a host executes it.
- **Replaceable:** independent `*.comply.wasm` test oracles outlive any single implementation, so modules can be rewritten or optimized in another language without changing the specification.
- **Immutable:** components are self-contained with no required dependencies, so once you have a working component it keeps working with no updates required.
- **Composable:** components pipe together by MIME type like Unix tools.
- **Agent-friendly:** small modules with explicit byte contracts are easier for humans and coding agents to generate, review, benchmark, optimize, and replace.

## Names in these docs

QIP is the portable standard of component contracts, documented in these pages.

[`qipdo`, `qipx`, `qiptui` and `qipgui`](/docs/cli) are the Node.js
command-line hosts for Content, TUI and GUI components, and Compliance oracles.
This repo also contains browser JavaScript hosts such as `<qip-edit>` and
`<qip-play>`, a Go host for repository and router workflows, and native
implementations such as Swift.

## QIP spec

Browse runnable components by kind: [text](/text), [image](/image),
[TUI](/tui), and [GUI](/gui).

If you want to send someone the current QIP spec, send them these pages:

- [QIP Component Contracts](/docs/component-contract): the component types, their execution models, maturity, and how hosts distinguish them.
- [Content Component Contract](/docs/content-component): one bounded call, exports, result bits, content types, and composition rules.
- [Recipes](/docs/recipes): how hosts validate a pipeline of Content components step by step, and the messages they print.
- [Time and Events](/docs/time-and-events): retained state, update transactions, event ordering, wake deadlines, and separate presentation.
- [GUI Components](/docs/gui-components): the composed KTX2 output and browser-host contract.
- [TUI Components](/docs/tui-components): the composed UTF-8, ANSI SGR, keyboard-input, and terminal-host contract.
- [Compliance oracles](/docs/comply): the Compliance oracle bridge, ordered oracle calls, memory ownership, and executable conformance checks.
- [Uniforms](/docs/uniforms): optional numeric component configuration and host application rules.
- [Hard Limits](/docs/hard-limits): the constrained WebAssembly subset QIP components should stay inside.
- [Formats and Encodings](/docs/formats): the MIME type and byte-format conventions that let components compose cleanly.

The current Tile and Form interfaces are evolving:

- The repository's `IMAGE.md` for Tile components.
- [Form ABI](/docs/form_abi) for Form components.

[`qipx` CLI](/docs/cli#qipx), [Router](/docs/router), [Recipes](/docs/recipes), and [Browser Elements](/docs/qip-elements) are reference implementation and tooling docs. They are useful when building with this repo, but they are not the core QIP component spec.

## Why Core WebAssembly

Core WebAssembly gives QIP a compact, stable execution target with wide runtime support in browsers, servers, mobile apps, and native binaries.

A normal execution component is a Core WebAssembly binary with explicit exports and zero imports. By default, QIP gives it no filesystem, network, environment, clock, or secrets. The host writes input bytes into component memory, calls a known synchronous export such as `render(input_size)`, then reads output bytes back. Compliance oracles use only the narrow `qip` oracle bridge documented in [Compliance oracles](/docs/comply); that bridge does not expose general host capabilities.

That shape gives the host a deterministic execution boundary: the same component bytes and input bytes produce the same output bytes. Components stay small enough to verify statically, test against independent oracles, benchmark, and replace when better code appears.

PDF/A, PDF/X, and PDF/UA are not replacements for PDF; they are constrained ways to use PDF for archiving, print exchange, and accessibility. QIP plays the same role for WebAssembly: every QIP component is a WebAssembly module, but not every WebAssembly module is a QIP component.

## Why not WASI

WASI and the WebAssembly Component Model help WebAssembly programs behave like portable command-line or server processes. That is the right shape when code needs file descriptors, streaming I/O, network protocols, clocks, randomness, environment variables, sockets, `async`/`await`, or a virtual filesystem.

QIP deliberately leaves all of those out. QIP is for components that should not hold OS or I/O capabilities. If a component transforms Markdown, validates UTF-8, encodes a PDF, renders an image tile, or draws an interactive frame, the host can fetch the data, pass the exact bytes in, and read bytes back out synchronously.

Giving up WASI, streams, and `async`/`await` means QIP is not a general application runtime. In exchange, QIP buys a tiny host surface that embeds in any language without an async runtime or WASI shim, deterministic byte-for-byte results across platforms, static bytecode checks before execution, and a narrow security boundary for untrusted or AI-generated code.

For the concrete runtime limits and static checkers, see [Hard Limits](/docs/hard-limits). For the boundary model, see [Architecture and boundaries](/docs/architecture-boundaries).

## Content-first, not file-first

QIP treats content as bytes with MIME types, not as files with special build-system meaning.

That is why recipes are selected by MIME type, why Content components can convert, assert, or refine bytes, and why our router works with `application/warc` instead of a particular static-file layout.

For example, `qip router warc -C ./site` produces an `application/warc` Web Archive. Another component can check for broken links, add extra endpoints, insert meta tags or stylesheets, and turn the archive into a static tarball to be deployed.

## Adopting QIP in an existing app

QIP fits into existing apps when a bounded transform should work identically across platforms, when you want a test suite that outlives any single implementation, or when untrusted or agent-generated code should run without filesystem, network, environment, or secret access.

Keep the app in charge of routing, auth, storage, concurrency, and product workflow. Move a deterministic transformation into a QIP component: render Markdown, validate HTML, normalize an identifier, transform an image, or generate a QR code. The component sees only the bytes the app passes in, and the app gets portable behavior it can verify by comparing output bytes.

**When not to use QIP:** keep code in normal host code when it needs streaming I/O, sockets or network protocols, direct file I/O, live database queries, `async`/`await` concurrency, unbounded datasets, secrets, or native platform UI frameworks.

See [Adopting QIP in React](/docs/adopting-qip-in-react) for a complete Next.js
Server Component and Client Component example.


<qip-main-layout>
<nav class="docs-sidebar" aria-label="Docs">
<ol>
<li><span class="docs-section"><a href="/docs/component-contract">QIP spec</a></span>
<ol>
<li><a href="/docs/content-component">Content Component</a></li>
<li><a href="/docs/recipes">Recipes</a></li>
<li><a href="/docs/time-and-events">Time And Events</a></li>
<li><a href="/docs/gui-components">GUI Components</a></li>
<li><a href="/docs/tui-components">TUI Components</a></li>
<li><a href="/docs/qipgui-sync-protocol">qipgui Shared Channel Protocol</a></li>
<li><a href="/docs/uniforms">Uniforms</a></li>
<li><a href="/docs/hard-limits">Hard Limits</a></li>
<li><a href="/docs/formats">Formats and Encodings</a></li>
<li><a hidden href="/docs/form_abi">Form ABI!</a></li>
<li><a href="/docs/comply">Compliance Oracles</a></li>
</ol>
</li>
<li><span class="docs-section">Why</span>
<ol>
<li><a href="/docs">Why QIP Exists</a></li>
<li><a href="/docs/how-it-works">How QIP Works</a></li>
<li><a href="/docs/architecture-boundaries">Architecture And Boundaries</a></li>
</ol>
</li>
<li><span class="docs-section">Running</span>
<ol>
<li><a href="/docs/cli">CLI</a></li>
<li><a href="/docs/qip-elements">Browser Elements</a></li>
<li><a hidden href="/docs/javascript-runner">JavaScript Renderer Annotated Source</a></li>
<li><a href="/docs/adopting-qip-in-react">Tutorial: Next.js</a></li>
<li><a href="/docs/running-in-javascript">Running In JavaScript</a></li>
<li><a href="/docs/running-in-swift">Running In Swift</a></li>
<li><a href="/docs/running-in-java">Running In Java</a></li>
<li><a href="/docs/running-in-python">Running In Python</a></li>
<li><a href="/docs/running-in-go">Running In Go</a></li>
<li><a href="/docs/running-in-dotnet">Running In .NET</a></li>
<li><a href="/docs/running-in-ruby">Running In Ruby</a></li>
<li><a href="/docs/qip-component-to-native">Translating To Native Source</a></li>
</ol>
</li>
<li><span class="docs-section">Making components</span>
<ol>
<li><a href="/docs/module-patterns">QIP Component Patterns</a></li>
<li><a href="/docs/zig-components">Writing QIP Components In Zig</a></li>
<li><a href="/docs/provable-loops">Provable Loops</a></li>
<li><a href="/docs/checking-components-with-lean">Checking Components With Lean</a></li>
<li><a href="/docs/c-wasm-toolchains">Building C Libraries As QIP Components</a></li>
<li><a href="/docs/benchmarking-components">Benchmarking Components</a></li>
<li><a href="/docs/empirical-optimization">Empirical Component Optimization</a></li>
<li><a href="/docs/tracing">Tracing</a></li>
<li><a href="/docs/interactive-rendering-performance">Interactive Rendering Performance</a></li>
<li><a href="/docs/timing-gui-render-layers">Timing GUI Render Layers</a></li>
<li><a href="/docs/testing-gui-components">Testing GUI Components</a></li>
</ol>
</li>
<li><span class="docs-section">Router</span>
<ol>
<li><a href="/docs/router">Router Overview</a></li>
<li><a href="/docs/router-tutorial">Build a Site and Blog</a></li>
<li><a href="/docs/router-spec">Router Specification</a></li>
<li><a href="/docs/recipes">Recipe Layout</a></li>
<li><a hidden href="/docs/visitor_router_abi_v0">Visitor Router ABI v0</a></li>
</ol>
</li>
</ol>
</nav>
<article class="docs-content"><slot></slot></article>
</qip-main-layout>

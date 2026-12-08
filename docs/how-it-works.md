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

```text
                   composable deterministic contract
               ┌───────────────────────────────────────┐
input bytes ──→ │    isolated imperative computation   │ ──→ output bytes
MIME type       │      mutable memory, loops, SIMD      │     MIME type
uniforms        └───────────────────────────────────────┘
```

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

```text
host                         component
 │                              │
 ├─ inspect capacities ────────→│
 ├─ copy input to input_ptr ───→│ memory
 ├─ set uniforms ──────────────→│
 ├─ render(input_size) ────────→│ compute
 │←──────── output pointer/size ┤
 └─ read exactly that range ───→│ memory
```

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

```text
page.md                 fragment HTML                 complete HTML
text/markdown           text/html                     text/html
     │                       │                             │
     ▼                       ▼                             ▼
┌──────────────┐       ┌──────────────┐              application
│ Markdown     │ ────→ │ page wrapper │ ──────────→  response, file,
│ renderer     │       │              │              or next stage
└──────────────┘       └──────────────┘
```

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

```text
time  0        120             455                  900
      │         │               │                    │
      S₀ ─────→ S₁ ───────────→ S₂ ───────────────→ S₃
                wake            user event           wake
```

The host opens an update at a time, supplies any uniform overrides, sends
events, and finishes the update. The component returns the next time at which
it wants to wake. An event can cause an earlier update.

Updating and rendering are separate operations:

```text
time or events ──→ update mutable state ──→ committed state
                                                  │
presentation uniforms ────────────────────────────┤
                                                  ▼
                                               render
                                                  │
                                                  ▼
                                        KTX2, text, ANSI, SVG…
```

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

```text
accepted input  ──→ successful output
invalid input   ──→ recoverable rejection
bad call/defect ──→ trap; discard instance
```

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

```text
source file
    │
    ▼
route-selected Content recipe
Markdown ──→ HTML fragment ──→ complete HTML
    │
    ▼
routed responses as application/warc
    │
    ▼
whole-site components
links ──→ metadata ──→ sitemap ──→ static files
```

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

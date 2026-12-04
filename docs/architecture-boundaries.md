# Architecture boundaries

QIP runs selected computations behind a narrow WebAssembly boundary inside a
normal application. The host supplies input bytes and uniforms, and may grant
Time and Events. The component returns output bytes. Run the code you trust
least where it can reach least.

QIP is not an application framework or a service boundary. Your application
keeps its routing, authentication, database, and deployment, and calls a
component where it would otherwise call a library function.

```text
host: authorize → query → bytes → [ QIP component ] → bytes → validate → store or respond
```

## Components get only what the host passes

A component is plain Core WebAssembly that runs synchronously over bounded byte
buffers. It has no WASI, filesystem, network, environment, clock, DOM,
database, or secrets. Its host imports define everything it can do, so review
becomes concrete: inspect the imports and the bytes supplied at each call.
Static bytecode checks can inspect a module before the host loads it; see
[Hard Limits](/docs/hard-limits).

Time is an input. The host passes `now_ms`, so tests supply exact instants
without a fake clock.

Isolation limits reach, not correctness. A component can still return malformed
JSON, wrong numbers, or unsafe HTML, use its full memory, or never finish.
Validate untrusted input before the component, and check output for its
destination afterwards.

## What goes in a component

A good component performs a finite operation with a clear input, output, and
failure policy: Markdown to HTML, image resizing, JSON formatting, QR codes,
GUI and TUI state machines, or Wasm validation. Use one when portability,
determinism, isolation, or exact testing justifies a byte boundary. Otherwise a
library call is simpler.

Prefer an existing format with a precise profile over passing a database handle
or object graph. See [Formats and Encodings](/docs/formats).

## Where components fit

- **A transform inside an application:** serialize, run a component pipeline,
  validate, and continue in normal code.
- **A content or whole-site pipeline:** QIP Router applies a recipe per
  response, then packages the site as WARC for whole-site components.
- **A render loop:** the host owns the clock, input, and surface; the component
  owns retained state. See [GUI Components](/docs/gui-components) and
  [TUI Components](/docs/tui-components).
- **Components that process components:** Wasm crosses the boundary like any
  other format. The host decides whether a returned module is trusted.

<h3 id="server-or-browser">Server or browser</h3>

The same component runs in either place. Run it on the server when the result
controls acceptance, authorization, billing, storage, or publication, or when
the input is private server data. Run it in the browser for previews, local
files, and low latency. A hybrid is cheap: preview in the browser, then run
again on the server for the canonical result.

## Your application keeps its authority

Routing, authentication, sessions, database access, filesystem and network
access, logging, and decisions about where output goes all stay in the host.
QIP reduces a component's blast radius; it does not replace your web security
controls.

- **CSRF:** authenticate, authorize, and check CSRF before invoking a
  component. Tokens belong to the host. Pass one in as an opaque input only if
  the component must render the whole form.
- **HTML and SVG:** treat them as active output. Escape for context, sanitize
  untrusted markup before insertion, and prefer `textContent` or pixels where
  they meet the requirement.

## What the boundary costs

The host serializes and copies bytes. Components need explicit capacities,
formats, and failure behavior. Host APIs need adapters, debugging crosses the
boundary, and Wasm artifacts must be built and versioned.

Keep work in host code when it needs streaming I/O, sockets, files,
`async`/`await`, live database access, secrets, platform UI APIs, or unbounded
memory. Do not split a coherent operation into many components just to add
boundaries.

## Checklist

1. What precise operation moves behind the boundary?
2. Which bytes, uniforms, Time, or Events does it receive?
3. Which output and failure states can it produce?
4. Where is input validated, and how is output checked for its destination?
5. What memory and execution limits apply?
6. Does the boundary justify the serialization, copying, and adapter code?

If the answers are short and testable, the boundary is at a useful level.

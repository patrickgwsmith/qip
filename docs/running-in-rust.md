# Running QIP in Rust

Rust can run a QIP component with the [Wasmtime](https://github.com/bytecodealliance/wasmtime) crate and a small wrapper around the QIP memory contract. The app loads the `.wasm` file from disk, writes UTF-8 input into its memory, calls `render`, and copies the UTF-8 output back into a `String`.

QIP uses *component* to mean a small unit that follows a QIP contract. A QIP component is currently a [WebAssembly Core module](https://webassembly.github.io/spec/core/), not a [WebAssembly Component Model](https://component-model.bytecodealliance.org/) component. Use Wasmtime's `Module` and `Instance` APIs, not `wasmtime::component::Component`. QIP components also have no WASI imports, so this example does not add `wasmtime-wasi` or expose host capabilities.

## Create the project

This example uses Rust 1.99 and Wasmtime 51:

```bash
cargo new markdown-example
cd markdown-example
cargo add wasmtime
```

Wasmtime publishes frequent major versions. Once the example works in your app, keep the tested version in `Cargo.lock`.

Download the component into the project root, or build it from this repository
with `make text/markdown/gfm-commonmark.0.31.2.wasm`:

```bash
curl -fLO https://qip.dev/text/markdown/gfm-commonmark.0.31.2.wasm
```

```text
markdown-example/
├── Cargo.toml
├── gfm-commonmark.0.31.2.wasm
└── src/
    └── main.rs
```

## Render Markdown

This example assumes a trusted GFM component that follows the QIP Content contract. Use an artifact you built, tested, or admitted through a controlled process. The wrapper checks caller-controlled input capacity; it does not validate arbitrary Wasm.

Errors are split by who caused them. `markdown_to_html` returns `Err` only for problems with the input or a trap: input larger than the component's capacity, input the component rejects, or a render that traps. A missing export, a wrong signature, or output outside memory means the wrong `.wasm` was bundled. That is a developer error, so the example panics instead of returning it.

Replace `src/main.rs`:

```rust
use std::fmt;

use wasmtime::{Engine, Instance, Memory, Module, Store, TypedFunc};

/// Errors caused by the input. A wrong or broken component panics instead.
#[derive(Debug)]
enum RenderError {
    InputTooLarge { size: usize, capacity: usize },
    Rejected,
    Trap(wasmtime::Error),
}

impl fmt::Display for RenderError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InputTooLarge { size, capacity } => {
                write!(
                    f,
                    "Markdown input exceeds component capacity: {size} > {capacity}"
                )
            }
            Self::Rejected => write!(f, "rejected input"),
            Self::Trap(error) => write!(f, "component trapped: {error}"),
        }
    }
}

impl std::error::Error for RenderError {}

struct MarkdownRenderer {
    store: Store<()>,
    memory: Memory,
    input_ptr: TypedFunc<(), u32>,
    input_utf8_cap: TypedFunc<(), u32>,
    render: TypedFunc<u32, u64>,
}

impl MarkdownRenderer {
    fn new(engine: &Engine, module: &Module) -> wasmtime::Result<Self> {
        let mut store = Store::new(engine, ());
        let instance = Instance::new(&mut store, module, &[])?;

        // A missing export or wrong signature means the wrong .wasm was
        // bundled: a developer error, not bad input, so stop.
        let memory = instance
            .get_memory(&mut store, "memory")
            .expect("component exports memory");
        let input_ptr = instance
            .get_typed_func(&mut store, "input_ptr")
            .expect("component exports input_ptr() -> i32");
        let input_utf8_cap = instance
            .get_typed_func(&mut store, "input_utf8_cap")
            .expect("component exports input_utf8_cap() -> i32");
        let render = instance
            .get_typed_func(&mut store, "render")
            .expect("component exports render(i32) -> i64");

        Ok(Self {
            store,
            memory,
            input_ptr,
            input_utf8_cap,
            render,
        })
    }

    fn markdown_to_html(&mut self, markdown: &str) -> Result<String, RenderError> {
        let source = markdown.as_bytes();

        let capacity = self
            .input_utf8_cap
            .call(&mut self.store, ())
            .map_err(RenderError::Trap)? as usize;
        if source.len() > capacity {
            return Err(RenderError::InputTooLarge {
                size: source.len(),
                capacity,
            });
        }
        let ptr = self
            .input_ptr
            .call(&mut self.store, ())
            .map_err(RenderError::Trap)? as usize;
        self.memory
            .write(&mut self.store, ptr, source)
            .expect("input buffer fits in component memory");

        let packed = self
            .render
            .call(&mut self.store, source.len() as u32)
            .map_err(RenderError::Trap)?;
        if packed >> 63 != 0 {
            return Err(RenderError::Rejected);
        }
        let start = ((packed >> 32) & 0x7FFF_FFFF) as usize;
        let size = (packed & 0xFFFF_FFFF) as usize;

        let output = &self.memory.data(&self.store)[start..start + size];
        Ok(std::str::from_utf8(output)
            .expect("component returns UTF-8")
            .to_owned())
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let engine = Engine::default();
    let module = Module::from_file(&engine, "gfm-commonmark.0.31.2.wasm")?;
    let mut renderer = MarkdownRenderer::new(&engine, &module)?;

    let markdown = "# Project status

| Feature | Status |
| --- | --- |
| Rust host | Ready |

- [x] Load the component from disk
- [x] Render **GFM**
";

    print!("{}", renderer.markdown_to_html(markdown)?);
    Ok(())
}
```

Run it from the project root, so the relative `.wasm` path resolves:

```bash
cargo run
```

The output is HTML:

```html
<h1>Project status</h1>
<table>
<thead>
<tr>
<th>Feature</th>
<th>Status</th>
</tr>
</thead>
<tbody>
<tr>
<td>Rust host</td>
<td>Ready</td>
</tr>
</tbody>
</table>
<ul>
<li><input checked="" disabled="" type="checkbox"> Load the component from disk</li>
<li><input checked="" disabled="" type="checkbox"> Render <strong>GFM</strong></li>
</ul>
```

## How the boundary maps to Rust

The loader is runtime-specific; the QIP calls are not:

1. `Module::from_file` compiles the WebAssembly Core module from local bytes.
2. `Instance::new(&mut store, module, &[])` instantiates it with no imports.
3. `get_typed_func` checks each export's signature once. Wasm `i32` maps to
   `u32` and `i64` to `u64`, so `render`'s packed result needs no sign handling.
4. Rust checks the UTF-8 byte length against `input_utf8_cap()`. A `&str` is
   already UTF-8, so there is no encoding step.
5. `memory.write` copies those bytes to `input_ptr()`.
6. `render(input_size)` returns the rejection bit, output pointer, and size in
   one packed `i64` value.
7. Rust borrows the accepted range from `memory.data` and copies it into a
   `String`.

This wrapper trusts the known-valid GFM component and checks only the
caller-controlled input size. A host accepting arbitrary Wasm has a different
validation boundary; see [Known And Untrusted
Components](/docs/content-component#known-and-untrusted-components).

## Traps and reuse

If `render` traps, the call returns `Err` and the example wraps it in
`RenderError::Trap`. Treat that render as failed and do not read the output
buffer; it may contain stale or partial bytes. Drop that `MarkdownRenderer` and
create a new one from the same `Module` before another render.

The example compiles the module once and keeps one instance. `Module` is
`Send + Sync` and cheap to clone, so share it across threads. A `Store` owns the
instance's mutable memory, and `markdown_to_html` takes `&mut self`, so the
borrow checker already prevents two renders on one instance at the same time.
For concurrent requests, put a renderer behind a `Mutex`, or give each thread or
worker its own `MarkdownRenderer` built from the shared `Module`.

## Run untrusted Wasm through the QIP host

Core Wasm validation does not establish the QIP contract. Use the `qip` CLI
for a module whose exports and behavior you do not trust. The host checks the
component contract and returned output range and capacity. It rejects memory
growth by default.

Install the Go QIP CLI and put `$(go env GOPATH)/bin` on `PATH`:

```bash
go install github.com/royalicing/qip@latest
```

This separate example runs `./component.wasm`, passes stdin and stdout through,
and returns an error if the host call fails. It allows 64 MiB of Wasm linear
memory and kills the subprocess after five seconds, since `qip` has no execution
timeout of its own:

```rust
use std::process::Command;
use std::thread::sleep;
use std::time::{Duration, Instant};

fn main() -> std::io::Result<()> {
    let mut child = Command::new("qip")
        .args(["run", "--max-memory", "67108864"])
        .args(["--capacities-must-fit", "./component.wasm"])
        .spawn()?;

    let deadline = Instant::now() + Duration::from_secs(5);
    let status = loop {
        if let Some(status) = child.try_wait()? {
            break status;
        }
        if Instant::now() >= deadline {
            child.kill()?;
            child.wait()?;
            return Err(std::io::Error::other("qip timed out"));
        }
        sleep(Duration::from_millis(10));
    };
    if !status.success() {
        return Err(std::io::Error::other(format!("qip failed: {status}")));
    }
    Ok(())
}
```

The host uses the module's declared content types; this example does not
assume the output is HTML. Contract checks do not prove that the module
performs the intended transform. The memory limit covers Wasm linear memory,
not the whole host process. See [Hard limits](/docs/hard-limits) for the checks
and their limits. Hosting untrusted Wasm in process requires these validation
and resource controls before using the direct call flow. Wasmtime's own fuel,
epoch interruption, and `StoreLimits` can bound time and memory in process, but
they do not check the QIP contract.

## When to use something else

Keep ordinary Rust code in charge of database access, HTTP calls, authentication, logging, async tasks, and application workflow. QIP fits the deterministic Markdown-to-HTML step. If the transform is already a Rust crate you trust and only Rust hosts will use it, calling the crate directly is simpler; QIP pays off when the same `.wasm` must give identical bytes in Rust and in other hosts.

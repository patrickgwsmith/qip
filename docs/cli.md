# Command-Line Hosts

Five command-line hosts run QIP components. Every one has a Node.js version, which requires Node.js 22 or newer and has no runtime dependencies. `qipx` also has a Rust version, built on Wasmtime.

| Command | Language | Runs | Use it to |
| --- | --- | --- | --- |
| [`qipdo`](#qipdo) | Node.js | A chain of [Content components](/docs/content-component) | Transform input into output, like a Unix pipe. |
| [`qipx`](#qipx) | Node.js, Rust | Content and [TUI components](/docs/tui-components), and [Compliance oracles](/docs/comply) | Run, dry-run, benchmark and check components from one tool. |
| [`qipok`](#qipok) | Node.js | Content components, files or directories, and [Compliance suites](/docs/comply) | Check components follow the Content ABI and pass their suites, as `qipx comply` does. |
| [`qiptui`](#qiptui) | Node.js | One TUI component, or one plain-text Content component | Use an interactive text component in a terminal. |
| [`qipgui`](#qipgui) | Node.js | One [GUI component](/docs/gui-components), plus optional transforms | Use a pixel-based component in a terminal with Kitty graphics. |

`qipdo` and `qipx run` behave the same: they share a test suite with the Rust `qipx`. Pick `qipdo` when you only need to run pipelines, and `qipx` when you also want to benchmark or check compliance.

## Shared Conventions

### Components and hosts

Components are `.wasm` paths. A dotted DNS name such as `qip.dev` before the first component is a host. When a relative `.wasm` path doesn't exist locally, the CLI downloads the same path from each host in order over HTTPS:

```sh
printf '# Hello\n' | npx qipdo qip.dev text/markdown/gfm-commonmark.0.31.2.wasm
```

A host is a dotted ASCII DNS name with an optional port. Do not include `https://`, credentials, a path, a query or a fragment. IP addresses and `localhost` are not supported.

An existing local file always wins. `qipdo` and `qipx` save each download at its relative path, so later runs stay local. They create missing parent directories but never replace an existing file. `qiptui` and `qipgui` keep downloads in memory for that run only, and also accept a hosted path such as `qip.dev/tui/calendar-gregorian.wasm`.

Only missing, safe relative paths that end in `.wasm` can use a host. Absolute paths, `..` segments, backslashes, queries, fragments and local directories are never fetched. The same rules apply to components and `--suite` oracles given to `comply`.

Hosts are tried in order. The CLI moves to the next host after a connection or TLS failure, a timeout, HTTP 404 or 410, or HTTP 5xx. Any other HTTP error stops resolution. So does a response that is not valid for its command; it is not saved. This stops a later mirror from hiding a bad first host.

Downloads have a 16 MiB limit, a 30-second timeout, and follow at most two redirects within the same HTTPS origin. A redirect to another origin stops resolution. Naming a host trusts it to supply executable component bytes, and each fallback host learns every component path requested from it.

### Input

| Option | Effect |
| --- | --- |
| `-i <path>` | Read input from a file. `-i -` reads piped stdin. |
| `-F name=value` | Add a UTF-8 field to a `multipart/form-data` input. |
| `-F name=@path` | Add a file's bytes, with its basename as the filename. |
| `-F 'name=<path'` | Add a file's bytes as a regular field, without a filename. |

With no input option, `qipdo` and `qipx run` read stdin. `--form` is an exact alias for `-F`. `qipgui` accepts `-i` but not `-F`.

### Multipart input

Repeated `-F` options build one `multipart/form-data` input:

```sh
npx qipdo -F mode=step -F component=@examples/counter.wasm \
  multipart/form-data/form-data-to-tar.wasm > debugger-input.tar
```

`@path` sends only the final path segment as `filename`. Quote arguments that contain `<` in a shell. `@-` and `<-` read one field from stdin; `@-` sends `filename="-"` and `<-` does not. Only one field may read stdin, and TUI mode allows neither because stdin carries keys.

Combine `-i` with `-F` to build `multipart/related` instead. The `-i` bytes are the root part. The first component must declare a canonical `multipart/related` input type, and its `type` parameter sets the root part's `Content-Type`. Give each other part as `name=@path;type=<content-type>` or `@path;type=<content-type>`; the name only identifies the option in errors and is not written to the body:

```sh
npx qipdo -i logo.svg -F 'font=@Inter-Regular.ttf;type=font/ttf' component.wasm
```

Go `qip`, Node.js `qipx` and `qipdo`, and Rust `qipx` produce byte-identical bodies. They keep flag order, use `Content-Type: application/octet-stream` for `@` fields unless `;type=` sets it, use CRLF framing, and use the component contract's default boundary, `uuid-00000000-0000-0000-0000-000000000000`. See [Multipart related](/docs/content-component#multipart-related).

Field names and filenames must be printable ASCII without quotes or backslashes. Every host rejects a part body that contains the boundary as a delimiter line. To inspect the complete body, run it through `bytes/identity.wasm`.

### Uniforms

`-u name=value` sets a [uniform](/docs/uniforms) on the component just before it:

```sh
npx qipdo -i input.txt text-to-bmp.wasm -u cols=80 -u leading=16 -o output.bmp
```

Each value is parsed for the setter's parameter type. Integers accept decimal or `0x` hex. A fractional, out-of-range or overflowing value is an error; it is never truncated, wrapped or rounded.

### Checks before running

Every CLI rejects a module before running it unless it stays inside the [hard limits](/docs/hard-limits): no imports, a finite unshared memory maximum, no `memory.grow`, no start function, only Strict Wasm Profile opcodes, and static Content ABI getters. A chain is also checked before anything runs: each component's input type must match the output type of the one before it.

The memory limits differ. `qipdo`, `qipx` and `qipok` take `--max-memory <bytes>`, `qiptui` allows up to 256 MiB, and `qipgui` allows up to 1 GiB per component so it can run large rasterizers.

## qipdo

`qipdo` runs Content components left to right. Each component's output becomes the next one's input:

```sh
echo '<b>hi</b>' | npx qipdo qip.dev text/html/html-escape.wasm
npx qipdo qip.dev -i page.md text/markdown/markdown-basic.wasm -o page.html
```

| Option | Effect |
| --- | --- |
| `-o <path>` | Write output to a file instead of stdout. |
| `--dry-run` | Check the chain without reading input or rendering. |
| `--strict-capacities` | Fail before running when a step's output capacity exceeds the next step's input capacity. Without it, a run fails only if the real output doesn't fit. |
| `--max-memory <bytes>` | Reject modules that declare more memory. |

## qipx

`qipx` runs Content components and also covers the rest of a component's life cycle:

| Subcommand | Use |
| --- | --- |
| `run` | Run a Content component pipeline, as `qipdo` does. |
| `dry run` | Show every source a component could load from, and validate the pipeline without network requests. |
| `tui` | Run one TUI component, with optional Content transforms after it. |
| `bench` | Compare warmed components on the same input. Every candidate must return the same bytes. |
| `comply` | Check the Content ABI and run Compliance oracles. |

```sh
printf 'rgb(101, 79, 240)' | npx @qip.dev/qipx qip.dev run text/rgb-to-hex.wasm
npx @qip.dev/qipx qip.dev comply text/rgb-to-hex.wasm --suite oracles/rgb-to-hex.comply.wasm
```

Hosts go before the subcommand, and `-u` options follow the component they configure. Run `npx @qip.dev/qipx --help` for the current options.

`dry run` uses the same source planner as `run` but stops before the network. It prints every source each component could load from, observes local files, and validates the components that are already present. It makes no DNS or HTTPS requests, creates no directories, reads no input, calls no `render` and writes no output:

```sh
npx @qip.dev/qipx qip.dev mirror.example dry run text/markdown/gfm-commonmark.0.31.2.wasm
```

```text
Sources:
  0  local  text/markdown/gfm-commonmark.0.31.2.wasm
  1  https  https://qip.dev/text/markdown/gfm-commonmark.0.31.2.wasm
  2  https  https://mirror.example/text/markdown/gfm-commonmark.0.31.2.wasm

Resolution:
  0  missing
  1  unexamined
  2  unexamined

Validation:
  text/markdown/gfm-commonmark.0.31.2.wasm: deferred (local file missing)
Pipeline compatibility: deferred (1 component missing locally)
```

`bench` runs on Node.js/V8 or Bun/JavaScriptCore. See [Benchmarking Components](/docs/benchmarking-components) for reading its results.

`qipx` does not serve router projects or run GUI components. Use [`qip-router`](/docs/router) and [`qipgui`](#qipgui) for those.

The Rust `qipx` has the same subcommands and runs Wasm with Wasmtime. Build it from a checkout with `make qipx-rust`, then run `rust/qipx/target/debug/qipx`.

## qipok

`qipok` checks that Content components are ok: that they follow the Content ABI and the Strict Wasm Profile, and that they pass any [Compliance suites](/docs/comply) you give it. It is `qipx comply` without the subcommand, and shares its test suite with `qipx comply` and the Rust `qipx`.

```sh
npx qipok text/hello.wasm
npx qipok text/ --max-memory 16777216
npx qipok qip.dev text/cve.wasm --suite compliance/cve.comply.wasm
```

Each check prints `PASS` or `FAIL`, then a summary such as `pass=2 fail=0 total=2`. `qipok` exits 1 if any check fails. A directory is searched for `.wasm` files, without following symlinks.

| Option | Effect |
| --- | --- |
| `--suite <suite.wasm>` | Also run a Compliance suite on each component. Repeatable. |
| `--seed <n>` | Seed suites that export `uniform_set_seed`. Without it, each such suite gets a random seed, reported in the summary so you can repeat the run. |
| `--max-memory <bytes>` | Reject components that declare more memory. |

## qiptui

`qiptui` runs one component in a terminal and redraws it after each key, resize or wake deadline:

```sh
npx qiptui qip.dev/tui/calendar-gregorian.wasm
npx qiptui qip.dev -F 'input=Hello' -F component=@text/wc.wasm tui/qipdb.wasm
```

It accepts:

- **TUI components**, which receive keys and updates as described in [TUI Components](/docs/tui-components).
- **Plain-text Content components** that take UTF-8 `text/plain` input and export no events. `qiptui` adds an editable text field above the output and re-renders on every edit, so a search component becomes a live search. Up and Down change `active_index` when the component supports it.

`qiptui` runs one component with no transforms after it. Use `qipx tui` for a chain. When stdin carries input (`-i -` or `-F name=@-`), keys are read from the terminal on stderr instead. `Ctrl-C` exits and restores the terminal.

## qipgui

`qipgui` shows a GUI component in a terminal that supports the [Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/) and pixel mouse reports, such as kitty, Ghostty and WezTerm. Each KTX2 frame is sent to the terminal as an image, and mouse clicks and drags become `pointer_event` calls:

```sh
npx qipgui qip.dev/gui/calculator.wasm
npx qipgui qip.dev --size fill gui/paint.wasm
```

Components after the first transform each frame, and the last one must output KTX2 `R8G8B8A8_SRGB`. Only the first component receives keys, pointer events and updates. This lets an SVG component run through a rasterizer:

```sh
npx qipgui qip.dev gui/klondike.wasm \
  image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm -u background_color_rgba=0xffffffff
```

Transforms are assumed only to scale the frame, so clicks are mapped back to the first component's own size.

| Option | Effect |
| --- | --- |
| `--size auto\|native\|fill` | Show pixels 1:1, shrinking to fit the window (`auto`, the default), always 1:1 (`native`), or scaled to fill the window (`fill`). |
| `--transport direct\|zlib\|file` | Send frames as base64 RGBA (`direct`, the default), as compressed RGBA (`zlib`), or through a temporary file. `file` only works when the terminal runs on the same machine. |
| `--stats` | On exit, print the frame rate, render and encode times, bytes per frame, and input-to-frame latency. |

`qipgui view <channel-url>` and `qipgui edit <channel-url>` join a shared channel, where everyone runs the same component and sees the same state. Unlike every other form, they use the network while they run: the channel's server chooses the component. `view` only watches and never sends input. `edit` sends your keys and pointer events to the server, and asks before starting unless you pass `--yes`. `node tools/qipgui-channel-server.mjs gui/calculator.wasm` starts a local test server and prints a `view` and an `edit` command. The [qipgui shared channel protocol](/docs/qipgui-sync-protocol) specifies how the server orders input and how clients replay it.

The [qipgui README](https://github.com/royalicing/qip/blob/main/npm/qipgui/README.md) has measured frame costs and what's still to verify in real terminals.

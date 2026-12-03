# Resolving A Router Path In The QIP Interpreter

`qip-router-get.wasm` does what `qip-router get` does, as a Content component.
It takes a whole site and a request path, resolves the path as the
[router](/docs/router-spec) does, and returns the HTTP response. Every recipe
runs in the bounded Zig interpreter that
[`qip-content-interpreter.wasm`](/docs/qip-content-interpreter) uses, so the
result needs no host runtime beyond the one running this component.

```sh
make -j application/wasm/qip-router-get.wasm

node tools/site-to-multipart.mjs site > site.multipart
qipx run -F site=@site.multipart -F :path=/docs/router application/wasm/qip-router-get.wasm
```

The output is `message/http`: the status line, headers, a blank line and the
body. Every status is a response, so a redirect shows its `Location` and a 404
shows its body.

There are three components, all taking the same request:

| Component | Output | Content type | 400 or more |
| --- | --- | --- | --- |
| `qip-router-get.wasm` | The whole response | `message/http` | Output as a response |
| `qip-router-get-body.wasm` | The body alone | `application/octet-stream` | Rejected with mode 2 |
| `qip-router-head.wasm` | The response head | `message/http` | Output as a response |

`qip-router-get-body.wasm` writes what `qip-router get -C site /docs/router`
writes, byte for byte:

```sh
qipx run -F site=@site.multipart -F :path=/docs/router application/wasm/qip-router-get-body.wasm > router.html
```

The request has two multipart fields:

- `site` is the site root, with its `_recipes`, `_components` and `_elements`
  directories, as a `multipart/form-data` body with one part per file. Each
  part is named by its path with a leading `/`, such as `/docs/index.md`. The
  body must start with its `--boundary` line, which is where the component
  reads the boundary from. Names are taken literally, with no
  percent-decoding, and must not repeat. Part order doesn't matter, and
  `filename` and `Content-Type` are ignored.

  `tools/site-to-multipart.mjs` writes one: it follows symlinks, includes
  every `.wasm` in `_components` along with the component source files that
  [`/_components.multipart`](/docs/router-spec) includes (no hidden paths,
  Cargo `target/` folders or files over 1 MiB), sorts the parts, and uses the
  same hash-derived boundary as the router's
  [source multipart](/docs/router-spec), so the same files always give the
  same bytes.
- `:path` is the request target, such as `/docs/router` or `/docs/?q=1`. It
  must start with `/`. The name follows HTTP/2's `:path` pseudo-header.

The site is nested as one field rather than spread across the request, so a
site file can never collide with `:path`, and the outer body keeps QIP's usual
`uuid-` boundary while the site keeps its own. Because `qipx` reads a field from
stdin, the site can also be piped in: `-F site=@- -F :path=/docs/router`.

## HEAD

`qip-router-head.wasm` takes the same request and outputs only the response
head: the status line, headers and the blank line that ends them. Its output is
exactly the start of what `qip-router-get.wasm` writes, and `Content-Length`
gives the length of the body a GET would send.

```sh
make -j application/wasm/qip-router-head.wasm
qipx run -F site=@site.multipart -F :path=/docs/router application/wasm/qip-router-head.wasm
```

As with HTTP HEAD, the body is still built to find its length and final
`Content-Type`, so a recipe page costs as much as a GET. Error statuses such as
404 are output rather than rejected, as with `qip-router-get.wasm`. The other
failure modes are the same.

All three components are thin roots over `application/wasm/lib/qip-router.zig`, which
holds the router. They differ only in what they output.

## Whole-site WARC

`qip-router-warc.wasm` builds the whole site as one transformed WARC, like
`qip-router warc -C site`. Its request has only the `site` field:

```sh
make -j application/wasm/qip-router-warc.wasm
qipx run application/wasm/qip-router-warc.wasm -F site=@site.multipart > site.warc
```

It writes one response record per route, component and element, in the same
order as the Node router, with each page's content recipes and server-rendered
blocks applied. Then the site's `application/warc` recipes run once over the
whole archive, so routes that only a whole-site build makes, such as
`/sitemap.xml`, are included. A root `CNAME` file sets the records' origin to
`https://<domain>`. Content filters, `--host` and `--check-kindred` aren't
supported. Like the Node router, it rejects a file whose canonical path no route
serves, such as `a%20b.txt`, with mode 1.

On this site the output is byte-identical to `npx qip-router warc`: 1,257
records, 84.7 MB. It takes about 77 seconds, against about 1.3 seconds for the
Node router. Content recipes for every route take about 11 seconds of that, and
the `application/warc` recipes the rest, most of it in
`10-add-open-graph-image-inter-png`.

Unlike the other router components, `qip-router-warc.wasm` is built with
`-O ReleaseFast` and SIMD. That makes it about 300 KB rather than 170 KB, and
brings this build down from about 110 seconds.

The whole site needs about 2.5 trillion instructions, so the budget is set in
millions with `instruction_budget_millions`. The default is ten million, which
is ten trillion instructions. The archive can be up to 256 MiB, the input size
the site's WARC recipes accept. Mode 2 is never used.

All four components are thin roots over the same library.

## View source

The router has no `/view-source` of its own. Instead,
[`site-multipart-add-view-source.wasm`](/multipart/form-data/site-multipart-add-view-source.wasm)
adds view-source pages to the site multipart before it is routed:

```sh
node tools/site-to-multipart.mjs site |
  qipx run multipart/form-data/site-multipart-add-view-source.wasm > site.multipart
qipx run -F site=@site.multipart -F :path=/view-source application/wasm/qip-router-get.wasm
```

It keeps every part and appends, with the same boundary:

- `/view-source/index.html`, served at `/view-source`. It lists the Markdown
  content files, the recipe files and the components, and its bytes match the
  Go router's `--view-source` index.
- A copy of each `_recipes` file at `/view-source/recipes/<path>`, and of each
  component source file at `/view-source/components/<path>`. Hidden paths,
  Cargo `target/` folders and files over 1 MiB are left out. Components link to
  their `.wasm` route instead of a copy.

The index needs no request path, so the pages are the same for every request.
They are ordinary site files, so the site's recipes apply to them: the index
goes through the `application/warc` layer like any page, and a Markdown source
also gets a rendered pretty route, while its `.md` route stays raw. It rejects a
site that already has a `/view-source/` file. On this site the copies add about
23 MB, giving a 121 MB site, which still fits the 128 MiB input.

## What it resolves

The component follows the Node router, `npx qip-router`:

- Canonical-path redirects, such as `/docs/` to `/docs`, and `400` for a path
  that does not decode.
- Source and pretty routes, `index` pages, and duplicate-route detection.
- Content recipe chains selected by source MIME, including the raw Markdown
  source route such as `/docs/router.md`.
- Component assets from `_components`, and element modules from `_elements`
  with their `text/javascript` chain.
- Server-rendered partial blocks (`<?start ...?>...<?end?>`) in `200 OK` HTML
  content pages, after content recipes and before the `application/warc` layer.
- The `application/warc` layer for content routes, with the target's
  [Kindred Routes](/docs/router-spec#application-warc-recipes): parent pages, static
  dependencies of the target HTML and element entrypoints. It also adds and
  checks `WARC-Payload-Digest` after each recipe.

It does not resolve routes that only a whole-site WARC build creates, such as
`/sitemap.xml`; those return `404`. It has no `--include` or `--exclude`
filters. Like the Go router, it rejects a site with a `_wasm_checks` directory
rather than serve modules it has not checked.

## Server-rendered partial blocks

In any `200 OK` `text/html` content response, the router replaces
each `<?start ...?>...<?end?>` block with the output of its component pipeline
before building the WARC archive. Each step runs directly in the top-level
interpreter alongside content and WARC recipes, so nested interpreters are not
used. Blocks inside HTML comments and raw-text elements (`script`, `style`,
`textarea`, `iframe`, and similar tags) are left untouched.

The example below renders a fiscal-quarter CSV file into a bar chart with a
rolling mean overlay:

```html
<?start name="sales" alt="Quarterly sales"?>
  <qip-input src="/data/sales.csv"></qip-input>
  <qip-step name="bars" src="/text/csv/fiscal-quarter-csv-to-svg-bars.wasm"
            data-uniform-bar_color_rgba="0x2563ebff"></qip-step>
  <qip-step name="mean" src="/image/svg+xml/svg-bars-add-rolling-mean.wasm"
            data-uniform-window_size="2"></qip-step>
<?end?>
```

Every `<?start` needs a non-empty `name`, unique on the page; it identifies
the block, as in Declarative Partial Updates. `alt` is the only other
attribute. An `<?end?>` without a matching `<?start` is an error.

Inside a block:

- **Input (zero or one):** `<qip-input src="/path">` reads a file from the
  archive (or a `data:` URL). A site route gives the file as written, before
  any content recipe, so `src="/notes.md"` and `src="/notes"` both give the
  Markdown source, not the page. `<qip-input>text</qip-input>` and
  `<input type="hidden" name="input" value="...">` supply inline UTF-8 text. An
  optional `type` attribute overrides the initial media type.
- **Steps (one or more):** each `<qip-step>` runs in order. For one component,
  set `src` and `data-uniform-<key>` attributes directly on `<qip-step>`. For
  ordered fallback alternatives, omit `src` and list child `<source>` elements
  inside `<qip-step>`: the router tries each `<source>` until one accepts the
  input, and `<source>` uniforms override step-level defaults.
- **Output:** `text/html` output splices directly into the page; `image/*`
  output becomes `<img src="data:<media-type>;base64,...">` (forwarding any
  `alt` attribute from `<?start ...?>`); other valid UTF-8 output is
  HTML-escaped as text. Non-UTF-8 binary output without an `image/*` media type
  rejects, and so does `alt` on a block whose output is not an image.

Malformed blocks, missing routes, mismatched media types, invalid uniforms,
traps, and rejections fail closed with mode 3 (component failure), mode 4
(budget exhausted), or mode 6 (invalid HTML). Because this runs before the
`application/warc` layer, parent layouts and WARC recipes see the rendered
markup. Kindred Routes come from the page as authored, before its blocks are
rendered: a block's `<qip-input src>` and `<qip-step src>` files are included,
but links that a component writes into its output are not.

In this component, each block runs again on every request; nothing is cached
between blocks or requests. The Node router (`npx qip-router`) also renders
blocks, and caches each pipeline's result by its input and module bytes, so a
block in a parent layout runs once rather than once per child page. The Go
router does not implement `<?start ...?>` blocks yet.

### Compliance oracle

`compliance/qip-router-partial-blocks.comply.wasm` is the
[Compliance oracle](/docs/comply) for these blocks. It declares 98 cases, and
`qip-router-get-body.wasm` passes them all:

```sh
qip comply application/wasm/qip-router-get-body.wasm --suite compliance/qip-router-partial-blocks.comply.wasm
```

Each case is a whole request for that component: a small multipart site and
a `:path`. A case either expects the exact response body or expects the request
to be rejected. The cases cover each input form, step order, uniforms,
`<source>` alternatives, media types, the three output forms, where a block
is and is not recognised (text `<`, apostrophes, attribute values, comments,
raw-text elements, other processing instructions), every malformed block, and
missing or failing steps.

The expected bytes are written by hand, and the steps are WAT components of a
few lines each in `compliance/qip-router-partial-blocks-fixtures/`, such as
one that returns its input and one that appends a digit. No case depends on
what a real recipe happens to output.

The oracle is also the test corpus for the Go and Node routers. An adapter
binds the oracle's `must_render_exactly` and `must_reject` imports, writes
the files of each request's `site` into a folder, asks its router for
`:path`, and returns the
body. A router error is a rejection. The Node router passes all 98 cases
through the adapter in `test/qip-router-partial-blocks-node.mjs`. The oracle cannot check which failure
mode or offset a rejection reports; `test/qip-router-get.mjs` checks those
for the components.

## Budget and limits

All recipes and partial steps in one request share the `instruction_budget`
uniform, which defaults to one billion and can be raised to about 4.29 billion.
Pages of this site take 100 to 300 million instructions, mostly in the
`application/warc` recipes.

The whole request, site included, can be up to 128 MiB. Each recipe runs in a fresh
interpreter instance with up to 768 MiB of memory, because WARC recipes declare
more than 512 MiB. A response or WARC archive can be up to 64 MiB (256 MiB for
`qip-router-warc`), and the target page up to 32 MiB. The component itself needs up to 2 GiB of memory.

## Failures

A failure is a Content rejection with seven failure modes, the same for all
three components. The offset is a byte offset in the component's input, so for a site problem it points at the
`--boundary` line of a part in the `site` field.

| Mode | Cause | Offset |
| --- | --- | --- |
| 0 | Malformed multipart, a missing part, an unknown or repeated part, or a `:path` that does not start with `/`. | The part, or the input start. |
| 1 | Invalid site: malformed multipart, a part name without a leading `/` or with an empty, `.` or `..` segment, a repeated part name, duplicate routes, a bad recipe filename, a duplicate recipe order, or a `_wasm_checks` directory. | The `--boundary` line that opens the file's part. |
| 2 | `qip-router-get-body` only: the response status is 400 or more. Use `qip-router-get` to receive the response instead. | The `:path` part. |
| 3 | A recipe or partial step trapped, rejected its input, has an invalid uniform, declares an input type that does not match, returned non-UTF-8 non-image output, or returned an invalid WARC archive. | The recipe's or component's part. |
| 4 | The instruction budget ran out. | The part of the recipe or component that was running. |
| 5 | A response, archive or path exceeded the component's buffers. | Varies. |
| 6 | The target HTML has an uppercase tag, attribute or `rel` token, more than 256 Kindred Route references, or an invalid `<?start ...?>` block: malformed, unnamed or duplicate-named, unclosed, nested, a stray `<?end?>`, `alt` on non-image output, or a missing input or step route. | For a block, its `<?start` (or the stray `<?end?>`) in the page's source file, when the source contains it verbatim. Otherwise the `:path` part. |

## When Not To Use It

Use `qip-router get` for everyday previews; it is much faster. This component
is for checking a route without a JavaScript or Go host, for comparing the
interpreter against native recipe runs, and for placing a whole router request
inside a QIP pipeline.

# qip-router

`qip-router` serves a QIP content directory with Node.js. It reads content,
recipes, component assets, and custom-element modules directly from the
filesystem, and runs QIP components with Node's WebAssembly runtime.

Documentation: <https://qip.dev/docs/router>

```sh
npx qip-router dev -C ./site
```

The package has no runtime dependencies. It requires Node.js 22 or newer.

## Commands

```sh
qip-router dev -C ./site
qip-router get -C ./site /docs/router
qip-router head -C ./site /docs/router
qip-router kindred -C ./site /docs/router
qip-router list -C ./site
qip-router warc -C ./site -o site.warc
```

`-C <dir>` or `--cwd <dir>` sets the content directory. Without it, the
current directory is the content root, so `cd site && qip-router get /` also
works. The content directory used to be a positional argument; passing one
now fails with the `-C` form to use instead.

Project directories are discovered below the content root:

```text
site/
  _recipes/
  _components/
  _elements/
  _wasm_checks/
  index.md
```

They can also be supplied separately:

```sh
qip-router dev -C ./site \
  --recipes ./recipes \
  --components ./components \
  --elements ./elements \
  --wasm-checks ./wasm-checks
```

`_wasm_checks/*.wasm` holds pass-through checkers that take `application/wasm`,
such as `wasm-bounded-loops.wasm` or `wasm-strict-profile.wasm`. Every active
recipe module and every component asset must pass each one: `render` must
succeed and return its input unchanged. The checks run before any recipe is
instantiated, at startup and on every reload. The router runs them all and
then fails with every failing module and check, each with a `qip run` command
that reproduces it. A leading `-` disables a check, and the directory must be
flat. Passes are remembered by the SHA-256 of the check and the module, so a
reload only checks modules that changed. Details are in the
[router specification](https://qip.dev/docs/router-spec#wasm-checks).

Use `--include <path>` and `--exclude <path>` to route only part of the
content. Both flags can be repeated, and every command accepts them. The router
routes the files under any include path, or all files when there are none, and
removes the files under any exclude path:

```sh
qip-router warc -C ./site --exclude blog/drafts -o site.warc
qip-router dev -C ./site --include blog --include about.md
```

With `warc`, `--host` sets the origin of every `WARC-Target-URI`, which WARC
recipes use for absolute URLs such as `og:image`. It defaults to `qip.local`:

```sh
qip-router warc -C ./site --host https://example.com -o site.warc
```

Without `--host`, a `CNAME` file at the site root sets it, following the GitHub
Pages convention. The file holds one bare domain, such as `example.com`, and
gives an `https://` origin. Otherwise the origin is `qip.local`. `CNAME` is not
routed or archived, and `dev` still uses `qip.local`.

Either flag also skips dot paths such as `.env`, unless an include path names
them. Parent pages outside the filters still supply their layouts. Details are
in the [router specification](https://qip.dev/docs/router-spec#content-filters).

`--include-multipart-source` (the `includeMultipartSource` option in
JavaScript) adds two `multipart/form-data` routes holding the project's source
files, so a WARC recipe can build pages such as view-source from them:

```sh
qip-router warc -C ./site --include-multipart-source -o site.warc
```

`/_components.multipart` holds the files under the components directory except
`.wasm`, which is already served at its own path. `/_recipes.multipart` holds
the files under the recipes directory, including recipe `.wasm`. Each file is
one part named by its path relative to the directory, in byte order of path,
with no other metadata. Symlinks are followed, and hidden paths, Cargo
`target/` folders and files over 1 MiB are skipped. A body is added only when
its directory exists, and the flag is an error when neither does. The boundary
is derived from the files, so the bytes match the Go router's. Like
components, these routes run no recipes. Details are in the
[router specification](https://qip.dev/docs/router-spec#source-multipart).

`--view-source` (the `viewSource` option) adds `/view-source`, as the Go
router's `--view-source` does:

```sh
qip-router warc -C ./site --view-source -o site.warc
```

`/view-source` is an index page linking the site's Markdown files, recipe
files and components. The recipe files are served under
`/view-source/recipes/`, and the component source files, except `.wasm`, under
`/view-source/components/`. Files are chosen as for
`--include-multipart-source`. Content types match the Go router's, which fall
back to the machine's MIME database, so they can differ between machines. In a
WARC these records come after the site's records. The WARC recipes see them,
but they run no other recipes. The flag is an error when the recipes directory
does not exist.

The development server listens on `127.0.0.1:4000` by default. Existing
content files are read for each request. A browser hard refresh reloads the
route table and recipe modules, so newly added files and changed recipes take
effect without restarting the process. Sending the process `SIGHUP`
(`kill -HUP <pid>`, printed at startup) does the same reload, which suits file
watchers and editor hooks. If a reload fails, the server keeps serving the
previous routes and recipes.

## JavaScript API

The executable is also an ES module:

```js
import { createQIPRouter } from "qip-router";

const router = await createQIPRouter({ contentRoot: "./site" });
const server = await router.listen({ port: 4000 });
```

`router.fetch(request)` returns a standard Fetch API `Response`, which lets QIP
Router mount inside Hono, Workers-style runtimes, and other Fetch-native hosts.
`router.get(path)` and `router.head(path)` resolve requests without opening a
network socket and return `{ status, headers, body }`. `router.head(path)` sets
HEAD headers such as `content-length`, but its `body` is an empty `Uint8Array`.
`router.kindred(path)` lists the parent pages and direct `src` or eligible
`<link href>` dependencies supplied as Kindred Route context for one path.
`router.resolve(method, path)` is available when the method is
dynamic. The `include` and `exclude` options take arrays of paths and work like
the command-line flags.
`router.warc()` returns the transformed full-site WARC as a `Uint8Array`.
`router.warc({ host: "https://example.com" })` sets the origin of its
`WARC-Target-URI`s, like `--host` on the command line.
`router.warc({ checkKindred: true })`, or `qip-router warc --check-kindred` on
the command line, also reruns each page's WARC recipes with only its Kindred
Routes, as dev does, and rejects if any page's output differs. Pages are
checked in parallel on a pool of worker threads, one per CPU core. If one page's
WARC recipes run longer than 5 seconds (`kindredPageTimeoutMs`), the check stops
there and rejects, without checking the remaining pages.

```js
app.all("/docs/*", async (c) => {
  const url = new URL(c.req.url);
  url.pathname = url.pathname.slice("/docs".length) || "/";
  return router.fetch(new Request(url, c.req.raw));
});
```

## Server-rendered blocks

In a `200` HTML content page, the router replaces each
`<?start name="..."?>...<?end?>` block with the output of its component
pipeline, after content recipes and before the `application/warc` layer:

```html
<?start name="sales" alt="Quarterly sales"?>
  <qip-input src="/data/sales.csv"></qip-input>
  <qip-step src="/text/csv/fiscal-quarter-csv-to-svg-bars.wasm"
            data-uniform-bar_color_rgba="0x2563ebff"></qip-step>
<?end?>
```

`text/html` output is inserted as is, `image/*` output becomes an `<img>` with a
`data:` URL, and other UTF-8 output is inserted as escaped text. A block that
is malformed or whose step fails makes the request fail, and the error names
the block and its line in the page's file. Results are cached by input and
module bytes, so a block in a parent layout runs once, not once per child
page. See [the full syntax](https://qip.dev/component-debugger/qip-router-get#server-rendered-partial-blocks).

## Current boundary

The Node router implements content recipes, raw Markdown routes, component
and element assets, server-rendered blocks, Kindred Route WARC transforms, and
lazy full-site-derived routes. Its page and full-site WARC output are tested
byte-for-byte against the Go router, and its server-rendered blocks against
`compliance/qip-router-partial-blocks.comply.wasm`. The Go router does not
render blocks yet.

Recipe execution is synchronous WebAssembly. A component that does not return
can therefore block the Node process. Use the Go router when execution
timeouts are required; a future Node isolation layer can use worker threads
without adding a package dependency.

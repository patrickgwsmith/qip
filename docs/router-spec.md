<meta name="description" content="The normative rules for QIP Router: file-to-route mapping, recipe discovery and order, main layouts, Kindred Routes, WARC export, and the qip-router commands.">
<link rel="canonical" href="https://qip.dev/docs/router-spec">

# Router Specification

QIP Router turns a content tree into deterministic HTTP responses. It reads a directory of Markdown, HTML, images, scripts, WebAssembly components, and recipe modules, then produces the same responses in local development, CLI rendering, and WARC export.

This document defines `qip-router`, including its development server, single-route rendering, route listing, and WARC export. For an introduction, read the [Router overview](/docs/router). To build a site step by step, follow the [site and blog tutorial](/docs/router-tutorial).

We prefer a small set of explicit routing rules because site authors, recipe authors, and export tooling should all be able to predict the same response for the same input files.

## Site Root

`npx qip-router dev` and the other `qip-router` subcommands work on one local site directory. Pass it with `-C <dir>` or `--cwd <dir>`; without either flag, the site root is the current directory. Request path arguments must start with `/`. Subcommands must reject any other request path argument; when it names a directory or a `github:` source, or when there are more arguments than the subcommand accepts, the error must suggest the `-C` form, so that a directory is never mistaken for a request path.

A typical site root contains Markdown pages, static files, browser assets, and optional project directories:

```txt
site/
  index.md
  about.md
  docs/
    router.md
  images/
    logo.png
    open-graph-card.png
  data/
    component-catalog.csv
  robots.txt
  favicon.ico
  styles.css
  app.js
  _recipes/
    text/markdown/10-markdown-basic.wasm
    text/markdown/80-html-page-wrap.wasm
    application/warc/20-check-links.wasm
  _components/
    form/contact.wasm
    gui/side-scroller-platformer.wasm
  _elements/
    qip-edit.js
    qip-search.js
  _wasm_checks/
    wasm-bounded-loops.wasm
    wasm-strict-profile.wasm
```

`index.md` becomes `/`. Markdown pages also get extensionless pretty routes, such as `about.md` becoming `/about`. Static assets keep their file paths, such as `/images/logo.png`, `/robots.txt`, and `/styles.css`.

This repository's site is a working reference: <https://github.com/royalicing/qip/tree/main/site>.

## Project Directories

The router reserves four exact top-level directory names:

- `_recipes`: content and archive recipe components
- `_components`: browser-loadable QIP components
- `_elements`: browser custom-element modules
- `_wasm_checks`: checker components that every recipe and component module must pass

The root `CNAME` file is also reserved; see [Site Domain](#site-domain). Reserved project directories must not be routed as content: `site/_recipes/text/markdown/10-render.wasm` is not a content route, so `/_recipes/text/markdown/10-render.wasm` returns `404 Not Found`. Other underscore paths, such as `_og/card.png`, are ordinary content unless a future spec reserves them.

The router auto-discovers these project directories under the site root:

| Role | Default directory | Override flag |
| --- | --- | --- |
| Recipes | `<site>/_recipes` | `--recipes <dir>` |
| Components | `<site>/_components` | `--components <dir>` |
| Elements | `<site>/_elements` | `--elements <dir>` |
| Wasm checks | `<site>/_wasm_checks` | `--wasm-checks <dir>` |

The recipe, component and Wasm check flags override auto-discovery. Element modules always belong to the site because they define site-owned browser behavior. This keeps the common command short while allowing shared recipe and component directories:

```sh
npx qip-router dev -C ./site
npx qip-router dev -C ./site --recipes ../shared-recipes
```

Local project directories may be real directories or symlinks. Symlinks are the preferred way to share recipes across sites without introducing a config file. Remote object stores such as S3 do not have symlinks, so shared project directories must be copied or handled by future remote-root support.

Nested `_recipes`, `_components`, `_elements`, and `_wasm_checks` directories are reserved for future path-scoped behavior. The router must not use nested project directories in this version.

## Site Domain

A `CNAME` file at the site root names the site's domain, following the GitHub Pages and Surge convention. It holds one bare domain, with no scheme or path:

```
example.com
```

`warc` uses `https://` plus that domain as the origin of every `WARC-Target-URI`, so recipes that build absolute URLs, such as Open Graph image URLs, get the published domain. `--host` overrides the file. Without either, the origin is `qip.local` over plain HTTP. `dev`, `get`, `head` and the other commands keep using `qip.local`.

`CNAME` is build metadata, not content. The router must not route it or pass it to recipes, and it is not in the WARC. Only the root file is reserved; a `CNAME` file in a subdirectory is ordinary content.

## Request Paths

Request paths must be canonicalized before route lookup.

- An empty path must become `/`.
- A path without a leading slash must be treated as if it had one. (The CLI rejects such paths before they reach the router; see Site Root.)
- Dot segments must be cleaned with URL-path semantics.
- The router uses no trailing slash as the canonical form. `/docs/` must redirect to `/docs`.
- A canonicalization redirect must preserve the query string.

The router should not allow two different content files to claim the same request path. If route construction finds a duplicate path for different files, it must fail before serving.

## File Paths

Content files are discovered by walking the site root.

- Regular files must be routable.
- Directories must be walked recursively.
- Symlinks may point at regular files or directories.
- Symlink cycles must not recurse forever.
- Top-level router project directories must be skipped.
- Content paths must be valid UTF-8.
- Content paths must not start with `/`.
- Content paths must not contain backslashes.
- Content paths must already be clean relative paths; `.` and `..` forms must be rejected.

These rules keep file paths portable and make route generation reviewable.

A content path is the file's path relative to the site root, joined with `/` on every platform. For example, `site/blog/post-1/index.html` has the content path `blog/post-1/index.html`. Where a host identifies content by digest, as the hidden [Visitor Router ABI v0](/docs/visitor_router_abi_v0) does, the digest is the SHA-256 of the file's raw bytes.

## Content Filters

`--include <path>` and `--exclude <path>` limit which content files the router routes. Both flags can be repeated. The `dev`, `get`, `head`, `kindred`, `list` and `warc` commands accept them, in both the Go and Node routers.

```sh
qip router warc -C ./site --exclude blog/drafts -o site.warc
qip router dev -C ./site --include blog --include about.md
```

The routed files are the files under any include path, or every content file when there are no include paths, minus the files under any exclude path. The order of the flags does not change the result. A file inside an excluded path cannot be included again.

- A path is relative to the content root. A leading `./` or `/` and a trailing `/` are ignored.
- A path matches whole path segments. `blog` matches `blog/post.md` but not `blogroll.md`.
- A path also matches the file whose path without its extension is the same. `blog/drafts` matches `blog/drafts.md`, so excluding a section also excludes its page.
- A path must name a location inside the content root. `.`, `..` and paths that start with `../` are rejected.
- When either flag is given, the router skips files that have a path segment starting with `.`, such as `.env` or `.DS_Store`. A dot segment is routed only if an include path names it, such as `--include .well-known`.
- The filters do not apply to the project directories. Recipes, component assets and element modules load as usual.

A content route outside the filters is not served, listed or archived. `get`, `head` and `dev` return `404 Not Found` for it, and `kindred` fails for it.

A parent page outside the filters still supplies its [main layout](#main-layouts) and other context as a Kindred Route (see [Application WARC Recipes](#application-warc-recipes)). `kindred` lists it. `warc` adds it to the whole-site archive while the WARC recipes run, so that its layout applies in the same way as in dev mode, and then removes its record from the archive that it writes. Records that a recipe synthesizes, such as a sitemap, can still refer to that parent page.

## File To Route Mapping

Every content file must receive a source route:

```txt
site root:    site/
file:         docs/router.md
source route: /docs/router.md
```

Some file types also receive a pretty route:

| File extension | Pretty route rule |
| --- | --- |
| `.html` | remove the extension |
| `.md` | remove the extension |
| `.markdown` | remove the extension |
| `.uri` | remove the extension |
| `.uris` | remove the extension |

Example:

```txt
site/docs/router.md -> /docs/router.md and /docs/router
```

Other file types should not receive a pretty route. They are served only at their source route.

| Source file | Pretty route | Source route | Pretty route behavior |
| --- | --- | --- | --- |
| `site/index.md` | `/` | `/index.md` | runs `text/markdown` recipes |
| `site/docs/index.md` | `/docs` | `/docs/index.md` | runs `text/markdown` recipes |
| `site/contact.html` | `/contact` | `/contact.html` | serves HTML |
| `site/images/logo.png` | none | `/images/logo.png` | not applicable; the source route serves the image bytes |
| `site/start.uri` | `/start` | `/start.uri` | redirects |

Request the source route for the raw file bytes, and the pretty route for the response after its recipes have run.

Two files that claim the same route fail at load time. For example, `site/about.md` and `site/about.html` both claim `/about`, so the router rejects the layout instead of choosing one when a request arrives.

## Parent Pages

An `index` file defines the page for its parent path. This is how the router represents directory-level pages without inventing a separate directory object.

Examples:

```txt
site/index.md          -> /index.md and /
site/docs/index.md     -> /docs/index.md and /docs
site/docs/reference.md -> /docs/reference.md and /docs/reference
```

The canonical parent path must not end in `/` under the current trailing-slash policy. A request for `/docs/` must redirect to `/docs`.

Parent pages also matter for WARC-level context. When an application-WARC recipe transforms `/docs/reference`, the router may provide context records for `/` and `/docs` if those paths resolve to HTML pages. Recipe authors should treat those records as context, not as the target response.

## Source MIME

The router determines source MIME from the file extension.

- `.md` and `.markdown` must be `text/markdown`.
- `.uri` and `.uris` must be `text/uri-list`.
- Other extensions should use the platform MIME table.
- Unknown extensions must fall back to `application/octet-stream`.
- MIME parameters from platform lookup should be stripped for route matching.

The source MIME selects content recipes. The response MIME may differ after transformation.

## Redirect Files

Files with source MIME `text/uri-list` are redirects.

The router must read the first non-empty, non-comment line as the redirect target.

- A leading UTF-8 byte-order mark on the first line must be ignored.
- Blank lines must be ignored.
- Lines starting with `#` must be ignored.
- The first remaining line must become the `Location` header.
- The response status must be `302 Found`.
- Content recipes must not run for redirect files.

Example:

```txt
# site/start.uri
/docs/how-it-works
```

This creates `/start.uri` and `/start`; both resolve to a redirect with `Location: /docs/how-it-works`.

## Content Recipes

Content recipes transform individual content responses. They are discovered under:

```txt
site/_recipes/<type>/<subtype>/*.wasm
```

For example, `site/_recipes/text/markdown/*.wasm` applies to content whose source MIME is `text/markdown`. If `--recipes <dir>` is provided, the router must use `<dir>/<type>/<subtype>/*.wasm` instead.

Recipe files must have a numeric order prefix, such as `11-autolink-https.wasm`. The router must order recipe steps by numeric prefix, then by filename. Duplicate numeric prefixes within one MIME recipe chain must fail route loading. A leading `-` disables a recipe file.

Content recipe selection must be based on source MIME, not on the request path extension or output MIME.

Markdown has one special rule:

- Markdown pretty routes such as `/docs/router` should run `text/markdown` recipes.
- Markdown source routes such as `/docs/router.md` must not run `text/markdown` recipes.

This preserves a raw source URL while still giving authors a clean page URL.

For other MIME types, if a recipe chain exists for the source MIME, the chain should run for the routed content response.

When a recipe chain runs for `text/markdown`, the router treats the response as `text/html; charset=utf-8`. Recipe modules should still declare their output content type when a different result is intended.

Nested recipe roots are not active in this version. A file at `site/docs/_recipes/text/markdown/40-docs-sidebar.wasm` must not affect `/docs/router`. If path-scoped recipes are added later, they should merge by numeric prefix and should keep duplicate-prefix failures. To share markup across a section of the site, declare a [main layout](#main-layouts) in the section's page instead.

## Main layouts

A main layout is markup that a page shares with every page below it. The `20-apply-main-layout.wasm` recipe in `application/warc` applies it to the whole archive. The `/docs` page declares the docs sidebar this way:

```html
<qip-main-layout>
<nav class="docs-sidebar" aria-label="Docs">…</nav>
<article class="docs-content"><slot></slot></article>
</qip-main-layout>
```

A `<qip-main-layout>` that is a direct child of `<main>` and contains at least one `<slot>` declares a layout. Its scope is the declaring page's path and every path below it: a layout on `/docs` applies to `/docs` and `/docs/router`, but not to `/docsearch`. A trailing slash does not change the scope.

For each 200 HTML page in scope, the recipe replaces the content of `<main>` with a copy of the layout:

- A direct child of `<main>` with a `slot="name"` attribute goes in place of `<slot name="name">`. Several children with the same name go there in document order.
- All other content of `<main>` goes in place of the unnamed `<slot>`. The declaring page's own `<qip-main-layout>` is not part of its content.
- A slot that the page does not fill shows the content between `<slot>` and `</slot>`.
- A link in the layout whose `href` equals the page path gets `aria-current="page"`. The recipe removes `aria-current` from all other links in the layout.

When layouts nest, such as on `/docs` and `/docs/spec`, the outer layout is applied first, and the inner layout goes in its unnamed slot. A page fills a named slot in the innermost layout that defines that name. Outer layouts must have an unnamed slot.

The output keeps the `<qip-main-layout>` element, with its slots replaced, so CSS can select it. The recipe skips a page whose `<main>` already has a `<qip-main-layout>` without slots, so running it twice gives the same archive.

Write the layout without blank lines inside it, because a blank line ends a raw HTML block in Markdown. Use root-relative URLs in the layout, because each copy appears at a different path. `make -j site-static` reports links that break.

To find the direct children of `<main>`, the recipe tracks open elements with these HTML rules:

- A block start tag, such as `<div>`, `<h2>`, or another `<p>`, closes an open `<p>`.
- An `<li>` closes the previous `<li>` in the same list.
- An end tag closes the elements still open inside its element. An end tag with no open element of that name is ignored.
- Inside `<svg>` or `<math>`, `/>` closes the element, as in `<path d="…"/>`.

When the recipe moves a `<p>` or `<li>` that had no end tag, it adds the end tag, so the element closes in the same place. The recipe does not follow HTML error recovery that moves elements to another parent, such as misnested formatting tags or text inside `<table>`.

The recipe rejects the archive at the input offset of the element that caused the error, with one of these modes:

| Mode | Cause |
| --- | --- |
| 0 | Two pages declare a layout for the same path. |
| 1 | A layout repeats a slot name or has two unnamed slots. |
| 2 | A `<qip-main-layout>` or `<slot>` is not closed, is nested in another one, or is not a direct child of `<main>`. |
| 3 | An outer layout has no unnamed slot for the inner layout. |
| 4 | A page fills a slot name that no layout in its scope defines. |
| 5 | A page has content outside `slot` elements, and the innermost layout has no unnamed slot. |
| 6 | The archive has more than 256 layouts, more than 8 nested layouts for one path, or more slots, links, or slot-filling elements than the recipe's fixed buffers hold. |

## Form Elements

`<qip-form>` is an ordinary site-owned custom element. It declares its Wasm dependency with exactly one direct `<source>`:

```html
<qip-form>
  <source src="/form/contact.wasm" type="application/wasm">
</qip-form>
```

The element module at `/elements/qip-form.js` fetches and instantiates that component. The Router does not interpret the form markup, embed module bytes, or maintain a separate form namespace. Missing sources and incompatible modules fail in the element at activation time.

## Component Assets

`.wasm` files under `site/_components`, or under `--components <dir>` when provided, must be served as browser-loadable QIP component assets at:

```txt
/<relative-path>.wasm
```

Component asset paths must be valid UTF-8, clean relative paths, and must not start with `/`. Non-`.wasm` files in the component root should be ignored.

Direct paths let a qipx host map `text/markdown/render.wasm` to `https://example.com/text/markdown/render.wasm` without a site-specific prefix.

Component assets must use `application/wasm`. They are not content pages and should not run content recipes.

### Source Multipart

With the opt-in `--include-multipart-source` flag, the Go router (`qip router`) and the Node router (`npx qip-router`) also serve the source files of the project directories as two `multipart/form-data` routes, so a WARC recipe can build pages such as view-source from them:

- `/_components.multipart`: the files under the components root, except `.wasm`, which is already served at its own path.
- `/_recipes.multipart`: the files under the recipes root, including recipe `.wasm`.

Symlinks are followed, and hidden paths, Cargo `target/` directories and files over 1 MiB are skipped. A body is added only when its root is configured, and the flag is an error when neither is. The Node router defaults the roots to `_components` and `_recipes` in the content directory, so there a body is added only when its directory exists.

The body is deterministic, so `dev`, `get` and `warc` in both routers give identical bytes for identical files:

- There is one part per file, in byte order of the path relative to the root.
- Each part has exactly one header, `Content-Disposition: form-data; name="<path>"`, and no `filename`, `Content-Type`, size or timestamp. As in the WHATWG `multipart/form-data` encoding, LF, CR and `"` in the path are written as `%0A`, `%0D` and `%22`; other bytes, including non-ASCII UTF-8, are written as they are.
- The boundary is `qip-` followed by the lowercase hex SHA-256 of, for each part in order, the escaped name, LF, the byte length of the file in decimal, LF, and the file's bytes. With no files it is the SHA-256 of nothing.
- The body is, for each part, `--<boundary>` CRLF, the header line, CRLF, CRLF, the file's bytes and CRLF, followed by `--<boundary>--` CRLF. There is no preamble.
- The route's `Content-Type` is `multipart/form-data; boundary=<boundary>`. Route lists show only `multipart/form-data`.
- If a file contains `--<boundary>`, loading the router fails. Because the boundary is a hash of the files, this does not happen in practice.

Like component assets, these routes run no recipes. They are archived by `warc`, and a page that references one from a `src` attribute or an eligible `<link href>`, such as `<link rel="prefetch" href="/_recipes.multipart">`, gets it as a Kindred Route.

## Element Modules

JavaScript files under `site/_elements` are served at matching paths under `/elements`:

```txt
site/_elements/qip-edit.js   -> /elements/qip-edit.js
site/_elements/lib/dom.js   -> /elements/lib/dom.js
```

Each file runs the site's `text/javascript` recipe chain before it is served or archived. This is where a site can minify, check, or otherwise transform its custom-element code.

A top-level filename containing a hyphen is an element entrypoint: `copy-code.js` corresponds to `<copy-code>`. Nested files remain importable dependencies but do not imply custom-element names. The router only provides the routes; selective script insertion is performed by an application-WARC recipe such as `warc-add-custom-element-scripts.wasm`.

## Wasm Checks

Wasm checks are admission rules for the site's own modules. They are discovered as a flat directory:

```txt
site/_wasm_checks/*.wasm
```

If `--wasm-checks <dir>` is provided, the router must use `<dir>/*.wasm` instead. A shared policy directory can be a symlink, as with recipes.

Each check is a pass-through Content component that takes `application/wasm`, such as [`wasm-bounded-loops.wasm`](/docs/provable-loops), `wasm-strict-profile.wasm`, `wasm-nontrapping-divides.wasm` or [`wasm-memory-resumable.wasm`](/docs/hard-limits#memory-resumable). A check passes a module when `render` succeeds and returns exactly the input bytes.

The router must check these modules:

- every active recipe module under the recipe root, in every MIME directory, including `application/warc` and `text/javascript`
- every component asset under the component root

Disabled recipe files, with a leading `-`, do not load and are not checked. Element modules are JavaScript, and `.wasm` files among the content files are ordinary content; neither is checked. Put a `.wasm` file under `_components` to have it checked.

Check files have no numeric order prefix. Checks only accept or reject, so their order cannot change the result. A leading `-` disables a check. Files that do not end in `.wasm` are ignored. A subdirectory must fail loading, so a router that predates scoped checks never silently skips them.

The rules:

- **Load time.** Checks run whenever the router loads its routes and recipes: at startup, and on every reload, including a hard reload and `SIGHUP` in `dev`. They run before any recipe module is instantiated, and the router instantiates recipes from the same bytes that it checked.
- **Fail closed.** A rejection, a trap, input larger than the check's `input_bytes_cap`, or output that differs from the input all fail the module. So does a check that does not load: it must have no imports, export the Content contract, and declare `application/wasm` input if it declares an input type.
- **Every failure at once.** The router runs every check over every module before it fails, and lists each failing module, check and error, with the `qip run` command that reproduces it.
- **Whole load fails.** Any failure fails the load. At startup the command exits with an error. On a reload, the router keeps serving the previous route table and recipes, as with any other failed reload.
- **Checks are not checked.** The modules in the checks directory are not themselves run through the checks, so a strict check that its own build cannot pass, such as a checker that fails `wasm-bounded-loops`, does not lock the router out.
- **Changed components.** Component assets are read on each request. When a component's bytes differ from those checked at load, the router must check the new bytes before serving them and respond with `500 Internal Server Error` if they fail.

A check's verdict depends only on the bytes of the check and the module, so a router may remember passes by the SHA-256 of both and skip them on later loads. Identical modules, such as two symlinks to one file, need checking only once.

Checks read bytecode, so they suit static rules: bounded loops, strict profiles, trap-free arithmetic, size caps and the QIP export shape. Output rules, such as an HTML linter, belong as the final step of a recipe instead, because they need the rendered response.

Both routers implement Wasm checks, and both take `--wasm-checks <dir>`. The Go router, `qip router`, reads component bytes once at load and serves those, so a component edited after load is served only after a reload has checked it.

## Application WARC Recipes

`site/_recipes/application/warc/*.wasm` is the archive-level recipe layer. It works on WARC records, not raw page bodies. If `--recipes <dir>` is provided, the router must use `<dir>/application/warc/*.wasm` instead.

In `npx qip-router warc`, the router must:

1. Enumerate routed content, component asset, and element module paths.
2. Resolve each path to an HTTP response.
3. Build a WARC 1.1 response record for each response.
4. Run the `application/warc` recipe chain over the whole archive, if one exists.
5. Validate the transformed archive and emit it only when every record remains
   structurally valid.

Every emitted record includes `WARC-Type`, `WARC-Date`, `WARC-Record-ID`, and
`Content-Length`. Response blocks contain a complete HTTP response with its own
recalculated `Content-Length`. The exporter uses the fixed capture time
`2000-01-01T00:00:00Z` and derives record UUIDs from the target URI and response
bytes. Given the same routes and content, the archive bytes are reproducible.

Every response record also carries `WARC-Payload-Digest: sha256:<hex>`, the
SHA-256 of its HTTP body. After each `application/warc` recipe, the router adds
the digest to any response or resource record that lacks one and fails, naming
the recipe, if an existing `sha256:` digest no longer matches its payload. A
recipe that changes a body should drop the old digest (the shared
`lib/warc.zig` helpers do) rather than compute a new one. Recipes that need a
payload hash can read this header instead of hashing in wasm.

The validator runs after the WARC recipe chain, not just before it. A recipe
that drops a mandatory field, emits WARC 1.0, misstates a block length, or
returns an incomplete HTTP response makes the router fail instead of writing a
plausible but invalid archive.

In `npx qip-router dev`, `npx qip-router get`, and `npx qip-router head`, the router should apply the same WARC recipe layer to the single requested response so local preview matches archive export.

### Kindred Routes

For a single-response WARC transformation, the router adds the target's kindred routes before its record. These are its parent pages and direct sibling resources discovered in the target HTML:

- `/`
- each parent page path of the target, such as `/docs` for `/docs/router`
- static assets referenced by any `src` attribute in the target HTML
- static assets referenced by `<link href>` when `rel` contains `stylesheet`, `manifest`, `preload`, `modulepreload`, or `prefetch`
- transformed top-level element entrypoints, so WARC recipes can selectively load them

Parent pages must be `200 OK` HTML. They let WARC recipes copy navigation and other shared structure into descendant pages, serving a role similar to layouts in other routers.

The shallow dependency scan ignores comments and raw text such as script bodies. HTML tag names, attribute names, and `rel` tokens must be lowercase. It includes site-relative, non-HTML files served directly from the filesystem without a content recipe; component WASM files qualify. HTML, redirects, missing or external targets, synthetic routes, and recipe-transformed content are ignored. Paths are deduplicated after dropping queries and fragments, referenced assets are not scanned recursively, and a page may contribute at most 256 unique paths.

These rules give WARC recipes access to direct static dependencies without turning a single-route request into a whole-site build.

The target response must be selected from the transformed WARC by exact target URI.

A whole-site export runs the WARC recipes once over every record, so a recipe can read routes that dev mode would not have given it, and a page can build differently from how it previews. `qip router warc --check-kindred` and `npx qip-router warc --check-kindred` catch this. After the whole-site run, it reruns the WARC recipes for each content route with only that route's Kindred Routes, as dev mode does, and fails if any page's status, headers or body differ from its record in the whole-site archive. The error lists each differing page with the first byte that differs. Records that only a recipe synthesizes, such as a sitemap, are not checked. The archive written is the same with or without the flag. Both routers reuse content recipe output from the export, and check pages in parallel, one worker per CPU core, with each worker reusing its WARC recipe instances from page to page. The Go router uses goroutines and the Node router uses `worker_threads`. Each page's WARC recipes have 5 seconds. A page that runs longer stops the whole check: the command fails naming that page, and no further pages are checked. The Node router terminates every worker straight away. The Go router cancels the pages already running and starts no more.

## Route Listing

`npx qip-router list` must list all routable content, component asset, and element module paths known before WARC recipe synthesis.

Each listed route must include:

- method: `GET` and `HEAD`
- request path
- media type without parameters

`npx qip-router list` should not list routes synthesized only by an `application/warc` recipe, because those routes are created after the content router has already enumerated the base site.

## Commands

Run the zero-dependency Node package without installing it globally:

```sh
npx qip-router dev -C ./site
npx qip-router get -C ./site /docs/router
npx qip-router head -C ./site /docs/router
npx qip-router kindred -C ./site /docs/router
npx qip-router list -C ./site
npx qip-router warc -C ./site -o site.warc
```

`npx qip-router dev [-C <content_dir>] ...` must serve the same route resolution pipeline used by the other subcommands. Existing files are read for each request. A browser hard reload refreshes the route table and recipe modules, so newly added files and changed recipes take effect without restarting the process. Both routers also reload when they receive `SIGHUP`. The Go router, `qip router dev`, additionally reloads when a recipe module changes, which it checks on each request. Running `qip router dev` again on the same port sends `SIGHUP` to the existing server instead of starting a second one. If a reload fails, the router keeps serving the previous route table and recipes.

`get [-C <content_dir>] <path> ...` must resolve one path through the dev-route pipeline and write the response body.

`head [-C <content_dir>] <path> ...` must resolve one path through the dev-route pipeline and write headers/log output without a response body.

`kindred [-C <content_dir>] <path> ...` must list the GET request paths that the router supplies as Kindred Route context before the target response. For `/docs/router`, this includes parent pages such as `/` and `/docs` when they resolve to HTML. HTML targets can also contribute direct site-relative non-HTML `src` and eligible `<link href>` dependencies.

`list [-C <content_dir>] ...` must print the base route table.

Every command loads the site's [Wasm checks](#wasm-checks) first and fails if any recipe or component module fails one.

`warc [-C <content_dir>] ...` must emit a WARC archive. Use `-o <path>` or `--output <path>` to write it to a file; without that option, the command writes the archive to stdout.

The archive conforms to [WARC 1.1](https://iipc.github.io/warc-specifications/specifications/warc-format/warc-1.1/).
This command is intended for deterministic application builds rather than
forensic capture: its fixed `WARC-Date` records the build convention, not a
network retrieval time.

The project directory flags are overrides, not requirements:

```sh
npx qip-router dev -C ./site
npx qip-router get -C ./site /docs/router
npx qip-router warc -C ./site -o site.warc
npx qip-router warc -C ./site --recipes ../shared-recipes --components ../shared-components --elements ../shared-elements -o site.warc
npx qip-router dev -C ./site --wasm-checks ../shared-wasm-checks
```

## Troubleshooting

- **A recipe is not running.** Check that the file is directly in `<recipe-root>/<type>/<subtype>/`, that the source file's MIME type matches that directory, and that the filename starts with a numeric prefix and not a `-`.
- **You see rendered HTML but wanted the raw Markdown.** Request the source route, such as `/docs/router.md`.
- **Route loading fails with a duplicate prefix.** Two active recipe files in one MIME directory start with the same number. Rename one, or disable it with a leading `-`.
- **Route loading fails with a Wasm check.** The error lists each module and check that failed, with a `qip run -i <module> -- <check>` command that reproduces it. Fix the module, move it out of `_recipes` or `_components`, or disable the check with a leading `-`.
- **A form component is missing.** Check that `<qip-form>` has exactly one direct `<source>`, and that its `src` resolves to an `application/wasm` component route.

## When Not To Use The Router

Do not use the router for ad hoc byte processing. Use [`qipdo`](/docs/cli#qipdo) when you have a direct input-to-output Content component pipeline and no request paths.

Do not use content recipes for site-wide checks such as broken-link validation. Use `application/warc` recipes because they can see the routed archive as a whole.

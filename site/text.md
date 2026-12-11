<title>Text content components</title>

# Text content components

These components validate, transform, inspect, or render text. Some components declare a `text/*` MIME type. Other components use the UTF-8 encoding contract without a more specific MIME type. Download a `.wasm` file and run it with [`qipdo`](/docs/cli#qipdo), or combine compatible inputs and outputs with the [recipe finder](/recipes).

## Markdown (`text/markdown`)

- [`gfm-commonmark.0.31.2.wasm`](/text/markdown/gfm-commonmark.0.31.2.wasm) renders GitHub Flavored Markdown on top of CommonMark 0.31.2.
- [`commonmark.0.31.2.wasm`](/text/markdown/commonmark.0.31.2.wasm) renders CommonMark 0.31.2 as HTML.
- [`extract-title-text.wasm`](/text/markdown/extract-title-text.wasm) extracts plain text from the first Markdown heading.
- [`markdown-basic.wasm`](/text/markdown/markdown-basic.wasm) renders the repository's smaller basic Markdown subset as HTML.

Related tool: [Markdown to HTML](/markdown-to-html).

## HTML (`text/html`)

### Transform

- [`html-accessible-name-unique-validator.wasm`](/text/html/html-accessible-name-unique-validator.wasm) rejects duplicate accessible names in the supported interactive-element subset.
- [`html-add-highlight-stylesheet-night-owl.wasm`](/text/html/html-add-highlight-stylesheet-night-owl.wasm) adds the Night Owl syntax-highlight stylesheet.
- [`html-link-extractor.wasm`](/text/html/html-link-extractor.wasm) writes each anchor `href` and its simplified accessible name on one line.
- [`html-page-wrap.wasm`](/text/html/html-page-wrap.wasm) wraps an HTML fragment in the repository's page shell.
- [`html-to-accessibility-tree.wasm`](/text/html/html-to-accessibility-tree.wasm) renders supported HTML as a Markdown accessibility tree.
- [`html-id-reference-validator.wasm`](/text/html/html-id-reference-validator.wasm) rejects same-document ID references that do not resolve to a valid target.
- [`html-unique-id-validator.wasm`](/text/html/html-unique-id-validator.wasm) rejects duplicate `id` values.
- [`html-wcag-contrast-aa.wasm`](/text/html/html-wcag-contrast-aa.wasm) checks supported foreground and background colors against WCAG AA contrast thresholds.
- [`x-post-from-html.wasm`](/text/html/x-post-from-html.wasm) reads an x.com post page and writes the post's text, author, counts, media, links, quoted post, poll and link card as JSON.

### Syntax highlight

These components highlight matching fenced code blocks and return `text/html`:

- [`html-code-syntax-highlight-bash.wasm`](/text/html/html-code-syntax-highlight-bash.wasm)
- [`html-code-syntax-highlight-c.wasm`](/text/html/html-code-syntax-highlight-c.wasm)
- [`html-code-syntax-highlight-css.wasm`](/text/html/html-code-syntax-highlight-css.wasm)
- [`html-code-syntax-highlight-go.wasm`](/text/html/html-code-syntax-highlight-go.wasm)
- [`html-code-syntax-highlight-html.wasm`](/text/html/html-code-syntax-highlight-html.wasm)
- [`html-code-syntax-highlight-odin.wasm`](/text/html/html-code-syntax-highlight-odin.wasm)
- [`html-code-syntax-highlight-ruby.wasm`](/text/html/html-code-syntax-highlight-ruby.wasm)
- [`html-code-syntax-highlight-rust.wasm`](/text/html/html-code-syntax-highlight-rust.wasm)
- [`html-code-syntax-highlight-sql.wasm`](/text/html/html-code-syntax-highlight-sql.wasm)
- [`html-code-syntax-highlight-swift.wasm`](/text/html/html-code-syntax-highlight-swift.wasm)
- [`html-code-syntax-highlight-tsx.wasm`](/text/html/html-code-syntax-highlight-tsx.wasm)
- [`html-code-syntax-highlight-wasm.wasm`](/text/html/html-code-syntax-highlight-wasm.wasm)
- [`html-code-syntax-highlight-wgsl.wasm`](/text/html/html-code-syntax-highlight-wgsl.wasm)
- [`html-code-syntax-highlight-zig.wasm`](/text/html/html-code-syntax-highlight-zig.wasm)

Related tools: [syntax highlighter](/syntax-highlight) and [HTML accessibility tree](/accessibility-tree).

## JSON (`application/json`)

- [`json-prettify.wasm`](/application/json/json-prettify.wasm) formats JSON with indentation and line breaks.
- [`diff-score-combine.wasm`](/application/json/diff-score-combine.wasm) combines one or more JSON diff reports containing `[0, 1]` `"score"` fields using weighted mean, minimum, or geometric mean, and optionally rejects results below `min_score` or `min_each`.
- [`json-schema-2020-12-must-be-valid.wasm`](/application/json/json-schema-2020-12-must-be-valid.wasm) validates a document against a JSON Schema draft 2020-12 schema. It takes `{"schema": …, "instance": …, "schemas": {…}}` and outputs the document unchanged when it conforms.
- [`json-schema-to-wasm.wasm`](/application/json/json-schema-to-wasm.wasm) compiles a draft 2020-12 schema into a validator component that takes bare documents. It returns `application/wasm`.
- [`x-post-to-svg.wasm`](/application/json/x-post-to-svg.wasm) lays out the JSON from `x-post-from-html.wasm` as an SVG post card, with Inter `<text>` that it wraps itself, and a quoted post, poll or link card below the text. Images are grey placeholders. Uniforms set `width`, `scale`, `dark` and `utc_offset_minutes`.
- [`x-post-image-urls.wasm`](/application/json/x-post-image-urls.wasm) lists the avatar, media, card and emoji images to fetch for the same JSON, one `url<TAB>content-type` line each.
- [`x-post-to-svg-inter-paths.wasm`](/multipart/related/x-post-to-svg-inter-paths.wasm) takes the JSON plus those images as `multipart/related` and draws the post with real images and emoji, writing text as Inter outlines so ThorVG can rasterize it. In a checkout of this repository, `tools/x-post-to-ktx2.sh` runs the fetches and the chain:

  ```sh
  tools/x-post-to-ktx2.sh https://x.com/NASA/status/2119833829389041896 post.png -u scale=2
  ```

Related tool: [JSON Schema validator](/json-schema), with examples, conformance results and a speed comparison with ata-validator and @cfworker/json-schema.

## NDJSON (`application/x-ndjson`)

Newline-delimited JSON holds one JSON value per line. These components are written in Odin. They skip lines that hold only spaces, tabs, or a carriage return.

- [`ndjson-count.wasm`](/application/x-ndjson/ndjson-count.wasm) outputs the number of non-blank lines as a decimal number and a newline. It does not parse the lines.
- [`ndjson-must-be-valid.wasm`](/application/x-ndjson/ndjson-must-be-valid.wasm) outputs the input unchanged when every non-blank line holds exactly one JSON value, and reports the offset where a line stops being valid.
- [`ndjson-to-json-array.wasm`](/application/x-ndjson/ndjson-to-json-array.wasm) converts the lines to one minified JSON array, so NDJSON can feed `application/json` components such as `json-prettify.wasm`.
- [`json-array-to-ndjson.wasm`](/application/x-ndjson/json-array-to-ndjson.wasm) converts a top-level JSON array to NDJSON, one minified element per line, and rejects any other top-level value.

## XML (`application/xml`)

- [`xml-must-be-well-formed.wasm`](/application/xml/xml-must-be-well-formed.wasm) accepts an XML 1.0 document unchanged if it is well-formed, like `xmllint --noout`, and reports the offset where it stops being well-formed. It works for OPML, RSS, Atom and SVG. It reads UTF-8, US-ASCII and ISO-8859-1, does not fetch or validate against DTDs, and does not reject namespace errors such as an undeclared prefix.

  ```sh
  npx qipdo qip.dev -i subscriptions.opml application/xml/xml-must-be-well-formed.wasm > /dev/null
  ```

## CSS (`text/css`)

- [`css-minify.wasm`](/text/css/css-minify.wasm) removes comments and unnecessary whitespace. It returns `text/css`.

Related tools: [CSS minifier](/css-minifier) and [CSS expression calculator](/css-expression-calculator).

## General text

- [`trim.wasm`](/text/trim.wasm) removes whitespace from the start and end of UTF-8 text.
- [`base64-decode.wasm`](/text/base64-decode.wasm) decodes canonical RFC 4648 Base64 text as bytes.
- [`shortcode-to-emoji.wasm`](/text/shortcode-to-emoji.wasm) replaces supported emoji shortcodes in text. [`shortcode-to-emoji-odin.wasm`](/text/shortcode-to-emoji-odin.wasm) is the Odin implementation.
- [`e164.wasm`](/text/e164.wasm) removes phone-number punctuation, emits an E.164-style number, and rejects invalid input.
- [`hex-to-rgb.wasm`](/text/hex-to-rgb.wasm) converts a hexadecimal color to RGB text.
- [`rgb-to-hex.wasm`](/text/rgb-to-hex.wasm) converts RGB text to a hexadecimal color.
- [`youtube-id-extractor.wasm`](/text/youtube-id-extractor.wasm) extracts YouTube video IDs from text.
- [`cve-extract-as-cve-org-uris.wasm`](/text/cve-extract-as-cve-org-uris.wasm) finds every CVE ID in text and emits a `text/uri-list` of CVE.org record URLs. [`cve-extract-as-nvd-nist-uris.wasm`](/text/cve-extract-as-nvd-nist-uris.wasm) emits NVD detail URLs instead.

## Validation

- [`utf8-must-be-valid.wasm`](/text/utf8-must-be-valid.wasm) accepts valid UTF-8 bytes unchanged and reports the first invalid byte offset. [`utf8-must-be-valid-odin.wasm`](/text/utf8-must-be-valid-odin.wasm) is the Odin implementation.
- [`utf8-must-be-ascii.wasm`](/text/utf8-must-be-ascii.wasm) accepts ASCII bytes unchanged and reports the first non-ASCII byte offset.
- [`luhn.wasm`](/text/luhn.wasm) validates a number with the Luhn checksum and returns its digits without spaces or hyphens.
- [`cve.wasm`](/text/cve.wasm) validates one CVE ID (`CVE-YYYY-NNNN`, year 1999 or later, 4 to 19 sequence digits) and returns it with an uppercase prefix. It reports the offset of the first bad byte.
- [`tld-validator.wasm`](/text/tld-validator.wasm) validates a top-level domain label.
- [`validate-hostname.wasm`](/text/validate-hostname.wasm) accepts an RFC 1123 host name unchanged: dot-separated labels of 1 to 63 letters, digits and hyphens, at most 253 characters in total. It reports the offset of the first byte that no host name can continue through.
- [`bcp47-must-be-well-formed.wasm`](/text/bcp47-must-be-well-formed.wasm) accepts a language tag unchanged if it matches the RFC 5646 grammar, and reports the offset of the first bad subtag.
- [`bcp47-must-be-valid.wasm`](/text/bcp47-must-be-valid.wasm) also requires every subtag to be in the IANA Language Subtag Registry (2026-09-17 snapshot) and rejects repeated variants and extension singletons.
- [`i-regexp-to-wasm.wasm`](/text/i-regexp-to-wasm.wasm) compiles an [RFC 9485](https://www.rfc-editor.org/rfc/rfc9485) I-Regexp into a validator component. The validator accepts text unchanged when the pattern matches all of it, and otherwise reports the offset where matching stopped. It returns `application/wasm`. By default it emits the smaller of two encodings. Set `-u prefer_table=1` to always emit a transition table, which is larger but often faster. See [regex](/regex#smaller-code-or-a-table).

  ```sh
  printf '[a-z]{2,8}(-[a-z0-9]+)*' | npx qipdo qip.dev -o lang.wasm text/i-regexp-to-wasm.wasm
  printf 'en-gb' | npx qipdo lang.wasm
  ```

  The generated module looks up one table entry per input byte, so a pattern cannot make it backtrack, and it passes the strict profile, loop, and output-size checks. The compiler rejects patterns whose DFA needs more than 30,000 states or a 4 MiB table. Patterns that use `\p{..}` categories make much larger modules than ASCII patterns: `\p{L}+\P{N}` is 41 KB, or 260 KB as a table.

  Related tool: [regular expression validators](/regex), with ready-made patterns and a speed comparison with the browser's `RegExp`.

## Unicode 17

- [`unicode-17-normalize-nfc.wasm`](/text/unicode-17-normalize-nfc.wasm) normalizes UTF-8 text to Unicode NFC.
- [`unicode-17-lowercase.wasm`](/text/unicode-17-lowercase.wasm) applies Unicode default lowercase conversion.
- [`unicode-17-uppercase.wasm`](/text/unicode-17-uppercase.wasm) applies Unicode default uppercase conversion.

Related tool: [Unicode converter](/unicode).

## Text rendering

- [`text-to-bmp.wasm`](/text/text-to-bmp.wasm) renders UTF-8 text as a BMP image.
- [`text-to-og-image-font8x8.wasm`](/text/text-to-og-image-font8x8.wasm) renders text as a 1200×630 BMP with a small bitmap font.
- [`text-to-og-image-dejavu-sans-mono.wasm`](/text/text-to-og-image-dejavu-sans-mono.wasm) renders text as a 1200×630 BMP with DejaVu Sans Mono.
- [`text-to-og-image-svg-inter.wasm`](/text/text-to-og-image-svg-inter.wasm) renders form-encoded title and subtitle fields as an Open Graph SVG with Inter.
- [`text-to-svg-inter.wasm`](/text/text-to-svg-inter.wasm) renders one plain text value as wrapped Inter paths on a transparent, intrinsically sized SVG canvas.
- [`text-to-svg-jetbrains-mono-v2.304.wasm`](/text/text-to-svg-jetbrains-mono-v2.304.wasm) renders one plain text value as wrapped, monospaced JetBrains Mono 2.304 paths without ligatures.
- [`text-to-og-image-svg-dejavu-sans-mono.wasm`](/text/text-to-og-image-svg-dejavu-sans-mono.wasm) renders form-encoded title and subtitle fields as an Open Graph SVG with DejaVu Sans Mono.
- [`text-to-path-svg-dejavu-sans-mono.wasm`](/text/text-to-path-svg-dejavu-sans-mono.wasm) renders text as SVG glyph paths.
- [`text-to-path-svg-dejavu-sans-mono-bold.wasm`](/text/text-to-path-svg-dejavu-sans-mono-bold.wasm) renders text as bold SVG glyph paths.

Related tool: [Open Graph image](/image/og-image).

## Programming languages

### JavaScript (`text/javascript`)

- [`js-syntax-highlight-html.wasm`](/text/javascript/js-syntax-highlight-html.wasm) escapes JavaScript and adds eight semantic syntax classes. It returns `text/html`.
- [`js-to-bmp.wasm`](/text/javascript/js-to-bmp.wasm) renders the supported JavaScript syntax subset to a BMP image.
- [`js-to-bmp2.wasm`](/text/javascript/js-to-bmp2.wasm) provides the newer Zig implementation of the same JavaScript-to-BMP pipeline.

See the [syntax highlight comparison](/syntax-highlight-comparison) for its output contract, Shiki oracle, and performance measurements.

### C (`text/x-c`)

- [`c-to-bmp.wasm`](/text/x-c/c-to-bmp.wasm) renders the supported C syntax subset to a BMP image.

### WebAssembly text (`text/wat`)

- [`wat-to-wasm.wasm`](/text/wat/wat-to-wasm.wasm) assembles a WebAssembly text module (WAT) into binary `application/wasm`. For valid modules the output is byte for byte the same as WABT 1.0.42 `wat2wasm`, without a name section. It accepts Core 2.0 with SIMD, plus relaxed SIMD, tail calls, extended constants, threads atomics, multi-memory and 64-bit memories. It does not accept exception handling, typed function references, GC or annotations. [`wat-to-wasm-odin.wasm`](/text/wat/wat-to-wasm-odin.wasm) is the Odin implementation, with the same output and the same rejections.

  It assembles but does not type-check, so put the Core 2.0 validator after it:

  ```sh
  npx qipdo qip.dev -i text/base64-decode.wat -o base64-decode.wasm \
    text/wat/wat-to-wasm.wasm application/wasm/wasm-validate-core-2.0.wasm
  ```

  On malformed text it reports the offset of the bad token and one of five failure modes: syntax, unknown or duplicate name, bad number, unsupported feature, or size limit. Input is limited to 1 MiB.

## Dates

- [`calendar-gregorian.wasm`](/text/calendar-gregorian.wasm) renders a `YYYY-MM` value as a Monday-first Markdown calendar.

## Currency

- [`iso-4217-alpha-to-numeric.wasm`](/text/iso-4217-alpha-to-numeric.wasm) converts an ISO 4217 alphabetic currency code to its numeric code.
- [`currency-format-usd-en-us.wasm`](/text/currency-format-usd-en-us.wasm) formats one decimal value as US English USD.

The locale-specific currency components accept a decimal value. A `currency` uniform selects the currency:

- [`currency-format-ar-eg.wasm`](/text/currency-format-ar-eg.wasm)
- [`currency-format-de-de.wasm`](/text/currency-format-de-de.wasm)
- [`currency-format-en-in.wasm`](/text/currency-format-en-in.wasm)
- [`currency-format-en-us.wasm`](/text/currency-format-en-us.wasm)
- [`currency-format-es-es.wasm`](/text/currency-format-es-es.wasm)
- [`currency-format-fr-fr.wasm`](/text/currency-format-fr-fr.wasm)
- [`currency-format-ja-jp.wasm`](/text/currency-format-ja-jp.wasm)
- [`currency-format-pt-br.wasm`](/text/currency-format-pt-br.wasm)
- [`currency-format-zh-cn.wasm`](/text/currency-format-zh-cn.wasm)

Related tool: [currency formatter](/currency).

## URI list (`text/uri-list`)

- [`data-uri-to-css-url.wasm`](/text/uri-list/data-uri-to-css-url.wasm) wraps a data URI for use as a CSS `url()` value.
- [`url-to-qr-svg.wasm`](/text/uri-list/url-to-qr-svg.wasm) renders one URL as an SVG QR code.

Related tools: [QR code](/image/qr) and [encode SVG as data URI](/image/svg-data-uri).

## Mermaid (`text/vnd.mermaid`)

- [`mermaid-to-unicode-html.wasm`](/text/vnd.mermaid/mermaid-to-unicode-html.wasm) renders the supported Mermaid subset as Unicode box art in HTML.

Related tool: [Mermaid to Unicode box art](/mermaid).

## CSV (`text/csv`)

- [`content-recipe-to-browser-javascript.wasm`](/text/csv/content-recipe-to-browser-javascript.wasm) turns a recipe CSV, one catalog row per component, into a browser ES module whose `render` runs the pipeline. It checks the recipe with the [recipe rules](/docs/recipes) first and rejects an invalid one. It returns `text/javascript`.
- [`content-recipe-to-python.wasm`](/text/csv/content-recipe-to-python.wasm) turns the same recipe CSV into a Python script whose `render` runs the pipeline with Wasmtime, loading components from qip.dev. Run as a program, the script pipes stdin to stdout. It returns `text/x-python`.

Related tool: [component recipe finder](/recipes).

## Counts and examples

- [`wc.wasm`](/text/wc.wasm) counts lines, words, and bytes. [`wc-odin.wasm`](/text/wc-odin.wasm) is the Odin implementation.
- [`hello.wasm`](/text/hello.wasm), [`hello-naive.wasm`](/text/hello-naive.wasm), [`hello-c.wasm`](/text/hello-c.wasm), [`hello-zig.wasm`](/text/hello-zig.wasm), [`hello-odin.wasm`](/text/hello-odin.wasm), and [`hello-assemblyscript.wasm`](/text/hello-assemblyscript.wasm) are equivalent small components for implementation and benchmark comparisons.
- [`infinite-loop.wasm`](/text/infinite-loop.wasm) is an intentional non-terminating test fixture for loop checkers such as `wasm-bounded-loops.wasm`. qip has no execution timeout, so running it hangs. Do not use it in a content pipeline.

Looking for other components? See [image](/image), [audio](/audio), [TUI](/tui), and [GUI](/gui).

<qip-main-layout>
<nav class="docs-sidebar" aria-label="Text">
<details>
<summary>Text tools and components</summary>
<ol>
<li><span class="docs-section">Tools</span>
<ol>
<li><a href="/markdown-to-html">Markdown to HTML</a></li>
<li><a href="/syntax-highlight">Syntax highlighter</a></li>
<li><a href="/syntax-highlight-comparison">Syntax highlight comparison</a></li>
<li><a href="/accessibility-tree">HTML accessibility tree</a></li>
<li><a href="/json-schema">JSON Schema validator</a></li>
<li><a href="/regex">Regular expression validators</a></li>
<li><a href="/css-minifier">CSS minifier</a></li>
<li><a href="/css-expression-calculator">CSS expression calculator</a></li>
<li><a href="/unicode">Unicode converter</a></li>
<li><a href="/currency">Currency formatter</a></li>
<li><a href="/mermaid">Mermaid to Unicode box art</a></li>
<li><a href="/recipes">Component recipe finder</a></li>
</ol>
</li>
<li><span class="docs-section">Components</span>
<ol>
<li><a href="/text">All text components</a></li>
<li><a href="/text#markdown-text-markdown">Markdown</a></li>
<li><a href="/text#html-text-html">HTML</a></li>
<li><a href="/text#json-application-json">JSON</a></li>
<li><a href="/text#xml-application-xml">XML</a></li>
<li><a href="/text#css-text-css">CSS</a></li>
<li><a href="/text#general-text">General text</a></li>
<li><a href="/text#validation">Validation</a></li>
<li><a href="/text#unicode-17">Unicode 17</a></li>
<li><a href="/text#text-rendering">Text rendering</a></li>
<li><a href="/text#programming-languages">Programming languages</a></li>
<li><a href="/text#dates">Dates</a></li>
<li><a href="/text#currency">Currency</a></li>
<li><a href="/text#uri-list-text-uri-list">URI list</a></li>
<li><a href="/text#mermaid-text-vnd-mermaid">Mermaid</a></li>
<li><a href="/text#csv-text-csv">CSV</a></li>
<li><a href="/text#counts-and-examples">Counts and examples</a></li>
</ol>
</li>
</ol>
</details>
</nav>
<article class="docs-content"><slot></slot></article>
</qip-main-layout>

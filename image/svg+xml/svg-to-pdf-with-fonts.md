# SVG to PDF with fonts

`svg-to-pdf-with-fonts.wasm` converts a strict SVG vector subset and caller-supplied TrueType fonts to a single-page PDF/A-2b document. It writes vector paths, native PDF gradients, isolated transparency groups, and selectable text without rasterizing. It embeds no fonts inside the Wasm module and needs no host fonts, filesystem, or browser.

Pass the SVG with `-i` and each static TrueType font with a typed `-F` part:

```sh
npx qipdo -i report.svg \
  -F 'serif=@fixtures/dejavu-fonts-ttf-2.37/ttf/DejaVuSerif.ttf;type=font/ttf' \
  -F 'mono=@fixtures/tldraw-assets-5.5.1/ttf/IBMPlexMono-Medium.ttf;type=font/ttf' \
  -o report.pdf -- \
  image/svg+xml/svg-to-pdf-with-fonts.wasm
```

## Input

The declared input content type is:

```text
multipart/related;type="image/svg+xml";boundary=uuid-00000000-0000-0000-0000-000000000000
```

The component reads the boundary slot on every call, so hosts may replace the UUID before `render`.

- The first part must be `image/svg+xml` containing valid UTF-8.
- Each later part must be `font/ttf` or `font/otf` containing a static SFNT (Spline Font, the container format used by TrueType and OpenType fonts) file with TrueType `glyf` outlines and a Format 4 or Format 12 `cmap` table.
- Media types match case-insensitively and may carry parameters. Other part headers, such as `Content-ID`, are ignored. `Content-Transfer-Encoding` is rejected because parts are raw bytes.
- Up to 32 font parts may accompany the SVG. A vector-only SVG with no `<text>` elements needs no font parts.
- OpenType CFF (`OTTO`), variable (`fvar`), WOFF, and WOFF2 fonts are rejected.

## Font matching and embedding

The component reads `name`, `head`, `hhea`, `OS/2`, and `post` tables from each font part to match faces and populate each PDF `/FontDescriptor` (PostScript name, `/Flags`, `/FontBBox`, `/ItalicAngle`, `/Ascent`, `/Descent`, `/CapHeight`, and `/StemV`, scaled to 1000 units per em).

- `font-family` accepts a comma-separated list of quoted or unquoted family names (including XML-escaped quotes such as `&quot;`) and matches case-insensitively against typographic family (`name` ID 16), legacy family (`name` ID 1), and PostScript name (`name` ID 6).
- `font-weight` (`normal`, `bold`, or `1`–`1000`) and `font-style` (`normal`, `italic`, `oblique`) are matched using CSS Fonts 4 style and weight ranking, independent of part order.
- When `font-family` is omitted or no name in the list matches a supplied font, selection falls back to the first supplied font's family.
- Only faces that draw at least one character are embedded in the PDF. Each used face is embedded completely as a `/CIDFontType2` stream with `/W` widths and a `/ToUnicode` CMap so text remains selectable and searchable. Complete font embedding keeps the writer simple and deterministic, at the cost of larger PDF files than subsetted fonts.

## Supported SVG

The root `<svg>` element must declare positive `width` and `height` attributes (at most 16384). 96 SVG units map to 72 PDF points. An optional `viewBox` must equal `0 0 width height`. A leading `<?xml ...?>` declaration and XML comments are accepted.

- Shapes: `rect` (including rounded corners `rx`/`ry`), `circle`, `ellipse`, `line`, `polyline`, `polygon`, and `path` (`M`, `L`, `H`, `V`, `C`, `Q`, `Z`, absolute or relative).
- Groups and transforms: nested `g` elements with inherited paint and typography attributes, and `transform` lists using `matrix`, `translate`, `scale`, and `rotate`.
- Paint and colour: solid `#rgb` and `#rrggbb` fills and strokes, `stroke-width`, `stroke-linecap`, `stroke-linejoin`, and up to 16-stop `linearGradient` and `radialGradient` fills (`gradientUnits="userSpaceOnUse"`). All colours use the embedded `sRGB2014.icc` profile rather than `DeviceRGB`.
- Transparency: `fill-opacity`, `stroke-opacity`, and element or group `opacity` (`0`–`1`), emitted as `/ExtGState` and isolated PDF transparency Form XObjects.
- Text: `<text>` with `x`, `y`, `font-size`, `font-family`, `font-weight`, `font-style`, `text-anchor` (`start`, `middle`, `end`), solid fill, UTF-8 text, named XML entities, and numeric character references (`&#...;`, `&#x...;`).

## Limits and rejections

- Input is capped at 16 MiB, output is capped at 16 MiB, the page content stream is capped at 1 MiB, and all transparency-form streams combined are capped at 1 MiB. The module declares linear memory with 580 initial pages (36.25 MiB) and 640 maximum pages (40 MiB), no imports, and no function tables.
- Unsupported SVG features return a recoverable rejection (`failed = 1`, detail `0`) rather than rasterizing or silently dropping content. This includes CSS `style` attributes, `<tspan>`, `<image>`, `<filter>`, `<mask>`, `<clipPath>`, `filter`, `mask`, `clip-path`, `letter-spacing`, `stop-opacity`, gradient strokes, path arcs (`A`) and shorthand curves (`S`, `T`), `<text>` with no supplied fonts, and characters missing from the matched font.
- Layout uses simple left-to-right glyph advances without kerning, ligatures, or complex-script shaping.
- A rejected call leaves the instance usable for the next call.

## Build and test

Run the following command to build `svg-to-pdf-with-fonts.wasm`, run its Zig unit tests, and run its Node integration tests:

```sh
make -j test-svg-to-pdf-with-fonts
```

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import test from "node:test";

const converterPath = "image/svg+xml/svg-to-pdf-with-fonts.wasm";
const extractorPath = "application/pdf/pdf-extract-text.wasm";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const declaredInputType = `multipart/related;type="image/svg+xml";boundary=${boundary}`;

const converterModule = await WebAssembly.compile(await readFile(converterPath));
const extractorModule = await WebAssembly.compile(await readFile(extractorPath));

const fontFiles = {
  interRegular: "fixtures/inter-4.1/ttf/InterDisplay-Regular.ttf",
  interBold: "fixtures/inter-4.1/ttf/InterDisplay-Bold.ttf",
  interItalic: "fixtures/inter-4.1/ttf/InterDisplay-Italic.ttf",
  interBoldItalic: "fixtures/inter-4.1/ttf/InterDisplay-BoldItalic.ttf",
  interVariable: "fixtures/inter-4.1/InterVariable.ttf",
  ibmPlexMono: "fixtures/tldraw-assets-5.5.1/ttf/IBMPlexMono-Medium.ttf",
  shantellRegular: "fixtures/tldraw-assets-5.5.1/ttf/Shantell_Sans-Informal_Regular.ttf",
  shantellBold: "fixtures/tldraw-assets-5.5.1/ttf/Shantell_Sans-Informal_Bold.ttf",
  dejavuSans: "fixtures/dejavu-fonts-ttf-2.37/ttf/DejaVuSans.ttf",
  dejavuSansOblique: "fixtures/dejavu-fonts-ttf-2.37/ttf/DejaVuSans-Oblique.ttf",
  dejavuSerif: "fixtures/dejavu-fonts-ttf-2.37/ttf/DejaVuSerif.ttf",
  dejavuMono: "fixtures/dejavu-fonts-ttf-2.37/ttf/DejaVuSansMono.ttf",
};
const fonts = Object.fromEntries(
  await Promise.all(Object.entries(fontFiles).map(async ([k, p]) => [k, await readFile(p)])),
);

function createInstance() {
  return new WebAssembly.Instance(converterModule).exports;
}

function decodeResult(result) {
  const bits = BigInt.asUintN(64, result);
  return {
    size: Number(bits & 0xffff_ffffn),
    pointer: Number((bits >> 32n) & 0x7fff_ffffn),
    failed: Number(bits >> 63n),
  };
}

function makeRelated(parts, customBoundary = boundary, closingCrlf = true) {
  const chunks = parts.flatMap(([type, bytes]) => [
    Buffer.from(`--${customBoundary}\r\nContent-Type: ${type}\r\n\r\n`),
    Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes),
    Buffer.from("\r\n"),
  ]);
  chunks.push(Buffer.from(`--${customBoundary}--${closingCrlf ? "\r\n" : ""}`));
  return Buffer.concat(chunks);
}

function render(exports, input) {
  const bytes = Buffer.isBuffer(input) ? input : Buffer.from(input);
  assert.ok(bytes.length <= exports.input_bytes_cap());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), bytes.length).set(bytes);
  const result = decodeResult(exports.render(bytes.length));
  if (result.failed) return result;
  return {
    ...result,
    bytes: Buffer.from(new Uint8Array(exports.memory.buffer, result.pointer, result.size)),
  };
}

function extractText(pdfBytes) {
  const extractor = new WebAssembly.Instance(extractorModule).exports;
  assert.ok(pdfBytes.length <= extractor.input_bytes_cap());
  new Uint8Array(extractor.memory.buffer, extractor.input_ptr(), pdfBytes.length).set(pdfBytes);
  const result = decodeResult(extractor.render(pdfBytes.length));
  assert.equal(result.failed, 0);
  return decoder.decode(new Uint8Array(extractor.memory.buffer, result.pointer, result.size));
}

test("declares multipart/related input, PDF output, and zero imports", () => {
  assert.deepEqual(WebAssembly.Module.imports(converterModule), []);
  const exports = createInstance();
  assert.equal(exports.input_bytes_cap(), 16 * 1024 * 1024);
  assert.equal(exports.input_utf8_cap, undefined);
  assert.equal(exports.output_bytes_cap(), 16 * 1024 * 1024);
  assert.equal(exports.failure_modes_per_input_offset(), 0);
  assert.equal(
    Buffer.from(exports.memory.buffer, exports.input_content_type_ptr(), exports.input_content_type_size()).toString("ascii"),
    declaredInputType,
  );
  assert.equal(
    Buffer.from(exports.memory.buffer, exports.output_content_type_ptr(), exports.output_content_type_size()).toString("ascii"),
    "application/pdf",
  );
});

test("embeds caller-supplied Inter faces, preserves PDF/A-2b, and extracts vector text", () => {
  const exports = createInstance();
  const svg =
    '<svg width="160" height="96"><defs>' +
    '<linearGradient id="sunset" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="160" y2="0"><stop offset="20%" stop-color="#f00"/><stop offset="0.5" stop-color="#f0f"/><stop offset="80%" stop-color="#00f"/></linearGradient>' +
    '<radialGradient id="glow" gradientUnits="userSpaceOnUse" cx="80" cy="48" r="32"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#0ff"/></radialGradient>' +
    '</defs>' +
    '<g transform="translate(4 0)" fill="url(#sunset)"><rect x="0" y="0" width="160" height="96" rx="8"/><g transform="rotate(10 80 48)"><circle cx="80" cy="48" r="32" fill="url(#glow)"/></g></g>' +
    '<g transform="matrix(1 0 0 1 0 0) scale(1 1)" fill="#123"><path d="M 10 10 L 40 30 Z"/><text x="10" y="24" font-size="12" font-family="Inter Display">Regular</text></g>' +
    '<text x="10" y="42" font-size="12" font-family="Inter Display" font-weight="bold">Bold</text>' +
    '<text x="10" y="60" font-size="12" font-family="Inter Display" font-style="italic">Italic</text>' +
    '<text x="10" y="78" font-size="12" font-family="Inter Display" font-weight="700" font-style="italic">Bold Italic</text>' +
    '</svg>';

  const pdf = render(
    exports,
    makeRelated([
      ["image/svg+xml", svg],
      ["font/ttf", fonts.interRegular],
      ["font/ttf", fonts.interBold],
      ["font/ttf", fonts.interItalic],
      ["font/ttf", fonts.interBoldItalic],
    ]),
  );

  assert.equal(pdf.failed, 0);
  assert.match(pdf.bytes.subarray(0, 8).toString("ascii"), /^%PDF-1.7/);
  assert.ok(pdf.bytes.includes(Buffer.from("/Metadata 5 0 R")));
  assert.ok(pdf.bytes.includes(Buffer.from("/S /GTS_PDFA1")));
  assert.ok(pdf.bytes.includes(Buffer.from("/DestOutputProfile 6 0 R")));
  assert.ok(pdf.bytes.includes(Buffer.from('pdfaid:part="2" pdfaid:conformance="B"')));
  assert.ok(pdf.bytes.includes(Buffer.from("/ICCBased 6 0 R")));
  assert.ok(pdf.bytes.includes(Buffer.from("/ID [<5149502D5356472D504446412D3242>")));
  assert.ok(pdf.bytes.includes(Buffer.from("/W [")));
  assert.ok(!pdf.bytes.includes(Buffer.from("/DeviceRGB")));
  assert.ok(pdf.bytes.includes(Buffer.from("/FontFile2")));
  assert.ok(pdf.bytes.includes(Buffer.from("/CIDFontType2")));
  assert.ok(pdf.bytes.includes(Buffer.from("/InterDisplay-Regular")));
  assert.ok(pdf.bytes.includes(Buffer.from("/InterDisplay-Bold")));
  assert.ok(pdf.bytes.includes(Buffer.from("/InterDisplay-Italic")));
  assert.ok(pdf.bytes.includes(Buffer.from("/InterDisplay-BoldItalic")));
  assert.ok(pdf.bytes.includes(Buffer.from("/ShadingType 2")));
  assert.ok(pdf.bytes.includes(Buffer.from("/ShadingType 3")));
  assert.ok(pdf.bytes.includes(Buffer.from("/FunctionType 3")));
  assert.ok(!pdf.bytes.includes(Buffer.from("/Image")));
  assert.equal(extractText(pdf.bytes), "Regular\nBold\nItalic\nBold Italic\n");

  // Reversing font part order still matches every face by its SFNT metadata.
  const reversed = render(
    exports,
    makeRelated([
      ["image/svg+xml", svg],
      ["font/ttf", fonts.interBoldItalic],
      ["font/ttf", fonts.interItalic],
      ["font/ttf", fonts.interBold],
      ["font/ttf", fonts.interRegular],
    ]),
  );
  assert.equal(reversed.failed, 0);
  assert.equal(extractText(reversed.bytes), "Regular\nBold\nItalic\nBold Italic\n");
});

test("embeds only fonts actually used by text elements", () => {
  const exports = createInstance();
  const svg =
    '<svg width="120" height="48">' +
    '<text x="10" y="24" font-size="14" font-family="Inter Display" font-weight="bold">Only Bold</text>' +
    '<text x="10" y="40" font-size="14" font-family="IBM Plex Mono"></text>' +
    '</svg>';
  const pdf = render(
    exports,
    makeRelated([
      ["image/svg+xml", svg],
      ["font/ttf", fonts.interRegular],
      ["font/ttf", fonts.interBold],
      ["font/ttf", fonts.ibmPlexMono],
    ]),
  );
  assert.equal(pdf.failed, 0);
  assert.ok(pdf.bytes.includes(Buffer.from("/InterDisplay-Bold")));
  assert.ok(!pdf.bytes.includes(Buffer.from("/InterDisplay-Regular")));
  assert.ok(!pdf.bytes.includes(Buffer.from("/IBMPlexMono-Medm")));
  assert.equal(extractText(pdf.bytes), "Only Bold\n");
});

test("matches multiple font families, typographic names, oblique, and CSS weights", () => {
  const exports = createInstance();
  const svg =
    '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<!-- multi-font specimen -->\n' +
    '<svg width="400" height="200">' +
    '<g font-size="14" fill="#111">' +
    '<text x="16" y="30" font-family="DejaVu Serif">Serif heading</text>' +
    '<text x="16" y="56" font-family="&quot;IBM Plex Mono&quot;, monospace">const x = 42;</text>' +
    '<text x="16" y="82" font-family="DejaVu Sans" font-style="oblique">Oblique &#8212; &#x2192;</text>' +
    '<text x="16" y="108" font-family="Shantell Sans Informal">Hand regular</text>' +
    '<text x="16" y="134" font-family="Shantell Sans Informal" font-weight="bold">Hand bold</text>' +
    '<text x="16" y="160" font-family="DejaVu Sans Mono">Mono</text>' +
    '</g></svg>';

  const pdf = render(
    exports,
    makeRelated([
      ["image/svg+xml", svg],
      ["font/ttf", fonts.dejavuSans],
      ["font/ttf", fonts.dejavuSansOblique],
      ["font/ttf", fonts.dejavuSerif],
      ["font/ttf", fonts.dejavuMono],
      ["font/ttf", fonts.ibmPlexMono],
      ["font/ttf", fonts.shantellRegular],
      ["font/ttf", fonts.shantellBold],
    ]),
  );

  assert.equal(pdf.failed, 0);
  assert.ok(pdf.bytes.includes(Buffer.from("/DejaVuSerif")));
  assert.ok(pdf.bytes.includes(Buffer.from("/IBMPlexMono-Medm")));
  assert.ok(pdf.bytes.includes(Buffer.from("/DejaVuSans-Oblique")));
  assert.ok(pdf.bytes.includes(Buffer.from("/ShantellSansInformal-Regular")));
  assert.ok(pdf.bytes.includes(Buffer.from("/ShantellSansInformal-Bold")));
  assert.ok(pdf.bytes.includes(Buffer.from("/DejaVuSansMono")));
  // DejaVuSans (upright) was not requested, so it should not be embedded.
  assert.ok(!pdf.bytes.includes(Buffer.from("/BaseFont /DejaVuSans\n")) && !pdf.bytes.includes(Buffer.from("/BaseFont /DejaVuSans ")));
  // FixedPitch (bit 0 = 1) + Nonsymbolic (32) = 33 for DejaVuSansMono.
  assert.ok(pdf.bytes.includes(Buffer.from("/FontName /DejaVuSansMono /Flags 33")));
  // Italic (bit 6 = 64) + Nonsymbolic (32) = 96 for DejaVuSans-Oblique.
  assert.ok(pdf.bytes.includes(Buffer.from("/FontName /DejaVuSans-Oblique /Flags 96")));
  // Shantell Regular is upright (Flags 32), not italic despite slight post.italicAngle.
  assert.ok(pdf.bytes.includes(Buffer.from("/FontName /ShantellSansInformal-Regular /Flags 32")));

  assert.equal(
    extractText(pdf.bytes),
    "Serif heading\nconst x = 42;\nOblique — →\nHand regular\nHand bold\nMono\n",
  );
});

test("supports text-anchor start, middle, and end alignment", () => {
  const exports = createInstance();
  const svg =
    '<svg width="300" height="100">' +
    '<g font-family="DejaVu Sans" font-size="20">' +
    '<text x="150" y="25" text-anchor="start">ABC</text>' +
    '<text x="150" y="55" text-anchor="middle">ABC</text>' +
    '<text x="150" y="85" text-anchor="end">ABC</text>' +
    '</g></svg>';
  const pdf = render(
    exports,
    makeRelated([
      ["image/svg+xml", svg],
      ["font/ttf", fonts.dejavuSans],
    ]),
  );
  assert.equal(pdf.failed, 0);
  assert.equal(extractText(pdf.bytes), "ABC\nABC\nABC\n");

  const ascii = pdf.bytes.toString("latin1");
  const firstX = (y) => {
    const match = ascii.match(new RegExp(`1 0 0 -1 (-?[0-9]+\\.[0-9]+) ${y}\\.000 Tm`));
    assert.ok(match, `missing Tm at y=${y}`);
    return Number(match[1]);
  };
  const xStart = firstX(25);
  const xMiddle = firstX(55);
  const xEnd = firstX(85);
  assert.equal(xStart, 150);
  assert.ok(xMiddle < xStart, `middle (${xMiddle}) should be left of start (${xStart})`);
  assert.ok(xEnd < xMiddle, `end (${xEnd}) should be left of middle (${xMiddle})`);
  assert.ok(Math.abs((xStart - xMiddle) - (xMiddle - xEnd)) < 0.05);
});

test("keeps element and group opacity as native PDF transparency", () => {
  const exports = createInstance();
  const svg =
    '<svg width="96" height="48">' +
    '<rect x="0" y="0" width="96" height="48" fill="#fff"/>' +
    '<g opacity="0.5"><rect x="8" y="8" width="32" height="32" fill="#f00"/><circle cx="32" cy="24" r="16" fill="#00f"/></g>' +
    '<rect x="48" y="8" width="32" height="32" fill="#0f0" stroke="#000" fill-opacity="0.4" stroke-opacity="0.7" opacity="0.6"/>' +
    '</svg>';
  const pdf = render(exports, makeRelated([["image/svg+xml", svg]]));

  assert.equal(pdf.failed, 0);
  assert.ok(pdf.bytes.includes(Buffer.from("/Type /ExtGState /ca 0.500 /CA 0.500")));
  assert.ok(pdf.bytes.includes(Buffer.from("/Type /ExtGState /ca 0.400 /CA 0.700")));
  assert.ok(pdf.bytes.includes(Buffer.from("/Subtype /Form")));
  assert.ok(pdf.bytes.includes(Buffer.from("/Group << /S /Transparency /CS [/ICCBased 6 0 R] /I true /K false >>")));
  assert.ok(pdf.bytes.includes(Buffer.from("/XObject <<")));
  assert.ok(!pdf.bytes.includes(Buffer.from("/Image")));
});

test("reads patched boundary UUID on every call and recovers after rejections", () => {
  const exports = createInstance();
  const svg = '<svg width="48" height="24"><text x="4" y="18" font-size="12">OK</text></svg>';

  // Patch boundary UUID in linear memory.
  const customBoundary = "uuid-12345678-90ab-cdef-1234-567890abcdef";
  const prefixLen = 'multipart/related;type="image/svg+xml";boundary='.length;
  new Uint8Array(exports.memory.buffer, exports.input_content_type_ptr() + prefixLen, customBoundary.length).set(
    encoder.encode(customBoundary),
  );

  const ok = render(
    exports,
    makeRelated([["image/svg+xml", svg], ["font/ttf", fonts.dejavuSans]], customBoundary),
  );
  assert.equal(ok.failed, 0);
  assert.equal(extractText(ok.bytes), "OK\n");

  // Restore default boundary for rejection checks.
  new Uint8Array(exports.memory.buffer, exports.input_content_type_ptr() + prefixLen, boundary.length).set(
    encoder.encode(boundary),
  );

  const rejections = [
    Buffer.from(""),
    Buffer.from(svg),
    makeRelated([["text/html", svg]]),
    makeRelated([["image/svg+xml", svg], ["font/woff2", "wOF2"]]),
    makeRelated([["image/svg+xml", svg], ["font/ttf", "not a font"]]),
    makeRelated([["image/svg+xml", svg], ["font/ttf", fonts.interVariable]]),
    makeRelated([["image/svg+xml", svg]]), // text with no font parts
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><filter/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><defs><filter id="f"/></defs><rect width="5" height="5" filter="url(#f)"/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><defs><mask id="m"/></defs><rect width="5" height="5" mask="url(#m)"/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><defs><clipPath id="c"/></defs><rect width="5" height="5" clip-path="url(#c)"/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><rect width="5" height="5" clip-path="url(#c)"/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="40" height="20" letter-spacing="2"><text x="4" y="14" font-size="12">Hi</text></svg>'], ["font/ttf", fonts.interRegular]]),
    makeRelated([["image/svg+xml", '<svg width="40" height="20"><g letter-spacing="2"><text x="4" y="14" font-size="12">Hi</text></g></svg>'], ["font/ttf", fonts.interRegular]]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"><rect width="5" height="5" style="fill:red"/></svg>']]),
    makeRelated([["image/svg+xml", '<svg width="40" height="20"><text x="0" y="12" font-size="12">😀</text></svg>'], ["font/ttf", fonts.interRegular]]),
    makeRelated([["image/svg+xml", '<svg width="10" height="10"/>'], ...Array.from({ length: 33 }, () => ["font/ttf", fonts.interRegular])]),
    Buffer.from(`--${boundary}\r\nContent-Type: image/svg+xml\r\nContent-Transfer-Encoding: base64\r\n\r\n${svg}\r\n--${boundary}--\r\n`),
  ];

  for (const [i, bad] of rejections.entries()) {
    const res = render(exports, bad);
    assert.deepEqual(res, { size: 0, pointer: 0, failed: 1 }, `rejection case ${i}`);
  }

  // Self-closing root <svg/> is accepted as an empty single-page PDF.
  const emptyPdf = render(exports, makeRelated([["image/svg+xml", '<svg width="10" height="10"/>']]));
  assert.equal(emptyPdf.failed, 0);
  assert.match(emptyPdf.bytes.subarray(0, 8).toString("ascii"), /^%PDF-1.7/);

  // Instance stays usable after all rejections.
  const recovered = render(
    exports,
    makeRelated([["image/svg+xml", svg], ["font/ttf", fonts.interRegular]]),
  );
  assert.equal(recovered.failed, 0);
  assert.equal(extractText(recovered.bytes), "OK\n");

  // Oversized input traps; a fresh instance succeeds afterwards.
  assert.throws(() => exports.render(exports.input_bytes_cap() + 1), WebAssembly.RuntimeError);
  const fresh = createInstance();
  const afterTrap = render(
    fresh,
    makeRelated([["image/svg+xml", svg], ["font/ttf", fonts.interRegular]]),
  );
  assert.equal(afterTrap.failed, 0);
  assert.equal(extractText(afterTrap.bytes), "OK\n");
});

test("CLI hosts build multipart/related from -i and -F and produce identical PDFs", () => {
  const svg =
    '<svg width="240" height="80">' +
    '<rect x="0" y="0" width="240" height="80" rx="8" fill="#f8fafc" stroke="#cbd5e1" stroke-width="2"/>' +
    '<text x="16" y="34" font-size="18" font-family="DejaVu Serif" fill="#0f172a">Invoice #1042</text>' +
    '<text x="16" y="58" font-size="13" font-family="IBM Plex Mono" fill="#475569">Total: $128.00</text>' +
    '</svg>';

  const parts = [
    "-F", `serif=@${fontFiles.dejavuSerif};type=font/ttf`,
    "-F", `mono=@${fontFiles.ibmPlexMono};type=font/ttf`,
  ];

  const hosts = [
    ["Go qip", "./qip", []],
    ["Node qipx", process.execPath, ["npm/qipx/cli.mjs"]],
  ];
  const rustQipx = resolve("rust/qipx/target/debug/qipx");
  if (existsSync(rustQipx)) hosts.push(["Rust qipx", rustQipx, []]);

  let baseline = null;
  for (const [label, command, prefix] of hosts) {
    const result = spawnSync(command, [...prefix, "run", "-i", "-", ...parts, converterPath], {
      input: svg,
      maxBuffer: 16 * 1024 * 1024,
    });
    assert.equal(result.status, 0, `${label}: ${result.stderr}`);
    assert.match(result.stdout.subarray(0, 8).toString("ascii"), /^%PDF-1.7/, label);
    assert.equal(extractText(result.stdout), "Invoice #1042\nTotal: $128.00\n", label);
    if (baseline === null) {
      baseline = result.stdout;
    } else {
      assert.ok(result.stdout.equals(baseline), `${label} output differs from baseline`);
    }
  }
});

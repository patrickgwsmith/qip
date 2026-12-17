<title>Convert JPEG to PDF</title>

# Convert JPEG to PDF

Put a JPEG on a one-page PDF in your browser. The photo is not re-encoded, so it keeps its original quality.

<style>
.file-tool {
  display: grid;
  gap: 1rem;
}
.file-tool input,
.file-tool button {
  font: inherit;
}
.tool-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 0.5rem;
  align-items: center;
}
.tool-status {
  min-height: 1.5rem;
}
.pdf-preview {
  width: min(100%, 42rem);
  aspect-ratio: 3 / 4;
  border: 1px solid color-mix(in srgb, currentColor 20%, transparent);
}
</style>

<div class="file-tool">
  <label>
    <strong>JPEG</strong><br>
    <input id="jpeg-input" type="file" accept="image/jpeg" />
  </label>
  <p class="tool-actions">
    <button id="pdf-download" type="button" disabled>Download PDF</button>
    <span id="pdf-status" class="tool-status" role="status"></span>
  </p>
  <iframe id="pdf-preview" class="pdf-preview" title="PDF preview" hidden></iframe>
</div>

<script type="module">
import { contentComponent, contentTypeBytes } from "/qip-runner.js";

const fileInput = document.getElementById("jpeg-input");
const downloadButton = document.getElementById("pdf-download");
const status = document.getElementById("pdf-status");
const preview = document.getElementById("pdf-preview");
const componentModule = await WebAssembly.compileStreaming(fetch("/image/jpeg/jpeg-to-pdf.wasm"));
const jpegToPdf = contentComponent(
  contentTypeBytes("image/jpeg"),
  componentModule,
  contentTypeBytes("application/pdf"),
);
let currentUrl = "";
let currentName = "image.pdf";

function clearResult() {
  if (currentUrl !== "") URL.revokeObjectURL(currentUrl);
  currentUrl = "";
  downloadButton.disabled = true;
  preview.hidden = true;
  preview.removeAttribute("src");
}

fileInput.addEventListener("change", async () => {
  const file = fileInput.files?.[0];
  if (!file) return;
  clearResult();
  try {
    const inputBytes = new Uint8Array(await file.arrayBuffer());
    const pdf = jpegToPdf(inputBytes);
    currentUrl = URL.createObjectURL(new Blob([pdf], { type: "application/pdf" }));
    currentName = file.name.replace(/\.jpe?g$/i, "") + ".pdf";
    preview.src = currentUrl;
    preview.hidden = false;
    downloadButton.disabled = false;
    status.textContent = "PDF ready (" + Math.ceil(pdf.length / 1024) + " KB).";
  } catch (error) {
    status.textContent = "Could not convert: " + (error instanceof Error ? error.message : String(error));
  }
});

downloadButton.addEventListener("click", () => {
  if (currentUrl === "") return;
  const link = document.createElement("a");
  link.href = currentUrl;
  link.download = currentName;
  link.click();
});
</script>

The file stays on your device. The page runs [`jpeg-to-pdf.wasm`](/image/jpeg/jpeg-to-pdf.wasm) in the browser and sends nothing to a server.

## How it works

PDF can store JPEG data directly with its `DCTDecode` filter, and the PDF reader decodes it. The component does not decode the image. It reads the JPEG headers, copies the JPEG bytes into the PDF unchanged, and adds about 700 bytes of PDF structure. The same JPEG always gives the same PDF, because the component writes no dates or random IDs.

The component reads these headers:

- **Frame header (SOF):** width, height, and the number of color components. Grayscale, RGB and CMYK JPEGs are supported.
- **JFIF density:** the page size. A 3000 px wide photo at 300 dpi gives a 10-inch (720 pt) wide page. When the JPEG has no density, one pixel is one point (72 dpi).
- **EXIF orientation:** rotates or flips the image on the page, so photos that phones store sideways come out upright.
- **Adobe marker:** marks the CMYK data as inverted, so a CMYK JPEG saved by Photoshop is not shown as a negative.

## Limits

- One JPEG gives one page, and the page is the size of the image. There is no option for A4 or Letter pages with margins.
- The input limit is 24 MiB.
- Baseline and progressive JPEGs work. Lossless, hierarchical, arithmetic-coded and 12-bit JPEGs are rejected, because PDF readers do not have to support them. The error shows the byte offset of the header that caused the rejection.
- Embedded ICC color profiles are not copied into the PDF. The image uses the PDF device color spaces, which most readers show as sRGB. Wide-gamut photos, such as Display P3 photos from phones, can look less saturated.
- The component does not check the compressed image data. A JPEG with damaged image data still gives a PDF, and the reader shows the damage.

## CLI equivalent

```bash
npx qipdo qip.dev image/jpeg/jpeg-to-pdf.wasm < photo.jpg > photo.pdf
```

To remove the GPS location first, add the [location stripper](/image/jpeg-location-stripper) before it:

```bash
npx qipdo qip.dev -i photo.jpg -o photo.pdf \
  image/jpeg/jpeg-strip-gps-exif.wasm \
  image/jpeg/jpeg-to-pdf.wasm
```

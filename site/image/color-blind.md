<title>Color blindness simulator</title>

# Color blindness simulator

See how an image may look to people with a color vision deficiency. Use it to
check that charts, maps, and interfaces still make sense without relying on
color alone. Images stay in your browser.

<style>
.cvd-tool {
  display: grid;
  gap: 1rem;
}
.cvd-tool input,
.cvd-tool button {
  font: inherit;
}
.cvd-options {
  display: flex;
  flex-wrap: wrap;
  gap: 0.75rem 1.5rem;
  align-items: end;
}
.cvd-options fieldset {
  display: flex;
  flex-wrap: wrap;
  gap: 0.25rem 1rem;
  margin: 0;
  padding: 0;
  border: 0;
}
.cvd-options legend {
  padding: 0;
  margin-bottom: 0.25rem;
  font-weight: bold;
}
.cvd-options label {
  display: grid;
  gap: 0.25rem;
}
.cvd-options fieldset label {
  display: flex;
  gap: 0.35rem;
  align-items: center;
}
.cvd-options input[type="range"] {
  width: min(16rem, 65vw);
}
.cvd-status {
  min-height: 1.5rem;
  margin: 0;
  font-variant-numeric: tabular-nums;
}
.cvd-compare {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr));
  gap: 1rem;
  margin: 0;
}
.cvd-compare figure {
  display: grid;
  gap: 0.4rem;
  margin: 0;
}
.cvd-compare canvas {
  display: block;
  width: 100%;
  height: auto;
  background: repeating-conic-gradient(#ddd 0 25%, #fff 0 50%) 50% / 1rem 1rem;
}
</style>

<div class="cvd-tool">
  <label>
    <strong>Image</strong> (JPEG, PNG, WebP, AVIF, or GIF)<br>
    <input id="cvd-input" type="file" accept="image/*">
  </label>

  <div class="cvd-options">
    <fieldset>
      <legend>Type</legend>
      <label><input type="radio" name="cvd-type" value="protan" checked> Protan (red)</label>
      <label><input type="radio" name="cvd-type" value="deutan"> Deutan (green)</label>
      <label><input type="radio" name="cvd-type" value="tritan"> Tritan (blue)</label>
    </fieldset>
    <label>Severity: <output id="cvd-severity-output">100%</output>
      <input id="cvd-severity" type="range" min="0" max="100" step="10" value="100">
    </label>
    <button id="cvd-download" type="button" disabled>Download PNG</button>
  </div>

  <p id="cvd-status" class="cvd-status" role="status" aria-live="polite"></p>

  <div class="cvd-compare">
    <figure>
      <canvas id="cvd-original" width="0" height="0"></canvas>
      <figcaption>Original</figcaption>
    </figure>
    <figure>
      <canvas id="cvd-simulated" width="0" height="0"></canvas>
      <figcaption id="cvd-simulated-caption">Simulated</figcaption>
    </figure>
  </div>
</div>

<script type="module">
const fileInput = document.getElementById("cvd-input");
const severityInput = document.getElementById("cvd-severity");
const severityOutput = document.getElementById("cvd-severity-output");
const downloadButton = document.getElementById("cvd-download");
const status = document.getElementById("cvd-status");
const originalCanvas = document.getElementById("cvd-original");
const simulatedCanvas = document.getElementById("cvd-simulated");
const simulatedCaption = document.getElementById("cvd-simulated-caption");
const typeInputs = document.querySelectorAll('input[name="cvd-type"]');

const MAX_EDGE = 1600;
const converterURL = "/image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.wasm";
const filters = {
  protan: { url: "/image/ktx2/ktx2-rgba32float-color-blind-protan.wasm", name: "Protan" },
  deutan: { url: "/image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm", name: "Deutan" },
  tritan: { url: "/image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm", name: "Tritan" },
};

const modules = new Map();
const instances = new Map();
let sourceKTX2 = null;
let sourceName = "sample";
let generation = 0;

function loadModule(url) {
  let module = modules.get(url);
  if (!module) {
    module = WebAssembly.compileStreaming(fetch(url).then((response) => {
      if (!response.ok) throw Error(`Could not load ${url}.`);
      return response;
    }));
    modules.set(url, module);
    module.catch(() => modules.delete(url));
  }
  return module;
}

async function instanceFor(url) {
  let exports = instances.get(url);
  if (!exports) {
    exports = new WebAssembly.Instance(await loadModule(url)).exports;
    instances.set(url, exports);
  }
  return exports;
}

function render(url, exports, input, beforeRender = () => {}) {
  const cap = Number(exports.input_bytes_cap()) >>> 0;
  if (input.length > cap) throw Error("Image is too large for this component.");
  try {
    new Uint8Array(exports.memory.buffer, Number(exports.input_ptr()) >>> 0, input.length).set(input);
    beforeRender(exports);
    const bits = BigInt.asUintN(64, exports.render(input.length));
    if ((bits & (1n << 63n)) !== 0n) throw Error("The component rejected this image.");
    const size = Number(bits & 0xffff_ffffn);
    const pointer = Number((bits >> 32n) & 0x7fff_ffffn);
    if (pointer + size > exports.memory.buffer.byteLength) throw Error("Component output is out of bounds.");
    return new Uint8Array(exports.memory.buffer, pointer, size).slice();
  } catch (error) {
    // A trap leaves the instance unusable, so make a fresh one next time.
    if (error instanceof WebAssembly.RuntimeError) instances.delete(url);
    throw error;
  }
}

// 32-bit bottom-up BMP with straight alpha, as the converter expects.
function imageDataToBMP(image) {
  const { width, height, data } = image;
  const stride = width * 4;
  const bmp = new Uint8Array(54 + stride * height);
  const view = new DataView(bmp.buffer);
  bmp[0] = 0x42;
  bmp[1] = 0x4d;
  view.setUint32(2, bmp.length, true);
  view.setUint32(10, 54, true);
  view.setUint32(14, 40, true);
  view.setInt32(18, width, true);
  view.setInt32(22, height, true);
  view.setUint16(26, 1, true);
  view.setUint16(28, 32, true);
  for (let y = 0; y < height; y++) {
    const row = 54 + (height - 1 - y) * stride;
    for (let x = 0; x < width; x++) {
      const from = (y * width + x) * 4;
      const to = row + x * 4;
      bmp[to] = data[from + 2];
      bmp[to + 1] = data[from + 1];
      bmp[to + 2] = data[from];
      bmp[to + 3] = data[from + 3];
    }
  }
  return bmp;
}

function linearToSRGB(value) {
  const v = Math.min(1, Math.max(0, value));
  const encoded = v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055;
  return Math.round(encoded * 255);
}

function ktx2ToImageData(bytes) {
  if (bytes.length < 104) throw Error("Component did not return a complete KTX2 image.");
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const width = view.getUint32(20, true);
  const height = view.getUint32(24, true);
  const offset = Number(view.getBigUint64(80, true));
  const count = width * height;
  if (offset + count * 16 > bytes.length) throw Error("KTX2 level is truncated.");
  const image = new ImageData(width, height);
  for (let i = 0; i < count * 4; i += 4) {
    const at = offset + i * 4;
    image.data[i] = linearToSRGB(view.getFloat32(at, true));
    image.data[i + 1] = linearToSRGB(view.getFloat32(at + 4, true));
    image.data[i + 2] = linearToSRGB(view.getFloat32(at + 8, true));
    image.data[i + 3] = Math.round(Math.min(1, Math.max(0, view.getFloat32(at + 12, true))) * 255);
  }
  return image;
}

function drawSource(source, width, height) {
  const scale = Math.min(1, MAX_EDGE / Math.max(width, height));
  originalCanvas.width = Math.max(1, Math.round(width * scale));
  originalCanvas.height = Math.max(1, Math.round(height * scale));
  const context = originalCanvas.getContext("2d", { colorSpace: "srgb" });
  context.clearRect(0, 0, originalCanvas.width, originalCanvas.height);
  context.drawImage(source, 0, 0, originalCanvas.width, originalCanvas.height);
  return { image: context.getImageData(0, 0, originalCanvas.width, originalCanvas.height), scaled: scale < 1 };
}

function drawSample() {
  const width = 960;
  const height = 400;
  const canvas = new OffscreenCanvas(width, height);
  const context = canvas.getContext("2d");
  for (let x = 0; x < width; x++) {
    context.fillStyle = `hsl(${(x / width) * 360} 100% 50%)`;
    context.fillRect(x, 0, 1, 160);
  }
  const colors = ["#d62728", "#2ca02c", "#1f77b4", "#ff7f0e", "#9467bd", "#8c564b", "#e377c2", "#7f7f7f", "#bcbd22", "#17becf"];
  const swatch = width / colors.length;
  colors.forEach((color, i) => {
    context.fillStyle = color;
    context.fillRect(i * swatch, 160, swatch, 120);
  });
  const ramp = context.createLinearGradient(0, 0, width, 0);
  ramp.addColorStop(0, "#000");
  ramp.addColorStop(1, "#fff");
  context.fillStyle = ramp;
  context.fillRect(0, 280, width, 120);
  return drawSource(canvas, width, height);
}

async function setSource(image, name, scaled) {
  const run = ++generation;
  sourceKTX2 = null;
  sourceName = name;
  status.textContent = "Loading components…";
  try {
    const converter = await instanceFor(converterURL);
    if (run !== generation) return;
    sourceKTX2 = render(converterURL, converter, imageDataToBMP(image));
    await simulate(scaled ? `Preview reduced to ${image.width}×${image.height}.` : "");
  } catch (error) {
    if (run !== generation) return;
    status.textContent = error instanceof Error ? error.message : String(error);
  }
}

function selectedType() {
  return [...typeInputs].find((input) => input.checked)?.value ?? "protan";
}

async function simulate(note = "") {
  if (sourceKTX2 === null) return;
  const run = ++generation;
  const type = selectedType();
  const severity = Number(severityInput.value) / 100;
  const filter = filters[type];
  try {
    const exports = await instanceFor(filter.url);
    if (run !== generation) return;
    const start = performance.now();
    const output = render(filter.url, exports, sourceKTX2, (e) => e.uniform_set_severity(severity));
    const elapsed = performance.now() - start;
    const image = ktx2ToImageData(output);
    simulatedCanvas.width = image.width;
    simulatedCanvas.height = image.height;
    simulatedCanvas.getContext("2d").putImageData(image, 0, 0);
    simulatedCaption.textContent = `${filter.name}, severity ${Math.round(severity * 100)}%`;
    downloadButton.disabled = false;
    status.textContent = `${note} Simulated in ${elapsed.toFixed(1)} ms.`.trim();
  } catch (error) {
    if (run !== generation) return;
    status.textContent = error instanceof Error ? error.message : String(error);
  }
}

fileInput.addEventListener("change", async () => {
  const file = fileInput.files?.[0];
  if (!file) return;
  try {
    const bitmap = await createImageBitmap(file);
    const { image, scaled } = drawSource(bitmap, bitmap.width, bitmap.height);
    bitmap.close();
    await setSource(image, file.name.replace(/\.[^.]+$/, ""), scaled);
  } catch (error) {
    status.textContent = `Could not read ${file.name}. Try a JPEG, PNG, or WebP image.`;
  }
});
severityInput.addEventListener("input", () => {
  severityOutput.value = `${severityInput.value}%`;
  simulate();
});
for (const input of typeInputs) input.addEventListener("change", () => simulate());
downloadButton.addEventListener("click", () => {
  simulatedCanvas.toBlob((blob) => {
    if (!blob) return;
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `${sourceName}-${selectedType()}-${severityInput.value}.png`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }, "image/png");
});

const sample = drawSample();
setSource(sample.image, "sample", false);
</script>

## Types

- **Protan** — reduced sensitivity to red light. About 1 in 50 men.
- **Deutan** — reduced sensitivity to green light, the most common type. About
  1 in 16 men.
- **Tritan** — reduced sensitivity to blue light. Rare.

Severity 100% simulates dichromacy, where one cone type is missing. Lower
values simulate milder anomalous trichromacy, which is more common.

## Accuracy

These are models, not anyone’s exact experience. Two people with the same type
can see colors differently, and displays and lighting matter too. Protan and
deutan use [Machado et al. 2009](https://www.inf.ufrgs.br/~oliveira/pubs_files/CVD_Simulation/CVD_Simulation.html).
Tritan uses [Brettel, Viénot & Mollon 1997](https://doi.org/10.1364/JOSAA.14.002647),
blended with the original for lower severities. The
[DaltonLens simulator](https://daltonlens.org/colorblindness-simulator)
compares these and other methods.

If something is hard to tell apart here, add labels, patterns, or contrast
rather than relying on hue.

Large images are reduced to 1600 pixels on the longest edge for the preview.

## CLI

```sh
npx qipdo qip.dev \
  image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.wasm \
  image/ktx2/ktx2-r8g8b8a8-srgb-to-ktx2-rgba32float.wasm \
  image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm \
  -u severity=0.6 \
  image/ktx2/ktx2-rgba32float-to-ktx2-r8g8b8a8-srgb.wasm \
  image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm \
  < chart.jpg > chart-deutan.png
```

The filters read and write linear BT.709 RGBA32F KTX2 and keep alpha.

## Download

- <a href="/image/ktx2/ktx2-rgba32float-color-blind-protan.wasm" download>ktx2-rgba32float-color-blind-protan.wasm</a> — <qip-content-size src="/image/ktx2/ktx2-rgba32float-color-blind-protan.wasm"></qip-content-size>
- <a href="/image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm" download>ktx2-rgba32float-color-blind-deutan.wasm</a> — <qip-content-size src="/image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm"></qip-content-size>
- <a href="/image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm" download>ktx2-rgba32float-color-blind-tritan.wasm</a> — <qip-content-size src="/image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm"></qip-content-size>

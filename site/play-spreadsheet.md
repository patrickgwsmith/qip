# Spreadsheet

A small spreadsheet with formulas and a live chart. Select a range to chart it.

<style>
@font-face {
  font-family: "QIP Spreadsheet Inter";
  src: url("/fonts/InterDisplay-Regular.ttf") format("truetype");
  font-weight: 400;
  font-display: swap;
}
@font-face {
  font-family: "QIP Spreadsheet Inter";
  src: url("/fonts/InterDisplay-Bold.ttf") format("truetype");
  font-weight: 700;
  font-display: swap;
}
.spreadsheet-renderers { display: flex; gap: 1rem; margin: 1rem 0; }
.spreadsheet-renderers label { display: inline-flex; align-items: center; gap: 0.35rem; cursor: pointer; }
</style>

<fieldset class="spreadsheet-renderers" aria-label="Spreadsheet renderer">
  <label><input type="radio" name="spreadsheet-renderer" value="ktx2" checked> KTX2 pixels</label>
  <label><input type="radio" name="spreadsheet-renderer" value="svg"> SVG vectors</label>
</fieldset>

<div id="spreadsheet-ktx-panel">
  <qip-play aria-label="Spreadsheet" canvas-width="min(100%, 375px)">
    <source src="/gui/spreadsheet.wasm" type="application/wasm" />
  </qip-play>
</div>
<div id="spreadsheet-svg-panel" hidden>
  <qip-play aria-label="Spreadsheet" canvas-width="min(100%, 375px)" svg-inline no-text-selection svg-width="375" svg-height="667">
    <source src="/gui/spreadsheet-svg.wasm" type="application/wasm" />
  </qip-play>
</div>

<script type="module">
for (const radio of document.querySelectorAll('input[name="spreadsheet-renderer"]')) {
  radio.addEventListener("change", () => {
    document.querySelector("#spreadsheet-ktx-panel").hidden = radio.value !== "ktx2";
    document.querySelector("#spreadsheet-svg-panel").hidden = radio.value !== "svg";
  });
}
</script>

Formulas support `+ - * / ^ %`, comparisons, ranges like `B2:D6`, `$` pinning,
and `SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT`, `ROUND`, `ABS`, `SQRT` and `IF`.

Type to replace a cell, or press `F2` or double-click to edit it. While typing
a formula, click cells to insert references. `Ctrl`/`Cmd` with `C` `X` `V`
copies, cuts and pastes, `D`/`R` fills down or right, `B` toggles bold, and `Z`
undoes.

Both renderers run the same Zig code. The KTX2 one draws a 750×1334 frame and
rasterizes Inter itself. The SVG one writes rectangles, paths and text, and
lets the browser draw the text in Inter Display.

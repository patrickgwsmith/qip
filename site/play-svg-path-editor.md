# SVG Path Editor

Edit an SVG's paths with Illustrator-style Pen (`P`), Direct Selection (`A`) and Selection (`V`) tools, leaving the rest of the document untouched.

<p class="tool-actions">
  <label>
    <strong>Upload SVG file</strong>
    <input id="svg-path-editor-file" type="file" accept=".svg,image/svg+xml">
  </label>
  <button id="svg-path-editor-download" type="button">Download SVG</button>
  <span id="svg-path-editor-status" class="tool-status" role="status"></span>
</p>

<qip-play id="svg-path-editor" aria-label="SVG path editor" canvas-width="min(100%, 800px)">
  <source name="input" src="/example.svg" type="image/svg+xml">
  <source src="/gui/svg-path-editor.wasm" type="application/wasm">
</qip-play>

<script type="module">
  // Matches INPUT_CAP in gui/svg-path-editor.zig.
  const INPUT_CAP = 1024 * 1024;
  const fileInput = document.getElementById("svg-path-editor-file");
  const status = document.getElementById("svg-path-editor-status");
  const downloadButton = document.getElementById("svg-path-editor-download");
  let uploadURL = "";
  let fileName = "example.svg";

  // Replays the session into a fresh editor without the editing overlay, which
  // also restores the document's own width, height and viewBox, and saves it.
  downloadButton.addEventListener("click", async () => {
    let blob;
    try {
      blob = await document.getElementById("svg-path-editor").renderOutput({ editing: 0 });
    } catch (err) {
      status.textContent = `Could not export: ${err instanceof Error ? err.message : err}`;
      return;
    }
    const link = document.createElement("a");
    link.href = URL.createObjectURL(blob);
    link.download = fileName;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 0);
  });

  fileInput.addEventListener("change", () => {
    const file = fileInput.files?.[0];
    if (!file) return;
    if (file.size > INPUT_CAP) {
      status.textContent = `${file.name} is larger than the editor's 1 MB limit.`;
      return;
    }
    // Restart the editor with the file as its input. A fresh element is built
    // because <qip-play> replaces its <source> children once it starts.
    const previousURL = uploadURL;
    uploadURL = URL.createObjectURL(file.slice(0, file.size, "image/svg+xml"));
    const player = document.getElementById("svg-path-editor");
    const next = document.createElement("qip-play");
    for (const name of ["id", "aria-label", "canvas-width"]) next.setAttribute(name, player.getAttribute(name));
    const input = document.createElement("source");
    Object.assign(input, { src: uploadURL, type: "image/svg+xml" });
    input.setAttribute("name", "input");
    const wasm = document.createElement("source");
    Object.assign(wasm, { src: "/gui/svg-path-editor.wasm", type: "application/wasm" });
    next.append(input, wasm);
    player.replaceWith(next);
    if (previousURL) URL.revokeObjectURL(previousURL);
    fileName = file.name;
    status.textContent = `Editing ${file.name}.`;
    fileInput.value = "";
  });
</script>

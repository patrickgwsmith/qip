import assert from "node:assert/strict";
import test from "node:test";

let QIPPlayElement;
globalThis.HTMLElement = class {
  constructor() { this.children = []; this._attrs = new Map(); }
  hasAttribute(name) { return this._attrs.has(name); }
  getAttribute(name) { return this._attrs.get(name) || ""; }
  removeAttribute(name) { this._attrs.delete(name); }
  querySelector() { return null; }
  addEventListener() {}
  removeEventListener() {}
};
globalThis.customElements = {
  get() { return undefined; },
  define(name, value) { if (name === "qip-play") QIPPlayElement = value; },
};

function imageElement() {
  return {
    style: {}, tabIndex: -1, draggable: true, src: "", onload: null, onerror: null,
    focused: false, captured: [], released: [], children: [], attributes: new Map(),
    addEventListener() {}, removeEventListener() {},
    setAttribute(name, value) { this.attributes.set(name, value); },
    replaceChildren(...children) { this.children = children; },
    focus() { this.focused = true; },
    setPointerCapture(id) { this.captured.push(id); },
    hasPointerCapture(id) { return this.captured.includes(id); },
    releasePointerCapture(id) { this.released.push(id); },
    getBoundingClientRect() { return { left: 10, top: 20, width: 400, height: 300 }; },
  };
}

globalThis.document = {
  baseURI: "http://example.test/", hidden: false, activeElement: null,
  createElement(name) { return name === "img" || name === "div" ? imageElement() : { style: {}, setAttribute() {} }; },
  addEventListener() {}, removeEventListener() {},
};
globalThis.getComputedStyle = () => ({ getPropertyValue() { return ""; } });
await import("../site/_elements/qip-play.js");

function inputExports() {
  const memory = new WebAssembly.Memory({ initial: 2 });
  new TextEncoder().encodeInto("image/svg+xml", new Uint8Array(memory.buffer, 0, 13));
  return {
    memory,
    input_ptr() { return 100; },
    input_utf8_cap() { return 1024; },
    input_content_type_ptr() { return 0; },
    input_content_type_size() { return 13; },
  };
}

test("named source input takes precedence over inline input and is initialization-only", async () => {
  const element = new QIPPlayElement();
  const exports = inputExports();
  element._exports = exports;
  element._memory = exports.memory;
  const source = { getAttribute(name) { return name === "src" ? "/drawing.svg" : name === "type" ? "image/svg+xml" : ""; } };
  const inlineListeners = [];
  const inline = { value: "<svg id=\"inline\"/>", textContent: "", addEventListener(type) { inlineListeners.push(type); } };
  const oldFetch = globalThis.fetch;
  globalThis.fetch = async () => ({ ok: true, async arrayBuffer() { return new TextEncoder().encode("<svg id=\"source\"/>").buffer; } });
  try { await element._setupInitialInput(source, inline); } finally { globalThis.fetch = oldFetch; }
  const text = new TextDecoder().decode(new Uint8Array(exports.memory.buffer, 100, element._inputSize));
  assert.equal(text, '<svg id="source"/>');
  assert.deepEqual(inlineListeners, []);
});

test("SVG image is focusable, non-draggable, captures pointers, and maps to 800 by 600", () => {
  const element = new QIPPlayElement();
  const events = [];
  element._exports = { pointer_event(mask, x, y) { events.push({ mask, x, y }); return 1; } };
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._resumeLoop = () => {};
  element._installSVGPresentation();
  assert.equal(element._canvas.draggable, false);
  assert.equal(element._canvas.tabIndex, 0);
  const native = { type: "pointerdown", pointerId: 7, buttons: 1, clientX: 210, clientY: 170, preventDefault() {} };
  element._dispatchPointer(native);
  assert.equal(element._canvas.focused, true);
  assert.deepEqual(element._canvas.captured, [7]);
  assert.deepEqual(element._pendingEvents[0], { type: "pointer", buttonMask: 1, x: 400, y: 300, timeMS: 0, sequence: 1 });
});

test("inline SVG uses declared dimensions for its aspect ratio and pointer coordinates", () => {
  const element = new QIPPlayElement();
  element._attrs.set("svg-inline", "");
  element._attrs.set("svg-width", "820");
  element._attrs.set("svg-height", "540");
  element._exports = { pointer_event() { return 1; } };
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._resumeLoop = () => {};
  element._installSVGPresentation();
  assert.equal(element._canvas.style.aspectRatio, "820 / 540");
  element._dispatchPointer({ type: "pointermove", buttons: 0, clientX: 210, clientY: 170, preventDefault() {} });
  assert.deepEqual(element._pendingEvents[0], { type: "pointer", buttonMask: 0, x: 410, y: 270, timeMS: 0, sequence: 1 });
});

test("pointer modifiers recover Shift when the SVG gains focus on pointerdown", () => {
  const element = new QIPPlayElement();
  element._exports = { key_event() { return 0; }, pointer_event() { return 1; } };
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._resumeLoop = () => {};
  element._installSVGPresentation();
  element._dispatchPointer({
    type: "pointerdown", pointerId: 8, buttons: 1, shiftKey: true, altKey: false,
    clientX: 110, clientY: 70, preventDefault() {},
  });
  assert.deepEqual(element._pendingEvents.map(({ type, keysym, flags, buttonMask }) => ({ type, keysym, flags, buttonMask })), [
    { type: "key", keysym: 0xffe1, flags: 5, buttonMask: undefined },
    { type: "pointer", keysym: undefined, flags: undefined, buttonMask: 1 },
  ]);
});

test("SVG presentation revokes the replaced Blob URL after the current load", () => {
  const element = new QIPPlayElement();
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._steps = [];
  element._installSVGPresentation();
  const created = [];
  const revoked = [];
  const oldCreate = URL.createObjectURL;
  const oldRevoke = URL.revokeObjectURL;
  URL.createObjectURL = () => `blob:test-${created.push(1)}`;
  URL.revokeObjectURL = (url) => revoked.push(url);
  const bytes = new TextEncoder().encode("<svg/>");
  new Uint8Array(element._memory.buffer, 0, bytes.length).set(bytes);
  const rendered = { memory: element._memory, outputPtr: 0, outputLen: bytes.length, outputCapacity: 1024 };
  try {
    element._presentSVGOutput(rendered, 1, "initial");
    const staleLoad = element._canvas.onload;
    element._presentSVGOutput(rendered, 1);
    staleLoad();
    assert.deepEqual(revoked, []);
    element._canvas.onload();
    assert.deepEqual(revoked, ["blob:test-1"]);
    element.disconnectedCallback();
    assert.deepEqual(revoked, ["blob:test-1", "blob:test-2"]);
  } finally {
    URL.createObjectURL = oldCreate;
    URL.revokeObjectURL = oldRevoke;
  }
});

test("inline SVG swaps only the child and keeps the focused pointer surface", () => {
  const element = new QIPPlayElement();
  element._attrs.set("svg-inline", "");
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._steps = [];
  element._installSVGPresentation();
  const surface = element._canvas;
  const oldParser = globalThis.DOMParser;
  const oldCreate = URL.createObjectURL;
  globalThis.DOMParser = class {
    parseFromString(markup, type) {
      assert.equal(type, "image/svg+xml");
      return { documentElement: { localName: "svg", namespaceURI: "http://www.w3.org/2000/svg", style: {}, markup } };
    }
  };
  URL.createObjectURL = () => { throw new Error("inline SVG must not create a Blob URL"); };
  try {
    surface.focus();
    surface.setPointerCapture(5);
    for (const markup of ["<svg id=\"first\"/>", "<svg id=\"second\"/>"]) {
      const bytes = new TextEncoder().encode(markup);
      new Uint8Array(element._memory.buffer, 0, bytes.length).set(bytes);
      element._presentSVGOutput({ memory: element._memory, outputPtr: 0, outputLen: bytes.length, outputCapacity: 1024 }, 1);
      assert.equal(element._canvas, surface);
      assert.equal(surface.children.length, 1);
    }
    assert.equal(surface.children[0].markup, '<svg id="second"/>');
    assert.equal(surface.focused, true);
    assert.deepEqual(surface.captured, [5]);
    assert.equal(surface.children[0].style.width, "100%");
    assert.equal(surface.style.userSelect, "text");
    element._exports = { pointer_event() { return 0; } };
    element._resumeLoop = () => {};
    let prevented = 0;
    element._dispatchPointer({
      type: "pointerdown", pointerType: "mouse", pointerId: 6, buttons: 1,
      clientX: 110, clientY: 70, preventDefault() { prevented++; },
    });
    assert.equal(prevented, 0);
    element._dispatchPointer({
      type: "pointerdown", pointerType: "touch", pointerId: 7, buttons: 1,
      clientX: 110, clientY: 70, preventDefault() { prevented++; },
    });
    assert.equal(prevented, 1);
    const captures = surface.captured.length;
    element._dispatchPointer({
      type: "pointerdown", pointerType: "mouse", pointerId: 8, buttons: 1,
      target: { closest(selector) { return selector === "text" ? {} : null; } },
      clientX: 110, clientY: 70, preventDefault() { prevented++; },
    });
    assert.equal(surface.captured.length, captures);
  } finally {
    globalThis.DOMParser = oldParser;
    URL.createObjectURL = oldCreate;
  }
});

function relatedSVGOutput(element, markup, rootType = "image/svg+xml") {
  const boundary = "uuid-11111111-2222-3333-4444-555555555555";
  const encoder = new TextEncoder();
  const bytes = encoder.encode(
    "--" + boundary + "\r\nContent-Type: " + rootType + "\r\n\r\n" + markup +
    "\r\n--" + boundary + "\r\nContent-Type: font/woff2\r\n\r\n\x00\xff\r\n--" + boundary + "--\r\n",
  );
  new Uint8Array(element._memory.buffer, 0, bytes.length).set(bytes);
  element._relatedDelimiter = encoder.encode("\r\n--" + boundary);
  return { memory: element._memory, outputPtr: 0, outputLen: bytes.length, outputCapacity: 1024 };
}

test("SVG presentation shows only the root of multipart/related output", async () => {
  const element = new QIPPlayElement();
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._steps = [];
  element._installSVGPresentation();
  const blobs = [];
  const oldCreate = URL.createObjectURL;
  URL.createObjectURL = (blob) => `blob:test-${blobs.push(blob)}`;
  try {
    element._presentSVGOutput(relatedSVGOutput(element, '<svg id="root"/>'), 1);
    assert.equal(blobs[0].type, "image/svg+xml");
    assert.equal(await blobs[0].text(), '<svg id="root"/>');
    assert.throws(
      () => element._presentSVGOutput(relatedSVGOutput(element, "<svg/>", "image/png"), 1),
      /root part must be image\/svg\+xml, got image\/png/,
    );
  } finally {
    URL.createObjectURL = oldCreate;
  }

  const inline = new QIPPlayElement();
  inline._attrs.set("svg-inline", "");
  inline._memory = new WebAssembly.Memory({ initial: 1 });
  inline._steps = [];
  inline._installSVGPresentation();
  const oldParser = globalThis.DOMParser;
  globalThis.DOMParser = class {
    parseFromString(markup) {
      return { documentElement: { localName: "svg", namespaceURI: "http://www.w3.org/2000/svg", style: {}, markup } };
    }
  };
  try {
    inline._presentSVGOutput(relatedSVGOutput(inline, '<svg id="inline-root"/>'), 1);
    assert.equal(inline._canvas.children[0].markup, '<svg id="inline-root"/>');
  } finally {
    globalThis.DOMParser = oldParser;
  }
});

test("no-text-selection lets inline SVG card labels start a captured drag", () => {
  const element = new QIPPlayElement();
  element._attrs.set("svg-inline", "");
  element._attrs.set("no-text-selection", "");
  element._exports = { pointer_event() { return 1; } };
  element._memory = new WebAssembly.Memory({ initial: 1 });
  element._resumeLoop = () => {};
  element._installSVGPresentation();
  assert.equal(element._canvas.style.userSelect, "none");

  let prevented = 0;
  element._dispatchPointer({
    type: "pointerdown", pointerType: "mouse", pointerId: 9, buttons: 1,
    target: { closest(selector) { return selector === "text" ? {} : null; } },
    clientX: 110, clientY: 70, preventDefault() { prevented++; },
  });
  assert.equal(prevented, 1);
  assert.deepEqual(element._canvas.captured, [9]);
  assert.equal(element._pendingEvents[0].buttonMask, 1);
});

test("renderOutput replays the session into a fresh instance with uniforms overridden", async () => {
  const { readFile } = await import("node:fs/promises");
  const moduleBytes = await readFile("gui/svg-path-editor.wasm");
  const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30" viewBox="0 0 800 600"><path d="M100 100 L200 100"/></svg>';
  const source = (attrs) => ({
    localName: "source", getAttributeNames: () => Object.keys(attrs), getAttribute: (name) => attrs[name] ?? null,
  });
  const element = new QIPPlayElement();
  element.children = [
    source({ name: "input", src: "/drawing.svg", type: "image/svg+xml" }),
    source({ src: "/editor.wasm", type: "application/wasm" }),
  ];
  Object.assign(element, {
    replaceChildren() {}, appendChild() {}, _resumeLoop() {},
    getAttribute(name) { return this._attrs.get(name) ?? null; },
  });
  await assert.rejects(element.renderOutput({ editing: 0 }), /has not rendered yet/);

  const oldFetch = globalThis.fetch;
  globalThis.fetch = async (url) => ({
    ok: true,
    async arrayBuffer() { return url.endsWith(".wasm") ? moduleBytes.buffer.slice(0) : new TextEncoder().encode(svg).buffer; },
  });
  try { await element._init(); } finally { globalThis.fetch = oldFetch; }
  element._runBootstrapUpdate();

  // Click the first anchor, then nudge it right with the arrow key.
  element._queuePointerEvent(1, 100, 100, 1);
  element._queuePointerEvent(0, 100, 100, 1);
  element._queueKeyEvent(0xff53, 1, 2);
  element._queueKeyEvent(0xff53, 0, 3);
  element._runUpdate(5, false);
  const live = () => {
    const { rendered } = element._runPresentationPipeline(0);
    return new TextDecoder().decode(new Uint8Array(rendered.memory.buffer, rendered.outputPtr, rendered.outputLen));
  };
  const before = live();
  assert.match(before, /data-qip-editor-overlay/);
  assert.match(before, /d="M101 100 L200 100"/);

  const blob = await element.renderOutput({ editing: 0 });
  assert.equal(blob.type, "image/svg+xml");
  assert.equal(await blob.text(), svg.replace("M100 100", "M101 100"));
  // The live instance was never given the override.
  assert.equal(live(), before);

  await assert.rejects(element.renderOutput({ zoom: 2 }), /missing export uniform_set_zoom/);
});

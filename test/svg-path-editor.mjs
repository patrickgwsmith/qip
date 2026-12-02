import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { wasmMustComplyWithComponentContract } from "../npm/qipx/qipx.mjs";

const moduleBytes = await readFile("gui/svg-path-editor.wasm");

test("SVG editor metadata functions are static", () => {
  assert.doesNotThrow(() => wasmMustComplyWithComponentContract(moduleBytes));
});

function instance() {
  return new WebAssembly.Instance(new WebAssembly.Module(moduleBytes), {}).exports;
}

function type(exports, prefix) {
  const ptr = exports[`${prefix}_content_type_ptr`]();
  const size = exports[`${prefix}_content_type_size`]();
  return new TextDecoder("utf-8", { fatal: true }).decode(
    new Uint8Array(exports.memory.buffer, ptr, size),
  );
}

function decode(result) {
  const bits = BigInt.asUintN(64, result);
  return {
    failed: Boolean(bits >> 63n),
    ptr: Number((bits >> 32n) & 0x7fff_ffffn),
    size: Number(bits & 0xffff_ffffn),
  };
}

function initialize(exports, source = "") {
  const bytes = new TextEncoder().encode(source);
  assert.ok(bytes.length <= exports.input_utf8_cap());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), bytes.length).set(bytes);
  return decode(exports.render(bytes.length));
}

function output(exports, rendered) {
  return new TextDecoder("utf-8", { fatal: true }).decode(
    new Uint8Array(exports.memory.buffer, rendered.ptr, rendered.size),
  );
}

test("SVG editor exposes exact UTF-8 Content metadata", () => {
  const exports = instance();
  assert.equal(type(exports, "input"), "image/svg+xml");
  assert.equal(type(exports, "output"), "image/svg+xml");
  assert.equal(exports.input_utf8_cap(), 1024 * 1024);
  assert.equal(exports.output_utf8_cap(), 4 * 1024 * 1024);
  assert.equal(exports.input_bytes_cap, undefined);
  assert.equal(exports.output_bytes_cap, undefined);
  assert.equal(exports.failure_modes_per_input_offset(), 3);
  assert.ok(exports.memory.buffer.byteLength <= 8 * 1024 * 1024);
});

test("empty input creates a valid stable scene with one overlay", () => {
  const exports = instance();
  const first = initialize(exports);
  assert.equal(first.failed, false);
  const svg = output(exports, first);
  assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="800" height="600" viewBox="0 0 800 600">/);
  assert.equal(svg.match(/data-qip-editor-overlay="true"/g)?.length, 1);
  const repeated = decode(exports.render(0));
  assert.equal(output(exports, repeated), svg);
});

test("editing disables and enables interaction", () => {
  const exports = instance();
  initialize(exports);
  assert.equal(exports.uniform_set_editing(0), 0);
  const clean = output(exports, decode(exports.render(0)));
  assert.doesNotMatch(clean, /data-qip-editor-overlay/);
  assert.equal(exports.uniform_set_editing(7), 1);
  const editable = output(exports, decode(exports.render(0)));
  assert.match(editable, /data-qip-editor-overlay="true"/);
});

test("malformed initialization rejects recoverably and can be retried", () => {
  const exports = instance();
  assert.equal(initialize(exports, "<svg><g></svg>").failed, true);
  const accepted = initialize(exports, "<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>");
  assert.equal(accepted.failed, false);
});

test("source spans and unsupported paths survive while old overlays are removed", () => {
  const exports = instance();
  const source = '<svg xmlns="http://www.w3.org/2000/svg" data-owner="app"><!-- exact --><style>.x{fill:red}</style><path id="arc" d="M 1 2 A 4 4 0 0 0 9 9"/><g data-qip-editor-overlay="true"><path d="M0 0L1 1"/></g></svg>';
  const rendered = initialize(exports, source);
  const svg = output(exports, rendered);
  assert.match(svg, /data-owner="app"/);
  assert.match(svg, /<!-- exact --><style>\.x\{fill:red\}<\/style><path id="arc" d="M 1 2 A 4 4 0 0 0 9 9"\/>/);
  assert.equal(svg.match(/data-qip-editor-overlay="true"/g)?.length, 1);
});

test("events retain state without publishing until render", () => {
  const exports = instance();
  const initial = initialize(exports);
  const before = output(exports, initial);
  exports.begin_update_at(1n);
  assert.equal(exports.key_event("P".codePointAt(0), 1), 1);
  assert.equal(exports.pointer_event(1, 200, 200), 1);
  assert.equal(exports.pointer_event(0, 200, 200), 1);
  assert.equal(exports.pointer_event(1, 350, 260), 1);
  assert.equal(exports.pointer_event(0, 350, 260), 1);
  assert.equal(exports.key_event(0xff0d, 1), 1);
  assert.equal(exports.finish_update(), 1n);
  assert.equal(output(exports, initial), before);
  const after = output(exports, decode(exports.render(0)));
  assert.match(after, /<path d="M200 200 L350 260" fill="none" stroke="#111827"/);
});

test("pen drags publish the active anchor and mirrored handles in the overlay", () => {
  const exports = instance();
  initialize(exports);
  exports.begin_update_at(1n);
  exports.key_event("P".codePointAt(0), 1);
  exports.pointer_event(1, 200, 200);
  exports.pointer_event(1, 240, 220);
  exports.pointer_event(0, 240, 220);
  exports.finish_update();
  const svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /data-qip-editor-mode="pen"/);
  assert.match(svg, /<path class="qip-line" d="M200\.00 200\.00L160\.00 180\.00"/);
  assert.match(svg, /<path class="qip-line" d="M200\.00 200\.00L240\.00 220\.00"/);
  assert.equal((svg.match(/<circle class="qip-handle"/g) || []).length, 2);
  assert.equal((svg.match(/<rect class="qip-hit-selected"/g) || []).length, 1);
});

test("Space moves the current pen point without collapsing its handles", () => {
  const exports = instance();
  initialize(exports);
  exports.begin_update_at(1n);
  exports.key_event("P".codePointAt(0), 1);
  exports.pointer_event(1, 50, 100);
  exports.pointer_event(0, 50, 100);
  exports.pointer_event(1, 100, 100);
  exports.pointer_event(1, 130, 100);
  exports.key_event(0x20, 1);
  exports.pointer_event(1, 150, 100);
  exports.key_event(0x20, 0);
  exports.pointer_event(1, 170, 100);
  exports.pointer_event(0, 170, 100);
  exports.finish_update();
  const svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /d="M50 100 C50 100 70 100 120 100"/);
  assert.match(svg, /M120\.00 100\.00L70\.00 100\.00/);
  assert.match(svg, /M120\.00 100\.00L170\.00 100\.00/);
});

test("Shift-click selects multiple anchors for a shared nudge", () => {
  const exports = instance();
  initialize(exports, '<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100 L300 100"/></svg>');
  exports.begin_update_at(1n);
  exports.pointer_event(1, 100, 100);
  exports.pointer_event(0, 100, 100);
  exports.key_event(0xffe1, 5);
  exports.pointer_event(1, 200, 100);
  exports.pointer_event(0, 200, 100);
  exports.key_event(0xffe1, 0);
  exports.key_event(0xff53, 1);
  exports.finish_update();
  const svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /d="M101 100 L201 100 L300 100"/);
});

test("dragging one selected anchor moves the central multi-anchor selection", () => {
  const exports = instance();
  initialize(exports, '<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100 L300 100"/></svg>');
  exports.begin_update_at(1n);
  exports.pointer_event(1, 100, 100);
  exports.pointer_event(0, 100, 100);
  exports.key_event(0xffe1, 5);
  exports.pointer_event(1, 200, 100);
  exports.pointer_event(0, 200, 100);
  exports.key_event(0xffe1, 0);
  exports.pointer_event(1, 200, 100);
  exports.pointer_event(1, 210, 110);
  exports.pointer_event(0, 210, 110);
  exports.finish_update();
  const svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /data-qip-editor-mode="direct"/);
  assert.match(svg, /d="M110 110 L210 110 L300 100"/);
  assert.equal((svg.match(/<rect class="qip-hit-selected"/g) || []).length, 2);
});

test("a pen-dragged close makes the first anchor smooth and its handle stays editable", () => {
  const exports = instance();
  initialize(exports);
  exports.begin_update_at(1n);
  exports.key_event("P".codePointAt(0), 1);
  for (const [x, y] of [[100, 100], [200, 100], [200, 200]]) {
    exports.pointer_event(1, x, y);
    exports.pointer_event(0, x, y);
  }
  exports.pointer_event(1, 100, 100);
  exports.pointer_event(1, 80, 100);
  exports.pointer_event(0, 80, 100);
  exports.finish_update();
  let svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /d="M100 100 C80 100 200 100 200 100 L200 200 C200 200 120 100 100 100 Z"/);
  // As in Illustrator, the Pen stays active and ready for a new path.
  assert.match(svg, /data-qip-editor-mode="pen"/);
  assert.match(svg, /data-qip-edited-path="0"/);

  exports.begin_update_at(2n);
  exports.pointer_event(1, 120, 100);
  exports.pointer_event(1, 140, 100);
  exports.pointer_event(0, 140, 100);
  exports.finish_update();
  svg = output(exports, decode(exports.render(0)));
  // The smooth anchor's other handle turns with it and keeps its length.
  assert.match(svg, /d="M100 100 C80 100 200 100 200 100 L200 200 C200 200 140 100 100 100 Z"/);
});

test("nested transforms use inverse document coordinates and singular transforms stay uneditable", () => {
  const exports = instance();
  const source = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 300"><g transform="translate(50 0) scale(2)"><path id="editable" d="M10 10 L20 10"/><path id="singular" transform="scale(0)" d="M30 30 L40 30"/></g></svg>';
  initialize(exports, source);
  exports.begin_update_at(1n);
  exports.pointer_event(1, 140, 40);
  exports.pointer_event(0, 140, 40);
  exports.key_event(0xff53, 1);
  exports.finish_update();
  const svg = output(exports, decode(exports.render(0)));
  assert.match(svg, /transform="translate\(50 0\) scale\(2\)"/);
  assert.match(svg, /id="editable" d="M10\.25 10 L20 10"/);
  assert.match(svg, /id="singular" transform="scale\(0\)" d="M30 30 L40 30"/);
});

test("lifecycle misuse traps", () => {
  const exports = instance();
  assert.throws(() => exports.begin_update_at(1n), WebAssembly.RuntimeError);
  initialize(exports);
  assert.throws(() => exports.finish_update(), WebAssembly.RuntimeError);
  exports.begin_update_at(1n);
  assert.throws(() => exports.render(0), WebAssembly.RuntimeError);
  exports.finish_update();
  assert.throws(() => exports.begin_update_at(1n), WebAssembly.RuntimeError);
  assert.throws(() => exports.render(1), WebAssembly.RuntimeError);
});

function session(source) {
  const exports = instance();
  assert.equal(initialize(exports, source).failed, false);
  let now = 0n;
  return {
    exports,
    update(fn) {
      exports.begin_update_at(++now);
      fn(exports);
      exports.finish_update();
      return output(exports, decode(exports.render(0)));
    },
    click(x, y) {
      exports.pointer_event(1, x, y);
      exports.pointer_event(0, x, y);
    },
  };
}
const CMD = 1 | 8;

test("the root viewBox and aspect ratio are kept while the surface stays 800x600", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg" width="40" height="30" viewBox="0 0 400 300"><path d="M10 10 L20 10"/></svg>');
  const svg = s.update(() => {});
  assert.match(svg, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="800" height="600" viewBox="0 0 400 300">/);
  // The overlay is drawn in screen pixels inside the scaled root.
  assert.match(svg, /data-qip-editor-overlay="true"[^>]*transform="matrix\(0\.5 0 0 0\.5 0 0\)"/);
  s.exports.uniform_set_editing(0);
  const clean = output(s.exports, decode(s.exports.render(0)));
  assert.match(clean, /^<svg xmlns="http:\/\/www\.w3\.org\/2000\/svg" width="40" height="30" viewBox="0 0 400 300">/);
});

test("new pen paths use root user units under a scaled viewBox", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 300"></svg>');
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    s.click(300, 100);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M50 50 L150 50" fill="none" stroke="#111827" stroke-width="1"/);
});

test("quadratic and arc paths are editable and normalize only once edited", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 Q 150 50 200 100 A 50 50 0 0 1 300 100"/></svg>');
  let svg = s.update(() => {});
  assert.match(svg, /d="M100 100 Q 150 50 200 100 A 50 50 0 0 1 300 100"/);
  svg = s.update((e) => {
    s.click(100, 100);
    e.key_event(0xff54, 1);
  });
  assert.match(svg, /d="M100 101 C133\.333 67\.667 166\.667 66\.667 200 100 C200 72\.386 222\.386 50 250 50 C277\.614 50 300 72\.386 300 100"/);
});

test("undo and redo restore edits, and a click alone keeps redo", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100"/></svg>');
  let svg = s.update((e) => {
    s.click(100, 100);
    e.key_event(0xff53, 1);
    e.key_event(0xff53, 1);
    e.pointer_event(1, 200, 100);
    e.pointer_event(1, 200, 150);
    e.pointer_event(0, 200, 150);
  });
  assert.match(svg, /d="M102 100 L200 150"/);
  svg = s.update((e) => assert.equal(e.key_event("z".codePointAt(0), CMD), 1));
  assert.match(svg, /d="M102 100 L200 100"/);
  // Repeated arrow nudges are one undo step; the original bytes come back.
  svg = s.update((e) => assert.equal(e.key_event("z".codePointAt(0), CMD), 1));
  assert.match(svg, /d="M100 100 L200 100"/);
  svg = s.update((e) => {
    assert.equal(e.key_event("z".codePointAt(0), CMD), 0);
    s.click(100, 100);
    assert.equal(e.key_event("z".codePointAt(0), CMD | 4), 1);
  });
  assert.match(svg, /d="M102 100 L200 100"/);
  svg = s.update((e) => assert.equal(e.key_event("y".codePointAt(0), 1 | 8), 1));
  assert.match(svg, /d="M102 100 L200 150"/);
});

test("undo removes pen anchors one at a time", () => {
  const s = session();
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    s.click(200, 100);
    s.click(200, 200);
    e.key_event("z".codePointAt(0), 1 | 32);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M100 100 L200 100" fill="none"/);
});

test("deleting a subpath's first anchor keeps the path data valid", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100 L200 200 Z M300 300 L400 300"/></svg>');
  const svg = s.update((e) => {
    s.click(100, 100);
    e.key_event(0xffff, 1);
  });
  assert.match(svg, /d="M200 100 L200 200 Z M300 300 L400 300"/);
});

test("the Pen tool adds an anchor on a selected path's segment without changing its shape", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 300 C100 100 300 100 300 300"/></svg>');
  const svg = s.update((e) => {
    s.click(100, 300);
    e.key_event("P".codePointAt(0), 1);
    s.click(200, 150);
  });
  assert.match(svg, /d="M100 300 C100 200 150 150 200 150 C250 150 300 200 300 300"/);
  assert.equal((svg.match(/<rect class="qip-hit-selected"/g) || []).length, 1);
});

test("Alt-click on a segment inserts an anchor with the Selection tool", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L300 100 L300 300 Z"/></svg>');
  const svg = s.update((e) => {
    s.click(100, 100);
    e.key_event(0xffe9, 1 | 16);
    s.click(200, 200);
    e.key_event(0xffe9, 16);
  });
  assert.match(svg, /d="M100 100 L300 100 L300 300 L200 200 Z"/);
});

test("Alt-click on an anchor toggles smooth and corner", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 200 L200 100 L300 200"/></svg>');
  let svg = s.update((e) => {
    s.click(100, 200);
    e.key_event(0xffe9, 1 | 16);
    s.click(200, 100);
    e.key_event(0xffe9, 16);
  });
  assert.match(svg, /d="M100 200 C100 200 152\.86 100 200 100 C247\.14 100 300 200 300 200"/);
  svg = s.update((e) => {
    e.key_event(0xffe9, 1 | 16);
    s.click(200, 100);
    e.key_event(0xffe9, 16);
  });
  assert.match(svg, /d="M100 200 L200 100 L300 200"/);
});

test("zoom rewrites the root viewBox while editing and pointer mapping follows", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 600"><path d="M100 100 L200 100"/></svg>');
  let svg = s.update((e) => {
    e.pointer_event(0, 0, 0);
    e.key_event("=".codePointAt(0), 1);
    e.key_event("=".codePointAt(0), 1);
  });
  assert.match(svg, /viewBox="0 0 512 384"/);
  assert.match(svg, /125%|156%/);
  // At 156.25%, (100, 100) is drawn at (156.25, 156.25).
  svg = s.update((e) => {
    s.click(156, 156);
    e.key_event(0xff53, 1);
  });
  assert.match(svg, /d="M101 100 L200 100"/);
  s.exports.uniform_set_editing(0);
  assert.match(output(s.exports, decode(s.exports.render(0))), /viewBox="0 0 800 600"/);
  s.exports.uniform_set_editing(1);
  svg = s.update((e) => e.key_event("0".codePointAt(0), 1));
  assert.match(svg, /viewBox="0 0 800 600"/);
});

test("Space-drag and middle-drag pan the view", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100"/></svg>');
  let svg = s.update((e) => {
    e.key_event(0x20, 1);
    e.pointer_event(1, 300, 300);
    e.pointer_event(1, 350, 320);
    e.pointer_event(0, 350, 320);
    e.key_event(0x20, 0);
  });
  assert.match(svg, /<svg [^>]*viewBox="-50 -20 800 600"/);
  svg = s.update((e) => {
    e.pointer_event(2, 300, 300);
    e.pointer_event(2, 250, 280);
    e.pointer_event(0, 250, 280);
  });
  assert.doesNotMatch(svg, /<svg [^>]*viewBox=/);
});

test("paths in defs stay uneditable and a self-closing root closes once", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><defs><path id="d" d="M100 100 L200 100"/></defs></svg>');
  const svg = s.update(() => s.click(100, 100));
  assert.doesNotMatch(svg, /class="qip-outline"/);
  const closed = session('<svg xmlns="http://www.w3.org/2000/svg"/>\n');
  const out = closed.update(() => {});
  assert.equal(out.match(/<\/svg>/g)?.length, 1);
  assert.equal(out.match(/data-qip-editor-overlay/g)?.length, 1);
});

test("hovering highlights a path and the pen previews its next segment", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100" fill="none" stroke="black"/></svg>');
  let svg = s.update((e) => assert.equal(e.pointer_event(0, 150, 101), 1));
  assert.match(svg, /class="qip-hover" d="M100 100 L200 100"/);
  svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(400, 400);
    e.pointer_event(0, 500, 450);
  });
  assert.match(svg, /class="qip-preview" d="M400 400 L500 450"/);
});

const ALT = 0xffe9;
const SHIFT = 0xffe1;
const CTRL = 0xffe3;
function hold(e, key, fn) {
  e.key_event(key, 1);
  fn();
  e.key_event(key, 0);
}

test("the pen previews and closes on the first anchor, then stays ready for a new path", () => {
  const s = session();
  let svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    s.click(200, 100);
    s.click(200, 200);
    e.pointer_event(0, 102, 101);
  });
  // The rubber band snaps to the first anchor, which gets a target ring and
  // the pen's close suffix.
  assert.match(svg, /class="qip-preview" d="M200 200 L100 100"/);
  assert.match(svg, /<circle class="qip-target" cx="100\.00" cy="100\.00"/);
  assert.match(svg, /<text class="qip-cursor"[^>]*>o<\/text>/);
  assert.match(svg, /Click to close the path/);
  svg = s.update(() => s.click(102, 101));
  assert.match(svg, /<path d="M100 100 L200 100 L200 200 Z" fill="none"/);
  assert.match(svg, /data-qip-editor-mode="pen"/);
  svg = s.update((e) => {
    s.click(400, 400);
    s.click(500, 400);
    e.key_event(0xff1b, 1);
  });
  assert.match(svg, /<path d="M100 100 L200 100 L200 200 Z" fill="none"/);
  assert.match(svg, /<path d="M400 400 L500 400" fill="none"/);
});

test("Escape ends the drawn path and keeps it", () => {
  const s = session();
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    s.click(200, 100);
    e.key_event(0xff1b, 1);
    // The next click starts a separate path.
    s.click(300, 300);
    s.click(400, 300);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M100 100 L200 100" fill="none"/);
  assert.match(svg, /<path d="M300 300 L400 300" fill="none"/);
});

test("Ctrl/Cmd-clicking empty canvas ends the drawn path", () => {
  const s = session();
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    s.click(200, 100);
    hold(e, CTRL, () => s.click(500, 500));
    s.click(300, 300);
    s.click(400, 300);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M100 100 L200 100" fill="none"/);
  assert.match(svg, /<path d="M300 300 L400 300" fill="none"/);
});

test("clicking the last pen anchor removes its out handle", () => {
  const s = session();
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    e.pointer_event(1, 200, 100);
    e.pointer_event(1, 250, 100);
    e.pointer_event(0, 250, 100);
    e.pointer_event(0, 200, 100);
    s.click(200, 100);
    s.click(300, 200);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M100 100 C100 100 150 100 200 100 L300 200" fill="none"/);
});

test("Shift constrains pen anchors to 45 degrees", () => {
  const s = session();
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 100);
    hold(e, SHIFT, () => s.click(300, 110));
    hold(e, SHIFT, () => s.click(390, 210));
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /<path d="M100 100 L300 100 L400 200" fill="none"/);
});

test("the pen continues an open path from either end", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100"/></svg>');
  let svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    e.pointer_event(0, 200, 100);
  });
  assert.match(svg, /<text class="qip-cursor"[^>]*>\/<\/text>/);
  svg = s.update((e) => {
    s.click(200, 100);
    s.click(200, 200);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /d="M100 100 L200 100 L200 200"/);
  // Continuing from the first anchor reverses the path without changing it.
  svg = s.update((e) => {
    s.click(100, 100);
    s.click(100, 200);
    e.key_event(0xff0d, 1);
  });
  assert.match(svg, /d="M200 200 L200 100 L100 100 L100 200"/);
});

test("the pen joins the drawn path to another open path", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path id="other" d="M300 100 L400 100"/></svg>');
  const svg = s.update((e) => {
    e.key_event("P".codePointAt(0), 1);
    s.click(100, 300);
    s.click(200, 300);
    e.pointer_event(0, 400, 100);
    s.click(400, 100);
  });
  assert.match(svg, /<path d="M100 300 L200 300 L400 100 L300 100" fill="none"/);
  assert.doesNotMatch(svg, /id="other"/);
  assert.match(svg, /data-qip-edited-path="1"/);
  const undone = s.update((e) => e.key_event("z".codePointAt(0), CMD));
  assert.match(undone, /id="other" d="M300 100 L400 100"/);
});

test("the pen deletes an anchor of a selected path", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 150 L300 100"/></svg>');
  const svg = s.update((e) => {
    s.click(100, 100);
    e.key_event("P".codePointAt(0), 1);
    e.pointer_event(0, 200, 150);
  });
  assert.match(svg, /<text class="qip-cursor"[^>]*>\u2212<\/text>/u);
  const deleted = s.update(() => s.click(200, 150));
  assert.match(deleted, /d="M100 100 L300 100"/);
});

test("Alt-dragging a corner anchor pulls out smooth handles", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 200 L200 100 L300 200"/></svg>');
  const svg = s.update((e) => {
    s.click(100, 200);
    hold(e, ALT, () => {
      e.pointer_event(1, 200, 100);
      e.pointer_event(1, 240, 100);
      e.pointer_event(0, 240, 100);
    });
  });
  assert.match(svg, /d="M100 200 C100 200 160 100 200 100 C240 100 300 200 300 200"/);
});

test("dragging a corner handle leaves the other handle alone", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 200 C100 100 150 50 200 100 C300 100 300 200 300 200"/></svg>');
  const svg = s.update((e) => {
    s.click(200, 100);
    e.pointer_event(1, 150, 50);
    e.pointer_event(1, 150, 80);
    e.pointer_event(0, 150, 80);
  });
  assert.match(svg, /d="M100 200 C100 100 150 80 200 100 C300 100 300 200 300 200"/);
});

test("Direct Selection bends a curved segment and moves a straight one", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 300 C100 200 300 200 300 300 L400 300" fill="none" stroke="black"/></svg>');
  let svg = s.update((e) => {
    e.pointer_event(1, 200, 225);
    e.pointer_event(1, 200, 205);
    e.pointer_event(0, 200, 205);
  });
  // The curve's midpoint follows the pointer up by 20.
  assert.match(svg, /d="M100 300 C100 173\.333 300 173\.333 300 300 L400 300"/);
  svg = s.update((e) => {
    e.pointer_event(1, 350, 300);
    e.pointer_event(1, 350, 320);
    e.pointer_event(0, 350, 320);
  });
  assert.match(svg, /d="M100 300 C100 173\.333 300 193\.333 300 320 L400 320"/);
});

test("Shift constrains a selection drag to 45 degrees", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path d="M100 100 L200 100"/></svg>');
  const svg = s.update((e) => {
    e.pointer_event(1, 100, 100);
    e.pointer_event(1, 150, 105);
    e.key_event(SHIFT, 5);
    e.pointer_event(1, 160, 108);
    e.pointer_event(0, 160, 108);
    e.key_event(SHIFT, 0);
  });
  assert.match(svg, /d="M160 100 L200 100"/);
});

test("the Selection tool selects and moves whole paths", () => {
  const s = session('<svg xmlns="http://www.w3.org/2000/svg"><path id="a" d="M100 100 L200 100"/><path id="b" d="M100 300 L200 300"/></svg>');
  let svg = s.update((e) => {
    e.key_event("V".codePointAt(0), 1);
    e.pointer_event(1, 100, 100);
    e.pointer_event(1, 110, 110);
    e.pointer_event(0, 110, 110);
  });
  assert.match(svg, /data-qip-editor-mode="selection"/);
  assert.match(svg, /id="a" d="M110 110 L210 110"/);
  assert.equal((svg.match(/<rect class="qip-hit-selected"/g) || []).length, 2);
  assert.doesNotMatch(svg, /<circle class="qip-handle"/);
  // A marquee touching one anchor selects the whole path.
  svg = s.update((e) => {
    e.pointer_event(1, 50, 250);
    e.pointer_event(1, 150, 350);
    e.pointer_event(0, 150, 350);
    e.key_event(0xff54, 1);
  });
  assert.match(svg, /id="b" d="M100 301 L200 301"/);
  // Clicking the tools switches between them.
  svg = s.update(() => s.click(120, 20));
  assert.match(svg, /data-qip-editor-mode="direct"/);
  svg = s.update(() => s.click(200, 20));
  assert.match(svg, /data-qip-editor-mode="pen"/);
});

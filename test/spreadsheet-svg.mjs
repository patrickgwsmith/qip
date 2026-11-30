import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { wasmMustComplyWithComponentContract } from "../npm/qipx/qipx.mjs";

const bytes = await readFile("gui/spreadsheet-svg.wasm");
const XK_RETURN = 0xff0d;
const XK_RIGHT = 0xff53;
const XK_DOWN = 0xff54;
const XK_HOME = 0xff50;
const XK_END = 0xff57;
const FLAG_KEY_DOWN = 1;
const FLAG_SHIFT = 1 << 2;
const FLAG_CTRL = 1 << 3;

function sheet() {
  const e = new WebAssembly.Instance(new WebAssembly.Module(bytes), {}).exports;
  const text = (ptr, size) => new TextDecoder("utf-8", { fatal: true }).decode(new Uint8Array(e.memory.buffer, ptr, size));
  const render = () => {
    const result = BigInt.asUintN(64, e.render(0));
    const size = Number(result & 0xffffffffn);
    const ptr = Number((result >> 32n) & 0x7fffffffn);
    assert.equal(result >> 63n, 0n);
    assert.ok(size > 0 && size <= e.output_utf8_cap());
    return text(ptr, size);
  };
  let time = 0;
  const update = (fn) => {
    e.begin_update_at(BigInt((time += 1000)));
    fn(e);
    return e.finish_update();
  };
  const key = (code, flags = FLAG_KEY_DOWN) => update((x) => x.key_event(code, flags));
  const type = (s) => { for (const ch of s) key(ch.codePointAt(0)); };
  // Pointer coordinates are in the SVG's points.
  const click = (x, y) => update((x_) => { x_.pointer_event(1, x, y); x_.pointer_event(0, x, y); });
  const drag = (from, to) => update((x) => { x.pointer_event(1, ...from); x.pointer_event(1, ...to); x.pointer_event(0, ...to); });
  return { e, render, update, key, type, click, drag, text };
}

const texts = (svg) => [...svg.matchAll(/<text[^>]*>([^<]*)<\/text>/g)].map((m) => m[1]);

test("spreadsheet SVG declares UTF-8 SVG output and draws the starting budget", () => {
  assert.doesNotThrow(() => wasmMustComplyWithComponentContract(bytes));
  const { e, render, text } = sheet();
  assert.equal(text(e.output_content_type_ptr(), e.output_content_type_size()), "image/svg+xml");
  assert.equal(e.output_bytes_cap, undefined);
  assert.equal(e.input_bytes_cap(), 0);
  const svg = render();
  assert.match(svg, /^<svg xmlns="http:\/\/www.w3.org\/2000\/svg" width="375" height="667" viewBox="0 0 375 667"/);
  assert.ok(svg.endsWith("</g></svg>"));
  const labels = texts(svg);
  for (const label of ["Household budget", "B2:D6", "Category", "Rent", "3,600", "6,119", "Chart", "Groceries", "Sum", "407.93"]) {
    assert.ok(labels.includes(label), `missing ${label}`);
  }
});

test("spreadsheet SVG takes pointer events in points and inserts references while typing", () => {
  const { render, type, click, drag, key } = sheet();
  render();
  click(150, 406); // B13
  type("=SUM(");
  drag([150, 142], [215, 238]); // B2 to C6
  let labels = texts(render());
  assert.ok(labels.includes("B13"));
  assert.ok(labels.includes("B2:C6"));
  assert.ok(labels.includes("Click a cell to insert its reference"));
  type(")");
  key(XK_RETURN);
  labels = texts(render());
  assert.ok(labels.includes("4,079"));
});

test("spreadsheet SVG schedules caret blinks like the KTX2 build", () => {
  const { e, render } = sheet();
  const idle = render();
  e.begin_update_at(1n);
  assert.equal(e.finish_update(), 1n);
  e.begin_update_at(2n);
  assert.equal(e.key_event("A".codePointAt(0), FLAG_KEY_DOWN), 1);
  assert.equal(e.finish_update(), 502n);
  const caretOn = render();
  assert.notEqual(caretOn, idle);
  e.begin_update_at(502n);
  assert.equal(e.finish_update(), 1002n);
  const caretOff = render();
  assert.notEqual(caretOff, caretOn);
});

test("spreadsheet SVG escapes cell text and stays under its cap on a full sheet", () => {
  const { render, type, key } = sheet();
  render();
  key(XK_HOME, FLAG_KEY_DOWN | FLAG_CTRL);
  const filler = "<&>\"".repeat(12);
  for (let row = 0; row < 14; row++) {
    for (let col = 0; col < 6; col++) {
      type(filler);
      key(col < 5 ? XK_RIGHT : XK_RETURN);
    }
    // Enter moves down; go back to column A.
    key(XK_HOME);
  }
  // Back to A1 and select the whole view, which also tints and outlines it.
  key(XK_HOME, FLAG_KEY_DOWN | FLAG_CTRL);
  for (let i = 0; i < 13; i++) key(XK_DOWN, FLAG_KEY_DOWN | FLAG_SHIFT);
  for (let i = 0; i < 5; i++) key(XK_RIGHT, FLAG_KEY_DOWN | FLAG_SHIFT);
  const svg = render();
  assert.ok(texts(svg).includes("A1:F14"));
  assert.doesNotMatch(svg.replace(/<[a-zA-Z/][^<>]*>/g, ""), /[<>]|&(?!amp;|lt;|gt;)/);
  assert.ok(svg.includes("&lt;&amp;&gt;\"&lt;"));
  assert.ok((svg.match(/&lt;&amp;&gt;"&lt;/g) ?? []).length >= 80, "every visible cell is filled");
  assert.ok(svg.length < 128 * 1024, `full sheet frame is ${svg.length} bytes`);
});

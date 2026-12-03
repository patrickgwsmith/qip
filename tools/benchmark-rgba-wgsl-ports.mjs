// Times each components/rgba WAT filter against its WGSL port in
// components/rgba/wgsl under Node.js/V8, Wasmtime (Cranelift) and wazero.
// Only the tile_rgba32float_64x64 calls are timed; the host-side tile copies
// are the same for both. Wasmtime and wazero run through the small harnesses
// in tools/bench-rgba-tiles-wasmtime and tools/bench-rgba-tiles-wazero, which
// fill tiles the same way; this script builds them (cargo, go) when needed.
//
//   node tools/benchmark-rgba-wgsl-ports.mjs [--size 1024] [--runs 7] [--engines v8,wasmtime,wazero]
//
// Reports the fastest run of each over a size x size image, in ms.

import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { readFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PORTS, testImage } from "../test/lib/rgba-tile-harness.mjs";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const at = args.indexOf(name);
  return at >= 0 ? Number(args[at + 1]) : fallback;
};
const SIZE = option("--size", 1024);
const RUNS = option("--runs", 7);
const at = args.indexOf("--engines");
const ENGINES = (at >= 0 ? args[at + 1] : "v8,wasmtime,wazero").split(",");
const root = process.cwd();
const scratch = mkdtempSync(join(tmpdir(), "rgba-bench-"));

// One case per filter, plus the blurs at small and large radii, since the
// WGSL ports' halo is fixed at the largest radius.
const seen = new Set();
const CASES = PORTS.filter((p) => !seen.has(p.name) && seen.add(p.name));
CASES.push(
  { name: "gaussian-blur", uniforms: { radius: 12 } },
  { name: "motion-blur", uniforms: { radius: 2, angle: 30 } },
  { name: "motion-blur", uniforms: { radius: 32, angle: 30 } },
  { name: "unsharp-mask", uniforms: { radius: 10, amount: 1.2, threshold: 0.03 } },
);

async function load(path, uniforms) {
  const { instance } = await WebAssembly.instantiate(await readFile(path));
  const e = instance.exports;
  for (const [name, value] of Object.entries(uniforms ?? {})) e[`uniform_set_${name}`](value);
  return e;
}

// Fills every tile as the host does, timing only the tile calls.
function timeImage(e, pixels, size, tileArgs) {
  e.uniform_set_width_and_height?.(size, size);
  const halo = Math.max(0, e.calculate_halo_px?.() ?? 0);
  const span = 64 + 2 * halo;
  const view = new Float32Array(e.memory.buffer, e.input_ptr(), span * span * 4);
  const clamp = (v) => Math.min(Math.max(v, 0), size - 1);
  let elapsed = 0;
  for (let y = 0; y < size; y += 64) {
    for (let x = 0; x < size; x += 64) {
      for (let row = 0; row < span; row++) {
        const sy = clamp(y + row - halo) * size;
        for (let col = 0; col < span; col++) {
          const s = (sy + clamp(x + col - halo)) * 4;
          view.set(pixels.subarray(s, s + 4), (row * span + col) * 4);
        }
      }
      const start = performance.now();
      if (tileArgs === "pointer") e.tile_rgba32float_64x64(e.input_ptr());
      else e.tile_rgba32float_64x64(x - halo, y - halo);
      elapsed += performance.now() - start;
    }
  }
  return { elapsed, halo };
}

async function best(path, port, pixels) {
  const e = await load(path, port.uniforms);
  let fastest = Infinity;
  let halo = 0;
  for (let i = 0; i < RUNS + 2; i++) {
    const run = timeImage(e, pixels, SIZE, path.includes("/wgsl/") ? undefined : port.watTile);
    halo = run.halo;
    if (i >= 2) fastest = Math.min(fastest, run.elapsed);
  }
  return { ms: fastest, halo };
}

// Builds the native harnesses and returns a function that runs one case.
function nativeEngine(name) {
  let bin;
  if (name === "wasmtime") {
    const dir = join(root, "tools/bench-rgba-tiles-wasmtime");
    execFileSync("cargo", ["build", "--release", "--quiet", "--manifest-path", join(dir, "Cargo.toml")], { stdio: "inherit" });
    bin = join(dir, "target/release/bench-rgba-tiles-wasmtime");
  } else if (name === "wazero") {
    bin = join(scratch, "bench-rgba-tiles-wazero");
    execFileSync("go", ["build", "-o", bin, "./tools/bench-rgba-tiles-wazero"], { cwd: root, stdio: "inherit" });
  } else {
    throw new Error(`unknown engine ${name}`);
  }
  return (path, port, imagePath) => {
    const tileArgs = !path.includes("/wgsl/") && port.watTile === "pointer" ? "pointer" : "position";
    const uniforms = Object.entries(port.uniforms ?? {}).map(([k, v]) => `${k}=${v}`);
    const out = execFileSync(bin, [imagePath, String(SIZE), String(RUNS), path, tileArgs, ...uniforms], { encoding: "utf8" });
    return JSON.parse(out);
  };
}

const pixels = testImage(SIZE, SIZE);
const imagePath = join(scratch, "image.f32");
writeFileSync(imagePath, new Uint8Array(pixels.buffer));
const runners = Object.fromEntries(
  ENGINES.map((name) => [name, name === "v8" ? (path, port) => best(path, port, pixels) : nativeEngine(name)]),
);

console.log(`${SIZE}x${SIZE}, fastest of ${RUNS} runs, tile calls only, ms as WAT / WGSL (WGSL/WAT)`);
console.log(`v8: Node ${process.version}; wasmtime: Cranelift; wazero: compiler`);
console.log("filter".padEnd(16), "uniforms".padEnd(34), "halo".padStart(7), ...ENGINES.map((e) => e.padStart(24)));
for (const port of CASES) {
  const watPath = join(root, `components/rgba/${port.name}.wasm`);
  const wgslPath = join(root, `components/rgba/wgsl/${port.name}.wasm`);
  const cells = [];
  let halos = "";
  for (const name of ENGINES) {
    const wat = await runners[name](watPath, port, imagePath);
    const wgsl = await runners[name](wgslPath, port, imagePath);
    halos = `${wat.halo}/${wgsl.halo}`;
    cells.push(`${wat.ms.toFixed(1)} / ${wgsl.ms.toFixed(1)} (${(wgsl.ms / wat.ms).toFixed(2)}x)`.padStart(24));
  }
  const u = JSON.stringify(port.uniforms ?? {});
  console.log(port.name.padEnd(16), (u.length > 34 ? `${u.slice(0, 31)}...` : u).padEnd(34), halos.padStart(7), ...cells);
}

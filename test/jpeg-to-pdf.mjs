import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";
import test from "node:test";

const execFileAsync = promisify(execFile);
const qip = join(process.cwd(), "qip");
const jpegToPdf = join(process.cwd(), "image/jpeg/jpeg-to-pdf.wasm");
const extractImages = join(process.cwd(), "application/pdf/pdf-extract-images.wasm");
const fixtures = join(process.cwd(), "compliance/jpeg-to-bmp-b8g8r8a8-srgb-fixtures");

async function runPipeline(input, modules) {
  const dir = await mkdtemp(join(tmpdir(), "jpeg-to-pdf-"));
  const inputPath = join(dir, "input");
  const outputPath = join(dir, "output");
  await writeFile(inputPath, input);
  await execFileAsync(qip, ["run", "-i", inputPath, "-o", outputPath, "--", ...modules]);
  return readFile(outputPath);
}

function tarFirstEntry(tar) {
  const size = Number.parseInt(tar.subarray(124, 136).toString("latin1").trim(), 8);
  return tar.subarray(512, 512 + size);
}

test("wraps an RGB JPEG at one point per pixel", async () => {
  const jpeg = await readFile(join(fixtures, "color-gradient-23x19-420.jpg"));
  const pdf = await runPipeline(jpeg, [jpegToPdf]);
  const text = pdf.toString("latin1");
  assert.ok(text.startsWith("%PDF-1.4\n"));
  assert.ok(text.endsWith("%%EOF\n"));
  assert.match(text, /\/MediaBox \[0 0 23 19\]/);
  assert.match(text, /\/Width 23 \/Height 19 \/ColorSpace \/DeviceRGB/);
  assert.match(text, new RegExp(`/Filter /DCTDecode /Length ${jpeg.length} `));
});

test("uses DeviceGray for grayscale JPEG", async () => {
  const jpeg = await readFile(join(fixtures, "solid-8x8-grayscale.jpg"));
  const pdf = await runPipeline(jpeg, [jpegToPdf]);
  assert.match(pdf.toString("latin1"), /\/ColorSpace \/DeviceGray/);
});

test("round-trips JPEG bytes through pdf-extract-images", async () => {
  const jpeg = await readFile(join(fixtures, "red-16x16-420.jpg"));
  const tar = await runPipeline(jpeg, [jpegToPdf, extractImages]);
  assert.deepEqual(tarFirstEntry(tar), jpeg);
});

test("is deterministic", async () => {
  const jpeg = await readFile(join(fixtures, "gradient-16x16-444.jpg"));
  const first = await runPipeline(jpeg, [jpegToPdf]);
  const second = await runPipeline(jpeg, [jpegToPdf]);
  assert.deepEqual(first, second);
});

test("rejects input that is not a JPEG", async () => {
  await assert.rejects(
    runPipeline(Buffer.from("%PDF-1.4\n"), [jpegToPdf]),
    /rejected input at input offset 0/,
  );
});

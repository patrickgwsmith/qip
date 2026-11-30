// Turns a Content Recipe CSV, one row per component in pipeline order, into an ES
// module that runs the recipe in a browser. lib/content-recipe.zig describes the CSV
// columns and validates the recipe with the algorithm in docs/recipes.md, the same one
// qip and qipx apply; content-recipe-to-python.zig shares it.
//
// The generated module exports a synchronous `render(input)`. It takes a string when
// the first step reads UTF-8, a Uint8Array when it reads bytes, and nothing for a
// generator, and returns a string or a Uint8Array to match the last step's output. Its
// errors use the host messages from docs/recipes.md. Each step is compiled and
// instantiated once when the module loads; a step that traps is replaced on the next
// call with a fresh instance of the already compiled module, so render never awaits.
// The module also exports the recipe's inputContentType and outputContentType, or null
// where they are unspecified.
//
// A malformed or invalid recipe is a recoverable rejection. The failure detail is
// input_offset * FAILURE_MODES + mode, with the modes in lib/content-recipe.zig.

const std = @import("std");
const recipe = @import("lib/content-recipe.zig");

const INPUT_CAP = recipe.INPUT_CAP;
// Every input byte appears at most three times in the output (a path escaped to two
// bytes, a content type once in a comment), and each row adds a bounded amount, so a
// full input stays far below this capacity. It is also above the largest failure
// detail, INPUT_CAP * FAILURE_MODES, so render's final size guard holds on both paths.
const OUTPUT_CAP: usize = 896 * 1024;
const FAILURE_MODES = recipe.FAILURE_MODES;
const HEADER = recipe.HEADER;

const INPUT_CONTENT_TYPE = "text/csv";
const OUTPUT_CONTENT_TYPE = "text/javascript";

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_utf8_cap() u32 {
    return INPUT_CAP;
}

export fn output_utf8_cap() u32 {
    return OUTPUT_CAP;
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr));
}

export fn input_content_type_size() u32 {
    return INPUT_CONTENT_TYPE.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

const Output = recipe.Output;

fn appendContentTypeOrNull(out: *Output, value: ?[]const u8) void {
    if (value) |text| out.appendQuoted(text) else out.append("null");
}

const StepWriter = struct {
    out: *Output,

    pub fn step(self: StepWriter, index: usize, row: recipe.Row) void {
        const out = self.out;
        out.append("  // ");
        out.appendStepSummary(index, row);
        out.append("\n  { path: ");
        out.appendQuoted(row.path);
        out.append(", input: ");
        if (row.input) |input| out.appendQuoted(input.encoding.inputCapacityExport()) else out.append("null");
        out.append(", output: ");
        out.appendQuoted(row.output_encoding.outputCapacityExport());
        out.append(" },\n");
    }
};

const RUN_STEP =
    \\function runStep(index, input) {
    \\  const step = steps[index];
    \\  const label = `step ${index + 1} ${step.path}`;
    \\  const { exports } = (instances[index] ??= new WebAssembly.Instance(modules[index]));
    \\  if (step.input !== null) {
    \\    const inputCapacity = exports[step.input]() >>> 0;
    \\    if (input.length > inputCapacity) {
    \\      throw new RangeError(`${label} input is too large (${input.length} bytes > ${inputCapacity} bytes input capacity)`);
    \\    }
    \\    new Uint8Array(exports.memory.buffer, exports.input_ptr() >>> 0, input.length).set(input);
    \\  }
    \\  let result;
    \\  try {
    \\    result = BigInt.asUintN(64, exports.render(input.length));
    \\  } catch (error) {
    \\    instances[index] = undefined; // A trapped instance is discarded and replaced on the next call.
    \\    throw new Error(`${label} trapped: ${error.message}`, { cause: error });
    \\  }
    \\  const low = Number(result & 0xffff_ffffn);
    \\  if (result >> 63n) {
    \\    const modes = (exports.failure_modes_per_input_offset?.() ?? 0) >>> 0;
    \\    const offset = modes === 0 ? "" : ` at input offset ${Math.floor(low / modes)}`;
    \\    const mode = modes === 0 || low % modes === 0 ? "" : ` with mode ${low % modes}`;
    \\    throw new Error(`${label} rejected input${offset}${mode}`);
    \\  }
    \\  const pointer = Number((result >> 32n) & 0x7fff_ffffn);
    \\  if (low > exports[step.output]() >>> 0 || pointer + low > exports.memory.buffer.byteLength) {
    \\    instances[index] = undefined;
    \\    throw new RangeError(`${label} returned an invalid output length`);
    \\  }
    \\  return new Uint8Array(exports.memory.buffer, pointer, low).slice();
    \\}
    \\
    \\
;

pub fn convert(input: []const u8, output: []u8, failure: *recipe.Failure) recipe.ConvertError!usize {
    var out = Output{ .bytes = output };
    out.append(
        \\// Runs a QIP Content recipe. Generated by content-recipe-to-browser-javascript.wasm.
        \\const steps = [
        \\
    );
    const summary = try recipe.validate(input, failure, StepWriter{ .out = &out });
    const first_input = summary.first_input;
    const output_encoding = summary.output_encoding;

    out.append(
        \\];
        \\const modules = await Promise.all(steps.map((step) => WebAssembly.compileStreaming(fetch(step.path))));
        \\const instances = modules.map((module) => new WebAssembly.Instance(module));
        \\
    );
    if (first_input == .utf8) out.append("const textEncoder = new TextEncoder();\n");
    if (output_encoding == .utf8) out.append("const textDecoder = new TextDecoder(\"utf-8\", { fatal: true });\n");
    out.append("\nexport const inputContentType = ");
    appendContentTypeOrNull(&out, summary.input_type.get());
    out.append(";\nexport const outputContentType = ");
    appendContentTypeOrNull(&out, summary.output_type.get());
    out.append(";\n\n");
    out.append(RUN_STEP);

    out.append("// const output = render(");
    out.append(if (first_input) |encoding| switch (encoding) {
        .utf8 => "text",
        .bytes => "bytes",
    } else "");
    out.append(if (output_encoding == .utf8) "); // a string\n" else "); // a Uint8Array\n");
    if (first_input) |encoding| switch (encoding) {
        .utf8 => out.append(
            \\export function render(text) {
            \\  if (typeof text !== "string") throw new TypeError("render expects a string");
            \\  if (text.isWellFormed?.() === false) {
            \\    throw new TypeError(`step 1 ${steps[0].path} expected UTF-8 input, got a string with an unpaired surrogate`);
            \\  }
            \\  let bytes = textEncoder.encode(text);
            \\
        ),
        .bytes => out.append(
            \\export function render(bytes) {
            \\  if (!(bytes instanceof Uint8Array)) throw new TypeError("render expects a Uint8Array");
            \\
        ),
    } else out.append(
        \\export function render() {
        \\  let bytes = new Uint8Array(0);
        \\
    );

    out.append(
        \\  for (let index = 0; index < steps.length; index += 1) bytes = runStep(index, bytes);
        \\
    );
    out.append(if (output_encoding == .utf8) "  return textDecoder.decode(bytes);\n" else "  return bytes;\n");
    out.append(
        \\}
        \\
        \\export default render;
        \\
    );
    return out.pos;
}


const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();
    var failure = recipe.Failure{};
    const size = convert(input_buf[0..input_size], &output_buf, &failure) catch return .{
        .output_size_or_failure = failure.detail(),
        .output_ptr = 0,
        .failed = 1,
    };
    return .{ .output_size_or_failure = @intCast(size), .output_ptr = @intFromPtr(&output_buf), .failed = 0 };
}

export fn render(input_size: u32) RenderResult {
    // A final guard on the returned size is the proof wasm-bounded-output.wasm
    // recognizes. OUTPUT_CAP is above every failure detail, so it holds on both paths.
    const outcome = @call(.never_inline, renderOutcome, .{input_size});
    const output_size_or_failure = outcome.output_size_or_failure;
    if (output_size_or_failure > OUTPUT_CAP) @trap();
    return .{
        .output_size_or_failure = output_size_or_failure,
        .output_ptr = if (outcome.failed == 1) 0 else @intCast(outcome.output_ptr),
        .failed = outcome.failed,
    };
}

fn expectGenerated(csv: []const u8, output: []u8) ![]const u8 {
    var failure = recipe.Failure{};
    const size = try convert(csv, output, &failure);
    return output[0..size];
}

fn contains(haystack: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, haystack, needle) != null;
}

test "generates a direct browser JavaScript recipe" {
    const csv =
        HEADER ++ "\n" ++
        "/markdown.wasm,utf8,text/markdown,1024,utf8,text/html,2048\n" ++
        "/html.wasm,utf8,text/html,2048,bytes,application/octet-stream,4096\n";
    var output: [8192]u8 = undefined;
    const javascript = try expectGenerated(csv, &output);
    try std.testing.expect(contains(javascript, "  // 1. text/markdown (UTF-8, up to 1024 bytes) -> text/html (UTF-8, up to 2048 bytes)\n"));
    try std.testing.expect(contains(javascript, "{ path: \"/markdown.wasm\", input: \"input_utf8_cap\", output: \"output_utf8_cap\" }"));
    try std.testing.expect(contains(javascript, "textEncoder.encode(text)"));
    try std.testing.expect(contains(javascript, "export const inputContentType = \"text/markdown\";"));
    try std.testing.expect(contains(javascript, "export const outputContentType = \"application/octet-stream\";"));
    try std.testing.expect(contains(javascript, "return bytes;"));
    try std.testing.expect(!contains(javascript, "textDecoder"));
}

test "supports canonical quoted CSV fields" {
    const csv =
        HEADER ++ "\n" ++
        "\"/components/a,b\"\"c.wasm\",bytes,application/wasm,100,utf8,text/javascript,200\n";
    var output: [4096]u8 = undefined;
    const javascript = try expectGenerated(csv, &output);
    try std.testing.expect(contains(javascript, "path: \"/components/a,b\\\"c.wasm\""));
    try std.testing.expect(contains(javascript, "bytes instanceof Uint8Array"));
}

test "starts with an inputless generator" {
    const csv =
        HEADER ++ "\n" ++
        "/gen.wasm,,,,utf8,image/svg+xml,100\n" ++
        "/svg.wasm,utf8,image/svg+xml,100,utf8,text/uri-list,200\n";
    var output: [8192]u8 = undefined;
    const javascript = try expectGenerated(csv, &output);
    try std.testing.expect(contains(javascript, "export function render() {"));
    try std.testing.expect(contains(javascript, "input: null"));
    try std.testing.expect(contains(javascript, "export const inputContentType = null;"));
}

test "every rejection detail fits under the output capacity" {
    try std.testing.expect(@as(u64, INPUT_CAP) * FAILURE_MODES + FAILURE_MODES <= OUTPUT_CAP);
}

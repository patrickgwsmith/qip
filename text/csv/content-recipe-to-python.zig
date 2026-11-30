// Turns a Content Recipe CSV, one row per component in pipeline order, into a Python
// script that runs the recipe with the Wasmtime package. lib/content-recipe.zig
// describes the CSV columns and validates the recipe with the algorithm in
// docs/recipes.md, the same one qip and qipx apply; content-recipe-to-browser-javascript.zig
// shares it.
//
// The generated script defines a synchronous `render(input)`. It takes a str when the
// first step reads UTF-8, bytes when it reads bytes, and nothing for a generator, and
// returns a str or bytes to match the last step's output. Its errors use the host
// messages from docs/recipes.md, including invalid UTF-8 on stdin. Each step is compiled
// and instantiated once when the script loads; a step that traps gets a fresh store and
// instance of the already compiled module on the next call. Data passes between steps as
// the bytearray Wasmtime reads, which its write takes without another copy. A lock
// serializes render, since instances hold mutable memory. The script also defines INPUT_CONTENT_TYPE and OUTPUT_CONTENT_TYPE,
// or None where they are unspecified, and run as a program it pipes stdin to stdout.
//
// Components load from https://qip.dev by their recipe path, or from a directory when
// the QIP_COMPONENT_ROOT environment variable names one.
//
// A malformed or invalid recipe is a recoverable rejection. The failure detail is
// input_offset * FAILURE_MODES + mode, with the modes in lib/content-recipe.zig.

const std = @import("std");
const recipe = @import("lib/content-recipe.zig");

const INPUT_CAP = recipe.INPUT_CAP;
// Each row's generated text is bounded by a fixed template plus three copies of its
// fields, and the fixed text is a few KB, so a full input stays far below this
// capacity. It is also above the largest failure detail, INPUT_CAP * FAILURE_MODES, so
// render's final size guard holds on both paths.
const OUTPUT_CAP: usize = 896 * 1024;
const FAILURE_MODES = recipe.FAILURE_MODES;
const HEADER = recipe.HEADER;

const INPUT_CONTENT_TYPE = "text/csv";
const OUTPUT_CONTENT_TYPE = "text/x-python";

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

fn appendContentTypeOrNone(out: *Output, value: ?[]const u8) void {
    if (value) |text| out.appendQuoted(text) else out.append("None");
}

const StepWriter = struct {
    out: *Output,

    pub fn step(self: StepWriter, index: usize, row: recipe.Row) void {
        const out = self.out;
        out.append("    # ");
        out.appendStepSummary(index, row);
        out.append("\n    (");
        out.appendQuoted(row.path);
        out.append(", ");
        if (row.input) |input| out.appendQuoted(input.encoding.inputCapacityExport()) else out.append("None");
        out.append(", ");
        out.appendQuoted(row.output_encoding.outputCapacityExport());
        out.append("),\n");
    }
};

const LOAD_AND_RUN_STEP =
    \\
    \\
    \\
    \\class RecipeError(Exception):
    \\    """A step rejected its input, trapped, or returned an invalid output."""
    \\
    \\
    \\def _load(path):
    \\    root = os.environ.get("QIP_COMPONENT_ROOT") or "https://qip.dev"
    \\    if root.startswith(("https://", "http://")):
    \\        with urllib.request.urlopen(f"{root.rstrip('/')}/{path.lstrip('/')}") as response:
    \\            return response.read()
    \\    with open(os.path.join(root, path.lstrip("/")), "rb") as file:
    \\        return file.read()
    \\
    \\
    \\def _instantiate(index):
    \\    store = wasmtime.Store(_engine)
    \\    return store, wasmtime.Instance(store, _modules[index], []).exports(store)
    \\
    \\
    \\_engine = wasmtime.Engine()
    \\_modules = [wasmtime.Module(_engine, _load(path)) for path, _, _ in STEPS]
    \\_instances = [_instantiate(index) for index in range(len(STEPS))]
    \\_lock = threading.Lock()
    \\
    \\
    \\def _run_step(index, data):
    \\    path, input_capacity, output_capacity = STEPS[index]
    \\    label = f"step {index + 1} {path}"
    \\    if _instances[index] is None:
    \\        _instances[index] = _instantiate(index)
    \\    store, exports = _instances[index]
    \\    memory = exports["memory"]
    \\    if input_capacity is not None:
    \\        capacity = exports[input_capacity](store) & 0xFFFF_FFFF
    \\        if len(data) > capacity:
    \\            raise ValueError(f"{label} input is too large ({len(data)} bytes > {capacity} bytes input capacity)")
    \\        if data:  # Wasmtime's write refuses an empty value at the end of memory.
    \\            memory.write(store, data, exports["input_ptr"](store) & 0xFFFF_FFFF)
    \\    try:
    \\        result = exports["render"](store, len(data)) & 0xFFFF_FFFF_FFFF_FFFF
    \\    except (wasmtime.Trap, wasmtime.WasmtimeError) as error:
    \\        _instances[index] = None  # A trapped instance is discarded and replaced on the next call.
    \\        raise RecipeError(f"{label} trapped: {error}") from error
    \\    low = result & 0xFFFF_FFFF
    \\    if result >> 63:
    \\        modes_export = exports.get("failure_modes_per_input_offset")
    \\        modes = modes_export(store) & 0xFFFF_FFFF if modes_export else 0
    \\        offset = f" at input offset {low // modes}" if modes else ""
    \\        mode = f" with mode {low % modes}" if modes and low % modes else ""
    \\        raise RecipeError(f"{label} rejected input{offset}{mode}")
    \\    pointer = (result >> 32) & 0x7FFF_FFFF
    \\    if low > exports[output_capacity](store) & 0xFFFF_FFFF or pointer + low > memory.data_len(store):
    \\        _instances[index] = None
    \\        raise RecipeError(f"{label} returned an invalid output length")
    \\    return memory.read(store, pointer, pointer + low)  # A fresh bytearray, which write takes without copying.
    \\
    \\
    \\
;

pub fn convert(input: []const u8, output: []u8, failure: *recipe.Failure) recipe.ConvertError!usize {
    var out = Output{ .bytes = output };
    out.append(
        \\# Runs a QIP Content recipe. Generated by content-recipe-to-python.wasm.
        \\# Needs Wasmtime: python -m pip install wasmtime
        \\# Components load from https://qip.dev, or from the directory named by the
        \\# QIP_COMPONENT_ROOT environment variable.
        \\import os
        \\import sys
        \\import threading
        \\import urllib.request
        \\
        \\import wasmtime
        \\
        \\STEPS = [
        \\
    );
    const summary = try recipe.validate(input, failure, StepWriter{ .out = &out });
    const first_input = summary.first_input;
    const utf8_output = summary.output_encoding == .utf8;

    out.append("]\n\nINPUT_CONTENT_TYPE = ");
    appendContentTypeOrNone(&out, summary.input_type.get());
    out.append("\nOUTPUT_CONTENT_TYPE = ");
    appendContentTypeOrNone(&out, summary.output_type.get());
    out.append(LOAD_AND_RUN_STEP);

    out.append(if (first_input) |encoding| switch (encoding) {
        .utf8 =>
        \\def render(text):
        \\    """Runs the recipe on a str
        ,
        .bytes =>
        \\def render(data):
        \\    """Runs the recipe on bytes
        ,
    } else
        \\def render():
        \\    """Runs the recipe's generator
    );
    out.append(if (utf8_output) " and returns a str.\"\"\"\n" else " and returns bytes.\"\"\"\n");
    if (first_input) |encoding| switch (encoding) {
        .utf8 => out.append(
            \\    if not isinstance(text, str):
            \\        raise TypeError("render expects a str")
            \\    try:
            \\        data = bytearray(text, "utf-8")
            \\    except UnicodeEncodeError as error:
            \\        raise ValueError(f"step 1 {STEPS[0][0]} expected UTF-8 input, got a string with an unpaired surrogate") from error
            \\
        ),
        .bytes => out.append(
            \\    if not isinstance(data, (bytes, bytearray, memoryview)):
            \\        raise TypeError("render expects bytes")
            \\    data = bytearray(data)
            \\
        ),
    } else out.append("    data = b\"\"\n");
    out.append(
        \\    with _lock:
        \\        for index in range(len(STEPS)):
        \\            data = _run_step(index, data)
        \\
    );
    out.append(if (utf8_output) "    return data.decode(\"utf-8\")\n" else "    return bytes(data)\n");

    out.append(
        \\
        \\
        \\if __name__ == "__main__":
        \\    try:
        \\
    );
    out.append(if (first_input) |encoding| switch (encoding) {
        .utf8 =>
        \\        try:
        \\            text = sys.stdin.buffer.read().decode("utf-8")
        \\        except UnicodeDecodeError as error:
        \\            sys.exit(f"step 1 {STEPS[0][0]} expected UTF-8 input, got invalid UTF-8 at input offset {error.start}")
        \\        output = render(text)
        \\
        ,
        .bytes => "        output = render(sys.stdin.buffer.read())\n",
    } else "        output = render()\n");
    out.append(
        \\    except (RecipeError, ValueError) as error:
        \\        sys.exit(str(error))
        \\
    );
    out.append(if (utf8_output) "    sys.stdout.buffer.write(output.encode(\"utf-8\"))\n" else "    sys.stdout.buffer.write(output)\n");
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

test "generates a UTF-8 to bytes Python recipe" {
    const csv =
        HEADER ++ "\n" ++
        "/markdown.wasm,utf8,text/markdown,1024,utf8,text/html,2048\n" ++
        "/html.wasm,utf8,text/html,2048,bytes,application/octet-stream,4096\n";
    var output: [16384]u8 = undefined;
    const python = try expectGenerated(csv, &output);
    try std.testing.expect(contains(python, "    # 1. text/markdown (UTF-8, up to 1024 bytes) -> text/html (UTF-8, up to 2048 bytes)\n"));
    try std.testing.expect(contains(python, "    (\"/markdown.wasm\", \"input_utf8_cap\", \"output_utf8_cap\"),\n"));
    try std.testing.expect(contains(python, "def render(text):"));
    try std.testing.expect(contains(python, "INPUT_CONTENT_TYPE = \"text/markdown\"\n"));
    try std.testing.expect(contains(python, "OUTPUT_CONTENT_TYPE = \"application/octet-stream\"\n"));
    try std.testing.expect(contains(python, "    return bytes(data)\n"));
    try std.testing.expect(!contains(python, "data.decode"));
}

test "escapes quoted paths and takes bytes" {
    const csv =
        HEADER ++ "\n" ++
        "\"/components/a,b\"\"c\\\\d.wasm\",bytes,application/wasm,100,utf8,,200\n";
    var output: [16384]u8 = undefined;
    const python = try expectGenerated(csv, &output);
    try std.testing.expect(contains(python, "(\"/components/a,b\\\"c\\\\\\\\d.wasm\", "));
    try std.testing.expect(contains(python, "def render(data):"));
    try std.testing.expect(contains(python, "OUTPUT_CONTENT_TYPE = None\n"));
    try std.testing.expect(contains(python, "return data.decode(\"utf-8\")"));
}

test "starts with an inputless generator" {
    const csv =
        HEADER ++ "\n" ++
        "/gen.wasm,,,,utf8,image/svg+xml,100\n" ++
        "/svg.wasm,utf8,image/svg+xml,100,utf8,text/uri-list,200\n";
    var output: [16384]u8 = undefined;
    const python = try expectGenerated(csv, &output);
    try std.testing.expect(contains(python, "def render():"));
    try std.testing.expect(contains(python, "(\"/gen.wasm\", None, \"output_utf8_cap\")"));
    try std.testing.expect(contains(python, "INPUT_CONTENT_TYPE = None\n"));
    try std.testing.expect(contains(python, "        output = render()\n"));
}

test "every rejection detail fits under the output capacity" {
    try std.testing.expect(@as(u64, INPUT_CAP) * FAILURE_MODES + FAILURE_MODES <= OUTPUT_CAP);
}

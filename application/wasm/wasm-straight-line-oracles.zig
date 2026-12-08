//! wasm-straight-line-oracles: a QIP component that accepts a Compliance
//! oracle only when it declares its cases without runtime decisions.
//!
//! A straight-line oracle has:
//!
//! - exactly one defined function, exported as `comply`
//! - exactly one memory (defined or imported), exported as `memory`
//! - no other exports
//! - no start function and no imported globals
//! - a `comply` body made only of `i32.const`, `i64.const`, `drop`, direct
//!   `call`s to imported functions, and its final `end`
//!
//! So branches, conditionals, selects, loops, local and global access,
//! memory instructions, arithmetic, helper calls and indirect calls are all
//! rejected. Data segments, tables and defined globals are allowed: they are
//! not executed. Which imports the oracle may call is the Compliance
//! contract's job (qipok checks it when it runs the oracle), not this one's.
//!
//! This is the same rule as the Go CLI's `qip comply --straight-line-oracles`
//! (`ValidateStraightLineComplyOracle` in internal/wasminspect/inspect.go),
//! as a component, so any host can run it:
//!
//!   qipdo -i oracle.comply.wasm -- wasm-straight-line-oracles.wasm
//!
//! Input is a wasm module; output is the same bytes when the module passes;
//! `render` rejects otherwise. A rejection carries an input offset and one of
//! FAILURE_MODES modes (see FailureMode). Offsets are from the start of the
//! module, so `wasm-objdump -d` shows the instruction:
//!
//!   0 malformed module: the section or function body that failed to decode
//!     (0 for a bad header)
//!   1 disallowed instruction in a function body: the opcode's offset
//!   2 call to a defined (local) function rather than an import: the opcode
//!   3 not exactly one defined function: the function section, or the end of
//!     the module when there is none
//!   4 not exactly one memory: the second memory's section, or the end of the
//!     module when there is none
//!   5 exports other than `memory` and `comply`, or either missing: the
//!     export section, or the end of the module when there is none
//!   6 start function: the start section
//!   7 imported global: the import section
//!
//! The module is assumed to be valid Wasm; full validation is
//! wasm-validate-core-2.0's job. The reader still fails closed on bodies it
//! cannot decode. One pass over the bytes, O(B) time and O(1) extra space.

const std = @import("std");
const wasm_reader = @import("lib/wasm-reader.zig");

const Reader = wasm_reader.Reader;
const Instr = wasm_reader.Instr;

const INPUT_CAP: usize = 8 * 1024 * 1024;
const OUTPUT_CAP: usize = INPUT_CAP;
const INPUT_CONTENT_TYPE = "application/wasm";
const OUTPUT_CONTENT_TYPE = "application/wasm";

var input_buf: [INPUT_CAP]u8 = undefined;

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const FailureMode = enum(u32) {
    malformed = 0,
    disallowed_instruction = 1,
    local_call = 2,
    function_count = 3,
    memory_count = 4,
    exports = 5,
    start_function = 6,
    imported_global = 7,
};
const FAILURE_MODES: u32 = @typeInfo(FailureMode).@"enum".fields.len;

const CheckError = wasm_reader.Error || error{
    DisallowedInstruction,
    LocalCall,
    FunctionCount,
    MemoryCount,
    Exports,
    StartFunction,
    ImportedGlobal,
};

// Offset reported with the next error. Set before each piece of work that
// can fail, so a decode error points at the section or body being read.
var fail_offset: u32 = 0;

fn failureMode(err: CheckError) FailureMode {
    return switch (err) {
        CheckError.DisallowedInstruction => .disallowed_instruction,
        CheckError.LocalCall => .local_call,
        CheckError.FunctionCount => .function_count,
        CheckError.MemoryCount => .memory_count,
        CheckError.Exports => .exports,
        CheckError.StartFunction => .start_function,
        CheckError.ImportedGlobal => .imported_global,
        else => .malformed,
    };
}

export fn input_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(&input_buf)));
}

export fn input_bytes_cap() u32 {
    return @as(u32, @intCast(INPUT_CAP));
}

export fn output_bytes_cap() u32 {
    return @as(u32, @intCast(OUTPUT_CAP));
}

export fn input_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr)));
}

export fn input_content_type_size() u32 {
    return @as(u32, @intCast(INPUT_CONTENT_TYPE.len));
}

export fn output_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr)));
}

export fn output_content_type_size() u32 {
    return @as(u32, @intCast(OUTPUT_CONTENT_TYPE.len));
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

const ImportCounts = struct {
    funcs: u32 = 0,
    memories: u32 = 0,
    globals: u32 = 0,
};

fn readName(r: *Reader) CheckError![]const u8 {
    const len = try r.readVarU32();
    return r.readN(len);
}

fn parseImportSection(payload: []const u8) CheckError!ImportCounts {
    var r = Reader.init(payload);
    var counts = ImportCounts{};
    const count = try r.readVarU32();
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        _ = try readName(&r);
        _ = try readName(&r);
        switch (try r.readByte()) {
            0x00 => {
                _ = try r.readVarU32();
                counts.funcs += 1;
            },
            0x01 => {
                _ = try wasm_reader.readValType(&r);
                _ = try wasm_reader.readLimits(&r);
            },
            0x02 => {
                _ = try wasm_reader.readLimits(&r);
                counts.memories += 1;
            },
            0x03 => {
                _ = try wasm_reader.readValType(&r);
                _ = try r.readByte();
                counts.globals += 1;
            },
            0x04 => {
                _ = try r.readByte();
                _ = try r.readVarU32();
            },
            else => return CheckError.InvalidWasm,
        }
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return counts;
}

fn parseCountedSection(payload: []const u8) CheckError!u32 {
    var r = Reader.init(payload);
    return r.readVarU32();
}

const Exports = struct {
    total: u32 = 0,
    memory: bool = false,
    comply: ?u32 = null,
};

fn parseExportSection(payload: []const u8) CheckError!Exports {
    var r = Reader.init(payload);
    var exports = Exports{};
    exports.total = try r.readVarU32();
    var i: u32 = 0;
    while (i < exports.total) : (i += 1) {
        const name = try readName(&r);
        const kind = try r.readByte();
        const index = try r.readVarU32();
        if (kind == 0x02 and std.mem.eql(u8, name, "memory")) exports.memory = true;
        if (kind == 0x00 and std.mem.eql(u8, name, "comply")) exports.comply = index;
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return exports;
}

const BodyHandler = struct {
    body_start: u32,
    import_funcs: u32,
    op_offset: usize = 0,

    pub fn onInstrOffset(self: *BodyHandler, offset: usize) void {
        self.op_offset = offset;
    }

    pub fn onInstr(self: *BodyHandler, instr: Instr) CheckError!void {
        fail_offset = self.body_start + @as(u32, @intCast(self.op_offset));
        switch (instr.op) {
            // i32.const, i64.const, drop
            0x41, 0x42, 0x1a => {},
            // end: only reachable here after a block, which is already
            // rejected, but allowed for parity with the Go rule.
            0x0b => {},
            // call: only to imported functions
            0x10 => {
                if (instr.imm < 0 or instr.imm >= self.import_funcs) return CheckError.LocalCall;
            },
            else => return CheckError.DisallowedInstruction,
        }
    }

    pub fn onBrTableTarget(_: *BodyHandler, _: u32) CheckError!void {
        return CheckError.DisallowedInstruction;
    }
};

fn parseCodeSection(payload: []const u8, payload_start: u32, import_funcs: u32) CheckError!u32 {
    var r = Reader.init(payload);
    const count = try r.readVarU32();
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        fail_offset = payload_start + @as(u32, @intCast(r.off));
        const size = try r.readVarU32();
        const body_start = payload_start + @as(u32, @intCast(r.off));
        const body = try r.readN(size);
        var handler = BodyHandler{ .body_start = body_start, .import_funcs = import_funcs };
        fail_offset = body_start;
        try wasm_reader.walkFunctionBody(&handler, body);
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return count;
}

// ---------------------------------------------------------------------------
// Module
// ---------------------------------------------------------------------------

fn checkModule(wasm: []const u8) CheckError!void {
    fail_offset = 0;
    try wasm_reader.checkHeader(wasm);

    const end_offset: u32 = @intCast(wasm.len);
    var r = Reader.init(wasm[8..]);
    var imports = ImportCounts{};
    var defined_funcs: u32 = 0;
    var function_section_offset: ?u32 = null;
    var memories: u32 = 0;
    var memory_section_offset: ?u32 = null;
    var exports = Exports{};
    var export_section_offset: ?u32 = null;
    var code_section_offset: ?u32 = null;
    var code_bodies: u32 = 0;

    while (r.remaining() > 0) {
        const section_offset: u32 = @intCast(8 + r.off);
        fail_offset = section_offset;
        const section_id = try r.readByte();
        const section_size = try r.readVarU32();
        const payload_start: u32 = @intCast(8 + r.off);
        const payload = try r.readN(section_size);

        switch (section_id) {
            2 => {
                imports = try parseImportSection(payload);
                if (imports.globals > 0) return CheckError.ImportedGlobal;
            },
            3 => {
                defined_funcs = try parseCountedSection(payload);
                function_section_offset = section_offset;
            },
            5 => {
                memories += try parseCountedSection(payload);
                memory_section_offset = section_offset;
            },
            7 => {
                exports = try parseExportSection(payload);
                export_section_offset = section_offset;
            },
            8 => return CheckError.StartFunction,
            10 => {
                code_bodies = try parseCodeSection(payload, payload_start, imports.funcs);
                code_section_offset = section_offset;
            },
            else => {},
        }
    }

    if (code_bodies != defined_funcs) {
        fail_offset = code_section_offset orelse end_offset;
        return CheckError.InvalidWasm;
    }
    if (defined_funcs != 1) {
        fail_offset = function_section_offset orelse end_offset;
        return CheckError.FunctionCount;
    }
    if (imports.memories + memories != 1) {
        fail_offset = memory_section_offset orelse end_offset;
        return CheckError.MemoryCount;
    }
    const comply_is_defined = if (exports.comply) |index| index == imports.funcs else false;
    if (exports.total != 2 or !exports.memory or !comply_is_defined) {
        fail_offset = export_section_offset orelse end_offset;
        return CheckError.Exports;
    }
}

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();

    checkModule(input_buf[0..input_size]) catch |err| {
        return .{
            .output_size_or_failure = fail_offset * FAILURE_MODES + @intFromEnum(failureMode(err)),
            .output_ptr = 0,
            .failed = 1,
        };
    };
    return .{ .output_size_or_failure = input_size, .output_ptr = @intFromPtr(&input_buf), .failed = 0 };
}

export fn render(input_size: u32) RenderResult {
    const result = renderOutcome(input_size);
    return .{
        .output_size_or_failure = result.output_size_or_failure,
        .output_ptr = if (result.failed == 1) 0 else @intCast(result.output_ptr),
        .failed = result.failed,
    };
}

// ---------------------------------------------------------------------------
// Tests. Fixtures are built from parts so each test changes one thing from
// a passing oracle:
//
//   (import "qip" "must_render_exactly" (func (param i64 i32 i32 i32 i32) (result i32)))
//   (memory (export "memory") 1 1)
//   (func (export "comply") (result i32) <body>)
// ---------------------------------------------------------------------------

const header = [_]u8{ 0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00 };

// type 0: (i64 i32 i32 i32 i32) -> i32, type 1: () -> i32
const type_section = [_]u8{
    0x01, 0x0e, 0x02,
    0x60, 0x05, 0x7e, 0x7f, 0x7f, 0x7f, 0x7f, 0x01, 0x7f,
    0x60, 0x00, 0x01, 0x7f,
};

const import_section = [_]u8{0x02} ++ sized(&([_]u8{0x01} ++ wasmName("qip") ++ wasmName("must_render_exactly") ++ [_]u8{ 0x00, 0x00 }));
const function_section = [_]u8{ 0x03, 0x02, 0x01, 0x01 };
const memory_section = [_]u8{ 0x05, 0x04, 0x01, 0x01, 0x01, 0x01 };
const export_section = [_]u8{0x07} ++ sized(&([_]u8{0x02} ++ wasmName("memory") ++ [_]u8{ 0x02, 0x00 } ++ wasmName("comply") ++ [_]u8{ 0x00, 0x01 }));

fn wasmName(comptime s: []const u8) [s.len + 1]u8 {
    return [_]u8{@intCast(s.len)} ++ s[0..s.len].*;
}

fn sized(comptime bytes: []const u8) [bytes.len + 1]u8 {
    return [_]u8{@intCast(bytes.len)} ++ bytes[0..bytes.len].*;
}

fn codeSection(comptime body_ops: []const u8) [body_ops.len + 5]u8 {
    // section id, size, 1 body, body size, 0 local decls, ops
    return [_]u8{ 0x0a, @intCast(body_ops.len + 3), 0x01, @intCast(body_ops.len + 1), 0x00 } ++ body_ops[0..body_ops.len].*;
}

const prefix_len = header.len + type_section.len + import_section.len + function_section.len + memory_section.len + export_section.len;

fn oracle(comptime body_ops: []const u8) [prefix_len + body_ops.len + 5]u8 {
    return (header ++ type_section ++ import_section ++ function_section ++ memory_section ++ export_section ++ codeSection(body_ops));
}

// One declared case, then the case count.
const one_case = [_]u8{
    0x42, 0x00, // i64.const ordinal
    0x41, 0x00, // i32.const input pointer
    0x41, 0x00, // i32.const input length
    0x41, 0x00, // i32.const expected pointer
    0x41, 0x00, // i32.const expected length
    0x10, 0x00, // call imported oracle
    0x1a, // drop
    0x41, 0x01, // i32.const declared count
    0x0b,
};

const passing = &oracle(&one_case);

fn expectRejected(module: []const u8, offset: u32, mode: FailureMode) !void {
    @memcpy(input_buf[0..module.len], module);
    const result = renderOutcome(@intCast(module.len));
    try std.testing.expectEqual(@as(u1, 1), result.failed);
    try std.testing.expectEqual(offset * FAILURE_MODES + @intFromEnum(mode), result.output_size_or_failure);
}

// Offset of the first body opcode in oracle(): everything before the code
// section, plus the section id, size, count, body size and local decls.
const body_ops_offset: u32 = prefix_len + 5;

test "accepts constants, imported calls and drops" {
    try checkModule(passing);
}

test "rejects an if at its opcode, then passes the module through" {
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x01, 0x04, 0x40, 0x0b, 0x41, 0x00, 0x0b }), body_ops_offset + 2, .disallowed_instruction);

    @memcpy(input_buf[0..passing.len], passing);
    const accepted = renderOutcome(passing.len);
    try std.testing.expectEqual(@as(u1, 0), accepted.failed);
    try std.testing.expectEqual(@as(u32, passing.len), accepted.output_size_or_failure);
    try std.testing.expectEqualSlices(u8, passing, input_buf[0..passing.len]);
}

test "rejects loops, branches, selects, locals and memory access" {
    try expectRejected(&oracle(&[_]u8{ 0x03, 0x40, 0x0b, 0x41, 0x00, 0x0b }), body_ops_offset, .disallowed_instruction);
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x00, 0x0d, 0x00, 0x41, 0x00, 0x0b }), body_ops_offset + 2, .disallowed_instruction);
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x00, 0x41, 0x00, 0x41, 0x00, 0x1b, 0x0b }), body_ops_offset + 6, .disallowed_instruction);
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x00, 0x28, 0x02, 0x00, 0x0b }), body_ops_offset + 2, .disallowed_instruction);
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x01, 0x41, 0x01, 0x6a, 0x0b }), body_ops_offset + 4, .disallowed_instruction);
    try expectRejected(&oracle(&[_]u8{ 0x41, 0x00, 0x0f }), body_ops_offset + 2, .disallowed_instruction);
}

test "rejects a call to the defined function" {
    try expectRejected(&oracle(&[_]u8{ 0x10, 0x01, 0x0b }), body_ops_offset, .local_call);
}

test "rejects a second defined function" {
    const module = header ++ type_section ++ import_section ++
        [_]u8{ 0x03, 0x03, 0x02, 0x01, 0x01 } ++ memory_section ++ export_section ++
        [_]u8{ 0x0a, 0x0b, 0x02 } ++ [_]u8{ 0x04, 0x00, 0x41, 0x00, 0x0b } ++ [_]u8{ 0x04, 0x00, 0x41, 0x00, 0x0b };
    const function_offset: u32 = header.len + type_section.len + import_section.len;
    try expectRejected(&module, function_offset, .function_count);
}

test "rejects a missing memory and a missing comply export" {
    const no_memory = header ++ type_section ++ import_section ++ function_section ++
        [_]u8{0x07} ++ sized(&([_]u8{0x01} ++ wasmName("comply") ++ [_]u8{ 0x00, 0x01 })) ++ codeSection(&one_case);
    try expectRejected(&no_memory, no_memory.len, .memory_count);

    const no_comply = header ++ type_section ++ import_section ++ function_section ++ memory_section ++
        [_]u8{0x07} ++ sized(&([_]u8{0x01} ++ wasmName("memory") ++ [_]u8{ 0x02, 0x00 })) ++ codeSection(&one_case);
    const export_offset: u32 = header.len + type_section.len + import_section.len + function_section.len + memory_section.len;
    try expectRejected(&no_comply, export_offset, .exports);
}

test "rejects an extra export" {
    const extra = header ++ type_section ++ import_section ++ function_section ++ memory_section ++
        [_]u8{0x07} ++ sized(&([_]u8{0x03} ++ wasmName("memory") ++ [_]u8{ 0x02, 0x00 } ++ wasmName("comply") ++ [_]u8{ 0x00, 0x01 } ++ wasmName("render") ++ [_]u8{ 0x00, 0x01 })) ++
        codeSection(&one_case);
    const export_offset: u32 = header.len + type_section.len + import_section.len + function_section.len + memory_section.len;
    try expectRejected(&extra, export_offset, .exports);
}

test "rejects a start function" {
    const module = header ++ type_section ++ import_section ++ function_section ++ memory_section ++ export_section ++
        [_]u8{ 0x08, 0x01, 0x01 } ++ codeSection(&one_case);
    const start_offset: u32 = header.len + type_section.len + import_section.len + function_section.len + memory_section.len + export_section.len;
    try expectRejected(&module, start_offset, .start_function);
}

test "rejects an imported global" {
    const imports = [_]u8{0x02} ++ sized(&([_]u8{0x02} ++
        wasmName("qip") ++ wasmName("must_render_exactly") ++ [_]u8{ 0x00, 0x00 } ++
        wasmName("env") ++ wasmName("g") ++ [_]u8{ 0x03, 0x7f, 0x00 }));
    const module = header ++ type_section ++ imports ++ function_section ++ memory_section ++ export_section ++ codeSection(&one_case);
    try expectRejected(&module, header.len + type_section.len, .imported_global);
}

test "reports a malformed module and a bad header" {
    var truncated: [passing.len]u8 = passing[0..passing.len].*;
    const code_offset = body_ops_offset - 5;
    truncated[code_offset + 1] += 1; // code section claims one more byte than there is
    try expectRejected(&truncated, code_offset, .malformed);

    try expectRejected("hello wasm", 0, .malformed);
}

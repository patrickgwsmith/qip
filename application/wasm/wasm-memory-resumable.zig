//! wasm-memory-resumable: a QIP component that certifies a module keeps all
//! of its state between exported calls in its exported linear memory.
//!
//! A host can then snapshot that memory and later write it into a fresh
//! instance of the same module to resume where it left off, for example to
//! sync a GUI or TUI component between machines. The module must:
//!
//!   - import nothing, so no state is held by the host;
//!   - export every memory it defines, so the host can read and write it;
//!   - have no mutable globals except the stack pointer, which LLVM restores
//!     before each exported function returns. It is the global named
//!     `__stack_pointer` in the name section, or, when that global has no
//!     name, the module's only mutable global and an i32 or i64;
//!   - export no mutable globals;
//!   - never write a table (table.set, table.init, table.copy, table.grow,
//!     table.fill) or drop a data or element segment (data.drop, elem.drop).
//!
//! Tables that are only read are fine: a fresh instance rebuilds them from
//! the same element segments.
//!
//! This mirrors `EvaluateMemoryResumable` in internal/wasminspect. It cannot
//! see two things: a snapshot taken after a trap may hold a lowered stack
//! pointer, and values relative to the host (such as clock readings) only
//! resume faithfully if the host's meaning for them carries over too.
//!
//! Input is a Wasm module; output is the same bytes on success. `render`
//! rejects modules that keep state outside their exported memory.

const std = @import("std");
const wasm_reader = @import("lib/wasm-reader.zig");

const Reader = wasm_reader.Reader;
const Instr = wasm_reader.Instr;

const INPUT_CAP: usize = 8 * 1024 * 1024;
const OUTPUT_CAP: usize = INPUT_CAP;
const MAX_GLOBALS: usize = 4096;
const MAX_MEMORIES: usize = 64;
const INPUT_CONTENT_TYPE = "application/wasm";
const OUTPUT_CONTENT_TYPE = "application/wasm";

var input_buf: [INPUT_CAP]u8 = undefined;

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const Global = struct {
    mutable: bool = false,
    val_type: u8 = 0,
    exported: bool = false,
    named: bool = false,
    is_stack_pointer: bool = false,
};

var global_buf: [MAX_GLOBALS]Global = undefined;
var memory_exported: [MAX_MEMORIES]bool = undefined;

const CheckError = wasm_reader.Error || error{
    TooManyGlobals,
    TooManyMemories,
    ImportsState,
    MemoryNotExported,
    MutableGlobalExported,
    MutableGlobalNotStackPointer,
    WritesTable,
    DropsSegment,
};

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return INPUT_CAP;
}

export fn output_bytes_cap() u32 {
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

fn parseImportSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    if (try r.readVarU32() != 0) return CheckError.ImportsState;
    if (r.remaining() != 0) return CheckError.TrailingBytes;
}

fn parseMemorySection(payload: []const u8) CheckError!u32 {
    var r = Reader.init(payload);
    const count = try r.readVarU32();
    if (count > MAX_MEMORIES) return CheckError.TooManyMemories;
    var i: u32 = 0;
    while (i < count) : (i += 1) _ = try wasm_reader.readLimits(&r);
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return count;
}

/// Skips a constant expression, including the extended-const arithmetic.
fn skipConstExpr(r: *Reader) CheckError!void {
    while (true) {
        switch (try r.readByte()) {
            0x0b => return,
            0x41 => _ = try r.readVarS32(),
            0x42 => _ = try r.readVarS64(10),
            0x43 => _ = try r.readN(4),
            0x44 => _ = try r.readN(8),
            0x23, 0xd2 => _ = try r.readVarU32(),
            0xd0 => _ = try r.readVarS64(5),
            // i32/i64 add, sub, mul
            0x6a, 0x6b, 0x6c, 0x7c, 0x7d, 0x7e => {},
            0xfd => {
                if (try r.readVarU32() != 12) return CheckError.InvalidWasm;
                _ = try r.readN(16);
            },
            else => return CheckError.InvalidWasm,
        }
    }
}

fn parseGlobalSection(payload: []const u8) CheckError!u32 {
    var r = Reader.init(payload);
    const count = try r.readVarU32();
    if (count > MAX_GLOBALS) return CheckError.TooManyGlobals;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const val_type = try wasm_reader.readValType(&r);
        const mutability = try r.readByte();
        if (mutability > 1) return CheckError.InvalidWasm;
        try skipConstExpr(&r);
        global_buf[i] = .{ .mutable = mutability == 1, .val_type = val_type };
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return count;
}

fn parseExportSection(payload: []const u8, memory_count: u32, global_count: u32) CheckError!void {
    var r = Reader.init(payload);
    const count = try r.readVarU32();
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const name_len = try r.readVarU32();
        _ = try r.readN(name_len);
        const kind = try r.readByte();
        const index = try r.readVarU32();
        switch (kind) {
            0x02 => {
                if (index >= memory_count) return CheckError.InvalidWasm;
                memory_exported[index] = true;
            },
            0x03 => {
                if (index >= global_count) return CheckError.InvalidWasm;
                global_buf[index].exported = true;
            },
            else => {},
        }
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
}

/// Records global names (subsection 7) from a custom "name" section. A
/// malformed name section is ignored, as engines do, since it never affects
/// execution.
fn parseCustomSection(payload: []const u8, global_count: u32) void {
    parseGlobalNames(payload, global_count) catch {};
}

fn parseGlobalNames(payload: []const u8, global_count: u32) wasm_reader.Error!void {
    var r = Reader.init(payload);
    const section_name = try r.readN(try r.readVarU32());
    if (!std.mem.eql(u8, section_name, "name")) return;
    while (r.remaining() > 0) {
        const id = try r.readByte();
        const sub = try r.readN(try r.readVarU32());
        if (id != 7) continue;
        var sr = Reader.init(sub);
        const count = try sr.readVarU32();
        var i: u32 = 0;
        while (i < count) : (i += 1) {
            const index = try sr.readVarU32();
            const name = try sr.readN(try sr.readVarU32());
            if (index >= global_count) continue;
            global_buf[index].named = true;
            global_buf[index].is_stack_pointer = std.mem.eql(u8, name, "__stack_pointer");
        }
        return;
    }
}

const StateWriteHandler = struct {
    pub fn onInstr(_: *StateWriteHandler, instr: Instr) CheckError!void {
        switch (instr.op) {
            0x26 => return CheckError.WritesTable, // table.set
            0xfc => switch (instr.subop) {
                9, 13 => return CheckError.DropsSegment, // data.drop, elem.drop
                12, 14, 15, 17 => return CheckError.WritesTable, // table.init, table.copy, table.grow, table.fill
                else => {},
            },
            else => {},
        }
    }

    pub fn onBrTableTarget(_: *StateWriteHandler, _: u32) CheckError!void {}
};

fn parseCodeSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    const count = try r.readVarU32();
    var handler = StateWriteHandler{};
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const body_size = try r.readVarU32();
        try wasm_reader.walkFunctionBody(&handler, try r.readN(body_size));
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
}

fn checkGlobals(global_count: u32) CheckError!void {
    var mutable_count: u32 = 0;
    for (global_buf[0..global_count]) |g| {
        if (g.mutable) mutable_count += 1;
    }
    for (global_buf[0..global_count]) |g| {
        if (!g.mutable) continue;
        if (g.exported) return CheckError.MutableGlobalExported;
        if (g.is_stack_pointer) continue;
        if (!g.named and mutable_count == 1 and (g.val_type == 0x7f or g.val_type == 0x7e)) continue;
        return CheckError.MutableGlobalNotStackPointer;
    }
}

fn checkModule(wasm: []const u8) CheckError!void {
    try wasm_reader.checkHeader(wasm);

    var memory_count: u32 = 0;
    var global_count: u32 = 0;
    @memset(&memory_exported, false);

    var r = Reader.init(wasm[8..]);
    while (r.remaining() > 0) {
        const section_id = try r.readByte();
        const payload = try r.readN(try r.readVarU32());
        switch (section_id) {
            2 => try parseImportSection(payload),
            5 => memory_count = try parseMemorySection(payload),
            6 => global_count = try parseGlobalSection(payload),
            7 => try parseExportSection(payload, memory_count, global_count),
            10 => try parseCodeSection(payload),
            else => {},
        }
    }

    // Custom sections may appear anywhere, so read global names in a second
    // pass once the global count is known.
    r = Reader.init(wasm[8..]);
    while (r.remaining() > 0) {
        const section_id = try r.readByte();
        const payload = try r.readN(try r.readVarU32());
        if (section_id == 0) parseCustomSection(payload, global_count);
    }

    for (memory_exported[0..memory_count]) |exported| {
        if (!exported) return CheckError.MemoryNotExported;
    }
    try checkGlobals(global_count);
}

export fn failure_modes_per_input_offset() u32 {
    return 0;
}

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();

    checkModule(input_buf[0..input_size]) catch {
        return .{ .output_size_or_failure = 0, .output_ptr = 0, .failed = 1 };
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

const hexBytes = wasm_reader.hexBytes;

// (module
//   (memory (export "memory") 1 1)
//   (global $__stack_pointer (mut i32) (i32.const 1024))
//   (global $cap i32 (i32.const 100))
//   (table 1 funcref)
//   (elem (i32.const 0) $f)
//   (func $f (export "tick") (call_indirect (i32.const 0))))
// built with --debug-names.
const named_stack_pointer_module = hexBytes(
    "0061736d0100000001040160000003020100040401700001050401010101060d027f01" ++
        "4180080b7f0041e4000b071102066d656d6f72790200047469636b00000907010041" ++
        "000b01000a0901070041001100000b0029046e616d65010401000166020301000007" ++
        "1702000f5f5f737461636b5f706f696e7465720103636170",
);

// The same module without a name section, as release builds emit it.
const unnamed_stack_pointer_module = hexBytes(
    "0061736d0100000001040160000003020100040401700001050401010101060d027f01" ++
        "4180080b7f0041e4000b071102066d656d6f72790200047469636b00000907010041" ++
        "000b01000a0901070041001100000b",
);

// (module (import "env" "now" (func)) (memory (export "memory") 1 1))
const import_module = hexBytes(
    "0061736d01000000010401600000020b0103656e76036e6f770000050401010101070a" ++
        "01066d656d6f72790200",
);

// (module (memory 1 1))
const unexported_memory_module = hexBytes("0061736d01000000050401010101");

// (module (memory (export "memory") 1 1)
//   (global (mut i32) (i32.const 1024)) (global (mut f32) (f32.const 1)))
const two_mutable_module = hexBytes(
    "0061736d01000000050401010101060f027f014180080b7d01430000803f0b070a0106" ++
        "6d656d6f72790200",
);

// (module (memory (export "memory") 1 1) (global (mut f32) (f32.const 1)))
const mutable_f32_module = hexBytes(
    "0061736d010000000504010101010609017d01430000803f0b070a01066d656d6f7279" ++
        "0200",
);

// (module (memory (export "memory") 1 1) (global $counter (mut i32) (i32.const 0)))
// built with --debug-names.
const named_counter_module = hexBytes(
    "0061736d010000000504010101010606017f0141000b070a01066d656d6f7279020000" ++
        "14046e616d65020100070a010007636f756e746572",
);

// (module (memory (export "memory") 1 1)
//   (global (export "sp") (mut i32) (i32.const 1024)))
const exported_mutable_module = hexBytes(
    "0061736d010000000504010101010607017f014180080b070f02066d656d6f72790200" ++
        "0273700300",
);

// (module (memory (export "memory") 1 1) (table 1 funcref)
//   (func (export "f") (table.set (i32.const 0) (ref.null func))))
const table_write_module = hexBytes(
    "0061736d0100000001040160000003020100040401700001050401010101070e02066d" ++
        "656d6f72790200016600000a0a0108004100d07026000b",
);

// (module (memory (export "memory") 1 1) (data $d "hi")
//   (func (export "f") (data.drop $d)))
const data_drop_module = hexBytes(
    "0061736d0100000001040160000003020100050401010101070e02066d656d6f727902" ++
        "00016600000c01010a07010500fc09000b0b050101026869",
);

test "accepts a stack pointer named __stack_pointer and a read-only table" {
    try checkModule(&named_stack_pointer_module);
}

test "accepts a lone unnamed mutable i32 as the stack pointer" {
    try checkModule(&unnamed_stack_pointer_module);
}

test "rejects imports" {
    try std.testing.expectError(CheckError.ImportsState, checkModule(&import_module));
}

test "rejects an unexported memory" {
    try std.testing.expectError(CheckError.MemoryNotExported, checkModule(&unexported_memory_module));
}

test "rejects mutable globals that are not the stack pointer" {
    try std.testing.expectError(CheckError.MutableGlobalNotStackPointer, checkModule(&two_mutable_module));
    try std.testing.expectError(CheckError.MutableGlobalNotStackPointer, checkModule(&mutable_f32_module));
    try std.testing.expectError(CheckError.MutableGlobalNotStackPointer, checkModule(&named_counter_module));
}

test "rejects an exported mutable global" {
    try std.testing.expectError(CheckError.MutableGlobalExported, checkModule(&exported_mutable_module));
}

test "rejects table writes and segment drops" {
    try std.testing.expectError(CheckError.WritesTable, checkModule(&table_write_module));
    try std.testing.expectError(CheckError.DropsSegment, checkModule(&data_drop_module));
}

test "render rejects a stateful module and the instance recovers" {
    @memcpy(input_buf[0..named_counter_module.len], &named_counter_module);
    const rejected = renderOutcome(named_counter_module.len);
    try std.testing.expectEqual(@as(u1, 1), rejected.failed);

    @memcpy(input_buf[0..unnamed_stack_pointer_module.len], &unnamed_stack_pointer_module);
    const accepted = renderOutcome(unnamed_stack_pointer_module.len);
    try std.testing.expectEqual(@as(u1, 0), accepted.failed);
    try std.testing.expectEqual(@as(u32, unnamed_stack_pointer_module.len), accepted.output_size_or_failure);
}

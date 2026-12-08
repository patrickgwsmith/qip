//! wasm-bounded-loops: a QIP component that proves every loop with a
//! backedge has a fixed bound. This is the flow-analysis half of the strict
//! tier; the factual profile rules (imports, memory, banned instructions,
//! recursion) live in wasm-strict-profile. Run both for the full strict
//! tier:
//!
//!   qip run -i m.wasm -- wasm-strict-profile.wasm wasm-bounded-loops.wasm
//!
//! A loop bound is proven from evidence in the spirit of the eBPF verifier:
//! some local must have every write inside the loop be a recognized monotonic
//! step (add/sub of a constant, a magnitude shrink such as div by a constant
//! or shr_u, either step through a temp local, or a non-negative narrow
//! extra step beside a strict increase), all in one direction, plus an exit
//! comparison in the matching direction. A temp holding a copy or a step of
//! the counter stands in for it: an exit test on the temp counts for the
//! counter, and so does a step written back from it. Such facts last until
//! either local is written or a merge reaches a path that never recorded
//! them. An exit test on counter + another local counts only if the loop
//! never writes that other local. Three other writes are not counted: one
//! followed at once by a br out of the loop or a return, one on a path that
//! must leave the function, and a copy from a local that the preceding test
//! proved equal. Exit evidence comes from branches
//! that leave the loop, branches back to the loop header, conditional
//! returns, and branches to a block whose end path leaves the function.
//!
//! Input is a wasm module; output is the same bytes when every loop is
//! proven; `render` rejects otherwise. A rejection carries an input offset
//! and one of FAILURE_MODES modes (see FailureMode):
//!
//!   0 loop bound not proven: the offset of the first unproven `loop` opcode
//!   1 malformed module: the start of the section or function body that
//!     failed to decode (0 for a bad header)
//!   2 checker limit exceeded (nesting, loops, counters, functions): the
//!     start of the function body or section that hit it
//!
//! Offsets are from the start of the module, so `wasm-objdump -d` or
//! `wasm-tools print` shows the loop. The analysis mirrors `internal/wasminspect` in the Go CLI;
//! keep the two in sync. See docs/provable-loops.md for how to write code
//! that passes. The analysis itself lives in lib/loop-evidence.zig, which
//! wasm-max-loop-iterations-csv shares.

const std = @import("std");
const wasm_reader = @import("lib/wasm-reader.zig");
const ev = @import("lib/loop-evidence.zig");

const Reader = wasm_reader.Reader;
const CheckError = ev.CheckError;
const MAX_DEFINED_FUNCS = ev.MAX_DEFINED_FUNCS;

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

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

fn parseFunctionSection(payload: []const u8) CheckError!u32 {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        _ = try r.readVarU32();
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return n;
}

fn parseCodeSection(payload: []const u8, defined_func_count: u32) CheckError!void {
    if (defined_func_count > MAX_DEFINED_FUNCS) return CheckError.TooManyFunctions;

    var r = Reader.init(payload);
    const n = try r.readVarU32();
    if (n != defined_func_count) return CheckError.FunctionCodeMismatch;

    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const body_size = try r.readVarU32();
        const body = try r.readN(body_size);
        ev.body_base = moduleOffset(body.ptr);
        ev.fail_offset = ev.body_base;
        var ext = ev.NoExt{};
        try ev.analyzeBody(body, &ext);
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
}

var module_start: usize = 0;

fn moduleOffset(ptr: [*]const u8) u32 {
    return @intCast(@intFromPtr(ptr) - module_start);
}

fn checkModule(wasm: []const u8) CheckError!void {
    module_start = @intFromPtr(wasm.ptr);
    ev.fail_offset = 0;
    try wasm_reader.checkHeader(wasm);

    var r = Reader.init(wasm[8..]);
    var defined_func_count: u32 = 0;
    var have_function_section = false;
    var have_code_section = false;

    while (r.remaining() > 0) {
        ev.fail_offset = @intCast(8 + r.off);
        const section_id = try r.readByte();
        const section_size = try r.readVarU32();
        const payload = try r.readN(section_size);

        switch (section_id) {
            3 => {
                defined_func_count = try parseFunctionSection(payload);
                have_function_section = true;
            },
            10 => {
                try parseCodeSection(payload, defined_func_count);
                have_code_section = true;
            },
            else => {},
        }
    }

    if (have_function_section and !have_code_section) {
        ev.fail_offset = @intCast(wasm.len);
        return CheckError.InvalidWasm;
    }
}

const FailureMode = enum(u32) {
    loop_bound_not_proven = 0,
    malformed = 1,
    checker_limit = 2,
};
const FAILURE_MODES: u32 = @typeInfo(FailureMode).@"enum".fields.len;

fn failureMode(err: CheckError) FailureMode {
    return switch (err) {
        CheckError.LoopBoundNotProven => .loop_bound_not_proven,
        CheckError.TooDeepControl,
        CheckError.TooManyLoops,
        CheckError.TooManyLoopCounters,
        CheckError.TooManyFunctions,
        => .checker_limit,
        else => .malformed,
    };
}

fn failureDetail(err: CheckError) u32 {
    return ev.fail_offset * FAILURE_MODES + @intFromEnum(failureMode(err));
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();

    checkModule(input_buf[0..input_size]) catch |err| {
        return .{ .output_size_or_failure = failureDetail(err), .output_ptr = 0, .failed = 1 };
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
// Tests. Loop-shape modules are built around a raw () -> () body.
// ---------------------------------------------------------------------------

const moduleWithBody = wasm_reader.moduleWithBody;

const ok_module = moduleWithBody(&[_]u8{0x0b});

const bounded_counter_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, // block
    0x03, 0x40, // loop
    0x20, 0x00, // local.get 0
    0x41, 0x0a, // i32.const 10
    0x4f, // i32.ge_u
    0x0d, 0x01, // br_if 1 (exit)
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, // br 0 (backedge)
    0x0b, 0x0b,
    0x0b,
});

const signed_compare_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x0a, 0x4e, // local0 >= 10 (signed)
    0x0d, 0x01, 0x20, 0x00, 0x41,
    0x01, 0x6a, 0x21, 0x00, 0x0c,
    0x00, 0x0b, 0x0b, 0x0b,
});

const i64_counter_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x42, 0xe4, 0x00, 0x5a, // local0 >= 100 (i64)
    0x0d, 0x01,
    0x20, 0x00, 0x42, 0x01, 0x7c, 0x21, 0x00, // local0 += 1 (i64)
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const div_shrink_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x45, // eqz(local0)
    0x0d, 0x01,
    0x20, 0x00, 0x41, 0x0a, 0x6e, 0x21, 0x00, // local0 /= 10
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const copy_chain_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x45, // eqz(local0)
    0x0d, 0x01,
    0x20, 0x00, 0x41, 0x0a, 0x6e, // local0 / 10
    0x22, 0x01, // local.tee 1
    0x1a, // drop
    0x20, 0x01, 0x21, 0x00, // local0 = local1
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const return_exit_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x02, 0x40, // block
    0x20, 0x00, 0x41, 0x0a, 0x46, // local0 == 10
    0x0d, 0x00, // br_if 0 (to block end)
    0x20, 0x00,
    0x41, 0x01,
    0x6a, 0x21,
    0x00,
    0x0c, 0x01, // br 1 (backedge)
    0x0b, // end block
    0x0f, // return
    0x0b,
    0x0b,
});

const expression_operand_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x04, 0x6a, // local0 + 4
    0x20, 0x01, 0x4b, // > local1
    0x0d, 0x01,
    0x20, 0x00, 0x41, 0x04, 0x6a, 0x21, 0x00, // local0 += 4
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const one_sided_compare_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x2d, 0x00, 0x00, // load8(local2)
    0x20, 0x00, 0x49, // < local0
    0x0d, 0x01, 0x20,
    0x00, 0x41, 0x01,
    0x6a, 0x21, 0x00,
    0x0c, 0x00, 0x0b,
    0x0b, 0x0b,
});

const global_bound_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x23, 0x00, 0x4f, // local0 >= global0
    0x0d, 0x01, 0x20, 0x00, 0x41,
    0x01, 0x6a, 0x21, 0x00, 0x0c,
    0x00, 0x0b, 0x0b, 0x0b,
});

const conditional_return_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x20, 0x00, 0x41, 0x0a, 0x46, // local0 == 10
    0x0d, 0x01, // br_if 1 (function label)
    0x20, 0x00,
    0x41, 0x01,
    0x6a, 0x21,
    0x00, 0x0c,
    0x00, 0x0b,
    0x0b,
});

const armed_br_chain_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, // block (outer)
    0x03, 0x40, // loop
    0x02, 0x40, // block (inner)
    0x20, 0x00, 0x41, 0x0a, 0x46, // local0 == 10
    0x0d, 0x00, // br_if 0 (to inner block end)
    0x20, 0x00,
    0x41, 0x01,
    0x6a, 0x21,
    0x00,
    0x0c, 0x01, // br 1 (backedge)
    0x0b, // end inner block
    0x0c, 0x01, // br 1 (crosses loop to outer block end)
    0x0b, 0x0b,
    0x0b,
});

const if_return_exit_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x20, 0x00, 0x41, 0x0a, 0x4f, // local0 >= 10
    0x04, 0x40, // if
    0x0f, // return
    0x0b, // end if
    0x20,
    0x00,
    0x41,
    0x01,
    0x6a,
    0x21,
    0x00,
    0x0c, 0x00, // br 0 (backedge)
    0x0b, 0x0b,
});

const br_if_skip_return_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x02, 0x40, // block
    0x20, 0x00, 0x41, 0x0a, 0x47, // local0 != 10
    0x0d, 0x00, // br_if 0 (skip the return)
    0x0f, // return
    0x0b, // end block
    0x20,
    0x00,
    0x41,
    0x01,
    0x6a,
    0x21,
    0x00,
    0x0c, 0x00, // br 0 (backedge)
    0x0b, 0x0b,
});

const nonneg_stride_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
    0x0d, 0x01,
    0x20, 0x02, 0x2d, 0x00, 0x00, 0x21, 0x03, // local3 = load8_u(local2)
    0x20, 0x00, 0x20, 0x03, 0x6a, 0x21, 0x00, // local0 += local3
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const nonneg_stride_alone_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
    0x0d, 0x01,
    0x20, 0x02, 0x2d, 0x00, 0x00, 0x21, 0x03, // local3 = load8_u(local2)
    0x20, 0x00, 0x20, 0x03, 0x6a, 0x21, 0x00, // local0 += local3 (weak only)
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const fused_stride_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
    0x0d, 0x01,
    0x20, 0x00, // local.get 0
    0x20, 0x00, 0x2d, 0x00, 0x00, // load8_u(local0)
    0x6a, // i32.add
    0x41, 0x01, // i32.const 1
    0x6a, // i32.add
    0x21, 0x00, // local.set 0
    0x0c, 0x00,
    0x0b, 0x0b,
    0x0b,
});

const fused_weak_alone_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
    0x0d, 0x01,
    0x20, 0x00, // local.get 0
    0x20, 0x00, 0x2d, 0x00, 0x00, // load8_u(local0)
    0x6a, // i32.add (no strict component)
    0x21, 0x00, // local.set 0
    0x0c, 0x00,
    0x0b, 0x0b,
    0x0b,
});

const must_exit_ladder_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x02, 0x40, // block
    0x20, 0x00, 0x41, 0x0a, 0x46, // local0 == 10
    0x0d, 0x00, // br_if 0 (to block end)
    0x20, 0x00,
    0x41, 0x01,
    0x6a, 0x21,
    0x00,
    0x0c, 0x01, // br 1 (backedge)
    0x0b, // end block
    0x20, 0x01, // local.get 1
    0x04, 0x40, // if
    0x0f, // return
    0x0b, // end if
    0x0f, // return
    0x0b,
    0x0b,
});

const unbounded_loop = moduleWithBody(&[_]u8{
    0x03, 0x40, // loop
    0x0c, 0x00, // br 0
    0x0b, 0x0b,
});

const tainted_counter_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x0a, 0x4f, // local0 >= 10
    0x0d, 0x01,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
    0x41, 0x00, 0x21, 0x00, // local0 = 0 (taints the counter)
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

// LLVM's scan shape: on exit, copy the bound into the counter (i = n) and br
// out. The copy can't reach another iteration.
const exit_path_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40, 0x02, 0x40,
    0x20, 0x01, 0x20, 0x00, 0x47, // local1 != local0
    0x0d, 0x00, // br_if 0 (keep scanning)
    0x20, 0x01, 0x21, 0x00, // local0 = local1
    0x0c, 0x02, // br 2 (leave the loop)
    0x0b,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

// Same shape, but the br after the write continues the loop.
const backedge_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40, 0x02, 0x40,
    0x20, 0x01, 0x20, 0x00, 0x47, // local1 != local0
    0x0d, 0x00,
    0x41, 0x00, 0x21, 0x00, // local0 = 0
    0x0c, 0x01, // br 1 (backedge)
    0x0b,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

// The br leaves the inner loop only, so resetting the outer loop's counter
// there still taints the outer loop.
const exit_path_outer_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40, // block, outer loop
    0x20, 0x02, 0x41, 0x0a, 0x4f, // local2 >= 10
    0x0d, 0x01,
    0x02, 0x40, 0x03, 0x40, // block, inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
    0x0d, 0x01,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
    0x41, 0x00, 0x21, 0x02, // local2 = 0
    0x0c, 0x01, // br 1 (leave inner only)
    0x0b, 0x0b,
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local2 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

// LLVM's shape for an inner scan that shares the outer loop's cursor:
// t = max(i, n); inner loop { if (t == i) { i = t; br out-of-inner } ...;
// i += 1 }. The br stays inside the outer loop, but the copy is a no-op
// because the br_if just proved t == i.
fn sharedCursorScan(comptime test_op: u8, comptime extra: []const u8) [29 + 58 + extra.len]u8 {
    const body = [_]u8{
        0x02, 0x40, 0x03, 0x40, // block, outer loop
        0x20, 0x00, 0x20, 0x01, 0x4f, // local0 >= local1
        0x0d, 0x01, // br_if 1 (leave)
        0x20, 0x01, 0x21, 0x02, // local2 = local1 (t)
        0x02, 0x40, 0x03, 0x40, 0x02, 0x40, // block, inner loop, block
        0x20, 0x02, 0x20, 0x00, test_op, // local2 != local0 (or ==)
        0x0d, 0x00, // br_if 0 (keep scanning)
    } ++ extra[0..extra.len].* ++ [_]u8{
        0x20, 0x02, 0x21, 0x00, // local0 = local2
        0x0c, 0x02, // br 2 (leave inner, stay in outer)
        0x0b, // end block
        0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
        0x0c, 0x00, 0x0b, 0x0b, // br inner; end inner loop, end block
        0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local0 += 1
        0x0c, 0x00, 0x0b, 0x0b, // br outer; end outer loop, end block
        0x0b,
    };
    return moduleWithBody(&body);
}

const shared_cursor_scan = sharedCursorScan(0x47, &.{});
// Falling through br_if (t == i) means t != i, so the copy is a real write.
const shared_cursor_scan_inverted = sharedCursorScan(0x46, &.{});
// A write to t between the test and the copy ends the equality.
const shared_cursor_scan_rewritten = sharedCursorScan(0x47, &.{ 0x41, 0x00, 0x21, 0x02 });

// Shapes from compiled recipes (docs/provable-loops.md), and the
// rejections that keep them sound.
const tee_eqz_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x7f, 0x6a, 0x22, 0x00, 0x45, 0x0d, 0x01, // local 0 -= 1 (tee); br_if out on zero
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const tee_backedge_wrong_way_loop = moduleWithBody(&[_]u8{
    0x03, 0x40,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x22, 0x00, 0x20, 0x01, 0x4b, 0x0d, 0x00, // (local 0 += 1) > local 1: br_if back
    0x0b, 0x0b,
});

const tee_backedge_loop = moduleWithBody(&[_]u8{
    0x03, 0x40,
    0x20, 0x00, 0x41, 0x7f, 0x6a, 0x22, 0x00, 0x20, 0x01, 0x4b, 0x0d, 0x00, // (local 0 -= 1) > local 1: br_if back
    0x0b, 0x0b,
});

const temp_step_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40, 0x02, 0x40,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x22, 0x01, 0x20, 0x02, 0x4f, 0x0d, 0x02, // local 1 = local 0 + 1; br_if out if >= local 2
    0x20, 0x03, 0x0d, 0x00, // br_if to the block end (the fact still holds)
    0x0b, 0x20, 0x01, 0x21, 0x00, // local 0 = local 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const one_arm_temp_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x03, 0x04, 0x40, 0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x01, 0x0b, // if (local 3) local 1 = local 0 + 1
    0x20, 0x01, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 1 >= local 2
    0x20, 0x01, 0x21, 0x00, // local 0 = local 1
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const copy_step_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x21, 0x01, // local 1 = local 0
    0x20, 0x01, 0x20, 0x02, 0x46, 0x0d, 0x01, // br_if out if local 1 == local 2
    0x20, 0x01, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 = local 1 + 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const bare_local_down_loop = moduleWithBody(&[_]u8{
    0x03, 0x40,
    0x20, 0x00, 0x41, 0x7f, 0x6a, 0x21, 0x00, // local 0 -= 1
    0x20, 0x00, 0x0d, 0x00, // br_if back while local 0 != 0
    0x0b, 0x0b,
});

const bare_local_up_loop = moduleWithBody(&[_]u8{
    0x03, 0x40,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x20, 0x00, 0x0d, 0x00, // br_if back while local 0 != 0
    0x0b, 0x0b,
});

const must_exit_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x0a, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= 10
    0x20, 0x03, 0x04, 0x40, 0x41, 0x00, 0x21, 0x00, 0x20, 0x00, 0x1a, 0x0f, 0x0b, // if (local 3) { local 0 = 0; drop local 0; return }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const later_backedge_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x0a, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= 10
    0x20, 0x03, 0x04, 0x40, 0x41, 0x00, 0x21, 0x00, 0x20, 0x00, 0x1a, 0x0c, 0x01, 0x0b, // if (local 3) { local 0 = 0; drop local 0; br loop }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const invariant_sum_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x6a, 0x20, 0x02, 0x4b, 0x0d, 0x01, // br_if out if local 0 + local 1 > local 2
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const moving_sum_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x01, 0x6a, 0x20, 0x02, 0x4b, 0x0d, 0x01, // br_if out if local 0 + local 1 > local 2
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x20, 0x01, 0x41, 0x7f, 0x6a, 0x21, 0x01, // local 1 -= 1, so the sum never moves
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const continue_outer_exit_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x03, 0x40, // inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if to the outer loop's header if local 0 >= local 1
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, 0x0b,
});

const continue_outer_wrong_way_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x03, 0x40, // inner loop
    0x20, 0x00, 0x20, 0x01, 0x49, 0x0d, 0x01, // br_if to the outer loop's header if local 0 < local 1
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, 0x0b,
});

const if_arm_leaves_inner_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x04, 0x40, // if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x01, 0x0b, // if (local 5) nop
    0x0c, 0x02, 0x0b, // br out of the inner loop
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const if_arm_may_stay_in_inner_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x04, 0x40, // if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x0c, 0x02, 0x0b, // if (local 5) br inner
    0x0c, 0x02, 0x0b, // br out of the inner loop
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const inner_exit_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if out of the inner loop if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x41, 0x00, 0x21, 0x00, 0x20, 0x00, 0x1a, 0x0c, 0x02, 0x0b, // if (local 5) { local 0 = 0; drop local 0; br out of the inner loop }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const inner_exit_outer_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if out of the inner loop if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x41, 0x00, 0x21, 0x02, 0x20, 0x02, 0x1a, 0x0c, 0x02, 0x0b, // if (local 5) { local 2 = 0; drop local 2; br out of the inner loop }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const step_on_exit_path_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if out of the inner loop if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, 0x0c, 0x02, 0x0b, // if (local 5) { local 0 += 1; br out of the inner loop }
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const br_table_exit_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if out of the inner loop if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x41, 0x00, 0x21, 0x00, 0x20, 0x04, 0x0e, 0x01, 0x02, 0x02, 0x0b, // if (local 5) { local 0 = 0; br_table out of the inner loop }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const br_table_continue_write_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x02, 0x20, 0x03, 0x4f, 0x0d, 0x01, // outer: br_if out if local 2 >= local 3
    0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // local 2 += 1
    0x02, 0x40, 0x03, 0x40, // block; inner loop
    0x20, 0x00, 0x20, 0x01, 0x4f, 0x0d, 0x01, // br_if out of the inner loop if local 0 >= local 1
    0x20, 0x05, 0x04, 0x40, 0x41, 0x00, 0x21, 0x00, 0x20, 0x04, 0x0e, 0x01, 0x02, 0x01, 0x0b, // if (local 5) { local 0 = 0; br_table out of or back to the inner loop }
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
    0x0c, 0x00, 0x0b, 0x0b, // br inner
    0x0c, 0x00, 0x0b, 0x0b, 0x0b, // br outer
});

const tee_temp_step_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= local 2
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x22, 0x01, 0x21, 0x00, // local 0 = (local 1 = local 0 + 1)
    0x0c, 0x00, 0x0b, 0x0b, 0x0b,
});

const copy_step_copy_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= local 2
    0x20, 0x00, 0x21, 0x01, // local 1 = local 0
    0x20, 0x01, 0x41, 0x01, 0x6a, 0x21, 0x03, // local 3 = local 1 + 1
    0x20, 0x03, 0x21, 0x00, // local 0 = local 3
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const step_copy_copy_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= local 2
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x01, // local 1 = local 0 + 1
    0x20, 0x01, 0x21, 0x03, // local 3 = local 1
    0x20, 0x03, 0x21, 0x00, // local 0 = local 3
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const second_temp_exit_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x01, // local 1 = local 0 + 1
    0x20, 0x01, 0x21, 0x03, // local 3 = local 1
    0x20, 0x03, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 3 >= local 2
    0x20, 0x03, 0x21, 0x00, // local 0 = local 3
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const opposite_temp_steps_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= local 2
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x01, // local 1 = local 0 + 1
    0x20, 0x01, 0x41, 0x7f, 0x6a, 0x21, 0x03, // local 3 = local 1 - 1
    0x20, 0x03, 0x21, 0x00, // local 0 = local 3
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

const stale_temp_chain_loop = moduleWithBody(&[_]u8{
    0x02, 0x40, 0x03, 0x40,
    0x20, 0x00, 0x20, 0x02, 0x4f, 0x0d, 0x01, // br_if out if local 0 >= local 2
    0x20, 0x04, 0x21, 0x03, // local 3 = local 4
    0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x04, // local 4 = local 0 + 1
    0x20, 0x03, 0x21, 0x00, // local 0 = local 3: the old local 4
    0x0c, 0x00, 0x0b, 0x0b,
    0x0b,
});

// The profile rules are the other component's job: memory.grow and atomics
// pass here as long as every loop is proven.
const memory_grow_module = [_]u8{
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7f, 0x03,
    0x02, 0x01, 0x00, 0x05, 0x04, 0x01, 0x01, 0x01,
    0x01, 0x0a, 0x08, 0x01, 0x06, 0x00, 0x41, 0x00,
    0x40, 0x00, 0x0b,
};

const atomics_module = moduleWithBody(&[_]u8{ 0xfe, 0x10, 0x00, 0x00, 0x0b });

test "accepts a module with no loops" {
    try checkModule(&ok_module);
}

test "render rejects an unproved loop and the instance recovers" {
    @memcpy(input_buf[0..unbounded_loop.len], &unbounded_loop);
    const rejected = renderOutcome(unbounded_loop.len);
    try std.testing.expectEqual(@as(u1, 1), rejected.failed);
    // moduleWithBody puts the body's local count at 28, so the loop is at 29.
    try std.testing.expectEqual(@as(u32, 29 * FAILURE_MODES + 0), rejected.output_size_or_failure);

    @memcpy(input_buf[0..ok_module.len], &ok_module);
    const accepted = renderOutcome(ok_module.len);
    try std.testing.expectEqual(@as(u1, 0), accepted.failed);
    try std.testing.expectEqual(@as(u32, ok_module.len), accepted.output_size_or_failure);
    try std.testing.expectEqualSlices(u8, &ok_module, input_buf[0..ok_module.len]);
}

test "rejection points at the unproven loop, not an earlier proven one" {
    const module = moduleWithBody(&[_]u8{
        0x02, 0x40, // block
        0x03, 0x40, // loop (proven), at 31
        0x20, 0x00, 0x41, 0x0a, 0x4f, 0x0d, 0x01, // exit when local 0 >= 10
        0x20, 0x00, 0x41, 0x01, 0x6a, 0x21, 0x00, // local 0 += 1
        0x0c, 0x00, 0x0b, 0x0b, // br 0; end loop; end block
        0x02, 0x40, // block, at 51
        0x03, 0x40, // loop (unproven), at 53
        0x0c, 0x00, 0x0b, 0x0b, // br 0; end loop; end block
        0x0b,
    });
    @memcpy(input_buf[0..module.len], &module);
    const rejected = renderOutcome(module.len);
    try std.testing.expectEqual(@as(u1, 1), rejected.failed);
    try std.testing.expectEqual(@as(u32, 53 * FAILURE_MODES), rejected.output_size_or_failure);
    try std.testing.expectEqual(@as(u8, 0x03), module[53]);
}

test "rejection reports a nested loop at its own opcode" {
    const module = moduleWithBody(&[_]u8{
        0x03, 0x40, // outer loop, at 29 (no backedge)
        0x03, 0x40, // inner loop, at 31
        0x0c, 0x00, // br 0
        0x0b, 0x0b,
        0x0b,
    });
    @memcpy(input_buf[0..module.len], &module);
    const rejected = renderOutcome(module.len);
    try std.testing.expectEqual(@as(u32, 31 * FAILURE_MODES), rejected.output_size_or_failure);
}

test "rejection reports a malformed module and a bad header" {
    var truncated = unbounded_loop;
    truncated[25] += 1; // code section claims one more byte than there is
    @memcpy(input_buf[0..truncated.len], &truncated);
    const bad_section = renderOutcome(truncated.len);
    try std.testing.expectEqual(@as(u1, 1), bad_section.failed);
    // The code section starts at 24.
    try std.testing.expectEqual(@as(u32, 24 * FAILURE_MODES + 1), bad_section.output_size_or_failure);

    const not_wasm = "hello wasm";
    @memcpy(input_buf[0..not_wasm.len], not_wasm);
    const bad_header = renderOutcome(not_wasm.len);
    try std.testing.expectEqual(@as(u32, 0 * FAILURE_MODES + 1), bad_header.output_size_or_failure);
}

test "accepts a counter loop with a visible bound" {
    try checkModule(&bounded_counter_loop);
}

test "accepts a signed compare exit" {
    try checkModule(&signed_compare_loop);
}

test "accepts an i64 counter" {
    try checkModule(&i64_counter_loop);
}

test "accepts an itoa-style division shrink" {
    try checkModule(&div_shrink_loop);
}

test "accepts a copy-chain update through a temp local" {
    try checkModule(&copy_chain_loop);
}

test "accepts an exit that leaves via return" {
    try checkModule(&return_exit_loop);
}

test "accepts a compare with an expression operand" {
    try checkModule(&expression_operand_loop);
}

test "accepts a one-sided compare against a computed value" {
    try checkModule(&one_sided_compare_loop);
}

test "accepts a global bound compare" {
    try checkModule(&global_bound_loop);
}

test "accepts a conditional return via the function label" {
    try checkModule(&conditional_return_loop);
}

test "accepts an armed exit chained through an unconditional br" {
    try checkModule(&armed_br_chain_loop);
}

test "accepts an if body that returns as an exit test" {
    try checkModule(&if_return_exit_loop);
}

test "accepts a br_if that skips past a return" {
    try checkModule(&br_if_skip_return_loop);
}

test "accepts a non-negative stride beside a strict increment" {
    try checkModule(&nonneg_stride_loop);
}

test "accepts memory.grow: profile rules are wasm-strict-profile's job" {
    try checkModule(&memory_grow_module);
}

test "accepts atomics: profile rules are wasm-strict-profile's job" {
    try checkModule(&atomics_module);
}

test "accepts a fused add-chain stride" {
    try checkModule(&fused_stride_loop);
}

test "accepts an exit ladder proven by must-exit analysis" {
    try checkModule(&must_exit_ladder_loop);
}

test "rejects a fused weak stride with no strict component" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&fused_weak_alone_loop));
}

test "rejects a non-negative stride with no strict update" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&nonneg_stride_alone_loop));
}

test "rejects a loop with a backedge and no bound" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&unbounded_loop));
}

test "rejects a counter with an unrecognized extra write" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&tainted_counter_loop));
}

test "accepts a counter write followed by a br out of the loop" {
    try checkModule(&exit_path_write_loop);
}

test "rejects a counter write followed by a backedge" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&backedge_write_loop));
}

test "accepts a copy between locals a br_if just proved equal" {
    try checkModule(&shared_cursor_scan);
}

test "rejects the copy when the fall-through proves the locals differ" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&shared_cursor_scan_inverted));
}

test "rejects the copy after a write ends the equality" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&shared_cursor_scan_rewritten));
}

test "rejects an exit-path write to an outer loop's counter" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&exit_path_outer_write_loop));
}

test "accepts a zero test on the counter a local.tee just wrote" {
    try checkModule(&tee_eqz_loop);
}

test "rejects a tee compare that continues while an increasing counter is above its bound" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&tee_backedge_wrong_way_loop));
}

test "accepts a tee compare that continues while a decreasing counter is above its bound" {
    try checkModule(&tee_backedge_loop);
}

test "accepts a step through a temp that the exit tests, across a block end" {
    try checkModule(&temp_step_loop);
}

test "rejects a temp step recorded in only one arm of an if" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&one_arm_temp_loop));
}

test "accepts a counter copied, tested, then stepped from the copy" {
    try checkModule(&copy_step_loop);
}

test "accepts br_if on a bare decreasing local" {
    try checkModule(&bare_local_down_loop);
}

test "rejects br_if on a bare increasing local" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&bare_local_up_loop));
}

test "accepts a counter write on a path that must leave the function" {
    try checkModule(&must_exit_write_loop);
}

test "rejects a counter write that later reaches the backedge" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&later_backedge_write_loop));
}

test "accepts an exit on counter + a local the loop never writes" {
    try checkModule(&invariant_sum_loop);
}

test "rejects an exit on counter + a local the loop also changes" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&moving_sum_loop));
}

test "accepts a branch to an outer loop's header as the inner loop's exit" {
    try checkModule(&continue_outer_exit_loop);
}

test "rejects a branch to an outer loop's header taken while the counter is below its bound" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&continue_outer_wrong_way_loop));
}

test "accepts an if arm that leaves only the inner loop, through nested control flow" {
    try checkModule(&if_arm_leaves_inner_loop);
}

test "rejects an if arm with a path back to the inner loop's header" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&if_arm_may_stay_in_inner_loop));
}

test "accepts a counter write on a path that must leave the inner loop" {
    try checkModule(&inner_exit_write_loop);
}

test "rejects a write to the outer loop's counter on a path that leaves only the inner loop" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&inner_exit_outer_write_loop));
}

test "rejects a counter stepped only on a path that leaves the loop" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&step_on_exit_path_loop));
}

test "accepts a counter write before a br_table whose targets all leave the inner loop" {
    try checkModule(&br_table_exit_write_loop);
}

test "rejects a counter write before a br_table with a target back to the inner loop" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&br_table_continue_write_loop));
}

test "accepts a step teed into a temp and then set on the counter" {
    try checkModule(&tee_temp_step_loop);
}

test "accepts a copy, a step of the copy, then a copy back" {
    try checkModule(&copy_step_copy_loop);
}

test "accepts a step copied through a second temp" {
    try checkModule(&step_copy_copy_loop);
}

test "accepts an exit test on the second temp of a step" {
    try checkModule(&second_temp_exit_loop);
}

test "rejects steps through two temps in opposite directions" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&opposite_temp_steps_loop));
}

test "rejects a temp chain whose middle local was rewritten after the copy" {
    try std.testing.expectError(CheckError.LoopBoundNotProven, checkModule(&stale_temp_chain_loop));
}

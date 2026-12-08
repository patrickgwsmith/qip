//! Loop-bound evidence shared by wasm-bounded-loops and
//! wasm-max-loop-iterations-csv. `analyzeBody` runs the termination proof on
//! one function body; it returns LoopBoundNotProven at the first loop it
//! can't prove. See wasm-bounded-loops.zig for the rules, which mirror
//! `internal/wasminspect` in the Go CLI; keep the two in sync.
//!
//! An extension (`Ext`) may observe the walk without changing the verdict:
//! it sees every instruction after the checker does, can tag exit candidates
//! with the limit they compare against, and is told when each loop starts
//! and ends. wasm-bounded-loops passes `NoExt`, which compiles to nothing.

const std = @import("std");
const wasm_reader = @import("wasm-reader.zig");

const Instr = wasm_reader.Instr;

pub const MAX_DEFINED_FUNCS: usize = 8192;
pub const MAX_CONTROL_DEPTH: usize = 4096;
pub const MAX_LOOP_EVIDENCE: usize = 4096;
pub const MAX_LOOP_COUNTERS: usize = 16384;
const MAX_RECENT_INSTR: usize = 8;
pub const MAX_TRACKED_LOCALS: usize = 512;
const MAX_PENDING: usize = 12;

pub var loop_has_backedge_buf: [MAX_LOOP_EVIDENCE]bool = undefined;
pub var loop_counter_head_buf: [MAX_LOOP_EVIDENCE]i32 = undefined;
pub var loop_counter_local_buf: [MAX_LOOP_COUNTERS]u32 = undefined;
pub var loop_counter_update_buf: [MAX_LOOP_COUNTERS]u8 = undefined;
pub var loop_counter_exit_buf: [MAX_LOOP_COUNTERS]u8 = undefined;
pub var loop_counter_next_buf: [MAX_LOOP_COUNTERS]i32 = undefined;
// Exit directions that count only while a partner local stays unwritten in
// the loop (see BoundCandidate.partner). One partner per counter: later
// different partners are ignored.
pub var loop_counter_partner_buf: [MAX_LOOP_COUNTERS]u32 = undefined;
pub var loop_counter_partner_exit_buf: [MAX_LOOP_COUNTERS]u8 = undefined;
// For extensions: the smallest strict step any update of the counter takes,
// whether some update isn't a pure shrink (division or shift), and the
// tagged limits of its exits.
pub var loop_counter_min_step_buf: [MAX_LOOP_COUNTERS]u64 = undefined;
pub var loop_counter_nonshrink_buf: [MAX_LOOP_COUNTERS]bool = undefined;
// Whether every update steps by exactly loop_counter_min_step_buf.
pub var loop_counter_step_exact_buf: [MAX_LOOP_COUNTERS]bool = undefined;
pub var loop_counter_limit_head_buf: [MAX_LOOP_COUNTERS]i32 = undefined;
pub const MAX_EXIT_LIMITS: usize = 16384;
pub var exit_limit_id_buf: [MAX_EXIT_LIMITS]u32 = undefined;
pub var exit_limit_dir_buf: [MAX_EXIT_LIMITS]u8 = undefined;
pub var exit_limit_next_buf: [MAX_EXIT_LIMITS]i32 = undefined;
var exit_limit_count: usize = 0;
pub var loop_count_current: usize = 0;
var loop_counter_count: usize = 0;
var derived_active_buf: [MAX_TRACKED_LOCALS]bool = undefined;
var derived_src_buf: [MAX_TRACKED_LOCALS]u32 = undefined;
var derived_dir_buf: [MAX_TRACKED_LOCALS]u8 = undefined;
// Instruction stamps (ordinal + 1) for derived facts: when each fact was
// recorded, and when each local was last written. A fact is stale once its
// source is written again; merges drop facts some incoming path never
// recorded (see LoopHandler.dropFactsAfter).
var derived_at_buf: [MAX_TRACKED_LOCALS]u32 = undefined;
var last_write_buf: [MAX_TRACKED_LOCALS]u32 = undefined;
// Locals that may hold an active derived fact, so merges don't scan every
// tracked local.
var derived_listed_buf: [MAX_TRACKED_LOCALS]bool = undefined;
var derived_list_buf: [MAX_TRACKED_LOCALS]u32 = undefined;
var derived_list_len: usize = 0;
var small_nonneg_buf: [MAX_TRACKED_LOCALS]bool = undefined;
var control_stack_buf: [MAX_CONTROL_DEPTH]ControlFrame = undefined;
pub var loop_offset_buf: [MAX_LOOP_EVIDENCE]u32 = undefined;

// Where a rejection points. checkModule moves it forward as it reaches each
// section, function body and loop, so whatever error stops the check is
// reported at the innermost place known to contain it.
pub var fail_offset: u32 = 0;
// Module offset of the function body being analyzed, and of the instruction
// the walk is about to report.
pub var body_base: u32 = 0;
pub var instr_offset: u32 = 0;

// Must-exit prepass state. leave[i] is how many of the enclosing control
// frames, counted from the outermost, some path starting at instruction
// ordinal i may stay inside: every path from i leaves each frame at index
// leave[i] or deeper. 0 means every path leaves the function; the frame
// count at i means nothing is known. A branch back to a loop header leaves
// the frames inside that loop and stays in the loop itself. Computed
// backward per body, then queried by the analysis pass. Functions above
// MAX_BODY_INSTRS degrade gracefully: pre_valid stays false and no must-exit
// evidence is credited.
pub const MAX_BODY_INSTRS: usize = 262144;
// aux values for a branch: the continuation ordinal of a forward target, or
// one of these. A backedge to the loop at frame index t is AUX_BACKEDGE - t.
const AUX_FUNC_LABEL: i32 = -1;
const AUX_BACKEDGE: i32 = -2;
var pre_op_buf: [MAX_BODY_INSTRS]u8 = undefined;
var pre_aux_buf: [MAX_BODY_INSTRS]i32 = undefined;
var pre_else_cont_buf: [MAX_BODY_INSTRS]i32 = undefined;
var pre_site_next_buf: [MAX_BODY_INSTRS]i32 = undefined;
// Open frames before each instruction (a block, loop or if doesn't count
// its own frame). All four hold at most MAX_CONTROL_DEPTH.
var pre_depth_buf: [MAX_BODY_INSTRS]u16 = undefined;
var leave_buf: [MAX_BODY_INSTRS + 1]u16 = undefined;
// For a br/br_if, the leave value of the taken edge.
var taken_leave_buf: [MAX_BODY_INSTRS]u16 = undefined;
// For an if, the leave value of the false edge (the else body, or the code
// after the end when there is no else).
var else_leave_buf: [MAX_BODY_INSTRS]u16 = undefined;
var pre_frame_is_loop: [MAX_CONTROL_DEPTH]bool = undefined;
var pre_frame_if_ord: [MAX_CONTROL_DEPTH]i32 = undefined;
var pre_frame_site_head: [MAX_CONTROL_DEPTH]i32 = undefined;
var pre_valid: bool = false;
var pre_n: usize = 0;

pub const DIR_INC: u8 = 1;
pub const DIR_DEC: u8 = 2;
// A write to the local inside the loop that is not a recognized monotonic
// step. A tainted local cannot prove the loop.
pub const DIR_TAINT: u8 = 4;
// An add of a known non-negative local (a byte load or a masked value). It
// cannot prove progress by itself, but it does not break monotonicity when
// the strict updates all increase.
pub const DIR_WEAK_INC: u8 = 8;

pub const ControlFrame = struct {
    op: u8,
    loop_idx: i32,
    // Derived facts recorded after this stamp miss some path into the
    // frame's end: the earliest branch to the end, an if's false edge, or
    // the then-arm's jump past an else.
    merge_hi: u32 = std.math.maxInt(u32),
    // For an if: the stamp before its arms, and whether it has an else.
    if_at: u32 = 0,
    has_else: bool = false,
    // Exit candidates from conditional branches that target this frame's end.
    // If the code after the end leaves the function, those branches were loop
    // exits even though they never crossed a loop frame.
    pending: [MAX_PENDING]BoundCandidate,
    pending_len: usize,
};

pub const BoundCandidate = struct {
    local: u32,
    direction: u8,
    // An exit test on local + partner (or local - partner) only bounds local
    // when the loop never writes partner. NO_PARTNER when there's none.
    partner: u32 = NO_PARTNER,
    // An extension's tag for the limit this exit compares against, or
    // NO_LIMIT. The proof ignores it.
    limit: u32 = NO_LIMIT,
};

pub const NO_LIMIT: u32 = std.math.maxInt(u32);

pub const NO_PARTNER: u32 = std.math.maxInt(u32);

pub const BoundCandidates = struct {
    // At most 4 direct candidates (a tee of a sum against a local), plus
    // MAX_DERIVED_HOPS derived sources for each.
    items: [12]BoundCandidate = undefined,
    len: usize = 0,
};

const ValueUpdate = struct {
    src: u32,
    dir: u8,
    // The smallest change one update makes, and whether it's a division or
    // shift (x / c, x >> c) rather than an add or subtract.
    step: u64 = 1,
    shrink: bool = false,
};

// What one counter update says about the counter's progress, for
// extensions: the smallest step it takes, whether it always takes exactly
// that step, and whether it is a pure shrink.
pub const StepInfo = struct {
    step: u64 = 1,
    exact: bool = false,
    shrink: bool = false,
};

const CompareKind = enum { none, eq, lt, gt };

pub const CheckError = wasm_reader.Error || error{
    TooDeepControl,
    TooManyLoops,
    TooManyLoopCounters,
    LoopBoundNotProven,
    FunctionCodeMismatch,
    TooManyFunctions,
};

// ---------------------------------------------------------------------------
// Loop-bound evidence. A loop passes when some local has only monotonic
// constant-step updates inside the loop, all in one direction, plus an exit
// comparison in the matching direction. Mirrors internal/wasminspect.
// ---------------------------------------------------------------------------

fn initLoopEvidence() void {
    loop_count_current = 0;
    loop_counter_count = 0;
    exit_limit_count = 0;
}

fn addLoopEvidence() CheckError!u32 {
    if (loop_count_current >= MAX_LOOP_EVIDENCE) return CheckError.TooManyLoops;
    const idx = loop_count_current;
    loop_has_backedge_buf[idx] = false;
    loop_counter_head_buf[idx] = -1;
    loop_count_current += 1;
    return @intCast(idx);
}

fn findLoopCounter(loop_idx: u32, local: u32) ?usize {
    var edge = loop_counter_head_buf[loop_idx];
    while (edge != -1) {
        const i: usize = @intCast(edge);
        if (loop_counter_local_buf[i] == local) return i;
        edge = loop_counter_next_buf[i];
    }
    return null;
}

fn loopCounterSlot(loop_idx: u32, local: u32) CheckError!usize {
    if (findLoopCounter(loop_idx, local)) |idx| return idx;
    if (loop_counter_count >= MAX_LOOP_COUNTERS) return CheckError.TooManyLoopCounters;
    const idx = loop_counter_count;
    loop_counter_local_buf[idx] = local;
    loop_counter_update_buf[idx] = 0;
    loop_counter_exit_buf[idx] = 0;
    loop_counter_partner_buf[idx] = NO_PARTNER;
    loop_counter_partner_exit_buf[idx] = 0;
    loop_counter_min_step_buf[idx] = std.math.maxInt(u64);
    loop_counter_nonshrink_buf[idx] = false;
    loop_counter_step_exact_buf[idx] = true;
    loop_counter_limit_head_buf[idx] = -1;
    loop_counter_next_buf[idx] = loop_counter_head_buf[loop_idx];
    loop_counter_head_buf[loop_idx] = @intCast(idx);
    loop_counter_count += 1;
    return idx;
}

fn markLoopCounterUpdate(loop_idx: u32, local: u32, direction: u8, info: StepInfo) CheckError!void {
    if (direction == 0) return;
    const idx = try loopCounterSlot(loop_idx, local);
    loop_counter_update_buf[idx] |= direction;
    const first = loop_counter_min_step_buf[idx] == std.math.maxInt(u64);
    if (!info.exact or (!first and info.step != loop_counter_min_step_buf[idx])) loop_counter_step_exact_buf[idx] = false;
    if (info.step < loop_counter_min_step_buf[idx]) loop_counter_min_step_buf[idx] = info.step;
    if (!info.shrink) loop_counter_nonshrink_buf[idx] = true;
}

fn markLoopCounterTaint(loop_idx: u32, local: u32) CheckError!void {
    const idx = try loopCounterSlot(loop_idx, local);
    loop_counter_update_buf[idx] |= DIR_TAINT;
}

fn markLoopCounterExit(loop_idx: u32, candidate: BoundCandidate) CheckError!void {
    if (candidate.direction == 0) return;
    const idx = try loopCounterSlot(loop_idx, candidate.local);
    if (candidate.partner == NO_PARTNER) {
        loop_counter_exit_buf[idx] |= candidate.direction;
        // Extra limits past the buffer are dropped: an extension then just
        // has fewer limits to choose from.
        if (candidate.limit != NO_LIMIT and exit_limit_count < MAX_EXIT_LIMITS) {
            const e = exit_limit_count;
            exit_limit_count += 1;
            exit_limit_id_buf[e] = candidate.limit;
            exit_limit_dir_buf[e] = candidate.direction;
            exit_limit_next_buf[e] = loop_counter_limit_head_buf[idx];
            loop_counter_limit_head_buf[idx] = @intCast(e);
        }
        return;
    }
    if (loop_counter_partner_buf[idx] == NO_PARTNER) loop_counter_partner_buf[idx] = candidate.partner;
    if (loop_counter_partner_buf[idx] == candidate.partner) loop_counter_partner_exit_buf[idx] |= candidate.direction;
}

// Whether the loop never writes the local: no step, copy or taint recorded.
pub fn loopLeavesLocalUnwritten(loop_idx: u32, local: u32) bool {
    const idx = findLoopCounter(loop_idx, local) orelse return true;
    return loop_counter_update_buf[idx] == 0;
}

// The direction counter slot i proves loop_idx bounded in (DIR_INC or
// DIR_DEC), or 0 when it doesn't prove it.
pub fn counterBoundDirection(loop_idx: u32, i: usize) u8 {
    const upd = loop_counter_update_buf[i];
    const base = upd & (DIR_INC | DIR_DEC);
    var exits = loop_counter_exit_buf[i];
    const partner = loop_counter_partner_buf[i];
    if (partner != NO_PARTNER and loopLeavesLocalUnwritten(loop_idx, partner)) exits |= loop_counter_partner_exit_buf[i];
    // Untainted, single-direction updates matching an exit direction. A
    // weak non-negative extra step only preserves monotonic increase.
    if ((upd & DIR_TAINT) == 0 and
        (base == DIR_INC or base == DIR_DEC) and
        !((upd & DIR_WEAK_INC) != 0 and base != DIR_INC) and
        (base & exits) != 0) return base;
    return 0;
}

fn loopHasBoundedCounter(loop_idx: u32) bool {
    var edge = loop_counter_head_buf[loop_idx];
    while (edge != -1) {
        const i: usize = @intCast(edge);
        if (counterBoundDirection(loop_idx, i) != 0) return true;
        edge = loop_counter_next_buf[i];
    }
    return false;
}

fn appendTrace(recent: *[MAX_RECENT_INSTR]Instr, recent_len: *usize, instr: Instr) void {
    if (recent_len.* < MAX_RECENT_INSTR) {
        recent[recent_len.*] = instr;
        recent_len.* += 1;
        return;
    }
    var i: usize = 1;
    while (i < MAX_RECENT_INSTR) : (i += 1) {
        recent[i - 1] = recent[i];
    }
    recent[MAX_RECENT_INSTR - 1] = instr;
}

fn traceLocalGet(t: Instr) ?u32 {
    if (t.op != 0x20 or !t.has_imm or t.imm < 0) return null;
    return @intCast(t.imm);
}

fn traceLocalTee(t: Instr) ?u32 {
    if (t.op != 0x22 or !t.has_imm or t.imm < 0) return null;
    return @intCast(t.imm);
}

fn traceConst(t: Instr) ?i64 {
    if ((t.op != 0x41 and t.op != 0x42) or !t.has_imm) return null; // i32.const, i64.const
    return t.imm;
}

// Whether the instruction pushes exactly one value and pops none, so it
// forms a complete compare operand on its own: local.get, global.get, or a
// constant.
fn traceSinglePushOperand(t: Instr) bool {
    if (t.op == 0x20 or t.op == 0x23) return t.has_imm; // local.get, global.get
    return traceConst(t) != null;
}

fn counterDirection(is_add: bool, delta: i64) ?u8 {
    if (delta == 0) return null;
    if (is_add == (delta > 0)) return DIR_INC;
    return DIR_DEC;
}

// Updates that strictly shrink a value's magnitude toward zero each
// iteration, such as the x = x / 10 in itoa-style loops. i32.shr_s is
// excluded: shifting a negative value right saturates at -1.
fn shrinkDirection(op: u8, c: i64) ?u8 {
    switch (op) {
        0x6d, 0x6e, 0x7f, 0x80 => { // i32.div_s/div_u, i64.div_s/div_u
            if (c >= 2 or c <= -2) return DIR_DEC;
        },
        0x76 => { // i32.shr_u; shift counts are taken modulo the bit width
            if ((c & 31) >= 1) return DIR_DEC;
        },
        0x88 => { // i64.shr_u
            if ((c & 63) >= 1) return DIR_DEC;
        },
        else => {},
    }
    return null;
}

fn detectCounterUpdate(recent: []const Instr, set_local: u32) ?u8 {
    const vu = detectValueUpdate(recent) orelse return null;
    if (vu.src != set_local) return null;
    return vu.dir;
}

// Recognizes a value on top of the stack computed as a monotonic step from a
// local: local.get X; const C; add/sub/div/shr_u.
fn detectValueUpdate(recent: []const Instr) ?ValueUpdate {
    if (recent.len < 3) return null;
    const a = recent[recent.len - 3];
    const b = recent[recent.len - 2];
    const op = recent[recent.len - 1];

    const is_add = op.op == 0x6a or op.op == 0x7c; // i32.add, i64.add
    const is_sub = op.op == 0x6b or op.op == 0x7d; // i32.sub, i64.sub

    if (traceLocalGet(a)) |local| {
        if (traceConst(b)) |c| {
            if (is_add or is_sub) {
                const dir = counterDirection(is_add, c) orelse return null;
                return .{ .src = local, .dir = dir, .step = @abs(c) };
            }
            const dir = shrinkDirection(op.op, c) orelse return null;
            return .{ .src = local, .dir = dir, .shrink = true };
        }
    }
    if (is_add) {
        if (traceConst(a)) |c| {
            if (traceLocalGet(b)) |local| {
                const dir = counterDirection(true, c) orelse return null;
                return .{ .src = local, .dir = dir, .step = @abs(c) };
            }
        }
    }
    return null;
}

const LocalPair = struct { a: u32, b: u32 };

// Matches a condition that compares two locals directly:
// local.get A; local.get B; i32.eq/i32.ne/i64.eq/i64.ne. `ne` selects which
// comparison to match. The two gets are complete operands because each
// pushes one value and pops none.
fn detectLocalEquality(recent: []const Instr, ne: bool) ?LocalPair {
    if (recent.len < 3) return null;
    const op = recent[recent.len - 1].op;
    const want: [2]u8 = if (ne) .{ 0x47, 0x52 } else .{ 0x46, 0x51 };
    if (op != want[0] and op != want[1]) return null;
    const a = traceLocalGet(recent[recent.len - 3]) orelse return null;
    const b = traceLocalGet(recent[recent.len - 2]) orelse return null;
    if (a == b) return null;
    return .{ .a = a, .b = b };
}

// Matches local.get A; local.get B; i32.add/i64.add (or sub) as one
// operand. For add either local moves the sum the same way; for sub only A.
const LocalSum = struct { a: u32, b: u32, is_add: bool };

fn detectLocalSum(recent: []const Instr) ?LocalSum {
    if (recent.len < 3) return null;
    const op = recent[recent.len - 1].op;
    const is_add = op == 0x6a or op == 0x7c;
    const is_sub = op == 0x6b or op == 0x7d;
    if (!is_add and !is_sub) return null;
    const a = traceLocalGet(recent[recent.len - 3]) orelse return null;
    const b = traceLocalGet(recent[recent.len - 2]) orelse return null;
    if (a == b) return null;
    return .{ .a = a, .b = b, .is_add = is_add };
}

// Adds partnered candidates for a sum operand: each moving local, provided
// the other stays unwritten in the loop.
fn pushSumCandidates(out: *BoundCandidates, kind: CompareKind, sum: LocalSum, on_right: bool, branch_back: bool) void {
    const a = oneSidedBoundCandidates(kind, sum.a, on_right, branch_back);
    if (a.len == 1 and out.len < out.items.len) {
        out.items[out.len] = .{ .local = sum.a, .direction = a.items[0].direction, .partner = sum.b };
        out.len += 1;
    }
    if (!sum.is_add) return;
    const b = oneSidedBoundCandidates(kind, sum.b, on_right, branch_back);
    if (b.len == 1 and out.len < out.items.len) {
        out.items[out.len] = .{ .local = sum.b, .direction = b.items[0].direction, .partner = sum.a };
        out.len += 1;
    }
}

fn isEqualPair(pair: ?LocalPair, x: u32, y: u32) bool {
    const p = pair orelse return false;
    return (p.a == x and p.b == y) or (p.a == y and p.b == x);
}

// The local whose value is on top of the stack: one just read, or one just
// written by local.tee, as in `local.tee T (X + 1); local.set X`.
fn copySourceLocal(recent: []const Instr) ?u32 {
    if (recent.len == 0) return null;
    const last = recent[recent.len - 1];
    return traceLocalTee(last) orelse traceLocalGet(last);
}

// How many copies and steps are followed back from a temp to the local it
// came from, as in `t = i; u = t + 1; i = u`.
const MAX_DERIVED_HOPS: usize = 2;

// ---------------------------------------------------------------------------
// Fused add chains: LLVM merges split stride updates back into a single
// expression such as (X + load8(p)) + 1. The chain walk is iterative — this
// checker holds itself to the strict profile it enforces.
// ---------------------------------------------------------------------------

const AddChain = struct {
    local_count: usize = 0,
    local: u32 = 0,
    pos_const: usize = 0,
    neg_const: usize = 0,
    nonneg: usize = 0,
    other: usize = 0,
};

// The stack effect of instructions the fused-chain walk may skip over.
fn operandNetPush(op: u8) ?struct { pops: usize, pushes: usize } {
    return switch (op) {
        0x20, 0x23, 0x41, 0x42, 0x43, 0x44 => .{ .pops = 0, .pushes = 1 }, // local.get, global.get, constants
        0x28...0x35 => .{ .pops = 1, .pushes = 1 }, // loads
        0x45, 0x50, 0x22 => .{ .pops = 1, .pushes = 1 }, // eqz, local.tee
        0x67...0x69, 0x79...0x7b => .{ .pops = 1, .pushes = 1 }, // clz/ctz/popcnt
        0xa7, 0xac, 0xad, 0xc0...0xc4 => .{ .pops = 1, .pushes = 1 }, // wrap/extend
        0x46...0x4f, 0x51...0x5a => .{ .pops = 2, .pushes = 1 }, // compares
        0x6a...0x78, 0x7c...0x8a => .{ .pops = 2, .pushes = 1 }, // binary arithmetic
        0x1b => .{ .pops = 3, .pushes = 1 }, // select
        else => null,
    };
}

// Finds the first instruction of the self-contained operand whose last
// instruction is recent[e], by walking the stack effect backward.
fn operandStart(recent: []const Instr, e: isize) ?isize {
    var needed: isize = 1;
    var j = e;
    while (needed > 0) {
        if (j < 0) return null;
        const effect = operandNetPush(recent[@intCast(j)].op) orelse return null;
        needed = needed - @as(isize, @intCast(effect.pushes)) + @as(isize, @intCast(effect.pops));
        j -= 1;
    }
    return j + 1;
}

fn collectAddChain(recent: []const Instr, e: isize, chain: *AddChain) bool {
    var pending: usize = 1;
    var i = e;
    while (pending > 0) {
        if (i < 0) return false;
        const t = recent[@intCast(i)];
        switch (t.op) {
            0x6a, 0x7c => { // add: flatten, one node becomes two operands
                pending += 1;
                i -= 1;
            },
            0x6b, 0x7d => { // sub: only with a constant subtrahend, sign-flipped
                if (i < 1) return false;
                const c = traceConst(recent[@intCast(i - 1)]) orelse return false;
                if (c > 0) {
                    chain.neg_const += 1;
                } else if (c < 0) {
                    chain.pos_const += 1;
                }
                pending += 1; // minuend still pending; subtrahend consumed here
                i -= 2;
            },
            0x20 => { // local.get leaf
                if (!t.has_imm) return false;
                if (chain.local_count == 0) {
                    chain.local = @intCast(t.imm);
                } else if (chain.local != @as(u32, @intCast(t.imm))) {
                    chain.other += 1;
                }
                chain.local_count += 1;
                pending -= 1;
                i -= 1;
            },
            0x41, 0x42 => { // constant leaf
                if (!t.has_imm) return false;
                if (t.imm > 0) {
                    chain.pos_const += 1;
                } else if (t.imm < 0) {
                    chain.neg_const += 1;
                }
                pending -= 1;
                i -= 1;
            },
            0x2d, 0x2f => { // load8_u/load16_u leaf: non-negative narrow value
                const start = operandStart(recent, i - 1) orelse return false;
                chain.nonneg += 1;
                pending -= 1;
                i = start - 1;
            },
            0x71 => { // and leaf: non-negative if either side is a const >= 0
                const right_start = operandStart(recent, i - 1) orelse return false;
                const left_start = operandStart(recent, right_start - 1) orelse return false;
                const rc = traceConst(recent[@intCast(i - 1)]);
                const lc = traceConst(recent[@intCast(right_start - 1)]);
                const r_nonneg = if (rc) |c| c >= 0 else false;
                const l_nonneg = if (lc) |c| c >= 0 else false;
                if (r_nonneg or l_nonneg) {
                    chain.nonneg += 1;
                } else {
                    chain.other += 1;
                }
                pending -= 1;
                i = left_start - 1;
            },
            else => return false,
        }
    }
    return true;
}

const FusedUpdate = struct {
    dir: u8,
    weak: bool,
};

// Recognizes a monotonic step written as one fused expression: exactly one
// occurrence of the stored local plus positive constants and non-negative
// narrow values (strict increase), only negative constants (strict
// decrease), or only non-negative values (weak increase).
fn detectFusedUpdate(recent: []const Instr, set_local: u32) ?FusedUpdate {
    if (recent.len < 3) return null;
    const top = recent[recent.len - 1];
    if (top.op != 0x6a and top.op != 0x7c and top.op != 0x6b and top.op != 0x7d) return null;
    var chain = AddChain{};
    if (!collectAddChain(recent, @intCast(recent.len - 1), &chain)) return null;
    if (chain.other != 0 or chain.local_count != 1 or chain.local != set_local) return null;
    if (chain.pos_const > 0 and chain.neg_const == 0) {
        return .{ .dir = DIR_INC, .weak = false };
    }
    if (chain.neg_const > 0 and chain.pos_const == 0 and chain.nonneg == 0) {
        return .{ .dir = DIR_DEC, .weak = false };
    }
    if (chain.pos_const == 0 and chain.neg_const == 0 and chain.nonneg > 0) {
        return .{ .dir = DIR_INC, .weak = true };
    }
    return null;
}

// Matches local.get X; local.get T; i32.add (either operand order) storing
// back into X, where T is known non-negative.
fn detectNonnegLocalStep(recent: []const Instr, set_local: u32) bool {
    if (recent.len < 3) return false;
    const a = recent[recent.len - 3];
    const b = recent[recent.len - 2];
    const op = recent[recent.len - 1];
    if (op.op != 0x6a and op.op != 0x7c) return false; // i32.add, i64.add
    const a_local = traceLocalGet(a) orelse return false;
    const b_local = traceLocalGet(b) orelse return false;
    if (a_local == set_local and b_local < MAX_TRACKED_LOCALS and small_nonneg_buf[b_local]) return true;
    if (b_local == set_local and a_local < MAX_TRACKED_LOCALS and small_nonneg_buf[a_local]) return true;
    return false;
}

// Whether the value about to be stored is known non-negative and far below
// the wrap boundary: a narrow load or a mask by a non-negative constant.
fn isSmallNonnegSource(recent: []const Instr) bool {
    if (recent.len == 0) return false;
    const last = recent[recent.len - 1];
    switch (last.op) {
        0x2d, 0x2f => return true, // i32.load8_u, i32.load16_u
        0x71 => { // i32.and with a non-negative constant on either side
            if (recent.len >= 2) {
                if (traceConst(recent[recent.len - 2])) |c| {
                    if (c >= 0) return true;
                }
            }
            if (recent.len >= 3) {
                if (traceConst(recent[recent.len - 3])) |c| {
                    if (c >= 0) return true;
                }
            }
            return false;
        },
        else => return false,
    }
}

fn compareKindOf(op: u8) CompareKind {
    return switch (op) {
        0x46, 0x47, 0x51, 0x52 => .eq, // i32.eq/ne, i64.eq/ne
        0x48, 0x49, 0x4c, 0x4d, 0x53, 0x54, 0x57, 0x58 => .lt, // i32/i64 lt_s/lt_u/le_s/le_u
        0x4a, 0x4b, 0x4e, 0x4f, 0x55, 0x56, 0x59, 0x5a => .gt, // i32/i64 gt_s/gt_u/ge_s/ge_u
        else => .none,
    };
}

fn pushCandidate(out: *BoundCandidates, local: u32, direction: u8) void {
    if (direction == 0 or out.len >= out.items.len) return;
    out.items[out.len] = .{ .local = local, .direction = direction };
    out.len += 1;
}

fn chooseBoundDirection(exit_direction: u8, branch_back: bool) u8 {
    if (!branch_back) return exit_direction;
    return switch (exit_direction) {
        DIR_INC => DIR_DEC,
        DIR_DEC => DIR_INC,
        else => exit_direction,
    };
}

fn oneSidedBoundCandidates(kind: CompareKind, local: u32, local_on_right: bool, branch_back: bool) BoundCandidates {
    var out = BoundCandidates{};
    switch (kind) {
        .eq => pushCandidate(&out, local, DIR_INC | DIR_DEC),
        .lt, .gt => {
            var exit: u8 = DIR_DEC;
            if ((kind == .lt) == local_on_right) exit = DIR_INC;
            pushCandidate(&out, local, chooseBoundDirection(exit, branch_back));
        },
        .none => {},
    }
    return out;
}

fn compareBoundCandidates(kind: CompareKind, left: u32, right: u32, branch_back: bool) BoundCandidates {
    var out = BoundCandidates{};
    switch (kind) {
        .eq => {
            pushCandidate(&out, left, DIR_INC | DIR_DEC);
            pushCandidate(&out, right, DIR_INC | DIR_DEC);
        },
        .gt => {
            pushCandidate(&out, left, chooseBoundDirection(DIR_INC, branch_back));
            pushCandidate(&out, right, chooseBoundDirection(DIR_DEC, branch_back));
        },
        .lt => {
            pushCandidate(&out, left, chooseBoundDirection(DIR_DEC, branch_back));
            pushCandidate(&out, right, chooseBoundDirection(DIR_INC, branch_back));
        },
        .none => {},
    }
    return out;
}

fn detectBoundCandidates(recent: []const Instr, branch_back: bool) BoundCandidates {
    var out = BoundCandidates{};
    if (recent.len < 2) return out;

    const last = recent[recent.len - 1];
    const prev = recent[recent.len - 2];
    if (last.op == 0x45 or last.op == 0x50) { // i32.eqz, i64.eqz
        if (branch_back) return out;
        // local.get X or local.tee X: either way the tested value is X.
        if (traceLocalGet(prev) orelse traceLocalTee(prev)) |local| pushCandidate(&out, local, DIR_DEC);
        return out;
    }
    const kind = compareKindOf(last.op);
    if (kind == .none) return out;

    if (recent.len >= 3) {
        const left = recent[recent.len - 3];
        const right = recent[recent.len - 2];
        const left_local = traceLocalGet(left);
        const right_local = traceLocalGet(right);
        if (left_local) |left_l| {
            if (right_local) |right_l| return compareBoundCandidates(kind, left_l, right_l, branch_back);
            if (traceSinglePushOperand(right)) return oneSidedBoundCandidates(kind, left_l, false, branch_back);
        }
        if (right_local) |right_l| {
            if (traceSinglePushOperand(left)) return oneSidedBoundCandidates(kind, right_l, true, branch_back);
        }
    }

    // Left operand as a monotonic expression of a local, such as
    // local.get i; i32.const 4; i32.add; local.get n; i32.gt_u. The three
    // instructions form one complete operand (two pushes, one pop-2-push-1),
    // so the single-push instruction after them must be the right operand.
    if (recent.len >= 5) {
        const right = recent[recent.len - 2];
        if (traceSinglePushOperand(right)) {
            if (detectValueUpdate(recent[0 .. recent.len - 2])) |vu| {
                if (traceLocalGet(right)) |right_l| return compareBoundCandidates(kind, vu.src, right_l, branch_back);
                return oneSidedBoundCandidates(kind, vu.src, false, branch_back);
            }
        }
    }

    // Left operand as a sum of two locals, as in `while (i + len <= n)`:
    // local.get i; local.get len; i32.add; local.get n; i32.gt_u.
    if (recent.len >= 5 and traceSinglePushOperand(recent[recent.len - 2])) {
        if (detectLocalSum(recent[0 .. recent.len - 2])) |sum| {
            if (traceLocalGet(recent[recent.len - 2])) |right_l| {
                const r = oneSidedBoundCandidates(kind, right_l, true, branch_back);
                if (r.len == 1) pushCandidate(&out, right_l, r.items[0].direction);
            }
            pushSumCandidates(&out, kind, sum, false, branch_back);
            return out;
        }
    }
    // The same sum kept in a temp: local.get i; local.get len; i32.add;
    // local.tee t; local.get n; i32.gt_u.
    if (recent.len >= 6 and traceLocalTee(recent[recent.len - 3]) != null and traceSinglePushOperand(recent[recent.len - 2])) {
        if (detectLocalSum(recent[0 .. recent.len - 3])) |sum| {
            const t = traceLocalTee(recent[recent.len - 3]).?;
            if (traceLocalGet(recent[recent.len - 2])) |right_l| {
                out = compareBoundCandidates(kind, t, right_l, branch_back);
            } else {
                out = oneSidedBoundCandidates(kind, t, false, branch_back);
            }
            pushSumCandidates(&out, kind, sum, false, branch_back);
            return out;
        }
    }

    // A local.tee T ending an operand leaves T's new value as that operand,
    // as in the bottom-tested shapes LLVM emits after an update:
    //   local.get i; i32.const -1; i32.add; local.tee i; local.get bound; i32.gt_u
    //   local.get bound; local.get i; i32.const 1; i32.add; local.tee i; i32.ne
    if (recent.len >= 3) {
        if (traceLocalTee(recent[recent.len - 3])) |t| {
            const right = recent[recent.len - 2];
            if (traceSinglePushOperand(right)) {
                if (traceLocalGet(right)) |right_l| return compareBoundCandidates(kind, t, right_l, branch_back);
                return oneSidedBoundCandidates(kind, t, false, branch_back);
            }
        }
    }
    if (traceLocalTee(prev)) |t| {
        // The left operand is complete when the instruction before the
        // right operand pushes one value and pops none.
        if (operandStart(recent, @intCast(recent.len - 2))) |start| {
            if (start >= 1 and traceSinglePushOperand(recent[@intCast(start - 1)])) {
                if (traceLocalGet(recent[@intCast(start - 1)])) |left_l| return compareBoundCandidates(kind, left_l, t, branch_back);
                return oneSidedBoundCandidates(kind, t, true, branch_back);
            }
        }
        // Whatever the left operand is, an ordered compare still bounds T
        // from the right (see the one-sided fallback below).
        if (kind != .eq) return oneSidedBoundCandidates(kind, t, true, branch_back);
        return out;
    }

    // Right operand as a monotonic expression of a local: the three
    // instructions before the compare form the complete right operand.
    if (recent.len >= 4) {
        if (detectValueUpdate(recent[0 .. recent.len - 1])) |vu| {
            return oneSidedBoundCandidates(kind, vu.src, true, branch_back);
        }
    }

    // One-sided fallback: a lone local.get directly before a binary compare
    // must be the complete right operand, whatever produced the left operand.
    // The mirror case (visible left, computed right) is not safe: the
    // instruction at recent[-3] may be part of the right operand's
    // computation, such as the address feeding a load. Ordered compares only;
    // an equality test against an unknown, possibly moving value says nothing
    // about termination.
    if (kind != .eq) {
        if (traceLocalGet(prev)) |right_local| {
            return oneSidedBoundCandidates(kind, right_local, true, branch_back);
        }
    }
    return out;
}

// Bound candidates for an if or br_if condition. Besides the compares that
// detectBoundCandidates matches, a bare local.get X or local.tee X is the
// test X != 0; inverted it is X == 0, an exit for a decreasing X, as in
// `while (n != 0) : (n -= 1)`. Not for br_table, whose operand is an index.
fn detectConditionCandidates(recent: []const Instr, branch_back: bool) BoundCandidates {
    var out = BoundCandidates{};
    if (recent.len >= 1) {
        const last = recent[recent.len - 1];
        if (traceLocalGet(last) orelse traceLocalTee(last)) |local| {
            if (branch_back) pushCandidate(&out, local, DIR_DEC);
            return out;
        }
    }
    return detectBoundCandidates(recent, branch_back);
}

fn markActiveLoopCounterUpdate(control_stack: []const ControlFrame, local: u32, direction: u8, info: StepInfo) CheckError!void {
    if (direction == 0) return;
    for (control_stack) |frame| {
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        try markLoopCounterUpdate(@intCast(frame.loop_idx), local, direction, info);
    }
}

fn markActiveLoopCounterTaint(control_stack: []const ControlFrame, local: u32) CheckError!void {
    for (control_stack) |frame| {
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        try markLoopCounterTaint(@intCast(frame.loop_idx), local);
    }
}

fn markActiveLoopCounterWeakInc(control_stack: []const ControlFrame, local: u32) CheckError!void {
    for (control_stack) |frame| {
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        const idx = try loopCounterSlot(@intCast(frame.loop_idx), local);
        loop_counter_update_buf[idx] |= DIR_WEAK_INC;
        loop_counter_step_exact_buf[idx] = false;
    }
}

fn markBranchLoopEvidence(control_stack: []ControlFrame, depth: u32, exit_candidates: BoundCandidates, continue_candidates: BoundCandidates) CheckError!void {
    if (depth >= control_stack.len) {
        // A branch to the implicit function label is a conditional return,
        // exiting every open loop.
        if (depth == control_stack.len) {
            try applyArmedExits(control_stack, exit_candidates.items[0..exit_candidates.len]);
        }
        return;
    }
    const target_index = control_stack.len - 1 - @as(usize, @intCast(depth));
    const target = &control_stack[target_index];
    if (target.op == 0x03) {
        if (target.loop_idx >= 0) {
            const loop_idx: u32 = @intCast(target.loop_idx);
            loop_has_backedge_buf[loop_idx] = true;
            var i: usize = 0;
            while (i < continue_candidates.len) : (i += 1) try markLoopCounterExit(loop_idx, continue_candidates.items[i]);
        }
    }

    // The branch leaves every loop nested inside its target, whether the
    // target is a block's end or an outer loop's header (a `continue`).
    var i = control_stack.len;
    while (i > target_index + 1) {
        i -= 1;
        const frame = control_stack[i];
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        const loop_idx: u32 = @intCast(frame.loop_idx);
        var j: usize = 0;
        while (j < exit_candidates.len) : (j += 1) try markLoopCounterExit(loop_idx, exit_candidates.items[j]);
    }

    if (target.op == 0x03) return;
    var j: usize = 0;
    while (j < exit_candidates.len) : (j += 1) {
        if (target.pending_len >= MAX_PENDING) break;
        target.pending[target.pending_len] = exit_candidates.items[j];
        target.pending_len += 1;
    }
}

fn applyArmedExits(control_stack: []const ControlFrame, candidates: []const BoundCandidate) CheckError!void {
    if (candidates.len == 0) return;
    for (control_stack) |frame| {
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        for (candidates) |candidate| {
            try markLoopCounterExit(@intCast(frame.loop_idx), candidate);
        }
    }
}

// Follows an unconditional branch taken while armed exit candidates are
// live. Loops the branch crosses are exited by the armed path; a forward
// target inherits the candidates so multi-hop exit ladders (block end, br
// out, another block end, return) keep their evidence.
fn transferArmedOnBr(control_stack: []ControlFrame, depth: u32, armed: []const BoundCandidate) CheckError!void {
    if (armed.len == 0) return;
    if (depth >= control_stack.len) {
        try applyArmedExits(control_stack, armed);
        return;
    }
    const target_index = control_stack.len - 1 - @as(usize, @intCast(depth));
    var i = control_stack.len;
    while (i > target_index + 1) {
        i -= 1;
        const frame = control_stack[i];
        if (frame.op != 0x03 or frame.loop_idx < 0) continue;
        for (armed) |candidate| {
            try markLoopCounterExit(@intCast(frame.loop_idx), candidate);
        }
    }
    const target = &control_stack[target_index];
    if (target.op != 0x03) {
        for (armed) |candidate| {
            if (target.pending_len >= MAX_PENDING) break;
            target.pending[target.pending_len] = candidate;
            target.pending_len += 1;
        }
    }
}

// ---------------------------------------------------------------------------
// Must-exit prepass: resolve every forward branch to its continuation
// ordinal, then compute the leave values backward. Structured control flow
// makes one reverse pass sufficient: every edge except loop backedges points
// forward, and a backedge's value is known from its target alone.
// ---------------------------------------------------------------------------

const PrepassHandler = struct {
    count: usize = 0,
    frames_len: usize = 0,
    too_big: bool = false,
    // The br_table whose targets are arriving.
    table_ord: usize = 0,

    pub fn onInstr(self: *PrepassHandler, instr: Instr) CheckError!void {
        if (self.too_big) return;
        if (self.count >= MAX_BODY_INSTRS) {
            self.too_big = true;
            return;
        }
        const ord = self.count;
        self.count += 1;
        pre_op_buf[ord] = instr.op;
        pre_aux_buf[ord] = 0;
        pre_depth_buf[ord] = @intCast(self.frames_len);
        switch (instr.op) {
            0x02, 0x03, 0x04 => {
                if (self.frames_len >= MAX_CONTROL_DEPTH) return CheckError.TooDeepControl;
                pre_frame_is_loop[self.frames_len] = instr.op == 0x03;
                pre_frame_if_ord[self.frames_len] = if (instr.op == 0x04) @intCast(ord) else -1;
                pre_frame_site_head[self.frames_len] = -1;
                if (instr.op == 0x04) pre_else_cont_buf[ord] = -1;
                self.frames_len += 1;
            },
            0x05 => {
                // The then-arm jumps from here to after the if's end; the
                // if's false edge enters the else body at ord + 1.
                if (self.frames_len > 0) {
                    const top = self.frames_len - 1;
                    if (pre_frame_if_ord[top] >= 0) {
                        pre_else_cont_buf[@intCast(pre_frame_if_ord[top])] = @intCast(ord + 1);
                        pre_site_next_buf[ord] = pre_frame_site_head[top];
                        pre_frame_site_head[top] = @intCast(ord);
                    }
                }
            },
            0x0b => {
                if (self.frames_len == 0) return;
                self.frames_len -= 1;
                const top = self.frames_len;
                var site = pre_frame_site_head[top];
                while (site >= 0) {
                    const s: usize = @intCast(site);
                    const next = pre_site_next_buf[s];
                    pre_aux_buf[s] = @intCast(ord + 1);
                    site = next;
                }
                if (pre_frame_if_ord[top] >= 0) {
                    const if_ord: usize = @intCast(pre_frame_if_ord[top]);
                    if (pre_else_cont_buf[if_ord] < 0) pre_else_cont_buf[if_ord] = @intCast(ord + 1);
                }
            },
            0x0c, 0x0d => {
                const depth: usize = @intCast(instr.imm);
                if (depth >= self.frames_len) {
                    pre_aux_buf[ord] = AUX_FUNC_LABEL;
                } else {
                    const target = self.frames_len - 1 - depth;
                    if (pre_frame_is_loop[target]) {
                        pre_aux_buf[ord] = AUX_BACKEDGE - @as(i32, @intCast(target));
                    } else {
                        pre_site_next_buf[ord] = pre_frame_site_head[target];
                        pre_frame_site_head[target] = @intCast(ord);
                    }
                }
            },
            // br_table: its targets arrive next
            0x0e => self.table_ord = ord,
            else => {},
        }
    }

    // Targets aren't resolved to their continuations. Each one at least
    // leaves the frames inside its target, so the table's leave value is
    // the largest of those.
    pub fn onBrTableTarget(self: *PrepassHandler, depth: u32) CheckError!void {
        if (self.too_big) return;
        if (depth < self.frames_len) {
            const table_leave: i32 = @intCast(self.frames_len - depth);
            if (table_leave > pre_aux_buf[self.table_ord]) pre_aux_buf[self.table_ord] = table_leave;
        }
    }
};

fn branchEdgeLeave(aux: i32) u16 {
    if (aux == AUX_FUNC_LABEL) return 0;
    // Stays in the target loop, leaves every frame inside it.
    if (aux <= AUX_BACKEDGE) return @intCast(AUX_BACKEDGE - aux + 1);
    return leave_buf[@intCast(aux)];
}

fn finishBodyExit(n: usize) void {
    leave_buf[n] = 0; // falling off the final end returns
    var i = n;
    while (i > 0) {
        i -= 1;
        taken_leave_buf[i] = 0;
        else_leave_buf[i] = 0;
        const depth = pre_depth_buf[i];
        switch (pre_op_buf[i]) {
            0x00, 0x0f => leave_buf[i] = 0, // unreachable, return
            0x0c => { // br
                taken_leave_buf[i] = branchEdgeLeave(pre_aux_buf[i]);
                leave_buf[i] = taken_leave_buf[i];
            },
            0x0d => { // br_if: both edges
                taken_leave_buf[i] = branchEdgeLeave(pre_aux_buf[i]);
                leave_buf[i] = @max(taken_leave_buf[i], leave_buf[i + 1]);
            },
            0x0e => leave_buf[i] = @intCast(pre_aux_buf[i]), // br_table
            0x04 => { // if: both edges
                const else_cont = pre_else_cont_buf[i];
                else_leave_buf[i] = if (else_cont >= 0) leave_buf[@intCast(else_cont)] else depth;
                leave_buf[i] = @min(@max(leave_buf[i + 1], else_leave_buf[i]), depth);
            },
            0x05 => { // else marker: the then-arm's jump to after the end
                leave_buf[i] = if (pre_aux_buf[i] > 0) leave_buf[@intCast(pre_aux_buf[i])] else depth;
            },
            // block, loop: its own frame isn't open here yet
            0x02, 0x03 => leave_buf[i] = @min(leave_buf[i + 1], depth),
            else => leave_buf[i] = leave_buf[i + 1],
        }
    }
    pre_n = n;
}

// How many of control_len open frames a path may stay inside: after the
// instruction at ord, on a br/br_if's taken edge, and on an if's false edge.
// Without a prepass nothing is known, so every frame stays live.
fn preLeaveAfter(ord: usize, control_len: usize) usize {
    if (!pre_valid or ord + 1 > pre_n) return control_len;
    return @min(leave_buf[ord + 1], control_len);
}

fn preTakenLeave(ord: usize, control_len: usize) usize {
    if (!pre_valid or ord >= pre_n) return control_len;
    return @min(taken_leave_buf[ord], control_len);
}

fn preElseLeave(ord: usize, control_len: usize) usize {
    if (!pre_valid or ord >= pre_n) return control_len;
    return @min(else_leave_buf[ord], control_len);
}

// ---------------------------------------------------------------------------
// The per-function analysis, driven by lib/wasm-reader's body walk.
// ---------------------------------------------------------------------------

// Extension hooks, all optional to act on. `afterInstr` sees each
// instruction once the proof has processed it, with its ordinal in the body.
// `tag` may set the `limit` of exit candidates built from the condition about
// to be consumed. `loopStart` and `loopEnd` bracket each loop; `loopEnd` is
// only called for loops the proof accepted.
pub const NoExt = struct {
    pub inline fn afterInstr(_: *NoExt, _: Instr, _: usize) CheckError!void {}
    pub inline fn brTableTarget(_: *NoExt, _: u32) void {}
    pub inline fn tag(_: *NoExt, _: *BoundCandidates) void {}
    pub inline fn loopStart(_: *NoExt, _: u32) void {}
    pub inline fn loopEnd(_: *NoExt, _: u32) CheckError!void {}
};

pub fn LoopHandler(comptime Ext: type) type {
    return struct {
        const Self = @This();
        ext: *Ext,
        control_len: usize = 0,
        ord: usize = 0,
        recent: [MAX_RECENT_INSTR]Instr = undefined,
        recent_len: usize = 0,
        // armed carries a just-ended block's pending exit candidates, an if
        // condition, or a br_if's inverted condition. If control then leaves the
        // function before any other control flow, those candidates were exits.
        armed: [MAX_PENDING]BoundCandidate = undefined,
        armed_len: usize = 0,
        // Candidates stashed by a br_table instruction for its target events.
        table_exit: BoundCandidates = .{},
        table_continue: BoundCandidates = .{},
        // A local.set's taint, deferred by one instruction. If the next
        // instruction is an unconditional br or a return, the write is on an exit
        // path, as in the `i = n` copy LLVM emits before leaving a scan loop, and
        // it can't reach another iteration of the loops that branch leaves. Only
        // the frames the branch stays inside are tainted.
        pending_taint: ?u32 = null,
        // How many frames that write can reach another iteration of.
        pending_taint_live: usize = 0,
        // Two locals known to hold equal values on the current straight-line
        // path: the fall-through of br_if (a != b), or the body of if (a == b).
        // Copying one into the other there is a no-op, as in the
        // `t = max(i, n); if (t == i) { i = t; br out }` exit LLVM emits for a
        // scan that shares its parent loop's cursor. Any control instruction or
        // a write to either local ends the fact.
        equal: ?LocalPair = null,
        // What local t currently holds in terms of another local: a copy of it
        // (dir 0) or a monotonic step of it. Null when there's no fact, or the
        // fact is stale.
        fn derivedSource(_: *const Self, t: u32) ?ValueUpdate {
            if (t >= MAX_TRACKED_LOCALS or !derived_active_buf[t]) return null;
            const at = derived_at_buf[t];
            const src = derived_src_buf[t];
            if (src >= MAX_TRACKED_LOCALS or last_write_buf[src] >= at) return null;
            return .{ .src = src, .dir = derived_dir_buf[t] };
        }

        // Follows t's copies and steps back to target and returns their
        // combined direction: 0 when t is a plain copy. Each hop's fact is newer
        // than the one after it (a later write to the middle local would have
        // made the first hop stale), so the steps compose. Steps in opposite
        // directions don't.
        fn derivedFrom(self: *const Self, start: u32, target: u32) ?u8 {
            var t = start;
            var dir: u8 = 0;
            var hop: usize = 0;
            while (hop < MAX_DERIVED_HOPS) : (hop += 1) {
                const d = self.derivedSource(t) orelse return null;
                if (d.dir != 0) {
                    if (dir != 0 and dir != d.dir) return null;
                    dir = d.dir;
                }
                if (d.src == target) return dir;
                t = d.src;
            }
            return null;
        }

        // An exit test on t is also an exit test on the local t was derived
        // from, as in `t = i + 1; if (t >= n) break; ...; i = t`: every step
        // used is monotonic, so t moving toward the bound means its source does.
        // The same holds for the source's own source.
        fn withDerivedSources(self: *const Self, candidates: BoundCandidates) BoundCandidates {
            var out = candidates;
            var i: usize = 0;
            while (i < candidates.len) : (i += 1) {
                const c = candidates.items[i];
                var t = c.local;
                var hop: usize = 0;
                while (hop < MAX_DERIVED_HOPS) : (hop += 1) {
                    const d = self.derivedSource(t) orelse break;
                    if (out.len < out.items.len) {
                        out.items[out.len] = .{ .local = d.src, .direction = c.direction, .partner = c.partner };
                        out.len += 1;
                    }
                    t = d.src;
                }
            }
            return out;
        }

        fn boundCandidates(self: *const Self, branch_back: bool) BoundCandidates {
            var out = self.withDerivedSources(detectBoundCandidates(self.recent[0..self.recent_len], branch_back));
            self.ext.tag(&out);
            return out;
        }

        // Like boundCandidates, for the i32 condition of an if or br_if, which
        // may also be a bare local: true when it's non-zero.
        fn conditionCandidates(self: *const Self, branch_back: bool) BoundCandidates {
            var out = self.withDerivedSources(detectConditionCandidates(self.recent[0..self.recent_len], branch_back));
            self.ext.tag(&out);
            return out;
        }

        // Drops every derived fact recorded after stamp hi: at a merge, those
        // facts hold on some incoming paths but not all.
        fn dropFactsAfter(_: *Self, hi: u32) void {
            var kept: usize = 0;
            var i: usize = 0;
            while (i < derived_list_len) : (i += 1) {
                const t = derived_list_buf[i];
                if (derived_active_buf[t] and derived_at_buf[t] > hi) derived_active_buf[t] = false;
                if (derived_active_buf[t]) {
                    derived_list_buf[kept] = t;
                    kept += 1;
                } else {
                    derived_listed_buf[t] = false;
                }
            }
            derived_list_len = kept;
        }

        // A branch to a block or if end: facts recorded after it miss that path.
        fn noteMergeEdge(_: *Self, depth: u32, control_len: usize, stamp: u32) void {
            if (depth >= control_len) return;
            const target = &control_stack_buf[control_len - 1 - @as(usize, @intCast(depth))];
            if (target.op != 0x03 and stamp < target.merge_hi) target.merge_hi = stamp;
        }

        // live is the frames the write can reach another iteration of.
        fn taintWrite(self: *Self, op: u8, local: u32, live: []const ControlFrame) CheckError!void {
            if (op == 0x21) {
                self.pending_taint = local;
                self.pending_taint_live = live.len;
                return;
            }
            try markActiveLoopCounterTaint(live, local);
        }

        pub fn onInstrOffset(_: *Self, offset: usize) void {
            instr_offset = body_base + @as(u32, @intCast(offset));
        }

        pub fn onInstr(self: *Self, instr: Instr) CheckError!void {
            const ord = self.ord;
            try self.proveInstr(instr);
            try self.ext.afterInstr(instr, ord);
        }

        fn proveInstr(self: *Self, instr: Instr) CheckError!void {
            const control_stack = &control_stack_buf;
            const ord = self.ord;
            self.ord += 1;
            if (self.pending_taint) |local| {
                self.pending_taint = null;
                // A br leaves the frames above its target; the target and
                // everything below it (a loop target continues) stay live.
                const keep: usize = switch (instr.op) {
                    0x00, 0x0f => 0,
                    0x0c => self.control_len -| @as(usize, @intCast(instr.imm)),
                    else => self.control_len,
                };
                try markActiveLoopCounterTaint(control_stack[0..@min(keep, self.pending_taint_live)], local);
            }
            const equal = self.equal;
            switch (instr.op) {
                0x00, 0x02...0x05, 0x0b...0x0f => self.equal = null,
                else => {},
            }
            // Facts valid on every path so far are those recorded at or before
            // this instruction's ordinal.
            const branch_stamp: u32 = @intCast(ord);
            switch (instr.op) {
                // A loop header also merges backedges the walk hasn't seen.
                0x03 => self.dropFactsAfter(0),
                0x05 => if (self.control_len > 0) {
                    const frame = &control_stack_buf[self.control_len - 1];
                    if (branch_stamp < frame.merge_hi) frame.merge_hi = branch_stamp;
                    frame.has_else = true;
                    self.dropFactsAfter(frame.if_at);
                },
                0x0b => if (self.control_len > 0) {
                    const frame = &control_stack_buf[self.control_len - 1];
                    if (frame.op != 0x03) {
                        var hi = frame.merge_hi;
                        if (frame.op == 0x04 and !frame.has_else and frame.if_at < hi) hi = frame.if_at;
                        self.dropFactsAfter(hi);
                    }
                },
                0x0c, 0x0d => self.noteMergeEdge(@intCast(instr.imm), self.control_len, branch_stamp),
                else => {},
            }
            switch (instr.op) {
                // nop, drop, select, ref.is_null: keep armed alive through data ops
                0x01, 0x1a, 0x1b, 0xd1 => {},
                // unreachable, return: leaving the function exits every open loop
                0x00, 0x0f => {
                    try applyArmedExits(control_stack[0..self.control_len], self.armed[0..self.armed_len]);
                    self.armed_len = 0;
                },
                // else
                0x05 => self.armed_len = 0,
                // block, loop, if
                0x02, 0x03, 0x04 => {
                    if (self.control_len >= MAX_CONTROL_DEPTH) return CheckError.TooDeepControl;
                    self.armed_len = 0;
                    if (instr.op == 0x04) {
                        // The if body runs when the condition is true; if it
                        // leaves the function before other control flow, the
                        // condition was an exit test, as in: if (i >= n) return.
                        const candidates = self.conditionCandidates(false);
                        var ci: usize = 0;
                        while (ci < candidates.len) : (ci += 1) {
                            self.armed[self.armed_len] = candidates.items[ci];
                            self.armed_len += 1;
                        }
                        // The prepass generalizes that through nested control
                        // flow: the condition is an exit test for every loop its
                        // arm must leave. Likewise the inverse for the false edge.
                        try applyArmedExits(control_stack[preLeaveAfter(ord, self.control_len)..self.control_len], candidates.items[0..candidates.len]);
                        const else_leave = preElseLeave(ord, self.control_len);
                        if (else_leave < self.control_len) {
                            const inverse = self.conditionCandidates(true);
                            try applyArmedExits(control_stack[else_leave..self.control_len], inverse.items[0..inverse.len]);
                        }
                    }
                    var loop_idx: i32 = -1;
                    if (instr.op == 0x03) {
                        loop_idx = @intCast(try addLoopEvidence());
                        loop_offset_buf[@intCast(loop_idx)] = instr_offset;
                        self.ext.loopStart(@intCast(loop_idx));
                    }
                    control_stack[self.control_len] = .{ .op = instr.op, .loop_idx = loop_idx, .pending = undefined, .pending_len = 0, .if_at = branch_stamp };
                    self.control_len += 1;
                    if (instr.op == 0x04) self.equal = detectLocalEquality(self.recent[0..self.recent_len], false);
                },
                // end (the final function end is not reported by the walk)
                0x0b => {
                    if (self.control_len == 0) return;
                    const frame = &control_stack[self.control_len - 1];
                    self.control_len -= 1;
                    // A still-armed fall-through path converges with branches to
                    // this frame's end, so both candidate sets stay live.
                    var merged: [MAX_PENDING]BoundCandidate = frame.pending;
                    var merged_len: usize = frame.pending_len;
                    var ai: usize = 0;
                    while (ai < self.armed_len and merged_len < MAX_PENDING) : (ai += 1) {
                        merged[merged_len] = self.armed[ai];
                        merged_len += 1;
                    }
                    self.armed = merged;
                    self.armed_len = merged_len;
                    if (frame.op == 0x03 and frame.loop_idx >= 0) {
                        self.armed_len = 0;
                        const loop_idx: u32 = @intCast(frame.loop_idx);
                        if (loop_has_backedge_buf[loop_idx] and !loopHasBoundedCounter(loop_idx)) {
                            fail_offset = loop_offset_buf[loop_idx];
                            return CheckError.LoopBoundNotProven;
                        }
                        try self.ext.loopEnd(loop_idx);
                    }
                },
                // br
                0x0c => {
                    const depth: u32 = @intCast(instr.imm);
                    try markBranchLoopEvidence(control_stack[0..self.control_len], depth, BoundCandidates{}, BoundCandidates{});
                    try transferArmedOnBr(control_stack[0..self.control_len], depth, self.armed[0..self.armed_len]);
                    self.armed_len = 0;
                },
                // br_if
                0x0d => {
                    const depth: u32 = @intCast(instr.imm);
                    const exit_candidates = self.conditionCandidates(false);
                    const continue_candidates = self.conditionCandidates(true);
                    try markBranchLoopEvidence(control_stack[0..self.control_len], depth, exit_candidates, continue_candidates);
                    // The fall-through path holds the inverted condition; if it
                    // leaves the function, the branch skipped past an exit, as
                    // in: loop { block { br_if 0 (i != n); return } ... }.
                    self.armed_len = 0;
                    var ci: usize = 0;
                    while (ci < continue_candidates.len) : (ci += 1) {
                        self.armed[self.armed_len] = continue_candidates.items[ci];
                        self.armed_len += 1;
                    }
                    // The prepass covers both edges through arbitrary forward
                    // flow: each is an exit for every loop its paths must leave,
                    // whether by leaving the function, branching out, or
                    // continuing an outer loop.
                    try applyArmedExits(control_stack[preTakenLeave(ord, self.control_len)..self.control_len], exit_candidates.items[0..exit_candidates.len]);
                    try applyArmedExits(control_stack[preLeaveAfter(ord, self.control_len)..self.control_len], continue_candidates.items[0..continue_candidates.len]);
                    self.equal = detectLocalEquality(self.recent[0..self.recent_len], true);
                },
                // br_table: targets arrive as onBrTableTarget events next
                0x0e => {
                    self.table_exit = self.boundCandidates(false);
                    self.table_continue = self.boundCandidates(true);
                    self.armed_len = 0;
                },
                // local.set, local.tee
                0x21, 0x22 => {
                    const idx: u32 = @intCast(instr.imm);
                    const recent = self.recent[0..self.recent_len];
                    // A write can't reach another iteration of a loop that
                    // every path from here leaves, as in a parser storing its
                    // result and position before returning, or a scan setting
                    // its cursor before breaking out.
                    const loops_live = control_stack[0..preLeaveAfter(ord, self.control_len)];
                    var new_src: u32 = 0;
                    var new_dir: u8 = 0;
                    var has_new = false;
                    var identity = false;
                    if (detectValueUpdate(recent)) |vu| {
                        const via = self.derivedFrom(vu.src, idx);
                        if (vu.src == idx) {
                            try markActiveLoopCounterUpdate(loops_live, idx, vu.dir, .{ .step = vu.step, .exact = !vu.shrink, .shrink = vu.shrink });
                        } else if (via != null and (via.? == 0 or via.? == vu.dir)) {
                            // A step of a copy of idx, as in `j = i; ...; i = j + 1`.
                            // The earlier hops only add to the step.
                            try markActiveLoopCounterUpdate(loops_live, idx, vu.dir, .{ .step = vu.step, .exact = via.? == 0 and !vu.shrink, .shrink = vu.shrink and via.? == 0 });
                        } else {
                            try self.taintWrite(instr.op, idx, loops_live);
                            new_src = vu.src;
                            new_dir = vu.dir;
                            has_new = true;
                        }
                    } else if (detectFusedUpdate(recent, idx)) |fused| {
                        if (fused.weak) {
                            try markActiveLoopCounterWeakInc(loops_live, idx);
                        } else {
                            try markActiveLoopCounterUpdate(loops_live, idx, fused.dir, .{});
                        }
                    } else if (detectNonnegLocalStep(recent, idx)) {
                        try markActiveLoopCounterWeakInc(loops_live, idx);
                    } else if (copySourceLocal(recent)) |from| {
                        if (self.derivedFrom(from, idx)) |via| {
                            // Closes a step through a temp (dir 0 is a copy of a
                            // copy: no change, so no taint).
                            try markActiveLoopCounterUpdate(loops_live, idx, via, .{});
                        } else if (isEqualPair(equal, from, idx)) {
                            identity = true; // the values are equal, so nothing changes
                        } else if (from != idx) {
                            try self.taintWrite(instr.op, idx, loops_live);
                            new_src = from;
                            new_dir = 0;
                            has_new = true;
                        }
                    } else {
                        try self.taintWrite(instr.op, idx, loops_live);
                    }
                    // A real write to either local breaks the equality.
                    if (!identity) {
                        if (equal) |pair| {
                            if (pair.a == idx or pair.b == idx) self.equal = null;
                        }
                    }
                    if (idx < MAX_TRACKED_LOCALS) {
                        const stamp: u32 = @intCast(ord + 1);
                        last_write_buf[idx] = stamp;
                        derived_active_buf[idx] = false;
                        if (has_new) {
                            derived_active_buf[idx] = true;
                            derived_src_buf[idx] = new_src;
                            derived_dir_buf[idx] = new_dir;
                            derived_at_buf[idx] = stamp;
                            if (!derived_listed_buf[idx]) {
                                derived_listed_buf[idx] = true;
                                derived_list_buf[derived_list_len] = idx;
                                derived_list_len += 1;
                            }
                        }
                        small_nonneg_buf[idx] = isSmallNonnegSource(recent);
                    }
                },
                else => {},
            }
            appendTrace(&self.recent, &self.recent_len, instr);
        }

        pub fn onBrTableTarget(self: *Self, depth: u32) CheckError!void {
            self.noteMergeEdge(depth, self.control_len, @intCast(self.ord - 1));
            try markBranchLoopEvidence(control_stack_buf[0..self.control_len], depth, self.table_exit, self.table_continue);
            self.ext.brTableTarget(depth);
        }
    };
}

// Runs the proof over one function body (local declarations included). The
// caller sets body_base to the body's module offset and fail_offset to where
// a failure outside any loop should point.
pub fn analyzeBody(body: []const u8, ext: anytype) CheckError!void {
    initLoopEvidence();
    var d: usize = 0;
    while (d < MAX_TRACKED_LOCALS) : (d += 1) {
        derived_active_buf[d] = false;
        small_nonneg_buf[d] = false;
        last_write_buf[d] = 0;
        derived_listed_buf[d] = false;
    }
    derived_list_len = 0;
    pre_valid = false;
    var prepass = PrepassHandler{};
    try wasm_reader.walkFunctionBody(&prepass, body);
    if (!prepass.too_big) {
        finishBodyExit(prepass.count);
        pre_valid = true;
    }
    var handler = LoopHandler(@TypeOf(ext.*)){ .ext = ext };
    try wasm_reader.walkFunctionBody(&handler, body);
}

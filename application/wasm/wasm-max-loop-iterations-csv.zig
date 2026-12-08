//! wasm-max-loop-iterations-csv: a QIP component that reports, for every
//! loop in a WebAssembly module, the most times its body can run.
//!
//!   qip run -i m.wasm -- wasm-max-loop-iterations-csv.wasm
//!
//! It runs the same proof as wasm-bounded-loops (lib/loop-evidence.zig) and
//! rejects exactly the modules that checker rejects, with the same failure
//! detail. For a module that passes, the output is CSV:
//!
//!   function,offset,bound,total
//!   render,412,n+2,n+2
//!   func[7],530,34,34*n+68
//!   worst case,,,35*n+70
//!   worst case at n=1048576,,,36700230
//!
//! - `function`: the export name, the name-section name, or `func[i]`.
//! - `offset`: the module offset of the `loop` opcode, as in the checker's
//!   rejections and `wasm-objdump -d`.
//! - `bound`: how many times the body can run each time the loop is entered.
//! - `total`: how many times it can run in one call of every export: the
//!   bound times the bounds of the loops around it, times how often the
//!   function can be called. `unbounded` when the function is reachable
//!   through recursion, and `overflow` past 2^128.
//! - `worst case`: the sum of every loop's total. If the module exports
//!   `input_bytes_cap` or `input_utf8_cap` as a constant, a second row
//!   evaluates it at that size.
//!
//! `n` is the input size: the first parameter of an exported `render`. Bounds
//! use it only when the module advertises an input cap, so n is never larger
//! than that cap.
//!
//! How a bound is found. The proof picks counters: locals that every
//! update in the loop steps one way, with an exit test in the same direction.
//! This component follows values through the operand stack and locals as
//! `c + k*n`, so it knows a counter's value on entry and the limit an exit
//! test compares it with. The bound is then the distance between them
//! divided by the smallest step, plus 2 (one for an exit test placed after
//! the update, one for rounding). A counter with no known start or limit
//! still can't take more values than its type holds: 2^32 / step + 2 for
//! i32, 2^64 / step + 2 for i64, and 32 + 2 or 64 + 2 when every update is
//! a division or shift. The smallest bound any counter gives wins.
//!
//! These bounds rest on the same assumptions as wasm-bounded-loops' proof:
//! every iteration takes the counter's step and reaches its exit test, and
//! counters don't wrap around. Values in memory and globals are unknown.
//! Call counts follow direct calls, `call_indirect` to every table function
//! of a matching type, and `call_ref` to every function; each export and the
//! start function count as called once.

const std = @import("std");
const wasm_reader = @import("lib/wasm-reader.zig");
const ev = @import("lib/loop-evidence.zig");

const Reader = wasm_reader.Reader;
const Instr = wasm_reader.Instr;
const CheckError = ev.CheckError;

const INPUT_CAP: usize = 8 * 1024 * 1024;
const OUTPUT_CAP: usize = 4 * 1024 * 1024;
const INPUT_CONTENT_TYPE = "application/wasm";
const OUTPUT_CONTENT_TYPE = "text/csv";
const CSV_HEADER = "function,offset,bound,total\n";

const MAX_FUNCS: usize = 16384; // imported plus defined
const MAX_TYPES: usize = 4096;
const MAX_TYPE_VALS: usize = 65536;
const MAX_NODES: usize = MAX_FUNCS + MAX_TYPES + 1;
const MAX_EDGES: usize = 262144;
const MAX_MODULE_LOOPS: usize = 32768;
const MAX_CALL_SITES: usize = 65536;
const MAX_PARAMS_TRACKED: usize = 8;
const MAX_STACK: usize = 4096;
const MAX_LIMITS: usize = 65536;
const MAX_SNAPSHOTS: usize = 131072;
const LOCALS = ev.MAX_TRACKED_LOCALS;
const BODY_INSTRS = ev.MAX_BODY_INSTRS;
const POLY_DEGREE: usize = 6;

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_utf8_cap() u32 {
    return @intCast(OUTPUT_CAP);
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr));
}

export fn input_content_type_size() u32 {
    return @intCast(INPUT_CONTENT_TYPE.len);
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return @intCast(OUTPUT_CONTENT_TYPE.len);
}

// ---------------------------------------------------------------------------
// Numbers. Values are tracked as c + k*n over mathematical integers; a value
// is only kept while it fits its type at both n = 0 and n = cap, so it never
// wraps. Bounds and totals are polynomials in n with saturating u128
// coefficients.
// ---------------------------------------------------------------------------

const Aff = struct {
    c: i128 = 0,
    k: i128 = 0,

    fn at(a: Aff, n: i128) i128 {
        return a.c + a.k * n;
    }
};

// A loop bound: at most (c + k*n) / den runs per entry.
const Bound = struct {
    c: i128,
    k: i128 = 0,
    den: i128 = 1,

    // Compared where it matters most, at the input cap.
    fn atCapTimes(b: Bound, den: i128) i128 {
        return (b.c + b.k * capOrZero()) * den;
    }
};

// Polynomials in n over a common denominator: the value is
// sum(coef[i] * n^i) / den.
const Poly = struct {
    coef: [POLY_DEGREE + 1]u128 = [_]u128{0} ** (POLY_DEGREE + 1),
    den: u128 = 1,
    unbounded: bool = false,
    overflow: bool = false,

    fn constant(v: u128) Poly {
        var p = Poly{};
        p.coef[0] = v;
        return p;
    }

    fn fromBound(b: Bound) Poly {
        var p = Poly{};
        p.coef[0] = @intCast(@max(b.c, 0));
        p.coef[1] = @intCast(@max(b.k, 0));
        p.den = @intCast(b.den);
        return p.reduced();
    }

    fn reduced(p: Poly) Poly {
        var out = p;
        if (out.den <= 1) return out;
        var g = out.den;
        for (out.coef) |c| g = std.math.gcd(g, c);
        if (g <= 1) return out;
        for (&out.coef) |*c| c.* /= g;
        out.den /= g;
        return out;
    }

    // p with its denominator raised to den, a multiple of p.den.
    fn scaledTo(p: Poly, den: u128) Poly {
        var out = p;
        const f = den / p.den;
        out.den = den;
        for (&out.coef) |*c| {
            const m = @mulWithOverflow(c.*, f);
            if (m[1] != 0) out.overflow = true;
            c.* = m[0];
        }
        return out;
    }

    fn isZero(p: Poly) bool {
        if (p.unbounded or p.overflow) return false;
        for (p.coef) |c| if (c != 0) return false;
        return true;
    }

    fn add(a0: Poly, b0: Poly) Poly {
        var a = a0;
        var b = b0;
        if (a.den != b.den) {
            const l = @mulWithOverflow(a.den / std.math.gcd(a.den, b.den), b.den);
            if (l[1] != 0) return Poly{ .overflow = true, .unbounded = a.unbounded or b.unbounded };
            a = a.scaledTo(l[0]);
            b = b.scaledTo(l[0]);
        }
        var out = Poly{ .den = a.den, .unbounded = a.unbounded or b.unbounded, .overflow = a.overflow or b.overflow };
        for (&out.coef, 0..) |*c, i| {
            const s = @addWithOverflow(a.coef[i], b.coef[i]);
            if (s[1] != 0) out.overflow = true;
            c.* = s[0];
        }
        return out.reduced();
    }

    // Zero times anything, even unbounded, is zero: a function that is never
    // called runs none of its loops.
    fn mul(a: Poly, b: Poly) Poly {
        if (a.isZero() or b.isZero()) return Poly{};
        var out = Poly{ .unbounded = a.unbounded or b.unbounded, .overflow = a.overflow or b.overflow };
        const d = @mulWithOverflow(a.den, b.den);
        if (d[1] != 0) out.overflow = true;
        out.den = d[0];
        for (a.coef, 0..) |ac, i| {
            if (ac == 0) continue;
            for (b.coef, 0..) |bc, j| {
                if (bc == 0) continue;
                if (i + j > POLY_DEGREE) {
                    out.overflow = true;
                    continue;
                }
                const m = @mulWithOverflow(ac, bc);
                if (m[1] != 0) out.overflow = true;
                const s = @addWithOverflow(out.coef[i + j], m[0]);
                if (s[1] != 0) out.overflow = true;
                out.coef[i + j] = s[0];
            }
        }
        return out.reduced();
    }

    fn evalAt(p: Poly, n: u128) ?u128 {
        if (p.unbounded or p.overflow) return null;
        var total: u128 = 0;
        var power: u128 = 1;
        for (p.coef, 0..) |c, i| {
            if (i > 0) {
                const m = @mulWithOverflow(power, n);
                if (m[1] != 0) {
                    if (c != 0) return null;
                    // Later coefficients must be zero too, or it overflows.
                    for (p.coef[i..]) |rest| if (rest != 0) return null;
                    return total / p.den;
                }
                power = m[0];
            }
            const t = @mulWithOverflow(c, power);
            if (t[1] != 0) return null;
            const s = @addWithOverflow(total, t[0]);
            if (s[1] != 0) return null;
            total = s[0];
        }
        // A count is a whole number, so it is at most the floor.
        return total / p.den;
    }
};

// ---------------------------------------------------------------------------
// Module-level facts.
// ---------------------------------------------------------------------------

var type_count: usize = 0;
var types_ok: bool = true;
var type_param_start: [MAX_TYPES]u32 = undefined;
var type_param_len: [MAX_TYPES]u32 = undefined;
var type_result_start: [MAX_TYPES]u32 = undefined;
var type_result_len: [MAX_TYPES]u32 = undefined;
var type_canon: [MAX_TYPES]u32 = undefined;
var type_vals: [MAX_TYPE_VALS]u8 = undefined;
var type_vals_len: usize = 0;

var import_func_count: u32 = 0;
var func_count: u32 = 0; // imported plus defined
var func_type: [MAX_FUNCS]u32 = undefined;
var func_name_off: [MAX_FUNCS]u32 = undefined;
var func_name_len: [MAX_FUNCS]u32 = undefined;
var func_has_export_name: [MAX_FUNCS]bool = undefined;
var func_in_table: [MAX_FUNCS]bool = undefined;
var func_entry_calls: [MAX_FUNCS]u32 = undefined;
var func_body_off: [MAX_FUNCS]u32 = undefined;
var func_body_len: [MAX_FUNCS]u32 = undefined;
var table_all: bool = false;
var render_func: ?u32 = null;
var cap_func: ?u32 = null;
var have_cap: bool = false;
var cap: i128 = 0;

// Call graph over nodes: functions, then one node per canonical type for
// call_indirect, then one node for call_ref.
var node_count: usize = 0;
var edge_from: [MAX_EDGES]u32 = undefined;
var edge_to: [MAX_EDGES]u32 = undefined;
var edge_count: usize = 0;
var adj_start: [MAX_NODES + 1]u32 = undefined;
var adj: [MAX_EDGES]u32 = undefined;
var indegree: [MAX_NODES]u32 = undefined;
var order: [MAX_NODES]u32 = undefined;
var ordered: [MAX_NODES]bool = undefined;
var reachable: [MAX_NODES]bool = undefined;
var invocations: [MAX_NODES]Poly = undefined;
var fill: [MAX_NODES]u32 = undefined;
var queue: [MAX_NODES]u32 = undefined;

const ParamState = enum(u8) { none, known, unknown };
var param_state: [MAX_FUNCS][MAX_PARAMS_TRACKED]ParamState = undefined;
var param_aff: [MAX_FUNCS][MAX_PARAMS_TRACKED]Aff = undefined;
var param_open: [MAX_FUNCS]bool = undefined; // callers we can't see: any value

// Every loop in the module, grouped by function.
var func_loop_start: [MAX_FUNCS]u32 = undefined;
var func_loop_count: [MAX_FUNCS]u32 = undefined;
var module_loop_count: usize = 0;
var loop_offset: [MAX_MODULE_LOOPS]u32 = undefined;
var loop_bound: [MAX_MODULE_LOOPS]Bound = undefined;
var loop_parent: [MAX_MODULE_LOOPS]i32 = undefined; // module loop index
var loop_local_total: [MAX_MODULE_LOOPS]Poly = undefined;

var module_start: usize = 0;

fn moduleOffset(ptr: [*]const u8) u32 {
    return @intCast(@intFromPtr(ptr) - module_start);
}

fn typeNode(t: u32) u32 {
    return func_count + type_canon[t];
}

fn callRefNode() u32 {
    return func_count + @as(u32, @intCast(type_count));
}

fn sameType(a: usize, b: usize) bool {
    if (type_param_len[a] != type_param_len[b] or type_result_len[a] != type_result_len[b]) return false;
    const pa = type_vals[type_param_start[a]..][0..type_param_len[a]];
    const pb = type_vals[type_param_start[b]..][0..type_param_len[b]];
    const ra = type_vals[type_result_start[a]..][0..type_result_len[a]];
    const rb = type_vals[type_result_start[b]..][0..type_result_len[b]];
    return std.mem.eql(u8, pa, pb) and std.mem.eql(u8, ra, rb);
}

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

fn parseTypeSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    if (n > MAX_TYPES) {
        types_ok = false;
        return;
    }
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const form = try r.readByte();
        if (form != 0x60) {
            // Rec groups and GC types: calls through them aren't modeled.
            types_ok = false;
            return;
        }
        inline for (.{ true, false }) |is_params| {
            const count = try r.readVarU32();
            if (type_vals_len + count > MAX_TYPE_VALS) {
                types_ok = false;
                return;
            }
            if (is_params) {
                type_param_start[i] = @intCast(type_vals_len);
                type_param_len[i] = count;
            } else {
                type_result_start[i] = @intCast(type_vals_len);
                type_result_len[i] = count;
            }
            var j: u32 = 0;
            while (j < count) : (j += 1) {
                type_vals[type_vals_len] = try wasm_reader.readValType(&r);
                type_vals_len += 1;
            }
        }
        type_count = i + 1;
    }
    var a: usize = 0;
    while (a < type_count) : (a += 1) {
        type_canon[a] = @intCast(a);
        var b: usize = 0;
        while (b < a) : (b += 1) {
            if (sameType(a, b)) {
                type_canon[a] = type_canon[b];
                break;
            }
        }
    }
}

fn addFunc(type_idx: u32) CheckError!void {
    if (func_count >= MAX_FUNCS) return CheckError.TooManyFunctions;
    const f = func_count;
    func_count += 1;
    func_type[f] = type_idx;
    func_name_len[f] = 0;
    func_has_export_name[f] = false;
    func_in_table[f] = false;
    func_entry_calls[f] = 0;
    func_body_len[f] = 0;
}

fn skipConstExpr(r: *Reader) CheckError!?u32 {
    // Returns the function a `ref.func` expression names, if any.
    var func: ?u32 = null;
    var steps: usize = 0;
    while (steps < 64) : (steps += 1) {
        const op = try r.readByte();
        switch (op) {
            0x0b => return func,
            0x41 => _ = try r.readVarS32(),
            0x42 => _ = try r.readVarS64(10),
            0x23 => _ = try r.readVarU32(),
            0xd2 => func = try r.readVarU32(),
            0xd0 => _ = try r.readVarS64(5),
            0x6a, 0x6b, 0x6c, 0x7c, 0x7d, 0x7e => {},
            else => return CheckError.InvalidWasm,
        }
    }
    return CheckError.InvalidWasm;
}

fn markTableFunc(f: u32) void {
    if (f < func_count) func_in_table[f] = true;
}

fn parseImportSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        _ = try r.readN(try r.readVarU32());
        _ = try r.readN(try r.readVarU32());
        const kind = try r.readByte();
        switch (kind) {
            0x00 => {
                try addFunc(try r.readVarU32());
                import_func_count += 1;
            },
            0x01 => {
                _ = try wasm_reader.readValType(&r);
                _ = try wasm_reader.readLimits(&r);
            },
            0x02 => _ = try wasm_reader.readLimits(&r),
            0x03 => {
                _ = try wasm_reader.readValType(&r);
                _ = try r.readByte();
            },
            0x04 => {
                _ = try r.readByte();
                _ = try r.readVarU32();
            },
            else => return CheckError.InvalidWasm,
        }
    }
}

fn parseFunctionSection(payload: []const u8) CheckError!u32 {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    if (n > ev.MAX_DEFINED_FUNCS) return CheckError.TooManyFunctions;
    var i: u32 = 0;
    while (i < n) : (i += 1) try addFunc(try r.readVarU32());
    if (r.remaining() != 0) return CheckError.TrailingBytes;
    return n;
}

fn parseExportSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const name = try r.readN(try r.readVarU32());
        const kind = try r.readByte();
        const idx = try r.readVarU32();
        if (kind != 0x00 or idx >= func_count) continue;
        func_entry_calls[idx] += 1;
        if (!func_has_export_name[idx]) {
            func_has_export_name[idx] = true;
            func_name_off[idx] = moduleOffset(name.ptr);
            func_name_len[idx] = @intCast(name.len);
        }
        if (std.mem.eql(u8, name, "render")) render_func = idx;
        if (std.mem.eql(u8, name, "input_bytes_cap") or std.mem.eql(u8, name, "input_utf8_cap")) cap_func = idx;
    }
}

fn parseElementSection(payload: []const u8) CheckError!void {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const flags = try r.readVarU32();
        if (flags > 7) {
            table_all = true;
            return;
        }
        if (flags == 2 or flags == 6) _ = try r.readVarU32(); // table index
        if ((flags & 1) == 0) _ = try skipConstExpr(&r); // active offset
        const uses_exprs = (flags & 4) != 0;
        if (flags != 0 and flags != 4) {
            // elemkind byte, or a reference type for expression elements
            if (uses_exprs) _ = try wasm_reader.readValType(&r) else _ = try r.readByte();
        }
        const count = try r.readVarU32();
        var j: u32 = 0;
        while (j < count) : (j += 1) {
            if (uses_exprs) {
                if (try skipConstExpr(&r)) |f| markTableFunc(f);
            } else {
                markTableFunc(try r.readVarU32());
            }
        }
    }
}

fn parseCodeSection(payload: []const u8, defined: u32) CheckError!void {
    var r = Reader.init(payload);
    const n = try r.readVarU32();
    if (n != defined) return CheckError.FunctionCodeMismatch;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const size = try r.readVarU32();
        const body = try r.readN(size);
        const f = import_func_count + i;
        func_body_off[f] = moduleOffset(body.ptr);
        func_body_len[f] = @intCast(body.len);
    }
    if (r.remaining() != 0) return CheckError.TrailingBytes;
}

// Function names from the name section, for functions without an export.
fn parseNameSection(payload: []const u8) void {
    var r = Reader.init(payload);
    while (r.remaining() > 0) {
        const id = r.readByte() catch return;
        const size = r.readVarU32() catch return;
        const sub = r.readN(size) catch return;
        if (id != 1) continue;
        var s = Reader.init(sub);
        const count = s.readVarU32() catch return;
        var i: u32 = 0;
        while (i < count) : (i += 1) {
            const idx = s.readVarU32() catch return;
            const len = s.readVarU32() catch return;
            const name = s.readN(len) catch return;
            if (idx < func_count and !func_has_export_name[idx]) {
                func_name_off[idx] = moduleOffset(name.ptr);
                func_name_len[idx] = @intCast(name.len);
            }
        }
        return;
    }
}

// The cap export's body, if it is just `i32.const K`.
const ConstBody = struct {
    value: ?i64 = null,
    count: usize = 0,

    pub fn onInstr(self: *ConstBody, instr: Instr) CheckError!void {
        self.count += 1;
        if (self.count == 1 and instr.op == 0x41) self.value = instr.imm else self.value = null;
    }

    pub fn onBrTableTarget(_: *ConstBody, _: u32) CheckError!void {}
};

// ---------------------------------------------------------------------------
// Call graph
// ---------------------------------------------------------------------------

fn addEdge(from: u32, to: u32) CheckError!void {
    if (edge_count >= MAX_EDGES) return CheckError.TooManyFunctions;
    edge_from[edge_count] = from;
    edge_to[edge_count] = to;
    edge_count += 1;
}

const CallCollector = struct {
    node: u32,

    pub fn onInstr(self: *CallCollector, instr: Instr) CheckError!void {
        switch (instr.op) {
            0x10, 0x12 => {
                const callee: u32 = @intCast(instr.imm);
                if (callee >= import_func_count and callee < func_count) try addEdge(self.node, callee);
            },
            0x11, 0x13 => {
                const t: u32 = @intCast(instr.imm);
                if (types_ok and t < type_count) try addEdge(self.node, typeNode(t)) else try addEdge(self.node, callRefNode());
            },
            0x14 => try addEdge(self.node, callRefNode()),
            else => {},
        }
    }

    pub fn onBrTableTarget(_: *CallCollector, _: u32) CheckError!void {}
};

fn buildCallGraph(wasm: []const u8) CheckError!void {
    node_count = func_count + type_count + 1;
    var f: u32 = import_func_count;
    while (f < func_count) : (f += 1) {
        var collector = CallCollector{ .node = f };
        try wasm_reader.walkFunctionBody(&collector, wasm[func_body_off[f]..][0..func_body_len[f]]);
        // Indirect targets: every table function of the type, or every
        // function when the tables can't be read. call_ref may reach any.
        const t = func_type[f];
        if (types_ok and t < type_count and (func_in_table[f] or table_all)) try addEdge(typeNode(t), f);
        if (!types_ok and (func_in_table[f] or table_all)) try addEdge(callRefNode(), f);
        try addEdge(callRefNode(), f);
    }
    // Compressed adjacency.
    var i: usize = 0;
    while (i <= node_count) : (i += 1) adj_start[i] = 0;
    i = 0;
    while (i < edge_count) : (i += 1) adj_start[edge_from[i] + 1] += 1;
    i = 0;
    while (i < node_count) : (i += 1) adj_start[i + 1] += adj_start[i];
    i = 0;
    while (i < node_count) : (i += 1) {
        fill[i] = adj_start[i];
        indegree[i] = 0;
        ordered[i] = false;
        reachable[i] = false;
        invocations[i] = Poly{};
    }
    i = 0;
    while (i < edge_count) : (i += 1) {
        adj[fill[edge_from[i]]] = edge_to[i];
        fill[edge_from[i]] += 1;
        indegree[edge_to[i]] += 1;
    }

    // Callers before callees (Kahn). Nodes left over sit on or below a
    // cycle.
    var head: usize = 0;
    var tail: usize = 0;
    i = 0;
    while (i < node_count) : (i += 1) {
        if (indegree[i] == 0) {
            order[tail] = @intCast(i);
            tail += 1;
        }
    }
    while (head < tail) : (head += 1) {
        const u = order[head];
        ordered[u] = true;
        var e = adj_start[u];
        while (e < adj_start[u + 1]) : (e += 1) {
            const v = adj[e];
            indegree[v] -= 1;
            if (indegree[v] == 0) {
                order[tail] = v;
                tail += 1;
            }
        }
    }
    const ordered_len = tail;

    // Reachability from the entry points, for the nodes the order missed.
    var queue_len: usize = 0;
    var queue_pos: usize = 0;
    f = 0;
    while (f < func_count) : (f += 1) {
        if (func_entry_calls[f] > 0 and !reachable[f]) {
            reachable[f] = true;
            queue[queue_len] = f;
            queue_len += 1;
        }
    }
    while (queue_pos < queue_len) : (queue_pos += 1) {
        const u = queue[queue_pos];
        var e = adj_start[u];
        while (e < adj_start[u + 1]) : (e += 1) {
            const v = adj[e];
            if (!reachable[v]) {
                reachable[v] = true;
                queue[queue_len] = v;
                queue_len += 1;
            }
        }
    }

    // Entry calls, and parameters no caller in view decides.
    f = 0;
    while (f < func_count) : (f += 1) {
        invocations[f] = Poly.constant(func_entry_calls[f]);
        param_open[f] = func_entry_calls[f] > 0 or func_in_table[f] or table_all or !ordered[f];
        var p: usize = 0;
        while (p < MAX_PARAMS_TRACKED) : (p += 1) param_state[f][p] = .none;
    }
    i = 0;
    while (i < node_count) : (i += 1) {
        if (!ordered[i]) invocations[i] = if (reachable[i]) Poly{ .unbounded = true } else Poly{};
    }
    // Every function, in order: callers first, then the cyclic rest.
    i = 0;
    var k: usize = ordered_len;
    while (i < node_count) : (i += 1) {
        if (!ordered[i]) {
            order[k] = @intCast(i);
            k += 1;
        }
    }
}

// ---------------------------------------------------------------------------
// Values on the abstract operand stack.
// ---------------------------------------------------------------------------

const Side = struct {
    has_aff: bool = false,
    aff: Aff = .{},
    // The value is local `sym_local` + sym_off, as it was at instruction
    // stamp sym_stamp.
    has_sym: bool = false,
    sym_local: u32 = 0,
    sym_off: i128 = 0,
    sym_stamp: u32 = 0,
};

const Val = struct {
    // A comparison result: a OP b.
    cmp: bool = false,
    op: u8 = 0,
    a: Side = .{},
    b: Side = .{},
};

// An exit test's limit: the counter (plus off) is compared with aff.
const Limit = struct {
    aff: Aff,
    off: i128,
    bits: u8,
    unsigned: bool,
    eq: bool,
};

fn cmpBits(op: u8) u8 {
    return if (op >= 0x50) 64 else 32;
}

fn cmpUnsigned(op: u8) bool {
    return switch (op) {
        0x49, 0x4b, 0x4d, 0x4f, 0x54, 0x56, 0x58, 0x5a => true,
        else => false,
    };
}

fn cmpEq(op: u8) bool {
    return switch (op) {
        0x46, 0x47, 0x51, 0x52 => true,
        else => false,
    };
}

fn pow2(bits: u8) i128 {
    return @as(i128, 1) << @intCast(bits);
}

fn capOrZero() i128 {
    return if (have_cap) cap else 0;
}

// Whether a holds a value of the given width at every n: it may be read as
// either signed or unsigned, so anything in [-2^(bits-1), 2^bits) is fine.
fn affFits(a: Aff, bits: u8) bool {
    if (a.k != 0 and !have_cap) return false;
    const lo = -pow2(bits - 1);
    const hi = pow2(bits);
    const v0 = a.c;
    const v1 = a.at(capOrZero());
    return v0 >= lo and v0 < hi and v1 >= lo and v1 < hi;
}

// The value a reads as under a signed or unsigned compare, or null when that
// differs across n.
fn affAs(a: Aff, bits: u8, unsigned: bool) ?Aff {
    const half = pow2(bits - 1);
    const full = pow2(bits);
    const v0 = a.c;
    const v1 = a.at(capOrZero());
    const lo = @min(v0, v1);
    const hi = @max(v0, v1);
    if (unsigned) {
        if (lo >= 0 and hi < full) return a;
        if (lo >= -half and hi < 0) return .{ .c = a.c + full, .k = a.k };
        return null;
    }
    if (lo >= -half and hi < half) return a;
    if (lo >= half and hi < full) return .{ .c = a.c - full, .k = a.k };
    return null;
}

fn constSide(v: i128) Side {
    return .{ .has_aff = true, .aff = .{ .c = v } };
}

// ---------------------------------------------------------------------------
// The extension: follows values through one function body while the proof
// runs, tags exit candidates with their limits, and bounds each loop.
// ---------------------------------------------------------------------------

const Frame = struct {
    kind: u8,
    base: usize,
    results: u32,
    params: u32,
    // Stack-polymorphic: pops below base give unknown values.
    poly: bool = false,
    // Unreachable code: writes there don't reach anything.
    dead: bool = false,
    merge_hi: u32 = std.math.maxInt(u32),
    if_at: u32 = 0,
    has_else: bool = false,
    loop_idx: i32 = -1,
};

var stack: [MAX_STACK]Val = undefined;
var frames: [ev.MAX_CONTROL_DEPTH]Frame = undefined;

// Local facts. env_stamp is the write that recorded them; facts recorded
// after a merge's horizon are dropped there.
var env_has_aff: [LOCALS]bool = undefined;
var env_aff: [LOCALS]Aff = undefined;
var env_has_from: [LOCALS]bool = undefined; // local = from + off
var env_from: [LOCALS]u32 = undefined;
var env_from_off: [LOCALS]i128 = undefined;
var env_stamp: [LOCALS]u32 = undefined;
var env_listed: [LOCALS]bool = undefined;
var env_list: [LOCALS]u32 = undefined;
var env_list_len: usize = 0;
var last_write: [LOCALS]u32 = undefined;
var local_bits: [LOCALS]u8 = undefined;
var written_mark: [LOCALS]u32 = undefined;
var written_gen: u32 = 0;

// Per-body prepass: each instruction's opcode and local, and each loop's
// end.
var body_op: [BODY_INSTRS]u8 = undefined;
var body_local: [BODY_INSTRS]u32 = undefined;
var body_end: [BODY_INSTRS]u32 = undefined;
// For block, loop and if: the block type as an s33 (-64 is empty).
var body_block_type: [BODY_INSTRS]i64 = undefined;
var body_instrs: usize = 0;
var body_ok: bool = false;

var limits: [MAX_LIMITS]Limit = undefined;
var limit_count: usize = 0;

// Locals' values on entry to each loop, for the locals the loop writes.
var snap_local: [MAX_SNAPSHOTS]u32 = undefined;
var snap_aff: [MAX_SNAPSHOTS]Aff = undefined;
var snap_count: usize = 0;
var loop_snap_start: [ev.MAX_LOOP_EVIDENCE]u32 = undefined;
var loop_snap_len: [ev.MAX_LOOP_EVIDENCE]u32 = undefined;

var call_callee: [MAX_CALL_SITES]u32 = undefined;
var call_loop: [MAX_CALL_SITES]i32 = undefined;
var call_count: usize = 0;

const BodyPrepass = struct {
    body: []const u8,
    offset: usize = 0,
    count: usize = 0,
    open: [ev.MAX_CONTROL_DEPTH]u32 = undefined,
    open_len: usize = 0,
    too_big: bool = false,

    pub fn onInstr(self: *BodyPrepass, instr: Instr) CheckError!void {
        if (self.too_big) return;
        if (self.count >= BODY_INSTRS) {
            self.too_big = true;
            return;
        }
        const ord = self.count;
        self.count += 1;
        body_op[ord] = instr.op;
        body_local[ord] = if (instr.op == 0x21 or instr.op == 0x22) @intCast(instr.imm) else 0;
        body_end[ord] = 0;
        switch (instr.op) {
            0x02, 0x03, 0x04 => {
                body_block_type[ord] = blockType(self.body[self.offset + 1 ..]);
                if (self.open_len >= self.open.len) return CheckError.TooDeepControl;
                self.open[self.open_len] = @intCast(ord);
                self.open_len += 1;
            },
            0x0b => if (self.open_len > 0) {
                self.open_len -= 1;
                body_end[self.open[self.open_len]] = @intCast(ord);
            },
            else => {},
        }
    }

    pub fn onInstrOffset(self: *BodyPrepass, offset: usize) void {
        self.offset = offset;
    }

    pub fn onBrTableTarget(_: *BodyPrepass, _: u32) CheckError!void {}
};

// The block type after a block, loop or if opcode, which the walk has
// already validated: a value type byte reads as that byte minus 128.
fn blockType(bytes: []const u8) i64 {
    const b = bytes[0];
    switch (b) {
        0x40, 0x7f, 0x7e, 0x7d, 0x7c, 0x7b, 0x70, 0x6f, 0x63, 0x64 => return @as(i64, b) - 128,
        else => {
            var r = Reader.init(bytes);
            return r.readVarS64(5) catch -64;
        },
    }
}

const Ext = struct {
    func: u32,
    height: usize = 0,
    depth: usize = 0,
    pending_loop: u32 = 0,
    loop_base: usize = 0,
    // The br_table whose targets are arriving.
    table_stamp: u32 = 0,

    // --- stack -------------------------------------------------------------

    fn top(self: *Ext) *Frame {
        return &frames[self.depth - 1];
    }

    fn pop(self: *Ext) Val {
        const f = self.top();
        if (self.height <= f.base) return .{};
        self.height -= 1;
        return stack[self.height];
    }

    fn popN(self: *Ext, n: usize) void {
        var i: usize = 0;
        while (i < n) : (i += 1) _ = self.pop();
    }

    fn push(self: *Ext, v: Val) void {
        if (self.height >= MAX_STACK) {
            // Too deep to follow: treat the frame as unknown from here.
            const f = self.top();
            f.poly = true;
            self.height = f.base;
            return;
        }
        stack[self.height] = v;
        self.height += 1;
    }

    fn pushUnknown(self: *Ext, n: usize) void {
        var i: usize = 0;
        while (i < n) : (i += 1) self.push(.{});
    }

    fn pushSide(self: *Ext, s: Side) void {
        self.push(.{ .a = s });
    }

    // The rest of the frame can't be followed: values below this point read
    // as unknown.
    fn lose(self: *Ext) void {
        const f = self.top();
        f.poly = true;
        self.height = f.base;
    }

    fn deadEnd(self: *Ext) void {
        self.lose();
        self.top().dead = true;
    }

    // --- locals ------------------------------------------------------------

    fn symValid(_: *Ext, s: Side) bool {
        return s.has_sym and s.sym_local < LOCALS and last_write[s.sym_local] <= s.sym_stamp;
    }

    fn listLocal(_: *Ext, l: u32) void {
        if (!env_listed[l]) {
            env_listed[l] = true;
            env_list[env_list_len] = l;
            env_list_len += 1;
        }
    }

    fn setLocal(self: *Ext, l: u32, v: Val, stamp: u32) void {
        if (l >= LOCALS) return;
        if (self.top().dead) return;
        last_write[l] = stamp;
        env_stamp[l] = stamp;
        env_has_aff[l] = !v.cmp and v.a.has_aff;
        env_aff[l] = v.a.aff;
        env_has_from[l] = false;
        if (!v.cmp and self.symValid(v.a) and v.a.sym_local != l) {
            env_has_from[l] = true;
            env_from[l] = v.a.sym_local;
            env_from_off[l] = v.a.sym_off;
        }
        self.listLocal(l);
    }

    fn getLocal(_: *Ext, l: u32, ord: usize) Side {
        if (l >= LOCALS) return .{};
        return .{
            .has_aff = env_has_aff[l],
            .aff = env_aff[l],
            .has_sym = true,
            .sym_local = l,
            .sym_stamp = @intCast(ord),
        };
    }

    // Drops facts recorded after stamp hi: they miss some path into a merge.
    fn dropAfter(_: *Ext, hi: u32) void {
        var kept: usize = 0;
        var i: usize = 0;
        while (i < env_list_len) : (i += 1) {
            const l = env_list[i];
            if (env_stamp[l] > hi) {
                env_has_aff[l] = false;
                env_has_from[l] = false;
                env_listed[l] = false;
            } else {
                env_list[kept] = l;
                kept += 1;
            }
        }
        env_list_len = kept;
    }

    fn noteBranch(self: *Ext, depth: u32, stamp: u32) void {
        if (depth >= self.depth) return;
        const target = &frames[self.depth - 1 - depth];
        if (target.kind != 0x03 and stamp < target.merge_hi) target.merge_hi = stamp;
    }

    // --- frames ------------------------------------------------------------

    fn blockArity(_: *Ext, bt: i64) ?struct { params: u32, results: u32 } {
        if (bt == -64) return .{ .params = 0, .results = 0 };
        if (bt < 0) return .{ .params = 0, .results = 1 };
        const t: usize = @intCast(bt);
        if (!types_ok or t >= type_count) return null;
        return .{ .params = type_param_len[t], .results = type_result_len[t] };
    }

    fn openFrame(self: *Ext, kind: u8, ord: usize) CheckError!void {
        const outer = self.top();
        // Past the prepass limit the block type is unknown.
        const arity = if (body_ok) self.blockArity(body_block_type[ord]) else null;
        const params: u32 = if (arity) |a| a.params else 0;
        const results: u32 = if (arity) |a| a.results else 0;
        self.popN(params);
        if (self.depth >= frames.len) return CheckError.TooDeepControl;
        frames[self.depth] = .{
            .kind = kind,
            .base = self.height,
            .params = params,
            .results = results,
            .dead = outer.dead,
            .if_at = @intCast(ord),
        };
        self.depth += 1;
        if (arity == null) self.lose();
        self.pushUnknown(params);
    }

    fn closeFrame(self: *Ext) void {
        const f = frames[self.depth - 1];
        if (f.kind != 0x03) {
            var hi = f.merge_hi;
            if (f.kind == 0x04 and !f.has_else and f.if_at < hi) hi = f.if_at;
            self.dropAfter(hi);
        }
        self.depth -= 1;
        self.height = f.base;
        self.pushUnknown(f.results);
    }

    // On entry to a loop: remember the values of the locals it writes, then
    // forget them, since a backedge may bring any value they take later.
    fn enterLoop(self: *Ext, ord: usize) CheckError!void {
        const loop_idx = self.pending_loop;
        loop_snap_start[loop_idx] = @intCast(snap_count);
        loop_snap_len[loop_idx] = 0;
        self.top().loop_idx = @intCast(loop_idx);
        if (!body_ok) return;
        written_gen += 1;
        const end = body_end[ord];
        var o = ord + 1;
        while (o < end) : (o += 1) {
            const op = body_op[o];
            if (op != 0x21 and op != 0x22) continue;
            const l = body_local[o];
            if (l >= LOCALS or written_mark[l] == written_gen) continue;
            written_mark[l] = written_gen;
            if (env_has_aff[l] and snap_count < MAX_SNAPSHOTS) {
                snap_local[snap_count] = l;
                snap_aff[snap_count] = env_aff[l];
                snap_count += 1;
                loop_snap_len[loop_idx] += 1;
            }
            env_has_aff[l] = false;
            env_has_from[l] = false;
            // Facts about other locals taken from this one go stale.
            last_write[l] = @intCast(ord + 1);
        }
    }

    // --- hooks -------------------------------------------------------------

    pub fn loopStart(self: *Ext, loop_idx: u32) void {
        self.pending_loop = loop_idx;
    }

    pub fn brTableTarget(self: *Ext, depth: u32) void {
        self.noteBranch(depth, self.table_stamp);
    }

    pub fn tag(self: *Ext, cands: *ev.BoundCandidates) void {
        if (self.depth == 0 or self.height <= self.top().base) return;
        const v = stack[self.height - 1];
        var op: u8 = 0;
        var a: Side = .{};
        var b: Side = .{};
        if (v.cmp) {
            op = v.op;
            a = v.a;
            b = v.b;
        } else {
            // A bare i32 condition is the test v != 0.
            op = 0x47;
            a = v.a;
            b = constSide(0);
        }
        var i: usize = 0;
        while (i < cands.len) : (i += 1) {
            const c = &cands.items[i];
            if (c.partner != ev.NO_PARTNER) continue;
            const lim = self.limitFor(c.local, op, a, b) orelse self.limitFor(c.local, op, b, a) orelse continue;
            if (limit_count >= MAX_LIMITS) return;
            limits[limit_count] = lim;
            c.limit = @intCast(limit_count);
            limit_count += 1;
        }
    }

    // A limit when side s is the counter (or a temp holding counter + d) and
    // side other is a known value.
    fn limitFor(self: *Ext, local: u32, op: u8, s: Side, other: Side) ?Limit {
        if (!other.has_aff or !self.symValid(s)) return null;
        var off = s.sym_off;
        if (s.sym_local != local) {
            const t = s.sym_local;
            if (local >= LOCALS or !env_has_from[t] or env_from[t] != local) return null;
            if (last_write[local] >= env_stamp[t]) return null;
            off += env_from_off[t];
        }
        if (off > pow2(31) or off < -pow2(31)) return null;
        return .{ .aff = other.aff, .off = off, .bits = cmpBits(op), .unsigned = cmpUnsigned(op), .eq = cmpEq(op) };
    }

    pub fn loopEnd(self: *Ext, loop_idx: u32) CheckError!void {
        const m = self.loop_base + loop_idx;
        if (!ev.loop_has_backedge_buf[loop_idx]) {
            loop_bound[m] = .{ .c = 1 };
            return;
        }
        var best: ?Bound = null;
        var edge = ev.loop_counter_head_buf[loop_idx];
        while (edge != -1) {
            const i: usize = @intCast(edge);
            edge = ev.loop_counter_next_buf[i];
            const dir = ev.counterBoundDirection(loop_idx, i);
            if (dir == 0) continue;
            const local = ev.loop_counter_local_buf[i];
            const step: u64 = @max(1, ev.loop_counter_min_step_buf[i]);
            const bits: u8 = if (local < LOCALS) local_bits[local] else 64;
            var cand: Bound = if (!ev.loop_counter_nonshrink_buf[i])
                .{ .c = @as(i128, bits) + 2 }
            else
                .{ .c = @divFloor(pow2(bits), @as(i128, step)) + 2 };
            const init = snapshot(loop_idx, local);
            var e = ev.loop_counter_limit_head_buf[i];
            while (e != -1) {
                const ei: usize = @intCast(e);
                e = ev.exit_limit_next_buf[ei];
                if ((ev.exit_limit_dir_buf[ei] & dir) == 0) continue;
                const id = ev.exit_limit_id_buf[ei];
                if (id >= limit_count) continue;
                if (limitBound(dir, step, ev.loop_counter_step_exact_buf[i], init, limits[id])) |b| cand = smaller(cand, b);
            }
            best = if (best) |x| smaller(x, cand) else cand;
        }
        // The proof passed, so some counter bounded it.
        loop_bound[m] = best orelse .{ .c = pow2(64) + 2 };
    }

    pub fn afterInstr(self: *Ext, instr: Instr, ord: usize) CheckError!void {
        const stamp: u32 = @intCast(ord);
        const op = instr.op;
        switch (op) {
            0x00 => self.deadEnd(),
            0x01 => {},
            0x02, 0x03 => {
                try self.openFrame(op, ord);
                if (op == 0x03) try self.enterLoop(ord);
            },
            0x04 => {
                _ = self.pop();
                try self.openFrame(op, ord);
            },
            0x05 => {
                const f = self.top();
                if (stamp < f.merge_hi) f.merge_hi = stamp;
                f.has_else = true;
                self.dropAfter(f.if_at);
                self.height = f.base;
                f.poly = false;
                f.dead = if (self.depth >= 2) frames[self.depth - 2].dead else false;
                self.pushUnknown(f.params);
            },
            0x0b => {
                if (self.depth <= 1) return;
                self.closeFrame();
            },
            0x0c => {
                self.noteBranch(@intCast(instr.imm), stamp);
                self.deadEnd();
            },
            0x0d => {
                _ = self.pop();
                self.noteBranch(@intCast(instr.imm), stamp);
            },
            0x0e => {
                _ = self.pop();
                self.table_stamp = stamp;
                // Targets arrive next; after them nothing falls through.
                self.deadEnd();
            },
            0x0f => self.deadEnd(),
            0x10, 0x12 => {
                const callee: u32 = @intCast(instr.imm);
                try self.call(callee, op == 0x12);
            },
            0x11, 0x13 => {
                _ = self.pop(); // table index operand
                const t: u32 = @intCast(instr.imm);
                try self.recordCall(if (types_ok and t < type_count) typeNode(t) else callRefNode());
                if (types_ok and t < type_count) {
                    self.popN(type_param_len[t]);
                    self.pushUnknown(type_result_len[t]);
                } else self.lose();
                if (op == 0x13) self.deadEnd();
            },
            0x14 => {
                try self.recordCall(callRefNode());
                self.lose();
            },
            0x1a => _ = self.pop(),
            0x1b, 0x1c => {
                const c = self.pop();
                const y = self.pop();
                const x = self.pop();
                self.pushSide(selectSide(x, y, c));
            },
            0x20 => self.pushSide(self.getLocal(@intCast(instr.imm), ord)),
            0x21 => {
                const v = self.pop();
                self.setLocal(@intCast(instr.imm), v, stamp + 1);
            },
            0x22 => {
                var v = self.pop();
                const l: u32 = @intCast(instr.imm);
                self.setLocal(l, v, stamp + 1);
                if (v.cmp) {
                    self.push(v);
                } else {
                    v.a.has_sym = l < LOCALS;
                    v.a.sym_local = l;
                    v.a.sym_off = 0;
                    v.a.sym_stamp = stamp + 1;
                    self.push(v);
                }
            },
            0x23 => self.pushUnknown(1),
            0x24 => _ = self.pop(),
            0x25 => {
                _ = self.pop();
                self.pushUnknown(1);
            },
            0x26 => self.popN(2),
            0x28...0x35 => {
                _ = self.pop();
                self.pushUnknown(1);
            },
            0x36...0x3e => self.popN(2),
            0x3f => self.pushUnknown(1),
            0x40 => {
                _ = self.pop();
                self.pushUnknown(1);
            },
            0x41, 0x42 => self.pushSide(constSide(instr.imm)),
            0x43, 0x44 => self.pushUnknown(1),
            0x45, 0x50 => {
                const x = self.pop();
                if (x.cmp) {
                    self.pushUnknown(1);
                } else {
                    self.push(.{ .cmp = true, .op = if (op == 0x45) 0x46 else 0x51, .a = x.a, .b = constSide(0) });
                }
            },
            0x46...0x4f, 0x51...0x5a => {
                const b = self.pop();
                const a = self.pop();
                if (a.cmp or b.cmp) {
                    self.pushUnknown(1);
                } else {
                    self.push(.{ .cmp = true, .op = op, .a = a.a, .b = b.a });
                }
            },
            0x5b...0x66, 0x92...0x98, 0xa0...0xa6 => {
                self.popN(2);
                self.pushUnknown(1);
            },
            0x67...0x69, 0x79...0x7b, 0x8b...0x91, 0x99...0x9f, 0xa8...0xab, 0xae...0xc4 => {
                _ = self.pop();
                self.pushUnknown(1);
            },
            0x6a...0x78 => self.binary(op, 32),
            0x7c...0x8a => self.binary(op - 0x12, 64),
            0xa7 => { // i32.wrap_i64
                const x = self.pop();
                self.pushSide(if (!x.cmp and x.a.has_aff and affFits(x.a.aff, 32)) constAff(x.a.aff) else .{});
            },
            0xac, 0xad => { // i64.extend_i32_s/u
                const x = self.pop();
                var out: Side = .{};
                if (!x.cmp and x.a.has_aff) {
                    if (affAs(x.a.aff, 32, op == 0xad)) |a| out = constAff(a);
                }
                self.pushSide(out);
            },
            0xd0, 0xd2 => self.pushUnknown(1),
            0xd1 => {
                _ = self.pop();
                self.pushUnknown(1);
            },
            0xfc => switch (instr.subop) {
                0...7 => {
                    _ = self.pop();
                    self.pushUnknown(1);
                },
                8, 10, 11, 12, 14, 17 => self.popN(3),
                9, 13 => {},
                15 => {
                    self.popN(2);
                    self.pushUnknown(1);
                },
                16 => self.pushUnknown(1),
                else => self.lose(),
            },
            // SIMD, atomics and anything newer: not followed.
            else => self.lose(),
        }
    }

    fn binary(self: *Ext, op32: u8, bits: u8) void {
        const bv = self.pop();
        const av = self.pop();
        if (av.cmp or bv.cmp) {
            self.pushUnknown(1);
            return;
        }
        const a = av.a;
        const b = bv.a;
        var out: Side = .{};
        switch (op32) {
            0x6a, 0x6b => { // add, sub
                const is_add = op32 == 0x6a;
                if (a.has_aff and b.has_aff) {
                    const r: Aff = if (is_add)
                        .{ .c = a.aff.c + b.aff.c, .k = a.aff.k + b.aff.k }
                    else
                        .{ .c = a.aff.c - b.aff.c, .k = a.aff.k - b.aff.k };
                    out = wrapAff(r, bits);
                }
                if (a.has_sym and b.has_aff and b.aff.k == 0) {
                    out.has_sym = true;
                    out.sym_local = a.sym_local;
                    out.sym_stamp = a.sym_stamp;
                    out.sym_off = if (is_add) a.sym_off + b.aff.c else a.sym_off - b.aff.c;
                } else if (is_add and b.has_sym and a.has_aff and a.aff.k == 0) {
                    out.has_sym = true;
                    out.sym_local = b.sym_local;
                    out.sym_stamp = b.sym_stamp;
                    out.sym_off = b.sym_off + a.aff.c;
                }
            },
            0x6c => { // mul by a constant
                if (a.has_aff and b.has_aff and (a.aff.k == 0 or b.aff.k == 0)) {
                    const scale = if (a.aff.k == 0) a.aff.c else b.aff.c;
                    const x = if (a.aff.k == 0) b.aff else a.aff;
                    if (@abs(scale) < pow2(64) and @abs(x.c) < pow2(64) and @abs(x.k) < pow2(64))
                        out = wrapAff(.{ .c = x.c * scale, .k = x.k * scale }, bits);
                }
            },
            0x74 => { // shl by a constant
                if (a.has_aff and b.has_aff and b.aff.k == 0) {
                    const s: u8 = @intCast(@mod(b.aff.c, bits));
                    if (@abs(a.aff.c) < pow2(64) and @abs(a.aff.k) < pow2(64))
                        out = wrapAff(.{ .c = a.aff.c << @intCast(s), .k = a.aff.k << @intCast(s) }, bits);
                }
            },
            else => {
                if (a.has_aff and b.has_aff and a.aff.k == 0 and b.aff.k == 0) {
                    if (constOp(op32, a.aff.c, b.aff.c, bits)) |r| out = constSide(r);
                }
            },
        }
        self.pushSide(out);
    }

    fn recordCall(self: *Ext, callee: u32) CheckError!void {
        if (call_count >= MAX_CALL_SITES) return CheckError.TooManyFunctions;
        call_callee[call_count] = callee;
        call_loop[call_count] = self.innermostLoop();
        call_count += 1;
    }

    fn innermostLoop(self: *Ext) i32 {
        var d = self.depth;
        while (d > 0) {
            d -= 1;
            if (frames[d].kind == 0x03 and frames[d].loop_idx >= 0) return @intCast(self.loop_base + @as(usize, @intCast(frames[d].loop_idx)));
        }
        return -1;
    }

    fn call(self: *Ext, callee: u32, tail: bool) CheckError!void {
        if (callee >= func_count) {
            self.lose();
            return;
        }
        const t = func_type[callee];
        if (!types_ok or t >= type_count) {
            self.lose();
            if (callee >= import_func_count) try self.recordCall(callee);
            return;
        }
        const np = type_param_len[t];
        // Arguments, last first.
        var i: u32 = np;
        while (i > 0) {
            i -= 1;
            const v = self.pop();
            if (callee < import_func_count or i >= MAX_PARAMS_TRACKED) continue;
            const known = !v.cmp and v.a.has_aff;
            joinParam(callee, i, known, v.a.aff);
        }
        if (callee >= import_func_count) try self.recordCall(callee);
        self.pushUnknown(type_result_len[t]);
        if (tail) self.deadEnd();
    }
};

fn sameSide(p: Side, q: Side) bool {
    if (p.has_sym and q.has_sym and p.sym_local == q.sym_local and p.sym_off == q.sym_off and p.sym_stamp == q.sym_stamp) return true;
    return p.has_aff and q.has_aff and p.aff.c == q.aff.c and p.aff.k == q.aff.k;
}

// select(x, y, c): when c compares x with y, the result is their minimum or
// maximum, which is known when one of them is the smaller for every n, as in
// the min(input_size, cap) a render function starts with.
fn selectSide(x: Val, y: Val, c: Val) Side {
    if (x.cmp or y.cmp) return .{};
    if (sameSide(x.a, y.a)) return x.a;
    if (!c.cmp or cmpEq(c.op) or !x.a.has_aff or !y.a.has_aff) return .{};
    const lt = switch (c.op) {
        0x48, 0x49, 0x4c, 0x4d, 0x53, 0x54, 0x57, 0x58 => true,
        else => false,
    };
    var is_min: bool = undefined;
    if (sameSide(c.a, x.a) and sameSide(c.b, y.a)) {
        is_min = lt;
    } else if (sameSide(c.a, y.a) and sameSide(c.b, x.a)) {
        is_min = !lt;
    } else return .{};
    const bits = cmpBits(c.op);
    const unsigned = cmpUnsigned(c.op);
    const xa = affAs(x.a.aff, bits, unsigned) orelse return .{};
    const ya = affAs(y.a.aff, bits, unsigned) orelse return .{};
    const n = capOrZero();
    const x_le = xa.c <= ya.c and xa.at(n) <= ya.at(n);
    const y_le = ya.c <= xa.c and ya.at(n) <= xa.at(n);
    if (x_le) return if (is_min) x.a else y.a;
    if (y_le) return if (is_min) y.a else x.a;
    return .{};
}

fn constAff(a: Aff) Side {
    return .{ .has_aff = true, .aff = a };
}

// Keeps a sum in range: constants wrap like Wasm does; a value that grows
// with n is dropped unless it fits for every n.
fn wrapAff(r: Aff, bits: u8) Side {
    if (r.k == 0) {
        const full = pow2(bits);
        var c = @mod(r.c, full);
        if (c >= full) c -= full;
        return constSide(c);
    }
    if (affFits(r, bits)) return constAff(r);
    return .{};
}

fn constOp(op32: u8, x: i128, y: i128, bits: u8) ?i128 {
    const mask = pow2(bits) - 1;
    const ux: u64 = @intCast(x & mask);
    const uy: u64 = @intCast(y & mask);
    const r: u64 = if (bits == 32) blk: {
        const a: u32 = @truncate(ux);
        const b: u32 = @truncate(uy);
        const sa: i32 = @bitCast(a);
        const sb: i32 = @bitCast(b);
        break :blk switch (op32) {
            0x6d => if (b == 0 or (sa == std.math.minInt(i32) and sb == -1)) return null else @as(u32, @bitCast(@divTrunc(sa, sb))),
            0x6e => if (b == 0) return null else a / b,
            0x6f => if (b == 0) return null else @as(u32, @bitCast(if (sb == -1) 0 else @rem(sa, sb))),
            0x70 => if (b == 0) return null else a % b,
            0x71 => a & b,
            0x72 => a | b,
            0x73 => a ^ b,
            0x75 => @as(u32, @bitCast(sa >> @intCast(b & 31))),
            0x76 => a >> @intCast(b & 31),
            0x77 => std.math.rotl(u32, a, b & 31),
            0x78 => std.math.rotr(u32, a, b & 31),
            else => return null,
        };
    } else blk: {
        const a = ux;
        const b = uy;
        const sa: i64 = @bitCast(a);
        const sb: i64 = @bitCast(b);
        break :blk switch (op32) {
            0x6d => if (b == 0 or (sa == std.math.minInt(i64) and sb == -1)) return null else @as(u64, @bitCast(@divTrunc(sa, sb))),
            0x6e => if (b == 0) return null else a / b,
            0x6f => if (b == 0) return null else @as(u64, @bitCast(if (sb == -1) 0 else @rem(sa, sb))),
            0x70 => if (b == 0) return null else a % b,
            0x71 => a & b,
            0x72 => a | b,
            0x73 => a ^ b,
            0x75 => @as(u64, @bitCast(sa >> @intCast(b & 63))),
            0x76 => a >> @intCast(b & 63),
            0x77 => std.math.rotl(u64, a, b & 63),
            0x78 => std.math.rotr(u64, a, b & 63),
            else => return null,
        };
    };
    return r;
}

fn joinParam(f: u32, i: u32, known: bool, aff: Aff) void {
    if (param_open[f]) return;
    switch (param_state[f][i]) {
        .none => {
            param_state[f][i] = if (known) .known else .unknown;
            param_aff[f][i] = aff;
        },
        .known => {
            if (!known or param_aff[f][i].c != aff.c or param_aff[f][i].k != aff.k) param_state[f][i] = .unknown;
        },
        .unknown => {},
    }
}

fn snapshot(loop_idx: u32, local: u32) ?Aff {
    const start = loop_snap_start[loop_idx];
    var i: u32 = 0;
    while (i < loop_snap_len[loop_idx]) : (i += 1) {
        if (snap_local[start + i] == local) return snap_aff[start + i];
    }
    return null;
}

// The smaller of two bounds at the input cap: either is a valid bound, so
// prefer the one that is lower where it matters most.
fn smaller(x: Bound, y: Bound) Bound {
    const xa = x.atCapTimes(y.den);
    const ya = y.atCapTimes(x.den);
    if (xa != ya) return if (xa < ya) x else y;
    return if (x.c * y.den <= y.c * x.den) x else y;
}

// How many times the body can run when a counter moving in dir by at least
// step (exactly step, when exact) leaves at lim.
fn limitBound(dir: u8, step: u64, exact: bool, init: ?Aff, lim: Limit) ?Bound {
    // An increasing counter with no known start counts from 0 or above as
    // an unsigned value; for an equality exit that is the only reading under
    // which it reaches the limit without wrapping.
    const as_unsigned = lim.unsigned or (lim.eq and init == null);
    const l = affAs(lim.aff, lim.bits, as_unsigned) orelse return null;
    const start: ?Aff = if (init) |i| affAs(i, lim.bits, as_unsigned) else null;
    var dist: Aff = undefined;
    if (dir == ev.DIR_INC) {
        if (start) |s| {
            dist = .{ .c = l.c - lim.off - s.c, .k = l.k - s.k };
        } else {
            if (!as_unsigned or lim.off < 0) return null;
            dist = .{ .c = l.c - lim.off, .k = l.k };
        }
    } else {
        const s = start orelse return null;
        dist = .{ .c = s.c + lim.off - l.c, .k = s.k - l.k };
    }
    if (lim.eq) {
        // An equality exit is only reached if the counter lands on it: every
        // step the same size, and the distance a whole number of steps (any
        // distance, for steps of 1).
        const s: i128 = step;
        if (!exact or dist.c < 0 or dist.at(capOrZero()) < 0) return null;
        if (step != 1 and (start == null or @mod(dist.c, s) != 0 or @mod(dist.k, s) != 0)) return null;
    }
    // The body runs while the counter is short of the limit: at most
    // floor(dist / step) + 1 times, and once more if the test comes after
    // the update.
    const s: i128 = step;
    return .{ .c = @max(dist.c, 0) + 2 * s, .k = @max(dist.k, 0), .den = s };
}

// ---------------------------------------------------------------------------
// Driver
// ---------------------------------------------------------------------------

fn parseLocals(f: u32, body: []const u8) CheckError!void {
    var l: usize = 0;
    while (l < LOCALS) : (l += 1) {
        local_bits[l] = 64;
        env_has_aff[l] = false;
        env_has_from[l] = false;
        env_listed[l] = false;
        env_stamp[l] = 0;
        last_write[l] = 0;
        written_mark[l] = 0;
    }
    env_list_len = 0;
    written_gen = 0;
    const t = func_type[f];
    var idx: usize = 0;
    if (types_ok and t < type_count) {
        var p: u32 = 0;
        while (p < type_param_len[t]) : (p += 1) {
            if (idx < LOCALS) {
                local_bits[idx] = if (type_vals[type_param_start[t] + p] == 0x7f) 32 else 64;
                if (p < MAX_PARAMS_TRACKED and !param_open[f] and param_state[f][p] == .known) {
                    env_has_aff[idx] = true;
                    env_aff[idx] = param_aff[f][p];
                    env_listed[idx] = true;
                    env_list[env_list_len] = @intCast(idx);
                    env_list_len += 1;
                }
            }
            idx += 1;
        }
        // n: the input size render is called with.
        if (render_func != null and render_func.? == f and have_cap and type_param_len[t] >= 1 and type_vals[type_param_start[t]] == 0x7f) {
            env_has_aff[0] = true;
            env_aff[0] = .{ .c = 0, .k = 1 };
            if (!env_listed[0]) {
                env_listed[0] = true;
                env_list[env_list_len] = 0;
                env_list_len += 1;
            }
        }
    }
    // Declared locals start at zero.
    var r = Reader.init(body);
    const decls = try r.readVarU32();
    var d: u32 = 0;
    while (d < decls) : (d += 1) {
        const count = try r.readVarU32();
        const vt = try wasm_reader.readValType(&r);
        var c: u32 = 0;
        while (c < count and idx < LOCALS) : (c += 1) {
            local_bits[idx] = if (vt == 0x7f) 32 else 64;
            if (vt == 0x7f or vt == 0x7e) {
                env_has_aff[idx] = true;
                env_aff[idx] = .{};
                env_listed[idx] = true;
                env_list[env_list_len] = @intCast(idx);
                env_list_len += 1;
            }
            idx += 1;
        }
        if (idx >= LOCALS) break;
    }
}

fn analyzeFunction(wasm: []const u8, f: u32) CheckError!void {
    const body = wasm[func_body_off[f]..][0..func_body_len[f]];
    ev.body_base = func_body_off[f];
    ev.fail_offset = ev.body_base;

    var pre = BodyPrepass{ .body = body };
    try wasm_reader.walkFunctionBody(&pre, body);
    body_ok = !pre.too_big;
    body_instrs = pre.count;
    try parseLocals(f, body);
    limit_count = 0;
    snap_count = 0;
    call_count = 0;

    func_loop_start[f] = @intCast(module_loop_count);
    var ext = Ext{ .func = f, .loop_base = module_loop_count };
    const results: u32 = if (types_ok and func_type[f] < type_count) type_result_len[func_type[f]] else 0;
    frames[0] = .{ .kind = 0x02, .base = 0, .results = results, .params = 0 };
    ext.depth = 1;
    // Loops arrive in order, so their module slots can be filled as they open.
    var counter = LoopCounter{ .ext = &ext };
    try ev.analyzeBody(body, &counter);
    func_loop_count[f] = @intCast(module_loop_count - func_loop_start[f]);

    // Totals within one call: each loop's bound times its parents'.
    var m = func_loop_start[f];
    while (m < module_loop_count) : (m += 1) {
        const own = Poly.fromBound(loop_bound[m]);
        loop_local_total[m] = if (loop_parent[m] >= 0) Poly.mul(own, loop_local_total[@intCast(loop_parent[m])]) else own;
    }
    // Calls this function makes, as many times as their loop runs.
    if (ordered[f]) {
        var c: usize = 0;
        while (c < call_count) : (c += 1) {
            const per_call = if (call_loop[c] >= 0) loop_local_total[@intCast(call_loop[c])] else Poly.constant(1);
            const callee = call_callee[c];
            invocations[callee] = Poly.add(invocations[callee], Poly.mul(per_call, invocations[f]));
        }
    }
}

// Wraps Ext to also give each loop a module slot and its parent as it opens.
const LoopCounter = struct {
    ext: *Ext,

    pub fn afterInstr(self: *LoopCounter, instr: Instr, ord: usize) CheckError!void {
        if (instr.op == 0x03) {
            if (module_loop_count >= MAX_MODULE_LOOPS) return CheckError.TooManyLoops;
            const m = module_loop_count;
            module_loop_count += 1;
            loop_offset[m] = ev.loop_offset_buf[self.ext.pending_loop];
            loop_parent[m] = self.ext.innermostLoop();
            loop_bound[m] = .{ .c = 1 };
        }
        try self.ext.afterInstr(instr, ord);
    }

    pub fn brTableTarget(self: *LoopCounter, depth: u32) void {
        self.ext.brTableTarget(depth);
    }

    pub fn tag(self: *LoopCounter, cands: *ev.BoundCandidates) void {
        self.ext.tag(cands);
    }

    pub fn loopStart(self: *LoopCounter, loop_idx: u32) void {
        self.ext.loopStart(loop_idx);
    }

    pub fn loopEnd(self: *LoopCounter, loop_idx: u32) CheckError!void {
        try self.ext.loopEnd(loop_idx);
    }
};

fn resetModule() void {
    type_count = 0;
    types_ok = true;
    type_vals_len = 0;
    import_func_count = 0;
    func_count = 0;
    table_all = false;
    render_func = null;
    cap_func = null;
    have_cap = false;
    cap = 0;
    edge_count = 0;
    module_loop_count = 0;
}

fn analyzeModule(wasm: []const u8) CheckError!void {
    module_start = @intFromPtr(wasm.ptr);
    ev.fail_offset = 0;
    resetModule();
    try wasm_reader.checkHeader(wasm);

    var r = Reader.init(wasm[8..]);
    var defined: u32 = 0;
    var have_function_section = false;
    var have_code_section = false;
    var name_payload: ?[]const u8 = null;
    while (r.remaining() > 0) {
        ev.fail_offset = @intCast(8 + r.off);
        const id = try r.readByte();
        const size = try r.readVarU32();
        const payload = try r.readN(size);
        switch (id) {
            0 => {
                var c = Reader.init(payload);
                const name = c.readN(c.readVarU32() catch continue) catch continue;
                if (std.mem.eql(u8, name, "name")) name_payload = payload[c.off..];
            },
            1 => try parseTypeSection(payload),
            2 => try parseImportSection(payload),
            3 => {
                defined = try parseFunctionSection(payload);
                have_function_section = true;
            },
            7 => try parseExportSection(payload),
            8 => {
                var s = Reader.init(payload);
                const f = try s.readVarU32();
                if (f < func_count) func_entry_calls[f] += 1;
            },
            9 => parseElementSection(payload) catch {
                table_all = true;
            },
            10 => {
                try parseCodeSection(payload, defined);
                have_code_section = true;
            },
            else => {},
        }
    }
    if (have_function_section and !have_code_section) {
        ev.fail_offset = @intCast(wasm.len);
        return CheckError.InvalidWasm;
    }
    if (name_payload) |p| parseNameSection(p);
    if (cap_func) |cf| {
        if (cf >= import_func_count) {
            var cb = ConstBody{};
            wasm_reader.walkFunctionBody(&cb, wasm[func_body_off[cf]..][0..func_body_len[cf]]) catch {};
            if (cb.value) |v| {
                // An i32 cap reads as unsigned.
                cap = @as(u32, @bitCast(@as(i32, @truncate(v))));
                have_cap = true;
            }
        }
    }

    // The proof alone first, in module order, so a rejection names the same
    // loop wasm-bounded-loops would.
    var f: u32 = import_func_count;
    while (f < func_count) : (f += 1) {
        ev.body_base = func_body_off[f];
        ev.fail_offset = ev.body_base;
        var plain = ev.NoExt{};
        try ev.analyzeBody(wasm[func_body_off[f]..][0..func_body_len[f]], &plain);
    }

    try buildCallGraph(wasm);
    var i: usize = 0;
    while (i < node_count) : (i += 1) {
        const node = order[i];
        if (node < func_count) {
            if (node >= import_func_count) try analyzeFunction(wasm, node);
            continue;
        }
        // A call_indirect type or call_ref node passes its calls on.
        if (!ordered[node]) continue;
        var e = adj_start[node];
        while (e < adj_start[node + 1]) : (e += 1) {
            const g = adj[e];
            invocations[g] = Poly.add(invocations[g], invocations[node]);
        }
    }
}

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

const Out = struct {
    len: usize = 0,
    overflow: bool = false,

    fn write(self: *Out, s: []const u8) void {
        if (self.len + s.len > OUTPUT_CAP) {
            self.overflow = true;
            return;
        }
        @memcpy(output_buf[self.len..][0..s.len], s);
        self.len += s.len;
    }

    fn uint(self: *Out, v: u128) void {
        var buf: [40]u8 = undefined;
        const s = std.fmt.bufPrint(&buf, "{d}", .{v}) catch unreachable;
        self.write(s);
    }

    fn field(self: *Out, s: []const u8) void {
        var needs_quotes = false;
        for (s) |c| {
            if (c == ',' or c == '"' or c == '\n' or c == '\r') needs_quotes = true;
        }
        if (!needs_quotes) {
            self.write(s);
            return;
        }
        self.write("\"");
        for (s) |c| {
            if (c == '"') self.write("\"\"") else self.write(&[_]u8{c});
        }
        self.write("\"");
    }

    fn poly(self: *Out, p: Poly) void {
        if (p.unbounded) return self.write("unbounded");
        if (p.overflow) return self.write("overflow");
        if (p.den == 1) return self.terms(p);
        var nonzero: usize = 0;
        for (p.coef) |c| {
            if (c != 0) nonzero += 1;
        }
        if (nonzero > 1) self.write("(");
        self.terms(p);
        if (nonzero > 1) self.write(")");
        self.write("/");
        self.uint(p.den);
    }

    fn terms(self: *Out, p: Poly) void {
        var any = false;
        var d: usize = POLY_DEGREE + 1;
        while (d > 0) {
            d -= 1;
            const c = p.coef[d];
            if (c == 0) continue;
            if (any) self.write("+");
            any = true;
            if (d == 0) {
                self.uint(c);
                continue;
            }
            if (c != 1) {
                self.uint(c);
                self.write("*");
            }
            self.write("n");
            if (d > 1) {
                self.write("^");
                self.uint(d);
            }
        }
        if (!any) self.write("0");
    }
};

fn writeCsv(wasm: []const u8) Out {
    var out = Out{};
    out.write(CSV_HEADER);
    var worst = Poly{};
    var f: u32 = import_func_count;
    while (f < func_count) : (f += 1) {
        var m = func_loop_start[f];
        const end = m + func_loop_count[f];
        while (m < end) : (m += 1) {
            const name = wasm[func_name_off[f]..][0..func_name_len[f]];
            if (name.len > 0 and std.unicode.utf8ValidateSlice(name)) {
                out.field(name);
            } else {
                out.write("func[");
                out.uint(f);
                out.write("]");
            }
            out.write(",");
            out.uint(loop_offset[m]);
            out.write(",");
            out.poly(Poly.fromBound(loop_bound[m]));
            out.write(",");
            const total = Poly.mul(loop_local_total[m], invocations[f]);
            out.poly(total);
            out.write("\n");
            worst = Poly.add(worst, total);
        }
    }
    out.write("worst case,,,");
    out.poly(worst);
    out.write("\n");
    if (have_cap) {
        out.write("worst case at n=");
        out.uint(@intCast(cap));
        out.write(",,,");
        if (worst.evalAt(@intCast(cap))) |v| out.uint(v) else out.poly(worst);
        out.write("\n");
    }
    return out;
}

// ---------------------------------------------------------------------------
// Render
// ---------------------------------------------------------------------------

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

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

const RenderOutcome = struct {
    output_size_or_failure: u32,
    failed: u1,
};

fn renderOutcome(input_size: u32) RenderOutcome {
    if (input_size > INPUT_CAP) @trap();
    const wasm = input_buf[0..input_size];
    analyzeModule(wasm) catch |err| {
        return .{ .output_size_or_failure = ev.fail_offset * FAILURE_MODES + @intFromEnum(failureMode(err)), .failed = 1 };
    };
    const out = writeCsv(wasm);
    // Each row is at most a few hundred bytes and loops are capped, so this
    // only trips on enormous names.
    if (out.overflow) @trap();
    return .{ .output_size_or_failure = @intCast(out.len), .failed = 0 };
}

export fn render(input_size: u32) RenderResult {
    const result = renderOutcome(input_size);
    return .{
        .output_size_or_failure = result.output_size_or_failure,
        .output_ptr = if (result.failed == 1) 0 else @intCast(@intFromPtr(&output_buf)),
        .failed = result.failed,
    };
}

// ---------------------------------------------------------------------------
// Tests. Each module has `input_bytes_cap` returning 1024, and an exported
// `render(n: i32)` whose body (local declarations included) is given.
// ---------------------------------------------------------------------------

fn testModule(comptime extra_funcs: u8, comptime render_body: []const u8, comptime extra_bodies: []const u8) []const u8 {
    const cap_body = [_]u8{ 0x05, 0x00, 0x41, 0x80, 0x08, 0x0b };
    const types = [_]u8{ 0x02, 0x60, 0x00, 0x01, 0x7f, 0x60, 0x01, 0x7f, 0x00 };
    const funcs = [_]u8{2 + extra_funcs} ++ [_]u8{ 0x00, 0x01 } ++ [_]u8{0x01} ** extra_funcs;
    const exports = [_]u8{0x02} ++ [_]u8{15} ++ "input_bytes_cap".* ++ [_]u8{ 0x00, 0x00 } ++ [_]u8{6} ++ "render".* ++ [_]u8{ 0x00, 0x01 };
    const render_full = [_]u8{@intCast(render_body.len + 1)} ++ render_body[0..render_body.len].* ++ [_]u8{0x0b};
    const code = [_]u8{2 + extra_funcs} ++ cap_body ++ render_full ++ extra_bodies[0..extra_bodies.len].*;
    const out = [_]u8{ 0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00 } ++
        [_]u8{ 0x01, types.len } ++ types ++
        [_]u8{ 0x03, funcs.len } ++ funcs ++
        [_]u8{ 0x07, exports.len } ++ exports ++
        [_]u8{ 0x0a, code.len } ++ code;
    return &out;
}

fn runCsv(module: []const u8) ![]const u8 {
    @memcpy(input_buf[0..module.len], module);
    const result = renderOutcome(@intCast(module.len));
    try std.testing.expectEqual(@as(u1, 0), result.failed);
    return output_buf[0..result.output_size_or_failure];
}

fn expectRows(module: []const u8, comptime rows: []const []const u8) !void {
    const csv = try runCsv(module);
    for (rows) |row| {
        if (std.mem.indexOf(u8, csv, row) == null) {
            std.debug.print("missing row {s} in:\n{s}\n", .{ row, csv });
            return error.TestExpectedEqual;
        }
    }
}

// for (i = 0; i < n; i++) {}
const count_to_n = [_]u8{
    0x01, 0x01, 0x7f, // local i
    0x02, 0x40, 0x03,
    0x40,
    0x20, 0x01, 0x20, 0x00, 0x4f, 0x0d, 0x01, // br_if out if i >= n
    0x20, 0x01, 0x41, 0x01, 0x6a, 0x21, 0x01, // i += 1
    0x0c, 0x00, 0x0b, 0x0b,
};

test "a counter up to the input size runs at most n + 2 times" {
    try expectRows(testModule(0, &count_to_n, &.{}), &.{
        "function,offset,bound,total\n",
        "render,",
        ",n+2,n+2\n",
        "worst case,,,n+2\n",
        "worst case at n=1024,,,1026\n",
    });
}

test "a nested fixed loop multiplies by the outer bound" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x02, 0x7f, // locals i, j
        0x02, 0x40, 0x03,
        0x40,
        0x20, 0x01, 0x20, 0x00, 0x4f, 0x0d, 0x01, // br_if out if i >= n
        0x41, 0x00, 0x21, 0x02, // j = 0
        0x02, 0x40, 0x03, 0x40,
        0x20, 0x02, 0x41, 0x08, 0x4f, 0x0d, 0x01, // br_if out if j >= 8
        0x20, 0x02, 0x41, 0x01, 0x6a, 0x21, 0x02, // j += 1
        0x0c, 0x00, 0x0b, 0x0b,
        0x20, 0x01, 0x41, 0x01, 0x6a, 0x21, 0x01, // i += 1
        0x0c, 0x00, 0x0b, 0x0b,
    }, &.{}), &.{ ",n+2,n+2\n", ",10,10*n+20\n", "worst case,,,11*n+22\n" });
}

test "a stride divides the distance" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x01, 0x7f,
        0x02, 0x40, 0x03,
        0x40,
        0x20, 0x01, 0x20, 0x00, 0x4f, 0x0d, 0x01, // br_if out if i >= n
        0x20, 0x01, 0x41, 0x04, 0x6a, 0x21, 0x01, // i += 4
        0x0c, 0x00, 0x0b, 0x0b,
    }, &.{}), &.{",(n+8)/4,(n+8)/4\n"});
}

test "a countdown from a constant to zero" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x01, 0x7f,
        0x41, 0xe4, 0x00, 0x21, 0x01, // f = 100
        0x03, 0x40,
        0x20, 0x01, 0x41, 0x7f, 0x6a, 0x21, 0x01, // f -= 1
        0x20, 0x01, 0x0d, 0x00, // br_if back while f != 0
        0x0b,
    }, &.{}), &.{",102,102\n"});
}

test "an equality exit the step can skip over falls back to the type's range" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x01, 0x7f,
        0x02, 0x40, 0x03,
        0x40,
        0x20, 0x01, 0x41, 0x0a, 0x46, 0x0d, 0x01, // br_if out if i == 10
        0x20, 0x01, 0x41, 0x03, 0x6a, 0x21, 0x01, // i += 3
        0x0c, 0x00, 0x0b, 0x0b,
    }, &.{}), &.{",1431655767,1431655767\n"});
}

test "an equality exit a whole number of steps away" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x01, 0x7f,
        0x02, 0x40, 0x03,
        0x40,
        0x20, 0x01, 0x41, 0x0c, 0x46, 0x0d, 0x01, // br_if out if i == 12
        0x20, 0x01, 0x41, 0x03, 0x6a, 0x21, 0x01, // i += 3
        0x0c, 0x00, 0x0b, 0x0b,
    }, &.{}), &.{",6,6\n"});
}

test "min(n, cap) still reads as n" {
    try expectRows(testModule(0, &[_]u8{
        0x01, 0x01, 0x7f,
        0x20, 0x00, 0x41, 0x80, 0x08, 0x20, 0x00, 0x41, 0x80, 0x08, 0x49, 0x1b, 0x21, 0x00, // n = n < 1024 ? n : 1024
    } ++ count_to_n[3..].*, &.{}), &.{",n+2,n+2\n"});
}

test "a helper called in a loop runs once per iteration, and sees its argument" {
    // render: for (i = 0; i < n; i++) helper(n); helper(len): for (j = 0; j < len; j++)
    try expectRows(testModule(1, &[_]u8{
        0x01, 0x01, 0x7f,
        0x02, 0x40, 0x03,
        0x40, 0x20, 0x01,
        0x20, 0x00, 0x4f,
        0x0d, 0x01,
        0x20, 0x00, 0x10, 0x02, // helper(n)
        0x20, 0x01, 0x41, 0x01,
        0x6a, 0x21, 0x01, 0x0c,
        0x00, 0x0b, 0x0b,
    }, &([_]u8{count_to_n.len + 1} ++ count_to_n ++ [_]u8{0x0b})), &.{ "render,", ",n+2,n+2\n", "func[2],", ",n+2,n^2+4*n+4\n" });
}

const recursive_helper = [_]u8{
    0x01, 0x01, 0x7f,
    0x02, 0x40, 0x03,
    0x40,
    0x20, 0x01, 0x41, 0x05, 0x4f, 0x0d, 0x01, // br_if out if j >= 5
    0x20, 0x01, 0x41, 0x01, 0x6a, 0x21, 0x01, // j += 1
    0x0c, 0x00, 0x0b, 0x0b,
    0x20, 0x00, 0x10, 0x02, // helper(len): calls itself
    0x0b,
};

test "recursion makes totals unbounded" {
    try expectRows(testModule(1, &[_]u8{ 0x00, 0x41, 0x00, 0x10, 0x02 }, &([_]u8{recursive_helper.len} ++ recursive_helper)), &.{ ",7,unbounded\n", "worst case,,,unbounded\n" });
}

test "rejects what wasm-bounded-loops rejects, with the same detail" {
    const module = comptime testModule(0, &[_]u8{ 0x00, 0x03, 0x40, 0x0c, 0x00, 0x0b }, &.{});
    @memcpy(input_buf[0..module.len], module);
    const result = renderOutcome(@intCast(module.len));
    try std.testing.expectEqual(@as(u1, 1), result.failed);
    const loop_offset_in_module = std.mem.lastIndexOf(u8, module, &[_]u8{ 0x03, 0x40, 0x0c, 0x00 }).?;
    try std.testing.expectEqual(@as(u32, @intCast(loop_offset_in_module)) * FAILURE_MODES, result.output_size_or_failure);
}

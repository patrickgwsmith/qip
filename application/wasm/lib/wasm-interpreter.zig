//! Deterministic, instruction-stepped interpreter for a small QIP Wasm profile.
//!
//! The initial profile accepts one fixed wasm32 memory, direct calls, one fixed
//! `funcref` table,
//! active function-index element segments, `call_indirect`, structured control
//! flow, active data segments, numeric locals and globals, scalar loads/stores,
//! `memory.copy`/`memory.fill`, and a deliberately small SIMD subset.
//! Integer execution is substantially complete; unsupported floating-point
//! operations trap after their operands and types have been decoded.
//! A caller supplies the module bytes and asks the machine to enter the
//! exported `render(i32) -> i64` function. Each call to `step` executes exactly
//! one target instruction and updates factual counters used by debugger UIs.
//!
//! A caller can opt in to function imports with `LoadOptions`. A call to an
//! imported function pauses the machine in `awaiting_host` with the popped
//! arguments in `host_call`. The caller performs the call, then continues with
//! `resumeHostCall` or stops with `trapHostCall`. Table, memory, and global
//! imports are not supported.

const std = @import("std");
const builtin = @import("builtin");

pub const MAX_MODULE_BYTES: usize = 4 * 1024 * 1024;
pub const MAX_TARGET_MEMORY_BYTES: usize = 192 * 1024 * 1024;
pub const WASM_PAGE_BYTES: usize = 65536;
pub const MAX_TARGET_MEMORY_PAGES: usize = MAX_TARGET_MEMORY_BYTES / WASM_PAGE_BYTES;
const MEMORY_PAGE_WORD_BITS: usize = @bitSizeOf(u64);
pub const MAX_TYPES: usize = 2048;
pub const MAX_FUNCTIONS: usize = 4096;
pub const MAX_TABLE_ENTRIES: usize = 4096;
pub const MAX_GLOBALS: usize = 2048;
pub const MAX_EXPORTS: usize = 1024;
pub const MAX_ELEMENT_SEGMENTS: usize = 512;
pub const MAX_DATA_SEGMENTS: usize = 512;
pub const MAX_INSTRUCTIONS: usize = 131072;
pub const MAX_BRANCH_TABLE_TARGETS: usize = 65536;
pub const MAX_VALUES: usize = 32768;
pub const MAX_LOCALS: usize = 32768;
pub const MAX_LOCAL_TYPES: usize = 131072;
pub const MAX_FRAMES: usize = 256;
pub const MAX_CONTROLS: usize = 4096;
pub const MAX_FUNCTION_PARAMETERS: usize = 64;
pub const MAX_IMPORTS: usize = 256;
const NO_INSTRUCTION: u32 = std.math.maxInt(u32);
const NO_FUNCTION: u32 = std.math.maxInt(u32);

pub const Error = error{
    InvalidWasm,
    UnexpectedEOF,
    InvalidLeb,
    InvalidSection,
    InvalidType,
    InvalidIndex,
    UnsupportedFeature,
    TooManyItems,
    MissingMemory,
    MissingMemoryExport,
    MissingRender,
    InvalidRenderSignature,
    InvalidInputContract,
    InvalidOutputContract,
    MissingOutputCapacity,
    MissingFunctionExport,
    InvalidFunctionSignature,
    InvocationFailed,
    InstructionBudgetExceeded,
    MissingInputBuffer,
    InputTooLarge,
    InvalidUTF8,
    MemoryTooLarge,
    StackOverflow,
    StackUnderflow,
    CallDepthExceeded,
    ControlDepthExceeded,
    LocalLimitExceeded,
};

pub const Status = enum {
    empty,
    ready,
    /// A call to an imported function is waiting for the host. See `host_call`.
    awaiting_host,
    halted,
    trapped,
};

pub const Trap = enum {
    none,
    explicit_unreachable,
    out_of_bounds_memory,
    out_of_bounds_table,
    uninitialized_element,
    indirect_call_type_mismatch,
    divide_by_zero,
    integer_overflow,
    invalid_control,
    unsupported_instruction,
    /// The host trapped an imported function call.
    host,
};

pub const Counters = struct {
    instructions: u64 = 0,
    calls: u64 = 0,
    indirect_calls: u64 = 0,
    returns: u64 = 0,
    branches: u64 = 0,
    loop_iterations: u64 = 0,
    memory_reads: u64 = 0,
    memory_writes: u64 = 0,
    /// Instructions executed before the first store, memory.copy, or memory.fill.
    first_memory_write_instruction: ?u64 = null,
};

pub const MemoryEvent = struct {
    valid: bool = false,
    address: u32 = 0,
    width: u32 = 0,
};

pub const MemoryAccessKind = enum { none, read, write };

pub const MemoryByteProvenance = enum { untouched, data, input, written };

pub const MemoryPageActivity = enum { untouched, read, written, read_written };

pub const MemoryRange = struct {
    start: u32,
    end: u32,
};

pub const ValType = enum(u8) {
    i32 = 0x7f,
    i64 = 0x7e,
    f32 = 0x7d,
    f64 = 0x7c,
    v128 = 0x7b,
};

/// Raw bits for every numeric WebAssembly value. Scalar values occupy the low
/// 32 or 64 bits; v128 values use all 128 bits.
pub const Value = u128;

const FuncType = struct {
    params: u16,
    results: u1,
    parameter_types: [MAX_FUNCTION_PARAMETERS]ValType = undefined,
    result_type: ?ValType = null,
};

pub const FunctionSignature = struct {
    parameters: []const ValType,
    result: ?ValType,
};

pub const ContentContract = struct {
    input_pointer: ?u32,
    input_capacity: ?u32,
    input_is_utf8: bool,
    output_capacity: u32,
    output_is_utf8: bool,
};

pub const ContentOutput = union(enum) {
    accepted: []const u8,
    rejected: u32,
};

pub const LoadOptions = struct {
    /// Accept imported functions. Calls to them pause in `awaiting_host`.
    function_imports: bool = false,
    /// Require the exported `render(i32) -> i64` function and enter it on
    /// restart. Without it, start an export with `beginExport`.
    render: bool = true,
    /// Largest accepted module. Data segments stay in the caller's module
    /// bytes, so this limit does not change the machine's own size.
    max_module_bytes: usize = MAX_MODULE_BYTES,
};

pub const Import = struct {
    module_offset: u32,
    module_length: u32,
    name_offset: u32,
    name_length: u32,
};

pub const ImportName = struct {
    module: []const u8,
    name: []const u8,
};

pub const HostCall = struct {
    function_index: u32 = 0,
    arguments: [MAX_FUNCTION_PARAMETERS]Value = undefined,
    argument_count: usize = 0,
    return_instruction: u32 = NO_INSTRUCTION,

    pub fn args(self: *const HostCall) []const Value {
        return self.arguments[0..self.argument_count];
    }
};

pub const InstructionRange = struct {
    first: u32,
    end: u32,
};

const Function = struct {
    type_index: u32,
    local_count: u32 = 0,
    local_types_offset: u32 = 0,
    first_instruction: u32 = NO_INSTRUCTION,
    final_instruction: u32 = NO_INSTRUCTION,
};

const Global = struct {
    initial: Value,
    value: Value,
    value_type: ValType,
    mutable: bool,
};

const Export = struct {
    name_offset: u32,
    name_length: u32,
    kind: u8,
    index: u32,
};

const DataSegment = struct {
    offset: u32,
    bytes_offset: u32,
    bytes_length: u32,
};

pub const Instruction = struct {
    op: u8,
    function_index: u32,
    byte_offset: u32,
    immediate: u64 = 0,
    immediate2: u32 = 0,
    result_arity: u1 = 0,
    match: u32 = NO_INSTRUCTION,
    else_instruction: u32 = NO_INSTRUCTION,
    depth: u16 = 0,
};

pub const StepTargets = struct {
    into: u32 = NO_INSTRUCTION,
    over: u32 = NO_INSTRUCTION,
    out: u32 = NO_INSTRUCTION,
};

const ControlKind = enum { function, block, loop, if_ };

const Control = struct {
    kind: ControlKind,
    instruction: u32,
    end_instruction: u32,
    stack_base: u32,
    result_arity: u1,
};

const Frame = struct {
    function_index: u32,
    locals_base: u32,
    locals_count: u32,
    stack_base: u32,
    control_base: u32,
    return_instruction: u32,
};

const Reader = struct {
    data: []const u8,
    offset: usize = 0,
    base: usize = 0,

    fn init(data: []const u8, base: usize) Reader {
        return .{ .data = data, .base = base };
    }

    fn remaining(self: *const Reader) usize {
        return self.data.len - self.offset;
    }

    fn byte(self: *Reader) Error!u8 {
        if (self.offset >= self.data.len) return Error.UnexpectedEOF;
        const value = self.data[self.offset];
        self.offset += 1;
        return value;
    }

    fn bytes(self: *Reader, length: usize) Error![]const u8 {
        if (length > self.remaining()) return Error.UnexpectedEOF;
        const start = self.offset;
        self.offset += length;
        return self.data[start..self.offset];
    }

    fn absoluteOffset(self: *const Reader) u32 {
        return @intCast(self.base + self.offset);
    }

    fn varU32(self: *Reader) Error!u32 {
        var result: u32 = 0;
        var shift: u6 = 0;
        var i: usize = 0;
        while (i < 5) : (i += 1) {
            const b = try self.byte();
            if (i == 4 and (b & 0xf0) != 0) return Error.InvalidLeb;
            result |= @as(u32, b & 0x7f) << @intCast(shift);
            if ((b & 0x80) == 0) return result;
            shift += 7;
        }
        return Error.InvalidLeb;
    }

    fn signed(self: *Reader, comptime bits: u7, comptime max_bytes: usize) Error!i64 {
        var result: u64 = 0;
        var shift: u7 = 0;
        var b: u8 = 0;
        var i: usize = 0;
        while (i < max_bytes) : (i += 1) {
            b = try self.byte();
            const payload = b & 0x7f;
            result |= @as(u64, payload) << @intCast(shift);
            shift += 7;
            if ((b & 0x80) == 0) {
                if ((b & 0x40) != 0 and shift < 64) result |= ~@as(u64, 0) << @intCast(shift);
                if (bits == 32) return @as(i32, @bitCast(@as(u32, @truncate(result))));
                return @bitCast(result);
            }
        }
        return Error.InvalidLeb;
    }

    fn s32(self: *Reader) Error!i32 {
        return @intCast(try self.signed(32, 5));
    }

    fn s64(self: *Reader) Error!i64 {
        return try self.signed(64, 10);
    }

    fn name(self: *Reader) Error!struct { offset: u32, length: u32 } {
        const length = try self.varU32();
        const offset = self.absoluteOffset();
        _ = try self.bytes(length);
        return .{ .offset = offset, .length = length };
    }
};

pub const MachineOptions = struct {
    max_bytes: usize = MAX_TARGET_MEMORY_BYTES,
    /// When false, skips debugger/profiler telemetry (per-byte write bitmaps,
    /// page access counters, loop/call counters, and last-access tracking) so
    /// batch execution components pay only for dirty-page tracking and budget.
    track_telemetry: bool = true,
};

/// The interpreter machine with the default memory size and full telemetry.
pub const Machine = MachineWithOptions(.{});

/// An interpreter machine that holds up to `max_bytes` of target memory.
/// A smaller machine uses less of the host's memory. A module that declares
/// more memory than `max_bytes` fails to load with `MemoryTooLarge`.
pub fn MachineWithMemory(comptime max_bytes: usize) type {
    return MachineWithOptions(.{ .max_bytes = max_bytes });
}

pub fn MachineWithOptions(comptime machine_options: MachineOptions) type {
    const max_bytes = machine_options.max_bytes;
    const track_telemetry = machine_options.track_telemetry;
    if (max_bytes == 0 or max_bytes % WASM_PAGE_BYTES != 0) @compileError("max_bytes must be a positive multiple of the Wasm page size");
    return struct {
        const Self = @This();
        pub const max_memory_bytes: usize = max_bytes;
        pub const max_memory_pages: usize = max_bytes / WASM_PAGE_BYTES;
        pub const has_telemetry: bool = track_telemetry;
        const memory_page_words: usize = std.math.divCeil(usize, max_memory_pages, MEMORY_PAGE_WORD_BITS) catch unreachable;

        module: []const u8 = &.{},
        types: [MAX_TYPES]FuncType = undefined,
        type_count: usize = 0,
        /// Imported functions occupy indices `0..import_count` of `functions`.
        functions: [MAX_FUNCTIONS]Function = undefined,
        function_count: usize = 0,
        imports: [MAX_IMPORTS]Import = undefined,
        import_count: usize = 0,
        options: LoadOptions = .{},
        host_call: HostCall = .{},
        table: [MAX_TABLE_ENTRIES]u32 = undefined,
        table_defined: bool = false,
        table_size: usize = 0,
        globals: [MAX_GLOBALS]Global = undefined,
        global_count: usize = 0,
        exports: [MAX_EXPORTS]Export = undefined,
        export_count: usize = 0,
        data_segments: [MAX_DATA_SEGMENTS]DataSegment = undefined,
        data_segment_count: usize = 0,
        instructions: [MAX_INSTRUCTIONS]Instruction = undefined,
        instruction_count: usize = 0,
        branch_table_targets: [MAX_BRANCH_TABLE_TARGETS]u32 = undefined,
        branch_table_target_count: usize = 0,
        loop_counts: if (track_telemetry) [MAX_INSTRUCTIONS]u64 else void = if (track_telemetry) undefined else {},
        function_invocations: if (track_telemetry) [MAX_FUNCTIONS]u64 else void = if (track_telemetry) undefined else {},
        memory: [max_memory_bytes]u8 = undefined,
        memory_written: if (track_telemetry) [max_memory_bytes / 8]u8 else void = if (track_telemetry) undefined else {},
        memory_pages_read: if (track_telemetry) [memory_page_words]u64 else void = if (track_telemetry) undefined else {},
        memory_pages_written: if (track_telemetry) [memory_page_words]u64 else void = if (track_telemetry) undefined else {},
        /// Pages whose bytes in `memory` (and `memory_written` when telemetry is
        /// enabled) may be non-zero, including data segments and target inputs
        /// from prior loads. Persisted across `loadWithOptions` so subsequent
        /// loads zero only dirty pages rather than the full target memory.
        memory_dirty: [memory_page_words]u64 = [_]u64{0} ** memory_page_words,
        memory_zeroed_pages: u32 = 0,
        /// Store, memory.copy, and memory.fill operations that touched each page.
        memory_page_writes: if (track_telemetry) [max_memory_pages]u64 else void = if (track_telemetry) undefined else {},
        /// Bytes written to each page, counting rewrites of the same byte again.
        memory_page_bytes_written: if (track_telemetry) [max_memory_pages]u64 else void = if (track_telemetry) undefined else {},
        /// Load and memory.copy source operations that touched each page.
        memory_page_reads: if (track_telemetry) [max_memory_pages]u64 else void = if (track_telemetry) undefined else {},
        /// Bytes read from each page, counting rereads of the same byte again.
        memory_page_bytes_read: if (track_telemetry) [max_memory_pages]u64 else void = if (track_telemetry) undefined else {},
        /// Lowest value that global 0 held since restart. LLVM toolchains use
        /// global 0 as `__stack_pointer`.
        stack_pointer_minimum: Value = 0,
        memory_initialized: bool = false,
        memory_size: usize = 0,
        memory_pages: u32 = 0,
        stack: [MAX_VALUES]Value = undefined,
        stack_types: [MAX_VALUES]ValType = undefined,
        stack_count: usize = 0,
        locals: [MAX_LOCALS]Value = undefined,
        local_types: [MAX_LOCALS]ValType = undefined,
        locals_count: usize = 0,
        function_local_types: [MAX_LOCAL_TYPES]ValType = undefined,
        function_local_type_count: usize = 0,
        frames: [MAX_FRAMES]Frame = undefined,
        frame_count: usize = 0,
        controls: [MAX_CONTROLS]Control = undefined,
        control_count: usize = 0,
        render_function: u32 = 0,
        current_instruction: u32 = NO_INSTRUCTION,
        last_executed_instruction: u32 = NO_INSTRUCTION,
        result: u64 = 0,
        status: Status = .empty,
        trap: Trap = .none,
        budget_exhausted: bool = false,
        counters: Counters = .{},
        last_access: MemoryEvent = .{},
        last_access_kind: MemoryAccessKind = .none,
        last_read_access: MemoryEvent = .{},
        last_write_access: MemoryEvent = .{},
        target_input: []const u8 = &.{},
        target_input_ptr: u32 = 0,

        pub fn load(self: *Self, module: []const u8) Error!void {
            return self.loadWithInput(module, &.{});
        }

        pub fn loadWithInput(self: *Self, module: []const u8, target_input: []const u8) Error!void {
            return self.loadWithOptions(module, target_input, .{});
        }

        pub fn loadWithOptions(self: *Self, module: []const u8, target_input: []const u8, options: LoadOptions) Error!void {
            if (module.len > options.max_module_bytes) return Error.TooManyItems;
            self.module = module;
            self.options = options;
            self.import_count = 0;
            self.host_call = .{};
            self.target_input = target_input;
            self.target_input_ptr = 0;
            self.type_count = 0;
            self.function_count = 0;
            self.table_defined = false;
            self.table_size = 0;
            self.global_count = 0;
            self.export_count = 0;
            self.data_segment_count = 0;
            self.instruction_count = 0;
            self.branch_table_target_count = 0;
            self.memory_size = 0;
            self.memory_pages = 0;
            self.stack_count = 0;
            self.locals_count = 0;
            self.function_local_type_count = 0;
            self.frame_count = 0;
            self.control_count = 0;
            self.current_instruction = NO_INSTRUCTION;
            self.last_executed_instruction = NO_INSTRUCTION;
            self.result = 0;
            self.status = .empty;
            self.trap = .none;
            self.budget_exhausted = false;
            self.counters = .{};
            self.last_access = .{};
            self.last_access_kind = .none;
            self.last_read_access = .{};
            self.last_write_access = .{};
            try self.parseModule();
            if (target_input.len > 0) self.target_input_ptr = try self.resolveInputPointer(target_input.len);
            try self.restart();
        }

        pub fn restart(self: *Self) Error!void {
            self.resetMemory();
            for (self.globals[0..self.global_count]) |*global| global.value = global.initial;
            if (self.global_count > 0) self.stack_pointer_minimum = self.globals[0].initial;
            for (self.data_segments[0..self.data_segment_count]) |segment| {
                const start: usize = segment.offset;
                const end = start + segment.bytes_length;
                if (end > self.memory_size) return Error.InvalidSection;
                @memcpy(self.memory[start..end], self.module[segment.bytes_offset .. segment.bytes_offset + segment.bytes_length]);
                markMemoryPages(&self.memory_dirty, start, segment.bytes_length);
            }
            if (self.target_input.len > 0) {
                const start: usize = self.target_input_ptr;
                @memcpy(self.memory[start .. start + self.target_input.len], self.target_input);
                markMemoryPages(&self.memory_dirty, start, self.target_input.len);
            }
            if (self.options.render) {
                try self.beginRender();
            } else {
                self.resetInvocation();
                self.status = .empty;
            }
        }

        fn resetInvocation(self: *Self) void {
            self.stack_count = 0;
            self.locals_count = 0;
            self.frame_count = 0;
            self.control_count = 0;
            self.current_instruction = NO_INSTRUCTION;
            self.last_executed_instruction = NO_INSTRUCTION;
            self.result = 0;
            self.status = .ready;
            self.trap = .none;
            self.budget_exhausted = false;
            self.counters = .{};
            self.last_access = .{};
            self.last_access_kind = .none;
            self.last_read_access = .{};
            self.last_write_access = .{};
        }

        /// Discards the current invocation without resetting memory or globals and
        /// starts the target Content component's render function.
        pub fn beginRender(self: *Self) Error!void {
            if (comptime track_telemetry) {
                @memset(self.loop_counts[0..self.instruction_count], 0);
                @memset(self.function_invocations[0..self.function_count], 0);
            }
            self.resetInvocation();
            try self.enterFunction(self.render_function, 0, &.{@as(Value, self.target_input.len)});
        }

        /// Discards the current invocation without resetting memory or globals and
        /// starts an exported function with the given arguments.
        pub fn beginExport(self: *Self, name: []const u8, arguments: []const Value) Error!void {
            const index = self.functionExportIndex(name) orelse return Error.MissingFunctionExport;
            if (index < self.import_count) return Error.InvalidFunctionSignature;
            if (arguments.len != self.types[self.functions[index].type_index].params) return Error.InvalidFunctionSignature;
            if (comptime track_telemetry) {
                @memset(self.loop_counts[0..self.instruction_count], 0);
                @memset(self.function_invocations[0..self.function_count], 0);
            }
            self.resetInvocation();
            try self.enterFunction(index, 0, arguments);
        }

        /// Returns the module and field names of an imported function.
        pub fn importName(self: *const Self, function_index: u32) ?ImportName {
            if (function_index >= self.import_count) return null;
            const import = self.imports[function_index];
            return .{
                .module = self.module[import.module_offset .. import.module_offset + import.module_length],
                .name = self.module[import.name_offset .. import.name_offset + import.name_length],
            };
        }

        /// Completes the pending imported function call. Pass the result when the
        /// import's type has one, or null when it has none.
        pub fn resumeHostCall(self: *Self, result: ?Value) Error!void {
            if (self.status != .awaiting_host) return Error.InvocationFailed;
            const ft = self.types[self.functions[self.host_call.function_index].type_index];
            if ((result != null) != (ft.results == 1)) return Error.InvalidFunctionSignature;
            self.status = .ready;
            if (result) |value| {
                const result_type = ft.result_type.?;
                const masked: Value = switch (result_type) {
                    .i32, .f32 => value & 0xffff_ffff,
                    .i64, .f64 => value & 0xffff_ffff_ffff_ffff,
                    .v128 => value,
                };
                self.push(masked, result_type) catch |err| {
                    self.status = .trapped;
                    self.trap = .unsupported_instruction;
                    return err;
                };
            }
            self.current_instruction = self.host_call.return_instruction;
        }

        /// Returns `length` bytes of target memory at `address`, or null when
        /// the range is outside memory.
        pub fn hostRead(self: *const Self, address: u32, length: u32) ?[]const u8 {
            const end = @as(u64, address) + length;
            if (end > self.memory_size) return null;
            return self.memory[address..@intCast(end)];
        }

        /// Copies host bytes into target memory, as a Wasm host's memory write
        /// does. The pages count as written, so `restart` clears them again.
        /// Execution counters do not change.
        pub fn hostWrite(self: *Self, address: u32, bytes: []const u8) Error!void {
            const end = @as(u64, address) + bytes.len;
            if (end > self.memory_size) return Error.InvalidIndex;
            if (bytes.len == 0) return;
            @memcpy(self.memory[address..@intCast(end)], bytes);
            if (comptime track_telemetry) markMemoryPages(&self.memory_pages_written, address, bytes.len);
            markMemoryPages(&self.memory_dirty, address, bytes.len);
        }

        /// Ends the pending imported function call with a trap.
        pub fn trapHostCall(self: *Self) void {
            if (self.status != .awaiting_host) return;
            self.trap = .host;
            self.status = .trapped;
        }

        /// Runs one exported scalar setter without resetting memory or globals.
        /// This is sufficient for the one-argument, same-result-type QIP uniform
        /// ABI. Call beginRender after applying all setters.
        pub fn invokeScalarSetter(
            self: *Self,
            name: []const u8,
            value: Value,
            value_type: ValType,
            budget: usize,
        ) Error!Value {
            var function_index: ?u32 = null;
            for (self.exports[0..self.export_count]) |exp| {
                if (!std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], name)) continue;
                if (function_index != null or exp.kind != 0 or exp.index >= self.function_count) return Error.InvalidFunctionSignature;
                function_index = exp.index;
            }
            const index = function_index orelse return Error.MissingFunctionExport;
            const function_type = self.types[self.functions[index].type_index];
            if (function_type.params != 1 or function_type.results != 1 or
                function_type.parameter_types[0] != value_type or function_type.result_type != value_type or
                value_type == .v128)
            {
                return Error.InvalidFunctionSignature;
            }

            self.resetInvocation();
            try self.enterFunction(index, 0, &.{value});
            self.continueFor(budget);
            if (self.budget_exhausted) return Error.InstructionBudgetExceeded;
            if (self.status != .halted) return Error.InvocationFailed;
            return self.result;
        }

        fn resetMemory(self: *Self) void {
            const page_words = std.math.divCeil(usize, self.memory_pages, MEMORY_PAGE_WORD_BITS) catch unreachable;
            if (!self.memory_initialized) {
                @memset(&self.memory_dirty, 0);
                if (builtin.cpu.arch == .wasm32) {
                    // Fresh WebAssembly linear memory is zero-initialized by spec.
                    self.memory_zeroed_pages = max_memory_pages;
                } else {
                    @memset(self.memory[0..self.memory_size], 0);
                    if (comptime track_telemetry) {
                        @memset(self.memory_written[0 .. std.math.divCeil(usize, self.memory_size, 8) catch unreachable], 0);
                    }
                    self.memory_zeroed_pages = self.memory_pages;
                }
                if (comptime track_telemetry) {
                    @memset(self.memory_pages_read[0..page_words], 0);
                    @memset(self.memory_pages_written[0..page_words], 0);
                    @memset(self.memory_page_writes[0..self.memory_pages], 0);
                    @memset(self.memory_page_bytes_written[0..self.memory_pages], 0);
                    @memset(self.memory_page_reads[0..self.memory_pages], 0);
                    @memset(self.memory_page_bytes_read[0..self.memory_pages], 0);
                }
                self.memory_initialized = true;
                return;
            }

            // Zero only pages marked dirty since the last clean state (including
            // data segments, inputs, and writes from prior module loads).
            for (&self.memory_dirty, 0..) |*word_ptr, word_index| {
                var bits = word_ptr.*;
                if (bits == 0) continue;
                word_ptr.* = 0;
                while (bits != 0) {
                    const bit: usize = @ctz(bits);
                    bits &= bits - 1;
                    const page = word_index * MEMORY_PAGE_WORD_BITS + bit;
                    if (page >= max_memory_pages) break;
                    const start = page * WASM_PAGE_BYTES;
                    const end = start + WASM_PAGE_BYTES;
                    @memset(self.memory[start..end], 0);
                    if (comptime track_telemetry) {
                        @memset(self.memory_written[start / 8 .. end / 8], 0);
                    }
                }
            }
            if (builtin.cpu.arch != .wasm32 and self.memory_pages > self.memory_zeroed_pages) {
                const start = @as(usize, self.memory_zeroed_pages) * WASM_PAGE_BYTES;
                @memset(self.memory[start..self.memory_size], 0);
                if (comptime track_telemetry) {
                    @memset(self.memory_written[start / 8 .. std.math.divCeil(usize, self.memory_size, 8) catch unreachable], 0);
                }
                self.memory_zeroed_pages = self.memory_pages;
            }
            if (comptime track_telemetry) {
                @memset(self.memory_pages_read[0..page_words], 0);
                @memset(self.memory_pages_written[0..page_words], 0);
                @memset(self.memory_page_writes[0..self.memory_pages], 0);
                @memset(self.memory_page_bytes_written[0..self.memory_pages], 0);
                @memset(self.memory_page_reads[0..self.memory_pages], 0);
                @memset(self.memory_page_bytes_read[0..self.memory_pages], 0);
            }
        }

        /// Counts distinct bytes in one page that the target wrote since restart.
        pub fn memoryPageDistinctBytesWritten(self: *const Self, page: usize) usize {
            if (page >= @as(usize, self.memory_pages)) return 0;
            const start = page * WASM_PAGE_BYTES / 8;
            const end = @min(start + WASM_PAGE_BYTES / 8, std.math.divCeil(usize, self.memory_size, 8) catch unreachable);
            var count: usize = 0;
            for (self.memory_written[start..end]) |bits| count += @popCount(bits);
            return count;
        }

        /// Returns the shadow stack range that the target used since restart, when
        /// global 0 is a mutable i32 that has moved down from its initial value.
        pub fn stackRange(self: *const Self) ?MemoryRange {
            if (self.global_count == 0) return null;
            const global = self.globals[0];
            if (!global.mutable or global.value_type != .i32) return null;
            if (self.stack_pointer_minimum >= global.initial or global.initial > self.memory_size) return null;
            return .{ .start = @intCast(self.stack_pointer_minimum), .end = @intCast(global.initial) };
        }

        pub fn memoryByteProvenance(self: *const Self, address: usize) MemoryByteProvenance {
            if (address >= self.memory_size) return .untouched;
            if ((self.memory_written[address / 8] & (@as(u8, 1) << @intCast(address % 8))) != 0) return .written;
            const input_start: usize = self.target_input_ptr;
            if (address >= input_start and address - input_start < self.target_input.len) return .input;
            for (self.data_segments[0..self.data_segment_count]) |segment| {
                const start: usize = segment.offset;
                if (address >= start and address - start < segment.bytes_length) return .data;
            }
            return .untouched;
        }

        pub fn memoryPageActivity(self: *const Self, page: usize) MemoryPageActivity {
            if (page >= @as(usize, self.memory_pages)) return .untouched;
            const mask = @as(u64, 1) << @intCast(page % MEMORY_PAGE_WORD_BITS);
            const read = (self.memory_pages_read[page / MEMORY_PAGE_WORD_BITS] & mask) != 0;
            const written = (self.memory_pages_written[page / MEMORY_PAGE_WORD_BITS] & mask) != 0;
            if (read and written) return .read_written;
            if (read) return .read;
            if (written) return .written;
            return .untouched;
        }

        pub fn step(self: *Self) bool {
            if (self.status != .ready) return false;
            self.budget_exhausted = false;
            self.stepImpl() catch {
                if (self.trap == .none) self.trap = .unsupported_instruction;
                self.status = .trapped;
            };
            return true;
        }

        pub fn continueFor(self: *Self, budget: usize) void {
            var count: usize = 0;
            while (self.status == .ready and count < budget) : (count += 1) _ = self.step();
            if (self.status == .ready) self.budget_exhausted = true;
        }

        pub fn stepOver(self: *Self, budget: usize) void {
            if (self.status != .ready) return;
            const depth = self.frame_count;
            const is_call = isCallInstruction(self.instructions[self.current_instruction].op);
            _ = self.step();
            if (!is_call) return;
            var count: usize = 1;
            while (self.status == .ready and self.frame_count > depth and count < budget) : (count += 1) _ = self.step();
            if (self.status == .ready and self.frame_count > depth) self.budget_exhausted = true;
        }

        pub fn stepOut(self: *Self, budget: usize) void {
            if (self.status != .ready) return;
            const depth = self.frame_count;
            var count: usize = 0;
            while (self.status == .ready and self.frame_count >= depth and count < budget) : (count += 1) _ = self.step();
            if (self.status == .ready and self.frame_count >= depth) self.budget_exhausted = true;
        }

        pub fn current(self: *const Self) ?Instruction {
            if (self.status != .ready or self.current_instruction >= self.instruction_count) return null;
            return self.instructions[self.current_instruction];
        }

        /// Returns the number of values at the top of the operand stack used by
        /// the current instruction. This describes inputs even when an instruction
        /// such as local.tee or end produces the same value again.
        pub fn currentStackInputCount(self: *const Self) usize {
            const instruction = self.current() orelse return 0;
            return switch (instruction.op) {
                0x04, // if condition
                0x1a, // drop
                0x21,
                0x22, // local.set, local.tee
                0x24, // global.set
                0x28...0x35, // loads
                0x45,
                0x50, // eqz
                0x67...0x69,
                0x79...0x7b, // clz, ctz, popcnt
                0xa7,
                0xac,
                0xad,
                0xc0...0xc4, // conversions
                => 1,
                0x36...0x3e, // stores
                0x46...0x4f,
                0x51...0x66, // comparisons
                0x6a...0x78,
                0x7c...0x8a,
                0x92...0x98,
                0xa0...0xa6, // binary numeric operations
                => 2,
                0x8b...0x91,
                0x99...0x9f,
                0xa8...0xab,
                0xae...0xbf, // float unary operations and conversions
                => 1,
                0x1b => 3, // select: two choices and a condition
                0xfc => switch (instruction.immediate) {
                    0...7 => 1, // trunc_sat
                    10, 11 => 3, // memory.copy/fill
                    else => 0,
                },
                0xfd => switch (simdSubopcode(instruction)) {
                    0, 7, 93, 15, 16, 17, 21, 22, 25, 31, 77, 83, 99, 100, 135 => 1, // loads, splats, lanes, unary, tests
                    11, 13, 14, 23, 28, 35, 36, 38, 40, 42, 44, 78, 79, 80, 81, 84, 88, 110, 113, 119, 121, 141, 151, 171, 173, 228, 229, 230 => 2,
                    82 => 3, // v128.bitselect
                    else => 0,
                },
                0x0b => if (self.control_count == 0) 0 else self.controls[self.control_count - 1].result_arity,
                0x0c => self.branchStackInputCount(@intCast(instruction.immediate)),
                0x0d => 1 + if (self.stack_count != 0 and @as(u32, @truncate(self.stack[self.stack_count - 1])) != 0)
                    self.branchStackInputCount(@intCast(instruction.immediate))
                else
                    0,
                0x0e => if (self.branchTableDepth(instruction)) |depth|
                    1 + self.branchStackInputCount(depth)
                else
                    1,
                0x0f => if (self.frame_count == 0)
                    0
                else blk: {
                    const function = self.functions[self.frames[self.frame_count - 1].function_index];
                    break :blk self.types[function.type_index].results;
                },
                0x10 => if (instruction.immediate >= self.function_count)
                    0
                else blk: {
                    const function = self.functions[@intCast(instruction.immediate)];
                    break :blk self.types[function.type_index].params;
                },
                0x11 => if (indirectTypeIndex(instruction) >= self.type_count)
                    0
                else
                    self.types[indirectTypeIndex(instruction)].params + 1,
                else => 0,
            };
        }

        fn branchStackInputCount(self: *const Self, depth: u32) usize {
            if (self.frame_count == 0) return 0;
            const frame = self.frames[self.frame_count - 1];
            if (depth >= self.control_count - frame.control_base) return 0;
            const target = self.controls[self.control_count - 1 - depth];
            return if (target.kind == .loop) 0 else target.result_arity;
        }

        pub fn stepTargets(self: *const Self) StepTargets {
            if (self.status != .ready or self.current_instruction >= self.instruction_count) return .{};
            const instruction = self.instructions[self.current_instruction];
            const into = self.singleStepTarget(instruction);
            return .{
                .into = into,
                .over = if (isCallInstruction(instruction.op)) self.sequentialTarget(instruction) else into,
                .out = self.frameReturnTarget(),
            };
        }

        pub fn functionName(self: *const Self, function_index: u32) ?[]const u8 {
            for (self.exports[0..self.export_count]) |exp| {
                if (exp.kind == 0 and exp.index == function_index) {
                    return self.module[exp.name_offset .. exp.name_offset + exp.name_length];
                }
            }
            return null;
        }

        pub fn functionExportIndex(self: *const Self, name: []const u8) ?u32 {
            var result: ?u32 = null;
            for (self.exports[0..self.export_count]) |exp| {
                if (!std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], name)) continue;
                if (result != null or exp.kind != 0 or exp.index >= self.function_count) return null;
                result = exp.index;
            }
            return result;
        }

        pub fn functionSignature(self: *const Self, function_index: u32) ?FunctionSignature {
            if (function_index >= self.function_count) return null;
            const function = self.functions[function_index];
            const function_type = &self.types[function.type_index];
            return .{
                .parameters = function_type.parameter_types[0..function_type.params],
                .result = function_type.result_type,
            };
        }

        pub fn functionInstructionRange(self: *const Self, function_index: u32) ?InstructionRange {
            if (function_index >= self.function_count) return null;
            const function = self.functions[function_index];
            if (function.first_instruction == NO_INSTRUCTION or function.final_instruction == NO_INSTRUCTION) return null;
            return .{ .first = function.first_instruction, .end = function.final_instruction + 1 };
        }

        pub fn indirectCallMayTarget(self: *const Self, instruction: Instruction, function_index: u32) bool {
            if (instruction.op != 0x11 or function_index >= self.function_count) return false;
            if (!self.sameFunctionType(indirectTypeIndex(instruction), self.functions[function_index].type_index)) return false;
            for (self.table[0..self.table_size]) |table_function| {
                if (table_function == function_index) return true;
            }
            return false;
        }

        pub fn typeSignature(self: *const Self, type_index: u32) ?FunctionSignature {
            if (type_index >= self.type_count) return null;
            const function_type = &self.types[type_index];
            return .{
                .parameters = function_type.parameter_types[0..function_type.params],
                .result = function_type.result_type,
            };
        }

        pub fn callTarget(self: *const Self, instruction: Instruction) ?u32 {
            return switch (instruction.op) {
                0x10 => if (instruction.immediate < self.function_count) @intCast(instruction.immediate) else null,
                0x11 => self.indirectTarget(instruction),
                else => null,
            };
        }

        pub fn hasFunctionExport(self: *const Self, name: []const u8) bool {
            for (self.exports[0..self.export_count]) |exp| {
                if (exp.kind == 0 and std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], name)) {
                    return true;
                }
            }
            return false;
        }

        pub fn contentContract(self: *const Self) Error!ContentContract {
            var memory_exported = false;
            for (self.exports[0..self.export_count]) |exp| {
                if (exp.kind == 2 and exp.index == 0 and
                    std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], "memory"))
                {
                    memory_exported = true;
                    break;
                }
            }
            if (!memory_exported) return Error.MissingMemoryExport;

            const input_pointer = try self.inputPointer();
            const input_capacity = try self.inputCapacity();
            if ((input_pointer == null) != (input_capacity == null)) return Error.InvalidInputContract;
            if (input_pointer) |pointer| {
                const end = @as(u64, pointer) + input_capacity.?;
                if (end > self.memory_size) return Error.InvalidInputContract;
                for (self.data_segments[0..self.data_segment_count]) |segment| {
                    const data_start: u64 = segment.offset;
                    const data_end = data_start + segment.bytes_length;
                    if (@as(u64, pointer) < data_end and data_start < end) return Error.InvalidInputContract;
                }
            }

            const output_capacity = try self.outputCapacity() orelse return Error.MissingOutputCapacity;
            return .{
                .input_pointer = input_pointer,
                .input_capacity = input_capacity,
                .input_is_utf8 = self.hasFunctionExport("input_utf8_cap"),
                .output_capacity = output_capacity,
                .output_is_utf8 = self.hasFunctionExport("output_utf8_cap"),
            };
        }

        pub fn contentOutput(self: *const Self) Error!?ContentOutput {
            if (self.status != .halted) return null;
            if ((self.result >> 63) != 0) {
                if ((self.result & 0x7fff_ffff_0000_0000) != 0) return Error.InvalidOutputContract;
                return .{ .rejected = @truncate(self.result) };
            }

            const contract = try self.contentContract();
            const size: u32 = @truncate(self.result);
            const pointer: u32 = @truncate(self.result >> 32);
            if (size > contract.output_capacity) return Error.InvalidOutputContract;
            const end = @as(u64, pointer) + size;
            if (end > self.memory_size) return Error.InvalidOutputContract;
            const output = self.memory[pointer..@intCast(end)];
            if (contract.output_is_utf8 and !std.unicode.utf8ValidateSlice(output)) return Error.InvalidOutputContract;
            return .{ .accepted = output };
        }

        pub fn staticExportedBytes(
            self: *const Self,
            pointer_export: []const u8,
            size_export: []const u8,
        ) Error!?[]const u8 {
            const pointer = try self.staticI32Getter(pointer_export);
            const size = try self.staticI32Getter(size_export);
            if ((pointer == null) != (size == null)) return Error.InvalidInputContract;
            if (pointer == null) return null;
            const end = @as(u64, pointer.?) + size.?;
            if (end > self.memory_size) return Error.InvalidInputContract;
            return self.memory[pointer.?..@intCast(end)];
        }

        pub fn inputPointer(self: *const Self) Error!?u32 {
            return self.staticI32Getter("input_ptr");
        }

        pub fn inputCapacity(self: *const Self) Error!?u32 {
            return self.staticCapacity("input_utf8_cap", "input_bytes_cap");
        }

        pub fn outputCapacity(self: *const Self) Error!?u32 {
            return self.staticCapacity("output_utf8_cap", "output_bytes_cap");
        }

        pub fn frameParameters(self: *const Self, frame_index: usize) []const Value {
            if (frame_index >= self.frame_count) return &.{};
            const frame = self.frames[frame_index];
            const function = self.functions[frame.function_index];
            const parameter_count = self.types[function.type_index].params;
            const start: usize = frame.locals_base;
            return self.locals[start .. start + parameter_count];
        }

        pub fn frameDefinedLocals(self: *const Self, frame_index: usize) []const Value {
            if (frame_index >= self.frame_count) return &.{};
            const frame = self.frames[frame_index];
            const function = self.functions[frame.function_index];
            const parameter_count = self.types[function.type_index].params;
            const start: usize = frame.locals_base + parameter_count;
            const end: usize = frame.locals_base + frame.locals_count;
            return self.locals[start..end];
        }

        fn singleStepTarget(self: *const Self, instruction: Instruction) u32 {
            const sequential = self.sequentialTarget(instruction);
            return switch (instruction.op) {
                0x00 => NO_INSTRUCTION,
                0x04 => if (self.stack_count == 0)
                    NO_INSTRUCTION
                else if (@as(u32, @truncate(self.stack[self.stack_count - 1])) == 0)
                    if (instruction.else_instruction == NO_INSTRUCTION) instruction.match else instruction.else_instruction + 1
                else
                    sequential,
                0x05 => instruction.match,
                0x0b => if (self.control_count == 0)
                    NO_INSTRUCTION
                else if (self.controls[self.control_count - 1].kind == .function)
                    self.frameReturnTarget()
                else
                    sequential,
                0x0c => self.branchTarget(@intCast(instruction.immediate)),
                0x0d => if (self.stack_count == 0)
                    NO_INSTRUCTION
                else if (@as(u32, @truncate(self.stack[self.stack_count - 1])) != 0)
                    self.branchTarget(@intCast(instruction.immediate))
                else
                    sequential,
                0x0e => if (self.branchTableDepth(instruction)) |depth| self.branchTarget(depth) else NO_INSTRUCTION,
                0x0f => self.functionEndTarget(),
                0x10, 0x11 => if (self.callTarget(instruction)) |function_index|
                    self.functions[function_index].first_instruction
                else
                    NO_INSTRUCTION,
                else => sequential,
            };
        }

        fn sequentialTarget(self: *const Self, instruction: Instruction) u32 {
            const target = self.current_instruction + 1;
            if (target >= self.instruction_count or self.instructions[target].function_index != instruction.function_index)
                return NO_INSTRUCTION;
            return target;
        }

        fn frameReturnTarget(self: *const Self) u32 {
            if (self.frame_count <= 1) return NO_INSTRUCTION;
            const target = self.frames[self.frame_count - 1].return_instruction;
            return if (target < self.instruction_count) target else NO_INSTRUCTION;
        }

        fn functionEndTarget(self: *const Self) u32 {
            if (self.frame_count == 0) return NO_INSTRUCTION;
            const frame = self.frames[self.frame_count - 1];
            if (frame.control_base >= self.control_count) return NO_INSTRUCTION;
            return self.controls[frame.control_base].end_instruction;
        }

        fn branchTarget(self: *const Self, depth: u32) u32 {
            if (self.frame_count == 0) return NO_INSTRUCTION;
            const frame = self.frames[self.frame_count - 1];
            if (depth >= self.control_count - frame.control_base) return NO_INSTRUCTION;
            const target = self.controls[self.control_count - 1 - depth];
            return if (target.kind == .loop) target.instruction + 1 else target.end_instruction;
        }

        fn parseModule(self: *Self) Error!void {
            if (self.module.len < 8 or !std.mem.eql(u8, self.module[0..4], "\x00asm") or
                !std.mem.eql(u8, self.module[4..8], "\x01\x00\x00\x00")) return Error.InvalidWasm;
            var reader = Reader.init(self.module[8..], 8);
            while (reader.remaining() != 0) {
                const id = try reader.byte();
                const payload_length = try reader.varU32();
                const payload_base = reader.base + reader.offset;
                const payload = try reader.bytes(payload_length);
                var section = Reader.init(payload, payload_base);
                switch (id) {
                    0 => {},
                    1 => try self.parseTypes(&section),
                    2 => try self.parseImports(&section),
                    3 => try self.parseFunctions(&section),
                    4 => try self.parseTable(&section),
                    5 => try self.parseMemory(&section),
                    6 => try self.parseGlobals(&section),
                    7 => try self.parseExports(&section),
                    8 => return Error.UnsupportedFeature,
                    9 => try self.parseElements(&section),
                    10 => try self.parseCode(&section),
                    11 => try self.parseData(&section),
                    12 => _ = try section.varU32(),
                    else => return Error.UnsupportedFeature,
                }
                if (id != 0 and section.remaining() != 0) return Error.InvalidSection;
            }
            if (self.memory_size == 0) return Error.MissingMemory;
            self.render_function = if (self.options.render) try self.findRender() else 0;
        }

        fn parseImports(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count == 0) return;
            if (!self.options.function_imports) return Error.UnsupportedFeature;
            if (count > MAX_IMPORTS or count > MAX_FUNCTIONS) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                const module_name = try reader.name();
                const field_name = try reader.name();
                if (try reader.byte() != 0) return Error.UnsupportedFeature;
                const type_index = try reader.varU32();
                if (type_index >= self.type_count) return Error.InvalidIndex;
                self.imports[i] = .{
                    .module_offset = module_name.offset,
                    .module_length = module_name.length,
                    .name_offset = field_name.offset,
                    .name_length = field_name.length,
                };
                self.functions[i] = .{ .type_index = type_index };
            }
            self.import_count = count;
            self.function_count = count;
        }

        fn parseTypes(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count > MAX_TYPES) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                if (try reader.byte() != 0x60) return Error.InvalidType;
                const params = try reader.varU32();
                if (params > MAX_FUNCTION_PARAMETERS) return Error.TooManyItems;
                var function_type = FuncType{ .params = @intCast(params), .results = 0 };
                var p: u32 = 0;
                while (p < params) : (p += 1) function_type.parameter_types[p] = try valueType(try reader.byte());
                const results = try reader.varU32();
                if (results > 1) return Error.UnsupportedFeature;
                if (results == 1) function_type.result_type = try valueType(try reader.byte());
                function_type.results = @intCast(results);
                self.types[i] = function_type;
            }
            self.type_count = count;
        }

        fn parseFunctions(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count > MAX_FUNCTIONS - self.import_count) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                const type_index = try reader.varU32();
                if (type_index >= self.type_count) return Error.InvalidIndex;
                self.functions[self.import_count + i] = .{ .type_index = type_index };
            }
            self.function_count = self.import_count + count;
        }

        fn parseTable(self: *Self, reader: *Reader) Error!void {
            if (try reader.varU32() != 1) return Error.UnsupportedFeature;
            if (try reader.byte() != 0x70) return Error.UnsupportedFeature;
            const flags = try reader.varU32();
            if (flags != 1) return Error.UnsupportedFeature;
            const minimum = try reader.varU32();
            const maximum = try reader.varU32();
            if (minimum != maximum) return Error.UnsupportedFeature;
            if (minimum > MAX_TABLE_ENTRIES) return Error.TooManyItems;
            self.table_defined = true;
            self.table_size = minimum;
            @memset(self.table[0..self.table_size], NO_FUNCTION);
        }

        fn parseElements(self: *Self, reader: *Reader) Error!void {
            if (!self.table_defined) return Error.InvalidSection;
            const count = try reader.varU32();
            if (count > MAX_ELEMENT_SEGMENTS) return Error.TooManyItems;
            var segment_index: u32 = 0;
            while (segment_index < count) : (segment_index += 1) {
                const flags = try reader.varU32();
                if (flags == 2 and try reader.varU32() != 0) return Error.InvalidIndex;
                if (flags != 0 and flags != 2) return Error.UnsupportedFeature;
                if (try reader.byte() != 0x41) return Error.UnsupportedFeature;
                const offset: u32 = @bitCast(try reader.s32());
                if (try reader.byte() != 0x0b) return Error.InvalidSection;
                if (flags == 2 and try reader.byte() != 0) return Error.UnsupportedFeature;
                const function_count = try reader.varU32();
                const end = @as(u64, offset) + function_count;
                if (end > self.table_size) return Error.InvalidSection;
                var item: u32 = 0;
                while (item < function_count) : (item += 1) {
                    const function_index = try reader.varU32();
                    if (function_index >= self.function_count) return Error.InvalidIndex;
                    self.table[offset + item] = function_index;
                }
            }
        }

        fn parseMemory(self: *Self, reader: *Reader) Error!void {
            if (try reader.varU32() != 1) return Error.UnsupportedFeature;
            const flags = try reader.varU32();
            if (flags != 0 and flags != 1) return Error.UnsupportedFeature;
            const minimum = try reader.varU32();
            // The interpreter never grows memory, so a missing maximum is safe.
            const maximum = if (flags == 1) try reader.varU32() else minimum;
            if (minimum > maximum) return Error.InvalidSection;
            const bytes = @as(u64, minimum) * 65536;
            if (bytes == 0 or bytes > max_memory_bytes) return Error.MemoryTooLarge;
            self.memory_pages = minimum;
            self.memory_size = @intCast(bytes);
        }

        fn parseGlobals(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count > MAX_GLOBALS) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                const kind = try valueType(try reader.byte());
                const mutable = switch (try reader.byte()) {
                    0 => false,
                    1 => true,
                    else => return Error.InvalidType,
                };
                const op = try reader.byte();
                const value: Value = switch (op) {
                    0x41 => @as(u32, @bitCast(try reader.s32())),
                    0x42 => @as(u64, @bitCast(try reader.s64())),
                    0x43 => try readFixedU32(reader),
                    0x44 => try readFixedU64(reader),
                    0xfd => blk: {
                        if (try reader.varU32() != 12) return Error.UnsupportedFeature;
                        break :blk try readFixedU128(reader);
                    },
                    else => return Error.UnsupportedFeature,
                };
                if (try reader.byte() != 0x0b) return Error.InvalidSection;
                self.globals[i] = .{ .initial = value, .value = value, .value_type = kind, .mutable = mutable };
            }
            self.global_count = count;
        }

        fn parseExports(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count > MAX_EXPORTS) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                const name = try reader.name();
                self.exports[i] = .{
                    .name_offset = name.offset,
                    .name_length = name.length,
                    .kind = try reader.byte(),
                    .index = try reader.varU32(),
                };
            }
            self.export_count = count;
        }

        fn parseCode(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count != self.function_count - self.import_count) return Error.InvalidSection;
            var function_index: u32 = @intCast(self.import_count);
            while (function_index < self.function_count) : (function_index += 1) {
                const body_length = try reader.varU32();
                const body_base = reader.base + reader.offset;
                const body = try reader.bytes(body_length);
                var body_reader = Reader.init(body, body_base);
                const declarations = try body_reader.varU32();
                const function_type = self.types[self.functions[function_index].type_index];
                const params = function_type.params;
                var local_count: u32 = params;
                const local_types_offset = self.function_local_type_count;
                if (local_types_offset + params > MAX_LOCAL_TYPES) return Error.TooManyItems;
                @memcpy(
                    self.function_local_types[local_types_offset .. local_types_offset + params],
                    function_type.parameter_types[0..params],
                );
                self.function_local_type_count += params;
                var d: u32 = 0;
                while (d < declarations) : (d += 1) {
                    const amount = try body_reader.varU32();
                    const local_type = try valueType(try body_reader.byte());
                    local_count = std.math.add(u32, local_count, amount) catch return Error.TooManyItems;
                    if (local_count > MAX_LOCALS) return Error.TooManyItems;
                    if (self.function_local_type_count + amount > MAX_LOCAL_TYPES) return Error.TooManyItems;
                    @memset(
                        self.function_local_types[self.function_local_type_count .. self.function_local_type_count + amount],
                        local_type,
                    );
                    self.function_local_type_count += amount;
                }
                self.functions[function_index].local_count = local_count;
                self.functions[function_index].local_types_offset = @intCast(local_types_offset);
                self.functions[function_index].first_instruction = @intCast(self.instruction_count);
                try self.decodeFunction(function_index, &body_reader);
                self.functions[function_index].final_instruction = @intCast(self.instruction_count - 1);
                if (body_reader.remaining() != 0) return Error.InvalidSection;
            }
        }

        fn decodeFunction(self: *Self, function_index: u32, reader: *Reader) Error!void {
            var openings: [MAX_CONTROLS]u32 = undefined;
            var opening_count: usize = 0;
            while (true) {
                if (self.instruction_count >= MAX_INSTRUCTIONS) return Error.TooManyItems;
                const byte_offset = reader.absoluteOffset();
                const op = try reader.byte();
                const index: u32 = @intCast(self.instruction_count);
                self.instructions[self.instruction_count] = .{
                    .op = op,
                    .function_index = function_index,
                    .byte_offset = byte_offset,
                    .depth = @intCast(opening_count),
                };
                self.instruction_count += 1;
                var instruction = &self.instructions[index];
                switch (op) {
                    0x00,
                    0x01,
                    0x0f,
                    0x1a,
                    0x1b,
                    0x45...0xc4,
                    => {},
                    0x02, 0x03, 0x04 => {
                        instruction.result_arity = try blockArity(reader);
                        if (opening_count == MAX_CONTROLS) return Error.TooManyItems;
                        openings[opening_count] = index;
                        opening_count += 1;
                    },
                    0x05 => {
                        if (opening_count == 0) return Error.InvalidSection;
                        const opening = openings[opening_count - 1];
                        if (self.instructions[opening].op != 0x04) return Error.InvalidSection;
                        self.instructions[opening].else_instruction = index;
                    },
                    0x0b => {
                        if (opening_count == 0) return;
                        opening_count -= 1;
                        const opening = openings[opening_count];
                        self.instructions[opening].match = index;
                        if (self.instructions[opening].else_instruction != NO_INSTRUCTION)
                            self.instructions[self.instructions[opening].else_instruction].match = index;
                    },
                    0x0c, 0x0d, 0x10, 0x20...0x24 => instruction.immediate = try reader.varU32(),
                    0x0e => {
                        const target_count = try reader.varU32();
                        const stored_count = std.math.add(u32, target_count, 1) catch return Error.TooManyItems;
                        if (self.branch_table_target_count + stored_count > MAX_BRANCH_TABLE_TARGETS) return Error.TooManyItems;
                        const offset: u32 = @intCast(self.branch_table_target_count);
                        var target_index: u32 = 0;
                        while (target_index < stored_count) : (target_index += 1) {
                            self.branch_table_targets[self.branch_table_target_count] = try reader.varU32();
                            self.branch_table_target_count += 1;
                        }
                        instruction.immediate = offset | (@as(u64, target_count) << 32);
                    },
                    0x11 => {
                        const type_index = try reader.varU32();
                        const table_index = try reader.varU32();
                        if (type_index >= self.type_count or table_index != 0 or !self.table_defined) return Error.InvalidIndex;
                        instruction.immediate = type_index | (@as(u64, table_index) << 32);
                    },
                    0x28...0x3e => {
                        _ = try reader.varU32();
                        instruction.immediate = try reader.varU32();
                    },
                    0x3f => if (try reader.byte() != 0) return Error.InvalidIndex,
                    0x40 => return Error.UnsupportedFeature,
                    0x41 => instruction.immediate = @as(u32, @bitCast(try reader.s32())),
                    0x42 => instruction.immediate = @bitCast(try reader.s64()),
                    0x43 => instruction.immediate = try readFixedU32(reader),
                    0x44 => instruction.immediate = try readFixedU64(reader),
                    0xfc => {
                        const subopcode = try reader.varU32();
                        instruction.immediate = subopcode;
                        switch (subopcode) {
                            10 => {
                                if (try reader.varU32() != 0) return Error.InvalidIndex;
                                if (try reader.varU32() != 0) return Error.InvalidIndex;
                            },
                            11 => if (try reader.varU32() != 0) return Error.InvalidIndex,
                            0...7 => {}, // saturating float-to-integer truncation
                            else => return Error.UnsupportedFeature,
                        }
                    },
                    0xfd => {
                        const subopcode = try reader.varU32();
                        instruction.immediate = subopcode;
                        switch (subopcode) {
                            0...11, 92, 93 => {
                                _ = try reader.varU32(); // alignment hint
                                const offset = try reader.varU32();
                                instruction.immediate |= @as(u64, offset) << 32;
                            },
                            12, 13 => {
                                const bytes_offset = reader.absoluteOffset();
                                _ = try reader.bytes(16);
                                instruction.immediate |= @as(u64, bytes_offset) << 32;
                            },
                            21...34 => instruction.immediate2 = try reader.byte(),
                            84...91 => {
                                _ = try reader.varU32(); // alignment hint
                                const offset = try reader.varU32();
                                instruction.immediate |= @as(u64, offset) << 32;
                                instruction.immediate2 = try reader.byte();
                            },
                            14...20, 35...83, 94...255 => {},
                            else => return Error.UnsupportedFeature,
                        }
                    },
                    else => return Error.UnsupportedFeature,
                }
            }
        }

        fn parseData(self: *Self, reader: *Reader) Error!void {
            const count = try reader.varU32();
            if (count > MAX_DATA_SEGMENTS) return Error.TooManyItems;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                const mode = try reader.varU32();
                if (mode == 2 and try reader.varU32() != 0) return Error.InvalidIndex;
                if (mode != 0 and mode != 2) return Error.UnsupportedFeature;
                if (try reader.byte() != 0x41) return Error.UnsupportedFeature;
                const offset: u32 = @bitCast(try reader.s32());
                if (try reader.byte() != 0x0b) return Error.InvalidSection;
                const length = try reader.varU32();
                const bytes_offset = reader.absoluteOffset();
                _ = try reader.bytes(length);
                if (@as(u64, offset) + length > self.memory_size) return Error.InvalidSection;
                self.data_segments[i] = .{ .offset = offset, .bytes_offset = bytes_offset, .bytes_length = length };
            }
            self.data_segment_count = count;
        }

        fn findRender(self: *Self) Error!u32 {
            for (self.exports[0..self.export_count]) |exp| {
                if (exp.kind == 0 and std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], "render")) {
                    if (exp.index >= self.function_count) return Error.InvalidIndex;
                    const ft = self.types[self.functions[exp.index].type_index];
                    if (ft.params != 1 or ft.results != 1) return Error.InvalidRenderSignature;
                    return exp.index;
                }
            }
            return Error.MissingRender;
        }

        fn resolveInputPointer(self: *Self, input_size: usize) Error!u32 {
            const pointer = try self.staticI32Getter("input_ptr") orelse return Error.MissingInputBuffer;
            const bytes_capacity = try self.staticI32Getter("input_bytes_cap");
            const utf8_capacity = try self.staticI32Getter("input_utf8_cap");
            if ((bytes_capacity == null) == (utf8_capacity == null)) return Error.InvalidInputContract;
            const capacity = bytes_capacity orelse utf8_capacity.?;
            if (input_size > capacity) return Error.InputTooLarge;
            if (utf8_capacity != null and !std.unicode.utf8ValidateSlice(self.target_input)) return Error.InvalidUTF8;
            const end = @as(u64, pointer) + input_size;
            if (end > self.memory_size) return Error.InputTooLarge;
            return pointer;
        }

        fn staticI32Getter(self: *const Self, name: []const u8) Error!?u32 {
            var function_index: ?u32 = null;
            for (self.exports[0..self.export_count]) |exp| {
                if (!std.mem.eql(u8, self.module[exp.name_offset .. exp.name_offset + exp.name_length], name)) continue;
                if (function_index != null or exp.kind != 0 or exp.index >= self.function_count) return Error.InvalidInputContract;
                function_index = exp.index;
            }
            const index = function_index orelse return null;
            if (index < self.import_count) return Error.InvalidInputContract;
            const function = self.functions[index];
            const function_type = self.types[function.type_index];
            if (function_type.params != 0 or function_type.results != 1 or function_type.result_type != .i32) {
                return Error.InvalidInputContract;
            }
            if (function.final_instruction != function.first_instruction + 1) return Error.InvalidInputContract;
            const value_instruction = self.instructions[function.first_instruction];
            if (self.instructions[function.final_instruction].op != 0x0b) return Error.InvalidInputContract;
            return switch (value_instruction.op) {
                0x41 => @truncate(value_instruction.immediate),
                0x23 => blk: {
                    if (value_instruction.immediate >= self.global_count) return Error.InvalidInputContract;
                    const global = self.globals[@intCast(value_instruction.immediate)];
                    if (global.mutable or global.initial > std.math.maxInt(u32)) return Error.InvalidInputContract;
                    break :blk @truncate(global.initial);
                },
                else => Error.InvalidInputContract,
            };
        }

        fn staticCapacity(self: *const Self, utf8_name: []const u8, bytes_name: []const u8) Error!?u32 {
            const utf8_capacity = try self.staticI32Getter(utf8_name);
            const bytes_capacity = try self.staticI32Getter(bytes_name);
            if (utf8_capacity != null and bytes_capacity != null) return Error.InvalidInputContract;
            return utf8_capacity orelse bytes_capacity;
        }

        fn enterFunction(self: *Self, function_index: u32, return_instruction: u32, arguments: []const Value) Error!void {
            if (function_index >= self.function_count or function_index < self.import_count) return Error.InvalidIndex;
            if (self.frame_count >= MAX_FRAMES) return Error.CallDepthExceeded;
            const function = self.functions[function_index];
            const ft = self.types[function.type_index];
            if (arguments.len != ft.params) return Error.InvalidType;
            if (self.locals_count + function.local_count > MAX_LOCALS) return Error.LocalLimitExceeded;
            const locals_base = self.locals_count;
            @memset(self.locals[locals_base .. locals_base + function.local_count], 0);
            @memcpy(self.locals[locals_base .. locals_base + arguments.len], arguments);
            const type_start: usize = function.local_types_offset;
            @memcpy(
                self.local_types[locals_base .. locals_base + function.local_count],
                self.function_local_types[type_start .. type_start + function.local_count],
            );
            self.locals_count += function.local_count;
            const control_base = self.control_count;
            if (control_base >= MAX_CONTROLS) return Error.ControlDepthExceeded;
            self.frames[self.frame_count] = .{
                .function_index = function_index,
                .locals_base = @intCast(locals_base),
                .locals_count = function.local_count,
                .stack_base = @intCast(self.stack_count),
                .control_base = @intCast(control_base),
                .return_instruction = return_instruction,
            };
            self.frame_count += 1;
            self.controls[self.control_count] = .{
                .kind = .function,
                .instruction = function.first_instruction,
                .end_instruction = function.final_instruction,
                .stack_base = @intCast(self.stack_count),
                .result_arity = ft.results,
            };
            self.control_count += 1;
            self.current_instruction = function.first_instruction;
            if (comptime track_telemetry) self.function_invocations[function_index] += 1;
        }

        fn indirectTarget(self: *const Self, instruction: Instruction) ?u32 {
            if (instruction.op != 0x11 or indirectTableIndex(instruction) != 0 or self.stack_count == 0) return null;
            const element_index: u32 = @truncate(self.stack[self.stack_count - 1]);
            if (element_index >= self.table_size) return null;
            const function_index = self.table[element_index];
            if (function_index == NO_FUNCTION or function_index >= self.function_count) return null;
            if (!self.sameFunctionType(indirectTypeIndex(instruction), self.functions[function_index].type_index)) return null;
            return function_index;
        }

        fn sameFunctionType(self: *const Self, left_index: u32, right_index: u32) bool {
            if (left_index >= self.type_count or right_index >= self.type_count) return false;
            const left = self.types[left_index];
            const right = self.types[right_index];
            if (left.params != right.params or left.results != right.results or left.result_type != right.result_type) return false;
            return std.mem.eql(ValType, left.parameter_types[0..left.params], right.parameter_types[0..right.params]);
        }

        fn callFunction(self: *Self, function_index: u32, return_instruction: u32) Error!void {
            if (function_index >= self.function_count) return Error.InvalidIndex;
            const ft = self.types[self.functions[function_index].type_index];
            if (self.stack_count < ft.params) return Error.StackUnderflow;
            var arguments: [MAX_FUNCTION_PARAMETERS]Value = undefined;
            const start = self.stack_count - ft.params;
            @memcpy(arguments[0..ft.params], self.stack[start..self.stack_count]);
            self.stack_count = start;
            if (comptime track_telemetry) self.counters.calls += 1;
            if (function_index < self.import_count) {
                self.host_call = .{
                    .function_index = function_index,
                    .arguments = arguments,
                    .argument_count = ft.params,
                    .return_instruction = return_instruction,
                };
                self.current_instruction = return_instruction;
                self.status = .awaiting_host;
                return;
            }
            try self.enterFunction(function_index, return_instruction, arguments[0..ft.params]);
        }

        fn push(self: *Self, value: Value, value_type: ValType) Error!void {
            if (self.stack_count >= MAX_VALUES) return Error.StackOverflow;
            self.stack[self.stack_count] = value;
            self.stack_types[self.stack_count] = value_type;
            self.stack_count += 1;
        }

        fn pop(self: *Self) Error!Value {
            if (self.stack_count == 0) return Error.StackUnderflow;
            self.stack_count -= 1;
            return self.stack[self.stack_count];
        }

        fn pop32(self: *Self) Error!u32 {
            return @truncate(try self.pop());
        }

        fn pop64(self: *Self) Error!u64 {
            return @truncate(try self.pop());
        }

        fn currentFrame(self: *Self) *Frame {
            return &self.frames[self.frame_count - 1];
        }

        fn trapWith(self: *Self, reason: Trap) Error {
            self.trap = reason;
            return Error.UnsupportedFeature;
        }

        fn normalizeStack(self: *Self, base: usize, arity: u1) Error!void {
            const result_type = if (arity == 1 and self.stack_count > 0) self.stack_types[self.stack_count - 1] else .i32;
            const result = if (arity == 1) try self.pop() else 0;
            if (base > self.stack_count) return Error.StackUnderflow;
            self.stack_count = base;
            if (arity == 1) try self.push(result, result_type);
        }

        fn finishFunction(self: *Self) Error!void {
            const frame = self.currentFrame().*;
            const ft = self.types[self.functions[frame.function_index].type_index];
            const value = if (ft.results == 1) try self.pop() else 0;
            self.stack_count = frame.stack_base;
            self.locals_count = frame.locals_base;
            self.control_count = frame.control_base;
            self.frame_count -= 1;
            if (comptime track_telemetry) self.counters.returns += 1;
            if (self.frame_count == 0) {
                self.result = @truncate(value);
                self.current_instruction = NO_INSTRUCTION;
                self.status = .halted;
                return;
            }
            if (ft.results == 1) try self.push(value, ft.result_type.?);
            self.current_instruction = frame.return_instruction;
        }

        fn branch(self: *Self, depth: u32) Error!void {
            const frame = self.currentFrame().*;
            if (depth >= self.control_count - frame.control_base) return self.trapWith(.invalid_control);
            const target_index = self.control_count - 1 - depth;
            const target = self.controls[target_index];
            const arity: u1 = if (target.kind == .loop) 0 else target.result_arity;
            try self.normalizeStack(target.stack_base, arity);
            if (comptime track_telemetry) self.counters.branches += 1;
            if (target.kind == .loop) {
                self.control_count = target_index + 1;
                if (comptime track_telemetry) {
                    self.loop_counts[target.instruction] += 1;
                    self.counters.loop_iterations += 1;
                }
                self.current_instruction = target.instruction + 1;
            } else {
                self.control_count = target_index + 1;
                self.current_instruction = target.end_instruction;
            }
        }

        fn branchTableDepth(self: *const Self, instruction: Instruction) ?u32 {
            if (instruction.op != 0x0e or self.stack_count == 0) return null;
            const offset: u32 = @truncate(instruction.immediate);
            const target_count: u32 = @truncate(instruction.immediate >> 32);
            const selector: u32 = @truncate(self.stack[self.stack_count - 1]);
            const selected = if (selector < target_count) selector else target_count;
            const index = @as(u64, offset) + selected;
            if (index >= self.branch_table_target_count) return null;
            return self.branch_table_targets[@intCast(index)];
        }

        fn readMemory(self: *Self, address: u32, offset: u64, width: u8) Error!u64 {
            const effective = @as(u64, address) + offset;
            if (effective + width > self.memory_size) return self.trapWith(.out_of_bounds_memory);
            const start: usize = @intCast(effective);
            if (comptime track_telemetry) {
                self.counters.memory_reads += 1;
                self.last_access = .{ .valid = true, .address = @intCast(effective), .width = width };
                self.last_read_access = self.last_access;
                self.last_access_kind = .read;
                self.markMemoryRead(start, width);
            }
            return switch (width) {
                1 => self.memory[start],
                2 => std.mem.readInt(u16, self.memory[start..][0..2], .little),
                4 => std.mem.readInt(u32, self.memory[start..][0..4], .little),
                8 => std.mem.readInt(u64, self.memory[start..][0..8], .little),
                else => unreachable,
            };
        }

        fn readMemory128(self: *Self, address: u32, offset: u32) Error!u128 {
            const effective = @as(u64, address) + offset;
            if (effective + 16 > self.memory_size) return self.trapWith(.out_of_bounds_memory);
            const start: usize = @intCast(effective);
            if (comptime track_telemetry) {
                self.counters.memory_reads += 1;
                self.last_access = .{ .valid = true, .address = @intCast(effective), .width = 16 };
                self.last_read_access = self.last_access;
                self.last_access_kind = .read;
                self.markMemoryRead(start, 16);
            }
            return std.mem.readInt(u128, self.memory[start..][0..16], .little);
        }

        fn writeMemory(self: *Self, address: u32, offset: u64, width: u8, value: u64) Error!void {
            const effective = @as(u64, address) + offset;
            if (effective + width > self.memory_size) return self.trapWith(.out_of_bounds_memory);
            const start: usize = @intCast(effective);
            if (comptime track_telemetry) {
                self.counters.memory_writes += 1;
                self.last_access = .{ .valid = true, .address = @intCast(effective), .width = width };
                self.last_write_access = self.last_access;
                self.last_access_kind = .write;
            }
            switch (width) {
                1 => self.memory[start] = @truncate(value),
                2 => std.mem.writeInt(u16, self.memory[start..][0..2], @truncate(value), .little),
                4 => std.mem.writeInt(u32, self.memory[start..][0..4], @truncate(value), .little),
                8 => std.mem.writeInt(u64, self.memory[start..][0..8], value, .little),
                else => unreachable,
            }
            self.markMemoryWritten(start, width);
        }

        fn writeMemory128(self: *Self, address: u32, offset: u32, value: u128) Error!void {
            const effective = @as(u64, address) + offset;
            if (effective + 16 > self.memory_size) return self.trapWith(.out_of_bounds_memory);
            const start: usize = @intCast(effective);
            if (comptime track_telemetry) {
                self.counters.memory_writes += 1;
                self.last_access = .{ .valid = true, .address = @intCast(effective), .width = 16 };
                self.last_write_access = self.last_access;
                self.last_access_kind = .write;
            }
            std.mem.writeInt(u128, self.memory[start..][0..16], value, .little);
            self.markMemoryWritten(start, 16);
        }

        fn markMemoryPages(pages: *[memory_page_words]u64, start: usize, length: usize) void {
            if (length == 0) return;
            const first = start / WASM_PAGE_BYTES;
            const last = (start + length - 1) / WASM_PAGE_BYTES;
            var page = first;
            while (true) : (page += 1) {
                pages[page / MEMORY_PAGE_WORD_BITS] |= @as(u64, 1) << @intCast(page % MEMORY_PAGE_WORD_BITS);
                if (page == last) break;
            }
        }

        /// Adds one operation and its bytes to each page the range touches.
        fn countMemoryPageAccess(
            operations: *[max_memory_pages]u64,
            bytes: *[max_memory_pages]u64,
            start: usize,
            length: usize,
        ) void {
            const end = start + length;
            var page = start / WASM_PAGE_BYTES;
            var page_start = start;
            while (page_start < end) : (page += 1) {
                const page_end = @min(end, (page + 1) * WASM_PAGE_BYTES);
                operations[page] += 1;
                bytes[page] += page_end - page_start;
                page_start = page_end;
            }
        }

        fn markMemoryRead(self: *Self, start: usize, length: usize) void {
            if (comptime !track_telemetry) return;
            if (length == 0) return;
            markMemoryPages(&self.memory_pages_read, start, length);
            countMemoryPageAccess(&self.memory_page_reads, &self.memory_page_bytes_read, start, length);
        }

        fn markMemoryWritten(self: *Self, start: usize, length: usize) void {
            if (length == 0) return;
            markMemoryPages(&self.memory_dirty, start, length);
            if (comptime !track_telemetry) return;
            // The writing instruction was already counted in stepImpl.
            if (self.counters.first_memory_write_instruction == null)
                self.counters.first_memory_write_instruction = self.counters.instructions -| 1;
            markMemoryPages(&self.memory_pages_written, start, length);
            countMemoryPageAccess(&self.memory_page_writes, &self.memory_page_bytes_written, start, length);
            const end = start + length;
            var address = start;
            while (address < end and address % 8 != 0) : (address += 1)
                self.memory_written[address / 8] |= @as(u8, 1) << @intCast(address % 8);
            const full_byte_end = end - end % 8;
            if (address < full_byte_end) {
                @memset(self.memory_written[address / 8 .. full_byte_end / 8], 0xff);
                address = full_byte_end;
            }
            while (address < end) : (address += 1)
                self.memory_written[address / 8] |= @as(u8, 1) << @intCast(address % 8);
        }

        fn executeMemoryCopy(self: *Self) Error!void {
            const length = try self.pop32();
            const source = try self.pop32();
            const destination = try self.pop32();
            const source_end = @as(u64, source) + length;
            const destination_end = @as(u64, destination) + length;
            if (source_end > self.memory_size or destination_end > self.memory_size)
                return self.trapWith(.out_of_bounds_memory);
            if (length == 0) return;

            const source_start: usize = source;
            const destination_start: usize = destination;
            const byte_count: usize = length;
            if (destination_start <= source_start) {
                std.mem.copyForwards(
                    u8,
                    self.memory[destination_start .. destination_start + byte_count],
                    self.memory[source_start .. source_start + byte_count],
                );
            } else {
                std.mem.copyBackwards(
                    u8,
                    self.memory[destination_start .. destination_start + byte_count],
                    self.memory[source_start .. source_start + byte_count],
                );
            }
            if (comptime track_telemetry) {
                self.counters.memory_reads += 1;
                self.counters.memory_writes += 1;
                self.last_read_access = .{ .valid = true, .address = source, .width = length };
                self.last_write_access = .{ .valid = true, .address = destination, .width = length };
                self.last_access = self.last_write_access;
                self.last_access_kind = .write;
                self.markMemoryRead(source_start, byte_count);
            }
            self.markMemoryWritten(destination_start, byte_count);
        }

        fn executeMemoryFill(self: *Self) Error!void {
            const length = try self.pop32();
            const value = try self.pop32();
            const destination = try self.pop32();
            const destination_end = @as(u64, destination) + length;
            if (destination_end > self.memory_size) return self.trapWith(.out_of_bounds_memory);
            if (length == 0) return;

            const destination_start: usize = destination;
            const byte_count: usize = length;
            @memset(self.memory[destination_start .. destination_start + byte_count], @as(u8, @truncate(value)));
            if (comptime track_telemetry) {
                self.counters.memory_writes += 1;
                self.last_write_access = .{ .valid = true, .address = destination, .width = length };
                self.last_access = self.last_write_access;
                self.last_access_kind = .write;
            }
            self.markMemoryWritten(destination_start, byte_count);
        }

        fn binary32(self: *Self, comptime operation: anytype) Error!void {
            const right = try self.pop32();
            const left = try self.pop32();
            try self.push(operation(left, right), .i32);
        }

        fn binary64(self: *Self, result_type: ValType, comptime operation: anytype) Error!void {
            const right = try self.pop64();
            const left = try self.pop64();
            try self.push(operation(left, right), result_type);
        }

        fn stepImpl(self: *Self) Error!void {
            if (self.current_instruction >= self.instruction_count) return Error.InvalidIndex;
            const instruction = self.instructions[self.current_instruction];
            self.last_executed_instruction = self.current_instruction;
            self.counters.instructions += 1;
            var next = self.current_instruction + 1;
            switch (instruction.op) {
                0x00 => return self.trapWith(.explicit_unreachable),
                0x01 => {},
                0x02, 0x03, 0x04 => {
                    if (self.control_count >= MAX_CONTROLS) return Error.ControlDepthExceeded;
                    const kind: ControlKind = switch (instruction.op) {
                        0x02 => .block,
                        0x03 => .loop,
                        else => .if_,
                    };
                    if (instruction.match == NO_INSTRUCTION) return Error.InvalidSection;
                    if (instruction.op == 0x04) {
                        const condition = try self.pop32();
                        if (condition == 0) next = if (instruction.else_instruction == NO_INSTRUCTION) instruction.match else instruction.else_instruction + 1;
                    }
                    self.controls[self.control_count] = .{
                        .kind = kind,
                        .instruction = self.current_instruction,
                        .end_instruction = instruction.match,
                        .stack_base = @intCast(self.stack_count),
                        .result_arity = instruction.result_arity,
                    };
                    self.control_count += 1;
                },
                0x05 => next = instruction.match,
                0x0b => {
                    if (self.control_count == 0) return self.trapWith(.invalid_control);
                    const control = self.controls[self.control_count - 1];
                    try self.normalizeStack(control.stack_base, control.result_arity);
                    self.control_count -= 1;
                    if (control.kind == .function) return self.finishFunction();
                },
                0x0c => {
                    try self.branch(@intCast(instruction.immediate));
                    return;
                },
                0x0d => {
                    if (try self.pop32() != 0) {
                        try self.branch(@intCast(instruction.immediate));
                        return;
                    }
                },
                0x0e => {
                    const depth = self.branchTableDepth(instruction) orelse return Error.InvalidIndex;
                    _ = try self.pop32();
                    try self.branch(depth);
                    return;
                },
                0x0f => {
                    try self.branch(@intCast(self.control_count - 1 - self.currentFrame().control_base));
                    return;
                },
                0x10 => {
                    const function_index: u32 = @intCast(instruction.immediate);
                    try self.callFunction(function_index, next);
                    return;
                },
                0x11 => {
                    const expected_type = indirectTypeIndex(instruction);
                    const element_index = try self.pop32();
                    if (element_index >= self.table_size) return self.trapWith(.out_of_bounds_table);
                    const function_index = self.table[element_index];
                    if (function_index == NO_FUNCTION) return self.trapWith(.uninitialized_element);
                    if (function_index >= self.function_count) return Error.InvalidIndex;
                    if (!self.sameFunctionType(expected_type, self.functions[function_index].type_index))
                        return self.trapWith(.indirect_call_type_mismatch);
                    if (comptime track_telemetry) self.counters.indirect_calls += 1;
                    try self.callFunction(function_index, next);
                    return;
                },
                0x1a => _ = try self.pop(),
                0x1b => {
                    const condition = try self.pop32();
                    if (self.stack_count == 0) return Error.StackUnderflow;
                    const result_type = self.stack_types[self.stack_count - 1];
                    const right = try self.pop();
                    const left = try self.pop();
                    try self.push(if (condition != 0) left else right, result_type);
                },
                0x20 => {
                    const local = self.currentFrame().locals_base + @as(u32, @intCast(instruction.immediate));
                    if (local >= self.locals_count) return Error.InvalidIndex;
                    try self.push(self.locals[local], self.local_types[local]);
                },
                0x21 => {
                    const local = self.currentFrame().locals_base + @as(u32, @intCast(instruction.immediate));
                    if (local >= self.locals_count) return Error.InvalidIndex;
                    self.locals[local] = try self.pop();
                },
                0x22 => {
                    const local = self.currentFrame().locals_base + @as(u32, @intCast(instruction.immediate));
                    if (local >= self.locals_count or self.stack_count == 0) return Error.InvalidIndex;
                    self.locals[local] = self.stack[self.stack_count - 1];
                },
                0x23 => {
                    if (instruction.immediate >= self.global_count) return Error.InvalidIndex;
                    const global = self.globals[@intCast(instruction.immediate)];
                    try self.push(global.value, global.value_type);
                },
                0x24 => {
                    if (instruction.immediate >= self.global_count or !self.globals[@intCast(instruction.immediate)].mutable) return Error.InvalidIndex;
                    const value = try self.pop();
                    self.globals[@intCast(instruction.immediate)].value = value;
                    if (comptime track_telemetry) {
                        if (instruction.immediate == 0) self.stack_pointer_minimum = @min(self.stack_pointer_minimum, value);
                    }
                },
                0x28...0x35 => try self.executeLoad(instruction),
                0x36...0x3e => try self.executeStore(instruction),
                0x3f => try self.push(self.memory_pages, .i32),
                0x41 => try self.push(instruction.immediate, .i32),
                0x42 => try self.push(instruction.immediate, .i64),
                0x43 => try self.push(instruction.immediate, .f32),
                0x44 => try self.push(instruction.immediate, .f64),
                0x45 => try self.push(@intFromBool((try self.pop32()) == 0), .i32),
                0x46 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a == b);
                    }
                }.f),
                0x47 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a != b);
                    }
                }.f),
                0x48 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(@as(i32, @bitCast(a)) < @as(i32, @bitCast(b)));
                    }
                }.f),
                0x49 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a < b);
                    }
                }.f),
                0x4a => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(@as(i32, @bitCast(a)) > @as(i32, @bitCast(b)));
                    }
                }.f),
                0x4b => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a > b);
                    }
                }.f),
                0x4c => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(@as(i32, @bitCast(a)) <= @as(i32, @bitCast(b)));
                    }
                }.f),
                0x4d => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a <= b);
                    }
                }.f),
                0x4e => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(@as(i32, @bitCast(a)) >= @as(i32, @bitCast(b)));
                    }
                }.f),
                0x4f => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @intFromBool(a >= b);
                    }
                }.f),
                0x50 => try self.push(@intFromBool((try self.pop64()) == 0), .i32),
                0x51 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a == b);
                    }
                }.f),
                0x52 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a != b);
                    }
                }.f),
                0x53 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(@as(i64, @bitCast(a)) < @as(i64, @bitCast(b)));
                    }
                }.f),
                0x54 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a < b);
                    }
                }.f),
                0x55 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(@as(i64, @bitCast(a)) > @as(i64, @bitCast(b)));
                    }
                }.f),
                0x56 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a > b);
                    }
                }.f),
                0x57 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(@as(i64, @bitCast(a)) <= @as(i64, @bitCast(b)));
                    }
                }.f),
                0x58 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a <= b);
                    }
                }.f),
                0x59 => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(@as(i64, @bitCast(a)) >= @as(i64, @bitCast(b)));
                    }
                }.f),
                0x5a => try self.binary64(.i32, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @intFromBool(a >= b);
                    }
                }.f),
                0x67 => try self.push(@clz(try self.pop32()), .i32),
                0x68 => try self.push(@ctz(try self.pop32()), .i32),
                0x69 => try self.push(@popCount(try self.pop32()), .i32),
                0x6a => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a +% b;
                    }
                }.f),
                0x6b => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a -% b;
                    }
                }.f),
                0x6c => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a *% b;
                    }
                }.f),
                0x6d...0x70 => try self.executeDivision32(instruction.op),
                0x71 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a & b;
                    }
                }.f),
                0x72 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a | b;
                    }
                }.f),
                0x73 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a ^ b;
                    }
                }.f),
                0x74 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a << @intCast(b & 31);
                    }
                }.f),
                0x75 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return @bitCast(@as(i32, @bitCast(a)) >> @intCast(b & 31));
                    }
                }.f),
                0x76 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return a >> @intCast(b & 31);
                    }
                }.f),
                0x77 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return std.math.rotl(u32, a, b);
                    }
                }.f),
                0x78 => try self.binary32(struct {
                    fn f(a: u32, b: u32) u32 {
                        return std.math.rotr(u32, a, b);
                    }
                }.f),
                0x79 => try self.push(@clz(try self.pop64()), .i64),
                0x7a => try self.push(@ctz(try self.pop64()), .i64),
                0x7b => try self.push(@popCount(try self.pop64()), .i64),
                0x7c => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a +% b;
                    }
                }.f),
                0x7d => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a -% b;
                    }
                }.f),
                0x7e => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a *% b;
                    }
                }.f),
                0x7f...0x82 => try self.executeDivision64(instruction.op),
                0x83 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a & b;
                    }
                }.f),
                0x84 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a | b;
                    }
                }.f),
                0x85 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a ^ b;
                    }
                }.f),
                0x86 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a << @intCast(b & 63);
                    }
                }.f),
                0x87 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return @bitCast(@as(i64, @bitCast(a)) >> @intCast(b & 63));
                    }
                }.f),
                0x88 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return a >> @intCast(b & 63);
                    }
                }.f),
                0x89 => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return std.math.rotl(u64, a, b);
                    }
                }.f),
                0x8a => try self.binary64(.i64, struct {
                    fn f(a: u64, b: u64) u64 {
                        return std.math.rotr(u64, a, b);
                    }
                }.f),
                0xa7 => try self.push(@as(u32, @truncate(try self.pop())), .i32),
                0xac => try self.push(@as(u64, @bitCast(@as(i64, @as(i32, @bitCast(try self.pop32()))))), .i64),
                0xad => try self.push(try self.pop32(), .i64),
                0xc0 => try self.push(signExtend8To32(try self.pop32()), .i32),
                0xc1 => try self.push(signExtend16To32(try self.pop32()), .i32),
                0xc2 => try self.push(signExtend8To64(try self.pop64()), .i64),
                0xc3 => try self.push(signExtend16To64(try self.pop64()), .i64),
                0xc4 => try self.push(signExtend32To64(try self.pop64()), .i64),
                0x5b...0x66, 0x8b...0xa6, 0xa8...0xab, 0xae...0xbf => try self.executeFloat(instruction.op),
                0xfc => switch (instruction.immediate) {
                    0...7 => try self.executeTruncSat(@intCast(instruction.immediate)),
                    10 => try self.executeMemoryCopy(),
                    11 => try self.executeMemoryFill(),
                    else => return self.trapWith(.unsupported_instruction),
                },
                0xfd => try self.executeSIMD(instruction),
                else => return self.trapWith(.unsupported_instruction),
            }
            self.current_instruction = next;
        }

        fn executeLoad(self: *Self, instruction: Instruction) Error!void {
            const address = try self.pop32();
            const raw = switch (instruction.op) {
                0x28, 0x2a => try self.readMemory(address, instruction.immediate, 4),
                0x29, 0x2b => try self.readMemory(address, instruction.immediate, 8),
                0x2c, 0x2d, 0x30, 0x31 => try self.readMemory(address, instruction.immediate, 1),
                0x2e, 0x2f, 0x32, 0x33 => try self.readMemory(address, instruction.immediate, 2),
                0x34, 0x35 => try self.readMemory(address, instruction.immediate, 4),
                else => unreachable,
            };
            const value: u64 = switch (instruction.op) {
                0x2c => signExtend8To32(@truncate(raw)),
                0x2e => signExtend16To32(@truncate(raw)),
                0x30 => signExtend8To64(raw),
                0x32 => signExtend16To64(raw),
                0x34 => signExtend32To64(raw),
                else => raw,
            };
            const result_type: ValType = switch (instruction.op) {
                0x28, 0x2c...0x2f => .i32,
                0x29, 0x30...0x35 => .i64,
                0x2a => .f32,
                0x2b => .f64,
                else => unreachable,
            };
            try self.push(value, result_type);
        }

        fn executeStore(self: *Self, instruction: Instruction) Error!void {
            const value: u64 = @truncate(try self.pop());
            const address = try self.pop32();
            const width: u8 = switch (instruction.op) {
                0x36, 0x38 => 4,
                0x37, 0x39 => 8,
                0x3a, 0x3c => 1,
                0x3b, 0x3d => 2,
                0x3e => 4,
                else => unreachable,
            };
            try self.writeMemory(address, instruction.immediate, width, value);
        }

        fn popF32(self: *Self) Error!f32 {
            return @bitCast(try self.pop32());
        }

        fn popF64(self: *Self) Error!f64 {
            return @bitCast(try self.pop64());
        }

        fn pushF32(self: *Self, value: f32) Error!void {
            try self.push(@as(u32, @bitCast(value)), .f32);
        }

        fn pushF64(self: *Self, value: f64) Error!void {
            try self.push(@as(u64, @bitCast(value)), .f64);
        }

        /// Scalar f32 and f64 comparisons, arithmetic, conversions and
        /// reinterpretations from Wasm 1.0.
        fn executeFloat(self: *Self, op: u8) Error!void {
            switch (op) {
                0x5b...0x60 => {
                    const right = try self.popF32();
                    const left = try self.popF32();
                    try self.push(@intFromBool(floatCompare(f32, op - 0x5b, left, right)), .i32);
                },
                0x61...0x66 => {
                    const right = try self.popF64();
                    const left = try self.popF64();
                    try self.push(@intFromBool(floatCompare(f64, op - 0x61, left, right)), .i32);
                },
                0x8b...0x91 => try self.pushF32(floatUnary(f32, op - 0x8b, try self.popF32())),
                0x92...0x98 => {
                    const right = try self.popF32();
                    const left = try self.popF32();
                    try self.pushF32(floatBinary(f32, op - 0x92, left, right));
                },
                0x99...0x9f => try self.pushF64(floatUnary(f64, op - 0x99, try self.popF64())),
                0xa0...0xa6 => {
                    const right = try self.popF64();
                    const left = try self.popF64();
                    try self.pushF64(floatBinary(f64, op - 0xa0, left, right));
                },
                0xa8 => try self.push(@as(u32, @bitCast(truncToInt(i32, try self.popF32()) orelse return self.trapWith(.integer_overflow))), .i32),
                0xa9 => try self.push(truncToInt(u32, try self.popF32()) orelse return self.trapWith(.integer_overflow), .i32),
                0xaa => try self.push(@as(u32, @bitCast(truncToInt(i32, try self.popF64()) orelse return self.trapWith(.integer_overflow))), .i32),
                0xab => try self.push(truncToInt(u32, try self.popF64()) orelse return self.trapWith(.integer_overflow), .i32),
                0xae => try self.push(@as(u64, @bitCast(truncToInt(i64, try self.popF32()) orelse return self.trapWith(.integer_overflow))), .i64),
                0xaf => try self.push(truncToInt(u64, try self.popF32()) orelse return self.trapWith(.integer_overflow), .i64),
                0xb0 => try self.push(@as(u64, @bitCast(truncToInt(i64, try self.popF64()) orelse return self.trapWith(.integer_overflow))), .i64),
                0xb1 => try self.push(truncToInt(u64, try self.popF64()) orelse return self.trapWith(.integer_overflow), .i64),
                0xb2 => try self.pushF32(@floatFromInt(@as(i32, @bitCast(try self.pop32())))),
                0xb3 => try self.pushF32(@floatFromInt(try self.pop32())),
                0xb4 => try self.pushF32(@floatFromInt(@as(i64, @bitCast(try self.pop64())))),
                0xb5 => try self.pushF32(@floatFromInt(try self.pop64())),
                0xb6 => try self.pushF32(@floatCast(try self.popF64())),
                0xb7 => try self.pushF64(@floatFromInt(@as(i32, @bitCast(try self.pop32())))),
                0xb8 => try self.pushF64(@floatFromInt(try self.pop32())),
                0xb9 => try self.pushF64(@floatFromInt(@as(i64, @bitCast(try self.pop64())))),
                0xba => try self.pushF64(@floatFromInt(try self.pop64())),
                0xbb => try self.pushF64(try self.popF32()),
                0xbc => try self.push(try self.pop32(), .i32),
                0xbd => try self.push(try self.pop64(), .i64),
                0xbe => try self.push(try self.pop32(), .f32),
                0xbf => try self.push(try self.pop64(), .f64),
                else => return self.trapWith(.unsupported_instruction),
            }
        }

        /// `i32.trunc_sat_f32_s` (0) through `i64.trunc_sat_f64_u` (7).
        fn executeTruncSat(self: *Self, subopcode: u3) Error!void {
            switch (subopcode) {
                0 => try self.push(@as(u32, @bitCast(truncSat(i32, try self.popF32()))), .i32),
                1 => try self.push(truncSat(u32, try self.popF32()), .i32),
                2 => try self.push(@as(u32, @bitCast(truncSat(i32, try self.popF64()))), .i32),
                3 => try self.push(truncSat(u32, try self.popF64()), .i32),
                4 => try self.push(@as(u64, @bitCast(truncSat(i64, try self.popF32()))), .i64),
                5 => try self.push(truncSat(u64, try self.popF32()), .i64),
                6 => try self.push(@as(u64, @bitCast(truncSat(i64, try self.popF64()))), .i64),
                7 => try self.push(truncSat(u64, try self.popF64()), .i64),
            }
        }

        fn executeSIMD(self: *Self, instruction: Instruction) Error!void {
            const subopcode = simdSubopcode(instruction);
            switch (subopcode) {
                0 => { // v128.load
                    const address = try self.pop32();
                    try self.push(try self.readMemory128(address, simdImmediate(instruction)), .v128);
                },
                11 => { // v128.store
                    const value = try self.pop();
                    const address = try self.pop32();
                    try self.writeMemory128(address, simdImmediate(instruction), value);
                },
                12 => { // v128.const
                    const offset: usize = simdImmediate(instruction);
                    if (offset + 16 > self.module.len) return Error.InvalidSection;
                    try self.push(std.mem.readInt(u128, self.module[offset..][0..16], .little), .v128);
                },
                13 => { // i8x16.shuffle
                    const right = try self.pop();
                    const left = try self.pop();
                    const offset: usize = simdImmediate(instruction);
                    if (offset + 16 > self.module.len) return Error.InvalidSection;
                    try self.push(try i8x16Shuffle(left, right, self.module[offset..][0..16]), .v128);
                },
                14 => { // i8x16.swizzle
                    const indices = try self.pop();
                    const table = try self.pop();
                    try self.push(i8x16Swizzle(table, indices), .v128);
                },
                7 => { // v128.load8_splat
                    const address = try self.pop32();
                    try self.push(splatByte(@truncate(try self.readMemory(address, simdImmediate(instruction), 1))), .v128);
                },
                15 => try self.push(splatByte(@truncate(try self.pop32())), .v128),
                16 => { // i16x8.splat
                    const half: u16 = @truncate(try self.pop32());
                    try self.push(splatWord(@as(u32, half) | (@as(u32, half) << 16)), .v128);
                },
                17 => try self.push(splatWord(try self.pop32()), .v128),
                21, 22 => { // i8x16.extract_lane_s, i8x16.extract_lane_u
                    const lane = try simdLane(instruction, 16);
                    const value = try self.pop();
                    const byte: u8 = @truncate(value >> (lane * 8));
                    try self.push(if (subopcode == 21) signExtend8To32(byte) else byte, .i32);
                },
                23 => { // i8x16.replace_lane
                    const lane = try simdLane(instruction, 16);
                    const byte: u8 = @truncate(try self.pop32());
                    const value = try self.pop();
                    try self.push(replaceLane(value, lane * 8, 8, byte), .v128);
                },
                25 => { // i16x8.extract_lane_u
                    const lane = try simdLane(instruction, 8);
                    const value = try self.pop();
                    try self.push(@as(u16, @truncate(value >> (lane * 16))), .i32);
                },
                28 => { // i32x4.replace_lane
                    const lane = try simdLane(instruction, 4);
                    const word = try self.pop32();
                    const value = try self.pop();
                    try self.push(replaceLane(value, lane * 32, 32, word), .v128);
                },
                31 => { // f32x4.extract_lane
                    const lane = try simdLane(instruction, 4);
                    const value = try self.pop();
                    try self.push(@as(u32, @truncate(value >> (lane * 32))), .f32);
                },
                35, 36, 38, 40, 42, 44, 110, 113, 119, 121 => {
                    const right = try self.pop();
                    const left = try self.pop();
                    try self.push(i8x16Binary(left, right, subopcode), .v128);
                },
                77 => try self.push(~(try self.pop()), .v128), // v128.not
                78, 79, 80, 81 => { // v128.and, v128.andnot, v128.or, v128.xor
                    const right = try self.pop();
                    const left = try self.pop();
                    try self.push(switch (subopcode) {
                        78 => left & right,
                        79 => left & ~right,
                        80 => left | right,
                        else => left ^ right,
                    }, .v128);
                },
                82 => { // v128.bitselect
                    const mask = try self.pop();
                    const right = try self.pop();
                    const left = try self.pop();
                    try self.push((left & mask) | (right & ~mask), .v128);
                },
                83 => try self.push(@intFromBool(try self.pop() != 0), .i32), // v128.any_true
                84 => { // v128.load8_lane
                    const lane = try simdLane(instruction, 16);
                    const value = try self.pop();
                    const address = try self.pop32();
                    const byte = try self.readMemory(address, simdImmediate(instruction), 1);
                    try self.push(replaceLane(value, lane * 8, 8, byte), .v128);
                },
                88 => { // v128.store8_lane
                    const lane = try simdLane(instruction, 16);
                    const value = try self.pop();
                    const address = try self.pop32();
                    try self.writeMemory(address, simdImmediate(instruction), 1, @as(u8, @truncate(value >> (lane * 8))));
                },
                99 => { // i8x16.all_true
                    const value = try self.pop();
                    var all = true;
                    for (0..16) |lane| {
                        if (@as(u8, @truncate(value >> @as(u7, @intCast(lane * 8)))) == 0) all = false;
                    }
                    try self.push(@intFromBool(all), .i32);
                },
                135 => { // i16x8.extend_low_i8x16_s
                    const value = try self.pop();
                    var result: u128 = 0;
                    for (0..8) |lane| {
                        const byte: i8 = @bitCast(@as(u8, @truncate(value >> @as(u7, @intCast(lane * 8)))));
                        const word: u16 = @bitCast(@as(i16, byte));
                        result |= @as(u128, word) << @as(u7, @intCast(lane * 16));
                    }
                    try self.push(result, .v128);
                },
                151 => { // i16x8.min_u
                    const right = try self.pop();
                    const left = try self.pop();
                    var result: u128 = 0;
                    for (0..8) |lane| {
                        const shift: u7 = @intCast(lane * 16);
                        const a: u16 = @truncate(left >> shift);
                        const b: u16 = @truncate(right >> shift);
                        result |= @as(u128, @min(a, b)) << shift;
                    }
                    try self.push(result, .v128);
                },
                228, 229, 230 => { // f32x4.add, f32x4.sub, f32x4.mul
                    const right = try self.pop();
                    const left = try self.pop();
                    var result: u128 = 0;
                    for (0..4) |lane| {
                        const shift: u7 = @intCast(lane * 32);
                        const a: f32 = @bitCast(@as(u32, @truncate(left >> shift)));
                        const b: f32 = @bitCast(@as(u32, @truncate(right >> shift)));
                        const value: f32 = switch (subopcode) {
                            228 => a + b,
                            229 => a - b,
                            else => a * b,
                        };
                        result |= @as(u128, @as(u32, @bitCast(value))) << shift;
                    }
                    try self.push(result, .v128);
                },
                93 => { // v128.load64_zero
                    const address = try self.pop32();
                    try self.push(try self.readMemory(address, simdImmediate(instruction), 8), .v128);
                },
                100 => { // i8x16.bitmask
                    const value = try self.pop();
                    var mask: u32 = 0;
                    for (0..16) |lane| {
                        const byte: u8 = @truncate(value >> @as(u7, @intCast(lane * 8)));
                        mask |= @as(u32, byte >> 7) << @as(u5, @intCast(lane));
                    }
                    try self.push(mask, .i32);
                },
                141 => { // i16x8.shr_u
                    const shift: u4 = @truncate(try self.pop32());
                    const value = try self.pop();
                    var result: u128 = 0;
                    for (0..8) |lane| {
                        const lane_shift: u7 = @intCast(lane * 16);
                        const word: u16 = @truncate(value >> lane_shift);
                        result |= @as(u128, word >> shift) << lane_shift;
                    }
                    try self.push(result, .v128);
                },
                171, 173 => { // i32x4.shl, i32x4.shr_u
                    const shift: u5 = @truncate(try self.pop32());
                    const value = try self.pop();
                    var result: u128 = 0;
                    for (0..4) |lane| {
                        const lane_shift: u7 = @intCast(lane * 32);
                        const word: u32 = @truncate(value >> lane_shift);
                        const shifted = if (subopcode == 171) word << shift else word >> shift;
                        result |= @as(u128, shifted) << lane_shift;
                    }
                    try self.push(result, .v128);
                },
                else => return self.trapWith(.unsupported_instruction),
            }
        }

        fn executeDivision32(self: *Self, op: u8) Error!void {
            const right = try self.pop32();
            const left = try self.pop32();
            if (right == 0) return self.trapWith(.divide_by_zero);
            const value: u32 = switch (op) {
                0x6d => blk: {
                    const a: i32 = @bitCast(left);
                    const b: i32 = @bitCast(right);
                    if (a == std.math.minInt(i32) and b == -1) return self.trapWith(.integer_overflow);
                    break :blk @bitCast(@divTrunc(a, b));
                },
                0x6e => left / right,
                0x6f => blk: {
                    const a: i32 = @bitCast(left);
                    const b: i32 = @bitCast(right);
                    break :blk if (a == std.math.minInt(i32) and b == -1) 0 else @bitCast(@rem(a, b));
                },
                0x70 => left % right,
                else => unreachable,
            };
            try self.push(value, .i32);
        }

        fn executeDivision64(self: *Self, op: u8) Error!void {
            const right = try self.pop64();
            const left = try self.pop64();
            if (right == 0) return self.trapWith(.divide_by_zero);
            const value: u64 = switch (op) {
                0x7f => blk: {
                    const a: i64 = @bitCast(left);
                    const b: i64 = @bitCast(right);
                    if (a == std.math.minInt(i64) and b == -1) return self.trapWith(.integer_overflow);
                    break :blk @bitCast(@divTrunc(a, b));
                },
                0x80 => left / right,
                0x81 => blk: {
                    const a: i64 = @bitCast(left);
                    const b: i64 = @bitCast(right);
                    break :blk if (a == std.math.minInt(i64) and b == -1) 0 else @bitCast(@rem(a, b));
                },
                0x82 => left % right,
                else => unreachable,
            };
            try self.push(value, .i64);
        }
    };
}

pub fn i8x16Shuffle(left: u128, right: u128, lanes: []const u8) Error!u128 {
    if (lanes.len != 16) return Error.InvalidSection;
    var result: u128 = 0;
    for (lanes, 0..) |lane, destination| {
        if (lane >= 32) return Error.InvalidSection;
        const source = if (lane < 16) left else right;
        const source_lane: u7 = @intCast(lane & 15);
        const byte: u8 = @truncate(source >> @intCast(source_lane * 8));
        result |= @as(u128, byte) << @intCast(destination * 8);
    }
    return result;
}

fn i8x16Swizzle(table: u128, indices: u128) u128 {
    var result: u128 = 0;
    for (0..16) |lane| {
        const shift: u7 = @intCast(lane * 8);
        const index: u8 = @truncate(indices >> shift);
        if (index < 16) {
            const byte: u8 = @truncate(table >> @as(u7, @intCast(index * 8)));
            result |= @as(u128, byte) << shift;
        }
    }
    return result;
}

/// eq, ne, lt, gt, le, ge in Wasm opcode order. Comparisons with NaN are false
/// except `ne`.
fn floatCompare(comptime T: type, index: u8, left: T, right: T) bool {
    return switch (index) {
        0 => left == right,
        1 => left != right,
        2 => left < right,
        3 => left > right,
        4 => left <= right,
        else => left >= right,
    };
}

fn FloatBits(comptime T: type) type {
    return std.meta.Int(.unsigned, @bitSizeOf(T));
}

fn signBit(comptime T: type) FloatBits(T) {
    return @as(FloatBits(T), 1) << (@bitSizeOf(T) - 1);
}

/// Rounds to the nearest integer, ties to even, as Wasm `nearest`.
fn nearestEven(comptime T: type, value: T) T {
    if (!std.math.isFinite(value) or value == 0) return value;
    const truncated = @trunc(value);
    if (@abs(value - truncated) == 0.5) return 2.0 * @round(value / 2.0);
    return @round(value);
}

/// abs, neg, ceil, floor, trunc, nearest, sqrt in Wasm opcode order.
fn floatUnary(comptime T: type, index: u8, value: T) T {
    const Bits = FloatBits(T);
    const bits: Bits = @bitCast(value);
    return switch (index) {
        0 => @bitCast(bits & ~signBit(T)),
        1 => @bitCast(bits ^ signBit(T)),
        2 => @ceil(value),
        3 => @floor(value),
        4 => @trunc(value),
        5 => nearestEven(T, value),
        else => @sqrt(value),
    };
}

/// add, sub, mul, div, min, max, copysign in Wasm opcode order.
fn floatBinary(comptime T: type, index: u8, left: T, right: T) T {
    const Bits = FloatBits(T);
    return switch (index) {
        0 => left + right,
        1 => left - right,
        2 => left * right,
        3 => left / right,
        4, 5 => blk: {
            if (std.math.isNan(left) or std.math.isNan(right)) break :blk left + right;
            if (left == 0 and right == 0) {
                const a: Bits = @bitCast(left);
                const b: Bits = @bitCast(right);
                // min prefers -0 and max prefers +0.
                break :blk @bitCast(if (index == 4) a | b else a & b);
            }
            break :blk if (index == 4) @min(left, right) else @max(left, right);
        },
        else => blk: {
            const a: Bits = @bitCast(left);
            const b: Bits = @bitCast(right);
            break :blk @bitCast((a & ~signBit(T)) | (b & signBit(T)));
        },
    };
}

/// Truncates toward zero, or returns null for NaN or a result out of range,
/// which Wasm's trapping truncations reject.
fn truncToInt(comptime I: type, value: anytype) ?I {
    const wide: f64 = value;
    if (std.math.isNan(wide)) return null;
    const truncated = @trunc(wide);
    const bits = @bitSizeOf(I);
    const signed = @typeInfo(I).int.signedness == .signed;
    const upper: f64 = if (signed) std.math.ldexp(@as(f64, 1), bits - 1) else std.math.ldexp(@as(f64, 1), bits);
    const lower: f64 = if (signed) -upper else 0;
    if (truncated < lower or truncated >= upper) return null;
    return @intFromFloat(truncated);
}

/// Truncates toward zero, saturating at the integer range and mapping NaN to 0.
fn truncSat(comptime I: type, value: anytype) I {
    const wide: f64 = value;
    if (std.math.isNan(wide)) return 0;
    return truncToInt(I, wide) orelse if (wide < 0) std.math.minInt(I) else std.math.maxInt(I);
}

/// Returns the lane index of a SIMD lane instruction, or an error when it is
/// out of range for `lanes`.
fn simdLane(instruction: Instruction, lanes: u32) Error!u7 {
    if (instruction.immediate2 >= lanes) return Error.InvalidIndex;
    return @intCast(instruction.immediate2);
}

fn replaceLane(value: u128, shift: u7, comptime bits: u8, lane: anytype) u128 {
    const Lane = std.meta.Int(.unsigned, bits);
    const mask = @as(u128, std.math.maxInt(Lane)) << shift;
    return (value & ~mask) | (@as(u128, @as(Lane, @truncate(lane))) << shift);
}

fn splatByte(byte: u8) u128 {
    var result: u128 = 0;
    for (0..16) |lane| result |= @as(u128, byte) << @as(u7, @intCast(lane * 8));
    return result;
}

fn splatWord(word: u32) u128 {
    var result: u128 = 0;
    for (0..4) |lane| result |= @as(u128, word) << @as(u7, @intCast(lane * 32));
    return result;
}

fn i8x16Binary(left: u128, right: u128, subopcode: u32) u128 {
    var result: u128 = 0;
    for (0..16) |lane| {
        const shift: u7 = @intCast(lane * 8);
        const a: u8 = @truncate(left >> shift);
        const b: u8 = @truncate(right >> shift);
        const byte: u8 = switch (subopcode) {
            35 => if (a == b) 255 else 0,
            36 => if (a != b) 255 else 0,
            38 => if (a < b) 255 else 0,
            42 => if (a <= b) 255 else 0,
            40 => if (a > b) 255 else 0,
            44 => if (a >= b) 255 else 0,
            110 => a +% b,
            113 => a -% b,
            119 => @min(a, b),
            121 => @max(a, b),
            else => unreachable,
        };
        result |= @as(u128, byte) << shift;
    }
    return result;
}

pub fn i8x16Add(left: u128, right: u128) u128 {
    return i8x16Binary(left, right, 110);
}

fn signExtend8To32(value: u32) u32 {
    const narrowed: i8 = @bitCast(@as(u8, @truncate(value)));
    return @bitCast(@as(i32, narrowed));
}

fn signExtend16To32(value: u32) u32 {
    const narrowed: i16 = @bitCast(@as(u16, @truncate(value)));
    return @bitCast(@as(i32, narrowed));
}

fn signExtend8To64(value: u64) u64 {
    const narrowed: i8 = @bitCast(@as(u8, @truncate(value)));
    return @bitCast(@as(i64, narrowed));
}

fn signExtend16To64(value: u64) u64 {
    const narrowed: i16 = @bitCast(@as(u16, @truncate(value)));
    return @bitCast(@as(i64, narrowed));
}

fn signExtend32To64(value: u64) u64 {
    const narrowed: i32 = @bitCast(@as(u32, @truncate(value)));
    return @bitCast(@as(i64, narrowed));
}

fn valueType(byte: u8) Error!ValType {
    return switch (byte) {
        0x7f => .i32,
        0x7e => .i64,
        0x7d => .f32,
        0x7c => .f64,
        0x7b => .v128,
        else => Error.UnsupportedFeature,
    };
}

pub fn simdSubopcode(instruction: Instruction) u32 {
    return @truncate(instruction.immediate);
}

pub fn simdImmediate(instruction: Instruction) u32 {
    return @truncate(instruction.immediate >> 32);
}

pub fn indirectTypeIndex(instruction: Instruction) u32 {
    return @truncate(instruction.immediate);
}

pub fn indirectTableIndex(instruction: Instruction) u32 {
    return @truncate(instruction.immediate >> 32);
}

fn isCallInstruction(op: u8) bool {
    return op == 0x10 or op == 0x11;
}

fn blockArity(reader: *Reader) Error!u1 {
    return switch (try reader.byte()) {
        0x40 => 0,
        0x7f, 0x7e, 0x7d, 0x7c, 0x7b => 1,
        else => Error.UnsupportedFeature,
    };
}

fn readFixedU32(reader: *Reader) Error!u32 {
    const bytes = try reader.bytes(4);
    return std.mem.readInt(u32, bytes[0..4], .little);
}

fn readFixedU64(reader: *Reader) Error!u64 {
    const bytes = try reader.bytes(8);
    return std.mem.readInt(u64, bytes[0..8], .little);
}

fn readFixedU128(reader: *Reader) Error!u128 {
    const bytes = try reader.bytes(16);
    return std.mem.readInt(u128, bytes[0..16], .little);
}

pub fn opcodeName(op: u8) []const u8 {
    return switch (op) {
        0x00 => "unreachable",
        0x01 => "nop",
        0x02 => "block",
        0x03 => "loop",
        0x04 => "if",
        0x05 => "else",
        0x0b => "end",
        0x0c => "br",
        0x0d => "br_if",
        0x0e => "br_table",
        0x0f => "return",
        0x10 => "call",
        0x11 => "call_indirect",
        0x1a => "drop",
        0x1b => "select",
        0x20 => "local.get",
        0x21 => "local.set",
        0x22 => "local.tee",
        0x23 => "global.get",
        0x24 => "global.set",
        0x28 => "i32.load",
        0x29 => "i64.load",
        0x2a => "f32.load",
        0x2b => "f64.load",
        0x2c => "i32.load8_s",
        0x2d => "i32.load8_u",
        0x2e => "i32.load16_s",
        0x2f => "i32.load16_u",
        0x30 => "i64.load8_s",
        0x31 => "i64.load8_u",
        0x32 => "i64.load16_s",
        0x33 => "i64.load16_u",
        0x34 => "i64.load32_s",
        0x35 => "i64.load32_u",
        0x36 => "i32.store",
        0x37 => "i64.store",
        0x38 => "f32.store",
        0x39 => "f64.store",
        0x3a => "i32.store8",
        0x3b => "i32.store16",
        0x3c => "i64.store8",
        0x3d => "i64.store16",
        0x3e => "i64.store32",
        0x3f => "memory.size",
        0x41 => "i32.const",
        0x42 => "i64.const",
        0x43 => "f32.const",
        0x44 => "f64.const",
        0x45 => "i32.eqz",
        0x46 => "i32.eq",
        0x47 => "i32.ne",
        0x48 => "i32.lt_s",
        0x49 => "i32.lt_u",
        0x4a => "i32.gt_s",
        0x4b => "i32.gt_u",
        0x4c => "i32.le_s",
        0x4d => "i32.le_u",
        0x4e => "i32.ge_s",
        0x4f => "i32.ge_u",
        0x50 => "i64.eqz",
        0x51 => "i64.eq",
        0x52 => "i64.ne",
        0x53 => "i64.lt_s",
        0x54 => "i64.lt_u",
        0x55 => "i64.gt_s",
        0x56 => "i64.gt_u",
        0x57 => "i64.le_s",
        0x58 => "i64.le_u",
        0x59 => "i64.ge_s",
        0x5a => "i64.ge_u",
        0x5b => "f32.eq",
        0x5c => "f32.ne",
        0x5d => "f32.lt",
        0x5e => "f32.gt",
        0x5f => "f32.le",
        0x60 => "f32.ge",
        0x61 => "f64.eq",
        0x62 => "f64.ne",
        0x63 => "f64.lt",
        0x64 => "f64.gt",
        0x65 => "f64.le",
        0x66 => "f64.ge",
        0x67 => "i32.clz",
        0x68 => "i32.ctz",
        0x69 => "i32.popcnt",
        0x6a => "i32.add",
        0x6b => "i32.sub",
        0x6c => "i32.mul",
        0x6d => "i32.div_s",
        0x6e => "i32.div_u",
        0x6f => "i32.rem_s",
        0x70 => "i32.rem_u",
        0x71 => "i32.and",
        0x72 => "i32.or",
        0x73 => "i32.xor",
        0x74 => "i32.shl",
        0x75 => "i32.shr_s",
        0x76 => "i32.shr_u",
        0x77 => "i32.rotl",
        0x78 => "i32.rotr",
        0x79 => "i64.clz",
        0x7a => "i64.ctz",
        0x7b => "i64.popcnt",
        0x7c => "i64.add",
        0x7d => "i64.sub",
        0x7e => "i64.mul",
        0x7f => "i64.div_s",
        0x80 => "i64.div_u",
        0x81 => "i64.rem_s",
        0x82 => "i64.rem_u",
        0x83 => "i64.and",
        0x84 => "i64.or",
        0x85 => "i64.xor",
        0x86 => "i64.shl",
        0x87 => "i64.shr_s",
        0x88 => "i64.shr_u",
        0x89 => "i64.rotl",
        0x8a => "i64.rotr",
        0x8b => "f32.abs",
        0x8c => "f32.neg",
        0x8d => "f32.ceil",
        0x8e => "f32.floor",
        0x8f => "f32.trunc",
        0x90 => "f32.nearest",
        0x91 => "f32.sqrt",
        0x92 => "f32.add",
        0x93 => "f32.sub",
        0x94 => "f32.mul",
        0x95 => "f32.div",
        0x96 => "f32.min",
        0x97 => "f32.max",
        0x98 => "f32.copysign",
        0x99 => "f64.abs",
        0x9a => "f64.neg",
        0x9b => "f64.ceil",
        0x9c => "f64.floor",
        0x9d => "f64.trunc",
        0x9e => "f64.nearest",
        0x9f => "f64.sqrt",
        0xa0 => "f64.add",
        0xa1 => "f64.sub",
        0xa2 => "f64.mul",
        0xa3 => "f64.div",
        0xa4 => "f64.min",
        0xa5 => "f64.max",
        0xa6 => "f64.copysign",
        0xa7 => "i32.wrap_i64",
        0xa8 => "i32.trunc_f32_s",
        0xa9 => "i32.trunc_f32_u",
        0xaa => "i32.trunc_f64_s",
        0xab => "i32.trunc_f64_u",
        0xac => "i64.extend_i32_s",
        0xad => "i64.extend_i32_u",
        0xae => "i64.trunc_f32_s",
        0xaf => "i64.trunc_f32_u",
        0xb0 => "i64.trunc_f64_s",
        0xb1 => "i64.trunc_f64_u",
        0xb2 => "f32.convert_i32_s",
        0xb3 => "f32.convert_i32_u",
        0xb4 => "f32.convert_i64_s",
        0xb5 => "f32.convert_i64_u",
        0xb6 => "f32.demote_f64",
        0xb7 => "f64.convert_i32_s",
        0xb8 => "f64.convert_i32_u",
        0xb9 => "f64.convert_i64_s",
        0xba => "f64.convert_i64_u",
        0xbb => "f64.promote_f32",
        0xbc => "i32.reinterpret_f32",
        0xbd => "i64.reinterpret_f64",
        0xbe => "f32.reinterpret_i32",
        0xbf => "f64.reinterpret_i64",
        0xc0 => "i32.extend8_s",
        0xc1 => "i32.extend16_s",
        0xc2 => "i64.extend8_s",
        0xc3 => "i64.extend16_s",
        0xc4 => "i64.extend32_s",
        else => "unsupported",
    };
}

pub fn instructionName(instruction: Instruction) []const u8 {
    if (instruction.op == 0xfc) return switch (instruction.immediate) {
        0 => "i32.trunc_sat_f32_s",
        1 => "i32.trunc_sat_f32_u",
        2 => "i32.trunc_sat_f64_s",
        3 => "i32.trunc_sat_f64_u",
        4 => "i64.trunc_sat_f32_s",
        5 => "i64.trunc_sat_f32_u",
        6 => "i64.trunc_sat_f64_s",
        7 => "i64.trunc_sat_f64_u",
        10 => "memory.copy",
        11 => "memory.fill",
        else => "unsupported",
    };
    if (instruction.op == 0xfd) return switch (simdSubopcode(instruction)) {
        0 => "v128.load",
        11 => "v128.store",
        12 => "v128.const",
        13 => "i8x16.shuffle",
        14 => "i8x16.swizzle",
        7 => "v128.load8_splat",
        15 => "i8x16.splat",
        16 => "i16x8.splat",
        17 => "i32x4.splat",
        21 => "i8x16.extract_lane_s",
        22 => "i8x16.extract_lane_u",
        23 => "i8x16.replace_lane",
        25 => "i16x8.extract_lane_u",
        28 => "i32x4.replace_lane",
        31 => "f32x4.extract_lane",
        35 => "i8x16.eq",
        36 => "i8x16.ne",
        38 => "i8x16.lt_u",
        42 => "i8x16.le_u",
        40 => "i8x16.gt_u",
        44 => "i8x16.ge_u",
        77 => "v128.not",
        78 => "v128.and",
        79 => "v128.andnot",
        80 => "v128.or",
        81 => "v128.xor",
        82 => "v128.bitselect",
        83 => "v128.any_true",
        84 => "v128.load8_lane",
        88 => "v128.store8_lane",
        93 => "v128.load64_zero",
        99 => "i8x16.all_true",
        100 => "i8x16.bitmask",
        110 => "i8x16.add",
        113 => "i8x16.sub",
        119 => "i8x16.min_u",
        121 => "i8x16.max_u",
        135 => "i16x8.extend_low_i8x16_s",
        141 => "i16x8.shr_u",
        151 => "i16x8.min_u",
        171 => "i32x4.shl",
        173 => "i32x4.shr_u",
        228 => "f32x4.add",
        229 => "f32x4.sub",
        230 => "f32x4.mul",
        else => "simd.unsupported",
    };
    return opcodeName(instruction.op);
}

pub fn trapName(trap: Trap) []const u8 {
    return switch (trap) {
        .none => "none",
        .explicit_unreachable => "unreachable",
        .out_of_bounds_memory => "out-of-bounds memory",
        .out_of_bounds_table => "out-of-bounds table access",
        .uninitialized_element => "uninitialized table element",
        .indirect_call_type_mismatch => "indirect call type mismatch",
        .divide_by_zero => "integer divide by zero",
        .integer_overflow => "integer overflow",
        .invalid_control => "invalid control flow",
        .unsupported_instruction => "unsupported instruction",
        .host => "host call trapped",
    };
}

test "operand stack retains every numeric value type" {
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = undefined;
    machine.stack_count = 0;

    try machine.push(1, .i32);
    try machine.push(2, .i64);
    try machine.push(3, .f32);
    try machine.push(4, .f64);
    try machine.push(5, .v128);

    try std.testing.expectEqualSlices(
        ValType,
        &.{ .i32, .i64, .f32, .f64, .v128 },
        machine.stack_types[0..machine.stack_count],
    );
}

test "i8x16 shuffle selects bytes from both vectors" {
    const left = std.mem.readInt(u128, &[_]u8{
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
    }, .little);
    const right = std.mem.readInt(u128, &[_]u8{
        16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
    }, .little);
    const result = try i8x16Shuffle(left, right, &[_]u8{
        31, 0, 16, 15, 30, 1, 17, 14, 29, 2, 18, 13, 28, 3, 19, 12,
    });
    var bytes: [16]u8 = undefined;
    std.mem.writeInt(u128, &bytes, result, .little);
    try std.testing.expectEqualSlices(u8, &.{
        31, 0, 16, 15, 30, 1, 17, 14, 29, 2, 18, 13, 28, 3, 19, 12,
    }, &bytes);
}

test "i8x16 add wraps each byte independently" {
    const left = std.mem.readInt(u128, &[_]u8{
        255, 1, 128, 64, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120,
    }, .little);
    const right = std.mem.readInt(u128, &[_]u8{
        2, 3, 128, 192, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
    }, .little);
    var bytes: [16]u8 = undefined;
    std.mem.writeInt(u128, &bytes, i8x16Add(left, right), .little);
    try std.testing.expectEqualSlices(u8, &.{
        1, 4, 0, 0, 11, 22, 33, 44, 55, 66, 77, 88, 99, 110, 121, 132,
    }, &bytes);
}

test "memory restart clears written pages and resets page activity" {
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = undefined;
    machine.memory_size = 2 * WASM_PAGE_BYTES;
    machine.memory_pages = 2;
    machine.memory_initialized = false;
    machine.data_segment_count = 0;
    machine.target_input = &.{};
    machine.target_input_ptr = 0;
    machine.counters = .{};
    machine.memory[7] = 0xaa;
    machine.memory[WASM_PAGE_BYTES + 7] = 0xbb;

    machine.resetMemory();
    try std.testing.expectEqual(@as(u8, 0), machine.memory[7]);
    try std.testing.expectEqual(@as(u8, 0), machine.memory[WASM_PAGE_BYTES + 7]);

    machine.memory[7] = 0xcc;
    machine.markMemoryWritten(7, 1);
    machine.memory[WASM_PAGE_BYTES + 7] = 0xdd;
    Machine.markMemoryPages(&machine.memory_pages_read, WASM_PAGE_BYTES + 7, 1);
    try std.testing.expectEqual(MemoryPageActivity.written, machine.memoryPageActivity(0));
    try std.testing.expectEqual(MemoryPageActivity.read, machine.memoryPageActivity(1));
    try std.testing.expectEqual(MemoryByteProvenance.written, machine.memoryByteProvenance(7));

    machine.resetMemory();
    try std.testing.expectEqual(@as(u8, 0), machine.memory[7]);
    try std.testing.expectEqual(@as(u8, 0xdd), machine.memory[WASM_PAGE_BYTES + 7]);
    try std.testing.expectEqual(MemoryPageActivity.untouched, machine.memoryPageActivity(0));
    try std.testing.expectEqual(MemoryPageActivity.untouched, machine.memoryPageActivity(1));
    try std.testing.expectEqual(MemoryByteProvenance.untouched, machine.memoryByteProvenance(7));
}

test "memory page activity records ranges that cross page boundaries" {
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = undefined;
    machine.memory_size = 2 * WASM_PAGE_BYTES;
    machine.memory_pages = 2;
    machine.memory_initialized = false;
    machine.data_segment_count = 0;
    machine.target_input = &.{};
    machine.target_input_ptr = 0;
    machine.counters = .{};
    machine.resetMemory();

    const start = WASM_PAGE_BYTES - 1;
    Machine.markMemoryPages(&machine.memory_pages_read, start, 2);
    machine.markMemoryWritten(start, 2);

    try std.testing.expectEqual(MemoryPageActivity.read_written, machine.memoryPageActivity(0));
    try std.testing.expectEqual(MemoryPageActivity.read_written, machine.memoryPageActivity(1));
    try std.testing.expectEqual(MemoryPageActivity.untouched, machine.memoryPageActivity(2));
}

test "first memory write records instructions executed before it" {
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = undefined;
    machine.memory_size = WASM_PAGE_BYTES;
    machine.memory_pages = 1;
    machine.memory_initialized = false;
    machine.data_segment_count = 0;
    machine.target_input = &.{};
    machine.target_input_ptr = 0;
    machine.counters = .{};
    machine.resetMemory();

    machine.counters.instructions = 5;
    machine.markMemoryWritten(0, 0);
    try std.testing.expectEqual(@as(?u64, null), machine.counters.first_memory_write_instruction);

    machine.markMemoryWritten(0, 4);
    try std.testing.expectEqual(@as(?u64, 4), machine.counters.first_memory_write_instruction);

    machine.counters.instructions = 9;
    machine.markMemoryWritten(8, 4);
    try std.testing.expectEqual(@as(?u64, 4), machine.counters.first_memory_write_instruction);
}

test "memory page read and write counters split ranges at page boundaries" {
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = undefined;
    machine.memory_size = 3 * WASM_PAGE_BYTES;
    machine.memory_pages = 3;
    machine.memory_initialized = false;
    machine.data_segment_count = 0;
    machine.target_input = &.{};
    machine.target_input_ptr = 0;
    machine.counters = .{};
    machine.resetMemory();

    machine.markMemoryWritten(WASM_PAGE_BYTES - 4, 12);
    machine.markMemoryWritten(WASM_PAGE_BYTES, 4);

    try std.testing.expectEqual(@as(u64, 1), machine.memory_page_writes[0]);
    try std.testing.expectEqual(@as(u64, 4), machine.memory_page_bytes_written[0]);
    try std.testing.expectEqual(@as(usize, 4), machine.memoryPageDistinctBytesWritten(0));
    try std.testing.expectEqual(@as(u64, 2), machine.memory_page_writes[1]);
    try std.testing.expectEqual(@as(u64, 12), machine.memory_page_bytes_written[1]);
    try std.testing.expectEqual(@as(usize, 8), machine.memoryPageDistinctBytesWritten(1));
    try std.testing.expectEqual(@as(u64, 0), machine.memory_page_writes[2]);
    try std.testing.expectEqual(@as(usize, 0), machine.memoryPageDistinctBytesWritten(2));

    machine.markMemoryRead(2 * WASM_PAGE_BYTES - 2, 8);
    machine.markMemoryRead(2 * WASM_PAGE_BYTES, 0);
    try std.testing.expectEqual(@as(u64, 0), machine.memory_page_reads[0]);
    try std.testing.expectEqual(@as(u64, 1), machine.memory_page_reads[1]);
    try std.testing.expectEqual(@as(u64, 2), machine.memory_page_bytes_read[1]);
    try std.testing.expectEqual(@as(u64, 1), machine.memory_page_reads[2]);
    try std.testing.expectEqual(@as(u64, 6), machine.memory_page_bytes_read[2]);
    try std.testing.expectEqual(MemoryPageActivity.read, machine.memoryPageActivity(2));

    machine.memory_initialized = true;
    machine.resetMemory();
    try std.testing.expectEqual(@as(u64, 0), machine.memory_page_bytes_read[2]);
    try std.testing.expectEqual(@as(u64, 0), machine.memory_page_bytes_written[1]);
    try std.testing.expectEqual(@as(usize, 0), machine.memoryPageDistinctBytesWritten(1));
}

test "function imports pause for the host and resume with its result" {
    // (import "qip" "add" (func (param i32 i64) (result i32)))
    // (import "qip" "note" (func (param i32)))
    // (memory 1)
    // (func (export "run") (result i32)
    //   (call $note (i32.const 7))
    //   (i32.add (call $add (i32.const 2) (i64.const 40)) (i32.const 1)))
    const module = [_]u8{
        0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x01, 0x0f, 0x03, 0x60, 0x02, 0x7f, 0x7e, 0x01,
        0x7f, 0x60, 0x01, 0x7f, 0x00, 0x60, 0x00, 0x01, 0x7f, 0x02, 0x16, 0x02, 0x03, 0x71, 0x69, 0x70,
        0x03, 0x61, 0x64, 0x64, 0x00, 0x00, 0x03, 0x71, 0x69, 0x70, 0x04, 0x6e, 0x6f, 0x74, 0x65, 0x00,
        0x01, 0x03, 0x02, 0x01, 0x02, 0x05, 0x03, 0x01, 0x00, 0x01, 0x07, 0x07, 0x01, 0x03, 0x72, 0x75,
        0x6e, 0x00, 0x02, 0x0a, 0x11, 0x01, 0x0f, 0x00, 0x41, 0x07, 0x10, 0x01, 0x41, 0x02, 0x42, 0x28,
        0x10, 0x00, 0x41, 0x01, 0x6a, 0x0b,
    };
    const machine = try std.testing.allocator.create(Machine);
    defer std.testing.allocator.destroy(machine);
    machine.* = .{};

    try std.testing.expectError(Error.UnsupportedFeature, machine.load(&module));
    try machine.loadWithOptions(&module, &.{}, .{ .function_imports = true, .render = false });
    try std.testing.expectEqual(Status.empty, machine.status);
    try std.testing.expectEqual(@as(usize, 2), machine.import_count);
    try std.testing.expectEqualStrings("note", machine.importName(1).?.name);

    try machine.beginExport("run", &.{});
    machine.continueFor(100);
    try std.testing.expectEqual(Status.awaiting_host, machine.status);
    try std.testing.expectEqual(@as(u32, 1), machine.host_call.function_index);
    try std.testing.expectEqualSlices(Value, &.{7}, machine.host_call.args());
    try std.testing.expectError(Error.InvalidFunctionSignature, machine.resumeHostCall(0));
    try machine.resumeHostCall(null);

    machine.continueFor(100);
    try std.testing.expectEqual(Status.awaiting_host, machine.status);
    try std.testing.expectEqual(@as(u32, 0), machine.host_call.function_index);
    try std.testing.expectEqualSlices(Value, &.{ 2, 40 }, machine.host_call.args());
    try machine.resumeHostCall(machine.host_call.args()[0] + machine.host_call.args()[1]);

    machine.continueFor(100);
    try std.testing.expectEqual(Status.halted, machine.status);
    try std.testing.expectEqual(@as(u64, 43), machine.result);

    try machine.beginExport("run", &.{});
    machine.continueFor(100);
    machine.trapHostCall();
    try std.testing.expectEqual(Status.trapped, machine.status);
    try std.testing.expectEqual(Trap.host, machine.trap);
}

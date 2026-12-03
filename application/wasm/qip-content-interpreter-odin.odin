// Fast bounded QIP Content component & pipeline interpreter written in Odin.
//
// Drop-in counterpart to `qip-content-interpreter.wasm` with multi-component
// recipe/pipeline support: accepts `multipart/form-data` with optional `input`
// and either:
// - Single-component mode: one `component` part and optional `uniforms[<key>]`
//   parts (in any order).
// - Indexed pipeline mode: `components[0]`, `components[1]`, ... in strict
//   ascending contiguous order (1..32 steps) and optional `uniforms[<n>][<key>]`
//   parts targeting an existing component index `<n>`.
// Also accepts the outer `instruction_budget` uniform, enforces the QIP Content
// and Recipe contracts, and returns the final target's raw output bytes as
// `application/octet-stream`.
//
// Designed for execution speed rather than step debugging:
// - Decodes functions lazily into compact 8-byte `{op_aux, imm}` instructions
//   with pre-scaled local offsets, direct target PC pointers, and peephole-fused
//   superinstructions.
// - Eliminates block/loop/end/nop and the runtime control stack completely by
//   computing static stack unwinds and jump targets during decode.
// - Uses a unified byte-pointer-addressed scalar value/locals stack (`u64`)
//   with a fixed-offset parallel high-word array touched only by `v128` ops,
//   giving zero-copy in-place call frames and native 32-bit `i32` stack ops.
// - Keeps cold paths (`exec_float`, `exec_simd`, `exec_trunc_sat`, bulk memory,
//   `decode_function`, `run_pipeline`) out of line via `#force_no_inline` so
//   the hot dispatch loop stays small, register-resident, and fast to compile
//   in wazero and V8, with zero slowdown for the single-component path.
// - Shares the single 192 MiB target memory across all pipeline steps: moves
//   each step's output directly into the next step's input buffer in place,
//   clears only dirty 64 KiB pages outside that range, and applies the next
//   step's data segments, keeping peak memory identical to single-component runs.
package qip_content_interpreter_odin

import "base:intrinsics"
import "core:math"

// ---------------------------------------------------------------------------
// Limits & ABI constants (exact parity with qip-content-interpreter.zig)

MAX_MODULE_BYTES        :: 4 * 1024 * 1024
MAX_TARGET_INPUT_BYTES  :: 8 * 1024 * 1024
MULTIPART_OVERHEAD_CAP  :: 32 * 1024
INPUT_CAP               :: MAX_MODULE_BYTES + MAX_TARGET_INPUT_BYTES + MULTIPART_OVERHEAD_CAP
MAX_TARGET_MEMORY_BYTES :: 192 * 1024 * 1024
WASM_PAGE_BYTES         :: 65536
MAX_TARGET_MEMORY_PAGES :: MAX_TARGET_MEMORY_BYTES / WASM_PAGE_BYTES

DEFAULT_INSTRUCTION_BUDGET :: 1_000_000
MAX_INSTRUCTION_BUDGET     :: 100_000_000
MAX_TARGET_UNIFORMS        :: 64
MAX_PIPELINE_STEPS         :: 32
MAX_CONTENT_TYPE_LEN       :: 256
MAX_CONTENT_TYPE_PARAMS    :: 16

MAX_TYPES            :: 2048
MAX_TYPE_PARAMS      :: 32768
MAX_FUNCTIONS        :: 4096
MAX_TABLE_ENTRIES    :: 4096
MAX_GLOBALS          :: 2048
MAX_EXPORTS          :: 1024
MAX_ELEMENT_SEGMENTS :: 512
MAX_DATA_SEGMENTS    :: 512
MAX_CODE             :: 131072
MAX_CONST64          :: 32768
MAX_BR_TABLE_ENTRIES :: 65536
MAX_STACK            :: 32768
MAX_LOCALS           :: 32768
MAX_FRAMES           :: 256
MAX_CONTROLS         :: 4096
MAX_FUNC_PARAMS      :: 64

STACK_HI_OFFSET :: (MAX_STACK + 1) * 8 // constant offset from stacks.lo[i] to stacks.hi[i]

NO_PC       :: max(u32)
NO_INDEX    :: max(u32)
NO_FUNCTION :: max(u32)

// ---------------------------------------------------------------------------
// Static buffers

TYPE_PREFIX_STR  :: "multipart/form-data;boundary=uuid-"
DEFAULT_UUID_STR :: "00000000-0000-0000-0000-000000000000"
INPUT_CT_LEN     :: len(TYPE_PREFIX_STR) + len(DEFAULT_UUID_STR) // 70
OUTPUT_CT_STR    :: "application/octet-stream"

// Mutable so the host can rewrite the boundary UUID between renders.
input_content_type := [INPUT_CT_LEN]u8{
	'm', 'u', 'l', 't', 'i', 'p', 'a', 'r', 't', '/', 'f', 'o', 'r', 'm', '-', 'd',
	'a', 't', 'a', ';', 'b', 'o', 'u', 'n', 'd', 'a', 'r', 'y', '=', 'u', 'u', 'i',
	'd', '-', '0', '0', '0', '0', '0', '0', '0', '0', '-', '0', '0', '0', '0', '-',
	'0', '0', '0', '0', '-', '0', '0', '0', '0', '-', '0', '0', '0', '0', '0', '0',
	'0', '0', '0', '0', '0', '0',
}
output_content_type := [len(OUTPUT_CT_STR)]u8{
	'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/',
	'o', 'c', 't', 'e', 't', '-', 's', 't', 'r', 'e', 'a', 'm',
}

instruction_budget: u32 = DEFAULT_INSTRUCTION_BUDGET

input_buf:  [INPUT_CAP]u8
target_mem: [MAX_TARGET_MEMORY_BYTES]u8

// Dirty-page tracking for reused instances. Fresh Wasm memory starts zeroed.
ever_used:      bool = false
prev_mem_pages: u32  = 0
dirty_pages:    [MAX_TARGET_MEMORY_PAGES]u8

// ---------------------------------------------------------------------------
// Interpreter data structures

ValType :: enum u8 {
	I32  = 0x7f,
	I64  = 0x7e,
	F32  = 0x7d,
	F64  = 0x7c,
	V128 = 0x7b,
}

FuncType :: struct {
	param_offset: u32,
	params:       u16,
	results:      u8,
	result_type:  ValType,
}

FuncInfo :: struct {
	type_index:      u32,
	body_offset:     u32,
	body_length:     u32,
	first_pc_ptr:    uintptr, // 0 when not yet decoded
	param_bytes:     u32,
	local_bytes:     u32,
	max_stack_bytes: u32,
	result_mode:     u8, // 0=void, 1=scalar, 2=v128
	has_v128_locals: bool,
}

GlobalMeta :: struct {
	val_type: ValType,
	mutable:  bool,
}

ExportInfo :: struct {
	name_offset: u32,
	name_length: u32,
	kind:        u8,
	index:       u32,
}

DataSegment :: struct {
	offset:       u32,
	bytes_offset: u32,
	bytes_length: u32,
}

CallFrame :: struct {
	prev_fp:   uintptr,
	return_pc: uintptr,
}

// 8-byte decoded instruction:
//   op_aux = u32(op) | (aux << 8)
//   imm    = u32 primary immediate (loaded lazily only by ops that need it)
Inst :: struct {
	op_aux: u32,
	imm:    u32,
}

Op :: enum u8 {
	TRAP = 0,
	CHARGE,

	// Control
	BR,
	BR_UNWIND,         // aux: low12=drop, high12=cost; imm=target_pc_ptr
	BR_UNWIND_1,       // scalar result
	BR_UNWIND_V128,    // v128 result
	BR_IF,             // aux=cost, imm=target_pc_ptr
	BR_IF_EQZ,         // fused i32.eqz + br_if (drop==0)
	BR_IF_UNWIND,
	BR_IF_UNWIND_1,
	BR_IF_UNWIND_V128,
	IF_FALSE,          // aux=cost, imm=target_pc_ptr
	BR_TABLE,          // aux=target_count, imm=table_offset
	RETURN_VOID,       // aux=cost
	RETURN_SCALAR,     // aux=cost
	RETURN_V128,       // aux=cost
	CALL,              // aux=cost, imm=func_idx
	CALL_INDIRECT,     // aux=cost, imm=type_idx

	// Parametric & variables
	DROP,
	SELECT,
	SELECT_V128,
	LOCAL_GET,         // imm = local_idx * 8
	LOCAL_GET2,        // aux = li1 * 8, imm = li2 * 8
	LOCAL_GET_V128,    // imm = local_idx * 8
	LOCAL_SET,         // imm = local_idx * 8
	LOCAL_SET_V128,    // imm = local_idx * 8
	LOCAL_TEE,         // imm = local_idx * 8
	LOCAL_TEE_V128,    // imm = local_idx * 8
	GLOBAL_GET,        // imm = &globals_lo[gi]
	GLOBAL_GET_V128,   // imm = gi
	GLOBAL_SET,        // imm = &globals_lo[gi]
	GLOBAL_SET_V128,   // imm = gi

	// Constants
	I32_CONST,         // imm = u32
	I64_CONST,         // imm = &const64_pool[ci]

	// Fused superinstructions
	LOCAL_GET_I32_CONST,      // aux = li * 8, imm = const32
	LOCAL_GET_I32_ADD_IMM,    // aux = li * 8, imm = const32
	LOCAL_GET_I32_AND_IMM,    // aux = li * 8, imm = const32
	LOCAL_GET_I32_ROTL_IMM,   // aux = li * 8, imm = const32 & 31
	LOCAL_GET_I32_SHR_U_IMM,  // aux = li * 8, imm = const32 & 31
	LOCAL_GET_I32_LOAD,       // aux = li * 8, imm = mem_offset
	LOCAL_GET_I32_LOAD8_U,    // aux = li * 8, imm = mem_offset
	I32_ADD_IMM,              // imm = const32
	I32_SUB_IMM,              // imm = const32
	I32_AND_IMM,              // imm = const32
	I32_SHL_IMM,              // imm = const32 & 31
	I32_SHR_U_IMM,            // imm = const32 & 31
	I32_ROTL_IMM,             // imm = const32 & 31
	I32_ROTR_IMM,             // imm = const32 & 31
	I32_ADD_LOCAL,            // imm = li * 8
	I32_XOR_LOCAL,            // imm = li * 8
	I32_AND_LOCAL,            // imm = li * 8
	I32_OR_LOCAL,             // imm = li * 8

	// Memory loads
	I32_LOAD,
	I64_LOAD,
	I32_LOAD8_S,
	I32_LOAD8_U,
	I32_LOAD16_S,
	I32_LOAD16_U,
	I64_LOAD8_S,
	I64_LOAD8_U,
	I64_LOAD16_S,
	I64_LOAD16_U,
	I64_LOAD32_S,
	I64_LOAD32_U,

	// Memory stores
	I32_STORE,
	I64_STORE,
	I32_STORE8,
	I32_STORE16,
	I64_STORE8,
	I64_STORE16,
	I64_STORE32,

	MEMORY_SIZE,
	MEMORY_COPY,
	MEMORY_FILL,

	// i32 comparisons
	I32_EQZ,
	I32_EQ,
	I32_NE,
	I32_LT_S,
	I32_LT_U,
	I32_GT_S,
	I32_GT_U,
	I32_LE_S,
	I32_LE_U,
	I32_GE_S,
	I32_GE_U,

	// i64 comparisons
	I64_EQZ,
	I64_EQ,
	I64_NE,
	I64_LT_S,
	I64_LT_U,
	I64_GT_S,
	I64_GT_U,
	I64_LE_S,
	I64_LE_U,
	I64_GE_S,
	I64_GE_U,

	// i32 arithmetic
	I32_CLZ,
	I32_CTZ,
	I32_POPCNT,
	I32_ADD,
	I32_SUB,
	I32_MUL,
	I32_DIV_S,
	I32_DIV_U,
	I32_REM_S,
	I32_REM_U,
	I32_AND,
	I32_OR,
	I32_XOR,
	I32_SHL,
	I32_SHR_S,
	I32_SHR_U,
	I32_ROTL,
	I32_ROTR,

	// i64 arithmetic
	I64_CLZ,
	I64_CTZ,
	I64_POPCNT,
	I64_ADD,
	I64_SUB,
	I64_MUL,
	I64_DIV_S,
	I64_DIV_U,
	I64_REM_S,
	I64_REM_U,
	I64_AND,
	I64_OR,
	I64_XOR,
	I64_SHL,
	I64_SHR_S,
	I64_SHR_U,
	I64_ROTL,
	I64_ROTR,

	// Integer conversions
	I32_WRAP_I64,
	I64_EXTEND_I32_S,
	I64_EXTEND_I32_U,
	I32_EXTEND8_S,
	I32_EXTEND16_S,
	I64_EXTEND8_S,
	I64_EXTEND16_S,
	I64_EXTEND32_S,

	// Out-of-line cold groups
	FLOAT_OP,
	TRUNC_SAT,
	SIMD_OP,
}

// Unified stacks struct with 1 guard slot at index 0 so `sp` (pointing to top element)
// stays >= &stacks.lo[0] even when a frame has 0 locals and empty operand stack.
Stacks :: struct {
	lo: [MAX_STACK + 1]u64,
	hi: [MAX_STACK + 1]u64,
}

// Machine state
mod_data: [^]u8
mod_len:  u32

types:            [MAX_TYPES]FuncType
type_count:       u32
type_params:      [MAX_TYPE_PARAMS]ValType
type_param_count: u32

funcs:      [MAX_FUNCTIONS]FuncInfo
func_count: u32

table_defined: bool
table_size:    u32
table_funcs:   [MAX_TABLE_ENTRIES]u32

global_count: u32
globals_lo:   [MAX_GLOBALS]u64
globals_hi:   [MAX_GLOBALS]u64
global_meta:  [MAX_GLOBALS]GlobalMeta

exports:      [MAX_EXPORTS]ExportInfo
export_count: u32

data_segments:      [MAX_DATA_SEGMENTS]DataSegment
data_segment_count: u32

mem_pages: u32
mem_size:  u32

code:       [MAX_CODE]Inst
code_count: u32

const64_pool:  [MAX_CONST64]u64
const64_count: u32

// BrTableEntry packed into u64:
//   bits  0..31 : target_pc_ptr (or next patch index while patching)
//   bits 32..47 : drop (u16, in slots)
//   bits 48..55 : mode (0=void, 1=scalar, 2=v128)
br_table_entries: [MAX_BR_TABLE_ENTRIES]u64
br_table_count:   u32

stacks: Stacks
frames: [MAX_FRAMES]CallFrame

// Single-value exit registers for run_function (avoids sret multi-return overhead in hot loop)
exec_result:     u64
exec_rem_budget: i32

// Decode scratch
DecCtrlKind :: enum u8 { Function, Block, Loop, If }

DecCtrl :: struct {
	kind:             DecCtrlKind,
	result_arity:     u8,
	result_is_v128:   bool,
	has_else:         bool,
	outer_unreach:    bool,
	start_pc_ptr:     u32,
	if_pc_idx:        u32,
	stack_height:     u32,
	code_patch_head:  u32,
	table_patch_head: u32,
}

dec_ctrls:       [MAX_CONTROLS]DecCtrl
dec_local_types: [MAX_LOCALS]ValType
dec_stack_v128:  [MAX_STACK]u8

// Cached export indices found during parse_exports
exp_memory_ok:        bool
exp_render:           u32
exp_input_ptr:        u32
exp_input_utf8_cap:   u32
exp_input_bytes_cap:  u32
exp_output_utf8_cap:  u32
exp_output_bytes_cap: u32
exp_input_ct_ptr:     u32
exp_input_ct_size:    u32
exp_output_ct_ptr:    u32
exp_output_ct_size:   u32
exp_dup_contract:     bool

// ---------------------------------------------------------------------------
// QIP Content ABI exports

@(export)
input_ptr :: proc "contextless" () -> u32 {
	return u32(uintptr(&input_buf[0]))
}

@(export)
input_bytes_cap :: proc "contextless" () -> u32 {
	return INPUT_CAP
}

@(export)
output_bytes_cap :: proc "contextless" () -> u32 {
	return MAX_TARGET_MEMORY_BYTES
}

@(export)
input_content_type_ptr :: proc "contextless" () -> u32 {
	return u32(uintptr(&input_content_type[0]))
}

@(export)
input_content_type_size :: proc "contextless" () -> u32 {
	return INPUT_CT_LEN
}

@(export)
output_content_type_ptr :: proc "contextless" () -> u32 {
	return u32(uintptr(&output_content_type[0]))
}

@(export)
output_content_type_size :: proc "contextless" () -> u32 {
	return len(OUTPUT_CT_STR)
}

@(export)
failure_modes_per_input_offset :: proc "contextless" () -> u32 {
	return 0
}

@(export)
uniform_set_instruction_budget :: proc "contextless" (value: u32) -> u32 {
	v := value
	if v < 1 { v = 1 }
	if v > MAX_INSTRUCTION_BUDGET { v = MAX_INSTRUCTION_BUDGET }
	instruction_budget = v
	return v
}

rejected :: #force_inline proc "contextless" () -> u64 {
	return u64(1) << 63
}

@(export)
render :: proc "contextless" (input_size: u32) -> u64 {
	if input_size > INPUT_CAP { intrinsics.trap() }
	budget := instruction_budget
	instruction_budget = DEFAULT_INSTRUCTION_BUDGET

	if !parse_multipart(input_buf[:input_size]) { return rejected() }

	out_ptr, out_len, ok := run_request(budget)
	if !ok { return rejected() }

	return (u64(out_ptr) << 32) | u64(out_len)
}

// ---------------------------------------------------------------------------
// Fast helpers: bytes, UTF-8, dirty pages

bytes_eql :: #force_inline proc "contextless" (a, b: []u8) -> bool {
	if len(a) != len(b) { return false }
	n := len(a)
	i := 0
	for i + 8 <= n {
		if intrinsics.unaligned_load((^u64)(&a[i])) != intrinsics.unaligned_load((^u64)(&b[i])) {
			return false
		}
		i += 8
	}
	for i < n {
		if a[i] != b[i] { return false }
		i += 1
	}
	return true
}

bytes_eql_str :: #force_inline proc "contextless" (a: []u8, b: string) -> bool {
	return bytes_eql(a, transmute([]u8)b)
}

ascii_lower :: #force_inline proc "contextless" (c: u8) -> u8 {
	if c >= 'A' && c <= 'Z' { return c + 32 }
	return c
}

eql_ignore_case :: proc "contextless" (a: []u8, lower_lit: string) -> bool {
	if len(a) != len(lower_lit) { return false }
	for i := 0; i < len(a); i += 1 {
		if ascii_lower(a[i]) != lower_lit[i] { return false }
	}
	return true
}

trim_ows :: proc "contextless" (s: []u8) -> []u8 {
	lo := 0
	hi := len(s)
	for lo < hi && (s[lo] == ' ' || s[lo] == '\t') { lo += 1 }
	for hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t') { hi -= 1 }
	return s[lo:hi]
}

utf8_validate :: proc "contextless" (data: []u8) -> bool {
	n := len(data)
	i := 0
	Vec16 :: #simd[16]u8
	for i + 16 <= n {
		v := intrinsics.unaligned_load((^Vec16)(&data[i]))
		hi := intrinsics.simd_bit_and(v, Vec16(0x80))
		if intrinsics.simd_reduce_or(hi) == 0 {
			i += 16
			continue
		}
		break
	}
	for i < n {
		for i + 8 <= n {
			w := intrinsics.unaligned_load((^u64)(&data[i]))
			if (w & 0x8080808080808080) != 0 { break }
			i += 8
		}
		if i >= n { break }
		b0 := data[i]
		if b0 < 0x80 {
			i += 1
			continue
		}
		if b0 < 0xc2 { return false }
		if b0 < 0xe0 {
			if i + 1 >= n { return false }
			if (data[i + 1] & 0xc0) != 0x80 { return false }
			i += 2
		} else if b0 < 0xf0 {
			if i + 2 >= n { return false }
			b1 := data[i + 1]
			b2 := data[i + 2]
			if (b1 & 0xc0) != 0x80 || (b2 & 0xc0) != 0x80 { return false }
			if b0 == 0xe0 && b1 < 0xa0 { return false }
			if b0 == 0xed && b1 >= 0xa0 { return false }
			i += 3
		} else if b0 <= 0xf4 {
			if i + 3 >= n { return false }
			b1 := data[i + 1]
			b2 := data[i + 2]
			b3 := data[i + 3]
			if (b1 & 0xc0) != 0x80 || (b2 & 0xc0) != 0x80 || (b3 & 0xc0) != 0x80 { return false }
			if b0 == 0xf0 && b1 < 0x90 { return false }
			if b0 == 0xf4 && b1 >= 0x90 { return false }
			i += 4
		} else {
			return false
		}
	}
	return true
}

mark_dirty_range :: proc "contextless" (start, length: u32) {
	if length == 0 { return }
	first := start >> 16
	last := (start + length - 1) >> 16
	for p := first; p <= last; p += 1 {
		dirty_pages[p] = 1
	}
}

reset_dirty_memory :: #force_no_inline proc "contextless" () {
	if !ever_used { return }
	pages := prev_mem_pages
	if pages > MAX_TARGET_MEMORY_PAGES { pages = MAX_TARGET_MEMORY_PAGES }
	p: u32 = 0
	for p + 8 <= pages {
		w := intrinsics.unaligned_load((^u64)(&dirty_pages[p]))
		if w != 0 {
			intrinsics.unaligned_store((^u64)(&dirty_pages[p]), 0)
			for k: u32 = 0; k < 8; k += 1 {
				if ((w >> (k * 8)) & 0xff) != 0 {
					off := (p + k) << 16
					intrinsics.mem_zero(&target_mem[off], WASM_PAGE_BYTES)
				}
			}
		}
		p += 8
	}
	for p < pages {
		if dirty_pages[p] != 0 {
			dirty_pages[p] = 0
			off := p << 16
			intrinsics.mem_zero(&target_mem[off], WASM_PAGE_BYTES)
		}
		p += 1
	}
}

// Moves step k's output bytes in place from `target_mem[src_ptr..src_ptr+length]`
// to step k+1's input buffer `target_mem[dst_ptr..dst_ptr+length]`, zeroes every
// dirty page from step k outside `[dst_ptr, dst_ptr+length)`, and marks only the
// destination range dirty. Requires zero extra intermediate memory.
handoff_target_memory :: #force_no_inline proc "contextless" (src_ptr, dst_ptr, length: u32) {
	if length == 0 {
		reset_dirty_memory()
		return
	}
	if dst_ptr != src_ptr {
		intrinsics.mem_copy(&target_mem[dst_ptr], &target_mem[src_ptr], int(length))
	}
	keep_start := dst_ptr
	keep_end := dst_ptr + length

	if ever_used {
		pages := prev_mem_pages
		if pages > MAX_TARGET_MEMORY_PAGES { pages = MAX_TARGET_MEMORY_PAGES }
		p: u32 = 0
		for p < pages {
			if p + 8 <= pages && intrinsics.unaligned_load((^u64)(&dirty_pages[p])) == 0 {
				p += 8
				continue
			}
			if dirty_pages[p] != 0 {
				dirty_pages[p] = 0
				page_start := p << 16
				page_end := page_start + WASM_PAGE_BYTES
				if page_end <= keep_start || page_start >= keep_end {
					intrinsics.mem_zero(&target_mem[page_start], WASM_PAGE_BYTES)
				} else {
					if page_start < keep_start {
						intrinsics.mem_zero(&target_mem[page_start], int(keep_start - page_start))
					}
					if keep_end < page_end {
						intrinsics.mem_zero(&target_mem[keep_end], int(page_end - keep_end))
					}
				}
			}
			p += 1
		}
	}

	mark_dirty_range(dst_ptr, length)
}

// ---------------------------------------------------------------------------
// Multipart form parser

FormUniform :: struct {
	step_idx: u32,
	key:      []u8,
	value:    []u8,
}

PipelineStep :: struct {
	component:     []u8,
	uniform_start: u32,
	uniform_count: u32,
}

Request :: struct {
	steps:         [MAX_PIPELINE_STEPS]PipelineStep,
	step_count:    u32,
	target_input:  []u8,
	uniforms:      [MAX_TARGET_UNIFORMS]FormUniform,
	uniform_count: u32,
}

parsed_req: Request

read_boundary :: proc "contextless" (out: ^[INPUT_CT_LEN]u8) -> ([]u8, bool) {
	for i := 0; i < INPUT_CT_LEN; i += 1 {
		out[i] = intrinsics.volatile_load(&input_content_type[i])
	}
	if !bytes_eql_str(out[:len(TYPE_PREFIX_STR)], TYPE_PREFIX_STR) {
		return nil, false
	}
	uuid := out[len(TYPE_PREFIX_STR):]
	for i := 0; i < len(uuid); i += 1 {
		b := uuid[i]
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if b != '-' { return nil, false }
		} else {
			if !((b >= '0' && b <= '9') || (b >= 'a' && b <= 'f')) {
				return nil, false
			}
		}
	}
	return out[len("multipart/form-data;boundary="):], true
}

find_boundary :: proc "contextless" (data: []u8, start: int, marker: []u8) -> (int, bool) {
	n := len(data)
	mlen := len(marker)
	if start + mlen + 2 > n { return 0, false }
	limit := n - mlen - 2

	Vec16 :: #simd[16]u8
	cr_vec := Vec16('\r')
	i := start
	for i <= limit {
		for i + 16 <= limit + 1 {
			v := intrinsics.unaligned_load((^Vec16)(&data[i]))
			eq := intrinsics.simd_lanes_eq(v, cr_vec)
			if intrinsics.simd_reduce_or(eq) != 0 { break }
			i += 16
		}
		if i > limit { break }
		if data[i] == '\r' && data[i + 1] == '\n' && data[i + 2] == '-' && data[i + 3] == '-' {
			if bytes_eql(data[i + 4:i + mlen], marker[4:]) {
				s := i + mlen
				if (data[s] == '\r' && data[s + 1] == '\n') || (data[s] == '-' && data[s + 1] == '-') {
					return i, true
				}
			}
		}
		i += 1
	}
	return 0, false
}

find_header_end :: proc "contextless" (data: []u8, start: int) -> (int, bool) {
	n := len(data)
	max_end := start + 16 * 1024
	if max_end > n - 4 { max_end = n - 4 }
	for i := start; i <= max_end; i += 1 {
		if data[i] == '\r' && data[i + 1] == '\n' && data[i + 2] == '\r' && data[i + 3] == '\n' {
			return i, true
		}
	}
	return 0, false
}

parse_disposition :: proc "contextless" (val: []u8) -> ([]u8, bool) {
	pos := 0
	n := len(val)
	first := true
	name: []u8
	has_name := false
	has_filename := false

	for pos <= n {
		end := pos
		for end < n && val[end] != ';' { end += 1 }
		field := trim_ows(val[pos:end])
		if first {
			first = false
			if !eql_ignore_case(field, "form-data") { return nil, false }
		} else {
			eq := -1
			for k := 0; k < len(field); k += 1 {
				if field[k] == '=' { eq = k; break }
			}
			if eq < 0 { return nil, false }
			key := trim_ows(field[:eq])
			raw_val := trim_ows(field[eq + 1:])
			if len(raw_val) < 2 || raw_val[0] != '"' || raw_val[len(raw_val) - 1] != '"' {
				return nil, false
			}
			quoted := raw_val[1:len(raw_val) - 1]
			for c in quoted {
				if c == '"' || c == '\\' || c == '\r' || c == '\n' { return nil, false }
			}
			if eql_ignore_case(key, "name") {
				if has_name { return nil, false }
				has_name = true
				name = quoted
			} else if eql_ignore_case(key, "filename") {
				if has_filename { return nil, false }
				has_filename = true
			}
		}
		if end == n { break }
		pos = end + 1
	}
	if !has_name { return nil, false }
	return name, true
}

parse_headers :: proc "contextless" (block: []u8) -> ([]u8, bool) {
	pos := 0
	n := len(block)
	has_disp := false
	name: []u8

	for pos <= n {
		end := pos
		for end + 1 < n && !(block[end] == '\r' && block[end + 1] == '\n') { end += 1 }
		if end + 1 == n { end = n }
		line := block[pos:end]
		if len(line) == 0 || line[0] == ' ' || line[0] == '\t' { return nil, false }
		colon := -1
		for k := 0; k < len(line); k += 1 {
			if line[k] == ':' { colon = k; break }
		}
		if colon < 0 { return nil, false }
		key := line[:colon]
		val := trim_ows(line[colon + 1:])
		if eql_ignore_case(key, "content-disposition") {
			if has_disp { return nil, false }
			has_disp = true
			parsed_name, ok := parse_disposition(val)
			if !ok { return nil, false }
			name = parsed_name
		} else if eql_ignore_case(key, "content-type") {
			if len(val) == 0 { return nil, false }
		} else {
			return nil, false
		}
		if end >= n { break }
		pos = end + 2
	}
	if !has_disp { return nil, false }
	return name, true
}

valid_uniform_key :: proc "contextless" (key: []u8) -> bool {
	if len(key) == 0 || len(key) > 63 { return false }
	if key[0] < 'a' || key[0] > 'z' || key[len(key) - 1] == '_' { return false }
	prev_under := false
	for b in key {
		ok := (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
		if !ok || (b == '_' && prev_under) { return false }
		prev_under = (b == '_')
	}
	return true
}

bytes_lt :: proc "contextless" (a, b: []u8) -> bool {
	m := len(a)
	if len(b) < m { m = len(b) }
	for i := 0; i < m; i += 1 {
		if a[i] != b[i] { return a[i] < b[i] }
	}
	return len(a) < len(b)
}

uniform_lt :: proc "contextless" (a, b: FormUniform) -> bool {
	if a.step_idx != b.step_idx { return a.step_idx < b.step_idx }
	return bytes_lt(a.key, b.key)
}

parse_step_index :: proc "contextless" (s: []u8) -> (u32, bool) {
	if len(s) == 0 { return 0, false }
	if len(s) > 1 && s[0] == '0' { return 0, false }
	acc: u32 = 0
	for b in s {
		if b < '0' || b > '9' { return 0, false }
		d := u32(b - '0')
		if acc > max(u32) / 10 { return 0, false }
		next := acc * 10 + d
		if next >= MAX_PIPELINE_STEPS { return 0, false }
		acc = next
	}
	return acc, true
}

RequestMode :: enum u8 { Unknown, Single, Indexed }

parse_multipart :: #force_no_inline proc "contextless" (data: []u8) -> bool {
	parsed_req.step_count = 0
	parsed_req.target_input = nil
	parsed_req.uniform_count = 0

	ct_buf: [INPUT_CT_LEN]u8
	boundary, b_ok := read_boundary(&ct_buf)
	if !b_ok { return false }

	blen := len(boundary)
	opening_len := 2 + blen + 2
	if len(data) < opening_len { return false }
	if data[0] != '-' || data[1] != '-' { return false }
	if !bytes_eql(data[2:2 + blen], boundary) { return false }
	if data[2 + blen] != '\r' || data[3 + blen] != '\n' { return false }

	marker: [4 + 41]u8
	marker[0] = '\r'; marker[1] = '\n'; marker[2] = '-'; marker[3] = '-'
	intrinsics.mem_copy_non_overlapping(&marker[4], &boundary[0], blen)

	cursor := opening_len
	has_input := false
	mode := RequestMode.Unknown
	done := false

	for !done {
		hdr_end, h_ok := find_header_end(data, cursor)
		if !h_ok { return false }
		part_name, p_ok := parse_headers(data[cursor:hdr_end])
		if !p_ok { return false }
		body_start := hdr_end + 4
		marker_at, m_ok := find_boundary(data, body_start, marker[:])
		if !m_ok { return false }
		body := data[body_start:marker_at]

		next_cur := marker_at + len(marker)
		if next_cur + 2 > len(data) { return false }
		if data[next_cur] == '-' && data[next_cur + 1] == '-' {
			next_cur += 2
			if next_cur + 2 <= len(data) && data[next_cur] == '\r' && data[next_cur + 1] == '\n' {
				next_cur += 2
			}
			if next_cur != len(data) { return false }
			done = true
		} else if data[next_cur] == '\r' && data[next_cur + 1] == '\n' {
			next_cur += 2
		} else {
			return false
		}
		cursor = next_cur

		if bytes_eql_str(part_name, "component") {
			if mode == .Indexed || parsed_req.step_count != 0 { return false }
			mode = .Single
			parsed_req.steps[0] = PipelineStep{component = body}
			parsed_req.step_count = 1
		} else if len(part_name) >= len("components[0]") &&
			bytes_eql_str(part_name[:len("components[")], "components[") &&
			part_name[len(part_name) - 1] == ']' {
			if mode == .Single { return false }
			mode = .Indexed
			idx, idx_ok := parse_step_index(part_name[len("components["):len(part_name) - 1])
			if !idx_ok || idx != parsed_req.step_count { return false }
			parsed_req.steps[idx] = PipelineStep{component = body}
			parsed_req.step_count += 1
		} else if bytes_eql_str(part_name, "input") {
			if has_input { return false }
			has_input = true
			parsed_req.target_input = body
		} else if len(part_name) >= len("uniforms[a]") &&
			bytes_eql_str(part_name[:len("uniforms[")], "uniforms[") &&
			part_name[len(part_name) - 1] == ']' {
			inner := part_name[len("uniforms["):len(part_name) - 1]
			close_idx := -1
			for k := 0; k < len(inner); k += 1 {
				if inner[k] == ']' { close_idx = k; break }
			}
			s_idx: u32 = 0
			key: []u8
			if close_idx < 0 {
				if mode == .Indexed { return false }
				mode = .Single
				key = inner
			} else {
				if mode == .Single { return false }
				if close_idx + 1 >= len(inner) || inner[close_idx + 1] != '[' { return false }
				idx, idx_ok := parse_step_index(inner[:close_idx])
				if !idx_ok { return false }
				mode = .Indexed
				s_idx = idx
				key = inner[close_idx + 2:]
			}
			if !valid_uniform_key(key) { return false }
			for i: u32 = 0; i < parsed_req.uniform_count; i += 1 {
				if parsed_req.uniforms[i].step_idx == s_idx && bytes_eql(parsed_req.uniforms[i].key, key) {
					return false
				}
			}
			if parsed_req.uniform_count >= MAX_TARGET_UNIFORMS { return false }
			parsed_req.uniforms[parsed_req.uniform_count] = FormUniform{
				step_idx = s_idx,
				key      = key,
				value    = body,
			}
			parsed_req.uniform_count += 1
		} else {
			return false
		}
	}

	if parsed_req.step_count == 0 { return false }

	if parsed_req.uniform_count > 0 {
		for i: u32 = 1; i < parsed_req.uniform_count; i += 1 {
			item := parsed_req.uniforms[i]
			j := i
			for j > 0 && uniform_lt(item, parsed_req.uniforms[j - 1]) {
				parsed_req.uniforms[j] = parsed_req.uniforms[j - 1]
				j -= 1
			}
			parsed_req.uniforms[j] = item
		}
		if parsed_req.uniforms[parsed_req.uniform_count - 1].step_idx >= parsed_req.step_count {
			return false
		}
		for i: u32 = 0; i < parsed_req.uniform_count; i += 1 {
			s := parsed_req.uniforms[i].step_idx
			if parsed_req.steps[s].uniform_count == 0 {
				parsed_req.steps[s].uniform_start = i
			}
			parsed_req.steps[s].uniform_count += 1
		}
	}

	return true
}

// ---------------------------------------------------------------------------
// Uniform scalar parsers

parse_u64_hex :: proc "contextless" (s: []u8, max_val: u64) -> (u64, bool) {
	if len(s) == 0 { return 0, false }
	acc: u64 = 0
	for b in s {
		d: u64
		if b >= '0' && b <= '9' { d = u64(b - '0') }
		else if b >= 'a' && b <= 'f' { d = u64(b - 'a' + 10) }
		else if b >= 'A' && b <= 'F' { d = u64(b - 'A' + 10) }
		else { return 0, false }
		if acc > (max_val - d) / 16 { return 0, false }
		acc = acc * 16 + d
	}
	return acc, true
}

parse_u64_dec :: proc "contextless" (s: []u8, max_val: u64) -> (u64, bool) {
	if len(s) == 0 { return 0, false }
	acc: u64 = 0
	for b in s {
		if b < '0' || b > '9' { return 0, false }
		d := u64(b - '0')
		if acc > (max_val - d) / 10 { return 0, false }
		acc = acc * 10 + d
	}
	return acc, true
}

parse_uniform_i32 :: proc "contextless" (raw: []u8) -> (u64, bool) {
	if len(raw) >= 2 && raw[0] == '0' && (raw[1] == 'x' || raw[1] == 'X') {
		return parse_u64_hex(raw[2:], 0xffffffff)
	}
	return parse_u64_dec(raw, 0xffffffff)
}

parse_uniform_i64 :: proc "contextless" (raw: []u8) -> (u64, bool) {
	if len(raw) == 0 { return 0, false }
	if len(raw) >= 2 && raw[0] == '0' && (raw[1] == 'x' || raw[1] == 'X') {
		return parse_u64_hex(raw[2:], max(u64))
	}
	neg := false
	s := raw
	if s[0] == '-' {
		neg = true
		s = s[1:]
	} else if s[0] == '+' {
		s = s[1:]
	}
	limit: u64 = neg ? (u64(1) << 63) : ((u64(1) << 63) - 1)
	mag, ok := parse_u64_dec(s, limit)
	if !ok { return 0, false }
	if neg { return (~mag) + 1, true }
	return mag, true
}

parse_uniform_f64 :: #force_no_inline proc "contextless" (raw: []u8) -> (f64, bool) {
	if len(raw) == 0 { return 0, false }
	i := 0
	neg := false
	if raw[i] == '-' { neg = true; i += 1 }
	else if raw[i] == '+' { i += 1 }
	if i >= len(raw) { return 0, false }

	rest := raw[i:]
	if eql_ignore_case(rest, "inf") || eql_ignore_case(rest, "infinity") {
		inf := transmute(f64)u64(0x7ff0000000000000)
		return neg ? -inf : inf, true
	}
	if eql_ignore_case(rest, "nan") {
		nan := transmute(f64)u64(0x7ff8000000000000)
		return neg ? transmute(f64)(transmute(u64)nan | (u64(1) << 63)) : nan, true
	}

	sig: u64 = 0
	sig_digits := 0
	exp10 := 0
	saw_digit := false
	saw_dot := false

	for i < len(raw) {
		c := raw[i]
		if c >= '0' && c <= '9' {
			saw_digit = true
			if c == '0' && sig_digits == 0 {
				if saw_dot { exp10 -= 1 }
			} else if sig_digits < 19 {
				sig = sig * 10 + u64(c - '0')
				sig_digits += 1
				if saw_dot { exp10 -= 1 }
			} else {
				if !saw_dot { exp10 += 1 }
			}
			i += 1
		} else if c == '.' && !saw_dot {
			saw_dot = true
			i += 1
		} else {
			break
		}
	}
	if !saw_digit { return 0, false }

	if i < len(raw) && (raw[i] == 'e' || raw[i] == 'E') {
		i += 1
		exp_neg := false
		if i < len(raw) && (raw[i] == '-' || raw[i] == '+') {
			exp_neg = raw[i] == '-'
			i += 1
		}
		if i >= len(raw) || raw[i] < '0' || raw[i] > '9' { return 0, false }
		e_val := 0
		for i < len(raw) && raw[i] >= '0' && raw[i] <= '9' {
			if e_val < 10000 { e_val = e_val * 10 + int(raw[i] - '0') }
			i += 1
		}
		if exp_neg { exp10 -= e_val } else { exp10 += e_val }
	}
	if i != len(raw) { return 0, false }

	val := f64(sig)
	if val != 0 && exp10 != 0 {
		p10 := [?]f64{
			1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10,
			1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
		}
		e := exp10
		if e > 0 {
			for e > 22 {
				val *= 1e22
				e -= 22
				if (transmute(u64)val & 0x7ff0000000000000) == 0x7ff0000000000000 { break }
			}
			if e <= 22 { val *= p10[e] }
		} else {
			e = -e
			for e > 22 {
				val /= 1e22
				e -= 22
				if val == 0 { break }
			}
			if e <= 22 { val /= p10[e] }
		}
	}
	if neg { val = transmute(f64)(transmute(u64)val ~ (u64(1) << 63)) }
	return val, true
}

// ---------------------------------------------------------------------------
// Binary Wasm Reader

Reader :: struct {
	data: [^]u8,
	pos:  u32,
	end:  u32,
}

r_byte :: #force_inline proc "contextless" (r: ^Reader) -> (u8, bool) {
	if r.pos >= r.end { return 0, false }
	b := r.data[r.pos]
	r.pos += 1
	return b, true
}

r_skip :: #force_inline proc "contextless" (r: ^Reader, n: u32) -> (u32, bool) {
	if n > r.end - r.pos { return 0, false }
	start := r.pos
	r.pos += n
	return start, true
}

r_u32_slow :: #force_no_inline proc "contextless" (r: ^Reader, b0: u8) -> (u32, bool) {
	res := u32(b0 & 0x7f)
	shift: u32 = 7
	for i := 1; i < 5; i += 1 {
		if r.pos >= r.end { return 0, false }
		b := r.data[r.pos]
		r.pos += 1
		if i == 4 && (b & 0xf0) != 0 { return 0, false }
		res |= u32(b & 0x7f) << shift
		if b < 0x80 { return res, true }
		shift += 7
	}
	return 0, false
}

r_u32 :: #force_inline proc "contextless" (r: ^Reader) -> (u32, bool) {
	if r.pos >= r.end { return 0, false }
	b0 := r.data[r.pos]
	r.pos += 1
	if b0 < 0x80 { return u32(b0), true }
	return r_u32_slow(r, b0)
}

r_s32_slow :: #force_no_inline proc "contextless" (r: ^Reader, b0: u8) -> (i32, bool) {
	res := u32(b0 & 0x7f)
	shift: u32 = 7
	for i := 1; i < 5; i += 1 {
		if r.pos >= r.end { return 0, false }
		b := r.data[r.pos]
		r.pos += 1
		res |= u32(b & 0x7f) << shift
		shift += 7
		if b < 0x80 {
			if shift < 32 && (b & 0x40) != 0 {
				res |= (~u32(0)) << shift
			}
			return i32(res), true
		}
	}
	return 0, false
}

r_s32 :: #force_inline proc "contextless" (r: ^Reader) -> (i32, bool) {
	if r.pos >= r.end { return 0, false }
	b0 := r.data[r.pos]
	r.pos += 1
	if b0 < 0x80 {
		if (b0 & 0x40) != 0 { return i32(u32(b0) | 0xffffff80), true }
		return i32(b0), true
	}
	return r_s32_slow(r, b0)
}

r_s64 :: proc "contextless" (r: ^Reader) -> (i64, bool) {
	res: u64 = 0
	shift: u64 = 0
	for i := 0; i < 10; i += 1 {
		if r.pos >= r.end { return 0, false }
		b := r.data[r.pos]
		r.pos += 1
		res |= u64(b & 0x7f) << shift
		shift += 7
		if b < 0x80 {
			if shift < 64 && (b & 0x40) != 0 {
				res |= (~u64(0)) << shift
			}
			return i64(res), true
		}
	}
	return 0, false
}

r_fixed_u32 :: #force_inline proc "contextless" (r: ^Reader) -> (val: u32, ok: bool) {
	start := r_skip(r, 4) or_return
	return u32(intrinsics.unaligned_load((^u32le)(&r.data[start]))), true
}

r_fixed_u64 :: #force_inline proc "contextless" (r: ^Reader) -> (val: u64, ok: bool) {
	start := r_skip(r, 8) or_return
	return u64(intrinsics.unaligned_load((^u64le)(&r.data[start]))), true
}

r_valtype :: #force_inline proc "contextless" (r: ^Reader) -> (vt: ValType, ok: bool) {
	b := r_byte(r) or_return
	switch b {
	case 0x7f: return .I32, true
	case 0x7e: return .I64, true
	case 0x7d: return .F32, true
	case 0x7c: return .F64, true
	case 0x7b: return .V128, true
	}
	return .I32, false
}

// ---------------------------------------------------------------------------
// Module Parser

parse_module :: #force_no_inline proc "contextless" (module: []u8) -> bool {
	if len(module) < 8 || len(module) > MAX_MODULE_BYTES { return false }
	if intrinsics.unaligned_load((^u64)(&module[0])) != 0x000000016d736100 { return false }

	mod_data = raw_data(module)
	mod_len = u32(len(module))
	type_count = 0
	type_param_count = 0
	func_count = 0
	table_defined = false
	table_size = 0
	global_count = 0
	export_count = 0
	data_segment_count = 0
	mem_pages = 0
	mem_size = 0
	code_count = 0
	const64_count = 0
	br_table_count = 0

	exp_memory_ok = false
	exp_render = NO_INDEX
	exp_input_ptr = NO_INDEX
	exp_input_utf8_cap = NO_INDEX
	exp_input_bytes_cap = NO_INDEX
	exp_output_utf8_cap = NO_INDEX
	exp_output_bytes_cap = NO_INDEX
	exp_input_ct_ptr = NO_INDEX
	exp_input_ct_size = NO_INDEX
	exp_output_ct_ptr = NO_INDEX
	exp_output_ct_size = NO_INDEX
	exp_dup_contract = false

	r := Reader{data = mod_data, pos = 8, end = mod_len}
	for r.pos < r.end {
		id := r_byte(&r) or_return
		slen := r_u32(&r) or_return
		sstart := r_skip(&r, slen) or_return
		sec := Reader{data = mod_data, pos = sstart, end = sstart + slen}
		switch id {
		case 0:
		case 1: parse_types(&sec) or_return
		case 2:
			cnt := r_u32(&sec) or_return
			if cnt != 0 { return false }
		case 3: parse_functions(&sec) or_return
		case 4: parse_table(&sec) or_return
		case 5: parse_memory(&sec) or_return
		case 6: parse_globals(&sec) or_return
		case 7: parse_exports(&sec) or_return
		case 8: return false
		case 9: parse_elements(&sec) or_return
		case 10: parse_code_index(&sec) or_return
		case 11: parse_data(&sec) or_return
		case 12: _ = r_u32(&sec) or_return
		case: return false
		}
		if id != 0 && sec.pos != sec.end { return false }
	}
	if mem_size == 0 || !exp_memory_ok || exp_dup_contract { return false }
	if exp_render == NO_INDEX || exp_render >= func_count { return false }
	rft := types[funcs[exp_render].type_index]
	if rft.params != 1 || rft.results != 1 { return false }
	return true
}

parse_types :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count > MAX_TYPES { return false }
	for i: u32 = 0; i < count; i += 1 {
		if (r_byte(r) or_return) != 0x60 { return false }
		params := r_u32(r) or_return
		if params > MAX_FUNC_PARAMS || type_param_count + params > MAX_TYPE_PARAMS { return false }
		poff := type_param_count
		for p: u32 = 0; p < params; p += 1 {
			type_params[type_param_count] = r_valtype(r) or_return
			type_param_count += 1
		}
		results := r_u32(r) or_return
		if results > 1 { return false }
		rt: ValType = .I32
		if results == 1 { rt = r_valtype(r) or_return }
		types[i] = FuncType{
			param_offset = poff,
			params       = u16(params),
			results      = u8(results),
			result_type  = rt,
		}
	}
	type_count = count
	return true
}

parse_functions :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count > MAX_FUNCTIONS { return false }
	for i: u32 = 0; i < count; i += 1 {
		ti := r_u32(r) or_return
		if ti >= type_count { return false }
		funcs[i] = FuncInfo{
			type_index   = ti,
			first_pc_ptr = 0,
		}
	}
	func_count = count
	return true
}

parse_table :: proc "contextless" (r: ^Reader) -> bool {
	if (r_u32(r) or_return) != 1 { return false }
	if (r_byte(r) or_return) != 0x70 { return false }
	if (r_u32(r) or_return) != 1 { return false }
	lo := r_u32(r) or_return
	hi := r_u32(r) or_return
	if lo != hi || lo > MAX_TABLE_ENTRIES { return false }
	table_defined = true
	table_size = lo
	for i: u32 = 0; i < lo; i += 1 {
		table_funcs[i] = NO_FUNCTION
	}
	return true
}

parse_memory :: proc "contextless" (r: ^Reader) -> bool {
	if (r_u32(r) or_return) != 1 { return false }
	flags := r_u32(r) or_return
	if flags != 0 && flags != 1 { return false }
	lo := r_u32(r) or_return
	hi := lo
	if flags == 1 { hi = r_u32(r) or_return }
	if lo > hi || lo == 0 || lo > MAX_TARGET_MEMORY_PAGES { return false }
	mem_pages = lo
	mem_size = lo * WASM_PAGE_BYTES
	return true
}

parse_globals :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count > MAX_GLOBALS { return false }
	for i: u32 = 0; i < count; i += 1 {
		vt := r_valtype(r) or_return
		mut_b := r_byte(r) or_return
		if mut_b > 1 { return false }
		op := r_byte(r) or_return
		lo: u64 = 0
		hi: u64 = 0
		switch op {
		case 0x41: lo = u64(u32(r_s32(r) or_return))
		case 0x42: lo = u64(r_s64(r) or_return)
		case 0x43: lo = u64(r_fixed_u32(r) or_return)
		case 0x44: lo = r_fixed_u64(r) or_return
		case 0xfd:
			if (r_u32(r) or_return) != 12 { return false }
			lo = r_fixed_u64(r) or_return
			hi = r_fixed_u64(r) or_return
		case: return false
		}
		if (r_byte(r) or_return) != 0x0b { return false }
		globals_lo[i] = lo
		globals_hi[i] = hi
		global_meta[i] = GlobalMeta{val_type = vt, mutable = mut_b == 1}
	}
	global_count = count
	return true
}

parse_exports :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count > MAX_EXPORTS { return false }
	for i: u32 = 0; i < count; i += 1 {
		nlen := r_u32(r) or_return
		noff := r_skip(r, nlen) or_return
		kind := r_byte(r) or_return
		idx := r_u32(r) or_return
		exports[i] = ExportInfo{name_offset = noff, name_length = nlen, kind = kind, index = idx}

		name := mod_data[noff:noff + nlen]
		if kind == 2 && idx == 0 && bytes_eql_str(name, "memory") {
			exp_memory_ok = true
		} else if bytes_eql_str(name, "render") {
			if kind == 0 && exp_render == NO_INDEX { exp_render = idx }
		} else if bytes_eql_str(name, "input_ptr") {
			if exp_input_ptr != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
			exp_input_ptr = idx
		} else if bytes_eql_str(name, "input_utf8_cap") {
			if exp_input_utf8_cap != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
			exp_input_utf8_cap = idx
		} else if bytes_eql_str(name, "input_bytes_cap") {
			if exp_input_bytes_cap != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
			exp_input_bytes_cap = idx
		} else if bytes_eql_str(name, "output_utf8_cap") {
			if exp_output_utf8_cap != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
			exp_output_utf8_cap = idx
		} else if bytes_eql_str(name, "output_bytes_cap") {
			if exp_output_bytes_cap != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
			exp_output_bytes_cap = idx
		} else if len(name) >= 22 {
			if bytes_eql_str(name, "input_content_type_ptr") {
				if exp_input_ct_ptr != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
				exp_input_ct_ptr = idx
			} else if bytes_eql_str(name, "input_content_type_size") {
				if exp_input_ct_size != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
				exp_input_ct_size = idx
			} else if bytes_eql_str(name, "output_content_type_ptr") {
				if exp_output_ct_ptr != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
				exp_output_ct_ptr = idx
			} else if bytes_eql_str(name, "output_content_type_size") {
				if exp_output_ct_size != NO_INDEX || kind != 0 || idx >= func_count { exp_dup_contract = true }
				exp_output_ct_size = idx
			}
		}
	}
	export_count = count
	return true
}

parse_elements :: proc "contextless" (r: ^Reader) -> bool {
	if !table_defined { return false }
	count := r_u32(r) or_return
	if count > MAX_ELEMENT_SEGMENTS { return false }
	for s: u32 = 0; s < count; s += 1 {
		flags := r_u32(r) or_return
		if flags == 2 {
			if (r_u32(r) or_return) != 0 { return false }
		} else if flags != 0 {
			return false
		}
		if (r_byte(r) or_return) != 0x41 { return false }
		offset := u32(r_s32(r) or_return)
		if (r_byte(r) or_return) != 0x0b { return false }
		if flags == 2 && (r_byte(r) or_return) != 0 { return false }
		fcnt := r_u32(r) or_return
		if u64(offset) + u64(fcnt) > u64(table_size) { return false }
		for k: u32 = 0; k < fcnt; k += 1 {
			fi := r_u32(r) or_return
			if fi >= func_count { return false }
			table_funcs[offset + k] = fi
		}
	}
	return true
}

parse_code_index :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count != func_count { return false }
	for i: u32 = 0; i < count; i += 1 {
		blen := r_u32(r) or_return
		boff := r_skip(r, blen) or_return
		funcs[i].body_offset = boff
		funcs[i].body_length = blen
	}
	return true
}

parse_data :: proc "contextless" (r: ^Reader) -> bool {
	count := r_u32(r) or_return
	if count > MAX_DATA_SEGMENTS { return false }
	for i: u32 = 0; i < count; i += 1 {
		mode := r_u32(r) or_return
		if mode == 2 {
			if (r_u32(r) or_return) != 0 { return false }
		} else if mode != 0 {
			return false
		}
		if (r_byte(r) or_return) != 0x41 { return false }
		offset := u32(r_s32(r) or_return)
		if (r_byte(r) or_return) != 0x0b { return false }
		dlen := r_u32(r) or_return
		doff := r_skip(r, dlen) or_return
		if u64(offset) + u64(dlen) > u64(mem_size) { return false }
		data_segments[i] = DataSegment{offset = offset, bytes_offset = doff, bytes_length = dlen}
	}
	data_segment_count = count
	return true
}

eval_static_i32_getter :: proc "contextless" (func_idx: u32) -> (val: u32, ok: bool) {
	if func_idx >= func_count { return 0, false }
	f := &funcs[func_idx]
	ft := types[f.type_index]
	if ft.params != 0 || ft.results != 1 || ft.result_type != .I32 { return 0, false }
	r := Reader{data = mod_data, pos = f.body_offset, end = f.body_offset + f.body_length}
	decls := r_u32(&r) or_return
	for d: u32 = 0; d < decls; d += 1 {
		_ = r_u32(&r) or_return
		_ = r_valtype(&r) or_return
	}
	op := r_byte(&r) or_return
	if op == 0x41 {
		val = u32(r_s32(&r) or_return)
	} else if op == 0x23 {
		gi := r_u32(&r) or_return
		if gi >= global_count { return 0, false }
		if global_meta[gi].mutable || globals_lo[gi] > u64(max(u32)) { return 0, false }
		val = u32(globals_lo[gi])
	} else {
		return 0, false
	}
	if (r_byte(&r) or_return) != 0x0b { return 0, false }
	if r.pos != r.end { return 0, false }
	return val, true
}

// ---------------------------------------------------------------------------
// On-demand single-pass function decoder -> 8-byte Inst IR

code_ptr_at :: #force_inline proc "contextless" (idx: u32) -> u32 {
	return u32(uintptr(&code[idx]))
}

make_inst :: #force_inline proc "contextless" (op: Op, aux: u32, imm: u32) -> Inst {
	return Inst{op_aux = u32(op) | (aux << 8), imm = imm}
}

emit_inst :: #force_inline proc "contextless" (op: Op, aux: u32, imm: u32) -> (u32, bool) {
	if code_count >= MAX_CODE { return 0, false }
	idx := code_count
	code[idx] = make_inst(op, aux, imm)
	code_count += 1
	return idx, true
}

patch_code_list :: proc "contextless" (head: u32, target_pc_ptr: u32) {
	cur := head
	for cur != NO_PC {
		next := code[cur].imm
		code[cur].imm = target_pc_ptr
		cur = next
	}
}

patch_table_list :: proc "contextless" (head: u32, target_pc_ptr: u32) {
	cur := head
	for cur != NO_PC {
		entry := br_table_entries[cur]
		next := u32(entry)
		br_table_entries[cur] = (entry & 0xffffffff00000000) | u64(target_pc_ptr)
		cur = next
	}
}

decode_function :: #force_no_inline proc "contextless" (func_idx: u32) -> bool {
	f := &funcs[func_idx]
	ft := types[f.type_index]
	r := Reader{data = mod_data, pos = f.body_offset, end = f.body_offset + f.body_length}

	params := u32(ft.params)
	has_v128_locals := false
	for p: u32 = 0; p < params; p += 1 {
		vt := type_params[ft.param_offset + p]
		dec_local_types[p] = vt
		if vt == .V128 { has_v128_locals = true }
	}
	local_count := params
	decls := r_u32(&r) or_return
	for d: u32 = 0; d < decls; d += 1 {
		amt := r_u32(&r) or_return
		vt := r_valtype(&r) or_return
		if amt > MAX_LOCALS - local_count { return false }
		if vt == .V128 { has_v128_locals = true }
		for k: u32 = 0; k < amt; k += 1 {
			dec_local_types[local_count + k] = vt
		}
		local_count += amt
	}

	first_idx := code_count
	f.param_bytes = params * 8
	f.local_bytes = local_count * 8
	f.has_v128_locals = has_v128_locals
	ret_mode: u8 = 0
	if ft.results == 1 {
		ret_mode = ft.result_type == .V128 ? 2 : 1
	}
	f.result_mode = ret_mode

	ctrl_count: u32 = 1
	dec_ctrls[0] = DecCtrl{
		kind             = .Function,
		result_arity     = ft.results,
		result_is_v128   = ft.results == 1 && ft.result_type == .V128,
		start_pc_ptr     = code_ptr_at(first_idx),
		stack_height     = 0,
		code_patch_head  = NO_PC,
		table_patch_head = NO_PC,
	}

	height: u32 = 0
	max_height: u32 = 0
	is_unreach := false
	bb_cost: u32 = 0
	prev_pc: u32 = NO_PC

	flush_charge :: #force_inline proc "contextless" (bb_cost: ^u32, prev_pc: ^u32) -> bool {
		if bb_cost^ > 0 {
			_ = emit_inst(.CHARGE, bb_cost^, 0) or_return
			bb_cost^ = 0
			prev_pc^ = NO_PC
		}
		return true
	}

	push_val :: #force_inline proc "contextless" (height, max_height: ^u32, is_v128: u8) -> bool {
		if height^ >= MAX_STACK { return false }
		dec_stack_v128[height^] = is_v128
		height^ += 1
		if height^ > max_height^ { max_height^ = height^ }
		return true
	}

	pop_val :: #force_inline proc "contextless" (height: ^u32, base: u32) -> bool {
		if height^ <= base { return false }
		height^ -= 1
		return true
	}

	for {
		op := r_byte(&r) or_return
		if !is_unreach {
			bb_cost += 1
			if bb_cost >= 4000 {
				flush_charge(&bb_cost, &prev_pc) or_return
			}
		}

		base_h := dec_ctrls[ctrl_count - 1].stack_height

		switch op {
		case 0x00: // unreachable
			if !is_unreach {
				_ = emit_inst(.TRAP, 0, 0) or_return
				bb_cost = 0
				prev_pc = NO_PC
				is_unreach = true
			}

		case 0x01: // nop

		case 0x02, 0x03, 0x04: // block, loop, if
			bt := r_byte(&r) or_return
			arity: u8 = 0
			bt_v128 := false
			switch bt {
			case 0x40: arity = 0
			case 0x7f, 0x7e, 0x7d, 0x7c: arity = 1
			case 0x7b: arity = 1; bt_v128 = true
			case: return false
			}
			if ctrl_count >= MAX_CONTROLS { return false }
			kind: DecCtrlKind = .Block
			if_pc_idx: u32 = NO_PC
			if op == 0x03 {
				kind = .Loop
				if !is_unreach {
					flush_charge(&bb_cost, &prev_pc) or_return
				}
			} else if op == 0x04 {
				kind = .If
				if !is_unreach {
					pop_val(&height, base_h) or_return
					if_pc_idx = emit_inst(.IF_FALSE, bb_cost, 0) or_return
					bb_cost = 0
					prev_pc = NO_PC
				}
			}
			dec_ctrls[ctrl_count] = DecCtrl{
				kind             = kind,
				result_arity     = arity,
				result_is_v128   = bt_v128,
				outer_unreach    = is_unreach,
				start_pc_ptr     = code_ptr_at(code_count),
				if_pc_idx        = if_pc_idx,
				stack_height     = height,
				code_patch_head  = NO_PC,
				table_patch_head = NO_PC,
			}
			ctrl_count += 1

		case 0x05: // else
			if ctrl_count <= 1 { return false }
			c := &dec_ctrls[ctrl_count - 1]
			if c.kind != .If || c.has_else { return false }
			c.has_else = true
			if !is_unreach {
				if height != c.stack_height + u32(c.result_arity) { return false }
				jmp := emit_inst(.BR, bb_cost, c.code_patch_head) or_return
				c.code_patch_head = jmp
				bb_cost = 0
			}
			if !c.outer_unreach {
				code[c.if_pc_idx].imm = code_ptr_at(code_count)
			}
			height = c.stack_height
			is_unreach = c.outer_unreach
			prev_pc = NO_PC

		case 0x0b: // end
			ctrl_count -= 1
			c := dec_ctrls[ctrl_count]
			if ctrl_count == 0 {
				if !is_unreach && height != u32(c.result_arity) { return false }
				ret_op: Op = .RETURN_VOID
				if ret_mode == 1 { ret_op = .RETURN_SCALAR }
				else if ret_mode == 2 { ret_op = .RETURN_V128 }
				if !is_unreach && bb_cost > 0 {
					flush_charge(&bb_cost, &prev_pc) or_return
				}
				ret_idx := emit_inst(ret_op, 0, 0) or_return
				ret_ptr := code_ptr_at(ret_idx)
				patch_code_list(c.code_patch_head, ret_ptr)
				patch_table_list(c.table_patch_head, ret_ptr)
				if r.pos != r.end { return false }
				f.max_stack_bytes = max_height * 8
				f.first_pc_ptr = uintptr(&code[first_idx])
				return true
			}
			if !is_unreach && height != c.stack_height + u32(c.result_arity) { return false }
			if c.kind == .If && !c.has_else && !c.outer_unreach {
				code[c.if_pc_idx].imm = code_ptr_at(code_count)
			}
			if c.code_patch_head != NO_PC || c.table_patch_head != NO_PC {
				if !is_unreach && bb_cost > 0 {
					flush_charge(&bb_cost, &prev_pc) or_return
				}
				end_ptr := code_ptr_at(code_count)
				patch_code_list(c.code_patch_head, end_ptr)
				patch_table_list(c.table_patch_head, end_ptr)
				prev_pc = NO_PC
			}
			height = c.stack_height
			if c.result_arity == 1 {
				push_val(&height, &max_height, c.result_is_v128 ? 1 : 0) or_return
			}
			is_unreach = c.outer_unreach
			if c.kind == .If || c.kind == .Loop { prev_pc = NO_PC }

		case 0x0c: // br
			depth := r_u32(&r) or_return
			if depth >= ctrl_count { return false }
			if !is_unreach {
				t := &dec_ctrls[ctrl_count - 1 - depth]
				if t.kind == .Function {
					ret_op: Op = .RETURN_VOID
					if ret_mode == 1 { ret_op = .RETURN_SCALAR }
					else if ret_mode == 2 { ret_op = .RETURN_V128 }
					_ = emit_inst(ret_op, bb_cost, 0) or_return
				} else {
					arity := t.kind == .Loop ? u32(0) : u32(t.result_arity)
					if height < t.stack_height + arity { return false }
					drop := height - t.stack_height - arity
					bop: Op
					aux: u32
					if drop == 0 {
						bop = .BR
						aux = bb_cost
					} else {
						if drop > 4095 { return false }
						if arity == 0 { bop = .BR_UNWIND }
						else if !t.result_is_v128 { bop = .BR_UNWIND_1 }
						else { bop = .BR_UNWIND_V128 }
						aux = drop | (bb_cost << 12)
					}
					if t.kind == .Loop {
						_ = emit_inst(bop, aux, t.start_pc_ptr) or_return
					} else {
						idx := emit_inst(bop, aux, t.code_patch_head) or_return
						t.code_patch_head = idx
					}
				}
				bb_cost = 0
				prev_pc = NO_PC
				is_unreach = true
			}

		case 0x0d: // br_if
			depth := r_u32(&r) or_return
			if depth >= ctrl_count { return false }
			if !is_unreach {
				pop_val(&height, base_h) or_return
				t := &dec_ctrls[ctrl_count - 1 - depth]
				arity := t.kind == .Loop ? u32(0) : u32(t.result_arity)
				if height < t.stack_height + arity { return false }
				drop := height - t.stack_height - arity
				bop: Op
				aux: u32
				if drop == 0 {
					// Peephole: I32_EQZ + BR_IF -> BR_IF_EQZ
					if prev_pc != NO_PC && Op(code[prev_pc].op_aux & 0xff) == .I32_EQZ {
						if t.kind == .Loop {
							code[prev_pc] = make_inst(.BR_IF_EQZ, bb_cost, t.start_pc_ptr)
						} else {
							code[prev_pc] = make_inst(.BR_IF_EQZ, bb_cost, t.code_patch_head)
							t.code_patch_head = prev_pc
						}
						bb_cost = 0
						prev_pc = NO_PC
						continue
					}
					bop = .BR_IF
					aux = bb_cost
				} else {
					if drop > 4095 { return false }
					if arity == 0 { bop = .BR_IF_UNWIND }
					else if !t.result_is_v128 { bop = .BR_IF_UNWIND_1 }
					else { bop = .BR_IF_UNWIND_V128 }
					aux = drop | (bb_cost << 12)
				}
				if t.kind == .Loop {
					_ = emit_inst(bop, aux, t.start_pc_ptr) or_return
				} else {
					idx := emit_inst(bop, aux, t.code_patch_head) or_return
					t.code_patch_head = idx
				}
				bb_cost = 0
				prev_pc = NO_PC
			}

		case 0x0e: // br_table
			tcnt := r_u32(&r) or_return
			if tcnt >= MAX_BR_TABLE_ENTRIES { return false }
			stored := tcnt + 1
			if is_unreach {
				for k: u32 = 0; k < stored; k += 1 {
					d := r_u32(&r) or_return
					if d >= ctrl_count { return false }
				}
			} else {
				pop_val(&height, base_h) or_return
				if br_table_count + stored > MAX_BR_TABLE_ENTRIES { return false }
				toff := br_table_count
				for k: u32 = 0; k < stored; k += 1 {
					depth := r_u32(&r) or_return
					if depth >= ctrl_count { return false }
					t := &dec_ctrls[ctrl_count - 1 - depth]
					arity := t.kind == .Loop ? u32(0) : u32(t.result_arity)
					if height < t.stack_height + arity { return false }
					drop := height - t.stack_height - arity
					if drop > 65535 { return false }
					mode: u64 = 0
					if arity == 1 { mode = t.result_is_v128 ? 2 : 1 }
					eidx := br_table_count
					br_table_count += 1
					if t.kind == .Loop {
						br_table_entries[eidx] = u64(t.start_pc_ptr) | (u64(drop) << 32) | (mode << 48)
					} else {
						br_table_entries[eidx] = u64(t.table_patch_head) | (u64(drop) << 32) | (mode << 48)
						t.table_patch_head = eidx
					}
				}
				if bb_cost > 0 { flush_charge(&bb_cost, &prev_pc) or_return }
				if tcnt > 0x00ffffff { return false }
				_ = emit_inst(.BR_TABLE, tcnt, toff) or_return
				prev_pc = NO_PC
				is_unreach = true
			}

		case 0x0f: // return
			if !is_unreach {
				ret_op: Op = .RETURN_VOID
				if ret_mode == 1 { ret_op = .RETURN_SCALAR }
				else if ret_mode == 2 { ret_op = .RETURN_V128 }
				_ = emit_inst(ret_op, bb_cost, 0) or_return
				bb_cost = 0
				prev_pc = NO_PC
				is_unreach = true
			}

		case 0x10: // call
			ci := r_u32(&r) or_return
			if ci >= func_count { return false }
			if !is_unreach {
				cft := types[funcs[ci].type_index]
				if height < base_h + u32(cft.params) { return false }
				height -= u32(cft.params)
				if cft.results == 1 {
					push_val(&height, &max_height, cft.result_type == .V128 ? 1 : 0) or_return
				}
				_ = emit_inst(.CALL, bb_cost, ci) or_return
				bb_cost = 0
				prev_pc = NO_PC
			}

		case 0x11: // call_indirect
			ti := r_u32(&r) or_return
			tbi := r_u32(&r) or_return
			if ti >= type_count || tbi != 0 || !table_defined { return false }
			if !is_unreach {
				pop_val(&height, base_h) or_return
				cft := types[ti]
				if height < base_h + u32(cft.params) { return false }
				height -= u32(cft.params)
				if cft.results == 1 {
					push_val(&height, &max_height, cft.result_type == .V128 ? 1 : 0) or_return
				}
				_ = emit_inst(.CALL_INDIRECT, bb_cost, ti) or_return
				bb_cost = 0
				prev_pc = NO_PC
			}

		case 0x1a: // drop
			if !is_unreach {
				pop_val(&height, base_h) or_return
				prev_pc = emit_inst(.DROP, 0, 0) or_return
			}

		case 0x1b: // select
			if !is_unreach {
				pop_val(&height, base_h) or_return
				pop_val(&height, base_h) or_return
				if height <= base_h { return false }
				is_v := dec_stack_v128[height - 1] != 0
				prev_pc = emit_inst(is_v ? .SELECT_V128 : .SELECT, 0, 0) or_return
			}

		case 0x20: // local.get
			li := r_u32(&r) or_return
			if li >= local_count { return false }
			if !is_unreach {
				is_v := dec_local_types[li] == .V128
				push_val(&height, &max_height, is_v ? 1 : 0) or_return
				loff := li * 8
				if !is_v && prev_pc != NO_PC && Op(code[prev_pc].op_aux & 0xff) == .LOCAL_GET {
					prev_loff := code[prev_pc].imm
					code[prev_pc] = make_inst(.LOCAL_GET2, prev_loff, loff)
					prev_pc = NO_PC
					continue
				}
				prev_pc = emit_inst(is_v ? .LOCAL_GET_V128 : .LOCAL_GET, 0, loff) or_return
			}

		case 0x21: // local.set
			li := r_u32(&r) or_return
			if li >= local_count { return false }
			if !is_unreach {
				pop_val(&height, base_h) or_return
				is_v := dec_local_types[li] == .V128
				prev_pc = emit_inst(is_v ? .LOCAL_SET_V128 : .LOCAL_SET, 0, li * 8) or_return
			}

		case 0x22: // local.tee
			li := r_u32(&r) or_return
			if li >= local_count { return false }
			if !is_unreach {
				if height <= base_h { return false }
				is_v := dec_local_types[li] == .V128
				prev_pc = emit_inst(is_v ? .LOCAL_TEE_V128 : .LOCAL_TEE, 0, li * 8) or_return
			}

		case 0x23: // global.get
			gi := r_u32(&r) or_return
			if gi >= global_count { return false }
			if !is_unreach {
				is_v := global_meta[gi].val_type == .V128
				push_val(&height, &max_height, is_v ? 1 : 0) or_return
				if is_v {
					prev_pc = emit_inst(.GLOBAL_GET_V128, 0, gi) or_return
				} else {
					prev_pc = emit_inst(.GLOBAL_GET, 0, u32(uintptr(&globals_lo[gi]))) or_return
				}
			}

		case 0x24: // global.set
			gi := r_u32(&r) or_return
			if gi >= global_count || !global_meta[gi].mutable { return false }
			if !is_unreach {
				pop_val(&height, base_h) or_return
				is_v := global_meta[gi].val_type == .V128
				if is_v {
					prev_pc = emit_inst(.GLOBAL_SET_V128, 0, gi) or_return
				} else {
					prev_pc = emit_inst(.GLOBAL_SET, 0, u32(uintptr(&globals_lo[gi]))) or_return
				}
			}

		case 0x28 ..= 0x35: // loads
			_ = r_u32(&r) or_return
			off := r_u32(&r) or_return
			if !is_unreach {
				pop_val(&height, base_h) or_return
				push_val(&height, &max_height, 0) or_return
				lop: Op
				switch op {
				case 0x28, 0x2a: lop = .I32_LOAD
				case 0x29, 0x2b: lop = .I64_LOAD
				case 0x2c:       lop = .I32_LOAD8_S
				case 0x2d:       lop = .I32_LOAD8_U
				case 0x2e:       lop = .I32_LOAD16_S
				case 0x2f:       lop = .I32_LOAD16_U
				case 0x30:       lop = .I64_LOAD8_S
				case 0x31:       lop = .I64_LOAD8_U
				case 0x32:       lop = .I64_LOAD16_S
				case 0x33:       lop = .I64_LOAD16_U
				case 0x34:       lop = .I64_LOAD32_S
				case 0x35:       lop = .I64_LOAD32_U
				}
				if prev_pc != NO_PC && (lop == .I32_LOAD || lop == .I32_LOAD8_U) &&
					Op(code[prev_pc].op_aux & 0xff) == .LOCAL_GET {
					loff := code[prev_pc].imm
					fused: Op = lop == .I32_LOAD ? .LOCAL_GET_I32_LOAD : .LOCAL_GET_I32_LOAD8_U
					code[prev_pc] = make_inst(fused, loff, off)
					prev_pc = NO_PC
					continue
				}
				prev_pc = emit_inst(lop, 0, off) or_return
			}

		case 0x36 ..= 0x3e: // stores
			_ = r_u32(&r) or_return
			off := r_u32(&r) or_return
			if !is_unreach {
				pop_val(&height, base_h) or_return
				pop_val(&height, base_h) or_return
				sop: Op
				switch op {
				case 0x36, 0x38: sop = .I32_STORE
				case 0x37, 0x39: sop = .I64_STORE
				case 0x3a, 0x3c: sop = .I32_STORE8
				case 0x3b, 0x3d: sop = .I32_STORE16
				case 0x3e:       sop = .I64_STORE32
				}
				prev_pc = emit_inst(sop, 0, off) or_return
			}

		case 0x3f: // memory.size
			if (r_byte(&r) or_return) != 0 { return false }
			if !is_unreach {
				push_val(&height, &max_height, 0) or_return
				prev_pc = emit_inst(.MEMORY_SIZE, 0, 0) or_return
			}

		case 0x40: // memory.grow
			return false

		case 0x41: // i32.const
			v := u32(r_s32(&r) or_return)
			if !is_unreach {
				push_val(&height, &max_height, 0) or_return
				if prev_pc != NO_PC && Op(code[prev_pc].op_aux & 0xff) == .LOCAL_GET {
					loff := code[prev_pc].imm
					code[prev_pc] = make_inst(.LOCAL_GET_I32_CONST, loff, v)
					// Keep prev_pc live so a following add/rotl/shr_u/and can fuse 3-in-1!
					continue
				}
				prev_pc = emit_inst(.I32_CONST, 0, v) or_return
			}

		case 0x42: // i64.const
			v := u64(r_s64(&r) or_return)
			if !is_unreach {
				push_val(&height, &max_height, 0) or_return
				if const64_count >= MAX_CONST64 { return false }
				ci := const64_count
				const64_pool[ci] = v
				const64_count += 1
				prev_pc = emit_inst(.I64_CONST, 0, u32(uintptr(&const64_pool[ci]))) or_return
			}

		case 0x43: // f32.const
			v := r_fixed_u32(&r) or_return
			if !is_unreach {
				push_val(&height, &max_height, 0) or_return
				prev_pc = emit_inst(.I32_CONST, 0, v) or_return
			}

		case 0x44: // f64.const
			v := r_fixed_u64(&r) or_return
			if !is_unreach {
				push_val(&height, &max_height, 0) or_return
				if const64_count >= MAX_CONST64 { return false }
				ci := const64_count
				const64_pool[ci] = v
				const64_count += 1
				prev_pc = emit_inst(.I64_CONST, 0, u32(uintptr(&const64_pool[ci]))) or_return
			}

		case 0x45, 0x50, 0x67..=0x69, 0x79..=0x7b, 0xa7, 0xac, 0xad, 0xc0..=0xc4:
			if !is_unreach {
				if height <= base_h { return false }
				dec_stack_v128[height - 1] = 0
				uop: Op
				switch op {
				case 0x45: uop = .I32_EQZ
				case 0x50: uop = .I64_EQZ
				case 0x67: uop = .I32_CLZ
				case 0x68: uop = .I32_CTZ
				case 0x69: uop = .I32_POPCNT
				case 0x79: uop = .I64_CLZ
				case 0x7a: uop = .I64_CTZ
				case 0x7b: uop = .I64_POPCNT
				case 0xa7: uop = .I32_WRAP_I64
				case 0xac: uop = .I64_EXTEND_I32_S
				case 0xad: uop = .I64_EXTEND_I32_U
				case 0xc0: uop = .I32_EXTEND8_S
				case 0xc1: uop = .I32_EXTEND16_S
				case 0xc2: uop = .I64_EXTEND8_S
				case 0xc3: uop = .I64_EXTEND16_S
				case 0xc4: uop = .I64_EXTEND32_S
				}
				prev_pc = emit_inst(uop, 0, 0) or_return
			}

		case 0x46..=0x4f, 0x51..=0x5a, 0x6a..=0x78, 0x7c..=0x8a:
			if !is_unreach {
				pop_val(&height, base_h) or_return
				if height <= base_h { return false }
				dec_stack_v128[height - 1] = 0

				if prev_pc != NO_PC {
					prev_op := Op(code[prev_pc].op_aux & 0xff)
					if prev_op == .I32_CONST {
						imm := code[prev_pc].imm
						switch op {
						case 0x6a: code[prev_pc] = make_inst(.I32_ADD_IMM, 0, imm); prev_pc = NO_PC; continue
						case 0x6b: code[prev_pc] = make_inst(.I32_SUB_IMM, 0, imm); prev_pc = NO_PC; continue
						case 0x71: code[prev_pc] = make_inst(.I32_AND_IMM, 0, imm); prev_pc = NO_PC; continue
						case 0x74: code[prev_pc] = make_inst(.I32_SHL_IMM, 0, imm & 31); prev_pc = NO_PC; continue
						case 0x76: code[prev_pc] = make_inst(.I32_SHR_U_IMM, 0, imm & 31); prev_pc = NO_PC; continue
						case 0x77: code[prev_pc] = make_inst(.I32_ROTL_IMM, 0, imm & 31); prev_pc = NO_PC; continue
						case 0x78: code[prev_pc] = make_inst(.I32_ROTR_IMM, 0, imm & 31); prev_pc = NO_PC; continue
						}
					} else if prev_op == .LOCAL_GET_I32_CONST {
						loff := code[prev_pc].op_aux >> 8
						imm := code[prev_pc].imm
						switch op {
						case 0x6a: code[prev_pc] = make_inst(.LOCAL_GET_I32_ADD_IMM, loff, imm); prev_pc = NO_PC; continue
						case 0x71: code[prev_pc] = make_inst(.LOCAL_GET_I32_AND_IMM, loff, imm); prev_pc = NO_PC; continue
						case 0x76: code[prev_pc] = make_inst(.LOCAL_GET_I32_SHR_U_IMM, loff, imm & 31); prev_pc = NO_PC; continue
						case 0x77: code[prev_pc] = make_inst(.LOCAL_GET_I32_ROTL_IMM, loff, imm & 31); prev_pc = NO_PC; continue
						}
					} else if prev_op == .LOCAL_GET {
						loff := code[prev_pc].imm
						switch op {
						case 0x6a: code[prev_pc] = make_inst(.I32_ADD_LOCAL, 0, loff); prev_pc = NO_PC; continue
						case 0x71: code[prev_pc] = make_inst(.I32_AND_LOCAL, 0, loff); prev_pc = NO_PC; continue
						case 0x72: code[prev_pc] = make_inst(.I32_OR_LOCAL, 0, loff); prev_pc = NO_PC; continue
						case 0x73: code[prev_pc] = make_inst(.I32_XOR_LOCAL, 0, loff); prev_pc = NO_PC; continue
						}
					}
				}

				bop: Op
				switch op {
				case 0x46: bop = .I32_EQ
				case 0x47: bop = .I32_NE
				case 0x48: bop = .I32_LT_S
				case 0x49: bop = .I32_LT_U
				case 0x4a: bop = .I32_GT_S
				case 0x4b: bop = .I32_GT_U
				case 0x4c: bop = .I32_LE_S
				case 0x4d: bop = .I32_LE_U
				case 0x4e: bop = .I32_GE_S
				case 0x4f: bop = .I32_GE_U
				case 0x51: bop = .I64_EQ
				case 0x52: bop = .I64_NE
				case 0x53: bop = .I64_LT_S
				case 0x54: bop = .I64_LT_U
				case 0x55: bop = .I64_GT_S
				case 0x56: bop = .I64_GT_U
				case 0x57: bop = .I64_LE_S
				case 0x58: bop = .I64_LE_U
				case 0x59: bop = .I64_GE_S
				case 0x5a: bop = .I64_GE_U
				case 0x6a: bop = .I32_ADD
				case 0x6b: bop = .I32_SUB
				case 0x6c: bop = .I32_MUL
				case 0x6d: bop = .I32_DIV_S
				case 0x6e: bop = .I32_DIV_U
				case 0x6f: bop = .I32_REM_S
				case 0x70: bop = .I32_REM_U
				case 0x71: bop = .I32_AND
				case 0x72: bop = .I32_OR
				case 0x73: bop = .I32_XOR
				case 0x74: bop = .I32_SHL
				case 0x75: bop = .I32_SHR_S
				case 0x76: bop = .I32_SHR_U
				case 0x77: bop = .I32_ROTL
				case 0x78: bop = .I32_ROTR
				case 0x7c: bop = .I64_ADD
				case 0x7d: bop = .I64_SUB
				case 0x7e: bop = .I64_MUL
				case 0x7f: bop = .I64_DIV_S
				case 0x80: bop = .I64_DIV_U
				case 0x81: bop = .I64_REM_S
				case 0x82: bop = .I64_REM_U
				case 0x83: bop = .I64_AND
				case 0x84: bop = .I64_OR
				case 0x85: bop = .I64_XOR
				case 0x86: bop = .I64_SHL
				case 0x87: bop = .I64_SHR_S
				case 0x88: bop = .I64_SHR_U
				case 0x89: bop = .I64_ROTL
				case 0x8a: bop = .I64_ROTR
				}
				prev_pc = emit_inst(bop, 0, 0) or_return
			}

		case 0x8b..=0x91, 0x99..=0x9f, 0xa8..=0xab, 0xae..=0xbf:
			if !is_unreach {
				if height <= base_h { return false }
				dec_stack_v128[height - 1] = 0
				prev_pc = emit_inst(.FLOAT_OP, 0, u32(op)) or_return
			}

		case 0x5b..=0x66, 0x92..=0x98, 0xa0..=0xa6:
			if !is_unreach {
				pop_val(&height, base_h) or_return
				if height <= base_h { return false }
				dec_stack_v128[height - 1] = 0
				prev_pc = emit_inst(.FLOAT_OP, 0, u32(op)) or_return
			}

		case 0xfc:
			sub := r_u32(&r) or_return
			switch sub {
			case 0 ..= 7:
				if !is_unreach {
					if height <= base_h { return false }
					dec_stack_v128[height - 1] = 0
					prev_pc = emit_inst(.TRUNC_SAT, 0, sub) or_return
				}
			case 10:
				if (r_u32(&r) or_return) != 0 { return false }
				if (r_u32(&r) or_return) != 0 { return false }
				if !is_unreach {
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
					prev_pc = emit_inst(.MEMORY_COPY, 0, 0) or_return
				}
			case 11:
				if (r_u32(&r) or_return) != 0 { return false }
				if !is_unreach {
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
					prev_pc = emit_inst(.MEMORY_FILL, 0, 0) or_return
				}
			case: return false
			}

		case 0xfd:
			sub := r_u32(&r) or_return
			if sub > 255 { return false }
			imm: u32 = 0
			lane: u32 = 0
			switch sub {
			case 0 ..= 11, 92, 93:
				_ = r_u32(&r) or_return
				imm = r_u32(&r) or_return
			case 12, 13:
				imm = r_skip(&r, 16) or_return
			case 21 ..= 34:
				lane = u32(r_byte(&r) or_return)
			case 84 ..= 91:
				_ = r_u32(&r) or_return
				imm = r_u32(&r) or_return
				lane = u32(r_byte(&r) or_return)
			case 14 ..= 20, 35 ..= 83, 94 ..= 255:
			case: return false
			}
			if !is_unreach {
				switch sub {
				case 12:
					push_val(&height, &max_height, 1) or_return
				case 0, 7, 93, 15, 16, 17, 77, 135:
					if height <= base_h { return false }
					dec_stack_v128[height - 1] = 1
				case 21, 22, 25, 31, 83, 99, 100:
					if height <= base_h { return false }
					dec_stack_v128[height - 1] = 0
				case 11, 88:
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
				case 13, 14, 23, 28, 35, 36, 38, 40, 42, 44,
				     78, 79, 80, 81, 84, 110, 113, 119, 121,
				     141, 151, 171, 173, 228, 229, 230:
					pop_val(&height, base_h) or_return
					if height <= base_h { return false }
					dec_stack_v128[height - 1] = 1
				case 82:
					pop_val(&height, base_h) or_return
					pop_val(&height, base_h) or_return
					if height <= base_h { return false }
					dec_stack_v128[height - 1] = 1
				case:
					prev_pc = emit_inst(.TRAP, 0, 0) or_return
					continue
				}
				prev_pc = emit_inst(.SIMD_OP, sub | (lane << 12), imm) or_return
			}

		case:
			return false
		}
	}
}

// ---------------------------------------------------------------------------
// Out-of-line cold execution helpers

same_func_type :: #force_no_inline proc "contextless" (a_idx, b_idx: u32) -> bool {
	if a_idx == b_idx { return true }
	if a_idx >= type_count || b_idx >= type_count { return false }
	a := types[a_idx]
	b := types[b_idx]
	if a.params != b.params || a.results != b.results { return false }
	if a.results == 1 && a.result_type != b.result_type { return false }
	for i: u32 = 0; i < u32(a.params); i += 1 {
		if type_params[a.param_offset + i] != type_params[b.param_offset + i] {
			return false
		}
	}
	return true
}

exec_mem_copy :: #force_no_inline proc "contextless" (dst, src, n: u32) -> bool {
	if u64(dst) + u64(n) > u64(mem_size) || u64(src) + u64(n) > u64(mem_size) { return false }
	if n == 0 { return true }
	intrinsics.mem_copy(&target_mem[dst], &target_mem[src], int(n))
	mark_dirty_range(dst, n)
	return true
}

exec_mem_fill :: #force_no_inline proc "contextless" (dst, val, n: u32) -> bool {
	if u64(dst) + u64(n) > u64(mem_size) { return false }
	if n == 0 { return true }
	b := u8(val)
	if b == 0 {
		intrinsics.mem_zero(&target_mem[dst], int(n))
	} else {
		Vec16 :: #simd[16]u8
		splat := Vec16(b)
		i: u32 = 0
		for i + 16 <= n {
			intrinsics.unaligned_store((^Vec16)(&target_mem[dst + i]), splat)
			i += 16
		}
		for i < n {
			target_mem[dst + i] = b
			i += 1
		}
	}
	mark_dirty_range(dst, n)
	return true
}

abs_f32 :: #force_inline proc "contextless" (x: f32) -> f32 { return transmute(f32)(transmute(u32)x & 0x7fffffff) }
abs_f64 :: #force_inline proc "contextless" (x: f64) -> f64 { return transmute(f64)(transmute(u64)x & 0x7fffffffffffffff) }
neg_f32 :: #force_inline proc "contextless" (x: f32) -> f32 { return transmute(f32)(transmute(u32)x ~ 0x80000000) }
neg_f64 :: #force_inline proc "contextless" (x: f64) -> f64 { return transmute(f64)(transmute(u64)x ~ 0x8000000000000000) }
copysign_f32 :: #force_inline proc "contextless" (a, b: f32) -> f32 { return transmute(f32)((transmute(u32)a & 0x7fffffff) | (transmute(u32)b & 0x80000000)) }
copysign_f64 :: #force_inline proc "contextless" (a, b: f64) -> f64 { return transmute(f64)((transmute(u64)a & 0x7fffffffffffffff) | (transmute(u64)b & 0x8000000000000000)) }

min_f32 :: proc "contextless" (a, b: f32) -> f32 {
	if a != a || b != b { return a + b }
	if a == 0 && b == 0 { return transmute(f32)(transmute(u32)a | transmute(u32)b) }
	return a < b ? a : b
}
max_f32 :: proc "contextless" (a, b: f32) -> f32 {
	if a != a || b != b { return a + b }
	if a == 0 && b == 0 { return transmute(f32)(transmute(u32)a & transmute(u32)b) }
	return a > b ? a : b
}
min_f64 :: proc "contextless" (a, b: f64) -> f64 {
	if a != a || b != b { return a + b }
	if a == 0 && b == 0 { return transmute(f64)(transmute(u64)a | transmute(u64)b) }
	return a < b ? a : b
}
max_f64 :: proc "contextless" (a, b: f64) -> f64 {
	if a != a || b != b { return a + b }
	if a == 0 && b == 0 { return transmute(f64)(transmute(u64)a & transmute(u64)b) }
	return a > b ? a : b
}

nearest_f32 :: proc "contextless" (x: f32) -> f32 {
	if (transmute(u32)x & 0x7f800000) == 0x7f800000 || x == 0 { return x }
	lo := math.floor(x)
	frac := x - lo
	res := lo
	if frac > 0.5 || (frac == 0.5 && (i64(lo) & 1) != 0) { res = lo + 1 }
	return res == 0 ? copysign_f32(res, x) : res
}

nearest_f64 :: proc "contextless" (x: f64) -> f64 {
	if (transmute(u64)x & 0x7ff0000000000000) == 0x7ff0000000000000 || x == 0 { return x }
	lo := math.floor(x)
	frac := x - lo
	res := lo
	if frac > 0.5 || (frac == 0.5 && (i64(lo) & 1) != 0) { res = lo + 1 }
	return res == 0 ? copysign_f64(res, x) : res
}

exec_float :: #force_no_inline proc "contextless" (op: u32, sp_in: uintptr) -> uintptr {
	sp := sp_in
	switch op {
	case 0x5b ..= 0x60:
		sp -= 8
		a := (^f32)(sp)^
		b := (^f32)(sp + 8)^
		r: bool
		switch op {
		case 0x5b: r = a == b
		case 0x5c: r = a != b
		case 0x5d: r = a < b
		case 0x5e: r = a > b
		case 0x5f: r = a <= b
		case 0x60: r = a >= b
		}
		(^u32)(sp)^ = r ? 1 : 0
	case 0x61 ..= 0x66:
		sp -= 8
		a := (^f64)(sp)^
		b := (^f64)(sp + 8)^
		r: bool
		switch op {
		case 0x61: r = a == b
		case 0x62: r = a != b
		case 0x63: r = a < b
		case 0x64: r = a > b
		case 0x65: r = a <= b
		case 0x66: r = a >= b
		}
		(^u32)(sp)^ = r ? 1 : 0
	case 0x8b ..= 0x91:
		x := (^f32)(sp)^
		r: f32
		switch op {
		case 0x8b: r = abs_f32(x)
		case 0x8c: r = neg_f32(x)
		case 0x8d: r = math.ceil(x)
		case 0x8e: r = math.floor(x)
		case 0x8f: r = math.trunc(x)
		case 0x90: r = nearest_f32(x)
		case 0x91: r = intrinsics.sqrt(x)
		}
		(^f32)(sp)^ = r
	case 0x92 ..= 0x98:
		sp -= 8
		a := (^f32)(sp)^
		b := (^f32)(sp + 8)^
		r: f32
		switch op {
		case 0x92: r = a + b
		case 0x93: r = a - b
		case 0x94: r = a * b
		case 0x95: r = a / b
		case 0x96: r = min_f32(a, b)
		case 0x97: r = max_f32(a, b)
		case 0x98: r = copysign_f32(a, b)
		}
		(^f32)(sp)^ = r
	case 0x99 ..= 0x9f:
		x := (^f64)(sp)^
		r: f64
		switch op {
		case 0x99: r = abs_f64(x)
		case 0x9a: r = neg_f64(x)
		case 0x9b: r = math.ceil(x)
		case 0x9c: r = math.floor(x)
		case 0x9d: r = math.trunc(x)
		case 0x9e: r = nearest_f64(x)
		case 0x9f: r = intrinsics.sqrt(x)
		}
		(^f64)(sp)^ = r
	case 0xa0 ..= 0xa6:
		sp -= 8
		a := (^f64)(sp)^
		b := (^f64)(sp + 8)^
		r: f64
		switch op {
		case 0xa0: r = a + b
		case 0xa1: r = a - b
		case 0xa2: r = a * b
		case 0xa3: r = a / b
		case 0xa4: r = min_f64(a, b)
		case 0xa5: r = max_f64(a, b)
		case 0xa6: r = copysign_f64(a, b)
		}
		(^f64)(sp)^ = r
	case 0xa8:
		x := (^f32)(sp)^
		if x != x || x < -2147483648.0 || x >= 2147483648.0 { return 0 }
		(^i32)(sp)^ = i32(x)
	case 0xa9:
		x := (^f32)(sp)^
		if x != x || x <= -1.0 || x >= 4294967296.0 { return 0 }
		(^u32)(sp)^ = u32(x)
	case 0xaa:
		x := (^f64)(sp)^
		if x != x || x <= -2147483649.0 || x >= 2147483648.0 { return 0 }
		(^i32)(sp)^ = i32(x)
	case 0xab:
		x := (^f64)(sp)^
		if x != x || x <= -1.0 || x >= 4294967296.0 { return 0 }
		(^u32)(sp)^ = u32(x)
	case 0xae:
		x := (^f32)(sp)^
		if x != x || x < -9223372036854775808.0 || x >= 9223372036854775808.0 { return 0 }
		(^i64)(sp)^ = i64(x)
	case 0xaf:
		x := (^f32)(sp)^
		if x != x || x <= -1.0 || x >= 18446744073709551616.0 { return 0 }
		(^u64)(sp)^ = u64(x)
	case 0xb0:
		x := (^f64)(sp)^
		if x != x || x < -9223372036854775808.0 || x >= 9223372036854775808.0 { return 0 }
		(^i64)(sp)^ = i64(x)
	case 0xb1:
		x := (^f64)(sp)^
		if x != x || x <= -1.0 || x >= 18446744073709551616.0 { return 0 }
		(^u64)(sp)^ = u64(x)
	case 0xb2: (^f32)(sp)^ = f32((^i32)(sp)^)
	case 0xb3: (^f32)(sp)^ = f32((^u32)(sp)^)
	case 0xb4: (^f32)(sp)^ = f32((^i64)(sp)^)
	case 0xb5: (^f32)(sp)^ = f32((^u64)(sp)^)
	case 0xb6: (^f32)(sp)^ = f32((^f64)(sp)^)
	case 0xb7: (^f64)(sp)^ = f64((^i32)(sp)^)
	case 0xb8: (^f64)(sp)^ = f64((^u32)(sp)^)
	case 0xb9: (^f64)(sp)^ = f64((^i64)(sp)^)
	case 0xba: (^f64)(sp)^ = f64((^u64)(sp)^)
	case 0xbb: (^f64)(sp)^ = f64((^f32)(sp)^)
	case 0xbc, 0xbe, 0xbd, 0xbf:
	case: return 0
	}
	return sp
}

exec_trunc_sat :: #force_no_inline proc "contextless" (sub: u32, sp: uintptr) {
	switch sub {
	case 0:
		x := (^f32)(sp)^
		r: i32
		if x != x { r = 0 }
		else if x <= -2147483648.0 { r = min(i32) }
		else if x >= 2147483648.0 { r = max(i32) }
		else { r = i32(x) }
		(^i32)(sp)^ = r
	case 1:
		x := (^f32)(sp)^
		r: u32
		if x != x || x <= 0.0 { r = 0 }
		else if x >= 4294967296.0 { r = max(u32) }
		else { r = u32(x) }
		(^u32)(sp)^ = r
	case 2:
		x := (^f64)(sp)^
		r: i32
		if x != x { r = 0 }
		else if x <= -2147483648.0 { r = min(i32) }
		else if x >= 2147483648.0 { r = max(i32) }
		else { r = i32(x) }
		(^i32)(sp)^ = r
	case 3:
		x := (^f64)(sp)^
		r: u32
		if x != x || x <= 0.0 { r = 0 }
		else if x >= 4294967296.0 { r = max(u32) }
		else { r = u32(x) }
		(^u32)(sp)^ = r
	case 4:
		x := (^f32)(sp)^
		r: i64
		if x != x { r = 0 }
		else if x <= -9223372036854775808.0 { r = min(i64) }
		else if x >= 9223372036854775808.0 { r = max(i64) }
		else { r = i64(x) }
		(^i64)(sp)^ = r
	case 5:
		x := (^f32)(sp)^
		r: u64
		if x != x || x <= 0.0 { r = 0 }
		else if x >= 18446744073709551616.0 { r = max(u64) }
		else { r = u64(x) }
		(^u64)(sp)^ = r
	case 6:
		x := (^f64)(sp)^
		r: i64
		if x != x { r = 0 }
		else if x <= -9223372036854775808.0 { r = min(i64) }
		else if x >= 9223372036854775808.0 { r = max(i64) }
		else { r = i64(x) }
		(^i64)(sp)^ = r
	case 7:
		x := (^f64)(sp)^
		r: u64
		if x != x || x <= 0.0 { r = 0 }
		else if x >= 18446744073709551616.0 { r = max(u64) }
		else { r = u64(x) }
		(^u64)(sp)^ = r
	}
}

Vec16U8 :: #simd[16]u8
Vec8U16 :: #simd[8]u16
Vec4U32 :: #simd[4]u32
Vec4F32 :: #simd[4]f32

load_v128_ptr :: #force_inline proc "contextless" (p: uintptr) -> Vec16U8 {
	pair := [2]u64{(^u64)(p)^, (^u64)(p + STACK_HI_OFFSET)^}
	return transmute(Vec16U8)pair
}

store_v128_ptr :: #force_inline proc "contextless" (p: uintptr, v: Vec16U8) {
	pair := transmute([2]u64)v
	(^u64)(p)^ = pair[0]
	(^u64)(p + STACK_HI_OFFSET)^ = pair[1]
}

exec_simd :: #force_no_inline proc "contextless" (aux, imm: u32, sp_in: uintptr) -> uintptr {
	sub := aux & 0xfff
	lane := aux >> 12
	sp := sp_in

	switch sub {
	case 0: // v128.load
		addr := (^u32)(sp)^
		eff := u64(addr) + u64(imm)
		if eff + 16 > u64(mem_size) { return 0 }
		store_v128_ptr(sp, intrinsics.unaligned_load((^Vec16U8)(&target_mem[u32(eff)])))
	case 7: // v128.load8_splat
		addr := (^u32)(sp)^
		eff := u64(addr) + u64(imm)
		if eff >= u64(mem_size) { return 0 }
		store_v128_ptr(sp, Vec16U8(target_mem[u32(eff)]))
	case 11: // v128.store
		sp -= 16
		v := load_v128_ptr(sp + 16)
		addr := (^u32)(sp + 8)^
		eff := u64(addr) + u64(imm)
		if eff + 16 > u64(mem_size) { return 0 }
		e := u32(eff)
		intrinsics.unaligned_store((^Vec16U8)(&target_mem[e]), v)
		dirty_pages[e >> 16] = 1
		dirty_pages[(e + 15) >> 16] = 1
	case 12: // v128.const
		sp += 8
		store_v128_ptr(sp, intrinsics.unaligned_load((^Vec16U8)(&mod_data[imm])))
	case 13: // i8x16.shuffle
		sp -= 8
		lb := transmute([16]u8)load_v128_ptr(sp)
		rb := transmute([16]u8)load_v128_ptr(sp + 8)
		out: [16]u8
		for k: u32 = 0; k < 16; k += 1 {
			sel := mod_data[imm + k]
			if sel >= 32 { return 0 }
			out[k] = sel < 16 ? lb[sel] : rb[sel - 16]
		}
		store_v128_ptr(sp, transmute(Vec16U8)out)
	case 14: // i8x16.swizzle
		sp -= 8
		tb := transmute([16]u8)load_v128_ptr(sp)
		ib := transmute([16]u8)load_v128_ptr(sp + 8)
		out: [16]u8
		for k := 0; k < 16; k += 1 {
			idx := ib[k]
			out[k] = idx < 16 ? tb[idx] : 0
		}
		store_v128_ptr(sp, transmute(Vec16U8)out)
	case 15:
		store_v128_ptr(sp, Vec16U8((^u8)(sp)^))
	case 16:
		store_v128_ptr(sp, transmute(Vec16U8)Vec8U16((^u16)(sp)^))
	case 17:
		store_v128_ptr(sp, transmute(Vec16U8)Vec4U32((^u32)(sp)^))
	case 21:
		if lane >= 16 { return 0 }
		b := (transmute([16]u8)load_v128_ptr(sp))[lane]
		(^i32)(sp)^ = i32(i8(b))
	case 22:
		if lane >= 16 { return 0 }
		b := (transmute([16]u8)load_v128_ptr(sp))[lane]
		(^u32)(sp)^ = u32(b)
	case 23:
		if lane >= 16 { return 0 }
		sp -= 8
		arr := transmute([16]u8)load_v128_ptr(sp)
		arr[lane] = (^u8)(sp + 8)^
		store_v128_ptr(sp, transmute(Vec16U8)arr)
	case 25:
		if lane >= 8 { return 0 }
		w := (transmute([8]u16)load_v128_ptr(sp))[lane]
		(^u32)(sp)^ = u32(w)
	case 28:
		if lane >= 4 { return 0 }
		sp -= 8
		arr := transmute([4]u32)load_v128_ptr(sp)
		arr[lane] = (^u32)(sp + 8)^
		store_v128_ptr(sp, transmute(Vec16U8)arr)
	case 31:
		if lane >= 4 { return 0 }
		w := (transmute([4]u32)load_v128_ptr(sp))[lane]
		(^u32)(sp)^ = w
	case 35:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_eq(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 36:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_ne(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 38:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_lt(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 40:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_gt(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 42:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_le(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 44:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_lanes_ge(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 77:
		(^u64)(sp)^ = ~(^u64)(sp)^
		(^u64)(sp + STACK_HI_OFFSET)^ = ~(^u64)(sp + STACK_HI_OFFSET)^
	case 78:
		sp -= 8
		(^u64)(sp)^ &= (^u64)(sp + 8)^
		(^u64)(sp + STACK_HI_OFFSET)^ &= (^u64)(sp + 8 + STACK_HI_OFFSET)^
	case 79:
		sp -= 8
		(^u64)(sp)^ &= ~(^u64)(sp + 8)^
		(^u64)(sp + STACK_HI_OFFSET)^ &= ~(^u64)(sp + 8 + STACK_HI_OFFSET)^
	case 80:
		sp -= 8
		(^u64)(sp)^ |= (^u64)(sp + 8)^
		(^u64)(sp + STACK_HI_OFFSET)^ |= (^u64)(sp + 8 + STACK_HI_OFFSET)^
	case 81:
		sp -= 8
		(^u64)(sp)^ ~= (^u64)(sp + 8)^
		(^u64)(sp + STACK_HI_OFFSET)^ ~= (^u64)(sp + 8 + STACK_HI_OFFSET)^
	case 82:
		sp -= 16
		ll := (^u64)(sp)^;      lh := (^u64)(sp + STACK_HI_OFFSET)^
		rl := (^u64)(sp + 8)^;  rh := (^u64)(sp + 8 + STACK_HI_OFFSET)^
		ml := (^u64)(sp + 16)^; mh := (^u64)(sp + 16 + STACK_HI_OFFSET)^
		(^u64)(sp)^ = (ll & ml) | (rl & ~ml)
		(^u64)(sp + STACK_HI_OFFSET)^ = (lh & mh) | (rh & ~mh)
	case 83:
		(^u32)(sp)^ = ((^u64)(sp)^ | (^u64)(sp + STACK_HI_OFFSET)^) != 0 ? 1 : 0
	case 84:
		if lane >= 16 { return 0 }
		sp -= 8
		addr := (^u32)(sp)^
		arr := transmute([16]u8)load_v128_ptr(sp + 8)
		eff := u64(addr) + u64(imm)
		if eff >= u64(mem_size) { return 0 }
		arr[lane] = target_mem[u32(eff)]
		store_v128_ptr(sp, transmute(Vec16U8)arr)
	case 88:
		if lane >= 16 { return 0 }
		sp -= 16
		addr := (^u32)(sp + 8)^
		arr := transmute([16]u8)load_v128_ptr(sp + 16)
		eff := u64(addr) + u64(imm)
		if eff >= u64(mem_size) { return 0 }
		e := u32(eff)
		target_mem[e] = arr[lane]
		dirty_pages[e >> 16] = 1
	case 93:
		addr := (^u32)(sp)^
		eff := u64(addr) + u64(imm)
		if eff + 8 > u64(mem_size) { return 0 }
		(^u64)(sp)^ = u64(intrinsics.unaligned_load((^u64le)(&target_mem[u32(eff)])))
		(^u64)(sp + STACK_HI_OFFSET)^ = 0
	case 99:
		v := load_v128_ptr(sp)
		eq0 := intrinsics.simd_lanes_eq(v, Vec16U8(0))
		(^u32)(sp)^ = intrinsics.simd_reduce_or(eq0) == 0 ? 1 : 0
	case 100:
		arr := transmute([16]u8)load_v128_ptr(sp)
		mask: u32 = 0
		for k: u32 = 0; k < 16; k += 1 {
			mask |= u32(arr[k] >> 7) << k
		}
		(^u32)(sp)^ = mask
	case 110:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_add(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 113:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_sub(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 119:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_min(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 121:
		sp -= 8; store_v128_ptr(sp, intrinsics.simd_max(load_v128_ptr(sp), load_v128_ptr(sp + 8)))
	case 135:
		arr := transmute([16]u8)load_v128_ptr(sp)
		out: [8]u16
		for k := 0; k < 8; k += 1 { out[k] = u16(i16(i8(arr[k]))) }
		store_v128_ptr(sp, transmute(Vec16U8)out)
	case 141:
		sp -= 8
		sh := (^u16)(sp + 8)^ & 15
		a := transmute(Vec8U16)load_v128_ptr(sp)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_shr(a, Vec8U16(sh)))
	case 151:
		sp -= 8
		a := transmute(Vec8U16)load_v128_ptr(sp)
		b := transmute(Vec8U16)load_v128_ptr(sp + 8)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_min(a, b))
	case 171:
		sp -= 8
		sh := (^u32)(sp + 8)^ & 31
		a := transmute(Vec4U32)load_v128_ptr(sp)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_shl(a, Vec4U32(sh)))
	case 173:
		sp -= 8
		sh := (^u32)(sp + 8)^ & 31
		a := transmute(Vec4U32)load_v128_ptr(sp)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_shr(a, Vec4U32(sh)))
	case 228:
		sp -= 8
		a := transmute(Vec4F32)load_v128_ptr(sp)
		b := transmute(Vec4F32)load_v128_ptr(sp + 8)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_add(a, b))
	case 229:
		sp -= 8
		a := transmute(Vec4F32)load_v128_ptr(sp)
		b := transmute(Vec4F32)load_v128_ptr(sp + 8)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_sub(a, b))
	case 230:
		sp -= 8
		a := transmute(Vec4F32)load_v128_ptr(sp)
		b := transmute(Vec4F32)load_v128_ptr(sp + 8)
		store_v128_ptr(sp, transmute(Vec16U8)intrinsics.simd_mul(a, b))
	case:
		return 0
	}

	return sp
}

// ---------------------------------------------------------------------------
// Hot Interpreter Dispatch Loop (top-of-stack pointer `sp`, lazy `cur.imm`)

run_function :: #force_no_inline proc "contextless" (entry_func: u32, arg0: u64, init_budget: i32) -> bool {
	ef := &funcs[entry_func]
	if ef.first_pc_ptr == 0 {
		if !decode_function(entry_func) { return false }
	}
	stack_base := uintptr(&stacks.lo[1])
	stack_end := stack_base + MAX_STACK * 8
	if uintptr(ef.local_bytes) + uintptr(ef.max_stack_bytes) > MAX_STACK * 8 { return false }

	(^u64)(stack_base)^ = arg0
	for p := stack_base + uintptr(ef.param_bytes); p < stack_base + uintptr(ef.local_bytes); p += 8 {
		(^u64)(p)^ = 0
	}
	if ef.has_v128_locals {
		(^u64)(stack_base + STACK_HI_OFFSET)^ = 0
		for p := stack_base + uintptr(ef.param_bytes); p < stack_base + uintptr(ef.local_bytes); p += 8 {
			(^u64)(p + STACK_HI_OFFSET)^ = 0
		}
	}

	pc := ef.first_pc_ptr
	fp := stack_base
	sp := stack_base + uintptr(ef.local_bytes) - 8
	frame_depth: u32 = 0
	budget := init_budget
	msize := u64(mem_size)
	msize_m2 := msize - 2
	msize_m4 := msize - 4
	msize_m8 := msize - 8
	mp := raw_data(target_mem[:])
	dp := raw_data(dirty_pages[:])

	for {
		cur := (^Inst)(pc)
		pc += 8

		switch Op((^u8)(cur)^) {
		case .LOCAL_GET:
			sp += 8
			(^u64)(sp)^ = (^u64)(fp + uintptr(cur.imm))^

		case .LOCAL_GET2:
			(^u64)(sp + 8)^ = (^u64)(fp + uintptr(cur.op_aux >> 8))^
			(^u64)(sp + 16)^ = (^u64)(fp + uintptr(cur.imm))^
			sp += 16

		case .LOCAL_SET:
			(^u64)(fp + uintptr(cur.imm))^ = (^u64)(sp)^
			sp -= 8

		case .LOCAL_TEE:
			(^u64)(fp + uintptr(cur.imm))^ = (^u64)(sp)^

		case .I32_CONST:
			sp += 8
			(^u32)(sp)^ = cur.imm

		case .LOCAL_GET_I32_CONST:
			(^u64)(sp + 8)^ = (^u64)(fp + uintptr(cur.op_aux >> 8))^
			(^u32)(sp + 16)^ = cur.imm
			sp += 16

		case .LOCAL_GET_I32_ADD_IMM:
			sp += 8
			(^u32)(sp)^ = (^u32)(fp + uintptr(cur.op_aux >> 8))^ + cur.imm

		case .LOCAL_GET_I32_AND_IMM:
			sp += 8
			(^u32)(sp)^ = (^u32)(fp + uintptr(cur.op_aux >> 8))^ & cur.imm

		case .LOCAL_GET_I32_ROTL_IMM:
			sp += 8
			a := (^u32)(fp + uintptr(cur.op_aux >> 8))^
			s := cur.imm
			(^u32)(sp)^ = (a << s) | (a >> ((32 - s) & 31))

		case .LOCAL_GET_I32_SHR_U_IMM:
			sp += 8
			(^u32)(sp)^ = (^u32)(fp + uintptr(cur.op_aux >> 8))^ >> cur.imm

		case .I32_ADD:
			sp -= 8
			(^u32)(sp)^ += (^u32)(sp + 8)^

		case .I32_ADD_IMM:
			(^u32)(sp)^ += cur.imm

		case .I32_ADD_LOCAL:
			(^u32)(sp)^ += (^u32)(fp + uintptr(cur.imm))^

		case .I32_SUB:
			sp -= 8
			(^u32)(sp)^ -= (^u32)(sp + 8)^

		case .I32_SUB_IMM:
			(^u32)(sp)^ -= cur.imm

		case .I32_MUL:
			sp -= 8
			(^u32)(sp)^ *= (^u32)(sp + 8)^

		case .I32_AND:
			sp -= 8
			(^u32)(sp)^ &= (^u32)(sp + 8)^

		case .I32_AND_IMM:
			(^u32)(sp)^ &= cur.imm

		case .I32_AND_LOCAL:
			(^u32)(sp)^ &= (^u32)(fp + uintptr(cur.imm))^

		case .I32_OR:
			sp -= 8
			(^u32)(sp)^ |= (^u32)(sp + 8)^

		case .I32_OR_LOCAL:
			(^u32)(sp)^ |= (^u32)(fp + uintptr(cur.imm))^

		case .I32_XOR:
			sp -= 8
			(^u32)(sp)^ ~= (^u32)(sp + 8)^

		case .I32_XOR_LOCAL:
			(^u32)(sp)^ ~= (^u32)(fp + uintptr(cur.imm))^

		case .I32_SHL:
			sp -= 8
			(^u32)(sp)^ <<= ((^u32)(sp + 8)^ & 31)

		case .I32_SHL_IMM:
			(^u32)(sp)^ <<= cur.imm

		case .I32_SHR_S:
			sp -= 8
			(^i32)(sp)^ >>= ((^u32)(sp + 8)^ & 31)

		case .I32_SHR_U:
			sp -= 8
			(^u32)(sp)^ >>= ((^u32)(sp + 8)^ & 31)

		case .I32_SHR_U_IMM:
			(^u32)(sp)^ >>= cur.imm

		case .I32_ROTL:
			sp -= 8
			a := (^u32)(sp)^; s := (^u32)(sp + 8)^ & 31
			(^u32)(sp)^ = (a << s) | (a >> ((32 - s) & 31))

		case .I32_ROTL_IMM:
			a := (^u32)(sp)^; s := cur.imm
			(^u32)(sp)^ = (a << s) | (a >> ((32 - s) & 31))

		case .I32_ROTR:
			sp -= 8
			a := (^u32)(sp)^; s := (^u32)(sp + 8)^ & 31
			(^u32)(sp)^ = (a >> s) | (a << ((32 - s) & 31))

		case .I32_ROTR_IMM:
			a := (^u32)(sp)^; s := cur.imm
			(^u32)(sp)^ = (a >> s) | (a << ((32 - s) & 31))

		case .I32_EQZ:
			(^u32)(sp)^ = (^u32)(sp)^ == 0 ? 1 : 0

		case .I32_EQ:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ == (^u32)(sp + 8)^ ? 1 : 0

		case .I32_NE:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ != (^u32)(sp + 8)^ ? 1 : 0

		case .I32_LT_S:
			sp -= 8
			(^u32)(sp)^ = (^i32)(sp)^ < (^i32)(sp + 8)^ ? 1 : 0

		case .I32_LT_U:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ < (^u32)(sp + 8)^ ? 1 : 0

		case .I32_GT_S:
			sp -= 8
			(^u32)(sp)^ = (^i32)(sp)^ > (^i32)(sp + 8)^ ? 1 : 0

		case .I32_GT_U:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ > (^u32)(sp + 8)^ ? 1 : 0

		case .I32_LE_S:
			sp -= 8
			(^u32)(sp)^ = (^i32)(sp)^ <= (^i32)(sp + 8)^ ? 1 : 0

		case .I32_LE_U:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ <= (^u32)(sp + 8)^ ? 1 : 0

		case .I32_GE_S:
			sp -= 8
			(^u32)(sp)^ = (^i32)(sp)^ >= (^i32)(sp + 8)^ ? 1 : 0

		case .I32_GE_U:
			sp -= 8
			(^u32)(sp)^ = (^u32)(sp)^ >= (^u32)(sp + 8)^ ? 1 : 0

		// Memory loads
		case .LOCAL_GET_I32_LOAD:
			eff := u64((^u32)(fp + uintptr(cur.op_aux >> 8))^) + u64(cur.imm)
			if eff > msize_m4 { return false }
			sp += 8
			(^u32)(sp)^ = u32(intrinsics.unaligned_load((^u32le)(&mp[u32(eff)])))

		case .LOCAL_GET_I32_LOAD8_U:
			eff := u64((^u32)(fp + uintptr(cur.op_aux >> 8))^) + u64(cur.imm)
			if eff >= msize { return false }
			sp += 8
			(^u32)(sp)^ = u32(mp[u32(eff)])

		case .I32_LOAD:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m4 { return false }
			(^u32)(sp)^ = u32(intrinsics.unaligned_load((^u32le)(&mp[u32(eff)])))

		case .I64_LOAD:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m8 { return false }
			(^u64)(sp)^ = u64(intrinsics.unaligned_load((^u64le)(&mp[u32(eff)])))

		case .I32_LOAD8_U:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff >= msize { return false }
			(^u32)(sp)^ = u32(mp[u32(eff)])

		case .I32_LOAD8_S:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff >= msize { return false }
			(^i32)(sp)^ = i32(i8(mp[u32(eff)]))

		case .I32_LOAD16_U:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m2 { return false }
			(^u32)(sp)^ = u32(u16(intrinsics.unaligned_load((^u16le)(&mp[u32(eff)]))))

		case .I32_LOAD16_S:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m2 { return false }
			(^i32)(sp)^ = i32(intrinsics.unaligned_load((^i16le)(&mp[u32(eff)])))

		case .I64_LOAD8_U:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff >= msize { return false }
			(^u64)(sp)^ = u64(mp[u32(eff)])

		case .I64_LOAD8_S:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff >= msize { return false }
			(^i64)(sp)^ = i64(i8(mp[u32(eff)]))

		case .I64_LOAD16_U:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m2 { return false }
			(^u64)(sp)^ = u64(u16(intrinsics.unaligned_load((^u16le)(&mp[u32(eff)]))))

		case .I64_LOAD16_S:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m2 { return false }
			(^i64)(sp)^ = i64(intrinsics.unaligned_load((^i16le)(&mp[u32(eff)])))

		case .I64_LOAD32_U:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m4 { return false }
			(^u64)(sp)^ = u64(u32(intrinsics.unaligned_load((^u32le)(&mp[u32(eff)]))))

		case .I64_LOAD32_S:
			eff := u64((^u32)(sp)^) + u64(cur.imm)
			if eff > msize_m4 { return false }
			(^i64)(sp)^ = i64(intrinsics.unaligned_load((^i32le)(&mp[u32(eff)])))

		// Memory stores
		case .I32_STORE, .I64_STORE32:
			sp -= 16
			eff := u64((^u32)(sp + 8)^) + u64(cur.imm)
			if eff > msize_m4 { return false }
			e := u32(eff)
			intrinsics.unaligned_store((^u32le)(&mp[e]), u32le((^u32)(sp + 16)^))
			dp[e >> 16] = 1
			dp[(e + 3) >> 16] = 1

		case .I64_STORE:
			sp -= 16
			eff := u64((^u32)(sp + 8)^) + u64(cur.imm)
			if eff > msize_m8 { return false }
			e := u32(eff)
			intrinsics.unaligned_store((^u64le)(&mp[e]), u64le((^u64)(sp + 16)^))
			dp[e >> 16] = 1
			dp[(e + 7) >> 16] = 1

		case .I32_STORE8, .I64_STORE8:
			sp -= 16
			eff := u64((^u32)(sp + 8)^) + u64(cur.imm)
			if eff >= msize { return false }
			e := u32(eff)
			mp[e] = (^u8)(sp + 16)^
			dp[e >> 16] = 1

		case .I32_STORE16, .I64_STORE16:
			sp -= 16
			eff := u64((^u32)(sp + 8)^) + u64(cur.imm)
			if eff > msize_m2 { return false }
			e := u32(eff)
			intrinsics.unaligned_store((^u16le)(&mp[e]), u16le((^u16)(sp + 16)^))
			dp[e >> 16] = 1
			dp[(e + 1) >> 16] = 1

		// Branches & Control
		case .BR:
			budget -= i32(cur.op_aux >> 8)
			if budget <= 0 { return false }
			pc = uintptr(cur.imm)

		case .BR_IF:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond != 0 {
				if budget == 0 { return false }
				pc = uintptr(cur.imm)
			}

		case .BR_IF_EQZ:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond == 0 {
				if budget == 0 { return false }
				pc = uintptr(cur.imm)
			}

		case .IF_FALSE:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond == 0 {
				pc = uintptr(cur.imm)
			}

		case .BR_UNWIND:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget <= 0 { return false }
			sp -= uintptr(aux & 0xfff) << 3
			pc = uintptr(cur.imm)

		case .BR_UNWIND_1:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget <= 0 { return false }
			v := (^u64)(sp)^
			sp -= uintptr(aux & 0xfff) << 3
			(^u64)(sp)^ = v
			pc = uintptr(cur.imm)

		case .BR_UNWIND_V128:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget <= 0 { return false }
			v := (^u64)(sp)^; vh := (^u64)(sp + STACK_HI_OFFSET)^
			sp -= uintptr(aux & 0xfff) << 3
			(^u64)(sp)^ = v; (^u64)(sp + STACK_HI_OFFSET)^ = vh
			pc = uintptr(cur.imm)

		case .BR_IF_UNWIND:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond != 0 {
				if budget == 0 { return false }
				sp -= uintptr(aux & 0xfff) << 3
				pc = uintptr(cur.imm)
			}

		case .BR_IF_UNWIND_1:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond != 0 {
				if budget == 0 { return false }
				v := (^u64)(sp)^
				sp -= uintptr(aux & 0xfff) << 3
				(^u64)(sp)^ = v
				pc = uintptr(cur.imm)
			}

		case .BR_IF_UNWIND_V128:
			aux := cur.op_aux >> 8
			budget -= i32(aux >> 12)
			if budget < 0 { return false }
			cond := (^u32)(sp)^
			sp -= 8
			if cond != 0 {
				if budget == 0 { return false }
				v := (^u64)(sp)^; vh := (^u64)(sp + STACK_HI_OFFSET)^
				sp -= uintptr(aux & 0xfff) << 3
				(^u64)(sp)^ = v; (^u64)(sp + STACK_HI_OFFSET)^ = vh
				pc = uintptr(cur.imm)
			}

		case .BR_TABLE:
			budget -= 1
			if budget <= 0 { return false }
			tcnt := cur.op_aux >> 8
			sel := (^u32)(sp)^
			sp -= 8
			if sel > tcnt { sel = tcnt }
			entry := br_table_entries[cur.imm + sel]
			drop := u32((entry >> 32) & 0xffff)
			mode := u32(entry >> 48)
			if drop != 0 {
				db := uintptr(drop) << 3
				if mode == 0 {
					sp -= db
				} else if mode == 1 {
					v := (^u64)(sp)^
					sp -= db
					(^u64)(sp)^ = v
				} else {
					v := (^u64)(sp)^; vh := (^u64)(sp + STACK_HI_OFFSET)^
					sp -= db
					(^u64)(sp)^ = v; (^u64)(sp + STACK_HI_OFFSET)^ = vh
				}
			}
			pc = uintptr(u32(entry))

		case .CALL:
			budget -= i32(cur.op_aux >> 8)
			if budget <= 0 { return false }
			ci := cur.imm
			callee := &funcs[ci]
			if callee.first_pc_ptr == 0 {
				if !decode_function(ci) { return false }
			}
			if frame_depth >= MAX_FRAMES { return false }
			new_fp := sp + 8 - uintptr(callee.param_bytes)
			new_sp := new_fp + uintptr(callee.local_bytes) - 8
			if new_sp + 8 + uintptr(callee.max_stack_bytes) > stack_end { return false }
			for p := sp + 8; p <= new_sp; p += 8 { (^u64)(p)^ = 0 }
			if callee.has_v128_locals {
				for p := sp + 8; p <= new_sp; p += 8 { (^u64)(p + STACK_HI_OFFSET)^ = 0 }
			}
			frames[frame_depth] = CallFrame{prev_fp = fp, return_pc = pc}
			frame_depth += 1
			fp = new_fp
			sp = new_sp
			pc = callee.first_pc_ptr

		case .CALL_INDIRECT:
			budget -= i32(cur.op_aux >> 8)
			if budget <= 0 { return false }
			elem := (^u32)(sp)^
			sp -= 8
			if elem >= table_size { return false }
			fi := table_funcs[elem]
			if fi == NO_FUNCTION || fi >= func_count { return false }
			callee := &funcs[fi]
			if !same_func_type(cur.imm, callee.type_index) { return false }
			if callee.first_pc_ptr == 0 {
				if !decode_function(fi) { return false }
			}
			if frame_depth >= MAX_FRAMES { return false }
			new_fp := sp + 8 - uintptr(callee.param_bytes)
			new_sp := new_fp + uintptr(callee.local_bytes) - 8
			if new_sp + 8 + uintptr(callee.max_stack_bytes) > stack_end { return false }
			for p := sp + 8; p <= new_sp; p += 8 { (^u64)(p)^ = 0 }
			if callee.has_v128_locals {
				for p := sp + 8; p <= new_sp; p += 8 { (^u64)(p + STACK_HI_OFFSET)^ = 0 }
			}
			frames[frame_depth] = CallFrame{prev_fp = fp, return_pc = pc}
			frame_depth += 1
			fp = new_fp
			sp = new_sp
			pc = callee.first_pc_ptr

		case .RETURN_VOID:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			if frame_depth == 0 {
				exec_result = 0
				exec_rem_budget = budget
				return true
			}
			frame_depth -= 1
			sp = fp - 8
			fp = frames[frame_depth].prev_fp
			pc = frames[frame_depth].return_pc

		case .RETURN_SCALAR:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			val := (^u64)(sp)^
			if frame_depth == 0 {
				exec_result = val
				exec_rem_budget = budget
				return true
			}
			frame_depth -= 1
			(^u64)(fp)^ = val
			sp = fp
			fp = frames[frame_depth].prev_fp
			pc = frames[frame_depth].return_pc

		case .RETURN_V128:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }
			val := (^u64)(sp)^; vh := (^u64)(sp + STACK_HI_OFFSET)^
			if frame_depth == 0 {
				exec_result = val
				exec_rem_budget = budget
				return true
			}
			frame_depth -= 1
			(^u64)(fp)^ = val; (^u64)(fp + STACK_HI_OFFSET)^ = vh
			sp = fp
			fp = frames[frame_depth].prev_fp
			pc = frames[frame_depth].return_pc

		case .CHARGE:
			budget -= i32(cur.op_aux >> 8)
			if budget < 0 { return false }

		case .DROP:
			sp -= 8

		case .SELECT:
			sp -= 16
			if (^u32)(sp + 16)^ == 0 { (^u64)(sp)^ = (^u64)(sp + 8)^ }

		case .SELECT_V128:
			sp -= 16
			if (^u32)(sp + 16)^ == 0 {
				(^u64)(sp)^ = (^u64)(sp + 8)^
				(^u64)(sp + STACK_HI_OFFSET)^ = (^u64)(sp + 8 + STACK_HI_OFFSET)^
			}

		case .GLOBAL_GET:
			sp += 8
			(^u64)(sp)^ = (^u64)(uintptr(cur.imm))^

		case .GLOBAL_SET:
			(^u64)(uintptr(cur.imm))^ = (^u64)(sp)^
			sp -= 8

		case .GLOBAL_GET_V128:
			sp += 8
			gi := cur.imm
			(^u64)(sp)^ = globals_lo[gi]
			(^u64)(sp + STACK_HI_OFFSET)^ = globals_hi[gi]

		case .GLOBAL_SET_V128:
			gi := cur.imm
			globals_lo[gi] = (^u64)(sp)^
			globals_hi[gi] = (^u64)(sp + STACK_HI_OFFSET)^
			sp -= 8

		case .LOCAL_GET_V128:
			sp += 8
			off := uintptr(cur.imm)
			(^u64)(sp)^ = (^u64)(fp + off)^
			(^u64)(sp + STACK_HI_OFFSET)^ = (^u64)(fp + off + STACK_HI_OFFSET)^

		case .LOCAL_SET_V128:
			off := uintptr(cur.imm)
			(^u64)(fp + off)^ = (^u64)(sp)^
			(^u64)(fp + off + STACK_HI_OFFSET)^ = (^u64)(sp + STACK_HI_OFFSET)^
			sp -= 8

		case .LOCAL_TEE_V128:
			off := uintptr(cur.imm)
			(^u64)(fp + off)^ = (^u64)(sp)^
			(^u64)(fp + off + STACK_HI_OFFSET)^ = (^u64)(sp + STACK_HI_OFFSET)^

		case .I64_CONST:
			sp += 8
			(^u64)(sp)^ = (^u64)(uintptr(cur.imm))^

		case .MEMORY_SIZE:
			sp += 8
			(^u32)(sp)^ = mem_pages

		case .MEMORY_COPY:
			sp -= 24
			if !exec_mem_copy((^u32)(sp + 8)^, (^u32)(sp + 16)^, (^u32)(sp + 24)^) { return false }

		case .MEMORY_FILL:
			sp -= 24
			if !exec_mem_fill((^u32)(sp + 8)^, (^u32)(sp + 16)^, (^u32)(sp + 24)^) { return false }

		case .I32_CLZ:    (^u32)(sp)^ = intrinsics.count_leading_zeros((^u32)(sp)^)
		case .I32_CTZ:    (^u32)(sp)^ = intrinsics.count_trailing_zeros((^u32)(sp)^)
		case .I32_POPCNT: (^u32)(sp)^ = intrinsics.count_ones((^u32)(sp)^)
		case .I32_DIV_S:
			sp -= 8
			a := (^i32)(sp)^; b := (^i32)(sp + 8)^
			if b == 0 || (a == min(i32) && b == -1) { return false }
			(^i32)(sp)^ = a / b
		case .I32_DIV_U:
			sp -= 8
			b := (^u32)(sp + 8)^
			if b == 0 { return false }
			(^u32)(sp)^ /= b
		case .I32_REM_S:
			sp -= 8
			a := (^i32)(sp)^; b := (^i32)(sp + 8)^
			if b == 0 { return false }
			(^i32)(sp)^ = b == -1 ? 0 : a % b
		case .I32_REM_U:
			sp -= 8
			b := (^u32)(sp + 8)^
			if b == 0 { return false }
			(^u32)(sp)^ %= b

		// i64 comparisons & arithmetic
		case .I64_EQZ:  (^u32)(sp)^ = (^u64)(sp)^ == 0 ? 1 : 0
		case .I64_EQ:   sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ == (^u64)(sp + 8)^ ? 1 : 0
		case .I64_NE:   sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ != (^u64)(sp + 8)^ ? 1 : 0
		case .I64_LT_S: sp -= 8; (^u32)(sp)^ = (^i64)(sp)^ < (^i64)(sp + 8)^ ? 1 : 0
		case .I64_LT_U: sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ < (^u64)(sp + 8)^ ? 1 : 0
		case .I64_GT_S: sp -= 8; (^u32)(sp)^ = (^i64)(sp)^ > (^i64)(sp + 8)^ ? 1 : 0
		case .I64_GT_U: sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ > (^u64)(sp + 8)^ ? 1 : 0
		case .I64_LE_S: sp -= 8; (^u32)(sp)^ = (^i64)(sp)^ <= (^i64)(sp + 8)^ ? 1 : 0
		case .I64_LE_U: sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ <= (^u64)(sp + 8)^ ? 1 : 0
		case .I64_GE_S: sp -= 8; (^u32)(sp)^ = (^i64)(sp)^ >= (^i64)(sp + 8)^ ? 1 : 0
		case .I64_GE_U: sp -= 8; (^u32)(sp)^ = (^u64)(sp)^ >= (^u64)(sp + 8)^ ? 1 : 0

		case .I64_CLZ:    (^u64)(sp)^ = intrinsics.count_leading_zeros((^u64)(sp)^)
		case .I64_CTZ:    (^u64)(sp)^ = intrinsics.count_trailing_zeros((^u64)(sp)^)
		case .I64_POPCNT: (^u64)(sp)^ = intrinsics.count_ones((^u64)(sp)^)
		case .I64_ADD:    sp -= 8; (^u64)(sp)^ += (^u64)(sp + 8)^
		case .I64_SUB:    sp -= 8; (^u64)(sp)^ -= (^u64)(sp + 8)^
		case .I64_MUL:    sp -= 8; (^u64)(sp)^ *= (^u64)(sp + 8)^
		case .I64_DIV_S:
			sp -= 8
			a := (^i64)(sp)^; b := (^i64)(sp + 8)^
			if b == 0 || (a == min(i64) && b == -1) { return false }
			(^i64)(sp)^ = a / b
		case .I64_DIV_U:
			sp -= 8
			b := (^u64)(sp + 8)^
			if b == 0 { return false }
			(^u64)(sp)^ /= b
		case .I64_REM_S:
			sp -= 8
			a := (^i64)(sp)^; b := (^i64)(sp + 8)^
			if b == 0 { return false }
			(^i64)(sp)^ = b == -1 ? 0 : a % b
		case .I64_REM_U:
			sp -= 8
			b := (^u64)(sp + 8)^
			if b == 0 { return false }
			(^u64)(sp)^ %= b
		case .I64_AND:    sp -= 8; (^u64)(sp)^ &= (^u64)(sp + 8)^
		case .I64_OR:     sp -= 8; (^u64)(sp)^ |= (^u64)(sp + 8)^
		case .I64_XOR:    sp -= 8; (^u64)(sp)^ ~= (^u64)(sp + 8)^
		case .I64_SHL:    sp -= 8; (^u64)(sp)^ <<= ((^u64)(sp + 8)^ & 63)
		case .I64_SHR_S:  sp -= 8; (^i64)(sp)^ >>= ((^u64)(sp + 8)^ & 63)
		case .I64_SHR_U:  sp -= 8; (^u64)(sp)^ >>= ((^u64)(sp + 8)^ & 63)
		case .I64_ROTL:
			sp -= 8
			a := (^u64)(sp)^; s := (^u64)(sp + 8)^ & 63
			(^u64)(sp)^ = (a << s) | (a >> ((64 - s) & 63))
		case .I64_ROTR:
			sp -= 8
			a := (^u64)(sp)^; s := (^u64)(sp + 8)^ & 63
			(^u64)(sp)^ = (a >> s) | (a << ((64 - s) & 63))

		// Integer conversions
		case .I32_WRAP_I64:     (^u32)(sp)^ = u32((^u64)(sp)^)
		case .I64_EXTEND_I32_S: (^i64)(sp)^ = i64((^i32)(sp)^)
		case .I64_EXTEND_I32_U: (^u64)(sp)^ = u64((^u32)(sp)^)
		case .I32_EXTEND8_S:    (^i32)(sp)^ = i32((^i8)(sp)^)
		case .I32_EXTEND16_S:   (^i32)(sp)^ = i32((^i16)(sp)^)
		case .I64_EXTEND8_S:    (^i64)(sp)^ = i64((^i8)(sp)^)
		case .I64_EXTEND16_S:   (^i64)(sp)^ = i64((^i16)(sp)^)
		case .I64_EXTEND32_S:   (^i64)(sp)^ = i64((^i32)(sp)^)

		case .FLOAT_OP:
			sp = exec_float(cur.imm, sp)
			if sp == 0 { return false }

		case .TRUNC_SAT:
			exec_trunc_sat(cur.imm, sp)

		case .SIMD_OP:
			sp = exec_simd(cur.op_aux >> 8, cur.imm, sp)
			if sp == 0 { return false }

		case .TRAP:
			return false
		}
	}
}

// ---------------------------------------------------------------------------
// Content-type validation & recipe compatibility (multi-step pipelines)

ContentTypeBuf :: struct {
	data: [MAX_CONTENT_TYPE_LEN]u8,
	len:  u32,
}

CTParam :: struct {
	name:  []u8,
	value: []u8,
}

is_ct_token_lower :: #force_inline proc "contextless" (b: u8) -> bool {
	if (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') { return true }
	switch b {
	case '!', '#', '$', '&', '^', '_', '.', '+', '-': return true
	}
	return false
}

is_ct_token_any :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_ct_token_lower(b) || (b >= 'A' && b <= 'Z')
}

is_lower_uuid :: proc "contextless" (s: []u8) -> bool {
	if len(s) != 36 { return false }
	for i := 0; i < 36; i += 1 {
		b := s[i]
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if b != '-' { return false }
		} else if !((b >= '0' && b <= '9') || (b >= 'a' && b <= 'f')) {
			return false
		}
	}
	return true
}

eql_ignore_case_bytes :: proc "contextless" (a, b: []u8) -> bool {
	if len(a) != len(b) { return false }
	for i := 0; i < len(a); i += 1 {
		if ascii_lower(a[i]) != ascii_lower(b[i]) { return false }
	}
	return true
}

is_canonical_multipart_related :: proc "contextless" (ct: []u8) -> bool {
	prefix :: "multipart/related;type=\""
	mid :: "\";boundary=uuid-"
	if len(ct) < len(prefix) + 3 + len(mid) + 36 { return false }
	if !bytes_eql_str(ct[:len(prefix)], prefix) { return false }
	tail_start := len(ct) - (len(mid) + 36)
	if !bytes_eql_str(ct[tail_start:tail_start + len(mid)], mid) { return false }
	if !is_lower_uuid(ct[tail_start + len(mid):]) { return false }
	root_type := ct[len(prefix):tail_start]
	slash := -1
	for i := 0; i < len(root_type); i += 1 {
		if root_type[i] == '/' {
			if slash >= 0 { return false }
			slash = i
		} else if !is_ct_token_lower(root_type[i]) {
			return false
		}
	}
	if slash <= 0 || slash >= len(root_type) - 1 { return false }
	if bytes_eql_str(root_type[:slash], "multipart") { return false }
	return true
}

validate_content_type :: proc "contextless" (ct: []u8) -> bool {
	if len(ct) == 0 { return false }
	if bytes_eql_str(ct, "multipart/form-data;boundary=uuid-00000000-0000-0000-0000-000000000000") {
		return true
	}
	if is_canonical_multipart_related(ct) { return true }
	if len(ct) >= len("multipart/form-data") && bytes_eql_str(ct[:len("multipart/form-data")], "multipart/form-data") {
		return false
	}
	if len(ct) >= len("multipart/related") && bytes_eql_str(ct[:len("multipart/related")], "multipart/related") {
		return false
	}

	semi := len(ct)
	for i := 0; i < len(ct); i += 1 {
		if ct[i] == ';' { semi = i; break }
	}
	media := ct[:semi]
	slash := -1
	for i := 0; i < len(media); i += 1 {
		if media[i] == '/' {
			if slash >= 0 { return false }
			slash = i
		} else if !is_ct_token_lower(media[i]) {
			return false
		}
	}
	if slash <= 0 || slash >= len(media) - 1 { return false }

	pos := semi
	for pos < len(ct) {
		pos += 1 // skip ';'
		end := pos
		for end < len(ct) && ct[end] != ';' { end += 1 }
		seg := ct[pos:end]
		eq := -1
		for k := 0; k < len(seg); k += 1 {
			if seg[k] == '=' { eq = k; break }
		}
		if eq <= 0 || eq >= len(seg) - 1 { return false }
		for b in seg[:eq] {
			if !is_ct_token_any(b) { return false }
		}
		for b in seg[eq + 1:] {
			if b <= 0x20 || b == 0x7f || b == ';' || b == '"' || b == '=' { return false }
		}
		pos = end
	}
	return true
}

parse_ct_params :: proc "contextless" (ct: []u8, out: ^[MAX_CONTENT_TYPE_PARAMS]CTParam) -> (media: []u8, count: u32, ok: bool) {
	semi := len(ct)
	for i := 0; i < len(ct); i += 1 {
		if ct[i] == ';' { semi = i; break }
	}
	media = ct[:semi]
	pos := semi
	for pos < len(ct) {
		pos += 1
		end := pos
		for end < len(ct) && ct[end] != ';' { end += 1 }
		seg := ct[pos:end]
		eq := -1
		for k := 0; k < len(seg); k += 1 {
			if seg[k] == '=' { eq = k; break }
		}
		if eq > 0 {
			name := seg[:eq]
			val := seg[eq + 1:]
			if len(val) >= 2 && val[0] == '"' && val[len(val) - 1] == '"' {
				val = val[1:len(val) - 1]
			}
			replaced := false
			for j: u32 = 0; j < count; j += 1 {
				if eql_ignore_case_bytes(out[j].name, name) {
					out[j].value = val
					replaced = true
					break
				}
			}
			if !replaced {
				if count >= MAX_CONTENT_TYPE_PARAMS { return nil, 0, false }
				out[count] = CTParam{name = name, value = val}
				count += 1
			}
		}
		pos = end
	}
	return media, count, true
}

content_type_accepts :: proc "contextless" (expected, incoming: []u8) -> bool {
	want_params: [MAX_CONTENT_TYPE_PARAMS]CTParam
	got_params: [MAX_CONTENT_TYPE_PARAMS]CTParam
	want_media, want_n, w_ok := parse_ct_params(expected, &want_params)
	if !w_ok { return false }
	got_media, got_n, g_ok := parse_ct_params(incoming, &got_params)
	if !g_ok { return false }
	if !bytes_eql(want_media, got_media) { return false }
	for i: u32 = 0; i < want_n; i += 1 {
		for j: u32 = 0; j < got_n; j += 1 {
			if eql_ignore_case_bytes(want_params[i].name, got_params[j].name) {
				if !bytes_eql(want_params[i].value, got_params[j].value) { return false }
				break
			}
		}
	}
	return true
}

read_static_content_type :: proc "contextless" (ptr_fn, size_fn: u32, out: ^ContentTypeBuf) -> (present: bool, ok: bool) {
	if (ptr_fn == NO_INDEX) != (size_fn == NO_INDEX) { return false, false }
	if ptr_fn == NO_INDEX { return false, true }
	ptr, p_ok := eval_static_i32_getter(ptr_fn)
	if !p_ok { return false, false }
	size, s_ok := eval_static_i32_getter(size_fn)
	if !s_ok { return false, false }
	if size == 0 || size > MAX_CONTENT_TYPE_LEN { return false, false }
	if u64(ptr) + u64(size) > u64(mem_size) { return false, false }

	intrinsics.mem_zero(&out.data[0], int(size))
	req_start := u64(ptr)
	req_end := req_start + u64(size)
	for s: u32 = 0; s < data_segment_count; s += 1 {
		seg := data_segments[s]
		seg_start := u64(seg.offset)
		seg_end := seg_start + u64(seg.bytes_length)
		lo := req_start > seg_start ? req_start : seg_start
		hi := req_end < seg_end ? req_end : seg_end
		if lo < hi {
			dst_off := u32(lo - req_start)
			src_off := seg.bytes_offset + u32(lo - seg_start)
			intrinsics.mem_copy_non_overlapping(&out.data[dst_off], &mod_data[src_off], int(hi - lo))
		}
	}
	out.len = size
	if !validate_content_type(out.data[:size]) { return false, false }
	return true, true
}

// ---------------------------------------------------------------------------
// Request orchestration

StepContract :: struct {
	has_input:      bool,
	input_is_utf8:  bool,
	output_is_utf8: bool,
	in_ptr:         u32,
	in_cap:         u32,
	out_cap:        u32,
}

validate_step_contract :: proc "contextless" () -> (c: StepContract, ok: bool) {
	if (exp_input_utf8_cap != NO_INDEX) && (exp_input_bytes_cap != NO_INDEX) { return }
	if (exp_output_utf8_cap != NO_INDEX) && (exp_output_bytes_cap != NO_INDEX) { return }

	out_cap_fn := exp_output_utf8_cap != NO_INDEX ? exp_output_utf8_cap : exp_output_bytes_cap
	if out_cap_fn == NO_INDEX { return }
	c.out_cap = eval_static_i32_getter(out_cap_fn) or_return
	c.output_is_utf8 = exp_output_utf8_cap != NO_INDEX

	in_cap_fn := exp_input_utf8_cap != NO_INDEX ? exp_input_utf8_cap : exp_input_bytes_cap
	if (exp_input_ptr == NO_INDEX) != (in_cap_fn == NO_INDEX) { return }

	c.has_input = exp_input_ptr != NO_INDEX
	c.input_is_utf8 = exp_input_utf8_cap != NO_INDEX
	if c.has_input {
		c.in_ptr = eval_static_i32_getter(exp_input_ptr) or_return
		c.in_cap = eval_static_i32_getter(in_cap_fn) or_return
		in_end := u64(c.in_ptr) + u64(c.in_cap)
		if in_end > u64(mem_size) { return }
		for s: u32 = 0; s < data_segment_count; s += 1 {
			seg := data_segments[s]
			ds := u64(seg.offset)
			de := ds + u64(seg.bytes_length)
			if u64(c.in_ptr) < de && ds < in_end { return }
		}
	}
	return c, true
}

apply_step_uniforms :: proc "contextless" (step: ^PipelineStep, rem_budget: ^i32) -> bool {
	end := step.uniform_start + step.uniform_count
	for u := step.uniform_start; u < end; u += 1 {
		uf := parsed_req.uniforms[u]
		setter_fn := find_uniform_setter(uf.key) or_return
		sft := types[funcs[setter_fn].type_index]
		if sft.params != 1 || sft.results != 1 { return false }
		pt := type_params[sft.param_offset]
		if pt != sft.result_type || pt == .V128 { return false }

		val: u64 = 0
		switch pt {
		case .I32: val = parse_uniform_i32(uf.value) or_return
		case .I64: val = parse_uniform_i64(uf.value) or_return
		case .F32:
			fv := parse_uniform_f64(uf.value) or_return
			val = u64(transmute(u32)f32(fv))
		case .F64:
			fv := parse_uniform_f64(uf.value) or_return
			val = transmute(u64)fv
		case .V128: return false
		}
		if rem_budget^ <= 0 { return false }
		if !run_function(setter_fn, val, rem_budget^) { return false }
		rem_budget^ = exec_rem_budget
	}
	return true
}

find_uniform_setter :: proc "contextless" (key: []u8) -> (u32, bool) {
	prefix :: "uniform_set_"
	found: u32 = NO_INDEX
	for i: u32 = 0; i < export_count; i += 1 {
		e := exports[i]
		name := mod_data[e.name_offset:e.name_offset + e.name_length]
		if len(name) < len(prefix) + len(key) { continue }
		if !bytes_eql_str(name[:len(prefix)], prefix) { continue }
		if !bytes_eql(name[len(prefix):len(prefix) + len(key)], key) { continue }
		suffix := name[len(prefix) + len(key):]
		if len(suffix) != 0 && (len(suffix) < 2 || suffix[0] != '_' || suffix[1] != '_') { continue }
		if found != NO_INDEX { return 0, false }
		if e.kind != 0 || e.index >= func_count { return 0, false }
		found = e.index
	}
	if found == NO_INDEX { return 0, false }
	return found, true
}

run_pipeline :: #force_no_inline proc "contextless" (budget: u32) -> (out_ptr: u32, out_len: u32, ok: bool) {
	// Phase 1: static recipe validation across all steps before running any step.
	tracked_type: ContentTypeBuf
	has_tracked_type := false
	tracked_is_utf8 := false

	for s: u32 = 0; s < parsed_req.step_count; s += 1 {
		if !parse_module(parsed_req.steps[s].component) { return }
		c := validate_step_contract() or_return
		in_ct: ContentTypeBuf
		has_in_ct, in_ct_ok := read_static_content_type(exp_input_ct_ptr, exp_input_ct_size, &in_ct)
		if !in_ct_ok { return }
		out_ct: ContentTypeBuf
		has_out_ct, out_ct_ok := read_static_content_type(exp_output_ct_ptr, exp_output_ct_size, &out_ct)
		if !out_ct_ok { return }

		if s > 0 {
			if !c.has_input { return }
			if !tracked_is_utf8 && c.input_is_utf8 { return }
			if has_in_ct {
				if !has_tracked_type { return }
				if !content_type_accepts(in_ct.data[:in_ct.len], tracked_type.data[:tracked_type.len]) { return }
			}
		}

		if has_out_ct {
			tracked_type = out_ct
			has_tracked_type = true
		} else if c.has_input && !c.input_is_utf8 && c.output_is_utf8 {
			has_tracked_type = false
		}
		tracked_is_utf8 = c.output_is_utf8
	}

	// Phase 2: execute steps in order, sharing `target_mem` via in-place handoff.
	rem_budget := i32(budget)
	cur_ptr: u32 = 0
	cur_len: u32 = 0

	for s: u32 = 0; s < parsed_req.step_count; s += 1 {
		if !parse_module(parsed_req.steps[s].component) { return }
		c := validate_step_contract() or_return

		if s == 0 {
			if len(parsed_req.target_input) > 0 {
				if !c.has_input { return }
				if u64(len(parsed_req.target_input)) > u64(c.in_cap) { return }
				if c.input_is_utf8 && !utf8_validate(parsed_req.target_input) { return }
				if u64(c.in_ptr) + u64(len(parsed_req.target_input)) > u64(mem_size) { return }
			}
			reset_dirty_memory()
			ever_used = true
			prev_mem_pages = mem_pages
			for seg_i: u32 = 0; seg_i < data_segment_count; seg_i += 1 {
				seg := data_segments[seg_i]
				if seg.bytes_length > 0 {
					intrinsics.mem_copy_non_overlapping(&target_mem[seg.offset], &mod_data[seg.bytes_offset], int(seg.bytes_length))
					mark_dirty_range(seg.offset, seg.bytes_length)
				}
			}
			if len(parsed_req.target_input) > 0 {
				intrinsics.mem_copy_non_overlapping(&target_mem[c.in_ptr], raw_data(parsed_req.target_input), len(parsed_req.target_input))
				mark_dirty_range(c.in_ptr, u32(len(parsed_req.target_input)))
			}
			cur_len = u32(len(parsed_req.target_input))
		} else {
			if u64(cur_len) > u64(c.in_cap) { return }
			if u64(c.in_ptr) + u64(cur_len) > u64(mem_size) { return }
			handoff_target_memory(cur_ptr, c.in_ptr, cur_len)
			ever_used = true
			prev_mem_pages = mem_pages
			for seg_i: u32 = 0; seg_i < data_segment_count; seg_i += 1 {
				seg := data_segments[seg_i]
				if seg.bytes_length > 0 {
					intrinsics.mem_copy_non_overlapping(&target_mem[seg.offset], &mod_data[seg.bytes_offset], int(seg.bytes_length))
					mark_dirty_range(seg.offset, seg.bytes_length)
				}
			}
		}

		if !apply_step_uniforms(&parsed_req.steps[s], &rem_budget) { return }
		if rem_budget <= 0 { return }
		if !run_function(exp_render, u64(cur_len), rem_budget) { return }
		rem_budget = exec_rem_budget
		res := exec_result

		if (res >> 63) != 0 { return }
		size := u32(res)
		ptr := u32(res >> 32)
		if size > c.out_cap { return }
		if u64(ptr) + u64(size) > u64(mem_size) { return }
		if c.output_is_utf8 && !utf8_validate(target_mem[ptr:ptr + size]) { return }

		cur_ptr = ptr
		cur_len = size
	}

	return u32(uintptr(&target_mem[cur_ptr])), cur_len, true
}

run_request :: #force_no_inline proc "contextless" (budget: u32) -> (out_ptr: u32, out_len: u32, ok: bool) {
	if parsed_req.step_count > 1 {
		return run_pipeline(budget)
	}

	reset_dirty_memory()

	if !parse_module(parsed_req.steps[0].component) { return }
	c := validate_step_contract() or_return

	if len(parsed_req.target_input) > 0 {
		if !c.has_input { return }
		if u64(len(parsed_req.target_input)) > u64(c.in_cap) { return }
		if c.input_is_utf8 && !utf8_validate(parsed_req.target_input) { return }
		if u64(c.in_ptr) + u64(len(parsed_req.target_input)) > u64(mem_size) { return }
	}

	ever_used = true
	prev_mem_pages = mem_pages

	for s: u32 = 0; s < data_segment_count; s += 1 {
		seg := data_segments[s]
		if seg.bytes_length > 0 {
			intrinsics.mem_copy_non_overlapping(&target_mem[seg.offset], &mod_data[seg.bytes_offset], int(seg.bytes_length))
			mark_dirty_range(seg.offset, seg.bytes_length)
		}
	}
	if len(parsed_req.target_input) > 0 {
		intrinsics.mem_copy_non_overlapping(&target_mem[c.in_ptr], raw_data(parsed_req.target_input), len(parsed_req.target_input))
		mark_dirty_range(c.in_ptr, u32(len(parsed_req.target_input)))
	}

	rem_budget := i32(budget)
	if !apply_step_uniforms(&parsed_req.steps[0], &rem_budget) { return }

	if rem_budget <= 0 { return }
	if !run_function(exp_render, u64(len(parsed_req.target_input)), rem_budget) { return }
	res := exec_result

	if (res >> 63) != 0 { return }
	size := u32(res)
	ptr := u32(res >> 32)
	if size > c.out_cap { return }
	if u64(ptr) + u64(size) > u64(mem_size) { return }
	if c.output_is_utf8 && !utf8_validate(target_mem[ptr:ptr + size]) { return }

	return u32(uintptr(&target_mem[ptr])), size, true
}

// Translate a bounded QIP Content component to native Odin source.
//
// This is the Odin port of qip-component-to-zig. It accepts the same
// profile and emits one Odin package with the same runtime model:
// a host-owned workspace, checked memory accesses, dirty-page tracking,
// recoverable traps, and a `render` wrapper.
//
// Supported profile:
// - One defined wasm32 memory with a declared maximum. Generated code uses the
//   fixed initial size and checks every memory access.
// - Core 1.0 structured control flow and scalar integer and floating-point
//   instructions, except the policy-disabled `memory.grow` instruction.
// - Scalar globals, direct calls, and single-value function and block results.
// - One fixed funcref table, active function-index element segments, and
//   `call_indirect` with bounds, null, structural type, and call-depth checks.
// - Active data segments, sign extension, `memory.size`, `memory.copy`, and
//   `memory.fill`.
//
// Explicitly disabled or not implemented:
// - Imports, WASI, host callbacks, and start functions.
// - `memory.grow`, shared memory, threads, and atomic instructions.
// - Multiple memories or tables, table mutation, table bulk operations,
//   general reference instructions, and externref.
// - Passive data segments, `memory.init`, and `data.drop`.
// - Saturating float-to-integer conversions.
// - Multi-value functions and blocks, and type-index block signatures.
// - SIMD and post-Core-2.0 features such as exceptions and tail calls.
//
// Unsupported sections and instructions fail closed. Generated code reads and
// writes memory as little-endian on any host. See
// docs/qip-component-to-native.md for the generated API.
//
// Build: odin build application/wasm/qip-component-to-odin.odin -file
//        -target:freestanding_wasm32 -no-entry-point -o:size
package qip_component_to_odin

import "base:intrinsics"
import "base:runtime"

INPUT_CAP :: 1024 * 1024
OUTPUT_CAP :: 16 * 1024 * 1024
MAX_TYPES :: 4096
MAX_TYPE_VALUES :: 32768
MAX_FUNCTIONS :: 8192
MAX_GLOBALS :: 4096
MAX_EXPORTS :: 512
MAX_DATA_SEGMENTS :: 1024
MAX_CONTROLS :: 4096
MAX_TABLE_ELEMENTS :: 16384
NO_FUNCTION :: max(u32)

input_content_type := "application/wasm"
output_content_type := "text/x-odin"

input_buf: [INPUT_CAP]u8
output_buf: [OUTPUT_CAP]u8

@(export)
input_ptr :: proc "c" () -> u32 {return u32(uintptr(&input_buf[0]))}

@(export)
input_bytes_cap :: proc "c" () -> u32 {return INPUT_CAP}

@(export)
output_utf8_cap :: proc "c" () -> u32 {return OUTPUT_CAP}

@(export)
input_content_type_ptr :: proc "c" () -> u32 {return u32(uintptr(raw_data(input_content_type)))}

@(export)
input_content_type_size :: proc "c" () -> u32 {return u32(len(input_content_type))}

@(export)
output_content_type_ptr :: proc "c" () -> u32 {return u32(uintptr(raw_data(output_content_type)))}

@(export)
output_content_type_size :: proc "c" () -> u32 {return u32(len(output_content_type))}

Error :: enum u8 {
	None,
	Invalid_Wasm,
	Unexpected_Eof,
	Invalid_Leb,
	Invalid_Type,
	Invalid_Section,
	Invalid_Index,
	Unsupported_Feature,
	Too_Many_Items,
	Missing_Memory,
	Missing_Export,
	Invalid_Content_Contract,
	Content_Getter_Not_Static,
	Input_Data_Overlap,
	Output_Too_Large,
}

Val_Type :: enum u8 {
	I32 = 0x7f,
	I64 = 0x7e,
	F32 = 0x7d,
	F64 = 0x7c,
}

Func_Type :: struct {
	params_off: u32,
	params_len: u32,
	has_result: bool,
	result:     Val_Type,
}

Function :: struct {
	type_index: u32,
	body:       []u8,
}

Global :: struct {
	value_type: Val_Type,
	mutable:    bool,
	// Raw bits; i32 and f32 values use the low 32 bits.
	initial:    u64,
}

Export :: struct {
	name:  string,
	kind:  u8,
	index: u32,
}

Data_Segment :: struct {
	passive: bool,
	offset:  u32,
	bytes:   []u8,
}

types: [MAX_TYPES]Func_Type
type_count: u32
type_values: [MAX_TYPE_VALUES]Val_Type
type_value_count: u32
functions: [MAX_FUNCTIONS]Function
function_count: u32
globals: [MAX_GLOBALS]Global
global_count: u32
exports: [MAX_EXPORTS]Export
export_count: u32
data_segments: [MAX_DATA_SEGMENTS]Data_Segment
data_count: u32
memory_min_pages: u32
memory_max_pages: u32
table_size: u32
table_elements: [MAX_TABLE_ELEMENTS]u32

// Reader

Reader :: struct {
	data: []u8,
	off:  int,
}

remaining :: proc(r: ^Reader) -> int {return len(r.data) - r.off}

read_byte :: proc(r: ^Reader) -> (value: u8, err: Error) {
	if r.off >= len(r.data) do return 0, .Unexpected_Eof
	b := r.data[r.off]
	r.off += 1
	return b, .None
}

read_bytes :: proc(r: ^Reader, n: u32) -> (value: []u8, err: Error) {
	if int(n) > remaining(r) do return nil, .Unexpected_Eof
	start := r.off
	r.off += int(n)
	return r.data[start:r.off], .None
}

read_u32 :: proc(r: ^Reader) -> (value: u32, err: Error) {
	result: u32 = 0
	shift: uint = 0
	for i in 0 ..< 5 {
		b := read_byte(r) or_return
		if i == 4 && (b & 0xf0) != 0 do return 0, .Invalid_Leb
		result |= u32(b & 0x7f) << shift
		if (b & 0x80) == 0 do return result, .None
		shift += 7
	}
	return 0, .Invalid_Leb
}

read_signed :: proc(r: ^Reader, bits: uint, max_bytes: int) -> (value: i64, err: Error) {
	result: u64 = 0
	shift: uint = 0
	for i in 0 ..< max_bytes {
		b := read_byte(r) or_return
		payload := b & 0x7f
		if i == max_bytes - 1 {
			used := bits - shift
			low_mask := (u8(1) << used) - 1
			high_mask := 0x7f ~ low_mask
			sign_bit := u8(1) << (used - 1)
			expected: u8 = (payload & sign_bit) == 0 ? 0 : high_mask
			if (payload & high_mask) != expected do return 0, .Invalid_Leb
		}
		result |= u64(payload) << shift
		shift += 7
		if (b & 0x80) == 0 {
			if (b & 0x40) != 0 && shift < 64 do result |= ~u64(0) << shift
			if bits == 32 do return i64(transmute(i32)u32(result)), .None
			return transmute(i64)result, .None
		}
	}
	return 0, .Invalid_Leb
}

read_s32 :: proc(r: ^Reader) -> (value: u32, err: Error) {
	v := read_signed(r, 32, 5) or_return
	return transmute(u32)i32(v), .None
}

read_s64 :: proc(r: ^Reader) -> (value: u64, err: Error) {
	v := read_signed(r, 64, 10) or_return
	return transmute(u64)v, .None
}

read_name :: proc(r: ^Reader) -> (value: string, err: Error) {
	n := read_u32(r) or_return
	b := read_bytes(r, n) or_return
	return string(b), .None
}

read_fixed_u32 :: proc(r: ^Reader) -> (value: u32, err: Error) {
	b := read_bytes(r, 4) or_return
	return u32(b[0]) | u32(b[1]) << 8 | u32(b[2]) << 16 | u32(b[3]) << 24, .None
}

read_fixed_u64 :: proc(r: ^Reader) -> (value: u64, err: Error) {
	lo := read_fixed_u32(r) or_return
	hi := read_fixed_u32(r) or_return
	return u64(lo) | u64(hi) << 32, .None
}

read_val_type :: proc(r: ^Reader) -> (value: Val_Type, err: Error) {
	b := read_byte(r) or_return
	switch b {
	case 0x7f, 0x7e, 0x7d, 0x7c:
		return Val_Type(b), .None
	}
	return .I32, .Invalid_Type
}

// Module parsing

reset_module :: proc() {
	type_count = 0
	type_value_count = 0
	function_count = 0
	global_count = 0
	export_count = 0
	data_count = 0
	memory_min_pages = 0
	memory_max_pages = 0
	table_size = 0
	for &e in table_elements do e = NO_FUNCTION
}

parse_type_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_TYPES do return .Too_Many_Items
	for _ in 0 ..< count {
		if (read_byte(r) or_return) != 0x60 do return .Invalid_Type
		params_len := read_u32(r) or_return
		if params_len > MAX_TYPE_VALUES - type_value_count do return .Too_Many_Items
		params_off := type_value_count
		for _ in 0 ..< params_len {
			type_values[type_value_count] = read_val_type(r) or_return
			type_value_count += 1
		}
		results_len := read_u32(r) or_return
		if results_len > 1 do return .Unsupported_Feature
		ft := Func_Type {
			params_off = params_off,
			params_len = params_len,
		}
		if results_len == 1 {
			ft.has_result = true
			ft.result = read_val_type(r) or_return
		}
		types[type_count] = ft
		type_count += 1
	}
	return .None
}

parse_function_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_FUNCTIONS do return .Too_Many_Items
	for _ in 0 ..< count {
		type_index := read_u32(r) or_return
		if type_index >= type_count do return .Invalid_Index
		functions[function_count] = {
			type_index = type_index,
		}
		function_count += 1
	}
	return .None
}

parse_memory_section :: proc(r: ^Reader) -> Error {
	if (read_u32(r) or_return) != 1 do return .Missing_Memory
	if (read_byte(r) or_return) != 1 do return .Unsupported_Feature
	memory_min_pages = read_u32(r) or_return
	memory_max_pages = read_u32(r) or_return
	if memory_min_pages > memory_max_pages || memory_max_pages > 65536 do return .Invalid_Section
	return .None
}

parse_table_section :: proc(r: ^Reader) -> Error {
	if (read_u32(r) or_return) != 1 do return .Unsupported_Feature
	if (read_byte(r) or_return) != 0x70 do return .Unsupported_Feature
	flags := read_u32(r) or_return
	if flags > 1 do return .Unsupported_Feature
	min := read_u32(r) or_return
	max := min
	if flags == 1 do max = read_u32(r) or_return
	if min > max || min > MAX_TABLE_ELEMENTS do return .Too_Many_Items
	table_size = min
	return .None
}

read_const_expr :: proc(r: ^Reader, expected: Val_Type) -> (value: u64, err: Error) {
	op := read_byte(r) or_return
	switch op {
	case 0x41:
		if expected != .I32 do return 0, .Invalid_Type
		value = u64(read_s32(r) or_return)
	case 0x42:
		if expected != .I64 do return 0, .Invalid_Type
		value = read_s64(r) or_return
	case 0x43:
		if expected != .F32 do return 0, .Invalid_Type
		value = u64(read_fixed_u32(r) or_return)
	case 0x44:
		if expected != .F64 do return 0, .Invalid_Type
		value = read_fixed_u64(r) or_return
	case:
		return 0, .Unsupported_Feature
	}
	if (read_byte(r) or_return) != 0x0b do return 0, .Invalid_Section
	return value, .None
}

parse_global_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_GLOBALS do return .Too_Many_Items
	for _ in 0 ..< count {
		value_type := read_val_type(r) or_return
		mut := read_byte(r) or_return
		if mut > 1 do return .Invalid_Type
		initial := read_const_expr(r, value_type) or_return
		globals[global_count] = {
			value_type = value_type,
			mutable    = mut == 1,
			initial    = initial,
		}
		global_count += 1
	}
	return .None
}

parse_export_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_EXPORTS do return .Too_Many_Items
	for _ in 0 ..< count {
		name := read_name(r) or_return
		kind := read_byte(r) or_return
		index := read_u32(r) or_return
		exports[export_count] = {
			name  = name,
			kind  = kind,
			index = index,
		}
		export_count += 1
	}
	return .None
}

parse_code_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count != function_count do return .Invalid_Section
	for i in 0 ..< count {
		size := read_u32(r) or_return
		functions[i].body = read_bytes(r, size) or_return
	}
	return .None
}

read_i32_offset :: proc(r: ^Reader) -> (value: u32, err: Error) {
	if (read_byte(r) or_return) != 0x41 do return 0, .Unsupported_Feature
	result := read_s32(r) or_return
	if (read_byte(r) or_return) != 0x0b do return 0, .Invalid_Section
	return result, .None
}

parse_element_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	for _ in 0 ..< count {
		mode := read_u32(r) or_return
		offset: u32 = 0
		switch mode {
		case 0:
			offset = read_i32_offset(r) or_return
		case 2:
			if (read_u32(r) or_return) != 0 do return .Invalid_Index
			offset = read_i32_offset(r) or_return
			if (read_byte(r) or_return) != 0 do return .Unsupported_Feature
		case:
			return .Unsupported_Feature
		}
		element_count := read_u32(r) or_return
		if u64(offset) + u64(element_count) > u64(table_size) do return .Invalid_Section
		for i in 0 ..< element_count {
			function_index := read_u32(r) or_return
			if function_index >= function_count do return .Invalid_Index
			table_elements[offset + i] = function_index
		}
	}
	return .None
}

parse_data_section :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_DATA_SEGMENTS do return .Too_Many_Items
	for _ in 0 ..< count {
		mode := read_u32(r) or_return
		passive := false
		offset: u32 = 0
		switch mode {
		case 0:
			offset = read_i32_offset(r) or_return
		case 1:
			passive = true
		case 2:
			if (read_u32(r) or_return) != 0 do return .Invalid_Index
			offset = read_i32_offset(r) or_return
		case:
			return .Unsupported_Feature
		}
		size := read_u32(r) or_return
		bytes := read_bytes(r, size) or_return
		data_segments[data_count] = {
			passive = passive,
			offset  = offset,
			bytes   = bytes,
		}
		data_count += 1
	}
	return .None
}

parse_module :: proc(wasm: []u8) -> Error {
	reset_module()
	if len(wasm) < 8 || string(wasm[0:4]) != "\x00asm" || string(wasm[4:8]) != "\x01\x00\x00\x00" {
		return .Invalid_Wasm
	}
	r := Reader {
		data = wasm[8:],
	}
	last_non_custom: u8 = 0
	for remaining(&r) != 0 {
		id := read_byte(&r) or_return
		size := read_u32(&r) or_return
		payload := read_bytes(&r, size) or_return
		p := Reader {
			data = payload,
		}
		if id != 0 {
			rank := id
			switch id {
			case 12:
				rank = 10
			case 10:
				rank = 11
			case 11:
				rank = 12
			}
			if rank < last_non_custom do return .Invalid_Section
			last_non_custom = rank
		}
		switch id {
		case 0:
			p.off = len(p.data)
		case 1:
			parse_type_section(&p) or_return
		case 2:
			if (read_u32(&p) or_return) != 0 do return .Unsupported_Feature
		case 3:
			parse_function_section(&p) or_return
		case 4:
			parse_table_section(&p) or_return
		case 5:
			parse_memory_section(&p) or_return
		case 6:
			parse_global_section(&p) or_return
		case 7:
			parse_export_section(&p) or_return
		case 9:
			parse_element_section(&p) or_return
		case 10:
			parse_code_section(&p) or_return
		case 11:
			parse_data_section(&p) or_return
		case 12:
			_ = read_u32(&p) or_return
		case:
			// Includes the start section (8).
			return .Unsupported_Feature
		}
		if remaining(&p) != 0 do return .Invalid_Section
	}
	if memory_min_pages == 0 || function_count == 0 do return .Missing_Memory
	return .None
}

// Content contract

find_function_export :: proc(name: string) -> (value: u32, err: Error) {
	for i in 0 ..< export_count {
		exp := exports[i]
		if exp.name == name {
			if exp.kind != 0 || exp.index >= function_count do return 0, .Invalid_Content_Contract
			return exp.index, .None
		}
	}
	return 0, .Missing_Export
}

find_either_export :: proc(first, second: string) -> (value: u32, err: Error) {
	if index, err := find_function_export(first); err == .None do return index, .None
	if index, err := find_function_export(second); err == .None do return index, .None
	return 0, .Missing_Export
}

same_function_type :: proc(a_index, b_index: u32) -> bool {
	a := types[a_index]
	b := types[b_index]
	if a.params_len != b.params_len || a.has_result != b.has_result do return false
	if a.has_result && a.result != b.result do return false
	for i in 0 ..< a.params_len {
		if type_values[a.params_off + i] != type_values[b.params_off + i] do return false
	}
	return true
}

Contract :: struct {
	render:          u32,
	input_offset:    u32,
	input_capacity:  u32,
	output_capacity: u32,
}

static_getter_value :: proc(function_index: u32) -> (value: u32, err: Error) {
	if function_index >= function_count do return 0, .Invalid_Index
	function := functions[function_index]
	ft := types[function.type_index]
	if ft.params_len != 0 || !ft.has_result || ft.result != .I32 do return 0, .Invalid_Content_Contract
	r := Reader {
		data = function.body,
	}
	if (read_u32(&r) or_return) != 0 do return 0, .Content_Getter_Not_Static
	switch read_byte(&r) or_return {
	case 0x41:
		value = read_s32(&r) or_return
	case 0x23:
		global_index := read_u32(&r) or_return
		if global_index >= global_count do return 0, .Invalid_Index
		global := globals[global_index]
		if global.mutable || global.value_type != .I32 do return 0, .Content_Getter_Not_Static
		value = u32(global.initial)
	case:
		return 0, .Content_Getter_Not_Static
	}
	if (read_byte(&r) or_return) != 0x0b || remaining(&r) != 0 do return 0, .Content_Getter_Not_Static
	return value, .None
}

read_contract :: proc() -> (contract: Contract, err: Error) {
	input_cap := find_either_export("input_utf8_cap", "input_bytes_cap") or_return
	output_cap := find_either_export("output_utf8_cap", "output_bytes_cap") or_return
	input_ptr_export := find_function_export("input_ptr") or_return
	contract.input_offset = static_getter_value(input_ptr_export) or_return
	contract.input_capacity = static_getter_value(input_cap) or_return
	contract.output_capacity = static_getter_value(output_cap) or_return
	memory_size := u64(memory_min_pages) * 65536
	input_end := u64(contract.input_offset) + u64(contract.input_capacity)
	if input_end > memory_size || u64(contract.output_capacity) > memory_size {
		return contract, .Invalid_Content_Contract
	}
	for segment in data_segments[:data_count] {
		if segment.passive do continue
		data_start := u64(segment.offset)
		data_end := data_start + u64(len(segment.bytes))
		if data_start < input_end && data_end > u64(contract.input_offset) {
			return contract, .Input_Data_Overlap
		}
	}
	contract.render = find_function_export("render") or_return
	return contract, .None
}

// Output writer. Writes past the buffer set `out_overflow`, which `generate`
// reports as an error, so emitters do not need to check every write.

out_pos: int
out_overflow: bool

emit :: proc(s: string) {
	if out_overflow || len(s) > len(output_buf) - out_pos {
		out_overflow = true
		return
	}
	copy(output_buf[out_pos:], s)
	out_pos += len(s)
}

emit_u64 :: proc(v: u64) {
	digits: [20]u8
	i := len(digits)
	x := v
	for {
		i -= 1
		digits[i] = '0' + u8(x % 10)
		x /= 10
		if x == 0 do break
	}
	emit(string(digits[i:]))
}

// Emit `format`, replacing each `$` with the next decimal argument.
emitf :: proc(format: string, args: ..u64) {
	start := 0
	next := 0
	for i in 0 ..< len(format) {
		if format[i] == '$' {
			emit(format[start:i])
			emit_u64(args[next])
			next += 1
			start = i + 1
		}
	}
	emit(format[start:])
}

// SHA-256 of the source module, recorded in the generated header.

SHA256_K := [64]u32 {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

rotr :: #force_inline proc(x: u32, n: uint) -> u32 {return (x >> n) | (x << (32 - n))}

sha256_block :: proc(h: ^[8]u32, block: []u8) {
	w: [64]u32
	for i in 0 ..< 16 {
		w[i] = u32(block[i * 4]) << 24 | u32(block[i * 4 + 1]) << 16 | u32(block[i * 4 + 2]) << 8 | u32(block[i * 4 + 3])
	}
	for i in 16 ..< 64 {
		s0 := rotr(w[i - 15], 7) ~ rotr(w[i - 15], 18) ~ (w[i - 15] >> 3)
		s1 := rotr(w[i - 2], 17) ~ rotr(w[i - 2], 19) ~ (w[i - 2] >> 10)
		w[i] = w[i - 16] + s0 + w[i - 7] + s1
	}
	a, b, c, d, e, f, g, hh := h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7]
	for i in 0 ..< 64 {
		s1 := rotr(e, 6) ~ rotr(e, 11) ~ rotr(e, 25)
		ch := (e & f) ~ (~e & g)
		t1 := hh + s1 + ch + SHA256_K[i] + w[i]
		s0 := rotr(a, 2) ~ rotr(a, 13) ~ rotr(a, 22)
		maj := (a & b) ~ (a & c) ~ (b & c)
		t2 := s0 + maj
		hh = g
		g = f
		f = e
		e = d + t1
		d = c
		c = b
		b = a
		a = t1 + t2
	}
	h[0] += a
	h[1] += b
	h[2] += c
	h[3] += d
	h[4] += e
	h[5] += f
	h[6] += g
	h[7] += hh
}

sha256_hex :: proc(data: []u8, out: ^[64]u8) {
	h := [8]u32{0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19}
	full := len(data) / 64 * 64
	for off := 0; off < full; off += 64 do sha256_block(&h, data[off:off + 64])
	tail: [128]u8
	rest := len(data) - full
	copy(tail[:], data[full:])
	tail[rest] = 0x80
	tail_len := rest + 9 <= 64 ? 64 : 128
	bit_len := u64(len(data)) * 8
	for i in 0 ..< 8 do tail[tail_len - 1 - i] = u8(bit_len >> (uint(i) * 8))
	sha256_block(&h, tail[0:64])
	if tail_len == 128 do sha256_block(&h, tail[64:128])
	hex := "0123456789abcdef"
	for i in 0 ..< 32 {
		byte := u8(h[i / 4] >> (24 - uint(i % 4) * 8))
		out[i * 2] = hex[byte >> 4]
		out[i * 2 + 1] = hex[byte & 15]
	}
}

// Function body emitter. Generated functions keep the operand stack in an
// array of `Val`; LLVM promotes those slots to registers.

Control_Kind :: enum u8 {
	Function,
	Block,
	Loop,
	If,
}

Control :: struct {
	kind:         Control_Kind,
	id:           u32,
	branch_arity: u8,
	end_arity:    u8,
	// Operand-stack height when the block was entered.
	base:         int,
}

controls: [MAX_CONTROLS]Control
control_count: int
next_label: u32
next_call: u32
// Operand-stack height at the instruction being emitted, and the function's
// maximum, which sizes the generated `stack` array.
height: int
max_height: int

// Apply an instruction's stack effect. Code after an unconditional branch is
// unreachable and may pop past its block's base; clamping keeps the height an
// upper bound for the code that can run.
adjust :: proc(delta: int) {
	height += delta
	floor := control_count > 0 ? controls[control_count - 1].base : 0
	if height < floor do height = floor
	if height > max_height do max_height = height
}

simple_stack_effect :: proc(op: u8) -> int {
	switch op {
	case 0x20, 0x23, 0x3f, 0x41 ..= 0x44:
		return 1
	case 0x0d, 0x0e, 0x1a, 0x21, 0x24, 0x46 ..= 0x4f, 0x51 ..= 0x66, 0x6a ..= 0x78, 0x7c ..= 0x8a, 0x92 ..= 0x98, 0xa0 ..= 0xa6:
		return -1
	case 0x1b, 0x36 ..= 0x3e:
		return -2
	}
	return 0
}

end_block :: proc(control: Control) {
	control_count -= 1
	height = control.base + int(control.end_arity)
	adjust(0)
}

push_control :: proc(control: Control) -> Error {
	if control_count == MAX_CONTROLS do return .Too_Many_Items
	controls[control_count] = control
	control_count += 1
	return .None
}

target :: proc(depth: u32) -> (value: Control, err: Error) {
	if int(depth) >= control_count do return {}, .Invalid_Index
	return controls[control_count - 1 - int(depth)], .None
}

block_arity :: proc(r: ^Reader) -> (value: u8, err: Error) {
	switch read_byte(r) or_return {
	case 0x40:
		return 0, .None
	case 0x7f, 0x7e, 0x7d, 0x7c:
		return 1, .None
	}
	return 0, .Unsupported_Feature
}

normalize :: proc(control: Control, for_branch: bool) {
	arity := for_branch ? control.branch_arity : control.end_arity
	if control.kind == .Function {
		if arity == 0 {
			emit("    sp = 0\n")
		} else {
			emit("    stack[0] = stack[sp - 1]; sp = 1\n")
		}
	} else if arity == 0 {
		emitf("    sp = base$\n", u64(control.id))
	} else {
		emitf("    stack[base$] = stack[sp - 1]; sp = base$ + 1\n", u64(control.id), u64(control.id))
	}
}

branch :: proc(control: Control) {
	normalize(control, true)
	switch control.kind {
	case .Function:
		emit("    if always() { break function_exit }\n")
	case .Loop:
		emitf("    if always() { continue label$ }\n", u64(control.id))
	case .Block, .If:
		emitf("    if always() { break label$ }\n", u64(control.id))
	}
}

read_memarg :: proc(r: ^Reader) -> (value: u64, err: Error) {
	_ = read_u32(r) or_return
	offset := read_u32(r) or_return
	return u64(offset), .None
}

emit_load :: proc(op: u8, r: ^Reader) -> Error {
	helper: string
	switch op {
	case 0x28: helper = "load_u32"
	case 0x29: helper = "load_u64"
	case 0x2a: helper = "load_u32"
	case 0x2b: helper = "load_u64"
	case 0x2c: helper = "load_i8_i32"
	case 0x2d: helper = "load_u8_i32"
	case 0x2e: helper = "load_i16_i32"
	case 0x2f: helper = "load_u16_i32"
	case 0x30: helper = "load_i8_i64"
	case 0x31: helper = "load_u8_i64"
	case 0x32: helper = "load_i16_i64"
	case 0x33: helper = "load_u16_i64"
	case 0x34: helper = "load_i32_i64"
	case 0x35: helper = "load_u32_i64"
	case: return .Unsupported_Feature
	}
	offset := read_memarg(r) or_return
	emit("    stack[sp - 1] = ")
	emit(helper)
	emitf("(instance, stack[sp - 1].u32_, $) or_return\n", offset)
	return .None
}

emit_store :: proc(op: u8, r: ^Reader) -> Error {
	helper: string
	switch op {
	case 0x36: helper = "store_u32"
	case 0x37: helper = "store_u64"
	case 0x38: helper = "store_u32"
	case 0x39: helper = "store_u64"
	case 0x3a: helper = "store8_i32"
	case 0x3b: helper = "store16_i32"
	case 0x3c: helper = "store8_i64"
	case 0x3d: helper = "store16_i64"
	case 0x3e: helper = "store32_i64"
	case: return .Unsupported_Feature
	}
	offset := read_memarg(r) or_return
	emit("    ")
	emit(helper)
	emitf("(instance, stack[sp - 2].u32_, $, stack[sp - 1]) or_return; sp -= 2\n", offset)
	return .None
}

binary :: proc(field, expression: string) {
	emit("    stack[sp - 2].")
	emit(field)
	emit(" = ")
	emit(expression)
	emit("; sp -= 1\n")
}

compare :: proc(expression: string) {
	emit("    stack[sp - 2].u32_ = b32(")
	emit(expression)
	emit("); sp -= 1\n")
}

unary :: proc(statement: string) {
	emit("    stack[sp - 1].")
	emit(statement)
	emit("\n")
}

emit_call :: proc(index: u32) -> Error {
	if index >= function_count do return .Invalid_Index
	ft := types[functions[index].type_index]
	call_id := u64(next_call)
	next_call += 1
	params := u64(ft.params_len)
	if params != 0 {
		emitf("    args$: [$]Val = ---; sp -= $\n", call_id, params, params)
		for p in 0 ..< params do emitf("    args$[$] = stack[sp + $]\n", call_id, p, p)
	}
	emit(ft.has_result ? "    stack[sp] = " : "    _ = ")
	if params == 0 {
		emitf("qip_wasm_function_$(instance, nil) or_return", u64(index))
	} else {
		emitf("qip_wasm_function_$(instance, args$[:]) or_return", u64(index), call_id)
	}
	emit(ft.has_result ? "; sp += 1\n" : "\n")
	adjust(-int(params) + (ft.has_result ? 1 : 0))
	return .None
}

emit_call_indirect :: proc(r: ^Reader) -> Error {
	type_index := read_u32(r) or_return
	table_index := read_u32(r) or_return
	if type_index >= type_count || table_index != 0 || table_size == 0 do return .Invalid_Index
	ft := types[type_index]
	id := u64(next_call)
	next_call += 1
	params := u64(ft.params_len)
	emitf(
		"    sp -= 1; table_index$ := stack[sp].u32_; if table_index$ >= $ { trap(instance, .Trap_Table_Out_Of_Bounds); return }\n",
		id,
		id,
		u64(table_size),
	)
	emitf(
		"    function_index$ := TABLE[table_index$]; if function_index$ == max(u32) { trap(instance, .Trap_Indirect_Null); return }\n",
		id,
		id,
		id,
	)
	emitf("    indirect_args$: [$]Val = ---; sp -= $\n", id, max(params, 1), params)
	for p in 0 ..< params do emitf("    indirect_args$[$] = stack[sp + $]\n", id, p, p)
	emitf("    switch function_index$ {\n", id)
	for function_index in 0 ..< function_count {
		if !same_function_type(type_index, functions[function_index].type_index) do continue
		emitf("    case $: ", u64(function_index))
		emit(ft.has_result ? "stack[sp] = " : "_ = ")
		emitf("qip_wasm_function_$(instance, indirect_args$[:$]) or_return\n", u64(function_index), id, params)
	}
	emit("    case: trap(instance, .Trap_Indirect_Type); return\n    }\n")
	if ft.has_result do emit("    sp += 1\n")
	adjust(-1 - int(params) + (ft.has_result ? 1 : 0))
	return .None
}

emit_br_table :: proc(r: ^Reader) -> Error {
	count := read_u32(r) or_return
	if count > MAX_CONTROLS do return .Too_Many_Items
	emit("    sp -= 1; switch stack[sp].u32_ {\n")
	for i in 0 ..< count {
		emitf("    case $:\n", u64(i))
		branch(target(read_u32(r) or_return) or_return)
	}
	emit("    case:\n")
	branch(target(read_u32(r) or_return) or_return)
	emit("    }\n")
	return .None
}

emit_bulk_memory :: proc(r: ^Reader) -> Error {
	switch read_u32(r) or_return {
	case 10:
		if (read_u32(r) or_return) != 0 do return .Invalid_Index
		if (read_u32(r) or_return) != 0 do return .Invalid_Index
		adjust(-3)
		emit("    memory_copy(instance, stack[sp - 3].u32_, stack[sp - 2].u32_, stack[sp - 1].u32_) or_return; sp -= 3\n")
	case 11:
		if (read_u32(r) or_return) != 0 do return .Invalid_Index
		adjust(-3)
		emit("    memory_fill(instance, stack[sp - 3].u32_, stack[sp - 2].u32_, stack[sp - 1].u32_) or_return; sp -= 3\n")
	case:
		return .Unsupported_Feature
	}
	return .None
}

open_label :: proc(kind: Control_Kind, arity: u8) -> Control {
	id := next_label
	next_label += 1
	return {kind = kind, id = id, branch_arity = kind == .Loop ? 0 : arity, end_arity = arity, base = height}
}

// Emit through the matching `end`. Returns true when it stopped at `else`.
sequence :: proc(r: ^Reader, allow_else: bool) -> (stopped_at_else: bool, err: Error) {
	for remaining(r) != 0 {
		op := read_byte(r) or_return
		switch op {
		case 0x00:
			emit("    if always() { trap(instance, .Trap_Unreachable); return }\n")
		case 0x01:
		case 0x02:
			control := open_label(.Block, block_arity(r) or_return)
			emitf("    base$ := sp; label$: {\n", u64(control.id), u64(control.id))
			push_control(control) or_return
			if sequence(r, false) or_return do return false, .Invalid_Section
			end_block(control)
			emit("    }\n")
			normalize(control, false)
		case 0x03:
			control := open_label(.Loop, block_arity(r) or_return)
			emitf("    base$ := sp; label$: for {\n", u64(control.id), u64(control.id))
			push_control(control) or_return
			if sequence(r, false) or_return do return false, .Invalid_Section
			end_block(control)
			emitf("    break label$\n    }\n", u64(control.id))
			normalize(control, false)
		case 0x04:
			arity := block_arity(r) or_return
			adjust(-1)
			control := open_label(.If, arity)
			id := u64(control.id)
			emitf("    sp -= 1; condition$ := stack[sp].u32_; base$ := sp; label$: { if condition$ != 0 {\n", id, id, id, id)
			push_control(control) or_return
			if sequence(r, true) or_return {
				emit("    } else {\n")
				height = control.base
				if sequence(r, false) or_return do return false, .Invalid_Section
			}
			end_block(control)
			emit("    } }\n")
			normalize(control, false)
		case 0x05:
			if !allow_else do return false, .Invalid_Section
			return true, .None
		case 0x0b:
			return false, .None
		case 0x0c:
			branch(target(read_u32(r) or_return) or_return)
		case 0x0d:
			control := target(read_u32(r) or_return) or_return
			emit("    sp -= 1; if stack[sp].u32_ != 0 {\n")
			branch(control)
			emit("    }\n")
		case 0x0e:
			emit_br_table(r) or_return
		case 0x0f:
			branch(controls[0])
		case 0x10:
			emit_call(read_u32(r) or_return) or_return
		case 0x11:
			emit_call_indirect(r) or_return
		case 0x1a:
			emit("    sp -= 1\n")
		case 0x1b:
			emit("    sp -= 1; if stack[sp].u32_ == 0 { sp -= 1; stack[sp - 1] = stack[sp] } else { sp -= 1 }\n")
		case 0x20:
			emitf("    stack[sp] = locals[$]; sp += 1\n", u64(read_u32(r) or_return))
		case 0x21:
			emitf("    sp -= 1; locals[$] = stack[sp]\n", u64(read_u32(r) or_return))
		case 0x22:
			emitf("    locals[$] = stack[sp - 1]\n", u64(read_u32(r) or_return))
		case 0x23:
			emitf("    stack[sp] = instance.globals[$]; sp += 1\n", u64(read_u32(r) or_return))
		case 0x24:
			emitf("    sp -= 1; instance.globals[$] = stack[sp]\n", u64(read_u32(r) or_return))
		case 0x28 ..= 0x35:
			emit_load(op, r) or_return
		case 0x36 ..= 0x3e:
			emit_store(op, r) or_return
		case 0x3f:
			if (read_byte(r) or_return) != 0 do return false, .Invalid_Index
			emitf("    stack[sp].u32_ = $; sp += 1\n", u64(memory_min_pages))
		case 0x40:
			return false, .Unsupported_Feature
		case 0x41:
			emitf("    stack[sp].u32_ = $; sp += 1\n", u64(read_s32(r) or_return))
		case 0x42:
			emitf("    stack[sp].u64_ = $; sp += 1\n", read_s64(r) or_return)
		case 0x43:
			emitf("    stack[sp].u32_ = $; sp += 1\n", u64(read_fixed_u32(r) or_return))
		case 0x44:
			emitf("    stack[sp].u64_ = $; sp += 1\n", read_fixed_u64(r) or_return)
		case 0x45: unary("u32_ = b32(stack[sp - 1].u32_ == 0)")
		case 0x46: compare("stack[sp - 2].u32_ == stack[sp - 1].u32_")
		case 0x47: compare("stack[sp - 2].u32_ != stack[sp - 1].u32_")
		case 0x48: compare("stack[sp - 2].i32_ < stack[sp - 1].i32_")
		case 0x49: compare("stack[sp - 2].u32_ < stack[sp - 1].u32_")
		case 0x4a: compare("stack[sp - 2].i32_ > stack[sp - 1].i32_")
		case 0x4b: compare("stack[sp - 2].u32_ > stack[sp - 1].u32_")
		case 0x4c: compare("stack[sp - 2].i32_ <= stack[sp - 1].i32_")
		case 0x4d: compare("stack[sp - 2].u32_ <= stack[sp - 1].u32_")
		case 0x4e: compare("stack[sp - 2].i32_ >= stack[sp - 1].i32_")
		case 0x4f: compare("stack[sp - 2].u32_ >= stack[sp - 1].u32_")
		case 0x50: unary("u32_ = b32(stack[sp - 1].u64_ == 0)")
		case 0x51: compare("stack[sp - 2].u64_ == stack[sp - 1].u64_")
		case 0x52: compare("stack[sp - 2].u64_ != stack[sp - 1].u64_")
		case 0x53: compare("stack[sp - 2].i64_ < stack[sp - 1].i64_")
		case 0x54: compare("stack[sp - 2].u64_ < stack[sp - 1].u64_")
		case 0x55: compare("stack[sp - 2].i64_ > stack[sp - 1].i64_")
		case 0x56: compare("stack[sp - 2].u64_ > stack[sp - 1].u64_")
		case 0x57: compare("stack[sp - 2].i64_ <= stack[sp - 1].i64_")
		case 0x58: compare("stack[sp - 2].u64_ <= stack[sp - 1].u64_")
		case 0x59: compare("stack[sp - 2].i64_ >= stack[sp - 1].i64_")
		case 0x5a: compare("stack[sp - 2].u64_ >= stack[sp - 1].u64_")
		case 0x5b: compare("stack[sp - 2].f32_ == stack[sp - 1].f32_")
		case 0x5c: compare("stack[sp - 2].f32_ != stack[sp - 1].f32_")
		case 0x5d: compare("stack[sp - 2].f32_ < stack[sp - 1].f32_")
		case 0x5e: compare("stack[sp - 2].f32_ > stack[sp - 1].f32_")
		case 0x5f: compare("stack[sp - 2].f32_ <= stack[sp - 1].f32_")
		case 0x60: compare("stack[sp - 2].f32_ >= stack[sp - 1].f32_")
		case 0x61: compare("stack[sp - 2].f64_ == stack[sp - 1].f64_")
		case 0x62: compare("stack[sp - 2].f64_ != stack[sp - 1].f64_")
		case 0x63: compare("stack[sp - 2].f64_ < stack[sp - 1].f64_")
		case 0x64: compare("stack[sp - 2].f64_ > stack[sp - 1].f64_")
		case 0x65: compare("stack[sp - 2].f64_ <= stack[sp - 1].f64_")
		case 0x66: compare("stack[sp - 2].f64_ >= stack[sp - 1].f64_")
		case 0x67: unary("u32_ = intrinsics.count_leading_zeros(stack[sp - 1].u32_)")
		case 0x68: unary("u32_ = intrinsics.count_trailing_zeros(stack[sp - 1].u32_)")
		case 0x69: unary("u32_ = intrinsics.count_ones(stack[sp - 1].u32_)")
		case 0x6a: binary("u32_", "stack[sp - 2].u32_ + stack[sp - 1].u32_")
		case 0x6b: binary("u32_", "stack[sp - 2].u32_ - stack[sp - 1].u32_")
		case 0x6c: binary("u32_", "stack[sp - 2].u32_ * stack[sp - 1].u32_")
		case 0x6d: emit("    div_s32(instance, &stack[sp - 2], stack[sp - 1].i32_) or_return; sp -= 1\n")
		case 0x6e: emit("    if stack[sp - 1].u32_ == 0 { trap(instance, .Trap_Div_Zero); return }; stack[sp - 2].u32_ /= stack[sp - 1].u32_; sp -= 1\n")
		case 0x6f: emit("    rem_s32(instance, &stack[sp - 2], stack[sp - 1].i32_) or_return; sp -= 1\n")
		case 0x70: emit("    if stack[sp - 1].u32_ == 0 { trap(instance, .Trap_Div_Zero); return }; stack[sp - 2].u32_ %= stack[sp - 1].u32_; sp -= 1\n")
		case 0x71: binary("u32_", "stack[sp - 2].u32_ & stack[sp - 1].u32_")
		case 0x72: binary("u32_", "stack[sp - 2].u32_ | stack[sp - 1].u32_")
		case 0x73: binary("u32_", "stack[sp - 2].u32_ ~ stack[sp - 1].u32_")
		case 0x74: binary("u32_", "stack[sp - 2].u32_ << (stack[sp - 1].u32_ & 31)")
		case 0x75: binary("i32_", "stack[sp - 2].i32_ >> (stack[sp - 1].u32_ & 31)")
		case 0x76: binary("u32_", "stack[sp - 2].u32_ >> (stack[sp - 1].u32_ & 31)")
		case 0x77: binary("u32_", "rotl32(stack[sp - 2].u32_, stack[sp - 1].u32_)")
		case 0x78: binary("u32_", "rotr32(stack[sp - 2].u32_, stack[sp - 1].u32_)")
		case 0x79: unary("u64_ = intrinsics.count_leading_zeros(stack[sp - 1].u64_)")
		case 0x7a: unary("u64_ = intrinsics.count_trailing_zeros(stack[sp - 1].u64_)")
		case 0x7b: unary("u64_ = intrinsics.count_ones(stack[sp - 1].u64_)")
		case 0x7c: binary("u64_", "stack[sp - 2].u64_ + stack[sp - 1].u64_")
		case 0x7d: binary("u64_", "stack[sp - 2].u64_ - stack[sp - 1].u64_")
		case 0x7e: binary("u64_", "stack[sp - 2].u64_ * stack[sp - 1].u64_")
		case 0x7f: emit("    div_s64(instance, &stack[sp - 2], stack[sp - 1].i64_) or_return; sp -= 1\n")
		case 0x80: emit("    if stack[sp - 1].u64_ == 0 { trap(instance, .Trap_Div_Zero); return }; stack[sp - 2].u64_ /= stack[sp - 1].u64_; sp -= 1\n")
		case 0x81: emit("    rem_s64(instance, &stack[sp - 2], stack[sp - 1].i64_) or_return; sp -= 1\n")
		case 0x82: emit("    if stack[sp - 1].u64_ == 0 { trap(instance, .Trap_Div_Zero); return }; stack[sp - 2].u64_ %= stack[sp - 1].u64_; sp -= 1\n")
		case 0x83: binary("u64_", "stack[sp - 2].u64_ & stack[sp - 1].u64_")
		case 0x84: binary("u64_", "stack[sp - 2].u64_ | stack[sp - 1].u64_")
		case 0x85: binary("u64_", "stack[sp - 2].u64_ ~ stack[sp - 1].u64_")
		case 0x86: binary("u64_", "stack[sp - 2].u64_ << (stack[sp - 1].u64_ & 63)")
		case 0x87: binary("i64_", "stack[sp - 2].i64_ >> (stack[sp - 1].u64_ & 63)")
		case 0x88: binary("u64_", "stack[sp - 2].u64_ >> (stack[sp - 1].u64_ & 63)")
		case 0x89: binary("u64_", "rotl64(stack[sp - 2].u64_, stack[sp - 1].u64_)")
		case 0x8a: binary("u64_", "rotr64(stack[sp - 2].u64_, stack[sp - 1].u64_)")
		case 0x8b: unary("f32_ = abs_f32(stack[sp - 1].f32_)")
		case 0x8c: unary("f32_ = neg_f32(stack[sp - 1].f32_)")
		case 0x8d: unary("f32_ = math.ceil(stack[sp - 1].f32_)")
		case 0x8e: unary("f32_ = math.floor(stack[sp - 1].f32_)")
		case 0x8f: unary("f32_ = math.trunc(stack[sp - 1].f32_)")
		case 0x90: unary("f32_ = nearest_f32(stack[sp - 1].f32_)")
		case 0x91: unary("f32_ = intrinsics.sqrt(stack[sp - 1].f32_)")
		case 0x92: binary("f32_", "stack[sp - 2].f32_ + stack[sp - 1].f32_")
		case 0x93: binary("f32_", "stack[sp - 2].f32_ - stack[sp - 1].f32_")
		case 0x94: binary("f32_", "stack[sp - 2].f32_ * stack[sp - 1].f32_")
		case 0x95: binary("f32_", "stack[sp - 2].f32_ / stack[sp - 1].f32_")
		case 0x96: binary("f32_", "min_f32(stack[sp - 2].f32_, stack[sp - 1].f32_)")
		case 0x97: binary("f32_", "max_f32(stack[sp - 2].f32_, stack[sp - 1].f32_)")
		case 0x98: binary("f32_", "copy_sign_f32(stack[sp - 2].f32_, stack[sp - 1].f32_)")
		case 0x99: unary("f64_ = abs_f64(stack[sp - 1].f64_)")
		case 0x9a: unary("f64_ = neg_f64(stack[sp - 1].f64_)")
		case 0x9b: unary("f64_ = math.ceil(stack[sp - 1].f64_)")
		case 0x9c: unary("f64_ = math.floor(stack[sp - 1].f64_)")
		case 0x9d: unary("f64_ = math.trunc(stack[sp - 1].f64_)")
		case 0x9e: unary("f64_ = nearest_f64(stack[sp - 1].f64_)")
		case 0x9f: unary("f64_ = intrinsics.sqrt(stack[sp - 1].f64_)")
		case 0xa0: binary("f64_", "stack[sp - 2].f64_ + stack[sp - 1].f64_")
		case 0xa1: binary("f64_", "stack[sp - 2].f64_ - stack[sp - 1].f64_")
		case 0xa2: binary("f64_", "stack[sp - 2].f64_ * stack[sp - 1].f64_")
		case 0xa3: binary("f64_", "stack[sp - 2].f64_ / stack[sp - 1].f64_")
		case 0xa4: binary("f64_", "min_f64(stack[sp - 2].f64_, stack[sp - 1].f64_)")
		case 0xa5: binary("f64_", "max_f64(stack[sp - 2].f64_, stack[sp - 1].f64_)")
		case 0xa6: binary("f64_", "copy_sign_f64(stack[sp - 2].f64_, stack[sp - 1].f64_)")
		case 0xa7: unary("u32_ = u32(stack[sp - 1].u64_)")
		case 0xa8: unary("u32_ = trunc_i32_f32_s(instance, stack[sp - 1].f32_) or_return")
		case 0xa9: unary("u32_ = trunc_i32_f32_u(instance, stack[sp - 1].f32_) or_return")
		case 0xaa: unary("u32_ = trunc_i32_f64_s(instance, stack[sp - 1].f64_) or_return")
		case 0xab: unary("u32_ = trunc_i32_f64_u(instance, stack[sp - 1].f64_) or_return")
		case 0xac: unary("i64_ = i64(stack[sp - 1].i32_)")
		case 0xad: unary("u64_ = u64(stack[sp - 1].u32_)")
		case 0xae: unary("u64_ = trunc_i64_f32_s(instance, stack[sp - 1].f32_) or_return")
		case 0xaf: unary("u64_ = trunc_i64_f32_u(instance, stack[sp - 1].f32_) or_return")
		case 0xb0: unary("u64_ = trunc_i64_f64_s(instance, stack[sp - 1].f64_) or_return")
		case 0xb1: unary("u64_ = trunc_i64_f64_u(instance, stack[sp - 1].f64_) or_return")
		case 0xb2: unary("f32_ = f32(stack[sp - 1].i32_)")
		case 0xb3: unary("f32_ = f32(stack[sp - 1].u32_)")
		case 0xb4: unary("f32_ = f32(stack[sp - 1].i64_)")
		case 0xb5: unary("f32_ = f32(stack[sp - 1].u64_)")
		case 0xb6: unary("f32_ = f32(stack[sp - 1].f64_)")
		case 0xb7: unary("f64_ = f64(stack[sp - 1].i32_)")
		case 0xb8: unary("f64_ = f64(stack[sp - 1].u32_)")
		case 0xb9: unary("f64_ = f64(stack[sp - 1].i64_)")
		case 0xba: unary("f64_ = f64(stack[sp - 1].u64_)")
		case 0xbb: unary("f64_ = f64(stack[sp - 1].f32_)")
		case 0xbc, 0xbd, 0xbe, 0xbf:
		// Reinterpretations share the same `Val` bits.
		case 0xc0: unary("i32_ = i32(i8(stack[sp - 1].u32_))")
		case 0xc1: unary("i32_ = i32(i16(stack[sp - 1].u32_))")
		case 0xc2: unary("i64_ = i64(i8(stack[sp - 1].u64_))")
		case 0xc3: unary("i64_ = i64(i16(stack[sp - 1].u64_))")
		case 0xc4: unary("i64_ = i64(i32(stack[sp - 1].u64_))")
		case 0xfc:
			emit_bulk_memory(r) or_return
		case:
			return false, .Unsupported_Feature
		}
		adjust(simple_stack_effect(op))
	}
	return false, .Unexpected_Eof
}

// Generated source sections

write_preamble :: proc(hash_hex: string, contract: Contract) {
	emit("// Generated by qip-component-to-odin.\n// Source SHA-256: ")
	emit(hash_hex)
	emit(".\n// The package name carries the hash so translated components can be linked\n// into one program; import it under an alias.\npackage qip_component_")
	emit(hash_hex[:12])
	emit("\n\nimport \"base:intrinsics\"\nimport \"core:math\"\n\n")
	emitf("MEMORY_SIZE :: $\n", u64(memory_min_pages) * 65536)
	emitf("MEMORY_PAGES :: $\n", u64(memory_min_pages))
	emitf("INPUT_OFFSET :: $\n", u64(contract.input_offset))
	emitf("INPUT_CAPACITY :: $\n", u64(contract.input_capacity))
	emitf("OUTPUT_CAPACITY :: $\n", u64(contract.output_capacity))
	emit("CALL_DEPTH_LIMIT :: 1024\n")
	emit(`
Status :: enum u32 {
	Ok = 0,
	Input_Too_Large = 1,
	Output_Too_Large = 2,
	Invalid_Argument = 3,
	Memory_Too_Small = 4,
	Stale_Instance = 5,
	Rejected = 6,
	Trap_Unreachable = 16,
	Trap_Out_Of_Bounds = 17,
	Trap_Call_Depth = 18,
	Trap_Div_Zero = 19,
	Trap_Integer_Overflow = 20,
	Trap_Invalid_Conversion = 21,
	Trap_Table_Out_Of_Bounds = 22,
	Trap_Indirect_Null = 23,
	Trap_Indirect_Type = 24,
}

required_dirty_words :: proc "contextless" (memory_size: int) -> int {
	return (((memory_size + 65535) >> 16) + 63) >> 6
}

// Workspace is caller-owned memory shared by every translated component that
// runs in it. Initializing a component zeroes only the pages a previous
// component dirtied.
Workspace :: struct {
	memory:      []u8,
	generation:  u64,
	dirty_pages: []u64,
}

workspace_init :: proc "contextless" (memory: []u8, dirty_pages: []u64) -> (workspace: Workspace, status: Status) {
	if len(memory) < MEMORY_SIZE || len(dirty_pages) < required_dirty_words(len(memory)) {
		return {}, .Memory_Too_Small
	}
	intrinsics.mem_zero(raw_data(memory), len(memory))
	intrinsics.mem_zero(raw_data(dirty_pages), len(dirty_pages) * size_of(u64))
	return Workspace{memory = memory, dirty_pages = dirty_pages}, .Ok
}

@(private)
Val :: struct #raw_union {
	u32_: u32,
	i32_: i32,
	u64_: u64,
	i64_: i64,
	f32_: f32,
	f64_: f64,
}

`)
	globals_len := u64(max(global_count, 1))
	emitf(`Instance :: struct {
	memory:               []u8,
	generation:           ^u64,
	dirty_pages:          []u64,
	workspace_generation: u64,
	globals:              [$]Val,
	call_depth:           u32,
	trap_status:          Status,
}

`, globals_len)
	size := max(table_size, 1)
	emitf("@(private)\nTABLE := [$]u32{", u64(size))
	for t in 0 ..< size {
		if t % 16 == 0 do emit("\n\t")
		emit_u64(u64(t < table_size ? table_elements[t] : NO_FUNCTION))
		emit(", ")
	}
	emit("\n}\n\n")
}

write_runtime :: proc() {
	emit(`@(private)
trap :: #force_inline proc "contextless" (instance: ^Instance, status: Status) {
	instance.trap_status = status
}

@(private)
always :: #force_inline proc "contextless" () -> bool {
	return true
}

@(private)
b32 :: #force_inline proc "contextless" (b: bool) -> u32 {
	return 1 if b else 0
}

@(private)
mark_dirty :: proc "contextless" (instance: ^Instance, address: int, width: int) {
	if width == 0 do return
	last := (address + width - 1) >> 16
	for page := address >> 16; page <= last; page += 1 {
		instance.dirty_pages[page >> 6] |= u64(1) << uint(page & 63)
	}
}

@(private)
clear_except :: proc "contextless" (workspace: ^$W, keep: int, keep_size: int) -> u32 {
	keep_end := keep + keep_size
	pages := (len(workspace.memory) + 65535) >> 16
	count: u32 = 0
	for page in 0 ..< pages {
		mask := u64(1) << uint(page & 63)
		if workspace.dirty_pages[page >> 6] & mask == 0 do continue
		start := page << 16
		end := min(start + 65536, len(workspace.memory))
		if start < keep && start < keep_end {
			stop := min(keep, end)
			intrinsics.mem_zero(&workspace.memory[start], stop - start)
		}
		if end > keep_end && end > keep {
			from := max(keep_end, start)
			intrinsics.mem_zero(&workspace.memory[from], end - from)
		}
		workspace.dirty_pages[page >> 6] &~= mask
		count += 1
	}
	if keep_size != 0 {
		for page := keep >> 16; page <= (keep_end - 1) >> 16; page += 1 {
			workspace.dirty_pages[page >> 6] |= u64(1) << uint(page & 63)
		}
	}
	workspace.generation += 1
	if workspace.generation == 0 do workspace.generation = 1
	return count
}

// Zero every dirty page and invalidate instances using the workspace.
clear_workspace :: proc "contextless" (workspace: ^$W) -> u32 {
	return clear_except(workspace, 0, 0)
}

@(private)
range_ptr :: #force_inline proc "contextless" (i: ^Instance, address: u32, offset: u32, width: int) -> (p: rawptr, ok: bool) {
	start := u64(address) + u64(offset)
	if start + u64(width) > u64(len(i.memory)) {
		trap(i, .Trap_Out_Of_Bounds)
		return nil, false
	}
	return &raw_data(i.memory)[start], true
}

@(private)
write_ptr :: #force_inline proc "contextless" (i: ^Instance, address: u32, offset: u32, width: int) -> (p: rawptr, ok: bool) {
	p = range_ptr(i, address, offset, width) or_return
	mark_dirty(i, int(uintptr(p) - uintptr(raw_data(i.memory))), width)
	return p, true
}

@(private) load_u32 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 4) or_return; v.u32_ = u32(intrinsics.unaligned_load((^u32le)(p))); return v, true }
@(private) load_u64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 8) or_return; v.u64_ = u64(intrinsics.unaligned_load((^u64le)(p))); return v, true }
@(private) load_i8_i32 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 1) or_return; v.i32_ = i32((^i8)(p)^); return v, true }
@(private) load_u8_i32 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 1) or_return; v.u32_ = u32((^u8)(p)^); return v, true }
@(private) load_i16_i32 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 2) or_return; v.i32_ = i32(intrinsics.unaligned_load((^i16le)(p))); return v, true }
@(private) load_u16_i32 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 2) or_return; v.u32_ = u32(intrinsics.unaligned_load((^u16le)(p))); return v, true }
@(private) load_i8_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 1) or_return; v.i64_ = i64((^i8)(p)^); return v, true }
@(private) load_u8_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 1) or_return; v.u64_ = u64((^u8)(p)^); return v, true }
@(private) load_i16_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 2) or_return; v.i64_ = i64(intrinsics.unaligned_load((^i16le)(p))); return v, true }
@(private) load_u16_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 2) or_return; v.u64_ = u64(intrinsics.unaligned_load((^u16le)(p))); return v, true }
@(private) load_i32_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 4) or_return; v.i64_ = i64(intrinsics.unaligned_load((^i32le)(p))); return v, true }
@(private) load_u32_i64 :: proc "contextless" (i: ^Instance, a, o: u32) -> (v: Val, ok: bool) { p := range_ptr(i, a, o, 4) or_return; v.u64_ = u64(intrinsics.unaligned_load((^u32le)(p))); return v, true }

@(private) store_u32 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 4) or_return; intrinsics.unaligned_store((^u32le)(p), u32le(v.u32_)); return true }
@(private) store_u64 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 8) or_return; intrinsics.unaligned_store((^u64le)(p), u64le(v.u64_)); return true }
@(private) store8_i32 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 1) or_return; (^u8)(p)^ = u8(v.u32_); return true }
@(private) store16_i32 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 2) or_return; intrinsics.unaligned_store((^u16le)(p), u16le(v.u32_)); return true }
@(private) store8_i64 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 1) or_return; (^u8)(p)^ = u8(v.u64_); return true }
@(private) store16_i64 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 2) or_return; intrinsics.unaligned_store((^u16le)(p), u16le(v.u64_)); return true }
@(private) store32_i64 :: proc "contextless" (i: ^Instance, a, o: u32, v: Val) -> bool { p := write_ptr(i, a, o, 4) or_return; intrinsics.unaligned_store((^u32le)(p), u32le(v.u64_)); return true }

@(private)
memory_copy :: proc "contextless" (i: ^Instance, dst, src, n: u32) -> bool {
	size := u64(len(i.memory))
	if u64(dst) + u64(n) > size || u64(src) + u64(n) > size {
		trap(i, .Trap_Out_Of_Bounds)
		return false
	}
	mark_dirty(i, int(dst), int(n))
	copy(i.memory[int(dst):int(dst) + int(n)], i.memory[int(src):int(src) + int(n)])
	return true
}

@(private)
memory_fill :: proc "contextless" (i: ^Instance, dst, value, n: u32) -> bool {
	if u64(dst) + u64(n) > u64(len(i.memory)) {
		trap(i, .Trap_Out_Of_Bounds)
		return false
	}
	mark_dirty(i, int(dst), int(n))
	for &b in i.memory[int(dst):int(dst) + int(n)] do b = u8(value)
	return true
}

@(private) rotl32 :: #force_inline proc "contextless" (x, n: u32) -> u32 { s := n & 31; return (x << s) | (x >> ((32 - s) & 31)) }
@(private) rotr32 :: #force_inline proc "contextless" (x, n: u32) -> u32 { s := n & 31; return (x >> s) | (x << ((32 - s) & 31)) }
@(private) rotl64 :: #force_inline proc "contextless" (x, n: u64) -> u64 { s := n & 63; return (x << s) | (x >> ((64 - s) & 63)) }
@(private) rotr64 :: #force_inline proc "contextless" (x, n: u64) -> u64 { s := n & 63; return (x >> s) | (x << ((64 - s) & 63)) }

@(private) div_s32 :: proc "contextless" (i: ^Instance, lhs: ^Val, b: i32) -> bool { a := lhs.i32_; if b == 0 { trap(i, .Trap_Div_Zero); return false }; if a == min(i32) && b == -1 { trap(i, .Trap_Integer_Overflow); return false }; lhs.i32_ = a / b; return true }
@(private) rem_s32 :: proc "contextless" (i: ^Instance, lhs: ^Val, b: i32) -> bool { a := lhs.i32_; if b == 0 { trap(i, .Trap_Div_Zero); return false }; lhs.i32_ = b == -1 ? 0 : a % b; return true }
@(private) div_s64 :: proc "contextless" (i: ^Instance, lhs: ^Val, b: i64) -> bool { a := lhs.i64_; if b == 0 { trap(i, .Trap_Div_Zero); return false }; if a == min(i64) && b == -1 { trap(i, .Trap_Integer_Overflow); return false }; lhs.i64_ = a / b; return true }
@(private) rem_s64 :: proc "contextless" (i: ^Instance, lhs: ^Val, b: i64) -> bool { a := lhs.i64_; if b == 0 { trap(i, .Trap_Div_Zero); return false }; lhs.i64_ = b == -1 ? 0 : a % b; return true }

@(private) abs_f32 :: #force_inline proc "contextless" (x: f32) -> f32 { return transmute(f32)(transmute(u32)x & 0x7fffffff) }
@(private) abs_f64 :: #force_inline proc "contextless" (x: f64) -> f64 { return transmute(f64)(transmute(u64)x & 0x7fffffffffffffff) }
@(private) neg_f32 :: #force_inline proc "contextless" (x: f32) -> f32 { return transmute(f32)(transmute(u32)x ~ 0x80000000) }
@(private) neg_f64 :: #force_inline proc "contextless" (x: f64) -> f64 { return transmute(f64)(transmute(u64)x ~ 0x8000000000000000) }
@(private) copy_sign_f32 :: #force_inline proc "contextless" (m, s: f32) -> f32 { return transmute(f32)((transmute(u32)m & 0x7fffffff) | (transmute(u32)s & 0x80000000)) }
@(private) copy_sign_f64 :: #force_inline proc "contextless" (m, s: f64) -> f64 { return transmute(f64)((transmute(u64)m & 0x7fffffffffffffff) | (transmute(u64)s & 0x8000000000000000)) }
@(private) min_f32 :: proc "contextless" (a, b: f32) -> f32 { if a != a || b != b do return transmute(f32)u32(0x7fc00000); if a == b do return a == 0 ? transmute(f32)(transmute(u32)a | transmute(u32)b) : a; return a < b ? a : b }
@(private) min_f64 :: proc "contextless" (a, b: f64) -> f64 { if a != a || b != b do return transmute(f64)u64(0x7ff8000000000000); if a == b do return a == 0 ? transmute(f64)(transmute(u64)a | transmute(u64)b) : a; return a < b ? a : b }
@(private) max_f32 :: proc "contextless" (a, b: f32) -> f32 { if a != a || b != b do return transmute(f32)u32(0x7fc00000); if a == b do return a == 0 ? transmute(f32)(transmute(u32)a & transmute(u32)b) : a; return a > b ? a : b }
@(private) max_f64 :: proc "contextless" (a, b: f64) -> f64 { if a != a || b != b do return transmute(f64)u64(0x7ff8000000000000); if a == b do return a == 0 ? transmute(f64)(transmute(u64)a & transmute(u64)b) : a; return a > b ? a : b }
@(private) nearest_f32 :: proc "contextless" (x: f32) -> f32 {
	if transmute(u32)x & 0x7f800000 == 0x7f800000 || x == 0 do return x
	lower := math.floor(x)
	fraction := x - lower
	result := lower
	if fraction > 0.5 || (fraction == 0.5 && i64(lower) & 1 != 0) do result = lower + 1
	return result == 0 ? copy_sign_f32(result, x) : result
}
@(private) nearest_f64 :: proc "contextless" (x: f64) -> f64 {
	if transmute(u64)x & 0x7ff0000000000000 == 0x7ff0000000000000 || x == 0 do return x
	lower := math.floor(x)
	fraction := x - lower
	result := lower
	if fraction > 0.5 || (fraction == 0.5 && i64(lower) & 1 != 0) do result = lower + 1
	return result == 0 ? copy_sign_f64(result, x) : result
}

@(private) trunc_i32_f32_s :: proc "contextless" (i: ^Instance, x: f32) -> (u32, bool) { if x != x || x < -2147483648.0 || x >= 2147483648.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return transmute(u32)i32(x), true }
@(private) trunc_i32_f32_u :: proc "contextless" (i: ^Instance, x: f32) -> (u32, bool) { if x != x || x <= -1.0 || x >= 4294967296.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return u32(x), true }
@(private) trunc_i32_f64_s :: proc "contextless" (i: ^Instance, x: f64) -> (u32, bool) { if x != x || x <= -2147483649.0 || x >= 2147483648.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return transmute(u32)i32(x), true }
@(private) trunc_i32_f64_u :: proc "contextless" (i: ^Instance, x: f64) -> (u32, bool) { if x != x || x <= -1.0 || x >= 4294967296.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return u32(x), true }
@(private) trunc_i64_f32_s :: proc "contextless" (i: ^Instance, x: f32) -> (u64, bool) { if x != x || x < -9223372036854775808.0 || x >= 9223372036854775808.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return transmute(u64)i64(x), true }
@(private) trunc_i64_f32_u :: proc "contextless" (i: ^Instance, x: f32) -> (u64, bool) { if x != x || x <= -1.0 || x >= 18446744073709551616.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return u64(x), true }
@(private) trunc_i64_f64_s :: proc "contextless" (i: ^Instance, x: f64) -> (u64, bool) { if x != x || x < -9223372036854775808.0 || x >= 9223372036854775808.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return transmute(u64)i64(x), true }
@(private) trunc_i64_f64_u :: proc "contextless" (i: ^Instance, x: f64) -> (u64, bool) { if x != x || x <= -1.0 || x >= 18446744073709551616.0 { trap(i, .Trap_Invalid_Conversion); return 0, false }; return u64(x), true }

`)
}

// Data segments become string constants, which Odin compiles much faster than
// large array literals. Each constant holds one chunk, because a single
// multi-megabyte literal overflows the Odin compiler's static arena.
DATA_CHUNK :: 16384

all_zero :: proc(bytes: []u8) -> bool {
	for b in bytes do if b != 0 do return false
	return true
}

write_data :: proc() -> Error {
	hex := "0123456789abcdef"
	for d in 0 ..< data_count {
		segment := data_segments[d]
		if segment.passive do return .Unsupported_Feature
		for start := 0; start < len(segment.bytes); start += DATA_CHUNK {
			chunk := segment.bytes[start:min(start + DATA_CHUNK, len(segment.bytes))]
			// init starts from zeroed memory, so zero chunks need no constant.
			if all_zero(chunk) do continue
			emitf("@(private)\nDATA_$_$ :: \"", u64(d), u64(start / DATA_CHUNK))
			for b in chunk {
				switch b {
				case '"', '\\':
					emit("\\")
					emit(string([]u8{b}))
				case 0x20 ..= 0x7e:
					emit(string([]u8{b}))
				case:
					emit("\\x")
					emit(string([]u8{hex[b >> 4], hex[b & 15]}))
				}
			}
			emit("\"\n\n")
		}
	}
	return .None
}

write_function :: proc(index: u32) -> Error {
	function := functions[index]
	ft := types[function.type_index]
	r := Reader {
		data = function.body,
	}
	groups := read_u32(&r) or_return
	local_count := u64(ft.params_len)
	for _ in 0 ..< groups {
		count := read_u32(&r) or_return
		_ = read_val_type(&r) or_return
		if u64(count) > 65536 - local_count do return .Too_Many_Items
		local_count += u64(count)
	}
	emitf(
		`@(private)
qip_wasm_function_$ :: proc "contextless" (instance: ^Instance, args: []Val) -> (result: Val, ok: bool) {
	stack: [`,
		u64(index),
	)
	// Patched with the maximum stack height once the body has been emitted.
	stack_size_pos := out_pos
	emit("          ")
	emitf(
		`]Val = ---
	locals: [$]Val
	sp := 0
	instance.call_depth += 1
	if instance.call_depth > CALL_DEPTH_LIMIT { trap(instance, .Trap_Call_Depth); return }
	defer instance.call_depth -= 1
	function_exit: {
`,
		max(local_count, 1),
	)
	for p in 0 ..< u64(ft.params_len) do emitf("    locals[$] = args[$]\n", p, p)
	control_count = 0
	next_label = 0
	next_call = 0
	height = 0
	max_height = 0
	arity: u8 = ft.has_result ? 1 : 0
	push_control({kind = .Function, id = max(u32), branch_arity = arity, end_arity = arity}) or_return
	if sequence(&r, false) or_return do return .Invalid_Section
	if remaining(&r) != 0 do return .Invalid_Section
	emit("    }\n")
	if ft.has_result do emit("\tresult = stack[sp - 1]\n")
	emit("\tok = true\n\treturn\n}\n\n")
	if !out_overflow {
		size := max(max_height, 1)
		for i := stack_size_pos + 9; size > 0; i -= 1 {
			output_buf[i] = '0' + u8(size % 10)
			size /= 10
		}
	}
	return .None
}

write_init :: proc() -> Error {
	emit(`// Bind an instance to the workspace. The caller writes input at INPUT_OFFSET
// before calling init; init keeps those bytes and resets everything else.
init :: proc "contextless" (instance: ^Instance, workspace: ^$W, input_size: u32) -> Status {
	if len(workspace.memory) < MEMORY_SIZE || len(workspace.dirty_pages) < required_dirty_words(len(workspace.memory)) {
		return .Memory_Too_Small
	}
	if input_size > INPUT_CAPACITY do return .Input_Too_Large
	_ = clear_except(workspace, INPUT_OFFSET, int(input_size))
	instance^ = Instance {
		memory               = workspace.memory[:MEMORY_SIZE],
		generation           = &workspace.generation,
		dirty_pages          = workspace.dirty_pages,
		workspace_generation = workspace.generation,
	}
`)
	for g in 0 ..< global_count {
		global := globals[g]
		switch global.value_type {
		case .I32, .F32:
			emitf("\tinstance.globals[$].u32_ = $\n", u64(g), global.initial & 0xffffffff)
		case .I64, .F64:
			emitf("\tinstance.globals[$].u64_ = $\n", u64(g), global.initial)
		}
	}
	for d in 0 ..< data_count {
		segment := data_segments[d]
		if segment.passive do return .Unsupported_Feature
		end := u64(segment.offset) + u64(len(segment.bytes))
		if end > u64(memory_min_pages) * 65536 do return .Invalid_Section
		for start := 0; start < len(segment.bytes); start += DATA_CHUNK {
			stop := min(start + DATA_CHUNK, len(segment.bytes))
			if all_zero(segment.bytes[start:stop]) do continue
			emitf(
				"\tcopy(instance.memory[$:$], DATA_$_$)\n",
				u64(segment.offset) + u64(start),
				u64(segment.offset) + u64(stop),
				u64(d),
				u64(start / DATA_CHUNK),
			)
		}
		if len(segment.bytes) != 0 {
			emitf("\tmark_dirty(instance, $, $)\n", u64(segment.offset), u64(len(segment.bytes)))
		}
	}
	emit("\treturn .Ok\n}\n\n")
	return .None
}

write_wrapper :: proc(contract: Contract) {
	emitf(
		`dirty_page_count :: proc "contextless" (instance: ^Instance) -> u32 {
	if instance.workspace_generation != instance.generation^ do return 0
	count: u32 = 0
	for word in instance.dirty_pages do count += u32(intrinsics.count_ones(word))
	return count
}

// Run the component on input_size bytes at INPUT_OFFSET. On success the output
// is memory[output_offset:][:output_size] in the workspace.
render :: proc "contextless" (instance: ^Instance, input_size: u32) -> (output_offset: u32, output_size: u32, status: Status) {
	if instance.workspace_generation != instance.generation^ do return 0, 0, .Stale_Instance
	if input_size > INPUT_CAPACITY do return 0, 0, .Input_Too_Large
	instance.call_depth = 0
	instance.trap_status = .Ok
	mark_dirty(instance, INPUT_OFFSET, int(input_size))
	args := [1]Val{{u32_ = input_size}}
	result, ok := qip_wasm_function_$(instance, args[:])
	if !ok {
		instance.call_depth = 0
		return 0, 0, instance.trap_status
	}
	bits := result.u64_
	output_size = u32(bits)
	if bits >> 63 != 0 do return 0, output_size, .Rejected
	output_offset = u32((bits >> 32) & 0x7fff_ffff)
	if output_size > OUTPUT_CAPACITY || u64(output_offset) + u64(output_size) > MEMORY_SIZE {
		return output_offset, output_size, .Output_Too_Large
	}
	return output_offset, output_size, .Ok
}
`,
		u64(contract.render),
	)
}

generate :: proc(wasm: []u8) -> (value: int, err: Error) {
	parse_module(wasm) or_return
	contract := read_contract() or_return
	hash_hex: [64]u8
	sha256_hex(wasm, &hash_hex)
	out_pos = 0
	out_overflow = false
	write_preamble(string(hash_hex[:]), contract)
	write_runtime()
	write_data() or_return
	for i in 0 ..< function_count do write_function(i) or_return
	write_init() or_return
	write_wrapper(contract)
	if out_overflow do return 0, .Output_Too_Large
	return out_pos, .None
}

@(export)
render :: proc "c" (input_size: u32) -> u64 {
	context = runtime.default_context()
	if input_size > INPUT_CAP do intrinsics.trap()
	size, err := generate(input_buf[:input_size])
	if err != .None do intrinsics.trap()
	return u64(size) | u64(uintptr(&output_buf[0])) << 32
}

// QIP Recipe Baker: fuses 1..32 strict-profile QIP Content components and
// optional per-step uniforms into a single native QIP Content Wasm component.
//
// Input: `multipart/form-data` using the same indexed recipe format as
// `qip-content-interpreter-odin.wasm`:
// - Indexed mode: `components[0]`, `components[1]`, ... in strict ascending
//   contiguous order (1..32 steps) plus optional `uniforms[<n>][<key>]`.
// - Single-component mode: one `component` part plus optional `uniforms[<key>]`.
//
// Output: `application/wasm` — a standalone Core 2.0 & strict-profile QIP
// Content component that executes the full pipeline natively with zero
// interpreter overhead:
// - Shares a single fixed linear memory (memory 0) across all steps (plus one
//   optional metadata page when input/output content-type metadata is present).
// - Converts all step active data segments to passive segments and restores
//   them via `memory.init` before each step; zeroes only the dirty prefix/suffix
//   around each step's input buffer via `memory.fill` using a high-water mark
//   so fresh instances avoid touching virgin high pages.
// - Remaps type, function, global, and data segment indices, rewrites
//   `memory.size` to each step's exact static page count, resets each step's
//   mutable globals before running it, and calls baked uniform setters in
//   sorted key order before each step's `render`.
// - Exports only the baked Content component ABI (`memory`, `input_ptr` /
//   `input_*_cap`, `output_*_cap`, optional `*_content_type_*`,
//   `failure_modes_per_input_offset`, and `render`).
package qip_recipe_to_wasm

import "base:intrinsics"
import "core:math"

// ---------------------------------------------------------------------------
// Limits & ABI constants

INPUT_CAP               :: 12 * 1024 * 1024
OUTPUT_CAP              :: 16 * 1024 * 1024
WASM_PAGE_BYTES         :: 65536
MAX_MERGED_MEMORY_PAGES :: 32767 // keep meta_base < 0x80000000

MAX_PIPELINE_STEPS   :: 32
MAX_UNIFORMS         :: 128
MAX_CONTENT_TYPE_LEN :: 256
MAX_CONTENT_TYPE_PARAMS :: 16

MAX_STEP_TYPES      :: 8192
MAX_STEP_FUNCS      :: 8192
MAX_STEP_GLOBALS    :: 4096
MAX_STEP_EXPORTS    :: 2048
MAX_STEP_DATA_SEGS  :: 4096
MAX_STEP_CALL_EDGES :: 262144

MAX_TOTAL_TYPES       :: 16384
MAX_TOTAL_FUNCS       :: 16384
MAX_TOTAL_GLOBALS     :: 8192
MAX_TOTAL_DATA_SEGS   :: 16384
MAX_TOTAL_ACTIVE_SEGS :: 16384
MAX_TOTAL_MUT_GLOBALS :: 8192

NO_INDEX :: max(u32)

// ---------------------------------------------------------------------------
// Static buffers & metadata

TYPE_PREFIX_STR  :: "multipart/form-data;boundary=uuid-"
DEFAULT_UUID_STR :: "00000000-0000-0000-0000-000000000000"
INPUT_CT_LEN     :: len(TYPE_PREFIX_STR) + len(DEFAULT_UUID_STR) // 70
OUTPUT_CT_STR    :: "application/wasm"

// Mutable so hosts can patch the 36-byte boundary UUID before render.
input_content_type := [INPUT_CT_LEN]u8{
	'm', 'u', 'l', 't', 'i', 'p', 'a', 'r', 't', '/', 'f', 'o', 'r', 'm', '-', 'd',
	'a', 't', 'a', ';', 'b', 'o', 'u', 'n', 'd', 'a', 'r', 'y', '=', 'u', 'u', 'i',
	'd', '-', '0', '0', '0', '0', '0', '0', '0', '0', '-', '0', '0', '0', '0', '-',
	'0', '0', '0', '0', '-', '0', '0', '0', '0', '-', '0', '0', '0', '0', '0', '0',
	'0', '0', '0', '0', '0', '0',
}

output_content_type := [len(OUTPUT_CT_STR)]u8{
	'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'w', 'a', 's', 'm',
}

input_buf:  [INPUT_CAP]u8
output_buf: [OUTPUT_CAP]u8

// ---------------------------------------------------------------------------
// QIP Content ABI exports

@(export)
input_ptr :: proc "c" () -> u32 {
	return u32(uintptr(&input_buf[0]))
}

@(export)
input_bytes_cap :: proc "c" () -> u32 {
	return INPUT_CAP
}

@(export)
input_content_type_ptr :: proc "c" () -> u32 {
	return u32(uintptr(&input_content_type[0]))
}

@(export)
input_content_type_size :: proc "c" () -> u32 {
	return INPUT_CT_LEN
}

@(export)
output_bytes_cap :: proc "c" () -> u32 {
	return OUTPUT_CAP
}

@(export)
output_content_type_ptr :: proc "c" () -> u32 {
	return u32(uintptr(&output_content_type[0]))
}

@(export)
output_content_type_size :: proc "c" () -> u32 {
	return len(OUTPUT_CT_STR)
}

@(export)
failure_modes_per_input_offset :: proc "c" () -> u32 {
	return 0
}

// ---------------------------------------------------------------------------
// Byte helpers

bytes_eql :: #force_inline proc "contextless" (a, b: []u8) -> bool {
	if len(a) != len(b) { return false }
	for i := 0; i < len(a); i += 1 {
		if a[i] != b[i] { return false }
	}
	return true
}

bytes_eql_str :: #force_inline proc "contextless" (a: []u8, s: string) -> bool {
	if len(a) != len(s) { return false }
	sb := transmute([]u8)s
	for i := 0; i < len(a); i += 1 {
		if a[i] != sb[i] { return false }
	}
	return true
}

ascii_lower :: #force_inline proc "contextless" (b: u8) -> u8 {
	if b >= 'A' && b <= 'Z' { return b + 32 }
	return b
}

eql_ignore_case :: proc "contextless" (a: []u8, s: string) -> bool {
	if len(a) != len(s) { return false }
	sb := transmute([]u8)s
	for i := 0; i < len(a); i += 1 {
		if ascii_lower(a[i]) != ascii_lower(sb[i]) { return false }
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

trim_ows :: proc "contextless" (s: []u8) -> []u8 {
	lo := 0
	hi := len(s)
	for lo < hi && (s[lo] == ' ' || s[lo] == '\t') { lo += 1 }
	for hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t') { hi -= 1 }
	return s[lo:hi]
}

bytes_lt :: proc "contextless" (a, b: []u8) -> bool {
	m := len(a)
	if len(b) < m { m = len(b) }
	for i := 0; i < m; i += 1 {
		if a[i] != b[i] { return a[i] < b[i] }
	}
	return len(a) < len(b)
}

// ---------------------------------------------------------------------------
// Multipart/form-data parser (single-component & indexed pipeline modes)

FormUniform :: struct {
	step_idx: u32,
	key:      []u8,
	value:    []u8,
}

BakedUniform :: struct {
	setter_func_idx: u32, // local to step
	val_type:        u8,  // 0x7f, 0x7e, 0x7d, 0x7c
	val_bits:        u64,
}

PipelineReqStep :: struct {
	component:     []u8,
	uniform_start: u32,
	uniform_count: u32,
}

ParsedRequest :: struct {
	steps:         [MAX_PIPELINE_STEPS]PipelineReqStep,
	step_count:    u32,
	uniforms:      [MAX_UNIFORMS]FormUniform,
	baked_uniforms:[MAX_UNIFORMS]BakedUniform,
	uniform_count: u32,
}

parsed_req: ParsedRequest

read_boundary :: proc "contextless" (out: ^[INPUT_CT_LEN]u8) -> ([]u8, bool) {
	p := (^u8)(&input_content_type[0])
	for i := 0; i < INPUT_CT_LEN; i += 1 {
		out[i] = intrinsics.volatile_load(p)
		p = ([^]u8)(p)[1:]
	}
	if !bytes_eql_str(out[:len(TYPE_PREFIX_STR)], TYPE_PREFIX_STR) {
		return nil, false
	}
	uuid := out[len(TYPE_PREFIX_STR):]
	for i := 0; i < 36; i += 1 {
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

parse_multipart :: proc "contextless" (data: []u8) -> bool {
	parsed_req.step_count = 0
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
			parsed_req.steps[0] = PipelineReqStep{component = body}
			parsed_req.step_count = 1
		} else if len(part_name) >= len("components[0]") &&
			bytes_eql_str(part_name[:len("components[")], "components[") &&
			part_name[len(part_name) - 1] == ']' {
			if mode == .Single { return false }
			mode = .Indexed
			idx, idx_ok := parse_step_index(part_name[len("components["):len(part_name) - 1])
			if !idx_ok || idx != parsed_req.step_count { return false }
			parsed_req.steps[idx] = PipelineReqStep{component = body}
			parsed_req.step_count += 1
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
			if parsed_req.uniform_count >= MAX_UNIFORMS { return false }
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
// Strict uniform scalar parsers (docs/uniforms.md)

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

parse_uniform_f64_finite :: proc "contextless" (raw: []u8) -> (f64, bool) {
	if len(raw) == 0 { return 0, false }
	i := 0
	neg := false
	if raw[i] == '-' { neg = true; i += 1 }
	else if raw[i] == '+' { i += 1 }
	if i >= len(raw) { return 0, false }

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
				if math.is_inf(val) || math.is_nan(val) { return 0, false }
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
	if math.is_inf(val) || math.is_nan(val) { return 0, false }
	if neg { val = transmute(f64)(transmute(u64)val ~ (u64(1) << 63)) }
	return val, true
}

// ---------------------------------------------------------------------------
// Content-type validation & recipe matching (docs/formats.md & docs/recipes.md)

ContentTypeBuf :: struct {
	data: [MAX_CONTENT_TYPE_LEN]u8,
	len:  u32,
}

CTParam :: struct {
	name:  []u8,
	value: []u8,
}

is_ct_token_lower :: proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') ||
		b == '!' || b == '#' || b == '$' || b == '&' || b == '-' ||
		b == '^' || b == '_' || b == '.' || b == '+'
}

is_ct_token_any :: proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') ||
		b == '!' || b == '#' || b == '$' || b == '&' || b == '-' ||
		b == '^' || b == '_' || b == '.' || b == '+'
}

is_canonical_multipart_form_data :: proc "contextless" (ct: []u8) -> bool {
	return bytes_eql_str(ct, "multipart/form-data;boundary=uuid-00000000-0000-0000-0000-000000000000")
}

is_canonical_multipart_related :: proc "contextless" (ct: []u8) -> bool {
	prefix :: "multipart/related;type=\""
	suffix :: "\";boundary=uuid-00000000-0000-0000-0000-000000000000"
	if len(ct) < len(prefix) + len(suffix) + 3 { return false }
	if !bytes_eql_str(ct[:len(prefix)], prefix) { return false }
	if !bytes_eql_str(ct[len(ct) - len(suffix):], suffix) { return false }
	root_type := ct[len(prefix):len(ct) - len(suffix)]
	slash := -1
	for i := 0; i < len(root_type); i += 1 {
		b := root_type[i]
		if b == '/' {
			if slash >= 0 { return false }
			slash = i
		} else if !is_ct_token_lower(b) {
			return false
		}
	}
	if slash <= 0 || slash >= len(root_type) - 1 { return false }
	if bytes_eql_str(root_type[:slash], "multipart") { return false }
	return true
}

is_multipart_ct :: proc "contextless" (ct: []u8) -> bool {
	return is_canonical_multipart_form_data(ct) || is_canonical_multipart_related(ct)
}

validate_content_type :: proc "contextless" (ct: []u8) -> bool {
	if len(ct) == 0 { return false }
	if is_canonical_multipart_form_data(ct) { return true }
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
		pos += 1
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

// ---------------------------------------------------------------------------
// Binary Wasm Reader & Writer

Reader :: struct {
	data: [^]u8,
	pos:  u32,
	end:  u32,
}

r_init :: #force_inline proc "contextless" (s: []u8) -> Reader {
	return Reader{data = raw_data(s), pos = 0, end = u32(len(s))}
}

r_rem :: #force_inline proc "contextless" (r: ^Reader) -> u32 {
	return r.end - r.pos
}

r_byte :: #force_inline proc "contextless" (r: ^Reader) -> (u8, bool) {
	if r.pos >= r.end { return 0, false }
	b := r.data[r.pos]
	r.pos += 1
	return b, true
}

r_peek :: #force_inline proc "contextless" (r: ^Reader) -> (u8, bool) {
	if r.pos >= r.end { return 0, false }
	return r.data[r.pos], true
}

r_skip :: #force_inline proc "contextless" (r: ^Reader, n: u32) -> (u32, bool) {
	if n > r.end - r.pos { return 0, false }
	start := r.pos
	r.pos += n
	return start, true
}

r_u32 :: proc "contextless" (r: ^Reader) -> (out: u32, ok: bool) {
	res: u32 = 0
	shift: u32 = 0
	for i := 0; i < 5; i += 1 {
		b := r_byte(r) or_return
		if i == 4 && (b & 0xf0) != 0 { return 0, false }
		res |= u32(b & 0x7f) << shift
		if (b & 0x80) == 0 { return res, true }
		shift += 7
	}
	return 0, false
}

r_s32 :: proc "contextless" (r: ^Reader) -> (out: i32, ok: bool) {
	res: i32 = 0
	shift: u32 = 0
	for i := 0; i < 5; i += 1 {
		b := r_byte(r) or_return
		if i == 4 {
			if (b & 0x80) != 0 { return 0, false }
			sign := (b & 0x08) != 0
			high := b & 0xf0
			if (sign && high != 0x70) || (!sign && high != 0x00) { return 0, false }
		}
		res |= i32(b & 0x7f) << shift
		shift += 7
		if (b & 0x80) == 0 {
			if shift < 32 && (b & 0x40) != 0 {
				res |= ~i32(0) << shift
			}
			return res, true
		}
	}
	return 0, false
}

r_s33 :: proc "contextless" (r: ^Reader) -> (out: i64, ok: bool) {
	res: i64 = 0
	shift: u32 = 0
	for i := 0; i < 5; i += 1 {
		b := r_byte(r) or_return
		if i == 4 {
			if (b & 0x80) != 0 { return 0, false }
			sign := (b & 0x10) != 0
			high := b & 0xe0
			if (sign && high != 0x60) || (!sign && high != 0x00) { return 0, false }
		}
		res |= i64(b & 0x7f) << shift
		shift += 7
		if (b & 0x80) == 0 {
			if shift < 64 && (b & 0x40) != 0 {
				res |= ~i64(0) << shift
			}
			return res, true
		}
	}
	return 0, false
}

r_s64 :: proc "contextless" (r: ^Reader) -> (out: i64, ok: bool) {
	res: i64 = 0
	shift: u32 = 0
	for i := 0; i < 10; i += 1 {
		b := r_byte(r) or_return
		if i == 9 {
			if (b & 0x80) != 0 { return 0, false }
			if b != 0x00 && b != 0x7f { return 0, false }
		}
		res |= i64(b & 0x7f) << shift
		shift += 7
		if (b & 0x80) == 0 {
			if shift < 64 && (b & 0x40) != 0 {
				res |= ~i64(0) << shift
			}
			return res, true
		}
	}
	return 0, false
}

Writer :: struct {
	buf: [^]u8,
	pos: u32,
	cap: u32,
}

w_byte :: #force_inline proc "contextless" (w: ^Writer, b: u8) -> bool {
	if w.pos >= w.cap { return false }
	w.buf[w.pos] = b
	w.pos += 1
	return true
}

w_bytes :: #force_inline proc "contextless" (w: ^Writer, s: []u8) -> bool {
	n := u32(len(s))
	if n == 0 { return true }
	if n > w.cap - w.pos { return false }
	intrinsics.mem_copy_non_overlapping(&w.buf[w.pos], raw_data(s), int(n))
	w.pos += n
	return true
}

w_str :: #force_inline proc "contextless" (w: ^Writer, s: string) -> bool {
	return w_bytes(w, transmute([]u8)s)
}

w_uleb32 :: proc "contextless" (w: ^Writer, val: u32) -> bool {
	v := val
	for {
		b := u8(v & 0x7f)
		v >>= 7
		if v != 0 { b |= 0x80 }
		if !w_byte(w, b) { return false }
		if v == 0 { return true }
	}
}

w_sleb32 :: proc "contextless" (w: ^Writer, val: i32) -> bool {
	v := val
	for {
		b := u8(v & 0x7f)
		v >>= 7
		done := (v == 0 && (b & 0x40) == 0) || (v == -1 && (b & 0x40) != 0)
		if !done { b |= 0x80 }
		if !w_byte(w, b) { return false }
		if done { return true }
	}
}

w_sleb33 :: proc "contextless" (w: ^Writer, val: i64) -> bool {
	v := val
	for {
		b := u8(v & 0x7f)
		v >>= 7
		done := (v == 0 && (b & 0x40) == 0) || (v == -1 && (b & 0x40) != 0)
		if !done { b |= 0x80 }
		if !w_byte(w, b) { return false }
		if done { return true }
	}
}

w_sleb64 :: proc "contextless" (w: ^Writer, val: i64) -> bool {
	v := val
	for {
		b := u8(v & 0x7f)
		v >>= 7
		done := (v == 0 && (b & 0x40) == 0) || (v == -1 && (b & 0x40) != 0)
		if !done { b |= 0x80 }
		if !w_byte(w, b) { return false }
		if done { return true }
	}
}

w_name :: proc "contextless" (w: ^Writer, s: string) -> bool {
	if !w_uleb32(w, u32(len(s))) { return false }
	return w_str(w, s)
}

// Reserve 5 bytes for a length prefix, then compact after writing the payload.
w_begin_sized :: proc "contextless" (w: ^Writer) -> (u32, bool) {
	if 5 > w.cap - w.pos { return 0, false }
	mark := w.pos
	w.pos += 5
	return mark, true
}

w_end_sized :: proc "contextless" (w: ^Writer, mark: u32) -> bool {
	body_start := mark + 5
	payload_len := w.pos - body_start
	tmp: [5]u8
	tw := Writer{buf = &tmp[0], pos = 0, cap = 5}
	w_uleb32(&tw, payload_len)
	leb_len := tw.pos
	intrinsics.mem_copy_non_overlapping(&w.buf[mark], &tmp[0], int(leb_len))
	if leb_len < 5 {
		shift := 5 - leb_len
		if payload_len > 0 {
			intrinsics.mem_copy(&w.buf[mark + leb_len], &w.buf[body_start], int(payload_len))
		}
		w.pos -= shift
	}
	return true
}

// ---------------------------------------------------------------------------
// Per-step analysis state (reused during Pass 1) & persistent plan state

StepFuncType :: struct {
	params:      u32,
	param0:      u8,
	results:     u32,
	result0:     u8,
}

StepGlobal :: struct {
	val_type:       u8,
	mutable:        bool,
	is_static_i32:  bool,
	static_i32_val: u32,
	init_off:       u32, // offset in step component, excluding trailing 0x0b
	init_len:       u32,
}

StepExport :: struct {
	name_off: u32,
	name_len: u32,
	kind:     u8,
	index:    u32,
}

StepDataSeg :: struct {
	active:    bool,
	offset:    u32,
	bytes_off: u32,
	bytes_len: u32,
}

// Persistent per-step metadata kept across Pass 1 -> Pass 2
ActiveSegRef :: struct {
	seg_idx_in_step: u32,
	dst_offset:      u32,
	bytes_len:       u32,
}

MutGlobalRef :: struct {
	global_idx_in_step: u32,
	init_off:           u32, // in step.component, excluding trailing 0x0b
	init_len:           u32,
}

StepPlan :: struct {
	// Section slices in parsed_req.steps[s].component
	type_payload_off:   u32,
	type_payload_len:   u32,
	type_count:         u32,
	func_payload_off:   u32,
	func_payload_len:   u32,
	func_count:         u32,
	global_payload_off: u32,
	global_payload_len: u32,
	global_count:       u32,
	code_payload_off:   u32,
	code_payload_len:   u32,
	data_payload_off:   u32,
	data_payload_len:   u32,
	data_count:         u32,

	// Cumulative index offsets in merged module
	type_offset:   u32,
	func_offset:   u32,
	global_offset: u32,
	data_offset:   u32,

	// Memory & Content contract
	mem_min_pages:  u32,
	mem_bytes:      u32,
	has_input:      bool,
	input_is_utf8:  bool,
	output_is_utf8: bool,
	in_ptr:         u32,
	in_cap:         u32,
	out_cap:        u32,
	render_func:    u32, // local to step

	has_in_ct:   bool,
	in_ct_ptr:   u32,
	in_ct:       ContentTypeBuf,
	has_out_ct:  bool,
	out_ct_ptr:  u32,
	out_ct:      ContentTypeBuf,

	// Slices into flat persistent tables
	active_seg_start: u32,
	active_seg_count: u32,
	mut_global_start: u32,
	mut_global_count: u32,
}

step_plans:   [MAX_PIPELINE_STEPS]StepPlan
active_segs:  [MAX_TOTAL_ACTIVE_SEGS]ActiveSegRef
mut_globals:  [MAX_TOTAL_MUT_GLOBALS]MutGlobalRef

// Scratch tables reused per step during Pass 1
cur_types:       [MAX_STEP_TYPES]StepFuncType
cur_func_types:  [MAX_STEP_FUNCS]u32
cur_globals:     [MAX_STEP_GLOBALS]StepGlobal
cur_exports:     [MAX_STEP_EXPORTS]StepExport
cur_data_segs:   [MAX_STEP_DATA_SEGS]StepDataSeg
cur_body_offs:   [MAX_STEP_FUNCS]u32
cur_body_lens:   [MAX_STEP_FUNCS]u32

// Direct call graph for recursion detection (reused per step)
edge_head:  [MAX_STEP_FUNCS]i32
edge_to:    [MAX_STEP_CALL_EDGES]u32
edge_next:  [MAX_STEP_CALL_EDGES]i32
edge_count: u32
dfs_state:  [MAX_STEP_FUNCS]u8
dfs_stack:  [MAX_STEP_FUNCS]u32
dfs_edge:   [MAX_STEP_FUNCS]i32

// ---------------------------------------------------------------------------
// Wasm validation helpers

is_core20_valtype :: #force_inline proc "contextless" (b: u8) -> bool {
	return b == 0x7f || b == 0x7e || b == 0x7d || b == 0x7c || b == 0x7b || b == 0x70 || b == 0x6f
}

add_call_edge :: proc "contextless" (from, to: u32) -> bool {
	if edge_count >= MAX_STEP_CALL_EDGES { return false }
	idx := i32(edge_count)
	edge_to[edge_count] = to
	edge_next[edge_count] = edge_head[from]
	edge_head[from] = idx
	edge_count += 1
	return true
}

has_call_cycle :: proc "contextless" (func_count: u32) -> bool {
	for i: u32 = 0; i < func_count; i += 1 {
		dfs_state[i] = 0
	}
	for start: u32 = 0; start < func_count; start += 1 {
		if dfs_state[start] != 0 { continue }
		dfs_state[start] = 1
		dfs_stack[0] = start
		dfs_edge[0] = edge_head[start]
		sp: u32 = 1
		for sp > 0 {
			top := sp - 1
			e := dfs_edge[top]
			if e < 0 {
				dfs_state[dfs_stack[top]] = 2
				sp -= 1
				continue
			}
			dfs_edge[top] = edge_next[e]
			nxt := edge_to[e]
			st := dfs_state[nxt]
			if st == 1 { return true }
			if st == 0 {
				dfs_state[nxt] = 1
				dfs_stack[sp] = nxt
				dfs_edge[sp] = edge_head[nxt]
				sp += 1
			}
		}
	}
	return false
}

// Parse a constant init expression (Global init or Data segment offset) up to
// and including the terminating `0x0b`. Returns `init_off, init_len` (without
// the `0x0b`), plus whether it statically evaluates to an `i32`.
parse_init_expr :: proc "contextless" (
	r: ^Reader,
	prior_globals: u32,
	allow_non_i32: bool,
) -> (init_off: u32, init_len: u32, is_static_i32: bool, static_i32: u32, ok: bool) {
	init_off = r.pos
	op := r_byte(r) or_return
	switch op {
	case 0x41: // i32.const
		v := r_s32(r) or_return
		is_static_i32 = true
		static_i32 = transmute(u32)v
	case 0x42: // i64.const
		if !allow_non_i32 { return }
		_ = r_s64(r) or_return
	case 0x43: // f32.const
		if !allow_non_i32 { return }
		_ = r_skip(r, 4) or_return
	case 0x44: // f64.const
		if !allow_non_i32 { return }
		_ = r_skip(r, 8) or_return
	case 0x23: // global.get
		idx := r_u32(r) or_return
		if idx >= prior_globals { return }
		if cur_globals[idx].mutable { return }
		if cur_globals[idx].is_static_i32 {
			is_static_i32 = true
			static_i32 = cur_globals[idx].static_i32_val
		} else if !allow_non_i32 {
			return
		}
	case 0xd0: // ref.null
		if !allow_non_i32 { return }
		ht := r_byte(r) or_return
		if ht != 0x70 && ht != 0x6f { return }
	case 0xfd: // v128.const
		if !allow_non_i32 { return }
		sub := r_u32(r) or_return
		if sub != 12 { return }
		_ = r_skip(r, 16) or_return
	case:
		return
	}
	init_len = r.pos - init_off
	end_op := r_byte(r) or_return
	if end_op != 0x0b { return }
	ok = true
	return
}

// Emit a previously validated init expression (without trailing 0x0b),
// remapping any `0x23 global.get` by `global_offset`.
emit_remapped_init_expr :: proc "contextless" (w: ^Writer, expr: []u8, global_offset: u32) -> bool {
	if len(expr) == 0 { return false }
	if expr[0] == 0x23 {
		r := r_init(expr[1:])
		idx, ok := r_u32(&r)
		if !ok || r_rem(&r) != 0 { return false }
		if !w_byte(w, 0x23) { return false }
		return w_uleb32(w, idx + global_offset)
	}
	return w_bytes(w, expr)
}

// Evaluate a static `() -> i32` QIP getter body (`0 locals; i32.const | global.get; end`).
eval_static_i32_getter :: proc "contextless" (
	comp: []u8,
	func_idx: u32,
	func_count: u32,
	global_count: u32,
) -> (u32, bool) {
	if func_idx >= func_count { return 0, false }
	ft := cur_types[cur_func_types[func_idx]]
	if ft.params != 0 || ft.results != 1 || ft.result0 != 0x7f { return 0, false }
	body := comp[cur_body_offs[func_idx]:cur_body_offs[func_idx] + cur_body_lens[func_idx]]
	r := r_init(body)
	local_decls, ok := r_u32(&r)
	if !ok || local_decls != 0 { return 0, false }
	op, ok2 := r_byte(&r)
	if !ok2 { return 0, false }
	val: u32 = 0
	switch op {
	case 0x41:
		v, ok3 := r_s32(&r)
		if !ok3 { return 0, false }
		val = transmute(u32)v
	case 0x23:
		idx, ok3 := r_u32(&r)
		if !ok3 || idx >= global_count || !cur_globals[idx].is_static_i32 { return 0, false }
		val = cur_globals[idx].static_i32_val
	case:
		return 0, false
	}
	end_op, ok4 := r_byte(&r)
	if !ok4 || end_op != 0x0b || r_rem(&r) != 0 { return 0, false }
	return val, true
}

// Validate a single function body against the strict Wasm profile and record
// direct-call edges for recursion checking.
validate_function_body :: proc "contextless" (
	body: []u8,
	func_idx: u32,
	type_count: u32,
	func_count: u32,
	global_count: u32,
	data_count: u32,
) -> bool {
	r := r_init(body)
	local_decls, ld_ok := r_u32(&r)
	if !ld_ok { return false }
	for i: u32 = 0; i < local_decls; i += 1 {
		_, c_ok := r_u32(&r)
		if !c_ok { return false }
		vt, vt_ok := r_byte(&r)
		if !vt_ok || !is_core20_valtype(vt) { return false }
	}

	depth: u32 = 0
	for {
		op, op_ok := r_byte(&r)
		if !op_ok { return false }
		switch op {
		case 0x00, 0x01, 0x05, 0x0f, 0x1a, 0x1b, 0xd1:
			// no immediates
		case 0x02, 0x03, 0x04: // block, loop, if
			b0, pk_ok := r_peek(&r)
			if !pk_ok { return false }
			if b0 == 0x40 || is_core20_valtype(b0) {
				_, _ = r_byte(&r)
			} else {
				bt, bt_ok := r_s33(&r)
				if !bt_ok || bt < 0 || u64(bt) >= u64(type_count) { return false }
			}
			depth += 1
		case 0x0b: // end
			if depth == 0 {
				return r_rem(&r) == 0
			}
			depth -= 1
		case 0x0c, 0x0d: // br, br_if
			if _, ok := r_u32(&r); !ok { return false }
		case 0x0e: // br_table
			n, n_ok := r_u32(&r)
			if !n_ok { return false }
			for i: u32 = 0; i < n; i += 1 {
				if _, ok := r_u32(&r); !ok { return false }
			}
			if _, ok := r_u32(&r); !ok { return false }
		case 0x10, 0x12: // call, return_call
			callee, c_ok := r_u32(&r)
			if !c_ok || callee >= func_count { return false }
			if !add_call_edge(func_idx, callee) { return false }
		case 0x1c: // typed select
			cnt, c_ok := r_u32(&r)
			if !c_ok { return false }
			for i: u32 = 0; i < cnt; i += 1 {
				vt, vt_ok := r_byte(&r)
				if !vt_ok || !is_core20_valtype(vt) { return false }
			}
		case 0x20, 0x21, 0x22: // local.get/set/tee
			if _, ok := r_u32(&r); !ok { return false }
		case 0x23, 0x24: // global.get/set
			gidx, g_ok := r_u32(&r)
			if !g_ok || gidx >= global_count { return false }
		case 0x28..=0x3e: // scalar loads/stores
			align, a_ok := r_u32(&r)
			if !a_ok || (align & 0x40) != 0 { return false }
			if _, ok := r_u32(&r); !ok { return false }
		case 0x3f: // memory.size
			mem_idx, m_ok := r_u32(&r)
			if !m_ok || mem_idx != 0 { return false }
		case 0x41: // i32.const
			if _, ok := r_s32(&r); !ok { return false }
		case 0x42: // i64.const
			if _, ok := r_s64(&r); !ok { return false }
		case 0x43: // f32.const
			if _, ok := r_skip(&r, 4); !ok { return false }
		case 0x44: // f64.const
			if _, ok := r_skip(&r, 8); !ok { return false }
		case 0x45..=0xc4:
			// numeric ops: no immediates
		case 0xd0: // ref.null
			ht, ht_ok := r_byte(&r)
			if !ht_ok || (ht != 0x70 && ht != 0x6f) { return false }
		case 0xfc: // trunc_sat & bulk memory (table ops rejected)
			sub, s_ok := r_u32(&r)
			if !s_ok { return false }
			switch sub {
			case 0..=7:
				// trunc_sat: no immediates
			case 8: // memory.init
				didx, d_ok := r_u32(&r)
				midx, m_ok := r_u32(&r)
				if !d_ok || !m_ok || midx != 0 || didx >= data_count { return false }
			case 9: // data.drop
				didx, d_ok := r_u32(&r)
				if !d_ok || didx >= data_count { return false }
			case 10: // memory.copy
				dst_m, ok1 := r_u32(&r)
				src_m, ok2 := r_u32(&r)
				if !ok1 || !ok2 || dst_m != 0 || src_m != 0 { return false }
			case 11: // memory.fill
				midx, m_ok := r_u32(&r)
				if !m_ok || midx != 0 { return false }
			case:
				return false
			}
		case 0xfd: // SIMD128
			sub, s_ok := r_u32(&r)
			if !s_ok { return false }
			switch sub {
			case 0..=11, 92, 93: // v128.load*/store
				align, a_ok := r_u32(&r)
				if !a_ok || (align & 0x40) != 0 { return false }
				if _, ok := r_u32(&r); !ok { return false }
			case 12, 13: // v128.const, i8x16.shuffle
				if _, ok := r_skip(&r, 16); !ok { return false }
			case 21..=34: // extract_lane / replace_lane
				if _, ok := r_byte(&r); !ok { return false }
			case 84..=91: // load/store lane
				align, a_ok := r_u32(&r)
				if !a_ok || (align & 0x40) != 0 { return false }
				if _, ok := r_u32(&r); !ok { return false }
				if _, ok := r_byte(&r); !ok { return false }
			case 14..=20, 35..=83, 94..=255:
				// SIMD ops with no immediates
			case:
				return false
			}
		case:
			// Reject 0x11 call_indirect, 0x13 return_call_indirect, 0x14/0x15 call_ref,
			// 0x25/0x26 table.get/set, 0x40 memory.grow, 0xd2 ref.func, 0xfe atomics, etc.
			return false
		}
	}
}

// Rewrite a previously validated function body into `w`, remapping indices and
// rewriting `memory.size 0` to `i32.const <mem_min_pages>`.
rewrite_function_body :: proc "contextless" (
	w: ^Writer,
	body: []u8,
	sp: ^StepPlan,
) -> bool {
	r := r_init(body)

	// Copy locals header verbatim.
	locals_start := r.pos
	local_decls, ld_ok := r_u32(&r)
	if !ld_ok { return false }
	for i: u32 = 0; i < local_decls; i += 1 {
		if _, ok := r_u32(&r); !ok { return false }
		if _, ok := r_byte(&r); !ok { return false }
	}
	if !w_bytes(w, body[locals_start:r.pos]) { return false }

	depth: u32 = 0
	for {
		inst_start := r.pos
		op, op_ok := r_byte(&r)
		if !op_ok { return false }
		switch op {
		case 0x00, 0x01, 0x05, 0x0f, 0x1a, 0x1b, 0xd1, 0x45..=0xc4:
			if !w_byte(w, op) { return false }
		case 0x02, 0x03, 0x04: // block, loop, if
			b0, _ := r_peek(&r)
			if b0 == 0x40 || is_core20_valtype(b0) {
				_, _ = r_byte(&r)
				if !w_byte(w, op) || !w_byte(w, b0) { return false }
			} else {
				bt, _ := r_s33(&r)
				if !w_byte(w, op) || !w_sleb33(w, bt + i64(sp.type_offset)) { return false }
			}
			depth += 1
		case 0x0b: // end
			if !w_byte(w, 0x0b) { return false }
			if depth == 0 { return true }
			depth -= 1
		case 0x0c, 0x0d, 0x20, 0x21, 0x22:
			_, _ = r_u32(&r)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x0e: // br_table
			n, _ := r_u32(&r)
			for i: u32 = 0; i <= n; i += 1 {
				_, _ = r_u32(&r)
			}
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x10, 0x12: // call, return_call -> REMAP funcidx
			callee, _ := r_u32(&r)
			if !w_byte(w, op) || !w_uleb32(w, callee + sp.func_offset) { return false }
		case 0x1c: // typed select
			cnt, _ := r_u32(&r)
			_, _ = r_skip(&r, cnt)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x23, 0x24: // global.get, global.set -> REMAP globalidx
			gidx, _ := r_u32(&r)
			if !w_byte(w, op) || !w_uleb32(w, gidx + sp.global_offset) { return false }
		case 0x28..=0x3e: // scalar loads/stores
			_, _ = r_u32(&r)
			_, _ = r_u32(&r)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x3f: // memory.size -> REWRITE to i32.const mem_min_pages
			_, _ = r_u32(&r)
			if !w_byte(w, 0x41) || !w_sleb32(w, i32(sp.mem_min_pages)) { return false }
		case 0x41:
			_, _ = r_s32(&r)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x42:
			_, _ = r_s64(&r)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x43:
			_, _ = r_skip(&r, 4)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0x44:
			_, _ = r_skip(&r, 8)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0xd0:
			_, _ = r_byte(&r)
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case 0xfc:
			sub, _ := r_u32(&r)
			switch sub {
			case 0..=7:
				if !w_bytes(w, body[inst_start:r.pos]) { return false }
			case 8: // memory.init -> REMAP dataidx
				didx, _ := r_u32(&r)
				_, _ = r_u32(&r)
				if !w_byte(w, 0xfc) || !w_uleb32(w, 8) || !w_uleb32(w, didx + sp.data_offset) || !w_byte(w, 0x00) {
					return false
				}
			case 9: // data.drop -> REMAP dataidx
				didx, _ := r_u32(&r)
				if !w_byte(w, 0xfc) || !w_uleb32(w, 9) || !w_uleb32(w, didx + sp.data_offset) {
					return false
				}
			case 10: // memory.copy
				_, _ = r_u32(&r)
				_, _ = r_u32(&r)
				if !w_bytes(w, body[inst_start:r.pos]) { return false }
			case 11: // memory.fill
				_, _ = r_u32(&r)
				if !w_bytes(w, body[inst_start:r.pos]) { return false }
			case:
				return false
			}
		case 0xfd:
			sub, _ := r_u32(&r)
			switch sub {
			case 0..=11, 92, 93:
				_, _ = r_u32(&r)
				_, _ = r_u32(&r)
			case 12, 13:
				_, _ = r_skip(&r, 16)
			case 21..=34:
				_, _ = r_byte(&r)
			case 84..=91:
				_, _ = r_u32(&r)
				_, _ = r_u32(&r)
				_, _ = r_byte(&r)
			case 14..=20, 35..=83, 94..=255:
				// no immediates
			case:
				return false
			}
			if !w_bytes(w, body[inst_start:r.pos]) { return false }
		case:
			return false
		}
	}
}

// Read static content-type metadata from a single non-overlapping active data
// segment, matching `wasm-strict-profile.zig` and `docs/content-component.md`.
read_step_content_type :: proc "contextless" (
	comp: []u8,
	ptr_fn, size_fn: u32,
	func_count, global_count, data_count, mem_bytes: u32,
	out_buf: ^ContentTypeBuf,
) -> (present: bool, ct_ptr: u32, ok: bool) {
	if (ptr_fn == NO_INDEX) != (size_fn == NO_INDEX) { return false, 0, false }
	if ptr_fn == NO_INDEX { return false, 0, true }
	ptr, p_ok := eval_static_i32_getter(comp, ptr_fn, func_count, global_count)
	if !p_ok { return false, 0, false }
	size, s_ok := eval_static_i32_getter(comp, size_fn, func_count, global_count)
	if !s_ok || size == 0 || size > MAX_CONTENT_TYPE_LEN { return false, 0, false }
	req_start := u64(ptr)
	req_end := req_start + u64(size)
	if req_end > u64(mem_bytes) { return false, 0, false }

	found := false
	for i: u32 = 0; i < data_count; i += 1 {
		seg := cur_data_segs[i]
		if !seg.active { continue }
		seg_start := u64(seg.offset)
		seg_end := seg_start + u64(seg.bytes_len)
		if seg_end <= req_start || seg_start >= req_end { continue }
		if found || seg_start > req_start || seg_end < req_end { return false, 0, false }
		found = true
		src_off := seg.bytes_off + u32(req_start - seg_start)
		intrinsics.mem_copy_non_overlapping(&out_buf.data[0], &comp[src_off], int(size))
	}
	if !found { return false, 0, false }
	out_buf.len = size
	if !validate_content_type(out_buf.data[:size]) { return false, 0, false }
	return true, ptr, true
}

find_step_uniform_setter :: proc "contextless" (comp: []u8, export_count, func_count: u32, key: []u8) -> (u32, bool) {
	prefix :: "uniform_set_"
	found: u32 = NO_INDEX
	for i: u32 = 0; i < export_count; i += 1 {
		e := cur_exports[i]
		name := comp[e.name_off:e.name_off + e.name_len]
		if len(name) < len(prefix) + len(key) { continue }
		if !bytes_eql_str(name[:len(prefix)], prefix) { continue }
		if !bytes_eql(name[len(prefix):len(prefix) + len(key)], key) { continue }
		suffix := name[len(prefix) + len(key):]
		if len(suffix) != 0 && (len(suffix) < 2 || suffix[0] != '_' || suffix[1] != '_') { continue }
		if found != NO_INDEX { return 0, false }
		if e.kind != 0x00 || e.index >= func_count { return 0, false }
		found = e.index
	}
	if found == NO_INDEX { return 0, false }
	return found, true
}

// ---------------------------------------------------------------------------
// Pass 1: Analyze & validate one step

analyze_step :: proc "contextless" (
	step_idx: u32,
	total_active_segs: ^u32,
	total_mut_globals: ^u32,
) -> bool {
	req_step := &parsed_req.steps[step_idx]
	comp := req_step.component
	if len(comp) < 8 { return false }
	if comp[0] != 0x00 || comp[1] != 0x61 || comp[2] != 0x73 || comp[3] != 0x6d { return false }
	if comp[4] != 0x01 || comp[5] != 0x00 || comp[6] != 0x00 || comp[7] != 0x00 { return false }

	sp := &step_plans[step_idx]
	sp^ = {}
	sp.active_seg_start = total_active_segs^
	sp.mut_global_start = total_mut_globals^

	r := r_init(comp)
	r.pos = 8

	// Section order in Core 2.0: 1,2,3,4,5,6,7,8,9,12,10,11 (0=custom anywhere).
	section_rank :: proc "contextless" (id: u8) -> i32 {
		switch id {
		case 1..=9: return i32(id)
		case 12:    return 10
		case 10:    return 11
		case 11:    return 12
		case:       return -1
		}
	}

	last_rank: i32 = 0
	has_type := false
	has_func := false
	has_mem := false
	has_export := false
	has_code := false
	has_data := false
	has_datacount := false
	datacount_val: u32 = 0

	export_off: u32 = 0
	export_len: u32 = 0
	export_count: u32 = 0

	for r.pos < r.end {
		sec_id, id_ok := r_byte(&r)
		if !id_ok { return false }
		sec_len, len_ok := r_u32(&r)
		if !len_ok { return false }
		payload_off, skip_ok := r_skip(&r, sec_len)
		if !skip_ok { return false }
		if sec_id == 0 { continue } // skip custom sections

		rank := section_rank(sec_id)
		if rank < 0 || rank <= last_rank { return false }
		last_rank = rank

		sr := Reader{data = r.data, pos = payload_off, end = payload_off + sec_len}
		switch sec_id {
		case 1: // Type
			has_type = true
			sp.type_payload_off = payload_off
			sp.type_payload_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt > MAX_STEP_TYPES { return false }
			sp.type_count = cnt
			for i: u32 = 0; i < cnt; i += 1 {
				form, f_ok := r_byte(&sr)
				if !f_ok || form != 0x60 { return false }
				pc, pc_ok := r_u32(&sr)
				if !pc_ok { return false }
				p0: u8 = 0
				for k: u32 = 0; k < pc; k += 1 {
					vt, vt_ok := r_byte(&sr)
					if !vt_ok || !is_core20_valtype(vt) { return false }
					if k == 0 { p0 = vt }
				}
				rc, rc_ok := r_u32(&sr)
				if !rc_ok { return false }
				r0: u8 = 0
				for k: u32 = 0; k < rc; k += 1 {
					vt, vt_ok := r_byte(&sr)
					if !vt_ok || !is_core20_valtype(vt) { return false }
					if k == 0 { r0 = vt }
				}
				cur_types[i] = StepFuncType{params = pc, param0 = p0, results = rc, result0 = r0}
			}
			if r_rem(&sr) != 0 { return false }
		case 2: // Import (must be empty)
			cnt, ok := r_u32(&sr)
			if !ok || cnt != 0 || r_rem(&sr) != 0 { return false }
		case 3: // Function
			has_func = true
			sp.func_payload_off = payload_off
			sp.func_payload_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt > MAX_STEP_FUNCS { return false }
			sp.func_count = cnt
			for i: u32 = 0; i < cnt; i += 1 {
				tidx, t_ok := r_u32(&sr)
				if !t_ok || tidx >= sp.type_count { return false }
				cur_func_types[i] = tidx
			}
			if r_rem(&sr) != 0 { return false }
		case 4: // Table (ignored if unused; table instructions & elem sections are banned)
			cnt, ok := r_u32(&sr)
			if !ok { return false }
			for i: u32 = 0; i < cnt; i += 1 {
				rt, rt_ok := r_byte(&sr)
				if !rt_ok || (rt != 0x70 && rt != 0x6f) { return false }
				flags, fl_ok := r_byte(&sr)
				if !fl_ok || (flags != 0x00 && flags != 0x01) { return false }
				if _, ok2 := r_u32(&sr); !ok2 { return false }
				if (flags & 0x01) != 0 {
					if _, ok2 := r_u32(&sr); !ok2 { return false }
				}
			}
			if r_rem(&sr) != 0 { return false }
		case 5: // Memory
			has_mem = true
			cnt, ok := r_u32(&sr)
			if !ok || cnt != 1 { return false }
			flags, fl_ok := r_byte(&sr)
			// Must be wasm32, not shared, with declared max => flags == 0x01
			if !fl_ok || flags != 0x01 { return false }
			min_p, min_ok := r_u32(&sr)
			max_p, max_ok := r_u32(&sr)
			if !min_ok || !max_ok || min_p == 0 || min_p > max_p || min_p > MAX_MERGED_MEMORY_PAGES {
				return false
			}
			if r_rem(&sr) != 0 { return false }
			sp.mem_min_pages = min_p
			sp.mem_bytes = min_p * WASM_PAGE_BYTES
		case 6: // Global
			sp.global_payload_off = payload_off
			sp.global_payload_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt > MAX_STEP_GLOBALS { return false }
			sp.global_count = cnt
			for i: u32 = 0; i < cnt; i += 1 {
				vt, vt_ok := r_byte(&sr)
				if !vt_ok || !is_core20_valtype(vt) { return false }
				mut_b, m_ok := r_byte(&sr)
				if !m_ok || (mut_b != 0 && mut_b != 1) { return false }
				ioff, ilen, is_si32, si32_val, e_ok := parse_init_expr(&sr, i, true)
				if !e_ok { return false }
				is_mut := mut_b == 1
				cur_globals[i] = StepGlobal{
					val_type       = vt,
					mutable        = is_mut,
					is_static_i32  = (!is_mut) && (vt == 0x7f) && is_si32,
					static_i32_val = si32_val,
					init_off       = ioff,
					init_len       = ilen,
				}
				if is_mut {
					if total_mut_globals^ >= MAX_TOTAL_MUT_GLOBALS { return false }
					mut_globals[total_mut_globals^] = MutGlobalRef{
						global_idx_in_step = i,
						init_off           = ioff,
						init_len           = ilen,
					}
					total_mut_globals^ += 1
					sp.mut_global_count += 1
				}
			}
			if r_rem(&sr) != 0 { return false }
		case 7: // Export
			has_export = true
			export_off = payload_off
			export_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt > MAX_STEP_EXPORTS { return false }
			export_count = cnt
			for i: u32 = 0; i < cnt; i += 1 {
				nlen, nl_ok := r_u32(&sr)
				if !nl_ok { return false }
				noff, ns_ok := r_skip(&sr, nlen)
				if !ns_ok { return false }
				kind, k_ok := r_byte(&sr)
				idx, idx_ok := r_u32(&sr)
				if !k_ok || !idx_ok { return false }
				cur_exports[i] = StepExport{name_off = noff, name_len = nlen, kind = kind, index = idx}
			}
			if r_rem(&sr) != 0 { return false }
		case 8: // Start (forbidden by strict profile)
			return false
		case 9: // Element (must be empty; indirect calls/tables banned)
			cnt, ok := r_u32(&sr)
			if !ok || cnt != 0 || r_rem(&sr) != 0 { return false }
		case 12: // DataCount
			has_datacount = true
			cnt, ok := r_u32(&sr)
			if !ok || r_rem(&sr) != 0 { return false }
			datacount_val = cnt
		case 10: // Code (save body ranges; validate after Data section so data_count is known)
			has_code = true
			sp.code_payload_off = payload_off
			sp.code_payload_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt != sp.func_count { return false }
			for i: u32 = 0; i < cnt; i += 1 {
				blen, bl_ok := r_u32(&sr)
				if !bl_ok { return false }
				boff, bs_ok := r_skip(&sr, blen)
				if !bs_ok { return false }
				cur_body_offs[i] = boff
				cur_body_lens[i] = blen
			}
			if r_rem(&sr) != 0 { return false }
		case 11: // Data
			has_data = true
			sp.data_payload_off = payload_off
			sp.data_payload_len = sec_len
			cnt, ok := r_u32(&sr)
			if !ok || cnt > MAX_STEP_DATA_SEGS { return false }
			sp.data_count = cnt
			for i: u32 = 0; i < cnt; i += 1 {
				flags, fl_ok := r_u32(&sr)
				if !fl_ok { return false }
				is_active := false
				dst_off: u32 = 0
				switch flags {
				case 0:
					is_active = true
					_, _, is_si32, sv, e_ok := parse_init_expr(&sr, sp.global_count, false)
					if !e_ok || !is_si32 { return false }
					dst_off = sv
				case 1:
					is_active = false
				case 2:
					midx, m_ok := r_u32(&sr)
					if !m_ok || midx != 0 { return false }
					is_active = true
					_, _, is_si32, sv, e_ok := parse_init_expr(&sr, sp.global_count, false)
					if !e_ok || !is_si32 { return false }
					dst_off = sv
				case:
					return false
				}
				dlen, dl_ok := r_u32(&sr)
				if !dl_ok { return false }
				doff, ds_ok := r_skip(&sr, dlen)
				if !ds_ok { return false }
				if is_active {
					if u64(dst_off) + u64(dlen) > u64(sp.mem_bytes) { return false }
					if dlen > 0 {
						if total_active_segs^ >= MAX_TOTAL_ACTIVE_SEGS { return false }
						active_segs[total_active_segs^] = ActiveSegRef{
							seg_idx_in_step = i,
							dst_offset      = dst_off,
							bytes_len       = dlen,
						}
						total_active_segs^ += 1
						sp.active_seg_count += 1
					}
				}
				cur_data_segs[i] = StepDataSeg{
					active    = is_active,
					offset    = dst_off,
					bytes_off = doff,
					bytes_len = dlen,
				}
			}
			if r_rem(&sr) != 0 { return false }
		case:
			return false
		}
	}

	if !has_type || !has_func || !has_mem || !has_export || !has_code { return false }
	if has_datacount && datacount_val != sp.data_count { return false }
	_ = has_data
	_ = export_off
	_ = export_len

	// Validate all function bodies & check direct call graph is acyclic.
	edge_count = 0
	for i: u32 = 0; i < sp.func_count; i += 1 {
		edge_head[i] = -1
	}
	for i: u32 = 0; i < sp.func_count; i += 1 {
		body := comp[cur_body_offs[i]:cur_body_offs[i] + cur_body_lens[i]]
		if !validate_function_body(body, i, sp.type_count, sp.func_count, sp.global_count, sp.data_count) {
			return false
		}
	}
	if has_call_cycle(sp.func_count) { return false }

	// Inspect QIP Content exports.
	exp_mem := false
	exp_render: u32 = NO_INDEX
	exp_in_ptr: u32 = NO_INDEX
	exp_in_utf8: u32 = NO_INDEX
	exp_in_bytes: u32 = NO_INDEX
	exp_out_utf8: u32 = NO_INDEX
	exp_out_bytes: u32 = NO_INDEX
	exp_in_ct_ptr: u32 = NO_INDEX
	exp_in_ct_size: u32 = NO_INDEX
	exp_out_ct_ptr: u32 = NO_INDEX
	exp_out_ct_size: u32 = NO_INDEX

	for i: u32 = 0; i < export_count; i += 1 {
		e := cur_exports[i]
		name := comp[e.name_off:e.name_off + e.name_len]
		if bytes_eql_str(name, "memory") {
			if e.kind != 0x02 || e.index != 0 { return false }
			exp_mem = true
		} else if bytes_eql_str(name, "render") {
			if e.kind != 0x00 || e.index >= sp.func_count { return false }
			exp_render = e.index
		} else if bytes_eql_str(name, "input_ptr") {
			if e.kind != 0x00 { return false }
			exp_in_ptr = e.index
		} else if bytes_eql_str(name, "input_utf8_cap") {
			if e.kind != 0x00 { return false }
			exp_in_utf8 = e.index
		} else if bytes_eql_str(name, "input_bytes_cap") {
			if e.kind != 0x00 { return false }
			exp_in_bytes = e.index
		} else if bytes_eql_str(name, "output_utf8_cap") {
			if e.kind != 0x00 { return false }
			exp_out_utf8 = e.index
		} else if bytes_eql_str(name, "output_bytes_cap") {
			if e.kind != 0x00 { return false }
			exp_out_bytes = e.index
		} else if bytes_eql_str(name, "input_content_type_ptr") {
			if e.kind != 0x00 { return false }
			exp_in_ct_ptr = e.index
		} else if bytes_eql_str(name, "input_content_type_size") {
			if e.kind != 0x00 { return false }
			exp_in_ct_size = e.index
		} else if bytes_eql_str(name, "output_content_type_ptr") {
			if e.kind != 0x00 { return false }
			exp_out_ct_ptr = e.index
		} else if bytes_eql_str(name, "output_content_type_size") {
			if e.kind != 0x00 { return false }
			exp_out_ct_size = e.index
		}
	}

	if !exp_mem || exp_render == NO_INDEX { return false }
	rft := cur_types[cur_func_types[exp_render]]
	if rft.params != 1 || rft.param0 != 0x7f || rft.results != 1 || rft.result0 != 0x7e {
		return false
	}
	sp.render_func = exp_render

	if exp_in_utf8 != NO_INDEX && exp_in_bytes != NO_INDEX { return false }
	if exp_out_utf8 != NO_INDEX && exp_out_bytes != NO_INDEX { return false }

	out_cap_fn := exp_out_utf8 != NO_INDEX ? exp_out_utf8 : exp_out_bytes
	if out_cap_fn == NO_INDEX { return false }
	out_cap, oc_ok := eval_static_i32_getter(comp, out_cap_fn, sp.func_count, sp.global_count)
	if !oc_ok || u64(out_cap) > u64(sp.mem_bytes) { return false }
	sp.out_cap = out_cap
	sp.output_is_utf8 = exp_out_utf8 != NO_INDEX

	in_cap_fn := exp_in_utf8 != NO_INDEX ? exp_in_utf8 : exp_in_bytes
	if (exp_in_ptr == NO_INDEX) != (in_cap_fn == NO_INDEX) { return false }
	sp.has_input = exp_in_ptr != NO_INDEX
	sp.input_is_utf8 = exp_in_utf8 != NO_INDEX

	if sp.has_input {
		in_ptr, ip_ok := eval_static_i32_getter(comp, exp_in_ptr, sp.func_count, sp.global_count)
		in_cap, ic_ok := eval_static_i32_getter(comp, in_cap_fn, sp.func_count, sp.global_count)
		if !ip_ok || !ic_ok { return false }
		in_end := u64(in_ptr) + u64(in_cap)
		if in_end > u64(sp.mem_bytes) { return false }
		// Strict profile: no active data segment overlaps the declared input buffer.
		for d: u32 = 0; d < sp.data_count; d += 1 {
			seg := cur_data_segs[d]
			if !seg.active { continue }
			ds := u64(seg.offset)
			de := ds + u64(seg.bytes_len)
			if u64(in_ptr) < de && ds < in_end { return false }
		}
		sp.in_ptr = in_ptr
		sp.in_cap = in_cap
	} else {
		// Generators must not declare input content type.
		if exp_in_ct_ptr != NO_INDEX || exp_in_ct_size != NO_INDEX { return false }
	}

	has_in_ct, in_ct_ptr, in_ct_ok := read_step_content_type(
		comp, exp_in_ct_ptr, exp_in_ct_size, sp.func_count, sp.global_count, sp.data_count, sp.mem_bytes, &sp.in_ct,
	)
	if !in_ct_ok { return false }
	sp.has_in_ct = has_in_ct
	sp.in_ct_ptr = in_ct_ptr

	has_out_ct, out_ct_ptr, out_ct_ok := read_step_content_type(
		comp, exp_out_ct_ptr, exp_out_ct_size, sp.func_count, sp.global_count, sp.data_count, sp.mem_bytes, &sp.out_ct,
	)
	if !out_ct_ok { return false }
	sp.has_out_ct = has_out_ct
	sp.out_ct_ptr = out_ct_ptr

	// Resolve and parse all uniforms targeting this step.
	u_end := req_step.uniform_start + req_step.uniform_count
	for u := req_step.uniform_start; u < u_end; u += 1 {
		uf := parsed_req.uniforms[u]
		setter_fn, sf_ok := find_step_uniform_setter(comp, export_count, sp.func_count, uf.key)
		if !sf_ok { return false }
		sft := cur_types[cur_func_types[setter_fn]]
		if sft.params != 1 || sft.results != 1 || sft.param0 != sft.result0 { return false }
		pt := sft.param0
		val_bits: u64 = 0
		switch pt {
		case 0x7f: // i32
			v, ok := parse_uniform_i32(uf.value)
			if !ok { return false }
			val_bits = v
		case 0x7e: // i64
			v, ok := parse_uniform_i64(uf.value)
			if !ok { return false }
			val_bits = v
		case 0x7d: // f32
			fv, ok := parse_uniform_f64_finite(uf.value)
			if !ok { return false }
			f32v := f32(fv)
			if math.is_inf(f32v) || math.is_nan(f32v) { return false }
			val_bits = u64(transmute(u32)f32v)
		case 0x7c: // f64
			fv, ok := parse_uniform_f64_finite(uf.value)
			if !ok { return false }
			val_bits = transmute(u64)fv
		case:
			return false
		}
		parsed_req.baked_uniforms[u] = BakedUniform{
			setter_func_idx = setter_fn,
			val_type        = pt,
			val_bits        = val_bits,
		}
	}

	return true
}

// ---------------------------------------------------------------------------
// Pass 2: Emit merged Wasm module

GlueFunc :: struct {
	name:      string,
	is_render: bool,
	const_val: u32,
}

emit_i32_const :: #force_inline proc "contextless" (w: ^Writer, v: u32) -> bool {
	return w_byte(w, 0x41) && w_sleb32(w, transmute(i32)v)
}

emit_i64_const :: #force_inline proc "contextless" (w: ^Writer, v: i64) -> bool {
	return w_byte(w, 0x42) && w_sleb64(w, v)
}

emit_render_body :: proc "contextless" (
	w: ^Writer,
	dirty_hi_global: u32,
	has_baked_in_ct: bool,
	baked_in_ct_ptr: u32,
	has_baked_out_ct: bool,
	baked_out_ct_ptr: u32,
	out_ct_source_step: u32,
) -> bool {
	// Locals:
	//   0 ($input_size): param i32
	//   1 ($cur_ptr):    i32
	//   2 ($cur_len):    i32
	//   3 ($limit):      i32
	//   4 ($tmp):        i32
	//   5 ($res):        i64
	if !w_uleb32(w, 2) { return false } // 2 local groups
	if !w_uleb32(w, 4) || !w_byte(w, 0x7f) { return false } // 4 x i32
	if !w_uleb32(w, 1) || !w_byte(w, 0x7e) { return false } // 1 x i64

	L_INPUT_SIZE :: 0
	L_CUR_PTR    :: 1
	L_CUR_LEN    :: 2
	L_LIMIT      :: 3
	L_TMP        :: 4
	L_RES        :: 5
	REJECT_I64   :: min(i64) // 0x8000_0000_0000_0000

	n_steps := parsed_req.step_count

	for s: u32 = 0; s < n_steps; s += 1 {
		sp := &step_plans[s]
		req_step := &parsed_req.steps[s]
		comp := req_step.component

		if s == 0 {
			if sp.has_input {
				// Trap if host passed input_size > step[0].in_cap.
				if !w_byte(w, 0x20) || !w_uleb32(w, L_INPUT_SIZE) { return false }
				if !emit_i32_const(w, sp.in_cap) { return false }
				if !w_byte(w, 0x4b) { return false } // i32.gt_u
				if !w_byte(w, 0x04) || !w_byte(w, 0x40) || !w_byte(w, 0x00) || !w_byte(w, 0x0b) { return false }
				// $cur_len = $input_size
				if !w_byte(w, 0x20) || !w_uleb32(w, L_INPUT_SIZE) { return false }
				if !w_byte(w, 0x21) || !w_uleb32(w, L_CUR_LEN) { return false }
			} else {
				// Inputless generator: pass 0 to step 0's render.
				if !emit_i32_const(w, 0) { return false }
				if !w_byte(w, 0x21) || !w_uleb32(w, L_CUR_LEN) { return false }
			}
		} else {
			// Check intermediate output fits step s's input capacity; reject cleanly if not.
			if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) { return false }
			if !emit_i32_const(w, sp.in_cap) { return false }
			if !w_byte(w, 0x4b) { return false } // i32.gt_u
			if !w_byte(w, 0x04) || !w_byte(w, 0x40) { return false }
			if !emit_i64_const(w, REJECT_I64) || !w_byte(w, 0x0f) || !w_byte(w, 0x0b) { return false }

			// Overlap-safe in-place handoff: memory.copy(sp.in_ptr, $cur_ptr, $cur_len)
			if !emit_i32_const(w, sp.in_ptr) { return false }
			if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_PTR) { return false }
			if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) { return false }
			if !w_byte(w, 0xfc) || !w_uleb32(w, 10) || !w_byte(w, 0x00) || !w_byte(w, 0x00) { return false }
		}

		// $limit = min_u($dirty_hi, sp.mem_bytes)
		if !w_byte(w, 0x23) || !w_uleb32(w, dirty_hi_global) { return false }
		if !emit_i32_const(w, sp.mem_bytes) { return false }
		if !w_byte(w, 0x23) || !w_uleb32(w, dirty_hi_global) { return false }
		if !emit_i32_const(w, sp.mem_bytes) { return false }
		if !w_byte(w, 0x49) { return false } // i32.lt_u
		if !w_byte(w, 0x1b) { return false } // select
		if !w_byte(w, 0x21) || !w_uleb32(w, L_LIMIT) { return false }

		if !sp.has_input {
			// Zero [0, $limit) if $limit != 0
			if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
			if !w_byte(w, 0x04) || !w_byte(w, 0x40) { return false }
			if !emit_i32_const(w, 0) || !emit_i32_const(w, 0) { return false }
			if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
			if !w_byte(w, 0xfc) || !w_uleb32(w, 11) || !w_byte(w, 0x00) { return false } // memory.fill 0
			if !w_byte(w, 0x0b) { return false }
		} else {
			// Zero prefix [0, min_u($limit, sp.in_ptr)) when sp.in_ptr > 0
			if sp.in_ptr > 0 {
				if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
				if !emit_i32_const(w, sp.in_ptr) { return false }
				if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
				if !emit_i32_const(w, sp.in_ptr) { return false }
				if !w_byte(w, 0x49) || !w_byte(w, 0x1b) { return false } // i32.lt_u; select
				if !w_byte(w, 0x22) || !w_uleb32(w, L_TMP) { return false } // local.tee $tmp
				if !w_byte(w, 0x04) || !w_byte(w, 0x40) { return false }
				if !emit_i32_const(w, 0) || !emit_i32_const(w, 0) { return false }
				if !w_byte(w, 0x20) || !w_uleb32(w, L_TMP) { return false }
				if !w_byte(w, 0xfc) || !w_uleb32(w, 11) || !w_byte(w, 0x00) { return false } // memory.fill 0
				if !w_byte(w, 0x0b) { return false }
			}
			// Zero suffix [sp.in_ptr + $cur_len, $limit) when in_end < $limit
			if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) { return false }
			if !emit_i32_const(w, sp.in_ptr) || !w_byte(w, 0x6a) { return false } // i32.add
			if !w_byte(w, 0x22) || !w_uleb32(w, L_TMP) { return false } // local.tee $tmp (in_end)
			if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
			if !w_byte(w, 0x49) { return false } // i32.lt_u
			if !w_byte(w, 0x04) || !w_byte(w, 0x40) { return false }
			if !w_byte(w, 0x20) || !w_uleb32(w, L_TMP) { return false } // dst = in_end
			if !emit_i32_const(w, 0) { return false }                   // val = 0
			if !w_byte(w, 0x20) || !w_uleb32(w, L_LIMIT) { return false }
			if !w_byte(w, 0x20) || !w_uleb32(w, L_TMP) { return false }
			if !w_byte(w, 0x6b) { return false }                        // len = limit - in_end
			if !w_byte(w, 0xfc) || !w_uleb32(w, 11) || !w_byte(w, 0x00) { return false } // memory.fill 0
			if !w_byte(w, 0x0b) { return false }
		}

		// Update $dirty_hi = max_u($dirty_hi, sp.mem_bytes) before running step s.
		if !w_byte(w, 0x23) || !w_uleb32(w, dirty_hi_global) { return false }
		if !emit_i32_const(w, sp.mem_bytes) { return false }
		if !w_byte(w, 0x23) || !w_uleb32(w, dirty_hi_global) { return false }
		if !emit_i32_const(w, sp.mem_bytes) { return false }
		if !w_byte(w, 0x4b) || !w_byte(w, 0x1b) { return false } // i32.gt_u; select
		if !w_byte(w, 0x24) || !w_uleb32(w, dirty_hi_global) { return false }

		// Restore step s's active data segments via `memory.init`.
		for a := sp.active_seg_start; a < sp.active_seg_start + sp.active_seg_count; a += 1 {
			seg := active_segs[a]
			if !emit_i32_const(w, seg.dst_offset) { return false }
			if !emit_i32_const(w, 0) { return false }
			if !emit_i32_const(w, seg.bytes_len) { return false }
			if !w_byte(w, 0xfc) || !w_uleb32(w, 8) || !w_uleb32(w, sp.data_offset + seg.seg_idx_in_step) || !w_byte(w, 0x00) {
				return false
			}
		}

		// Propagate host-patchable multipart boundary UUID slots from metadata page.
		if s == 0 && has_baked_in_ct && is_multipart_ct(sp.in_ct.data[:sp.in_ct.len]) {
			if !emit_i32_const(w, sp.in_ct_ptr) { return false }
			if !emit_i32_const(w, baked_in_ct_ptr) { return false }
			if !emit_i32_const(w, sp.in_ct.len) { return false }
			if !w_byte(w, 0xfc) || !w_uleb32(w, 10) || !w_byte(w, 0x00) || !w_byte(w, 0x00) { return false }
		}
		if s == out_ct_source_step && has_baked_out_ct && sp.has_out_ct && is_multipart_ct(sp.out_ct.data[:sp.out_ct.len]) {
			if !emit_i32_const(w, sp.out_ct_ptr) { return false }
			if !emit_i32_const(w, baked_out_ct_ptr) { return false }
			if !emit_i32_const(w, sp.out_ct.len) { return false }
			if !w_byte(w, 0xfc) || !w_uleb32(w, 10) || !w_byte(w, 0x00) || !w_byte(w, 0x00) { return false }
		}

		// Reset every mutable global of step s to its initial value.
		for m := sp.mut_global_start; m < sp.mut_global_start + sp.mut_global_count; m += 1 {
			mg := mut_globals[m]
			expr := comp[mg.init_off:mg.init_off + mg.init_len]
			if !emit_remapped_init_expr(w, expr, sp.global_offset) { return false }
			if !w_byte(w, 0x24) || !w_uleb32(w, sp.global_offset + mg.global_idx_in_step) { return false }
		}

		// Call baked uniform setters for step s in sorted key order.
		u_end := req_step.uniform_start + req_step.uniform_count
		for u := req_step.uniform_start; u < u_end; u += 1 {
			bu := parsed_req.baked_uniforms[u]
			switch bu.val_type {
			case 0x7f: // i32
				if !emit_i32_const(w, u32(bu.val_bits)) { return false }
			case 0x7e: // i64
				if !emit_i64_const(w, transmute(i64)bu.val_bits) { return false }
			case 0x7d: // f32
				if !w_byte(w, 0x43) { return false }
				bits := u32(bu.val_bits)
				if !w_byte(w, u8(bits)) || !w_byte(w, u8(bits >> 8)) || !w_byte(w, u8(bits >> 16)) || !w_byte(w, u8(bits >> 24)) {
					return false
				}
			case 0x7c: // f64
				if !w_byte(w, 0x44) { return false }
				bits := bu.val_bits
				for k: u32 = 0; k < 8; k += 1 {
					if !w_byte(w, u8(bits >> (k * 8))) { return false }
				}
			case:
				return false
			}
			if !w_byte(w, 0x10) || !w_uleb32(w, sp.func_offset + bu.setter_func_idx) { return false }
			if !w_byte(w, 0x1a) { return false } // drop returned value
		}

		// Call step s's render($cur_len) -> $res
		if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) { return false }
		if !w_byte(w, 0x10) || !w_uleb32(w, sp.func_offset + sp.render_func) { return false }
		if !w_byte(w, 0x22) || !w_uleb32(w, L_RES) { return false }

		// If ($res < 0) return REJECT_I64
		if !emit_i64_const(w, 0) || !w_byte(w, 0x53) { return false } // i64.lt_s
		if !w_byte(w, 0x04) || !w_byte(w, 0x40) { return false }
		if !emit_i64_const(w, REJECT_I64) || !w_byte(w, 0x0f) || !w_byte(w, 0x0b) { return false }

		// Extract $cur_ptr and $cur_len from $res
		if !w_byte(w, 0x20) || !w_uleb32(w, L_RES) { return false }
		if !emit_i64_const(w, 32) || !w_byte(w, 0x88) || !w_byte(w, 0xa7) { return false } // i64.shr_u; i32.wrap_i64
		if !w_byte(w, 0x21) || !w_uleb32(w, L_CUR_PTR) { return false }

		if !w_byte(w, 0x20) || !w_uleb32(w, L_RES) || !w_byte(w, 0xa7) { return false } // i32.wrap_i64
		if !w_byte(w, 0x21) || !w_uleb32(w, L_CUR_LEN) { return false }

		// Validate step s's output bounds: $cur_len <= out_cap && u64($cur_ptr) + u64($cur_len) <= mem_bytes
		if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) { return false }
		if !emit_i32_const(w, sp.out_cap) || !w_byte(w, 0x4b) { return false } // i32.gt_u
		if !w_byte(w, 0x04) || !w_byte(w, 0x40) || !w_byte(w, 0x00) || !w_byte(w, 0x0b) { return false }

		if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_PTR) || !w_byte(w, 0xad) { return false } // i64.extend_i32_u
		if !w_byte(w, 0x20) || !w_uleb32(w, L_CUR_LEN) || !w_byte(w, 0xad) { return false } // i64.extend_i32_u
		if !w_byte(w, 0x7c) { return false } // i64.add
		if !emit_i64_const(w, i64(sp.mem_bytes)) || !w_byte(w, 0x56) { return false } // i64.gt_u
		if !w_byte(w, 0x04) || !w_byte(w, 0x40) || !w_byte(w, 0x00) || !w_byte(w, 0x0b) { return false }
	}

	// Return final step's $res
	if !w_byte(w, 0x20) || !w_uleb32(w, L_RES) { return false }
	return w_byte(w, 0x0b) // end
}

bake_recipe :: proc "contextless" () -> (u32, bool) {
	n_steps := parsed_req.step_count

	// Pass 1: analyze & validate every step + recipe compatibility.
	total_types: u32 = 0
	total_funcs: u32 = 0
	total_globals: u32 = 0
	total_step_data_segs: u32 = 0
	total_active_segs: u32 = 0
	total_mut_globals: u32 = 0
	shared_pages: u32 = 0

	tracked_type: ContentTypeBuf
	has_tracked_type := false
	out_ct_source_step: u32 = NO_INDEX
	tracked_is_utf8 := false

	for s: u32 = 0; s < n_steps; s += 1 {
		if !analyze_step(s, &total_active_segs, &total_mut_globals) { return 0, false }
		sp := &step_plans[s]

		// Recipe compatibility (docs/recipes.md)
		if s > 0 {
			if !sp.has_input { return 0, false }
			if !tracked_is_utf8 && sp.input_is_utf8 { return 0, false }
			if sp.has_in_ct {
				if !has_tracked_type { return 0, false }
				if !content_type_accepts(sp.in_ct.data[:sp.in_ct.len], tracked_type.data[:tracked_type.len]) {
					return 0, false
				}
			}
		}
		if sp.has_out_ct {
			tracked_type = sp.out_ct
			has_tracked_type = true
			out_ct_source_step = s
		} else if sp.has_input && !sp.input_is_utf8 && sp.output_is_utf8 {
			has_tracked_type = false
			out_ct_source_step = NO_INDEX
		}
		tracked_is_utf8 = sp.output_is_utf8

		if total_types + sp.type_count > MAX_TOTAL_TYPES { return 0, false }
		if total_funcs + sp.func_count > MAX_TOTAL_FUNCS { return 0, false }
		if total_globals + sp.global_count > MAX_TOTAL_GLOBALS { return 0, false }
		if total_step_data_segs + sp.data_count > MAX_TOTAL_DATA_SEGS { return 0, false }

		sp.type_offset = total_types
		sp.func_offset = total_funcs
		sp.global_offset = total_globals
		total_types += sp.type_count
		total_funcs += sp.func_count
		total_globals += sp.global_count
		total_step_data_segs += sp.data_count
		if sp.mem_min_pages > shared_pages { shared_pages = sp.mem_min_pages }
	}

	first := &step_plans[0]
	last := &step_plans[n_steps - 1]

	has_baked_in_ct := first.has_in_ct
	has_baked_out_ct := has_tracked_type
	meta_needed := has_baked_in_ct || has_baked_out_ct

	total_pages := shared_pages + (meta_needed ? 1 : 0)
	if total_pages > MAX_MERGED_MEMORY_PAGES { return 0, false }
	meta_base := shared_pages * WASM_PAGE_BYTES
	baked_in_ct_ptr := meta_base
	baked_out_ct_ptr := meta_base + MAX_CONTENT_TYPE_LEN

	meta_seg_count: u32 = (has_baked_in_ct ? 1 : 0) + (has_baked_out_ct ? 1 : 0)
	total_data_segs := meta_seg_count + total_step_data_segs
	if total_data_segs > MAX_TOTAL_DATA_SEGS { return 0, false }

	cur_data_off := meta_seg_count
	for s: u32 = 0; s < n_steps; s += 1 {
		step_plans[s].data_offset = cur_data_off
		cur_data_off += step_plans[s].data_count
	}

	// Build list of glue functions to export.
	glue_funcs: [10]GlueFunc
	glue_count: u32 = 0
	add_glue :: proc "contextless" (arr: ^[10]GlueFunc, cnt: ^u32, g: GlueFunc) {
		arr[cnt^] = g
		cnt^ += 1
	}

	if first.has_input {
		add_glue(&glue_funcs, &glue_count, GlueFunc{name = "input_ptr", const_val = first.in_ptr})
		add_glue(&glue_funcs, &glue_count, GlueFunc{
			name      = first.input_is_utf8 ? "input_utf8_cap" : "input_bytes_cap",
			const_val = first.in_cap,
		})
	}
	if has_baked_in_ct {
		add_glue(&glue_funcs, &glue_count, GlueFunc{name = "input_content_type_ptr", const_val = baked_in_ct_ptr})
		add_glue(&glue_funcs, &glue_count, GlueFunc{name = "input_content_type_size", const_val = first.in_ct.len})
	}
	add_glue(&glue_funcs, &glue_count, GlueFunc{
		name      = last.output_is_utf8 ? "output_utf8_cap" : "output_bytes_cap",
		const_val = last.out_cap,
	})
	if has_baked_out_ct {
		add_glue(&glue_funcs, &glue_count, GlueFunc{name = "output_content_type_ptr", const_val = baked_out_ct_ptr})
		add_glue(&glue_funcs, &glue_count, GlueFunc{name = "output_content_type_size", const_val = tracked_type.len})
	}
	add_glue(&glue_funcs, &glue_count, GlueFunc{name = "failure_modes_per_input_offset", const_val = 0})
	add_glue(&glue_funcs, &glue_count, GlueFunc{name = "render", is_render = true})

	glue_type_getter := total_types
	glue_type_render := total_types + 1
	dirty_hi_global := total_globals

	// Pass 2: Emit merged Wasm module into output_buf.
	w := Writer{buf = &output_buf[0], pos = 0, cap = OUTPUT_CAP}

	// Wasm magic + version 1
	header := [8]u8{0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00}
	if !w_bytes(&w, header[:]) { return 0, false }

	// Section 1: Type
	{
		if !w_byte(&w, 1) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_types + 2) { return 0, false }
		for s: u32 = 0; s < n_steps; s += 1 {
			sp := &step_plans[s]
			if sp.type_count == 0 { continue }
			comp := parsed_req.steps[s].component
			sr := Reader{data = raw_data(comp), pos = sp.type_payload_off, end = sp.type_payload_off + sp.type_payload_len}
			_, _ = r_u32(&sr) // skip per-step count
			if !w_bytes(&w, comp[sr.pos:sr.end]) { return 0, false }
		}
		// Glue type 0: () -> i32
		if !w_byte(&w, 0x60) || !w_byte(&w, 0x00) || !w_byte(&w, 0x01) || !w_byte(&w, 0x7f) { return 0, false }
		// Glue type 1: (i32) -> i64
		if !w_byte(&w, 0x60) || !w_byte(&w, 0x01) || !w_byte(&w, 0x7f) || !w_byte(&w, 0x01) || !w_byte(&w, 0x7e) { return 0, false }
		w_end_sized(&w, mark)
	}

	// Section 3: Function
	{
		if !w_byte(&w, 3) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_funcs + glue_count) { return 0, false }
		for s: u32 = 0; s < n_steps; s += 1 {
			sp := &step_plans[s]
			comp := parsed_req.steps[s].component
			sr := Reader{data = raw_data(comp), pos = sp.func_payload_off, end = sp.func_payload_off + sp.func_payload_len}
			cnt, _ := r_u32(&sr)
			for i: u32 = 0; i < cnt; i += 1 {
				tidx, _ := r_u32(&sr)
				if !w_uleb32(&w, tidx + sp.type_offset) { return 0, false }
			}
		}
		for g: u32 = 0; g < glue_count; g += 1 {
			tidx := glue_funcs[g].is_render ? glue_type_render : glue_type_getter
			if !w_uleb32(&w, tidx) { return 0, false }
		}
		w_end_sized(&w, mark)
	}

	// Section 5: Memory (fixed min == max == total_pages)
	{
		if !w_byte(&w, 5) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, 1) || !w_byte(&w, 0x01) || !w_uleb32(&w, total_pages) || !w_uleb32(&w, total_pages) {
			return 0, false
		}
		w_end_sized(&w, mark)
	}

	// Section 6: Global
	{
		if !w_byte(&w, 6) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_globals + 1) { return 0, false }
		for s: u32 = 0; s < n_steps; s += 1 {
			sp := &step_plans[s]
			if sp.global_count == 0 { continue }
			comp := parsed_req.steps[s].component
			sr := Reader{data = raw_data(comp), pos = sp.global_payload_off, end = sp.global_payload_off + sp.global_payload_len}
			cnt, _ := r_u32(&sr)
			for i: u32 = 0; i < cnt; i += 1 {
				vt, _ := r_byte(&sr)
				mut_b, _ := r_byte(&sr)
				ioff := sr.pos
				// Advance past single-op init expr + 0x0b
				op, _ := r_byte(&sr)
				switch op {
				case 0x41: _, _ = r_s32(&sr)
				case 0x42: _, _ = r_s64(&sr)
				case 0x43: _, _ = r_skip(&sr, 4)
				case 0x44: _, _ = r_skip(&sr, 8)
				case 0x23: _, _ = r_u32(&sr)
				case 0xd0: _, _ = r_byte(&sr)
				case 0xfd: _, _ = r_u32(&sr); _, _ = r_skip(&sr, 16)
				}
				ilen := sr.pos - ioff
				_, _ = r_byte(&sr) // 0x0b
				if !w_byte(&w, vt) || !w_byte(&w, mut_b) { return 0, false }
				if !emit_remapped_init_expr(&w, comp[ioff:ioff + ilen], sp.global_offset) { return 0, false }
				if !w_byte(&w, 0x0b) { return 0, false }
			}
		}
		// $dirty_hi: (mut i32) = i32.const 0
		if !w_byte(&w, 0x7f) || !w_byte(&w, 0x01) || !w_byte(&w, 0x41) || !w_byte(&w, 0x00) || !w_byte(&w, 0x0b) {
			return 0, false
		}
		w_end_sized(&w, mark)
	}

	// Section 7: Export
	{
		if !w_byte(&w, 7) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, 1 + glue_count) { return 0, false }
		// Export memory 0
		if !w_name(&w, "memory") || !w_byte(&w, 0x02) || !w_uleb32(&w, 0) { return 0, false }
		for g: u32 = 0; g < glue_count; g += 1 {
			if !w_name(&w, glue_funcs[g].name) || !w_byte(&w, 0x00) || !w_uleb32(&w, total_funcs + g) {
				return 0, false
			}
		}
		w_end_sized(&w, mark)
	}

	// Section 12: DataCount (required before Code section when memory.init / data.drop appear)
	if total_data_segs > 0 {
		if !w_byte(&w, 12) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_data_segs) { return 0, false }
		w_end_sized(&w, mark)
	}

	// Section 10: Code
	{
		if !w_byte(&w, 10) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_funcs + glue_count) { return 0, false }
		for s: u32 = 0; s < n_steps; s += 1 {
			sp := &step_plans[s]
			comp := parsed_req.steps[s].component
			sr := Reader{data = raw_data(comp), pos = sp.code_payload_off, end = sp.code_payload_off + sp.code_payload_len}
			cnt, _ := r_u32(&sr)
			for i: u32 = 0; i < cnt; i += 1 {
				blen, _ := r_u32(&sr)
				boff, _ := r_skip(&sr, blen)
				bmark, bok := w_begin_sized(&w)
				if !bok { return 0, false }
				if !rewrite_function_body(&w, comp[boff:boff + blen], sp) { return 0, false }
				w_end_sized(&w, bmark)
			}
		}
		for g: u32 = 0; g < glue_count; g += 1 {
			bmark, bok := w_begin_sized(&w)
			if !bok { return 0, false }
			if glue_funcs[g].is_render {
				if !emit_render_body(&w, dirty_hi_global, has_baked_in_ct, baked_in_ct_ptr, has_baked_out_ct, baked_out_ct_ptr, out_ct_source_step) {
					return 0, false
				}
			} else {
				if !w_byte(&w, 0x00) || !emit_i32_const(&w, glue_funcs[g].const_val) || !w_byte(&w, 0x0b) {
					return 0, false
				}
			}
			w_end_sized(&w, bmark)
		}
		w_end_sized(&w, mark)
	}

	// Section 11: Data
	if total_data_segs > 0 {
		if !w_byte(&w, 11) { return 0, false }
		mark, ok := w_begin_sized(&w)
		if !ok { return 0, false }
		if !w_uleb32(&w, total_data_segs) { return 0, false }

		// Active metadata segments (disjoint, placed on metadata page above shared memory)
		if has_baked_in_ct {
			if !w_byte(&w, 0x00) || !emit_i32_const(&w, baked_in_ct_ptr) || !w_byte(&w, 0x0b) { return 0, false }
			if !w_uleb32(&w, first.in_ct.len) || !w_bytes(&w, first.in_ct.data[:first.in_ct.len]) { return 0, false }
		}
		if has_baked_out_ct {
			if !w_byte(&w, 0x00) || !emit_i32_const(&w, baked_out_ct_ptr) || !w_byte(&w, 0x0b) { return 0, false }
			if !w_uleb32(&w, tracked_type.len) || !w_bytes(&w, tracked_type.data[:tracked_type.len]) { return 0, false }
		}

		// All step data segments emitted as passive (flags = 0x01)
		for s: u32 = 0; s < n_steps; s += 1 {
			sp := &step_plans[s]
			if sp.data_count == 0 { continue }
			comp := parsed_req.steps[s].component
			sr := Reader{data = raw_data(comp), pos = sp.data_payload_off, end = sp.data_payload_off + sp.data_payload_len}
			cnt, _ := r_u32(&sr)
			for i: u32 = 0; i < cnt; i += 1 {
				flags, _ := r_u32(&sr)
				switch flags {
				case 0:
					// skip offset init_expr + 0x0b
					op, _ := r_byte(&sr)
					if op == 0x41 { _, _ = r_s32(&sr) } else { _, _ = r_u32(&sr) }
					_, _ = r_byte(&sr)
				case 1:
					// passive already
				case 2:
					_, _ = r_u32(&sr)
					op, _ := r_byte(&sr)
					if op == 0x41 { _, _ = r_s32(&sr) } else { _, _ = r_u32(&sr) }
					_, _ = r_byte(&sr)
				}
				dlen, _ := r_u32(&sr)
				doff, _ := r_skip(&sr, dlen)
				if !w_byte(&w, 0x01) || !w_uleb32(&w, dlen) || !w_bytes(&w, comp[doff:doff + dlen]) {
					return 0, false
				}
			}
		}
		w_end_sized(&w, mark)
	}

	return w.pos, true
}

// ---------------------------------------------------------------------------
// Entry point

@(export)
render :: proc "c" (input_size: u32) -> u64 {
	if input_size > INPUT_CAP {
		intrinsics.trap()
	}
	if !parse_multipart(input_buf[:input_size]) {
		return u64(1) << 63
	}
	out_len, ok := bake_recipe()
	if !ok {
		return u64(1) << 63
	}
	out_ptr := u32(uintptr(&output_buf[0]))
	return (u64(out_ptr) << 32) | u64(out_len)
}

// Iterative JSON (RFC 8259) syntax scanner shared by the NDJSON components.
//
// scan_value checks one JSON value and can copy it, without insignificant
// whitespace, to a Writer. Nesting uses an explicit stack, so the call graph
// has no cycles and MAX_DEPTH bounds the working memory. The scanner assumes
// valid UTF-8 input, which the UTF-8 input contract already guarantees.
package json_scan

import "base:intrinsics"

MAX_DEPTH :: 512

// Failure modes. Components multiply the byte offset by MODE_COUNT and add
// one of these, as the Content contract's optional failure detail defines.
Mode :: enum u32 {
	Syntax    = 0, // Byte is not valid JSON at this position.
	Too_Deep  = 1, // Nesting is deeper than MAX_DEPTH.
	Not_Array = 2, // Top-level value is not an array (json-array-to-ndjson only).
}
MODE_COUNT :: 3

Error :: struct {
	failed: bool,
	pos:    u32,
	mode:   Mode,
}

// Writer copies minified JSON. A nil buf disables output.
Writer :: struct {
	buf: [^]u8,
	cap: u32,
	len: u32,
}

OBJECT :: u8(0)
ARRAY :: u8(1)

stack: [MAX_DEPTH]u8

emit_byte :: #force_inline proc "contextless" (w: ^Writer, b: u8) {
	if w.buf == nil { return }
	if w.len >= w.cap { intrinsics.trap() }
	w.buf[w.len] = b
	w.len += 1
}

emit_span :: proc "contextless" (w: ^Writer, src: []u8, start: u32, end: u32) {
	if w.buf == nil { return }
	n := end - start
	if n > w.cap - w.len { intrinsics.trap() }
	intrinsics.mem_copy_non_overlapping(&w.buf[w.len], &src[start], n)
	w.len += n
}

// JSON whitespace. NDJSON lines end at '\n', so a line scan passes
// newline_is_space = false and treats '\n' as the end of the line.
is_space :: #force_inline proc "contextless" (b: u8, newline_is_space: bool) -> bool {
	return b == ' ' || b == '\t' || b == '\r' || (newline_is_space && b == '\n')
}

skip_space :: proc "contextless" (src: []u8, pos: u32, end: u32, newline_is_space: bool) -> u32 {
	p := pos
	for p < end && is_space(src[p], newline_is_space) { p += 1 }
	return p
}

fail :: #force_inline proc "contextless" (pos: u32, mode: Mode = .Syntax) -> Error {
	return Error{failed = true, pos = pos, mode = mode}
}

is_digit :: #force_inline proc "contextless" (b: u8) -> bool { return b >= '0' && b <= '9' }

is_hex :: #force_inline proc "contextless" (b: u8) -> bool {
	return is_digit(b) || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F')
}

// src[pos] is the opening quote. Returns the position after the closing quote.
scan_string :: proc "contextless" (src: []u8, pos: u32, end: u32, w: ^Writer) -> (u32, Error) {
	p := pos + 1
	for p < end {
		b := src[p]
		if b == '"' {
			emit_span(w, src, pos, p + 1)
			return p + 1, {}
		}
		if b < 0x20 { return p, fail(p) }
		if b == '\\' {
			p += 1
			if p >= end { return p, fail(p) }
			switch src[p] {
			case '"', '\\', '/', 'b', 'f', 'n', 'r', 't':
				p += 1
			case 'u':
				for i: u32 = 1; i <= 4; i += 1 {
					if p + i >= end || !is_hex(src[p + i]) { return p + i, fail(p + i) }
				}
				p += 5
			case:
				return p, fail(p)
			}
			continue
		}
		p += 1
	}
	return p, fail(p)
}

scan_digits :: proc "contextless" (src: []u8, pos: u32, end: u32) -> (u32, Error) {
	if pos >= end || !is_digit(src[pos]) { return pos, fail(pos) }
	p := pos + 1
	for p < end && is_digit(src[p]) { p += 1 }
	return p, {}
}

scan_number :: proc "contextless" (src: []u8, pos: u32, end: u32, w: ^Writer) -> (u32, Error) {
	p := pos
	if src[p] == '-' { p += 1 }
	if p >= end { return p, fail(p) }
	if src[p] == '0' {
		p += 1
	} else {
		err: Error
		p, err = scan_digits(src, p, end)
		if err.failed { return p, err }
	}
	if p < end && src[p] == '.' {
		err: Error
		p, err = scan_digits(src, p + 1, end)
		if err.failed { return p, err }
	}
	if p < end && (src[p] == 'e' || src[p] == 'E') {
		p += 1
		if p < end && (src[p] == '+' || src[p] == '-') { p += 1 }
		err: Error
		p, err = scan_digits(src, p, end)
		if err.failed { return p, err }
	}
	emit_span(w, src, pos, p)
	return p, {}
}

scan_literal :: proc "contextless" (src: []u8, pos: u32, end: u32, word: string, w: ^Writer) -> (u32, Error) {
	n := u32(len(word))
	for i: u32 = 0; i < n; i += 1 {
		if pos + i >= end || src[pos + i] != word[i] { return pos + i, fail(pos + i) }
	}
	emit_span(w, src, pos, pos + n)
	return pos + n, {}
}

// Scans `"key" :` after an object opens or after a comma inside an object.
scan_key :: proc "contextless" (src: []u8, pos: u32, end: u32, nl: bool, w: ^Writer) -> (u32, Error) {
	p := skip_space(src, pos, end, nl)
	if p >= end || src[p] != '"' { return p, fail(p) }
	err: Error
	p, err = scan_string(src, p, end, w)
	if err.failed { return p, err }
	p = skip_space(src, p, end, nl)
	if p >= end || src[p] != ':' { return p, fail(p) }
	emit_byte(w, ':')
	return p + 1, {}
}

// Scans one JSON value that starts at or after pos (after optional
// whitespace) and ends before end. Returns the position after the value;
// trailing whitespace is not consumed.
scan_value :: proc "contextless" (src: []u8, pos: u32, end: u32, newline_is_space: bool, w: ^Writer) -> (u32, Error) {
	nl := newline_is_space
	p := pos
	depth: u32 = 0
	err: Error
	want_value := true

	for {
		if want_value {
			p = skip_space(src, p, end, nl)
			if p >= end { return p, fail(p) }
			c := src[p]
			switch c {
			case '{', '[':
				if depth >= MAX_DEPTH { return p, fail(p, .Too_Deep) }
				kind := c == '{' ? OBJECT : ARRAY
				close := c == '{' ? u8('}') : u8(']')
				stack[depth] = kind
				depth += 1
				emit_byte(w, c)
				p = skip_space(src, p + 1, end, nl)
				if p < end && src[p] == close {
					depth -= 1
					emit_byte(w, close)
					p += 1
					want_value = false
				} else if kind == OBJECT {
					p, err = scan_key(src, p, end, nl, w)
					if err.failed { return p, err }
				}
				continue
			case '"':
				p, err = scan_string(src, p, end, w)
			case '-', '0' ..= '9':
				p, err = scan_number(src, p, end, w)
			case 't':
				p, err = scan_literal(src, p, end, "true", w)
			case 'f':
				p, err = scan_literal(src, p, end, "false", w)
			case 'n':
				p, err = scan_literal(src, p, end, "null", w)
			case:
				return p, fail(p)
			}
			if err.failed { return p, err }
			want_value = false
		}

		if depth == 0 { return p, {} }

		p = skip_space(src, p, end, nl)
		if p >= end { return p, fail(p) }
		c := src[p]
		top := stack[depth - 1]
		if c == ',' {
			emit_byte(w, ',')
			p += 1
			if top == OBJECT {
				p, err = scan_key(src, p, end, nl, w)
				if err.failed { return p, err }
			}
			want_value = true
		} else if (c == '}' && top == OBJECT) || (c == ']' && top == ARRAY) {
			emit_byte(w, c)
			depth -= 1
			p += 1
		} else {
			return p, fail(p)
		}
	}
}

// Packs a rejection for the Content render result.
reject :: proc "contextless" (err: Error) -> u64 {
	return (u64(1) << 63) | u64(err.pos * MODE_COUNT + u32(err.mode))
}

success :: #force_inline proc "contextless" (ptr: rawptr, size: u32) -> u64 {
	return (u64(u32(uintptr(ptr))) << 32) | u64(size)
}

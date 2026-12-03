// Converts a top-level JSON array to NDJSON. Each element becomes one line,
// in order, with insignificant whitespace removed, so pretty-printed elements
// still fit on one line. Every line ends with a newline; an empty array gives
// empty output. A rejection reports the byte offset and a failure mode
// (0 syntax, 1 nesting deeper than 512, 2 top-level value is not an array).
package json_array_to_ndjson

import "base:intrinsics"
import js "lib"

INPUT_CAP :: 4 * 1024 * 1024
// Each element's newline replaces its `,` or the closing `]`, and minified
// elements are never longer than their source, so output fits in input size.
OUTPUT_CAP :: INPUT_CAP

input_buf: [INPUT_CAP]u8
output_buf: [OUTPUT_CAP]u8
input_content_type := [16]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'j', 's', 'o', 'n'}
output_content_type := [20]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'x', '-', 'n', 'd', 'j', 's', 'o', 'n'}

@(export)
input_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&input_buf[0])) }
@(export)
input_utf8_cap :: proc "contextless" () -> u32 { return INPUT_CAP }
@(export)
output_utf8_cap :: proc "contextless" () -> u32 { return OUTPUT_CAP }
@(export)
input_content_type_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&input_content_type[0])) }
@(export)
input_content_type_size :: proc "contextless" () -> u32 { return len(input_content_type) }
@(export)
output_content_type_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&output_content_type[0])) }
@(export)
output_content_type_size :: proc "contextless" () -> u32 { return len(output_content_type) }
@(export)
failure_modes_per_input_offset :: proc "contextless" () -> u32 { return js.MODE_COUNT }

@(export)
render :: proc "contextless" (input_size: u32) -> u64 {
	if input_size > INPUT_CAP { intrinsics.trap() }
	src := input_buf[:input_size]
	w := js.Writer{buf = &output_buf[0], cap = OUTPUT_CAP}
	err: js.Error

	p := js.skip_space(src, 0, input_size, true)
	if p >= input_size { return js.reject(js.fail(p)) }
	if src[p] != '[' {
		// Report a syntax error for invalid JSON, or Not_Array for valid JSON.
		end: u32
		end, err = js.scan_value(src, p, input_size, true, &js.Writer{})
		if err.failed { return js.reject(err) }
		end = js.skip_space(src, end, input_size, true)
		if end != input_size { return js.reject(js.fail(end)) }
		return js.reject(js.fail(p, .Not_Array))
	}

	p = js.skip_space(src, p + 1, input_size, true)
	if p < input_size && src[p] == ']' {
		p += 1
	} else {
		for {
			p, err = js.scan_value(src, p, input_size, true, &w)
			if err.failed { return js.reject(err) }
			js.emit_byte(&w, '\n')
			p = js.skip_space(src, p, input_size, true)
			if p >= input_size { return js.reject(js.fail(p)) }
			if src[p] == ']' { p += 1; break }
			if src[p] != ',' { return js.reject(js.fail(p)) }
			p += 1
		}
	}
	p = js.skip_space(src, p, input_size, true)
	if p != input_size { return js.reject(js.fail(p)) }
	return js.success(&output_buf[0], w.len)
}

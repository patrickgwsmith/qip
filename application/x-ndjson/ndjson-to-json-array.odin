// Converts NDJSON to one JSON array. Each non-blank line becomes one element,
// in order, with insignificant whitespace removed. Output is `[a,b,...]` and a
// newline; input with no records gives `[]`. A rejection reports the byte
// offset and a failure mode (0 syntax, 1 nesting deeper than 512, 2 unused).
package ndjson_to_json_array

import "base:intrinsics"
import js "lib"

INPUT_CAP :: 4 * 1024 * 1024
// Minified records are never longer than their lines; add `[`, `]`, and `\n`.
OUTPUT_CAP :: INPUT_CAP + 3

input_buf: [INPUT_CAP]u8
output_buf: [OUTPUT_CAP]u8
input_content_type := [20]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'x', '-', 'n', 'd', 'j', 's', 'o', 'n'}
output_content_type := [16]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'j', 's', 'o', 'n'}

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
	js.emit_byte(&w, '[')
	first := true
	p: u32 = 0
	for p < input_size {
		p = js.skip_space(src, p, input_size, false)
		if p < input_size && src[p] != '\n' {
			if !first { js.emit_byte(&w, ',') }
			first = false
			err: js.Error
			p, err = js.scan_value(src, p, input_size, false, &w)
			if err.failed { return js.reject(err) }
			p = js.skip_space(src, p, input_size, false)
			if p < input_size && src[p] != '\n' { return js.reject(js.fail(p)) }
		}
		p += 1
	}
	js.emit_byte(&w, ']')
	js.emit_byte(&w, '\n')
	return js.success(&output_buf[0], w.len)
}

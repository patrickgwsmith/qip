// Passes NDJSON input through unchanged when every line holds exactly one JSON
// value. Lines that hold only spaces, tabs, or a carriage return are allowed
// and skipped. A rejection reports the byte offset and a failure mode
// (0 syntax, 1 nesting deeper than 512, 2 unused here).
package ndjson_must_be_valid

import "base:intrinsics"
import js "lib"

INPUT_CAP :: 8 * 1024 * 1024

input_buf: [INPUT_CAP]u8
content_type := [20]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'x', '-', 'n', 'd', 'j', 's', 'o', 'n'}

@(export)
input_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&input_buf[0])) }
@(export)
input_utf8_cap :: proc "contextless" () -> u32 { return INPUT_CAP }
@(export)
output_utf8_cap :: proc "contextless" () -> u32 { return INPUT_CAP }
@(export)
input_content_type_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&content_type[0])) }
@(export)
input_content_type_size :: proc "contextless" () -> u32 { return len(content_type) }
@(export)
output_content_type_ptr :: proc "contextless" () -> u32 { return u32(uintptr(&content_type[0])) }
@(export)
output_content_type_size :: proc "contextless" () -> u32 { return len(content_type) }
@(export)
failure_modes_per_input_offset :: proc "contextless" () -> u32 { return js.MODE_COUNT }

@(export)
render :: proc "contextless" (input_size: u32) -> u64 {
	if input_size > INPUT_CAP { intrinsics.trap() }
	src := input_buf[:input_size]
	w := js.Writer{}
	p: u32 = 0
	for p < input_size {
		p = js.skip_space(src, p, input_size, false)
		if p < input_size && src[p] != '\n' {
			err: js.Error
			p, err = js.scan_value(src, p, input_size, false, &w)
			if err.failed { return js.reject(err) }
			p = js.skip_space(src, p, input_size, false)
			if p < input_size && src[p] != '\n' { return js.reject(js.fail(p)) }
		}
		p += 1
	}
	return js.success(&input_buf[0], input_size)
}

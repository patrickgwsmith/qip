// Counts the records in NDJSON input: lines that contain a byte other than
// space, tab, or carriage return. Outputs the decimal count and a newline.
// A last line without a trailing newline still counts. It does not parse the
// records; put ndjson-must-be-valid.wasm first to reject malformed lines.
package ndjson_count

import "base:intrinsics"

INPUT_CAP :: 8 * 1024 * 1024
OUTPUT_CAP :: 32

input_buf: [INPUT_CAP]u8
output_buf: [OUTPUT_CAP]u8
input_content_type := [20]u8{'a', 'p', 'p', 'l', 'i', 'c', 'a', 't', 'i', 'o', 'n', '/', 'x', '-', 'n', 'd', 'j', 's', 'o', 'n'}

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

count_records :: proc "contextless" (size: u32) -> u32 {
	count: u32 = 0
	has_content := false
	for i: u32 = 0; i < size; i += 1 {
		b := input_buf[i]
		if b == '\n' {
			count += u32(has_content)
			has_content = false
		} else if b != ' ' && b != '\t' && b != '\r' {
			has_content = true
		}
	}
	return count + u32(has_content)
}

@(export)
render :: proc "contextless" (input_size: u32) -> u64 {
	if input_size > INPUT_CAP { intrinsics.trap() }
	n := count_records(input_size)

	digits: [10]u8
	len: u32 = 0
	for {
		digits[len] = '0' + u8(n % 10)
		len += 1
		n /= 10
		if n == 0 { break }
	}
	out: u32 = 0
	for len > 0 {
		len -= 1
		output_buf[out] = digits[len]
		out += 1
	}
	output_buf[out] = '\n'
	out += 1
	return (u64(u32(uintptr(&output_buf[0]))) << 32) | u64(out)
}

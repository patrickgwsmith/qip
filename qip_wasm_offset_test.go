package main

import "testing"

// A module with one imported function, two defined functions and a name section naming the
// second defined one.
var wasmOffsetFixture = []byte{
	0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
	0x01, 0x04, 0x01, 0x60, 0x00, 0x00, // type: () -> ()
	0x02, 0x07, 0x01, 0x01, 'm', 0x01, 'f', 0x00, 0x00, // import m.f func 0
	0x03, 0x03, 0x02, 0x00, 0x00, // two functions
	0x0a, 0x0c, 0x02, // code, two bodies
	0x04, 0x00, 0x01, 0x01, 0x0b, // body of function 1: size at 31, bytes 32..35
	0x05, 0x00, 0x03, 0x40, 0x0b, 0x0b, // body of function 2, with a loop at 38
	0x00, 0x0e, 0x04, 'n', 'a', 'm', 'e', // name section
	0x01, 0x07, 0x01, 0x02, 0x04, 'w', 'a', 'l', 'k', // function 2 is "walk"
}

func TestDescribeWasmOffset(t *testing.T) {
	cases := []struct {
		offset int
		want   string
	}{
		{0, ""},
		{31, ""}, // a body size, not a body
		{32, " in function 1"},
		{35, " in function 1"},
		{38, " in function 2 $walk"},
		{len(wasmOffsetFixture), ""},
	}
	for _, c := range cases {
		if got := describeWasmOffset(wasmOffsetFixture, c.offset); got != c.want {
			t.Errorf("offset %d: got %q, want %q", c.offset, got, c.want)
		}
	}
	if got := describeWasmOffset([]byte("not wasm"), 3); got != "" {
		t.Errorf("non-wasm input: got %q", got)
	}
	truncated := wasmOffsetFixture[:33]
	if got := describeWasmOffset(truncated, 31); got != "" {
		t.Errorf("truncated module: got %q", got)
	}
}

func TestDescribeInputOffsetUsesWasmFunctions(t *testing.T) {
	if got := describeInputOffset(wasmOffsetFixture, 38, "application/wasm"); got != " in function 2 $walk" {
		t.Errorf("got %q", got)
	}
}

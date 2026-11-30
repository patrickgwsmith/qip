package main

import "core:encoding/endian"
import "core:fmt"
import "core:os"
import component "generated:component"

failed := false

expect_u32 :: proc(memory: []u8, offset: int, expected: u32) {
	if got, _ := endian.get_u32(memory[offset:], .Little); got != expected {
		fmt.eprintfln("offset %d: expected %8x, got %8x", offset, expected, got)
		failed = true
	}
}

expect_u64 :: proc(memory: []u8, offset: int, expected: u64) {
	if got, _ := endian.get_u64(memory[offset:], .Little); got != expected {
		fmt.eprintfln("offset %d: expected %16x, got %16x", offset, expected, got)
		failed = true
	}
}

main :: proc() {
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, _ := component.workspace_init(memory, dirty_pages)
	instance: component.Instance
	if component.init(&instance, &workspace, 0) != .Ok do os.exit(1)
	offset, size, status := component.render(&instance, 0)
	if status != .Ok || offset != 64 || size != 88 {
		fmt.eprintln("render returned", status, offset, size)
		os.exit(1)
	}
	expect_u32(memory, 64, 0x40000000) // nearest(2.5) = 2, ties to even
	expect_u32(memory, 68, 0x80000000) // nearest(-0.5) preserves -0
	expect_u32(memory, 72, 0x80000000) // min(+0, -0) = -0
	expect_u32(memory, 76, 0x00000000) // max(+0, -0) = +0
	expect_u32(memory, 80, 0x40400000) // abs(-3) = 3
	expect_u32(memory, 84, 0xbf800000) // copysign(1, -2) = -1
	expect_u32(memory, 88, 0xfffffffd) // trunc(-3.75) = -3
	expect_u32(memory, 92, 0xc0e00000) // convert(-7) = -7.0
	expect_u64(memory, 96, 0x4000000000000000)
	expect_u64(memory, 104, 0x8000000000000000)
	expect_u64(memory, 112, 0x8000000000000000)
	expect_u64(memory, 120, 0x0000000000000000)
	expect_u64(memory, 128, 0x400e000000000000)
	expect_u64(memory, 136, 0xc01c000000000000)
	expect_u64(memory, 144, 0x3ff8000000000000)
	if failed do os.exit(1)
}

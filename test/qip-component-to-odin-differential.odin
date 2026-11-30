package main

import "core:fmt"
import "core:os"
import component "generated:component"

// Read input from stdin, run the translated component, and write its output
// to stdout, so the shell test can compare it with `qip run`.
main :: proc() {
	input, err := os.read_entire_file_from_file(os.stdin, context.allocator)
	if err != nil {
		fmt.eprintln("read stdin:", err)
		os.exit(1)
	}
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, _ := component.workspace_init(memory, dirty_pages)
	if len(input) > component.INPUT_CAPACITY {
		fmt.eprintln("input too large")
		os.exit(1)
	}
	copy(workspace.memory[component.INPUT_OFFSET:], input)
	instance: component.Instance
	if s := component.init(&instance, &workspace, u32(len(input))); s != .Ok {
		fmt.eprintln("init returned", s)
		os.exit(1)
	}
	offset, size, status := component.render(&instance, u32(len(input)))
	if status != .Ok {
		fmt.eprintln("render returned", status)
		os.exit(2)
	}
	os.write(os.stdout, workspace.memory[offset:][:size])
}

package main

import "core:fmt"
import "core:os"
import component "generated:component"

main :: proc() {
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, status := component.workspace_init(memory, dirty_pages)
	if status != .Ok do fail("workspace_init", status)

	input := "Odin"
	copy(workspace.memory[component.INPUT_OFFSET:], input)
	instance: component.Instance
	if s := component.init(&instance, &workspace, u32(len(input))); s != .Ok do fail("init", s)
	offset, size, s := component.render(&instance, u32(len(input)))
	if s != .Ok do fail("render", s)

	output := string(workspace.memory[offset:][:size])
	if output != "Hello, Odin" {
		fmt.eprintfln("expected %q, got %q", "Hello, Odin", output)
		os.exit(1)
	}
	if component.dirty_page_count(&instance) == 0 {
		fmt.eprintln("expected dirty pages after render")
		os.exit(1)
	}
}

fail :: proc(step: string, status: component.Status) -> ! {
	fmt.eprintfln("%s returned %v", step, status)
	os.exit(1)
}

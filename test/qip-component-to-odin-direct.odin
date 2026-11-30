package main

import "core:fmt"
import "core:os"
import component "generated:component"

main :: proc() {
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, _ := component.workspace_init(memory, dirty_pages)
	input := "direct"
	copy(workspace.memory[component.INPUT_OFFSET:], input)
	instance: component.Instance
	if component.init(&instance, &workspace, u32(len(input))) != .Ok do os.exit(1)
	offset, size, status := component.render(&instance, u32(len(input)))
	if status != .Ok {
		fmt.eprintln("render returned", status)
		os.exit(1)
	}
	if output := string(workspace.memory[offset:][:size]); output != "didire" {
		fmt.eprintfln("expected %q, got %q", "didire", output)
		os.exit(1)
	}
}

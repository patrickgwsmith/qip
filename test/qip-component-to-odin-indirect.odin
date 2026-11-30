package main

import "core:fmt"
import "core:os"
import component "generated:component"

expect :: proc(instance: ^component.Instance, workspace: ^component.Workspace, input: u8, expected: component.Status) {
	workspace.memory[component.INPUT_OFFSET] = input
	offset, size, status := component.render(instance, 1)
	if status != expected {
		fmt.eprintfln("input %c: expected %v, got %v", input, expected, status)
		os.exit(1)
	}
	if expected == .Ok && string(workspace.memory[offset:][:size]) != "ok" {
		fmt.eprintfln("input %c: wrong output", input)
		os.exit(1)
	}
}

main :: proc() {
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, _ := component.workspace_init(memory, dirty_pages)
	instance: component.Instance
	if component.init(&instance, &workspace, 1) != .Ok do os.exit(1)

	expect(&instance, &workspace, 'v', .Ok)
	expect(&instance, &workspace, 'n', .Trap_Indirect_Null)
	expect(&instance, &workspace, 'v', .Ok)
	expect(&instance, &workspace, 'o', .Trap_Table_Out_Of_Bounds)
	expect(&instance, &workspace, 'v', .Ok)
	expect(&instance, &workspace, 't', .Trap_Indirect_Type)
	expect(&instance, &workspace, 'v', .Ok)
	expect(&instance, &workspace, 'r', .Trap_Call_Depth)
	expect(&instance, &workspace, 'v', .Ok)
}

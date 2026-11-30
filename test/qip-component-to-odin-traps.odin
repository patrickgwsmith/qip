package main

import "core:fmt"
import "core:os"
import component "generated:component"

// Runs both trap fixtures: the build passes EXPECTED_TRAP as a define.
EXPECTED_TRAP :: #config(EXPECTED_TRAP, "unreachable")

main :: proc() {
	memory := make([]u8, component.MEMORY_SIZE)
	dirty_pages := make([]u64, component.required_dirty_words(len(memory)))
	workspace, _ := component.workspace_init(memory, dirty_pages)
	instance: component.Instance
	if component.init(&instance, &workspace, 0) != .Ok do os.exit(1)
	expected := component.Status.Trap_Unreachable
	if EXPECTED_TRAP == "invalid_conversion" do expected = .Trap_Invalid_Conversion
	if _, _, status := component.render(&instance, 0); status != expected {
		fmt.eprintln("expected", expected, "got", status)
		os.exit(1)
	}
}

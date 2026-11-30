package main

import "core:fmt"
import "core:os"
import first "generated:first"
import second "generated:second"

// Two translated components share one workspace. Initializing the second
// invalidates instances of the first.
main :: proc() {
	memory := make([]u8, max(first.MEMORY_SIZE, second.MEMORY_SIZE))
	dirty_pages := make([]u64, first.required_dirty_words(len(memory)))
	workspace, status := first.workspace_init(memory, dirty_pages)
	if status != .Ok do fail("workspace_init")

	input := "  Odin  "
	copy(workspace.memory[first.INPUT_OFFSET:], input)
	a: first.Instance
	b: second.Instance
	if first.init(&a, &workspace, u32(len(input))) != .Ok do fail("first init")
	offset, size, s := first.render(&a, u32(len(input)))
	if s != .Ok do fail("first render")

	if size > second.INPUT_CAPACITY do fail("intermediate too large")
	copy(workspace.memory[second.INPUT_OFFSET:][:size], workspace.memory[offset:][:size])
	if second.init(&b, &workspace, size) != .Ok do fail("second init")
	s2: second.Status
	offset, size, s2 = second.render(&b, size)
	if s2 != .Ok do fail("second render")

	if _, _, stale := first.render(&a, u32(len(input))); stale != .Stale_Instance {
		fail("first instance not stale")
	}
	output := string(workspace.memory[offset:][:size])
	if output != "Hello,   Odin" {
		fmt.eprintfln("expected %q, got %q", "Hello,   Odin", output)
		os.exit(1)
	}
}

fail :: proc(step: string) -> ! {
	fmt.eprintln(step)
	os.exit(1)
}

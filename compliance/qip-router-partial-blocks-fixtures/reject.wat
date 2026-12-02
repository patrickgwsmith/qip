;; Rejects every input without trapping.
(module
  (memory (export "memory") 1 1)
  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_utf8_cap") (result i32) i32.const 4096)
  (func (export "output_utf8_cap") (result i32) i32.const 4097)
  (func (export "failure_modes_per_input_offset") (result i32) i32.const 1)
  (func (export "render") (param $size i32) (result i64)
    i64.const 0x8000000000000000))

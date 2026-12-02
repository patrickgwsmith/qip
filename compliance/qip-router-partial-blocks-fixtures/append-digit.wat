;; Appends one ASCII digit to its UTF-8 input: the `digit` uniform modulo 10,
;; which defaults to 0. Steps that each append a different digit show the
;; order they ran in and the uniforms they received.
(module
  (memory (export "memory") 1 1)
  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_utf8_cap") (result i32) i32.const 4096)
  (func (export "output_utf8_cap") (result i32) i32.const 4097)
  (global $digit (mut i32) (i32.const 0))
  (func (export "uniform_set_digit") (param $value i32) (result i32)
    (global.set $digit (i32.rem_u (local.get $value) (i32.const 10)))
    global.get $digit)
  (func (export "render") (param $size i32) (result i64)
    (i32.store8 (local.get $size) (i32.add (i32.const 48) (global.get $digit)))
    (i64.extend_i32_u (i32.add (local.get $size) (i32.const 1)))))

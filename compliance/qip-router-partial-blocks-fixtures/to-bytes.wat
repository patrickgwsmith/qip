;; Returns its input bytes unchanged. Declares no content types.
(module
  (memory (export "memory") 1 1)
  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_bytes_cap") (result i32) i32.const 4096)
  (func (export "output_bytes_cap") (result i32) i32.const 4097)
  ;; The output is the input, in place: pointer 0, the same size.
  (func (export "render") (param $size i32) (result i64)
    (i64.extend_i32_u (local.get $size))))

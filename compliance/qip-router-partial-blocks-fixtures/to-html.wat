;; Returns its UTF-8 input unchanged and declares the output as text/html.
(module
  (memory (export "memory") 1 1)
  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_utf8_cap") (result i32) i32.const 4096)
  (func (export "output_utf8_cap") (result i32) i32.const 4097)
  (data (i32.const 8192) "text/html")
  (func (export "output_content_type_ptr") (result i32) i32.const 8192)
  (func (export "output_content_type_size") (result i32) i32.const 9)
  ;; The output is the input, in place: pointer 0, the same size.
  (func (export "render") (param $size i32) (result i64)
    (i64.extend_i32_u (local.get $size))))

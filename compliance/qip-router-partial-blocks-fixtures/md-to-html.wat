;; A stand-in content recipe: takes text/markdown, declares text/html, and
;; appends "!" so its output can be told apart from the source file.
(module
  (memory (export "memory") 1 1)
  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_utf8_cap") (result i32) i32.const 4096)
  (func (export "output_utf8_cap") (result i32) i32.const 4097)
  (data (i32.const 8192) "text/markdown")
  (data (i32.const 8224) "text/html")
  (func (export "input_content_type_ptr") (result i32) i32.const 8192)
  (func (export "input_content_type_size") (result i32) i32.const 13)
  (func (export "output_content_type_ptr") (result i32) i32.const 8224)
  (func (export "output_content_type_size") (result i32) i32.const 9)
  (func (export "render") (param $size i32) (result i64)
    (i32.store8 (local.get $size) (i32.const 33))
    (i64.extend_i32_u (i32.add (local.get $size) (i32.const 1)))))

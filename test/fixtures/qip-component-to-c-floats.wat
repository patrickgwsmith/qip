;; Exercises the float operations and uniform setters that
;; qip-component-to-c translates: nearest, min and max for f32 and f64, plus
;; an f32 setter, an i64 setter whose export name has a `__` suffix, and an
;; i32 setter that returns nothing.
;; Input is little-endian f32 values; each one produces 32 output bytes.
(module
  (memory (export "memory") 1 1)
  (global $scale (mut f32) (f32.const 1))
  (global $bias (mut i64) (i64.const 0))
  (global $shift (mut i32) (i32.const 0))

  (func (export "input_ptr") (result i32) i32.const 0)
  (func (export "input_bytes_cap") (result i32) i32.const 256)
  (func (export "output_bytes_cap") (result i32) i32.const 2048)

  ;; Clamp to [0, 8].
  (func (export "uniform_set_scale") (param $value f32) (result f32)
    (global.set $scale
      (f32.max (f32.const 0) (f32.min (f32.const 8) (local.get $value))))
    global.get $scale)

  (func (export "uniform_set_bias__0x10") (param $value i64) (result i64)
    (global.set $bias (local.get $value))
    global.get $bias)

  (func (export "uniform_set_shift") (param $value i32)
    (global.set $shift (local.get $value)))

  (func (export "render") (param $size i32) (result i64)
    (local $i i32) (local $o i32) (local $x f32) (local $d f64)
    (local.set $o (i32.const 1024))
    (block $done
      (loop $next
        (br_if $done (i32.gt_u (i32.add (local.get $i) (i32.const 4)) (local.get $size)))
        (local.set $x (f32.load (local.get $i)))
        (local.set $d (f64.promote_f32 (local.get $x)))
        (f32.store offset=0 (local.get $o)
          (f32.nearest (f32.mul (local.get $x) (global.get $scale))))
        (f32.store offset=4 (local.get $o) (f32.min (local.get $x) (f32.const -0)))
        (f32.store offset=8 (local.get $o) (f32.max (local.get $x) (f32.const 0)))
        (f32.store offset=12 (local.get $o) (f32.min (f32.const 0) (local.get $x)))
        (f64.store offset=16 (local.get $o)
          (f64.add
            (f64.nearest (f64.mul (local.get $d) (f64.promote_f32 (global.get $scale))))
            (f64.add
              (f64.convert_i64_s (global.get $bias))
              (f64.convert_i32_u (global.get $shift)))))
        (f64.store offset=24 (local.get $o)
          (f64.max (f64.const -1) (f64.min (local.get $d) (f64.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 4)))
        (local.set $o (i32.add (local.get $o) (i32.const 32)))
        (br $next)))
    (i64.or
      (i64.shl (i64.const 1024) (i64.const 32))
      (i64.extend_i32_u (i32.sub (local.get $o) (i32.const 1024))))))

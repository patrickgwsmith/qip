import QipWasm.Content

/-!
# Real QIP Component Examples in Lean AST

Direct AST translations of QIP Content components from this repository:
- `identityModule` (`bytes/identity.wat`)
- `helloModule` (`text/hello.wat`)
- `helloNaiveModule` (`text/hello-naive.wat`)
- `luhnModule` (`text/luhn.wat`)
- `xorMaskModule` (small Content transform demonstrating `uniform_set_*` + reset)
- `constantGeneratorModule` (inputless generator with active data + content-type)
-/

namespace QipWasm.Examples

/-- Exact AST translation of `bytes/identity.wat` (1024-page / 64 MiB fixed memory). -/
def identityModule : Module :=
  { memory := some { pages := 1024, maxPages := some 1024 }
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.i32Const 0#32] },
      { name := "input_bytes_cap", results := [.i32], body := [.i32Const 67108864#32] },
      { name := "output_bytes_cap", results := [.i32], body := [.i32Const 67108864#32] },
      { name := "render", params := [.i32], results := [.i64], body := [
          .localGet 0,
          .i64ExtendI32U
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_bytes_cap", kind := .func 1 },
      { name := "output_bytes_cap", kind := .func 2 },
      { name := "render", kind := .func 3 }
    ] }

/-- Exact AST translation of `text/hello.wat` (writes `"Hello, World"` via `i64.store` + `i32.store`). -/
def helloModule : Module :=
  { memory := some { pages := 3, maxPages := some 3 }
    globals := #[
      { valType := .i32, mutable := false, init := .i32 0x10000#32 }, -- 0: input_ptr
      { valType := .i32, mutable := false, init := .i32 0xfff9#32 },  -- 1: input_utf8_cap (0x10000 - 7)
      { valType := .i32, mutable := false, init := .i32 0x20000#32 }, -- 2: output_ptr
      { valType := .i32, mutable := false, init := .i32 0x10000#32 }  -- 3: output_utf8_cap
    ]
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.globalGet 0] },
      { name := "input_utf8_cap", results := [.i32], body := [.globalGet 1] },
      { name := "output_utf8_cap", results := [.i32], body := [.globalGet 3] },
      -- 3: $render_size(input_size: i32) -> i32; locals: 1 = $i, 2 = $out_pos
      { name := "render_size", params := [.i32], results := [.i32], locals := [.i32, .i32], body := [
          -- "Hello, W" as little-endian i64
          .globalGet 2, .i64Const 0x57202c6f6c6c6548#64, .store .i64Store {},
          -- "orld" as little-endian i32 at output_ptr + 8
          .globalGet 2, .i32Const 8#32, .i32Bin .add, .i32Const 0x646c726f#32, .store .i32Store {},
          .i32Const 12#32, .localSet 2,
          -- if input_size > 0
          .localGet 0, .i32Const 0#32, .i32Rel .gt_u,
          .if_ BlockType.empty [
            .i32Const 0#32, .localSet 1,
            .i32Const 7#32, .localSet 2,
            .block BlockType.empty [
              .loop BlockType.empty [
                .localGet 1, .localGet 0, .i32Rel .ge_u, .brIf 1,
                .globalGet 2, .localGet 2, .i32Bin .add,
                .globalGet 0, .localGet 1, .i32Bin .add, .load .i32Load8_u {},
                .store .i32Store8 {},
                .localGet 1, .i32Const 1#32, .i32Bin .add, .localSet 1,
                .localGet 2, .i32Const 1#32, .i32Bin .add, .localSet 2,
                .br 0
              ]
            ]
          ] [],
          .localGet 2
        ] },
      -- 4: render(input_size: i32) -> i64
      { name := "render", params := [.i32], results := [.i64], body := [
          .globalGet 2, .i64ExtendI32U, .i64Const 32#64, .i64Bin .shl,
          .localGet 0, .call 3, .i64ExtendI32U,
          .i64Bin .or
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_utf8_cap", kind := .func 1 },
      { name := "output_utf8_cap", kind := .func 2 },
      { name := "render", kind := .func 4 }
    ] }

/-- Exact AST translation of `text/hello-naive.wat` (byte-by-byte `i32.store8` variant). -/
def helloNaiveModule : Module :=
  { memory := some { pages := 3, maxPages := some 3 }
    globals := #[
      { valType := .i32, mutable := false, init := .i32 0x10000#32 }, -- 0: input_ptr
      { valType := .i32, mutable := false, init := .i32 0xfff9#32 },  -- 1: input_utf8_cap (0x10000 - 7)
      { valType := .i32, mutable := false, init := .i32 0x20000#32 }, -- 2: output_ptr
      { valType := .i32, mutable := false, init := .i32 0x10000#32 }  -- 3: output_utf8_cap
    ]
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.globalGet 0] },
      { name := "input_utf8_cap", results := [.i32], body := [.globalGet 1] },
      { name := "output_utf8_cap", results := [.i32], body := [.globalGet 3] },
      -- 3: $render_size(input_size: i32) -> i32; locals: 1 = $i, 2 = $out_pos
      { name := "render_size", params := [.i32], results := [.i32], locals := [.i32, .i32], body := [
          -- "Hello, " byte-by-byte
          .globalGet 2, .i32Const 0#32, .i32Bin .add, .i32Const 72#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 1#32, .i32Bin .add, .i32Const 101#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 2#32, .i32Bin .add, .i32Const 108#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 3#32, .i32Bin .add, .i32Const 108#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 4#32, .i32Bin .add, .i32Const 111#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 5#32, .i32Bin .add, .i32Const 44#32, .store .i32Store8 {},
          .globalGet 2, .i32Const 6#32, .i32Bin .add, .i32Const 32#32, .store .i32Store8 {},
          .localGet 0, .i32Const 0#32, .i32Rel .gt_u,
          .if_ BlockType.empty
            [ .i32Const 0#32, .localSet 1,
              .i32Const 7#32, .localSet 2,
              .block BlockType.empty [
                .loop BlockType.empty [
                  .localGet 1, .localGet 0, .i32Rel .ge_u, .brIf 1,
                  .globalGet 2, .localGet 2, .i32Bin .add,
                  .globalGet 0, .localGet 1, .i32Bin .add, .load .i32Load8_u {},
                  .store .i32Store8 {},
                  .localGet 1, .i32Const 1#32, .i32Bin .add, .localSet 1,
                  .localGet 2, .i32Const 1#32, .i32Bin .add, .localSet 2,
                  .br 0
                ]
              ] ]
            [ .globalGet 2, .i32Const 7#32, .i32Bin .add, .i32Const 87#32, .store .i32Store8 {},
              .globalGet 2, .i32Const 8#32, .i32Bin .add, .i32Const 111#32, .store .i32Store8 {},
              .globalGet 2, .i32Const 9#32, .i32Bin .add, .i32Const 114#32, .store .i32Store8 {},
              .globalGet 2, .i32Const 10#32, .i32Bin .add, .i32Const 108#32, .store .i32Store8 {},
              .globalGet 2, .i32Const 11#32, .i32Bin .add, .i32Const 100#32, .store .i32Store8 {},
              .i32Const 12#32, .localSet 2 ],
          .localGet 2
        ] },
      -- 4: render(input_size: i32) -> i64
      { name := "render", params := [.i32], results := [.i64], body := [
          .globalGet 2, .i64ExtendI32U, .i64Const 32#64, .i64Bin .shl,
          .localGet 0, .call 3, .i64ExtendI32U,
          .i64Bin .or
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_utf8_cap", kind := .func 1 },
      { name := "output_utf8_cap", kind := .func 2 },
      { name := "render", kind := .func 4 }
    ] }

/-- Exact AST translation of `text/luhn.wat` (fallible Content component with offset failure detail). -/
def luhnModule : Module :=
  { memory := some { pages := 3, maxPages := some 3 }
    globals := #[
      { valType := .i32, mutable := false, init := .i32 0x10000#32 },              -- 0: $input_ptr
      { valType := .i32, mutable := false, init := .i32 0x10000#32 },              -- 1: $input_utf8_cap
      { valType := .i32, mutable := false, init := .i32 0x20000#32 },              -- 2: $output_ptr
      { valType := .i32, mutable := false, init := .i32 0x10000#32 },              -- 3: $output_utf8_cap
      { valType := .i32, mutable := true,  init := .i32 (BitVec.ofInt 32 (-1)) }   -- 4: $failure_offset
    ]
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.globalGet 0] },
      { name := "input_utf8_cap", results := [.i32], body := [.globalGet 1] },
      { name := "output_utf8_cap", results := [.i32], body := [.globalGet 3] },
      { name := "failure_modes_per_input_offset", results := [.i32], body := [.i32Const 1#32] },
      -- 4: $reject(offset: i32) -> i32
      { name := "reject", params := [.i32], results := [.i32], body := [
          .localGet 0, .globalSet 4,
          .i32Const 0#32
        ] },
      -- 5: $is_trim_whitespace(c: i32) -> i32
      { name := "is_trim_whitespace", params := [.i32], results := [.i32], body := [
          .localGet 0, .i32Const 32#32, .i32Rel .eq,
          .localGet 0, .i32Const 9#32,  .i32Rel .eq,
          .localGet 0, .i32Const 10#32, .i32Rel .eq,
          .localGet 0, .i32Const 12#32, .i32Rel .eq,
          .localGet 0, .i32Const 13#32, .i32Rel .eq,
          .i32Bin .or, .i32Bin .or, .i32Bin .or, .i32Bin .or
        ] },
      -- 6: render(input_size: i32) -> i64
      -- Locals:
      --   0: $input_size, 1: $start, 2: $end, 3: $i, 4: $out_i,
      --   5: $c, 6: $digit, 7: $doubled, 8: $sum_even_len, 9: $sum_odd_len
      { name := "render", params := [.i32], results := [.i64],
        locals := List.replicate 9 .i32, body := [
          -- if input_size > input_utf8_cap then unreachable
          .localGet 0, .globalGet 1, .i32Rel .gt_u,
          .if_ BlockType.empty [.unreachable] [],
          -- failure_offset = -1
          .i32Const (BitVec.ofInt 32 (-1)), .globalSet 4,
          -- block $finish
          .block BlockType.empty [
            -- if input_size == 0
            .localGet 0, .i32Eqz,
            .if_ BlockType.empty [
              .i32Const 0#32, .call 4, .localSet 4,
              .br 1
            ] [],
            -- trim leading whitespace
            .block BlockType.empty [
              .loop BlockType.empty [
                .localGet 1, .localGet 0, .i32Rel .ge_u, .brIf 1,
                .globalGet 0, .localGet 1, .i32Bin .add, .load .i32Load8_u {}, .localSet 5,
                .localGet 5, .call 5, .i32Eqz, .brIf 1,
                .localGet 1, .i32Const 1#32, .i32Bin .add, .localSet 1,
                .br 0
              ]
            ],
            -- trim trailing whitespace
            .localGet 0, .localSet 2,
            .block BlockType.empty [
              .loop BlockType.empty [
                .localGet 2, .localGet 1, .i32Rel .le_u, .brIf 1,
                .globalGet 0, .localGet 2, .i32Const 1#32, .i32Bin .sub, .i32Bin .add,
                .load .i32Load8_u {}, .localSet 5,
                .localGet 5, .call 5, .i32Eqz, .brIf 1,
                .localGet 2, .i32Const 1#32, .i32Bin .sub, .localSet 2,
                .br 0
              ]
            ],
            -- if start >= end then reject(input_size)
            .localGet 1, .localGet 2, .i32Rel .ge_u,
            .if_ BlockType.empty [
              .localGet 0, .call 4, .localSet 4,
              .br 1
            ] [],
            -- normalize and accumulate Luhn sums
            .localGet 1, .localSet 3,
            .block BlockType.empty [
              .loop BlockType.empty [
                .localGet 3, .localGet 2, .i32Rel .ge_u, .brIf 1,
                .globalGet 0, .localGet 3, .i32Bin .add, .load .i32Load8_u {}, .localSet 5,
                -- if c != ' ' && c != '-'
                .localGet 5, .i32Const 32#32, .i32Rel .ne,
                .localGet 5, .i32Const 45#32, .i32Rel .ne,
                .i32Bin .and,
                .if_ BlockType.empty [
                  .localGet 5, .i32Const 48#32, .i32Bin .sub, .localSet 6,
                  -- if digit >= 10 then reject(i); br $finish (depth 4: if -> if -> loop -> block -> $finish)
                  .localGet 6, .i32Const 10#32, .i32Rel .ge_u,
                  .if_ BlockType.empty [
                    .localGet 3, .call 4, .localSet 4,
                    .br 4
                  ] [],
                  -- store normalized digit
                  .globalGet 2, .localGet 4, .i32Bin .add, .localGet 5, .store .i32Store8 {},
                  -- doubled = (digit << 1) - (digit > 4) * 9
                  .localGet 6, .i32Const 1#32, .i32Bin .shl,
                  .localGet 6, .i32Const 4#32, .i32Rel .gt_u, .i32Const 9#32, .i32Bin .mul,
                  .i32Bin .sub, .localSet 7,
                  -- if (out_i & 1) != 0
                  .localGet 4, .i32Const 1#32, .i32Bin .and,
                  .if_ BlockType.empty
                    [ .localGet 8, .localGet 6, .i32Bin .add, .localSet 8,
                      .localGet 9, .localGet 7, .i32Bin .add, .localSet 9 ]
                    [ .localGet 8, .localGet 7, .i32Bin .add, .localSet 8,
                      .localGet 9, .localGet 6, .i32Bin .add, .localSet 9 ],
                  .localGet 4, .i32Const 1#32, .i32Bin .add, .localSet 4
                ] [],
                .localGet 3, .i32Const 1#32, .i32Bin .add, .localSet 3,
                .br 0
              ]
            ],
            -- if out_i < 2 then reject(input_size)
            .localGet 4, .i32Const 2#32, .i32Rel .lt_u,
            .if_ BlockType.empty [
              .localGet 0, .call 4, .localSet 4,
              .br 1
            ] [],
            -- if select(sum_odd_len, sum_even_len, out_i & 1) % 10 != 0 then reject(input_size)
            .localGet 9, .localGet 8, .localGet 4, .i32Const 1#32, .i32Bin .and, .select,
            .i32Const 10#32, .i32Bin .rem_u,
            .if_ BlockType.empty [
              .localGet 0, .call 4, .localSet 4,
              .br 1
            ] []
          ],
          -- output capacity guard
          .localGet 4, .globalGet 3, .i32Rel .gt_u,
          .if_ BlockType.empty [.unreachable] [],
          -- return packed i64
          .globalGet 4, .i32Const 0#32, .i32Rel .ge_s,
          .if_ (BlockType.val .i64)
            [ .i64Const (BitVec.ofInt 64 (-9223372036854775808)),
              .globalGet 4, .i64ExtendI32U, .i64Bin .or ]
            [ .globalGet 2, .i64ExtendI32U, .i64Const 32#64, .i64Bin .shl,
              .localGet 4, .i64ExtendI32U, .i64Bin .or ]
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_utf8_cap", kind := .func 1 },
      { name := "output_utf8_cap", kind := .func 2 },
      { name := "failure_modes_per_input_offset", kind := .func 3 },
      { name := "render", kind := .func 6 }
    ] }

/--
Small QIP Content transform that XORs each input byte with a uniform `mask`
(default `0x20`, clamped to `0..255`) and resets `mask` to `0x20` before returning.
-/
def xorMaskModule : Module :=
  { memory := some { pages := 2, maxPages := some 2 }
    globals := #[
      { valType := .i32, mutable := true, init := .i32 0x20#32 } -- 0: mask
    ]
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.i32Const 0#32] },
      { name := "input_bytes_cap", results := [.i32], body := [.i32Const 0x10000#32] },
      { name := "output_bytes_cap", results := [.i32], body := [.i32Const 0x10000#32] },
      -- 3: uniform_set_mask__0xff(v: i32) -> i32
      { name := "uniform_set_mask__0xff", params := [.i32], results := [.i32], body := [
          .localGet 0, .i32Const 0xff#32, .i32Bin .and,
          .localTee 0, .globalSet 0, .localGet 0
        ] },
      -- 4: render(input_size: i32) -> i64; local 1 = i
      { name := "render", params := [.i32], results := [.i64], locals := [.i32], body := [
          .localGet 0, .i32Const 0x10000#32, .i32Rel .gt_u,
          .if_ BlockType.empty [.unreachable] [],
          .block BlockType.empty [
            .loop BlockType.empty [
              .localGet 1, .localGet 0, .i32Rel .ge_u, .brIf 1,
              .i32Const 0x10000#32, .localGet 1, .i32Bin .add,
              .localGet 1, .load .i32Load8_u {}, .globalGet 0, .i32Bin .xor,
              .store .i32Store8 {},
              .localGet 1, .i32Const 1#32, .i32Bin .add, .localSet 1,
              .br 0
            ]
          ],
          -- Reset uniform to authored default before normal return (`docs/uniforms.md`)
          .i32Const 0x20#32, .globalSet 0,
          .i64Const (0x10000#64 <<< 32), .localGet 0, .i64ExtendI32U, .i64Bin .or
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_bytes_cap", kind := .func 1 },
      { name := "output_bytes_cap", kind := .func 2 },
      { name := "uniform_set_mask__0xff", kind := .func 3 },
      { name := "render", kind := .func 4 }
    ] }

/-- Inputless QIP Content generator using active data segments and static output MIME metadata. -/
def constantGeneratorModule : Module :=
  let payload := "qip-lean-ok".toUTF8
  let mime := "text/plain".toUTF8
  { memory := some { pages := 1, maxPages := some 1 }
    data := [
      { offset := 0, bytes := mime },
      { offset := 64, bytes := payload }
    ]
    funcs := #[
      { name := "output_utf8_cap", results := [.i32], body := [.i32Const 64#32] },
      { name := "output_content_type_ptr", results := [.i32], body := [.i32Const 0#32] },
      { name := "output_content_type_size", results := [.i32],
        body := [.i32Const (BitVec.ofNat 32 mime.size)] },
      { name := "render", params := [.i32], results := [.i64], body := [
          .localGet 0, .i32Const 0#32, .i32Rel .ne,
          .if_ BlockType.empty [.unreachable] [],
          .i64Const (Content.encodeRenderSuccess 64 payload.size)
        ] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "output_utf8_cap", kind := .func 0 },
      { name := "output_content_type_ptr", kind := .func 1 },
      { name := "output_content_type_size", kind := .func 2 },
      { name := "render", kind := .func 3 }
    ] }

end QipWasm.Examples

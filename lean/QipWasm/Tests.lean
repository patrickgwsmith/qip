import QipWasm.Decode
import QipWasm.Examples
import QipWasm.Proofs

/-!
# Compile-Time Verified Test Suite

Uses `#guard` assertions checked during `lake build` to test numeric ops,
memory operations, structured control flow, fuel exhaustion, QIP Content
components (`bytes/identity.wat`, `text/hello.wat`, `text/hello-naive.wat`,
`text/luhn.wat`, uniforms, generators), and strict-profile rejections.
-/

namespace QipWasm.Tests

local instance [BEq ε] [BEq α] : BEq (Except ε α) where
  beq
    | .ok a, .ok b => a == b
    | .error a, .error b => a == b
    | _, _ => false

private def runFunc (m : Module) (name : String) (args : List Val) (fuel : Nat := 1000) :
    Option (Except Trap (List Val)) :=
  match Instance.instantiate m with
  | .error _ => none
  | .ok inst =>
    match Eval.callExport inst fuel name args with
    | .ok (.ok vals _ _) => some (.ok vals)
    | .ok (.trapped t _) => some (.error t)
    | _ => none

private def contentBytes (m : Module) (input : String) (fuel : Nat := 20000)
    (uniforms : List (String × Val) := []) : Option String :=
  match Content.runContent m fuel input.toUTF8 uniforms with
  | .accepted out _ _ => String.fromUTF8? out
  | _ => none

private def contentRejected (m : Module) (input : String) (fuel : Nat := 20000) :
    Option FailureDetail :=
  match Content.runContent m fuel input.toUTF8 with
  | .rejected detail _ _ => some detail
  | _ => none

/-! ### Numeric Operations (`i32` and `i64`) -/

#guard Numeric.clz 0#32 == 32#32
#guard Numeric.clz 1#32 == 31#32
#guard Numeric.clz 0x80000000#32 == 0#32
#guard Numeric.ctz 0#32 == 32#32
#guard Numeric.ctz 0x80000000#32 == 31#32
#guard Numeric.ctz 0x18#32 == 3#32
#guard Numeric.popcnt 0#32 == 0#32
#guard Numeric.popcnt 0xffffffff#32 == 32#32
#guard Numeric.popcnt 0xa5a5#32 == 8#32

#guard Numeric.clz 0#64 == 64#64
#guard Numeric.ctz 0#64 == 64#64
#guard Numeric.popcnt 0xffffffffffffffff#64 == 64#64

-- Signed division & remainder truncation toward zero
#guard Numeric.divS (BitVec.ofInt 32 (-7)) (BitVec.ofInt 32 2) == .ok (BitVec.ofInt 32 (-3))
#guard Numeric.divS (BitVec.ofInt 32 7) (BitVec.ofInt 32 (-2)) == .ok (BitVec.ofInt 32 (-3))
#guard Numeric.divS (BitVec.ofInt 32 (-7)) (BitVec.ofInt 32 (-2)) == .ok (BitVec.ofInt 32 3)
#guard Numeric.remS (BitVec.ofInt 32 (-7)) (BitVec.ofInt 32 2) == .ok (BitVec.ofInt 32 (-1))
#guard Numeric.remS (BitVec.ofInt 32 7) (BitVec.ofInt 32 (-2)) == .ok (BitVec.ofInt 32 1)
#guard Numeric.remS (BitVec.ofInt 32 (-7)) (BitVec.ofInt 32 (-2)) == .ok (BitVec.ofInt 32 (-1))
#guard Numeric.divS 5#32 0#32 == .error .divideByZero
#guard Numeric.divU 5#32 0#32 == .error .divideByZero
#guard Numeric.remS 5#32 0#32 == .error .divideByZero
#guard Numeric.remU 5#32 0#32 == .error .divideByZero
#guard Numeric.divS (BitVec.intMin 32) (BitVec.allOnes 32) == .error .integerOverflow
#guard Numeric.remS (BitVec.intMin 32) (BitVec.allOnes 32) == .ok 0#32
#guard Numeric.divS (BitVec.intMin 64) (BitVec.allOnes 64) == .error .integerOverflow
#guard Numeric.remS (BitVec.intMin 64) (BitVec.allOnes 64) == .ok 0#64

-- Shift and rotate amounts wrap modulo bit width
#guard Numeric.evalIBin .shl 1#32 33#32 == .ok 2#32
#guard Numeric.evalIBin .shr_u 0x80000000#32 33#32 == .ok 0x40000000#32
#guard Numeric.evalIBin .shr_s 0x80000000#32 1#32 == .ok 0xc0000000#32
#guard Numeric.evalIBin .rotl 0x80000001#32 1#32 == .ok 0x00000003#32
#guard Numeric.evalIBin .rotr 0x00000003#32 1#32 == .ok 0x80000001#32

-- Sign extension instructions
#guard Numeric.evalI32Un .extend8_s 0x00000080#32 == 0xffffff80#32
#guard Numeric.evalI32Un .extend16_s 0x00008001#32 == 0xffff8001#32
#guard Numeric.evalI64Un .extend32_s 0x0000000080000000#64 == 0xffffffff80000000#64

/-! ### Memory Operations & Bounds Checking -/

private def memTestModule : Module :=
  { memory := some { pages := 1, maxPages := some 1 }
    funcs := #[
      -- 0: store i32 0x12345678 at 16, read back signed/unsigned bytes & halfwords
      { name := "le_roundtrip", results := [.i32], body := [
          .i32Const 16#32, .i32Const 0x12345680#32, .store .i32Store {},
          .i32Const 16#32, .load .i32Load8_s {}
        ] },
      -- 1: effective address overflow (0xffffffff + offset 1) must trap, NOT wrap to 0
      { name := "ea_overflow", results := [.i32], body := [
          .i32Const 0xffffffff#32, .load .i32Load8_u { offset := 1 }
        ] },
      -- 2: memory.fill + overlapping memory.copy
      { name := "bulk_ops", results := [.i32], body := [
          -- write "ABCD" at 0..4
          .i32Const 0#32, .i32Const 0x44434241#32, .store .i32Store {},
          -- copy 4 bytes from 0 -> 2 (overlapping forward!): memory[0..6] = "ABABCD"
          .i32Const 2#32, .i32Const 0#32, .i32Const 4#32, .memoryCopy,
          -- load 4 bytes at 2 -> "ABCD" = 0x44434241
          .i32Const 2#32, .load .i32Load {}
        ] },
      -- 3: memory.fill and memory.size
      { name := "fill_and_size", results := [.i32], body := [
          .i32Const 100#32, .i32Const 0xab#32, .i32Const 4#32, .memoryFill,
          .i32Const 100#32, .load .i32Load {},
          .memorySize, .i32Bin .add
        ] }
    ]
    exports := [
      { name := "le_roundtrip", kind := .func 0 },
      { name := "ea_overflow", kind := .func 1 },
      { name := "bulk_ops", kind := .func 2 },
      { name := "fill_and_size", kind := .func 3 }
    ] }

#guard runFunc memTestModule "le_roundtrip" [] == some (.ok [.i32 0xffffff80#32])
#guard runFunc memTestModule "ea_overflow" [] == some (.error .outOfBoundsMemory)
#guard runFunc memTestModule "bulk_ops" [] == some (.ok [.i32 0x44434241#32])
#guard runFunc memTestModule "fill_and_size" [] == some (.ok [.i32 (0xabababab#32 + 1#32)])

/-! ### Structured Control Flow (`br_table`, multi-value blocks, `loop`, fuel) -/

private def controlTestModule : Module :=
  { funcs := #[
      -- 0: br_table dispatch
      { name := "dispatch", params := [.i32], results := [.i32], body := [
          .block (BlockType.val .i32) [
            .block BlockType.empty [
              .block BlockType.empty [
                .localGet 0,
                .brTable [0, 1] 1
              ],
              .i32Const 100#32, .br 1
            ],
            .i32Const 200#32
          ]
        ] },
      -- 1: infinite loop (`loop { br 0 }`) to test fuel exhaustion
      { name := "spin", body := [.loop BlockType.empty [.br 0]] },
      -- 2: sum 1..n using loop with block parameter
      { name := "sum", params := [.i32], results := [.i32], locals := [.i32], body := [
          .block BlockType.empty [
            .loop BlockType.empty [
              .localGet 0, .i32Eqz, .brIf 1,
              .localGet 1, .localGet 0, .i32Bin .add, .localSet 1,
              .localGet 0, .i32Const 1#32, .i32Bin .sub, .localSet 0,
              .br 0
            ]
          ],
          .localGet 1
        ] }
    ]
    exports := [
      { name := "dispatch", kind := .func 0 },
      { name := "spin", kind := .func 1 },
      { name := "sum", kind := .func 2 }
    ] }

#guard runFunc controlTestModule "dispatch" [.i32 0#32] == some (.ok [.i32 100#32])
#guard runFunc controlTestModule "dispatch" [.i32 1#32] == some (.ok [.i32 200#32])
#guard runFunc controlTestModule "dispatch" [.i32 99#32] == some (.ok [.i32 200#32])
#guard runFunc controlTestModule "sum" [.i32 10#32] == some (.ok [.i32 55#32])

-- Infinite loop exhausts fuel cleanly instead of hanging
#guard
  match Instance.instantiate controlTestModule with
  | .ok inst =>
    match Eval.callExport inst 25 "spin" [] with
    | .ok (.outOfFuel st) => st.steps == 25
    | _ => false
  | .error _ => false

/-! ### QIP Content Components (`identity`, `hello`, `hello-naive`, `luhn`, uniforms, generator) -/

-- `bytes/identity.wat`
#guard contentBytes Examples.identityModule "" 50 == some ""
#guard contentBytes Examples.identityModule "QIP in Lean 4" 50 == some "QIP in Lean 4"

-- `text/hello.wat` and `text/hello-naive.wat`
#guard contentBytes Examples.helloModule "" 200 == some "Hello, World"
#guard contentBytes Examples.helloModule "Lean" 400 == some "Hello, Lean"
#guard contentBytes Examples.helloNaiveModule "" 200 == some "Hello, World"
#guard contentBytes Examples.helloNaiveModule "Lean" 400 == some "Hello, Lean"

-- `text/luhn.wat` (differential-checked against `./qip run text/luhn.wasm`)
#guard contentBytes Examples.luhnModule "79927398713" == some "79927398713"
#guard contentBytes Examples.luhnModule "  4532-0151-1283-0366\n" == some "4532015112830366"
#guard contentRejected Examples.luhnModule "" ==
  some { raw := 0, inputOffset := some 0, failureMode := some 0 }
#guard contentRejected Examples.luhnModule "79927398714" ==
  some { raw := 11, inputOffset := some 11, failureMode := some 0 }
#guard contentRejected Examples.luhnModule "799a" ==
  some { raw := 3, inputOffset := some 3, failureMode := some 0 }
#guard contentRejected Examples.luhnModule "   " ==
  some { raw := 3, inputOffset := some 3, failureMode := some 0 }

-- Uniforms + reset semantics (`xorMaskModule`)
#guard contentBytes Examples.xorMaskModule "ABC" 5000 == some "abc"
#guard contentBytes Examples.xorMaskModule "ABC" 5000 [("mask", .i32 0#32)] == some "ABC"
#guard
  match Content.init Examples.xorMaskModule with
  | .error _ => false
  | .ok ci =>
    match Content.setUniform ci 100 "mask" (.i32 0#32) with
    | .error _ => false
    | .ok (applied, ci1) =>
      match Content.render ci1 5000 "ABC".toUTF8 with
      | .accepted out1 ci2 _ =>
        -- Second render on same instance must use reset default mask (0x20)
        match Content.render ci2 5000 "ABC".toUTF8 with
        | .accepted out2 _ _ =>
          applied == .i32 0#32 &&
          String.fromUTF8? out1 == some "ABC" &&
          String.fromUTF8? out2 == some "abc"
        | _ => false
      | _ => false

-- Inputless generator + static MIME metadata (`constantGeneratorModule`)
#guard
  match Content.init Examples.constantGeneratorModule with
  | .ok ci =>
    ci.abi.input.isNone &&
    (ci.abi.outputContentType.bind String.fromUTF8?) == some "text/plain" &&
    match Content.render ci 100 ByteArray.empty with
    | .accepted out _ _ => String.fromUTF8? out == some "qip-lean-ok"
    | _ => false
  | .error _ => false

#guard
  match Content.runContent Examples.constantGeneratorModule 100 "extra".toUTF8 with
  | .contractError .unexpectedInputForGenerator => true
  | _ => false

/-! ### Strict-Profile & Contract Rejections -/

-- Exported global cannot satisfy a getter (`docs/component-contract.md`)
private def globalGetterModule : Module :=
  { memory := some { pages := 1, maxPages := some 1 }
    globals := #[{ valType := .i32, mutable := false, init := .i32 64#32 }]
    funcs := #[{ name := "render", params := [.i32], results := [.i64], body := [.i64Const 0#64] }]
    exports := [
      { name := "memory", kind := .memory },
      { name := "output_bytes_cap", kind := .global 0 },
      { name := "render", kind := .func 0 }
    ] }

#guard
  match Content.init globalGetterModule with
  | .error (.exportNotFunction "output_bytes_cap") => true
  | _ => false

-- Active data overlapping input buffer is rejected (`docs/hard-limits.md`)
private def overlappingDataModule : Module :=
  { memory := some { pages := 1, maxPages := some 1 }
    data := [{ offset := 10, bytes := "bad".toUTF8 }]
    funcs := #[
      { name := "input_ptr", results := [.i32], body := [.i32Const 0#32] },
      { name := "input_bytes_cap", results := [.i32], body := [.i32Const 32#32] },
      { name := "output_bytes_cap", results := [.i32], body := [.i32Const 32#32] },
      { name := "render", params := [.i32], results := [.i64], body := [.i64Const 0#64] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "input_ptr", kind := .func 0 },
      { name := "input_bytes_cap", kind := .func 1 },
      { name := "output_bytes_cap", kind := .func 2 },
      { name := "render", kind := .func 3 }
    ] }

#guard
  match Content.init overlappingDataModule with
  | .error .activeDataOverlapsInput => true
  | _ => false

-- Missing declared memory maximum is rejected (`docs/hard-limits.md`)
private def unboundedMemModule : Module :=
  { memory := some { pages := 1, maxPages := none }
    funcs := #[
      { name := "output_bytes_cap", results := [.i32], body := [.i32Const 32#32] },
      { name := "render", params := [.i32], results := [.i64], body := [.i64Const 0#64] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "output_bytes_cap", kind := .func 0 },
      { name := "render", kind := .func 1 }
    ] }

#guard
  match Content.init unboundedMemModule with
  | .error .missingMemoryMax => true
  | _ => false

/-! ### Binary `.wasm` Decoder (`QipWasm.Decode`) -/

private def hexDigit (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def hexBytesAux : List Char → Array UInt8 → ByteArray
  | [], acc => ByteArray.mk acc
  | c1 :: c2 :: rest, acc =>
    match hexDigit c1, hexDigit c2 with
    | some hi, some lo => hexBytesAux rest (acc.push (UInt8.ofNat (hi * 16 + lo)))
    | _, _ => hexBytesAux (c2 :: rest) acc
  | _ :: rest, acc => hexBytesAux rest acc

private def hexBytes (s : String) : ByteArray :=
  hexBytesAux (s.toList.filter (fun c => !c.isWhitespace)) #[]

private def stripFuncNames (m : Module) : Module :=
  { m with funcs := m.funcs.map (fun f => { f with name := "" }) }

-- LEB128 edge cases (`u32`, `s32`, `s64`)
#guard
  match Decode.readU32 (Decode.Cursor.ofByteArray (hexBytes "8080808008")) with
  | .ok (0x80000000, c) => c.remaining == 0
  | _ => false
#guard
  match Decode.readU32 (Decode.Cursor.ofByteArray (hexBytes "ffffffff0f")) with
  | .ok (0xffffffff, c) => c.remaining == 0
  | _ => false
#guard
  match Decode.readU32 (Decode.Cursor.ofByteArray (hexBytes "ffffffff10")) with
  | .error (.invalidLeb128 0) => true
  | _ => false
#guard
  match Decode.readS32 (Decode.Cursor.ofByteArray (hexBytes "7f")) with
  | .ok (v, c) => v == BitVec.allOnes 32 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS32 (Decode.Cursor.ofByteArray (hexBytes "8080808078")) with
  | .ok (v, c) => v == BitVec.intMin 32 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS32 (Decode.Cursor.ofByteArray (hexBytes "ffffffff07")) with
  | .ok (v, c) => v == 0x7fffffff#32 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS32 (Decode.Cursor.ofByteArray (hexBytes "ffffffff08")) with
  | .error (.invalidLeb128 0) => true
  | _ => false
#guard
  match Decode.readS32 (Decode.Cursor.ofByteArray (hexBytes "8080808070")) with
  | .error (.invalidLeb128 0) => true
  | _ => false
#guard
  match Decode.readS64 (Decode.Cursor.ofByteArray (hexBytes "8080808080808080807f")) with
  | .ok (v, c) => v == BitVec.intMin 64 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS64 (Decode.Cursor.ofByteArray (hexBytes "ffffffffffffffffff00")) with
  | .ok (v, c) => v == 0x7fffffffffffffff#64 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS64 (Decode.Cursor.ofByteArray (hexBytes "ffffffffffffffffff7f")) with
  | .ok (v, c) => v == BitVec.allOnes 64 && c.remaining == 0
  | _ => false
#guard
  match Decode.readS64 (Decode.Cursor.ofByteArray (hexBytes "80808080808080808001")) with
  | .error (.invalidLeb128 0) => true
  | _ => false

-- Exact binary bytes of `bytes/identity.wasm` (135 bytes)
private def identityWasmBytes : ByteArray := hexBytes "
  0061736d01000000010a026000017f60017f017e030504000000010506010180
  088008074405066d656d6f7279020009696e7075745f70747200000f696e7075
  745f62797465735f6361700001106f75747075745f62797465735f6361700002
  0672656e64657200030a1c04040041000b070041808080200b07004180808020
  0b05002000ad0b"

#guard
  match Decode.decode identityWasmBytes with
  | .ok m =>
    m == stripFuncNames Examples.identityModule &&
    contentBytes m "decoded wasm!" 50 == some "decoded wasm!"
  | .error _ => false

-- Exact binary bytes of `text/hello.wasm` (274 bytes, exercises 10-byte i64 LEB128, globals, if/block/loop)
private def helloWasmBytes : ByteArray := hexBytes "
  0061736d01000000010f036000017f60017f017f60017f017e03060500000001
  02050401010303061d047f00418080040b7f00418080040b7f00418080080b7f
  00418080040b074205066d656d6f7279020009696e7075745f70747200000e69
  6e7075745f757466385f63617000010f6f75747075745f757466385f63617000
  020672656e64657200040a850105040023000b040023010b040023030b650102
  7f230242c8cab1e3f68d8b90d700370300230241086a41efe4b1a30636020041
  0c2102200041004b0440410021014107210202400340200120004f0d01230220
  026a230020016a2d00003a0000200141016a2101200241016a21020c000b0b0b
  20020b0e002302ad42208620001003ad840b"

#guard
  match Decode.decode helloWasmBytes with
  | .ok m =>
    contentBytes m "" 200 == some "Hello, World" &&
    contentBytes m "Lean" 400 == some "Hello, Lean"
  | .error _ => false

-- Bulk memory (`memory.copy` + `memory.fill`), custom section, unused table section, DataCount + Data
private def bulkTableCustomWasm : ByteArray := hexBytes "
  0061736d01000000
  000503666f6f00
  0105016000017f
  03020100
  04050170010101
  050401010101
  07050101660000
  0c0101
  0a1c011a00
    4110 4100 4104 fc0a0000
    4114 4141 4102 fc0b00
    4110 280200
  0b
  0b0a010041000b0441424344"

#guard
  match Decode.decode bulkTableCustomWasm with
  | .ok m => runFunc m "f" [] == some (.ok [.i32 0x44434241#32])
  | .error _ => false

-- Typed select (`0x1c`), sign-extension (`i32.extend8_s`), `if`/`else`, multi-value block type index `0`
private def typedSelectAndBlocksWasm : ByteArray := hexBytes "
  0061736d01000000
  01060160017f017f
  03020100
  07050101660000
  0a1a011800
    2000
    0200
      047f 418001 c0 05 412a 0b
    0b
    4107 4101 1c017f
  0b"

#guard
  match Decode.decode typedSelectAndBlocksWasm with
  | .ok m =>
    runFunc m "f" [.i32 1#32] == some (.ok [.i32 0xffffff80#32]) &&
    runFunc m "f" [.i32 0#32] == some (.ok [.i32 42#32])
  | .error _ => false

-- Header, section ordering, and strict-profile rejections
#guard Decode.decode (hexBytes "0061736e01000000") == .error .invalidMagic
#guard Decode.decode (hexBytes "0061736d02000000") == .error (.unsupportedVersion 2)
#guard Decode.decode (hexBytes "006173") == .error (.unexpectedEof 3)

-- Duplicate memory section
#guard
  match Decode.decode (hexBytes "0061736d01000000 050401010101 050401010101") with
  | .error (.duplicateSection 5 _) => true
  | _ => false

-- Multiple memories
#guard
  match Decode.decode (hexBytes "0061736d01000000 050702010101010101") with
  | .error (.multipleMemories 2 _) => true
  | _ => false

-- Shared memory and memory64
#guard
  match Decode.decode (hexBytes "0061736d01000000 050401030101") with
  | .error (.unsupportedFeature "shared memory" _) => true
  | _ => false
#guard
  match Decode.decode (hexBytes "0061736d01000000 050401050101") with
  | .error (.unsupportedFeature "memory64" _) => true
  | _ => false

-- Start function
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 03020100 080100 0a040102000b") with
  | .error (.unsupportedFeature "start function" _) => true
  | _ => false

-- Imports
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 020701016101620000") with
  | .error (.unsupportedFeature "imports" _) => true
  | _ => false

-- memory.grow (`0x40`)
#guard
  match Decode.decode (hexBytes "0061736d01000000 0105016000017f 03020100 050401010101 0a08010600 4101 4000 0b") with
  | .error (.unsupportedFeature "memory.grow" _) => true
  | _ => false

-- call_indirect (`0x11`)
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 03020100 04050170010101 0a09010700 4100 110000 0b") with
  | .error (.unsupportedFeature "call_indirect" _) => true
  | _ => false

-- Float value type (`f32 = 0x7d`)
#guard
  match Decode.decode (hexBytes "0061736d01000000 0105016000017d") with
  | .error (.unsupportedValType 0x7d _) => true
  | _ => false

-- SIMD opcode (`0xfd`)
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 03020100 0a06010400 fd0c 0b") with
  | .error (.unsupportedFeature "SIMD instructions" _) => true
  | _ => false

-- Atomic opcode (`0xfe`)
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 03020100 0a06010400 fe10 0b") with
  | .error (.unsupportedFeature "atomic instructions" _) => true
  | _ => false

-- DataCount mismatch
#guard
  match Decode.decode (hexBytes "0061736d01000000 050401010101 0c0102") with
  | .error (.dataCountMismatch 2 0) => true
  | _ => false

-- Out-of-order sections (Memory before Type)
#guard
  match Decode.decode (hexBytes "0061736d01000000 050401010101 010401600000") with
  | .error (.sectionOutOfOrder 1 _) => true
  | _ => false

-- Duplicate export name
#guard
  match Decode.decode (hexBytes "0061736d01000000 010401600000 03020100 070902 01610000 01610000 0a040102000b") with
  | .error (.duplicateExportName "a" _) => true
  | _ => false

end QipWasm.Tests

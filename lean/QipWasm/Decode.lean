import QipWasm.Syntax

/-!
# Total WebAssembly Binary Decoder (QIP Integer-Only Strict Subset)

Decodes binary `.wasm` modules (`ByteArray`) directly into `QipWasm.Module`
for the integer-only QIP strict subset:

- Header validation (`\0asm`, version `1`).
- Exact Core 2.0 LEB128 decoding (`u32`, `s32`, `s64`, and `s33` block types).
- Canonical Core 2.0 section ordering (including `DataCount` section `12`
  before `Code` section `10`, and `Custom` sections `0` anywhere).
- Strict-profile feature gates: rejects imports, start functions, element
  segments, multiple memories, shared/64-bit memories, `memory.grow`, indirect
  calls, floats, reference types, SIMD, atomics, and passive data segments.
- Accepts and validates unused `Table` sections (such as the empty `funcref`
  table emitted by `clang`/`wasm-ld` in C-compiled QIP components like
  `image/bmp/bmp-double.wasm`), while rejecting all table/indirect-call
  instructions and table exports.
- Completely total: no `partial`, no `unsafe`, no `sorry`.
-/

namespace QipWasm

/-- Errors produced when decoding a binary `.wasm` module. -/
inductive DecodeError where
  | unexpectedEof (pos : Nat)
  | invalidMagic
  | unsupportedVersion (version : Nat)
  | invalidLeb128 (pos : Nat)
  | invalidUtf8 (pos : Nat)
  | invalidSectionId (id : UInt8) (pos : Nat)
  | sectionOutOfOrder (id : UInt8) (pos : Nat)
  | duplicateSection (id : UInt8) (pos : Nat)
  | trailingSectionBytes (id : UInt8) (remaining : Nat)
  | invalidFuncTypeTag (tag : UInt8) (pos : Nat)
  | unsupportedValType (byte : UInt8) (pos : Nat)
  | unsupportedRefType (byte : UInt8) (pos : Nat)
  | invalidLimitsFlag (flag : UInt8) (pos : Nat)
  | invalidLimitsRange (min max : Nat) (pos : Nat)
  | memoryLimitTooLarge (pages : Nat) (pos : Nat)
  | multipleMemories (count : Nat) (pos : Nat)
  | invalidMutability (byte : UInt8) (pos : Nat)
  | invalidInitExpr (pos : Nat)
  | initExprTypeMismatch (expected actual : ValType) (pos : Nat)
  | invalidTypeIndex (idx : Nat) (pos : Nat)
  | invalidGlobalIndex (idx : Nat) (pos : Nat)
  | invalidFuncIndex (idx : Nat) (pos : Nat)
  | invalidMemoryIndex (idx : Nat) (pos : Nat)
  | invalidExportKind (kind : UInt8) (pos : Nat)
  | duplicateExportName (name : String) (pos : Nat)
  | functionCodeCountMismatch (declared bodies : Nat)
  | dataCountMismatch (declared actual : Nat)
  | tooManyLocals (count : Nat) (pos : Nat)
  | invalidDataSegmentFlags (flags : Nat) (pos : Nat)
  | invalidBlockType (pos : Nat)
  | invalidSelectArity (arity : Nat) (pos : Nat)
  | invalidMemArgAlignment (align maxAlign : Nat) (pos : Nat)
  | invalidReservedByte (expected actual : UInt8) (pos : Nat)
  | unexpectedElse (pos : Nat)
  | unsupportedFeature (feature : String) (pos : Nat)
  | unsupportedOpcode (opcode : UInt8) (pos : Nat)
  | unsupportedPrefixedOpcode (prefixByte : UInt8) (subOpcode : Nat) (pos : Nat)
  deriving DecidableEq, Repr, BEq

namespace Decode

/-- Maximum wasm32 linear memory page count (`2^16` pages = 4 GiB). -/
def maxWasm32Pages : Nat := 65536

/-- Safety cap on expanded local variables per function to prevent OOM on crafted inputs. -/
def maxLocalsPerFunc : Nat := 1000000

/-- Function signature parsed from the Type section. -/
structure FuncType where
  params : List ValType
  results : List ValType
  deriving DecidableEq, Repr, BEq

/-- Bounded slice cursor over a `ByteArray` (`pos ≤ limit ≤ bytes.size`). -/
structure Cursor where
  bytes : ByteArray
  pos : Nat
  limit : Nat

namespace Cursor

def ofByteArray (bytes : ByteArray) : Cursor :=
  { bytes := bytes, pos := 0, limit := bytes.size }

def remaining (c : Cursor) : Nat :=
  c.limit - c.pos

def readByte (c : Cursor) : Except DecodeError (UInt8 × Cursor) :=
  if c.pos < c.limit then
    .ok (c.bytes.get! c.pos, { c with pos := c.pos + 1 })
  else
    .error (.unexpectedEof c.pos)

def peekByte (c : Cursor) : Except DecodeError UInt8 :=
  if c.pos < c.limit then
    .ok (c.bytes.get! c.pos)
  else
    .error (.unexpectedEof c.pos)

def readBytes (c : Cursor) (n : Nat) : Except DecodeError (ByteArray × Cursor) :=
  if n ≤ c.limit - c.pos then
    let endPos := c.pos + n
    .ok (c.bytes.extract c.pos endPos, { c with pos := endPos })
  else
    .error (.unexpectedEof c.pos)

def subCursor (c : Cursor) (n : Nat) : Except DecodeError (Cursor × Cursor) :=
  if n ≤ c.limit - c.pos then
    let endPos := c.pos + n
    .ok ({ bytes := c.bytes, pos := c.pos, limit := endPos }, { c with pos := endPos })
  else
    .error (.unexpectedEof c.pos)

end Cursor

/-! ### LEB128 Primitives -/

private def readU32Aux (startPos : Nat) : Nat → Nat → Nat → Cursor → Except DecodeError (Nat × Cursor)
  | 0, _, _, _ => .error (.invalidLeb128 startPos)
  | rem + 1, shift, acc, c => do
    let (b, c') ← c.readByte
    let low := (b.toNat &&& 0x7f) <<< shift
    let acc' := acc ||| low
    if b.toNat < 0x80 then
      -- On the 5th byte (`rem == 0`, `shift == 28`), only 4 bits are valid for u32.
      if rem == 0 && b.toNat >= 0x10 then
        .error (.invalidLeb128 startPos)
      else
        .ok (acc', c')
    else
      if rem == 0 then
        .error (.invalidLeb128 startPos)
      else
        readU32Aux startPos rem (shift + 7) acc' c'

/-- Decode an unsigned 32-bit LEB128 integer. -/
def readU32 (c : Cursor) : Except DecodeError (Nat × Cursor) :=
  readU32Aux c.pos 5 0 0 c

private def readS32Aux (startPos : Nat) : Nat → Nat → Nat → Cursor → Except DecodeError (BitVec 32 × Cursor)
  | 0, _, _, _ => .error (.invalidLeb128 startPos)
  | rem + 1, shift, acc, c => do
    let (b, c') ← c.readByte
    let bn := b.toNat
    if bn < 0x80 then
      if rem == 0 then
        -- 5th byte (shift = 28): bits 4..6 must match sign bit 3.
        if bn < 0x08 || bn >= 0x78 then
          let raw := acc ||| ((bn &&& 0x0f) <<< 28)
          .ok (BitVec.ofNat 32 raw, c')
        else
          .error (.invalidLeb128 startPos)
      else
        let raw := acc ||| (bn <<< shift)
        let shift' := shift + 7
        if (bn &&& 0x40) != 0 then
          let signedVal : Int := (raw : Int) - ((1 <<< shift' : Nat) : Int)
          .ok (BitVec.ofInt 32 signedVal, c')
        else
          .ok (BitVec.ofNat 32 raw, c')
    else
      if rem == 0 then
        .error (.invalidLeb128 startPos)
      else
        let acc' := acc ||| ((bn &&& 0x7f) <<< shift)
        readS32Aux startPos rem (shift + 7) acc' c'

/-- Decode a signed 32-bit LEB128 integer as `BitVec 32`. -/
def readS32 (c : Cursor) : Except DecodeError (BitVec 32 × Cursor) :=
  readS32Aux c.pos 5 0 0 c

private def readS64Aux (startPos : Nat) : Nat → Nat → Nat → Cursor → Except DecodeError (BitVec 64 × Cursor)
  | 0, _, _, _ => .error (.invalidLeb128 startPos)
  | rem + 1, shift, acc, c => do
    let (b, c') ← c.readByte
    let bn := b.toNat
    if bn < 0x80 then
      if rem == 0 then
        -- 10th byte (shift = 63): only bit 0 is valid, and bits 1..6 must match bit 0.
        if bn == 0x00 then
          .ok (BitVec.ofNat 64 acc, c')
        else if bn == 0x7f then
          .ok (BitVec.ofNat 64 (acc ||| (1 <<< 63)), c')
        else
          .error (.invalidLeb128 startPos)
      else
        let raw := acc ||| (bn <<< shift)
        let shift' := shift + 7
        if (bn &&& 0x40) != 0 then
          let signedVal : Int := (raw : Int) - ((1 <<< shift' : Nat) : Int)
          .ok (BitVec.ofInt 64 signedVal, c')
        else
          .ok (BitVec.ofNat 64 raw, c')
    else
      if rem == 0 then
        .error (.invalidLeb128 startPos)
      else
        let acc' := acc ||| ((bn &&& 0x7f) <<< shift)
        readS64Aux startPos rem (shift + 7) acc' c'

/-- Decode a signed 64-bit LEB128 integer as `BitVec 64`. -/
def readS64 (c : Cursor) : Except DecodeError (BitVec 64 × Cursor) :=
  readS64Aux c.pos 10 0 0 c

/-- Decode a non-negative `s33` type index (used by `blocktype`). -/
private def readS33NonNegAux (startPos : Nat) : Nat → Nat → Nat → Cursor → Except DecodeError (Nat × Cursor)
  | 0, _, _, _ => .error (.invalidBlockType startPos)
  | rem + 1, shift, acc, c => do
    let (b, c') ← c.readByte
    let bn := b.toNat
    if bn < 0x80 then
      if rem == 0 then
        -- 5th byte (shift = 28): bit 4 is the sign bit of s33, so non-negative requires `bn < 0x10`.
        if bn < 0x10 then
          .ok (acc ||| (bn <<< 28), c')
        else
          .error (.invalidBlockType startPos)
      else
        -- Sign bit is bit 6; negative values are rejected here (handled before calling this).
        if (bn &&& 0x40) != 0 then
          .error (.invalidBlockType startPos)
        else
          .ok (acc ||| (bn <<< shift), c')
    else
      if rem == 0 then
        .error (.invalidBlockType startPos)
      else
        readS33NonNegAux startPos rem (shift + 7) (acc ||| ((bn &&& 0x7f) <<< shift)) c'

/-! ### Vector & Basic Type Combinators -/

private def readVecAux (f : Cursor → Except DecodeError (α × Cursor)) :
    Nat → Cursor → Array α → Except DecodeError (Array α × Cursor)
  | 0, c, acc => .ok (acc, c)
  | n + 1, c, acc => do
    let (x, c') ← f c
    readVecAux f n c' (acc.push x)

/-- Decode a `u32`-length-prefixed vector where each item consumes at least 1 byte. -/
private def readVec (f : Cursor → Except DecodeError (α × Cursor)) (c : Cursor) :
    Except DecodeError (Array α × Cursor) := do
  let countPos := c.pos
  let (count, c1) ← readU32 c
  if count > c1.remaining then
    .error (.unexpectedEof countPos)
  else
    readVecAux f count c1 #[]

private def readName (c : Cursor) : Except DecodeError (String × Cursor) := do
  let startPos := c.pos
  let (len, c1) ← readU32 c
  let (raw, c2) ← c1.readBytes len
  match String.fromUTF8? raw with
  | some s => .ok (s, c2)
  | none => .error (.invalidUtf8 startPos)

private def readValType (c : Cursor) : Except DecodeError (ValType × Cursor) := do
  let pos := c.pos
  let (b, c') ← c.readByte
  match b with
  | 0x7f => .ok (.i32, c')
  | 0x7e => .ok (.i64, c')
  | _ => .error (.unsupportedValType b pos)

private def readBlockType (types : Array FuncType) (c : Cursor) :
    Except DecodeError (BlockType × Cursor) := do
  let pos := c.pos
  let b ← c.peekByte
  match b with
  | 0x40 =>
    let (_, c') ← c.readByte
    .ok (BlockType.empty, c')
  | 0x7f =>
    let (_, c') ← c.readByte
    .ok (BlockType.val .i32, c')
  | 0x7e =>
    let (_, c') ← c.readByte
    .ok (BlockType.val .i64, c')
  | 0x7d | 0x7c | 0x7b | 0x70 | 0x6f =>
    .error (.unsupportedValType b pos)
  | _ => do
    let (idx, c') ← readS33NonNegAux pos 5 0 0 c
    match types[idx]? with
    | some ft => .ok ({ params := ft.params, results := ft.results }, c')
    | none => .error (.invalidTypeIndex idx pos)

private def readMemArg (maxAlign : Nat) (c : Cursor) : Except DecodeError (MemArg × Cursor) := do
  let alignPos := c.pos
  let (align, c1) ← readU32 c
  if align > maxAlign then
    .error (.invalidMemArgAlignment align maxAlign alignPos)
  else
    let (offset, c2) ← readU32 c1
    .ok ({ align := align, offset := offset }, c2)

private def expectByte (expected : UInt8) (c : Cursor) : Except DecodeError Cursor := do
  let pos := c.pos
  let (actual, c') ← c.readByte
  if actual == expected then
    .ok c'
  else
    .error (.invalidReservedByte expected actual pos)

/-! ### Instruction & Expression Decoding -/

private inductive EndKind where
  | endOp
  | elseOp
  deriving DecidableEq

/--
Decode a sequence of instructions terminated by `0x0b` (`end`) or, when
`allowElse` is true, `0x05` (`else`).

Structurally recursive on `fuel`: calling with `fuel = c.remaining` guarantees
`c'.remaining ≤ fuel` at every recursive call because each instruction opcode
consumes at least 1 byte.
-/
private def decodeExpr (types : Array FuncType) (allowElse : Bool) :
    Nat → Cursor → List Instr → Except DecodeError (List Instr × EndKind × Cursor)
  | 0, c, _ => .error (.unexpectedEof c.pos)
  | fuel + 1, c, acc => do
    let opPos := c.pos
    let (op, c1) ← c.readByte
    match op with
    -- Control terminators
    | 0x0b => .ok (acc.reverse, .endOp, c1)
    | 0x05 =>
      if allowElse then
        .ok (acc.reverse, .elseOp, c1)
      else
        .error (.unexpectedElse opPos)

    -- Control instructions
    | 0x00 => decodeExpr types allowElse fuel c1 (.unreachable :: acc)
    | 0x01 => decodeExpr types allowElse fuel c1 (.nop :: acc)
    | 0x02 => do
      let (bt, c2) ← readBlockType types c1
      let (body, _, c3) ← decodeExpr types false fuel c2 []
      decodeExpr types allowElse fuel c3 (.block bt body :: acc)
    | 0x03 => do
      let (bt, c2) ← readBlockType types c1
      let (body, _, c3) ← decodeExpr types false fuel c2 []
      decodeExpr types allowElse fuel c3 (.loop bt body :: acc)
    | 0x04 => do
      let (bt, c2) ← readBlockType types c1
      let (thenBody, term, c3) ← decodeExpr types true fuel c2 []
      match term with
      | .endOp =>
        decodeExpr types allowElse fuel c3 (.if_ bt thenBody [] :: acc)
      | .elseOp => do
        let (elseBody, _, c4) ← decodeExpr types false fuel c3 []
        decodeExpr types allowElse fuel c4 (.if_ bt thenBody elseBody :: acc)
    | 0x0c => do
      let (depth, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.br depth :: acc)
    | 0x0d => do
      let (depth, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.brIf depth :: acc)
    | 0x0e => do
      let (targetsArr, c2) ← readVec readU32 c1
      let (defaultTarget, c3) ← readU32 c2
      decodeExpr types allowElse fuel c3 (.brTable targetsArr.toList defaultTarget :: acc)
    | 0x0f => decodeExpr types allowElse fuel c1 (.return_ :: acc)
    | 0x10 => do
      let (funcIdx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.call funcIdx :: acc)
    | 0x11 => .error (.unsupportedFeature "call_indirect" opPos)
    | 0x12 => .error (.unsupportedFeature "return_call" opPos)
    | 0x13 => .error (.unsupportedFeature "return_call_indirect" opPos)
    | 0x14 => .error (.unsupportedFeature "call_ref" opPos)

    -- Parametric instructions
    | 0x1a => decodeExpr types allowElse fuel c1 (.drop :: acc)
    | 0x1b => decodeExpr types allowElse fuel c1 (.select :: acc)
    | 0x1c => do
      let (tys, c2) ← readVec readValType c1
      if tys.size != 1 then
        .error (.invalidSelectArity tys.size opPos)
      else
        decodeExpr types allowElse fuel c2 (.select :: acc)

    -- Variable instructions
    | 0x20 => do
      let (idx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.localGet idx :: acc)
    | 0x21 => do
      let (idx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.localSet idx :: acc)
    | 0x22 => do
      let (idx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.localTee idx :: acc)
    | 0x23 => do
      let (idx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.globalGet idx :: acc)
    | 0x24 => do
      let (idx, c2) ← readU32 c1
      decodeExpr types allowElse fuel c2 (.globalSet idx :: acc)
    | 0x25 | 0x26 => .error (.unsupportedFeature "table instructions" opPos)

    -- Integer linear-memory loads
    | 0x28 => do let (ma, c2) ← readMemArg 2 c1; decodeExpr types allowElse fuel c2 (.load .i32Load ma :: acc)
    | 0x29 => do let (ma, c2) ← readMemArg 3 c1; decodeExpr types allowElse fuel c2 (.load .i64Load ma :: acc)
    | 0x2a | 0x2b => .error (.unsupportedFeature "floating-point instructions" opPos)
    | 0x2c => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.load .i32Load8_s ma :: acc)
    | 0x2d => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.load .i32Load8_u ma :: acc)
    | 0x2e => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.load .i32Load16_s ma :: acc)
    | 0x2f => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.load .i32Load16_u ma :: acc)
    | 0x30 => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.load .i64Load8_s ma :: acc)
    | 0x31 => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.load .i64Load8_u ma :: acc)
    | 0x32 => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.load .i64Load16_s ma :: acc)
    | 0x33 => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.load .i64Load16_u ma :: acc)
    | 0x34 => do let (ma, c2) ← readMemArg 2 c1; decodeExpr types allowElse fuel c2 (.load .i64Load32_s ma :: acc)
    | 0x35 => do let (ma, c2) ← readMemArg 2 c1; decodeExpr types allowElse fuel c2 (.load .i64Load32_u ma :: acc)

    -- Integer linear-memory stores
    | 0x36 => do let (ma, c2) ← readMemArg 2 c1; decodeExpr types allowElse fuel c2 (.store .i32Store ma :: acc)
    | 0x37 => do let (ma, c2) ← readMemArg 3 c1; decodeExpr types allowElse fuel c2 (.store .i64Store ma :: acc)
    | 0x38 | 0x39 => .error (.unsupportedFeature "floating-point instructions" opPos)
    | 0x3a => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.store .i32Store8 ma :: acc)
    | 0x3b => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.store .i32Store16 ma :: acc)
    | 0x3c => do let (ma, c2) ← readMemArg 0 c1; decodeExpr types allowElse fuel c2 (.store .i64Store8 ma :: acc)
    | 0x3d => do let (ma, c2) ← readMemArg 1 c1; decodeExpr types allowElse fuel c2 (.store .i64Store16 ma :: acc)
    | 0x3e => do let (ma, c2) ← readMemArg 2 c1; decodeExpr types allowElse fuel c2 (.store .i64Store32 ma :: acc)

    -- Memory size / grow
    | 0x3f => do
      let c2 ← expectByte 0x00 c1
      decodeExpr types allowElse fuel c2 (.memorySize :: acc)
    | 0x40 => .error (.unsupportedFeature "memory.grow" opPos)

    -- Integer constants
    | 0x41 => do
      let (v, c2) ← readS32 c1
      decodeExpr types allowElse fuel c2 (.i32Const v :: acc)
    | 0x42 => do
      let (v, c2) ← readS64 c1
      decodeExpr types allowElse fuel c2 (.i64Const v :: acc)
    | 0x43 | 0x44 => .error (.unsupportedFeature "floating-point instructions" opPos)

    -- i32 comparisons
    | 0x45 => decodeExpr types allowElse fuel c1 (.i32Eqz :: acc)
    | 0x46 => decodeExpr types allowElse fuel c1 (.i32Rel .eq :: acc)
    | 0x47 => decodeExpr types allowElse fuel c1 (.i32Rel .ne :: acc)
    | 0x48 => decodeExpr types allowElse fuel c1 (.i32Rel .lt_s :: acc)
    | 0x49 => decodeExpr types allowElse fuel c1 (.i32Rel .lt_u :: acc)
    | 0x4a => decodeExpr types allowElse fuel c1 (.i32Rel .gt_s :: acc)
    | 0x4b => decodeExpr types allowElse fuel c1 (.i32Rel .gt_u :: acc)
    | 0x4c => decodeExpr types allowElse fuel c1 (.i32Rel .le_s :: acc)
    | 0x4d => decodeExpr types allowElse fuel c1 (.i32Rel .le_u :: acc)
    | 0x4e => decodeExpr types allowElse fuel c1 (.i32Rel .ge_s :: acc)
    | 0x4f => decodeExpr types allowElse fuel c1 (.i32Rel .ge_u :: acc)

    -- i64 comparisons
    | 0x50 => decodeExpr types allowElse fuel c1 (.i64Eqz :: acc)
    | 0x51 => decodeExpr types allowElse fuel c1 (.i64Rel .eq :: acc)
    | 0x52 => decodeExpr types allowElse fuel c1 (.i64Rel .ne :: acc)
    | 0x53 => decodeExpr types allowElse fuel c1 (.i64Rel .lt_s :: acc)
    | 0x54 => decodeExpr types allowElse fuel c1 (.i64Rel .lt_u :: acc)
    | 0x55 => decodeExpr types allowElse fuel c1 (.i64Rel .gt_s :: acc)
    | 0x56 => decodeExpr types allowElse fuel c1 (.i64Rel .gt_u :: acc)
    | 0x57 => decodeExpr types allowElse fuel c1 (.i64Rel .le_s :: acc)
    | 0x58 => decodeExpr types allowElse fuel c1 (.i64Rel .le_u :: acc)
    | 0x59 => decodeExpr types allowElse fuel c1 (.i64Rel .ge_s :: acc)
    | 0x5a => decodeExpr types allowElse fuel c1 (.i64Rel .ge_u :: acc)

    -- i32 unary & binary operations
    | 0x67 => decodeExpr types allowElse fuel c1 (.i32Un .clz :: acc)
    | 0x68 => decodeExpr types allowElse fuel c1 (.i32Un .ctz :: acc)
    | 0x69 => decodeExpr types allowElse fuel c1 (.i32Un .popcnt :: acc)
    | 0x6a => decodeExpr types allowElse fuel c1 (.i32Bin .add :: acc)
    | 0x6b => decodeExpr types allowElse fuel c1 (.i32Bin .sub :: acc)
    | 0x6c => decodeExpr types allowElse fuel c1 (.i32Bin .mul :: acc)
    | 0x6d => decodeExpr types allowElse fuel c1 (.i32Bin .div_s :: acc)
    | 0x6e => decodeExpr types allowElse fuel c1 (.i32Bin .div_u :: acc)
    | 0x6f => decodeExpr types allowElse fuel c1 (.i32Bin .rem_s :: acc)
    | 0x70 => decodeExpr types allowElse fuel c1 (.i32Bin .rem_u :: acc)
    | 0x71 => decodeExpr types allowElse fuel c1 (.i32Bin .and :: acc)
    | 0x72 => decodeExpr types allowElse fuel c1 (.i32Bin .or :: acc)
    | 0x73 => decodeExpr types allowElse fuel c1 (.i32Bin .xor :: acc)
    | 0x74 => decodeExpr types allowElse fuel c1 (.i32Bin .shl :: acc)
    | 0x75 => decodeExpr types allowElse fuel c1 (.i32Bin .shr_s :: acc)
    | 0x76 => decodeExpr types allowElse fuel c1 (.i32Bin .shr_u :: acc)
    | 0x77 => decodeExpr types allowElse fuel c1 (.i32Bin .rotl :: acc)
    | 0x78 => decodeExpr types allowElse fuel c1 (.i32Bin .rotr :: acc)

    -- i64 unary & binary operations
    | 0x79 => decodeExpr types allowElse fuel c1 (.i64Un .clz :: acc)
    | 0x7a => decodeExpr types allowElse fuel c1 (.i64Un .ctz :: acc)
    | 0x7b => decodeExpr types allowElse fuel c1 (.i64Un .popcnt :: acc)
    | 0x7c => decodeExpr types allowElse fuel c1 (.i64Bin .add :: acc)
    | 0x7d => decodeExpr types allowElse fuel c1 (.i64Bin .sub :: acc)
    | 0x7e => decodeExpr types allowElse fuel c1 (.i64Bin .mul :: acc)
    | 0x7f => decodeExpr types allowElse fuel c1 (.i64Bin .div_s :: acc)
    | 0x80 => decodeExpr types allowElse fuel c1 (.i64Bin .div_u :: acc)
    | 0x81 => decodeExpr types allowElse fuel c1 (.i64Bin .rem_s :: acc)
    | 0x82 => decodeExpr types allowElse fuel c1 (.i64Bin .rem_u :: acc)
    | 0x83 => decodeExpr types allowElse fuel c1 (.i64Bin .and :: acc)
    | 0x84 => decodeExpr types allowElse fuel c1 (.i64Bin .or :: acc)
    | 0x85 => decodeExpr types allowElse fuel c1 (.i64Bin .xor :: acc)
    | 0x86 => decodeExpr types allowElse fuel c1 (.i64Bin .shl :: acc)
    | 0x87 => decodeExpr types allowElse fuel c1 (.i64Bin .shr_s :: acc)
    | 0x88 => decodeExpr types allowElse fuel c1 (.i64Bin .shr_u :: acc)
    | 0x89 => decodeExpr types allowElse fuel c1 (.i64Bin .rotl :: acc)
    | 0x8a => decodeExpr types allowElse fuel c1 (.i64Bin .rotr :: acc)

    -- Integer conversions & sign-extension operations
    | 0xa7 => decodeExpr types allowElse fuel c1 (.i32WrapI64 :: acc)
    | 0xac => decodeExpr types allowElse fuel c1 (.i64ExtendI32S :: acc)
    | 0xad => decodeExpr types allowElse fuel c1 (.i64ExtendI32U :: acc)
    | 0xc0 => decodeExpr types allowElse fuel c1 (.i32Un .extend8_s :: acc)
    | 0xc1 => decodeExpr types allowElse fuel c1 (.i32Un .extend16_s :: acc)
    | 0xc2 => decodeExpr types allowElse fuel c1 (.i64Un .extend8_s :: acc)
    | 0xc3 => decodeExpr types allowElse fuel c1 (.i64Un .extend16_s :: acc)
    | 0xc4 => decodeExpr types allowElse fuel c1 (.i64Un .extend32_s :: acc)

    -- Prefixed opcodes
    | 0xfc => do
      let (sub, c2) ← readU32 c1
      match sub with
      | 10 => do
        -- memory.copy (dst memIdx = 0, src memIdx = 0)
        let c3 ← expectByte 0x00 c2
        let c4 ← expectByte 0x00 c3
        decodeExpr types allowElse fuel c4 (.memoryCopy :: acc)
      | 11 => do
        -- memory.fill (memIdx = 0)
        let c3 ← expectByte 0x00 c2
        decodeExpr types allowElse fuel c3 (.memoryFill :: acc)
      | _ => .error (.unsupportedPrefixedOpcode 0xfc sub opPos)
    | 0xfd => .error (.unsupportedFeature "SIMD instructions" opPos)
    | 0xfe => .error (.unsupportedFeature "atomic instructions" opPos)

    -- Float / reference / unknown opcodes
    | _ =>
      if (op >= 0x5b && op <= 0x66) || (op >= 0x8b && op <= 0xa6) ||
         (op >= 0xa8 && op <= 0xab) || (op >= 0xae && op <= 0xbf) then
        .error (.unsupportedFeature "floating-point instructions" opPos)
      else if op == 0xd0 || op == 0xd1 || op == 0xd2 then
        .error (.unsupportedFeature "reference instructions" opPos)
      else
        .error (.unsupportedOpcode op opPos)

/-! ### Constant Expression & Section Decoders -/

private def readConstExpr (globals : Array Global) (c : Cursor) :
    Except DecodeError (Val × Cursor) := do
  let pos := c.pos
  let (op, c1) ← c.readByte
  let (v, c2) ←
    match op with
    | 0x41 => do
      let (n, c2) ← readS32 c1
      .ok (.i32 n, c2)
    | 0x42 => do
      let (n, c2) ← readS64 c1
      .ok (.i64 n, c2)
    | 0x23 => do
      let gPos := c1.pos
      let (idx, c2) ← readU32 c1
      match globals[idx]? with
      | some g =>
        if g.mutable then
          .error (.invalidInitExpr pos)
        else
          .ok (g.init, c2)
      | none => .error (.invalidGlobalIndex idx gPos)
    | _ => .error (.invalidInitExpr pos)
  let (endOp, c3) ← c2.readByte
  if endOp != 0x0b then
    .error (.invalidInitExpr pos)
  else
    .ok (v, c3)

private def parseTypeSection (c : Cursor) : Except DecodeError (Array FuncType) := do
  let (types, cEnd) ← readVec (fun cur => do
    let tagPos := cur.pos
    let (tag, cur1) ← cur.readByte
    if tag != 0x60 then
      .error (.invalidFuncTypeTag tag tagPos)
    else
      let (params, cur2) ← readVec readValType cur1
      let (results, cur3) ← readVec readValType cur2
      .ok ({ params := params.toList, results := results.toList }, cur3)) c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 1 cEnd.remaining)
  else
    .ok types

private def parseImportSection (c : Cursor) : Except DecodeError Unit := do
  let pos := c.pos
  let (count, c1) ← readU32 c
  if count != 0 then
    .error (.unsupportedFeature "imports" pos)
  else if c1.remaining != 0 then
    .error (.trailingSectionBytes 2 c1.remaining)
  else
    .ok ()

private def parseFunctionSection (types : Array FuncType) (c : Cursor) :
    Except DecodeError (Array Nat) := do
  let (idxs, cEnd) ← readVec (fun cur => do
    let pos := cur.pos
    let (idx, cur1) ← readU32 cur
    if idx >= types.size then
      .error (.invalidTypeIndex idx pos)
    else
      .ok (idx, cur1)) c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 3 cEnd.remaining)
  else
    .ok idxs

private def parseTableSection (c : Cursor) : Except DecodeError Unit := do
  -- Validate table declarations syntactically (e.g. unused table emitted by clang/wasm-ld).
  -- All table/indirect-call instructions and table exports are rejected elsewhere.
  let (_, cEnd) ← readVec (fun cur => do
    let refPos := cur.pos
    let (refTy, cur1) ← cur.readByte
    if refTy != 0x70 && refTy != 0x6f then
      .error (.unsupportedRefType refTy refPos)
    else
      let flagPos := cur1.pos
      let (flag, cur2) ← cur1.readByte
      match flag with
      | 0x00 => do
        let (_, cur3) ← readU32 cur2
        .ok ((), cur3)
      | 0x01 => do
        let (min, cur3) ← readU32 cur2
        let (max, cur4) ← readU32 cur3
        if min > max then
          .error (.invalidLimitsRange min max flagPos)
        else
          .ok ((), cur4)
      | _ => .error (.invalidLimitsFlag flag flagPos)) c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 4 cEnd.remaining)
  else
    .ok ()

private def parseMemorySection (c : Cursor) : Except DecodeError (Option MemorySpec) := do
  let countPos := c.pos
  let (count, c1) ← readU32 c
  if count > 1 then
    .error (.multipleMemories count countPos)
  else if count == 0 then
    if c1.remaining != 0 then
      .error (.trailingSectionBytes 5 c1.remaining)
    else
      .ok none
  else
    let flagPos := c1.pos
    let (flag, c2) ← c1.readByte
    let (spec, cEnd) ←
      match flag with
      | 0x00 => do
        let minPos := c2.pos
        let (min, c3) ← readU32 c2
        if min > maxWasm32Pages then
          .error (.memoryLimitTooLarge min minPos)
        else
          .ok ({ pages := min, maxPages := none }, c3)
      | 0x01 => do
        let minPos := c2.pos
        let (min, c3) ← readU32 c2
        let maxPos := c3.pos
        let (max, c4) ← readU32 c3
        if min > maxWasm32Pages then
          .error (.memoryLimitTooLarge min minPos)
        else if max > maxWasm32Pages then
          .error (.memoryLimitTooLarge max maxPos)
        else if min > max then
          .error (.invalidLimitsRange min max flagPos)
        else
          .ok ({ pages := min, maxPages := some max }, c4)
      | 0x02 | 0x03 => .error (.unsupportedFeature "shared memory" flagPos)
      | 0x04 | 0x05 | 0x06 | 0x07 => .error (.unsupportedFeature "memory64" flagPos)
      | _ => .error (.invalidLimitsFlag flag flagPos)
    if cEnd.remaining != 0 then
      .error (.trailingSectionBytes 5 cEnd.remaining)
    else
      .ok (some spec)

private def parseGlobalSectionAux :
    Nat → Cursor → Array Global → Except DecodeError (Array Global × Cursor)
  | 0, c, acc => .ok (acc, c)
  | n + 1, c, acc => do
    let (vt, c1) ← readValType c
    let mutPos := c1.pos
    let (mutByte, c2) ← c1.readByte
    let isMut ←
      match mutByte with
      | 0x00 => .ok false
      | 0x01 => .ok true
      | _ => .error (.invalidMutability mutByte mutPos)
    let exprPos := c2.pos
    let (initVal, c3) ← readConstExpr acc c2
    if initVal.valType != vt then
      .error (.initExprTypeMismatch vt initVal.valType exprPos)
    else
      let g : Global := { valType := vt, mutable := isMut, init := initVal }
      parseGlobalSectionAux n c3 (acc.push g)

private def parseGlobalSection (c : Cursor) : Except DecodeError (Array Global) := do
  let countPos := c.pos
  let (count, c1) ← readU32 c
  if count > c1.remaining then
    .error (.unexpectedEof countPos)
  else
    let (gs, cEnd) ← parseGlobalSectionAux count c1 #[]
    if cEnd.remaining != 0 then
      .error (.trailingSectionBytes 6 cEnd.remaining)
    else
      .ok gs

private def parseExportSectionAux (numFuncs : Nat) (hasMem : Bool) (numGlobals : Nat) :
    Nat → Cursor → List Export → Except DecodeError (List Export × Cursor)
  | 0, c, acc => .ok (acc.reverse, c)
  | n + 1, c, acc => do
    let namePos := c.pos
    let (name, c1) ← readName c
    if acc.any (fun e => e.name == name) then
      .error (.duplicateExportName name namePos)
    else
      let kindPos := c1.pos
      let (kindByte, c2) ← c1.readByte
      let idxPos := c2.pos
      let (idx, c3) ← readU32 c2
      let kind ←
        match kindByte with
        | 0x00 =>
          if idx < numFuncs then .ok (.func idx)
          else .error (.invalidFuncIndex idx idxPos)
        | 0x01 => .error (.unsupportedFeature "table export" kindPos)
        | 0x02 =>
          if idx == 0 && hasMem then .ok .memory
          else .error (.invalidMemoryIndex idx idxPos)
        | 0x03 =>
          if idx < numGlobals then .ok (.global idx)
          else .error (.invalidGlobalIndex idx idxPos)
        | _ => .error (.invalidExportKind kindByte kindPos)
      parseExportSectionAux numFuncs hasMem numGlobals n c3 ({ name := name, kind := kind } :: acc)

private def parseExportSection (numFuncs : Nat) (hasMem : Bool) (numGlobals : Nat) (c : Cursor) :
    Except DecodeError (List Export) := do
  let countPos := c.pos
  let (count, c1) ← readU32 c
  if count > c1.remaining then
    .error (.unexpectedEof countPos)
  else
    let (exports, cEnd) ← parseExportSectionAux numFuncs hasMem numGlobals count c1 []
    if cEnd.remaining != 0 then
      .error (.trailingSectionBytes 7 cEnd.remaining)
    else
      .ok exports

private def parseElementSection (c : Cursor) : Except DecodeError Unit := do
  let pos := c.pos
  let (count, c1) ← readU32 c
  if count != 0 then
    .error (.unsupportedFeature "element segments" pos)
  else if c1.remaining != 0 then
    .error (.trailingSectionBytes 9 c1.remaining)
  else
    .ok ()

private def parseDataCountSection (c : Cursor) : Except DecodeError Nat := do
  let (count, cEnd) ← readU32 c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 12 cEnd.remaining)
  else
    .ok count

private def appendRepeated (n : Nat) (vt : ValType) (acc : Array ValType) : Array ValType :=
  match n with
  | 0 => acc
  | k + 1 => appendRepeated k vt (acc.push vt)

private def readLocalDeclsAux :
    Nat → Cursor → Array ValType → Except DecodeError (Array ValType × Cursor)
  | 0, c, acc => .ok (acc, c)
  | n + 1, c, acc => do
    let cntPos := c.pos
    let (cnt, c1) ← readU32 c
    let (vt, c2) ← readValType c1
    let nextSize := acc.size + cnt
    if nextSize > maxLocalsPerFunc then
      .error (.tooManyLocals nextSize cntPos)
    else
      readLocalDeclsAux n c2 (appendRepeated cnt vt acc)

private def parseFuncBody (types : Array FuncType) (c : Cursor) :
    Except DecodeError ((List ValType × List Instr) × Cursor) := do
  let (bodySize, c1) ← readU32 c
  let (bodyCur, cNext) ← c1.subCursor bodySize
  let localGroupPos := bodyCur.pos
  let (numGroups, bc1) ← readU32 bodyCur
  if numGroups > bc1.remaining then
    .error (.unexpectedEof localGroupPos)
  else
    let (localsArr, bc2) ← readLocalDeclsAux numGroups bc1 #[]
    let (body, _, bcEnd) ← decodeExpr types false bc2.remaining bc2 []
    if bcEnd.remaining != 0 then
      .error (.trailingSectionBytes 10 bcEnd.remaining)
    else
      .ok ((localsArr.toList, body), cNext)

private def parseCodeSection (types : Array FuncType) (c : Cursor) :
    Except DecodeError (Array (List ValType × List Instr)) := do
  let (bodies, cEnd) ← readVec (parseFuncBody types) c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 10 cEnd.remaining)
  else
    .ok bodies

private def parseDataSegment (hasMem : Bool) (globals : Array Global) (c : Cursor) :
    Except DecodeError (DataSegment × Cursor) := do
  let flagPos := c.pos
  let (flags, c1) ← readU32 c
  let (offsetVal, c2) ←
    match flags with
    | 0 => do
      if !hasMem then
        .error (.invalidMemoryIndex 0 flagPos)
      else
        let exprPos := c1.pos
        let (v, c2) ← readConstExpr globals c1
        match v with
        | .i32 off => .ok (off.toNat, c2)
        | other => .error (.initExprTypeMismatch .i32 other.valType exprPos)
    | 1 => .error (.unsupportedFeature "passive data segment" flagPos)
    | 2 => do
      let memPos := c1.pos
      let (memIdx, c2) ← readU32 c1
      if memIdx != 0 || !hasMem then
        .error (.invalidMemoryIndex memIdx memPos)
      else
        let exprPos := c2.pos
        let (v, c3) ← readConstExpr globals c2
        match v with
        | .i32 off => .ok (off.toNat, c3)
        | other => .error (.initExprTypeMismatch .i32 other.valType exprPos)
    | _ => .error (.invalidDataSegmentFlags flags flagPos)
  let (size, c3) ← readU32 c2
  let (payload, c4) ← c3.readBytes size
  .ok ({ offset := offsetVal, bytes := payload }, c4)

private def parseDataSection (hasMem : Bool) (globals : Array Global) (c : Cursor) :
    Except DecodeError (List DataSegment) := do
  let (segs, cEnd) ← readVec (parseDataSegment hasMem globals) c
  if cEnd.remaining != 0 then
    .error (.trailingSectionBytes 11 cEnd.remaining)
  else
    .ok segs.toList

/-! ### Top-Level Module Decoder -/

/-- Canonical Core 2.0 ordering rank for non-custom section IDs (`12` precedes `10`). -/
private def sectionRank : UInt8 → Option Nat
  | 1  => some 1   -- Type
  | 2  => some 2   -- Import
  | 3  => some 3   -- Function
  | 4  => some 4   -- Table
  | 5  => some 5   -- Memory
  | 6  => some 6   -- Global
  | 7  => some 7   -- Export
  | 8  => some 8   -- Start
  | 9  => some 9   -- Element
  | 12 => some 10  -- DataCount (Core 2.0: before Code)
  | 10 => some 11  -- Code
  | 11 => some 12  -- Data
  | _  => none

private structure DecodeState where
  lastRank : Nat := 0
  types : Array FuncType := #[]
  funcTypeIdxs : Array Nat := #[]
  memory : Option MemorySpec := none
  globals : Array Global := #[]
  exports : List Export := []
  dataCount : Option Nat := none
  codeBodies : Array (List ValType × List Instr) := #[]
  data : List DataSegment := []

private def parseSections : Nat → Cursor → DecodeState → Except DecodeError DecodeState
  | 0, c, st =>
    if c.remaining == 0 then .ok st else .error (.unexpectedEof c.pos)
  | fuel + 1, c, st =>
    if c.remaining == 0 then
      .ok st
    else do
      let idPos := c.pos
      let (secId, c1) ← c.readByte
      let (secSize, c2) ← readU32 c1
      let (secCur, cNext) ← c2.subCursor secSize
      if secId == 0 then
        -- Custom section: allowed anywhere; must begin with a valid UTF-8 name.
        let _ ← readName secCur
        parseSections fuel cNext st
      else
        let some rank := sectionRank secId
          | .error (.invalidSectionId secId idPos)
        if rank == st.lastRank then
          .error (.duplicateSection secId idPos)
        else if rank < st.lastRank then
          .error (.sectionOutOfOrder secId idPos)
        else
          let st' ←
            match secId with
            | 1 => do
              let types ← parseTypeSection secCur
              .ok { st with lastRank := rank, types := types }
            | 2 => do
              parseImportSection secCur
              .ok { st with lastRank := rank }
            | 3 => do
              let idxs ← parseFunctionSection st.types secCur
              .ok { st with lastRank := rank, funcTypeIdxs := idxs }
            | 4 => do
              parseTableSection secCur
              .ok { st with lastRank := rank }
            | 5 => do
              let mem ← parseMemorySection secCur
              .ok { st with lastRank := rank, memory := mem }
            | 6 => do
              let gs ← parseGlobalSection secCur
              .ok { st with lastRank := rank, globals := gs }
            | 7 => do
              let exps ← parseExportSection st.funcTypeIdxs.size st.memory.isSome st.globals.size secCur
              .ok { st with lastRank := rank, exports := exps }
            | 8 => .error (.unsupportedFeature "start function" idPos)
            | 9 => do
              parseElementSection secCur
              .ok { st with lastRank := rank }
            | 12 => do
              let dc ← parseDataCountSection secCur
              .ok { st with lastRank := rank, dataCount := some dc }
            | 10 => do
              let bodies ← parseCodeSection st.types secCur
              .ok { st with lastRank := rank, codeBodies := bodies }
            | 11 => do
              let segs ← parseDataSection st.memory.isSome st.globals secCur
              .ok { st with lastRank := rank, data := segs }
            | _ => .error (.invalidSectionId secId idPos)
          parseSections fuel cNext st'

private def assembleFuncs (types : Array FuncType) (typeIdxs : Array Nat)
    (bodies : Array (List ValType × List Instr)) : Except DecodeError (Array Func) := do
  if typeIdxs.size != bodies.size then
    .error (.functionCodeCountMismatch typeIdxs.size bodies.size)
  else
    let rec go : Nat → Nat → Array Func → Except DecodeError (Array Func)
      | 0, _, acc => .ok acc
      | rem + 1, i, acc => do
        let some tidx := typeIdxs[i]?
          | .error (.functionCodeCountMismatch typeIdxs.size bodies.size)
        let some ft := types[tidx]?
          | .error (.invalidTypeIndex tidx 0)
        let some (locals, body) := bodies[i]?
          | .error (.functionCodeCountMismatch typeIdxs.size bodies.size)
        let fn : Func := {
          params := ft.params
          results := ft.results
          locals := locals
          body := body
        }
        go rem (i + 1) (acc.push fn)
    go typeIdxs.size 0 #[]

/--
Decode a binary WebAssembly module (`.wasm`) into a `QipWasm.Module` for the
integer-only QIP strict subset.
-/
def decode (bytes : ByteArray) : Except DecodeError Module := do
  if bytes.size < 8 then
    .error (.unexpectedEof bytes.size)
  else if bytes.get! 0 != 0x00 || bytes.get! 1 != 0x61 ||
          bytes.get! 2 != 0x73 || bytes.get! 3 != 0x6d then
    .error .invalidMagic
  else
    let ver :=
      (bytes.get! 4).toNat |||
      ((bytes.get! 5).toNat <<< 8) |||
      ((bytes.get! 6).toNat <<< 16) |||
      ((bytes.get! 7).toNat <<< 24)
    if ver != 1 then
      .error (.unsupportedVersion ver)
    else
      let c0 : Cursor := { bytes := bytes, pos := 8, limit := bytes.size }
      let st ← parseSections c0.remaining c0 {}
      match st.dataCount with
      | some dc =>
        if dc != st.data.length then
          .error (.dataCountMismatch dc st.data.length)
        else
          pure ()
      | none => pure ()
      let funcs ← assembleFuncs st.types st.funcTypeIdxs st.codeBodies
      .ok {
        memory := st.memory
        globals := st.globals
        funcs := funcs
        data := st.data
        exports := st.exports
      }

/-- Read a `.wasm` file from disk and decode it into a `QipWasm.Module`. -/
def decodeFile (path : System.FilePath) : IO (Except DecodeError Module) := do
  let bytes ← IO.FS.readBinFile path
  pure (decode bytes)

end Decode

end QipWasm

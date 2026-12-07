/-!
# QIP WebAssembly AST (Integer-Only Strict Subset)

Abstract syntax for the integer-only, fixed-memory WebAssembly subset used by
QIP strict-profile components:

- Value types: `i32`, `i64` (no floats, no SIMD, no reference types).
- Memory: at most one wasm32 linear memory with fixed page count (`memory.size`,
  `memory.copy`, `memory.fill`, scalar integer loads/stores; no `memory.grow`).
- Control flow: structured blocks, loops, conditionals, branches, direct calls
  (no imports, no start function, no tables or indirect calls).
-/

namespace QipWasm

/-- Supported WebAssembly value types in the integer-only QIP subset. -/
inductive ValType where
  | i32
  | i64
  deriving DecidableEq, Repr, BEq

/-- Runtime integer WebAssembly values backed by fixed-width bitvectors. -/
inductive Val where
  | i32 (v : BitVec 32)
  | i64 (v : BitVec 64)
  deriving DecidableEq, Repr, BEq

namespace Val

def valType : Val → ValType
  | .i32 _ => .i32
  | .i64 _ => .i64

def default : ValType → Val
  | .i32 => .i32 0#32
  | .i64 => .i64 0#64

def ofNat32 (n : Nat) : Val := .i32 (BitVec.ofNat 32 n)
def ofInt32 (n : Int) : Val := .i32 (BitVec.ofInt 32 n)
def ofNat64 (n : Nat) : Val := .i64 (BitVec.ofNat 64 n)
def ofInt64 (n : Int) : Val := .i64 (BitVec.ofInt 64 n)

def ofBool (b : Bool) : Val := .i32 (if b then 1#32 else 0#32)

end Val

/-- Structured block signature (`block`, `loop`, `if`). -/
structure BlockType where
  params : List ValType := []
  results : List ValType := []
  deriving DecidableEq, Repr, BEq

namespace BlockType

def empty : BlockType := {}
def val (t : ValType) : BlockType := { results := [t] }

end BlockType

/-- Memory immediate (`align` hint and byte `offset`). -/
structure MemArg where
  align : Nat := 0
  offset : Nat := 0
  deriving DecidableEq, Repr, BEq

/-- Unary `i32` operations. -/
inductive I32UnOp where
  | clz
  | ctz
  | popcnt
  | extend8_s
  | extend16_s
  deriving DecidableEq, Repr, BEq

/-- Unary `i64` operations. -/
inductive I64UnOp where
  | clz
  | ctz
  | popcnt
  | extend8_s
  | extend16_s
  | extend32_s
  deriving DecidableEq, Repr, BEq

/-- Binary integer operations shared by `i32` and `i64`. -/
inductive IBinOp where
  | add
  | sub
  | mul
  | div_s
  | div_u
  | rem_s
  | rem_u
  | and
  | or
  | xor
  | shl
  | shr_s
  | shr_u
  | rotl
  | rotr
  deriving DecidableEq, Repr, BEq

/-- Integer comparison operations shared by `i32` and `i64`. -/
inductive IRelOp where
  | eq
  | ne
  | lt_s
  | lt_u
  | gt_s
  | gt_u
  | le_s
  | le_u
  | ge_s
  | ge_u
  deriving DecidableEq, Repr, BEq

/-- Integer linear-memory load operations. -/
inductive LoadOp where
  | i32Load
  | i64Load
  | i32Load8_s
  | i32Load8_u
  | i32Load16_s
  | i32Load16_u
  | i64Load8_s
  | i64Load8_u
  | i64Load16_s
  | i64Load16_u
  | i64Load32_s
  | i64Load32_u
  deriving DecidableEq, Repr, BEq

/-- Integer linear-memory store operations. -/
inductive StoreOp where
  | i32Store
  | i64Store
  | i32Store8
  | i32Store16
  | i64Store8
  | i64Store16
  | i64Store32
  deriving DecidableEq, Repr, BEq

/-- WebAssembly instructions in the integer-only QIP strict subset. -/
inductive Instr where
  -- Control
  | unreachable
  | nop
  | block (bt : BlockType) (body : List Instr)
  | loop (bt : BlockType) (body : List Instr)
  | if_ (bt : BlockType) (thenBody : List Instr) (elseBody : List Instr)
  | br (depth : Nat)
  | brIf (depth : Nat)
  | brTable (targets : List Nat) (defaultTarget : Nat)
  | return_
  | call (funcIdx : Nat)
  -- Parametric
  | drop
  | select
  -- Variable
  | localGet (idx : Nat)
  | localSet (idx : Nat)
  | localTee (idx : Nat)
  | globalGet (idx : Nat)
  | globalSet (idx : Nat)
  -- Memory (fixed memory; no `memory.grow`)
  | load (op : LoadOp) (memarg : MemArg := {})
  | store (op : StoreOp) (memarg : MemArg := {})
  | memorySize
  | memoryCopy
  | memoryFill
  -- Numeric (`i32` / `i64`)
  | i32Const (v : BitVec 32)
  | i64Const (v : BitVec 64)
  | i32Eqz
  | i32Rel (op : IRelOp)
  | i32Un (op : I32UnOp)
  | i32Bin (op : IBinOp)
  | i64Eqz
  | i64Rel (op : IRelOp)
  | i64Un (op : I64UnOp)
  | i64Bin (op : IBinOp)
  | i32WrapI64
  | i64ExtendI32S
  | i64ExtendI32U
  deriving Repr, BEq

/-- A defined WebAssembly function. -/
structure Func where
  name : String := ""
  params : List ValType := []
  results : List ValType := []
  locals : List ValType := []
  body : List Instr
  deriving Repr, BEq

/-- A module global with a constant initial value. -/
structure Global where
  valType : ValType
  mutable : Bool
  init : Val
  deriving DecidableEq, Repr, BEq

/-- An active data segment copied into memory at instantiation. -/
structure DataSegment where
  offset : Nat
  bytes : ByteArray

instance : Repr DataSegment where
  reprPrec s _ := s!"DataSegment(offset := {s.offset}, size := {s.bytes.size})"

instance : BEq DataSegment where
  beq a b := a.offset == b.offset && a.bytes.data == b.bytes.data

/-- Declared wasm32 linear memory shape. -/
structure MemorySpec where
  pages : Nat
  maxPages : Option Nat := some pages
  deriving DecidableEq, Repr, BEq

/-- Export target inside a module. -/
inductive ExportKind where
  | func (idx : Nat)
  | memory
  | global (idx : Nat)
  deriving DecidableEq, Repr, BEq

/-- A named module export. -/
structure Export where
  name : String
  kind : ExportKind
  deriving DecidableEq, Repr, BEq

/--
A self-contained QIP WebAssembly module (no imports, no start function,
no tables, at most one wasm32 linear memory).
-/
structure Module where
  memory : Option MemorySpec := none
  globals : Array Global := #[]
  funcs : Array Func := #[]
  data : List DataSegment := []
  exports : List Export := []
  deriving Repr, BEq

namespace Module

def findExport (m : Module) (name : String) : Option ExportKind :=
  (m.exports.find? (fun e => e.name == name)).map (·.kind)

def findExportFunc (m : Module) (name : String) : Option (Nat × Func) := do
  match m.findExport name with
  | some (.func idx) =>
    let f ← m.funcs[idx]?
    some (idx, f)
  | _ => none

end Module

end QipWasm

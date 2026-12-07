import QipWasm.Syntax

/-!
# Integer Numeric Operations

Exact WebAssembly Core 2.0 semantics for `i32` and `i64` arithmetic, bitwise,
shift/rotate, comparison, and conversion operations over `BitVec 32` and
`BitVec 64`.
-/

namespace QipWasm

/-- Traps that numeric operations can produce. -/
inductive NumericTrap where
  | divideByZero
  | integerOverflow
  deriving DecidableEq, Repr, BEq

namespace Numeric

/-- Count leading zero bits in a `w`-bit vector (`clz`). -/
def clz {w : Nat} (x : BitVec w) : BitVec w :=
  let rec go : Nat → Nat
    | 0 => 0
    | k + 1 =>
      if x.getLsbD k then 0 else 1 + go k
  BitVec.ofNat w (go w)

/-- Count trailing zero bits in a `w`-bit vector (`ctz`). -/
def ctz {w : Nat} (x : BitVec w) : BitVec w :=
  let rec go : Nat → Nat → Nat
    | 0, _ => 0
    | rem + 1, i =>
      if x.getLsbD i then 0 else 1 + go rem (i + 1)
  BitVec.ofNat w (go w 0)

/-- Count set bits in a `w`-bit vector (`popcnt`). -/
def popcnt {w : Nat} (x : BitVec w) : BitVec w :=
  let rec go : Nat → Nat
    | 0 => 0
    | k + 1 => (if x.getLsbD k then 1 else 0) + go k
  BitVec.ofNat w (go w)

/-- Signed division truncated toward zero with exact Wasm trap rules. -/
def divS {w : Nat} (a b : BitVec w) : Except NumericTrap (BitVec w) :=
  if b == 0 then
    .error .divideByZero
  else if a == BitVec.intMin w && b == BitVec.allOnes w then
    .error .integerOverflow
  else
    .ok (BitVec.ofInt w (Int.tdiv a.toInt b.toInt))

/-- Unsigned division with Wasm divide-by-zero trap. -/
def divU {w : Nat} (a b : BitVec w) : Except NumericTrap (BitVec w) :=
  if b == 0 then
    .error .divideByZero
  else
    .ok (a / b)

/--
Signed remainder matching truncated-toward-zero division.
Traps on division by zero; returns `0` for `INT_MIN % -1` per the Wasm spec.
-/
def remS {w : Nat} (a b : BitVec w) : Except NumericTrap (BitVec w) :=
  if b == 0 then
    .error .divideByZero
  else if a == BitVec.intMin w && b == BitVec.allOnes w then
    .ok 0
  else
    .ok (BitVec.ofInt w (Int.tmod a.toInt b.toInt))

/-- Unsigned remainder with Wasm divide-by-zero trap. -/
def remU {w : Nat} (a b : BitVec w) : Except NumericTrap (BitVec w) :=
  if b == 0 then
    .error .divideByZero
  else
    .ok (a % b)

/-- Evaluate an `i32` unary operation. -/
def evalI32Un (op : I32UnOp) (x : BitVec 32) : BitVec 32 :=
  match op with
  | .clz => clz x
  | .ctz => ctz x
  | .popcnt => popcnt x
  | .extend8_s => (x.truncate 8).signExtend 32
  | .extend16_s => (x.truncate 16).signExtend 32

/-- Evaluate an `i64` unary operation. -/
def evalI64Un (op : I64UnOp) (x : BitVec 64) : BitVec 64 :=
  match op with
  | .clz => clz x
  | .ctz => ctz x
  | .popcnt => popcnt x
  | .extend8_s => (x.truncate 8).signExtend 64
  | .extend16_s => (x.truncate 16).signExtend 64
  | .extend32_s => (x.truncate 32).signExtend 64

/-- Evaluate a `w`-bit integer comparison (`i32` or `i64`). -/
def evalIRel {w : Nat} (op : IRelOp) (a b : BitVec w) : Bool :=
  match op with
  | .eq => a == b
  | .ne => a != b
  | .lt_s => a.slt b
  | .lt_u => a.ult b
  | .gt_s => b.slt a
  | .gt_u => b.ult a
  | .le_s => a.sle b
  | .le_u => a.ule b
  | .ge_s => b.sle a
  | .ge_u => b.ule a

/-- Evaluate a `w`-bit integer binary operation (`i32` or `i64`). -/
def evalIBin {w : Nat} (op : IBinOp) (a b : BitVec w) : Except NumericTrap (BitVec w) :=
  match op with
  | .add => .ok (a + b)
  | .sub => .ok (a - b)
  | .mul => .ok (a * b)
  | .div_s => divS a b
  | .div_u => divU a b
  | .rem_s => remS a b
  | .rem_u => remU a b
  | .and => .ok (a &&& b)
  | .or => .ok (a ||| b)
  | .xor => .ok (a ^^^ b)
  | .shl => .ok (a <<< (b.toNat % w))
  | .shr_s => .ok (a.sshiftRight (b.toNat % w))
  | .shr_u => .ok (a >>> (b.toNat % w))
  | .rotl => .ok (a.rotateLeft (b.toNat % w))
  | .rotr => .ok (a.rotateRight (b.toNat % w))

end Numeric

end QipWasm

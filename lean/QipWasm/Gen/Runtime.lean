import QipWasm.Eval

/-!
# Runtime for Wasm-to-Lean Generated Code

Support definitions used by the Lean code that `QipWasm.ToLean` generates from
`.wasm` modules. Each Wasm function becomes an ordinary Lean definition in the
monad `M G` (state = linear memory + the module's mutable globals `G`, errors =
Wasm trap or fuel exhaustion).

Structured control flow is expressed with three combinators:

- `seq x k`  — run `x`; on normal fall-through continue with `k`, otherwise
  propagate the branch outward.
- `block x`  — the Wasm label of a `block`/`if`/function body: `br 0` targeting
  it becomes fall-through and deeper branches decrease by one.
- `loop fuel l body` — the Wasm label of a `loop`: `br 0` re-runs `body`
  (consuming one unit of fuel), fall-through leaves the loop.

Locals live in a per-function structure `L` threaded through `Exit L`, so the
generated code is total (only `loop` recurses, structurally on `fuel`).

Loads, stores, and numeric traps reuse the interpreter's own definitions
(`Eval.evalLoad`, `Eval.evalStore`, `Numeric.*`) so both sides share semantics.
-/

namespace QipWasm.Gen

/-- Why a generated function stopped abnormally. -/
inductive Error where
  | trap (t : Trap)
  | outOfFuel
  deriving DecidableEq, Repr, BEq

/-- Machine state for generated code: linear memory plus mutable globals `G`. -/
structure Machine (G : Type) where
  mem : Memory
  globals : G

/-- Monad for generated Wasm functions. -/
abbrev M (G : Type) := StateT (Machine G) (Except Error)

/-- How a structured region finished: fell off its end, or branched to an enclosing label. -/
inductive Exit (L : Type) where
  | fall (l : L)
  | br (depth : Nat) (l : L)

namespace Exit

/-- Locals carried by an exit, regardless of how it was reached. -/
def locals {L : Type} : Exit L → L
  | .fall l => l
  | .br _ l => l

end Exit

variable {G L α : Type}

/-- Sequence: continue with `k` only if `x` fell through. -/
@[inline] def seq (x : M G (Exit L)) (k : L → M G (Exit L)) : M G (Exit L) := do
  match ← x with
  | .fall l => k l
  | .br n l => pure (.br n l)

/-- Label of a `block`, `if`, or function body. -/
@[inline] def block (x : M G (Exit L)) : M G (Exit L) := do
  match ← x with
  | .fall l => pure (.fall l)
  | .br 0 l => pure (.fall l)
  | .br (n + 1) l => pure (.br n l)

/-- Label of a `loop`: `br 0` restarts the body, consuming one unit of fuel. -/
def loop (fuel : Nat) (l : L) (body : L → M G (Exit L)) : M G (Exit L) :=
  match fuel with
  | 0 => throw .outOfFuel
  | fuel' + 1 => do
    match ← body l with
    | .fall l' => pure (.fall l')
    | .br 0 l' => loop fuel' l' body
    | .br (n + 1) l' => pure (.br n l')

/-- Raise a Wasm trap. -/
@[inline] def trap (t : Trap) : M G α := throw (.trap t)

/-- Lift a numeric operation that may trap (`div`/`rem`). -/
@[inline] def num (x : Except NumericTrap α) : M G α :=
  match x with
  | .ok v => pure v
  | .error .divideByZero => trap .divideByZero
  | .error .integerOverflow => trap .integerOverflow

/-- Wasm boolean result (`i32` 1 or 0), identical to `Val.ofBool`. -/
@[inline] def bool32 (b : Bool) : BitVec 32 := if b then 1#32 else 0#32

def loadI32 (op : LoadOp) (offset : Nat) (addr : BitVec 32) : M G (BitVec 32) := do
  match Eval.evalLoad op { offset := offset } addr (← get).mem with
  | .ok (.i32 v) => pure v
  | .ok (.i64 _) => trap .typeMismatch
  | .error t => trap t

def loadI64 (op : LoadOp) (offset : Nat) (addr : BitVec 32) : M G (BitVec 64) := do
  match Eval.evalLoad op { offset := offset } addr (← get).mem with
  | .ok (.i64 v) => pure v
  | .ok (.i32 _) => trap .typeMismatch
  | .error t => trap t

def storeVal (op : StoreOp) (offset : Nat) (addr : BitVec 32) (v : Val) : M G Unit := do
  let m ← get
  match Eval.evalStore op { offset := offset } addr v m.mem with
  | .ok mem' => set { m with mem := mem' }
  | .error t => trap t

@[inline] def storeI32 (op : StoreOp) (offset : Nat) (addr v : BitVec 32) : M G Unit :=
  storeVal op offset addr (.i32 v)

@[inline] def storeI64 (op : StoreOp) (offset : Nat) (addr : BitVec 32) (v : BitVec 64) : M G Unit :=
  storeVal op offset addr (.i64 v)

def memorySize : M G (BitVec 32) := do
  pure (BitVec.ofNat 32 (← get).mem.pages)

def memoryCopy (dst src len : BitVec 32) : M G Unit := do
  let m ← get
  match m.mem.copy dst.toNat src.toNat len.toNat with
  | some mem' => set { m with mem := mem' }
  | none => trap .outOfBoundsMemory

def memoryFill (dst val len : BitVec 32) : M G Unit := do
  let m ← get
  match m.mem.fill dst.toNat (UInt8.ofNat (val.toNat % 256)) len.toNat with
  | some mem' => set { m with mem := mem' }
  | none => trap .outOfBoundsMemory

@[inline] def getGlobals : M G G := do
  pure (← get).globals

@[inline] def getGlobal (f : G → α) : M G α := do
  pure (f (← get).globals)

@[inline] def modifyGlobals (f : G → G) : M G Unit :=
  modify fun m => { m with globals := f m.globals }

/--
A generated module packaged for dynamic use: call function `funcIdx` with
`args` on an interpreter `Instance` (same memory and globals representation),
returning results and the updated instance.
-/
structure Compiled where
  invoke : (fuel funcIdx : Nat) → List Val → Instance → Except Error (List Val × Instance)

end QipWasm.Gen

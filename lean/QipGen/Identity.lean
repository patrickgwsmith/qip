import QipWasm.Gen.Runtime

/-!
# Generated from `bytes/identity.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Identity

open QipWasm QipWasm.Gen

/-- Mutable globals (immutable globals are inlined as constants). -/
structure Globals where
  u : Unit := ()

abbrev M := Gen.M Globals

/-- Locals of Wasm function 0. -/
structure F0 where
  r0 : BitVec 32 := 0#32

@[inline] def F0.set_r0 (L : F0) (v : BitVec 32) : F0 := { L with r0 := v }

/-- Wasm function 0 (export `input_ptr`). -/
def f0 (fuel : Nat) : M (BitVec 32) :=
  let L : F0 := {}
  bind (block (
    pure (.fall (L.set_r0 (0#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 1. -/
structure F1 where
  r0 : BitVec 32 := 0#32

@[inline] def F1.set_r0 (L : F1) (v : BitVec 32) : F1 := { L with r0 := v }

/-- Wasm function 1 (export `input_bytes_cap`). -/
def f1 (fuel : Nat) : M (BitVec 32) :=
  let L : F1 := {}
  bind (block (
    pure (.fall (L.set_r0 (67108864#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 2. -/
structure F2 where
  r0 : BitVec 32 := 0#32

@[inline] def F2.set_r0 (L : F2) (v : BitVec 32) : F2 := { L with r0 := v }

/-- Wasm function 2 (export `output_bytes_cap`). -/
def f2 (fuel : Nat) : M (BitVec 32) :=
  let L : F2 := {}
  bind (block (
    pure (.fall (L.set_r0 (67108864#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  l0 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 64) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `render`). -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 64 := s0.zeroExtend 64
    pure (.fall (L.set_r0 s1)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_bytes_cap := @f1
abbrev output_bytes_cap := @f2
abbrev render := @f3
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [.i32 a0] => do let r ← f3 fuel a0; pure [.i64 r]
  | _, _ => trap .invalidIndex

/-- Read mutable globals from the interpreter's representation. -/
def Globals.ofArray (gs : Array GlobalInstance) : Option Globals := do
  pure {}

/-- Write mutable globals back into the interpreter's representation. -/
def Globals.writeBack (g : Globals) (gs : Array GlobalInstance) : Array GlobalInstance :=
  gs

/-- This module packaged for use on interpreter `Instance`s. -/
def compiled : Gen.Compiled where
  invoke fuel idx args inst := do
    let some g := Globals.ofArray inst.globals | throw (.trap .typeMismatch)
    let mach : Gen.Machine Globals := { mem := inst.mem.getD (Memory.empty 0), globals := g }
    let (res, mach') ← (callIdx fuel idx args).run mach
    pure (res, { inst with mem := inst.mem.map (fun _ => mach'.mem),
                           globals := Globals.writeBack mach'.globals inst.globals })

end QipGen.Identity

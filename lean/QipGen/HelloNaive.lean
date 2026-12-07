import QipWasm.Gen.Runtime

/-!
# Generated from `text/hello-naive.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.HelloNaive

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
    pure (.fall (L.set_r0 (65536#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 1. -/
structure F1 where
  r0 : BitVec 32 := 0#32

@[inline] def F1.set_r0 (L : F1) (v : BitVec 32) : F1 := { L with r0 := v }

/-- Wasm function 1 (export `input_utf8_cap`). -/
def f1 (fuel : Nat) : M (BitVec 32) :=
  let L : F1 := {}
  bind (block (
    pure (.fall (L.set_r0 (65529#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 2. -/
structure F2 where
  r0 : BitVec 32 := 0#32

@[inline] def F2.set_r0 (L : F2) (v : BitVec 32) : F2 := { L with r0 := v }

/-- Wasm function 2 (export `output_utf8_cap`). -/
def f2 (fuel : Nat) : M (BitVec 32) :=
  let L : F2 := {}
  bind (block (
    pure (.fall (L.set_r0 (65536#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_l1 (L : F3) (v : BitVec 32) : F3 := { L with l1 := v }
@[inline] def F3.set_l2 (L : F3) (v : BitVec 32) : F3 := { L with l2 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3. -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := (131072#32) + (0#32)
    bind (storeI32 .i32Store8 0 s0 (72#32)) fun () =>
    let s1 : BitVec 32 := (131072#32) + (1#32)
    bind (storeI32 .i32Store8 0 s1 (101#32)) fun () =>
    let s2 : BitVec 32 := (131072#32) + (2#32)
    bind (storeI32 .i32Store8 0 s2 (108#32)) fun () =>
    let s3 : BitVec 32 := (131072#32) + (3#32)
    bind (storeI32 .i32Store8 0 s3 (108#32)) fun () =>
    let s4 : BitVec 32 := (131072#32) + (4#32)
    bind (storeI32 .i32Store8 0 s4 (111#32)) fun () =>
    let s5 : BitVec 32 := (131072#32) + (5#32)
    bind (storeI32 .i32Store8 0 s5 (44#32)) fun () =>
    let s6 : BitVec 32 := (131072#32) + (6#32)
    bind (storeI32 .i32Store8 0 s6 (32#32)) fun () =>
    let s7 : BitVec 32 := L.l0
    let s8 : BitVec 32 := bool32 ((0#32).ult s7)
    seq (block (if s8 != 0#32 then
          let L := L.set_l1 (0#32)
          let L := L.set_l2 (7#32)
          seq (block (
              seq (loop fuel L fun L =>
                  let s9 : BitVec 32 := L.l1
                  let s10 : BitVec 32 := L.l0
                  let s11 : BitVec 32 := bool32 (s10.ule s9)
                  if s11 != 0#32 then pure (.br 1 L) else
                  let s12 : BitVec 32 := L.l2
                  let s13 : BitVec 32 := (131072#32) + s12
                  let s14 : BitVec 32 := L.l1
                  let s15 : BitVec 32 := (65536#32) + s14
                  bind (loadI32 .i32Load8_u 0 s15) fun (s16 : BitVec 32) =>
                  bind (storeI32 .i32Store8 0 s13 s16) fun () =>
                  let s17 : BitVec 32 := L.l1
                  let s18 : BitVec 32 := s17 + (1#32)
                  let L := L.set_l1 s18
                  let s19 : BitVec 32 := L.l2
                  let s20 : BitVec 32 := s19 + (1#32)
                  let L := L.set_l2 s20
                  pure (.br 0 L)) fun L =>
              pure (.fall L))) fun L =>
          pure (.fall L)
        else
          let s21 : BitVec 32 := (131072#32) + (7#32)
          bind (storeI32 .i32Store8 0 s21 (87#32)) fun () =>
          let s22 : BitVec 32 := (131072#32) + (8#32)
          bind (storeI32 .i32Store8 0 s22 (111#32)) fun () =>
          let s23 : BitVec 32 := (131072#32) + (9#32)
          bind (storeI32 .i32Store8 0 s23 (114#32)) fun () =>
          let s24 : BitVec 32 := (131072#32) + (10#32)
          bind (storeI32 .i32Store8 0 s24 (108#32)) fun () =>
          let s25 : BitVec 32 := (131072#32) + (11#32)
          bind (storeI32 .i32Store8 0 s25 (100#32)) fun () =>
          let L := L.set_l2 (12#32)
          pure (.fall L))) fun L =>
    let s26 : BitVec 32 := L.l2
    pure (.fall (L.set_r0 s26)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_r0 (L : F4) (v : BitVec 64) : F4 := { L with r0 := v }

/-- Wasm function 4 (export `render`). -/
def f4 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F4 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 64 := (131072#32).zeroExtend 64
    let s1 : BitVec 64 := s0 <<< ((32#64).toNat % 64)
    let s2 : BitVec 32 := L.l0
    bind (f3 fuel s2) fun (s3 : BitVec 32) =>
    let s4 : BitVec 64 := s3.zeroExtend 64
    let s5 : BitVec 64 := s1 ||| s4
    pure (.fall (L.set_r0 s5)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_utf8_cap := @f1
abbrev output_utf8_cap := @f2
abbrev render := @f4
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [.i32 a0] => do let r ← f3 fuel a0; pure [.i32 r]
  | 4, [.i32 a0] => do let r ← f4 fuel a0; pure [.i64 r]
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

end QipGen.HelloNaive

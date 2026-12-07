import QipWasm.Gen.Runtime

/-!
# Generated from `text/wc.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Wc

open QipWasm QipWasm.Gen

/-- Mutable globals (immutable globals are inlined as constants). -/
structure Globals where
  g0 : BitVec 32 := (1048576#32)

abbrev M := Gen.M Globals

/-- Locals of Wasm function 0. -/
structure F0 where
  r0 : BitVec 32 := 0#32

@[inline] def F0.set_r0 (L : F0) (v : BitVec 32) : F0 := { L with r0 := v }

/-- Wasm function 0 (export `input_ptr`). -/
def f0 (fuel : Nat) : M (BitVec 32) :=
  let L : F0 := {}
  bind (block (
    pure (.fall (L.set_r0 (1048576#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 1. -/
structure F1 where
  r0 : BitVec 32 := 0#32

@[inline] def F1.set_r0 (L : F1) (v : BitVec 32) : F1 := { L with r0 := v }

/-- Wasm function 1 (export `input_utf8_cap`). -/
def f1 (fuel : Nat) : M (BitVec 32) :=
  let L : F1 := {}
  bind (block (
    pure (.fall (L.set_r0 (4194304#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 2. -/
structure F2 where
  r0 : BitVec 32 := 0#32

@[inline] def F2.set_r0 (L : F2) (v : BitVec 32) : F2 := { L with r0 := v }

/-- Wasm function 2 (export `output_utf8_cap`). -/
def f2 (fuel : Nat) : M (BitVec 32) :=
  let L : F2 := {}
  bind (block (
    pure (.fall (L.set_r0 (128#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 64 := 0#64
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 64 := 0#64
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_l1 (L : F4) (v : BitVec 64) : F4 := { L with l1 := v }
@[inline] def F4.set_l2 (L : F4) (v : BitVec 32) : F4 := { L with l2 := v }
@[inline] def F4.set_l3 (L : F4) (v : BitVec 32) : F4 := { L with l3 := v }
@[inline] def F4.set_l4 (L : F4) (v : BitVec 64) : F4 := { L with l4 := v }
@[inline] def F4.set_l5 (L : F4) (v : BitVec 32) : F4 := { L with l5 := v }
@[inline] def F4.set_l6 (L : F4) (v : BitVec 32) : F4 := { L with l6 := v }

/-- Wasm function 4. -/
def f4 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 64) : M (Unit) :=
  let L : F4 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (32#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            let s2 : BitVec 64 := L.l1
            let s3 : BitVec 32 := bool32 (s2 == 0#64)
            if s3 != 0#32 then pure (.br 0 L) else
            let L := L.set_l3 (0#32)
            seq (loop fuel L fun L =>
                let s4 : BitVec 64 := L.l1
                let s5 : BitVec 32 := bool32 (s4 == 0#64)
                if s5 != 0#32 then pure (.br 2 L) else
                let s6 : BitVec 32 := L.l2
                let s7 : BitVec 32 := s6 + (12#32)
                let s8 : BitVec 32 := L.l3
                let s9 : BitVec 32 := s7 + s8
                let s10 : BitVec 64 := L.l1
                let s11 : BitVec 64 := L.l1
                bind (num (Numeric.divU s11 (10#64))) fun (s12 : BitVec 64) =>
                let L := L.set_l4 s12
                let s13 : BitVec 64 := s12 * (10#64)
                let s14 : BitVec 64 := s10 - s13
                let s15 : BitVec 32 := s14.truncate 32
                let s16 : BitVec 32 := s15 ||| (48#32)
                bind (storeI32 .i32Store8 0 s9 s16) fun () =>
                let s17 : BitVec 32 := L.l3
                let s18 : BitVec 32 := s17 + (1#32)
                let L := L.set_l3 s18
                let s19 : BitVec 64 := L.l4
                let L := L.set_l1 s19
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s20 : BitVec 32 := L.l2
        bind (storeI32 .i32Store8 12 s20 (48#32)) fun () =>
        let L := L.set_l3 (1#32)
        pure (.fall L))) fun L =>
    let s21 : BitVec 32 := L.l3
    let s22 : BitVec 32 := L.l3
    let s23 : BitVec 32 := bool32 (s22.ult (8#32))
    let s24 : BitVec 32 := if s23 != 0#32 then s21 else (8#32)
    let s25 : BitVec 32 := s24 + (4294967288#32)
    let L := L.set_l5 s25
    seq (block (
        seq (block (
            seq (loop fuel L fun L =>
                seq (block (
                    let s26 : BitVec 32 := L.l5
                    if s26 != 0#32 then pure (.br 0 L) else
                    let s27 : BitVec 32 := L.l2
                    let s28 : BitVec 32 := s27 + (12#32)
                    let s29 : BitVec 32 := s28 + (4294967295#32)
                    let L := L.set_l6 s29
                    seq (loop fuel L fun L =>
                        let s30 : BitVec 32 := L.l3
                        let s31 : BitVec 32 := bool32 (s30 == 0#32)
                        if s31 != 0#32 then pure (.br 3 L) else
                        let s32 : BitVec 32 := L.l0
                        bind (loadI32 .i32Load 0 s32) fun (s33 : BitVec 32) =>
                        let L := L.set_l5 s33
                        let s34 : BitVec 32 := bool32 ((128#32).ule s33)
                        if s34 != 0#32 then pure (.br 4 L) else
                        let s35 : BitVec 32 := L.l5
                        let s36 : BitVec 32 := s35 + (5242880#32)
                        let s37 : BitVec 32 := L.l6
                        let s38 : BitVec 32 := L.l3
                        let s39 : BitVec 32 := s37 + s38
                        bind (loadI32 .i32Load8_u 0 s39) fun (s40 : BitVec 32) =>
                        bind (storeI32 .i32Store8 0 s36 s40) fun () =>
                        let s41 : BitVec 32 := L.l0
                        let s42 : BitVec 32 := L.l0
                        bind (loadI32 .i32Load 0 s42) fun (s43 : BitVec 32) =>
                        let s44 : BitVec 32 := s43 + (1#32)
                        bind (storeI32 .i32Store 0 s41 s44) fun () =>
                        let s45 : BitVec 32 := L.l3
                        let s46 : BitVec 32 := s45 + (4294967295#32)
                        let L := L.set_l3 s46
                        pure (.br 0 L)) fun L =>
                    pure (.fall L))) fun L =>
                let s47 : BitVec 32 := L.l0
                bind (loadI32 .i32Load 0 s47) fun (s48 : BitVec 32) =>
                let L := L.set_l6 s48
                let s49 : BitVec 32 := bool32 ((128#32).ule s48)
                if s49 != 0#32 then pure (.br 2 L) else
                let s50 : BitVec 32 := L.l6
                let s51 : BitVec 32 := s50 + (5242880#32)
                bind (storeI32 .i32Store8 0 s51 (32#32)) fun () =>
                let s52 : BitVec 32 := L.l0
                let s53 : BitVec 32 := L.l0
                bind (loadI32 .i32Load 0 s53) fun (s54 : BitVec 32) =>
                let s55 : BitVec 32 := s54 + (1#32)
                bind (storeI32 .i32Store 0 s52 s55) fun () =>
                let s56 : BitVec 32 := L.l5
                let s57 : BitVec 32 := s56 + (1#32)
                let L := L.set_l5 s57
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s58 : BitVec 32 := L.l2
        let s59 : BitVec 32 := s58 + (32#32)
        bind (modifyGlobals fun g => { g with g0 := s59 }) fun () =>
        pure (.br 1 L))) fun L =>
    trap .explicitUnreachable)) fun e =>
  pure ()

/-- Locals of Wasm function 3. -/
structure F3 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 64 := 0#64
  l4 : BitVec 32 := 0#32
  l5 : BitVec 64 := 0#64
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_l1 (L : F3) (v : BitVec 32) : F3 := { L with l1 := v }
@[inline] def F3.set_l2 (L : F3) (v : BitVec 32) : F3 := { L with l2 := v }
@[inline] def F3.set_l3 (L : F3) (v : BitVec 64) : F3 := { L with l3 := v }
@[inline] def F3.set_l4 (L : F3) (v : BitVec 32) : F3 := { L with l4 := v }
@[inline] def F3.set_l5 (L : F3) (v : BitVec 64) : F3 := { L with l5 := v }
@[inline] def F3.set_l6 (L : F3) (v : BitVec 32) : F3 := { L with l6 := v }
@[inline] def F3.set_l7 (L : F3) (v : BitVec 32) : F3 := { L with l7 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 64) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `render`). -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l1 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l0
    let s3 : BitVec 32 := L.l0
    let s4 : BitVec 32 := bool32 (s3.ult (4194304#32))
    let s5 : BitVec 32 := if s4 != 0#32 then s2 else (4194304#32)
    let L := L.set_l2 s5
    let L := L.set_l3 (0#64)
    let L := L.set_l0 (0#32)
    let L := L.set_l4 (1#32)
    let L := L.set_l5 (0#64)
    seq (block (
        seq (loop fuel L fun L =>
            let s6 : BitVec 32 := L.l2
            let s7 : BitVec 32 := L.l0
            let s8 : BitVec 32 := bool32 (s6 == s7)
            if s8 != 0#32 then pure (.br 1 L) else
            let s9 : BitVec 64 := L.l3
            let s10 : BitVec 32 := L.l4
            let s11 : BitVec 32 := L.l0
            let s12 : BitVec 32 := s11 + (1048576#32)
            bind (loadI32 .i32Load8_u 0 s12) fun (s13 : BitVec 32) =>
            let L := L.set_l6 s13
            let s14 : BitVec 32 := bool32 (s13 == (32#32))
            let s15 : BitVec 32 := L.l6
            let s16 : BitVec 32 := s15 + (4294967287#32)
            let s17 : BitVec 32 := s16 &&& (255#32)
            let s18 : BitVec 32 := bool32 (s17.ult (5#32))
            let s19 : BitVec 32 := s14 ||| s18
            let L := L.set_l7 s19
            let s20 : BitVec 32 := s19 ^^^ (1#32)
            let s21 : BitVec 32 := s10 &&& s20
            let s22 : BitVec 64 := s21.zeroExtend 64
            let s23 : BitVec 64 := s9 + s22
            let L := L.set_l3 s23
            let s24 : BitVec 32 := L.l0
            let s25 : BitVec 32 := s24 + (1#32)
            let L := L.set_l0 s25
            let s26 : BitVec 64 := L.l5
            let s27 : BitVec 32 := L.l6
            let s28 : BitVec 32 := bool32 (s27 == (10#32))
            let s29 : BitVec 64 := s28.zeroExtend 64
            let s30 : BitVec 64 := s26 + s29
            let L := L.set_l5 s30
            let s31 : BitVec 32 := L.l7
            let L := L.set_l4 s31
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s32 : BitVec 32 := L.l1
    bind (storeI32 .i32Store 12 s32 (0#32)) fun () =>
    let s33 : BitVec 32 := L.l1
    let s34 : BitVec 32 := s33 + (12#32)
    let s35 : BitVec 64 := L.l5
    bind (f4 fuel s34 s35) fun () =>
    let s36 : BitVec 32 := L.l1
    let s37 : BitVec 32 := s36 + (12#32)
    let s38 : BitVec 64 := L.l3
    bind (f4 fuel s37 s38) fun () =>
    let s39 : BitVec 32 := L.l1
    let s40 : BitVec 32 := s39 + (12#32)
    let s41 : BitVec 32 := L.l2
    let s42 : BitVec 64 := s41.zeroExtend 64
    bind (f4 fuel s40 s42) fun () =>
    let s43 : BitVec 32 := L.l1
    bind (loadI64 .i64Load32_u 12 s43) fun (s44 : BitVec 64) =>
    let L := L.set_l3 s44
    let s45 : BitVec 32 := L.l1
    let s46 : BitVec 32 := s45 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s46 }) fun () =>
    let s47 : BitVec 64 := L.l3
    let s48 : BitVec 64 := (5242880#32).zeroExtend 64
    let s49 : BitVec 64 := s48 &&& (2147483647#64)
    let s50 : BitVec 64 := s49 <<< ((32#64).toNat % 64)
    let s51 : BitVec 64 := s47 ||| s50
    pure (.fall (L.set_r0 s51)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_utf8_cap := @f1
abbrev output_utf8_cap := @f2
abbrev render := @f3
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [.i32 a0] => do let r ← f3 fuel a0; pure [.i64 r]
  | 4, [.i32 a0, .i64 a1] => do f4 fuel a0 a1; pure []
  | _, _ => trap .invalidIndex

/-- Read mutable globals from the interpreter's representation. -/
def Globals.ofArray (gs : Array GlobalInstance) : Option Globals := do
  let .i32 g0 := (← gs[0]?).value | none
  pure { g0 := g0 }

/-- Write mutable globals back into the interpreter's representation. -/
def Globals.writeBack (g : Globals) (gs : Array GlobalInstance) : Array GlobalInstance :=
  gs
    |>.modify 0 (fun x => { x with value := .i32 g.g0 })

/-- This module packaged for use on interpreter `Instance`s. -/
def compiled : Gen.Compiled where
  invoke fuel idx args inst := do
    let some g := Globals.ofArray inst.globals | throw (.trap .typeMismatch)
    let mach : Gen.Machine Globals := { mem := inst.mem.getD (Memory.empty 0), globals := g }
    let (res, mach') ← (callIdx fuel idx args).run mach
    pure (res, { inst with mem := inst.mem.map (fun _ => mach'.mem),
                           globals := Globals.writeBack mach'.globals inst.globals })

end QipGen.Wc

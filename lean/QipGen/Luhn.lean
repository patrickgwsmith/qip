import QipWasm.Gen.Runtime

/-!
# Generated from `text/luhn.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Luhn

open QipWasm QipWasm.Gen

/-- Mutable globals (immutable globals are inlined as constants). -/
structure Globals where
  g4 : BitVec 32 := (4294967295#32)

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
    pure (.fall (L.set_r0 (65536#32))))) fun e =>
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
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `failure_modes_per_input_offset`). -/
def f3 (fuel : Nat) : M (BitVec 32) :=
  let L : F3 := {}
  bind (block (
    pure (.fall (L.set_r0 (1#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4. -/
def f4 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F4 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    bind (modifyGlobals fun g => { g with g4 := s0 }) fun () =>
    pure (.fall (L.set_r0 (0#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 5. -/
structure F5 where
  l0 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F5.set_l0 (L : F5) (v : BitVec 32) : F5 := { L with l0 := v }
@[inline] def F5.set_r0 (L : F5) (v : BitVec 32) : F5 := { L with r0 := v }

/-- Wasm function 5. -/
def f5 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F5 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 32 := bool32 (s0 == (32#32))
    let s2 : BitVec 32 := L.l0
    let s3 : BitVec 32 := bool32 (s2 == (9#32))
    let s4 : BitVec 32 := L.l0
    let s5 : BitVec 32 := bool32 (s4 == (10#32))
    let s6 : BitVec 32 := L.l0
    let s7 : BitVec 32 := bool32 (s6 == (12#32))
    let s8 : BitVec 32 := L.l0
    let s9 : BitVec 32 := bool32 (s8 == (13#32))
    let s10 : BitVec 32 := s7 ||| s9
    let s11 : BitVec 32 := s5 ||| s10
    let s12 : BitVec 32 := s3 ||| s11
    let s13 : BitVec 32 := s1 ||| s12
    pure (.fall (L.set_r0 s13)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 6. -/
structure F6 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  l8 : BitVec 32 := 0#32
  l9 : BitVec 32 := 0#32
  t0 : BitVec 64 := 0#64
  r0 : BitVec 64 := 0#64

@[inline] def F6.set_l0 (L : F6) (v : BitVec 32) : F6 := { L with l0 := v }
@[inline] def F6.set_l1 (L : F6) (v : BitVec 32) : F6 := { L with l1 := v }
@[inline] def F6.set_l2 (L : F6) (v : BitVec 32) : F6 := { L with l2 := v }
@[inline] def F6.set_l3 (L : F6) (v : BitVec 32) : F6 := { L with l3 := v }
@[inline] def F6.set_l4 (L : F6) (v : BitVec 32) : F6 := { L with l4 := v }
@[inline] def F6.set_l5 (L : F6) (v : BitVec 32) : F6 := { L with l5 := v }
@[inline] def F6.set_l6 (L : F6) (v : BitVec 32) : F6 := { L with l6 := v }
@[inline] def F6.set_l7 (L : F6) (v : BitVec 32) : F6 := { L with l7 := v }
@[inline] def F6.set_l8 (L : F6) (v : BitVec 32) : F6 := { L with l8 := v }
@[inline] def F6.set_l9 (L : F6) (v : BitVec 32) : F6 := { L with l9 := v }
@[inline] def F6.set_t0 (L : F6) (v : BitVec 64) : F6 := { L with t0 := v }
@[inline] def F6.set_r0 (L : F6) (v : BitVec 64) : F6 := { L with r0 := v }

/-- Wasm function 6 (export `render`). -/
def f6 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F6 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 32 := bool32 ((65536#32).ult s0)
    seq (block (if s1 != 0#32 then
          trap .explicitUnreachable
        else
          pure (.fall L))) fun L =>
    bind (modifyGlobals fun g => { g with g4 := (4294967295#32) }) fun () =>
    seq (block (
        let s2 : BitVec 32 := L.l0
        let s3 : BitVec 32 := bool32 (s2 == 0#32)
        seq (block (if s3 != 0#32 then
              bind (f4 fuel (0#32)) fun (s4 : BitVec 32) =>
              let L := L.set_l4 s4
              pure (.br 1 L)
            else
              pure (.fall L))) fun L =>
        seq (block (
            seq (loop fuel L fun L =>
                let s5 : BitVec 32 := L.l1
                let s6 : BitVec 32 := L.l0
                let s7 : BitVec 32 := bool32 (s6.ule s5)
                if s7 != 0#32 then pure (.br 1 L) else
                let s8 : BitVec 32 := L.l1
                let s9 : BitVec 32 := (65536#32) + s8
                bind (loadI32 .i32Load8_u 0 s9) fun (s10 : BitVec 32) =>
                let L := L.set_l5 s10
                let s11 : BitVec 32 := L.l5
                bind (f5 fuel s11) fun (s12 : BitVec 32) =>
                let s13 : BitVec 32 := bool32 (s12 == 0#32)
                if s13 != 0#32 then pure (.br 1 L) else
                let s14 : BitVec 32 := L.l1
                let s15 : BitVec 32 := s14 + (1#32)
                let L := L.set_l1 s15
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s16 : BitVec 32 := L.l0
        let L := L.set_l2 s16
        seq (block (
            seq (loop fuel L fun L =>
                let s17 : BitVec 32 := L.l2
                let s18 : BitVec 32 := L.l1
                let s19 : BitVec 32 := bool32 (s17.ule s18)
                if s19 != 0#32 then pure (.br 1 L) else
                let s20 : BitVec 32 := L.l2
                let s21 : BitVec 32 := s20 - (1#32)
                let s22 : BitVec 32 := (65536#32) + s21
                bind (loadI32 .i32Load8_u 0 s22) fun (s23 : BitVec 32) =>
                let L := L.set_l5 s23
                let s24 : BitVec 32 := L.l5
                bind (f5 fuel s24) fun (s25 : BitVec 32) =>
                let s26 : BitVec 32 := bool32 (s25 == 0#32)
                if s26 != 0#32 then pure (.br 1 L) else
                let s27 : BitVec 32 := L.l2
                let s28 : BitVec 32 := s27 - (1#32)
                let L := L.set_l2 s28
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s29 : BitVec 32 := L.l1
        let s30 : BitVec 32 := L.l2
        let s31 : BitVec 32 := bool32 (s30.ule s29)
        seq (block (if s31 != 0#32 then
              let s32 : BitVec 32 := L.l0
              bind (f4 fuel s32) fun (s33 : BitVec 32) =>
              let L := L.set_l4 s33
              pure (.br 1 L)
            else
              pure (.fall L))) fun L =>
        let s34 : BitVec 32 := L.l1
        let L := L.set_l3 s34
        seq (block (
            seq (loop fuel L fun L =>
                let s35 : BitVec 32 := L.l3
                let s36 : BitVec 32 := L.l2
                let s37 : BitVec 32 := bool32 (s36.ule s35)
                if s37 != 0#32 then pure (.br 1 L) else
                let s38 : BitVec 32 := L.l3
                let s39 : BitVec 32 := (65536#32) + s38
                bind (loadI32 .i32Load8_u 0 s39) fun (s40 : BitVec 32) =>
                let L := L.set_l5 s40
                let s41 : BitVec 32 := L.l5
                let s42 : BitVec 32 := bool32 (s41 != (32#32))
                let s43 : BitVec 32 := L.l5
                let s44 : BitVec 32 := bool32 (s43 != (45#32))
                let s45 : BitVec 32 := s42 &&& s44
                seq (block (if s45 != 0#32 then
                      let s46 : BitVec 32 := L.l5
                      let s47 : BitVec 32 := s46 - (48#32)
                      let L := L.set_l6 s47
                      let s48 : BitVec 32 := L.l6
                      let s49 : BitVec 32 := bool32 ((10#32).ule s48)
                      seq (block (if s49 != 0#32 then
                            let s50 : BitVec 32 := L.l3
                            bind (f4 fuel s50) fun (s51 : BitVec 32) =>
                            let L := L.set_l4 s51
                            pure (.br 4 L)
                          else
                            pure (.fall L))) fun L =>
                      let s52 : BitVec 32 := L.l4
                      let s53 : BitVec 32 := (131072#32) + s52
                      let s54 : BitVec 32 := L.l5
                      bind (storeI32 .i32Store8 0 s53 s54) fun () =>
                      let s55 : BitVec 32 := L.l6
                      let s56 : BitVec 32 := s55 <<< ((1#32).toNat % 32)
                      let s57 : BitVec 32 := L.l6
                      let s58 : BitVec 32 := bool32 ((4#32).ult s57)
                      let s59 : BitVec 32 := s58 * (9#32)
                      let s60 : BitVec 32 := s56 - s59
                      let L := L.set_l7 s60
                      let s61 : BitVec 32 := L.l4
                      let s62 : BitVec 32 := s61 &&& (1#32)
                      seq (block (if s62 != 0#32 then
                            let s63 : BitVec 32 := L.l8
                            let s64 : BitVec 32 := L.l6
                            let s65 : BitVec 32 := s63 + s64
                            let L := L.set_l8 s65
                            let s66 : BitVec 32 := L.l9
                            let s67 : BitVec 32 := L.l7
                            let s68 : BitVec 32 := s66 + s67
                            let L := L.set_l9 s68
                            pure (.fall L)
                          else
                            let s69 : BitVec 32 := L.l8
                            let s70 : BitVec 32 := L.l7
                            let s71 : BitVec 32 := s69 + s70
                            let L := L.set_l8 s71
                            let s72 : BitVec 32 := L.l9
                            let s73 : BitVec 32 := L.l6
                            let s74 : BitVec 32 := s72 + s73
                            let L := L.set_l9 s74
                            pure (.fall L))) fun L =>
                      let s75 : BitVec 32 := L.l4
                      let s76 : BitVec 32 := s75 + (1#32)
                      let L := L.set_l4 s76
                      pure (.fall L)
                    else
                      pure (.fall L))) fun L =>
                let s77 : BitVec 32 := L.l3
                let s78 : BitVec 32 := s77 + (1#32)
                let L := L.set_l3 s78
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s79 : BitVec 32 := L.l4
        let s80 : BitVec 32 := bool32 (s79.ult (2#32))
        seq (block (if s80 != 0#32 then
              let s81 : BitVec 32 := L.l0
              bind (f4 fuel s81) fun (s82 : BitVec 32) =>
              let L := L.set_l4 s82
              pure (.br 1 L)
            else
              pure (.fall L))) fun L =>
        let s83 : BitVec 32 := L.l9
        let s84 : BitVec 32 := L.l8
        let s85 : BitVec 32 := L.l4
        let s86 : BitVec 32 := s85 &&& (1#32)
        let s87 : BitVec 32 := if s86 != 0#32 then s83 else s84
        bind (num (Numeric.remU s87 (10#32))) fun (s88 : BitVec 32) =>
        seq (block (if s88 != 0#32 then
              let s89 : BitVec 32 := L.l0
              bind (f4 fuel s89) fun (s90 : BitVec 32) =>
              let L := L.set_l4 s90
              pure (.br 1 L)
            else
              pure (.fall L))) fun L =>
        pure (.fall L))) fun L =>
    let s91 : BitVec 32 := L.l4
    let s92 : BitVec 32 := bool32 ((65536#32).ult s91)
    seq (block (if s92 != 0#32 then
          trap .explicitUnreachable
        else
          pure (.fall L))) fun L =>
    bind (getGlobal (·.g4)) fun (s93 : BitVec 32) =>
    let s94 : BitVec 32 := bool32 ((0#32).sle s93)
    seq (block (if s94 != 0#32 then
          bind (getGlobal (·.g4)) fun (s95 : BitVec 32) =>
          let s96 : BitVec 64 := s95.zeroExtend 64
          let s97 : BitVec 64 := (9223372036854775808#64) ||| s96
          pure (.fall (L.set_t0 s97))
        else
          let s98 : BitVec 64 := (131072#32).zeroExtend 64
          let s99 : BitVec 64 := s98 <<< ((32#64).toNat % 64)
          let s100 : BitVec 32 := L.l4
          let s101 : BitVec 64 := s100.zeroExtend 64
          let s102 : BitVec 64 := s99 ||| s101
          pure (.fall (L.set_t0 s102)))) fun L =>
    let s103 : BitVec 64 := L.t0
    pure (.fall (L.set_r0 s103)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_utf8_cap := @f1
abbrev output_utf8_cap := @f2
abbrev failure_modes_per_input_offset := @f3
abbrev render := @f6
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [] => do let r ← f3 fuel; pure [.i32 r]
  | 4, [.i32 a0] => do let r ← f4 fuel a0; pure [.i32 r]
  | 5, [.i32 a0] => do let r ← f5 fuel a0; pure [.i32 r]
  | 6, [.i32 a0] => do let r ← f6 fuel a0; pure [.i64 r]
  | _, _ => trap .invalidIndex

/-- Read mutable globals from the interpreter's representation. -/
def Globals.ofArray (gs : Array GlobalInstance) : Option Globals := do
  let .i32 g4 := (← gs[4]?).value | none
  pure { g4 := g4 }

/-- Write mutable globals back into the interpreter's representation. -/
def Globals.writeBack (g : Globals) (gs : Array GlobalInstance) : Array GlobalInstance :=
  gs
    |>.modify 4 (fun x => { x with value := .i32 g.g4 })

/-- This module packaged for use on interpreter `Instance`s. -/
def compiled : Gen.Compiled where
  invoke fuel idx args inst := do
    let some g := Globals.ofArray inst.globals | throw (.trap .typeMismatch)
    let mach : Gen.Machine Globals := { mem := inst.mem.getD (Memory.empty 0), globals := g }
    let (res, mach') ← (callIdx fuel idx args).run mach
    pure (res, { inst with mem := inst.mem.map (fun _ => mach'.mem),
                           globals := Globals.writeBack mach'.globals inst.globals })

end QipGen.Luhn

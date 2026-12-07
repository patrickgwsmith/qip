import QipWasm.Gen.Runtime

/-!
# Generated from `bytes/base64-encode.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Base64Encode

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

/-- Wasm function 1 (export `input_bytes_cap`). -/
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
    pure (.fall (L.set_r0 (87384#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  l0 : BitVec 32 := 0#32
  t0 : BitVec 32 := 0#32
  t1 : BitVec 32 := 0#32
  t2 : BitVec 32 := 0#32
  t3 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_t0 (L : F3) (v : BitVec 32) : F3 := { L with t0 := v }
@[inline] def F3.set_t1 (L : F3) (v : BitVec 32) : F3 := { L with t1 := v }
@[inline] def F3.set_t2 (L : F3) (v : BitVec 32) : F3 := { L with t2 := v }
@[inline] def F3.set_t3 (L : F3) (v : BitVec 32) : F3 := { L with t3 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3. -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 32 := bool32 (s0.ult (26#32))
    seq (block (if s1 != 0#32 then
          let s2 : BitVec 32 := L.l0
          let s3 : BitVec 32 := (65#32) + s2
          pure (.fall (L.set_t0 s3))
        else
          let s4 : BitVec 32 := L.l0
          let s5 : BitVec 32 := bool32 (s4.ult (52#32))
          seq (block (if s5 != 0#32 then
                let s6 : BitVec 32 := L.l0
                let s7 : BitVec 32 := (71#32) + s6
                pure (.fall (L.set_t1 s7))
              else
                let s8 : BitVec 32 := L.l0
                let s9 : BitVec 32 := bool32 (s8.ult (62#32))
                seq (block (if s9 != 0#32 then
                      let s10 : BitVec 32 := L.l0
                      let s11 : BitVec 32 := s10 - (4#32)
                      pure (.fall (L.set_t2 s11))
                    else
                      let s12 : BitVec 32 := L.l0
                      let s13 : BitVec 32 := bool32 (s12 == (62#32))
                      seq (block (if s13 != 0#32 then
                            pure (.fall (L.set_t3 (43#32)))
                          else
                            pure (.fall (L.set_t3 (47#32))))) fun L =>
                      let s14 : BitVec 32 := L.t3
                      pure (.fall (L.set_t2 s14)))) fun L =>
                let s15 : BitVec 32 := L.t2
                pure (.fall (L.set_t1 s15)))) fun L =>
          let s16 : BitVec 32 := L.t1
          pure (.fall (L.set_t0 s16)))) fun L =>
    let s17 : BitVec 32 := L.t0
    pure (.fall (L.set_r0 s17)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_l1 (L : F4) (v : BitVec 32) : F4 := { L with l1 := v }
@[inline] def F4.set_l2 (L : F4) (v : BitVec 32) : F4 := { L with l2 := v }
@[inline] def F4.set_l3 (L : F4) (v : BitVec 32) : F4 := { L with l3 := v }
@[inline] def F4.set_l4 (L : F4) (v : BitVec 32) : F4 := { L with l4 := v }
@[inline] def F4.set_l5 (L : F4) (v : BitVec 32) : F4 := { L with l5 := v }
@[inline] def F4.set_l6 (L : F4) (v : BitVec 32) : F4 := { L with l6 := v }
@[inline] def F4.set_l7 (L : F4) (v : BitVec 32) : F4 := { L with l7 := v }
@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4. -/
def f4 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F4 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 32 := bool32 ((65536#32).ult s0)
    seq (block (if s1 != 0#32 then
          trap .explicitUnreachable
        else
          pure (.fall L))) fun L =>
    let s2 : BitVec 32 := L.l0
    let s3 : BitVec 32 := bool32 (s2 == (0#32))
    seq (block (if s3 != 0#32 then
          pure (.br 1 (L.set_r0 (0#32)))
        else
          pure (.fall L))) fun L =>
    let s4 : BitVec 32 := L.l0
    let s5 : BitVec 32 := L.l0
    bind (num (Numeric.remU s5 (3#32))) fun (s6 : BitVec 32) =>
    let s7 : BitVec 32 := s4 - s6
    let L := L.set_l7 s7
    seq (block (
        seq (loop fuel L fun L =>
            let s8 : BitVec 32 := L.l1
            let s9 : BitVec 32 := L.l7
            let s10 : BitVec 32 := bool32 (s9.ule s8)
            if s10 != 0#32 then pure (.br 1 L) else
            let s11 : BitVec 32 := L.l1
            let s12 : BitVec 32 := (65536#32) + s11
            bind (loadI32 .i32Load8_u 0 s12) fun (s13 : BitVec 32) =>
            let L := L.set_l3 s13
            let s14 : BitVec 32 := L.l1
            let s15 : BitVec 32 := s14 + (1#32)
            let s16 : BitVec 32 := (65536#32) + s15
            bind (loadI32 .i32Load8_u 0 s16) fun (s17 : BitVec 32) =>
            let L := L.set_l4 s17
            let s18 : BitVec 32 := L.l1
            let s19 : BitVec 32 := s18 + (2#32)
            let s20 : BitVec 32 := (65536#32) + s19
            bind (loadI32 .i32Load8_u 0 s20) fun (s21 : BitVec 32) =>
            let L := L.set_l5 s21
            let s22 : BitVec 32 := L.l2
            let s23 : BitVec 32 := (131072#32) + s22
            let s24 : BitVec 32 := L.l3
            let s25 : BitVec 32 := s24 >>> ((2#32).toNat % 32)
            bind (f3 fuel s25) fun (s26 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s23 s26) fun () =>
            let s27 : BitVec 32 := L.l2
            let s28 : BitVec 32 := s27 + (1#32)
            let L := L.set_l2 s28
            let s29 : BitVec 32 := L.l2
            let s30 : BitVec 32 := (131072#32) + s29
            let s31 : BitVec 32 := L.l3
            let s32 : BitVec 32 := s31 &&& (3#32)
            let s33 : BitVec 32 := s32 <<< ((4#32).toNat % 32)
            let s34 : BitVec 32 := L.l4
            let s35 : BitVec 32 := s34 >>> ((4#32).toNat % 32)
            let s36 : BitVec 32 := s33 ||| s35
            bind (f3 fuel s36) fun (s37 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s30 s37) fun () =>
            let s38 : BitVec 32 := L.l2
            let s39 : BitVec 32 := s38 + (1#32)
            let L := L.set_l2 s39
            let s40 : BitVec 32 := L.l2
            let s41 : BitVec 32 := (131072#32) + s40
            let s42 : BitVec 32 := L.l4
            let s43 : BitVec 32 := s42 &&& (15#32)
            let s44 : BitVec 32 := s43 <<< ((2#32).toNat % 32)
            let s45 : BitVec 32 := L.l5
            let s46 : BitVec 32 := s45 >>> ((6#32).toNat % 32)
            let s47 : BitVec 32 := s44 ||| s46
            bind (f3 fuel s47) fun (s48 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s41 s48) fun () =>
            let s49 : BitVec 32 := L.l2
            let s50 : BitVec 32 := s49 + (1#32)
            let L := L.set_l2 s50
            let s51 : BitVec 32 := L.l2
            let s52 : BitVec 32 := (131072#32) + s51
            let s53 : BitVec 32 := L.l5
            let s54 : BitVec 32 := s53 &&& (63#32)
            bind (f3 fuel s54) fun (s55 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s52 s55) fun () =>
            let s56 : BitVec 32 := L.l2
            let s57 : BitVec 32 := s56 + (1#32)
            let L := L.set_l2 s57
            let s58 : BitVec 32 := L.l1
            let s59 : BitVec 32 := s58 + (3#32)
            let L := L.set_l1 s59
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s60 : BitVec 32 := L.l0
    let s61 : BitVec 32 := L.l1
    let s62 : BitVec 32 := s60 - s61
    let L := L.set_l6 s62
    let s63 : BitVec 32 := L.l6
    let s64 : BitVec 32 := bool32 (s63 == (1#32))
    seq (block (if s64 != 0#32 then
          let s65 : BitVec 32 := L.l1
          let s66 : BitVec 32 := (65536#32) + s65
          bind (loadI32 .i32Load8_u 0 s66) fun (s67 : BitVec 32) =>
          let L := L.set_l3 s67
          let s68 : BitVec 32 := L.l2
          let s69 : BitVec 32 := (131072#32) + s68
          let s70 : BitVec 32 := L.l3
          let s71 : BitVec 32 := s70 >>> ((2#32).toNat % 32)
          bind (f3 fuel s71) fun (s72 : BitVec 32) =>
          bind (storeI32 .i32Store8 0 s69 s72) fun () =>
          let s73 : BitVec 32 := L.l2
          let s74 : BitVec 32 := s73 + (1#32)
          let L := L.set_l2 s74
          let s75 : BitVec 32 := L.l2
          let s76 : BitVec 32 := (131072#32) + s75
          let s77 : BitVec 32 := L.l3
          let s78 : BitVec 32 := s77 &&& (3#32)
          let s79 : BitVec 32 := s78 <<< ((4#32).toNat % 32)
          bind (f3 fuel s79) fun (s80 : BitVec 32) =>
          bind (storeI32 .i32Store8 0 s76 s80) fun () =>
          let s81 : BitVec 32 := L.l2
          let s82 : BitVec 32 := s81 + (1#32)
          let L := L.set_l2 s82
          let s83 : BitVec 32 := L.l2
          let s84 : BitVec 32 := (131072#32) + s83
          bind (storeI32 .i32Store8 0 s84 (61#32)) fun () =>
          let s85 : BitVec 32 := L.l2
          let s86 : BitVec 32 := s85 + (1#32)
          let L := L.set_l2 s86
          let s87 : BitVec 32 := L.l2
          let s88 : BitVec 32 := (131072#32) + s87
          bind (storeI32 .i32Store8 0 s88 (61#32)) fun () =>
          let s89 : BitVec 32 := L.l2
          let s90 : BitVec 32 := s89 + (1#32)
          let L := L.set_l2 s90
          pure (.fall L)
        else
          pure (.fall L))) fun L =>
    let s91 : BitVec 32 := L.l6
    let s92 : BitVec 32 := bool32 (s91 == (2#32))
    seq (block (if s92 != 0#32 then
          let s93 : BitVec 32 := L.l1
          let s94 : BitVec 32 := (65536#32) + s93
          bind (loadI32 .i32Load8_u 0 s94) fun (s95 : BitVec 32) =>
          let L := L.set_l3 s95
          let s96 : BitVec 32 := L.l1
          let s97 : BitVec 32 := s96 + (1#32)
          let s98 : BitVec 32 := (65536#32) + s97
          bind (loadI32 .i32Load8_u 0 s98) fun (s99 : BitVec 32) =>
          let L := L.set_l4 s99
          let s100 : BitVec 32 := L.l2
          let s101 : BitVec 32 := (131072#32) + s100
          let s102 : BitVec 32 := L.l3
          let s103 : BitVec 32 := s102 >>> ((2#32).toNat % 32)
          bind (f3 fuel s103) fun (s104 : BitVec 32) =>
          bind (storeI32 .i32Store8 0 s101 s104) fun () =>
          let s105 : BitVec 32 := L.l2
          let s106 : BitVec 32 := s105 + (1#32)
          let L := L.set_l2 s106
          let s107 : BitVec 32 := L.l2
          let s108 : BitVec 32 := (131072#32) + s107
          let s109 : BitVec 32 := L.l3
          let s110 : BitVec 32 := s109 &&& (3#32)
          let s111 : BitVec 32 := s110 <<< ((4#32).toNat % 32)
          let s112 : BitVec 32 := L.l4
          let s113 : BitVec 32 := s112 >>> ((4#32).toNat % 32)
          let s114 : BitVec 32 := s111 ||| s113
          bind (f3 fuel s114) fun (s115 : BitVec 32) =>
          bind (storeI32 .i32Store8 0 s108 s115) fun () =>
          let s116 : BitVec 32 := L.l2
          let s117 : BitVec 32 := s116 + (1#32)
          let L := L.set_l2 s117
          let s118 : BitVec 32 := L.l2
          let s119 : BitVec 32 := (131072#32) + s118
          let s120 : BitVec 32 := L.l4
          let s121 : BitVec 32 := s120 &&& (15#32)
          let s122 : BitVec 32 := s121 <<< ((2#32).toNat % 32)
          bind (f3 fuel s122) fun (s123 : BitVec 32) =>
          bind (storeI32 .i32Store8 0 s119 s123) fun () =>
          let s124 : BitVec 32 := L.l2
          let s125 : BitVec 32 := s124 + (1#32)
          let L := L.set_l2 s125
          let s126 : BitVec 32 := L.l2
          let s127 : BitVec 32 := (131072#32) + s126
          bind (storeI32 .i32Store8 0 s127 (61#32)) fun () =>
          let s128 : BitVec 32 := L.l2
          let s129 : BitVec 32 := s128 + (1#32)
          let L := L.set_l2 s129
          pure (.fall L)
        else
          pure (.fall L))) fun L =>
    let s130 : BitVec 32 := L.l2
    pure (.fall (L.set_r0 s130)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 5. -/
structure F5 where
  l0 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F5.set_l0 (L : F5) (v : BitVec 32) : F5 := { L with l0 := v }
@[inline] def F5.set_r0 (L : F5) (v : BitVec 64) : F5 := { L with r0 := v }

/-- Wasm function 5 (export `render`). -/
def f5 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F5 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 64 := (131072#32).zeroExtend 64
    let s1 : BitVec 64 := s0 <<< ((32#64).toNat % 64)
    let s2 : BitVec 32 := L.l0
    bind (f4 fuel s2) fun (s3 : BitVec 32) =>
    let s4 : BitVec 64 := s3.zeroExtend 64
    let s5 : BitVec 64 := s1 ||| s4
    pure (.fall (L.set_r0 s5)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_bytes_cap := @f1
abbrev output_utf8_cap := @f2
abbrev render := @f5
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [.i32 a0] => do let r ← f3 fuel a0; pure [.i32 r]
  | 4, [.i32 a0] => do let r ← f4 fuel a0; pure [.i32 r]
  | 5, [.i32 a0] => do let r ← f5 fuel a0; pure [.i64 r]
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

end QipGen.Base64Encode

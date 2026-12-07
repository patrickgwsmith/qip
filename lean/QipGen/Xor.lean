import QipWasm.Gen.Runtime

/-!
# Generated from `bytes/xor.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Xor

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
    pure (.fall (L.set_r0 (1048758#32))))) fun e =>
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
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `input_content_type_ptr`). -/
def f3 (fuel : Nat) : M (BitVec 32) :=
  let L : F3 := {}
  bind (block (
    pure (.fall (L.set_r0 (1048657#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4 (export `input_content_type_size`). -/
def f4 (fuel : Nat) : M (BitVec 32) :=
  let L : F4 := {}
  bind (block (
    pure (.fall (L.set_r0 (100#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 5. -/
structure F5 where
  r0 : BitVec 32 := 0#32

@[inline] def F5.set_r0 (L : F5) (v : BitVec 32) : F5 := { L with r0 := v }

/-- Wasm function 5 (export `output_content_type_ptr`). -/
def f5 (fuel : Nat) : M (BitVec 32) :=
  let L : F5 := {}
  bind (block (
    pure (.fall (L.set_r0 (1048576#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 6. -/
structure F6 where
  r0 : BitVec 32 := 0#32

@[inline] def F6.set_r0 (L : F6) (v : BitVec 32) : F6 := { L with r0 := v }

/-- Wasm function 6 (export `output_content_type_size`). -/
def f6 (fuel : Nat) : M (BitVec 32) :=
  let L : F6 := {}
  bind (block (
    pure (.fall (L.set_r0 (24#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 7. -/
structure F7 where
  r0 : BitVec 32 := 0#32

@[inline] def F7.set_r0 (L : F7) (v : BitVec 32) : F7 := { L with r0 := v }

/-- Wasm function 7 (export `failure_modes_per_input_offset`). -/
def f7 (fuel : Nat) : M (BitVec 32) :=
  let L : F7 := {}
  bind (block (
    pure (.fall (L.set_r0 (1#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 9. -/
structure F9 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  l8 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F9.set_l0 (L : F9) (v : BitVec 32) : F9 := { L with l0 := v }
@[inline] def F9.set_l1 (L : F9) (v : BitVec 32) : F9 := { L with l1 := v }
@[inline] def F9.set_l2 (L : F9) (v : BitVec 32) : F9 := { L with l2 := v }
@[inline] def F9.set_l3 (L : F9) (v : BitVec 32) : F9 := { L with l3 := v }
@[inline] def F9.set_l4 (L : F9) (v : BitVec 32) : F9 := { L with l4 := v }
@[inline] def F9.set_l5 (L : F9) (v : BitVec 32) : F9 := { L with l5 := v }
@[inline] def F9.set_l6 (L : F9) (v : BitVec 32) : F9 := { L with l6 := v }
@[inline] def F9.set_l7 (L : F9) (v : BitVec 32) : F9 := { L with l7 := v }
@[inline] def F9.set_l8 (L : F9) (v : BitVec 32) : F9 := { L with l8 := v }
@[inline] def F9.set_r0 (L : F9) (v : BitVec 32) : F9 := { L with r0 := v }

/-- Wasm function 9. -/
def f9 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) : M (BitVec 32) :=
  let L : F9 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l4 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            let s2 : BitVec 32 := L.l1
            let s3 : BitVec 32 := L.l3
            let s4 : BitVec 32 := bool32 (s2 != s3)
            if s4 != 0#32 then pure (.br 0 L) else
            let L := L.set_l5 (1#32)
            let s5 : BitVec 32 := L.l1
            let s6 : BitVec 32 := bool32 (s5 == 0#32)
            if s6 != 0#32 then pure (.br 1 L) else
            let s7 : BitVec 32 := L.l0
            let s8 : BitVec 32 := L.l1
            let s9 : BitVec 32 := if s8 != 0#32 then s7 else (2863311530#32)
            let L := L.set_l6 s9
            let s10 : BitVec 32 := L.l2
            let s11 : BitVec 32 := L.l3
            let s12 : BitVec 32 := if s11 != 0#32 then s10 else (2863311530#32)
            let L := L.set_l7 s12
            let s13 : BitVec 32 := bool32 (s9 == s12)
            if s13 != 0#32 then pure (.br 1 L) else
            seq (block (
                let s14 : BitVec 32 := L.l1
                let s15 : BitVec 32 := bool32 ((16#32).ult s14)
                if s15 != 0#32 then pure (.br 0 L) else
                seq (block (
                    let s16 : BitVec 32 := L.l1
                    let s17 : BitVec 32 := bool32 ((4#32).ule s16)
                    if s17 != 0#32 then pure (.br 0 L) else
                    let s18 : BitVec 32 := L.l0
                    bind (loadI32 .i32Load8_u 0 s18) fun (s19 : BitVec 32) =>
                    let s20 : BitVec 32 := L.l7
                    bind (loadI32 .i32Load8_u 0 s20) fun (s21 : BitVec 32) =>
                    let s22 : BitVec 32 := bool32 (s19 == s21)
                    let s23 : BitVec 32 := L.l0
                    let s24 : BitVec 32 := L.l1
                    let s25 : BitVec 32 := s24 + (4294967295#32)
                    let L := L.set_l3 s25
                    let s26 : BitVec 32 := s23 + s25
                    bind (loadI32 .i32Load8_u 0 s26) fun (s27 : BitVec 32) =>
                    let s28 : BitVec 32 := L.l7
                    let s29 : BitVec 32 := L.l3
                    let s30 : BitVec 32 := s28 + s29
                    bind (loadI32 .i32Load8_u 0 s30) fun (s31 : BitVec 32) =>
                    let s32 : BitVec 32 := bool32 (s27 == s31)
                    let s33 : BitVec 32 := s22 &&& s32
                    let s34 : BitVec 32 := L.l0
                    let s35 : BitVec 32 := L.l1
                    let s36 : BitVec 32 := s35 >>> ((1#32).toNat % 32)
                    let L := L.set_l3 s36
                    let s37 : BitVec 32 := s34 + s36
                    bind (loadI32 .i32Load8_u 0 s37) fun (s38 : BitVec 32) =>
                    let s39 : BitVec 32 := L.l7
                    let s40 : BitVec 32 := L.l3
                    let s41 : BitVec 32 := s39 + s40
                    bind (loadI32 .i32Load8_u 0 s41) fun (s42 : BitVec 32) =>
                    let s43 : BitVec 32 := bool32 (s38 == s42)
                    let s44 : BitVec 32 := s33 &&& s43
                    let L := L.set_l5 s44
                    pure (.br 3 L))) fun L =>
                let L := L.set_l3 (0#32)
                let s45 : BitVec 32 := L.l4
                bind (storeI32 .i32Store 0 s45 (0#32)) fun () =>
                let s46 : BitVec 32 := L.l4
                let s47 : BitVec 32 := L.l1
                let s48 : BitVec 32 := s47 + (4294967292#32)
                let L := L.set_l5 s48
                bind (storeI32 .i32Store 4 s46 s48) fun () =>
                let s49 : BitVec 32 := L.l4
                let s50 : BitVec 32 := L.l1
                let s51 : BitVec 32 := s50 >>> ((1#32).toNat % 32)
                let s52 : BitVec 32 := s51 &&& (12#32)
                let L := L.set_l0 s52
                bind (storeI32 .i32Store 8 s49 s52) fun () =>
                let s53 : BitVec 32 := L.l4
                let s54 : BitVec 32 := L.l5
                let s55 : BitVec 32 := L.l0
                let s56 : BitVec 32 := s54 - s55
                bind (storeI32 .i32Store 12 s53 s56) fun () =>
                let L := L.set_l5 (0#32)
                seq (block (
                    seq (loop fuel L fun L =>
                        let s57 : BitVec 32 := L.l3
                        let s58 : BitVec 32 := bool32 (s57 == (16#32))
                        if s58 != 0#32 then pure (.br 1 L) else
                        let s59 : BitVec 32 := L.l7
                        let s60 : BitVec 32 := L.l4
                        let s61 : BitVec 32 := L.l3
                        let s62 : BitVec 32 := s60 + s61
                        bind (loadI32 .i32Load 0 s62) fun (s63 : BitVec 32) =>
                        let L := L.set_l0 s63
                        let s64 : BitVec 32 := s59 + s63
                        bind (loadI32 .i32Load 0 s64) fun (s65 : BitVec 32) =>
                        let s66 : BitVec 32 := L.l6
                        let s67 : BitVec 32 := L.l0
                        let s68 : BitVec 32 := s66 + s67
                        bind (loadI32 .i32Load 0 s68) fun (s69 : BitVec 32) =>
                        let s70 : BitVec 32 := s65 ^^^ s69
                        let s71 : BitVec 32 := L.l5
                        let s72 : BitVec 32 := s70 ||| s71
                        let L := L.set_l5 s72
                        let s73 : BitVec 32 := L.l3
                        let s74 : BitVec 32 := s73 + (4#32)
                        let L := L.set_l3 s74
                        pure (.br 0 L)) fun L =>
                    pure (.fall L))) fun L =>
                let s75 : BitVec 32 := L.l5
                let s76 : BitVec 32 := bool32 (s75 == 0#32)
                let L := L.set_l5 s76
                pure (.br 2 L))) fun L =>
            let s77 : BitVec 32 := L.l1
            let s78 : BitVec 32 := s77 + (4294967295#32)
            let s79 : BitVec 32 := s78 >>> ((2#32).toNat % 32)
            let s80 : BitVec 32 := s79 + (1#32)
            let L := L.set_l0 s80
            let s81 : BitVec 32 := L.l6
            let L := L.set_l3 s81
            let s82 : BitVec 32 := L.l7
            let L := L.set_l5 s82
            seq (block (
                seq (loop fuel L fun L =>
                    let s83 : BitVec 32 := L.l0
                    let s84 : BitVec 32 := s83 + (4294967295#32)
                    let L := L.set_l0 s84
                    let s85 : BitVec 32 := bool32 (s84 == 0#32)
                    if s85 != 0#32 then pure (.br 1 L) else
                    let s86 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 0 s86) fun (s87 : BitVec 32) =>
                    let L := L.set_l2 s87
                    let s88 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 0 s88) fun (s89 : BitVec 32) =>
                    let L := L.set_l8 s89
                    let s90 : BitVec 32 := L.l3
                    let s91 : BitVec 32 := s90 + (4#32)
                    let L := L.set_l3 s91
                    let s92 : BitVec 32 := L.l5
                    let s93 : BitVec 32 := s92 + (4#32)
                    let L := L.set_l5 s93
                    let s94 : BitVec 32 := L.l8
                    let s95 : BitVec 32 := L.l2
                    let s96 : BitVec 32 := bool32 (s94 != s95)
                    if s96 != 0#32 then pure (.br 2 L) else
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            let s97 : BitVec 32 := L.l6
            let s98 : BitVec 32 := L.l1
            let s99 : BitVec 32 := s98 + (4294967292#32)
            let L := L.set_l3 s99
            let s100 : BitVec 32 := s97 + s99
            bind (loadI32 .i32Load 0 s100) fun (s101 : BitVec 32) =>
            let s102 : BitVec 32 := L.l7
            let s103 : BitVec 32 := L.l3
            let s104 : BitVec 32 := s102 + s103
            bind (loadI32 .i32Load 0 s104) fun (s105 : BitVec 32) =>
            let s106 : BitVec 32 := bool32 (s101 == s105)
            let L := L.set_l5 s106
            pure (.br 1 L))) fun L =>
        let L := L.set_l5 (0#32)
        pure (.fall L))) fun L =>
    let s107 : BitVec 32 := L.l4
    let s108 : BitVec 32 := s107 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s108 }) fun () =>
    let s109 : BitVec 32 := L.l5
    pure (.fall (L.set_r0 s109)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 13. -/
structure F13 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F13.set_l0 (L : F13) (v : BitVec 32) : F13 := { L with l0 := v }
@[inline] def F13.set_l1 (L : F13) (v : BitVec 32) : F13 := { L with l1 := v }
@[inline] def F13.set_l2 (L : F13) (v : BitVec 32) : F13 := { L with l2 := v }
@[inline] def F13.set_l3 (L : F13) (v : BitVec 32) : F13 := { L with l3 := v }
@[inline] def F13.set_l4 (L : F13) (v : BitVec 32) : F13 := { L with l4 := v }
@[inline] def F13.set_l5 (L : F13) (v : BitVec 32) : F13 := { L with l5 := v }
@[inline] def F13.set_r0 (L : F13) (v : BitVec 32) : F13 := { L with r0 := v }

/-- Wasm function 13. -/
def f13 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) : M (BitVec 32) :=
  let L : F13 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3 }
  bind (block (
    let L := L.set_l4 (0#32)
    seq (block (
        let s0 : BitVec 32 := L.l1
        let s1 : BitVec 32 := L.l3
        let s2 : BitVec 32 := bool32 (s0 != s1)
        if s2 != 0#32 then pure (.br 0 L) else
        seq (loop fuel L fun L =>
            let s3 : BitVec 32 := L.l1
            let s4 : BitVec 32 := bool32 (s3 == 0#32)
            let L := L.set_l4 s4
            let s5 : BitVec 32 := L.l1
            let s6 : BitVec 32 := bool32 (s5 == 0#32)
            if s6 != 0#32 then pure (.br 1 L) else
            let s7 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 0 s7) fun (s8 : BitVec 32) =>
            let L := L.set_l3 s8
            let s9 : BitVec 32 := L.l0
            bind (loadI32 .i32Load8_u 0 s9) fun (s10 : BitVec 32) =>
            let L := L.set_l5 s10
            let s11 : BitVec 32 := L.l2
            let s12 : BitVec 32 := s11 + (1#32)
            let L := L.set_l2 s12
            let s13 : BitVec 32 := L.l0
            let s14 : BitVec 32 := s13 + (1#32)
            let L := L.set_l0 s14
            let s15 : BitVec 32 := L.l1
            let s16 : BitVec 32 := s15 + (4294967295#32)
            let L := L.set_l1 s16
            let s17 : BitVec 32 := L.l5
            let s18 : BitVec 32 := L.l5
            let s19 : BitVec 32 := s18 + (4294967231#32)
            let s20 : BitVec 32 := s19 &&& (255#32)
            let s21 : BitVec 32 := bool32 (s20.ult (26#32))
            let s22 : BitVec 32 := s21 <<< ((5#32).toNat % 32)
            let s23 : BitVec 32 := s17 ||| s22
            let s24 : BitVec 32 := s23 &&& (255#32)
            let s25 : BitVec 32 := L.l3
            let s26 : BitVec 32 := L.l3
            let s27 : BitVec 32 := s26 + (4294967231#32)
            let s28 : BitVec 32 := s27 &&& (255#32)
            let s29 : BitVec 32 := bool32 (s28.ult (26#32))
            let s30 : BitVec 32 := s29 <<< ((5#32).toNat % 32)
            let s31 : BitVec 32 := s25 ||| s30
            let s32 : BitVec 32 := s31 &&& (255#32)
            let s33 : BitVec 32 := bool32 (s24 == s32)
            if s33 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        pure (.fall L))) fun L =>
    let s34 : BitVec 32 := L.l4
    pure (.fall (L.set_r0 s34)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 14. -/
structure F14 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32

@[inline] def F14.set_l0 (L : F14) (v : BitVec 32) : F14 := { L with l0 := v }
@[inline] def F14.set_l1 (L : F14) (v : BitVec 32) : F14 := { L with l1 := v }
@[inline] def F14.set_l2 (L : F14) (v : BitVec 32) : F14 := { L with l2 := v }
@[inline] def F14.set_l3 (L : F14) (v : BitVec 32) : F14 := { L with l3 := v }
@[inline] def F14.set_l4 (L : F14) (v : BitVec 32) : F14 := { L with l4 := v }

/-- Wasm function 14. -/
def f14 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) : M (Unit) :=
  let L : F14 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4 }
  bind (block (
    seq (block (
        let s0 : BitVec 32 := L.l3
        let s1 : BitVec 32 := L.l2
        let s2 : BitVec 32 := bool32 (s0.ult s1)
        if s2 != 0#32 then pure (.br 0 L) else
        let s3 : BitVec 32 := L.l0
        bind (storeI64 .i64Store 0 s3 (0#64)) fun () =>
        pure (.br 1 L))) fun L =>
    let s4 : BitVec 32 := L.l4
    let s5 : BitVec 32 := s4 &&& (255#32)
    let L := L.set_l4 s5
    seq (block (
        seq (loop fuel L fun L =>
            let s6 : BitVec 32 := L.l2
            let s7 : BitVec 32 := L.l3
            let s8 : BitVec 32 := bool32 (s6 == s7)
            if s8 != 0#32 then pure (.br 1 L) else
            seq (block (
                let s9 : BitVec 32 := L.l1
                let s10 : BitVec 32 := L.l3
                let s11 : BitVec 32 := s9 + s10
                bind (loadI32 .i32Load8_u 0 s11) fun (s12 : BitVec 32) =>
                let s13 : BitVec 32 := L.l4
                let s14 : BitVec 32 := bool32 (s12 != s13)
                if s14 != 0#32 then pure (.br 0 L) else
                let s15 : BitVec 32 := L.l0
                bind (storeI32 .i32Store8 4 s15 (1#32)) fun () =>
                let s16 : BitVec 32 := L.l0
                let s17 : BitVec 32 := L.l3
                bind (storeI32 .i32Store 0 s16 s17) fun () =>
                pure (.br 3 L))) fun L =>
            let s18 : BitVec 32 := L.l3
            let s19 : BitVec 32 := s18 + (1#32)
            let L := L.set_l3 s19
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s20 : BitVec 32 := L.l0
    bind (storeI64 .i64Store 0 s20 (0#64)) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 10. -/
structure F10 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  l8 : BitVec 64 := 0#64
  l9 : BitVec 32 := 0#32

@[inline] def F10.set_l0 (L : F10) (v : BitVec 32) : F10 := { L with l0 := v }
@[inline] def F10.set_l1 (L : F10) (v : BitVec 32) : F10 := { L with l1 := v }
@[inline] def F10.set_l2 (L : F10) (v : BitVec 32) : F10 := { L with l2 := v }
@[inline] def F10.set_l3 (L : F10) (v : BitVec 32) : F10 := { L with l3 := v }
@[inline] def F10.set_l4 (L : F10) (v : BitVec 32) : F10 := { L with l4 := v }
@[inline] def F10.set_l5 (L : F10) (v : BitVec 32) : F10 := { L with l5 := v }
@[inline] def F10.set_l6 (L : F10) (v : BitVec 32) : F10 := { L with l6 := v }
@[inline] def F10.set_l7 (L : F10) (v : BitVec 32) : F10 := { L with l7 := v }
@[inline] def F10.set_l8 (L : F10) (v : BitVec 64) : F10 := { L with l8 := v }
@[inline] def F10.set_l9 (L : F10) (v : BitVec 32) : F10 := { L with l9 := v }

/-- Wasm function 10. -/
def f10 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) (l5 : BitVec 32) : M (Unit) :=
  let L : F10 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4, l5 := l5 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (1040#32)
    let L := L.set_l6 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            let s2 : BitVec 32 := L.l2
            let s3 : BitVec 32 := L.l5
            let s4 : BitVec 32 := bool32 (s3.ule s2)
            if s4 != 0#32 then pure (.br 0 L) else
            let s5 : BitVec 32 := L.l0
            bind (storeI64 .i64Store 0 s5 (0#64)) fun () =>
            pure (.br 1 L))) fun L =>
        seq (block (
            seq (block (
                seq (block (
                    seq (block (
                        seq (block (
                            let s6 : BitVec 32 := L.l5
                            let s7 : BitVec 32 := bool32 ((1#32).ult s6)
                            if s7 != 0#32 then pure (.br 0 L) else
                            let s8 : BitVec 32 := L.l5
                            if s8 != 0#32 then pure (.br 1 L) else
                            let s9 : BitVec 32 := L.l0
                            bind (storeI32 .i32Store8 4 s9 (1#32)) fun () =>
                            pure (.br 4 L))) fun L =>
                        let s10 : BitVec 32 := L.l2
                        let s11 : BitVec 32 := bool32 (s10.ult (52#32))
                        if s11 != 0#32 then pure (.br 1 L) else
                        let s12 : BitVec 32 := L.l5
                        let s13 : BitVec 32 := bool32 (s12.ult (5#32))
                        if s13 != 0#32 then pure (.br 1 L) else
                        let L := L.set_l7 (0#32)
                        pure (.br 2 L))) fun L =>
                    let s14 : BitVec 32 := L.l6
                    let s15 : BitVec 32 := s14 + (8#32)
                    let s16 : BitVec 32 := L.l1
                    let s17 : BitVec 32 := L.l2
                    let s18 : BitVec 32 := L.l3
                    let s19 : BitVec 32 := L.l4
                    bind (loadI32 .i32Load8_u 0 s19) fun (s20 : BitVec 32) =>
                    bind (f14 fuel s15 s16 s17 s18 s20) fun () =>
                    let s21 : BitVec 32 := L.l0
                    let s22 : BitVec 32 := L.l6
                    bind (loadI64 .i64Load 8 s22) fun (s23 : BitVec 64) =>
                    bind (storeI64 .i64Store 0 s21 s23) fun () =>
                    pure (.br 3 L))) fun L =>
                let s24 : BitVec 32 := L.l2
                let s25 : BitVec 32 := L.l5
                let s26 : BitVec 32 := s24 - s25
                let L := L.set_l7 s26
                seq (loop fuel L fun L =>
                    seq (block (
                        seq (block (
                            seq (block (
                                let s27 : BitVec 32 := L.l3
                                let s28 : BitVec 32 := L.l7
                                let s29 : BitVec 32 := bool32 (s27.ule s28)
                                if s29 != 0#32 then pure (.br 0 L) else
                                let L := L.set_l3 (0#32)
                                let L := L.set_l8 (0#64)
                                pure (.br 1 L))) fun L =>
                            let s30 : BitVec 32 := L.l1
                            let s31 : BitVec 32 := L.l3
                            let s32 : BitVec 32 := s30 + s31
                            let s33 : BitVec 32 := L.l5
                            let s34 : BitVec 32 := L.l4
                            let s35 : BitVec 32 := L.l5
                            bind (f9 fuel s32 s33 s34 s35) fun (s36 : BitVec 32) =>
                            let s37 : BitVec 32 := s36 &&& (1#32)
                            let s38 : BitVec 32 := bool32 (s37 == 0#32)
                            if s38 != 0#32 then pure (.br 1 L) else
                            let L := L.set_l8 (4294967296#64)
                            pure (.fall L))) fun L =>
                        let s39 : BitVec 32 := L.l0
                        let s40 : BitVec 64 := L.l8
                        let s41 : BitVec 32 := L.l3
                        let s42 : BitVec 64 := s41.zeroExtend 64
                        let s43 : BitVec 64 := s40 ||| s42
                        bind (storeI64 .i64Store 0 s39 s43) fun () =>
                        pure (.br 4 L))) fun L =>
                    let s44 : BitVec 32 := L.l3
                    let s45 : BitVec 32 := s44 + (1#32)
                    let L := L.set_l3 s45
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            seq (block (
                seq (loop fuel L fun L =>
                    let s46 : BitVec 32 := L.l7
                    let s47 : BitVec 32 := bool32 (s46 == (1024#32))
                    if s47 != 0#32 then pure (.br 1 L) else
                    let s48 : BitVec 32 := L.l6
                    let s49 : BitVec 32 := s48 + (16#32)
                    let s50 : BitVec 32 := L.l7
                    let s51 : BitVec 32 := s49 + s50
                    let s52 : BitVec 32 := L.l5
                    bind (storeI32 .i32Store 0 s51 s52) fun () =>
                    let s53 : BitVec 32 := L.l7
                    let s54 : BitVec 32 := s53 + (4#32)
                    let L := L.set_l7 s54
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            let s55 : BitVec 32 := L.l5
            let s56 : BitVec 32 := s55 + (4294967295#32)
            let L := L.set_l7 s56
            let s57 : BitVec 32 := L.l4
            let L := L.set_l9 s57
            seq (loop fuel L fun L =>
                seq (block (
                    let s58 : BitVec 32 := L.l7
                    if s58 != 0#32 then pure (.br 0 L) else
                    let s59 : BitVec 32 := L.l2
                    let s60 : BitVec 32 := L.l5
                    let s61 : BitVec 32 := s59 - s60
                    let L := L.set_l9 s61
                    seq (loop fuel L fun L =>
                        seq (block (
                            let s62 : BitVec 32 := L.l3
                            let s63 : BitVec 32 := L.l9
                            let s64 : BitVec 32 := bool32 (s62.ule s63)
                            if s64 != 0#32 then pure (.br 0 L) else
                            let s65 : BitVec 32 := L.l0
                            bind (storeI64 .i64Store 0 s65 (0#64)) fun () =>
                            pure (.br 5 L))) fun L =>
                        seq (block (
                            let s66 : BitVec 32 := L.l1
                            let s67 : BitVec 32 := L.l3
                            let s68 : BitVec 32 := s66 + s67
                            let L := L.set_l7 s68
                            let s69 : BitVec 32 := L.l5
                            let s70 : BitVec 32 := L.l4
                            let s71 : BitVec 32 := L.l5
                            bind (f9 fuel s68 s69 s70 s71) fun (s72 : BitVec 32) =>
                            let s73 : BitVec 32 := s72 &&& (1#32)
                            let s74 : BitVec 32 := bool32 (s73 == 0#32)
                            if s74 != 0#32 then pure (.br 0 L) else
                            let s75 : BitVec 32 := L.l0
                            bind (storeI32 .i32Store8 4 s75 (1#32)) fun () =>
                            pure (.br 4 L))) fun L =>
                        let s76 : BitVec 32 := L.l6
                        let s77 : BitVec 32 := s76 + (16#32)
                        let s78 : BitVec 32 := L.l7
                        let s79 : BitVec 32 := L.l5
                        let s80 : BitVec 32 := s78 + s79
                        let s81 : BitVec 32 := s80 + (4294967295#32)
                        bind (loadI32 .i32Load8_u 0 s81) fun (s82 : BitVec 32) =>
                        let s83 : BitVec 32 := s82 <<< ((2#32).toNat % 32)
                        let s84 : BitVec 32 := s77 + s83
                        bind (loadI32 .i32Load 0 s84) fun (s85 : BitVec 32) =>
                        let s86 : BitVec 32 := L.l3
                        let s87 : BitVec 32 := s85 + s86
                        let L := L.set_l3 s87
                        pure (.br 0 L)) fun L =>
                    pure (.fall L))) fun L =>
                let s88 : BitVec 32 := L.l6
                let s89 : BitVec 32 := s88 + (16#32)
                let s90 : BitVec 32 := L.l9
                bind (loadI32 .i32Load8_u 0 s90) fun (s91 : BitVec 32) =>
                let s92 : BitVec 32 := s91 <<< ((2#32).toNat % 32)
                let s93 : BitVec 32 := s89 + s92
                let s94 : BitVec 32 := L.l7
                bind (storeI32 .i32Store 0 s93 s94) fun () =>
                let s95 : BitVec 32 := L.l9
                let s96 : BitVec 32 := s95 + (1#32)
                let L := L.set_l9 s96
                let s97 : BitVec 32 := L.l7
                let s98 : BitVec 32 := s97 + (4294967295#32)
                let L := L.set_l7 s98
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s99 : BitVec 32 := L.l0
        let s100 : BitVec 32 := L.l3
        bind (storeI32 .i32Store 0 s99 s100) fun () =>
        pure (.fall L))) fun L =>
    let s101 : BitVec 32 := L.l6
    let s102 : BitVec 32 := s101 + (1040#32)
    bind (modifyGlobals fun g => { g with g0 := s102 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 11. -/
structure F11 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32

@[inline] def F11.set_l0 (L : F11) (v : BitVec 32) : F11 := { L with l0 := v }
@[inline] def F11.set_l1 (L : F11) (v : BitVec 32) : F11 := { L with l1 := v }
@[inline] def F11.set_l2 (L : F11) (v : BitVec 32) : F11 := { L with l2 := v }
@[inline] def F11.set_l3 (L : F11) (v : BitVec 32) : F11 := { L with l3 := v }
@[inline] def F11.set_l4 (L : F11) (v : BitVec 32) : F11 := { L with l4 := v }

/-- Wasm function 11. -/
def f11 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) : M (Unit) :=
  let L : F11 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l4 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l4
    let s3 : BitVec 32 := s2 + (8#32)
    let s4 : BitVec 32 := L.l1
    let s5 : BitVec 32 := L.l2
    let s6 : BitVec 32 := L.l3
    bind (f14 fuel s3 s4 s5 (0#32) s6) fun () =>
    let s7 : BitVec 32 := L.l0
    let s8 : BitVec 32 := L.l4
    bind (loadI64 .i64Load 8 s8) fun (s9 : BitVec 64) =>
    bind (storeI64 .i64Store 0 s7 s9) fun () =>
    let s10 : BitVec 32 := L.l4
    let s11 : BitVec 32 := s10 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s11 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 12. -/
structure F12 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32

@[inline] def F12.set_l0 (L : F12) (v : BitVec 32) : F12 := { L with l0 := v }
@[inline] def F12.set_l1 (L : F12) (v : BitVec 32) : F12 := { L with l1 := v }
@[inline] def F12.set_l2 (L : F12) (v : BitVec 32) : F12 := { L with l2 := v }
@[inline] def F12.set_l3 (L : F12) (v : BitVec 32) : F12 := { L with l3 := v }
@[inline] def F12.set_l4 (L : F12) (v : BitVec 32) : F12 := { L with l4 := v }
@[inline] def F12.set_l5 (L : F12) (v : BitVec 32) : F12 := { L with l5 := v }
@[inline] def F12.set_l6 (L : F12) (v : BitVec 32) : F12 := { L with l6 := v }

/-- Wasm function 12. -/
def f12 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) : M (Unit) :=
  let L : F12 := { l0 := l0, l1 := l1, l2 := l2 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l3 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l4 (0#32)
    seq (block (
        seq (loop fuel L fun L =>
            seq (block (
                let s2 : BitVec 32 := L.l2
                let s3 : BitVec 32 := L.l4
                let s4 : BitVec 32 := bool32 (s2 != s3)
                if s4 != 0#32 then pure (.br 0 L) else
                let s5 : BitVec 32 := L.l2
                let L := L.set_l4 s5
                pure (.br 2 L))) fun L =>
            let s6 : BitVec 32 := L.l3
            let s7 : BitVec 32 := L.l1
            let s8 : BitVec 32 := L.l4
            let s9 : BitVec 32 := s7 + s8
            bind (loadI32 .i32Load8_u 0 s9) fun (s10 : BitVec 32) =>
            bind (f11 fuel s6 (1048654#32) (2#32) s10) fun () =>
            let s11 : BitVec 32 := L.l3
            bind (loadI32 .i32Load8_u 4 s11) fun (s12 : BitVec 32) =>
            let s13 : BitVec 32 := bool32 (s12 == 0#32)
            if s13 != 0#32 then pure (.br 1 L) else
            let s14 : BitVec 32 := L.l4
            let s15 : BitVec 32 := s14 + (1#32)
            let L := L.set_l4 s15
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s16 : BitVec 32 := L.l1
    let s17 : BitVec 32 := s16 + (4294967295#32)
    let L := L.set_l5 s17
    seq (block (
        seq (loop fuel L fun L =>
            let s18 : BitVec 32 := L.l2
            let L := L.set_l6 s18
            let s19 : BitVec 32 := L.l4
            let s20 : BitVec 32 := bool32 (s18.ule s19)
            if s20 != 0#32 then pure (.br 1 L) else
            let s21 : BitVec 32 := L.l3
            let s22 : BitVec 32 := s21 + (8#32)
            let s23 : BitVec 32 := L.l5
            let s24 : BitVec 32 := L.l6
            let s25 : BitVec 32 := s23 + s24
            bind (loadI32 .i32Load8_u 0 s25) fun (s26 : BitVec 32) =>
            bind (f11 fuel s22 (1048654#32) (2#32) s26) fun () =>
            let s27 : BitVec 32 := L.l6
            let s28 : BitVec 32 := s27 + (4294967295#32)
            let L := L.set_l2 s28
            let s29 : BitVec 32 := L.l3
            bind (loadI32 .i32Load8_u 12 s29) fun (s30 : BitVec 32) =>
            if s30 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        pure (.fall L))) fun L =>
    let s31 : BitVec 32 := L.l0
    let s32 : BitVec 32 := L.l6
    let s33 : BitVec 32 := L.l4
    let s34 : BitVec 32 := s32 - s33
    bind (storeI32 .i32Store 4 s31 s34) fun () =>
    let s35 : BitVec 32 := L.l0
    let s36 : BitVec 32 := L.l1
    let s37 : BitVec 32 := L.l4
    let s38 : BitVec 32 := s36 + s37
    bind (storeI32 .i32Store 0 s35 s38) fun () =>
    let s39 : BitVec 32 := L.l3
    let s40 : BitVec 32 := s39 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s40 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 8. -/
structure F8 where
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
  l10 : BitVec 32 := 0#32
  l11 : BitVec 32 := 0#32
  l12 : BitVec 32 := 0#32
  l13 : BitVec 32 := 0#32
  l14 : BitVec 32 := 0#32
  l15 : BitVec 64 := 0#64
  r0 : BitVec 64 := 0#64

@[inline] def F8.set_l0 (L : F8) (v : BitVec 32) : F8 := { L with l0 := v }
@[inline] def F8.set_l1 (L : F8) (v : BitVec 32) : F8 := { L with l1 := v }
@[inline] def F8.set_l2 (L : F8) (v : BitVec 32) : F8 := { L with l2 := v }
@[inline] def F8.set_l3 (L : F8) (v : BitVec 32) : F8 := { L with l3 := v }
@[inline] def F8.set_l4 (L : F8) (v : BitVec 32) : F8 := { L with l4 := v }
@[inline] def F8.set_l5 (L : F8) (v : BitVec 32) : F8 := { L with l5 := v }
@[inline] def F8.set_l6 (L : F8) (v : BitVec 32) : F8 := { L with l6 := v }
@[inline] def F8.set_l7 (L : F8) (v : BitVec 32) : F8 := { L with l7 := v }
@[inline] def F8.set_l8 (L : F8) (v : BitVec 32) : F8 := { L with l8 := v }
@[inline] def F8.set_l9 (L : F8) (v : BitVec 32) : F8 := { L with l9 := v }
@[inline] def F8.set_l10 (L : F8) (v : BitVec 32) : F8 := { L with l10 := v }
@[inline] def F8.set_l11 (L : F8) (v : BitVec 32) : F8 := { L with l11 := v }
@[inline] def F8.set_l12 (L : F8) (v : BitVec 32) : F8 := { L with l12 := v }
@[inline] def F8.set_l13 (L : F8) (v : BitVec 32) : F8 := { L with l13 := v }
@[inline] def F8.set_l14 (L : F8) (v : BitVec 32) : F8 := { L with l14 := v }
@[inline] def F8.set_l15 (L : F8) (v : BitVec 64) : F8 := { L with l15 := v }
@[inline] def F8.set_r0 (L : F8) (v : BitVec 64) : F8 := { L with r0 := v }

/-- Wasm function 8 (export `render`). -/
def f8 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F8 := { l0 := l0 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (224#32)
    let L := L.set_l1 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            let s2 : BitVec 32 := L.l0
            let s3 : BitVec 32 := bool32 ((67108865#32).ule s2)
            if s3 != 0#32 then pure (.br 0 L) else
            let L := L.set_l2 (0#32)
            seq (block (
                seq (loop fuel L fun L =>
                    let s4 : BitVec 32 := L.l2
                    let s5 : BitVec 32 := bool32 (s4 == (41#32))
                    if s5 != 0#32 then pure (.br 1 L) else
                    let s6 : BitVec 32 := L.l1
                    let s7 : BitVec 32 := s6 + (25#32)
                    let s8 : BitVec 32 := L.l2
                    let s9 : BitVec 32 := s7 + s8
                    let s10 : BitVec 32 := L.l2
                    let s11 : BitVec 32 := s10 + (1048716#32)
                    bind (loadI32 .i32Load8_u 0 s11) fun (s12 : BitVec 32) =>
                    bind (storeI32 .i32Store8 0 s9 s12) fun () =>
                    let s13 : BitVec 32 := L.l2
                    let s14 : BitVec 32 := s13 + (1#32)
                    let L := L.set_l2 s14
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            let L := L.set_l3 (0#32)
            let L := L.set_l4 (0#32)
            let L := L.set_l5 (0#32)
            let s15 : BitVec 32 := L.l1
            let s16 : BitVec 32 := s15 + (25#32)
            bind (f9 fuel s16 (5#32) (1048640#32) (5#32)) fun (s17 : BitVec 32) =>
            let s18 : BitVec 32 := s17 &&& (1#32)
            let s19 : BitVec 32 := bool32 (s18 == 0#32)
            if s19 != 0#32 then pure (.br 1 L) else
            let L := L.set_l5 (41#32)
            let s20 : BitVec 32 := L.l1
            let s21 : BitVec 32 := s20 + (25#32)
            let L := L.set_l4 s21
            let s22 : BitVec 32 := L.l1
            let s23 : BitVec 32 := s22 + (25#32)
            let s24 : BitVec 32 := s23 + (5#32)
            let L := L.set_l6 s24
            let L := L.set_l2 (0#32)
            seq (loop fuel L fun L =>
                let s25 : BitVec 32 := L.l2
                let s26 : BitVec 32 := bool32 (s25 == (36#32))
                if s26 != 0#32 then pure (.br 2 L) else
                let s27 : BitVec 32 := L.l6
                let s28 : BitVec 32 := L.l2
                let s29 : BitVec 32 := s27 + s28
                bind (loadI32 .i32Load8_u 0 s29) fun (s30 : BitVec 32) =>
                let L := L.set_l7 s30
                seq (block (
                    seq (block (
                        seq (block (
                            let s31 : BitVec 32 := L.l2
                            let s32 : BitVec 32 := bool32 ((23#32).ult s31)
                            if s32 != 0#32 then pure (.br 0 L) else
                            let s33 : BitVec 32 := L.l2
                            let s34 : BitVec 32 := (1#32) <<< (s33.toNat % 32)
                            let s35 : BitVec 32 := s34 &&& (8659200#32)
                            let s36 : BitVec 32 := bool32 (s35 == 0#32)
                            if s36 != 0#32 then pure (.br 0 L) else
                            let s37 : BitVec 32 := L.l7
                            let s38 : BitVec 32 := s37 &&& (255#32)
                            let s39 : BitVec 32 := bool32 (s38 != (45#32))
                            if s39 != 0#32 then pure (.br 1 L) else
                            pure (.br 2 L))) fun L =>
                        let s40 : BitVec 32 := L.l7
                        let s41 : BitVec 32 := s40 + (4294967238#32)
                        let s42 : BitVec 32 := s41 &&& (255#32)
                        let s43 : BitVec 32 := bool32 ((245#32).ult s42)
                        if s43 != 0#32 then pure (.br 1 L) else
                        let s44 : BitVec 32 := L.l7
                        let s45 : BitVec 32 := s44 + (4294967193#32)
                        let s46 : BitVec 32 := s45 &&& (255#32)
                        let s47 : BitVec 32 := bool32 ((249#32).ult s46)
                        if s47 != 0#32 then pure (.br 1 L) else
                        pure (.fall L))) fun L =>
                    let L := L.set_l4 (0#32)
                    let L := L.set_l5 (0#32)
                    pure (.br 3 L))) fun L =>
                let s48 : BitVec 32 := L.l2
                let s49 : BitVec 32 := s48 + (1#32)
                let L := L.set_l2 s49
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        trap .explicitUnreachable)) fun L =>
    seq (block (
        seq (block (
            let s50 : BitVec 32 := L.l4
            let s51 : BitVec 32 := bool32 (s50 == 0#32)
            if s51 != 0#32 then pure (.br 0 L) else
            let s52 : BitVec 32 := L.l1
            bind (storeI32 .i32Store16 66 s52 (11565#32)) fun () =>
            seq (block (
                let s53 : BitVec 32 := L.l5
                let s54 : BitVec 32 := bool32 (s53 == 0#32)
                if s54 != 0#32 then pure (.br 0 L) else
                let s55 : BitVec 32 := L.l1
                let s56 : BitVec 32 := s55 + (68#32)
                let s57 : BitVec 32 := L.l4
                let s58 : BitVec 32 := L.l5
                bind (memoryCopy s56 s57 s58) fun () =>
                pure (.fall L))) fun L =>
            let s59 : BitVec 32 := L.l1
            bind (storeI32 .i32Store 112 s59 (757926413#32)) fun () =>
            let s60 : BitVec 32 := L.l1
            bind (storeI32 .i32Store16 109 s60 (2573#32)) fun () =>
            seq (block (
                let s61 : BitVec 32 := bool32 ((41#32) == 0#32)
                if s61 != 0#32 then pure (.br 0 L) else
                let s62 : BitVec 32 := L.l1
                let s63 : BitVec 32 := s62 + (116#32)
                let s64 : BitVec 32 := L.l4
                bind (memoryCopy s63 s64 (41#32)) fun () =>
                pure (.fall L))) fun L =>
            let s65 : BitVec 32 := L.l0
            let s66 : BitVec 32 := bool32 (s65.ult (45#32))
            if s66 != 0#32 then pure (.br 0 L) else
            let s67 : BitVec 32 := L.l1
            let s68 : BitVec 32 := s67 + (66#32)
            bind (f9 fuel (1048758#32) (45#32) s68 (45#32)) fun (s69 : BitVec 32) =>
            let s70 : BitVec 32 := s69 &&& (1#32)
            let s71 : BitVec 32 := bool32 (s70 == 0#32)
            if s71 != 0#32 then pure (.br 0 L) else
            let L := L.set_l8 (0#32)
            let L := L.set_l3 (45#32)
            seq (loop fuel L fun L =>
                let s72 : BitVec 32 := L.l8
                let s73 : BitVec 32 := bool32 (s72 == (2#32))
                if s73 != 0#32 then pure (.br 1 L) else
                let s74 : BitVec 32 := L.l1
                let s75 : BitVec 32 := s74 + (176#32)
                let s76 : BitVec 32 := L.l0
                let s77 : BitVec 32 := L.l3
                bind (f10 fuel s75 (1048758#32) s76 s77 (1048649#32) (4#32)) fun () =>
                let s78 : BitVec 32 := L.l1
                bind (loadI32 .i32Load8_u 180 s78) fun (s79 : BitVec 32) =>
                let s80 : BitVec 32 := bool32 (s79 == 0#32)
                if s80 != 0#32 then pure (.br 1 L) else
                let s81 : BitVec 32 := L.l1
                bind (loadI32 .i32Load 176 s81) fun (s82 : BitVec 32) =>
                let L := L.set_l9 s82
                let s83 : BitVec 32 := L.l3
                let s84 : BitVec 32 := s82 - s83
                let L := L.set_l10 s84
                let s85 : BitVec 32 := L.l3
                let s86 : BitVec 32 := s85 + (1048758#32)
                let L := L.set_l11 s86
                let L := L.set_l6 (1#32)
                let L := L.set_l7 (0#32)
                let L := L.set_l12 (0#32)
                seq (loop fuel L fun L =>
                    seq (block (
                        seq (block (
                            let s87 : BitVec 32 := L.l6
                            let s88 : BitVec 32 := s87 &&& (255#32)
                            if s88 != 0#32 then pure (.br 0 L) else
                            let L := L.set_l6 (0#32)
                            let L := L.set_l2 (0#32)
                            let L := L.set_l4 (0#32)
                            pure (.br 1 L))) fun L =>
                        let s89 : BitVec 32 := L.l1
                        let s90 : BitVec 32 := s89 + (216#32)
                        let s91 : BitVec 32 := L.l11
                        let s92 : BitVec 32 := L.l10
                        let s93 : BitVec 32 := L.l7
                        bind (f10 fuel s90 s91 s92 s93 (1048651#32) (2#32)) fun () =>
                        let s94 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 216 s94) fun (s95 : BitVec 32) =>
                        let L := L.set_l13 s95
                        let s96 : BitVec 32 := L.l10
                        let s97 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load8_u 220 s97) fun (s98 : BitVec 32) =>
                        let L := L.set_l5 s98
                        let s99 : BitVec 32 := if s98 != 0#32 then s95 else s96
                        let s100 : BitVec 32 := L.l7
                        let s101 : BitVec 32 := s99 - s100
                        let L := L.set_l4 s101
                        let s102 : BitVec 32 := L.l11
                        let s103 : BitVec 32 := L.l7
                        let s104 : BitVec 32 := s102 + s103
                        let L := L.set_l2 s104
                        let s105 : BitVec 32 := L.l5
                        let s106 : BitVec 32 := bool32 (s105 != (0#32))
                        let L := L.set_l6 s106
                        let s107 : BitVec 32 := L.l13
                        let s108 : BitVec 32 := s107 + (2#32)
                        let s109 : BitVec 32 := L.l5
                        let s110 : BitVec 32 := if s109 != 0#32 then s108 else (0#32)
                        let L := L.set_l7 s110
                        pure (.fall L))) fun L =>
                    seq (block (
                        let s111 : BitVec 32 := L.l2
                        let s112 : BitVec 32 := bool32 (s111 == 0#32)
                        if s112 != 0#32 then pure (.br 0 L) else
                        let s113 : BitVec 32 := L.l1
                        let s114 : BitVec 32 := s113 + (192#32)
                        let s115 : BitVec 32 := L.l2
                        let s116 : BitVec 32 := L.l4
                        bind (f11 fuel s114 s115 s116 (58#32)) fun () =>
                        let s117 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load8_u 196 s117) fun (s118 : BitVec 32) =>
                        let s119 : BitVec 32 := bool32 (s118 == 0#32)
                        if s119 != 0#32 then pure (.br 3 L) else
                        let s120 : BitVec 32 := L.l1
                        let s121 : BitVec 32 := s120 + (16#32)
                        let s122 : BitVec 32 := L.l2
                        let s123 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 192 s123) fun (s124 : BitVec 32) =>
                        let L := L.set_l14 s124
                        bind (f12 fuel s121 s122 s124) fun () =>
                        let s125 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 16 s125) fun (s126 : BitVec 32) =>
                        let L := L.set_l5 s126
                        let s127 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 20 s127) fun (s128 : BitVec 32) =>
                        let L := L.set_l13 s128
                        bind (f13 fuel s126 s128 (1048601#32) (25#32)) fun (s129 : BitVec 32) =>
                        let s130 : BitVec 32 := s129 &&& (1#32)
                        if s130 != 0#32 then pure (.br 3 L) else
                        let s131 : BitVec 32 := L.l5
                        let s132 : BitVec 32 := L.l13
                        bind (f13 fuel s131 s132 (1048627#32) (12#32)) fun (s133 : BitVec 32) =>
                        let s134 : BitVec 32 := s133 &&& (1#32)
                        let s135 : BitVec 32 := bool32 (s134 == 0#32)
                        if s135 != 0#32 then pure (.br 1 L) else
                        let s136 : BitVec 32 := L.l1
                        let s137 : BitVec 32 := s136 + (200#32)
                        let s138 : BitVec 32 := L.l2
                        let s139 : BitVec 32 := L.l14
                        let s140 : BitVec 32 := s139 + (1#32)
                        let L := L.set_l5 s140
                        let s141 : BitVec 32 := s138 + s140
                        let L := L.set_l2 s141
                        let s142 : BitVec 32 := L.l4
                        let s143 : BitVec 32 := L.l5
                        let s144 : BitVec 32 := s142 - s143
                        let L := L.set_l4 s144
                        bind (f11 fuel s137 s141 s144 (59#32)) fun () =>
                        let s145 : BitVec 32 := L.l1
                        let s146 : BitVec 32 := s145 + (8#32)
                        let s147 : BitVec 32 := L.l2
                        let s148 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 200 s148) fun (s149 : BitVec 32) =>
                        let s150 : BitVec 32 := L.l4
                        let s151 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load8_u 204 s151) fun (s152 : BitVec 32) =>
                        let s153 : BitVec 32 := if s152 != 0#32 then s149 else s150
                        bind (f12 fuel s146 s147 s153) fun () =>
                        let s154 : BitVec 32 := L.l12
                        let s155 : BitVec 32 := s154 + (1#32)
                        let L := L.set_l12 s155
                        let s156 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 12 s156) fun (s157 : BitVec 32) =>
                        let L := L.set_l2 s157
                        let s158 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 8 s158) fun (s159 : BitVec 32) =>
                        let L := L.set_l4 s159
                        seq (block (
                            let s160 : BitVec 32 := L.l8
                            if s160 != 0#32 then pure (.br 0 L) else
                            let s161 : BitVec 32 := L.l4
                            let s162 : BitVec 32 := L.l2
                            bind (f13 fuel s161 s162 (1048576#32) (24#32)) fun (s163 : BitVec 32) =>
                            let s164 : BitVec 32 := s163 &&& (1#32)
                            if s164 != 0#32 then pure (.br 2 L) else
                            pure (.br 4 L))) fun L =>
                        let s165 : BitVec 32 := L.l1
                        let s166 : BitVec 32 := s165 + (208#32)
                        let s167 : BitVec 32 := L.l4
                        let s168 : BitVec 32 := L.l2
                        bind (f11 fuel s166 s167 s168 (47#32)) fun () =>
                        let s169 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load8_u 212 s169) fun (s170 : BitVec 32) =>
                        let s171 : BitVec 32 := bool32 (s170 == 0#32)
                        if s171 != 0#32 then pure (.br 3 L) else
                        let s172 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 208 s172) fun (s173 : BitVec 32) =>
                        let L := L.set_l4 s173
                        let s174 : BitVec 32 := bool32 (s173 == 0#32)
                        if s174 != 0#32 then pure (.br 3 L) else
                        let s175 : BitVec 32 := L.l4
                        let s176 : BitVec 32 := s175 + (1#32)
                        let s177 : BitVec 32 := L.l2
                        let s178 : BitVec 32 := bool32 (s176 != s177)
                        if s178 != 0#32 then pure (.br 1 L) else
                        pure (.br 3 L))) fun L =>
                    pure (.fall L)) fun L =>
                let s179 : BitVec 32 := L.l12
                let s180 : BitVec 32 := bool32 (s179 != (1#32))
                if s180 != 0#32 then pure (.br 1 L) else
                let s181 : BitVec 32 := L.l9
                let s182 : BitVec 32 := s181 + (4#32)
                let L := L.set_l6 s182
                let L := L.set_l2 s182
                seq (loop fuel L fun L =>
                    let s183 : BitVec 32 := L.l1
                    let s184 : BitVec 32 := s183 + (184#32)
                    let s185 : BitVec 32 := L.l0
                    let s186 : BitVec 32 := L.l2
                    let s187 : BitVec 32 := L.l1
                    let s188 : BitVec 32 := s187 + (112#32)
                    bind (f10 fuel s184 (1048758#32) s185 s186 s188 (45#32)) fun () =>
                    seq (block (
                        let s189 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load8_u 188 s189) fun (s190 : BitVec 32) =>
                        if s190 != 0#32 then pure (.br 0 L) else
                        let s191 : BitVec 32 := L.l6
                        let L := L.set_l3 s191
                        pure (.br 3 L))) fun L =>
                    seq (block (
                        let s192 : BitVec 32 := L.l0
                        let s193 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 184 s193) fun (s194 : BitVec 32) =>
                        let L := L.set_l2 s194
                        let s195 : BitVec 32 := s194 + (47#32)
                        let L := L.set_l3 s195
                        let s196 : BitVec 32 := bool32 (s192.ult s195)
                        if s196 != 0#32 then pure (.br 0 L) else
                        seq (block (
                            let s197 : BitVec 32 := L.l2
                            let s198 : BitVec 32 := s197 + (1048803#32)
                            let L := L.set_l7 s198
                            bind (f9 fuel s198 (2#32) (1048651#32) (2#32)) fun (s199 : BitVec 32) =>
                            let s200 : BitVec 32 := s199 &&& (1#32)
                            if s200 != 0#32 then pure (.br 0 L) else
                            let s201 : BitVec 32 := L.l7
                            bind (f9 fuel s201 (2#32) (1048646#32) (2#32)) fun (s202 : BitVec 32) =>
                            let s203 : BitVec 32 := s202 &&& (1#32)
                            let s204 : BitVec 32 := bool32 (s203 == 0#32)
                            if s204 != 0#32 then pure (.br 1 L) else
                            pure (.fall L))) fun L =>
                        let s205 : BitVec 32 := L.l1
                        let s206 : BitVec 32 := s205 + (160#32)
                        let s207 : BitVec 32 := L.l8
                        let s208 : BitVec 32 := s207 <<< ((3#32).toNat % 32)
                        let s209 : BitVec 32 := s206 + s208
                        let L := L.set_l4 s209
                        let s210 : BitVec 32 := L.l2
                        let s211 : BitVec 32 := L.l6
                        let s212 : BitVec 32 := s210 - s211
                        bind (storeI32 .i32Store 4 s209 s212) fun () =>
                        let s213 : BitVec 32 := L.l4
                        let s214 : BitVec 32 := L.l6
                        let s215 : BitVec 32 := s214 + (1048758#32)
                        bind (storeI32 .i32Store 0 s213 s215) fun () =>
                        let s216 : BitVec 32 := L.l8
                        let s217 : BitVec 32 := s216 + (1#32)
                        let L := L.set_l8 s217
                        let s218 : BitVec 32 := L.l7
                        bind (f9 fuel s218 (2#32) (1048646#32) (2#32)) fun (s219 : BitVec 32) =>
                        let s220 : BitVec 32 := s219 &&& (1#32)
                        let s221 : BitVec 32 := bool32 (s220 == 0#32)
                        if s221 != 0#32 then pure (.br 2 L) else
                        seq (block (
                            let s222 : BitVec 32 := L.l0
                            let s223 : BitVec 32 := L.l3
                            let s224 : BitVec 32 := bool32 (s222 == s223)
                            if s224 != 0#32 then pure (.br 0 L) else
                            let s225 : BitVec 32 := L.l3
                            let s226 : BitVec 32 := s225 + (1048758#32)
                            let s227 : BitVec 32 := L.l0
                            let s228 : BitVec 32 := L.l3
                            let s229 : BitVec 32 := s227 - s228
                            bind (f9 fuel s226 s229 (1048651#32) (2#32)) fun (s230 : BitVec 32) =>
                            let s231 : BitVec 32 := s230 &&& (1#32)
                            let s232 : BitVec 32 := bool32 (s231 == 0#32)
                            if s232 != 0#32 then pure (.br 4 L) else
                            pure (.fall L))) fun L =>
                        let s233 : BitVec 32 := L.l0
                        let L := L.set_l3 s233
                        let s234 : BitVec 32 := L.l8
                        let s235 : BitVec 32 := bool32 (s234 != (2#32))
                        if s235 != 0#32 then pure (.br 3 L) else
                        let s236 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 164 s236) fun (s237 : BitVec 32) =>
                        let L := L.set_l3 s237
                        let s238 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 172 s238) fun (s239 : BitVec 32) =>
                        let L := L.set_l2 s239
                        let s240 : BitVec 32 := L.l3
                        let s241 : BitVec 32 := L.l2
                        let s242 : BitVec 32 := bool32 (s240.ult s241)
                        let s243 : BitVec 32 := if s242 != 0#32 then s237 else s239
                        let L := L.set_l7 s243
                        let L := L.set_l2 (0#32)
                        let s244 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 168 s244) fun (s245 : BitVec 32) =>
                        let L := L.set_l0 s245
                        let s246 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 160 s246) fun (s247 : BitVec 32) =>
                        let L := L.set_l6 s247
                        seq (loop fuel L fun L =>
                            seq (block (
                                let s248 : BitVec 32 := L.l2
                                let s249 : BitVec 32 := s248 + (8#32)
                                let L := L.set_l4 s249
                                let s250 : BitVec 32 := L.l7
                                let s251 : BitVec 32 := bool32 (s249.ule s250)
                                if s251 != 0#32 then pure (.br 0 L) else
                                seq (block (
                                    seq (loop fuel L fun L =>
                                        let s252 : BitVec 32 := L.l7
                                        let s253 : BitVec 32 := L.l2
                                        let s254 : BitVec 32 := bool32 (s252 == s253)
                                        if s254 != 0#32 then pure (.br 1 L) else
                                        let s255 : BitVec 32 := L.l6
                                        let s256 : BitVec 32 := L.l2
                                        let s257 : BitVec 32 := s255 + s256
                                        let L := L.set_l4 s257
                                        let s258 : BitVec 32 := L.l0
                                        let s259 : BitVec 32 := L.l2
                                        let s260 : BitVec 32 := s258 + s259
                                        bind (loadI32 .i32Load8_u 0 s260) fun (s261 : BitVec 32) =>
                                        let s262 : BitVec 32 := L.l4
                                        bind (loadI32 .i32Load8_u 0 s262) fun (s263 : BitVec 32) =>
                                        let s264 : BitVec 32 := s261 ^^^ s263
                                        bind (storeI32 .i32Store8 0 s257 s264) fun () =>
                                        let s265 : BitVec 32 := L.l2
                                        let s266 : BitVec 32 := s265 + (1#32)
                                        let L := L.set_l2 s266
                                        pure (.br 0 L)) fun L =>
                                    pure (.fall L))) fun L =>
                                let s267 : BitVec 32 := L.l6
                                let s268 : BitVec 32 := s267 &&& (2147483647#32)
                                let s269 : BitVec 64 := s268.zeroExtend 64
                                let s270 : BitVec 64 := s269 <<< ((32#64).toNat % 64)
                                let L := L.set_l15 s270
                                pure (.br 6 L))) fun L =>
                            let s271 : BitVec 32 := L.l6
                            let s272 : BitVec 32 := L.l2
                            let s273 : BitVec 32 := s271 + s272
                            let L := L.set_l5 s273
                            let s274 : BitVec 32 := L.l0
                            let s275 : BitVec 32 := L.l2
                            let s276 : BitVec 32 := s274 + s275
                            bind (loadI64 .i64Load 0 s276) fun (s277 : BitVec 64) =>
                            let s278 : BitVec 32 := L.l5
                            bind (loadI64 .i64Load 0 s278) fun (s279 : BitVec 64) =>
                            let s280 : BitVec 64 := s277 ^^^ s279
                            bind (storeI64 .i64Store 0 s273 s280) fun () =>
                            let s281 : BitVec 32 := L.l4
                            let L := L.set_l2 s281
                            pure (.br 0 L)) fun L =>
                        pure (.fall L))) fun L =>
                    let s282 : BitVec 32 := L.l2
                    let s283 : BitVec 32 := s282 + (1#32)
                    let L := L.set_l2 s283
                    pure (.br 0 L)) fun L =>
                pure (.fall L)) fun L =>
            pure (.fall L))) fun L =>
        let L := L.set_l15 (9223372036854775808#64)
        pure (.fall L))) fun L =>
    let s284 : BitVec 32 := L.l1
    let s285 : BitVec 32 := s284 + (224#32)
    bind (modifyGlobals fun g => { g with g0 := s285 }) fun () =>
    let s286 : BitVec 64 := L.l15
    let s287 : BitVec 32 := L.l3
    let s288 : BitVec 64 := s287.zeroExtend 64
    let s289 : BitVec 64 := s286 ||| s288
    pure (.fall (L.set_r0 s289)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_bytes_cap := @f1
abbrev output_bytes_cap := @f2
abbrev input_content_type_ptr := @f3
abbrev input_content_type_size := @f4
abbrev output_content_type_ptr := @f5
abbrev output_content_type_size := @f6
abbrev failure_modes_per_input_offset := @f7
abbrev render := @f8
end Exports

/-- Call function `idx` with dynamically typed arguments. -/
def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=
  match idx, args with
  | 0, [] => do let r ← f0 fuel; pure [.i32 r]
  | 1, [] => do let r ← f1 fuel; pure [.i32 r]
  | 2, [] => do let r ← f2 fuel; pure [.i32 r]
  | 3, [] => do let r ← f3 fuel; pure [.i32 r]
  | 4, [] => do let r ← f4 fuel; pure [.i32 r]
  | 5, [] => do let r ← f5 fuel; pure [.i32 r]
  | 6, [] => do let r ← f6 fuel; pure [.i32 r]
  | 7, [] => do let r ← f7 fuel; pure [.i32 r]
  | 8, [.i32 a0] => do let r ← f8 fuel a0; pure [.i64 r]
  | 9, [.i32 a0, .i32 a1, .i32 a2, .i32 a3] => do let r ← f9 fuel a0 a1 a2 a3; pure [.i32 r]
  | 10, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4, .i32 a5] => do f10 fuel a0 a1 a2 a3 a4 a5; pure []
  | 11, [.i32 a0, .i32 a1, .i32 a2, .i32 a3] => do f11 fuel a0 a1 a2 a3; pure []
  | 12, [.i32 a0, .i32 a1, .i32 a2] => do f12 fuel a0 a1 a2; pure []
  | 13, [.i32 a0, .i32 a1, .i32 a2, .i32 a3] => do let r ← f13 fuel a0 a1 a2 a3; pure [.i32 r]
  | 14, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4] => do f14 fuel a0 a1 a2 a3 a4; pure []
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

end QipGen.Xor

import QipWasm.Gen.Runtime

/-!
# Generated from `application/wasm/wasm-strict-profile.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.WasmStrictProfile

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
    pure (.fall (L.set_r0 (1048848#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 1. -/
structure F1 where
  r0 : BitVec 32 := 0#32

@[inline] def F1.set_r0 (L : F1) (v : BitVec 32) : F1 := { L with r0 := v }

/-- Wasm function 1 (export `input_bytes_cap`). -/
def f1 (fuel : Nat) : M (BitVec 32) :=
  let L : F1 := {}
  bind (block (
    pure (.fall (L.set_r0 (8388608#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 2. -/
structure F2 where
  r0 : BitVec 32 := 0#32

@[inline] def F2.set_r0 (L : F2) (v : BitVec 32) : F2 := { L with r0 := v }

/-- Wasm function 2 (export `output_bytes_cap`). -/
def f2 (fuel : Nat) : M (BitVec 32) :=
  let L : F2 := {}
  bind (block (
    pure (.fall (L.set_r0 (8388608#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `input_content_type_ptr`). -/
def f3 (fuel : Nat) : M (BitVec 32) :=
  let L : F3 := {}
  bind (block (
    pure (.fall (L.set_r0 (1048697#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4 (export `input_content_type_size`). -/
def f4 (fuel : Nat) : M (BitVec 32) :=
  let L : F4 := {}
  bind (block (
    pure (.fall (L.set_r0 (16#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 5. -/
structure F5 where
  r0 : BitVec 32 := 0#32

@[inline] def F5.set_r0 (L : F5) (v : BitVec 32) : F5 := { L with r0 := v }

/-- Wasm function 5 (export `output_content_type_ptr`). -/
def f5 (fuel : Nat) : M (BitVec 32) :=
  let L : F5 := {}
  bind (block (
    pure (.fall (L.set_r0 (1048697#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 6. -/
structure F6 where
  r0 : BitVec 32 := 0#32

@[inline] def F6.set_r0 (L : F6) (v : BitVec 32) : F6 := { L with r0 := v }

/-- Wasm function 6 (export `output_content_type_size`). -/
def f6 (fuel : Nat) : M (BitVec 32) :=
  let L : F6 := {}
  bind (block (
    pure (.fall (L.set_r0 (16#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 7. -/
structure F7 where
  r0 : BitVec 32 := 0#32

@[inline] def F7.set_r0 (L : F7) (v : BitVec 32) : F7 := { L with r0 := v }

/-- Wasm function 7 (export `failure_modes_per_input_offset`). -/
def f7 (fuel : Nat) : M (BitVec 32) :=
  let L : F7 := {}
  bind (block (
    pure (.fall (L.set_r0 (0#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 17. -/
structure F17 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F17.set_l0 (L : F17) (v : BitVec 32) : F17 := { L with l0 := v }
@[inline] def F17.set_l1 (L : F17) (v : BitVec 32) : F17 := { L with l1 := v }
@[inline] def F17.set_l2 (L : F17) (v : BitVec 32) : F17 := { L with l2 := v }
@[inline] def F17.set_l3 (L : F17) (v : BitVec 32) : F17 := { L with l3 := v }
@[inline] def F17.set_r0 (L : F17) (v : BitVec 32) : F17 := { L with r0 := v }

/-- Wasm function 17. -/
def f17 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (BitVec 32) :=
  let L : F17 := { l0 := l0, l1 := l1 }
  bind (block (
    seq (block (
        seq (block (
            seq (block (
                let s0 : BitVec 32 := L.l1
                bind (loadI32 .i32Load8_u 20 s0) fun (s1 : BitVec 32) =>
                let L := L.set_l2 s1
                let s2 : BitVec 32 := bool32 ((20#32).ult s1)
                if s2 != 0#32 then pure (.br 0 L) else
                seq (block (
                    seq (block (
                        let s3 : BitVec 32 := L.l2
                        let s4 : BitVec 32 := (1#32) <<< (s3.toNat % 32)
                        let L := L.set_l3 s4
                        let s5 : BitVec 32 := s4 &&& (1703936#32)
                        if s5 != 0#32 then pure (.br 0 L) else
                        let s6 : BitVec 32 := L.l3
                        let s7 : BitVec 32 := s6 &&& (327680#32)
                        let s8 : BitVec 32 := bool32 (s7 == 0#32)
                        if s8 != 0#32 then pure (.br 2 L) else
                        let s9 : BitVec 32 := L.l0
                        bind (loadI32 .i32Load 4 s9) fun (s10 : BitVec 32) =>
                        let s11 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 0 s11) fun (s12 : BitVec 32) =>
                        let L := L.set_l2 s12
                        let s13 : BitVec 32 := bool32 (s12.ult s10)
                        if s13 != 0#32 then pure (.br 1 L) else
                        pure (.br 3 L))) fun L =>
                    pure (.br 4 (L.set_r0 (15#32))))) fun L =>
                seq (block (
                    bind (loadI32 .i32Load 12165400 (0#32)) fun (s14 : BitVec 32) =>
                    let L := L.set_l1 s14
                    let s15 : BitVec 32 := bool32 (s14.ule (262143#32))
                    if s15 != 0#32 then pure (.br 0 L) else
                    pure (.br 4 (L.set_r0 (19#32))))) fun L =>
                let s16 : BitVec 32 := L.l0
                bind (loadI32 .i32Load 0 s16) fun (s17 : BitVec 32) =>
                let L := L.set_l0 s17
                let s18 : BitVec 32 := L.l1
                let s19 : BitVec 32 := s18 + (1#32)
                bind (storeI32 .i32Store 12165400 (0#32) s19) fun () =>
                let s20 : BitVec 32 := L.l1
                let s21 : BitVec 32 := s20 <<< ((2#32).toNat % 32)
                let L := L.set_l3 s21
                let s22 : BitVec 32 := s21 + (11116824#32)
                let s23 : BitVec 32 := L.l2
                bind (storeI32 .i32Store 0 s22 s23) fun () =>
                let s24 : BitVec 32 := L.l0
                let s25 : BitVec 32 := s24 <<< ((2#32).toNat % 32)
                let s26 : BitVec 32 := s25 + (10002712#32)
                let L := L.set_l2 s26
                bind (loadI32 .i32Load 0 s26) fun (s27 : BitVec 32) =>
                let L := L.set_l0 s27
                let s28 : BitVec 32 := L.l2
                let s29 : BitVec 32 := L.l1
                bind (storeI32 .i32Store 0 s28 s29) fun () =>
                let s30 : BitVec 32 := L.l3
                let s31 : BitVec 32 := s30 + (10068248#32)
                let s32 : BitVec 32 := L.l0
                bind (storeI32 .i32Store 0 s31 s32) fun () =>
                pure (.br 3 (L.set_r0 (0#32))))) fun L =>
            let s33 : BitVec 32 := L.l2
            let s34 : BitVec 32 := bool32 (s33 == (254#32))
            if s34 != 0#32 then pure (.br 1 L) else
            let s35 : BitVec 32 := L.l2
            let s36 : BitVec 32 := bool32 (s35 != (64#32))
            if s36 != 0#32 then pure (.br 0 L) else
            pure (.br 2 (L.set_r0 (13#32))))) fun L =>
        pure (.br 1 (L.set_r0 (0#32))))) fun L =>
    pure (.fall (L.set_r0 (14#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 19. -/
structure F19 where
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
  r0 : BitVec 32 := 0#32

@[inline] def F19.set_l0 (L : F19) (v : BitVec 32) : F19 := { L with l0 := v }
@[inline] def F19.set_l1 (L : F19) (v : BitVec 32) : F19 := { L with l1 := v }
@[inline] def F19.set_l2 (L : F19) (v : BitVec 32) : F19 := { L with l2 := v }
@[inline] def F19.set_l3 (L : F19) (v : BitVec 32) : F19 := { L with l3 := v }
@[inline] def F19.set_l4 (L : F19) (v : BitVec 32) : F19 := { L with l4 := v }
@[inline] def F19.set_l5 (L : F19) (v : BitVec 32) : F19 := { L with l5 := v }
@[inline] def F19.set_l6 (L : F19) (v : BitVec 32) : F19 := { L with l6 := v }
@[inline] def F19.set_l7 (L : F19) (v : BitVec 32) : F19 := { L with l7 := v }
@[inline] def F19.set_l8 (L : F19) (v : BitVec 32) : F19 := { L with l8 := v }
@[inline] def F19.set_l9 (L : F19) (v : BitVec 32) : F19 := { L with l9 := v }
@[inline] def F19.set_r0 (L : F19) (v : BitVec 32) : F19 := { L with r0 := v }

/-- Wasm function 19. -/
def f19 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) : M (BitVec 32) :=
  let L : F19 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l4 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l5 (0#32)
    seq (block (
        let s2 : BitVec 32 := L.l1
        let s3 : BitVec 32 := L.l3
        let s4 : BitVec 32 := bool32 (s2 != s3)
        if s4 != 0#32 then pure (.br 0 L) else
        seq (block (
            let s5 : BitVec 32 := L.l0
            let s6 : BitVec 32 := L.l2
            let s7 : BitVec 32 := bool32 (s5 != s6)
            if s7 != 0#32 then pure (.br 0 L) else
            let L := L.set_l5 (1#32)
            pure (.br 1 L))) fun L =>
        let s8 : BitVec 32 := L.l0
        let s9 : BitVec 32 := L.l1
        let s10 : BitVec 32 := if s9 != 0#32 then s8 else (2863311530#32)
        let L := L.set_l6 s10
        seq (block (
            seq (block (
                let s11 : BitVec 32 := L.l1
                let s12 : BitVec 32 := bool32 (s11.ult (17#32))
                if s12 != 0#32 then pure (.br 0 L) else
                let s13 : BitVec 32 := L.l1
                let s14 : BitVec 32 := s13 + (4294967295#32)
                let s15 : BitVec 32 := s14 >>> ((2#32).toNat % 32)
                let s16 : BitVec 32 := s15 + (1#32)
                let L := L.set_l7 s16
                let s17 : BitVec 32 := L.l6
                let L := L.set_l3 s17
                let s18 : BitVec 32 := L.l2
                let L := L.set_l0 s18
                seq (loop fuel L fun L =>
                    let s19 : BitVec 32 := L.l7
                    let s20 : BitVec 32 := s19 + (4294967295#32)
                    let L := L.set_l7 s20
                    let s21 : BitVec 32 := bool32 (s20 == 0#32)
                    if s21 != 0#32 then pure (.br 2 L) else
                    let s22 : BitVec 32 := L.l0
                    bind (loadI32 .i32Load 0 s22) fun (s23 : BitVec 32) =>
                    let L := L.set_l8 s23
                    let s24 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 0 s24) fun (s25 : BitVec 32) =>
                    let L := L.set_l9 s25
                    let s26 : BitVec 32 := L.l3
                    let s27 : BitVec 32 := s26 + (4#32)
                    let L := L.set_l3 s27
                    let s28 : BitVec 32 := L.l0
                    let s29 : BitVec 32 := s28 + (4#32)
                    let L := L.set_l0 s29
                    let s30 : BitVec 32 := L.l9
                    let s31 : BitVec 32 := L.l8
                    let s32 : BitVec 32 := bool32 (s30 == s31)
                    if s32 != 0#32 then pure (.br 0 L) else
                    pure (.br 3 L)) fun L =>
                pure (.fall L))) fun L =>
            let L := L.set_l3 (0#32)
            let s33 : BitVec 32 := L.l4
            bind (storeI32 .i32Store 0 s33 (0#32)) fun () =>
            let s34 : BitVec 32 := L.l4
            let s35 : BitVec 32 := L.l1
            let s36 : BitVec 32 := s35 + (4294967292#32)
            let L := L.set_l0 s36
            bind (storeI32 .i32Store 4 s34 s36) fun () =>
            let s37 : BitVec 32 := L.l4
            let s38 : BitVec 32 := L.l1
            let s39 : BitVec 32 := s38 >>> ((1#32).toNat % 32)
            let s40 : BitVec 32 := s39 &&& (12#32)
            let L := L.set_l7 s40
            bind (storeI32 .i32Store 8 s37 s40) fun () =>
            let s41 : BitVec 32 := L.l4
            let s42 : BitVec 32 := L.l0
            let s43 : BitVec 32 := L.l7
            let s44 : BitVec 32 := s42 - s43
            bind (storeI32 .i32Store 12 s41 s44) fun () =>
            let L := L.set_l0 (0#32)
            seq (block (
                seq (loop fuel L fun L =>
                    let s45 : BitVec 32 := L.l3
                    let s46 : BitVec 32 := bool32 (s45 == (16#32))
                    if s46 != 0#32 then pure (.br 1 L) else
                    let s47 : BitVec 32 := L.l2
                    let s48 : BitVec 32 := L.l4
                    let s49 : BitVec 32 := L.l3
                    let s50 : BitVec 32 := s48 + s49
                    bind (loadI32 .i32Load 0 s50) fun (s51 : BitVec 32) =>
                    let L := L.set_l7 s51
                    let s52 : BitVec 32 := s47 + s51
                    bind (loadI32 .i32Load 0 s52) fun (s53 : BitVec 32) =>
                    let s54 : BitVec 32 := L.l6
                    let s55 : BitVec 32 := L.l7
                    let s56 : BitVec 32 := s54 + s55
                    bind (loadI32 .i32Load 0 s56) fun (s57 : BitVec 32) =>
                    let s58 : BitVec 32 := s53 ^^^ s57
                    let s59 : BitVec 32 := L.l0
                    let s60 : BitVec 32 := s58 ||| s59
                    let L := L.set_l0 s60
                    let s61 : BitVec 32 := L.l3
                    let s62 : BitVec 32 := s61 + (4#32)
                    let L := L.set_l3 s62
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            let s63 : BitVec 32 := L.l0
            let s64 : BitVec 32 := bool32 (s63 == 0#32)
            let L := L.set_l5 s64
            pure (.br 1 L))) fun L =>
        let s65 : BitVec 32 := L.l6
        let s66 : BitVec 32 := L.l1
        let s67 : BitVec 32 := s66 + (4294967292#32)
        let L := L.set_l3 s67
        let s68 : BitVec 32 := s65 + s67
        bind (loadI32 .i32Load 0 s68) fun (s69 : BitVec 32) =>
        let s70 : BitVec 32 := L.l2
        let s71 : BitVec 32 := L.l3
        let s72 : BitVec 32 := s70 + s71
        bind (loadI32 .i32Load 0 s72) fun (s73 : BitVec 32) =>
        let s74 : BitVec 32 := bool32 (s69 == s73)
        let L := L.set_l5 s74
        pure (.fall L))) fun L =>
    let s75 : BitVec 32 := L.l4
    let s76 : BitVec 32 := s75 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s76 }) fun () =>
    let s77 : BitVec 32 := L.l5
    pure (.fall (L.set_r0 s77)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 21. -/
structure F21 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32

@[inline] def F21.set_l0 (L : F21) (v : BitVec 32) : F21 := { L with l0 := v }
@[inline] def F21.set_l1 (L : F21) (v : BitVec 32) : F21 := { L with l1 := v }
@[inline] def F21.set_l2 (L : F21) (v : BitVec 32) : F21 := { L with l2 := v }
@[inline] def F21.set_l3 (L : F21) (v : BitVec 32) : F21 := { L with l3 := v }

/-- Wasm function 21. -/
def f21 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F21 := { l0 := l0, l1 := l1 }
  bind (block (
    seq (block (
        let s0 : BitVec 32 := L.l1
        bind (loadI32 .i32Load 8 s0) fun (s1 : BitVec 32) =>
        let L := L.set_l2 s1
        let s2 : BitVec 32 := L.l1
        bind (loadI32 .i32Load 4 s2) fun (s3 : BitVec 32) =>
        let s4 : BitVec 32 := bool32 (s1.ult s3)
        if s4 != 0#32 then pure (.br 0 L) else
        let s5 : BitVec 32 := L.l0
        bind (storeI32 .i32Store 0 s5 (3#32)) fun () =>
        pure (.br 1 L))) fun L =>
    let s6 : BitVec 32 := L.l0
    bind (storeI32 .i32Store16 0 s6 (0#32)) fun () =>
    let s7 : BitVec 32 := L.l1
    bind (loadI32 .i32Load 0 s7) fun (s8 : BitVec 32) =>
    let s9 : BitVec 32 := L.l2
    let s10 : BitVec 32 := s8 + s9
    bind (loadI32 .i32Load8_u 0 s10) fun (s11 : BitVec 32) =>
    let L := L.set_l3 s11
    let s12 : BitVec 32 := L.l1
    let s13 : BitVec 32 := L.l2
    let s14 : BitVec 32 := s13 + (1#32)
    bind (storeI32 .i32Store 8 s12 s14) fun () =>
    let s15 : BitVec 32 := L.l0
    let s16 : BitVec 32 := L.l3
    bind (storeI32 .i32Store8 2 s15 s16) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 9. -/
structure F9 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32

@[inline] def F9.set_l0 (L : F9) (v : BitVec 32) : F9 := { L with l0 := v }
@[inline] def F9.set_l1 (L : F9) (v : BitVec 32) : F9 := { L with l1 := v }
@[inline] def F9.set_l2 (L : F9) (v : BitVec 32) : F9 := { L with l2 := v }
@[inline] def F9.set_l3 (L : F9) (v : BitVec 32) : F9 := { L with l3 := v }
@[inline] def F9.set_l4 (L : F9) (v : BitVec 32) : F9 := { L with l4 := v }
@[inline] def F9.set_l5 (L : F9) (v : BitVec 32) : F9 := { L with l5 := v }
@[inline] def F9.set_l6 (L : F9) (v : BitVec 32) : F9 := { L with l6 := v }

/-- Wasm function 9. -/
def f9 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F9 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l2
    bind (storeI32 .i32Store8 11 s2 (0#32)) fun () =>
    let L := L.set_l3 (4#32)
    let L := L.set_l4 (0#32)
    seq (block (
        seq (loop fuel L fun L =>
            let s3 : BitVec 32 := L.l2
            let s4 : BitVec 32 := s3 + (12#32)
            let s5 : BitVec 32 := L.l1
            bind (f21 fuel s4 s5) fun () =>
            seq (block (
                let s6 : BitVec 32 := L.l2
                bind (loadI32 .i32Load16_u 12 s6) fun (s7 : BitVec 32) =>
                let L := L.set_l5 s7
                let s8 : BitVec 32 := bool32 (s7 == 0#32)
                if s8 != 0#32 then pure (.br 0 L) else
                let s9 : BitVec 32 := L.l0
                let s10 : BitVec 32 := L.l5
                bind (storeI32 .i32Store16 4 s9 s10) fun () =>
                pure (.br 2 L))) fun L =>
            let s11 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_s 14 s11) fun (s12 : BitVec 32) =>
            let L := L.set_l5 s12
            let s13 : BitVec 32 := s12 &&& (127#32)
            let s14 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 11 s14) fun (s15 : BitVec 32) =>
            let L := L.set_l6 s15
            let s16 : BitVec 32 := s13 <<< (s15.toNat % 32)
            let s17 : BitVec 32 := L.l4
            let s18 : BitVec 32 := s16 ||| s17
            let L := L.set_l4 s18
            seq (block (
                let s19 : BitVec 32 := L.l5
                let s20 : BitVec 32 := bool32 (s19.slt (0#32))
                if s20 != 0#32 then pure (.br 0 L) else
                let s21 : BitVec 32 := L.l0
                let s22 : BitVec 32 := L.l4
                bind (storeI32 .i32Store 0 s21 s22) fun () =>
                let s23 : BitVec 32 := L.l0
                bind (storeI32 .i32Store16 4 s23 (0#32)) fun () =>
                pure (.br 2 L))) fun L =>
            seq (block (
                let s24 : BitVec 32 := L.l3
                let s25 : BitVec 32 := bool32 (s24 == 0#32)
                if s25 != 0#32 then pure (.br 0 L) else
                let s26 : BitVec 32 := L.l2
                let s27 : BitVec 32 := L.l6
                let s28 : BitVec 32 := s27 + (7#32)
                let s29 : BitVec 32 := s28 &&& (31#32)
                bind (storeI32 .i32Store8 11 s26 s29) fun () =>
                let s30 : BitVec 32 := L.l3
                let s31 : BitVec 32 := s30 + (4294967295#32)
                let L := L.set_l3 s31
                pure (.br 1 L))) fun L =>
            pure (.fall L)) fun L =>
        let s32 : BitVec 32 := L.l0
        bind (storeI64 .i64Store 0 s32 (17179869184#64)) fun () =>
        pure (.fall L))) fun L =>
    let s33 : BitVec 32 := L.l2
    let s34 : BitVec 32 := s33 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s34 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 15. -/
structure F15 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 64 := 0#64
  l6 : BitVec 32 := 0#32

@[inline] def F15.set_l0 (L : F15) (v : BitVec 32) : F15 := { L with l0 := v }
@[inline] def F15.set_l1 (L : F15) (v : BitVec 32) : F15 := { L with l1 := v }
@[inline] def F15.set_l2 (L : F15) (v : BitVec 32) : F15 := { L with l2 := v }
@[inline] def F15.set_l3 (L : F15) (v : BitVec 32) : F15 := { L with l3 := v }
@[inline] def F15.set_l4 (L : F15) (v : BitVec 32) : F15 := { L with l4 := v }
@[inline] def F15.set_l5 (L : F15) (v : BitVec 64) : F15 := { L with l5 := v }
@[inline] def F15.set_l6 (L : F15) (v : BitVec 32) : F15 := { L with l6 := v }

/-- Wasm function 15. -/
def f15 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) : M (Unit) :=
  let L : F15 := { l0 := l0, l1 := l1, l2 := l2 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l3 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l4 (0#32)
    let s2 : BitVec 32 := L.l3
    bind (storeI32 .i32Store8 11 s2 (0#32)) fun () =>
    let L := L.set_l5 (0#64)
    seq (block (
        seq (block (
            seq (loop fuel L fun L =>
                seq (block (
                    let s3 : BitVec 32 := L.l2
                    if s3 != 0#32 then pure (.br 0 L) else
                    let s4 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load8_u 11 s4) fun (s5 : BitVec 32) =>
                    let L := L.set_l6 s5
                    pure (.br 2 L))) fun L =>
                let s6 : BitVec 32 := L.l3
                let s7 : BitVec 32 := s6 + (12#32)
                let s8 : BitVec 32 := L.l1
                bind (f21 fuel s7 s8) fun () =>
                seq (block (
                    let s9 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load16_u 12 s9) fun (s10 : BitVec 32) =>
                    let L := L.set_l6 s10
                    let s11 : BitVec 32 := bool32 (s10 == 0#32)
                    if s11 != 0#32 then pure (.br 0 L) else
                    let s12 : BitVec 32 := L.l0
                    let s13 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store16 8 s12 s13) fun () =>
                    pure (.br 3 L))) fun L =>
                let s14 : BitVec 32 := L.l3
                bind (loadI32 .i32Load8_u 14 s14) fun (s15 : BitVec 32) =>
                let L := L.set_l4 s15
                let s16 : BitVec 32 := s15 &&& (127#32)
                let s17 : BitVec 64 := s16.zeroExtend 64
                let s18 : BitVec 32 := L.l3
                bind (loadI32 .i32Load8_u 11 s18) fun (s19 : BitVec 32) =>
                let L := L.set_l6 s19
                let s20 : BitVec 32 := s19 &&& (63#32)
                let s21 : BitVec 64 := s20.zeroExtend 64
                let s22 : BitVec 64 := s17 <<< (s21.toNat % 64)
                let s23 : BitVec 64 := L.l5
                let s24 : BitVec 64 := s22 ||| s23
                let L := L.set_l5 s24
                let s25 : BitVec 32 := L.l4
                let s26 : BitVec 32 := Numeric.evalI32Un .extend8_s s25
                let L := L.set_l4 s26
                let s27 : BitVec 32 := bool32 ((4294967295#32).slt s26)
                if s27 != 0#32 then pure (.br 1 L) else
                seq (block (
                    let s28 : BitVec 32 := L.l2
                    let s29 : BitVec 32 := bool32 (s28 != (1#32))
                    if s29 != 0#32 then pure (.br 0 L) else
                    let s30 : BitVec 32 := L.l0
                    let s31 : BitVec 32 := s30 + (8#32)
                    bind (loadI64 .i64Load 1048840 (0#32)) fun (s32 : BitVec 64) =>
                    bind (storeI64 .i64Store 0 s31 s32) fun () =>
                    let s33 : BitVec 32 := L.l0
                    bind (loadI64 .i64Load 1048832 (0#32)) fun (s34 : BitVec 64) =>
                    bind (storeI64 .i64Store 0 s33 s34) fun () =>
                    pure (.br 3 L))) fun L =>
                let s35 : BitVec 32 := L.l3
                let s36 : BitVec 32 := L.l6
                let s37 : BitVec 32 := s36 + (7#32)
                let s38 : BitVec 32 := s37 &&& (63#32)
                bind (storeI32 .i32Store8 11 s35 s38) fun () =>
                let s39 : BitVec 32 := L.l2
                let s40 : BitVec 32 := s39 + (4294967295#32)
                let L := L.set_l2 s40
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let s41 : BitVec 32 := L.l0
        bind (storeI32 .i32Store16 8 s41 (0#32)) fun () =>
        let s42 : BitVec 32 := L.l0
        let s43 : BitVec 32 := L.l6
        let s44 : BitVec 32 := s43 + (7#32)
        let s45 : BitVec 64 := s44.zeroExtend 64
        let s46 : BitVec 64 := (18446744073709551615#64) <<< (s45.toNat % 64)
        let s47 : BitVec 32 := L.l6
        let s48 : BitVec 32 := s47 &&& (63#32)
        let s49 : BitVec 32 := bool32 (s48.ult (57#32))
        let s50 : BitVec 64 := if s49 != 0#32 then s46 else (0#64)
        let s51 : BitVec 32 := L.l4
        let s52 : BitVec 32 := s51 &&& (64#32)
        let s53 : BitVec 32 := s52 >>> ((6#32).toNat % 32)
        let s54 : BitVec 64 := if s53 != 0#32 then s50 else (0#64)
        let s55 : BitVec 64 := L.l5
        let s56 : BitVec 64 := s54 ||| s55
        bind (storeI64 .i64Store 0 s42 s56) fun () =>
        pure (.fall L))) fun L =>
    let s57 : BitVec 32 := L.l3
    let s58 : BitVec 32 := s57 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s58 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 18. -/
structure F18 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32

@[inline] def F18.set_l0 (L : F18) (v : BitVec 32) : F18 := { L with l0 := v }
@[inline] def F18.set_l1 (L : F18) (v : BitVec 32) : F18 := { L with l1 := v }
@[inline] def F18.set_l2 (L : F18) (v : BitVec 32) : F18 := { L with l2 := v }
@[inline] def F18.set_l3 (L : F18) (v : BitVec 32) : F18 := { L with l3 := v }
@[inline] def F18.set_l4 (L : F18) (v : BitVec 32) : F18 := { L with l4 := v }
@[inline] def F18.set_l5 (L : F18) (v : BitVec 32) : F18 := { L with l5 := v }
@[inline] def F18.set_l6 (L : F18) (v : BitVec 32) : F18 := { L with l6 := v }

/-- Wasm function 18. -/
def f18 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F18 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l3 (0#32)
    let s2 : BitVec 32 := L.l2
    bind (storeI32 .i32Store8 11 s2 (0#32)) fun () =>
    let L := L.set_l4 (4#32)
    seq (block (
        seq (loop fuel L fun L =>
            let s3 : BitVec 32 := L.l2
            let s4 : BitVec 32 := s3 + (12#32)
            let s5 : BitVec 32 := L.l1
            bind (f21 fuel s4 s5) fun () =>
            seq (block (
                let s6 : BitVec 32 := L.l2
                bind (loadI32 .i32Load16_u 12 s6) fun (s7 : BitVec 32) =>
                let L := L.set_l5 s7
                let s8 : BitVec 32 := bool32 (s7 == 0#32)
                if s8 != 0#32 then pure (.br 0 L) else
                let s9 : BitVec 32 := L.l0
                let s10 : BitVec 32 := L.l5
                bind (storeI32 .i32Store16 4 s9 s10) fun () =>
                pure (.br 2 L))) fun L =>
            let s11 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_s 14 s11) fun (s12 : BitVec 32) =>
            let L := L.set_l5 s12
            let s13 : BitVec 32 := s12 &&& (127#32)
            let s14 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 11 s14) fun (s15 : BitVec 32) =>
            let L := L.set_l6 s15
            let s16 : BitVec 32 := s13 <<< (s15.toNat % 32)
            let s17 : BitVec 32 := L.l3
            let s18 : BitVec 32 := s16 ||| s17
            let L := L.set_l3 s18
            seq (block (
                let s19 : BitVec 32 := L.l5
                let s20 : BitVec 32 := bool32 ((4294967295#32).slt s19)
                if s20 != 0#32 then pure (.br 0 L) else
                seq (block (
                    let s21 : BitVec 32 := L.l4
                    if s21 != 0#32 then pure (.br 0 L) else
                    let s22 : BitVec 32 := L.l0
                    bind (storeI64 .i64Store 0 s22 (17179869184#64)) fun () =>
                    pure (.br 3 L))) fun L =>
                let s23 : BitVec 32 := L.l2
                let s24 : BitVec 32 := L.l6
                let s25 : BitVec 32 := s24 + (7#32)
                let s26 : BitVec 32 := s25 &&& (31#32)
                bind (storeI32 .i32Store8 11 s23 s26) fun () =>
                let s27 : BitVec 32 := L.l4
                let s28 : BitVec 32 := s27 + (4294967295#32)
                let L := L.set_l4 s28
                pure (.br 1 L))) fun L =>
            pure (.fall L)) fun L =>
        let s29 : BitVec 32 := L.l0
        bind (storeI32 .i32Store16 4 s29 (0#32)) fun () =>
        let s30 : BitVec 32 := L.l0
        let s31 : BitVec 32 := L.l6
        let s32 : BitVec 32 := s31 + (7#32)
        let s33 : BitVec 32 := (4294967295#32) <<< (s32.toNat % 32)
        let s34 : BitVec 32 := L.l6
        let s35 : BitVec 32 := s34 &&& (31#32)
        let s36 : BitVec 32 := bool32 (s35.ult (25#32))
        let s37 : BitVec 32 := if s36 != 0#32 then s33 else (0#32)
        let s38 : BitVec 32 := L.l5
        let s39 : BitVec 32 := bool32 ((63#32).ult s38)
        let s40 : BitVec 32 := if s39 != 0#32 then s37 else (0#32)
        let s41 : BitVec 32 := L.l3
        let s42 : BitVec 32 := s40 ||| s41
        bind (storeI32 .i32Store 0 s30 s42) fun () =>
        pure (.fall L))) fun L =>
    let s43 : BitVec 32 := L.l2
    let s44 : BitVec 32 := s43 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s44 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 20. -/
structure F20 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 64 := 0#64
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32

@[inline] def F20.set_l0 (L : F20) (v : BitVec 32) : F20 := { L with l0 := v }
@[inline] def F20.set_l1 (L : F20) (v : BitVec 32) : F20 := { L with l1 := v }
@[inline] def F20.set_l2 (L : F20) (v : BitVec 32) : F20 := { L with l2 := v }
@[inline] def F20.set_l3 (L : F20) (v : BitVec 64) : F20 := { L with l3 := v }
@[inline] def F20.set_l4 (L : F20) (v : BitVec 32) : F20 := { L with l4 := v }
@[inline] def F20.set_l5 (L : F20) (v : BitVec 32) : F20 := { L with l5 := v }
@[inline] def F20.set_l6 (L : F20) (v : BitVec 32) : F20 := { L with l6 := v }

/-- Wasm function 20. -/
def f20 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F20 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l2
    bind (storeI32 .i32Store8 11 s2 (0#32)) fun () =>
    let L := L.set_l3 (0#64)
    let L := L.set_l4 (9#32)
    seq (block (
        seq (loop fuel L fun L =>
            let s3 : BitVec 32 := L.l2
            let s4 : BitVec 32 := s3 + (12#32)
            let s5 : BitVec 32 := L.l1
            bind (f21 fuel s4 s5) fun () =>
            seq (block (
                let s6 : BitVec 32 := L.l2
                bind (loadI32 .i32Load16_u 12 s6) fun (s7 : BitVec 32) =>
                let L := L.set_l5 s7
                let s8 : BitVec 32 := bool32 (s7 == 0#32)
                if s8 != 0#32 then pure (.br 0 L) else
                let s9 : BitVec 32 := L.l0
                let s10 : BitVec 32 := L.l5
                bind (storeI32 .i32Store16 8 s9 s10) fun () =>
                pure (.br 2 L))) fun L =>
            let s11 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_s 14 s11) fun (s12 : BitVec 32) =>
            let L := L.set_l5 s12
            let s13 : BitVec 32 := s12 &&& (127#32)
            let s14 : BitVec 64 := s13.zeroExtend 64
            let s15 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 11 s15) fun (s16 : BitVec 32) =>
            let L := L.set_l6 s16
            let s17 : BitVec 32 := s16 &&& (63#32)
            let s18 : BitVec 64 := s17.zeroExtend 64
            let s19 : BitVec 64 := s14 <<< (s18.toNat % 64)
            let s20 : BitVec 64 := L.l3
            let s21 : BitVec 64 := s19 ||| s20
            let L := L.set_l3 s21
            seq (block (
                let s22 : BitVec 32 := L.l5
                let s23 : BitVec 32 := bool32 (s22.slt (0#32))
                if s23 != 0#32 then pure (.br 0 L) else
                let s24 : BitVec 32 := L.l0
                let s25 : BitVec 64 := L.l3
                bind (storeI64 .i64Store 0 s24 s25) fun () =>
                let s26 : BitVec 32 := L.l0
                bind (storeI32 .i32Store16 8 s26 (0#32)) fun () =>
                pure (.br 2 L))) fun L =>
            seq (block (
                let s27 : BitVec 32 := L.l4
                let s28 : BitVec 32 := bool32 (s27 == 0#32)
                if s28 != 0#32 then pure (.br 0 L) else
                let s29 : BitVec 32 := L.l2
                let s30 : BitVec 32 := L.l6
                let s31 : BitVec 32 := s30 + (7#32)
                let s32 : BitVec 32 := s31 &&& (63#32)
                bind (storeI32 .i32Store8 11 s29 s32) fun () =>
                let s33 : BitVec 32 := L.l4
                let s34 : BitVec 32 := s33 + (4294967295#32)
                let L := L.set_l4 s34
                pure (.br 1 L))) fun L =>
            pure (.fall L)) fun L =>
        let s35 : BitVec 32 := L.l0
        let s36 : BitVec 32 := s35 + (8#32)
        bind (loadI64 .i64Load 1048840 (0#32)) fun (s37 : BitVec 64) =>
        bind (storeI64 .i64Store 0 s36 s37) fun () =>
        let s38 : BitVec 32 := L.l0
        bind (loadI64 .i64Load 1048832 (0#32)) fun (s39 : BitVec 64) =>
        bind (storeI64 .i64Store 0 s38 s39) fun () =>
        pure (.fall L))) fun L =>
    let s40 : BitVec 32 := L.l2
    let s41 : BitVec 32 := s40 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s41 }) fun () =>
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
  l7 : BitVec 64 := 0#64

@[inline] def F10.set_l0 (L : F10) (v : BitVec 32) : F10 := { L with l0 := v }
@[inline] def F10.set_l1 (L : F10) (v : BitVec 32) : F10 := { L with l1 := v }
@[inline] def F10.set_l2 (L : F10) (v : BitVec 32) : F10 := { L with l2 := v }
@[inline] def F10.set_l3 (L : F10) (v : BitVec 32) : F10 := { L with l3 := v }
@[inline] def F10.set_l4 (L : F10) (v : BitVec 32) : F10 := { L with l4 := v }
@[inline] def F10.set_l5 (L : F10) (v : BitVec 32) : F10 := { L with l5 := v }
@[inline] def F10.set_l6 (L : F10) (v : BitVec 32) : F10 := { L with l6 := v }
@[inline] def F10.set_l7 (L : F10) (v : BitVec 64) : F10 := { L with l7 := v }

/-- Wasm function 10. -/
def f10 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) : M (Unit) :=
  let L : F10 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (48#32)
    let L := L.set_l5 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l6 (1048796#32)
    seq (block (
        seq (block (
            seq (block (
                seq (block (
                    seq (block (
                        seq (block (
                            let s2 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load8_u 4 s2) fun (s3 : BitVec 32) =>
                            match s3.toNat with
                            | 0 => pure (.br 2 L)
                            | 1 => pure (.br 1 L)
                            | 2 => pure (.br 0 L)
                            | _ => pure (.br 2 L))) fun L =>
                        let L := L.set_l6 (1048804#32)
                        pure (.br 1 L))) fun L =>
                    seq (block (
                        let s4 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 0 s4) fun (s5 : BitVec 32) =>
                        let L := L.set_l1 s5
                        let s6 : BitVec 32 := L.l2
                        let s7 : BitVec 32 := bool32 (s5.ult s6)
                        if s7 != 0#32 then pure (.br 0 L) else
                        let s8 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s8 (133143986176#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    seq (block (
                        let s9 : BitVec 32 := L.l1
                        let s10 : BitVec 32 := s9 <<< ((2#32).toNat % 32)
                        let s11 : BitVec 32 := s10 + (9601300#32)
                        bind (loadI32 .i32Load 0 s11) fun (s12 : BitVec 32) =>
                        let L := L.set_l6 s12
                        let s13 : BitVec 32 := L.l3
                        let s14 : BitVec 32 := bool32 (s12.ult s13)
                        if s14 != 0#32 then pure (.br 0 L) else
                        let s15 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s15 (137438953472#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    seq (block (
                        seq (block (
                            let s16 : BitVec 32 := L.l6
                            let s17 : BitVec 32 := s16 * (12#32)
                            let L := L.set_l6 s17
                            let s18 : BitVec 32 := s17 + (9502996#32)
                            bind (loadI32 .i32Load 0 s18) fun (s19 : BitVec 32) =>
                            if s19 != 0#32 then pure (.br 0 L) else
                            let s20 : BitVec 32 := L.l6
                            let s21 : BitVec 32 := s20 + (9503000#32)
                            bind (loadI32 .i32Load 0 s21) fun (s22 : BitVec 32) =>
                            let s23 : BitVec 32 := bool32 (s22 != (1#32))
                            if s23 != 0#32 then pure (.br 0 L) else
                            let s24 : BitVec 32 := L.l6
                            let s25 : BitVec 32 := s24 + (9503004#32)
                            bind (loadI32 .i32Load8_u 0 s25) fun (s26 : BitVec 32) =>
                            let s27 : BitVec 32 := s26 &&& (255#32)
                            let s28 : BitVec 32 := bool32 (s27 == (127#32))
                            if s28 != 0#32 then pure (.br 1 L) else
                            pure (.fall L))) fun L =>
                        let s29 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s29 (137438953472#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    let s30 : BitVec 32 := L.l1
                    let s31 : BitVec 32 := s30 <<< ((3#32).toNat % 32)
                    let s32 : BitVec 32 := s31 + (9437460#32)
                    bind (loadI64 .i64Load 0 s32) fun (s33 : BitVec 64) =>
                    let L := L.set_l7 s33
                    let s34 : BitVec 32 := L.l5
                    bind (storeI32 .i32Store 20 s34 (0#32)) fun () =>
                    let s35 : BitVec 32 := L.l5
                    let s36 : BitVec 64 := L.l7
                    bind (storeI64 .i64Store 12 s35 s36) fun () =>
                    let s37 : BitVec 32 := L.l5
                    let s38 : BitVec 32 := s37 + (24#32)
                    let s39 : BitVec 32 := L.l5
                    let s40 : BitVec 32 := s39 + (12#32)
                    bind (f9 fuel s38 s40) fun () =>
                    let s41 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load16_u 28 s41) fun (s42 : BitVec 32) =>
                    let L := L.set_l1 s42
                    if s42 != 0#32 then pure (.br 2 L) else
                    let s43 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 24 s43) fun (s44 : BitVec 32) =>
                    if s44 != 0#32 then pure (.br 1 L) else
                    let L := L.set_l1 (3#32)
                    let s45 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 20 s45) fun (s46 : BitVec 32) =>
                    let L := L.set_l6 s46
                    let s47 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 16 s47) fun (s48 : BitVec 32) =>
                    let s49 : BitVec 32 := bool32 (s48.ule s46)
                    if s49 != 0#32 then pure (.br 2 L) else
                    let s50 : BitVec 32 := L.l5
                    let s51 : BitVec 32 := L.l6
                    let s52 : BitVec 32 := s51 + (1#32)
                    bind (storeI32 .i32Store 20 s50 s52) fun () =>
                    seq (block (
                        seq (block (
                            let s53 : BitVec 32 := L.l5
                            bind (loadI32 .i32Load 12 s53) fun (s54 : BitVec 32) =>
                            let s55 : BitVec 32 := L.l6
                            let s56 : BitVec 32 := s54 + s55
                            bind (loadI32 .i32Load8_u 0 s56) fun (s57 : BitVec 32) =>
                            let L := L.set_l1 s57
                            let s58 : BitVec 32 := bool32 (s57 == (35#32))
                            if s58 != 0#32 then pure (.br 0 L) else
                            let s59 : BitVec 32 := L.l1
                            let s60 : BitVec 32 := bool32 (s59 != (65#32))
                            if s60 != 0#32 then pure (.br 3 L) else
                            let s61 : BitVec 32 := L.l5
                            let s62 : BitVec 32 := s61 + (32#32)
                            let s63 : BitVec 32 := L.l5
                            let s64 : BitVec 32 := s63 + (12#32)
                            bind (f18 fuel s62 s64) fun () =>
                            let s65 : BitVec 32 := L.l5
                            let s66 : BitVec 32 := s65 + (32#32)
                            let L := L.set_l3 s66
                            let s67 : BitVec 32 := L.l5
                            bind (loadI32 .i32Load16_u 36 s67) fun (s68 : BitVec 32) =>
                            let L := L.set_l1 s68
                            if s68 != 0#32 then pure (.br 4 L) else
                            pure (.br 1 L))) fun L =>
                        let s69 : BitVec 32 := L.l5
                        let s70 : BitVec 32 := s69 + (40#32)
                        let s71 : BitVec 32 := L.l5
                        let s72 : BitVec 32 := s71 + (12#32)
                        bind (f9 fuel s70 s72) fun () =>
                        let s73 : BitVec 32 := L.l5
                        bind (loadI32 .i32Load16_u 44 s73) fun (s74 : BitVec 32) =>
                        let L := L.set_l1 s74
                        if s74 != 0#32 then pure (.br 3 L) else
                        let L := L.set_l1 (34#32)
                        let s75 : BitVec 32 := L.l5
                        bind (loadI32 .i32Load 40 s75) fun (s76 : BitVec 32) =>
                        let L := L.set_l6 s76
                        let s77 : BitVec 32 := L.l4
                        let s78 : BitVec 32 := bool32 (s77.ule s76)
                        if s78 != 0#32 then pure (.br 3 L) else
                        let s79 : BitVec 32 := L.l6
                        let s80 : BitVec 32 := s79 <<< ((3#32).toNat % 32)
                        let L := L.set_l6 s80
                        let s81 : BitVec 32 := s80 + (9634072#32)
                        bind (loadI32 .i32Load8_u 0 s81) fun (s82 : BitVec 32) =>
                        let s83 : BitVec 32 := bool32 (s82 == 0#32)
                        if s83 != 0#32 then pure (.br 3 L) else
                        let s84 : BitVec 32 := L.l6
                        let s85 : BitVec 32 := s84 + (9634068#32)
                        let L := L.set_l3 s85
                        pure (.fall L))) fun L =>
                    let L := L.set_l1 (3#32)
                    let s86 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 20 s86) fun (s87 : BitVec 32) =>
                    let L := L.set_l6 s87
                    let s88 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 16 s88) fun (s89 : BitVec 32) =>
                    let L := L.set_l2 s89
                    let s90 : BitVec 32 := bool32 (s89.ule s87)
                    if s90 != 0#32 then pure (.br 2 L) else
                    let s91 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 12 s91) fun (s92 : BitVec 32) =>
                    let s93 : BitVec 32 := L.l6
                    let s94 : BitVec 32 := s92 + s93
                    bind (loadI32 .i32Load8_u 0 s94) fun (s95 : BitVec 32) =>
                    let s96 : BitVec 32 := bool32 (s95 != (11#32))
                    if s96 != 0#32 then pure (.br 1 L) else
                    let L := L.set_l1 (33#32)
                    let s97 : BitVec 32 := L.l2
                    let s98 : BitVec 32 := L.l6
                    let s99 : BitVec 32 := s98 + (1#32)
                    let s100 : BitVec 32 := bool32 (s97 != s99)
                    if s100 != 0#32 then pure (.br 2 L) else
                    let s101 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 0 s101) fun (s102 : BitVec 32) =>
                    let L := L.set_l1 s102
                    let s103 : BitVec 32 := L.l5
                    bind (storeI32 .i32Store16 8 s103 (0#32)) fun () =>
                    let s104 : BitVec 32 := L.l5
                    let s105 : BitVec 32 := L.l1
                    bind (storeI32 .i32Store 4 s104 s105) fun () =>
                    let s106 : BitVec 32 := L.l5
                    let s107 : BitVec 32 := s106 + (4#32)
                    let L := L.set_l6 s107
                    pure (.fall L))) fun L =>
                let s108 : BitVec 32 := L.l0
                let s109 : BitVec 32 := L.l6
                bind (loadI64 .i64Load 0 s109) fun (s110 : BitVec 64) =>
                bind (storeI64 .i64Store 0 s108 s110) fun () =>
                pure (.br 2 L))) fun L =>
            let L := L.set_l1 (33#32)
            pure (.fall L))) fun L =>
        let s111 : BitVec 32 := L.l0
        let s112 : BitVec 32 := L.l1
        bind (storeI32 .i32Store16 4 s111 s112) fun () =>
        pure (.fall L))) fun L =>
    let s113 : BitVec 32 := L.l5
    let s114 : BitVec 32 := s113 + (48#32)
    bind (modifyGlobals fun g => { g with g0 := s114 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 13. -/
structure F13 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32

@[inline] def F13.set_l0 (L : F13) (v : BitVec 32) : F13 := { L with l0 := v }
@[inline] def F13.set_l1 (L : F13) (v : BitVec 32) : F13 := { L with l1 := v }
@[inline] def F13.set_l2 (L : F13) (v : BitVec 32) : F13 := { L with l2 := v }
@[inline] def F13.set_l3 (L : F13) (v : BitVec 32) : F13 := { L with l3 := v }
@[inline] def F13.set_l4 (L : F13) (v : BitVec 32) : F13 := { L with l4 := v }
@[inline] def F13.set_l5 (L : F13) (v : BitVec 32) : F13 := { L with l5 := v }

/-- Wasm function 13. -/
def f13 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) : M (Unit) :=
  let L : F13 := { l0 := l0, l1 := l1, l2 := l2 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (32#32)
    let L := L.set_l3 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l3
    let s3 : BitVec 32 := s2 + (8#32)
    let s4 : BitVec 32 := L.l1
    bind (f21 fuel s3 s4) fun () =>
    seq (block (
        seq (block (
            let s5 : BitVec 32 := L.l3
            bind (loadI32 .i32Load16_u 8 s5) fun (s6 : BitVec 32) =>
            let L := L.set_l4 s6
            let s7 : BitVec 32 := bool32 (s6 == 0#32)
            if s7 != 0#32 then pure (.br 0 L) else
            let s8 : BitVec 32 := L.l0
            let s9 : BitVec 32 := L.l4
            bind (storeI32 .i32Store16 8 s8 s9) fun () =>
            pure (.br 1 L))) fun L =>
        seq (block (
            seq (block (
                seq (block (
                    let s10 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load8_u 10 s10) fun (s11 : BitVec 32) =>
                    let L := L.set_l4 s11
                    let s12 : BitVec 32 := bool32 (s11 == (35#32))
                    if s12 != 0#32 then pure (.br 0 L) else
                    let s13 : BitVec 32 := L.l4
                    let s14 : BitVec 32 := bool32 (s13 != (65#32))
                    if s14 != 0#32 then pure (.br 2 L) else
                    let s15 : BitVec 32 := L.l3
                    let s16 : BitVec 32 := s15 + (12#32)
                    let s17 : BitVec 32 := L.l1
                    bind (f18 fuel s16 s17) fun () =>
                    seq (block (
                        let s18 : BitVec 32 := L.l3
                        bind (loadI32 .i32Load16_u 16 s18) fun (s19 : BitVec 32) =>
                        let L := L.set_l4 s19
                        let s20 : BitVec 32 := bool32 (s19 == 0#32)
                        if s20 != 0#32 then pure (.br 0 L) else
                        let s21 : BitVec 32 := L.l0
                        let s22 : BitVec 32 := L.l4
                        bind (storeI32 .i32Store16 8 s21 s22) fun () =>
                        pure (.br 4 L))) fun L =>
                    let L := L.set_l4 (1#32)
                    let s23 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 12 s23) fun (s24 : BitVec 32) =>
                    let L := L.set_l2 s24
                    pure (.br 1 L))) fun L =>
                let s25 : BitVec 32 := L.l3
                let s26 : BitVec 32 := s25 + (20#32)
                let s27 : BitVec 32 := L.l1
                bind (f9 fuel s26 s27) fun () =>
                seq (block (
                    let s28 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load16_u 24 s28) fun (s29 : BitVec 32) =>
                    let L := L.set_l4 s29
                    let s30 : BitVec 32 := bool32 (s29 == 0#32)
                    if s30 != 0#32 then pure (.br 0 L) else
                    let s31 : BitVec 32 := L.l0
                    let s32 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store16 8 s31 s32) fun () =>
                    pure (.br 3 L))) fun L =>
                let L := L.set_l4 (0#32)
                seq (block (
                    let s33 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 20 s33) fun (s34 : BitVec 32) =>
                    let L := L.set_l5 s34
                    let s35 : BitVec 32 := L.l2
                    let s36 : BitVec 32 := bool32 (s34.ult s35)
                    if s36 != 0#32 then pure (.br 0 L) else
                    pure (.br 1 L))) fun L =>
                let s37 : BitVec 32 := L.l5
                let s38 : BitVec 32 := s37 <<< ((3#32).toNat % 32)
                let L := L.set_l5 s38
                let s39 : BitVec 32 := s38 + (9634072#32)
                bind (loadI32 .i32Load8_u 0 s39) fun (s40 : BitVec 32) =>
                let s41 : BitVec 32 := bool32 (s40 == 0#32)
                if s41 != 0#32 then pure (.br 0 L) else
                let s42 : BitVec 32 := L.l5
                let s43 : BitVec 32 := s42 + (9634068#32)
                bind (loadI32 .i32Load 0 s43) fun (s44 : BitVec 32) =>
                let L := L.set_l2 s44
                let L := L.set_l4 (1#32)
                pure (.fall L))) fun L =>
            let s45 : BitVec 32 := L.l3
            let s46 : BitVec 32 := s45 + (28#32)
            let s47 : BitVec 32 := L.l1
            bind (f21 fuel s46 s47) fun () =>
            seq (block (
                let s48 : BitVec 32 := L.l3
                bind (loadI32 .i32Load16_u 28 s48) fun (s49 : BitVec 32) =>
                let L := L.set_l1 s49
                let s50 : BitVec 32 := bool32 (s49 == 0#32)
                if s50 != 0#32 then pure (.br 0 L) else
                let s51 : BitVec 32 := L.l0
                let s52 : BitVec 32 := L.l1
                bind (storeI32 .i32Store16 8 s51 s52) fun () =>
                pure (.br 2 L))) fun L =>
            seq (block (
                let s53 : BitVec 32 := L.l3
                bind (loadI32 .i32Load8_u 30 s53) fun (s54 : BitVec 32) =>
                let s55 : BitVec 32 := bool32 (s54 == (11#32))
                if s55 != 0#32 then pure (.br 0 L) else
                let s56 : BitVec 32 := L.l0
                let s57 : BitVec 32 := s56 + (8#32)
                bind (loadI32 .i32Load 1048792 (0#32)) fun (s58 : BitVec 32) =>
                bind (storeI32 .i32Store 0 s57 s58) fun () =>
                let s59 : BitVec 32 := L.l0
                bind (loadI64 .i64Load 1048784 (0#32)) fun (s60 : BitVec 64) =>
                bind (storeI64 .i64Store 0 s59 s60) fun () =>
                pure (.br 2 L))) fun L =>
            let s61 : BitVec 32 := L.l0
            bind (storeI32 .i32Store16 5 s61 (0#32)) fun () =>
            let s62 : BitVec 32 := L.l0
            let s63 : BitVec 32 := L.l4
            bind (storeI32 .i32Store8 4 s62 s63) fun () =>
            let s64 : BitVec 32 := L.l0
            let s65 : BitVec 32 := L.l2
            bind (storeI32 .i32Store 0 s64 s65) fun () =>
            let s66 : BitVec 32 := L.l0
            bind (storeI32 .i32Store16 8 s66 (0#32)) fun () =>
            let s67 : BitVec 32 := L.l0
            let s68 : BitVec 32 := s67 + (7#32)
            bind (storeI32 .i32Store8 0 s68 (0#32)) fun () =>
            pure (.br 1 L))) fun L =>
        let s69 : BitVec 32 := L.l0
        let s70 : BitVec 32 := s69 + (8#32)
        bind (loadI32 .i32Load 1048792 (0#32)) fun (s71 : BitVec 32) =>
        bind (storeI32 .i32Store 0 s70 s71) fun () =>
        let s72 : BitVec 32 := L.l0
        bind (loadI64 .i64Load 1048784 (0#32)) fun (s73 : BitVec 64) =>
        bind (storeI64 .i64Store 0 s72 s73) fun () =>
        pure (.fall L))) fun L =>
    let s74 : BitVec 32 := L.l3
    let s75 : BitVec 32 := s74 + (32#32)
    bind (modifyGlobals fun g => { g with g0 := s75 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 14. -/
structure F14 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32

@[inline] def F14.set_l0 (L : F14) (v : BitVec 32) : F14 := { L with l0 := v }
@[inline] def F14.set_l1 (L : F14) (v : BitVec 32) : F14 := { L with l1 := v }
@[inline] def F14.set_l2 (L : F14) (v : BitVec 32) : F14 := { L with l2 := v }
@[inline] def F14.set_l3 (L : F14) (v : BitVec 32) : F14 := { L with l3 := v }

/-- Wasm function 14. -/
def f14 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F14 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (32#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l2
    let s3 : BitVec 32 := s2 + (12#32)
    let s4 : BitVec 32 := L.l1
    bind (f21 fuel s3 s4) fun () =>
    seq (block (
        seq (block (
            let s5 : BitVec 32 := L.l2
            bind (loadI32 .i32Load16_u 12 s5) fun (s6 : BitVec 32) =>
            let L := L.set_l3 s6
            let s7 : BitVec 32 := bool32 (s6 == 0#32)
            if s7 != 0#32 then pure (.br 0 L) else
            let s8 : BitVec 32 := L.l0
            let s9 : BitVec 32 := L.l3
            bind (storeI32 .i32Store16 0 s8 s9) fun () =>
            pure (.br 1 L))) fun L =>
        seq (block (
            let s10 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 14 s10) fun (s11 : BitVec 32) =>
            let L := L.set_l3 s11
            let s12 : BitVec 32 := s11 + (4294967197#32)
            let s13 : BitVec 32 := s12 &&& (255#32)
            let s14 : BitVec 32 := bool32 ((2#32).ule s13)
            if s14 != 0#32 then pure (.br 0 L) else
            let s15 : BitVec 32 := L.l2
            let s16 : BitVec 32 := s15 + (16#32)
            let s17 : BitVec 32 := L.l1
            bind (f15 fuel s16 s17 (5#32)) fun () =>
            let s18 : BitVec 32 := L.l2
            bind (loadI32 .i32Load16_u 24 s18) fun (s19 : BitVec 32) =>
            let L := L.set_l1 s19
            let s20 : BitVec 32 := bool32 (s19 == 0#32)
            if s20 != 0#32 then pure (.br 0 L) else
            let s21 : BitVec 32 := L.l0
            let s22 : BitVec 32 := L.l1
            bind (storeI32 .i32Store16 0 s21 s22) fun () =>
            pure (.br 1 L))) fun L =>
        let s23 : BitVec 32 := L.l0
        let s24 : BitVec 32 := L.l3
        bind (storeI32 .i32Store8 2 s23 s24) fun () =>
        let s25 : BitVec 32 := L.l0
        bind (storeI32 .i32Store16 0 s25 (0#32)) fun () =>
        pure (.fall L))) fun L =>
    let s26 : BitVec 32 := L.l2
    let s27 : BitVec 32 := s26 + (32#32)
    bind (modifyGlobals fun g => { g with g0 := s27 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 16. -/
structure F16 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F16.set_l0 (L : F16) (v : BitVec 32) : F16 := { L with l0 := v }
@[inline] def F16.set_l1 (L : F16) (v : BitVec 32) : F16 := { L with l1 := v }
@[inline] def F16.set_l2 (L : F16) (v : BitVec 32) : F16 := { L with l2 := v }
@[inline] def F16.set_r0 (L : F16) (v : BitVec 32) : F16 := { L with r0 := v }

/-- Wasm function 16. -/
def f16 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F16 := { l0 := l0 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l1 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l1
    let s3 : BitVec 32 := L.l0
    bind (f9 fuel s2 s3) fun () =>
    seq (block (
        let s4 : BitVec 32 := L.l1
        bind (loadI32 .i32Load16_u 4 s4) fun (s5 : BitVec 32) =>
        let L := L.set_l2 s5
        if s5 != 0#32 then pure (.br 0 L) else
        let s6 : BitVec 32 := L.l1
        let s7 : BitVec 32 := s6 + (8#32)
        let s8 : BitVec 32 := L.l0
        bind (f9 fuel s7 s8) fun () =>
        let L := L.set_l2 (0#32)
        let s9 : BitVec 32 := L.l1
        bind (loadI32 .i32Load16_u 12 s9) fun (s10 : BitVec 32) =>
        let L := L.set_l0 s10
        let s11 : BitVec 32 := bool32 (s10 == 0#32)
        if s11 != 0#32 then pure (.br 0 L) else
        let s12 : BitVec 32 := L.l0
        let L := L.set_l2 s12
        pure (.fall L))) fun L =>
    let s13 : BitVec 32 := L.l1
    let s14 : BitVec 32 := s13 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s14 }) fun () =>
    let s15 : BitVec 32 := L.l2
    pure (.fall (L.set_r0 s15)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 22. -/
structure F22 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 64 := 0#64

@[inline] def F22.set_l0 (L : F22) (v : BitVec 32) : F22 := { L with l0 := v }
@[inline] def F22.set_l1 (L : F22) (v : BitVec 32) : F22 := { L with l1 := v }
@[inline] def F22.set_l2 (L : F22) (v : BitVec 32) : F22 := { L with l2 := v }
@[inline] def F22.set_l3 (L : F22) (v : BitVec 32) : F22 := { L with l3 := v }
@[inline] def F22.set_l4 (L : F22) (v : BitVec 32) : F22 := { L with l4 := v }
@[inline] def F22.set_l5 (L : F22) (v : BitVec 32) : F22 := { L with l5 := v }
@[inline] def F22.set_l6 (L : F22) (v : BitVec 32) : F22 := { L with l6 := v }
@[inline] def F22.set_l7 (L : F22) (v : BitVec 64) : F22 := { L with l7 := v }

/-- Wasm function 22. -/
def f22 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) : M (Unit) :=
  let L : F22 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (48#32)
    let L := L.set_l5 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l6 (1048812#32)
    seq (block (
        seq (block (
            seq (block (
                seq (block (
                    seq (block (
                        seq (block (
                            let s2 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load8_u 4 s2) fun (s3 : BitVec 32) =>
                            match s3.toNat with
                            | 0 => pure (.br 2 L)
                            | 1 => pure (.br 1 L)
                            | 2 => pure (.br 0 L)
                            | _ => pure (.br 2 L))) fun L =>
                        let L := L.set_l6 (1048820#32)
                        pure (.br 1 L))) fun L =>
                    seq (block (
                        let s4 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 0 s4) fun (s5 : BitVec 32) =>
                        let L := L.set_l1 s5
                        let s6 : BitVec 32 := L.l2
                        let s7 : BitVec 32 := bool32 (s5.ult s6)
                        if s7 != 0#32 then pure (.br 0 L) else
                        let s8 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s8 (103079215104#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    seq (block (
                        let s9 : BitVec 32 := L.l1
                        let s10 : BitVec 32 := s9 <<< ((2#32).toNat % 32)
                        let s11 : BitVec 32 := s10 + (9601300#32)
                        bind (loadI32 .i32Load 0 s11) fun (s12 : BitVec 32) =>
                        let L := L.set_l6 s12
                        let s13 : BitVec 32 := L.l3
                        let s14 : BitVec 32 := bool32 (s12.ult s13)
                        if s14 != 0#32 then pure (.br 0 L) else
                        let s15 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s15 (107374182400#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    seq (block (
                        seq (block (
                            let s16 : BitVec 32 := L.l6
                            let s17 : BitVec 32 := s16 * (12#32)
                            let L := L.set_l6 s17
                            let s18 : BitVec 32 := s17 + (9502996#32)
                            bind (loadI32 .i32Load 0 s18) fun (s19 : BitVec 32) =>
                            if s19 != 0#32 then pure (.br 0 L) else
                            let s20 : BitVec 32 := L.l6
                            let s21 : BitVec 32 := s20 + (9503000#32)
                            bind (loadI32 .i32Load 0 s21) fun (s22 : BitVec 32) =>
                            let s23 : BitVec 32 := bool32 (s22 != (1#32))
                            if s23 != 0#32 then pure (.br 0 L) else
                            let s24 : BitVec 32 := L.l6
                            let s25 : BitVec 32 := s24 + (9503004#32)
                            bind (loadI32 .i32Load8_u 0 s25) fun (s26 : BitVec 32) =>
                            let s27 : BitVec 32 := s26 &&& (255#32)
                            let s28 : BitVec 32 := bool32 (s27 == (127#32))
                            if s28 != 0#32 then pure (.br 1 L) else
                            pure (.fall L))) fun L =>
                        let s29 : BitVec 32 := L.l0
                        bind (storeI64 .i64Store 0 s29 (107374182400#64)) fun () =>
                        pure (.br 4 L))) fun L =>
                    let s30 : BitVec 32 := L.l1
                    let s31 : BitVec 32 := s30 <<< ((3#32).toNat % 32)
                    let s32 : BitVec 32 := s31 + (9437460#32)
                    bind (loadI64 .i64Load 0 s32) fun (s33 : BitVec 64) =>
                    let L := L.set_l7 s33
                    let s34 : BitVec 32 := L.l5
                    bind (storeI32 .i32Store 20 s34 (0#32)) fun () =>
                    let s35 : BitVec 32 := L.l5
                    let s36 : BitVec 64 := L.l7
                    bind (storeI64 .i64Store 12 s35 s36) fun () =>
                    let s37 : BitVec 32 := L.l5
                    let s38 : BitVec 32 := s37 + (24#32)
                    let s39 : BitVec 32 := L.l5
                    let s40 : BitVec 32 := s39 + (12#32)
                    bind (f9 fuel s38 s40) fun () =>
                    let s41 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load16_u 28 s41) fun (s42 : BitVec 32) =>
                    let L := L.set_l1 s42
                    if s42 != 0#32 then pure (.br 2 L) else
                    let s43 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 24 s43) fun (s44 : BitVec 32) =>
                    if s44 != 0#32 then pure (.br 1 L) else
                    let L := L.set_l1 (3#32)
                    let s45 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 20 s45) fun (s46 : BitVec 32) =>
                    let L := L.set_l6 s46
                    let s47 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 16 s47) fun (s48 : BitVec 32) =>
                    let s49 : BitVec 32 := bool32 (s48.ule s46)
                    if s49 != 0#32 then pure (.br 2 L) else
                    let s50 : BitVec 32 := L.l5
                    let s51 : BitVec 32 := L.l6
                    let s52 : BitVec 32 := s51 + (1#32)
                    bind (storeI32 .i32Store 20 s50 s52) fun () =>
                    seq (block (
                        seq (block (
                            let s53 : BitVec 32 := L.l5
                            bind (loadI32 .i32Load 12 s53) fun (s54 : BitVec 32) =>
                            let s55 : BitVec 32 := L.l6
                            let s56 : BitVec 32 := s54 + s55
                            bind (loadI32 .i32Load8_u 0 s56) fun (s57 : BitVec 32) =>
                            let L := L.set_l1 s57
                            let s58 : BitVec 32 := bool32 (s57 == (35#32))
                            if s58 != 0#32 then pure (.br 0 L) else
                            let s59 : BitVec 32 := L.l1
                            let s60 : BitVec 32 := bool32 (s59 != (65#32))
                            if s60 != 0#32 then pure (.br 3 L) else
                            let s61 : BitVec 32 := L.l5
                            let s62 : BitVec 32 := s61 + (32#32)
                            let s63 : BitVec 32 := L.l5
                            let s64 : BitVec 32 := s63 + (12#32)
                            bind (f18 fuel s62 s64) fun () =>
                            let s65 : BitVec 32 := L.l5
                            let s66 : BitVec 32 := s65 + (32#32)
                            let L := L.set_l3 s66
                            let s67 : BitVec 32 := L.l5
                            bind (loadI32 .i32Load16_u 36 s67) fun (s68 : BitVec 32) =>
                            let L := L.set_l1 s68
                            if s68 != 0#32 then pure (.br 4 L) else
                            pure (.br 1 L))) fun L =>
                        let s69 : BitVec 32 := L.l5
                        let s70 : BitVec 32 := s69 + (40#32)
                        let s71 : BitVec 32 := L.l5
                        let s72 : BitVec 32 := s71 + (12#32)
                        bind (f9 fuel s70 s72) fun () =>
                        let s73 : BitVec 32 := L.l5
                        bind (loadI32 .i32Load16_u 44 s73) fun (s74 : BitVec 32) =>
                        let L := L.set_l1 s74
                        if s74 != 0#32 then pure (.br 3 L) else
                        let L := L.set_l1 (27#32)
                        let s75 : BitVec 32 := L.l5
                        bind (loadI32 .i32Load 40 s75) fun (s76 : BitVec 32) =>
                        let L := L.set_l6 s76
                        let s77 : BitVec 32 := L.l4
                        let s78 : BitVec 32 := bool32 (s77.ule s76)
                        if s78 != 0#32 then pure (.br 3 L) else
                        let s79 : BitVec 32 := L.l6
                        let s80 : BitVec 32 := s79 <<< ((3#32).toNat % 32)
                        let L := L.set_l6 s80
                        let s81 : BitVec 32 := s80 + (9634072#32)
                        bind (loadI32 .i32Load8_u 0 s81) fun (s82 : BitVec 32) =>
                        let s83 : BitVec 32 := bool32 (s82 == 0#32)
                        if s83 != 0#32 then pure (.br 3 L) else
                        let s84 : BitVec 32 := L.l6
                        let s85 : BitVec 32 := s84 + (9634068#32)
                        let L := L.set_l3 s85
                        pure (.fall L))) fun L =>
                    let L := L.set_l1 (3#32)
                    let s86 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 20 s86) fun (s87 : BitVec 32) =>
                    let L := L.set_l6 s87
                    let s88 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 16 s88) fun (s89 : BitVec 32) =>
                    let L := L.set_l2 s89
                    let s90 : BitVec 32 := bool32 (s89.ule s87)
                    if s90 != 0#32 then pure (.br 2 L) else
                    let s91 : BitVec 32 := L.l5
                    bind (loadI32 .i32Load 12 s91) fun (s92 : BitVec 32) =>
                    let s93 : BitVec 32 := L.l6
                    let s94 : BitVec 32 := s92 + s93
                    bind (loadI32 .i32Load8_u 0 s94) fun (s95 : BitVec 32) =>
                    let s96 : BitVec 32 := bool32 (s95 != (11#32))
                    if s96 != 0#32 then pure (.br 1 L) else
                    let L := L.set_l1 (26#32)
                    let s97 : BitVec 32 := L.l2
                    let s98 : BitVec 32 := L.l6
                    let s99 : BitVec 32 := s98 + (1#32)
                    let s100 : BitVec 32 := bool32 (s97 != s99)
                    if s100 != 0#32 then pure (.br 2 L) else
                    let s101 : BitVec 32 := L.l3
                    bind (loadI32 .i32Load 0 s101) fun (s102 : BitVec 32) =>
                    let L := L.set_l1 s102
                    let s103 : BitVec 32 := L.l5
                    bind (storeI32 .i32Store16 8 s103 (0#32)) fun () =>
                    let s104 : BitVec 32 := L.l5
                    let s105 : BitVec 32 := L.l1
                    bind (storeI32 .i32Store 4 s104 s105) fun () =>
                    let s106 : BitVec 32 := L.l5
                    let s107 : BitVec 32 := s106 + (4#32)
                    let L := L.set_l6 s107
                    pure (.fall L))) fun L =>
                let s108 : BitVec 32 := L.l0
                let s109 : BitVec 32 := L.l6
                bind (loadI64 .i64Load 0 s109) fun (s110 : BitVec 64) =>
                bind (storeI64 .i64Store 0 s108 s110) fun () =>
                pure (.br 2 L))) fun L =>
            let L := L.set_l1 (26#32)
            pure (.fall L))) fun L =>
        let s111 : BitVec 32 := L.l0
        let s112 : BitVec 32 := L.l1
        bind (storeI32 .i32Store16 4 s111 s112) fun () =>
        pure (.fall L))) fun L =>
    let s113 : BitVec 32 := L.l5
    let s114 : BitVec 32 := s113 + (48#32)
    bind (modifyGlobals fun g => { g with g0 := s114 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 11. -/
structure F11 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 64 := 0#64

@[inline] def F11.set_l0 (L : F11) (v : BitVec 32) : F11 := { L with l0 := v }
@[inline] def F11.set_l1 (L : F11) (v : BitVec 32) : F11 := { L with l1 := v }
@[inline] def F11.set_l2 (L : F11) (v : BitVec 32) : F11 := { L with l2 := v }
@[inline] def F11.set_l3 (L : F11) (v : BitVec 32) : F11 := { L with l3 := v }
@[inline] def F11.set_l4 (L : F11) (v : BitVec 32) : F11 := { L with l4 := v }
@[inline] def F11.set_l5 (L : F11) (v : BitVec 32) : F11 := { L with l5 := v }
@[inline] def F11.set_l6 (L : F11) (v : BitVec 32) : F11 := { L with l6 := v }
@[inline] def F11.set_l7 (L : F11) (v : BitVec 64) : F11 := { L with l7 := v }

/-- Wasm function 11. -/
def f11 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) (l5 : BitVec 32) : M (Unit) :=
  let L : F11 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4, l5 := l5 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l6 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            seq (block (
                let s2 : BitVec 32 := L.l1
                bind (loadI32 .i32Load8_u 4 s2) fun (s3 : BitVec 32) =>
                if s3 != 0#32 then pure (.br 0 L) else
                let s4 : BitVec 32 := L.l2
                let L := L.set_l1 s4
                pure (.br 1 L))) fun L =>
            let L := L.set_l7 (150323855360#64)
            let s5 : BitVec 32 := L.l2
            bind (loadI32 .i32Load8_u 4 s5) fun (s6 : BitVec 32) =>
            if s6 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s7 : BitVec 32 := L.l6
        let s8 : BitVec 32 := s7 + (8#32)
        let s9 : BitVec 32 := L.l1
        let s10 : BitVec 32 := L.l3
        let s11 : BitVec 32 := L.l4
        let s12 : BitVec 32 := L.l5
        bind (f10 fuel s8 s9 s10 s11 s12) fun () =>
        let s13 : BitVec 32 := L.l6
        bind (loadI64 .i64Load 8 s13) fun (s14 : BitVec 64) =>
        let L := L.set_l7 s14
        pure (.fall L))) fun L =>
    let s15 : BitVec 32 := L.l0
    let s16 : BitVec 64 := L.l7
    bind (storeI64 .i64Store 0 s15 s16) fun () =>
    let s17 : BitVec 32 := L.l6
    let s18 : BitVec 32 := s17 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s18 }) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 12. -/
structure F12 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 64 := 0#64
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  l8 : BitVec 64 := 0#64
  l9 : BitVec 64 := 0#64
  l10 : BitVec 64 := 0#64
  r0 : BitVec 32 := 0#32

@[inline] def F12.set_l0 (L : F12) (v : BitVec 32) : F12 := { L with l0 := v }
@[inline] def F12.set_l1 (L : F12) (v : BitVec 32) : F12 := { L with l1 := v }
@[inline] def F12.set_l2 (L : F12) (v : BitVec 32) : F12 := { L with l2 := v }
@[inline] def F12.set_l3 (L : F12) (v : BitVec 32) : F12 := { L with l3 := v }
@[inline] def F12.set_l4 (L : F12) (v : BitVec 32) : F12 := { L with l4 := v }
@[inline] def F12.set_l5 (L : F12) (v : BitVec 64) : F12 := { L with l5 := v }
@[inline] def F12.set_l6 (L : F12) (v : BitVec 32) : F12 := { L with l6 := v }
@[inline] def F12.set_l7 (L : F12) (v : BitVec 32) : F12 := { L with l7 := v }
@[inline] def F12.set_l8 (L : F12) (v : BitVec 64) : F12 := { L with l8 := v }
@[inline] def F12.set_l9 (L : F12) (v : BitVec 64) : F12 := { L with l9 := v }
@[inline] def F12.set_l10 (L : F12) (v : BitVec 64) : F12 := { L with l10 := v }
@[inline] def F12.set_r0 (L : F12) (v : BitVec 32) : F12 := { L with r0 := v }

/-- Wasm function 12. -/
def f12 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) (l3 : BitVec 32) (l4 : BitVec 32) (l5 : BitVec 64) : M (BitVec 32) :=
  let L : F12 := { l0 := l0, l1 := l1, l2 := l2, l3 := l3, l4 := l4, l5 := l5 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l6 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let s2 : BitVec 32 := L.l1
    bind (loadI32 .i32Load8_u 4 s2) fun (s3 : BitVec 32) =>
    let L := L.set_l7 s3
    seq (block (
        seq (block (
            let s4 : BitVec 32 := L.l0
            bind (loadI32 .i32Load8_u 4 s4) fun (s5 : BitVec 32) =>
            if s5 != 0#32 then pure (.br 0 L) else
            let s6 : BitVec 32 := L.l7
            let s7 : BitVec 32 := s6 &&& (3#32)
            let s8 : BitVec 32 := if s7 != 0#32 then (23#32) else (0#32)
            let L := L.set_l7 s8
            pure (.br 1 L))) fun L =>
        seq (block (
            let s9 : BitVec 32 := L.l7
            let s10 : BitVec 32 := s9 &&& (3#32)
            if s10 != 0#32 then pure (.br 0 L) else
            let L := L.set_l7 (23#32)
            pure (.br 1 L))) fun L =>
        let s11 : BitVec 32 := L.l6
        let s12 : BitVec 32 := L.l0
        let s13 : BitVec 32 := L.l2
        let s14 : BitVec 32 := L.l3
        let s15 : BitVec 32 := L.l4
        bind (f22 fuel s11 s12 s13 s14 s15) fun () =>
        let s16 : BitVec 32 := L.l6
        bind (loadI32 .i32Load16_u 4 s16) fun (s17 : BitVec 32) =>
        let L := L.set_l7 s17
        if s17 != 0#32 then pure (.br 0 L) else
        let s18 : BitVec 32 := L.l6
        bind (loadI64 .i64Load32_u 0 s18) fun (s19 : BitVec 64) =>
        let L := L.set_l8 s19
        let s20 : BitVec 32 := L.l6
        let s21 : BitVec 32 := s20 + (8#32)
        let s22 : BitVec 32 := L.l1
        let s23 : BitVec 32 := L.l2
        let s24 : BitVec 32 := L.l3
        let s25 : BitVec 32 := L.l4
        bind (f22 fuel s21 s22 s23 s24 s25) fun () =>
        let s26 : BitVec 32 := L.l6
        bind (loadI32 .i32Load16_u 12 s26) fun (s27 : BitVec 32) =>
        let L := L.set_l7 s27
        if s27 != 0#32 then pure (.br 0 L) else
        seq (block (
            let s28 : BitVec 32 := L.l6
            bind (loadI64 .i64Load32_u 8 s28) fun (s29 : BitVec 64) =>
            let s30 : BitVec 64 := L.l8
            let s31 : BitVec 64 := s29 + s30
            let L := L.set_l9 s31
            let s32 : BitVec 64 := L.l5
            let s33 : BitVec 32 := bool32 (s31.ule s32)
            if s33 != 0#32 then pure (.br 0 L) else
            let L := L.set_l7 (28#32)
            pure (.br 1 L))) fun L =>
        let L := L.set_l4 (0#32)
        bind (loadI32 .i32Load 9437456 (0#32)) fun (s34 : BitVec 32) =>
        let L := L.set_l1 s34
        let L := L.set_l0 (9699608#32)
        seq (loop fuel L fun L =>
            seq (block (
                seq (block (
                    let s35 : BitVec 32 := L.l1
                    let s36 : BitVec 32 := bool32 (s35 == 0#32)
                    if s36 != 0#32 then pure (.br 0 L) else
                    let s37 : BitVec 32 := L.l0
                    let s38 : BitVec 32 := s37 + (8#32)
                    bind (loadI64 .i64Load 0 s38) fun (s39 : BitVec 64) =>
                    let L := L.set_l5 s39
                    let s40 : BitVec 64 := L.l8
                    let s41 : BitVec 32 := bool32 (s39.ule s40)
                    if s41 != 0#32 then pure (.br 1 L) else
                    let s42 : BitVec 32 := L.l0
                    bind (loadI64 .i64Load 0 s42) fun (s43 : BitVec 64) =>
                    let L := L.set_l10 s43
                    let s44 : BitVec 64 := L.l9
                    let s45 : BitVec 32 := bool32 (s44.ule s43)
                    if s45 != 0#32 then pure (.br 1 L) else
                    let s46 : BitVec 32 := L.l4
                    let s47 : BitVec 64 := L.l10
                    let s48 : BitVec 64 := L.l8
                    let s49 : BitVec 32 := bool32 (s48.ult s47)
                    let s50 : BitVec 32 := s46 ||| s49
                    let L := L.set_l3 s50
                    let L := L.set_l4 (1#32)
                    let L := L.set_l7 (29#32)
                    let s51 : BitVec 32 := L.l3
                    let s52 : BitVec 32 := s51 &&& (1#32)
                    if s52 != 0#32 then pure (.br 3 L) else
                    let s53 : BitVec 64 := L.l5
                    let s54 : BitVec 64 := L.l9
                    let s55 : BitVec 32 := bool32 (s53.ult s54)
                    if s55 != 0#32 then pure (.br 3 L) else
                    pure (.br 1 L))) fun L =>
                let s56 : BitVec 32 := L.l4
                let s57 : BitVec 32 := s56 &&& (1#32)
                let s58 : BitVec 32 := if s57 != 0#32 then (0#32) else (29#32)
                let L := L.set_l7 s58
                pure (.br 2 L))) fun L =>
            let s59 : BitVec 32 := L.l1
            let s60 : BitVec 32 := s59 + (4294967295#32)
            let L := L.set_l1 s60
            let s61 : BitVec 32 := L.l0
            let s62 : BitVec 32 := s61 + (16#32)
            let L := L.set_l0 s62
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s63 : BitVec 32 := L.l6
    let s64 : BitVec 32 := s63 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s64 }) fun () =>
    let s65 : BitVec 32 := L.l7
    pure (.fall (L.set_r0 s65)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 8. -/
structure F8 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 64 := 0#64
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 64 := 0#64
  l8 : BitVec 32 := 0#32
  l9 : BitVec 32 := 0#32
  l10 : BitVec 32 := 0#32
  l11 : BitVec 32 := 0#32
  l12 : BitVec 32 := 0#32
  l13 : BitVec 64 := 0#64
  l14 : BitVec 32 := 0#32
  l15 : BitVec 32 := 0#32
  l16 : BitVec 32 := 0#32
  l17 : BitVec 32 := 0#32
  l18 : BitVec 32 := 0#32
  l19 : BitVec 32 := 0#32
  l20 : BitVec 32 := 0#32
  l21 : BitVec 32 := 0#32
  l22 : BitVec 32 := 0#32
  l23 : BitVec 32 := 0#32
  l24 : BitVec 32 := 0#32
  l25 : BitVec 32 := 0#32
  l26 : BitVec 32 := 0#32
  l27 : BitVec 32 := 0#32
  l28 : BitVec 32 := 0#32
  l29 : BitVec 64 := 0#64
  l30 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F8.set_l0 (L : F8) (v : BitVec 32) : F8 := { L with l0 := v }
@[inline] def F8.set_l1 (L : F8) (v : BitVec 32) : F8 := { L with l1 := v }
@[inline] def F8.set_l2 (L : F8) (v : BitVec 64) : F8 := { L with l2 := v }
@[inline] def F8.set_l3 (L : F8) (v : BitVec 32) : F8 := { L with l3 := v }
@[inline] def F8.set_l4 (L : F8) (v : BitVec 32) : F8 := { L with l4 := v }
@[inline] def F8.set_l5 (L : F8) (v : BitVec 32) : F8 := { L with l5 := v }
@[inline] def F8.set_l6 (L : F8) (v : BitVec 32) : F8 := { L with l6 := v }
@[inline] def F8.set_l7 (L : F8) (v : BitVec 64) : F8 := { L with l7 := v }
@[inline] def F8.set_l8 (L : F8) (v : BitVec 32) : F8 := { L with l8 := v }
@[inline] def F8.set_l9 (L : F8) (v : BitVec 32) : F8 := { L with l9 := v }
@[inline] def F8.set_l10 (L : F8) (v : BitVec 32) : F8 := { L with l10 := v }
@[inline] def F8.set_l11 (L : F8) (v : BitVec 32) : F8 := { L with l11 := v }
@[inline] def F8.set_l12 (L : F8) (v : BitVec 32) : F8 := { L with l12 := v }
@[inline] def F8.set_l13 (L : F8) (v : BitVec 64) : F8 := { L with l13 := v }
@[inline] def F8.set_l14 (L : F8) (v : BitVec 32) : F8 := { L with l14 := v }
@[inline] def F8.set_l15 (L : F8) (v : BitVec 32) : F8 := { L with l15 := v }
@[inline] def F8.set_l16 (L : F8) (v : BitVec 32) : F8 := { L with l16 := v }
@[inline] def F8.set_l17 (L : F8) (v : BitVec 32) : F8 := { L with l17 := v }
@[inline] def F8.set_l18 (L : F8) (v : BitVec 32) : F8 := { L with l18 := v }
@[inline] def F8.set_l19 (L : F8) (v : BitVec 32) : F8 := { L with l19 := v }
@[inline] def F8.set_l20 (L : F8) (v : BitVec 32) : F8 := { L with l20 := v }
@[inline] def F8.set_l21 (L : F8) (v : BitVec 32) : F8 := { L with l21 := v }
@[inline] def F8.set_l22 (L : F8) (v : BitVec 32) : F8 := { L with l22 := v }
@[inline] def F8.set_l23 (L : F8) (v : BitVec 32) : F8 := { L with l23 := v }
@[inline] def F8.set_l24 (L : F8) (v : BitVec 32) : F8 := { L with l24 := v }
@[inline] def F8.set_l25 (L : F8) (v : BitVec 32) : F8 := { L with l25 := v }
@[inline] def F8.set_l26 (L : F8) (v : BitVec 32) : F8 := { L with l26 := v }
@[inline] def F8.set_l27 (L : F8) (v : BitVec 32) : F8 := { L with l27 := v }
@[inline] def F8.set_l28 (L : F8) (v : BitVec 32) : F8 := { L with l28 := v }
@[inline] def F8.set_l29 (L : F8) (v : BitVec 64) : F8 := { L with l29 := v }
@[inline] def F8.set_l30 (L : F8) (v : BitVec 32) : F8 := { L with l30 := v }
@[inline] def F8.set_r0 (L : F8) (v : BitVec 64) : F8 := { L with r0 := v }

/-- Wasm function 8 (export `render`). -/
def f8 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F8 := { l0 := l0 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (384#32)
    let L := L.set_l1 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        seq (block (
            seq (block (
                let s2 : BitVec 32 := L.l0
                let s3 : BitVec 32 := bool32 ((8388609#32).ule s2)
                if s3 != 0#32 then pure (.br 0 L) else
                let s4 : BitVec 32 := L.l0
                let s5 : BitVec 32 := bool32 (s4.ult (8#32))
                if s5 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048848 (0#32)) fun (s6 : BitVec 32) =>
                if s6 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048849 (0#32)) fun (s7 : BitVec 32) =>
                let s8 : BitVec 32 := s7 &&& (255#32)
                let s9 : BitVec 32 := bool32 (s8 != (97#32))
                if s9 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048850 (0#32)) fun (s10 : BitVec 32) =>
                let s11 : BitVec 32 := s10 &&& (255#32)
                let s12 : BitVec 32 := bool32 (s11 != (115#32))
                if s12 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048851 (0#32)) fun (s13 : BitVec 32) =>
                let s14 : BitVec 32 := s13 &&& (255#32)
                let s15 : BitVec 32 := bool32 (s14 != (109#32))
                if s15 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048852 (0#32)) fun (s16 : BitVec 32) =>
                let s17 : BitVec 32 := bool32 (s16 != (1#32))
                if s17 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048853 (0#32)) fun (s18 : BitVec 32) =>
                let s19 : BitVec 32 := s18 &&& (255#32)
                if s19 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048854 (0#32)) fun (s20 : BitVec 32) =>
                let s21 : BitVec 32 := s20 &&& (255#32)
                if s21 != 0#32 then pure (.br 1 L) else
                bind (loadI32 .i32Load8_u 1048855 (0#32)) fun (s22 : BitVec 32) =>
                let s23 : BitVec 32 := s22 &&& (255#32)
                if s23 != 0#32 then pure (.br 1 L) else
                let L := L.set_l2 (0#64)
                let s24 : BitVec 32 := L.l1
                let s25 : BitVec 32 := s24 + (24#32)
                let s26 : BitVec 32 := s25 + (8#32)
                let L := L.set_l3 s26
                bind (storeI64 .i64Store 0 s26 (0#64)) fun () =>
                let s27 : BitVec 32 := L.l1
                let s28 : BitVec 32 := s27 + (24#32)
                let s29 : BitVec 32 := s28 + (16#32)
                let L := L.set_l4 s29
                bind (storeI64 .i64Store 0 s29 (0#64)) fun () =>
                let s30 : BitVec 32 := L.l1
                let s31 : BitVec 32 := s30 + (24#32)
                let s32 : BitVec 32 := s31 + (24#32)
                let L := L.set_l5 s32
                bind (storeI64 .i64Store 0 s32 (0#64)) fun () =>
                let s33 : BitVec 32 := L.l1
                bind (storeI32 .i32Store 12 s33 (1048856#32)) fun () =>
                let s34 : BitVec 32 := L.l1
                bind (storeI64 .i64Store 24 s34 (0#64)) fun () =>
                let s35 : BitVec 32 := L.l1
                let s36 : BitVec 32 := L.l0
                let s37 : BitVec 32 := s36 + (4294967288#32)
                let L := L.set_l6 s37
                bind (storeI32 .i32Store 16 s35 s37) fun () =>
                seq (block (
                    let s38 : BitVec 32 := bool32 ((40#32) == 0#32)
                    if s38 != 0#32 then pure (.br 0 L) else
                    let s39 : BitVec 32 := L.l1
                    let s40 : BitVec 32 := s39 + (60#32)
                    bind (memoryFill s40 (0#32) (40#32)) fun () =>
                    pure (.fall L))) fun L =>
                bind (storeI32 .i32Store 9437456 (0#32) (0#32)) fun () =>
                bind (loadI64 .i64Load 1048776 (0#32)) fun (s41 : BitVec 64) =>
                let L := L.set_l7 s41
                bind (loadI32 .i32Load8_u 1048780 (0#32)) fun (s42 : BitVec 32) =>
                let L := L.set_l8 s42
                let s43 : BitVec 32 := L.l1
                let s44 : BitVec 32 := s43 + (60#32)
                let s45 : BitVec 32 := s44 + (8#32)
                let L := L.set_l9 s45
                let s46 : BitVec 32 := L.l1
                let s47 : BitVec 32 := s46 + (60#32)
                let s48 : BitVec 32 := s47 + (16#32)
                let L := L.set_l10 s48
                let s49 : BitVec 32 := L.l1
                let s50 : BitVec 32 := s49 + (60#32)
                let s51 : BitVec 32 := s50 + (24#32)
                let L := L.set_l11 s51
                let s52 : BitVec 32 := L.l1
                let s53 : BitVec 32 := s52 + (92#32)
                let L := L.set_l12 s53
                bind (loadI64 .i64Load 1048768 (0#32)) fun (s54 : BitVec 64) =>
                let L := L.set_l13 s54
                let L := L.set_l14 (0#32)
                let L := L.set_l15 (0#32)
                let L := L.set_l16 (0#32)
                let L := L.set_l17 (0#32)
                let L := L.set_l18 (0#32)
                let L := L.set_l19 (0#32)
                let L := L.set_l20 (0#32)
                seq (loop fuel L fun L =>
                    seq (block (
                        seq (block (
                            seq (block (
                                seq (block (
                                    seq (block (
                                        seq (block (
                                            seq (block (
                                                seq (block (
                                                    seq (block (
                                                        seq (block (
                                                            let s55 : BitVec 32 := L.l6
                                                            let s56 : BitVec 32 := L.l14
                                                            let s57 : BitVec 32 := bool32 (s55 == s56)
                                                            if s57 != 0#32 then pure (.br 0 L) else
                                                            let s58 : BitVec 32 := L.l14
                                                            let s59 : BitVec 32 := L.l6
                                                            let s60 : BitVec 32 := bool32 (s59.ule s58)
                                                            if s60 != 0#32 then pure (.br 12 L) else
                                                            let s61 : BitVec 32 := L.l1
                                                            let s62 : BitVec 32 := L.l14
                                                            let s63 : BitVec 32 := s62 + (1#32)
                                                            bind (storeI32 .i32Store 20 s61 s63) fun () =>
                                                            let s64 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 12 s64) fun (s65 : BitVec 32) =>
                                                            let s66 : BitVec 32 := L.l14
                                                            let s67 : BitVec 32 := s65 + s66
                                                            bind (loadI32 .i32Load8_u 0 s67) fun (s68 : BitVec 32) =>
                                                            let L := L.set_l21 s68
                                                            let s69 : BitVec 32 := L.l1
                                                            let s70 : BitVec 32 := s69 + (100#32)
                                                            let s71 : BitVec 32 := L.l1
                                                            let s72 : BitVec 32 := s71 + (12#32)
                                                            bind (f9 fuel s70 s72) fun () =>
                                                            let s73 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 104 s73) fun (s74 : BitVec 32) =>
                                                            if s74 != 0#32 then pure (.br 12 L) else
                                                            let s75 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 16 s75) fun (s76 : BitVec 32) =>
                                                            let L := L.set_l6 s76
                                                            let s77 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 20 s77) fun (s78 : BitVec 32) =>
                                                            let L := L.set_l22 s78
                                                            let s79 : BitVec 32 := s76 - s78
                                                            let s80 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 100 s80) fun (s81 : BitVec 32) =>
                                                            let L := L.set_l23 s81
                                                            let s82 : BitVec 32 := bool32 (s79.ult s81)
                                                            if s82 != 0#32 then pure (.br 12 L) else
                                                            let s83 : BitVec 32 := L.l1
                                                            let s84 : BitVec 32 := L.l22
                                                            let s85 : BitVec 32 := L.l23
                                                            let s86 : BitVec 32 := s84 + s85
                                                            let L := L.set_l14 s86
                                                            bind (storeI32 .i32Store 20 s83 s86) fun () =>
                                                            let s87 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 12 s87) fun (s88 : BitVec 32) =>
                                                            let s89 : BitVec 32 := L.l22
                                                            let s90 : BitVec 32 := s88 + s89
                                                            let L := L.set_l24 s90
                                                            let s91 : BitVec 32 := L.l21
                                                            let s92 : BitVec 32 := s91 + (4294967295#32)
                                                            match s92.toNat with
                                                            | 0 => pure (.br 1 L)
                                                            | 1 => pure (.br 9 L)
                                                            | 2 => pure (.br 8 L)
                                                            | 3 => pure (.br 10 L)
                                                            | 4 => pure (.br 7 L)
                                                            | 5 => pure (.br 6 L)
                                                            | 6 => pure (.br 5 L)
                                                            | 7 => pure (.br 12 L)
                                                            | 8 => pure (.br 10 L)
                                                            | 9 => pure (.br 4 L)
                                                            | 10 => pure (.br 3 L)
                                                            | _ => pure (.br 10 L))) fun L =>
                                                        let s93 : BitVec 32 := L.l15
                                                        let s94 : BitVec 32 := L.l16
                                                        let s95 : BitVec 32 := s94 ^^^ (4294967295#32)
                                                        let s96 : BitVec 32 := s93 ||| s95
                                                        let s97 : BitVec 32 := s96 &&& (1#32)
                                                        let s98 : BitVec 32 := bool32 (s97 == 0#32)
                                                        if s98 != 0#32 then pure (.br 11 L) else
                                                        let L := L.set_l22 (0#32)
                                                        pure (.br 1 L))) fun L =>
                                                    let s99 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store 184 s99 (0#32)) fun () =>
                                                    let s100 : BitVec 32 := L.l1
                                                    let s101 : BitVec 32 := L.l23
                                                    bind (storeI32 .i32Store 180 s100 s101) fun () =>
                                                    let s102 : BitVec 32 := L.l1
                                                    let s103 : BitVec 32 := L.l24
                                                    bind (storeI32 .i32Store 176 s102 s103) fun () =>
                                                    let s104 : BitVec 32 := L.l1
                                                    let s105 : BitVec 32 := s104 + (256#32)
                                                    let s106 : BitVec 32 := L.l1
                                                    let s107 : BitVec 32 := s106 + (176#32)
                                                    bind (f9 fuel s105 s107) fun () =>
                                                    let s108 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load16_u 260 s108) fun (s109 : BitVec 32) =>
                                                    if s109 != 0#32 then pure (.br 10 L) else
                                                    let s110 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 256 s110) fun (s111 : BitVec 32) =>
                                                    let L := L.set_l18 s111
                                                    let s112 : BitVec 32 := bool32 ((8192#32).ult s111)
                                                    if s112 != 0#32 then pure (.br 10 L) else
                                                    let L := L.set_l22 (9502996#32)
                                                    let s113 : BitVec 32 := L.l18
                                                    let L := L.set_l21 s113
                                                    seq (loop fuel L fun L =>
                                                        seq (block (
                                                            seq (block (
                                                                let s114 : BitVec 32 := L.l21
                                                                let s115 : BitVec 32 := bool32 (s114 == 0#32)
                                                                if s115 != 0#32 then pure (.br 0 L) else
                                                                let s116 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 184 s116) fun (s117 : BitVec 32) =>
                                                                let L := L.set_l23 s117
                                                                let s118 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 180 s118) fun (s119 : BitVec 32) =>
                                                                let s120 : BitVec 32 := bool32 (s119.ule s117)
                                                                if s120 != 0#32 then pure (.br 13 L) else
                                                                let s121 : BitVec 32 := L.l1
                                                                let s122 : BitVec 32 := L.l23
                                                                let s123 : BitVec 32 := s122 + (1#32)
                                                                bind (storeI32 .i32Store 184 s121 s123) fun () =>
                                                                let s124 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 176 s124) fun (s125 : BitVec 32) =>
                                                                let s126 : BitVec 32 := L.l23
                                                                let s127 : BitVec 32 := s125 + s126
                                                                bind (loadI32 .i32Load8_u 0 s127) fun (s128 : BitVec 32) =>
                                                                let s129 : BitVec 32 := bool32 (s128 != (96#32))
                                                                if s129 != 0#32 then pure (.br 13 L) else
                                                                let s130 : BitVec 32 := L.l1
                                                                let s131 : BitVec 32 := s130 + (272#32)
                                                                let s132 : BitVec 32 := L.l1
                                                                let s133 : BitVec 32 := s132 + (176#32)
                                                                bind (f9 fuel s131 s133) fun () =>
                                                                let s134 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load16_u 276 s134) fun (s135 : BitVec 32) =>
                                                                if s135 != 0#32 then pure (.br 13 L) else
                                                                let s136 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 180 s136) fun (s137 : BitVec 32) =>
                                                                let s138 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 184 s138) fun (s139 : BitVec 32) =>
                                                                let L := L.set_l23 s139
                                                                let s140 : BitVec 32 := s137 - s139
                                                                let s141 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 272 s141) fun (s142 : BitVec 32) =>
                                                                let L := L.set_l24 s142
                                                                let s143 : BitVec 32 := bool32 (s140.ult s142)
                                                                if s143 != 0#32 then pure (.br 13 L) else
                                                                let s144 : BitVec 32 := L.l1
                                                                let s145 : BitVec 32 := L.l23
                                                                let s146 : BitVec 32 := L.l24
                                                                let s147 : BitVec 32 := s145 + s146
                                                                bind (storeI32 .i32Store 184 s144 s147) fun () =>
                                                                let s148 : BitVec 32 := L.l1
                                                                let s149 : BitVec 32 := s148 + (360#32)
                                                                let s150 : BitVec 32 := L.l1
                                                                let s151 : BitVec 32 := s150 + (176#32)
                                                                bind (f9 fuel s149 s151) fun () =>
                                                                let s152 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load16_u 364 s152) fun (s153 : BitVec 32) =>
                                                                if s153 != 0#32 then pure (.br 13 L) else
                                                                seq (block (
                                                                    let s154 : BitVec 32 := L.l1
                                                                    bind (loadI32 .i32Load 360 s154) fun (s155 : BitVec 32) =>
                                                                    let L := L.set_l23 s155
                                                                    if s155 != 0#32 then pure (.br 0 L) else
                                                                    let L := L.set_l25 (0#32)
                                                                    pure (.br 2 L))) fun L =>
                                                                let s156 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 184 s156) fun (s157 : BitVec 32) =>
                                                                let L := L.set_l26 s157
                                                                let s158 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 180 s158) fun (s159 : BitVec 32) =>
                                                                let L := L.set_l27 s159
                                                                let s160 : BitVec 32 := bool32 (s159.ule s157)
                                                                if s160 != 0#32 then pure (.br 13 L) else
                                                                let s161 : BitVec 32 := L.l1
                                                                let s162 : BitVec 32 := L.l26
                                                                let s163 : BitVec 32 := s162 + (1#32)
                                                                let L := L.set_l28 s163
                                                                bind (storeI32 .i32Store 184 s161 s163) fun () =>
                                                                let s164 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 176 s164) fun (s165 : BitVec 32) =>
                                                                let s166 : BitVec 32 := L.l26
                                                                let s167 : BitVec 32 := s165 + s166
                                                                bind (loadI32 .i32Load8_u 0 s167) fun (s168 : BitVec 32) =>
                                                                let L := L.set_l25 s168
                                                                let s169 : BitVec 32 := L.l23
                                                                let s170 : BitVec 32 := bool32 (s169 == (1#32))
                                                                if s170 != 0#32 then pure (.br 1 L) else
                                                                let s171 : BitVec 32 := L.l27
                                                                let s172 : BitVec 32 := L.l28
                                                                let s173 : BitVec 32 := s171 - s172
                                                                let s174 : BitVec 32 := L.l23
                                                                let s175 : BitVec 32 := s174 + (4294967295#32)
                                                                let s176 : BitVec 32 := bool32 (s173.ult s175)
                                                                if s176 != 0#32 then pure (.br 13 L) else
                                                                let s177 : BitVec 32 := L.l1
                                                                let s178 : BitVec 32 := L.l26
                                                                let s179 : BitVec 32 := L.l23
                                                                let s180 : BitVec 32 := s178 + s179
                                                                bind (storeI32 .i32Store 184 s177 s180) fun () =>
                                                                pure (.br 1 L))) fun L =>
                                                            let s181 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 180 s181) fun (s182 : BitVec 32) =>
                                                            let s183 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 184 s183) fun (s184 : BitVec 32) =>
                                                            let s185 : BitVec 32 := bool32 (s182 == s184)
                                                            if s185 != 0#32 then pure (.br 10 L) else
                                                            pure (.br 12 L))) fun L =>
                                                        let s186 : BitVec 32 := L.l22
                                                        let s187 : BitVec 32 := L.l24
                                                        bind (storeI32 .i32Store 0 s186 s187) fun () =>
                                                        let s188 : BitVec 32 := L.l22
                                                        let s189 : BitVec 32 := s188 + (8#32)
                                                        let s190 : BitVec 32 := L.l25
                                                        bind (storeI32 .i32Store8 0 s189 s190) fun () =>
                                                        let s191 : BitVec 32 := L.l22
                                                        let s192 : BitVec 32 := s191 + (4#32)
                                                        let s193 : BitVec 32 := L.l23
                                                        bind (storeI32 .i32Store 0 s192 s193) fun () =>
                                                        let s194 : BitVec 32 := L.l21
                                                        let s195 : BitVec 32 := s194 + (4294967295#32)
                                                        let L := L.set_l21 s195
                                                        let s196 : BitVec 32 := L.l22
                                                        let s197 : BitVec 32 := s196 + (12#32)
                                                        let L := L.set_l22 s197
                                                        pure (.br 0 L)) fun L =>
                                                    pure (.fall L))) fun L =>
                                                seq (block (
                                                    seq (loop fuel L fun L =>
                                                        let s198 : BitVec 32 := L.l19
                                                        let s199 : BitVec 32 := L.l22
                                                        let s200 : BitVec 32 := bool32 (s198 == s199)
                                                        if s200 != 0#32 then pure (.br 1 L) else
                                                        let s201 : BitVec 32 := L.l22
                                                        let s202 : BitVec 32 := s201 + (9961752#32)
                                                        bind (storeI32 .i32Store8 0 s202 (0#32)) fun () =>
                                                        let s203 : BitVec 32 := L.l22
                                                        let s204 : BitVec 32 := s203 + (1#32)
                                                        let L := L.set_l22 s204
                                                        pure (.br 0 L)) fun L =>
                                                    pure (.fall L))) fun L =>
                                                let L := L.set_l6 (0#32)
                                                seq (loop fuel L fun L =>
                                                    seq (block (
                                                        seq (block (
                                                            let s205 : BitVec 32 := L.l6
                                                            let s206 : BitVec 32 := L.l19
                                                            let s207 : BitVec 32 := bool32 (s205 == s206)
                                                            if s207 != 0#32 then pure (.br 0 L) else
                                                            let s208 : BitVec 32 := L.l6
                                                            let s209 : BitVec 32 := s208 + (9961752#32)
                                                            let L := L.set_l22 s209
                                                            bind (loadI32 .i32Load8_u 0 s209) fun (s210 : BitVec 32) =>
                                                            if s210 != 0#32 then pure (.br 1 L) else
                                                            let s211 : BitVec 32 := L.l6
                                                            bind (storeI32 .i32Store 9969944 (0#32) s211) fun () =>
                                                            let L := L.set_l14 (1#32)
                                                            let s212 : BitVec 32 := L.l22
                                                            bind (storeI32 .i32Store8 0 s212 (1#32)) fun () =>
                                                            let s213 : BitVec 32 := L.l6
                                                            let s214 : BitVec 32 := s213 <<< ((2#32).toNat % 32)
                                                            let s215 : BitVec 32 := s214 + (10002712#32)
                                                            bind (loadI32 .i32Load 0 s215) fun (s216 : BitVec 32) =>
                                                            bind (storeI32 .i32Store 10035480 (0#32) s216) fun () =>
                                                            seq (loop fuel L fun L =>
                                                                let s217 : BitVec 32 := L.l14
                                                                let s218 : BitVec 32 := s217 + (4294967295#32)
                                                                let L := L.set_l24 s218
                                                                let s219 : BitVec 32 := s218 <<< ((2#32).toNat % 32)
                                                                let L := L.set_l26 s219
                                                                let s220 : BitVec 32 := s219 + (10035480#32)
                                                                let L := L.set_l22 s220
                                                                seq (loop fuel L fun L =>
                                                                    let s221 : BitVec 32 := L.l14
                                                                    let s222 : BitVec 32 := bool32 (s221 == 0#32)
                                                                    if s222 != 0#32 then pure (.br 3 L) else
                                                                    seq (block (
                                                                        let s223 : BitVec 32 := L.l22
                                                                        bind (loadI32 .i32Load 0 s223) fun (s224 : BitVec 32) =>
                                                                        let L := L.set_l21 s224
                                                                        let s225 : BitVec 32 := bool32 (s224 != (4294967295#32))
                                                                        if s225 != 0#32 then pure (.br 0 L) else
                                                                        let s226 : BitVec 32 := L.l26
                                                                        let s227 : BitVec 32 := s226 + (9969944#32)
                                                                        bind (loadI32 .i32Load 0 s227) fun (s228 : BitVec 32) =>
                                                                        let s229 : BitVec 32 := s228 + (9961752#32)
                                                                        bind (storeI32 .i32Store8 0 s229 (2#32)) fun () =>
                                                                        let s230 : BitVec 32 := L.l24
                                                                        let L := L.set_l14 s230
                                                                        pure (.br 2 L))) fun L =>
                                                                    let s231 : BitVec 32 := L.l22
                                                                    let s232 : BitVec 32 := L.l21
                                                                    let s233 : BitVec 32 := s232 <<< ((2#32).toNat % 32)
                                                                    let L := L.set_l21 s233
                                                                    let s234 : BitVec 32 := s233 + (10068248#32)
                                                                    bind (loadI32 .i32Load 0 s234) fun (s235 : BitVec 32) =>
                                                                    bind (storeI32 .i32Store 0 s231 s235) fun () =>
                                                                    let s236 : BitVec 32 := L.l21
                                                                    let s237 : BitVec 32 := s236 + (11116824#32)
                                                                    bind (loadI32 .i32Load 0 s237) fun (s238 : BitVec 32) =>
                                                                    let L := L.set_l21 s238
                                                                    let s239 : BitVec 32 := L.l19
                                                                    let s240 : BitVec 32 := bool32 (s239.ule s238)
                                                                    if s240 != 0#32 then pure (.br 0 L) else
                                                                    seq (block (
                                                                        let s241 : BitVec 32 := L.l21
                                                                        let s242 : BitVec 32 := s241 + (9961752#32)
                                                                        let L := L.set_l23 s242
                                                                        bind (loadI32 .i32Load8_u 0 s242) fun (s243 : BitVec 32) =>
                                                                        match s243.toNat with
                                                                        | 0 => pure (.br 0 L)
                                                                        | 1 => pure (.br 15 L)
                                                                        | _ => pure (.br 1 L))) fun L =>
                                                                    pure (.fall L)) fun L =>
                                                                let s244 : BitVec 32 := L.l23
                                                                bind (storeI32 .i32Store8 0 s244 (1#32)) fun () =>
                                                                let s245 : BitVec 32 := L.l14
                                                                let s246 : BitVec 32 := s245 <<< ((2#32).toNat % 32)
                                                                let L := L.set_l22 s246
                                                                let s247 : BitVec 32 := s246 + (9969944#32)
                                                                let s248 : BitVec 32 := L.l21
                                                                bind (storeI32 .i32Store 0 s247 s248) fun () =>
                                                                let s249 : BitVec 32 := L.l22
                                                                let s250 : BitVec 32 := s249 + (10035480#32)
                                                                let s251 : BitVec 32 := L.l21
                                                                let s252 : BitVec 32 := s251 <<< ((2#32).toNat % 32)
                                                                let s253 : BitVec 32 := s252 + (10002712#32)
                                                                bind (loadI32 .i32Load 0 s253) fun (s254 : BitVec 32) =>
                                                                bind (storeI32 .i32Store 0 s250 s254) fun () =>
                                                                let s255 : BitVec 32 := L.l14
                                                                let s256 : BitVec 32 := s255 + (1#32)
                                                                let L := L.set_l14 s256
                                                                pure (.br 0 L)) fun L =>
                                                            pure (.fall L))) fun L =>
                                                        seq (block (
                                                            seq (block (
                                                                let s257 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 64 s257) fun (s258 : BitVec 32) =>
                                                                if s258 != 0#32 then pure (.br 0 L) else
                                                                let s259 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 72 s259) fun (s260 : BitVec 32) =>
                                                                let s261 : BitVec 32 := s260 &&& (3#32)
                                                                if s261 != 0#32 then pure (.br 0 L) else
                                                                let s262 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 80 s262) fun (s263 : BitVec 32) =>
                                                                let s264 : BitVec 32 := s263 &&& (3#32)
                                                                if s264 != 0#32 then pure (.br 0 L) else
                                                                let s265 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 88 s265) fun (s266 : BitVec 32) =>
                                                                let s267 : BitVec 32 := s266 &&& (3#32)
                                                                if s267 != 0#32 then pure (.br 0 L) else
                                                                let s268 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 96 s268) fun (s269 : BitVec 32) =>
                                                                let s270 : BitVec 32 := s269 &&& (3#32)
                                                                let s271 : BitVec 32 := bool32 (s270 == 0#32)
                                                                if s271 != 0#32 then pure (.br 1 L) else
                                                                pure (.fall L))) fun L =>
                                                            let s272 : BitVec 32 := L.l1
                                                            let s273 : BitVec 32 := s272 + (272#32)
                                                            let s274 : BitVec 32 := L.l1
                                                            let s275 : BitVec 32 := s274 + (60#32)
                                                            let s276 : BitVec 32 := L.l19
                                                            let s277 : BitVec 32 := L.l18
                                                            let s278 : BitVec 32 := L.l17
                                                            bind (f10 fuel s273 s275 s276 s277 s278) fun () =>
                                                            let s279 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 276 s279) fun (s280 : BitVec 32) =>
                                                            if s280 != 0#32 then pure (.br 12 L) else
                                                            let s281 : BitVec 32 := L.l1
                                                            bind (loadI64 .i64Load32_u 272 s281) fun (s282 : BitVec 64) =>
                                                            let L := L.set_l7 s282
                                                            let s283 : BitVec 32 := L.l1
                                                            let s284 : BitVec 32 := s283 + (360#32)
                                                            let s285 : BitVec 32 := L.l9
                                                            let s286 : BitVec 32 := L.l10
                                                            let s287 : BitVec 32 := L.l19
                                                            let s288 : BitVec 32 := L.l18
                                                            let s289 : BitVec 32 := L.l17
                                                            bind (f11 fuel s284 s285 s286 s287 s288 s289) fun () =>
                                                            let s290 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 364 s290) fun (s291 : BitVec 32) =>
                                                            if s291 != 0#32 then pure (.br 12 L) else
                                                            let s292 : BitVec 32 := L.l1
                                                            bind (loadI64 .i64Load32_u 360 s292) fun (s293 : BitVec 64) =>
                                                            let L := L.set_l13 s293
                                                            let s294 : BitVec 32 := L.l1
                                                            let s295 : BitVec 32 := s294 + (176#32)
                                                            let s296 : BitVec 32 := L.l11
                                                            let s297 : BitVec 32 := L.l12
                                                            let s298 : BitVec 32 := L.l19
                                                            let s299 : BitVec 32 := L.l18
                                                            let s300 : BitVec 32 := L.l17
                                                            bind (f11 fuel s295 s296 s297 s298 s299 s300) fun () =>
                                                            let s301 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 180 s301) fun (s302 : BitVec 32) =>
                                                            if s302 != 0#32 then pure (.br 12 L) else
                                                            let s303 : BitVec 64 := L.l13
                                                            let s304 : BitVec 64 := L.l7
                                                            let s305 : BitVec 64 := s303 + s304
                                                            let L := L.set_l13 s305
                                                            let s306 : BitVec 64 := L.l2
                                                            let s307 : BitVec 32 := bool32 (s306.ult s305)
                                                            if s307 != 0#32 then pure (.br 12 L) else
                                                            let s308 : BitVec 64 := L.l2
                                                            let s309 : BitVec 32 := L.l1
                                                            bind (loadI64 .i64Load32_u 176 s309) fun (s310 : BitVec 64) =>
                                                            let s311 : BitVec 32 := bool32 (s308.ult s310)
                                                            if s311 != 0#32 then pure (.br 12 L) else
                                                            bind (loadI32 .i32Load 9437456 (0#32)) fun (s312 : BitVec 32) =>
                                                            let s313 : BitVec 32 := s312 + (1#32)
                                                            let L := L.set_l21 s313
                                                            let L := L.set_l14 (9699608#32)
                                                            seq (loop fuel L fun L =>
                                                                let s314 : BitVec 32 := L.l14
                                                                let L := L.set_l22 s314
                                                                let s315 : BitVec 32 := L.l21
                                                                let s316 : BitVec 32 := s315 + (4294967295#32)
                                                                let L := L.set_l21 s316
                                                                let s317 : BitVec 32 := bool32 (s316 == 0#32)
                                                                if s317 != 0#32 then pure (.br 1 L) else
                                                                let s318 : BitVec 32 := L.l22
                                                                let s319 : BitVec 32 := s318 + (16#32)
                                                                let L := L.set_l14 s319
                                                                let s320 : BitVec 32 := L.l22
                                                                bind (loadI64 .i64Load 0 s320) fun (s321 : BitVec 64) =>
                                                                let s322 : BitVec 64 := L.l13
                                                                let s323 : BitVec 32 := bool32 (s322.ule s321)
                                                                if s323 != 0#32 then pure (.br 0 L) else
                                                                let s324 : BitVec 32 := L.l22
                                                                let s325 : BitVec 32 := s324 + (8#32)
                                                                bind (loadI64 .i64Load 0 s325) fun (s326 : BitVec 64) =>
                                                                let s327 : BitVec 64 := L.l7
                                                                let s328 : BitVec 32 := bool32 (s327.ult s326)
                                                                if s328 != 0#32 then pure (.br 13 L) else
                                                                pure (.br 0 L)) fun L =>
                                                            pure (.fall L))) fun L =>
                                                        let s329 : BitVec 32 := L.l1
                                                        let s330 : BitVec 32 := s329 + (24#32)
                                                        let s331 : BitVec 32 := L.l3
                                                        let s332 : BitVec 32 := L.l19
                                                        let s333 : BitVec 32 := L.l18
                                                        let s334 : BitVec 32 := L.l17
                                                        let s335 : BitVec 64 := L.l2
                                                        bind (f12 fuel s330 s331 s332 s333 s334 s335) fun (s336 : BitVec 32) =>
                                                        let s337 : BitVec 32 := s336 &&& (65535#32)
                                                        if s337 != 0#32 then pure (.br 11 L) else
                                                        let s338 : BitVec 32 := L.l4
                                                        let s339 : BitVec 32 := L.l5
                                                        let s340 : BitVec 32 := L.l19
                                                        let s341 : BitVec 32 := L.l18
                                                        let s342 : BitVec 32 := L.l17
                                                        let s343 : BitVec 64 := L.l2
                                                        bind (f12 fuel s338 s339 s340 s341 s342 s343) fun (s344 : BitVec 32) =>
                                                        let s345 : BitVec 32 := s344 &&& (65535#32)
                                                        if s345 != 0#32 then pure (.br 11 L) else
                                                        let L := L.set_l22 (0#32)
                                                        let L := L.set_l21 (1048848#32)
                                                        pure (.br 12 L))) fun L =>
                                                    let s346 : BitVec 32 := L.l6
                                                    let s347 : BitVec 32 := s346 + (1#32)
                                                    let L := L.set_l6 s347
                                                    pure (.br 0 L)) fun L =>
                                                pure (.fall L))) fun L =>
                                            let s348 : BitVec 32 := L.l1
                                            bind (storeI32 .i32Store 280 s348 (0#32)) fun () =>
                                            let s349 : BitVec 32 := L.l1
                                            let s350 : BitVec 32 := L.l23
                                            bind (storeI32 .i32Store 276 s349 s350) fun () =>
                                            let s351 : BitVec 32 := L.l1
                                            let s352 : BitVec 32 := L.l24
                                            bind (storeI32 .i32Store 272 s351 s352) fun () =>
                                            let s353 : BitVec 32 := L.l1
                                            let s354 : BitVec 32 := s353 + (376#32)
                                            let s355 : BitVec 32 := L.l1
                                            let s356 : BitVec 32 := s355 + (272#32)
                                            bind (f9 fuel s354 s356) fun () =>
                                            let s357 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load16_u 380 s357) fun (s358 : BitVec 32) =>
                                            if s358 != 0#32 then pure (.br 8 L) else
                                            let L := L.set_l25 (0#32)
                                            bind (storeI32 .i32Store 9437456 (0#32) (0#32)) fun () =>
                                            let s359 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load 376 s359) fun (s360 : BitVec 32) =>
                                            let L := L.set_l22 s360
                                            seq (loop fuel L fun L =>
                                                seq (block (
                                                    seq (block (
                                                        let s361 : BitVec 32 := L.l22
                                                        let s362 : BitVec 32 := bool32 (s361 == 0#32)
                                                        if s362 != 0#32 then pure (.br 0 L) else
                                                        let s363 : BitVec 32 := L.l1
                                                        let s364 : BitVec 32 := s363 + (108#32)
                                                        let s365 : BitVec 32 := L.l1
                                                        let s366 : BitVec 32 := s365 + (272#32)
                                                        bind (f9 fuel s364 s366) fun () =>
                                                        let s367 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load16_u 112 s367) fun (s368 : BitVec 32) =>
                                                        if s368 != 0#32 then pure (.br 11 L) else
                                                        let L := L.set_l21 (0#32)
                                                        let L := L.set_l23 (0#32)
                                                        seq (block (
                                                            seq (block (
                                                                seq (block (
                                                                    let s369 : BitVec 32 := L.l1
                                                                    bind (loadI32 .i32Load 108 s369) fun (s370 : BitVec 32) =>
                                                                    match s370.toNat with
                                                                    | 0 => pure (.br 0 L)
                                                                    | 1 => pure (.br 2 L)
                                                                    | 2 => pure (.br 1 L)
                                                                    | _ => pure (.br 14 L))) fun L =>
                                                                let s371 : BitVec 32 := L.l1
                                                                let s372 : BitVec 32 := s371 + (360#32)
                                                                let s373 : BitVec 32 := L.l1
                                                                let s374 : BitVec 32 := s373 + (272#32)
                                                                let s375 : BitVec 32 := L.l17
                                                                bind (f13 fuel s372 s374 s375) fun () =>
                                                                let s376 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load16_u 368 s376) fun (s377 : BitVec 32) =>
                                                                if s377 != 0#32 then pure (.br 13 L) else
                                                                let L := L.set_l23 (1#32)
                                                                let s378 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load8_u 364 s378) fun (s379 : BitVec 32) =>
                                                                let L := L.set_l21 s379
                                                                let s380 : BitVec 32 := L.l1
                                                                bind (loadI32 .i32Load 360 s380) fun (s381 : BitVec 32) =>
                                                                let L := L.set_l26 s381
                                                                pure (.br 1 L))) fun L =>
                                                            let s382 : BitVec 32 := L.l1
                                                            let s383 : BitVec 32 := s382 + (144#32)
                                                            let s384 : BitVec 32 := L.l1
                                                            let s385 : BitVec 32 := s384 + (272#32)
                                                            bind (f9 fuel s383 s385) fun () =>
                                                            let s386 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 148 s386) fun (s387 : BitVec 32) =>
                                                            if s387 != 0#32 then pure (.br 12 L) else
                                                            let s388 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 144 s388) fun (s389 : BitVec 32) =>
                                                            let L := L.set_l21 s389
                                                            let s390 : BitVec 32 := L.l1
                                                            let s391 : BitVec 32 := s390 + (176#32)
                                                            let s392 : BitVec 32 := L.l1
                                                            let s393 : BitVec 32 := s392 + (272#32)
                                                            let s394 : BitVec 32 := L.l17
                                                            bind (f13 fuel s391 s393 s394) fun () =>
                                                            let s395 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 184 s395) fun (s396 : BitVec 32) =>
                                                            if s396 != 0#32 then pure (.br 12 L) else
                                                            let s397 : BitVec 32 := L.l21
                                                            let s398 : BitVec 32 := bool32 (s397 == 0#32)
                                                            let L := L.set_l23 s398
                                                            let s399 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load8_u 180 s399) fun (s400 : BitVec 32) =>
                                                            let L := L.set_l21 s400
                                                            let s401 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load 176 s401) fun (s402 : BitVec 32) =>
                                                            let L := L.set_l26 s402
                                                            pure (.fall L))) fun L =>
                                                        let s403 : BitVec 32 := L.l1
                                                        let s404 : BitVec 32 := s403 + (256#32)
                                                        let s405 : BitVec 32 := L.l1
                                                        let s406 : BitVec 32 := s405 + (272#32)
                                                        bind (f9 fuel s404 s406) fun () =>
                                                        let s407 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load16_u 260 s407) fun (s408 : BitVec 32) =>
                                                        if s408 != 0#32 then pure (.br 11 L) else
                                                        let s409 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load 276 s409) fun (s410 : BitVec 32) =>
                                                        let s411 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load 280 s411) fun (s412 : BitVec 32) =>
                                                        let L := L.set_l27 s412
                                                        let s413 : BitVec 32 := s410 - s412
                                                        let s414 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load 256 s414) fun (s415 : BitVec 32) =>
                                                        let L := L.set_l24 s415
                                                        let s416 : BitVec 32 := bool32 (s413.ult s415)
                                                        if s416 != 0#32 then pure (.br 11 L) else
                                                        let s417 : BitVec 32 := L.l1
                                                        let s418 : BitVec 32 := L.l27
                                                        let s419 : BitVec 32 := L.l24
                                                        let s420 : BitVec 32 := s418 + s419
                                                        bind (storeI32 .i32Store 280 s417 s420) fun () =>
                                                        let s421 : BitVec 32 := L.l23
                                                        let s422 : BitVec 32 := L.l21
                                                        let s423 : BitVec 32 := s422 &&& (255#32)
                                                        let s424 : BitVec 32 := bool32 (s423 != (0#32))
                                                        let s425 : BitVec 32 := s421 &&& s424
                                                        let s426 : BitVec 32 := bool32 (s425 == 0#32)
                                                        if s426 != 0#32 then pure (.br 1 L) else
                                                        let s427 : BitVec 32 := L.l25
                                                        let s428 : BitVec 32 := bool32 ((16383#32).ult s427)
                                                        if s428 != 0#32 then pure (.br 11 L) else
                                                        let s429 : BitVec 32 := L.l25
                                                        let s430 : BitVec 32 := s429 + (1#32)
                                                        let L := L.set_l21 s430
                                                        bind (storeI32 .i32Store 9437456 (0#32) s430) fun () =>
                                                        let s431 : BitVec 32 := L.l25
                                                        let s432 : BitVec 32 := s431 <<< ((4#32).toNat % 32)
                                                        let L := L.set_l23 s432
                                                        let s433 : BitVec 32 := s432 + (9699616#32)
                                                        let s434 : BitVec 32 := L.l24
                                                        let s435 : BitVec 64 := s434.zeroExtend 64
                                                        let s436 : BitVec 32 := L.l26
                                                        let s437 : BitVec 64 := s436.zeroExtend 64
                                                        let L := L.set_l29 s437
                                                        let s438 : BitVec 64 := s435 + s437
                                                        bind (storeI64 .i64Store 0 s433 s438) fun () =>
                                                        let s439 : BitVec 32 := L.l23
                                                        let s440 : BitVec 32 := s439 + (9699608#32)
                                                        let s441 : BitVec 64 := L.l29
                                                        bind (storeI64 .i64Store 0 s440 s441) fun () =>
                                                        let s442 : BitVec 32 := L.l21
                                                        let L := L.set_l25 s442
                                                        pure (.br 1 L))) fun L =>
                                                    let s443 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 276 s443) fun (s444 : BitVec 32) =>
                                                    let s445 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 280 s445) fun (s446 : BitVec 32) =>
                                                    let s447 : BitVec 32 := bool32 (s444 == s446)
                                                    if s447 != 0#32 then pure (.br 8 L) else
                                                    pure (.br 10 L))) fun L =>
                                                let s448 : BitVec 32 := L.l22
                                                let s449 : BitVec 32 := s448 + (4294967295#32)
                                                let L := L.set_l22 s449
                                                pure (.br 0 L)) fun L =>
                                            pure (.fall L))) fun L =>
                                        let s450 : BitVec 32 := L.l19
                                        let s451 : BitVec 32 := bool32 ((8192#32).ult s450)
                                        if s451 != 0#32 then pure (.br 7 L) else
                                        let L := L.set_l21 (10002712#32)
                                        let s452 : BitVec 32 := L.l19
                                        let L := L.set_l22 s452
                                        seq (block (
                                            seq (loop fuel L fun L =>
                                                let s453 : BitVec 32 := L.l22
                                                let s454 : BitVec 32 := bool32 (s453 == 0#32)
                                                if s454 != 0#32 then pure (.br 1 L) else
                                                let s455 : BitVec 32 := L.l21
                                                bind (storeI32 .i32Store 0 s455 (4294967295#32)) fun () =>
                                                let s456 : BitVec 32 := L.l22
                                                let s457 : BitVec 32 := s456 + (4294967295#32)
                                                let L := L.set_l22 s457
                                                let s458 : BitVec 32 := L.l21
                                                let s459 : BitVec 32 := s458 + (4#32)
                                                let L := L.set_l21 s459
                                                pure (.br 0 L)) fun L =>
                                            pure (.fall L))) fun L =>
                                        let s460 : BitVec 32 := L.l1
                                        bind (storeI32 .i32Store 116 s460 (0#32)) fun () =>
                                        let s461 : BitVec 32 := L.l1
                                        let s462 : BitVec 32 := L.l23
                                        bind (storeI32 .i32Store 112 s461 s462) fun () =>
                                        let s463 : BitVec 32 := L.l1
                                        let s464 : BitVec 32 := L.l24
                                        bind (storeI32 .i32Store 108 s463 s464) fun () =>
                                        bind (storeI32 .i32Store 12165400 (0#32) (0#32)) fun () =>
                                        let s465 : BitVec 32 := L.l1
                                        let s466 : BitVec 32 := s465 + (120#32)
                                        let s467 : BitVec 32 := L.l1
                                        let s468 : BitVec 32 := s467 + (108#32)
                                        bind (f9 fuel s466 s468) fun () =>
                                        let s469 : BitVec 32 := L.l1
                                        bind (loadI32 .i32Load16_u 124 s469) fun (s470 : BitVec 32) =>
                                        if s470 != 0#32 then pure (.br 7 L) else
                                        let s471 : BitVec 32 := L.l1
                                        bind (loadI32 .i32Load 120 s471) fun (s472 : BitVec 32) =>
                                        let s473 : BitVec 32 := L.l19
                                        let s474 : BitVec 32 := bool32 (s472 != s473)
                                        if s474 != 0#32 then pure (.br 7 L) else
                                        let L := L.set_l25 (0#32)
                                        seq (block (
                                            seq (loop fuel L fun L =>
                                                let s475 : BitVec 32 := L.l25
                                                let s476 : BitVec 32 := L.l19
                                                let s477 : BitVec 32 := bool32 (s475 == s476)
                                                if s477 != 0#32 then pure (.br 1 L) else
                                                let s478 : BitVec 32 := L.l1
                                                let s479 : BitVec 32 := s478 + (128#32)
                                                let s480 : BitVec 32 := L.l1
                                                let s481 : BitVec 32 := s480 + (108#32)
                                                bind (f9 fuel s479 s481) fun () =>
                                                let s482 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load16_u 132 s482) fun (s483 : BitVec 32) =>
                                                if s483 != 0#32 then pure (.br 9 L) else
                                                let s484 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 112 s484) fun (s485 : BitVec 32) =>
                                                let s486 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 116 s486) fun (s487 : BitVec 32) =>
                                                let L := L.set_l21 s487
                                                let s488 : BitVec 32 := s485 - s487
                                                let s489 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 128 s489) fun (s490 : BitVec 32) =>
                                                let L := L.set_l22 s490
                                                let s491 : BitVec 32 := bool32 (s488.ult s490)
                                                if s491 != 0#32 then pure (.br 9 L) else
                                                let s492 : BitVec 32 := L.l1
                                                let s493 : BitVec 32 := L.l25
                                                bind (storeI32 .i32Store 136 s492 s493) fun () =>
                                                let s494 : BitVec 32 := L.l25
                                                let s495 : BitVec 32 := s494 <<< ((3#32).toNat % 32)
                                                let L := L.set_l23 s495
                                                let s496 : BitVec 32 := s495 + (9437464#32)
                                                let s497 : BitVec 32 := L.l22
                                                bind (storeI32 .i32Store 0 s496 s497) fun () =>
                                                let s498 : BitVec 32 := L.l23
                                                let s499 : BitVec 32 := s498 + (9437460#32)
                                                let s500 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 108 s500) fun (s501 : BitVec 32) =>
                                                let s502 : BitVec 32 := L.l21
                                                let s503 : BitVec 32 := s501 + s502
                                                let L := L.set_l23 s503
                                                bind (storeI32 .i32Store 0 s499 s503) fun () =>
                                                let s504 : BitVec 32 := L.l1
                                                let s505 : BitVec 32 := L.l19
                                                bind (storeI32 .i32Store 140 s504 s505) fun () =>
                                                let s506 : BitVec 32 := L.l1
                                                let s507 : BitVec 32 := L.l21
                                                let s508 : BitVec 32 := L.l22
                                                let s509 : BitVec 32 := s507 + s508
                                                bind (storeI32 .i32Store 116 s506 s509) fun () =>
                                                let s510 : BitVec 32 := L.l1
                                                bind (storeI32 .i32Store 152 s510 (0#32)) fun () =>
                                                let s511 : BitVec 32 := L.l1
                                                let s512 : BitVec 32 := L.l22
                                                bind (storeI32 .i32Store 148 s511 s512) fun () =>
                                                let s513 : BitVec 32 := L.l1
                                                let s514 : BitVec 32 := L.l23
                                                bind (storeI32 .i32Store 144 s513 s514) fun () =>
                                                let s515 : BitVec 32 := L.l1
                                                let s516 : BitVec 32 := s515 + (156#32)
                                                let s517 : BitVec 32 := L.l1
                                                let s518 : BitVec 32 := s517 + (144#32)
                                                bind (f9 fuel s516 s518) fun () =>
                                                let s519 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load16_u 160 s519) fun (s520 : BitVec 32) =>
                                                if s520 != 0#32 then pure (.br 9 L) else
                                                let s521 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 156 s521) fun (s522 : BitVec 32) =>
                                                let s523 : BitVec 32 := s522 + (1#32)
                                                let L := L.set_l22 s523
                                                seq (block (
                                                    seq (loop fuel L fun L =>
                                                        seq (block (
                                                            let s524 : BitVec 32 := L.l22
                                                            let s525 : BitVec 32 := s524 + (4294967295#32)
                                                            let L := L.set_l22 s525
                                                            if s525 != 0#32 then pure (.br 0 L) else
                                                            let L := L.set_l27 (0#32)
                                                            pure (.br 2 L))) fun L =>
                                                        let s526 : BitVec 32 := L.l1
                                                        let s527 : BitVec 32 := s526 + (164#32)
                                                        let s528 : BitVec 32 := L.l1
                                                        let s529 : BitVec 32 := s528 + (144#32)
                                                        bind (f9 fuel s527 s529) fun () =>
                                                        let s530 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load16_u 168 s530) fun (s531 : BitVec 32) =>
                                                        if s531 != 0#32 then pure (.br 11 L) else
                                                        let s532 : BitVec 32 := L.l1
                                                        let s533 : BitVec 32 := s532 + (172#32)
                                                        let s534 : BitVec 32 := L.l1
                                                        let s535 : BitVec 32 := s534 + (144#32)
                                                        bind (f14 fuel s533 s535) fun () =>
                                                        let s536 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load16_u 172 s536) fun (s537 : BitVec 32) =>
                                                        if s537 != 0#32 then pure (.br 11 L) else
                                                        pure (.br 0 L)) fun L =>
                                                    pure (.fall L))) fun L =>
                                                seq (loop fuel L fun L =>
                                                    let s538 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 152 s538) fun (s539 : BitVec 32) =>
                                                    let L := L.set_l22 s539
                                                    let s540 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 148 s540) fun (s541 : BitVec 32) =>
                                                    let L := L.set_l24 s541
                                                    let s542 : BitVec 32 := bool32 (s541.ule s539)
                                                    if s542 != 0#32 then pure (.br 10 L) else
                                                    let s543 : BitVec 32 := L.l1
                                                    let s544 : BitVec 32 := s543 + (176#32)
                                                    let s545 : BitVec 32 := s544 + (8#32)
                                                    bind (storeI64 .i64Store 0 s545 (0#64)) fun () =>
                                                    let s546 : BitVec 32 := L.l1
                                                    let s547 : BitVec 32 := s546 + (176#32)
                                                    let s548 : BitVec 32 := s547 + (16#32)
                                                    bind (storeI32 .i32Store 0 s548 (0#32)) fun () =>
                                                    let s549 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store8 202 s549 (0#32)) fun () =>
                                                    let s550 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store8 201 s550 (0#32)) fun () =>
                                                    let s551 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store8 203 s551 (0#32)) fun () =>
                                                    let s552 : BitVec 32 := L.l1
                                                    bind (storeI64 .i64Store 176 s552 (0#64)) fun () =>
                                                    let s553 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store8 197 s553 (0#32)) fun () =>
                                                    let s554 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store16 198 s554 (0#32)) fun () =>
                                                    let s555 : BitVec 32 := L.l1
                                                    let s556 : BitVec 32 := L.l22
                                                    let s557 : BitVec 32 := s556 + (1#32)
                                                    let L := L.set_l23 s557
                                                    bind (storeI32 .i32Store 152 s555 s557) fun () =>
                                                    let s558 : BitVec 32 := L.l1
                                                    let s559 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 144 s559) fun (s560 : BitVec 32) =>
                                                    let L := L.set_l26 s560
                                                    let s561 : BitVec 32 := L.l22
                                                    let s562 : BitVec 32 := s560 + s561
                                                    bind (loadI32 .i32Load8_u 0 s562) fun (s563 : BitVec 32) =>
                                                    let L := L.set_l21 s563
                                                    bind (storeI32 .i32Store8 196 s558 s563) fun () =>
                                                    seq (block (
                                                        seq (block (
                                                            seq (block (
                                                                seq (block (
                                                                    seq (block (
                                                                        seq (block (
                                                                            seq (block (
                                                                                seq (block (
                                                                                    seq (block (
                                                                                        seq (block (
                                                                                            seq (block (
                                                                                                seq (block (
                                                                                                    seq (block (
                                                                                                        seq (block (
                                                                                                            seq (block (
                                                                                                                seq (block (
                                                                                                                    seq (block (
                                                                                                                        seq (block (
                                                                                                                            seq (block (
                                                                                                                                seq (block (
                                                                                                                                    seq (block (
                                                                                                                                        seq (block (
                                                                                                                                            seq (block (
                                                                                                                                                seq (block (
                                                                                                                                                    seq (block (
                                                                                                                                                        seq (block (
                                                                                                                                                            seq (block (
                                                                                                                                                                seq (block (
                                                                                                                                                                    seq (block (
                                                                                                                                                                        seq (block (
                                                                                                                                                                            seq (block (
                                                                                                                                                                                seq (block (
                                                                                                                                                                                    seq (block (
                                                                                                                                                                                        seq (block (
                                                                                                                                                                                            seq (block (
                                                                                                                                                                                                seq (block (
                                                                                                                                                                                                    seq (block (
                                                                                                                                                                                                        let s564 : BitVec 32 := L.l21
                                                                                                                                                                                                        match s564.toNat with
                                                                                                                                                                                                        | 0 => pure (.br 35 L)
                                                                                                                                                                                                        | 1 => pure (.br 35 L)
                                                                                                                                                                                                        | 2 => pure (.br 9 L)
                                                                                                                                                                                                        | 3 => pure (.br 9 L)
                                                                                                                                                                                                        | 4 => pure (.br 9 L)
                                                                                                                                                                                                        | 5 => pure (.br 35 L)
                                                                                                                                                                                                        | 6 => pure (.br 11 L)
                                                                                                                                                                                                        | 7 => pure (.br 11 L)
                                                                                                                                                                                                        | 8 => pure (.br 11 L)
                                                                                                                                                                                                        | 9 => pure (.br 11 L)
                                                                                                                                                                                                        | 10 => pure (.br 11 L)
                                                                                                                                                                                                        | 11 => pure (.br 12 L)
                                                                                                                                                                                                        | 12 => pure (.br 20 L)
                                                                                                                                                                                                        | 13 => pure (.br 20 L)
                                                                                                                                                                                                        | 14 => pure (.br 13 L)
                                                                                                                                                                                                        | 15 => pure (.br 35 L)
                                                                                                                                                                                                        | 16 => pure (.br 21 L)
                                                                                                                                                                                                        | 17 => pure (.br 22 L)
                                                                                                                                                                                                        | 18 => pure (.br 21 L)
                                                                                                                                                                                                        | 19 => pure (.br 22 L)
                                                                                                                                                                                                        | 20 => pure (.br 1 L)
                                                                                                                                                                                                        | 21 => pure (.br 11 L)
                                                                                                                                                                                                        | 22 => pure (.br 11 L)
                                                                                                                                                                                                        | 23 => pure (.br 11 L)
                                                                                                                                                                                                        | 24 => pure (.br 11 L)
                                                                                                                                                                                                        | 25 => pure (.br 11 L)
                                                                                                                                                                                                        | 26 => pure (.br 35 L)
                                                                                                                                                                                                        | 27 => pure (.br 35 L)
                                                                                                                                                                                                        | 28 => pure (.br 14 L)
                                                                                                                                                                                                        | 29 => pure (.br 11 L)
                                                                                                                                                                                                        | 30 => pure (.br 11 L)
                                                                                                                                                                                                        | 31 => pure (.br 11 L)
                                                                                                                                                                                                        | 32 => pure (.br 23 L)
                                                                                                                                                                                                        | 33 => pure (.br 23 L)
                                                                                                                                                                                                        | 34 => pure (.br 23 L)
                                                                                                                                                                                                        | 35 => pure (.br 23 L)
                                                                                                                                                                                                        | 36 => pure (.br 23 L)
                                                                                                                                                                                                        | 37 => pure (.br 23 L)
                                                                                                                                                                                                        | 38 => pure (.br 23 L)
                                                                                                                                                                                                        | 39 => pure (.br 11 L)
                                                                                                                                                                                                        | 40 => pure (.br 11 L)
                                                                                                                                                                                                        | 41 => pure (.br 11 L)
                                                                                                                                                                                                        | 42 => pure (.br 11 L)
                                                                                                                                                                                                        | 43 => pure (.br 11 L)
                                                                                                                                                                                                        | 44 => pure (.br 11 L)
                                                                                                                                                                                                        | 45 => pure (.br 11 L)
                                                                                                                                                                                                        | 46 => pure (.br 11 L)
                                                                                                                                                                                                        | 47 => pure (.br 11 L)
                                                                                                                                                                                                        | 48 => pure (.br 11 L)
                                                                                                                                                                                                        | 49 => pure (.br 11 L)
                                                                                                                                                                                                        | 50 => pure (.br 11 L)
                                                                                                                                                                                                        | 51 => pure (.br 11 L)
                                                                                                                                                                                                        | 52 => pure (.br 11 L)
                                                                                                                                                                                                        | 53 => pure (.br 11 L)
                                                                                                                                                                                                        | 54 => pure (.br 11 L)
                                                                                                                                                                                                        | 55 => pure (.br 11 L)
                                                                                                                                                                                                        | 56 => pure (.br 11 L)
                                                                                                                                                                                                        | 57 => pure (.br 11 L)
                                                                                                                                                                                                        | 58 => pure (.br 11 L)
                                                                                                                                                                                                        | 59 => pure (.br 11 L)
                                                                                                                                                                                                        | 60 => pure (.br 11 L)
                                                                                                                                                                                                        | 61 => pure (.br 11 L)
                                                                                                                                                                                                        | 62 => pure (.br 11 L)
                                                                                                                                                                                                        | 63 => pure (.br 10 L)
                                                                                                                                                                                                        | 64 => pure (.br 10 L)
                                                                                                                                                                                                        | 65 => pure (.br 15 L)
                                                                                                                                                                                                        | 66 => pure (.br 16 L)
                                                                                                                                                                                                        | 67 => pure (.br 2 L)
                                                                                                                                                                                                        | 68 => pure (.br 3 L)
                                                                                                                                                                                                        | _ => pure (.br 0 L))) fun L =>
                                                                                                                                                                                                    seq (block (
                                                                                                                                                                                                        let s565 : BitVec 32 := L.l21
                                                                                                                                                                                                        let s566 : BitVec 32 := s565 + (4294967088#32)
                                                                                                                                                                                                        match s566.toNat with
                                                                                                                                                                                                        | 0 => pure (.br 4 L)
                                                                                                                                                                                                        | 1 => pure (.br 35 L)
                                                                                                                                                                                                        | 2 => pure (.br 5 L)
                                                                                                                                                                                                        | _ => pure (.br 0 L))) fun L =>
                                                                                                                                                                                                    let s567 : BitVec 32 := L.l21
                                                                                                                                                                                                    let s568 : BitVec 32 := s567 + (4294967044#32)
                                                                                                                                                                                                    match s568.toNat with
                                                                                                                                                                                                    | 0 => pure (.br 5 L)
                                                                                                                                                                                                    | 1 => pure (.br 6 L)
                                                                                                                                                                                                    | 2 => pure (.br 7 L)
                                                                                                                                                                                                    | _ => pure (.br 10 L))) fun L =>
                                                                                                                                                                                                let s569 : BitVec 32 := L.l1
                                                                                                                                                                                                let s570 : BitVec 32 := s569 + (228#32)
                                                                                                                                                                                                let s571 : BitVec 32 := L.l1
                                                                                                                                                                                                let s572 : BitVec 32 := s571 + (144#32)
                                                                                                                                                                                                bind (f9 fuel s570 s572) fun () =>
                                                                                                                                                                                                let s573 : BitVec 32 := L.l1
                                                                                                                                                                                                bind (loadI32 .i32Load16_u 232 s573) fun (s574 : BitVec 32) =>
                                                                                                                                                                                                if s574 != 0#32 then pure (.br 45 L) else
                                                                                                                                                                                                pure (.br 33 L))) fun L =>
                                                                                                                                                                                            let s575 : BitVec 32 := L.l24
                                                                                                                                                                                            let s576 : BitVec 32 := L.l23
                                                                                                                                                                                            let s577 : BitVec 32 := s575 - s576
                                                                                                                                                                                            let s578 : BitVec 32 := bool32 (s577.ult (4#32))
                                                                                                                                                                                            if s578 != 0#32 then pure (.br 44 L) else
                                                                                                                                                                                            let s579 : BitVec 32 := L.l1
                                                                                                                                                                                            let s580 : BitVec 32 := L.l22
                                                                                                                                                                                            let s581 : BitVec 32 := s580 + (5#32)
                                                                                                                                                                                            bind (storeI32 .i32Store 152 s579 s581) fun () =>
                                                                                                                                                                                            pure (.br 32 L))) fun L =>
                                                                                                                                                                                        let s582 : BitVec 32 := L.l24
                                                                                                                                                                                        let s583 : BitVec 32 := L.l23
                                                                                                                                                                                        let s584 : BitVec 32 := s582 - s583
                                                                                                                                                                                        let s585 : BitVec 32 := bool32 (s584.ult (8#32))
                                                                                                                                                                                        if s585 != 0#32 then pure (.br 43 L) else
                                                                                                                                                                                        let s586 : BitVec 32 := L.l1
                                                                                                                                                                                        let s587 : BitVec 32 := L.l22
                                                                                                                                                                                        let s588 : BitVec 32 := s587 + (9#32)
                                                                                                                                                                                        bind (storeI32 .i32Store 152 s586 s588) fun () =>
                                                                                                                                                                                        pure (.br 31 L))) fun L =>
                                                                                                                                                                                    let s589 : BitVec 32 := L.l1
                                                                                                                                                                                    let s590 : BitVec 32 := s589 + (272#32)
                                                                                                                                                                                    let s591 : BitVec 32 := L.l1
                                                                                                                                                                                    let s592 : BitVec 32 := s591 + (144#32)
                                                                                                                                                                                    bind (f15 fuel s590 s592 (5#32)) fun () =>
                                                                                                                                                                                    let s593 : BitVec 32 := L.l1
                                                                                                                                                                                    bind (loadI32 .i32Load16_u 280 s593) fun (s594 : BitVec 32) =>
                                                                                                                                                                                    if s594 != 0#32 then pure (.br 42 L) else
                                                                                                                                                                                    pure (.br 30 L))) fun L =>
                                                                                                                                                                                let s595 : BitVec 32 := L.l1
                                                                                                                                                                                let s596 : BitVec 32 := s595 + (288#32)
                                                                                                                                                                                let s597 : BitVec 32 := L.l1
                                                                                                                                                                                let s598 : BitVec 32 := s597 + (144#32)
                                                                                                                                                                                bind (f9 fuel s596 s598) fun () =>
                                                                                                                                                                                let s599 : BitVec 32 := L.l1
                                                                                                                                                                                bind (loadI32 .i32Load16_u 292 s599) fun (s600 : BitVec 32) =>
                                                                                                                                                                                if s600 != 0#32 then pure (.br 41 L) else
                                                                                                                                                                                pure (.br 29 L))) fun L =>
                                                                                                                                                                            let s601 : BitVec 32 := L.l1
                                                                                                                                                                            let s602 : BitVec 32 := s601 + (344#32)
                                                                                                                                                                            let s603 : BitVec 32 := L.l1
                                                                                                                                                                            let s604 : BitVec 32 := s603 + (144#32)
                                                                                                                                                                            bind (f9 fuel s602 s604) fun () =>
                                                                                                                                                                            let s605 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load16_u 348 s605) fun (s606 : BitVec 32) =>
                                                                                                                                                                            if s606 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            let s607 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load 344 s607) fun (s608 : BitVec 32) =>
                                                                                                                                                                            let L := L.set_l22 s608
                                                                                                                                                                            let s609 : BitVec 32 := bool32 ((17#32).ult s608)
                                                                                                                                                                            if s609 != 0#32 then pure (.br 18 L) else
                                                                                                                                                                            let s610 : BitVec 32 := L.l22
                                                                                                                                                                            let s611 : BitVec 32 := (1#32) <<< (s610.toNat % 32)
                                                                                                                                                                            let L := L.set_l21 s611
                                                                                                                                                                            let s612 : BitVec 32 := s611 &&& (240128#32)
                                                                                                                                                                            if s612 != 0#32 then pure (.br 10 L) else
                                                                                                                                                                            let s613 : BitVec 32 := L.l21
                                                                                                                                                                            let s614 : BitVec 32 := s613 &&& (21760#32)
                                                                                                                                                                            let s615 : BitVec 32 := bool32 (s614 == 0#32)
                                                                                                                                                                            if s615 != 0#32 then pure (.br 18 L) else
                                                                                                                                                                            let s616 : BitVec 32 := L.l1
                                                                                                                                                                            let s617 : BitVec 32 := s616 + (352#32)
                                                                                                                                                                            let s618 : BitVec 32 := L.l1
                                                                                                                                                                            let s619 : BitVec 32 := s618 + (144#32)
                                                                                                                                                                            bind (f9 fuel s617 s619) fun () =>
                                                                                                                                                                            let s620 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load16_u 356 s620) fun (s621 : BitVec 32) =>
                                                                                                                                                                            if s621 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            let s622 : BitVec 32 := L.l1
                                                                                                                                                                            let s623 : BitVec 32 := s622 + (376#32)
                                                                                                                                                                            let s624 : BitVec 32 := L.l1
                                                                                                                                                                            let s625 : BitVec 32 := s624 + (144#32)
                                                                                                                                                                            bind (f9 fuel s623 s625) fun () =>
                                                                                                                                                                            let s626 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load16_u 380 s626) fun (s627 : BitVec 32) =>
                                                                                                                                                                            if s627 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            pure (.br 19 L))) fun L =>
                                                                                                                                                                        let s628 : BitVec 32 := L.l1
                                                                                                                                                                        let s629 : BitVec 32 := s628 + (360#32)
                                                                                                                                                                        let s630 : BitVec 32 := L.l1
                                                                                                                                                                        let s631 : BitVec 32 := s630 + (144#32)
                                                                                                                                                                        bind (f9 fuel s629 s631) fun () =>
                                                                                                                                                                        let s632 : BitVec 32 := L.l1
                                                                                                                                                                        bind (loadI32 .i32Load16_u 364 s632) fun (s633 : BitVec 32) =>
                                                                                                                                                                        if s633 != 0#32 then pure (.br 39 L) else
                                                                                                                                                                        seq (block (
                                                                                                                                                                            seq (block (
                                                                                                                                                                                let s634 : BitVec 32 := L.l1
                                                                                                                                                                                bind (loadI32 .i32Load 360 s634) fun (s635 : BitVec 32) =>
                                                                                                                                                                                let L := L.set_l22 s635
                                                                                                                                                                                let s636 : BitVec 32 := s635 + (4294967284#32)
                                                                                                                                                                                let s637 : BitVec 32 := bool32 (s636.ult (2#32))
                                                                                                                                                                                if s637 != 0#32 then pure (.br 0 L) else
                                                                                                                                                                                let s638 : BitVec 32 := L.l22
                                                                                                                                                                                let s639 : BitVec 32 := s638 + (4294967204#32)
                                                                                                                                                                                let s640 : BitVec 32 := bool32 ((2#32).ule s639)
                                                                                                                                                                                if s640 != 0#32 then pure (.br 1 L) else
                                                                                                                                                                                let s641 : BitVec 32 := L.l1
                                                                                                                                                                                let s642 : BitVec 32 := s641 + (144#32)
                                                                                                                                                                                bind (f16 fuel s642) fun (s643 : BitVec 32) =>
                                                                                                                                                                                let s644 : BitVec 32 := s643 &&& (65535#32)
                                                                                                                                                                                if s644 != 0#32 then pure (.br 41 L) else
                                                                                                                                                                                pure (.br 28 L))) fun L =>
                                                                                                                                                                            let s645 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load 148 s645) fun (s646 : BitVec 32) =>
                                                                                                                                                                            let s647 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load 152 s647) fun (s648 : BitVec 32) =>
                                                                                                                                                                            let L := L.set_l21 s648
                                                                                                                                                                            let s649 : BitVec 32 := s646 - s648
                                                                                                                                                                            let s650 : BitVec 32 := bool32 (s649.ult (16#32))
                                                                                                                                                                            if s650 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            let s651 : BitVec 32 := L.l21
                                                                                                                                                                            let s652 : BitVec 32 := s651 + (16#32)
                                                                                                                                                                            let L := L.set_l21 s652
                                                                                                                                                                            pure (.br 26 L))) fun L =>
                                                                                                                                                                        seq (block (
                                                                                                                                                                            let s653 : BitVec 32 := L.l22
                                                                                                                                                                            let s654 : BitVec 32 := bool32 (s653.ult (12#32))
                                                                                                                                                                            if s654 != 0#32 then pure (.br 0 L) else
                                                                                                                                                                            let s655 : BitVec 32 := L.l22
                                                                                                                                                                            let s656 : BitVec 32 := s655 + (4294967275#32)
                                                                                                                                                                            let s657 : BitVec 32 := bool32 (s656.ult (14#32))
                                                                                                                                                                            if s657 != 0#32 then pure (.br 25 L) else
                                                                                                                                                                            seq (block (
                                                                                                                                                                                let s658 : BitVec 32 := L.l22
                                                                                                                                                                                let s659 : BitVec 32 := s658 + (4294967212#32)
                                                                                                                                                                                let s660 : BitVec 32 := bool32 (s659.ult (8#32))
                                                                                                                                                                                if s660 != 0#32 then pure (.br 0 L) else
                                                                                                                                                                                let s661 : BitVec 32 := L.l22
                                                                                                                                                                                let s662 : BitVec 32 := s661 + (4294967202#32)
                                                                                                                                                                                let s663 : BitVec 32 := bool32 (s662.ult (182#32))
                                                                                                                                                                                if s663 != 0#32 then pure (.br 28 L) else
                                                                                                                                                                                let s664 : BitVec 32 := L.l22
                                                                                                                                                                                let s665 : BitVec 32 := s664 + (4294967282#32)
                                                                                                                                                                                let s666 : BitVec 32 := bool32 (s665.ult (7#32))
                                                                                                                                                                                if s666 != 0#32 then pure (.br 28 L) else
                                                                                                                                                                                let s667 : BitVec 32 := L.l22
                                                                                                                                                                                let s668 : BitVec 32 := s667 + (4294967261#32)
                                                                                                                                                                                let s669 : BitVec 32 := bool32 ((49#32).ule s668)
                                                                                                                                                                                if s669 != 0#32 then pure (.br 41 L) else
                                                                                                                                                                                pure (.br 28 L))) fun L =>
                                                                                                                                                                            let s670 : BitVec 32 := L.l1
                                                                                                                                                                            let s671 : BitVec 32 := s670 + (144#32)
                                                                                                                                                                            bind (f16 fuel s671) fun (s672 : BitVec 32) =>
                                                                                                                                                                            let s673 : BitVec 32 := s672 &&& (65535#32)
                                                                                                                                                                            if s673 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            let s674 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load 152 s674) fun (s675 : BitVec 32) =>
                                                                                                                                                                            let L := L.set_l21 s675
                                                                                                                                                                            let s676 : BitVec 32 := L.l1
                                                                                                                                                                            bind (loadI32 .i32Load 148 s676) fun (s677 : BitVec 32) =>
                                                                                                                                                                            let s678 : BitVec 32 := bool32 (s677.ule s675)
                                                                                                                                                                            if s678 != 0#32 then pure (.br 40 L) else
                                                                                                                                                                            let s679 : BitVec 32 := L.l21
                                                                                                                                                                            let s680 : BitVec 32 := s679 + (1#32)
                                                                                                                                                                            let L := L.set_l21 s680
                                                                                                                                                                            pure (.br 26 L))) fun L =>
                                                                                                                                                                        let s681 : BitVec 32 := L.l1
                                                                                                                                                                        let s682 : BitVec 32 := s681 + (144#32)
                                                                                                                                                                        bind (f16 fuel s682) fun (s683 : BitVec 32) =>
                                                                                                                                                                        let s684 : BitVec 32 := s683 &&& (65535#32)
                                                                                                                                                                        if s684 != 0#32 then pure (.br 39 L) else
                                                                                                                                                                        pure (.br 26 L))) fun L =>
                                                                                                                                                                    let s685 : BitVec 32 := L.l1
                                                                                                                                                                    let s686 : BitVec 32 := s685 + (360#32)
                                                                                                                                                                    let s687 : BitVec 32 := L.l1
                                                                                                                                                                    let s688 : BitVec 32 := s687 + (144#32)
                                                                                                                                                                    bind (f9 fuel s686 s688) fun () =>
                                                                                                                                                                    let s689 : BitVec 32 := L.l1
                                                                                                                                                                    bind (loadI32 .i32Load16_u 364 s689) fun (s690 : BitVec 32) =>
                                                                                                                                                                    if s690 != 0#32 then pure (.br 38 L) else
                                                                                                                                                                    let s691 : BitVec 32 := L.l1
                                                                                                                                                                    bind (loadI32 .i32Load 360 s691) fun (s692 : BitVec 32) =>
                                                                                                                                                                    let L := L.set_l22 s692
                                                                                                                                                                    let s693 : BitVec 32 := bool32 (s692 != (3#32))
                                                                                                                                                                    if s693 != 0#32 then pure (.br 9 L) else
                                                                                                                                                                    let s694 : BitVec 32 := L.l1
                                                                                                                                                                    bind (loadI32 .i32Load 152 s694) fun (s695 : BitVec 32) =>
                                                                                                                                                                    let L := L.set_l21 s695
                                                                                                                                                                    let s696 : BitVec 32 := L.l1
                                                                                                                                                                    bind (loadI32 .i32Load 148 s696) fun (s697 : BitVec 32) =>
                                                                                                                                                                    let s698 : BitVec 32 := bool32 (s697.ule s695)
                                                                                                                                                                    if s698 != 0#32 then pure (.br 38 L) else
                                                                                                                                                                    let s699 : BitVec 32 := L.l1
                                                                                                                                                                    let s700 : BitVec 32 := L.l21
                                                                                                                                                                    let s701 : BitVec 32 := s700 + (1#32)
                                                                                                                                                                    bind (storeI32 .i32Store 152 s699 s701) fun () =>
                                                                                                                                                                    pure (.br 10 L))) fun L =>
                                                                                                                                                                let s702 : BitVec 32 := L.l24
                                                                                                                                                                let s703 : BitVec 32 := L.l23
                                                                                                                                                                let s704 : BitVec 32 := bool32 (s702.ule s703)
                                                                                                                                                                if s704 != 0#32 then pure (.br 37 L) else
                                                                                                                                                                let s705 : BitVec 32 := L.l26
                                                                                                                                                                let s706 : BitVec 32 := L.l23
                                                                                                                                                                let s707 : BitVec 32 := s705 + s706
                                                                                                                                                                bind (loadI32 .i32Load8_u 0 s707) fun (s708 : BitVec 32) =>
                                                                                                                                                                let L := L.set_l23 s708
                                                                                                                                                                let s709 : BitVec 32 := s708 + (4294967197#32)
                                                                                                                                                                let L := L.set_l21 s709
                                                                                                                                                                let s710 : BitVec 32 := bool32 ((28#32).ult s709)
                                                                                                                                                                if s710 != 0#32 then pure (.br 18 L) else
                                                                                                                                                                let s711 : BitVec 32 := L.l21
                                                                                                                                                                let s712 : BitVec 32 := (1#32) <<< (s711.toNat % 32)
                                                                                                                                                                let L := L.set_l21 s712
                                                                                                                                                                let s713 : BitVec 32 := s712 &&& (520105984#32)
                                                                                                                                                                if s713 != 0#32 then pure (.br 19 L) else
                                                                                                                                                                let s714 : BitVec 32 := L.l21
                                                                                                                                                                let s715 : BitVec 32 := s714 &&& (3#32)
                                                                                                                                                                let s716 : BitVec 32 := bool32 (s715 == 0#32)
                                                                                                                                                                if s716 != 0#32 then pure (.br 18 L) else
                                                                                                                                                                let s717 : BitVec 32 := L.l1
                                                                                                                                                                let s718 : BitVec 32 := s717 + (376#32)
                                                                                                                                                                let s719 : BitVec 32 := L.l1
                                                                                                                                                                let s720 : BitVec 32 := s719 + (144#32)
                                                                                                                                                                bind (f14 fuel s718 s720) fun () =>
                                                                                                                                                                let s721 : BitVec 32 := L.l1
                                                                                                                                                                bind (loadI32 .i32Load16_u 376 s721) fun (s722 : BitVec 32) =>
                                                                                                                                                                if s722 != 0#32 then pure (.br 37 L) else
                                                                                                                                                                pure (.br 21 L))) fun L =>
                                                                                                                                                            let s723 : BitVec 32 := L.l1
                                                                                                                                                            let s724 : BitVec 32 := s723 + (336#32)
                                                                                                                                                            let s725 : BitVec 32 := L.l1
                                                                                                                                                            let s726 : BitVec 32 := s725 + (144#32)
                                                                                                                                                            bind (f9 fuel s724 s726) fun () =>
                                                                                                                                                            let s727 : BitVec 32 := L.l1
                                                                                                                                                            bind (loadI32 .i32Load16_u 340 s727) fun (s728 : BitVec 32) =>
                                                                                                                                                            if s728 != 0#32 then pure (.br 36 L) else
                                                                                                                                                            pure (.br 24 L))) fun L =>
                                                                                                                                                        let s729 : BitVec 32 := L.l21
                                                                                                                                                        let s730 : BitVec 32 := s729 + (4294967256#32)
                                                                                                                                                        let s731 : BitVec 32 := s730 &&& (255#32)
                                                                                                                                                        let s732 : BitVec 32 := bool32 (s731.ult (23#32))
                                                                                                                                                        if s732 != 0#32 then pure (.br 15 L) else
                                                                                                                                                        let s733 : BitVec 32 := L.l21
                                                                                                                                                        let s734 : BitVec 32 := s733 + (4294967227#32)
                                                                                                                                                        let s735 : BitVec 32 := Numeric.evalI32Un .extend8_s s734
                                                                                                                                                        let s736 : BitVec 32 := bool32 (s735.sle (4294967295#32))
                                                                                                                                                        if s736 != 0#32 then pure (.br 35 L) else
                                                                                                                                                        pure (.br 23 L))) fun L =>
                                                                                                                                                    let s737 : BitVec 32 := L.l27
                                                                                                                                                    let s738 : BitVec 32 := bool32 (s737 == 0#32)
                                                                                                                                                    if s738 != 0#32 then pure (.br 11 L) else
                                                                                                                                                    let s739 : BitVec 32 := L.l27
                                                                                                                                                    let s740 : BitVec 32 := s739 + (4294967295#32)
                                                                                                                                                    let L := L.set_l27 s740
                                                                                                                                                    pure (.br 22 L))) fun L =>
                                                                                                                                                let s741 : BitVec 32 := L.l1
                                                                                                                                                let s742 : BitVec 32 := s741 + (204#32)
                                                                                                                                                let s743 : BitVec 32 := L.l1
                                                                                                                                                let s744 : BitVec 32 := s743 + (144#32)
                                                                                                                                                bind (f9 fuel s742 s744) fun () =>
                                                                                                                                                let s745 : BitVec 32 := L.l1
                                                                                                                                                bind (loadI32 .i32Load16_u 208 s745) fun (s746 : BitVec 32) =>
                                                                                                                                                if s746 != 0#32 then pure (.br 33 L) else
                                                                                                                                                let s747 : BitVec 32 := L.l1
                                                                                                                                                bind (storeI32 .i32Store8 197 s747 (1#32)) fun () =>
                                                                                                                                                let s748 : BitVec 32 := L.l1
                                                                                                                                                let s749 : BitVec 32 := L.l1
                                                                                                                                                bind (loadI32 .i32Load 204 s749) fun (s750 : BitVec 32) =>
                                                                                                                                                let L := L.set_l22 s750
                                                                                                                                                let s751 : BitVec 64 := s750.zeroExtend 64
                                                                                                                                                bind (storeI64 .i64Store 176 s748 s751) fun () =>
                                                                                                                                                let s752 : BitVec 32 := L.l1
                                                                                                                                                let s753 : BitVec 32 := s752 + (136#32)
                                                                                                                                                let s754 : BitVec 32 := L.l1
                                                                                                                                                let s755 : BitVec 32 := s754 + (176#32)
                                                                                                                                                bind (f17 fuel s753 s755) fun (s756 : BitVec 32) =>
                                                                                                                                                let s757 : BitVec 32 := s756 &&& (65535#32)
                                                                                                                                                if s757 != 0#32 then pure (.br 33 L) else
                                                                                                                                                let s758 : BitVec 32 := L.l22
                                                                                                                                                let s759 : BitVec 32 := s758 + (1#32)
                                                                                                                                                let L := L.set_l22 s759
                                                                                                                                                seq (loop fuel L fun L =>
                                                                                                                                                    let s760 : BitVec 32 := L.l22
                                                                                                                                                    let s761 : BitVec 32 := s760 + (4294967295#32)
                                                                                                                                                    let L := L.set_l22 s761
                                                                                                                                                    let s762 : BitVec 32 := bool32 (s761 == 0#32)
                                                                                                                                                    if s762 != 0#32 then pure (.br 23 L) else
                                                                                                                                                    let s763 : BitVec 32 := L.l1
                                                                                                                                                    let s764 : BitVec 32 := s763 + (212#32)
                                                                                                                                                    let s765 : BitVec 32 := L.l1
                                                                                                                                                    let s766 : BitVec 32 := s765 + (144#32)
                                                                                                                                                    bind (f9 fuel s764 s766) fun () =>
                                                                                                                                                    let s767 : BitVec 32 := L.l1
                                                                                                                                                    bind (loadI32 .i32Load16_u 216 s767) fun (s768 : BitVec 32) =>
                                                                                                                                                    if s768 != 0#32 then pure (.br 34 L) else
                                                                                                                                                    pure (.br 0 L)) fun L =>
                                                                                                                                                pure (.fall L))) fun L =>
                                                                                                                                            let s769 : BitVec 32 := L.l1
                                                                                                                                            let s770 : BitVec 32 := s769 + (236#32)
                                                                                                                                            let s771 : BitVec 32 := L.l1
                                                                                                                                            let s772 : BitVec 32 := s771 + (144#32)
                                                                                                                                            bind (f9 fuel s770 s772) fun () =>
                                                                                                                                            let s773 : BitVec 32 := L.l1
                                                                                                                                            bind (loadI32 .i32Load16_u 240 s773) fun (s774 : BitVec 32) =>
                                                                                                                                            if s774 != 0#32 then pure (.br 32 L) else
                                                                                                                                            let s775 : BitVec 32 := L.l1
                                                                                                                                            bind (loadI32 .i32Load 236 s775) fun (s776 : BitVec 32) =>
                                                                                                                                            let s777 : BitVec 32 := s776 + (1#32)
                                                                                                                                            let L := L.set_l22 s777
                                                                                                                                            seq (loop fuel L fun L =>
                                                                                                                                                let s778 : BitVec 32 := L.l22
                                                                                                                                                let s779 : BitVec 32 := s778 + (4294967295#32)
                                                                                                                                                let L := L.set_l22 s779
                                                                                                                                                let s780 : BitVec 32 := bool32 (s779 == 0#32)
                                                                                                                                                if s780 != 0#32 then pure (.br 21 L) else
                                                                                                                                                let s781 : BitVec 32 := L.l1
                                                                                                                                                let s782 : BitVec 32 := s781 + (244#32)
                                                                                                                                                let s783 : BitVec 32 := L.l1
                                                                                                                                                let s784 : BitVec 32 := s783 + (144#32)
                                                                                                                                                bind (f14 fuel s782 s784) fun () =>
                                                                                                                                                let s785 : BitVec 32 := L.l1
                                                                                                                                                bind (loadI32 .i32Load16_u 244 s785) fun (s786 : BitVec 32) =>
                                                                                                                                                if s786 != 0#32 then pure (.br 33 L) else
                                                                                                                                                pure (.br 0 L)) fun L =>
                                                                                                                                            pure (.fall L))) fun L =>
                                                                                                                                        let s787 : BitVec 32 := L.l1
                                                                                                                                        let s788 : BitVec 32 := s787 + (248#32)
                                                                                                                                        let s789 : BitVec 32 := L.l1
                                                                                                                                        let s790 : BitVec 32 := s789 + (144#32)
                                                                                                                                        bind (f18 fuel s788 s790) fun () =>
                                                                                                                                        let s791 : BitVec 32 := L.l1
                                                                                                                                        bind (loadI32 .i32Load16_u 252 s791) fun (s792 : BitVec 32) =>
                                                                                                                                        if s792 != 0#32 then pure (.br 31 L) else
                                                                                                                                        let s793 : BitVec 32 := L.l1
                                                                                                                                        bind (storeI32 .i32Store8 197 s793 (1#32)) fun () =>
                                                                                                                                        let s794 : BitVec 32 := L.l1
                                                                                                                                        let s795 : BitVec 32 := L.l1
                                                                                                                                        bind (loadI64 .i64Load32_s 248 s795) fun (s796 : BitVec 64) =>
                                                                                                                                        bind (storeI64 .i64Store 176 s794 s796) fun () =>
                                                                                                                                        pure (.br 19 L))) fun L =>
                                                                                                                                    let s797 : BitVec 32 := L.l1
                                                                                                                                    let s798 : BitVec 32 := s797 + (256#32)
                                                                                                                                    let s799 : BitVec 32 := L.l1
                                                                                                                                    let s800 : BitVec 32 := s799 + (144#32)
                                                                                                                                    bind (f15 fuel s798 s800 (10#32)) fun () =>
                                                                                                                                    let s801 : BitVec 32 := L.l1
                                                                                                                                    bind (loadI32 .i32Load16_u 264 s801) fun (s802 : BitVec 32) =>
                                                                                                                                    if s802 != 0#32 then pure (.br 30 L) else
                                                                                                                                    let s803 : BitVec 32 := L.l1
                                                                                                                                    bind (storeI32 .i32Store8 197 s803 (1#32)) fun () =>
                                                                                                                                    let s804 : BitVec 32 := L.l1
                                                                                                                                    let s805 : BitVec 32 := L.l1
                                                                                                                                    bind (loadI64 .i64Load 256 s805) fun (s806 : BitVec 64) =>
                                                                                                                                    bind (storeI64 .i64Store 176 s804 s806) fun () =>
                                                                                                                                    pure (.br 18 L))) fun L =>
                                                                                                                                let s807 : BitVec 32 := L.l1
                                                                                                                                let s808 : BitVec 32 := s807 + (360#32)
                                                                                                                                let s809 : BitVec 32 := L.l1
                                                                                                                                let s810 : BitVec 32 := s809 + (144#32)
                                                                                                                                bind (f9 fuel s808 s810) fun () =>
                                                                                                                                let s811 : BitVec 32 := L.l1
                                                                                                                                bind (loadI32 .i32Load16_u 364 s811) fun (s812 : BitVec 32) =>
                                                                                                                                if s812 != 0#32 then pure (.br 29 L) else
                                                                                                                                pure (.br 8 L))) fun L =>
                                                                                                                            let s813 : BitVec 32 := L.l1
                                                                                                                            let s814 : BitVec 32 := s813 + (144#32)
                                                                                                                            bind (f16 fuel s814) fun (s815 : BitVec 32) =>
                                                                                                                            let s816 : BitVec 32 := s815 &&& (65535#32)
                                                                                                                            if s816 != 0#32 then pure (.br 28 L) else
                                                                                                                            pure (.fall L))) fun L =>
                                                                                                                        let s817 : BitVec 32 := L.l1
                                                                                                                        bind (storeI32 .i32Store8 199 s817 (1#32)) fun () =>
                                                                                                                        let s818 : BitVec 32 := L.l1
                                                                                                                        let s819 : BitVec 32 := L.l22
                                                                                                                        bind (storeI32 .i32Store 192 s818 s819) fun () =>
                                                                                                                        pure (.br 15 L))) fun L =>
                                                                                                                    let s820 : BitVec 32 := L.l1
                                                                                                                    let s821 : BitVec 32 := s820 + (296#32)
                                                                                                                    let s822 : BitVec 32 := L.l1
                                                                                                                    let s823 : BitVec 32 := s822 + (144#32)
                                                                                                                    bind (f9 fuel s821 s823) fun () =>
                                                                                                                    let s824 : BitVec 32 := L.l1
                                                                                                                    bind (loadI32 .i32Load16_u 300 s824) fun (s825 : BitVec 32) =>
                                                                                                                    if s825 != 0#32 then pure (.br 26 L) else
                                                                                                                    let s826 : BitVec 32 := L.l1
                                                                                                                    bind (storeI32 .i32Store8 197 s826 (1#32)) fun () =>
                                                                                                                    let s827 : BitVec 32 := L.l1
                                                                                                                    let s828 : BitVec 32 := L.l1
                                                                                                                    bind (loadI64 .i64Load32_u 296 s828) fun (s829 : BitVec 64) =>
                                                                                                                    bind (storeI64 .i64Store 176 s827 s829) fun () =>
                                                                                                                    pure (.br 14 L))) fun L =>
                                                                                                                let s830 : BitVec 32 := L.l1
                                                                                                                let s831 : BitVec 32 := s830 + (304#32)
                                                                                                                let s832 : BitVec 32 := L.l1
                                                                                                                let s833 : BitVec 32 := s832 + (144#32)
                                                                                                                bind (f9 fuel s831 s833) fun () =>
                                                                                                                let s834 : BitVec 32 := L.l1
                                                                                                                bind (loadI32 .i32Load16_u 308 s834) fun (s835 : BitVec 32) =>
                                                                                                                if s835 != 0#32 then pure (.br 25 L) else
                                                                                                                let s836 : BitVec 32 := L.l1
                                                                                                                bind (storeI32 .i32Store8 197 s836 (1#32)) fun () =>
                                                                                                                let s837 : BitVec 32 := L.l1
                                                                                                                let s838 : BitVec 32 := L.l1
                                                                                                                bind (loadI64 .i64Load32_u 304 s838) fun (s839 : BitVec 64) =>
                                                                                                                bind (storeI64 .i64Store 176 s837 s839) fun () =>
                                                                                                                pure (.br 13 L))) fun L =>
                                                                                                            let s840 : BitVec 32 := L.l1
                                                                                                            let s841 : BitVec 32 := s840 + (312#32)
                                                                                                            let s842 : BitVec 32 := L.l1
                                                                                                            let s843 : BitVec 32 := s842 + (144#32)
                                                                                                            bind (f9 fuel s841 s843) fun () =>
                                                                                                            let s844 : BitVec 32 := L.l1
                                                                                                            bind (loadI32 .i32Load16_u 316 s844) fun (s845 : BitVec 32) =>
                                                                                                            if s845 != 0#32 then pure (.br 24 L) else
                                                                                                            let s846 : BitVec 32 := L.l1
                                                                                                            bind (storeI32 .i32Store8 197 s846 (1#32)) fun () =>
                                                                                                            let s847 : BitVec 32 := L.l1
                                                                                                            let s848 : BitVec 32 := L.l1
                                                                                                            bind (loadI64 .i64Load32_u 312 s848) fun (s849 : BitVec 64) =>
                                                                                                            bind (storeI64 .i64Store 176 s847 s849) fun () =>
                                                                                                            let s850 : BitVec 32 := L.l1
                                                                                                            let s851 : BitVec 32 := s850 + (320#32)
                                                                                                            let s852 : BitVec 32 := L.l1
                                                                                                            let s853 : BitVec 32 := s852 + (144#32)
                                                                                                            bind (f9 fuel s851 s853) fun () =>
                                                                                                            let s854 : BitVec 32 := L.l1
                                                                                                            bind (loadI32 .i32Load16_u 324 s854) fun (s855 : BitVec 32) =>
                                                                                                            if s855 != 0#32 then pure (.br 24 L) else
                                                                                                            let s856 : BitVec 32 := L.l1
                                                                                                            bind (storeI32 .i32Store8 198 s856 (1#32)) fun () =>
                                                                                                            let s857 : BitVec 32 := L.l1
                                                                                                            let s858 : BitVec 32 := L.l1
                                                                                                            bind (loadI64 .i64Load32_u 320 s858) fun (s859 : BitVec 64) =>
                                                                                                            bind (storeI64 .i64Store 184 s857 s859) fun () =>
                                                                                                            pure (.br 12 L))) fun L =>
                                                                                                        let s860 : BitVec 32 := L.l1
                                                                                                        let s861 : BitVec 32 := s860 + (328#32)
                                                                                                        let s862 : BitVec 32 := L.l1
                                                                                                        let s863 : BitVec 32 := s862 + (144#32)
                                                                                                        bind (f9 fuel s861 s863) fun () =>
                                                                                                        let s864 : BitVec 32 := L.l1
                                                                                                        bind (loadI32 .i32Load16_u 332 s864) fun (s865 : BitVec 32) =>
                                                                                                        if s865 != 0#32 then pure (.br 23 L) else
                                                                                                        let s866 : BitVec 32 := L.l1
                                                                                                        bind (storeI32 .i32Store8 197 s866 (1#32)) fun () =>
                                                                                                        let s867 : BitVec 32 := L.l1
                                                                                                        let s868 : BitVec 32 := L.l1
                                                                                                        bind (loadI64 .i64Load32_u 328 s868) fun (s869 : BitVec 64) =>
                                                                                                        bind (storeI64 .i64Store 176 s867 s869) fun () =>
                                                                                                        pure (.br 11 L))) fun L =>
                                                                                                    let s870 : BitVec 32 := L.l24
                                                                                                    let s871 : BitVec 32 := L.l23
                                                                                                    let s872 : BitVec 32 := bool32 (s870 != s871)
                                                                                                    if s872 != 0#32 then pure (.br 22 L) else
                                                                                                    let s873 : BitVec 32 := L.l25
                                                                                                    let s874 : BitVec 32 := s873 + (1#32)
                                                                                                    let L := L.set_l25 s874
                                                                                                    pure (.br 13 L))) fun L =>
                                                                                                let s875 : BitVec 32 := L.l22
                                                                                                let s876 : BitVec 32 := bool32 ((8#32).ule s875)
                                                                                                if s876 != 0#32 then pure (.br 21 L) else
                                                                                                pure (.fall L))) fun L =>
                                                                                            let s877 : BitVec 32 := L.l1
                                                                                            bind (storeI32 .i32Store8 199 s877 (1#32)) fun () =>
                                                                                            let s878 : BitVec 32 := L.l1
                                                                                            let s879 : BitVec 32 := L.l22
                                                                                            bind (storeI32 .i32Store 192 s878 s879) fun () =>
                                                                                            pure (.br 8 L))) fun L =>
                                                                                        let s880 : BitVec 32 := L.l1
                                                                                        let s881 : BitVec 32 := s880 + (144#32)
                                                                                        bind (f16 fuel s881) fun (s882 : BitVec 32) =>
                                                                                        let s883 : BitVec 32 := s882 &&& (65535#32)
                                                                                        if s883 != 0#32 then pure (.br 19 L) else
                                                                                        pure (.br 7 L))) fun L =>
                                                                                    let s884 : BitVec 32 := L.l23
                                                                                    let s885 : BitVec 32 := bool32 (s884 != (64#32))
                                                                                    if s885 != 0#32 then pure (.br 1 L) else
                                                                                    pure (.fall L))) fun L =>
                                                                                let s886 : BitVec 32 := L.l1
                                                                                let s887 : BitVec 32 := L.l22
                                                                                let s888 : BitVec 32 := s887 + (2#32)
                                                                                bind (storeI32 .i32Store 152 s886 s888) fun () =>
                                                                                pure (.br 1 L))) fun L =>
                                                                            let s889 : BitVec 32 := L.l1
                                                                            let s890 : BitVec 32 := s889 + (360#32)
                                                                            let s891 : BitVec 32 := L.l1
                                                                            let s892 : BitVec 32 := s891 + (144#32)
                                                                            bind (f15 fuel s890 s892 (5#32)) fun () =>
                                                                            let s893 : BitVec 32 := L.l1
                                                                            bind (loadI32 .i32Load16_u 368 s893) fun (s894 : BitVec 32) =>
                                                                            if s894 != 0#32 then pure (.br 16 L) else
                                                                            pure (.fall L))) fun L =>
                                                                        let s895 : BitVec 32 := L.l27
                                                                        let s896 : BitVec 32 := s895 + (1#32)
                                                                        let L := L.set_l27 s896
                                                                        pure (.br 3 L))) fun L =>
                                                                    let s897 : BitVec 32 := L.l1
                                                                    bind (loadI32 .i32Load 152 s897) fun (s898 : BitVec 32) =>
                                                                    let L := L.set_l21 s898
                                                                    let s899 : BitVec 32 := L.l1
                                                                    bind (loadI32 .i32Load 148 s899) fun (s900 : BitVec 32) =>
                                                                    let s901 : BitVec 32 := bool32 (s900.ule s898)
                                                                    if s901 != 0#32 then pure (.br 14 L) else
                                                                    let s902 : BitVec 32 := L.l21
                                                                    let s903 : BitVec 32 := s902 + (1#32)
                                                                    let L := L.set_l21 s903
                                                                    pure (.fall L))) fun L =>
                                                                let s904 : BitVec 32 := L.l1
                                                                let s905 : BitVec 32 := L.l21
                                                                bind (storeI32 .i32Store 152 s904 s905) fun () =>
                                                                pure (.fall L))) fun L =>
                                                            let s906 : BitVec 32 := L.l1
                                                            bind (storeI32 .i32Store8 199 s906 (1#32)) fun () =>
                                                            let s907 : BitVec 32 := L.l1
                                                            let s908 : BitVec 32 := L.l22
                                                            bind (storeI32 .i32Store 192 s907 s908) fun () =>
                                                            pure (.fall L))) fun L =>
                                                        let s909 : BitVec 32 := L.l1
                                                        let s910 : BitVec 32 := s909 + (136#32)
                                                        let s911 : BitVec 32 := L.l1
                                                        let s912 : BitVec 32 := s911 + (176#32)
                                                        bind (f17 fuel s910 s912) fun (s913 : BitVec 32) =>
                                                        let s914 : BitVec 32 := s913 &&& (65535#32)
                                                        if s914 != 0#32 then pure (.br 11 L) else
                                                        pure (.br 1 L))) fun L =>
                                                    let s915 : BitVec 32 := L.l1
                                                    let s916 : BitVec 32 := s915 + (220#32)
                                                    let s917 : BitVec 32 := L.l1
                                                    let s918 : BitVec 32 := s917 + (144#32)
                                                    bind (f9 fuel s916 s918) fun () =>
                                                    let s919 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load16_u 224 s919) fun (s920 : BitVec 32) =>
                                                    if s920 != 0#32 then pure (.br 10 L) else
                                                    pure (.br 0 L)) fun L =>
                                                pure (.fall L)) fun L =>
                                            pure (.fall L))) fun L =>
                                        let s921 : BitVec 32 := L.l1
                                        bind (loadI32 .i32Load 112 s921) fun (s922 : BitVec 32) =>
                                        let s923 : BitVec 32 := L.l1
                                        bind (loadI32 .i32Load 116 s923) fun (s924 : BitVec 32) =>
                                        let s925 : BitVec 32 := bool32 (s922 != s924)
                                        if s925 != 0#32 then pure (.br 7 L) else
                                        let L := L.set_l15 (1#32)
                                        pure (.br 5 L))) fun L =>
                                    let s926 : BitVec 32 := L.l1
                                    bind (storeI32 .i32Store 184 s926 (0#32)) fun () =>
                                    let s927 : BitVec 32 := L.l1
                                    let s928 : BitVec 32 := L.l23
                                    bind (storeI32 .i32Store 180 s927 s928) fun () =>
                                    let s929 : BitVec 32 := L.l1
                                    let s930 : BitVec 32 := L.l24
                                    bind (storeI32 .i32Store 176 s929 s930) fun () =>
                                    let s931 : BitVec 32 := L.l1
                                    let s932 : BitVec 32 := s931 + (256#32)
                                    let s933 : BitVec 32 := L.l1
                                    let s934 : BitVec 32 := s933 + (176#32)
                                    bind (f9 fuel s932 s934) fun () =>
                                    let s935 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load16_u 260 s935) fun (s936 : BitVec 32) =>
                                    if s936 != 0#32 then pure (.br 6 L) else
                                    let s937 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 256 s937) fun (s938 : BitVec 32) =>
                                    let L := L.set_l24 s938
                                    seq (loop fuel L fun L =>
                                        seq (block (
                                            seq (block (
                                                let s939 : BitVec 32 := L.l24
                                                let s940 : BitVec 32 := bool32 (s939 == 0#32)
                                                if s940 != 0#32 then pure (.br 0 L) else
                                                let s941 : BitVec 32 := L.l1
                                                let s942 : BitVec 32 := s941 + (272#32)
                                                let s943 : BitVec 32 := L.l1
                                                let s944 : BitVec 32 := s943 + (176#32)
                                                bind (f9 fuel s942 s944) fun () =>
                                                let s945 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load16_u 276 s945) fun (s946 : BitVec 32) =>
                                                if s946 != 0#32 then pure (.br 9 L) else
                                                let s947 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 180 s947) fun (s948 : BitVec 32) =>
                                                let L := L.set_l26 s948
                                                let s949 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 184 s949) fun (s950 : BitVec 32) =>
                                                let L := L.set_l21 s950
                                                let s951 : BitVec 32 := s948 - s950
                                                let s952 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 272 s952) fun (s953 : BitVec 32) =>
                                                let L := L.set_l22 s953
                                                let s954 : BitVec 32 := bool32 (s951.ult s953)
                                                if s954 != 0#32 then pure (.br 9 L) else
                                                let s955 : BitVec 32 := L.l21
                                                let s956 : BitVec 32 := L.l22
                                                let s957 : BitVec 32 := s955 + s956
                                                let L := L.set_l23 s957
                                                let s958 : BitVec 32 := L.l26
                                                let s959 : BitVec 32 := bool32 (s958.ule s957)
                                                if s959 != 0#32 then pure (.br 9 L) else
                                                let s960 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 176 s960) fun (s961 : BitVec 32) =>
                                                let L := L.set_l26 s961
                                                let s962 : BitVec 32 := L.l1
                                                let s963 : BitVec 32 := L.l23
                                                let s964 : BitVec 32 := s963 + (1#32)
                                                bind (storeI32 .i32Store 184 s962 s964) fun () =>
                                                let s965 : BitVec 32 := L.l26
                                                let s966 : BitVec 32 := L.l23
                                                let s967 : BitVec 32 := s965 + s966
                                                bind (loadI32 .i32Load8_u 0 s967) fun (s968 : BitVec 32) =>
                                                let L := L.set_l25 s968
                                                let s969 : BitVec 32 := L.l1
                                                let s970 : BitVec 32 := s969 + (360#32)
                                                let s971 : BitVec 32 := L.l1
                                                let s972 : BitVec 32 := s971 + (176#32)
                                                bind (f9 fuel s970 s972) fun () =>
                                                let s973 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load16_u 364 s973) fun (s974 : BitVec 32) =>
                                                if s974 != 0#32 then pure (.br 9 L) else
                                                let s975 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 360 s975) fun (s976 : BitVec 32) =>
                                                let L := L.set_l27 s976
                                                let s977 : BitVec 32 := L.l1
                                                let s978 : BitVec 32 := s977 + (24#32)
                                                let L := L.set_l23 s978
                                                seq (block (
                                                    let s979 : BitVec 32 := L.l26
                                                    let s980 : BitVec 32 := L.l21
                                                    let s981 : BitVec 32 := s979 + s980
                                                    let L := L.set_l21 s981
                                                    let s982 : BitVec 32 := L.l22
                                                    bind (f19 fuel s981 s982 (1048610#32) (22#32)) fun (s983 : BitVec 32) =>
                                                    let s984 : BitVec 32 := s983 &&& (1#32)
                                                    if s984 != 0#32 then pure (.br 0 L) else
                                                    let s985 : BitVec 32 := L.l3
                                                    let L := L.set_l23 s985
                                                    let s986 : BitVec 32 := L.l21
                                                    let s987 : BitVec 32 := L.l22
                                                    bind (f19 fuel s986 s987 (1048739#32) (23#32)) fun (s988 : BitVec 32) =>
                                                    let s989 : BitVec 32 := s988 &&& (1#32)
                                                    if s989 != 0#32 then pure (.br 0 L) else
                                                    let s990 : BitVec 32 := L.l4
                                                    let L := L.set_l23 s990
                                                    let s991 : BitVec 32 := L.l21
                                                    let s992 : BitVec 32 := L.l22
                                                    bind (f19 fuel s991 s992 (1048586#32) (23#32)) fun (s993 : BitVec 32) =>
                                                    let s994 : BitVec 32 := s993 &&& (1#32)
                                                    if s994 != 0#32 then pure (.br 0 L) else
                                                    let s995 : BitVec 32 := L.l5
                                                    let L := L.set_l23 s995
                                                    let s996 : BitVec 32 := L.l21
                                                    let s997 : BitVec 32 := L.l22
                                                    bind (f19 fuel s996 s997 (1048714#32) (24#32)) fun (s998 : BitVec 32) =>
                                                    let s999 : BitVec 32 := s998 &&& (1#32)
                                                    let s1000 : BitVec 32 := bool32 (s999 == 0#32)
                                                    if s1000 != 0#32 then pure (.br 2 L) else
                                                    pure (.fall L))) fun L =>
                                                seq (block (
                                                    let s1001 : BitVec 32 := L.l25
                                                    let s1002 : BitVec 32 := s1001 &&& (255#32)
                                                    if s1002 != 0#32 then pure (.br 0 L) else
                                                    let s1003 : BitVec 32 := L.l23
                                                    let s1004 : BitVec 32 := L.l27
                                                    bind (storeI32 .i32Store 0 s1003 s1004) fun () =>
                                                    let s1005 : BitVec 32 := L.l23
                                                    bind (storeI32 .i32Store8 4 s1005 (1#32)) fun () =>
                                                    pure (.br 2 L))) fun L =>
                                                let s1006 : BitVec 32 := L.l23
                                                let s1007 : BitVec 64 := L.l13
                                                bind (storeI64 .i64Store 0 s1006 s1007) fun () =>
                                                pure (.br 1 L))) fun L =>
                                            let s1008 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load 180 s1008) fun (s1009 : BitVec 32) =>
                                            let s1010 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load 184 s1010) fun (s1011 : BitVec 32) =>
                                            let s1012 : BitVec 32 := bool32 (s1009 == s1011)
                                            if s1012 != 0#32 then pure (.br 6 L) else
                                            pure (.br 8 L))) fun L =>
                                        let s1013 : BitVec 32 := L.l1
                                        let s1014 : BitVec 32 := s1013 + (60#32)
                                        let L := L.set_l23 s1014
                                        seq (block (
                                            seq (block (
                                                let s1015 : BitVec 32 := L.l21
                                                let s1016 : BitVec 32 := L.l22
                                                bind (f19 fuel s1015 s1016 (1048576#32) (9#32)) fun (s1017 : BitVec 32) =>
                                                let s1018 : BitVec 32 := s1017 &&& (1#32)
                                                if s1018 != 0#32 then pure (.br 0 L) else
                                                let s1019 : BitVec 32 := L.l9
                                                let L := L.set_l23 s1019
                                                let s1020 : BitVec 32 := L.l21
                                                let s1021 : BitVec 32 := L.l22
                                                bind (f19 fuel s1020 s1021 (1048682#32) (14#32)) fun (s1022 : BitVec 32) =>
                                                let s1023 : BitVec 32 := s1022 &&& (1#32)
                                                if s1023 != 0#32 then pure (.br 0 L) else
                                                let s1024 : BitVec 32 := L.l10
                                                let L := L.set_l23 s1024
                                                let s1025 : BitVec 32 := L.l21
                                                let s1026 : BitVec 32 := L.l22
                                                bind (f19 fuel s1025 s1026 (1048650#32) (15#32)) fun (s1027 : BitVec 32) =>
                                                let s1028 : BitVec 32 := s1027 &&& (1#32)
                                                if s1028 != 0#32 then pure (.br 0 L) else
                                                let s1029 : BitVec 32 := L.l11
                                                let L := L.set_l23 s1029
                                                let s1030 : BitVec 32 := L.l21
                                                let s1031 : BitVec 32 := L.l22
                                                bind (f19 fuel s1030 s1031 (1048666#32) (15#32)) fun (s1032 : BitVec 32) =>
                                                let s1033 : BitVec 32 := s1032 &&& (1#32)
                                                if s1033 != 0#32 then pure (.br 0 L) else
                                                let s1034 : BitVec 32 := L.l12
                                                let L := L.set_l23 s1034
                                                let s1035 : BitVec 32 := L.l21
                                                let s1036 : BitVec 32 := L.l22
                                                bind (f19 fuel s1035 s1036 (1048633#32) (16#32)) fun (s1037 : BitVec 32) =>
                                                let s1038 : BitVec 32 := s1037 &&& (1#32)
                                                let s1039 : BitVec 32 := bool32 (s1038 == 0#32)
                                                if s1039 != 0#32 then pure (.br 1 L) else
                                                pure (.fall L))) fun L =>
                                            seq (block (
                                                let s1040 : BitVec 32 := L.l25
                                                let s1041 : BitVec 32 := s1040 &&& (255#32)
                                                if s1041 != 0#32 then pure (.br 0 L) else
                                                let s1042 : BitVec 32 := L.l23
                                                let s1043 : BitVec 32 := L.l27
                                                bind (storeI32 .i32Store 0 s1042 s1043) fun () =>
                                                let s1044 : BitVec 32 := L.l23
                                                bind (storeI32 .i32Store8 4 s1044 (1#32)) fun () =>
                                                pure (.br 1 L))) fun L =>
                                            let s1045 : BitVec 32 := L.l23
                                            let s1046 : BitVec 64 := L.l13
                                            bind (storeI64 .i64Store 0 s1045 s1046) fun () =>
                                            pure (.fall L))) fun L =>
                                        let s1047 : BitVec 32 := L.l24
                                        let s1048 : BitVec 32 := s1047 + (4294967295#32)
                                        let L := L.set_l24 s1048
                                        pure (.br 0 L)) fun L =>
                                    pure (.fall L))) fun L =>
                                let s1049 : BitVec 32 := L.l1
                                bind (storeI32 .i32Store 280 s1049 (0#32)) fun () =>
                                let s1050 : BitVec 32 := L.l1
                                let s1051 : BitVec 32 := L.l23
                                bind (storeI32 .i32Store 276 s1050 s1051) fun () =>
                                let s1052 : BitVec 32 := L.l1
                                let s1053 : BitVec 32 := L.l24
                                bind (storeI32 .i32Store 272 s1052 s1053) fun () =>
                                let s1054 : BitVec 32 := L.l1
                                let s1055 : BitVec 32 := s1054 + (352#32)
                                let s1056 : BitVec 32 := L.l1
                                let s1057 : BitVec 32 := s1056 + (272#32)
                                bind (f9 fuel s1055 s1057) fun () =>
                                let s1058 : BitVec 32 := L.l1
                                bind (loadI32 .i32Load16_u 356 s1058) fun (s1059 : BitVec 32) =>
                                if s1059 != 0#32 then pure (.br 5 L) else
                                let s1060 : BitVec 32 := L.l1
                                bind (loadI32 .i32Load 352 s1060) fun (s1061 : BitVec 32) =>
                                let L := L.set_l17 s1061
                                let s1062 : BitVec 32 := bool32 ((8192#32).ult s1061)
                                if s1062 != 0#32 then pure (.br 5 L) else
                                let L := L.set_l23 (0#32)
                                let L := L.set_l26 (9634068#32)
                                seq (loop fuel L fun L =>
                                    seq (block (
                                        seq (block (
                                            seq (block (
                                                let s1063 : BitVec 32 := L.l17
                                                let s1064 : BitVec 32 := L.l23
                                                let s1065 : BitVec 32 := bool32 (s1063 == s1064)
                                                if s1065 != 0#32 then pure (.br 0 L) else
                                                let s1066 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 280 s1066) fun (s1067 : BitVec 32) =>
                                                let L := L.set_l22 s1067
                                                let s1068 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 276 s1068) fun (s1069 : BitVec 32) =>
                                                let L := L.set_l21 s1069
                                                let s1070 : BitVec 32 := bool32 (s1069.ule s1067)
                                                if s1070 != 0#32 then pure (.br 9 L) else
                                                let s1071 : BitVec 32 := L.l22
                                                let s1072 : BitVec 32 := s1071 + (1#32)
                                                let L := L.set_l25 s1072
                                                let s1073 : BitVec 32 := L.l21
                                                let s1074 : BitVec 32 := bool32 (s1073.ule s1072)
                                                if s1074 != 0#32 then pure (.br 9 L) else
                                                let s1075 : BitVec 32 := L.l22
                                                let s1076 : BitVec 32 := s1075 + (2#32)
                                                let L := L.set_l27 s1076
                                                let s1077 : BitVec 32 := L.l21
                                                let s1078 : BitVec 32 := bool32 (s1077.ule s1076)
                                                if s1078 != 0#32 then pure (.br 9 L) else
                                                let s1079 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 272 s1079) fun (s1080 : BitVec 32) =>
                                                let L := L.set_l24 s1080
                                                let s1081 : BitVec 32 := L.l22
                                                let s1082 : BitVec 32 := s1080 + s1081
                                                bind (loadI32 .i32Load8_u 0 s1082) fun (s1083 : BitVec 32) =>
                                                let L := L.set_l28 s1083
                                                let s1084 : BitVec 32 := L.l24
                                                let s1085 : BitVec 32 := L.l25
                                                let s1086 : BitVec 32 := s1084 + s1085
                                                bind (loadI32 .i32Load8_u 0 s1086) fun (s1087 : BitVec 32) =>
                                                let L := L.set_l25 s1087
                                                let s1088 : BitVec 32 := L.l1
                                                let s1089 : BitVec 32 := L.l8
                                                bind (storeI32 .i32Store8 344 s1088 s1089) fun () =>
                                                let s1090 : BitVec 32 := L.l1
                                                let s1091 : BitVec 32 := L.l22
                                                let s1092 : BitVec 32 := s1091 + (3#32)
                                                let L := L.set_l30 s1092
                                                bind (storeI32 .i32Store 280 s1090 s1092) fun () =>
                                                seq (block (
                                                    seq (block (
                                                        seq (block (
                                                            seq (block (
                                                                seq (block (
                                                                    seq (block (
                                                                        seq (block (
                                                                            seq (block (
                                                                                let s1093 : BitVec 32 := L.l24
                                                                                let s1094 : BitVec 32 := L.l27
                                                                                let s1095 : BitVec 32 := s1093 + s1094
                                                                                bind (loadI32 .i32Load8_u 0 s1095) fun (s1096 : BitVec 32) =>
                                                                                let L := L.set_l24 s1096
                                                                                let s1097 : BitVec 32 := s1096 + (4294967231#32)
                                                                                match s1097.toNat with
                                                                                | 0 => pure (.br 6 L)
                                                                                | 1 => pure (.br 1 L)
                                                                                | 2 => pure (.br 2 L)
                                                                                | 3 => pure (.br 3 L)
                                                                                | _ => pure (.br 0 L))) fun L =>
                                                                            seq (block (
                                                                                let s1098 : BitVec 32 := L.l24
                                                                                let s1099 : BitVec 32 := s1098 + (4294967088#32)
                                                                                match s1099.toNat with
                                                                                | 0 => pure (.br 4 L)
                                                                                | 1 => pure (.br 17 L)
                                                                                | 2 => pure (.br 5 L)
                                                                                | _ => pure (.br 0 L))) fun L =>
                                                                            let s1100 : BitVec 32 := L.l24
                                                                            let s1101 : BitVec 32 := bool32 (s1100 == (35#32))
                                                                            if s1101 != 0#32 then pure (.br 6 L) else
                                                                            let s1102 : BitVec 32 := L.l24
                                                                            let s1103 : BitVec 32 := bool32 (s1102 != (253#32))
                                                                            if s1103 != 0#32 then pure (.br 16 L) else
                                                                            let s1104 : BitVec 32 := L.l1
                                                                            let s1105 : BitVec 32 := s1104 + (256#32)
                                                                            let s1106 : BitVec 32 := L.l1
                                                                            let s1107 : BitVec 32 := s1106 + (272#32)
                                                                            bind (f9 fuel s1105 s1107) fun () =>
                                                                            let s1108 : BitVec 32 := L.l1
                                                                            bind (loadI32 .i32Load16_u 260 s1108) fun (s1109 : BitVec 32) =>
                                                                            if s1109 != 0#32 then pure (.br 16 L) else
                                                                            let s1110 : BitVec 32 := L.l1
                                                                            bind (loadI32 .i32Load 256 s1110) fun (s1111 : BitVec 32) =>
                                                                            let s1112 : BitVec 32 := bool32 (s1111 != (12#32))
                                                                            if s1112 != 0#32 then pure (.br 16 L) else
                                                                            let s1113 : BitVec 32 := L.l1
                                                                            bind (loadI32 .i32Load 276 s1113) fun (s1114 : BitVec 32) =>
                                                                            let s1115 : BitVec 32 := L.l1
                                                                            bind (loadI32 .i32Load 280 s1115) fun (s1116 : BitVec 32) =>
                                                                            let L := L.set_l22 s1116
                                                                            let s1117 : BitVec 32 := s1114 - s1116
                                                                            let s1118 : BitVec 32 := bool32 (s1117.ult (16#32))
                                                                            if s1118 != 0#32 then pure (.br 16 L) else
                                                                            let s1119 : BitVec 32 := L.l1
                                                                            let s1120 : BitVec 32 := L.l22
                                                                            let s1121 : BitVec 32 := s1120 + (16#32)
                                                                            bind (storeI32 .i32Store 280 s1119 s1121) fun () =>
                                                                            pure (.br 8 L))) fun L =>
                                                                        let s1122 : BitVec 32 := L.l1
                                                                        let s1123 : BitVec 32 := s1122 + (360#32)
                                                                        let s1124 : BitVec 32 := L.l1
                                                                        let s1125 : BitVec 32 := s1124 + (272#32)
                                                                        bind (f15 fuel s1123 s1125 (10#32)) fun () =>
                                                                        let s1126 : BitVec 32 := L.l1
                                                                        bind (loadI32 .i32Load16_u 368 s1126) fun (s1127 : BitVec 32) =>
                                                                        if s1127 != 0#32 then pure (.br 15 L) else
                                                                        pure (.br 7 L))) fun L =>
                                                                    let s1128 : BitVec 32 := L.l21
                                                                    let s1129 : BitVec 32 := L.l30
                                                                    let s1130 : BitVec 32 := s1128 - s1129
                                                                    let s1131 : BitVec 32 := bool32 (s1130.ult (4#32))
                                                                    if s1131 != 0#32 then pure (.br 14 L) else
                                                                    let s1132 : BitVec 32 := L.l1
                                                                    let s1133 : BitVec 32 := L.l22
                                                                    let s1134 : BitVec 32 := s1133 + (7#32)
                                                                    bind (storeI32 .i32Store 280 s1132 s1134) fun () =>
                                                                    pure (.br 6 L))) fun L =>
                                                                let s1135 : BitVec 32 := L.l21
                                                                let s1136 : BitVec 32 := L.l30
                                                                let s1137 : BitVec 32 := s1135 - s1136
                                                                let s1138 : BitVec 32 := bool32 (s1137.ult (8#32))
                                                                if s1138 != 0#32 then pure (.br 13 L) else
                                                                let s1139 : BitVec 32 := L.l1
                                                                let s1140 : BitVec 32 := L.l22
                                                                let s1141 : BitVec 32 := s1140 + (11#32)
                                                                bind (storeI32 .i32Store 280 s1139 s1141) fun () =>
                                                                pure (.br 5 L))) fun L =>
                                                            let s1142 : BitVec 32 := L.l1
                                                            let s1143 : BitVec 32 := s1142 + (176#32)
                                                            let s1144 : BitVec 32 := L.l1
                                                            let s1145 : BitVec 32 := s1144 + (272#32)
                                                            bind (f15 fuel s1143 s1145 (5#32)) fun () =>
                                                            let s1146 : BitVec 32 := L.l1
                                                            bind (loadI32 .i32Load16_u 184 s1146) fun (s1147 : BitVec 32) =>
                                                            if s1147 != 0#32 then pure (.br 12 L) else
                                                            pure (.br 4 L))) fun L =>
                                                        let s1148 : BitVec 32 := L.l1
                                                        let s1149 : BitVec 32 := s1148 + (144#32)
                                                        let s1150 : BitVec 32 := L.l1
                                                        let s1151 : BitVec 32 := s1150 + (272#32)
                                                        bind (f9 fuel s1149 s1151) fun () =>
                                                        let s1152 : BitVec 32 := L.l1
                                                        bind (loadI32 .i32Load16_u 148 s1152) fun (s1153 : BitVec 32) =>
                                                        if s1153 != 0#32 then pure (.br 11 L) else
                                                        pure (.br 3 L))) fun L =>
                                                    let s1154 : BitVec 32 := L.l1
                                                    let s1155 : BitVec 32 := s1154 + (376#32)
                                                    let s1156 : BitVec 32 := L.l1
                                                    let s1157 : BitVec 32 := s1156 + (272#32)
                                                    bind (f18 fuel s1155 s1157) fun () =>
                                                    let s1158 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load16_u 380 s1158) fun (s1159 : BitVec 32) =>
                                                    if s1159 != 0#32 then pure (.br 10 L) else
                                                    let s1160 : BitVec 32 := L.l1
                                                    bind (storeI32 .i32Store8 344 s1160 (1#32)) fun () =>
                                                    let L := L.set_l29 (0#64)
                                                    let s1161 : BitVec 32 := L.l1
                                                    bind (loadI32 .i32Load 376 s1161) fun (s1162 : BitVec 32) =>
                                                    let L := L.set_l21 s1162
                                                    pure (.br 3 L))) fun L =>
                                                let s1163 : BitVec 32 := L.l1
                                                let s1164 : BitVec 32 := s1163 + (108#32)
                                                let s1165 : BitVec 32 := L.l1
                                                let s1166 : BitVec 32 := s1165 + (272#32)
                                                bind (f9 fuel s1164 s1166) fun () =>
                                                let s1167 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load16_u 112 s1167) fun (s1168 : BitVec 32) =>
                                                if s1168 != 0#32 then pure (.br 9 L) else
                                                let L := L.set_l21 (0#32)
                                                let L := L.set_l29 (0#64)
                                                let s1169 : BitVec 32 := L.l1
                                                bind (loadI32 .i32Load 108 s1169) fun (s1170 : BitVec 32) =>
                                                let L := L.set_l22 s1170
                                                let s1171 : BitVec 32 := L.l23
                                                let s1172 : BitVec 32 := bool32 (s1171.ule s1170)
                                                if s1172 != 0#32 then pure (.br 2 L) else
                                                let s1173 : BitVec 32 := L.l22
                                                let s1174 : BitVec 32 := s1173 <<< ((3#32).toNat % 32)
                                                let L := L.set_l22 s1174
                                                let s1175 : BitVec 32 := s1174 + (9634072#32)
                                                bind (loadI32 .i32Load8_u 0 s1175) fun (s1176 : BitVec 32) =>
                                                let s1177 : BitVec 32 := bool32 (s1176 == 0#32)
                                                if s1177 != 0#32 then pure (.br 2 L) else
                                                let s1178 : BitVec 32 := L.l1
                                                let s1179 : BitVec 32 := L.l22
                                                let s1180 : BitVec 32 := s1179 + (9634068#32)
                                                let L := L.set_l22 s1180
                                                bind (loadI32 .i32Load8_u 4 s1180) fun (s1181 : BitVec 32) =>
                                                bind (storeI32 .i32Store8 344 s1178 s1181) fun () =>
                                                let s1182 : BitVec 32 := L.l22
                                                let s1183 : BitVec 32 := s1182 + (7#32)
                                                bind (loadI64 .i64Load8_u 0 s1183) fun (s1184 : BitVec 64) =>
                                                let s1185 : BitVec 64 := s1184 <<< ((56#64).toNat % 64)
                                                let s1186 : BitVec 32 := L.l22
                                                bind (loadI64 .i64Load16_u 5 s1186) fun (s1187 : BitVec 64) =>
                                                let s1188 : BitVec 64 := s1187 <<< ((40#64).toNat % 64)
                                                let s1189 : BitVec 64 := s1185 ||| s1188
                                                let L := L.set_l29 s1189
                                                let s1190 : BitVec 32 := L.l22
                                                bind (loadI32 .i32Load 0 s1190) fun (s1191 : BitVec 32) =>
                                                let L := L.set_l21 s1191
                                                pure (.br 2 L))) fun L =>
                                            let s1192 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load 276 s1192) fun (s1193 : BitVec 32) =>
                                            let s1194 : BitVec 32 := L.l1
                                            bind (loadI32 .i32Load 280 s1194) fun (s1195 : BitVec 32) =>
                                            let s1196 : BitVec 32 := bool32 (s1193 == s1195)
                                            if s1196 != 0#32 then pure (.br 6 L) else
                                            pure (.br 8 L))) fun L =>
                                        let L := L.set_l21 (0#32)
                                        let L := L.set_l29 (0#64)
                                        pure (.fall L))) fun L =>
                                    let s1197 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 280 s1197) fun (s1198 : BitVec 32) =>
                                    let L := L.set_l22 s1198
                                    let s1199 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 276 s1199) fun (s1200 : BitVec 32) =>
                                    let s1201 : BitVec 32 := bool32 (s1200.ule s1198)
                                    if s1201 != 0#32 then pure (.br 6 L) else
                                    let s1202 : BitVec 32 := L.l1
                                    let s1203 : BitVec 32 := L.l22
                                    let s1204 : BitVec 32 := s1203 + (1#32)
                                    bind (storeI32 .i32Store 280 s1202 s1204) fun () =>
                                    let s1205 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 272 s1205) fun (s1206 : BitVec 32) =>
                                    let s1207 : BitVec 32 := L.l22
                                    let s1208 : BitVec 32 := s1206 + s1207
                                    bind (loadI32 .i32Load8_u 0 s1208) fun (s1209 : BitVec 32) =>
                                    let s1210 : BitVec 32 := bool32 (s1209 != (11#32))
                                    if s1210 != 0#32 then pure (.br 6 L) else
                                    let s1211 : BitVec 32 := L.l26
                                    let s1212 : BitVec 64 := L.l7
                                    let s1213 : BitVec 32 := L.l1
                                    bind (loadI64 .i64Load8_u 344 s1213) fun (s1214 : BitVec 64) =>
                                    let s1215 : BitVec 64 := s1214 <<< ((32#64).toNat % 64)
                                    let s1216 : BitVec 64 := L.l29
                                    let s1217 : BitVec 64 := s1215 ||| s1216
                                    let s1218 : BitVec 32 := L.l21
                                    let s1219 : BitVec 64 := s1218.zeroExtend 64
                                    let s1220 : BitVec 64 := s1217 ||| s1219
                                    let s1221 : BitVec 32 := L.l25
                                    let s1222 : BitVec 32 := s1221 &&& (255#32)
                                    let s1223 : BitVec 64 := if s1222 != 0#32 then s1212 else s1220
                                    let s1224 : BitVec 64 := L.l7
                                    let s1225 : BitVec 32 := L.l28
                                    let s1226 : BitVec 32 := s1225 &&& (255#32)
                                    let s1227 : BitVec 32 := bool32 (s1226 == (127#32))
                                    let s1228 : BitVec 64 := if s1227 != 0#32 then s1223 else s1224
                                    bind (storeI64 .i64Store 0 s1211 s1228) fun () =>
                                    let s1229 : BitVec 32 := L.l26
                                    let s1230 : BitVec 32 := s1229 + (8#32)
                                    let L := L.set_l26 s1230
                                    let s1231 : BitVec 32 := L.l23
                                    let s1232 : BitVec 32 := s1231 + (1#32)
                                    let L := L.set_l23 s1232
                                    pure (.br 0 L)) fun L =>
                                pure (.fall L))) fun L =>
                            let s1233 : BitVec 32 := L.l1
                            bind (storeI32 .i32Store 280 s1233 (0#32)) fun () =>
                            let s1234 : BitVec 32 := L.l1
                            let s1235 : BitVec 32 := L.l23
                            bind (storeI32 .i32Store 276 s1234 s1235) fun () =>
                            let s1236 : BitVec 32 := L.l1
                            let s1237 : BitVec 32 := L.l24
                            bind (storeI32 .i32Store 272 s1236 s1237) fun () =>
                            let s1238 : BitVec 32 := L.l1
                            let s1239 : BitVec 32 := s1238 + (108#32)
                            let s1240 : BitVec 32 := L.l1
                            let s1241 : BitVec 32 := s1240 + (272#32)
                            bind (f9 fuel s1239 s1241) fun () =>
                            let s1242 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load16_u 112 s1242) fun (s1243 : BitVec 32) =>
                            if s1243 != 0#32 then pure (.br 4 L) else
                            let s1244 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load 108 s1244) fun (s1245 : BitVec 32) =>
                            let L := L.set_l26 s1245
                            let s1246 : BitVec 32 := bool32 ((1#32).ult s1245)
                            if s1246 != 0#32 then pure (.br 4 L) else
                            let L := L.set_l22 (0#32)
                            seq (block (
                                seq (loop fuel L fun L =>
                                    let s1247 : BitVec 32 := L.l22
                                    let s1248 : BitVec 32 := L.l26
                                    let s1249 : BitVec 32 := bool32 (s1248.ule s1247)
                                    if s1249 != 0#32 then pure (.br 1 L) else
                                    let s1250 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 280 s1250) fun (s1251 : BitVec 32) =>
                                    let L := L.set_l22 s1251
                                    let s1252 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 276 s1252) fun (s1253 : BitVec 32) =>
                                    let s1254 : BitVec 32 := bool32 (s1253.ule s1251)
                                    if s1254 != 0#32 then pure (.br 6 L) else
                                    let s1255 : BitVec 32 := L.l1
                                    let s1256 : BitVec 32 := L.l22
                                    let s1257 : BitVec 32 := s1256 + (1#32)
                                    bind (storeI32 .i32Store 280 s1255 s1257) fun () =>
                                    let s1258 : BitVec 32 := L.l1
                                    let s1259 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load 272 s1259) fun (s1260 : BitVec 32) =>
                                    let s1261 : BitVec 32 := L.l22
                                    let s1262 : BitVec 32 := s1260 + s1261
                                    bind (loadI32 .i32Load8_u 0 s1262) fun (s1263 : BitVec 32) =>
                                    let L := L.set_l22 s1263
                                    let s1264 : BitVec 32 := s1263 &&& (1#32)
                                    let L := L.set_l23 s1264
                                    bind (storeI32 .i32Store8 344 s1258 s1264) fun () =>
                                    let s1265 : BitVec 32 := L.l1
                                    let s1266 : BitVec 32 := L.l22
                                    let s1267 : BitVec 32 := s1266 >>> ((2#32).toNat % 32)
                                    let s1268 : BitVec 32 := s1267 &&& (1#32)
                                    let L := L.set_l21 s1268
                                    bind (storeI32 .i32Store8 376 s1265 s1268) fun () =>
                                    let s1269 : BitVec 32 := L.l1
                                    let s1270 : BitVec 32 := L.l22
                                    let s1271 : BitVec 32 := s1270 >>> ((1#32).toNat % 32)
                                    let s1272 : BitVec 32 := s1271 &&& (1#32)
                                    let L := L.set_l24 s1272
                                    bind (storeI32 .i32Store8 352 s1269 s1272) fun () =>
                                    seq (block (
                                        let s1273 : BitVec 32 := L.l21
                                        let s1274 : BitVec 32 := bool32 (s1273 == 0#32)
                                        if s1274 != 0#32 then pure (.br 0 L) else
                                        let s1275 : BitVec 32 := L.l1
                                        let s1276 : BitVec 32 := s1275 + (360#32)
                                        let s1277 : BitVec 32 := L.l1
                                        let s1278 : BitVec 32 := s1277 + (272#32)
                                        bind (f20 fuel s1276 s1278) fun () =>
                                        let s1279 : BitVec 32 := L.l1
                                        bind (loadI32 .i32Load16_u 368 s1279) fun (s1280 : BitVec 32) =>
                                        if s1280 != 0#32 then pure (.br 7 L) else
                                        let s1281 : BitVec 32 := L.l23
                                        let s1282 : BitVec 32 := bool32 (s1281 == 0#32)
                                        if s1282 != 0#32 then pure (.br 7 L) else
                                        let s1283 : BitVec 32 := L.l1
                                        let s1284 : BitVec 32 := s1283 + (176#32)
                                        let s1285 : BitVec 32 := L.l1
                                        let s1286 : BitVec 32 := s1285 + (272#32)
                                        bind (f20 fuel s1284 s1286) fun () =>
                                        pure (.br 7 L))) fun L =>
                                    let s1287 : BitVec 32 := L.l1
                                    let s1288 : BitVec 32 := s1287 + (144#32)
                                    let s1289 : BitVec 32 := L.l1
                                    let s1290 : BitVec 32 := s1289 + (272#32)
                                    bind (f9 fuel s1288 s1290) fun () =>
                                    let s1291 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load16_u 148 s1291) fun (s1292 : BitVec 32) =>
                                    if s1292 != 0#32 then pure (.br 6 L) else
                                    let s1293 : BitVec 32 := L.l23
                                    let s1294 : BitVec 32 := bool32 (s1293 == 0#32)
                                    if s1294 != 0#32 then pure (.br 6 L) else
                                    let s1295 : BitVec 32 := L.l1
                                    bind (loadI64 .i64Load32_u 144 s1295) fun (s1296 : BitVec 64) =>
                                    let L := L.set_l29 s1296
                                    let s1297 : BitVec 32 := L.l1
                                    let s1298 : BitVec 32 := s1297 + (256#32)
                                    let s1299 : BitVec 32 := L.l1
                                    let s1300 : BitVec 32 := s1299 + (272#32)
                                    bind (f9 fuel s1298 s1300) fun () =>
                                    let s1301 : BitVec 32 := L.l1
                                    bind (loadI32 .i32Load16_u 260 s1301) fun (s1302 : BitVec 32) =>
                                    if s1302 != 0#32 then pure (.br 6 L) else
                                    let s1303 : BitVec 64 := L.l29
                                    let s1304 : BitVec 64 := s1303 <<< ((16#64).toNat % 64)
                                    let L := L.set_l29 s1304
                                    let L := L.set_l22 (1#32)
                                    let s1305 : BitVec 32 := L.l24
                                    if s1305 != 0#32 then pure (.br 6 L) else
                                    pure (.br 0 L)) fun L =>
                                pure (.fall L))) fun L =>
                            let s1306 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load 276 s1306) fun (s1307 : BitVec 32) =>
                            let s1308 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load 280 s1308) fun (s1309 : BitVec 32) =>
                            let s1310 : BitVec 32 := bool32 (s1307 != s1309)
                            if s1310 != 0#32 then pure (.br 4 L) else
                            let s1311 : BitVec 32 := L.l22
                            let s1312 : BitVec 32 := L.l20
                            let s1313 : BitVec 32 := s1311 &&& s1312
                            let s1314 : BitVec 32 := s1313 &&& (1#32)
                            if s1314 != 0#32 then pure (.br 4 L) else
                            let s1315 : BitVec 64 := L.l29
                            let s1316 : BitVec 64 := L.l2
                            let s1317 : BitVec 32 := L.l22
                            let s1318 : BitVec 32 := s1317 &&& (1#32)
                            let s1319 : BitVec 64 := if s1318 != 0#32 then s1315 else s1316
                            let L := L.set_l2 s1319
                            let s1320 : BitVec 32 := L.l22
                            let s1321 : BitVec 32 := L.l20
                            let s1322 : BitVec 32 := s1320 ||| s1321
                            let L := L.set_l20 s1322
                            pure (.br 2 L))) fun L =>
                        let s1323 : BitVec 32 := L.l1
                        bind (storeI32 .i32Store 184 s1323 (0#32)) fun () =>
                        let s1324 : BitVec 32 := L.l1
                        let s1325 : BitVec 32 := L.l23
                        bind (storeI32 .i32Store 180 s1324 s1325) fun () =>
                        let s1326 : BitVec 32 := L.l1
                        let s1327 : BitVec 32 := L.l24
                        bind (storeI32 .i32Store 176 s1326 s1327) fun () =>
                        let s1328 : BitVec 32 := L.l1
                        let s1329 : BitVec 32 := s1328 + (272#32)
                        let s1330 : BitVec 32 := L.l1
                        let s1331 : BitVec 32 := s1330 + (176#32)
                        bind (f9 fuel s1329 s1331) fun () =>
                        let s1332 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load16_u 276 s1332) fun (s1333 : BitVec 32) =>
                        if s1333 != 0#32 then pure (.br 3 L) else
                        let s1334 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 272 s1334) fun (s1335 : BitVec 32) =>
                        let L := L.set_l19 s1335
                        let s1336 : BitVec 32 := bool32 ((8192#32).ult s1335)
                        if s1336 != 0#32 then pure (.br 3 L) else
                        let L := L.set_l21 (9601300#32)
                        let s1337 : BitVec 32 := L.l19
                        let L := L.set_l22 s1337
                        seq (block (
                            seq (loop fuel L fun L =>
                                let s1338 : BitVec 32 := L.l22
                                let s1339 : BitVec 32 := bool32 (s1338 == 0#32)
                                if s1339 != 0#32 then pure (.br 1 L) else
                                let s1340 : BitVec 32 := L.l1
                                let s1341 : BitVec 32 := s1340 + (360#32)
                                let s1342 : BitVec 32 := L.l1
                                let s1343 : BitVec 32 := s1342 + (176#32)
                                bind (f9 fuel s1341 s1343) fun () =>
                                let s1344 : BitVec 32 := L.l1
                                bind (loadI32 .i32Load16_u 364 s1344) fun (s1345 : BitVec 32) =>
                                if s1345 != 0#32 then pure (.br 5 L) else
                                let s1346 : BitVec 32 := L.l21
                                let s1347 : BitVec 32 := L.l1
                                bind (loadI32 .i32Load 360 s1347) fun (s1348 : BitVec 32) =>
                                bind (storeI32 .i32Store 0 s1346 s1348) fun () =>
                                let s1349 : BitVec 32 := L.l22
                                let s1350 : BitVec 32 := s1349 + (4294967295#32)
                                let L := L.set_l22 s1350
                                let s1351 : BitVec 32 := L.l21
                                let s1352 : BitVec 32 := s1351 + (4#32)
                                let L := L.set_l21 s1352
                                pure (.br 0 L)) fun L =>
                            pure (.fall L))) fun L =>
                        let s1353 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 180 s1353) fun (s1354 : BitVec 32) =>
                        let s1355 : BitVec 32 := L.l1
                        bind (loadI32 .i32Load 184 s1355) fun (s1356 : BitVec 32) =>
                        let s1357 : BitVec 32 := bool32 (s1354 != s1356)
                        if s1357 != 0#32 then pure (.br 3 L) else
                        let L := L.set_l16 (1#32)
                        pure (.br 1 L))) fun L =>
                    let s1358 : BitVec 32 := L.l1
                    bind (storeI32 .i32Store 184 s1358 (0#32)) fun () =>
                    let s1359 : BitVec 32 := L.l1
                    let s1360 : BitVec 32 := L.l23
                    bind (storeI32 .i32Store 180 s1359 s1360) fun () =>
                    let s1361 : BitVec 32 := L.l1
                    let s1362 : BitVec 32 := L.l24
                    bind (storeI32 .i32Store 176 s1361 s1362) fun () =>
                    let s1363 : BitVec 32 := L.l1
                    let s1364 : BitVec 32 := s1363 + (360#32)
                    let s1365 : BitVec 32 := L.l1
                    let s1366 : BitVec 32 := s1365 + (176#32)
                    bind (f9 fuel s1364 s1366) fun () =>
                    let s1367 : BitVec 32 := L.l1
                    bind (loadI32 .i32Load16_u 364 s1367) fun (s1368 : BitVec 32) =>
                    if s1368 != 0#32 then pure (.br 2 L) else
                    let s1369 : BitVec 32 := L.l1
                    bind (loadI32 .i32Load 360 s1369) fun (s1370 : BitVec 32) =>
                    if s1370 != 0#32 then pure (.br 2 L) else
                    let s1371 : BitVec 32 := L.l1
                    bind (loadI32 .i32Load 180 s1371) fun (s1372 : BitVec 32) =>
                    let s1373 : BitVec 32 := L.l1
                    bind (loadI32 .i32Load 184 s1373) fun (s1374 : BitVec 32) =>
                    let s1375 : BitVec 32 := bool32 (s1372 == s1374)
                    if s1375 != 0#32 then pure (.br 0 L) else
                    pure (.br 2 L)) fun L =>
                pure (.fall L))) fun L =>
            trap .explicitUnreachable)) fun L =>
        let L := L.set_l22 (1#32)
        let L := L.set_l0 (0#32)
        let L := L.set_l21 (0#32)
        pure (.fall L))) fun L =>
    let s1376 : BitVec 32 := L.l1
    let s1377 : BitVec 32 := L.l22
    bind (storeI32 .i32Store8 8 s1376 s1377) fun () =>
    let s1378 : BitVec 32 := L.l1
    let s1379 : BitVec 32 := s1378 + (384#32)
    bind (modifyGlobals fun g => { g with g0 := s1379 }) fun () =>
    let s1380 : BitVec 32 := L.l21
    let s1381 : BitVec 32 := L.l22
    let s1382 : BitVec 32 := if s1381 != 0#32 then (0#32) else s1380
    let s1383 : BitVec 32 := L.l22
    let s1384 : BitVec 32 := s1383 <<< ((31#32).toNat % 32)
    let s1385 : BitVec 32 := s1382 + s1384
    let s1386 : BitVec 64 := s1385.zeroExtend 64
    let s1387 : BitVec 64 := s1386 <<< ((32#64).toNat % 64)
    let s1388 : BitVec 32 := L.l0
    let s1389 : BitVec 64 := s1388.zeroExtend 64
    let s1390 : BitVec 64 := s1387 ||| s1389
    pure (.fall (L.set_r0 s1390)))) fun e =>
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
  | 9, [.i32 a0, .i32 a1] => do f9 fuel a0 a1; pure []
  | 10, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4] => do f10 fuel a0 a1 a2 a3 a4; pure []
  | 11, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4, .i32 a5] => do f11 fuel a0 a1 a2 a3 a4 a5; pure []
  | 12, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4, .i64 a5] => do let r ← f12 fuel a0 a1 a2 a3 a4 a5; pure [.i32 r]
  | 13, [.i32 a0, .i32 a1, .i32 a2] => do f13 fuel a0 a1 a2; pure []
  | 14, [.i32 a0, .i32 a1] => do f14 fuel a0 a1; pure []
  | 15, [.i32 a0, .i32 a1, .i32 a2] => do f15 fuel a0 a1 a2; pure []
  | 16, [.i32 a0] => do let r ← f16 fuel a0; pure [.i32 r]
  | 17, [.i32 a0, .i32 a1] => do let r ← f17 fuel a0 a1; pure [.i32 r]
  | 18, [.i32 a0, .i32 a1] => do f18 fuel a0 a1; pure []
  | 19, [.i32 a0, .i32 a1, .i32 a2, .i32 a3] => do let r ← f19 fuel a0 a1 a2 a3; pure [.i32 r]
  | 20, [.i32 a0, .i32 a1] => do f20 fuel a0 a1; pure []
  | 21, [.i32 a0, .i32 a1] => do f21 fuel a0 a1; pure []
  | 22, [.i32 a0, .i32 a1, .i32 a2, .i32 a3, .i32 a4] => do f22 fuel a0 a1 a2 a3 a4; pure []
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

end QipGen.WasmStrictProfile

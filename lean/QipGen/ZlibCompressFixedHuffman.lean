import QipWasm.Gen.Runtime

/-!
# Generated from `bytes/zlib-compress-fixed-huffman.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.ZlibCompressFixedHuffman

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
    pure (.fall (L.set_r0 (1048756#32))))) fun e =>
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
    pure (.fall (L.set_r0 (10835293#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 64 := 0#64
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_l1 (L : F4) (v : BitVec 32) : F4 := { L with l1 := v }
@[inline] def F4.set_l2 (L : F4) (v : BitVec 32) : F4 := { L with l2 := v }
@[inline] def F4.set_l3 (L : F4) (v : BitVec 64) : F4 := { L with l3 := v }
@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4. -/
def f4 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) (l2 : BitVec 32) : M (BitVec 32) :=
  let L : F4 := { l0 := l0, l1 := l1, l2 := l2 }
  bind (block (
    seq (block (
        seq (block (
            let s0 : BitVec 32 := L.l2
            let s1 : BitVec 32 := s0 &&& (255#32)
            if s1 != 0#32 then pure (.br 0 L) else
            let L := L.set_l1 (1#32)
            pure (.br 1 L))) fun L =>
        let s2 : BitVec 32 := L.l0
        let s3 : BitVec 32 := L.l1
        let s4 : BitVec 64 := s3.zeroExtend 64
        let s5 : BitVec 32 := L.l0
        bind (loadI32 .i32Load8_u 12 s5) fun (s6 : BitVec 32) =>
        let L := L.set_l1 s6
        let s7 : BitVec 64 := s6.zeroExtend 64
        let s8 : BitVec 64 := s7 &&& (255#64)
        let s9 : BitVec 64 := s4 <<< (s8.toNat % 64)
        let s10 : BitVec 32 := L.l0
        bind (loadI64 .i64Load 0 s10) fun (s11 : BitVec 64) =>
        let s12 : BitVec 64 := s9 ||| s11
        let L := L.set_l3 s12
        bind (storeI64 .i64Store 0 s2 s12) fun () =>
        let s13 : BitVec 32 := L.l1
        let s14 : BitVec 32 := L.l2
        let s15 : BitVec 32 := s13 + s14
        let L := L.set_l2 s15
        seq (loop fuel L fun L =>
            let s16 : BitVec 32 := L.l0
            let s17 : BitVec 32 := L.l2
            bind (storeI32 .i32Store8 12 s16 s17) fun () =>
            let s18 : BitVec 32 := L.l2
            let s19 : BitVec 32 := s18 &&& (255#32)
            let s20 : BitVec 32 := bool32 (s19.ult (8#32))
            let L := L.set_l1 s20
            if s20 != 0#32 then pure (.br 1 L) else
            let s21 : BitVec 32 := L.l0
            bind (loadI32 .i32Load 8 s21) fun (s22 : BitVec 32) =>
            let L := L.set_l2 s22
            let s23 : BitVec 32 := bool32 ((10835292#32).ult s22)
            if s23 != 0#32 then pure (.br 1 L) else
            let s24 : BitVec 32 := L.l2
            let s25 : BitVec 32 := s24 + (9437364#32)
            let s26 : BitVec 64 := L.l3
            bind (storeI64 .i64Store8 0 s25 s26) fun () =>
            let s27 : BitVec 32 := L.l0
            let s28 : BitVec 32 := L.l0
            bind (loadI32 .i32Load 8 s28) fun (s29 : BitVec 32) =>
            let s30 : BitVec 32 := s29 + (1#32)
            bind (storeI32 .i32Store 8 s27 s30) fun () =>
            let s31 : BitVec 32 := L.l0
            let s32 : BitVec 32 := L.l0
            bind (loadI64 .i64Load 0 s32) fun (s33 : BitVec 64) =>
            let s34 : BitVec 64 := s33 >>> ((8#64).toNat % 64)
            let L := L.set_l3 s34
            bind (storeI64 .i64Store 0 s31 s34) fun () =>
            let s35 : BitVec 32 := L.l0
            bind (loadI32 .i32Load8_u 12 s35) fun (s36 : BitVec 32) =>
            let s37 : BitVec 32 := s36 + (4294967288#32)
            let L := L.set_l2 s37
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s38 : BitVec 32 := L.l1
    pure (.fall (L.set_r0 s38)))) fun e =>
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
    let s1 : BitVec 32 := s0 + (1048757#32)
    bind (loadI32 .i32Load8_u 0 s1) fun (s2 : BitVec 32) =>
    let s3 : BitVec 32 := s2 <<< ((8#32).toNat % 32)
    let s4 : BitVec 32 := L.l0
    let s5 : BitVec 32 := s4 + (1048756#32)
    bind (loadI32 .i32Load8_u 0 s5) fun (s6 : BitVec 32) =>
    let s7 : BitVec 32 := s6 <<< ((16#32).toNat % 32)
    let s8 : BitVec 32 := s3 ||| s7
    let s9 : BitVec 32 := L.l0
    let s10 : BitVec 32 := s9 + (1048758#32)
    bind (loadI32 .i32Load8_u 0 s10) fun (s11 : BitVec 32) =>
    let s12 : BitVec 32 := s8 ||| s11
    let s13 : BitVec 32 := s12 * (2654435761#32)
    let s14 : BitVec 32 := s13 >>> ((17#32).toNat % 32)
    pure (.fall (L.set_r0 s14)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 7. -/
structure F7 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F7.set_l0 (L : F7) (v : BitVec 32) : F7 := { L with l0 := v }
@[inline] def F7.set_l1 (L : F7) (v : BitVec 32) : F7 := { L with l1 := v }
@[inline] def F7.set_l2 (L : F7) (v : BitVec 32) : F7 := { L with l2 := v }
@[inline] def F7.set_l3 (L : F7) (v : BitVec 32) : F7 := { L with l3 := v }
@[inline] def F7.set_l4 (L : F7) (v : BitVec 32) : F7 := { L with l4 := v }
@[inline] def F7.set_r0 (L : F7) (v : BitVec 32) : F7 := { L with r0 := v }

/-- Wasm function 7. -/
def f7 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (BitVec 32) :=
  let L : F7 := { l0 := l0, l1 := l1 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (16#32)
    let L := L.set_l2 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    let L := L.set_l3 (0#32)
    let s2 : BitVec 32 := L.l1
    let s3 : BitVec 32 := s2 &&& (31#32)
    let L := L.set_l4 s3
    let L := L.set_l1 (0#32)
    seq (block (
        seq (loop fuel L fun L =>
            let s4 : BitVec 32 := L.l2
            let s5 : BitVec 32 := L.l3
            let s6 : BitVec 32 := s5 &&& (31#32)
            let L := L.set_l3 s6
            bind (storeI32 .i32Store8 15 s4 s6) fun () =>
            let s7 : BitVec 32 := L.l4
            let s8 : BitVec 32 := L.l3
            let s9 : BitVec 32 := bool32 (s7.ule s8)
            if s9 != 0#32 then pure (.br 1 L) else
            let s10 : BitVec 32 := L.l0
            let s11 : BitVec 32 := s10 &&& (1#32)
            let s12 : BitVec 32 := L.l1
            let s13 : BitVec 32 := s12 <<< ((1#32).toNat % 32)
            let s14 : BitVec 32 := s11 ||| s13
            let L := L.set_l1 s14
            let s15 : BitVec 32 := L.l3
            let s16 : BitVec 32 := s15 + (1#32)
            let L := L.set_l3 s16
            let s17 : BitVec 32 := L.l0
            let s18 : BitVec 32 := s17 &&& (65534#32)
            let s19 : BitVec 32 := s18 >>> ((1#32).toNat % 32)
            let L := L.set_l0 s19
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s20 : BitVec 32 := L.l2
    let s21 : BitVec 32 := s20 + (16#32)
    bind (modifyGlobals fun g => { g with g0 := s21 }) fun () =>
    let s22 : BitVec 32 := L.l1
    pure (.fall (L.set_r0 s22)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 6. -/
structure F6 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32

@[inline] def F6.set_l0 (L : F6) (v : BitVec 32) : F6 := { L with l0 := v }
@[inline] def F6.set_l1 (L : F6) (v : BitVec 32) : F6 := { L with l1 := v }
@[inline] def F6.set_l2 (L : F6) (v : BitVec 32) : F6 := { L with l2 := v }

/-- Wasm function 6. -/
def f6 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F6 := { l0 := l0, l1 := l1 }
  bind (block (
    seq (block (
        seq (block (
            let s0 : BitVec 32 := L.l1
            let s1 : BitVec 32 := s0 &&& (65535#32)
            let L := L.set_l2 s1
            let s2 : BitVec 32 := bool32 ((144#32).ule s1)
            if s2 != 0#32 then pure (.br 0 L) else
            let L := L.set_l2 (8#32)
            let s3 : BitVec 32 := L.l1
            let s4 : BitVec 32 := s3 + (48#32)
            bind (f7 fuel s4 (8#32)) fun (s5 : BitVec 32) =>
            let L := L.set_l1 s5
            pure (.br 1 L))) fun L =>
        seq (block (
            let s6 : BitVec 32 := L.l2
            let s7 : BitVec 32 := bool32 ((255#32).ult s6)
            if s7 != 0#32 then pure (.br 0 L) else
            let L := L.set_l2 (9#32)
            let s8 : BitVec 32 := L.l1
            let s9 : BitVec 32 := s8 ||| (256#32)
            bind (f7 fuel s9 (9#32)) fun (s10 : BitVec 32) =>
            let L := L.set_l1 s10
            pure (.br 1 L))) fun L =>
        seq (block (
            let s11 : BitVec 32 := L.l1
            let s12 : BitVec 32 := s11 &&& (65535#32)
            let s13 : BitVec 32 := bool32 ((279#32).ult s12)
            if s13 != 0#32 then pure (.br 0 L) else
            let L := L.set_l2 (7#32)
            let s14 : BitVec 32 := L.l1
            let s15 : BitVec 32 := s14 + (4294967040#32)
            bind (f7 fuel s15 (7#32)) fun (s16 : BitVec 32) =>
            let L := L.set_l1 s16
            pure (.br 1 L))) fun L =>
        let L := L.set_l2 (8#32)
        let s17 : BitVec 32 := L.l1
        let s18 : BitVec 32 := s17 + (4294967208#32)
        bind (f7 fuel s18 (8#32)) fun (s19 : BitVec 32) =>
        let L := L.set_l1 s19
        pure (.fall L))) fun L =>
    let s20 : BitVec 32 := L.l0
    let s21 : BitVec 32 := L.l2
    bind (storeI32 .i32Store8 2 s20 s21) fun () =>
    let s22 : BitVec 32 := L.l0
    let s23 : BitVec 32 := L.l1
    bind (storeI32 .i32Store16 0 s22 s23) fun () =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 8. -/
structure F8 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32

@[inline] def F8.set_l0 (L : F8) (v : BitVec 32) : F8 := { L with l0 := v }
@[inline] def F8.set_l1 (L : F8) (v : BitVec 32) : F8 := { L with l1 := v }

/-- Wasm function 8. -/
def f8 (fuel : Nat) (l0 : BitVec 32) (l1 : BitVec 32) : M (Unit) :=
  let L : F8 := { l0 := l0, l1 := l1 }
  bind (block (
    seq (block (
        let s0 : BitVec 32 := L.l1
        let s1 : BitVec 32 := s0 + (2#32)
        let s2 : BitVec 32 := L.l0
        let s3 : BitVec 32 := bool32 (s2.ule s1)
        if s3 != 0#32 then pure (.br 0 L) else
        let s4 : BitVec 32 := L.l1
        let s5 : BitVec 32 := s4 &&& (32767#32)
        let s6 : BitVec 32 := s5 <<< ((2#32).toNat % 32)
        let s7 : BitVec 32 := s6 + (20403732#32)
        let s8 : BitVec 32 := L.l1
        bind (f5 fuel s8) fun (s9 : BitVec 32) =>
        let s10 : BitVec 32 := s9 <<< ((2#32).toNat % 32)
        let s11 : BitVec 32 := s10 + (20272660#32)
        let L := L.set_l0 s11
        bind (loadI32 .i32Load 0 s11) fun (s12 : BitVec 32) =>
        bind (storeI32 .i32Store 0 s7 s12) fun () =>
        let s13 : BitVec 32 := L.l0
        let s14 : BitVec 32 := L.l1
        bind (storeI32 .i32Store 0 s13 s14) fun () =>
        pure (.fall L))) fun L =>
    pure (.fall L))) fun e =>
  pure ()

/-- Locals of Wasm function 3. -/
structure F3 where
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
  r0 : BitVec 64 := 0#64

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_l1 (L : F3) (v : BitVec 32) : F3 := { L with l1 := v }
@[inline] def F3.set_l2 (L : F3) (v : BitVec 32) : F3 := { L with l2 := v }
@[inline] def F3.set_l3 (L : F3) (v : BitVec 32) : F3 := { L with l3 := v }
@[inline] def F3.set_l4 (L : F3) (v : BitVec 32) : F3 := { L with l4 := v }
@[inline] def F3.set_l5 (L : F3) (v : BitVec 32) : F3 := { L with l5 := v }
@[inline] def F3.set_l6 (L : F3) (v : BitVec 32) : F3 := { L with l6 := v }
@[inline] def F3.set_l7 (L : F3) (v : BitVec 32) : F3 := { L with l7 := v }
@[inline] def F3.set_l8 (L : F3) (v : BitVec 32) : F3 := { L with l8 := v }
@[inline] def F3.set_l9 (L : F3) (v : BitVec 32) : F3 := { L with l9 := v }
@[inline] def F3.set_l10 (L : F3) (v : BitVec 32) : F3 := { L with l10 := v }
@[inline] def F3.set_l11 (L : F3) (v : BitVec 32) : F3 := { L with l11 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 64) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `render`). -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    bind (getGlobal (·.g0)) fun (s0 : BitVec 32) =>
    let s1 : BitVec 32 := s0 - (32#32)
    let L := L.set_l1 s1
    bind (modifyGlobals fun g => { g with g0 := s1 }) fun () =>
    seq (block (
        let s2 : BitVec 32 := L.l0
        let s3 : BitVec 32 := bool32 ((8388609#32).ule s2)
        if s3 != 0#32 then pure (.br 0 L) else
        seq (block (
            let s4 : BitVec 32 := bool32 ((131072#32) == 0#32)
            if s4 != 0#32 then pure (.br 0 L) else
            bind (memoryFill (20272660#32) (255#32) (131072#32)) fun () =>
            pure (.fall L))) fun L =>
        bind (storeI32 .i32Store16 9437364 (0#32) (376#32)) fun () =>
        let s5 : BitVec 32 := L.l1
        bind (storeI32 .i32Store8 12 s5 (0#32)) fun () =>
        let s6 : BitVec 32 := L.l1
        bind (storeI32 .i32Store 8 s6 (2#32)) fun () =>
        let s7 : BitVec 32 := L.l1
        bind (storeI64 .i64Store 0 s7 (0#64)) fun () =>
        let s8 : BitVec 32 := L.l1
        bind (f4 fuel s8 (3#32) (3#32)) fun (s9 : BitVec 32) =>
        let s10 : BitVec 32 := s9 &&& (1#32)
        let s11 : BitVec 32 := bool32 (s10 == 0#32)
        if s11 != 0#32 then pure (.br 0 L) else
        let L := L.set_l2 (0#32)
        seq (loop fuel L fun L =>
            seq (block (
                seq (block (
                    let s12 : BitVec 32 := L.l0
                    let s13 : BitVec 32 := L.l2
                    let s14 : BitVec 32 := bool32 (s12.ule s13)
                    if s14 != 0#32 then pure (.br 0 L) else
                    let s15 : BitVec 32 := L.l2
                    let s16 : BitVec 32 := s15 + (3#32)
                    let s17 : BitVec 32 := L.l0
                    let s18 : BitVec 32 := bool32 (s17.ult s16)
                    if s18 != 0#32 then pure (.br 1 L) else
                    let s19 : BitVec 32 := L.l0
                    let s20 : BitVec 32 := L.l2
                    let s21 : BitVec 32 := s19 - s20
                    let L := L.set_l3 s21
                    let s22 : BitVec 32 := L.l3
                    let s23 : BitVec 32 := bool32 (s22.ult (258#32))
                    let s24 : BitVec 32 := if s23 != 0#32 then s21 else (258#32)
                    let L := L.set_l4 s24
                    let s25 : BitVec 32 := L.l2
                    let s26 : BitVec 32 := s25 + (1048756#32)
                    let L := L.set_l5 s26
                    let s27 : BitVec 32 := L.l2
                    bind (f5 fuel s27) fun (s28 : BitVec 32) =>
                    let s29 : BitVec 32 := s28 <<< ((2#32).toNat % 32)
                    let s30 : BitVec 32 := s29 + (20272660#32)
                    let L := L.set_l3 s30
                    let L := L.set_l6 (0#32)
                    let L := L.set_l7 (0#32)
                    let L := L.set_l8 (0#32)
                    seq (loop fuel L fun L =>
                        seq (block (
                            seq (block (
                                seq (block (
                                    seq (block (
                                        let s31 : BitVec 32 := L.l3
                                        bind (loadI32 .i32Load 0 s31) fun (s32 : BitVec 32) =>
                                        let L := L.set_l9 s32
                                        let s33 : BitVec 32 := bool32 (s32.slt (0#32))
                                        if s33 != 0#32 then pure (.br 0 L) else
                                        let s34 : BitVec 32 := L.l6
                                        let s35 : BitVec 32 := bool32 ((63#32).ult s34)
                                        if s35 != 0#32 then pure (.br 0 L) else
                                        let s36 : BitVec 32 := L.l2
                                        let s37 : BitVec 32 := L.l9
                                        let s38 : BitVec 32 := s36 - s37
                                        let L := L.set_l10 s38
                                        let s39 : BitVec 32 := s38 + (4294934527#32)
                                        let s40 : BitVec 32 := bool32 (s39.ult (4294934528#32))
                                        if s40 != 0#32 then pure (.br 0 L) else
                                        let s41 : BitVec 32 := L.l9
                                        let s42 : BitVec 32 := s41 + (1048756#32)
                                        let L := L.set_l11 s42
                                        let L := L.set_l3 (0#32)
                                        seq (loop fuel L fun L =>
                                            seq (block (
                                                let s43 : BitVec 32 := L.l4
                                                let s44 : BitVec 32 := L.l3
                                                let s45 : BitVec 32 := bool32 (s43 != s44)
                                                if s45 != 0#32 then pure (.br 0 L) else
                                                let s46 : BitVec 32 := L.l4
                                                let L := L.set_l3 s46
                                                pure (.br 3 L))) fun L =>
                                            let s47 : BitVec 32 := L.l11
                                            let s48 : BitVec 32 := L.l3
                                            let s49 : BitVec 32 := s47 + s48
                                            bind (loadI32 .i32Load8_u 0 s49) fun (s50 : BitVec 32) =>
                                            let s51 : BitVec 32 := L.l5
                                            let s52 : BitVec 32 := L.l3
                                            let s53 : BitVec 32 := s51 + s52
                                            bind (loadI32 .i32Load8_u 0 s53) fun (s54 : BitVec 32) =>
                                            let s55 : BitVec 32 := bool32 (s50 != s54)
                                            if s55 != 0#32 then pure (.br 2 L) else
                                            let s56 : BitVec 32 := L.l3
                                            let s57 : BitVec 32 := s56 + (1#32)
                                            let L := L.set_l3 s57
                                            pure (.br 0 L)) fun L =>
                                        pure (.fall L))) fun L =>
                                    let s58 : BitVec 32 := L.l7
                                    let L := L.set_l10 s58
                                    let s59 : BitVec 32 := L.l8
                                    let L := L.set_l11 s59
                                    let s60 : BitVec 32 := L.l8
                                    let s61 : BitVec 32 := bool32 ((2#32).ult s60)
                                    if s61 != 0#32 then pure (.br 1 L) else
                                    pure (.br 5 L))) fun L =>
                                let s62 : BitVec 32 := L.l3
                                let s63 : BitVec 32 := bool32 (s62.ult (3#32))
                                if s63 != 0#32 then pure (.br 1 L) else
                                let s64 : BitVec 32 := L.l3
                                let s65 : BitVec 32 := L.l8
                                let s66 : BitVec 32 := bool32 (s64.ule s65)
                                if s66 != 0#32 then pure (.br 1 L) else
                                let L := L.set_l11 (258#32)
                                let s67 : BitVec 32 := L.l10
                                let L := L.set_l7 s67
                                let s68 : BitVec 32 := L.l3
                                let L := L.set_l8 s68
                                let s69 : BitVec 32 := L.l3
                                let s70 : BitVec 32 := bool32 (s69 != (258#32))
                                if s70 != 0#32 then pure (.br 1 L) else
                                pure (.fall L))) fun L =>
                            let L := L.set_l3 (0#32)
                            let L := L.set_l4 (1048576#32)
                            seq (block (
                                seq (loop fuel L fun L =>
                                    seq (block (
                                        seq (block (
                                            seq (block (
                                                let s71 : BitVec 32 := L.l3
                                                let s72 : BitVec 32 := bool32 (s71 == (29#32))
                                                if s72 != 0#32 then pure (.br 0 L) else
                                                let s73 : BitVec 32 := L.l3
                                                let s74 : BitVec 32 := s73 + (1048634#32)
                                                bind (loadI32 .i32Load8_u 0 s74) fun (s75 : BitVec 32) =>
                                                let L := L.set_l6 s75
                                                let s76 : BitVec 32 := L.l4
                                                bind (loadI32 .i32Load16_u 0 s76) fun (s77 : BitVec 32) =>
                                                let L := L.set_l8 s77
                                                let L := L.set_l5 s77
                                                let s78 : BitVec 32 := L.l3
                                                let s79 : BitVec 32 := s78 + (4294967268#32)
                                                let L := L.set_l9 s79
                                                let s80 : BitVec 32 := bool32 ((4294967276#32).ule s79)
                                                if s80 != 0#32 then pure (.br 1 L) else
                                                pure (.br 2 L))) fun L =>
                                            let L := L.set_l4 (0#32)
                                            let s81 : BitVec 32 := L.l1
                                            bind (storeI32 .i32Store8 22 s81 (0#32)) fun () =>
                                            let L := L.set_l3 (285#32)
                                            pure (.br 3 L))) fun L =>
                                        let s82 : BitVec 32 := L.l8
                                        let s83 : BitVec 32 := L.l6
                                        let s84 : BitVec 32 := s83 &&& (15#32)
                                        let s85 : BitVec 32 := (4294967295#32) <<< (s84.toNat % 32)
                                        let s86 : BitVec 32 := s85 ^^^ (4294967295#32)
                                        let s87 : BitVec 32 := s82 + s86
                                        let L := L.set_l5 s87
                                        pure (.fall L))) fun L =>
                                    seq (block (
                                        let s88 : BitVec 32 := L.l11
                                        let s89 : BitVec 32 := L.l5
                                        let s90 : BitVec 32 := s89 &&& (65535#32)
                                        let s91 : BitVec 32 := bool32 (s90.ult s88)
                                        if s91 != 0#32 then pure (.br 0 L) else
                                        let s92 : BitVec 32 := L.l1
                                        let s93 : BitVec 32 := L.l6
                                        let s94 : BitVec 32 := s93 &&& (31#32)
                                        bind (storeI32 .i32Store8 22 s92 s94) fun () =>
                                        let s95 : BitVec 32 := L.l3
                                        let s96 : BitVec 32 := s95 + (257#32)
                                        let L := L.set_l3 s96
                                        let s97 : BitVec 32 := L.l11
                                        let s98 : BitVec 32 := L.l8
                                        let s99 : BitVec 32 := s97 - s98
                                        let s100 : BitVec 32 := s99 &&& (65535#32)
                                        let L := L.set_l4 s100
                                        pure (.br 2 L))) fun L =>
                                    let s101 : BitVec 32 := L.l9
                                    let s102 : BitVec 32 := s101 + (29#32)
                                    let L := L.set_l3 s102
                                    let s103 : BitVec 32 := L.l4
                                    let s104 : BitVec 32 := s103 + (2#32)
                                    let L := L.set_l4 s104
                                    pure (.br 0 L)) fun L =>
                                pure (.fall L))) fun L =>
                            let s105 : BitVec 32 := L.l1
                            let s106 : BitVec 32 := s105 + (28#32)
                            let s107 : BitVec 32 := L.l3
                            bind (f6 fuel s106 s107) fun () =>
                            let s108 : BitVec 32 := L.l1
                            let s109 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load16_u 28 s109) fun (s110 : BitVec 32) =>
                            let s111 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load8_u 30 s111) fun (s112 : BitVec 32) =>
                            let s113 : BitVec 32 := s112 &&& (31#32)
                            bind (f4 fuel s108 s110 s113) fun (s114 : BitVec 32) =>
                            let s115 : BitVec 32 := s114 &&& (1#32)
                            let s116 : BitVec 32 := bool32 (s115 == 0#32)
                            if s116 != 0#32 then pure (.br 5 L) else
                            let s117 : BitVec 32 := L.l1
                            let s118 : BitVec 32 := L.l4
                            let s119 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load8_u 22 s119) fun (s120 : BitVec 32) =>
                            let s121 : BitVec 32 := s120 &&& (31#32)
                            bind (f4 fuel s117 s118 s121) fun (s122 : BitVec 32) =>
                            let s123 : BitVec 32 := s122 &&& (1#32)
                            let s124 : BitVec 32 := bool32 (s123 == 0#32)
                            if s124 != 0#32 then pure (.br 5 L) else
                            let L := L.set_l3 (0#32)
                            let L := L.set_l4 (1048664#32)
                            seq (block (
                                seq (loop fuel L fun L =>
                                    seq (block (
                                        seq (block (
                                            seq (block (
                                                let s125 : BitVec 32 := L.l3
                                                let s126 : BitVec 32 := bool32 (s125 == (30#32))
                                                if s126 != 0#32 then pure (.br 0 L) else
                                                let s127 : BitVec 32 := L.l3
                                                let s128 : BitVec 32 := s127 + (1048724#32)
                                                bind (loadI32 .i32Load8_u 0 s128) fun (s129 : BitVec 32) =>
                                                let L := L.set_l6 s129
                                                let s130 : BitVec 32 := L.l4
                                                bind (loadI32 .i32Load16_u 0 s130) fun (s131 : BitVec 32) =>
                                                let L := L.set_l9 s131
                                                let L := L.set_l5 s131
                                                let s132 : BitVec 32 := L.l3
                                                let s133 : BitVec 32 := bool32 ((4#32).ule s132)
                                                if s133 != 0#32 then pure (.br 1 L) else
                                                pure (.br 2 L))) fun L =>
                                            let s134 : BitVec 32 := L.l1
                                            bind (storeI32 .i32Store8 24 s134 (13#32)) fun () =>
                                            let s135 : BitVec 32 := L.l10
                                            let s136 : BitVec 32 := s135 + (4294942719#32)
                                            let L := L.set_l4 s136
                                            let L := L.set_l3 (29#32)
                                            pure (.br 3 L))) fun L =>
                                        let s137 : BitVec 32 := L.l9
                                        let s138 : BitVec 32 := L.l6
                                        let s139 : BitVec 32 := s138 &&& (15#32)
                                        let s140 : BitVec 32 := (4294967295#32) <<< (s139.toNat % 32)
                                        let s141 : BitVec 32 := s140 ^^^ (4294967295#32)
                                        let s142 : BitVec 32 := s137 + s141
                                        let L := L.set_l5 s142
                                        pure (.fall L))) fun L =>
                                    seq (block (
                                        let s143 : BitVec 32 := L.l10
                                        let s144 : BitVec 32 := L.l5
                                        let s145 : BitVec 32 := s144 &&& (65535#32)
                                        let s146 : BitVec 32 := bool32 (s145.ult s143)
                                        if s146 != 0#32 then pure (.br 0 L) else
                                        let s147 : BitVec 32 := L.l1
                                        let s148 : BitVec 32 := L.l6
                                        let s149 : BitVec 32 := s148 &&& (31#32)
                                        bind (storeI32 .i32Store8 24 s147 s149) fun () =>
                                        let s150 : BitVec 32 := L.l10
                                        let s151 : BitVec 32 := L.l9
                                        let s152 : BitVec 32 := s150 - s151
                                        let L := L.set_l4 s152
                                        pure (.br 2 L))) fun L =>
                                    let s153 : BitVec 32 := L.l4
                                    let s154 : BitVec 32 := s153 + (2#32)
                                    let L := L.set_l4 s154
                                    let s155 : BitVec 32 := L.l3
                                    let s156 : BitVec 32 := s155 + (1#32)
                                    let L := L.set_l3 s156
                                    pure (.br 0 L)) fun L =>
                                pure (.fall L))) fun L =>
                            let s157 : BitVec 32 := L.l1
                            bind (storeI32 .i32Store8 26 s157 (5#32)) fun () =>
                            let s158 : BitVec 32 := L.l1
                            let s159 : BitVec 32 := L.l3
                            bind (f7 fuel s159 (5#32)) fun (s160 : BitVec 32) =>
                            let s161 : BitVec 32 := s160 &&& (65535#32)
                            bind (f4 fuel s158 s161 (5#32)) fun (s162 : BitVec 32) =>
                            let s163 : BitVec 32 := s162 &&& (1#32)
                            let s164 : BitVec 32 := bool32 (s163 == 0#32)
                            if s164 != 0#32 then pure (.br 5 L) else
                            let s165 : BitVec 32 := L.l1
                            let s166 : BitVec 32 := L.l4
                            let s167 : BitVec 32 := s166 &&& (65535#32)
                            let s168 : BitVec 32 := L.l1
                            bind (loadI32 .i32Load8_u 24 s168) fun (s169 : BitVec 32) =>
                            let s170 : BitVec 32 := s169 &&& (31#32)
                            bind (f4 fuel s165 s167 s170) fun (s171 : BitVec 32) =>
                            let s172 : BitVec 32 := s171 &&& (1#32)
                            let s173 : BitVec 32 := bool32 (s172 == 0#32)
                            if s173 != 0#32 then pure (.br 5 L) else
                            let s174 : BitVec 32 := L.l11
                            let s175 : BitVec 32 := L.l2
                            let s176 : BitVec 32 := s174 + s175
                            let L := L.set_l3 s176
                            seq (loop fuel L fun L =>
                                seq (block (
                                    let s177 : BitVec 32 := L.l11
                                    if s177 != 0#32 then pure (.br 0 L) else
                                    let s178 : BitVec 32 := L.l3
                                    let L := L.set_l2 s178
                                    pure (.br 6 L))) fun L =>
                                let s179 : BitVec 32 := L.l0
                                let s180 : BitVec 32 := L.l2
                                bind (f8 fuel s179 s180) fun () =>
                                let s181 : BitVec 32 := L.l11
                                let s182 : BitVec 32 := s181 + (4294967295#32)
                                let L := L.set_l11 s182
                                let s183 : BitVec 32 := L.l2
                                let s184 : BitVec 32 := s183 + (1#32)
                                let L := L.set_l2 s184
                                pure (.br 0 L)) fun L =>
                            pure (.fall L))) fun L =>
                        let s185 : BitVec 32 := L.l6
                        let s186 : BitVec 32 := s185 + (1#32)
                        let L := L.set_l6 s186
                        let s187 : BitVec 32 := L.l9
                        let s188 : BitVec 32 := s187 &&& (32767#32)
                        let s189 : BitVec 32 := s188 <<< ((2#32).toNat % 32)
                        let s190 : BitVec 32 := s189 + (20403732#32)
                        let L := L.set_l3 s190
                        pure (.br 0 L)) fun L =>
                    pure (.fall L))) fun L =>
                let s191 : BitVec 32 := L.l1
                bind (storeI32 .i32Store8 28 s191 (7#32)) fun () =>
                let s192 : BitVec 32 := L.l1
                bind (f7 fuel (0#32) (7#32)) fun (s193 : BitVec 32) =>
                let s194 : BitVec 32 := s193 &&& (65535#32)
                bind (f4 fuel s192 s194 (7#32)) fun (s195 : BitVec 32) =>
                let s196 : BitVec 32 := s195 &&& (1#32)
                let s197 : BitVec 32 := bool32 (s196 == 0#32)
                if s197 != 0#32 then pure (.br 2 L) else
                let s198 : BitVec 32 := L.l1
                bind (loadI32 .i32Load 8 s198) fun (s199 : BitVec 32) =>
                let L := L.set_l6 s199
                seq (block (
                    let s200 : BitVec 32 := L.l1
                    bind (loadI32 .i32Load8_u 12 s200) fun (s201 : BitVec 32) =>
                    let s202 : BitVec 32 := bool32 (s201 == 0#32)
                    if s202 != 0#32 then pure (.br 0 L) else
                    let s203 : BitVec 32 := L.l6
                    let s204 : BitVec 32 := bool32 ((10835292#32).ult s203)
                    if s204 != 0#32 then pure (.br 3 L) else
                    let s205 : BitVec 32 := L.l6
                    let s206 : BitVec 32 := s205 + (9437364#32)
                    let s207 : BitVec 32 := L.l1
                    bind (loadI64 .i64Load 0 s207) fun (s208 : BitVec 64) =>
                    bind (storeI64 .i64Store8 0 s206 s208) fun () =>
                    let s209 : BitVec 32 := L.l6
                    let s210 : BitVec 32 := s209 + (1#32)
                    let L := L.set_l6 s210
                    pure (.fall L))) fun L =>
                let s211 : BitVec 32 := L.l6
                let s212 : BitVec 32 := bool32 ((10835290#32).ule s211)
                if s212 != 0#32 then pure (.br 2 L) else
                seq (block (
                    seq (block (
                        seq (block (
                            seq (block (
                                let s213 : BitVec 32 := L.l0
                                let s214 : BitVec 32 := bool32 (s213 == (1#32))
                                if s214 != 0#32 then pure (.br 0 L) else
                                let s215 : BitVec 32 := L.l0
                                let s216 : BitVec 32 := bool32 (s215.ult (16#32))
                                if s216 != 0#32 then pure (.br 1 L) else
                                let L := L.set_l11 (1#32)
                                let L := L.set_l2 (0#32)
                                let L := L.set_l5 (0#32)
                                pure (.br 2 L))) fun L =>
                            bind (loadI32 .i32Load8_u 1048756 (0#32)) fun (s217 : BitVec 32) =>
                            let s218 : BitVec 32 := s217 + (1#32)
                            let L := L.set_l5 s218
                            let L := L.set_l11 s218
                            pure (.br 2 L))) fun L =>
                        let L := L.set_l3 (0#32)
                        let L := L.set_l5 (0#32)
                        let L := L.set_l4 (1#32)
                        seq (block (
                            seq (loop fuel L fun L =>
                                let s219 : BitVec 32 := L.l0
                                let s220 : BitVec 32 := L.l3
                                let s221 : BitVec 32 := bool32 (s219 == s220)
                                if s221 != 0#32 then pure (.br 1 L) else
                                let s222 : BitVec 32 := L.l4
                                let s223 : BitVec 32 := L.l3
                                let s224 : BitVec 32 := s223 + (1048756#32)
                                bind (loadI32 .i32Load8_u 0 s224) fun (s225 : BitVec 32) =>
                                let s226 : BitVec 32 := s222 + s225
                                let L := L.set_l4 s226
                                let s227 : BitVec 32 := L.l5
                                let s228 : BitVec 32 := s226 + s227
                                let L := L.set_l5 s228
                                let s229 : BitVec 32 := L.l3
                                let s230 : BitVec 32 := s229 + (1#32)
                                let L := L.set_l3 s230
                                pure (.br 0 L)) fun L =>
                            pure (.fall L))) fun L =>
                        let s231 : BitVec 32 := L.l4
                        let s232 : BitVec 32 := s231 + (4294901775#32)
                        let s233 : BitVec 32 := L.l4
                        let s234 : BitVec 32 := L.l4
                        let s235 : BitVec 32 := bool32 ((65520#32).ult s234)
                        let s236 : BitVec 32 := if s235 != 0#32 then s232 else s233
                        let L := L.set_l11 s236
                        let s237 : BitVec 32 := L.l5
                        bind (num (Numeric.remU s237 (65521#32))) fun (s238 : BitVec 32) =>
                        let L := L.set_l5 s238
                        pure (.br 1 L))) fun L =>
                    seq (loop fuel L fun L =>
                        seq (block (
                            seq (block (
                                let s239 : BitVec 32 := L.l2
                                let s240 : BitVec 32 := s239 + (5552#32)
                                let L := L.set_l9 s240
                                let s241 : BitVec 32 := L.l0
                                let s242 : BitVec 32 := bool32 (s241.ult s240)
                                if s242 != 0#32 then pure (.br 0 L) else
                                let L := L.set_l4 (0#32)
                                seq (loop fuel L fun L =>
                                    let s243 : BitVec 32 := L.l4
                                    let s244 : BitVec 32 := bool32 (s243 == (5552#32))
                                    if s244 != 0#32 then pure (.br 2 L) else
                                    let s245 : BitVec 32 := L.l11
                                    let s246 : BitVec 32 := L.l2
                                    let s247 : BitVec 32 := L.l4
                                    let s248 : BitVec 32 := s246 + s247
                                    let L := L.set_l3 s248
                                    let s249 : BitVec 32 := s248 + (1048756#32)
                                    bind (loadI32 .i32Load8_u 0 s249) fun (s250 : BitVec 32) =>
                                    let s251 : BitVec 32 := s245 + s250
                                    let L := L.set_l11 s251
                                    let s252 : BitVec 32 := L.l5
                                    let s253 : BitVec 32 := s251 + s252
                                    let s254 : BitVec 32 := L.l11
                                    let s255 : BitVec 32 := L.l3
                                    let s256 : BitVec 32 := s255 + (1048757#32)
                                    bind (loadI32 .i32Load8_u 0 s256) fun (s257 : BitVec 32) =>
                                    let s258 : BitVec 32 := s254 + s257
                                    let L := L.set_l11 s258
                                    let s259 : BitVec 32 := s253 + s258
                                    let s260 : BitVec 32 := L.l11
                                    let s261 : BitVec 32 := L.l3
                                    let s262 : BitVec 32 := s261 + (1048758#32)
                                    bind (loadI32 .i32Load8_u 0 s262) fun (s263 : BitVec 32) =>
                                    let s264 : BitVec 32 := s260 + s263
                                    let L := L.set_l11 s264
                                    let s265 : BitVec 32 := s259 + s264
                                    let s266 : BitVec 32 := L.l11
                                    let s267 : BitVec 32 := L.l3
                                    let s268 : BitVec 32 := s267 + (1048759#32)
                                    bind (loadI32 .i32Load8_u 0 s268) fun (s269 : BitVec 32) =>
                                    let s270 : BitVec 32 := s266 + s269
                                    let L := L.set_l11 s270
                                    let s271 : BitVec 32 := s265 + s270
                                    let s272 : BitVec 32 := L.l11
                                    let s273 : BitVec 32 := L.l3
                                    let s274 : BitVec 32 := s273 + (1048760#32)
                                    bind (loadI32 .i32Load8_u 0 s274) fun (s275 : BitVec 32) =>
                                    let s276 : BitVec 32 := s272 + s275
                                    let L := L.set_l11 s276
                                    let s277 : BitVec 32 := s271 + s276
                                    let s278 : BitVec 32 := L.l11
                                    let s279 : BitVec 32 := L.l3
                                    let s280 : BitVec 32 := s279 + (1048761#32)
                                    bind (loadI32 .i32Load8_u 0 s280) fun (s281 : BitVec 32) =>
                                    let s282 : BitVec 32 := s278 + s281
                                    let L := L.set_l11 s282
                                    let s283 : BitVec 32 := s277 + s282
                                    let s284 : BitVec 32 := L.l11
                                    let s285 : BitVec 32 := L.l3
                                    let s286 : BitVec 32 := s285 + (1048762#32)
                                    bind (loadI32 .i32Load8_u 0 s286) fun (s287 : BitVec 32) =>
                                    let s288 : BitVec 32 := s284 + s287
                                    let L := L.set_l11 s288
                                    let s289 : BitVec 32 := s283 + s288
                                    let s290 : BitVec 32 := L.l11
                                    let s291 : BitVec 32 := L.l3
                                    let s292 : BitVec 32 := s291 + (1048763#32)
                                    bind (loadI32 .i32Load8_u 0 s292) fun (s293 : BitVec 32) =>
                                    let s294 : BitVec 32 := s290 + s293
                                    let L := L.set_l11 s294
                                    let s295 : BitVec 32 := s289 + s294
                                    let s296 : BitVec 32 := L.l11
                                    let s297 : BitVec 32 := L.l3
                                    let s298 : BitVec 32 := s297 + (1048764#32)
                                    bind (loadI32 .i32Load8_u 0 s298) fun (s299 : BitVec 32) =>
                                    let s300 : BitVec 32 := s296 + s299
                                    let L := L.set_l11 s300
                                    let s301 : BitVec 32 := s295 + s300
                                    let s302 : BitVec 32 := L.l11
                                    let s303 : BitVec 32 := L.l3
                                    let s304 : BitVec 32 := s303 + (1048765#32)
                                    bind (loadI32 .i32Load8_u 0 s304) fun (s305 : BitVec 32) =>
                                    let s306 : BitVec 32 := s302 + s305
                                    let L := L.set_l11 s306
                                    let s307 : BitVec 32 := s301 + s306
                                    let s308 : BitVec 32 := L.l11
                                    let s309 : BitVec 32 := L.l3
                                    let s310 : BitVec 32 := s309 + (1048766#32)
                                    bind (loadI32 .i32Load8_u 0 s310) fun (s311 : BitVec 32) =>
                                    let s312 : BitVec 32 := s308 + s311
                                    let L := L.set_l11 s312
                                    let s313 : BitVec 32 := s307 + s312
                                    let s314 : BitVec 32 := L.l11
                                    let s315 : BitVec 32 := L.l3
                                    let s316 : BitVec 32 := s315 + (1048767#32)
                                    bind (loadI32 .i32Load8_u 0 s316) fun (s317 : BitVec 32) =>
                                    let s318 : BitVec 32 := s314 + s317
                                    let L := L.set_l11 s318
                                    let s319 : BitVec 32 := s313 + s318
                                    let s320 : BitVec 32 := L.l11
                                    let s321 : BitVec 32 := L.l3
                                    let s322 : BitVec 32 := s321 + (1048768#32)
                                    bind (loadI32 .i32Load8_u 0 s322) fun (s323 : BitVec 32) =>
                                    let s324 : BitVec 32 := s320 + s323
                                    let L := L.set_l11 s324
                                    let s325 : BitVec 32 := s319 + s324
                                    let s326 : BitVec 32 := L.l11
                                    let s327 : BitVec 32 := L.l3
                                    let s328 : BitVec 32 := s327 + (1048769#32)
                                    bind (loadI32 .i32Load8_u 0 s328) fun (s329 : BitVec 32) =>
                                    let s330 : BitVec 32 := s326 + s329
                                    let L := L.set_l11 s330
                                    let s331 : BitVec 32 := s325 + s330
                                    let s332 : BitVec 32 := L.l11
                                    let s333 : BitVec 32 := L.l3
                                    let s334 : BitVec 32 := s333 + (1048770#32)
                                    bind (loadI32 .i32Load8_u 0 s334) fun (s335 : BitVec 32) =>
                                    let s336 : BitVec 32 := s332 + s335
                                    let L := L.set_l11 s336
                                    let s337 : BitVec 32 := s331 + s336
                                    let s338 : BitVec 32 := L.l11
                                    let s339 : BitVec 32 := L.l3
                                    let s340 : BitVec 32 := s339 + (1048771#32)
                                    bind (loadI32 .i32Load8_u 0 s340) fun (s341 : BitVec 32) =>
                                    let s342 : BitVec 32 := s338 + s341
                                    let L := L.set_l11 s342
                                    let s343 : BitVec 32 := s337 + s342
                                    let L := L.set_l5 s343
                                    let s344 : BitVec 32 := L.l4
                                    let s345 : BitVec 32 := s344 + (16#32)
                                    let L := L.set_l4 s345
                                    pure (.br 0 L)) fun L =>
                                pure (.fall L))) fun L =>
                            let s346 : BitVec 32 := L.l2
                            let s347 : BitVec 32 := L.l0
                            let s348 : BitVec 32 := bool32 (s347.ule s346)
                            if s348 != 0#32 then pure (.br 2 L) else
                            seq (loop fuel L fun L =>
                                seq (block (
                                    let s349 : BitVec 32 := L.l2
                                    let s350 : BitVec 32 := s349 + (16#32)
                                    let L := L.set_l3 s350
                                    let s351 : BitVec 32 := L.l0
                                    let s352 : BitVec 32 := bool32 (s350.ule s351)
                                    if s352 != 0#32 then pure (.br 0 L) else
                                    seq (block (
                                        seq (loop fuel L fun L =>
                                            let s353 : BitVec 32 := L.l2
                                            let s354 : BitVec 32 := L.l0
                                            let s355 : BitVec 32 := bool32 (s354.ule s353)
                                            if s355 != 0#32 then pure (.br 1 L) else
                                            let s356 : BitVec 32 := L.l11
                                            let s357 : BitVec 32 := L.l2
                                            let s358 : BitVec 32 := s357 + (1048756#32)
                                            bind (loadI32 .i32Load8_u 0 s358) fun (s359 : BitVec 32) =>
                                            let s360 : BitVec 32 := s356 + s359
                                            let L := L.set_l11 s360
                                            let s361 : BitVec 32 := L.l5
                                            let s362 : BitVec 32 := s360 + s361
                                            let L := L.set_l5 s362
                                            let s363 : BitVec 32 := L.l2
                                            let s364 : BitVec 32 := s363 + (1#32)
                                            let L := L.set_l2 s364
                                            pure (.br 0 L)) fun L =>
                                        pure (.fall L))) fun L =>
                                    let s365 : BitVec 32 := L.l5
                                    bind (num (Numeric.remU s365 (65521#32))) fun (s366 : BitVec 32) =>
                                    let L := L.set_l5 s366
                                    let s367 : BitVec 32 := L.l11
                                    bind (num (Numeric.remU s367 (65521#32))) fun (s368 : BitVec 32) =>
                                    let L := L.set_l11 s368
                                    pure (.br 4 L))) fun L =>
                                let s369 : BitVec 32 := L.l11
                                let s370 : BitVec 32 := L.l2
                                let s371 : BitVec 32 := s370 + (1048756#32)
                                bind (loadI32 .i32Load8_u 0 s371) fun (s372 : BitVec 32) =>
                                let s373 : BitVec 32 := s369 + s372
                                let L := L.set_l4 s373
                                let s374 : BitVec 32 := L.l5
                                let s375 : BitVec 32 := s373 + s374
                                let s376 : BitVec 32 := L.l4
                                let s377 : BitVec 32 := L.l2
                                let s378 : BitVec 32 := s377 + (1048757#32)
                                bind (loadI32 .i32Load8_u 0 s378) fun (s379 : BitVec 32) =>
                                let s380 : BitVec 32 := s376 + s379
                                let L := L.set_l4 s380
                                let s381 : BitVec 32 := s375 + s380
                                let s382 : BitVec 32 := L.l4
                                let s383 : BitVec 32 := L.l2
                                let s384 : BitVec 32 := s383 + (1048758#32)
                                bind (loadI32 .i32Load8_u 0 s384) fun (s385 : BitVec 32) =>
                                let s386 : BitVec 32 := s382 + s385
                                let L := L.set_l4 s386
                                let s387 : BitVec 32 := s381 + s386
                                let s388 : BitVec 32 := L.l4
                                let s389 : BitVec 32 := L.l2
                                let s390 : BitVec 32 := s389 + (1048759#32)
                                bind (loadI32 .i32Load8_u 0 s390) fun (s391 : BitVec 32) =>
                                let s392 : BitVec 32 := s388 + s391
                                let L := L.set_l4 s392
                                let s393 : BitVec 32 := s387 + s392
                                let s394 : BitVec 32 := L.l4
                                let s395 : BitVec 32 := L.l2
                                let s396 : BitVec 32 := s395 + (1048760#32)
                                bind (loadI32 .i32Load8_u 0 s396) fun (s397 : BitVec 32) =>
                                let s398 : BitVec 32 := s394 + s397
                                let L := L.set_l4 s398
                                let s399 : BitVec 32 := s393 + s398
                                let s400 : BitVec 32 := L.l4
                                let s401 : BitVec 32 := L.l2
                                let s402 : BitVec 32 := s401 + (1048761#32)
                                bind (loadI32 .i32Load8_u 0 s402) fun (s403 : BitVec 32) =>
                                let s404 : BitVec 32 := s400 + s403
                                let L := L.set_l4 s404
                                let s405 : BitVec 32 := s399 + s404
                                let s406 : BitVec 32 := L.l4
                                let s407 : BitVec 32 := L.l2
                                let s408 : BitVec 32 := s407 + (1048762#32)
                                bind (loadI32 .i32Load8_u 0 s408) fun (s409 : BitVec 32) =>
                                let s410 : BitVec 32 := s406 + s409
                                let L := L.set_l4 s410
                                let s411 : BitVec 32 := s405 + s410
                                let s412 : BitVec 32 := L.l4
                                let s413 : BitVec 32 := L.l2
                                let s414 : BitVec 32 := s413 + (1048763#32)
                                bind (loadI32 .i32Load8_u 0 s414) fun (s415 : BitVec 32) =>
                                let s416 : BitVec 32 := s412 + s415
                                let L := L.set_l4 s416
                                let s417 : BitVec 32 := s411 + s416
                                let s418 : BitVec 32 := L.l4
                                let s419 : BitVec 32 := L.l2
                                let s420 : BitVec 32 := s419 + (1048764#32)
                                bind (loadI32 .i32Load8_u 0 s420) fun (s421 : BitVec 32) =>
                                let s422 : BitVec 32 := s418 + s421
                                let L := L.set_l4 s422
                                let s423 : BitVec 32 := s417 + s422
                                let s424 : BitVec 32 := L.l4
                                let s425 : BitVec 32 := L.l2
                                let s426 : BitVec 32 := s425 + (1048765#32)
                                bind (loadI32 .i32Load8_u 0 s426) fun (s427 : BitVec 32) =>
                                let s428 : BitVec 32 := s424 + s427
                                let L := L.set_l4 s428
                                let s429 : BitVec 32 := s423 + s428
                                let s430 : BitVec 32 := L.l4
                                let s431 : BitVec 32 := L.l2
                                let s432 : BitVec 32 := s431 + (1048766#32)
                                bind (loadI32 .i32Load8_u 0 s432) fun (s433 : BitVec 32) =>
                                let s434 : BitVec 32 := s430 + s433
                                let L := L.set_l4 s434
                                let s435 : BitVec 32 := s429 + s434
                                let s436 : BitVec 32 := L.l4
                                let s437 : BitVec 32 := L.l2
                                let s438 : BitVec 32 := s437 + (1048767#32)
                                bind (loadI32 .i32Load8_u 0 s438) fun (s439 : BitVec 32) =>
                                let s440 : BitVec 32 := s436 + s439
                                let L := L.set_l4 s440
                                let s441 : BitVec 32 := s435 + s440
                                let s442 : BitVec 32 := L.l4
                                let s443 : BitVec 32 := L.l2
                                let s444 : BitVec 32 := s443 + (1048768#32)
                                bind (loadI32 .i32Load8_u 0 s444) fun (s445 : BitVec 32) =>
                                let s446 : BitVec 32 := s442 + s445
                                let L := L.set_l4 s446
                                let s447 : BitVec 32 := s441 + s446
                                let s448 : BitVec 32 := L.l4
                                let s449 : BitVec 32 := L.l2
                                let s450 : BitVec 32 := s449 + (1048769#32)
                                bind (loadI32 .i32Load8_u 0 s450) fun (s451 : BitVec 32) =>
                                let s452 : BitVec 32 := s448 + s451
                                let L := L.set_l4 s452
                                let s453 : BitVec 32 := s447 + s452
                                let s454 : BitVec 32 := L.l4
                                let s455 : BitVec 32 := L.l2
                                let s456 : BitVec 32 := s455 + (1048770#32)
                                bind (loadI32 .i32Load8_u 0 s456) fun (s457 : BitVec 32) =>
                                let s458 : BitVec 32 := s454 + s457
                                let L := L.set_l4 s458
                                let s459 : BitVec 32 := s453 + s458
                                let s460 : BitVec 32 := L.l4
                                let s461 : BitVec 32 := L.l2
                                let s462 : BitVec 32 := s461 + (1048771#32)
                                bind (loadI32 .i32Load8_u 0 s462) fun (s463 : BitVec 32) =>
                                let s464 : BitVec 32 := s460 + s463
                                let L := L.set_l11 s464
                                let s465 : BitVec 32 := s459 + s464
                                let L := L.set_l5 s465
                                let s466 : BitVec 32 := L.l3
                                let L := L.set_l2 s466
                                pure (.br 0 L)) fun L =>
                            pure (.fall L))) fun L =>
                        let s467 : BitVec 32 := L.l5
                        bind (num (Numeric.remU s467 (65521#32))) fun (s468 : BitVec 32) =>
                        let L := L.set_l5 s468
                        let s469 : BitVec 32 := L.l11
                        bind (num (Numeric.remU s469 (65521#32))) fun (s470 : BitVec 32) =>
                        let L := L.set_l11 s470
                        let s471 : BitVec 32 := L.l9
                        let L := L.set_l2 s471
                        pure (.br 0 L)) fun L =>
                    pure (.fall L))) fun L =>
                let s472 : BitVec 32 := L.l6
                let s473 : BitVec 32 := s472 + (9437366#32)
                let s474 : BitVec 32 := L.l11
                let s475 : BitVec 32 := s474 >>> ((8#32).toNat % 32)
                bind (storeI32 .i32Store8 0 s473 s475) fun () =>
                let s476 : BitVec 32 := L.l6
                let s477 : BitVec 32 := s476 + (9437367#32)
                let s478 : BitVec 32 := L.l11
                bind (storeI32 .i32Store8 0 s477 s478) fun () =>
                let s479 : BitVec 32 := L.l6
                let s480 : BitVec 32 := s479 + (9437365#32)
                let s481 : BitVec 32 := L.l11
                let s482 : BitVec 32 := L.l5
                let s483 : BitVec 32 := s482 <<< ((16#32).toNat % 32)
                let s484 : BitVec 32 := s481 ||| s483
                let L := L.set_l3 s484
                let s485 : BitVec 32 := s484 >>> ((16#32).toNat % 32)
                bind (storeI32 .i32Store8 0 s480 s485) fun () =>
                let s486 : BitVec 32 := L.l6
                let s487 : BitVec 32 := s486 + (9437364#32)
                let s488 : BitVec 32 := L.l3
                let s489 : BitVec 32 := s488 >>> ((24#32).toNat % 32)
                bind (storeI32 .i32Store8 0 s487 s489) fun () =>
                let s490 : BitVec 32 := L.l1
                let s491 : BitVec 32 := s490 + (32#32)
                bind (modifyGlobals fun g => { g with g0 := s491 }) fun () =>
                let s492 : BitVec 64 := (9437364#32).zeroExtend 64
                let s493 : BitVec 64 := s492 &&& (2147483647#64)
                let s494 : BitVec 64 := s493 <<< ((32#64).toNat % 64)
                let s495 : BitVec 32 := L.l6
                let s496 : BitVec 32 := s495 + (4#32)
                let s497 : BitVec 64 := s496.zeroExtend 64
                let s498 : BitVec 64 := s494 ||| s497
                pure (.br 3 (L.set_r0 s498)))) fun L =>
            let s499 : BitVec 32 := L.l1
            let s500 : BitVec 32 := s499 + (28#32)
            let s501 : BitVec 32 := L.l2
            let s502 : BitVec 32 := s501 + (1048756#32)
            bind (loadI32 .i32Load8_u 0 s502) fun (s503 : BitVec 32) =>
            bind (f6 fuel s500 s503) fun () =>
            let s504 : BitVec 32 := L.l1
            let s505 : BitVec 32 := L.l1
            bind (loadI32 .i32Load16_u 28 s505) fun (s506 : BitVec 32) =>
            let s507 : BitVec 32 := L.l1
            bind (loadI32 .i32Load8_u 30 s507) fun (s508 : BitVec 32) =>
            let s509 : BitVec 32 := s508 &&& (31#32)
            bind (f4 fuel s504 s506 s509) fun (s510 : BitVec 32) =>
            let s511 : BitVec 32 := s510 &&& (1#32)
            let s512 : BitVec 32 := bool32 (s511 == 0#32)
            if s512 != 0#32 then pure (.br 1 L) else
            let s513 : BitVec 32 := L.l0
            let s514 : BitVec 32 := L.l2
            bind (f8 fuel s513 s514) fun () =>
            let s515 : BitVec 32 := L.l2
            let s516 : BitVec 32 := s515 + (1#32)
            let L := L.set_l2 s516
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    trap .explicitUnreachable)) fun e =>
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
  | 4, [.i32 a0, .i32 a1, .i32 a2] => do let r ← f4 fuel a0 a1 a2; pure [.i32 r]
  | 5, [.i32 a0] => do let r ← f5 fuel a0; pure [.i32 r]
  | 6, [.i32 a0, .i32 a1] => do f6 fuel a0 a1; pure []
  | 7, [.i32 a0, .i32 a1] => do let r ← f7 fuel a0 a1; pure [.i32 r]
  | 8, [.i32 a0, .i32 a1] => do f8 fuel a0 a1; pure []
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

end QipGen.ZlibCompressFixedHuffman

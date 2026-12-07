import QipWasm.Gen.Runtime

/-!
# Generated from `image/bmp/bmp-double.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.BmpDouble

open QipWasm QipWasm.Gen

/-- Mutable globals (immutable globals are inlined as constants). -/
structure Globals where
  g0 : BitVec 32 := (65536#32)

abbrev M := Gen.M Globals

/-- Locals of Wasm function 0. -/
structure F0 where
  r0 : BitVec 32 := 0#32

@[inline] def F0.set_r0 (L : F0) (v : BitVec 32) : F0 := { L with r0 := v }

/-- Wasm function 0 (export `input_ptr`). -/
def f0 (fuel : Nat) : M (BitVec 32) :=
  let L : F0 := {}
  bind (block (
    pure (.fall (L.set_r0 (65568#32))))) fun e =>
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
    pure (.fall (L.set_r0 (33554432#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3 (export `input_content_type_ptr`). -/
def f3 (fuel : Nat) : M (BitVec 32) :=
  let L : F3 := {}
  bind (block (
    pure (.fall (L.set_r0 (65536#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_r0 (L : F4) (v : BitVec 32) : F4 := { L with r0 := v }

/-- Wasm function 4 (export `input_content_type_size`). -/
def f4 (fuel : Nat) : M (BitVec 32) :=
  let L : F4 := {}
  bind (block (
    pure (.fall (L.set_r0 (9#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 5. -/
structure F5 where
  r0 : BitVec 32 := 0#32

@[inline] def F5.set_r0 (L : F5) (v : BitVec 32) : F5 := { L with r0 := v }

/-- Wasm function 5 (export `output_content_type_ptr`). -/
def f5 (fuel : Nat) : M (BitVec 32) :=
  let L : F5 := {}
  bind (block (
    pure (.fall (L.set_r0 (65546#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 6. -/
structure F6 where
  r0 : BitVec 32 := 0#32

@[inline] def F6.set_r0 (L : F6) (v : BitVec 32) : F6 := { L with r0 := v }

/-- Wasm function 6 (export `output_content_type_size`). -/
def f6 (fuel : Nat) : M (BitVec 32) :=
  let L : F6 := {}
  bind (block (
    pure (.fall (L.set_r0 (9#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 7. -/
structure F7 where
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
  l13 : BitVec 64 := 0#64
  l14 : BitVec 32 := 0#32
  l15 : BitVec 32 := 0#32
  l16 : BitVec 64 := 0#64
  l17 : BitVec 32 := 0#32
  l18 : BitVec 32 := 0#32
  l19 : BitVec 32 := 0#32
  l20 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F7.set_l0 (L : F7) (v : BitVec 32) : F7 := { L with l0 := v }
@[inline] def F7.set_l1 (L : F7) (v : BitVec 32) : F7 := { L with l1 := v }
@[inline] def F7.set_l2 (L : F7) (v : BitVec 32) : F7 := { L with l2 := v }
@[inline] def F7.set_l3 (L : F7) (v : BitVec 32) : F7 := { L with l3 := v }
@[inline] def F7.set_l4 (L : F7) (v : BitVec 32) : F7 := { L with l4 := v }
@[inline] def F7.set_l5 (L : F7) (v : BitVec 32) : F7 := { L with l5 := v }
@[inline] def F7.set_l6 (L : F7) (v : BitVec 32) : F7 := { L with l6 := v }
@[inline] def F7.set_l7 (L : F7) (v : BitVec 32) : F7 := { L with l7 := v }
@[inline] def F7.set_l8 (L : F7) (v : BitVec 32) : F7 := { L with l8 := v }
@[inline] def F7.set_l9 (L : F7) (v : BitVec 32) : F7 := { L with l9 := v }
@[inline] def F7.set_l10 (L : F7) (v : BitVec 32) : F7 := { L with l10 := v }
@[inline] def F7.set_l11 (L : F7) (v : BitVec 32) : F7 := { L with l11 := v }
@[inline] def F7.set_l12 (L : F7) (v : BitVec 32) : F7 := { L with l12 := v }
@[inline] def F7.set_l13 (L : F7) (v : BitVec 64) : F7 := { L with l13 := v }
@[inline] def F7.set_l14 (L : F7) (v : BitVec 32) : F7 := { L with l14 := v }
@[inline] def F7.set_l15 (L : F7) (v : BitVec 32) : F7 := { L with l15 := v }
@[inline] def F7.set_l16 (L : F7) (v : BitVec 64) : F7 := { L with l16 := v }
@[inline] def F7.set_l17 (L : F7) (v : BitVec 32) : F7 := { L with l17 := v }
@[inline] def F7.set_l18 (L : F7) (v : BitVec 32) : F7 := { L with l18 := v }
@[inline] def F7.set_l19 (L : F7) (v : BitVec 32) : F7 := { L with l19 := v }
@[inline] def F7.set_l20 (L : F7) (v : BitVec 32) : F7 := { L with l20 := v }
@[inline] def F7.set_r0 (L : F7) (v : BitVec 64) : F7 := { L with r0 := v }

/-- Wasm function 7 (export `render`). -/
def f7 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F7 := { l0 := l0 }
  bind (block (
    seq (block (
        let s0 : BitVec 32 := L.l0
        let s1 : BitVec 32 := bool32 ((53#32).ult s0)
        if s1 != 0#32 then pure (.br 0 L) else
        let s2 : BitVec 64 := (8454176#32).zeroExtend 64
        let s3 : BitVec 64 := s2 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s3)))) fun L =>
    seq (block (
        seq (block (
            bind (loadI32 .i32Load8_u 65568 (0#32)) fun (s4 : BitVec 32) =>
            let s5 : BitVec 32 := bool32 (s4 != (66#32))
            if s5 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load8_u 65569 (0#32)) fun (s6 : BitVec 32) =>
            let s7 : BitVec 32 := s6 &&& (255#32)
            let s8 : BitVec 32 := bool32 (s7 == (77#32))
            if s8 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s9 : BitVec 64 := (8454176#32).zeroExtend 64
        let s10 : BitVec 64 := s9 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s10)))) fun L =>
    seq (block (
        seq (block (
            bind (loadI32 .i32Load 65578 (0#32)) fun (s11 : BitVec 32) =>
            let L := L.set_l1 s11
            let s12 : BitVec 32 := bool32 (s11.ult (54#32))
            if s12 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load 65582 (0#32)) fun (s13 : BitVec 32) =>
            let s14 : BitVec 32 := bool32 ((39#32).ult s13)
            if s14 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s15 : BitVec 64 := (8454176#32).zeroExtend 64
        let s16 : BitVec 64 := s15 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s16)))) fun L =>
    seq (block (
        seq (block (
            bind (loadI32 .i32Load16_u 65594 (0#32)) fun (s17 : BitVec 32) =>
            let s18 : BitVec 32 := bool32 (s17 != (1#32))
            if s18 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load16_u 65596 (0#32)) fun (s19 : BitVec 32) =>
            let s20 : BitVec 32 := s19 &&& (65535#32)
            let s21 : BitVec 32 := bool32 (s20 != (32#32))
            if s21 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load 65598 (0#32)) fun (s22 : BitVec 32) =>
            let s23 : BitVec 32 := bool32 (s22 == 0#32)
            if s23 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s24 : BitVec 64 := (8454176#32).zeroExtend 64
        let s25 : BitVec 64 := s24 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s25)))) fun L =>
    seq (block (
        seq (block (
            bind (loadI32 .i32Load8_u 65589 (0#32)) fun (s26 : BitVec 32) =>
            let s27 : BitVec 32 := s26 <<< ((24#32).toNat % 32)
            let L := L.set_l2 s27
            bind (loadI32 .i32Load8_u 65588 (0#32)) fun (s28 : BitVec 32) =>
            let s29 : BitVec 32 := s28 <<< ((16#32).toNat % 32)
            let L := L.set_l3 s29
            let s30 : BitVec 32 := s27 ||| s29
            let L := L.set_l4 s30
            bind (loadI32 .i32Load8_u 65587 (0#32)) fun (s31 : BitVec 32) =>
            let s32 : BitVec 32 := s31 <<< ((8#32).toNat % 32)
            let L := L.set_l5 s32
            bind (loadI32 .i32Load8_u 65586 (0#32)) fun (s33 : BitVec 32) =>
            let L := L.set_l6 s33
            let s34 : BitVec 32 := s32 ||| s33
            let L := L.set_l7 s34
            let s35 : BitVec 32 := s30 ||| s34
            let L := L.set_l8 s35
            let s36 : BitVec 32 := bool32 (s35.slt (1#32))
            if s36 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load16_u 65590 (0#32)) fun (s37 : BitVec 32) =>
            bind (loadI32 .i32Load8_u 65592 (0#32)) fun (s38 : BitVec 32) =>
            let s39 : BitVec 32 := s38 <<< ((16#32).toNat % 32)
            let s40 : BitVec 32 := s37 ||| s39
            bind (loadI32 .i32Load8_u 65593 (0#32)) fun (s41 : BitVec 32) =>
            let s42 : BitVec 32 := s41 <<< ((24#32).toNat % 32)
            let L := L.set_l9 s42
            let s43 : BitVec 32 := s40 ||| s42
            let L := L.set_l10 s43
            if s43 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s44 : BitVec 64 := (8454176#32).zeroExtend 64
        let s45 : BitVec 64 := s44 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s45)))) fun L =>
    seq (block (
        let s46 : BitVec 32 := L.l10
        let s47 : BitVec 32 := L.l10
        let s48 : BitVec 32 := (0#32) - s47
        let s49 : BitVec 32 := L.l9
        let s50 : BitVec 32 := bool32 ((4294967295#32).slt s49)
        let s51 : BitVec 32 := if s50 != 0#32 then s46 else s48
        let L := L.set_l11 s51
        let s52 : BitVec 64 := s51.zeroExtend 64
        let s53 : BitVec 32 := L.l8
        let s54 : BitVec 32 := s53 <<< ((2#32).toNat % 32)
        let L := L.set_l12 s54
        let s55 : BitVec 64 := s54.zeroExtend 64
        let s56 : BitVec 64 := s52 * s55
        let s57 : BitVec 32 := L.l1
        let s58 : BitVec 64 := s57.zeroExtend 64
        let L := L.set_l13 s58
        let s59 : BitVec 64 := s56 + s58
        let s60 : BitVec 32 := L.l0
        let s61 : BitVec 64 := s60.zeroExtend 64
        let s62 : BitVec 32 := bool32 (s59.ule s61)
        if s62 != 0#32 then pure (.br 0 L) else
        let s63 : BitVec 64 := (8454176#32).zeroExtend 64
        let s64 : BitVec 64 := s63 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s64)))) fun L =>
    seq (block (
        let s65 : BitVec 32 := L.l11
        let s66 : BitVec 32 := s65 <<< ((1#32).toNat % 32)
        let L := L.set_l14 s66
        let s67 : BitVec 64 := s66.zeroExtend 64
        let s68 : BitVec 32 := L.l8
        let s69 : BitVec 32 := s68 <<< ((3#32).toNat % 32)
        let L := L.set_l15 s69
        let s70 : BitVec 64 := s69.zeroExtend 64
        let s71 : BitVec 64 := s67 * s70
        let L := L.set_l16 s71
        let s72 : BitVec 64 := L.l13
        let s73 : BitVec 64 := s71 + s72
        let L := L.set_l13 s73
        let s74 : BitVec 32 := bool32 ((33554432#64).ult s73)
        if s74 != 0#32 then pure (.br 0 L) else
        let L := L.set_l0 (0#32)
        seq (loop fuel L fun L =>
            let s75 : BitVec 32 := L.l0
            let s76 : BitVec 32 := s75 + (8454176#32)
            let s77 : BitVec 32 := L.l0
            let s78 : BitVec 32 := s77 + (65568#32)
            bind (loadI32 .i32Load8_u 0 s78) fun (s79 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s76 s79) fun () =>
            let s80 : BitVec 32 := L.l1
            let s81 : BitVec 32 := L.l0
            let s82 : BitVec 32 := s81 + (1#32)
            let L := L.set_l0 s82
            let s83 : BitVec 32 := bool32 (s80 != s82)
            if s83 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        let L := L.set_l17 (0#32)
        let s84 : BitVec 64 := L.l16
        bind (storeI64 .i64Store8 8454210 (0#32) s84) fun () =>
        let s85 : BitVec 64 := L.l13
        bind (storeI64 .i64Store8 8454178 (0#32) s85) fun () =>
        let s86 : BitVec 64 := L.l16
        let s87 : BitVec 64 := s86 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 8454213 (0#32) s87) fun () =>
        let s88 : BitVec 64 := L.l16
        let s89 : BitVec 64 := s88 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 8454212 (0#32) s89) fun () =>
        let s90 : BitVec 64 := L.l16
        let s91 : BitVec 64 := s90 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 8454211 (0#32) s91) fun () =>
        let s92 : BitVec 32 := L.l4
        let s93 : BitVec 32 := s92 >>> ((23#32).toNat % 32)
        bind (storeI32 .i32Store8 8454197 (0#32) s93) fun () =>
        let s94 : BitVec 32 := L.l8
        let s95 : BitVec 32 := s94 >>> ((15#32).toNat % 32)
        bind (storeI32 .i32Store8 8454196 (0#32) s95) fun () =>
        let s96 : BitVec 32 := L.l7
        let s97 : BitVec 32 := s96 >>> ((7#32).toNat % 32)
        bind (storeI32 .i32Store8 8454195 (0#32) s97) fun () =>
        let s98 : BitVec 32 := L.l6
        let s99 : BitVec 32 := s98 <<< ((1#32).toNat % 32)
        bind (storeI32 .i32Store8 8454194 (0#32) s99) fun () =>
        let s100 : BitVec 64 := L.l13
        let s101 : BitVec 64 := s100 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 8454181 (0#32) s101) fun () =>
        let s102 : BitVec 64 := L.l13
        let s103 : BitVec 64 := s102 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 8454180 (0#32) s103) fun () =>
        let s104 : BitVec 64 := L.l13
        let s105 : BitVec 64 := s104 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 8454179 (0#32) s105) fun () =>
        let s106 : BitVec 32 := L.l14
        let s107 : BitVec 32 := L.l14
        let s108 : BitVec 32 := (0#32) - s107
        let s109 : BitVec 32 := L.l9
        let s110 : BitVec 32 := bool32 ((4294967295#32).slt s109)
        let L := L.set_l7 s110
        let s111 : BitVec 32 := if s110 != 0#32 then s106 else s108
        let L := L.set_l0 s111
        bind (storeI32 .i32Store8 8454198 (0#32) s111) fun () =>
        let s112 : BitVec 32 := L.l0
        let s113 : BitVec 32 := s112 >>> ((24#32).toNat % 32)
        bind (storeI32 .i32Store8 8454201 (0#32) s113) fun () =>
        let s114 : BitVec 32 := L.l0
        let s115 : BitVec 32 := s114 >>> ((16#32).toNat % 32)
        bind (storeI32 .i32Store8 8454200 (0#32) s115) fun () =>
        let s116 : BitVec 32 := L.l0
        let s117 : BitVec 32 := s116 >>> ((8#32).toNat % 32)
        bind (storeI32 .i32Store8 8454199 (0#32) s117) fun () =>
        let s118 : BitVec 32 := L.l11
        let s119 : BitVec 32 := L.l11
        let s120 : BitVec 32 := bool32 ((1#32).ult s119)
        let s121 : BitVec 32 := if s120 != 0#32 then s118 else (1#32)
        let L := L.set_l18 s121
        let s122 : BitVec 32 := L.l1
        let s123 : BitVec 32 := s122 + (8454176#32)
        let L := L.set_l11 s123
        let s124 : BitVec 32 := L.l1
        let s125 : BitVec 32 := s124 + (65568#32)
        let L := L.set_l19 s125
        let s126 : BitVec 32 := L.l2
        let s127 : BitVec 32 := L.l3
        let s128 : BitVec 32 := s126 + s127
        let s129 : BitVec 32 := L.l5
        let s130 : BitVec 32 := s128 + s129
        let s131 : BitVec 32 := L.l6
        let s132 : BitVec 32 := s130 + s131
        let L := L.set_l20 s132
        seq (loop fuel L fun L =>
            seq (block (
                let s133 : BitVec 32 := L.l8
                let s134 : BitVec 32 := bool32 (s133 == 0#32)
                if s134 != 0#32 then pure (.br 0 L) else
                let s135 : BitVec 32 := L.l11
                let s136 : BitVec 32 := L.l17
                let s137 : BitVec 32 := s136 <<< ((1#32).toNat % 32)
                let L := L.set_l1 s137
                let s138 : BitVec 32 := s137 ^^^ (4294967294#32)
                let s139 : BitVec 32 := L.l14
                let s140 : BitVec 32 := s138 + s139
                let s141 : BitVec 32 := L.l1
                let s142 : BitVec 32 := s141 ||| (1#32)
                let s143 : BitVec 32 := L.l7
                let s144 : BitVec 32 := if s143 != 0#32 then s140 else s142
                let s145 : BitVec 32 := L.l15
                let s146 : BitVec 32 := s144 * s145
                let s147 : BitVec 32 := s135 + s146
                let L := L.set_l0 s147
                let s148 : BitVec 32 := L.l11
                let s149 : BitVec 32 := L.l14
                let s150 : BitVec 32 := L.l1
                let s151 : BitVec 32 := s150 ^^^ (4294967295#32)
                let s152 : BitVec 32 := s149 + s151
                let s153 : BitVec 32 := L.l1
                let s154 : BitVec 32 := L.l7
                let s155 : BitVec 32 := if s154 != 0#32 then s152 else s153
                let s156 : BitVec 32 := L.l15
                let s157 : BitVec 32 := s155 * s156
                let s158 : BitVec 32 := s148 + s157
                let L := L.set_l1 s158
                let s159 : BitVec 32 := L.l19
                let s160 : BitVec 32 := L.l10
                let s161 : BitVec 32 := L.l17
                let s162 : BitVec 32 := s161 ^^^ (4294967295#32)
                let s163 : BitVec 32 := s160 + s162
                let s164 : BitVec 32 := L.l17
                let s165 : BitVec 32 := L.l7
                let s166 : BitVec 32 := if s165 != 0#32 then s163 else s164
                let s167 : BitVec 32 := L.l12
                let s168 : BitVec 32 := s166 * s167
                let s169 : BitVec 32 := s159 + s168
                let L := L.set_l9 s169
                let s170 : BitVec 32 := L.l20
                let L := L.set_l5 s170
                seq (loop fuel L fun L =>
                    let s171 : BitVec 32 := L.l1
                    let s172 : BitVec 32 := L.l9
                    bind (loadI32 .i32Load8_u 0 s172) fun (s173 : BitVec 32) =>
                    let L := L.set_l6 s173
                    bind (storeI32 .i32Store8 0 s171 s173) fun () =>
                    let s174 : BitVec 32 := L.l1
                    let s175 : BitVec 32 := s174 + (4#32)
                    let s176 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s175 s176) fun () =>
                    let s177 : BitVec 32 := L.l1
                    let s178 : BitVec 32 := s177 + (1#32)
                    let s179 : BitVec 32 := L.l9
                    let s180 : BitVec 32 := s179 + (1#32)
                    bind (loadI32 .i32Load8_u 0 s180) fun (s181 : BitVec 32) =>
                    let L := L.set_l2 s181
                    bind (storeI32 .i32Store8 0 s178 s181) fun () =>
                    let s182 : BitVec 32 := L.l1
                    let s183 : BitVec 32 := s182 + (2#32)
                    let s184 : BitVec 32 := L.l9
                    let s185 : BitVec 32 := s184 + (2#32)
                    bind (loadI32 .i32Load8_u 0 s185) fun (s186 : BitVec 32) =>
                    let L := L.set_l3 s186
                    bind (storeI32 .i32Store8 0 s183 s186) fun () =>
                    let s187 : BitVec 32 := L.l1
                    let s188 : BitVec 32 := s187 + (7#32)
                    let s189 : BitVec 32 := L.l9
                    let s190 : BitVec 32 := s189 + (3#32)
                    bind (loadI32 .i32Load8_u 0 s190) fun (s191 : BitVec 32) =>
                    let L := L.set_l4 s191
                    bind (storeI32 .i32Store8 0 s188 s191) fun () =>
                    let s192 : BitVec 32 := L.l1
                    let s193 : BitVec 32 := s192 + (6#32)
                    let s194 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s193 s194) fun () =>
                    let s195 : BitVec 32 := L.l1
                    let s196 : BitVec 32 := s195 + (5#32)
                    let s197 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s196 s197) fun () =>
                    let s198 : BitVec 32 := L.l1
                    let s199 : BitVec 32 := s198 + (3#32)
                    let s200 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s199 s200) fun () =>
                    let s201 : BitVec 32 := L.l0
                    let s202 : BitVec 32 := s201 + (7#32)
                    let s203 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s202 s203) fun () =>
                    let s204 : BitVec 32 := L.l0
                    let s205 : BitVec 32 := s204 + (6#32)
                    let s206 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s205 s206) fun () =>
                    let s207 : BitVec 32 := L.l0
                    let s208 : BitVec 32 := s207 + (5#32)
                    let s209 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s208 s209) fun () =>
                    let s210 : BitVec 32 := L.l0
                    let s211 : BitVec 32 := s210 + (4#32)
                    let s212 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s211 s212) fun () =>
                    let s213 : BitVec 32 := L.l0
                    let s214 : BitVec 32 := s213 + (3#32)
                    let s215 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s214 s215) fun () =>
                    let s216 : BitVec 32 := L.l0
                    let s217 : BitVec 32 := s216 + (2#32)
                    let s218 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s217 s218) fun () =>
                    let s219 : BitVec 32 := L.l0
                    let s220 : BitVec 32 := s219 + (1#32)
                    let s221 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s220 s221) fun () =>
                    let s222 : BitVec 32 := L.l0
                    let s223 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s222 s223) fun () =>
                    let s224 : BitVec 32 := L.l0
                    let s225 : BitVec 32 := s224 + (8#32)
                    let L := L.set_l0 s225
                    let s226 : BitVec 32 := L.l1
                    let s227 : BitVec 32 := s226 + (8#32)
                    let L := L.set_l1 s227
                    let s228 : BitVec 32 := L.l9
                    let s229 : BitVec 32 := s228 + (4#32)
                    let L := L.set_l9 s229
                    let s230 : BitVec 32 := L.l5
                    let s231 : BitVec 32 := s230 + (4294967295#32)
                    let L := L.set_l5 s231
                    if s231 != 0#32 then pure (.br 0 L) else
                    pure (.fall L)) fun L =>
                pure (.fall L))) fun L =>
            let s232 : BitVec 32 := L.l17
            let s233 : BitVec 32 := s232 + (1#32)
            let L := L.set_l17 s233
            let s234 : BitVec 32 := L.l18
            let s235 : BitVec 32 := bool32 (s233 != s234)
            if s235 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        let s236 : BitVec 64 := L.l13
        let s237 : BitVec 64 := (8454176#32).zeroExtend 64
        let s238 : BitVec 64 := s237 <<< ((32#64).toNat % 64)
        let s239 : BitVec 64 := s236 ||| s238
        pure (.br 1 (L.set_r0 s239)))) fun L =>
    let s240 : BitVec 64 := (8454176#32).zeroExtend 64
    let s241 : BitVec 64 := s240 <<< ((32#64).toNat % 64)
    pure (.fall (L.set_r0 s241)))) fun e =>
  pure e.locals.r0

namespace Exports
abbrev input_ptr := @f0
abbrev input_bytes_cap := @f1
abbrev output_bytes_cap := @f2
abbrev input_content_type_ptr := @f3
abbrev input_content_type_size := @f4
abbrev output_content_type_ptr := @f5
abbrev output_content_type_size := @f6
abbrev render := @f7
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
  | 7, [.i32 a0] => do let r ← f7 fuel a0; pure [.i64 r]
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

end QipGen.BmpDouble

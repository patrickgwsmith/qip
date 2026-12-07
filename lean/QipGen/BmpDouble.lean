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
  l13 : BitVec 32 := 0#32
  l14 : BitVec 32 := 0#32
  l15 : BitVec 32 := 0#32
  l16 : BitVec 64 := 0#64
  l17 : BitVec 32 := 0#32
  l18 : BitVec 32 := 0#32
  l19 : BitVec 64 := 0#64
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
@[inline] def F7.set_l13 (L : F7) (v : BitVec 32) : F7 := { L with l13 := v }
@[inline] def F7.set_l14 (L : F7) (v : BitVec 32) : F7 := { L with l14 := v }
@[inline] def F7.set_l15 (L : F7) (v : BitVec 32) : F7 := { L with l15 := v }
@[inline] def F7.set_l16 (L : F7) (v : BitVec 64) : F7 := { L with l16 := v }
@[inline] def F7.set_l17 (L : F7) (v : BitVec 32) : F7 := { L with l17 := v }
@[inline] def F7.set_l18 (L : F7) (v : BitVec 32) : F7 := { L with l18 := v }
@[inline] def F7.set_l19 (L : F7) (v : BitVec 64) : F7 := { L with l19 := v }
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
            bind (loadI32 .i32Load8_u 65587 (0#32)) fun (s26 : BitVec 32) =>
            let s27 : BitVec 32 := s26 <<< ((8#32).toNat % 32)
            let L := L.set_l2 s27
            bind (loadI32 .i32Load8_u 65586 (0#32)) fun (s28 : BitVec 32) =>
            let L := L.set_l3 s28
            let s29 : BitVec 32 := s27 ||| s28
            let L := L.set_l4 s29
            bind (loadI32 .i32Load8_u 65588 (0#32)) fun (s30 : BitVec 32) =>
            let s31 : BitVec 32 := s30 <<< ((16#32).toNat % 32)
            let L := L.set_l5 s31
            let s32 : BitVec 32 := s29 ||| s31
            let L := L.set_l6 s32
            bind (loadI32 .i32Load8_u 65589 (0#32)) fun (s33 : BitVec 32) =>
            let s34 : BitVec 32 := s33 <<< ((24#32).toNat % 32)
            let s35 : BitVec 32 := s32 ||| s34
            let L := L.set_l7 s35
            let s36 : BitVec 32 := bool32 (s35.slt (1#32))
            if s36 != 0#32 then pure (.br 0 L) else
            bind (loadI32 .i32Load8_u 65591 (0#32)) fun (s37 : BitVec 32) =>
            let s38 : BitVec 32 := s37 <<< ((8#32).toNat % 32)
            let L := L.set_l8 s38
            bind (loadI32 .i32Load8_u 65590 (0#32)) fun (s39 : BitVec 32) =>
            let L := L.set_l9 s39
            let s40 : BitVec 32 := s38 ||| s39
            bind (loadI32 .i32Load8_u 65592 (0#32)) fun (s41 : BitVec 32) =>
            let s42 : BitVec 32 := s41 <<< ((16#32).toNat % 32)
            let L := L.set_l10 s42
            let s43 : BitVec 32 := s40 ||| s42
            bind (loadI32 .i32Load8_u 65593 (0#32)) fun (s44 : BitVec 32) =>
            let s45 : BitVec 32 := s44 <<< ((24#32).toNat % 32)
            let L := L.set_l11 s45
            let s46 : BitVec 32 := s43 ||| s45
            let L := L.set_l12 s46
            if s46 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s47 : BitVec 64 := (8454176#32).zeroExtend 64
        let s48 : BitVec 64 := s47 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s48)))) fun L =>
    seq (block (
        seq (block (
            let s49 : BitVec 32 := L.l7
            let s50 : BitVec 32 := bool32 ((2097152#32).ult s49)
            if s50 != 0#32 then pure (.br 0 L) else
            let s51 : BitVec 32 := L.l12
            let s52 : BitVec 32 := L.l12
            let s53 : BitVec 32 := s52.sshiftRight ((31#32).toNat % 32)
            let L := L.set_l13 s53
            let s54 : BitVec 32 := s51 ^^^ s53
            let s55 : BitVec 32 := L.l13
            let s56 : BitVec 32 := s54 - s55
            let L := L.set_l14 s56
            let s57 : BitVec 32 := bool32 (s56.ult (2097153#32))
            if s57 != 0#32 then pure (.br 1 L) else
            pure (.fall L))) fun L =>
        let s58 : BitVec 64 := (8454176#32).zeroExtend 64
        let s59 : BitVec 64 := s58 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s59)))) fun L =>
    seq (block (
        let s60 : BitVec 32 := L.l14
        let s61 : BitVec 64 := s60.zeroExtend 64
        let s62 : BitVec 32 := L.l6
        let s63 : BitVec 32 := s62 <<< ((2#32).toNat % 32)
        let L := L.set_l15 s63
        let s64 : BitVec 64 := s63.zeroExtend 64
        let s65 : BitVec 64 := s61 * s64
        let s66 : BitVec 32 := L.l1
        let s67 : BitVec 64 := s66.zeroExtend 64
        let L := L.set_l16 s67
        let s68 : BitVec 64 := s65 + s67
        let s69 : BitVec 32 := L.l0
        let s70 : BitVec 32 := L.l0
        let s71 : BitVec 32 := bool32 (s70.ult (8388608#32))
        let s72 : BitVec 32 := if s71 != 0#32 then s69 else (8388608#32)
        let s73 : BitVec 64 := s72.zeroExtend 64
        let s74 : BitVec 32 := bool32 (s68.ule s73)
        if s74 != 0#32 then pure (.br 0 L) else
        let s75 : BitVec 64 := (8454176#32).zeroExtend 64
        let s76 : BitVec 64 := s75 <<< ((32#64).toNat % 64)
        pure (.br 1 (L.set_r0 s76)))) fun L =>
    seq (block (
        let s77 : BitVec 32 := L.l14
        let s78 : BitVec 32 := s77 <<< ((1#32).toNat % 32)
        let L := L.set_l17 s78
        let s79 : BitVec 64 := s78.zeroExtend 64
        let s80 : BitVec 32 := L.l6
        let s81 : BitVec 32 := s80 <<< ((3#32).toNat % 32)
        let L := L.set_l18 s81
        let s82 : BitVec 64 := s81.zeroExtend 64
        let s83 : BitVec 64 := s79 * s82
        let L := L.set_l19 s83
        let s84 : BitVec 64 := L.l16
        let s85 : BitVec 64 := s83 + s84
        let L := L.set_l16 s85
        let s86 : BitVec 32 := bool32 ((33554432#64).ult s85)
        if s86 != 0#32 then pure (.br 0 L) else
        let s87 : BitVec 32 := L.l3
        let s88 : BitVec 32 := s87 <<< ((1#32).toNat % 32)
        let L := L.set_l12 s88
        let L := L.set_l0 (0#32)
        seq (loop fuel L fun L =>
            let s89 : BitVec 32 := L.l0
            let s90 : BitVec 32 := s89 + (8454176#32)
            let s91 : BitVec 32 := L.l0
            let s92 : BitVec 32 := s91 + (65568#32)
            bind (loadI32 .i32Load8_u 0 s92) fun (s93 : BitVec 32) =>
            bind (storeI32 .i32Store8 0 s90 s93) fun () =>
            let s94 : BitVec 32 := L.l1
            let s95 : BitVec 32 := L.l0
            let s96 : BitVec 32 := s95 + (1#32)
            let L := L.set_l0 s96
            let s97 : BitVec 32 := bool32 (s94 != s96)
            if s97 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        let L := L.set_l13 (0#32)
        let s98 : BitVec 64 := L.l19
        bind (storeI64 .i64Store8 8454210 (0#32) s98) fun () =>
        let s99 : BitVec 32 := L.l12
        bind (storeI32 .i32Store8 8454194 (0#32) s99) fun () =>
        let s100 : BitVec 64 := L.l16
        bind (storeI64 .i64Store8 8454178 (0#32) s100) fun () =>
        let s101 : BitVec 64 := L.l19
        let s102 : BitVec 64 := s101 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 8454213 (0#32) s102) fun () =>
        let s103 : BitVec 64 := L.l19
        let s104 : BitVec 64 := s103 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 8454212 (0#32) s104) fun () =>
        let s105 : BitVec 64 := L.l19
        let s106 : BitVec 64 := s105 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 8454211 (0#32) s106) fun () =>
        let s107 : BitVec 32 := L.l6
        let s108 : BitVec 32 := s107 >>> ((15#32).toNat % 32)
        bind (storeI32 .i32Store8 8454196 (0#32) s108) fun () =>
        let s109 : BitVec 32 := L.l4
        let s110 : BitVec 32 := s109 >>> ((7#32).toNat % 32)
        bind (storeI32 .i32Store8 8454195 (0#32) s110) fun () =>
        let s111 : BitVec 64 := L.l16
        let s112 : BitVec 64 := s111 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 8454181 (0#32) s112) fun () =>
        let s113 : BitVec 64 := L.l16
        let s114 : BitVec 64 := s113 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 8454180 (0#32) s114) fun () =>
        let s115 : BitVec 64 := L.l16
        let s116 : BitVec 64 := s115 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 8454179 (0#32) s116) fun () =>
        let s117 : BitVec 32 := L.l17
        let s118 : BitVec 32 := (0#32) - s117
        let s119 : BitVec 32 := L.l17
        let s120 : BitVec 32 := L.l11
        let s121 : BitVec 32 := bool32 (s120.slt (0#32))
        let L := L.set_l20 s121
        let s122 : BitVec 32 := if s121 != 0#32 then s118 else s119
        let L := L.set_l0 s122
        bind (storeI32 .i32Store8 8454198 (0#32) s122) fun () =>
        let s123 : BitVec 32 := L.l0
        let s124 : BitVec 32 := s123 >>> ((24#32).toNat % 32)
        bind (storeI32 .i32Store8 8454201 (0#32) s124) fun () =>
        let s125 : BitVec 32 := L.l0
        let s126 : BitVec 32 := s125 >>> ((16#32).toNat % 32)
        bind (storeI32 .i32Store8 8454200 (0#32) s126) fun () =>
        let s127 : BitVec 32 := L.l0
        let s128 : BitVec 32 := s127 >>> ((8#32).toNat % 32)
        bind (storeI32 .i32Store8 8454199 (0#32) s128) fun () =>
        bind (storeI32 .i32Store8 8454197 (0#32) (0#32)) fun () =>
        let s129 : BitVec 32 := L.l11
        let s130 : BitVec 32 := L.l10
        let s131 : BitVec 32 := s129 ||| s130
        let s132 : BitVec 32 := L.l8
        let s133 : BitVec 32 := s131 ||| s132
        let s134 : BitVec 32 := L.l9
        let s135 : BitVec 32 := s133 ||| s134
        let L := L.set_l0 s135
        let s136 : BitVec 32 := L.l0
        let s137 : BitVec 32 := s136.sshiftRight ((31#32).toNat % 32)
        let L := L.set_l0 s137
        let s138 : BitVec 32 := s135 ^^^ s137
        let s139 : BitVec 32 := L.l0
        let s140 : BitVec 32 := s138 - s139
        let L := L.set_l0 s140
        let s141 : BitVec 32 := L.l0
        let s142 : BitVec 32 := bool32 ((1#32).ult s141)
        let s143 : BitVec 32 := if s142 != 0#32 then s140 else (1#32)
        let L := L.set_l8 s143
        let s144 : BitVec 32 := L.l1
        let s145 : BitVec 32 := s144 + (8454176#32)
        let L := L.set_l11 s145
        let s146 : BitVec 32 := L.l1
        let s147 : BitVec 32 := s146 + (65568#32)
        let L := L.set_l9 s147
        let s148 : BitVec 32 := L.l5
        let s149 : BitVec 32 := L.l2
        let s150 : BitVec 32 := s148 + s149
        let s151 : BitVec 32 := L.l3
        let s152 : BitVec 32 := s150 + s151
        let L := L.set_l10 s152
        seq (loop fuel L fun L =>
            seq (block (
                let s153 : BitVec 32 := L.l7
                let s154 : BitVec 32 := bool32 (s153 == 0#32)
                if s154 != 0#32 then pure (.br 0 L) else
                let s155 : BitVec 32 := L.l11
                let s156 : BitVec 32 := L.l13
                let s157 : BitVec 32 := s156 <<< ((1#32).toNat % 32)
                let L := L.set_l1 s157
                let s158 : BitVec 32 := s157 ||| (1#32)
                let s159 : BitVec 32 := L.l1
                let s160 : BitVec 32 := s159 ^^^ (4294967294#32)
                let s161 : BitVec 32 := L.l17
                let s162 : BitVec 32 := s160 + s161
                let s163 : BitVec 32 := L.l20
                let s164 : BitVec 32 := if s163 != 0#32 then s158 else s162
                let s165 : BitVec 32 := L.l18
                let s166 : BitVec 32 := s164 * s165
                let s167 : BitVec 32 := s155 + s166
                let L := L.set_l0 s167
                let s168 : BitVec 32 := L.l11
                let s169 : BitVec 32 := L.l1
                let s170 : BitVec 32 := L.l17
                let s171 : BitVec 32 := L.l1
                let s172 : BitVec 32 := s171 ^^^ (4294967295#32)
                let s173 : BitVec 32 := s170 + s172
                let s174 : BitVec 32 := L.l20
                let s175 : BitVec 32 := if s174 != 0#32 then s169 else s173
                let s176 : BitVec 32 := L.l18
                let s177 : BitVec 32 := s175 * s176
                let s178 : BitVec 32 := s168 + s177
                let L := L.set_l1 s178
                let s179 : BitVec 32 := L.l9
                let s180 : BitVec 32 := L.l13
                let s181 : BitVec 32 := L.l14
                let s182 : BitVec 32 := L.l13
                let s183 : BitVec 32 := s182 ^^^ (4294967295#32)
                let s184 : BitVec 32 := s181 + s183
                let s185 : BitVec 32 := L.l20
                let s186 : BitVec 32 := if s185 != 0#32 then s180 else s184
                let s187 : BitVec 32 := L.l15
                let s188 : BitVec 32 := s186 * s187
                let s189 : BitVec 32 := s179 + s188
                let L := L.set_l12 s189
                let s190 : BitVec 32 := L.l10
                let L := L.set_l5 s190
                seq (loop fuel L fun L =>
                    let s191 : BitVec 32 := L.l1
                    let s192 : BitVec 32 := L.l12
                    bind (loadI32 .i32Load8_u 0 s192) fun (s193 : BitVec 32) =>
                    let L := L.set_l6 s193
                    bind (storeI32 .i32Store8 0 s191 s193) fun () =>
                    let s194 : BitVec 32 := L.l1
                    let s195 : BitVec 32 := s194 + (4#32)
                    let s196 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s195 s196) fun () =>
                    let s197 : BitVec 32 := L.l1
                    let s198 : BitVec 32 := s197 + (1#32)
                    let s199 : BitVec 32 := L.l12
                    let s200 : BitVec 32 := s199 + (1#32)
                    bind (loadI32 .i32Load8_u 0 s200) fun (s201 : BitVec 32) =>
                    let L := L.set_l3 s201
                    bind (storeI32 .i32Store8 0 s198 s201) fun () =>
                    let s202 : BitVec 32 := L.l1
                    let s203 : BitVec 32 := s202 + (2#32)
                    let s204 : BitVec 32 := L.l12
                    let s205 : BitVec 32 := s204 + (2#32)
                    bind (loadI32 .i32Load8_u 0 s205) fun (s206 : BitVec 32) =>
                    let L := L.set_l2 s206
                    bind (storeI32 .i32Store8 0 s203 s206) fun () =>
                    let s207 : BitVec 32 := L.l1
                    let s208 : BitVec 32 := s207 + (7#32)
                    let s209 : BitVec 32 := L.l12
                    let s210 : BitVec 32 := s209 + (3#32)
                    bind (loadI32 .i32Load8_u 0 s210) fun (s211 : BitVec 32) =>
                    let L := L.set_l4 s211
                    bind (storeI32 .i32Store8 0 s208 s211) fun () =>
                    let s212 : BitVec 32 := L.l1
                    let s213 : BitVec 32 := s212 + (6#32)
                    let s214 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s213 s214) fun () =>
                    let s215 : BitVec 32 := L.l1
                    let s216 : BitVec 32 := s215 + (5#32)
                    let s217 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s216 s217) fun () =>
                    let s218 : BitVec 32 := L.l1
                    let s219 : BitVec 32 := s218 + (3#32)
                    let s220 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s219 s220) fun () =>
                    let s221 : BitVec 32 := L.l0
                    let s222 : BitVec 32 := s221 + (7#32)
                    let s223 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s222 s223) fun () =>
                    let s224 : BitVec 32 := L.l0
                    let s225 : BitVec 32 := s224 + (6#32)
                    let s226 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s225 s226) fun () =>
                    let s227 : BitVec 32 := L.l0
                    let s228 : BitVec 32 := s227 + (5#32)
                    let s229 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s228 s229) fun () =>
                    let s230 : BitVec 32 := L.l0
                    let s231 : BitVec 32 := s230 + (4#32)
                    let s232 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s231 s232) fun () =>
                    let s233 : BitVec 32 := L.l0
                    let s234 : BitVec 32 := s233 + (3#32)
                    let s235 : BitVec 32 := L.l4
                    bind (storeI32 .i32Store8 0 s234 s235) fun () =>
                    let s236 : BitVec 32 := L.l0
                    let s237 : BitVec 32 := s236 + (2#32)
                    let s238 : BitVec 32 := L.l2
                    bind (storeI32 .i32Store8 0 s237 s238) fun () =>
                    let s239 : BitVec 32 := L.l0
                    let s240 : BitVec 32 := s239 + (1#32)
                    let s241 : BitVec 32 := L.l3
                    bind (storeI32 .i32Store8 0 s240 s241) fun () =>
                    let s242 : BitVec 32 := L.l0
                    let s243 : BitVec 32 := L.l6
                    bind (storeI32 .i32Store8 0 s242 s243) fun () =>
                    let s244 : BitVec 32 := L.l0
                    let s245 : BitVec 32 := s244 + (8#32)
                    let L := L.set_l0 s245
                    let s246 : BitVec 32 := L.l1
                    let s247 : BitVec 32 := s246 + (8#32)
                    let L := L.set_l1 s247
                    let s248 : BitVec 32 := L.l12
                    let s249 : BitVec 32 := s248 + (4#32)
                    let L := L.set_l12 s249
                    let s250 : BitVec 32 := L.l5
                    let s251 : BitVec 32 := s250 + (4294967295#32)
                    let L := L.set_l5 s251
                    if s251 != 0#32 then pure (.br 0 L) else
                    pure (.fall L)) fun L =>
                pure (.fall L))) fun L =>
            let s252 : BitVec 32 := L.l13
            let s253 : BitVec 32 := s252 + (1#32)
            let L := L.set_l13 s253
            let s254 : BitVec 32 := L.l8
            let s255 : BitVec 32 := bool32 (s253 != s254)
            if s255 != 0#32 then pure (.br 0 L) else
            pure (.fall L)) fun L =>
        let s256 : BitVec 64 := L.l16
        let s257 : BitVec 64 := (8454176#32).zeroExtend 64
        let s258 : BitVec 64 := s257 <<< ((32#64).toNat % 64)
        let s259 : BitVec 64 := s256 ||| s258
        pure (.br 1 (L.set_r0 s259)))) fun L =>
    let s260 : BitVec 64 := (8454176#32).zeroExtend 64
    let s261 : BitVec 64 := s260 <<< ((32#64).toNat % 64)
    pure (.fall (L.set_r0 s261)))) fun e =>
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

import QipWasm.Gen.Runtime

/-!
# Generated from `image/bmp/bmp-double2.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.BmpDouble2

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
    pure (.fall (L.set_r0 (1048586#32))))) fun e =>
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
    pure (.fall (L.set_r0 (1048576#32))))) fun e =>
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
    pure (.fall (L.set_r0 (9#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 7. -/
structure F7 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 64 := 0#64
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  l5 : BitVec 32 := 0#32
  l6 : BitVec 32 := 0#32
  l7 : BitVec 32 := 0#32
  l8 : BitVec 64 := 0#64
  l9 : BitVec 32 := 0#32
  l10 : BitVec 64 := 0#64
  l11 : BitVec 32 := 0#32
  l12 : BitVec 32 := 0#32
  l13 : BitVec 32 := 0#32
  l14 : BitVec 32 := 0#32
  r0 : BitVec 64 := 0#64

@[inline] def F7.set_l0 (L : F7) (v : BitVec 32) : F7 := { L with l0 := v }
@[inline] def F7.set_l1 (L : F7) (v : BitVec 64) : F7 := { L with l1 := v }
@[inline] def F7.set_l2 (L : F7) (v : BitVec 32) : F7 := { L with l2 := v }
@[inline] def F7.set_l3 (L : F7) (v : BitVec 32) : F7 := { L with l3 := v }
@[inline] def F7.set_l4 (L : F7) (v : BitVec 32) : F7 := { L with l4 := v }
@[inline] def F7.set_l5 (L : F7) (v : BitVec 32) : F7 := { L with l5 := v }
@[inline] def F7.set_l6 (L : F7) (v : BitVec 32) : F7 := { L with l6 := v }
@[inline] def F7.set_l7 (L : F7) (v : BitVec 32) : F7 := { L with l7 := v }
@[inline] def F7.set_l8 (L : F7) (v : BitVec 64) : F7 := { L with l8 := v }
@[inline] def F7.set_l9 (L : F7) (v : BitVec 32) : F7 := { L with l9 := v }
@[inline] def F7.set_l10 (L : F7) (v : BitVec 64) : F7 := { L with l10 := v }
@[inline] def F7.set_l11 (L : F7) (v : BitVec 32) : F7 := { L with l11 := v }
@[inline] def F7.set_l12 (L : F7) (v : BitVec 32) : F7 := { L with l12 := v }
@[inline] def F7.set_l13 (L : F7) (v : BitVec 32) : F7 := { L with l13 := v }
@[inline] def F7.set_l14 (L : F7) (v : BitVec 32) : F7 := { L with l14 := v }
@[inline] def F7.set_r0 (L : F7) (v : BitVec 64) : F7 := { L with r0 := v }

/-- Wasm function 7 (export `render`). -/
def f7 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 64) :=
  let L : F7 := { l0 := l0 }
  bind (block (
    let L := L.set_l1 (0#64)
    seq (block (
        let s0 : BitVec 32 := L.l0
        let s1 : BitVec 32 := bool32 (s0.ult (54#32))
        if s1 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load8_u 1048586 (0#32)) fun (s2 : BitVec 32) =>
        let s3 : BitVec 32 := bool32 (s2 != (66#32))
        if s3 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load8_u 1048587 (0#32)) fun (s4 : BitVec 32) =>
        let s5 : BitVec 32 := s4 &&& (255#32)
        let s6 : BitVec 32 := bool32 (s5 != (77#32))
        if s6 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load 1048596 (0#32)) fun (s7 : BitVec 32) =>
        let L := L.set_l2 s7
        let s8 : BitVec 32 := bool32 (s7.ult (54#32))
        if s8 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load 1048600 (0#32)) fun (s9 : BitVec 32) =>
        let s10 : BitVec 32 := bool32 (s9.ult (40#32))
        if s10 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load16_u 1048612 (0#32)) fun (s11 : BitVec 32) =>
        let s12 : BitVec 32 := bool32 (s11 != (1#32))
        if s12 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load16_u 1048614 (0#32)) fun (s13 : BitVec 32) =>
        let s14 : BitVec 32 := s13 &&& (65535#32)
        let s15 : BitVec 32 := bool32 (s14 != (32#32))
        if s15 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load 1048616 (0#32)) fun (s16 : BitVec 32) =>
        if s16 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load 1048604 (0#32)) fun (s17 : BitVec 32) =>
        let L := L.set_l3 s17
        let s18 : BitVec 32 := bool32 (s17.slt (1#32))
        if s18 != 0#32 then pure (.br 0 L) else
        bind (loadI32 .i32Load 1048608 (0#32)) fun (s19 : BitVec 32) =>
        let L := L.set_l4 s19
        let s20 : BitVec 32 := bool32 (s19 == 0#32)
        if s20 != 0#32 then pure (.br 0 L) else
        let s21 : BitVec 32 := L.l3
        let s22 : BitVec 32 := bool32 ((2097152#32).ult s21)
        if s22 != 0#32 then pure (.br 0 L) else
        let s23 : BitVec 32 := L.l4
        let s24 : BitVec 32 := L.l4
        let s25 : BitVec 32 := s24.sshiftRight ((31#32).toNat % 32)
        let L := L.set_l5 s25
        let s26 : BitVec 32 := s23 ^^^ s25
        let s27 : BitVec 32 := L.l5
        let s28 : BitVec 32 := s26 - s27
        let L := L.set_l6 s28
        let s29 : BitVec 32 := bool32 ((2097152#32).ult s28)
        if s29 != 0#32 then pure (.br 0 L) else
        let s30 : BitVec 32 := L.l6
        let s31 : BitVec 64 := s30.zeroExtend 64
        let s32 : BitVec 32 := L.l3
        let s33 : BitVec 32 := s32 <<< ((2#32).toNat % 32)
        let L := L.set_l7 s33
        let s34 : BitVec 64 := s33.zeroExtend 64
        let s35 : BitVec 64 := s31 * s34
        let s36 : BitVec 32 := L.l2
        let s37 : BitVec 64 := s36.zeroExtend 64
        let L := L.set_l8 s37
        let s38 : BitVec 64 := s35 + s37
        let s39 : BitVec 32 := L.l0
        let s40 : BitVec 32 := L.l0
        let s41 : BitVec 32 := bool32 (s40.ult (8388608#32))
        let s42 : BitVec 32 := if s41 != 0#32 then s39 else (8388608#32)
        let s43 : BitVec 64 := s42.zeroExtend 64
        let s44 : BitVec 32 := bool32 (s43.ult s38)
        if s44 != 0#32 then pure (.br 0 L) else
        let s45 : BitVec 32 := L.l6
        let s46 : BitVec 32 := s45 <<< ((1#32).toNat % 32)
        let L := L.set_l5 s46
        let s47 : BitVec 64 := s46.zeroExtend 64
        let s48 : BitVec 32 := L.l3
        let s49 : BitVec 32 := s48 <<< ((3#32).toNat % 32)
        let L := L.set_l9 s49
        let s50 : BitVec 64 := s49.zeroExtend 64
        let s51 : BitVec 64 := s47 * s50
        let L := L.set_l10 s51
        let s52 : BitVec 64 := L.l8
        let s53 : BitVec 64 := s51 + s52
        let L := L.set_l8 s53
        let s54 : BitVec 32 := bool32 ((33554432#64).ult s53)
        if s54 != 0#32 then pure (.br 0 L) else
        let L := L.set_l0 (0#32)
        seq (block (
            seq (loop fuel L fun L =>
                let s55 : BitVec 32 := L.l2
                let s56 : BitVec 32 := L.l0
                let s57 : BitVec 32 := bool32 (s55 == s56)
                if s57 != 0#32 then pure (.br 1 L) else
                let s58 : BitVec 32 := L.l0
                let s59 : BitVec 32 := s58 + (9437194#32)
                let s60 : BitVec 32 := L.l0
                let s61 : BitVec 32 := s60 + (1048586#32)
                bind (loadI32 .i32Load8_u 0 s61) fun (s62 : BitVec 32) =>
                bind (storeI32 .i32Store8 0 s59 s62) fun () =>
                let s63 : BitVec 32 := L.l0
                let s64 : BitVec 32 := s63 + (1#32)
                let L := L.set_l0 s64
                pure (.br 0 L)) fun L =>
            pure (.fall L))) fun L =>
        let L := L.set_l11 (0#32)
        let s65 : BitVec 64 := L.l10
        bind (storeI64 .i64Store8 9437228 (0#32) s65) fun () =>
        let s66 : BitVec 64 := L.l8
        bind (storeI64 .i64Store8 9437196 (0#32) s66) fun () =>
        let s67 : BitVec 64 := L.l10
        let s68 : BitVec 64 := s67 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 9437231 (0#32) s68) fun () =>
        let s69 : BitVec 64 := L.l10
        let s70 : BitVec 64 := s69 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 9437230 (0#32) s70) fun () =>
        let s71 : BitVec 64 := L.l10
        let s72 : BitVec 64 := s71 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 9437229 (0#32) s72) fun () =>
        let s73 : BitVec 32 := L.l3
        let s74 : BitVec 32 := s73 >>> ((15#32).toNat % 32)
        bind (storeI32 .i32Store8 9437214 (0#32) s74) fun () =>
        let s75 : BitVec 32 := L.l3
        let s76 : BitVec 32 := s75 >>> ((7#32).toNat % 32)
        bind (storeI32 .i32Store8 9437213 (0#32) s76) fun () =>
        let s77 : BitVec 32 := L.l3
        let s78 : BitVec 32 := s77 <<< ((1#32).toNat % 32)
        bind (storeI32 .i32Store8 9437212 (0#32) s78) fun () =>
        let s79 : BitVec 64 := L.l8
        let s80 : BitVec 64 := s79 >>> ((24#64).toNat % 64)
        bind (storeI64 .i64Store8 9437199 (0#32) s80) fun () =>
        let s81 : BitVec 64 := L.l8
        let s82 : BitVec 64 := s81 >>> ((16#64).toNat % 64)
        bind (storeI64 .i64Store8 9437198 (0#32) s82) fun () =>
        let s83 : BitVec 64 := L.l8
        let s84 : BitVec 64 := s83 >>> ((8#64).toNat % 64)
        bind (storeI64 .i64Store8 9437197 (0#32) s84) fun () =>
        let s85 : BitVec 32 := L.l5
        let s86 : BitVec 32 := (0#32) - s85
        let s87 : BitVec 32 := L.l5
        let s88 : BitVec 32 := L.l4
        let s89 : BitVec 32 := bool32 (s88.slt (0#32))
        let L := L.set_l12 s89
        let s90 : BitVec 32 := if s89 != 0#32 then s86 else s87
        let L := L.set_l0 s90
        bind (storeI32 .i32Store8 9437216 (0#32) s90) fun () =>
        let s91 : BitVec 32 := L.l0
        let s92 : BitVec 32 := s91 >>> ((24#32).toNat % 32)
        bind (storeI32 .i32Store8 9437219 (0#32) s92) fun () =>
        let s93 : BitVec 32 := L.l0
        let s94 : BitVec 32 := s93 >>> ((16#32).toNat % 32)
        bind (storeI32 .i32Store8 9437218 (0#32) s94) fun () =>
        let s95 : BitVec 32 := L.l0
        let s96 : BitVec 32 := s95 >>> ((8#32).toNat % 32)
        bind (storeI32 .i32Store8 9437217 (0#32) s96) fun () =>
        bind (storeI32 .i32Store8 9437215 (0#32) (0#32)) fun () =>
        let s97 : BitVec 32 := L.l5
        let s98 : BitVec 32 := s97 + (4294967295#32)
        let L := L.set_l13 s98
        seq (loop fuel L fun L =>
            seq (block (
                let s99 : BitVec 32 := L.l11
                let s100 : BitVec 32 := L.l6
                let s101 : BitVec 32 := bool32 (s99 != s100)
                if s101 != 0#32 then pure (.br 0 L) else
                let s102 : BitVec 64 := L.l8
                let L := L.set_l1 s102
                pure (.br 2 L))) fun L =>
            let s103 : BitVec 32 := L.l11
            let s104 : BitVec 32 := s103 <<< ((1#32).toNat % 32)
            let L := L.set_l0 s104
            let s105 : BitVec 32 := L.l13
            let s106 : BitVec 32 := L.l0
            let s107 : BitVec 32 := s105 - s106
            let s108 : BitVec 32 := L.l12
            let s109 : BitVec 32 := if s108 != 0#32 then s104 else s107
            let s110 : BitVec 32 := L.l9
            let s111 : BitVec 32 := s109 * s110
            let s112 : BitVec 32 := s111 + (9437194#32)
            let L := L.set_l4 s112
            let s113 : BitVec 32 := L.l0
            let s114 : BitVec 32 := s113 ||| (1#32)
            let L := L.set_l0 s114
            let s115 : BitVec 32 := L.l13
            let s116 : BitVec 32 := L.l0
            let s117 : BitVec 32 := s115 - s116
            let s118 : BitVec 32 := L.l12
            let s119 : BitVec 32 := if s118 != 0#32 then s114 else s117
            let s120 : BitVec 32 := L.l9
            let s121 : BitVec 32 := s119 * s120
            let s122 : BitVec 32 := s121 + (9437194#32)
            let L := L.set_l5 s122
            let s123 : BitVec 32 := L.l11
            let s124 : BitVec 32 := L.l6
            let s125 : BitVec 32 := L.l11
            let s126 : BitVec 32 := s125 ^^^ (4294967295#32)
            let s127 : BitVec 32 := s124 + s126
            let s128 : BitVec 32 := L.l12
            let s129 : BitVec 32 := if s128 != 0#32 then s123 else s127
            let s130 : BitVec 32 := L.l7
            let s131 : BitVec 32 := s129 * s130
            let s132 : BitVec 32 := s131 + (1048586#32)
            let L := L.set_l14 s132
            let s133 : BitVec 32 := L.l3
            let L := L.set_l0 s133
            seq (block (
                seq (loop fuel L fun L =>
                    let s134 : BitVec 32 := L.l0
                    let s135 : BitVec 32 := bool32 (s134 == 0#32)
                    if s135 != 0#32 then pure (.br 1 L) else
                    let s136 : BitVec 32 := L.l4
                    let s137 : BitVec 32 := L.l2
                    let s138 : BitVec 32 := s136 + s137
                    let s139 : BitVec 32 := L.l14
                    let s140 : BitVec 32 := L.l2
                    let s141 : BitVec 32 := s139 + s140
                    bind (loadI64 .i64Load32_u 0 s141) fun (s142 : BitVec 64) =>
                    let L := L.set_l1 s142
                    let s143 : BitVec 64 := s142 <<< ((32#64).toNat % 64)
                    let s144 : BitVec 64 := L.l1
                    let s145 : BitVec 64 := s143 ||| s144
                    let L := L.set_l1 s145
                    bind (storeI64 .i64Store 0 s138 s145) fun () =>
                    let s146 : BitVec 32 := L.l5
                    let s147 : BitVec 32 := L.l2
                    let s148 : BitVec 32 := s146 + s147
                    let s149 : BitVec 64 := L.l1
                    bind (storeI64 .i64Store 0 s148 s149) fun () =>
                    let s150 : BitVec 32 := L.l0
                    let s151 : BitVec 32 := s150 + (4294967295#32)
                    let L := L.set_l0 s151
                    let s152 : BitVec 32 := L.l14
                    let s153 : BitVec 32 := s152 + (4#32)
                    let L := L.set_l14 s153
                    let s154 : BitVec 32 := L.l4
                    let s155 : BitVec 32 := s154 + (8#32)
                    let L := L.set_l4 s155
                    let s156 : BitVec 32 := L.l5
                    let s157 : BitVec 32 := s156 + (8#32)
                    let L := L.set_l5 s157
                    pure (.br 0 L)) fun L =>
                pure (.fall L))) fun L =>
            let s158 : BitVec 32 := L.l11
            let s159 : BitVec 32 := s158 + (1#32)
            let L := L.set_l11 s159
            pure (.br 0 L)) fun L =>
        pure (.fall L))) fun L =>
    let s160 : BitVec 64 := L.l1
    let s161 : BitVec 64 := (9437194#32).zeroExtend 64
    let s162 : BitVec 64 := s161 &&& (2147483647#64)
    let s163 : BitVec 64 := s162 <<< ((32#64).toNat % 64)
    let s164 : BitVec 64 := s160 ||| s163
    pure (.fall (L.set_r0 s164)))) fun e =>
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

end QipGen.BmpDouble2

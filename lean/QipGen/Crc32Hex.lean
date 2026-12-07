import QipWasm.Gen.Runtime

/-!
# Generated from `bytes/crc32-hex.wasm`

Produced by `lake exe WasmToLean`; do not edit by hand.
-/

set_option linter.unusedVariables false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace QipGen.Crc32Hex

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
    pure (.fall (L.set_r0 (8#32))))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 3. -/
structure F3 where
  l0 : BitVec 32 := 0#32
  t0 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F3.set_l0 (L : F3) (v : BitVec 32) : F3 := { L with l0 := v }
@[inline] def F3.set_t0 (L : F3) (v : BitVec 32) : F3 := { L with t0 := v }
@[inline] def F3.set_r0 (L : F3) (v : BitVec 32) : F3 := { L with r0 := v }

/-- Wasm function 3. -/
def f3 (fuel : Nat) (l0 : BitVec 32) : M (BitVec 32) :=
  let L : F3 := { l0 := l0 }
  bind (block (
    let s0 : BitVec 32 := L.l0
    let s1 : BitVec 32 := bool32 (s0.ult (10#32))
    seq (block (if s1 != 0#32 then
          let s2 : BitVec 32 := L.l0
          let s3 : BitVec 32 := s2 + (48#32)
          pure (.fall (L.set_t0 s3))
        else
          let s4 : BitVec 32 := L.l0
          let s5 : BitVec 32 := s4 - (10#32)
          let s6 : BitVec 32 := s5 + (97#32)
          pure (.fall (L.set_t0 s6)))) fun L =>
    let s7 : BitVec 32 := L.t0
    pure (.fall (L.set_r0 s7)))) fun e =>
  pure e.locals.r0

/-- Locals of Wasm function 4. -/
structure F4 where
  l0 : BitVec 32 := 0#32
  l1 : BitVec 32 := 0#32
  l2 : BitVec 32 := 0#32
  l3 : BitVec 32 := 0#32
  l4 : BitVec 32 := 0#32
  t0 : BitVec 32 := 0#32
  t1 : BitVec 32 := 0#32
  t2 : BitVec 32 := 0#32
  t3 : BitVec 32 := 0#32
  t4 : BitVec 32 := 0#32
  t5 : BitVec 32 := 0#32
  t6 : BitVec 32 := 0#32
  t7 : BitVec 32 := 0#32
  r0 : BitVec 32 := 0#32

@[inline] def F4.set_l0 (L : F4) (v : BitVec 32) : F4 := { L with l0 := v }
@[inline] def F4.set_l1 (L : F4) (v : BitVec 32) : F4 := { L with l1 := v }
@[inline] def F4.set_l2 (L : F4) (v : BitVec 32) : F4 := { L with l2 := v }
@[inline] def F4.set_l3 (L : F4) (v : BitVec 32) : F4 := { L with l3 := v }
@[inline] def F4.set_l4 (L : F4) (v : BitVec 32) : F4 := { L with l4 := v }
@[inline] def F4.set_t0 (L : F4) (v : BitVec 32) : F4 := { L with t0 := v }
@[inline] def F4.set_t1 (L : F4) (v : BitVec 32) : F4 := { L with t1 := v }
@[inline] def F4.set_t2 (L : F4) (v : BitVec 32) : F4 := { L with t2 := v }
@[inline] def F4.set_t3 (L : F4) (v : BitVec 32) : F4 := { L with t3 := v }
@[inline] def F4.set_t4 (L : F4) (v : BitVec 32) : F4 := { L with t4 := v }
@[inline] def F4.set_t5 (L : F4) (v : BitVec 32) : F4 := { L with t5 := v }
@[inline] def F4.set_t6 (L : F4) (v : BitVec 32) : F4 := { L with t6 := v }
@[inline] def F4.set_t7 (L : F4) (v : BitVec 32) : F4 := { L with t7 := v }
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
    let L := L.set_l1 (65536#32)
    let L := L.set_l3 (4294967295#32)
    let s2 : BitVec 32 := L.l0
    let s3 : BitVec 32 := bool32 ((0#32).slt s2)
    seq (block (if s3 != 0#32 then
          seq (loop fuel L fun L =>
              let s4 : BitVec 32 := L.l3
              let s5 : BitVec 32 := L.l1
              let s6 : BitVec 32 := L.l2
              let s7 : BitVec 32 := s5 + s6
              bind (loadI32 .i32Load8_u 0 s7) fun (s8 : BitVec 32) =>
              let s9 : BitVec 32 := s4 ^^^ s8
              let L := L.set_l3 s9
              let s10 : BitVec 32 := L.l3
              let s11 : BitVec 32 := s10 &&& (1#32)
              seq (block (if s11 != 0#32 then
                    let s12 : BitVec 32 := L.l3
                    let s13 : BitVec 32 := s12 >>> ((1#32).toNat % 32)
                    let s14 : BitVec 32 := s13 ^^^ (3988292384#32)
                    pure (.fall (L.set_t0 s14))
                  else
                    let s15 : BitVec 32 := L.l3
                    let s16 : BitVec 32 := s15 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t0 s16)))) fun L =>
              let s17 : BitVec 32 := L.t0
              let L := L.set_l3 s17
              let s18 : BitVec 32 := L.l3
              let s19 : BitVec 32 := s18 &&& (1#32)
              seq (block (if s19 != 0#32 then
                    let s20 : BitVec 32 := L.l3
                    let s21 : BitVec 32 := s20 >>> ((1#32).toNat % 32)
                    let s22 : BitVec 32 := s21 ^^^ (3988292384#32)
                    pure (.fall (L.set_t1 s22))
                  else
                    let s23 : BitVec 32 := L.l3
                    let s24 : BitVec 32 := s23 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t1 s24)))) fun L =>
              let s25 : BitVec 32 := L.t1
              let L := L.set_l3 s25
              let s26 : BitVec 32 := L.l3
              let s27 : BitVec 32 := s26 &&& (1#32)
              seq (block (if s27 != 0#32 then
                    let s28 : BitVec 32 := L.l3
                    let s29 : BitVec 32 := s28 >>> ((1#32).toNat % 32)
                    let s30 : BitVec 32 := s29 ^^^ (3988292384#32)
                    pure (.fall (L.set_t2 s30))
                  else
                    let s31 : BitVec 32 := L.l3
                    let s32 : BitVec 32 := s31 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t2 s32)))) fun L =>
              let s33 : BitVec 32 := L.t2
              let L := L.set_l3 s33
              let s34 : BitVec 32 := L.l3
              let s35 : BitVec 32 := s34 &&& (1#32)
              seq (block (if s35 != 0#32 then
                    let s36 : BitVec 32 := L.l3
                    let s37 : BitVec 32 := s36 >>> ((1#32).toNat % 32)
                    let s38 : BitVec 32 := s37 ^^^ (3988292384#32)
                    pure (.fall (L.set_t3 s38))
                  else
                    let s39 : BitVec 32 := L.l3
                    let s40 : BitVec 32 := s39 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t3 s40)))) fun L =>
              let s41 : BitVec 32 := L.t3
              let L := L.set_l3 s41
              let s42 : BitVec 32 := L.l3
              let s43 : BitVec 32 := s42 &&& (1#32)
              seq (block (if s43 != 0#32 then
                    let s44 : BitVec 32 := L.l3
                    let s45 : BitVec 32 := s44 >>> ((1#32).toNat % 32)
                    let s46 : BitVec 32 := s45 ^^^ (3988292384#32)
                    pure (.fall (L.set_t4 s46))
                  else
                    let s47 : BitVec 32 := L.l3
                    let s48 : BitVec 32 := s47 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t4 s48)))) fun L =>
              let s49 : BitVec 32 := L.t4
              let L := L.set_l3 s49
              let s50 : BitVec 32 := L.l3
              let s51 : BitVec 32 := s50 &&& (1#32)
              seq (block (if s51 != 0#32 then
                    let s52 : BitVec 32 := L.l3
                    let s53 : BitVec 32 := s52 >>> ((1#32).toNat % 32)
                    let s54 : BitVec 32 := s53 ^^^ (3988292384#32)
                    pure (.fall (L.set_t5 s54))
                  else
                    let s55 : BitVec 32 := L.l3
                    let s56 : BitVec 32 := s55 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t5 s56)))) fun L =>
              let s57 : BitVec 32 := L.t5
              let L := L.set_l3 s57
              let s58 : BitVec 32 := L.l3
              let s59 : BitVec 32 := s58 &&& (1#32)
              seq (block (if s59 != 0#32 then
                    let s60 : BitVec 32 := L.l3
                    let s61 : BitVec 32 := s60 >>> ((1#32).toNat % 32)
                    let s62 : BitVec 32 := s61 ^^^ (3988292384#32)
                    pure (.fall (L.set_t6 s62))
                  else
                    let s63 : BitVec 32 := L.l3
                    let s64 : BitVec 32 := s63 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t6 s64)))) fun L =>
              let s65 : BitVec 32 := L.t6
              let L := L.set_l3 s65
              let s66 : BitVec 32 := L.l3
              let s67 : BitVec 32 := s66 &&& (1#32)
              seq (block (if s67 != 0#32 then
                    let s68 : BitVec 32 := L.l3
                    let s69 : BitVec 32 := s68 >>> ((1#32).toNat % 32)
                    let s70 : BitVec 32 := s69 ^^^ (3988292384#32)
                    pure (.fall (L.set_t7 s70))
                  else
                    let s71 : BitVec 32 := L.l3
                    let s72 : BitVec 32 := s71 >>> ((1#32).toNat % 32)
                    pure (.fall (L.set_t7 s72)))) fun L =>
              let s73 : BitVec 32 := L.t7
              let L := L.set_l3 s73
              let s74 : BitVec 32 := L.l2
              let s75 : BitVec 32 := s74 + (1#32)
              let L := L.set_l2 s75
              let s76 : BitVec 32 := L.l2
              let s77 : BitVec 32 := L.l0
              let s78 : BitVec 32 := bool32 (s76.slt s77)
              seq (block (if s78 != 0#32 then
                    pure (.br 1 L)
                  else
                    pure (.fall L))) fun L =>
              pure (.fall L)) fun L =>
          pure (.fall L)
        else
          pure (.fall L))) fun L =>
    let L := L.set_l4 (131072#32)
    let s79 : BitVec 32 := L.l3
    let s80 : BitVec 32 := s79 ^^^ (4294967295#32)
    let L := L.set_l3 s80
    let s81 : BitVec 32 := L.l4
    let s82 : BitVec 32 := L.l3
    let s83 : BitVec 32 := s82 >>> ((28#32).toNat % 32)
    let s84 : BitVec 32 := s83 &&& (15#32)
    bind (f3 fuel s84) fun (s85 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s81 s85) fun () =>
    let s86 : BitVec 32 := L.l4
    let s87 : BitVec 32 := s86 + (1#32)
    let s88 : BitVec 32 := L.l3
    let s89 : BitVec 32 := s88 >>> ((24#32).toNat % 32)
    let s90 : BitVec 32 := s89 &&& (15#32)
    bind (f3 fuel s90) fun (s91 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s87 s91) fun () =>
    let s92 : BitVec 32 := L.l4
    let s93 : BitVec 32 := s92 + (2#32)
    let s94 : BitVec 32 := L.l3
    let s95 : BitVec 32 := s94 >>> ((20#32).toNat % 32)
    let s96 : BitVec 32 := s95 &&& (15#32)
    bind (f3 fuel s96) fun (s97 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s93 s97) fun () =>
    let s98 : BitVec 32 := L.l4
    let s99 : BitVec 32 := s98 + (3#32)
    let s100 : BitVec 32 := L.l3
    let s101 : BitVec 32 := s100 >>> ((16#32).toNat % 32)
    let s102 : BitVec 32 := s101 &&& (15#32)
    bind (f3 fuel s102) fun (s103 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s99 s103) fun () =>
    let s104 : BitVec 32 := L.l4
    let s105 : BitVec 32 := s104 + (4#32)
    let s106 : BitVec 32 := L.l3
    let s107 : BitVec 32 := s106 >>> ((12#32).toNat % 32)
    let s108 : BitVec 32 := s107 &&& (15#32)
    bind (f3 fuel s108) fun (s109 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s105 s109) fun () =>
    let s110 : BitVec 32 := L.l4
    let s111 : BitVec 32 := s110 + (5#32)
    let s112 : BitVec 32 := L.l3
    let s113 : BitVec 32 := s112 >>> ((8#32).toNat % 32)
    let s114 : BitVec 32 := s113 &&& (15#32)
    bind (f3 fuel s114) fun (s115 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s111 s115) fun () =>
    let s116 : BitVec 32 := L.l4
    let s117 : BitVec 32 := s116 + (6#32)
    let s118 : BitVec 32 := L.l3
    let s119 : BitVec 32 := s118 >>> ((4#32).toNat % 32)
    let s120 : BitVec 32 := s119 &&& (15#32)
    bind (f3 fuel s120) fun (s121 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s117 s121) fun () =>
    let s122 : BitVec 32 := L.l4
    let s123 : BitVec 32 := s122 + (7#32)
    let s124 : BitVec 32 := L.l3
    let s125 : BitVec 32 := s124 &&& (15#32)
    bind (f3 fuel s125) fun (s126 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s123 s126) fun () =>
    pure (.fall (L.set_r0 (8#32))))) fun e =>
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

end QipGen.Crc32Hex

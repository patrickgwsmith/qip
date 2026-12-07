import QipGen
import QipWasm.Gen.Lemmas

/-!
# Proofs About Generated Code

Theorems about Lean code generated from real repository `.wasm` files by
`lake exe WasmToLean` (see `QipGen/`). Unlike the differential tests, these hold
for every input and every starting machine state that meets the hypotheses.

They are only as faithful as the translator (`QipWasm/ToLean.lean`), which is
trusted; `lake test` checks generated code against the interpreter.
-/

open QipWasm QipWasm.Gen

namespace GenProofs

/-! ## `bytes/identity.wasm` -/

/--
For every input size and every machine state, identity's `render` returns
output pointer 0 and output size = input size, and changes nothing.
-/
theorem identity_render (fuel : Nat) (n : BitVec 32) (s : Machine QipGen.Identity.Globals) :
    (QipGen.Identity.Exports.render fuel n).run s = .ok (n.zeroExtend 64, s) := rfl

/-! ## `text/hello.wasm` -/

namespace Hello

open QipGen.Hello

/-- Loop invariant for the name-copy loop in `hello`'s function 3. -/
def CopyInv (n : BitVec 32) (L : F3) (s : Machine Globals) : Prop :=
  L.l0 = n ∧ L.l1.toNat ≤ n.toNat ∧ L.l2 = 7#32 + L.l1 ∧ 3 ≤ s.mem.pages

theorem copy_loop (fuel : Nat) (n : BitVec 32) (L : F3) (s : Machine Globals)
    (hn : n.toNat ≤ 65529) (hinv : CopyInv n L s) (hfuel : n.toNat - L.l1.toNat < fuel) :
    ∃ e s', (loop fuel L fun L =>
        if (bool32 (L.l0.ule L.l1) != 0#32) = true then pure (Exit.br 1 L)
        else do
          let s10 ← loadI32 LoadOp.i32Load8_u 0 (65536#32 + L.l1)
          storeI32 StoreOp.i32Store8 0 (131072#32 + L.l2) s10
          pure (Exit.br 0 ((L.set_l1 (L.l1 + 1#32)).set_l2 ((L.set_l1 (L.l1 + 1#32)).l2 + 1#32)))).run s
      = .ok (e, s') ∧ ∃ L', e = .br 0 L' ∧ L'.l2 = 7#32 + n := by
  refine loop_spec (CopyInv n) (fun e _ => ∃ L', e = .br 0 L' ∧ L'.l2 = 7#32 + n)
    (fun L => n.toNat - L.l1.toNat) _ ?_ fuel L s hinv hfuel
  intro L s ⟨h0, h1, h2, hp⟩
  by_cases hdone : n.toNat ≤ L.l1.toNat
  · -- Exit: `br 1` out of the loop with l2 = 7 + n.
    right
    have hule : L.l0.ule L.l1 = true := by simp [BitVec.ule, h0, hdone]
    refine ⟨.br 1 L, s, by simp [hule]; rfl, by simp, L, rfl, ?_⟩
    rw [h2]; congr 1; bv_omega
  · -- Copy one byte and continue.
    left
    have hule : L.l0.ule L.l1 = false := by simp [BitVec.ule, h0]; omega
    have hb : s.mem.byteLength = s.mem.pages * 65536 := rfl
    obtain ⟨v, hv⟩ := loadI32_ok (G := Globals) .i32Load8_u 0 (65536#32 + L.l1) s (by simp)
      (by simp only [loadWidth]; rw [hb]; bv_omega)
    obtain ⟨s', hs', hp', -⟩ := store_ok (G := Globals) .i32Store8 0 (131072#32 + L.l2) (.i32 v) s rfl
      (by simp only [storeWidth]; rw [hb, h2]; bv_omega)
    refine ⟨(L.set_l1 (L.l1 + 1#32)).set_l2 ((L.set_l1 (L.l1 + 1#32)).l2 + 1#32), s', ?_,
      ⟨by simpa [F3.set_l2, F3.set_l1] using h0, ?_, ?_, hp' ▸ hp⟩, ?_⟩
    · simp only [hule, bool32_ne_zero, Bool.false_eq_true, ite_false]
      rw [run_bind_ok hv]
      simp only [storeI32]
      rw [run_bind_ok hs']
      rfl
    · simp only [F3.set_l2, F3.set_l1]; bv_omega
    · simp only [F3.set_l2, F3.set_l1, h2]; bv_omega
    · simp only [F3.set_l2, F3.set_l1]; bv_omega

/--
For every name length `n` up to the declared `input_utf8_cap` (`n ≤ 65529`, which is
0x10000 - 7 so `"Hello, " ++ name` fits in the 3-page memory),
`hello`'s function 3 terminates without trapping and returns the output length:
12 (`"Hello, World"`) for an empty name, otherwise `7 + n` (`"Hello, " ++ name`).
-/
theorem hello_output_length (fuel : Nat) (n : BitVec 32) (s : Machine Globals)
    (hpages : 3 ≤ s.mem.pages) (hn : n.toNat ≤ 65529) (hfuel : n.toNat < fuel) :
    ∃ s', (f3 fuel n).run s = .ok (if n = 0#32 then 12#32 else 7#32 + n, s') := by
  have hb : ∀ s : Machine Globals, s.mem.byteLength = s.mem.pages * 65536 := fun _ => rfl
  obtain ⟨s1, hs1, hp1, -⟩ := store_ok (G := Globals) .i64Store 0 131072#32
    (.i64 6278066737626506568#64) s rfl (by simp only [storeWidth]; rw [hb]; bv_omega)
  obtain ⟨s2, hs2, hp2, -⟩ := store_ok (G := Globals) .i32Store 0 (131072#32 + 8#32)
    (.i32 1684828783#32) s1 rfl (by simp only [storeWidth]; rw [hb, hp1]; bv_omega)
  by_cases hz : n = 0#32
  · -- Empty name: "Hello, World" (12 bytes).
    subst hz
    refine ⟨s2, ?_⟩
    simp only [f3, storeI64, storeI32]
    rw [run_bind_ok (s' := s2) (a := .fall (({ l0 := 0#32 } : F3).set_l2 12#32 |>.set_r0 12#32)) ?h]
    · rfl
    case h =>
      apply block_fall
      rw [run_bind_ok hs1, run_bind_ok hs2]
      rw [seq_fall (l := ({ l0 := 0#32 } : F3).set_l2 12#32) (s' := s2) ?h2]
      · rfl
      case h2 => apply block_fall; rfl
  · -- Non-empty name: "Hello, " ++ name (7 + n bytes).
    have hn0 : 0 < n.toNat := by bv_omega
    let L0 : F3 := ((({ l0 := n } : F3).set_l2 12#32).set_l1 0#32).set_l2 7#32
    obtain ⟨e, s3, hloop, L', rfl, hL'⟩ := copy_loop fuel n L0 s2 hn
      ⟨rfl, by simp [L0, F3.set_l1, F3.set_l2], by simp [L0, F3.set_l1, F3.set_l2], by omega⟩
      (by simp [L0, F3.set_l1, F3.set_l2]; omega)
    refine ⟨s3, ?_⟩
    simp only [f3, storeI64, storeI32]
    rw [run_bind_ok (s' := s3) (a := .fall (L'.set_r0 L'.l2)) ?h]
    · rw [ite_eq_right_of_eq_false _ _ (eq_false hz), ← hL']; rfl
    case h =>
      apply block_fall
      rw [run_bind_ok hs1, run_bind_ok hs2]
      rw [seq_fall (l := L') (s' := s3) ?h2]
      · rfl
      case h2 =>
        apply block_fall
        have hc : (bool32 ((0#32).ult (({ l0 := n } : F3).set_l2 12#32).l0) != 0#32) = true := by
          simp [F3.set_l2, BitVec.ult]; omega
        rw [ite_eq_left_of_eq_true _ _ (eq_true hc)]
        rw [seq_fall (l := L') (s' := s3) ?h3]
        · rfl
        case h3 =>
          apply block_br0
          exact seq_br hloop

/--
`hello`'s exported `render` succeeds for every input the host can pass (up to
`input_utf8_cap` = 65529 bytes), returning
output pointer 131072 (high 32 bits) and the output length (low 32 bits).
-/
theorem hello_render (fuel : Nat) (n : BitVec 32) (s : Machine Globals)
    (hpages : 3 ≤ s.mem.pages) (hn : n.toNat ≤ 65529) (hfuel : n.toNat < fuel) :
    ∃ s', (Exports.render fuel n).run s =
      .ok ((131072#64 <<< 32) ||| (if n = 0#32 then 12#32 else 7#32 + n).zeroExtend 64, s') := by
  obtain ⟨s', h⟩ := hello_output_length fuel n s hpages hn hfuel
  refine ⟨s', ?_⟩
  simp only [Exports.render, f4]
  rw [run_bind_ok (s' := s') (a := .fall (({ l0 := n } : F4).set_r0
    ((131072#64 <<< 32) ||| (if n = 0#32 then 12#32 else 7#32 + n).zeroExtend 64))) ?h]
  · rfl
  case h =>
    apply block_fall
    rw [run_bind_ok h]
    rfl

end Hello

end GenProofs

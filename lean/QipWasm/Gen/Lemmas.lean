import QipWasm.Gen.Runtime

/-!
# Reasoning Principles for Generated Code

General lemmas for proving properties of code produced by `QipWasm.ToLean`,
most importantly `loop_spec`, the loop-invariant rule.
-/

namespace QipWasm.Gen

variable {G L : Type}

/-- What a `loop` label turns a body exit into (for exits other than `br 0`). -/
def Exit.leaveLoop : Exit L → Exit L
  | .fall l => .fall l
  | .br 0 l => .br 0 l
  | .br (n + 1) l => .br n l

/--
Loop-invariant rule. If every iteration started in a state satisfying `P`
either branches back (`br 0`) to a state satisfying `P` with a smaller measure
`μ`, or leaves the loop with an exit satisfying `Q`, then the loop terminates
with `Q` whenever the fuel exceeds the measure.
-/
theorem loop_spec (P : L → Machine G → Prop) (Q : Exit L → Machine G → Prop) (μ : L → Nat)
    (body : L → M G (Exit L))
    (hstep : ∀ l s, P l s →
      (∃ l' s', (body l).run s = .ok (.br 0 l', s') ∧ P l' s' ∧ μ l' < μ l) ∨
      (∃ e s', (body l).run s = .ok (e, s') ∧ (∀ l', e ≠ .br 0 l') ∧ Q e.leaveLoop s')) :
    ∀ fuel l s, P l s → μ l < fuel →
      ∃ e s', (loop fuel l body).run s = .ok (e, s') ∧ Q e s' := by
  intro fuel
  induction fuel with
  | zero => intro l s _ h; omega
  | succ f ih =>
    intro l s hP hμ
    rcases hstep l s hP with ⟨l', s', hrun, hP', hlt⟩ | ⟨e, s', hrun, hne, hQ⟩
    · obtain ⟨e, s'', h2, hQ⟩ := ih l' s' hP' (by omega)
      refine ⟨e, s'', ?_, hQ⟩
      simp only [loop, StateT.run_bind] at h2 ⊢
      simp [StateT.run, bind, Except.bind] at hrun ⊢
      rw [hrun]; exact h2
    · refine ⟨e.leaveLoop, s', ?_, hQ⟩
      simp only [loop]
      simp [StateT.run, bind, StateT.bind, Except.bind] at hrun ⊢
      rw [hrun]
      cases e with
      | fall l' => rfl
      | br n l' =>
        cases n with
        | zero => exact absurd rfl (hne l')
        | succ k => rfl

end QipWasm.Gen

/-! ### Memory access lemmas -/

namespace QipWasm.Gen

variable {G : Type}

/-- Bytes accessed by a store. -/
def storeWidth : StoreOp → Nat
  | .i32Store8 | .i64Store8 => 1
  | .i32Store16 | .i64Store16 => 2
  | .i32Store | .i64Store32 => 4
  | .i64Store => 8

/-- Bytes accessed by a load. -/
def loadWidth : LoadOp → Nat
  | .i32Load8_s | .i32Load8_u | .i64Load8_s | .i64Load8_u => 1
  | .i32Load16_s | .i32Load16_u | .i64Load16_s | .i64Load16_u => 2
  | .i32Load | .i64Load32_s | .i64Load32_u => 4
  | .i64Load => 8

theorem writeNatLE_go_pages : ∀ (a b rem i : Nat) (m : Memory),
    (Memory.writeNatLE.go a b rem i m).pages = m.pages := by
  intro a b rem
  induction rem with
  | zero => intro i m; rfl
  | succ k ih => intro i m; simp only [Memory.writeNatLE.go]; rw [ih]; rfl

private theorem run_get_set (s : Machine G) (f : Machine G → Except Error (Unit × Machine G)) :
    (bind (get : M G (Machine G)) (fun m => (StateT.mk fun _ => f m))).run s = f s := rfl

/-- An in-bounds store succeeds and preserves the memory size and globals. -/
theorem store_ok (op : StoreOp) (off : Nat) (addr : BitVec 32) (v : Val) (s : Machine G)
    (hty : v.valType = (match op with
      | .i32Store | .i32Store8 | .i32Store16 => ValType.i32 | _ => .i64))
    (h : addr.toNat + off + storeWidth op ≤ s.mem.byteLength) :
    ∃ s', (storeVal op off addr v).run s = .ok ((), s') ∧
      s'.mem.pages = s.mem.pages ∧ s'.globals = s.globals := by
  have hw : ∀ w x, addr.toNat + off + w ≤ s.mem.byteLength →
      ∃ mem', s.mem.writeNatLE (addr.toNat + off) w x = some mem' ∧ mem'.pages = s.mem.pages := by
    intro w x hb
    exact ⟨Memory.writeNatLE.go (addr.toNat + off) x w 0 s.mem, by simp [Memory.writeNatLE, hb],
      writeNatLE_go_pages _ _ _ _ _⟩
  obtain ⟨mem', hmem', hp⟩ : ∃ mem', Eval.evalStore op { offset := off } addr v s.mem = .ok mem' ∧
      mem'.pages = s.mem.pages := by
    cases op <;> rcases v with x | x <;> simp [Val.valType] at hty <;>
      simp only [storeWidth] at h <;>
      obtain ⟨m', hm', hp'⟩ := hw _ x.toNat h <;>
      exact ⟨m', by simp [Eval.evalStore, hm'], hp'⟩
  refine ⟨{ s with mem := mem' }, ?_, hp, rfl⟩
  simp [storeVal, hmem', StateT.run, bind, StateT.bind, get, getThe, MonadStateOf.get, StateT.get,
    set, StateT.set, Except.bind, pure, Except.pure]

/-- An in-bounds `i32` load succeeds without changing the state. -/
theorem loadI32_ok (op : LoadOp) (off : Nat) (addr : BitVec 32) (s : Machine G)
    (hty : op = .i32Load ∨ op = .i32Load8_s ∨ op = .i32Load8_u ∨ op = .i32Load16_s ∨ op = .i32Load16_u)
    (h : addr.toNat + off + loadWidth op ≤ s.mem.byteLength) :
    ∃ v, (loadI32 op off addr).run s = .ok (v, s) := by
  rcases hty with rfl | rfl | rfl | rfl | rfl <;> simp only [loadWidth] at h <;>
    exact ⟨_, by simp [loadI32, Eval.evalLoad, Memory.readNatLE, h, StateT.run, bind, StateT.bind,
      get, getThe, MonadStateOf.get, StateT.get, Except.bind, pure, Except.pure]; rfl⟩

end QipWasm.Gen

/-! ### Control-flow rewriting lemmas -/

namespace QipWasm.Gen

variable {G L α β : Type}

theorem run_bind_ok {x : M G α} {f : α → M G β} {s s' : Machine G} {a : α}
    (h : x.run s = .ok (a, s')) : (x >>= f).run s = (f a).run s' := by
  simp only [StateT.run_bind, h]; rfl

theorem run_pure (a : α) (s : Machine G) : (pure a : M G α).run s = .ok (a, s) := rfl

theorem seq_fall {x : M G (Exit L)} {k : L → M G (Exit L)} {s s' : Machine G} {l : L}
    (h : x.run s = .ok (.fall l, s')) : (seq x k).run s = (k l).run s' := by
  simp only [seq]; rw [run_bind_ok h]

theorem seq_br {x : M G (Exit L)} {k : L → M G (Exit L)} {s s' : Machine G} {l : L} {n : Nat}
    (h : x.run s = .ok (.br n l, s')) : (seq x k).run s = .ok (.br n l, s') := by
  simp only [seq]; rw [run_bind_ok h]; rfl

theorem block_fall {x : M G (Exit L)} {s s' : Machine G} {l : L}
    (h : x.run s = .ok (.fall l, s')) : (block x).run s = .ok (.fall l, s') := by
  simp only [block]; rw [run_bind_ok h]; rfl

theorem block_br0 {x : M G (Exit L)} {s s' : Machine G} {l : L}
    (h : x.run s = .ok (.br 0 l, s')) : (block x).run s = .ok (.fall l, s') := by
  simp only [block]; rw [run_bind_ok h]; rfl

@[simp] theorem bool32_ne_zero (b : Bool) : (bool32 b != 0#32) = b := by
  cases b <;> decide

end QipWasm.Gen

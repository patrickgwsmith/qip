import Std.Tactic.BVDecide
import QipWasm.Examples

/-!
# Example Formal Proofs Over the QIP Wasm Interpreter

Demonstrates the verification workflows enabled by a total, fuel-bounded Lean
reference interpreter:
1. Proving universal equivalence (`∀ x : BitVec 32`) between two Wasm AST
   implementations (branched `abs32` vs branchless bit-twiddling `abs32`).
2. Proving exact Wasm trap behavior (`i32.div_s` overflow vs `i32.rem_s`).
3. Proving concrete equivalence of `text/hello.wat` and `text/hello-naive.wat`,
   plus a 3-step termination bound for `bytes/identity.wat`.
4. Proving strict-profile rejection of recursive call graphs.
-/

namespace QipWasm.Proofs

/-! ### 1. Universal Equivalence: Branched vs Branchless `i32` Absolute Value -/

/-- Branched implementation: `if (x <s 0) then (0 - x) else x`. -/
def absBranchedModule : Module :=
  { funcs := #[
      { name := "abs"
        params := [.i32]
        results := [.i32]
        body := [
          .localGet 0, .i32Const 0#32, .i32Rel .lt_s,
          .if_ (BlockType.val .i32)
            [.i32Const 0#32, .localGet 0, .i32Bin .sub]
            [.localGet 0]
        ] }
    ]
    exports := [{ name := "abs", kind := .func 0 }] }

/-- Branchless implementation: `let m = x >>s 31; (x ^ m) - m`. -/
def absBranchlessModule : Module :=
  { funcs := #[
      { name := "abs"
        params := [.i32]
        results := [.i32]
        locals := [.i32]
        body := [
          .localGet 0, .i32Const 31#32, .i32Bin .shr_s, .localTee 1,
          .localGet 0, .i32Bin .xor,
          .localGet 1, .i32Bin .sub
        ] }
    ]
    exports := [{ name := "abs", kind := .func 0 }] }

private def evalSingleI32 (m : Module) (fuel : Nat) (x : BitVec 32) : Option (BitVec 32) :=
  match Instance.instantiate m with
  | .error _ => none
  | .ok inst =>
    match Eval.callExport inst fuel "abs" [.i32 x] with
    | .ok (.ok [.i32 res] _ _) => some res
    | _ => none

/--
Bitvector identity behind branchless `abs`: for every 32-bit integer `x`
(including `INT32_MIN`), `((x >>>s 31) ^^^ x) - (x >>>s 31)` equals
`if x <s 0 then 0 - x else x`.
-/
theorem branchless_abs32_bv_eq (x : BitVec 32) :
    (x.sshiftRight 31 ^^^ x) - x.sshiftRight 31 =
      if x.slt 0#32 then 0#32 - x else x := by
  bv_decide

private theorem eval_absBranchless (x : BitVec 32) :
    evalSingleI32 absBranchlessModule 20 x =
      some ((x.sshiftRight 31 ^^^ x) - x.sshiftRight 31) := rfl

private def absBranchedInitState (x : BitVec 32) : State :=
  { mem := none
    globals := #[]
    frame := {
      funcIdx := 0
      locals := #[.i32 x]
      resultArity := 1
      labels := []
      code := [
        .localGet 0, .i32Const 0#32, .i32Rel .lt_s,
        .if_ (BlockType.val .i32)
          [.i32Const 0#32, .localGet 0, .i32Bin .sub]
          [.localGet 0]
      ]
      stack := []
    }
    callStack := []
    steps := 0 }

private theorem eval_absBranched_to_run (x : BitVec 32) :
    evalSingleI32 absBranchedModule 20 x =
      match Eval.run absBranchedModule 20 (absBranchedInitState x) with
      | .ok [.i32 res] _ _ => some res
      | _ => none := by
  have hinst :
      Instance.instantiate absBranchedModule =
        .ok { mod := absBranchedModule, mem := none, globals := #[] } := rfl
  have hexp : absBranchedModule.findExport "abs" = some (.func 0) := rfl
  have hinit :
      Eval.initCall { mod := absBranchedModule, mem := none, globals := #[] } 0 [.i32 x] =
        .ok (absBranchedInitState x) := rfl
  unfold evalSingleI32
  rw [hinst]
  simp only [Eval.callExport, Eval.callFunc, hexp, hinit, Bind.bind, Except.bind]
  cases Eval.run absBranchedModule 20 (absBranchedInitState x) with
  | trapped _ _ => rfl
  | outOfFuel _ => rfl
  | ok vs _ _ =>
    cases vs with
    | nil => rfl
    | cons v rest => cases v <;> cases rest <;> rfl

private theorem eval_absBranched_step3 (x : BitVec 32) :
    Eval.run absBranchedModule 20 (absBranchedInitState x) =
      Eval.run absBranchedModule 17
        { mem := none
          globals := #[]
          frame := {
            funcIdx := 0
            locals := #[.i32 x]
            resultArity := 1
            labels := []
            code := [.if_ (BlockType.val .i32)
              [.i32Const 0#32, .localGet 0, .i32Bin .sub]
              [.localGet 0]]
            stack := [Val.ofBool (x.slt 0#32)]
          }
          callStack := []
          steps := 3 } := rfl

private theorem eval_absBranched_neg {x : BitVec 32} (h : x.slt 0#32 = true) :
    evalSingleI32 absBranchedModule 20 x = some (0#32 - x) := by
  rw [eval_absBranched_to_run, eval_absBranched_step3, h]
  rfl

private theorem eval_absBranched_nonneg {x : BitVec 32} (h : x.slt 0#32 = false) :
    evalSingleI32 absBranchedModule 20 x = some x := by
  rw [eval_absBranched_to_run, eval_absBranched_step3, h]
  rfl

/--
The branched and branchless Wasm modules return the exact same `i32` for every
32-bit input `x` (all 2^32 values, including `INT32_MIN`) within 20 fuel steps.
-/
theorem abs_branched_eq_branchless (x : BitVec 32) :
    evalSingleI32 absBranchedModule 20 x = evalSingleI32 absBranchlessModule 20 x := by
  rw [eval_absBranchless]
  have hbv := branchless_abs32_bv_eq x
  cases h : x.slt 0#32
  · rw [eval_absBranched_nonneg h, hbv, h]
    rfl
  · rw [eval_absBranched_neg h, hbv, h]
    rfl

/-! ### 2. Exact Wasm `i32.div_s` Overflow Trap vs `i32.rem_s` Non-Trap -/

def divSModule : Module :=
  { funcs := #[
      { name := "div_s", params := [.i32, .i32], results := [.i32],
        body := [.localGet 0, .localGet 1, .i32Bin .div_s] }
    ]
    exports := [{ name := "div_s", kind := .func 0 }] }

def remSModule : Module :=
  { funcs := #[
      { name := "rem_s", params := [.i32, .i32], results := [.i32],
        body := [.localGet 0, .localGet 1, .i32Bin .rem_s] }
    ]
    exports := [{ name := "rem_s", kind := .func 0 }] }

theorem i32_div_s_min_neg1_traps :
    (do
      let inst ← Instance.instantiate divSModule |>.toOption
      match Eval.callExport inst 10 "div_s" [.i32 (BitVec.intMin 32), .i32 (BitVec.allOnes 32)] with
      | .ok (.trapped t _) => some t
      | _ => none) = some .integerOverflow := by
  decide

theorem i32_rem_s_min_neg1_is_zero :
    (do
      let inst ← Instance.instantiate remSModule |>.toOption
      match Eval.callExport inst 10 "rem_s" [.i32 (BitVec.intMin 32), .i32 (BitVec.allOnes 32)] with
      | .ok (.ok [.i32 v] _ _) => some v
      | _ => none) = some 0#32 := by
  decide

/-! ### 3. QIP Component Theorems (`bytes/identity.wat` and `text/hello.wat`) -/

private def runContentOutput (m : Module) (fuel : Nat) (input : ByteArray) : Option ByteArray :=
  match Content.runContent m fuel input with
  | .accepted out _ _ => some out
  | _ => none

/-- `text/hello.wat` and `text/hello-naive.wat` produce identical bytes on empty input. -/
theorem hello_eq_helloNaive_empty :
    runContentOutput Examples.helloModule 200 ByteArray.empty =
      runContentOutput Examples.helloNaiveModule 200 ByteArray.empty := by
  native_decide

/-- `text/hello.wat` and `text/hello-naive.wat` produce identical bytes on `"QIP"`. -/
theorem hello_eq_helloNaive_qip :
    runContentOutput Examples.helloModule 400 "QIP".toUTF8 =
      runContentOutput Examples.helloNaiveModule 400 "QIP".toUTF8 := by
  native_decide

/-- `bytes/identity.wat` terminates in 3 steps on `"hello"`. -/
theorem identity_terminates_in_3_steps :
    (match Content.runContent Examples.identityModule 10 "hello".toUTF8 with
     | .accepted out _ steps => some (out.data, steps)
     | _ => none) = some ("hello".toUTF8.data, 3) := by
  native_decide

/-! ### 4. Strict Profile Rejects Recursive Call Graphs -/

def recursiveModule : Module :=
  { memory := some { pages := 1, maxPages := some 1 }
    funcs := #[
      { name := "output_bytes_cap", results := [.i32], body := [.i32Const 16#32] },
      { name := "render", params := [.i32], results := [.i64],
        body := [.localGet 0, .call 1] }
    ]
    exports := [
      { name := "memory", kind := .memory },
      { name := "output_bytes_cap", kind := .func 0 },
      { name := "render", kind := .func 1 }
    ] }

theorem strict_profile_rejects_recursion :
    (match Content.init recursiveModule with
     | .error e => some e
     | .ok _ => none) = some .recursiveCallGraph := by
  native_decide

end QipWasm.Proofs

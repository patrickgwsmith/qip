import QipWasm.Syntax
import QipWasm.Memory
import QipWasm.Numeric

/-!
# Total Fuel-Bounded WebAssembly Evaluator

Small-step execution engine for the integer-only QIP WebAssembly subset.
Every function in this module is total (no `partial`, no `unsafe`): execution
recurses structurally on `fuel : Nat`, making both `#eval` execution and formal
proofs straightforward.
-/

namespace QipWasm

/-- Runtime traps during WebAssembly execution. -/
inductive Trap where
  | explicitUnreachable
  | outOfBoundsMemory
  | divideByZero
  | integerOverflow
  | invalidControl
  | invalidIndex
  | typeMismatch
  | stackUnderflow
  | immutableGlobal
  | noMemory
  deriving DecidableEq, Repr, BEq

/-- Errors while instantiating a module. -/
inductive InstantiationError where
  | invalidMemoryLimits
  | dataWithoutMemory
  | dataOutOfBounds
  | globalInitTypeMismatch
  deriving DecidableEq, Repr, BEq

/-- Errors before entering an exported function call. -/
inductive CallError where
  | missingExport (name : String)
  | exportNotFunction (name : String)
  | invalidFuncIndex (idx : Nat)
  | arityMismatch (expected actual : Nat)
  | argTypeMismatch (index : Nat) (expected actual : ValType)
  deriving DecidableEq, Repr, BEq

/-- Mutable runtime cell for a module global. -/
structure GlobalInstance where
  valType : ValType
  mutable : Bool
  value : Val
  deriving DecidableEq, Repr, BEq

/-- An instantiated QIP WebAssembly module. -/
structure Instance where
  mod : Module
  mem : Option Memory
  globals : Array GlobalInstance
  deriving Repr

namespace Instance

private def applyDataSegments (mem : Memory) : List DataSegment → Except InstantiationError Memory
  | [] => .ok mem
  | seg :: rest =>
    match mem.writeBytes seg.offset seg.bytes with
    | some mem' => applyDataSegments mem' rest
    | none => .error .dataOutOfBounds

private def initGlobals (gs : Array Global) : Except InstantiationError (Array GlobalInstance) :=
  gs.foldlM (init := #[]) fun acc g =>
    if g.init.valType == g.valType then
      .ok (acc.push { valType := g.valType, mutable := g.mutable, value := g.init })
    else
      .error .globalInitTypeMismatch

/-- Instantiate a module: allocate fixed memory, apply active data segments, and initialize globals. -/
def instantiate (m : Module) : Except InstantiationError Instance := do
  let globals ← initGlobals m.globals
  let mem ←
    match m.memory with
    | none =>
      if m.data.isEmpty then .ok none else .error .dataWithoutMemory
    | some spec =>
      match spec.maxPages with
      | some maxP =>
        if spec.pages > maxP then
          .error .invalidMemoryLimits
        else
          some <$> applyDataSegments (Memory.empty spec.pages) m.data
      | none =>
        some <$> applyDataSegments (Memory.empty spec.pages) m.data
  .ok { mod := m, mem := mem, globals := globals }

end Instance

/-- Whether a structured control label exits forward (`block`/`if`) or loops back (`loop`). -/
inductive LabelKind where
  | block
  | loop (body : List Instr)
  deriving Repr, BEq

/-- Active structured control label inside a call frame. -/
structure Label where
  kind : LabelKind
  /-- Number of operand values carried on a branch targeting this label. -/
  branchArity : Nat
  /-- Number of operand values produced when falling off the end of this label. -/
  resultArity : Nat
  /-- Caller block's operand stack below this label's own operands. -/
  savedStack : List Val
  /-- Instructions following this structured block. -/
  rest : List Instr
  deriving Repr, BEq

/-- Active function call frame. -/
structure Frame where
  funcIdx : Nat
  locals : Array Val
  resultArity : Nat
  labels : List Label
  code : List Instr
  stack : List Val
  deriving Repr, BEq

/-- Complete machine state for one execution step. -/
structure State where
  mem : Option Memory
  globals : Array GlobalInstance
  frame : Frame
  callStack : List Frame
  steps : Nat := 0
  deriving Repr

/-- Result of executing a single small step. -/
inductive StepOutcome where
  | running (state : State)
  | halted (results : List Val) (mem : Option Memory) (globals : Array GlobalInstance) (steps : Nat)
  | trapped (trap : Trap) (steps : Nat)
  deriving Repr

/-- Result of running for up to `fuel` steps. -/
inductive RunOutcome where
  | ok (results : List Val) (inst : Instance) (steps : Nat)
  | trapped (trap : Trap) (steps : Nat)
  | outOfFuel (state : State)
  deriving Repr

namespace Eval

private def popN : Nat → List Val → Option (List Val × List Val)
  | 0, s => some ([], s)
  | n + 1, v :: rest => do
    let (taken, rem) ← popN n rest
    some (v :: taken, rem)
  | _ + 1, [] => none

private def popVal : List Val → Except Trap (Val × List Val)
  | v :: rest => .ok (v, rest)
  | [] => .error .stackUnderflow

private def popI32 : List Val → Except Trap (BitVec 32 × List Val)
  | .i32 v :: rest => .ok (v, rest)
  | .i64 _ :: _ => .error .typeMismatch
  | [] => .error .stackUnderflow

private def popI64 : List Val → Except Trap (BitVec 64 × List Val)
  | .i64 v :: rest => .ok (v, rest)
  | .i32 _ :: _ => .error .typeMismatch
  | [] => .error .stackUnderflow

private def numericTrapToTrap : NumericTrap → Trap
  | .divideByZero => .divideByZero
  | .integerOverflow => .integerOverflow

def evalLoad (op : LoadOp) (memarg : MemArg) (addr : BitVec 32) (mem : Memory) :
    Except Trap Val :=
  let ea := addr.toNat + memarg.offset
  let read (w : Nat) : Except Trap Nat :=
    match mem.readNatLE ea w with
    | some n => .ok n
    | none => .error .outOfBoundsMemory
  match op with
  | .i32Load => do let n ← read 4; .ok (.i32 (BitVec.ofNat 32 n))
  | .i64Load => do let n ← read 8; .ok (.i64 (BitVec.ofNat 64 n))
  | .i32Load8_u => do let n ← read 1; .ok (.i32 (BitVec.ofNat 32 n))
  | .i32Load8_s => do let n ← read 1; .ok (.i32 ((BitVec.ofNat 8 n).signExtend 32))
  | .i32Load16_u => do let n ← read 2; .ok (.i32 (BitVec.ofNat 32 n))
  | .i32Load16_s => do let n ← read 2; .ok (.i32 ((BitVec.ofNat 16 n).signExtend 32))
  | .i64Load8_u => do let n ← read 1; .ok (.i64 (BitVec.ofNat 64 n))
  | .i64Load8_s => do let n ← read 1; .ok (.i64 ((BitVec.ofNat 8 n).signExtend 64))
  | .i64Load16_u => do let n ← read 2; .ok (.i64 (BitVec.ofNat 64 n))
  | .i64Load16_s => do let n ← read 2; .ok (.i64 ((BitVec.ofNat 16 n).signExtend 64))
  | .i64Load32_u => do let n ← read 4; .ok (.i64 (BitVec.ofNat 64 n))
  | .i64Load32_s => do let n ← read 4; .ok (.i64 ((BitVec.ofNat 32 n).signExtend 64))

def evalStore (op : StoreOp) (memarg : MemArg) (addr : BitVec 32) (v : Val)
    (mem : Memory) : Except Trap Memory :=
  let ea := addr.toNat + memarg.offset
  let write (w val : Nat) : Except Trap Memory :=
    match mem.writeNatLE ea w val with
    | some mem' => .ok mem'
    | none => .error .outOfBoundsMemory
  match op, v with
  | .i32Store, .i32 x => write 4 x.toNat
  | .i64Store, .i64 x => write 8 x.toNat
  | .i32Store8, .i32 x => write 1 x.toNat
  | .i32Store16, .i32 x => write 2 x.toNat
  | .i64Store8, .i64 x => write 1 x.toNat
  | .i64Store16, .i64 x => write 2 x.toNat
  | .i64Store32, .i64 x => write 4 x.toNat
  | _, _ => .error .typeMismatch

private def doReturn (st : State) : StepOutcome :=
  let nextSteps := st.steps + 1
  match popN st.frame.resultArity st.frame.stack with
  | none => .trapped .stackUnderflow nextSteps
  | some (retVals, _) =>
    match st.callStack with
    | [] => .halted retVals.reverse st.mem st.globals nextSteps
    | caller :: restCallers =>
      let caller' := { caller with stack := retVals ++ caller.stack }
      .running { st with frame := caller', callStack := restCallers, steps := nextSteps }

private def doBranch (depth : Nat) (st : State) (curStack : List Val) : StepOutcome :=
  let nextSteps := st.steps + 1
  let labels := st.frame.labels
  if depth > labels.length then
    .trapped .invalidControl nextSteps
  else if depth == labels.length then
    doReturn { st with frame := { st.frame with stack := curStack } }
  else
    match labels[depth]? with
    | none => .trapped .invalidControl nextSteps
    | some lbl =>
      let outerLabels := labels.drop (depth + 1)
      match popN lbl.branchArity curStack with
      | none => .trapped .stackUnderflow nextSteps
      | some (carry, _) =>
        match lbl.kind with
        | .block =>
          let frame' := {
            st.frame with
            labels := outerLabels
            code := lbl.rest
            stack := carry ++ lbl.savedStack
          }
          .running { st with frame := frame', steps := nextSteps }
        | .loop body =>
          let frame' := {
            st.frame with
            labels := lbl :: outerLabels
            code := body
            stack := carry
          }
          .running { st with frame := frame', steps := nextSteps }

private def checkArgTypes : Nat → List ValType → List Val → Except CallError Unit
  | _, [], [] => .ok ()
  | idx, t :: ts, v :: vs =>
    if v.valType == t then
      checkArgTypes (idx + 1) ts vs
    else
      .error (.argTypeMismatch idx t v.valType)
  | _, ts, vs => .error (.arityMismatch ts.length vs.length)

private def checkTypesMatch : List ValType → List Val → Bool
  | [], [] => true
  | t :: ts, v :: vs => v.valType == t && checkTypesMatch ts vs
  | _, _ => false

private def withNext (st : State) (code : List Instr) (stack : List Val)
    (mem : Option Memory := st.mem) (globals : Array GlobalInstance := st.globals)
    (locals : Array Val := st.frame.locals) : StepOutcome :=
  .running {
    st with
    mem := mem
    globals := globals
    frame := { st.frame with locals := locals, code := code, stack := stack }
    steps := st.steps + 1
  }

/-- Execute one small step of the WebAssembly state machine. -/
def step (m : Module) (st : State) : StepOutcome :=
  let nextSteps := st.steps + 1
  match st.frame.code with
  | [] =>
    match st.frame.labels with
    | [] => doReturn st
    | lbl :: outerLabels =>
      match popN lbl.resultArity st.frame.stack with
      | none => .trapped .stackUnderflow nextSteps
      | some (res, _) =>
        let frame' := {
          st.frame with
          labels := outerLabels
          code := lbl.rest
          stack := res ++ lbl.savedStack
        }
        .running { st with frame := frame', steps := nextSteps }
  | instr :: rest =>
    match instr with
    | .unreachable =>
      .trapped .explicitUnreachable nextSteps

    | .nop =>
      withNext st rest st.frame.stack

    | .block bt body =>
      match popN bt.params.length st.frame.stack with
      | none => .trapped .stackUnderflow nextSteps
      | some (blockArgs, saved) =>
        let lbl : Label := {
          kind := .block
          branchArity := bt.results.length
          resultArity := bt.results.length
          savedStack := saved
          rest := rest
        }
        let frame' := {
          st.frame with
          labels := lbl :: st.frame.labels
          code := body
          stack := blockArgs
        }
        .running { st with frame := frame', steps := nextSteps }

    | .loop bt body =>
      match popN bt.params.length st.frame.stack with
      | none => .trapped .stackUnderflow nextSteps
      | some (loopArgs, saved) =>
        let lbl : Label := {
          kind := .loop body
          branchArity := bt.params.length
          resultArity := bt.results.length
          savedStack := saved
          rest := rest
        }
        let frame' := {
          st.frame with
          labels := lbl :: st.frame.labels
          code := body
          stack := loopArgs
        }
        .running { st with frame := frame', steps := nextSteps }

    | .if_ bt thenBody elseBody =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (cond, s1) =>
        match popN bt.params.length s1 with
        | none => .trapped .stackUnderflow nextSteps
        | some (blockArgs, saved) =>
          let chosen := if cond != 0#32 then thenBody else elseBody
          let lbl : Label := {
            kind := .block
            branchArity := bt.results.length
            resultArity := bt.results.length
            savedStack := saved
            rest := rest
          }
          let frame' := {
            st.frame with
            labels := lbl :: st.frame.labels
            code := chosen
            stack := blockArgs
          }
          .running { st with frame := frame', steps := nextSteps }

    | .br depth =>
      doBranch depth st st.frame.stack

    | .brIf depth =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (cond, s1) =>
        if cond == 0#32 then
          withNext st rest s1
        else
          doBranch depth st s1

    | .brTable targets defaultTarget =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (idx, s1) =>
        let depth := targets[idx.toNat]?.getD defaultTarget
        doBranch depth st s1

    | .return_ =>
      doReturn st

    | .call funcIdx =>
      match m.funcs[funcIdx]? with
      | none => .trapped .invalidIndex nextSteps
      | some callee =>
        match popN callee.params.length st.frame.stack with
        | none => .trapped .stackUnderflow nextSteps
        | some (argsRev, s1) =>
          let args := argsRev.reverse
          if !checkTypesMatch callee.params args then
            .trapped .typeMismatch nextSteps
          else
            let callerFrame := { st.frame with code := rest, stack := s1 }
            let calleeLocals := (args ++ callee.locals.map Val.default).toArray
            let calleeFrame : Frame := {
              funcIdx := funcIdx
              locals := calleeLocals
              resultArity := callee.results.length
              labels := []
              code := callee.body
              stack := []
            }
            .running {
              st with
              frame := calleeFrame
              callStack := callerFrame :: st.callStack
              steps := nextSteps
            }

    | .drop =>
      match popVal st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (_, s1) => withNext st rest s1

    | .select =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (cond, s1) =>
        match popVal s1 with
        | .error t => .trapped t nextSteps
        | .ok (v2, s2) =>
          match popVal s2 with
          | .error t => .trapped t nextSteps
          | .ok (v1, s3) =>
            if v1.valType != v2.valType then
              .trapped .typeMismatch nextSteps
            else
              let chosen := if cond != 0#32 then v1 else v2
              withNext st rest (chosen :: s3)

    | .localGet idx =>
      match st.frame.locals[idx]? with
      | none => .trapped .invalidIndex nextSteps
      | some v => withNext st rest (v :: st.frame.stack)

    | .localSet idx =>
      match popVal st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) =>
        match st.frame.locals[idx]? with
        | none => .trapped .invalidIndex nextSteps
        | some old =>
          if v.valType != old.valType then
            .trapped .typeMismatch nextSteps
          else
            withNext st rest s1 (locals := st.frame.locals.set! idx v)

    | .localTee idx =>
      match st.frame.stack with
      | [] => .trapped .stackUnderflow nextSteps
      | v :: _ =>
        match st.frame.locals[idx]? with
        | none => .trapped .invalidIndex nextSteps
        | some old =>
          if v.valType != old.valType then
            .trapped .typeMismatch nextSteps
          else
            withNext st rest st.frame.stack (locals := st.frame.locals.set! idx v)

    | .globalGet idx =>
      match st.globals[idx]? with
      | none => .trapped .invalidIndex nextSteps
      | some g => withNext st rest (g.value :: st.frame.stack)

    | .globalSet idx =>
      match popVal st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) =>
        match st.globals[idx]? with
        | none => .trapped .invalidIndex nextSteps
        | some g =>
          if !g.mutable then
            .trapped .immutableGlobal nextSteps
          else if v.valType != g.valType then
            .trapped .typeMismatch nextSteps
          else
            let g' := { g with value := v }
            withNext st rest s1 (globals := st.globals.set! idx g')

    | .load op memarg =>
      match st.mem with
      | none => .trapped .noMemory nextSteps
      | some mem =>
        match popI32 st.frame.stack with
        | .error t => .trapped t nextSteps
        | .ok (addr, s1) =>
          match evalLoad op memarg addr mem with
          | .error t => .trapped t nextSteps
          | .ok v => withNext st rest (v :: s1)

    | .store op memarg =>
      match st.mem with
      | none => .trapped .noMemory nextSteps
      | some mem =>
        match popVal st.frame.stack with
        | .error t => .trapped t nextSteps
        | .ok (v, s1) =>
          match popI32 s1 with
          | .error t => .trapped t nextSteps
          | .ok (addr, s2) =>
            match evalStore op memarg addr v mem with
            | .error t => .trapped t nextSteps
            | .ok mem' => withNext st rest s2 (mem := some mem')

    | .memorySize =>
      match st.mem with
      | none => .trapped .noMemory nextSteps
      | some mem =>
        withNext st rest (Val.ofNat32 mem.pages :: st.frame.stack)

    | .memoryCopy =>
      match st.mem with
      | none => .trapped .noMemory nextSteps
      | some mem =>
        match popI32 st.frame.stack with
        | .error t => .trapped t nextSteps
        | .ok (len, s1) =>
          match popI32 s1 with
          | .error t => .trapped t nextSteps
          | .ok (src, s2) =>
            match popI32 s2 with
            | .error t => .trapped t nextSteps
            | .ok (dst, s3) =>
              match mem.copy dst.toNat src.toNat len.toNat with
              | none => .trapped .outOfBoundsMemory nextSteps
              | some mem' => withNext st rest s3 (mem := some mem')

    | .memoryFill =>
      match st.mem with
      | none => .trapped .noMemory nextSteps
      | some mem =>
        match popI32 st.frame.stack with
        | .error t => .trapped t nextSteps
        | .ok (len, s1) =>
          match popI32 s1 with
          | .error t => .trapped t nextSteps
          | .ok (val, s2) =>
            match popI32 s2 with
            | .error t => .trapped t nextSteps
            | .ok (dst, s3) =>
              let byte := UInt8.ofNat (val.toNat % 256)
              match mem.fill dst.toNat byte len.toNat with
              | none => .trapped .outOfBoundsMemory nextSteps
              | some mem' => withNext st rest s3 (mem := some mem')

    | .i32Const v =>
      withNext st rest (.i32 v :: st.frame.stack)

    | .i64Const v =>
      withNext st rest (.i64 v :: st.frame.stack)

    | .i32Eqz =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (Val.ofBool (v == 0#32) :: s1)

    | .i32Rel op =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (b, s1) =>
        match popI32 s1 with
        | .error t => .trapped t nextSteps
        | .ok (a, s2) => withNext st rest (Val.ofBool (Numeric.evalIRel op a b) :: s2)

    | .i32Un op =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (.i32 (Numeric.evalI32Un op v) :: s1)

    | .i32Bin op =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (b, s1) =>
        match popI32 s1 with
        | .error t => .trapped t nextSteps
        | .ok (a, s2) =>
          match Numeric.evalIBin op a b with
          | .error nt => .trapped (numericTrapToTrap nt) nextSteps
          | .ok res => withNext st rest (.i32 res :: s2)

    | .i64Eqz =>
      match popI64 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (Val.ofBool (v == 0#64) :: s1)

    | .i64Rel op =>
      match popI64 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (b, s1) =>
        match popI64 s1 with
        | .error t => .trapped t nextSteps
        | .ok (a, s2) => withNext st rest (Val.ofBool (Numeric.evalIRel op a b) :: s2)

    | .i64Un op =>
      match popI64 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (.i64 (Numeric.evalI64Un op v) :: s1)

    | .i64Bin op =>
      match popI64 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (b, s1) =>
        match popI64 s1 with
        | .error t => .trapped t nextSteps
        | .ok (a, s2) =>
          match Numeric.evalIBin op a b with
          | .error nt => .trapped (numericTrapToTrap nt) nextSteps
          | .ok res => withNext st rest (.i64 res :: s2)

    | .i32WrapI64 =>
      match popI64 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (.i32 (v.truncate 32) :: s1)

    | .i64ExtendI32S =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (.i64 (v.signExtend 64) :: s1)

    | .i64ExtendI32U =>
      match popI32 st.frame.stack with
      | .error t => .trapped t nextSteps
      | .ok (v, s1) => withNext st rest (.i64 (v.zeroExtend 64) :: s1)

/-- Run the state machine for at most `fuel` steps (structurally terminating on `fuel`). -/
def run (m : Module) : Nat → State → RunOutcome
  | 0, st => .outOfFuel st
  | fuel + 1, st =>
    match step m st with
    | .running st' => run m fuel st'
    | .halted results mem globals steps =>
      .ok results { mod := m, mem := mem, globals := globals } steps
    | .trapped trap steps =>
      .trapped trap steps

/-- Build the initial machine state for calling function `funcIdx` with `args`. -/
def initCall (inst : Instance) (funcIdx : Nat) (args : List Val) : Except CallError State := do
  let some f := inst.mod.funcs[funcIdx]?
    | .error (.invalidFuncIndex funcIdx)
  if args.length != f.params.length then
    .error (.arityMismatch f.params.length args.length)
  checkArgTypes 0 f.params args
  let locals := (args ++ f.locals.map Val.default).toArray
  let frame : Frame := {
    funcIdx := funcIdx
    locals := locals
    resultArity := f.results.length
    labels := []
    code := f.body
    stack := []
  }
  .ok {
    mem := inst.mem
    globals := inst.globals
    frame := frame
    callStack := []
    steps := 0
  }

/-- Call function `funcIdx` on `inst` with at most `fuel` steps. -/
def callFunc (inst : Instance) (fuel : Nat) (funcIdx : Nat) (args : List Val) :
    Except CallError RunOutcome := do
  let st ← initCall inst funcIdx args
  .ok (run inst.mod fuel st)

/-- Call an exported function by name on `inst` with at most `fuel` steps. -/
def callExport (inst : Instance) (fuel : Nat) (name : String) (args : List Val) :
    Except CallError RunOutcome := do
  match inst.mod.findExport name with
  | none => .error (.missingExport name)
  | some (.func idx) => callFunc inst fuel idx args
  | some _ => .error (.exportNotFunction name)

/-! ### Fuel Monotonicity Lemmas -/

theorem run_ok_mono {m : Module} {fuel fuel' : Nat} {st : State}
    {vals : List Val} {inst' : Instance} {steps : Nat}
    (h : run m fuel st = .ok vals inst' steps) (hle : fuel ≤ fuel') :
    run m fuel' st = .ok vals inst' steps := by
  induction fuel generalizing fuel' st with
  | zero => simp [run] at h
  | succ f ih =>
    cases fuel' with
    | zero => omega
    | succ f' =>
      simp only [run] at h ⊢
      cases hs : step m st with
      | running st' =>
        rw [hs] at h
        exact ih h (Nat.le_of_succ_le_succ hle)
      | halted results mem globals s =>
        rw [hs] at h
        exact h
      | trapped trap s =>
        rw [hs] at h
        cases h

theorem run_trapped_mono {m : Module} {fuel fuel' : Nat} {st : State}
    {trap : Trap} {steps : Nat}
    (h : run m fuel st = .trapped trap steps) (hle : fuel ≤ fuel') :
    run m fuel' st = .trapped trap steps := by
  induction fuel generalizing fuel' st with
  | zero => simp [run] at h
  | succ f ih =>
    cases fuel' with
    | zero => omega
    | succ f' =>
      simp only [run] at h ⊢
      cases hs : step m st with
      | running st' =>
        rw [hs] at h
        exact ih h (Nat.le_of_succ_le_succ hle)
      | halted results mem globals s =>
        rw [hs] at h
        cases h
      | trapped t s =>
        rw [hs] at h
        exact h

end Eval

end QipWasm

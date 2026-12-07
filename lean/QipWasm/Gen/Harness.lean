import QipWasm.Content
import QipWasm.Gen.Runtime

/-!
# Differential Harness: Generated Code vs Interpreter

Runs one QIP Content `render` call through either the interpreter
(`Content.runContent`) or a `Gen.Compiled` module produced by
`lake exe WasmToLean`, and reduces both to a comparable `Outcome` that includes
the final linear memory and globals.
-/

namespace QipWasm.Gen

/-- Observable result of one `render` call. -/
inductive Outcome where
  | accepted (output : List UInt8)
  | rejected (raw : Nat)
  | trapped (t : Trap)
  | outOfFuel
  | contractError (msg : String)
  deriving BEq, Repr

/-- Outcome plus the final machine state (when the call returned normally). -/
structure Observation where
  outcome : Outcome
  memory : Option (List (Nat × UInt8)) := none
  globals : Option (List Val) := none
  deriving BEq, Repr

private def observeInst (o : Outcome) (inst : Instance) : Observation :=
  { outcome := o
    memory := inst.mem.map (·.bytes.toList)
    globals := some (inst.globals.toList.map (·.value)) }

/-- Interpreter side. -/
def observeInterp (m : Module) (fuel : Nat) (input : ByteArray) : Observation :=
  match Content.runContent m fuel input with
  | .accepted out ci _ => observeInst (.accepted out.toList) ci.inst
  | .rejected d ci _ => observeInst (.rejected d.raw) ci.inst
  | .trapped t _ => { outcome := .trapped t }
  | .outOfFuel _ => { outcome := .outOfFuel }
  | .contractError e => { outcome := .contractError (reprStr e) }

/-- Generated-code side (contract validation and input placement reuse `Content`). -/
def observeCompiled (c : Compiled) (m : Module) (fuel : Nat) (input : ByteArray) : Observation :=
  match Content.init m with
  | .error e => { outcome := .contractError (reprStr e) }
  | .ok ci =>
    let prep : Except ContentError Instance :=
      match ci.abi.input, ci.inst.mem with
      | _, none => .error .missingMemory
      | none, some _ => if input.size != 0 then .error .unexpectedInputForGenerator else .ok ci.inst
      | some spec, some mem =>
        if input.size > spec.cap then .error (.inputExceedsCapacity input.size spec.cap)
        else match mem.writeBytes spec.ptr input with
          | none => .error .inputBufferOutOfBounds
          | some mem' => .ok { ci.inst with mem := some mem' }
    match prep with
    | .error e => { outcome := .contractError (reprStr e) }
    | .ok inst =>
      match c.invoke fuel ci.abi.renderFuncIdx [Val.ofNat32 input.size] inst with
      | .error (.trap t) => { outcome := .trapped t }
      | .error .outOfFuel => { outcome := .outOfFuel }
      | .ok ([.i64 bits], inst') =>
        match Content.decodeRenderResult bits with
        | .success ptr size =>
          if size > ci.abi.outputCap then
            { outcome := .contractError (reprStr (ContentError.outputExceedsCapacity size ci.abi.outputCap)) }
          else match inst'.mem.bind (·.readBytes ptr size) with
            | some out => observeInst (.accepted out.toList) inst'
            | none => { outcome := .contractError "output out of bounds" }
        | .rejection raw reserved =>
          -- Mirror `Content.render`'s rejection checks.
          if reserved then { outcome := .contractError (reprStr ContentError.rejectionReservedBitsNonZero) }
          else match ci.abi.failureModesPerInputOffset with
            | none => { outcome := .contractError (reprStr ContentError.rejectionNotDeclared) }
            | some 0 =>
              if raw != 0 then { outcome := .contractError (reprStr ContentError.rejectionDetailNotZero) }
              else observeInst (.rejected 0) inst'
            | some _ => observeInst (.rejected raw) inst'
      | .ok _ => { outcome := .contractError (reprStr ContentError.invalidRenderReturn) }

end QipWasm.Gen

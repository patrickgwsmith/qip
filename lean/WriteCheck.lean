import QipWasm

/-!
# Write-region checker

Usage (from `lean/`):

    lake exe WriteCheck <module.wasm> <input-file> [fuel]

Runs one QIP `render` call under the Lean interpreter, then diffs linear memory
against the state just after the input was written. Every changed byte must lie
inside the declared output region `[output_ptr, output_ptr + output_size)`.
If the run traps or runs out of fuel there is no declared output, so every
changed range is listed for inspection.
-/

open QipWasm

/-- Step until halt/trap/fuel exhaustion, keeping the last running state. -/
def runTracked (m : Module) : Nat → State → (String × Option (List Val) × State)
  | 0, st => ("outOfFuel", none, st)
  | fuel + 1, st =>
    match Eval.step m st with
    | .running st' => runTracked m fuel st'
    | .halted results mem globals steps =>
      ("halted", some results, { st with mem := mem, globals := globals, steps := steps })
    | .trapped trap steps => (s!"trapped {repr trap}", none, { st with steps := steps })

/-- Coalesce sorted addresses into `[lo, hi)` ranges. -/
def ranges (addrs : List Nat) : List (Nat × Nat) :=
  addrs.foldr (init := []) fun a acc =>
    match acc with
    | (lo, hi) :: rest => if a + 1 == lo then (a, hi) :: rest else (a, a + 1) :: acc
    | [] => [(a, a + 1)]

def main (args : List String) : IO UInt32 := do
  let (wasmPath, inputPath, fuel) ← match args with
    | [w, i] => pure (w, i, 50_000_000)
    | [w, i, f] => pure (w, i, f.toNat!)
    | _ => throw (IO.userError "usage: WriteCheck <module.wasm> <input-file> [fuel]")
  let m ← match ← Decode.decodeFile wasmPath with
    | .ok m => pure m
    | .error e => throw (IO.userError s!"decode failed: {repr e}")
  let ci ← match Content.init m with
    | .ok ci => pure ci
    | .error e => throw (IO.userError s!"Content.init failed: {repr e}")
  let input ← IO.FS.readBinFile inputPath
  let some spec := ci.abi.input | throw (IO.userError "module takes no input")
  let some mem0 := ci.inst.mem | throw (IO.userError "no memory")
  let some mem1 := mem0.writeBytes spec.ptr input | throw (IO.userError "input out of bounds")
  let inst := { ci.inst with mem := some mem1 }
  let st0 ← match Eval.initCall inst ci.abi.renderFuncIdx [Val.ofNat32 input.size] with
    | .ok st => pure st
    | .error e => throw (IO.userError s!"initCall failed: {repr e}")
  let (outcome, results, st) := runTracked m fuel st0
  let memLen := mem1.byteLength
  IO.println s!"memory: {memLen} bytes; input_ptr {spec.ptr}, input {input.size} bytes"
  IO.println s!"outcome: {outcome} after {st.steps} steps"
  -- Declared output region, if render returned success.
  let region : Option (Nat × Nat) := match results with
    | some [Val.i64 bits] =>
      match Content.decodeRenderResult bits with
      | .success p n => some (p, p + n)
      | _ => none
    | _ => none
  match region with
  | some (lo, hi) => IO.println s!"declared output: [{lo}, {hi})"
  | none => IO.println "declared output: none"
  let some memEnd := st.mem | throw (IO.userError "no memory after run")
  let changed := memEnd.bytes.foldl (init := #[]) fun acc addr b =>
    -- A new key means the address was stored to (even if the value is 0).
    if !mem1.bytes.contains addr || mem1.bytes.getD addr 0 != b then acc.push addr else acc
  let outside := changed.toList.filter fun a =>
    match region with
    | some (lo, hi) => a < lo || a ≥ hi
    | none => true
  let rs := ranges outside
  IO.println s!"written bytes: {changed.size}; outside declared output: {outside.length}"
  for (lo, hi) in rs.take 20 do
    IO.println s!"  [{lo}, {hi})  ({hi - lo} bytes)"
  if rs.length > 20 then IO.println s!"  ... {rs.length - 20} more ranges"
  return if outside.isEmpty then 0 else 1

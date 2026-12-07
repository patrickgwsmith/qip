import QipWasm.Eval

/-!
# QIP Content Component Contract

Implements the QIP Content component contract (`docs/content-component.md`),
strict-profile static checks (`docs/hard-limits.md`), and integer uniform
setters (`docs/uniforms.md`) on top of the total fuel-bounded evaluator.
-/

namespace QipWasm

/-- Input buffer declaration for a Content transform component. -/
structure InputSpec where
  ptr : Nat
  cap : Nat
  isUtf8 : Bool
  deriving DecidableEq, Repr, BEq

/-- Validated static ABI metadata for a QIP Content component. -/
structure ContentABI where
  memoryPages : Nat
  memoryMaxPages : Nat
  input : Option InputSpec
  outputCap : Nat
  outputIsUtf8 : Bool
  failureModesPerInputOffset : Option Nat
  inputContentType : Option ByteArray
  outputContentType : Option ByteArray
  renderFuncIdx : Nat

instance : Repr ContentABI where
  reprPrec abi _ :=
    s!"ContentABI(pages := {abi.memoryPages}/{abi.memoryMaxPages}, input := {repr abi.input}, outputCap := {abi.outputCap})"

/-- Decoded `i64` return value from `render(i32) -> i64`. -/
inductive RenderResult where
  | success (outputPtr outputSize : Nat)
  | rejection (failureDetail : Nat) (reservedNonZero : Bool)
  deriving DecidableEq, Repr, BEq

/-- Structured failure offset/mode decoded using `failure_modes_per_input_offset`. -/
structure FailureDetail where
  raw : Nat
  inputOffset : Option Nat
  failureMode : Option Nat
  deriving DecidableEq, Repr, BEq

/-- Errors detected when validating or invoking a QIP Content component. -/
inductive ContentError where
  | instantiation (err : InstantiationError)
  | missingMemory
  | missingMemoryExport
  | missingMemoryMax
  | recursiveCallGraph
  | missingExport (name : String)
  | exportNotFunction (name : String)
  | invalidGetterSignature (name : String)
  | nonStaticGetter (name : String)
  | ambiguousInputCapacity
  | partialInputContract
  | missingOutputCapacity
  | ambiguousOutputCapacity
  | inputBufferOutOfBounds
  | activeDataOverlapsInput
  | contentTypePairRequired (prefixName : String)
  | contentTypeOutOfBounds (prefixName : String)
  | invalidRenderSignature
  | unexpectedInputForGenerator
  | inputExceedsCapacity (size cap : Nat)
  | missingUniform (key : String)
  | duplicateUniform (key : String)
  | invalidUniformSignature (name : String)
  | uniformTypeMismatch (key : String) (expected actual : ValType)
  | uniformTrapped (key : String) (trap : Trap)
  | uniformOutOfFuel (key : String)
  | invalidRenderReturn
  | rejectionNotDeclared
  | rejectionReservedBitsNonZero
  | rejectionDetailNotZero
  | outputExceedsCapacity (size cap : Nat)
  | outputOutOfBounds (ptr size memLen : Nat)
  deriving DecidableEq, Repr, BEq

/-- Instantiated QIP Content component with validated static ABI. -/
structure ContentInstance where
  abi : ContentABI
  inst : Instance
  deriving Repr

/-- Outcome of running a QIP Content component's `render` entry point. -/
inductive ContentOutcome where
  | accepted (output : ByteArray) (ci : ContentInstance) (steps : Nat)
  | rejected (detail : FailureDetail) (ci : ContentInstance) (steps : Nat)
  | trapped (trap : Trap) (steps : Nat)
  | outOfFuel (state : State)
  | contractError (err : ContentError)

instance : Repr ContentOutcome where
  reprPrec o _ :=
    match o with
    | .accepted out _ steps => s!"ContentOutcome.accepted(size := {out.size}, steps := {steps})"
    | .rejected detail _ steps => s!"ContentOutcome.rejected({repr detail}, steps := {steps})"
    | .trapped trap steps => s!"ContentOutcome.trapped({repr trap}, steps := {steps})"
    | .outOfFuel st => s!"ContentOutcome.outOfFuel(steps := {st.steps})"
    | .contractError err => s!"ContentOutcome.contractError({repr err})"

namespace Content

/-- Decode the packed unsigned `i64` returned by `render`. -/
def decodeRenderResult (bits : BitVec 64) : RenderResult :=
  let failed := (bits >>> 63) != 0#64
  let mid := ((bits >>> 32) &&& 0x7fffffff#64).toNat
  let low := (bits &&& 0xffffffff#64).toNat
  if failed then
    .rejection low (mid != 0)
  else
    .success mid low

/-- Encode a successful `render` result (`outputPtr < 2^31`, `outputSize < 2^32`). -/
def encodeRenderSuccess (outputPtr outputSize : Nat) : BitVec 64 :=
  ((BitVec.ofNat 64 (outputPtr &&& 0x7fffffff)) <<< 32) ||| (BitVec.ofNat 64 (outputSize &&& 0xffffffff))

/-- Encode a recoverable rejection `render` result. -/
def encodeRenderRejection (failureDetail : Nat := 0) : BitVec 64 :=
  (1#64 <<< 63) ||| (BitVec.ofNat 64 (failureDetail &&& 0xffffffff))

-- Collect direct `call` targets inside an instruction list (structural recursion).
mutual
  private def instrCalls : Instr → List Nat
    | .call idx => [idx]
    | .block _ body => instrListCalls body
    | .loop _ body => instrListCalls body
    | .if_ _ t e => instrListCalls t ++ instrListCalls e
    | _ => []

  private def instrListCalls : List Instr → List Nat
    | [] => []
    | i :: rest => instrCalls i ++ instrListCalls rest
end

/--
Check whether the module's direct call graph is acyclic (`wasm-strict-profile`
no-recursion rule) using total Kahn-style iterative pruning over `m.funcs.size`.
-/
def isCallGraphAcyclic (m : Module) : Bool :=
  let n := m.funcs.size
  let adj : Array (List Nat) :=
    m.funcs.map fun f => (instrListCalls f.body).filter (· < n)
  let rec pass : Nat → Nat → Array Bool → Bool → Array Bool × Bool
    | 0, _, resolved, changed => (resolved, changed)
    | rem + 1, i, resolved, changed =>
      if resolved.getD i false then
        pass rem (i + 1) resolved changed
      else
        let callees := adj.getD i []
        if callees.all (fun c => resolved.getD c false) then
          pass rem (i + 1) (resolved.set! i true) true
        else
          pass rem (i + 1) resolved changed
  let rec prune : Nat → Array Bool → Bool
    | 0, resolved => resolved.all id
    | fuel' + 1, resolved =>
      let (next, changed) := pass n 0 resolved false
      if !changed then
        next.all id
      else
        prune fuel' next
  prune (n + 1) (Array.replicate n false)

/--
Inspect a static QIP `() -> i32` getter export: must be a function with no
params, no locals, single `i32` result, and body `[i32.const v]` or
`[global.get g]` of an immutable `i32` global.
-/
def evalStaticI32Getter (m : Module) (name : String) : Except ContentError Nat := do
  let idx ←
    match m.findExport name with
    | none => .error (.missingExport name)
    | some (.func idx) => .ok idx
    | some _ => .error (.exportNotFunction name)
  let some f := m.funcs[idx]?
    | .error (.exportNotFunction name)
  if f.params != [] || f.results != [.i32] || f.locals != [] then
    .error (.invalidGetterSignature name)
  match f.body with
  | [.i32Const v] => .ok v.toNat
  | [.globalGet gIdx] =>
    match m.globals[gIdx]? with
    | some g =>
      if !g.mutable && g.valType == .i32 then
        match g.init with
        | .i32 v => .ok v.toNat
        | _ => .error (.nonStaticGetter name)
      else
        .error (.nonStaticGetter name)
    | none => .error (.nonStaticGetter name)
  | _ => .error (.nonStaticGetter name)

private def evalOptionalStaticI32Getter (m : Module) (name : String) :
    Except ContentError (Option Nat) :=
  match m.findExport name with
  | none => .ok none
  | some _ => some <$> evalStaticI32Getter m name

private def rangesOverlap (aStart aLen bStart bLen : Nat) : Bool :=
  aLen > 0 && bLen > 0 && aStart < bStart + bLen && bStart < aStart + aLen

private def inspectContentTypePair (m : Module) (mem : Memory) (prefixName : String) :
    Except ContentError (Option ByteArray) := do
  let ptrName := s!"{prefixName}_content_type_ptr"
  let sizeName := s!"{prefixName}_content_type_size"
  let ptrOpt ← evalOptionalStaticI32Getter m ptrName
  let sizeOpt ← evalOptionalStaticI32Getter m sizeName
  match ptrOpt, sizeOpt with
  | none, none => .ok none
  | some ptr, some size =>
    match mem.readBytes ptr size with
    | some bytes => .ok (some bytes)
    | none => .error (.contentTypeOutOfBounds prefixName)
  | _, _ => .error (.contentTypePairRequired prefixName)

/--
Validate a module against the QIP Content contract and strict-profile rules
(fixed memory with maximum, acyclic call graph, static getters, non-overlapping
active data vs input buffer, static content-type metadata), and instantiate it.
-/
def init (m : Module) : Except ContentError ContentInstance := do
  let some memSpec := m.memory
    | .error .missingMemory
  let some maxPages := memSpec.maxPages
    | .error .missingMemoryMax
  match m.findExport "memory" with
  | some .memory => pure ()
  | _ => .error .missingMemoryExport
  if !isCallGraphAcyclic m then
    .error .recursiveCallGraph

  let inst ←
    match Instance.instantiate m with
    | .ok inst => .ok inst
    | .error err => .error (.instantiation err)
  let some mem := inst.mem
    | .error .missingMemory

  -- Input contract (transform vs generator)
  let inPtrOpt ← evalOptionalStaticI32Getter m "input_ptr"
  let inUtf8Opt ← evalOptionalStaticI32Getter m "input_utf8_cap"
  let inBytesOpt ← evalOptionalStaticI32Getter m "input_bytes_cap"
  let inputSpec ←
    match inPtrOpt, inUtf8Opt, inBytesOpt with
    | none, none, none => .ok none
    | some _, some _, some _ => .error .ambiguousInputCapacity
    | some ptr, some cap, none =>
      if ptr + cap > mem.byteLength then
        .error .inputBufferOutOfBounds
      else
        .ok (some { ptr := ptr, cap := cap, isUtf8 := true })
    | some ptr, none, some cap =>
      if ptr + cap > mem.byteLength then
        .error .inputBufferOutOfBounds
      else
        .ok (some { ptr := ptr, cap := cap, isUtf8 := false })
    | _, _, _ => .error .partialInputContract

  -- Active data segments must not overlap the declared input region.
  match inputSpec with
  | none => pure ()
  | some spec =>
    if m.data.any (fun seg => rangesOverlap seg.offset seg.bytes.size spec.ptr spec.cap) then
      .error .activeDataOverlapsInput

  -- Output contract
  let outUtf8Opt ← evalOptionalStaticI32Getter m "output_utf8_cap"
  let outBytesOpt ← evalOptionalStaticI32Getter m "output_bytes_cap"
  let (outputCap, outputIsUtf8) ←
    match outUtf8Opt, outBytesOpt with
    | some cap, none => .ok (cap, true)
    | none, some cap => .ok (cap, false)
    | some _, some _ => .error .ambiguousOutputCapacity
    | none, none => .error .missingOutputCapacity

  -- Optional content-type metadata
  let inContentType ← inspectContentTypePair m mem "input"
  if inputSpec.isNone && inContentType.isSome then
    .error .partialInputContract
  let outContentType ← inspectContentTypePair m mem "output"

  -- Optional failure-mode declaration
  let failureModes ← evalOptionalStaticI32Getter m "failure_modes_per_input_offset"

  -- Required `render(i32) -> i64`
  let renderIdx ←
    match m.findExport "render" with
    | none => .error (.missingExport "render")
    | some (.func idx) => .ok idx
    | some _ => .error (.exportNotFunction "render")
  let some renderFunc := m.funcs[renderIdx]?
    | .error (.exportNotFunction "render")
  if renderFunc.params != [.i32] || renderFunc.results != [.i64] then
    .error .invalidRenderSignature

  let abi : ContentABI := {
    memoryPages := memSpec.pages
    memoryMaxPages := maxPages
    input := inputSpec
    outputCap := outputCap
    outputIsUtf8 := outputIsUtf8
    failureModesPerInputOffset := failureModes
    inputContentType := inContentType
    outputContentType := outContentType
    renderFuncIdx := renderIdx
  }
  .ok { abi := abi, inst := inst }

/-- Match a QIP uniform setter export name for `key` (`uniform_set_<key>` or `uniform_set_<key>__<suffix>`). -/
private def matchesUniformExport (key exportName : String) : Bool :=
  let base := s!"uniform_set_{key}"
  exportName == base || exportName.startsWith (base ++ "__")

/-- Call a QIP uniform setter (`uniform_set_<key>`) on a Content instance. -/
def setUniform (ci : ContentInstance) (fuel : Nat) (key : String) (val : Val) :
    Except ContentError (Val × ContentInstance) := do
  let matches_ := ci.inst.mod.exports.filter (fun e => matchesUniformExport key e.name)
  match matches_ with
  | [] => .error (.missingUniform key)
  | _ :: _ :: _ => .error (.duplicateUniform key)
  | [exp] =>
    let idx ←
      match exp.kind with
      | .func idx => .ok idx
      | _ => .error (.exportNotFunction exp.name)
    let some f := ci.inst.mod.funcs[idx]?
      | .error (.exportNotFunction exp.name)
    let expectedTy ←
      match f.params, f.results with
      | [p], [r] =>
        if p == r then .ok p else .error (.invalidUniformSignature exp.name)
      | _, _ => .error (.invalidUniformSignature exp.name)
    if val.valType != expectedTy then
      .error (.uniformTypeMismatch key expectedTy val.valType)
    match Eval.callFunc ci.inst fuel idx [val] with
    | .error _ => .error (.invalidUniformSignature exp.name)
    | .ok (.ok [applied] inst' _) =>
      .ok (applied, { ci with inst := inst' })
    | .ok (.ok _ _ _) =>
      .error (.invalidUniformSignature exp.name)
    | .ok (.trapped trap _) =>
      .error (.uniformTrapped key trap)
    | .ok (.outOfFuel _) =>
      .error (.uniformOutOfFuel key)

/-- Apply a list of `(key, val)` uniforms in sorted key order per `docs/uniforms.md`. -/
def setUniforms (ci : ContentInstance) (fuel : Nat) (uniforms : List (String × Val)) :
    Except ContentError ContentInstance :=
  let sorted := (uniforms.toArray.qsort (fun a b => a.1 < b.1)).toList
  sorted.foldlM (init := ci) fun acc (key, val) => do
    let (_, acc') ← setUniform acc fuel key val
    .ok acc'

/-- Execute one QIP Content `render` call with `input` bytes and at most `fuel` steps. -/
def render (ci : ContentInstance) (fuel : Nat) (input : ByteArray := ByteArray.empty) :
    ContentOutcome :=
  let prep : Except ContentError (Instance × Nat) := do
    let some mem := ci.inst.mem
      | .error .missingMemory
    match ci.abi.input with
    | none =>
      if input.size != 0 then
        .error .unexpectedInputForGenerator
      else
        .ok (ci.inst, 0)
    | some spec =>
      if input.size > spec.cap then
        .error (.inputExceedsCapacity input.size spec.cap)
      else
        match mem.writeBytes spec.ptr input with
        | none => .error .inputBufferOutOfBounds
        | some mem' => .ok ({ ci.inst with mem := some mem' }, input.size)
  match prep with
  | .error err => .contractError err
  | .ok (instWithInput, inputSize) =>
    match Eval.callFunc instWithInput fuel ci.abi.renderFuncIdx [Val.ofNat32 inputSize] with
    | .error _ => .contractError .invalidRenderSignature
    | .ok (.trapped trap steps) => .trapped trap steps
    | .ok (.outOfFuel st) => .outOfFuel st
    | .ok (.ok [Val.i64 bits] inst' steps) =>
      let ci' : ContentInstance := { ci with inst := inst' }
      match decodeRenderResult bits with
      | .success outPtr outSize =>
        if outSize > ci.abi.outputCap then
          .contractError (.outputExceedsCapacity outSize ci.abi.outputCap)
        else
          match inst'.mem with
          | none => .contractError .missingMemory
          | some mem' =>
            match mem'.readBytes outPtr outSize with
            | none => .contractError (.outputOutOfBounds outPtr outSize mem'.byteLength)
            | some bytes => .accepted bytes ci' steps
      | .rejection rawDetail reservedNonZero =>
        if reservedNonZero then
          .contractError .rejectionReservedBitsNonZero
        else
          match ci.abi.failureModesPerInputOffset with
          | none => .contractError .rejectionNotDeclared
          | some 0 =>
            if rawDetail != 0 then
              .contractError .rejectionDetailNotZero
            else
              .rejected { raw := 0, inputOffset := none, failureMode := none } ci' steps
          | some modes =>
            let detail : FailureDetail := {
              raw := rawDetail
              inputOffset := some (rawDetail / modes)
              failureMode := some (rawDetail % modes)
            }
            .rejected detail ci' steps
    | .ok (.ok _ _ _) => .contractError .invalidRenderReturn

/-- One-shot helper: validate, instantiate, apply uniforms, and call `render`. -/
def runContent (m : Module) (fuel : Nat) (input : ByteArray := ByteArray.empty)
    (uniforms : List (String × Val) := []) : ContentOutcome :=
  match init m with
  | .error err => .contractError err
  | .ok ci =>
    match setUniforms ci fuel uniforms with
    | .error err => .contractError err
    | .ok ci' => render ci' fuel input

end Content

end QipWasm

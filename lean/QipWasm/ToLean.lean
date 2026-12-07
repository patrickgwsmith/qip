import QipWasm.Syntax

/-!
# Wasm-to-Lean Translator

Turns a decoded integer-only QIP `Module` into Lean source code that uses the
runtime in `QipWasm.Gen.Runtime`. Every Wasm function becomes a Lean `def`:

- parameters and locals become fields of a per-function structure threaded
  through the code (`let L := L.set_l3 s7`);
- the operand stack is resolved at translation time into `let`-bound names
  (`let s7 : BitVec 32 := s5 + s6`);
- `block`/`if`/`loop`/`br*`/`return` become `seq`/`block`/`loop` and
  `pure (.br n L)`, with branch-carried values stored in extra structure
  fields (`t0`, `t1`, …) and function results in `r0`, `r1`, …;
- calls become direct calls (functions are emitted callees-first, which is
  possible because the strict profile forbids recursion);
- immutable globals are inlined as constants; mutable ones live in a
  module-level `Globals` structure.

The output is plain term-mode Lean (`let`, `bind … fun s =>`,
`if c != 0#32 then pure (.br n L) else …`) rather than `do` notation, and uses
generated `set_*` functions instead of `{ L with … }`: both of those make Lean's
elaborator superlinear on long functions such as the unrolled SHA-256 rounds.

The translator is ordinary (trusted) tooling: theorems about generated code are
only as faithful as this translation. `lake test` differentially checks
generated code against the interpreter on real modules.
-/

namespace QipWasm.ToLean

/-- An operand-stack entry: an atomic Lean expression and its Wasm type. -/
structure SV where
  expr : String
  ty : ValType

/-- A structure field holding a value carried across a label. -/
structure Slot where
  name : String
  ty : ValType

/-- An enclosing Wasm label as seen by branches. -/
structure LabelInfo where
  /-- Fields receiving values carried by a branch to this label. -/
  carry : List Slot

structure FnCtx where
  mod : Module
  localTys : Array ValType
  hasMemory : Bool

structure GenState where
  nextVar : Nat := 0
  slots : Array Slot := #[]

abbrev GenM := StateT GenState (Except String)

def tyName : ValType → String
  | .i32 => "BitVec 32"
  | .i64 => "BitVec 64"

def tyZero : ValType → String
  | .i32 => "0#32"
  | .i64 => "0#64"

def tyWidth : ValType → Nat
  | .i32 => 32
  | .i64 => 64

def valLit : Val → String
  | .i32 v => s!"({v.toNat}#32)"
  | .i64 v => s!"({v.toNat}#64)"

def valCtor : ValType → String
  | .i32 => ".i32"
  | .i64 => ".i64"

private def pad (n : Nat) : String := "".pushn ' ' n

private def freshVar : GenM String := do
  let s ← get
  set { s with nextVar := s.nextVar + 1 }
  pure s!"s{s.nextVar}"

private def freshSlots (tys : List ValType) : GenM (List Slot) :=
  tys.mapM fun ty => do
    let s ← get
    let slot : Slot := { name := s!"t{s.slots.size}", ty := ty }
    set { s with slots := s.slots.push slot }
    pure slot

private def popN (n : Nat) (stack : List SV) : GenM (List SV × List SV) :=
  if n ≤ stack.length then
    pure ((stack.take n).reverse, stack.drop n)
  else
    throw s!"operand stack underflow (need {n}, have {stack.length})"

private def pop (ty : ValType) (stack : List SV) : GenM (String × List SV) :=
  match stack with
  | v :: rest =>
    if v.ty == ty then pure (v.expr, rest)
    else throw s!"type mismatch: expected {repr ty}, found {repr v.ty}"
  | [] => throw "operand stack underflow"

private def popAny (stack : List SV) : GenM (SV × List SV) :=
  match stack with
  | v :: rest => pure (v, rest)
  | [] => throw "operand stack underflow"

private def checkTys (want : List ValType) (vals : List SV) : GenM Unit :=
  if want == vals.map (·.ty) then pure ()
  else throw s!"type mismatch: expected {repr want}, found {repr (vals.map (·.ty))}"

/--
`L` updated so that `slots` hold `vals` (bottom-of-stack first), via the
generated `set_*` functions (chained `{ L with .. }` updates make Lean's
elaborator blow up on long functions).
-/
private def withSlots (slots : List Slot) (vals : List SV) : String :=
  if slots.isEmpty then "L"
  else
    "(" ++ (slots.zip vals).foldl (fun acc (s, v) => s!"{acc}.set_{s.name} {v.expr}") "L" ++ ")"

/-- Code that pushes the values of `slots` onto the operand stack. -/
private def readSlots (ind : Nat) (slots : List Slot) (stack : List SV) :
    GenM (Array String × List SV) :=
  slots.foldlM (init := (#[], stack)) fun (ls, st) slot => do
    let v ← freshVar
    pure (ls.push s!"{pad ind}let {v} : {tyName slot.ty} := L.{slot.name}", { expr := v, ty := slot.ty } :: st)

/-- Emit a branch to relative label `depth`, carrying values off the top of `stack`. -/
private def branchCode (labels : List LabelInfo) (depth : Nat) (stack : List SV) : GenM String := do
  let some lbl := labels[depth]?
    | throw s!"branch depth {depth} out of range"
  let (vals, _) ← popN lbl.carry.length stack
  checkTys (lbl.carry.map (·.ty)) vals
  pure s!"pure (.br {depth} {withSlots lbl.carry vals})"

private def relExpr (op : IRelOp) (a b : String) : String :=
  match op with
  | .eq => s!"{a} == {b}"
  | .ne => s!"{a} != {b}"
  | .lt_s => s!"{a}.slt {b}"
  | .lt_u => s!"{a}.ult {b}"
  | .gt_s => s!"{b}.slt {a}"
  | .gt_u => s!"{b}.ult {a}"
  | .le_s => s!"{a}.sle {b}"
  | .le_u => s!"{a}.ule {b}"
  | .ge_s => s!"{b}.sle {a}"
  | .ge_u => s!"{b}.ule {a}"

/-- `.inl` = pure expression, `.inr` = monadic expression (may trap). -/
private def binExpr (w : Nat) (op : IBinOp) (a b : String) : String ⊕ String :=
  match op with
  | .add => .inl s!"{a} + {b}"
  | .sub => .inl s!"{a} - {b}"
  | .mul => .inl s!"{a} * {b}"
  | .div_s => .inr s!"num (Numeric.divS {a} {b})"
  | .div_u => .inr s!"num (Numeric.divU {a} {b})"
  | .rem_s => .inr s!"num (Numeric.remS {a} {b})"
  | .rem_u => .inr s!"num (Numeric.remU {a} {b})"
  | .and => .inl s!"{a} &&& {b}"
  | .or => .inl s!"{a} ||| {b}"
  | .xor => .inl s!"{a} ^^^ {b}"
  | .shl => .inl s!"{a} <<< ({b}.toNat % {w})"
  | .shr_s => .inl s!"{a}.sshiftRight ({b}.toNat % {w})"
  | .shr_u => .inl s!"{a} >>> ({b}.toNat % {w})"
  | .rotl => .inl s!"{a}.rotateLeft ({b}.toNat % {w})"
  | .rotr => .inl s!"{a}.rotateRight ({b}.toNat % {w})"

private def i32UnName : I32UnOp → String
  | .clz => "clz" | .ctz => "ctz" | .popcnt => "popcnt"
  | .extend8_s => "extend8_s" | .extend16_s => "extend16_s"

private def i64UnName : I64UnOp → String
  | .clz => "clz" | .ctz => "ctz" | .popcnt => "popcnt"
  | .extend8_s => "extend8_s" | .extend16_s => "extend16_s" | .extend32_s => "extend32_s"

private def loadTy : LoadOp → ValType
  | .i32Load | .i32Load8_s | .i32Load8_u | .i32Load16_s | .i32Load16_u => .i32
  | _ => .i64

private def storeTy : StoreOp → ValType
  | .i32Store | .i32Store8 | .i32Store16 => .i32
  | _ => .i64

private def loadName : LoadOp → String
  | .i32Load => "i32Load" | .i64Load => "i64Load"
  | .i32Load8_s => "i32Load8_s" | .i32Load8_u => "i32Load8_u"
  | .i32Load16_s => "i32Load16_s" | .i32Load16_u => "i32Load16_u"
  | .i64Load8_s => "i64Load8_s" | .i64Load8_u => "i64Load8_u"
  | .i64Load16_s => "i64Load16_s" | .i64Load16_u => "i64Load16_u"
  | .i64Load32_s => "i64Load32_s" | .i64Load32_u => "i64Load32_u"

private def storeName : StoreOp → String
  | .i32Store => "i32Store" | .i64Store => "i64Store"
  | .i32Store8 => "i32Store8" | .i32Store16 => "i32Store16"
  | .i64Store8 => "i64Store8" | .i64Store16 => "i64Store16" | .i64Store32 => "i64Store32"

/-- Append `suffix` to the last line (used to close a parenthesised region). -/
private def closeLast (ls : Array String) (suffix : String) : Array String :=
  match ls.back? with
  | some l => ls.pop.push (l ++ suffix)
  | none => #[suffix]

/--
Translate an instruction sequence into the lines of a term of type
`M (Exit Locals)` at indentation `ind`. Plain term-mode `let`/`bind` is used
rather than `do` notation, whose elaboration is too slow for long functions. `fallSlots` receive the values left on
the stack when the sequence falls off its end.
-/
def genSeq (ctx : FnCtx) (ind : Nat) (labels : List LabelInfo) (fallSlots : List Slot) :
    List Instr → List SV → GenM (Array String)
  | [], stack => do
    let (vals, _) ← popN fallSlots.length stack
    checkTys (fallSlots.map (·.ty)) vals
    pure #[s!"{pad ind}pure (.fall {withSlots fallSlots vals})"]
  | instr :: rest, stack => do
    let p := pad ind
    let line (s : String) : Array String := #[p ++ s]
    -- Push a pure expression, then continue.
    let pushPure (ty : ValType) (e : String) (st : List SV) : GenM (Array String) := do
      let v ← freshVar
      let restLs ← genSeq ctx ind labels fallSlots rest ({ expr := v, ty := ty } :: st)
      pure (line s!"let {v} : {tyName ty} := {e}" ++ restLs)
    let pushM (ty : ValType) (e : String) (st : List SV) : GenM (Array String) := do
      let v ← freshVar
      let restLs ← genSeq ctx ind labels fallSlots rest ({ expr := v, ty := ty } :: st)
      pure (line s!"bind ({e}) fun ({v} : {tyName ty}) =>" ++ restLs)
    -- A pure binding or guard that continues on the next line.
    let stmt (s : String) (st : List SV) : GenM (Array String) := do
      let restLs ← genSeq ctx ind labels fallSlots rest st
      pure (line s ++ restLs)
    -- A monadic action returning `Unit`.
    let act (s : String) (st : List SV) : GenM (Array String) :=
      stmt s!"bind ({s}) fun () =>" st
    let needMem : GenM Unit :=
      if ctx.hasMemory then pure () else throw "memory instruction in a module without memory"
    match instr with
    | .unreachable => pure (line "trap .explicitUnreachable")
    | .nop => genSeq ctx ind labels fallSlots rest stack

    | .block bt body => do
      let (args, below) ← popN bt.params.length stack
      checkTys bt.params args
      let res ← freshSlots bt.results
      let bodyLs ← genSeq ctx (ind + 4) ({ carry := res } :: labels) res body args.reverse
      let (readLs, st') ← readSlots ind res below
      let restLs ← genSeq ctx ind labels fallSlots rest st'
      pure (line "seq (block (" ++ closeLast bodyLs ")) fun L =>" ++ readLs ++ restLs)

    | .loop bt body => do
      let (args, below) ← popN bt.params.length stack
      checkTys bt.params args
      let params ← freshSlots bt.params
      let res ← freshSlots bt.results
      let (enterLs, inner) ← readSlots (ind + 4) params []
      let bodyLs ← genSeq ctx (ind + 4) ({ carry := params } :: labels) res body inner
      let (readLs, st') ← readSlots ind res below
      let restLs ← genSeq ctx ind labels fallSlots rest st'
      pure (line s!"seq (loop fuel {withSlots params args} fun L =>" ++
        closeLast (enterLs ++ bodyLs) ") fun L =>" ++ readLs ++ restLs)

    | .if_ bt thenBody elseBody => do
      let (c, s1) ← pop .i32 stack
      let (args, below) ← popN bt.params.length s1
      checkTys bt.params args
      let res ← freshSlots bt.results
      let lbls := { carry := res } :: labels
      let thenLs ← genSeq ctx (ind + 6) lbls res thenBody args.reverse
      let elseLs ← genSeq ctx (ind + 6) lbls res elseBody args.reverse
      let (readLs, st') ← readSlots ind res below
      let restLs ← genSeq ctx ind labels fallSlots rest st'
      pure (line s!"seq (block (if {c} != 0#32 then" ++ thenLs ++
        #[s!"{p}    else"] ++ closeLast elseLs ")) fun L =>" ++ readLs ++ restLs)

    | .br depth => do
      pure (line (← branchCode labels depth stack))

    | .brIf depth => do
      let (c, s1) ← pop .i32 stack
      let br ← branchCode labels depth s1
      stmt s!"if {c} != 0#32 then {br} else" s1

    | .brTable targets dflt => do
      let (i, s1) ← pop .i32 stack
      let mut ls := line s!"match {i}.toNat with"
      let mut k := 0
      for t in targets do
        ls := ls.push s!"{p}| {k} => {← branchCode labels t s1}"
        k := k + 1
      pure (ls.push s!"{p}| _ => {← branchCode labels dflt s1}")

    | .return_ => do
      pure (line (← branchCode labels (labels.length - 1) stack))

    | .call idx => do
      let some f := ctx.mod.funcs[idx]?
        | throw s!"call to unknown function {idx}"
      let (args, s1) ← popN f.params.length stack
      checkTys f.params args
      let argStr := String.join (args.map (" " ++ ·.expr))
      let callE := s!"f{idx} fuel{argStr}"
      match f.results with
      | [] => act callE s1
      | [ty] => pushM ty callE s1
      | tys => do
        let vs ← tys.mapM fun _ => freshVar
        let st' := (vs.zip tys).foldl (fun st (v, ty) => { expr := v, ty := ty } :: st) s1
        let restLs ← genSeq ctx ind labels fallSlots rest st'
        pure (line s!"bind ({callE}) fun ({", ".intercalate vs}) =>" ++ restLs)

    | .drop => do
      let (_, s1) ← popAny stack
      genSeq ctx ind labels fallSlots rest s1

    | .select => do
      let (c, s1) ← pop .i32 stack
      let (b, s2) ← popAny s1
      let (a, s3) ← popAny s2
      if a.ty != b.ty then throw "select operands differ in type"
      pushPure a.ty s!"if {c} != 0#32 then {a.expr} else {b.expr}" s3

    | .localGet i => do
      let some ty := ctx.localTys[i]? | throw s!"unknown local {i}"
      pushPure ty s!"L.l{i}" stack

    | .localSet i => do
      let some ty := ctx.localTys[i]? | throw s!"unknown local {i}"
      let (v, s1) ← pop ty stack
      stmt s!"let L := L.set_l{i} {v}" s1

    | .localTee i => do
      let some ty := ctx.localTys[i]? | throw s!"unknown local {i}"
      let (v, _) ← pop ty stack
      stmt s!"let L := L.set_l{i} {v}" stack

    | .globalGet i => do
      let some g := ctx.mod.globals[i]? | throw s!"unknown global {i}"
      if g.mutable then
        pushM g.valType s!"getGlobal (·.g{i})" stack
      else
        let restLs ← genSeq ctx ind labels fallSlots rest ({ expr := valLit g.init, ty := g.valType } :: stack)
        pure restLs

    | .globalSet i => do
      let some g := ctx.mod.globals[i]? | throw s!"unknown global {i}"
      if !g.mutable then throw s!"global.set on immutable global {i}"
      let (v, s1) ← pop g.valType stack
      act s!"modifyGlobals fun g => \{ g with g{i} := {v} }" s1

    | .load op memarg => do
      needMem
      let (a, s1) ← pop .i32 stack
      let ty := loadTy op
      let fn := if ty == .i32 then "loadI32" else "loadI64"
      pushM ty s!"{fn} .{loadName op} {memarg.offset} {a}" s1

    | .store op memarg => do
      needMem
      let ty := storeTy op
      let (v, s1) ← pop ty stack
      let (a, s2) ← pop .i32 s1
      let fn := if ty == .i32 then "storeI32" else "storeI64"
      act s!"{fn} .{storeName op} {memarg.offset} {a} {v}" s2

    | .memorySize => do
      needMem
      pushM .i32 "memorySize" stack

    | .memoryCopy => do
      needMem
      let (n, s1) ← pop .i32 stack
      let (src, s2) ← pop .i32 s1
      let (dst, s3) ← pop .i32 s2
      act s!"memoryCopy {dst} {src} {n}" s3

    | .memoryFill => do
      needMem
      let (n, s1) ← pop .i32 stack
      let (v, s2) ← pop .i32 s1
      let (dst, s3) ← pop .i32 s2
      act s!"memoryFill {dst} {v} {n}" s3

    | .i32Const v => genSeq ctx ind labels fallSlots rest ({ expr := valLit (.i32 v), ty := .i32 } :: stack)
    | .i64Const v => genSeq ctx ind labels fallSlots rest ({ expr := valLit (.i64 v), ty := .i64 } :: stack)

    | .i32Eqz => do
      let (a, s1) ← pop .i32 stack
      pushPure .i32 s!"bool32 ({a} == 0#32)" s1
    | .i64Eqz => do
      let (a, s1) ← pop .i64 stack
      pushPure .i32 s!"bool32 ({a} == 0#64)" s1

    | .i32Rel op => do
      let (b, s1) ← pop .i32 stack
      let (a, s2) ← pop .i32 s1
      pushPure .i32 s!"bool32 ({relExpr op a b})" s2
    | .i64Rel op => do
      let (b, s1) ← pop .i64 stack
      let (a, s2) ← pop .i64 s1
      pushPure .i32 s!"bool32 ({relExpr op a b})" s2

    | .i32Un op => do
      let (a, s1) ← pop .i32 stack
      pushPure .i32 s!"Numeric.evalI32Un .{i32UnName op} {a}" s1
    | .i64Un op => do
      let (a, s1) ← pop .i64 stack
      pushPure .i64 s!"Numeric.evalI64Un .{i64UnName op} {a}" s1

    | .i32Bin op => do
      let (b, s1) ← pop .i32 stack
      let (a, s2) ← pop .i32 s1
      match binExpr 32 op a b with
      | .inl e => pushPure .i32 e s2
      | .inr e => pushM .i32 e s2
    | .i64Bin op => do
      let (b, s1) ← pop .i64 stack
      let (a, s2) ← pop .i64 s1
      match binExpr 64 op a b with
      | .inl e => pushPure .i64 e s2
      | .inr e => pushM .i64 e s2

    | .i32WrapI64 => do
      let (a, s1) ← pop .i64 stack
      pushPure .i32 s!"{a}.truncate 32" s1
    | .i64ExtendI32S => do
      let (a, s1) ← pop .i32 stack
      pushPure .i64 s!"{a}.signExtend 64" s1
    | .i64ExtendI32U => do
      let (a, s1) ← pop .i32 stack
      pushPure .i64 s!"{a}.zeroExtend 64" s1

/-- Direct callees of an instruction list. -/
def callees : List Instr → List Nat
  | [] => []
  | .call i :: rest => i :: callees rest
  | .block _ b :: rest => callees b ++ callees rest
  | .loop _ b :: rest => callees b ++ callees rest
  | .if_ _ t e :: rest => callees t ++ callees e ++ callees rest
  | _ :: rest => callees rest

/-- Function indices ordered callees-first; fails if the call graph has a cycle. -/
def callOrder (m : Module) : Except String (List Nat) := do
  let n := m.funcs.size
  let adj := m.funcs.map fun f => (callees f.body).eraseDups
  -- Repeatedly emit every function whose callees have all been emitted.
  let rec go : Nat → List Nat → Array Bool → Except String (List Nat)
    | 0, acc, _ => .ok acc.reverse
    | fuel + 1, acc, done =>
      let ready := (List.range n).filter fun i =>
        !done[i]! && (adj[i]!).all (fun c => c < n && done[c]!)
      if ready.isEmpty then
        if acc.length == n then .ok acc.reverse
        else .error "call graph is recursive (not strict-profile)"
      else
        go fuel (ready.reverse ++ acc) (ready.foldl (fun d i => d.set! i true) done)
  go (n + 1) [] (Array.replicate n false)

private def resultType : List ValType → String
  | [] => "Unit"
  | [t] => tyName t
  | ts => " × ".intercalate (ts.map tyName)

private def isIdent (s : String) : Bool :=
  !s.isEmpty && (s.front).isAlpha &&
    s.all (fun c => c.isAlphanum || c == '_')

private def exportNames (m : Module) (idx : Nat) : List String :=
  m.exports.filterMap fun e => match e.kind with
    | .func i => if i == idx then some e.name else none
    | _ => none

/-- Generate the Lean source for one function. -/
def genFunc (m : Module) (idx : Nat) (f : Func) : Except String String := do
  let localTys := (f.params ++ f.locals).toArray
  let ctx : FnCtx := { mod := m, localTys := localTys, hasMemory := m.memory.isSome }
  let results : List Slot := f.results.zipIdx.map fun (ty, i) => { name := s!"r{i}", ty := ty }
  let (bodyLs, st) ← (genSeq ctx 4 [{ carry := results }] results f.body []).run {}
  let sname := s!"F{idx}"
  let fields :=
    (localTys.toList.zipIdx.map fun (ty, i) => (s!"l{i}", ty)) ++
    (st.slots.toList.map fun s => (s.name, s.ty)) ++
    (results.map fun s => (s.name, s.ty))
  let fieldLs := if fields.isEmpty then ["  u : Unit := ()"]
    else fields.map fun (n, ty) => s!"  {n} : {tyName ty} := {tyZero ty}"
  let params := String.join (f.params.zipIdx.map fun (ty, i) => s!" (l{i} : {tyName ty})")
  let init := "{ " ++ ", ".intercalate (f.params.zipIdx.map fun (_, i) => s!"l{i} := l{i}") ++ " }"
  let ret := match results with
    | [] => "pure ()"
    | [r] => s!"pure e.locals.{r.name}"
    | rs => "pure (" ++ ", ".intercalate (rs.map fun (r : Slot) => s!"e.locals.{r.name}") ++ ")"
  let names := exportNames m idx
  let doc := if names.isEmpty then s!"/-- Wasm function {idx}. -/"
    else s!"/-- Wasm function {idx} (export {", ".intercalate (names.map (s!"`{·}`"))}). -/"
  let setters := fields.map fun (n, ty) =>
    s!"@[inline] def {sname}.set_{n} (L : {sname}) (v : {tyName ty}) : {sname} := \{ L with {n} := v }"
  let header := [
    s!"/-- Locals of Wasm function {idx}. -/",
    s!"structure {sname} where"] ++ fieldLs ++ [""] ++ setters ++ [
    "",
    doc,
    s!"def f{idx} (fuel : Nat){params} : M ({resultType f.results}) :=",
    s!"  let L : {sname} := {if f.params.isEmpty then "{}" else init}",
    "  bind (block ("]
  let body := closeLast bodyLs ")) fun e =>"
  pure ("\n".intercalate (header ++ body.toList ++ [s!"  {ret}", ""]))

/-- Generate a complete Lean module for `m` in namespace `ns`. -/
def genModule (m : Module) (ns : String) (source : String := "") : Except String String := do
  let order ← callOrder m
  let mutGlobals := m.globals.toList.zipIdx.filter (·.1.mutable)
  let gFields := if mutGlobals.isEmpty then ["  u : Unit := ()"]
    else mutGlobals.map fun (g, i) => s!"  g{i} : {tyName g.valType} := {valLit g.init}"
  let mut out : Array String := #[
    "import QipWasm.Gen.Runtime",
    "",
    "/-!",
    s!"# Generated from `{source}`",
    "",
    "Produced by `lake exe WasmToLean`; do not edit by hand.",
    "-/",
    "",
    "set_option linter.unusedVariables false",
    "set_option maxRecDepth 100000",
    "set_option maxHeartbeats 0",
    "",
    s!"namespace {ns}",
    "",
    "open QipWasm QipWasm.Gen",
    "",
    "/-- Mutable globals (immutable globals are inlined as constants). -/",
    "structure Globals where"] ++ gFields.toArray ++ #[
    "",
    "abbrev M := Gen.M Globals",
    ""]
  for idx in order do
    let some f := m.funcs[idx]? | throw s!"bad function index {idx}"
    match genFunc m idx f with
    | .ok s => out := out.push s
    | .error e => throw s!"function {idx}: {e}"
  -- Exported aliases with their Wasm names.
  out := out.push "namespace Exports"
  for e in m.exports do
    if let .func i := e.kind then
      let n := if isIdent e.name then e.name else s!"«{e.name}»"
      out := out.push s!"abbrev {n} := @f{i}"
  out := out.push "end Exports\n"
  -- Dynamic dispatch over `Val`s, for differential testing against the interpreter.
  let mut disp : Array String := #["/-- Call function `idx` with dynamically typed arguments. -/",
    "def callIdx (fuel idx : Nat) (args : List Val) : M (List Val) :=",
    "  match idx, args with"]
  for (f, idx) in m.funcs.toList.zipIdx do
    let pats := f.params.zipIdx.map fun (ty, i) => s!"{valCtor ty} a{i}"
    let args := String.join (f.params.zipIdx.map fun (_, i) => s!" a{i}")
    let call := s!"f{idx} fuel{args}"
    let body := match f.results with
      | [] => s!"do {call}; pure []"
      | [ty] => s!"do let r ← {call}; pure [{valCtor ty} r]"
      | tys =>
        let rs := tys.zipIdx.map fun ((_ : ValType), (i : Nat)) => s!"r{i}"
        let vs := tys.zipIdx.map fun ((ty : ValType), (i : Nat)) => s!"{valCtor ty} r{i}"
        s!"do let ({", ".intercalate rs}) ← {call}; pure [{", ".intercalate vs}]"
    disp := disp.push s!"  | {idx}, [{", ".intercalate pats}] => {body}"
  disp := disp.push "  | _, _ => trap .invalidIndex"
  out := out ++ disp
  -- Conversion to/from the interpreter's global representation.
  let readG := mutGlobals.map fun (g, i) =>
    s!"  let {valCtor g.valType} g{i} := (← gs[{i}]?).value | none"
  let mk := if mutGlobals.isEmpty then "{}"
    else "{ " ++ ", ".intercalate (mutGlobals.map fun (_, i) => s!"g{i} := g{i}") ++ " }"
  out := out ++ #["",
    "/-- Read mutable globals from the interpreter's representation. -/",
    "def Globals.ofArray (gs : Array GlobalInstance) : Option Globals := do"] ++ readG.toArray ++
    #[s!"  pure {mk}", "",
    "/-- Write mutable globals back into the interpreter's representation. -/",
    "def Globals.writeBack (g : Globals) (gs : Array GlobalInstance) : Array GlobalInstance :="] ++
    (if mutGlobals.isEmpty then #["  gs"] else
      #["  gs"] ++ (mutGlobals.map fun (gl, i) =>
        s!"    |>.modify {i} (fun x => \{ x with value := {valCtor gl.valType} g.g{i} })").toArray) ++
    #["",
    "/-- This module packaged for use on interpreter `Instance`s. -/",
    "def compiled : Gen.Compiled where",
    "  invoke fuel idx args inst := do",
    "    let some g := Globals.ofArray inst.globals | throw (.trap .typeMismatch)",
    "    let mach : Gen.Machine Globals := { mem := inst.mem.getD (Memory.empty 0), globals := g }",
    "    let (res, mach') ← (callIdx fuel idx args).run mach",
    "    pure (res, { inst with mem := inst.mem.map (fun _ => mach'.mem),",
    "                           globals := Globals.writeBack mach'.globals inst.globals })",
    "",
    s!"end {ns}",
    ""]
  pure ("\n".intercalate out.toList)

end QipWasm.ToLean

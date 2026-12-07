import QipWasm.Decode
import QipWasm.ToLean
import QipWasm.Gen.Manifest

/-!
# Wasm-to-Lean command

Usage (from `lean/`):

    lake exe WasmToLean <module.wasm> <Lean.Namespace> [out.lean]
    lake exe WasmToLean --all      # regenerate every module in QipWasm/Gen/Manifest.lean
    lake exe WasmToLean --check    # fail if any file in QipGen/ is out of date

Decodes an integer-only QIP strict-profile `.wasm` file and writes equivalent
Lean definitions (see `QipWasm/ToLean.lean`). Prints to stdout without `out`.
-/

open QipWasm

/-- Resolve a repository-relative path whether run from `lean/` or the repo root. -/
def repoPath (rel : String) : IO System.FilePath := do
  if ← System.FilePath.pathExists rel then pure rel else pure (System.FilePath.mk ".." / rel)

def translate (wasm : System.FilePath) (ns source : String) : IO (Except String String) := do
  match ← Decode.decodeFile wasm with
  | .error e => pure (.error s!"decode failed: {repr e}")
  | .ok m => pure (ToLean.genModule m ns source)

def genAll (check : Bool) : IO UInt32 := do
  let mut stale := 0
  for (rel, name) in Gen.manifest do
    let out : System.FilePath := (← repoPath "lean/QipGen") / s!"{name}.lean"
    match ← translate (← repoPath rel) s!"QipGen.{name}" rel with
    | .error e => IO.eprintln s!"{rel}: {e}"; return 1
    | .ok src =>
      if check then
        let cur ← (IO.FS.readFile out).toBaseIO
        if cur.toOption != some src then
          IO.eprintln s!"out of date: {out} (run `lake exe WasmToLean --all`)"
          stale := stale + 1
      else
        IO.FS.writeFile out src
  let root := String.join (Gen.manifest.map fun (_, n) => s!"import QipGen.{n}\n")
  let rootPath := (← repoPath "lean/QipGen.lean")
  if check then
    if (← (IO.FS.readFile rootPath).toBaseIO).toOption != some root then
      IO.eprintln s!"out of date: {rootPath}"; stale := stale + 1
  else
    IO.FS.writeFile rootPath root
  if stale > 0 then return 1
  IO.println (if check then s!"{Gen.manifest.length} generated modules are up to date."
    else s!"Wrote {Gen.manifest.length} modules to QipGen/.")
  return 0

def main (args : List String) : IO UInt32 := do
  match args with
  | ["--all"] => genAll false
  | ["--check"] => genAll true
  | [w, n] | [w, n, _] =>
    match ← translate w n w with
    | .error e => IO.eprintln e; return 1
    | .ok src =>
      match args with
      | [_, _, o] => IO.FS.writeFile o src
      | _ => IO.print src
      return 0
  | _ =>
    IO.eprintln "usage: WasmToLean <module.wasm> <Lean.Namespace> [out.lean] | --all | --check"
    return 1

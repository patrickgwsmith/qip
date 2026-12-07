# QIP WebAssembly Interpreter (Lean 4)

A total, fuel-bounded Lean 4 library that models the integer-only QIP strict
WebAssembly subset and the QIP Content component contract.

## Scope

- **Value types**: `i32` and `i64` backed by `BitVec 32` and `BitVec 64`
  (no floats, no SIMD, no reference types).
- **Memory**: at most one fixed-size wasm32 linear memory represented sparsely
  (`Std.TreeMap Nat UInt8`), supporting scalar loads/stores, `memory.size`,
  `memory.copy`, and `memory.fill` (no `memory.grow`).
- **Control flow**: structured `block`, `loop`, `if`/`else`, `br`, `br_if`,
  `br_table`, `return`, `unreachable`, and direct `call` (no imports, no start
  function, no indirect calls).
- **Execution**: small-step state machine iterated structurally on `fuel : Nat`
  (no `partial`, no `unsafe`, no `sorry`).
- **QIP Content contract**: static `() -> i32` getter inspection, acyclic
  direct-call-graph checking, active-data/input-buffer overlap checking,
  integer `uniform_set_*` setters, and `render(i32) -> i64` result decoding.
- **Input format**: Lean AST and a total binary `.wasm` decoder
  (`QipWasm.Decode.decode` / `QipWasm.Decode.decodeFile`) for the integer-only
  strict subset (no WAT parser and no full Wasm type validator).
- **Wasm-to-Lean**: `lake exe WasmToLean` translates a `.wasm` file into
  ordinary Lean definitions (one `def` per Wasm function), which are easier to
  prove things about and faster to run than the interpreter.

## Modules

- `QipWasm/Syntax.lean`: AST for modules, functions, globals, data segments,
  exports, and instructions.
- `QipWasm/Memory.lean`: sparse fixed-size linear memory and read/write lemmas.
- `QipWasm/Numeric.lean`: `i32`/`i64` arithmetic, bitwise, shift/rotate,
  comparison, and sign-extension semantics.
- `QipWasm/Decode.lean`: total binary `.wasm` decoder (Core 2.0 header, LEB128,
  canonical sections including `DataCount` and custom sections, unused table
  sections emitted by C toolchains, integer/bulk-memory opcodes, and
  strict-profile feature rejections).
- `QipWasm/Eval.lean`: small-step evaluator, fuel-bounded runner, and fuel
  monotonicity lemmas.
- `QipWasm/Content.lean`: QIP Content contract checks, uniforms, and runner.
- `QipWasm/Examples.lean`: AST translations of `bytes/identity.wat`,
  `text/hello.wat`, `text/hello-naive.wat`, `text/luhn.wat`, a uniform
  transform, and an inputless generator.
- `QipWasm/Proofs.lean`: machine-checked theorems, including universal
  equivalence of branched vs branchless `abs32` (`∀ x : BitVec 32`), `div_s`
  overflow trapping, and strict-profile recursion rejection.
- `QipWasm/Tests.lean`: `#guard` tests verified during `lake build`.
- `QipWasm/ToLean.lean`: the Wasm-to-Lean translator (`Module → String`).
- `QipWasm/Gen/Runtime.lean`: definitions generated code uses (`M`, `Exit`,
  `seq`, `block`, fuel-bounded `loop`, loads/stores shared with the interpreter).
- `QipWasm/Gen/Lemmas.lean`: reasoning principles for generated code,
  including the loop-invariant rule `loop_spec` and store/load lemmas.
- `QipWasm/Gen/Harness.lean`: runs a QIP `render` through the interpreter or
  through generated code and compares outcome, output, memory, and globals.
- `QipWasm/Gen/Manifest.lean`: which repository `.wasm` files are translated.
- `QipGen/`: generated Lean for those files (do not edit; regenerate).
- `GenProofs.lean`: all-inputs theorems about generated code (identity's
  `render`; `hello`'s output length and `render` result for every name that
  fits in memory).
- `TestRunner.lean`: real-file `.wasm` decoding and differential execution
  checks run by `lake test`.

## Build and test

Run from `lean/`:

```bash
lake build
lake test
```

`lake build` type-checks all modules, verifies every theorem in `Proofs.lean`
and `GenProofs.lean`, executes every `#guard` assertion in `Tests.lean`, and
compiles the generated `QipGen/` modules. `lake test` decodes and runs real
compiled `.wasm` modules from this repository, including differential checks
between `image/bmp/bmp-double.wasm` and `image/bmp/bmp-double2.wasm`, checks
that `QipGen/` is up to date, and runs every generated module against the
interpreter on fixed and pseudo-random inputs.

## Wasm-to-Lean

```bash
lake exe WasmToLean ../text/hello.wasm My.Hello       # print Lean to stdout
lake exe WasmToLean ../text/hello.wasm My.Hello out.lean
lake exe WasmToLean --all                             # regenerate QipGen/ from the manifest
lake exe WasmToLean --check                           # fail if QipGen/ is stale
```

Each generated module has a `structure F<i>` of locals and a
`def f<i> (fuel : Nat) (params…) : M results` per Wasm function, `Exports.<name>`
aliases, and `compiled : Gen.Compiled` for running on interpreter instances.
`fuel` bounds the iterations of each loop (not total steps); running out
raises `Gen.Error.outOfFuel`.

The translator is trusted code: proofs about `QipGen/` are about the
translation of the `.wasm` file, and the differential tests are the evidence
that the translation matches the interpreter. There is no general proof that
generated code is equivalent to `Eval`.

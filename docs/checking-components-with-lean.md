# Checking Components With Lean

The `lean/` directory holds a model of QIP's integer WebAssembly subset written in [Lean 4](https://lean-lang.org), a programming language that is also a proof checker. It reads your compiled `.wasm` and gives you three things a normal test run doesn't:

- **A second runtime to compare against.** It runs a Content component's `render` independently of wazero and V8, so you can compare two implementations of the same component, or one implementation against a reference written in Lean.
- **A check on where a run wrote.** `WriteCheck` reports every byte a run changed outside the output it declared.
- **Proofs that cover every input.** `WasmToLean` turns each Wasm function into an ordinary Lean definition, and you can prove statements about it such as "for every input up to N bytes, `render` does not trap and returns this length".

It has already found three bugs in this repository's components. They are described [below](#what-it-has-found).

Like the [loop verifier](provable-loops.md), all of this works on the compiled artifact, not the source. Two of the three bugs were undefined behaviour or integer wraparound that looked fine in the source.

## What it can check today

A component must fit the subset the Lean model implements:

| Supported | Not supported yet |
|---|---|
| `i32` and `i64` values and every integer opcode | `f32`, `f64` |
| One fixed-size memory, scalar loads and stores, `memory.copy`, `memory.fill` | SIMD (`v128`) |
| `block`, `loop`, `if`, `br`, `br_if`, `br_table`, direct `call` | `call_indirect`, `memory.grow`, imports |
| Content components: `render`, `input_ptr`, `input_bytes_cap`, content types, integer uniforms | GUI, TUI, Tile and Form components; float uniforms |

The decoder rejects anything outside the left column with a named error, so you find out immediately. `image/bmp/bmp-double-simd.wasm` is rejected this way. The subset follows the strict profile in [Hard Limits](hard-limits.md), so a component that passes `wasm-strict-profile.wasm` and uses no floats should load.

## Setup

Install `elan`, Lean's toolchain manager. The pinned Lean version (`lean/lean-toolchain`) downloads on first use.

```bash
brew install elan-init
cd lean
lake build   # type-checks everything, checks every proof, runs the built-in assertions
lake test    # decodes and runs real .wasm files from this repository
```

All commands on this page run from `lean/`.

## Check where a run writes

Wasm only traps when an access passes the end of linear memory. A store that misses your output buffer but lands elsewhere in memory succeeds silently and can overwrite your input, your tables or your content-type strings. `WriteCheck` catches that for one input:

```bash
lake exe WriteCheck <module.wasm> <input-file> [fuel]
```

It runs one `render` call, compares memory afterwards with memory just after the input was written, and flags every changed byte outside `[output_ptr, output_ptr + output_size)`. It exits 1 if there are any.

A valid 2×2 BMP through `bmp-double2.wasm`:

```
$ lake exe WriteCheck ../image/bmp/bmp-double2.wasm ok.bmp
memory: 43057152 bytes; input_ptr 1048586, input 70 bytes
outcome: halted after 1408 steps
declared output: [9437194, 9437312)
written bytes: 118; outside declared output: 0
```

A 58-byte BMP that claims a width of `0x40000001` through `bmp-double.wasm`, stopped after 2 million steps:

```
$ lake exe WriteCheck ../image/bmp/bmp-double.wasm overflow.bmp 2000000
memory: 42074112 bytes; input_ptr 65568, input 58 bytes
outcome: outOfFuel after 2000000 steps
declared output: none
written bytes: 149513; outside declared output: 149513
  [8454176, 8603688)  (149512 bytes)
  [8603690, 8603691)  (1 bytes)
```

Three things to know when reading the output:

- **Scratch space counts as outside.** A component that uses a shadow stack or working buffers will show writes outside its output. Look at the ranges and decide whether each one is expected.
- **A trap or fuel exhaustion means no declared output**, so every changed range is listed.
- **It covers that one input.** A clean result says nothing about other inputs. Feed it the hostile ones: sizes at the capacity, dimensions that overflow when multiplied, truncated headers.

The optional `fuel` argument is the maximum number of interpreter steps (default 50 million). The interpreter runs roughly 5–8 million steps a second, so keep inputs small.

## Compare two implementations

If you have a component in two languages, or an optimized version next to the original, run both on the same inputs and require the same outcome. `TestRunner.lean` does this for `bmp-double.wasm` (C) and `bmp-double2.wasm` (Zig):

```lean
checkBmpDoublePair "3x2 top-down" bmpC bmpZig
  (makeBmp32 3 (-2) px3x2) (some (doubleBmp32Ref 3 (-2) px3x2))
```

Each case builds an input in Lean, runs both modules, and checks both against `doubleBmp32Ref`, a short pure Lean function that says what the output should be. Comparing each module with a reference is better than comparing them only with each other: when they disagree it tells you which one is wrong, and a third implementation needs no new pairings.

To add your own component, decode it with `Decode.decodeFile`, set it up with `Content.init`, and follow the BMP section of `TestRunner.lean`. Cases run under `lake test`.

This overlaps with [`qipok` and Compliance oracles](comply.md), which are the right tool for conformance cases. Use the Lean runner when you want the reference written as a pure function you may later prove things about, or when you want a runtime that shares no code with the production hosts.

## Translate a component to Lean

```bash
lake exe WasmToLean ../text/hello.wasm My.Hello            # print to stdout
lake exe WasmToLean ../text/hello.wasm My.Hello out.lean   # write a file
```

Each Wasm function becomes one Lean `def`. Locals become fields of a structure, the operand stack becomes named `let`s, and blocks, loops and branches become three small combinators (`seq`, `block`, `loop`). This is the copy loop from `text/hello.wasm`:

```lean
seq (loop fuel L fun L =>
    let s5 : BitVec 32 := bool32 (s4.ule s3)
    if s5 != 0#32 then pure (.br 1 L) else
    bind (loadI32 .i32Load8_u 0 s9) fun (s10 : BitVec 32) =>
    bind (storeI32 .i32Store8 0 s7 s10) fun () =>
    let L := L.set_l1 s12
    ...
    pure (.br 0 L)) fun L =>
```

Reading the translation is useful on its own: it shows what the optimizer actually did to your loops in a form closer to source than a disassembly.

To keep a translation in the repository and have it tested, add the module to `lean/QipWasm/Gen/Manifest.lean`, then:

```bash
lake exe WasmToLean --all     # regenerate lean/QipGen/
lake exe WasmToLean --check   # fail if lean/QipGen/ is out of date with the .wasm files
```

Don't edit files in `QipGen/`. After rebuilding a `.wasm`, regenerate. `lake test` runs `--check` and then runs every translated module against the interpreter on fixed and pseudo-random inputs, requiring the same outcome, output bytes, final memory and globals. Thirteen repository components are in the manifest today.

## Prove a property for every input

Tests and `WriteCheck` cover the inputs you thought of. A proof covers all of them, and Lean rejects the build if the proof is wrong. The proofs about translated components are in `lean/GenProofs.lean`.

The simplest one says that `bytes/identity.wasm` returns its input in place and changes nothing, for every input size and every starting state:

```lean
theorem identity_render (fuel : Nat) (n : BitVec 32) (s : Machine QipGen.Identity.Globals) :
    (QipGen.Identity.Exports.render fuel n).run s = .ok (n.zeroExtend 64, s) := rfl
```

`hello.wasm` has a loop, so its proof needs a loop invariant: a fact that holds before every iteration. For the copy loop it is "the read cursor is at most the name length, and the write cursor is 7 ahead of it":

```lean
def CopyInv (n : BitVec 32) (L : F3) (s : Machine Globals) : Prop :=
  L.l0 = n ∧ L.l1.toNat ≤ n.toNat ∧ L.l2 = 7#32 + L.l1 ∧ 3 ≤ s.mem.pages
```

The general rule `loop_spec` in `lean/QipWasm/Gen/Lemmas.lean` does the rest. You show that one iteration either keeps the invariant and moves a counter toward its bound, or leaves the loop with the result you want. The rule concludes that the whole loop terminates with that result. From it follows:

```lean
theorem hello_render (fuel : Nat) (n : BitVec 32) (s : Machine Globals)
    (hpages : 3 ≤ s.mem.pages) (hn : n.toNat ≤ 65529) (hfuel : n.toNat < fuel) :
    ∃ s', (Exports.render fuel n).run s =
      .ok ((131072#64 <<< 32) ||| (if n = 0#32 then 12#32 else 7#32 + n).zeroExtend 64, s')
```

In words: for every name of up to 65,529 bytes (the `input_utf8_cap` `hello` now advertises), `render` does not trap, and returns pointer 131072 with length 12 for an empty name, otherwise 7 + n.

The hypotheses are where bugs show up. The `65529` in `hn` was not chosen; the proof could not be completed with 65,536, the capacity `hello` used to advertise, because the last 7 bytes do not fit. That was a real bug, described below.

Properties worth proving about a component, roughly from easiest to hardest:

- **Two formulas agree.** A branchless rewrite equals the branching original for all 2³² inputs. `abs_branched_eq_branchless` in `lean/QipWasm/Proofs.lean` is an example, and Lean's `bv_decide` and `bv_omega` tactics prove many of these automatically.
- **No trap for any input up to the capacity.** Every load and store is in bounds and no division traps.
- **The output length is a stated function of the input.**
- **Every store lands inside the output buffer.** This is the all-inputs version of `WriteCheck`.
- **The output equals a reference function.** Two implementations proved equal to the same reference are equal to each other.

Proofs of loops are real work. `hello`'s one loop takes about 100 lines. Nested loops such as bmp-double's pixel copy have not been proved yet.

## What it has found

| Component | Bug | How it was found |
|---|---|---|
| `image/bmp/bmp-double2.zig`, `bmp-double-simd.zig` | Top-down BMPs (negative height) produced 0 bytes. `@intCast(height)` ran before the sign check, which is undefined behaviour for a negative height, and LLVM removed the branch. Fixed with `@abs(height)`. | Comparing the C and Zig builds |
| `bmp-double.c`, `bmp-double2.zig`, `bmp-double-simd.zig` | `width * 4` wraps in 32 bits. A 58-byte BMP with `width = 0x40000001` passes the size checks, then the pixel loop writes from the output buffer to the end of memory and traps. Fixed by rejecting any width or height above `INPUT_CAP / 4` (a row that could not fit in the input) before computing strides; the C build also now clamps `input_size` and negates `height` without signed overflow. | Reading the source, confirmed with `WriteCheck` |
| `text/hello.wat` | Names of 65,530 to 65,536 bytes trap: memory is 3 pages and `"Hello, "` plus the name runs 7 bytes past the end. `hello-c`, `hello-zig` and `hello-odin` had the same bug. Fixed by advertising `input_utf8_cap` as 0x10000 − 7 = 65,529, as `hello-assemblyscript` already did. | The proof of `hello_render` would not go through |

Lessons for component authors from these:

- Cap dimensions before multiplying them, or multiply in 64 bits. Check the cap against the wrapped arithmetic the compiled module actually performs.
- If your output is larger than your input, your real input capacity is smaller than the buffer. Make the advertised capacity (`input_bytes_cap` or `input_utf8_cap`) say so.
- In Zig and C, undefined behaviour does not trap in a release build. The optimizer deletes the code that depended on it. Only the artifact shows this.

## What to trust

- **The interpreter** (`lean/QipWasm/Eval.lean`) is the reference semantics. It is a hand-written model of the Wasm specification, tested against the native runtime's results, not derived from the official spec.
- **The decoder** is trusted. A decoder bug would mean a proof describes a module that differs from your `.wasm` bytes. It does not validate types, so validate modules with the normal tools first.
- **The translator** is trusted. There is no proof that translated code equals the interpreter; the differential tests in `lake test` are the evidence.
- **Proofs are about the artifact that was translated.** Rebuild the `.wasm` and the proof is about the old one until you regenerate. `--check` catches this.
- **Fuel is not a limit on your component.** It only makes the Lean definitions total. In the interpreter it counts steps; in translated code it bounds each loop's iterations. A theorem with a hypothesis like `n.toNat < fuel` also proves the loop terminates within that many iterations.

## Where things are

| Path | Contents |
|---|---|
| `lean/QipWasm/` | Syntax, decoder, memory, numerics, interpreter, Content contract, translator |
| `lean/QipWasm/Gen/Lemmas.lean` | `loop_spec` and the store/load lemmas for proofs about translated code |
| `lean/QipWasm/Gen/Manifest.lean` | Which `.wasm` files are translated into `lean/QipGen/` |
| `lean/QipGen/` | Generated Lean, one file per component |
| `lean/GenProofs.lean` | All-input theorems about translated components |
| `lean/TestRunner.lean` | The `lake test` driver: real-file decoding and differential runs |
| `lean/WriteCheck.lean` | The write-region checker |

`lean/README.md` lists every module in more detail.

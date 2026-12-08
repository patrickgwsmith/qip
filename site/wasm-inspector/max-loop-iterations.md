# Maximum WebAssembly Loop Iterations

`wasm-max-loop-iterations-csv.wasm` reports, for every loop in a WebAssembly
module, the most times its body can run. It uses the same proof as
[`wasm-bounded-loops.wasm`](/docs/provable-loops) and rejects exactly the
modules that checker rejects. For a module that passes, it says how far each
loop can go rather than just that it ends.

```sh
make -j application/wasm/wasm-max-loop-iterations-csv.wasm

npx qipdo qip.dev -i text/e164.wasm \
  -- application/wasm/wasm-max-loop-iterations-csv.wasm
```

```csv
function,offset,bound,total
render,175,n+2,n+2
worst case,,,n+2
worst case at n=65536,,,65538
```

## Columns

- `function`: the export name, the name-section name, or `func[i]`.
- `offset`: the module offset of the `loop` opcode, as in `wasm-objdump -d`
  and the offsets `wasm-bounded-loops.wasm` rejects with.
- `bound`: how many times the body can run each time the loop is entered.
- `total`: how many times it can run in one call of every export. This is the
  bound times the bounds of the loops around it, times the number of times the
  function can be called. It is `unbounded` when recursion can reach the
  function, and `overflow` past 2^128.

The `worst case` row adds up every total. When the module exports
`input_bytes_cap` or `input_utf8_cap` as a constant, a second row evaluates
that sum at the cap.

Bounds are formulas in `n`, the input size passed to `render`. A stride shows
up as a fraction: a loop stepping by 4 up to `n` has the bound `(n+8)/4`.

## How It Finds A Bound

The proof picks counters: locals that every update in the loop steps the same
way, with an exit test in that direction. The reporter follows values through
locals, the operand stack and direct calls as `c + k*n`. That tells it each
counter's value on entry and the limit its exit test compares with. The bound
is the distance between them divided by the smallest step, plus 2: one for a
test placed after the update and one for rounding. `min(n, cap)` written as a
`select`, as many `render` functions start, is recognized.

When the start or the limit isn't known, for example because it was loaded from
memory, the counter's type still bounds it: `2^32 / step + 2` for `i32`,
`2^64 / step + 2` for `i64`, and `34` or `66` when every update divides or
shifts. A bound of `4294967298` therefore means the reporter knows the loop
ends but not where.

## What It Assumes

The bounds rest on the same assumptions as the proof: every iteration takes
the counter's step and reaches its exit test, and counters don't wrap around.
Values in memory and globals are unknown. Call counts follow direct calls,
`call_indirect` to every table function of a matching type, and `call_ref` to
every function. Each export and the start function count as called once.

## When Not To Use It

These are upper bounds, often loose ones. They do not measure time, memory or
instructions per iteration. Use [`wasm-counts.wasm`](/wasm-inspector/wasm-counts)
for static structure and runtime benchmarks for observed cost.

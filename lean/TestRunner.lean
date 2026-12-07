import QipWasm
import QipGen

/-!
# Real-File `.wasm` Decoder & Differential Verification Suite

Invoked via `lake test` from `lean/`. Decodes real compiled `.wasm` modules
from this repository, validates them under `QipWasm.Content`, executes them
with `QipWasm.Eval`/`QipWasm.Content`, and differentially checks `bmp-double.wasm`
(C) against `bmp-double2.wasm` (Zig).
-/

open QipWasm

private def fail (msg : String) : IO α :=
  throw (IO.userError s!"FAIL: {msg}")

private def expectOk (label : String) : Except DecodeError Module → IO Module
  | .ok m => pure m
  | .error e => fail s!"{label}: decode failed with {repr e}"

private def expectContentStr (label : String) (m : Module) (input : String)
    (expected : String) (fuel : Nat := 100000) : IO Unit := do
  match Content.runContent m fuel input.toUTF8 with
  | .accepted out _ _ =>
    match String.fromUTF8? out with
    | some actual =>
      if actual != expected then
        fail s!"{label}: expected {repr expected}, got {repr actual}"
    | none => fail s!"{label}: output is not valid UTF-8"
  | other => fail s!"{label}: unexpected outcome {repr other}"

private def expectRejected (label : String) (m : Module) (input : String)
    (expected : FailureDetail) (fuel : Nat := 100000) : IO Unit := do
  match Content.runContent m fuel input.toUTF8 with
  | .rejected detail _ _ =>
    if detail != expected then
      fail s!"{label}: expected rejection {repr expected}, got {repr detail}"
  | other => fail s!"{label}: expected rejection, got {repr other}"

private def pushU16LE (a : Array UInt8) (v : Nat) : Array UInt8 :=
  a.push (UInt8.ofNat (v &&& 0xff))
   |>.push (UInt8.ofNat ((v >>> 8) &&& 0xff))

private def pushU32LE (a : Array UInt8) (v : Nat) : Array UInt8 :=
  a.push (UInt8.ofNat (v &&& 0xff))
   |>.push (UInt8.ofNat ((v >>> 8) &&& 0xff))
   |>.push (UInt8.ofNat ((v >>> 16) &&& 0xff))
   |>.push (UInt8.ofNat ((v >>> 24) &&& 0xff))

private def pushI32LE (a : Array UInt8) (v : Int) : Array UInt8 :=
  pushU32LE a (BitVec.ofInt 32 v).toNat

/-- Build a minimal valid 32-bit BGRA BMP with given `width > 0`, `height ≠ 0`, and pixel bytes. -/
private def makeBmp32 (width : Nat) (heightSigned : Int) (pixels : Array UInt8) : ByteArray :=
  let pixelOffset := 54
  let fileSize := pixelOffset + pixels.size
  let hdr : Array UInt8 := #[]
    |>.push 0x42 |>.push 0x4d -- "BM"
    |> (pushU32LE · fileSize) -- file size
    |> (pushU32LE · 0)        -- reserved
    |> (pushU32LE · pixelOffset)
    |> (pushU32LE · 40)       -- BITMAPINFOHEADER size
    |> (pushU32LE · width)
    |> (pushI32LE · heightSigned)
    |> (pushU16LE · 1)        -- planes
    |> (pushU16LE · 32)       -- bpp
    |> (pushU32LE · 0)        -- BI_RGB
    |> (pushU32LE · pixels.size)
    |> (pushU32LE · 2835)     -- x ppm
    |> (pushU32LE · 2835)     -- y ppm
    |> (pushU32LE · 0)        -- colors used
    |> (pushU32LE · 0)        -- important colors
  ByteArray.mk (hdr ++ pixels)

/-- Reference 2× nearest-neighbor doubling for 32-bit BGRA BMPs. -/
private def doubleBmp32Ref (width : Nat) (heightSigned : Int) (pixels : Array UInt8) : ByteArray :=
  let absH := heightSigned.natAbs
  let rowBytes := width * 4
  let outPixels := Id.run do
    let mut out : Array UInt8 := #[]
    for y in [:absH] do
      let mut outRow : Array UInt8 := #[]
      for x in [:width] do
        let off := y * rowBytes + x * 4
        let b0 := pixels.getD off 0
        let b1 := pixels.getD (off + 1) 0
        let b2 := pixels.getD (off + 2) 0
        let b3 := pixels.getD (off + 3) 0
        -- 2 horizontal copies of each 4-byte pixel
        outRow := outRow.push b0 |>.push b1 |>.push b2 |>.push b3
        outRow := outRow.push b0 |>.push b1 |>.push b2 |>.push b3
      -- 2 vertical copies of each doubled row
      out := out ++ outRow ++ outRow
    return out
  makeBmp32 (width * 2) (heightSigned * 2) outPixels

private def checkBmpDoublePair (name : String) (mC mZig : Module) (input : ByteArray)
    (expected : Option ByteArray) (fuel : Nat := 200000) : IO Unit := do
  let outC ←
    match Content.runContent mC fuel input with
    | .accepted out _ _ => pure out
    | other => fail s!"bmp-double.wasm ({name}): unexpected {repr other}"
  let outZig ←
    match Content.runContent mZig fuel input with
    | .accepted out _ _ => pure out
    | other => fail s!"bmp-double2.wasm ({name}): unexpected {repr other}"
  if outC.data != outZig.data then
    fail s!"{name}: C ({outC.size}B) and Zig ({outZig.size}B) outputs differ"
  match expected with
  | some exp =>
    if outC.data != exp.data then
      fail s!"{name}: output ({outC.size}B) does not match reference ({exp.size}B)"
  | none =>
    if outC.size != 0 then
      fail s!"{name}: expected empty rejection output, got {outC.size}B"

private def repoPath (rel : String) : IO System.FilePath := do
  if ← System.FilePath.pathExists rel then
    pure rel
  else
    pure (System.FilePath.mk ".." / rel)


/-- Deterministic pseudo-random bytes (64-bit LCG), for differential fuzzing. -/
private def lcgBytes (seed len : Nat) : ByteArray := Id.run do
  let mut x := seed * 6364136223846793005 + 1442695040888963407
  let mut out := ByteArray.emptyWithCapacity len
  for _ in [:len] do
    x := (x * 6364136223846793005 + 1442695040888963407) % 2 ^ 64
    out := out.push (UInt8.ofNat (x >>> 33))
  return out

/-- Pseudo-random printable ASCII (digits, letters, spaces, dashes, newlines). -/
private def lcgText (seed len : Nat) : ByteArray :=
  let alphabet := "0123456789 abcXYZ-\n4532015112830366".toUTF8
  ⟨(lcgBytes seed len).data.map fun b => alphabet[b.toNat % alphabet.size]!⟩

private def outcomeKind : Gen.Outcome → String
  | .accepted _ => "accepted"
  | .rejected _ => "rejected"
  | .trapped _ => "trapped"
  | .outOfFuel => "outOfFuel"
  | .contractError _ => "contractError"

/--
Run every input through the interpreter and through the generated Lean code,
requiring identical outcomes, outputs, final memory, and globals.
-/
private def diffCheck (rel : String) (c : Gen.Compiled) (inputs : List ByteArray)
    (fuel : Nat := 50_000_000) : IO Unit := do
  let m ← expectOk rel (← Decode.decodeFile (← repoPath rel))
  let mut interpMs := 0
  let mut genMs := 0
  let mut kinds : Std.HashMap String Nat := {}
  for input in inputs do
    let t0 ← IO.monoMsNow
    let a ← IO.lazyPure fun _ => Gen.observeInterp m fuel input
    let t1 ← IO.monoMsNow
    let b ← IO.lazyPure fun _ => Gen.observeCompiled c m fuel input
    let t2 ← IO.monoMsNow
    interpMs := interpMs + (t1 - t0)
    genMs := genMs + (t2 - t1)
    if a != b then
      fail s!"{rel}: generated code disagrees with interpreter on {input.size}-byte input\n  interpreter: {repr a.outcome}\n  generated:   {repr b.outcome}\n  memory equal: {a.memory == b.memory}, globals equal: {a.globals == b.globals}"
    kinds := kinds.insert (outcomeKind a.outcome) (kinds.getD (outcomeKind a.outcome) 0 + 1)
  let summary := ", ".intercalate (kinds.toList.map fun (k, n) => s!"{n} {k}")
  IO.println s!"  {rel}: {inputs.length} inputs agree ({summary}); interpreter {interpMs} ms, generated {genMs} ms"

def main : IO Unit := do
  -- 1. Core QIP text/bytes components decoded directly from compiled .wasm files
  let idMod ← expectOk "bytes/identity.wasm" (← Decode.decodeFile (← repoPath "bytes/identity.wasm"))
  expectContentStr "identity" idMod "QIP binary decode" "QIP binary decode"

  let helloMod ← expectOk "text/hello.wasm" (← Decode.decodeFile (← repoPath "text/hello.wasm"))
  let helloNaiveMod ← expectOk "text/hello-naive.wasm" (← Decode.decodeFile (← repoPath "text/hello-naive.wasm"))
  expectContentStr "hello empty" helloMod "" "Hello, World"
  expectContentStr "hello Lean" helloMod "Lean" "Hello, Lean"
  expectContentStr "hello-naive empty" helloNaiveMod "" "Hello, World"
  expectContentStr "hello-naive Lean" helloNaiveMod "Lean" "Hello, Lean"

  let luhnMod ← expectOk "text/luhn.wasm" (← Decode.decodeFile (← repoPath "text/luhn.wasm"))
  expectContentStr "luhn valid" luhnMod "79927398713" "79927398713"
  expectContentStr "luhn formatted" luhnMod "  4532-0151-1283-0366\n" "4532015112830366"
  expectRejected "luhn bad checksum" luhnMod "79927398714"
    { raw := 11, inputOffset := some 11, failureMode := some 0 }
  expectRejected "luhn bad char" luhnMod "799a"
    { raw := 3, inputOffset := some 3, failureMode := some 0 }

  let b64Mod ← expectOk "bytes/base64-encode.wasm" (← Decode.decodeFile (← repoPath "bytes/base64-encode.wasm"))
  expectContentStr "base64-encode" b64Mod "Hello, QIP!" "SGVsbG8sIFFJUCE="

  let crcMod ← expectOk "bytes/crc32-hex.wasm" (← Decode.decodeFile (← repoPath "bytes/crc32-hex.wasm"))
  expectContentStr "crc32-hex" crcMod "123456789" "cbf43926"

  let wcMod ← expectOk "text/wc.wasm" (← Decode.decodeFile (← repoPath "text/wc.wasm"))
  expectContentStr "wc" wcMod "one two\nthree\n" "       2       3      14"

  let xorMod ← expectOk "bytes/xor.wasm" (← Decode.decodeFile (← repoPath "bytes/xor.wasm"))
  match Content.init xorMod with
  | .ok _ => pure ()
  | .error e => fail s!"bytes/xor.wasm: Content.init failed with {repr e}"

  -- 2. bmp-double.wasm (C) vs bmp-double2.wasm (Zig): decode, Content.init, and differential execution
  let bmpC ← expectOk "image/bmp/bmp-double.wasm" (← Decode.decodeFile (← repoPath "image/bmp/bmp-double.wasm"))
  let bmpZig ← expectOk "image/bmp/bmp-double2.wasm" (← Decode.decodeFile (← repoPath "image/bmp/bmp-double2.wasm"))

  match Content.init bmpC, Content.init bmpZig with
  | .ok ciC, .ok ciZig =>
    if (ciC.abi.inputContentType.bind String.fromUTF8?) != some "image/bmp" ||
       (ciC.abi.outputContentType.bind String.fromUTF8?) != some "image/bmp" then
      fail "bmp-double.wasm: unexpected content type metadata"
    if (ciZig.abi.inputContentType.bind String.fromUTF8?) != some "image/bmp" ||
       (ciZig.abi.outputContentType.bind String.fromUTF8?) != some "image/bmp" then
      fail "bmp-double2.wasm: unexpected content type metadata"
  | .error e, _ => fail s!"bmp-double.wasm: Content.init failed with {repr e}"
  | _, .error e => fail s!"bmp-double2.wasm: Content.init failed with {repr e}"

  -- 1x1 BMP
  let px1x1 : Array UInt8 := #[0x10, 0x20, 0x30, 0xff]
  checkBmpDoublePair "1x1" bmpC bmpZig (makeBmp32 1 1 px1x1) (some (doubleBmp32Ref 1 1 px1x1))

  -- 2x2 bottom-up BMP (distinct BGRA pixels)
  let px2x2 : Array UInt8 := #[
    0x01, 0x02, 0x03, 0xff, 0x11, 0x12, 0x13, 0xfe,
    0x21, 0x22, 0x23, 0xfd, 0x31, 0x32, 0x33, 0xfc
  ]
  checkBmpDoublePair "2x2 bottom-up" bmpC bmpZig (makeBmp32 2 2 px2x2) (some (doubleBmp32Ref 2 2 px2x2))

  -- 3x2 bottom-up BMP (distinct BGRA pixels)
  let px3x2 : Array UInt8 := #[
    0xaa, 0x01, 0x02, 0xff, 0xbb, 0x03, 0x04, 0xff, 0xcc, 0x05, 0x06, 0xff,
    0xdd, 0x07, 0x08, 0xff, 0xee, 0x09, 0x0a, 0xff, 0xff, 0x0b, 0x0c, 0xff
  ]
  checkBmpDoublePair "3x2 bottom-up" bmpC bmpZig (makeBmp32 3 2 px3x2) (some (doubleBmp32Ref 3 2 px3x2))

  -- 3x2 top-down BMP (negative height = -2):
  -- Differential execution previously caught a divergence here: bmp-double2.zig
  -- did `@intCast(height)` before `if (height < 0)`, which is UB for negative
  -- heights and let LLVM drop the top-down branch (Zig returned 0 bytes).
  -- Fixed by using `@abs(height)`; both builds must now match the reference.
  checkBmpDoublePair "3x2 top-down" bmpC bmpZig (makeBmp32 3 (-2) px3x2) (some (doubleBmp32Ref 3 (-2) px3x2))

  -- Invalid BMP inputs (too short, bad magic, truncated pixels)
  checkBmpDoublePair "empty" bmpC bmpZig ByteArray.empty none
  checkBmpDoublePair "too short" bmpC bmpZig "BMshort".toUTF8 none
  checkBmpDoublePair "bad magic" bmpC bmpZig (ByteArray.mk (Array.replicate 64 0x00)) none
  checkBmpDoublePair "truncated pixels" bmpC bmpZig (makeBmp32 2 2 px1x1) none

  -- Oversized dimensions. `width = 0x40000001` used to wrap `width * 4` to 4 and
  -- `width * 8` to 8, passing the size checks and then writing from the output
  -- buffer to the end of memory before trapping. Both builds now reject any
  -- dimension above INPUT_CAP / 4 before computing strides.
  checkBmpDoublePair "width 0x40000001 (stride overflow)" bmpC bmpZig
    (makeBmp32 0x40000001 1 px1x1) none
  checkBmpDoublePair "width INPUT_CAP/4 + 1" bmpC bmpZig
    (makeBmp32 (2 ^ 21 + 1) 1 (px1x1 ++ px1x1)) none
  checkBmpDoublePair "height INT32_MIN" bmpC bmpZig
    (makeBmp32 1 (-(2 ^ 31)) (px1x1 ++ px1x1)) none

  -- 3. Additional larger real integer-only QIP components decode & validate cleanly
  for rel in [
    "bytes/bytes-to-sha256.wasm",
    "bytes/zlib-compress-fixed-huffman.wasm",
    "application/wasm/wasm-strict-profile.wasm"
  ] do
    let m ← expectOk rel (← Decode.decodeFile (← repoPath rel))
    match Content.init m with
    | .ok _ => pure ()
    | .error e => fail s!"{rel}: Content.init failed with {repr e}"

  -- 4. SIMD module must be cleanly rejected by the integer-only decoder
  match ← Decode.decodeFile (← repoPath "image/bmp/bmp-double-simd.wasm") with
  | .error (.unsupportedValType 0x7b _) => pure ()
  | .error (.unsupportedFeature "SIMD instructions" _) => pure ()
  | other => fail s!"bmp-double-simd.wasm: expected SIMD rejection, got {repr other}"

  -- 5. Wasm-to-Lean: QipGen/ must be up to date with the .wasm files and the
  --    translator, and the generated code must match the interpreter exactly.
  for (rel, name) in Gen.manifest do
    let m ← expectOk rel (← Decode.decodeFile (← repoPath rel))
    match ToLean.genModule m s!"QipGen.{name}" rel with
    | .error e => fail s!"{rel}: translation failed: {e}"
    | .ok src =>
      let cur ← IO.FS.readFile ((← repoPath "lean/QipGen") / s!"{name}.lean")
      if cur != src then fail s!"QipGen/{name}.lean is out of date; run `lake exe WasmToLean --all`"
  IO.println "Differential: generated Lean vs interpreter"
  let texts := (List.range 12).map fun i => lcgText (100 + i) (i * 7)
  let bins := (List.range 12).map fun i => lcgBytes (200 + i) (i * 11)
  let strs (xs : List String) := xs.map String.toUTF8
  diffCheck "bytes/identity.wasm" QipGen.Identity.compiled (strs ["", "QIP"] ++ bins)
  diffCheck "text/hello.wasm" QipGen.Hello.compiled (strs ["", "Lean", "World"] ++ texts)
  diffCheck "text/hello-naive.wasm" QipGen.HelloNaive.compiled (strs ["", "Lean", "World"] ++ texts)
  diffCheck "text/luhn.wasm" QipGen.Luhn.compiled
    (strs ["79927398713", "  4532-0151-1283-0366\n", "79927398714", "799a", ""] ++ texts)
  diffCheck "text/wc.wasm" QipGen.Wc.compiled (strs ["one two\nthree\n", ""] ++ texts)
  diffCheck "bytes/base64-encode.wasm" QipGen.Base64Encode.compiled (strs ["Hello, QIP!", "", "a", "ab"] ++ bins)
  diffCheck "bytes/crc32-hex.wasm" QipGen.Crc32Hex.compiled (strs ["123456789", ""] ++ bins)
  diffCheck "bytes/xor.wasm" QipGen.Xor.compiled (strs ["", "abc"] ++ bins)
  diffCheck "bytes/bytes-to-sha256.wasm" QipGen.BytesToSha256.compiled
    (strs ["", "abc", String.ofList (List.replicate 200 'q')] ++ bins)
  diffCheck "bytes/zlib-compress-fixed-huffman.wasm" QipGen.ZlibCompressFixedHuffman.compiled
    (strs ["", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab", "Hello, Hello, Hello!"] ++ texts ++ bins)
  let wasmInputs := [idMod, helloMod, luhnMod].map fun _ => ByteArray.empty
  let realWasm ← ["bytes/identity.wasm", "text/hello.wasm", "text/luhn.wasm", "bytes/crc32-hex.wasm"].mapM
    fun rel => do IO.FS.readBinFile (← repoPath rel)
  diffCheck "application/wasm/wasm-strict-profile.wasm" QipGen.WasmStrictProfile.compiled
    (wasmInputs ++ realWasm ++ bins)
  let bmps := [makeBmp32 1 1 px1x1, makeBmp32 2 2 px2x2, makeBmp32 3 2 px3x2, makeBmp32 3 (-2) px3x2,
    makeBmp32 2 2 px1x1, ByteArray.empty, "BMshort".toUTF8, ByteArray.mk (Array.replicate 64 0x00)] ++
    ((List.range 6).map fun i =>
      makeBmp32 (i + 1) (if i % 2 == 0 then (i + 2 : Int) else -(i + 2 : Int))
        (lcgBytes (300 + i) ((i + 1) * (i + 2) * 4)).data)
  diffCheck "image/bmp/bmp-double.wasm" QipGen.BmpDouble.compiled (bmps ++ bins)
  diffCheck "image/bmp/bmp-double2.wasm" QipGen.BmpDouble2.compiled (bmps ++ bins)

  IO.println "All real-file .wasm decode & differential execution tests passed."

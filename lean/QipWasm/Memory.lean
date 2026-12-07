import Std.Data.TreeMap

/-!
# Fixed-Size Sparse Linear Memory

Models wasm32 linear memory with a fixed page count (`pages * 65536` bytes)
backed by a sparse `Std.TreeMap Nat UInt8`. Unwritten addresses read as `0`, so
large fixed memories (such as 64 MiB / 1024 pages in `bytes/identity.wat`)
instantiate in O(1) time and stay tractable in both `#eval` and proofs.
-/

namespace QipWasm

/-- WebAssembly linear memory page size in bytes (64 KiB). -/
def pageSize : Nat := 65536

/-- Fixed-size wasm32 linear memory with sparse byte storage. -/
structure Memory where
  pages : Nat
  bytes : Std.TreeMap Nat UInt8 := {}

instance : Repr Memory where
  reprPrec m _ := s!"Memory(pages := {m.pages}, nonZeroEntries := {m.bytes.size})"

namespace Memory

/-- Create a zero-initialized fixed memory of `pages` 64 KiB pages. -/
def empty (pages : Nat) : Memory :=
  { pages := pages, bytes := {} }

/-- Total linear memory size in bytes. -/
def byteLength (m : Memory) : Nat :=
  m.pages * pageSize

/-- Check whether `[addr, addr + width)` lies within linear memory. -/
def inBounds (m : Memory) (addr width : Nat) : Bool :=
  addr + width ≤ m.byteLength

/-- Read a single byte without bounds checking (defaults to `0`). -/
def readByteUnchecked (m : Memory) (addr : Nat) : UInt8 :=
  m.bytes.getD addr 0

/-- Write a single byte without bounds checking. -/
def writeByteUnchecked (m : Memory) (addr : Nat) (b : UInt8) : Memory :=
  { m with bytes := m.bytes.insert addr b }

/-- Bounds-checked single-byte read. -/
def readByte (m : Memory) (addr : Nat) : Option UInt8 :=
  if addr < m.byteLength then
    some (m.readByteUnchecked addr)
  else
    none

/-- Bounds-checked single-byte write. -/
def writeByte (m : Memory) (addr : Nat) (b : UInt8) : Option Memory :=
  if addr < m.byteLength then
    some (m.writeByteUnchecked addr b)
  else
    none

/-- Read `len` consecutive bytes starting at `addr`. -/
def readBytes (m : Memory) (addr len : Nat) : Option ByteArray :=
  if addr + len ≤ m.byteLength then
    let rec go : Nat → Nat → ByteArray → ByteArray
      | 0, _, acc => acc
      | rem + 1, i, acc => go rem (i + 1) (acc.push (m.readByteUnchecked (addr + i)))
    some (go len 0 (ByteArray.emptyWithCapacity len))
  else
    none

/-- Write all bytes of `bs` starting at `addr`. -/
def writeBytes (m : Memory) (addr : Nat) (bs : ByteArray) : Option Memory :=
  if addr + bs.size ≤ m.byteLength then
    let rec go : Nat → Nat → Memory → Memory
      | 0, _, cur => cur
      | rem + 1, i, cur => go rem (i + 1) (cur.writeByteUnchecked (addr + i) (bs.get! i))
    some (go bs.size 0 m)
  else
    none

/-- Little-endian unsigned read of `width` bytes (1, 2, 4, or 8). -/
def readNatLE (m : Memory) (addr width : Nat) : Option Nat :=
  if addr + width ≤ m.byteLength then
    let rec go : Nat → Nat → Nat → Nat
      | 0, _, acc => acc
      | rem + 1, i, acc =>
        let b := (m.readByteUnchecked (addr + i)).toNat
        go rem (i + 1) (acc + b * (2 ^ (8 * i)))
    some (go width 0 0)
  else
    none

/-- Little-endian write of the low `width` bytes of `val`. -/
def writeNatLE (m : Memory) (addr width val : Nat) : Option Memory :=
  if addr + width ≤ m.byteLength then
    let rec go : Nat → Nat → Memory → Memory
      | 0, _, cur => cur
      | rem + 1, i, cur =>
        let b : UInt8 := UInt8.ofNat ((val / (2 ^ (8 * i))) % 256)
        go rem (i + 1) (cur.writeByteUnchecked (addr + i) b)
    some (go width 0 m)
  else
    none

/-- Wasm `memory.fill`: write `len` copies of `val` starting at `dst`. -/
def fill (m : Memory) (dst : Nat) (val : UInt8) (len : Nat) : Option Memory :=
  if dst + len ≤ m.byteLength then
    let rec go : Nat → Nat → Memory → Memory
      | 0, _, cur => cur
      | rem + 1, i, cur => go rem (i + 1) (cur.writeByteUnchecked (dst + i) val)
    some (go len 0 m)
  else
    none

/--
Wasm `memory.copy`: copy `len` bytes from `src` to `dst`.
Reads from the pre-copy snapshot `m`, so overlapping source and destination
ranges behave identically to Wasm's overlap-safe copy semantics.
-/
def copy (m : Memory) (dst src len : Nat) : Option Memory :=
  if dst + len ≤ m.byteLength && src + len ≤ m.byteLength then
    let rec go : Nat → Nat → Memory → Memory
      | 0, _, cur => cur
      | rem + 1, i, cur =>
        go rem (i + 1) (cur.writeByteUnchecked (dst + i) (m.readByteUnchecked (src + i)))
    some (go len 0 m)
  else
    none

/-! ### Core Memory Lemmas -/

@[simp]
theorem byteLength_empty (pages : Nat) : (Memory.empty pages).byteLength = pages * pageSize := rfl

@[simp]
theorem readByteUnchecked_empty (pages addr : Nat) :
    (Memory.empty pages).readByteUnchecked addr = 0 := by
  simp [Memory.empty, readByteUnchecked]

@[simp]
theorem byteLength_writeByteUnchecked (m : Memory) (addr : Nat) (b : UInt8) :
    (m.writeByteUnchecked addr b).byteLength = m.byteLength := rfl

theorem readByteUnchecked_writeByteUnchecked_self (m : Memory) (addr : Nat) (b : UInt8) :
    (m.writeByteUnchecked addr b).readByteUnchecked addr = b := by
  simp [writeByteUnchecked, readByteUnchecked]

theorem readByteUnchecked_writeByteUnchecked_ne (m : Memory) {a1 a2 : Nat} (h : a1 ≠ a2) (b : UInt8) :
    (m.writeByteUnchecked a1 b).readByteUnchecked a2 = m.readByteUnchecked a2 := by
  simp [writeByteUnchecked, readByteUnchecked, Std.TreeMap.getD_insert]
  intro heq
  exact absurd heq h

theorem readByte_writeByte_self {m m' : Memory} {addr : Nat} {b : UInt8}
    (h : m.writeByte addr b = some m') :
    m'.readByte addr = some b := by
  unfold writeByte at h
  split at h
  · cases h
    simp [readByte, readByteUnchecked_writeByteUnchecked_self, *]
  · cases h

theorem readByte_writeByte_ne {m m' : Memory} {a1 a2 : Nat} {b : UInt8}
    (hne : a1 ≠ a2) (h : m.writeByte a1 b = some m') :
    m'.readByte a2 = m.readByte a2 := by
  unfold writeByte at h
  split at h
  · cases h
    simp [readByte, byteLength_writeByteUnchecked, readByteUnchecked_writeByteUnchecked_ne m hne b]
  · cases h

end Memory

end QipWasm

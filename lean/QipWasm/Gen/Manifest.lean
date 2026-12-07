/-!
# Generated-Module Manifest

The repository `.wasm` files translated into `lean/QipGen/` by
`lake exe WasmToLean --all`. Paths are relative to the repository root.
-/

namespace QipWasm.Gen

/-- `(wasm path, Lean module name under QipGen)`. -/
def manifest : List (String × String) := [
  ("bytes/identity.wasm", "Identity"),
  ("text/hello.wasm", "Hello"),
  ("text/hello-naive.wasm", "HelloNaive"),
  ("text/luhn.wasm", "Luhn"),
  ("text/wc.wasm", "Wc"),
  ("bytes/base64-encode.wasm", "Base64Encode"),
  ("bytes/crc32-hex.wasm", "Crc32Hex"),
  ("bytes/xor.wasm", "Xor"),
  ("bytes/bytes-to-sha256.wasm", "BytesToSha256"),
  ("bytes/zlib-compress-fixed-huffman.wasm", "ZlibCompressFixedHuffman"),
  ("application/wasm/wasm-strict-profile.wasm", "WasmStrictProfile"),
  ("image/bmp/bmp-double.wasm", "BmpDouble"),
  ("image/bmp/bmp-double2.wasm", "BmpDouble2")
]

end QipWasm.Gen

// A one-page bytes component whose render reports a pointer past the end of its memory.
export function outOfBoundsComponent() {
  const encoder = new TextEncoder();
  const sleb = (value) => {
    const out = [];
    for (;;) {
      const byte = Number(value & 0x7fn);
      value >>= 7n;
      if ((value === 0n && !(byte & 0x40)) || (value === -1n && byte & 0x40)) return [...out, byte];
      out.push(byte | 0x80);
    }
  };
  const uleb = (n) => sleb(BigInt(n)); // small non-negative values only
  const vec = (items) => [...uleb(items.length), ...items.flat()];
  const section = (id, body) => [id, ...uleb(body.length), ...body];
  const name = (text) => vec([...encoder.encode(text)].map((b) => [b]));
  const body = (code) => vec([[0x00, ...code, 0x0b]]).slice(1); // no locals
  const fn = (code) => { const b = body(code); return [...uleb(b.length), ...b]; };
  const result = (0x1_0000n << 32n) | 1n; // pointer 65536 in a 65536-byte memory, size 1
  return new Uint8Array([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    ...section(1, vec([[0x60, 0x00, 0x01, 0x7f], [0x60, 0x01, 0x7f, 0x01, 0x7e]])),
    ...section(3, vec([[0], [0], [0], [1]])),
    ...section(5, vec([[0x01, 0x01, 0x01]])),
    ...section(7, vec([
      [...name("memory"), 0x02, 0], [...name("input_ptr"), 0x00, 0],
      [...name("input_bytes_cap"), 0x00, 1], [...name("output_bytes_cap"), 0x00, 2], [...name("render"), 0x00, 3],
    ])),
    ...section(10, vec([
      fn([0x41, 0x00]), fn([0x41, ...sleb(1024n)]), fn([0x41, ...sleb(1024n)]), fn([0x42, ...sleb(result)]),
    ])),
  ]);
}

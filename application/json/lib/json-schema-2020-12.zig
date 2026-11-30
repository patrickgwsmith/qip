// Shared JSON Schema 2020-12 machinery: the JSON parser, exact decimal
// numbers, URI resolution, the ECMA-262 regex subset and its Pike VM, and the
// schema index that resolves $id, $anchor, $dynamicAnchor and $ref.
//
// json-schema-2020-12-must-be-valid.zig evaluates schemas directly with it.
// json-schema-to-wasm.zig uses the same index to resolve a schema ahead of
// time, and lib/json-schema-runtime.zig reuses the number and regex code.
//
// Nothing here recurses or calls through a function pointer, and every loop
// has a counter that only moves one way, so the validator passes the strict
// profile and the bounded-loop checker. Nested structure (JSON containers,
// regex groups, subschemas) is walked with an explicit stack whose size is the
// depth limit. Loops whose work is not bounded by one pass over their input
// count their steps up to a budget. The shapes LLVM emits decide what the
// checker can read, so some loops are written in a particular form or kept
// in a function of their own; the comments there say why.
const std = @import("std");
pub const unicode_letter = @import("json-schema-unicode-letter.zig");

pub const MAX_DEPTH: usize = 512;
pub const MAX_REGEX_INSTS: usize = 20_000;
pub const MAX_REGEX_GROUP_DEPTH: usize = 64;
// Steps the regex compiler may take. A step visits one node of the pattern's
// tree, so this only binds patterns like (){100000000} that repeat an empty
// group; anything that emits instructions hits MAX_REGEX_INSTS first.
pub const MAX_REGEX_COMPILE_STEPS: u32 = 1 << 22;
// Steps validation may take: one per subschema frame entered and one per
// frame left. Boolean and leaf subschemas need no frame and take none.
// Exhausting it traps as a resource limit, like MAX_DEPTH. Schemas that nest
// anyOf or oneOf can take exponential time; this caps that at seconds.
pub const MAX_VALIDATE_STEPS: u32 = 1 << 28;
// A number whose exponent's magnitude reaches this traps when it is compared,
// rather than comparing inexactly. With it, every place value fits an i64.
pub const MAX_EXPONENT: i64 = 1_000_000_000;
pub const DEFAULT_BASE = "https://json-schema.invalid/schema.json";
pub const DIALECT_2020_12 = "https://json-schema.org/draft/2020-12/schema";

pub const Error = error{
    OutOfMemory,
    InvalidEnvelope,
    InvalidJson,
    MissingKey,
    BadSchema,
    Unsupported,
    TooDeep,
};

// ---------------------------------------------------------------------------
// Bump allocation
//
// Everything is allocated from a FixedBufferAllocator, but through these
// functions rather than its std.mem.Allocator interface. The interface calls
// through a vtable, which compiles to call_indirect. Code that also uses the
// interface on the same buffer stays consistent, since both move end_index.

pub const Arena = std.heap.FixedBufferAllocator;

pub fn allocIn(a: *Arena, comptime T: type, n: usize) Error![]T {
    const base = @intFromPtr(a.buffer.ptr);
    const start = std.mem.alignForward(usize, base + a.end_index, @alignOf(T)) - base;
    const bytes = std.math.mul(usize, n, @sizeOf(T)) catch return error.OutOfMemory;
    if (start > a.buffer.len or bytes > a.buffer.len - start) return error.OutOfMemory;
    a.end_index = start + bytes;
    const ptr: [*]T = @ptrCast(@alignCast(a.buffer.ptr + start));
    return ptr[0..n];
}

pub fn createIn(a: *Arena, comptime T: type) Error!*T {
    return &(try allocIn(a, T, 1))[0];
}

pub fn dupeIn(a: *Arena, comptime T: type, src: []const T) Error![]T {
    const out = try allocIn(a, T, src.len);
    @memcpy(out, src);
    return out;
}

pub fn concatIn(a: *Arena, parts: []const []const u8) Error![]u8 {
    var len: usize = 0;
    for (parts) |part| len += part.len;
    const out = try allocIn(a, u8, len);
    var o: usize = 0;
    for (parts) |part| {
        @memcpy(out[o..][0..part.len], part);
        o += part.len;
    }
    return out;
}

// Gives back the end of out when it is still the arena's last allocation.
pub fn shrinkIn(a: *Arena, comptime T: type, out: []T, n: usize) []T {
    const end = @intFromPtr(out.ptr) + out.len * @sizeOf(T);
    if (end == @intFromPtr(a.buffer.ptr) + a.end_index) a.end_index -= (out.len - n) * @sizeOf(T);
    return out[0..n];
}

// ---------------------------------------------------------------------------
// Byte strings
//
// std.mem's searches compile to loop shapes the bounded-loop checker cannot
// read, such as a remaining count folded into the pointer arithmetic. These
// are plain index loops. They stay out of line so that the shape does not
// change with the code around each call.

pub noinline fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

// s == word for a word known at compile time, unrolled: no loop and no call.
pub inline fn isWord(s: []const u8, comptime word: []const u8) bool {
    if (s.len != word.len) return false;
    inline for (word, 0..) |c, i| {
        if (s[i] != c) return false;
    }
    return true;
}

pub fn startsWith(s: []const u8, prefix: []const u8) bool {
    return s.len >= prefix.len and eql(s[0..prefix.len], prefix);
}

pub noinline fn indexOfBytePos(s: []const u8, start: usize, c: u8) ?usize {
    var i = start;
    while (i < s.len) : (i += 1) {
        if (s[i] == c) return i;
    }
    return null;
}

pub fn indexOfByte(s: []const u8, c: u8) ?usize {
    return indexOfBytePos(s, 0, c);
}

pub fn lastIndexOfByte(s: []const u8, c: u8) ?usize {
    const k = bytesAfterLast(s, c);
    return if (k < s.len) s.len - 1 - k else null;
}

// How many bytes follow the last c in s, or s.len when there is none.
noinline fn bytesAfterLast(s: []const u8, c: u8) usize {
    var k: usize = 0;
    while (k < s.len) : (k += 1) {
        if (s[s.len - 1 - k] == c) break;
    }
    return k;
}

pub noinline fn skipDigits(s: []const u8, from: usize) usize {
    var i = from;
    while (i < s.len) : (i += 1) {
        if (s[i] < '0' or s[i] > '9') return i;
    }
    return i;
}

// Strict UTF-8, as std.unicode.utf8ValidateSlice: no overlong forms, no
// surrogates, nothing past U+10FFFF. Each turn steps over one sequence.
pub noinline fn utf8Valid(s: []const u8) bool {
    var i: usize = 0;
    var steps: usize = 0;
    while (steps < s.len) : (steps += 1) {
        if (i >= s.len) return true;
        const b = s[i];
        if (b < 0x80) {
            i += 1;
            continue;
        }
        // The first continuation byte's range depends on the lead byte;
        // the rest are always 80..BF.
        var len: usize = 0;
        var lo: u8 = 0x80;
        var hi: u8 = 0xBF;
        switch (b) {
            0xC2...0xDF => len = 2,
            0xE0 => {
                len = 3;
                lo = 0xA0;
            },
            0xE1...0xEC, 0xEE, 0xEF => len = 3,
            0xED => {
                len = 3;
                hi = 0x9F;
            },
            0xF0 => {
                len = 4;
                lo = 0x90;
            },
            0xF1...0xF3 => len = 4,
            0xF4 => {
                len = 4;
                hi = 0x8F;
            },
            else => return false,
        }
        if (s.len - i < len) return false;
        if (s[i + 1] < lo or s[i + 1] > hi) return false;
        for (s[i + 2 .. i + len]) |c| {
            if (c < 0x80 or c > 0xBF) return false;
        }
        i += len;
    }
    return i >= s.len;
}

// ---------------------------------------------------------------------------
// Built-in meta-schemas

pub const Embedded = struct { uri: []const u8, json: []const u8 };

// The files stay as published; whitespace outside strings is dropped at
// compile time, which keeps about 3 KB out of the Wasm.
pub fn embedMinified(comptime path: []const u8) []const u8 {
    comptime {
        const src = @embedFile(path);
        @setEvalBranchQuota(src.len * 20);
        var out: [src.len]u8 = undefined;
        var n: usize = 0;
        var in_string = false;
        var escaped = false;
        for (src) |c| {
            if (in_string) {
                if (escaped) {
                    escaped = false;
                } else if (c == '\\') {
                    escaped = true;
                } else if (c == '"') {
                    in_string = false;
                }
            } else if (c == ' ' or c == '\n' or c == '\r' or c == '\t') {
                continue;
            } else if (c == '"') {
                in_string = true;
            }
            out[n] = c;
            n += 1;
        }
        const final = out[0..n].*;
        return &final;
    }
}

// Unrolled, so there is no loop over the fixed-length table.
pub fn embeddedFor(uri: []const u8) ?Embedded {
    inline for (embedded_schemas) |e| {
        if (eql(e.uri, uri)) return e;
    }
    return null;
}

pub const embedded_schemas = [_]Embedded{
    .{ .uri = "https://json-schema.org/draft/2020-12/schema", .json = embedMinified("json-schema-2020-12/schema.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/core", .json = embedMinified("json-schema-2020-12/meta-core.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/applicator", .json = embedMinified("json-schema-2020-12/meta-applicator.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/unevaluated", .json = embedMinified("json-schema-2020-12/meta-unevaluated.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/validation", .json = embedMinified("json-schema-2020-12/meta-validation.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/meta-data", .json = embedMinified("json-schema-2020-12/meta-meta-data.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/format-annotation", .json = embedMinified("json-schema-2020-12/meta-format-annotation.json") },
    .{ .uri = "https://json-schema.org/draft/2020-12/meta/content", .json = embedMinified("json-schema-2020-12/meta-content.json") },
};

// ---------------------------------------------------------------------------
// JSON values

pub const Number = struct { text: []const u8 };

pub const Value = union(enum) {
    null,
    boolean: bool,
    number: Number,
    string: []const u8,
    array: []Value,
    object: []Member,
};

pub const Member = struct { key: []const u8, value: Value };

// Loops that call out on each item of a list take one of two shapes. A
// search breaks out with the index and leaves the caller to test it against
// the length, so the index is still needed after the loop and LLVM keeps it
// counting up. Other loops count down a separate remaining-items counter.
// Written plainly, LLVM folds such a loop's counter into a countdown that it
// tests without a comparison, which the bounded-loop checker does not follow.
pub fn get(object: []const Member, key: []const u8) ?*const Value {
    const i = memberIndex(object, key);
    return if (i < object.len) &object[i].value else null;
}

// The index of key in object, or object.len.
pub noinline fn memberIndex(object: []const Member, key: []const u8) usize {
    var i: usize = 0;
    while (i < object.len) : (i += 1) {
        if (eql(object[i].key, key)) break;
    }
    return i;
}

// Every array and object is allocated once, at its final size, so a bump
// allocator holds nothing but the tree: no slices abandoned while a list grew.
// The tree takes at most 6 bytes of arena per input byte. An array item is a
// 12-byte Value for at least 2 input bytes ("0,"), a member a 20-byte Member
// for at least 5 ('"":0,'), and a decoded string is never longer than its
// source. Children wait on a stack in scratch until their container closes
// and are then copied out. A pending value or key takes at least 2 input
// bytes too, so the stack needs at most another 6 bytes per input byte, in
// scratch.
//
// Open containers are kept in frames, not on the call stack: one loop reads
// either a value or what follows one, and MAX_DEPTH is the frame count. The
// frames are a local of parseValue; as a field they would put a parser's
// default value, 4 KB, in the data section.
pub const JsonParser = struct {
    src: []const u8,
    pos: usize = 0,
    alloc: *Arena,
    scratch: *Arena,
    // Children of the open containers, innermost last. An object's members
    // wait as key and value pairs.
    stack: []Value = &.{},
    top: usize = 0,

    const Open = struct { base: usize, object: bool };

    pub fn parseDocument(alloc: *Arena, scratch: *Arena, src: []const u8) Error!Value {
        var parser = JsonParser{ .src = src, .alloc = alloc, .scratch = scratch };
        const value = try parser.parseTree();
        parser.skipWs();
        if (parser.pos != src.len) return error.InvalidJson;
        return value;
    }

    // Parses one value starting at pos. The stack is reserved in scratch for
    // the most children the rest of the input could hold, but only the part
    // used is touched, and it is given back once the value parses.
    pub noinline fn parseTree(p: *JsonParser) Error!Value {
        const mark = p.scratch.end_index;
        defer {
            p.scratch.end_index = mark;
            p.stack = &.{};
        }
        p.stack = try allocIn(p.scratch, Value, (p.src.len - p.pos) / 2 + 1);
        p.top = 0;
        return p.parseValue();
    }

    fn push(p: *JsonParser, value: Value) Error!void {
        if (p.top == p.stack.len) return error.OutOfMemory;
        p.stack[p.top] = value;
        p.top += 1;
    }

    pub fn skipWs(p: *JsonParser) void {
        var i = p.pos;
        while (i < p.src.len) : (i += 1) {
            switch (p.src[i]) {
                ' ', '\t', '\n', '\r' => {},
                else => break,
            }
        }
        p.pos = i;
    }

    pub fn literal(p: *JsonParser, word: []const u8) Error!void {
        if (!startsWith(p.src[p.pos..], word)) return error.InvalidJson;
        p.pos += word.len;
    }

    // Each turn of the loop consumes at least one byte or returns, so the
    // step budget is never the limit.
    pub noinline fn parseValue(p: *JsonParser) Error!Value {
        var frames: [MAX_DEPTH]Open = undefined;
        var depth: usize = 0;
        var value: Value = .null;
        var want_value = true;
        const budget = p.src.len - p.pos + 2;
        var steps: usize = 0;
        while (steps < budget) : (steps += 1) {
            if (want_value) {
                p.skipWs();
                if (p.pos >= p.src.len) return error.InvalidJson;
                const c = p.src[p.pos];
                if (c == '{' or c == '[') {
                    if (depth == MAX_DEPTH) return error.TooDeep;
                    const object = c == '{';
                    p.pos += 1;
                    p.skipWs();
                    if (p.pos < p.src.len and p.src[p.pos] == @as(u8, if (object) '}' else ']')) {
                        p.pos += 1;
                        value = if (object) .{ .object = &.{} } else .{ .array = &.{} };
                        want_value = false;
                        continue;
                    }
                    frames[depth] = .{ .base = p.top, .object = object };
                    depth += 1;
                    if (object) try p.memberKey();
                    continue;
                }
                value = try p.parseScalar();
                want_value = false;
                continue;
            }
            // A value just finished: it is the result, or it joins the
            // container on top, which then continues or closes.
            if (depth == 0) return value;
            try p.push(value);
            const open = frames[depth - 1];
            p.skipWs();
            if (p.pos >= p.src.len) return error.InvalidJson;
            const c = p.src[p.pos];
            p.pos += 1;
            if (c == ',') {
                if (open.object) try p.memberKey();
                want_value = true;
                continue;
            }
            if (c != @as(u8, if (open.object) '}' else ']')) return error.InvalidJson;
            value = try p.close(open);
            depth -= 1;
        }
        @trap();
    }

    // Reads `"key":` and leaves the key on the stack for its value.
    fn memberKey(p: *JsonParser) Error!void {
        p.skipWs();
        if (p.pos >= p.src.len or p.src[p.pos] != '"') return error.InvalidJson;
        const key = try p.parseString();
        p.skipWs();
        if (p.pos >= p.src.len or p.src[p.pos] != ':') return error.InvalidJson;
        p.pos += 1;
        try p.push(.{ .string = key });
    }

    fn close(p: *JsonParser, open: Open) Error!Value {
        const pending = p.stack[open.base..p.top];
        p.top = open.base;
        if (!open.object) return .{ .array = try dupeIn(p.alloc, Value, pending) };
        const members = try allocIn(p.alloc, Member, pending.len / 2);
        for (members, 0..) |*m, i| m.* = .{ .key = pending[2 * i].string, .value = pending[2 * i + 1] };
        return .{ .object = members };
    }

    fn parseScalar(p: *JsonParser) Error!Value {
        switch (p.src[p.pos]) {
            '"' => return .{ .string = try p.parseString() },
            't' => {
                try p.literal("true");
                return .{ .boolean = true };
            },
            'f' => {
                try p.literal("false");
                return .{ .boolean = false };
            },
            'n' => {
                try p.literal("null");
                return .null;
            },
            '-', '0'...'9' => return p.parseNumber(),
            else => return error.InvalidJson,
        }
    }

    pub fn hex4(src: []const u8, at: usize) Error!u21 {
        if (at + 4 > src.len) return error.InvalidJson;
        var value: u21 = 0;
        for (src[at..][0..4]) |c| {
            const digit: u21 = switch (c) {
                '0'...'9' => c - '0',
                'a'...'f' => c - 'a' + 10,
                'A'...'F' => c - 'A' + 10,
                else => return error.InvalidJson,
            };
            value = value * 16 + digit;
        }
        return value;
    }

    pub noinline fn parseString(p: *JsonParser) Error![]const u8 {
        const start = p.pos + 1;
        const scan = try stringEnd(p.src, start);
        const raw = p.src[start..scan.end];
        p.pos = scan.end + 1;
        if (scan.non_ascii and !utf8Valid(raw)) return error.InvalidJson;
        if (!scan.escaped) return raw;

        // Decoded text is never longer than its escaped form.
        const out = try allocIn(p.alloc, u8, raw.len);
        var o: usize = 0;
        var k: usize = 0;
        // Each turn consumes at least one byte of raw.
        var steps: usize = 0;
        while (steps < raw.len) : (steps += 1) {
            if (k >= raw.len) return shrinkIn(p.alloc, u8, out, o);
            const c = raw[k];
            if (c != '\\') {
                out[o] = c;
                o += 1;
                k += 1;
                continue;
            }
            if (k + 1 >= raw.len) return error.InvalidJson;
            const e = raw[k + 1];
            k += 2;
            const simple: ?u8 = switch (e) {
                '"' => '"',
                '\\' => '\\',
                '/' => '/',
                'b' => 0x08,
                'f' => 0x0c,
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                'u' => null,
                else => return error.InvalidJson,
            };
            if (simple) |byte| {
                out[o] = byte;
                o += 1;
                continue;
            }
            var cp = try hex4(raw, k);
            k += 4;
            if (cp >= 0xD800 and cp <= 0xDBFF and k + 6 <= raw.len and raw[k] == '\\' and raw[k + 1] == 'u') {
                const low = try hex4(raw, k + 2);
                if (low >= 0xDC00 and low <= 0xDFFF) {
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
                    k += 6;
                }
            }
            o += encodeWtf8(cp, out[o..]);
        }
        // Gives back the bytes the escapes saved.
        if (k >= raw.len) return shrinkIn(p.alloc, u8, out, o);
        @trap();
    }

    const Scan = struct { end: usize, escaped: bool, non_ascii: bool };

    // Finds the quote that closes a string whose text starts at start, and
    // whether the text has escapes or bytes past ASCII, so that plain ASCII
    // strings take one pass. Each turn steps over one byte or one escape.
    noinline fn stringEnd(src: []const u8, start: usize) Error!Scan {
        var i = start;
        var escaped = false;
        var high: u8 = 0;
        var steps: usize = 0;
        while (steps <= src.len) : (steps += 1) {
            if (i >= src.len) return error.InvalidJson;
            const c = src[i];
            if (c == '"') return .{ .end = i, .escaped = escaped, .non_ascii = high >= 0x80 };
            if (c < 0x20) return error.InvalidJson;
            high |= c;
            if (c == '\\') {
                escaped = true;
                i += 2;
            } else i += 1;
        }
        @trap();
    }

    pub fn parseNumber(p: *JsonParser) Error!Value {
        const src = p.src;
        const start = p.pos;
        var i = p.pos;
        if (src[i] == '-') i += 1;
        if (i >= src.len) return error.InvalidJson;
        if (src[i] == '0') {
            i += 1;
        } else if (src[i] >= '1' and src[i] <= '9') {
            i = skipDigits(src, i);
        } else return error.InvalidJson;
        if (i < src.len and src[i] == '.') {
            const digits = i + 1;
            i = skipDigits(src, digits);
            if (i == digits) return error.InvalidJson;
        }
        if (i < src.len and (src[i] == 'e' or src[i] == 'E')) {
            i += 1;
            if (i < src.len and (src[i] == '+' or src[i] == '-')) i += 1;
            const digits = i;
            i = skipDigits(src, digits);
            if (i == digits) return error.InvalidJson;
        }
        p.pos = i;
        return .{ .number = .{ .text = src[start..i] } };
    }

};

// Lone surrogates from \u escapes keep their 3-byte form (WTF-8), so they
// still count as one code point and compare equal to themselves.
pub fn encodeWtf8(cp: u21, out: []u8) usize {
    if (cp < 0x80) {
        out[0] = @intCast(cp);
        return 1;
    }
    if (cp < 0x800) {
        out[0] = @intCast(0xC0 | (cp >> 6));
        out[1] = @intCast(0x80 | (cp & 0x3F));
        return 2;
    }
    if (cp < 0x10000) {
        out[0] = @intCast(0xE0 | (cp >> 12));
        out[1] = @intCast(0x80 | ((cp >> 6) & 0x3F));
        out[2] = @intCast(0x80 | (cp & 0x3F));
        return 3;
    }
    out[0] = @intCast(0xF0 | (cp >> 18));
    out[1] = @intCast(0x80 | ((cp >> 12) & 0x3F));
    out[2] = @intCast(0x80 | ((cp >> 6) & 0x3F));
    out[3] = @intCast(0x80 | (cp & 0x3F));
    return 4;
}

pub const Decoded = struct { cp: u21, len: usize };

pub fn decodeAt(text: []const u8, i: usize) Decoded {
    const b = text[i];
    if (b < 0x80) return .{ .cp = b, .len = 1 };
    const len: usize = if (b >= 0xF0) 4 else if (b >= 0xE0) 3 else if (b >= 0xC0) 2 else 1;
    if (len == 1 or i + len > text.len) return .{ .cp = b, .len = 1 };
    var cp: u21 = switch (len) {
        2 => b & 0x1F,
        3 => b & 0x0F,
        else => b & 0x07,
    };
    for (text[i + 1 .. i + len]) |c| cp = (cp << 6) | (c & 0x3F);
    return .{ .cp = cp, .len = len };
}

pub fn codePointCount(text: []const u8) usize {
    var count: usize = 0;
    for (text) |b| {
        if ((b & 0xC0) != 0x80) count += 1;
    }
    return count;
}

// ---------------------------------------------------------------------------
// Exact decimal view of a JSON number: value = digits * 10^exp, where digits
// has no leading or trailing zeros (empty means zero).

pub const Decimal = struct {
    int: []const u8,
    frac: []const u8,
    lead: usize,
    end: usize,
    exp: i64,

    pub fn digit(d: Decimal, index: usize) u8 {
        return if (index < d.int.len) d.int[index] - '0' else d.frac[index - d.int.len] - '0';
    }

    pub fn isZero(d: Decimal) bool {
        return d.lead >= d.end;
    }

    pub fn digitCount(d: Decimal) usize {
        return d.end - d.lead;
    }
};

pub noinline fn decimal(text: []const u8) Decimal {
    var i: usize = 0;
    if (text[0] == '-') i = 1;
    const int_start = i;
    i = skipDigits(text, i);
    const int = text[int_start..i];
    var frac: []const u8 = "";
    if (i < text.len and text[i] == '.') {
        const frac_start = i + 1;
        i = skipDigits(text, frac_start);
        frac = text[frac_start..i];
    }
    var exp: i64 = 0;
    if (i < text.len) {
        i += 1;
        var negative = false;
        if (text[i] == '+' or text[i] == '-') {
            negative = text[i] == '-';
            i += 1;
        }
        // An exponent of MAX_EXPONENT or more traps as a resource limit, so
        // every exponent that is compared is exact. Leading zeros are fine.
        while (i < text.len) : (i += 1) {
            if (exp >= MAX_EXPONENT / 10) @trap();
            exp = exp * 10 + (text[i] - '0');
        }
        if (negative) exp = -exp;
    }
    var d = Decimal{ .int = int, .frac = frac, .lead = 0, .end = int.len + frac.len, .exp = exp - @as(i64, @intCast(frac.len)) };
    d.lead = zeroRun(d, 0, false);
    const trailing = zeroRun(d, d.lead, true);
    d.end -= trailing;
    d.exp += @intCast(trailing);
    return d;
}

// How many digits from lead (or back from end) are zeros, up to end.
noinline fn zeroRun(d: Decimal, lead: usize, from_end: bool) usize {
    const n = d.end - lead;
    var k: usize = 0;
    while (k < n) : (k += 1) {
        if (d.digit(if (from_end) d.end - 1 - k else lead + k) != 0) return k;
    }
    return n;
}

pub fn isIntegral(n: Number) bool {
    if (indexOfByte(n.text, '.') == null and indexOfByte(n.text, 'e') == null and indexOfByte(n.text, 'E') == null) return true;
    const d = decimal(n.text);
    return d.isZero() or d.exp >= 0;
}

// Modular arithmetic for multipleOf, with moduli below 2^127. Moduli that fit
// in 32 bits use 64-bit remainders. Larger ones never divide: a u128
// remainder is a compiler-rt routine whose loops have no provable bound.
// They add with one conditional subtraction, and multiply by doubling and
// adding one bit of b at a time.
const SMALL_MODULUS: u128 = std.math.maxInt(u32);

// a + b mod m for a, b < m.
pub fn addMod(a: u128, b: u128, m: u128) u128 {
    const sum = a + b;
    return if (sum >= m) sum - m else sum;
}

// a * b mod m for a, b < m.
pub noinline fn mulMod(a: u128, b: u128, m: u128) u128 {
    if (m <= SMALL_MODULUS) return @as(u64, @intCast(a)) * @as(u64, @intCast(b)) % @as(u64, @intCast(m));
    var result: u128 = 0;
    var x = a;
    for (0..128) |bit| {
        const rest = b >> @intCast(bit);
        if (rest == 0) break;
        if ((rest & 1) != 0) result = addMod(result, x, m);
        x = addMod(x, x, m);
    }
    return result;
}

// x mod m for any x below 2^64.
pub fn reduce(x: u64, m: u128) u128 {
    if (m > x) return x;
    return x % @as(u64, @intCast(m));
}

pub noinline fn powMod(base: u64, exponent: u64, modulus: u128) u128 {
    var result: u128 = reduce(1, modulus);
    var b = reduce(base, modulus);
    for (0..64) |bit| {
        const rest = exponent >> @intCast(bit);
        if ((rest & 1) != 0) result = mulMod(result, b, modulus);
        if (rest <= 1) break;
        b = mulMod(b, b, modulus);
    }
    return result;
}

// Orders two JSON numbers by exact value. -0 equals 0.
pub fn compareNumbers(a: []const u8, b: []const u8) std.math.Order {
    if (smallNumber(a)) |x| if (smallNumber(b)) |y| {
        // Scale both to the same number of decimal places, unless that
        // overflows.
        const places = @max(x.places, y.places);
        const sx = @mulWithOverflow(x.value, pow10[places - x.places]);
        const sy = @mulWithOverflow(y.value, pow10[places - y.places]);
        if (sx[1] == 0 and sy[1] == 0) return std.math.order(sx[0], sy[0]);
    };
    return compareDecimals(a, b);
}

pub noinline fn compareDecimals(a: []const u8, b: []const u8) std.math.Order {
    const da = decimal(a);
    const db = decimal(b);
    const sa: i2 = if (da.isZero()) 0 else if (a[0] == '-') -1 else 1;
    const sb: i2 = if (db.isZero()) 0 else if (b[0] == '-') -1 else 1;
    if (sa != sb) return std.math.order(sa, sb);
    if (sa == 0) return .eq;
    const magnitude = compareMagnitude(da, db);
    return if (sa < 0) magnitude.invert() else magnitude;
}

pub const SmallNumber = struct { value: i64, places: u8 };

pub const pow10 = blk: {
    var t: [19]i64 = undefined;
    t[0] = 1;
    for (1..t.len) |i| t[i] = t[i - 1] * 10;
    break :blk t;
};

// The common case: no exponent and at most 18 digits, read as an integer
// count of 10^-places. Anything else takes the Decimal path.
pub fn smallNumber(text: []const u8) ?SmallNumber {
    var i: usize = 0;
    const negative = text[0] == '-';
    if (negative) i = 1;
    var value: i64 = 0;
    var digits: usize = 0;
    var places: u8 = 0;
    var after_point = false;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c == '.') {
            after_point = true;
            continue;
        }
        if (c < '0' or c > '9') return null;
        digits += 1;
        if (digits > 18) return null;
        value = value * 10 + (c - '0');
        if (after_point) places += 1;
    }
    return .{ .value = if (negative) -value else value, .places = places };
}

pub fn compareMagnitude(a: Decimal, b: Decimal) std.math.Order {
    // The leading digit's place value decides first, then digit by digit.
    const pa = a.exp + @as(i64, @intCast(a.digitCount()));
    const pb = b.exp + @as(i64, @intCast(b.digitCount()));
    if (pa != pb) return std.math.order(pa, pb);
    const n = @max(a.digitCount(), b.digitCount());
    for (0..n) |i| {
        const x: u8 = if (i < a.digitCount()) a.digit(a.lead + i) else 0;
        const y: u8 = if (i < b.digitCount()) b.digit(b.lead + i) else 0;
        if (x != y) return std.math.order(x, y);
    }
    return .eq;
}

// Orders a count (string length, item count) against a schema number.
pub fn compareCount(count: usize, v: *const Value) Error!std.math.Order {
    if (v.* != .number) return error.BadSchema;
    var buf: [20]u8 = undefined;
    var i: usize = buf.len;
    var c = count;
    while (i > 0) {
        i -= 1;
        buf[i] = '0' + @as(u8, @intCast(c % 10));
        c /= 10;
        if (c == 0) break;
    }
    return compareNumbers(buf[i..], v.number.text);
}

pub noinline fn isMultipleOf(x: Number, m: Number) Error!bool {
    const dx = decimal(x.text);
    const dm = decimal(m.text);
    // multipleOf must be strictly greater than 0.
    if (dm.isZero() or m.text[0] == '-') return error.BadSchema;
    if (dx.isZero()) return true;
    // Below 10^37 the running remainder times 10 still fits in a u128.
    if (dm.digitCount() > 37) return error.Unsupported;
    var modulus: u128 = 0;
    for (dm.lead..dm.end) |index| modulus = modulus * 10 + dm.digit(index);
    // x / m = (dx.digits / dm.digits) * 10^(dx.exp - dm.exp). When the
    // exponent difference is negative the quotient would need dx.digits to be
    // a multiple of 10, which trailing-zero stripping rules out.
    const shift = dx.exp - dm.exp;
    if (shift < 0) return false;
    var r: u128 = 0;
    const ten = reduce(10, modulus);
    for (dx.lead..dx.end) |index| r = addMod(mulMod(r, ten, modulus), reduce(dx.digit(index), modulus), modulus);
    r = mulMod(r, powMod(10, @intCast(shift), modulus), modulus);
    return r == 0;
}

// Compares depth first with an explicit stack of container pairs. Values come
// from JsonParser, so containers nest at most MAX_DEPTH deep. An object may
// repeat a key, and the first value counts, as get reads it: two objects are
// equal when they have the same set of keys and equal first values. Each turn either
// compares one pair or moves on from one, so it takes at most 2n + 1 turns for
// n values in a; budget must be at least that.
// Whether every key of a is in b and every key of b is in a.
noinline fn sameKeys(a: []const Member, b: []const Member) bool {
    return keysIn(a, b) and keysIn(b, a);
}

noinline fn keysIn(a: []const Member, b: []const Member) bool {
    var left = a.len;
    var i: usize = 0;
    while (left != 0) : (left -= 1) {
        if (memberIndex(b, a[i].key) == b.len) return false;
        i += 1;
    }
    return true;
}

pub noinline fn jsonEqual(a: *const Value, b: *const Value, budget: usize) bool {
    const Pair = struct { a: *const Value, b: *const Value, next: usize };
    var stack: [MAX_DEPTH]Pair = undefined;
    var sp: usize = 0;
    var x = a;
    var y = b;
    var pending = true;
    var steps: usize = 0;
    while (steps < budget) : (steps += 1) {
        if (pending) {
            pending = false;
            const len: usize = switch (x.*) {
                .null => if (y.* == .null) continue else return false,
                .boolean => |v| if (y.* == .boolean and y.boolean == v) continue else return false,
                .number => |v| if (y.* == .number and compareNumbers(v.text, y.number.text) == .eq) continue else return false,
                .string => |v| if (y.* == .string and eql(v, y.string)) continue else return false,
                .array => |v| if (y.* == .array and y.array.len == v.len) v.len else return false,
                .object => |v| if (y.* == .object and sameKeys(v, y.object)) v.len else return false,
            };
            if (len == 0) continue;
            if (sp == stack.len) @trap();
            stack[sp] = .{ .a = x, .b = y, .next = 0 };
            sp += 1;
            continue;
        }
        if (sp == 0) return true;
        const top = &stack[sp - 1];
        const i = top.next;
        switch (top.a.*) {
            .array => |items| {
                if (i == items.len) {
                    sp -= 1;
                    continue;
                }
                x = &items[i];
                y = &top.b.array[i];
            },
            .object => |members| {
                if (i == members.len) {
                    sp -= 1;
                    continue;
                }
                x = get(members, members[i].key).?;
                y = get(top.b.object, members[i].key).?;
            },
            else => unreachable,
        }
        top.next = i + 1;
        pending = true;
    }
    @trap();
}

// ---------------------------------------------------------------------------
// Envelope input

pub const Envelope = struct {
    schema: ?*const Value = null,
    instance: ?*const Value = null,
    instance_bytes: []const u8 = "",
    schemas: []const Member = &.{},
};

// Parses the envelope object. Each member value is parsed at depth 0, so
// MAX_DEPTH means the same as it does for a standalone document.
pub noinline fn parseEnvelope(alloc: *Arena, scratch: *Arena, src: []const u8) Error!Envelope {
    var p = JsonParser{ .src = src, .alloc = alloc, .scratch = scratch };
    var env = Envelope{};
    var seen_schemas = false;
    p.skipWs();
    if (p.pos >= src.len or src[p.pos] != '{') return error.InvalidEnvelope;
    p.pos += 1;
    p.skipWs();
    if (p.pos < src.len and src[p.pos] == '}') return error.MissingKey;
    // Each member takes at least one byte.
    var steps: usize = 0;
    while (steps < src.len) : (steps += 1) {
        p.skipWs();
        if (p.pos >= src.len or src[p.pos] != '"') return error.InvalidJson;
        const key = try p.parseString();
        p.skipWs();
        if (p.pos >= src.len or src[p.pos] != ':') return error.InvalidJson;
        p.pos += 1;
        p.skipWs();
        const start = p.pos;
        const value = try createIn(alloc, Value);
        value.* = try p.parseTree();
        if (eql(key, "schema")) {
            if (env.schema != null) return error.InvalidEnvelope;
            env.schema = value;
        } else if (eql(key, "instance")) {
            if (env.instance != null) return error.InvalidEnvelope;
            env.instance = value;
            env.instance_bytes = src[start..p.pos];
        } else if (eql(key, "schemas")) {
            if (seen_schemas or value.* != .object) return error.InvalidEnvelope;
            seen_schemas = true;
            env.schemas = value.object;
        } else return error.InvalidEnvelope;
        p.skipWs();
        if (p.pos >= src.len) return error.InvalidJson;
        if (src[p.pos] == ',') {
            p.pos += 1;
            continue;
        }
        if (src[p.pos] == '}') {
            p.pos += 1;
            p.skipWs();
            if (p.pos != src.len) return error.InvalidJson;
            return env;
        }
        return error.InvalidJson;
    }
    @trap();
}

// ---------------------------------------------------------------------------
// URI references (RFC 3986 section 5)

pub const Uri = struct {
    scheme: ?[]const u8 = null,
    authority: ?[]const u8 = null,
    path: []const u8 = "",
    query: ?[]const u8 = null,
    fragment: ?[]const u8 = null,
};

noinline fn schemeEnd(s: []const u8) usize {
    var i: usize = 1;
    while (i < s.len) : (i += 1) {
        if (!(std.ascii.isAlphanumeric(s[i]) or s[i] == '+' or s[i] == '-' or s[i] == '.')) return i;
    }
    return i;
}

pub fn parseUri(s: []const u8) Uri {
    var u = Uri{};
    var rest = s;
    if (indexOfByte(rest, '#')) |hash| {
        u.fragment = rest[hash + 1 ..];
        rest = rest[0..hash];
    }
    if (indexOfByte(rest, '?')) |q| {
        u.query = rest[q + 1 ..];
        rest = rest[0..q];
    }
    if (rest.len > 0 and std.ascii.isAlphabetic(rest[0])) {
        const i = schemeEnd(rest);
        if (i < rest.len and rest[i] == ':') {
            u.scheme = rest[0..i];
            rest = rest[i + 1 ..];
        }
    }
    if (startsWith(rest, "//")) {
        const end = indexOfBytePos(rest, 2, '/') orelse rest.len;
        u.authority = rest[2..end];
        rest = rest[end..];
    }
    u.path = rest;
    return u;
}

// The output is never longer than the path, and each turn consumes at least
// one byte of it.
pub noinline fn removeDotSegments(alloc: *Arena, path: []const u8) Error![]const u8 {
    const out = try allocIn(alloc, u8, path.len);
    var n: usize = 0;
    var input = path;
    var steps: usize = 0;
    while (steps <= path.len) : (steps += 1) {
        if (input.len == 0) return shrinkIn(alloc, u8, out, n);
        if (startsWith(input, "../")) {
            input = input[3..];
        } else if (startsWith(input, "./")) {
            input = input[2..];
        } else if (startsWith(input, "/./")) {
            input = input[2..];
        } else if (eql(input, "/.")) {
            input = "/";
        } else if (startsWith(input, "/../") or eql(input, "/..")) {
            input = if (input.len == 3) "/" else input[3..];
            n = lastIndexOfByte(out[0..n], '/') orelse 0;
        } else if (eql(input, ".") or eql(input, "..")) {
            input = "";
        } else {
            const start: usize = if (input[0] == '/') 1 else 0;
            const end = indexOfBytePos(input, start, '/') orelse input.len;
            @memcpy(out[n..][0..end], input[0..end]);
            n += end;
            input = input[end..];
        }
    }
    @trap();
}

pub noinline fn resolveUri(alloc: *Arena, base_text: []const u8, ref_text: []const u8) Error![]const u8 {
    const r = parseUri(ref_text);
    const base = parseUri(base_text);
    var t = Uri{};
    if (r.scheme != null) {
        t = r;
        t.path = try removeDotSegments(alloc, r.path);
    } else {
        t.scheme = base.scheme;
        if (r.authority != null) {
            t.authority = r.authority;
            t.path = try removeDotSegments(alloc, r.path);
            t.query = r.query;
        } else {
            t.authority = base.authority;
            if (r.path.len == 0) {
                t.path = base.path;
                t.query = r.query orelse base.query;
            } else {
                if (r.path[0] == '/') {
                    t.path = try removeDotSegments(alloc, r.path);
                } else {
                    const merged = if (base.authority != null and base.path.len == 0)
                        try concatIn(alloc, &.{ "/", r.path })
                    else
                        try concatIn(alloc, &.{ base.path[0 .. if (lastIndexOfByte(base.path, '/')) |slash| slash + 1 else 0], r.path });
                    t.path = try removeDotSegments(alloc, merged);
                }
                t.query = r.query;
            }
        }
        t.fragment = r.fragment;
    }
    const fragment = t.fragment orelse "";
    return concatIn(alloc, &.{
        t.scheme orelse "",
        if (t.scheme != null) ":" else "",
        if (t.authority != null) "//" else "",
        t.authority orelse "",
        t.path,
        if (t.query != null) "?" else "",
        t.query orelse "",
        if (fragment.len > 0) "#" else "",
        fragment,
    });
}

pub fn splitFragment(uri: []const u8) struct { base: []const u8, fragment: []const u8 } {
    if (indexOfByte(uri, '#')) |hash| return .{ .base = uri[0..hash], .fragment = uri[hash + 1 ..] };
    return .{ .base = uri, .fragment = "" };
}

pub fn hexDigit(c: u8) ?u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => null,
    };
}

// An RFC 6901 array index: 0, or digits without a leading zero.
pub fn arrayIndex(token: []const u8) ?usize {
    if (token.len == 0 or (token.len > 1 and token[0] == '0')) return null;
    var value: usize = 0;
    for (token) |c| {
        if (c < '0' or c > '9') return null;
        value = std.math.mul(usize, value, 10) catch return null;
        value = std.math.add(usize, value, c - '0') catch return null;
    }
    return value;
}

pub noinline fn percentDecode(alloc: *Arena, text: []const u8) Error![]const u8 {
    if (indexOfByte(text, '%') == null) return text;
    const out = try allocIn(alloc, u8, text.len);
    var o: usize = 0;
    var i: usize = 0;
    while (o < text.len) : (o += 1) {
        if (i >= text.len) break;
        if (text[i] == '%') {
            if (i + 2 >= text.len) return error.BadSchema;
            const hi = hexDigit(text[i + 1]) orelse return error.BadSchema;
            const lo = hexDigit(text[i + 2]) orelse return error.BadSchema;
            out[o] = hi * 16 + lo;
            i += 3;
        } else {
            out[o] = text[i];
            i += 1;
        }
    }
    return out[0..o];
}

// ---------------------------------------------------------------------------
// Regular expressions: ECMA-262 subset compiled for a Pike VM.

pub const Class = struct {
    negated: bool = false,
    letter: bool = false,
    not_letter: bool = false,
    ranges: []const [2]u21 = &.{},

    pub fn matches(c: Class, cp: u21) bool {
        var hit = rangeIndex(c.ranges, cp) < c.ranges.len;
        if (!hit and c.letter and unicode_letter.isLetter(cp)) hit = true;
        if (!hit and c.not_letter and !unicode_letter.isLetter(cp)) hit = true;
        return hit != c.negated;
    }
};

// The index of the first range holding cp, or ranges.len.
noinline fn rangeIndex(ranges: []const [2]u21, cp: u21) usize {
    var i: usize = 0;
    while (i < ranges.len) : (i += 1) {
        if (cp >= ranges[i][0] and cp <= ranges[i][1]) break;
    }
    return i;
}

pub const Inst = union(enum) {
    char: u21,
    any,
    class: Class,
    split: [2]u32,
    jmp: u32,
    bol,
    eol,
    word_boundary,
    not_word_boundary,
    match,
};

pub const RNode = union(enum) {
    empty,
    char: u21,
    any,
    class: Class,
    bol,
    eol,
    word_boundary,
    not_word_boundary,
    cat: []RNode,
    alt: []RNode,
    rep: struct { child: *RNode, min: u32, max: ?u32 },
};

// anchored: the pattern starts with ^ outside any group, so a match can only
// begin at offset 0.
pub const Regex = struct { insts: []Inst, anchored: bool };

pub const digit_ranges = [_][2]u21{.{ '0', '9' }};
pub const word_ranges = [_][2]u21{ .{ '0', '9' }, .{ 'A', 'Z' }, .{ '_', '_' }, .{ 'a', 'z' } };
pub const space_ranges = [_][2]u21{
    .{ 0x09, 0x0D },     .{ 0x20, 0x20 },     .{ 0xA0, 0xA0 },     .{ 0x1680, 0x1680 },
    .{ 0x2000, 0x200A }, .{ 0x2028, 0x2029 }, .{ 0x202F, 0x202F }, .{ 0x205F, 0x205F },
    .{ 0x3000, 0x3000 }, .{ 0xFEFF, 0xFEFF },
};

// Writes the code points outside sorted, disjoint ranges to out, which has
// room for ranges.len + 1, and returns how many ranges that took.
pub fn complementInto(out: [][2]u21, ranges: []const [2]u21) usize {
    var n: usize = 0;
    var next: u21 = 0;
    for (ranges) |r| {
        if (r[0] > next) {
            out[n] = .{ next, r[0] - 1 };
            n += 1;
        }
        next = r[1] + 1;
    }
    if (next <= 0x10FFFF) {
        out[n] = .{ next, 0x10FFFF };
        n += 1;
    }
    return n;
}

pub fn complement(alloc: *Arena, ranges: []const [2]u21) Error![]const [2]u21 {
    const out = try allocIn(alloc, [2]u21, ranges.len + 1);
    return out[0..complementInto(out, ranges)];
}

pub fn isWordChar(cp: u21) bool {
    return (cp >= '0' and cp <= '9') or (cp >= 'A' and cp <= 'Z') or (cp >= 'a' and cp <= 'z') or cp == '_';
}

// Parses with one loop and an explicit group stack. Nodes wait on pending
// until their group closes: each open group's finished branches, then its
// current branch's items. A pending node took at least one pattern character,
// apart from the last branch of the whole pattern.
pub const RegexParser = struct {
    pat: []const u21,
    pos: usize = 0,
    alloc: *Arena,
    pending: []RNode = &.{},
    top: usize = 0,

    const Group = struct { branches: usize, items: usize };

    pub fn peek(p: *RegexParser) ?u21 {
        return if (p.pos < p.pat.len) p.pat[p.pos] else null;
    }

    pub fn eat(p: *RegexParser, c: u21) bool {
        if (p.peek() == c) {
            p.pos += 1;
            return true;
        }
        return false;
    }

    fn pushNode(p: *RegexParser, node: RNode) Error!void {
        if (p.top == p.pending.len) return error.Unsupported;
        p.pending[p.top] = node;
        p.top += 1;
    }

    // Replaces the nodes from base up with one: empty, the only node, or a
    // cat or alt of them all.
    fn collapse(p: *RegexParser, base: usize, comptime kind: enum { cat, alt }) Error!RNode {
        const nodes = p.pending[base..p.top];
        p.top = base;
        if (nodes.len == 0) return .empty;
        if (nodes.len == 1) return nodes[0];
        const items = try dupeIn(p.alloc, RNode, nodes);
        return if (kind == .cat) .{ .cat = items } else .{ .alt = items };
    }

    // Parses from pos to the end of the pattern, or to a ')' that closes
    // nothing. Each turn consumes at least one character or returns.
    pub noinline fn parseAlt(p: *RegexParser) Error!RNode {
        p.pending = try allocIn(p.alloc, RNode, p.pat.len - p.pos + 2);
        p.top = 0;
        var groups: [MAX_REGEX_GROUP_DEPTH]Group = undefined;
        groups[0] = .{ .branches = 0, .items = 0 };
        var depth: usize = 1;
        const budget = p.pat.len - p.pos + 2;
        var steps: usize = 0;
        while (steps < budget) : (steps += 1) {
            const g = &groups[depth - 1];
            const c = p.peek() orelse 0;
            const at_end = p.pos == p.pat.len;
            if (at_end or c == '|' or c == ')') {
                try p.pushNode(try p.collapse(g.items, .cat));
                if (!at_end and c == '|') {
                    p.pos += 1;
                    g.items = p.top;
                    continue;
                }
                const alt = try p.collapse(g.branches, .alt);
                if (depth == 1) return alt;
                if (at_end) return error.Unsupported;
                p.pos += 1;
                depth -= 1;
                try p.pushNode(try p.parseRepeat(alt, true));
                continue;
            }
            if (c == '(') {
                p.pos += 1;
                try p.groupPrefix();
                if (depth == MAX_REGEX_GROUP_DEPTH) return error.Unsupported;
                groups[depth] = .{ .branches = p.top, .items = p.top };
                depth += 1;
                continue;
            }
            try p.pushNode(try p.parseRepeat(try p.parseAtom(), false));
        }
        @trap();
    }

    // After '(': accepts (?:...) and named groups (?<name>...).
    fn groupPrefix(p: *RegexParser) Error!void {
        if (!p.eat('?')) return;
        if (p.eat(':')) return;
        if (!p.eat('<')) return error.Unsupported;
        const n = p.peek() orelse return error.Unsupported;
        if (n == '=' or n == '!') return error.Unsupported;
        var i = p.pos;
        while (i < p.pat.len) : (i += 1) {
            if (p.pat[i] == '>') {
                p.pos = i + 1;
                return;
            }
        }
        return error.Unsupported;
    }

    pub fn parseInt(p: *RegexParser) ?u32 {
        const start = p.pos;
        var i = start;
        var value: u32 = 0;
        while (i < p.pat.len) : (i += 1) {
            const c = p.pat[i];
            if (c < '0' or c > '9') break;
            value = std.math.mul(u32, value, 10) catch {
                p.pos = i;
                return null;
            };
            value = std.math.add(u32, value, @intCast(c - '0')) catch {
                p.pos = i;
                return null;
            };
        }
        p.pos = i;
        return if (i == start) null else value;
    }

    // Applies the quantifier after an atom, if there is one. ECMA-262 allows
    // one per atom and none on an assertion, so a quantifier that follows
    // either is left for parseAtom, which rejects it.
    // A group is an atom even when it holds only an assertion, so group says
    // atom came from one.
    pub noinline fn parseRepeat(p: *RegexParser, atom: RNode, group: bool) Error!RNode {
        const c = p.peek() orelse return atom;
        if (c != '*' and c != '+' and c != '?' and c != '{') return atom;
        if (!group) switch (atom) {
            .bol, .eol, .word_boundary, .not_word_boundary => return error.Unsupported,
            else => {},
        };
        p.pos += 1;
        var min: u32 = 0;
        var max: ?u32 = null;
        switch (c) {
            '+' => min = 1,
            '?' => max = 1,
            '{' => {
                min = p.parseInt() orelse return error.Unsupported;
                max = min;
                if (p.eat(',')) max = p.parseInt();
                if (!p.eat('}')) return error.Unsupported;
                if (max) |m| if (m < min) return error.BadSchema;
            },
            else => {},
        }
        // Laziness changes which match is found, not whether one exists.
        _ = p.eat('?');
        const child = try createIn(p.alloc, RNode);
        child.* = atom;
        return .{ .rep = .{ .child = child, .min = min, .max = max } };
    }

    pub fn hexValue(p: *RegexParser, count: usize) Error!u21 {
        var value: u21 = 0;
        for (0..count) |_| {
            const c = p.peek() orelse return error.Unsupported;
            const digit: u21 = switch (c) {
                '0'...'9' => c - '0',
                'a'...'f' => c - 'a' + 10,
                'A'...'F' => c - 'A' + 10,
                else => return error.Unsupported,
            };
            value = value * 16 + digit;
            p.pos += 1;
        }
        return value;
    }

    const Escape = union(enum) { char: u21, class: Class, word_boundary, not_word_boundary };

    pub noinline fn parseEscape(p: *RegexParser, in_class: bool) Error!Escape {
        const c = p.peek() orelse return error.Unsupported;
        p.pos += 1;
        switch (c) {
            'd' => return .{ .class = .{ .ranges = &digit_ranges } },
            'D' => return .{ .class = .{ .ranges = try complement(p.alloc, &digit_ranges) } },
            'w' => return .{ .class = .{ .ranges = &word_ranges } },
            'W' => return .{ .class = .{ .ranges = try complement(p.alloc, &word_ranges) } },
            's' => return .{ .class = .{ .ranges = &space_ranges } },
            'S' => return .{ .class = .{ .ranges = try complement(p.alloc, &space_ranges) } },
            'b' => return if (in_class) .{ .char = 0x08 } else .word_boundary,
            'B' => {
                if (in_class) return error.Unsupported;
                return .not_word_boundary;
            },
            'p', 'P' => {
                if (!p.eat('{')) return error.Unsupported;
                const start = p.pos;
                var i = start;
                while (i < p.pat.len) : (i += 1) {
                    if (p.pat[i] == '}') break;
                }
                p.pos = i;
                const name = p.pat[start..i];
                if (!p.eat('}')) return error.Unsupported;
                const is_letter = (name.len == 1 and name[0] == 'L') or
                    (name.len == 6 and name[0] == 'L' and name[1] == 'e' and name[2] == 't' and name[3] == 't' and name[4] == 'e' and name[5] == 'r');
                if (!is_letter) return error.Unsupported;
                return .{ .class = if (c == 'p') .{ .letter = true } else .{ .not_letter = true } };
            },
            't' => return .{ .char = '\t' },
            'n' => return .{ .char = '\n' },
            'r' => return .{ .char = '\r' },
            'v' => return .{ .char = 0x0B },
            'f' => return .{ .char = 0x0C },
            '0' => {
                if (p.peek()) |n| if (n >= '0' and n <= '9') return error.Unsupported;
                return .{ .char = 0 };
            },
            'x' => return .{ .char = try p.hexValue(2) },
            'u' => {
                if (p.eat('{')) {
                    // Any number of hex digits, leading zeros included, as
                    // long as the value stays a code point.
                    var value: u32 = 0;
                    var digits: usize = 0;
                    const budget = p.pat.len - p.pos + 1;
                    while (digits < budget) : (digits += 1) {
                        if (p.eat('}')) break;
                        value = value * 16 + try p.hexValue(1);
                        if (value > 0x10FFFF) return error.Unsupported;
                    }
                    if (digits == 0 or digits == budget) return error.Unsupported;
                    return .{ .char = @intCast(value) };
                }
                var value = try p.hexValue(4);
                // A lead surrogate pairs only with a four-digit trail escape,
                // not \u{...}.
                if (value >= 0xD800 and value <= 0xDBFF and p.pos + 6 <= p.pat.len and p.pat[p.pos] == '\\' and p.pat[p.pos + 1] == 'u' and p.pat[p.pos + 2] != '{') {
                    const saved = p.pos;
                    p.pos += 2;
                    const low = try p.hexValue(4);
                    if (low >= 0xDC00 and low <= 0xDFFF) {
                        value = 0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00);
                    } else p.pos = saved;
                }
                return .{ .char = value };
            },
            '^', '$', '\\', '.', '*', '+', '?', '(', ')', '[', ']', '{', '}', '|', '/' => return .{ .char = c },
            '-' => {
                if (!in_class) return error.Unsupported;
                return .{ .char = '-' };
            },
            else => return error.Unsupported,
        }
    }

    // Each turn consumes at least one character. A class never has more
    // ranges than its source has characters, plus the ranges of the escapes
    // it contains.
    pub noinline fn parseClass(p: *RegexParser) Error!Class {
        var class = Class{ .negated = p.eat('^') };
        var ranges: []([2]u21) = &.{};
        var n: usize = 0;
        const budget = p.pat.len - p.pos + 1;
        var steps: usize = 0;
        while (steps < budget) : (steps += 1) {
            const c = p.peek() orelse return error.Unsupported;
            if (c == ']') {
                p.pos += 1;
                class.ranges = ranges[0..n];
                return class;
            }
            var lo: u21 = undefined;
            p.pos += 1;
            if (c == '\\') {
                switch (try p.parseEscape(true)) {
                    .char => |ch| lo = ch,
                    .class => |set| {
                        ranges = try p.growRanges(ranges, n, set.ranges.len);
                        @memcpy(ranges[n..][0..set.ranges.len], set.ranges);
                        n += set.ranges.len;
                        if (set.letter) class.letter = true;
                        if (set.not_letter) class.not_letter = true;
                        // A class escape cannot start a range, as in [\d-z].
                        if (p.peek() == '-' and p.pos + 1 < p.pat.len and p.pat[p.pos + 1] != ']') return error.Unsupported;
                        continue;
                    },
                    else => return error.Unsupported,
                }
            } else lo = c;
            var hi = lo;
            if (p.peek() == '-' and p.pos + 1 < p.pat.len and p.pat[p.pos + 1] != ']') {
                p.pos += 1;
                const h = p.peek() orelse return error.Unsupported;
                p.pos += 1;
                hi = h;
                if (h == '\\') {
                    switch (try p.parseEscape(true)) {
                        .char => |ch| hi = ch,
                        else => return error.Unsupported,
                    }
                }
                if (hi < lo) return error.BadSchema;
            }
            ranges = try p.growRanges(ranges, n, 1);
            ranges[n] = .{ lo, hi };
            n += 1;
        }
        @trap();
    }

    // Makes room for extra more ranges after the first n, doubling.
    fn growRanges(p: *RegexParser, ranges: [][2]u21, n: usize, extra: usize) Error![][2]u21 {
        if (n + extra <= ranges.len) return ranges;
        const grown = try allocIn(p.alloc, [2]u21, @max(8, 2 * (n + extra)));
        @memcpy(grown[0..n], ranges[0..n]);
        return grown;
    }

    // One atom other than a group, which parseAlt opens itself.
    pub fn parseAtom(p: *RegexParser) Error!RNode {
        const c = p.peek() orelse return error.Unsupported;
        p.pos += 1;
        switch (c) {
            '[' => return .{ .class = try p.parseClass() },
            '.' => return .any,
            '^' => return .bol,
            '$' => return .eol,
            '\\' => return switch (try p.parseEscape(false)) {
                .char => |ch| .{ .char = ch },
                .class => |set| .{ .class = set },
                .word_boundary => .word_boundary,
                .not_word_boundary => .not_word_boundary,
            },
            '(', '*', '+', '?', '{', '}', ']', ')' => return error.Unsupported,
            else => return .{ .char = c },
        }
    }
};

// Compiles the tree depth first with an explicit stack. Jumps that wait for
// the end of an alt or a bounded repeat are chained through their own target
// fields and patched when it is reached, so compiling allocates nothing and
// the instructions grow in place at the end of the arena.
pub const RegexCompiler = struct {
    insts: []Inst = &.{},
    len: u32 = 0,
    alloc: *Arena,

    pub const Frame = struct { node: *const RNode, step: u32 = 0, aux: u32 = 0, chain: u32 = 0 };

    pub fn emit(c: *RegexCompiler, inst: Inst) Error!u32 {
        if (c.len >= MAX_REGEX_INSTS) return error.Unsupported;
        if (c.len == c.insts.len) return error.OutOfMemory;
        c.insts[c.len] = inst;
        c.len += 1;
        return c.len - 1;
    }

    pub fn here(c: *RegexCompiler) u32 {
        return c.len;
    }

    fn patchJumps(c: *RegexCompiler, chain: u32, count: usize) void {
        var j = chain;
        for (0..count) |_| {
            const next = c.insts[j].jmp;
            c.insts[j].jmp = c.here();
            j = next;
        }
    }

    fn patchExits(c: *RegexCompiler, chain: u32, count: usize) void {
        var j = chain;
        for (0..count) |_| {
            const next = c.insts[j].split[1];
            c.insts[j].split[1] = c.here();
            j = next;
        }
    }

    pub noinline fn compile(c: *RegexCompiler, root: *const RNode, frames: []Frame) Error!void {
        frames[0] = .{ .node = root };
        var sp: usize = 1;
        var steps: u32 = 0;
        while (steps < MAX_REGEX_COMPILE_STEPS) : (steps += 1) {
            if (sp == 0) return;
            const f = &frames[sp - 1];
            var child: ?*const RNode = null;
            switch (f.node.*) {
                .empty => sp -= 1,
                .char => |ch| {
                    _ = try c.emit(.{ .char = ch });
                    sp -= 1;
                },
                .any => {
                    _ = try c.emit(.any);
                    sp -= 1;
                },
                .class => |cl| {
                    _ = try c.emit(.{ .class = cl });
                    sp -= 1;
                },
                .bol => {
                    _ = try c.emit(.bol);
                    sp -= 1;
                },
                .eol => {
                    _ = try c.emit(.eol);
                    sp -= 1;
                },
                .word_boundary => {
                    _ = try c.emit(.word_boundary);
                    sp -= 1;
                },
                .not_word_boundary => {
                    _ = try c.emit(.not_word_boundary);
                    sp -= 1;
                },
                .cat => |items| {
                    if (f.step < items.len) {
                        child = &items[f.step];
                        f.step += 1;
                    } else sp -= 1;
                },
                // split(branch, next split); branch; jmp end, for each branch
                // but the last, which falls through to end.
                .alt => |branches| {
                    const i = f.step;
                    if (i > 0 and i < branches.len) {
                        f.chain = try c.emit(.{ .jmp = f.chain });
                        c.insts[f.aux].split[1] = c.here();
                    }
                    if (i == branches.len) {
                        c.patchJumps(f.chain, branches.len - 1);
                        sp -= 1;
                    } else {
                        if (i + 1 < branches.len) {
                            f.aux = try c.emit(.{ .split = .{ 0, 0 } });
                            c.insts[f.aux].split[0] = c.here();
                        }
                        child = &branches[i];
                        f.step += 1;
                    }
                },
                // min copies of the child, then either max - min optional
                // copies that each may exit to the end, or one loop.
                .rep => |r| {
                    if (f.step < r.min) {
                        child = r.child;
                        f.step += 1;
                    } else if (r.max) |max| {
                        if (f.step - r.min < max - r.min) {
                            const split = try c.emit(.{ .split = .{ 0, 0 } });
                            c.insts[split].split = .{ c.here(), f.chain };
                            f.chain = split;
                            child = r.child;
                            f.step += 1;
                        } else {
                            c.patchExits(f.chain, max - r.min);
                            sp -= 1;
                        }
                    } else if (f.step == r.min) {
                        f.aux = try c.emit(.{ .split = .{ 0, 0 } });
                        c.insts[f.aux].split[0] = c.here();
                        child = r.child;
                        f.step += 1;
                    } else {
                        _ = try c.emit(.{ .jmp = f.aux });
                        c.insts[f.aux].split[1] = c.here();
                        sp -= 1;
                    }
                },
            }
            if (child) |node| {
                if (sp == frames.len) return error.Unsupported;
                frames[sp] = .{ .node = node };
                sp += 1;
            }
        }
        return error.Unsupported;
    }
};

pub noinline fn compileRegex(alloc: *Arena, pattern: []const u8) Error!Regex {
    const cps = try allocIn(alloc, u21, pattern.len);
    // Each code point takes at least one byte.
    var n: usize = 0;
    var i: usize = 0;
    while (n < cps.len) : (n += 1) {
        if (i >= pattern.len) break;
        const d = decodeAt(pattern, i);
        cps[n] = d.cp;
        i += d.len;
    }
    var parser = RegexParser{ .pat = cps[0..n], .alloc = alloc };
    const tree = try parser.parseAlt();
    if (parser.pos != n) return error.Unsupported;
    // Every tree node took a pattern character, apart from empty branches,
    // which each sit beside one, so the tree is at most 2n + 2 nodes deep.
    const frames = try allocIn(alloc, RegexCompiler.Frame, 2 * n + 4);
    // Reserve what is left of the arena, up to the instruction limit, and
    // give back what compiling did not use.
    const base = @intFromPtr(alloc.buffer.ptr);
    const start = std.mem.alignForward(usize, base + alloc.end_index, @alignOf(Inst)) - base;
    const room = if (start < alloc.buffer.len) (alloc.buffer.len - start) / @sizeOf(Inst) else 0;
    var compiler = RegexCompiler{ .alloc = alloc, .insts = try allocIn(alloc, Inst, @min(room, MAX_REGEX_INSTS + 1)) };
    try compiler.compile(&tree, frames);
    _ = try compiler.emit(.match);
    const anchored = switch (tree) {
        .bol => true,
        .cat => |items| items[0] == .bol,
        else => false,
    };
    return .{ .insts = shrinkIn(alloc, Inst, compiler.insts, compiler.len), .anchored = anchored };
}

pub const PikeVm = struct {
    insts: []const Inst,
    text: []const u8,
    marks: []u32,
    stack: []u32,
    gen: u32 = 0,

    pub fn prevCp(vm: *PikeVm, pos: usize) ?u21 {
        if (pos == 0) return null;
        // Back over at most three continuation bytes to the lead byte.
        var start = pos - 1;
        var left: usize = @min(start, 3);
        while (left != 0) : (left -= 1) {
            if ((vm.text[start] & 0xC0) != 0x80) break;
            start -= 1;
        }
        return decodeAt(vm.text, start).cp;
    }

    pub fn atWordBoundary(vm: *PikeVm, pos: usize) bool {
        const before = if (vm.prevCp(pos)) |cp| isWordChar(cp) else false;
        const after = if (pos < vm.text.len) isWordChar(decodeAt(vm.text, pos).cp) else false;
        return before != after;
    }

    // Steps every thread in clist over the code point d at pos into nlist.
    // Returns the index of the thread that reached match, or clist.len.
    noinline fn advance(vm: *PikeVm, clist: []const u32, nlist: []u32, ncount: *usize, d: Decoded, pos: usize) usize {
        var k: usize = 0;
        while (k < clist.len) : (k += 1) {
            const pc = clist[k];
            const hit = switch (vm.insts[pc]) {
                .char => |ch| ch == d.cp,
                .any => d.cp != '\n' and d.cp != '\r' and d.cp != 0x2028 and d.cp != 0x2029,
                .class => |cl| cl.matches(d.cp),
                else => false,
            };
            if (hit and vm.add(nlist, ncount, pc + 1, pos + d.len)) break;
        }
        return k;
    }

    // Follows jumps and zero-width assertions from pc, adding consuming
    // instructions to list. Returns true if the closure reaches match. Each
    // instruction is marked once and pushes at most two more, so the stack
    // pops at most 2n + 1 times.
    pub noinline fn add(vm: *PikeVm, list: []u32, count: *usize, pc0: u32, pos: usize) bool {
        var top: usize = 0;
        vm.stack[top] = pc0;
        top += 1;
        const budget = 2 * vm.insts.len + 1;
        var steps: usize = 0;
        while (steps < budget) : (steps += 1) {
            if (top == 0) return false;
            top -= 1;
            const pc = vm.stack[top];
            if (vm.marks[pc] == vm.gen) continue;
            vm.marks[pc] = vm.gen;
            switch (vm.insts[pc]) {
                .match => return true,
                .jmp => |target| {
                    vm.stack[top] = target;
                    top += 1;
                },
                .split => |targets| {
                    vm.stack[top] = targets[1];
                    vm.stack[top + 1] = targets[0];
                    top += 2;
                },
                .bol => if (pos == 0) {
                    vm.stack[top] = pc + 1;
                    top += 1;
                },
                .eol => if (pos == vm.text.len) {
                    vm.stack[top] = pc + 1;
                    top += 1;
                },
                .word_boundary => if (vm.atWordBoundary(pos)) {
                    vm.stack[top] = pc + 1;
                    top += 1;
                },
                .not_word_boundary => if (!vm.atWordBoundary(pos)) {
                    vm.stack[top] = pc + 1;
                    top += 1;
                },
                else => {
                    list[count.*] = pc;
                    count.* += 1;
                },
            }
        }
        @trap();
    }
};

// Unanchored search: does the pattern match anywhere in text? Each turn steps
// over one code point, at least one byte.
pub noinline fn regexSearch(scratch: *Arena, regex: Regex, text: []const u8) Error!bool {
    const n = regex.insts.len;
    const buffers = try allocIn(scratch, u32, n * 5);
    var vm = PikeVm{
        .insts = regex.insts,
        .text = text,
        .marks = buffers[0..n],
        .stack = buffers[n .. 3 * n],
    };
    @memset(vm.marks, 0);
    var clist = buffers[3 * n .. 4 * n];
    var nlist = buffers[4 * n .. 5 * n];
    var ccount: usize = 0;
    var pos: usize = 0;
    vm.gen = 1;
    var steps: usize = 0;
    while (steps <= text.len) : (steps += 1) {
        if (pos == 0 or !regex.anchored) {
            if (vm.add(clist, &ccount, 0, pos)) return true;
        } else if (ccount == 0) return false;
        if (pos >= text.len) return false;
        const d = decodeAt(text, pos);
        vm.gen += 1;
        var ncount: usize = 0;
        if (vm.advance(clist[0..ccount], nlist, &ncount, d, pos) < ccount) return true;
        std.mem.swap([]u32, &clist, &nlist);
        ccount = ncount;
        pos += d.len;
    }
    @trap();
}

// ---------------------------------------------------------------------------
// Schema index

pub const Vocab = packed struct {
    applicator: bool = true,
    validation: bool = true,
    unevaluated: bool = true,
};

// Every keyword the evaluator reads, looked up once per schema object when
// it is indexed rather than by scanning its members on every visit.
pub const Keywords = struct {
    @"$ref": ?*const Value = null,
    @"$dynamicRef": ?*const Value = null,
    allOf: ?*const Value = null,
    anyOf: ?*const Value = null,
    oneOf: ?*const Value = null,
    not: ?*const Value = null,
    @"if": ?*const Value = null,
    then: ?*const Value = null,
    @"else": ?*const Value = null,
    prefixItems: ?*const Value = null,
    items: ?*const Value = null,
    contains: ?*const Value = null,
    minContains: ?*const Value = null,
    maxContains: ?*const Value = null,
    properties: ?*const Value = null,
    patternProperties: ?*const Value = null,
    additionalProperties: ?*const Value = null,
    dependentSchemas: ?*const Value = null,
    propertyNames: ?*const Value = null,
    unevaluatedItems: ?*const Value = null,
    unevaluatedProperties: ?*const Value = null,
    type: ?*const Value = null,
    @"const": ?*const Value = null,
    @"enum": ?*const Value = null,
    multipleOf: ?*const Value = null,
    maximum: ?*const Value = null,
    exclusiveMaximum: ?*const Value = null,
    minimum: ?*const Value = null,
    exclusiveMinimum: ?*const Value = null,
    maxLength: ?*const Value = null,
    minLength: ?*const Value = null,
    pattern: ?*const Value = null,
    maxItems: ?*const Value = null,
    minItems: ?*const Value = null,
    uniqueItems: ?*const Value = null,
    maxProperties: ?*const Value = null,
    minProperties: ?*const Value = null,
    required: ?*const Value = null,
    dependentRequired: ?*const Value = null,

    const fields = std.meta.fields(Keywords);

    // Sets the field named key, if there is one. Unrolled: each name costs a
    // length test, and a comparison only when the lengths agree.
    // A repeated keyword keeps its first value, as get does.
    fn set(kw: *Keywords, key: []const u8, value: *const Value) void {
        inline for (fields) |field| {
            if (key.len == field.name.len and eql(key, field.name)) {
                if (@field(kw, field.name) == null) @field(kw, field.name) = value;
                return;
            }
        }
    }

    // Whether any keyword that evaluates a subschema is present.
    pub fn hasSubschemas(kw: *const Keywords) bool {
        inline for (.{ "$ref", "$dynamicRef", "allOf", "anyOf", "oneOf", "not", "if", "prefixItems", "items", "contains", "properties", "patternProperties", "additionalProperties", "dependentSchemas", "propertyNames", "unevaluatedItems", "unevaluatedProperties" }) |name| {
            if (@field(kw, name) != null) return true;
        }
        return false;
    }

    pub noinline fn of(alloc: *Arena, obj: []const Member) Error!*const Keywords {
        const kw = try createIn(alloc, Keywords);
        kw.* = .{};
        var left = obj.len;
        var m: usize = 0;
        while (left != 0) : (left -= 1) {
            kw.set(obj[m].key, &obj[m].value);
            m += 1;
        }
        return kw;
    }
};

// leaf: the schema has no keyword that evaluates a subschema, so it is
// evaluated without a frame of its own.
pub const Info = struct { base: []const u8, vocab: Vocab, kw: ?*const Keywords = null, leaf: bool = false };

pub const InfoSlot = struct { key: usize = 0, info: Info = undefined };

// Maps a nonzero address to a nonzero word with open addressing. One
// non-generic table serves every pointer-keyed lookup (schema info, resolved
// $ref targets, compiled regexes); values that are not already pointers are
// stored as pointers into the arena. std.HashMap would instantiate its insert
// and probe code once per key/value type.
pub const PtrTable = struct {
    keys: []usize = &.{},
    vals: []usize = &.{},
    len: usize = 0,

    // The table is never more than half full, so a probe always meets the
    // key or an empty slot within keys.len steps.
    pub fn slot(t: *const PtrTable, key: usize) usize {
        const mask = t.keys.len - 1;
        var i = ((key >> 2) *% 0x9E3779B1) & mask;
        for (0..t.keys.len) |_| {
            if (t.keys[i] == 0 or t.keys[i] == key) return i;
            i = (i + 1) & mask;
        }
        @trap();
    }

    pub fn get(t: *const PtrTable, key: usize) ?usize {
        if (t.keys.len == 0) return null;
        const i = t.slot(key);
        return if (t.keys[i] == key) t.vals[i] else null;
    }

    pub noinline fn put(t: *PtrTable, alloc: *Arena, key: usize, val: usize) Error!void {
        if (t.len * 2 >= t.keys.len) {
            const old_keys = t.keys;
            const old_vals = t.vals;
            const cap = @max(64, old_keys.len * 2);
            t.keys = try allocIn(alloc, usize, cap);
            t.vals = try allocIn(alloc, usize, cap);
            @memset(t.keys, 0);
            var j: usize = 0;
            while (j < old_keys.len) : (j += 1) {
                const k = old_keys[j];
                const v = old_vals[j];
                if (k != 0) {
                    const i = t.slot(k);
                    t.keys[i] = k;
                    t.vals[i] = v;
                }
            }
        }
        const i = t.slot(key);
        if (t.keys[i] == 0) t.len += 1;
        t.keys[i] = key;
        t.vals[i] = val;
    }
};

// A string-keyed list searched linearly. Schema resources and anchors number
// in the tens, and the URIs are resolved once per $ref and then cached.
pub const StrList = struct {
    items: []Entry = &.{},
    len: usize = 0,

    const Entry = struct { key: []const u8, val: *const Value };

    pub noinline fn get(l: *const StrList, key: []const u8) ?*const Value {
        const i = l.find(key) orelse return null;
        return l.items[i].val;
    }

    fn find(l: *const StrList, key: []const u8) ?usize {
        const i = entryIndex(l.items[0..l.len], key);
        return if (i < l.len) i else null;
    }

    noinline fn entryIndex(entries: []const Entry, key: []const u8) usize {
        var i: usize = 0;
        while (i < entries.len) : (i += 1) {
            if (eql(entries[i].key, key)) break;
        }
        return i;
    }

    // Later definitions replace earlier ones, as HashMap.put did.
    pub noinline fn put(l: *StrList, alloc: *Arena, key: []const u8, val: *const Value) Error!void {
        if (l.find(key)) |i| {
            l.items[i].val = val;
            return;
        }
        if (l.len == l.items.len) {
            const grown = try allocIn(alloc, Entry, @max(16, 2 * l.items.len));
            @memcpy(grown[0..l.len], l.items[0..l.len]);
            l.items = grown;
        }
        l.items[l.len] = .{ .key = key, .val = val };
        l.len += 1;
    }
};

// A subschema to index, and how far through its members indexing has got.
pub const IndexFrame = struct {
    node: *const Value,
    base: []const u8,
    vocab: Vocab,
    register: bool,
    member: usize = 0,
    sub: usize = 0,
};

// One subschema being evaluated against one instance. phase says which step
// of the evaluation comes next; called says a subschema it started has not
// yet reported back. The remaining fields are that step's loop counters.
pub const EvalFrame = struct {
    schema: *const Value,
    inst: *const Value,
    ann: ?[]u64,
    kw: *const Keywords,
    vocab: Vocab,
    base: []const u8,
    local: ?[]u64,
    own_bits: bool,
    pushed: bool,
    mark: usize,
    phase: Phase = .ref,
    called: bool = false,
    i: usize = 0,
    j: usize = 0,
    sub: u8 = 0,
    count: usize = 0,
    flag: bool = false,
    branch_mark: usize = 0,
    tmp: []u64 = &.{},
    name: Value = .null,

    pub const Phase = enum(u8) {
        ref,
        dynamic_ref,
        all_of,
        any_of,
        one_of,
        not,
        if_cond,
        if_branch,
        prefix_items,
        items,
        contains,
        members,
        dependent_schemas,
        property_names,
        assertions,
        unevaluated_items,
        unevaluated_properties,
    };
};

const Call = struct { schema: *const Value, inst: *const Value, ann: ?[]u64 };
const Step = union(enum) { call: Call, done: bool };

fn call(schema: *const Value, inst: *const Value, ann: ?[]u64) Step {
    return .{ .call = .{ .schema = schema, .inst = inst, .ann = ann } };
}

const fail: Step = .{ .done = false };

pub const State = struct {
    alloc: *Arena,
    scratch: *Arena,
    infos: PtrTable = .{}, // *const Value -> *Info
    refs: PtrTable = .{}, // $ref string node -> *const Value target
    regexes: PtrTable = .{}, // pattern address -> pattern and its Regex
    resources: StrList = .{},
    anchors: StrList = .{},
    dynamic_anchors: StrList = .{},
    // The fixed-size tables below are allocated from alloc on first use. As
    // arrays in State they would make its default value, which every State
    // literal copies from, about 70 KB of the data section.
    info_cache: []InfoSlot = &.{},
    scope: [][]const u8 = &.{},
    scope_len: usize = 0,
    // Subschemas being evaluated. Indexing that starts during evaluation (a
    // $ref into a document not yet loaded) counts its depth on top of this.
    depth: usize = 0,
    frames: []EvalFrame = &.{},
    index_frames: []IndexFrame = &.{},

    // Indexes an envelope's documents and returns its root schema. Supplied
    // documents come first so a document is also found by the $id it
    // declares, not only by its key. A URI an earlier document already
    // claimed through its $id is not loaded again.
    //
    // Every key is registered before any document is indexed, so a $schema
    // may name a meta-schema that comes later in "schemas".
    pub noinline fn loadEnvelope(st: *State, env: Envelope) Error!*const Value {
        const root = env.schema orelse return error.MissingKey;
        const docs = env.schemas;
        var left = docs.len;
        var i: usize = 0;
        while (left != 0) : (left -= 1) {
            if (st.resources.get(docs[i].key) == null) try st.resources.put(st.alloc, docs[i].key, &docs[i].value);
            i += 1;
        }
        left = docs.len;
        i = 0;
        while (left != 0) : (left -= 1) {
            // Skipped when an earlier document's $id claimed this URI.
            if (st.resources.get(docs[i].key) == &docs[i].value) try st.index(&docs[i].value, docs[i].key, .{}, true);
            i += 1;
        }
        try st.resources.put(st.alloc, DEFAULT_BASE, root);
        try st.index(root, DEFAULT_BASE, .{}, true);
        return root;
    }

    pub fn loadDocument(st: *State, uri: []const u8, json: []const u8) Error!*const Value {
        const root = try st.parseDocument(uri, json);
        try st.index(root, uri, .{}, true);
        return root;
    }

    // Parses a document and records it under uri without indexing it.
    fn parseDocument(st: *State, uri: []const u8, json: []const u8) Error!*const Value {
        const root = try createIn(st.alloc, Value);
        root.* = try JsonParser.parseDocument(st.alloc, st.scratch, json);
        try st.resources.put(st.alloc, uri, root);
        return root;
    }

    // Finds the schema resource for an absolute URI without a fragment,
    // parsing a built-in document the first time it is needed.
    pub noinline fn resource(st: *State, uri: []const u8) Error!?*const Value {
        if (st.resources.get(uri)) |root| return root;
        const e = embeddedFor(uri) orelse return null;
        _ = try st.loadDocument(e.uri, e.json);
        return st.resources.get(uri);
    }

    pub const Loaded = struct { root: *const Value, uri: []const u8 };

    // The vocabularies a meta-schema enables. A built-in meta-schema seen for
    // the first time is parsed here and returned in loaded, for the caller to
    // index.
    pub noinline fn vocabFor(st: *State, meta_uri: []const u8, loaded: *?Loaded) Error!Vocab {
        if (eql(meta_uri, DIALECT_2020_12)) return .{};
        const meta = st.resources.get(meta_uri) orelse blk: {
            const e = embeddedFor(meta_uri) orelse return error.Unsupported;
            const root = try st.parseDocument(e.uri, e.json);
            loaded.* = .{ .root = root, .uri = e.uri };
            break :blk root;
        };
        if (meta.* != .object) return error.BadSchema;
        const vocabulary = get(meta.object, "$vocabulary") orelse return .{};
        if (vocabulary.* != .object) return error.BadSchema;
        var vocab = Vocab{ .applicator = false, .validation = false, .unevaluated = false };
        const prefix = "https://json-schema.org/draft/2020-12/vocab/";
        var m: usize = 0;
        while (m < vocabulary.object.len) : (m += 1) {
            const member = vocabulary.object[m];
            const required = member.value == .boolean and member.value.boolean;
            const name = if (startsWith(member.key, prefix)) member.key[prefix.len..] else "";
            if (eql(name, "applicator")) {
                vocab.applicator = true;
            } else if (eql(name, "validation")) {
                vocab.validation = true;
            } else if (eql(name, "unevaluated")) {
                vocab.unevaluated = true;
            } else if (eql(name, "core") or eql(name, "meta-data") or
                eql(name, "format-annotation") or eql(name, "content"))
            {} else if (required) return error.Unsupported;
        }
        return vocab;
    }

    // Records the base URI and vocabularies of every subschema, and registers
    // $id, $anchor and $dynamicAnchor. Only keywords whose values are schemas
    // are followed, so an "$id" inside enum or an unknown keyword is ignored.
    //
    // Walks depth first with a stack of the objects whose members are being
    // followed. A built-in meta-schema loaded on the way is indexed next, as
    // a child of the schema that named it. Each turn enters one node or
    // finishes with one, so the step budget is never the limit.
    pub noinline fn index(st: *State, root: *const Value, root_base: []const u8, root_vocab: Vocab, register: bool) Error!void {
        if (st.index_frames.len == 0) st.index_frames = try allocIn(st.alloc, IndexFrame, MAX_DEPTH);
        const frames = st.index_frames;
        var sp: usize = 0;
        var next: ?IndexFrame = .{ .node = root, .base = root_base, .vocab = root_vocab, .register = register };
        var steps: u32 = 0;
        while (steps < std.math.maxInt(u32)) : (steps += 1) {
            const node = next orelse blk: {
                if (sp == 0) return;
                break :blk nextChild(&frames[sp - 1]) orelse {
                    sp -= 1;
                    continue;
                };
            };
            next = null;
            // The node's own depth, as the recursive walk counted it.
            if (st.depth + sp + 1 > MAX_DEPTH) return error.TooDeep;
            var loaded: ?Loaded = null;
            if (try st.indexNode(node, &loaded)) |frame| {
                frames[sp] = frame;
                sp += 1;
            }
            if (loaded) |meta| next = .{ .node = meta.root, .base = meta.uri, .vocab = .{}, .register = true };
        }
        @trap();
    }

    // The next subschema among a frame's members, in member order.
    noinline fn nextChild(f: *IndexFrame) ?IndexFrame {
        const obj = f.node.object;
        var m = f.member;
        var s = f.sub;
        while (m < obj.len) : (m += 1) {
            const k = obj[m].key;
            const v = &obj[m].value;
            var child: ?*const Value = null;
            if (isOneOf(k, &.{ "additionalProperties", "propertyNames", "unevaluatedItems", "unevaluatedProperties", "items", "contains", "not", "if", "then", "else" })) {
                if (s == 0) child = v;
            } else if (isOneOf(k, &.{ "properties", "patternProperties", "$defs", "dependentSchemas" })) {
                if (v.* == .object and s < v.object.len) child = &v.object[s].value;
            } else if (isOneOf(k, &.{ "prefixItems", "allOf", "anyOf", "oneOf" })) {
                if (v.* == .array and s < v.array.len) child = &v.array[s];
            }
            if (child) |c| {
                f.member = m;
                f.sub = s + 1;
                return .{ .node = c, .base = f.base, .vocab = f.vocab, .register = f.register };
            }
            s = 0;
        }
        f.member = m;
        return null;
    }

    // Indexes one node. Returns a frame when it is an object whose members
    // may hold subschemas.
    noinline fn indexNode(st: *State, in: IndexFrame, loaded: *?Loaded) Error!?IndexFrame {
        const node = in.node;
        var base = in.base;
        var vocab = in.vocab;
        switch (node.*) {
            .boolean => {
                try st.putInfo(node, .{ .base = base, .vocab = vocab });
                return null;
            },
            .object => {},
            else => return null,
        }
        const obj = node.object;
        if (get(obj, "$id")) |id| {
            if (id.* == .string) {
                base = splitFragment(try resolveUri(st.alloc, base, id.string)).base;
                if (in.register) try st.resources.put(st.alloc, base, node);
            }
        }
        if (get(obj, "$schema")) |dialect| {
            if (dialect.* == .string) vocab = try st.vocabFor(splitFragment(try resolveUri(st.alloc, base, dialect.string)).base, loaded);
        }
        if (in.register) {
            if (get(obj, "$anchor")) |anchor| {
                if (anchor.* == .string) try st.anchors.put(st.alloc, try concatIn(st.alloc, &.{ base, "#", anchor.string }), node);
            }
            if (get(obj, "$dynamicAnchor")) |anchor| {
                if (anchor.* == .string) {
                    const key = try concatIn(st.alloc, &.{ base, "#", anchor.string });
                    try st.anchors.put(st.alloc, key, node);
                    try st.dynamic_anchors.put(st.alloc, key, node);
                }
            }
        }
        const kw = try Keywords.of(st.alloc, obj);
        try st.putInfo(node, .{ .base = base, .vocab = vocab, .kw = kw, .leaf = !kw.hasSubschemas() });
        return .{ .node = node, .base = base, .vocab = vocab, .register = in.register };
    }

    pub fn putInfo(st: *State, node: *const Value, info: Info) Error!void {
        const slot = try createIn(st.alloc, Info);
        slot.* = info;
        try st.infos.put(st.alloc, @intFromPtr(node), @intFromPtr(slot));
        // A node indexed again (an unknown keyword's subschema first reached
        // by pointer, then as part of a resource) must not keep its old info.
        if (st.info_cache.len != 0) {
            const cached = &st.info_cache[(@intFromPtr(node) >> 3) % st.info_cache.len];
            if (cached.key == @intFromPtr(node)) cached.* = .{};
        }
    }

    pub fn findInfo(st: *const State, key: usize) ?*const Info {
        return @ptrFromInt(st.infos.get(key) orelse return null);
    }

    pub fn infoOf(st: *State, node: *const Value) Error!Info {
        // A few schemas ($defs entries, items) are visited once per instance
        // node, so a small direct-mapped cache saves most hash lookups.
        if (st.info_cache.len == 0) {
            st.info_cache = try allocIn(st.alloc, InfoSlot, 256);
            @memset(st.info_cache, .{});
        }
        const key = @intFromPtr(node);
        const slot = &st.info_cache[(key >> 3) % st.info_cache.len];
        if (slot.key == key) return slot.info;
        const info = (st.findInfo(key) orelse return error.BadSchema).*;
        slot.* = .{ .key = key, .info = info };
        return info;
    }

    // Each turn consumes at least the '/' that starts a token.
    pub noinline fn resolvePointer(st: *State, root: *const Value, pointer: []const u8) Error!*const Value {
        var node = root;
        var info = try st.infoOf(root);
        var rest = pointer;
        var steps: usize = 0;
        while (steps < pointer.len) : (steps += 1) {
            if (rest.len == 0) break;
            if (rest[0] != '/') return error.BadSchema;
            rest = rest[1..];
            const end = indexOfByte(rest, '/') orelse rest.len;
            const raw = rest[0..end];
            rest = rest[end..];
            const token = try allocIn(st.alloc, u8, raw.len);
            const n = unescapePointerToken(raw, token);
            switch (node.*) {
                .object => |obj| node = get(obj, token[0..n]) orelse return error.BadSchema,
                .array => |arr| {
                    const at = arrayIndex(token[0..n]) orelse return error.BadSchema;
                    if (at >= arr.len) return error.BadSchema;
                    node = &arr[at];
                },
                else => return error.BadSchema,
            }
            if (st.findInfo(@intFromPtr(node))) |found| info = found.*;
        }
        if (st.findInfo(@intFromPtr(node)) == null) try st.index(node, info.base, info.vocab, false);
        return node;
    }

    pub noinline fn resolveRef(st: *State, ref_node: *const Value, base: []const u8) Error!*const Value {
        if (st.refs.get(@intFromPtr(ref_node))) |cached| return @ptrFromInt(cached);
        if (ref_node.* != .string) return error.BadSchema;
        const uri = try resolveUri(st.alloc, base, ref_node.string);
        const parts = splitFragment(uri);
        const fragment = try percentDecode(st.alloc, parts.fragment);
        const root = (try st.resource(parts.base)) orelse return error.BadSchema;
        const target = if (fragment.len == 0)
            root
        else if (fragment[0] == '/')
            try st.resolvePointer(root, fragment)
        else
            st.anchors.get(try concatIn(st.alloc, &.{ parts.base, "#", fragment })) orelse return error.BadSchema;
        try st.refs.put(st.alloc, @intFromPtr(ref_node), @intFromPtr(target));
        return target;
    }

    pub noinline fn resolveDynamicRef(st: *State, ref_node: *const Value, base: []const u8) Error!*const Value {
        const initial = try st.resolveRef(ref_node, base);
        // This runs on every visit, so its strings are only borrowed.
        const mark = st.scratch.end_index;
        defer st.scratch.end_index = mark;
        const uri = try resolveUri(st.scratch, base, ref_node.string);
        const parts = splitFragment(uri);
        const fragment = try percentDecode(st.scratch, parts.fragment);
        if (fragment.len == 0 or fragment[0] == '/') return initial;
        // Dynamic resolution applies only when the static target is itself a
        // $dynamicAnchor with this name. Then the outermost resource in the
        // dynamic scope that declares the same dynamic anchor wins.
        const static_key = try concatIn(st.scratch, &.{ parts.base, "#", fragment });
        if (st.dynamic_anchors.get(static_key) == null) return initial;
        var target = initial;
        _ = try st.outermostDynamicScope(fragment, &target);
        return target;
    }

    // Finds the outermost resource in the dynamic scope that declares the
    // dynamic anchor name, sets target to that anchor, and returns its index,
    // or scope_len when there is none.
    noinline fn outermostDynamicScope(st: *State, name: []const u8, target: **const Value) Error!usize {
        const n = st.scope_len;
        var i: usize = 0;
        const mark = st.scratch.end_index;
        defer st.scratch.end_index = mark;
        while (i < n) : (i += 1) {
            st.scratch.end_index = mark;
            const key = try concatIn(st.scratch, &.{ st.scope[i], "#", name });
            if (st.dynamic_anchors.get(key)) |t| {
                target.* = t;
                break;
            }
        }
        return i;
    }

    // Cached by the pattern's address. Each entry keeps its pattern, and is
    // used only when the slice is the same, so two patterns at one address
    // (an empty one, say) each get their own regex.
    pub noinline fn regexFor(st: *State, pattern: []const u8) Error!Regex {
        const Cached = struct { pattern: []const u8, regex: Regex };
        const key = @intFromPtr(pattern.ptr);
        if (key == 0) return compileRegex(st.alloc, pattern);
        if (st.regexes.get(key)) |r| {
            const cached: *const Cached = @ptrFromInt(r);
            if (cached.pattern.len == pattern.len) return cached.regex;
        }
        const r = try createIn(st.alloc, Cached);
        r.* = .{ .pattern = pattern, .regex = try compileRegex(st.alloc, pattern) };
        try st.regexes.put(st.alloc, key, @intFromPtr(r));
        return r.regex;
    }

    pub noinline fn matches(st: *State, pattern: []const u8, text: []const u8) Error!bool {
        const regex = try st.regexFor(pattern);
        const mark = st.scratch.end_index;
        defer st.scratch.end_index = mark;
        return regexSearch(st.scratch, regex, text);
    }

    // -----------------------------------------------------------------------
    // Evaluation
    //
    // ann, when present, collects which object members or array items this
    // schema evaluated successfully, for unevaluatedProperties and
    // unevaluatedItems in an enclosing schema. A schema writes into ann only
    // on success paths that its caller keeps; callers isolate branches that
    // may fail without failing the whole schema (anyOf, oneOf, if, not).
    //
    // Subschemas are evaluated with an explicit stack of frames. A frame's
    // step runs until it needs a subschema's result, then returns a call; the
    // loop in validate pushes the subschema's frame, or answers at once for a
    // boolean schema, and steps the caller again with the result.

    pub fn newBits(st: *State, len: usize) Error![]u64 {
        const bits = try allocIn(st.scratch, u64, (len + 63) / 64);
        @memset(bits, 0);
        return bits;
    }

    pub noinline fn validate(st: *State, schema: *const Value, inst: *const Value, ann: ?[]u64) Error!bool {
        if (st.frames.len == 0) {
            st.frames = try allocIn(st.alloc, EvalFrame, MAX_DEPTH);
            st.scope = try allocIn(st.alloc, []const u8, MAX_DEPTH);
        }
        const bottom = st.depth;
        const scope_len = st.scope_len;
        const mark = st.scratch.end_index;
        errdefer {
            st.depth = bottom;
            st.scope_len = scope_len;
            st.scratch.end_index = mark;
        }
        if (try st.enter(schema, inst, ann)) |result| return result;
        var r = false;
        var steps: u32 = 0;
        while (steps < MAX_VALIDATE_STEPS) : (steps += 1) {
            switch (try st.step(&st.frames[st.depth - 1], r)) {
                .call => |c| {
                    if (try st.enter(c.schema, c.inst, c.ann)) |result| r = result;
                },
                .done => |result| {
                    st.leave();
                    r = result;
                    if (st.depth == bottom) return result;
                },
            }
        }
        return error.TooDeep;
    }

    // Starts evaluating a subschema. Returns its result at once for a
    // boolean schema, or null after pushing its frame.
    inline fn enter(st: *State, schema: *const Value, inst: *const Value, ann: ?[]u64) Error!?bool {
        switch (schema.*) {
            .boolean => |b| return b,
            .object => {},
            else => return error.BadSchema,
        }
        if (st.depth >= MAX_DEPTH) return error.TooDeep;

        const info = try st.infoOf(schema);
        // A leaf has only assertions. Its scope entry could not matter, as
        // nothing in it resolves a reference, and the scope is never fuller
        // than the frames.
        if (info.leaf) return if (info.vocab.validation) try st.assertions(info.kw.?, inst) else true;
        const pushed = st.scope_len == 0 or !sameText(st.scope[st.scope_len - 1], info.base);
        if (pushed) {
            if (st.scope_len >= MAX_DEPTH) return error.TooDeep;
            st.scope[st.scope_len] = info.base;
            st.scope_len += 1;
        }
        errdefer if (pushed) {
            st.scope_len -= 1;
        };

        const kw = info.kw orelse return error.BadSchema;
        const vocab = info.vocab;
        const uneval_props = vocab.unevaluated and inst.* == .object and kw.@"unevaluatedProperties" != null;
        const uneval_items = vocab.unevaluated and inst.* == .array and kw.@"unevaluatedItems" != null;
        const mark = st.scratch.end_index;
        const len: usize = switch (inst.*) {
            .object => |o| o.len,
            .array => |a| a.len,
            else => 0,
        };
        const own_bits = uneval_props or uneval_items;
        const local: ?[]u64 = if (own_bits) try st.newBits(len) else if (inst.* == .object or inst.* == .array) ann else null;
        st.frames[st.depth] = .{
            .schema = schema,
            .inst = inst,
            .ann = ann,
            .kw = kw,
            .vocab = vocab,
            .base = info.base,
            .local = local,
            .own_bits = own_bits,
            .pushed = pushed,
            .mark = mark,
        };
        st.depth += 1;
        return null;
    }

    fn leave(st: *State) void {
        const f = &st.frames[st.depth - 1];
        st.scratch.end_index = f.mark;
        if (f.pushed) st.scope_len -= 1;
        st.depth -= 1;
    }

    // The result of a boolean or leaf subschema, which needs no frame, or
    // null for one that does. Phases that loop over items or members use it
    // to evaluate such subschemas in place instead of returning a call.
    noinline fn quick(st: *State, schema: *const Value, inst: *const Value) Error!?bool {
        switch (schema.*) {
            .boolean => |b| return b,
            .object => {},
            else => return error.BadSchema,
        }
        if (st.depth >= MAX_DEPTH) return error.TooDeep;
        const info = try st.infoOf(schema);
        if (!info.leaf) return null;
        return if (info.vocab.validation) try st.assertions(info.kw.?, inst) else true;
    }

    // Run helpers evaluate sub in place over a list from index from on, for
    // as long as it is a boolean or leaf schema, which needs no frame. They
    // return the index of the first item that needs a frame (as sub is the
    // same for every item, that is from or none), the list length when all
    // are done, or RUN_FAILED. Each is its own function so that its loop
    // counter keeps its own local.
    const RUN_FAILED = std.math.maxInt(usize);

    // Every item must pass; passes set bits. With skip_set, items whose bit
    // is already set are skipped (unevaluatedItems).
    noinline fn runItems(st: *State, sub: *const Value, items: []const Value, from: usize, bits: ?[]u64, skip_set: bool) Error!usize {
        var k = from;
        while (k < items.len) : (k += 1) {
            if (skip_set and bitSet(bits.?, k)) continue;
            const ok = (try st.quick(sub, &items[k])) orelse break;
            if (!ok) return RUN_FAILED;
            if (bits) |b| setBit(b, k);
        }
        return k;
    }

    // As runItems, over member values (unevaluatedProperties).
    noinline fn runMemberValues(st: *State, sub: *const Value, members: []const Member, from: usize, bits: []u64) Error!usize {
        var k = from;
        while (k < members.len) : (k += 1) {
            if (bitSet(bits, k)) continue;
            const ok = (try st.quick(sub, &members[k].value)) orelse break;
            if (!ok) return RUN_FAILED;
            setBit(bits, k);
        }
        return k;
    }

    // Every member name must pass (propertyNames).
    noinline fn runNames(st: *State, sub: *const Value, members: []const Member, from: usize) Error!usize {
        var k = from;
        while (k < members.len) : (k += 1) {
            const name = Value{ .string = members[k].key };
            const ok = (try st.quick(sub, &name)) orelse break;
            if (!ok) return RUN_FAILED;
        }
        return k;
    }

    // Counts the items that pass (contains); never fails.
    noinline fn runContains(st: *State, sub: *const Value, items: []const Value, from: usize, bits: ?[]u64, count: *usize) Error!usize {
        var k = from;
        while (k < items.len) : (k += 1) {
            const ok = (try st.quick(sub, &items[k])) orelse break;
            if (ok) {
                count.* += 1;
                if (bits) |b| setBit(b, k);
            }
        }
        return k;
    }

    // The patternProperties entries from from on whose pattern matches key,
    // evaluated against value; matched is set when any pattern matches.
    noinline fn runPatterns(st: *State, entries: []const Member, from: usize, key: []const u8, value: *const Value, matched: *bool) Error!usize {
        var j = from;
        while (j < entries.len) : (j += 1) {
            if (!try st.matches(entries[j].key, key)) continue;
            matched.* = true;
            const ok = (try st.quick(&entries[j].value, value)) orelse break;
            if (!ok) return RUN_FAILED;
        }
        return j;
    }

    // Runs a subschema whose failure does not fail the parent, into scratch
    // bits that endBranch keeps only when it passes.
    fn beginBranch(st: *State, f: *EvalFrame, sub: *const Value) Error!Step {
        if (f.local) |bits| {
            f.branch_mark = st.scratch.end_index;
            f.tmp = try st.newBits(bits.len * 64);
            return call(sub, f.inst, f.tmp);
        }
        return call(sub, f.inst, null);
    }

    fn endBranch(st: *State, f: *EvalFrame, passed: bool) bool {
        if (f.local) |bits| {
            if (passed) orBits(bits, f.tmp);
            st.scratch.end_index = f.branch_mark;
        }
        return passed;
    }

    // Each phase either returns a call, with called set, or finishes and
    // moves on to the next, so phases run in order without looping back.
    // r is the result of the call the current phase made.
    noinline fn step(st: *State, f: *EvalFrame, r: bool) Error!Step {
        const kw = f.kw;
        const inst = f.inst;

        if (f.phase == .ref) {
            if (f.called) {
                if (!r) return fail;
                f.called = false;
            } else if (kw.@"$ref") |ref| {
                f.called = true;
                return call(try st.resolveRef(ref, f.base), inst, f.local);
            }
            f.phase = .dynamic_ref;
        }
        if (f.phase == .dynamic_ref) {
            if (f.called) {
                if (!r) return fail;
                f.called = false;
            } else if (kw.@"$dynamicRef") |ref| {
                f.called = true;
                return call(try st.resolveDynamicRef(ref, f.base), inst, f.local);
            }
            f.phase = if (f.vocab.applicator) .all_of else .assertions;
        }

        if (f.phase == .all_of) {
            if (kw.@"allOf") |list| {
                if (list.* != .array) return error.BadSchema;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    f.i += 1;
                }
                if (f.i < list.array.len) {
                    f.called = true;
                    return call(&list.array[f.i], inst, f.local);
                }
            }
            f.i = 0;
            f.phase = .any_of;
        }
        if (f.phase == .any_of) {
            if (kw.@"anyOf") |list| {
                if (list.* != .array) return error.BadSchema;
                if (f.called) {
                    f.called = false;
                    if (st.endBranch(f, r)) {
                        f.flag = true;
                        // Without annotations to collect, one pass is enough.
                        if (f.local == null) f.i = list.array.len;
                    }
                    f.i += 1;
                }
                if (f.i < list.array.len) {
                    f.called = true;
                    return st.beginBranch(f, &list.array[f.i]);
                }
                if (!f.flag) return fail;
            }
            f.i = 0;
            f.flag = false;
            f.phase = .one_of;
        }
        if (f.phase == .one_of) {
            if (kw.@"oneOf") |list| {
                if (list.* != .array) return error.BadSchema;
                if (f.called) {
                    f.called = false;
                    if (st.endBranch(f, r)) f.count += 1;
                    f.i += 1;
                }
                if (f.i < list.array.len) {
                    f.called = true;
                    return st.beginBranch(f, &list.array[f.i]);
                }
                if (f.count != 1) return fail;
            }
            f.i = 0;
            f.count = 0;
            f.phase = .not;
        }
        if (f.phase == .not) {
            if (f.called) {
                if (r) return fail;
                f.called = false;
            } else if (kw.not) |sub| {
                f.called = true;
                return call(sub, inst, null);
            }
            f.phase = .if_cond;
        }
        if (f.phase == .if_cond) {
            if (f.called) {
                f.called = false;
                f.flag = st.endBranch(f, r);
            } else if (kw.@"if") |cond| {
                f.called = true;
                return st.beginBranch(f, cond);
            }
            f.phase = .if_branch;
        }
        if (f.phase == .if_branch) {
            if (f.called) {
                if (!r) return fail;
                f.called = false;
            } else if (kw.@"if" != null) {
                if (if (f.flag) kw.then else kw.@"else") |sub| {
                    f.called = true;
                    return call(sub, inst, f.local);
                }
            }
            f.flag = false;
            f.phase = switch (inst.*) {
                .array => .prefix_items,
                .object => .members,
                else => .assertions,
            };
        }

        if (f.phase == .prefix_items) {
            const items = inst.array;
            if (kw.prefixItems) |list| {
                if (list.* != .array) return error.BadSchema;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    if (f.local) |bits| setBit(bits, f.i);
                    f.i += 1;
                }
                if (f.i < @min(items.len, list.array.len)) {
                    f.called = true;
                    return call(&list.array[f.i], &items[f.i], null);
                }
            }
            f.i = 0;
            f.phase = .items;
        }
        if (f.phase == .items) {
            const items = inst.array;
            if (kw.items) |sub| {
                const prefix_len: usize = if (kw.prefixItems) |list| list.array.len else 0;
                var k = prefix_len + f.i;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    if (f.local) |bits| setBit(bits, k);
                    k += 1;
                }
                k = try st.runItems(sub, items, k, f.local, false);
                if (k == RUN_FAILED) return fail;
                if (k < items.len) {
                    f.i = k - prefix_len;
                    f.called = true;
                    return call(sub, &items[k], null);
                }
            }
            f.i = 0;
            f.phase = .contains;
        }
        if (f.phase == .contains) {
            const items = inst.array;
            if (kw.contains) |sub| {
                var k = f.i;
                if (f.called) {
                    f.called = false;
                    if (r) {
                        f.count += 1;
                        if (f.local) |bits| setBit(bits, k);
                    }
                    k += 1;
                }
                k = try st.runContains(sub, items, k, f.local, &f.count);
                if (k < items.len) {
                    f.i = k;
                    f.called = true;
                    return call(sub, &items[k], null);
                }
                // minContains and maxContains belong to the validation
                // vocabulary; without it contains needs one match.
                var min: ?*const Value = null;
                var max: ?*const Value = null;
                if (f.vocab.validation) {
                    min = kw.minContains;
                    max = kw.maxContains;
                }
                if (min) |m| {
                    if (try compareCount(f.count, m) == .lt) return fail;
                } else if (f.count < 1) return fail;
                if (max) |m| if (try compareCount(f.count, m) == .gt) return fail;
            }
            f.i = 0;
            f.count = 0;
            f.phase = .assertions;
        }

        if (f.phase == .members) {
            if (try st.stepMembers(f, r)) |next| return next;
            f.phase = .dependent_schemas;
        }
        if (f.phase == .dependent_schemas) {
            if (kw.dependentSchemas) |deps| {
                if (deps.* != .object) return error.BadSchema;
                var i = f.i;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    i += 1;
                }
                while (i < deps.object.len) : (i += 1) {
                    if (get(inst.object, deps.object[i].key) != null) {
                        f.i = i;
                        f.called = true;
                        return call(&deps.object[i].value, inst, f.local);
                    }
                }
            }
            f.i = 0;
            f.phase = .property_names;
        }
        if (f.phase == .property_names) {
            if (kw.propertyNames) |sub| {
                const members = inst.object;
                var k = f.i;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    k += 1;
                }
                k = try st.runNames(sub, members, k);
                if (k == RUN_FAILED) return fail;
                if (k < members.len) {
                    f.i = k;
                    f.name = .{ .string = members[k].key };
                    f.called = true;
                    return call(sub, &f.name, null);
                }
            }
            f.i = 0;
            f.phase = .assertions;
        }

        if (f.phase == .assertions) {
            if (f.vocab.validation and !try st.assertions(kw, inst)) return fail;
            f.phase = .unevaluated_items;
        }
        if (f.phase == .unevaluated_items) {
            if (!f.vocab.unevaluated or inst.* != .array) {} else if (kw.unevaluatedItems) |sub| {
                const bits = f.local.?;
                var i = f.i;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    setBit(bits, i);
                    i += 1;
                }
                const items = inst.array;
                i = try st.runItems(sub, items, i, bits, true);
                if (i == RUN_FAILED) return fail;
                if (i < items.len) {
                    f.i = i;
                    f.called = true;
                    return call(sub, &items[i], null);
                }
            }
            f.i = 0;
            f.phase = .unevaluated_properties;
        }
        if (f.phase == .unevaluated_properties) {
            if (!f.vocab.unevaluated or inst.* != .object) {} else if (kw.unevaluatedProperties) |sub| {
                const bits = f.local.?;
                var i = f.i;
                if (f.called) {
                    if (!r) return fail;
                    f.called = false;
                    setBit(bits, i);
                    i += 1;
                }
                const members = inst.object;
                i = try st.runMemberValues(sub, members, i, bits);
                if (i == RUN_FAILED) return fail;
                if (i < members.len) {
                    f.i = i;
                    f.called = true;
                    return call(sub, &members[i].value, null);
                }
            }
        }
        if (f.own_bits) {
            if (f.ann) |out| orBits(out, f.local.?);
        }
        return .{ .done = true };
    }

    // properties, patternProperties and additionalProperties, member by
    // member. f.i is the member and f.sub the keyword it has reached:
    //   0 properties, 1 its call pending, 2 patternProperties from entry
    //   f.j, 3 that entry's call pending, 4 additionalProperties, 5 its call
    //   pending, 6 done with the member.
    // Returns null once every member is done.
    noinline fn stepMembers(st: *State, f: *EvalFrame, r: bool) Error!?Step {
        const kw = f.kw;
        const members = f.inst.object;
        const properties = kw.properties;
        const pattern_properties = kw.patternProperties;
        const additional = kw.additionalProperties;
        if (properties) |p| if (p.* != .object) return error.BadSchema;
        if (pattern_properties) |p| if (p.* != .object) return error.BadSchema;
        if (properties == null and pattern_properties == null and additional == null) return null;

        var i = f.i;
        var j = f.j;
        var sub = f.sub;
        if (f.called) {
            f.called = false;
            if (!r) return fail;
            switch (sub) {
                1 => {
                    sub = 2;
                    j = 0;
                },
                3 => {
                    sub = 2;
                    j += 1;
                },
                5 => {
                    f.flag = true;
                    sub = 6;
                },
                else => unreachable,
            }
        }
        // Boolean and leaf subschemas are evaluated in place; others are
        // returned as calls, and this resumes after them.
        while (i < members.len) : (i += 1) {
            const member = &members[i];
            if (sub == 0) {
                sub = 2;
                j = 0;
                if (properties) |p| {
                    if (get(p.object, member.key)) |schema| {
                        f.flag = true;
                        if (try st.quick(schema, &member.value)) |ok| {
                            if (!ok) return fail;
                        } else {
                            f.i = i;
                            f.sub = 1;
                            f.called = true;
                            return call(schema, &member.value, null);
                        }
                    }
                }
            }
            if (sub == 2) {
                if (pattern_properties) |p| {
                    var matched = false;
                    const at = try st.runPatterns(p.object, j, member.key, &member.value, &matched);
                    if (matched) f.flag = true;
                    if (at == RUN_FAILED) return fail;
                    if (at < p.object.len) {
                        f.i = i;
                        f.j = at;
                        f.sub = 3;
                        f.called = true;
                        return call(&p.object[at].value, &member.value, null);
                    }
                }
                sub = 4;
            }
            if (sub == 4) {
                sub = 6;
                if (!f.flag) {
                    if (additional) |schema| {
                        if (try st.quick(schema, &member.value)) |ok| {
                            if (!ok) return fail;
                            f.flag = true;
                        } else {
                            f.i = i;
                            f.sub = 5;
                            f.called = true;
                            return call(schema, &member.value, null);
                        }
                    }
                }
            }
            if (f.flag) if (f.local) |bits| setBit(bits, i);
            f.flag = false;
            sub = 0;
        }
        f.i = 0;
        f.j = 0;
        f.sub = 0;
        f.flag = false;
        return null;
    }

    pub noinline fn assertions(st: *State, kw: *const Keywords, inst: *const Value) Error!bool {
        if (kw.@"type") |t| {
            switch (t.*) {
                .string => |name| if (!try typeMatches(name, inst)) return false,
                .array => |names| {
                    var any = false;
                    var i: usize = 0;
                    while (i < names.len) : (i += 1) {
                        if (names[i] != .string) return error.BadSchema;
                        if (try typeMatches(names[i].string, inst)) any = true;
                    }
                    if (!any) return false;
                },
                else => return error.BadSchema,
            }
        }
        // Every value lives in the arena, so its size bounds the values
        // jsonEqual can visit.
        const budget = 2 * (st.alloc.end_index / @sizeOf(Value)) + 3;
        if (kw.@"const") |c| {
            if (!jsonEqual(c, inst, budget)) return false;
        }
        if (kw.@"enum") |e| {
            if (e.* != .array) return error.BadSchema;
            if (!inList(e.array, inst, budget)) return false;
        }
        switch (inst.*) {
            .number => |n| {
                if (kw.@"multipleOf") |m| {
                    if (m.* != .number) return error.BadSchema;
                    if (!try isMultipleOf(n, m.number)) return false;
                }
                if (kw.@"maximum") |v| if (try compareTo(n, v) == .gt) return false;
                if (kw.@"exclusiveMaximum") |v| if (try compareTo(n, v) != .lt) return false;
                if (kw.@"minimum") |v| if (try compareTo(n, v) == .lt) return false;
                if (kw.@"exclusiveMinimum") |v| if (try compareTo(n, v) != .gt) return false;
            },
            .string => |s| {
                const needs_length = kw.@"maxLength" != null or kw.@"minLength" != null;
                if (needs_length) {
                    const count = codePointCount(s);
                    if (kw.@"maxLength") |v| if (try compareCount(count, v) == .gt) return false;
                    if (kw.@"minLength") |v| if (try compareCount(count, v) == .lt) return false;
                }
                if (kw.@"pattern") |pattern| {
                    if (pattern.* != .string) return error.BadSchema;
                    if (!try st.matches(pattern.string, s)) return false;
                }
            },
            .array => |items| {
                if (kw.@"maxItems") |v| if (try compareCount(items.len, v) == .gt) return false;
                if (kw.@"minItems") |v| if (try compareCount(items.len, v) == .lt) return false;
                if (kw.@"uniqueItems") |u| {
                    if (u.* != .boolean) return error.BadSchema;
                    if (u.boolean) {
                        var i: usize = 0;
                        while (i < items.len) : (i += 1) {
                            if (inList(items[i + 1 ..], &items[i], budget)) return false;
                        }
                    }
                }
            },
            .object => |members| {
                if (kw.@"maxProperties") |v| if (try compareCount(members.len, v) == .gt) return false;
                if (kw.@"minProperties") |v| if (try compareCount(members.len, v) == .lt) return false;
                if (kw.@"required") |r| {
                    if (r.* != .array) return error.BadSchema;
                    if (!try allPresent(members, r.array)) return false;
                }
                if (kw.@"dependentRequired") |deps| {
                    if (deps.* != .object) return error.BadSchema;
                    var i: usize = 0;
                    while (i < deps.object.len) : (i += 1) {
                        const dep = &deps.object[i];
                        if (get(members, dep.key) == null) continue;
                        if (dep.value != .array) return error.BadSchema;
                        if (!try allPresent(members, dep.value.array)) return false;
                    }
                }
            },
            else => {},
        }
        return true;
    }
};

noinline fn inList(list: []const Value, v: *const Value, budget: usize) bool {
    var left = list.len;
    var i: usize = 0;
    while (left != 0) : (left -= 1) {
        if (jsonEqual(&list[i], v, budget)) return true;
        i += 1;
    }
    return false;
}

// Whether members has every name in names, which must all be strings.
noinline fn allPresent(members: []const Member, names: []const Value) Error!bool {
    var all = true;
    var left = names.len;
    var i: usize = 0;
    while (left != 0) : (left -= 1) {
        if (names[i] != .string) return error.BadSchema;
        if (get(members, names[i].string) == null) {
            all = false;
            break;
        }
        i += 1;
    }
    return all;
}

// Decodes ~0 and ~1 in a JSON Pointer token into out, which is as long as
// raw, and returns the decoded length. n counts output bytes, one per turn.
noinline fn unescapePointerToken(raw: []const u8, out: []u8) usize {
    var i: usize = 0;
    var n: usize = 0;
    while (true) : (n += 1) {
        if (i >= raw.len or n >= out.len) return n;
        if (raw[i] == '~' and i + 1 < raw.len and (raw[i + 1] == '0' or raw[i + 1] == '1')) {
            out[n] = if (raw[i + 1] == '0') '~' else '/';
            i += 2;
        } else {
            out[n] = raw[i];
            i += 1;
        }
    }
}

pub fn sameText(a: []const u8, b: []const u8) bool {
    return (a.ptr == b.ptr and a.len == b.len) or eql(a, b);
}

pub fn isOneOf(key: []const u8, comptime names: []const []const u8) bool {
    inline for (names) |name| {
        if (key.len == name.len and eql(key, name)) return true;
    }
    return false;
}

pub fn compareTo(n: Number, v: *const Value) Error!std.math.Order {
    if (v.* != .number) return error.BadSchema;
    return compareNumbers(n.text, v.number.text);
}

// A name that is not one of the seven types is a broken schema.
pub fn typeMatches(name: []const u8, inst: *const Value) Error!bool {
    if (!isOneOf(name, &.{ "null", "boolean", "object", "array", "number", "integer", "string" })) return error.BadSchema;
    return switch (inst.*) {
        .null => isWord(name, "null"),
        .boolean => isWord(name, "boolean"),
        .string => isWord(name, "string"),
        .array => isWord(name, "array"),
        .object => isWord(name, "object"),
        .number => |n| isWord(name, "number") or (isWord(name, "integer") and isIntegral(n)),
    };
}

pub fn bitSet(bits: []const u64, i: usize) bool {
    return (bits[i / 64] >> @intCast(i % 64)) & 1 != 0;
}

pub fn setBit(bits: []u64, i: usize) void {
    bits[i / 64] |= @as(u64, 1) << @intCast(i % 64);
}

pub fn orBits(dst: []u64, src: []const u64) void {
    for (dst, src) |*d, s| d.* |= s;
}

pub fn testSearch(pattern: []const u8, text: []const u8) !bool {
    var buf: [1 << 20]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const regex = try compileRegex(&fba, pattern);
    return regexSearch(&fba, regex, text);
}

test {
    // Runs the letter table's packed-lookup test with this file's tests.
    _ = unicode_letter;
}

test "embedded meta-schemas are minified and still parse" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for (embedded_schemas) |e| {
        try std.testing.expect(std.mem.indexOfScalar(u8, e.json, '\n') == null);
        _ = try std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), e.json, .{});
    }
}

fn testParse(arena: *std.heap.FixedBufferAllocator, scratch: *std.heap.FixedBufferAllocator, src: []const u8) Error!Value {
    arena.reset();
    scratch.reset();
    defer std.debug.assert(scratch.end_index == 0);
    return JsonParser.parseDocument(arena, scratch, src);
}

test "the parser allocates each container once, at its final size" {
    const arena_buf = try std.testing.allocator.alloc(u8, 4 << 20);
    defer std.testing.allocator.free(arena_buf);
    const scratch_buf = try std.testing.allocator.alloc(u8, 4 << 20);
    defer std.testing.allocator.free(scratch_buf);
    var arena = std.heap.FixedBufferAllocator.init(arena_buf);
    var scratch = std.heap.FixedBufferAllocator.init(scratch_buf);

    // [[0],[0],...] grew the outer list behind every inner one, abandoning
    // its old slices. Now the arena holds exactly the 2n values.
    const n = 10_000;
    var src: std.ArrayListUnmanaged(u8) = .empty;
    defer src.deinit(std.testing.allocator);
    try src.append(std.testing.allocator, '[');
    for (0..n) |i| try src.appendSlice(std.testing.allocator, if (i == 0) "[0]" else ",[0]");
    try src.append(std.testing.allocator, ']');
    const v = try testParse(&arena, &scratch, src.items);
    try std.testing.expectEqual(@as(usize, n), v.array.len);
    try std.testing.expectEqual(2 * n * @sizeOf(Value), arena.end_index);

    // The densest shapes stay inside the documented bound: 6 bytes per input
    // byte on wasm32, which scales with Value and Member on this target.
    const per_byte = @max(@sizeOf(Value) / 2, @sizeOf(Member) / 5);
    const shapes = [_][]const u8{ "0,", "[0],", "{\"\":0},", "\"\\n\"," };
    for (shapes) |unit| {
        src.clearRetainingCapacity();
        try src.append(std.testing.allocator, '[');
        for (0..n) |_| try src.appendSlice(std.testing.allocator, unit);
        src.items[src.items.len - 1] = ']';
        _ = try testParse(&arena, &scratch, src.items);
        try std.testing.expect(arena.end_index <= per_byte * src.items.len);
    }
    src.clearRetainingCapacity();
    try src.append(std.testing.allocator, '{');
    for (0..n) |i| try src.print(std.testing.allocator, "\"{d}\":0,", .{i});
    src.items[src.items.len - 1] = '}';
    const obj = try testParse(&arena, &scratch, src.items);
    try std.testing.expectEqual(@as(usize, n), obj.object.len);
    try std.testing.expectEqualStrings("9999", obj.object[n - 1].key);
}

test "the parser accepts exactly what std.json accepts" {
    var arena_buf: [1 << 16]u8 = undefined;
    var scratch_buf: [1 << 16]u8 = undefined;
    var arena = std.heap.FixedBufferAllocator.init(&arena_buf);
    var scratch = std.heap.FixedBufferAllocator.init(&scratch_buf);
    const inputs = [_][]const u8{
        "[]",                "{}",                "[1,2,3]",                           "{\"a\":[1,{\"b\":[]}],\"c\":\"]}\"}",
        "[\"\\\"]\"]",       "[1,]",              "[,1]",                              "[1 2]",
        "{\"a\" 1}",         "{\"a\":1,}",        "{,}",                               "[[1],[2,3]",
        "[1]]",              "{\"a\":1}}",        "\"x",                               "[\"x",
        "[\"\\",             "[1,[2,[3]],4]",     "{\"a\":{\"a\":{}}}",                "  [ 1 , [ ] , { } ]  ",
        "1",                 "[0]x",              "[{]",                               "[}",
        "{\"a\":1 \"b\":2}", "[[],[[]],[[],[]]]", "{\"\\u0041\":\"\\ud83d\\ude00\"}", "",
        "{\"a\":[}",         "[{\"a\":1]}",       "{\"a\":{\"b\":1},\"c\":[2,{}]}",    "{\"a\":}",
    };
    for (inputs) |src| {
        const ours = if (testParse(&arena, &scratch, src)) |_| true else |_| false;
        const std_ok = try std.json.validate(std.testing.allocator, src);
        std.testing.expectEqual(std_ok, ours) catch |err| {
            std.debug.print("input: {s}\n", .{src});
            return err;
        };
    }
    const deep_ok = "[" ** MAX_DEPTH ++ "]" ** MAX_DEPTH;
    _ = try testParse(&arena, &scratch, deep_ok);
    const deep = "[" ** (MAX_DEPTH + 1) ++ "]" ** (MAX_DEPTH + 1);
    try std.testing.expectError(error.TooDeep, testParse(&arena, &scratch, deep));
    try std.testing.expectError(error.TooDeep, testParse(&arena, &scratch, "[" ** (MAX_DEPTH + 1) ++ "1"));
    const deep_objects = "{\"a\":" ** (MAX_DEPTH - 1) ++ "[]" ++ "}" ** (MAX_DEPTH - 1);
    _ = try testParse(&arena, &scratch, deep_objects);
    try std.testing.expectError(error.TooDeep, testParse(&arena, &scratch, "{\"a\":" ** MAX_DEPTH ++ "[]" ++ "}" ** MAX_DEPTH));
}

test "jsonEqual compares nested values exactly" {
    var arena_buf: [1 << 16]u8 = undefined;
    var scratch_buf: [1 << 14]u8 = undefined;
    var arena = std.heap.FixedBufferAllocator.init(&arena_buf);
    var scratch = std.heap.FixedBufferAllocator.init(&scratch_buf);
    const cases = [_]struct { []const u8, []const u8, bool }{
        .{ "{\"a\":[1,{\"b\":null}],\"c\":\"x\"}", "{\"c\":\"x\",\"a\":[1.0,{\"b\":null}]}", true },
        .{ "{\"a\":[1,{\"b\":null}]}", "{\"a\":[1,{\"b\":false}]}", false },
        .{ "[[],[[]]]", "[[],[[]]]", true },
        .{ "[[],[[]]]", "[[],[[1]]]", false },
        .{ "{\"a\":1}", "{\"b\":1}", false },
        .{ "[1,2]", "[1,2,3]", false },
        .{ "{}", "[]", false },
        .{ "\"\\u0041\"", "\"A\"", true },
        .{ "{\"a\":1,\"a\":1}", "{\"a\":1,\"b\":999}", false },
        .{ "{\"a\":1,\"a\":2}", "{\"a\":1}", true },
        .{ "{\"a\":1,\"a\":2}", "{\"a\":2}", false },
        .{ "{}", "{\"a\":1}", false },
    };
    for (cases) |c| {
        arena.reset();
        scratch.reset();
        const a = try JsonParser.parseDocument(&arena, &scratch, c[0]);
        const b = try JsonParser.parseDocument(&arena, &scratch, c[1]);
        try std.testing.expectEqual(c[2], jsonEqual(&a, &b, 1000));
        try std.testing.expectEqual(c[2], jsonEqual(&b, &a, 1000));
        try std.testing.expect(jsonEqual(&a, &a, 1000));
    }
}

test "regex search" {
    try std.testing.expect(try testSearch("^a*$", "aaa"));
    try std.testing.expect(!try testSearch("^a*$", "abc"));
    try std.testing.expect(try testSearch("f.*o", "xxfoo"));
    try std.testing.expect(!try testSearch("^\\p{Letter}+$", "123"));
    try std.testing.expect(try testSearch("^\\p{Letter}+$", "π"));
    try std.testing.expect(try testSearch("[0-9]{2,}", "a12"));
    try std.testing.expect(!try testSearch("[0-9]{2,}", "a1b2"));
    try std.testing.expect(try testSearch("^(cat|dog)s?\\b", "dogs!"));
    try std.testing.expect(!try testSearch("^[^#]*#?$", "a#b"));
    try std.testing.expect(try testSearch("^(a|(b|c){2})+$", "abccba"));
    try std.testing.expect(!try testSearch("^(a|(b|c){2})+$", "abcab"));
    try std.testing.expect(try testSearch("^(?:x|)y{1,3}$", "yyy"));
    try std.testing.expect(!try testSearch("^(?:x|)y{1,3}$", "xyyyy"));
    try std.testing.expect(try testSearch("^[\\d\\sa-c-]+$", "1 b-"));
}

test "regex groups nest up to the group limit" {
    const open = "(" ** (MAX_REGEX_GROUP_DEPTH - 1);
    const close = ")" ** (MAX_REGEX_GROUP_DEPTH - 1);
    try std.testing.expect(try testSearch(open ++ "a" ++ close, "a"));
    try std.testing.expectError(error.Unsupported, testSearch("(" ++ open ++ "a" ++ close ++ ")", "a"));
    try std.testing.expectError(error.Unsupported, testSearch("(a", "a"));
    try std.testing.expectError(error.Unsupported, testSearch("a)", "a"));
    try std.testing.expectError(error.Unsupported, testSearch("(?=a)", "a"));
    try std.testing.expectError(error.BadSchema, testSearch("a{3,2}", "a"));
}

pub fn testNumber(text: []const u8) Number {
    return .{ .text = text };
}

test "integers and multipleOf use exact decimals" {
    try std.testing.expect(isIntegral(testNumber("1.0")));
    try std.testing.expect(isIntegral(testNumber("1e308")));
    try std.testing.expect(isIntegral(testNumber("-0.0")));
    try std.testing.expect(!isIntegral(testNumber("1.5")));
    try std.testing.expect(!isIntegral(testNumber("1.0000000000000000001")));
    try std.testing.expect(try isMultipleOf(testNumber("0.0075"), testNumber("0.0001")));
    try std.testing.expect(!try isMultipleOf(testNumber("0.00751"), testNumber("0.0001")));
    try std.testing.expect(try isMultipleOf(testNumber("19.99"), testNumber("0.01")));
    try std.testing.expect(try isMultipleOf(testNumber("4.5"), testNumber("1.5")));
    try std.testing.expect(!try isMultipleOf(testNumber("1e308"), testNumber("0.123456789")));
    try std.testing.expect(try isMultipleOf(testNumber("12391239123"), testNumber("1e-8")));
    try std.testing.expect(try isMultipleOf(testNumber("0"), testNumber("7")));
    // Divisors past 2^64 take the double-and-add path.
    try std.testing.expect(try isMultipleOf(testNumber("246913578024691357802469135780"), testNumber("123456789012345678901234567890")));
    try std.testing.expect(!try isMultipleOf(testNumber("246913578024691357802469135781"), testNumber("123456789012345678901234567890")));
    try std.testing.expect(try isMultipleOf(testNumber("1.23456789012345678901234567890e40"), testNumber("123456789012345678901234567890")));
    try std.testing.expectError(error.Unsupported, isMultipleOf(testNumber("1"), testNumber("1.0000000000000000000000000000000000001")));
}

test "powMod and mulMod match direct arithmetic" {
    const moduli = [_]u128{ 7, 1000003, (1 << 64) + 13, (1 << 100) + 277, (1 << 126) + 5 };
    for (moduli) |m| {
        var expect: u128 = 1 % m;
        for (0..300) |e| {
            try std.testing.expectEqual(expect, powMod(10, e, m));
            expect = mulMod(expect, reduce(10, m), m);
        }
    }
    try std.testing.expectEqual(@as(u128, 0), powMod(10, 0, 1));
    try std.testing.expectEqual(@as(u128, (3 * 5) % 11), mulMod(3, 5, 11));
}

test "numbers compare exactly" {
    const O = std.math.Order;
    try std.testing.expectEqual(O.eq, compareNumbers("1", "1.0"));
    try std.testing.expectEqual(O.eq, compareNumbers("-0", "0.0e5"));
    try std.testing.expectEqual(O.eq, compareNumbers("100", "1e2"));
    try std.testing.expectEqual(O.eq, compareNumbers("0.5", "5E-1"));
    try std.testing.expectEqual(O.lt, compareNumbers("1", "1.0000000000000000001"));
    try std.testing.expectEqual(O.gt, compareNumbers("1e400", "1e308"));
    try std.testing.expectEqual(O.lt, compareNumbers("-1e400", "-1e308"));
    try std.testing.expectEqual(O.lt, compareNumbers("-2", "1"));
    try std.testing.expectEqual(O.gt, compareNumbers("0.1", "-0.2"));
    try std.testing.expectEqual(O.lt, compareNumbers("-0.25", "0"));
    try std.testing.expectEqual(O.lt, compareNumbers("9.99", "10"));
    try std.testing.expectEqual(O.gt, compareNumbers("12", "11.999"));
    try std.testing.expectEqual(O.lt, compareNumbers("-12", "-11.999"));
    var v = Value{ .number = .{ .text = "2.0" } };
    try std.testing.expectEqual(O.eq, try compareCount(2, &v));
    try std.testing.expectEqual(O.lt, try compareCount(1, &v));
    try std.testing.expectEqual(O.gt, try compareCount(10, &v));
    v = .{ .number = .{ .text = "0" } };
    try std.testing.expectEqual(O.eq, try compareCount(0, &v));
    try std.testing.expectEqual(O.gt, compareNumbers("123456789012345678901", "123456789012345678900"));
    try std.testing.expectEqual(O.gt, compareNumbers("0.1000000000000000000001", "0.1"));
    // The small-number fast path agrees with the exact Decimal path.
    const samples = [_][]const u8{ "0", "-0", "0.0", "1", "-1", "1.0", "1.5", "-1.5", "10", "9.99", "0.01", "0.001", "-0.001", "100", "99.990", "123456789012345678", "-123456789012345678", "0.123456789012345678", "17.25", "17.250000", "-17.25", "1000", "999.999999999999999" };
    for (samples) |x| for (samples) |y| {
        try std.testing.expectEqual(compareDecimals(x, y), compareNumbers(x, y));
    };
}

test "envelope keys come in any order and the instance keeps its bytes" {
    var buf: [1 << 16]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const a = &fba;
    const env = try parseEnvelope(a, a, " {\"instance\" : [1.50, 2] ,\"schemas\":{\"urn:x\":true},\"schema\":{}} ");
    try std.testing.expectEqualStrings("[1.50, 2]", env.instance_bytes);
    try std.testing.expect(env.schema != null);
    try std.testing.expectEqual(@as(usize, 1), env.schemas.len);
    try std.testing.expectEqualStrings("urn:x", env.schemas[0].key);
    try std.testing.expectError(error.InvalidEnvelope, parseEnvelope(a, a, "{\"schema\":{},\"schema\":{}}"));
    try std.testing.expectError(error.InvalidEnvelope, parseEnvelope(a, a, "{\"schema\":{},\"other\":1}"));
    try std.testing.expectError(error.InvalidEnvelope, parseEnvelope(a, a, "{\"schemas\":[]}"));
    try std.testing.expectError(error.InvalidEnvelope, parseEnvelope(a, a, "[]"));
    try std.testing.expectError(error.MissingKey, parseEnvelope(a, a, "{}"));
    try std.testing.expectError(error.InvalidJson, parseEnvelope(a, a, "{\"schema\":{}} x"));
}

test "utf8Valid agrees with std.unicode.utf8ValidateSlice" {
    var prng = std.Random.DefaultPrng.init(0x5eed);
    const random = prng.random();
    var buf: [12]u8 = undefined;
    const interesting = [_]u8{ 0x00, 0x41, 0x7F, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0, 0xC1, 0xC2, 0xDF, 0xE0, 0xE1, 0xEC, 0xED, 0xEE, 0xEF, 0xF0, 0xF1, 0xF3, 0xF4, 0xF5, 0xFF };
    for (0..200_000) |_| {
        const len = random.uintLessThan(usize, buf.len + 1);
        for (buf[0..len]) |*b| b.* = interesting[random.uintLessThan(usize, interesting.len)];
        try std.testing.expectEqual(std.unicode.utf8ValidateSlice(buf[0..len]), utf8Valid(buf[0..len]));
    }
}

test "URI references resolve per RFC 3986" {
    var buf: [4096]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buf);
    const a = &fba;
    const base = "http://a/b/c/d;p?q";
    const cases = [_][2][]const u8{
        .{ "g", "http://a/b/c/g" },
        .{ "./g", "http://a/b/c/g" },
        .{ "g/", "http://a/b/c/g/" },
        .{ "/g", "http://a/g" },
        .{ "//g", "http://g" },
        .{ "?y", "http://a/b/c/d;p?y" },
        .{ "#s", "http://a/b/c/d;p?q#s" },
        .{ "..", "http://a/b/" },
        .{ "../g", "http://a/b/g" },
        .{ "../../../g", "http://a/g" },
        .{ "g;x=1/../y", "http://a/b/c/y" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try resolveUri(a, base, c[0]));
    try std.testing.expectEqualStrings("urn:uuid:deadbeef#foo", try resolveUri(a, "urn:uuid:deadbeef", "#foo"));
}

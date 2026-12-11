const std = @import("std");

const INPUT_CAP: usize = 1024 * 1024;
const OUTPUT_CAP: usize = 4 * 1024 * 1024;
const INPUT_CONTENT_TYPE = "text/html";
const OUTPUT_CONTENT_TYPE = "text/html";

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const KeywordSet = std.StaticStringMap(void).initComptime(.{
    .{ "abstract", {} },
    .{ "actual", {} },
    .{ "annotation", {} },
    .{ "as", {} },
    .{ "break", {} },
    .{ "by", {} },
    .{ "catch", {} },
    .{ "class", {} },
    .{ "companion", {} },
    .{ "const", {} },
    .{ "constructor", {} },
    .{ "continue", {} },
    .{ "crossinline", {} },
    .{ "data", {} },
    .{ "do", {} },
    .{ "else", {} },
    .{ "enum", {} },
    .{ "expect", {} },
    .{ "external", {} },
    .{ "final", {} },
    .{ "finally", {} },
    .{ "for", {} },
    .{ "fun", {} },
    .{ "if", {} },
    .{ "import", {} },
    .{ "in", {} },
    .{ "infix", {} },
    .{ "init", {} },
    .{ "inline", {} },
    .{ "inner", {} },
    .{ "interface", {} },
    .{ "internal", {} },
    .{ "is", {} },
    .{ "lateinit", {} },
    .{ "noinline", {} },
    .{ "object", {} },
    .{ "open", {} },
    .{ "operator", {} },
    .{ "out", {} },
    .{ "override", {} },
    .{ "package", {} },
    .{ "private", {} },
    .{ "protected", {} },
    .{ "public", {} },
    .{ "reified", {} },
    .{ "return", {} },
    .{ "sealed", {} },
    .{ "super", {} },
    .{ "suspend", {} },
    .{ "tailrec", {} },
    .{ "this", {} },
    .{ "throw", {} },
    .{ "try", {} },
    .{ "typealias", {} },
    .{ "val", {} },
    .{ "var", {} },
    .{ "vararg", {} },
    .{ "when", {} },
    .{ "where", {} },
    .{ "while", {} },
});

const TypeSet = std.StaticStringMap(void).initComptime(.{
    .{ "Any", {} },
    .{ "Array", {} },
    .{ "Boolean", {} },
    .{ "Byte", {} },
    .{ "ByteArray", {} },
    .{ "Char", {} },
    .{ "CharSequence", {} },
    .{ "Double", {} },
    .{ "File", {} },
    .{ "Float", {} },
    .{ "Instance", {} },
    .{ "Int", {} },
    .{ "IntArray", {} },
    .{ "List", {} },
    .{ "Long", {} },
    .{ "LongArray", {} },
    .{ "Map", {} },
    .{ "Memory", {} },
    .{ "MutableList", {} },
    .{ "MutableMap", {} },
    .{ "Nothing", {} },
    .{ "Number", {} },
    .{ "Pair", {} },
    .{ "Path", {} },
    .{ "Set", {} },
    .{ "Short", {} },
    .{ "String", {} },
    .{ "UByte", {} },
    .{ "UInt", {} },
    .{ "ULong", {} },
    .{ "Unit", {} },
});

const LiteralSet = std.StaticStringMap(void).initComptime(.{
    .{ "false", {} },
    .{ "null", {} },
    .{ "true", {} },
});

const BuiltinSet = std.StaticStringMap(void).initComptime(.{
    .{ "check", {} },
    .{ "error", {} },
    .{ "listOf", {} },
    .{ "mapOf", {} },
    .{ "println", {} },
    .{ "print", {} },
    .{ "require", {} },
    .{ "requireNotNull", {} },
    .{ "setOf", {} },
    .{ "Parser", {} },
});

const Writer = struct {
    idx: usize = 0,
    overflow: bool = false,

    fn remaining(self: *const Writer) usize {
        return output_buf.len - self.idx;
    }

    fn writeByte(self: *Writer, b: u8) void {
        if (self.overflow) return;
        if (self.remaining() < 1) {
            self.overflow = true;
            return;
        }
        output_buf[self.idx] = b;
        self.idx += 1;
    }

    fn writeSlice(self: *Writer, s: []const u8) void {
        if (self.overflow or s.len == 0) return;
        if (self.remaining() < s.len) {
            self.overflow = true;
            return;
        }
        @memcpy(output_buf[self.idx .. self.idx + s.len], s);
        self.idx += s.len;
    }

    fn writeSpan(self: *Writer, class_name: []const u8, text: []const u8) void {
        self.openSpan(class_name);
        self.writeSlice(text);
        self.closeSpan();
    }

    fn openSpan(self: *Writer, class_name: []const u8) void {
        self.writeSlice("<span class=\"");
        self.writeSlice(class_name);
        self.writeSlice("\">");
    }

    fn closeSpan(self: *Writer) void {
        self.writeSlice("</span>");
    }
};

const CodeOpenTag = struct {
    end: usize,
    has_language_kotlin: bool,
    has_hljs: bool,
};

const CodeClassInfo = struct {
    has_language: bool,
    has_hljs: bool,
};

const CodeCloseTag = struct {
    start: usize,
    end: usize,
};

export fn input_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(&input_buf)));
}

export fn input_utf8_cap() u32 {
    return @as(u32, @intCast(INPUT_CAP));
}

export fn output_utf8_cap() u32 {
    return @as(u32, @intCast(OUTPUT_CAP));
}

export fn input_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr)));
}

export fn input_content_type_size() u32 {
    return @as(u32, @intCast(INPUT_CONTENT_TYPE.len));
}

export fn output_content_type_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr)));
}

export fn output_content_type_size() u32 {
    return @as(u32, @intCast(OUTPUT_CONTENT_TYPE.len));
}

fn asciiLower(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (asciiLower(x) != asciiLower(y)) return false;
    }
    return true;
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

fn isTagNameBoundary(c: u8) bool {
    return c == '>' or c == '/' or isSpace(c);
}

fn isAttrNameChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-' or c == '_' or c == ':';
}

fn isLetter(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z');
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isIdentStart(c: u8) bool {
    return isLetter(c) or c == '_';
}

fn isIdentContinue(c: u8) bool {
    return isIdentStart(c) or isDigit(c);
}

fn classContainsLanguageKotlin(value: []const u8) bool {
    var i: usize = 0;
    while (i < value.len) {
        while (i < value.len and isSpace(value[i])) : (i += 1) {}
        const start = i;
        while (i < value.len and !isSpace(value[i])) : (i += 1) {}
        if (i <= start) continue;
        const token = value[start..i];
        if (eqlIgnoreCase(token, "language-kotlin")) return true;
    }
    return false;
}

fn classContainsHljs(value: []const u8) bool {
    var i: usize = 0;
    while (i < value.len) {
        while (i < value.len and isSpace(value[i])) : (i += 1) {}
        const start = i;
        while (i < value.len and !isSpace(value[i])) : (i += 1) {}
        if (i <= start) continue;
        if (eqlIgnoreCase(value[start..i], "hljs")) return true;
    }
    return false;
}

fn findTagEnd(input: []const u8, start: usize) ?usize {
    var i = start;
    var quote: u8 = 0;
    while (i < input.len) : (i += 1) {
        const ch = input[i];
        if (quote != 0) {
            if (ch == quote) quote = 0;
            continue;
        }
        if (ch == '"' or ch == '\'') {
            quote = ch;
            continue;
        }
        if (ch == '>') return i;
    }
    return null;
}

fn codeTagClassInfoKotlin(tag: []const u8) CodeClassInfo {
    var out: CodeClassInfo = .{ .has_language = false, .has_hljs = false };
    if (tag.len < 6) return out;
    var i: usize = 5; // after "<code"
    while (i < tag.len) {
        while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
        if (i >= tag.len or tag[i] == '>') break;
        if (tag[i] == '/') {
            i += 1;
            continue;
        }

        const name_start = i;
        while (i < tag.len and isAttrNameChar(tag[i])) : (i += 1) {}
        if (name_start == i) {
            i += 1;
            continue;
        }
        const name = tag[name_start..i];

        while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
        var value: []const u8 = "";
        if (i < tag.len and tag[i] == '=') {
            i += 1;
            while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
            if (i >= tag.len) break;
            if (tag[i] == '"' or tag[i] == '\'') {
                const quote = tag[i];
                i += 1;
                const value_start = i;
                while (i < tag.len and tag[i] != quote) : (i += 1) {}
                value = tag[value_start..@min(i, tag.len)];
                if (i < tag.len and tag[i] == quote) i += 1;
            } else {
                const value_start = i;
                while (i < tag.len and !isSpace(tag[i]) and tag[i] != '>' and tag[i] != '/') : (i += 1) {}
                value = tag[value_start..i];
            }
        }

        if (eqlIgnoreCase(name, "class")) {
            if (classContainsLanguageKotlin(value)) out.has_language = true;
            if (classContainsHljs(value)) out.has_hljs = true;
        }
    }
    return out;
}

fn findClassValueRange(tag: []const u8) ?struct { value_start: usize, value_end: usize } {
    if (tag.len < 6) return null;
    var i: usize = 5; // after "<code"
    while (i < tag.len) {
        while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
        if (i >= tag.len or tag[i] == '>') break;
        if (tag[i] == '/') {
            i += 1;
            continue;
        }

        const name_start = i;
        while (i < tag.len and isAttrNameChar(tag[i])) : (i += 1) {}
        if (name_start == i) {
            i += 1;
            continue;
        }
        const name = tag[name_start..i];

        while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
        if (i >= tag.len or tag[i] != '=') continue;
        i += 1;
        while (i < tag.len and isSpace(tag[i])) : (i += 1) {}
        if (i >= tag.len) break;

        var value_start = i;
        var value_end = i;
        if (tag[i] == '"' or tag[i] == '\'') {
            const quote = tag[i];
            value_start = i + 1;
            i += 1;
            while (i < tag.len and tag[i] != quote) : (i += 1) {}
            value_end = @min(i, tag.len);
            if (i < tag.len and tag[i] == quote) i += 1;
        } else {
            value_start = i;
            while (i < tag.len and !isSpace(tag[i]) and tag[i] != '>' and tag[i] != '/') : (i += 1) {}
            value_end = i;
        }

        if (eqlIgnoreCase(name, "class")) {
            return .{ .value_start = value_start, .value_end = value_end };
        }
    }
    return null;
}

fn writeCodeOpenTagWithHljs(tag: []const u8, w: *Writer) void {
    const class_range = findClassValueRange(tag) orelse {
        w.writeSlice(tag);
        return;
    };
    const class_value = tag[class_range.value_start..class_range.value_end];
    if (classContainsHljs(class_value)) {
        w.writeSlice(tag);
        return;
    }
    w.writeSlice(tag[0..class_range.value_end]);
    if (class_value.len > 0) w.writeByte(' ');
    w.writeSlice("hljs");
    w.writeSlice(tag[class_range.value_end..]);
}

fn parseCodeOpenTag(input: []const u8, start: usize) ?CodeOpenTag {
    if (start + 5 > input.len) return null;
    if (input[start] != '<') return null;
    if (!eqlIgnoreCase(input[start + 1 .. start + 5], "code")) return null;
    if (start + 5 < input.len and !isTagNameBoundary(input[start + 5])) return null;

    const end = findTagEnd(input, start + 5) orelse return null;
    const info = codeTagClassInfoKotlin(input[start .. end + 1]);
    return .{ .end = end, .has_language_kotlin = info.has_language, .has_hljs = info.has_hljs };
}

fn findCodeCloseTag(input: []const u8, from: usize) ?CodeCloseTag {
    var i = from;
    while (i + 7 <= input.len) : (i += 1) {
        if (input[i] != '<') continue;
        if (i + 2 >= input.len or input[i + 1] != '/') continue;
        if (i + 6 > input.len) continue;
        if (!eqlIgnoreCase(input[i + 2 .. i + 6], "code")) continue;

        var j = i + 6;
        if (j < input.len and !isTagNameBoundary(input[j])) continue;
        while (j < input.len and isSpace(input[j])) : (j += 1) {}
        if (j < input.len and input[j] == '>') {
            return .{ .start = i, .end = j };
        }
    }
    return null;
}

const Quote = struct { kind: u8, len: usize };

// The Markdown renderer HTML-escapes code before this component sees it, so a
// quote arrives either as a literal character or as an entity.
fn quoteAt(code: []const u8, i: usize) ?Quote {
    if (i >= code.len) return null;
    if (code[i] == '"' or code[i] == '\'') return .{ .kind = code[i], .len = 1 };
    if (code[i] != '&') return null;
    const rest = code[i..];
    if (std.mem.startsWith(u8, rest, "&quot;")) return .{ .kind = '"', .len = 6 };
    if (std.mem.startsWith(u8, rest, "&#34;")) return .{ .kind = '"', .len = 5 };
    if (std.mem.startsWith(u8, rest, "&#39;")) return .{ .kind = '\'', .len = 5 };
    if (std.mem.startsWith(u8, rest, "&#x27;")) return .{ .kind = '\'', .len = 6 };
    if (std.mem.startsWith(u8, rest, "&apos;")) return .{ .kind = '\'', .len = 6 };
    return null;
}

fn quoteOfKindAt(code: []const u8, i: usize, kind: u8) ?usize {
    const q = quoteAt(code, i) orelse return null;
    if (q.kind != kind) return null;
    return q.len;
}

fn stringEnd(code: []const u8, start: usize) usize {
    const open = quoteAt(code, start) orelse return start;
    var i = start + open.len;
    var triple = false;
    if (quoteOfKindAt(code, i, open.kind)) |second| {
        if (quoteOfKindAt(code, i + second, open.kind)) |third| {
            triple = true;
            i += second + third;
        }
    }
    while (i < code.len) {
        if (!triple and code[i] == '\\') {
            i += 2;
            continue;
        }
        if (quoteOfKindAt(code, i, open.kind)) |first| {
            if (!triple) return i + first;
            if (quoteOfKindAt(code, i + first, open.kind)) |second| {
                if (quoteOfKindAt(code, i + first + second, open.kind)) |third| {
                    return i + first + second + third;
                }
            }
            i += first;
            continue;
        }
        i += 1;
    }
    return code.len;
}

// Length of an HTML entity such as `&lt;` at `i`, or 0.
fn entityLen(code: []const u8, i: usize) usize {
    if (i >= code.len or code[i] != '&') return 0;
    var j = i + 1;
    while (j < code.len and j - i <= 10) : (j += 1) {
        const c = code[j];
        if (c == ';') return if (j > i + 1) j + 1 - i else 0;
        if (!isIdentContinue(c) and c != '#') return 0;
    }
    return 0;
}

fn numberEnd(code: []const u8, start: usize) usize {
    var i = start;
    while (i < code.len) {
        const c = code[i];
        if (isIdentContinue(c)) {
            i += 1;
            continue;
        }
        if (c == '.' and i + 1 < code.len and isDigit(code[i + 1])) {
            i += 1;
            continue;
        }
        break;
    }
    return i;
}

fn matchingParen(code: []const u8, start: usize) ?usize {
    if (start >= code.len or code[start] != '(') return null;
    var depth: usize = 1;
    var i = start + 1;
    while (i < code.len) {
        if (quoteAt(code, i) != null) {
            i = stringEnd(code, i);
            continue;
        }
        if (code[i] == '(') depth += 1;
        if (code[i] == ')') {
            depth -= 1;
            if (depth == 0) return i;
        }
        i += 1;
    }
    return null;
}

fn skipSpace(code: []const u8, start: usize) usize {
    var i = start;
    while (i < code.len and isSpace(code[i])) : (i += 1) {}
    return i;
}

fn isConstantName(ident: []const u8) bool {
    var has_letter = false;
    for (ident) |c| {
        if (c >= 'a' and c <= 'z') return false;
        if (c >= 'A' and c <= 'Z') has_letter = true;
    }
    return has_letter;
}

fn writeHighlightedKotlin(code: []const u8, w: *Writer) void {
    var i: usize = 0;
    var expect_class_name = false;
    var expect_fun_name = false;
    while (i < code.len) {
        if (i + 1 < code.len and code[i] == '/' and code[i + 1] == '/') {
            var j = i + 2;
            while (j < code.len and code[j] != '\n') : (j += 1) {}
            w.writeSpan("hljs-comment", code[i..j]);
            i = j;
            continue;
        }
        if (i + 1 < code.len and code[i] == '/' and code[i + 1] == '*') {
            var j = i + 2;
            while (j + 1 < code.len and !(code[j] == '*' and code[j + 1] == '/')) : (j += 1) {}
            if (j + 1 < code.len) j += 2 else j = code.len;
            w.writeSpan("hljs-comment", code[i..j]);
            i = j;
            continue;
        }
        if (quoteAt(code, i) != null) {
            const j = stringEnd(code, i);
            w.writeSpan("hljs-string", code[i..j]);
            i = j;
            continue;
        }
        const entity_len = entityLen(code, i);
        if (entity_len > 0) {
            w.writeSlice(code[i .. i + entity_len]);
            i += entity_len;
            continue;
        }
        if (code[i] == '@' and i + 1 < code.len and isIdentStart(code[i + 1])) {
            var j = i + 2;
            while (j < code.len and isIdentContinue(code[j])) : (j += 1) {}
            w.writeSpan("hljs-meta", code[i..j]);
            i = j;
            continue;
        }
        if (isDigit(code[i])) {
            const j = numberEnd(code, i);
            w.writeSpan("hljs-number", code[i..j]);
            i = j;
            continue;
        }
        if (code[i] == '=') {
            w.writeSpan("hljs-operator", code[i .. i + 1]);
            expect_fun_name = false;
            i += 1;
            continue;
        }
        if (code[i] == '\n' or code[i] == '{') {
            expect_class_name = false;
            expect_fun_name = false;
        }
        if (isIdentStart(code[i])) {
            var j = i + 1;
            while (j < code.len and isIdentContinue(code[j])) : (j += 1) {}
            const ident = code[i..j];
            const after = skipSpace(code, j);
            const call_follows = after < code.len and code[after] == '(';
            if (expect_fun_name and call_follows) {
                // `fun name(params)`; a receiver such as `fun String.name(` is
                // passed over until the identifier before the parenthesis.
                expect_fun_name = false;
                w.writeSpan("hljs-title function_", ident);
                if (matchingParen(code, after)) |params_end| {
                    w.writeSlice(code[j..after]);
                    w.openSpan("hljs-params");
                    w.writeByte('(');
                    writeHighlightedKotlin(code[after + 1 .. params_end], w);
                    w.writeByte(')');
                    w.closeSpan();
                    i = params_end + 1;
                    continue;
                }
            } else if (KeywordSet.get(ident) != null) {
                w.writeSpan("hljs-keyword", ident);
                expect_class_name = std.mem.eql(u8, ident, "class") or std.mem.eql(u8, ident, "interface") or
                    std.mem.eql(u8, ident, "object") or std.mem.eql(u8, ident, "typealias");
                if (std.mem.eql(u8, ident, "fun")) expect_fun_name = true;
            } else if (expect_class_name) {
                w.writeSpan("hljs-title class_", ident);
                expect_class_name = false;
            } else if (TypeSet.get(ident) != null) {
                w.writeSpan("hljs-type", ident);
            } else if (LiteralSet.get(ident) != null) {
                w.writeSpan("hljs-literal", ident);
            } else if (BuiltinSet.get(ident) != null) {
                w.writeSpan("hljs-built_in", ident);
            } else if (isConstantName(ident) and after < code.len and code[after] == '=') {
                w.writeSpan("hljs-variable", ident);
            } else {
                w.writeSlice(ident);
            }
            i = j;
            continue;
        }
        w.writeByte(code[i]);
        i += 1;
    }
}

fn transformHTML(input: []const u8, w: *Writer) void {
    var cursor: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] != '<') {
            i += 1;
            continue;
        }

        const open = parseCodeOpenTag(input, i) orelse {
            i += 1;
            continue;
        };

        w.writeSlice(input[cursor..i]);
        const close = findCodeCloseTag(input, open.end + 1) orelse {
            w.writeSlice(input[i..]);
            return;
        };

        const inner = input[open.end + 1 .. close.start];
        const should_highlight = open.has_language_kotlin and !open.has_hljs;
        if (!should_highlight) {
            w.writeSlice(input[i .. close.end + 1]);
            cursor = close.end + 1;
            i = cursor;
            continue;
        }

        writeCodeOpenTagWithHljs(input[i .. open.end + 1], w);
        writeHighlightedKotlin(inner, w);
        w.writeSlice(input[close.start .. close.end + 1]);
        cursor = close.end + 1;
        i = cursor;
    }
    if (cursor < input.len) {
        w.writeSlice(input[cursor..]);
    }
}

fn renderImpl(input_size: u32) u32 {
    const input_len: usize = @intCast(input_size);
    if (input_len > INPUT_CAP) @trap();
    const input = input_buf[0..input_len];

    var w = Writer{};
    transformHTML(input, &w);
    if (w.overflow) @trap();
    return @as(u32, @intCast(w.idx));
}

export fn render(input_size: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    return .{
        .output_size = renderImpl(input_size),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

fn runForTest(input: []const u8) []const u8 {
    if (input.len > INPUT_CAP) @trap();
    @memcpy(input_buf[0..input.len], input);
    const out_len = renderImpl(@as(u32, @intCast(input.len)));
    return output_buf[0..@as(usize, @intCast(out_len))];
}

test "highlights Kotlin declarations strings and literals" {
    const input = "<pre><code class=\"language-kotlin\">class App { val name: String = \"QIP\"; var ready = true }</code></pre>";
    const out = runForTest(input);
    const expected = "<pre><code class=\"language-kotlin hljs\"><span class=\"hljs-keyword\">class</span> <span class=\"hljs-title class_\">App</span> { <span class=\"hljs-keyword\">val</span> name: <span class=\"hljs-type\">String</span> <span class=\"hljs-operator\">=</span> <span class=\"hljs-string\">\"QIP\"</span>; <span class=\"hljs-keyword\">var</span> ready <span class=\"hljs-operator\">=</span> <span class=\"hljs-literal\">true</span> }</code></pre>";
    try std.testing.expectEqualStrings(expected, out);
}

test "highlights Kotlin functions comments and numbers" {
    const input = "<code class=\"language-kotlin\">fun size(n: Int): Long { return 0x7FFF_FFFF } // bytes</code>";
    const out = runForTest(input);
    const expected = "<code class=\"language-kotlin hljs\"><span class=\"hljs-keyword\">fun</span> <span class=\"hljs-title function_\">size</span><span class=\"hljs-params\">(n: <span class=\"hljs-type\">Int</span>)</span>: <span class=\"hljs-type\">Long</span> { <span class=\"hljs-keyword\">return</span> <span class=\"hljs-number\">0x7FFF_FFFF</span> } <span class=\"hljs-comment\">// bytes</span></code>";
    try std.testing.expectEqualStrings(expected, out);
}

test "highlights HTML-escaped quotes and leaves other entities whole" {
    const input = "<code class=\"language-kotlin\">require(a &lt;= b) { &quot;# too large&quot; }\nval c = &#39;x&#39;\nval t = &quot;&quot;&quot;a &quot;b&quot; c&quot;&quot;&quot;</code>";
    const out = runForTest(input);
    const expected = "<code class=\"language-kotlin hljs\"><span class=\"hljs-built_in\">require</span>(a &lt;<span class=\"hljs-operator\">=</span> b) { <span class=\"hljs-string\">&quot;# too large&quot;</span> }\n<span class=\"hljs-keyword\">val</span> c <span class=\"hljs-operator\">=</span> <span class=\"hljs-string\">&#39;x&#39;</span>\n<span class=\"hljs-keyword\">val</span> t <span class=\"hljs-operator\">=</span> <span class=\"hljs-string\">&quot;&quot;&quot;a &quot;b&quot; c&quot;&quot;&quot;</span></code>";
    try std.testing.expectEqualStrings(expected, out);
}

test "highlights extension functions by the name before the parenthesis" {
    const input = "<code class=\"language-kotlin\">fun String.shout() = uppercase()</code>";
    const out = runForTest(input);
    const expected = "<code class=\"language-kotlin hljs\"><span class=\"hljs-keyword\">fun</span> <span class=\"hljs-type\">String</span>.<span class=\"hljs-title function_\">shout</span><span class=\"hljs-params\">()</span> <span class=\"hljs-operator\">=</span> uppercase()</code>";
    try std.testing.expectEqualStrings(expected, out);
}

test "skips highlighted and non-Kotlin blocks" {
    const highlighted = "<code class=\"language-kotlin hljs\"><span class=\"hljs-keyword\">class</span></code>";
    try std.testing.expectEqualStrings(highlighted, runForTest(highlighted));
    const python = "<code class=\"language-python\">print(1)</code>";
    try std.testing.expectEqualStrings(python, runForTest(python));
}

const std = @import("std");

const INPUT_CAP: usize = 1024 * 1024;
const OUTPUT_CAP: usize = 1024 * 1024;
const INPUT_CONTENT_TYPE = "text/html";
const OUTPUT_CONTENT_TYPE = "text/html";

const MAX_RULES: usize = 512;
const MAX_STACK: usize = 128;
const MAX_NAME: usize = 64;
const MAX_SELECTOR_PARTS: usize = 8;
const MAX_SELECTOR_CLASSES: usize = 8;
const MAX_SELECTOR_ATTRS: usize = 8;
const MAX_ELEMENT_ATTRS: usize = 32;
const MAX_ATTR_VALUE: usize = 128;
const MAX_SELECTOR_SOURCE: usize = 2048;
const MAX_CSS_NESTING: usize = 8;

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;
var rules_buf: [MAX_RULES]Rule = undefined;
// Selectors and elements hold slices instead of fixed-size copies. Top-level
// selectors and element names point into the input. Nested selectors are
// expanded into stack buffers, so each rule built from one keeps its own copy
// of the selector source here.
var rule_sources: [MAX_RULES][MAX_SELECTOR_SOURCE]u8 = undefined;
// Used to parse selectors whose only purpose is computing specificity.
var scratch_selector: Selector = undefined;
// Attributes of the element at each stack depth, plus one slot for the element
// being opened.
var element_attrs: [MAX_STACK + 1][MAX_ELEMENT_ATTRS]Attr = undefined;
var element_stack: [MAX_STACK]Element = undefined;

const Color = struct {
    r: u8,
    g: u8,
    b: u8,
};

const Style = struct {
    color: ?Color = null,
    background: ?Color = null,
    color_important: bool = false,
    background_important: bool = false,
    font_size_px: ?f64 = null,
    font_size_important: bool = false,
    bold: ?bool = null,
    bold_important: bool = false,
    unsupported: bool = false,
};

const AttrOperator = enum(u8) {
    present,
    equal,
    includes,
    dash,
    prefix,
    suffix,
    substring,
};

const SelectorAttr = struct {
    name: []const u8 = "",
    value: []const u8 = "",
    operator: AttrOperator = .present,
    insensitive: bool = false,
};

const CompoundSelector = struct {
    tag: []const u8 = "",
    id: []const u8 = "",
    classes: [MAX_SELECTOR_CLASSES][]const u8 = undefined,
    class_count: u8 = 0,
    attrs: [MAX_SELECTOR_ATTRS]SelectorAttr = undefined,
    attr_count: u8 = 0,
    root: bool = false,
};

const Selector = struct {
    parts: [MAX_SELECTOR_PARTS]CompoundSelector = undefined,
    part_count: u8 = 0,
};

const Rule = struct {
    selector: Selector,
    style: Style,
    specificity: u16,
};

const Element = struct {
    tag: []const u8 = "",
    id: []const u8 = "",
    class_attr: []const u8 = "",
    attrs: []const Attr = &.{},
    color: Color = Color{ .r = 0, .g = 0, .b = 0 },
    background: Color = Color{ .r = 255, .g = 255, .b = 255 },
    font_size_px: f64 = 16.0,
    bold: bool = false,
    suppress_text: bool = false,
    is_root: bool = false,
};

const Attr = struct {
    name: []const u8,
    value: []const u8,
};

const Attrs = struct {
    id: []const u8 = "",
    class: []const u8 = "",
    style: []const u8 = "",
    count: u8 = 0,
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

fn startsWithIgnoreCase(a: []const u8, b: []const u8) bool {
    return a.len >= b.len and eqlIgnoreCase(a[0..b.len], b);
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0c;
}

fn isNameChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or
        (c >= 'A' and c <= 'Z') or
        (c >= '0' and c <= '9') or
        c == '-' or c == '_' or c == ':';
}

fn skipSpaces(s: []const u8, start: usize) usize {
    var i = start;
    while (i < s.len and isSpace(s[i])) i += 1;
    return i;
}

fn trim(s: []const u8) []const u8 {
    const start = skipSpaces(s, 0);
    var end = s.len;
    while (end > start and isSpace(s[end - 1])) end -= 1;
    return s[start..end];
}

fn indexOfByte(s: []const u8, byte: u8) ?usize {
    return std.mem.indexOfScalar(u8, s, byte);
}

fn hasVisibleText(s: []const u8) bool {
    return skipSpaces(s, 0) < s.len;
}

fn hexValue(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn parseHexColor(s_in: []const u8) ?Color {
    const s = trim(s_in);
    if ((s.len != 4 and s.len != 7) or s[0] != '#') return null;
    var digits: [6]u8 = undefined;
    for (s[1..], 0..) |c, i| digits[i] = hexValue(c) orelse return null;
    if (s.len == 4) return .{ .r = digits[0] * 17, .g = digits[1] * 17, .b = digits[2] * 17 };
    return .{ .r = digits[0] * 16 + digits[1], .g = digits[2] * 16 + digits[3], .b = digits[4] * 16 + digits[5] };
}

noinline fn parseU8Token(s: []const u8, index: *usize) ?u8 {
    const start = skipSpaces(s, index.*);
    var i = start;
    var value: u32 = 0;
    while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) {
        value = value * 10 + (s[i] - '0');
        if (value > 255) return null;
    }
    if (i == start) return null;
    index.* = skipSpaces(s, i);
    if (index.* < s.len and s[index.*] == '%') return null;
    return @as(u8, @intCast(value));
}

fn parseRgbColor(s_in: []const u8) ?Color {
    const s = trim(s_in);
    if (!startsWithIgnoreCase(s, "rgb(") or s.len < 6 or s[s.len - 1] != ')') return null;
    const inner = s[4 .. s.len - 1];
    var channels: [3]u8 = undefined;
    var i: usize = 0;
    for (&channels, 0..) |*channel, n| {
        if (n > 0) {
            if (i >= inner.len or inner[i] != ',') return null;
            i += 1;
        }
        channel.* = parseU8Token(inner, &i) orelse return null;
    }
    if (skipSpaces(inner, i) != inner.len) return null;
    return .{ .r = channels[0], .g = channels[1], .b = channels[2] };
}

/// Index of `name` in `list`, ignoring ASCII case. Kept out of line so the
/// list length is a runtime value: inlined over a constant table, LLVM counts
/// a negative offset up to zero, which wasm-bounded-loops can't prove.
noinline fn indexOfIgnoreCase(list: []const []const u8, name: []const u8) ?usize {
    for (list, 0..) |candidate, i| {
        if (eqlIgnoreCase(name, candidate)) return i;
    }
    return null;
}

const named_color_names = [_][]const u8{ "black", "white", "red", "green", "blue", "gray", "grey", "darkgray", "darkgrey", "lightgray", "lightgrey", "yellow", "orange", "purple" };
const named_color_values = [named_color_names.len]Color{
    .{ .r = 0, .g = 0, .b = 0 },
    .{ .r = 255, .g = 255, .b = 255 },
    .{ .r = 255, .g = 0, .b = 0 },
    .{ .r = 0, .g = 128, .b = 0 },
    .{ .r = 0, .g = 0, .b = 255 },
    .{ .r = 128, .g = 128, .b = 128 },
    .{ .r = 128, .g = 128, .b = 128 },
    .{ .r = 169, .g = 169, .b = 169 },
    .{ .r = 169, .g = 169, .b = 169 },
    .{ .r = 211, .g = 211, .b = 211 },
    .{ .r = 211, .g = 211, .b = 211 },
    .{ .r = 255, .g = 255, .b = 0 },
    .{ .r = 255, .g = 165, .b = 0 },
    .{ .r = 128, .g = 0, .b = 128 },
};

fn namedColor(s: []const u8) ?Color {
    return named_color_values[indexOfIgnoreCase(&named_color_names, s) orelse return null];
}

fn parseColorValue(value_in: []const u8) ?Color {
    var value = trim(value_in);
    if (indexOfByte(value, '!')) |bang| value = trim(value[0..bang]);
    if (eqlIgnoreCase(value, "transparent") or eqlIgnoreCase(value, "currentcolor")) return null;
    if (parseHexColor(value)) |c| return c;
    if (parseRgbColor(value)) |c| return c;
    return namedColor(value);
}

fn stripImportant(value_in: []const u8, important: *bool) []const u8 {
    const value = trim(value_in);
    const word = "important";
    if (value.len < word.len) return value;
    const word_start = value.len - word.len;
    if (!eqlIgnoreCase(value[word_start..], word)) return value;
    var bang = word_start;
    while (bang > 0 and isSpace(value[bang - 1])) bang -= 1;
    if (bang == 0 or value[bang - 1] != '!') return value;
    important.* = true;
    return trim(value[0 .. bang - 1]);
}

fn parseFontSize(value_in: []const u8) ?f64 {
    const value = trim(value_in);
    // Only the first 64 bytes can be part of the number; anything after that
    // is treated as the unit and so rejected.
    var i: usize = 0;
    var seen_digit = false;
    var seen_dot = false;
    while (i < value.len and i < 64) : (i += 1) {
        const c = value[i];
        if (c >= '0' and c <= '9') {
            seen_digit = true;
        } else if (c == '.' and !seen_dot) {
            seen_dot = true;
        } else break;
    }
    if (!seen_digit) return null;
    var number: f64 = 0;
    var fraction_scale: f64 = 0;
    for (value[0..i]) |c| {
        if (c == '.') {
            fraction_scale = 0.1;
        } else if (fraction_scale == 0) {
            number = number * 10 + @as(f64, @floatFromInt(c - '0'));
        } else {
            number += @as(f64, @floatFromInt(c - '0')) * fraction_scale;
            fraction_scale *= 0.1;
        }
    }
    const unit = value[i..];
    if (eqlIgnoreCase(unit, "px")) return number;
    if (eqlIgnoreCase(unit, "pt")) return number * (4.0 / 3.0);
    return null;
}

fn parseBold(value: []const u8) ?bool {
    if (eqlIgnoreCase(value, "bold") or eqlIgnoreCase(value, "bolder")) return true;
    if (eqlIgnoreCase(value, "normal") or eqlIgnoreCase(value, "lighter")) return false;
    if (value.len == 0 or value.len > 4) return null;
    var weight: u16 = 0;
    for (value) |c| {
        if (c < '0' or c > '9') return null;
        weight = weight * 10 + (c - '0');
    }
    if (weight < 1 or weight > 1000) return null;
    return weight >= 700;
}

fn parseStyleDecls(css: []const u8) Style {
    var style = Style{};
    var start: usize = 0;
    // Each declaration consumes at least its `;`, so `fuel` never runs out
    // first. It's the bound wasm-bounded-loops can see, since `start` jumps.
    var fuel = css.len;
    defer if (fuel == 0 and start < css.len) @trap();
    while (start < css.len and fuel > 0) : (fuel -= 1) {
        const end = if (indexOfByte(css[start..], ';')) |offset| start + offset else css.len;
        const decl = trim(css[start..end]);
        if (indexOfByte(decl, ':')) |colon| {
            const prop = trim(decl[0..colon]);
            const raw_value = trim(decl[colon + 1 ..]);
            if (eqlIgnoreCase(prop, "color")) {
                const value = stripImportant(raw_value, &style.color_important);
                if (parseColorValue(value)) |c| style.color = c else style.unsupported = true;
            } else if (eqlIgnoreCase(prop, "background-color") or eqlIgnoreCase(prop, "background")) {
                const value = stripImportant(raw_value, &style.background_important);
                if (parseColorValue(value)) |c| style.background = c else style.unsupported = true;
            } else if (eqlIgnoreCase(prop, "font-size")) {
                const value = stripImportant(raw_value, &style.font_size_important);
                style.font_size_px = parseFontSize(value);
            } else if (eqlIgnoreCase(prop, "font-weight")) {
                const value = stripImportant(raw_value, &style.bold_important);
                style.bold = parseBold(value);
            }
        }
        start = end + 1;
    }
    return style;
}

fn isEmptyStyle(style: Style) bool {
    return style.color == null and style.background == null and style.font_size_px == null and style.bold == null and !style.unsupported;
}

fn isCssNameChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or
        (c >= '0' and c <= '9') or c == '-' or c == '_' or c >= 0x80;
}

/// Returns the end of the identifier at `start`, reading at most
/// MAX_ATTR_VALUE bytes.
fn readCssIdent(s: []const u8, start: usize) ?usize {
    if (start >= s.len) return null;
    const first = s[start];
    if (!((first >= 'a' and first <= 'z') or (first >= 'A' and first <= 'Z') or first == '-' or first == '_' or first >= 0x80)) return null;
    var end = start + 1;
    while (end < s.len and isCssNameChar(s[end]) and end - start < MAX_ATTR_VALUE) : (end += 1) {}
    return end;
}

/// Reads an identifier no longer than `max_len`.
fn readCssName(s: []const u8, start: usize, max_len: usize) ?[]const u8 {
    const end = readCssIdent(s, start) orelse return null;
    if (end - start > max_len) return null;
    return s[start..end];
}

const case_insensitive_attribute_names = [_][]const u8{
    "accept", "accept-charset", "align", "alink", "axis", "bgcolor", "charset", "checked", "clear", "codetype", "color", "compact", "declare", "defer", "dir", "direction", "disabled", "enctype", "face", "frame", "hreflang", "http-equiv", "lang", "language", "link", "media", "method", "multiple", "nohref", "noresize", "noshade", "nowrap", "readonly", "rel", "rev", "rules", "scope", "scrolling", "selected", "shape", "target", "text", "type", "valign", "valuetype", "vlink",
};

fn htmlAttributeValueIsCaseInsensitive(name: []const u8) bool {
    return indexOfIgnoreCase(&case_insensitive_attribute_names, name) != null;
}

/// Index of the `quote` that ends a string starting at `start`, or null if
/// there's a backslash first or no closing quote.
noinline fn closingQuote(s: []const u8, start: usize, quote: u8) ?usize {
    var i = start;
    while (i < s.len) : (i += 1) {
        if (s[i] == quote) return i;
        if (s[i] == '\\') return null;
    }
    return null;
}

fn parseAttributeSelector(compound: *CompoundSelector, s: []const u8, index: *usize) bool {
    if (compound.attr_count >= MAX_SELECTOR_ATTRS or s[index.*] != '[') return false;
    var i = skipSpaces(s, index.* + 1);
    var attr = SelectorAttr{};
    attr.name = readCssName(s, i, MAX_NAME) orelse return false;
    i = skipSpaces(s, i + attr.name.len);
    var case_insensitive = false;
    var force_sensitive = false;
    if (i < s.len and s[i] == ']') {
        i += 1;
    } else {
        if (i >= s.len) return false;
        if (i + 1 < s.len and s[i + 1] == '=') {
            attr.operator = switch (s[i]) {
                '~' => .includes,
                '|' => .dash,
                '^' => .prefix,
                '$' => .suffix,
                '*' => .substring,
                else => return false,
            };
            i += 2;
        } else if (s[i] == '=') {
            attr.operator = .equal;
            i += 1;
        } else return false;
        i = skipSpaces(s, i);
        if (i < s.len and (s[i] == '"' or s[i] == '\'')) {
            const quoted_start = i + 1;
            i = closingQuote(s, quoted_start, s[i]) orelse return false;
            attr.value = s[quoted_start..i];
            if (attr.value.len == 0 or attr.value.len > MAX_ATTR_VALUE) return false;
            i += 1;
        } else {
            attr.value = readCssName(s, i, MAX_ATTR_VALUE) orelse return false;
            i += attr.value.len;
        }
        i = skipSpaces(s, i);
        if (i < s.len and (s[i] == 'i' or s[i] == 'I' or s[i] == 's' or s[i] == 'S')) {
            case_insensitive = s[i] == 'i' or s[i] == 'I';
            force_sensitive = !case_insensitive;
            i = skipSpaces(s, i + 1);
        }
        if (i >= s.len or s[i] != ']') return false;
        i += 1;
    }
    attr.insensitive = case_insensitive or (!force_sensitive and htmlAttributeValueIsCaseInsensitive(attr.name));
    compound.attrs[compound.attr_count] = attr;
    compound.attr_count += 1;
    index.* = i;
    return true;
}

noinline fn parseCompoundSelector(s: []const u8, compound: *CompoundSelector) bool {
    compound.* = .{};
    if (s.len == 0) return false;
    var i: usize = 0;
    if (s[0] == '*') {
        i = 1;
    } else if (readCssIdent(s, 0)) |end| {
        if (end > MAX_NAME) return false;
        compound.tag = s[0..end];
        i = end;
    }
    // Every pass that doesn't return fills one of the id, class, attribute or
    // :root slots, and :root ends the loop, so there are at most this many.
    const max_items = 1 + MAX_SELECTOR_CLASSES + MAX_SELECTOR_ATTRS + 1;
    var items: usize = 0;
    while (i < s.len and items < max_items) : (items += 1) {
        if (s[i] == '#') {
            if (compound.id.len != 0) return false;
            compound.id = readCssName(s, i + 1, MAX_NAME) orelse return false;
            i += 1 + compound.id.len;
        } else if (s[i] == '.') {
            if (compound.class_count >= MAX_SELECTOR_CLASSES) return false;
            const class = readCssName(s, i + 1, MAX_NAME) orelse return false;
            compound.classes[compound.class_count] = class;
            compound.class_count += 1;
            i += 1 + class.len;
        } else if (s[i] == '[') {
            if (!parseAttributeSelector(compound, s, &i)) return false;
        } else if (i + 5 == s.len and eqlIgnoreCase(s[i..], ":root")) {
            compound.root = true;
            i = s.len;
        } else return false;
    }
    if (i < s.len) return false;
    return compound.tag.len != 0 or compound.id.len != 0 or compound.class_count != 0 or compound.attr_count != 0 or compound.root or s[0] == '*';
}

/// Scans to the next top-level `stop` byte (or the end), skipping quoted
/// strings and attribute brackets. Returns null on an unbalanced `]` or an
/// unterminated quote or bracket.
noinline fn scanTopLevel(s: []const u8, start: usize, comptime stop_on_space: bool) ?usize {
    var i = start;
    var bracket_depth: u8 = 0;
    var quote: u8 = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else if (c == '"' or c == '\'') quote = c else if (c == '[') bracket_depth +%= 1 else if (c == ']') {
            if (bracket_depth == 0) return null;
            bracket_depth -= 1;
        } else if (bracket_depth == 0 and (if (stop_on_space) isSpace(c) else c == ',')) break;
    }
    if (bracket_depth != 0 or quote != 0) return null;
    return i;
}

fn parseSelector(selector_in: []const u8, selector: *Selector) bool {
    const s = trim(selector_in);
    if (s.len == 0) return false;
    selector.part_count = 0;
    var i: usize = 0;
    // A local count rather than part_count, which lives in memory, so the
    // loop checker can see the bound.
    var count: usize = 0;
    while (i < s.len) : (count += 1) {
        if (count >= MAX_SELECTOR_PARTS) return false;
        i = skipSpaces(s, i);
        if (i >= s.len) return false;
        const start = i;
        i = scanTopLevel(s, i, true) orelse return false;
        if (!parseCompoundSelector(s[start..i], &selector.parts[count])) return false;
        selector.part_count = @intCast(count + 1);
    }
    return true;
}

fn selectorSpecificity(selector: *const Selector) u16 {
    var result: u16 = 0;
    for (selector.parts[0..selector.part_count]) |*part| {
        if (part.tag.len > 0) result += 1;
        if (part.id.len > 0) result += 100;
        result += @as(u16, part.class_count + part.attr_count + @intFromBool(part.root)) * 10;
    }
    return result;
}

fn mergeStyle(target: *Style, incoming: Style) void {
    if (incoming.color) |value| {
        target.color = value;
        target.color_important = incoming.color_important;
    }
    if (incoming.background) |value| {
        target.background = value;
        target.background_important = incoming.background_important;
    }
    if (incoming.font_size_px) |value| {
        target.font_size_px = value;
        target.font_size_important = incoming.font_size_important;
    }
    if (incoming.bold) |value| {
        target.bold = value;
        target.bold_important = incoming.bold_important;
    }
    target.unsupported = target.unsupported or incoming.unsupported;
}

fn nextSelectorItem(list: []const u8, start_in: usize, end_out: *usize) ?[]const u8 {
    var start = start_in;
    while (start < list.len and (isSpace(list[start]) or list[start] == ',')) start += 1;
    if (start >= list.len) return null;
    const i = scanTopLevel(list, start, false) orelse return null;
    end_out.* = if (i < list.len) i + 1 else i;
    return trim(list[start..i]);
}

/// Adds a rule for each selector in the list. Lists come from the input or,
/// when `copy_source` is set, from a temporary nested-selector buffer.
fn addRulesForList(rules: []Rule, count: *usize, selectors: []const u8, style: Style, forced_specificity: ?u16, copy_source: bool) void {
    if (isEmptyStyle(style)) return;
    var cursor: usize = 0;
    var steps: usize = 0;
    // A list longer than MAX_RULES stops here rather than overflowing the rule
    // table, matching the previous behaviour.
    while (cursor < selectors.len and steps < MAX_RULES) : (steps += 1) {
        var next: usize = cursor;
        var item = nextSelectorItem(selectors, cursor, &next) orelse @trap();
        if (count.* >= rules.len) @trap();
        if (copy_source) {
            const source = &rule_sources[count.*];
            @memcpy(source[0..item.len], item);
            item = source[0..item.len];
        }
        const rule = &rules[count.*];
        if (!parseSelector(item, &rule.selector)) @trap();
        rule.style = style;
        rule.specificity = forced_specificity orelse selectorSpecificity(&rule.selector);
        count.* += 1;
        cursor = next;
    }
}

fn selectorListMaxSpecificity(selectors: []const u8) u16 {
    var result: u16 = 0;
    var cursor: usize = 0;
    var steps: usize = 0;
    while (cursor < selectors.len and steps < MAX_RULES) : (steps += 1) {
        var next: usize = cursor;
        const item = nextSelectorItem(selectors, cursor, &next) orelse @trap();
        if (!parseSelector(item, &scratch_selector)) @trap();
        result = @max(result, selectorSpecificity(&scratch_selector));
        cursor = next;
    }
    return result;
}

/// Moves `i` from the `{` it points at to the matching `}`, skipping quoted
/// strings. Traps if there isn't one. It steps the caller's cursor rather
/// than returning a position: the callers' loops are bounded by fuel, but
/// with `i = close` LLVM compiles their other scans into shapes
/// wasm-bounded-loops rejects.
inline fn advanceToMatchingBrace(css: []const u8, i: *usize) void {
    var depth: usize = 1;
    var quote: u8 = 0;
    i.* += 1;
    while (i.* < css.len) : (i.* += 1) {
        const c = css[i.*];
        if (quote != 0) {
            if (c == '\\') i.* += 1 else if (c == quote) quote = 0;
        } else if (c == '"' or c == '\'') quote = c else if (c == '{') depth += 1 else if (c == '}') {
            depth -= 1;
            if (depth == 0) return;
        }
    }
    @trap();
}

fn appendSlice(buffer: []u8, length: *usize, value: []const u8) bool {
    if (length.* + value.len > buffer.len) return false;
    @memcpy(buffer[length.* .. length.* + value.len], value);
    length.* += value.len;
    return true;
}

/// Counts the `&`s in `child` outside quotes and attribute brackets. Out of
/// line so LLVM can't nest expandNestedSelector's second loop inside this
/// one's exit path, where it would reuse this loop's counter.
noinline fn countNestingSelectors(child: []const u8) usize {
    var ampersands: usize = 0;
    var quote: u8 = 0;
    var bracket_depth: u8 = 0;
    for (child) |c| {
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else if (c == '"' or c == '\'') quote = c else if (c == '[') bracket_depth +%= 1 else if (c == ']') bracket_depth -%= 1 else if (c == '&' and bracket_depth == 0) ampersands += 1;
    }
    return ampersands;
}

fn expandNestedSelector(buffer: []u8, length: *usize, parent: []const u8, child: []const u8) bool {
    const ampersands = countNestingSelectors(child);
    if (ampersands > 1) return false;
    if (ampersands == 0) {
        return appendSlice(buffer, length, parent) and appendSlice(buffer, length, " ") and appendSlice(buffer, length, child);
    }
    for (child, 0..) |c, i| {
        if (!appendSlice(buffer, length, if (c == '&') parent else child[i .. i + 1])) return false;
    }
    return true;
}

fn buildNestedSelectorList(parent_list: []const u8, child: []const u8, buffer: []u8) ?usize {
    var length: usize = 0;
    var cursor: usize = 0;
    var steps: usize = 0;
    while (cursor < parent_list.len and steps < MAX_RULES) : (steps += 1) {
        var next: usize = cursor;
        const parent = nextSelectorItem(parent_list, cursor, &next) orelse return null;
        if (length > 0 and !appendSlice(buffer, &length, ",")) return null;
        if (!expandNestedSelector(buffer, &length, parent, child)) return null;
        cursor = next;
    }
    return length;
}

fn processRuleBody(css: []const u8, selectors: []const u8, inherited_specificity: ?u16, rules: []Rule, count: *usize, depth: usize) void {
    const nested = inherited_specificity != null;
    var pending = Style{};
    var segment_start: usize = 0;
    var i: usize = 0;
    var quote: u8 = 0;
    var bracket_depth: u8 = 0;
    var paren_depth: u8 = 0;
    // Each pass advances `i` at least one byte; `fuel` is the bound the
    // checker can see once the brace scan is inlined.
    var fuel = css.len;
    while (i < css.len and fuel > 0) : ({
        i += 1;
        fuel -= 1;
    }) {
        const c = css[i];
        if (quote != 0) {
            if (c == '\\') i += 1 else if (c == quote) quote = 0;
            continue;
        }
        if (c == '"' or c == '\'') {
            quote = c;
            continue;
        }
        if (c == '[') bracket_depth +%= 1 else if (c == ']') bracket_depth -%= 1 else if (c == '(') paren_depth +%= 1 else if (c == ')') paren_depth -%= 1;
        if (bracket_depth != 0 or paren_depth != 0) continue;
        if (c == ';') {
            mergeStyle(&pending, parseStyleDecls(css[segment_start..i]));
            segment_start = i + 1;
            continue;
        }
        if (c != '{') continue;
        addRulesForList(rules, count, selectors, pending, inherited_specificity, nested);
        pending = Style{};
        const child_list = trim(css[segment_start..i]);
        if (child_list.len == 0 or child_list[0] == '@') @trap();
        const open = i;
        advanceToMatchingBrace(css, &i);
        const close = i;
        const actual_parent_max = selectorListMaxSpecificity(selectors);
        const parent_delta = if (inherited_specificity) |forced| forced -| actual_parent_max else 0;
        var child_cursor: usize = 0;
        var child_steps: usize = 0;
        while (child_cursor < child_list.len and child_steps < MAX_RULES) : (child_steps += 1) {
            var child_next: usize = child_cursor;
            const child = nextSelectorItem(child_list, child_cursor, &child_next) orelse @trap();
            var expanded: [MAX_SELECTOR_SOURCE]u8 = undefined;
            const expanded_len = buildNestedSelectorList(selectors, child, expanded[0..]) orelse @trap();
            const nested_specificity = selectorListMaxSpecificity(expanded[0..expanded_len]) + parent_delta;
            if (depth >= MAX_CSS_NESTING) @trap();
            processRuleBody(css[open + 1 .. close], expanded[0..expanded_len], nested_specificity, rules, count, depth + 1);
            child_cursor = child_next;
        }
        segment_start = close + 1;
    }
    if (fuel == 0 and i < css.len) @trap();
    // A backslash in a quoted string as the last byte skips past the end.
    if (i > css.len) @trap();
    const tail = trim(css[segment_start..]);
    if (tail.len > 0) mergeStyle(&pending, parseStyleDecls(tail));
    addRulesForList(rules, count, selectors, pending, inherited_specificity, nested);
}

noinline fn parseStylesheet(css: []const u8, rules: []Rule, count: *usize) void {
    var i: usize = 0;
    // Each pass consumes at least a `{` and its `}`; `fuel` is the bound the
    // checker can see.
    var fuel = css.len;
    defer if (fuel == 0 and i < css.len) @trap();
    while (i < css.len and fuel > 0) : (fuel -= 1) {
        while (i < css.len and isSpace(css[i])) i += 1;
        if (i >= css.len) return;
        if (css[i] == '@') @trap();
        const selector_start = i;
        var quote: u8 = 0;
        var bracket_depth: u8 = 0;
        while (i < css.len) : (i += 1) {
            const c = css[i];
            if (quote != 0) {
                if (c == quote) quote = 0;
            } else if (c == '"' or c == '\'') quote = c else if (c == '[') bracket_depth +%= 1 else if (c == ']') bracket_depth -%= 1 else if (c == '{' and bracket_depth == 0) break;
        }
        if (i >= css.len) @trap();
        const open = i;
        advanceToMatchingBrace(css, &i);
        const selectors = trim(css[selector_start..open]);
        processRuleBody(css[open + 1 .. i], selectors, null, rules, count, 0);
        i += 1;
    }
}

fn hasClass(class_attr: []const u8, name: []const u8) bool {
    var start: usize = 0;
    var in_class = false;
    // Runs one past the end so the last class is checked inside the loop.
    // With nothing after the loop, it still compiles to a shape
    // wasm-bounded-loops accepts once inlined.
    var i: usize = 0;
    while (i <= class_attr.len) : (i += 1) {
        if (i == class_attr.len or isSpace(class_attr[i])) {
            if (in_class and std.mem.eql(u8, class_attr[start..i], name)) return true;
            in_class = false;
        } else if (!in_class) {
            start = i;
            in_class = true;
        }
    }
    return false;
}

fn valueEqual(a: []const u8, b: []const u8, insensitive: bool) bool {
    return if (insensitive) eqlIgnoreCase(a, b) else std.mem.eql(u8, a, b);
}

fn attrValueMatches(actual: []const u8, expected: []const u8, op: AttrOperator, insensitive: bool) bool {
    if (op == .equal) return valueEqual(actual, expected, insensitive);
    if (op == .prefix) return actual.len >= expected.len and valueEqual(actual[0..expected.len], expected, insensitive);
    if (op == .suffix) return actual.len >= expected.len and valueEqual(actual[actual.len - expected.len ..], expected, insensitive);
    if (op == .dash) return valueEqual(actual, expected, insensitive) or
        (actual.len > expected.len and actual[expected.len] == '-' and valueEqual(actual[0..expected.len], expected, insensitive));
    var i: usize = 0;
    while (i + expected.len <= actual.len) : (i += 1) {
        if (valueEqual(actual[i .. i + expected.len], expected, insensitive)) {
            if (op == .substring) return true;
            if ((i == 0 or isSpace(actual[i - 1])) and (i + expected.len == actual.len or isSpace(actual[i + expected.len]))) return true;
        }
    }
    return false;
}

fn findElementAttr(el: *const Element, name: []const u8) ?[]const u8 {
    // Bounded by the constant rather than attrs.len (parseAttrs keeps it at
    // most MAX_ELEMENT_ATTRS): inlined, a loop over the slice compiles to a
    // countdown wasm-bounded-loops can't prove.
    for (0..MAX_ELEMENT_ATTRS) |j| {
        if (j >= el.attrs.len) return null;
        if (eqlIgnoreCase(el.attrs[j].name, name)) return el.attrs[j].value;
    }
    return null;
}

fn compoundMatches(part: *const CompoundSelector, el: *const Element) bool {
    if (part.tag.len > 0 and !eqlIgnoreCase(el.tag, part.tag)) return false;
    if (part.id.len > 0 and !std.mem.eql(u8, el.id, part.id)) return false;
    if (part.root and !el.is_root) return false;
    for (part.classes[0..part.class_count]) |class| {
        if (!hasClass(el.class_attr, class)) return false;
    }
    // Checked last to first: a countdown compiles to an exit test the loop
    // checker can see. The order doesn't change the result.
    var k: usize = part.attr_count;
    while (k > 0) {
        k -= 1;
        const wanted = &part.attrs[k];
        const actual = findElementAttr(el, wanted.name) orelse return false;
        if (wanted.operator != .present and !attrValueMatches(actual, wanted.value, wanted.operator, wanted.insensitive)) return false;
    }
    return true;
}

noinline fn selectorMatches(sel: *const Selector, el: *const Element, ancestors: []const Element) bool {
    var part_index: usize = sel.part_count - 1;
    if (!compoundMatches(&sel.parts[part_index], el)) return false;
    var ancestor_end = ancestors.len;
    while (part_index > 0) {
        part_index -= 1;
        while (true) {
            if (ancestor_end == 0) return false;
            ancestor_end -= 1;
            if (compoundMatches(&sel.parts[part_index], &ancestors[ancestor_end])) break;
        }
    }
    return true;
}

const channel_luminance: [256]f64 = blk: {
    @setEvalBranchQuota(100_000);
    var values: [256]f64 = undefined;
    for (0..256) |i| {
        const s = @as(f64, @floatFromInt(i)) / 255.0;
        values[i] = if (s <= 0.04045) s / 12.92 else std.math.pow(f64, (s + 0.055) / 1.055, 2.4);
    }
    break :blk values;
};

fn luminance(c: Color) f64 {
    return 0.2126 * channel_luminance[c.r] + 0.7152 * channel_luminance[c.g] + 0.0722 * channel_luminance[c.b];
}

fn contrastRatio(a: Color, b: Color) f64 {
    const la = luminance(a);
    const lb = luminance(b);
    const lighter = @max(la, lb);
    const darker = @min(la, lb);
    return (lighter + 0.05) / (darker + 0.05);
}

fn passesAA(fg: Color, bg: Color, font_size_px: f64, bold: bool) bool {
    const large = font_size_px >= 24.0 or (bold and font_size_px + 0.000001 >= (56.0 / 3.0));
    const threshold: f64 = if (large) 3.0 else 4.5;
    return contrastRatio(fg, bg) >= threshold;
}

/// Returns the index of the next `>` outside quotes, or the end of the input.
noinline fn findTagEnd(input: []const u8, start: usize) usize {
    var i = start;
    var quote: u8 = 0;
    while (i < input.len) : (i += 1) {
        const c = input[i];
        if (quote != 0) {
            if (c == quote) quote = 0;
        } else if (c == '"' or c == '\'') {
            quote = c;
        } else if (c == '>') {
            return i;
        }
    }
    return input.len;
}

const AttrScan = enum { tag_name, between, name, after_name, after_equals, quoted, unquoted };

fn addAttr(attrs: *Attrs, items: *[MAX_ELEMENT_ATTRS]Attr, name: []const u8, value: []const u8) void {
    if (eqlIgnoreCase(name, "id")) attrs.id = value;
    if (eqlIgnoreCase(name, "class")) attrs.class = value;
    if (eqlIgnoreCase(name, "style")) attrs.style = value;
    if (attrs.count >= MAX_ELEMENT_ATTRS) @trap();
    items[attrs.count] = .{ .name = name, .value = value };
    attrs.count += 1;
}

/// Reads the attributes after the tag name in one pass: the cursor steps one
/// byte at a time and `state` says where it is, instead of nested scans that
/// each move the cursor.
fn parseAttrs(tag_src: []const u8, items: *[MAX_ELEMENT_ATTRS]Attr) Attrs {
    var attrs = Attrs{};
    var state: AttrScan = .tag_name;
    var name_start: usize = 0;
    var name_end: usize = 0;
    var value_start: usize = 0;
    var quote: u8 = 0;
    scan: for (tag_src, 0..) |c, i| {
        switch (state) {
            .tag_name => if (isSpace(c) or c == '/') {
                state = .between;
            },
            .between => if (isNameChar(c)) {
                name_start = i;
                state = .name;
            } else if (!isSpace(c) and c != '/') break :scan,
            .name => if (!isNameChar(c)) {
                name_end = i;
                if (isSpace(c)) {
                    state = .after_name;
                } else if (c == '=') {
                    state = .after_equals;
                } else {
                    // An attribute with no value, then `/` or the end.
                    addAttr(&attrs, items, tag_src[name_start..name_end], "");
                    if (c != '/') break :scan;
                    state = .between;
                }
            },
            .after_name => if (c == '=') {
                state = .after_equals;
            } else if (!isSpace(c)) {
                addAttr(&attrs, items, tag_src[name_start..name_end], "");
                if (isNameChar(c)) {
                    name_start = i;
                    state = .name;
                } else if (c == '/') {
                    state = .between;
                } else break :scan;
            },
            .after_equals => if (c == '"' or c == '\'') {
                quote = c;
                value_start = i + 1;
                state = .quoted;
            } else if (c == '/') {
                addAttr(&attrs, items, tag_src[name_start..name_end], "");
                state = .between;
            } else if (!isSpace(c)) {
                value_start = i;
                state = .unquoted;
            },
            .quoted => if (c == quote) {
                addAttr(&attrs, items, tag_src[name_start..name_end], tag_src[value_start..i]);
                state = .between;
            },
            .unquoted => if (isSpace(c) or c == '/') {
                addAttr(&attrs, items, tag_src[name_start..name_end], tag_src[value_start..i]);
                state = .between;
            },
        }
    } else switch (state) {
        .tag_name, .between => {},
        .name => addAttr(&attrs, items, tag_src[name_start..], ""),
        .after_name, .after_equals => addAttr(&attrs, items, tag_src[name_start..name_end], ""),
        .quoted, .unquoted => addAttr(&attrs, items, tag_src[name_start..name_end], tag_src[value_start..]),
    }
    return attrs;
}

/// Picks `incoming` if it wins the cascade against the current winner.
fn cascadeWins(incoming_important: bool, specificity: u16, important: *bool, best_specificity: *i32) bool {
    if ((incoming_important and !important.*) or
        (incoming_important == important.* and @as(i32, specificity) >= best_specificity.*))
    {
        important.* = incoming_important;
        best_specificity.* = specificity;
        return true;
    }
    return false;
}

noinline fn parseOpenElement(tag_src: []const u8, parent: *const Element, ancestors: []const Element, rules: []const Rule) Element {
    var el = parent.*;
    el.is_root = ancestors.len == 1;
    const attr_items = &element_attrs[ancestors.len];
    const attrs = parseAttrs(tag_src, attr_items);
    // Tag names are truncated to MAX_NAME bytes.
    var tag_end: usize = 0;
    while (tag_end < tag_src.len and !isSpace(tag_src[tag_end]) and tag_src[tag_end] != '/' and tag_end < MAX_NAME) tag_end += 1;
    if (tag_end == 0) @trap();
    if (attrs.id.len > MAX_NAME) @trap();
    el.tag = tag_src[0..tag_end];
    el.id = attrs.id;
    el.class_attr = attrs.class;
    el.attrs = attr_items[0..attrs.count];
    el.suppress_text = eqlIgnoreCase(el.tag, "script") or eqlIgnoreCase(el.tag, "style");

    var color_specificity: i32 = -1;
    var background_specificity: i32 = -1;
    var font_size_specificity: i32 = -1;
    var bold_specificity: i32 = -1;
    var color_important = false;
    var background_important = false;
    var font_size_important = false;
    var bold_important = false;
    for (rules) |*rule| {
        if (!selectorMatches(&rule.selector, &el, ancestors)) continue;
        const style = &rule.style;
        if (style.unsupported) @trap();
        if (style.color) |color| {
            if (cascadeWins(style.color_important, rule.specificity, &color_important, &color_specificity)) el.color = color;
        }
        if (style.background) |background| {
            if (cascadeWins(style.background_important, rule.specificity, &background_important, &background_specificity)) el.background = background;
        }
        if (style.font_size_px) |font_size_px| {
            if (cascadeWins(style.font_size_important, rule.specificity, &font_size_important, &font_size_specificity)) el.font_size_px = font_size_px;
        }
        if (style.bold) |bold| {
            if (cascadeWins(style.bold_important, rule.specificity, &bold_important, &bold_specificity)) el.bold = bold;
        }
    }
    const inline_style = parseStyleDecls(attrs.style);
    if (inline_style.unsupported) @trap();
    if (inline_style.color) |color| {
        if (inline_style.color_important or !color_important) el.color = color;
    }
    if (inline_style.background) |background| {
        if (inline_style.background_important or !background_important) el.background = background;
    }
    if (inline_style.font_size_px) |font_size_px| {
        if (inline_style.font_size_important or !font_size_important) el.font_size_px = font_size_px;
    }
    if (inline_style.bold) |bold| {
        if (inline_style.bold_important or !bold_important) el.bold = bold;
    }
    return el;
}

const void_elements = [_][]const u8{ "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr" };

fn isVoidElement(tag: []const u8) bool {
    return indexOfIgnoreCase(&void_elements, tag) != null;
}

const StyleElementEnd = struct {
    /// Where the `</style>` starts, which is where the content ends.
    content_end: usize,
    /// Just past the `</style>`.
    end: usize,
};

/// Finds the `</style>` that closes a style element whose content starts at
/// `start`. Traps if it isn't closed. Out of line so its scan keeps its own
/// cursor; the callers' loops are bounded by fuel.
noinline fn styleElementEnd(input: []const u8, start: usize) StyleElementEnd {
    const name = "style";
    var i = start;
    while (i < input.len) : (i += 1) {
        // Too little input left for `</style>`: unclosed.
        if (input.len - i < name.len + 3) @trap();
        if (input[i] != '<' or input[i + 1] != '/') continue;
        if (!eqlIgnoreCase(input[i + 2 .. i + 2 + name.len], name)) continue;
        const p = skipSpaces(input, i + 2 + name.len);
        if (p < input.len and input[p] == '>') break;
    } else @trap();
    const content_end = i;
    const close_end = findTagEnd(input, i + 2);
    if (close_end >= input.len) @trap();
    return .{ .content_end = content_end, .end = close_end + 1 };
}

noinline fn collectStylesheets(input: []const u8, rules: []Rule, count: *usize) void {
    var i: usize = 0;
    // As in validateContrast: each pass advances `i`, so `fuel` is only a
    // bound the checker can see.
    var fuel = input.len;
    defer if (fuel == 0 and i < input.len) @trap();
    while (i < input.len and fuel > 0) : (fuel -= 1) {
        if (input[i] != '<') {
            i += 1;
            continue;
        }
        const tag_end = findTagEnd(input, i + 1);
        if (tag_end >= input.len) return;
        const tag_src = trim(input[i + 1 .. tag_end]);
        i = tag_end + 1;
        if (tag_src.len == 0 or tag_src[0] == '/' or tag_src[0] == '!' or tag_src[0] == '?') continue;
        var name_end: usize = 0;
        while (name_end < tag_src.len and isNameChar(tag_src[name_end]) and name_end < MAX_NAME) name_end += 1;
        if (!eqlIgnoreCase(tag_src[0..name_end], "style")) continue;
        const style_end = styleElementEnd(input, i);
        parseStylesheet(input[i..style_end.content_end], rules, count);
        i = style_end.end;
    }
}

/// Returns the stack depth after the closing tag `close_src`: the depth of the
/// nearest open element with that name, or the current depth if none.
/// Out of line so its loops get their own locals and leave by returning.
noinline fn closeElement(stack: []const Element, close_src: []const u8) usize {
    const close_name = close_src[0..closingNameLen(close_src)];
    var search = stack.len;
    while (search > 1) {
        search -= 1;
        if (eqlIgnoreCase(stack[search].tag, close_name)) return search;
    }
    return stack.len;
}

/// Length of the tag name at the start of a closing tag. Separate from
/// closeElement so LLVM can't share locals between the two loops.
noinline fn closingNameLen(close_src: []const u8) usize {
    var close_len: usize = 0;
    // Closing tag names trap once they weigh more than MAX_NAME * 2,
    // counting odd bytes twice.
    var close_steps: usize = 0;
    while (close_len < close_src.len and isNameChar(close_src[close_len])) : (close_len += 1) {
        if (close_steps >= MAX_NAME * 2) @trap();
        close_steps += 1 + (close_src[close_len] & 1);
    }
    return close_len;
}

noinline fn validateContrast(input: []const u8, rules: []Rule) void {
    var rule_count: usize = 0;
    collectStylesheets(input, rules, &rule_count);
    const stack = &element_stack;
    var depth: usize = 1;
    stack[0] = .{};

    var i: usize = 0;
    // Every pass moves `i` forward at least one byte, so `fuel` never runs out
    // first. It gives wasm-bounded-loops a counter that only counts down: `i`
    // itself moves in steps the checker can't follow once the inner scans are
    // inlined.
    var fuel = input.len;
    defer if (fuel == 0 and i < input.len) @trap();
    while (i < input.len and fuel > 0) : (fuel -= 1) {
        if (input[i] != '<') {
            const start = i;
            while (i < input.len and input[i] != '<') i += 1;
            const current = &stack[depth - 1];
            if (!current.suppress_text and hasVisibleText(input[start..i]) and !passesAA(current.color, current.background, current.font_size_px, current.bold)) @trap();
            continue;
        }

        if (std.mem.startsWith(u8, input[i..], "<!--")) {
            i += 4;
            while (i + 3 <= input.len and !(input[i] == '-' and input[i + 1] == '-' and input[i + 2] == '>')) i += 1;
            if (i + 3 > input.len) break;
            i += 3;
            continue;
        }

        const tag_end = findTagEnd(input, i + 1);
        if (tag_end >= input.len) break;
        const tag_src = trim(input[i + 1 .. tag_end]);
        i = tag_end + 1;
        if (tag_src.len == 0 or tag_src[0] == '!' or tag_src[0] == '?') continue;

        if (tag_src[0] == '/') {
            depth = closeElement(stack[0..depth], trim(tag_src[1..]));
            continue;
        }

        const el = parseOpenElement(tag_src, &stack[depth - 1], stack[0..depth], rules[0..rule_count]);

        if (eqlIgnoreCase(el.tag, "style")) {
            i = styleElementEnd(input, i).end;
            continue;
        }

        if (!isVoidElement(el.tag)) {
            if (depth >= stack.len) @trap();
            stack[depth] = el;
            depth += 1;
        }
    }
}

fn renderChecked(input: []const u8, out: []u8) usize {
    if (input.len > out.len) @trap();
    validateContrast(input, rules_buf[0..]);
    @memcpy(out[0..input.len], input);
    return input.len;
}

fn renderImpl(input_size_in: u32) u32 {
    const input_size = @min(@as(usize, @intCast(input_size_in)), INPUT_CAP);
    return @as(u32, @intCast(renderChecked(input_buf[0..input_size], output_buf[0..])));
}

export fn render(input_size_in: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    return .{
        .output_size = renderImpl(input_size_in),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

test "passes inline AA contrast and returns input unchanged" {
    const html = "<p style=\"color:#111;background:#fff\">Readable</p>";
    var out: [128]u8 = undefined;
    const len = renderChecked(html, out[0..]);
    try std.testing.expectEqualStrings(html, out[0..len]);
}

test "passes stylesheet rule before content" {
    const html = "<style>.ok{color:#111;background:white}</style><p class=\"ok\">Readable</p>";
    var out: [128]u8 = undefined;
    const len = renderChecked(html, out[0..]);
    try std.testing.expectEqualStrings(html, out[0..len]);
}

test "stylesheet cascade applies regardless of style element position" {
    const html = "<p>Readable</p><style>p{color:#111;background:#fff}</style>";
    var out: [128]u8 = undefined;
    const len = renderChecked(html, out[0..]);
    try std.testing.expectEqualStrings(html, out[0..len]);
}

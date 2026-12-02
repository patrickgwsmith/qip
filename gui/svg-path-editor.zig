const std = @import("std");

// This editor deliberately uses fixed storage. The input is also the retained
// source document: events change the parsed path records, and render is the
// only operation which publishes those changes.
//
// Coordinate spaces:
// - local: the user space of one <path> element's `d` attribute.
// - surface: the host's 800x600 pointer space at 100% zoom. Path.transform maps
//   local to surface, including the root viewBox and every ancestor transform.
// - screen: surface after the editor's zoom and pan (`view`). Pointer events and
//   the overlay use screen coordinates.
const INPUT_CAP: usize = 1024 * 1024;
const OUTPUT_CAP: usize = 4 * 1024 * 1024;
const MAX_PATHS: usize = 256;
const MAX_ANCHORS: usize = 4096;
const MAX_DEPTH: usize = 64;
const SURFACE_W: f64 = 800;
const SURFACE_H: f64 = 600;
const EPS2: f64 = 0.000001;
const CURVE_STEPS: usize = 24;
const ANCHOR_HIT2: f64 = 49;
const HANDLE_HIT2: f64 = 36;
const STROKE_HIT2: f64 = 36;
const MIN_ZOOM: f64 = 0.125;
const MAX_ZOOM: f64 = 64;
const ZOOM_STEP: f64 = 1.25;

const Point = struct {
    x: f64 = 0,
    y: f64 = 0,

    fn add(a: Point, b: Point) Point {
        return .{ .x = a.x + b.x, .y = a.y + b.y };
    }
    fn sub(a: Point, b: Point) Point {
        return .{ .x = a.x - b.x, .y = a.y - b.y };
    }
    fn scale(a: Point, k: f64) Point {
        return .{ .x = a.x * k, .y = a.y * k };
    }
    fn lerp(a: Point, b: Point, t: f64) Point {
        return .{ .x = a.x + (b.x - a.x) * t, .y = a.y + (b.y - a.y) * t };
    }
    fn len(a: Point) f64 {
        return @sqrt(a.x * a.x + a.y * a.y);
    }
};
const Matrix = struct {
    a: f64 = 1,
    b: f64 = 0,
    c: f64 = 0,
    d: f64 = 1,
    e: f64 = 0,
    f: f64 = 0,

    fn mul(l: Matrix, r: Matrix) Matrix {
        return .{
            .a = l.a * r.a + l.c * r.b,
            .b = l.b * r.a + l.d * r.b,
            .c = l.a * r.c + l.c * r.d,
            .d = l.b * r.c + l.d * r.d,
            .e = l.a * r.e + l.c * r.f + l.e,
            .f = l.b * r.e + l.d * r.f + l.f,
        };
    }
    fn map(m: Matrix, p: Point) Point {
        return .{ .x = m.a * p.x + m.c * p.y + m.e, .y = m.b * p.x + m.d * p.y + m.f };
    }
    fn mapVector(m: Matrix, p: Point) Point {
        return .{ .x = m.a * p.x + m.c * p.y, .y = m.b * p.x + m.d * p.y };
    }
    fn inverse(m: Matrix) ?Matrix {
        const det = m.a * m.d - m.b * m.c;
        if (@abs(det) < 0.000000001) return null;
        return .{
            .a = m.d / det,
            .b = -m.b / det,
            .c = -m.c / det,
            .d = m.a / det,
            .e = (m.c * m.f - m.d * m.e) / det,
            .f = (m.b * m.e - m.a * m.f) / det,
        };
    }
    fn isIdentity(m: Matrix) bool {
        return m.a == 1 and m.b == 0 and m.c == 0 and m.d == 1 and m.e == 0 and m.f == 0;
    }
};

const Seg = enum(u8) { move, line, cubic };
const Anchor = struct {
    p: Point = .{},
    hin: Point = .{},
    hout: Point = .{},
    seg: Seg = .move,
    subpath_start: bool = false,
    closes: bool = false,
};
const Path = struct {
    element_start: u32 = 0,
    element_end: u32 = 0,
    d_start: u32 = 0,
    d_end: u32 = 0,
    anchor_start: u16 = 0,
    anchor_count: u16 = 0,
    transform: Matrix = .{},
    inverse: Matrix = .{},
    editable: bool = false,
    modified: bool = false,
    deleted: bool = false,
    is_new: bool = false,
    filled: bool = true,
};
// Tools follow Illustrator: Selection (V) picks whole paths, Direct Selection
// (A) picks anchors, handles and segments, and Pen (P) draws.
const EditorMode = enum { selection, direct, pen };
const InteractionMode = enum {
    idle,
    drag_selection,
    drag_in_handle,
    drag_out_handle,
    marquee,
    // Pen: pulling mirrored handles from a new anchor.
    drag_pen_handle,
    // Pen: closing on the subpath's first anchor.
    drag_pen_close,
    // Pen: pulling only the out handle of the last anchor.
    drag_pen_last,
    // Alt on an anchor: drag pulls new smooth handles, a click toggles.
    convert_anchor,
    // Direct Selection on a curved segment: drag bends it.
    reshape,
    pan,
};
const Selection = struct {
    paths: [MAX_PATHS]bool = [_]bool{false} ** MAX_PATHS,
    anchors: [MAX_ANCHORS]bool = [_]bool{false} ** MAX_ANCHORS,

    fn clear(self: *Selection) void {
        @memset(&self.paths, false);
        @memset(&self.anchors, false);
    }
};
const Skip = struct { start: u32 = 0, end: u32 = 0 };
const StackEntry = struct { name_start: u32 = 0, name_end: u32 = 0, matrix: Matrix = .{}, start: u32 = 0, overlay: bool = false, supported: bool = true, filled: bool = true, path_index: i16 = -1 };

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;
var paths: [MAX_PATHS]Path = [_]Path{.{}} ** MAX_PATHS;
var anchors: [MAX_ANCHORS]Anchor = [_]Anchor{.{}} ** MAX_ANCHORS;
var skips: [MAX_PATHS + 4]Skip = [_]Skip{.{}} ** (MAX_PATHS + 4);
var path_count: usize = 0;
var anchor_count: usize = 0;
var skip_count: usize = 0;
var source_len: usize = 0;
var root_close: usize = 0;
var root_tag_end: usize = 0;
var root_width: ?Attr = null;
var root_height: ?Attr = null;
var root_viewbox: ?Attr = null;
var root_self_closing = false;
var root_slash: usize = 0;
// Root user space to surface. New paths are written in root user space.
var root_matrix: Matrix = .{};
var root_inverse: Matrix = .{};
var root_supported = true;
var initialized = false;
var updating = false;
var begun_at: i64 = 0;
var committed_at: i64 = 0;
var editor_mode: EditorMode = .direct;
var selection = Selection{};
var edited_path: ?usize = null;
var primary_down = false;
var middle_down = false;
var alt_down = false;
var shift_down = false;
var space_down = false;
var command_down = false;
var interaction_mode: InteractionMode = .idle;
var pan_with_middle = false;
var drag_path: i32 = -1;
var drag_anchor: i32 = -1;
var drag_checkpointed = false;
var drag_moved = false;
// Screen position of the press, and the screen offset already applied, so a
// Shift-drag can be constrained from where it started.
var drag_origin: Point = .{};
var drag_applied: Point = .{};
var reshape_hit: ?SegmentHit = null;
var last_pointer: Point = .{};
var hover: ?Point = null;
var marquee_start: Point = .{};
var marquee_end: Point = .{};
var draft_path: i32 = -1;
var editing = true;
// Surface to screen: uniform zoom and pan.
var view: Matrix = .{};

// Keep separate arrays. The optimizer can merge equal constants and replace
// one metadata function with a call. Static hosts require a direct pointer.
var input_svg_mime = "image/svg+xml".*;
var output_svg_mime = "image/svg+xml".*;
export fn input_ptr() i32 {
    return @intCast(@intFromPtr(&input_buf));
}
export fn input_utf8_cap() i32 {
    return INPUT_CAP;
}
export fn output_utf8_cap() i32 {
    return OUTPUT_CAP;
}
export fn failure_modes_per_input_offset() i32 {
    return 3;
}
export fn input_content_type_ptr() i32 {
    return @intCast(@intFromPtr(&input_svg_mime));
}
export fn input_content_type_size() i32 {
    return input_svg_mime.len;
}
export fn output_content_type_ptr() i32 {
    return @intCast(@intFromPtr(&output_svg_mime));
}
export fn output_content_type_size() i32 {
    return output_svg_mime.len;
}
export fn uniform_set_editing(value: u32) u32 {
    editing = value != 0;
    return @intFromBool(editing);
}

fn failure(offset: usize, mode: u32) u64 {
    return (@as(u64, 1) << 63) | @as(u64, @intCast(offset * 3 + mode));
}
fn success(len: usize) u64 {
    return (@as(u64, @intCast(@intFromPtr(&output_buf))) << 32) | @as(u64, @intCast(len));
}

export fn render(input_size: u32) u64 {
    if (updating) @trap();
    if (!initialized) {
        if (input_size > INPUT_CAP) @trap();
        if (initDocument(input_size)) |bad| return failure(bad.offset, bad.mode);
        initialized = true;
    } else if (input_size != 0) @trap();
    const n = writeDocument() orelse @trap();
    return success(n);
}

export fn begin_update_at(now_ms: i64) void {
    if (!initialized or updating or now_ms <= 0 or now_ms <= committed_at) @trap();
    updating = true;
    begun_at = now_ms;
}
export fn finish_update() i64 {
    if (!updating) @trap();
    updating = false;
    committed_at = begun_at;
    return begun_at;
}

const ParseFailure = struct { offset: usize, mode: u32 };

fn resetState() void {
    path_count = 0;
    anchor_count = 0;
    skip_count = 0;
    root_close = 0;
    root_tag_end = 0;
    root_width = null;
    root_height = null;
    root_viewbox = null;
    root_self_closing = false;
    root_slash = 0;
    root_matrix = .{};
    root_inverse = .{};
    root_supported = true;
    editor_mode = .direct;
    selection.clear();
    edited_path = null;
    primary_down = false;
    middle_down = false;
    alt_down = false;
    shift_down = false;
    space_down = false;
    command_down = false;
    interaction_mode = .idle;
    drag_path = -1;
    drag_anchor = -1;
    drag_checkpointed = false;
    drag_moved = false;
    reshape_hit = null;
    hover = null;
    draft_path = -1;
    view = .{};
    history.reset();
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}
fn isName(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == ':' or c == '.';
}
fn eqlName(src: []const u8, a: usize, b: usize, name: []const u8) bool {
    return std.mem.eql(u8, src[a..b], name);
}
// Paths inside these elements are not drawn where they are declared.
fn isNonRenderingContainer(name: []const u8) bool {
    const names = [_][]const u8{ "defs", "clipPath", "mask", "symbol", "marker", "pattern" };
    for (names) |n| if (std.mem.eql(u8, name, n)) return true;
    return false;
}

fn initDocument(n: usize) ?ParseFailure {
    resetState();
    source_len = n;
    var nonspace = false;
    for (input_buf[0..n]) |c| if (!isSpace(c)) {
        nonspace = true;
        break;
    };
    if (!nonspace) {
        source_len = 0;
        return null;
    }
    const src = input_buf[0..n];
    var stack: [MAX_DEPTH]StackEntry = [_]StackEntry{.{}} ** MAX_DEPTH;
    var depth: usize = 0;
    var i: usize = 0;
    var saw_root = false;
    while (i < n) {
        if (src[i] != '<') {
            if (saw_root and depth == 0 and !isSpace(src[i])) return .{ .offset = i, .mode = 0 };
            i += 1;
            continue;
        }
        if (i + 4 <= n and std.mem.eql(u8, src[i .. i + 4], "<!--")) {
            const end = findSeq(src, i + 4, "-->") orelse return .{ .offset = n, .mode = 0 };
            i = end + 3;
            continue;
        }
        if (i + 2 <= n and src[i + 1] == '?') {
            const end = findSeq(src, i + 2, "?>") orelse return .{ .offset = n, .mode = 0 };
            i = end + 2;
            continue;
        }
        if (i + 9 <= n and std.mem.eql(u8, src[i .. i + 9], "<![CDATA[")) {
            const end = findSeq(src, i + 9, "]]>") orelse return .{ .offset = n, .mode = 0 };
            i = end + 3;
            continue;
        }
        if (i + 2 <= n and src[i + 1] == '!') {
            const end = findTagEnd(src, i + 2) orelse return .{ .offset = n, .mode = 0 };
            i = end + 1;
            continue;
        }
        if (i + 2 <= n and src[i + 1] == '/') {
            var p = i + 2;
            while (p < n and isSpace(src[p])) : (p += 1) {}
            const ns = p;
            while (p < n and isName(src[p])) : (p += 1) {}
            const ne = p;
            while (p < n and isSpace(src[p])) : (p += 1) {}
            if (ns == ne or p >= n or src[p] != '>' or depth == 0) return .{ .offset = i, .mode = 0 };
            const top = stack[depth - 1];
            if (!std.mem.eql(u8, src[ns..ne], src[top.name_start..top.name_end])) return .{ .offset = ns, .mode = 0 };
            depth -= 1;
            if (top.path_index >= 0) paths[@intCast(top.path_index)].element_end = @intCast(p + 1);
            if (top.overlay) addSkip(top.start, p + 1) orelse return .{ .offset = i, .mode = 2 };
            if (depth == 0) root_close = i;
            i = p + 1;
            continue;
        }
        var p = i + 1;
        while (p < n and isSpace(src[p])) : (p += 1) {}
        const ns = p;
        while (p < n and isName(src[p])) : (p += 1) {}
        const ne = p;
        if (ns == ne) return .{ .offset = i, .mode = 0 };
        const end = findTagEnd(src, p) orelse return .{ .offset = n, .mode = 0 };
        var q = end;
        while (q > p and isSpace(src[q - 1])) : (q -= 1) {}
        const self_close = q > p and src[q - 1] == '/';
        if (saw_root and depth == 0) return .{ .offset = i, .mode = 0 };
        const parent_matrix = if (depth == 0) Matrix{} else stack[depth - 1].matrix;
        var supported = depth == 0 or stack[depth - 1].supported;
        var filled = depth == 0 or stack[depth - 1].filled;
        if (fillValue(src, p, end)) |fill| filled = !std.mem.eql(u8, fill, "none");
        var local = Matrix{};
        if (findAttr(src, p, end, "transform")) |ta| {
            local = parseTransform(src[ta.value_start..ta.value_end]) orelse bad: {
                supported = false;
                break :bad Matrix{};
            };
        }
        if (findAttr(src, p, end, "style")) |style_attr| {
            if (std.mem.indexOf(u8, src[style_attr.value_start..style_attr.value_end], "transform") != null) supported = false;
        }
        if (eqlName(src, ns, ne, "svg")) {
            local = (svgViewport(src, p, end, depth == 0) orelse bad: {
                supported = false;
                break :bad Matrix{};
            }).mul(local);
        }
        if (isNonRenderingContainer(src[ns..ne])) supported = false;
        const matrix = parent_matrix.mul(local);
        const overlay = attrEquals(src, p, end, "data-qip-editor-overlay", "true");
        if (!saw_root) {
            if (!eqlName(src, ns, ne, "svg")) return .{ .offset = ns, .mode = 1 };
            saw_root = true;
            root_tag_end = end;
            root_width = findAttr(src, p, end, "width");
            root_height = findAttr(src, p, end, "height");
            root_viewbox = findAttr(src, p, end, "viewBox");
            root_supported = supported;
            if (supported) {
                root_matrix = matrix;
                root_inverse = matrix.inverse() orelse inv: {
                    root_supported = false;
                    break :inv Matrix{};
                };
            }
            if (self_close) {
                root_self_closing = true;
                root_slash = q - 1;
                root_close = end + 1;
            }
        }
        var opened_path: i16 = -1;
        if (eqlName(src, ns, ne, "path") and !overlay and !ancestorOverlay(stack[0..depth])) {
            const before_path = path_count;
            scanPath(src, i, end + 1, p, end, matrix, supported, filled) catch |err| return .{ .offset = i, .mode = if (err == error.Limit) 2 else 0 };
            if (path_count != before_path) opened_path = @intCast(before_path);
        }
        if (!self_close) {
            if (depth >= MAX_DEPTH) return .{ .offset = i, .mode = 2 };
            stack[depth] = .{ .name_start = @intCast(ns), .name_end = @intCast(ne), .matrix = matrix, .start = @intCast(i), .overlay = overlay or ancestorOverlay(stack[0..depth]), .supported = supported, .filled = filled, .path_index = opened_path };
            depth += 1;
        } else if (overlay or ancestorOverlay(stack[0..depth])) addSkip(i, end + 1) orelse return .{ .offset = i, .mode = 2 };
        i = end + 1;
    }
    if (!saw_root) return .{ .offset = n, .mode = 1 };
    if (depth != 0 or root_close == 0) return .{ .offset = n, .mode = 0 };
    return null;
}

fn ancestorOverlay(s: []const StackEntry) bool {
    for (s) |v| if (v.overlay) return true;
    return false;
}
fn findSeq(s: []const u8, from: usize, needle: []const u8) ?usize {
    return std.mem.indexOfPos(u8, s, from, needle);
}
fn findTagEnd(s: []const u8, from: usize) ?usize {
    var quote: u8 = 0;
    var i = from;
    while (i < s.len) : (i += 1) {
        if (quote != 0) {
            if (s[i] == quote) quote = 0;
        } else if (s[i] == '\'' or s[i] == '"') quote = s[i] else if (s[i] == '>') return i;
    }
    return null;
}
fn addSkip(a: usize, b: usize) ?void {
    if (skip_count >= skips.len) return null;
    skips[skip_count] = .{ .start = @intCast(a), .end = @intCast(b) };
    skip_count += 1;
}

const Attr = struct { value_start: usize, value_end: usize };
fn findAttr(s: []const u8, from: usize, end: usize, wanted: []const u8) ?Attr {
    var i = from;
    while (i < end) {
        while (i < end and (isSpace(s[i]) or s[i] == '/')) : (i += 1) {}
        const a = i;
        while (i < end and isName(s[i])) : (i += 1) {}
        if (a == i) {
            i += 1;
            continue;
        }
        const b = i;
        while (i < end and isSpace(s[i])) : (i += 1) {}
        if (i >= end or s[i] != '=') continue;
        i += 1;
        while (i < end and isSpace(s[i])) : (i += 1) {}
        if (i >= end or (s[i] != '\'' and s[i] != '"')) continue;
        const quote = s[i];
        i += 1;
        const vs = i;
        while (i < end and s[i] != quote) : (i += 1) {}
        if (i >= end) return null;
        if (std.mem.eql(u8, s[a..b], wanted)) return .{ .value_start = vs, .value_end = i };
        i += 1;
    }
    return null;
}
fn attrEquals(s: []const u8, from: usize, end: usize, name: []const u8, value: []const u8) bool {
    const a = findAttr(s, from, end, name) orelse return false;
    return std.mem.eql(u8, s[a.value_start..a.value_end], value);
}
// The element's own fill, from `style` (which wins) or the presentation attribute.
fn fillValue(s: []const u8, from: usize, end: usize) ?[]const u8 {
    if (findAttr(s, from, end, "style")) |style| {
        var it = std.mem.splitScalar(u8, s[style.value_start..style.value_end], ';');
        var found: ?[]const u8 = null;
        while (it.next()) |decl| {
            const colon = std.mem.indexOfScalar(u8, decl, ':') orelse continue;
            if (!std.mem.eql(u8, std.mem.trim(u8, decl[0..colon], " \t\r\n"), "fill")) continue;
            found = std.mem.trim(u8, decl[colon + 1 ..], " \t\r\n");
        }
        if (found) |v| return v;
    }
    const fill = findAttr(s, from, end, "fill") orelse return null;
    return std.mem.trim(u8, s[fill.value_start..fill.value_end], " \t\r\n");
}

fn attrNumber(s: []const u8, from: usize, end: usize, name: []const u8) ?f64 {
    const a = findAttr(s, from, end, name) orelse return null;
    const value = s[a.value_start..a.value_end];
    var i: usize = 0;
    const number = parseNumber(value, &i) orelse return null;
    while (i < value.len and isSpace(value[i])) : (i += 1) {}
    if (i != value.len) return null;
    return number;
}
fn attrNumberOr(s: []const u8, from: usize, end: usize, name: []const u8, fallback: f64) ?f64 {
    if (findAttr(s, from, end, name) == null) return fallback;
    return attrNumber(s, from, end, name);
}

const AspectRatio = struct { align_x: f64 = 0.5, align_y: f64 = 0.5, none: bool = false, slice: bool = false };
fn parseAspectRatio(raw_value: []const u8) ?AspectRatio {
    var it = std.mem.tokenizeAny(u8, raw_value, " \t\r\n");
    var r = AspectRatio{};
    var word = it.next() orelse return r;
    if (std.mem.eql(u8, word, "defer")) word = it.next() orelse return null;
    if (std.mem.eql(u8, word, "none")) {
        r.none = true;
    } else {
        if (word.len != 8 or word[0] != 'x' or word[4] != 'Y') return null;
        r.align_x = alignFraction(word[1..4]) orelse return null;
        r.align_y = alignFraction(word[5..8]) orelse return null;
    }
    if (it.next()) |mode| {
        if (std.mem.eql(u8, mode, "slice")) r.slice = true else if (!std.mem.eql(u8, mode, "meet")) return null;
    }
    if (it.next() != null) return null;
    return r;
}
fn alignFraction(s: []const u8) ?f64 {
    if (std.mem.eql(u8, s, "Min")) return 0;
    if (std.mem.eql(u8, s, "Mid")) return 0.5;
    if (std.mem.eql(u8, s, "Max")) return 1;
    return null;
}

// The root viewport is always the host's 800x600 surface while editing.
fn svgViewport(s: []const u8, from: usize, end: usize, root: bool) ?Matrix {
    const x = attrNumberOr(s, from, end, "x", 0) orelse return null;
    const y = attrNumberOr(s, from, end, "y", 0) orelse return null;
    const ox0: f64 = if (root) 0 else x;
    const oy0: f64 = if (root) 0 else y;
    const vb = findAttr(s, from, end, "viewBox") orelse return Matrix{ .e = ox0, .f = oy0 };
    const value = s[vb.value_start..vb.value_end];
    var i: usize = 0;
    const min_x = parseNumber(value, &i) orelse return null;
    const min_y = parseNumber(value, &i) orelse return null;
    const vb_w = parseNumber(value, &i) orelse return null;
    const vb_h = parseNumber(value, &i) orelse return null;
    skipCommaSpace(value, &i);
    if (i != value.len or vb_w <= 0 or vb_h <= 0) return null;
    const width = if (root) SURFACE_W else (attrNumberOr(s, from, end, "width", vb_w) orelse return null);
    const height = if (root) SURFACE_H else (attrNumberOr(s, from, end, "height", vb_h) orelse return null);
    if (width <= 0 or height <= 0) return null;
    var ar = AspectRatio{};
    if (findAttr(s, from, end, "preserveAspectRatio")) |pa| ar = parseAspectRatio(s[pa.value_start..pa.value_end]) orelse return null;
    var sx = width / vb_w;
    var sy = height / vb_h;
    var ox: f64 = 0;
    var oy: f64 = 0;
    if (!ar.none) {
        const k = if (ar.slice) @max(sx, sy) else @min(sx, sy);
        ox = (width - vb_w * k) * ar.align_x;
        oy = (height - vb_h * k) * ar.align_y;
        sx = k;
        sy = k;
    }
    return .{ .a = sx, .d = sy, .e = ox0 + ox - min_x * sx, .f = oy0 + oy - min_y * sy };
}
fn parseTransform(s: []const u8) ?Matrix {
    var i: usize = 0;
    var result = Matrix{};
    while (true) {
        skipCommaSpace(s, &i);
        if (i == s.len) return result;
        const ns = i;
        while (i < s.len and std.ascii.isAlphabetic(s[i])) : (i += 1) {}
        const name = s[ns..i];
        skipCommaSpace(s, &i);
        if (i >= s.len or s[i] != '(') return null;
        i += 1;
        var vals: [6]f64 = undefined;
        var count: usize = 0;
        while (true) {
            skipCommaSpace(s, &i);
            if (i >= s.len) return null;
            if (s[i] == ')') {
                i += 1;
                break;
            }
            if (count == vals.len) return null;
            vals[count] = parseNumber(s, &i) orelse return null;
            count += 1;
        }
        var m = Matrix{};
        if (std.mem.eql(u8, name, "matrix") and count == 6) m = .{ .a = vals[0], .b = vals[1], .c = vals[2], .d = vals[3], .e = vals[4], .f = vals[5] } else if (std.mem.eql(u8, name, "translate") and (count == 1 or count == 2)) {
            m.e = vals[0];
            m.f = if (count == 2) vals[1] else 0;
        } else if (std.mem.eql(u8, name, "scale") and (count == 1 or count == 2)) {
            m.a = vals[0];
            m.d = if (count == 2) vals[1] else vals[0];
        } else if (std.mem.eql(u8, name, "rotate") and (count == 1 or count == 3)) {
            const rad = vals[0] * std.math.pi / 180.0;
            const c = @cos(rad);
            const sn = @sin(rad);
            const r = Matrix{ .a = c, .b = sn, .c = -sn, .d = c };
            m = if (count == 1) r else (Matrix{ .e = vals[1], .f = vals[2] }).mul(r).mul(Matrix{ .e = -vals[1], .f = -vals[2] });
        } else if (std.mem.eql(u8, name, "skewX") and count == 1) m.c = @tan(vals[0] * std.math.pi / 180.0) else if (std.mem.eql(u8, name, "skewY") and count == 1) m.b = @tan(vals[0] * std.math.pi / 180.0) else return null;
        result = result.mul(m);
    }
}

fn skipCommaSpace(s: []const u8, i: *usize) void {
    while (i.* < s.len and (isSpace(s[i.*]) or s[i.*] == ',')) i.* += 1;
}
fn parseNumber(s: []const u8, i: *usize) ?f64 {
    skipCommaSpace(s, i);
    const start = i.*;
    if (i.* < s.len and (s[i.*] == '+' or s[i.*] == '-')) i.* += 1;
    var digits = false;
    while (i.* < s.len and std.ascii.isDigit(s[i.*])) {
        i.* += 1;
        digits = true;
    }
    if (i.* < s.len and s[i.*] == '.') {
        i.* += 1;
        while (i.* < s.len and std.ascii.isDigit(s[i.*])) {
            i.* += 1;
            digits = true;
        }
    }
    if (!digits) {
        i.* = start;
        return null;
    }
    if (i.* < s.len and (s[i.*] == 'e' or s[i.*] == 'E')) {
        i.* += 1;
        if (i.* < s.len and (s[i.*] == '+' or s[i.*] == '-')) i.* += 1;
        const es = i.*;
        while (i.* < s.len and std.ascii.isDigit(s[i.*])) i.* += 1;
        if (es == i.*) {
            i.* = start;
            return null;
        }
    }
    return std.fmt.parseFloat(f64, s[start..i.*]) catch null;
}
// Arc flags are single characters and may be written without separators.
fn parseFlag(s: []const u8, i: *usize) ?bool {
    skipCommaSpace(s, i);
    if (i.* >= s.len or (s[i.*] != '0' and s[i.*] != '1')) return null;
    i.* += 1;
    return s[i.* - 1] == '1';
}

fn scanPath(src: []const u8, element_start: usize, element_end: usize, attrs_start: usize, attrs_end: usize, matrix: Matrix, supported: bool, filled: bool) !void {
    if (path_count >= MAX_PATHS) return error.Limit;
    const d = findAttr(src, attrs_start, attrs_end, "d") orelse return;
    var path = Path{ .element_start = @intCast(element_start), .element_end = @intCast(element_end), .d_start = @intCast(d.value_start), .d_end = @intCast(d.value_end), .anchor_start = @intCast(anchor_count), .transform = matrix, .filled = filled };
    if (!supported) {
        paths[path_count] = path;
        path_count += 1;
        return;
    }
    path.inverse = matrix.inverse() orelse {
        paths[path_count] = path;
        path_count += 1;
        return;
    };
    const before = anchor_count;
    if (parsePathData(src[d.value_start..d.value_end])) |_| {
        path.anchor_count = @intCast(anchor_count - before);
        path.editable = path.anchor_count > 0;
    } else |err| {
        anchor_count = before;
        if (err == error.Limit) return err;
    }
    paths[path_count] = path;
    path_count += 1;
}

fn appendAnchor(a: Anchor) !void {
    if (anchor_count >= MAX_ANCHORS) return error.Limit;
    anchors[anchor_count] = a;
    anchor_count += 1;
}
fn appendCubic(c1: Point, c2: Point, p: Point) !void {
    anchors[anchor_count - 1].hout = c1;
    try appendAnchor(.{ .p = p, .hin = c2, .hout = p, .seg = .cubic });
}

// Parses every SVG path command. Quadratic curves are raised to cubics exactly;
// arcs are approximated with at most 90 degree cubic pieces. Paths are only
// rewritten after an edit, so untouched source keeps its original commands.
fn parsePathData(s: []const u8) !void {
    const base = anchor_count;
    var i: usize = 0;
    var cmd: u8 = 0;
    var cur = Point{};
    var start = Point{};
    var previous_c2 = Point{};
    var previous_q = Point{};
    var previous_cubic = false;
    var previous_quad = false;
    var after_close = false;
    while (true) {
        skipCommaSpace(s, &i);
        if (i == s.len) return;
        if (std.ascii.isAlphabetic(s[i])) {
            cmd = s[i];
            i += 1;
        } else if (cmd == 0) return error.Syntax;
        const rel = std.ascii.isLower(cmd);
        const upper = std.ascii.toUpper(cmd);
        if (anchor_count == base and upper != 'M') return error.Syntax;
        if (upper == 'Z') {
            anchors[anchor_count - 1].closes = true;
            cur = start;
            previous_cubic = false;
            previous_quad = false;
            after_close = true;
            cmd = 0;
            continue;
        }
        // A drawing command after Z starts a new subpath at the closed start.
        if (after_close and upper != 'M') try appendAnchor(.{ .p = cur, .hin = cur, .hout = cur, .seg = .move, .subpath_start = true });
        after_close = false;
        var first = true;
        while (true) {
            const save = i;
            skipCommaSpace(s, &i);
            if (i == s.len or std.ascii.isAlphabetic(s[i])) break;
            var was_cubic = false;
            var was_quad = false;
            switch (upper) {
                'M', 'L' => {
                    var x = parseNumber(s, &i) orelse {
                        i = save;
                        break;
                    };
                    var y = parseNumber(s, &i) orelse return error.Syntax;
                    if (rel) {
                        x += cur.x;
                        y += cur.y;
                    }
                    cur = .{ .x = x, .y = y };
                    const moving = upper == 'M' and first;
                    if (moving) start = cur;
                    try appendAnchor(.{ .p = cur, .hin = cur, .hout = cur, .seg = if (moving) .move else .line, .subpath_start = moving });
                },
                'H', 'V' => {
                    var v = parseNumber(s, &i) orelse {
                        i = save;
                        break;
                    };
                    if (upper == 'H') {
                        if (rel) v += cur.x;
                        cur.x = v;
                    } else {
                        if (rel) v += cur.y;
                        cur.y = v;
                    }
                    try appendAnchor(.{ .p = cur, .hin = cur, .hout = cur, .seg = .line });
                },
                'C', 'S' => {
                    var c1 = cur;
                    if (upper == 'C') {
                        const x1 = parseNumber(s, &i) orelse {
                            i = save;
                            break;
                        };
                        const y1 = parseNumber(s, &i) orelse return error.Syntax;
                        c1 = .{ .x = x1, .y = y1 };
                        if (rel) c1 = c1.add(cur);
                    } else if (previous_cubic) c1 = cur.scale(2).sub(previous_c2);
                    const x2 = parseNumber(s, &i) orelse {
                        if (upper == 'S') {
                            i = save;
                            break;
                        }
                        return error.Syntax;
                    };
                    const y2 = parseNumber(s, &i) orelse return error.Syntax;
                    const x = parseNumber(s, &i) orelse return error.Syntax;
                    const y = parseNumber(s, &i) orelse return error.Syntax;
                    var c2 = Point{ .x = x2, .y = y2 };
                    var p = Point{ .x = x, .y = y };
                    if (rel) {
                        c2 = c2.add(cur);
                        p = p.add(cur);
                    }
                    try appendCubic(c1, c2, p);
                    cur = p;
                    previous_c2 = c2;
                    was_cubic = true;
                },
                'Q', 'T' => {
                    var q = cur;
                    if (upper == 'Q') {
                        const x1 = parseNumber(s, &i) orelse {
                            i = save;
                            break;
                        };
                        const y1 = parseNumber(s, &i) orelse return error.Syntax;
                        q = .{ .x = x1, .y = y1 };
                        if (rel) q = q.add(cur);
                    } else if (previous_quad) q = cur.scale(2).sub(previous_q);
                    const x = parseNumber(s, &i) orelse {
                        if (upper == 'T') {
                            i = save;
                            break;
                        }
                        return error.Syntax;
                    };
                    const y = parseNumber(s, &i) orelse return error.Syntax;
                    var p = Point{ .x = x, .y = y };
                    if (rel) p = p.add(cur);
                    try appendCubic(cur.lerp(q, 2.0 / 3.0), p.lerp(q, 2.0 / 3.0), p);
                    cur = p;
                    previous_q = q;
                    was_quad = true;
                },
                'A' => {
                    const rx = parseNumber(s, &i) orelse {
                        i = save;
                        break;
                    };
                    const ry = parseNumber(s, &i) orelse return error.Syntax;
                    const rotation = parseNumber(s, &i) orelse return error.Syntax;
                    const large = parseFlag(s, &i) orelse return error.Syntax;
                    const sweep = parseFlag(s, &i) orelse return error.Syntax;
                    const x = parseNumber(s, &i) orelse return error.Syntax;
                    const y = parseNumber(s, &i) orelse return error.Syntax;
                    var p = Point{ .x = x, .y = y };
                    if (rel) p = p.add(cur);
                    try appendArc(cur, rx, ry, rotation, large, sweep, p);
                    cur = p;
                },
                else => return error.Syntax,
            }
            previous_cubic = was_cubic;
            previous_quad = was_quad;
            first = false;
            if (upper == 'M') cmd = if (rel) 'l' else 'L';
        }
        if (first) return error.Syntax;
    }
}

fn vectorAngle(u: Point, v: Point) f64 {
    return std.math.atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y);
}
// SVG 1.1 implementation notes F.6.5 and F.6.6.
fn appendArc(from: Point, rx0: f64, ry0: f64, rotation_deg: f64, large: bool, sweep: bool, to: Point) !void {
    if (dist2(from, to) < 1e-18) return;
    var rx = @abs(rx0);
    var ry = @abs(ry0);
    if (rx < 1e-12 or ry < 1e-12) {
        try appendAnchor(.{ .p = to, .hin = to, .hout = to, .seg = .line });
        return;
    }
    const phi = rotation_deg * std.math.pi / 180.0;
    const cs = @cos(phi);
    const sn = @sin(phi);
    const dx2 = (from.x - to.x) / 2;
    const dy2 = (from.y - to.y) / 2;
    const x1 = cs * dx2 + sn * dy2;
    const y1 = -sn * dx2 + cs * dy2;
    const lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry);
    if (lambda > 1) {
        const k = @sqrt(lambda);
        rx *= k;
        ry *= k;
    }
    const num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1;
    const den = rx * rx * y1 * y1 + ry * ry * x1 * x1;
    var coef: f64 = if (den > 0) @sqrt(@max(0, num / den)) else 0;
    if (large == sweep) coef = -coef;
    const cxp = coef * rx * y1 / ry;
    const cyp = -coef * ry * x1 / rx;
    const cx = cs * cxp - sn * cyp + (from.x + to.x) / 2;
    const cy = sn * cxp + cs * cyp + (from.y + to.y) / 2;
    const theta1 = vectorAngle(.{ .x = 1, .y = 0 }, .{ .x = (x1 - cxp) / rx, .y = (y1 - cyp) / ry });
    var delta = vectorAngle(.{ .x = (x1 - cxp) / rx, .y = (y1 - cyp) / ry }, .{ .x = (-x1 - cxp) / rx, .y = (-y1 - cyp) / ry });
    if (!sweep and delta > 0) delta -= 2 * std.math.pi;
    if (sweep and delta < 0) delta += 2 * std.math.pi;
    const pieces: usize = @max(1, @as(usize, @intFromFloat(@ceil(@abs(delta) / (std.math.pi / 2.0) - 0.000001))));
    const step = delta / @as(f64, @floatFromInt(pieces));
    const k = 4.0 / 3.0 * @tan(step / 4);
    const Ellipse = struct {
        cx: f64,
        cy: f64,
        rx: f64,
        ry: f64,
        cs: f64,
        sn: f64,
        fn at(e: @This(), t: f64) Point {
            const x = e.rx * @cos(t);
            const y = e.ry * @sin(t);
            return .{ .x = e.cx + e.cs * x - e.sn * y, .y = e.cy + e.sn * x + e.cs * y };
        }
        fn tangent(e: @This(), t: f64) Point {
            const x = -e.rx * @sin(t);
            const y = e.ry * @cos(t);
            return .{ .x = e.cs * x - e.sn * y, .y = e.sn * x + e.cs * y };
        }
    };
    const ell = Ellipse{ .cx = cx, .cy = cy, .rx = rx, .ry = ry, .cs = cs, .sn = sn };
    var t = theta1;
    var p0 = from;
    var n: usize = 0;
    while (n < pieces) : (n += 1) {
        const t2 = t + step;
        const p3 = if (n + 1 == pieces) to else ell.at(t2);
        try appendCubic(p0.add(ell.tangent(t).scale(k)), p3.sub(ell.tangent(t2).scale(k)), p3);
        p0 = p3;
        t = t2;
    }
}

const Writer = struct {
    n: usize = 0,
    fn bytes(w: *Writer, s: []const u8) !void {
        if (w.n + s.len > OUTPUT_CAP) return error.Full;
        @memcpy(output_buf[w.n .. w.n + s.len], s);
        w.n += s.len;
    }
    fn fmt(w: *Writer, comptime f: []const u8, args: anytype) !void {
        const got = std.fmt.bufPrint(output_buf[w.n..], f, args) catch return error.Full;
        w.n += got.len;
    }
};
fn writeNumberPrecision(w: *Writer, v: f64, comptime decimals: usize) !void {
    const tiny = 0.5 / std.math.pow(f64, 10, @floatFromInt(decimals));
    const value = if (@abs(v) < tiny) 0 else v;
    if (@abs(value - @round(value)) < tiny) {
        try w.fmt("{d}", .{@as(i64, @intFromFloat(@round(value)))});
    } else {
        var number_buf: [64]u8 = undefined;
        const formatted = std.fmt.bufPrint(&number_buf, "{d:." ++ std.fmt.comptimePrint("{d}", .{decimals}) ++ "}", .{value}) catch return error.Full;
        var end = formatted.len;
        while (end > 0 and formatted[end - 1] == '0') end -= 1;
        if (end > 0 and formatted[end - 1] == '.') end -= 1;
        try w.bytes(formatted[0..end]);
    }
}
fn writeNumber(w: *Writer, v: f64) !void {
    try writeNumberPrecision(w, v, 3);
}
fn writePoint(w: *Writer, m: Matrix, p: Point) !void {
    const q = m.map(p);
    try writeNumber(w, q.x);
    try w.bytes(" ");
    try writeNumber(w, q.y);
}
// Writes path data through `m`: identity for the document, screen for the overlay.
fn writePathD(w: *Writer, p: Path, m: Matrix) !void {
    const aa = pathAnchors(p);
    var subpath_first: usize = 0;
    for (aa, 0..) |a, j| {
        if (a.subpath_start) subpath_first = j;
        if (j > 0) try w.bytes(" ");
        switch (a.seg) {
            .move => try w.bytes("M"),
            .line => try w.bytes("L"),
            .cubic => {
                try w.bytes("C");
                try writePoint(w, m, aa[j - 1].hout);
                try w.bytes(" ");
                try writePoint(w, m, a.hin);
                try w.bytes(" ");
            },
        }
        try writePoint(w, m, a.p);
        if (a.closes) {
            const first = aa[subpath_first];
            if (closingIsCubic(a, first)) {
                try w.bytes(" C");
                try writePoint(w, m, a.hout);
                try w.bytes(" ");
                try writePoint(w, m, first.hin);
                try w.bytes(" ");
                try writePoint(w, m, first.p);
            }
            try w.bytes(" Z");
        }
    }
}

fn pathAnchors(p: Path) []Anchor {
    return anchors[p.anchor_start .. @as(usize, p.anchor_start) + p.anchor_count];
}
fn closingIsCubic(last: Anchor, first: Anchor) bool {
    return dist2(last.p, last.hout) > EPS2 or dist2(first.p, first.hin) > EPS2;
}
fn screenMatrix(p: Path) Matrix {
    return view.mul(p.transform);
}
fn localMatrix(p: Path) Matrix {
    return p.inverse.mul(viewInverse());
}
fn viewInverse() Matrix {
    return view.inverse() orelse Matrix{};
}
fn zoomed() bool {
    return !view.isIdentity();
}

fn covered(pos: usize) ?usize {
    for (skips[0..skip_count]) |s| if (pos >= s.start and pos < s.end) return s.end;
    for (paths[0..path_count]) |p| if (p.deleted and !p.is_new and pos >= p.element_start and pos < p.element_end) return p.element_end;
    return null;
}
fn modifiedD(pos: usize) ?usize {
    for (paths[0..path_count], 0..) |p, idx| if (p.modified and !p.deleted and !p.is_new and pos == p.d_start) return idx;
    return null;
}
const ViewportAttr = enum { width, height, view_box };
fn rootViewportValue(pos: usize) ?struct { end: usize, which: ViewportAttr } {
    if (!editing) return null;
    if (root_width) |a| if (pos == a.value_start) return .{ .end = a.value_end, .which = .width };
    if (root_height) |a| if (pos == a.value_start) return .{ .end = a.value_end, .which = .height };
    if (root_viewbox) |a| if (pos == a.value_start and zoomed()) return .{ .end = a.value_end, .which = .view_box };
    return null;
}
// The root user rectangle visible on screen. With a uniform view and a
// matching aspect ratio, every preserveAspectRatio value maps it exactly.
fn writeZoomedViewBox(w: *Writer) !void {
    const m = view.mul(root_matrix);
    try writeNumberPrecision(w, -m.e / m.a, 6);
    try w.bytes(" ");
    try writeNumberPrecision(w, -m.f / m.d, 6);
    try w.bytes(" ");
    try writeNumberPrecision(w, SURFACE_W / m.a, 6);
    try w.bytes(" ");
    try writeNumberPrecision(w, SURFACE_H / m.d, 6);
}
fn nextEvent(from: usize) usize {
    var best = source_len;
    const Near = struct {
        fn take(b: *usize, lo: usize, pos: usize) void {
            if (pos >= lo and pos < b.*) b.* = pos;
        }
    };
    Near.take(&best, from, root_close);
    Near.take(&best, from, root_tag_end);
    if (root_self_closing) Near.take(&best, from, root_slash);
    for (skips[0..skip_count]) |s| Near.take(&best, from, s.start);
    for (paths[0..path_count]) |p| {
        if (p.is_new) continue;
        if (p.deleted) Near.take(&best, from, p.element_start) else if (p.modified) Near.take(&best, from, p.d_start);
    }
    if (root_width) |a| Near.take(&best, from, a.value_start);
    if (root_height) |a| Near.take(&best, from, a.value_start);
    if (root_viewbox) |a| Near.take(&best, from, a.value_start);
    return best;
}
fn writeDocument() ?usize {
    var w = Writer{};
    writeDocumentInto(&w) catch return null;
    return w.n;
}
fn writeDocumentInto(w: *Writer) !void {
    if (source_len == 0) {
        try w.bytes("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"800\" height=\"600\" viewBox=\"");
        if (zoomed()) try writeZoomedViewBox(w) else try w.bytes("0 0 800 600");
        try w.bytes("\">");
        try writeAddedPathsAndOverlay(w);
        try w.bytes("</svg>");
        return;
    }
    var closed = false;
    var i: usize = 0;
    while (i < source_len) {
        const next = nextEvent(i);
        if (next > i) {
            try w.bytes(input_buf[i..next]);
            i = next;
            continue;
        }
        if (i == root_close and !closed) {
            try closeRoot(w);
            closed = true;
        }
        if (i == root_tag_end and editing) {
            if (root_width == null) try w.bytes(" width=\"800\"");
            if (root_height == null) try w.bytes(" height=\"600\"");
            if (root_viewbox == null and zoomed()) {
                try w.bytes(" viewBox=\"");
                try writeZoomedViewBox(w);
                try w.bytes("\"");
            }
        }
        if (covered(i)) |end| {
            i = end;
            continue;
        }
        if (rootViewportValue(i)) |r| {
            switch (r.which) {
                .width => try w.bytes("800"),
                .height => try w.bytes("600"),
                .view_box => try writeZoomedViewBox(w),
            }
            i = r.end;
            continue;
        }
        if (root_self_closing and i == root_slash) {
            i += 1;
            continue;
        }
        if (modifiedD(i)) |pi| {
            try writePathD(w, paths[pi], .{});
            i = paths[pi].d_end;
            continue;
        }
        try w.bytes(input_buf[i .. i + 1]);
        i += 1;
    }
    if (!closed) try closeRoot(w);
}
fn closeRoot(w: *Writer) !void {
    try writeAddedPathsAndOverlay(w);
    if (root_self_closing) try w.bytes("</svg>");
}

const OVERLAY_STYLE = "<style>.qip-ui{font:14px sans-serif}.qip-hint{font:12px sans-serif;fill:#475569}.qip-tool-active{fill:#dbeafe}.qip-hit{fill:#fff;stroke:#2563eb;stroke-width:2}.qip-hit-selected{fill:#2563eb;stroke:#fff;stroke-width:1.5}.qip-handle{fill:#fff;stroke:#2563eb;stroke-width:1.5}.qip-line{fill:none;stroke:#2563eb;stroke-width:1}.qip-outline{fill:none;stroke:#2563eb;stroke-width:1.5}.qip-hover{fill:none;stroke:#60a5fa;stroke-width:2}.qip-preview{fill:none;stroke:#2563eb;stroke-width:1;stroke-dasharray:4 3}.qip-insert{fill:#2563eb;stroke:#fff;stroke-width:1}.qip-target{fill:none;stroke:#2563eb;stroke-width:1.5}.qip-cursor{font:bold 13px sans-serif;fill:#111827;stroke:#fff;stroke-width:3;paint-order:stroke}</style>";

fn writeAddedPathsAndOverlay(w: *Writer) !void {
    for (paths[0..path_count]) |p| if (p.is_new and !p.deleted and p.anchor_count > 0) {
        try w.bytes("<path d=\"");
        try writePathD(w, p, .{});
        try w.bytes("\" fill=\"none\" stroke=\"#111827\" stroke-width=\"");
        // Two surface pixels at 100% zoom, whatever the root viewBox scale is.
        try writeNumber(w, 2 / @sqrt(@abs(root_matrix.a * root_matrix.d - root_matrix.b * root_matrix.c)));
        try w.bytes("\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>");
    };
    if (!editing) return;
    try w.bytes("<g data-qip-editor-overlay=\"true\" data-qip-editor-mode=\"");
    try w.bytes(@tagName(editor_mode));
    try w.bytes("\" data-qip-edited-path=\"");
    if (edited_path) |pi| try w.fmt("{d}", .{pi}) else try w.bytes("none");
    try w.bytes("\" pointer-events=\"none\"");
    // The overlay is drawn in screen coordinates; undo the root viewBox and zoom.
    const to_root = view.mul(root_matrix).inverse() orelse Matrix{};
    if (!to_root.isIdentity()) {
        try w.bytes(" transform=\"matrix(");
        for ([_]f64{ to_root.a, to_root.b, to_root.c, to_root.d, to_root.e, to_root.f }, 0..) |v, k| {
            if (k > 0) try w.bytes(" ");
            try writeNumberPrecision(w, v, 6);
        }
        try w.bytes(")\"");
    }
    try w.bytes(">");
    try w.bytes(OVERLAY_STYLE);
    try writeHoverAndPreview(w);
    for (paths[0..path_count], 0..) |p, pi| if (pathShowsAnchors(pi)) {
        const m = screenMatrix(p);
        try w.bytes("<path class=\"qip-outline\" d=\"");
        try writePathD(w, p, m);
        try w.bytes("\"/>");
        const aa = pathAnchors(p);
        for (aa, 0..) |a, j| {
            const q = m.map(a.p);
            for ([_]bool{ false, true }) |out| {
                const handle = if (out) a.hout else a.hin;
                if (dist2(a.p, handle) <= EPS2 or !handleShown(pi, j, out)) continue;
                const h = m.map(handle);
                try w.fmt("<path class=\"qip-line\" d=\"M{d:.2} {d:.2}L{d:.2} {d:.2}\"/><circle class=\"qip-handle\" cx=\"{d:.2}\" cy=\"{d:.2}\" r=\"3\"/>", .{ q.x, q.y, h.x, h.y, h.x, h.y });
            }
        }
        // Anchors are squares, filled when selected, as in Illustrator.
        for (aa, p.anchor_start..) |a, ai| {
            const q = m.map(a.p);
            const filled = selection.anchors[ai] or selection.paths[pi];
            try w.fmt("<rect class=\"{s}\" x=\"{d:.2}\" y=\"{d:.2}\" width=\"7\" height=\"7\"/>", .{ if (filled) "qip-hit-selected" else "qip-hit", q.x - 3.5, q.y - 3.5 });
        }
    };
    if (interaction_mode == .marquee) {
        const x = @min(marquee_start.x, marquee_end.x);
        const y = @min(marquee_start.y, marquee_end.y);
        try w.fmt("<rect class=\"qip-line\" x=\"{d:.2}\" y=\"{d:.2}\" width=\"{d:.2}\" height=\"{d:.2}\" stroke-dasharray=\"4 3\"/>", .{ x, y, @abs(marquee_end.x - marquee_start.x), @abs(marquee_end.y - marquee_start.y) });
    }
    try w.bytes("<rect x=\"8\" y=\"8\" width=\"" ++ std.fmt.comptimePrint("{d}", .{TOOLBAR_RIGHT - 8}) ++ "\" height=\"30\" rx=\"6\" fill=\"#fff\" stroke=\"#cbd5e1\"/>");
    try w.fmt("<rect class=\"qip-tool-active\" x=\"{d}\" y=\"11\" width=\"{d}\" height=\"24\" rx=\"3\"/>", .{ 11 + TOOL_W * @intFromEnum(editor_mode), TOOL_W - 2 });
    try w.bytes("<text class=\"qip-ui\" x=\"19\" y=\"28\">V Select</text><text class=\"qip-ui\" x=\"95\" y=\"28\">A Direct</text><text class=\"qip-ui\" x=\"171\" y=\"28\">P Pen</text>");
    if (zoomed()) try w.fmt("<text class=\"qip-hint\" x=\"8\" y=\"592\">{d:.0}% (0 resets)</text>", .{view.a * 100});
    try writeStatus(w);
    try w.bytes("</g>");
}
// Three tool buttons in a row at the top left.
const TOOL_W: usize = 76;
const TOOLBAR_RIGHT: usize = 11 + 3 * TOOL_W;
const TOOLBAR_BOTTOM: i32 = 38;
fn writeStatus(w: *Writer) !void {
    if (interaction_mode != .idle) return;
    const at = hover orelse return;
    if (editor_mode != .pen) return;
    const t = penTarget(at);
    const text: []const u8 = switch (t.kind) {
        .new_path => "Click for a corner, drag for a curve",
        .add => if (shift_down) "Click to add an anchor at 45\u{b0}" else "Click to add an anchor, drag for a curve, Enter or Esc to finish",
        .close => "Click to close the path, drag to shape the closing curve",
        .last => "Click to remove the out handle, drag to pull a new one",
        .join => "Click to join to this path",
        .@"continue" => "Click to continue this path",
        .insert => "Click to add an anchor",
        .delete => "Click to delete this anchor",
        .convert => "Click to switch smooth and corner, drag to pull new handles",
        .handle, .select => return,
    };
    try w.bytes("<text class=\"qip-hint\" x=\"" ++ std.fmt.comptimePrint("{d}", .{TOOLBAR_RIGHT + 10}) ++ "\" y=\"27\">");
    try w.bytes(text);
    try w.bytes("</text>");
}
// The pen cursor's suffix, drawn beside the pointer.
fn penSuffix(kind: PenKind) ?[]const u8 {
    return switch (kind) {
        .new_path => "*",
        .close => "o",
        .last, .convert => "^",
        .join, .@"continue" => "/",
        .insert => "+",
        .delete => "\u{2212}",
        .add, .handle, .select => null,
    };
}
fn pathShowsAnchors(pi: usize) bool {
    const p = paths[pi];
    return !p.deleted and p.editable and p.anchor_count > 0 and (edited_path == pi or selection.paths[pi] or hasSelectedAnchor(pi));
}
fn writeHoverAndPreview(w: *Writer) !void {
    const at = hover orelse return;
    if (interaction_mode != .idle) return;
    if (editor_mode == .pen and !command_down) return writePenHover(w, at);
    if (insertionTarget(at)) |hit| {
        try w.fmt("<circle class=\"qip-insert\" cx=\"{d:.2}\" cy=\"{d:.2}\" r=\"3.5\"/>", .{ hit.screen.x, hit.screen.y });
        return;
    }
    if (editor_mode != .selection) {
        if (hitAnchor(at)) |h| if (h.kind == 0 and pathShowsAnchors(h.p)) {
            return writeTargetRing(w, screenMatrix(paths[h.p]).map(pathAnchors(paths[h.p])[h.a].p));
        };
    }
    const pi = hitPath(at) orelse return;
    if (pathShowsAnchors(pi) and editor_mode != .selection) return;
    try w.bytes("<path class=\"qip-hover\" d=\"");
    try writePathD(w, paths[pi], screenMatrix(paths[pi]));
    try w.bytes("\"/>");
}
fn writeTargetRing(w: *Writer, q: Point) !void {
    try w.fmt("<circle class=\"qip-target\" cx=\"{d:.2}\" cy=\"{d:.2}\" r=\"7\"/>", .{ q.x, q.y });
}
fn writePenHover(w: *Writer, at: Point) !void {
    const t = penTarget(at);
    if (draft_path >= 0) {
        const p = paths[@intCast(draft_path)];
        if (p.anchor_count > 0) {
            const m = screenMatrix(p);
            const aa = pathAnchors(p);
            const last = aa[aa.len - 1];
            // The rubber band ends where the click would put the next anchor.
            var end = penPlacement(at);
            var end_in: ?Point = null;
            switch (t.kind) {
                .close => {
                    const first = aa[t.index];
                    end = m.map(first.p);
                    if (dist2(first.p, first.hin) > EPS2) end_in = m.map(first.hin);
                },
                .join => {
                    const other = paths[t.path];
                    const oa = pathAnchors(other);
                    const e = oa[t.index];
                    const om = screenMatrix(other);
                    end = om.map(e.p);
                    const handle = if (t.at_start) e.hin else e.hout;
                    if (dist2(e.p, handle) > EPS2) end_in = om.map(handle);
                },
                else => {},
            }
            if (t.kind != .last) {
                try w.bytes("<path class=\"qip-preview\" d=\"M");
                try writePoint(w, m, last.p);
                if (dist2(last.p, last.hout) > EPS2 or end_in != null) {
                    try w.bytes(" C");
                    try writePoint(w, m, last.hout);
                    try w.bytes(" ");
                    try writePoint(w, .{}, end_in orelse end);
                    try w.bytes(" ");
                } else try w.bytes(" L");
                try writePoint(w, .{}, end);
                try w.bytes("\"/>");
            }
            switch (t.kind) {
                .close, .join => try writeTargetRing(w, end),
                .last => try writeTargetRing(w, m.map(last.p)),
                else => {},
            }
        }
    } else switch (t.kind) {
        .@"continue", .delete, .convert => try writeTargetRing(w, screenMatrix(paths[t.path]).map(pathAnchors(paths[t.path])[t.index].p)),
        .insert => try w.fmt("<circle class=\"qip-insert\" cx=\"{d:.2}\" cy=\"{d:.2}\" r=\"3.5\"/>", .{ t.hit.?.screen.x, t.hit.?.screen.y }),
        else => {},
    }
    if (penSuffix(t.kind)) |s| {
        try w.fmt("<text class=\"qip-cursor\" x=\"{d:.2}\" y=\"{d:.2}\">", .{ at.x + 10, at.y + 20 });
        try w.bytes(s);
        try w.bytes("</text>");
    }
}
fn hasSelectedAnchor(path_index: usize) bool {
    const p = paths[path_index];
    for (selection.anchors[p.anchor_start .. @as(usize, p.anchor_start) + p.anchor_count]) |selected| if (selected) return true;
    return false;
}

fn singleSelectedPath() ?usize {
    var found: ?usize = null;
    for (paths[0..path_count], 0..) |p, pi| {
        if (p.deleted or (!selection.paths[pi] and !hasSelectedAnchor(pi))) continue;
        if (found != null) return null;
        found = pi;
    }
    return found;
}

// Undo history. Each level is a compact copy of the mutable path records and
// the anchors in use. Anchor copies share one ring; the oldest levels are
// dropped when it fills.
const UNDO_LEVELS: usize = 64;
const UNDO_POOL: usize = 16384;
const PathState = struct { anchor_start: u16, anchor_count: u16, modified: bool, deleted: bool, is_new: bool };
const Level = struct { start: u32 = 0, len: u32 = 0, path_count: u16 = 0, draft_path: i32 = -1, edited_path: i32 = -1 };
var undo_pool: [UNDO_POOL]Anchor = undefined;
var undo_paths: [UNDO_LEVELS][MAX_PATHS]PathState = undefined;
var undo_levels: [UNDO_LEVELS]Level = [_]Level{.{}} ** UNDO_LEVELS;
const History = struct {
    base: usize = 0,
    count: usize = 0,
    // Levels before `pos` are undo states. When pos < count, the live state
    // equals level `pos` and the later levels are redo states.
    pos: usize = 0,
    head: usize = 0,
    coalesce_nudge: bool = false,

    fn reset(h: *History) void {
        h.* = .{};
    }
    fn slot(h: *const History, k: usize) usize {
        return (h.base + k) % UNDO_LEVELS;
    }
    fn dropOldest(h: *History) void {
        h.base = (h.base + 1) % UNDO_LEVELS;
        h.count -= 1;
        if (h.pos > 0) h.pos -= 1;
    }
    fn overlapsAny(h: *const History, start: usize, len: usize) bool {
        var k: usize = 0;
        while (k < h.count) : (k += 1) {
            const l = undo_levels[h.slot(k)];
            if (start < l.start + l.len and l.start < start + len) return true;
        }
        return false;
    }
    fn push(h: *History) bool {
        if (anchor_count > UNDO_POOL) {
            h.reset();
            return false;
        }
        var start = h.head;
        if (start + anchor_count > UNDO_POOL) start = 0;
        if (h.count == UNDO_LEVELS) h.dropOldest();
        while (h.count > 0 and h.overlapsAny(start, anchor_count)) h.dropOldest();
        const s = h.slot(h.count);
        undo_levels[s] = .{
            .start = @intCast(start),
            .len = @intCast(anchor_count),
            .path_count = @intCast(path_count),
            .draft_path = draft_path,
            .edited_path = if (edited_path) |e| @intCast(e) else -1,
        };
        @memcpy(undo_pool[start .. start + anchor_count], anchors[0..anchor_count]);
        for (paths[0..path_count], 0..) |p, pi| undo_paths[s][pi] = .{ .anchor_start = p.anchor_start, .anchor_count = p.anchor_count, .modified = p.modified, .deleted = p.deleted, .is_new = p.is_new };
        h.count += 1;
        h.head = start + anchor_count;
        return true;
    }
    fn truncate(h: *History) void {
        h.count = h.pos;
        if (h.count == 0) {
            h.head = 0;
        } else {
            const l = undo_levels[h.slot(h.count - 1)];
            h.head = l.start + l.len;
        }
    }
    fn restore(h: *const History, k: usize) void {
        const s = h.slot(k);
        const l = undo_levels[s];
        anchor_count = l.len;
        @memcpy(anchors[0..anchor_count], undo_pool[l.start .. l.start + l.len]);
        path_count = l.path_count;
        for (paths[0..path_count], 0..) |*p, pi| {
            const st = undo_paths[s][pi];
            p.anchor_start = st.anchor_start;
            p.anchor_count = st.anchor_count;
            p.modified = st.modified;
            p.deleted = st.deleted;
            if (st.is_new) p.* = newPath(st.anchor_start, st.anchor_count, st.deleted);
        }
        draft_path = l.draft_path;
        edited_path = if (l.edited_path >= 0 and l.edited_path < path_count) @intCast(l.edited_path) else null;
        selection.clear();
        interaction_mode = .idle;
        drag_path = -1;
        drag_anchor = -1;
    }
};
var history = History{};

// Records the live state before a change, discarding any redo states.
fn checkpoint() void {
    history.truncate();
    _ = history.push();
    history.pos = history.count;
    history.coalesce_nudge = false;
}
fn undo() bool {
    if (interaction_mode != .idle or history.pos == 0) return false;
    if (history.pos == history.count) {
        if (!history.push()) return false;
    }
    if (history.pos == 0) return false;
    history.pos -= 1;
    history.restore(history.pos);
    history.coalesce_nudge = false;
    return true;
}
fn redo() bool {
    if (interaction_mode != .idle or history.pos + 1 >= history.count) return false;
    history.pos += 1;
    history.restore(history.pos);
    history.coalesce_nudge = false;
    return true;
}

fn newPath(start: u16, count: u16, deleted: bool) Path {
    return .{ .anchor_start = start, .anchor_count = count, .editable = true, .modified = true, .is_new = true, .deleted = deleted, .filled = false, .transform = root_matrix, .inverse = root_inverse };
}

const FLAG_DOWN: i32 = 1;
const FLAG_SHIFT: i32 = 1 << 2;
const FLAG_CTRL: i32 = 1 << 3;
const FLAG_ALT: i32 = 1 << 4;
const FLAG_META: i32 = 1 << 5;
export fn key_event(key: i32, flags: i32) i32 {
    if (!updating) @trap();
    // Modifiers change hover feedback, such as the pen's intent and preview.
    const modifier: ?*bool = switch (key) {
        0xffe9, 0xffea => &alt_down,
        0xffe1, 0xffe2 => &shift_down,
        0xffe3, 0xffe4, 0xffe7, 0xffe8, 0xffeb, 0xffec => &command_down,
        else => null,
    };
    if (modifier) |m| {
        const next = (flags & FLAG_DOWN) != 0;
        const changed = m.* != next;
        m.* = next;
        return @intFromBool(changed and hover != null and interaction_mode == .idle);
    }
    if (key == 0x20) {
        space_down = (flags & FLAG_DOWN) != 0;
        return 0;
    }
    if ((flags & FLAG_DOWN) == 0) return 0;
    const command = (flags & (FLAG_CTRL | FLAG_META)) != 0;
    const shifted = (flags & FLAG_SHIFT) != 0;
    if (command) {
        switch (key) {
            'z', 'Z' => return @intFromBool(if (shifted) redo() else undo()),
            'y', 'Y' => return @intFromBool(redo()),
            'a', 'A' => {
                if (shifted) {
                    clearSelection();
                    edited_path = null;
                } else selectAll();
                return 1;
            },
            else => {},
        }
    }
    switch (key) {
        'p', 'P', 'v', 'V', 'a', 'A' => {
            if (command) return 0;
            setMode(switch (key) {
                'p', 'P' => .pen,
                'v', 'V' => .selection,
                else => .direct,
            });
            return 1;
        },
        // As in Illustrator, Escape ends the path being drawn and keeps it;
        // a second Escape deselects.
        0xff1b => {
            if (draft_path >= 0) {
                finishDraft(false);
            } else {
                clearSelection();
                edited_path = null;
            }
            return 1;
        },
        0xff0d => {
            finishDraft(false);
            return 1;
        },
        0xffff, 0xff08 => return @intFromBool(deleteSelected()),
        0xff51 => return @intFromBool(nudge(-1, 0, shifted)),
        0xff53 => return @intFromBool(nudge(1, 0, shifted)),
        0xff52 => return @intFromBool(nudge(0, -1, shifted)),
        0xff54 => return @intFromBool(nudge(0, 1, shifted)),
        '=', '+' => return @intFromBool(zoomBy(ZOOM_STEP)),
        '-', '_' => return @intFromBool(zoomBy(1 / ZOOM_STEP)),
        '0' => {
            if (!zoomed()) return 0;
            view = .{};
            return 1;
        },
        else => return 0,
    }
}
fn clearSelection() void {
    selection.clear();
}
fn selectAll() void {
    selection.clear();
    for (paths[0..path_count], 0..) |p, pi| if (p.editable and !p.deleted and p.anchor_count > 0) {
        selection.paths[pi] = true;
    };
    edited_path = null;
}
fn setMode(m: EditorMode) void {
    if (m != .pen) finishDraft(false);
    // The Selection tool works on whole paths: anchor selections grow to them.
    if (m == .selection) {
        for (paths[0..path_count], 0..) |p, pi| if (!p.deleted and hasSelectedAnchor(pi)) {
            selection.paths[pi] = true;
            @memset(selection.anchors[p.anchor_start .. @as(usize, p.anchor_start) + p.anchor_count], false);
        };
    }
    editor_mode = m;
}
fn finishDraft(close: bool) void {
    if (draft_path < 0) return;
    const pi: usize = @intCast(draft_path);
    if (paths[pi].anchor_count < 2) {
        paths[pi].deleted = true;
        edited_path = null;
    } else if (close) {
        const last = @as(usize, paths[pi].anchor_start) + paths[pi].anchor_count - 1;
        anchors[last].closes = true;
    }
    if (!paths[pi].deleted) edited_path = pi;
    draft_path = -1;
    interaction_mode = .idle;
}
fn zoomBy(k: f64) bool {
    if (!root_supported) return false;
    const next = std.math.clamp(view.a * k, MIN_ZOOM, MAX_ZOOM);
    if (next == view.a) return false;
    const c = hover orelse Point{ .x = SURFACE_W / 2, .y = SURFACE_H / 2 };
    const r = next / view.a;
    view = .{ .a = next, .d = next, .e = c.x + r * (view.e - c.x), .f = c.y + r * (view.f - c.y) };
    return true;
}
fn translateAnchor(a: *Anchor, d: Point) void {
    a.p = a.p.add(d);
    a.hin = a.hin.add(d);
    a.hout = a.hout.add(d);
}
fn anyEditableSelected() bool {
    for (paths[0..path_count], 0..) |p, pi| if (!p.deleted and p.editable and (selection.paths[pi] or hasSelectedAnchor(pi))) return true;
    return false;
}
// Moves selected paths and anchors by a surface-space delta.
fn moveSelection(delta_surface: Point) bool {
    var changed = false;
    for (paths[0..path_count], 0..) |*p, pi| {
        if (p.deleted or !p.editable) continue;
        const d = p.inverse.mapVector(delta_surface);
        var path_changed = false;
        for (pathAnchors(p.*), p.anchor_start..) |*a, ai| if (selection.paths[pi] or selection.anchors[ai]) {
            translateAnchor(a, d);
            path_changed = true;
        };
        if (path_changed) {
            p.modified = true;
            changed = true;
        }
    }
    return changed;
}
// Arrow keys move one surface pixel at 100% zoom, so zooming in never makes
// keyboard nudges coarser than what is on screen.
fn nudge(dx: f64, dy: f64, big: bool) bool {
    if (!anyEditableSelected()) return false;
    const k: f64 = if (big) 10 else 1;
    if (!history.coalesce_nudge or history.pos != history.count) checkpoint();
    history.coalesce_nudge = true;
    return moveSelection(.{ .x = dx * k, .y = dy * k });
}
// Deletes selected paths and anchors. Each subpath keeps a valid move at its
// start and its close on its new last anchor; subpaths left with fewer than
// two anchors are removed.
fn deleteSelected() bool {
    if (!anyEditableSelected() and draft_path < 0) return false;
    var any = false;
    for (paths[0..path_count], 0..) |p, pi| if (!p.deleted and (selection.paths[pi] or hasSelectedAnchor(pi))) {
        any = true;
    };
    if (!any) return false;
    checkpoint();
    for (paths[0..path_count], 0..) |*p, pi| {
        if (p.deleted) continue;
        if (selection.paths[pi]) {
            p.deleted = true;
            selection.paths[pi] = false;
            @memset(selection.anchors[p.anchor_start .. @as(usize, p.anchor_start) + p.anchor_count], false);
            if (edited_path == pi) edited_path = null;
            if (draft_path == pi) draft_path = -1;
            continue;
        }
        if (!hasSelectedAnchor(pi)) continue;
        const begin = @as(usize, p.anchor_start);
        const count = @as(usize, p.anchor_count);
        var out: usize = begin;
        var j: usize = 0;
        while (j < count) {
            // One subpath: [j, e).
            var e = j + 1;
            while (e < count and !anchors[begin + e].subpath_start) : (e += 1) {}
            const closes = anchors[begin + e - 1].closes;
            const sub_out = out;
            var k = j;
            while (k < e) : (k += 1) {
                if (selection.anchors[begin + k]) continue;
                var a = anchors[begin + k];
                a.closes = false;
                if (out == sub_out) {
                    a.seg = .move;
                    a.subpath_start = true;
                } else {
                    a.subpath_start = false;
                    if (a.seg == .move) a.seg = .line;
                }
                anchors[out] = a;
                out += 1;
            }
            if (out - sub_out < 2) {
                out = sub_out;
            } else if (closes) anchors[out - 1].closes = true;
            j = e;
        }
        @memset(selection.anchors[begin .. begin + count], false);
        p.anchor_count = @intCast(out - begin);
        p.modified = true;
        if (p.anchor_count < 2) {
            p.deleted = true;
            if (edited_path == pi) edited_path = null;
            if (draft_path == pi) draft_path = -1;
        }
    }
    return true;
}

// Inserts an anchor into path `pi` at local index `j`, shifting later anchors.
fn insertAnchor(pi: usize, j: usize, a: Anchor) bool {
    if (anchor_count >= MAX_ANCHORS) return false;
    const g = @as(usize, paths[pi].anchor_start) + j;
    std.mem.copyBackwards(Anchor, anchors[g + 1 .. anchor_count + 1], anchors[g..anchor_count]);
    std.mem.copyBackwards(bool, selection.anchors[g + 1 .. anchor_count + 1], selection.anchors[g..anchor_count]);
    anchors[g] = a;
    selection.anchors[g] = false;
    anchor_count += 1;
    for (paths[0..path_count], 0..) |*other, oi| if (oi != pi and other.anchor_start >= g and (other.anchor_start > paths[pi].anchor_start)) {
        other.anchor_start += 1;
    };
    paths[pi].anchor_count += 1;
    return true;
}

// The subpath [s, e) containing local anchor index j.
const Bounds = struct { s: usize, e: usize };
fn subpathBounds(aa: []const Anchor, j: usize) Bounds {
    var s = j;
    while (s > 0 and !aa[s].subpath_start) s -= 1;
    var e = j + 1;
    while (e < aa.len and !aa[e].subpath_start) e += 1;
    return .{ .s = s, .e = e };
}
fn prevAnchor(aa: []const Anchor, j: usize) ?usize {
    const b = subpathBounds(aa, j);
    if (j > b.s) return j - 1;
    return if (aa[b.e - 1].closes and b.e - 1 > b.s) b.e - 1 else null;
}
fn nextAnchor(aa: []const Anchor, j: usize) ?usize {
    const b = subpathBounds(aa, j);
    if (j + 1 < b.e) return j + 1;
    return if (aa[j].closes and j > b.s) b.s else null;
}
// As in Illustrator, a selected anchor shows its own handles and the handles
// of its neighbours that shape the segments it touches. The Selection tool
// shows no handles.
fn handleShown(pi: usize, j: usize, out: bool) bool {
    if (editor_mode == .selection) return false;
    const p = paths[pi];
    const base = @as(usize, p.anchor_start);
    if (selection.anchors[base + j]) return true;
    const aa = pathAnchors(p);
    const other = if (out) nextAnchor(aa, j) else prevAnchor(aa, j);
    return if (other) |k| selection.anchors[base + k] else false;
}
// An open subpath's end anchor that the Pen can continue from or join to.
const Endpoint = struct { path: usize, s: usize, e: usize, at_start: bool };
fn endpointOf(pi: usize, j: usize) ?Endpoint {
    const aa = pathAnchors(paths[pi]);
    const b = subpathBounds(aa, j);
    if (aa[b.e - 1].closes) return null;
    if (j == b.s) return .{ .path = pi, .s = b.s, .e = b.e, .at_start = true };
    if (j == b.e - 1) return .{ .path = pi, .s = b.s, .e = b.e, .at_start = false };
    return null;
}
fn hitEndpoint(at: Point, exclude: usize) ?Endpoint {
    var pi = path_count;
    while (pi > 0) {
        pi -= 1;
        const p = paths[pi];
        if (pi == exclude or !p.editable or p.deleted) continue;
        const m = screenMatrix(p);
        for (pathAnchors(p), 0..) |a, j| {
            if (dist2(at, m.map(a.p)) > ANCHOR_HIT2) continue;
            if (endpointOf(pi, j)) |ep| return ep;
        }
    }
    return null;
}
// Reverses an open subpath in place, keeping every segment's shape.
fn reverseSubpath(aa: []Anchor, s: usize, e: usize) void {
    const r = aa[s..e];
    std.mem.reverse(Anchor, r);
    for (r) |*a| {
        const h = a.hin;
        a.hin = a.hout;
        a.hout = h;
        a.subpath_start = false;
        a.closes = false;
    }
    // Each segment's kind is stored on its end anchor, which is now its start.
    var k = r.len;
    while (k > 1) {
        k -= 1;
        r[k].seg = r[k - 1].seg;
    }
    r[0].seg = .move;
    r[0].subpath_start = true;
}
// Snaps a vector to the nearest multiple of 45 degrees, keeping its extent
// along that direction.
fn constrain45(v: Point) Point {
    if (v.len() < 0.000001) return v;
    const step = std.math.pi / 4.0;
    const angle = @round(std.math.atan2(v.y, v.x) / step) * step;
    const d = Point{ .x = @cos(angle), .y = @sin(angle) };
    return d.scale(v.x * d.x + v.y * d.y);
}
fn constrainedFrom(origin: Point, at: Point) Point {
    return if (shift_down) origin.add(constrain45(at.sub(origin))) else at;
}

fn dist2(a: Point, b: Point) f64 {
    const x = a.x - b.x;
    const y = a.y - b.y;
    return x * x + y * y;
}
fn hitAnchor(at: Point) ?struct { p: usize, a: usize, kind: u2 } {
    var pi = path_count;
    while (pi > 0) {
        pi -= 1;
        const p = paths[pi];
        if (!p.editable or p.deleted) continue;
        const m = screenMatrix(p);
        const aa = pathAnchors(p);
        // Handles first: they sit on top of anchors in the overlay.
        var j = aa.len;
        while (j > 0) {
            j -= 1;
            if (handleShown(pi, j, true) and dist2(aa[j].p, aa[j].hout) > EPS2 and dist2(at, m.map(aa[j].hout)) <= HANDLE_HIT2) return .{ .p = pi, .a = j, .kind = 2 };
            if (handleShown(pi, j, false) and dist2(aa[j].p, aa[j].hin) > EPS2 and dist2(at, m.map(aa[j].hin)) <= HANDLE_HIT2) return .{ .p = pi, .a = j, .kind = 1 };
        }
        j = aa.len;
        while (j > 0) {
            j -= 1;
            if (dist2(at, m.map(aa[j].p)) <= ANCHOR_HIT2) return .{ .p = pi, .a = j, .kind = 0 };
        }
    }
    return null;
}
fn segmentDistance(p: Point, a: Point, b: Point) f64 {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const l = dx * dx + dy * dy;
    if (l < 0.00001) return dist2(p, a);
    const t = @max(0, @min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l));
    return dist2(p, .{ .x = a.x + t * dx, .y = a.y + t * dy });
}
fn cubic(a: Point, c1: Point, c2: Point, b: Point, t: f64) Point {
    const u = 1 - t;
    return .{ .x = u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x, .y = u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y };
}
fn rayCrosses(p: Point, a: Point, b: Point) bool {
    if ((a.y > p.y) == (b.y > p.y)) return false;
    return p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x;
}

// One drawn segment of a path, in local coordinates.
const Segment = struct {
    p0: Point,
    c1: Point,
    c2: Point,
    p3: Point,
    curved: bool,
    // Local index of the anchor that ends the segment, or the subpath's last
    // anchor for a closing segment.
    index: usize,
    closing: bool,

    fn at(s: Segment, t: f64) Point {
        return if (s.curved) cubic(s.p0, s.c1, s.c2, s.p3, t) else s.p0.lerp(s.p3, t);
    }
    fn mapped(s: Segment, m: Matrix) Segment {
        var r = s;
        r.p0 = m.map(s.p0);
        r.c1 = m.map(s.c1);
        r.c2 = m.map(s.c2);
        r.p3 = m.map(s.p3);
        return r;
    }
    fn steps(s: Segment) usize {
        return if (s.curved) CURVE_STEPS else 1;
    }
};
const SegmentIterator = struct {
    aa: []const Anchor,
    j: usize = 1,
    first: usize = 0,
    pending_close: ?usize = null,

    fn next(it: *SegmentIterator) ?Segment {
        if (it.pending_close) |k| {
            it.pending_close = null;
            const l = it.aa[k];
            const f = it.aa[it.first];
            return .{ .p0 = l.p, .c1 = l.hout, .c2 = f.hin, .p3 = f.p, .curved = closingIsCubic(l, f), .index = k, .closing = true };
        }
        while (it.j < it.aa.len) {
            const j = it.j;
            it.j += 1;
            const b = it.aa[j];
            if (b.subpath_start) {
                it.first = j;
                continue;
            }
            if (b.closes) it.pending_close = j;
            const a = it.aa[j - 1];
            return .{ .p0 = a.p, .c1 = a.hout, .c2 = b.hin, .p3 = b.p, .curved = b.seg == .cubic, .index = j, .closing = false };
        }
        return null;
    }
};
fn pathContains(path: Path, at: Point) bool {
    if (!path.filled) return false;
    const m = screenMatrix(path);
    var inside = false;
    var it = SegmentIterator{ .aa = pathAnchors(path) };
    // Fill implicitly closes open subpaths; after a Z the pen is already there.
    var start: ?Point = null;
    var pen = Point{};
    while (it.next()) |seg_local| {
        const seg = seg_local.mapped(m);
        if (!seg.closing and seg.index - 1 == it.first) {
            if (start) |s0| if (rayCrosses(at, pen, s0)) {
                inside = !inside;
            };
            start = seg.p0;
        }
        var prev = seg.p0;
        var k: usize = 1;
        const n = seg.steps();
        while (k <= n) : (k += 1) {
            const cur = seg.at(@as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(n)));
            if (rayCrosses(at, prev, cur)) inside = !inside;
            prev = cur;
        }
        pen = prev;
    }
    if (start) |s0| if (rayCrosses(at, pen, s0)) {
        inside = !inside;
    };
    return inside;
}
const SegmentHit = struct { path: usize, seg: Segment, t: f64, screen: Point };
fn nearestOnPath(pi: usize, at: Point) ?SegmentHit {
    const p = paths[pi];
    const m = screenMatrix(p);
    var best: ?SegmentHit = null;
    var best_d: f64 = STROKE_HIT2;
    var it = SegmentIterator{ .aa = pathAnchors(p) };
    while (it.next()) |seg_local| {
        const seg = seg_local.mapped(m);
        const n = seg.steps();
        var prev = seg.p0;
        var k: usize = 1;
        while (k <= n) : (k += 1) {
            const t1 = @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(n));
            const cur = seg.at(t1);
            const d = segmentDistance(at, prev, cur);
            if (d <= best_d) {
                best_d = d;
                // Refine within this sample span.
                const t0 = t1 - 1 / @as(f64, @floatFromInt(n));
                var bt = t0;
                var bd = std.math.inf(f64);
                var r: usize = 0;
                while (r <= 16) : (r += 1) {
                    const t = t0 + (t1 - t0) * @as(f64, @floatFromInt(r)) / 16;
                    const dd = dist2(at, seg.at(t));
                    if (dd < bd) {
                        bd = dd;
                        bt = t;
                    }
                }
                best = .{ .path = pi, .seg = seg_local, .t = bt, .screen = seg.at(bt) };
            }
            prev = cur;
        }
    }
    return best;
}
fn hitPath(at: Point) ?usize {
    var pi = path_count;
    while (pi > 0) {
        pi -= 1;
        const p = paths[pi];
        if (!p.editable or p.deleted) continue;
        if (nearestOnPath(pi, at) != null) return pi;
        if (pathContains(p, at)) return pi;
    }
    return null;
}
// Anchors can be added to the segments of paths whose anchors are visible:
// with the Pen tool, or Alt-click with the Selection tool.
fn insertionTarget(at: Point) ?SegmentHit {
    switch (editor_mode) {
        .pen => if (draft_path >= 0 or command_down) return null,
        .direct => if (!alt_down) return null,
        .selection => return null,
    }
    if (hitAnchor(at) != null) return null;
    var pi = path_count;
    while (pi > 0) {
        pi -= 1;
        if (!pathShowsAnchors(pi)) continue;
        const hit = nearestOnPath(pi, at) orelse continue;
        if (hit.t < 0.001 or hit.t > 0.999) continue;
        return hit;
    }
    return null;
}
// Splits a segment without changing the path's shape.
fn splitSegment(hit: SegmentHit) ?usize {
    const p = &paths[hit.path];
    const aa = pathAnchors(p.*);
    const s = hit.seg;
    const from = if (s.closing) s.index else s.index - 1;
    var n = Anchor{ .p = s.at(hit.t), .seg = if (s.curved) .cubic else .line };
    n.hin = n.p;
    n.hout = n.p;
    var after_from_hout = aa[from].hout;
    var to_hin = s.c2;
    if (s.curved) {
        const q0 = s.p0.lerp(s.c1, hit.t);
        const q1 = s.c1.lerp(s.c2, hit.t);
        const q2 = s.c2.lerp(s.p3, hit.t);
        after_from_hout = q0;
        n.hin = q0.lerp(q1, hit.t);
        n.hout = q1.lerp(q2, hit.t);
        to_hin = q2;
    }
    if (s.closing) {
        n.closes = true;
        aa[from].closes = false;
    }
    aa[from].hout = after_from_hout;
    if (s.curved) {
        // The segment's end is either the next anchor or the subpath's first.
        var to = s.index;
        if (s.closing) {
            to = s.index;
            while (to > 0 and !aa[to].subpath_start) to -= 1;
        }
        aa[to].hin = to_hin;
    }
    const insert_at = from + 1;
    if (!insertAnchor(hit.path, insert_at, n)) return null;
    p.modified = true;
    return @as(usize, p.anchor_start) + insert_at;
}
// Alt-click on an anchor: a smooth anchor becomes a corner, and a corner gets
// smooth handles along its neighbours' direction.
fn toggleSmooth(pi: usize, j: usize) void {
    const aa = pathAnchors(paths[pi]);
    var s = j;
    while (s > 0 and !aa[s].subpath_start) s -= 1;
    var e = j;
    while (e + 1 < aa.len and !aa[e + 1].subpath_start) e += 1;
    const closed = aa[e].closes and e > s;
    const a = &aa[j];
    const prev: ?usize = if (j > s) j - 1 else if (closed) e else null;
    const next: ?usize = if (j < e) j + 1 else if (closed) s else null;
    if (dist2(a.p, a.hin) > EPS2 or dist2(a.p, a.hout) > EPS2) {
        a.hin = a.p;
        a.hout = a.p;
        if (j > s and dist2(aa[j - 1].p, aa[j - 1].hout) <= EPS2) a.seg = .line;
        if (j < e and dist2(aa[j + 1].p, aa[j + 1].hin) <= EPS2) aa[j + 1].seg = .line;
    } else {
        const pp: ?Point = if (prev) |k| aa[k].p else null;
        const np: ?Point = if (next) |k| aa[k].p else null;
        var dir: Point = undefined;
        if (pp != null and np != null) dir = np.?.sub(pp.?) else if (np) |q| dir = q.sub(a.p) else if (pp) |q| dir = a.p.sub(q) else return;
        const l = dir.len();
        if (l < 0.000001) return;
        dir = dir.scale(1 / l);
        if (pp) |q| a.hin = a.p.sub(dir.scale(a.p.sub(q).len() / 3));
        if (np) |q| a.hout = a.p.add(dir.scale(q.sub(a.p).len() / 3));
        if (j > s) a.seg = .cubic;
        if (j < e) aa[j + 1].seg = .cubic;
    }
    paths[pi].modified = true;
}

export fn pointer_event(mask: i32, x: i32, y: i32) i32 {
    if (!updating) @trap();
    const down = (mask & 1) != 0;
    const middle = (mask & 2) != 0;
    const at = Point{ .x = @floatFromInt(x), .y = @floatFromInt(y) };
    const outside = x < 0 or y < 0 or @as(f64, @floatFromInt(x)) > SURFACE_W or @as(f64, @floatFromInt(y)) > SURFACE_H;
    var changed = false;
    if (interaction_mode == .pan) {
        const held = if (pan_with_middle) middle else down;
        if (held) {
            view.e += at.x - last_pointer.x;
            view.f += at.y - last_pointer.y;
        } else interaction_mode = .idle;
        changed = true;
    } else if (middle and !middle_down and !primary_down) {
        if (root_supported) {
            interaction_mode = .pan;
            pan_with_middle = true;
        }
    } else if (down and !primary_down) {
        drag_checkpointed = false;
        drag_moved = false;
        drag_origin = at;
        drag_applied = .{};
        history.coalesce_nudge = false;
        if (y >= 8 and y <= TOOLBAR_BOTTOM and x >= 8 and x <= TOOLBAR_RIGHT) {
            const column = @min(2, @as(usize, @intCast(@max(0, x - 11))) / TOOL_W);
            setMode(@enumFromInt(column));
            changed = true;
        } else if (space_down and root_supported) {
            interaction_mode = .pan;
            pan_with_middle = false;
            changed = true;
        } else if (editor_mode == .pen) {
            changed = penPress(at);
        } else {
            changed = selectPress(at, editor_mode == .direct);
        }
    } else if (down and primary_down) {
        changed = drag(at);
    } else if (!down and primary_down) {
        changed = release(at);
    }
    if (!down and !middle) {
        const next_hover: ?Point = if (outside) null else at;
        if (interaction_mode == .idle and (hover != null or next_hover != null)) changed = changed or hoverChanges(next_hover);
        hover = next_hover;
    }
    primary_down = down;
    middle_down = middle;
    last_pointer = at;
    return if (changed) 1 else 0;
}
fn hoverKey(at: ?Point) i64 {
    const p = at orelse return -2;
    if (insertionTarget(p) != null) return -4;
    if (editor_mode != .selection) if (hitAnchor(p)) |h| if (h.kind == 0 and pathShowsAnchors(h.p)) {
        return 100000 + @as(i64, paths[h.p].anchor_start) + @as(i64, @intCast(h.a));
    };
    return if (hitPath(p)) |pi| @intCast(pi) else -1;
}
fn hoverChanges(next: ?Point) bool {
    // The pen's rubber band, target rings and cursor suffix follow the pointer.
    if (editor_mode == .pen and !command_down and (next != null or hover != null)) return true;
    const before = hoverKey(hover);
    const after = hoverKey(next);
    return before != after or after == -4;
}

// What a Pen press at a point would do, as Illustrator's pen cursor shows it.
const PenKind = enum { new_path, add, close, last, join, @"continue", insert, delete, convert, handle, select };
const PenTarget = struct { kind: PenKind, path: usize = 0, index: usize = 0, handle_kind: u2 = 0, at_start: bool = false, hit: ?SegmentHit = null };
fn penTarget(at: Point) PenTarget {
    // Ctrl/Cmd temporarily gives Direct Selection.
    if (command_down) return .{ .kind = .select };
    if (draft_path >= 0) {
        const pi: usize = @intCast(draft_path);
        const p = paths[pi];
        if (p.anchor_count > 0) {
            const aa = pathAnchors(p);
            const m = screenMatrix(p);
            const last = aa.len - 1;
            const b = subpathBounds(aa, last);
            if (last > b.s and dist2(at, m.map(aa[b.s].p)) <= ANCHOR_HIT2) return .{ .kind = .close, .path = pi, .index = b.s };
            if (dist2(at, m.map(aa[last].p)) <= ANCHOR_HIT2) return .{ .kind = .last, .path = pi, .index = last };
            if (hitEndpoint(at, pi)) |ep| return .{ .kind = .join, .path = ep.path, .index = if (ep.at_start) ep.s else ep.e - 1, .at_start = ep.at_start };
        }
        return .{ .kind = .add };
    }
    if (hitAnchor(at)) |h| {
        if (h.kind != 0) return .{ .kind = .handle, .path = h.p, .index = h.a, .handle_kind = h.kind };
        if (alt_down) return .{ .kind = .convert, .path = h.p, .index = h.a };
        if (endpointOf(h.p, h.a)) |ep| return .{ .kind = .@"continue", .path = h.p, .index = h.a, .at_start = ep.at_start };
        if (pathShowsAnchors(h.p)) return .{ .kind = .delete, .path = h.p, .index = h.a };
    }
    if (insertionTarget(at)) |hit| return .{ .kind = .insert, .path = hit.path, .hit = hit };
    return .{ .kind = .new_path };
}
// Where a Pen click puts the next anchor: Shift constrains it to 45 degrees
// from the previous anchor.
fn penPlacement(at: Point) Point {
    if (draft_path < 0) return at;
    const p = paths[@intCast(draft_path)];
    if (p.anchor_count == 0) return at;
    return constrainedFrom(screenMatrix(p).map(anchors[@as(usize, p.anchor_start) + p.anchor_count - 1].p), at);
}
fn selectOnly(pi: usize, j: usize) void {
    clearSelection();
    selection.anchors[@as(usize, paths[pi].anchor_start) + j] = true;
}
fn penPress(at: Point) bool {
    const t = penTarget(at);
    switch (t.kind) {
        .select => {
            // As in Illustrator, Ctrl/Cmd-clicking empty canvas ends the path.
            if (hitAnchor(at) == null and hitPath(at) == null) {
                finishDraft(false);
                clearSelection();
                edited_path = null;
                interaction_mode = .marquee;
                marquee_start = at;
                marquee_end = at;
                return true;
            }
            return selectPress(at, true);
        },
        .close => {
            checkpoint();
            drag_checkpointed = true;
            const p = &paths[t.path];
            anchors[@as(usize, p.anchor_start) + p.anchor_count - 1].closes = true;
            p.modified = true;
            selectOnly(t.path, t.index);
            edited_path = t.path;
            interaction_mode = .drag_pen_close;
            drag_path = @intCast(t.path);
            drag_anchor = @intCast(t.index);
            return true;
        },
        .last => {
            // The next segment leaves the last anchor straight unless the
            // press is dragged into a new out handle.
            checkpoint();
            drag_checkpointed = true;
            const a = &anchors[@as(usize, paths[t.path].anchor_start) + t.index];
            a.hout = a.p;
            paths[t.path].modified = true;
            selectOnly(t.path, t.index);
            interaction_mode = .drag_pen_last;
            drag_path = @intCast(t.path);
            drag_anchor = @intCast(t.index);
            return true;
        },
        .join => return joinDraft(t),
        .@"continue" => return continueFrom(t),
        .delete => {
            selectOnly(t.path, t.index);
            const deleted = deleteSelected();
            if (!paths[t.path].deleted) edited_path = t.path;
            return deleted;
        },
        .convert => return beginConvert(t.path, t.index),
        .handle => return grabHandle(t.path, t.index, t.handle_kind),
        .insert => return insertAndGrab(t.hit.?),
        .new_path, .add => return addPenAnchor(penPlacement(at)),
    }
}
fn addPenAnchor(at: Point) bool {
    if (!root_supported) return false;
    if (draft_path < 0 and path_count >= MAX_PATHS) return false;
    if (anchor_count >= MAX_ANCHORS) return false;
    checkpoint();
    drag_checkpointed = true;
    if (draft_path < 0) {
        clearSelection();
        paths[path_count] = newPath(@intCast(anchor_count), 0, false);
        draft_path = @intCast(path_count);
        edited_path = path_count;
        path_count += 1;
    }
    const pi: usize = @intCast(draft_path);
    const local = localMatrix(paths[pi]).map(at);
    var segment: Seg = .move;
    if (paths[pi].anchor_count != 0) {
        const previous = anchors[@as(usize, paths[pi].anchor_start) + paths[pi].anchor_count - 1];
        segment = if (dist2(previous.p, previous.hout) > EPS2) .cubic else .line;
    }
    const j = paths[pi].anchor_count;
    if (!insertAnchor(pi, j, .{ .p = local, .hin = local, .hout = local, .seg = segment, .subpath_start = j == 0 })) return false;
    paths[pi].modified = true;
    selectOnly(pi, j);
    interaction_mode = .drag_pen_handle;
    drag_path = @intCast(pi);
    drag_anchor = @intCast(j);
    // Shift-drags constrain the new handles around the placed anchor.
    drag_origin = at;
    return true;
}
// Pen on an open end: keep drawing from it. The subpath is turned so the end
// is the path's last anchor; neither change alters the drawing.
fn continueFrom(t: PenTarget) bool {
    checkpoint();
    drag_checkpointed = true;
    const p = &paths[t.path];
    const aa = pathAnchors(p.*);
    const b = subpathBounds(aa, t.index);
    if (t.at_start) reverseSubpath(aa, b.s, b.e);
    if (b.e < aa.len) std.mem.rotate(Anchor, aa[b.s..], b.e - b.s);
    p.modified = true;
    const last = aa.len - 1;
    selectOnly(t.path, last);
    draft_path = @intCast(t.path);
    edited_path = t.path;
    interaction_mode = .drag_pen_last;
    drag_path = @intCast(t.path);
    drag_anchor = @intCast(last);
    return true;
}
// Pen on another path's open end while drawing: append that subpath and end
// the drawing, as Illustrator's join does.
fn joinDraft(t: PenTarget) bool {
    const pi: usize = @intCast(draft_path);
    const oi = t.path;
    const ob = subpathBounds(pathAnchors(paths[oi]), t.index);
    const n = ob.e - ob.s;
    if (anchor_count + n > MAX_ANCHORS) return false;
    checkpoint();
    if (!t.at_start) reverseSubpath(pathAnchors(paths[oi]), ob.s, ob.e);
    const conv = localMatrix(paths[pi]).mul(screenMatrix(paths[oi]));
    var k: usize = 0;
    while (k < n) : (k += 1) {
        // insertAnchor can shift the other path, so read it afresh each time.
        var a = anchors[@as(usize, paths[oi].anchor_start) + ob.s + k];
        a.p = conv.map(a.p);
        a.hin = conv.map(a.hin);
        a.hout = conv.map(a.hout);
        a.subpath_start = false;
        a.closes = false;
        if (k == 0) {
            const last = anchors[@as(usize, paths[pi].anchor_start) + paths[pi].anchor_count - 1];
            a.seg = if (dist2(last.p, last.hout) > EPS2 or dist2(a.p, a.hin) > EPS2) .cubic else .line;
        }
        if (!insertAnchor(pi, paths[pi].anchor_count, a)) return false;
    }
    const op = &paths[oi];
    const oa = pathAnchors(op.*);
    std.mem.copyForwards(Anchor, oa[ob.s .. oa.len - n], oa[ob.e..]);
    op.anchor_count -= @intCast(n);
    op.modified = true;
    if (op.anchor_count == 0) op.deleted = true;
    paths[pi].modified = true;
    clearSelection();
    finishDraft(false);
    edited_path = pi;
    return true;
}
fn beginConvert(pi: usize, j: usize) bool {
    checkpoint();
    drag_checkpointed = true;
    selectOnly(pi, j);
    edited_path = pi;
    drag_path = @intCast(pi);
    drag_anchor = @intCast(j);
    interaction_mode = .convert_anchor;
    return true;
}
fn grabHandle(pi: usize, j: usize, kind: u2) bool {
    edited_path = pi;
    drag_path = @intCast(pi);
    drag_anchor = @intCast(j);
    interaction_mode = if (kind == 1) .drag_in_handle else .drag_out_handle;
    return true;
}
fn insertAndGrab(hit: SegmentHit) bool {
    if (anchor_count >= MAX_ANCHORS) return false;
    checkpoint();
    const ai = splitSegment(hit) orelse return false;
    clearSelection();
    selection.anchors[ai] = true;
    edited_path = hit.path;
    drag_path = @intCast(hit.path);
    drag_anchor = @intCast(ai - paths[hit.path].anchor_start);
    interaction_mode = .drag_selection;
    drag_checkpointed = true;
    return true;
}
// The segment under the pointer on the topmost path, unless a fill on top
// covers it.
fn hitSegment(at: Point) ?SegmentHit {
    var pi = path_count;
    while (pi > 0) {
        pi -= 1;
        const p = paths[pi];
        if (!p.editable or p.deleted) continue;
        if (nearestOnPath(pi, at)) |hit| return hit;
        if (pathContains(p, at)) return null;
    }
    return null;
}
fn segmentEnds(hit: SegmentHit) Bounds {
    const s = hit.seg;
    if (!s.closing) return .{ .s = s.index - 1, .e = s.index };
    return .{ .s = s.index, .e = subpathBounds(pathAnchors(paths[hit.path]), s.index).s };
}
// The Selection tool (V) works on whole paths.
fn objectPress(at: Point) bool {
    if (hitPath(at)) |pi| {
        edited_path = pi;
        if (shift_down) {
            selection.paths[pi] = !selection.paths[pi];
        } else if (!selection.paths[pi]) {
            clearSelection();
            selection.paths[pi] = true;
        }
        drag_path = @intCast(pi);
        interaction_mode = if (selection.paths[pi]) .drag_selection else .idle;
        return true;
    }
    if (!shift_down) {
        clearSelection();
        edited_path = null;
    }
    interaction_mode = .marquee;
    marquee_start = at;
    marquee_end = at;
    return true;
}
fn selectPress(at: Point, direct: bool) bool {
    if (!direct) return objectPress(at);
    if (insertionTarget(at)) |hit| return insertAndGrab(hit);
    if (hitAnchor(at)) |h| {
        if (h.kind != 0) return grabHandle(h.p, h.a, h.kind);
        if (alt_down) return beginConvert(h.p, h.a);
        edited_path = h.p;
        const ai = @as(usize, paths[h.p].anchor_start) + h.a;
        if (shift_down) {
            selection.anchors[ai] = !selection.anchors[ai];
        } else if (!selection.anchors[ai]) {
            clearSelection();
            selection.anchors[ai] = true;
        }
        selection.paths[h.p] = false;
        drag_path = @intCast(h.p);
        drag_anchor = @intCast(h.a);
        interaction_mode = if (selection.anchors[ai]) .drag_selection else .idle;
        return true;
    }
    if (hitSegment(at)) |hit| {
        // Direct Selection on a segment: a curve bends under the pointer and a
        // straight segment moves with its two anchors.
        const pi = hit.path;
        const base = @as(usize, paths[pi].anchor_start);
        const ends = segmentEnds(hit);
        edited_path = pi;
        const held = selection.anchors[base + ends.s] and selection.anchors[base + ends.e];
        if (!shift_down and !(held and !hit.seg.curved)) clearSelection();
        selection.paths[pi] = false;
        selection.anchors[base + ends.s] = true;
        selection.anchors[base + ends.e] = true;
        drag_path = @intCast(pi);
        if (hit.seg.curved) {
            reshape_hit = hit;
            interaction_mode = .reshape;
        } else interaction_mode = .drag_selection;
        return true;
    }
    if (hitPath(at)) |pi| {
        edited_path = pi;
        if (shift_down) {
            selection.paths[pi] = !selection.paths[pi];
        } else if (!selection.paths[pi]) {
            clearSelection();
            selection.paths[pi] = true;
        }
        drag_path = @intCast(pi);
        interaction_mode = if (selection.paths[pi]) .drag_selection else .idle;
        return true;
    }
    if (!shift_down) {
        clearSelection();
        edited_path = null;
    }
    interaction_mode = .marquee;
    marquee_start = at;
    marquee_end = at;
    return true;
}
fn ensureDragCheckpoint() void {
    if (drag_checkpointed) return;
    checkpoint();
    drag_checkpointed = true;
}
fn isSmooth(a: Anchor) bool {
    const u = a.hin.sub(a.p);
    const v = a.hout.sub(a.p);
    const lu = u.len();
    const lv = v.len();
    if (lu < 0.000001 or lv < 0.000001) return false;
    return u.x * v.x + u.y * v.y < 0 and @abs(u.x * v.y - u.y * v.x) <= 0.02 * lu * lv;
}
// Moves one handle. As in Illustrator, a smooth anchor stays smooth: its other
// handle turns to stay opposite and keeps its own length. Alt breaks the pair.
fn moveHandle(a: *Anchor, out: bool, to: Point) void {
    const smooth = !alt_down and isSmooth(a.*);
    if (out) a.hout = to else a.hin = to;
    if (!smooth) return;
    const moved = to.sub(a.p);
    const l = moved.len();
    if (l < 0.000001) return;
    const opposite = if (out) &a.hin else &a.hout;
    opposite.* = a.p.sub(moved.scale(opposite.*.sub(a.p).len() / l));
}
// Bends a cubic so the point at the grabbed parameter follows the pointer.
fn reshapeSegment(hit: SegmentHit, d: Point) void {
    const t = std.math.clamp(hit.t, 0.1, 0.9);
    const k = 1 / (3 * t * (1 - t) * ((1 - t) * (1 - t) + t * t));
    const aa = pathAnchors(paths[hit.path]);
    const ends = segmentEnds(hit);
    const from = &aa[ends.s];
    const to = &aa[ends.e];
    moveHandle(from, true, from.hout.add(d.scale((1 - t) * k)));
    moveHandle(to, false, to.hin.add(d.scale(t * k)));
}
fn markCubicAround(pi: usize, j: usize) void {
    const aa = pathAnchors(paths[pi]);
    if (!aa[j].subpath_start) aa[j].seg = .cubic;
    if (j + 1 < aa.len and !aa[j + 1].subpath_start) aa[j + 1].seg = .cubic;
}
fn drag(at: Point) bool {
    if (interaction_mode == .marquee) {
        marquee_end = at;
        return true;
    }
    if (drag_path < 0 or interaction_mode == .idle) return false;
    if (dist2(at, last_pointer) == 0) return false;
    drag_moved = true;
    const pi: usize = @intCast(drag_path);
    const p = &paths[pi];
    if (interaction_mode == .drag_selection) {
        ensureDragCheckpoint();
        // Shift constrains the whole drag, from where it started, to 45 degrees.
        var total = at.sub(drag_origin);
        if (shift_down) total = constrain45(total);
        const delta = total.sub(drag_applied);
        drag_applied = total;
        return moveSelection(viewInverse().mapVector(delta));
    }
    const lm = localMatrix(p.*);
    if (interaction_mode == .reshape) {
        ensureDragCheckpoint();
        reshapeSegment(reshape_hit.?, lm.map(at).sub(lm.map(last_pointer)));
        p.modified = true;
        return true;
    }
    if (drag_anchor < 0) return false;
    ensureDragCheckpoint();
    const j: usize = @intCast(drag_anchor);
    const a = &anchors[@as(usize, p.anchor_start) + j];
    const pen_drag = interaction_mode == .drag_pen_handle or interaction_mode == .drag_pen_close or interaction_mode == .drag_pen_last;
    if (space_down and pen_drag) {
        translateAnchor(a, lm.map(at).sub(lm.map(last_pointer)));
        p.modified = true;
        return true;
    }
    // Shift constrains handles to 45 degrees around their anchor.
    const local = lm.map(constrainedFrom(screenMatrix(p.*).map(a.p), at));
    const mirrored = a.p.scale(2).sub(local);
    switch (interaction_mode) {
        .drag_in_handle => {
            moveHandle(a, false, local);
            // The dragged handle's segment becomes a curve so the drag is visible.
            if (!a.subpath_start) a.seg = .cubic;
            if (isSmooth(a.*) and j + 1 < p.anchor_count and !anchors[@as(usize, p.anchor_start) + j + 1].subpath_start) anchors[@as(usize, p.anchor_start) + j + 1].seg = .cubic;
        },
        .drag_out_handle => {
            moveHandle(a, true, local);
            if (j + 1 < p.anchor_count and !anchors[@as(usize, p.anchor_start) + j + 1].subpath_start) anchors[@as(usize, p.anchor_start) + j + 1].seg = .cubic;
            if (isSmooth(a.*) and !a.subpath_start) a.seg = .cubic;
        },
        .drag_pen_handle => {
            a.hout = local;
            if (!alt_down) a.hin = mirrored;
            if (j > 0) a.seg = .cubic;
        },
        .drag_pen_close => {
            // The first anchor becomes smooth, shaping the closing curve and
            // the first segment. Alt shapes only the closing curve.
            a.hin = mirrored;
            if (!alt_down) {
                a.hout = local;
                if (j + 1 < p.anchor_count and !anchors[@as(usize, p.anchor_start) + j + 1].subpath_start) anchors[@as(usize, p.anchor_start) + j + 1].seg = .cubic;
            }
        },
        .drag_pen_last => a.hout = local,
        .convert_anchor => {
            a.hout = local;
            a.hin = mirrored;
            markCubicAround(pi, j);
        },
        else => return false,
    }
    p.modified = true;
    return true;
}
fn release(at: Point) bool {
    switch (interaction_mode) {
        .drag_pen_close => finishDraft(true),
        .convert_anchor => if (!drag_moved and drag_path >= 0) toggleSmooth(@intCast(drag_path), @intCast(drag_anchor)),
        .marquee => {
            marquee_end = at;
            const whole = editor_mode == .selection;
            for (paths[0..path_count], 0..) |*p, pi| if (p.editable and !p.deleted) {
                const m = screenMatrix(p.*);
                for (pathAnchors(p.*), p.anchor_start..) |*a, ai| {
                    const q = m.map(a.p);
                    if (q.x >= @min(marquee_start.x, at.x) and q.x <= @max(marquee_start.x, at.x) and q.y >= @min(marquee_start.y, at.y) and q.y <= @max(marquee_start.y, at.y)) {
                        if (whole) {
                            selection.paths[pi] = true;
                        } else {
                            selection.anchors[ai] = true;
                            selection.paths[pi] = false;
                        }
                    }
                }
            };
            edited_path = singleSelectedPath();
        },
        else => {},
    }
    interaction_mode = .idle;
    drag_path = -1;
    drag_anchor = -1;
    reshape_hit = null;
    return true;
}

fn testRender(s: []const u8) ![]const u8 {
    initialized = false;
    @memcpy(input_buf[0..s.len], s);
    const r = render(@intCast(s.len));
    try std.testing.expectEqual(@as(u64, 0), r >> 63);
    return output_buf[0..@intCast(r & 0xffffffff)];
}
fn rerender() []const u8 {
    const r = render(0);
    return output_buf[0..@intCast(r & 0xffffffff)];
}
fn contains(haystack: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, haystack, needle) != null;
}

test "empty input creates an SVG editor scene" {
    initialized = false;
    const r = render(0);
    try std.testing.expectEqual(@as(u64, 0), r >> 63);
    const n: usize = @intCast(r & 0xffffffff);
    try std.testing.expect(contains(output_buf[0..n], "viewBox=\"0 0 800 600\""));
}
test "relative cubic data normalizes while unrelated bytes survive" {
    const s = "<svg xmlns=\"http://www.w3.org/2000/svg\"><!--keep--><path data-x=\"yes\" d=\"m 1 2 c 3 4 5 6 7 8 s 9 10 11 12\"/></svg>";
    _ = try testRender(s);
    paths[0].modified = true;
    const out = rerender();
    try std.testing.expect(contains(out, "<!--keep-->"));
    try std.testing.expect(contains(out, "M1 2 C4 6 6 8 8 10 C10 12 17 20 19 22"));
}
test "quadratic, smooth quadratic and arc commands become editable cubics" {
    _ = try testRender("<svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M0 0 Q 30 30 60 0 T 120 0 A 10 10 0 0 1 140 0 a5 5 0 1,0 10 0z\"/></svg>");
    try std.testing.expect(paths[0].editable);
    paths[0].modified = true;
    const out = rerender();
    try std.testing.expect(contains(out, "M0 0 C20 20 40 20 60 0 C80 -20 100 -20 120 0 C"));
    try std.testing.expect(contains(out, " 140 0 C"));
    try std.testing.expect(contains(out, " 150 0 Z\""));
}
test "drawing after Z starts a subpath at the closed start" {
    _ = try testRender("<svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M10 10 L20 10 L20 20 Z L 0 30\"/></svg>");
    paths[0].modified = true;
    try std.testing.expect(contains(rerender(), "d=\"M10 10 L20 10 L20 20 Z M10 10 L0 30\""));
}
test "malformed XML is recoverable" {
    initialized = false;
    const s = "<svg><g></svg>";
    @memcpy(input_buf[0..s.len], s);
    try std.testing.expect((render(s.len) >> 63) == 1);
}
test "deleting a subpath start keeps valid path data" {
    _ = try testRender("<svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M0 0 L10 0 L10 10 Z M50 50 L60 50\"/></svg>");
    selection.anchors[paths[0].anchor_start] = true;
    updating = true;
    try std.testing.expect(deleteSelected());
    updating = false;
    try std.testing.expect(contains(rerender(), "d=\"M10 0 L10 10 Z M50 50 L60 50\""));
}
test "splitting a cubic keeps its shape" {
    _ = try testRender("<svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M0 0 C0 100 100 100 100 0\"/></svg>");
    const before = cubic(.{}, .{ .y = 100 }, .{ .x = 100, .y = 100 }, .{ .x = 100 }, 0.25);
    var it = SegmentIterator{ .aa = pathAnchors(paths[0]) };
    const seg = it.next().?;
    _ = splitSegment(.{ .path = 0, .seg = seg, .t = 0.5, .screen = .{} }).?;
    const aa = pathAnchors(paths[0]);
    try std.testing.expectEqual(@as(usize, 3), aa.len);
    const after = cubic(aa[0].p, aa[0].hout, aa[1].hin, aa[1].p, 0.5);
    try std.testing.expectApproxEqAbs(before.x, after.x, 1e-9);
    try std.testing.expectApproxEqAbs(before.y, after.y, 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 75), aa[1].p.y, 1e-9);
}

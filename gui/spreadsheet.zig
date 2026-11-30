//! A spreadsheet with formulas, range selection and a live chart.
//!
//! Cells hold text, numbers or formulas such as `=SUM(B2:D2)`, `=B8/$E$8` or
//! `=IF(B11<0, 0, B11)`. Formulas are evaluated as f64 with operator
//! precedence, ranges, absolute references and cycle detection. Selecting a
//! range charts it below the grid, and the status bar shows its sum, average
//! and count. Copy, paste and fill shift relative references the way other
//! spreadsheets do, and edits can be undone.
//!
//! The frame is laid out in points. This file builds two components that
//! share everything but their drawing primitives:
//!
//! - gui/spreadsheet.wasm renders a 2x KTX2 frame, drawing Inter from its
//!   outlines with anti-aliasing.
//! - gui/spreadsheet-svg.wasm (from gui/spreadsheet-svg.zig) writes the same
//!   frame as SVG with `<rect>`, `<path>` and `<text>`, so the host lays out the
//!   text in Inter Display. The Inter metrics here still place the caret, cut
//!   long text with an ellipsis and centre labels. Its pointer coordinates are
//!   in points rather than pixels.

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");
const regular_font = @import("inter_regular");
const bold_font = @import("inter_bold");

const SVG = @hasDecl(@import("root"), "spreadsheet_svg") and @import("root").spreadsheet_svg;

// ---------------------------------------------------------------------------
// Frame geometry, in points.

const SCALE: i32 = 2;
const SCALE_F: f32 = @floatFromInt(SCALE);
const W: i32 = 375;
const H: i32 = 667;
const RENDER_W: usize = @intCast(W * SCALE);
const RENDER_H: usize = @intCast(H * SCALE);
const PX_W: i32 = @intCast(RENDER_W);
const PX_H: i32 = @intCast(RENDER_H);
const PIXEL_BYTES: usize = RENDER_W * RENDER_H * 4;
// The busiest SVG frames (every cell filled with escaped text, or a dashed
// marquee round the whole view) stay well under this.
const SVG_CAP: usize = 256 * 1024;
const OUTPUT_BYTES: usize = if (SVG) SVG_CAP else ktx.HEADER_SIZE + PIXEL_BYTES;
const OUTPUT_CONTENT_TYPE = if (SVG) "image/svg+xml" else ktx.CONTENT_TYPE;
// Pointer events arrive in output units: pixels for KTX2, points for SVG.
const POINTER_SCALE: i32 = if (SVG) 1 else SCALE;

const TITLE_H: i32 = 44;
const FORMULA_Y: i32 = TITLE_H;
const FORMULA_H: i32 = 40;
const GRID_Y: i32 = FORMULA_Y + FORMULA_H;
const COL_HEAD_H: i32 = 22;
const BODY_Y: i32 = GRID_Y + COL_HEAD_H;
const ROW_H: i32 = 24;
const ROW_HEAD_W: i32 = 30;
const VISIBLE_ROWS: i32 = 14;
const BODY_BOTTOM: i32 = BODY_Y + VISIBLE_ROWS * ROW_H;
const STATUS_H: i32 = 28;
const CHART_Y: i32 = BODY_BOTTOM;
const CHART_H: i32 = H - STATUS_H - CHART_Y;
const CELL_PAD: f32 = 6;
const CELL_TEXT_SIZE: f32 = 13;
const FIELD_X: i32 = 100;

const BTN_Y: i32 = 9;
const BTN_H: i32 = 26;

// ---------------------------------------------------------------------------
// Input constants.

const FLAG_KEY_DOWN: i32 = 1 << 0;
const FLAG_SHIFT: i32 = 1 << 2;
const FLAG_CTRL: i32 = 1 << 3;
const FLAG_META: i32 = 1 << 5;
const BTN_PRIMARY: i32 = 1 << 0;

const XK_HOME: i32 = 0xFF50;
const XK_LEFT: i32 = 0xFF51;
const XK_UP: i32 = 0xFF52;
const XK_RIGHT: i32 = 0xFF53;
const XK_DOWN: i32 = 0xFF54;
const XK_PAGE_UP: i32 = 0xFF55;
const XK_PAGE_DOWN: i32 = 0xFF56;
const XK_END: i32 = 0xFF57;
const XK_RETURN: i32 = 0xFF0D;
const XK_KP_ENTER: i32 = 0xFF8D;
const XK_BACKSPACE: i32 = 0xFF08;
const XK_DELETE: i32 = 0xFFFF;
const XK_TAB: i32 = 0xFF09;
const XK_ISO_LEFT_TAB: i32 = 0xFE20;
const XK_ESCAPE: i32 = 0xFF1B;
const XK_F2: i32 = 0xFFBF;
const DOUBLE_CLICK_MS: i64 = 360;
const BLINK_INTERVAL_MS: i64 = 500;

// ---------------------------------------------------------------------------
// Colours.

const Color = [4]u8;

fn rgb(r: u8, g: u8, b: u8) Color {
    return .{ r, g, b, 0xFF };
}

const C_WHITE = rgb(0xFF, 0xFF, 0xFF);
const C_CHROME = rgb(0xF6, 0xF7, 0xF9);
const C_LINE = rgb(0xDF, 0xE2, 0xE7);
const C_GRIDLINE = rgb(0xEA, 0xEC, 0xEF);
const C_AXIS = rgb(0xC9, 0xCE, 0xD6);
const C_HEAD_BG = rgb(0xF8, 0xF9, 0xFA);
const C_HEAD_TEXT = rgb(0x70, 0x77, 0x83);
const C_TEXT = rgb(0x1D, 0x21, 0x27);
const C_MUTED = rgb(0x5F, 0x67, 0x73);
const C_FAINT = rgb(0x9A, 0xA1, 0xAC);
const C_ACCENT = rgb(0x1A, 0x73, 0xE8);
const C_ACCENT_SOFT = rgb(0xE6, 0xEF, 0xFD);
const C_ACCENT_TEXT = rgb(0x17, 0x5C, 0xC4);
const C_ERROR = rgb(0xD2, 0x34, 0x2A);

const SERIES = [_]Color{
    rgb(0x1A, 0x73, 0xE8),
    rgb(0x0F, 0xA9, 0x7E),
    rgb(0xF2, 0x9D, 0x1B),
    rgb(0x8B, 0x5C, 0xF6),
};

// ---------------------------------------------------------------------------
// Sheet model.

const ROWS: usize = 64;
const COLS: usize = 16;
const CELL_CAP: usize = 48;

const Cell = struct {
    len: u8 = 0,
    bold: bool = false,
    bytes: [CELL_CAP]u8 = [_]u8{0} ** CELL_CAP,

    fn text(self: *const Cell) []const u8 {
        return self.bytes[0..self.len];
    }

    fn set(self: *Cell, t: []const u8) void {
        const n = @min(t.len, CELL_CAP);
        @memcpy(self.bytes[0..n], t[0..n]);
        self.len = @intCast(n);
    }
};

const Sheet = [ROWS][COLS]Cell;

const Range = struct {
    r0: i32,
    c0: i32,
    r1: i32,
    c1: i32,

    fn single(self: Range) bool {
        return self.r0 == self.r1 and self.c0 == self.c1;
    }

    fn contains(self: Range, r: i32, c: i32) bool {
        return r >= self.r0 and r <= self.r1 and c >= self.c0 and c <= self.c1;
    }
};

var output_buf: [OUTPUT_BYTES]u8 = undefined;
var sheet: Sheet = undefined;

const UNDO_CAP: usize = 12;
var undo_stack: [UNDO_CAP]Sheet = undefined;
var undo_len: usize = 0;
var redo_stack: [UNDO_CAP]Sheet = undefined;
var redo_len: usize = 0;

var clip_cells: Sheet = undefined;
var clip_rows: i32 = 0;
var clip_cols: i32 = 0;
var clip_src_r: i32 = 0;
var clip_src_c: i32 = 0;
var marquee: ?Range = null;

// The anchor is the active cell that edits go to; the end is the corner a
// shift-selection moves.
var anchor_r: i32 = 0;
var anchor_c: i32 = 0;
var end_r: i32 = 0;
var end_c: i32 = 0;
var scroll_row: i32 = 0;
var scroll_col: i32 = 0;

const EditMode = enum { none, enter, edit };
var edit_mode: EditMode = .none;
var edit_buf: [CELL_CAP]u8 = [_]u8{0} ** CELL_CAP;
var edit_len: usize = 0;
var caret: usize = 0;

// Clicking cells while typing a formula inserts references ("point mode").
var pointing: bool = false;
var point_start: usize = 0;
var point_len: usize = 0;
var point_r: i32 = 0;
var point_c: i32 = 0;

const Drag = enum { none, cells, cols, rows, point };
var drag: Drag = .none;
var primary_down: bool = false;
var last_click_ms: i64 = -1000000;
var last_click_r: i32 = -1;
var last_click_c: i32 = -1;

var blink_on: bool = true;
var next_blink_at_ms: i64 = 0;
var initialized: bool = false;
const Phase = enum { initializing, ready, updating };
var phase: Phase = .initializing;
var begun_at_ms: i64 = 0;
var committed_at_ms: i64 = 0;
var time_advanced: bool = false;

// ---------------------------------------------------------------------------
// Content exports.

export fn input_ptr() u32 {
    return 0;
}

export fn input_bytes_cap() u32 {
    return 0;
}

fn outputCap() callconv(.c) u32 {
    return @as(u32, @intCast(OUTPUT_BYTES));
}

comptime {
    @export(&outputCap, .{ .name = if (SVG) "output_utf8_cap" else "output_bytes_cap" });
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

fn renderImpl(input_size: u32) u32 {
    if (input_size != 0) @trap();
    if (phase != .initializing and phase != .ready) @trap();
    ensureInit();
    if (SVG) {
        svg_n = 0;
        svg_clip_id = 0;
        svgOpen();
        drawFrame();
        svg.str("</g></svg>");
        phase = .ready;
        return @intCast(svg_n);
    }
    _ = ktx.writeHeader(&output_buf, RENDER_W, RENDER_H) orelse @trap();
    drawFrame();
    phase = .ready;
    return @intCast(OUTPUT_BYTES);
}

export fn render(input_size: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    return .{
        .output_size = renderImpl(input_size),
        .output_ptr = @intCast(@intFromPtr(&output_buf[0])),
        .failed = 0,
    };
}

// ---------------------------------------------------------------------------
// Time and Events exports.

export fn begin_update_at(now_ms: i64) void {
    if (phase != .ready or now_ms <= committed_at_ms) @trap();
    begun_at_ms = now_ms;
    time_advanced = false;
    phase = .updating;
}

export fn finish_update() i64 {
    if (phase != .updating) @trap();
    advanceUpdateTime();
    committed_at_ms = begun_at_ms;
    phase = .ready;
    return if (edit_mode != .none and next_blink_at_ms > begun_at_ms) next_blink_at_ms else begun_at_ms;
}

export fn key_event(x11_key: i32, flags: i32) i32 {
    requireEventPhase();
    advanceUpdateTime();
    if ((flags & FLAG_KEY_DOWN) == 0) return 0;
    const shift = (flags & FLAG_SHIFT) != 0;
    const command = (flags & (FLAG_CTRL | FLAG_META)) != 0;
    const handled = if (command)
        handleShortcut(x11_key, shift)
    else if (edit_mode != .none)
        handleEditKey(x11_key, shift)
    else
        handleGridKey(x11_key, shift);
    if (handled) touch(begun_at_ms);
    return @intFromBool(handled);
}

export fn pointer_event(button_mask: i32, x_px: i32, y_px: i32) i32 {
    requireEventPhase();
    advanceUpdateTime();
    const x = @divFloor(x_px, POINTER_SCALE);
    const y = @divFloor(y_px, POINTER_SCALE);
    if ((button_mask & BTN_PRIMARY) == 0) {
        primary_down = false;
        drag = .none;
        return 0;
    }
    const handled = if (primary_down) handleDrag(x, y) else handlePress(x, y);
    primary_down = true;
    if (handled) touch(begun_at_ms);
    return @intFromBool(handled);
}

fn requireEventPhase() void {
    if (phase != .updating) @trap();
}

fn advanceUpdateTime() void {
    if (time_advanced) return;
    time_advanced = true;
    if (edit_mode == .none) {
        next_blink_at_ms = 0;
        return;
    }
    if (next_blink_at_ms > 0 and begun_at_ms >= next_blink_at_ms) {
        blink_on = !blink_on;
        next_blink_at_ms = begun_at_ms +| BLINK_INTERVAL_MS;
    }
}

fn touch(now_ms: i64) void {
    blink_on = true;
    next_blink_at_ms = if (edit_mode != .none) now_ms +| BLINK_INTERVAL_MS else 0;
}

// ---------------------------------------------------------------------------
// Starting sheet: a quarter's household budget.

fn ensureInit() void {
    if (initialized) return;
    initialized = true;
    for (&sheet) |*row| {
        for (row) |*cell| cell.* = .{};
    }
    const seed = [_]struct { []const u8, []const []const u8 }{
        .{ "A1", &.{ "Category", "Jan", "Feb", "Mar", "Total" } },
        .{ "A2", &.{ "Rent", "1200", "1200", "1200", "=SUM(B2:D2)" } },
        .{ "A3", &.{ "Groceries", "420", "386", "455", "=SUM(B3:D3)" } },
        .{ "A4", &.{ "Utilities", "160", "148", "132", "=SUM(B4:D4)" } },
        .{ "A5", &.{ "Transport", "95", "120", "88", "=SUM(B5:D5)" } },
        .{ "A6", &.{ "Leisure", "140", "210", "165", "=SUM(B6:D6)" } },
        .{ "A8", &.{ "Total", "=SUM(B2:B6)", "=SUM(C2:C6)", "=SUM(D2:D6)", "=SUM(E2:E6)" } },
        .{ "A9", &.{ "Average", "=AVERAGE(B2:B6)", "=AVERAGE(C2:C6)", "=AVERAGE(D2:D6)", "=AVERAGE(E2:E6)" } },
        .{ "A10", &.{ "Budget", "2200", "2200", "2200", "=SUM(B10:D10)" } },
        .{ "A11", &.{ "Left over", "=B10-B8", "=C10-C8", "=D10-D8", "=E10-E8" } },
    };
    for (seed) |entry| {
        const ref = lexRef(entry[0], 0).?;
        for (entry[1], 0..) |t, k| sheet[@intCast(ref.r)][@as(usize, @intCast(ref.c)) + k].set(t);
    }
    for (0..5) |c| {
        sheet[0][c].bold = true;
        sheet[7][c].bold = true;
    }
    anchor_r = 1;
    anchor_c = 1;
    end_r = 5;
    end_c = 3;
    markDirty();
}

// ---------------------------------------------------------------------------
// Selection and movement.

fn selRange() Range {
    return .{
        .r0 = @min(anchor_r, end_r),
        .c0 = @min(anchor_c, end_c),
        .r1 = @max(anchor_r, end_r),
        .c1 = @max(anchor_c, end_c),
    };
}

const MAX_ROW: i32 = @intCast(ROWS - 1);
const MAX_COL: i32 = @intCast(COLS - 1);

fn moveTo(r: i32, c: i32) void {
    anchor_r = std.math.clamp(r, 0, MAX_ROW);
    anchor_c = std.math.clamp(c, 0, MAX_COL);
    end_r = anchor_r;
    end_c = anchor_c;
    ensureVisible(anchor_r, anchor_c);
}

fn extendTo(r: i32, c: i32) void {
    end_r = std.math.clamp(r, 0, MAX_ROW);
    end_c = std.math.clamp(c, 0, MAX_COL);
    ensureVisible(end_r, end_c);
}

fn colWidth(c: i32) i32 {
    return if (c == 0) 88 else 64;
}

fn ensureVisible(r: i32, c: i32) void {
    if (r < scroll_row) scroll_row = r;
    if (r >= scroll_row + VISIBLE_ROWS) scroll_row = r - VISIBLE_ROWS + 1;
    scroll_row = std.math.clamp(scroll_row, 0, @as(i32, @intCast(ROWS)) - VISIBLE_ROWS);
    if (c < scroll_col) scroll_col = c;
    while (scroll_col < c) {
        var right: i32 = ROW_HEAD_W;
        var k = scroll_col;
        while (k <= c) : (k += 1) right += colWidth(k);
        if (right <= W) break;
        scroll_col += 1;
    }
}

fn isFilled(r: i32, c: i32) bool {
    return sheet[@intCast(r)][@intCast(c)].len > 0;
}

/// Ctrl+arrow: jump to the edge of the current block of filled cells, or to
/// the next filled cell, or to the sheet edge.
fn jumpEdge(r: i32, c: i32, dr: i32, dc: i32) [2]i32 {
    var rr = r;
    var cc = c;
    const inBounds = struct {
        fn f(a: i32, b: i32) bool {
            return a >= 0 and a <= MAX_ROW and b >= 0 and b <= MAX_COL;
        }
    }.f;
    if (!inBounds(rr + dr, cc + dc)) return .{ rr, cc };
    if (isFilled(rr, cc) and isFilled(rr + dr, cc + dc)) {
        while (inBounds(rr + dr, cc + dc) and isFilled(rr + dr, cc + dc)) {
            rr += dr;
            cc += dc;
        }
        return .{ rr, cc };
    }
    rr += dr;
    cc += dc;
    while (inBounds(rr + dr, cc + dc) and !isFilled(rr, cc)) {
        rr += dr;
        cc += dc;
    }
    return .{ rr, cc };
}

// ---------------------------------------------------------------------------
// Keys.

fn handleGridKey(key: i32, shift: bool) bool {
    switch (key) {
        XK_LEFT, XK_RIGHT, XK_UP, XK_DOWN => {
            const d = arrowDelta(key);
            if (shift) extendTo(end_r + d[0], end_c + d[1]) else moveTo(anchor_r + d[0], anchor_c + d[1]);
        },
        XK_TAB => moveTo(anchor_r, anchor_c + @as(i32, if (shift) -1 else 1)),
        XK_ISO_LEFT_TAB => moveTo(anchor_r, anchor_c - 1),
        XK_RETURN, XK_KP_ENTER => moveTo(anchor_r + @as(i32, if (shift) -1 else 1), anchor_c),
        XK_HOME => if (shift) extendTo(end_r, 0) else moveTo(anchor_r, 0),
        XK_END => {
            const last = lastFilledCol(if (shift) end_r else anchor_r);
            if (shift) extendTo(end_r, last) else moveTo(anchor_r, last);
        },
        XK_PAGE_UP, XK_PAGE_DOWN => {
            const d: i32 = if (key == XK_PAGE_UP) -VISIBLE_ROWS else VISIBLE_ROWS;
            scroll_row = std.math.clamp(scroll_row + d, 0, @as(i32, @intCast(ROWS)) - VISIBLE_ROWS);
            if (shift) extendTo(end_r + d, end_c) else moveTo(anchor_r + d, anchor_c);
        },
        XK_F2 => beginEdit(.edit, true),
        XK_BACKSPACE, XK_DELETE => clearRange(selRange()),
        XK_ESCAPE => {
            if (marquee == null and selRange().single()) return false;
            marquee = null;
            moveTo(anchor_r, anchor_c);
        },
        else => {
            var enc: [4]u8 = undefined;
            const n = encodeKey(key, &enc);
            if (n == 0) return false;
            beginEdit(.enter, false);
            insertEdit(enc[0..n]);
        },
    }
    return true;
}

fn arrowDelta(key: i32) [2]i32 {
    return switch (key) {
        XK_LEFT => .{ 0, -1 },
        XK_RIGHT => .{ 0, 1 },
        XK_UP => .{ -1, 0 },
        else => .{ 1, 0 },
    };
}

fn lastFilledCol(r: i32) i32 {
    var c: i32 = MAX_COL;
    while (c > 0 and !isFilled(r, c)) c -= 1;
    return c;
}

fn handleEditKey(key: i32, shift: bool) bool {
    switch (key) {
        XK_RETURN, XK_KP_ENTER => {
            commitEdit();
            moveTo(anchor_r + @as(i32, if (shift) -1 else 1), anchor_c);
        },
        XK_TAB, XK_ISO_LEFT_TAB => {
            commitEdit();
            moveTo(anchor_r, anchor_c + @as(i32, if (shift or key == XK_ISO_LEFT_TAB) -1 else 1));
        },
        XK_ESCAPE => cancelEdit(),
        XK_BACKSPACE => {
            if (caret == 0) return true;
            const start = prevBoundary(edit_buf[0..edit_len], caret);
            deleteEdit(start, caret);
            caret = start;
        },
        XK_DELETE => {
            if (caret >= edit_len) return true;
            deleteEdit(caret, nextBoundary(edit_buf[0..edit_len], caret));
        },
        XK_LEFT, XK_RIGHT, XK_UP, XK_DOWN => {
            if (edit_mode == .enter) {
                commitEdit();
                const d = arrowDelta(key);
                moveTo(anchor_r + d[0], anchor_c + d[1]);
                return true;
            }
            pointing = false;
            caret = switch (key) {
                XK_LEFT => prevBoundary(edit_buf[0..edit_len], caret),
                XK_RIGHT => nextBoundary(edit_buf[0..edit_len], caret),
                XK_UP => 0,
                else => edit_len,
            };
        },
        XK_HOME => {
            pointing = false;
            caret = 0;
        },
        XK_END => {
            pointing = false;
            caret = edit_len;
        },
        XK_F2 => edit_mode = if (edit_mode == .edit) .enter else .edit,
        else => {
            var enc: [4]u8 = undefined;
            const n = encodeKey(key, &enc);
            if (n == 0) return false;
            insertEdit(enc[0..n]);
        },
    }
    return true;
}

fn handleShortcut(key: i32, shift: bool) bool {
    if (edit_mode != .none) return false;
    switch (key) {
        'c', 'C' => copySelection(),
        'x', 'X' => {
            copySelection();
            clearRange(selRange());
            marquee = null;
        },
        'v', 'V' => pasteClipboard(),
        'z', 'Z' => if (shift) redo() else undo(),
        'y', 'Y' => redo(),
        'b', 'B' => toggleBold(),
        'd', 'D' => fill(true),
        'r', 'R' => fill(false),
        'a', 'A' => {
            anchor_r = 0;
            anchor_c = 0;
            end_r = MAX_ROW;
            end_c = MAX_COL;
        },
        XK_HOME => moveTo(0, 0),
        XK_LEFT, XK_RIGHT, XK_UP, XK_DOWN => {
            const d = arrowDelta(key);
            if (shift) {
                const p = jumpEdge(end_r, end_c, d[0], d[1]);
                extendTo(p[0], p[1]);
            } else {
                const p = jumpEdge(anchor_r, anchor_c, d[0], d[1]);
                moveTo(p[0], p[1]);
            }
        },
        else => return false,
    }
    return true;
}

/// Encodes a printable X11 keysym (ASCII, Latin-1 or a Unicode keysym the
/// font covers) as UTF-8. Returns 0 for anything else.
fn encodeKey(key: i32, out: *[4]u8) usize {
    var cp: u32 = 0;
    if (key >= 0x20 and key <= 0x7E) {
        cp = @intCast(key);
    } else if (key >= 0xA0 and key <= 0xFF) {
        cp = @intCast(key);
    } else if ((key & @as(i32, @bitCast(@as(u32, 0xFF000000)))) == 0x01000000) {
        cp = @as(u32, @intCast(key)) & 0x00FFFFFF;
        if (regular_font.glyphIndex(cp) == null) return 0;
    } else if (key == 0x20AC) {
        cp = 0x20AC;
    } else return 0;
    return std.unicode.utf8Encode(@intCast(cp), out) catch 0;
}

// ---------------------------------------------------------------------------
// Editing.

fn beginEdit(mode: EditMode, keep_existing: bool) void {
    edit_mode = mode;
    edit_len = 0;
    pointing = false;
    marquee = null;
    end_r = anchor_r;
    end_c = anchor_c;
    if (keep_existing) {
        const t = activeCell().text();
        @memcpy(edit_buf[0..t.len], t);
        edit_len = t.len;
    }
    caret = edit_len;
}

fn insertEdit(bytes: []const u8) void {
    pointing = false;
    insertAt(caret, bytes);
}

fn insertAt(at: usize, bytes: []const u8) void {
    if (edit_len + bytes.len > CELL_CAP) return;
    std.mem.copyBackwards(u8, edit_buf[at + bytes.len .. edit_len + bytes.len], edit_buf[at..edit_len]);
    @memcpy(edit_buf[at .. at + bytes.len], bytes);
    edit_len += bytes.len;
    if (caret >= at) caret += bytes.len;
}

fn deleteEdit(start: usize, stop: usize) void {
    pointing = false;
    removeRange(start, stop);
}

fn removeRange(start: usize, stop: usize) void {
    std.mem.copyForwards(u8, edit_buf[start .. edit_len - (stop - start)], edit_buf[stop..edit_len]);
    edit_len -= stop - start;
    if (caret > stop) caret -= stop - start else if (caret > start) caret = start;
}

fn commitEdit() void {
    if (edit_mode == .none) return;
    const cell = activeCell();
    if (!std.mem.eql(u8, cell.text(), edit_buf[0..edit_len])) {
        pushUndo();
        cell.set(edit_buf[0..edit_len]);
        markDirty();
    }
    edit_mode = .none;
    pointing = false;
    next_blink_at_ms = 0;
}

fn cancelEdit() void {
    edit_mode = .none;
    pointing = false;
    next_blink_at_ms = 0;
}

fn activeCell() *Cell {
    return &sheet[@intCast(anchor_r)][@intCast(anchor_c)];
}

/// Clicking a cell inserts a reference when the caret follows an operator in
/// a formula.
fn canPoint() bool {
    if (edit_mode == .none or edit_len == 0 or edit_buf[0] != '=') return false;
    if (pointing) return true;
    if (caret == 0) return false;
    var i = caret;
    while (i > 1 and edit_buf[i - 1] == ' ') i -= 1;
    return std.mem.indexOfScalar(u8, "=+-*/^(,:<>&", edit_buf[i - 1]) != null;
}

fn pointAt(r: i32, c: i32, extend: bool) void {
    if (!pointing) {
        pointing = true;
        point_start = caret;
        point_len = 0;
        point_r = r;
        point_c = c;
    }
    if (!extend) {
        point_r = r;
        point_c = c;
    }
    var buf: [16]u8 = undefined;
    const rg = Range{ .r0 = @min(point_r, r), .c0 = @min(point_c, c), .r1 = @max(point_r, r), .c1 = @max(point_c, c) };
    const text = rangeName(rg, &buf);
    removeRange(point_start, point_start + point_len);
    caret = point_start;
    if (edit_len + text.len > CELL_CAP) {
        point_len = 0;
        return;
    }
    insertAt(point_start, text);
    point_len = text.len;
    caret = point_start + point_len;
}

// ---------------------------------------------------------------------------
// Sheet edits: undo, clear, copy, paste, fill, bold.

fn pushUndo() void {
    if (undo_len == UNDO_CAP) {
        std.mem.copyForwards(Sheet, undo_stack[0 .. UNDO_CAP - 1], undo_stack[1..UNDO_CAP]);
        undo_len -= 1;
    }
    undo_stack[undo_len] = sheet;
    undo_len += 1;
    redo_len = 0;
}

fn undo() void {
    if (undo_len == 0) return;
    if (redo_len == UNDO_CAP) {
        std.mem.copyForwards(Sheet, redo_stack[0 .. UNDO_CAP - 1], redo_stack[1..UNDO_CAP]);
        redo_len -= 1;
    }
    redo_stack[redo_len] = sheet;
    redo_len += 1;
    undo_len -= 1;
    sheet = undo_stack[undo_len];
    marquee = null;
    markDirty();
}

fn redo() void {
    if (redo_len == 0) return;
    if (undo_len == UNDO_CAP) {
        std.mem.copyForwards(Sheet, undo_stack[0 .. UNDO_CAP - 1], undo_stack[1..UNDO_CAP]);
        undo_len -= 1;
    }
    undo_stack[undo_len] = sheet;
    undo_len += 1;
    redo_len -= 1;
    sheet = redo_stack[redo_len];
    marquee = null;
    markDirty();
}

fn rangeHasContent(rg: Range) bool {
    var r = rg.r0;
    while (r <= rg.r1) : (r += 1) {
        var c = rg.c0;
        while (c <= rg.c1) : (c += 1) {
            if (isFilled(r, c)) return true;
        }
    }
    return false;
}

fn clearRange(rg: Range) void {
    if (!rangeHasContent(rg)) return;
    pushUndo();
    var r = rg.r0;
    while (r <= rg.r1) : (r += 1) {
        var c = rg.c0;
        while (c <= rg.c1) : (c += 1) sheet[@intCast(r)][@intCast(c)].len = 0;
    }
    markDirty();
}

fn copySelection() void {
    const rg = selRange();
    clip_rows = rg.r1 - rg.r0 + 1;
    clip_cols = rg.c1 - rg.c0 + 1;
    clip_src_r = rg.r0;
    clip_src_c = rg.c0;
    var i: i32 = 0;
    while (i < clip_rows) : (i += 1) {
        var j: i32 = 0;
        while (j < clip_cols) : (j += 1) {
            clip_cells[@intCast(i)][@intCast(j)] = sheet[@intCast(rg.r0 + i)][@intCast(rg.c0 + j)];
        }
    }
    marquee = rg;
}

fn pasteClipboard() void {
    if (clip_rows == 0) return;
    pushUndo();
    const dr = anchor_r - clip_src_r;
    const dc = anchor_c - clip_src_c;
    var i: i32 = 0;
    while (i < clip_rows and anchor_r + i <= MAX_ROW) : (i += 1) {
        var j: i32 = 0;
        while (j < clip_cols and anchor_c + j <= MAX_COL) : (j += 1) {
            sheet[@intCast(anchor_r + i)][@intCast(anchor_c + j)] = shiftCell(&clip_cells[@intCast(i)][@intCast(j)], dr, dc);
        }
    }
    end_r = @min(MAX_ROW, anchor_r + clip_rows - 1);
    end_c = @min(MAX_COL, anchor_c + clip_cols - 1);
    marquee = null;
    markDirty();
}

/// Ctrl+D copies the top row of the selection down; Ctrl+R copies the left
/// column right. References shift as they would when pasted.
fn fill(down: bool) void {
    const rg = selRange();
    if ((down and rg.r0 == rg.r1) or (!down and rg.c0 == rg.c1)) return;
    pushUndo();
    var r = rg.r0;
    while (r <= rg.r1) : (r += 1) {
        var c = rg.c0;
        while (c <= rg.c1) : (c += 1) {
            const sr = if (down) rg.r0 else r;
            const sc = if (down) c else rg.c0;
            if (sr == r and sc == c) continue;
            const src = sheet[@intCast(sr)][@intCast(sc)];
            sheet[@intCast(r)][@intCast(c)] = shiftCell(&src, r - sr, c - sc);
        }
    }
    markDirty();
}

fn toggleBold() void {
    const rg = selRange();
    const make_bold = !activeCell().bold;
    pushUndo();
    var r = rg.r0;
    while (r <= rg.r1) : (r += 1) {
        var c = rg.c0;
        while (c <= rg.c1) : (c += 1) sheet[@intCast(r)][@intCast(c)].bold = make_bold;
    }
}

fn shiftCell(src: *const Cell, dr: i32, dc: i32) Cell {
    var out = src.*;
    const t = src.text();
    if (t.len > 0 and t[0] == '=') {
        out.len = @intCast(shiftFormula(t, dr, dc, &out.bytes));
    }
    return out;
}

/// Moves every relative reference in a formula by (dr, dc). `$` pins a column
/// or row. References pushed off the sheet become `#REF!`.
fn shiftFormula(s: []const u8, dr: i32, dc: i32, out: *[CELL_CAP]u8) usize {
    var w = Writer{ .buf = out };
    var i: usize = 0;
    while (i < s.len) {
        const ch = s[i];
        const boundary = i == 0 or !isIdentChar(s[i - 1]);
        if (boundary and (isAlpha(ch) or ch == '$')) {
            if (lexRef(s, i)) |ref| {
                const nr = if (ref.abs_r) ref.r else ref.r + dr;
                const nc = if (ref.abs_c) ref.c else ref.c + dc;
                if (!refValid(nr, nc)) {
                    w.str("#REF!");
                } else {
                    if (ref.abs_c) w.byte('$');
                    var cb: [2]u8 = undefined;
                    w.str(colLabel(nc, &cb));
                    if (ref.abs_r) w.byte('$');
                    w.int(nr + 1);
                }
                i = ref.end;
                continue;
            }
            while (i < s.len and isIdentChar(s[i])) : (i += 1) w.byte(s[i]);
            continue;
        }
        w.byte(ch);
        i += 1;
    }
    return w.n;
}

const Writer = struct {
    buf: []u8,
    n: usize = 0,

    fn byte(self: *Writer, b: u8) void {
        if (self.n >= self.buf.len) return;
        self.buf[self.n] = b;
        self.n += 1;
    }

    fn str(self: *Writer, s: []const u8) void {
        for (s) |b| self.byte(b);
    }

    fn int(self: *Writer, v: i64) void {
        var tmp: [20]u8 = undefined;
        var a: u64 = @abs(v);
        var k: usize = 0;
        if (a == 0) {
            tmp[0] = '0';
            k = 1;
        }
        while (a > 0) : (a /= 10) {
            tmp[k] = @intCast('0' + a % 10);
            k += 1;
        }
        if (v < 0) self.byte('-');
        while (k > 0) {
            k -= 1;
            self.byte(tmp[k]);
        }
    }

    fn slice(self: *const Writer) []const u8 {
        return self.buf[0..self.n];
    }
};

// ---------------------------------------------------------------------------
// References.

fn isAlpha(ch: u8) bool {
    return (ch >= 'A' and ch <= 'Z') or (ch >= 'a' and ch <= 'z');
}

fn isDigit(ch: u8) bool {
    return ch >= '0' and ch <= '9';
}

fn isIdentChar(ch: u8) bool {
    return isAlpha(ch) or isDigit(ch) or ch == '$' or ch == '_' or ch == '.';
}

fn upper(ch: u8) u8 {
    return if (ch >= 'a' and ch <= 'z') ch - 32 else ch;
}

fn refValid(r: i32, c: i32) bool {
    return r >= 0 and r <= MAX_ROW and c >= 0 and c <= MAX_COL;
}

const LexedRef = struct { end: usize, r: i32, c: i32, abs_r: bool, abs_c: bool };

/// Reads a reference such as `B2`, `$B$2` or `AA10` at `start`. The result
/// may lie off the sheet; check it with `refValid`.
fn lexRef(s: []const u8, start: usize) ?LexedRef {
    var i = start;
    var abs_c = false;
    if (i < s.len and s[i] == '$') {
        abs_c = true;
        i += 1;
    }
    const ls = i;
    while (i < s.len and isAlpha(s[i])) i += 1;
    const letters = i - ls;
    if (letters == 0 or letters > 2) return null;
    var abs_r = false;
    if (i < s.len and s[i] == '$') {
        abs_r = true;
        i += 1;
    }
    const ds = i;
    var row: i32 = 0;
    while (i < s.len and isDigit(s[i])) : (i += 1) {
        if (row < 1_000_000) row = row * 10 + @as(i32, s[i] - '0');
    }
    if (i == ds) return null;
    if (i < s.len and (isAlpha(s[i]) or s[i] == '(' or s[i] == '_' or s[i] == '.')) return null;
    var col: i32 = @as(i32, upper(s[ls]) - 'A');
    if (letters == 2) col = (col + 1) * 26 + @as(i32, upper(s[ls + 1]) - 'A');
    return .{ .end = i, .r = row - 1, .c = col, .abs_r = abs_r, .abs_c = abs_c };
}

fn colLabel(c: i32, buf: *[2]u8) []const u8 {
    if (c < 26) {
        buf[0] = @intCast('A' + c);
        return buf[0..1];
    }
    buf[0] = @intCast('A' + @divTrunc(c, 26) - 1);
    buf[1] = @intCast('A' + @mod(c, 26));
    return buf[0..2];
}

fn cellName(r: i32, c: i32, w: *Writer) void {
    var cb: [2]u8 = undefined;
    w.str(colLabel(c, &cb));
    w.int(r + 1);
}

fn rangeName(rg: Range, buf: []u8) []const u8 {
    var w = Writer{ .buf = buf };
    cellName(rg.r0, rg.c0, &w);
    if (!rg.single()) {
        w.byte(':');
        cellName(rg.r1, rg.c1, &w);
    }
    return w.slice();
}

// ---------------------------------------------------------------------------
// Evaluation. Values are cached until the next edit; a cell met again while
// it is being computed is a cycle.

const ErrCode = enum(u8) { div0, ref, name, value, cycle, syntax, num };

const Value = union(enum) {
    empty,
    number: f64,
    /// Text from the cell at (r, c).
    text: struct { r: u8, c: u8 },
    err: ErrCode,
};

fn errText(e: ErrCode) []const u8 {
    return switch (e) {
        .div0 => "#DIV/0!",
        .ref => "#REF!",
        .name => "#NAME?",
        .value => "#VALUE!",
        .cycle => "#CYCLE!",
        .syntax => "#ERROR!",
        .num => "#NUM!",
    };
}

var calc_state: [ROWS][COLS]u8 = undefined;
var calc_value: [ROWS][COLS]Value = undefined;
var calc_dirty: bool = true;
var calc_depth: u32 = 0;
const MAX_CALC_DEPTH: u32 = 256;

fn markDirty() void {
    calc_dirty = true;
}

fn cellValue(r: usize, c: usize) Value {
    if (calc_dirty) {
        for (&calc_state) |*row| @memset(row, 0);
        calc_dirty = false;
    }
    switch (calc_state[r][c]) {
        2 => return calc_value[r][c],
        1 => return .{ .err = .cycle },
        else => {},
    }
    if (calc_depth >= MAX_CALC_DEPTH) return .{ .err = .cycle };
    calc_state[r][c] = 1;
    calc_depth += 1;
    const v = computeCell(r, c);
    calc_depth -= 1;
    calc_value[r][c] = v;
    calc_state[r][c] = 2;
    return v;
}

fn valueAt(r: i32, c: i32) Value {
    return cellValue(@intCast(r), @intCast(c));
}

fn computeCell(r: usize, c: usize) Value {
    const t = sheet[r][c].text();
    if (t.len == 0) return .empty;
    if (t[0] == '=') {
        var p = Parser{ .s = t[1..] };
        return p.formula();
    }
    if (parseNumberLiteral(t)) |n| return .{ .number = n };
    return .{ .text = .{ .r = @intCast(r), .c = @intCast(c) } };
}

/// Accepts numbers as people type them: `1200`, `1,200`, `-3.5`, `$40`,
/// `€12`, `£8` and `45%`.
fn parseNumberLiteral(t_in: []const u8) ?f64 {
    var t = std.mem.trim(u8, t_in, " ");
    var neg = false;
    if (t.len > 0 and (t[0] == '-' or t[0] == '+')) {
        neg = t[0] == '-';
        t = t[1..];
    }
    for ([_][]const u8{ "$", "\u{20AC}", "\u{A3}" }) |sym| {
        if (std.mem.startsWith(u8, t, sym)) {
            t = t[sym.len..];
            break;
        }
    }
    var percent = false;
    if (t.len > 0 and t[t.len - 1] == '%') {
        percent = true;
        t = t[0 .. t.len - 1];
    }
    var v: f64 = 0;
    var digits: usize = 0;
    var i: usize = 0;
    while (i < t.len and (isDigit(t[i]) or (t[i] == ',' and digits > 0))) : (i += 1) {
        if (t[i] == ',') continue;
        v = v * 10 + @as(f64, @floatFromInt(t[i] - '0'));
        digits += 1;
    }
    if (i < t.len and t[i] == '.') {
        i += 1;
        var scale: f64 = 0.1;
        while (i < t.len and isDigit(t[i])) : (i += 1) {
            v += @as(f64, @floatFromInt(t[i] - '0')) * scale;
            scale *= 0.1;
            digits += 1;
        }
    }
    if (digits == 0 or i != t.len) return null;
    if (percent) v /= 100;
    return if (neg) -v else v;
}

fn scalarNum(v: Value) ?f64 {
    return switch (v) {
        .empty => 0,
        .number => |n| n,
        else => null,
    };
}

fn finite(x: f64) Value {
    if (std.math.isNan(x) or std.math.isInf(x)) return .{ .err = .num };
    return .{ .number = x };
}

fn arith(a: Value, b: Value, op: u8) Value {
    if (a == .err) return a;
    if (b == .err) return b;
    const x = scalarNum(a) orelse return .{ .err = .value };
    const y = scalarNum(b) orelse return .{ .err = .value };
    return switch (op) {
        '+' => finite(x + y),
        '-' => finite(x - y),
        '*' => finite(x * y),
        '/' => if (y == 0) .{ .err = .div0 } else finite(x / y),
        else => finite(std.math.pow(f64, x, y)),
    };
}

const CmpOp = enum { eq, ne, lt, le, gt, ge };

fn textOf(v: Value) []const u8 {
    return switch (v) {
        .text => |t| sheet[t.r][t.c].text(),
        else => "",
    };
}

fn compareValues(a: Value, b: Value, op: CmpOp) Value {
    if (a == .err) return a;
    if (b == .err) return b;
    var ord: std.math.Order = undefined;
    if (scalarNum(a)) |x| {
        const y = scalarNum(b) orelse return .{ .number = @floatFromInt(@intFromBool(op == .ne)) };
        ord = std.math.order(x, y);
    } else {
        if (b != .text) return .{ .number = @floatFromInt(@intFromBool(op == .ne)) };
        ord = std.ascii.orderIgnoreCase(textOf(a), textOf(b));
    }
    const result = switch (op) {
        .eq => ord == .eq,
        .ne => ord != .eq,
        .lt => ord == .lt,
        .le => ord != .gt,
        .gt => ord == .gt,
        .ge => ord != .lt,
    };
    return .{ .number = @floatFromInt(@intFromBool(result)) };
}

const Func = enum { sum, average, min, max, count, abs, round, sqrt, @"if" };

fn funcFor(name: []const u8) ?Func {
    const table = [_]struct { []const u8, Func }{
        .{ "SUM", .sum },       .{ "AVERAGE", .average }, .{ "AVG", .average }, .{ "MIN", .min },
        .{ "MAX", .max },       .{ "COUNT", .count },     .{ "ABS", .abs },     .{ "ROUND", .round },
        .{ "SQRT", .sqrt },     .{ "IF", .@"if" },
    };
    for (table) |entry| {
        if (std.ascii.eqlIgnoreCase(name, entry[0])) return entry[1];
    }
    return null;
}

const Agg = struct {
    sum: f64 = 0,
    count: usize = 0,
    min: f64 = std.math.inf(f64),
    max: f64 = -std.math.inf(f64),
    err: ?ErrCode = null,

    fn addNumber(self: *Agg, n: f64) void {
        self.sum += n;
        self.count += 1;
        self.min = @min(self.min, n);
        self.max = @max(self.max, n);
    }

    /// Cells in ranges: text and blanks are skipped.
    fn addCell(self: *Agg, v: Value) void {
        switch (v) {
            .number => |n| self.addNumber(n),
            .err => |e| if (self.err == null) {
                self.err = e;
            },
            else => {},
        }
    }

    fn finish(self: *const Agg, f: Func) Value {
        if (f == .count) return .{ .number = @floatFromInt(self.count) };
        if (self.err) |e| return .{ .err = e };
        return switch (f) {
            .sum => finite(self.sum),
            .average => if (self.count == 0) .{ .err = .div0 } else finite(self.sum / @as(f64, @floatFromInt(self.count))),
            .min => .{ .number = if (self.count == 0) 0 else self.min },
            .max => .{ .number = if (self.count == 0) 0 else self.max },
            else => unreachable,
        };
    }
};

const Parser = struct {
    s: []const u8,
    i: usize = 0,
    bad: bool = false,

    fn formula(p: *Parser) Value {
        const v = p.compare();
        if (p.bad or p.peek() != 0) return .{ .err = .syntax };
        return v;
    }

    fn peek(p: *Parser) u8 {
        while (p.i < p.s.len and p.s[p.i] == ' ') p.i += 1;
        return if (p.i < p.s.len) p.s[p.i] else 0;
    }

    fn fail(p: *Parser) Value {
        p.bad = true;
        return .{ .err = .syntax };
    }

    fn compare(p: *Parser) Value {
        var a = p.additive();
        while (!p.bad) {
            const op = p.compareOp() orelse break;
            a = compareValues(a, p.additive(), op);
        }
        return a;
    }

    fn compareOp(p: *Parser) ?CmpOp {
        const ch = p.peek();
        const next: u8 = if (p.i + 1 < p.s.len) p.s[p.i + 1] else 0;
        switch (ch) {
            '=' => {
                p.i += 1;
                return .eq;
            },
            '<' => {
                if (next == '=' or next == '>') {
                    p.i += 2;
                    return if (next == '=') .le else .ne;
                }
                p.i += 1;
                return .lt;
            },
            '>' => {
                if (next == '=') {
                    p.i += 2;
                    return .ge;
                }
                p.i += 1;
                return .gt;
            },
            else => return null,
        }
    }

    fn additive(p: *Parser) Value {
        var a = p.term();
        while (!p.bad) {
            const ch = p.peek();
            if (ch != '+' and ch != '-') break;
            p.i += 1;
            a = arith(a, p.term(), ch);
        }
        return a;
    }

    fn term(p: *Parser) Value {
        var a = p.unary();
        while (!p.bad) {
            const ch = p.peek();
            if (ch != '*' and ch != '/') break;
            p.i += 1;
            a = arith(a, p.unary(), ch);
        }
        return a;
    }

    fn unary(p: *Parser) Value {
        switch (p.peek()) {
            '-' => {
                p.i += 1;
                return arith(.{ .number = 0 }, p.unary(), '-');
            },
            '+' => {
                p.i += 1;
                return p.unary();
            },
            else => return p.power(),
        }
    }

    fn power(p: *Parser) Value {
        const base = p.postfix();
        if (!p.bad and p.peek() == '^') {
            p.i += 1;
            return arith(base, p.unary(), '^');
        }
        return base;
    }

    fn postfix(p: *Parser) Value {
        var v = p.primary();
        while (!p.bad and p.peek() == '%') {
            p.i += 1;
            v = arith(v, .{ .number = 100 }, '/');
        }
        return v;
    }

    fn primary(p: *Parser) Value {
        const ch = p.peek();
        if (ch == '(') {
            p.i += 1;
            const v = p.compare();
            if (p.peek() != ')') return p.fail();
            p.i += 1;
            return v;
        }
        if (isDigit(ch) or ch == '.') return p.number();
        if (ch == '#') {
            if (std.mem.startsWith(u8, p.s[p.i..], "#REF!")) {
                p.i += 5;
                return .{ .err = .ref };
            }
            return p.fail();
        }
        if (isAlpha(ch) or ch == '$') {
            if (lexRef(p.s, p.i)) |ref| {
                p.i = ref.end;
                if (p.peek() == ':') {
                    // A range outside a function call has no single value.
                    p.i += 1;
                    const b = lexRef(p.s, p.i) orelse return p.fail();
                    p.i = b.end;
                    return .{ .err = .value };
                }
                if (!refValid(ref.r, ref.c)) return .{ .err = .ref };
                return valueAt(ref.r, ref.c);
            }
            const start = p.i;
            while (p.i < p.s.len and isIdentChar(p.s[p.i])) p.i += 1;
            const name = p.s[start..p.i];
            if (p.peek() != '(') return .{ .err = .name };
            p.i += 1;
            return p.call(name);
        }
        return p.fail();
    }

    fn number(p: *Parser) Value {
        var v: f64 = 0;
        var digits: usize = 0;
        while (p.i < p.s.len and isDigit(p.s[p.i])) : (p.i += 1) {
            v = v * 10 + @as(f64, @floatFromInt(p.s[p.i] - '0'));
            digits += 1;
        }
        if (p.i < p.s.len and p.s[p.i] == '.') {
            p.i += 1;
            var scale: f64 = 0.1;
            while (p.i < p.s.len and isDigit(p.s[p.i])) : (p.i += 1) {
                v += @as(f64, @floatFromInt(p.s[p.i] - '0')) * scale;
                scale *= 0.1;
                digits += 1;
            }
        }
        if (digits == 0) return p.fail();
        return .{ .number = v };
    }

    fn call(p: *Parser, name: []const u8) Value {
        const f = funcFor(name) orelse {
            p.skipArgs();
            return .{ .err = .name };
        };
        switch (f) {
            .sum, .average, .min, .max, .count => {
                var agg = Agg{};
                if (p.peek() != ')') {
                    while (true) {
                        p.aggArg(&agg);
                        if (p.bad) return .{ .err = .syntax };
                        if (p.peek() != ',') break;
                        p.i += 1;
                    }
                }
                if (p.peek() != ')') return p.fail();
                p.i += 1;
                return agg.finish(f);
            },
            else => {
                var args: [3]Value = undefined;
                var n: usize = 0;
                if (p.peek() != ')') {
                    while (true) {
                        if (n == args.len) return p.fail();
                        args[n] = p.compare();
                        n += 1;
                        if (p.bad) return .{ .err = .syntax };
                        if (p.peek() != ',') break;
                        p.i += 1;
                    }
                }
                if (p.peek() != ')') return p.fail();
                p.i += 1;
                return applyScalar(f, args[0..n]);
            },
        }
    }

    fn aggArg(p: *Parser, agg: *Agg) void {
        const start = p.i;
        _ = p.peek();
        if (lexRef(p.s, p.i)) |a| {
            p.i = a.end;
            if (p.peek() == ':') {
                p.i += 1;
                _ = p.peek();
                const b = lexRef(p.s, p.i) orelse {
                    p.bad = true;
                    return;
                };
                p.i = b.end;
                if (!refValid(a.r, a.c) or !refValid(b.r, b.c)) {
                    agg.addCell(.{ .err = .ref });
                    return;
                }
                var r = @min(a.r, b.r);
                while (r <= @max(a.r, b.r)) : (r += 1) {
                    var c = @min(a.c, b.c);
                    while (c <= @max(a.c, b.c)) : (c += 1) agg.addCell(valueAt(r, c));
                }
                return;
            }
            const next = p.peek();
            if (next == ',' or next == ')') {
                agg.addCell(if (refValid(a.r, a.c)) valueAt(a.r, a.c) else .{ .err = .ref });
                return;
            }
        }
        p.i = start;
        const v = p.compare();
        switch (v) {
            .number, .err => agg.addCell(v),
            .empty => {},
            .text => agg.addCell(.{ .err = .value }),
        }
    }

    fn skipArgs(p: *Parser) void {
        var depth: usize = 1;
        while (p.i < p.s.len and depth > 0) : (p.i += 1) {
            if (p.s[p.i] == '(') depth += 1;
            if (p.s[p.i] == ')') depth -= 1;
        }
        if (depth > 0) p.bad = true;
    }
};

fn applyScalar(f: Func, args: []const Value) Value {
    switch (f) {
        .@"if" => {
            if (args.len < 2) return .{ .err = .value };
            if (args[0] == .err) return args[0];
            const cond = scalarNum(args[0]) orelse return .{ .err = .value };
            if (cond != 0) return args[1];
            return if (args.len == 3) args[2] else .{ .number = 0 };
        },
        else => {},
    }
    if (args.len == 0) return .{ .err = .value };
    for (args) |a| if (a == .err) return a;
    const x = scalarNum(args[0]) orelse return .{ .err = .value };
    return switch (f) {
        .abs => if (args.len == 1) .{ .number = @abs(x) } else .{ .err = .value },
        .sqrt => if (args.len != 1) .{ .err = .value } else if (x < 0) .{ .err = .num } else .{ .number = @sqrt(x) },
        .round => blk: {
            if (args.len > 2) break :blk .{ .err = .value };
            const digits = if (args.len == 2) (scalarNum(args[1]) orelse break :blk .{ .err = .value }) else 0;
            const m = std.math.pow(f64, 10, @trunc(std.math.clamp(digits, -15, 15)));
            break :blk finite(@round(x * m) / m);
        },
        else => .{ .err = .value },
    };
}

// ---------------------------------------------------------------------------
// Number formatting.

fn pow10u(n: u32) u64 {
    var v: u64 = 1;
    var i: u32 = 0;
    while (i < n) : (i += 1) v *= 10;
    return v;
}

fn writeGrouped(w: *Writer, v: u64) void {
    var tmp: [26]u8 = undefined;
    var k: usize = 0;
    var a = v;
    var digits: usize = 0;
    while (true) {
        if (digits > 0 and digits % 3 == 0) {
            tmp[k] = ',';
            k += 1;
        }
        tmp[k] = @intCast('0' + a % 10);
        k += 1;
        digits += 1;
        a /= 10;
        if (a == 0) break;
    }
    while (k > 0) {
        k -= 1;
        w.byte(tmp[k]);
    }
}

fn writeFixed(w: *Writer, v: f64, max_decimals: u32, grouped: bool) void {
    const a = @abs(v);
    const mul = pow10u(max_decimals);
    const scaled: u64 = @intFromFloat(@round(a * @as(f64, @floatFromInt(mul))));
    if (scaled == 0) {
        w.byte('0');
        return;
    }
    if (v < 0) w.byte('-');
    const ip = scaled / mul;
    var fp = scaled % mul;
    if (grouped) writeGrouped(w, ip) else w.int(@intCast(ip));
    if (fp == 0) return;
    var digits = max_decimals;
    while (fp % 10 == 0) {
        fp /= 10;
        digits -= 1;
    }
    w.byte('.');
    var d = pow10u(digits - 1);
    while (d > 0) : (d /= 10) w.byte(@intCast('0' + (fp / d) % 10));
}

/// Formats for cells: grouped thousands, up to two decimals (four for small
/// fractions), and scientific notation from 10^15.
fn formatNumber(v: f64, buf: []u8) []const u8 {
    var w = Writer{ .buf = buf };
    const a = @abs(v);
    if (a >= 1e15) {
        var e: i32 = @intFromFloat(@floor(@log10(a)));
        var m = a / std.math.pow(f64, 10, @floatFromInt(e));
        m = @round(m * 100) / 100;
        if (m >= 10) {
            m /= 10;
            e += 1;
        }
        if (v < 0) w.byte('-');
        writeFixed(&w, m, 2, false);
        w.str(if (e < 0) "E-" else "E+");
        w.int(@abs(e));
        return w.slice();
    }
    writeFixed(&w, v, if (a != 0 and a < 0.01) 4 else 2, true);
    return w.slice();
}

/// Short axis labels: 1.5k, 2M.
fn formatCompact(v: f64, buf: []u8) []const u8 {
    var w = Writer{ .buf = buf };
    const a = @abs(v);
    const units = [_]struct { f64, u8 }{ .{ 1e9, 'B' }, .{ 1e6, 'M' }, .{ 1e3, 'k' } };
    for (units) |u| {
        if (a >= u[0]) {
            writeFixed(&w, v / u[0], 1, false);
            w.byte(u[1]);
            return w.slice();
        }
    }
    writeFixed(&w, v, 2, false);
    return w.slice();
}

const Align = enum { left, right, center };

const Display = struct {
    text: []const u8,
    alignment: Align,
    color: Color,
    is_number: bool = false,
};

fn displayFor(r: i32, c: i32, buf: []u8) Display {
    const cell = &sheet[@intCast(r)][@intCast(c)];
    const raw = cell.text();
    const v = valueAt(r, c);
    return switch (v) {
        .empty => .{ .text = "", .alignment = .left, .color = C_TEXT },
        .number => |n| blk: {
            // Literals typed with % or a currency sign keep how they were typed.
            if (raw.len > 0 and raw[0] != '=' and std.mem.indexOfAny(u8, raw, "%$\xE2\xC2") != null) {
                break :blk .{ .text = std.mem.trim(u8, raw, " "), .alignment = .right, .color = C_TEXT, .is_number = true };
            }
            break :blk .{ .text = formatNumber(n, buf), .alignment = .right, .color = C_TEXT, .is_number = true };
        },
        .text => .{ .text = textOf(v), .alignment = .left, .color = C_TEXT },
        .err => |e| .{ .text = errText(e), .alignment = .center, .color = C_ERROR },
    };
}

// ---------------------------------------------------------------------------
// Pointer.

const TitleButton = enum { bold, undo, redo };

fn buttonRect(b: TitleButton) [2]i32 {
    return switch (b) {
        .bold => .{ W - 10 - 46 - 6 - 46 - 6 - 30, 30 },
        .undo => .{ W - 10 - 46 - 6 - 46, 46 },
        .redo => .{ W - 10 - 46, 46 },
    };
}

const VisCol = struct { col: i32, x: i32, w: i32 };
var vis: [COLS]VisCol = undefined;
var nvis: usize = 0;

fn layoutColumns() void {
    nvis = 0;
    var x: i32 = ROW_HEAD_W;
    var c = scroll_col;
    while (c <= MAX_COL and x < W) : (c += 1) {
        vis[nvis] = .{ .col = c, .x = x, .w = colWidth(c) };
        x += colWidth(c);
        nvis += 1;
    }
}

fn colAtX(x: i32) ?i32 {
    layoutColumns();
    for (vis[0..nvis]) |v| {
        if (x >= v.x and x < v.x + v.w) return v.col;
    }
    return null;
}

fn cellAtClamped(x: i32, y: i32) [2]i32 {
    layoutColumns();
    const vr = std.math.clamp(@divFloor(y - BODY_Y, ROW_H), 0, VISIBLE_ROWS - 1);
    var col = vis[0].col;
    for (vis[0..nvis]) |v| {
        if (x >= v.x) col = v.col;
    }
    return .{ scroll_row + vr, col };
}

fn handlePress(x: i32, y: i32) bool {
    drag = .none;
    if (y >= BTN_Y and y < BTN_Y + BTN_H) {
        for ([_]TitleButton{ .bold, .undo, .redo }) |b| {
            const rect = buttonRect(b);
            if (x >= rect[0] and x < rect[0] + rect[1]) {
                commitEdit();
                switch (b) {
                    .bold => toggleBold(),
                    .undo => undo(),
                    .redo => redo(),
                }
                return true;
            }
        }
        return false;
    }
    if (y >= FORMULA_Y and y < GRID_Y) {
        if (x < FIELD_X - 8) return false;
        if (edit_mode == .none) beginEdit(.edit, true) else edit_mode = .edit;
        pointing = false;
        return true;
    }
    if (y >= GRID_Y and y < BODY_Y) {
        if (canPoint()) return false;
        commitEdit();
        marquee = null;
        if (x < ROW_HEAD_W) {
            anchor_r = 0;
            anchor_c = 0;
            end_r = MAX_ROW;
            end_c = MAX_COL;
            return true;
        }
        const c = colAtX(x) orelse return false;
        anchor_r = 0;
        anchor_c = c;
        end_r = MAX_ROW;
        end_c = c;
        drag = .cols;
        return true;
    }
    if (y >= BODY_Y and y < BODY_BOTTOM) {
        const r = scroll_row + @divFloor(y - BODY_Y, ROW_H);
        if (x < ROW_HEAD_W) {
            if (canPoint()) return false;
            commitEdit();
            marquee = null;
            anchor_r = r;
            anchor_c = 0;
            end_r = r;
            end_c = MAX_COL;
            drag = .rows;
            return true;
        }
        const c = colAtX(x) orelse return false;
        if (canPoint() and !(r == anchor_r and c == anchor_c)) {
            pointAt(r, c, false);
            drag = .point;
            return true;
        }
        const double = r == last_click_r and c == last_click_c and
            begun_at_ms - last_click_ms >= 0 and begun_at_ms - last_click_ms <= DOUBLE_CLICK_MS;
        last_click_ms = begun_at_ms;
        last_click_r = r;
        last_click_c = c;
        if (edit_mode != .none and r == anchor_r and c == anchor_c) {
            edit_mode = .edit;
            return true;
        }
        commitEdit();
        moveTo(r, c);
        if (double) beginEdit(.edit, true) else drag = .cells;
        return true;
    }
    return false;
}

fn handleDrag(x: i32, y: i32) bool {
    if (drag == .none) return false;
    const cell = cellAtClamped(x, y);
    switch (drag) {
        .cells => {
            if (cell[0] == end_r and cell[1] == end_c) return false;
            extendTo(cell[0], cell[1]);
        },
        .cols => {
            if (cell[1] == end_c) return false;
            end_c = cell[1];
            ensureVisible(scroll_row, end_c);
        },
        .rows => {
            if (cell[0] == end_r) return false;
            end_r = cell[0];
            ensureVisible(end_r, scroll_col);
        },
        .point => pointAt(cell[0], cell[1], true),
        .none => unreachable,
    }
    return true;
}

// ---------------------------------------------------------------------------
// Drawing.

fn drawFrame() void {
    clipAll();
    fillRect(0, 0, W, H, C_WHITE);
    layoutColumns();
    drawTitleBar();
    drawFormulaBar();
    drawGrid();
    drawChart();
    drawStatus();
}

fn drawTitleBar() void {
    fillRect(0, 0, W, TITLE_H, C_CHROME);
    hline(0, TITLE_H - 1, W, C_LINE, true);
    // App mark: a rounded tile with a 2x2 grid.
    fillRound(12, 11, 22, 22, 6, 6, rgb(0x16, 0x9C, 0x5C), 1);
    fillRect(17, 16, 5, 5, C_WHITE);
    fillRect(24, 16, 5, 5, rgb(0xC9, 0xF0, 0xDA));
    fillRect(17, 23, 5, 5, rgb(0xC9, 0xF0, 0xDA));
    fillRect(24, 23, 5, 5, C_WHITE);
    const bold_x = buttonRect(.bold)[0];
    drawTextFit(42, 27, 15, true, "Household budget", C_TEXT, @floatFromInt(bold_x - 42 - 8));

    const bold_on = activeCell().bold;
    drawButton(.bold, "B", true, if (bold_on) C_ACCENT_TEXT else C_TEXT, bold_on);
    drawButton(.undo, "Undo", false, if (undo_len > 0) C_TEXT else C_FAINT, false);
    drawButton(.redo, "Redo", false, if (redo_len > 0) C_TEXT else C_FAINT, false);
}

fn drawButton(b: TitleButton, label: []const u8, bold: bool, color: Color, active: bool) void {
    const rect = buttonRect(b);
    const x: f32 = @floatFromInt(rect[0]);
    const w: f32 = @floatFromInt(rect[1]);
    strokeRound(x, BTN_Y, w, BTN_H, 7, if (active) rgb(0xB9, 0xD2, 0xF8) else C_LINE, if (active) C_ACCENT_SOFT else C_WHITE);
    const size: f32 = if (bold) 14 else 12.5;
    const tw = textWidth(size, bold, label);
    drawText(x + (w - tw) / 2, @as(f32, BTN_Y) + 17.5, size, bold, label, color);
}

fn drawFormulaBar() void {
    fillRect(0, FORMULA_Y, W, FORMULA_H, C_WHITE);
    hline(0, GRID_Y - 1, W, C_LINE, true);
    var nb: [16]u8 = undefined;
    const name = rangeName(selRange(), &nb);
    const box_w = @max(54, textWidth(12, false, name) + 16);
    strokeRound(10, FORMULA_Y + 8, box_w, 24, 6, C_LINE, C_HEAD_BG);
    drawText(10 + (box_w - textWidth(12, false, name)) / 2, @as(f32, FORMULA_Y) + 24.5, 12, false, name, C_TEXT);
    const sep_x: i32 = @intFromFloat(@ceil(10 + box_w + 8));
    vline(sep_x, FORMULA_Y + 10, 20, C_LINE);
    drawText(@floatFromInt(sep_x + 8), FORMULA_Y + 25, 13, false, "fx", C_FAINT);

    const fx: f32 = @floatFromInt(@max(FIELD_X, sep_x + 28));
    const field_w: f32 = @as(f32, @floatFromInt(W)) - fx - 10;
    const text = if (edit_mode != .none) edit_buf[0..edit_len] else activeCell().text();
    const show_caret = edit_mode != .none;
    drawEditableText(fx, FORMULA_Y + 25, field_w, text, show_caret, FORMULA_Y + 8, 24);
}

/// Draws text in a field `width` points wide, scrolled so the caret stays in
/// view, with formula references coloured to match their outlines.
fn drawEditableText(x: f32, baseline: f32, width: f32, text: []const u8, show_caret: bool, top: f32, height: f32) void {
    const caret_x = textWidth(CELL_TEXT_SIZE, false, text[0..@min(caret, text.len)]);
    const scroll = if (show_caret) @max(0, caret_x - width + 4) else 0;
    pushClip(@intFromFloat(@floor(x - 2)), @intFromFloat(top), @intFromFloat(@ceil(width + 4)), @intFromFloat(height));
    defer popClip();
    var spans: [MAX_SPANS]RefSpan = undefined;
    const ns = if (text.len > 0 and text[0] == '=') scanRefs(text, &spans) else 0;
    var pen = x - scroll;
    var at: usize = 0;
    for (spans[0..ns]) |sp| {
        pen = drawRun(pen, baseline, CELL_TEXT_SIZE, false, text[at..sp.start], C_TEXT);
        pen = drawRun(pen, baseline, CELL_TEXT_SIZE, false, text[sp.start..sp.end], darker(SERIES[sp.color]));
        at = sp.end;
    }
    _ = drawRun(pen, baseline, CELL_TEXT_SIZE, false, text[at..], C_TEXT);
    if (!show_caret) {
        if (textWidth(CELL_TEXT_SIZE, false, text) > width) {
            // Fade the cut-off end instead of clipping it hard.
            var k: f32 = 0;
            while (k < 16) : (k += 1) {
                tintRect(x + width - 16 + k, top, 1, height, C_WHITE, k / 16);
            }
        }
        return;
    }
    if (blink_on) fillPxF((x - scroll + caret_x) * SCALE_F - 1, (baseline - 13) * SCALE_F, 2, 17 * SCALE_F, C_ACCENT);
}

fn darker(c: Color) Color {
    return .{ @intCast(@as(u32, c[0]) * 4 / 5), @intCast(@as(u32, c[1]) * 4 / 5), @intCast(@as(u32, c[2]) * 4 / 5), 0xFF };
}

const MAX_SPANS: usize = 8;
const RefSpan = struct { start: usize, end: usize, range: Range, color: usize };

/// Finds the references and ranges in a formula, for colouring.
fn scanRefs(s: []const u8, out: *[MAX_SPANS]RefSpan) usize {
    var n: usize = 0;
    var i: usize = 1;
    while (i < s.len and n < MAX_SPANS) {
        const boundary = !isIdentChar(s[i - 1]);
        if (boundary and (isAlpha(s[i]) or s[i] == '$')) {
            if (lexRef(s, i)) |a| {
                var rg = Range{ .r0 = a.r, .c0 = a.c, .r1 = a.r, .c1 = a.c };
                var end = a.end;
                if (end < s.len and s[end] == ':') {
                    if (lexRef(s, end + 1)) |b| {
                        rg = .{ .r0 = @min(a.r, b.r), .c0 = @min(a.c, b.c), .r1 = @max(a.r, b.r), .c1 = @max(a.c, b.c) };
                        end = b.end;
                    }
                }
                if (refValid(rg.r0, rg.c0) and refValid(rg.r1, rg.c1)) {
                    out[n] = .{ .start = i, .end = end, .range = rg, .color = n % SERIES.len };
                    n += 1;
                }
                i = end;
                continue;
            }
            while (i < s.len and isIdentChar(s[i])) i += 1;
            continue;
        }
        i += 1;
    }
    return n;
}

fn drawGrid() void {
    const sel = selRange();
    const body_h = BODY_BOTTOM - BODY_Y;

    // Headers.
    fillRect(0, GRID_Y, W, COL_HEAD_H, C_HEAD_BG);
    fillRect(0, BODY_Y, ROW_HEAD_W, body_h, C_HEAD_BG);
    for (vis[0..nvis]) |v| {
        const on = v.col >= sel.c0 and v.col <= sel.c1;
        if (on) fillRect(v.x, GRID_Y, v.w, COL_HEAD_H, C_ACCENT_SOFT);
        var cb: [2]u8 = undefined;
        const label = colLabel(v.col, &cb);
        const tw = textWidth(11, on, label);
        drawText(@as(f32, @floatFromInt(v.x)) + (@as(f32, @floatFromInt(v.w)) - tw) / 2, GRID_Y + 15, 11, on, label, if (on) C_ACCENT_TEXT else C_HEAD_TEXT);
        vline(v.x, GRID_Y, COL_HEAD_H, C_LINE);
    }
    var vr: i32 = 0;
    while (vr < VISIBLE_ROWS) : (vr += 1) {
        const r = scroll_row + vr;
        const y = BODY_Y + vr * ROW_H;
        const on = r >= sel.r0 and r <= sel.r1;
        if (on) fillRect(0, y, ROW_HEAD_W, ROW_H, C_ACCENT_SOFT);
        var nb: [4]u8 = undefined;
        var w = Writer{ .buf = &nb };
        w.int(r + 1);
        const tw = textWidth(11, on, w.slice());
        drawText((@as(f32, @floatFromInt(ROW_HEAD_W)) - tw) / 2, @as(f32, @floatFromInt(y)) + 16, 11, on, w.slice(), if (on) C_ACCENT_TEXT else C_HEAD_TEXT);
        hline(0, y + ROW_H, ROW_HEAD_W, C_LINE, false);
    }
    // Selected header edges.
    if (selVisibleCols(sel)) |xs| fillPx(xs[0] * SCALE, (BODY_Y * SCALE) - 2, (xs[1] - xs[0]) * SCALE, 2, C_ACCENT);
    if (selVisibleRows(sel)) |ys| fillPx(ROW_HEAD_W * SCALE - 2, ys[0] * SCALE, 2, (ys[1] - ys[0]) * SCALE, C_ACCENT);

    pushClip(ROW_HEAD_W, BODY_Y, W - ROW_HEAD_W, body_h);

    // Selection tint, leaving the active cell white.
    if (!sel.single()) {
        if (rangeRect(sel)) |rr| {
            tintRect(@floatFromInt(rr[0]), @floatFromInt(rr[1]), @floatFromInt(rr[2] - rr[0]), @floatFromInt(rr[3] - rr[1]), C_ACCENT, 0.09);
            if (cellRect(anchor_r, anchor_c)) |a| fillRect(a[0], a[1], a[2], ROW_H, C_WHITE);
        }
    }

    // Formula reference highlights while editing.
    var spans: [MAX_SPANS]RefSpan = undefined;
    const ns = if (edit_mode != .none and edit_len > 0 and edit_buf[0] == '=') scanRefs(edit_buf[0..edit_len], &spans) else 0;
    for (spans[0..ns]) |sp| {
        if (rangeRect(sp.range)) |rr| tintRect(@floatFromInt(rr[0]), @floatFromInt(rr[1]), @floatFromInt(rr[2] - rr[0]), @floatFromInt(rr[3] - rr[1]), SERIES[sp.color], 0.10);
    }

    // Rows: gridlines, then text, letting long text spill into empty cells.
    vr = 0;
    while (vr < VISIBLE_ROWS) : (vr += 1) {
        const r = scroll_row + vr;
        const y = BODY_Y + vr * ROW_H;
        var covered = [_]bool{false} ** COLS;
        var spill_w = [_]i32{0} ** COLS;
        var bufs: [COLS][32]u8 = undefined;
        var disp: [COLS]Display = undefined;
        for (vis[0..nvis], 0..) |v, j| {
            disp[j] = displayFor(r, v.col, &bufs[j]);
            spill_w[j] = v.w;
        }
        for (vis[0..nvis], 0..) |v, j| {
            if (covered[j] or disp[j].alignment != .left or disp[j].text.len == 0) continue;
            const bold = sheet[@intCast(r)][@intCast(v.col)].bold;
            const need = textWidth(CELL_TEXT_SIZE, bold, disp[j].text) + 2 * CELL_PAD;
            var k = j + 1;
            while (@as(f32, @floatFromInt(spill_w[j])) < need and k < nvis and disp[k].text.len == 0 and
                !(edit_mode != .none and r == anchor_r and vis[k].col == anchor_c)) : (k += 1)
            {
                covered[k] = true;
                spill_w[j] += vis[k].w;
            }
        }
        for (vis[0..nvis], 0..) |v, j| {
            if (!covered[j]) vline(v.x, y, ROW_H, C_GRIDLINE);
        }
        hline(ROW_HEAD_W, y + ROW_H, W - ROW_HEAD_W, C_GRIDLINE, false);
        for (vis[0..nvis], 0..) |v, j| {
            const d = disp[j];
            if (d.text.len == 0) continue;
            const bold = sheet[@intCast(r)][@intCast(v.col)].bold;
            const cell_x: f32 = @floatFromInt(v.x);
            const avail = @as(f32, @floatFromInt(spill_w[j])) - 2 * CELL_PAD;
            const baseline = @as(f32, @floatFromInt(y)) + 16.5;
            var tw = textWidth(CELL_TEXT_SIZE, bold, d.text);
            var text = d.text;
            if (d.is_number and tw > avail) {
                text = "###";
                tw = textWidth(CELL_TEXT_SIZE, bold, text);
            }
            const tx = switch (d.alignment) {
                .left => cell_x + CELL_PAD,
                .right => cell_x + @as(f32, @floatFromInt(v.w)) - CELL_PAD - tw,
                .center => cell_x + @max(CELL_PAD, (@as(f32, @floatFromInt(v.w)) - tw) / 2),
            };
            drawTextFit(tx, baseline, CELL_TEXT_SIZE, bold, text, d.color, avail);
        }
    }

    // Outlines: formula references, the copy marquee, then the selection.
    for (spans[0..ns]) |sp| {
        if (rangeRect(sp.range)) |rr| outlinePx(rr[0] * SCALE, rr[1] * SCALE, rr[2] * SCALE, rr[3] * SCALE, 2, SERIES[sp.color]);
    }
    if (marquee) |m| {
        if (rangeRect(m)) |rr| dashedOutline(rr, C_ACCENT);
    }
    if (rangeRect(sel)) |rr| {
        outlinePx(rr[0] * SCALE - 1, rr[1] * SCALE - 1, rr[2] * SCALE + 1, rr[3] * SCALE + 1, 3, C_ACCENT);
        if (edit_mode == .none and sel.r1 < scroll_row + VISIBLE_ROWS) {
            const hx = rr[2] * SCALE;
            const hy = rr[3] * SCALE;
            fillPx(hx - 5, hy - 5, 10, 10, C_WHITE);
            fillPx(hx - 3, hy - 3, 6, 6, C_ACCENT);
        }
    }
    popClip();
    hline(ROW_HEAD_W, BODY_Y - 1, W - ROW_HEAD_W, C_LINE, true);
    vline(ROW_HEAD_W, GRID_Y, BODY_BOTTOM - GRID_Y, C_LINE);

    if (edit_mode != .none) drawEditor();
}

fn drawEditor() void {
    const rect = cellRect(anchor_r, anchor_c) orelse return;
    const text = edit_buf[0..edit_len];
    const x: f32 = @floatFromInt(rect[0]);
    const y: f32 = @floatFromInt(rect[1]);
    const need = textWidth(CELL_TEXT_SIZE, false, text) + 2 * CELL_PAD + 2;
    const w = @min(@max(@as(f32, @floatFromInt(rect[2])), need), @as(f32, @floatFromInt(W)) - x - 2);
    // A soft shadow lifts the editor off the grid.
    tintRect(x + 1, y + @as(f32, @floatFromInt(ROW_H)), w, 2, rgb(0, 0, 0), 0.06);
    fillRect(rect[0], rect[1], @intFromFloat(@ceil(w)), ROW_H, C_WHITE);
    outlinePx(rect[0] * SCALE - 1, rect[1] * SCALE - 1, @as(i32, @intFromFloat(@ceil((x + w) * SCALE_F))) + 1, (rect[1] + ROW_H) * SCALE + 1, 3, C_ACCENT);
    drawEditableText(x + CELL_PAD, y + 16.5, w - 2 * CELL_PAD, text, true, y + 1, @floatFromInt(ROW_H - 2));
}

/// Visible point rectangle (x, y, width) of a cell.
fn cellRect(r: i32, c: i32) ?[3]i32 {
    if (r < scroll_row or r >= scroll_row + VISIBLE_ROWS) return null;
    for (vis[0..nvis]) |v| {
        if (v.col == c) return .{ v.x, BODY_Y + (r - scroll_row) * ROW_H, v.w };
    }
    return null;
}

fn selVisibleCols(sel: Range) ?[2]i32 {
    var x0: i32 = -1;
    var x1: i32 = -1;
    for (vis[0..nvis]) |v| {
        if (v.col >= sel.c0 and v.col <= sel.c1) {
            if (x0 < 0) x0 = v.x;
            x1 = v.x + v.w;
        }
    }
    return if (x0 < 0) null else .{ x0, x1 };
}

fn selVisibleRows(sel: Range) ?[2]i32 {
    const r0 = @max(sel.r0, scroll_row);
    const r1 = @min(sel.r1, scroll_row + VISIBLE_ROWS - 1);
    if (r0 > r1) return null;
    return .{ BODY_Y + (r0 - scroll_row) * ROW_H, BODY_Y + (r1 - scroll_row + 1) * ROW_H };
}

/// Point rectangle (x0, y0, x1, y1) of the visible part of a range, extended
/// past the view edge when the range continues off screen.
fn rangeRect(rg: Range) ?[4]i32 {
    const xs = selVisibleCols(rg) orelse blk: {
        if (rg.c1 < scroll_col) return null;
        if (rg.c0 > vis[nvis - 1].col) return null;
        break :blk [2]i32{ ROW_HEAD_W, W };
    };
    const ys = selVisibleRows(rg) orelse return null;
    var out = [4]i32{ xs[0], ys[0], xs[1], ys[1] };
    if (rg.c0 < scroll_col) out[0] = ROW_HEAD_W - 4;
    if (rg.r0 < scroll_row) out[1] = BODY_Y - 4;
    if (rg.r1 >= scroll_row + VISIBLE_ROWS) out[3] = BODY_BOTTOM + 4;
    return out;
}

fn dashedOutline(rr: [4]i32, c: Color) void {
    const x0 = rr[0] * SCALE - 1;
    const y0 = rr[1] * SCALE - 1;
    const x1 = rr[2] * SCALE + 1;
    const y1 = rr[3] * SCALE + 1;
    var x = x0;
    while (x < x1) : (x += 12) {
        fillPx(x, y0, @min(7, x1 - x), 2, c);
        fillPx(x, y1 - 2, @min(7, x1 - x), 2, c);
    }
    var y = y0;
    while (y < y1) : (y += 12) {
        fillPx(x0, y, 2, @min(7, y1 - y), c);
        fillPx(x1 - 2, y, 2, @min(7, y1 - y), c);
    }
}

// ---------------------------------------------------------------------------
// Chart of the selection.

const MAX_CATS: usize = 12;
const MAX_SERIES: usize = SERIES.len;
const LABEL_CAP: usize = 24;

const Label = struct {
    buf: [LABEL_CAP]u8 = undefined,
    len: usize = 0,

    fn slice(self: *const Label) []const u8 {
        return self.buf[0..self.len];
    }

    fn setText(self: *Label, t: []const u8) void {
        var n = @min(t.len, LABEL_CAP);
        // Never cut a UTF-8 sequence in half.
        while (n > 0 and n < t.len and (t[n] & 0xC0) == 0x80) n -= 1;
        @memcpy(self.buf[0..n], t[0..n]);
        self.len = n;
    }
};

const Chart = struct {
    ncat: usize = 0,
    nser: usize = 0,
    vals: [MAX_SERIES][MAX_CATS]f64 = undefined,
    has: [MAX_SERIES][MAX_CATS]bool = undefined,
    cats: [MAX_CATS]Label = undefined,
    sers: [MAX_SERIES]Label = undefined,
    range: Range = undefined,
    more: bool = false,
};

var chart: Chart = .{};
// When the selection has no numbers, the chart keeps showing the last range
// it drew.
var last_chart_range: ?Range = null;

fn isNumberAt(r: i32, c: i32) bool {
    return valueAt(r, c) == .number;
}

fn textLabel(r: i32, c: i32, out: *Label) bool {
    const v = valueAt(r, c);
    if (v != .text) return false;
    out.setText(textOf(v));
    return true;
}

fn fallbackLabel(out: *Label, prefix: []const u8, r: i32, c: i32) void {
    var w = Writer{ .buf = &out.buf };
    w.str(prefix);
    if (c >= 0) {
        var cb: [2]u8 = undefined;
        w.str(colLabel(c, &cb));
    } else w.int(r + 1);
    out.len = w.n;
}

/// A row (or column) is a header when it has text and no numbers.
fn isHeaderLine(r0: i32, c0: i32, r1: i32, c1: i32) bool {
    var any_text = false;
    var r = r0;
    while (r <= r1) : (r += 1) {
        var c = c0;
        while (c <= c1) : (c += 1) {
            switch (valueAt(r, c)) {
                .number => return false,
                .text => any_text = true,
                else => {},
            }
        }
    }
    return any_text;
}

fn buildChart() bool {
    if (edit_mode == .none and buildChartFor(selRange())) {
        last_chart_range = chart.range;
        return true;
    }
    const last = last_chart_range orelse return false;
    if (buildChartFor(last)) return true;
    last_chart_range = null;
    return false;
}

fn buildChartFor(sel: Range) bool {
    var rg = sel;
    if (rg.single()) {
        if (!isNumberAt(rg.r0, rg.c0)) return false;
        while (rg.r0 > 0 and isNumberAt(rg.r0 - 1, rg.c0)) rg.r0 -= 1;
        while (rg.r1 < MAX_ROW and isNumberAt(rg.r1 + 1, rg.c0)) rg.r1 += 1;
    }
    // A whole column or row selection only charts the filled part.
    while (rg.r1 > rg.r0 and !rangeHasContent(.{ .r0 = rg.r1, .c0 = rg.c0, .r1 = rg.r1, .c1 = rg.c1 })) rg.r1 -= 1;
    while (rg.c1 > rg.c0 and !rangeHasContent(.{ .r0 = rg.r0, .c0 = rg.c1, .r1 = rg.r1, .c1 = rg.c1 })) rg.c1 -= 1;

    var dr0 = rg.r0;
    var dc0 = rg.c0;
    const header_row = rg.r1 > rg.r0 and isHeaderLine(rg.r0, rg.c0, rg.r0, rg.c1);
    if (header_row) dr0 += 1;
    const label_col = rg.c1 > rg.c0 and isHeaderLine(dr0, rg.c0, rg.r1, rg.c0);
    if (label_col) dc0 += 1;
    if (dr0 > rg.r1 or dc0 > rg.c1) return false;
    const drows: usize = @intCast(rg.r1 - dr0 + 1);
    const dcols: usize = @intCast(rg.c1 - dc0 + 1);
    const transposed = drows == 1 and dcols > 1;

    chart = .{};
    chart.range = rg;
    var any = false;
    if (transposed) {
        chart.ncat = @min(dcols, MAX_CATS);
        chart.nser = 1;
        chart.more = dcols > MAX_CATS;
        const s = &chart.sers[0];
        if (!(label_col and textLabel(dr0, rg.c0, s)) and !(dc0 > 0 and textLabel(dr0, 0, s))) fallbackLabel(s, "Row ", dr0, -1);
        for (0..chart.ncat) |k| {
            const c = dc0 + @as(i32, @intCast(k));
            const lab = &chart.cats[k];
            if (!(header_row and textLabel(rg.r0, c, lab)) and !(!header_row and dr0 > 0 and textLabel(0, c, lab))) fallbackLabel(lab, "", 0, c);
            any = setPoint(0, k, dr0, c) or any;
        }
    } else {
        chart.ncat = @min(drows, MAX_CATS);
        chart.nser = @min(dcols, MAX_SERIES);
        chart.more = drows > MAX_CATS or dcols > MAX_SERIES;
        for (0..chart.nser) |s| {
            const c = dc0 + @as(i32, @intCast(s));
            const lab = &chart.sers[s];
            if (!(header_row and textLabel(rg.r0, c, lab)) and !(!header_row and dr0 > 0 and textLabel(0, c, lab))) fallbackLabel(lab, "Column ", 0, c);
        }
        for (0..chart.ncat) |k| {
            const r = dr0 + @as(i32, @intCast(k));
            const lab = &chart.cats[k];
            if (!(label_col and textLabel(r, rg.c0, lab)) and !(!label_col and dc0 > 0 and textLabel(r, 0, lab))) fallbackLabel(lab, "", r, -1);
            for (0..chart.nser) |s| any = setPoint(s, k, r, dc0 + @as(i32, @intCast(s))) or any;
        }
    }
    return any;
}

fn setPoint(s: usize, k: usize, r: i32, c: i32) bool {
    const v = valueAt(r, c);
    chart.has[s][k] = v == .number;
    chart.vals[s][k] = if (v == .number) v.number else 0;
    return chart.has[s][k];
}

fn niceStep(raw: f64) f64 {
    if (raw <= 0) return 1;
    const e = @floor(@log10(raw));
    const base = std.math.pow(f64, 10, e);
    const f = raw / base;
    const nice: f64 = if (f <= 1) 1 else if (f <= 2) 2 else if (f <= 2.5) 2.5 else if (f <= 5) 5 else 10;
    return nice * base;
}

fn drawChart() void {
    fillRect(0, CHART_Y, W, CHART_H, C_CHROME);
    hline(0, CHART_Y, W, C_LINE, true);
    const cx: f32 = 10;
    const cy: f32 = @floatFromInt(CHART_Y + 10);
    const cw: f32 = @floatFromInt(W - 20);
    const ch: f32 = @floatFromInt(CHART_H - 20);
    strokeRound(cx, cy, cw, ch, 10, C_LINE, C_WHITE);

    if (!buildChart()) {
        drawText(cx + 14, cy + 22, 13, true, "Chart", C_TEXT);
        const msg = "Select numbers to chart them";
        drawText(cx + (cw - textWidth(12.5, false, msg)) / 2, cy + ch / 2 + 2, 12.5, false, msg, C_MUTED);
        const hint = "Drag across cells or use Shift+arrows";
        drawText(cx + (cw - textWidth(11, false, hint)) / 2, cy + ch / 2 + 20, 11, false, hint, C_FAINT);
        return;
    }

    var rb: [16]u8 = undefined;
    var title_buf: [40]u8 = undefined;
    var tw = Writer{ .buf = &title_buf };
    tw.str(rangeName(chart.range, &rb));
    if (chart.more) tw.str(" (first part)");
    const right_text = tw.slice();
    drawText(cx + cw - 14 - textWidth(11, false, right_text), cy + 22, 11, false, right_text, C_FAINT);
    drawText(cx + 14, cy + 22, 13, true, "Chart", C_TEXT);

    // Legend.
    var lx = cx + 14;
    const ly = cy + 40;
    for (0..chart.nser) |s| {
        fillRound(lx, ly - 7.5, 8, 8, 2, 2, SERIES[s], 1);
        const name = chart.sers[s].slice();
        const nw = @min(textWidth(11, false, name), 90);
        drawTextFit(lx + 12, ly, 11, false, name, C_MUTED, 90);
        lx += 12 + nw + 14;
        if (lx > cx + cw - 40) break;
    }

    // Axis range with nice round ticks; zero is always on the axis.
    var lo: f64 = 0;
    var hi: f64 = 0;
    for (0..chart.nser) |s| {
        for (0..chart.ncat) |k| {
            if (!chart.has[s][k]) continue;
            lo = @min(lo, chart.vals[s][k]);
            hi = @max(hi, chart.vals[s][k]);
        }
    }
    if (hi == lo) hi = lo + 1;
    const step = niceStep((hi - lo) / 4);
    const nlo = @floor(lo / step) * step;
    const nhi = @ceil(hi / step) * step;

    var label_w: f32 = 0;
    var t = nlo;
    var guard: usize = 0;
    while (t <= nhi + step * 0.001 and guard < 12) : ({
        t += step;
        guard += 1;
    }) {
        var lb: [16]u8 = undefined;
        label_w = @max(label_w, textWidth(10, false, formatCompact(t, &lb)));
    }
    const px0 = cx + 14 + label_w + 8;
    const px1 = cx + cw - 14;
    const py0 = cy + 56;
    const py1 = cy + ch - 26;
    const yOf = struct {
        fn f(v: f64, a: f64, b: f64, top: f32, bottom: f32) f32 {
            return bottom - @as(f32, @floatCast((v - a) / (b - a))) * (bottom - top);
        }
    }.f;

    t = nlo;
    guard = 0;
    while (t <= nhi + step * 0.001 and guard < 12) : ({
        t += step;
        guard += 1;
    }) {
        const y = yOf(t, nlo, nhi, py0, py1);
        const is_zero = @abs(t) < step * 0.001;
        fillPxF(px0 * SCALE_F, @round(y * SCALE_F), (px1 - px0) * SCALE_F, if (is_zero) 2 else 1, if (is_zero) C_AXIS else C_GRIDLINE);
        var lb: [16]u8 = undefined;
        const s = formatCompact(if (is_zero) 0 else t, &lb);
        drawText(px0 - 8 - textWidth(10, false, s), y + 3.5, 10, false, s, C_FAINT);
    }

    const zero_y = yOf(0, nlo, nhi, py0, py1);
    const ncat_f: f32 = @floatFromInt(chart.ncat);
    const group_w = (px1 - px0) / ncat_f;
    const nser_f: f32 = @floatFromInt(chart.nser);
    const inner = group_w * (if (chart.nser == 1) @as(f32, 0.58) else @as(f32, 0.74));
    const gap: f32 = if (chart.nser > 1) @min(2, inner / nser_f / 4) else 0;
    const bar_w = @min(36, (inner - gap * (nser_f - 1)) / nser_f);
    const used = bar_w * nser_f + gap * (nser_f - 1);
    const radius = @min(3, bar_w / 2);
    for (0..chart.ncat) |k| {
        const gx = px0 + group_w * @as(f32, @floatFromInt(k));
        const bx0 = gx + (group_w - used) / 2;
        for (0..chart.nser) |s| {
            if (!chart.has[s][k]) continue;
            const v = chart.vals[s][k];
            const bx = bx0 + @as(f32, @floatFromInt(s)) * (bar_w + gap);
            const y = yOf(v, nlo, nhi, py0, py1);
            if (v >= 0) {
                fillRound(bx, y, bar_w, zero_y - y, radius, 0, SERIES[s], 1);
            } else {
                fillRound(bx, zero_y, bar_w, y - zero_y, 0, radius, SERIES[s], 1);
            }
        }
        const name = chart.cats[k].slice();
        const max_w = group_w - 3;
        const nw = @min(textWidth(10, false, name), max_w);
        drawTextFit(gx + (group_w - nw) / 2, py1 + 15, 10, false, name, C_MUTED, max_w);
    }
}

// ---------------------------------------------------------------------------
// Status bar.

fn drawStatus() void {
    const y: f32 = @floatFromInt(H - STATUS_H);
    fillRect(0, H - STATUS_H, W, STATUS_H, C_CHROME);
    hline(0, H - STATUS_H, W, C_LINE, true);
    const baseline = y + 18;
    const sel = selRange();
    if (edit_mode == .none and !sel.single()) {
        var agg = Agg{};
        var filled: usize = 0;
        var r = sel.r0;
        while (r <= sel.r1) : (r += 1) {
            var c = sel.c0;
            while (c <= sel.c1) : (c += 1) {
                const v = valueAt(r, c);
                if (v == .number) agg.addNumber(v.number);
                if (v != .empty) filled += 1;
            }
        }
        var x: f32 = 12;
        if (agg.count > 0) {
            var b1: [32]u8 = undefined;
            var b2: [32]u8 = undefined;
            x = statusPair(x, baseline, "Sum", formatNumber(agg.sum, &b1));
            x = statusPair(x, baseline, "Average", formatNumber(agg.sum / @as(f64, @floatFromInt(agg.count)), &b2));
        }
        var b3: [32]u8 = undefined;
        _ = statusPair(x, baseline, "Count", formatNumber(@floatFromInt(filled), &b3));
        return;
    }
    const hint: []const u8 = switch (edit_mode) {
        .none => "Type to edit  \u{B7}  F2 or double-click to change",
        .enter => if (canPoint()) "Click a cell to insert its reference" else "Enter to save  \u{B7}  Esc to cancel",
        .edit => if (canPoint()) "Click a cell to insert its reference" else "Enter to save  \u{B7}  Esc to cancel",
    };
    drawTextFit(12, baseline, 11.5, false, hint, C_MUTED, @floatFromInt(W - 24));
}

fn statusPair(x: f32, baseline: f32, label: []const u8, value: []const u8) f32 {
    var pen = drawRun(x, baseline, 11.5, false, label, C_MUTED);
    pen = drawRun(pen + 5, baseline, 11.5, true, value, C_TEXT);
    return pen + 16;
}

// ---------------------------------------------------------------------------
// Text: Inter outlines, rasterized per glyph by accumulating signed edge
// coverage, as in gui/sqlite-explorer.zig.

const ELLIPSIS: u32 = 0x2026;

fn glyphOf(bold: bool, cp: u32) usize {
    if (bold) return bold_font.glyphIndex(cp) orelse bold_font.glyphIndex('?').?;
    return regular_font.glyphIndex(cp) orelse regular_font.glyphIndex('?').?;
}

fn advanceOf(bold: bool, g: usize) f32 {
    return @floatFromInt(if (bold) bold_font.advances[g] else regular_font.advances[g]);
}

fn kernOf(bold: bool, a: usize, b: usize) f32 {
    return @floatFromInt(if (bold) bold_font.kerning(a, b) else regular_font.kerning(a, b));
}

fn unitsPerEm(bold: bool) f32 {
    return if (bold) bold_font.UNITS_PER_EM else regular_font.UNITS_PER_EM;
}

fn textWidth(size: f32, bold: bool, text: []const u8) f32 {
    const scale = size / unitsPerEm(bold);
    var w: f32 = 0;
    var prev: ?usize = null;
    var i: usize = 0;
    while (i < text.len) {
        const g = glyphOf(bold, nextCodepoint(text, &i));
        if (prev) |p| w += kernOf(bold, p, g) * scale;
        w += advanceOf(bold, g) * scale;
        prev = g;
    }
    return w;
}

/// Draws text with its baseline at `baseline` points and returns the pen
/// position after it.
fn drawText(x: f32, baseline: f32, size: f32, bold: bool, text: []const u8, c: Color) void {
    _ = drawRun(x, baseline, size, bold, text, c);
}

fn drawRun(x: f32, baseline: f32, size: f32, bold: bool, text: []const u8, c: Color) f32 {
    if (SVG) {
        svgText(x, baseline, size, bold, text, c);
        return x + textWidth(size, bold, text);
    }
    const scale = size * SCALE_F / unitsPerEm(bold);
    var pen = x * SCALE_F;
    const base = baseline * SCALE_F;
    var prev: ?usize = null;
    var i: usize = 0;
    while (i < text.len) {
        const cp = nextCodepoint(text, &i);
        const g = glyphOf(bold, cp);
        if (prev) |p| pen += kernOf(bold, p, g) * scale;
        if (cp > ' ' and cp != 0xA0) drawGlyph(bold, g, pen, base, size * SCALE_F, scale, c);
        pen += advanceOf(bold, g) * scale;
        prev = g;
    }
    return pen / SCALE_F;
}

/// Like drawText, but cuts text wider than `max_w` and ends it with an
/// ellipsis.
fn drawTextFit(x: f32, baseline: f32, size: f32, bold: bool, text: []const u8, c: Color, max_w: f32) void {
    if (max_w <= 0) return;
    if (textWidth(size, bold, text) <= max_w) {
        _ = drawRun(x, baseline, size, bold, text, c);
        return;
    }
    const budget = max_w - advanceOf(bold, glyphOf(bold, ELLIPSIS)) * size / unitsPerEm(bold);
    var end: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        _ = nextCodepoint(text, &i);
        if (textWidth(size, bold, text[0..i]) > budget) break;
        end = i;
    }
    const prefix = std.mem.trimRight(u8, text[0..end], " ");
    const pen = drawRun(x, baseline, size, bold, prefix, c);
    _ = drawRun(pen, baseline, size, bold, "\u{2026}", c);
}

const ACC_W: usize = 96;
const ACC_H: usize = 80;
var acc: [ACC_W * ACC_H + 1]f32 = undefined;
var acc_w: usize = 0;
var acc_h: usize = 0;

fn drawGlyph(bold: bool, g: usize, pen: f32, base: f32, size_px: f32, scale: f32, c: Color) void {
    const left = @floor(pen) - 3;
    const top = @floor(base - size_px * 1.02) - 2;
    const w_px: usize = @intFromFloat(@ceil(advanceOf(bold, g) * scale) + 9);
    const h_px: usize = @intFromFloat(@ceil(size_px * 1.3) + 5);
    const li: i32 = @intFromFloat(left);
    const ti: i32 = @intFromFloat(top);
    if (li + @as(i32, @intCast(w_px)) <= clip_x0 or li >= clip_x1) return;
    if (ti + @as(i32, @intCast(h_px)) <= clip_y0 or ti >= clip_y1) return;
    acc_w = @min(w_px, ACC_W);
    acc_h = @min(h_px, ACC_H);
    @memset(acc[0 .. acc_w * acc_h + 1], 0);
    accPath(if (bold) bold_font.glyph_paths[g] else regular_font.glyph_paths[g], scale, pen - left, base - top);
    var sum: f32 = 0;
    var y: usize = 0;
    while (y < acc_h) : (y += 1) {
        var x: usize = 0;
        while (x < acc_w) : (x += 1) {
            sum += acc[y * acc_w + x];
            const a = coverageToAlpha(sum);
            if (a > 0.004) blendPx(li + @as(i32, @intCast(x)), ti + @as(i32, @intCast(y)), c, a);
        }
    }
}

// Signed-area accumulation of one edge, as in font-rs: each row gains the
// edge's coverage, and a running sum across the buffer gives winding.
fn accLine(xa_in: f32, ya: f32, xb_in: f32, yb: f32) void {
    if (ya == yb) return;
    const max_x = @as(f32, @floatFromInt(acc_w)) - 1.001;
    const xa = std.math.clamp(xa_in, 0, max_x);
    const xb = std.math.clamp(xb_in, 0, max_x);
    var dir: f32 = 1;
    var x0 = xa;
    var y0 = ya;
    var x1 = xb;
    var y1 = yb;
    if (ya > yb) {
        dir = -1;
        x0 = xb;
        y0 = yb;
        x1 = xa;
        y1 = ya;
    }
    const dxdy = (x1 - x0) / (y1 - y0);
    var x = x0;
    if (y0 < 0) x -= y0 * dxdy;
    const hf: f32 = @floatFromInt(acc_h);
    const y_end_f = @min(hf, @ceil(y1));
    if (y_end_f <= 0 or y0 >= hf) return;
    const y_start: usize = @intFromFloat(@max(0, @floor(y0)));
    const y_end: usize = @intFromFloat(y_end_f);
    var y = y_start;
    while (y < y_end) : (y += 1) {
        const yf: f32 = @floatFromInt(y);
        const ls = y * acc_w;
        const dy = @min(yf + 1, y1) - @max(yf, y0);
        const x_next = x + dxdy * dy;
        const d = dy * dir;
        const xl = @min(x, x_next);
        const xr = @max(x, x_next);
        const xl_floor = @floor(xl);
        const xli: usize = @intFromFloat(xl_floor);
        const xr_ceil = @ceil(xr);
        const xri: usize = @intFromFloat(xr_ceil);
        if (xri <= xli + 1) {
            const xmf = 0.5 * (x + x_next) - xl_floor;
            acc[ls + xli] += d - d * xmf;
            acc[ls + xli + 1] += d * xmf;
        } else {
            const s = 1.0 / (xr - xl);
            const xlf = xl - xl_floor;
            const a0 = 0.5 * s * (1 - xlf) * (1 - xlf);
            const xrf = xr - xr_ceil + 1;
            const am = 0.5 * s * xrf * xrf;
            acc[ls + xli] += d * a0;
            if (xri == xli + 2) {
                acc[ls + xli + 1] += d * (1 - a0 - am);
            } else {
                const a1 = s * (1.5 - xlf);
                acc[ls + xli + 1] += d * (a1 - a0);
                var xi = xli + 2;
                while (xi < xri - 1) : (xi += 1) acc[ls + xi] += d * s;
                const a2 = a1 + @as(f32, @floatFromInt(xri - xli - 3)) * s;
                acc[ls + xri - 1] += d * (1 - a2 - am);
            }
            acc[ls + xri] += d * am;
        }
        x = x_next;
    }
}

fn accQuad(x0: f32, y0: f32, x1: f32, y1: f32, x2: f32, y2: f32) void {
    const ddx = x0 - 2 * x1 + x2;
    const ddy = y0 - 2 * y1 + y2;
    const dev = @sqrt(ddx * ddx + ddy * ddy);
    const n: usize = @intFromFloat(std.math.clamp(@ceil(@sqrt(dev * 2)), 1, 16));
    var px = x0;
    var py = y0;
    var i: usize = 1;
    while (i <= n) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        const mt = 1 - t;
        const qx = mt * mt * x0 + 2 * t * mt * x1 + t * t * x2;
        const qy = mt * mt * y0 + 2 * t * mt * y1 + t * t * y2;
        accLine(px, py, qx, qy);
        px = qx;
        py = qy;
    }
}

const PathReader = struct {
    s: []const u8,
    i: usize = 0,

    fn skip(self: *PathReader) void {
        while (self.i < self.s.len and (self.s[self.i] == ' ' or self.s[self.i] == ',')) self.i += 1;
    }

    fn peek(self: *PathReader) ?u8 {
        self.skip();
        if (self.i >= self.s.len) return null;
        return self.s[self.i];
    }

    fn num(self: *PathReader) f32 {
        self.skip();
        var neg = false;
        if (self.i < self.s.len and self.s[self.i] == '-') {
            neg = true;
            self.i += 1;
        }
        var v: f32 = 0;
        while (self.i < self.s.len and self.s[self.i] >= '0' and self.s[self.i] <= '9') : (self.i += 1) {
            v = v * 10 + @as(f32, @floatFromInt(self.s[self.i] - '0'));
        }
        if (self.i < self.s.len and self.s[self.i] == '.') {
            self.i += 1;
            var scale: f32 = 0.1;
            while (self.i < self.s.len and self.s[self.i] >= '0' and self.s[self.i] <= '9') : (self.i += 1) {
                v += @as(f32, @floatFromInt(self.s[self.i] - '0')) * scale;
                scale *= 0.1;
            }
        }
        return if (neg) -v else v;
    }
};

// Adds a glyph outline with its origin at (ox, oy).
fn accPath(path: []const u8, scale: f32, ox: f32, oy: f32) void {
    var r = PathReader{ .s = path };
    var cmd: u8 = 'M';
    var cx: f32 = 0;
    var cy: f32 = 0;
    var sx: f32 = 0;
    var sy: f32 = 0;
    while (r.peek()) |c| {
        if ((c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z')) {
            r.i += 1;
            cmd = c;
            if (c == 'Z' or c == 'z') {
                accLine(cx, cy, sx, sy);
                cx = sx;
                cy = sy;
            }
            continue;
        }
        switch (cmd) {
            'M' => {
                if (cx != sx or cy != sy) accLine(cx, cy, sx, sy);
                cx = ox + r.num() * scale;
                cy = oy + r.num() * scale;
                sx = cx;
                sy = cy;
                cmd = 'L';
            },
            'L' => {
                const x = ox + r.num() * scale;
                const y = oy + r.num() * scale;
                accLine(cx, cy, x, y);
                cx = x;
                cy = y;
            },
            'Q' => {
                const qx = ox + r.num() * scale;
                const qy = oy + r.num() * scale;
                const x = ox + r.num() * scale;
                const y = oy + r.num() * scale;
                accQuad(cx, cy, qx, qy, x, y);
                cx = x;
                cy = y;
            },
            else => r.i += 1,
        }
    }
    if (cx != sx or cy != sy) accLine(cx, cy, sx, sy);
}

fn coverageToAlpha(sum: f32) f32 {
    const cov = @min(1.0, @abs(sum));
    // A slight boost keeps unhinted small type from looking washed out.
    return cov + 0.2 * cov * (1 - cov);
}

fn utf8SeqLen(lead: u8) usize {
    if (lead < 0xC0) return 1;
    if (lead < 0xE0) return 2;
    if (lead < 0xF0) return 3;
    return 4;
}

/// Decodes one UTF-8 sequence at `i.*` and advances past it. Malformed bytes
/// decode to U+FFFD one byte at a time.
fn nextCodepoint(s: []const u8, i: *usize) u32 {
    const b0 = s[i.*];
    if (b0 < 0x80) {
        i.* += 1;
        return b0;
    }
    const len = utf8SeqLen(b0);
    if (b0 < 0xC2 or b0 > 0xF4 or i.* + len > s.len) {
        i.* += 1;
        return 0xFFFD;
    }
    var cp: u32 = b0 & (@as(u8, 0x7F) >> @intCast(len));
    for (1..len) |k| {
        const b = s[i.* + k];
        if ((b & 0xC0) != 0x80) {
            i.* += 1;
            return 0xFFFD;
        }
        cp = (cp << 6) | (b & 0x3F);
    }
    i.* += len;
    return cp;
}

fn prevBoundary(s: []const u8, at: usize) usize {
    var i = at;
    if (i == 0) return 0;
    i -= 1;
    while (i > 0 and (s[i] & 0xC0) == 0x80) i -= 1;
    return i;
}

fn nextBoundary(s: []const u8, at: usize) usize {
    if (at >= s.len) return s.len;
    var i = at;
    _ = nextCodepoint(s, &i);
    return i;
}

// ---------------------------------------------------------------------------
// Pixels. Writes stay inside the current clip rectangle, in device pixels.

var clip_x0: i32 = 0;
var clip_y0: i32 = 0;
var clip_x1: i32 = PX_W;
var clip_y1: i32 = PX_H;
var clip_saved: [4]i32 = .{ 0, 0, PX_W, PX_H };

fn clipAll() void {
    if (SVG) return;
    clip_x0 = 0;
    clip_y0 = 0;
    clip_x1 = PX_W;
    clip_y1 = PX_H;
}

fn pushClip(x: i32, y: i32, w: i32, h: i32) void {
    if (SVG) return svgPushClip(x, y, w, h);
    clip_saved = .{ clip_x0, clip_y0, clip_x1, clip_y1 };
    clip_x0 = std.math.clamp(x * SCALE, 0, PX_W);
    clip_y0 = std.math.clamp(y * SCALE, 0, PX_H);
    clip_x1 = std.math.clamp((x + @max(0, w)) * SCALE, 0, PX_W);
    clip_y1 = std.math.clamp((y + @max(0, h)) * SCALE, 0, PX_H);
}

fn popClip() void {
    if (SVG) return svg.str("</g>");
    clip_x0 = clip_saved[0];
    clip_y0 = clip_saved[1];
    clip_x1 = clip_saved[2];
    clip_y1 = clip_saved[3];
    clip_saved = .{ 0, 0, PX_W, PX_H };
}

fn pixelIndex(x: i32, y: i32) usize {
    return ktx.HEADER_SIZE + (@as(usize, @intCast(y)) * RENDER_W + @as(usize, @intCast(x))) * 4;
}

fn fillPx(x: i32, y: i32, w: i32, h: i32, c: Color) void {
    if (w <= 0 or h <= 0) return;
    if (SVG) return svgRectPx(x, y, w, h, c);
    const xa = @max(clip_x0, x);
    const ya = @max(clip_y0, y);
    const xb = @min(clip_x1, x + w);
    const yb = @min(clip_y1, y + h);
    var py = ya;
    while (py < yb) : (py += 1) {
        var px = xa;
        while (px < xb) : (px += 1) output_buf[pixelIndex(px, py)..][0..4].* = c;
    }
}

fn fillPxF(x: f32, y: f32, w: f32, h: f32, c: Color) void {
    fillPx(@intFromFloat(@round(x)), @intFromFloat(@round(y)), @intFromFloat(@round(w)), @intFromFloat(@round(h)), c);
}

fn fillRect(x: i32, y: i32, w: i32, h: i32, c: Color) void {
    fillPx(x * SCALE, y * SCALE, w * SCALE, h * SCALE, c);
}

/// A one-pixel hairline along the top (or, with `below`, the bottom) of the
/// point row at `y`.
fn hline(x: i32, y: i32, w: i32, c: Color, below: bool) void {
    fillPx(x * SCALE, y * SCALE + @as(i32, if (below) 1 else 0), w * SCALE, 1, c);
}

fn vline(x: i32, y: i32, h: i32, c: Color) void {
    fillPx(x * SCALE, y * SCALE, 1, h * SCALE, c);
}

fn outlinePx(x0: i32, y0: i32, x1: i32, y1: i32, t: i32, c: Color) void {
    fillPx(x0, y0, x1 - x0, t, c);
    fillPx(x0, y1 - t, x1 - x0, t, c);
    fillPx(x0, y0, t, y1 - y0, c);
    fillPx(x1 - t, y0, t, y1 - y0, c);
}

fn blendPx(x: i32, y: i32, c: Color, a: f32) void {
    if (x < clip_x0 or y < clip_y0 or x >= clip_x1 or y >= clip_y1) return;
    const px = output_buf[pixelIndex(x, y)..][0..4];
    const t = @min(1.0, a);
    for (0..3) |k| {
        const old: f32 = @floatFromInt(px[k]);
        const target: f32 = @floatFromInt(c[k]);
        px[k] = @intFromFloat(@round(old + (target - old) * t));
    }
    px[3] = 0xFF;
}

fn tintRect(x: f32, y: f32, w: f32, h: f32, c: Color, a: f32) void {
    fillRound(x, y, w, h, 0, 0, c, a);
}

/// Fills an anti-aliased rectangle in points with top corners of radius `rt`
/// and bottom corners of radius `rb`.
fn fillRound(x: f32, y: f32, w: f32, h: f32, rt_pt: f32, rb_pt: f32, c: Color, alpha: f32) void {
    if (w <= 0 or h <= 0) return;
    if (SVG) return svgRound(x, y, w, h, rt_pt, rb_pt, c, alpha);
    const x0 = x * SCALE_F;
    const y0 = y * SCALE_F;
    const x1 = (x + w) * SCALE_F;
    const y1 = (y + h) * SCALE_F;
    const rt = @min(rt_pt * SCALE_F, @min(x1 - x0, y1 - y0) / 2);
    const rb = @min(rb_pt * SCALE_F, @min(x1 - x0, y1 - y0) / 2);
    const ix0: i32 = @max(clip_x0, @as(i32, @intFromFloat(@floor(x0))));
    const iy0: i32 = @max(clip_y0, @as(i32, @intFromFloat(@floor(y0))));
    const ix1: i32 = @min(clip_x1, @as(i32, @intFromFloat(@ceil(x1))));
    const iy1: i32 = @min(clip_y1, @as(i32, @intFromFloat(@ceil(y1))));
    const mid = (y0 + y1) / 2;
    var py = iy0;
    while (py < iy1) : (py += 1) {
        const fy: f32 = @floatFromInt(py);
        const cov_y = std.math.clamp(@min(fy + 1, y1) - @max(fy, y0), 0, 1);
        const cy = fy + 0.5;
        const r = if (cy < mid) rt else rb;
        var px = ix0;
        while (px < ix1) : (px += 1) {
            const fx: f32 = @floatFromInt(px);
            var cov = cov_y * std.math.clamp(@min(fx + 1, x1) - @max(fx, x0), 0, 1);
            if (r > 0) {
                const cx = fx + 0.5;
                const qx = if (cx < x0 + r) x0 + r - cx else if (cx > x1 - r) cx - (x1 - r) else 0;
                const qy = if (cy < mid) (if (cy < y0 + r) y0 + r - cy else 0) else (if (cy > y1 - r) cy - (y1 - r) else 0);
                if (qx > 0 and qy > 0) {
                    cov = @min(cov, std.math.clamp(r - @sqrt(qx * qx + qy * qy) + 0.5, 0, 1));
                }
            }
            if (cov > 0.002) {
                if (cov * alpha >= 0.999) {
                    output_buf[pixelIndex(px, py)..][0..4].* = c;
                } else blendPx(px, py, c, cov * alpha);
            }
        }
    }
}

/// A rounded box with a hairline border.
fn strokeRound(x: f32, y: f32, w: f32, h: f32, r: f32, border: Color, fill_color: Color) void {
    fillRound(x, y, w, h, r, r, border, 1);
    const inset = 1 / SCALE_F;
    fillRound(x + inset, y + inset, w - 2 * inset, h - 2 * inset, r - inset, r - inset, fill_color, 1);
}

// ---------------------------------------------------------------------------
// SVG output. The pixel primitives above hand over here when SVG is set, so
// both outputs draw the same shapes in the same order. Device-pixel shapes
// become rectangles at half-point precision; text becomes `<text>` that the
// host lays out in Inter Display.

var svg_n: usize = 0;
var svg_clip_id: u32 = 0;

const svg = struct {
    fn str(s: []const u8) void {
        if (s.len > output_buf.len - svg_n) @trap();
        @memcpy(output_buf[svg_n..][0..s.len], s);
        svg_n += s.len;
    }

    fn byte(b: u8) void {
        str(&.{b});
    }

    fn int(v: i64) void {
        var tmp: [24]u8 = undefined;
        var w = Writer{ .buf = &tmp };
        w.int(v);
        str(w.slice());
    }

    /// Writes a point value rounded to hundredths, without trailing zeros.
    fn num(v: f32) void {
        const clamped = if (std.math.isFinite(v)) std.math.clamp(v, -100000, 100000) else 0;
        const hundredths: i64 = @intFromFloat(@round(clamped * 100));
        if (hundredths < 0) byte('-');
        const a: u64 = @abs(hundredths);
        int(@intCast(a / 100));
        const frac = a % 100;
        if (frac == 0) return;
        byte('.');
        byte(@intCast('0' + frac / 10));
        if (frac % 10 != 0) byte(@intCast('0' + frac % 10));
    }

    /// Writes a device-pixel value in points.
    fn half(px: i32) void {
        int(@divFloor(px, 2));
        if (@mod(px, 2) != 0) str(".5");
    }

    fn color(c: Color) void {
        const hex = "0123456789ABCDEF";
        byte('#');
        for (c[0..3]) |v| {
            byte(hex[v >> 4]);
            byte(hex[v & 15]);
        }
    }

    /// Writes text as XML character data. Malformed UTF-8 and surrogates
    /// become U+FFFD and control characters are dropped, so the document is
    /// always well formed.
    fn escaped(s: []const u8) void {
        var i: usize = 0;
        while (i < s.len) {
            const cp = nextCodepoint(s, &i);
            switch (cp) {
                '&' => str("&amp;"),
                '<' => str("&lt;"),
                '>' => str("&gt;"),
                0...0x1F, 0x7F => {},
                else => {
                    const safe: u21 = if ((cp >= 0xD800 and cp <= 0xDFFF) or cp > 0x10FFFF or cp == 0xFFFE or cp == 0xFFFF) 0xFFFD else @intCast(cp);
                    var enc: [4]u8 = undefined;
                    const n = std.unicode.utf8Encode(safe, &enc) catch unreachable;
                    str(enc[0..n]);
                },
            }
        }
    }
};

fn svgOpen() void {
    svg.str("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"");
    svg.int(W);
    svg.str("\" height=\"");
    svg.int(H);
    svg.str("\" viewBox=\"0 0 ");
    svg.int(W);
    svg.byte(' ');
    svg.int(H);
    // Spaces in cells and hints are significant, and the Inter metrics above
    // place text assuming kerning without ligatures.
    svg.str("\" role=\"img\" aria-label=\"Spreadsheet\" xml:space=\"preserve\">" ++
        "<g font-family=\"QIP Spreadsheet Inter, Inter Display, Inter, sans-serif\" text-rendering=\"geometricPrecision\" " ++
        "style=\"white-space:pre;font-kerning:normal;font-variant-ligatures:none\">");
}

fn svgRectPx(x: i32, y: i32, w: i32, h: i32, c: Color) void {
    svg.str("<rect x=\"");
    svg.half(x);
    svg.str("\" y=\"");
    svg.half(y);
    svg.str("\" width=\"");
    svg.half(w);
    svg.str("\" height=\"");
    svg.half(h);
    svg.str("\" fill=\"");
    svg.color(c);
    svg.str("\"/>");
}

fn svgFill(c: Color, alpha: f32) void {
    svg.str(" fill=\"");
    svg.color(c);
    svg.byte('"');
    if (alpha < 0.999) {
        svg.str(" fill-opacity=\"");
        svg.num(alpha);
        svg.byte('"');
    }
    svg.str("/>");
}

fn svgRound(x: f32, y: f32, w: f32, h: f32, rt_in: f32, rb_in: f32, c: Color, alpha: f32) void {
    const rt = @max(0, @min(rt_in, @min(w, h) / 2));
    const rb = @max(0, @min(rb_in, @min(w, h) / 2));
    if (rt == rb) {
        svg.str("<rect x=\"");
        svg.num(x);
        svg.str("\" y=\"");
        svg.num(y);
        svg.str("\" width=\"");
        svg.num(w);
        svg.str("\" height=\"");
        svg.num(h);
        if (rt > 0) {
            svg.str("\" rx=\"");
            svg.num(rt);
        }
        svg.byte('"');
        return svgFill(c, alpha);
    }
    // Different top and bottom radii, as on chart bars.
    const pts = [_]struct { u8, f32, f32, f32 }{
        .{ 'M', x + rt, y, 0 },
        .{ 'L', x + w - rt, y, 0 },
        .{ 'A', x + w, y + rt, rt },
        .{ 'L', x + w, y + h - rb, 0 },
        .{ 'A', x + w - rb, y + h, rb },
        .{ 'L', x + rb, y + h, 0 },
        .{ 'A', x, y + h - rb, rb },
        .{ 'L', x, y + rt, 0 },
        .{ 'A', x + rt, y, rt },
    };
    svg.str("<path d=\"");
    for (pts) |p| {
        if (p[0] == 'A') {
            if (p[3] <= 0) continue;
            svg.byte('A');
            svg.num(p[3]);
            svg.byte(' ');
            svg.num(p[3]);
            svg.str(" 0 0 1 ");
        } else svg.byte(p[0]);
        svg.num(p[1]);
        svg.byte(' ');
        svg.num(p[2]);
    }
    svg.str("Z\"");
    svgFill(c, alpha);
}

fn svgText(x: f32, baseline: f32, size: f32, bold: bool, text: []const u8, c: Color) void {
    if (std.mem.trim(u8, text, " ").len == 0) return;
    svg.str("<text x=\"");
    svg.num(x);
    svg.str("\" y=\"");
    svg.num(baseline);
    // Page CSS can override presentation attributes, so the size and weight
    // go in a style attribute.
    svg.str("\" style=\"font-size:");
    svg.num(size);
    svg.str(if (bold) "px;font-weight:700\"" else "px\"");
    svg.str(" fill=\"");
    svg.color(c);
    svg.str("\">");
    svg.escaped(text);
    svg.str("</text>");
}

/// Clip ids restart each frame. A page showing two of these SVGs inline would
/// see their ids collide, so it should show one at a time.
fn svgPushClip(x: i32, y: i32, w: i32, h: i32) void {
    svg_clip_id += 1;
    svg.str("<clipPath id=\"spreadsheet-clip-");
    svg.int(svg_clip_id);
    svg.str("\"><rect x=\"");
    svg.int(x);
    svg.str("\" y=\"");
    svg.int(y);
    svg.str("\" width=\"");
    svg.int(@max(0, w));
    svg.str("\" height=\"");
    svg.int(@max(0, h));
    svg.str("\"/></clipPath><g clip-path=\"url(#spreadsheet-clip-");
    svg.int(svg_clip_id);
    svg.str(")\">");
}

// ---------------------------------------------------------------------------
// Tests.

const testing = std.testing;

fn resetForTest() void {
    initialized = false;
    phase = .initializing;
    committed_at_ms = 0;
    undo_len = 0;
    redo_len = 0;
    clip_rows = 0;
    edit_mode = .none;
    scroll_row = 0;
    scroll_col = 0;
    ensureInit();
}

fn setForTest(name: []const u8, text: []const u8) void {
    const ref = lexRef(name, 0).?;
    sheet[@intCast(ref.r)][@intCast(ref.c)].set(text);
    markDirty();
}

fn numberAt(name: []const u8) f64 {
    const ref = lexRef(name, 0).?;
    return valueAt(ref.r, ref.c).number;
}

fn errAt(name: []const u8) ErrCode {
    const ref = lexRef(name, 0).?;
    return valueAt(ref.r, ref.c).err;
}

test "starting budget evaluates" {
    resetForTest();
    try testing.expectEqual(@as(f64, 3600), numberAt("E2"));
    try testing.expectEqual(@as(f64, 2015), numberAt("B8"));
    try testing.expectEqual(@as(f64, 6119), numberAt("E8"));
    try testing.expectEqual(@as(f64, 185), numberAt("B11"));
    try testing.expectApproxEqAbs(@as(f64, 403), numberAt("B9"), 1e-9);
}

test "formula grammar" {
    resetForTest();
    const cases = [_]struct { []const u8, f64 }{
        .{ "=2+3*4", 14 },
        .{ "=(2+3)*4", 20 },
        .{ "=2^3^2", 512 },
        .{ "=-2^2", -4 },
        .{ "=50%*B2", 600 },
        .{ "=10/4", 2.5 },
        .{ "=B2>C3", 1 },
        .{ "=B2<>1200", 0 },
        .{ "=IF(B11<200, 1, 2)", 1 },
        .{ "=ROUND(B9/7, 1)", 57.6 },
        .{ "=MAX(B2:D6)-MIN(B2:D6)", 1112 },
        .{ "=COUNT(A1:E6)", 20 },
        .{ "=sum(b2:b3, 5)", 1625 },
        .{ "=$B$2+B2", 2400 },
        .{ "=ABS(-3)+SQRT(16)", 7 },
    };
    for (cases) |case| {
        setForTest("H1", case[0]);
        try testing.expectApproxEqAbs(case[1], numberAt("H1"), 1e-9);
    }
}

test "formula errors" {
    resetForTest();
    setForTest("H1", "=1/0");
    try testing.expectEqual(ErrCode.div0, errAt("H1"));
    setForTest("H1", "=H2");
    setForTest("H2", "=H1+1");
    try testing.expectEqual(ErrCode.cycle, errAt("H1"));
    try testing.expectEqual(ErrCode.cycle, errAt("H2"));
    setForTest("H1", "=NOPE(1)");
    try testing.expectEqual(ErrCode.name, errAt("H1"));
    setForTest("H1", "=A2*2");
    try testing.expectEqual(ErrCode.value, errAt("H1"));
    setForTest("H1", "=2+");
    try testing.expectEqual(ErrCode.syntax, errAt("H1"));
    setForTest("H1", "=Z99");
    try testing.expectEqual(ErrCode.ref, errAt("H1"));
    setForTest("H1", "=AVERAGE(H5:H6)");
    try testing.expectEqual(ErrCode.div0, errAt("H1"));
}

test "number literals and formatting" {
    try testing.expectEqual(@as(?f64, 1200), parseNumberLiteral("1,200"));
    try testing.expectEqual(@as(?f64, -3.5), parseNumberLiteral("-3.5"));
    try testing.expectEqual(@as(?f64, 0.45), parseNumberLiteral("45%"));
    try testing.expectEqual(@as(?f64, 40), parseNumberLiteral("$40"));
    try testing.expectEqual(@as(?f64, 12), parseNumberLiteral("\u{20AC}12"));
    try testing.expectEqual(@as(?f64, null), parseNumberLiteral("12a"));
    try testing.expectEqual(@as(?f64, null), parseNumberLiteral(",5"));
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("1,234.5", formatNumber(1234.5, &buf));
    try testing.expectEqualStrings("-0.33", formatNumber(-1.0 / 3.0, &buf));
    try testing.expectEqualStrings("0.0012", formatNumber(0.00123, &buf));
    try testing.expectEqualStrings("1,000,000", formatNumber(1e6, &buf));
    try testing.expectEqualStrings("0", formatNumber(0, &buf));
    try testing.expectEqualStrings("1.5E+16", formatNumber(1.5e16, &buf));
    try testing.expectEqualStrings("2.5k", formatCompact(2500, &buf));
    try testing.expectEqualStrings("1k", formatCompact(1000, &buf));
    try testing.expectEqualStrings("250", formatCompact(250, &buf));
}

test "relative references shift on paste and fill" {
    var out: [CELL_CAP]u8 = undefined;
    try testing.expectEqualStrings("=SUM(B3:D3)", out[0..shiftFormula("=SUM(B2:D2)", 1, 0, &out)]);
    try testing.expectEqualStrings("=$B$2+C2", out[0..shiftFormula("=$B$2+B2", 0, 1, &out)]);
    try testing.expectEqualStrings("=B$2+$A3", out[0..shiftFormula("=A$2+$A2", 1, 1, &out)]);
    try testing.expectEqualStrings("=#REF!*2", out[0..shiftFormula("=A1*2", -1, 0, &out)]);

    resetForTest();
    moveTo(1, 4);
    end_r = 5;
    fill(true);
    try testing.expectEqualStrings("=SUM(B6:D6)", sheet[5][4].text());
    moveTo(7, 1);
    copySelection();
    moveTo(12, 2);
    pasteClipboard();
    try testing.expectEqualStrings("=SUM(C7:C11)", sheet[12][2].text());
}

test "undo and redo restore the sheet" {
    resetForTest();
    moveTo(1, 1);
    beginEdit(.enter, false);
    insertEdit("900");
    commitEdit();
    try testing.expectEqual(@as(f64, 3300), numberAt("E2"));
    undo();
    try testing.expectEqual(@as(f64, 3600), numberAt("E2"));
    redo();
    try testing.expectEqual(@as(f64, 3300), numberAt("E2"));
    clearRange(.{ .r0 = 1, .c0 = 1, .r1 = 5, .c1 = 3 });
    try testing.expectEqual(@as(f64, 0), numberAt("E8"));
    undo();
    try testing.expectEqual(@as(f64, 5819), numberAt("E8"));
}

test "clicking cells while typing a formula inserts references" {
    resetForTest();
    moveTo(12, 1);
    beginEdit(.enter, false);
    insertEdit("=SUM(");
    try testing.expect(canPoint());
    pointAt(1, 1, false);
    pointAt(5, 1, true);
    try testing.expectEqualStrings("=SUM(B2:B6", edit_buf[0..edit_len]);
    insertEdit(")");
    commitEdit();
    try testing.expectEqual(@as(f64, 2015), numberAt("B13"));
}

test "chart reads series names and categories from the sheet" {
    resetForTest();
    try testing.expect(buildChart());
    try testing.expectEqual(@as(usize, 5), chart.ncat);
    try testing.expectEqual(@as(usize, 3), chart.nser);
    try testing.expectEqualStrings("Jan", chart.sers[0].slice());
    try testing.expectEqualStrings("Leisure", chart.cats[4].slice());
    try testing.expectEqual(@as(f64, 455), chart.vals[2][1]);

    moveTo(7, 1);
    end_c = 3;
    try testing.expect(buildChart());
    try testing.expectEqual(@as(usize, 1), chart.nser);
    try testing.expectEqualStrings("Total", chart.sers[0].slice());
    try testing.expectEqualStrings("Feb", chart.cats[1].slice());

    moveTo(0, 0);
    try testing.expect(!buildChartFor(selRange()));
    try testing.expect(buildChart());
    try testing.expectEqual(@as(i32, 7), chart.range.r0);
    moveTo(2, 2);
    try testing.expect(buildChart());
    try testing.expectEqual(@as(usize, 5), chart.ncat);
}

test "frames render in every mode" {
    resetForTest();
    try testing.expectEqual(@as(u32, OUTPUT_BYTES), renderImpl(0));
    moveTo(3, 0);
    beginEdit(.enter, false);
    insertEdit("=B2+C3*Some long text here");
    _ = renderImpl(0);
    commitEdit();
    moveTo(60, 15);
    _ = renderImpl(0);
    anchor_r = 0;
    anchor_c = 0;
    end_r = MAX_ROW;
    end_c = MAX_COL;
    _ = renderImpl(0);
}

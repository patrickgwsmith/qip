//! Sudoku: a generated puzzle with pencil marks, drawn as a KTX2 frame.
//!
//! State changes only inside updates. `render` is a pure function of the game
//! state: it reads `game` and writes pixels, so a host may skip, repeat or
//! replay renders freely. Hover is not stored as state of its own; it is
//! derived from the last pointer position whenever it is needed.
//!
//! Puzzles come from an iterative uniqueness solver with an explicit stack and
//! a fixed work budget, so the module has no recursion and every loop has a
//! bound the loop verifier can see.

const std = @import("std");
const ktx = @import("ktx2_rgba8_srgb");

// ---------------------------------------------------------------------------
// Layout

const GRID: usize = 9;
const CELLS: usize = GRID * GRID;
const BOX: usize = 3;

const CELL_PX: usize = 54;
const BOARD_PX: usize = GRID * CELL_PX;
const MARGIN: usize = 18;
const BOARD_X: usize = MARGIN;
const BOARD_Y: usize = MARGIN;
const SLOT_PX: usize = CELL_PX / 3;

const CONTROLS_GAP: usize = 24;
const CONTROLS_W: usize = 216;
const CONTROLS_X: usize = BOARD_X + BOARD_PX + CONTROLS_GAP;

const PAD_BUTTON_PX: usize = 56;
const PAD_GAP: usize = 8;
const PAD_STRIDE: usize = PAD_BUTTON_PX + PAD_GAP;
const PAD_PX: usize = PAD_BUTTON_PX * 3 + PAD_GAP * 2;
const PAD_X: usize = CONTROLS_X + (CONTROLS_W - PAD_PX) / 2;
const PAD_Y: usize = BOARD_Y + (BOARD_PX - (PAD_PX + PAD_GAP + PAD_BUTTON_PX)) / 2;

const CLEAR_RECT = Rect{ .x = PAD_X + (PAD_PX - PAD_BUTTON_PX) / 2, .y = PAD_Y + PAD_PX + PAD_GAP, .w = PAD_BUTTON_PX, .h = PAD_BUTTON_PX };
const NEW_W: usize = (PAD_PX - PAD_GAP) / 2;
const NEW_H: usize = 56;
const NEW_RECT = Rect{ .x = PAD_X + (PAD_PX - NEW_W) / 2, .y = BOARD_Y + BOARD_PX - NEW_H, .w = NEW_W, .h = NEW_H };
const PAD_RECT = Rect{ .x = PAD_X, .y = PAD_Y, .w = PAD_PX, .h = PAD_PX };
const BOARD_RECT = Rect{ .x = BOARD_X, .y = BOARD_Y, .w = BOARD_PX, .h = BOARD_PX };

const WIDTH: usize = CONTROLS_X + CONTROLS_W + MARGIN;
const HEIGHT: usize = MARGIN + BOARD_PX + MARGIN;
const OUTPUT_BYTES: usize = ktx.HEADER_SIZE + WIDTH * HEIGHT * 4;

const LARGE_SCALE: usize = 6;
const SMALL_SCALE: usize = 2;

comptime {
    if (CELL_PX % 3 != 0 or CELL_PX % LARGE_SCALE != 0) {
        @compileError("cells must divide into mark thirds and large glyph pixels");
    }
}

// ---------------------------------------------------------------------------
// Input constants

const BUTTON_PRIMARY: i32 = 1 << 0;

const FLAG_KEY_DOWN: i32 = 1 << 0;
const FLAG_SHIFT: i32 = 1 << 2;
const FLAG_CTRL: i32 = 1 << 3;
const FLAG_ALT: i32 = 1 << 4;
const FLAG_META: i32 = 1 << 5;

const XK_BACKSPACE: i32 = 0xFF08;
const XK_RETURN: i32 = 0xFF0D;
const XK_LEFT: i32 = 0xFF51;
const XK_UP: i32 = 0xFF52;
const XK_RIGHT: i32 = 0xFF53;
const XK_DOWN: i32 = 0xFF54;
const XK_KP_ENTER: i32 = 0xFF8D;
const XK_KP_0: i32 = 0xFFB0;
const XK_KP_1: i32 = 0xFFB1;
const XK_KP_9: i32 = 0xFFB9;
const XK_DELETE: i32 = 0xFFFF;

/// The characters a US layout produces for Shift+1 through Shift+9. Hosts that
/// report the produced character instead of the digit still get pencil marks.
const SHIFTED_DIGITS = "!@#$%^&*(";

// ---------------------------------------------------------------------------
// Colours

const Color = [4]u8;

const COLOR_BG: Color = .{ 0x00, 0x00, 0x00, 0xFF };
const COLOR_GRID_THIN: Color = .{ 0x4A, 0x4A, 0x46, 0xFF };
const COLOR_GRID_BOLD: Color = .{ 0xF5, 0xF5, 0xF0, 0xFF };
const COLOR_SELECTED: Color = .{ 0xF2, 0xC9, 0x4C, 0xFF };
const COLOR_SELECTED_INK: Color = .{ 0x0F, 0x0F, 0x0E, 0xFF };
const COLOR_HOVER: Color = .{ 0x35, 0x2C, 0x11, 0xFF };
const COLOR_MARK_HOVER: Color = .{ 0xD2, 0xAD, 0x43, 0xFF };
const COLOR_MARK_HOVER_INK: Color = .{ 0x80, 0x6B, 0x2D, 0xFF };
const COLOR_SELECTED_CONFLICT: Color = .{ 0x78, 0x18, 0x0C, 0xFF };
const COLOR_GIVEN: Color = .{ 0xFF, 0xFF, 0xFF, 0xFF };
const COLOR_ENTERED: Color = COLOR_SELECTED;
const COLOR_CONFLICT: Color = .{ 0xFF, 0x6B, 0x57, 0xFF };
const COLOR_MARK: Color = .{ 0xA8, 0xA8, 0xA0, 0xFF };
const COLOR_CONTROL_BG: Color = .{ 0x1C, 0x20, 0x24, 0xFF };
const COLOR_CONTROL_HOVER: Color = .{ 0x3C, 0x39, 0x2A, 0xFF };
const COLOR_CONTROL_BORDER: Color = .{ 0x82, 0x8B, 0x94, 0xFF };

/// 5x7 glyphs, one byte per row, most significant of the low five bits on the left.
const Glyph = [7]u8;
const DIGIT_GLYPHS = [9]Glyph{
    .{ 0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
    .{ 0b11111, 0b00001, 0b00001, 0b11111, 0b10000, 0b10000, 0b11111 },
    .{ 0b11111, 0b00001, 0b00001, 0b01111, 0b00001, 0b00001, 0b11111 },
    .{ 0b10001, 0b10001, 0b10001, 0b11111, 0b00001, 0b00001, 0b00001 },
    .{ 0b11111, 0b10000, 0b10000, 0b11111, 0b00001, 0b00001, 0b11111 },
    .{ 0b11111, 0b10000, 0b10000, 0b11111, 0b10001, 0b10001, 0b11111 },
    .{ 0b11111, 0b00001, 0b00001, 0b00010, 0b00100, 0b00100, 0b00100 },
    .{ 0b11111, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b11111 },
    .{ 0b11111, 0b10001, 0b10001, 0b11111, 0b00001, 0b00001, 0b11111 },
};
const CROSS_GLYPH = Glyph{ 0b00000, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b00000 };

// ---------------------------------------------------------------------------
// Geometry helpers

const Rect = struct {
    x: usize,
    y: usize,
    w: usize,
    h: usize,

    fn contains(r: Rect, x: i32, y: i32) bool {
        if (x < 0 or y < 0) return false;
        const px: usize = @intCast(x);
        const py: usize = @intCast(y);
        return px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h;
    }
};

fn digitBit(digit: u8) u16 {
    return @as(u16, 1) << @intCast(digit - 1);
}

fn rowOf(cell: usize) usize {
    return cell / GRID;
}

fn colOf(cell: usize) usize {
    return cell % GRID;
}

fn boxOf(cell: usize) usize {
    return (rowOf(cell) / BOX) * BOX + colOf(cell) / BOX;
}

/// The cell under a point and the 3x3 mark slot (0..8, row-major) within it.
const BoardHit = struct { cell: u8, slot: u8 };

fn boardHit(x: i32, y: i32) ?BoardHit {
    if (!BOARD_RECT.contains(x, y)) return null;
    const lx: usize = @as(usize, @intCast(x)) - BOARD_X;
    const ly: usize = @as(usize, @intCast(y)) - BOARD_Y;
    const slot_x = (lx % CELL_PX) / SLOT_PX;
    const slot_y = (ly % CELL_PX) / SLOT_PX;
    return .{
        .cell = @intCast((ly / CELL_PX) * GRID + lx / CELL_PX),
        .slot = @intCast(slot_y * 3 + slot_x),
    };
}

/// The digit (1..9) of the number pad button under a point, or 0.
fn padDigitAt(x: i32, y: i32) u8 {
    if (!PAD_RECT.contains(x, y)) return 0;
    const lx: usize = @as(usize, @intCast(x)) - PAD_X;
    const ly: usize = @as(usize, @intCast(y)) - PAD_Y;
    if (lx % PAD_STRIDE >= PAD_BUTTON_PX or ly % PAD_STRIDE >= PAD_BUTTON_PX) return 0;
    return @intCast((ly / PAD_STRIDE) * 3 + lx / PAD_STRIDE + 1);
}

fn padButtonRect(digit: u8) Rect {
    const i: usize = digit - 1;
    return .{ .x = PAD_X + (i % 3) * PAD_STRIDE, .y = PAD_Y + (i / 3) * PAD_STRIDE, .w = PAD_BUTTON_PX, .h = PAD_BUTTON_PX };
}

fn cellRect(cell: usize) Rect {
    return .{ .x = BOARD_X + colOf(cell) * CELL_PX, .y = BOARD_Y + rowOf(cell) * CELL_PX, .w = CELL_PX, .h = CELL_PX };
}

fn slotRect(cell: usize, slot: usize) Rect {
    const c = cellRect(cell);
    return .{ .x = c.x + (slot % 3) * SLOT_PX, .y = c.y + (slot / 3) * SLOT_PX, .w = SLOT_PX, .h = SLOT_PX };
}

// ---------------------------------------------------------------------------
// Random numbers

const Rng = struct {
    state: u32,

    fn next(r: *Rng) u32 {
        var x = r.state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        r.state = x;
        return x;
    }

    fn below(r: *Rng, n: usize) usize {
        return r.next() % @as(u32, @intCast(n));
    }

    fn shuffle(r: *Rng, items: []u8) void {
        var i: usize = items.len;
        while (i > 1) : (i -= 1) {
            const j = r.below(i);
            std.mem.swap(u8, &items[i - 1], &items[j]);
        }
    }
};

// ---------------------------------------------------------------------------
// Solver

/// Bitmasks of the digits used in each row, column and box of a grid.
const Solver = struct {
    grid: [CELLS]u8,
    rows: [GRID]u16 = @splat(0),
    cols: [GRID]u16 = @splat(0),
    boxes: [GRID]u16 = @splat(0),

    /// Returns null when the filled cells already break a rule.
    fn init(grid: [CELLS]u8) ?Solver {
        var s = Solver{ .grid = @splat(0) };
        for (grid, 0..) |digit, cell| {
            if (digit == 0) continue;
            if (s.options(cell) & digitBit(digit) == 0) return null;
            s.place(cell, digit);
        }
        return s;
    }

    fn options(s: *const Solver, cell: usize) u16 {
        return 0x1FF & ~(s.rows[rowOf(cell)] | s.cols[colOf(cell)] | s.boxes[boxOf(cell)]);
    }

    fn place(s: *Solver, cell: usize, digit: u8) void {
        const bit = digitBit(digit);
        s.grid[cell] = digit;
        s.rows[rowOf(cell)] |= bit;
        s.cols[colOf(cell)] |= bit;
        s.boxes[boxOf(cell)] |= bit;
    }

    fn unplace(s: *Solver, cell: usize) void {
        const keep = ~digitBit(s.grid[cell]);
        s.grid[cell] = 0;
        s.rows[rowOf(cell)] &= keep;
        s.cols[colOf(cell)] &= keep;
        s.boxes[boxOf(cell)] &= keep;
    }

    const Pick = union(enum) {
        /// Every cell is filled.
        solved,
        /// Some empty cell has no possible digit.
        dead_end,
        /// The empty cell with the fewest options.
        branch: Frame,
    };

    fn pick(s: *const Solver) Pick {
        var best: Frame = undefined;
        var best_count: u32 = 10;
        for (0..CELLS) |cell| {
            if (s.grid[cell] != 0) continue;
            const opts = s.options(cell);
            const n = @popCount(opts);
            if (n == 0) return .dead_end;
            // Return a forced cell at once rather than breaking out: a break
            // lets LLVM reuse the loop counter for `best`, which the loop
            // verifier then sees as an unproven write to the counter.
            if (n == 1) return .{ .branch = .{ .cell = @intCast(cell), .remaining = opts } };
            if (n < best_count) {
                best_count = n;
                best = .{ .cell = @intCast(cell), .remaining = opts };
            }
        }
        return if (best_count == 10) .solved else .{ .branch = best };
    }
};

const Frame = struct { cell: u8, remaining: u16 };

/// Search steps allowed for one uniqueness check. Across 3,000 generated
/// puzzles no check needed more than 4,096 steps. A check that runs out
/// counts as not unique, so the clue stays and the puzzle stays unique.
const SOLVE_BUDGET: u32 = 50_000;

const SolveResult = struct {
    /// Solutions found, at most `limit`.
    count: u8,
    /// True when the search either reached `limit` or explored every branch,
    /// so `count` is exact up to `limit`.
    complete: bool,
};

/// Counts solutions up to `limit` with a depth-first search on an explicit
/// stack. `budget` bounds the number of search steps.
noinline fn countSolutions(grid: [CELLS]u8, limit: u8, budget: u32) SolveResult {
    var s = Solver.init(grid) orelse return .{ .count = 0, .complete = true };
    var stack: [CELLS]Frame = undefined;
    var depth: usize = 0;
    var count: u8 = 0;

    switch (s.pick()) {
        .solved => return .{ .count = 1, .complete = true },
        .dead_end => return .{ .count = 0, .complete = true },
        .branch => |frame| {
            stack[0] = frame;
            depth = 1;
        },
    }

    // Each step tries the next digit of the deepest open cell. A frame is
    // pushed only while an empty cell remains, so depth never exceeds CELLS.
    var steps: u32 = 0;
    while (depth > 0 and steps < budget) : (steps += 1) {
        const top = &stack[depth - 1];
        if (s.grid[top.cell] != 0) s.unplace(top.cell);
        if (top.remaining == 0) {
            depth -= 1;
            continue;
        }
        const bit = top.remaining & (~top.remaining +% 1);
        top.remaining ^= bit;
        s.place(top.cell, @as(u8, @ctz(bit)) + 1);

        switch (s.pick()) {
            .solved => {
                count += 1;
                if (count >= limit) return .{ .count = count, .complete = true };
            },
            .dead_end => {},
            .branch => |frame| {
                stack[depth] = frame;
                depth += 1;
            },
        }
    }
    return .{ .count = count, .complete = depth == 0 };
}

fn hasUniqueSolution(grid: [CELLS]u8) bool {
    const result = countSolutions(grid, 2, SOLVE_BUDGET);
    return result.complete and result.count == 1;
}

// ---------------------------------------------------------------------------
// Puzzle generation

/// A random complete grid: a valid base pattern with its digits relabelled,
/// rows and columns shuffled within bands and stacks, bands and stacks
/// shuffled, and an optional transpose.
fn randomSolution(rng: *Rng) [CELLS]u8 {
    var digits = [9]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9 };
    rng.shuffle(&digits);

    var rows: [GRID]u8 = undefined;
    var cols: [GRID]u8 = undefined;
    var bands = [3]u8{ 0, 1, 2 };
    var stacks = [3]u8{ 0, 1, 2 };
    rng.shuffle(&bands);
    rng.shuffle(&stacks);
    for (0..3) |b| {
        var in_band = [3]u8{ 0, 1, 2 };
        var in_stack = [3]u8{ 0, 1, 2 };
        rng.shuffle(&in_band);
        rng.shuffle(&in_stack);
        for (0..3) |k| {
            rows[b * 3 + k] = bands[b] * 3 + in_band[k];
            cols[b * 3 + k] = stacks[b] * 3 + in_stack[k];
        }
    }
    const transpose = rng.next() & 1 != 0;

    var out: [CELLS]u8 = undefined;
    for (0..GRID) |r| {
        for (0..GRID) |c| {
            const rr: usize = if (transpose) cols[c] else rows[r];
            const cc: usize = if (transpose) rows[r] else cols[c];
            out[r * GRID + c] = digits[(rr * 3 + rr / 3 + cc) % 9];
        }
    }
    return out;
}

const MIN_CLUES: usize = 30;
const CLUE_SPREAD: usize = 9;

/// Removes clues from a random solution, in random order, keeping each
/// removal only if the puzzle still has exactly one solution.
fn randomPuzzle(rng: *Rng) [CELLS]u8 {
    var grid = randomSolution(rng);
    const target = MIN_CLUES + rng.below(CLUE_SPREAD);

    var order: [CELLS]u8 = undefined;
    for (&order, 0..) |*slot, i| slot.* = @intCast(i);
    rng.shuffle(&order);

    var clues: usize = CELLS;
    for (order) |cell| {
        if (clues <= target) break;
        const digit = grid[cell];
        grid[cell] = 0;
        if (hasUniqueSolution(grid)) {
            clues -= 1;
        } else {
            grid[cell] = digit;
        }
    }
    return grid;
}

// ---------------------------------------------------------------------------
// Game state

const CONTROL_NONE: u8 = 0;
// 1..9 are the number pad digits.
const CONTROL_CLEAR: u8 = 10;
const CONTROL_NEW: u8 = 11;

const NO_CELL: u8 = 0xFF;

const Direction = enum { left, right, up, down };

/// What the pointer highlights. Derived from the game, never stored.
const Hover = struct {
    /// An editable cell other than the selected one.
    cell: u8 = NO_CELL,
    /// A mark slot (1..9) in the selected cell when it holds no value.
    mark: u8 = 0,
    /// A control that would do something if pressed.
    control: u8 = CONTROL_NONE,
};

const Game = struct {
    givens: [CELLS]u8 = @splat(0),
    values: [CELLS]u8 = @splat(0),
    marks: [CELLS]u16 = @splat(0),
    /// Always an editable cell.
    selected: u8 = 0,
    rng: Rng = .{ .state = 0xC13FA9A9 },
    pointer_x: i32 = -1,
    pointer_y: i32 = -1,
    primary_down: bool = false,

    fn newPuzzle(g: *Game) void {
        g.givens = randomPuzzle(&g.rng);
        g.values = g.givens;
        g.marks = @splat(0);
        g.selected = 0;
        for (0..CELLS) |cell| {
            if (g.givens[cell] == 0) {
                g.selected = @intCast(cell);
                break;
            }
        }
    }

    fn editable(g: *const Game, cell: usize) bool {
        return g.givens[cell] == 0;
    }

    fn setValue(g: *Game, digit: u8) bool {
        const cell = g.selected;
        if (g.values[cell] == digit and g.marks[cell] == 0) return false;
        g.values[cell] = digit;
        g.marks[cell] = 0;
        return true;
    }

    fn toggleMark(g: *Game, digit: u8) bool {
        const cell = g.selected;
        g.values[cell] = 0;
        g.marks[cell] ^= digitBit(digit);
        return true;
    }

    fn clearSelected(g: *Game) bool {
        const cell = g.selected;
        if (g.values[cell] == 0 and g.marks[cell] == 0) return false;
        g.values[cell] = 0;
        g.marks[cell] = 0;
        return true;
    }

    /// Moves to the nearest editable cell in a direction, if there is one.
    /// The editable cells of the row or column form a bitmask, so finding the
    /// nearest one is a bit scan rather than a search loop.
    fn moveSelection(g: *Game, dir: Direction) bool {
        const horizontal = dir == .left or dir == .right;
        const row = rowOf(g.selected);
        const col = colOf(g.selected);
        var line: u16 = 0;
        for (0..GRID) |i| {
            const cell = if (horizontal) row * GRID + i else i * GRID + col;
            if (g.editable(cell)) line |= @as(u16, 1) << @intCast(i);
        }
        const pos: u4 = @intCast(if (horizontal) col else row);
        const forward = dir == .right or dir == .down;
        const ahead = if (forward) line & ~((@as(u16, 2) << pos) - 1) else line & ((@as(u16, 1) << pos) - 1);
        if (ahead == 0) return false;
        const next: usize = if (forward) @ctz(ahead) else 15 - @as(usize, @clz(ahead));
        g.selected = @intCast(if (horizontal) row * GRID + next else next * GRID + col);
        return true;
    }

    fn hover(g: *const Game) Hover {
        var h = Hover{};
        const x = g.pointer_x;
        const y = g.pointer_y;
        if (boardHit(x, y)) |hit| {
            if (hit.cell == g.selected) {
                if (g.values[hit.cell] == 0) h.mark = hit.slot + 1;
            } else if (g.editable(hit.cell)) {
                h.cell = hit.cell;
            }
        }
        const digit = padDigitAt(x, y);
        if (digit != 0) {
            if (digit != g.values[g.selected]) h.control = digit;
        } else if (CLEAR_RECT.contains(x, y)) {
            if (g.values[g.selected] != 0 or g.marks[g.selected] != 0) h.control = CONTROL_CLEAR;
        } else if (NEW_RECT.contains(x, y)) {
            h.control = CONTROL_NEW;
        }
        return h;
    }

    fn press(g: *Game, x: i32, y: i32) bool {
        const digit = padDigitAt(x, y);
        if (digit != 0) return g.setValue(digit);
        if (CLEAR_RECT.contains(x, y)) return g.clearSelected();
        if (NEW_RECT.contains(x, y)) {
            g.newPuzzle();
            return true;
        }
        const hit = boardHit(x, y) orelse return false;
        if (!g.editable(hit.cell)) return false;
        if (hit.cell != g.selected) {
            g.selected = hit.cell;
            return true;
        }
        if (g.values[hit.cell] != 0) return false;
        return g.toggleMark(hit.slot + 1);
    }

    fn pointer(g: *Game, buttons: i32, x: i32, y: i32) bool {
        const before = g.hover();
        const primary = buttons & BUTTON_PRIMARY != 0;
        const pressed = primary and !g.primary_down and g.press(x, y);
        g.primary_down = primary;
        g.pointer_x = x;
        g.pointer_y = y;
        return pressed or !std.meta.eql(before, g.hover());
    }

    fn key(g: *Game, keysym: i32, flags: i32) bool {
        if (flags & FLAG_KEY_DOWN == 0) return false;
        const shortcut = flags & (FLAG_CTRL | FLAG_ALT | FLAG_META) != 0;
        switch (keysym) {
            'r', 'R', 'n', 'N', XK_RETURN, XK_KP_ENTER => {
                if (shortcut) return false;
                g.newPuzzle();
                return true;
            },
            XK_LEFT => return g.moveSelection(.left),
            XK_RIGHT => return g.moveSelection(.right),
            XK_UP => return g.moveSelection(.up),
            XK_DOWN => return g.moveSelection(.down),
            XK_BACKSPACE, XK_DELETE, '0', XK_KP_0 => return g.clearSelected(),
            '1'...'9' => {
                const digit: u8 = @intCast(keysym - '0');
                if (flags & (FLAG_SHIFT | FLAG_CTRL) != 0) return g.toggleMark(digit);
                return g.setValue(digit);
            },
            XK_KP_1...XK_KP_9 => {
                const digit: u8 = @intCast(keysym - XK_KP_0);
                if (flags & (FLAG_SHIFT | FLAG_CTRL) != 0) return g.toggleMark(digit);
                return g.setValue(digit);
            },
            else => {
                if (keysym < 0 or keysym > 0x7F) return false;
                const index = std.mem.indexOfScalar(u8, SHIFTED_DIGITS, @intCast(keysym)) orelse return false;
                return g.toggleMark(@intCast(index + 1));
            },
        }
    }
};

fn initialGame() Game {
    @setEvalBranchQuota(50_000_000);
    var g = Game{};
    g.newPuzzle();
    return g;
}

/// The first puzzle is generated at compile time, so the first `render` has
/// nothing to initialize and every render only reads state.
var game: Game = initialGame();

// ---------------------------------------------------------------------------
// Drawing

const Canvas = struct {
    pixels: []u8,

    fn fill(cv: Canvas, r: Rect, color: Color) void {
        const x1 = @min(r.x + r.w, WIDTH);
        const y1 = @min(r.y + r.h, HEIGHT);
        if (r.x >= x1) return;
        var y = r.y;
        while (y < y1) : (y += 1) {
            const row = cv.pixels[(y * WIDTH + r.x) * 4 .. (y * WIDTH + x1) * 4];
            var i: usize = 0;
            while (i < row.len) : (i += 4) row[i..][0..4].* = color;
        }
    }

    fn outline(cv: Canvas, r: Rect, t: usize, color: Color) void {
        cv.fill(.{ .x = r.x, .y = r.y, .w = r.w, .h = t }, color);
        cv.fill(.{ .x = r.x, .y = r.y + r.h - t, .w = r.w, .h = t }, color);
        cv.fill(.{ .x = r.x, .y = r.y, .w = t, .h = r.h }, color);
        cv.fill(.{ .x = r.x + r.w - t, .y = r.y, .w = t, .h = r.h }, color);
    }

    /// Draws a glyph centred in a rectangle.
    fn glyph(cv: Canvas, g: Glyph, in: Rect, scale: usize, color: Color) void {
        const x0 = in.x + (in.w - 5 * scale) / 2;
        const y0 = in.y + (in.h - 7 * scale) / 2;
        for (g, 0..) |bits, row| {
            for (0..5) |col| {
                if ((bits >> @intCast(4 - col)) & 1 == 0) continue;
                cv.fill(.{ .x = x0 + col * scale, .y = y0 + row * scale, .w = scale, .h = scale }, color);
            }
        }
    }

    fn digit(cv: Canvas, d: u8, in: Rect, scale: usize, color: Color) void {
        cv.glyph(DIGIT_GLYPHS[d - 1], in, scale, color);
    }
};

/// Cells whose value repeats in their row, column or box.
///
/// The drawing helpers below are kept out of line so that LLVM does not fuse
/// their loops into shapes the loop verifier cannot prove.
noinline fn findConflicts(values: *const [CELLS]u8, out: *[CELLS]bool) void {
    const twice = repeatedDigits(values);
    for (0..CELLS) |cell| {
        const dup = twice[0][rowOf(cell)] | twice[1][colOf(cell)] | twice[2][boxOf(cell)];
        out[cell] = dup & valueBit(values[cell]) != 0;
    }
}

/// For each row, column and box, the digits that appear more than once.
noinline fn repeatedDigits(values: *const [CELLS]u8) [3][GRID]u16 {
    var seen: [3][GRID]u16 = @splat(@splat(0));
    var twice: [3][GRID]u16 = @splat(@splat(0));
    for (0..CELLS) |cell| {
        const bit = valueBit(values[cell]);
        const units = [3]usize{ rowOf(cell), colOf(cell), boxOf(cell) };
        for (units, 0..) |u, kind| {
            twice[kind][u] |= seen[kind][u] & bit;
            seen[kind][u] |= bit;
        }
    }
    return twice;
}

/// The bit for a value, or 0 for an empty cell.
fn valueBit(v: u8) u16 {
    return if (v == 0) 0 else digitBit(v);
}

fn draw(g: *const Game, cv: Canvas) void {
    const hover = g.hover();
    drawBoard(g, cv, hover);
    drawCells(g, cv);
    drawControls(g, cv, hover);
}

noinline fn drawBoard(g: *const Game, cv: Canvas, hover: Hover) void {
    const sel = g.selected;
    cv.fill(.{ .x = 0, .y = 0, .w = WIDTH, .h = HEIGHT }, COLOR_BG);
    if (hover.cell != NO_CELL) cv.fill(cellRect(hover.cell), COLOR_HOVER);
    cv.fill(cellRect(sel), COLOR_SELECTED);
    if (hover.mark != 0) {
        const slot = slotRect(sel, hover.mark - 1);
        cv.fill(slot, COLOR_MARK_HOVER);
        if (g.marks[sel] & digitBit(hover.mark) == 0) cv.digit(hover.mark, slot, SMALL_SCALE, COLOR_MARK_HOVER_INK);
    }

    for (0..GRID + 1) |i| {
        const bold = i % BOX == 0;
        const t: usize = if (bold) 2 else 1;
        const color = if (bold) COLOR_GRID_BOLD else COLOR_GRID_THIN;
        cv.fill(.{ .x = BOARD_X + i * CELL_PX, .y = BOARD_Y, .w = t, .h = BOARD_PX + 1 }, color);
        cv.fill(.{ .x = BOARD_X, .y = BOARD_Y + i * CELL_PX, .w = BOARD_PX + 1, .h = t }, color);
    }
}

noinline fn drawCells(g: *const Game, cv: Canvas) void {
    var clash: [CELLS]bool = undefined;
    findConflicts(&g.values, &clash);
    for (0..CELLS) |cell| {
        const selected = cell == g.selected;
        const v = g.values[cell];
        if (v != 0) {
            const color = if (clash[cell])
                (if (selected) COLOR_SELECTED_CONFLICT else COLOR_CONFLICT)
            else if (selected)
                COLOR_SELECTED_INK
            else if (!g.editable(cell))
                COLOR_GIVEN
            else
                COLOR_ENTERED;
            cv.digit(v, cellRect(cell), LARGE_SCALE, color);
        } else {
            drawMarks(cv, cell, g.marks[cell], if (selected) COLOR_SELECTED_INK else COLOR_MARK);
        }
    }
}

noinline fn drawMarks(cv: Canvas, cell: usize, marks: u16, ink: Color) void {
    for (0..9) |slot| {
        const digit: u8 = @intCast(slot + 1);
        if (marks & digitBit(digit) != 0) cv.digit(digit, slotRect(cell, slot), SMALL_SCALE, ink);
    }
}

noinline fn drawPad(cv: Canvas, value: u8, hovered: u8) void {
    for (0..9) |i| {
        const digit: u8 = @intCast(i + 1);
        const r = padButtonRect(digit);
        const active = value == digit;
        cv.fill(r, if (active) COLOR_SELECTED else if (hovered == digit) COLOR_CONTROL_HOVER else COLOR_CONTROL_BG);
        cv.outline(r, 2, if (active) COLOR_SELECTED else COLOR_CONTROL_BORDER);
        cv.digit(digit, r, LARGE_SCALE, if (active) COLOR_SELECTED_INK else COLOR_GIVEN);
    }
}

noinline fn drawControls(g: *const Game, cv: Canvas, hover: Hover) void {
    const sel = g.selected;
    const value = g.values[sel];
    drawPad(cv, value, hover.control);

    // The clear button lights up when the selected cell is already empty.
    const empty = value == 0 and g.marks[sel] == 0;
    cv.fill(CLEAR_RECT, if (empty) COLOR_SELECTED else if (hover.control == CONTROL_CLEAR) COLOR_CONTROL_HOVER else COLOR_CONTROL_BG);
    cv.outline(CLEAR_RECT, 2, if (empty) COLOR_SELECTED else COLOR_CONTROL_BORDER);
    cv.glyph(CROSS_GLYPH, CLEAR_RECT, LARGE_SCALE, if (empty) COLOR_SELECTED_INK else COLOR_GIVEN);

    cv.fill(NEW_RECT, if (hover.control == CONTROL_NEW) COLOR_CONTROL_HOVER else COLOR_CONTROL_BG);
    cv.outline(NEW_RECT, 2, COLOR_CONTROL_BORDER);
    drawDie(cv, NEW_RECT);
}

/// A five-pip die face for the new-puzzle button.
fn drawDie(cv: Canvas, button: Rect) void {
    const size: usize = 28;
    const pip: usize = 4;
    const x0 = button.x + (button.w - size) / 2;
    const y0 = button.y + (button.h - size) / 2;
    const near = 6;
    const far = size - 10;
    const mid = (size - pip) / 2;
    cv.outline(.{ .x = x0, .y = y0, .w = size, .h = size }, 2, COLOR_GIVEN);
    cv.fill(.{ .x = x0 + near, .y = y0 + near, .w = pip, .h = pip }, COLOR_GIVEN);
    cv.fill(.{ .x = x0 + far, .y = y0 + near, .w = pip, .h = pip }, COLOR_GIVEN);
    cv.fill(.{ .x = x0 + mid, .y = y0 + mid, .w = pip, .h = pip }, COLOR_GIVEN);
    cv.fill(.{ .x = x0 + near, .y = y0 + far, .w = pip, .h = pip }, COLOR_GIVEN);
    cv.fill(.{ .x = x0 + far, .y = y0 + far, .w = pip, .h = pip }, COLOR_GIVEN);
}

// ---------------------------------------------------------------------------
// Component exports

var output_buf: [OUTPUT_BYTES]u8 = undefined;

const Phase = enum { initializing, ready, updating };
var phase: Phase = .initializing;
var begun_at_ms: i64 = 0;
var committed_at_ms: i64 = 0;

const OUTPUT_CONTENT_TYPE = ktx.CONTENT_TYPE;

export fn input_ptr() u32 {
    return 0;
}

export fn input_bytes_cap() u32 {
    return 0;
}

export fn output_bytes_cap() u32 {
    return OUTPUT_BYTES;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

export fn begin_update_at(now_ms: i64) void {
    if (phase != .ready) @trap();
    if (now_ms <= 0 or now_ms <= committed_at_ms) @trap();
    begun_at_ms = now_ms;
    phase = .updating;
}

export fn key_event(keysym: i32, flags: i32) i32 {
    if (phase != .updating) @trap();
    return @intFromBool(game.key(keysym, flags));
}

export fn pointer_event(buttons: i32, x: i32, y: i32) i32 {
    if (phase != .updating) @trap();
    return @intFromBool(game.pointer(buttons, x, y));
}

/// Sudoku never schedules a wake, so it returns the update's own time.
export fn finish_update() i64 {
    if (phase != .updating) @trap();
    committed_at_ms = begun_at_ms;
    phase = .ready;
    return begun_at_ms;
}

fn renderImpl(input_size: u32) u32 {
    if (input_size != 0) @trap();
    if (phase == .updating) @trap();
    _ = ktx.writeHeader(&output_buf, WIDTH, HEIGHT) orelse @trap();
    draw(&game, .{ .pixels = output_buf[ktx.HEADER_SIZE..] });
    phase = .ready;
    return OUTPUT_BYTES;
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
// Tests

const testing = std.testing;

fn clueCount(grid: [CELLS]u8) usize {
    var n: usize = 0;
    for (grid) |v| n += @intFromBool(v != 0);
    return n;
}

fn parseGrid(text: *const [CELLS]u8) [CELLS]u8 {
    var out: [CELLS]u8 = undefined;
    for (text, 0..) |ch, i| out[i] = if (ch == '.') 0 else ch - '0';
    return out;
}

test "solver counts solutions exactly" {
    const unique = parseGrid("53..7....6..195....98....6.8...6...34..8.3..17...2...6.6....28....419..5....8..79");
    try testing.expectEqual(SolveResult{ .count = 1, .complete = true }, countSolutions(unique, 2, SOLVE_BUDGET));

    const empty: [CELLS]u8 = @splat(0);
    try testing.expectEqual(SolveResult{ .count = 2, .complete = true }, countSolutions(empty, 2, SOLVE_BUDGET));

    var clash: [CELLS]u8 = @splat(0);
    clash[0] = 4;
    clash[8] = 4;
    try testing.expectEqual(SolveResult{ .count = 0, .complete = true }, countSolutions(clash, 2, SOLVE_BUDGET));
}

test "solver reports an exhausted budget as incomplete" {
    const empty: [CELLS]u8 = @splat(0);
    try testing.expect(!countSolutions(empty, 2, 3).complete);
    // An incomplete check never counts as unique.
    const hardest = parseGrid("8..........36......7..9.2...5...7.......457.....1...3...1....68..85...1..9....4..");
    try testing.expect(!(countSolutions(hardest, 2, 5).complete));
    try testing.expect(hasUniqueSolution(hardest));
}

test "random solutions are valid grids" {
    var rng = Rng{ .state = 1 };
    for (0..200) |_| {
        const grid = randomSolution(&rng);
        try testing.expect(Solver.init(grid) != null);
        try testing.expectEqual(CELLS, clueCount(grid));
    }
}

test "generated puzzles are unique and within the clue range" {
    var rng = Rng{ .state = 0xC13FA9A9 };
    for (0..40) |_| {
        const puzzle = randomPuzzle(&rng);
        try testing.expect(hasUniqueSolution(puzzle));
        const clues = clueCount(puzzle);
        try testing.expect(clues >= MIN_CLUES and clues < MIN_CLUES + CLUE_SPREAD);
    }
}

test "the compile-time first puzzle matches the runtime generator" {
    var g = Game{};
    g.newPuzzle();
    try testing.expectEqualSlices(u8, &g.givens, &initialGame().givens);
    try testing.expect(hasUniqueSolution(g.givens));
    try testing.expect(g.editable(g.selected));
}

test "render is pure and repeatable" {
    var g = initialGame();
    g.pointer_x = BOARD_X + 5;
    g.pointer_y = BOARD_Y + 5;
    const before = g;
    var a: [WIDTH * HEIGHT * 4]u8 = undefined;
    var b: [WIDTH * HEIGHT * 4]u8 = undefined;
    draw(&g, .{ .pixels = &a });
    draw(&g, .{ .pixels = &b });
    try testing.expect(std.meta.eql(before, g));
    try testing.expectEqualSlices(u8, &a, &b);
}

test "keys set values, toggle marks and clear" {
    var g = initialGame();
    const cell = g.selected;
    try testing.expect(g.key('5', FLAG_KEY_DOWN));
    try testing.expectEqual(@as(u8, 5), g.values[cell]);
    try testing.expect(!g.key('5', FLAG_KEY_DOWN));
    try testing.expect(!g.key('5', 0));

    try testing.expect(g.key('3', FLAG_KEY_DOWN | FLAG_SHIFT));
    try testing.expectEqual(@as(u8, 0), g.values[cell]);
    try testing.expectEqual(digitBit(3), g.marks[cell]);
    try testing.expect(g.key('#', FLAG_KEY_DOWN | FLAG_SHIFT));
    try testing.expectEqual(@as(u16, 0), g.marks[cell]);
    try testing.expect(g.key(XK_KP_1 + 6, FLAG_KEY_DOWN | FLAG_CTRL));
    try testing.expectEqual(digitBit(7), g.marks[cell]);

    try testing.expect(g.key(XK_BACKSPACE, FLAG_KEY_DOWN));
    try testing.expect(!g.key(XK_DELETE, FLAG_KEY_DOWN));

    const givens = g.givens;
    try testing.expect(!g.key('r', FLAG_KEY_DOWN | FLAG_META));
    try testing.expect(g.key('r', FLAG_KEY_DOWN));
    try testing.expect(!std.mem.eql(u8, &givens, &g.givens));
}

test "arrow keys skip given cells and stop at the edge" {
    var g = Game{};
    g.givens = @splat(0);
    g.givens[1] = 4;
    g.givens[2] = 7;
    g.values = g.givens;
    g.selected = 0;
    try testing.expect(g.moveSelection(.right));
    try testing.expectEqual(@as(u8, 3), g.selected);
    try testing.expect(g.moveSelection(.left));
    try testing.expectEqual(@as(u8, 0), g.selected);
    try testing.expect(!g.moveSelection(.left));
    try testing.expect(!g.moveSelection(.up));
    try testing.expect(g.moveSelection(.down));
    try testing.expectEqual(@as(u8, 9), g.selected);

    g.givens[18] = 1;
    g.givens[27] = 2;
    try testing.expect(g.moveSelection(.down));
    try testing.expectEqual(@as(u8, 36), g.selected);
    g.selected = 80;
    try testing.expect(!g.moveSelection(.right));
    try testing.expect(!g.moveSelection(.down));
}

test "pointer selects, previews and toggles marks" {
    var g = initialGame();
    var target: u8 = NO_CELL;
    for (0..CELLS) |cell| {
        if (cell != g.selected and g.editable(cell)) {
            target = @intCast(cell);
            break;
        }
    }
    const r = cellRect(target);
    const x: i32 = @intCast(r.x + SLOT_PX * 2 + 4);
    const y: i32 = @intCast(r.y + 4);

    try testing.expect(g.pointer(0, x, y));
    try testing.expectEqual(target, g.hover().cell);
    try testing.expect(!g.pointer(0, x + 1, y + 1));

    try testing.expect(g.pointer(BUTTON_PRIMARY, x, y));
    try testing.expectEqual(target, g.selected);
    // The mark preview appears as soon as the cell is selected.
    try testing.expectEqual(@as(u8, 3), g.hover().mark);
    try testing.expect(!g.pointer(BUTTON_PRIMARY, x, y));
    _ = g.pointer(0, x, y);

    try testing.expect(g.pointer(BUTTON_PRIMARY, x, y));
    try testing.expectEqual(digitBit(3), g.marks[target]);

    // Pressing a given cell does nothing.
    var given: usize = 0;
    while (given < CELLS and g.editable(given)) : (given += 1) {}
    const gr = cellRect(given);
    _ = g.pointer(0, 0, 0);
    try testing.expect(!g.pointer(BUTTON_PRIMARY, @intCast(gr.x + 27), @intCast(gr.y + 27)));
    try testing.expectEqual(target, g.selected);
}

test "conflicts mark repeated values in any unit" {
    var values: [CELLS]u8 = @splat(0);
    values[0] = 2;
    values[10] = 2; // same box
    values[40] = 6;
    var c: [CELLS]bool = undefined;
    findConflicts(&values, &c);
    try testing.expect(c[0] and c[10]);
    try testing.expect(!c[40]);
}

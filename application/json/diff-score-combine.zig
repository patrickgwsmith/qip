//! Combines one or more JSON diff score reports into a single normalized
//! `[0, 1]` score and optional pass/fail gate.
//!
//! Input (`application/json`): either a single JSON object containing a numeric
//! `"score"` field in `[0, 1]` (so a diff component can pipe directly into this
//! component) or a non-empty JSON array of up to 64 such objects. Each object
//! may also carry an optional `"metric"` string and positive `"weight"` number.
//! Because the output object also contains `"metric"` and `"score"`, combined
//! reports can be composed again at a higher level (for example, per-page
//! scores combined into a multi-page score).
//!
//! Uniforms (reset to defaults after every normal return from `render`):
//! - `mode` (u32, default 0): 0 = weighted mean, 1 = minimum, 2 = weighted
//!   geometric mean.
//! - `min_score` (f32, default 0): reject with mode 1 when combined score is
//!   below this threshold.
//! - `min_each` (f32, default 0): reject with mode 2 when any entry's score is
//!   below this threshold.
//! - `w0`, `w1`, `w2`, `w3` (f32, default -1): when non-negative, override the
//!   weight of entry 0..3 without editing the input JSON.
//!
//! Failure modes per input offset (`failure_modes_per_input_offset() == 3`):
//! - mode 0: malformed JSON, missing/out-of-range score, or zero total weight
//! - mode 1: combined score below `min_score` (offset = worst entry start)
//! - mode 2: an individual entry score below `min_each` (offset = failing entry)

const std = @import("std");

const INPUT_CAP: usize = 256 * 1024;
const OUTPUT_CAP: usize = 8192;
const MAX_ENTRIES: usize = 64;
const MAX_METRIC_LEN: usize = 64;
const MAX_JSON_DEPTH: usize = 32;
const FAILURE_MODES: u32 = 3;

const MODE_MALFORMED: u32 = 0;
const MODE_BELOW_MIN_SCORE: u32 = 1;
const MODE_BELOW_MIN_EACH: u32 = 2;

const COMBINE_WEIGHTED_MEAN: u32 = 0;
const COMBINE_MINIMUM: u32 = 1;
const COMBINE_GEOMETRIC_MEAN: u32 = 2;

const CONTENT_TYPE = "application/json";

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

var uniform_mode: u32 = COMBINE_WEIGHTED_MEAN;
var uniform_min_score: f32 = 0.0;
var uniform_min_each: f32 = 0.0;
var uniform_weights: [4]f32 = .{ -1.0, -1.0, -1.0, -1.0 };

fn resetUniforms() void {
    uniform_mode = COMBINE_WEIGHTED_MEAN;
    uniform_min_score = 0.0;
    uniform_min_each = 0.0;
    uniform_weights = .{ -1.0, -1.0, -1.0, -1.0 };
}

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_utf8_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_utf8_cap() u32 {
    return @intCast(OUTPUT_CAP);
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(CONTENT_TYPE.ptr));
}

export fn input_content_type_size() u32 {
    return CONTENT_TYPE.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return CONTENT_TYPE.len;
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

export fn uniform_set_mode(value: u32) u32 {
    uniform_mode = @min(value, COMBINE_GEOMETRIC_MEAN);
    return uniform_mode;
}

fn clampUnit(value: f32) f32 {
    if (!std.math.isFinite(value)) return 0.0;
    return @max(0.0, @min(1.0, value));
}

fn clampWeight(value: f32) f32 {
    if (!std.math.isFinite(value) or value < 0.0) return -1.0;
    return @min(value, 1_000_000.0);
}

export fn uniform_set_min_score(value: f32) f32 {
    uniform_min_score = clampUnit(value);
    return uniform_min_score;
}

export fn uniform_set_min_each(value: f32) f32 {
    uniform_min_each = clampUnit(value);
    return uniform_min_each;
}

export fn uniform_set_w0(value: f32) f32 {
    uniform_weights[0] = clampWeight(value);
    return uniform_weights[0];
}

export fn uniform_set_w1(value: f32) f32 {
    uniform_weights[1] = clampWeight(value);
    return uniform_weights[1];
}

export fn uniform_set_w2(value: f32) f32 {
    uniform_weights[2] = clampWeight(value);
    return uniform_weights[2];
}

export fn uniform_set_w3(value: f32) f32 {
    uniform_weights[3] = clampWeight(value);
    return uniform_weights[3];
}

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const Failure = struct {
    offset: usize,
    mode: u32,

    fn encode(self: Failure) u32 {
        return @intCast(self.offset * FAILURE_MODES + self.mode);
    }
};

const Outcome = union(enum) {
    ok: []const u8,
    failed: Failure,
};

const Entry = struct {
    start_offset: usize = 0,
    score: f64 = 0.0,
    weight: f64 = 1.0,
    has_score: bool = false,
    metric_buf: [MAX_METRIC_LEN]u8 = undefined,
    metric_len: usize = 0,

    fn metricSlice(self: *const Entry) []const u8 {
        return self.metric_buf[0..self.metric_len];
    }
};

const Parser = struct {
    src: []const u8,
    pos: usize = 0,

    fn skipWs(self: *Parser) void {
        var i = self.pos;
        while (i < self.src.len) : (i += 1) {
            const c = self.src[i];
            if (c != ' ' and c != '\t' and c != '\r' and c != '\n') break;
        }
        self.pos = i;
    }

    fn peek(self: *const Parser) ?u8 {
        if (self.pos >= self.src.len) return null;
        return self.src[self.pos];
    }

    fn consume(self: *Parser, expected: u8) bool {
        if (self.pos < self.src.len and self.src[self.pos] == expected) {
            self.pos += 1;
            return true;
        }
        return false;
    }

    fn matchLiteral(self: *Parser, lit: []const u8) bool {
        if (lit.len > self.src.len - self.pos) return false;
        var i: usize = 0;
        while (i < lit.len) : (i += 1) {
            if (self.src[self.pos + i] != lit[i]) return false;
        }
        self.pos += lit.len;
        return true;
    }

    /// Parses a JSON string starting at `"` and optionally copies its unescaped
    /// ASCII/UTF-8 bytes into `dst` (up to `dst.len`).
    fn parseString(self: *Parser, dst: ?[]u8) ?usize {
        if (!self.consume('"')) return null;
        const src = self.src;
        const start = self.pos;
        const limit = src.len - start;
        var out_len: usize = 0;
        var escaped = false;
        var unicode_rem: usize = 0;
        var k: usize = 0;
        while (k < limit) : (k += 1) {
            const i = start + k;
            const c = src[i];
            if (unicode_rem > 0) {
                if (!isHex(c)) return null;
                unicode_rem -= 1;
                if (unicode_rem == 0) {
                    if (dst) |buf| {
                        if (out_len < buf.len) {
                            buf[out_len] = '?';
                            out_len += 1;
                        }
                    }
                }
                continue;
            }
            if (escaped) {
                escaped = false;
                const decoded: ?u8 = switch (c) {
                    '"' => '"',
                    '\\' => '\\',
                    '/' => '/',
                    'b' => 0x08,
                    'f' => 0x0c,
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    'u' => blk: {
                        unicode_rem = 4;
                        break :blk null;
                    },
                    else => return null,
                };
                if (decoded) |byte| {
                    if (dst) |buf| {
                        if (out_len < buf.len) {
                            buf[out_len] = byte;
                            out_len += 1;
                        }
                    }
                }
                continue;
            }
            if (c == '\\') {
                escaped = true;
                continue;
            }
            if (c == '"') {
                self.pos = i + 1;
                return out_len;
            }
            if (c < 0x20) return null;
            if (dst) |buf| {
                if (out_len < buf.len) {
                    buf[out_len] = c;
                    out_len += 1;
                }
            }
        }
        return null;
    }

    /// Parses a JSON number into a finite `f64`.
    fn parseNumber(self: *Parser) ?f64 {
        const start = self.pos;
        var i = self.pos;
        if (i >= self.src.len) return null;

        var negative = false;
        if (self.src[i] == '-') {
            negative = true;
            i += 1;
            if (i >= self.src.len) return null;
        }

        // Integer part (no leading zeros except single '0').
        var int_val: f64 = 0.0;
        if (self.src[i] == '0') {
            i += 1;
            if (i < self.src.len and isDigit(self.src[i])) return null;
        } else if (isDigit(self.src[i])) {
            while (i < self.src.len) : (i += 1) {
                const c = self.src[i];
                if (!isDigit(c)) break;
                int_val = int_val * 10.0 + @as(f64, @floatFromInt(c - '0'));
            }
        } else {
            return null;
        }

        // Fractional part.
        var frac_val: f64 = 0.0;
        var frac_scale: f64 = 0.1;
        if (i < self.src.len and self.src[i] == '.') {
            i += 1;
            if (i >= self.src.len or !isDigit(self.src[i])) return null;
            while (i < self.src.len) : (i += 1) {
                const c = self.src[i];
                if (!isDigit(c)) break;
                frac_val += @as(f64, @floatFromInt(c - '0')) * frac_scale;
                frac_scale *= 0.1;
            }
        }

        // Exponent part.
        var exp_sign: i32 = 1;
        var exp_val: i32 = 0;
        if (i < self.src.len and (self.src[i] == 'e' or self.src[i] == 'E')) {
            i += 1;
            if (i < self.src.len and (self.src[i] == '+' or self.src[i] == '-')) {
                if (self.src[i] == '-') exp_sign = -1;
                i += 1;
            }
            if (i >= self.src.len or !isDigit(self.src[i])) return null;
            while (i < self.src.len) : (i += 1) {
                const c = self.src[i];
                if (!isDigit(c)) break;
                if (exp_val < 1000) exp_val = exp_val * 10 + @as(i32, c - '0');
            }
        }

        if (i == start) return null;
        self.pos = i;

        var result = int_val + frac_val;
        const abs_exp: usize = @intCast(@min(exp_val, 400));
        var e: usize = 0;
        while (e < abs_exp) : (e += 1) {
            if (exp_sign > 0) {
                result *= 10.0;
            } else {
                result *= 0.1;
            }
        }
        if (negative) result = -result;
        if (!std.math.isFinite(result)) return null;
        return result;
    }

    /// Skips any valid JSON value iteratively (no recursion, strictly bounded
    /// by `self.src.len`).
    fn skipValue(self: *Parser) bool {
        const Container = enum(u8) { object_key_or_end, object_after_value, array_elem_or_end, array_after_value };
        var stack: [MAX_JSON_DEPTH]Container = undefined;
        var depth: usize = 0;
        var expect_value = true;

        const max_steps = self.src.len + 1;
        var step: usize = 0;
        while (step < max_steps) : (step += 1) {
            self.skipWs();
            if (expect_value) {
                const c = self.peek() orelse return false;
                switch (c) {
                    '{' => {
                        self.pos += 1;
                        if (depth >= MAX_JSON_DEPTH) return false;
                        self.skipWs();
                        if (self.consume('}')) {
                            expect_value = false;
                        } else {
                            stack[depth] = .object_key_or_end;
                            depth += 1;
                            expect_value = false;
                        }
                    },
                    '[' => {
                        self.pos += 1;
                        if (depth >= MAX_JSON_DEPTH) return false;
                        self.skipWs();
                        if (self.consume(']')) {
                            expect_value = false;
                        } else {
                            stack[depth] = .array_elem_or_end;
                            depth += 1;
                            expect_value = true;
                        }
                    },
                    '"' => {
                        _ = self.parseString(null) orelse return false;
                        expect_value = false;
                    },
                    't' => {
                        if (!self.matchLiteral("true")) return false;
                        expect_value = false;
                    },
                    'f' => {
                        if (!self.matchLiteral("false")) return false;
                        expect_value = false;
                    },
                    'n' => {
                        if (!self.matchLiteral("null")) return false;
                        expect_value = false;
                    },
                    '-', '0'...'9' => {
                        _ = self.parseNumber() orelse return false;
                        expect_value = false;
                    },
                    else => return false,
                }
                if (!expect_value and depth == 0) return true;
                continue;
            }

            if (depth == 0) return true;
            const top = &stack[depth - 1];
            switch (top.*) {
                .object_key_or_end => {
                    _ = self.parseString(null) orelse return false;
                    self.skipWs();
                    if (!self.consume(':')) return false;
                    top.* = .object_after_value;
                    expect_value = true;
                },
                .object_after_value => {
                    if (self.consume(',')) {
                        top.* = .object_key_or_end;
                    } else if (self.consume('}')) {
                        depth -= 1;
                        if (depth == 0) return true;
                    } else {
                        return false;
                    }
                },
                .array_elem_or_end => {
                    top.* = .array_after_value;
                    if (self.consume(',')) {
                        expect_value = true;
                    } else if (self.consume(']')) {
                        depth -= 1;
                        if (depth == 0) return true;
                    } else {
                        return false;
                    }
                },
                .array_after_value => {
                    if (self.consume(',')) {
                        expect_value = true;
                    } else if (self.consume(']')) {
                        depth -= 1;
                        if (depth == 0) return true;
                    } else {
                        return false;
                    }
                },
            }
        }
        return false;
    }

    fn parseEntryObject(self: *Parser, entry: *Entry) ?usize {
        self.skipWs();
        entry.* = .{ .start_offset = self.pos };
        if (!self.consume('{')) return self.pos;

        self.skipWs();
        if (self.consume('}')) {
            return entry.start_offset; // Missing required "score"
        }

        var key_buf: [32]u8 = undefined;
        const max_fields = self.src.len;
        var field_step: usize = 0;
        while (field_step < max_fields) : (field_step += 1) {
            self.skipWs();
            const key_pos = self.pos;
            const key_len = self.parseString(&key_buf) orelse return key_pos;
            const key = key_buf[0..key_len];

            self.skipWs();
            if (!self.consume(':')) return self.pos;
            self.skipWs();
            const val_pos = self.pos;

            if (eqlBytes(key, "score")) {
                const s = self.parseNumber() orelse return val_pos;
                if (s < 0.0 or s > 1.0) return val_pos;
                entry.score = s;
                entry.has_score = true;
            } else if (eqlBytes(key, "weight")) {
                const w = self.parseNumber() orelse return val_pos;
                if (w < 0.0 or w > 1_000_000.0) return val_pos;
                entry.weight = w;
            } else if (eqlBytes(key, "metric")) {
                const m_len = self.parseString(&entry.metric_buf) orelse return val_pos;
                entry.metric_len = m_len;
            } else {
                if (!self.skipValue()) return val_pos;
            }

            self.skipWs();
            if (self.consume(',')) continue;
            if (self.consume('}')) {
                if (!entry.has_score) return entry.start_offset;
                return null;
            }
            return self.pos;
        }
        return self.pos;
    }
};

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isHex(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

fn eqlBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

const JsonWriter = struct {
    buf: []u8,
    len: usize = 0,

    const Error = error{OutputOverflow};

    fn append(self: *JsonWriter, bytes: []const u8) Error!void {
        if (self.len > self.buf.len or bytes.len > self.buf.len - self.len) {
            return error.OutputOverflow;
        }
        @memcpy(self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    fn appendByte(self: *JsonWriter, byte: u8) Error!void {
        if (self.len >= self.buf.len) return error.OutputOverflow;
        self.buf[self.len] = byte;
        self.len += 1;
    }

    fn appendU64(self: *JsonWriter, value: u64) Error!void {
        var digits: [20]u8 = undefined;
        var count: usize = 0;
        var remaining = value;
        var step: usize = 0;
        while (step < 20) : (step += 1) {
            digits[19 - count] = @intCast('0' + (remaining % 10));
            count += 1;
            remaining /= 10;
            if (remaining == 0) break;
        }
        try self.append(digits[20 - count ..]);
    }

    fn appendFixed6(self: *JsonWriter, value: f64) Error!void {
        if (!std.math.isFinite(value)) return error.OutputOverflow;
        const scale: f64 = 1_000_000.0;
        const negative = value < 0.0;
        const mag = if (negative) -value else value;
        const clamped = @min(mag, 1_000_000_000_000.0);
        const scaled: u64 = @intFromFloat(@floor(clamped * scale + 0.5));
        if (scaled == 0) {
            try self.appendByte('0');
            return;
        }
        if (negative) try self.appendByte('-');
        const whole = scaled / 1_000_000;
        const frac = scaled % 1_000_000;
        try self.appendU64(whole);
        if (frac == 0) return;

        var frac_digits: [6]u8 = undefined;
        var rem = frac;
        inline for (0..6) |k| {
            frac_digits[5 - k] = @intCast('0' + (rem % 10));
            rem /= 10;
        }
        var end: usize = 6;
        inline for (0..6) |k| {
            const pos = 5 - k;
            if (end == pos + 1 and frac_digits[pos] == '0') end = pos;
        }
        try self.appendByte('.');
        try self.append(frac_digits[0..end]);
    }

    fn appendJsonString(self: *JsonWriter, value: []const u8) Error!void {
        try self.appendByte('"');
        var i: usize = 0;
        while (i < value.len) : (i += 1) {
            const c = value[i];
            switch (c) {
                '"' => try self.append("\\\""),
                '\\' => try self.append("\\\\"),
                '\n' => try self.append("\\n"),
                '\r' => try self.append("\\r"),
                '\t' => try self.append("\\t"),
                0x00...0x08, 0x0b, 0x0c, 0x0e...0x1f => {
                    const hex = "0123456789abcdef";
                    try self.append("\\u00");
                    try self.appendByte(hex[c >> 4]);
                    try self.appendByte(hex[c & 0x0f]);
                },
                else => try self.appendByte(c),
            }
        }
        try self.appendByte('"');
    }

    fn appendMetricName(self: *JsonWriter, entry: *const Entry, index: usize) Error!void {
        if (entry.metric_len > 0) {
            try self.appendJsonString(entry.metricSlice());
        } else {
            try self.append("\"entry_");
            try self.appendU64(index);
            try self.appendByte('"');
        }
    }
};

const Aggregate = struct {
    min_val: f64,
    max_val: f64,
    worst_index: usize,
    total_weight: f64,
    weighted_sum: f64,
    weighted_log_sum: f64,
    any_zero_weighted: bool,
    has_min_each_fail: bool,
    min_each_fail_offset: usize,
};

noinline fn aggregateEntries(entries: []const Entry, min_each_f64: f64) Aggregate {
    var agg = Aggregate{
        .min_val = 2.0,
        .max_val = -1.0,
        .worst_index = 0,
        .total_weight = 0.0,
        .weighted_sum = 0.0,
        .weighted_log_sum = 0.0,
        .any_zero_weighted = false,
        .has_min_each_fail = false,
        .min_each_fail_offset = 0,
    };
    var idx: usize = 0;
    while (idx < entries.len) : (idx += 1) {
        const e = entries[idx];
        if (e.score < min_each_f64 and !agg.has_min_each_fail) {
            agg.has_min_each_fail = true;
            agg.min_each_fail_offset = e.start_offset;
        }
        if (e.score < agg.min_val) {
            agg.min_val = e.score;
            agg.worst_index = idx;
        }
        if (e.score > agg.max_val) {
            agg.max_val = e.score;
        }
        agg.total_weight += e.weight;
        agg.weighted_sum += e.weight * e.score;
        if (e.weight > 0.0) {
            if (e.score <= 0.0) {
                agg.any_zero_weighted = true;
            } else {
                agg.weighted_log_sum += e.weight * @log(e.score);
            }
        }
    }
    return agg;
}

noinline fn writeEntriesJson(w: *JsonWriter, entries: []const Entry) void {
    var idx: usize = 0;
    while (idx < entries.len) : (idx += 1) {
        if (idx > 0) w.appendByte(',') catch @trap();
        w.append("{\"metric\":") catch @trap();
        w.appendMetricName(&entries[idx], idx) catch @trap();
        w.append(",\"score\":") catch @trap();
        w.appendFixed6(entries[idx].score) catch @trap();
        w.append(",\"weight\":") catch @trap();
        w.appendFixed6(entries[idx].weight) catch @trap();
        w.appendByte('}') catch @trap();
    }
}

fn combineScores(input: []const u8) Outcome {
    var parser = Parser{ .src = input };
    parser.skipWs();

    var entries: [MAX_ENTRIES]Entry = undefined;
    var count: usize = 0;

    const first = parser.peek() orelse
        return .{ .failed = .{ .offset = 0, .mode = MODE_MALFORMED } };

    if (first == '{') {
        if (parser.parseEntryObject(&entries[0])) |err_pos| {
            return .{ .failed = .{ .offset = err_pos, .mode = MODE_MALFORMED } };
        }
        count = 1;
    } else if (first == '[') {
        parser.pos += 1;
        parser.skipWs();
        if (parser.peek() == ']') {
            return .{ .failed = .{ .offset = parser.pos, .mode = MODE_MALFORMED } };
        }
        var elem_step: usize = 0;
        while (elem_step < MAX_ENTRIES) : (elem_step += 1) {
            if (parser.parseEntryObject(&entries[elem_step])) |err_pos| {
                return .{ .failed = .{ .offset = err_pos, .mode = MODE_MALFORMED } };
            }
            count = elem_step + 1;
            parser.skipWs();
            if (parser.consume(',')) {
                if (count == MAX_ENTRIES) {
                    return .{ .failed = .{ .offset = parser.pos, .mode = MODE_MALFORMED } };
                }
                continue;
            }
            if (parser.consume(']')) break;
            return .{ .failed = .{ .offset = parser.pos, .mode = MODE_MALFORMED } };
        }
    } else {
        return .{ .failed = .{ .offset = parser.pos, .mode = MODE_MALFORMED } };
    }

    parser.skipWs();
    if (parser.pos != input.len) {
        return .{ .failed = .{ .offset = parser.pos, .mode = MODE_MALFORMED } };
    }

    // Apply CLI uniform weight overrides for entries 0..3.
    inline for (0..4) |k| {
        if (k < count and uniform_weights[k] >= 0.0) {
            entries[k].weight = @floatCast(uniform_weights[k]);
        }
    }

    const min_each_f64: f64 = @floatCast(uniform_min_each);
    const min_score_f64: f64 = @floatCast(uniform_min_score);
    const agg = aggregateEntries(entries[0..count], min_each_f64);

    if (agg.has_min_each_fail) {
        return .{ .failed = .{ .offset = agg.min_each_fail_offset, .mode = MODE_BELOW_MIN_EACH } };
    }

    const combined: f64 = switch (uniform_mode) {
        COMBINE_WEIGHTED_MEAN => blk: {
            if (agg.total_weight <= 0.0) {
                return .{ .failed = .{ .offset = entries[0].start_offset, .mode = MODE_MALFORMED } };
            }
            break :blk @max(0.0, @min(1.0, agg.weighted_sum / agg.total_weight));
        },
        COMBINE_MINIMUM => @max(0.0, @min(1.0, agg.min_val)),
        else => blk: {
            if (agg.total_weight <= 0.0) {
                return .{ .failed = .{ .offset = entries[0].start_offset, .mode = MODE_MALFORMED } };
            }
            if (agg.any_zero_weighted) break :blk 0.0;
            break :blk @max(0.0, @min(1.0, @exp(agg.weighted_log_sum / agg.total_weight)));
        },
    };

    if (combined < min_score_f64) {
        return .{ .failed = .{ .offset = entries[agg.worst_index].start_offset, .mode = MODE_BELOW_MIN_SCORE } };
    }

    const mode_name: []const u8 = switch (uniform_mode) {
        COMBINE_WEIGHTED_MEAN => "weighted_mean",
        COMBINE_MINIMUM => "minimum",
        else => "geometric_mean",
    };

    var w = JsonWriter{ .buf = &output_buf };
    w.append("{\"metric\":\"combined\",\"mode\":\"") catch @trap();
    w.append(mode_name) catch @trap();
    w.append("\",\"score\":") catch @trap();
    w.appendFixed6(combined) catch @trap();
    w.append(",\"min_score\":") catch @trap();
    w.appendFixed6(agg.min_val) catch @trap();
    w.append(",\"max_score\":") catch @trap();
    w.appendFixed6(agg.max_val) catch @trap();
    w.append(",\"count\":") catch @trap();
    w.appendU64(count) catch @trap();
    w.append(",\"total_weight\":") catch @trap();
    w.appendFixed6(agg.total_weight) catch @trap();
    w.append(",\"worst_index\":") catch @trap();
    w.appendU64(agg.worst_index) catch @trap();
    w.append(",\"worst_metric\":") catch @trap();
    w.appendMetricName(&entries[agg.worst_index], agg.worst_index) catch @trap();
    w.append(",\"entries\":[") catch @trap();
    writeEntriesJson(&w, entries[0..count]);
    w.append("]}") catch @trap();

    return .{ .ok = output_buf[0..w.len] };
}

export fn render(input_size: u32) RenderResult {
    defer resetUniforms();
    if (input_size > INPUT_CAP) @trap();
    return switch (combineScores(input_buf[0..input_size])) {
        .ok => |out| .{
            .output_size_or_failure = @intCast(out.len),
            .output_ptr = @intCast(@intFromPtr(out.ptr)),
            .failed = 0,
        },
        .failed => |failure| .{
            .output_size_or_failure = failure.encode(),
            .output_ptr = 0,
            .failed = 1,
        },
    };
}

// ---------------------------------------------------------------------------
// Tests

const testing = std.testing;

test "accepts a single diff report directly and skips extra fields" {
    const json =
        \\{"metric":"pixel_aa","score":0.985,"width":64,"nested":{"a":[1,true,null,"ok"]},"psnr_db":null}
    ;
    defer resetUniforms();
    const out = combineScores(json).ok;
    try testing.expect(std.mem.indexOf(u8, out, "\"metric\":\"combined\"") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"score\":0.985,") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"count\":1") != null);
    try testing.expect(std.mem.indexOf(u8, out, "\"worst_metric\":\"pixel_aa\"") != null);
}

test "combines multiple reports with weighted mean, minimum, and geometric mean" {
    const json =
        \\[{"metric":"pixel_aa","score":1.0},{"metric":"ssim","score":0.81}]
    ;
    defer resetUniforms();

    // Weighted mean with CLI weight overrides (0.25 and 0.75).
    _ = uniform_set_w0(0.25);
    _ = uniform_set_w1(0.75);
    const out_mean = combineScores(json).ok;
    resetUniforms();
    // 0.25 * 1.0 + 0.75 * 0.81 = 0.8575
    try testing.expect(std.mem.indexOf(u8, out_mean, "\"score\":0.8575,") != null);
    try testing.expect(std.mem.indexOf(u8, out_mean, "\"worst_metric\":\"ssim\"") != null);

    // Minimum mode.
    _ = uniform_set_mode(COMBINE_MINIMUM);
    const out_min = combineScores(json).ok;
    resetUniforms();
    try testing.expect(std.mem.indexOf(u8, out_min, "\"mode\":\"minimum\"") != null);
    try testing.expect(std.mem.indexOf(u8, out_min, "\"score\":0.81,") != null);

    // Geometric mean with equal weights: sqrt(1.0 * 0.81) = 0.9.
    _ = uniform_set_mode(COMBINE_GEOMETRIC_MEAN);
    const out_geo = combineScores(json).ok;
    resetUniforms();
    try testing.expect(std.mem.indexOf(u8, out_geo, "\"mode\":\"geometric_mean\"") != null);
    try testing.expect(std.mem.indexOf(u8, out_geo, "\"score\":0.9,") != null);
}

test "gates on min_score and min_each with distinct failure modes" {
    const json =
        \\[{"metric":"pixel_aa","score":1.0},{"metric":"ssim","score":0.8}]
    ;
    defer resetUniforms();

    // Mean is 0.9: fails min_score = 0.95 with mode 1.
    _ = uniform_set_min_score(0.95);
    const fail1 = combineScores(json).failed;
    resetUniforms();
    try testing.expectEqual(MODE_BELOW_MIN_SCORE, fail1.mode);

    // Mean 0.9 passes min_score = 0.85, but entry 1 (0.8) fails min_each = 0.85 with mode 2.
    _ = uniform_set_min_score(0.85);
    _ = uniform_set_min_each(0.85);
    const fail2 = combineScores(json).failed;
    resetUniforms();
    try testing.expectEqual(MODE_BELOW_MIN_EACH, fail2.mode);

    // Instance stays usable after rejections.
    try testing.expect(combineScores(json) == .ok);
}

test "rejects malformed JSON, empty arrays, and out-of-range scores" {
    try testing.expectEqual(MODE_MALFORMED, combineScores("").failed.mode);
    try testing.expectEqual(MODE_MALFORMED, combineScores("[]").failed.mode);
    try testing.expectEqual(MODE_MALFORMED, combineScores("{}").failed.mode);
    try testing.expectEqual(MODE_MALFORMED, combineScores("{\"score\":1.5}").failed.mode);
    try testing.expectEqual(MODE_MALFORMED, combineScores("{\"score\":-0.1}").failed.mode);
    try testing.expectEqual(MODE_MALFORMED, combineScores("{\"score\":0.5} trailing").failed.mode);
}

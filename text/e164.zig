// Normalizes a phone number into E.164-style form (`+` followed by 1 to 15
// ASCII digits) and rejects invalid input.
//
// Accepts optional leading and trailing ASCII whitespace (` `, `\t`, `\n`,
// `\f`, `\r`), an optional single leading `+`, digits `0`-`9`, and internal
// formatting separators (` `, `-`, `.`, and balanced non-empty `(` `)`).
//
// Rejection reports the offset of the first invalid byte, the 16th digit,
// or the input length when no digits are present or a `(` is left unclosed.
const INPUT_CAP: usize = 64 * 1024;
const MAX_DIGITS: usize = 15;
const OUTPUT_CAP: usize = MAX_DIGITS + 1;

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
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

export fn failure_modes_per_input_offset() u32 {
    return 1;
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isTrimWhitespace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == 0x0c or c == '\r';
}

fn reject(offset: usize) RenderResult {
    return .{
        .output_size_or_failure = @intCast(offset),
        .output_ptr = 0,
        .failed = 1,
    };
}

fn renderImpl(input_size_in: u32) RenderResult {
    const input_size: usize = @intCast(input_size_in);
    if (input_size > INPUT_CAP) @trap();

    // Emit '+' then append digits up to the E.164 15-digit limit.
    output_buf[0] = '+';
    var out: usize = 1;
    var started = false;
    var trailing = false;
    var in_parens = false;
    var parens_has_digit = false;

    var i: usize = 0;
    while (i < input_size) : (i += 1) {
        const c = input_buf[i];
        const ws = isTrimWhitespace(c);
        if (!started) {
            if (ws) continue;
            started = true;
            if (c == '+') continue;
        }
        if (trailing) {
            if (ws) continue;
            return reject(i);
        }

        if (isDigit(c)) {
            if (out >= OUTPUT_CAP) return reject(i);
            output_buf[out] = c;
            out += 1;
            parens_has_digit = true;
            continue;
        }
        if (c == ' ' or c == '-' or c == '.') continue;
        if (c == '(') {
            if (in_parens) return reject(i);
            in_parens = true;
            parens_has_digit = false;
            continue;
        }
        if (c == ')') {
            if (!in_parens or !parens_has_digit) return reject(i);
            in_parens = false;
            continue;
        }
        if (ws) {
            if (in_parens) return reject(i);
            trailing = true;
            continue;
        }
        return reject(i);
    }

    if (in_parens or out == 1) return reject(input_size);

    return .{
        .output_size_or_failure = @intCast(out),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

export fn render(input_size_in: u32) RenderResult {
    return renderImpl(input_size_in);
}

const std = @import("std");

fn runCase(input: []const u8) RenderResult {
    @memcpy(input_buf[0..input.len], input);
    return renderImpl(@intCast(input.len));
}

fn expectValid(input: []const u8, expected: []const u8) !void {
    const res = runCase(input);
    try std.testing.expectEqual(@as(u1, 0), res.failed);
    try std.testing.expectEqualStrings(expected, output_buf[0..res.output_size_or_failure]);
}

fn expectRejected(input: []const u8, expected_offset: u32) !void {
    const res = runCase(input);
    try std.testing.expectEqual(@as(u1, 1), res.failed);
    try std.testing.expectEqual(@as(u31, 0), res.output_ptr);
    try std.testing.expectEqual(expected_offset, res.output_size_or_failure);
}

test "valid phone numbers normalize to E.164-style form" {
    try expectValid("+1 (415) 555-2671", "+14155552671");
    try expectValid("  1212-555-0100  \n", "+12125550100");
    try expectValid("5552671", "+5552671");
    try expectValid("0044 20 7946 0958", "+00442079460958");
    try expectValid("1-2-3", "+123");
    try expectValid("(415) 555.2671", "+4155552671");
    try expectValid("+123456789012345", "+123456789012345");
}

test "maximum input size with 15 digits succeeds" {
    @memset(input_buf[0..], ' ');
    @memcpy(input_buf[INPUT_CAP - 16 ..], "+123456789012345");
    const res = renderImpl(INPUT_CAP);
    try std.testing.expectEqual(@as(u1, 0), res.failed);
    try std.testing.expectEqualStrings("+123456789012345", output_buf[0..res.output_size_or_failure]);
}

test "bad inputs are rejected with failure offset and instance recovers" {
    try expectRejected("", 0);
    try expectRejected("   ", 3);
    try expectRejected("+", 1);
    try expectRejected("abc", 0);
    try expectRejected("  abc", 2);
    try expectRejected("123abc", 3);
    try expectRejected("++123", 1);
    try expectRejected("1+23", 1);
    try expectRejected("1234567890123456", 15);
    try expectRejected("+1234567890123456", 16);
    try expectRejected("(415 555-2671", 13);
    try expectRejected("415) 555-2671", 3);
    try expectRejected("() 555-2671", 1);
    try expectRejected("((415)) 555-2671", 1);
    try expectRejected("123\t456", 4);
    try expectRejected("123\n456", 4);
    try expectRejected("(415\n) 555", 4);

    // Instance stays usable after rejection.
    try expectValid("+1 (415) 555-2671", "+14155552671");
}

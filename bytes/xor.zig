//! XOR of two byte strings, sent as `multipart/related` with two
//! `application/octet-stream` parts: the root part `A`, then a second part `B`.
//! The output is `A[i] ^ B[i]` for every byte of `A`, where `B` is
//! zero-padded or truncated to the length of `A`. The output is always as long
//! as the root part.
//!
//! The main use is a compact memory snapshot for memory-resumable components.
//! With the current memory as the root and the fresh instance's memory as `B`,
//! unchanged bytes become zero, and grown pages are kept as they are, so the
//! result compresses well with `bytes/gzip-compress.wasm`. XOR undoes itself:
//! sending the decompressed diff as the root and the same `B` gives back the
//! snapshot at its original length.
//!
//! The XOR is done in place: the output is the root part's bytes inside the
//! input buffer. A malformed body returns a rejection whose detail is the
//! input byte offset where reading stopped.

const std = @import("std");

const INPUT_CAP: usize = 64 * 1024 * 1024;
const FAILURE_MODES: u32 = 1;

const RELATED_PREFIX = "multipart/related;type=\"application/octet-stream\";boundary=";
const DEFAULT_BOUNDARY = "uuid-00000000-0000-0000-0000-000000000000";
const ROOT_TYPE = "application/octet-stream";
const OUTPUT_CONTENT_TYPE = "application/octet-stream";

// The boundary UUID is writable through the exported pointer: hosts may
// replace it before `render`.
var input_content_type = (RELATED_PREFIX ++ DEFAULT_BOUNDARY).*;
var input_buf: [INPUT_CAP]u8 = undefined;

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(&input_content_type));
}

export fn input_content_type_size() u32 {
    return input_content_type.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

export fn render(input_size: u32) RenderResult {
    if (input_size > INPUT_CAP) @trap();
    return switch (xorParts(input_buf[0..input_size])) {
        .ok => |out| .{
            .output_size_or_failure = @intCast(out.len),
            .output_ptr = @intCast(@intFromPtr(out.ptr)),
            .failed = 0,
        },
        .failed => |offset| .{
            .output_size_or_failure = @intCast(offset),
            .output_ptr = 0,
            .failed = 1,
        },
    };
}

const Outcome = union(enum) {
    ok: []u8,
    failed: usize,
};

fn readBoundary(out: *[DEFAULT_BOUNDARY.len]u8) ?[]const u8 {
    // Volatile loads: the host may edit this metadata after instantiation.
    const slot = input_content_type[RELATED_PREFIX.len..];
    for (slot, 0..) |*byte, i| out[i] = @as(*volatile u8, @ptrCast(byte)).*;
    if (!std.mem.startsWith(u8, out, "uuid-")) return null;
    for (out[5..], 0..) |byte, i| {
        if (i == 8 or i == 13 or i == 18 or i == 23) {
            if (byte != '-') return null;
        } else if (!((byte >= '0' and byte <= '9') or (byte >= 'a' and byte <= 'f'))) return null;
    }
    return out;
}

/// Checks one part's header block (without its final blank line). Every part
/// needs exactly one `Content-Type`; the root's must be
/// `application/octet-stream`, optionally with parameters. Any
/// `Content-Transfer-Encoding` is rejected, since parts are raw bytes.
fn headersValid(headers: []const u8, is_root: bool) bool {
    var content_types: usize = 0;
    var lines = std.mem.splitSequence(u8, headers, "\r\n");
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return false;
        const name = std.mem.trim(u8, line[0..colon], " \t");
        if (std.ascii.eqlIgnoreCase(name, "content-transfer-encoding")) return false;
        if (!std.ascii.eqlIgnoreCase(name, "content-type")) continue;
        content_types += 1;
        const value = line[colon + 1 ..];
        const media = std.mem.trim(u8, value[0 .. std.mem.indexOfScalar(u8, value, ';') orelse value.len], " \t");
        if (is_root) {
            if (!std.ascii.eqlIgnoreCase(media, ROOT_TYPE)) return false;
        } else {
            const slash = std.mem.indexOfScalar(u8, media, '/') orelse return false;
            if (slash == 0 or slash + 1 == media.len) return false;
        }
    }
    return content_types == 1;
}

fn xorParts(input: []u8) Outcome {
    var boundary_buf: [DEFAULT_BOUNDARY.len]u8 = undefined;
    const boundary = readBoundary(&boundary_buf) orelse return .{ .failed = 0 };
    var opening: [2 + DEFAULT_BOUNDARY.len + 2]u8 = undefined;
    opening[0..2].* = "--".*;
    @memcpy(opening[2..][0..boundary.len], boundary);
    opening[opening.len - 2 ..][0..2].* = "\r\n".*;
    var marker: [4 + DEFAULT_BOUNDARY.len]u8 = undefined;
    marker[0..4].* = "\r\n--".*;
    @memcpy(marker[4..], boundary);
    if (!std.mem.startsWith(u8, input, &opening)) return .{ .failed = 0 };

    var bodies: [2][]u8 = undefined;
    var count: usize = 0;
    var cursor: usize = opening.len;
    while (true) {
        if (count == bodies.len) return .{ .failed = cursor };
        const header_end = std.mem.indexOfPos(u8, input, cursor, "\r\n\r\n") orelse return .{ .failed = cursor };
        if (!headersValid(input[cursor..header_end], count == 0)) return .{ .failed = cursor };
        const body_start = header_end + 4;
        // A delimiter line is the marker followed by CRLF or, for the last
        // one, by "--".
        var search = body_start;
        const body_end = while (std.mem.indexOfPos(u8, input, search, &marker)) |at| {
            const after = at + marker.len;
            if (after + 2 <= input.len and (std.mem.eql(u8, input[after..][0..2], "\r\n") or
                std.mem.eql(u8, input[after..][0..2], "--"))) break at;
            search = at + 1;
        } else return .{ .failed = body_start };
        bodies[count] = input[body_start..body_end];
        count += 1;
        cursor = body_end + marker.len;
        const closing = std.mem.eql(u8, input[cursor..][0..2], "--");
        cursor += 2;
        if (!closing) continue;
        // Only an optional CRLF may follow the closing delimiter.
        const rest = input[cursor..];
        if (!(rest.len == 0 or std.mem.eql(u8, rest, "\r\n"))) return .{ .failed = cursor };
        break;
    }
    if (count != bodies.len) return .{ .failed = input.len };

    const a = bodies[0];
    const b = bodies[1];
    xorInto(a, b[0..@min(a.len, b.len)]);
    return .{ .ok = a };
}

/// `dst[i] ^= src[i]` for every byte of `src`; `src` may be shorter. The rest
/// of `dst` is XORed with zero, so it stays as it is.
fn xorInto(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i + 8 <= src.len) : (i += 8) {
        const x = std.mem.readInt(u64, dst[i..][0..8], .little) ^ std.mem.readInt(u64, src[i..][0..8], .little);
        std.mem.writeInt(u64, dst[i..][0..8], x, .little);
    }
    while (i < src.len) : (i += 1) dst[i] ^= src[i];
}

// ---------------------------------------------------------------------------
// Tests

const testing = std.testing;

fn setBoundary(uuid: []const u8) void {
    @memcpy(input_content_type[RELATED_PREFIX.len + 5 ..], uuid);
}

/// Writes a body in the form the qip CLI produces and returns its length.
fn writeBody(parts: []const [2][]const u8, closing_crlf: bool) usize {
    const boundary = input_content_type[RELATED_PREFIX.len..];
    var n: usize = 0;
    for (parts) |part| {
        for ([_][]const u8{ "--", boundary, "\r\n", part[0], "\r\n\r\n", part[1], "\r\n" }) |piece| {
            @memcpy(input_buf[n..][0..piece.len], piece);
            n += piece.len;
        }
    }
    for ([_][]const u8{ "--", boundary, "--", if (closing_crlf) "\r\n" else "" }) |piece| {
        @memcpy(input_buf[n..][0..piece.len], piece);
        n += piece.len;
    }
    return n;
}

const OCTETS = "Content-Type: application/octet-stream";

// Native test pointers do not fit the result's 31-bit pointer, so tests call
// the parser directly.
fn renderTest(n: usize) Outcome {
    return xorParts(input_buf[0..n]);
}

fn failed(n: usize) bool {
    return renderTest(n) == .failed;
}

fn run(parts: []const [2][]const u8) ?[]const u8 {
    return switch (renderTest(writeBody(parts, true))) {
        .ok => |out| out,
        .failed => null,
    };
}

fn expectRejected(parts: []const [2][]const u8) !void {
    try testing.expect(run(parts) == null);
}

test "XORs equal-length parts" {
    const out = run(&.{ .{ OCTETS, "\x0f\xf0\xaa\x55hello world!" }, .{ OCTETS, "\xff\xff\xaa\x00hello world!" } }).?;
    try testing.expectEqualSlices(u8, "\xf0\x0f\x00\x55" ++ "\x00" ** 12, out);
}

test "output keeps the root length: pads or truncates the second part" {
    const longer_root = run(&.{ .{ OCTETS, "\x01\x02\x03\x04" }, .{ OCTETS, "\x01\x02" } }).?;
    try testing.expectEqualSlices(u8, "\x00\x00\x03\x04", longer_root);
    const shorter_root = run(&.{ .{ OCTETS, "\x01\x02" }, .{ OCTETS, "\x01\x03\x09\x09" } }).?;
    try testing.expectEqualSlices(u8, "\x00\x01", shorter_root);
    const empty_root = run(&.{ .{ OCTETS, "" }, .{ OCTETS, "abc" } }).?;
    try testing.expectEqual(@as(usize, 0), empty_root.len);
    const empty_second = run(&.{ .{ OCTETS, "abc" }, .{ OCTETS, "" } }).?;
    try testing.expectEqualStrings("abc", empty_second);
}

test "applying the diff to the baseline gives back the snapshot" {
    var baseline: [1000]u8 = undefined;
    var snapshot: [1500]u8 = undefined;
    for (&baseline, 0..) |*b, i| b.* = @truncate(i * 31 + 7);
    @memcpy(snapshot[0..baseline.len], &baseline);
    for (snapshot[baseline.len..], 0..) |*b, i| b.* = @truncate(i * 13 + 1);
    snapshot[3] ^= 0x40;
    snapshot[777] = 0;
    var diff: [1500]u8 = undefined;
    @memcpy(&diff, run(&.{ .{ OCTETS, &snapshot }, .{ OCTETS, &baseline } }).?);
    // Unchanged bytes become zero; grown bytes are kept as they are.
    for (diff[0..baseline.len], 0..) |d, i| {
        if (i != 3 and i != 777) try testing.expectEqual(@as(u8, 0), d);
    }
    try testing.expectEqualSlices(u8, snapshot[baseline.len..], diff[baseline.len..]);
    const restored = run(&.{ .{ OCTETS, &diff }, .{ OCTETS, &baseline } }).?;
    try testing.expectEqualSlices(u8, &snapshot, restored);
}

test "reads a replaced boundary on every call" {
    setBoundary("12345678-90ab-cdef-1234-567890abcdef");
    defer setBoundary("00000000-0000-0000-0000-000000000000");
    const out = run(&.{ .{ OCTETS, "\x01" }, .{ OCTETS, "\x03" } }).?;
    try testing.expectEqualSlices(u8, "\x02", out);
    // A body framed with the old boundary no longer parses.
    const n = writeBody(&.{ .{ OCTETS, "\x01" }, .{ OCTETS, "\x03" } }, true);
    setBoundary("ffffffff-90ab-cdef-1234-567890abcdef");
    try testing.expect(failed(n));
    setBoundary("FFFFFFFF-90ab-cdef-1234-567890abcdef");
    try testing.expect(failed(n));
}

test "accepts parameters, other headers, any second type and no closing CRLF" {
    const out = run(&.{
        .{ "content-type: Application/Octet-Stream; name=snapshot\r\nContent-ID: <a>", "\x05" },
        .{ "Content-Type: application/x-wasm-memory", "\x01" },
    }).?;
    try testing.expectEqualSlices(u8, "\x04", out);
    const n = writeBody(&.{ .{ OCTETS, "\x05" }, .{ OCTETS, "\x04" } }, false);
    try testing.expectEqualSlices(u8, "\x01", renderTest(n).ok);
}

test "a delimiter-like line inside a body is only a delimiter when followed by CRLF or --" {
    const body = "x\r\n--uuid-00000000-0000-0000-0000-000000000000zz";
    const out = run(&.{ .{ OCTETS, body }, .{ OCTETS, "" } }).?;
    try testing.expectEqualStrings(body, out);
}

test "rejects other part counts, types and framing" {
    try expectRejected(&.{.{ OCTETS, "a" }});
    try expectRejected(&.{ .{ OCTETS, "a" }, .{ OCTETS, "b" }, .{ OCTETS, "c" } });
    try expectRejected(&.{ .{ "Content-Type: text/plain", "a" }, .{ OCTETS, "b" } });
    try expectRejected(&.{ .{ OCTETS, "a" }, .{ "Content-Type: nonsense", "b" } });
    try expectRejected(&.{ .{ "Content-ID: <a>", "a" }, .{ OCTETS, "b" } });
    try expectRejected(&.{ .{ OCTETS ++ "\r\n" ++ OCTETS, "a" }, .{ OCTETS, "b" } });
    try expectRejected(&.{ .{ OCTETS ++ "\r\nContent-Transfer-Encoding: base64", "YQ==" }, .{ OCTETS, "b" } });
    try expectRejected(&.{ .{ OCTETS, "a" }, .{ "no colon", "b" } });

    // Missing opening delimiter, missing closing delimiter, and an epilogue.
    try testing.expectEqual(@as(usize, 0), renderTest(0).failed);
    var n = writeBody(&.{ .{ OCTETS, "a" }, .{ OCTETS, "b" } }, true);
    try testing.expect(failed(n - 6));
    @memcpy(input_buf[n..][0..4], "tail");
    n += 4;
    try testing.expectEqual(n - 6, renderTest(n).failed);
}

test "rejection keeps the instance usable" {
    try expectRejected(&.{.{ OCTETS, "a" }});
    const out = run(&.{ .{ OCTETS, "\x07" }, .{ OCTETS, "\x01" } }).?;
    try testing.expectEqualSlices(u8, "\x06", out);
}

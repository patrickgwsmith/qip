//! Adds the qip.dev Content-Security-Policy header to every HTTP response in a
//! WARC archive that does not already carry one.
//!
//! render.yaml copies this header for Render through
//! application/warc/warc-to-render-yaml.wasm; run `make render-yaml` after
//! changing POLICY.

const std = @import("std");
const warc = @import("lib/warc.zig");

const CAP: usize = 256 * 1024 * 1024;
const CONTENT_TYPE = "application/warc";

pub const POLICY =
    "default-src 'self'; " ++
    "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://cdn.usefathom.com; " ++
    "style-src 'self' 'unsafe-inline'; " ++
    "img-src 'self' data: blob: https://cdn.usefathom.com; " ++
    "media-src 'self' blob:; " ++
    "connect-src 'self' data: blob: https://cdn.usefathom.com https://cloudflare-dns.com https://dns.google; " ++
    "worker-src 'self' blob:; " ++
    "frame-src 'self' blob:; " ++
    "object-src 'none'; " ++
    "base-uri 'self'";

const HEADER_LINE = "Content-Security-Policy: " ++ POLICY ++ "\r\n";

var input_buf: [CAP]u8 = undefined;
var output_buf: [CAP]u8 = undefined;

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_bytes_cap() u32 {
    return CAP;
}

export fn output_bytes_cap() u32 {
    return CAP;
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

const Writer = struct {
    index: usize = 0,
    overflow: bool = false,

    pub fn writeSlice(self: *Writer, bytes: []const u8) void {
        if (self.overflow or bytes.len > output_buf.len - self.index) {
            self.overflow = true;
            return;
        }
        @memcpy(output_buf[self.index..][0..bytes.len], bytes);
        self.index += bytes.len;
    }

    pub fn writeUnsigned(self: *Writer, value: usize) void {
        var buf: [20]u8 = undefined;
        var n = value;
        var i: usize = buf.len;
        // Twenty decimal digits cover every 64-bit unsigned integer.
        var steps: usize = buf.len;
        while (steps > 0) : (steps -= 1) {
            i -= 1;
            buf[i] = @intCast('0' + (n % 10));
            n /= 10;
            if (n == 0) break;
        }
        self.writeSlice(buf[i..]);
    }
};

fn parseUnsigned10(text: []const u8) ?usize {
    if (text.len == 0) return null;
    var value: usize = 0;
    for (text) |c| {
        if (c < '0' or c > '9') return null;
        value = std.math.mul(usize, value, 10) catch return null;
        value = std.math.add(usize, value, c - '0') catch return null;
    }
    return value;
}

fn headerValue(headers: []const u8, name: []const u8) ?[]const u8 {
    var line_start: usize = 0;
    for (0..headers.len) |_| {
        if (line_start >= headers.len) break;
        const line_end = warc.indexOfPos(headers, line_start, "\r\n") orelse return null;
        const line = headers[line_start..line_end];
        line_start = line_end + 2;
        if (line.len == 0) break;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        if (warc.eqlIgnoreCase(warc.trimASCIIWhitespace(line[0..colon]), name)) {
            return warc.trimASCIIWhitespace(line[colon + 1 ..]);
        }
    }
    return null;
}

// Rewrites the WARC record header for an updated block length. Inserting an
// HTTP header changes the WARC block (invalidating WARC-Block-Digest), while
// leaving the HTTP body unchanged (so WARC-Payload-Digest stays valid).
noinline fn writeRecordHeader(out: *Writer, header_block: []const u8, payload_len: usize) bool {
    const version_end = warc.indexOfPos(header_block, 0, "\r\n") orelse return false;
    const version = header_block[0..version_end];
    if (!std.mem.eql(u8, version, "WARC/1.0") and !std.mem.eql(u8, version, "WARC/1.1")) return false;
    out.writeSlice("WARC/1.1\r\n");

    var have_type = false;
    var have_date = false;
    var have_id = false;
    var skip_continuation = false;
    var line_start: usize = version_end + 2;
    for (0..header_block.len) |_| {
        if (line_start >= header_block.len) break;
        const line_end = warc.indexOfPos(header_block, line_start, "\r\n") orelse header_block.len;
        const line = header_block[line_start..line_end];
        line_start = if (line_end + 2 <= header_block.len) line_end + 2 else header_block.len;
        if (line.len == 0) break;
        if (line[0] == ' ' or line[0] == '\t') {
            if (!skip_continuation) {
                out.writeSlice(line);
                out.writeSlice("\r\n");
            }
            continue;
        }
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return false;
        const name = warc.trimASCIIWhitespace(line[0..colon]);
        skip_continuation = warc.eqlIgnoreCase(name, "Content-Length") or
            warc.eqlIgnoreCase(name, "WARC-Block-Digest");
        if (skip_continuation) continue;
        have_type = have_type or warc.eqlIgnoreCase(name, "WARC-Type");
        have_date = have_date or warc.eqlIgnoreCase(name, "WARC-Date");
        have_id = have_id or warc.eqlIgnoreCase(name, "WARC-Record-ID");
        out.writeSlice(line);
        out.writeSlice("\r\n");
    }
    if (!have_type or !have_date or !have_id) return false;
    out.writeSlice("Content-Length: ");
    out.writeUnsigned(payload_len);
    out.writeSlice("\r\n\r\n");
    return true;
}

noinline fn transformArchive(input: []const u8) ?usize {
    var writer = Writer{};
    var cursor: usize = 0;
    for (0..input.len) |_| {
        if (cursor >= input.len) break;
        const header_marker = warc.indexOfPos(input, cursor, "\r\n\r\n") orelse return null;
        const header_end = header_marker + 4;
        const headers = input[cursor..header_end];
        const length_text = headerValue(headers, "Content-Length") orelse return null;
        const payload_length = parseUnsigned10(length_text) orelse return null;
        const payload_end = std.math.add(usize, header_end, payload_length) catch return null;
        if (payload_end > input.len or input.len - payload_end < 4 or
            !std.mem.eql(u8, input[payload_end .. payload_end + 4], "\r\n\r\n")) return null;
        const next = payload_end + 4;

        const kind = headerValue(headers, "WARC-Type") orelse return null;
        if (!warc.eqlIgnoreCase(kind, "response")) {
            writer.writeSlice(input[cursor..next]);
            cursor = next;
            continue;
        }

        const payload = input[header_end..payload_end];
        const http_marker = warc.indexOfPos(payload, 0, "\r\n\r\n") orelse return null;
        const http_headers = payload[0 .. http_marker + 4];
        if (headerValue(http_headers, "Content-Security-Policy") != null) {
            writer.writeSlice(input[cursor..next]);
            cursor = next;
            continue;
        }

        const new_payload_length = std.math.add(usize, payload.len, HEADER_LINE.len) catch return null;
        if (!writeRecordHeader(&writer, headers, new_payload_length)) return null;
        writer.writeSlice(payload[0 .. http_marker + 2]);
        writer.writeSlice(HEADER_LINE);
        writer.writeSlice(payload[http_marker + 2 ..]);
        writer.writeSlice("\r\n\r\n");
        cursor = next;
    }
    if (writer.overflow or cursor != input.len) return null;
    return writer.index;
}

export fn render(input_size: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    if (input_size > CAP) @trap();
    const size = transformArchive(input_buf[0..input_size]) orelse return .{
        .output_size = 0,
        .output_ptr = 0,
        .failed = 1,
    };
    if (size > CAP) @trap();
    return .{
        .output_size = @intCast(size),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

test "adds Content-Security-Policy to responses and keeps non-response records" {
    const html = "<p>hello</p>";
    const http = std.fmt.comptimePrint(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {d}\r\n\r\n{s}",
        .{ html.len, html },
    );
    const response = std.fmt.comptimePrint(
        "WARC/1.1\r\nWARC-Type: response\r\nWARC-Date: 2000-01-01T00:00:00Z\r\nWARC-Record-ID: <urn:uuid:one>\r\nWARC-Block-Digest: sha1:STALE\r\nWARC-Payload-Digest: sha256:kept\r\nContent-Length: {d}\r\n\r\n{s}\r\n\r\n",
        .{ http.len, http },
    );
    const warcinfo_body = "software: test\r\n";
    const warcinfo = std.fmt.comptimePrint(
        "WARC/1.1\r\nWARC-Type: warcinfo\r\nWARC-Date: 2000-01-01T00:00:00Z\r\nWARC-Record-ID: <urn:uuid:info>\r\nContent-Length: {d}\r\n\r\n{s}\r\n\r\n",
        .{ warcinfo_body.len, warcinfo_body },
    );
    const written = transformArchive(warcinfo ++ response) orelse unreachable;
    const result = output_buf[0..written];
    try std.testing.expect(warc.validateArchive(result));
    try std.testing.expect(std.mem.startsWith(u8, result, warcinfo));
    try std.testing.expect(std.mem.indexOf(u8, result, HEADER_LINE) != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "WARC-Block-Digest") == null);
    try std.testing.expect(std.mem.indexOf(u8, result, "WARC-Payload-Digest: sha256:kept\r\n") != null);
    try std.testing.expect(std.mem.endsWith(u8, result, "\r\n\r\n" ++ html ++ "\r\n\r\n"));
}

test "preserves an existing Content-Security-Policy header without duplicating it" {
    const html = "<p>custom</p>";
    const http = std.fmt.comptimePrint(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Security-Policy: default-src 'none'\r\nContent-Length: {d}\r\n\r\n{s}",
        .{ html.len, html },
    );
    const response = std.fmt.comptimePrint(
        "WARC/1.1\r\nWARC-Type: response\r\nWARC-Date: 2000-01-01T00:00:00Z\r\nWARC-Record-ID: <urn:uuid:two>\r\nContent-Length: {d}\r\n\r\n{s}\r\n\r\n",
        .{ http.len, http },
    );
    const written = transformArchive(response) orelse unreachable;
    try std.testing.expectEqualStrings(response, output_buf[0..written]);
}

test "handles a response with no existing HTTP headers" {
    const http = "HTTP/1.1 200 OK\r\n\r\nok";
    const response = std.fmt.comptimePrint(
        "WARC/1.1\r\nWARC-Type: response\r\nWARC-Date: 2000-01-01T00:00:00Z\r\nWARC-Record-ID: <urn:uuid:three>\r\nContent-Length: {d}\r\n\r\n{s}\r\n\r\n",
        .{ http.len, http },
    );
    const written = transformArchive(response) orelse unreachable;
    const result = output_buf[0..written];
    try std.testing.expect(warc.validateArchive(result));
    try std.testing.expect(std.mem.indexOf(u8, result, "HTTP/1.1 200 OK\r\n" ++ HEADER_LINE ++ "\r\nok\r\n\r\n") != null);
}

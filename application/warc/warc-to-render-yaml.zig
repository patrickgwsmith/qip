//! Derives a Render static-site configuration from a WARC archive.
//!
//! Render ignores `_redirects` and only sends custom response headers it has
//! been told about, so both must be listed in the service's Blueprint. This
//! component reads them from the archive instead of copying them by hand:
//!
//! - `headers:` the security headers (such as Content-Security-Policy) found
//!   on 200 responses. A header with the same value on every 200 response
//!   becomes one `/*` rule; otherwise each response gets its own path rule.
//! - `routes:` one `redirect` route per 3xx response with a Location header,
//!   in archive order. Render always answers these with 301.
//!
//! The output is the `headers:` and `routes:` keys of one Render service,
//! indented four spaces so it can be appended to a service entry such as
//! deploy/render-service.yaml. Malformed WARC input traps.

const std = @import("std");

const INPUT_CAP: usize = 128 * 1024 * 1024;
const OUTPUT_CAP: usize = 4 * 1024 * 1024;
const VALUE_CAP: usize = 16 * 1024;
const INPUT_CONTENT_TYPE = "application/warc";
const OUTPUT_CONTENT_TYPE = "application/yaml";

/// Response headers copied into Render's configuration. Headers describing
/// the body (Content-Type, Content-Length, ETag) are left to Render.
const HEADER_NAMES = [_][]const u8{
    "Content-Security-Policy",
    "Content-Security-Policy-Report-Only",
    "Cross-Origin-Embedder-Policy",
    "Cross-Origin-Opener-Policy",
    "Cross-Origin-Resource-Policy",
    "Permissions-Policy",
    "Referrer-Policy",
    "Strict-Transport-Security",
    "X-Content-Type-Options",
    "X-Frame-Options",
};

var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

export fn input_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(&input_buf)));
}

export fn input_bytes_cap() u32 {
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

const Output = struct {
    buf: []u8,
    index: usize = 0,
    overflow: bool = false,

    fn writeByte(self: *Output, b: u8) void {
        if (self.overflow) return;
        if (self.index >= self.buf.len) {
            self.overflow = true;
            return;
        }
        self.buf[self.index] = b;
        self.index += 1;
    }

    fn writeSlice(self: *Output, s: []const u8) void {
        if (self.overflow or s.len == 0) return;
        if (self.buf.len - self.index < s.len) {
            self.overflow = true;
            return;
        }
        @memcpy(self.buf[self.index .. self.index + s.len], s);
        self.index += s.len;
    }

    fn written(self: *const Output) []const u8 {
        return self.buf[0..self.index];
    }
};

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

fn trimASCIIWhitespace(s: []const u8) []const u8 {
    var start: usize = 0;
    var end: usize = s.len;
    while (start < end and isWhitespace(s[start])) : (start += 1) {}
    while (end > start and isWhitespace(s[end - 1])) : (end -= 1) {}
    return s[start..end];
}

fn isWhitespace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

fn findHeaderEnd(buf: []const u8, start: usize) ?usize {
    if (start >= buf.len) return null;
    if (std.mem.indexOfPos(u8, buf, start, "\r\n\r\n")) |pos| return pos + 4;
    if (std.mem.indexOfPos(u8, buf, start, "\n\n")) |pos| return pos + 2;
    return null;
}

fn parseUnsigned10(s: []const u8) ?usize {
    if (s.len == 0 or s.len > 12) return null;
    var value: usize = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        value = value * 10 + @as(usize, c - '0');
    }
    return value;
}

/// Iterates the `Name: value` lines of a header block, skipping its first
/// line (the WARC version or HTTP status line).
const HeaderLines = struct {
    block: []const u8,
    pos: usize,

    fn init(block: []const u8) HeaderLines {
        const first_nl = std.mem.indexOfScalar(u8, block, '\n') orelse block.len;
        return .{ .block = block, .pos = @min(first_nl + 1, block.len) };
    }

    fn next(self: *HeaderLines) ?struct { name: []const u8, value: []const u8 } {
        // Each pass consumes at least one byte, so block.len passes suffice.
        for (0..self.block.len + 1) |_| {
            if (self.pos >= self.block.len) return null;
            const nl = std.mem.indexOfScalarPos(u8, self.block, self.pos, '\n') orelse self.block.len;
            const line = trimASCIIWhitespace(self.block[self.pos..nl]);
            self.pos = @min(nl + 1, self.block.len);
            if (line.len == 0) return null;
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            return .{
                .name = trimASCIIWhitespace(line[0..colon]),
                .value = trimASCIIWhitespace(line[colon + 1 ..]),
            };
        }
        return null;
    }
};

const Record = struct {
    next: usize,
    warc_type: []const u8,
    target_uri: []const u8,
    payload: []const u8,
};

fn parseRecord(input: []const u8, start: usize) ?Record {
    const head_end = findHeaderEnd(input, start) orelse return null;
    var warc_type: []const u8 = "";
    var target_uri: []const u8 = "";
    var content_length: ?usize = null;

    var lines = HeaderLines.init(input[start..head_end]);
    while (lines.next()) |h| {
        if (eqlIgnoreCase(h.name, "WARC-Type")) {
            warc_type = h.value;
        } else if (eqlIgnoreCase(h.name, "WARC-Target-URI")) {
            target_uri = h.value;
        } else if (eqlIgnoreCase(h.name, "Content-Length")) {
            content_length = parseUnsigned10(h.value);
        }
    }

    const len = content_length orelse return null;
    if (len > input.len - head_end) return null;
    var next = head_end + len;
    while (next < input.len and (input[next] == '\r' or input[next] == '\n')) : (next += 1) {}
    return .{
        .next = next,
        .warc_type = warc_type,
        .target_uri = target_uri,
        .payload = input[head_end .. head_end + len],
    };
}

/// Walks the HTTP response records of an archive.
const Responses = struct {
    input: []const u8,
    cursor: usize = 0,

    const Response = struct {
        path: []const u8,
        status: u16,
        headers: []const u8,
    };

    fn next(self: *Responses) ?Response {
        // Each record consumes at least one byte of input.
        for (0..self.input.len + 1) |_| {
            while (self.cursor < self.input.len and (self.input[self.cursor] == '\r' or self.input[self.cursor] == '\n')) : (self.cursor += 1) {}
            if (self.cursor >= self.input.len) return null;
            const rec = parseRecord(self.input, self.cursor) orelse @trap();
            self.cursor = rec.next;

            if (!eqlIgnoreCase(rec.warc_type, "response")) continue;
            if (rec.target_uri.len == 0) continue;
            const head_end = findHeaderEnd(rec.payload, 0) orelse continue;
            const headers = rec.payload[0..head_end];
            const status = parseStatus(headers) orelse continue;
            return .{ .path = pathFromTargetURI(rec.target_uri), .status = status, .headers = headers };
        }
        return null;
    }
};

fn parseStatus(headers: []const u8) ?u16 {
    const first_nl = std.mem.indexOfScalar(u8, headers, '\n') orelse headers.len;
    const line = trimASCIIWhitespace(headers[0..first_nl]);
    if (!std.mem.startsWith(u8, line, "HTTP/")) return null;
    const sp = std.mem.indexOfScalar(u8, line, ' ') orelse return null;
    const rest = trimASCIIWhitespace(line[sp + 1 ..]);
    if (rest.len < 3) return null;
    const code = parseUnsigned10(rest[0..3]) orelse return null;
    return @as(u16, @intCast(code));
}

fn pathFromTargetURI(uri: []const u8) []const u8 {
    var path = uri;
    if (std.mem.indexOf(u8, uri, "://")) |scheme_sep| {
        const slash = std.mem.indexOfScalarPos(u8, uri, scheme_sep + 3, '/') orelse return "/";
        path = uri[slash..];
    }
    var end = path.len;
    if (std.mem.indexOfScalar(u8, path, '?')) |pos| end = @min(end, pos);
    if (std.mem.indexOfScalar(u8, path, '#')) |pos| end = @min(end, pos);
    path = path[0..end];
    if (path.len == 0 or path[0] != '/') return "/";
    return path;
}

/// Returns every value of `name` in an HTTP header block joined with ", ",
/// which HTTP treats as equivalent to repeating the header.
fn headerValue(headers: []const u8, name: []const u8, buf: []u8) ?[]const u8 {
    var out = Output{ .buf = buf };
    var found = false;
    var lines = HeaderLines.init(headers);
    while (lines.next()) |h| {
        if (!eqlIgnoreCase(h.name, name)) continue;
        if (found) out.writeSlice(", ");
        out.writeSlice(h.value);
        found = true;
    }
    if (out.overflow) @trap();
    return if (found) out.written() else null;
}

fn isRedirectStatus(status: u16) bool {
    return status >= 300 and status <= 399;
}

/// Writes s as a YAML double-quoted scalar.
fn writeQuoted(out: *Output, s: []const u8) void {
    const hex = "0123456789ABCDEF";
    out.writeByte('"');
    for (s) |c| {
        switch (c) {
            '"' => out.writeSlice("\\\""),
            '\\' => out.writeSlice("\\\\"),
            0...0x1f, 0x7f => {
                out.writeSlice("\\x");
                out.writeByte(hex[c >> 4]);
                out.writeByte(hex[c & 0xf]);
            },
            else => out.writeByte(c),
        }
    }
    out.writeByte('"');
}

fn writeHeaderRule(out: *Output, path: []const u8, name: []const u8, value: []const u8) void {
    out.writeSlice("      - path: ");
    writeQuoted(out, path);
    out.writeSlice("\n        name: ");
    out.writeSlice(name);
    out.writeSlice("\n        value: ");
    writeQuoted(out, value);
    out.writeByte('\n');
}

/// The value shared by every 200 response, or null if any differs or lacks it.
fn sharedValue(input: []const u8, name: []const u8, first_buf: []u8, buf: []u8) ?[]const u8 {
    var shared: ?[]const u8 = null;
    var any = false;
    var responses = Responses{ .input = input };
    while (responses.next()) |res| {
        if (res.status != 200) continue;
        const value = headerValue(res.headers, name, buf) orelse return null;
        if (shared) |s| {
            if (!std.mem.eql(u8, s, value)) return null;
        } else {
            @memcpy(first_buf[0..value.len], value);
            shared = first_buf[0..value.len];
        }
        any = true;
    }
    return if (any) shared else null;
}

fn writeHeaders(out: *Output, input: []const u8) void {
    var shared_buf: [VALUE_CAP]u8 = undefined;
    var value_buf: [VALUE_CAP]u8 = undefined;
    var wrote_key = false;

    for (HEADER_NAMES) |name| {
        if (sharedValue(input, name, shared_buf[0..], value_buf[0..])) |value| {
            if (!wrote_key) out.writeSlice("    headers:\n");
            wrote_key = true;
            writeHeaderRule(out, "/*", name, value);
            continue;
        }
        var responses = Responses{ .input = input };
        while (responses.next()) |res| {
            if (res.status != 200) continue;
            const value = headerValue(res.headers, name, value_buf[0..]) orelse continue;
            if (!wrote_key) out.writeSlice("    headers:\n");
            wrote_key = true;
            writeHeaderRule(out, res.path, name, value);
        }
    }
}

fn writeRoutes(out: *Output, input: []const u8) void {
    var location_buf: [VALUE_CAP]u8 = undefined;
    var wrote_key = false;
    var responses = Responses{ .input = input };
    while (responses.next()) |res| {
        if (!isRedirectStatus(res.status)) continue;
        const location = headerValue(res.headers, "Location", location_buf[0..]) orelse continue;
        if (location.len == 0) continue;
        if (!wrote_key) out.writeSlice("    routes:\n");
        wrote_key = true;
        out.writeSlice("      - type: redirect\n        source: ");
        writeQuoted(out, res.path);
        out.writeSlice("\n        destination: ");
        writeQuoted(out, location);
        out.writeByte('\n');
    }
}

fn renderImpl(input_size_u32: u32) u32 {
    const input_size: usize = @intCast(input_size_u32);
    if (input_size > INPUT_CAP) @trap();
    const input = input_buf[0..input_size];

    var out = Output{ .buf = output_buf[0..] };
    writeHeaders(&out, input);
    writeRoutes(&out, input);
    if (out.overflow) @trap();
    return @as(u32, @intCast(out.index));
}

export fn render(input_size_u32: u32) packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
} {
    return .{
        .output_size = renderImpl(input_size_u32),
        .output_ptr = @intCast(@intFromPtr(&output_buf)),
        .failed = 0,
    };
}

inline fn testRecord(comptime target: []const u8, comptime http: []const u8) []const u8 {
    return "WARC/1.1\r\n" ++
        "WARC-Type: response\r\n" ++
        "WARC-Target-URI: " ++ target ++ "\r\n" ++
        std.fmt.comptimePrint("Content-Length: {d}\r\n", .{http.len}) ++
        "\r\n" ++ http ++ "\r\n\r\n";
}

fn renderTest(input: []const u8) []const u8 {
    @memcpy(input_buf[0..input.len], input);
    const size = renderImpl(@intCast(input.len));
    return output_buf[0..size];
}

test "shared header becomes one wildcard rule and redirects become routes" {
    const warc = testRecord("https://qip.dev/", "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Security-Policy: default-src 'self'\r\n\r\nhi") ++
        testRecord("https://qip.dev/a.css", "HTTP/1.1 200 OK\r\nContent-Security-Policy: default-src 'self'\r\n\r\nx") ++
        testRecord("https://qip.dev/old", "HTTP/1.1 302 Found\r\nLocation: /new#part\r\n\r\n") ++
        "WARC/1.1\r\nWARC-Type: request\r\nWARC-Target-URI: https://qip.dev/\r\nContent-Length: 0\r\n\r\n\r\n\r\n";
    try std.testing.expectEqualStrings(
        "    headers:\n" ++
            "      - path: \"/*\"\n" ++
            "        name: Content-Security-Policy\n" ++
            "        value: \"default-src 'self'\"\n" ++
            "    routes:\n" ++
            "      - type: redirect\n" ++
            "        source: \"/old\"\n" ++
            "        destination: \"/new#part\"\n",
        renderTest(warc),
    );
}

test "differing header values become per-path rules" {
    const warc = testRecord("https://qip.dev/a", "HTTP/1.1 200 OK\r\nReferrer-Policy: no-referrer\r\n\r\n") ++
        testRecord("https://qip.dev/b", "HTTP/1.1 200 OK\r\n\r\n") ++
        testRecord("https://qip.dev/c?x=1", "HTTP/1.1 200 OK\r\nReferrer-Policy: same-origin\r\n\r\n");
    try std.testing.expectEqualStrings(
        "    headers:\n" ++
            "      - path: \"/a\"\n        name: Referrer-Policy\n        value: \"no-referrer\"\n" ++
            "      - path: \"/c\"\n        name: Referrer-Policy\n        value: \"same-origin\"\n",
        renderTest(warc),
    );
}

test "repeated headers are joined and quotes are escaped" {
    const warc = testRecord("https://qip.dev/", "HTTP/1.1 200 OK\r\nContent-Security-Policy: a\r\ncontent-security-policy: b \"q\"\r\n\r\n");
    try std.testing.expectEqualStrings(
        "    headers:\n      - path: \"/*\"\n        name: Content-Security-Policy\n        value: \"a, b \\\"q\\\"\"\n",
        renderTest(warc),
    );
}

test "headers on redirects and unlisted headers are ignored" {
    const warc = testRecord("https://qip.dev/x", "HTTP/1.1 301 Moved\r\nLocation: /y\r\nContent-Security-Policy: a\r\nX-Other: 1\r\n\r\n");
    try std.testing.expectEqualStrings(
        "    routes:\n      - type: redirect\n        source: \"/x\"\n        destination: \"/y\"\n",
        renderTest(warc),
    );
}

test "empty archive renders nothing" {
    try std.testing.expectEqualStrings("", renderTest(""));
}

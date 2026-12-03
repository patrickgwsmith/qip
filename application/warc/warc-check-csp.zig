//! Checks each HTML response in a WARC against its own Content-Security-Policy
//! response header, and passes the archive through unchanged when nothing the
//! markup loads or runs would be blocked.
//!
//! The policy comes from every Content-Security-Policy and
//! Content-Security-Policy-Report-Only header on the response; a load must be
//! allowed by all of them. HTML responses other than redirects must carry at
//! least one, so a recipe step that stamps the header has to run first.
//!
//! What is checked is what the markup itself asks for:
//!   - script src, link rel=stylesheet/icon/manifest/modulepreload/preload,
//!     img src/srcset, picture source srcset, audio/video/track/source src,
//!     video poster, input type=image src, iframe/frame src, object data,
//!     embed src, form action, button formaction and base href;
//!   - inline scripts and styles, style attributes, on* event handler
//!     attributes and javascript: URLs, honoring 'unsafe-inline', nonces,
//!     sha256/sha384/sha512 hashes, 'unsafe-hashes' and 'strict-dynamic'.
//! Loads a script makes at run time (fetch, workers, blob: URLs, analytics
//! beacons) are not visible here. Relative URLs resolve against the record's
//! WARC-Target-URI; <base href> is checked but not used for resolution, and
//! <meta http-equiv> policies are ignored.

const std = @import("std");

const INPUT_CAP: usize = 128 * 1024 * 1024;
const INPUT_CONTENT_TYPE = "application/warc";
const OUTPUT_CONTENT_TYPE = "application/warc";

const MAX_POLICY_HEADERS = 32;

var input_buf: [INPUT_CAP]u8 = undefined;

export fn input_ptr() u32 {
    return @as(u32, @intCast(@intFromPtr(&input_buf)));
}

export fn input_bytes_cap() u32 {
    return @as(u32, @intCast(INPUT_CAP));
}

export fn output_bytes_cap() u32 {
    return @as(u32, @intCast(INPUT_CAP));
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

// A rejection reports the earliest violation in the archive. Its input offset
// is the first byte of the blocked URL or inline attribute value, the first
// byte of a blocked inline script or style's text, or the start of the WARC
// record for a missing policy or a malformed record.
const FailureMode = enum(u32) {
    // The policy does not allow a URL the page loads.
    blocked_url = 0,
    // The policy does not allow an inline script, style, event handler,
    // style attribute or javascript: URL.
    blocked_inline = 1,
    // An HTML response has no Content-Security-Policy header.
    missing_policy = 2,
    // A WARC record has no header terminator or a missing or overlong Content-Length.
    malformed_warc = 3,
};

const FAILURE_MODES: u32 = @typeInfo(FailureMode).@"enum".fields.len;

comptime {
    // Every offset in 0..INPUT_CAP and every mode must fit in the 32-bit detail.
    std.debug.assert(@as(u64, INPUT_CAP + 1) * FAILURE_MODES <= std.math.maxInt(u32) + 1);
}

export fn failure_modes_per_input_offset() u32 {
    return FAILURE_MODES;
}

const Failure = struct {
    input_offset: usize,
    mode: FailureMode,

    fn detail(self: Failure) u32 {
        return @intCast(self.input_offset * FAILURE_MODES + @intFromEnum(self.mode));
    }
};

const Report = struct {
    input: []const u8,
    checked: usize = 0,
    violations: usize = 0,
    first_failure: ?Failure = null,

    // at is a slice of input, so its pointer gives the offset to report. The
    // earliest offset wins, so attributes checked out of order within one tag
    // still report in archive order.
    fn record(self: *Report, at: []const u8, mode: FailureMode) void {
        self.violations += 1;
        const input_start = @intFromPtr(self.input.ptr);
        const at_start = @intFromPtr(at.ptr);
        if (at_start < input_start or at_start > input_start + self.input.len) @trap();
        const offset = at_start - input_start;
        if (self.first_failure) |existing| {
            if (existing.input_offset <= offset) return;
        }
        self.first_failure = .{ .input_offset = offset, .mode = mode };
    }
};

// ---------------------------------------------------------------------------
// Text helpers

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

fn startsWithIgnoreCase(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    return eqlIgnoreCase(s[0..prefix.len], prefix);
}

fn endsWithIgnoreCase(s: []const u8, suffix: []const u8) bool {
    if (s.len < suffix.len) return false;
    return eqlIgnoreCase(s[s.len - suffix.len ..], suffix);
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == '\x0c';
}

fn trimASCIIWhitespace(s: []const u8) []const u8 {
    var start: usize = 0;
    var end: usize = s.len;
    while (start < end and isSpace(s[start])) : (start += 1) {}
    while (end > start and isSpace(s[end - 1])) : (end -= 1) {}
    return s[start..end];
}

fn isTagNameChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-' or c == ':';
}

fn isAttrNameChar(c: u8) bool {
    return !isSpace(c) and c != '/' and c != '>' and c != '=' and c != '"' and c != '\'' and c != '<';
}

fn isSchemeChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '+' or c == '-' or c == '.';
}

fn isAlpha(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z');
}

fn parseUnsigned10(s: []const u8) ?usize {
    if (s.len == 0 or s.len > 12) return null;
    var value: usize = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        value = value * 10 + (c - '0');
    }
    return value;
}

// Space-separated token iterator over HTML whitespace.
const Tokens = struct {
    s: []const u8,
    i: usize = 0,

    fn next(self: *Tokens) ?[]const u8 {
        while (self.i < self.s.len and isSpace(self.s[self.i])) : (self.i += 1) {}
        if (self.i >= self.s.len) return null;
        const start = self.i;
        while (self.i < self.s.len and !isSpace(self.s[self.i])) : (self.i += 1) {}
        return self.s[start..self.i];
    }
};

fn hasToken(list: []const u8, token: []const u8) bool {
    var it = Tokens{ .s = list };
    while (it.next()) |t| {
        if (eqlIgnoreCase(t, token)) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// WARC and HTTP

const WARCRecord = struct {
    next: usize,
    warc_type: []const u8,
    target_uri: []const u8,
    payload: []const u8,
};

const HTTPMeta = struct {
    status: u16,
    content_type: []const u8,
    policies: [MAX_POLICY_HEADERS][]const u8,
    policy_count: usize,
    body: []const u8,
};

fn findHeaderEnd(buf: []const u8, start: usize) ?usize {
    if (start >= buf.len) return null;
    if (std.mem.indexOfPos(u8, buf, start, "\r\n\r\n")) |pos| return pos + 4;
    if (std.mem.indexOfPos(u8, buf, start, "\n\n")) |pos| return pos + 2;
    return null;
}

fn parseStatusCode(line: []const u8) ?u16 {
    var i: usize = 0;
    while (i < line.len and line[i] != ' ') : (i += 1) {}
    if (i >= line.len) return null;
    while (i < line.len and line[i] == ' ') : (i += 1) {}
    const code_start = i;
    while (i < line.len and line[i] >= '0' and line[i] <= '9') : (i += 1) {}
    const code = parseUnsigned10(line[code_start..i]) orelse return null;
    if (code > std.math.maxInt(u16)) return null;
    return @intCast(code);
}

const HeaderLines = struct {
    block: []const u8,
    pos: usize = 0,
    index: usize = 0,

    fn next(self: *HeaderLines) ?[]const u8 {
        if (self.pos >= self.block.len) return null;
        const nl = std.mem.indexOfScalarPos(u8, self.block, self.pos, '\n') orelse self.block.len;
        var line = self.block[self.pos..nl];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        self.pos = if (nl < self.block.len) nl + 1 else self.block.len;
        self.index += 1;
        if (line.len == 0) {
            self.pos = self.block.len;
            return null;
        }
        return line;
    }
};

fn parseWARCRecord(input: []const u8, start: usize) ?WARCRecord {
    const head_end = findHeaderEnd(input, start) orelse return null;
    var warc_type: []const u8 = "";
    var target_uri: []const u8 = "";
    var content_length: ?usize = null;

    var lines = HeaderLines{ .block = input[start..head_end] };
    while (lines.next()) |line| {
        if (lines.index == 1) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const key = trimASCIIWhitespace(line[0..colon]);
        const value = trimASCIIWhitespace(line[colon + 1 ..]);
        if (eqlIgnoreCase(key, "WARC-Type")) {
            warc_type = value;
        } else if (eqlIgnoreCase(key, "WARC-Target-URI")) {
            target_uri = value;
        } else if (eqlIgnoreCase(key, "Content-Length")) {
            content_length = parseUnsigned10(value);
        }
    }

    const payload_len = content_length orelse return null;
    if (payload_len > input.len - head_end) return null;
    const payload = input[head_end .. head_end + payload_len];

    var next = head_end + payload_len;
    while (next < input.len and (input[next] == '\r' or input[next] == '\n')) : (next += 1) {}

    return .{ .next = next, .warc_type = warc_type, .target_uri = target_uri, .payload = payload };
}

fn parseHTTPMeta(payload: []const u8) ?HTTPMeta {
    const head_end = findHeaderEnd(payload, 0) orelse return null;
    var meta = HTTPMeta{
        .status = 0,
        .content_type = "",
        .policies = undefined,
        .policy_count = 0,
        .body = payload[head_end..],
    };
    var have_status = false;

    var lines = HeaderLines{ .block = payload[0..head_end] };
    while (lines.next()) |line| {
        if (lines.index == 1) {
            meta.status = parseStatusCode(line) orelse return null;
            have_status = true;
            continue;
        }
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const key = trimASCIIWhitespace(line[0..colon]);
        const value = trimASCIIWhitespace(line[colon + 1 ..]);
        if (eqlIgnoreCase(key, "Content-Type")) {
            meta.content_type = value;
        } else if (eqlIgnoreCase(key, "Content-Security-Policy") or eqlIgnoreCase(key, "Content-Security-Policy-Report-Only")) {
            if (meta.policy_count == MAX_POLICY_HEADERS) @trap();
            meta.policies[meta.policy_count] = value;
            meta.policy_count += 1;
        }
    }
    if (!have_status) return null;
    return meta;
}

fn isHTMLContentType(content_type_raw: []const u8) bool {
    const content_type = trimASCIIWhitespace(content_type_raw);
    var end = content_type.len;
    if (std.mem.indexOfScalar(u8, content_type, ';')) |idx| end = idx;
    const mime = trimASCIIWhitespace(content_type[0..end]);
    return eqlIgnoreCase(mime, "text/html") or eqlIgnoreCase(mime, "application/xhtml+xml");
}

// ---------------------------------------------------------------------------
// URLs

const URL = struct {
    scheme: []const u8,
    // Empty for schemes without an authority, such as data: and blob:.
    host: []const u8,
    // Null when the URL gives no port, meaning the scheme's default.
    port: ?u16,
    path: []const u8,
};

fn defaultPort(scheme: []const u8) ?u16 {
    if (eqlIgnoreCase(scheme, "http") or eqlIgnoreCase(scheme, "ws")) return 80;
    if (eqlIgnoreCase(scheme, "https") or eqlIgnoreCase(scheme, "wss")) return 443;
    if (eqlIgnoreCase(scheme, "ftp")) return 21;
    return null;
}

fn effectivePort(url: URL) ?u16 {
    return url.port orelse defaultPort(url.scheme);
}

fn portsEqual(a: ?u16, b: ?u16) bool {
    if (a == null or b == null) return a == null and b == null;
    return a.? == b.?;
}

fn isNetworkScheme(scheme: []const u8) bool {
    return defaultPort(scheme) != null;
}

fn schemeSeparatorIndex(raw: []const u8) ?usize {
    if (raw.len == 0 or !isAlpha(raw[0])) return null;
    var i: usize = 1;
    while (i < raw.len) : (i += 1) {
        const c = raw[i];
        if (c == ':') return i;
        if (!isSchemeChar(c)) return null;
    }
    return null;
}

fn cutQueryAndFragment(raw: []const u8) []const u8 {
    var end = raw.len;
    if (std.mem.indexOfScalar(u8, raw, '?')) |idx| end = @min(end, idx);
    if (std.mem.indexOfScalar(u8, raw, '#')) |idx| end = @min(end, idx);
    return raw[0..end];
}

// Parses "host[:port][/path]" after the "//" of a URL.
fn parseAuthority(scheme: []const u8, rest: []const u8) ?URL {
    var auth_end = rest.len;
    if (std.mem.indexOfAny(u8, rest, "/?#\\")) |idx| auth_end = idx;
    var authority = rest[0..auth_end];
    if (std.mem.lastIndexOfScalar(u8, authority, '@')) |at| authority = authority[at + 1 ..];

    var host = authority;
    var port: ?u16 = null;
    const port_search_start = if (std.mem.indexOfScalar(u8, authority, ']')) |close| close else 0;
    if (std.mem.indexOfScalarPos(u8, authority, port_search_start, ':')) |colon| {
        host = authority[0..colon];
        const port_text = authority[colon + 1 ..];
        if (port_text.len != 0) {
            const value = parseUnsigned10(port_text) orelse return null;
            if (value > std.math.maxInt(u16)) return null;
            // An explicit default port is the same as none.
            if (defaultPort(scheme) == null or defaultPort(scheme).? != value) port = @intCast(value);
        }
    }
    if (host.len == 0) return null;

    var path = cutQueryAndFragment(rest[auth_end..]);
    if (path.len == 0) path = "/";
    return .{ .scheme = scheme, .host = host, .port = port, .path = path };
}

fn parseAbsoluteURL(raw: []const u8) ?URL {
    const sep = schemeSeparatorIndex(raw) orelse return null;
    const scheme = raw[0..sep];
    const rest = raw[sep + 1 ..];
    if (std.mem.startsWith(u8, rest, "//")) return parseAuthority(scheme, rest[2..]);
    if (isNetworkScheme(scheme)) return null;
    return .{ .scheme = scheme, .host = "", .port = null, .path = rest };
}

fn canonicalizePath(path_raw: []const u8, out_buf: []u8) ?[]const u8 {
    if (path_raw.len == 0 or path_raw[0] != '/') return null;
    if (out_buf.len == 0) return null;

    out_buf[0] = '/';
    var out_len: usize = 1;
    var i: usize = 1;
    while (i < path_raw.len) {
        const seg_start = i;
        while (i < path_raw.len and path_raw[i] != '/') : (i += 1) {}
        const seg = path_raw[seg_start..i];
        const trailing = i < path_raw.len;
        if (i < path_raw.len) i += 1;
        if (std.mem.eql(u8, seg, ".")) continue;
        if (std.mem.eql(u8, seg, "..")) {
            if (out_len > 1) {
                out_len -= 1;
                while (out_len > 0 and out_buf[out_len - 1] != '/') : (out_len -= 1) {}
            }
            continue;
        }
        if (out_len + seg.len + 1 > out_buf.len) return null;
        @memcpy(out_buf[out_len .. out_len + seg.len], seg);
        out_len += seg.len;
        if (trailing) {
            out_buf[out_len] = '/';
            out_len += 1;
        }
    }
    return out_buf[0..out_len];
}

fn dirnameForPath(path: []const u8) []const u8 {
    const slash = std.mem.lastIndexOfScalar(u8, path, '/') orelse return "/";
    return path[0 .. slash + 1];
}

const URLBuffers = struct {
    join: [4096]u8 = undefined,
    canonical: [4096]u8 = undefined,
};

// Resolves an attribute value against the page URL. Returns null for values
// that do not name a fetch, such as an empty string or a bare fragment.
fn resolveURL(page: URL, raw_value: []const u8, bufs: *URLBuffers) ?URL {
    const raw = trimASCIIWhitespace(raw_value);
    if (raw.len == 0 or raw[0] == '#') return null;
    if (schemeSeparatorIndex(raw) != null) return parseAbsoluteURL(raw);
    if (std.mem.startsWith(u8, raw, "//")) return parseAuthority(page.scheme, raw[2..]);

    var path = cutQueryAndFragment(raw);
    if (path.len == 0) return page;
    if (path[0] != '/') {
        const base_dir = dirnameForPath(page.path);
        if (base_dir.len + path.len > bufs.join.len) return null;
        @memcpy(bufs.join[0..base_dir.len], base_dir);
        @memcpy(bufs.join[base_dir.len .. base_dir.len + path.len], path);
        path = bufs.join[0 .. base_dir.len + path.len];
    }
    const canonical = canonicalizePath(path, bufs.canonical[0..]) orelse return null;
    return .{ .scheme = page.scheme, .host = page.host, .port = page.port, .path = canonical };
}

fn pageURLFromTargetURI(uri: []const u8) URL {
    if (parseAbsoluteURL(uri)) |url| {
        if (url.host.len != 0) return url;
    }
    // Without an absolute target URI the origin is unknown, so relative loads
    // are treated as same-origin and nothing else is.
    const path = cutQueryAndFragment(uri);
    return .{
        .scheme = "https",
        .host = "",
        .port = null,
        .path = if (path.len != 0 and path[0] == '/') path else "/",
    };
}

// ---------------------------------------------------------------------------
// Policies

const Kind = enum {
    script,
    script_attr,
    style,
    style_attr,
    img,
    media,
    font,
    frame,
    object,
    manifest,
    connect,
    worker,
    form_action,
    base_uri,

    fn directives(self: Kind) []const []const u8 {
        return switch (self) {
            .script => &.{ "script-src-elem", "script-src", "default-src" },
            .script_attr => &.{ "script-src-attr", "script-src", "default-src" },
            .style => &.{ "style-src-elem", "style-src", "default-src" },
            .style_attr => &.{ "style-src-attr", "style-src", "default-src" },
            .img => &.{ "img-src", "default-src" },
            .media => &.{ "media-src", "default-src" },
            .font => &.{ "font-src", "default-src" },
            .frame => &.{ "frame-src", "child-src", "default-src" },
            .object => &.{ "object-src", "default-src" },
            .manifest => &.{ "manifest-src", "default-src" },
            .connect => &.{ "connect-src", "default-src" },
            .worker => &.{ "worker-src", "child-src", "script-src", "default-src" },
            .form_action => &.{"form-action"},
            .base_uri => &.{"base-uri"},
        };
    }

    fn isScript(self: Kind) bool {
        return self == .script or self == .script_attr;
    }
};

// The source list of the first directive in policy named name. Later
// duplicates are ignored, as browsers do.
fn findDirective(policy: []const u8, name: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, policy, ';');
    while (it.next()) |raw| {
        const directive = trimASCIIWhitespace(raw);
        var name_end: usize = 0;
        while (name_end < directive.len and !isSpace(directive[name_end])) : (name_end += 1) {}
        if (name_end != 0 and eqlIgnoreCase(directive[0..name_end], name)) return directive[name_end..];
    }
    return null;
}

fn governingSourceList(policy: []const u8, kind: Kind) ?[]const u8 {
    for (kind.directives()) |name| {
        if (findDirective(policy, name)) |list| return list;
    }
    return null;
}

// Policies are every header value split on commas.
const PolicyIterator = struct {
    headers: []const []const u8,
    header_index: usize = 0,
    parts: ?std.mem.SplitIterator(u8, .scalar) = null,

    fn next(self: *PolicyIterator) ?[]const u8 {
        while (true) {
            if (self.parts) |*parts| {
                if (parts.next()) |policy| return policy;
                self.parts = null;
            }
            if (self.header_index >= self.headers.len) return null;
            self.parts = std.mem.splitScalar(u8, self.headers[self.header_index], ',');
            self.header_index += 1;
        }
    }
};

fn isQuoted(token: []const u8) bool {
    return token.len >= 2 and token[0] == '\'' and token[token.len - 1] == '\'';
}

fn schemeSourceMatches(source_scheme: []const u8, url_scheme: []const u8) bool {
    if (eqlIgnoreCase(source_scheme, url_scheme)) return true;
    if (eqlIgnoreCase(source_scheme, "http")) return eqlIgnoreCase(url_scheme, "https");
    if (eqlIgnoreCase(source_scheme, "ws")) {
        return eqlIgnoreCase(url_scheme, "wss") or eqlIgnoreCase(url_scheme, "http") or eqlIgnoreCase(url_scheme, "https");
    }
    if (eqlIgnoreCase(source_scheme, "wss")) return eqlIgnoreCase(url_scheme, "https");
    return false;
}

fn matchesSelf(url: URL, page: URL) bool {
    if (!eqlIgnoreCase(url.host, page.host)) return false;
    if (eqlIgnoreCase(url.scheme, page.scheme) and portsEqual(effectivePort(url), effectivePort(page))) return true;
    // Secure upgrades of the page's own origin.
    const default_ports = url.port == null and page.port == null;
    if (eqlIgnoreCase(page.scheme, "http")) {
        return default_ports and (eqlIgnoreCase(url.scheme, "https") or eqlIgnoreCase(url.scheme, "wss"));
    }
    if (eqlIgnoreCase(page.scheme, "https")) {
        return eqlIgnoreCase(url.scheme, "wss") and portsEqual(effectivePort(url), effectivePort(page));
    }
    return false;
}

fn hostSourceMatches(source: []const u8, url: URL, page: URL) bool {
    if (url.host.len == 0) return false;
    var rest = source;
    var source_scheme: ?[]const u8 = null;
    if (std.mem.indexOf(u8, rest, "://")) |sep| {
        source_scheme = rest[0..sep];
        rest = rest[sep + 3 ..];
    }
    var host_end = rest.len;
    if (std.mem.indexOfAny(u8, rest, ":/")) |idx| host_end = idx;
    const host = rest[0..host_end];
    rest = rest[host_end..];
    var port_text: ?[]const u8 = null;
    if (rest.len != 0 and rest[0] == ':') {
        const port_end = std.mem.indexOfScalar(u8, rest, '/') orelse rest.len;
        port_text = rest[1..port_end];
        rest = rest[port_end..];
    }
    const path = rest;

    if (source_scheme) |scheme| {
        if (!schemeSourceMatches(scheme, url.scheme)) return false;
    } else if (eqlIgnoreCase(page.scheme, "http")) {
        if (!eqlIgnoreCase(url.scheme, "http") and !eqlIgnoreCase(url.scheme, "https")) return false;
    } else if (!eqlIgnoreCase(url.scheme, page.scheme)) {
        return false;
    }

    if (std.mem.eql(u8, host, "*")) {
        // Any host.
    } else if (std.mem.startsWith(u8, host, "*.")) {
        const suffix = host[1..];
        if (url.host.len <= suffix.len or !endsWithIgnoreCase(url.host, suffix)) return false;
    } else if (!eqlIgnoreCase(host, url.host)) {
        return false;
    }

    const url_port = effectivePort(url);
    if (port_text) |text| {
        if (!std.mem.eql(u8, text, "*")) {
            const value = parseUnsigned10(text) orelse return false;
            const port = url_port orelse return false;
            if (value != port and !(value == 80 and port == 443)) return false;
        }
    } else if (url.port != null) {
        return false;
    }

    if (path.len == 0) return true;
    if (path[path.len - 1] == '/') return std.mem.startsWith(u8, url.path, path);
    return std.mem.eql(u8, url.path, path);
}

fn nonceMatches(list: []const u8, nonce: ?[]const u8) bool {
    const value = nonce orelse return false;
    if (value.len == 0) return false;
    var it = Tokens{ .s = list };
    while (it.next()) |token| {
        if (!isQuoted(token)) continue;
        const inner = token[1 .. token.len - 1];
        if (startsWithIgnoreCase(inner, "nonce-") and std.mem.eql(u8, inner["nonce-".len..], value)) return true;
    }
    return false;
}

fn sourceListAllowsURL(list: []const u8, kind: Kind, url: URL, page: URL, nonce: ?[]const u8) bool {
    if ((kind == .script or kind == .style) and nonceMatches(list, nonce)) return true;
    // With 'strict-dynamic', parser-inserted scripts need a nonce or hash.
    if (kind.isScript() and hasToken(list, "'strict-dynamic'")) return false;

    var it = Tokens{ .s = list };
    while (it.next()) |token| {
        if (isQuoted(token)) {
            if (eqlIgnoreCase(token, "'self'") and matchesSelf(url, page)) return true;
            continue;
        }
        if (std.mem.eql(u8, token, "*")) {
            if (isNetworkScheme(url.scheme) or eqlIgnoreCase(url.scheme, page.scheme)) return true;
            continue;
        }
        if (token[token.len - 1] == ':' and schemeSeparatorIndex(token) == token.len - 1) {
            if (schemeSourceMatches(token[0 .. token.len - 1], url.scheme)) return true;
            continue;
        }
        if (hostSourceMatches(token, url, page)) return true;
    }
    return false;
}

const HashAlgorithm = enum { sha256, sha384, sha512 };

fn base64CharsEqual(expected: u8, given: u8) bool {
    if (expected == given) return true;
    // CSP accepts base64url spellings of hashes.
    return (expected == '+' and given == '-') or (expected == '/' and given == '_');
}

fn hashSourceMatches(algorithm: HashAlgorithm, encoded: []const u8, content: []const u8) bool {
    var digest_buf: [64]u8 = undefined;
    const digest: []const u8 = switch (algorithm) {
        .sha256 => blk: {
            std.crypto.hash.sha2.Sha256.hash(content, digest_buf[0..32], .{});
            break :blk digest_buf[0..32];
        },
        .sha384 => blk: {
            std.crypto.hash.sha2.Sha384.hash(content, digest_buf[0..48], .{});
            break :blk digest_buf[0..48];
        },
        .sha512 => blk: {
            std.crypto.hash.sha2.Sha512.hash(content, digest_buf[0..64], .{});
            break :blk digest_buf[0..64];
        },
    };
    var b64_buf: [88]u8 = undefined;
    const expected = std.base64.standard.Encoder.encode(b64_buf[0..], digest);
    // Padding is optional in the policy.
    var given = encoded;
    var want = expected;
    while (given.len != 0 and given[given.len - 1] == '=') given = given[0 .. given.len - 1];
    while (want.len != 0 and want[want.len - 1] == '=') want = want[0 .. want.len - 1];
    if (given.len != want.len) return false;
    for (want, given) |w, g| {
        if (!base64CharsEqual(w, g)) return false;
    }
    return true;
}

fn hashMatches(list: []const u8, content: []const u8) bool {
    var it = Tokens{ .s = list };
    while (it.next()) |token| {
        if (!isQuoted(token)) continue;
        const inner = token[1 .. token.len - 1];
        inline for (.{ .{ "sha256-", HashAlgorithm.sha256 }, .{ "sha384-", HashAlgorithm.sha384 }, .{ "sha512-", HashAlgorithm.sha512 } }) |entry| {
            if (startsWithIgnoreCase(inner, entry[0]) and hashSourceMatches(entry[1], inner[entry[0].len..], content)) return true;
        }
    }
    return false;
}

// is_element is true for <script> and <style> text, false for attributes and
// javascript: URLs, which cannot carry a nonce and need 'unsafe-hashes' for a
// hash to apply.
fn sourceListAllowsInline(list: []const u8, kind: Kind, nonce: ?[]const u8, content: []const u8, is_element: bool) bool {
    if (is_element and nonceMatches(list, nonce)) return true;
    if ((is_element or hasToken(list, "'unsafe-hashes'")) and hashMatches(list, content)) return true;

    var unsafe_inline = false;
    var it = Tokens{ .s = list };
    while (it.next()) |token| {
        if (!isQuoted(token)) continue;
        const inner = token[1 .. token.len - 1];
        // A nonce or hash makes browsers ignore 'unsafe-inline', and so does
        // 'strict-dynamic' for scripts.
        if (startsWithIgnoreCase(inner, "nonce-") or startsWithIgnoreCase(inner, "sha256-") or
            startsWithIgnoreCase(inner, "sha384-") or startsWithIgnoreCase(inner, "sha512-")) return false;
        if (kind.isScript() and eqlIgnoreCase(inner, "strict-dynamic")) return false;
        if (eqlIgnoreCase(inner, "unsafe-inline")) unsafe_inline = true;
    }
    return unsafe_inline;
}

const Page = struct {
    url: URL,
    policies: []const []const u8,
    report: *Report,
    bufs: URLBuffers = .{},

    fn allowsURL(self: *Page, kind: Kind, url: URL, nonce: ?[]const u8) bool {
        var it = PolicyIterator{ .headers = self.policies };
        while (it.next()) |policy| {
            const list = governingSourceList(policy, kind) orelse continue;
            if (!sourceListAllowsURL(list, kind, url, self.url, nonce)) return false;
        }
        return true;
    }

    fn allowsInline(self: *Page, kind: Kind, nonce: ?[]const u8, content: []const u8, is_element: bool) bool {
        var it = PolicyIterator{ .headers = self.policies };
        while (it.next()) |policy| {
            const list = governingSourceList(policy, kind) orelse continue;
            if (!sourceListAllowsInline(list, kind, nonce, content, is_element)) return false;
        }
        return true;
    }

    fn checkURL(self: *Page, kind: Kind, value: []const u8, nonce: ?[]const u8) void {
        const url = resolveURL(self.url, value, &self.bufs) orelse return;
        self.report.checked += 1;
        if (!self.allowsURL(kind, url, nonce)) self.report.record(value, .blocked_url);
    }

    // Navigations (links, frames, form submissions) are only checked when they
    // run script through a javascript: URL; navigating elsewhere is not a fetch
    // CSP governs, except for frames and forms which callers check separately.
    fn checkJavaScriptURL(self: *Page, value: []const u8) bool {
        const trimmed = trimASCIIWhitespace(value);
        if (!startsWithIgnoreCase(trimmed, "javascript:")) return false;
        self.report.checked += 1;
        if (!self.allowsInline(.script, null, trimmed, false)) self.report.record(value, .blocked_inline);
        return true;
    }

    fn checkInline(self: *Page, kind: Kind, nonce: ?[]const u8, content: []const u8, is_element: bool) void {
        self.report.checked += 1;
        if (!self.allowsInline(kind, nonce, content, is_element)) self.report.record(content, .blocked_inline);
    }

    fn checkSrcSet(self: *Page, kind: Kind, value: []const u8) void {
        var i: usize = 0;
        while (i < value.len) {
            while (i < value.len and (isSpace(value[i]) or value[i] == ',')) : (i += 1) {}
            if (i >= value.len) break;
            const url_start = i;
            while (i < value.len and !isSpace(value[i])) : (i += 1) {}
            var url = value[url_start..i];
            // A comma ending the URL separates candidates with no descriptor.
            const ends_candidate = url.len != 0 and url[url.len - 1] == ',';
            if (ends_candidate) url = url[0 .. url.len - 1];
            self.checkURL(kind, url, null);
            if (!ends_candidate) {
                while (i < value.len and value[i] != ',') : (i += 1) {}
            }
        }
    }
};

// ---------------------------------------------------------------------------
// HTML

const Attrs = struct {
    src: ?[]const u8 = null,
    srcset: ?[]const u8 = null,
    href: ?[]const u8 = null,
    rel: ?[]const u8 = null,
    as: ?[]const u8 = null,
    type: ?[]const u8 = null,
    nonce: ?[]const u8 = null,
    poster: ?[]const u8 = null,
    data: ?[]const u8 = null,
    action: ?[]const u8 = null,
    formaction: ?[]const u8 = null,
};

fn setFirst(slot: *?[]const u8, value: []const u8) void {
    // Browsers keep the first of duplicate attributes.
    if (slot.* == null) slot.* = value;
}

fn collectAttr(attrs: *Attrs, name: []const u8, value: []const u8) void {
    inline for (@typeInfo(Attrs).@"struct".fields) |field| {
        if (eqlIgnoreCase(name, field.name)) {
            setFirst(&@field(attrs, field.name), value);
            return;
        }
    }
}

fn isEventHandlerName(name: []const u8) bool {
    if (name.len < 3 or !startsWithIgnoreCase(name, "on")) return false;
    for (name[2..]) |c| {
        if (!isAlpha(c)) return false;
    }
    return true;
}

fn isJavaScriptType(type_attr: ?[]const u8) bool {
    const raw = type_attr orelse return true;
    const value = trimASCIIWhitespace(raw);
    if (value.len == 0) return true;
    const executable = [_][]const u8{
        "module",                 "importmap",         "speculationrules",
        "text/javascript",        "application/javascript", "text/ecmascript",
        "application/ecmascript", "application/x-javascript", "text/jscript",
        "text/x-javascript",      "application/x-ecmascript", "text/x-ecmascript",
    };
    for (executable) |t| {
        if (eqlIgnoreCase(value, t)) return true;
    }
    return false;
}

fn preloadKind(as_value: []const u8) ?Kind {
    const as = trimASCIIWhitespace(as_value);
    if (eqlIgnoreCase(as, "script")) return .script;
    if (eqlIgnoreCase(as, "style")) return .style;
    if (eqlIgnoreCase(as, "image")) return .img;
    if (eqlIgnoreCase(as, "font")) return .font;
    if (eqlIgnoreCase(as, "audio") or eqlIgnoreCase(as, "video") or eqlIgnoreCase(as, "track")) return .media;
    if (eqlIgnoreCase(as, "fetch") or eqlIgnoreCase(as, "json")) return .connect;
    if (eqlIgnoreCase(as, "worker") or eqlIgnoreCase(as, "sharedworker")) return .worker;
    if (eqlIgnoreCase(as, "document") or eqlIgnoreCase(as, "iframe")) return .frame;
    if (eqlIgnoreCase(as, "manifest")) return .manifest;
    return null;
}

fn checkLink(page: *Page, attrs: Attrs) void {
    const href = attrs.href orelse return;
    const rel = attrs.rel orelse return;
    var it = Tokens{ .s = rel };
    while (it.next()) |token| {
        const kind: ?Kind = if (eqlIgnoreCase(token, "stylesheet"))
            .style
        else if (eqlIgnoreCase(token, "icon") or eqlIgnoreCase(token, "apple-touch-icon") or eqlIgnoreCase(token, "apple-touch-icon-precomposed") or eqlIgnoreCase(token, "mask-icon"))
            .img
        else if (eqlIgnoreCase(token, "manifest"))
            .manifest
        else if (eqlIgnoreCase(token, "modulepreload"))
            .script
        else if (eqlIgnoreCase(token, "preload"))
            preloadKind(attrs.as orelse "")
        else
            null;
        if (kind) |k| {
            page.checkURL(k, href, attrs.nonce);
            return;
        }
    }
}

fn checkTag(page: *Page, tag: []const u8, attrs: Attrs) void {
    if (eqlIgnoreCase(tag, "script")) {
        if (!isJavaScriptType(attrs.type)) return;
        if (attrs.src) |src| page.checkURL(.script, src, attrs.nonce);
    } else if (eqlIgnoreCase(tag, "link")) {
        checkLink(page, attrs);
    } else if (eqlIgnoreCase(tag, "img")) {
        if (attrs.src) |src| page.checkURL(.img, src, null);
        if (attrs.srcset) |srcset| page.checkSrcSet(.img, srcset);
    } else if (eqlIgnoreCase(tag, "input")) {
        const is_image = if (attrs.type) |t| eqlIgnoreCase(trimASCIIWhitespace(t), "image") else false;
        if (is_image) {
            if (attrs.src) |src| page.checkURL(.img, src, null);
        }
        if (attrs.formaction) |action| {
            if (!page.checkJavaScriptURL(action)) page.checkURL(.form_action, action, null);
        }
    } else if (eqlIgnoreCase(tag, "source")) {
        // srcset belongs to <picture>, src to <audio> and <video>.
        if (attrs.srcset) |srcset| page.checkSrcSet(.img, srcset);
        if (attrs.src) |src| page.checkURL(.media, src, null);
    } else if (eqlIgnoreCase(tag, "audio") or eqlIgnoreCase(tag, "video") or eqlIgnoreCase(tag, "track")) {
        if (attrs.src) |src| page.checkURL(.media, src, null);
        if (attrs.poster) |poster| page.checkURL(.img, poster, null);
    } else if (eqlIgnoreCase(tag, "iframe") or eqlIgnoreCase(tag, "frame")) {
        if (attrs.src) |src| {
            if (!page.checkJavaScriptURL(src)) page.checkURL(.frame, src, null);
        }
    } else if (eqlIgnoreCase(tag, "object")) {
        if (attrs.data) |data| page.checkURL(.object, data, null);
    } else if (eqlIgnoreCase(tag, "embed")) {
        if (attrs.src) |src| page.checkURL(.object, src, null);
    } else if (eqlIgnoreCase(tag, "form")) {
        if (attrs.action) |action| {
            if (!page.checkJavaScriptURL(action)) page.checkURL(.form_action, action, null);
        }
    } else if (eqlIgnoreCase(tag, "button")) {
        if (attrs.formaction) |action| {
            if (!page.checkJavaScriptURL(action)) page.checkURL(.form_action, action, null);
        }
    } else if (eqlIgnoreCase(tag, "base")) {
        if (attrs.href) |href| page.checkURL(.base_uri, href, null);
    } else if (eqlIgnoreCase(tag, "a") or eqlIgnoreCase(tag, "area")) {
        if (attrs.href) |href| _ = page.checkJavaScriptURL(href);
    }
}

// Elements whose content the parser treats as text when scripting is on.
fn isRawTextTag(tag: []const u8) bool {
    const raw_text = [_][]const u8{ "script", "style", "textarea", "title", "noscript", "xmp", "iframe", "noembed", "noframes" };
    for (raw_text) |t| {
        if (eqlIgnoreCase(tag, t)) return true;
    }
    return false;
}

fn indexOfCloseTagIgnoreCase(body: []const u8, start: usize, tag_name: []const u8) ?usize {
    var i = start;
    while (std.mem.indexOfPos(u8, body, i, "</")) |pos| {
        const name_start = pos + 2;
        if (name_start + tag_name.len > body.len) return null;
        const after = name_start + tag_name.len;
        if (eqlIgnoreCase(body[name_start..after], tag_name) and (after == body.len or !isTagNameChar(body[after]))) return pos;
        i = pos + 1;
    }
    return null;
}

fn checkHTML(page: *Page, html: []const u8) void {
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, html, i, '<')) |lt| {
        i = lt;
        if (std.mem.startsWith(u8, html[i..], "<!--")) {
            const end = std.mem.indexOfPos(u8, html, i + 4, "-->") orelse return;
            i = end + 3;
            continue;
        }

        var j = i + 1;
        if (j >= html.len) return;
        if (html[j] == '/' or html[j] == '!' or html[j] == '?') {
            const end = std.mem.indexOfScalarPos(u8, html, j, '>') orelse return;
            i = end + 1;
            continue;
        }

        const tag_start = j;
        while (j < html.len and isTagNameChar(html[j])) : (j += 1) {}
        if (j == tag_start) {
            i += 1;
            continue;
        }
        const tag = html[tag_start..j];
        var attrs = Attrs{};
        var is_self_closing = false;

        while (j < html.len) {
            while (j < html.len and isSpace(html[j])) : (j += 1) {}
            if (j >= html.len) break;
            if (html[j] == '>') {
                j += 1;
                break;
            }
            if (html[j] == '/') {
                is_self_closing = true;
                j += 1;
                continue;
            }

            const attr_start = j;
            while (j < html.len and isAttrNameChar(html[j])) : (j += 1) {}
            if (j == attr_start) {
                j += 1;
                continue;
            }
            const attr = html[attr_start..j];
            is_self_closing = false;
            while (j < html.len and isSpace(html[j])) : (j += 1) {}

            var value: []const u8 = html[j..j];
            if (j < html.len and html[j] == '=') {
                j += 1;
                while (j < html.len and isSpace(html[j])) : (j += 1) {}
                if (j < html.len and (html[j] == '"' or html[j] == '\'')) {
                    const quote = html[j];
                    j += 1;
                    const value_start = j;
                    while (j < html.len and html[j] != quote) : (j += 1) {}
                    value = html[value_start..j];
                    if (j < html.len) j += 1;
                } else {
                    const value_start = j;
                    while (j < html.len and !isSpace(html[j]) and html[j] != '>') : (j += 1) {}
                    value = html[value_start..j];
                }
            }

            if (isEventHandlerName(attr)) {
                if (trimASCIIWhitespace(value).len != 0) page.checkInline(.script_attr, null, value, false);
            } else if (eqlIgnoreCase(attr, "style")) {
                if (trimASCIIWhitespace(value).len != 0) page.checkInline(.style_attr, null, value, false);
            } else {
                collectAttr(&attrs, attr, value);
            }
        }

        checkTag(page, tag, attrs);

        i = j;
        if (is_self_closing or !isRawTextTag(tag)) continue;
        const close = indexOfCloseTagIgnoreCase(html, i, tag) orelse html.len;
        const content = html[i..close];
        if (eqlIgnoreCase(tag, "script")) {
            if (attrs.src == null and isJavaScriptType(attrs.type) and content.len != 0) {
                page.checkInline(.script, attrs.nonce, content, true);
            }
        } else if (eqlIgnoreCase(tag, "style")) {
            if (content.len != 0) page.checkInline(.style, attrs.nonce, content, true);
        }
        if (close == html.len) return;
        i = std.mem.indexOfScalarPos(u8, html, close, '>') orelse return;
        i += 1;
    }
}

// ---------------------------------------------------------------------------
// Archive

const ValidationSummary = struct {
    checked: usize,
    violations: usize,
    page_count: usize,
    failure: ?Failure,
};

fn validateArchive(input: []const u8) ValidationSummary {
    var report = Report{ .input = input };
    var page_count: usize = 0;
    var cursor: usize = 0;

    while (cursor < input.len) {
        while (cursor < input.len and (input[cursor] == '\r' or input[cursor] == '\n')) : (cursor += 1) {}
        if (cursor >= input.len) break;

        const record_start = cursor;
        const rec = parseWARCRecord(input, cursor) orelse {
            report.record(input[record_start..], .malformed_warc);
            break;
        };
        cursor = rec.next;
        if (!eqlIgnoreCase(rec.warc_type, "response")) continue;
        const http = parseHTTPMeta(rec.payload) orelse continue;
        if (http.status >= 300 and http.status < 400) continue;
        if (!isHTMLContentType(http.content_type)) continue;

        page_count += 1;
        if (http.policy_count == 0) {
            report.record(input[record_start..], .missing_policy);
            continue;
        }
        var page = Page{
            .url = pageURLFromTargetURI(rec.target_uri),
            .policies = http.policies[0..http.policy_count],
            .report = &report,
        };
        checkHTML(&page, http.body);
    }

    return .{
        .checked = report.checked,
        .violations = report.violations,
        .page_count = page_count,
        .failure = report.first_failure,
    };
}

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

const RenderOutcome = struct {
    output_size_or_failure: u32,
    output_ptr: usize,
    failed: u1,
};

fn renderOutcome(input_size_u32: u32) RenderOutcome {
    const input_size: usize = @intCast(input_size_u32);
    if (input_size > INPUT_CAP) @trap();

    const summary = validateArchive(input_buf[0..input_size]);
    if (summary.failure) |failure| {
        return .{ .output_size_or_failure = failure.detail(), .output_ptr = 0, .failed = 1 };
    }
    return .{ .output_size_or_failure = input_size_u32, .output_ptr = @intFromPtr(&input_buf), .failed = 0 };
}

export fn render(input_size_u32: u32) RenderResult {
    const outcome = renderOutcome(input_size_u32);
    return .{
        .output_size_or_failure = outcome.output_size_or_failure,
        .output_ptr = if (outcome.failed == 1) 0 else @intCast(outcome.output_ptr),
        .failed = outcome.failed,
    };
}

// ---------------------------------------------------------------------------
// Tests

const SITE_POLICY = "default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://cdn.usefathom.com; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https://cdn.usefathom.com; media-src 'self' blob:; worker-src 'self' blob:; frame-src 'self' blob:; object-src 'none'; base-uri 'self'";

fn appendResponse(out: []u8, n: *usize, target_uri: []const u8, policy: ?[]const u8, body: []const u8) !void {
    var http_buf: [8192]u8 = undefined;
    const http = if (policy) |p|
        try std.fmt.bufPrint(http_buf[0..], "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Security-Policy: {s}\r\n\r\n{s}", .{ p, body })
    else
        try std.fmt.bufPrint(http_buf[0..], "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n\r\n{s}", .{body});
    const rec = try std.fmt.bufPrint(
        out[n.*..],
        "WARC/1.1\r\nWARC-Type: response\r\nWARC-Target-URI: {s}\r\nWARC-Date: 2000-01-01T00:00:00Z\r\nContent-Type: application/http; msgtype=response\r\nContent-Length: {d}\r\n\r\n{s}\r\n\r\n",
        .{ target_uri, http.len, http },
    );
    n.* += rec.len;
}

fn expectFailure(archive: []const u8, mode: FailureMode, needle: []const u8) !void {
    const summary = validateArchive(archive);
    const failure = summary.failure orelse return error.ExpectedFailure;
    try std.testing.expectEqual(mode, failure.mode);
    try std.testing.expectEqual(std.mem.indexOf(u8, archive, needle).?, failure.input_offset);
}

test "accepts a page whose loads the site policy allows" {
    var buf: [16384]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/docs/page", SITE_POLICY,
        \\<link rel="stylesheet" href="/style.css"><link rel="icon" href="data:image/svg+xml,x">
        \\<script src="https://cdn.usefathom.com/script.js" data-site="X" defer></script>
        \\<script type="module">import "./a.js";</script><script type="application/json">{"a":1}</script>
        \\<img src="../logo.png" srcset="a.png 1x, //qip.dev/b.png 2x" style="width:1px" onclick="go()">
        \\<audio src="blob:https://qip.dev/1"></audio><a href="https://example.com/">out</a>
        \\<iframe src="/frame"><img src="https://evil.example/x.png"></iframe>
        \\<noscript><img src="https://evil.example/y.png"></noscript><textarea><script src="https://evil.example"></script></textarea>
    );
    const summary = validateArchive(buf[0..n]);
    try std.testing.expectEqual(@as(?Failure, null), summary.failure);
    try std.testing.expectEqual(@as(usize, 1), summary.page_count);
    try std.testing.expectEqual(@as(usize, 11), summary.checked);
}

test "rejects external loads the policy does not allow" {
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", SITE_POLICY, "<img src=\"/ok.png\"><img srcset=\"/a.png 1x, https://cdn.example/b.png 2x\"><script src=\"https://cdn.example/x.js\"></script>");
    try expectFailure(buf[0..n], .blocked_url, "https://cdn.example/b.png");
    try std.testing.expectEqual(@as(usize, 2), validateArchive(buf[0..n]).violations);

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", SITE_POLICY, "<object data=\"/movie.swf\"></object>");
    try expectFailure(buf[0..n], .blocked_url, "/movie.swf");

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", SITE_POLICY, "<video src=\"data:video/mp4,x\"></video>");
    try expectFailure(buf[0..n], .blocked_url, "data:video");
}

test "rejects inline code without 'unsafe-inline'" {
    const policy = "default-src 'self'";
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<p>hi</p><script>alert(1)</script>");
    try expectFailure(buf[0..n], .blocked_inline, "alert(1)");

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<button onclick=\"go()\">x</button>");
    try expectFailure(buf[0..n], .blocked_inline, "go()");

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<p style=\"color:red\">x</p>");
    try expectFailure(buf[0..n], .blocked_inline, "color:red");

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<a href=\" javascript:void(0)\">x</a>");
    try expectFailure(buf[0..n], .blocked_inline, " javascript:");
}

test "nonces and hashes allow inline code and disable 'unsafe-inline'" {
    // sha256 of "alert(1)".
    const policy = "script-src 'unsafe-inline' 'nonce-abc' 'sha256-bhHHL3z2vDgxUt0W3dWQOrprscmda2Y5pLsLg4GF+pI='";
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<script nonce=abc>anything()</script><script>alert(1)</script><script nonce=abc src=\"https://anywhere.example/x.js\"></script>");
    try std.testing.expectEqual(@as(?Failure, null), validateArchive(buf[0..n]).failure);

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<script>alert(2)</script>");
    try expectFailure(buf[0..n], .blocked_inline, "alert(2)");

    // A hash only covers event handlers with 'unsafe-hashes'.
    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<b onclick=\"alert(1)\">x</b>");
    try expectFailure(buf[0..n], .blocked_inline, "alert(1)");
    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", "script-src 'unsafe-hashes' 'sha256-bhHHL3z2vDgxUt0W3dWQOrprscmda2Y5pLsLg4GF+pI'", "<b onclick=\"alert(1)\">x</b>");
    try std.testing.expectEqual(@as(?Failure, null), validateArchive(buf[0..n]).failure);
}

test "'strict-dynamic' requires a nonce on parser-inserted scripts" {
    const policy = "script-src 'self' 'strict-dynamic' 'nonce-n1'";
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", policy, "<script nonce=n1 src=/a.js></script><script src=/b.js></script>");
    try expectFailure(buf[0..n], .blocked_url, "/b.js");
}

test "host sources match scheme, wildcard host, port and path" {
    const page = pageURLFromTargetURI("https://qip.dev/x");
    const cases = [_]struct { source: []const u8, url: []const u8, allowed: bool }{
        .{ .source = "cdn.example", .url = "https://cdn.example/a.js", .allowed = true },
        .{ .source = "cdn.example", .url = "http://cdn.example/a.js", .allowed = false },
        .{ .source = "http://cdn.example", .url = "https://cdn.example/a.js", .allowed = true },
        .{ .source = "*.example", .url = "https://a.b.example/", .allowed = true },
        .{ .source = "*.example", .url = "https://example/", .allowed = false },
        .{ .source = "https://cdn.example:8443", .url = "https://cdn.example:8443/", .allowed = true },
        .{ .source = "https://cdn.example", .url = "https://cdn.example:8443/", .allowed = false },
        .{ .source = "https://cdn.example:*", .url = "https://cdn.example:8443/", .allowed = true },
        .{ .source = "https://cdn.example/lib/", .url = "https://cdn.example/lib/a.js", .allowed = true },
        .{ .source = "https://cdn.example/lib/a.js", .url = "https://cdn.example/lib/b.js", .allowed = false },
        .{ .source = "https:", .url = "https://anything.example/", .allowed = true },
        .{ .source = "*", .url = "https://anything.example/", .allowed = true },
        .{ .source = "*", .url = "data:image/png,x", .allowed = false },
        .{ .source = "'self'", .url = "https://qip.dev:443/a", .allowed = true },
        .{ .source = "'self'", .url = "https://www.qip.dev/a", .allowed = false },
        .{ .source = "'none'", .url = "https://qip.dev/a", .allowed = false },
    };
    for (cases) |case| {
        const url = parseAbsoluteURL(case.url).?;
        try std.testing.expectEqual(case.allowed, sourceListAllowsURL(case.source, .img, url, page, null));
    }
}

test "every policy header must allow a load" {
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", "img-src *, img-src 'self'", "<img src=\"https://cdn.example/a.png\">");
    try expectFailure(buf[0..n], .blocked_url, "https://cdn.example/a.png");

    // Directives with no fallback, and fetch kinds the policy doesn't mention, are unrestricted.
    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", "img-src 'self'", "<script src=\"https://cdn.example/a.js\"></script><form action=\"https://elsewhere.example/\"></form>");
    try std.testing.expectEqual(@as(?Failure, null), validateArchive(buf[0..n]).failure);
}

test "reports missing policies and malformed records at the record start" {
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", SITE_POLICY, "<p>ok</p>");
    const second = n;
    try appendResponse(buf[0..], &n, "https://qip.dev/b", null, "<p>no policy</p>");
    const missing = validateArchive(buf[0..n]).failure.?;
    try std.testing.expectEqual(FailureMode.missing_policy, missing.mode);
    try std.testing.expectEqual(second, missing.input_offset);

    n = second;
    const truncated = "WARC/1.1\r\nWARC-Type: response\r\nContent-Length: 999\r\n\r\nshort";
    @memcpy(buf[n .. n + truncated.len], truncated);
    const malformed = validateArchive(buf[0 .. n + truncated.len]).failure.?;
    try std.testing.expectEqual(FailureMode.malformed_warc, malformed.mode);
    try std.testing.expectEqual(second, malformed.input_offset);
}

test "passes the archive through and recovers after a rejection" {
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", "default-src 'none'", "<img src=/a.png>");
    @memcpy(input_buf[0..n], buf[0..n]);
    const rejected = renderOutcome(@intCast(n));
    try std.testing.expectEqual(@as(u1, 1), rejected.failed);
    const offset: u32 = @intCast(std.mem.indexOf(u8, buf[0..n], "/a.png").?);
    try std.testing.expectEqual(offset * FAILURE_MODES + @intFromEnum(FailureMode.blocked_url), rejected.output_size_or_failure);

    n = 0;
    try appendResponse(buf[0..], &n, "https://qip.dev/", "default-src 'self'", "<img src=/a.png>");
    @memcpy(input_buf[0..n], buf[0..n]);
    const accepted = renderOutcome(@intCast(n));
    try std.testing.expectEqual(@as(u1, 0), accepted.failed);
    try std.testing.expectEqualSlices(u8, buf[0..n], input_buf[0..accepted.output_size_or_failure]);
}

//! The QIP Router as a library for Content components that resolve one
//! request path against a whole site, running every recipe in the bounded Zig
//! Wasm interpreter. `qip-router-get.wasm`, `qip-router-get-body.wasm` and
//! `qip-router-head.wasm` are thin roots over it that differ only in what they
//! output; see `Output`. `qip-router-warc.wasm` builds the whole site as one
//! WARC instead; see `renderWarc`.
//!
//! Input is `multipart/form-data` with two parts:
//! - `site`: the site root, including its `_recipes`, `_components` and
//!   `_elements` directories, as a `multipart/form-data` body with one part per
//!   file, named by its path with a leading `/` (`/docs/index.md`). It must
//!   start with its own `--` boundary line. Names are taken literally and must
//!   not repeat. `tools/site-to-multipart.mjs` writes one from a folder.
//! - `:path`: the request target, such as `/docs/router` or `/docs/?q=1`.
//!
//! Routing follows docs/router-spec.md and the Node router: canonical-path
//! redirects, source and pretty routes, content recipe chains selected by
//! source MIME, raw Markdown source routes, component assets, element modules
//! and their `text/javascript` chain, server-rendered partial blocks
//! (`<?start ...?>...<?end?>`) before the `application/warc` layer, and the
//! `application/warc` layer with the target's Kindred Routes and
//! `WARC-Payload-Digest` upkeep. Every recipe and partial step runs in a fresh
//! interpreter instance, and all executions in one request share the
//! `instruction_budget`.
//!
//! Not supported: routes that only a whole-site WARC build synthesizes, such as
//! `/sitemap.xml`, which return 404; content filters; and Wasm checks. Like the
//! Go router, a site with a `_wasm_checks` directory is rejected rather than
//! served unchecked.
//!
//! Failures reject with `failure_modes_per_input_offset() == 7`. The offset is
//! a byte offset in this component's input:
//! - 0 invalid request: malformed multipart, or a missing or invalid `:path`.
//! - 1 invalid site: malformed multipart, an invalid or repeated part name,
//!   duplicate routes, a bad recipe filename or a `_wasm_checks` directory.
//!   Offset: the part's boundary line.
//! - 2 HTTP error: the response status is 400 or more, only when outputting
//!   the body alone (`Output.body`, `qip-router-get-body.wasm`). Offset: the
//!   `:path` part.
//! - 3 recipe failed: a recipe trapped, rejected its input, has an incompatible
//!   input type, or returned an invalid archive. Offset: the recipe's part in `site`.
//! - 4 budget exhausted. Offset: the part of the recipe that was running.
//! - 5 too large: a response or archive exceeded this component's buffers.
//! - 6 invalid HTML: the target page has an uppercase tag, attribute or `rel`
//!   token, more than 256 Kindred Route references, or an invalid
//!   `<?start ...?>` block. Offset: for a block, its `<?start` (or stray
//!   `<?end?>`) in the page's source file when written there verbatim;
//!   otherwise the `:path` part.

const std = @import("std");
const interpreter = @import("wasm_interpreter");
const request = @import("content_interpreter_request");
const Sha256 = std.crypto.hash.sha2.Sha256;

const MIB: usize = 1024 * 1024;
pub const INPUT_CAP: usize = 128 * MIB;
const BUFFER_CAP: usize = 64 * MIB;
const TARGET_CAP: usize = 32 * MIB;
pub const OUTPUT_CAP: usize = BUFFER_CAP;

const MAX_ENTRIES: usize = 16384;
const MAX_ROUTES: usize = 2 * MAX_ENTRIES;
const PATH_STORE_CAP: usize = 4 * MIB;
const MAX_REQUEST_PATH: usize = 4096;
const MAX_CHAINS: usize = 64;
const MAX_STEPS: usize = 100;
const MAX_TYPE: usize = 127;
const MAX_KINDRED_REFERENCES: usize = 256;
const MAX_SEEN: usize = 1024;
const KINDRED_STORE_CAP: usize = 1 * MIB;
const DEFAULT_INSTRUCTION_BUDGET: u32 = 1_000_000_000;
const ORIGIN = "http://qip.local";
pub const FAILURE_MODES: u32 = 7;

const Mode = enum(u32) {
    invalid_request = 0,
    invalid_site = 1,
    http_error = 2,
    recipe_failed = 3,
    budget_exhausted = 4,
    too_large = 5,
    invalid_html = 6,
};

const Fail = error{ Rejected };

pub var input_content_type = request.default_content_type;
pub var input_buf: [INPUT_CAP]u8 = undefined;
/// WARC recipes commonly declare over 512 MiB of initial memory, so this
/// machine is larger than the interpreter's default.
const RECIPE_MEMORY_BYTES: usize = 768 * MIB;
var machine: interpreter.MachineWithOptions(.{
    .max_bytes = RECIPE_MEMORY_BYTES,
    .track_telemetry = false,
}) = undefined;
var buf_a: [BUFFER_CAP]u8 = undefined;
var buf_b: [BUFFER_CAP]u8 = undefined;
var archive_buf: [BUFFER_CAP]u8 = undefined;
var target_buf: [TARGET_CAP]u8 = undefined;
var partial_src_buf: [TARGET_CAP]u8 = undefined;
var partial_out_buf: [TARGET_CAP]u8 = undefined;

var instruction_budget: u32 = DEFAULT_INSTRUCTION_BUDGET;
var budget_remaining: u64 = 0;
var failure_mode: Mode = .invalid_request;
var failure_offset: usize = 0;
/// Offset of the `:path` part, for failures about the response.
var path_offset: usize = 0;

pub const RenderResult = packed struct(u64) {
    output_size: u32,
    output_ptr: u31,
    failed: u1,
};

/// What a component built on this library outputs for a resolved request.
pub const Output = enum {
    /// The body only, as `qip-router get` writes it. A status of 400 or more
    /// rejects with mode 2.
    body,
    /// The whole HTTP response: status line, headers, blank line and body.
    response,
    /// The whole HTTP response without its body, as for an HTTP HEAD request.
    /// `Content-Length` still gives the length of the body GET would send.
    head,
};

pub fn inputPtr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

pub fn inputContentTypePtr() u32 {
    return @intCast(@intFromPtr(&input_content_type));
}

pub fn setInstructionBudget(value: u32) u32 {
    instruction_budget = @max(value, 1);
    return instruction_budget;
}

pub fn render(input_size: u32, output_form: Output) RenderResult {
    if (input_size > INPUT_CAP) @trap();
    budget_remaining = instruction_budget;
    return renderResult(handle(input_buf[0..input_size], output_form));
}

/// Builds the whole site as one transformed WARC, like `qip-router warc`, with
/// `budget` instructions shared by every recipe. See `handleWarc`.
pub fn renderWarc(input_size: u32, budget: u64) RenderResult {
    if (input_size > INPUT_CAP) @trap();
    budget_remaining = budget;
    return renderResult(handleWarc(input_buf[0..input_size]));
}

fn renderResult(result: Fail![]const u8) RenderResult {
    const output = result catch {
        const offset: u32 = @intCast(@min(failure_offset, (std.math.maxInt(u32) - FAILURE_MODES) / FAILURE_MODES));
        return .{ .output_size = offset * FAILURE_MODES + @intFromEnum(failure_mode), .output_ptr = 0, .failed = 1 };
    };
    return .{
        .output_size = @intCast(output.len),
        .output_ptr = @intCast(@intFromPtr(output.ptr)),
        .failed = 0,
    };
}

fn fail(mode: Mode, offset: usize) Fail {
    failure_mode = mode;
    failure_offset = offset;
    return error.Rejected;
}

fn inputOffset(bytes: []const u8) usize {
    const start = @intFromPtr(&input_buf);
    const at = @intFromPtr(bytes.ptr);
    if (at < start or at > start + INPUT_CAP) return 0;
    return at - start;
}

// ---------------------------------------------------------------------------
// Request

fn handle(input: []const u8, output_form: Output) Fail![]const u8 {
    var parts = request.PartIterator.init(input, &input_content_type) catch return fail(.invalid_request, 0);
    var site: ?[]const u8 = null;
    var path: ?[]const u8 = null;
    while (parts.next() catch return fail(.invalid_request, parts.cursor)) |part| {
        if (std.mem.eql(u8, part.name, "site")) {
            if (site != null) return fail(.invalid_request, inputOffset(part.body));
            site = part.body;
        } else if (std.mem.eql(u8, part.name, ":path")) {
            if (path != null) return fail(.invalid_request, inputOffset(part.body));
            path = part.body;
        } else {
            return fail(.invalid_request, inputOffset(part.body));
        }
    }
    const site_bytes = site orelse return fail(.invalid_request, 0);
    const target = path orelse return fail(.invalid_request, 0);
    path_offset = inputOffset(target);
    if (target.len == 0 or target.len > MAX_REQUEST_PATH or target[0] != '/' or
        !std.unicode.utf8ValidateSlice(target)) return fail(.invalid_request, path_offset);

    try loadSite(site_bytes);
    var response = try resolveRequest(target);
    return finish(&response, output_form);
}

/// A response whose body and header values may live in any buffer. `block` is
/// the HTTP message from a WARC record, when the response came from one.
const Response = struct {
    status: u16 = 200,
    type_buf: [MAX_TYPE + 32]u8 = undefined,
    type_len: usize = 0,
    location: []const u8 = "",
    body: []const u8 = "",
    block: ?[]const u8 = null,

    fn contentType(self: *const Response) []const u8 {
        return self.type_buf[0..self.type_len];
    }

    fn setType(self: *Response, media_type: []const u8, add_charset: bool) void {
        @memcpy(self.type_buf[0..media_type.len], media_type);
        self.type_len = media_type.len;
        if (add_charset and (std.mem.startsWith(u8, media_type, "text/") or std.mem.eql(u8, media_type, "application/xml"))) {
            const suffix = "; charset=utf-8";
            @memcpy(self.type_buf[self.type_len..][0..suffix.len], suffix);
            self.type_len += suffix.len;
        }
    }

    fn isHTML(self: *const Response) bool {
        return std.mem.startsWith(u8, self.contentType(), "text/html");
    }
};

fn textResponse(status: u16, body: []const u8) Response {
    var response: Response = .{ .status = status, .body = body };
    response.setType("text/plain", true);
    return response;
}

fn reasonPhrase(status: u16) []const u8 {
    return switch (status) {
        200 => "OK",
        308 => "Permanent Redirect",
        400 => "Bad Request",
        404 => "Not Found",
        else => "Status",
    };
}

fn finish(response: *const Response, output_form: Output) Fail![]const u8 {
    if (output_form == .body) {
        if (response.status >= 400) return fail(.http_error, path_offset);
        return response.body;
    }
    if (response.block) |block| {
        if (output_form == .response) return block;
        // findWarcResponse checked that the block has a header end.
        const header_end = std.mem.indexOf(u8, block, "\r\n\r\n").? + 4;
        return block[0..header_end];
    }
    // Written into the archive buffer, which is free once a response exists.
    var out = Writer{ .bytes = &archive_buf };
    var status_digits: [8]u8 = undefined;
    var length_digits: [20]u8 = undefined;
    try out.write("HTTP/1.1 ");
    try out.write(std.fmt.bufPrint(&status_digits, "{d}", .{response.status}) catch unreachable);
    try out.write(" ");
    try out.write(reasonPhrase(response.status));
    try out.write("\r\nContent-Length: ");
    try out.write(std.fmt.bufPrint(&length_digits, "{d}", .{response.body.len}) catch unreachable);
    if (response.type_len != 0) {
        try out.write("\r\nContent-Type: ");
        try out.write(response.contentType());
    }
    if (response.location.len != 0) {
        try out.write("\r\nLocation: ");
        try out.write(response.location);
    }
    try out.write("\r\n\r\n");
    if (output_form == .response) try out.write(response.body);
    return out.written();
}

const Writer = struct {
    bytes: []u8,
    len: usize = 0,

    fn write(self: *Writer, value: []const u8) Fail!void {
        if (value.len > self.bytes.len - self.len) return fail(.too_large, 0);
        @memcpy(self.bytes[self.len..][0..value.len], value);
        self.len += value.len;
    }

    fn written(self: *const Writer) []const u8 {
        return self.bytes[0..self.len];
    }
};

var location_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;

fn resolveRequest(target: []const u8) Fail!Response {
    var raw = target;
    if (std.mem.indexOfScalar(u8, raw, '#')) |hash| raw = raw[0..hash];
    var search: []const u8 = "";
    if (std.mem.indexOfScalar(u8, raw, '?')) |question| {
        if (question + 1 < raw.len) search = raw[question..];
        raw = raw[0..question];
    }

    var pathname_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const pathname = urlPathname(raw, &pathname_buf, true) orelse return textResponse(400, "Bad Request\n");
    var canonical_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const canonical = canonicalPath(pathname, &canonical_buf) orelse return textResponse(400, "Bad Request\n");
    if (!std.mem.eql(u8, canonical, pathname)) {
        if (canonical.len + search.len > location_buf.len) return fail(.too_large, path_offset);
        @memcpy(location_buf[0..canonical.len], canonical);
        @memcpy(location_buf[canonical.len..][0..search.len], search);
        var response = textResponse(308, "");
        response.location = location_buf[0 .. canonical.len + search.len];
        return response;
    }

    references.clear();
    scan_target_dependencies = true;
    const base_or_null = baseResponse(canonical);
    scan_target_dependencies = false;
    const base = try base_or_null orelse return textResponse(404, "404 page not found\n");
    const warc_chain = findChain("application/warc");
    if (warc_chain == null or base.kind != .content) return base.response;

    // The target stays in its own buffer while Kindred Routes render.
    if (base.response.body.len > TARGET_CAP) return fail(.too_large, path_offset);
    @memcpy(target_buf[0..base.response.body.len], base.response.body);
    var target_response = base.response;
    target_response.body = target_buf[0..base.response.body.len];

    const archive = try kindredArchive(canonical, &target_response);
    const rendered = try runWarcChain(warc_chain.?, archive);
    return findWarcResponse(rendered.archive, canonical, rendered.last_step);
}

// ---------------------------------------------------------------------------
// URL paths

fn isDotSegment(segment: []const u8) bool {
    return std.mem.eql(u8, segment, ".") or std.ascii.eqlIgnoreCase(segment, "%2e");
}

fn isDoubleDotSegment(segment: []const u8) bool {
    return std.mem.eql(u8, segment, "..") or std.ascii.eqlIgnoreCase(segment, ".%2e") or
        std.ascii.eqlIgnoreCase(segment, "%2e.") or std.ascii.eqlIgnoreCase(segment, "%2e%2e");
}

fn inPathEncodeSet(byte: u8) bool {
    return byte <= 0x20 or byte >= 0x7f or switch (byte) {
        '"', '#', '<', '>', '?', '`', '{', '}' => true,
        else => false,
    };
}

/// Returns the WHATWG URL `pathname` of an absolute path without query or
/// fragment: backslashes become `/`, dot segments resolve, and, when `encode`
/// is set, bytes in the path percent-encode set are escaped.
fn urlPathname(raw_input: []const u8, out: []u8, encode: bool) ?[]const u8 {
    var cleaned_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    var raw = std.mem.trim(u8, raw_input, "\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1a\x1b\x1c\x1d\x1e\x1f ");
    var cleaned_len: usize = 0;
    for (raw) |byte| {
        if (byte == '\t' or byte == '\n' or byte == '\r') continue;
        const mapped: u8 = if (byte == '\\') '/' else byte;
        if (encode and inPathEncodeSet(mapped)) {
            if (cleaned_len + 3 > cleaned_buf.len) return null;
            const digits = "0123456789ABCDEF";
            cleaned_buf[cleaned_len] = '%';
            cleaned_buf[cleaned_len + 1] = digits[mapped >> 4];
            cleaned_buf[cleaned_len + 2] = digits[mapped & 15];
            cleaned_len += 3;
        } else {
            if (cleaned_len + 1 > cleaned_buf.len) return null;
            cleaned_buf[cleaned_len] = mapped;
            cleaned_len += 1;
        }
    }
    raw = cleaned_buf[0..cleaned_len];
    if (raw.len == 0 or raw[0] != '/') return null;

    var segments: [MAX_REQUEST_PATH]struct { start: usize, len: usize } = undefined;
    var count: usize = 0;
    var iterator = std.mem.splitScalar(u8, raw[1..], '/');
    while (iterator.next()) |segment| {
        const last = iterator.index == null;
        if (isDoubleDotSegment(segment)) {
            if (count > 0) count -= 1;
            if (last) {
                segments[count] = .{ .start = 0, .len = 0 };
                count += 1;
            }
        } else if (isDotSegment(segment)) {
            if (last and count < segments.len) {
                segments[count] = .{ .start = 0, .len = 0 };
                count += 1;
            }
        } else {
            if (count == segments.len) return null;
            segments[count] = .{ .start = @intFromPtr(segment.ptr) - @intFromPtr(raw.ptr), .len = segment.len };
            count += 1;
        }
    }
    var len: usize = 0;
    for (segments[0..count]) |segment| {
        if (len + 1 + segment.len > out.len) return null;
        out[len] = '/';
        @memcpy(out[len + 1 ..][0..segment.len], raw[segment.start..][0..segment.len]);
        len += 1 + segment.len;
    }
    if (len == 0) {
        out[0] = '/';
        len = 1;
    }
    return out[0..len];
}

fn hexValue(byte: u8) ?u8 {
    return switch (byte) {
        '0'...'9' => byte - '0',
        'a'...'f' => byte - 'a' + 10,
        'A'...'F' => byte - 'A' + 10,
        else => null,
    };
}

/// JavaScript `decodeURI`: decodes escapes except those of reserved
/// characters, and fails on malformed escapes or UTF-8.
fn decodeURI(value: []const u8, out: []u8) ?[]const u8 {
    var len: usize = 0;
    var index: usize = 0;
    while (index < value.len) {
        if (value[index] != '%') {
            if (len == out.len) return null;
            out[len] = value[index];
            len += 1;
            index += 1;
            continue;
        }
        if (index + 3 > value.len) return null;
        const first = (hexValue(value[index + 1]) orelse return null) << 4 | (hexValue(value[index + 2]) orelse return null);
        if (first < 0x80) {
            const escaped = std.mem.indexOfScalar(u8, ";/?:@&=+$,#", first) != null;
            const piece = if (escaped) value[index .. index + 3] else value[index .. index + 1];
            if (len + piece.len > out.len) return null;
            if (escaped) @memcpy(out[len..][0..3], piece) else out[len] = first;
            len += piece.len;
            index += 3;
            continue;
        }
        const sequence_len = std.unicode.utf8ByteSequenceLength(first) catch return null;
        var sequence: [4]u8 = undefined;
        sequence[0] = first;
        var cursor = index + 3;
        for (1..sequence_len) |position| {
            if (cursor + 3 > value.len or value[cursor] != '%') return null;
            sequence[position] = (hexValue(value[cursor + 1]) orelse return null) << 4 | (hexValue(value[cursor + 2]) orelse return null);
            cursor += 3;
        }
        _ = std.unicode.utf8Decode(sequence[0..sequence_len]) catch return null;
        if (len + sequence_len > out.len) return null;
        @memcpy(out[len..][0..sequence_len], sequence[0..sequence_len]);
        len += sequence_len;
        index = cursor;
    }
    return out[0..len];
}

/// The Node router's `canonicalPath`: decodes the path, then drops empty and
/// `.` segments and resolves `..`. Returns null for an undecodable path.
fn canonicalPath(pathname: []const u8, out: []u8) ?[]const u8 {
    var decoded_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const decoded = decodeURI(if (pathname.len == 0) "/" else pathname, &decoded_buf) orelse return null;
    var parts: [MAX_REQUEST_PATH]struct { start: usize, len: usize } = undefined;
    var count: usize = 0;
    var iterator = std.mem.splitScalar(u8, decoded, '/');
    while (iterator.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".")) continue;
        if (std.mem.eql(u8, part, "..")) {
            if (count > 0) count -= 1;
            continue;
        }
        if (count == parts.len) return null;
        parts[count] = .{ .start = @intFromPtr(part.ptr) - @intFromPtr(decoded.ptr), .len = part.len };
        count += 1;
    }
    var len: usize = 0;
    for (parts[0..count]) |part| {
        if (len + 1 + part.len > out.len) return null;
        out[len] = '/';
        @memcpy(out[len + 1 ..][0..part.len], decoded[part.start..][0..part.len]);
        len += 1 + part.len;
    }
    if (len == 0) {
        if (out.len == 0) return null;
        out[0] = '/';
        len = 1;
    }
    return out[0..len];
}

// ---------------------------------------------------------------------------
// Site

const Kind = enum { content, component, element, recipe, other };

const Entry = struct {
    path: []const u8,
    body: []const u8,
    header_offset: usize,
    kind: Kind = .other,
};

const Route = struct {
    path: []const u8,
    entry: u16,
};

const Chain = struct {
    source_type: []const u8,
    steps: [MAX_STEPS]u16 = undefined,
    orders: [MAX_STEPS]u8 = undefined,
    count: usize = 0,
};

var entries: [MAX_ENTRIES]Entry = undefined;
var entry_count: usize = 0;
var routes: [MAX_ROUTES]Route = undefined;
var route_count: usize = 0;
var chains: [MAX_CHAINS]Chain = undefined;
var chain_count: usize = 0;
var path_store: [PATH_STORE_CAP]u8 = undefined;
var path_store_len: usize = 0;

fn storeJoined(parts: []const []const u8, offset: usize) Fail![]const u8 {
    const start = path_store_len;
    for (parts) |part| {
        if (part.len > path_store.len - path_store_len) return fail(.too_large, offset);
        @memcpy(path_store[path_store_len..][0..part.len], part);
        path_store_len += part.len;
    }
    return path_store[start..path_store_len];
}

fn loadSite(site: []const u8) Fail!void {
    entry_count = 0;
    route_count = 0;
    chain_count = 0;
    path_store_len = 0;
    try readSiteMultipart(site);
    for (entries[0..entry_count], 0..) |*entry, index| try classify(entry, @intCast(index));
    try checkRoutes();
    for (chains[0..chain_count]) |*chain| sortChain(chain);
}

fn decimal(bytes: []const u8) ?u64 {
    if (bytes.len == 0) return null;
    var value: u64 = 0;
    for (bytes) |byte| {
        if (byte < '0' or byte > '9') return null;
        value = std.math.mul(u64, value, 10) catch return null;
        value = std.math.add(u64, value, byte - '0') catch return null;
    }
    return value;
}

fn validContentPath(path: []const u8) bool {
    if (path.len == 0 or path[0] == '/' or std.mem.indexOfScalar(u8, path, '\\') != null) return false;
    if (std.mem.indexOfScalar(u8, path, 0) != null or !std.unicode.utf8ValidateSlice(path)) return false;
    var segments = std.mem.splitScalar(u8, path, '/');
    while (segments.next()) |segment| {
        if (segment.len == 0 or std.mem.eql(u8, segment, ".") or std.mem.eql(u8, segment, "..")) return false;
    }
    return true;
}

/// Reads a `multipart/form-data` site: one part per file, named by its path
/// from the site root with a leading `/`, such as `/docs/index.md` or
/// `/_recipes/text/markdown/10-basic.wasm`. The boundary is read from the
/// first line, which must open the first part, and the body must end with the
/// closing delimiter. Names are taken literally, with no percent-decoding.
/// Other headers than `Content-Disposition` and `Content-Type` are rejected,
/// and `filename` and `Content-Type` are ignored. A repeated name is rejected.
fn readSiteMultipart(site: []const u8) Fail!void {
    const site_offset = inputOffset(site);
    const line_end = std.mem.indexOf(u8, site, "\r\n") orelse return fail(.invalid_site, site_offset);
    const boundary = site[2..line_end];
    if (!validBoundary(boundary)) return fail(.invalid_site, site_offset);
    var marker_buf: [4 + MAX_BOUNDARY]u8 = undefined;
    @memcpy(marker_buf[0..4], "\r\n--");
    @memcpy(marker_buf[4..][0..boundary.len], boundary);
    const marker = marker_buf[0 .. 4 + boundary.len];

    var cursor = line_end + 2;
    var part_start: usize = 0;
    while (true) {
        const offset = site_offset + part_start;
        const header_end = std.mem.indexOfPos(u8, site, cursor, "\r\n\r\n") orelse return fail(.invalid_site, offset);
        const disposition = request.parseHeaders(site[cursor..header_end]) catch return fail(.invalid_site, offset);
        const body_start = header_end + 4;
        const marker_at = findDelimiter(site, body_start, marker) orelse return fail(.invalid_site, offset);
        const name = disposition.name;
        if (name.len < 2 or name[0] != '/' or !validContentPath(name[1..])) return fail(.invalid_site, offset);
        if (entry_count == entries.len) return fail(.too_large, offset);
        entries[entry_count] = .{ .path = name[1..], .body = site[body_start..marker_at], .header_offset = offset };
        entry_count += 1;

        part_start = marker_at + 2;
        cursor = marker_at + marker.len;
        if (std.mem.startsWith(u8, site[cursor..], "--")) {
            cursor += 2;
            if (std.mem.startsWith(u8, site[cursor..], "\r\n")) cursor += 2;
            if (cursor != site.len) return fail(.invalid_site, site_offset + cursor);
            break;
        }
        if (!std.mem.startsWith(u8, site[cursor..], "\r\n")) return fail(.invalid_site, site_offset + cursor);
        cursor += 2;
    }
    try rejectDuplicateEntries();
}

const MAX_BOUNDARY: usize = 70;

/// RFC 2046 boundary: 1 to 70 `bchars`, not ending in a space.
fn validBoundary(boundary: []const u8) bool {
    if (boundary.len == 0 or boundary.len > MAX_BOUNDARY or boundary[boundary.len - 1] == ' ') return false;
    for (boundary) |byte| {
        const ok = std.ascii.isAlphanumeric(byte) or std.mem.indexOfScalar(u8, "'()+_,-./:=? ", byte) != null;
        if (!ok) return false;
    }
    return true;
}

/// Finds `marker` (CRLF, `--`, boundary) followed by CRLF or `--`.
fn findDelimiter(input: []const u8, start: usize, marker: []const u8) ?usize {
    var cursor = start;
    while (std.mem.indexOfPos(u8, input, cursor, marker)) |at| {
        const suffix = input[at + marker.len ..];
        if (std.mem.startsWith(u8, suffix, "\r\n") or std.mem.startsWith(u8, suffix, "--")) return at;
        cursor = at + 1;
    }
    return null;
}

var entry_order: [MAX_ENTRIES]u16 = undefined;

/// Rejects two entries with the same path, at the later one's header.
fn rejectDuplicateEntries() Fail!void {
    const order = entry_order[0..entry_count];
    for (order, 0..) |*slot, index| slot.* = @intCast(index);
    std.mem.sort(u16, order, {}, entryPathLessThan);
    var index: usize = 1;
    while (index < order.len) : (index += 1) {
        const a = order[index - 1];
        const b = order[index];
        if (std.mem.eql(u8, entries[a].path, entries[b].path)) {
            return fail(.invalid_site, entries[@max(a, b)].header_offset);
        }
    }
}

/// Node's `path.extname`: the last `.` suffix of the final segment, ignoring a
/// leading dot.
fn extname(path: []const u8) []const u8 {
    const base_start = if (std.mem.lastIndexOfScalar(u8, path, '/')) |slash| slash + 1 else 0;
    const base = path[base_start..];
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return "";
    if (dot == 0) return "";
    return base[dot..];
}

const mime_types = [_]struct { []const u8, []const u8 }{
    .{ ".apng", "image/apng" },         .{ ".avif", "image/avif" },
    .{ ".bmp", "image/bmp" },           .{ ".c", "text/x-c" },
    .{ ".css", "text/css" },            .{ ".csv", "text/csv" },
    .{ ".gif", "image/gif" },           .{ ".gz", "application/gzip" },
    .{ ".h", "text/x-c" },              .{ ".htm", "text/html" },
    .{ ".html", "text/html" },          .{ ".ico", "image/x-icon" },
    .{ ".jp2", "image/jp2" },           .{ ".jpeg", "image/jpeg" },
    .{ ".jpg", "image/jpeg" },          .{ ".jxl", "image/jxl" },
    .{ ".js", "text/javascript" },      .{ ".json", "application/json" },
    .{ ".ktx2", "image/ktx2" },         .{ ".md", "text/markdown" },
    .{ ".markdown", "text/markdown" },  .{ ".mermaid", "text/vnd.mermaid" },
    .{ ".mjs", "text/javascript" },     .{ ".mmd", "text/vnd.mermaid" },
    .{ ".mp3", "audio/mpeg" },          .{ ".mp4", "video/mp4" },
    .{ ".ogg", "audio/ogg" },           .{ ".otf", "font/otf" },
    .{ ".pdf", "application/pdf" },     .{ ".png", "image/png" },
    .{ ".sqlite", "application/vnd.sqlite3" }, .{ ".sqlite3", "application/vnd.sqlite3" },
    .{ ".svg", "image/svg+xml" },       .{ ".swift", "text/x-swift" },
    .{ ".tar", "application/x-tar" },   .{ ".tif", "image/tiff" },
    .{ ".tiff", "image/tiff" },         .{ ".ttf", "font/ttf" },
    .{ ".txt", "text/plain" },          .{ ".uri", "text/uri-list" },
    .{ ".uris", "text/uri-list" },      .{ ".warc", "application/warc" },
    .{ ".wasm", "application/wasm" },   .{ ".wav", "audio/wav" },
    .{ ".webm", "video/webm" },         .{ ".webp", "image/webp" },
    .{ ".woff", "font/woff" },          .{ ".woff2", "font/woff2" },
    .{ ".xml", "application/xml" },     .{ ".zig", "text/x-zig" },
    .{ ".zip", "application/zip" },
};

/// Keep in sync with `mimeTypes` in npm/qip-router/qip-router.mjs.
fn sourceMime(path: []const u8) []const u8 {
    const extension = extname(path);
    for (mime_types) |pair| {
        if (std.ascii.eqlIgnoreCase(pair[0], extension)) return pair[1];
    }
    return "application/octet-stream";
}

fn addRoute(path: []const u8, entry: u16, offset: usize) Fail!void {
    if (route_count == routes.len) return fail(.too_large, offset);
    routes[route_count] = .{ .path = path, .entry = entry };
    route_count += 1;
}

fn classify(entry: *Entry, index: u16) Fail!void {
    const path = entry.path;
    const first_end = std.mem.indexOfScalar(u8, path, '/');
    const first = if (first_end) |end| path[0..end] else path;
    const rest = if (first_end) |end| path[end + 1 ..] else "";
    if (first_end != null and std.mem.eql(u8, first, "_recipes")) {
        entry.kind = .recipe;
        return addRecipe(entry, index, rest);
    }
    if (first_end != null and std.mem.eql(u8, first, "_components")) {
        if (std.mem.endsWith(u8, rest, ".wasm")) entry.kind = .component;
        return;
    }
    if (first_end != null and std.mem.eql(u8, first, "_elements")) {
        if (std.mem.endsWith(u8, rest, ".js")) entry.kind = .element;
        return;
    }
    if (first_end != null and std.mem.eql(u8, first, "_wasm_checks")) return fail(.invalid_site, entry.header_offset);
    if (std.mem.eql(u8, path, "CNAME")) return;

    entry.kind = .content;
    try addRoute(try storeJoined(&.{ "/", path }, entry.header_offset), index, entry.header_offset);
    const extension = extname(path);
    const pretty = for ([_][]const u8{ ".html", ".md", ".markdown", ".uri", ".uris" }) |candidate| {
        if (std.ascii.eqlIgnoreCase(candidate, extension)) break true;
    } else false;
    if (!pretty) return;
    const without_extension = path[0 .. path.len - extension.len];
    const slash = std.mem.lastIndexOfScalar(u8, without_extension, '/');
    const stem = if (slash) |at| without_extension[at + 1 ..] else without_extension;
    if (std.ascii.eqlIgnoreCase(stem, "index")) {
        const directory = if (slash) |at| without_extension[0..at] else "";
        try addRoute(try storeJoined(&.{ "/", directory }, entry.header_offset), index, entry.header_offset);
    } else {
        try addRoute(try storeJoined(&.{ "/", without_extension }, entry.header_offset), index, entry.header_offset);
    }
}

fn addRecipe(entry: *const Entry, index: u16, rest: []const u8) Fail!void {
    var parts = std.mem.splitScalar(u8, rest, '/');
    const media_type = parts.next() orelse return;
    const subtype = parts.next() orelse return;
    const filename = parts.next() orelse return;
    if (parts.next() != null or !std.mem.endsWith(u8, filename, ".wasm")) return;
    _ = media_type;
    _ = subtype;

    var name = filename;
    const disabled = name.len > 0 and name[0] == '-';
    if (disabled) name = name[1..];
    if (name.len < 3 + 1 + ".wasm".len or !std.ascii.isDigit(name[0]) or !std.ascii.isDigit(name[1]) or name[2] != '-') {
        return fail(.invalid_site, entry.header_offset);
    }
    if (disabled) return;
    const order: u8 = (name[0] - '0') * 10 + (name[1] - '0');
    const source_type = rest[0 .. rest.len - filename.len - 1];

    const chain = for (chains[0..chain_count]) |*chain| {
        if (std.mem.eql(u8, chain.source_type, source_type)) break chain;
    } else blk: {
        if (chain_count == chains.len) return fail(.too_large, entry.header_offset);
        chains[chain_count] = .{ .source_type = source_type };
        chain_count += 1;
        break :blk &chains[chain_count - 1];
    };
    for (chain.orders[0..chain.count]) |existing| {
        if (existing == order) return fail(.invalid_site, entry.header_offset);
    }
    chain.steps[chain.count] = index;
    chain.orders[chain.count] = order;
    chain.count += 1;
}

fn sortChain(chain: *Chain) void {
    // Insertion sort by order; orders are unique within a chain.
    var i: usize = 1;
    while (i < chain.count) : (i += 1) {
        var j = i;
        while (j > 0 and chain.orders[j - 1] > chain.orders[j]) : (j -= 1) {
            std.mem.swap(u8, &chain.orders[j - 1], &chain.orders[j]);
            std.mem.swap(u16, &chain.steps[j - 1], &chain.steps[j]);
        }
    }
}

fn routeLessThan(_: void, a: Route, b: Route) bool {
    return switch (std.mem.order(u8, a.path, b.path)) {
        .lt => true,
        .gt => false,
        .eq => a.entry < b.entry,
    };
}

fn checkRoutes() Fail!void {
    std.mem.sort(Route, routes[0..route_count], {}, routeLessThan);
    var index: usize = 1;
    while (index < route_count) : (index += 1) {
        const previous = routes[index - 1];
        const current = routes[index];
        if (std.mem.eql(u8, previous.path, current.path) and previous.entry != current.entry) {
            return fail(.invalid_site, entries[current.entry].header_offset);
        }
    }
}

fn findRoute(path: []const u8) ?*const Entry {
    var low: usize = 0;
    var high = route_count;
    while (low < high) {
        const mid = low + (high - low) / 2;
        switch (std.mem.order(u8, routes[mid].path, path)) {
            .lt => low = mid + 1,
            .gt => high = mid,
            .eq => return &entries[routes[mid].entry],
        }
    }
    return null;
}

fn findPrefixedEntry(prefix: []const u8, rest: []const u8, kind: Kind) ?*const Entry {
    for (entries[0..entry_count]) |*entry| {
        if (entry.kind != kind) continue;
        if (entry.path.len == prefix.len + rest.len and std.mem.startsWith(u8, entry.path, prefix) and
            std.mem.eql(u8, entry.path[prefix.len..], rest)) return entry;
    }
    return null;
}

fn findChain(source_type: []const u8) ?*const Chain {
    for (chains[0..chain_count]) |*chain| {
        if (std.mem.eql(u8, chain.source_type, source_type)) return chain;
    }
    return null;
}

// ---------------------------------------------------------------------------
// Recipes

const TypeName = struct {
    buf: [MAX_TYPE]u8 = undefined,
    len: usize = 0,

    fn slice(self: *const TypeName) []const u8 {
        return self.buf[0..self.len];
    }

    fn set(self: *TypeName, value: []const u8) void {
        @memcpy(self.buf[0..value.len], value);
        self.len = value.len;
    }
};

fn validMediaType(value: []const u8) bool {
    const slash = std.mem.indexOfScalar(u8, value, '/') orelse return false;
    if (slash == 0 or slash == value.len - 1 or value.len > MAX_TYPE) return false;
    for (value, 0..) |byte, index| {
        if (index == slash) continue;
        const ok = (byte >= 'a' and byte <= 'z') or (byte >= '0' and byte <= '9') or
            std.mem.indexOfScalar(u8, "!#$&^_.+-", byte) != null;
        if (!ok) return false;
    }
    return true;
}

fn declaredType(prefix: enum { input, output }, offset: usize, out: *TypeName) Fail!bool {
    const names: [2][]const u8 = switch (prefix) {
        .input => .{ "input_content_type_ptr", "input_content_type_size" },
        .output => .{ "output_content_type_ptr", "output_content_type_size" },
    };
    const bytes = machine.staticExportedBytes(names[0], names[1]) catch return fail(.recipe_failed, offset);
    const value = bytes orelse return false;
    if (!validMediaType(value)) return fail(.recipe_failed, offset);
    out.set(value);
    return true;
}

/// Runs one recipe on `input`, checks it accepts `current_type`, and updates
/// `current_type` from its declared output. Returns output bytes that stay in
/// the interpreter's memory until the next recipe loads.
fn runStep(entry: *const Entry, input: []const u8, current_type: *TypeName) Fail![]const u8 {
    const offset = entry.header_offset;
    machine.loadWithInput(entry.body, input) catch return fail(.recipe_failed, offset);
    _ = machine.contentContract() catch return fail(.recipe_failed, offset);
    var input_type = TypeName{};
    if (try declaredType(.input, offset, &input_type)) {
        if (!std.mem.eql(u8, input_type.slice(), current_type.slice())) return fail(.recipe_failed, offset);
    }
    var output_type = TypeName{};
    const has_output_type = try declaredType(.output, offset, &output_type);
    const clears_type = machine.hasFunctionExport("output_utf8_cap") and machine.hasFunctionExport("input_bytes_cap");

    if (budget_remaining == 0) return fail(.budget_exhausted, offset);
    // `continueFor` counts in `usize`, 32 bits here, so a recipe that needs
    // more than that (as whole-site WARC recipes do) runs in chunks.
    while (machine.status == .ready and budget_remaining > 0) {
        const before = machine.counters.instructions;
        machine.continueFor(@intCast(@min(budget_remaining, 1 << 31)));
        budget_remaining -|= machine.counters.instructions - before;
    }
    if (machine.status == .ready) return fail(.budget_exhausted, offset);
    const output = (machine.contentOutput() catch return fail(.recipe_failed, offset)) orelse return fail(.recipe_failed, offset);
    const bytes = switch (output) {
        .accepted => |accepted| accepted,
        .rejected => return fail(.recipe_failed, offset),
    };
    if (has_output_type) {
        current_type.set(output_type.slice());
    } else if (clears_type) {
        current_type.len = 0;
    }
    return bytes;
}

fn copyInto(destination: []u8, bytes: []const u8, offset: usize) Fail![]const u8 {
    if (bytes.len > destination.len) return fail(.too_large, offset);
    @memcpy(destination[0..bytes.len], bytes);
    return destination[0..bytes.len];
}

const Rendered = struct {
    bytes: []const u8,
    media_type: TypeName,
};

/// Runs a content recipe chain. The result is in `buf_a` or `buf_b`.
fn renderChain(chain: *const Chain, input: []const u8) Fail!Rendered {
    var media_type = TypeName{};
    media_type.set(chain.source_type);
    var current = input;
    for (chain.steps[0..chain.count], 0..) |step, index| {
        const entry = &entries[step];
        const output = try runStep(entry, current, &media_type);
        const destination: []u8 = if (index % 2 == 0) &buf_a else &buf_b;
        current = try copyInto(destination, output, entry.header_offset);
    }
    return .{ .bytes = current, .media_type = media_type };
}

const Base = struct {
    response: Response,
    kind: Kind,
};

/// The Node router's `baseResponseForGeneration`: a component, element or
/// content response before the `application/warc` layer. Rendered bodies are
/// in `buf_a` or `buf_b`, so callers copy them before the next render.
fn baseResponse(pathname: []const u8) Fail!?Base {
    if (pathname.len > 1) {
        if (findPrefixedEntry("_components/", pathname[1..], .component)) |entry| {
            var response: Response = .{ .body = entry.body };
            response.setType("application/wasm", false);
            return .{ .response = response, .kind = .component };
        }
    }
    if (std.mem.startsWith(u8, pathname, "/elements/")) {
        if (findPrefixedEntry("_elements/", pathname["/elements/".len..], .element)) |entry| {
            var response: Response = .{ .body = entry.body };
            if (findChain("text/javascript")) |chain| {
                const rendered = try renderChain(chain, entry.body);
                response.body = rendered.bytes;
                response.setType(if (rendered.media_type.len != 0) rendered.media_type.slice() else "text/javascript", true);
            } else {
                response.setType("text/javascript", false);
            }
            return .{ .response = response, .kind = .element };
        }
    }
    const entry = findRoute(pathname) orelse return null;
    const source_type = sourceMime(entry.path);
    var response: Response = .{ .body = entry.body };
    const markdown = std.mem.eql(u8, source_type, "text/markdown");
    const raw_extension = extname(pathname);
    const raw_markdown = markdown and (std.ascii.eqlIgnoreCase(raw_extension, ".md") or std.ascii.eqlIgnoreCase(raw_extension, ".markdown"));
    if (!raw_markdown) {
        if (findChain(source_type)) |chain| {
            const rendered = try renderChain(chain, entry.body);
            response.body = rendered.bytes;
            const media_type = if (rendered.media_type.len != 0) rendered.media_type.slice() else if (markdown) "text/html" else source_type;
            response.setType(media_type, true);
            try finishContentHTML(&response, entry.body, pathname);
            return .{ .response = response, .kind = .content };
        }
    }
    response.setType(source_type, true);
    try finishContentHTML(&response, entry.body, pathname);
    return .{ .response = response, .kind = .content };
}

/// Set while resolving the request target, so its Kindred Route references
/// are collected from the page as authored, before server-render blocks are
/// replaced. Links that a component writes into its output are not
/// dependencies of the page.
var scan_target_dependencies = false;

fn finishContentHTML(response: *Response, source: []const u8, pathname: []const u8) Fail!void {
    if (response.status != 200 or !response.isHTML()) return;
    if (scan_target_dependencies) {
        scan_target_dependencies = false;
        try htmlDependencyPaths(response.body, pathname);
    }
    response.body = try renderPartialUpdates(response.body, source, pathname);
}

// ---------------------------------------------------------------------------
// WARC

fn hexLower(bytes: []const u8, out: []u8) void {
    const digits = "0123456789abcdef";
    for (bytes, 0..) |byte, index| {
        out[index * 2] = digits[byte >> 4];
        out[index * 2 + 1] = digits[byte & 15];
    }
}

/// The scheme and host that prefix every record's `WARC-Target-URI`. A single
/// request always uses `ORIGIN`; a whole-site WARC uses the site's CNAME.
var warc_origin: []const u8 = ORIGIN;

/// Appends a WARC 1.1 response record, as `buildWarcRecord` in the Node router.
fn appendRecord(archive: *Writer, pathname: []const u8, response: *const Response) Fail!void {
    var head_buf: [512]u8 = undefined;
    const http_head = std.fmt.bufPrint(&head_buf, "HTTP/1.1 {d} {s}\r\nContent-Length: {d}\r\nContent-Type: {s}\r\n\r\n", .{
        response.status, reasonPhrase(response.status), response.body.len, response.contentType(),
    }) catch return fail(.too_large, path_offset);

    var id_hash = Sha256.init(.{});
    id_hash.update("qip:warc-response:v1\x00");
    id_hash.update(warc_origin);
    id_hash.update(pathname);
    id_hash.update("\x00");
    id_hash.update(http_head);
    id_hash.update(response.body);
    var id: [32]u8 = undefined;
    id_hash.final(&id);
    id[6] = (id[6] & 0x0f) | 0x80;
    id[8] = (id[8] & 0x3f) | 0x80;
    var id_hex: [32]u8 = undefined;
    hexLower(id[0..16], &id_hex);

    var digest: [32]u8 = undefined;
    Sha256.hash(response.body, &digest, .{});
    var digest_hex: [64]u8 = undefined;
    hexLower(&digest, &digest_hex);

    var warc_buf: [MAX_REQUEST_PATH * 3 + 512]u8 = undefined;
    const warc_head = std.fmt.bufPrint(&warc_buf, "WARC/1.1\r\nWARC-Type: response\r\nWARC-Target-URI: {s}{s}\r\n" ++
        "WARC-Date: 2000-01-01T00:00:00Z\r\nWARC-Record-ID: <urn:uuid:{s}-{s}-{s}-{s}-{s}>\r\n" ++
        "WARC-Payload-Digest: sha256:{s}\r\nContent-Type: application/http; msgtype=response\r\n" ++
        "Content-Length: {d}\r\n\r\n", .{
        warc_origin,      pathname,
        id_hex[0..8],     id_hex[8..12],
        id_hex[12..16],   id_hex[16..20],
        id_hex[20..32],   &digest_hex,
        http_head.len + response.body.len,
    }) catch return fail(.too_large, path_offset);
    try archive.write(warc_head);
    try archive.write(http_head);
    try archive.write(response.body);
    try archive.write("\r\n\r\n");
}

/// Paths a request has already given a record, so each appears once.
const PathSet = struct {
    store: [KINDRED_STORE_CAP]u8 = undefined,
    store_len: usize = 0,
    items: [MAX_SEEN][]const u8 = undefined,
    count: usize = 0,

    fn contains(self: *const PathSet, path: []const u8) bool {
        for (self.items[0..self.count]) |item| if (std.mem.eql(u8, item, path)) return true;
        return false;
    }

    fn clear(self: *PathSet) void {
        self.store_len = 0;
        self.count = 0;
    }

    fn add(self: *PathSet, path: []const u8) Fail!void {
        if (self.count == self.items.len or path.len > self.store.len - self.store_len) return fail(.too_large, path_offset);
        @memcpy(self.store[self.store_len..][0..path.len], path);
        self.items[self.count] = self.store[self.store_len..][0..path.len];
        self.store_len += path.len;
        self.count += 1;
    }
};

var seen: PathSet = .{};
var references: PathSet = .{};

fn isCustomElementName(name: []const u8) bool {
    if (name.len == 0 or name[0] < 'a' or name[0] > 'z') return false;
    for (name) |byte| {
        const ok = (byte >= 'a' and byte <= 'z') or (byte >= '0' and byte <= '9') or byte == '.' or byte == '_' or byte == '-';
        if (!ok) return false;
    }
    return std.mem.indexOfScalar(u8, name, '-') != null and !std.mem.startsWith(u8, name, "xml");
}

fn entryPathLessThan(_: void, a: u16, b: u16) bool {
    return std.mem.order(u8, entries[a].path, entries[b].path) == .lt;
}

/// The Node router's `kindredArchive`: parent pages, direct static
/// dependencies of the target HTML, top-level element entrypoints, then the
/// target. Returns the archive in `archive_buf`.
fn kindredArchive(pathname: []const u8, target: *const Response) Fail![]const u8 {
    var archive = Writer{ .bytes = &archive_buf };
    seen.clear();
    try seen.add(pathname);

    // Parent pages: "/" and each ancestor directory path.
    var parent_end: usize = 0;
    while (true) {
        const parent = if (parent_end == 0) "/" else pathname[0..parent_end];
        if (!std.mem.eql(u8, parent, pathname) and !seen.contains(parent)) {
            try seen.add(parent);
            if (try baseResponse(parent)) |base| {
                if (base.response.status == 200 and base.response.isHTML()) try appendRecord(&archive, parent, &base.response);
            }
        }
        const next = std.mem.indexOfScalarPos(u8, pathname, parent_end + 1, '/') orelse break;
        parent_end = next;
    }

    // `resolveRequest` collected the target's references before rendering.
    if (target.status == 200 and target.isHTML()) {
        for (references.items[0..references.count]) |reference| {
            if (seen.contains(reference)) continue;
            try seen.add(reference);
            if (try baseResponse(reference)) |base| {
                if (base.response.status == 200 and !base.response.isHTML()) try appendRecord(&archive, reference, &base.response);
            }
        }
    }

    var elements: [MAX_ENTRIES]u16 = undefined;
    var element_count: usize = 0;
    for (entries[0..entry_count], 0..) |entry, index| {
        if (entry.kind != .element) continue;
        const rel = entry.path["_elements/".len..];
        if (std.mem.indexOfScalar(u8, rel, '/') != null) continue;
        if (!isCustomElementName(rel[0 .. rel.len - ".js".len])) continue;
        elements[element_count] = @intCast(index);
        element_count += 1;
    }
    std.mem.sort(u16, elements[0..element_count], {}, entryPathLessThan);
    for (elements[0..element_count]) |index| {
        var path_buf: [MAX_REQUEST_PATH]u8 = undefined;
        const rel = entries[index].path["_elements/".len..];
        if ("/elements/".len + rel.len > path_buf.len) return fail(.too_large, entries[index].header_offset);
        @memcpy(path_buf[0.."/elements/".len], "/elements/");
        @memcpy(path_buf["/elements/".len..][0..rel.len], rel);
        const element_path = path_buf[0 .. "/elements/".len + rel.len];
        if (seen.contains(element_path)) continue;
        if (try baseResponse(element_path)) |base| try appendRecord(&archive, element_path, &base.response);
    }

    try appendRecord(&archive, pathname, target);
    return archive.written();
}

const WarcResult = struct {
    archive: []const u8,
    last_step: usize,
};

fn runWarcChain(chain: *const Chain, archive: []const u8) Fail!WarcResult {
    var media_type = TypeName{};
    media_type.set("application/warc");
    var current = try applyDigests(archive, &buf_a, path_offset);
    var last_offset = path_offset;
    for (chain.steps[0..chain.count], 0..) |step, index| {
        const entry = &entries[step];
        const output = try runStep(entry, current, &media_type);
        const destination: []u8 = if (index % 2 == 0) &buf_b else &buf_a;
        current = try applyDigests(output, destination, entry.header_offset);
        last_offset = entry.header_offset;
    }
    return .{ .archive = current, .last_step = last_offset };
}

const base32_alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

fn digestValueMatches(raw_value: []const u8, sum: *const [32]u8) bool {
    if (raw_value.len == 64) {
        var hex: [64]u8 = undefined;
        hexLower(sum, &hex);
        if (std.ascii.eqlIgnoreCase(raw_value, &hex)) return true;
        const all_hex = for (raw_value) |byte| {
            if (!std.ascii.isHex(byte)) break false;
        } else true;
        if (all_hex) return false;
    }
    const value = std.mem.trimRight(u8, raw_value, "=");
    if (value.len == 52) {
        var base32: [52]u8 = undefined;
        var bits: u32 = 0;
        var accumulator: u32 = 0;
        var len: usize = 0;
        for (sum) |byte| {
            accumulator = (accumulator << 8) | byte;
            bits += 8;
            while (bits >= 5) {
                base32[len] = base32_alphabet[(accumulator >> @intCast(bits - 5)) & 31];
                len += 1;
                bits -= 5;
            }
        }
        if (bits > 0) {
            base32[len] = base32_alphabet[(accumulator << @intCast(5 - bits)) & 31];
            len += 1;
        }
        var is_base32 = true;
        for (value) |byte| {
            const ok = (byte >= 'A' and byte <= 'Z') or (byte >= 'a' and byte <= 'z') or (byte >= '2' and byte <= '7');
            if (!ok) is_base32 = false;
        }
        if (is_base32) return std.ascii.eqlIgnoreCase(value, base32[0..len]);
    }
    var encoded: [44]u8 = undefined;
    const standard = std.base64.standard_no_pad.Encoder.encode(&encoded, sum);
    if (std.mem.eql(u8, value, standard)) return true;
    const url = std.base64.url_safe_no_pad.Encoder.encode(&encoded, sum);
    return std.mem.eql(u8, value, url);
}

/// The Node router's payload digester: adds a sha256 `WARC-Payload-Digest` to
/// response and resource records without one, and rejects a stale sha256
/// digest. Writes the archive to `destination`.
fn applyDigests(archive: []const u8, destination: []u8, offset: usize) Fail![]const u8 {
    var out = Writer{ .bytes = destination };
    var copied: usize = 0;
    var cursor: usize = 0;
    while (cursor < archive.len) {
        const header_end = std.mem.indexOfPos(u8, archive, cursor, "\r\n\r\n") orelse return fail(.recipe_failed, offset);
        var length: ?usize = null;
        var warc_type: []const u8 = "";
        var digest: ?[]const u8 = null;
        var lines = std.mem.splitSequence(u8, archive[cursor..header_end], "\r\n");
        _ = lines.next();
        while (lines.next()) |line| {
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            if (colon == 0 or line[0] == ' ' or line[0] == '\t') continue;
            const name = std.mem.trim(u8, line[0..colon], " \t");
            const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
            if (std.ascii.eqlIgnoreCase(name, "content-length")) {
                const parsed = decimal(value) orelse return fail(.recipe_failed, offset);
                if (parsed > archive.len) return fail(.recipe_failed, offset);
                length = @intCast(parsed);
            } else if (std.ascii.eqlIgnoreCase(name, "warc-type")) {
                warc_type = value;
            } else if (std.ascii.eqlIgnoreCase(name, "warc-payload-digest")) {
                digest = value;
            }
        }
        const block_start = header_end + 4;
        const block_len = length orelse return fail(.recipe_failed, offset);
        if (block_len > archive.len - block_start) return fail(.recipe_failed, offset);
        const block_end = block_start + block_len;
        const following = @min(block_end + 4, archive.len);

        var payload: ?[]const u8 = null;
        if (std.ascii.eqlIgnoreCase(warc_type, "response")) {
            if (std.mem.indexOfPos(u8, archive, block_start, "\r\n\r\n")) |http_end| {
                if (http_end + 4 <= block_end) payload = archive[http_end + 4 .. block_end];
            }
        } else if (std.ascii.eqlIgnoreCase(warc_type, "resource")) {
            payload = archive[block_start..block_end];
        }
        if (payload) |body| {
            if (digest) |value| {
                const colon = std.mem.indexOfScalar(u8, value, ':');
                const algorithm = if (colon) |at| value[0..at] else value;
                if (std.ascii.eqlIgnoreCase(algorithm, "sha256")) {
                    var sum: [32]u8 = undefined;
                    Sha256.hash(body, &sum, .{});
                    const encoded = std.mem.trim(u8, if (colon) |at| value[at + 1 ..] else "", " \t");
                    if (!digestValueMatches(encoded, &sum)) return fail(.recipe_failed, offset);
                }
            } else {
                var sum: [32]u8 = undefined;
                Sha256.hash(body, &sum, .{});
                var hex: [64]u8 = undefined;
                hexLower(&sum, &hex);
                try out.write(archive[copied..header_end]);
                try out.write("\r\nWARC-Payload-Digest: sha256:");
                try out.write(&hex);
                copied = header_end;
            }
        }
        cursor = following;
    }
    try out.write(archive[copied..]);
    return out.written();
}

fn headerValue(block: []const u8, wanted: []const u8) ?[]const u8 {
    var lines = std.mem.splitSequence(u8, block, "\r\n");
    _ = lines.next();
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        if (colon == 0) continue;
        if (std.ascii.eqlIgnoreCase(line[0..colon], wanted)) return std.mem.trim(u8, line[colon + 1 ..], " \t");
    }
    return null;
}

/// Validates the archive as `parseWarcResponses` does and returns the first
/// response record for the target.
fn findWarcResponse(archive: []const u8, pathname: []const u8, offset: usize) Fail!Response {
    var uri_buf: [MAX_REQUEST_PATH * 3 + 32]u8 = undefined;
    const uri = std.fmt.bufPrint(&uri_buf, "{s}{s}", .{ ORIGIN, pathname }) catch return fail(.too_large, path_offset);
    return try scanWarc(archive, uri, offset) orelse fail(.recipe_failed, offset);
}

/// Validates every record of the archive as `parseWarcResponses` does, and
/// returns the first response record for `uri` when one is given.
fn scanWarc(archive: []const u8, wanted_uri: ?[]const u8, offset: usize) Fail!?Response {
    var found: ?Response = null;
    var cursor: usize = 0;
    while (cursor < archive.len) {
        while (cursor < archive.len and (archive[cursor] == '\r' or archive[cursor] == '\n')) cursor += 1;
        if (cursor >= archive.len) break;
        const header_end = (std.mem.indexOfPos(u8, archive, cursor, "\r\n\r\n") orelse return fail(.recipe_failed, offset)) + 4;
        const warc_head = archive[cursor .. header_end - 4];
        if (!std.mem.startsWith(u8, warc_head, "WARC/1.1\r\n") and !std.mem.eql(u8, warc_head, "WARC/1.1")) return fail(.recipe_failed, offset);
        const length_value = headerValue(warc_head, "content-length") orelse return fail(.recipe_failed, offset);
        const length = decimal(length_value) orelse return fail(.recipe_failed, offset);
        if (length > archive.len - header_end) return fail(.recipe_failed, offset);
        const payload_end = header_end + @as(usize, @intCast(length));
        const warc_type = headerValue(warc_head, "warc-type") orelse "";
        if (std.ascii.eqlIgnoreCase(warc_type, "response")) {
            const http_end = (std.mem.indexOfPos(u8, archive, header_end, "\r\n\r\n") orelse return fail(.recipe_failed, offset)) + 4;
            if (http_end > payload_end) return fail(.recipe_failed, offset);
            const http_head = archive[header_end .. http_end - 4];
            const body = archive[http_end..payload_end];
            const declared = headerValue(http_head, "content-length") orelse return fail(.recipe_failed, offset);
            const declared_len = if (declared.len == 0) 0 else decimal(declared) orelse return fail(.recipe_failed, offset);
            if (declared_len != body.len) return fail(.recipe_failed, offset);
            const target_uri = headerValue(warc_head, "warc-target-uri") orelse "";
            const wanted = if (wanted_uri) |uri| std.mem.eql(u8, target_uri, uri) else false;
            if (found == null and wanted) {
                const first_line_end = std.mem.indexOf(u8, http_head, "\r\n") orelse http_head.len;
                var fields = std.mem.tokenizeAny(u8, http_head[0..first_line_end], " \t");
                _ = fields.next();
                const status_text = fields.next() orelse return fail(.recipe_failed, offset);
                const status = std.fmt.parseUnsigned(u16, status_text, 10) catch return fail(.recipe_failed, offset);
                var response: Response = .{ .status = status, .body = body, .block = archive[header_end..payload_end] };
                const content_type = headerValue(http_head, "content-type") orelse "";
                if (content_type.len <= response.type_buf.len) response.setType(content_type, false);
                found = response;
            }
        }
        cursor = payload_end + 4;
    }
    return found;
}

// ---------------------------------------------------------------------------
// Whole-site WARC

/// The largest whole-site archive: the size the site's `application/warc`
/// recipes accept as input.
pub const WARC_CAP: usize = 256 * MIB;
/// Holds the archive between WARC recipes. A recipe has read its input by the
/// time it finishes, so its output can overwrite the archive it was given.
var whole_site_buf: [WARC_CAP]u8 = undefined;
var archive_paths: [MAX_ROUTES + MAX_ENTRIES][]const u8 = undefined;
var cname_origin_buf: ["https://".len + 1024]u8 = undefined;

/// The Node router's `warc` without a content filter or `--host`: one record
/// per route, component and element in path order, then the
/// `application/warc` recipes once over the whole archive. Input is
/// `multipart/form-data` with only a `site` part.
fn handleWarc(input: []const u8) Fail![]const u8 {
    var parts = request.PartIterator.init(input, &input_content_type) catch return fail(.invalid_request, 0);
    var site: ?[]const u8 = null;
    while (parts.next() catch return fail(.invalid_request, parts.cursor)) |part| {
        if (!std.mem.eql(u8, part.name, "site") or site != null) return fail(.invalid_request, inputOffset(part.body));
        site = part.body;
    }
    const site_bytes = site orelse return fail(.invalid_request, 0);
    path_offset = 0;
    try loadSite(site_bytes);
    warc_origin = try cnameOrigin();

    var archive = Writer{ .bytes = &whole_site_buf };
    for (try wholeSitePaths()) |pathname| {
        const base = try baseResponse(pathname) orelse continue;
        try appendRecord(&archive, pathname, &base.response);
    }
    // appendRecord writes every payload digest, so the archive needs no
    // digest pass before the first recipe.
    var current = archive.written();
    const chain = findChain("application/warc") orelse return current;
    var media_type = TypeName{};
    media_type.set("application/warc");
    var last_offset: usize = 0;
    for (chain.steps[0..chain.count]) |step| {
        const entry = &entries[step];
        const output = try runStep(entry, current, &media_type);
        current = try applyDigests(output, &whole_site_buf, entry.header_offset);
        last_offset = entry.header_offset;
    }
    _ = try scanWarc(current, null, last_offset);
    return current;
}

/// `cnameOrigin` in the Node router: a root `CNAME` file holding one bare
/// domain makes every record `https://<domain>`. Otherwise `ORIGIN`.
fn cnameOrigin() Fail![]const u8 {
    for (entries[0..entry_count]) |entry| {
        if (!std.mem.eql(u8, entry.path, "CNAME")) continue;
        const domain = std.mem.trim(u8, entry.body, " \t\r\n\x0b\x0c");
        if (domain.len == 0 or domain.len > cname_origin_buf.len - "https://".len or
            !std.unicode.utf8ValidateSlice(domain)) return fail(.invalid_site, entry.header_offset);
        for (domain) |byte| {
            if (byte <= ' ' or std.mem.indexOfScalar(u8, "/?#@:", byte) != null) return fail(.invalid_site, entry.header_offset);
        }
        @memcpy(cname_origin_buf[0.."https://".len], "https://");
        @memcpy(cname_origin_buf["https://".len..][0..domain.len], domain);
        return cname_origin_buf[0 .. "https://".len + domain.len];
    }
    return ORIGIN;
}

/// `archivePaths` in the Node router: every canonical route path, component
/// and element, without repeats, in JavaScript string order.
fn wholeSitePaths() Fail![]const []const u8 {
    var count: usize = 0;
    for (routes[0..route_count]) |route| {
        const offset = entries[route.entry].header_offset;
        var canonical_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
        const canonical = canonicalPath(route.path, &canonical_buf) orelse return fail(.invalid_site, offset);
        if (std.mem.eql(u8, canonical, route.path)) {
            archive_paths[count] = route.path;
        } else {
            // A file such as `a%20b.txt` has a route its canonical path never
            // reaches. The Node router fails the build on it, so this does too.
            if (!resolves(canonical)) return fail(.invalid_site, offset);
            archive_paths[count] = try storeJoined(&.{canonical}, offset);
        }
        count += 1;
    }
    for (entries[0..entry_count]) |entry| {
        const joined: []const []const u8 = switch (entry.kind) {
            .component => &.{ "/", entry.path["_components/".len..] },
            .element => &.{ "/elements/", entry.path["_elements/".len..] },
            else => continue,
        };
        archive_paths[count] = try storeJoined(joined, entry.header_offset);
        count += 1;
    }
    const paths = archive_paths[0..count];
    std.mem.sort([]const u8, paths, {}, utf16LessThan);
    var unique: usize = 0;
    for (paths) |path| {
        if (unique > 0 and std.mem.eql(u8, paths[unique - 1], path)) continue;
        paths[unique] = path;
        unique += 1;
    }
    return paths[0..unique];
}

/// Whether `baseResponse` finds something at `pathname`.
fn resolves(pathname: []const u8) bool {
    if (findRoute(pathname) != null) return true;
    if (pathname.len > 1 and findPrefixedEntry("_components/", pathname[1..], .component) != null) return true;
    return std.mem.startsWith(u8, pathname, "/elements/") and
        findPrefixedEntry("_elements/", pathname["/elements/".len..], .element) != null;
}

/// Orders valid UTF-8 strings by their UTF-16 code units, as JavaScript's `<`
/// does. It differs from byte order only where a character above U+FFFF meets
/// one from U+E000 to U+FFFF.
fn utf16LessThan(_: void, a: []const u8, b: []const u8) bool {
    var a_units = Utf16Units{ .bytes = a };
    var b_units = Utf16Units{ .bytes = b };
    while (true) {
        const x = a_units.next() orelse return b_units.next() != null;
        const y = b_units.next() orelse return false;
        if (x != y) return x < y;
    }
}

const Utf16Units = struct {
    bytes: []const u8,
    index: usize = 0,
    low: ?u16 = null,

    fn next(self: *Utf16Units) ?u16 {
        if (self.low) |unit| {
            self.low = null;
            return unit;
        }
        if (self.index >= self.bytes.len) return null;
        const len = std.unicode.utf8ByteSequenceLength(self.bytes[self.index]) catch 1;
        const end = @min(self.index + len, self.bytes.len);
        const code_point: u21 = std.unicode.utf8Decode(self.bytes[self.index..end]) catch self.bytes[self.index];
        self.index = end;
        if (code_point < 0x10000) return @intCast(code_point);
        const offset = code_point - 0x10000;
        self.low = @intCast(0xdc00 + (offset & 0x3ff));
        return @intCast(0xd800 + (offset >> 10));
    }
};

// ---------------------------------------------------------------------------
// Kindred Route references in HTML

const raw_text_tags = [_][]const u8{ "script", "style", "textarea", "title", "xmp", "iframe", "noembed", "noframes", "plaintext" };
const kindred_link_relations = [_][]const u8{ "stylesheet", "manifest", "preload", "modulepreload", "prefetch" };

fn htmlSpace(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r' or byte == 0x0c;
}

fn htmlNameByte(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or byte == ':' or byte == '_' or byte == '-';
}

fn byteAt(html: []const u8, index: usize) u8 {
    return if (index < html.len) html[index] else 0;
}

fn hasUpper(value: []const u8) bool {
    for (value) |byte| if (byte >= 'A' and byte <= 'Z') return true;
    return false;
}

fn rawTextEnd(html: []const u8, tag_name: []const u8, start: usize) ?usize {
    var offset = start;
    while (offset < html.len) {
        const found = std.mem.indexOfPos(u8, html, offset, "</") orelse return null;
        if (std.mem.startsWith(u8, html[found + 2 ..], tag_name)) {
            const next = byteAt(html, found + 2 + tag_name.len);
            if (next == '>' or next == '/' or htmlSpace(next)) return found;
        }
        offset = found + 2;
    }
    return null;
}

/// `decodeHTMLAttribute` in the Node router: the five named references and
/// numeric references.
fn decodeAttribute(value: []const u8, out: []u8) ?[]const u8 {
    var len: usize = 0;
    var index: usize = 0;
    while (index < value.len) {
        if (value[index] == '&') {
            const semicolon = std.mem.indexOfScalarPos(u8, value, index + 1, ';');
            if (semicolon) |end| {
                const name = value[index + 1 .. end];
                const named: ?[]const u8 = if (std.mem.eql(u8, name, "amp")) "&" else if (std.mem.eql(u8, name, "quot")) "\"" else if (std.mem.eql(u8, name, "apos")) "'" else if (std.mem.eql(u8, name, "lt")) "<" else if (std.mem.eql(u8, name, "gt")) ">" else null;
                var replacement_buf: [4]u8 = undefined;
                var replacement: ?[]const u8 = named;
                if (replacement == null and name.len >= 2 and name[0] == '#') {
                    const hexadecimal = name[1] == 'x';
                    const digits = name[if (hexadecimal) 2 else 1..];
                    var valid = digits.len > 0;
                    var code_point: u64 = 0;
                    for (digits) |byte| {
                        const digit = if (hexadecimal) hexValue(byte) else if (std.ascii.isDigit(byte)) byte - '0' else null;
                        if (digit) |d| {
                            code_point = @min(code_point * (if (hexadecimal) @as(u64, 16) else 10) + d, 0x7fff_ffff);
                        } else valid = false;
                    }
                    if (valid) {
                        const scalar: u21 = if (code_point > 0x10ffff or (code_point >= 0xd800 and code_point <= 0xdfff)) 0xfffd else @intCast(code_point);
                        const encoded_len = std.unicode.utf8Encode(scalar, &replacement_buf) catch unreachable;
                        replacement = replacement_buf[0..encoded_len];
                    }
                }
                if (replacement) |bytes| {
                    if (len + bytes.len > out.len) return null;
                    @memcpy(out[len..][0..bytes.len], bytes);
                    len += bytes.len;
                    index = end + 1;
                    continue;
                }
            }
        }
        if (len == out.len) return null;
        out[len] = value[index];
        len += 1;
        index += 1;
    }
    return out[0..len];
}

/// Resolves an attribute URL against the page, as `new URL(reference,
/// "http://qip.local" + base)`, and returns the canonical path of a same-origin
/// reference.
fn referencePath(reference: []const u8, base_path: []const u8, out: []u8) ?[]const u8 {
    var decoded_buf: [MAX_REQUEST_PATH * 2]u8 = undefined;
    var value = decodeAttribute(reference, &decoded_buf) orelse return null;
    value = std.mem.trim(u8, value, "\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1a\x1b\x1c\x1d\x1e\x1f ");

    var cleaned_buf: [MAX_REQUEST_PATH * 2]u8 = undefined;
    var cleaned_len: usize = 0;
    for (value) |byte| {
        if (byte == '\t' or byte == '\n' or byte == '\r') continue;
        cleaned_buf[cleaned_len] = if (byte == '\\') '/' else byte;
        cleaned_len += 1;
    }
    var rest = cleaned_buf[0..cleaned_len];

    // A scheme: only plain http on qip.local is same-origin. "http:path" is
    // relative to the base, as for any special scheme that matches the base.
    var scheme_end: usize = 0;
    if (rest.len > 0 and std.ascii.isAlphabetic(rest[0])) {
        var index: usize = 1;
        while (index < rest.len and (std.ascii.isAlphanumeric(rest[index]) or rest[index] == '+' or rest[index] == '-' or rest[index] == '.')) index += 1;
        if (index < rest.len and rest[index] == ':') scheme_end = index;
    }
    if (scheme_end != 0) {
        if (!std.ascii.eqlIgnoreCase(rest[0..scheme_end], "http")) return null;
        rest = rest[scheme_end + 1 ..];
        if (!std.mem.startsWith(u8, rest, "/")) {
            // Relative, handled below.
        } else if (!std.mem.startsWith(u8, rest, "//")) {
            // "http:/path" is treated as "http://path".
            var slashes: usize = 0;
            while (slashes < rest.len and rest[slashes] == '/') slashes += 1;
            rest = rest[slashes..];
            return authorityPath(rest, out);
        }
    }
    if (std.mem.startsWith(u8, rest, "//")) {
        var slashes: usize = 0;
        while (slashes < rest.len and rest[slashes] == '/') slashes += 1;
        return authorityPath(rest[slashes..], out);
    }

    const end = std.mem.indexOfAny(u8, rest, "?#") orelse rest.len;
    const path_part = rest[0..end];
    var joined_buf: [MAX_REQUEST_PATH * 3]u8 = undefined;
    var joined: []const u8 = undefined;
    if (path_part.len == 0) {
        joined = base_path;
    } else if (path_part[0] == '/') {
        joined = path_part;
    } else {
        const directory_end = (std.mem.lastIndexOfScalar(u8, base_path, '/') orelse 0) + 1;
        if (directory_end + path_part.len > joined_buf.len) return null;
        @memcpy(joined_buf[0..directory_end], base_path[0..directory_end]);
        @memcpy(joined_buf[directory_end..][0..path_part.len], path_part);
        joined = joined_buf[0 .. directory_end + path_part.len];
    }
    var pathname_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const pathname = urlPathname(joined, &pathname_buf, false) orelse return null;
    return canonicalPath(pathname, out);
}

fn authorityPath(rest: []const u8, out: []u8) ?[]const u8 {
    const authority_end = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
    var host = rest[0..authority_end];
    if (std.mem.lastIndexOfScalar(u8, host, '@')) |at_sign| host = host[at_sign + 1 ..];
    if (std.mem.lastIndexOfScalar(u8, host, ':')) |colon| {
        const port = host[colon + 1 ..];
        if (port.len != 0 and !std.mem.eql(u8, std.mem.trimLeft(u8, port, "0"), "80")) return null;
        host = host[0..colon];
    }
    if (!std.ascii.eqlIgnoreCase(host, "qip.local")) return null;
    const after = rest[authority_end..];
    const end = std.mem.indexOfAny(u8, after, "?#") orelse after.len;
    const path_part = if (end == 0) "/" else after[0..end];
    var pathname_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const pathname = urlPathname(path_part, &pathname_buf, false) orelse return null;
    return canonicalPath(pathname, out);
}

fn addReference(reference: ?[]const u8, base_path: []const u8) Fail!void {
    const value = reference orelse return;
    if (value.len == 0 or value.len > MAX_REQUEST_PATH) return;
    var path_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const path = referencePath(value, base_path, &path_buf) orelse return;
    if (references.contains(path)) return;
    if (references.count == MAX_KINDRED_REFERENCES) return fail(.invalid_html, path_offset);
    try references.add(path);
}

const Attribute = struct { name: []const u8, value: []const u8 };

/// `htmlDependencyPaths` in the Node router: `src` attributes, and `href` on
/// `<link>` elements whose `rel` has a Kindred relation, skipping comments and
/// raw text.
fn htmlDependencyPaths(html: []const u8, base_path: []const u8) Fail!void {
    references.clear();
    var offset: usize = 0;
    while (offset < html.len) {
        const tag_start = std.mem.indexOfScalarPos(u8, html, offset, '<') orelse break;
        if (std.mem.startsWith(u8, html[tag_start..], "<!--")) {
            const comment_end = std.mem.indexOfPos(u8, html, tag_start + 4, "-->") orelse break;
            offset = comment_end + 3;
            continue;
        }
        var cursor = tag_start + 1;
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        const lead = byteAt(html, cursor);
        if (lead == '/' or lead == '!' or lead == '?') {
            const tag_end = std.mem.indexOfScalarPos(u8, html, @min(cursor + 1, html.len), '>') orelse break;
            offset = tag_end + 1;
            continue;
        }
        const name_start = cursor;
        while (cursor < html.len and htmlNameByte(html[cursor])) cursor += 1;
        if (name_start == cursor) {
            offset = tag_start + 1;
            continue;
        }
        const tag_name = html[name_start..cursor];
        if (hasUpper(tag_name)) return fail(.invalid_html, path_offset);

        var attributes: [64]Attribute = undefined;
        var attribute_count: usize = 0;
        var complete = false;
        while (cursor < html.len) {
            while (htmlSpace(byteAt(html, cursor)) or byteAt(html, cursor) == '/') cursor += 1;
            if (byteAt(html, cursor) == '>') {
                cursor += 1;
                complete = true;
                break;
            }
            const attribute_start = cursor;
            while (cursor < html.len and htmlNameByte(html[cursor])) cursor += 1;
            if (attribute_start == cursor) {
                cursor += 1;
                continue;
            }
            const attribute_name = html[attribute_start..cursor];
            if (hasUpper(attribute_name)) return fail(.invalid_html, path_offset);
            while (htmlSpace(byteAt(html, cursor))) cursor += 1;
            var value: []const u8 = "";
            if (byteAt(html, cursor) == '=') {
                cursor += 1;
                while (htmlSpace(byteAt(html, cursor))) cursor += 1;
                const quote = byteAt(html, cursor);
                if (quote == '"' or quote == '\'') {
                    cursor += 1;
                    const value_start = cursor;
                    while (cursor < html.len and html[cursor] != quote) cursor += 1;
                    if (cursor >= html.len) break;
                    value = html[value_start..cursor];
                    cursor += 1;
                } else {
                    const value_start = cursor;
                    while (cursor < html.len and !htmlSpace(html[cursor]) and html[cursor] != '>') cursor += 1;
                    value = html[value_start..cursor];
                }
            }
            const duplicate = for (attributes[0..attribute_count]) |existing| {
                if (std.mem.eql(u8, existing.name, attribute_name)) break true;
            } else false;
            if (!duplicate and attribute_count < attributes.len) {
                attributes[attribute_count] = .{ .name = attribute_name, .value = value };
                attribute_count += 1;
            }
        }
        if (!complete) break;

        var src: ?[]const u8 = null;
        var href: ?[]const u8 = null;
        var rel: ?[]const u8 = null;
        for (attributes[0..attribute_count]) |attribute| {
            if (std.mem.eql(u8, attribute.name, "src")) src = attribute.value;
            if (std.mem.eql(u8, attribute.name, "href")) href = attribute.value;
            if (std.mem.eql(u8, attribute.name, "rel")) rel = attribute.value;
        }
        try addReference(src, base_path);
        if (std.mem.eql(u8, tag_name, "link") and href != null and rel != null) {
            var kindred = false;
            var tokens = std.mem.tokenizeAny(u8, rel.?, "\t\n\x0c\r ");
            while (tokens.next()) |token| {
                for (token) |byte| {
                    const ok = (byte >= 'a' and byte <= 'z') or (byte >= '0' and byte <= '9') or byte == '-';
                    if (!ok) return fail(.invalid_html, path_offset);
                }
                for (kindred_link_relations) |relation| {
                    if (std.mem.eql(u8, token, relation)) kindred = true;
                }
            }
            if (kindred) try addReference(href, base_path);
        }

        offset = cursor;
        if (std.mem.eql(u8, tag_name, "plaintext")) break;
        const raw_text = for (raw_text_tags) |raw_tag| {
            if (std.mem.eql(u8, tag_name, raw_tag)) break true;
        } else false;
        if (raw_text) {
            offset = rawTextEnd(html, tag_name, offset) orelse break;
        }
    }
}

// ---------------------------------------------------------------------------
// Server-rendered partial updates (<?start ...?> ... <?end?>)

const MAX_PARTIAL_STEPS: usize = 32;
const MAX_STEP_SOURCES: usize = 16;
const MAX_STEP_UNIFORMS: usize = 32;
const MAX_TAG_ATTRS: usize = 64;

const UniformAttr = struct {
    key: []const u8,
    value: []const u8,
};

const StepSource = struct {
    entry: *const Entry,
    uniforms: [MAX_STEP_UNIFORMS]UniformAttr = undefined,
    uniform_count: usize = 0,
};

const PartialStep = struct {
    sources: [MAX_STEP_SOURCES]StepSource = undefined,
    source_count: usize = 0,
};

var partial_steps: [MAX_PARTIAL_STEPS]PartialStep = undefined;

fn parseIntegerUniform(comptime T: type, raw: []const u8) ?T {
    if (raw.len >= 2 and raw[0] == '0' and (raw[1] == 'x' or raw[1] == 'X')) {
        const U = std.meta.Int(.unsigned, @bitSizeOf(T));
        const bits = std.fmt.parseUnsigned(U, raw[2..], 16) catch return null;
        return @bitCast(bits);
    }
    if (raw.len > 0 and raw[0] == '-') {
        return std.fmt.parseInt(T, raw, 10) catch return null;
    }
    const U = std.meta.Int(.unsigned, @bitSizeOf(T));
    const bits = std.fmt.parseUnsigned(U, raw, 10) catch return null;
    return @bitCast(bits);
}

fn parseUniformValue(raw: []const u8, value_type: interpreter.ValType) ?interpreter.Value {
    return switch (value_type) {
        .i32 => @as(u32, @bitCast(parseIntegerUniform(i32, raw) orelse return null)),
        .i64 => @as(u64, @bitCast(parseIntegerUniform(i64, raw) orelse return null)),
        .f32 => blk: {
            const parsed = std.fmt.parseFloat(f32, raw) catch return null;
            if (!std.math.isFinite(parsed)) return null;
            break :blk @as(u32, @bitCast(parsed));
        },
        .f64 => blk: {
            const parsed = std.fmt.parseFloat(f64, raw) catch return null;
            if (!std.math.isFinite(parsed)) return null;
            break :blk @as(u64, @bitCast(parsed));
        },
        .v128 => null,
    };
}

fn applyPartialUniform(uniform: UniformAttr, offset: usize) Fail!void {
    if (!request.validUniformKey(uniform.key)) return fail(.recipe_failed, offset);
    var decoded_buf: [256]u8 = undefined;
    const decoded = decodeAttribute(uniform.value, &decoded_buf) orelse return fail(.recipe_failed, offset);
    const trimmed = std.mem.trim(u8, decoded, " \t\n\r\x0c");
    if (trimmed.len == 0) return fail(.recipe_failed, offset);

    const setter_name = request.uniformSetterName(&machine, uniform.key) orelse return fail(.recipe_failed, offset);
    const function_index = machine.functionExportIndex(setter_name) orelse return fail(.recipe_failed, offset);
    const signature = machine.functionSignature(function_index) orelse return fail(.recipe_failed, offset);
    if (signature.parameters.len != 1 or signature.result == null or signature.result.? != signature.parameters[0] or
        signature.parameters[0] == .v128)
    {
        return fail(.recipe_failed, offset);
    }
    const value = parseUniformValue(trimmed, signature.parameters[0]) orelse return fail(.recipe_failed, offset);
    if (budget_remaining == 0) return fail(.budget_exhausted, offset);
    const budget: usize = @intCast(@min(budget_remaining, std.math.maxInt(usize)));
    _ = machine.invokeScalarSetter(setter_name, value, signature.parameters[0], budget) catch |err| {
        if (err == error.InstructionBudgetExceeded) {
            budget_remaining = 0;
            return fail(.budget_exhausted, offset);
        }
        return fail(.recipe_failed, offset);
    };
    budget_remaining -|= machine.counters.instructions;
}

const ComponentRun = union(enum) {
    accepted: []const u8,
    try_next,
};

fn runComponentStep(source: *const StepSource, input: []const u8, current_type: *TypeName, allow_reject: bool) Fail!ComponentRun {
    const offset = source.entry.header_offset;
    machine.loadWithInput(source.entry.body, input) catch return fail(.recipe_failed, offset);
    _ = machine.contentContract() catch return fail(.recipe_failed, offset);

    var input_type = TypeName{};
    if (try declaredType(.input, offset, &input_type)) {
        if (current_type.len != 0 and !std.mem.eql(u8, input_type.slice(), current_type.slice())) {
            if (allow_reject) return .try_next;
            return fail(.recipe_failed, offset);
        }
    }
    var output_type = TypeName{};
    const has_output_type = try declaredType(.output, offset, &output_type);
    const clears_type = machine.hasFunctionExport("output_utf8_cap") and machine.hasFunctionExport("input_bytes_cap");

    for (source.uniforms[0..source.uniform_count]) |uniform| {
        try applyPartialUniform(uniform, offset);
    }
    if (source.uniform_count > 0) {
        machine.beginRender() catch return fail(.recipe_failed, offset);
    }

    if (budget_remaining == 0) return fail(.budget_exhausted, offset);
    machine.continueFor(@intCast(@min(budget_remaining, std.math.maxInt(usize))));
    budget_remaining -|= machine.counters.instructions;
    if (machine.status == .ready) return fail(.budget_exhausted, offset);
    const output = (machine.contentOutput() catch return fail(.recipe_failed, offset)) orelse return fail(.recipe_failed, offset);
    const bytes = switch (output) {
        .accepted => |accepted| accepted,
        .rejected => {
            if (allow_reject) return .try_next;
            return fail(.recipe_failed, offset);
        },
    };
    if (has_output_type) {
        current_type.set(output_type.slice());
    } else if (clears_type) {
        current_type.len = 0;
    }
    return .{ .accepted = bytes };
}

const DataUrlResult = struct {
    bytes: []const u8,
    media_type: TypeName,
};

fn decodeDataUrl(url: []const u8, scratch: []u8, out: []u8) ?DataUrlResult {
    if (url.len < 5 or !std.ascii.eqlIgnoreCase(url[0..5], "data:")) return null;
    const comma = std.mem.indexOfScalarPos(u8, url, 5, ',') orelse return null;
    var meta = std.mem.trim(u8, url[5..comma], " \t\n\r\x0c");
    const payload = url[comma + 1 ..];

    var is_base64 = false;
    if (std.mem.lastIndexOfScalar(u8, meta, ';')) |semi| {
        const tail = std.mem.trim(u8, meta[semi + 1 ..], " \t\n\r\x0c");
        if (std.ascii.eqlIgnoreCase(tail, "base64")) {
            is_base64 = true;
            meta = std.mem.trim(u8, meta[0..semi], " \t\n\r\x0c");
        }
    } else if (std.ascii.eqlIgnoreCase(meta, "base64")) {
        return null;
    }

    var media_type = TypeName{};
    const first_semi = std.mem.indexOfScalar(u8, meta, ';') orelse meta.len;
    const raw_mime = std.mem.trim(u8, meta[0..first_semi], " \t\n\r\x0c");
    if (raw_mime.len > 0) {
        if (raw_mime.len > MAX_TYPE) return null;
        var lowered: [MAX_TYPE]u8 = undefined;
        for (raw_mime, 0..) |byte, index| lowered[index] = std.ascii.toLower(byte);
        if (!validMediaType(lowered[0..raw_mime.len])) return null;
        media_type.set(lowered[0..raw_mime.len]);
    }

    if (is_base64) {
        var clean_len: usize = 0;
        for (payload) |byte| {
            if (htmlSpace(byte)) continue;
            if (clean_len == scratch.len) return null;
            scratch[clean_len] = byte;
            clean_len += 1;
        }
        const cleaned = scratch[0..clean_len];
        const decoded_len = std.base64.standard.Decoder.calcSizeForSlice(cleaned) catch return null;
        if (decoded_len > out.len) return null;
        std.base64.standard.Decoder.decode(out[0..decoded_len], cleaned) catch return null;
        return .{ .bytes = out[0..decoded_len], .media_type = media_type };
    }

    var out_len: usize = 0;
    var index: usize = 0;
    while (index < payload.len) {
        if (payload[index] == '%' and index + 2 < payload.len) {
            if (hexValue(payload[index + 1])) |hi| {
                if (hexValue(payload[index + 2])) |lo| {
                    if (out_len == out.len) return null;
                    out[out_len] = (hi << 4) | lo;
                    out_len += 1;
                    index += 3;
                    continue;
                }
            }
        }
        if (out_len == out.len) return null;
        out[out_len] = payload[index];
        out_len += 1;
        index += 1;
    }
    return .{ .bytes = out[0..out_len], .media_type = media_type };
}

fn resolveStaticInput(src: []const u8, base_path: []const u8) Fail!struct { bytes: []const u8, media_type: TypeName } {
    var path_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const pathname = referencePath(src, base_path, &path_buf) orelse return fail(.invalid_html, block_offset);
    var media_type = TypeName{};
    if (pathname.len > 1) {
        if (findPrefixedEntry("_components/", pathname[1..], .component)) |entry| {
            media_type.set("application/wasm");
            return .{ .bytes = entry.body, .media_type = media_type };
        }
    }
    if (std.mem.startsWith(u8, pathname, "/elements/")) {
        if (findPrefixedEntry("_elements/", pathname["/elements/".len..], .element)) |entry| {
            media_type.set("text/javascript");
            return .{ .bytes = entry.body, .media_type = media_type };
        }
    }
    const entry = findRoute(pathname) orelse return fail(.invalid_html, block_offset);
    media_type.set(sourceMime(entry.path));
    return .{ .bytes = entry.body, .media_type = media_type };
}

fn resolveComponentEntry(src: []const u8, base_path: []const u8) Fail!*const Entry {
    var path_buf: [MAX_REQUEST_PATH * 3 + 8]u8 = undefined;
    const pathname = referencePath(src, base_path, &path_buf) orelse return fail(.invalid_html, block_offset);
    if (pathname.len > 1) {
        if (findPrefixedEntry("_components/", pathname[1..], .component)) |entry| return entry;
    }
    if (findRoute(pathname)) |entry| return entry;
    return fail(.invalid_html, block_offset);
}

const ParsedTag = struct {
    name: []const u8,
    attributes: [MAX_TAG_ATTRS]Attribute = undefined,
    attribute_count: usize = 0,
    self_closing: bool = false,
    next_offset: usize = 0,

    fn get(self: *const ParsedTag, wanted: []const u8) ?[]const u8 {
        for (self.attributes[0..self.attribute_count]) |attr| {
            if (std.mem.eql(u8, attr.name, wanted)) return attr.value;
        }
        return null;
    }
};

fn parseElementTag(html: []const u8, tag_start: usize) Fail!ParsedTag {
    var cursor = tag_start + 1;
    const name_start = cursor;
    while (cursor < html.len and htmlNameByte(html[cursor])) cursor += 1;
    if (name_start == cursor) return fail(.invalid_html, block_offset);
    const tag_name = html[name_start..cursor];
    if (hasUpper(tag_name)) return fail(.invalid_html, block_offset);

    var tag: ParsedTag = .{ .name = tag_name };
    while (cursor < html.len) {
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        if (byteAt(html, cursor) == '/' and byteAt(html, cursor + 1) == '>') {
            tag.self_closing = true;
            tag.next_offset = cursor + 2;
            return tag;
        }
        if (byteAt(html, cursor) == '>') {
            tag.next_offset = cursor + 1;
            return tag;
        }
        const attr_start = cursor;
        while (cursor < html.len and htmlNameByte(html[cursor])) cursor += 1;
        if (attr_start == cursor) return fail(.invalid_html, block_offset);
        const attr_name = html[attr_start..cursor];
        if (hasUpper(attr_name)) return fail(.invalid_html, block_offset);
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        var value: []const u8 = "";
        if (byteAt(html, cursor) == '=') {
            cursor += 1;
            while (htmlSpace(byteAt(html, cursor))) cursor += 1;
            const quote = byteAt(html, cursor);
            if (quote == '"' or quote == '\'') {
                cursor += 1;
                const value_start = cursor;
                while (cursor < html.len and html[cursor] != quote) cursor += 1;
                if (cursor >= html.len) return fail(.invalid_html, block_offset);
                value = html[value_start..cursor];
                cursor += 1;
            } else {
                const value_start = cursor;
                while (cursor < html.len and !htmlSpace(html[cursor]) and html[cursor] != '>' and
                    !(html[cursor] == '/' and byteAt(html, cursor + 1) == '>'))
                {
                    cursor += 1;
                }
                value = html[value_start..cursor];
            }
        }
        for (tag.attributes[0..tag.attribute_count]) |existing| {
            if (std.mem.eql(u8, existing.name, attr_name)) return fail(.invalid_html, block_offset);
        }
        if (tag.attribute_count == tag.attributes.len) return fail(.too_large, block_offset);
        tag.attributes[tag.attribute_count] = .{ .name = attr_name, .value = value };
        tag.attribute_count += 1;
    }
    return fail(.invalid_html, block_offset);
}

const StartPi = struct {
    name: []const u8 = "",
    alt: ?[]const u8 = null,
    next_offset: usize = 0,
};

fn parseStartPi(html: []const u8, start: usize) Fail!StartPi {
    var cursor = start + "<?start".len;
    var result: StartPi = .{};
    var seen_name = false;
    var seen_alt = false;
    while (cursor < html.len) {
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        if (byteAt(html, cursor) == '?' and byteAt(html, cursor + 1) == '>') {
            // The name identifies the block, as in Declarative Partial Updates.
            if (!seen_name or result.name.len == 0) return fail(.invalid_html, block_offset);
            result.next_offset = cursor + 2;
            return result;
        }
        const attr_start = cursor;
        while (cursor < html.len and htmlNameByte(html[cursor])) cursor += 1;
        if (attr_start == cursor) return fail(.invalid_html, block_offset);
        const attr_name = html[attr_start..cursor];
        if (hasUpper(attr_name)) return fail(.invalid_html, block_offset);
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        var value: []const u8 = "";
        if (byteAt(html, cursor) == '=') {
            cursor += 1;
            while (htmlSpace(byteAt(html, cursor))) cursor += 1;
            const quote = byteAt(html, cursor);
            if (quote == '"' or quote == '\'') {
                cursor += 1;
                const value_start = cursor;
                while (cursor < html.len and html[cursor] != quote) cursor += 1;
                if (cursor >= html.len) return fail(.invalid_html, block_offset);
                value = html[value_start..cursor];
                cursor += 1;
            } else {
                const value_start = cursor;
                while (cursor < html.len and !htmlSpace(html[cursor]) and
                    !(html[cursor] == '?' and byteAt(html, cursor + 1) == '>'))
                {
                    cursor += 1;
                }
                value = html[value_start..cursor];
            }
        }
        if (std.mem.eql(u8, attr_name, "name")) {
            if (seen_name) return fail(.invalid_html, block_offset);
            seen_name = true;
            result.name = value;
        } else if (std.mem.eql(u8, attr_name, "alt")) {
            if (seen_alt) return fail(.invalid_html, block_offset);
            seen_alt = true;
            result.alt = value;
        } else {
            return fail(.invalid_html, block_offset);
        }
    }
    return fail(.invalid_html, block_offset);
}

fn isStartPiAt(html: []const u8, pos: usize) bool {
    if (!std.mem.startsWith(u8, html[pos..], "<?start")) return false;
    const after = byteAt(html, pos + "<?start".len);
    return htmlSpace(after) or (after == '?' and byteAt(html, pos + "<?start".len + 1) == '>');
}

fn endPiLenAt(html: []const u8, pos: usize) ?usize {
    if (!std.mem.startsWith(u8, html[pos..], "<?end")) return null;
    var cursor = pos + "<?end".len;
    while (htmlSpace(byteAt(html, cursor))) cursor += 1;
    if (byteAt(html, cursor) == '?' and byteAt(html, cursor + 1) == '>') {
        return cursor + 2 - pos;
    }
    return null;
}

const EndPiSpan = struct {
    end_start: usize,
    end_after: usize,
};

/// Returns the offset just past the tag whose name ends at `start`, following
/// the HTML tokenizer: a quote only opens a value right after `=`, so an
/// apostrophe elsewhere does not swallow later markup. An unterminated tag
/// runs to the end of `html`.
fn skipTagRest(html: []const u8, start: usize) usize {
    var cursor = start;
    while (cursor < html.len) {
        const byte = html[cursor];
        if (byte == '>') return cursor + 1;
        cursor += 1;
        if (byte != '=') continue;
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        const quote = byteAt(html, cursor);
        if (quote == '"' or quote == '\'') {
            const close = std.mem.indexOfScalarPos(u8, html, cursor + 1, quote) orelse return html.len;
            cursor = close + 1;
        }
    }
    return html.len;
}

/// HTML only opens a tag when `<` is directly followed by a letter, or `</` by
/// a letter. Anything else, such as `a < b`, is text.
fn tagNameStart(html: []const u8, lt: usize) ?usize {
    if (std.ascii.isAlphabetic(byteAt(html, lt + 1))) return lt + 1;
    if (byteAt(html, lt + 1) == '/' and std.ascii.isAlphabetic(byteAt(html, lt + 2))) return lt + 2;
    return null;
}

fn findMatchingEndPi(html: []const u8, start: usize) Fail!EndPiSpan {
    var cursor = start;
    while (cursor < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, cursor, '<') orelse return fail(.invalid_html, block_offset);
        if (std.mem.startsWith(u8, html[lt..], "<!--")) {
            const comment_end = std.mem.indexOfPos(u8, html, lt + 4, "-->") orelse return fail(.invalid_html, block_offset);
            cursor = comment_end + 3;
            continue;
        }
        if (endPiLenAt(html, lt)) |end_len| {
            return .{ .end_start = lt, .end_after = lt + end_len };
        }
        if (isStartPiAt(html, lt)) return fail(.invalid_html, block_offset);
        if (tagNameStart(html, lt)) |name_start| {
            var name_end = name_start;
            while (name_end < html.len and htmlNameByte(html[name_end])) name_end += 1;
            cursor = skipTagRest(html, name_end);
        } else {
            cursor = lt + 1;
        }
    }
    return fail(.invalid_html, block_offset);
}

fn skipWhitespaceAndComments(html: []const u8, start: usize) Fail!usize {
    var cursor = start;
    while (cursor < html.len) {
        while (htmlSpace(byteAt(html, cursor))) cursor += 1;
        if (std.mem.startsWith(u8, html[cursor..], "<!--")) {
            const comment_end = std.mem.indexOfPos(u8, html, cursor + 4, "-->") orelse return fail(.invalid_html, block_offset);
            cursor = comment_end + 3;
            continue;
        }
        break;
    }
    return cursor;
}

fn consumeClosingTag(html: []const u8, start: usize, tag_name: []const u8) ?usize {
    if (!std.mem.startsWith(u8, html[start..], "</")) return null;
    const after_slash = start + 2;
    if (!std.mem.startsWith(u8, html[after_slash..], tag_name)) return null;
    var cursor = after_slash + tag_name.len;
    if (cursor < html.len and htmlNameByte(html[cursor])) return null;
    while (htmlSpace(byteAt(html, cursor))) cursor += 1;
    if (byteAt(html, cursor) != '>') return null;
    return cursor + 1;
}

fn collectUniforms(tag: *const ParsedTag, dest: *[MAX_STEP_UNIFORMS]UniformAttr, count: *usize) Fail!void {
    const prefix = "data-uniform-";
    for (tag.attributes[0..tag.attribute_count]) |attr| {
        if (!std.mem.startsWith(u8, attr.name, prefix)) continue;
        const key = attr.name[prefix.len..];
        if (key.len == 0) return fail(.invalid_html, block_offset);
        // Override existing default with the same key if present.
        var replaced = false;
        for (dest[0..count.*]) |*existing| {
            if (std.mem.eql(u8, existing.key, key)) {
                existing.value = attr.value;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            if (count.* == MAX_STEP_UNIFORMS) return fail(.too_large, block_offset);
            dest[count.*] = .{ .key = key, .value = attr.value };
            count.* += 1;
        }
    }
}

fn writeEscapedHtmlText(out: *Writer, bytes: []const u8) Fail!void {
    var start: usize = 0;
    for (bytes, 0..) |byte, index| {
        const replacement: ?[]const u8 = switch (byte) {
            '&' => "&amp;",
            '<' => "&lt;",
            '>' => "&gt;",
            else => null,
        };
        if (replacement) |escaped| {
            try out.write(bytes[start..index]);
            try out.write(escaped);
            start = index + 1;
        }
    }
    try out.write(bytes[start..]);
}

fn writeEscapedHtmlAttr(out: *Writer, bytes: []const u8) Fail!void {
    var start: usize = 0;
    for (bytes, 0..) |byte, index| {
        const replacement: ?[]const u8 = switch (byte) {
            '&' => "&amp;",
            '<' => "&lt;",
            '>' => "&gt;",
            '"' => "&quot;",
            else => null,
        };
        if (replacement) |escaped| {
            try out.write(bytes[start..index]);
            try out.write(escaped);
            start = index + 1;
        }
    }
    try out.write(bytes[start..]);
}

fn renderPartialBlock(inner: []const u8, base_path: []const u8, alt_raw: ?[]const u8, out: *Writer) Fail!void {
    var has_input = false;
    var initial_bytes: []const u8 = "";
    var current_type = TypeName{};
    var step_count: usize = 0;

    var cursor: usize = 0;
    while (true) {
        cursor = try skipWhitespaceAndComments(inner, cursor);
        if (cursor >= inner.len) break;
        if (inner[cursor] != '<') return fail(.invalid_html, block_offset);
        const tag = try parseElementTag(inner, cursor);
        cursor = tag.next_offset;

        if (std.mem.eql(u8, tag.name, "qip-input")) {
            if (has_input) return fail(.invalid_html, block_offset);
            has_input = true;
            for (tag.attributes[0..tag.attribute_count]) |attr| {
                if (!std.mem.eql(u8, attr.name, "src") and !std.mem.eql(u8, attr.name, "type") and !std.mem.eql(u8, attr.name, "name")) {
                    return fail(.invalid_html, block_offset);
                }
            }
            const explicit_type = tag.get("type");
            if (explicit_type) |t| {
                if (!validMediaType(t)) return fail(.invalid_html, block_offset);
            }
            if (tag.get("src")) |src_attr| {
                // Decode HTML attribute entities into buf_b (free during parsing) to check data: URLs.
                const decoded_src = decodeAttribute(src_attr, &buf_b) orelse return fail(.too_large, block_offset);
                const trimmed_src = std.mem.trim(u8, decoded_src, " \t\n\r\x0c");
                if (trimmed_src.len >= 5 and std.ascii.eqlIgnoreCase(trimmed_src[0..5], "data:")) {
                    // Use the tail of buf_b after decoded_src as scratch for base64 whitespace stripping.
                    const scratch = buf_b[decoded_src.len..];
                    const data_res = decodeDataUrl(trimmed_src, scratch, &buf_a) orelse return fail(.invalid_html, block_offset);
                    initial_bytes = data_res.bytes;
                    current_type = data_res.media_type;
                } else {
                    const resolved = try resolveStaticInput(src_attr, base_path);
                    initial_bytes = resolved.bytes;
                    current_type = resolved.media_type;
                }
                if (explicit_type) |t| current_type.set(t);
                if (!tag.self_closing) {
                    const after_ws = try skipWhitespaceAndComments(inner, cursor);
                    if (consumeClosingTag(inner, after_ws, "qip-input")) |after_close| {
                        cursor = after_close;
                    }
                }
            } else {
                if (!tag.self_closing) {
                    const close_pos = std.mem.indexOfPos(u8, inner, cursor, "</qip-input") orelse return fail(.invalid_html, block_offset);
                    const after_close = consumeClosingTag(inner, close_pos, "qip-input") orelse return fail(.invalid_html, block_offset);
                    const raw_text = inner[cursor..close_pos];
                    initial_bytes = decodeAttribute(raw_text, &buf_a) orelse return fail(.too_large, block_offset);
                    cursor = after_close;
                }
                if (explicit_type) |t| current_type.set(t);
            }
        } else if (std.mem.eql(u8, tag.name, "input")) {
            if (has_input) return fail(.invalid_html, block_offset);
            has_input = true;
            const input_name = tag.get("name") orelse return fail(.invalid_html, block_offset);
            if (!std.mem.eql(u8, input_name, "input")) return fail(.invalid_html, block_offset);
            if (tag.get("type")) |input_type| {
                if (!std.mem.eql(u8, input_type, "hidden") and !std.mem.eql(u8, input_type, "text")) {
                    return fail(.invalid_html, block_offset);
                }
            }
            if (tag.get("data-type")) |t| {
                if (!validMediaType(t)) return fail(.invalid_html, block_offset);
                current_type.set(t);
            }
            if (tag.get("value")) |val| {
                initial_bytes = decodeAttribute(val, &buf_a) orelse return fail(.too_large, block_offset);
            }
        } else if (std.mem.eql(u8, tag.name, "qip-step")) {
            if (step_count == MAX_PARTIAL_STEPS) return fail(.too_large, block_offset);
            var step = &partial_steps[step_count];
            step.source_count = 0;

            if (tag.get("type")) |step_type| {
                if (!std.mem.eql(u8, step_type, "application/wasm")) return fail(.invalid_html, block_offset);
            }
            var default_uniforms: [MAX_STEP_UNIFORMS]UniformAttr = undefined;
            var default_uniform_count: usize = 0;
            try collectUniforms(&tag, &default_uniforms, &default_uniform_count);

            if (tag.get("src")) |step_src| {
                const entry = try resolveComponentEntry(step_src, base_path);
                step.sources[0] = .{ .entry = entry, .uniform_count = default_uniform_count };
                @memcpy(step.sources[0].uniforms[0..default_uniform_count], default_uniforms[0..default_uniform_count]);
                step.source_count = 1;
                if (!tag.self_closing) {
                    const after_ws = try skipWhitespaceAndComments(inner, cursor);
                    if (consumeClosingTag(inner, after_ws, "qip-step")) |after_close| {
                        cursor = after_close;
                    }
                }
            } else {
                if (tag.self_closing) return fail(.invalid_html, block_offset);
                while (true) {
                    cursor = try skipWhitespaceAndComments(inner, cursor);
                    if (cursor >= inner.len) return fail(.invalid_html, block_offset);
                    if (consumeClosingTag(inner, cursor, "qip-step")) |after_close| {
                        cursor = after_close;
                        break;
                    }
                    if (inner[cursor] != '<') return fail(.invalid_html, block_offset);
                    const child = try parseElementTag(inner, cursor);
                    cursor = child.next_offset;
                    if (!std.mem.eql(u8, child.name, "source")) return fail(.invalid_html, block_offset);
                    if (child.get("type")) |src_type| {
                        if (!std.mem.eql(u8, src_type, "application/wasm")) return fail(.invalid_html, block_offset);
                    }
                    const child_src = child.get("src") orelse return fail(.invalid_html, block_offset);
                    if (step.source_count == MAX_STEP_SOURCES) return fail(.too_large, block_offset);
                    const entry = try resolveComponentEntry(child_src, base_path);
                    var src_entry = &step.sources[step.source_count];
                    src_entry.* = .{ .entry = entry, .uniform_count = default_uniform_count };
                    @memcpy(src_entry.uniforms[0..default_uniform_count], default_uniforms[0..default_uniform_count]);
                    try collectUniforms(&child, &src_entry.uniforms, &src_entry.uniform_count);
                    step.source_count += 1;
                }
                if (step.source_count == 0) return fail(.invalid_html, block_offset);
            }
            step_count += 1;
        } else {
            return fail(.invalid_html, block_offset);
        }
    }

    if (step_count == 0) return fail(.invalid_html, block_offset);

    // Run each step natively in `machine`. Step 0 writes to `buf_b` so any
    // decoded input living in `buf_a` is never clobbered while step 0 reads it.
    var current = initial_bytes;
    var last_offset = block_offset;
    for (partial_steps[0..step_count], 0..) |*step, index| {
        const destination: []u8 = if (index % 2 == 0) &buf_b else &buf_a;
        const allow_reject = step.source_count > 1;
        var accepted: ?[]const u8 = null;
        for (step.sources[0..step.source_count]) |*source| {
            last_offset = source.entry.header_offset;
            switch (try runComponentStep(source, current, &current_type, allow_reject)) {
                .accepted => |bytes| {
                    accepted = bytes;
                    break;
                },
                .try_next => continue,
            }
        }
        const output = accepted orelse return fail(.recipe_failed, last_offset);
        current = try copyInto(destination, output, last_offset);
    }

    // Splice final output into HTML according to its media type.
    const media_type = current_type.slice();
    const is_image = std.mem.startsWith(u8, media_type, "image/");
    // `alt` only describes an image, so on any other output it is a mistake.
    if (alt_raw != null and !is_image) return fail(.invalid_html, block_offset);
    if (std.mem.eql(u8, media_type, "text/html")) {
        if (!std.unicode.utf8ValidateSlice(current)) return fail(.recipe_failed, last_offset);
        try out.write(current);
    } else if (is_image) {
        try out.write("<img src=\"data:");
        try out.write(media_type);
        try out.write(";base64,");
        const encoded_len = std.base64.standard.Encoder.calcSize(current.len);
        if (encoded_len > out.bytes.len - out.len) return fail(.too_large, last_offset);
        _ = std.base64.standard.Encoder.encode(out.bytes[out.len..][0..encoded_len], current);
        out.len += encoded_len;
        try out.write("\"");
        if (alt_raw) |raw_alt| {
            var alt_buf: [MAX_REQUEST_PATH]u8 = undefined;
            const decoded_alt = decodeAttribute(raw_alt, &alt_buf) orelse return fail(.too_large, block_offset);
            try out.write(" alt=\"");
            try writeEscapedHtmlAttr(out, decoded_alt);
            try out.write("\"");
        }
        try out.write(">");
    } else {
        if (!std.unicode.utf8ValidateSlice(current)) return fail(.recipe_failed, last_offset);
        try writeEscapedHtmlText(out, current);
    }
}

/// Offset reported for a failure in the block being rendered: where its
/// `<?start` appears in the page's source file, or the `:path` part when the
/// block is not written verbatim in the source.
var block_offset: usize = 0;

const MAX_PARTIAL_BLOCKS: usize = 256;

/// Replaces every `<?start ...?>...<?end?>` server-render block in an HTML
/// document before the `application/warc` layer runs. `source` is the file the
/// page was rendered from, used to locate failures. Returns `html` directly
/// when no block or stray `<?end?>` is present, or a slice inside
/// `partial_out_buf`.
fn renderPartialUpdates(html: []const u8, source: []const u8, base_path: []const u8) Fail![]const u8 {
    if (std.mem.indexOf(u8, html, "<?start") == null and std.mem.indexOf(u8, html, "<?end") == null) return html;

    block_offset = path_offset;
    defer block_offset = path_offset;
    const src = try copyInto(&partial_src_buf, html, path_offset);
    var out = Writer{ .bytes = &partial_out_buf };
    var copied: usize = 0;
    var offset: usize = 0;
    var names: [MAX_PARTIAL_BLOCKS][]const u8 = undefined;
    var name_count: usize = 0;
    var source_cursor: usize = 0;

    while (offset < src.len) {
        const tag_start = std.mem.indexOfScalarPos(u8, src, offset, '<') orelse break;
        if (std.mem.startsWith(u8, src[tag_start..], "<!--")) {
            const comment_end = std.mem.indexOfPos(u8, src, tag_start + 4, "-->") orelse break;
            offset = comment_end + 3;
            continue;
        }
        if (isStartPiAt(src, tag_start) or endPiLenAt(src, tag_start) != null) {
            block_offset = sourceOffset(source, src[tag_start..], &source_cursor);
            // An `<?end?>` here has no `<?start`; leaving it would pass a
            // mistake through silently.
            if (!isStartPiAt(src, tag_start)) return fail(.invalid_html, block_offset);
            const start_pi = try parseStartPi(src, tag_start);
            for (names[0..name_count]) |name| {
                if (std.mem.eql(u8, name, start_pi.name)) return fail(.invalid_html, block_offset);
            }
            if (name_count == names.len) return fail(.too_large, block_offset);
            names[name_count] = start_pi.name;
            name_count += 1;
            const end_span = try findMatchingEndPi(src, start_pi.next_offset);
            const block_start_offset = block_offset;
            // Move the source cursor past this block's own `<?end?>`.
            _ = sourceOffset(source, src[end_span.end_start..], &source_cursor);
            block_offset = block_start_offset;
            try out.write(src[copied..tag_start]);
            try renderPartialBlock(src[start_pi.next_offset..end_span.end_start], base_path, start_pi.alt, &out);
            block_offset = path_offset;
            copied = end_span.end_after;
            offset = end_span.end_after;
            continue;
        }
        const lead = byteAt(src, tag_start + 1);
        if (lead == '!' or lead == '?') {
            const tag_end = std.mem.indexOfScalarPos(u8, src, tag_start + 1, '>') orelse break;
            offset = tag_end + 1;
            continue;
        }
        const name_start = tagNameStart(src, tag_start) orelse {
            offset = tag_start + 1;
            continue;
        };
        var cursor = name_start;
        while (cursor < src.len and htmlNameByte(src[cursor])) cursor += 1;
        const tag_name = src[name_start..cursor];
        offset = skipTagRest(src, cursor);
        if (lead == '/') continue;
        if (std.mem.eql(u8, tag_name, "plaintext")) break;
        const raw_text = for (raw_text_tags) |raw_tag| {
            if (std.mem.eql(u8, tag_name, raw_tag)) break true;
        } else false;
        if (raw_text) {
            offset = rawTextEnd(src, tag_name, offset) orelse break;
        }
    }

    try out.write(src[copied..]);
    return out.written();
}

/// Input offset of the processing instruction at the start of `html` in
/// `source`, the page's file in the site. Blocks appear in the source in
/// the same order as in the page, so the search resumes at `cursor`. Falls
/// back to the `:path` part when the source doesn't contain it verbatim.
fn sourceOffset(source: []const u8, html: []const u8, cursor: *usize) usize {
    const close = std.mem.indexOf(u8, html, "?>") orelse return path_offset;
    const base = inputOffset(source);
    if (base == 0) return path_offset;
    const found = std.mem.indexOfPos(u8, source, cursor.*, html[0 .. close + 2]) orelse return path_offset;
    cursor.* = found + close + 2;
    return base + found;
}

// ---------------------------------------------------------------------------
// Tests

test "canonical path and URL pathname" {
    var a: [256]u8 = undefined;
    var b: [256]u8 = undefined;
    try std.testing.expectEqualStrings("/docs/", urlPathname("/docs/", &a, true).?);
    try std.testing.expectEqualStrings("/docs", canonicalPath("/docs/", &b).?);
    try std.testing.expectEqualStrings("/", urlPathname("/a/..", &a, true).?);
    try std.testing.expectEqualStrings("/a%20b", urlPathname("/a b", &a, true).?);
    try std.testing.expectEqualStrings("/a b", canonicalPath("/a%20b", &b).?);
    try std.testing.expectEqualStrings("/a%2Fb", canonicalPath("/a%2Fb", &b).?);
    try std.testing.expect(canonicalPath("/%zz", &b) == null);
    try std.testing.expect(canonicalPath("/%C3", &b) == null);
    try std.testing.expectEqualStrings("/é", canonicalPath("/%C3%A9", &b).?);
}

test "reference paths resolve like URL" {
    var out: [256]u8 = undefined;
    try std.testing.expectEqualStrings("/docs/logo.png", referencePath("logo.png?v=1", "/docs/router", &out).?);
    try std.testing.expectEqualStrings("/logo.png", referencePath("../logo.png", "/docs/router", &out).?);
    try std.testing.expectEqualStrings("/a&b.png", referencePath("/a&amp;b.png", "/", &out).?);
    try std.testing.expectEqualStrings("/x.js", referencePath("http://qip.local/x.js", "/", &out).?);
    try std.testing.expect(referencePath("https://qip.local/x.js", "/", &out) == null);
    try std.testing.expect(referencePath("//example.com/x.js", "/", &out) == null);
    try std.testing.expect(referencePath("data:image/png;base64,AAAA", "/", &out) == null);
    try std.testing.expectEqualStrings("/docs/router", referencePath("#top", "/docs/router", &out).?);
}

test "extname matches Node" {
    try std.testing.expectEqualStrings(".md", extname("docs/router.md"));
    try std.testing.expectEqualStrings("", extname("docs/.gitignore"));
    try std.testing.expectEqualStrings("", extname("docs/README"));
    try std.testing.expectEqualStrings(".gz", extname("a.tar.gz"));
}

test "digest values in hex, base32 and base64" {
    var sum: [32]u8 = undefined;
    Sha256.hash("hello", &sum, .{});
    try std.testing.expect(digestValueMatches("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824", &sum));
    try std.testing.expect(digestValueMatches("2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824", &sum));
    try std.testing.expect(digestValueMatches("LPJNul+wow4m6DsqxbninhsWHlwfp0JecwQzYpOLmCQ=", &sum));
    try std.testing.expect(!digestValueMatches("0000000000000000000000000000000000000000000000000000000000000000", &sum));
}

test "decodeDataUrl handles plain, percent-encoded, and base64 inputs" {
    var scratch: [256]u8 = undefined;
    var out: [256]u8 = undefined;

    const plain = decodeDataUrl("data:text/plain,hello%20world", &scratch, &out).?;
    try std.testing.expectEqualStrings("hello world", plain.bytes);
    try std.testing.expectEqualStrings("text/plain", plain.media_type.slice());

    const b64 = decodeDataUrl("data:text/csv;charset=utf-8;base64,YSxi\nCjEsMg==", &scratch, &out).?;
    try std.testing.expectEqualStrings("a,b\n1,2", b64.bytes);
    try std.testing.expectEqualStrings("text/csv", b64.media_type.slice());

    const untyped = decodeDataUrl("data:,hi", &scratch, &out).?;
    try std.testing.expectEqualStrings("hi", untyped.bytes);
    try std.testing.expectEqualStrings("", untyped.media_type.slice());

    try std.testing.expect(decodeDataUrl("https://example.com", &scratch, &out) == null);
    try std.testing.expect(decodeDataUrl("data:text/plain;base64,!!!", &scratch, &out) == null);
}

test "parseUniformValue handles decimal, negative, hex, and floats" {
    try std.testing.expectEqual(@as(interpreter.Value, 42), parseUniformValue("42", .i32).?);
    try std.testing.expectEqual(@as(interpreter.Value, 0x2563ebff), parseUniformValue("0x2563ebff", .i32).?);
    try std.testing.expectEqual(@as(interpreter.Value, @as(u32, @bitCast(@as(i32, -5)))), parseUniformValue("-5", .i32).?);
    try std.testing.expectEqual(@as(interpreter.Value, @as(u64, @bitCast(@as(i64, -9)))), parseUniformValue("-9", .i64).?);
    try std.testing.expectEqual(@as(interpreter.Value, @as(u32, @bitCast(@as(f32, 2.5)))), parseUniformValue("2.5", .f32).?);
    try std.testing.expect(parseUniformValue("nan", .f32) == null);
    try std.testing.expect(parseUniformValue("inf", .f64) == null);
}

test "parseStartPi and findMatchingEndPi" {
    const html = "<?start name=\"chart\" alt=\"Sales &amp; Growth\"?><qip-step src=\"/a.wasm\"></qip-step><?end?>";
    const start_pi = try parseStartPi(html, 0);
    try std.testing.expectEqualStrings("Sales &amp; Growth", start_pi.alt.?);
    const span = try findMatchingEndPi(html, start_pi.next_offset);
    try std.testing.expectEqualStrings("<qip-step src=\"/a.wasm\"></qip-step>", html[start_pi.next_offset..span.end_start]);
    try std.testing.expectEqual(html.len, span.end_after);
    try std.testing.expectEqualStrings("chart", start_pi.name);

    try std.testing.expectError(error.Rejected, parseStartPi("<?start?>", 0));
    try std.testing.expectError(error.Rejected, parseStartPi("<?start name=\"\"?>", 0));

    // Text `<` and apostrophes outside attribute values don't hide the end.
    const text = "<qip-input>a < b's</qip-input><p class=x>it's</p><?end?>'";
    try std.testing.expectEqual(std.mem.indexOf(u8, text, "<?end?>").?, (try findMatchingEndPi(text, 0)).end_start);
    // A quote opens a value only after `=`.
    const quoted = "<a title='<?end?>'>x</a><?end?>";
    try std.testing.expectEqual(std.mem.lastIndexOf(u8, quoted, "<?end?>").?, (try findMatchingEndPi(quoted, 0)).end_start);
}

test "HTML text and attribute escaping" {
    var buf: [128]u8 = undefined;
    var out = Writer{ .bytes = &buf };
    try writeEscapedHtmlText(&out, "<a & \"b\">");
    try std.testing.expectEqualStrings("&lt;a &amp; \"b\"&gt;", out.written());

    var attr_out = Writer{ .bytes = &buf };
    try writeEscapedHtmlAttr(&attr_out, "<a & \"b\">");
    try std.testing.expectEqualStrings("&lt;a &amp; &quot;b&quot;&gt;", attr_out.written());
}

test "JavaScript string order for whole-site paths" {
    try std.testing.expect(utf16LessThan({}, "/a", "/b"));
    try std.testing.expect(utf16LessThan({}, "/a", "/a/b"));
    try std.testing.expect(!utf16LessThan({}, "/a", "/a"));
    // U+1F600 is a surrogate pair (D83D DE00), which sorts before U+FF21.
    try std.testing.expect(utf16LessThan({}, "/\u{1F600}", "/\u{FF21}"));
    try std.testing.expect(!utf16LessThan({}, "/\u{FF21}", "/\u{1F600}"));
    try std.testing.expect(std.mem.order(u8, "/\u{FF21}", "/\u{1F600}") == .lt);
}

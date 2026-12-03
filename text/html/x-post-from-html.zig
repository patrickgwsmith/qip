//! `x-post-from-html` reads the HTML page that x.com serves for one post and
//! writes that post as compact JSON. It is the first stage of rendering an X
//! post without a browser: fetch the page with `curl`, extract the post here,
//! then lay it out in a later component.
//!
//! ```sh
//! curl -sL https://x.com/NASA/status/2119833829389041896 |
//!   npx qipdo qip.dev text/html/x-post-from-html.wasm
//! ```
//!
//! x.com renders the post data into the page as a JavaScript string literal.
//! The literal holds the GraphQL response
//! `{"data":{"tweet_result_by_rest_id":...}}` as JSON text. The component finds
//! the first such literal, decodes its JavaScript escapes, and reads the post
//! from the JSON. It does not parse the HTML structure or run any script.
//!
//! Output has this shape. Fields that the page does not contain are `null`.
//!
//! ```json
//! {"id":"2119833829389041896",
//!  "url":"https://x.com/NASA/status/2119833829389041896",
//!  "created_at_ms":1794242744000,"lang":"en",
//!  "text":"The weekend ends. ...","display_text_range":[0,90],
//!  "author":{"id":"11348282","name":"NASA","screen_name":"NASA",
//!   "avatar_url":"https://pbs.twimg.com/.../0ZxKlEKB_normal.jpg",
//!   "profile_image_shape":"Square","is_blue_verified":true,
//!   "verified_type":"Government"},
//!  "counts":{"replies":115,"reposts":410,"quotes":27,"likes":2926,
//!   "bookmarks":190,"views":1119698},
//!  "media":[{"type":"video","url":"https://pbs.twimg.com/...jpg",
//!   "width":3840,"height":2160,"indices":[91,114]}],
//!  "urls":[{"url":"https://t.co/xULTGY6VhH",
//!   "expanded_url":"https://hackertube.org/","display_url":"hackertube.org"}],
//!  "quote":null,
//!  "poll":null,
//!  "card":null}
//! ```
//!
//! String values are copied from the page's JSON without decoding, so `text`
//! keeps X's own escapes. For a long post, `text` is the whole note, as x.com
//! shows it on the post's own page; its `display_text_range` and media
//! `indices` are `null`, and `urls` are the note's links. `media` lists at most four items, the most a post
//! can have. A video or GIF item's `url` is its poster image, and `indices`
//! is the range of the item's `t.co` link in `text`, which X hides. `urls` lists up
//! to 16 of the post's `t.co` links with X's expanded and display forms.
//!
//! `quote` is the quoted post, one level deep, in the same shape without
//! `lang`, `counts`, `urls`, `quote`, `poll` or `card`. A quote that is deleted,
//! withheld, or missing a required field is `null`.
//!
//! `poll` is a text poll, or `null`:
//!
//! ```json
//! {"choices":[{"label":"Software quality","count":1441},
//!   {"label":"Iteration speed","count":1212}],
//!  "final":true,"ends_at":"2025-05-22T02:52:08Z","duration_minutes":1440}
//! ```
//!
//! A choice's `count` is `null` when the page has no count for it.
//!
//! `card` is a link card, or `null`. `type` is `summary_large_image` or
//! `summary`, and `url` is the `t.co` link it belongs to:
//!
//! ```json
//! {"type":"summary_large_image","url":"https://t.co/bGs1ta1do3",
//!  "title":"Security release on Tuesday, November 3, 2026",
//!  "description":"Better Auth v1.7.16 and ...","domain":"better-auth.com",
//!  "image":{"url":"https://pbs.twimg.com/card_img/...&name=800x419",
//!   "width":800,"height":419}}
//! ```
//!
//! The component rejects a page with a failure detail of
//! `input_offset * 4 + mode`:
//!
//! - mode 0, no post data: the page has no post literal. The offset is the
//!   input size. Pages for deleted or protected posts, and the reduced page
//!   that x.com sends to crawler user agents, end here.
//! - mode 1, malformed: the literal or its JSON cannot be read.
//! - mode 2, unavailable: the response names a tombstone or another
//!   non-post result.
//! - mode 3, missing field: the post has no ID, text, or valid author handle.
//!
//! For modes 1 to 3 the offset is the literal's opening quote.
//!
//! The extractor reads only the post the page is about and its quote, not the
//! reply thread. x.com can
//! change its page format at any time; the test fixture in
//! `test/fixtures/x-post-from-html/` records the format this reads.

const std = @import("std");

const INPUT_CAP: usize = 1024 * 1024;
const PAYLOAD_CAP: usize = INPUT_CAP;
const MEDIA_MAX: usize = 4;
const URLS_MAX: usize = 16;
// Every output string is a distinct slice of the payload, except the handles
// and IDs, which also appear in `url`. Both are length-checked, so the fixed
// keys, the repeated handles and IDs, and the keys of the bounded media, link
// and poll lists fit in the extra 64 KiB.
const OUTPUT_CAP: usize = PAYLOAD_CAP + 64 * 1024;
const ID_MAX: usize = 20;
const SCREEN_NAME_MAX: usize = 50;
const FAILURE_MODES: u32 = 4;

const INPUT_CONTENT_TYPE = "text/html";
const OUTPUT_CONTENT_TYPE = "application/json";

const NEEDLE = "{\\\"data\\\":{\\\"tweet_result_by_rest_id\\\":";

var input_buf: [INPUT_CAP]u8 = undefined;
var payload_buf: [PAYLOAD_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const Failure = enum(u32) {
    no_post = 0,
    malformed = 1,
    unavailable = 2,
    missing_field = 3,
};

const ExtractError = error{ Malformed, Unavailable, MissingField, OutputOverflow };

const Outcome = union(enum) {
    ok: usize,
    failed: struct { offset: usize, mode: Failure },
};

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&input_buf));
}

export fn input_utf8_cap() u32 {
    return INPUT_CAP;
}

export fn output_utf8_cap() u32 {
    return OUTPUT_CAP;
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(INPUT_CONTENT_TYPE.ptr));
}

export fn input_content_type_size() u32 {
    return INPUT_CONTENT_TYPE.len;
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

export fn render(input_size: u32) packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
} {
    if (input_size > INPUT_CAP) @trap();
    return switch (extract(input_buf[0..input_size], &payload_buf, &output_buf)) {
        .ok => |len| .{
            .output_size_or_failure = @intCast(len),
            .output_ptr = @intCast(@intFromPtr(&output_buf)),
            .failed = 0,
        },
        .failed => |f| .{
            .output_size_or_failure = @intCast(f.offset * FAILURE_MODES + @intFromEnum(f.mode)),
            .output_ptr = 0,
            .failed = 1,
        },
    };
}

fn extract(html: []const u8, payload: []u8, output: []u8) Outcome {
    const needle_at = std.mem.indexOf(u8, html, NEEDLE) orelse
        return .{ .failed = .{ .offset = html.len, .mode = .no_post } };
    if (needle_at == 0 or html[needle_at - 1] != '"')
        return .{ .failed = .{ .offset = html.len, .mode = .no_post } };
    const quote = needle_at - 1;

    const json_len = decodeJsString(html, quote, payload) catch
        return .{ .failed = .{ .offset = quote, .mode = .malformed } };
    const len = writePost(payload[0..json_len], output) catch |err| {
        const mode: Failure = switch (err) {
            error.Malformed => .malformed,
            error.Unavailable => .unavailable,
            error.MissingField => .missing_field,
            // The output cap covers every post that fits the payload buffer.
            error.OutputOverflow => @trap(),
        };
        return .{ .failed = .{ .offset = quote, .mode = mode } };
    };
    return .{ .ok = len };
}

// ---------------------------------------------------------------------------
// JavaScript string literal decoding

/// Decodes the double-quoted JavaScript string literal at `src[quote]` into
/// UTF-8 bytes in `dst`. Returns the decoded length.
fn decodeJsString(src: []const u8, quote: usize, dst: []u8) error{Malformed}!usize {
    var i = quote + 1;
    var n: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c == '"') return n;
        if (c == '\n' or c == '\r') return error.Malformed;
        if (c != '\\') {
            if (n >= dst.len) return error.Malformed;
            dst[n] = c;
            n += 1;
            i += 1;
            continue;
        }
        if (i + 1 >= src.len) return error.Malformed;
        const e = src[i + 1];
        i += 2;
        var cp: u21 = undefined;
        switch (e) {
            'n' => cp = '\n',
            't' => cp = '\t',
            'r' => cp = '\r',
            'b' => cp = 0x08,
            'f' => cp = 0x0c,
            'v' => cp = 0x0b,
            '0' => {
                if (i < src.len and src[i] >= '0' and src[i] <= '9') return error.Malformed;
                cp = 0;
            },
            '"', '\'', '\\', '/' => cp = e,
            'x' => {
                cp = try hexValue(src, i, 2);
                i += 2;
            },
            'u' => {
                const unit = try hexValue(src, i, 4);
                i += 4;
                if (unit >= 0xdc00 and unit <= 0xdfff) return error.Malformed;
                if (unit >= 0xd800 and unit <= 0xdbff) {
                    if (i + 6 > src.len or src[i] != '\\' or src[i + 1] != 'u') return error.Malformed;
                    const low = try hexValue(src, i + 2, 4);
                    if (low < 0xdc00 or low > 0xdfff) return error.Malformed;
                    i += 6;
                    cp = 0x10000 + ((unit - 0xd800) << 10) + (low - 0xdc00);
                } else {
                    cp = unit;
                }
            },
            else => return error.Malformed,
        }
        if (n + 4 > dst.len) return error.Malformed;
        n += std.unicode.utf8Encode(cp, dst[n..][0..4]) catch return error.Malformed;
    }
    return error.Malformed;
}

fn hexValue(src: []const u8, start: usize, count: usize) error{Malformed}!u21 {
    if (start + count > src.len) return error.Malformed;
    var value: u21 = 0;
    for (src[start..][0..count]) |c| {
        value = value * 16 + (hexDigit(c) orelse return error.Malformed);
    }
    return value;
}

fn hexDigit(c: u8) ?u21 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => null,
    };
}

// ---------------------------------------------------------------------------
// JSON navigation. Values are addressed by the index of their first byte.

const JsonError = error{Malformed};

fn skipWs(p: []const u8, start: usize) usize {
    var i = start;
    while (i < p.len and (p[i] == ' ' or p[i] == '\t' or p[i] == '\n' or p[i] == '\r')) i += 1;
    return i;
}

/// Returns the index after the string token at `p[start]`. Rejects control
/// bytes and invalid escapes, so a token that passes can be copied into the
/// output as valid JSON.
fn skipString(p: []const u8, start: usize) JsonError!usize {
    if (start >= p.len or p[start] != '"') return error.Malformed;
    var i = start + 1;
    while (i < p.len) {
        const c = p[i];
        if (c == '"') return i + 1;
        if (c < 0x20) return error.Malformed;
        if (c != '\\') {
            i += 1;
            continue;
        }
        if (i + 1 >= p.len) return error.Malformed;
        switch (p[i + 1]) {
            '"', '\\', '/', 'b', 'f', 'n', 'r', 't' => i += 2,
            'u' => {
                _ = hexValue(p, i + 2, 4) catch return error.Malformed;
                i += 6;
            },
            else => return error.Malformed,
        }
    }
    return error.Malformed;
}

fn isDelimiter(c: u8) bool {
    return c == ',' or c == '}' or c == ']' or c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

/// Returns the index after the value at `p[start]`. Containers are skipped
/// with a depth count instead of recursion.
fn skipValue(p: []const u8, start: usize) JsonError!usize {
    if (start >= p.len) return error.Malformed;
    const first = p[start];
    if (first == '"') return skipString(p, start);
    if (first == '{' or first == '[') {
        var depth: usize = 0;
        var i = start;
        while (i < p.len) {
            switch (p[i]) {
                '"' => i = try skipString(p, i),
                '{', '[' => {
                    depth += 1;
                    i += 1;
                },
                '}', ']' => {
                    depth -= 1;
                    i += 1;
                    if (depth == 0) return i;
                },
                else => i += 1,
            }
        }
        return error.Malformed;
    }
    var i = start;
    while (i < p.len and !isDelimiter(p[i])) i += 1;
    if (i == start) return error.Malformed;
    return i;
}

/// Returns the value index for `key` in the object at `p[obj]`, or null if
/// the value is not an object or has no such key.
fn objectGet(p: []const u8, obj: usize, key: []const u8) JsonError!?usize {
    if (obj >= p.len or p[obj] != '{') return null;
    var i = skipWs(p, obj + 1);
    if (i < p.len and p[i] == '}') return null;
    while (true) {
        const key_end = try skipString(p, i);
        const raw_key = p[i + 1 .. key_end - 1];
        i = skipWs(p, key_end);
        if (i >= p.len or p[i] != ':') return error.Malformed;
        i = skipWs(p, i + 1);
        if (std.mem.eql(u8, raw_key, key)) return i;
        i = skipWs(p, try skipValue(p, i));
        if (i >= p.len) return error.Malformed;
        if (p[i] == '}') return null;
        if (p[i] != ',') return error.Malformed;
        i = skipWs(p, i + 1);
    }
}

fn getPath(p: []const u8, start: ?usize, path: []const []const u8) JsonError!?usize {
    var cur = start orelse return null;
    for (path) |key| cur = (try objectGet(p, cur, key)) orelse return null;
    return cur;
}

fn arrayFirst(p: []const u8, start: ?usize) JsonError!?usize {
    const arr = start orelse return null;
    if (arr >= p.len or p[arr] != '[') return null;
    const i = skipWs(p, arr + 1);
    if (i < p.len and p[i] == ']') return null;
    return i;
}

fn arrayNext(p: []const u8, item: usize) JsonError!?usize {
    const i = skipWs(p, try skipValue(p, item));
    if (i >= p.len) return error.Malformed;
    if (p[i] == ']') return null;
    if (p[i] != ',') return error.Malformed;
    return skipWs(p, i + 1);
}

/// The raw string token, quotes included, or null for any other value.
fn stringToken(p: []const u8, at: ?usize) JsonError!?[]const u8 {
    const i = at orelse return null;
    if (i >= p.len or p[i] != '"') return null;
    return p[i..try skipString(p, i)];
}

fn stringContents(p: []const u8, at: ?usize) JsonError!?[]const u8 {
    const token = (try stringToken(p, at)) orelse return null;
    return token[1 .. token.len - 1];
}

fn isDigits(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| if (c < '0' or c > '9') return false;
    return true;
}

/// A non-negative integer token, or null for any other value.
fn uintToken(p: []const u8, at: ?usize) JsonError!?[]const u8 {
    const i = at orelse return null;
    if (i >= p.len or p[i] < '0' or p[i] > '9') return null;
    const token = p[i..try skipValue(p, i)];
    return if (isDigits(token)) token else null;
}

fn boolToken(p: []const u8, at: ?usize) JsonError!?[]const u8 {
    const i = at orelse return null;
    if (std.mem.startsWith(u8, p[i..], "true")) return "true";
    if (std.mem.startsWith(u8, p[i..], "false")) return "false";
    return null;
}

/// A non-negative integer that X sends as a decimal string, such as the view
/// count.
fn uintFromString(p: []const u8, at: ?usize) JsonError!?[]const u8 {
    const s = (try stringContents(p, at)) orelse return (try uintToken(p, at));
    return if (isDigits(s) and s.len <= 20) s else null;
}

fn isScreenName(s: []const u8) bool {
    if (s.len == 0 or s.len > SCREEN_NAME_MAX) return false;
    for (s) |c| switch (c) {
        'A'...'Z', 'a'...'z', '0'...'9', '_' => {},
        else => return false,
    };
    return true;
}

// ---------------------------------------------------------------------------
// Output

const Out = struct {
    buf: []u8,
    len: usize = 0,

    fn raw(self: *Out, bytes: []const u8) error{OutputOverflow}!void {
        if (bytes.len > self.buf.len - self.len) return error.OutputOverflow;
        @memcpy(self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    fn orNull(self: *Out, token: ?[]const u8) error{OutputOverflow}!void {
        try self.raw(token orelse "null");
    }

    fn quoted(self: *Out, contents: ?[]const u8) error{OutputOverflow}!void {
        const s = contents orelse return self.raw("null");
        try self.raw("\"");
        try self.raw(s);
        try self.raw("\"");
    }
};

/// Opens a post result: unwraps `TweetWithVisibilityResults` and returns the
/// `Tweet` object, or null for a tombstone or any other result type.
fn tweetOf(p: []const u8, result: ?usize) JsonError!?usize {
    var post = result orelse return null;
    var typename = (try stringContents(p, try objectGet(p, post, "__typename"))) orelse "Tweet";
    if (std.mem.eql(u8, typename, "TweetWithVisibilityResults")) {
        post = (try objectGet(p, post, "tweet")) orelse return null;
        typename = (try stringContents(p, try objectGet(p, post, "__typename"))) orelse "Tweet";
    }
    if (!std.mem.eql(u8, typename, "Tweet")) return null;
    return post;
}

/// The fields every post must have to be drawn.
const Required = struct {
    id: []const u8,
    text: []const u8,
    /// The long-post body, when the post has one. Its text replaces
    /// `full_text`, which X cuts at 280 characters.
    note: ?usize,
    user: ?usize,
    screen_name: []const u8,
};

fn required(p: []const u8, post: usize) ExtractError!Required {
    const id = (try stringContents(p, try objectGet(p, post, "rest_id"))) orelse return error.MissingField;
    if (!isDigits(id) or id.len > ID_MAX) return error.MissingField;
    const note = try getPath(p, post, &.{ "note_tweet", "note_tweet_results", "result" });
    const note_text = if (note) |at| try stringToken(p, try objectGet(p, at, "text")) else null;
    const text = note_text orelse (try stringToken(p, try getPath(p, post, &.{ "details", "full_text" }))) orelse
        return error.MissingField;
    const user = try getPath(p, post, &.{ "core", "user_results", "result" });
    const screen_name = (try stringContents(p, try getPath(p, user, &.{ "core", "screen_name" }))) orelse
        return error.MissingField;
    if (!isScreenName(screen_name)) return error.MissingField;
    return .{ .id = id, .text = text, .note = if (note_text != null) note else null, .user = user, .screen_name = screen_name };
}

fn writePost(p: []const u8, output: []u8) ExtractError!usize {
    const root = skipWs(p, 0);
    if (skipWs(p, try skipValue(p, root)) != p.len) return error.Malformed;

    const post = (try tweetOf(p, try getPath(p, root, &.{ "data", "tweet_result_by_rest_id", "result" }))) orelse
        return error.Unavailable;
    const req = try required(p, post);

    var out = Out{ .buf = output };
    try writeTweet(p, &out, post, req, true);
    return out.len;
}

/// Writes one post object. The quoted post uses the same shape without
/// `counts`, `lang`, `urls`, `poll`, `card` or its own `quote`.
fn writeTweet(p: []const u8, out: *Out, post: usize, req: Required, top: bool) ExtractError!void {
    const id = req.id;
    const screen_name = req.screen_name;
    const user = req.user;
    try out.raw("{\"id\":");
    try out.quoted(id);
    try out.raw(",\"url\":\"https://x.com/");
    try out.raw(screen_name);
    try out.raw("/status/");
    try out.raw(id);
    try out.raw("\",\"created_at_ms\":");
    try out.orNull(try uintToken(p, try getPath(p, post, &.{ "details", "created_at_ms" })));
    if (top) {
        try out.raw(",\"lang\":");
        try out.orNull(try stringToken(p, try getPath(p, post, &.{ "legacy", "lang" })));
    }
    try out.raw(",\"text\":");
    try out.raw(req.text);
    try out.raw(",\"display_text_range\":");
    // A note's text is shown whole: the range counts `full_text`.
    if (req.note != null) try out.raw("null") else try writeRange(p, out, try getPath(p, post, &.{ "details", "display_text_range" }));

    try out.raw(",\"author\":{\"id\":");
    try out.orNull(try stringToken(p, try getPath(p, user, &.{"rest_id"})));
    try out.raw(",\"name\":");
    try out.orNull(try stringToken(p, try getPath(p, user, &.{ "core", "name" })));
    try out.raw(",\"screen_name\":");
    try out.quoted(screen_name);
    try out.raw(",\"avatar_url\":");
    try out.orNull(try stringToken(p, try getPath(p, user, &.{ "avatar", "image_url" })));
    try out.raw(",\"profile_image_shape\":");
    try out.orNull(try stringToken(p, try getPath(p, user, &.{"profile_image_shape"})));
    try out.raw(",\"is_blue_verified\":");
    try out.orNull(try boolToken(p, try getPath(p, user, &.{ "verification", "is_blue_verified" })));
    try out.raw(",\"verified_type\":");
    try out.orNull(try stringToken(p, try getPath(p, user, &.{ "verification", "verified_type" })));
    try out.raw("}");

    if (top) {
        const counts = try objectGet(p, post, "counts");
        try out.raw(",\"counts\":{\"replies\":");
        try out.orNull(try uintToken(p, try getPath(p, counts, &.{"reply_count"})));
        try out.raw(",\"reposts\":");
        try out.orNull(try uintToken(p, try getPath(p, counts, &.{"retweet_count"})));
        try out.raw(",\"quotes\":");
        try out.orNull(try uintToken(p, try getPath(p, counts, &.{"quote_count"})));
        try out.raw(",\"likes\":");
        try out.orNull(try uintToken(p, try getPath(p, counts, &.{"favorite_count"})));
        try out.raw(",\"bookmarks\":");
        try out.orNull(try uintToken(p, try getPath(p, counts, &.{"bookmark_count"})));
        try out.raw(",\"views\":");
        try out.orNull(try uintFromString(p, try getPath(p, post, &.{ "views", "count" })));
        try out.raw("}");
    }

    try out.raw(",\"media\":[");
    var item = try arrayFirst(p, try objectGet(p, post, "media_entities2"));
    var count: usize = 0;
    while (item) |at| : (item = try arrayNext(p, at)) {
        if (count == MEDIA_MAX) break;
        if (p[at] != '{') continue;
        if (count > 0) try out.raw(",");
        count += 1;
        try out.raw("{\"type\":");
        try out.orNull(try stringToken(p, try objectGet(p, at, "type")));
        try out.raw(",\"url\":");
        try out.orNull(try stringToken(p, try objectGet(p, at, "media_url_https")));
        try out.raw(",\"width\":");
        try out.orNull(try uintToken(p, try getPath(p, at, &.{ "original_info", "width" })));
        try out.raw(",\"height\":");
        try out.orNull(try uintToken(p, try getPath(p, at, &.{ "original_info", "height" })));
        try out.raw(",\"indices\":");
        if (req.note != null) try out.raw("null") else try writeRange(p, out, try objectGet(p, at, "indices"));
        try out.raw("}");
    }
    try out.raw("]");

    if (top) {
        try out.raw(",\"urls\":[");
        const urls = if (req.note) |note| try getPath(p, note, &.{ "entity_set", "urls" }) else try objectGet(p, post, "url_entities");
        try writeUrls(p, out, urls);
        try out.raw("],\"quote\":");
        try writeQuote(p, out, post);
        try out.raw(",\"poll\":");
        try writePoll(p, out, try getPath(p, post, &.{ "card", "legacy" }));
        try out.raw(",\"card\":");
        try writeCard(p, out, try getPath(p, post, &.{ "card", "legacy" }));
    }
    try out.raw("}");
}

/// The quoted post, one level deep, or `null`. A quote that is unavailable or
/// lacks a required field is left out instead of failing the whole post.
fn writeQuote(p: []const u8, out: *Out, post: usize) ExtractError!void {
    const quoted = (try tweetOf(p, try getPath(p, post, &.{ "quoted_tweet_results", "result" }))) orelse
        return out.raw("null");
    const req = required(p, quoted) catch |err| switch (err) {
        error.MissingField => return out.raw("null"),
        else => return err,
    };
    try writeTweet(p, out, quoted, req, false);
}

/// The post's `t.co` links with X's own expanded and display forms.
fn writeUrls(p: []const u8, out: *Out, list: ?usize) ExtractError!void {
    var item = try arrayFirst(p, list);
    var count: usize = 0;
    while (item) |at| : (item = try arrayNext(p, at)) {
        if (count == URLS_MAX) break;
        const url = (try stringToken(p, try objectGet(p, at, "url"))) orelse continue;
        if (count > 0) try out.raw(",");
        count += 1;
        try out.raw("{\"url\":");
        try out.raw(url);
        try out.raw(",\"expanded_url\":");
        try out.orNull(try stringToken(p, try objectGet(p, at, "expanded_url")));
        try out.raw(",\"display_url\":");
        try out.orNull(try stringToken(p, try objectGet(p, at, "display_url")));
        try out.raw("}");
    }
}

/// A text poll from the card's binding values, or `null` for any other card.
fn writePoll(p: []const u8, out: *Out, card: ?usize) ExtractError!void {
    const name = (try stringContents(p, try objectGet(p, card orelse return out.raw("null"), "name"))) orelse
        return out.raw("null");
    if (!std.mem.startsWith(u8, name, "poll")) return out.raw("null");
    const values = try objectGet(p, card.?, "binding_values");
    const labels = [_][]const u8{ "choice1_label", "choice2_label", "choice3_label", "choice4_label" };
    const counts = [_][]const u8{ "choice1_count", "choice2_count", "choice3_count", "choice4_count" };
    try out.raw("{\"choices\":[");
    var n: usize = 0;
    for (labels, counts) |label_key, count_key| {
        const label = (try bindingString(p, values, label_key)) orelse break;
        if (n > 0) try out.raw(",");
        n += 1;
        try out.raw("{\"label\":");
        try out.raw(label);
        try out.raw(",\"count\":");
        const count = try bindingString(p, values, count_key);
        if (count) |token| {
            const digits = token[1 .. token.len - 1];
            try out.raw(if (isDigits(digits) and digits.len <= 20) digits else "null");
        } else try out.raw("null");
        try out.raw("}");
    }
    try out.raw("],\"final\":");
    try out.raw(if (try bindingTrue(p, values, "counts_are_final")) "true" else "false");
    try out.raw(",\"ends_at\":");
    try out.orNull(try bindingString(p, values, "end_datetime_utc"));
    try out.raw(",\"duration_minutes\":");
    const minutes = try bindingString(p, values, "duration_minutes");
    if (minutes) |token| {
        const digits = token[1 .. token.len - 1];
        try out.raw(if (isDigits(digits) and digits.len <= 10) digits else "null");
    } else try out.raw("null");
    try out.raw("}");
}

/// A link card, or `null` for a poll or another kind of card. `player`
/// cards are written as `summary_large_image`, the shape x.com draws them in.
fn writeCard(p: []const u8, out: *Out, card: ?usize) ExtractError!void {
    const legacy = card orelse return out.raw("null");
    const name = (try stringContents(p, try objectGet(p, legacy, "name"))) orelse return out.raw("null");
    const large = std.mem.eql(u8, name, "summary_large_image") or std.mem.eql(u8, name, "player");
    if (!large and !std.mem.eql(u8, name, "summary")) return out.raw("null");
    const values = try objectGet(p, legacy, "binding_values");
    try out.raw("{\"type\":");
    try out.raw(if (large) "\"summary_large_image\"" else "\"summary\"");
    try out.raw(",\"url\":");
    try out.orNull(try stringToken(p, try objectGet(p, legacy, "url")));
    try out.raw(",\"title\":");
    try out.orNull(try bindingString(p, values, "title"));
    try out.raw(",\"description\":");
    try out.orNull(try bindingString(p, values, "description"));
    try out.raw(",\"domain\":");
    try out.orNull((try bindingString(p, values, "vanity_url")) orelse try bindingString(p, values, "domain"));
    try out.raw(",\"image\":");
    const keys: []const []const u8 = if (large)
        &.{ "photo_image_full_size_large", "summary_photo_image_large", "thumbnail_image_large" }
    else
        &.{ "thumbnail_image_large", "thumbnail_image", "summary_photo_image" };
    for (keys) |key| {
        const value = (try bindingValue(p, values, key)) orelse continue;
        const image = (try objectGet(p, value, "image_value")) orelse continue;
        const url = (try stringToken(p, try objectGet(p, image, "url"))) orelse continue;
        try out.raw("{\"url\":");
        try out.raw(url);
        try out.raw(",\"width\":");
        try out.orNull(try uintToken(p, try objectGet(p, image, "width")));
        try out.raw(",\"height\":");
        try out.orNull(try uintToken(p, try objectGet(p, image, "height")));
        try out.raw("}");
        break;
    } else try out.raw("null");
    try out.raw("}");
}

/// The value object for `key` in X's `[{"key":…,"value":{…}}]` list.
fn bindingValue(p: []const u8, values: ?usize, key: []const u8) JsonError!?usize {
    var item = try arrayFirst(p, values);
    while (item) |at| : (item = try arrayNext(p, at)) {
        const k = (try stringContents(p, try objectGet(p, at, "key"))) orelse continue;
        if (std.mem.eql(u8, k, key)) return try objectGet(p, at, "value");
    }
    return null;
}

fn bindingString(p: []const u8, values: ?usize, key: []const u8) JsonError!?[]const u8 {
    return stringToken(p, try objectGet(p, (try bindingValue(p, values, key)) orelse return null, "string_value"));
}

fn bindingTrue(p: []const u8, values: ?usize, key: []const u8) JsonError!bool {
    const value = (try bindingValue(p, values, key)) orelse return false;
    const b = (try boolToken(p, try objectGet(p, value, "boolean_value"))) orelse return false;
    return std.mem.eql(u8, b, "true");
}

fn writeRange(p: []const u8, out: *Out, at: ?usize) ExtractError!void {
    const first = (try arrayFirst(p, at)) orelse return out.raw("null");
    const start = (try uintToken(p, first)) orelse return out.raw("null");
    const second = (try arrayNext(p, first)) orelse return out.raw("null");
    const end = (try uintToken(p, second)) orelse return out.raw("null");
    try out.raw("[");
    try out.raw(start);
    try out.raw(",");
    try out.raw(end);
    try out.raw("]");
}

// ---------------------------------------------------------------------------
// Tests

fn testPage(comptime json: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(100_000);
        var lit: []const u8 = "";
        for (json) |c| {
            lit = lit ++ switch (c) {
                '"' => "\\\"",
                '\\' => "\\\\",
                '\n' => "\\n",
                else => &[_]u8{c},
            };
        }
        return "<html><script>x({value:\"" ++ lit ++ "\"})</script></html>";
    }
}

var test_payload: [64 * 1024]u8 = undefined;
var test_output: [64 * 1024]u8 = undefined;

fn testExtract(html: []const u8) Outcome {
    return extract(html, &test_payload, &test_output);
}

const SAMPLE_JSON =
    \\{"data":{"tweet_result_by_rest_id":{"rest_id":"20","result":{"__typename":"Tweet",
    \\"core":{"user_results":{"result":{"rest_id":"12","avatar":{"image_url":"https://pbs.twimg.com/a_normal.jpg"},
    \\"core":{"name":"Jack \ud83d\ude80","screen_name":"jack"},"profile_image_shape":"Circle",
    \\"verification":{"is_blue_verified":false}}}},
    \\"counts":{"favorite_count":5,"reply_count":1,"retweet_count":2,"quote_count":0,"bookmark_count":3},
    \\"details":{"created_at_ms":1142974214000,"display_text_range":[0,24],"full_text":"just setting up my twttr \"quoted\""},
    \\"legacy":{"lang":"en"},
    \\"media_entities2":[{"type":"photo","media_url_https":"https://pbs.twimg.com/m.jpg","original_info":{"height":600,"width":800}}],
    \\"rest_id":"20","views":{"count":"42"}}}}}
;

test "extracts a post from an escaped string literal" {
    const outcome = testExtract(comptime testPage(SAMPLE_JSON));
    const len = outcome.ok;
    try std.testing.expectEqualStrings(
        "{\"id\":\"20\",\"url\":\"https://x.com/jack/status/20\",\"created_at_ms\":1142974214000," ++
            "\"lang\":\"en\",\"text\":\"just setting up my twttr \\\"quoted\\\"\",\"display_text_range\":[0,24]," ++
            "\"author\":{\"id\":\"12\",\"name\":\"Jack \\ud83d\\ude80\",\"screen_name\":\"jack\"," ++
            "\"avatar_url\":\"https://pbs.twimg.com/a_normal.jpg\",\"profile_image_shape\":\"Circle\"," ++
            "\"is_blue_verified\":false,\"verified_type\":null}," ++
            "\"counts\":{\"replies\":1,\"reposts\":2,\"quotes\":0,\"likes\":5,\"bookmarks\":3,\"views\":42}," ++
            "\"media\":[{\"type\":\"photo\",\"url\":\"https://pbs.twimg.com/m.jpg\",\"width\":800,\"height\":600,\"indices\":null}]," ++
            "\"urls\":[],\"quote\":null,\"poll\":null,\"card\":null}",
        test_output[0..len],
    );
}

test "decodes hex and unicode escapes in the outer literal" {
    const page = "<script>x(\"{\\\"data\\\":{\\\"tweet_result_by_rest_id\\\":{\\\"result\\\":{" ++
        "\\\"rest_id\\\":\\\"7\\\",\\\"core\\\":{\\\"user_results\\\":{\\\"result\\\":{\\\"core\\\":{\\\"screen_name\\\":\\\"a_b\\\"}}}}," ++
        "\\\"details\\\":{\\\"full_text\\\":\\\"\\x3Cb\\x3E \\u00e9 \\ud83d\\ude80\\\"}}}}}\")</script>";
    const len = testExtract(page).ok;
    const json = test_output[0..len];
    try std.testing.expect(std.mem.indexOf(u8, json, "\"text\":\"<b> \u{e9} \u{1f680}\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"media\":[]") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"counts\":{\"replies\":null") != null);
}

test "unwraps posts with visibility results" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"__typename":"TweetWithVisibilityResults","tweet":{
        \\"rest_id":"9","core":{"user_results":{"result":{"core":{"screen_name":"x"}}}},"details":{"full_text":"hi"}}}}}}
    );
    const len = testExtract(page).ok;
    try std.testing.expect(std.mem.startsWith(u8, test_output[0..len], "{\"id\":\"9\",\"url\":\"https://x.com/x/status/9\""));
}

test "reports each failure mode" {
    const no_post = "<html><meta property=\"og:title\" content=\"NASA\"></html>";
    try std.testing.expectEqual(Outcome{ .failed = .{ .offset = no_post.len, .mode = .no_post } }, testExtract(no_post));

    const tombstone = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"__typename":"TweetTombstone"}}}}
    );
    const quote = std.mem.indexOf(u8, tombstone, "\"{").?;
    try std.testing.expectEqual(Outcome{ .failed = .{ .offset = quote, .mode = .unavailable } }, testExtract(tombstone));

    const empty = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{}}}
    );
    try std.testing.expectEqual(Failure.unavailable, testExtract(empty).failed.mode);

    const bad_handle = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"1","core":{"user_results":{"result":{"core":{"screen_name":"a/b"}}}},"details":{"full_text":""}}}}}
    );
    try std.testing.expectEqual(Failure.missing_field, testExtract(bad_handle).failed.mode);

    const truncated = "<script>x(\"{\\\"data\\\":{\\\"tweet_result_by_rest_id\\\":{\\\"result\\\":";
    try std.testing.expectEqual(Failure.malformed, testExtract(truncated).failed.mode);

    const unbalanced = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"1"}}}
    );
    try std.testing.expectEqual(Failure.malformed, testExtract(unbalanced).failed.mode);

    const control = comptime testPage("{\"data\":{\"tweet_result_by_rest_id\":{\"result\":{\"rest_id\":\"1\",\"details\":{\"full_text\":\"a\x01\"}}}}}");
    try std.testing.expectEqual(Failure.malformed, testExtract(control).failed.mode);
}

test "keeps at most four media items" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"1","core":{"user_results":{"result":{"core":{"screen_name":"a"}}}},
        \\"details":{"full_text":""},"media_entities2":[{"type":"photo"},{"type":"photo"},{"type":"photo"},{"type":"photo"},{"type":"photo"}]}}}}
    );
    const len = testExtract(page).ok;
    try std.testing.expectEqual(@as(usize, 4), std.mem.count(u8, test_output[0..len], "\"type\":\"photo\""));
}

test "extracts the quoted post, links and a poll" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"5","core":{"user_results":{"result":{"core":{"screen_name":"a"}}}},
        \\"details":{"full_text":"see https://t.co/x"},
        \\"url_entities":[{"display_url":"example.com/a","expanded_url":"https://example.com/a","indices":[4,18],"url":"https://t.co/x"}],
        \\"card":{"legacy":{"name":"poll2choice_text_only","binding_values":[
        \\{"key":"choice2_label","value":{"string_value":"No","type":"STRING"}},
        \\{"key":"choice1_count","value":{"string_value":"7","type":"STRING"}},
        \\{"key":"choice1_label","value":{"string_value":"Yes","type":"STRING"}},
        \\{"key":"counts_are_final","value":{"boolean_value":true,"type":"BOOLEAN"}},
        \\{"key":"end_datetime_utc","value":{"string_value":"2025-05-22T02:52:08Z","type":"STRING"}}]}},
        \\"quoted_tweet_results":{"result":{"__typename":"TweetWithVisibilityResults","tweet":{"rest_id":"4",
        \\"core":{"user_results":{"result":{"core":{"name":"B","screen_name":"b"}}}},
        \\"details":{"full_text":"quoted","created_at_ms":1000},"counts":{"favorite_count":9},
        \\"media_entities2":[{"type":"photo","media_url_https":"https://pbs.twimg.com/q.jpg"}]}}}}}}}
    );
    const len = testExtract(page).ok;
    const json = test_output[0..len];
    try std.testing.expect(std.mem.indexOf(u8, json, "\"urls\":[{\"url\":\"https://t.co/x\",\"expanded_url\":\"https://example.com/a\",\"display_url\":\"example.com/a\"}]") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"quote\":{\"id\":\"4\",\"url\":\"https://x.com/b/status/4\",\"created_at_ms\":1000,\"text\":\"quoted\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"media\":[{\"type\":\"photo\",\"url\":\"https://pbs.twimg.com/q.jpg\",\"width\":null,\"height\":null,\"indices\":null}]},\"poll\"") != null);
    // The quote has no counts of its own.
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, json, "\"counts\""));
    try std.testing.expect(std.mem.endsWith(u8, json, "\"poll\":{\"choices\":[{\"label\":\"Yes\",\"count\":7},{\"label\":\"No\",\"count\":null}]," ++
        "\"final\":true,\"ends_at\":\"2025-05-22T02:52:08Z\",\"duration_minutes\":null},\"card\":null}"));
}

test "a quote without a required field is left out" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"5","core":{"user_results":{"result":{"core":{"screen_name":"a"}}}},
        \\"details":{"full_text":"hi"},"card":{"legacy":{"name":"unified_card"}},
        \\"quoted_tweet_results":{"result":{"__typename":"TweetTombstone"}}}}}}
    );
    const len = testExtract(page).ok;
    try std.testing.expect(std.mem.endsWith(u8, test_output[0..len], "\"urls\":[],\"quote\":null,\"poll\":null,\"card\":null}"));
}

test "a long post uses its note" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"5","core":{"user_results":{"result":{"core":{"screen_name":"a"}}}},
        \\"details":{"full_text":"cut https://t.co/m","display_text_range":[0,3]},"url_entities":[{"url":"https://t.co/old","display_url":"old"}],
        \\"media_entities2":[{"type":"photo","indices":[4,18]}],
        \\"note_tweet":{"note_tweet_results":{"result":{"text":"the whole note https://t.co/n",
        \\"entity_set":{"urls":[{"url":"https://t.co/n","display_url":"example.com"}]}}}}}}}}
    );
    const len = testExtract(page).ok;
    const json = test_output[0..len];
    try std.testing.expect(std.mem.indexOf(u8, json, "\"text\":\"the whole note https://t.co/n\",\"display_text_range\":null") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"indices\":null") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"urls\":[{\"url\":\"https://t.co/n\",\"expanded_url\":null,\"display_url\":\"example.com\"}]") != null);
}

test "extracts a link card" {
    const page = comptime testPage(
        \\{"data":{"tweet_result_by_rest_id":{"result":{"rest_id":"5","core":{"user_results":{"result":{"core":{"screen_name":"a"}}}},
        \\"details":{"full_text":"read https://t.co/c"},
        \\"card":{"legacy":{"name":"summary","url":"https://t.co/c","binding_values":[
        \\{"key":"title","value":{"string_value":"A title","type":"STRING"}},
        \\{"key":"domain","value":{"string_value":"example.com","type":"STRING"}},
        \\{"key":"thumbnail_image","value":{"image_value":{"height":150,"url":"https://pbs.twimg.com/card_img/1/a?format=jpg&name=280x150","width":280},"type":"IMAGE"}}]}}}}}}
    );
    const len = testExtract(page).ok;
    try std.testing.expect(std.mem.endsWith(u8, test_output[0..len], "\"card\":{\"type\":\"summary\",\"url\":\"https://t.co/c\",\"title\":\"A title\"," ++
        "\"description\":null,\"domain\":\"example.com\",\"image\":{\"url\":\"https://pbs.twimg.com/card_img/1/a?format=jpg&name=280x150\",\"width\":280,\"height\":150}}}"));
}

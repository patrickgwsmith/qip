//! `x-post-to-svg` lays out one X post as SVG. It reads the JSON that
//! `text/html/x-post-from-html.wasm` writes and draws the post the way x.com
//! shows a single post: avatar, name and handle, the text, media, a poll, a
//! quoted post or a link card, the time and view count, and the engagement
//! counts.
//!
//! One source builds three components, chosen by the `x_post_variant` module,
//! plus a local-only fourth that swaps the fonts:
//!
//! - `application/json/x-post-to-svg.wasm` takes the JSON alone and writes
//!   text as SVG `<text>`. The avatar and media are grey placeholders and
//!   emoji are left out.
//! - `multipart/related/x-post-to-svg-inter-paths.wasm` takes the JSON as the
//!   root part of `multipart/related`, followed by image parts. It embeds the
//!   images as `data:` URIs and writes text as Inter glyph outlines, so a
//!   rasterizer without fonts, such as ThorVG, draws it the same way.
//! - `application/json/x-post-image-urls.wasm` takes the JSON and lists the
//!   images to fetch for the related build, one `url<TAB>content-type` line
//!   each. The content type carries a `role` parameter naming the part.
//! - `multipart/related/x-post-to-svg-chirp-paths.wasm` is the related build
//!   with X's Chirp in place of Inter, so text uses the same glyphs, widths
//!   and kerning as x.com. Chirp is not freely licensed, so its font modules and this
//!   component are never committed or published: `make
//!   multipart/related/x-post-to-svg-chirp-paths.wasm` explains how to
//!   generate them from Chirp font files you have a licence to use.
//!
//! The fonts come from the `font_regular` and `font_bold` modules, in the
//! format that `tools/generate-inter-display-zig.mjs` writes.
//!
//! ```sh
//! curl -sL https://x.com/NASA/status/2119833829389041896 | npx qipdo qip.dev \
//!   text/html/x-post-from-html.wasm \
//!   application/json/x-post-to-svg.wasm -u width=390 -u scale=2 \
//!   image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm -o post.ktx2
//! ```
//!
//! `tools/x-post-to-ktx2.sh` runs the related build with real images.
//!
//! Image parts are matched by the `role` parameter of their `Content-Type`,
//! as in `-F '@avatar.jpg;type=image/jpeg;role=avatar'`:
//!
//! - `avatar`, `media1` to `media4`: the post's avatar and media.
//! - `quote-avatar`, `quote-media1` to `quote-media4`: the quoted post's.
//! - `card-image`: the link card's image.
//! - `emoji-<key>`: one emoji, where `<key>` is its Twemoji file name, such as
//!   `1f680` or `1f1fa-1f1f8`.
//!
//! The bytes are recognized as PNG, JPEG or SVG whatever the declared type;
//! SVG is allowed only for emoji. A missing or unrecognized image leaves the
//! grey placeholder, and an emoji without an image is left out of the text.
//!
//! Text is set in Inter Display, regular and bold. The component wraps lines
//! itself using the advances and pair kerning of the same Inter modules that
//! `svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm` draws with, so a line never
//! overflows when that rasterizer draws it. Every `<text>` holds one run of one
//! colour on one line, positioned with `x` and `y`. An emoji takes 1.25 em, as
//! Apple Color Emoji does on x.com, and its image is 1.2 em square.
//!
//! What it leaves out:
//!
//! - Characters outside Inter's Latin set that are not emoji take no space.
//!   Mathematical bold, italic and other styled letters and digits, and
//!   fullwidth forms, are drawn as plain Latin letters and digits.
//! - Runs of spaces collapse to one, as SVG's default whitespace handling does.
//! - Right-to-left text, and a quoted post's own quote.
//!
//! `t.co` links are shown in X's display form, such as `hackertube.org`, and
//! mentions, hashtags and links are blue. A poll shows its results as bars
//! when it has votes, and its choices otherwise. A link card is drawn only
//! when the post has no media, poll or quote, as on x.com.
//!
//! Uniforms (the image URL build has none):
//!
//! - `width`: layout width in points, 280 to 1200. Default 550.
//! - `scale`: pixels per point, 1 to 4. The SVG's `width` and `height` are
//!   multiplied by it and its `viewBox` stays in points. Default 1.
//! - `dark`: 1 draws X's dark theme. Default 0.
//! - `utc_offset_minutes`: the time zone for the post's time and date, from
//!   -1440 to 1440. Default 0, UTC. The component has no clock or time zone
//!   database, so the caller picks the offset, and daylight saving time is
//!   not applied to dates in another season.
//!
//! The component rejects input with a failure detail of
//! `input_offset * 3 + mode`:
//!
//! - mode 0, malformed: the JSON, or the multipart framing, cannot be read.
//!   The offset is where reading stopped.
//! - mode 1, missing field: the post has no `text`, no `author`, or no
//!   `author.screen_name`. The offset is the start of the object that lacks it.
//! - mode 2, too large: a text has more than 32,768 characters, or the output
//!   would exceed its capacity. The offset is 0.

const std = @import("std");
const font_regular = @import("font_regular");
const font_bold = @import("font_bold");
const variant = @import("x_post_variant");

const Kind = enum { text, related, image_urls };
const kind: Kind = variant.kind;

// The JSON builds accept everything `x-post-from-html` can write.
const INPUT_CAP: usize = if (kind == .related) 6 * 1024 * 1024 else 1024 * 1024 + 64 * 1024;
const OUTPUT_CAP: usize = switch (kind) {
    // The input capacity of svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm.
    .text => 1024 * 1024,
    // ThorVG's input capacity, so the chain's capacities line up.
    .related => 8 * 1024 * 1024,
    .image_urls => 64 * 1024,
};
const TEXT_CAP: usize = 32 * 1024;
const QUOTE_TEXT_CAP: usize = 8 * 1024;
const NAME_CAP: usize = 256;
const LABEL_CAP: usize = 128;
const MEDIA_MAX: usize = 4;
const LINKS_MAX: usize = 16;
const POLL_MAX: usize = 4;
const PARTS_MAX: usize = 256;
const EMOJI_MAX: usize = 256;
const EMOJI_KEY_MAX: usize = 96;
const JSON_DEPTH_MAX: usize = 64;
const FAILURE_MODES: u32 = 3;

const RELATED_PREFIX = "multipart/related;type=\"application/json\";boundary=";
const DEFAULT_BOUNDARY = "uuid-00000000-0000-0000-0000-000000000000";
const OUTPUT_CONTENT_TYPE = if (kind == .image_urls) "text/plain" else "image/svg+xml";

// The related build's boundary UUID is writable through the exported pointer:
// hosts may replace it before `render`.
var input_content_type = if (kind == .related) (RELATED_PREFIX ++ DEFAULT_BOUNDARY).* else "application/json".*;
var input_buf: [INPUT_CAP]u8 = undefined;
var output_buf: [OUTPUT_CAP]u8 = undefined;

const DEFAULT_WIDTH: u32 = 550;
const MIN_WIDTH: u32 = 280;
const MAX_WIDTH: u32 = 1200;
const DEFAULT_SCALE: u32 = 1;
const MAX_SCALE: u32 = 4;
const MAX_OFFSET_MINUTES: i64 = 1440;

var layout_width: u32 = DEFAULT_WIDTH;
var pixel_scale: u32 = DEFAULT_SCALE;
var dark_theme: u32 = 0;
var utc_offset_minutes: i64 = 0;

// ---------------------------------------------------------------------------
// Content ABI

fn inputPtr() callconv(.c) u32 {
    return @intCast(@intFromPtr(&input_buf));
}

fn inputCap() callconv(.c) u32 {
    return INPUT_CAP;
}

fn outputCap() callconv(.c) u32 {
    return OUTPUT_CAP;
}

fn inputContentTypePtr() callconv(.c) u32 {
    return @intCast(@intFromPtr(&input_content_type));
}

fn inputContentTypeSize() callconv(.c) u32 {
    return input_content_type.len;
}

fn outputContentTypePtr() callconv(.c) u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

fn outputContentTypeSize() callconv(.c) u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

fn failureModes() callconv(.c) u32 {
    return FAILURE_MODES;
}

fn setWidth(value: u32) callconv(.c) u32 {
    layout_width = std.math.clamp(value, MIN_WIDTH, MAX_WIDTH);
    return layout_width;
}

fn setScale(value: u32) callconv(.c) u32 {
    pixel_scale = std.math.clamp(value, 1, MAX_SCALE);
    return pixel_scale;
}

fn setDark(value: u32) callconv(.c) u32 {
    dark_theme = @intFromBool(value != 0);
    return dark_theme;
}

fn setUtcOffsetMinutes(value: i64) callconv(.c) i64 {
    utc_offset_minutes = std.math.clamp(value, -MAX_OFFSET_MINUTES, MAX_OFFSET_MINUTES);
    return utc_offset_minutes;
}

comptime {
    @export(&inputPtr, .{ .name = "input_ptr" });
    @export(&inputCap, .{ .name = if (kind == .related) "input_bytes_cap" else "input_utf8_cap" });
    @export(&outputCap, .{ .name = "output_utf8_cap" });
    @export(&inputContentTypePtr, .{ .name = "input_content_type_ptr" });
    @export(&inputContentTypeSize, .{ .name = "input_content_type_size" });
    @export(&outputContentTypePtr, .{ .name = "output_content_type_ptr" });
    @export(&outputContentTypeSize, .{ .name = "output_content_type_size" });
    @export(&failureModes, .{ .name = "failure_modes_per_input_offset" });
    @export(&renderExport, .{ .name = "render" });
    if (kind != .image_urls) {
        @export(&setWidth, .{ .name = "uniform_set_width" });
        @export(&setScale, .{ .name = "uniform_set_scale" });
        @export(&setDark, .{ .name = "uniform_set_dark" });
        @export(&setUtcOffsetMinutes, .{ .name = "uniform_set_utc_offset_minutes" });
    }
}

fn resetUniforms() void {
    layout_width = DEFAULT_WIDTH;
    pixel_scale = DEFAULT_SCALE;
    dark_theme = 0;
    utc_offset_minutes = 0;
}

const Failure = enum(u32) { malformed = 0, missing_field = 1, too_large = 2 };

const Outcome = union(enum) {
    ok: usize,
    failed: struct { offset: usize, mode: Failure },
};

const RenderResult = packed struct(u64) {
    output_size_or_failure: u32,
    output_ptr: u31,
    failed: u1,
};

fn renderExport(input_size: u32) callconv(.c) RenderResult {
    if (input_size > INPUT_CAP) @trap();
    const options = Options{
        .width = @floatFromInt(layout_width),
        .scale = pixel_scale,
        .theme = if (dark_theme != 0) &DARK else &LIGHT,
        .offset_ms = utc_offset_minutes * 60_000,
    };
    resetUniforms();
    const input = input_buf[0..input_size];
    const outcome = if (kind == .related) renderRelated(input, options, &output_buf) else renderPost(input, options, &output_buf);
    return switch (outcome) {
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

// ---------------------------------------------------------------------------
// Theme and metrics. Sizes are in points and follow x.com's single-post view.

const Theme = struct {
    background: []const u8,
    text: []const u8,
    secondary: []const u8,
    divider: []const u8,
    border: []const u8,
    placeholder: []const u8,
    link: []const u8,
    poll_bar: []const u8,
};

const LIGHT = Theme{
    .background = "#ffffff",
    .text = "#0f1419",
    .secondary = "#536471",
    .divider = "#eff3f4",
    .border = "#cfd9de",
    .placeholder = "#e1e8ed",
    .link = "#1d9bf0",
    .poll_bar = "#cfd9de",
};

const DARK = Theme{
    .background = "#000000",
    .text = "#e7e9ea",
    .secondary = "#71767b",
    .divider = "#2f3336",
    .border = "#2f3336",
    .placeholder = "#202327",
    .link = "#1d9bf0",
    .poll_bar = "#333639",
};

const Options = struct {
    width: f32,
    scale: u32,
    theme: *const Theme,
    offset_ms: i64 = 0,
};

const PAD: f32 = 16;
const TOP: f32 = 12;
const AVATAR: f32 = 40;
const AVATAR_GAP: f32 = 8;
const HEADER_SIZE: f32 = 15;
const HEADER_LINE: f32 = 20;
const BODY_SIZE: f32 = 17;
const BODY_LINE: f32 = 24;
const META_SIZE: f32 = 15;
const META_LINE: f32 = 20;
const SECTION_GAP: f32 = 12;
const MEDIA_RADIUS: f32 = 16;
const MEDIA_GAP: f32 = 2;
const BADGE: f32 = 18.75;
const BADGE_GAP: f32 = 2;
const STAT_GAP: f32 = 20;

// The quoted post's card.
const QUOTE_PAD: f32 = 12;
const QUOTE_GAP: f32 = 4;
const QUOTE_AVATAR: f32 = 24;
const QUOTE_SIZE: f32 = 15;
const QUOTE_LINE: f32 = 20;
const QUOTE_BADGE: f32 = 16.5;
const QUOTE_MAX_LINES: usize = 5;

// Polls: one 36-point pill per choice, 8 points apart, then a 13/16 footer.
const POLL_ROW: f32 = 36;
const POLL_ROW_GAP: f32 = 8;
const POLL_PAD_X: f32 = 16;
const POLL_LABEL_RESERVE: f32 = 80;
const POLL_FOOTER_GAP: f32 = 12;
const POLL_FOOTER_SIZE: f32 = 13;
const POLL_FOOTER_LINE: f32 = 16;

// ---------------------------------------------------------------------------
// The post

const ImageKind = enum { png, jpeg, svg };

const Image = struct {
    kind: ImageKind,
    bytes: []const u8,
};

const Media = struct {
    video: bool,
    width: ?i64,
    height: ?i64,
    url: ?[]const u8,
    image: ?Image,
};

const Author = struct {
    name: []const u32,
    handle: []const u32,
    square_avatar: bool,
    badge: ?[]const u8,
    avatar_url: ?[]const u8,
    avatar: ?Image,
};

/// Code points to draw, with a flag per code point that forces link colour.
const Text = struct {
    cps: []const u32,
    link: []const bool,
};

const Quote = struct {
    author: Author,
    text: Text,
    created_at_ms: ?i64,
    media: [MEDIA_MAX]Media,
    media_len: usize,
};

const Poll = struct {
    labels: [POLL_MAX][]const u32,
    counts: [POLL_MAX]u64,
    len: usize,
    final: bool,
    ends_at_ms: ?i64,
};

const CardKind = enum { large, summary };

const Card = struct {
    kind: CardKind,
    title: []const u32,
    description: []const u32,
    domain: []const u32,
    image_url: ?[]const u8,
    image: ?Image,
};

const Post = struct {
    author: Author,
    text: Text,
    created_at_ms: ?i64,
    views: ?i64,
    stats: [5]?i64,
    media: [MEDIA_MAX]Media,
    media_len: usize,
    quote: ?Quote,
    poll: ?Poll,
    card: ?Card,
};

const STAT_LABELS = [5][]const u8{ " Replies", " Reposts", " Quotes", " Likes", " Bookmarks" };
const STAT_SINGULAR = [5][]const u8{ " Reply", " Repost", " Quote", " Like", " Bookmark" };
const STAT_KEYS = [5][]const u8{ "replies", "reposts", "quotes", "likes", "bookmarks" };

var text_buf: [TEXT_CAP]u32 = undefined;
var body_cps: [TEXT_CAP]u32 = undefined;
var body_link: [TEXT_CAP]bool = undefined;
var quote_cps: [QUOTE_TEXT_CAP]u32 = undefined;
var quote_link: [QUOTE_TEXT_CAP]bool = undefined;
var name_buf: [NAME_CAP]u32 = undefined;
var handle_buf: [NAME_CAP]u32 = undefined;
var quote_name_buf: [NAME_CAP]u32 = undefined;
var quote_handle_buf: [NAME_CAP]u32 = undefined;
var label_buf: [POLL_MAX][LABEL_CAP]u32 = undefined;
var url_buf: [3 + 2 * MEDIA_MAX][512]u8 = undefined;
var card_title_buf: [256]u32 = undefined;
var card_description_buf: [512]u32 = undefined;
var card_domain_buf: [LABEL_CAP]u32 = undefined;
const no_links = [_]bool{false} ** 512;
var link_url_buf: [LINKS_MAX][128]u8 = undefined;
var link_display_buf: [LINKS_MAX][LABEL_CAP]u32 = undefined;

const ReadError = error{ Malformed, MissingField, TooLarge };

fn renderPost(input: []const u8, options: Options, output: []u8) Outcome {
    resetEmoji();
    parts_len = 0;
    return renderJson(input, 0, options, output);
}

/// Renders the JSON at `input[base..]`; failure offsets count from `input[0]`.
fn renderJson(input: []const u8, base: usize, options: Options, output: []u8) Outcome {
    var fail_at: usize = 0;
    const post = readPost(input[base..], &fail_at) catch |err| {
        const mode: Failure = switch (err) {
            error.Malformed => .malformed,
            error.MissingField => .missing_field,
            error.TooLarge => .too_large,
        };
        return .{ .failed = .{ .offset = if (mode == .too_large) 0 else base + fail_at, .mode = mode } };
    };
    var w = Writer{ .buf = output };
    const written = if (kind == .image_urls) writeImageUrls(&w, post) else writeSvg(&w, post, options);
    written catch return .{ .failed = .{ .offset = 0, .mode = .too_large } };
    return .{ .ok = w.len };
}

fn readPost(p: []const u8, fail_at: *usize) ReadError!Post {
    var json = Json{ .p = p, .fail_at = fail_at };
    const root = skipWs(p, 0);
    const after = skipWs(p, try json.skipValue(root));
    if (after != p.len) return json.fail(after);
    if (p[root] != '{') return json.fail(root);

    var post = Post{
        .author = undefined,
        .text = undefined,
        .created_at_ms = null,
        .views = null,
        .stats = .{ null, null, null, null, null },
        .media = undefined,
        .media_len = 0,
        .quote = null,
        .poll = null,
        .card = null,
    };

    const text_at = (try json.get(root, "text")) orelse {
        fail_at.* = root;
        return error.MissingField;
    };
    const links_len = try readLinks(json, root);
    post.text = try readText(json, root, text_at, links_len, &body_cps, &body_link);
    post.author = try readAuthor(json, root, &name_buf, &handle_buf, &url_buf[0]);
    post.author.avatar = findImage("avatar", false);

    if (try json.get(root, "created_at_ms")) |at| post.created_at_ms = try json.integer(at);
    if (try json.get(root, "counts")) |counts| {
        if (p[counts] == '{') {
            for (STAT_KEYS, 0..) |key, i| {
                if (try json.get(counts, key)) |at| post.stats[i] = try json.integer(at);
            }
            if (try json.get(counts, "views")) |at| post.views = try json.integer(at);
        }
    }
    post.media_len = try readMedia(json, root, &post.media, url_buf[2..][0..MEDIA_MAX], "media");

    if (try json.get(root, "quote")) |quote_at| {
        if (p[quote_at] == '{') post.quote = readQuote(json, quote_at) catch |err| switch (err) {
            error.MissingField => null,
            else => return err,
        };
    }
    if (try json.get(root, "poll")) |poll_at| post.poll = try readPoll(json, poll_at);
    if (try json.get(root, "card")) |card_at| post.card = try readCard(json, card_at);
    return post;
}

fn readCard(json: Json, at: usize) ReadError!?Card {
    if (json.p[at] != '{') return null;
    const type_at = (try json.get(at, "type")) orelse return null;
    const card_kind: CardKind = if (json.stringEquals(type_at, "summary_large_image"))
        .large
    else if (json.stringEquals(type_at, "summary"))
        .summary
    else
        return null;
    var card = Card{ .kind = card_kind, .title = &.{}, .description = &.{}, .domain = &.{}, .image_url = null, .image = null };
    card.title = try readLabel(json, at, "title", &card_title_buf);
    card.description = try readLabel(json, at, "description", &card_description_buf);
    card.domain = try readLabel(json, at, "domain", &card_domain_buf);
    if (try json.get(at, "image")) |image_at| {
        if (try json.get(image_at, "url")) |url_at| card.image_url = try json.decodeUrl(url_at, &url_buf[2 + 2 * MEDIA_MAX]);
    }
    card.image = findImage("card-image", false);
    return card;
}

/// A short string field, with emoji replaced and anything past `dst` cut.
fn readLabel(json: Json, obj: usize, key: []const u8, dst: []u32) ReadError![]const u32 {
    const at = (try json.get(obj, key)) orelse return &.{};
    if (json.p[at] != '"') return &.{};
    const n = json.decodeString(at, dst) catch |err| switch (err) {
        error.TooLarge => dst.len,
        else => return err,
    };
    var flags = [_]bool{false} ** 512;
    return dst[0..prepare(dst[0..n], flags[0..n])];
}

fn readQuote(json: Json, at: usize) ReadError!Quote {
    var quote: Quote = undefined;
    const text_at = (try json.get(at, "text")) orelse return error.MissingField;
    quote.text = try readText(json, at, text_at, 0, &quote_cps, &quote_link);
    quote.author = try readAuthor(json, at, &quote_name_buf, &quote_handle_buf, &url_buf[1]);
    quote.author.avatar = findImage("quote-avatar", false);
    quote.created_at_ms = null;
    if (try json.get(at, "created_at_ms")) |c| quote.created_at_ms = try json.integer(c);
    quote.media_len = try readMedia(json, at, &quote.media, url_buf[2 + MEDIA_MAX ..][0..MEDIA_MAX], "quote-media");
    return quote;
}

/// Reads `text`, keeps X's display range, decodes `&amp;`, `&lt;` and
/// `&gt;`, swaps `t.co` links for their display form, and turns emoji into
/// placeholders.
fn readText(json: Json, obj: usize, text_at: usize, links_len: usize, cps: []u32, link: []bool) ReadError!Text {
    const text_len = try json.decodeString(text_at, &text_buf);
    // X's display range counts code points in the original text. Apply it
    // before decoding entities, which can shorten the text.
    var start: usize = 0;
    var end: usize = text_len;
    if (try json.get(obj, "display_text_range")) |range_at| {
        if (try json.arrayItem(range_at, 0)) |a| {
            if (try json.integer(a)) |v| start = clampIndex(v, text_len);
        }
        if (try json.arrayItem(range_at, 1)) |b| {
            if (try json.integer(b)) |v| end = clampIndex(v, text_len);
        }
        if (end < start) end = start;
    }
    // Drop the media items' own `t.co` links, which X hides even inside the
    // display range when the media comes from another post.
    var hidden: [MEDIA_MAX][2]usize = undefined;
    var hidden_len: usize = 0;
    if (try json.get(obj, "media")) |list| {
        var m: usize = 0;
        while (m < MEDIA_MAX) : (m += 1) {
            const item = (try json.arrayItem(list, m)) orelse break;
            const range_at = (try json.get(item, "indices")) orelse continue;
            const a = (try json.arrayItem(range_at, 0)) orelse continue;
            const b = (try json.arrayItem(range_at, 1)) orelse continue;
            const from = (try json.integer(a)) orelse continue;
            const to = (try json.integer(b)) orelse continue;
            hidden[hidden_len] = .{ clampIndex(from, text_len), clampIndex(to, text_len) };
            hidden_len += 1;
        }
    }
    var kept: usize = 0;
    for (start..end) |i| {
        const skip = for (hidden[0..hidden_len]) |h| {
            if (i >= h[0] and i < h[1]) break true;
        } else false;
        if (skip) continue;
        text_buf[kept] = text_buf[i];
        kept += 1;
    }
    const displayed = text_buf[0..kept];
    const unescaped = displayed[0..unescapeHtml(displayed)];
    const n = try substituteLinks(unescaped, links[0..links_len], cps, link);
    const len = prepare(cps[0..n], link[0..n]);
    return .{ .cps = cps[0..len], .link = link[0..len] };
}

fn readAuthor(json: Json, obj: usize, name_dst: []u32, handle_dst: []u32, url_dst: []u8) ReadError!Author {
    const p = json.p;
    const author = (try json.get(obj, "author")) orelse {
        json.fail_at.* = obj;
        return error.MissingField;
    };
    if (p[author] != '{') {
        json.fail_at.* = author;
        return error.MissingField;
    }
    const handle_at = (try json.get(author, "screen_name")) orelse {
        json.fail_at.* = author;
        return error.MissingField;
    };
    var result = Author{
        .name = &.{},
        .handle = &.{},
        .square_avatar = false,
        .badge = null,
        .avatar_url = null,
        .avatar = null,
    };
    handle_dst[0] = '@';
    const handle_len = try json.decodeString(handle_at, handle_dst[1..]);
    result.handle = handle_dst[0 .. handle_len + 1];
    if (try json.get(author, "name")) |name_at| {
        if (p[name_at] == '"') {
            const n = try json.decodeString(name_at, name_dst);
            const unescaped = unescapeHtml(name_dst[0..n]);
            var flags = [_]bool{false} ** NAME_CAP;
            result.name = name_dst[0..prepare(name_dst[0..unescaped], flags[0..unescaped])];
        }
    }
    if (result.name.len == 0) result.name = result.handle[1..];
    if (try json.get(author, "profile_image_shape")) |shape_at| {
        result.square_avatar = json.stringEquals(shape_at, "Square");
    }
    const blue = if (try json.get(author, "is_blue_verified")) |at| json.isTrue(at) else false;
    var badge: ?[]const u8 = null;
    if (try json.get(author, "verified_type")) |at| {
        if (json.stringEquals(at, "Government")) {
            badge = "#829aab";
        } else if (json.stringEquals(at, "Business")) {
            badge = "#e2b719";
        } else if (p[at] == '"') {
            badge = "#1d9bf0";
        }
    }
    result.badge = badge orelse if (blue) "#1d9bf0" else null;
    if (try json.get(author, "avatar_url")) |at| {
        result.avatar_url = try json.decodeUrl(at, url_dst);
    }
    return result;
}

fn readMedia(json: Json, obj: usize, media: *[MEDIA_MAX]Media, urls: *[MEDIA_MAX][512]u8, role: []const u8) ReadError!usize {
    const p = json.p;
    const list = (try json.get(obj, "media")) orelse return 0;
    var len: usize = 0;
    var i: usize = 0;
    while (i < MEDIA_MAX) : (i += 1) {
        const item = (try json.arrayItem(list, i)) orelse break;
        if (p[item] != '{') continue;
        var m = Media{ .video = false, .width = null, .height = null, .url = null, .image = null };
        if (try json.get(item, "type")) |at| {
            m.video = json.stringEquals(at, "video") or json.stringEquals(at, "animated_gif") or json.stringEquals(at, "gif");
        }
        if (try json.get(item, "width")) |at| m.width = try json.integer(at);
        if (try json.get(item, "height")) |at| m.height = try json.integer(at);
        if (try json.get(item, "url")) |at| m.url = try json.decodeUrl(at, &urls[len]);
        var role_buf: [16]u8 = undefined;
        m.image = findImage(std.fmt.bufPrint(&role_buf, "{s}{d}", .{ role, len + 1 }) catch unreachable, false);
        media[len] = m;
        len += 1;
    }
    return len;
}

fn readPoll(json: Json, at: usize) ReadError!?Poll {
    const p = json.p;
    if (p[at] != '{') return null;
    const choices = (try json.get(at, "choices")) orelse return null;
    var poll = Poll{ .labels = undefined, .counts = .{ 0, 0, 0, 0 }, .len = 0, .final = false, .ends_at_ms = null };
    var i: usize = 0;
    while (i < POLL_MAX) : (i += 1) {
        const item = (try json.arrayItem(choices, i)) orelse break;
        const label_at = (try json.get(item, "label")) orelse continue;
        if (p[label_at] != '"') continue;
        const dst = &label_buf[poll.len];
        const n = try json.decodeString(label_at, dst);
        const unescaped = unescapeHtml(dst[0..n]);
        var flags = [_]bool{false} ** LABEL_CAP;
        poll.labels[poll.len] = dst[0..prepare(dst[0..unescaped], flags[0..unescaped])];
        if (try json.get(item, "count")) |c| {
            if (try json.integer(c)) |v| poll.counts[poll.len] = if (v > 0) @intCast(v) else 0;
        }
        poll.len += 1;
    }
    if (poll.len < 2) return null;
    if (try json.get(at, "final")) |f| poll.final = json.isTrue(f);
    if (try json.get(at, "ends_at")) |e| poll.ends_at_ms = parseIsoTime(p, e);
    return poll;
}

// ---------------------------------------------------------------------------
// Links: X writes `t.co` URLs in the text and shows their display form.

const Link = struct { url: []const u8, display: []const u32 };

var links: [LINKS_MAX]Link = undefined;

fn readLinks(json: Json, root: usize) ReadError!usize {
    const list = (try json.get(root, "urls")) orelse return 0;
    var len: usize = 0;
    var i: usize = 0;
    while (i < LINKS_MAX) : (i += 1) {
        const item = (try json.arrayItem(list, i)) orelse break;
        const url_at = (try json.get(item, "url")) orelse continue;
        const display_at = (try json.get(item, "display_url")) orelse continue;
        const url = (try json.decodeUrl(url_at, &link_url_buf[len])) orelse continue;
        if (json.p[display_at] != '"') continue;
        const n = json.decodeString(display_at, &link_display_buf[len]) catch |err| switch (err) {
            error.TooLarge => continue,
            else => return err,
        };
        if (n == 0) continue;
        links[len] = .{ .url = url, .display = link_display_buf[len][0..n] };
        len += 1;
    }
    return len;
}

/// Copies `src` into `dst`, replacing each written link with its display form
/// and marking the display form as a link.
fn substituteLinks(src: []const u32, list: []const Link, dst: []u32, link: []bool) error{TooLarge}!usize {
    var n: usize = 0;
    var i: usize = 0;
    outer: while (i < src.len) {
        for (list) |l| {
            if (matchAscii(src[i..], l.url)) {
                if (n + l.display.len > dst.len) return error.TooLarge;
                @memcpy(dst[n..][0..l.display.len], l.display);
                @memset(link[n..][0..l.display.len], true);
                n += l.display.len;
                i += l.url.len;
                continue :outer;
            }
        }
        if (n >= dst.len) return error.TooLarge;
        dst[n] = src[i];
        link[n] = false;
        n += 1;
        i += 1;
    }
    return n;
}

fn clampIndex(v: i64, len: usize) usize {
    if (v <= 0) return 0;
    return @min(@as(usize, @intCast(v)), len);
}

/// Replaces `&amp;`, `&lt;` and `&gt;`, the escapes X applies to post text, in
/// place. Returns the new length.
fn unescapeHtml(cps: []u32) usize {
    var r: usize = 0;
    var w: usize = 0;
    while (r < cps.len) {
        if (cps[r] == '&') {
            if (matchAscii(cps[r..], "&amp;")) {
                cps[w] = '&';
                w += 1;
                r += 5;
                continue;
            }
            if (matchAscii(cps[r..], "&lt;")) {
                cps[w] = '<';
                w += 1;
                r += 4;
                continue;
            }
            if (matchAscii(cps[r..], "&gt;")) {
                cps[w] = '>';
                w += 1;
                r += 4;
                continue;
            }
        }
        cps[w] = cps[r];
        w += 1;
        r += 1;
    }
    return w;
}

fn matchAscii(cps: []const u32, s: []const u8) bool {
    if (cps.len < s.len) return false;
    for (s, 0..) |c, i| if (cps[i] != c) return false;
    return true;
}

// ---------------------------------------------------------------------------
// Emoji. A cluster becomes one placeholder code point, `EMOJI_BASE` plus its
// index in the emoji table, when its image is available, and is dropped
// otherwise. The key is the cluster's Twemoji file name.

const EMOJI_BASE: u32 = 0xF0000;

var emoji_keys: [EMOJI_MAX][EMOJI_KEY_MAX]u8 = undefined;
var emoji_key_len: [EMOJI_MAX]usize = undefined;
var emoji_image: [EMOJI_MAX]?Image = undefined;
var emoji_len: usize = 0;

fn resetEmoji() void {
    emoji_len = 0;
}

fn isEmojiPlaceholder(cp: u32) bool {
    return cp >= EMOJI_BASE and cp < EMOJI_BASE + EMOJI_MAX;
}

fn isRegional(cp: u32) bool {
    return cp >= 0x1F1E6 and cp <= 0x1F1FF;
}

/// Code points drawn as emoji without U+FE0F.
fn isEmojiPresentation(cp: u32) bool {
    if (cp >= 0x1F000 and cp <= 0x1FAFF) return true;
    return switch (cp) {
        0x231A...0x231B, 0x23E9...0x23EC, 0x23F0, 0x23F3, 0x25FD...0x25FE, 0x2614...0x2615,
        0x2648...0x2653, 0x267F, 0x2693, 0x26A1, 0x26AA...0x26AB, 0x26BD...0x26BE,
        0x26C4...0x26C5, 0x26CE, 0x26D4, 0x26EA, 0x26F2...0x26F3, 0x26F5, 0x26FA, 0x26FD,
        0x2705, 0x270A...0x270B, 0x2728, 0x274C, 0x274E, 0x2753...0x2755, 0x2757,
        0x2795...0x2797, 0x27B0, 0x27BF, 0x2B1B...0x2B1C, 0x2B50, 0x2B55 => true,
        else => false,
    };
}

/// Code points drawn as text unless U+FE0F follows.
fn isTextPictographic(cp: u32) bool {
    return switch (cp) {
        0xA9, 0xAE, 0x203C, 0x2049, 0x2122, 0x2139, 0x2194...0x21AA, 0x231A...0x23FF, 0x24C2,
        0x25AA...0x25FE, 0x2600...0x27BF, 0x2934...0x2935, 0x2B05...0x2B55, 0x3030, 0x303D,
        0x3297, 0x3299 => true,
        else => false,
    };
}

fn isKeycapBase(cp: u32) bool {
    return (cp >= '0' and cp <= '9') or cp == '#' or cp == '*';
}

fn isEmojiExtender(cp: u32) bool {
    return cp == 0xFE0F or cp == 0x20E3 or (cp >= 0x1F3FB and cp <= 0x1F3FF) or (cp >= 0xE0020 and cp <= 0xE007F);
}

/// The length of the emoji cluster starting at `cps[0]`, or 0 if none does.
fn emojiClusterLen(cps: []const u32) usize {
    const cp = cps[0];
    const next: u32 = if (cps.len > 1) cps[1] else 0;
    if (isKeycapBase(cp)) {
        if (next == 0x20E3) return 2;
        if (next == 0xFE0F and cps.len > 2 and cps[2] == 0x20E3) return 3;
        return 0;
    }
    if (isRegional(cp)) return if (isRegional(next)) 2 else 1;
    if (!isEmojiPresentation(cp) and !(isTextPictographic(cp) and next == 0xFE0F)) return 0;
    var i: usize = 1;
    while (i < cps.len) {
        if (isEmojiExtender(cps[i])) {
            i += 1;
        } else if (cps[i] == 0x200D and i + 1 < cps.len and (isEmojiPresentation(cps[i + 1]) or isTextPictographic(cps[i + 1]))) {
            i += 2;
        } else break;
    }
    return i;
}

/// Writes a cluster's Twemoji file name: lowercase hex code points joined by
/// `-`, without U+FE0F unless the cluster has a zero-width joiner.
fn emojiKey(cluster: []const u32, dst: []u8) ?[]const u8 {
    const zwj = std.mem.indexOfScalar(u32, cluster, 0x200D) != null;
    var n: usize = 0;
    for (cluster) |cp| {
        if (cp == 0xFE0F and !zwj) continue;
        var tmp: [12]u8 = undefined;
        const hex = std.fmt.bufPrint(&tmp, "{s}{x}", .{ if (n == 0) "" else "-", cp }) catch unreachable;
        if (n + hex.len > dst.len) return null;
        @memcpy(dst[n..][0..hex.len], hex);
        n += hex.len;
    }
    return dst[0..n];
}

fn internEmoji(key: []const u8) ?usize {
    for (0..emoji_len) |i| {
        if (std.mem.eql(u8, emoji_keys[i][0..emoji_key_len[i]], key)) return i;
    }
    if (emoji_len == EMOJI_MAX) return null;
    const i = emoji_len;
    @memcpy(emoji_keys[i][0..key.len], key);
    emoji_key_len[i] = key.len;
    var role: [6 + EMOJI_KEY_MAX]u8 = undefined;
    @memcpy(role[0..6], "emoji-");
    @memcpy(role[6..][0..key.len], key);
    emoji_image[i] = findImage(role[0 .. 6 + key.len], true);
    emoji_len += 1;
    return i;
}

/// Replaces emoji clusters in place with placeholders, or drops them, and
/// drops code points that would collide with the placeholders. Returns the
/// new length.
fn prepare(cps: []u32, link: []bool) usize {
    var r: usize = 0;
    var w: usize = 0;
    while (r < cps.len) {
        const n = emojiClusterLen(cps[r..]);
        if (n > 0) {
            var key_buf: [EMOJI_KEY_MAX]u8 = undefined;
            const flag = link[r];
            if (emojiKey(cps[r .. r + n], &key_buf)) |key| {
                if (internEmoji(key)) |index| {
                    if (emoji_image[index] != null) {
                        cps[w] = EMOJI_BASE + @as(u32, @intCast(index));
                        link[w] = flag;
                        w += 1;
                    }
                }
            }
            r += n;
            continue;
        }
        if (cps[r] < EMOJI_BASE) {
            cps[w] = foldStyled(cps[r]);
            link[w] = link[r];
            w += 1;
        }
        r += 1;
    }
    return w;
}

/// Maps styled letters and digits that the fonts lack to plain ASCII: the
/// Mathematical Alphanumeric Symbols that "fancy text" posts use, such as
/// bold `𝟱𝟳`, and fullwidth forms.
fn foldStyled(cp: u32) u32 {
    // Thirteen styles of A-Z and a-z, 52 letters each, from bold to monospace.
    if (cp >= 0x1D400 and cp < 0x1D400 + 13 * 52) {
        const i = (cp - 0x1D400) % 52;
        return if (i < 26) 'A' + i else 'a' + (i - 26);
    }
    // Five styles of 0-9, from bold to monospace.
    if (cp >= 0x1D7CE and cp <= 0x1D7FF) return '0' + (cp - 0x1D7CE) % 10;
    if (cp >= 0xFF01 and cp <= 0xFF5E) return cp - 0xFEE0;
    return cp;
}

fn emojiAdvance(size: f32) f32 {
    return @round(size * 1.25);
}

// ---------------------------------------------------------------------------
// Image parts of the related build.

const Part = struct { role: []const u8, body: []const u8 };

var parts: [PARTS_MAX]Part = undefined;
var parts_len: usize = 0;

fn findImage(role: []const u8, allow_svg: bool) ?Image {
    if (kind != .related) return null;
    for (parts[0..parts_len]) |part| {
        if (!std.mem.eql(u8, part.role, role)) continue;
        const image_kind = sniffImage(part.body) orelse return null;
        if (image_kind == .svg and !allow_svg) return null;
        return .{ .kind = image_kind, .bytes = part.body };
    }
    return null;
}

fn sniffImage(bytes: []const u8) ?ImageKind {
    if (std.mem.startsWith(u8, bytes, "\x89PNG\r\n\x1a\n")) return .png;
    if (std.mem.startsWith(u8, bytes, "\xff\xd8\xff")) return .jpeg;
    var i: usize = 0;
    if (std.mem.startsWith(u8, bytes, "\xef\xbb\xbf")) i = 3;
    while (i < bytes.len and (bytes[i] == ' ' or bytes[i] == '\t' or bytes[i] == '\r' or bytes[i] == '\n')) i += 1;
    const rest = bytes[i..];
    if (std.mem.startsWith(u8, rest, "<svg") or
        (std.mem.startsWith(u8, rest, "<?xml") and std.mem.indexOf(u8, rest, "<svg") != null)) return .svg;
    return null;
}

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

/// The `role` parameter of a part's `Content-Type` header, or "".
fn partRole(headers: []const u8) []const u8 {
    var lines = std.mem.splitSequence(u8, headers, "\r\n");
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, line[0..colon], " \t"), "content-type")) continue;
        var params = std.mem.splitScalar(u8, line[colon + 1 ..], ';');
        _ = params.next();
        while (params.next()) |param| {
            const eq = std.mem.indexOfScalar(u8, param, '=') orelse continue;
            if (std.ascii.eqlIgnoreCase(std.mem.trim(u8, param[0..eq], " \t"), "role")) {
                return std.mem.trim(u8, param[eq + 1 ..], " \t\"");
            }
        }
    }
    return "";
}

fn renderRelated(input: []const u8, options: Options, output: []u8) Outcome {
    resetEmoji();
    parts_len = 0;
    const malformed = struct {
        fn at(offset: usize) Outcome {
            return .{ .failed = .{ .offset = offset, .mode = .malformed } };
        }
    }.at;
    var boundary_buf: [DEFAULT_BOUNDARY.len]u8 = undefined;
    const boundary = readBoundary(&boundary_buf) orelse return malformed(0);
    var opening: [2 + DEFAULT_BOUNDARY.len + 2]u8 = undefined;
    opening[0] = '-';
    opening[1] = '-';
    @memcpy(opening[2..][0..boundary.len], boundary);
    opening[opening.len - 2] = '\r';
    opening[opening.len - 1] = '\n';
    var marker: [4 + DEFAULT_BOUNDARY.len]u8 = undefined;
    @memcpy(marker[0..4], "\r\n--");
    @memcpy(marker[4..], boundary);
    if (!std.mem.startsWith(u8, input, &opening)) return malformed(0);

    var cursor: usize = opening.len;
    var root: ?struct { start: usize, end: usize } = null;
    while (true) {
        const header_end = std.mem.indexOfPos(u8, input, cursor, "\r\n\r\n") orelse return malformed(cursor);
        const body_start = header_end + 4;
        var search = body_start;
        const body_end = while (std.mem.indexOfPos(u8, input, search, &marker)) |at| {
            const after = at + marker.len;
            if (after + 2 <= input.len and (std.mem.eql(u8, input[after .. after + 2], "\r\n") or
                std.mem.eql(u8, input[after .. after + 2], "--"))) break at;
            search = at + 1;
        } else return malformed(body_start);
        if (root == null) {
            root = .{ .start = body_start, .end = body_end };
        } else if (parts_len < PARTS_MAX) {
            parts[parts_len] = .{ .role = partRole(input[cursor..header_end]), .body = input[body_start..body_end] };
            parts_len += 1;
        }
        cursor = body_end + marker.len;
        if (std.mem.eql(u8, input[cursor .. cursor + 2], "--")) break;
        cursor += 2;
    }
    const r = root.?;
    return renderJson(input[0..r.end], r.start, options, output);
}

// ---------------------------------------------------------------------------
// JSON reading. Values are addressed by the index of their first byte.

fn skipWs(p: []const u8, start: usize) usize {
    var i = start;
    while (i < p.len and (p[i] == ' ' or p[i] == '\t' or p[i] == '\n' or p[i] == '\r')) i += 1;
    return i;
}

const Json = struct {
    p: []const u8,
    fail_at: *usize,

    fn fail(self: Json, at: usize) error{Malformed} {
        self.fail_at.* = at;
        return error.Malformed;
    }

    fn skipString(self: Json, start: usize) error{Malformed}!usize {
        const p = self.p;
        if (start >= p.len or p[start] != '"') return self.fail(start);
        var i = start + 1;
        while (i < p.len) {
            const c = p[i];
            if (c == '"') return i + 1;
            if (c < 0x20) return self.fail(i);
            if (c == '\\') {
                if (i + 1 >= p.len) return self.fail(i);
                i += if (p[i + 1] == 'u') 6 else 2;
                continue;
            }
            i += 1;
        }
        return self.fail(start);
    }

    fn skipValue(self: Json, start: usize) error{Malformed}!usize {
        return self.skipValueDepth(start, 0);
    }

    fn skipValueDepth(self: Json, start: usize, depth: usize) error{Malformed}!usize {
        const p = self.p;
        const i = skipWs(p, start);
        if (i >= p.len) return self.fail(i);
        switch (p[i]) {
            '"' => return self.skipString(i),
            '{', '[' => {
                if (depth >= JSON_DEPTH_MAX) return self.fail(i);
                const close: u8 = if (p[i] == '{') '}' else ']';
                var j = skipWs(p, i + 1);
                if (j < p.len and p[j] == close) return j + 1;
                while (true) {
                    if (close == '}') {
                        j = skipWs(p, try self.skipString(j));
                        if (j >= p.len or p[j] != ':') return self.fail(j);
                        j += 1;
                    }
                    j = skipWs(p, try self.skipValueDepth(j, depth + 1));
                    if (j >= p.len) return self.fail(j);
                    if (p[j] == close) return j + 1;
                    if (p[j] != ',') return self.fail(j);
                    j = skipWs(p, j + 1);
                }
            },
            't' => return self.literal(i, "true"),
            'f' => return self.literal(i, "false"),
            'n' => return self.literal(i, "null"),
            '-', '0'...'9' => {
                var j = i;
                while (j < p.len and (std.ascii.isDigit(p[j]) or p[j] == '-' or p[j] == '+' or p[j] == '.' or p[j] == 'e' or p[j] == 'E')) j += 1;
                return j;
            },
            else => return self.fail(i),
        }
    }

    fn literal(self: Json, i: usize, word: []const u8) error{Malformed}!usize {
        if (!std.mem.startsWith(u8, self.p[i..], word)) return self.fail(i);
        return i + word.len;
    }

    /// Returns the start of the value for `key` in the object at `obj`, or
    /// null if the object has no such member or the value is `null`.
    fn get(self: Json, obj: usize, key: []const u8) error{Malformed}!?usize {
        const p = self.p;
        if (obj >= p.len or p[obj] != '{') return null;
        var j = skipWs(p, obj + 1);
        if (j < p.len and p[j] == '}') return null;
        while (true) {
            const key_end = try self.skipString(j);
            const matches = key_end - j - 2 == key.len and std.mem.eql(u8, p[j + 1 .. key_end - 1], key);
            j = skipWs(p, key_end);
            if (j >= p.len or p[j] != ':') return self.fail(j);
            const value = skipWs(p, j + 1);
            if (matches) {
                if (std.mem.startsWith(u8, p[value..], "null")) return null;
                return value;
            }
            j = skipWs(p, try self.skipValue(value));
            if (j >= p.len) return self.fail(j);
            if (p[j] == '}') return null;
            if (p[j] != ',') return self.fail(j);
            j = skipWs(p, j + 1);
        }
    }

    fn arrayItem(self: Json, arr: usize, index: usize) error{Malformed}!?usize {
        const p = self.p;
        if (arr >= p.len or p[arr] != '[') return null;
        var j = skipWs(p, arr + 1);
        if (j < p.len and p[j] == ']') return null;
        var n: usize = 0;
        while (true) {
            if (n == index) return j;
            j = skipWs(p, try self.skipValue(j));
            if (j >= p.len) return self.fail(j);
            if (p[j] == ']') return null;
            if (p[j] != ',') return self.fail(j);
            j = skipWs(p, j + 1);
            n += 1;
        }
    }

    /// Reads a whole number. Returns null for a value that is not a number or
    /// does not fit.
    fn integer(self: Json, at: usize) error{Malformed}!?i64 {
        const end = try self.skipValue(at);
        return std.fmt.parseInt(i64, self.p[at..end], 10) catch null;
    }

    fn isTrue(self: Json, at: usize) bool {
        return std.mem.startsWith(u8, self.p[at..], "true");
    }

    fn stringEquals(self: Json, at: usize, s: []const u8) bool {
        const p = self.p;
        return at + s.len + 2 <= p.len and p[at] == '"' and
            std.mem.eql(u8, p[at + 1 .. at + 1 + s.len], s) and p[at + 1 + s.len] == '"';
    }

    /// Decodes a URL string into `dst`. Returns null unless it is printable
    /// ASCII without spaces, quotes, backslashes or angle brackets, and fits.
    fn decodeUrl(self: Json, at: usize, dst: []u8) ReadError!?[]const u8 {
        if (self.p[at] != '"') return null;
        var cps: [512]u32 = undefined;
        const n = self.decodeString(at, &cps) catch |err| switch (err) {
            error.TooLarge => return null,
            else => return err,
        };
        if (n > dst.len) return null;
        for (cps[0..n], 0..) |cp, i| {
            if (cp <= 0x20 or cp >= 0x7f or cp == '"' or cp == '\\' or cp == '<' or cp == '>') return null;
            dst[i] = @intCast(cp);
        }
        return dst[0..n];
    }

    /// Decodes the JSON string at `at` into code points.
    fn decodeString(self: Json, at: usize, dst: []u32) ReadError!usize {
        const p = self.p;
        if (at >= p.len or p[at] != '"') return self.fail(at);
        var i = at + 1;
        var n: usize = 0;
        while (i < p.len) {
            const c = p[i];
            if (c == '"') return n;
            if (c < 0x20) return self.fail(i);
            var cp: u21 = undefined;
            if (c == '\\') {
                if (i + 1 >= p.len) return self.fail(i);
                const e = p[i + 1];
                i += 2;
                switch (e) {
                    'n' => cp = '\n',
                    't' => cp = '\t',
                    'r' => cp = '\r',
                    'b' => cp = 0x08,
                    'f' => cp = 0x0c,
                    '"', '\\', '/' => cp = e,
                    'u' => {
                        const unit = try self.hex4(i);
                        i += 4;
                        cp = unit;
                        if (unit >= 0xd800 and unit <= 0xdbff and i + 6 <= p.len and p[i] == '\\' and p[i + 1] == 'u') {
                            const low = try self.hex4(i + 2);
                            if (low >= 0xdc00 and low <= 0xdfff) {
                                i += 6;
                                cp = 0x10000 + ((unit - 0xd800) << 10) + (low - 0xdc00);
                            }
                        }
                        if (cp >= 0xd800 and cp <= 0xdfff) cp = 0xfffd;
                    },
                    else => return self.fail(i - 2),
                }
            } else if (c < 0x80) {
                cp = c;
                i += 1;
            } else {
                const len = std.unicode.utf8ByteSequenceLength(c) catch return self.fail(i);
                if (i + len > p.len) return self.fail(i);
                cp = std.unicode.utf8Decode(p[i .. i + len]) catch return self.fail(i);
                i += len;
            }
            if (n >= dst.len) return error.TooLarge;
            dst[n] = cp;
            n += 1;
        }
        return self.fail(at);
    }

    fn hex4(self: Json, start: usize) error{Malformed}!u21 {
        if (start + 4 > self.p.len) return self.fail(start);
        var value: u21 = 0;
        for (self.p[start..][0..4]) |c| {
            const d: u21 = switch (c) {
                '0'...'9' => c - '0',
                'a'...'f' => c - 'a' + 10,
                'A'...'F' => c - 'A' + 10,
                else => return self.fail(start),
            };
            value = value * 16 + d;
        }
        return value;
    }
};

// ---------------------------------------------------------------------------
// Measuring. This mirrors the rasterizer's `drawTextWithFont`: code points
// without a glyph are skipped, and pair kerning applies between consecutive
// glyphs that are drawn. An emoji takes its own advance and breaks kerning.

const Weight = enum { regular, bold };

fn hasGlyph(cp: u32) bool {
    if (isEmojiPlaceholder(cp)) return true;
    return font_regular.glyphIndex(cp) != null and font_bold.glyphIndex(cp) != null;
}

fn measureWith(comptime font: type, cps: []const u32, size: f32) f32 {
    var units: f32 = 0;
    var emoji: f32 = 0;
    var previous: ?usize = null;
    for (cps) |cp| {
        if (isEmojiPlaceholder(cp)) {
            emoji += emojiAdvance(size);
            previous = null;
            continue;
        }
        const glyph = font.glyphIndex(cp) orelse continue;
        if (previous) |left| units += @floatFromInt(font.kerning(left, glyph));
        units += @floatFromInt(font.advances[glyph]);
        previous = glyph;
    }
    return units * size / font.UNITS_PER_EM + emoji;
}

fn measure(weight: Weight, cps: []const u32, size: f32) f32 {
    return switch (weight) {
        .regular => measureWith(font_regular, cps, size),
        .bold => measureWith(font_bold, cps, size),
    };
}

/// The baseline's offset from the top of a line box, with the font's ascent
/// and descent centred in the line as CSS does.
fn baseline(size: f32, line: f32) f32 {
    const em = font_regular.UNITS_PER_EM;
    const content = (font_regular.ASCENDER - font_regular.DESCENDER) * size / em;
    return (line - content) / 2 + font_regular.ASCENDER * size / em;
}

// ---------------------------------------------------------------------------
// Text layout. A text becomes a sequence of laid-out code points, each with a
// colour, and a list of lines indexing into it.

const Tone = enum(u8) { text, link };

const Line = struct { start: usize, end: usize };

fn Laid(comptime cap: usize) type {
    return struct {
        cps: [cap]u32,
        tone: [cap]Tone,
        lines: [cap + 1]Line,
        line_count: usize,
    };
}

var body_laid: Laid(TEXT_CAP) = undefined;
var quote_laid: Laid(QUOTE_TEXT_CAP) = undefined;
var word_buf: [TEXT_CAP]u32 = undefined;
var word_tone: [TEXT_CAP]Tone = undefined;
var word_link: [TEXT_CAP]bool = undefined;

fn isWordChar(cp: u32) bool {
    return (cp >= 'a' and cp <= 'z') or (cp >= 'A' and cp <= 'Z') or (cp >= '0' and cp <= '9') or cp == '_';
}

/// Marks the link part of one word: a mention, a hashtag, or an http(s) URL.
fn markLinks(word: []const u32, tone: []Tone) void {
    @memset(tone, .text);
    var i: usize = 0;
    while (i < word.len) : (i += 1) {
        if (i > 0 and isWordChar(word[i - 1])) continue;
        const c = word[i];
        if ((c == '@' or c == '#') and i + 1 < word.len and isWordChar(word[i + 1])) {
            if (c == '#' and word[i + 1] >= '0' and word[i + 1] <= '9') continue;
            var j = i + 1;
            while (j < word.len and isWordChar(word[j])) j += 1;
            @memset(tone[i..j], .link);
            return;
        }
        if (matchAscii(word[i..], "https://") or matchAscii(word[i..], "http://")) {
            var j = word.len;
            while (j > i and (word[j - 1] == '.' or word[j - 1] == ',' or word[j - 1] == '!' or
                word[j - 1] == '?' or word[j - 1] == ')' or word[j - 1] == ':' or word[j - 1] == ';')) j -= 1;
            @memset(tone[i..j], .link);
            return;
        }
    }
}

/// Width of laid-out code points drawn as separate runs, one per change of
/// tone, the same way lines are drawn.
fn runsWidth(cps: []const u32, tone: []const Tone, size: f32) f32 {
    var width: f32 = 0;
    var i: usize = 0;
    while (i < cps.len) {
        var j = i + 1;
        while (j < cps.len and tone[j] == tone[i]) j += 1;
        width += measure(.regular, cps[i..j], size);
        i = j;
    }
    return width;
}

/// Wraps `text` to `max_width`. Words go on the current line while they fit;
/// a word wider than a whole line is split between characters.
fn layoutText(comptime cap: usize, laid: *Laid(cap), text: Text, max_width: f32, size: f32) error{TooLarge}!void {
    const src = text.cps;
    var n: usize = 0;
    var line_count: usize = 0;
    var line_start: usize = 0;
    var i: usize = 0;
    const lines = &laid.lines;

    while (true) {
        // Collect one word of drawable characters, stopping at a space or newline.
        var wl: usize = 0;
        while (i < src.len and src[i] != ' ' and src[i] != '\t' and src[i] != '\n' and src[i] != 0x3000) : (i += 1) {
            if (src[i] == 0xa0) {
                word_buf[wl] = ' ';
                word_link[wl] = text.link[i];
                wl += 1;
                continue;
            }
            if (!hasGlyph(src[i])) continue;
            word_buf[wl] = src[i];
            word_link[wl] = text.link[i];
            wl += 1;
        }
        if (wl > 0) {
            markLinks(word_buf[0..wl], word_tone[0..wl]);
            for (word_link[0..wl], word_tone[0..wl]) |forced, *tone| {
                if (forced) tone.* = .link;
            }
            var w: usize = 0;
            while (w < wl) {
                const has_text = n > line_start;
                const sep: usize = @intFromBool(has_text);
                if (n + sep + (wl - w) > laid.cps.len) return error.TooLarge;
                if (has_text) {
                    laid.cps[n] = ' ';
                    // The space joins the run before it, so no run starts with one.
                    laid.tone[n] = laid.tone[n - 1];
                }
                @memcpy(laid.cps[n + sep ..][0 .. wl - w], word_buf[w..wl]);
                @memcpy(laid.tone[n + sep ..][0 .. wl - w], word_tone[w..wl]);
                const end = n + sep + wl - w;
                if (runsWidth(laid.cps[line_start..end], laid.tone[line_start..end], size) <= max_width) {
                    n = end;
                    break;
                }
                if (has_text) {
                    // Start a new line and try the rest of the word there.
                    lines[line_count] = .{ .start = line_start, .end = n };
                    line_count += 1;
                    line_start = n;
                    continue;
                }
                // The word alone is too wide: keep as many characters as fit, at least one.
                var take: usize = 1;
                while (take < wl - w and runsWidth(laid.cps[n .. n + take + 1], laid.tone[n .. n + take + 1], size) <= max_width) take += 1;
                n += take;
                w += take;
                lines[line_count] = .{ .start = line_start, .end = n };
                line_count += 1;
                line_start = n;
                if (w == wl) break;
            }
        }
        if (i >= src.len) break;
        if (src[i] == '\n') {
            lines[line_count] = .{ .start = line_start, .end = n };
            line_count += 1;
            line_start = n;
        }
        i += 1;
    }
    if (n > line_start or line_count == 0 or src.len > 0) {
        lines[line_count] = .{ .start = line_start, .end = n };
        line_count += 1;
    }
    // Drop trailing empty lines, then leading ones.
    while (line_count > 0 and lines[line_count - 1].start == lines[line_count - 1].end) line_count -= 1;
    var first: usize = 0;
    while (first < line_count and lines[first].start == lines[first].end) first += 1;
    if (first > 0) {
        std.mem.copyForwards(Line, lines[0 .. line_count - first], lines[first..line_count]);
        line_count -= first;
    }
    laid.line_count = line_count;
}

// ---------------------------------------------------------------------------
// SVG output

const Writer = struct {
    buf: []u8,
    len: usize = 0,

    fn write(self: *Writer, bytes: []const u8) error{TooLarge}!void {
        if (bytes.len > self.buf.len - self.len) return error.TooLarge;
        @memcpy(self.buf[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    fn int(self: *Writer, v: i64) error{TooLarge}!void {
        var tmp: [24]u8 = undefined;
        try self.write(std.fmt.bufPrint(&tmp, "{d}", .{v}) catch unreachable);
    }

    /// Writes a coordinate rounded to hundredths, without trailing zeros.
    fn num(self: *Writer, v: f32) error{TooLarge}!void {
        const hundredths: i64 = @intFromFloat(@round(v * 100));
        if (hundredths < 0) try self.write("-");
        const a: u64 = @abs(hundredths);
        try self.int(@intCast(a / 100));
        const frac = a % 100;
        if (frac != 0) {
            try self.write(".");
            try self.write(&[_]u8{'0' + @as(u8, @intCast(frac / 10))});
            if (frac % 10 != 0) try self.write(&[_]u8{'0' + @as(u8, @intCast(frac % 10))});
        }
    }

    fn escaped(self: *Writer, cps: []const u32) error{TooLarge}!void {
        for (cps) |cp| {
            switch (cp) {
                '&' => try self.write("&amp;"),
                '<' => try self.write("&lt;"),
                '>' => try self.write("&gt;"),
                else => {
                    var tmp: [4]u8 = undefined;
                    const len = std.unicode.utf8Encode(@intCast(cp), &tmp) catch continue;
                    try self.write(tmp[0..len]);
                },
            }
        }
    }

    fn base64(self: *Writer, bytes: []const u8) error{TooLarge}!void {
        const encoder = std.base64.standard.Encoder;
        const size = encoder.calcSize(bytes.len);
        if (size > self.buf.len - self.len) return error.TooLarge;
        _ = encoder.encode(self.buf[self.len..][0..size], bytes);
        self.len += size;
    }
};

/// Writes one run of text and emoji on a baseline and returns its width.
fn writeRun(w: *Writer, x: f32, y: f32, weight: Weight, size: f32, color: []const u8, cps: []const u32) error{TooLarge}!f32 {
    var px = x;
    var i: usize = 0;
    while (i < cps.len) {
        if (isEmojiPlaceholder(cps[i])) {
            try writeEmoji(w, px, y, size, cps[i] - EMOJI_BASE);
            px += emojiAdvance(size);
            i += 1;
            continue;
        }
        var j = i + 1;
        while (j < cps.len and !isEmojiPlaceholder(cps[j])) j += 1;
        px += if (kind == .related)
            try writeGlyphs(w, px, y, weight, size, color, cps[i..j])
        else
            try writeTextElement(w, px, y, weight, size, color, cps[i..j]);
        i = j;
    }
    return px - x;
}

/// Writes one `<text>` and returns its width. SVG renderers drop leading
/// spaces, so they are left out and `x` moves past them instead.
fn writeTextElement(w: *Writer, x: f32, y: f32, weight: Weight, size: f32, color: []const u8, cps: []const u32) error{TooLarge}!f32 {
    const width = measure(weight, cps, size);
    var first: usize = 0;
    while (first < cps.len and cps[first] == ' ') first += 1;
    const drawn = cps[first..];
    if (drawn.len == 0) return width;
    try w.write("<text x=\"");
    try w.num(x + width - measure(weight, drawn, size));
    try w.write("\" y=\"");
    try w.num(y);
    try w.write("\" font-size=\"");
    try w.num(size);
    if (weight == .bold) try w.write("\" font-weight=\"bold");
    try w.write("\" fill=\"");
    try w.write(color);
    try w.write("\">");
    try w.escaped(drawn);
    try w.write("</text>\n");
    return width;
}

/// Writes text as glyph outlines of the build's font in one group and returns its width.
fn writeGlyphs(w: *Writer, x: f32, y: f32, weight: Weight, size: f32, color: []const u8, cps: []const u32) error{TooLarge}!f32 {
    return switch (weight) {
        .regular => writeGlyphsWith(font_regular, w, x, y, size, color, cps),
        .bold => writeGlyphsWith(font_bold, w, x, y, size, color, cps),
    };
}

fn writeGlyphsWith(comptime font: type, w: *Writer, x: f32, y: f32, size: f32, color: []const u8, cps: []const u32) error{TooLarge}!f32 {
    var units: i64 = 0;
    var previous: ?usize = null;
    var open = false;
    for (cps) |cp| {
        const glyph = font.glyphIndex(cp) orelse continue;
        if (previous) |left| units += font.kerning(left, glyph);
        previous = glyph;
        const path = font.glyph_paths[glyph];
        if (path.len > 0) {
            if (!open) {
                try w.write("<g fill=\"");
                try w.write(color);
                try w.write("\" transform=\"translate(");
                try w.num(x);
                try w.write(" ");
                try w.num(y);
                try w.write(") scale(");
                try w.write(scaleText(font, size));
                try w.write(")\">");
                open = true;
            }
            try w.write("<path transform=\"translate(");
            try w.int(units);
            try w.write(")\" d=\"");
            try w.write(path);
            try w.write("\"/>");
        }
        units += font.advances[glyph];
    }
    if (open) try w.write("</g>\n");
    return @as(f32, @floatFromInt(units)) * size / font.UNITS_PER_EM;
}

/// `size / units_per_em` with enough digits for exact glyph placement.
fn scaleText(comptime font: type, size: f32) []const u8 {
    const S = struct {
        var buf: [32]u8 = undefined;
    };
    return std.fmt.bufPrint(&S.buf, "{d:.6}", .{size / font.UNITS_PER_EM}) catch unreachable;
}

fn writeEmoji(w: *Writer, x: f32, y: f32, size: f32, index: u32) error{TooLarge}!void {
    const image = emoji_image[index] orelse return;
    const box = size * 1.2;
    try writeImage(w, x + (emojiAdvance(size) - box) / 2, y + 0.2 * size - box, box, box, image, null, "xMidYMid meet");
}

fn writeAsciiRun(w: *Writer, x: f32, y: f32, weight: Weight, size: f32, color: []const u8, s: []const u8) error{TooLarge}!f32 {
    var cps: [64]u32 = undefined;
    for (s, 0..) |c, i| cps[i] = c;
    return writeRun(w, x, y, weight, size, color, cps[0..s.len]);
}

fn writeUtf8Run(w: *Writer, x: f32, y: f32, weight: Weight, size: f32, color: []const u8, s: []const u8) error{TooLarge}!f32 {
    var cps: [96]u32 = undefined;
    const n = utf8ToCps(s, &cps);
    return writeRun(w, x, y, weight, size, color, cps[0..n]);
}

fn utf8ToCps(s: []const u8, dst: []u32) usize {
    var n: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    while (it.nextCodepoint()) |cp| : (n += 1) dst[n] = cp;
    return n;
}

fn measureUtf8(weight: Weight, s: []const u8, size: f32) f32 {
    var cps: [96]u32 = undefined;
    return measure(weight, cps[0..utf8ToCps(s, &cps)], size);
}

fn rect(w: *Writer, x: f32, y: f32, width: f32, height: f32, radius: f32, fill: []const u8) error{TooLarge}!void {
    try w.write("<rect x=\"");
    try w.num(x);
    try w.write("\" y=\"");
    try w.num(y);
    try w.write("\" width=\"");
    try w.num(width);
    try w.write("\" height=\"");
    try w.num(height);
    if (radius > 0) {
        try w.write("\" rx=\"");
        try w.num(radius);
    }
    try w.write("\" fill=\"");
    try w.write(fill);
    try w.write("\"/>\n");
}

/// The outline of a rectangle with rounded top and bottom corners, as path
/// data.
fn roundedPath(w: *Writer, x: f32, y: f32, width: f32, height: f32, top: f32, bottom: f32) error{TooLarge}!void {
    try cornersPath(w, x, y, width, height, .{ top, top, bottom, bottom });
}

/// The outline of a rectangle with radii for the top-left, top-right,
/// bottom-right and bottom-left corners. Corners are circular arcs drawn as
/// cubic Béziers.
fn cornersPath(w: *Writer, x: f32, y: f32, width: f32, height: f32, r: [4]f32) error{TooLarge}!void {
    const k: f32 = 0.4477; // 1 - 0.5523, the cubic arc handle
    const right = x + width;
    const lower = y + height;
    try w.write("M");
    try pt(w, x + r[0], y);
    try w.write("H");
    try w.num(right - r[1]);
    if (r[1] > 0) {
        try w.write("C");
        try pt(w, right - r[1] * k, y);
        try pt(w, right, y + r[1] * k);
        try pt(w, right, y + r[1]);
    }
    try w.write("V");
    try w.num(lower - r[2]);
    if (r[2] > 0) {
        try w.write("C");
        try pt(w, right, lower - r[2] * k);
        try pt(w, right - r[2] * k, lower);
        try pt(w, right - r[2], lower);
    }
    try w.write("H");
    try w.num(x + r[3]);
    if (r[3] > 0) {
        try w.write("C");
        try pt(w, x + r[3] * k, lower);
        try pt(w, x, lower - r[3] * k);
        try pt(w, x, lower - r[3]);
    }
    try w.write("V");
    try w.num(y + r[0]);
    if (r[0] > 0) {
        try w.write("C");
        try pt(w, x, y + r[0] * k);
        try pt(w, x + r[0] * k, y);
        try pt(w, x + r[0], y);
    }
    try w.write("Z");
}

fn pt(w: *Writer, x: f32, y: f32) error{TooLarge}!void {
    try w.num(x);
    try w.write(" ");
    try w.num(y);
    try w.write(" ");
}

fn roundedShape(w: *Writer, x: f32, y: f32, width: f32, height: f32, top: f32, bottom: f32, fill: []const u8) error{TooLarge}!void {
    try w.write("<path d=\"");
    try roundedPath(w, x, y, width, height, top, bottom);
    try w.write("\" fill=\"");
    try w.write(fill);
    try w.write("\"/>\n");
}

var clip_count: u32 = 0;

/// Opens a clip path and returns its number. Close it with `</clipPath></defs>`.
fn openClip(w: *Writer) error{TooLarge}!u32 {
    const id = clip_count;
    clip_count += 1;
    try w.write("<defs><clipPath id=\"c");
    try w.int(id);
    try w.write("\">");
    return id;
}

fn writeImage(w: *Writer, x: f32, y: f32, width: f32, height: f32, image: Image, clip: ?u32, aspect: []const u8) error{TooLarge}!void {
    try w.write("<image x=\"");
    try w.num(x);
    try w.write("\" y=\"");
    try w.num(y);
    try w.write("\" width=\"");
    try w.num(width);
    try w.write("\" height=\"");
    try w.num(height);
    try w.write("\" preserveAspectRatio=\"");
    try w.write(aspect);
    if (clip) |id| {
        try w.write("\" clip-path=\"url(#c");
        try w.int(id);
        try w.write(")");
    }
    try w.write("\" href=\"data:");
    try w.write(switch (image.kind) {
        .png => "image/png",
        .jpeg => "image/jpeg",
        .svg => "image/svg+xml",
    });
    try w.write(";base64,");
    try w.base64(image.bytes);
    try w.write("\"/>\n");
}

/// Copies drawable code points into `dst`, shortening with an ellipsis so the
/// result fits `max_width`.
fn fitLabel(src: []const u32, dst: []u32, weight: Weight, size: f32, max_width: f32) []const u32 {
    var n: usize = 0;
    for (src) |cp| {
        if (!hasGlyph(cp) or n >= dst.len - 1) continue;
        dst[n] = if (cp == '\n' or cp == '\t') ' ' else cp;
        n += 1;
    }
    if (measure(weight, dst[0..n], size) <= max_width) return dst[0..n];
    while (n > 0) {
        n -= 1;
        while (n > 0 and dst[n - 1] == ' ') n -= 1;
        dst[n] = 0x2026;
        if (measure(weight, dst[0 .. n + 1], size) <= max_width) return dst[0 .. n + 1];
    }
    return dst[0..0];
}

fn writeAvatar(w: *Writer, author: Author, x: f32, y: f32, size: f32, theme: *const Theme) error{TooLarge}!void {
    const radius: f32 = if (author.square_avatar) size / 10 else size / 2;
    if (author.avatar) |image| {
        const id = try openClip(w);
        try rect(w, x, y, size, size, radius, "#000");
        try w.write("</clipPath></defs>\n");
        try writeImage(w, x, y, size, size, image, id, "xMidYMid slice");
    } else {
        try rect(w, x, y, size, size, radius, theme.placeholder);
    }
}

fn writeBadge(w: *Writer, x: f32, y: f32, size: f32, color: []const u8) error{TooLarge}!void {
    // A scalloped seal: 24 points alternating between two radii, with a check.
    const cx = x + size / 2;
    const cy = y + size / 2;
    const outer = size / 2;
    const inner = outer * 0.84;
    try w.write("<polygon points=\"");
    var k: usize = 0;
    while (k < 24) : (k += 1) {
        const r = if (k % 2 == 0) outer else inner;
        const angle = @as(f32, @floatFromInt(k)) * std.math.pi / 12.0;
        if (k > 0) try w.write(" ");
        try w.num(cx + r * @sin(angle));
        try w.write(",");
        try w.num(cy - r * @cos(angle));
    }
    try w.write("\" fill=\"");
    try w.write(color);
    try w.write("\"/>\n<polyline points=\"");
    const s = size / 20;
    const check = [_][2]f32{ .{ -4.6, 0.2 }, .{ -1.5, 3.2 }, .{ 4.6, -3.1 } };
    for (check, 0..) |p, i| {
        if (i > 0) try w.write(" ");
        try w.num(cx + p[0] * s);
        try w.write(",");
        try w.num(cy + p[1] * s);
    }
    try w.write("\" fill=\"none\" stroke=\"#ffffff\" stroke-width=\"");
    try w.num(2.2 * s);
    try w.write("\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n");
}

fn writeLines(comptime cap: usize, w: *Writer, laid: *const Laid(cap), count: usize, x: f32, top: f32, size: f32, line_height: f32, color_override: ?[]const u8, theme: *const Theme) error{TooLarge}!void {
    const base = baseline(size, line_height);
    for (laid.lines[0..count], 0..) |line, li| {
        const line_y = top + @as(f32, @floatFromInt(li)) * line_height + base;
        var px = x;
        var i = line.start;
        while (i < line.end) {
            var j = i + 1;
            while (j < line.end and laid.tone[j] == laid.tone[i]) j += 1;
            const color = color_override orelse if (laid.tone[i] == .link) theme.link else theme.text;
            px += try writeRun(w, px, line_y, .regular, size, color, laid.cps[i..j]);
            i = j;
        }
    }
}

fn writeSvg(w: *Writer, post: Post, options: Options) error{TooLarge}!void {
    const theme = options.theme;
    const width = options.width;
    const content_width = width - 2 * PAD;
    clip_count = 0;

    try layoutText(TEXT_CAP, &body_laid, post.text, content_width, BODY_SIZE);
    const line_count = body_laid.line_count;

    // Vertical positions. Each attachment follows the text, 12 points apart.
    var y: f32 = TOP + AVATAR + SECTION_GAP;
    const body_top = y;
    y += @as(f32, @floatFromInt(line_count)) * BODY_LINE;
    var any = line_count > 0;

    var media_top: f32 = 0;
    const media_height = mediaHeight(post.media[0..post.media_len], content_width);
    if (post.media_len > 0) {
        if (any) y += SECTION_GAP;
        media_top = y;
        y += media_height;
        any = true;
    }
    var poll_top: f32 = 0;
    if (post.poll) |poll| {
        if (post.media_len == 0) {
            if (any) y += SECTION_GAP;
            poll_top = y;
            y += pollHeight(poll);
            any = true;
        }
    }
    var quote_top: f32 = 0;
    var quote_layout: QuoteLayout = undefined;
    if (post.quote) |quote| {
        if (any) y += SECTION_GAP;
        quote_top = y;
        quote_layout = try layoutQuote(quote, content_width);
        y += quote_layout.height;
        any = true;
    }
    // Media, a poll or a quote each take the place of a link card.
    const card = if (post.media_len == 0 and post.poll == null and post.quote == null) post.card else null;
    var card_top: f32 = 0;
    var card_layout: CardLayout = undefined;
    if (card) |c| {
        if (any) y += SECTION_GAP;
        card_top = y;
        card_layout = try layoutCard(c, content_width, width);
        y += card_layout.height;
    }
    const meta_top = y + PAD;
    y = meta_top + META_LINE;

    var stat_count: usize = 0;
    for (post.stats) |s| {
        if (s) |v| {
            if (v > 0) stat_count += 1;
        }
    }
    const stats_layout = layoutStats(post, content_width);
    const divider_y = y + PAD;
    if (stat_count > 0) y = divider_y + 1 + PAD + stats_layout.rows * META_LINE;
    const height = y + PAD;

    const scale: f32 = @floatFromInt(options.scale);
    try w.write("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"");
    try w.int(@intFromFloat(@ceil(width * scale)));
    try w.write("\" height=\"");
    try w.int(@intFromFloat(@ceil(height * scale)));
    try w.write("\" viewBox=\"0 0 ");
    try w.num(width);
    try w.write(" ");
    try w.num(@ceil(height * scale) / scale);
    if (kind == .text) try w.write("\" font-family=\"Inter Display, Inter, sans-serif");
    try w.write("\">\n");
    try rect(w, 0, 0, width, @ceil(height * scale) / scale, 0, theme.background);

    try writeAvatar(w, post.author, PAD, TOP, AVATAR, theme);

    // Name, badge and handle.
    const header_x = PAD + AVATAR + AVATAR_GAP;
    const header_width = width - header_x - PAD;
    const badge_room: f32 = if (post.author.badge != null) BADGE_GAP + BADGE else 0;
    var label: [NAME_CAP]u32 = undefined;
    const name = fitLabel(post.author.name, &label, .bold, HEADER_SIZE, header_width - badge_room);
    const name_baseline = TOP + baseline(HEADER_SIZE, HEADER_LINE);
    const name_width = try writeRun(w, header_x, name_baseline, .bold, HEADER_SIZE, theme.text, name);
    if (post.author.badge) |color| try writeBadge(w, header_x + name_width + BADGE_GAP, TOP + (HEADER_LINE - BADGE) / 2, BADGE, color);
    var handle_label: [NAME_CAP]u32 = undefined;
    const handle = fitLabel(post.author.handle, &handle_label, .regular, HEADER_SIZE, header_width);
    _ = try writeRun(w, header_x, TOP + HEADER_LINE + baseline(HEADER_SIZE, HEADER_LINE), .regular, HEADER_SIZE, theme.secondary, handle);

    try writeLines(TEXT_CAP, w, &body_laid, line_count, PAD, body_top, BODY_SIZE, BODY_LINE, null, theme);

    if (post.media_len > 0) {
        try writeMedia(w, post.media[0..post.media_len], .{ .x = PAD, .y = media_top, .w = content_width, .h = media_height }, MEDIA_RADIUS, MEDIA_RADIUS, true, theme);
    } else if (post.poll) |poll| {
        try writePoll(w, poll, PAD, poll_top, content_width, options);
    }
    if (post.quote) |quote| try writeQuote(w, quote, &quote_layout, PAD, quote_top, content_width, post.created_at_ms, options);
    if (card) |c| try writeCard(w, c, card_layout, PAD, card_top, content_width, theme);

    // Time and views.
    const meta_baseline = meta_top + baseline(META_SIZE, META_LINE);
    var x: f32 = PAD;
    if (post.created_at_ms) |ms| {
        var tmp: [64]u8 = undefined;
        x += try writeUtf8Run(w, x, meta_baseline, .regular, META_SIZE, theme.secondary, formatTime(&tmp, ms + options.offset_ms));
    }
    if (post.views) |views| {
        if (post.created_at_ms != null) x += try writeUtf8Run(w, x, meta_baseline, .regular, META_SIZE, theme.secondary, " \u{b7} ");
        var tmp: [32]u8 = undefined;
        x += try writeAsciiRun(w, x, meta_baseline, .bold, META_SIZE, theme.text, formatCount(&tmp, views));
        _ = try writeAsciiRun(w, x, meta_baseline, .regular, META_SIZE, theme.secondary, if (views == 1) " View" else " Views");
    }

    if (stat_count > 0) {
        try rect(w, PAD, divider_y, content_width, 1, 0, theme.divider);
        try writeStats(w, post, PAD, divider_y + 1 + PAD, content_width, theme);
    }
    try w.write("</svg>\n");
}

// ---------------------------------------------------------------------------
// Media

const Cell = struct { x: f32, y: f32, w: f32, h: f32 };

fn mediaHeight(media: []const Media, width: f32) f32 {
    if (media.len == 0) return 0;
    if (media.len == 1) {
        const m = media[0];
        var ratio: f32 = 9.0 / 16.0;
        if (m.width != null and m.height != null and m.width.? > 0 and m.height.? > 0) {
            ratio = @as(f32, @floatFromInt(m.height.?)) / @as(f32, @floatFromInt(m.width.?));
        }
        return @round(width * std.math.clamp(ratio, 0.5, 1.25));
    }
    return @round(width * 9.0 / 16.0);
}

fn mediaCells(count: usize, area: Cell) [MEDIA_MAX]Cell {
    var cells: [MEDIA_MAX]Cell = undefined;
    const x = area.x;
    const y = area.y;
    const half_w = (area.w - MEDIA_GAP) / 2;
    const half_h = (area.h - MEDIA_GAP) / 2;
    const right = x + half_w + MEDIA_GAP;
    const lower = y + half_h + MEDIA_GAP;
    switch (count) {
        1 => cells[0] = area,
        2 => {
            cells[0] = .{ .x = x, .y = y, .w = half_w, .h = area.h };
            cells[1] = .{ .x = right, .y = y, .w = half_w, .h = area.h };
        },
        3 => {
            cells[0] = .{ .x = x, .y = y, .w = half_w, .h = area.h };
            cells[1] = .{ .x = right, .y = y, .w = half_w, .h = half_h };
            cells[2] = .{ .x = right, .y = lower, .w = half_w, .h = half_h };
        },
        else => {
            cells[0] = .{ .x = x, .y = y, .w = half_w, .h = half_h };
            cells[1] = .{ .x = right, .y = y, .w = half_w, .h = half_h };
            cells[2] = .{ .x = x, .y = lower, .w = half_w, .h = half_h };
            cells[3] = .{ .x = right, .y = lower, .w = half_w, .h = half_h };
        },
    }
    return cells;
}

/// Draws media cells in `area`, rounded by `top` and `bottom`. With `border`,
/// a 1-point border is drawn inside the area.
fn writeMedia(w: *Writer, media: []const Media, area_in: Cell, top: f32, bottom: f32, border: bool, theme: *const Theme) error{TooLarge}!void {
    var area = area_in;
    var r_top = top;
    var r_bottom = bottom;
    if (border) {
        try roundedShape(w, area.x, area.y, area.w, area.h, top, bottom, theme.border);
        area = .{ .x = area.x + 1, .y = area.y + 1, .w = area.w - 2, .h = area.h - 2 };
        r_top = @max(0, top - 1);
        r_bottom = @max(0, bottom - 1);
    }
    var has_image = false;
    for (media) |m| has_image = has_image or m.image != null;
    const cells = mediaCells(media.len, area);
    if (has_image) {
        // Images are clipped to the rounded area and cropped to their cells.
        const id = try openClip(w);
        try w.write("<path d=\"");
        try roundedPath(w, area.x, area.y, area.w, area.h, r_top, r_bottom);
        try w.write("\"/></clipPath></defs>\n<g clip-path=\"url(#c");
        try w.int(id);
        try w.write(")\">\n");
        try rect(w, area.x, area.y, area.w, area.h, 0, theme.background);
        for (media, 0..) |m, i| {
            const c = cells[i];
            if (m.image) |image| {
                try writeImage(w, c.x, c.y, c.w, c.h, image, null, "xMidYMid slice");
            } else {
                try rect(w, c.x, c.y, c.w, c.h, 0, theme.placeholder);
            }
        }
        try w.write("</g>\n");
    } else {
        // Without clipping: one rounded fill, split into cells by
        // background-coloured gaps.
        try roundedShape(w, area.x, area.y, area.w, area.h, r_top, r_bottom, theme.placeholder);
        if (media.len >= 2) try rect(w, cells[0].x + cells[0].w, area.y, MEDIA_GAP, area.h, 0, theme.background);
        if (media.len >= 3) {
            const gap_x = if (media.len == 3) cells[1].x else area.x;
            const gap_w = if (media.len == 3) cells[1].w else area.w;
            try rect(w, gap_x, cells[1].y + cells[1].h, gap_w, MEDIA_GAP, 0, theme.background);
        }
    }
    for (media, 0..) |m, i| {
        if (!m.video) continue;
        const c = cells[i];
        const cx = c.x + c.w / 2;
        const cy = c.y + c.h / 2;
        const r: f32 = @min(28, @min(c.w, c.h) / 4);
        try w.write("<circle cx=\"");
        try w.num(cx);
        try w.write("\" cy=\"");
        try w.num(cy);
        try w.write("\" r=\"");
        try w.num(r);
        try w.write("\" fill=\"#1d9bf0\"/>\n<polygon points=\"");
        try w.num(cx - r * 0.3);
        try w.write(",");
        try w.num(cy - r * 0.45);
        try w.write(" ");
        try w.num(cx + r * 0.48);
        try w.write(",");
        try w.num(cy);
        try w.write(" ");
        try w.num(cx - r * 0.3);
        try w.write(",");
        try w.num(cy + r * 0.45);
        try w.write("\" fill=\"#ffffff\"/>\n");
    }
}

// ---------------------------------------------------------------------------
// The quoted post: a bordered card with a small header, up to five lines of
// text, and its media flush with the card's sides below.

const QuoteLayout = struct {
    height: f32,
    lines: usize,
    clipped: bool,
    media_top: f32,
    media_height: f32,
};

fn layoutQuote(quote: Quote, width: f32) error{TooLarge}!QuoteLayout {
    const inner = width - 2 - 2 * QUOTE_PAD;
    try layoutText(QUOTE_TEXT_CAP, &quote_laid, quote.text, inner, QUOTE_SIZE);
    const lines = @min(quote_laid.line_count, QUOTE_MAX_LINES);
    var y: f32 = 1 + QUOTE_PAD + QUOTE_AVATAR;
    if (lines > 0) y += QUOTE_GAP + @as(f32, @floatFromInt(lines)) * QUOTE_LINE;
    y += QUOTE_PAD;
    const media_top = y;
    const media_height = mediaHeight(quote.media[0..quote.media_len], width - 2);
    y += media_height + 1;
    return .{
        .height = y,
        .lines = lines,
        .clipped = quote_laid.line_count > QUOTE_MAX_LINES,
        .media_top = media_top,
        .media_height = media_height,
    };
}

/// `reference_ms` is the quoting post's time: like x.com, which compares with
/// the current year, the quote's date leaves out a year that matches it.
fn writeQuote(w: *Writer, quote: Quote, layout: *const QuoteLayout, x: f32, y: f32, width: f32, reference_ms: ?i64, options: Options) error{TooLarge}!void {
    const theme = options.theme;
    try roundedShape(w, x, y, width, layout.height, MEDIA_RADIUS, MEDIA_RADIUS, theme.border);
    try roundedShape(w, x + 1, y + 1, width - 2, layout.height - 2, MEDIA_RADIUS - 1, MEDIA_RADIUS - 1, theme.background);

    // Header: avatar, name, badge, then handle and date in grey.
    const left = x + 1 + QUOTE_PAD;
    const inner = width - 2 - 2 * QUOTE_PAD;
    const row_top = y + 1 + QUOTE_PAD;
    try writeAvatar(w, quote.author, left, row_top, QUOTE_AVATAR, theme);
    const text_x = left + QUOTE_AVATAR + QUOTE_GAP;
    const text_room = inner - QUOTE_AVATAR - QUOTE_GAP;
    const line_y = row_top + (QUOTE_AVATAR - QUOTE_LINE) / 2 + baseline(QUOTE_SIZE, QUOTE_LINE);
    const badge_room: f32 = if (quote.author.badge != null) BADGE_GAP + QUOTE_BADGE else 0;
    var label: [NAME_CAP]u32 = undefined;
    const name = fitLabel(quote.author.name, &label, .bold, QUOTE_SIZE, text_room * 0.6 - badge_room);
    var px = text_x + try writeRun(w, text_x, line_y, .bold, QUOTE_SIZE, theme.text, name);
    if (quote.author.badge) |color| {
        try writeBadge(w, px + BADGE_GAP, row_top + (QUOTE_AVATAR - QUOTE_BADGE) / 2, QUOTE_BADGE, color);
        px += badge_room;
    }
    px += QUOTE_GAP;
    var meta: [NAME_CAP + 32]u32 = undefined;
    var n: usize = 0;
    for (quote.author.handle) |cp| {
        if (n >= NAME_CAP) break;
        meta[n] = cp;
        n += 1;
    }
    if (quote.created_at_ms) |ms| {
        var tmp: [32]u8 = undefined;
        var date: [32]u8 = undefined;
        const local = ms + options.offset_ms;
        const same_year = if (reference_ms) |r| civil(r + options.offset_ms).year == civil(local).year else false;
        const s = std.fmt.bufPrint(&date, " \u{b7} {s}", .{if (same_year) formatMonthDay(&tmp, local) else formatDate(&tmp, local)}) catch unreachable;
        n += utf8ToCps(s, meta[n..]);
    }
    var meta_label: [NAME_CAP + 32]u32 = undefined;
    const fitted = fitLabel(meta[0..n], &meta_label, .regular, QUOTE_SIZE, @max(0, text_x + text_room - px));
    _ = try writeRun(w, px, line_y, .regular, QUOTE_SIZE, theme.secondary, fitted);

    // Text, clamped to five lines with an ellipsis.
    const text_top = row_top + QUOTE_AVATAR + QUOTE_GAP;
    try writeClamped(w, layout.lines, layout.clipped, left, text_top, QUOTE_SIZE, QUOTE_LINE, inner, null, theme);

    if (quote.media_len > 0) {
        const area = Cell{ .x = x + 1, .y = y + layout.media_top, .w = width - 2, .h = layout.media_height };
        try writeMedia(w, quote.media[0..quote.media_len], area, 0, MEDIA_RADIUS - 1, false, theme);
    }
}

/// Draws the first `lines` lines of `quote_laid`. When the text had more,
/// the last line drawn ends in an ellipsis.
fn writeClamped(w: *Writer, lines: usize, clipped: bool, x: f32, top: f32, size: f32, line_height: f32, width: f32, color: ?[]const u8, theme: *const Theme) error{TooLarge}!void {
    if (lines == 0) return;
    try writeLines(QUOTE_TEXT_CAP, w, &quote_laid, if (clipped) lines - 1 else lines, x, top, size, line_height, color, theme);
    if (!clipped) return;
    const last = quote_laid.lines[lines - 1];
    var buf: [QUOTE_TEXT_CAP]u32 = undefined;
    var end = last.end;
    while (true) {
        const len = end - last.start;
        @memcpy(buf[0..len], quote_laid.cps[last.start..end]);
        buf[len] = 0x2026;
        if (end == last.start or measure(.regular, buf[0 .. len + 1], size) <= width) {
            const line_y = top + @as(f32, @floatFromInt(lines - 1)) * line_height + baseline(size, line_height);
            _ = try writeRun(w, x, line_y, .regular, size, color orelse theme.text, buf[0 .. len + 1]);
            return;
        }
        end -= 1;
    }
}

/// Wraps `cps` into `quote_laid` and returns how many lines to draw, at most
/// `max_lines`, and whether lines were cut.
fn layoutClamped(cps: []const u32, width: f32, size: f32, max_lines: usize) error{TooLarge}!struct { lines: usize, clipped: bool } {
    try layoutText(QUOTE_TEXT_CAP, &quote_laid, .{ .cps = cps, .link = no_links[0..cps.len] }, width, size);
    return .{ .lines = @min(quote_laid.line_count, max_lines), .clipped = quote_laid.line_count > max_lines };
}

// ---------------------------------------------------------------------------
// Link cards. A large card is a 1.91:1 image with the title in a dark pill
// over it and "From domain" below. A summary card is a square thumbnail
// beside the domain, title and description.

const CARD_ASPECT: f32 = 1.91;
const CARD_PILL: f32 = 20;
const CARD_PILL_PAD: f32 = 8;
const CARD_INSET: f32 = 12;
const CARD_SMALL_SIZE: f32 = 13;
const CARD_SMALL_LINE: f32 = 16;
// x.com shows the wider summary card from a 512-point viewport.
const CARD_WIDE_VIEWPORT: f32 = 512;

const CardLayout = struct {
    height: f32,
    thumb: f32 = 0,
    wide: bool = false,
    title_lines: usize = 0,
    description_lines: usize = 0,
    description_clipped: bool = false,
    title_clipped: bool = false,
    text_height: f32 = 0,
};

fn layoutCard(card: Card, width: f32, viewport: f32) error{TooLarge}!CardLayout {
    if (card.kind == .large) {
        const height = @round((width - 2) / CARD_ASPECT) + 2;
        return .{ .height = height + QUOTE_GAP + CARD_SMALL_LINE };
    }
    const wide = viewport >= CARD_WIDE_VIEWPORT;
    const thumb: f32 = if (wide) 130 else 90;
    var layout = CardLayout{ .height = thumb + 2, .thumb = thumb, .wide = wide };
    const text_width = width - thumb - 3 - 2 * CARD_INSET;
    var h: f32 = 0;
    if (card.domain.len > 0) h += CARD_SMALL_LINE;
    if (card.title.len > 0) {
        const t = try layoutClamped(card.title, text_width, QUOTE_SIZE, if (wide) 1 else 2);
        layout.title_lines = t.lines;
        layout.title_clipped = t.clipped;
        if (h > 0) h += 2;
        h += @as(f32, @floatFromInt(t.lines)) * QUOTE_LINE;
    }
    if (wide and card.description.len > 0) {
        const d = try layoutClamped(card.description, text_width, CARD_SMALL_SIZE, 2);
        layout.description_lines = d.lines;
        layout.description_clipped = d.clipped;
        if (h > 0) h += 2;
        h += @as(f32, @floatFromInt(d.lines)) * CARD_SMALL_LINE;
    }
    layout.text_height = h;
    return layout;
}

fn writeCard(w: *Writer, card: Card, layout: CardLayout, x: f32, y: f32, width: f32, theme: *const Theme) error{TooLarge}!void {
    const r = MEDIA_RADIUS;
    if (card.kind == .large) {
        const height = layout.height - QUOTE_GAP - CARD_SMALL_LINE;
        try roundedShape(w, x, y, width, height, r, r, theme.border);
        try writeCardImage(w, card.image, x + 1, y + 1, width - 2, height - 2, .{ r - 1, r - 1, r - 1, r - 1 }, theme);
        if (card.title.len > 0) {
            var label: [256]u32 = undefined;
            const room = width - 2 - 2 * CARD_INSET - 2 * CARD_PILL_PAD;
            const title = fitLabel(card.title, &label, .regular, CARD_SMALL_SIZE, room);
            const pill_w = measure(.regular, title, CARD_SMALL_SIZE) + 2 * CARD_PILL_PAD;
            const pill_y = y + height - 1 - CARD_INSET - CARD_PILL;
            try w.write("<rect x=\"");
            try w.num(x + 1 + CARD_INSET);
            try w.write("\" y=\"");
            try w.num(pill_y);
            try w.write("\" width=\"");
            try w.num(pill_w);
            try w.write("\" height=\"");
            try w.num(CARD_PILL);
            try w.write("\" rx=\"4\" fill=\"#000000\" fill-opacity=\"0.75\"/>\n");
            const line_y = pill_y + (CARD_PILL - CARD_SMALL_LINE) / 2 + baseline(CARD_SMALL_SIZE, CARD_SMALL_LINE);
            _ = try writeRun(w, x + 1 + CARD_INSET + CARD_PILL_PAD, line_y, .regular, CARD_SMALL_SIZE, "#ffffff", title);
        }
        if (card.domain.len > 0) {
            var from: [LABEL_CAP + 8]u32 = undefined;
            const prefix = "From ";
            for (prefix, 0..) |c, i| from[i] = c;
            const n = @min(card.domain.len, LABEL_CAP);
            @memcpy(from[prefix.len..][0..n], card.domain[0..n]);
            var label: [LABEL_CAP + 8]u32 = undefined;
            const text = fitLabel(from[0 .. prefix.len + n], &label, .regular, CARD_SMALL_SIZE, width);
            _ = try writeRun(w, x, y + height + QUOTE_GAP + baseline(CARD_SMALL_SIZE, CARD_SMALL_LINE), .regular, CARD_SMALL_SIZE, theme.secondary, text);
        }
        return;
    }
    try roundedShape(w, x, y, width, layout.height, r, r, theme.border);
    try roundedShape(w, x + 1, y + 1, width - 2, layout.height - 2, r - 1, r - 1, theme.background);
    try writeCardImage(w, card.image, x + 1, y + 1, layout.thumb, layout.thumb, .{ r - 1, 0, 0, r - 1 }, theme);
    try rect(w, x + 1 + layout.thumb, y + 1, 1, layout.thumb, 0, theme.border);
    const text_x = x + layout.thumb + 2 + CARD_INSET;
    const text_width = width - layout.thumb - 3 - 2 * CARD_INSET;
    var ty = y + 1 + (layout.thumb - layout.text_height) / 2;
    if (card.domain.len > 0) {
        var label: [LABEL_CAP]u32 = undefined;
        const domain = fitLabel(card.domain, &label, .regular, CARD_SMALL_SIZE, text_width);
        _ = try writeRun(w, text_x, ty + baseline(CARD_SMALL_SIZE, CARD_SMALL_LINE), .regular, CARD_SMALL_SIZE, theme.secondary, domain);
        ty += CARD_SMALL_LINE + 2;
    }
    if (layout.title_lines > 0) {
        _ = try layoutClamped(card.title, text_width, QUOTE_SIZE, layout.title_lines);
        try writeClamped(w, layout.title_lines, layout.title_clipped, text_x, ty, QUOTE_SIZE, QUOTE_LINE, text_width, theme.text, theme);
        ty += @as(f32, @floatFromInt(layout.title_lines)) * QUOTE_LINE + 2;
    }
    if (layout.description_lines > 0) {
        _ = try layoutClamped(card.description, text_width, CARD_SMALL_SIZE, layout.description_lines);
        try writeClamped(w, layout.description_lines, layout.description_clipped, text_x, ty, CARD_SMALL_SIZE, CARD_SMALL_LINE, text_width, theme.secondary, theme);
    }
}

/// The card's image, cropped to fill a box with the given corner radii, or a
/// placeholder of that shape.
fn writeCardImage(w: *Writer, image: ?Image, x: f32, y: f32, width: f32, height: f32, radii: [4]f32, theme: *const Theme) error{TooLarge}!void {
    if (image) |img| {
        const id = try openClip(w);
        try w.write("<path d=\"");
        try cornersPath(w, x, y, width, height, radii);
        try w.write("\"/></clipPath></defs>\n");
        try writeImage(w, x, y, width, height, img, id, "xMidYMid slice");
    } else {
        try w.write("<path d=\"");
        try cornersPath(w, x, y, width, height, radii);
        try w.write("\" fill=\"");
        try w.write(theme.placeholder);
        try w.write("\"/>\n");
    }
}

// ---------------------------------------------------------------------------
// Polls

fn pollHeight(poll: Poll) f32 {
    const n: f32 = @floatFromInt(poll.len);
    return n * POLL_ROW + (n - 1) * POLL_ROW_GAP + POLL_FOOTER_GAP + POLL_FOOTER_LINE;
}

fn writePoll(w: *Writer, poll: Poll, x: f32, y: f32, width: f32, options: Options) error{TooLarge}!void {
    const theme = options.theme;
    var total: u64 = 0;
    for (poll.counts[0..poll.len]) |c| total += c;
    const results = total > 0;
    var winner: usize = 0;
    for (poll.counts[0..poll.len], 0..) |c, i| {
        if (c > poll.counts[winner]) winner = i;
    }
    const radius = POLL_ROW / 2;
    for (0..poll.len) |i| {
        const row_y = y + @as(f32, @floatFromInt(i)) * (POLL_ROW + POLL_ROW_GAP);
        const is_winner = results and i == winner;
        try roundedShape(w, x, row_y, width, POLL_ROW, radius, radius, theme.border);
        try roundedShape(w, x + 1, row_y + 1, width - 2, POLL_ROW - 2, radius - 1, radius - 1, theme.background);
        if (results and poll.counts[i] > 0) {
            const share = @as(f32, @floatFromInt(poll.counts[i])) / @as(f32, @floatFromInt(total));
            const bar = @max((width - 2) * share, 2);
            const r = @min(radius - 1, bar / 2);
            try roundedShape(w, x + 1, row_y + 1, bar, POLL_ROW - 2, r, r, if (is_winner) "#1d9bf0" else theme.poll_bar);
        }
        const weight: Weight = if (!results or is_winner) .bold else .regular;
        const color = if (results) theme.text else theme.link;
        var label: [LABEL_CAP + 1]u32 = undefined;
        const text = fitLabel(poll.labels[i], &label, weight, QUOTE_SIZE, width - POLL_LABEL_RESERVE);
        const line_y = row_y + (POLL_ROW - QUOTE_LINE) / 2 + baseline(QUOTE_SIZE, QUOTE_LINE);
        _ = try writeRun(w, x + POLL_PAD_X, line_y, weight, QUOTE_SIZE, color, text);
        if (results) {
            var tmp: [16]u8 = undefined;
            const pct = formatPercent(&tmp, poll.counts[i], total);
            const pct_weight: Weight = if (is_winner) .bold else .regular;
            const pct_x = x + width - POLL_PAD_X - measureUtf8(pct_weight, pct, QUOTE_SIZE);
            _ = try writeUtf8Run(w, pct_x, line_y, pct_weight, QUOTE_SIZE, theme.text, pct);
        }
    }
    // Footer: "3,289 votes · Final results".
    const n: f32 = @floatFromInt(poll.len);
    const footer_top = y + n * POLL_ROW + (n - 1) * POLL_ROW_GAP + POLL_FOOTER_GAP;
    const footer_y = footer_top + baseline(POLL_FOOTER_SIZE, POLL_FOOTER_LINE);
    var votes_buf: [32]u8 = undefined;
    var footer: [96]u8 = undefined;
    var date_buf: [32]u8 = undefined;
    const votes = formatGrouped(&votes_buf, total);
    const unit = if (total == 1) "vote" else "votes";
    const text = if (poll.final)
        std.fmt.bufPrint(&footer, "{s} {s} \u{b7} Final results", .{ votes, unit }) catch unreachable
    else if (poll.ends_at_ms) |ends|
        std.fmt.bufPrint(&footer, "{s} {s} \u{b7} Ends {s}", .{ votes, unit, formatDate(&date_buf, ends + options.offset_ms) }) catch unreachable
    else
        std.fmt.bufPrint(&footer, "{s} {s}", .{ votes, unit }) catch unreachable;
    _ = try writeUtf8Run(w, x, footer_y, .regular, POLL_FOOTER_SIZE, theme.secondary, text);
}

// ---------------------------------------------------------------------------
// Engagement counts: "410 Reposts  27 Quotes  2,926 Likes", wrapping rows.

const StatsLayout = struct { rows: f32 };

fn statLabel(i: usize, v: i64) []const u8 {
    return if (v == 1) STAT_SINGULAR[i] else STAT_LABELS[i];
}

fn statWidth(post: Post, i: usize) f32 {
    var tmp: [32]u8 = undefined;
    const v = post.stats[i].?;
    return measureUtf8(.bold, formatCount(&tmp, v), META_SIZE) + measureUtf8(.regular, statLabel(i, v), META_SIZE);
}

fn layoutStats(post: Post, width: f32) StatsLayout {
    var rows: f32 = 0;
    var x: f32 = 0;
    for (0..5) |i| {
        const v = post.stats[i] orelse continue;
        if (v <= 0) continue;
        const item = statWidth(post, i);
        if (rows == 0 or (x > 0 and x + STAT_GAP + item > width)) {
            rows += 1;
            x = item;
        } else {
            x += STAT_GAP + item;
        }
    }
    return .{ .rows = rows };
}

fn writeStats(w: *Writer, post: Post, left: f32, top: f32, width: f32, theme: *const Theme) error{TooLarge}!void {
    var row: f32 = -1;
    var x: f32 = 0;
    for (0..5) |i| {
        const v = post.stats[i] orelse continue;
        if (v <= 0) continue;
        const item = statWidth(post, i);
        if (row < 0 or (x > 0 and x + STAT_GAP + item > width)) {
            row += 1;
            x = 0;
        } else {
            x += STAT_GAP;
        }
        const y = top + row * META_LINE + baseline(META_SIZE, META_LINE);
        var tmp: [32]u8 = undefined;
        var px = left + x;
        px += try writeAsciiRun(w, px, y, .bold, META_SIZE, theme.text, formatCount(&tmp, v));
        _ = try writeAsciiRun(w, px, y, .regular, META_SIZE, theme.secondary, statLabel(i, v));
        x += item;
    }
}

// ---------------------------------------------------------------------------
// The image URL list

const TWEMOJI_BASE = "https://abs-0.twimg.com/emoji/v2/svg/";
const IMAGE_HOST = "https://pbs.twimg.com/";

fn writeImageUrls(w: *Writer, post: Post) error{TooLarge}!void {
    try writeAvatarUrl(w, post.author.avatar_url, "_reasonably_small", "avatar");
    try writeMediaUrls(w, post.media[0..post.media_len], if (post.media_len == 1) "medium" else "small", "media");
    if (post.quote) |quote| {
        try writeAvatarUrl(w, quote.author.avatar_url, "_bigger", "quote-avatar");
        try writeMediaUrls(w, quote.media[0..quote.media_len], "small", "quote-media");
    } else if (post.media_len == 0 and post.poll == null) {
        if (post.card) |card| {
            if (card.image_url) |url| {
                if (std.mem.startsWith(u8, url, IMAGE_HOST)) {
                    try w.write(url);
                    try w.write("\t");
                    try w.write(imageType(url));
                    try w.write(";role=card-image\n");
                }
            }
        }
    }
    for (0..emoji_len) |i| {
        const key = emoji_keys[i][0..emoji_key_len[i]];
        try w.write(TWEMOJI_BASE);
        try w.write(key);
        try w.write(".svg\timage/svg+xml;role=emoji-");
        try w.write(key);
        try w.write("\n");
    }
}

fn imageType(url: []const u8) []const u8 {
    const query = std.mem.indexOfScalar(u8, url, '?') orelse url.len;
    const png = std.ascii.endsWithIgnoreCase(url[0..query], ".png") or std.mem.indexOf(u8, url[query..], "format=png") != null;
    return if (png) "image/png" else "image/jpeg";
}

/// The avatar URL at a larger size: X's `_normal` file is 48 pixels.
fn writeAvatarUrl(w: *Writer, maybe_url: ?[]const u8, size: []const u8, role: []const u8) error{TooLarge}!void {
    const url = maybe_url orelse return;
    if (!std.mem.startsWith(u8, url, IMAGE_HOST)) return;
    if (std.mem.lastIndexOf(u8, url, "_normal.")) |at| {
        try w.write(url[0..at]);
        try w.write(size);
        try w.write(url[at + "_normal".len ..]);
    } else try w.write(url);
    try w.write("\t");
    try w.write(imageType(url));
    try w.write(";role=");
    try w.write(role);
    try w.write("\n");
}

fn writeMediaUrls(w: *Writer, media: []const Media, size: []const u8, role: []const u8) error{TooLarge}!void {
    for (media, 0..) |m, i| {
        const url = m.url orelse continue;
        if (!std.mem.startsWith(u8, url, IMAGE_HOST)) continue;
        try w.write(url);
        if (std.mem.indexOfScalar(u8, url, '?') == null) {
            try w.write("?name=");
            try w.write(size);
        }
        try w.write("\t");
        try w.write(imageType(url));
        try w.write(";role=");
        try w.write(role);
        try w.int(@intCast(i + 1));
        try w.write("\n");
    }
}

// ---------------------------------------------------------------------------
// Formatting

/// Formats a count as x.com does: `2,926` below ten thousand, then `12.3K`,
/// `1.1M` and `2.4B`, rounded down to one decimal.
fn formatCount(buf: []u8, value: i64) []const u8 {
    const v: u64 = if (value < 0) 0 else @intCast(value);
    if (v < 10_000) return formatGrouped(buf, v);
    const unit: u64, const suffix: []const u8 = if (v < 1_000_000)
        .{ 1000, "K" }
    else if (v < 1_000_000_000)
        .{ 1_000_000, "M" }
    else
        .{ 1_000_000_000, "B" };
    const tenths = v * 10 / unit;
    if (tenths % 10 == 0) return std.fmt.bufPrint(buf, "{d}{s}", .{ tenths / 10, suffix }) catch unreachable;
    return std.fmt.bufPrint(buf, "{d}.{d}{s}", .{ tenths / 10, tenths % 10, suffix }) catch unreachable;
}

/// A whole number with thousands separators: `17,502,391`.
fn formatGrouped(buf: []u8, v: u64) []const u8 {
    var digits: [24]u8 = undefined;
    const s = std.fmt.bufPrint(&digits, "{d}", .{v}) catch unreachable;
    var n: usize = 0;
    for (s, 0..) |c, i| {
        if (i > 0 and (s.len - i) % 3 == 0) {
            buf[n] = ',';
            n += 1;
        }
        buf[n] = c;
        n += 1;
    }
    return buf[0..n];
}

/// A share as a percentage with at most one decimal: `57.5%`, `20%`.
fn formatPercent(buf: []u8, count: u64, total: u64) []const u8 {
    const tenths = (count * 2000 + total) / (2 * total);
    if (tenths % 10 == 0) return std.fmt.bufPrint(buf, "{d}%", .{tenths / 10}) catch unreachable;
    return std.fmt.bufPrint(buf, "{d}.{d}%", .{ tenths / 10, tenths % 10 }) catch unreachable;
}

const MONTHS = [12][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };

const Civil = struct { year: i64, month: usize, day: i64, hour: u64, minute: u64 };

/// Civil date and time from milliseconds since 1970 (Howard Hinnant's
/// algorithm).
fn civil(ms: i64) Civil {
    const secs = @divFloor(ms, 1000);
    const days = @divFloor(secs, 86400);
    const day_secs: u64 = @intCast(secs - days * 86400);
    const z = days + 719468;
    const era = @divFloor(z, 146097);
    const doe: i64 = z - era * 146097;
    const yoe = @divFloor(doe - @divFloor(doe, 1460) + @divFloor(doe, 36524) - @divFloor(doe, 146096), 365);
    const doy = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp = @divFloor(5 * doy + 2, 153);
    const day = doy - @divFloor(153 * mp + 2, 5) + 1;
    const month: usize = @intCast(if (mp < 10) mp + 3 else mp - 9);
    const year = yoe + era * 400 + @as(i64, if (month <= 2) 1 else 0);
    return .{ .year = year, .month = month, .day = day, .hour = day_secs / 3600, .minute = day_secs % 3600 / 60 };
}

/// Days since 1970-01-01 for a civil date.
fn daysFromCivil(year_in: i64, month: i64, day: i64) i64 {
    const year = if (month <= 2) year_in - 1 else year_in;
    const era = @divFloor(year, 400);
    const yoe = year - era * 400;
    const mp = if (month > 2) month - 3 else month + 9;
    const doy = @divFloor(153 * mp + 2, 5) + day - 1;
    const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    return era * 146097 + doe - 719468;
}

/// Reads an ISO 8601 UTC time such as `"2025-05-22T02:52:08Z"`.
fn parseIsoTime(p: []const u8, at: usize) ?i64 {
    if (at + 22 > p.len or p[at] != '"') return null;
    const s = p[at + 1 .. at + 21];
    if (s[4] != '-' or s[7] != '-' or s[10] != 'T' or s[13] != ':' or s[16] != ':' or s[19] != 'Z') return null;
    const year = std.fmt.parseInt(i64, s[0..4], 10) catch return null;
    const month = std.fmt.parseInt(i64, s[5..7], 10) catch return null;
    const day = std.fmt.parseInt(i64, s[8..10], 10) catch return null;
    const hour = std.fmt.parseInt(i64, s[11..13], 10) catch return null;
    const minute = std.fmt.parseInt(i64, s[14..16], 10) catch return null;
    const second = std.fmt.parseInt(i64, s[17..19], 10) catch return null;
    if (month < 1 or month > 12 or day < 1 or day > 31 or hour > 23 or minute > 59 or second > 60) return null;
    return ((daysFromCivil(year, month, day) * 24 + hour) * 60 + minute) * 60_000 + second * 1000;
}

/// Formats milliseconds since 1970 as `4:45 PM · Nov 13, 2026`.
fn formatTime(buf: []u8, ms: i64) []const u8 {
    const c = civil(ms);
    const hour12 = if (c.hour % 12 == 0) 12 else c.hour % 12;
    const half = if (c.hour < 12) "AM" else "PM";
    return std.fmt.bufPrint(buf, "{d}:{d:0>2} {s} \u{b7} {s} {d}, {d}", .{ hour12, c.minute, half, MONTHS[c.month - 1], c.day, c.year }) catch unreachable;
}

/// Formats milliseconds since 1970 as `Nov 13`.
fn formatMonthDay(buf: []u8, ms: i64) []const u8 {
    const c = civil(ms);
    return std.fmt.bufPrint(buf, "{s} {d}", .{ MONTHS[c.month - 1], c.day }) catch unreachable;
}

/// Formats milliseconds since 1970 as `Nov 13, 2026`.
fn formatDate(buf: []u8, ms: i64) []const u8 {
    const c = civil(ms);
    return std.fmt.bufPrint(buf, "{s} {d}, {d}", .{ MONTHS[c.month - 1], c.day, c.year }) catch unreachable;
}

// ---------------------------------------------------------------------------
// Tests. They run once per build; each test says which builds it covers.

const testing = std.testing;

var test_out: [2 * 1024 * 1024]u8 = undefined;

fn testRender(json: []const u8, options: Options) ![]const u8 {
    return switch (renderPost(json, options, &test_out)) {
        .ok => |len| test_out[0..len],
        .failed => error.Failed,
    };
}

const test_options = Options{ .width = 390, .scale = 1, .theme = &LIGHT };

fn cpsOf(comptime s: []const u8) [std.unicode.utf8CountCodepoints(s) catch unreachable]u32 {
    var out: [std.unicode.utf8CountCodepoints(s) catch unreachable]u32 = undefined;
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    var i: usize = 0;
    while (it.nextCodepoint()) |cp| : (i += 1) out[i] = cp;
    return out;
}

/// A related body with the default boundary: the JSON root, then each part
/// as `role` and bytes.
fn relatedBody(buf: []u8, json: []const u8, images: []const [2][]const u8) []const u8 {
    var n: usize = 0;
    const B = "--" ++ DEFAULT_BOUNDARY;
    const add = struct {
        fn f(dst: []u8, at: *usize, bytes: []const u8) void {
            @memcpy(dst[at.*..][0..bytes.len], bytes);
            at.* += bytes.len;
        }
    }.f;
    add(buf, &n, B ++ "\r\nContent-Type: application/json\r\n\r\n");
    add(buf, &n, json);
    for (images) |image| {
        add(buf, &n, "\r\n" ++ B ++ "\r\nContent-Type: image/png;role=");
        add(buf, &n, image[0]);
        add(buf, &n, "\r\n\r\n");
        add(buf, &n, image[1]);
    }
    add(buf, &n, "\r\n" ++ B ++ "--\r\n");
    return buf[0..n];
}

const NASA_JSON =
    \\{"id":"2119833829389041896","url":"https://x.com/NASA/status/2119833829389041896","created_at_ms":1794242744000,"lang":"en",
    \\"text":"The weekend ends. The mission keeps going.\n\nThis is what American ambition looks like. \ud83c\uddfa\ud83c\uddf8\ud83d\ude80 https://t.co/C5d5Z0imPm","display_text_range":[0,90],
    \\"author":{"id":"11348282","name":"NASA","screen_name":"NASA","avatar_url":"https://pbs.twimg.com/profile_images/1/a_normal.jpg","profile_image_shape":"Square","is_blue_verified":true,"verified_type":"Government"},
    \\"counts":{"replies":115,"reposts":410,"quotes":27,"likes":2926,"bookmarks":190,"views":1119698},
    \\"media":[{"type":"video","url":"https://pbs.twimg.com/x.jpg","width":3840,"height":2160,"indices":[91,114]}],
    \\"urls":[],"quote":null,"poll":null,"card":null}
;

test "counts, votes and shares are formatted like x.com" {
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("0", formatCount(&buf, 0));
    try testing.expectEqualStrings("410", formatCount(&buf, 410));
    try testing.expectEqualStrings("2,926", formatCount(&buf, 2926));
    try testing.expectEqualStrings("10K", formatCount(&buf, 10_049));
    try testing.expectEqualStrings("12.3K", formatCount(&buf, 12_399));
    try testing.expectEqualStrings("1.1M", formatCount(&buf, 1_119_698));
    try testing.expectEqualStrings("999.9K", formatCount(&buf, 999_999));
    try testing.expectEqualStrings("2B", formatCount(&buf, 2_000_000_000));
    try testing.expectEqualStrings("17,502,391", formatGrouped(&buf, 17_502_391));
    try testing.expectEqualStrings("43.8%", formatPercent(&buf, 1441, 3289));
    try testing.expectEqualStrings("50%", formatPercent(&buf, 1, 2));
    try testing.expectEqualStrings("100%", formatPercent(&buf, 7, 7));
}

test "times are formatted and parsed in UTC" {
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("12:00 AM \u{b7} Jan 1, 1970", formatTime(&buf, 0));
    try testing.expectEqualStrings("4:45 PM \u{b7} Nov 9, 2026", formatTime(&buf, 1794242744000));
    try testing.expectEqualStrings("11:59 PM \u{b7} Feb 29, 2024", formatTime(&buf, 1709251199000));
    try testing.expectEqualStrings("Nov 9", formatMonthDay(&buf, 1794242744000));
    const iso = "\"2025-05-22T02:52:08Z\"";
    try testing.expectEqual(@as(?i64, 1747882328000), parseIsoTime(iso, 0));
    try testing.expectEqual(@as(?i64, null), parseIsoTime("\"2025-05-22 02:52:08\"", 0));
}

test "HTML escapes in post text are decoded" {
    var cps = cpsOf("a &amp; b &lt;c&gt; &amp;amp;");
    const n = unescapeHtml(&cps);
    const want = cpsOf("a & b <c> &amp;");
    try testing.expectEqualSlices(u32, &want, cps[0..n]);
}

test "emoji clusters get Twemoji file names" {
    const cases = [_]struct { text: []const u8, key: []const u8 }{
        .{ .text = "\u{1F680}", .key = "1f680" },
        .{ .text = "\u{1F1FA}\u{1F1F8}", .key = "1f1fa-1f1f8" },
        .{ .text = "\u{1F468}\u{200D}\u{1F373}", .key = "1f468-200d-1f373" },
        .{ .text = "\u{2764}\u{FE0F}", .key = "2764" },
        .{ .text = "\u{1F44D}\u{1F3FD}", .key = "1f44d-1f3fd" },
        .{ .text = "#\u{FE0F}\u{20E3}", .key = "23-20e3" },
        .{ .text = "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}", .key = "1f3f3-fe0f-200d-1f308" },
    };
    for (cases) |c| {
        var cps: [16]u32 = undefined;
        const n = utf8ToCps(c.text, &cps);
        try testing.expectEqual(n, emojiClusterLen(cps[0..n]));
        var key: [EMOJI_KEY_MAX]u8 = undefined;
        try testing.expectEqualStrings(c.key, emojiKey(cps[0..n], &key).?);
    }
    // Text-presentation symbols stay text without U+FE0F.
    const heart = [_]u32{ 0x2764, ' ' };
    try testing.expectEqual(@as(usize, 0), emojiClusterLen(&heart));
    const digit = [_]u32{ '1', '2' };
    try testing.expectEqual(@as(usize, 0), emojiClusterLen(&digit));
}

test "styled letters and digits fold to plain ones" {
    var cps = cpsOf("\u{1D7F1}\u{1D7F3},\u{1D400}\u{1D41A} \u{FF21}");
    var flags = [_]bool{false} ** cps.len;
    resetEmoji();
    const n = prepare(&cps, &flags);
    const want = cpsOf("57,Aa A");
    try testing.expectEqualSlices(u32, &want, cps[0..n]);
}

test "links show their display form in link colour" {
    resetEmoji();
    links[0] = .{ .url = "https://t.co/x", .display = &cpsOf("example.com/a\u{2026}") };
    const src = cpsOf("see https://t.co/x now");
    var dst: [64]u32 = undefined;
    var flags: [64]bool = undefined;
    const n = try substituteLinks(&src, links[0..1], &dst, &flags);
    const want = cpsOf("see example.com/a\u{2026} now");
    try testing.expectEqualSlices(u32, &want, dst[0..n]);
    try testing.expect(!flags[3] and flags[4] and flags[17] and !flags[18]);
}

test "mentions, hashtags and links are marked" {
    const word = cpsOf("(@NASA_Gov),");
    var tone: [word.len]Tone = undefined;
    markLinks(&word, &tone);
    for (tone, 0..) |t, i| try testing.expectEqual(i >= 1 and i <= 9, t == .link);

    const url = cpsOf("https://t.co/abc.");
    var url_tone: [url.len]Tone = undefined;
    markLinks(&url, &url_tone);
    try testing.expectEqual(Tone.link, url_tone[url.len - 2]);
    try testing.expectEqual(Tone.text, url_tone[url.len - 1]);
}

test "body lines never exceed the width and keep every word" {
    const text = cpsOf("The weekend ends. The mission keeps going.\n\nThis is what American ambition looks like with a supercalifragilisticexpialidociousword @NASA.");
    const max: f32 = 200;
    try layoutText(TEXT_CAP, &body_laid, .{ .cps = &text, .link = no_links[0..text.len] }, max, BODY_SIZE);
    const laid = &body_laid;
    try testing.expect(laid.line_count >= 5);
    var words: usize = 0;
    var blank: usize = 0;
    for (laid.lines[0..laid.line_count]) |line| {
        try testing.expect(runsWidth(laid.cps[line.start..line.end], laid.tone[line.start..line.end], BODY_SIZE) <= max);
        if (line.start == line.end) blank += 1;
        var i = line.start;
        while (i < line.end) : (i += 1) {
            if (laid.cps[i] != ' ' and (i == line.start or laid.cps[i - 1] == ' ')) words += 1;
        }
    }
    try testing.expectEqual(@as(usize, 1), blank);
    try testing.expect(words > 18);
}

test "text build: the post renders as <text> with placeholders" {
    if (kind != .text) return error.SkipZigTest;
    const svg = try testRender(NASA_JSON, test_options);
    try testing.expect(std.mem.startsWith(u8, svg, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"390\""));
    try testing.expect(std.mem.indexOf(u8, svg, "font-weight=\"bold\" fill=\"#0f1419\">NASA</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">@NASA</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, "fill=\"#829aab\"") != null);
    // The media link is hidden and emoji have no images, so both are left out.
    try testing.expect(std.mem.indexOf(u8, svg, "t.co") == null);
    try testing.expect(std.mem.indexOf(u8, svg, ">This is what American ambition looks like.</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">4:45 PM \u{b7} Nov 9, 2026</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">1.1M</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">Bookmarks</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, "<image") == null);
    try testing.expect(std.mem.indexOf(u8, svg, "clip-path") == null);
    // Renderers drop a <text>'s leading spaces, so no run may start with one.
    try testing.expect(std.mem.indexOf(u8, svg, "\"> ") == null);
    try testing.expect(std.mem.endsWith(u8, svg, "</svg>\n"));
}

test "text build: the time zone offset moves the time" {
    if (kind != .text) return error.SkipZigTest;
    var options = test_options;
    options.offset_ms = -5 * 60 * 60_000;
    const svg = try testRender(NASA_JSON, options);
    try testing.expect(std.mem.indexOf(u8, svg, ">11:45 AM \u{b7} Nov 9, 2026</text>") != null);
}

test "text build: quote, poll and card" {
    if (kind != .text) return error.SkipZigTest;
    const quote_json =
        \\{"text":"Look","created_at_ms":1794242744000,"author":{"screen_name":"a","name":"A"},"media":[],"urls":[],
        \\"quote":{"text":"one\ntwo\nthree\nfour\nfive\nsix","created_at_ms":1794000000000,"author":{"screen_name":"b","name":"Bee"},"media":[{"type":"photo","width":10,"height":10}]},
        \\"poll":null,"card":{"type":"summary","title":"Ignored","domain":"x.test"}}
    ;
    const svg = try testRender(quote_json, test_options);
    try testing.expect(std.mem.indexOf(u8, svg, ">Bee</text>") != null);
    // Same year as the post, so no year.
    try testing.expect(std.mem.indexOf(u8, svg, ">@b \u{b7} Nov 6</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">four</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">five\u{2026}</text>") != null);
    try testing.expect(std.mem.indexOf(u8, svg, ">six</text>") == null);
    // A quote takes the card's place.
    try testing.expect(std.mem.indexOf(u8, svg, "Ignored") == null);

    const poll_json =
        \\{"text":"Q?","author":{"screen_name":"a"},"poll":{"choices":[{"label":"Yes","count":3},{"label":"No","count":1}],"final":true}}
    ;
    const poll_svg = try testRender(poll_json, test_options);
    try testing.expect(std.mem.indexOf(u8, poll_svg, "font-weight=\"bold\" fill=\"#0f1419\">Yes</text>") != null);
    try testing.expect(std.mem.indexOf(u8, poll_svg, ">75%</text>") != null);
    try testing.expect(std.mem.indexOf(u8, poll_svg, ">4 votes \u{b7} Final results</text>") != null);

    const open_json =
        \\{"text":"Q?","author":{"screen_name":"a"},"poll":{"choices":[{"label":"Yes","count":0},{"label":"No","count":null}],"final":false,"ends_at":"2026-11-18T10:00:00Z"}}
    ;
    const open_svg = try testRender(open_json, test_options);
    try testing.expect(std.mem.indexOf(u8, open_svg, "fill=\"#1d9bf0\">Yes</text>") != null);
    try testing.expect(std.mem.indexOf(u8, open_svg, "%") == null);
    try testing.expect(std.mem.indexOf(u8, open_svg, ">0 votes \u{b7} Ends Nov 18, 2026</text>") != null);

    const card_json =
        \\{"text":"read https://t.co/c","author":{"screen_name":"a"},"urls":[{"url":"https://t.co/c","display_url":"example.com/post"}],
        \\"card":{"type":"summary_large_image","title":"A &amp; title","domain":"example.com","image":{"url":"https://pbs.twimg.com/card_img/1"}}}
    ;
    const card_svg = try testRender(card_json, test_options);
    try testing.expect(std.mem.indexOf(u8, card_svg, "fill=\"#1d9bf0\">example.com/post</text>") != null);
    try testing.expect(std.mem.indexOf(u8, card_svg, "fill=\"#ffffff\">A &amp;amp; title</text>") != null);
    try testing.expect(std.mem.indexOf(u8, card_svg, ">From example.com</text>") != null);
}

test "text build: malformed and incomplete posts are rejected" {
    if (kind != .text) return error.SkipZigTest;
    var out: [4096]u8 = undefined;
    const cases = [_]struct { json: []const u8, mode: Failure, offset: usize }{
        .{ .json = "{\"text\":\"hi\",", .mode = .malformed, .offset = 13 },
        .{ .json = "{\"author\":{\"screen_name\":\"a\"}}", .mode = .missing_field, .offset = 0 },
        .{ .json = "{\"text\":\"hi\"}", .mode = .missing_field, .offset = 0 },
        .{ .json = "{\"text\":\"hi\",\"author\":{\"name\":\"A\"}}", .mode = .missing_field, .offset = 22 },
        .{ .json = "[]", .mode = .malformed, .offset = 0 },
    };
    for (cases) |c| {
        const outcome = renderPost(c.json, test_options, &out);
        try testing.expectEqual(c.mode, outcome.failed.mode);
        try testing.expectEqual(c.offset, outcome.failed.offset);
    }
    // A quote missing its author is left out instead of failing the post.
    _ = try testRender("{\"text\":\"hi\",\"author\":{\"screen_name\":\"a\"},\"quote\":{\"text\":\"q\"}}", test_options);
    const outcome = renderPost("{\"text\":\"hi\",\"author\":{\"screen_name\":\"a\"}}", test_options, out[0..100]);
    try testing.expectEqual(Failure.too_large, outcome.failed.mode);
}

test "related build: images, emoji and glyph paths" {
    if (kind != .related) return error.SkipZigTest;
    const png = "\x89PNG\r\n\x1a\nfake";
    const svg_emoji = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 36 36\"/>";
    var body_buf: [8192]u8 = undefined;
    const body = relatedBody(&body_buf, NASA_JSON, &.{
        .{ "avatar", png },
        .{ "media1", "\xff\xd8\xffjpeg" },
        .{ "emoji-1f680", svg_emoji },
        // SVG is refused anywhere but emoji, and unknown bytes are ignored.
        .{ "media2", svg_emoji },
        .{ "emoji-1f1fa-1f1f8", "GIF89a" },
    });
    const svg = switch (renderRelated(body, test_options, &test_out)) {
        .ok => |len| test_out[0..len],
        .failed => return error.Failed,
    };
    try testing.expect(std.mem.indexOf(u8, svg, "<text") == null);
    try testing.expect(std.mem.indexOf(u8, svg, "font-family") == null);
    try testing.expect(std.mem.indexOf(u8, svg, "<g fill=\"#0f1419\" transform=\"translate(") != null);
    try testing.expect(std.mem.indexOf(u8, svg, "href=\"data:image/png;base64,iVBORw0KGgpmYWtl\"") != null);
    try testing.expect(std.mem.indexOf(u8, svg, "href=\"data:image/jpeg;base64,") != null);
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, svg, "data:image/svg+xml;base64,"));
    try testing.expectEqual(@as(usize, 3), std.mem.count(u8, svg, "<image "));
    try testing.expect(std.mem.indexOf(u8, svg, "clip-path=\"url(#c0)\"") != null);
    // A part's body containing the boundary would end it early; a body that
    // does not start with the boundary is malformed.
    try testing.expectEqual(Failure.malformed, renderRelated("{}", test_options, &test_out).failed.mode);
}

test "related build: a malformed root keeps its offset in the body" {
    if (kind != .related) return error.SkipZigTest;
    var body_buf: [512]u8 = undefined;
    const body = relatedBody(&body_buf, "{\"text\":", &.{});
    const outcome = renderRelated(body, test_options, &test_out);
    try testing.expectEqual(Failure.malformed, outcome.failed.mode);
    const root_start = std.mem.indexOf(u8, body, "{").?;
    try testing.expectEqual(root_start + 8, outcome.failed.offset);
}

test "image URL build: lists what to fetch" {
    if (kind != .image_urls) return error.SkipZigTest;
    const json =
        \\{"text":"hi \ud83d\ude80\ud83d\ude80 \u2764\ufe0f","author":{"screen_name":"a","name":"A \ud83c\udf89","avatar_url":"https://pbs.twimg.com/profile_images/1/a_normal.png"},
        \\"media":[{"type":"photo","url":"https://pbs.twimg.com/media/m.jpg"},{"type":"photo","url":"https://evil.example/m.jpg"}],
        \\"quote":{"text":"q","author":{"screen_name":"b","avatar_url":"https://pbs.twimg.com/profile_images/2/b_normal.jpg"},"media":[]},
        \\"card":{"type":"summary","image":{"url":"https://pbs.twimg.com/card_img/1/a?format=png&name=600x600"}}}
    ;
    const out = try testRender(json, test_options);
    try testing.expectEqualStrings(
        "https://pbs.twimg.com/profile_images/1/a_reasonably_small.png\timage/png;role=avatar\n" ++
            "https://pbs.twimg.com/media/m.jpg?name=small\timage/jpeg;role=media1\n" ++
            "https://pbs.twimg.com/profile_images/2/b_bigger.jpg\timage/jpeg;role=quote-avatar\n" ++
            "https://abs-0.twimg.com/emoji/v2/svg/1f680.svg\timage/svg+xml;role=emoji-1f680\n" ++
            "https://abs-0.twimg.com/emoji/v2/svg/2764.svg\timage/svg+xml;role=emoji-2764\n" ++
            "https://abs-0.twimg.com/emoji/v2/svg/1f389.svg\timage/svg+xml;role=emoji-1f389\n",
        out,
    );
}

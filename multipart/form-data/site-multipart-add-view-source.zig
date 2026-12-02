//! Adds view-source pages to a multipart site, before routing.
//!
//! Input: a site as `multipart/form-data`, one part per file named by its path
//! from the site root with a leading `/`, as `tools/site-to-multipart.mjs`
//! writes and `application/wasm/qip-router-get.wasm` reads. The boundary is
//! read from the first line, so the input declares no content type.
//!
//! Output: the same body with these parts added before the closing delimiter,
//! using the input's boundary:
//! - `/view-source/index.html`: links to every Markdown content file, every
//!   recipe source file and every component, sorted by name. Routers serve it
//!   at `/view-source`.
//! - `/view-source/recipes/<rel>` for each `/_recipes/<rel>` file.
//! - `/view-source/components/<rel>` for each `/_components/<rel>` file that
//!   is not `.wasm`. Components link to their `.wasm` route instead.
//!
//! Source files follow the routers' view-source rule: hidden path segments,
//! files over 1 MiB and files under a `target/` next to a `Cargo.toml` are
//! left out. The index HTML matches `BuildViewSourceIndexHTML` in
//! internal/viewsource.go byte for byte; keep the two in sync.
//!
//! Rejected input: malformed framing, a name without a leading `/`, a repeated
//! name, or a site that already has a `/view-source/` file. The failure value
//! is the byte offset of the part (or framing) at fault, with one failure mode
//! (`failure_modes_per_input_offset` is 1).

const std = @import("std");

const MIB: usize = 1024 * 1024;
const INPUT_CAP: usize = 128 * MIB;
// Output is written in place after the input's last part, so the buffer
// holds the input plus room for the added pages.
const EXTRA_CAP: usize = 64 * MIB;
const MAX_PARTS: usize = 16384;
const MAX_BOUNDARY: usize = 70;
const MAX_SOURCE_SIZE: usize = 1 * MIB;
const INDEX_CAP: usize = 4 * MIB;

var buf: [INPUT_CAP + EXTRA_CAP]u8 = undefined;
var index_buf: [INDEX_CAP]u8 = undefined;

const Part = struct {
    /// Name without its leading `/`.
    name: []const u8,
    body: []const u8,
    offset: usize,
};

var parts: [MAX_PARTS]Part = undefined;
var part_count: usize = 0;
var by_name: [MAX_PARTS]u16 = undefined;
var recipe_sources: [MAX_PARTS]u16 = undefined;
var component_sources: [MAX_PARTS]u16 = undefined;
var component_entries: [MAX_PARTS]u16 = undefined;
var markdown_pages: [MAX_PARTS]u16 = undefined;

export fn input_ptr() u32 {
    return @intCast(@intFromPtr(&buf));
}

export fn input_bytes_cap() u32 {
    return @intCast(INPUT_CAP);
}

export fn output_bytes_cap() u32 {
    return @intCast(buf.len);
}

/// One failure mode, so a rejection's value is just the input offset.
export fn failure_modes_per_input_offset() u32 {
    return 1;
}

const Failure = struct { offset: usize };
var failure: Failure = .{ .offset = 0 };

const Error = error{Rejected};

fn reject(offset: usize) Error {
    failure.offset = offset;
    return error.Rejected;
}

// ---------------------------------------------------------------------------
// Parsing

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

fn trimOWS(value: []const u8) []const u8 {
    return std.mem.trim(u8, value, " \t");
}

/// Same rules as `parseHeaders` in application/wasm/lib/content-interpreter-request.zig:
/// only `Content-Disposition: form-data; name="..."` (optionally `filename`)
/// and `Content-Type`, with names that contain no `"`, `\`, CR or LF.
fn partName(block: []const u8) ?[]const u8 {
    var name: ?[]const u8 = null;
    var seen_disposition = false;
    var lines = std.mem.splitSequence(u8, block, "\r\n");
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == ' ' or line[0] == '\t') return null;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return null;
        const key = line[0..colon];
        const value = trimOWS(line[colon + 1 ..]);
        if (std.ascii.eqlIgnoreCase(key, "content-type")) {
            if (value.len == 0) return null;
            continue;
        }
        if (!std.ascii.eqlIgnoreCase(key, "content-disposition") or seen_disposition) return null;
        seen_disposition = true;
        var fields = std.mem.splitScalar(u8, value, ';');
        if (!std.ascii.eqlIgnoreCase(trimOWS(fields.next() orelse return null), "form-data")) return null;
        var seen_filename = false;
        while (fields.next()) |raw_field| {
            const field = trimOWS(raw_field);
            const equal = std.mem.indexOfScalar(u8, field, '=') orelse return null;
            const field_key = trimOWS(field[0..equal]);
            const raw_value = trimOWS(field[equal + 1 ..]);
            if (raw_value.len < 2 or raw_value[0] != '"' or raw_value[raw_value.len - 1] != '"') return null;
            const quoted = raw_value[1 .. raw_value.len - 1];
            if (std.mem.indexOfAny(u8, quoted, "\"\\\r\n") != null) return null;
            if (std.ascii.eqlIgnoreCase(field_key, "name")) {
                if (name != null) return null;
                name = quoted;
            } else if (std.ascii.eqlIgnoreCase(field_key, "filename")) {
                if (seen_filename) return null;
                seen_filename = true;
            }
        }
    }
    return name;
}

const Parsed = struct {
    boundary: []const u8,
    /// Where the closing `--boundary--` line starts.
    closing: usize,
};

fn parse(input: []const u8) Error!Parsed {
    if (!std.mem.startsWith(u8, input, "--")) return reject(0);
    const line_end = std.mem.indexOf(u8, input, "\r\n") orelse return reject(0);
    const boundary = input[2..line_end];
    if (!validBoundary(boundary)) return reject(0);
    var marker_buf: [4 + MAX_BOUNDARY]u8 = undefined;
    @memcpy(marker_buf[0..4], "\r\n--");
    @memcpy(marker_buf[4..][0..boundary.len], boundary);
    const marker = marker_buf[0 .. 4 + boundary.len];

    var cursor = line_end + 2;
    var part_start: usize = 0;
    while (true) {
        const header_end = std.mem.indexOfPos(u8, input, cursor, "\r\n\r\n") orelse return reject(part_start);
        const name = partName(input[cursor..header_end]) orelse return reject(part_start);
        const body_start = header_end + 4;
        const marker_at = findDelimiter(input, body_start, marker) orelse return reject(part_start);
        if (name.len < 2 or name[0] != '/') return reject(part_start);
        if (part_count == MAX_PARTS) return reject(part_start);
        parts[part_count] = .{ .name = name[1..], .body = input[body_start..marker_at], .offset = part_start };
        part_count += 1;

        part_start = marker_at + 2;
        cursor = marker_at + marker.len;
        if (std.mem.startsWith(u8, input[cursor..], "--")) {
            cursor += 2;
            if (std.mem.startsWith(u8, input[cursor..], "\r\n")) cursor += 2;
            if (cursor != input.len) return reject(cursor);
            return .{ .boundary = boundary, .closing = part_start };
        }
        if (!std.mem.startsWith(u8, input[cursor..], "\r\n")) return reject(cursor);
        cursor += 2;
    }
}

fn nameLessThan(_: void, a: u16, b: u16) bool {
    return std.mem.order(u8, parts[a].name, parts[b].name) == .lt;
}

fn hasPart(name: []const u8) bool {
    var low: usize = 0;
    var high = part_count;
    while (low < high) {
        const mid = low + (high - low) / 2;
        switch (std.mem.order(u8, parts[by_name[mid]].name, name)) {
            .lt => low = mid + 1,
            .gt => high = mid,
            .eq => return true,
        }
    }
    return false;
}

// ---------------------------------------------------------------------------
// Selection

fn extensionIs(name: []const u8, candidates: []const []const u8) bool {
    const base_start = if (std.mem.lastIndexOfScalar(u8, name, '/')) |slash| slash + 1 else 0;
    const base = name[base_start..];
    const dot = std.mem.lastIndexOfScalar(u8, base, '.') orelse return false;
    for (candidates) |candidate| {
        if (std.ascii.eqlIgnoreCase(base[dot..], candidate)) return true;
    }
    return false;
}

var cargo_buf: [4096]u8 = undefined;

/// internal/viewsource.go's collectViewSourceAssets filter, for `rel` under
/// the folder `root` (`_recipes` or `_components`).
fn isViewSource(root: []const u8, rel: []const u8, size: usize) bool {
    if (size > MAX_SOURCE_SIZE) return false;
    var segment_start: usize = 0;
    var index: usize = 0;
    while (index <= rel.len) : (index += 1) {
        if (index != rel.len and rel[index] != '/') continue;
        const segment = rel[segment_start..index];
        if (segment.len != 0 and segment[0] == '.') return false;
        // A `target/` folder next to a Cargo.toml is Rust build output.
        if (index != rel.len and std.mem.eql(u8, segment, "target")) {
            const parent = rel[0..segment_start];
            const needed = root.len + 1 + parent.len + "Cargo.toml".len;
            if (needed <= cargo_buf.len) {
                var at: usize = 0;
                for ([_][]const u8{ root, "/", parent, "Cargo.toml" }) |piece| {
                    @memcpy(cargo_buf[at..][0..piece.len], piece);
                    at += piece.len;
                }
                if (hasPart(cargo_buf[0..at])) return false;
            }
        }
        segment_start = index + 1;
    }
    return true;
}

fn under(name: []const u8, folder: []const u8) ?[]const u8 {
    if (name.len <= folder.len + 1 or !std.mem.startsWith(u8, name, folder) or name[folder.len] != '/') return null;
    return name[folder.len + 1 ..];
}

const Lists = struct {
    recipes: []u16,
    component_sources: []u16,
    components: []u16,
    markdown: []u16,
};

fn select() Error!Lists {
    var recipe_count: usize = 0;
    var source_count: usize = 0;
    var component_count: usize = 0;
    var markdown_count: usize = 0;
    // by_name is sorted, so every list comes out sorted too.
    for (by_name[0..part_count]) |index| {
        const part = &parts[index];
        const name = part.name;
        if (std.mem.startsWith(u8, name, "view-source/") or std.mem.eql(u8, name, "view-source")) return reject(part.offset);
        if (under(name, "_recipes")) |rel| {
            if (isViewSource("_recipes", rel, part.body.len)) {
                recipe_sources[recipe_count] = index;
                recipe_count += 1;
            }
            continue;
        }
        if (under(name, "_components")) |rel| {
            if (std.mem.endsWith(u8, rel, ".wasm")) {
                component_entries[component_count] = index;
                component_count += 1;
            } else if (!extensionIs(rel, &.{".wasm"}) and isViewSource("_components", rel, part.body.len)) {
                component_sources[source_count] = index;
                source_count += 1;
            }
            continue;
        }
        if (under(name, "_elements") != null or under(name, "_wasm_checks") != null) continue;
        if (extensionIs(name, &.{ ".md", ".markdown" })) {
            markdown_pages[markdown_count] = index;
            markdown_count += 1;
        }
    }
    return .{
        .recipes = recipe_sources[0..recipe_count],
        .component_sources = component_sources[0..source_count],
        .components = component_entries[0..component_count],
        .markdown = markdown_pages[0..markdown_count],
    };
}

// ---------------------------------------------------------------------------
// Output

const Writer = struct {
    bytes: []u8,
    index: usize = 0,
    offset: usize,

    fn write(self: *Writer, value: []const u8) Error!void {
        if (value.len > self.bytes.len - self.index) return reject(self.offset);
        @memcpy(self.bytes[self.index..][0..value.len], value);
        self.index += value.len;
    }

    fn byte(self: *Writer, value: u8) Error!void {
        try self.write(&.{value});
    }

    /// Go's html.EscapeString.
    fn escaped(self: *Writer, value: []const u8) Error!void {
        for (value) |c| switch (c) {
            '<' => try self.write("&lt;"),
            '>' => try self.write("&gt;"),
            '&' => try self.write("&amp;"),
            '\'' => try self.write("&#39;"),
            '"' => try self.write("&#34;"),
            else => try self.byte(c),
        };
    }

    /// Go's requestPathForHref: url.PathEscape on each segment, written
    /// through html.EscapeString (only `&` can survive PathEscape).
    fn href(self: *Writer, pieces: []const []const u8) Error!void {
        try self.byte('/');
        const hex = "0123456789ABCDEF";
        for (pieces) |piece| for (piece) |c| {
            if (c == '/') {
                try self.byte('/');
            } else if (std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, "-_.~$+:=@", c) != null) {
                try self.byte(c);
            } else if (c == '&') {
                try self.write("&amp;");
            } else {
                try self.write(&.{ '%', hex[c >> 4], hex[c & 15] });
            }
        };
    }

    fn link(self: *Writer, href_pieces: []const []const u8, label_pieces: []const []const u8) Error!void {
        try self.write("<li><a href=\"");
        try self.href(href_pieces);
        try self.write("\">");
        for (label_pieces) |piece| try self.escaped(piece);
        try self.write("</a></li>");
    }
};

fn writeIndex(lists: Lists, offset: usize) Error![]const u8 {
    var w = Writer{ .bytes = &index_buf, .offset = offset };
    try w.write("<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>/view-source</title><style>");
    try w.write(":root{font-family:system-ui,sans-serif}body{margin:0;padding:1.5rem 1rem;display:flex;justify-content:center}main{width:100%;max-width:44rem;line-height:1.5}h1{margin:0 0 1rem}h2{margin:1.5rem 0 .5rem}ul{padding-left:1.25rem}");
    try w.write("</style></head><body><main><h1>View Source</h1>");
    try w.write("<h2>Content</h2><ul>");
    for (lists.markdown) |index| {
        const name = parts[index].name;
        try w.link(&.{name}, &.{ "/", name });
    }
    try w.write("</ul>");
    try w.write("<h2>Recipes</h2><ul>");
    for (lists.recipes) |index| {
        const rel = parts[index].name["_recipes/".len..];
        try w.link(&.{ "view-source/recipes/", rel }, &.{rel});
    }
    try w.write("</ul>");
    try w.write("<h2>Components</h2><ul>");
    // Merge component sources and .wasm routes by label; both lists are
    // sorted, and a label is never in both because sources exclude .wasm.
    var s: usize = 0;
    var c: usize = 0;
    while (s < lists.component_sources.len or c < lists.components.len) {
        const take_source = c == lists.components.len or (s < lists.component_sources.len and
            std.mem.order(u8, parts[lists.component_sources[s]].name, parts[lists.components[c]].name) == .lt);
        if (take_source) {
            const rel = parts[lists.component_sources[s]].name["_components/".len..];
            try w.link(&.{ "view-source/components/", rel }, &.{rel});
            s += 1;
        } else {
            const rel = parts[lists.components[c]].name["_components/".len..];
            try w.link(&.{rel}, &.{rel});
            c += 1;
        }
    }
    try w.write("</ul></main></body></html>\n");
    return index_buf[0..w.index];
}

fn writePart(w: *Writer, boundary: []const u8, name: []const []const u8, body: []const u8) Error!void {
    try w.write("--");
    try w.write(boundary);
    try w.write("\r\nContent-Disposition: form-data; name=\"");
    for (name) |piece| try w.write(piece);
    try w.write("\"\r\n\r\n");
    try w.write(body);
    try w.write("\r\n");
}

fn run(input_size: usize) Error!usize {
    part_count = 0;
    const input = buf[0..input_size];
    const parsed = try parse(input);
    for (by_name[0..part_count], 0..) |*slot, index| slot.* = @intCast(index);
    std.mem.sort(u16, by_name[0..part_count], {}, nameLessThan);
    var index: usize = 1;
    while (index < part_count) : (index += 1) {
        const a = by_name[index - 1];
        const b = by_name[index];
        if (std.mem.eql(u8, parts[a].name, parts[b].name)) return reject(parts[@max(a, b)].offset);
    }

    const lists = try select();
    const page = try writeIndex(lists, parsed.closing);
    var delimiter_buf: [2 + MAX_BOUNDARY]u8 = undefined;
    delimiter_buf[0] = '-';
    delimiter_buf[1] = '-';
    @memcpy(delimiter_buf[2..][0..parsed.boundary.len], parsed.boundary);
    // Copied sources are already framed by this boundary; only the index is new.
    if (std.mem.indexOf(u8, page, delimiter_buf[0 .. 2 + parsed.boundary.len]) != null) return reject(parsed.closing);

    // Every copied body lies before `closing`, and writing starts there, so
    // appending in place never overwrites a body still to be copied.
    var w = Writer{ .bytes = &buf, .index = parsed.closing, .offset = parsed.closing };
    try writePart(&w, parsed.boundary, &.{"/view-source/index.html"}, page);
    for (lists.recipes) |part| {
        try writePart(&w, parsed.boundary, &.{ "/view-source/recipes/", parts[part].name["_recipes/".len..] }, parts[part].body);
    }
    for (lists.component_sources) |part| {
        try writePart(&w, parsed.boundary, &.{ "/view-source/components/", parts[part].name["_components/".len..] }, parts[part].body);
    }
    try w.write("--");
    try w.write(parsed.boundary);
    try w.write("--\r\n");
    return w.index;
}

export fn render(input_size: u32) packed struct(u64) {
    value: u32,
    output_ptr: u31,
    failed: u1,
} {
    if (input_size > INPUT_CAP) @trap();
    const size = run(input_size) catch return .{ .value = @intCast(failure.offset), .output_ptr = 0, .failed = 1 };
    return .{ .value = @intCast(size), .output_ptr = @intCast(@intFromPtr(&buf)), .failed = 0 };
}

// ---------------------------------------------------------------------------
// Tests

fn site(comptime boundary: []const u8, comptime files: anytype) []const u8 {
    comptime var out: []const u8 = "";
    inline for (files) |file| {
        out = out ++ "--" ++ boundary ++ "\r\nContent-Disposition: form-data; name=\"" ++ file[0] ++ "\"\r\n\r\n" ++ file[1] ++ "\r\n";
    }
    return out ++ "--" ++ boundary ++ "--\r\n";
}

fn runSite(input: []const u8) Error![]const u8 {
    @memcpy(buf[0..input.len], input);
    const size = try run(input.len);
    return buf[0..size];
}

test "adds index and source parts" {
    const input = site("b", .{
        .{ "/_components/text/trim.wasm", "W" },
        .{ "/_components/text/trim.zig", "Z" },
        .{ "/_components/text/.cache/x", "H" },
        .{ "/_components/rs/Cargo.toml", "C" },
        .{ "/_components/rs/target/out.rs", "T" },
        .{ "/_recipes/text/markdown/10-a.wasm", "R" },
        .{ "/docs/a b.md", "# A" },
        .{ "/index.html", "<p>" },
    });
    const output = try runSite(input);
    const expected_index = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>/view-source</title><style>:root{font-family:system-ui,sans-serif}body{margin:0;padding:1.5rem 1rem;display:flex;justify-content:center}main{width:100%;max-width:44rem;line-height:1.5}h1{margin:0 0 1rem}h2{margin:1.5rem 0 .5rem}ul{padding-left:1.25rem}</style></head><body><main><h1>View Source</h1>" ++
        "<h2>Content</h2><ul><li><a href=\"/docs/a%20b.md\">/docs/a b.md</a></li></ul>" ++
        "<h2>Recipes</h2><ul><li><a href=\"/view-source/recipes/text/markdown/10-a.wasm\">text/markdown/10-a.wasm</a></li></ul>" ++
        "<h2>Components</h2><ul><li><a href=\"/view-source/components/rs/Cargo.toml\">rs/Cargo.toml</a></li><li><a href=\"/text/trim.wasm\">text/trim.wasm</a></li><li><a href=\"/view-source/components/text/trim.zig\">text/trim.zig</a></li></ul></main></body></html>\n";
    const added = site("b", .{
        .{ "/view-source/index.html", expected_index },
        .{ "/view-source/recipes/text/markdown/10-a.wasm", "R" },
        .{ "/view-source/components/rs/Cargo.toml", "C" },
        .{ "/view-source/components/text/trim.zig", "Z" },
    });
    const kept = input[0 .. input.len - "--b--\r\n".len];
    try std.testing.expectEqualStrings(kept, output[0..kept.len]);
    try std.testing.expectEqualStrings(added, output[kept.len..]);
}

test "escapes hrefs and labels like Go" {
    const input = site("b", .{.{ "/_components/a&b/x y'(1),?.zig", "" }});
    const output = try runSite(input);
    try std.testing.expect(std.mem.indexOf(u8, output, "<a href=\"/view-source/components/a&amp;b/x%20y%27%281%29%2C%3F.zig\">a&amp;b/x y&#39;(1),?.zig</a>") != null);
}

test "rejects bad sites" {
    try std.testing.expectError(error.Rejected, runSite("nope"));
    try std.testing.expectError(error.Rejected, runSite(site("b", .{ .{ "/a", "1" }, .{ "/a", "2" } })));
    try std.testing.expectError(error.Rejected, runSite(site("b", .{.{ "a", "1" }})));
    try std.testing.expectError(error.Rejected, runSite(site("b", .{.{ "/view-source/index.html", "" }})));
    try std.testing.expectEqual(@as(usize, "--b\r\nContent-Disposition: form-data; name=\"/a\"\r\n\r\n1\r\n".len), blk: {
        _ = runSite(site("b", .{ .{ "/a", "1" }, .{ "/a", "2" } })) catch break :blk failure.offset;
        unreachable;
    });
}

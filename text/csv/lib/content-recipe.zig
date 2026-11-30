// Shared by the content-recipe-to-* generators: reads a Content Recipe CSV, one row per
// component in pipeline order, and validates it with the algorithm in docs/recipes.md,
// the same one qip and qipx apply. The rows use the component catalog's columns:
//
//   path,input_encoding,input_mime,input_capacity_bytes,output_encoding,output_mime,output_capacity_bytes
//
// An empty input_mime or output_mime means the component declares no content type.
// An inputless generator leaves all three input columns empty and may only be the
// first row. Content types use QIP's canonical form, parameters included, such as
// image/ktx2;vkFormat=R8G8B8A8_SRGB;colorPrimaries=BT709;transferFunction=SRGB. The
// catalog's bare multipart/form-data and multipart/related are accepted too.
//
// A malformed or invalid recipe is a rejection. Its failure detail is
// input_offset * FAILURE_MODES + mode, where the offset is the start of the offending
// field or row and the mode is a FailureMode value below.

const std = @import("std");

pub const INPUT_CAP: usize = 64 * 1024;
pub const MAX_ROWS: usize = 128;
const MAX_ROW_BYTES: usize = 4096;
const MAX_CONTENT_TYPE: usize = 255;

pub const HEADER_COLUMNS = [_][]const u8{
    "path",
    "input_encoding",
    "input_mime",
    "input_capacity_bytes",
    "output_encoding",
    "output_mime",
    "output_capacity_bytes",
};
const COLUMNS = HEADER_COLUMNS.len;
pub const HEADER = blk: {
    var header: []const u8 = HEADER_COLUMNS[0];
    for (HEADER_COLUMNS[1..]) |name| header = header ++ "," ++ name;
    break :blk header;
};

pub const FailureMode = enum(u32) {
    invalid_csv,
    invalid_header,
    empty_recipe,
    too_many_rows,
    row_too_large,
    invalid_path,
    invalid_encoding,
    invalid_content_type,
    invalid_capacity,
    generator_not_first,
    encoding_mismatch,
    content_type_unspecified,
    content_type_mismatch,
};

pub const FAILURE_MODES: u32 = @typeInfo(FailureMode).@"enum".fields.len;

pub const Failure = struct {
    offset: usize = 0,
    mode: FailureMode = .invalid_csv,

    pub fn detail(self: Failure) u32 {
        return @as(u32, @intCast(self.offset)) * FAILURE_MODES + @intFromEnum(self.mode);
    }
};

pub const ConvertError = error{Rejected};

fn reject(failure: *Failure, offset: usize, mode: FailureMode) ConvertError {
    failure.* = .{ .offset = offset, .mode = mode };
    return ConvertError.Rejected;
}

pub const Encoding = enum {
    utf8,
    bytes,

    fn parse(value: []const u8) ?Encoding {
        if (std.mem.eql(u8, value, "utf8")) return .utf8;
        if (std.mem.eql(u8, value, "bytes")) return .bytes;
        return null;
    }

    pub fn label(self: Encoding) []const u8 {
        return switch (self) {
            .utf8 => "UTF-8",
            .bytes => "bytes",
        };
    }

    pub fn inputCapacityExport(self: Encoding) []const u8 {
        return switch (self) {
            .utf8 => "input_utf8_cap",
            .bytes => "input_bytes_cap",
        };
    }

    pub fn outputCapacityExport(self: Encoding) []const u8 {
        return switch (self) {
            .utf8 => "output_utf8_cap",
            .bytes => "output_bytes_cap",
        };
    }
};

pub const Input = struct {
    encoding: Encoding,
    mime: []const u8,
    capacity: u32,
};

// The slices point into the reader's row storage, so they are only valid during the
// visitor's `step` call.
pub const Row = struct {
    path: []const u8,
    // Null for an inputless generator.
    input: ?Input,
    output_encoding: Encoding,
    output_mime: []const u8,
    output_capacity: u32,
};

const Fields = struct {
    values: [COLUMNS][]const u8 = undefined,
    starts: [COLUMNS]usize = undefined,
};

const CSVReader = struct {
    input: []const u8,
    pos: usize = 0,

    fn nextRow(self: *CSVReader, storage: *[MAX_ROW_BYTES]u8, fields: *Fields, failure: *Failure) ConvertError!bool {
        // The cursor lives in a local while scanning so each loop advances a plain counter.
        var pos = self.pos;
        defer self.pos = pos;
        const input = self.input;
        if (pos == input.len) return false;
        const row_start = pos;

        var storage_pos: usize = 0;
        var field_index: usize = 0;
        while (field_index < COLUMNS) : (field_index += 1) {
            const field_start = storage_pos;
            fields.starts[field_index] = pos;
            if (pos >= input.len) return reject(failure, pos, .invalid_csv);

            if (input[pos] == '"') {
                pos += 1;
                var closed = false;
                while (pos < input.len) {
                    const byte = input[pos];
                    if (byte == '\r' or byte == '\n') return reject(failure, pos, .invalid_csv);
                    if (byte == '"') {
                        if (pos + 1 < input.len and input[pos + 1] == '"') {
                            try appendFieldByte(storage, &storage_pos, '"', row_start, failure);
                            pos += 2;
                            continue;
                        }
                        pos += 1;
                        closed = true;
                        break;
                    }
                    try appendFieldByte(storage, &storage_pos, byte, row_start, failure);
                    pos += 1;
                }
                if (!closed) return reject(failure, pos, .invalid_csv);
            } else {
                while (pos < input.len) {
                    const byte = input[pos];
                    if (byte == ',' or byte == '\n') break;
                    if (byte == '\r' or byte == '"') return reject(failure, pos, .invalid_csv);
                    try appendFieldByte(storage, &storage_pos, byte, row_start, failure);
                    pos += 1;
                }
            }

            fields.values[field_index] = storage[field_start..storage_pos];
            const expected_delimiter: u8 = if (field_index + 1 == COLUMNS) '\n' else ',';
            if (pos >= input.len or input[pos] != expected_delimiter) {
                return reject(failure, pos, .invalid_csv);
            }
            pos += 1;
        }
        return true;
    }
};

fn appendFieldByte(storage: *[MAX_ROW_BYTES]u8, pos: *usize, byte: u8, row_start: usize, failure: *Failure) ConvertError!void {
    if (pos.* >= storage.len) return reject(failure, row_start, .row_too_large);
    storage[pos.*] = byte;
    pos.* += 1;
}

// Paths are later written as quoted string literals, so control bytes are refused.
fn validPath(path: []const u8) bool {
    if (path.len == 0) return false;
    for (path) |byte| {
        if (byte < 0x20 or byte == 0x7f) return false;
    }
    return true;
}

fn isTokenByte(byte: u8) bool {
    return (byte >= 'a' and byte <= 'z') or
        (byte >= 'A' and byte <= 'Z') or
        (byte >= '0' and byte <= '9') or
        std.mem.indexOfScalar(u8, "!#$&^_.+-", byte) != null;
}

fn isLowerTokenByte(byte: u8) bool {
    return isTokenByte(byte) and !(byte >= 'A' and byte <= 'Z');
}

// A lowercase type/subtype; returns its length, or null.
fn mediaTypeLength(value: []const u8) ?usize {
    var i: usize = 0;
    while (i < value.len and isLowerTokenByte(value[i])) i += 1;
    if (i == 0 or i >= value.len or value[i] != '/') return null;
    i += 1;
    const subtype_start = i;
    while (i < value.len and isLowerTokenByte(value[i])) i += 1;
    if (i == subtype_start) return null;
    return i;
}

fn validUUID(value: []const u8) bool {
    if (value.len != 36) return false;
    for (value, 0..) |byte, i| {
        if (i == 8 or i == 13 or i == 18 or i == 23) {
            if (byte != '-') return false;
        } else if (!((byte >= '0' and byte <= '9') or (byte >= 'a' and byte <= 'f'))) {
            return false;
        }
    }
    return true;
}

const FORM_DATA = "multipart/form-data";
const RELATED = "multipart/related";
const BOUNDARY_PREFIX = ";boundary=uuid-";
const FORM_DATA_CANONICAL = FORM_DATA ++ BOUNDARY_PREFIX ++ "00000000-0000-0000-0000-000000000000";

fn validMultipartRelated(value: []const u8) bool {
    const prefix = RELATED ++ ";type=\"";
    if (!std.mem.startsWith(u8, value, prefix)) return false;
    const root = value[prefix.len..];
    const root_len = mediaTypeLength(root) orelse return false;
    if (std.mem.startsWith(u8, root[0..root_len], "multipart/")) return false;
    const rest = root[root_len..];
    if (rest.len == 0 or rest[0] != '"') return false;
    if (!std.mem.startsWith(u8, rest[1..], BOUNDARY_PREFIX)) return false;
    return validUUID(rest[1 + BOUNDARY_PREFIX.len ..]);
}

// QIP's canonical content type, as qip and qipx check it: a lowercase media type, then
// ";name=value" parameters with no whitespace. Multipart types are allowed bare, as the
// catalog lists them, or in their canonical forms: multipart/form-data only with the
// all-zero placeholder boundary.
fn validContentType(value: []const u8) bool {
    if (value.len > MAX_CONTENT_TYPE) return false;
    if (std.mem.eql(u8, value, FORM_DATA) or std.mem.eql(u8, value, RELATED)) return true;
    if (std.mem.startsWith(u8, value, FORM_DATA)) return std.mem.eql(u8, value, FORM_DATA_CANONICAL);
    if (std.mem.startsWith(u8, value, RELATED)) return validMultipartRelated(value);

    // One flat pass over the parameters, so the cursor only steps by one.
    var state: enum { start, name, value } = .start;
    var run: usize = 0; // bytes in the current name or value
    var i = mediaTypeLength(value) orelse return false;
    while (i < value.len) : (i += 1) {
        const byte = value[i];
        switch (state) {
            .start => {
                if (byte != ';') return false;
                state = .name;
            },
            .name => if (byte == '=') {
                if (run == 0) return false;
                state = .value;
                run = 0;
            } else if (isTokenByte(byte)) {
                run += 1;
            } else return false,
            .value => if (byte == ';') {
                if (run == 0) return false;
                state = .name;
                run = 0;
            } else if (byte <= 0x20 or byte >= 0x7f or byte == '"' or byte == '=') {
                return false;
            } else {
                run += 1;
            },
        }
    }
    return state == .start or (state == .value and run != 0);
}

fn mediaTypeOf(value: []const u8) []const u8 {
    return value[0 .. std.mem.indexOfScalar(u8, value, ';') orelse value.len];
}

fn unquote(value: []const u8) []const u8 {
    if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') return value[1 .. value.len - 1];
    return value;
}

const Parameter = struct { name: []const u8, value: []const u8 };

// The "name=value" parameter that follows the ';' at `semicolon`. Only called on a
// validated content type, so every parameter has an '='.
fn parameterAfter(content_type: []const u8, semicolon: usize) Parameter {
    const rest = content_type[semicolon + 1 ..];
    const part = rest[0 .. std.mem.indexOfScalar(u8, rest, ';') orelse rest.len];
    const eq = std.mem.indexOfScalar(u8, part, '=') orelse part.len;
    return .{ .name = part[0..eq], .value = unquote(part[@min(eq + 1, part.len)..]) };
}

// A repeated parameter's last value counts, as in qipx.
fn parameter(content_type: []const u8, name: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (content_type, 0..) |byte, i| {
        if (byte != ';') continue;
        const item = parameterAfter(content_type, i);
        if (std.ascii.eqlIgnoreCase(item.name, name)) found = item.value;
    }
    return found;
}

// Rule 4 of docs/recipes.md: equal media types, and equal values for every parameter
// both sides declare. A parameter only one side declares does not have to match.
fn contentTypeAccepts(expected: []const u8, incoming: []const u8) bool {
    // validContentType requires lowercase media types, so plain equality suffices.
    if (!std.mem.eql(u8, mediaTypeOf(expected), mediaTypeOf(incoming))) return false;
    for (expected, 0..) |byte, i| {
        if (byte != ';') continue;
        const name = parameterAfter(expected, i).name;
        const other = parameter(incoming, name) orelse continue;
        if (!std.mem.eql(u8, parameter(expected, name).?, other)) return false;
    }
    return true;
}

fn parseCapacity(value: []const u8) ?u32 {
    if (value.len == 0 or (value.len > 1 and value[0] == '0')) return null;
    var result: u32 = 0;
    for (value) |byte| {
        if (byte < '0' or byte > '9') return null;
        const digit: u32 = byte - '0';
        if (result > (std.math.maxInt(u32) - digit) / 10) return null;
        result = result * 10 + digit;
    }
    return result;
}

fn parseContentTypeField(fields: *const Fields, index: usize, failure: *Failure) ConvertError![]const u8 {
    const value = fields.values[index];
    if (value.len != 0 and !validContentType(value)) return reject(failure, fields.starts[index], .invalid_content_type);
    return value;
}

fn parseCapacityField(fields: *const Fields, index: usize, failure: *Failure) ConvertError!u32 {
    return parseCapacity(fields.values[index]) orelse reject(failure, fields.starts[index], .invalid_capacity);
}

fn parseRow(fields: *const Fields, failure: *Failure) ConvertError!Row {
    if (!validPath(fields.values[0])) return reject(failure, fields.starts[0], .invalid_path);

    var input: ?Input = null;
    if (fields.values[1].len == 0) {
        if (fields.values[2].len != 0) return reject(failure, fields.starts[2], .invalid_content_type);
        if (fields.values[3].len != 0) return reject(failure, fields.starts[3], .invalid_capacity);
    } else {
        input = .{
            .encoding = Encoding.parse(fields.values[1]) orelse return reject(failure, fields.starts[1], .invalid_encoding),
            .mime = try parseContentTypeField(fields, 2, failure),
            .capacity = try parseCapacityField(fields, 3, failure),
        };
    }
    return .{
        .path = fields.values[0],
        .input = input,
        .output_encoding = Encoding.parse(fields.values[4]) orelse return reject(failure, fields.starts[4], .invalid_encoding),
        .output_mime = try parseContentTypeField(fields, 5, failure),
        .output_capacity = try parseCapacityField(fields, 6, failure),
    };
}

pub const ContentTypeSlot = struct {
    bytes: [MAX_CONTENT_TYPE]u8 = undefined,
    // A valid content type is never empty, so 0 means unset.
    len: usize = 0,

    pub fn get(self: *const ContentTypeSlot) ?[]const u8 {
        return if (self.len != 0) self.bytes[0..self.len] else null;
    }

    fn put(self: *ContentTypeSlot, value: []const u8) void {
        @memcpy(self.bytes[0..value.len], value);
        self.len = value.len;
    }
};

pub const Summary = struct {
    // Null when the recipe starts with an inputless generator.
    first_input: ?Encoding = null,
    output_encoding: Encoding = undefined,
    // The recipe's input and output content types, or unset where unspecified.
    input_type: ContentTypeSlot = .{},
    output_type: ContentTypeSlot = .{},
};

// Reads and validates the recipe, calling `visitor.step(index, row)` for each row in
// order once it has passed every rule. Returns the recipe's overall shape.
pub fn validate(input: []const u8, failure: *Failure, visitor: anytype) ConvertError!Summary {
    var reader = CSVReader{ .input = input };
    var storage: [MAX_ROW_BYTES]u8 = undefined;
    var fields = Fields{};
    if (!try reader.nextRow(&storage, &fields, failure)) return reject(failure, 0, .invalid_header);
    inline for (HEADER_COLUMNS, 0..) |name, column| {
        if (!std.mem.eql(u8, fields.values[column], name)) return reject(failure, fields.starts[column], .invalid_header);
    }

    var summary = Summary{};
    var row_count: usize = 0;
    // tracked_type is summary.output_type: the type that reaches the next step.
    const tracked_type = &summary.output_type;

    while (true) {
        const row_start = reader.pos;
        if (!try reader.nextRow(&storage, &fields, failure)) break;
        if (row_count >= MAX_ROWS) return reject(failure, row_start, .too_many_rows);
        const row = try parseRow(&fields, failure);

        if (row.input) |step_input| {
            if (row_count == 0) {
                summary.first_input = step_input.encoding;
                // Rule 4: step 1 is permitted on trust; its declared type becomes the
                // recipe's, and the tracked type unless its output says otherwise.
                if (step_input.mime.len != 0) {
                    summary.input_type.put(step_input.mime);
                    tracked_type.put(step_input.mime);
                }
            } else {
                if (summary.output_encoding == .bytes and step_input.encoding == .utf8) {
                    return reject(failure, fields.starts[1], .encoding_mismatch);
                }
                if (step_input.mime.len != 0) {
                    const incoming = tracked_type.get() orelse return reject(failure, fields.starts[2], .content_type_unspecified);
                    if (!contentTypeAccepts(step_input.mime, incoming)) {
                        return reject(failure, fields.starts[2], .content_type_mismatch);
                    }
                }
            }
        } else if (row_count != 0) {
            return reject(failure, fields.starts[1], .generator_not_first);
        }

        // Rule 5.
        if (row.output_mime.len != 0) {
            tracked_type.put(row.output_mime);
        } else if (row.input != null and row.input.?.encoding == .bytes and row.output_encoding == .utf8) {
            tracked_type.len = 0;
        }
        summary.output_encoding = row.output_encoding;

        visitor.step(row_count, row);
        row_count += 1;
    }
    if (row_count == 0) return reject(failure, reader.pos, .empty_recipe);
    return summary;
}

// Generated source. Overflow is unreachable when the caller's buffer is sized for its
// largest input, so running out of room is a broken invariant and traps.
pub const Output = struct {
    bytes: []u8,
    pos: usize = 0,

    pub fn append(self: *Output, value: []const u8) void {
        if (value.len > self.bytes.len - self.pos) @trap();
        @memcpy(self.bytes[self.pos..][0..value.len], value);
        self.pos += value.len;
    }

    // A double-quoted string literal, valid in both JavaScript and Python. Paths and
    // content types never hold control bytes, so only '"' and '\' need escaping.
    pub fn appendQuoted(self: *Output, value: []const u8) void {
        self.append("\"");
        for (value) |byte| {
            switch (byte) {
                '"' => self.append("\\\""),
                '\\' => self.append("\\\\"),
                else => self.append(&.{byte}),
            }
        }
        self.append("\"");
    }

    pub fn appendU32(self: *Output, value: u32) void {
        var buffer: [10]u8 = undefined;
        var start = buffer.len;
        var remaining = value;
        while (remaining >= 10) {
            start -= 1;
            buffer[start] = @intCast('0' + remaining % 10);
            remaining /= 10;
        }
        start -= 1;
        buffer[start] = @intCast('0' + remaining);
        self.append(buffer[start..]);
    }

    // "1. text/markdown (UTF-8, up to 1024 bytes) -> text/html (UTF-8, up to 2048 bytes)"
    pub fn appendStepSummary(self: *Output, index: usize, row: Row) void {
        self.appendU32(@intCast(index + 1));
        self.append(". ");
        if (row.input) |input| {
            self.appendSide(input.mime, input.encoding, input.capacity);
        } else {
            self.append("no input (generator)");
        }
        self.append(" -> ");
        self.appendSide(row.output_mime, row.output_encoding, row.output_capacity);
    }

    fn appendSide(self: *Output, mime: []const u8, encoding: Encoding, capacity: u32) void {
        self.append(if (mime.len == 0) "untyped" else mime);
        self.append(" (");
        self.append(encoding.label());
        self.append(", up to ");
        self.appendU32(capacity);
        self.append(" bytes)");
    }
};

const NoVisitor = struct {
    fn step(_: NoVisitor, _: usize, _: Row) void {}
};

fn expectValid(csv: []const u8) !Summary {
    var failure = Failure{};
    return validate(csv, &failure, NoVisitor{});
}

fn expectRejected(csv: []const u8, mode: FailureMode, offset: usize) !void {
    var failure = Failure{};
    try std.testing.expectError(ConvertError.Rejected, validate(csv, &failure, NoVisitor{}));
    try std.testing.expectEqual(mode, failure.mode);
    try std.testing.expectEqual(offset, failure.offset);
}

test "summarizes the recipe's ends" {
    const summary = try expectValid(HEADER ++ "\n" ++
        "/markdown.wasm,utf8,text/markdown,1024,utf8,text/html,2048\n" ++
        "/html.wasm,utf8,text/html,2048,bytes,application/octet-stream,4096\n");
    try std.testing.expectEqual(Encoding.utf8, summary.first_input.?);
    try std.testing.expectEqual(Encoding.bytes, summary.output_encoding);
    try std.testing.expectEqualStrings("text/markdown", summary.input_type.get().?);
    try std.testing.expectEqualStrings("application/octet-stream", summary.output_type.get().?);

    const generator = try expectValid(HEADER ++ "\n/gen.wasm,,,,utf8,image/svg+xml,100\n");
    try std.testing.expect(generator.first_input == null);
    try std.testing.expect(generator.input_type.get() == null);
}

test "matches KTX2 profiles by shared parameters" {
    const profile = "image/ktx2;vkFormat=R8G8B8A8_SRGB;colorPrimaries=BT709;transferFunction=SRGB";
    _ = try expectValid(HEADER ++ "\n" ++
        "/png.wasm,bytes,image/png,10,bytes,image/ktx2,20\n" ++
        "/resize.wasm,bytes," ++ profile ++ ",20,bytes," ++ profile ++ ",20\n" ++
        "/webp.wasm,bytes,image/ktx2,20,bytes,image/webp,30\n");
    const first = HEADER ++ "\n/a.wasm,bytes,image/png,10,bytes," ++ profile ++ ",20\n";
    try expectRejected(first ++
        "/b.wasm,bytes,image/ktx2;vkFormat=R32G32B32A32_SFLOAT,20,bytes,image/webp,30\n", .content_type_mismatch, first.len + 14);
}

test "tracks content types the way qip does" {
    // An untyped UTF-8 step preserves the tracked type.
    _ = try expectValid(HEADER ++ "\n" ++
        "/a.wasm,utf8,text/markdown,10,utf8,text/html,20\n" ++
        "/b.wasm,utf8,,20,utf8,,30\n" ++
        "/c.wasm,utf8,text/html,30,utf8,text/plain,40\n");
    // Bytes in, untyped UTF-8 out clears it.
    const lost = HEADER ++ "\n" ++
        "/a.wasm,bytes,image/png,10,bytes,image/webp,20\n" ++
        "/b.wasm,bytes,,20,utf8,,30\n";
    try expectRejected(lost ++ "/c.wasm,utf8,text/html,30,utf8,text/plain,40\n", .content_type_unspecified, lost.len + 13);
    // With no caller type and no declaration on step 1, a later declared input has nothing to match.
    const untyped = HEADER ++ "\n/a.wasm,utf8,,10,utf8,,20\n";
    try expectRejected(untyped ++ "/b.wasm,utf8,text/html,20,utf8,,30\n", .content_type_unspecified, untyped.len + 13);
    // Step 1's declared input type is the tracked type when it declares no output type.
    _ = try expectValid(HEADER ++ "\n" ++
        "/a.wasm,utf8,text/html,10,utf8,,20\n" ++
        "/b.wasm,utf8,text/html,20,utf8,,30\n");
}

test "accepts the catalog's multipart forms" {
    _ = try expectValid(HEADER ++ "\n" ++
        "/a.wasm,bytes,multipart/related,10,bytes,image/png,20\n");
    _ = try expectValid(HEADER ++ "\n" ++
        "/a.wasm,bytes,\"multipart/related;type=\"\"image/svg+xml\"\";boundary=uuid-00000000-0000-0000-0000-000000000000\",10,bytes,image/png,20\n");
    _ = try expectValid(HEADER ++ "\n" ++
        "/a.wasm,bytes,multipart/form-data;boundary=uuid-00000000-0000-0000-0000-000000000000,10,bytes,application/x-tar,20\n");
    try expectRejected(HEADER ++ "\n" ++
        "/a.wasm,bytes,multipart/form-data;boundary=x,10,bytes,application/x-tar,20\n", .invalid_content_type, HEADER.len + 1 + 14);
}

test "rejects invalid recipes with an offset and mode" {
    const header = HEADER ++ "\n";
    try expectRejected(header ++
        "/one.wasm,utf8,text/markdown,10,utf8,text/html,20\n" ++
        "/two.wasm,utf8,text/plain,20,utf8,text/html,30\n", .content_type_mismatch, header.len + 50 + 15);
    try expectRejected(header ++
        "/one.wasm,utf8,text/markdown,10,bytes,,20\n" ++
        "/two.wasm,utf8,,20,utf8,,30\n", .encoding_mismatch, header.len + 42 + 10);
    try expectRejected(header ++
        "/one.wasm,utf8,,10,utf8,,20\n" ++
        "/gen.wasm,,,,utf8,,30\n", .generator_not_first, header.len + 28 + 10);
    try expectRejected(header ++ "/gen.wasm,,text/plain,,utf8,,30\n", .invalid_content_type, header.len + 11);
    try expectRejected(header ++ "/a.wasm,utf8,Text/Plain,10,utf8,,30\n", .invalid_content_type, header.len + 13);
    try expectRejected(header ++ "/a.wasm,utf8,,010,utf8,,30\n", .invalid_capacity, header.len + 14);
    try expectRejected(header ++ "/a.wasm,text,,10,utf8,,30\n", .invalid_encoding, header.len + 8);
    try expectRejected(header, .empty_recipe, header.len);
    try expectRejected("path,input\n", .invalid_csv, 10);
    try expectRejected("path,input_encoding,input_mime,input_capacity_bytes,output_encoding,output_mime,output_bytes\n", .invalid_header, 80);
    try expectRejected(header ++ "/one.wasm,bytes,application/wasm,10,utf8,text/javascript,20", .invalid_csv, header.len + 59);
}

test "content type parameters: last value wins, case-insensitive names" {
    try std.testing.expectEqualStrings("2", parameter("a/b;k=1;K=2", "k").?);
    try std.testing.expect(parameter("a/b", "k") == null);
    try std.testing.expect(contentTypeAccepts("a/b;k=2", "a/b;k=1;k=2"));
    try std.testing.expect(!contentTypeAccepts("a/b;k=1", "a/b;k=1;k=2"));
    try std.testing.expect(contentTypeAccepts("a/b;x=1", "a/b;y=2"));
    try std.testing.expect(!contentTypeAccepts("a/b", "a/c"));
}

test "validates content type parameters" {
    try std.testing.expect(validContentType("image/ktx2;vkFormat=R8G8B8A8_SRGB;colorPrimaries=BT709"));
    try std.testing.expect(!validContentType("a/b;"));
    try std.testing.expect(!validContentType("a/b;k"));
    try std.testing.expect(!validContentType("a/b;k="));
    try std.testing.expect(!validContentType("a/b;=v"));
    try std.testing.expect(!validContentType("a/b;k=v;"));
    try std.testing.expect(!validContentType("a/b;k=\"v\""));
    try std.testing.expect(!validContentType("a/b k=v"));
    try std.testing.expect(validContentType(FORM_DATA_CANONICAL));
    try std.testing.expect(!validContentType(FORM_DATA ++ BOUNDARY_PREFIX ++ "12345678-0000-0000-0000-000000000000"));
}

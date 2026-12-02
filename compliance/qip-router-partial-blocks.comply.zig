// Server-rendered partial blocks: the `<?start name="..."?>...<?end?>` blocks a
// QIP router replaces with the output of a component pipeline before the
// `application/warc` layer.
//
// Each case is a whole router request: a multipart body with a `site` part
// (itself a multipart body, one part per file named by its path with a
// leading `/`) and a `:path`. An accepted case expects the exact response body; a rejected case
// expects the request to fail instead of serving the page. The target is
// `application/wasm/qip-router-get-body.wasm`, or an adapter that gives another
// router the same request and returns its body.
//
// Expected bytes are written by hand. Nothing here is copied from a router's
// output, and the steps are the tiny WAT components in
// `qip-router-partial-blocks-fixtures/`, each simple enough to run in your
// head:
//
//   /echo.wasm          UTF-8 in, the same UTF-8 out, no declared types
//   /to-bytes.wasm      bytes in, the same bytes out, no declared types
//   /to-html.wasm       UTF-8 in, the same out, declared as text/html
//   /to-png.wasm        bytes in, the same out, declared as image/png
//   /csv-only.wasm      the same out, but declares its input as text/csv
//   /append-digit.wasm  appends the `digit` uniform (default 0) as one digit
//   /reject.wasm        rejects every input
//   /trap.wasm          traps on every input
//
// Every site also holds the files in `shared_files` below.
const std = @import("std");

extern "qip" fn must_render_exactly(
    ordinal: u64,
    input_ptr: u32,
    input_len: u32,
    expected_ptr: u32,
    expected_len: u32,
) i32;

extern "qip" fn must_reject(ordinal: u64, input_ptr: u32, input_len: u32) i32;

const File = struct { path: []const u8, body: []const u8 };

const fixtures = "qip-router-partial-blocks-fixtures/";

const shared_files = [_]File{
    .{ .path = "words.txt", .body = "a < b & c > d" },
    .{ .path = "table.csv", .body = "k,v" },
    .{ .path = "notes.md", .body = "# Notes" },
    .{ .path = "docs/words.txt", .body = "docs words" },
    .{ .path = "_components/echo.wasm", .body = @embedFile(fixtures ++ "echo.wasm") },
    .{ .path = "_components/to-bytes.wasm", .body = @embedFile(fixtures ++ "to-bytes.wasm") },
    .{ .path = "_components/to-html.wasm", .body = @embedFile(fixtures ++ "to-html.wasm") },
    .{ .path = "_components/to-png.wasm", .body = @embedFile(fixtures ++ "to-png.wasm") },
    .{ .path = "_components/csv-only.wasm", .body = @embedFile(fixtures ++ "csv-only.wasm") },
    .{ .path = "_components/append-digit.wasm", .body = @embedFile(fixtures ++ "append-digit.wasm") },
    .{ .path = "_components/reject.wasm", .body = @embedFile(fixtures ++ "reject.wasm") },
    .{ .path = "_components/trap.wasm", .body = @embedFile(fixtures ++ "trap.wasm") },
    // The only content recipe: Markdown becomes text/html with "!" appended.
    .{ .path = "_recipes/text/markdown/10-md-to-html.wasm", .body = @embedFile(fixtures ++ "md-to-html.wasm") },
};

const Case = struct {
    /// Site parts for this case's own files.
    files: []const u8,
    path: []const u8,
    /// The response body, or null when the request must be rejected.
    expected: ?[]const u8,
};

/// `index.html` holds `page`; `GET /` must return `expected`.
fn renders(comptime page: []const u8, comptime expected: []const u8) Case {
    return .{ .files = sitePart("index.html", page), .path = "/", .expected = expected };
}

/// `index.html` holds `page`; `GET /` must be rejected.
fn rejects(comptime page: []const u8) Case {
    return .{ .files = sitePart("index.html", page), .path = "/", .expected = null };
}

/// One file at `file`, requested at `path`.
fn rendersAt(comptime file: []const u8, comptime path: []const u8, comptime body: []const u8, comptime expected: []const u8) Case {
    return .{ .files = sitePart(file, body), .path = path, .expected = expected };
}

const cases = [_]Case{
    // ---- Input ----------------------------------------------------------

    // Inline text.
    renders(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>hi</p>
    ),
    // Inline text is HTML text, so its character references are decoded
    // before the step sees them. to-html shows the decoded bytes.
    renders(
        \\<p><?start name="a"?><qip-input>&lt;b&gt;Tom &amp;amp; Jo&lt;/b&gt;</qip-input><qip-step src="/to-html.wasm"></qip-step><?end?></p>
    ,
        \\<p><b>Tom &amp; Jo</b></p>
    ),
    // A hidden input's value, decoded the same way.
    renders(
        \\<p><?start name="a"?><input type="hidden" name="input" value="say &quot;hi&quot;"><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>say "hi"</p>
    ),
    // A percent-encoded data: URL.
    renders(
        \\<p><?start name="a"?><qip-input src="data:text/plain,hi%20there%21"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>hi there!</p>
    ),
    // A data: URL with no media type.
    renders(
        \\<p><?start name="a"?><qip-input src="data:,hi"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>hi</p>
    ),
    // A base64 data: URL.
    renders(
        \\<p><?start name="a"?><qip-input src="data:text/plain;base64,aGk="></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>hi</p>
    ),
    // A site file.
    renders(
        \\<p><?start name="a"?><qip-input src="/table.csv"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>k,v</p>
    ),
    // No input element: the first step receives zero bytes.
    renders(
        \\<p><?start name="a"?><qip-step src="/append-digit.wasm"></qip-step><?end?></p>
    ,
        \\<p>0</p>
    ),
    // A site route gives the file as written, not its content recipe output:
    // no "!" from md-to-html, by source route or by pretty route.
    renders(
        \\<p><?start name="a"?><qip-input src="/notes.md"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p># Notes</p>
    ),
    renders(
        \\<p><?start name="a"?><qip-input src="/notes"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p># Notes</p>
    ),
    // Relative `src` values resolve against the page's path.
    rendersAt("docs/page.html", "/docs/page",
        \\<p><?start name="a"?><qip-input src="words.txt"></qip-input><qip-step src="../echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>docs words</p>
    ),

    // ---- Steps and uniforms ---------------------------------------------

    // Steps run in document order, each with its own uniforms.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step src="/append-digit.wasm" data-uniform-digit="1"></qip-step><qip-step src="/append-digit.wasm" data-uniform-digit="2"></qip-step><?end?></p>
    ,
        \\<p>x12</p>
    ),
    // A uniform does not carry over to the next step.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step src="/append-digit.wasm" data-uniform-digit="5"></qip-step><qip-step src="/append-digit.wasm"></qip-step><?end?></p>
    ,
        \\<p>x50</p>
    ),
    // Hexadecimal uniform values.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step src="/append-digit.wasm" data-uniform-digit="0x9"></qip-step><?end?></p>
    ,
        \\<p>x9</p>
    ),
    // `<source>` children are ordered alternatives: the first to accept wins.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step><source src="/reject.wasm" type="application/wasm"><source src="/append-digit.wasm" type="application/wasm" data-uniform-digit="2"></qip-step><?end?></p>
    ,
        \\<p>x2</p>
    ),
    // Alternatives after the one that accepts do not run, so trap.wasm is
    // never reached.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step><source src="/append-digit.wasm" data-uniform-digit="1"><source src="/trap.wasm"></qip-step><?end?></p>
    ,
        \\<p>x1</p>
    ),
    // An alternative whose declared input type does not match is skipped.
    renders(
        \\<p><?start name="a"?><qip-input src="data:text/plain,x"></qip-input><qip-step><source src="/csv-only.wasm"><source src="/append-digit.wasm" data-uniform-digit="3"></qip-step><?end?></p>
    ,
        \\<p>x3</p>
    ),
    // Uniforms on `<qip-step>` are defaults for each `<source>`.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step data-uniform-digit="4"><source src="/append-digit.wasm"></qip-step><?end?></p>
    ,
        \\<p>x4</p>
    ),
    // A `<source>` uniform overrides the step default.
    renders(
        \\<p><?start name="a"?><qip-input>x</qip-input><qip-step data-uniform-digit="4"><source src="/append-digit.wasm" data-uniform-digit="6"></qip-step><?end?></p>
    ,
        \\<p>x6</p>
    ),

    // ---- Media types ----------------------------------------------------

    // A site file's type comes from its extension.
    renders(
        \\<p><?start name="a"?><qip-input src="/table.csv"></qip-input><qip-step src="/csv-only.wasm"></qip-step><?end?></p>
    ,
        \\<p>k,v</p>
    ),
    // `type` on `<qip-input>` overrides it.
    renders(
        \\<p><?start name="a"?><qip-input src="/words.txt" type="text/csv"></qip-input><qip-step src="/csv-only.wasm"></qip-step><?end?></p>
    ,
        \\<p>a &lt; b &amp; c &gt; d</p>
    ),
    // Inline text has no type, so any step accepts it.
    renders(
        \\<p><?start name="a"?><qip-input>k,v</qip-input><qip-step src="/csv-only.wasm"></qip-step><?end?></p>
    ,
        \\<p>k,v</p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input src="/words.txt"></qip-input><qip-step src="/csv-only.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input src="data:text/plain,x"></qip-input><qip-step src="/csv-only.wasm"></qip-step><?end?></p>
    ),

    // ---- Output ---------------------------------------------------------

    // Text output is escaped: `&`, `<` and `>` only.
    renders(
        \\<p><?start name="a"?><qip-input src="/words.txt"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>a &lt; b &amp; c &gt; d</p>
    ),
    renders(
        \\<p><?start name="a"?><qip-input>"q" it's</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>"q" it's</p>
    ),
    // text/html output is spliced in as it is.
    renders(
        \\<p><?start name="a"?><qip-input src="/words.txt"></qip-input><qip-step src="/to-html.wasm"></qip-step><?end?></p>
    ,
        \\<p>a < b & c > d</p>
    ),
    // image/* output becomes an <img> with a base64 data: URL. The three
    // lengths cover each padding.
    renders(
        \\<p><?start name="a"?><qip-input>abc</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YWJj"></p>
    ),
    renders(
        \\<p><?start name="a"?><qip-input>ab</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YWI="></p>
    ),
    renders(
        \\<p><?start name="a"?><qip-input>a</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YQ=="></p>
    ),
    // Image bytes need not be UTF-8: FF 00 FE.
    renders(
        \\<p><?start name="a"?><qip-input src="data:;base64,/wD+"></qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,/wD+"></p>
    ),
    // `alt` on the start is decoded, then escaped onto the <img>.
    renders(
        \\<p><?start name="a" alt="Sales &amp; &quot;Mean&quot;"?><qip-input>abc</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YWJj" alt="Sales &amp; &quot;Mean&quot;"></p>
    ),
    renders(
        \\<p><?start name="a" alt='a "b" <c>'?><qip-input>abc</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YWJj" alt="a &quot;b&quot; &lt;c&gt;"></p>
    ),
    renders(
        \\<p><?start name="a" alt=""?><qip-input>abc</qip-input><qip-step src="/to-png.wasm"></qip-step><?end?></p>
    ,
        \\<p><img src="data:image/png;base64,YWJj" alt=""></p>
    ),
    // `alt` describes an image, so it is an error on other output.
    rejects(
        \\<p><?start name="a" alt="no"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a" alt="no"?><qip-input>hi</qip-input><qip-step src="/to-html.wasm"></qip-step><?end?></p>
    ),
    // Output that is neither an image nor valid UTF-8 (a lone FF byte).
    rejects(
        \\<p><?start name="a"?><qip-input src="data:;base64,/w=="></qip-input><qip-step src="/to-bytes.wasm"></qip-step><?end?></p>
    ),
    // Output is not scanned again: a block written by a component stays as
    // text, and does not take the name "b" from the authored block after it.
    renders(
        \\<p><?start name="a"?><qip-input>&lt;?start name="b"?&gt;&lt;?end?&gt;</qip-input><qip-step src="/to-html.wasm"></qip-step><?end?></p><p><?start name="b"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p><?start name="b"?><?end?></p><p>hi</p>
    ),

    // ---- Where blocks are found -----------------------------------------

    // A page without blocks is unchanged.
    renders(
        \\<!doctype html><p>a < b it's</p>
    ,
        \\<!doctype html><p>a < b it's</p>
    ),
    // Several blocks, including two with nothing between them.
    renders(
        \\<p><?start name="a"?><qip-input>1</qip-input><qip-step src="/echo.wasm"></qip-step><?end?><?start name="b"?><qip-input>2</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p><?start name="c"?><qip-input>3</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>12</p><p>3</p>
    ),
    // A block inside running text.
    renders(
        \\<p>Before <?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?> after.</p>
    ,
        \\<p>Before hi after.</p>
    ),
    // A block over several lines, with a comment between its elements. The
    // whitespace inside the block goes; the whitespace around it stays.
    renders(
        \\<main>
        \\<?start name="a"?>
        \\  <qip-input src="/table.csv"></qip-input>
        \\  <!-- two steps -->
        \\  <qip-step name="first" src="/append-digit.wasm"
        \\            data-uniform-digit="1"></qip-step>
        \\  <qip-step name="second" src="/append-digit.wasm" data-uniform-digit="2"></qip-step>
        \\<?end?>
        \\</main>
    ,
        \\<main>
        \\k,v12
        \\</main>
    ),
    // Whitespace inside the start and end, and a single-quoted name.
    renders(
        \\<p><?start
        \\  name='a'  ?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end ?></p>
    ,
        \\<p>hi</p>
    ),
    // A `<` that does not open a tag is text. The apostrophes either side of
    // the block must not pair up as a quoted value and hide it.
    renders(
        \\<p>if a < b it's fine</p><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p>it's</p>
    ,
        \\<p>if a < b it's fine</p><p>hi</p><p>it's</p>
    ),
    renders(
        \\<p>1 <2 it's</p><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p>it's</p>
    ,
        \\<p>1 <2 it's</p><p>hi</p><p>it's</p>
    ),
    // The same inside inline input.
    renders(
        \\<p><?start name="a"?><qip-input>a < b's</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>a &lt; b's</p>
    ),
    // An apostrophe inside a double-quoted attribute value.
    renders(
        \\<p title="it's"><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p title="it's">x</p>
    ,
        \\<p title="it's">hi</p><p title="it's">x</p>
    ),
    // A `>` inside a quoted attribute value does not end the tag.
    renders(
        \\<p title="a > b"><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p title="a > b">hi</p>
    ),
    // Block syntax inside an attribute value is not a block.
    renders(
        \\<p title="<?start name='a'?><?end?>">x</p>
    ,
        \\<p title="<?start name='a'?><?end?>">x</p>
    ),
    // Nor inside a comment. The name there is not taken, so the authored
    // block after it can use it.
    renders(
        \\<!-- <?start name="a"?><qip-step src="/missing.wasm"></qip-step><?end?> --><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<!-- <?start name="a"?><qip-step src="/missing.wasm"></qip-step><?end?> --><p>hi</p>
    ),
    // Nor inside raw-text elements.
    renders(
        \\<script>const s = '<?start name="a"?><?end?>';</script><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<script>const s = '<?start name="a"?><?end?>';</script><p>hi</p>
    ),
    renders(
        \\<style>p::before { content: '<?start name="a"?><?end?>'; }</style><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<style>p::before { content: '<?start name="a"?><?end?>'; }</style><p>hi</p>
    ),
    renders(
        \\<textarea><?start name="a"?><qip-step src="/missing.wasm"></qip-step><?end?></textarea><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<textarea><?start name="a"?><qip-step src="/missing.wasm"></qip-step><?end?></textarea><p>hi</p>
    ),
    renders(
        \\<title><?start name="a"?><?end?></title><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<title><?start name="a"?><?end?></title><p>hi</p>
    ),
    // Other processing instructions are left alone, including ones whose
    // target only begins with "start" or "end".
    renders(
        \\<?xml version="1.0"?><?starter?><?endless?><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<?xml version="1.0"?><?starter?><?endless?><p>hi</p>
    ),
    // Blocks in a content recipe's HTML output are rendered. md-to-html
    // appends the "!".
    rendersAt("index.md", "/",
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p>hi</p>!
    ),
    // Only HTML responses are rendered: a text file keeps its block.
    rendersAt("plain.txt", "/plain.txt",
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ,
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),

    // ---- Malformed blocks -----------------------------------------------
    // Each is one change away from the first case in this file.

    // No `<?end?>`.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step></p>
    ),
    // An `<?end?>` with no start, alone and after a complete block.
    rejects(
        \\<p>hi<?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p><?end?></p>
    ),
    // A start inside a block.
    rejects(
        \\<p><?start name="a"?><?start name="b"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?><?end?></p>
    ),
    // The start closes with `>` instead of `?>`.
    rejects(
        \\<p><?start name="a"><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // No name, an empty name, and a name with no value.
    rejects(
        \\<p><?start?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name=""?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // Two names on one start.
    rejects(
        \\<p><?start name="a" name="b"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // The same name on two blocks, however it is quoted.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p><?start name='a'?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // An attribute other than `name` and `alt`, and an uppercase one.
    rejects(
        \\<p><?start name="a" id="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start NAME="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // No step.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><?end?></p>
    ),
    // Two inputs.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-input>ho</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><input type="hidden" name="input" value="ho"><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // Inline input that is never closed.
    rejects(
        \\<p><?start name="a"?><qip-input>hi<qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // An `<input>` that is not the hidden `input` field.
    rejects(
        \\<p><?start name="a"?><input type="hidden" name="other" value="hi"><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><input type="checkbox" name="input" value="hi"><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // An unknown attribute on `<qip-input>`.
    rejects(
        \\<p><?start name="a"?><qip-input href="/words.txt"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // A data: URL with no comma.
    rejects(
        \\<p><?start name="a"?><qip-input src="data:text/plain"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // Anything else inside a block: another element, or bare text.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><b>x</b><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input>x<qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    // An uppercase element inside a block.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><QIP-STEP src="/echo.wasm"></QIP-STEP><?end?></p>
    ),
    // A step with neither `src` nor a `<source>`, and a `<source>` with no
    // `src`.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step><source type="application/wasm"></qip-step><?end?></p>
    ),
    // A step child that is not a `<source>`.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step><qip-step src="/echo.wasm"></qip-step></qip-step><?end?></p>
    ),
    // A step type other than application/wasm.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm" type="text/javascript"></qip-step><?end?></p>
    ),
    // The same attribute twice.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm" src="/echo.wasm"></qip-step><?end?></p>
    ),

    // ---- Missing files and failing steps --------------------------------

    // An input or a step that is not in the site.
    rejects(
        \\<p><?start name="a"?><qip-input src="/missing.txt"></qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/missing.wasm"></qip-step><?end?></p>
    ),
    // Every alternative is resolved before any runs, so a missing one fails
    // even after one that would accept.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step><source src="/echo.wasm"><source src="/missing.wasm"></qip-step><?end?></p>
    ),
    // A step that rejects, and a step whose alternatives all reject.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/reject.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step><source src="/reject.wasm"><source src="/reject.wasm"></qip-step><?end?></p>
    ),
    // A trap. It is not a rejection, so the next alternative does not run.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/trap.wasm"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step><source src="/trap.wasm"><source src="/echo.wasm"></qip-step><?end?></p>
    ),
    // A failure in a later block fails the page, whatever came before.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/echo.wasm"></qip-step><?end?></p><p><?start name="b"?><qip-input>hi</qip-input><qip-step src="/reject.wasm"></qip-step><?end?></p>
    ),
    // A uniform the component does not have, a value that is not a number,
    // and an empty value.
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/append-digit.wasm" data-uniform-nope="1"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/append-digit.wasm" data-uniform-digit="seven"></qip-step><?end?></p>
    ),
    rejects(
        \\<p><?start name="a"?><qip-input>hi</qip-input><qip-step src="/append-digit.wasm" data-uniform-digit=""></qip-step><?end?></p>
    ),
};

// ---- Request assembly ---------------------------------------------------
// The site and request framing are built at comptime. `comply` only joins the
// pieces of one request into `request` before declaring its case.

const boundary = "uuid-00000000-0000-0000-0000-000000000000";
const site_boundary = "qip-router-partial-blocks-site";

const request_head = "--" ++ boundary ++ "\r\nContent-Disposition: form-data; name=\"site\"\r\n\r\n";
const request_middle = shared_parts ++ "--" ++ site_boundary ++ "--" ++
    "\r\n--" ++ boundary ++ "\r\nContent-Disposition: form-data; name=\":path\"\r\n\r\n";
const request_tail = "\r\n--" ++ boundary ++ "--\r\n";

/// The shared files' parts. The case's own parts come first, so the site
/// opens with a boundary line either way.
const shared_parts = blk: {
    var bytes: []const u8 = "";
    for (shared_files) |file| bytes = bytes ++ sitePart(file.path, file.body);
    break :blk bytes;
};

/// One site part: its boundary line, a `Content-Disposition` naming `/path`,
/// the body and the CRLF that ends it.
fn sitePart(comptime path: []const u8, comptime body: []const u8) []const u8 {
    comptime {
        @setEvalBranchQuota(100_000);
        if (std.mem.indexOf(u8, body, "--" ++ site_boundary) != null) @compileError("site boundary in " ++ path);
        return "--" ++ site_boundary ++ "\r\nContent-Disposition: form-data; name=\"/" ++ path ++ "\"\r\n\r\n" ++ body ++ "\r\n";
    }
}

var request: [32 * 1024]u8 = undefined;

fn declare(ordinal: u64, case: *const Case) void {
    var len: usize = 0;
    for ([_][]const u8{ request_head, case.files, request_middle, case.path, request_tail }) |piece| {
        @memcpy(request[len..][0..piece.len], piece);
        len += piece.len;
    }
    const input_ptr: u32 = @intCast(@intFromPtr(&request));
    if (case.expected) |expected| {
        _ = must_render_exactly(ordinal, input_ptr, @intCast(len), @intCast(@intFromPtr(expected.ptr)), @intCast(expected.len));
    } else {
        _ = must_reject(ordinal, input_ptr, @intCast(len));
    }
}

export fn comply() i32 {
    for (&cases, 0..) |*case, ordinal| declare(ordinal, case);
    return cases.len;
}

comptime {
    // A changed count means a case was added or lost; update it on purpose.
    std.debug.assert(cases.len == 98);
    std.debug.assert(request_head.len + request_middle.len + request_tail.len + 4096 <= request.len);
}

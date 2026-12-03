//! Builds a whole QIP Router site as one transformed WARC, like
//! `qip-router warc -C <site>`, running every recipe in the bounded Zig Wasm
//! interpreter.
//!
//! Input is `multipart/form-data` with one `site` part: the site as a
//! multipart body with one part per file, named by its path with a leading `/`,
//! as for `qip-router-get.wasm`. There is no `:path` part.
//!
//! Each route, component and element gets one response record, in path order,
//! after its content recipes and server-rendered partial blocks. Then the
//! site's `application/warc` recipes run once over the whole archive. A root
//! `CNAME` file sets the records' origin to `https://<domain>`, as in the
//! other routers; otherwise it is `http://qip.local`. Content filters and
//! `--host` are not supported.
//!
//! A whole site needs far more instructions than one GET, so the budget is
//! set in millions with `instruction_budget_millions`. Failures use the modes
//! in `lib/qip-router.zig`; mode 2 is never used, and mode 5 also covers an
//! archive over 256 MiB.

const router = @import("qip_router");

const OUTPUT_CONTENT_TYPE = "application/warc";
/// Ten trillion. This site needs about 2.5 trillion.
const DEFAULT_INSTRUCTION_BUDGET_MILLIONS: u32 = 10_000_000;

var instruction_budget_millions: u32 = DEFAULT_INSTRUCTION_BUDGET_MILLIONS;

export fn input_ptr() u32 {
    return router.inputPtr();
}

export fn input_bytes_cap() u32 {
    return router.INPUT_CAP;
}

export fn output_bytes_cap() u32 {
    return router.WARC_CAP;
}

export fn input_content_type_ptr() u32 {
    return router.inputContentTypePtr();
}

export fn input_content_type_size() u32 {
    return router.input_content_type.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(OUTPUT_CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return OUTPUT_CONTENT_TYPE.len;
}

export fn failure_modes_per_input_offset() u32 {
    return router.FAILURE_MODES;
}

export fn uniform_set_instruction_budget_millions(value: u32) u32 {
    instruction_budget_millions = @max(value, 1);
    return instruction_budget_millions;
}

export fn render(input_size: u32) router.RenderResult {
    return router.renderWarc(input_size, @as(u64, instruction_budget_millions) * 1_000_000);
}

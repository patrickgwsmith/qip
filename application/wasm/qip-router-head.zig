//! Answers an HTTP HEAD for one request path against a QIP Router site, like
//! `qip-router head -C <site> <path>`, running every recipe in the bounded Zig
//! Wasm interpreter.
//!
//! Input is the same as `qip-router-get.wasm`: `multipart/form-data` with a
//! `site` part (the site as a multipart body with one part per file, named by
//! its path with a leading `/`) and a `:path` part (the request target). See
//! `lib/qip-router.zig` for the full input contract and failure modes.
//!
//! Output is the HTTP response head: status line, headers and the blank line
//! that ends them, with no body. It is exactly the start of what
//! `qip-router-get.wasm` outputs, up to and including the first blank line. `Content-Length` gives the length of the
//! body a GET would send.
//!
//! Like HTTP HEAD, the body is still produced to find `Content-Length` and the
//! final `Content-Type`, so a recipe page costs as much as a GET. Error
//! statuses (400, 404) are output rather than rejected, so mode 2 is never
//! used.

const router = @import("qip_router");

const OUTPUT_CONTENT_TYPE = "message/http";

export fn input_ptr() u32 {
    return router.inputPtr();
}

export fn input_bytes_cap() u32 {
    return router.INPUT_CAP;
}

export fn output_bytes_cap() u32 {
    return router.OUTPUT_CAP;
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

export fn uniform_set_instruction_budget(value: u32) u32 {
    return router.setInstructionBudget(value);
}

export fn render(input_size: u32) router.RenderResult {
    return router.render(input_size, .head);
}

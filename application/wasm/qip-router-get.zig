//! Answers an HTTP GET for one request path against a QIP Router site, like
//! `qip-router get -C <site> <path>`, running every recipe in the bounded Zig
//! Wasm interpreter.
//!
//! Input is `multipart/form-data` with a `site` part (the site as a multipart
//! body with one part per file, named by its path with a leading `/`) and a
//! `:path` part (the request target). See `lib/qip-router.zig` for the full
//! input contract, what routing covers and the failure modes.
//!
//! Output is the whole HTTP response as `message/http`: status line, headers,
//! blank line and body. Every status is a response, including redirects, 400
//! and 404, so mode 2 is never used. `qip-router-get-body.wasm` outputs only
//! the body, and `qip-router-head.wasm` only the head.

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
    return router.render(input_size, .response);
}

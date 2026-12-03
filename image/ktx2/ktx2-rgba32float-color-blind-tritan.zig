//! Simulates tritanopia and tritanomaly (blue-cone color vision deficiency) on
//! canonical linear BT.709 RGBA32F KTX2 using the Brettel, Viénot & Mollon
//! (1997) two-half-plane model in Smith & Pokorny (1975) LMS space. `severity`
//! accepts 0 through 1 and defaults to 1 (tritanopia).

const cvd = @import("lib/color-blind-rgba32float.zig");

export fn input_ptr() u32 {
    return cvd.inputPtr();
}

export fn input_bytes_cap() u32 {
    return cvd.inputBytesCap();
}

export fn output_bytes_cap() u32 {
    return cvd.outputBytesCap();
}

export fn input_content_type_ptr() u32 {
    return @intCast(@intFromPtr(cvd.CONTENT_TYPE.ptr));
}

export fn input_content_type_size() u32 {
    return cvd.CONTENT_TYPE.len;
}

export fn output_content_type_ptr() u32 {
    return @intCast(@intFromPtr(cvd.CONTENT_TYPE.ptr));
}

export fn output_content_type_size() u32 {
    return cvd.CONTENT_TYPE.len;
}

export fn uniform_set_severity(value: f32) f32 {
    return cvd.setSeverity(value);
}

export fn render(input_size_in: u32) cvd.RenderResult {
    return cvd.render(input_size_in, .tritan);
}

test {
    _ = cvd;
}

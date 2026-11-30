//! The spreadsheet from gui/spreadsheet.zig with SVG output instead of a KTX2
//! frame. The sheet, formulas, chart, editing and layout are shared; only the
//! drawing primitives differ. Pointer coordinates are in the SVG's 375x667
//! points, so present it with `svg-width="375" svg-height="667"`.

pub const spreadsheet_svg = true;

comptime {
    _ = @import("spreadsheet.zig");
}

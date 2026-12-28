const zui = @import("zui");

comptime {
    _ = zui.Sides.of(&.{ .below, .above, .below });
}

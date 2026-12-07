const zui = @import("zui");
const zui_design = @import("zui_design");

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(zui_design.default, .{ .transparency = 1.5 }, &tokens);
}

const zui = @import("zui");
const zui_design = @import("zui_design");

const out_of_range: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 } },
    .materials = .{ .overlay = .{ .blurred = .{ .alpha = 0.9, .radius = 0 } } },
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(out_of_range, .{}, &tokens);
}

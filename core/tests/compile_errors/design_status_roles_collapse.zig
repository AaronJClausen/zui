const zui = @import("zui");
const zui_design = @import("zui_design");

const red_success: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.16, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
        .success_hue = 20,
    },
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(red_success, .{ .contrast = zui_design.contrastDialOf(.high) }, &tokens);
}

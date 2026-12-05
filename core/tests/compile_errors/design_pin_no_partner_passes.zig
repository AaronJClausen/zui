const zui = @import("zui");
const zui_design = @import("zui_design");

const grey_raised_surface: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{.{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x777777) } }},
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(grey_raised_surface, .{ .theme = .dark, .contrast = zui_design.contrastDialOf(.high) }, &tokens);
}

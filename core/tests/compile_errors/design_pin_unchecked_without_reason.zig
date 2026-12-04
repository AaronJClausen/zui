const zui = @import("zui");
const zui_design = @import("zui_design");

const unexplained_pin: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{.{ .role = "surface_raised", .dark = .{ .unchecked = .{ .color = .rgb(0xff00ff), .reason = "" } } }},
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(unexplained_pin, .{ .theme = .dark }, &tokens);
}

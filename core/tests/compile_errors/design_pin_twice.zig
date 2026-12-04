const zui = @import("zui");
const zui_design = @import("zui_design");

const pinned_twice: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{
        .{ .role = "surface", .light = .{ .checked = .rgb(0xffffff) } },
        .{ .role = "surface", .dark = .{ .checked = .rgb(0x202020) } },
    },
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(pinned_twice, .{}, &tokens);
}

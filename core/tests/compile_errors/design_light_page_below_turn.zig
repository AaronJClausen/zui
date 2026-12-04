const zui = @import("zui");
const zui_design = @import("zui_design");

const light_page_below_the_turn: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .bases = .{ .light_page = .{ .lightness = 0.52, .chroma = 0.01, .hue = 250 } },
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(light_page_below_the_turn, .{}, &tokens);
}

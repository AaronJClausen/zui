const zui = @import("zui");
const zui_design = @import("zui_design");

const Roles = enum {
    brand,
    on_brand,

    pub const zuiPairs = .{ .brand = .on_brand, .on_brand = .brand };
};

const clashing_pair: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{
        .{ .role = "brand", .light = .{ .checked = .rgb(0x3a7bd5) } },
        .{ .role = "on_brand", .light = .{ .checked = .rgb(0xe0e8f0) } },
    },
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), Roles) = .{};
    _ = zui_design.resolve(clashing_pair, .{}, &tokens);
}

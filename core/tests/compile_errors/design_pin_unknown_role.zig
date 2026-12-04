const zui = @import("zui");
const zui_design = @import("zui_design");

const Roles = enum {
    brand,
    on_brand,

    pub const zuiPairs = .{ .brand = .on_brand, .on_brand = .brand };
};

const misspelt_pin: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{.{ .role = "brnad", .light = .{ .checked = .rgb(0x1f4fa2) } }},
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), Roles) = .{};
    _ = zui_design.resolve(misspelt_pin, .{}, &tokens);
}

const zui = @import("zui");
const zui_design = @import("zui_design");

const Roles = enum {
    chart_line,

    pub const zuiPairs = .{ .chart_line = .surface };
};

const faint_chart_line: zui.design.Design = .{
    .name = "demo.design",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 },
    },
    .pins = &.{.{ .role = "chart_line", .light = .{ .checked = .rgb(0xe8e8e8) } }},
};

comptime {
    var tokens: zui.design.Tokens(zui.Context(.{}), Roles) = .{};
    _ = zui_design.resolve(faint_chart_line, .{}, &tokens);
}

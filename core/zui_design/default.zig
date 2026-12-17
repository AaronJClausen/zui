const zui = @import("zui");

pub const default: zui.design.Design = .{
    .name = "zui_design.default",
    .seeds = .{
        .accent = .{ .lightness = 0.55, .chroma = 0.17, .hue = 258 },
        .neutral = .{ .lightness = 0.5, .chroma = 0.008, .hue = 258 },
        .danger_hue = 27,
        .warning_hue = 75,
        .success_hue = 150,
    },
    .type = .{ .ratio = 1.2, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .motion = .{ .press_scale = 0.97 },
};

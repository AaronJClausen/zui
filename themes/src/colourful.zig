const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const colourful: zui.design.Design = .{
    .name = "zui_themes.colourful",
    .seeds = .{
        .accent = .{ .lightness = 0.5915, .chroma = 0.2569, .hue = 322.9 },
        .neutral = .{ .lightness = 0.9867, .chroma = 0.0189, .hue = 162.95 },
    },
    .type = .{ .ratio = 1.25, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.14, .easing = .ease_out },
        .press = .{ .duration = 0.1, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 24 },
        .check = .{ .duration = 0.2, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.2, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.12, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.26, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.16, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 18 },
        .toast_exit = .{ .duration = 0.18, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 18 },
        .reorder = .{ .angular_frequency = 24 },
        .disclosure = .{ .duration = 0.24, .easing = .ease_in_out },
        .press_scale = 0.96,
    },
    .categories = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.24, .hue = 255 },
        .violet = .{ .lightness = 0.55, .chroma = 0.24, .hue = 300 },
        .rose = .{ .lightness = 0.55, .chroma = 0.24, .hue = 350 },
        .coral = .{ .lightness = 0.55, .chroma = 0.24, .hue = 35 },
        .amber = .{ .lightness = 0.55, .chroma = 0.24, .hue = 80 },
        .green = .{ .lightness = 0.55, .chroma = 0.24, .hue = 140 },
        .teal = .{ .lightness = 0.55, .chroma = 0.24, .hue = 195 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.03, .hue = 300 },
    }),
};

pub const profile: Profile = .{ .kind = .application };

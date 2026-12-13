const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const fun: zui.design.Design = .{
    .name = "zui_themes.fun",
    .seeds = .{
        .accent = .{ .lightness = 0.7236, .chroma = 0.1868, .hue = 48.90 },
        .neutral = .{ .lightness = 0.9766, .chroma = 0.0113, .hue = 252.09 },
    },
    .type = .{ .ratio = 1.333, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .round, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.12, .easing = .ease_out },
        .press = .{ .duration = 0.1, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 16 },
        .check = .{ .duration = 0.24, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.26, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.14, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.32, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.18, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 14 },
        .toast_exit = .{ .duration = 0.2, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 14 },
        .reorder = .{ .angular_frequency = 18 },
        .disclosure = .{ .duration = 0.28, .easing = .ease_in_out },
        .press_scale = 0.9,
    },
};

pub const profile: Profile = .{ .kind = .website };

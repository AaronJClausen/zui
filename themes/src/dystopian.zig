const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const dystopian: zui.design.Design = .{
    .name = "zui_themes.dystopian",
    .seeds = .{
        .accent = .{ .lightness = 0.6754, .chroma = 0.1160, .hue = 103.90 },
        .neutral = .{ .lightness = 0.9235, .chroma = 0.0067, .hue = 106.53 },
    },
    .type = .{ .ratio = 1.333, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .face = .monospace, .corner_shape = .round, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.3, .easing = .ease_in },
        .press = .{ .duration = 0.2, .easing = .ease_in },
        .toggle = .{ .angular_frequency = 8 },
        .check = .{ .duration = 0.35, .easing = .ease_in },
        .popover_enter = .{ .duration = 0.4, .easing = .ease_in },
        .popover_exit = .{ .duration = 0.3, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.5, .easing = .ease_in },
        .dialog_exit = .{ .duration = 0.4, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 7 },
        .toast_exit = .{ .duration = 0.4, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 7 },
        .reorder = .{ .angular_frequency = 9 },
        .disclosure = .{ .duration = 0.5, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .game };

const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const dystopian: zui.design.Design = .{
    .name = "zui_themes.dystopian",
    .seeds = .{
        .accent = .{ .lightness = 0.6754, .chroma = 0.1160, .hue = 103.90 },
        .neutral = .{ .lightness = 0.9235, .chroma = 0.0067, .hue = 106.53 },
    },
    .type = .{ .ratio = 1.333, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .face = .monospace, .corner_shape = .round, .corner_radius = .sharp, .motion_target = .slowest },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .bubble }),
    .motion = .{
        .state = .{ .pace = .quick, .easing = .ease_in },
        .press = .{ .pace = .quick, .easing = .ease_in },
        .check = .{ .pace = .quick, .easing = .ease_in },
        .popover_enter = .{ .pace = .standard, .easing = .ease_in },
        .popover_exit = .{ .pace = .quick, .easing = .ease_in },
        .dialog_enter = .{ .pace = .standard, .easing = .ease_in },
        .dialog_exit = .{ .pace = .quick, .easing = .ease_in },
        .toast_exit = .{ .pace = .quick, .easing = .ease_in },
        .disclosure = .{ .pace = .standard, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .game };

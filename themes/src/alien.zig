const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const alien: zui.design.Design = .{
    .name = "zui_themes.alien",
    .seeds = .{
        .accent = .{ .lightness = 0.8128, .chroma = 0.2153, .hue = 135.63 },
        .neutral = .{ .lightness = 0.9348, .chroma = 0.0214, .hue = 306.83 },
        // Outside a traffic light's red, amber and green
        .danger_hue = 350,
        .warning_hue = 45,
        .success_hue = 190,
    },
    .type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .soft, .motion_target = .slowest },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .pace = .quick, .easing = .ease_in_out },
        .press = .{ .pace = .quick, .easing = .ease_in_out },
        .toggle = .{ .angular_frequency = 10 },
        .check = .{ .pace = .quick, .easing = .ease_in_out },
        .popover_enter = .{ .pace = .standard, .easing = .ease_in_out },
        .popover_exit = .{ .pace = .quick, .easing = .ease_in_out },
        .dialog_enter = .{ .pace = .standard, .easing = .ease_in_out },
        .dialog_exit = .{ .pace = .quick, .easing = .ease_in_out },
        .toast_enter = .{ .angular_frequency = 9 },
        .toast_exit = .{ .pace = .quick, .easing = .ease_in_out },
        .drawer = .{ .angular_frequency = 9 },
        .reorder = .{ .angular_frequency = 11 },
        .disclosure = .{ .pace = .standard, .easing = .ease_in_out },
        .press_scale = 1.03,
    },
};

pub const profile: Profile = .{ .kind = .game };

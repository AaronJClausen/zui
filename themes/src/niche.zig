const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const niche: zui.design.Design = .{
    .name = "zui_themes.niche",
    .seeds = .{
        .accent = .{ .lightness = 0.7833, .chroma = 0.1984, .hue = 125.61 },
        .neutral = .{ .lightness = 0.9533, .chroma = 0.0068, .hue = 325.63 },
        // Neither a traffic light's red, amber and green, nor the accent's yellow-green
        .danger_hue = 350,
        .warning_hue = 55,
        .success_hue = 185,
    },
    .type = .{ .ratio = 1.5, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .square },
    .shapes = .init(.{ .control = .square, .container = .square, .popup = .square, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.08, .easing = .ease_out },
        .press = .{ .duration = 0.06, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 32 },
        .check = .{ .duration = 0.1, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.1, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.08, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.14, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.1, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 26 },
        .toast_exit = .{ .duration = 0.1, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 26 },
        .reorder = .{ .angular_frequency = 32 },
        .disclosure = .{ .duration = 0.12, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .website };

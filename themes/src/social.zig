const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const social: zui.design.Design = .{
    .name = "zui_themes.social",
    .seeds = .{
        .accent = .{ .lightness = 0.6402, .chroma = 0.2401, .hue = 4.48 },
        .neutral = .{ .lightness = 0.977, .chroma = 0.004, .hue = 286.33 },
    },
    .type = .{ .ratio = 1.2, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .bubble },
    .shapes = .init(.{ .control = .bubble, .container = .soft, .popup = .soft, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.12, .easing = .ease_out },
        .press = .{ .duration = 0.08, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 26 },
        .check = .{ .duration = 0.18, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.18, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.24, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.14, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 20 },
        .toast_exit = .{ .duration = 0.16, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 20 },
        .reorder = .{ .angular_frequency = 28 },
        .disclosure = .{ .duration = 0.2, .easing = .ease_in_out },
        .press_scale = 0.96,
    },
};

pub const profile: Profile = .{ .kind = .application };

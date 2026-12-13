const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const futuristic: zui.design.Design = .{
    .name = "zui_themes.futuristic",
    .seeds = .{
        .accent = .{ .lightness = 0.6904, .chroma = 0.1461, .hue = 234.82 },
        .neutral = .{ .lightness = 0.9541, .chroma = 0.0127, .hue = 244.26 },
    },
    .type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .smooth, .popup = .smooth, .chip = .smooth, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.1, .easing = .ease_out },
        .press = .{ .duration = 0.06, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 40 },
        .check = .{ .duration = 0.14, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.16, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.2, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.12, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 34 },
        .toast_exit = .{ .duration = 0.12, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 34 },
        .reorder = .{ .angular_frequency = 38 },
        .disclosure = .{ .duration = 0.16, .easing = .ease_in_out },
        .press_scale = 0.98,
    },
};

pub const profile: Profile = .{ .kind = .game };

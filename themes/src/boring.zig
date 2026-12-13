const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const boring: zui.design.Design = .{
    .name = "zui_themes.boring",
    .seeds = .{
        .accent = .{ .lightness = 0.5231, .chroma = 0.0279, .hue = 254.08 },
        .neutral = .{ .lightness = 0.9674, .chroma = 0.0013, .hue = 286.38 },
    },
    .type = .{ .ratio = 1.125, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0, .easing = .linear },
        .press = .{ .duration = 0, .easing = .linear },
        .toggle = .{ .angular_frequency = 80 },
        .check = .{ .duration = 0, .easing = .linear },
        .popover_enter = .{ .duration = 0, .easing = .linear },
        .popover_exit = .{ .duration = 0, .easing = .linear },
        .dialog_enter = .{ .duration = 0, .easing = .linear },
        .dialog_exit = .{ .duration = 0, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 80 },
        .toast_exit = .{ .duration = 0, .easing = .linear },
        .drawer = .{ .angular_frequency = 80 },
        .reorder = .{ .angular_frequency = 80 },
        .disclosure = .{ .duration = 0, .easing = .linear },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

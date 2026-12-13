const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const angular: zui.design.Design = .{
    .name = "zui_themes.angular",
    .seeds = .{
        .accent = .{ .lightness = 0.6372, .chroma = 0.1838, .hue = 36.48 },
        .neutral = .{ .lightness = 0.9612, .chroma = 0, .hue = 0 },
    },
    .type = .{ .ratio = 1.333, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .chamfer, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.09, .easing = .linear },
        .press = .{ .duration = 0.09, .easing = .linear },
        .toggle = .{ .angular_frequency = 34 },
        .check = .{ .duration = 0.1, .easing = .linear },
        .popover_enter = .{ .duration = 0.12, .easing = .linear },
        .popover_exit = .{ .duration = 0.09, .easing = .linear },
        .dialog_enter = .{ .duration = 0.16, .easing = .linear },
        .dialog_exit = .{ .duration = 0.12, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 30 },
        .toast_exit = .{ .duration = 0.12, .easing = .linear },
        .drawer = .{ .angular_frequency = 30 },
        .reorder = .{ .angular_frequency = 34 },
        .disclosure = .{ .duration = 0.14, .easing = .linear },
        .press_scale = 0.98,
    },
};

pub const profile: Profile = .{ .kind = .application };

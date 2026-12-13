const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const nerdy: zui.design.Design = .{
    .name = "zui_themes.nerdy",
    .seeds = .{
        .accent = .{ .lightness = 0.7266, .chroma = 0.2085, .hue = 148.34 },
        .neutral = .{ .lightness = 0.1795, .chroma = 0.0197, .hue = 150.92 },
        .success_hue = 195, // not the green accent
    },
    .type = .{ .ratio = 1.2, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .face = .monospace, .corner_shape = .chamfer, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .sharp }),
    .motion = .{
        .state = .{ .duration = 0.04, .easing = .linear },
        .press = .{ .duration = 0.04, .easing = .linear },
        .toggle = .{ .angular_frequency = 40 },
        .check = .{ .duration = 0.05, .easing = .linear },
        .popover_enter = .{ .duration = 0.05, .easing = .linear },
        .popover_exit = .{ .duration = 0.04, .easing = .linear },
        .dialog_enter = .{ .duration = 0.06, .easing = .linear },
        .dialog_exit = .{ .duration = 0.05, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 40 },
        .toast_exit = .{ .duration = 0.05, .easing = .linear },
        .drawer = .{ .angular_frequency = 40 },
        .reorder = .{ .angular_frequency = 40 },
        .disclosure = .{ .duration = 0.06, .easing = .linear },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

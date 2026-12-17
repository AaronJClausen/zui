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
    .factors = .{ .face = .monospace, .corner_shape = .chamfer, .corner_radius = .sharp, .motion_target = .fastest },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .sharp }),
    .motion = .{
        .state = .{ .pace = .quick, .easing = .linear },
        .press = .{ .pace = .quick, .easing = .linear },
        .check = .{ .pace = .quick, .easing = .linear },
        .popover_enter = .{ .pace = .standard, .easing = .linear },
        .popover_exit = .{ .pace = .quick, .easing = .linear },
        .dialog_enter = .{ .pace = .standard, .easing = .linear },
        .dialog_exit = .{ .pace = .quick, .easing = .linear },
        .toast_exit = .{ .pace = .quick, .easing = .linear },
        .disclosure = .{ .pace = .standard, .easing = .linear },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

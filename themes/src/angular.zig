const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const angular: zui.design.Design = .{
    .name = "zui_themes.angular",
    .seeds = .{
        .accent = .{ .lightness = 0.6372, .chroma = 0.1838, .hue = 36.48 },
        .neutral = .{ .lightness = 0.9612, .chroma = 0, .hue = 0 },
    },
    .type = .{ .ratio = 1.333, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .chamfer, .corner_radius = .smooth, .motion_target = .faster },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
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
        .press_scale = 0.98,
    },
};

pub const profile: Profile = .{ .kind = .application };

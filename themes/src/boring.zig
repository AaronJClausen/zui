const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const boring: zui.design.Design = .{
    .name = "zui_themes.boring",
    .seeds = .{
        .accent = .{ .lightness = 0.5231, .chroma = 0.0279, .hue = 254.08 },
        .neutral = .{ .lightness = 0.9674, .chroma = 0.0013, .hue = 286.38 },
    },
    .type = .{ .ratio = 1.125, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth, .motion_style = .none },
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
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

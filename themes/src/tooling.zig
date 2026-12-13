const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const tooling: zui.design.Design = .{
    .name = "zui_themes.tooling",
    .seeds = .{
        .accent = .{ .lightness = 0.5362, .chroma = 0.0888, .hue = 205.03 },
        .neutral = .{ .lightness = 0.9659, .chroma = 0.0025, .hue = 228.78 },
    },
    .type = .{ .ratio = 1.125, .body_size = 13, .x_height = 5.2 },
    .factors = .{ .corner_shape = .round, .corner_radius = .square },
    .shapes = .init(.{ .control = .square, .container = .square, .popup = .square, .chip = .square, .image = .square, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 2, .m = 4, .l = 6, .xl = 8, .xxl = 12 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 12, .xxl = 16 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.06, .easing = .ease_out },
        .press = .{ .duration = 0.05, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 36 },
        .check = .{ .duration = 0.08, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.08, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.06, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.12, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.08, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 30 },
        .toast_exit = .{ .duration = 0.08, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 30 },
        .reorder = .{ .angular_frequency = 36 },
        .disclosure = .{ .duration = 0.1, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

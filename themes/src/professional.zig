const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const professional: zui.design.Design = .{
    .name = "zui_themes.professional",
    .seeds = .{
        .accent = .{ .lightness = 0.4698, .chroma = 0.0885, .hue = 258.66 },
        .neutral = .{ .lightness = 0.9729, .chroma = 0.0029, .hue = 264.54 },
    },
    .type = .{ .ratio = 1.15, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .sharp, .popup = .smooth, .chip = .sharp, .image = .sharp, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 12, .xxl = 16 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 6, .m = 10, .l = 14, .xl = 20, .xxl = 28 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.1, .easing = .ease_out },
        .press = .{ .duration = 0.08, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 30 },
        .check = .{ .duration = 0.12, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.12, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.08, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.18, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.12, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 24 },
        .toast_exit = .{ .duration = 0.12, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 24 },
        .reorder = .{ .angular_frequency = 32 },
        .disclosure = .{ .duration = 0.16, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .application };

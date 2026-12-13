const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const for_children: zui.design.Design = .{
    .name = "zui_themes.for_children",
    .seeds = .{
        .accent = .{ .lightness = 0.5786, .chroma = 0.2468, .hue = 288.24 },
        .neutral = .{ .lightness = 0.98, .chroma = 0.0235, .hue = 88.23 },
    },
    .type = .{ .ratio = 1.25, .body_size = 18, .x_height = 7.2 },
    .factors = .{ .face = .comic_neue, .corner_shape = .continuous, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    // The comfortable column stops short of the default's roomy: a slider beside its label in a narrow card keeps a pointer's width at 18.
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 8, .m = 12, .l = 16, .xl = 24, .xxl = 32 }),
        .init(.{ .none = 0, .hair = 2, .xs = 6, .s = 10, .m = 14, .l = 20, .xl = 28, .xxl = 40 }),
        .init(.{ .none = 0, .hair = 2, .xs = 8, .s = 12, .m = 20, .l = 32, .xl = 40, .xxl = 56 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.18, .easing = .ease_out },
        .press = .{ .duration = 0.12, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 18 },
        .check = .{ .duration = 0.24, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.24, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.16, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.3, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.2, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 16 },
        .toast_exit = .{ .duration = 0.2, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 16 },
        .reorder = .{ .angular_frequency = 20 },
        .disclosure = .{ .duration = 0.3, .easing = .ease_in_out },
        .press_scale = 0.94,
    },
};

pub const profile: Profile = .{ .kind = .application };

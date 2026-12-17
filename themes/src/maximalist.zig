const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const maximalist: zui.design.Design = .{
    .name = "zui_themes.maximalist",
    .seeds = .{
        .accent = .{ .lightness = 0.4958, .chroma = 0.2834, .hue = 288.37 },
        .neutral = .{ .lightness = 0.9604, .chroma = 0.0191, .hue = 320.56 },
    },
    .type = .{ .ratio = 1.5, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .bubble, .motion_target = .slower },
    .shapes = .init(.{ .control = .bubble, .container = .sharp, .popup = .soft, .chip = .smooth, .image = .soft, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 8, .m = 12, .l = 16, .xl = 24, .xxl = 32 }),
        .init(.{ .none = 0, .hair = 1, .xs = 5, .s = 9, .m = 14, .l = 20, .xl = 28, .xxl = 40 }),
        .init(.{ .none = 0, .hair = 2, .xs = 6, .s = 12, .m = 18, .l = 28, .xl = 36, .xxl = 56 }),
    ),
    .categories = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.25, .hue = 262 },
        .violet = .{ .lightness = 0.55, .chroma = 0.25, .hue = 312 },
        .rose = .{ .lightness = 0.55, .chroma = 0.25, .hue = 0 },
        .coral = .{ .lightness = 0.55, .chroma = 0.25, .hue = 45 },
        .amber = .{ .lightness = 0.55, .chroma = 0.25, .hue = 95 },
        .green = .{ .lightness = 0.55, .chroma = 0.25, .hue = 145 },
        .teal = .{ .lightness = 0.55, .chroma = 0.25, .hue = 205 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.12, .hue = 335 },
    }),
    .motion = .{
        .state = .{ .pace = .quick, .easing = .ease_in_out },
        .check = .{ .pace = .quick, .easing = .ease_in_out },
        .press_scale = 0.95,
    },
};

pub const profile: Profile = .{ .kind = .website };

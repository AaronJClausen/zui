const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const fun: zui.design.Design = .{
    .name = "zui_themes.fun",
    .seeds = .{
        .accent = .{ .lightness = 0.7236, .chroma = 0.1868, .hue = 48.90 },
        .neutral = .{ .lightness = 0.9766, .chroma = 0.0113, .hue = 252.09 },
    },
    .type = .{ .ratio = 1.333, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .round, .corner_radius = .soft, .motion_target = .slower, .motion_style = .bouncy },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .motion = .{ .press_scale = 0.9 },
};

pub const profile: Profile = .{ .kind = .website };

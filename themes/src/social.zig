const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const social: zui.design.Design = .{
    .name = "zui_themes.social",
    .seeds = .{
        .accent = .{ .lightness = 0.6402, .chroma = 0.2401, .hue = 4.48 },
        .neutral = .{ .lightness = 0.977, .chroma = 0.004, .hue = 286.33 },
    },
    .type = .{ .ratio = 1.2, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .bubble },
    .shapes = .init(.{ .control = .bubble, .container = .soft, .popup = .soft, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{ .press_scale = 0.96 },
};

pub const profile: Profile = .{ .kind = .application };

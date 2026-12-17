const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const futuristic: zui.design.Design = .{
    .name = "zui_themes.futuristic",
    .seeds = .{
        .accent = .{ .lightness = 0.6904, .chroma = 0.1461, .hue = 234.82 },
        .neutral = .{ .lightness = 0.9541, .chroma = 0.0127, .hue = 244.26 },
    },
    .type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth, .motion_target = .faster },
    .shapes = .init(.{ .control = .smooth, .container = .smooth, .popup = .smooth, .chip = .smooth, .image = .smooth, .indicator = .bubble }),
    .motion = .{ .press_scale = 0.98 },
};

pub const profile: Profile = .{ .kind = .game };

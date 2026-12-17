const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const niche: zui.design.Design = .{
    .name = "zui_themes.niche",
    .seeds = .{
        .accent = .{ .lightness = 0.7833, .chroma = 0.1984, .hue = 125.61 },
        .neutral = .{ .lightness = 0.9533, .chroma = 0.0068, .hue = 325.63 },
        // Neither a traffic light's red, amber and green, nor the accent's yellow-green
        .danger_hue = 350,
        .warning_hue = 55,
        .success_hue = 185,
    },
    .type = .{ .ratio = 1.5, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .square, .motion_target = .faster },
    .shapes = .init(.{ .control = .square, .container = .square, .popup = .square, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{ .press_scale = 1 },
};

pub const profile: Profile = .{ .kind = .website };

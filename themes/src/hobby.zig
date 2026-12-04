const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a hobbyist's software, such as a gardening journal, a
/// woodworking planner or a model railway's controller: walnut and linen,
/// earth-toned categories, and unhurried motion.
///
/// - **Accent:** #8A5A2B, a walnut brown in OKLCH at a chroma of 0.089.
/// - **Neutral:** #F3EFE6, a linen of chroma 0.013 on a hue 24 degrees
///   from the accent's, so every surface, outline and text is a warm grey.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Categories:** earth tones, none above a chroma of 0.1: slate,
///   heather, brick, terracotta, ochre, moss, verdigris and a warm grey.
/// - **Type:** body text at 15 on a ratio of 1.2. The x-height is
///   Atkinson Hyperlegible's at 15, 6.
/// - **Shapes:** `smooth` on every role but the indicators, which are
///   pills, with round corners like a hand-planed edge.
/// - **Density:** the default's.
/// - **Motion:** unhurried: 160 ms for a hover, 200 to 280 ms for a
///   popover or a dialog, and a control pressed to 97%.
///
/// ```zig
/// var app_design = zui_themes.hobby;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const hobby: zui.design.Design = .{
    .name = "zui_themes.hobby",
    .seeds = .{
        .accent = .{ .lightness = 0.5107, .chroma = 0.0888, .hue = 62.82 },
        .neutral = .{ .lightness = 0.9528, .chroma = 0.0127, .hue = 86.83 },
    },
    .type = .{ .ratio = 1.2, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .smooth, .popup = .smooth, .chip = .smooth, .image = .smooth, .indicator = .bubble }),
    .categories = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.07, .hue = 240 },
        .violet = .{ .lightness = 0.55, .chroma = 0.07, .hue = 315 },
        .rose = .{ .lightness = 0.55, .chroma = 0.09, .hue = 15 },
        .coral = .{ .lightness = 0.55, .chroma = 0.1, .hue = 40 },
        .amber = .{ .lightness = 0.55, .chroma = 0.1, .hue = 80 },
        .green = .{ .lightness = 0.55, .chroma = 0.09, .hue = 130 },
        .teal = .{ .lightness = 0.55, .chroma = 0.06, .hue = 190 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.015, .hue = 70 },
    }),
    .motion = .{
        .state = .{ .duration = 0.16, .easing = .ease_out },
        .press = .{ .duration = 0.12, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 22 },
        .check = .{ .duration = 0.2, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.2, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.14, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.28, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.18, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 18 },
        .toast_exit = .{ .duration = 0.18, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 18 },
        .reorder = .{ .angular_frequency = 24 },
        .disclosure = .{ .duration = 0.26, .easing = .ease_in_out },
        .press_scale = 0.97,
    },
};

/// Hobbyists' software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software that wants nothing to stand out, such as an
/// internal admin panel, a utility's settings or a form that must simply
/// be filled in: grey on grey, a flat type scale, the default's shapes and
/// spacing, and no animation.
///
/// - **Accent:** #5F6B7A, a slate grey in OKLCH at a chroma of 0.028, so
///   the accent marks the one action without being a color.
/// - **Neutral:** #F4F4F5, a grey of chroma 0.001.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 14 on a ratio of 1.125, so a heading is hardly
///   larger than the text it heads. The x-height is Atkinson
///   Hyperlegible's at 14, 0.4 of its size.
/// - **Shapes:** the default's.
/// - **Density:** the default's.
/// - **Motion:** none: every tween lands at once and every spring is stiff,
///   and no control scales when pressed.
///
/// ```zig
/// var app_design = zui_themes.boring;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const boring: zui.design.Design = .{
    .name = "zui_themes.boring",
    .seeds = .{
        .accent = .{ .lightness = 0.5231, .chroma = 0.0279, .hue = 254.08 },
        .neutral = .{ .lightness = 0.9674, .chroma = 0.0013, .hue = 286.38 },
    },
    .type = .{ .ratio = 1.125, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0, .easing = .linear },
        .press = .{ .duration = 0, .easing = .linear },
        .toggle = .{ .angular_frequency = 80 },
        .check = .{ .duration = 0, .easing = .linear },
        .popover_enter = .{ .duration = 0, .easing = .linear },
        .popover_exit = .{ .duration = 0, .easing = .linear },
        .dialog_enter = .{ .duration = 0, .easing = .linear },
        .dialog_exit = .{ .duration = 0, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 80 },
        .toast_exit = .{ .duration = 0, .easing = .linear },
        .drawer = .{ .angular_frequency = 80 },
        .reorder = .{ .angular_frequency = 80 },
        .disclosure = .{ .duration = 0, .easing = .linear },
        .press_scale = 1,
    },
};

/// Plain software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

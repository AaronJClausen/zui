const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software that wants to be bright, such as a creative
/// tool, a music player or a party planner: high chroma, and accents
/// spread across the roles.
///
/// - **Accent:** #C026D3, a magenta in OKLCH at a chroma of 0.26, the
///   most the accent's rules hold in sRGB.
/// - **Neutral:** #F0FFF7, a mint whose chroma of 0.019 tints every
///   surface, outline and text the neutral ramp gives, on a hue 160
///   degrees from the accent's, so the page and the accent are two colors.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Categories:** the default's hues moved to stand 40 degrees or more
///   apart, the seven hued ones at a chroma of 0.24, so a chart's series,
///   an avatar and a tag each take a color of their own. `graphite`
///   stays a grey, tinted violet.
/// - **Type:** body text at 16 on a ratio of 1.25, so headings are large
///   and loud. The x-height is Atkinson Hyperlegible's at 16, 0.4 of its
///   size.
/// - **Shapes:** `smooth` controls, `soft` cards, menus and images, pill
///   chips and indicators, with continuous corners.
/// - **Density:** the default's.
/// - **Motion:** lively: 140 ms for a hover, 200 to 260 ms for a popover or
///   a dialog, looser springs, and a control pressed to 96%.
///
/// ```zig
/// var app_design = zui_themes.colourful;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const colourful: zui.design.Design = .{
    .name = "zui_themes.colourful",
    .seeds = .{
        .accent = .{ .lightness = 0.5915, .chroma = 0.2569, .hue = 322.9 },
        .neutral = .{ .lightness = 0.9867, .chroma = 0.0189, .hue = 162.95 },
    },
    .type = .{ .ratio = 1.25, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.14, .easing = .ease_out },
        .press = .{ .duration = 0.1, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 24 },
        .check = .{ .duration = 0.2, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.2, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.12, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.26, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.16, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 18 },
        .toast_exit = .{ .duration = 0.18, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 18 },
        .reorder = .{ .angular_frequency = 24 },
        .disclosure = .{ .duration = 0.24, .easing = .ease_in_out },
        .press_scale = 0.96,
    },
    .categories = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.24, .hue = 255 },
        .violet = .{ .lightness = 0.55, .chroma = 0.24, .hue = 300 },
        .rose = .{ .lightness = 0.55, .chroma = 0.24, .hue = 350 },
        .coral = .{ .lightness = 0.55, .chroma = 0.24, .hue = 35 },
        .amber = .{ .lightness = 0.55, .chroma = 0.24, .hue = 80 },
        .green = .{ .lightness = 0.55, .chroma = 0.24, .hue = 140 },
        .teal = .{ .lightness = 0.55, .chroma = 0.24, .hue = 195 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.03, .hue = 300 },
    }),
};

/// Bright software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

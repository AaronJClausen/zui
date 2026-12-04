const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a corner of the web with conventions of its own, such as
/// a synthesizer forum, a zine or a collectors' wiki: chartreuse on a dusty
/// mauve, a status palette that is not a traffic light, small text under
/// steep headings, square boxes beside round tags and round pictures.
///
/// - **Accent:** #9ACD00, a chartreuse in OKLCH at a chroma of 0.2.
/// - **Neutral:** #F2EEF2, a dusty mauve of chroma 0.007.
/// - **Status hues:** all three moved from the resolver's: danger to 350, a
///   crimson, warning to 55, an orange, and success to 185, a teal, so
///   none is the red, amber and green of a traffic light, and none is the
///   accent's yellow-green.
/// - **Type:** body text at 14 on a ratio of 1.5, so small text sits under
///   large headings. The x-height is Atkinson Hyperlegible's at 14, 0.4 of
///   its size.
/// - **Shapes:** `square` controls, cards and menus, and pill chips,
///   indicators and images, as a forum's avatar and tag are.
/// - **Density:** the default's.
/// - **Motion:** plain and quick: 80 ms for a hover, 100 to 140 ms for a
///   popover or a dialog. No control scales when pressed.
///
/// ```zig
/// var app_design = zui_themes.niche;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const niche: zui.design.Design = .{
    .name = "zui_themes.niche",
    .seeds = .{
        .accent = .{ .lightness = 0.7833, .chroma = 0.1984, .hue = 125.61 },
        .neutral = .{ .lightness = 0.9533, .chroma = 0.0068, .hue = 325.63 },
        .danger_hue = 350,
        .warning_hue = 55,
        .success_hue = 185,
    },
    .type = .{ .ratio = 1.5, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .square },
    .shapes = .init(.{ .control = .square, .container = .square, .popup = .square, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.08, .easing = .ease_out },
        .press = .{ .duration = 0.06, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 32 },
        .check = .{ .duration = 0.1, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.1, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.08, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.14, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.1, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 26 },
        .toast_exit = .{ .duration = 0.1, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 26 },
        .reorder = .{ .angular_frequency = 32 },
        .disclosure = .{ .duration = 0.12, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

/// A subculture's pages, in the application's own face.
pub const profile: Profile = .{ .kind = .website };

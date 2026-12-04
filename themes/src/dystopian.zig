const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a game set under an oppressive regime, such as a
/// bureaucrat's simulator or a survival game in the ruins of a city:
/// sulfur on concrete, typewriter monospace under loud headings, square
/// boxes, and motion that is slow and heavy.
///
/// - **Accent:** #A39A3B, a sulfur yellow in OKLCH at a chroma of 0.116,
///   the color of a hazard sign worn by weather.
/// - **Neutral:** #E6E6E1, a concrete of chroma 0.007 on a hue within 3
///   degrees of the accent's.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** the application's monospace font for every role
///   (`factors.face`), body text at 14 on a ratio of 1.333, so a heading
///   is a loudspeaker over the filing. The x-height is Liberation Mono's
///   at 14, 0.4 of its size, near enough.
/// - **Shapes:** `square` cards, menus and images, `sharp` controls and
///   chips, and pill indicators.
/// - **Density:** the default's.
/// - **Motion:** heavy: tweens of 200 to 500 ms that start slowly and end
///   at full speed, springs that take most of a second to land, and no
///   control scales when pressed.
///
/// ```zig
/// var app_design = zui_themes.dystopian;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.liberation_mono),
///     .strong = @intFromEnum(FontId.liberation_mono),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const dystopian: zui.design.Design = .{
    .name = "zui_themes.dystopian",
    .seeds = .{
        .accent = .{ .lightness = 0.6754, .chroma = 0.1160, .hue = 103.90 },
        .neutral = .{ .lightness = 0.9235, .chroma = 0.0067, .hue = 106.53 },
    },
    .type = .{ .ratio = 1.333, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .face = .monospace, .corner_shape = .round, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.3, .easing = .ease_in },
        .press = .{ .duration = 0.2, .easing = .ease_in },
        .toggle = .{ .angular_frequency = 8 },
        .check = .{ .duration = 0.35, .easing = .ease_in },
        .popover_enter = .{ .duration = 0.4, .easing = .ease_in },
        .popover_exit = .{ .duration = 0.3, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.5, .easing = .ease_in },
        .dialog_exit = .{ .duration = 0.4, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 7 },
        .toast_exit = .{ .duration = 0.4, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 7 },
        .reorder = .{ .angular_frequency = 9 },
        .disclosure = .{ .duration = 0.5, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

/// A regime's paperwork, in the application's monospace face throughout.
pub const profile: Profile = .{ .kind = .game };

const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software that wants to be a pleasure to poke, such as a
/// quiz, a toy-like tool or a landing page that wants to smile: a sunny
/// orange on a pale sky, large headings, and controls that squash when
/// pressed.
///
/// - **Accent:** #FF7A1A, an orange in OKLCH at a chroma of 0.19.
/// - **Neutral:** #F2F8FF, a pale sky of chroma 0.011, on a hue 203
///   degrees from the accent's, so the page and the accent are the two
///   halves of a warm and a cool.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 16 on a ratio of 1.333, so headings are big
///   and cheerful. The x-height is Atkinson Hyperlegible's at 16, 0.4 of
///   its size.
/// - **Shapes:** `soft` controls, cards, menus and images with round
///   corners, pill chips and indicators.
/// - **Density:** the default's.
/// - **Motion:** bouncy: loose springs, 240 to 320 ms for a popover or a
///   dialog, and a control pressed to 90%, the most any design squashes.
///
/// ```zig
/// var app_design = zui_themes.fun;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const fun: zui.design.Design = .{
    .name = "zui_themes.fun",
    .seeds = .{
        .accent = .{ .lightness = 0.7236, .chroma = 0.1868, .hue = 48.90 },
        .neutral = .{ .lightness = 0.9766, .chroma = 0.0113, .hue = 252.09 },
    },
    .type = .{ .ratio = 1.333, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .round, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.12, .easing = .ease_out },
        .press = .{ .duration = 0.1, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 16 },
        .check = .{ .duration = 0.24, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.26, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.14, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.32, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.18, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 14 },
        .toast_exit = .{ .duration = 0.2, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 14 },
        .reorder = .{ .angular_frequency = 18 },
        .disclosure = .{ .duration = 0.28, .easing = .ease_in_out },
        .press_scale = 0.9,
    },
};

/// Playful pages, in the application's own face.
pub const profile: Profile = .{ .kind = .website };

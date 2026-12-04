const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a site that believes more is more, such as a festival's,
/// a portfolio's or a fashion label's: the most saturated accent a screen
/// holds, surfaces tinted rose, categories that are all colors, headings
/// that tower over the text, and shapes that do not agree.
///
/// - **Accent:** #6A00F4, an ultraviolet in OKLCH at a chroma of 0.28.
/// - **Neutral:** #F8EEFA, a rose-lilac of chroma 0.019, which tints every
///   surface, outline and text the neutral ramp gives.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Categories:** all eight vivid, the seven hued at a chroma of 0.25
///   and `graphite` a tinted rose at 0.12, 45 degrees or more apart.
/// - **Type:** body text at 16 on a ratio of 1.5, a perfect fifth, so a
///   display is over five times the body. The x-height is Atkinson
///   Hyperlegible's at 16, 0.4 of its size.
/// - **Shapes:** pill controls on sharp cards, `soft` menus, `smooth` chips
///   and `soft` images, with continuous corners; the indicators are pills.
/// - **Density:** roomy: no tier at any density is narrower than the
///   default's, and its compact column is the default's comfortable.
/// - **Motion:** theatrical: 200 ms for a hover, 300 to 450 ms for a
///   popover or a dialog, slow springs, and a control pressed to 95%.
///
/// ```zig
/// var app_design = zui_themes.maximalist;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const maximalist: zui.design.Design = .{
    .name = "zui_themes.maximalist",
    .seeds = .{
        .accent = .{ .lightness = 0.4958, .chroma = 0.2834, .hue = 288.37 },
        .neutral = .{ .lightness = 0.9604, .chroma = 0.0191, .hue = 320.56 },
    },
    .type = .{ .ratio = 1.5, .body_size = 16, .x_height = 6.4 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .bubble },
    .shapes = .init(.{ .control = .bubble, .container = .sharp, .popup = .soft, .chip = .smooth, .image = .soft, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 8, .m = 12, .l = 16, .xl = 24, .xxl = 32 }),
        .init(.{ .none = 0, .hair = 1, .xs = 5, .s = 9, .m = 14, .l = 20, .xl = 28, .xxl = 40 }),
        .init(.{ .none = 0, .hair = 2, .xs = 6, .s = 12, .m = 18, .l = 28, .xl = 36, .xxl = 56 }),
    ),
    .categories = .init(.{
        .blue = .{ .lightness = 0.55, .chroma = 0.25, .hue = 262 },
        .violet = .{ .lightness = 0.55, .chroma = 0.25, .hue = 312 },
        .rose = .{ .lightness = 0.55, .chroma = 0.25, .hue = 0 },
        .coral = .{ .lightness = 0.55, .chroma = 0.25, .hue = 45 },
        .amber = .{ .lightness = 0.55, .chroma = 0.25, .hue = 95 },
        .green = .{ .lightness = 0.55, .chroma = 0.25, .hue = 145 },
        .teal = .{ .lightness = 0.55, .chroma = 0.25, .hue = 205 },
        .graphite = .{ .lightness = 0.55, .chroma = 0.12, .hue = 335 },
    }),
    .motion = .{
        .state = .{ .duration = 0.2, .easing = .ease_in_out },
        .press = .{ .duration = 0.14, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 14 },
        .check = .{ .duration = 0.3, .easing = .ease_in_out },
        .popover_enter = .{ .duration = 0.3, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.2, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.45, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.3, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 12 },
        .toast_exit = .{ .duration = 0.3, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 12 },
        .reorder = .{ .angular_frequency = 16 },
        .disclosure = .{ .duration = 0.4, .easing = .ease_in_out },
        .press_scale = 0.95,
    },
};

/// Exuberant pages, in the application's own face.
pub const profile: Profile = .{ .kind = .website };

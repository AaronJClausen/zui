const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for professional software, such as an office suite, a CRM or
/// an accounting package, where a working day is spent in dense forms and
/// tables: compact, neutral, with one restrained accent.
///
/// - **Accent:** #3B5B8C, a slate blue in OKLCH, its chroma of 0.09 about
///   half the default's, so the accent marks the one action and the
///   selection without drawing the eye away from the data.
/// - **Neutral:** #F5F6F8, a grey all but without chroma, cool by a hue of
///   265 beside the accent's.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 14 on a ratio of 1.15, so headings stay close
///   to the text they head and a form keeps its rhythm. The x-height is
///   Atkinson Hyperlegible's at 14, 0.4 of its size.
/// - **Shapes:** `sharp` corners on controls, cards, chips and images, 4
///   or 2 at compact, `smooth` on menus and dialogs so they read as lifted,
///   and indicators as pills.
/// - **Density:** its comfortable column is the default's compact, its
///   compact tighter again on a grid of 2, and its roomy between the
///   default's compact and comfortable: no tier at any density is wider
///   than the default's.
/// - **Motion:** short, plain tweens, 100 ms for a hover and 120 to 180 ms
///   for a popover or a dialog. No control scales when pressed.
///
/// ```zig
/// var app_design = zui_themes.professional;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const professional: zui.design.Design = .{
    .name = "zui_themes.professional",
    .seeds = .{
        .accent = .{ .lightness = 0.4698, .chroma = 0.0885, .hue = 258.66 },
        .neutral = .{ .lightness = 0.9729, .chroma = 0.0029, .hue = 264.54 },
    },
    .type = .{ .ratio = 1.15, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .corner_shape = .round, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .sharp, .popup = .smooth, .chip = .sharp, .image = .sharp, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 12, .xxl = 16 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 6, .m = 10, .l = 14, .xl = 20, .xxl = 28 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.1, .easing = .ease_out },
        .press = .{ .duration = 0.08, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 30 },
        .check = .{ .duration = 0.12, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.12, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.08, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.18, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.12, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 24 },
        .toast_exit = .{ .duration = 0.12, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 24 },
        .reorder = .{ .angular_frequency = 32 },
        .disclosure = .{ .duration = 0.16, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

/// Professional software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

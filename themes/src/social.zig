const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for social software, such as a chat, a feed or a community's
/// forum, where people are shown by their faces and tagged by their
/// interests: round avatars and chips, and a bright accent.
///
/// - **Accent:** #F7267A, a hot pink in OKLCH at a chroma of 0.24, bright
///   for a like, a follow and an unread count.
/// - **Neutral:** #F7F7FA, a cool grey of chroma 0.004, so the people's
///   own pictures carry the color.
/// - **Status hues:** the resolver's, red, amber and green; danger is 22
///   degrees from the accent but far darker in every scheme.
/// - **Type:** body text at 15 on a ratio of 1.2. The x-height is
///   Atkinson Hyperlegible's at 15, 6.
/// - **Shapes:** pills (`bubble`) for buttons, chips and indicators, and
///   images as circles where they are square, as an avatar is; `soft`
///   cards, menus and dialogs, with continuous corners.
/// - **Density:** the default's.
/// - **Motion:** the default's timing with livelier springs, and a control
///   pressed to 96%.
///
/// ```zig
/// var app_design = zui_themes.social;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const social: zui.design.Design = .{
    .name = "zui_themes.social",
    .seeds = .{
        .accent = .{ .lightness = 0.6402, .chroma = 0.2401, .hue = 4.48 },
        .neutral = .{ .lightness = 0.977, .chroma = 0.004, .hue = 286.33 },
    },
    .type = .{ .ratio = 1.2, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .bubble },
    .shapes = .init(.{ .control = .bubble, .container = .soft, .popup = .soft, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.12, .easing = .ease_out },
        .press = .{ .duration = 0.08, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 26 },
        .check = .{ .duration = 0.18, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.18, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.24, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.14, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 20 },
        .toast_exit = .{ .duration = 0.16, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 20 },
        .reorder = .{ .angular_frequency = 28 },
        .disclosure = .{ .duration = 0.2, .easing = .ease_in_out },
        .press_scale = 0.96,
    },
};

/// Social software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

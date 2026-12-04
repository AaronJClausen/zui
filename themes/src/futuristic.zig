const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a game set in a bright future, such as a space trader's
/// or a starship's console: electric cyan on a cold white, one cool hue
/// on every surface, smooth squircle corners, and fast, crisp motion.
///
/// - **Accent:** #00A8E8, an electric cyan in OKLCH at a chroma of 0.15.
/// - **Neutral:** #E9F1F8, a cold white of chroma 0.013 on a hue within 11
///   degrees of the accent's, so every surface, outline and text the
///   neutral ramp gives is one cool family.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 15 on a ratio of 1.25, the application's face.
///   The x-height is Atkinson Hyperlegible's at 15, 6.
/// - **Shapes:** `smooth` on every role but the indicators, which are
///   pills, with continuous corners: the squircle of a screen's bezel.
/// - **Density:** the default's.
/// - **Motion:** crisp: 100 ms for a hover, 160 to 200 ms for a popover or
///   a dialog, stiff springs, and a control pressed to 98%.
///
/// ```zig
/// var app_design = zui_themes.futuristic;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const futuristic: zui.design.Design = .{
    .name = "zui_themes.futuristic",
    .seeds = .{
        .accent = .{ .lightness = 0.6904, .chroma = 0.1461, .hue = 234.82 },
        .neutral = .{ .lightness = 0.9541, .chroma = 0.0127, .hue = 244.26 },
    },
    .type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .smooth, .popup = .smooth, .chip = .smooth, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.1, .easing = .ease_out },
        .press = .{ .duration = 0.06, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 40 },
        .check = .{ .duration = 0.14, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.16, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.2, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.12, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 34 },
        .toast_exit = .{ .duration = 0.12, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 34 },
        .reorder = .{ .angular_frequency = 38 },
        .disclosure = .{ .duration = 0.16, .easing = .ease_in_out },
        .press_scale = 0.98,
    },
};

/// A bright future, in the application's own face.
pub const profile: Profile = .{ .kind = .game };

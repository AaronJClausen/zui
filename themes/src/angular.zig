const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software that wants to look cut rather than molded, such
/// as a tactical tool, a sports site or an engineering dashboard: every
/// corner a 45 degree cut, a hot orange accent on neutral grey, and a steep
/// type scale.
///
/// - **Accent:** #E4572E, a vermilion in OKLCH at a chroma of 0.18, hot
///   against the neutral's grey.
/// - **Neutral:** #F2F2F2, a grey with no chroma, so the accent is the one
///   color on the page.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 15 on a ratio of 1.333, a perfect fourth, so
///   each heading is a step apart from the one below. The x-height is
///   Atkinson Hyperlegible's at 15, 0.4 of its size.
/// - **Shapes:** every corner is chamfered and none is square: `smooth`
///   controls and images, `soft` cards and menus. Chips and indicators are
///   `bubble`, which a chamfer draws as a hexagon or a diamond, so a radio
///   is a diamond where a checkbox is a cut square.
/// - **Density:** the default's.
/// - **Motion:** mechanical: linear tweens of 90 to 160 ms, stiff springs,
///   and a control pressed to 98%.
///
/// ```zig
/// var app_design = zui_themes.angular;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const angular: zui.design.Design = .{
    .name = "zui_themes.angular",
    .seeds = .{
        .accent = .{ .lightness = 0.6372, .chroma = 0.1838, .hue = 36.48 },
        .neutral = .{ .lightness = 0.9612, .chroma = 0, .hue = 0 },
    },
    .type = .{ .ratio = 1.333, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .chamfer, .corner_radius = .smooth },
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.09, .easing = .linear },
        .press = .{ .duration = 0.09, .easing = .linear },
        .toggle = .{ .angular_frequency = 34 },
        .check = .{ .duration = 0.1, .easing = .linear },
        .popover_enter = .{ .duration = 0.12, .easing = .linear },
        .popover_exit = .{ .duration = 0.09, .easing = .linear },
        .dialog_enter = .{ .duration = 0.16, .easing = .linear },
        .dialog_exit = .{ .duration = 0.12, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 30 },
        .toast_exit = .{ .duration = 0.12, .easing = .linear },
        .drawer = .{ .angular_frequency = 30 },
        .reorder = .{ .angular_frequency = 34 },
        .disclosure = .{ .duration = 0.14, .easing = .linear },
        .press_scale = 0.98,
    },
};

/// Cut-cornered software, in the application's own face.
pub const profile: Profile = .{ .kind = .application };

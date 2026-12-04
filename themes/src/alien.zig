const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for a game on a world that is not ours, such as a first
/// contact story or an explorer's survey: acid green on a violet-tinged
/// neutral, status colors from outside the traffic light, organic corners,
/// and motion that sways rather than snaps.
///
/// - **Accent:** #7DDF3A, an acid green in OKLCH at a chroma of 0.22.
/// - **Neutral:** #EDE6F5, a violet of chroma 0.021 on a hue 171 degrees
///   from the accent's, so the page and the accent are near complements.
/// - **Status hues:** all three moved from the resolver's: danger to 350,
///   a magenta, warning to 45, an orange-gold, and success to 190, a
///   teal.
/// - **Type:** body text at 15 on a ratio of 1.25. The x-height is
///   Atkinson Hyperlegible's at 15, 6.
/// - **Shapes:** `soft` controls, cards and menus, and pill chips, images
///   and indicators, with continuous corners, so nothing has an edge.
/// - **Density:** the default's.
/// - **Motion:** swaying: 240 to 440 ms for a popover or a dialog, eased
///   at both ends, slow springs, and a control that swells to 103% when
///   pressed where every other design shrinks it.
///
/// ```zig
/// var app_design = zui_themes.alien;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const alien: zui.design.Design = .{
    .name = "zui_themes.alien",
    .seeds = .{
        .accent = .{ .lightness = 0.8128, .chroma = 0.2153, .hue = 135.63 },
        .neutral = .{ .lightness = 0.9348, .chroma = 0.0214, .hue = 306.83 },
        .danger_hue = 350,
        .warning_hue = 45,
        .success_hue = 190,
    },
    .type = .{ .ratio = 1.25, .body_size = 15, .x_height = 6 },
    .factors = .{ .corner_shape = .continuous, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .bubble, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.3, .easing = .ease_in_out },
        .press = .{ .duration = 0.2, .easing = .ease_in_out },
        .toggle = .{ .angular_frequency = 10 },
        .check = .{ .duration = 0.36, .easing = .ease_in_out },
        .popover_enter = .{ .duration = 0.36, .easing = .ease_in_out },
        .popover_exit = .{ .duration = 0.24, .easing = .ease_in_out },
        .dialog_enter = .{ .duration = 0.44, .easing = .ease_in_out },
        .dialog_exit = .{ .duration = 0.3, .easing = .ease_in_out },
        .toast_enter = .{ .angular_frequency = 9 },
        .toast_exit = .{ .duration = 0.3, .easing = .ease_in_out },
        .drawer = .{ .angular_frequency = 9 },
        .reorder = .{ .angular_frequency = 11 },
        .disclosure = .{ .duration = 0.44, .easing = .ease_in_out },
        .press_scale = 1.03,
    },
};

/// A world that is not ours, in the application's own face.
pub const profile: Profile = .{ .kind = .game };

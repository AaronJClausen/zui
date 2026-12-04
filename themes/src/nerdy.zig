const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software made by and for people who live in a terminal,
/// such as a shell's companion, a package manager or a retro game's
/// launcher: monospace throughout, in a phosphor terminal's tones.
///
/// - **Accent:** #00C853, a phosphor green in OKLCH at a chroma of 0.21.
/// - **Neutral:** #0B140D, a terminal's black with a green cast, of chroma
///   0.02 on the accent's hue, so in dark the page, its text and its
///   outlines all glow the one green.
/// - **Status hues:** red and amber the resolver's; success moved from
///   green to a terminal's cyan, 195, so a passed check is not taken for
///   the accent.
/// - **Type:** the application's monospace font for every role
///   (`factors.face`), at 14 on a ratio of 1.2. The x-height is Liberation
///   Mono's at 14, 0.4 of its size, near enough.
/// - **Shapes:** `sharp` controls, chips and indicators and `square`
///   cards, menus and images, the corners chamfered like a block of
///   character cells.
/// - **Density:** the default's.
/// - **Motion:** a terminal redraws at once: every tween 40 to 60 ms,
///   linear, the springs stiff. No control scales when pressed.
///
/// ```zig
/// var app_design = zui_themes.nerdy;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.liberation_mono),
///     .strong = @intFromEnum(FontId.liberation_mono),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const nerdy: zui.design.Design = .{
    .name = "zui_themes.nerdy",
    .seeds = .{
        .accent = .{ .lightness = 0.7266, .chroma = 0.2085, .hue = 148.34 },
        .neutral = .{ .lightness = 0.1795, .chroma = 0.0197, .hue = 150.92 },
        .success_hue = 195,
    },
    .type = .{ .ratio = 1.2, .body_size = 14, .x_height = 5.6 },
    .factors = .{ .face = .monospace, .corner_shape = .chamfer, .corner_radius = .sharp },
    .shapes = .init(.{ .control = .sharp, .container = .square, .popup = .square, .chip = .sharp, .image = .square, .indicator = .sharp }),
    .motion = .{
        .state = .{ .duration = 0.04, .easing = .linear },
        .press = .{ .duration = 0.04, .easing = .linear },
        .toggle = .{ .angular_frequency = 40 },
        .check = .{ .duration = 0.05, .easing = .linear },
        .popover_enter = .{ .duration = 0.05, .easing = .linear },
        .popover_exit = .{ .duration = 0.04, .easing = .linear },
        .dialog_enter = .{ .duration = 0.06, .easing = .linear },
        .dialog_exit = .{ .duration = 0.05, .easing = .linear },
        .toast_enter = .{ .angular_frequency = 40 },
        .toast_exit = .{ .duration = 0.05, .easing = .linear },
        .drawer = .{ .angular_frequency = 40 },
        .reorder = .{ .angular_frequency = 40 },
        .disclosure = .{ .duration = 0.06, .easing = .linear },
        .press_scale = 1,
    },
};

/// Terminal software, in the application's monospace face throughout.
pub const profile: Profile = .{ .kind = .application };

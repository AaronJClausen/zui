const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for tools, such as an editor, a debugger, a profiler or a
/// dashboard of logs, where the screen holds as much as it can and data is
/// read in columns: compact, with square corners, and data in monospace.
///
/// - **Accent:** #0E7C86, a dark teal in OKLCH at a chroma of 0.09, which
///   stands apart from the red, amber and green a tool's statuses take.
/// - **Neutral:** #F2F4F5, a grey without a cast, of hue 229.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** body text at 13 on a ratio of 1.125, so labels, data and
///   headings sit within a few units of one another and more rows fit.
///   `code` and `numeric`, which a tool's data is declared in, are set in
///   the monospace font at the body's size, so digits line up in columns.
///   The x-height is Atkinson Hyperlegible's at 13, 0.4 of its size.
/// - **Shapes:** `square` corners on every role but the indicator, whose
///   pill is what tells a radio and a switch from a checkbox.
/// - **Density:** a grid of 2: its roomy column is the default's compact,
///   and its comfortable and compact are tighter again.
/// - **Motion:** as short as a change can be and still be seen: 60 ms for
///   a hover, 80 to 120 ms for a popover or a dialog. No control scales
///   when pressed.
///
/// ```zig
/// var app_design = zui_themes.tooling;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.atkinson_regular),
///     .strong = @intFromEnum(FontId.atkinson_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const tooling: zui.design.Design = .{
    .name = "zui_themes.tooling",
    .seeds = .{
        .accent = .{ .lightness = 0.5362, .chroma = 0.0888, .hue = 205.03 },
        .neutral = .{ .lightness = 0.9659, .chroma = 0.0025, .hue = 228.78 },
    },
    .type = .{ .ratio = 1.125, .body_size = 13, .x_height = 5.2 },
    .factors = .{ .corner_shape = .round, .corner_radius = .square },
    .shapes = .init(.{ .control = .square, .container = .square, .popup = .square, .chip = .square, .image = .square, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 2, .m = 4, .l = 6, .xl = 8, .xxl = 12 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 12, .xxl = 16 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.06, .easing = .ease_out },
        .press = .{ .duration = 0.05, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 36 },
        .check = .{ .duration = 0.08, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.08, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.06, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.12, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.08, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 30 },
        .toast_exit = .{ .duration = 0.08, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 30 },
        .reorder = .{ .angular_frequency = 36 },
        .disclosure = .{ .duration = 0.1, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

/// Tools, in the application's own face; their data is in its monospace.
pub const profile: Profile = .{ .kind = .application };

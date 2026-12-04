const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

/// A design for software children use, such as a learning game, a
/// drawing app or a reader: roomy, round, with large text and targets
/// and a friendly face.
///
/// - **Accent:** #7C4DFF, a bright violet in OKLCH at a chroma of 0.25,
///   apart from every status hue.
/// - **Neutral:** #FFF8E7, a warm cream of chroma 0.024, like paper.
/// - **Status hues:** the resolver's, red, amber and green.
/// - **Type:** Comic Neue (`factors.face`), whose rounded strokes and
///   single-storey letters are the ones a child learns to write, at 18 on a
///   ratio of 1.25. The x-height is Atkinson Hyperlegible's at 18, 0.4 of
///   its size, for an application that keeps its own face.
/// - **Shapes:** `soft` corners on controls, cards, menus and images,
///   and pill chips and indicators, with continuous corners: nothing has a
///   point.
/// - **Density:** wider than the default's at every density: its compact
///   is the default's comfortable, its comfortable most of the way to the
///   default's roomy, and its roomy wider again, so a finger that misses
///   lands on nothing else. The comfortable column stops short of the
///   default's roomy so a slider beside its label in a narrow card keeps a
///   pointer's width at 18.
///   Control heights and target floors are the resolver's, raised to a
///   finger's by `Preferences.pointer = .coarse`, which an application for
///   children chooses for its users.
/// - **Motion:** slower and softer than the default's: 180 ms for a hover,
///   240 to 300 ms for a popover or a dialog, loose springs, and a control
///   that squashes to 94% when pressed.
///
/// ```zig
/// var app_design = zui_themes.for_children;
/// app_design.type.fonts = .{
///     .regular = @intFromEnum(FontId.comic_neue),
///     .strong = @intFromEnum(FontId.comic_neue_bold),
///     .monospace = @intFromEnum(FontId.liberation_mono),
/// };
/// ```
pub const for_children: zui.design.Design = .{
    .name = "zui_themes.for_children",
    .seeds = .{
        .accent = .{ .lightness = 0.5786, .chroma = 0.2468, .hue = 288.24 },
        .neutral = .{ .lightness = 0.98, .chroma = 0.0235, .hue = 88.23 },
    },
    .type = .{ .ratio = 1.25, .body_size = 18, .x_height = 7.2 },
    .factors = .{ .face = .comic_neue, .corner_shape = .continuous, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 4, .s = 8, .m = 12, .l = 16, .xl = 24, .xxl = 32 }),
        .init(.{ .none = 0, .hair = 2, .xs = 6, .s = 10, .m = 14, .l = 20, .xl = 28, .xxl = 40 }),
        .init(.{ .none = 0, .hair = 2, .xs = 8, .s = 12, .m = 20, .l = 32, .xl = 40, .xxl = 56 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.18, .easing = .ease_out },
        .press = .{ .duration = 0.12, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 18 },
        .check = .{ .duration = 0.24, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.24, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.16, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.3, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.2, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 16 },
        .toast_exit = .{ .duration = 0.2, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 16 },
        .reorder = .{ .angular_frequency = 20 },
        .disclosure = .{ .duration = 0.3, .easing = .ease_in_out },
        .press_scale = 0.94,
    },
};

/// Software for children, in Comic Neue.
pub const profile: Profile = .{ .kind = .application };

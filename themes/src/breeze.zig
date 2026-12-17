const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const breeze: zui.design.Design = .{
    .name = "zui_themes.breeze",
    .seeds = .{
        .accent = .{ .lightness = 0.7131, .chroma = 0.1313, .hue = 236.01 }, // DecorationFocus, selection BackgroundNormal #3DAEE9
        .neutral = .{ .lightness = 0.2543, .chroma = 0.0072, .hue = 248.11 }, // window BackgroundNormal #EFF0F1 light, #202326 dark
        .danger_hue = 19.16, // ForegroundNegative #DA4453
        .warning_hue = 49.96, // ForegroundNeutral #F67400
        .success_hue = 152.37, // ForegroundPositive #27AE60
    },
    .type = .{
        .ratio = 1.16, // Kirigami Heading level 3 at 1.15, level 1 at 1.35
        .body_size = 13.33, // Noto Sans 10 pt (plasma-integration kfontsettingsdata.cpp)
        .x_height = 5.25, // Noto Sans at 13.33: 536 / (1069 + 293) em
    },
    .factors = .{ .corner_shape = .round, .corner_radius = .sharp },
    // Frame_FrameRadius, Units.cornerRadius 5 px; checkbox 4 px
    .shapes = .init(.{ .control = .sharp, .container = .sharp, .popup = .sharp, .chip = .sharp, .image = .sharp, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 3, .m = 4, .l = 5, .xl = 7, .xxl = 12 }),
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 6, .l = 8, .xl = 10, .xxl = 18 }), // Units: smallSpacing 4, mediumSpacing and Layout_DefaultSpacing 6, largeSpacing 8, gridUnit 18
        .init(.{ .none = 0, .hair = 2, .xs = 3, .s = 5, .m = 8, .l = 11, .xl = 13, .xxl = 24 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.1, .easing = .ease_out }, // AnimationsDuration
        .press = .{ .duration = 0.1, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 28 },
        .check = .{ .duration = 0.1, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.2, .easing = .ease_out }, // Units.longDuration
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in }, // Units.shortDuration
        .dialog_enter = .{ .duration = 0.2, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.1, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 22 },
        .toast_exit = .{ .duration = 0.1, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 20 },
        .reorder = .{ .angular_frequency = 30 },
        .disclosure = .{ .duration = 0.2, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .desktop };

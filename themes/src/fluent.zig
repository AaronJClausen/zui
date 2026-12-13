const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const fluent: zui.design.Design = .{
    .name = "zui_themes.fluent",
    .seeds = .{
        .accent = .{ .lightness = 0.5677, .chroma = 0.1665, .hue = 251.31 }, // SystemAccentColor #0078D4
        .neutral = .{ .lightness = 0.9642, .chroma = 0, .hue = 251.31 }, // base layer #F3F3F3 light, #202020 dark
        .danger_hue = 30.07, // SystemFillColorCritical #C42B1C
        .warning_hue = 65.22, // SystemFillColorCaution #9D5D00
        .success_hue = 148, // SystemFillColorSuccess #0F7B0F has hue 143, too near danger under tritanopia
    },
    .type = .{
        .ratio = 1.2, // Subtitle 20 and Title 28 over Body 14 ("Typography in Windows")
        .body_size = 14,
        .x_height = 5.26, // Segoe UI at 14: 1024 / (2210 + 514) em
    },
    // Base acrylic: TintLuminosityOpacity 0.9, blur 30. The dark acrylic is 0.96; one material serves both.
    .materials = .{ .chrome = .{ .blurred = .{ .alpha = 0.9, .radius = 30 } }, .overlay = .{ .blurred = .{ .alpha = 0.9, .radius = 30 } } },
    .factors = .{ .corner_shape = .round, .corner_radius = .sharp },
    // "Geometry in Windows 11": 4 px controls, cards, chips; 8 px flyouts, menus, dialogs
    .shapes = .init(.{ .control = .sharp, .container = .sharp, .popup = .smooth, .chip = .sharp, .image = .sharp, .indicator = .bubble }),
    .motion = .{
        .state = .{ .duration = 0.083, .easing = .ease_out }, // ControlFasterAnimationDuration ("Timing and easing")
        .press = .{ .duration = 0.083, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 28 },
        .check = .{ .duration = 0.167, .easing = .ease_out }, // ControlFastAnimationDuration
        .popover_enter = .{ .duration = 0.25, .easing = .ease_out }, // ControlNormalAnimationDuration
        .popover_exit = .{ .duration = 0.167, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.25, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.167, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 22 },
        .toast_exit = .{ .duration = 0.167, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 20 },
        .reorder = .{ .angular_frequency = 30 },
        .disclosure = .{ .duration = 0.25, .easing = .ease_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .desktop };

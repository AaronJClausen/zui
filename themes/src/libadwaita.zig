const zui = @import("zui");
const Profile = @import("profile.zig").Profile;

pub const libadwaita: zui.design.Design = .{
    .name = "zui_themes.libadwaita",
    .seeds = .{
        .accent = .{ .lightness = 0.6137, .chroma = 0.1643, .hue = 255.34 }, // --accent-blue, --accent-bg-color #3584E4
        .neutral = .{ .lightness = 0.2536, .chroma = 0.0075, .hue = 285.86 }, // --window-bg-color #FAFAFB light, #222226 dark
        .danger_hue = 26.62, // --destructive-bg-color, --error-bg-color #E01B24 (red_3)
        .warning_hue = 80.30, // --warning-bg-color #E5A50A (yellow_5)
        .success_hue = 157.74, // --success-bg-color #2EC27E (green_4)
    },
    .type = .{
        .ratio = 1.18, // .title-4 118%, .title-2 136%, .title-1 181%
        .body_size = 14.67, // Adwaita Sans 11 pt (org.gnome.desktop.interface font-name)
        .x_height = 6.62, // Adwaita Sans at 14.67: 1118 / (1984 + 494) em
    },
    .factors = .{ .corner_shape = .round, .corner_radius = .smooth },
    // $button_radius, $menu_radius 9 px; $card_radius 12 px; $popover_radius, $dialog_radius 15 px
    .shapes = .init(.{ .control = .smooth, .container = .soft, .popup = .soft, .chip = .bubble, .image = .smooth, .indicator = .bubble }),
    .spacing = .fromSpaces(
        .init(.{ .none = 0, .hair = 1, .xs = 2, .s = 4, .m = 8, .l = 12, .xl = 16, .xxl = 24 }),
        .init(.{ .none = 0, .hair = 1, .xs = 3, .s = 6, .m = 12, .l = 18, .xl = 24, .xxl = 36 }), // $menu_margin 6, $menu_padding 12
        .init(.{ .none = 0, .hair = 2, .xs = 4, .s = 8, .m = 16, .l = 24, .xl = 32, .xxl = 48 }),
    ),
    .motion = .{
        .state = .{ .duration = 0.2, .easing = .ease_out }, // $button_transition, $focus_transition
        .press = .{ .duration = 0.2, .easing = .ease_out },
        .toggle = .{ .angular_frequency = 28 },
        .check = .{ .duration = 0.16, .easing = .ease_out },
        .popover_enter = .{ .duration = 0.16, .easing = .ease_out },
        .popover_exit = .{ .duration = 0.1, .easing = .ease_in },
        .dialog_enter = .{ .duration = 0.22, .easing = .ease_out },
        .dialog_exit = .{ .duration = 0.14, .easing = .ease_in },
        .toast_enter = .{ .angular_frequency = 22 },
        .toast_exit = .{ .duration = 0.16, .easing = .ease_in },
        .drawer = .{ .angular_frequency = 20 },
        .reorder = .{ .angular_frequency = 30 },
        .disclosure = .{ .duration = 0.2, .easing = .ease_in_out },
        .press_scale = 1,
    },
};

pub const profile: Profile = .{ .kind = .desktop };

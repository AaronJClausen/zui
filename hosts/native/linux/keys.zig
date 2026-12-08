const std = @import("std");
const zui = @import("zui");

/// `keysym` is from the key's first level, so Shift does not change it and
/// AZERTY's Ctrl+A is `.a`.
pub fn keyFromKeysym(keysym: u32) zui.Key {
    return switch (keysym) {
        0xFF08 => .backspace,
        0xFF09, 0xFE20 => .tab,
        // Nothing that takes Enter takes `numpad_enter`; `physical` tells them apart.
        0xFF0D, 0xFF8D => .enter,
        0xFF1B => .escape,
        0x20 => .space,
        0xFF50, 0xFF95 => .home,
        0xFF51, 0xFF96 => .left,
        0xFF52, 0xFF97 => .up,
        0xFF53, 0xFF98 => .right,
        0xFF54, 0xFF99 => .down,
        0xFF55, 0xFF9A => .page_up,
        0xFF56, 0xFF9B => .page_down,
        0xFF57, 0xFF9C => .end,
        0xFF63, 0xFF9E => .insert,
        0xFF67 => .menu,
        0xFFFF, 0xFF9F => .delete,
        0xFF13 => .pause,
        0xFF14 => .scroll_lock,
        0xFF61 => .print_screen,
        0xFF7F => .num_lock,
        0xFFAA => .numpad_multiply,
        0xFFAB => .numpad_add,
        0xFFAD => .numpad_subtract,
        0xFFAC, 0xFFAE => .numpad_decimal,
        0xFFAF => .numpad_divide,
        0xFFB0...0xFFB9 => @enumFromInt(@intFromEnum(zui.Key.numpad_0) + (keysym - 0xFFB0)),
        0xFFBD => .numpad_equals,
        0x1008FF11 => .volume_down,
        0x1008FF12 => .volume_mute,
        0x1008FF13 => .volume_up,
        0x1008FF14, 0x1008FF31 => .media_play_pause,
        0x1008FF15 => .media_stop,
        0x1008FF16 => .media_previous_track,
        0x1008FF17 => .media_next_track,
        0x1008FF26 => .browser_back,
        0x1008FF27 => .browser_forward,
        0xFFE1, 0xFFE2 => .shift,
        0xFFE3, 0xFFE4 => .control,
        0xFFE5 => .caps_lock,
        0xFFE9, 0xFFEA => .alt,
        0xFFEB, 0xFFEC => .super,
        0xFFBE...0xFFD5 => @enumFromInt(@intFromEnum(zui.Key.f1) + (keysym - 0xFFBE)),
        '0'...'9' => @enumFromInt(@intFromEnum(zui.Key.digit_0) + (keysym - '0')),
        'a'...'z' => @enumFromInt(@intFromEnum(zui.Key.a) + (keysym - 'a')),
        'A'...'Z' => @enumFromInt(@intFromEnum(zui.Key.a) + (keysym - 'A')),
        '-' => .minus,
        '=' => .equals,
        '[' => .left_bracket,
        ']' => .right_bracket,
        '\\' => .backslash,
        ';' => .semicolon,
        '\'' => .apostrophe,
        '`' => .grave,
        ',' => .comma,
        '.' => .period,
        '/' => .slash,
        else => .unidentified,
    };
}

/// A keypad key that types or moves the caret, as Num Lock says.
pub fn isKeypadKeysymNumLockChooses(keysym: u32) bool {
    return switch (keysym) {
        0xFF95...0xFF9C, 0xFF9E, 0xFF9F, 0xFFAC, 0xFFAE, 0xFFB0...0xFFB9 => true,
        else => false,
    };
}

/// The key at `code` on a US keyboard, for a layout whose symbol there names
/// no key, such as Cyrillic letters and AZERTY's digit row.
pub fn keyFromEvdev(code: u32) zui.Key {
    return switch (code) {
        1 => .escape,
        2...10 => @enumFromInt(@intFromEnum(zui.Key.digit_1) + (code - 2)),
        11 => .digit_0,
        12 => .minus,
        13 => .equals,
        14 => .backspace,
        15 => .tab,
        16 => .q,
        17 => .w,
        18 => .e,
        19 => .r,
        20 => .t,
        21 => .y,
        22 => .u,
        23 => .i,
        24 => .o,
        25 => .p,
        26 => .left_bracket,
        27 => .right_bracket,
        28, 96 => .enter,
        29, 97 => .control,
        30 => .a,
        31 => .s,
        32 => .d,
        33 => .f,
        34 => .g,
        35 => .h,
        36 => .j,
        37 => .k,
        38 => .l,
        39 => .semicolon,
        40 => .apostrophe,
        41 => .grave,
        42, 54 => .shift,
        43 => .backslash,
        44 => .z,
        45 => .x,
        46 => .c,
        47 => .v,
        48 => .b,
        49 => .n,
        50 => .m,
        51 => .comma,
        52 => .period,
        53 => .slash,
        56, 100 => .alt,
        57 => .space,
        58 => .caps_lock,
        59...68 => @enumFromInt(@intFromEnum(zui.Key.f1) + (code - 59)),
        55 => .numpad_multiply,
        69 => .num_lock,
        70 => .scroll_lock,
        71...73 => @enumFromInt(@intFromEnum(zui.Key.numpad_7) + (code - 71)),
        74 => .numpad_subtract,
        75...77 => @enumFromInt(@intFromEnum(zui.Key.numpad_4) + (code - 75)),
        78 => .numpad_add,
        79...81 => @enumFromInt(@intFromEnum(zui.Key.numpad_1) + (code - 79)),
        82 => .numpad_0,
        83 => .numpad_decimal,
        87 => .f11,
        88 => .f12,
        98 => .numpad_divide,
        99 => .print_screen,
        102 => .home,
        103 => .up,
        104 => .page_up,
        105 => .left,
        106 => .right,
        107 => .end,
        108 => .down,
        109 => .page_down,
        110 => .insert,
        111 => .delete,
        113 => .volume_mute,
        114 => .volume_down,
        115 => .volume_up,
        117 => .numpad_equals,
        119 => .pause,
        125, 126 => .super,
        127 => .menu,
        158 => .browser_back,
        159 => .browser_forward,
        163 => .media_next_track,
        164 => .media_play_pause,
        165 => .media_previous_track,
        166 => .media_stop,
        183...194 => @enumFromInt(@intFromEnum(zui.Key.f13) + (code - 183)),
        else => .unidentified,
    };
}

pub fn physicalFromEvdev(code: u32) zui.PhysicalKey {
    return switch (code) {
        1 => .escape,
        2 => .digit_1,
        3 => .digit_2,
        4 => .digit_3,
        5 => .digit_4,
        6 => .digit_5,
        7 => .digit_6,
        8 => .digit_7,
        9 => .digit_8,
        10 => .digit_9,
        11 => .digit_0,
        12 => .minus,
        13 => .equal,
        14 => .backspace,
        15 => .tab,
        16 => .key_q,
        17 => .key_w,
        18 => .key_e,
        19 => .key_r,
        20 => .key_t,
        21 => .key_y,
        22 => .key_u,
        23 => .key_i,
        24 => .key_o,
        25 => .key_p,
        26 => .bracket_left,
        27 => .bracket_right,
        28 => .enter,
        29 => .control_left,
        30 => .key_a,
        31 => .key_s,
        32 => .key_d,
        33 => .key_f,
        34 => .key_g,
        35 => .key_h,
        36 => .key_j,
        37 => .key_k,
        38 => .key_l,
        39 => .semicolon,
        40 => .quote,
        41 => .backquote,
        42 => .shift_left,
        43 => .backslash,
        44 => .key_z,
        45 => .key_x,
        46 => .key_c,
        47 => .key_v,
        48 => .key_b,
        49 => .key_n,
        50 => .key_m,
        51 => .comma,
        52 => .period,
        53 => .slash,
        54 => .shift_right,
        55 => .numpad_multiply,
        56 => .alt_left,
        57 => .space,
        58 => .caps_lock,
        59 => .f1,
        60 => .f2,
        61 => .f3,
        62 => .f4,
        63 => .f5,
        64 => .f6,
        65 => .f7,
        66 => .f8,
        67 => .f9,
        68 => .f10,
        69 => .num_lock,
        70 => .scroll_lock,
        71 => .numpad_7,
        72 => .numpad_8,
        73 => .numpad_9,
        74 => .numpad_subtract,
        75 => .numpad_4,
        76 => .numpad_5,
        77 => .numpad_6,
        78 => .numpad_add,
        79 => .numpad_1,
        80 => .numpad_2,
        81 => .numpad_3,
        82 => .numpad_0,
        83 => .numpad_decimal,
        85 => .lang5,
        86 => .intl_backslash,
        87 => .f11,
        88 => .f12,
        89 => .intl_ro,
        90 => .lang3,
        91 => .lang4,
        92 => .convert,
        93 => .kana_mode,
        94 => .non_convert,
        96 => .numpad_enter,
        97 => .control_right,
        98 => .numpad_divide,
        99 => .print_screen,
        100 => .alt_right,
        102 => .home,
        103 => .arrow_up,
        104 => .page_up,
        105 => .arrow_left,
        106 => .arrow_right,
        107 => .end,
        108 => .arrow_down,
        109 => .page_down,
        110 => .insert,
        111 => .delete,
        113 => .audio_volume_mute,
        114 => .audio_volume_down,
        115 => .audio_volume_up,
        116 => .power,
        117 => .numpad_equal,
        119 => .pause,
        121 => .numpad_comma,
        122 => .lang1,
        123 => .lang2,
        124 => .intl_yen,
        125 => .meta_left,
        126 => .meta_right,
        127 => .context_menu,
        129 => .again,
        131 => .undo,
        132 => .select,
        133 => .copy,
        134 => .open,
        135 => .paste,
        136 => .find,
        137 => .cut,
        138 => .help,
        179 => .numpad_paren_left,
        180 => .numpad_paren_right,
        183 => .f13,
        184 => .f14,
        185 => .f15,
        186 => .f16,
        187 => .f17,
        188 => .f18,
        189 => .f19,
        190 => .f20,
        191 => .f21,
        192 => .f22,
        193 => .f23,
        194 => .f24,
        else => .unidentified,
    };
}

/// Past `forward`, a button is its distance from the left button's code.
pub fn buttonFromEvdev(code: u32) ?zui.Button {
    return switch (code) {
        0x110 => .primary,
        0x111 => .secondary,
        0x112 => .middle,
        evdev_button_side, evdev_button_back => .back,
        evdev_button_extra, evdev_button_forward => .forward,
        0x117...0x11F => @enumFromInt(code - evdev_button_left),
        else => null,
    };
}

pub const evdev_button_left = 0x110;
pub const evdev_button_right = 0x111;
pub const evdev_button_side = 0x113;
pub const evdev_button_extra = 0x114;
pub const evdev_button_forward = 0x115;
pub const evdev_button_back = 0x116;

/// Buttons 4 to 7 are the wheel.
pub fn buttonFromX(x_button: u8) ?zui.Button {
    return switch (x_button) {
        1 => .primary,
        2 => .middle,
        3 => .secondary,
        8 => .back,
        9 => .forward,
        10...std.math.maxInt(u5) => @enumFromInt(x_button),
        else => null,
    };
}

test "keysyms map letters case-blind, digits and function keys in order" {
    try std.testing.expectEqual(zui.Key.a, keyFromKeysym('a'));
    try std.testing.expectEqual(zui.Key.z, keyFromKeysym('Z'));
    try std.testing.expectEqual(zui.Key.digit_7, keyFromKeysym('7'));
    try std.testing.expectEqual(zui.Key.f12, keyFromKeysym(0xFFC9));
    try std.testing.expectEqual(zui.Key.unidentified, keyFromKeysym(0x6C1));
}

test "evdev codes map a US keyboard's places" {
    try std.testing.expectEqual(zui.Key.digit_1, keyFromEvdev(2));
    try std.testing.expectEqual(zui.Key.digit_0, keyFromEvdev(11));
    try std.testing.expectEqual(zui.Key.s, keyFromEvdev(31));
    try std.testing.expectEqual(zui.Key.f10, keyFromEvdev(68));
    try std.testing.expectEqual(zui.Key.unidentified, keyFromEvdev(250));
    try std.testing.expectEqual(zui.Button.primary, buttonFromEvdev(evdev_button_left).?);
}

test "keypad, lock, media and late function keys have logical keys, by keysym and by evdev code" {
    const cases = [_]struct { zui.Key, u32, u32 }{
        .{ .numpad_7, 0xFFB7, 71 },
        .{ .numpad_decimal, 0xFFAE, 83 },
        .{ .numpad_divide, 0xFFAF, 98 },
        .{ .num_lock, 0xFF7F, 69 },
        .{ .scroll_lock, 0xFF14, 70 },
        .{ .f13, 0xFFCA, 183 },
        .{ .f24, 0xFFD5, 194 },
        .{ .media_play_pause, 0x1008FF14, 164 },
        .{ .volume_mute, 0x1008FF12, 113 },
        .{ .browser_back, 0x1008FF26, 158 },
        .{ .browser_forward, 0x1008FF27, 159 },
    };
    for (cases) |case| {
        try std.testing.expectEqual(case[0], keyFromKeysym(case[1]));
        try std.testing.expectEqual(case[0], keyFromEvdev(case[2]));
    }
}

test "a physical key is its USB HID usage, whichever of two like keys it is" {
    const cases = [_]struct { u32, zui.PhysicalKey }{
        .{ 17, .key_w },       .{ 28, .enter },          .{ 96, .numpad_enter }, .{ 42, .shift_left },
        .{ 54, .shift_right }, .{ 86, .intl_backslash }, .{ 100, .alt_right },   .{ 183, .f13 },
        .{ 194, .f24 },        .{ 164, .unidentified },  .{ 0, .unidentified },
    };
    for (cases) |case| try std.testing.expectEqual(case[1], physicalFromEvdev(case[0]));
}

test "a side button is back and an extra one forward, and those past them keep the platform's number" {
    for ([_]u32{ evdev_button_side, evdev_button_back }) |code| try std.testing.expectEqual(zui.Button.back, buttonFromEvdev(code).?);
    for ([_]u32{ evdev_button_extra, evdev_button_forward }) |code| try std.testing.expectEqual(zui.Button.forward, buttonFromEvdev(code).?);
    try std.testing.expectEqual(@as(zui.Button, @enumFromInt(7)), buttonFromEvdev(0x117).?);
    try std.testing.expectEqual(null, buttonFromEvdev(0x120));
    try std.testing.expectEqual(zui.Button.back, buttonFromX(8).?);
    try std.testing.expectEqual(zui.Button.forward, buttonFromX(9).?);
    try std.testing.expectEqual(@as(zui.Button, @enumFromInt(12)), buttonFromX(12).?);
    for ([_]u8{ 0, 5, 32 }) |x_button| try std.testing.expectEqual(null, buttonFromX(x_button));
}

const std = @import("std");
const zui = @import("zui");

/// Virtual-key letters and digits already follow the layout: Ctrl+S is `.s` on AZERTY.
pub fn keyFromVirtualKey(virtual_key: usize) zui.Key {
    return switch (virtual_key) {
        0x08 => .backspace,
        0x09 => .tab,
        0x0D => .enter,
        0x10 => .shift,
        0x11 => .control,
        0x12 => .alt,
        0x13 => .pause,
        0x14 => .caps_lock,
        0x1B => .escape,
        0x20 => .space,
        0x21 => .page_up,
        0x22 => .page_down,
        0x23 => .end,
        0x24 => .home,
        0x25 => .left,
        0x26 => .up,
        0x27 => .right,
        0x28 => .down,
        0x2C => .print_screen,
        0x2D => .insert,
        0x2E => .delete,
        0x30...0x39 => @enumFromInt(@intFromEnum(zui.Key.digit_0) + (virtual_key - 0x30)),
        0x41...0x5A => @enumFromInt(@intFromEnum(zui.Key.a) + (virtual_key - 0x41)),
        0x5B, 0x5C => .super,
        0x5D => .menu,
        0x60...0x69 => @enumFromInt(@intFromEnum(zui.Key.numpad_0) + (virtual_key - 0x60)),
        0x6A => .numpad_multiply,
        0x6B => .numpad_add,
        0x6D => .numpad_subtract,
        0x6E => .numpad_decimal,
        0x6F => .numpad_divide,
        0x70...0x87 => @enumFromInt(@intFromEnum(zui.Key.f1) + (virtual_key - 0x70)),
        0x90 => .num_lock,
        0x91 => .scroll_lock,
        0xA6 => .browser_back,
        0xA7 => .browser_forward,
        0xAD => .volume_mute,
        0xAE => .volume_down,
        0xAF => .volume_up,
        0xB0 => .media_next_track,
        0xB1 => .media_previous_track,
        0xB2 => .media_stop,
        0xB3 => .media_play_pause,
        0xBA => .semicolon,
        0xBB => .equals,
        0xBC => .comma,
        0xBD => .minus,
        0xBE => .period,
        0xBF => .slash,
        0xC0 => .grave,
        0xDB => .left_bracket,
        0xDC => .backslash,
        0xDD => .right_bracket,
        0xDE => .apostrophe,
        else => .unidentified,
    };
}

/// `scancode` is a key message's scan code with its extended bit as 0x100,
/// which alone tells the keypad's Enter from the main one.
pub fn keyFromMessage(virtual_key: usize, scancode: u9) zui.Key {
    const key = keyFromVirtualKey(virtual_key);
    return if (key == .enter and scancode & 0x100 != 0) .numpad_enter else key;
}

pub fn physicalKey(scancode: u9) zui.PhysicalKey {
    return switch (scancode) {
        0x01 => .escape,
        0x02...0x0B => @enumFromInt(@intFromEnum(zui.PhysicalKey.digit_1) + (scancode - 0x02)),
        0x0C => .minus,
        0x0D => .equal,
        0x0E => .backspace,
        0x0F => .tab,
        0x10 => .key_q,
        0x11 => .key_w,
        0x12 => .key_e,
        0x13 => .key_r,
        0x14 => .key_t,
        0x15 => .key_y,
        0x16 => .key_u,
        0x17 => .key_i,
        0x18 => .key_o,
        0x19 => .key_p,
        0x1A => .bracket_left,
        0x1B => .bracket_right,
        0x1C => .enter,
        0x1D => .control_left,
        0x1E => .key_a,
        0x1F => .key_s,
        0x20 => .key_d,
        0x21 => .key_f,
        0x22 => .key_g,
        0x23 => .key_h,
        0x24 => .key_j,
        0x25 => .key_k,
        0x26 => .key_l,
        0x27 => .semicolon,
        0x28 => .quote,
        0x29 => .backquote,
        0x2A => .shift_left,
        0x2B => .backslash,
        0x2C => .key_z,
        0x2D => .key_x,
        0x2E => .key_c,
        0x2F => .key_v,
        0x30 => .key_b,
        0x31 => .key_n,
        0x32 => .key_m,
        0x33 => .comma,
        0x34 => .period,
        0x35 => .slash,
        0x36, 0x136 => .shift_right,
        0x37 => .numpad_multiply,
        0x38 => .alt_left,
        0x39 => .space,
        0x3A => .caps_lock,
        0x3B...0x44 => @enumFromInt(@intFromEnum(zui.PhysicalKey.f1) + (scancode - 0x3B)),
        0x45, 0x146 => .pause,
        0x46 => .scroll_lock,
        0x47 => .numpad_7,
        0x48 => .numpad_8,
        0x49 => .numpad_9,
        0x4A => .numpad_subtract,
        0x4B => .numpad_4,
        0x4C => .numpad_5,
        0x4D => .numpad_6,
        0x4E => .numpad_add,
        0x4F => .numpad_1,
        0x50 => .numpad_2,
        0x51 => .numpad_3,
        0x52 => .numpad_0,
        0x53 => .numpad_decimal,
        0x54, 0x137 => .print_screen,
        0x56 => .intl_backslash,
        0x57 => .f11,
        0x58 => .f12,
        0x59 => .numpad_equal,
        0x64...0x6E => @enumFromInt(@intFromEnum(zui.PhysicalKey.f13) + (scancode - 0x64)),
        0x70 => .kana_mode,
        0x73 => .intl_ro,
        0x76 => .f24,
        0x79 => .convert,
        0x7B => .non_convert,
        0x7D => .intl_yen,
        0x7E => .numpad_comma,
        0x11C => .numpad_enter,
        0x11D => .control_right,
        0x120 => .audio_volume_mute,
        0x12E => .audio_volume_down,
        0x130 => .audio_volume_up,
        0x135 => .numpad_divide,
        0x138 => .alt_right,
        0x145 => .num_lock,
        0x147 => .home,
        0x148 => .arrow_up,
        0x149 => .page_up,
        0x14B => .arrow_left,
        0x14D => .arrow_right,
        0x14F => .end,
        0x150 => .arrow_down,
        0x151 => .page_down,
        0x152 => .insert,
        0x153 => .delete,
        0x15B => .meta_left,
        0x15C => .meta_right,
        0x15D => .context_menu,
        else => .unidentified,
    };
}

pub fn virtualKeyFromKey(key: zui.Key) ?u8 {
    for (0..256) |virtual_key| {
        if (keyFromVirtualKey(virtual_key) == key) return @intCast(virtual_key);
    }
    return null;
}

test "letters, digits and function keys map in order" {
    try std.testing.expectEqual(zui.Key.a, keyFromVirtualKey('A'));
    try std.testing.expectEqual(zui.Key.z, keyFromVirtualKey('Z'));
    try std.testing.expectEqual(zui.Key.digit_7, keyFromVirtualKey('7'));
    try std.testing.expectEqual(zui.Key.f12, keyFromVirtualKey(0x7B));
    try std.testing.expectEqual(zui.Key.f24, keyFromVirtualKey(0x87));
    try std.testing.expectEqual(zui.Key.numpad_9, keyFromVirtualKey(0x69));
    try std.testing.expectEqual(zui.Key.unidentified, keyFromVirtualKey(0xFF));
    try std.testing.expectEqual(@as(?u8, 'S'), virtualKeyFromKey(.s));
}

test "the extended bit tells the keypad's Enter from the main one, which menus use" {
    try std.testing.expectEqual(zui.Key.enter, keyFromMessage(0x0D, 0x01C));
    try std.testing.expectEqual(zui.Key.numpad_enter, keyFromMessage(0x0D, 0x11C));
    try std.testing.expectEqual(@as(?u8, 0x0D), virtualKeyFromKey(.enter));
}

test "a scan code and its extended bit name where the key is" {
    for ([_]struct { u9, zui.PhysicalKey }{
        .{ 0x0B, .digit_0 },       .{ 0x11, .key_w },      .{ 0x44, .f10 },       .{ 0x6E, .f23 },
        .{ 0x1C, .enter },         .{ 0x45, .pause },      .{ 0x145, .num_lock }, .{ 0x47, .numpad_7 },
        .{ 0x11C, .numpad_enter }, .{ 0x138, .alt_right }, .{ 0x147, .home },     .{ 0, .unidentified },
    }) |case| try std.testing.expectEqual(case[1], physicalKey(case[0]));
}

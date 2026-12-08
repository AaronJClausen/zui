const std = @import("std");
const zui = @import("zui");
const uiFont = @import("interaction_settings.zig").uiFont;

/// Null for 0, which Windows returns when it cannot say.
pub fn doubleClickSeconds(milliseconds: u32) ?f32 {
    return if (milliseconds == 0) null else seconds(milliseconds);
}

/// `rectangle_width` is centered on the first click.
pub fn doubleClickDistance(rectangle_width: i32) f32 {
    return @as(f32, @floatFromInt(@max(rectangle_width, 0))) / 2;
}

/// `width` is on either side of the press.
pub fn dragThreshold(width: i32) f32 {
    return @floatFromInt(@max(width, 0));
}

const never_blinks = std.math.maxInt(u32);

/// `half_milliseconds` already lasts from one flip to the next. Null for 0,
/// which Windows returns when it cannot say.
pub fn caretBlinkSeconds(half_milliseconds: u32) ?f32 {
    return switch (half_milliseconds) {
        0 => null,
        never_blinks => 0,
        else => seconds(half_milliseconds),
    };
}

fn seconds(milliseconds: u32) f32 {
    return @as(f32, @floatFromInt(milliseconds)) / std.time.ms_per_s;
}

/// Steps 0 to 3 are 250 ms apart, from 250 ms.
pub fn keyRepeatDelaySeconds(step: u32) f32 {
    return 0.25 * @as(f32, @floatFromInt(@as(u32, @min(step, 3)) + 1));
}

/// Steps 0 to 31 run evenly from 2.5 repeats a second to 30.
pub fn keyRepeatIntervalSeconds(step: u32) f32 {
    const fastest_step = 31;
    const share = @as(f32, @floatFromInt(@min(step, fastest_step))) / fastest_step;
    return 1 / (2.5 + share * (30 - 2.5));
}

const whole_page = std.math.maxInt(u32);

pub fn wheelScroll(lines: u32) zui.WheelScroll {
    return if (lines == whole_page) .page else .{ .lines = @floatFromInt(lines) };
}

pub fn scrollBars(dynamic_scrollbars: u32) zui.ScrollBars {
    return if (dynamic_scrollbars == 0) .always else .overlay;
}

/// `"h:mm:ss tt"` -> `h12`, `"HH 'h' mm"` -> `h23`
pub fn hourCycleFromTimeFormat(time_format: []const u16) ?zui.HourCycle {
    var quoted = false;
    for (time_format) |unit| switch (unit) {
        '\'' => quoted = !quoted,
        'h' => if (!quoted) return .h12,
        'H' => if (!quoted) return .h23,
        else => {},
    };
    return null;
}

/// 0 is Monday.
pub fn firstWeekday(day: u32) ?zui.Weekday {
    return if (day > 6) null else @enumFromInt(day);
}

/// Windows scales the font by the user's text size, which `text_scale`
/// reports apart. A negative `height` is the em's, a positive one the cell's.
pub fn messageFont(face_name: []const u16, height: i32, text_scale: f32) ?zui.UiFont {
    const name = std.mem.sliceTo(face_name, 0);
    var family: [3 * 32]u8 = undefined;
    if (name.len > 32) return null;
    const family_len = std.unicode.utf16LeToUtf8(&family, name) catch return null;
    if (family_len == 0 or height == 0) return null;
    return uiFont(family[0..family_len], @as(f32, @floatFromInt(@abs(height))) / text_scale);
}

const testing = std.testing;
const L = std.unicode.utf8ToUtf16LeStringLiteral;

test "a double click is in seconds, within half its rectangle, and a drag starts past its width" {
    try testing.expectEqual(@as(f32, 0.5), doubleClickSeconds(500).?);
    try testing.expectEqual(null, doubleClickSeconds(0));
    try testing.expectEqual(@as(f32, 2), doubleClickDistance(4));
    try testing.expectEqual(@as(f32, 0), doubleClickDistance(-4));
    try testing.expectEqual(@as(f32, 4), dragThreshold(4));
}

test "a caret's blink time is half its cycle, and the longest holds it steady" {
    try testing.expectEqual(@as(f32, 0.53), caretBlinkSeconds(530).?);
    try testing.expectEqual(@as(f32, 0), caretBlinkSeconds(std.math.maxInt(u32)).?);
    try testing.expectEqual(null, caretBlinkSeconds(0));
}

test "the keyboard's steps are a delay and an interval in seconds" {
    try testing.expectEqual(@as(f32, 0.25), keyRepeatDelaySeconds(0));
    try testing.expectEqual(@as(f32, 1), keyRepeatDelaySeconds(3));
    try testing.expectEqual(@as(f32, 1), keyRepeatDelaySeconds(9));
    try testing.expectApproxEqAbs(@as(f32, 0.4), keyRepeatIntervalSeconds(0), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1.0 / 30.0), keyRepeatIntervalSeconds(31), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 1.0 / 30.0), keyRepeatIntervalSeconds(99), 1e-6);
}

test "a wheel's step is its lines, none included, or a page" {
    try testing.expectEqual(zui.WheelScroll{ .lines = 3 }, wheelScroll(3));
    try testing.expectEqual(zui.WheelScroll{ .lines = 0 }, wheelScroll(0));
    try testing.expectEqual(zui.WheelScroll.page, wheelScroll(std.math.maxInt(u32)));
}

test "scroll bars that hide themselves overlay" {
    try testing.expectEqual(zui.ScrollBars.overlay, scrollBars(1));
    try testing.expectEqual(zui.ScrollBars.always, scrollBars(0));
}

test "a time format's hour letter outside quotes is its hour cycle" {
    try testing.expectEqual(zui.HourCycle.h12, hourCycleFromTimeFormat(L("h:mm:ss tt")).?);
    try testing.expectEqual(zui.HourCycle.h23, hourCycleFromTimeFormat(L("'h' HH:mm")).?);
    try testing.expectEqual(null, hourCycleFromTimeFormat(L("mm:ss 'H'")));
}

test "weekdays count from Monday" {
    try testing.expectEqual(zui.Weekday.monday, firstWeekday(0).?);
    try testing.expectEqual(zui.Weekday.sunday, firstWeekday(6).?);
    try testing.expectEqual(null, firstWeekday(7));
}

test "the message font is its family at its height before text scaling" {
    const font = messageFont(L("Segoe UI\x00left over"), -18, 1.5).?;
    try testing.expectEqualStrings("Segoe UI", font.family());
    try testing.expectEqual(@as(f32, 12), font.size);
    try testing.expectEqual(null, messageFont(L(""), -12, 1));
    try testing.expectEqual(null, messageFont(L("Segoe UI"), 0, 1));
}

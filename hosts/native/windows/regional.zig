const std = @import("std");
const zui = @import("zui");

pub fn textScaleFromPercent(percent: u32) f32 {
    return @as(f32, @floatFromInt(std.math.clamp(percent, 100, 225))) / 100;
}

/// Reading layouts 2 and 3 are vertical.
pub fn directionFromReadingLayout(reading_layout: u32) zui.ReadingDirection {
    return if (reading_layout == 1) .right_to_left else .left_to_right;
}

/// `"de-DE_phoneb"` -> `"de-DE"`
pub fn localeFromName(name: []const u16) ?zui.Locale {
    var ascii: [85]u8 = undefined;
    var len: usize = 0;
    for (name) |unit| {
        if (unit == '_' or unit == 0) break;
        if (unit > 0x7F or len == ascii.len) return null;
        ascii[len] = @intCast(unit);
        len += 1;
    }
    var kept = ascii[0..len];
    while (kept.len > zui.Locale.capacity) {
        kept = kept[0 .. std.mem.lastIndexOfScalar(u8, kept, '-') orelse return null];
    }
    if (kept.len == 0) return null;
    return zui.Locale.parse(kept) catch unreachable;
}

pub fn nameFromLocale(locale: *const zui.Locale, name: *[zui.Locale.capacity + 1]u16) [:0]const u16 {
    const tag = locale.tag();
    for (tag, name[0..tag.len]) |byte, *unit| unit.* = byte;
    name[tag.len] = 0;
    return name[0..tag.len :0];
}

const L = std.unicode.utf8ToUtf16LeStringLiteral;

test "the text scale is the percentage as a factor, kept between 100 and 225" {
    try std.testing.expectEqual(@as(f32, 1), textScaleFromPercent(100));
    try std.testing.expectEqual(@as(f32, 1.5), textScaleFromPercent(150));
    try std.testing.expectEqual(@as(f32, 2.25), textScaleFromPercent(225));
    try std.testing.expectEqual(@as(f32, 1), textScaleFromPercent(0));
    try std.testing.expectEqual(@as(f32, 2.25), textScaleFromPercent(400));
}

test "only the right-to-left reading layout reads right to left" {
    try std.testing.expectEqual(zui.ReadingDirection.left_to_right, directionFromReadingLayout(0));
    try std.testing.expectEqual(zui.ReadingDirection.right_to_left, directionFromReadingLayout(1));
    try std.testing.expectEqual(zui.ReadingDirection.left_to_right, directionFromReadingLayout(2));
    try std.testing.expectEqual(zui.ReadingDirection.left_to_right, directionFromReadingLayout(3));
}

test "a locale name becomes its tag, without a sort order, cut at a subtag when too long" {
    try std.testing.expectEqualStrings("fr-CA", localeFromName(L("fr-CA")).?.tag());
    try std.testing.expectEqualStrings("de-DE", localeFromName(L("de-DE_phoneb")).?.tag());
    try std.testing.expectEqualStrings("en-US-x-twain-and-tom", localeFromName(L("en-US-x-twain-and-tom-sawyer")).?.tag());
    try std.testing.expectEqual(null, localeFromName(L("")));
    try std.testing.expectEqual(null, localeFromName(L("ж-RU")));
    try std.testing.expectEqual(null, localeFromName(L("x" ** (zui.Locale.capacity + 1))));
}

test "a locale's tag round-trips through the name the locale functions take" {
    const locale: zui.Locale = try .parse("ar-EG");
    var name: [zui.Locale.capacity + 1]u16 = undefined;
    const written = nameFromLocale(&locale, &name);
    try std.testing.expectEqualSlices(u16, L("ar-EG"), written);
    try std.testing.expectEqualStrings("ar-EG", localeFromName(written).?.tag());
}

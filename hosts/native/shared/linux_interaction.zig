const std = @import("std");
const zui = @import("zui");
const uiFont = @import("interaction_settings.zig").uiFont;

/// Null for 0 and below, which no such setting can mean.
pub fn secondsFromMilliseconds(milliseconds: i32) ?f32 {
    if (milliseconds <= 0) return null;
    return @as(f32, @floatFromInt(milliseconds)) / std.time.ms_per_s;
}

pub const CursorBlink = struct {
    blinks: ?bool = null,
    cycle_seconds: ?f32 = null,

    /// A cycle shows the caret for one half and hides it for the other.
    pub fn halfCycleSeconds(self: CursorBlink) ?f32 {
        if (self.blinks == false) return 0;
        return (self.cycle_seconds orelse return null) / 2;
    }
};

pub const KeyRepeat = struct {
    delay_seconds: f32,
    /// 0 where keys do not repeat.
    interval_seconds: f32,

    pub fn ofRate(keys_per_second: u32, delay_milliseconds: u32) KeyRepeat {
        return .{
            .delay_seconds = seconds(delay_milliseconds),
            .interval_seconds = if (keys_per_second == 0) 0 else 1 / @as(f32, @floatFromInt(keys_per_second)),
        };
    }

    pub fn ofInterval(repeats: bool, interval_milliseconds: u32, delay_milliseconds: u32) KeyRepeat {
        return .{ .delay_seconds = seconds(delay_milliseconds), .interval_seconds = if (repeats) seconds(interval_milliseconds) else 0 };
    }

    fn seconds(milliseconds: u32) f32 {
        return @as(f32, @floatFromInt(milliseconds)) / std.time.ms_per_s;
    }
};

pub fn hourCycleFromClockFormat(clock_format: []const u8) ?zui.HourCycle {
    if (std.mem.eql(u8, clock_format, "12h")) return .h12;
    if (std.mem.eql(u8, clock_format, "24h")) return .h23;
    return null;
}

/// glibc counts `first_weekday` from 1, the weekday of the date `week_origin`
/// writes as `yyyymmdd`.
pub fn firstWeekdayFromLocale(first_weekday: u8, week_origin: usize) ?zui.Weekday {
    const origin: zui.Weekday = switch (week_origin) {
        1997_11_30 => .sunday,
        1997_12_01 => .monday,
        else => return null,
    };
    if (first_weekday < 1 or first_weekday > 7) return null;
    return @enumFromInt((@intFromEnum(origin) + first_weekday - 1) % 7);
}

const units_per_point = 96.0 / 72.0;

/// A Pango font description, at the size it has before text scaling.
///
/// `"Noto Sans Semi-Bold 12 @wght=600"` -> `Noto Sans` at 16 units
pub fn uiFontFromPangoDescription(description: []const u8) ?zui.UiFont {
    var rest = std.mem.trim(u8, description, " ");
    while (lastWord(rest)) |word| {
        if (word[0] != '@' and word[0] != '#') break;
        rest = withoutLastWord(rest, word);
    }
    var size: f32 = 0;
    if (lastWord(rest)) |word| if (sizeInUnits(word)) |units| {
        size = units;
        rest = withoutLastWord(rest, word);
    };
    if (std.mem.indexOfScalar(u8, rest, ',')) |first_family_end| {
        rest = rest[0..first_family_end];
    } else while (lastWord(rest)) |word| {
        if (!isStyleWord(word)) break;
        rest = withoutLastWord(rest, word);
    }
    const family = std.mem.trim(u8, rest, " ");
    if (family.len == 0 and size == 0) return null;
    return uiFont(family, size);
}

fn lastWord(text: []const u8) ?[]const u8 {
    if (text.len == 0) return null;
    const start = if (std.mem.lastIndexOfScalar(u8, text, ' ')) |space| space + 1 else 0;
    return text[start..];
}

fn withoutLastWord(text: []const u8, word: []const u8) []const u8 {
    return std.mem.trimEnd(u8, text[0 .. text.len - word.len], " ");
}

fn sizeInUnits(word: []const u8) ?f32 {
    if (!std.ascii.isDigit(word[0])) return null;
    const in_pixels = std.mem.endsWith(u8, word, "px");
    const number = std.fmt.parseFloat(f32, if (in_pixels) word[0 .. word.len - 2] else word) catch return null;
    if (!std.math.isFinite(number) or number <= 0) return null;
    return if (in_pixels) number else number * units_per_point;
}

const style_words = [_][]const u8{
    "normal",         "roman",          "oblique",   "italic",        "smallcaps",    "thin",
    "ultralight",     "extralight",     "light",     "semilight",     "demilight",    "book",
    "regular",        "medium",         "semibold",  "demibold",      "bold",         "ultrabold",
    "extrabold",      "heavy",          "black",     "ultraheavy",    "ultrablack",   "extrablack",
    "ultracondensed", "extracondensed", "condensed", "semicondensed", "semiexpanded", "expanded",
    "extraexpanded",  "ultraexpanded",
};

fn isStyleWord(word: []const u8) bool {
    for (style_words) |style| if (equalWithoutHyphens(word, style)) return true;
    return false;
}

fn equalWithoutHyphens(word: []const u8, style: []const u8) bool {
    var matched: usize = 0;
    for (word) |character| {
        if (character == '-') continue;
        if (matched == style.len or std.ascii.toLower(character) != style[matched]) return false;
        matched += 1;
    }
    return matched == style.len;
}

const testing = std.testing;

test "milliseconds are seconds, and 0 or fewer are none" {
    try testing.expectEqual(@as(f32, 0.4), secondsFromMilliseconds(400).?);
    try testing.expectEqual(null, secondsFromMilliseconds(0));
    try testing.expectEqual(null, secondsFromMilliseconds(-1));
}

test "a blink is half the cursor's cycle, 0 when it does not blink, and none until the cycle is known" {
    try testing.expectEqual(@as(f32, 0.6), (CursorBlink{ .blinks = true, .cycle_seconds = 1.2 }).halfCycleSeconds().?);
    try testing.expectEqual(@as(f32, 0), (CursorBlink{ .blinks = false, .cycle_seconds = 1.2 }).halfCycleSeconds().?);
    try testing.expectEqual(null, (CursorBlink{ .blinks = true }).halfCycleSeconds());
    try testing.expectEqual(null, (CursorBlink{}).halfCycleSeconds());
}

test "a key repeat's rate or interval is the seconds between repeats, 0 where keys do not repeat" {
    try testing.expectEqual(KeyRepeat{ .delay_seconds = 0.6, .interval_seconds = 0.04 }, KeyRepeat.ofRate(25, 600));
    try testing.expectEqual(KeyRepeat{ .delay_seconds = 0.6, .interval_seconds = 0 }, KeyRepeat.ofRate(0, 600));
    try testing.expectEqual(KeyRepeat{ .delay_seconds = 0.25, .interval_seconds = 0.03 }, KeyRepeat.ofInterval(true, 30, 250));
    try testing.expectEqual(KeyRepeat{ .delay_seconds = 0.25, .interval_seconds = 0 }, KeyRepeat.ofInterval(false, 30, 250));
}

test "a clock format is its hour cycle" {
    try testing.expectEqual(zui.HourCycle.h12, hourCycleFromClockFormat("12h").?);
    try testing.expectEqual(zui.HourCycle.h23, hourCycleFromClockFormat("24h").?);
    try testing.expectEqual(null, hourCycleFromClockFormat("decimal"));
}

test "a locale's first weekday counts from its week's origin" {
    const sunday_origin = 1997_11_30;
    const monday_origin = 1997_12_01;
    try testing.expectEqual(zui.Weekday.sunday, firstWeekdayFromLocale(1, sunday_origin).?);
    try testing.expectEqual(zui.Weekday.monday, firstWeekdayFromLocale(2, sunday_origin).?);
    try testing.expectEqual(zui.Weekday.saturday, firstWeekdayFromLocale(7, sunday_origin).?);
    try testing.expectEqual(zui.Weekday.monday, firstWeekdayFromLocale(1, monday_origin).?);
    try testing.expectEqual(zui.Weekday.sunday, firstWeekdayFromLocale(7, monday_origin).?);
    try testing.expectEqual(null, firstWeekdayFromLocale(0, sunday_origin));
    try testing.expectEqual(null, firstWeekdayFromLocale(8, sunday_origin));
    try testing.expectEqual(null, firstWeekdayFromLocale(1, 0));
}

fn expectFont(family: []const u8, size: f32, description: []const u8) !void {
    const font = uiFontFromPangoDescription(description).?;
    try testing.expectEqualStrings(family, font.family());
    try testing.expectApproxEqAbs(size, font.size, 0.001);
}

test "a font description is its first family and its size in layout units, without its style" {
    try expectFont("Adwaita Sans", 14.667, "Adwaita Sans 11");
    try expectFont("Noto Sans", 16, "Noto Sans Semi-Bold Italic 12 @wght=600");
    try expectFont("Cantarell", 14, "Cantarell SemiBold 10.5 #tnum=1");
    try expectFont("Inter", 15, "Inter 15px");
    try expectFont("Archivo Black", 12, "Archivo Black, 9");
    try expectFont("Inter", 12, "Inter, Noto Sans Bold 9");
    try expectFont("Source Sans 3", 16, "Source Sans 3 12");
    try expectFont("Cantarell", 0, "Cantarell");
    try expectFont("", 12, "Bold 9");
    try testing.expectEqual(null, uiFontFromPangoDescription(""));
}

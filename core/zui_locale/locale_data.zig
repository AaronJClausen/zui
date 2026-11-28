const std = @import("std");
const zui = @import("zui");

/// CLDR's plural categories.
pub const Category = enum(u3) { zero, one, two, few, many, other };

pub const Weekday = enum(u3) { monday, tuesday, wednesday, thursday, friday, saturday, sunday };

/// A date's or a time's pattern: `short` writes `2026-11-28` and `14:05`,
/// `medium` adds month names and seconds.
pub const Length = enum(u1) { short, medium };

/// What a locale writes its plurals, numbers and dates with, in CLDR's
/// terms: one entry per declared locale, which formatting and every
/// capacity read. Until CLDR's tables are generated, every locale's entry
/// is `root` with its own reading direction (`forTag`), so numbers are
/// written in ASCII digits without grouping, dates as `yyyy-MM-dd`, times
/// on a 24-hour clock, and a plural message takes `one` for 1 and `other`
/// otherwise.
pub const LocaleData = struct {
    digits: [10][]const u8,
    decimal: []const u8,
    group: []const u8,
    /// Digits in the group nearest the decimal symbol; 0 groups none.
    primary_grouping: u8,
    /// Digits in each group after the first; 0 repeats `primary_grouping`.
    secondary_grouping: u8,
    minus: []const u8,
    percent_prefix: []const u8,
    percent_suffix: []const u8,
    not_a_number: []const u8,
    infinity: []const u8,
    /// CLDR's patterns, by `Length`.
    date_patterns: [2][]const u8,
    time_patterns: [2][]const u8,
    /// `{1}` is the date and `{0}` the time.
    date_time_patterns: [2][]const u8,
    months_wide: [12][]const u8,
    months_abbreviated: [12][]const u8,
    /// From Monday.
    weekdays_wide: [7][]const u8,
    weekdays_abbreviated: [7][]const u8,
    weekdays_short: [7][]const u8,
    /// Before noon, then after.
    day_periods: [2][]const u8,
    first_weekday: Weekday,
    direction: zui.ReadingDirection,
    cardinal: *const fn (i64) Category,
    ordinal: *const fn (i64) Category,
};

fn oneForOne(count: i64) Category {
    return if (count == 1) .one else .other;
}

pub const root: LocaleData = .{
    .digits = .{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" },
    .decimal = ".",
    .group = ",",
    .primary_grouping = 0,
    .secondary_grouping = 0,
    .minus = "-",
    .percent_prefix = "",
    .percent_suffix = "%",
    .not_a_number = "NaN",
    .infinity = "∞",
    .date_patterns = .{ "yyyy-MM-dd", "y MMM d" },
    .time_patterns = .{ "HH:mm", "HH:mm:ss" },
    .date_time_patterns = .{ "{1} {0}", "{1} {0}" },
    .months_wide = .{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" },
    .months_abbreviated = .{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" },
    .weekdays_wide = .{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" },
    .weekdays_abbreviated = .{ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" },
    .weekdays_short = .{ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" },
    .day_periods = .{ "AM", "PM" },
    .first_weekday = .monday,
    .direction = .left_to_right,
    .cardinal = oneForOne,
    .ordinal = oneForOne,
};

/// The entry of a declared locale.
pub fn forTag(comptime tag: []const u8) LocaleData {
    var data = root;
    data.direction = directionOf(tag);
    return data;
}

const right_to_left_languages = [_][]const u8{ "ar", "ckb", "dv", "fa", "he", "ks", "lrc", "mzn", "ps", "sd", "syr", "ug", "ur", "yi" };
const right_to_left_scripts = [_][]const u8{ "adlm", "arab", "hebr", "nkoo", "rohg", "syrc", "thaa" };

/// CLDR's character order for `tag`: its script's when it names one, its
/// language's otherwise.
pub fn directionOf(tag: []const u8) zui.ReadingDirection {
    var subtags = std.mem.tokenizeAny(u8, tag, "-_");
    const language = subtags.next() orelse return .left_to_right;
    while (subtags.next()) |subtag| {
        if (subtag.len == 4 and std.ascii.isAlphabetic(subtag[0])) return if (containsIgnoringCase(&right_to_left_scripts, subtag)) .right_to_left else .left_to_right;
    }
    return if (containsIgnoringCase(&right_to_left_languages, language)) .right_to_left else .left_to_right;
}

fn containsIgnoringCase(names: []const []const u8, wanted: []const u8) bool {
    for (names) |name| {
        if (std.ascii.eqlIgnoreCase(name, wanted)) return true;
    }
    return false;
}

const std = @import("std");
const zui = @import("zui");
const locales = @import("cldr/locales.zig");

/// CLDR's plural categories.
pub const Category = enum(u3) { zero, one, two, few, many, other };
pub const category_count = @typeInfo(Category).@"enum".fields.len;

pub const Weekday = enum(u3) { monday, tuesday, wednesday, thursday, friday, saturday, sunday };

/// A date's or a time's pattern: `short` is the locale's numeric one, as
/// `11/28/26` and `2:05 PM` in English, and `medium` adds a month's name
/// and seconds.
pub const Length = enum(u1) { short, medium };

/// By `Category`, the first of CLDR's integer samples its rules choose it
/// for; null for a category they never choose for an integer.
pub const FirstSamples = [category_count]?u32;

/// By `Category`, CLDR's integer samples, each an inclusive range.
pub const SampleRanges = [category_count][]const [2]u32;

pub const Grouping = struct {
    /// Digits in the group nearest the decimal symbol; 0 groups none.
    primary: u8,
    /// Digits in each group after the first.
    secondary: u8,
};

/// One of the day periods a pattern's `B` writes: from minute `from` of
/// the day to before `before`, or minute `from` alone when they are equal.
pub const DayPeriod = struct { from: u16, before: u16, name: []const u8 };

/// What a locale writes its plurals, numbers and dates with, generated
/// from CLDR into `cldr/`: one entry per declared locale, which formatting
/// and every capacity read.
pub const LocaleData = struct {
    /// The default numbering system's.
    digits: [10][]const u8,
    decimal: []const u8,
    group: []const u8,
    minus: []const u8,
    not_a_number: []const u8,
    infinity: []const u8,
    decimal_grouping: Grouping,
    percent_grouping: Grouping,
    /// The fewest digits before the first group symbol: with 2, Spanish
    /// writes `1234` and `12.345`.
    minimum_grouping_digits: u8,
    percent_prefix: []const u8,
    percent_suffix: []const u8,
    /// CLDR's patterns, by `Length`.
    date_patterns: [2][]const u8,
    time_patterns: [2][]const u8,
    /// `{1}` is the date and `{0}` the time.
    date_time_patterns: [2][]const u8,
    /// Stand-alone, as a calendar's title shows them.
    months_wide: [12][]const u8,
    /// As a date's pattern writes them.
    months_abbreviated: [12][]const u8,
    /// Stand-alone, from Monday.
    weekdays_wide: [7][]const u8,
    weekdays_abbreviated: [7][]const u8,
    /// Stand-alone, above a calendar's columns.
    weekdays_short: [7][]const u8,
    /// Before noon, then after.
    day_periods: [2][]const u8,
    /// Empty unless a time pattern has `B`.
    flexible_day_periods: []const DayPeriod,
    first_weekday: Weekday,
    direction: zui.ReadingDirection,
    /// Of a count's magnitude.
    cardinal: *const fn (u64) Category,
    ordinal: *const fn (u64) Category,
    cardinal_first_samples: FirstSamples,
    ordinal_first_samples: FirstSamples,
};

/// CLDR's root, which no tag falls back to.
pub const root = forTag("und");

/// The data of a declared locale: its own table, or the nearest of its
/// parents' that CLDR has, so `fr-CA` has its own and `fr-BE` `fr`'s.
pub fn forTag(comptime tag: []const u8) LocaleData {
    return locales.table(comptime tableIndex(tag)).data;
}

/// The index in `locales.tags` of `tag`'s data.
pub fn tableIndex(comptime tag: []const u8) usize {
    const index = comptime nearestTableIndex(tag);
    return index orelse @compileError("zui_locale: CLDR has no data for the locale " ++ tag);
}

fn nearestTableIndex(tag: []const u8) ?usize {
    @setEvalBranchQuota(100_000);
    var candidate = tag;
    while (true) {
        if (indexIgnoringCase(&locales.tags, candidate)) |index| return index;
        candidate = parentOf(candidate) orelse return null;
    }
}

fn parentOf(tag: []const u8) ?[]const u8 {
    for (locales.parents) |pair| {
        if (tagsEqual(pair[0], tag)) return if (std.mem.eql(u8, pair[1], "und")) null else pair[1];
    }
    const dash = std.mem.lastIndexOfAny(u8, tag, "-_") orelse return null;
    const parent = tag[0..dash];
    const last = tag[dash + 1 ..];
    const names_a_script = last.len == 4 and std.ascii.isAlphabetic(last[0]);
    if (names_a_script and std.mem.indexOfAny(u8, parent, "-_") == null) {
        for (locales.likely_scripts) |pair| {
            if (tagsEqual(pair[0], parent)) return if (tagsEqual(pair[1], last)) parent else null;
        }
        return null;
    }
    return parent;
}

fn indexIgnoringCase(tags: []const []const u8, wanted: []const u8) ?usize {
    for (tags, 0..) |tag, index| {
        if (tagsEqual(tag, wanted)) return index;
    }
    return null;
}

fn tagsEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |mine, theirs| {
        const normalized_mine = if (mine == '_') '-' else std.ascii.toLower(mine);
        const normalized_theirs = if (theirs == '_') '-' else std.ascii.toLower(theirs);
        if (normalized_mine != normalized_theirs) return false;
    }
    return true;
}

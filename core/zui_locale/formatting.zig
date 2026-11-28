const std = @import("std");
const locale_data = @import("locale_data.zig");
const LocaleData = locale_data.LocaleData;
const Grouping = locale_data.Grouping;

/// A day of the Gregorian calendar, years 1 to 9999.
pub const Date = struct { year: u16, month: u8, day: u8 };
pub const Time = struct { hour: u8, minute: u8, second: u8 = 0 };
/// No time zone: the application converts first.
pub const DateTime = struct { date: Date, time: Time };

/// The most integer digits a `number` or a `percent` writes.
pub const max_integer_digits = 15;
pub const max_fraction_digits = 6;

/// Bytes written into a fixed buffer; what does not fit is left out.
pub const Output = struct {
    buffer: []u8,
    len: usize = 0,

    pub fn write(self: *Output, bytes: []const u8) void {
        if (bytes.len == 1 and self.len < self.buffer.len) {
            self.buffer[self.len] = bytes[0];
            self.len += 1;
            return;
        }
        const fitting = @min(bytes.len, self.buffer.len - self.len);
        @memcpy(self.buffer[self.len..][0..fitting], bytes[0..fitting]);
        self.len += fitting;
    }

    /// For bytes that may lie in `buffer` at or after where they go.
    pub fn writeForwards(self: *Output, bytes: []const u8) void {
        const fitting = @min(bytes.len, self.buffer.len - self.len);
        std.mem.copyForwards(u8, self.buffer[self.len..][0..fitting], bytes[0..fitting]);
        self.len += fitting;
    }

    pub fn writeDecimal(self: *Output, value: usize) void {
        var digits: [20]u8 = undefined;
        var count: usize = 0;
        var rest = value;
        while (rest != 0 or count == 0) : (count += 1) {
            digits[digits.len - 1 - count] = '0' + @as(u8, @intCast(rest % 10));
            rest /= 10;
        }
        self.write(digits[digits.len - count ..]);
    }

    pub fn written(self: *const Output) []const u8 {
        return self.buffer[0..self.len];
    }
};

const ungrouped: Grouping = .{ .primary = 0, .secondary = 0 };

fn separatesGroupAt(grouping: Grouping, digits_to_the_right: usize) bool {
    if (digits_to_the_right < grouping.primary) return false;
    return (digits_to_the_right - grouping.primary) % grouping.secondary == 0;
}

fn writeDigits(out: *Output, data: *const LocaleData, magnitude: u128, minimum_digits: usize, grouping: Grouping) void {
    var reversed: [40]u8 = undefined;
    var count: usize = 0;
    var rest = magnitude;
    // A division of 128 bits is a call; one of 64 is a multiplication.
    while (rest > std.math.maxInt(u64)) : (count += 1) {
        reversed[count] = @intCast(rest % 10);
        rest /= 10;
    }
    var narrow: u64 = @intCast(rest);
    while (count < reversed.len and (narrow != 0 or count < @max(minimum_digits, 1))) : (count += 1) {
        reversed[count] = @intCast(narrow % 10);
        narrow /= 10;
    }
    const grouped = grouping.primary != 0 and count >= @as(usize, grouping.primary) + data.minimum_grouping_digits;
    var remaining = count;
    while (remaining > 0) {
        remaining -= 1;
        out.write(data.digits[reversed[remaining]]);
        if (grouped and remaining > 0 and separatesGroupAt(grouping, remaining)) out.write(data.group);
    }
}

pub fn writeInt(out: *Output, data: *const LocaleData, value: i64) void {
    if (value < 0) out.write(data.minus);
    writeDigits(out, data, @abs(value), 1, data.decimal_grouping);
}

/// A number as it is written: its value times ten to its fraction digits,
/// rounded half to even, or one of the values that have no digits.
pub const Decimal = struct {
    negative: bool = false,
    form: enum { finite, not_a_number, infinite } = .finite,
    scaled: u128 = 0,
};

pub const DecimalOf = struct { decimal: Decimal, out_of_range: bool };

fn powerOfTen(exponent: usize) u128 {
    var power: u128 = 1;
    for (0..exponent) |_| power *= 10;
    return power;
}

fn roundHalfToEven(value: f64) f64 {
    const floor = @floor(value);
    const above = value - floor;
    if (above > 0.5) return floor + 1;
    if (above < 0.5) return floor;
    return if (@mod(floor, 2) == 0) floor else floor + 1;
}

/// `value`, an integer or a float, written with `fraction_digits`, or as
/// a percentage when `per_hundred`; past 15 integer digits it is the
/// largest value of 15 digits.
pub fn decimalOf(value: anytype, fraction_digits: u3, per_hundred: bool) DecimalOf {
    const shift = @as(usize, fraction_digits) + @as(usize, if (per_hundred) 2 else 0);
    const limit = powerOfTen(max_integer_digits + @as(usize, fraction_digits)) - 1;
    switch (@typeInfo(@TypeOf(value))) {
        .int, .comptime_int => {
            const wide: i129 = value;
            const product = @mulWithOverflow(@as(u128, @intCast(@abs(wide))), powerOfTen(shift));
            const scaled: u128 = if (product[1] != 0) std.math.maxInt(u128) else product[0];
            return .{
                .decimal = .{ .negative = wide < 0, .scaled = @min(scaled, limit) },
                .out_of_range = scaled > limit,
            };
        },
        .float, .comptime_float => {
            const float: f64 = if (@TypeOf(value) == comptime_float) value else @floatCast(value);
            if (std.math.isNan(float)) return .{ .decimal = .{ .form = .not_a_number }, .out_of_range = true };
            if (std.math.isInf(float)) return .{ .decimal = .{ .form = .infinite, .negative = float < 0 }, .out_of_range = true };
            const shifted = roundHalfToEven(@abs(float) * std.math.pow(f64, 10, @floatFromInt(shift)));
            const out_of_range = !(shifted <= @as(f64, @floatFromInt(limit)));
            return .{
                .decimal = .{ .negative = float < 0, .scaled = if (out_of_range) limit else @intFromFloat(shifted) },
                .out_of_range = out_of_range,
            };
        },
        else => @compileError("zui_locale: a number is an integer or a float, got " ++ @typeName(@TypeOf(value))),
    }
}

pub fn writeNumber(out: *Output, data: *const LocaleData, decimal: Decimal, fraction_digits: u3) void {
    writeDecimalBetween(out, data, decimal, fraction_digits, data.decimal_grouping, "", "");
}

pub fn writePercent(out: *Output, data: *const LocaleData, decimal: Decimal, fraction_digits: u3) void {
    writeDecimalBetween(out, data, decimal, fraction_digits, data.percent_grouping, data.percent_prefix, data.percent_suffix);
}

fn writeDecimalBetween(out: *Output, data: *const LocaleData, decimal: Decimal, fraction_digits: u3, grouping: Grouping, prefix: []const u8, suffix: []const u8) void {
    switch (decimal.form) {
        .not_a_number => return out.write(data.not_a_number),
        .infinite => if (decimal.negative) out.write(data.minus),
        .finite => if (decimal.negative and decimal.scaled != 0) out.write(data.minus),
    }
    out.write(prefix);
    if (decimal.form == .infinite) {
        out.write(data.infinity);
    } else {
        const fraction_scale = powerOfTen(fraction_digits);
        writeDigits(out, data, decimal.scaled / fraction_scale, 1, grouping);
        if (fraction_digits > 0) {
            out.write(data.decimal);
            writeDigits(out, data, decimal.scaled % fraction_scale, fraction_digits, ungrouped);
        }
    }
    out.write(suffix);
}

pub fn daysInMonth(year: u16, month: u8) u8 {
    return switch (month) {
        2 => if ((year % 4 == 0 and year % 100 != 0) or year % 400 == 0) 29 else 28,
        4, 6, 9, 11 => 30,
        else => 31,
    };
}

pub const Clamped = struct { date: Date, out_of_range: bool };

/// The nearest date of years 1 to 9999.
pub fn clampDate(date: Date) Clamped {
    var clamped = date;
    clamped.year = std.math.clamp(date.year, 1, 9999);
    clamped.month = std.math.clamp(date.month, 1, 12);
    clamped.day = std.math.clamp(date.day, 1, daysInMonth(clamped.year, clamped.month));
    return .{ .date = clamped, .out_of_range = !std.meta.eql(clamped, date) };
}

pub const ClampedTime = struct { time: Time, out_of_range: bool };

pub fn clampTime(time: Time) ClampedTime {
    const clamped: Time = .{ .hour = @min(time.hour, 23), .minute = @min(time.minute, 59), .second = @min(time.second, 59) };
    return .{ .time = clamped, .out_of_range = !std.meta.eql(clamped, time) };
}

/// Monday is 0.
pub fn weekdayOf(date: Date) usize {
    const year = @as(i64, date.year) - @intFromBool(date.month <= 2);
    const era = @divFloor(year, 400);
    const year_of_era = year - era * 400;
    const month_from_march: i64 = @mod(@as(i64, date.month) + 9, 12);
    const day_of_year = @divFloor(153 * month_from_march + 2, 5) + date.day - 1;
    const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
    const days_since_1970 = era * 146097 + day_of_era - 719468;
    return @intCast(@mod(days_since_1970 + 3, 7));
}

const PatternToken = union(enum) {
    literal: []const u8,
    field: struct { letter: u8, count: usize, text: []const u8 },
};

/// A CLDR date or time pattern's fields and literal text.
const PatternTokens = struct {
    pattern: []const u8,
    index: usize = 0,
    quoted: bool = false,

    fn next(self: *PatternTokens) ?PatternToken {
        const pattern = self.pattern;
        while (self.index < pattern.len) {
            const start = self.index;
            if (pattern[start] == '\'') {
                if (start + 1 < pattern.len and pattern[start + 1] == '\'') {
                    self.index += 2;
                    return .{ .literal = pattern[start..][0..1] };
                }
                self.quoted = !self.quoted;
                self.index += 1;
                continue;
            }
            if (self.quoted) {
                const end = std.mem.indexOfScalarPos(u8, pattern, start, '\'') orelse pattern.len;
                self.index = end;
                return .{ .literal = pattern[start..end] };
            }
            if (std.ascii.isAlphabetic(pattern[start])) {
                var end = start;
                while (end < pattern.len and pattern[end] == pattern[start]) end += 1;
                self.index = end;
                return .{ .field = .{ .letter = pattern[start], .count = end - start, .text = pattern[start..end] } };
            }
            var end = start;
            while (end < pattern.len and pattern[end] != '\'' and !std.ascii.isAlphabetic(pattern[end])) end += 1;
            self.index = end;
            return .{ .literal = pattern[start..end] };
        }
        return null;
    }
};

pub fn writeDatePattern(out: *Output, data: *const LocaleData, pattern: []const u8, date: ?Date, time: ?Time) void {
    var tokens: PatternTokens = .{ .pattern = pattern };
    while (tokens.next()) |token| switch (token) {
        .literal => |literal| out.write(literal),
        .field => |field| writeField(out, data, field.letter, field.count, field.text, date, time),
    };
}

fn writeField(out: *Output, data: *const LocaleData, letter: u8, count: usize, text: []const u8, date: ?Date, time: ?Time) void {
    switch (letter) {
        'y', 'M', 'L', 'd', 'E' => {
            const day = date orelse return;
            switch (letter) {
                'y' => if (count == 2) writeDigits(out, data, day.year % 100, 2, ungrouped) else writeDigits(out, data, day.year, count, ungrouped),
                'M', 'L' => switch (count) {
                    1, 2 => writeDigits(out, data, day.month, count, ungrouped),
                    4 => out.write(data.months_wide[day.month - 1]),
                    else => out.write(data.months_abbreviated[day.month - 1]),
                },
                'd' => writeDigits(out, data, day.day, count, ungrouped),
                'E' => switch (count) {
                    1, 2, 3 => out.write(data.weekdays_abbreviated[weekdayOf(day)]),
                    4 => out.write(data.weekdays_wide[weekdayOf(day)]),
                    else => out.write(data.weekdays_short[weekdayOf(day)]),
                },
                else => unreachable,
            }
        },
        'H', 'k', 'h', 'K', 'm', 's', 'a', 'B' => {
            const clock = time orelse return;
            switch (letter) {
                'H' => writeDigits(out, data, clock.hour, count, ungrouped),
                'k' => writeDigits(out, data, if (clock.hour == 0) 24 else clock.hour, count, ungrouped),
                'h' => writeDigits(out, data, if (clock.hour % 12 == 0) 12 else clock.hour % 12, count, ungrouped),
                'K' => writeDigits(out, data, clock.hour % 12, count, ungrouped),
                'm' => writeDigits(out, data, clock.minute, count, ungrouped),
                's' => writeDigits(out, data, clock.second, count, ungrouped),
                'a' => out.write(data.day_periods[@intFromBool(clock.hour >= 12)]),
                'B' => out.write(flexibleDayPeriod(data, clock)),
                else => unreachable,
            }
        },
        else => out.write(text),
    }
}

/// A period of the day as `B` writes it: one named for the minute alone,
/// such as midnight, at that minute's start, or the period the minute is in.
fn flexibleDayPeriod(data: *const LocaleData, clock: Time) []const u8 {
    const minute = @as(u16, clock.hour) * 60 + clock.minute;
    for (data.flexible_day_periods) |period| {
        if (period.from == period.before and period.from == minute and clock.second == 0) return period.name;
    }
    for (data.flexible_day_periods) |period| {
        if (period.from <= minute and minute < period.before) return period.name;
    }
    return data.day_periods[@intFromBool(clock.hour >= 12)];
}

/// Writes `join`, a CLDR pattern whose `{1}` is `date_pattern` and whose
/// `{0}` is `time_pattern`.
pub fn writeDateTimePattern(out: *Output, data: *const LocaleData, join: []const u8, date_pattern: []const u8, time_pattern: []const u8, date_time: DateTime) void {
    var parts: JoinParts = .{ .join = join };
    while (parts.next()) |part| switch (part) {
        .literal => |literal| out.write(literal),
        .date => writeDatePattern(out, data, date_pattern, date_time.date, null),
        .time => writeDatePattern(out, data, time_pattern, null, date_time.time),
    };
}

const JoinPart = union(enum) { literal: []const u8, date, time };

const JoinParts = struct {
    join: []const u8,
    index: usize = 0,
    quoted: bool = false,

    fn next(self: *JoinParts) ?JoinPart {
        const join = self.join;
        while (self.index < join.len) {
            const start = self.index;
            if (join[start] == '\'') {
                if (start + 1 < join.len and join[start + 1] == '\'') {
                    self.index += 2;
                    return .{ .literal = join[start..][0..1] };
                }
                self.quoted = !self.quoted;
                self.index += 1;
                continue;
            }
            if (!self.quoted and std.mem.startsWith(u8, join[start..], "{0}")) {
                self.index += 3;
                return .time;
            }
            if (!self.quoted and std.mem.startsWith(u8, join[start..], "{1}")) {
                self.index += 3;
                return .date;
            }
            var end = start + 1;
            while (end < join.len and join[end] != '\'' and (self.quoted or join[end] != '{')) end += 1;
            self.index = end;
            return .{ .literal = join[start..end] };
        }
        return null;
    }
};

fn longest(names: []const []const u8) usize {
    var most: usize = 0;
    for (names) |name| most = @max(most, name.len);
    return most;
}

fn longestDayPeriod(periods: []const locale_data.DayPeriod) usize {
    var most: usize = 0;
    for (periods) |period| most = @max(most, period.name.len);
    return most;
}

fn fieldCapacity(data: *const LocaleData, letter: u8, count: usize) usize {
    const digit = longest(&data.digits);
    return switch (letter) {
        'y' => digit * if (count == 2) 2 else @max(count, 4),
        'M', 'L' => switch (count) {
            1, 2 => digit * 2,
            4 => longest(&data.months_wide),
            else => longest(&data.months_abbreviated),
        },
        'E' => switch (count) {
            1, 2, 3 => longest(&data.weekdays_abbreviated),
            4 => longest(&data.weekdays_wide),
            else => longest(&data.weekdays_short),
        },
        'd', 'H', 'k', 'h', 'K', 'm', 's' => digit * @max(count, 2),
        'a' => longest(&data.day_periods),
        'B' => @max(longest(&data.day_periods), longestDayPeriod(data.flexible_day_periods)),
        else => count,
    };
}

pub fn datePatternCapacity(data: *const LocaleData, pattern: []const u8) usize {
    var total: usize = 0;
    var tokens: PatternTokens = .{ .pattern = pattern };
    while (tokens.next()) |token| total += switch (token) {
        .literal => |literal| literal.len,
        .field => |field| fieldCapacity(data, field.letter, field.count),
    };
    return total;
}

pub fn dateTimePatternCapacity(data: *const LocaleData, join: []const u8, date_pattern: []const u8, time_pattern: []const u8) usize {
    var total: usize = 0;
    var parts: JoinParts = .{ .join = join };
    while (parts.next()) |part| total += switch (part) {
        .literal => |literal| literal.len,
        .date => datePatternCapacity(data, date_pattern),
        .time => datePatternCapacity(data, time_pattern),
    };
    return total;
}

const Measured = struct {
    buffer: [256]u8 = undefined,
    out: Output = undefined,

    fn begin(self: *Measured) *Output {
        self.out = .{ .buffer = &self.buffer };
        return &self.out;
    }
};

/// The longest result of each placeholder in one locale, but `text`'s,
/// which its option gives.
pub const Capacities = struct {
    int: usize,
    number: [max_fraction_digits + 1]usize,
    percent: [max_fraction_digits + 1]usize,
    date: [2]usize,
    time: [2]usize,
    date_time: [2]usize,

    pub fn of(data: *const LocaleData) Capacities {
        var capacities: Capacities = undefined;
        var measured: Measured = .{};
        writeInt(measured.begin(), data, std.math.minInt(i64));
        capacities.int = measured.out.len;
        for (0..max_fraction_digits + 1) |fraction_digits| {
            const digits: u3 = @intCast(fraction_digits);
            const lowest: Decimal = .{ .negative = true, .scaled = powerOfTen(max_integer_digits + fraction_digits) - 1 };
            const special = @max(data.not_a_number.len, data.minus.len + data.infinity.len);
            writeNumber(measured.begin(), data, lowest, digits);
            capacities.number[fraction_digits] = @max(special, measured.out.len);
            writePercent(measured.begin(), data, lowest, digits);
            capacities.percent[fraction_digits] = @max(special + data.percent_prefix.len + data.percent_suffix.len, measured.out.len);
        }
        for (0..2) |length| {
            capacities.date[length] = datePatternCapacity(data, data.date_patterns[length]);
            capacities.time[length] = datePatternCapacity(data, data.time_patterns[length]);
            capacities.date_time[length] = dateTimePatternCapacity(data, data.date_time_patterns[length], data.date_patterns[length], data.time_patterns[length]);
        }
        return capacities;
    }

    /// The larger of each.
    pub fn atLeast(self: Capacities, other: Capacities) Capacities {
        var most = self;
        most.int = @max(self.int, other.int);
        for (&most.number, other.number) |*mine, theirs| mine.* = @max(mine.*, theirs);
        for (&most.percent, other.percent) |*mine, theirs| mine.* = @max(mine.*, theirs);
        for (&most.date, other.date) |*mine, theirs| mine.* = @max(mine.*, theirs);
        for (&most.time, other.time) |*mine, theirs| mine.* = @max(mine.*, theirs);
        for (&most.date_time, other.date_time) |*mine, theirs| mine.* = @max(mine.*, theirs);
        return most;
    }
};

const std = @import("std");
const zui_widgets_data = @import("zui_widgets_data.zig");
const Date = zui_widgets_data.Date;
const Time = zui_widgets_data.Time;

const seconds_in_day = std.time.s_per_day;

/// The rules of one time zone, as the host's database has them: plain data that
/// a frame reads without the host.
///
/// ```zig
/// for (ui.source(.zones).items()) |*reply| if (reply.timeZone()) |answered| {
///     app.zone = zui_widgets_data.TimeZone.fromTzif(answered.tzif) catch .utc;
/// };
/// const arrival = app.zone.localAt(app.arrives_at_unix_seconds);
/// ```
pub const TimeZone = struct {
    /// Seconds since 1970 in UTC, in ascending order.
    change_instants: [change_capacity]i64 = undefined,
    offsets_after_change: [change_capacity]i32 = undefined,
    change_count: u16 = 0,
    /// Seconds east of UTC until the first change kept.
    first_offset: i32 = 0,
    /// What holds after the last change.
    rule: ?YearlyRule = null,
    /// The oldest changes, for which there was no room.
    left_out_changes: u32 = 0,

    pub const change_capacity = 256;
    pub const utc: TimeZone = .{};

    /// ```zig
    /// const kathmandu: zui_widgets_data.TimeZone = .fixed(5 * 3600 + 45 * 60);
    /// ```
    pub fn fixed(offset_seconds: i32) TimeZone {
        return .{ .first_offset = offset_seconds };
    }

    /// A rule in the form of POSIX's `TZ`, or null when it is not one.
    ///
    /// ```zig
    /// const new_york = zui_widgets_data.TimeZone.fromPosix("EST5EDT,M3.2.0,M11.1.0").?;
    /// ```
    pub fn fromPosix(text: []const u8) ?TimeZone {
        const rule = YearlyRule.parse(text) orelse return null;
        return .{ .first_offset = rule.standard_offset, .rule = rule };
    }

    /// Reads a TZif file (RFC 9636). A file that counts leap seconds is refused.
    pub fn fromTzif(bytes: []const u8) error{InvalidTzif}!TimeZone {
        var reader: ByteReader = .{ .bytes = bytes };
        const first = try TzifHeader.read(&reader);
        if (first.version == 0) return readBlock(&reader, first, i32);
        try reader.skip(first.blockLength(@sizeOf(i32)));
        const second = try TzifHeader.read(&reader);
        if (second.version < '2') return error.InvalidTzif;
        var zone = try readBlock(&reader, second, i64);
        if (!std.mem.eql(u8, try reader.take(1), "\n")) return error.InvalidTzif;
        const footer_len = std.mem.indexOfScalar(u8, reader.rest(), '\n') orelse return error.InvalidTzif;
        const footer = try reader.take(footer_len);
        if (footer.len > 0) zone.rule = YearlyRule.parse(footer) orelse return error.InvalidTzif;
        return zone;
    }

    fn readBlock(reader: *ByteReader, header: TzifHeader, comptime Instant: type) error{InvalidTzif}!TimeZone {
        if (header.leap_second_count != 0 or header.type_count == 0 or header.type_count > 256) return error.InvalidTzif;
        const instants = try reader.take(header.change_count * @sizeOf(Instant));
        const types_after_change = try reader.take(header.change_count);
        const types = try reader.take(header.type_count * local_time_type_length);
        try reader.skip(header.designation_length + header.standard_indicator_count + header.utc_indicator_count);

        var zone: TimeZone = .{ .first_offset = try offsetOfType(types, 0) };
        const left_out = header.change_count -| change_capacity;
        zone.left_out_changes = @intCast(left_out);
        var previous: ?i64 = null;
        for (types_after_change, 0..) |type_index, index| {
            const instant = std.mem.readInt(Instant, instants[index * @sizeOf(Instant) ..][0..@sizeOf(Instant)], .big);
            if (previous) |before| if (instant <= before) return error.InvalidTzif;
            previous = instant;
            const offset = try offsetOfType(types, type_index);
            if (index < left_out) {
                zone.first_offset = offset;
                continue;
            }
            zone.change_instants[index - left_out] = instant;
            zone.offsets_after_change[index - left_out] = offset;
        }
        zone.change_count = @intCast(header.change_count - left_out);
        return zone;
    }

    const local_time_type_length = 6;
    const greatest_offset = 26 * std.time.s_per_hour;

    fn offsetOfType(types: []const u8, index: usize) error{InvalidTzif}!i32 {
        const start = index * local_time_type_length;
        if (start + local_time_type_length > types.len) return error.InvalidTzif;
        const offset = std.mem.readInt(i32, types[start..][0..4], .big);
        if (offset <= -greatest_offset or offset >= greatest_offset) return error.InvalidTzif;
        return offset;
    }

    /// Seconds east of UTC at `instant`, seconds since 1970 in UTC.
    pub fn offsetAt(zone: *const TimeZone, instant: i64) i32 {
        const changes_before = std.sort.upperBound(i64, zone.change_instants[0..zone.change_count], instant, orderOfInstants);
        if (changes_before == zone.change_count) if (zone.rule) |*rule| return rule.offsetAt(instant);
        return if (changes_before == 0) zone.first_offset else zone.offsets_after_change[changes_before - 1];
    }

    fn orderOfInstants(instant: i64, change: i64) std.math.Order {
        return std.math.order(instant, change);
    }

    /// The date and time a clock in the zone shows at `instant`, seconds since
    /// 1970 in UTC.
    pub fn localAt(zone: *const TimeZone, instant: i64) LocalTime {
        const offset = zone.offsetAt(instant);
        const local = instant + offset;
        return .{
            .date = .fromDayNumber(@divFloor(local, seconds_in_day)),
            .time = .fromMinutes(@intCast(@divFloor(@mod(local, seconds_in_day), 60))),
            .offset_seconds = offset,
        };
    }

    /// The instant a clock in the zone shows `date` and `time`, in seconds since
    /// 1970 in UTC. A time shown twice, as clocks go back, is the first. A time
    /// skipped, as they go forward, is taken as if they had not yet moved, so
    /// 02:30 is the instant shown as 03:30.
    pub fn instantOf(zone: *const TimeZone, date: Date, time: Time) i64 {
        const local = date.dayNumber() * seconds_in_day + @as(i64, time.minutesOfDay()) * 60;
        const offset_a_day_before = zone.offsetAt(local - seconds_in_day);
        const offset_a_day_after = zone.offsetAt(local + seconds_in_day);
        const by_offset_before = local - offset_a_day_before;
        if (zone.offsetAt(by_offset_before) == offset_a_day_before) return by_offset_before;
        const by_offset_after = local - offset_a_day_after;
        if (zone.offsetAt(by_offset_after) == offset_a_day_after) return by_offset_after;
        return by_offset_before;
    }
};

pub const LocalTime = struct {
    date: Date,
    time: Time,
    /// East of UTC.
    offset_seconds: i32,
};

const ByteReader = struct {
    bytes: []const u8,
    position: usize = 0,

    fn rest(reader: *const ByteReader) []const u8 {
        return reader.bytes[reader.position..];
    }

    fn take(reader: *ByteReader, count: usize) error{InvalidTzif}![]const u8 {
        if (count > reader.rest().len) return error.InvalidTzif;
        defer reader.position += count;
        return reader.rest()[0..count];
    }

    fn skip(reader: *ByteReader, count: usize) error{InvalidTzif}!void {
        _ = try reader.take(count);
    }
};

const TzifHeader = struct {
    version: u8,
    utc_indicator_count: usize,
    standard_indicator_count: usize,
    leap_second_count: usize,
    change_count: usize,
    type_count: usize,
    designation_length: usize,

    const magic = "TZif";
    const reserved_length = 15;
    /// Keeps every sum of lengths within a 32-bit `usize`.
    const greatest_count = 1 << 20;

    fn read(reader: *ByteReader) error{InvalidTzif}!TzifHeader {
        if (!std.mem.eql(u8, try reader.take(magic.len), magic)) return error.InvalidTzif;
        const version = (try reader.take(1))[0];
        try reader.skip(reserved_length);
        var counts: [6]usize = undefined;
        for (&counts) |*count| {
            count.* = std.mem.readInt(u32, (try reader.take(4))[0..4], .big);
            if (count.* > greatest_count) return error.InvalidTzif;
        }
        return .{
            .version = version,
            .utc_indicator_count = counts[0],
            .standard_indicator_count = counts[1],
            .leap_second_count = counts[2],
            .change_count = counts[3],
            .type_count = counts[4],
            .designation_length = counts[5],
        };
    }

    fn blockLength(header: TzifHeader, instant_length: usize) usize {
        return header.change_count * (instant_length + 1) +
            header.type_count * TimeZone.local_time_type_length +
            header.designation_length +
            header.leap_second_count * (instant_length + 4) +
            header.standard_indicator_count + header.utc_indicator_count;
    }
};

/// An offset for the whole year, or two that change on the same days each year.
pub const YearlyRule = struct {
    /// Seconds east of UTC.
    standard_offset: i32,
    summer: ?Summer = null,

    pub const Summer = struct {
        /// Seconds east of UTC.
        offset: i32,
        starts: DayInYear,
        ends: DayInYear,
    };

    pub const DayInYear = struct {
        day: union(enum) {
            /// From 1 to 365, never counting 29 February.
            julian: u16,
            /// From 0 to 365, counting it.
            from_new_year: u16,
            weekday_of_month: struct {
                month: u8,
                /// 5 is the month's last.
                week: u8,
                /// 0 is Sunday.
                weekday: u8,
            },
        },
        /// Seconds past local midnight, which may reach into another day.
        seconds: i32 = 2 * std.time.s_per_hour,

        fn localSeconds(change: DayInYear, year: i32) i64 {
            const new_year = (Date{ .year = year, .month = 1, .day = 1 }).dayNumber();
            const day_number = switch (change.day) {
                .julian => |day| new_year + day - 1 + @intFromBool(Date.isLeapYear(year) and day >= 60),
                .from_new_year => |day| new_year + day,
                .weekday_of_month => |rule| day: {
                    const first = (Date{ .year = year, .month = rule.month, .day = 1 }).dayNumber();
                    const thursday_from_sunday = 4;
                    const weekday_of_first = @mod(first + thursday_from_sunday, 7);
                    const day_in_month = @mod(rule.weekday - weekday_of_first, 7) + 7 * (@as(i64, rule.week) - 1);
                    break :day first + if (day_in_month >= Date.daysInMonth(year, rule.month)) day_in_month - 7 else day_in_month;
                },
            };
            return day_number * seconds_in_day + change.seconds;
        }
    };

    pub fn offsetAt(rule: *const YearlyRule, instant: i64) i32 {
        const summer = rule.summer orelse return rule.standard_offset;
        const year = Date.fromDayNumber(@divFloor(instant + rule.standard_offset, seconds_in_day)).year;
        var latest_change: i64 = std.math.minInt(i64);
        var offset = rule.standard_offset;
        for ([_]i32{ year -| 1, year, year +| 1 }) |near_year| {
            const ends = summer.ends.localSeconds(near_year) - summer.offset;
            if (ends <= instant and ends > latest_change) {
                latest_change = ends;
                offset = rule.standard_offset;
            }
            // A summer that starts as the last one ends lasts all year.
            const starts = summer.starts.localSeconds(near_year) - rule.standard_offset;
            if (starts <= instant and starts >= latest_change) {
                latest_change = starts;
                offset = summer.offset;
            }
        }
        return offset;
    }

    pub fn parse(text: []const u8) ?YearlyRule {
        var parser: Parser = .{ .text = text };
        parser.designation() orelse return null;
        const standard_offset = -(parser.clockTime(24) orelse return null);
        if (parser.atEnd()) return .{ .standard_offset = standard_offset };
        parser.designation() orelse return null;
        const summer_offset = if (parser.nextIs(',')) standard_offset + std.time.s_per_hour else -(parser.clockTime(24) orelse return null);
        const starts = parser.dayInYear() orelse return null;
        const ends = parser.dayInYear() orelse return null;
        if (!parser.atEnd()) return null;
        return .{ .standard_offset = standard_offset, .summer = .{ .offset = summer_offset, .starts = starts, .ends = ends } };
    }

    const Parser = struct {
        text: []const u8,
        position: usize = 0,

        fn atEnd(parser: *const Parser) bool {
            return parser.position == parser.text.len;
        }

        fn nextIs(parser: *const Parser, byte: u8) bool {
            return !parser.atEnd() and parser.text[parser.position] == byte;
        }

        fn takeByte(parser: *Parser, byte: u8) bool {
            if (!parser.nextIs(byte)) return false;
            parser.position += 1;
            return true;
        }

        fn designation(parser: *Parser) ?void {
            if (parser.takeByte('<')) {
                parser.position = (std.mem.indexOfScalarPos(u8, parser.text, parser.position, '>') orelse return null) + 1;
                return;
            }
            const start = parser.position;
            while (!parser.atEnd() and std.ascii.isAlphabetic(parser.text[parser.position])) parser.position += 1;
            if (parser.position - start < 3) return null;
        }

        fn number(parser: *Parser, least: u16, most: u16) ?u16 {
            const start = parser.position;
            while (!parser.atEnd() and std.ascii.isDigit(parser.text[parser.position])) parser.position += 1;
            const value = std.fmt.parseInt(u16, parser.text[start..parser.position], 10) catch return null;
            return if (value >= least and value <= most) value else null;
        }

        /// "[+-]hh[:mm[:ss]]", in seconds.
        fn clockTime(parser: *Parser, most_hours: u16) ?i32 {
            const negative = parser.takeByte('-');
            if (!negative) _ = parser.takeByte('+');
            var seconds = @as(i32, parser.number(0, most_hours) orelse return null) * std.time.s_per_hour;
            if (parser.takeByte(':')) {
                seconds += @as(i32, parser.number(0, 59) orelse return null) * 60;
                if (parser.takeByte(':')) seconds += parser.number(0, 59) orelse return null;
            }
            return if (negative) -seconds else seconds;
        }

        fn dayInYear(parser: *Parser) ?DayInYear {
            if (!parser.takeByte(',')) return null;
            var change: DayInYear = .{ .day = undefined };
            if (parser.takeByte('M')) {
                const month = parser.number(1, 12) orelse return null;
                if (!parser.takeByte('.')) return null;
                const week = parser.number(1, 5) orelse return null;
                if (!parser.takeByte('.')) return null;
                const weekday = parser.number(0, 6) orelse return null;
                change.day = .{ .weekday_of_month = .{ .month = @intCast(month), .week = @intCast(week), .weekday = @intCast(weekday) } };
            } else if (parser.takeByte('J')) {
                change.day = .{ .julian = parser.number(1, 365) orelse return null };
            } else {
                change.day = .{ .from_new_year = parser.number(0, 365) orelse return null };
            }
            if (parser.takeByte('/')) change.seconds = parser.clockTime(167) orelse return null;
            return change;
        }
    };
};

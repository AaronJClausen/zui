const std = @import("std");
const zui_widgets_data = @import("zui_widgets_data.zig");

const testing = std.testing;
const Date = zui_widgets_data.Date;
const Time = zui_widgets_data.Time;
const TimeZone = zui_widgets_data.TimeZone;

const hour = std.time.s_per_hour;

fn instantUtc(year: i32, month: u8, day: u8, hour_of_day: u8, minute: u8) i64 {
    return TimeZone.utc.instantOf(.{ .year = year, .month = month, .day = day }, .{ .hour = hour_of_day, .minute = minute });
}

const Change = struct { at: i64, type_index: u8 };

const TzifParts = struct {
    version: u8 = '2',
    offsets: []const i32,
    changes: []const Change = &.{},
    leap_seconds: u32 = 0,
    footer: []const u8 = "",
};

fn writeTzif(writer: *std.Io.Writer, parts: TzifParts) !void {
    try writeTzifBlock(writer, parts, i32);
    if (parts.version == 0) return;
    try writeTzifBlock(writer, parts, i64);
    try writer.print("\n{s}\n", .{parts.footer});
}

fn writeTzifBlock(writer: *std.Io.Writer, parts: TzifParts, comptime Instant: type) !void {
    const designations = "LMT\x00";
    try writer.writeAll("TZif");
    try writer.writeByte(parts.version);
    try writer.splatByteAll(0, 15);
    for ([_]usize{ 0, 0, parts.leap_seconds, parts.changes.len, parts.offsets.len, designations.len }) |count| try writer.writeInt(u32, @intCast(count), .big);
    for (parts.changes) |change| try writer.writeInt(Instant, std.math.cast(Instant, change.at) orelse 0, .big);
    for (parts.changes) |change| try writer.writeByte(change.type_index);
    for (parts.offsets) |offset| {
        try writer.writeInt(i32, offset, .big);
        try writer.splatByteAll(0, 2);
    }
    try writer.writeAll(designations);
    try writer.splatByteAll(0, parts.leap_seconds * (@sizeOf(Instant) + 4));
}

const small_zone: TzifParts = .{
    .offsets = &.{ -5 * hour, -4 * hour },
    .changes = &.{ .{ .at = 1000, .type_index = 1 }, .{ .at = 5_000_000_000, .type_index = 0 } },
    .footer = "EST5EDT,M3.2.0,M11.1.0",
};

test "a TZif file's changes hold until its last, and its footer's rule after it" {
    var buffer: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try writeTzif(&writer, small_zone);
    const zone = try TimeZone.fromTzif(writer.buffered());
    try testing.expectEqual(-5 * hour, zone.offsetAt(999));
    try testing.expectEqual(-4 * hour, zone.offsetAt(1000));
    try testing.expectEqual(-4 * hour, zone.offsetAt(4_999_999_999));
    try testing.expectEqual(-5 * hour, zone.offsetAt(instantUtc(2130, 1, 15, 12, 0)));
    try testing.expectEqual(-4 * hour, zone.offsetAt(instantUtc(2130, 7, 15, 12, 0)));
}

test "a TZif file of the first version is read from its 32-bit changes" {
    var buffer: [512]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try writeTzif(&writer, .{ .version = 0, .offsets = &.{ 0, hour }, .changes = &.{.{ .at = -1000, .type_index = 1 }} });
    const zone = try TimeZone.fromTzif(writer.buffered());
    try testing.expectEqual(0, zone.offsetAt(-1001));
    try testing.expectEqual(hour, zone.offsetAt(0));
}

test "a TZif file cut at any length, or with any byte changed, is refused or read without going past its bytes" {
    var buffer: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try writeTzif(&writer, small_zone);
    const whole = writer.buffered();
    for (0..whole.len) |cut| {
        const exact = try testing.allocator.dupe(u8, whole[0..cut]);
        defer testing.allocator.free(exact);
        try testing.expectError(error.InvalidTzif, TimeZone.fromTzif(exact));
    }
    const changed = try testing.allocator.dupe(u8, whole);
    defer testing.allocator.free(changed);
    for (changed) |*byte| for ([_]u8{ 0, 1, 0x7f, 0xff }) |value| {
        const kept = byte.*;
        defer byte.* = kept;
        byte.* = value;
        const zone = TimeZone.fromTzif(changed) catch continue;
        _ = zone.localAt(0);
        _ = zone.localAt(6_000_000_000);
    };
}

test "a TZif file with unordered changes, a type it lacks, an offset past a day, leap seconds or a broken footer is refused" {
    const refused = [_]TzifParts{
        .{ .offsets = &.{0}, .changes = &.{ .{ .at = 5, .type_index = 0 }, .{ .at = 5, .type_index = 0 } } },
        .{ .offsets = &.{0}, .changes = &.{.{ .at = 5, .type_index = 1 }} },
        .{ .offsets = &.{27 * hour} },
        .{ .offsets = &.{} },
        .{ .offsets = &.{0}, .leap_seconds = 1 },
        .{ .offsets = &.{0}, .footer = "E5" },
    };
    for (refused) |parts| {
        var buffer: [512]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        try writeTzif(&writer, parts);
        try testing.expectError(error.InvalidTzif, TimeZone.fromTzif(writer.buffered()));
    }
}

test "changes past a zone's room are left out from the oldest, counted, and the offset before the rest is kept" {
    var changes: [TimeZone.change_capacity + 3]Change = undefined;
    for (&changes, 0..) |*change, index| change.* = .{ .at = @intCast(index * 1000), .type_index = @intCast(1 + index % 2) };
    var buffer: [8192]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try writeTzif(&writer, .{ .offsets = &.{ 0, hour, 2 * hour }, .changes = &changes });
    const zone = try TimeZone.fromTzif(writer.buffered());
    try testing.expectEqual(3, zone.left_out_changes);
    try testing.expectEqual(hour, zone.offsetAt(-1));
    try testing.expectEqual(hour, zone.offsetAt(2999));
    try testing.expectEqual(2 * hour, zone.offsetAt(3000));
    try testing.expectEqual(hour, zone.offsetAt(1_000_000));
}

test "yearly rules change at their instants, in both hemispheres, by every form of day" {
    const Case = struct { rule: []const u8, change: i64, before: i32, after: i32 };
    const cases = [_]Case{
        .{ .rule = "EST5EDT,M3.2.0,M11.1.0", .change = instantUtc(2026, 3, 8, 7, 0), .before = -5 * hour, .after = -4 * hour },
        .{ .rule = "EST5EDT,M3.2.0,M11.1.0", .change = instantUtc(2026, 11, 1, 6, 0), .before = -4 * hour, .after = -5 * hour },
        .{ .rule = "AEST-10AEDT,M10.1.0,M4.1.0/3", .change = instantUtc(2026, 4, 4, 16, 0), .before = 11 * hour, .after = 10 * hour },
        .{ .rule = "AEST-10AEDT,M10.1.0,M4.1.0/3", .change = instantUtc(2026, 10, 3, 16, 0), .before = 10 * hour, .after = 11 * hour },
        .{ .rule = "IST-1GMT0,M10.5.0,M3.5.0/1", .change = instantUtc(2026, 10, 25, 1, 0), .before = hour, .after = 0 },
        .{ .rule = "<-02>2<-01>,M3.5.0/-1,M10.5.0/0", .change = instantUtc(2026, 3, 29, 1, 0), .before = -2 * hour, .after = -hour },
        .{ .rule = "AAA0BBB,J60/0,J300/0", .change = instantUtc(2028, 3, 1, 0, 0), .before = 0, .after = hour },
        .{ .rule = "AAA0BBB,59/0,300/0", .change = instantUtc(2028, 2, 29, 0, 0), .before = 0, .after = hour },
    };
    for (cases) |case| {
        const zone = TimeZone.fromPosix(case.rule).?;
        errdefer std.debug.print("{s} at {d}\n", .{ case.rule, case.change });
        try testing.expectEqual(case.before, zone.offsetAt(case.change - 1));
        try testing.expectEqual(case.after, zone.offsetAt(case.change));
    }
    const all_year_summer = TimeZone.fromPosix("EST5EDT,0/0,J365/25").?;
    for (1..13) |month| try testing.expectEqual(-4 * hour, all_year_summer.offsetAt(instantUtc(2026, @intCast(month), 1, 5, 0)));
}

test "text that is no yearly rule is refused" {
    for ([_][]const u8{ "", "E5", "EST", "EST5EDT", "EST5EDT,M3.2.0", "EST5EDT,M13.2.0,M11.1.0", "EST5EDT,M3.6.0,M11.1.0", "EST5EDT,J0,J5", "EST25", "<EST5", "EST5 ", "EST5EDT,M3.2.0/168,M11.1.0", "EST5EDT,M3.2.0,M11.1.0,", "EST99999" }) |text| {
        errdefer std.debug.print("\"{s}\"\n", .{text});
        try testing.expect(TimeZone.fromPosix(text) == null);
    }
}

test "a local time shown twice is its first instant, and one never shown is read as though the clocks had not moved" {
    const new_york = TimeZone.fromPosix("EST5EDT,M3.2.0,M11.1.0").?;
    const twice = new_york.instantOf(.{ .year = 2026, .month = 11, .day = 1 }, .{ .hour = 1, .minute = 30 });
    try testing.expectEqual(instantUtc(2026, 11, 1, 5, 30), twice);
    try testing.expectEqual(Time{ .hour = 1, .minute = 30 }, new_york.localAt(twice + hour).time);

    const never = new_york.instantOf(.{ .year = 2026, .month = 3, .day = 8 }, .{ .hour = 2, .minute = 30 });
    try testing.expectEqual(instantUtc(2026, 3, 8, 7, 30), never);
    try testing.expectEqual(Time{ .hour = 3, .minute = 30 }, new_york.localAt(never).time);
}

test "every other local time of a year is the instant it is shown at, and its date may be another than UTC's" {
    for ([_][]const u8{ "EST5EDT,M3.2.0,M11.1.0", "AEST-10AEDT,M10.1.0,M4.1.0/3", "<+14>-14", "<-12>12", "<+0545>-5:45" }) |rule| {
        const zone = TimeZone.fromPosix(rule).?;
        var instant = instantUtc(2026, 1, 1, 0, 0);
        const changes_nearby = [_]i64{ -hour, 0, hour };
        while (instant < instantUtc(2027, 1, 1, 0, 0)) : (instant += 47 * 60) {
            const near_a_change = for (changes_nearby) |away| {
                if (zone.offsetAt(instant + away) != zone.offsetAt(instant)) break true;
            } else false;
            if (near_a_change) continue;
            const local = zone.localAt(instant);
            try testing.expectEqual(instant, zone.instantOf(local.date, local.time));
        }
    }
    const auckland = TimeZone.fromPosix("NZST-12NZDT,M9.5.0,M4.1.0/3").?;
    const local = auckland.localAt(instantUtc(2026, 12, 31, 12, 0));
    try testing.expectEqual(Date{ .year = 2027, .month = 1, .day = 1 }, local.date);
    try testing.expectEqual(Time{ .hour = 1, .minute = 0 }, local.time);
}

const std = @import("std");
const zui_widgets_data = @import("zui_widgets_data.zig");

const testing = std.testing;
const Date = zui_widgets_data.Date;
const Daylight = zui_widgets_data.Daylight;
const DayPhase = zui_widgets_data.DayPhase;
const LightSpan = zui_widgets_data.LightSpan;
const Time = zui_widgets_data.Time;
const TimeZone = zui_widgets_data.TimeZone;

const PublishedDay = struct { date: Date, sun: LightSpan, twilight: LightSpan };
const PublishedPlace = struct { name: []const u8, place: zui_widgets_data.Place, zone: []const u8, days: []const PublishedDay };

fn timeOf(comptime text: *const [5]u8) Time {
    return .{ .hour = (text[0] - '0') * 10 + text[1] - '0', .minute = (text[3] - '0') * 10 + text[4] - '0' };
}

fn published(comptime from: *const [5]u8, comptime until: *const [5]u8) LightSpan {
    return .{ .between = .{ .from = timeOf(from), .until = timeOf(until) } };
}

/// From the US Naval Observatory's "Complete Sun and Moon Data for One Day"
/// (aa.usno.navy.mil/api/rstt/oneday), read on 2026-12-23, in each place's own time.
const naval_observatory_days = [_]PublishedPlace{
    .{ .name = "New York", .place = .{ .latitude = 40.7128, .longitude = -74.006 }, .zone = "EST5EDT,M3.2.0,M11.1.0", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("07:18", "16:53"), .twilight = published("06:48", "17:24") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("07:19", "18:55"), .twilight = published("06:52", "19:23") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:25", "19:30"), .twilight = published("05:57", "19:58") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("05:25", "20:31"), .twilight = published("04:52", "21:04") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("06:11", "19:47"), .twilight = published("05:42", "20:16") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("07:18", "18:01"), .twilight = published("06:50", "18:29") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("07:17", "16:32"), .twilight = published("06:46", "17:03") },
    } },
    .{ .name = "London", .place = .{ .latitude = 51.5074, .longitude = -0.1278 }, .zone = "GMT0BST,M3.5.0/1,M10.5.0", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("07:59", "16:21"), .twilight = published("07:21", "16:59") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:30", "17:53"), .twilight = published("05:57", "18:26") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:16", "19:49"), .twilight = published("05:41", "20:24") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("04:43", "21:22"), .twilight = published("03:55", "22:09") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("05:54", "20:13"), .twilight = published("05:17", "20:49") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("06:42", "16:47"), .twilight = published("06:07", "17:21") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("08:04", "15:53"), .twilight = published("07:23", "16:34") },
    } },
    .{ .name = "Tromso", .place = .{ .latitude = 69.6492, .longitude = 18.9553 }, .zone = "CET-1CEST,M3.5.0,M10.5.0/3", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("11:29", "12:19"), .twilight = published("08:57", "14:51") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:38", "17:13"), .twilight = published("05:39", "18:13") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("05:07", "20:27"), .twilight = published("03:55", "21:40") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = .always, .twilight = .always },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("04:09", "21:23"), .twilight = published("02:28", "23:00") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("07:38", "15:17"), .twilight = published("06:31", "16:24") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = .never, .twilight = published("09:31", "13:53") },
    } },
    .{ .name = "Sydney", .place = .{ .latitude = -33.8688, .longitude = 151.2093 }, .zone = "AEST-10AEDT,M10.1.0,M4.1.0/3", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("05:59", "20:09"), .twilight = published("05:31", "20:37") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:48", "19:23"), .twilight = published("06:23", "19:48") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:14", "17:39"), .twilight = published("05:49", "18:04") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("07:00", "16:54"), .twilight = published("06:32", "17:22") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("06:29", "17:29"), .twilight = published("06:03", "17:54") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("06:02", "19:17"), .twilight = published("05:37", "19:43") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("05:41", "20:05"), .twilight = published("05:11", "20:35") },
    } },
    .{ .name = "Quito", .place = .{ .latitude = -0.1807, .longitude = -78.4678 }, .zone = "<-05>5", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("06:19", "18:27"), .twilight = published("05:57", "18:49") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:21", "18:28"), .twilight = published("06:00", "18:49") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:12", "18:18"), .twilight = published("05:51", "18:39") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("06:12", "18:19"), .twilight = published("05:50", "18:42") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("06:14", "18:20"), .twilight = published("05:53", "18:42") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("05:54", "18:01"), .twilight = published("05:33", "18:23") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("06:08", "18:16"), .twilight = published("05:45", "18:39") },
    } },
    .{ .name = "Urumqi", .place = .{ .latitude = 43.8256, .longitude = 87.6168 }, .zone = "CST-8", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("09:41", "18:57"), .twilight = published("09:09", "19:29") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("08:35", "20:07"), .twilight = published("08:06", "20:35") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("07:36", "20:47"), .twilight = published("07:06", "21:16") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("06:27", "21:55"), .twilight = published("05:51", "22:31") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("07:19", "21:06"), .twilight = published("06:48", "21:37") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("08:36", "19:11"), .twilight = published("08:07", "19:40") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("09:40", "18:35"), .twilight = published("09:07", "19:08") },
    } },
    .{ .name = "Suva", .place = .{ .latitude = -18.1248, .longitude = 178.4501 }, .zone = "<+12>-12", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("05:42", "18:48"), .twilight = published("05:19", "19:12") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:07", "18:27"), .twilight = published("05:45", "18:49") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:14", "18:01"), .twilight = published("05:52", "18:22") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("06:37", "17:39"), .twilight = published("06:13", "18:03") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("06:23", "17:57"), .twilight = published("06:01", "18:19") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("05:31", "18:10"), .twilight = published("05:09", "18:32") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("05:27", "18:41"), .twilight = published("05:03", "19:05") },
    } },
    .{ .name = "Kiritimati", .place = .{ .latitude = 1.8721, .longitude = -157.4278 }, .zone = "<+14>-14", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("06:38", "18:40"), .twilight = published("06:16", "19:02") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:38", "18:43"), .twilight = published("06:17", "19:04") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:27", "18:35"), .twilight = published("06:06", "18:56") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("06:24", "18:38"), .twilight = published("06:02", "19:01") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("06:28", "18:38"), .twilight = published("06:07", "18:59") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("06:12", "18:16"), .twilight = published("05:51", "18:37") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("06:27", "18:28"), .twilight = published("06:04", "18:51") },
    } },
    .{ .name = "Reykjavik", .place = .{ .latitude = 64.1466, .longitude = -21.9426 }, .zone = "GMT0", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("10:55", "16:20"), .twilight = published("09:48", "17:27") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("08:11", "19:07"), .twilight = published("07:24", "19:55") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("06:14", "20:46"), .twilight = published("05:21", "21:40") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("02:55", "00:04"), .twilight = .always },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("05:34", "21:26"), .twilight = published("04:33", "22:26") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("08:49", "17:34"), .twilight = published("07:58", "18:25") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("11:22", "15:29"), .twilight = published("10:03", "16:49") },
    } },
    .{ .name = "Kathmandu", .place = .{ .latitude = 27.7172, .longitude = 85.324 }, .zone = "<+0545>-5:45", .days = &.{
        .{ .date = .{ .year = 2026, .month = 1, .day = 15 }, .sun = published("06:56", "17:31"), .twilight = published("06:31", "17:56") },
        .{ .date = .{ .year = 2026, .month = 3, .day = 8 }, .sun = published("06:21", "18:08"), .twilight = published("05:58", "18:32") },
        .{ .date = .{ .year = 2026, .month = 4, .day = 10 }, .sun = published("05:45", "18:26"), .twilight = published("05:21", "18:50") },
        .{ .date = .{ .year = 2026, .month = 6, .day = 21 }, .sun = published("05:09", "19:02"), .twilight = published("04:42", "19:29") },
        .{ .date = .{ .year = 2026, .month = 8, .day = 20 }, .sun = published("05:37", "18:37"), .twilight = published("05:12", "19:02") },
        .{ .date = .{ .year = 2026, .month = 10, .day = 25 }, .sun = published("06:10", "17:26"), .twilight = published("05:46", "17:49") },
        .{ .date = .{ .year = 2026, .month = 12, .day = 21 }, .sun = published("06:50", "17:13"), .twilight = published("06:24", "17:39") },
    } },
};

fn expectWithinAMinute(expected: LightSpan, found: LightSpan) !void {
    try testing.expectEqual(std.meta.activeTag(expected), std.meta.activeTag(found));
    if (expected != .between) return;
    for ([_]Time{ expected.between.from, expected.between.until }, [_]Time{ found.between.from, found.between.until }) |expected_time, found_time| {
        const apart = zui_widgets_data.minutesFrom(expected_time, found_time);
        if (@min(apart, Time.minutes_in_day - apart) > 1) return error.MoreThanAMinuteApart;
    }
}

test "sunrise, sunset and civil twilight are within a minute of the Naval Observatory's at ten places over a year, in local time" {
    try testing.expectEqual(10, naval_observatory_days.len);
    for (naval_observatory_days) |published_place| {
        const zone = TimeZone.fromPosix(published_place.zone).?;
        for (published_place.days) |day| {
            const found: Daylight = .at(published_place.place, day.date, &zone);
            errdefer std.debug.print("{s} on {any}: published {any}, found {any}\n", .{ published_place.name, day.date, day, found });
            try expectWithinAMinute(day.sun, found.sun);
            try expectWithinAMinute(day.twilight, found.twilight);
        }
    }
}

test "the sun's day is the clock's, even where a zone is a day ahead of its longitude" {
    const kiritimati: zui_widgets_data.Place = .{ .latitude = 1.8721, .longitude = -157.4278 };
    const date: Date = .{ .year = 2026, .month = 6, .day = 21 };
    const zone: TimeZone = .fixed(14 * 3600);
    const sun = zui_widgets_data.sunOn(kiritimati, date, 14 * 3600).sun.between;
    try testing.expect(zone.localAt(sun.from).date.eql(date));
    try testing.expect(zone.localAt(sun.until).date.eql(date));
}

test "at the poles the sun is up all summer and down all winter" {
    const midsummer: Date = .{ .year = 2026, .month = 6, .day = 21 };
    try testing.expectEqual(.always, zui_widgets_data.sunOn(.{ .latitude = 90, .longitude = 0 }, midsummer, 0).sun);
    try testing.expectEqual(.never, zui_widgets_data.sunOn(.{ .latitude = -90, .longitude = 0 }, midsummer, 0).twilight);
}

const std = @import("std");
const zui_widgets_data = @import("zui_widgets_data.zig");
const Date = zui_widgets_data.Date;
const Time = zui_widgets_data.Time;
const TimeZone = zui_widgets_data.TimeZone;

/// A place on the Earth, in degrees, north and east positive.
///
/// ```zig
/// const lisbon: zui_widgets_data.Place = .{ .latitude = 38.7223, .longitude = -9.1393 };
/// ```
pub const Place = struct {
    latitude: f32,
    longitude: f32,

    /// The place a host names for a time zone.
    ///
    /// ```zig
    /// const place: ?zui_widgets_data.Place = if (answered.coordinates) |coordinates| .fromCoordinates(coordinates) else null;
    /// ```
    pub fn fromCoordinates(latitude_and_longitude: [2]f32) Place {
        return .{ .latitude = latitude_and_longitude[0], .longitude = latitude_and_longitude[1] };
    }
};

/// When the sun is above some height on one day.
pub const SunSpan = union(enum) {
    always,
    never,
    /// In seconds since 1970 in UTC.
    between: struct { from: i64, until: i64 },
};

pub const SunOnDay = struct {
    /// From sunrise to sunset.
    sun: SunSpan,
    /// From the start of civil twilight before sunrise to its end after sunset.
    twilight: SunSpan,
};

/// The sun's day at `place` whose noon is nearest to noon on `date` where clocks
/// are `utc_offset_seconds` ahead of UTC. It is within a minute of the published
/// tables, but for days when the sun only grazes the horizon.
///
/// ```zig
/// const today = zui_widgets_data.sunOn(lisbon, .{ .year = 2026, .month = 6, .day = 21 }, 3600);
/// ```
pub fn sunOn(place: Place, date: Date, utc_offset_seconds: i32) SunOnDay {
    std.debug.assert(std.math.isFinite(place.latitude) and std.math.isFinite(place.longitude));
    const clock_noon = date.dayNumber() * std.time.s_per_day + 12 * std.time.s_per_hour - utc_offset_seconds;
    const noon = solarNoonNearest(@floatFromInt(clock_noon), place.longitude);
    return .{
        .sun = spanAbove(sunrise_altitude, noon, place.latitude),
        .twilight = spanAbove(civil_twilight_altitude, noon, place.latitude),
    };
}

/// The sun's center at sunrise: its radius and the air's refraction below the horizon.
const sunrise_altitude = -0.833;
const civil_twilight_altitude = -6.0;
const seconds_per_degree = 240.0;
/// At a pole the sun has no hour angle.
const greatest_latitude = 89.99;

const SolarPosition = struct {
    /// Degrees.
    declination: f64,
    /// Degrees that the sun is ahead of a clock's mean sun.
    equation_of_time: f64,

    /// The low-precision series of Meeus's "Astronomical Algorithms", chapter
    /// 25, good to 0.01 degrees, as NOAA's calculator uses.
    fn at(unix_seconds: f64) SolarPosition {
        const days_from_1970_to_j2000 = 10957.5;
        const centuries = (unix_seconds / std.time.s_per_day - days_from_1970_to_j2000) / 36525.0;
        const mean_longitude = @mod(280.46646 + centuries * (36000.76983 + centuries * 0.0003032), 360);
        const mean_anomaly = 357.52911 + centuries * (35999.05029 - centuries * 0.0001537);
        const eccentricity = 0.016708634 - centuries * (0.000042037 + centuries * 0.0000001267);
        const equation_of_center = sinDegrees(mean_anomaly) * (1.914602 - centuries * (0.004817 + centuries * 0.000014)) +
            sinDegrees(2 * mean_anomaly) * (0.019993 - centuries * 0.000101) + sinDegrees(3 * mean_anomaly) * 0.000289;
        const moon_node = 125.04 - centuries * 1934.136;
        const apparent_longitude = mean_longitude + equation_of_center - 0.00569 - 0.00478 * sinDegrees(moon_node);
        const mean_obliquity = 23.439291 - centuries * (0.0130042 + centuries * (0.00000016 - centuries * 0.000000504));
        const obliquity = mean_obliquity + 0.00256 * cosDegrees(moon_node);

        const half_obliquity_tangent = sinDegrees(obliquity / 2) / cosDegrees(obliquity / 2);
        const y = half_obliquity_tangent * half_obliquity_tangent;
        const equation_of_time = std.math.radiansToDegrees(y * sinDegrees(2 * mean_longitude) - 2 * eccentricity * sinDegrees(mean_anomaly) +
            4 * eccentricity * y * sinDegrees(mean_anomaly) * cosDegrees(2 * mean_longitude) -
            0.5 * y * y * sinDegrees(4 * mean_longitude) - 1.25 * eccentricity * eccentricity * sinDegrees(2 * mean_anomaly));
        return .{
            .declination = std.math.radiansToDegrees(std.math.asin(sinDegrees(obliquity) * sinDegrees(apparent_longitude))),
            .equation_of_time = equation_of_time,
        };
    }

    /// Degrees before or after noon at which the sun passes `altitude`.
    fn hourAngleAt(sun: SolarPosition, altitude: f64, latitude: f64) union(enum) { always_above, always_below, degrees: f64 } {
        const cosine = (sinDegrees(altitude) - sinDegrees(latitude) * sinDegrees(sun.declination)) / (cosDegrees(latitude) * cosDegrees(sun.declination));
        if (cosine <= -1) return .always_above;
        if (cosine >= 1) return .always_below;
        return .{ .degrees = std.math.radiansToDegrees(std.math.acos(cosine)) };
    }
};

fn sinDegrees(degrees: f64) f64 {
    return @sin(std.math.degreesToRadians(degrees));
}

fn cosDegrees(degrees: f64) f64 {
    return @cos(std.math.degreesToRadians(degrees));
}

const iterations = 6;

fn solarNoonNearest(unix_seconds: f64, longitude: f64) f64 {
    var noon = unix_seconds;
    for (0..iterations) |_| {
        const mean_hour_angle = @mod(noon, std.time.s_per_day) / seconds_per_degree - 180 + longitude;
        const hour_angle = mean_hour_angle + SolarPosition.at(noon).equation_of_time;
        noon -= (@mod(hour_angle + 180, 360) - 180) * seconds_per_degree;
    }
    return noon;
}

fn spanAbove(altitude: f64, noon: f64, latitude_given: f64) SunSpan {
    const latitude = std.math.clamp(latitude_given, -greatest_latitude, greatest_latitude);
    const at_noon = SolarPosition.at(noon);
    const first_guess = switch (at_noon.hourAngleAt(altitude, latitude)) {
        .always_above => return .always,
        .always_below => return .never,
        .degrees => |degrees| degrees,
    };
    var crossings: [2]f64 = undefined;
    for (&crossings, [_]f64{ -1, 1 }) |*crossing, side| {
        crossing.* = noon + side * first_guess * seconds_per_degree;
        for (0..iterations) |_| {
            const sun: SolarPosition = .at(crossing.*);
            const hour_angle = switch (sun.hourAngleAt(altitude, latitude)) {
                .always_above => 180,
                .always_below => 0,
                .degrees => |degrees| degrees,
            };
            crossing.* = noon + (side * hour_angle - (sun.equation_of_time - at_noon.equation_of_time)) * seconds_per_degree;
        }
    }
    return .{ .between = .{ .from = @intFromFloat(@round(crossings[0])), .until = @intFromFloat(@round(crossings[1])) } };
}

/// A day's light on a clock where it is, which a clock's phases and its face follow.
///
/// ```zig
/// const light: zui_widgets_data.Daylight = .at(lisbon, app.sails_on, &app.lisbon_zone);
/// data.clock(ui, .of("departs"), app.departs_at, .{ .daylight = light });
/// data.clock(ui, .of("arrives"), app.arrives_at, .{ .daylight = .between(.{ .hour = 6, .minute = 12 }, .{ .hour = 21, .minute = 5 }) });
/// ```
pub const Daylight = struct {
    /// From sunrise to sunset.
    sun: LightSpan,
    /// The same with the civil twilight either side of it.
    twilight: LightSpan = .never,

    /// Night begins at sunset, and day at sunrise.
    pub fn between(sunrise: Time, sunset: Time) Daylight {
        return .{ .sun = .{ .between = .{ .from = sunrise, .until = sunset } } };
    }

    pub fn at(place: Place, date: Date, zone: *const TimeZone) Daylight {
        const noon_offset = zone.offsetAt(zone.instantOf(date, .{ .hour = 12, .minute = 0 }));
        const day = sunOn(place, date, noon_offset);
        return .{ .sun = .inZone(day.sun, zone), .twilight = .inZone(day.twilight, zone) };
    }
};

/// Part of a day on a clock, which may pass midnight.
pub const LightSpan = union(enum) {
    always,
    never,
    between: struct { from: Time, until: Time },

    /// Each to the nearest minute.
    fn inZone(span: SunSpan, zone: *const TimeZone) LightSpan {
        return switch (span) {
            .always => .always,
            .never => .never,
            .between => |instants| .{ .between = .{ .from = zone.localAt(instants.from + 30).time, .until = zone.localAt(instants.until + 30).time } },
        };
    }

    pub fn contains(span: LightSpan, time: Time) bool {
        return switch (span) {
            .always => true,
            .never => false,
            .between => |times| minutesFrom(times.from, time) < minutesFrom(times.from, times.until),
        };
    }

    pub fn middle(span: LightSpan) ?Time {
        return switch (span) {
            .always, .never => null,
            .between => |times| .fromMinutes(@as(i32, times.from.minutesOfDay()) + @divFloor(minutesFrom(times.from, times.until), 2)),
        };
    }
};

/// How long after `start` a clock next shows `time`.
pub fn minutesFrom(start: Time, time: Time) i32 {
    return @mod(@as(i32, time.minutesOfDay()) - start.minutesOfDay(), Time.minutes_in_day);
}

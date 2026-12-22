const std = @import("std");
const zui_clock = @import("zui_clock.zig");

const testing = std.testing;

test "zui_clock's detected source never runs backwards and calibrates to a positive rate" {
    const source = zui_clock.detect();
    const first = zui_clock.calibrate(source, testing.io);
    var latest = zui_clock.read(source, testing.io);
    while (zui_clock.monotonicNanoseconds(testing.io) -| first.nanoseconds < std.time.ns_per_ms) {
        const ticks = zui_clock.read(source, testing.io);
        try testing.expect(ticks >= latest);
        latest = ticks;
    }
    const second = zui_clock.calibrate(source, testing.io);
    try testing.expect(second.ticks > first.ticks);
    try testing.expect(zui_clock.ticksPerNanosecond(first, second) > 0);
}

test "zui_clock's monotonic source ticks in nanoseconds" {
    const before = zui_clock.monotonicNanoseconds(testing.io);
    const ticks = zui_clock.read(.monotonic, testing.io);
    try testing.expect(ticks >= before and ticks <= zui_clock.monotonicNanoseconds(testing.io));
}

test "zui_clock's rate is one while either clock stands still" {
    const pair: zui_clock.Pair = .{ .ticks = 40, .nanoseconds = 10 };
    try testing.expectEqual(@as(f64, 1), zui_clock.ticksPerNanosecond(pair, pair));
    try testing.expectEqual(@as(f64, 1), zui_clock.ticksPerNanosecond(pair, .{ .ticks = 80, .nanoseconds = 10 }));
    try testing.expectEqual(@as(f64, 4), zui_clock.ticksPerNanosecond(pair, .{ .ticks = 80, .nanoseconds = 20 }));
}

test "zui_clock's sources and pair keep the layout traces and rings store" {
    try testing.expectEqual(@as(u8, 0), @intFromEnum(zui_clock.Source.rdtsc));
    try testing.expectEqual(@as(u8, 1), @intFromEnum(zui_clock.Source.cntvct_el0));
    try testing.expectEqual(@as(u8, 2), @intFromEnum(zui_clock.Source.monotonic));
    try testing.expectEqual(@as(usize, 16), @sizeOf(zui_clock.Pair));
}

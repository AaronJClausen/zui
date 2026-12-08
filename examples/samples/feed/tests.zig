const std = @import("std");
const zui = @import("zui");
const support = @import("support");
const App = @import("app.zig").App;
const entries = @import("entries.zig");
const producer = @import("producer.zig");

const testing = std.testing;
const Harness = support.Harness(App);
const Entry = entries.Entry;
const Stream = @FieldType(producer.Sources, "entries");

fn open(harness: *Harness) !void {
    harness.* = .{ .gpa = testing.allocator, .io = testing.io };
    try harness.app.init(&harness.text);
    try harness.open();
}

fn numbered(first: u32, count: u32) Stream.Delivery {
    var delivery: Stream.Delivery = .{};
    for (first..first + count) |number| {
        var message: [Entry.message_capacity]u8 = undefined;
        const text = std.fmt.bufPrint(&message, "event number {d}", .{number}) catch unreachable;
        delivery.items[delivery.len] = .init(@intCast(number), if (number % 2 == 0) .warning else .info, text);
        delivery.len += 1;
    }
    return delivery;
}

/// Puts the feed in one of the states `zig build look` draws.
pub fn stage(harness: *Harness, state: []const u8) !void {
    if (std.mem.eql(u8, state, "connecting")) {
        try harness.deliver(.{ .connection = .connecting });
        return;
    }
    try harness.deliver(.{ .connection = .connected, .entries = numbered(1, 40) });
    try harness.settle();
    if (std.mem.eql(u8, state, "no-matches")) {
        try harness.focus(App.search_id);
        try harness.typeText("zzz");
    }
    if (std.mem.eql(u8, state, "lost")) try harness.deliver(.{ .connection = .failed });
}

test "every state of the feed is legible, fits, can be hit and goes idle in every view" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();

    try harness.deliver(.{ .connection = .connecting });
    try testing.expect(harness.shows("Connecting"));
    try harness.expectGoodInEveryView();

    try harness.deliver(.{ .connection = .connected });
    try testing.expect(harness.shows("Waiting for events"));
    try harness.expectGoodInEveryView();

    try harness.deliver(.{ .entries = numbered(1, 40) });
    try harness.settle();
    try testing.expect(harness.shows("event number 40"));
    try harness.expectGoodInEveryView();

    try harness.focus(App.search_id);
    try harness.typeText("zzz");
    try testing.expect(harness.shows("No matches"));
    try harness.expectGoodInEveryView();

    try harness.click(App.clear_id);
    try harness.settle();
    try testing.expect(harness.shows("event number 40"));

    try harness.deliver(.{ .connection = .failed });
    try testing.expect(harness.shows("Connection lost"));
    try harness.expectGoodInEveryView();
}

test "the list declares the rows in view and the newest entry is on top" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    try harness.deliver(.{ .connection = .connected, .entries = numbered(1, 60) });
    try harness.deliver(.{ .entries = numbered(61, 60) });
    try harness.settle();
    try testing.expectEqual(120, harness.app.log.total);
    try testing.expect(harness.shows("event number 120"));
    try testing.expect(!harness.shows("event number 1"));
    try testing.expect(harness.last_frame.diagnostics.needed.get(.max_elements) < 400);
}

test "pausing freezes what the list shows while entries keep arriving" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    try harness.deliver(.{ .connection = .connected, .entries = numbered(1, 10) });
    try testing.expect(harness.shows("10 of 10 shown"));

    try harness.click(App.pause_id);
    try harness.settle();
    try testing.expect(harness.shows("Paused"));
    try harness.deliver(.{ .entries = numbered(11, 5) });
    try harness.settle();
    try testing.expectEqual(15, harness.app.log.total);
    try testing.expect(harness.shows("10 of 15 shown, paused"));
    try testing.expect(!harness.shows("event number 15"));

    try harness.click(App.pause_id);
    try harness.settle();
    try testing.expect(harness.shows("Live"));
    try testing.expect(harness.shows("event number 15"));
}

test "the filter narrows the list by text and by level, and clearing restores it" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    try harness.deliver(.{ .connection = .connected, .entries = numbered(1, 30) });

    try harness.focus(App.search_id);
    try harness.typeText("number 2");
    try testing.expectEqual(11, harness.app.matching_count);

    try harness.click(zui.Id.of("feed.level.warning"));
    try testing.expectEqual(5, harness.app.matching_count);

    try harness.focus(App.search_id);
    try harness.typeText("8");
    try testing.expectEqual(0, harness.app.matching_count);
    try testing.expect(harness.shows("No matches"));
    try harness.click(App.clear_id);
    try testing.expectEqual(30, harness.app.matching_count);
}

test "a lost connection keeps what arrived and Try again asks the producer to start over" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    harness.app.work.wanted = false;
    try harness.deliver(.{ .connection = .connected, .entries = numbered(1, 5) });
    try harness.deliver(.{ .connection = .failed });
    try harness.settle();
    try testing.expect(harness.shows("Disconnected"));
    try testing.expect(harness.shows("event number 5"));
    try testing.expect(!harness.app.work.wanted);

    try harness.click(App.retry_id);
    try testing.expect(harness.app.work.wanted);
}

test "an idle feed asks for no more frames" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    try harness.deliver(.{ .connection = .connected });
    try harness.settle();
}

const CountedWake = struct {
    wakes: std.atomic.Value(u32) = .init(0),

    fn waker(counted: *CountedWake) zui.Waker {
        return .{ .context = counted, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const counted: *CountedWake = @ptrCast(@alignCast(context));
        _ = counted.wakes.fetchAdd(1, .monotonic);
    }
};

test "the producer connects, streams, loses its connection and starts again" {
    var harness: Harness = undefined;
    try open(&harness);
    defer harness.close();
    defer harness.app.deinit(testing.io);
    var counted: CountedWake = .{};
    harness.app.work.pace = .{ .connect_ms = 1, .entry_ms = 1 };

    harness.app.startWork(testing.io, counted.waker());
    if (harness.app.work.unavailable) return error.SkipZigTest;
    try receiveUntil(&harness, struct {
        fn done(app: *const App) bool {
            return app.connection == .connected and app.log.total >= 5;
        }
    }.done);
    try testing.expect(counted.wakes.load(.monotonic) > 0);

    harness.app.work.simulateOutage();
    try receiveUntil(&harness, struct {
        fn done(app: *const App) bool {
            return app.connection == .failed;
        }
    }.done);
    const kept = harness.app.log.total;

    try harness.click(App.retry_id);
    harness.app.startWork(testing.io, counted.waker());
    try receiveUntil(&harness, struct {
        fn done(app: *const App) bool {
            return app.connection == .connected;
        }
    }.done);
    try testing.expect(harness.app.log.total >= kept);
}

fn receiveUntil(harness: *Harness, comptime done: fn (*const App) bool) !void {
    for (0..1000) |_| {
        try harness.frame(&.{});
        if (done(&harness.app)) return;
        try testing.io.sleep(.fromMilliseconds(2), .awake);
    }
    return error.TimedOut;
}

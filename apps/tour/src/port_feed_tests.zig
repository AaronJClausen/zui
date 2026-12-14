const std = @import("std");
const zui = @import("zui");
const tour = @import("zui_tour");
const port_feed = tour.port_feed;
const port = tour.port;

const testing = std.testing;

const Fixture = struct {
    feed: port_feed.PortFeed,
    snapshot: port_feed.SnapshotSource = .{},
    events: port_feed.EventSource = .{},
    telemetry: port_feed.TelemetrySource = .{},

    fn create(scenario_index: u8) !*Fixture {
        const fixture = try testing.allocator.create(Fixture);
        fixture.snapshot = .{};
        fixture.events = .{};
        fixture.telemetry = .{};
        fixture.feed.init(testing.io, .{ .snapshot = &fixture.snapshot, .events = &fixture.events, .telemetry = &fixture.telemetry }, scenario_index);
        return fixture;
    }

    fn destroy(fixture: *Fixture) void {
        fixture.feed.deinit();
        testing.allocator.destroy(fixture);
    }

    fn latest(fixture: *Fixture) *const port_feed.Snapshot {
        fixture.snapshot.zuiSwap();
        return fixture.snapshot.zuiView().getPtr().?;
    }
};

const WakeCounter = struct {
    wakes: std.atomic.Value(u32) = .init(0),

    fn waker(counter: *WakeCounter) zui.Waker {
        return .{ .context = counter, .wakeFn = count };
    }

    fn count(context: *anyopaque) void {
        const counter: *WakeCounter = @ptrCast(@alignCast(context));
        _ = counter.wakes.fetchAdd(1, .monotonic);
    }
};

const peak_season_index = 2;
const ten_seconds = 10 * std.time.ns_per_s;

test "a full event stream refuses the newest event, which the feed keeps and publishes once the frame has read the rest" {
    const fixture = try Fixture.create(peak_season_index);
    defer fixture.destroy();
    var refused: u32 = 0;
    var steps: u32 = 0;
    while (refused == 0 and steps < 2000) : (steps += 1) {
        _ = fixture.feed.advanceBy(ten_seconds);
        refused += fixture.events.zuiRefusedCount();
    }
    try testing.expect(refused > 0);
    const kept = fixture.feed.model.events.written - fixture.feed.event_cursor;
    try testing.expect(kept > 0 and kept <= port_feed.capacity.events);

    fixture.events.zuiSwap();
    try testing.expectEqual(@as(usize, port_feed.event_stream_capacity), fixture.events.zuiView().count());
    fixture.events.zuiSwap();
    const cursor_before = fixture.feed.event_cursor;
    _ = fixture.feed.advanceBy(0);
    try testing.expect(fixture.feed.event_cursor > cursor_before);
    try testing.expectEqual(@as(u32, 0), fixture.events.zuiRefusedCount());
}

test "the snapshot's rule checks agree with the model's own, across a day of tides" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    const snapshot = fixture.latest();
    const model = &fixture.feed.model;
    var at = snapshot.now;
    while (at < snapshot.now + port.seconds_per_day) : (at += 1800) {
        for ([_]u16{ 82, 118, 139, 160 }) |draft| {
            try testing.expectEqual(model.hasWater(draft, at), snapshot.hasWater(draft, at));
            const expected = model.nextTideWindow(draft, at);
            const window = snapshot.nextTideWindow(draft, at);
            try testing.expectEqual(expected == null, window == null);
            if (expected) |opened| try testing.expectEqual(opened.opens, window.?.opens);
        }
    }
    try testing.expectEqual(model.rules.minimumTugs(294, model.weather.wind_deciknots), snapshot.minimumTugsNow(294));
    try testing.expectEqual(model.weather.wind_deciknots, snapshot.forecastWindAt(snapshot.now));
}

test "the producer steps the model on the Io's clock, wakes the frame, and restarts on another scenario" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    var counter: WakeCounter = .{};
    fixture.feed.setSpeed(.one_twenty);
    fixture.feed.viewOf(fixture.latest(), 0).followMotion();
    fixture.feed.keepStepping(counter.waker(), .zero);
    if (fixture.feed.stepper != .producer) return error.SkipZigTest;
    const started_at = port.scenarios.spring_tides.starts_at;
    var waited: u32 = 0;
    while (fixture.latest().now < started_at + port.tick_seconds and waited < 500) : (waited += 1) try testing.io.sleep(.fromMilliseconds(10), .awake);
    try testing.expect(fixture.latest().now >= started_at + port.tick_seconds);
    try testing.expect(counter.wakes.load(.monotonic) > 0);

    fixture.feed.restart(3);
    const restarted = fixture.latest();
    try testing.expectEqualStrings("Quiet Sunday", restarted.scenario().name);
    try testing.expectEqual(port.scenarios.quiet_sunday.starts_at, restarted.now);
    fixture.feed.viewOf(restarted, 0).followMotion();
    fixture.feed.keepStepping(counter.waker(), .zero);
    waited = 0;
    while (fixture.latest().now == port.scenarios.quiet_sunday.starts_at and waited < 500) : (waited += 1) try testing.io.sleep(.fromMilliseconds(10), .awake);
    try testing.expect(fixture.latest().now > port.scenarios.quiet_sunday.starts_at);
}

test "paused, the model holds still and the snapshot says so; a speed is a multiple of the tour's time" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    fixture.feed.setSpeed(.paused);
    _ = fixture.feed.advanceBy(3600 * std.time.ns_per_s);
    const paused = fixture.latest();
    try testing.expectEqual(port.scenarios.spring_tides.starts_at, paused.now);
    try testing.expectEqual(port_feed.Speed.paused, paused.speed);
    fixture.feed.setSpeed(.ten);
    _ = fixture.feed.advanceBy(ten_seconds);
    try testing.expectEqual(port.scenarios.spring_tides.starts_at + 100, fixture.latest().now);
    fixture.feed.setSpeed(.real_time);
    _ = fixture.feed.advanceBy(ten_seconds);
    try testing.expectEqual(port.scenarios.spring_tides.starts_at + 110, fixture.latest().now);
}

test "with nothing shown changing but the clock, the feed wakes the frame about once a shown minute, not at every tick" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    var wakes: u32 = 0;
    const ticks = 6 * 30;
    for (0..ticks) |_| {
        if (fixture.feed.advanceBy(std.time.ns_per_s / 3 + 1)) wakes += 1;
    }
    try testing.expect(wakes >= ticks / 6);
    try testing.expect(wakes < ticks / 4);
}

test "with a heartbeat to follow, the producer sleeps until the heartbeat at or after the shown minute's turn" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    const now = 10 * std.time.ns_per_s + 123;
    const until_the_minute_turns = fixture.feed.nanosecondsUntilNextStep(now).?;
    const heartbeat_origin = 250 * std.time.ns_per_ms;
    fixture.feed.followHeartbeat(.fromNanoseconds(heartbeat_origin));
    const until_the_heartbeat = fixture.feed.nanosecondsUntilNextStep(now).?;
    try testing.expect(until_the_heartbeat >= until_the_minute_turns);
    try testing.expect(until_the_heartbeat - until_the_minute_turns < std.time.ns_per_s);
    try testing.expectEqual(heartbeat_origin, (now + until_the_heartbeat) % std.time.ns_per_s);
    fixture.feed.followHeartbeat(null);
    try testing.expectEqual(until_the_minute_turns, fixture.feed.nanosecondsUntilNextStep(now).?);
}

test "a catch-up past its most ticks steps those and counts the rest as dropped" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    _ = fixture.feed.advanceBy(4 * 3600 * std.time.ns_per_s);
    const snapshot = fixture.latest();
    try testing.expectEqual(port.scenarios.spring_tides.starts_at + port_feed.most_ticks_per_catch_up * port.tick_seconds, snapshot.now);
    try testing.expectEqual(@as(u64, 4 * 3600 * 30 / port.tick_seconds - port_feed.most_ticks_per_catch_up), snapshot.feed.ticks_dropped);
}

test "a source read again after the pages stopped reading it publishes nothing from before it stopped" {
    const fixture = try Fixture.create(0);
    defer fixture.destroy();
    var counter: WakeCounter = .{};
    const waker = counter.waker();
    const feed = &fixture.feed;
    const source: port.TelemetrySource = .weather;
    const producer = feed.source_producers.getPtr(source);

    producer.route.store(.to_task, .release);
    for (0..6) |_| _ = feed.advanceBy(ten_seconds);
    const posted_before_stop = producer.posted.load(.monotonic);
    try testing.expect(posted_before_stop > 0);
    try testing.expectEqual(@as(u32, 0), producer.taken.load(.monotonic));

    feed.followTelemetryDemand(waker, 3);

    feed.sources_read_this_frame.insert(source);
    feed.followTelemetryDemand(waker, 0);
    if (producer.route.load(.monotonic) != .to_task) return error.SkipZigTest;
    for (0..6) |_| _ = feed.advanceBy(ten_seconds);
    const posted_after_restart = producer.posted.load(.monotonic);
    try testing.expect(posted_after_restart != posted_before_stop);

    var waited: u32 = 0;
    while (producer.taken.load(.acquire) != posted_after_restart and waited < 500) : (waited += 1) try testing.io.sleep(.fromMilliseconds(10), .awake);
    try testing.expectEqual(posted_after_restart, producer.taken.load(.acquire));
    feed.deinit();

    fixture.telemetry.zuiSwap();
    var published: u32 = 0;
    var readings = fixture.telemetry.zuiView().items();
    while (readings.next()) |tagged| published += @intFromBool(tagged.reading.source == source);
    try testing.expect(published > 0);
    try testing.expectEqual(posted_after_restart - posted_before_stop, published);
}

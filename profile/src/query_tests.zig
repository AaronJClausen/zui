const std = @import("std");
const Io = std.Io;
const testing = std.testing;
const fixture = @import("fixture");
const Context = @import("context.zig").Context;
const query = @import("query.zig");
const symbols = @import("symbols.zig");
const test_clock = @import("test_clock.zig");

/// A JSON number, which a float with no fraction is written as.
fn numberOf(value: std.json.Value) f64 {
    return switch (value) {
        .float => |float| float,
        .integer => |integer| @floatFromInt(integer),
        else => std.math.nan(f64),
    };
}

/// A run of the injected fixture, its trace kept for queries, on the clock
/// the run read or on one the test sets.
const Traced = struct {
    arena_state: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    directory: []const u8,

    fn init(traced: *Traced) !void {
        traced.arena_state = .init(testing.allocator);
        traced.tmp = testing.tmpDir(.{});
        traced.directory = try traced.tmp.dir.realPathFileAlloc(testing.io, ".", traced.arena_state.allocator());
    }

    fn deinit(traced: *Traced) void {
        traced.tmp.cleanup();
        traced.arena_state.deinit();
    }

    /// Runs the fixture with `arguments`, writing `name`, and returns its path.
    fn record(traced: *Traced, name: []const u8, arguments: []const []const u8) ![]const u8 {
        const arena = traced.arena_state.allocator();
        const path = try std.fs.path.join(arena, &.{ traced.directory, name });
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(arena, &.{ fixture.injected_path, "--trace", path, "--data", traced.directory });
        try argv.appendSlice(arena, arguments);
        // Without a PATH, the fixture's deinit finds no zui-profile to open a viewer with.
        var environment: std.process.Environ.Map = .init(arena);
        const result = try std.process.run(arena, testing.io, .{ .argv = argv.items, .environ_map = &environment, .stdout_limit = .limited(1 << 16), .stderr_limit = .limited(1 << 16) });
        if (result.term != .exited or result.term.exited != 0) {
            std.debug.print("the fixture failed: {any}\n{s}\n", .{ result.term, result.stderr });
            return error.FixtureFailed;
        }
        return path;
    }

    /// Records as `record` does, with the trace retimed onto `clock`, for
    /// a test whose verdict rests on how long things took.
    fn recordOnClock(traced: *Traced, name: []const u8, arguments: []const []const u8, clock: test_clock.Clock) ![]const u8 {
        const arena = traced.arena_state.allocator();
        const path = try traced.record(name, arguments);
        const recorded = try Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 30));
        const retimed = try test_clock.retime(arena, recorded, clock);
        try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = path, .data = retimed });
        return path;
    }

    const Answer = struct { status: u8, text: []const u8 };

    fn ask(traced: *Traced, arguments: []const []const u8) !Answer {
        const arena = traced.arena_state.allocator();
        var out: Io.Writer.Allocating = .init(arena);
        var answers: Io.Reader = .fixed("");
        const context: Context = .{
            .io = testing.io,
            .arena = arena,
            .root = "/",
            .restore_path = "",
            .elevation = .{ .tee = &.{"tee"} },
            .answers = &answers,
            .out = &out.writer,
            .process_watch = .fromSeconds(0),
            .own_pid = null,
        };
        const status = try query.run(&context, arguments);
        return .{ .status = status, .text = out.written() };
    }

    fn askJson(traced: *Traced, arguments: []const []const u8) !std.json.Value {
        const answered = try traced.ask(arguments);
        if (answered.status != 0) {
            std.debug.print("query {s} answered {d}: {s}\n", .{ arguments[1], answered.status, answered.text });
            return error.TestQueryFailed;
        }
        return std.json.parseFromSliceLeaky(std.json.Value, traced.arena_state.allocator(), answered.text, .{});
    }
};

test "the slowest frame and why is one query: --explain-frame slowest" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const trace = try traced.recordOnClock("slow.trace", &.{ "--inject", "slow_function" }, .{});
    const explained = (try traced.askJson(&.{ trace, "--explain-frame", "slowest", "--json" })).object;
    const frame = explained.get("frame").?.integer;
    try testing.expect(@mod(frame, 10) == 9);
    try testing.expect(numberOf(explained.get("ms").?) >= 12);
    var found = false;
    for (explained.get("events").?.array.items) |event| {
        const fields = event.object;
        if (!std.mem.eql(u8, fields.get("kind").?.string, "zone")) continue;
        if (!std.mem.eql(u8, fields.get("name").?.string, "chartCourse")) continue;
        try testing.expectEqualStrings("ui", fields.get("thread").?.string);
        try testing.expectEqual(@as(f64, 12), numberOf(fields.get("ms").?));
        found = true;
    }
    try testing.expect(found);

    const text = try traced.ask(&.{ trace, "--explain-frame", "slowest" });
    try testing.expectEqual(@as(u8, 0), text.status);
    try testing.expect(std.mem.indexOf(u8, text.text, "zone chartCourse 12.") != null);
    const by_number = try traced.ask(&.{ trace, "--explain-frame", "9" });
    try testing.expect(std.mem.startsWith(u8, by_number.text, "frame 9: "));
    const past_the_end = try traced.ask(&.{ trace, "--explain-frame", "600" });
    try testing.expectEqual(@as(u8, 1), past_the_end.status);
}

test "the busiest function is one query: --top count" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const trace = try traced.record("clean.trace", &.{ "--inject", "none" });
    const top = (try traced.askJson(&.{ trace, "--top", "count", "--limit", "3", "--json" })).object;
    const zones = top.get("zones").?.array.items;
    try testing.expectEqual(@as(usize, 3), zones.len);
    try testing.expectEqualStrings("declareBerth", zones[0].object.get("name").?.string);
    try testing.expectEqual(@as(i64, 240), zones[0].object.get("count").?.integer);
    try testing.expect(top.get("functions") != null);
}

test "the waits on the UI thread are one query: --top waits" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const trace = try traced.record("wait.trace", &.{ "--inject", "ui_thread_read" });
    const waits = (try traced.askJson(&.{ trace, "--top", "waits", "--json" })).object.get("waits").?.array.items;
    if (waits.len == 0 or !symbols.reads_debug_information) return error.SkipZigTest;
    const wait = waits[0].object;
    try testing.expectEqualStrings("ui", wait.get("thread").?.string);
    try testing.expectEqualStrings("awaitTideReport", wait.get("location").?.object.get("function").?.string);
    try testing.expectEqual(@as(i64, 6), wait.get("count").?.integer);
    try testing.expectEqualStrings("fileReadPositional", wait.get("waited_for").?.string);
}

test "--top time, --zone and --frames answer in text and in the schema's shapes" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const trace = try traced.recordOnClock("slow.trace", &.{ "--inject", "slow_function" }, .{});
    const top = (try traced.askJson(&.{ trace, "--top", "time", "--json" })).object;
    const first = top.get("zones").?.array.items[0].object;
    try testing.expectEqualStrings("chartCourse", first.get("name").?.string);
    for ([_][]const u8{ "name", "kind", "thread", "location", "count", "total_ms", "self_ms", "median_us", "p95_us", "max_us", "ipc" }) |field| try testing.expect(first.get(field) != null);
    const text = try traced.ask(&.{ trace, "--top", "time", "--limit", "2" });
    try testing.expect(std.mem.indexOf(u8, text.text, "chartCourse (application, ui)") != null);

    const zone = (try traced.askJson(&.{ trace, "--zone", "chartCourse", "--json" })).object;
    try testing.expectEqual(@as(i64, 6), zone.get("distribution").?.object.get("count").?.integer);
    try testing.expectEqual(@as(f64, 12_000), numberOf(zone.get("distribution").?.object.get("median_us").?));
    const missing = try traced.ask(&.{ trace, "--zone", "noSuchZone" });
    try testing.expectEqual(@as(u8, 1), missing.status);

    const frames = (try traced.askJson(&.{ trace, "--frames", "8-10", "--json" })).object.get("frames").?.array.items;
    try testing.expectEqual(@as(usize, 3), frames.len);
    try testing.expectEqual(@as(i64, 9), frames[1].object.get("frame").?.integer);
    try testing.expectEqualStrings("chartCourse", frames[1].object.get("slowest_zones").?.array.items[0].object.get("name").?.string);
}

test "an unknown query and a trace of another version are refused in the spec's words" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const unknown = try traced.ask(&.{ "harbor.trace", "--slowest" });
    try testing.expectEqual(@as(u8, 2), unknown.status);
    try testing.expectEqualStrings("zui-profile: unknown query --slowest; the queries are --top, --zone, --frames, --explain-frame and --compare\n", unknown.text);
    const version_two: [16]u8 = "ZUIPROF\n".* ++ [_]u8{ 2, 0 } ++ [_]u8{0} ** 6;
    try traced.tmp.dir.writeFile(testing.io, .{ .sub_path = "harbor.trace", .data = &version_two });
    const path = try std.fs.path.join(traced.arena_state.allocator(), &.{ traced.directory, "harbor.trace" });
    const refused = try traced.ask(&.{ path, "--top", "time" });
    try testing.expectEqual(@as(u8, 1), refused.status);
    try testing.expect(std.mem.endsWith(u8, refused.text, "harbor.trace is format version 2; this zui-profile reads versions 1 to 1\n"));
    const bad_top = try traced.ask(&.{ path, "--top", "slowest" });
    try testing.expectEqual(@as(u8, 2), bad_top.status);
}

test "--compare calls nothing between two runs of one build, and calls a slowdown" {
    var traced: Traced = undefined;
    try traced.init();
    defer traced.deinit();
    const arguments: []const []const u8 = &.{ "--inject", "slow_function", "--frames", "200" };
    const chart_course_slower = test_clock.fixtureChargesSlowedDown("chartCourse", 30);
    const base = try traced.recordOnClock("base.trace", arguments, .{ .jitter_percent = 1, .seed = 1 });
    const again = try traced.recordOnClock("again.trace", arguments, .{ .jitter_percent = 1, .seed = 2 });
    const slower = try traced.recordOnClock("slower.trace", arguments, .{ .charges = &chart_course_slower, .jitter_percent = 1, .seed = 3 });

    const same = (try traced.askJson(&.{ again, "--compare", base, "--json" })).object;
    try testing.expectEqualStrings("none", same.get("frames").?.object.get("change").?.string);
    const judged = same.get("zones").?.array.items;
    try testing.expect(judged.len >= 2);
    for (judged) |zone| {
        if (!std.mem.eql(u8, zone.object.get("change").?.string, "none")) {
            std.debug.print("called a change in {s}: {d}\n", .{ zone.object.get("name").?.string, numberOf(zone.object.get("median_ratio").?) });
            return error.TestUnexpectedChange;
        }
    }

    const changed = (try traced.askJson(&.{ slower, "--compare", base, "--json" })).object;
    const course = for (changed.get("zones").?.array.items) |zone| {
        if (std.mem.eql(u8, zone.object.get("name").?.string, "chartCourse")) break zone.object;
    } else return error.TestExpectedZone;
    try testing.expectEqualStrings("slower", course.get("change").?.string);
    try testing.expect(numberOf(course.get("median_ratio").?) > 1.25 and numberOf(course.get("median_ratio").?) < 1.35);
    try testing.expect(numberOf(course.get("lower").?) > 1.02);
    const text = try traced.ask(&.{ slower, "--compare", base });
    try testing.expect(std.mem.indexOf(u8, text.text, "chartCourse (ui): 1.") != null);
    try testing.expect(std.mem.indexOf(u8, text.text, "slower") != null);
}

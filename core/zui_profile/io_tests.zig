const std = @import("std");
const builtin = @import("builtin");
const zui_profile = @import("zui_profile.zig");
const tests = @import("tests.zig");

const testing = std.testing;
const format = zui_profile.format;
const Profiler = zui_profile.Collector(true);
const Off = zui_profile.Collector(false);
const ids = zui_profile.zone_ids;
const Trace = tests.Trace;

/// One ring's records, in the order its thread wrote them.
const RingRecords = struct {
    records: [8192]format.Record = undefined,
    count: usize = 0,

    fn of(trace: *const Trace, ring: u16) RingRecords {
        var found: RingRecords = .{};
        for (trace.all()) |section| {
            if (section.known() != .chunk) continue;
            const chunk = format.Chunk.parse(section.payload).?;
            if (chunk.ring != ring) continue;
            for (0..chunk.count) |index| {
                if (found.count == found.records.len) return found;
                found.records[found.count] = chunk.record(index);
                found.count += 1;
            }
        }
        return found;
    }

    fn all(ring: *const RingRecords) []const format.Record {
        return ring.records[0..ring.count];
    }

    fn find(ring: *const RingRecords, kind: format.Kind, zone: ?u16, value: ?u32) ?usize {
        for (ring.all(), 0..) |record, index| {
            if (record.kind != kind) continue;
            if (zone) |wanted| if (record.zone != wanted) continue;
            if (value) |wanted| if (record.value != wanted) continue;
            return index;
        }
        return null;
    }
};

/// The records of every ring, wherever a thread wrote them.
fn findAnywhere(trace: *const Trace, kind: format.Kind, zone: ?u16, value: ?u32) ?format.Record {
    for (trace.all()) |section| {
        if (section.known() != .chunk) continue;
        const chunk = format.Chunk.parse(section.payload).?;
        for (0..chunk.count) |index| {
            const record = chunk.record(index);
            if (record.kind != kind) continue;
            if (zone) |wanted| if (record.zone != wanted) continue;
            if (value) |wanted| if (record.value != wanted) continue;
            return record;
        }
    }
    return null;
}

const manifest_bytes = "harbor manifest: 12 berths, 3 cranes\n";

fn loadManifest(io: std.Io, dir: std.Io.Dir, buffer: []u8) ![]u8 {
    try io.sleep(.fromMilliseconds(20), .awake);
    return dir.readFile(io, "manifest", buffer);
}

noinline fn addressAfterTheCall() usize {
    return @returnAddress();
}

const AwaitedManifest = struct {
    bytes: []u8,
    after_the_await: usize,
};

noinline fn awaitManifest(io: std.Io, dir: std.Io.Dir, buffer: []u8) !AwaitedManifest {
    var manifest = try io.concurrent(loadManifest, .{ io, dir, buffer });
    const bytes = try manifest.await(io);
    return .{ .bytes = bytes, .after_the_await = addressAfterTheCall() };
}

fn startRun(trace_bytes: *std.Io.Writer.Allocating, comptime config: zui_profile.Config) !void {
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, config);
}

test "a frame that awaits a slow read shows the spawn, the task's read, and the wait with its call site" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "manifest", .data = manifest_bytes });
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    const io = Profiler.Io(testing.io);
    var buffer: [128]u8 = undefined;
    const awaited = awaitManifest(io, tmp.dir, &buffer) catch |err| {
        Profiler.deinit();
        if (err == error.ConcurrencyUnavailable) return error.SkipZigTest;
        return err;
    };
    Profiler.deinit();
    try testing.expectEqualStrings(manifest_bytes, awaited.bytes);

    const trace: Trace = try .read(trace_bytes.written());
    try testing.expect(trace.capabilities() & (1 << @intFromEnum(format.Capability.io_wrapped)) != 0);
    const frame = RingRecords.of(&trace, 0);
    const spawned = frame.find(.spawn, ids.io("concurrent"), null).?;
    const task = frame.all()[spawned].value;
    try testing.expect(task != 0);

    const task_began = findAnywhere(&trace, .task_begin, ids.io("task"), task).?;
    const task_ended = findAnywhere(&trace, .task_end, ids.io("task"), task).?;
    try testing.expect(findAnywhere(&trace, .io_begin, ids.io("sleep"), task) != null);
    try testing.expect(findAnywhere(&trace, .io_end, null, manifest_bytes.len) != null);

    const await_began = frame.find(.await_begin, ids.io("await"), task).?;
    const await_ended = frame.find(.await_end, ids.io("await"), task).?;
    try testing.expect(await_began > spawned and await_ended > await_began);
    try testing.expect(task_ended.ticks > frame.all()[await_began].ticks);
    try testing.expect(task_began.ticks >= frame.all()[spawned].ticks);

    if (!Profiler.can_walk_frames) return;
    const awaiting_function = @intFromPtr(&awaitManifest);
    var at_the_call_site = false;
    var position: u8 = 0;
    for (frame.all()[await_began + 1 ..]) |record| {
        if (record.kind != .address) break;
        try testing.expectEqual(position, record.detail);
        try testing.expectEqual(ids.io("await"), record.zone);
        position += 1;
        if (record.ticks > awaiting_function and record.ticks < awaited.after_the_await) at_the_call_site = true;
    }
    try testing.expect(position > 0);
    try testing.expect(at_the_call_site);
}

const Answer = @typeInfo(@TypeOf(answerAfter)).@"fn".return_type.?;

noinline fn awaitThroughTheVtable(io: std.Io, answer: *std.Io.Future(Answer)) struct { after_the_await: usize } {
    io.vtable.await(io.userdata, answer.any_future.?, @ptrCast(&answer.result), .of(Answer));
    answer.any_future = null;
    return .{ .after_the_await = addressAfterTheCall() };
}

test "a wait's first address is where the wrapped await returns to, not a frame of the recorder" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    const io = Profiler.Io(testing.io);
    var answer = io.concurrent(answerAfter, .{ io, 7 }) catch {
        Profiler.deinit();
        return error.SkipZigTest;
    };
    const after_the_await = awaitThroughTheVtable(io, &answer).after_the_await;
    Profiler.deinit();
    try testing.expectEqual(@as(u32, 7), try answer.result);

    if (!Profiler.can_walk_frames) return;
    const trace: Trace = try .read(trace_bytes.written());
    const frame = RingRecords.of(&trace, 0);
    const await_began = frame.find(.await_begin, ids.io("await"), null).?;
    const first = frame.all()[await_began + 1];
    try testing.expectEqual(format.Kind.address, first.kind);
    try testing.expectEqual(@as(u8, 0), first.detail);
    try testing.expect(first.ticks > @intFromPtr(&awaitThroughTheVtable) and first.ticks <= after_the_await);
}

test "a wait deeper than wait_frames is counted as cut short, and a platform that cannot walk frames counts none" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8, .wait_frames = 1 });
    const io = Profiler.Io(testing.io);
    var answer = io.concurrent(answerAfter, .{ io, 7 }) catch {
        Profiler.deinit();
        return error.SkipZigTest;
    };
    _ = awaitThroughTheVtable(io, &answer);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const row = trace.limitRow(.wait_frames, format.whole_run).?;
    try testing.expectEqual(@as(u64, if (Profiler.can_walk_frames) 1 else 0), row.high_water);
    try testing.expectEqual(@as(u64, if (Profiler.can_walk_frames) 1 else 0), row.dropped);
}

test "two reads one after the other, neither waiting for the other, are in series on one thread" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "manifest", .data = manifest_bytes });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "icons", .data = "anchor buoy crane" });
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    const io = Profiler.Io(testing.io);
    var manifest: [128]u8 = undefined;
    var icons: [128]u8 = undefined;
    _ = try tmp.dir.readFile(io, "manifest", &manifest);
    _ = try tmp.dir.readFile(io, "icons", &icons);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const frame = RingRecords.of(&trace, 0);
    const first_read = frame.find(.io_end, null, manifest_bytes.len).?;
    const second_read = frame.find(.io_end, null, "anchor buoy crane".len).?;
    try testing.expect(second_read > first_read);
    const second_began = for (0..second_read) |back| {
        const index = second_read - 1 - back;
        const record = frame.all()[index];
        if (record.kind == .io_begin and record.zone == frame.all()[second_read].zone) break index;
    } else return error.TestExpectedBegin;
    try testing.expect(second_began > first_read);
    try testing.expect(frame.all()[second_began].ticks >= frame.all()[first_read].ticks);
    for (frame.all()) |record| {
        if (record.kind == .io_begin) try testing.expectEqual(@as(u32, 0), record.value);
        try testing.expect(record.kind != .spawn and record.kind != .await_begin);
    }
}

test "through the wrapper, an application reads the same bytes and gets the same errors" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "manifest", .data = manifest_bytes });
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    const io = Profiler.Io(testing.io);
    var wrapped_buffer: [128]u8 = undefined;
    var own_buffer: [128]u8 = undefined;
    const wrapped_read = try tmp.dir.readFile(io, "manifest", &wrapped_buffer);
    const own_read = try tmp.dir.readFile(testing.io, "manifest", &own_buffer);
    const wrapped_missing = tmp.dir.readFile(io, "no-such-manifest", &wrapped_buffer);
    const own_missing = tmp.dir.readFile(testing.io, "no-such-manifest", &own_buffer);
    var answer: [16]u8 = undefined;
    var wrapped_answer = io.async(answerAfter, .{ io, 42 });
    const wrapped_number = try wrapped_answer.await(io);
    _ = &answer;
    Profiler.deinit();

    try testing.expectEqualStrings(own_read, wrapped_read);
    try testing.expectError(error.FileNotFound, own_missing);
    try testing.expectError(error.FileNotFound, wrapped_missing);
    try testing.expectEqual(@as(u32, 42), wrapped_number);

    const trace: Trace = try .read(trace_bytes.written());
    const frame = RingRecords.of(&trace, 0);
    const failed = frame.find(.io_end, ids.io("dirOpenFile"), null);
    var found_failure = false;
    for (frame.all()[failed orelse 0 ..]) |record| {
        if (record.kind == .io_end and record.zone == ids.io("dirOpenFile") and record.detail == @intFromEnum(format.IoOutcome.failed)) found_failure = true;
    }
    try testing.expect(found_failure);
}

fn answerAfter(io: std.Io, number: u32) !u32 {
    try io.sleep(.fromMilliseconds(1), .awake);
    return number;
}

test "past max_wrapped_ios, Io returns inner and counts it; the same inner wraps to the same Io" {
    var vtable: std.Io.VTable = undefined;
    const other = tests.ioWithoutConcurrency(&vtable);
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 2, .max_wrapped_ios = 1 });
    const wrapped = Profiler.Io(testing.io);
    const again = Profiler.Io(testing.io);
    const of_wrapped = Profiler.Io(wrapped);
    const past_max = Profiler.Io(other);
    Profiler.deinit();

    try testing.expect(wrapped.vtable != testing.io.vtable);
    try testing.expectEqual(wrapped.userdata, again.userdata);
    try testing.expectEqual(wrapped.vtable, of_wrapped.vtable);
    try testing.expectEqual(other.vtable, past_max.vtable);
    try testing.expectEqual(other.userdata, past_max.userdata);
    const trace: Trace = try .read(trace_bytes.written());
    const row = trace.limitRow(.max_wrapped_ios, format.whole_run).?;
    try testing.expectEqual(@as(u64, 1), row.value);
    try testing.expectEqual(@as(u64, 1), row.high_water);
    try testing.expectEqual(@as(u64, 1), row.dropped);
}

test "without a run, and without the profiler, Io returns inner" {
    const unrecorded = Profiler.Io(testing.io);
    try testing.expectEqual(testing.io.vtable, unrecorded.vtable);
    const off = Off.Io(testing.io);
    comptime std.debug.assert(@TypeOf(off) == std.Io);
    try testing.expectEqual(testing.io.vtable, off.vtable);
    try testing.expectEqual(testing.io.userdata, off.userdata);
}

test "an await whose future the full table could not hold records task 0, and is counted" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8, .max_pending_tasks = 1 });
    const io = Profiler.Io(testing.io);
    var first = io.concurrent(answerAfter, .{ io, 1 }) catch {
        Profiler.deinit();
        return error.SkipZigTest;
    };
    var second = try io.concurrent(answerAfter, .{ io, 2 });
    try testing.expectEqual(@as(u32, 1), try first.await(io));
    try testing.expectEqual(@as(u32, 2), try second.await(io));
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const frame = RingRecords.of(&trace, 0);
    const first_task = frame.all()[frame.find(.spawn, ids.io("concurrent"), null).?].value;
    try testing.expect(frame.find(.await_begin, ids.io("await"), first_task) != null);
    try testing.expect(frame.find(.await_begin, ids.io("await"), 0) != null);
    const row = trace.limitRow(.max_pending_tasks, format.whole_run).?;
    try testing.expectEqual(@as(u64, 1), row.value);
    try testing.expectEqual(@as(u64, 1), row.high_water);
    try testing.expectEqual(@as(u64, 1), row.dropped);
}

fn countTo(io: std.Io, counted: *std.atomic.Value(u32)) std.Io.Cancelable!void {
    try io.sleep(.fromMilliseconds(1), .awake);
    _ = counted.fetchAdd(1, .monotonic);
}

test "a group's tasks are followed, and awaiting the group is a wait" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    const io = Profiler.Io(testing.io);
    var counted: std.atomic.Value(u32) = .init(0);
    var group: std.Io.Group = .init;
    group.async(io, countTo, .{ io, &counted });
    group.async(io, countTo, .{ io, &counted });
    try group.await(io);
    Profiler.deinit();

    try testing.expectEqual(@as(u32, 2), counted.load(.monotonic));
    const trace: Trace = try .read(trace_bytes.written());
    const frame = RingRecords.of(&trace, 0);
    var spawns: usize = 0;
    for (frame.all()) |record| {
        if (record.kind != .spawn or record.zone != ids.io("groupAsync")) continue;
        spawns += 1;
        try testing.expect(findAnywhere(&trace, .task_begin, ids.io("task"), record.value) != null);
        try testing.expect(findAnywhere(&trace, .task_end, ids.io("task"), record.value) != null);
    }
    try testing.expectEqual(@as(usize, 2), spawns);
    try testing.expectEqual(@as(u64, 2), trace.zoneNamed("groupAsync").?.calls);
    if (frame.find(.await_begin, ids.io("groupAwait"), 0)) |began| {
        try testing.expect(frame.find(.await_end, ids.io("groupAwait"), 0).? > began);
    }
}

test "on Linux, a thread that sleeps is switched off the processor and back" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 8 });
    for (0..5) |_| try testing.io.sleep(.fromMilliseconds(2), .awake);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    if (trace.capabilities() & (1 << @intFromEnum(format.Capability.scheduler_switches)) == 0) {
        std.debug.print("skipped: {s}\n", .{lackingReason(&trace, .scheduler_switches) orelse "perf_event_open refused"});
        return error.SkipZigTest;
    }
    var switched_out: usize = 0;
    var switched_in: usize = 0;
    var previous_ticks: u64 = 0;
    for (trace.all()) |section| {
        if (section.known() != .samples) continue;
        var samples = format.Samples.parse(section.payload).?;
        if (samples.ring != 0) continue;
        while (samples.next()) |sample| {
            switch (sample.kind) {
                .switched_out => switched_out += 1,
                .switched_in => switched_in += 1,
                else => continue,
            }
            try testing.expect(sample.ticks >= previous_ticks);
            previous_ticks = sample.ticks;
        }
        try testing.expectEqual(samples.count, samples.read);
    }
    try testing.expect(switched_out >= 5);
    try testing.expect(switched_in >= 5);
}

fn lackingReason(trace: *const Trace, capability: format.Capability) ?[]const u8 {
    var payload: format.Payload = .{ .bytes = trace.last(.capabilities).?.payload };
    _ = payload.int(u32);
    _ = payload.int(u8);
    while (payload.int(u8)) |bit| {
        const reason = payload.string() orelse return null;
        if (bit == @intFromEnum(capability)) return reason;
    }
    return null;
}

test "the host's wait for events is the operation wait_for_events on its thread, which no Io sees" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 10, .chunk_records = 1 << 10, .max_threads = 4 });
    const waiting = Profiler.waitForEvents();
    testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
    waiting.end();
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const entry = trace.zoneNamed("wait_for_events").?;
    try testing.expectEqual(ids.io("wait_for_events"), entry.id);
    try testing.expectEqual(format.ZoneKind.io, entry.kind);
    try testing.expectEqualStrings("host", entry.module);
    try testing.expectEqual(@as(u64, 1), entry.calls);
    const ring = RingRecords.of(&trace, 0);
    const began = ring.find(.io_begin, entry.id, null).?;
    const ended = ring.find(.io_end, entry.id, null).?;
    try testing.expect(ended > began);
    try testing.expectEqual(@as(usize, 1), trace.countRecords(.io_begin, entry.id));
}

const pool_threads = 24;
const zones_per_task = 50;

fn recordZonesInATask() void {
    for (0..zones_per_task) |_| {
        const zone = Profiler.zone(@src());
        zone.end();
    }
}

test "a thread of an Io's pool gives its ring back as its task ends, so many more threads than rings record and none drops" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try startRun(&trace_bytes, .{ .records_per_ring = 1 << 10, .chunk_records = 1 << 10, .max_threads = 3 });
    var threaded: std.Io.Threaded = undefined;
    for (0..pool_threads) |_| {
        threaded = .init(testing.allocator, .{});
        defer threaded.deinit();
        const io = Profiler.Io(threaded.io());
        var task = io.concurrent(recordZonesInATask, .{}) catch {
            Profiler.deinit();
            return error.SkipZigTest;
        };
        task.await(io);
    }
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const threads = trace.limitRow(.max_threads, format.whole_run).?;
    try testing.expectEqual(@as(u64, 0), threads.dropped);
    try testing.expect(threads.high_water <= 3);
    const zone = trace.zoneNamed("recordZonesInATask").?;
    try testing.expectEqual(@as(u64, pool_threads * zones_per_task), zone.calls);
    try testing.expectEqual(@as(usize, pool_threads * zones_per_task), trace.countRecords(.begin, zone.id));
    try testing.expectEqual(@as(usize, pool_threads * zones_per_task), trace.countRecords(.end, zone.id));
    var threads_named: usize = 0;
    for (trace.all()) |section| threads_named += @intFromBool(section.known() == .thread);
    try testing.expect(threads_named >= pool_threads);
}

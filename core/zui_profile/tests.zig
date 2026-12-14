const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_profile = @import("zui_profile.zig");

const testing = std.testing;
const format = zui_profile.format;
const Profiler = zui_profile.Collector(true);
const Off = zui_profile.Collector(false);
const ids = zui_profile.zone_ids;

const Text = zui_testing.FixedMetricsText(u16);
const Ui = zui.Context(.{
    .limits = .{ .max_elements = 16, .max_text_bytes = 256, .max_render_commands = 32, .measure_cache_entries = 16 },
    .Text = Text,
    .features = .{ .Tracer = Profiler.Tracer },
});

fn layOutHeader(ui: *Ui) void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    ui.text("harbor", .{});
}

fn runFrames(ui: *Ui, count: usize) void {
    for (0..count) |frame_number| {
        ui.beginFrame(&.{ .params = .{ .now = .fromNanoseconds(frame_number * std.time.ns_per_ms), .viewport = .{ 200, 100 } } });
        layOutHeader(ui);
        Profiler.mark("frame declared");
        const frame = ui.endFrame();
        Profiler.observe(Ui, &frame.diagnostics);
        ui.release(frame);
    }
}

pub const Trace = struct {
    sections: [512]format.Section = undefined,
    count: usize = 0,

    pub fn read(bytes: []const u8) !Trace {
        var reader = try format.open(bytes);
        var trace: Trace = .{};
        while (reader.next()) |section| {
            if (trace.count == trace.sections.len) return error.TooManySections;
            trace.sections[trace.count] = section;
            trace.count += 1;
        }
        return trace;
    }

    pub fn all(trace: *const Trace) []const format.Section {
        return trace.sections[0..trace.count];
    }

    pub fn first(trace: *const Trace, tag: format.Tag) ?format.Section {
        for (trace.all()) |section| if (section.known() == tag) return section;
        return null;
    }

    /// `CAPS` is written again at `deinit` when the run changed it, so the
    /// last one counts.
    pub fn last(trace: *const Trace, tag: format.Tag) ?format.Section {
        var found: ?format.Section = null;
        for (trace.all()) |section| {
            if (section.known() == tag) found = section;
        }
        return found;
    }

    pub fn zoneNamed(trace: *const Trace, name: []const u8) ?format.ZoneEntry {
        var table = format.ZoneTable.parse((trace.first(.zone_table) orelse return null).payload) orelse return null;
        while (table.next()) |entry| if (std.mem.eql(u8, entry.name, name)) return entry;
        return null;
    }

    pub fn countRecords(trace: *const Trace, kind: format.Kind, zone: u16) usize {
        var found: usize = 0;
        for (trace.all()) |section| {
            if (section.known() != .chunk) continue;
            const chunk = format.Chunk.parse(section.payload).?;
            for (0..chunk.count) |index| {
                const record = chunk.record(index);
                if (record.kind == kind and record.zone == zone) found += 1;
            }
        }
        return found;
    }

    fn droppedInGaps(trace: *const Trace) u64 {
        var dropped: u64 = 0;
        for (trace.all()) |section| {
            if (section.known() != .chunk) continue;
            const chunk = format.Chunk.parse(section.payload).?;
            for (0..chunk.count) |index| {
                const record = chunk.record(index);
                if (record.kind == .gap) dropped += record.value;
            }
        }
        return dropped;
    }

    pub fn limitRow(trace: *const Trace, row: format.CapacityRow, ring: u16) ?format.LimitRow {
        var rows = format.LimitRows.parse((trace.first(.limits) orelse return null).payload);
        while (rows.next()) |found| if (found.row == row and found.ring == ring) return found;
        return null;
    }

    pub fn capabilities(trace: *const Trace) u32 {
        var payload: format.Payload = .{ .bytes = trace.last(.capabilities).?.payload };
        return payload.int(u32).?;
    }
};

pub fn ioWithoutConcurrency(vtable: *std.Io.VTable) std.Io {
    vtable.* = testing.io.vtable.*;
    vtable.concurrent = std.Io.failingConcurrent;
    return .{ .userdata = testing.io.userdata, .vtable = vtable };
}

const GatedWriter = struct {
    interface: std.Io.Writer = .{ .vtable = &.{ .drain = drain }, .buffer = &.{} },
    inner: *std.Io.Writer,
    open: std.atomic.Value(bool) = .init(true),
    held: std.atomic.Value(bool) = .init(false),

    fn drain(writer: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
        const self: *GatedWriter = @alignCast(@fieldParentPtr("interface", writer));
        while (!self.open.load(.acquire)) {
            self.held.store(true, .release);
            testing.io.sleep(.fromMilliseconds(1), .awake) catch return error.WriteFailed;
        }
        return self.inner.writeSplat(data, splat);
    }
};

test "without the profiler, its types are empty and its tracer is void" {
    try testing.expectEqual(void, Off.Tracer);
    try testing.expectEqual(void, Off.TracerOver(void));
    try testing.expectEqual(@as(usize, 0), @sizeOf(Off.Zone));
    try testing.expectEqual(@as(usize, 0), @typeInfo(Off.Zone).@"struct".fields.len);
    const zone = Off.zone(@src());
    zone.end();
    try testing.expectEqual(@as(usize, 0), @sizeOf(Off.EventWait));
    const waiting = Off.waitForEvents();
    waiting.end();
    Off.mark("nothing");
    try Off.init(testing.allocator, testing.io, .{ .path = "never-written.trace" }, .{});
    Off.deinit();
    try testing.expectEqual(@as(u64, 0), Off.frameTimes().get(.end_frame));
    const io = Off.Io(testing.io);
    comptime std.debug.assert(@TypeOf(io) == std.Io);
    try testing.expectEqual(testing.io.vtable, io.vtable);
    try testing.expectEqual(testing.io.userdata, io.userdata);
    try testing.expectEqual(zui_profile.enabled, zui_profile.Tracer != void);
}

test "an application's frames write a trace the reader parses, with zui's zones and its own" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .name = "harbor", .commit = "abc123", .records_per_ring = 1 << 12, .max_threads = 4 });
    var text: Text = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    runFrames(&ui, 5);
    ui.deinit(testing.allocator);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const sections = trace.all();
    try testing.expectEqual(format.Tag.run, sections[0].known().?);
    try testing.expectEqual(format.Tag.end, sections[sections.len - 1].known().?);
    for ([_]format.Tag{ .machine, .capabilities, .calibration_at_init, .cost, .modules, .thread, .chunk, .zone_table, .calibration_at_deinit, .limits }) |tag| {
        if (trace.first(tag) == null) {
            std.debug.print("no {s} section\n", .{@tagName(tag)});
            return error.TestExpectedSection;
        }
    }

    var run_payload: format.Payload = .{ .bytes = trace.first(.run).?.payload };
    _ = run_payload.bytesOf(8 + 4 + 8 + 1 + 1 + format.capacity_count * 4).?;
    try testing.expectEqualStrings("harbor", run_payload.string().?);
    try testing.expectEqualStrings("abc123", run_payload.string().?);
    const run = format.RunInfo.parse(trace.first(.run).?.payload).?;
    try testing.expectEqualStrings("Config.name", run.name_source);
    try testing.expectEqualStrings("Config.commit", run.commit_source);

    for ([_]zui.TraceZone{ .begin_frame, .end_frame, .emit }) |core_zone| {
        const entry = trace.zoneNamed(@tagName(core_zone)).?;
        try testing.expectEqual(ids.core(core_zone), entry.id);
        try testing.expectEqual(format.ZoneKind.core, entry.kind);
        try testing.expectEqual(@as(u64, 5), entry.calls);
        try testing.expectEqual(@as(usize, 5), trace.countRecords(.begin, entry.id));
        try testing.expectEqual(@as(usize, 5), trace.countRecords(.end, entry.id));
    }

    const header = trace.zoneNamed("layOutHeader").?;
    try testing.expectEqual(format.ZoneKind.application_zone, header.kind);
    try testing.expectEqualStrings("tests.zig", header.file);
    try testing.expectEqual(@as(u32, 21), header.line);
    try testing.expectEqual(@as(u64, 5), header.calls);
    try testing.expectEqual(@as(usize, 5), trace.countRecords(.begin, header.id));
    try testing.expectEqual(@as(usize, 5), trace.countRecords(.end, header.id));

    const declared = trace.zoneNamed("frame declared").?;
    try testing.expectEqual(format.ZoneKind.mark, declared.kind);
    try testing.expectEqual(@as(usize, 5), trace.countRecords(.mark, declared.id));

    const elements = trace.zoneNamed("max_elements").?;
    try testing.expectEqual(format.ZoneKind.limit, elements.kind);
    try testing.expectEqual(@as(u64, 16), elements.value);
    try testing.expectEqual(@as(usize, 1), trace.countRecords(.usage, elements.id));
    for ([_]zui.Limit{ .measure_cache_entries, .string_cache_entries }) |occupied| {
        try testing.expect(trace.countRecords(.usage, ids.limit(occupied)) >= 1);
    }

    try testing.expectEqual(@as(usize, 1), trace.countRecords(.begin, ids.collector(.profile_calibration)));
    var cost: format.Payload = .{ .bytes = trace.first(.cost).?.payload };
    try testing.expectEqual(@as(u16, 10), cost.int(u16).?);
    try testing.expectEqual(@as(u16, 100), cost.int(u16).?);
    for (0..10) |_| try testing.expect(cost.int(u64).? > 0);
    try testing.expectEqual(@as(u64, 0), trace.droppedInGaps());
}

test "a run whose Config names no application takes the executable's name, and RUN says where each came from or why not" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 2 });
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const run = format.RunInfo.parse(trace.first(.run).?.payload).?;
    const file_name = std.fs.path.basename(run.executable_path);
    try testing.expectEqualStrings(if (builtin.os.tag == .windows) std.fs.path.stem(file_name) else file_name, run.name);
    try testing.expectEqualStrings("the executable's name", run.name_source);
    if (run.commit.len > 0) {
        try testing.expectEqualStrings("git, at build time", run.commit_source);
    } else {
        try testing.expect(run.commit_source.len > 0);
    }
}

test "the trace's ticks rise through each frame" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 1 << 12, .max_threads = 4 });
    var text: Text = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    runFrames(&ui, 2);
    const times = Profiler.frameTimes();
    ui.deinit(testing.allocator);
    Profiler.deinit();

    try testing.expect(times.get(.end_frame) > 0);
    try testing.expect(times.get(.end_frame) >= times.get(.emit));

    const trace: Trace = try .read(trace_bytes.written());
    var previous: u64 = 0;
    for (trace.all()) |section| {
        if (section.known() != .chunk) continue;
        const chunk = format.Chunk.parse(section.payload).?;
        if (chunk.ring != 0) continue;
        for (0..chunk.count) |index| {
            const record = chunk.record(index);
            if (record.kind != .begin and record.kind != .end) continue;
            try testing.expect(record.ticks >= previous);
            previous = record.ticks;
        }
    }
}

test "a reader refuses a trace of an unknown version, and bytes that are not a trace" {
    var bytes: [16]u8 = undefined;
    @memcpy(bytes[0..8], &format.magic);
    std.mem.writeInt(u16, bytes[8..10], 2, .little);
    @memset(bytes[10..], 0);
    var message: [128]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&message);
    try testing.expectError(error.UnknownVersion, format.open(&bytes));
    try format.writeRefusal(&writer, "harbor.trace", &bytes, error.UnknownVersion);
    try testing.expectEqualStrings("zui-profile: harbor.trace is format version 2; this zui-profile reads versions 1 to 1", writer.buffered());

    writer = .fixed(&message);
    try testing.expectError(error.NotATrace, format.open("not a trace at all"));
    try format.writeRefusal(&writer, "harbor.trace", "not a trace at all", error.NotATrace);
    try testing.expectEqualStrings("zui-profile: harbor.trace is not a zui_profile trace", writer.buffered());
}

test "a reader skips a section it does not know and stops at one cut short" {
    var bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer bytes.deinit();
    const out = &bytes.writer;
    try out.writeStruct(format.Header{}, .little);
    try out.writeStruct(format.SectionHeader{ .tag = "NEW!".*, .length = 3 }, .little);
    try out.writeAll("abc");
    try format.writePadding(out, 3);
    try format.writeSectionHeader(out, .end, 0);
    try format.writeSectionHeader(out, .chunk, 64);

    var reader = try format.open(bytes.written());
    const unknown = reader.next().?;
    try testing.expectEqual(null, unknown.known());
    try testing.expectEqualStrings("abc", unknown.payload);
    try testing.expectEqual(format.Tag.end, reader.next().?.known().?);
    try testing.expectEqual(null, reader.next());
}

test "a writer held back drops records and counts them, and recording never waits" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    var gated: GatedWriter = .{ .inner = &trace_bytes.writer };
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &gated.interface }, .{ .records_per_ring = 64, .chunk_records = 64, .writer_interval_ns = std.time.ns_per_ms, .max_threads = 4 });
    gated.open.store(false, .release);
    var waited_ms: u32 = 0;
    while (!gated.held.load(.acquire) and waited_ms < 1000) : (waited_ms += 1) try testing.io.sleep(.fromMilliseconds(1), .awake);
    const zones = 10_000;
    for (0..zones) |_| {
        const zone = Profiler.zone(@src());
        zone.end();
    }
    gated.open.store(true, .release);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    if (trace.capabilities() & (1 << @intFromEnum(format.Capability.writer)) != 0) try testing.expect(gated.held.load(.acquire));
    const ring = trace.limitRow(.records_per_ring, 0).?;
    try testing.expect(ring.dropped > 0);
    try testing.expectEqual(ring.dropped, trace.droppedInGaps());
    try testing.expect(ring.high_water <= 64);
    const entry = trace.zoneNamed("test.a writer held back drops records and counts them, and recording never waits").?;
    try testing.expectEqual(@as(u64, zones), entry.calls);
    const kept = trace.countRecords(.begin, entry.id) + trace.countRecords(.end, entry.id);
    try testing.expect(kept < 2 * zones);
}

test "with an Io that runs nothing concurrently, flush copies the rings" {
    var vtable: std.Io.VTable = undefined;
    const io = ioWithoutConcurrency(&vtable);
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 1 << 10, .chunk_records = 1 << 10, .max_threads = 2 });
    const opening_length = trace_bytes.written().len;
    Profiler.mark("before the flush");
    Profiler.flush();
    const flushed_length = trace_bytes.written().len;
    Profiler.deinit();

    try testing.expect(flushed_length > opening_length);
    const trace: Trace = try .read(trace_bytes.written());
    try testing.expectEqual(@as(u32, 0), trace.capabilities() & (1 << @intFromEnum(format.Capability.writer)));
    try testing.expectEqual(@as(u64, 1), trace.zoneNamed("profile_flush").?.calls);
    try testing.expectEqual(@as(usize, 1), trace.countRecords(.mark, trace.zoneNamed("before the flush").?.id));
}

test "nothing is allocated after init, and deinit frees what init allocated" {
    var counting: std.testing.FailingAllocator = .init(testing.allocator, .{});
    const gpa = counting.allocator();
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(gpa, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 2, .max_zones = 2 });
    const allocations = counting.allocations;
    var text: Text = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    runFrames(&ui, 50);
    var cache: [32]u8 = undefined;
    Profiler.region("cache", &cache);
    Profiler.flush();
    ui.deinit(testing.allocator);
    try testing.expectEqual(allocations, counting.allocations);
    Profiler.deinit();
    try testing.expectEqual(counting.allocations, counting.deallocations);
}

test "a second init is refused until deinit, and an output that cannot be made fails init" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 1 });
    try testing.expectError(error.AlreadyRunning, Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{}));
    Profiler.deinit();
    try testing.expectError(error.OutputUnavailable, Profiler.init(testing.allocator, testing.io, .{ .path = "no/such/directory/zui-profile.trace" }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 1 }));
    try testing.expectError(error.OutOfMemory, Profiler.init(testing.failing_allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 1 }));
}

fn zoneOnAnotherSite() void {
    const zone = Profiler.zone(@src());
    zone.end();
}

fn recordOnAnotherThread() void {
    for (0..5) |_| zoneOnAnotherSite();
}

test "call sites past max_zones and threads past max_threads record nothing and are counted" {
    var vtable: std.Io.VTable = undefined;
    const io = ioWithoutConcurrency(&vtable);
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 1, .max_zones = 1 });
    Profiler.mark("the one site kept");
    zoneOnAnotherSite();
    zoneOnAnotherSite();
    const thread = try std.Thread.spawn(.{}, recordOnAnotherThread, .{});
    thread.join();
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    try testing.expect(trace.zoneNamed("the one site kept") != null);
    try testing.expectEqual(null, trace.zoneNamed("zoneOnAnotherSite"));
    try testing.expectEqual(@as(u64, 4), trace.limitRow(.max_zones, format.whole_run).?.dropped);
    const threads = trace.limitRow(.max_threads, format.whole_run).?;
    try testing.expectEqual(@as(u64, 1), threads.value);
    try testing.expectEqual(@as(u64, 10), threads.dropped);
}

test "a region records the addresses it spans" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 64, .chunk_records = 64, .max_threads = 1, .max_regions = 1 });
    var cache: [48]u8 = undefined;
    Profiler.region("thumbnail cache", &cache);
    Profiler.region("thumbnail cache", &cache);
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    const entry = trace.zoneNamed("thumbnail cache").?;
    try testing.expectEqual(format.ZoneKind.region, entry.kind);
    try testing.expectEqual(@as(u64, 1), trace.limitRow(.max_regions, format.whole_run).?.dropped);
    var addresses: [2]u64 = undefined;
    var found: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .chunk) continue;
        const chunk = format.Chunk.parse(section.payload).?;
        for (0..chunk.count) |index| {
            const record = chunk.record(index);
            if (record.kind != .region) continue;
            addresses[record.detail] = record.ticks;
            found += 1;
        }
    }
    try testing.expectEqual(@as(usize, 2), found);
    try testing.expectEqual(@as(u64, @intFromPtr(&cache)), addresses[0]);
    try testing.expectEqual(@as(u64, @intFromPtr(&cache) + cache.len), addresses[1]);
}

const CountingTracer = struct {
    var open: i32 = 0;
    var begun: u32 = 0;

    pub fn zuiBegin(comptime _: zui.TraceZone) u8 {
        open += 1;
        begun += 1;
        return 7;
    }

    pub fn zuiEnd(span: u8) void {
        std.debug.assert(span == 7);
        open -= 1;
    }
};

test "TracerOver passes each zone on to the tracer it wraps" {
    const Wrapped = zui.Context(.{ .limits = .{ .max_elements = 8 }, .features = .{ .Tracer = Profiler.TracerOver(CountingTracer) } });
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 1 << 10, .chunk_records = 1 << 10, .max_threads = 2 });
    var ui: Wrapped = try .init(testing.allocator, testing.io);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 100, 100 } } });
    ui.release(ui.endFrame());
    ui.deinit(testing.allocator);
    Profiler.deinit();

    try testing.expectEqual(@as(i32, 0), CountingTracer.open);
    const trace: Trace = try .read(trace_bytes.written());
    try testing.expectEqual(@as(u64, 1), trace.zoneNamed("begin_frame").?.calls);
    try testing.expect(CountingTracer.begun >= 2);
}

test "zones before init and after deinit record nothing" {
    const before = Profiler.zone(@src());
    before.end();
    Profiler.mark("before");
    try testing.expectEqual(@as(u64, 0), Profiler.frameTimes().get(.begin_frame));
    try testing.expectEqual(@as(f64, 0), Profiler.ownCost().ticks_per_zone);
}

test "the present CPUs are counted from the ranges /sys lists, and a malformed list counts none" {
    const system = zui_profile.machine;
    try testing.expectEqual(@as(?u32, 20), system.parsePresentCpus("0-19"));
    try testing.expectEqual(@as(?u32, 3), system.parsePresentCpus("0,2-3"));
    try testing.expectEqual(@as(?u32, 8), system.parsePresentCpus("0-3,8-11"));
    try testing.expectEqual(@as(?u32, 1), system.parsePresentCpus("0"));
    try testing.expectEqual(@as(?u32, null), system.parsePresentCpus("5-3"));
    try testing.expectEqual(@as(?u32, null), system.parsePresentCpus("0-4294967295"));
    try testing.expectEqual(@as(?u32, null), system.parsePresentCpus("0-x"));
    try testing.expectEqual(@as(?u32, null), system.parsePresentCpus("a"));
}

test "a cache's size is read in bytes from the K and M that /sys writes" {
    const system = zui_profile.machine;
    try testing.expectEqual(@as(?u32, 32 * 1024), system.parseCacheSize("32K"));
    try testing.expectEqual(@as(?u32, 1024 * 1024), system.parseCacheSize("1024K"));
    try testing.expectEqual(@as(?u32, 20 * 1024 * 1024), system.parseCacheSize("20M"));
    try testing.expectEqual(@as(?u32, 64), system.parseCacheSize("64"));
    try testing.expectEqual(@as(?u32, null), system.parseCacheSize(""));
    try testing.expectEqual(@as(?u32, null), system.parseCacheSize("K"));
    try testing.expectEqual(@as(?u32, null), system.parseCacheSize("5000M"));
}

test "a CPU is the first sibling only when its core's list starts with it" {
    const system = zui_profile.machine;
    try testing.expect(system.isFirstSibling(0, "0,10"));
    try testing.expect(!system.isFirstSibling(10, "0,10"));
    try testing.expect(system.isFirstSibling(3, "3"));
    try testing.expect(system.isFirstSibling(2, "2-3\n"));
    try testing.expect(!system.isFirstSibling(3, "2-3"));
    try testing.expect(!system.isFirstSibling(0, ""));
    try testing.expect(!system.isFirstSibling(0, "x"));
}

test "the cache sizes take L1 from the data cache, L2 as it is and the last level from the highest level that holds data" {
    const CacheSizes = zui_profile.machine.CacheSizes;
    var sizes: CacheSizes = .{};
    sizes.include(1, "Data", 48 * 1024);
    sizes.include(1, "Instruction", 32 * 1024);
    sizes.include(2, "Unified", 1280 * 1024);
    sizes.include(3, "Unified", 20 * 1024 * 1024);
    try testing.expectEqual(@as(u32, 48 * 1024), sizes.l1d_bytes);
    try testing.expectEqual(@as(u32, 1280 * 1024), sizes.l2_bytes);
    try testing.expectEqual(@as(u32, 20 * 1024 * 1024), sizes.last_level_bytes);

    var without_third_level: CacheSizes = .{};
    without_third_level.include(1, "Instruction", 32 * 1024);
    without_third_level.include(1, "Data", 32 * 1024);
    without_third_level.include(2, "Unified", 256 * 1024);
    try testing.expectEqual(@as(u32, 256 * 1024), without_third_level.last_level_bytes);

    var instruction_only: CacheSizes = .{};
    instruction_only.include(1, "Instruction", 32 * 1024);
    try testing.expectEqual(@as(u32, 0), instruction_only.l1d_bytes);
    try testing.expectEqual(@as(u32, 0), instruction_only.last_level_bytes);
}

test "the brand of a processor is written out of CPUID's words without its padding" {
    const text = "  Example(R) CPU @ 3.00GHz";
    var padded = [_]u8{0} ** 48;
    @memcpy(padded[0..text.len], text);
    var leaves: [3]zui_profile.machine.CpuidLeaf = undefined;
    for (&leaves, 0..) |*leaf, part| {
        const register = padded[part * 16 ..][0..16];
        leaf.* = .{
            .eax = std.mem.readInt(u32, register[0..4], .little),
            .ebx = std.mem.readInt(u32, register[4..8], .little),
            .ecx = std.mem.readInt(u32, register[8..12], .little),
            .edx = std.mem.readInt(u32, register[12..16], .little),
        };
    }
    var buffer: [48]u8 = undefined;
    try testing.expectEqualStrings("Example(R) CPU @ 3.00GHz", zui_profile.machine.brandFromCpuidLeaves(leaves, &buffer));
}

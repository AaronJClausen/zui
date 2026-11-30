const std = @import("std");
const builtin = @import("builtin");
const zui_profile = @import("zui_profile.zig");
const modules = @import("modules.zig");
const perf_events = @import("perf_events.zig");
const tests = @import("tests.zig");

const testing = std.testing;
const format = zui_profile.format;
const Profiler = zui_profile.Collector(true);
const Trace = tests.Trace;

const frames_walked = !builtin.omit_frame_pointer and switch (builtin.cpu.arch) {
    .x86, .x86_64, .aarch64 => true,
    else => false,
};

fn lacking(trace: *const Trace, capability: format.Capability) ?[]const u8 {
    var payload: format.Payload = .{ .bytes = trace.last(.capabilities).?.payload };
    _ = payload.int(u32);
    _ = payload.int(u8);
    while (payload.int(u8)) |bit| {
        const reason = payload.string() orelse return null;
        if (bit == @intFromEnum(capability)) return reason;
    }
    return null;
}

fn counterReading(trace: *const Trace) format.CounterReading {
    var payload: format.Payload = .{ .bytes = trace.last(.capabilities).?.payload };
    _ = payload.int(u32);
    return @enumFromInt(payload.int(u8).?);
}

fn countedNoLoad(trace: *const Trace) bool {
    const reason = lacking(trace, .precise_loads) orelse return false;
    return std.mem.indexOf(u8, reason, "counted no load") != null;
}

fn has(trace: *const Trace, capability: format.Capability) bool {
    return trace.capabilities() & (@as(u32, 1) << @intFromEnum(capability)) != 0;
}

/// Skips a test whose capability the kernel or the processor refused,
/// saying why.
fn requireOrSkip(trace: *const Trace, capability: format.Capability) !void {
    if (has(trace, capability)) return;
    std.debug.print("skipped: {s}\n", .{lacking(trace, capability) orelse "no reason given"});
    return error.SkipZigTest;
}

/// The counts read at a zone's begin and at its end, by counter number,
/// from ring 0's records: each counter record belongs to the boundary
/// before it, its high half to the last `counter_high` of its counter.
const ZoneCounts = struct {
    began: [7]?u64 = @splat(null),
    ended: [7]?u64 = @splat(null),

    fn of(trace: *const Trace, zone: u16) ZoneCounts {
        var counts: ZoneCounts = .{};
        var highs: [7]u64 = @splat(0);
        var boundary: ?format.Record = null;
        for (trace.all()) |section| {
            if (section.known() != .chunk) continue;
            const chunk = format.Chunk.parse(section.payload).?;
            if (chunk.ring != 0) continue;
            for (0..chunk.count) |index| {
                const record = chunk.record(index);
                switch (record.kind) {
                    .begin, .end => boundary = record,
                    .counter_high => highs[record.detail] = record.value,
                    .counter => {
                        const at = boundary orelse continue;
                        if (at.zone != zone) continue;
                        const value = highs[record.detail] << 32 | record.value;
                        if (at.kind == .begin) counts.began[record.detail] = value else counts.ended[record.detail] = value;
                    },
                    else => boundary = null,
                }
            }
        }
        return counts;
    }

    fn delta(counts: ZoneCounts, counter: zui_profile.Counter) ?u64 {
        const number = @intFromEnum(counter);
        return (counts.ended[number] orelse return null) -% (counts.began[number] orelse return null);
    }
};

fn countRecordsOfKind(trace: *const Trace, kind: format.Kind) usize {
    var found: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .chunk) continue;
        const chunk = format.Chunk.parse(section.payload).?;
        for (0..chunk.count) |index| found += @intFromBool(chunk.record(index).kind == kind);
    }
    return found;
}

fn countSamplesOfKind(trace: *const Trace, kind: format.SampleKind) usize {
    var found: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .samples) continue;
        var samples = format.Samples.parse(section.payload).?;
        while (samples.next()) |sample| found += @intFromBool(sample.kind == kind);
    }
    return found;
}

/// The loads sampled in each array's region, and the slowest of those in
/// the large one, in cycles.
const SampledLoads = struct {
    in_large: usize = 0,
    in_small: usize = 0,
    slowest_in_large: u32 = 0,

    fn of(trace: *const Trace) SampledLoads {
        const large_range = regionOf(trace, "the large array").?;
        const small_range = regionOf(trace, "the packed array").?;
        var loads: SampledLoads = .{};
        for (trace.all()) |section| {
            if (section.known() != .samples) continue;
            var samples = format.Samples.parse(section.payload).?;
            while (samples.next()) |sample| {
                if (sample.kind != .load) continue;
                if (sample.address >= large_range[0] and sample.address < large_range[1]) {
                    loads.in_large += 1;
                    loads.slowest_in_large = @max(loads.slowest_in_large, sample.weight);
                }
                if (sample.address >= small_range[0] and sample.address < small_range[1]) loads.in_small += 1;
            }
        }
        return loads;
    }
};

/// On a loaded machine the processor can count no load for hundreds of
/// milliseconds or for seconds, the event on the processor all the while,
/// so a run that sampled no load in either array is recorded again until
/// this has passed.
const longest_wait_for_sampled_loads_ns = std.time.ns_per_s;

/// Records `loadFromBothArrays` under a collector of `config`, again while
/// no load was sampled in either array, whether the trace has precise loads
/// or lacks them because the processor counted none.
fn recordUntilLoadsSampled(
    trace_bytes: *std.Io.Writer.Allocating,
    comptime config: zui_profile.Config,
    large: []const u8,
    small: []const u8,
    loadFromBothArrays: fn ([]const u8, []const u8) void,
) !Trace {
    const began = std.Io.Timestamp.now(testing.io, .awake).toNanoseconds();
    while (true) {
        trace_bytes.clearRetainingCapacity();
        try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, config);
        Profiler.region("the large array", large);
        Profiler.region("the packed array", small);
        loadFromBothArrays(large, small);
        Profiler.deinit();

        const trace: Trace = try .read(trace_bytes.written());
        const waited = std.Io.Timestamp.now(testing.io, .awake).toNanoseconds() - began;
        if (waited >= longest_wait_for_sampled_loads_ns) return trace;
        if (has(&trace, .precise_loads)) {
            const loads: SampledLoads = .of(&trace);
            if (loads.in_large + loads.in_small > 0) return trace;
        } else if (!countedNoLoad(&trace)) return trace;
    }
}

fn regionOf(trace: *const Trace, label: []const u8) ?[2]u64 {
    const entry = trace.zoneNamed(label) orelse return null;
    var range: [2]u64 = undefined;
    var found: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .chunk) continue;
        const chunk = format.Chunk.parse(section.payload).?;
        for (0..chunk.count) |index| {
            const record = chunk.record(index);
            if (record.kind != .region or record.zone != entry.id) continue;
            range[record.detail] = record.ticks;
            found += 1;
        }
    }
    return if (found == 2) range else null;
}

const strided_bytes = 64 * 1024 * 1024;
const packed_bytes = 16 * 1024;
/// A page and a line, so no prefetcher follows it and each load lands on
/// a line of its own.
const stride = 4096 + 64;
const loads_per_zone = 1 << 19;

/// The same loads over either array: each a line on from the one before,
/// wrapping within the array.
fn loadEvery(bytes: []const u8, step: usize) u64 {
    var sum: u64 = 0;
    var at: usize = 0;
    for (0..loads_per_zone) |_| {
        const byte: *const volatile u8 = &bytes[at];
        sum +%= byte.*;
        at = (at + step) & (bytes.len - 1);
    }
    return sum;
}

noinline fn loadAcrossTheLargeArray(bytes: []const u8) u64 {
    const zone = Profiler.zone(@src());
    defer zone.end();
    return loadEvery(bytes, stride);
}

noinline fn loadFromThePackedArray(bytes: []const u8) u64 {
    const zone = Profiler.zone(@src());
    defer zone.end();
    return loadEvery(bytes, 64);
}

fn strideFourTimesThenLoadPacked(large: []const u8, small: []const u8) void {
    var sum: u64 = 0;
    for (0..4) |_| sum +%= loadAcrossTheLargeArray(large);
    sum +%= loadFromThePackedArray(small);
    std.mem.doNotOptimizeAway(sum);
}

fn strideFor200MillisecondsThenLoadPacked(large: []const u8, small: []const u8) void {
    var sum: u64 = 0;
    const began = std.Io.Timestamp.now(testing.io, .awake).toNanoseconds();
    while (std.Io.Timestamp.now(testing.io, .awake).toNanoseconds() - began < 200 * std.time.ns_per_ms) sum +%= loadAcrossTheLargeArray(large);
    sum +%= loadFromThePackedArray(small);
    std.mem.doNotOptimizeAway(sum);
}

/// Unlike a rate per instruction, the same in every optimize mode and under
/// a sanitizer, which adds instructions to every load.
fn missesPerLoad(counts: ZoneCounts) f64 {
    const misses: f64 = @floatFromInt(counts.delta(.llc_misses).?);
    return misses / @as(f64, @floatFromInt(loads_per_zone));
}

fn missesPerThousandInstructions(counts: ZoneCounts) f64 {
    const misses: f64 = @floatFromInt(counts.delta(.llc_misses).?);
    const instructions: f64 = @floatFromInt(@max(counts.delta(.instructions).?, 1));
    return 1000 * misses / instructions;
}

test "a loop striding across a large array misses the last-level cache far more often than the same loads from a packed one" {
    const large = try testing.allocator.alloc(u8, strided_bytes);
    defer testing.allocator.free(large);
    @memset(large, 1);
    var small: [packed_bytes]u8 = @splat(1);
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    const trace = try recordUntilLoadsSampled(&trace_bytes, .{
        .records_per_ring = 1 << 12,
        .max_threads = 4,
        .counters = .initMany(&.{ .cycles, .instructions, .l1d_read_misses, .llc_misses }),
        .sampling = .{ .frequency_hz = 4000, .bytes_per_thread = 256 * 1024 },
    }, large, &small, strideFourTimesThenLoadPacked);
    try requireOrSkip(&trace, .counters);
    try testing.expect(counterReading(&trace) != .none);
    if (builtin.cpu.arch == .x86_64 and counterReading(&trace) != .rdpmc) std.debug.print("the counters were read by a system call: rdpmc is not allowed\n", .{});

    var cost: format.Payload = .{ .bytes = trace.first(.cost).?.payload };
    _ = cost.bytesOf(4 + 10 * 8).?;
    try testing.expectEqual(@as(u16, 10), cost.int(u16).?);
    try testing.expectEqual(@as(u16, 100), cost.int(u16).?);
    for (0..10) |_| try testing.expect(cost.int(u64).? > 0);

    const strided = ZoneCounts.of(&trace, trace.zoneNamed("loadAcrossTheLargeArray").?.id);
    const packed_counts = ZoneCounts.of(&trace, trace.zoneNamed("loadFromThePackedArray").?.id);
    try testing.expect(strided.delta(.instructions).? >= loads_per_zone);
    try testing.expect(packed_counts.delta(.instructions).? >= loads_per_zone);
    try testing.expect(strided.delta(.l1d_read_misses) != null);
    try testing.expect(strided.delta(.cycles).? >= loads_per_zone);
    try testing.expect(packed_counts.delta(.cycles).? > 0);
    try testing.expectEqual(null, strided.delta(.branch_misses));
    const strided_rate = missesPerThousandInstructions(strided);
    const packed_rate = missesPerThousandInstructions(packed_counts);
    const strided_misses_per_load = missesPerLoad(strided);
    testing.expect(strided_misses_per_load > 0.5 and strided_rate > 10 * packed_rate) catch |failed| {
        std.debug.print("last-level misses per load: {d:.3} strided; per thousand instructions: {d:.2} strided, {d:.2} packed\n", .{ strided_misses_per_load, strided_rate, packed_rate });
        return failed;
    };

    if (!has(&trace, .precise_loads)) {
        std.debug.print("precise loads not checked: {s}\n", .{lacking(&trace, .precise_loads).?});
        return;
    }
    try expectLoadsInTheLargeArray(&trace, large);
}

/// Checks that the loads sampled fall in the large array's region, slow,
/// and more often than in the packed one's.
fn expectLoadsInTheLargeArray(trace: *const Trace, large: []const u8) !void {
    try testing.expectEqual(@as(u64, @intFromPtr(large.ptr)), regionOf(trace, "the large array").?[0]);
    const loads: SampledLoads = .of(trace);
    testing.expect(loads.in_large > 0 and loads.in_large > loads.in_small) catch |failed| {
        std.debug.print("loads sampled: {d} in the large array, {d} in the packed one\n", .{ loads.in_large, loads.in_small });
        return failed;
    };
    testing.expect(loads.slowest_in_large >= 30) catch |failed| {
        std.debug.print("the slowest of {d} loads sampled in the large array took {d} cycles\n", .{ loads.in_large, loads.slowest_in_large });
        return failed;
    };
}

test "with the default Config, which reads no counters, the strided loop's sampled loads fall in its region" {
    const large = try testing.allocator.alloc(u8, strided_bytes);
    defer testing.allocator.free(large);
    @memset(large, 1);
    var small: [packed_bytes]u8 = @splat(1);
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    const trace = try recordUntilLoadsSampled(&trace_bytes, .{ .records_per_ring = 1 << 12, .max_threads = 4 }, large, &small, strideFor200MillisecondsThenLoadPacked);
    try testing.expectEqualStrings("counters: Config.counters is empty", lacking(&trace, .counters).?);
    try testing.expectEqual(@as(usize, 0), countRecordsOfKind(&trace, .counter));
    try requireOrSkip(&trace, .precise_loads);
    try expectLoadsInTheLargeArray(&trace, large);
}

test "precise loads that ran on some thread and counted no load on any are lacking, and any count or none run is not" {
    var none_ran: perf_events.LoadsTally = .{};
    none_ran.add(.{ .time_enabled = 5_000_000 });
    try testing.expect(!none_ran.ranButCountedNone());

    var stalled: perf_events.LoadsTally = .{};
    stalled.add(.{ .time_enabled = 60_000_000, .time_running = 60_000_000 });
    stalled.add(.{ .time_enabled = 1_000_000, .time_running = 1_000_000 });
    try testing.expect(stalled.ranButCountedNone());

    var one_counted: perf_events.LoadsTally = .{};
    one_counted.add(.{ .time_enabled = 60_000_000, .time_running = 60_000_000 });
    one_counted.add(.{ .counted = 1_480, .time_enabled = 1_000_000, .time_running = 1_000_000 });
    try testing.expect(!one_counted.ranButCountedNone());

    const empty: perf_events.LoadsTally = .{};
    try testing.expect(!empty.ranButCountedNone());
}

/// Busy for `nanoseconds` in a loop of its own, under no zone.
noinline fn spinUnmarked(io: std.Io, nanoseconds: u64) u64 {
    const began = std.Io.Timestamp.now(io, .awake).toNanoseconds();
    var hash: u64 = 0x9E37_79B9_7F4A_7C15;
    while (std.Io.Timestamp.now(io, .awake).toNanoseconds() - began < nanoseconds) {
        for (0..100_000) |round| {
            hash = (hash ^ round) *% 0xBF58_476D_1CE4_E5B9;
            std.mem.doNotOptimizeAway(hash);
        }
    }
    return hash;
}

noinline fn callTheUnmarked(io: std.Io) u64 {
    return spinUnmarked(io, 50 * std.time.ns_per_ms) +% 1;
}

/// Whether `address` falls within 4 KiB after the start of the function
/// at `start`, which holds each function here and little else.
fn inFunction(address: u64, start: usize) bool {
    return address >= start and address - start < 4096;
}

test "a function no zone marks appears in the sampled call stacks, beneath its caller" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{
        .records_per_ring = 1 << 12,
        .max_threads = 4,
        .counters = .initEmpty(),
        .sampling = .{ .frequency_hz = 2000, .bytes_per_thread = 256 * 1024, .precise_loads = false },
    });
    std.mem.doNotOptimizeAway(callTheUnmarked(testing.io));
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    try requireOrSkip(&trace, .sampling);
    try testing.expect(has(&trace, .call_stacks));
    const unmarked = @intFromPtr(&spinUnmarked);
    const caller = @intFromPtr(&callTheUnmarked);
    var in_the_function: usize = 0;
    var beneath_its_caller: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .samples) continue;
        var samples = format.Samples.parse(section.payload).?;
        if (samples.ring != 0) continue;
        while (samples.next()) |sample| {
            if (sample.kind != .cycles or sample.depth == 0) continue;
            if (!inFunction(sample.returnAddress(0), unmarked)) continue;
            in_the_function += 1;
            for (1..sample.depth) |frame| {
                if (inFunction(sample.returnAddress(frame), caller)) {
                    beneath_its_caller += 1;
                    break;
                }
            }
        }
        try testing.expectEqual(samples.count, samples.read);
    }
    testing.expect(in_the_function > 0) catch |failed| {
        std.debug.print("{d} cycle samples in all, none in spinUnmarked\n", .{countSamplesOfKind(&trace, .cycles)});
        return failed;
    };
    if (frames_walked) try testing.expect(beneath_its_caller > 0);
    const depth = trace.limitRow(.sampling_stack_depth, format.whole_run).?;
    try testing.expect(depth.high_water >= 1 and depth.high_water <= 64);
}

test "with no counters and no sampling asked for, the trace holds neither, and CAPS says they were not asked for" {
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{
        .records_per_ring = 1 << 12,
        .max_threads = 4,
        .counters = .initEmpty(),
        .sampling = .{ .frequency_hz = 0 },
    });
    for (0..10) |_| {
        const zone = Profiler.zone(@src());
        zone.end();
    }
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    try testing.expectEqual(@as(usize, 0), countRecordsOfKind(&trace, .counter));
    try testing.expectEqual(@as(usize, 0), countRecordsOfKind(&trace, .counter_high));
    try testing.expectEqual(@as(usize, 0), countSamplesOfKind(&trace, .cycles));
    try testing.expectEqual(@as(usize, 0), countSamplesOfKind(&trace, .load));
    try testing.expectEqual(format.CounterReading.none, counterReading(&trace));
    try testing.expectEqualStrings("counters: Config.counters is empty", lacking(&trace, .counters).?);
    try testing.expectEqualStrings("sampling: Config.sampling.frequency_hz is 0", lacking(&trace, .sampling).?);
    try testing.expectEqualStrings("call stacks: Config.sampling.frequency_hz is 0", lacking(&trace, .call_stacks).?);
    try testing.expectEqualStrings("precise loads: Config.sampling.frequency_hz is 0", lacking(&trace, .precise_loads).?);
    var cost: format.Payload = .{ .bytes = trace.first(.cost).?.payload };
    _ = cost.bytesOf(4 + 10 * 8).?;
    try testing.expectEqual(@as(u16, 0), cost.int(u16).?);
}

test "where the kernel refuses every event, CAPS says why and the rest of the trace stands" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    zui_profile.testing_hooks.refuse_every_event = true;
    defer zui_profile.testing_hooks.refuse_every_event = false;
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 1 << 12, .max_threads = 4, .counters = zui_profile.suggested_counters });
    for (0..10) |_| {
        const zone = Profiler.zone(@src());
        zone.end();
    }
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    try testing.expectEqual(format.Tag.end, trace.all()[trace.count - 1].known().?);
    for ([_]format.Capability{ .counters, .sampling, .call_stacks }) |capability| {
        const reason = lacking(&trace, capability).?;
        try testing.expect(std.mem.indexOf(u8, reason, "perf_event_open failed with a refusal the test asked for; /proc/sys/kernel/perf_event_paranoid is ") != null);
    }
    try testing.expect(!has(&trace, .precise_loads));
    try testing.expectEqual(format.CounterReading.none, counterReading(&trace));
    try testing.expectEqual(@as(usize, 0), countRecordsOfKind(&trace, .counter));
    const entry = trace.zoneNamed("test.where the kernel refuses every event, CAPS says why and the rest of the trace stands").?;
    try testing.expectEqual(@as(u64, 10), entry.calls);
    try testing.expectEqual(@as(usize, 10), trace.countRecords(.begin, entry.id));
    try testing.expectEqual(@as(usize, 10), trace.countRecords(.end, entry.id));
}

test "every counter asked for at once is counted together, or refused with the reason" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{
        .records_per_ring = 1 << 12,
        .max_threads = 4,
        .counters = .initFull(),
        .sampling = .{ .frequency_hz = 0 },
    });
    noteEveryCounter();
    Profiler.deinit();

    const trace: Trace = try .read(trace_bytes.written());
    if (lacking(&trace, .counters)) |reason| {
        if (std.mem.indexOf(u8, reason, "perf_event_open failed") != null) {
            std.debug.print("skipped: {s}\n", .{reason});
            return error.SkipZigTest;
        }
        try testing.expectEqualStrings("counters: the processor cannot count cycles, instructions, l1d_reads, l1d_read_misses, llc_references, llc_misses, branch_misses at once", reason);
        try testing.expectEqual(@as(usize, 0), countRecordsOfKind(&trace, .counter));
        return;
    }
    const counts = ZoneCounts.of(&trace, trace.zoneNamed("noteEveryCounter").?.id);
    for (std.enums.values(zui_profile.Counter)) |counter| try testing.expect(counts.delta(counter) != null);
}

noinline fn noteEveryCounter() void {
    const zone = Profiler.zone(@src());
    defer zone.end();
    var sum: u64 = 0;
    for (0..1000) |round| sum +%= round *% round;
    std.mem.doNotOptimizeAway(sum);
}

test "MODS names the executable that holds the test's code, at init and at deinit" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var trace_bytes: std.Io.Writer.Allocating = .init(testing.allocator);
    defer trace_bytes.deinit();
    try Profiler.init(testing.allocator, testing.io, .{ .writer = &trace_bytes.writer }, .{ .records_per_ring = 1 << 12, .max_threads = 4, .sampling = .{ .frequency_hz = 0 } });
    Profiler.deinit();

    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const executable = path_buffer[0..try std.process.executablePath(testing.io, &path_buffer)];
    const trace: Trace = try .read(trace_bytes.written());
    var sections: usize = 0;
    for (trace.all()) |section| {
        if (section.known() != .modules) continue;
        sections += 1;
        var found = false;
        var each = format.Modules.parse(section.payload);
        while (each.next()) |module| {
            try testing.expect(module.size > 0);
            try testing.expect(module.path.len > 0 and module.path[0] == '/');
            if (!module.holds(@intFromPtr(&noteEveryCounter))) continue;
            try testing.expectEqualStrings(executable, module.path);
            var build_id: [modules.most_build_id_bytes]u8 = undefined;
            try testing.expectEqualSlices(u8, modules.readBuildId(testing.io, executable, &build_id), module.build_id);
            found = true;
        }
        try testing.expect(found);
    }
    try testing.expectEqual(@as(usize, 2), sections);
    const row = trace.limitRow(.max_modules, format.whole_run).?;
    try testing.expect(row.high_water >= 1);
    try testing.expectEqual(@as(u64, 0), row.dropped);
}

test "a build id is read from an ELF's GNU note" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const build_id = [_]u8{ 0xde, 0xad, 0xbe, 0xef, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    var elf: [64 + 56 + 16 + 4 + build_id.len]u8 = @splat(0);
    @memcpy(elf[0..4], "\x7fELF");
    elf[4] = 2;
    elf[5] = 1;
    std.mem.writeInt(u64, elf[32..40], 64, .little);
    std.mem.writeInt(u16, elf[54..56], 56, .little);
    std.mem.writeInt(u16, elf[56..58], 1, .little);
    const program_header = elf[64..][0..56];
    std.mem.writeInt(u32, program_header[0..4], 4, .little);
    std.mem.writeInt(u64, program_header[8..16], 64 + 56, .little);
    std.mem.writeInt(u64, program_header[32..40], 16 + build_id.len, .little);
    const note = elf[64 + 56 ..];
    std.mem.writeInt(u32, note[0..4], 4, .little);
    std.mem.writeInt(u32, note[4..8], build_id.len, .little);
    std.mem.writeInt(u32, note[8..12], 3, .little);
    @memcpy(note[12..16], "GNU\x00");
    @memcpy(note[16..][0..build_id.len], &build_id);
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "with-build-id", .data = &elf });
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try tmp.dir.realPathFile(testing.io, "with-build-id", &path_buffer)];

    var read: [modules.most_build_id_bytes]u8 = undefined;
    try testing.expectEqualSlices(u8, &build_id, modules.readBuildId(testing.io, path, &read));
    try testing.expectEqualStrings("", modules.readBuildId(testing.io, "/no/such/file", &read));
}

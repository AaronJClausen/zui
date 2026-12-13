const std = @import("std");
const format = @import("zui_profile").format;
const Trace = @import("trace.zig").Trace;
const analysis_module = @import("analysis.zig");
const Analysis = analysis_module.Analysis;
const facts_module = @import("facts.zig");
const Facts = facts_module.Facts;
const findings_module = @import("findings.zig");
const round = findings_module.round;
const roundOptional = findings_module.roundOptional;
const locationOf = findings_module.locationOf;
const machine_state = @import("machine_state.zig");
const schema = @import("schema.zig");
const symbols = @import("symbols.zig");

/// A trace read, analyzed and reported on.
pub const Analyzed = struct {
    trace: *Trace,
    analysis: *Analysis,
    facts: *Facts,
    report: schema.Report,
};

pub const ReadError = Trace.ReadError;
pub const Report = schema.Report;

/// Reads and analyzes the trace `bytes`, named `trace_name` in the reports.
pub fn analyze(arena: std.mem.Allocator, io: std.Io, bytes: []const u8, trace_name: []const u8) !Analyzed {
    const trace = try arena.create(Trace);
    trace.* = try Trace.read(arena, bytes);
    const analysis = try arena.create(Analysis);
    analysis.* = try analysis_module.analyze(arena, io, trace);
    const facts = try arena.create(Facts);
    facts.* = try facts_module.gather(arena, analysis);
    const findings = try findings_module.find(arena, facts);
    return .{ .trace = trace, .analysis = analysis, .facts = facts, .report = try build(arena, facts, findings, trace_name) };
}

const capability_names = std.enums.EnumArray(format.Capability, []const u8).init(.{
    .timestamp_counter = "timestamp_counter",
    .writer = "writer",
    .counters = "counters",
    .sampling = "sampling",
    .call_stacks = "call_stacks",
    .scheduler_switches = "context_switches",
    .precise_loads = "precise_loads",
    .machine_state = "machine_state",
    .io_wrapped = "io",
    .debug_information = "debug_information",
});

const most_zones = 40;
const most_functions = 30;
const most_targets = 10;
const most_slowest_frames = 5;

pub fn build(arena: std.mem.Allocator, facts: *Facts, findings: []const schema.Finding, trace_name: []const u8) !schema.Report {
    const analysis = facts.analysis;
    return .{
        .run = try buildRun(arena, analysis, trace_name),
        .collector = buildCollector(analysis),
        .findings = findings,
        .frames = try buildFrames(arena, facts),
        .zones = try buildZones(arena, facts),
        .functions = try buildFunctions(arena, facts),
        .io = try buildIo(arena, facts),
        .waits = try buildWaits(arena, facts),
        .cache = try buildCache(arena, facts),
        .limits = try buildLimits(arena, facts),
    };
}

fn buildMode(mode: ?format.BuildMode) ?[]const u8 {
    return switch (mode orelse return null) {
        .debug => "Debug",
        .release_safe => "ReleaseSafe",
        .release_fast => "ReleaseFast",
        .release_small => "ReleaseSmall",
    };
}

fn nonEmpty(text: []const u8) ?[]const u8 {
    return if (text.len == 0) null else text;
}

/// The state `MACH` recorded at `init`, as `setup` reads one.
pub fn machineStateOf(arena: std.mem.Allocator, machine: ?format.MachineInfo) !machine_state.MachineState {
    const recorded = machine orelse return .{};
    var state: machine_state.MachineState = .{
        .turbo = switch (recorded.turbo) {
            .on => .on,
            .off => .off,
            .unknown => .unknown,
        },
        .power_source = switch (recorded.power_source) {
            .mains => .mains,
            .battery => .battery,
            .unknown => .unknown,
        },
        .thermal_throttling_events = if (recorded.throttle_events == format.unknown_throttle_events) null else recorded.throttle_events,
        .boost_mode = if (recorded.boost_mode == format.unknown_u8) null else recorded.boost_mode,
        .processor_cap_percent = if (recorded.cap_percent == format.unknown_u8) null else recorded.cap_percent,
    };
    if (recorded.governor.len > 0) state.governors = try arena.dupe(machine_state.CoreGovernor, &.{.{ .core = 0, .governor = recorded.governor }});
    if (recorded.power_plan.len > 0) state.power_plan = .{ .guid = "", .name = recorded.power_plan };
    return state;
}

fn started(arena: std.mem.Allocator, wall_clock_ns: i64) !?[]const u8 {
    if (wall_clock_ns <= 0) return null;
    const seconds: u64 = @intCast(@divFloor(wall_clock_ns, std.time.ns_per_s));
    const epoch: std.time.epoch.EpochSeconds = .{ .secs = seconds };
    const year_day = epoch.getEpochDay().calculateYearDay();
    const month_day = year_day.calculateMonthDay();
    const day_seconds = epoch.getDaySeconds();
    return try std.fmt.allocPrint(arena, "{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
        year_day.year,
        month_day.month.numeric(),
        month_day.day_index + 1,
        day_seconds.getHoursIntoDay(),
        day_seconds.getMinutesIntoHour(),
        day_seconds.getSecondsIntoMinute(),
    });
}

fn buildRun(arena: std.mem.Allocator, analysis: *Analysis, trace_name: []const u8) !schema.Run {
    const trace = analysis.trace;
    const run = trace.run;
    const machine = trace.machine;
    const state = try machineStateOf(arena, machine);
    var reasons: std.ArrayList([]const u8) = .empty;
    var unsteady = state.steadiness().iterator();
    while (unsteady.next()) |reason| try reasons.append(arena, @tagName(reason));

    var capabilities: std.ArrayList([]const u8) = .empty;
    var missing: std.ArrayList(schema.Missing) = .empty;
    const debug_information = analysis.symbolizer.executableHasDebugInformation(run.executable_path);
    for (std.enums.values(format.Capability)) |capability| {
        const had = if (capability == .debug_information) debug_information else trace.has(capability);
        if (had) try capabilities.append(arena, capability_names.get(capability));
    }
    if (trace.capabilities) |recorded| {
        var lacking = recorded;
        while (lacking.nextLacking()) |found| {
            const capability = found.capability orelse continue;
            if (capability == .debug_information) continue;
            try missing.append(arena, .{ .capability = capability_names.get(capability), .reason = found.reason });
        }
    }
    if (!debug_information) try missing.append(arena, .{ .capability = "debug_information", .reason = try debugInformationReason(arena, analysis, run.executable_path) });

    var threads: std.ArrayList(schema.Thread) = .empty;
    for (analysis.rings) |ring| {
        try threads.append(arena, .{ .index = ring.index, .os_id = ring.os_id, .role = try std.fmt.allocPrint(arena, "{f}", .{ring.role}), .records = ring.records, .dropped = ring.dropped });
    }
    const duration_ms: ?f64 = if (trace.calibration_at_init) |at_init| if (trace.calibration_at_deinit) |at_deinit|
        round(@as(f64, @floatFromInt(at_deinit.nanoseconds -| at_init.nanoseconds)) / std.time.ns_per_ms)
    else
        null else null;

    return .{
        .trace = trace_name,
        .trace_format = format.version,
        .application = run.name,
        .application_source = nonEmpty(run.name_source),
        .commit = nonEmpty(run.commit),
        .commit_source = nonEmpty(run.commit_source),
        .build_mode = buildMode(run.build_mode),
        .target = run.target,
        .os = run.operating_system,
        .started = try started(arena, run.wall_clock_ns),
        .duration_ms = duration_ms,
        .machine = if (machine) |found| .{
            .cpu = nonEmpty(found.model),
            .logical_cores = if (found.logical_cores == 0) null else found.logical_cores,
            .physical_cores = if (found.physical_cores == 0) null else found.physical_cores,
            .cache_line_bytes = if (found.cache_line_bytes == 0) null else found.cache_line_bytes,
            .l1d_bytes = if (found.l1d_bytes == 0) null else found.l1d_bytes,
            .l2_bytes = if (found.l2_bytes == 0) null else found.l2_bytes,
            .llc_bytes = if (found.last_level_bytes == 0) null else found.last_level_bytes,
        } else .{ .cpu = null, .logical_cores = null, .physical_cores = null, .cache_line_bytes = null, .l1d_bytes = null, .l2_bytes = null, .llc_bytes = null },
        .state = .{
            .turbo = if (state.turbo == .unknown) null else @tagName(state.turbo),
            .governor = if (machine) |found| nonEmpty(found.governor) else null,
            .power_plan = if (state.power_plan) |plan| plan.name else null,
            .processor_cap_percent = if (state.processor_cap_percent) |cap| @intCast(cap) else null,
            .boost_mode = if (state.boost_mode) |mode| @intCast(mode) else null,
            .power_source = if (state.power_source == .unknown) null else @tagName(state.power_source),
            .thermal_throttling_events = state.thermal_throttling_events,
        },
        .steady = reasons.items.len == 0,
        .unsteady_reasons = reasons.items,
        .capabilities = capabilities.items,
        .counters_read_by = if (trace.capabilities) |recorded| switch (recorded.counters_read_by) {
            .none => null,
            .rdpmc => "rdpmc",
            .group_read => "read",
        } else null,
        .missing = missing.items,
        .complete = trace.complete,
        .threads = threads.items,
    };
}

fn debugInformationReason(arena: std.mem.Allocator, analysis: *Analysis, executable_path: []const u8) ![]const u8 {
    if (!symbols.reads_debug_information) return "the executable's debug information: the PDB is not read yet";
    for (try analysis.symbolizer.problems(arena)) |problem| {
        if (std.mem.eql(u8, problem.path, executable_path)) return problem.reason;
    }
    if (executable_path.len == 0) return "the executable's debug information: the trace names no executable";
    return std.fmt.allocPrint(arena, "the executable's debug information: {s} has no DWARF", .{executable_path});
}

fn buildCollector(analysis: *const Analysis) schema.Collector {
    const trace = analysis.trace;
    const rate = analysis.nanoseconds_per_tick;
    var dropped: schema.Dropped = .{ .records = 0, .threads = 0, .zones = 0, .ios = 0, .samples = 0 };
    for (trace.limits) |row| switch (row.row) {
        .records_per_ring => dropped.records += row.dropped,
        .max_threads => dropped.threads += row.dropped,
        .max_zones => dropped.zones += row.dropped,
        .max_wrapped_ios => dropped.ios += row.dropped,
        .sampling_bytes_per_thread => dropped.samples += row.dropped,
        else => {},
    };
    return .{
        .clock = if (trace.run.clock) |clock| @tagName(clock) else "unknown",
        .ticks_per_second = if (analysis.calibrated) round(std.time.ns_per_s / rate) else null,
        .zone_cost_ns = round(analysis.zone_cost_without_counters_ticks * rate),
        .zone_cost_with_counters_ns = if (analysis.zone_cost_with_counters_ticks) |ticks| round(ticks * rate) else null,
        .subtracted = analysis.zone_cost_ticks > 0,
        .dropped = dropped,
    };
}

fn buildFrames(arena: std.mem.Allocator, facts: *const Facts) !schema.Frames {
    const analysis = facts.analysis;
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    const sorted = facts.frame_work_sorted_ns;
    var missed: u32 = 0;
    for (analysis.frames) |frame| {
        if (frame.work_ns > analysis.frame_interval_ns) missed += 1;
    }
    const by_time = try arena.dupe(analysis_module.Frame, analysis.frames);
    std.mem.sort(analysis_module.Frame, by_time, {}, struct {
        fn lessThan(_: void, a: analysis_module.Frame, b: analysis_module.Frame) bool {
            return a.work_ns > b.work_ns;
        }
    }.lessThan);
    const slowest = try arena.alloc(schema.FrameTime, @min(by_time.len, most_slowest_frames));
    for (slowest, by_time[0..slowest.len]) |*entry, frame| entry.* = .{ .frame = frame.number, .ms = round(frame.work_ns * ms) };
    return .{
        .count = @intCast(analysis.frames.len),
        .display_interval_ms = round(analysis.frame_interval_ns * ms),
        .median_ms = roundOptional(scaled(facts_module.quantile(sorted, 0.5), ms)),
        .p95_ms = roundOptional(scaled(facts_module.quantile(sorted, 0.95), ms)),
        .p99_ms = roundOptional(scaled(facts_module.quantile(sorted, 0.99), ms)),
        .max_ms = roundOptional(scaled(if (sorted.len > 0) sorted[sorted.len - 1] else null, ms)),
        .missed = missed,
        .slowest = slowest,
    };
}

fn scaled(value: ?f64, by: f64) ?f64 {
    return if (value) |found| found * by else null;
}

pub fn zoneOf(arena: std.mem.Allocator, analysis: *const Analysis, zone: *const facts_module.ZoneFacts) !schema.Zone {
    const location = analysis.zoneLocation(zone.zone);
    const us = 1.0 / @as(f64, std.time.ns_per_us);
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    return .{
        .name = analysis.zoneName(zone.zone),
        .kind = if (analysis.zoneKind(zone.zone) == .core) .core else .application,
        .thread = try std.fmt.allocPrint(arena, "{f}", .{analysis.roleOf(zone.ring)}),
        .location = locationOf(location),
        .count = zone.count,
        .total_ms = round(zone.total_ns * ms),
        .self_ms = round(zone.self_ns * ms),
        .median_us = round((facts_module.quantile(zone.durations_ns.items, 0.5) orelse 0) * us),
        .p95_us = round((facts_module.quantile(zone.durations_ns.items, 0.95) orelse 0) * us),
        .max_us = round((if (zone.durations_ns.items.len > 0) zone.durations_ns.items[zone.durations_ns.items.len - 1] else 0) * us),
        .ipc = roundOptional(zone.ipc()),
        .l1d_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.l1d_read_misses)),
        .llc_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.llc_misses)),
        .branch_misses_per_kilo_instruction = roundOptional(zone.perKiloInstruction(.branch_misses)),
    };
}

fn buildZones(arena: std.mem.Allocator, facts: *const Facts) ![]const schema.Zone {
    const zones = try allZones(arena, facts);
    return zones[0..@min(zones.len, most_zones)];
}

/// Every zone of the run, the `Io`'s operations among them, by total time.
pub fn allZones(arena: std.mem.Allocator, facts: *const Facts) ![]schema.Zone {
    const analysis = facts.analysis;
    var zones: std.ArrayList(schema.Zone) = .empty;
    for (facts.zones) |*zone| try zones.append(arena, try zoneOf(arena, analysis, zone));
    var io_zones: std.AutoArrayHashMapUnmanaged(u32, struct { count: u64 = 0, total_ns: f64 = 0, durations: std.ArrayList(f64) = .empty }) = .empty;
    for (analysis.ios) |done| {
        const entry = try io_zones.getOrPutValue(arena, (@as(u32, done.ring) << 16) | done.zone, .{});
        const took = analysis.nanoseconds(done.end -| done.begin);
        entry.value_ptr.count += 1;
        entry.value_ptr.total_ns += took;
        try entry.value_ptr.durations.append(arena, took);
    }
    const us = 1.0 / @as(f64, std.time.ns_per_us);
    for (io_zones.keys(), io_zones.values()) |key, *io_zone| {
        const zone: u16 = @truncate(key);
        std.mem.sortUnstable(f64, io_zone.durations.items, {}, std.sort.asc(f64));
        const total_ms = round(io_zone.total_ns / std.time.ns_per_ms);
        try zones.append(arena, .{
            .name = analysis.zoneName(zone),
            .kind = .io,
            .thread = try std.fmt.allocPrint(arena, "{f}", .{analysis.roleOf(@intCast(key >> 16))}),
            .location = .{ .function = analysis.zoneName(zone) },
            .count = io_zone.count,
            .total_ms = total_ms,
            .self_ms = total_ms,
            .median_us = round((facts_module.quantile(io_zone.durations.items, 0.5) orelse 0) * us),
            .p95_us = round((facts_module.quantile(io_zone.durations.items, 0.95) orelse 0) * us),
            .max_us = round(io_zone.durations.items[io_zone.durations.items.len - 1] * us),
            .ipc = null,
            .l1d_misses_per_kilo_instruction = null,
            .llc_misses_per_kilo_instruction = null,
            .branch_misses_per_kilo_instruction = null,
        });
    }
    std.mem.sort(schema.Zone, zones.items, {}, struct {
        fn lessThan(_: void, a: schema.Zone, b: schema.Zone) bool {
            return a.total_ms > b.total_ms;
        }
    }.lessThan);
    return zones.items;
}

/// Whether a hot path's loop is a candidate for SIMD: it calls nothing the
/// samples saw, and its sampled loads come from at most two instructions
/// whose addresses step by a fixed stride.
pub fn simdCandidate(facts: *const Facts, function: *const facts_module.FunctionFacts) bool {
    if (function.calling_samples > 0 or function.self_samples < 10) return false;
    const analysis = facts.analysis;
    for (facts.targets) |target| {
        var instructions: usize = 0;
        for (target.instructions.keys()) |address| {
            const location = analysis.symbolizer.locateInstruction(address);
            if (std.mem.eql(u8, location.function, function.location.function)) instructions += 1;
        }
        if (instructions == 0 or instructions > 2) continue;
        var stride: u64 = 0;
        var previous: ?u64 = null;
        var loads: usize = 0;
        for (target.sampled.items) |sampled| {
            const sample = sampled.sample;
            if (sample.depth == 0) continue;
            if (!std.mem.eql(u8, analysis.symbolizer.locateInstruction(sample.returnAddress(0)).function, function.location.function)) continue;
            loads += 1;
            if (previous) |before| {
                const step = if (sample.address > before) sample.address - before else before - sample.address;
                if (step != 0) stride = std.math.gcd(stride, step);
            }
            previous = sample.address;
        }
        if (loads >= 3 and stride >= 8) return true;
    }
    return false;
}

fn buildFunctions(arena: std.mem.Allocator, facts: *const Facts) ![]const schema.Function {
    const functions = try allFunctions(arena, facts);
    return functions[0..@min(functions.len, most_functions)];
}

/// Every function the cycles' samples found, by its samples.
pub fn allFunctions(arena: std.mem.Allocator, facts: *const Facts) ![]schema.Function {
    const analysis = facts.analysis;
    if (facts.cycles_samples == 0) return &.{};
    const total: f64 = @floatFromInt(facts.cycles_samples);
    const frame_count = @max(analysis.frames.len, 1);
    const listed = facts.functions;
    const functions = try arena.alloc(schema.Function, listed.len);
    for (functions, listed) |*entry, *function| {
        var callers: std.ArrayList(schema.Caller) = .empty;
        for (function.callers.keys(), function.callers.values()) |caller, count| {
            try callers.append(arena, .{ .function = caller, .share = round(@as(f64, @floatFromInt(count)) / @as(f64, @floatFromInt(function.samples))) });
        }
        std.mem.sort(schema.Caller, callers.items, {}, struct {
            fn lessThan(_: void, a: schema.Caller, b: schema.Caller) bool {
                return a.share > b.share;
            }
        }.lessThan);
        const calls = facts.callsOf(function.location);
        const self_share = @as(f64, @floatFromInt(function.self_samples)) / total;
        const hot_path = self_share >= findings_module.hot_self_share and calls != null and calls.? >= findings_module.hot_calls_per_frame * frame_count;
        entry.* = .{
            .location = locationOf(function.location),
            .samples = function.samples,
            .share = round(@as(f64, @floatFromInt(function.samples)) / total),
            .self_share = round(self_share),
            .count = calls,
            .callers = callers.items[0..@min(callers.items.len, 3)],
            .hot_path = hot_path,
            .simd_candidate = hot_path and simdCandidate(facts, function),
        };
    }
    return functions;
}

pub fn buildIo(arena: std.mem.Allocator, facts: *const Facts) !schema.Io {
    const analysis = facts.analysis;
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    const operations = try arena.alloc(schema.Operation, facts.operations.len);
    for (operations, facts.operations) |*entry, operation| entry.* = .{
        .kind = analysis.zoneName(operation.zone),
        .count = operation.count,
        .bytes = operation.bytes,
        .total_ms = round(operation.total_ns * ms),
        .max_ms = round(operation.max_ns * ms),
    };
    var overlaps: std.ArrayList(schema.Overlap) = .empty;
    for (facts.serial_pairs) |pair| {
        const first = locationOf(pair.first);
        const second = locationOf(pair.second);
        const existing = for (overlaps.items) |*found| {
            if (std.meta.eql(found.first.line, first.line) and std.mem.eql(u8, found.first.function, first.function) and std.mem.eql(u8, found.second.function, second.function)) break found;
        } else null;
        if (existing) |found| {
            found.saving_estimate_ms = round(found.saving_estimate_ms + pair.savingNs() * ms);
        } else try overlaps.append(arena, .{ .first = first, .second = second, .saving_estimate_ms = round(pair.savingNs() * ms) });
    }
    return .{ .operations = operations, .could_overlap = overlaps.items };
}

pub fn buildWaits(arena: std.mem.Allocator, facts: *const Facts) ![]const schema.Wait {
    const analysis = facts.analysis;
    const ms = 1.0 / @as(f64, std.time.ns_per_ms);
    const waits = try arena.alloc(schema.Wait, facts.waits.len);
    for (waits, facts.waits) |*entry, wait| {
        var frames: std.ArrayList(u32) = .empty;
        var tasks: std.ArrayList(u32) = .empty;
        for (wait.awaits.items) |index| {
            const waited = analysis.awaits[index];
            try tasks.append(arena, waited.task);
            if (waited.frame) |frame| if (frames.items.len == 0 or frames.items[frames.items.len - 1] != frame) try frames.append(arena, frame);
        }
        const awaited = facts_module.awaitedIo(analysis, tasks.items);
        entry.* = .{
            .location = locationOf(wait.location),
            .thread = try std.fmt.allocPrint(arena, "{f}", .{analysis.roleOf(wait.ring)}),
            .count = wait.awaits.items.len,
            .total_ms = round(wait.total_ns * ms),
            .max_ms = round(wait.max_ns * ms),
            .frames = frames.items[0..@min(frames.items.len, 20)],
            .waited_for = if (awaited.operation) |zone| analysis.zoneName(zone) else null,
        };
    }
    return waits;
}

fn buildCache(arena: std.mem.Allocator, facts: *const Facts) !schema.Cache {
    return allCache(arena, facts, most_targets);
}

/// The sampled loads and the `most` targets they fell in most.
pub fn allCache(arena: std.mem.Allocator, facts: *const Facts, most: usize) !schema.Cache {
    const analysis = facts.analysis;
    const listed = facts.targets[0..@min(facts.targets.len, most)];
    const targets = try arena.alloc(schema.Target, listed.len);
    for (targets, listed) |*entry, *target| {
        const location = findings_module.hottestLoad(analysis, target);
        entry.* = .{
            .name = target.name,
            .kind = switch (target.kind) {
                .region => .region,
                .global => .global,
                .unlabelled => .unlabelled,
            },
            .location = if (location.isUnknown()) null else locationOf(location),
            .samples = target.samples,
            .mean_latency_cycles = round(@as(f64, @floatFromInt(target.latency_cycles)) / @as(f64, @floatFromInt(@max(target.samples, 1)))),
        };
    }
    return .{ .loads_sampled = facts.loads_sampled, .misses_by_target = targets };
}

fn buildLimits(arena: std.mem.Allocator, facts: *const Facts) ![]const schema.Limit {
    var limits: std.ArrayList(schema.Limit) = .empty;
    for (facts.limits) |limit| {
        if (!limit.of_collector and limit.value == 0) continue;
        try limits.append(arena, .{ .name = limit.name, .owner = limit.owner, .value = limit.value, .high_water = limit.high_water, .frame = limit.frame, .dropped = limit.dropped });
    }
    return limits.items;
}

pub fn writeJson(report: *const schema.Report, writer: *std.Io.Writer) !void {
    try std.json.Stringify.value(report.*, .{ .whitespace = .indent_2 }, writer);
    try writer.writeByte('\n');
}

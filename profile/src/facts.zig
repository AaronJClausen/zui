const std = @import("std");
const format = @import("zui_profile").format;
const analysis_module = @import("analysis.zig");
const Analysis = analysis_module.Analysis;
const Role = analysis_module.Role;
const symbols = @import("symbols.zig");
const Location = symbols.Location;

/// One zone on one thread over the run.
pub const ZoneFacts = struct {
    zone: u16,
    ring: u16,
    count: u64 = 0,
    total_ns: f64 = 0,
    self_ns: f64 = 0,
    durations_ns: std.ArrayList(f64) = .empty,
    self_durations_ns: std.ArrayList(f64) = .empty,
    instances: std.ArrayList(u32) = .empty,
    own_counters: [analysis_module.counter_count]u64 = @splat(0),
    counted: [analysis_module.counter_count]u64 = @splat(0),

    fn counter(facts: *const ZoneFacts, which: format.Counter) ?f64 {
        const index = @intFromEnum(which);
        if (facts.counted[index] == 0) return null;
        return @floatFromInt(facts.own_counters[index]);
    }

    pub fn instructions(facts: *const ZoneFacts) ?f64 {
        return facts.counter(.instructions);
    }

    pub fn ipc(facts: *const ZoneFacts) ?f64 {
        const executed = facts.counter(.instructions) orelse return null;
        const cycles = facts.counter(.cycles) orelse return null;
        return if (cycles > 0) executed / cycles else null;
    }

    pub fn perKiloInstruction(facts: *const ZoneFacts, which: format.Counter) ?f64 {
        const executed = facts.counter(.instructions) orelse return null;
        const events = facts.counter(which) orelse return null;
        return if (executed > 0) events * 1000 / executed else null;
    }
};

/// One function the cycles' samples found, by its name and file.
pub const FunctionFacts = struct {
    location: Location,
    samples: u64 = 0,
    self_samples: u64 = 0,
    ui_self_samples: u64 = 0,
    /// Samples in which it called another function that was sampled.
    calling_samples: u64 = 0,
    lines: std.AutoArrayHashMapUnmanaged(u32, u64) = .empty,
    callers: std.StringArrayHashMapUnmanaged(u64) = .empty,
    lowest_instruction: u64 = std.math.maxInt(u64),
    highest_instruction: u64 = 0,
    frames: std.AutoArrayHashMapUnmanaged(u32, void) = .empty,
};

pub const WaitFacts = struct {
    location: Location,
    ring: u16,
    awaits: std.ArrayList(u32) = .empty,
    total_ns: f64 = 0,
    max_ns: f64 = 0,
    stack: []const u64 = &.{},
};

pub const OperationFacts = struct {
    zone: u16,
    count: u64 = 0,
    bytes: u64 = 0,
    total_ns: f64 = 0,
    max_ns: f64 = 0,
};

/// Two reads, one after the other on one thread, neither waiting for the
/// other.
pub const SerialPair = struct {
    ring: u16,
    first: Location,
    second: Location,
    first_ns: f64,
    second_ns: f64,
    frame: ?u32,

    pub fn savingNs(pair: SerialPair) f64 {
        return @min(pair.first_ns, pair.second_ns);
    }
};

pub const TargetFacts = struct {
    name: []const u8,
    kind: enum { region, global, unlabelled },
    samples: u64 = 0,
    latency_cycles: u64 = 0,
    instructions: std.AutoArrayHashMapUnmanaged(u64, u64) = .empty,
    /// The loads' samples, by ring and ticks, to find the zones they ran in.
    sampled: std.ArrayList(analysis_module.RingSample) = .empty,
};

pub const LimitFacts = struct {
    name: []const u8,
    owner: []const u8,
    value: u64,
    high_water: u64,
    frame: ?u32,
    dropped: u64,
    /// A capacity of the collector, not a `zui.Limit`.
    of_collector: bool,
};

/// What a run's analysis adds up to, from which the findings and both
/// reports are made.
pub const Facts = struct {
    analysis: *Analysis,
    zones: []ZoneFacts,
    functions: []FunctionFacts,
    cycles_samples: u64,
    ui_cycles_samples: u64,
    ui_work_ns: f64,
    waits: []WaitFacts,
    operations: []OperationFacts,
    serial_pairs: []const SerialPair,
    loads_sampled: u64,
    targets: []TargetFacts,
    limits: []const LimitFacts,
    frame_work_sorted_ns: []const f64,

    pub fn frameMissed(facts: *const Facts, frame: u32) bool {
        return facts.analysis.frames[frame].work_ns > facts.analysis.frame_interval_ns;
    }

    pub fn zoneFacts(facts: *const Facts, zone: u16, ring: u16) ?*ZoneFacts {
        for (facts.zones) |*found| if (found.zone == zone and found.ring == ring) return found;
        return null;
    }

    /// The calls of the application's zone named as `function` is.
    pub fn callsOf(facts: *const Facts, function: Location) ?u64 {
        for (facts.analysis.trace.zones) |maybe_entry| {
            const entry = maybe_entry orelse continue;
            if (entry.kind != .application_zone or !std.mem.eql(u8, entry.name, function.function)) continue;
            const file = function.file orelse return entry.calls;
            if (std.mem.endsWith(u8, file, entry.file)) return entry.calls;
        }
        return null;
    }
};

pub fn gather(arena: std.mem.Allocator, analysis: *Analysis) !Facts {
    var facts: Facts = .{
        .analysis = analysis,
        .zones = try gatherZones(arena, analysis),
        .functions = &.{},
        .cycles_samples = 0,
        .ui_cycles_samples = 0,
        .ui_work_ns = 0,
        .waits = try gatherWaits(arena, analysis),
        .operations = try gatherOperations(arena, analysis),
        .serial_pairs = try gatherSerialPairs(arena, analysis),
        .loads_sampled = 0,
        .targets = &.{},
        .limits = try gatherLimits(arena, analysis),
        .frame_work_sorted_ns = &.{},
    };
    try gatherSamples(arena, analysis, &facts);
    const work = try arena.alloc(f64, analysis.frames.len);
    for (work, analysis.frames) |*value, frame| {
        value.* = frame.work_ns;
        facts.ui_work_ns += frame.work_ns;
    }
    std.mem.sortUnstable(f64, work, {}, std.sort.asc(f64));
    facts.frame_work_sorted_ns = work;
    return facts;
}

fn gatherZones(arena: std.mem.Allocator, analysis: *Analysis) ![]ZoneFacts {
    var by_key: std.AutoArrayHashMapUnmanaged(u32, ZoneFacts) = .empty;
    for (analysis.zones, 0..) |instance, index| {
        switch (analysis.zoneKind(instance.zone)) {
            .core, .application_zone => {},
            else => continue,
        }
        const key = (@as(u32, instance.ring) << 16) | instance.zone;
        const entry = try by_key.getOrPut(arena, key);
        if (!entry.found_existing) entry.value_ptr.* = .{ .zone = instance.zone, .ring = instance.ring };
        const facts = entry.value_ptr;
        const inclusive = analysis.inclusiveNanoseconds(instance);
        const own = analysis.selfNanoseconds(instance);
        facts.count += 1;
        facts.total_ns += inclusive;
        facts.self_ns += own;
        try facts.durations_ns.append(arena, inclusive);
        try facts.self_durations_ns.append(arena, own);
        try facts.instances.append(arena, @intCast(index));
        for (std.enums.values(format.Counter)) |counter| {
            const value = instance.selfCounterDelta(counter) orelse continue;
            facts.own_counters[@intFromEnum(counter)] +%= value;
            facts.counted[@intFromEnum(counter)] += 1;
        }
    }
    for (by_key.values()) |*facts| {
        std.mem.sortUnstable(f64, facts.durations_ns.items, {}, std.sort.asc(f64));
    }
    return by_key.values();
}

fn gatherWaits(arena: std.mem.Allocator, analysis: *Analysis) ![]WaitFacts {
    var waits: std.ArrayList(WaitFacts) = .empty;
    for (analysis.awaits, 0..) |waited, index| {
        if (!waited.waited) continue;
        const location = analysis.callSite(waited.addresses);
        const facts = for (waits.items) |*found| {
            if (found.ring == waited.ring and found.location.eql(location)) break found;
        } else blk: {
            try waits.append(arena, .{ .location = location, .ring = waited.ring, .stack = waited.addresses });
            break :blk &waits.items[waits.items.len - 1];
        };
        const waited_ns = analysis.nanoseconds(waited.end -| waited.begin);
        try facts.awaits.append(arena, @intCast(index));
        facts.total_ns += waited_ns;
        facts.max_ns = @max(facts.max_ns, waited_ns);
    }
    std.mem.sortUnstable(WaitFacts, waits.items, {}, struct {
        fn lessThan(_: void, a: WaitFacts, b: WaitFacts) bool {
            return a.total_ns > b.total_ns;
        }
    }.lessThan);
    return waits.items;
}

/// What the task an await waited for spent most of its I/O time in, and
/// the bytes its I/O moved.
pub fn awaitedIo(analysis: *const Analysis, tasks: []const u32) struct { operation: ?u16, bytes: u64 } {
    var most_ns: f64 = 0;
    var operation: ?u16 = null;
    var bytes: u64 = 0;
    for (analysis.ios) |done| {
        if (done.task == 0 or std.mem.indexOfScalar(u32, tasks, done.task) == null) continue;
        bytes += done.bytes;
        const took = analysis.nanoseconds(done.end -| done.begin);
        if (took > most_ns) {
            most_ns = took;
            operation = done.zone;
        }
    }
    return .{ .operation = operation, .bytes = bytes };
}

fn gatherOperations(arena: std.mem.Allocator, analysis: *Analysis) ![]OperationFacts {
    var by_zone: std.AutoArrayHashMapUnmanaged(u16, OperationFacts) = .empty;
    for (analysis.ios) |done| {
        const entry = try by_zone.getOrPutValue(arena, done.zone, .{ .zone = done.zone });
        const took = analysis.nanoseconds(done.end -| done.begin);
        entry.value_ptr.count += 1;
        entry.value_ptr.bytes += done.bytes;
        entry.value_ptr.total_ns += took;
        entry.value_ptr.max_ns = @max(entry.value_ptr.max_ns, took);
    }
    const operations = by_zone.values();
    std.mem.sortUnstable(OperationFacts, operations, {}, struct {
        fn lessThan(_: void, a: OperationFacts, b: OperationFacts) bool {
            return a.total_ns > b.total_ns;
        }
    }.lessThan);
    return operations;
}

fn isRead(name: []const u8) bool {
    return std.mem.eql(u8, name, "fileReadPositional") or std.mem.eql(u8, name, "fileMemoryMapRead") or std.mem.eql(u8, name, "netRead");
}

fn opensFile(name: []const u8) bool {
    return std.mem.eql(u8, name, "dirOpenFile") or std.mem.eql(u8, name, "dirCreateFile") or std.mem.startsWith(u8, name, "netConnect");
}

/// A file opened, read and closed, or a run of reads of one already open.
const ReadUnit = struct {
    begin: u64,
    end: u64,
    reads: u32 = 0,
    enclosing: ?u32,
    frame: ?u32,
};

fn gatherSerialPairs(arena: std.mem.Allocator, analysis: *Analysis) ![]const SerialPair {
    var pairs: std.ArrayList(SerialPair) = .empty;
    for (analysis.rings) |ring| {
        var operations: std.ArrayList(analysis_module.IoOperation) = .empty;
        for (analysis.ios) |done| if (done.ring == ring.index and done.task == 0) try operations.append(arena, done);
        std.mem.sortUnstable(analysis_module.IoOperation, operations.items, {}, struct {
            fn lessThan(_: void, a: analysis_module.IoOperation, b: analysis_module.IoOperation) bool {
                return a.begin < b.begin;
            }
        }.lessThan);
        var units: std.ArrayList(ReadUnit) = .empty;
        var current: ?ReadUnit = null;
        for (operations.items) |done| {
            const name = analysis.zoneName(done.zone);
            if (opensFile(name)) {
                if (current) |unit| if (unit.reads > 0) try units.append(arena, unit);
                current = .{ .begin = done.begin, .end = done.end, .enclosing = done.enclosing, .frame = done.frame };
            } else if (isRead(name)) {
                if (current == null) current = .{ .begin = done.begin, .end = done.end, .enclosing = done.enclosing, .frame = done.frame };
                current.?.reads += 1;
                current.?.end = done.end;
            } else if (std.mem.eql(u8, name, "fileClose")) {
                if (current) |*unit| {
                    unit.end = done.end;
                    if (unit.reads > 0) try units.append(arena, unit.*);
                }
                current = null;
            }
        }
        if (current) |unit| if (unit.reads > 0) try units.append(arena, unit);
        for (units.items[0..units.items.len -| 1], units.items[@min(1, units.items.len)..]) |first, second| {
            if (second.begin < first.end or first.frame != second.frame) continue;
            if (dependsBetween(analysis, ring.index, first.end, second.begin)) continue;
            try pairs.append(arena, .{
                .ring = ring.index,
                .first = unitLocation(analysis, first),
                .second = unitLocation(analysis, second),
                .first_ns = analysis.nanoseconds(first.end - first.begin),
                .second_ns = analysis.nanoseconds(second.end - second.begin),
                .frame = second.frame,
            });
        }
    }
    return pairs.items;
}

fn unitLocation(analysis: *const Analysis, unit: ReadUnit) Location {
    const around = analysis.applicationZoneAround(unit.enclosing) orelse return .{ .function = "?" };
    return analysis.zoneLocation(analysis.zones[around].zone);
}

/// Whether, between two instants on a ring, its thread started, ran or
/// awaited a task, which may make the work after depend on the work
/// before.
fn dependsBetween(analysis: *const Analysis, ring: u16, after: u64, before: u64) bool {
    for (analysis.spawns) |spawn| if (spawn.ring == ring and spawn.ticks >= after and spawn.ticks <= before) return true;
    for (analysis.awaits) |waited| if (waited.ring == ring and waited.end >= after and waited.begin <= before) return true;
    for (analysis.tasks) |task| {
        if (task.ring != ring) continue;
        if (task.begin >= after and task.begin <= before) return true;
        if (task.end) |end| if (end >= after and end <= before) return true;
    }
    return false;
}

fn gatherSamples(arena: std.mem.Allocator, analysis: *Analysis, facts: *Facts) !void {
    var functions: std.ArrayList(FunctionFacts) = .empty;
    var targets: std.ArrayList(TargetFacts) = .empty;
    var seen: std.ArrayList(usize) = .empty;
    for (analysis.samples) |sampled| {
        const sample = sampled.sample;
        switch (sample.kind) {
            .cycles => {},
            .load => {
                facts.loads_sampled += 1;
                const target = try targetOf(arena, analysis, &targets, sample.address);
                target.samples += 1;
                target.latency_cycles += sample.weight;
                try target.sampled.append(arena, sampled);
                if (sample.depth > 0) {
                    const entry = try target.instructions.getOrPutValue(arena, sample.returnAddress(0), 0);
                    entry.value_ptr.* += 1;
                }
                continue;
            },
            else => continue,
        }
        if (sample.depth == 0) continue;
        facts.cycles_samples += 1;
        const on_ui = analysis.ui_ring == sampled.ring and sampled.frame != null;
        if (on_ui) facts.ui_cycles_samples += 1;
        seen.clearRetainingCapacity();
        var previous: ?usize = null;
        var frames: std.ArrayList(SampledFrame) = .empty;
        for (0..sample.depth) |depth| {
            const return_address = sample.returnAddress(depth);
            const address = if (depth == 0) return_address else return_address -| 1;
            const location = analysis.symbolizer.locateInstruction(address);
            if (location.isUnknown()) continue;
            try frames.append(arena, .{ .location = location, .depth = depth, .address = return_address });
            if (analysis.symbolizer.locateInlinedInto(address)) |inlined_into| {
                if (!std.mem.eql(u8, inlined_into.function, location.function)) try frames.append(arena, .{ .location = inlined_into, .depth = depth + 1, .address = return_address });
            }
        }
        for (frames.items, 0..) |frame, position| {
            const depth = frame.depth;
            const address = frame.address;
            const location = frame.location;
            const index = try functionIndex(arena, &functions, location);
            const function = &functions.items[index];
            if (previous) |callee| {
                if (callee != index) {
                    function.calling_samples += 1;
                    const caller_entry = try functions.items[callee].callers.getOrPutValue(arena, function.location.function, 0);
                    caller_entry.value_ptr.* += 1;
                }
            }
            previous = index;
            if (std.mem.indexOfScalar(usize, seen.items, index) != null) continue;
            try seen.append(arena, index);
            function.samples += 1;
            if (position == 0 and depth == 0) {
                function.self_samples += 1;
                if (on_ui) function.ui_self_samples += 1;
                function.lowest_instruction = @min(function.lowest_instruction, address);
                function.highest_instruction = @max(function.highest_instruction, address);
                if (location.line) |line| {
                    const line_entry = try function.lines.getOrPutValue(arena, line, 0);
                    line_entry.value_ptr.* += 1;
                }
            }
            if (sampled.frame) |frame_number| try function.frames.put(arena, frame_number, {});
        }
    }
    for (functions.items) |*function| {
        var hottest_line: ?u32 = null;
        var hottest: u64 = 0;
        for (function.lines.keys(), function.lines.values()) |line, count| {
            if (count > hottest) {
                hottest = count;
                hottest_line = line;
            }
        }
        if (hottest_line) |line| function.location.line = line;
    }
    std.mem.sortUnstable(FunctionFacts, functions.items, {}, struct {
        fn lessThan(_: void, a: FunctionFacts, b: FunctionFacts) bool {
            return a.samples > b.samples;
        }
    }.lessThan);
    std.mem.sortUnstable(TargetFacts, targets.items, {}, struct {
        fn lessThan(_: void, a: TargetFacts, b: TargetFacts) bool {
            return a.samples > b.samples;
        }
    }.lessThan);
    facts.functions = functions.items;
    facts.targets = targets.items;
}

const SampledFrame = struct { location: Location, depth: usize, address: u64 };

fn functionIndex(arena: std.mem.Allocator, functions: *std.ArrayList(FunctionFacts), location: Location) !usize {
    for (functions.items, 0..) |function, index| {
        if (std.mem.eql(u8, function.location.function, location.function) and std.mem.eql(u8, function.location.file orelse "", location.file orelse "")) return index;
    }
    try functions.append(arena, .{ .location = location });
    return functions.items.len - 1;
}

fn targetOf(arena: std.mem.Allocator, analysis: *Analysis, targets: *std.ArrayList(TargetFacts), address: u64) !*TargetFacts {
    var name: []const u8 = "unlabelled";
    var kind: @FieldType(TargetFacts, "kind") = .unlabelled;
    var regions = std.mem.reverseIterator(analysis.regions);
    while (regions.next()) |region| {
        if (address >= region.start and address < region.end) {
            name = analysis.zoneName(region.zone);
            kind = .region;
            break;
        }
    } else if (analysis.symbolizer.globalAt(address)) |global| {
        name = symbols.shortName(global);
        kind = .global;
    }
    for (targets.items) |*target| if (target.kind == kind and std.mem.eql(u8, target.name, name)) return target;
    try targets.append(arena, .{ .name = name, .kind = kind });
    return &targets.items[targets.items.len - 1];
}

fn gatherLimits(arena: std.mem.Allocator, analysis: *Analysis) ![]const LimitFacts {
    const trace = analysis.trace;
    var limits: std.ArrayList(LimitFacts) = .empty;
    for (trace.zones) |maybe_entry| {
        const entry = maybe_entry orelse continue;
        if (entry.kind != .limit) continue;
        var high_water: u64 = 0;
        var frame: ?u32 = null;
        for (analysis.usages) |usage| {
            if (usage.zone != entry.id or usage.value < high_water) continue;
            if (usage.value > high_water or frame == null) frame = usage.frame;
            high_water = usage.value;
        }
        try limits.append(arena, .{ .name = entry.name, .owner = "zui", .value = entry.value, .high_water = high_water, .frame = frame, .dropped = 0, .of_collector = false });
    }
    for (trace.limits) |row| {
        const name = if (row.ring == format.whole_run) @tagName(row.row) else try std.fmt.allocPrint(arena, "{s} (ring {d})", .{ @tagName(row.row), row.ring });
        try limits.append(arena, .{ .name = name, .owner = "zui_profile", .value = row.value, .high_water = row.high_water, .frame = null, .dropped = row.dropped, .of_collector = true });
    }
    return limits.items;
}

/// The `fraction` quantile of sorted values.
pub fn quantile(sorted: []const f64, fraction: f64) ?f64 {
    if (sorted.len == 0) return null;
    const position: usize = @intFromFloat(@floor(fraction * @as(f64, @floatFromInt(sorted.len - 1))));
    return sorted[position];
}

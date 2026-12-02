const std = @import("std");
const format = @import("zui_profile").format;
const Trace = @import("trace.zig").Trace;
const symbols = @import("symbols.zig");
const Location = symbols.Location;

pub const counter_count = std.meta.fields(format.Counter).len;
pub const CounterValues = [counter_count]?u64;
const no_counters: CounterValues = @splat(null);

/// What a ring's thread was: the one that ran `begin_frame`, the
/// collector's writer, or another.
pub const Role = union(enum) {
    ui,
    writer,
    ring: u16,

    pub fn format(role: Role, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (role) {
            .ui => try writer.writeAll("ui"),
            .writer => try writer.writeAll("writer"),
            .ring => |index| try writer.print("{d}", .{index}),
        }
    }
};

pub const RingSummary = struct {
    index: u16,
    os_id: ?u64,
    role: Role,
    records: usize,
    dropped: u64,
};

/// One zone from its begin to its end on one thread.
pub const ZoneInstance = struct {
    zone: u16,
    ring: u16,
    begin: u64,
    end: u64,
    depth: u16,
    parent: ?u32,
    /// Ended by a gap in the records, not by its own end.
    cut: bool = false,
    children_ticks: u64 = 0,
    direct_children: u32 = 0,
    descendants: u32 = 0,
    waits_ticks: u64 = 0,
    counters_at_begin: CounterValues = no_counters,
    counters_at_end: CounterValues = no_counters,
    children_counters: [counter_count]u64 = @splat(0),
    frame: ?u32 = null,

    pub fn inclusiveTicks(instance: ZoneInstance) u64 {
        return instance.end -| instance.begin;
    }

    /// The counter's change over the zone, its children's included.
    pub fn counterDelta(instance: ZoneInstance, counter: format.Counter) ?u64 {
        const index = @intFromEnum(counter);
        const at_begin = instance.counters_at_begin[index] orelse return null;
        const at_end = instance.counters_at_end[index] orelse return null;
        return at_end -% at_begin;
    }

    /// The counter's change in the zone's own code.
    pub fn ownCounter(instance: ZoneInstance, counter: format.Counter) ?u64 {
        const delta = instance.counterDelta(counter) orelse return null;
        return delta -| instance.children_counters[@intFromEnum(counter)];
    }
};

pub const IoOperation = struct {
    zone: u16,
    ring: u16,
    task: u32,
    begin: u64,
    end: u64,
    outcome: format.IoOutcome,
    bytes: u32,
    enclosing: ?u32,
    frame: ?u32 = null,
};

pub const Await = struct {
    zone: u16,
    ring: u16,
    task: u32,
    begin: u64,
    end: u64,
    addresses: []const u64,
    enclosing: ?u32,
    frame: ?u32 = null,
    /// Its task ended after the await began, so the thread stood waiting.
    waited: bool = false,
};

pub const Spawn = struct { zone: u16, ring: u16, ticks: u64, task: u32 };
pub const Task = struct { id: u32, ring: u16, begin: u64, end: ?u64 };
pub const Mark = struct { zone: u16, ring: u16, ticks: u64, frame: ?u32 = null };
pub const Region = struct { zone: u16, start: u64, end: u64 };
pub const Usage = struct { zone: u16, ticks: u64, value: u32, frame: ?u32 = null };

pub const Frame = struct {
    number: u32,
    begin: u64,
    end: u64,
    /// The UI thread's time on the frame, less its waits for the next.
    work_ns: f64,
};

/// The ring a sample was taken on, beside the sample.
pub const RingSample = struct { ring: u16, sample: format.Sample, frame: ?u32 = null };

/// A trace turned into zones, I/O, waits, frames and samples, on the
/// clock's ticks, with what converts them to time.
pub const Analysis = struct {
    trace: *const Trace,
    arena: std.mem.Allocator,
    rings: []const RingSummary,
    ui_ring: ?u16,
    zones: []ZoneInstance,
    ios: []IoOperation,
    awaits: []Await,
    spawns: []const Spawn,
    tasks: []const Task,
    marks: []Mark,
    regions: []const Region,
    usages: []Usage,
    frames: []const Frame,
    samples: []RingSample,
    nanoseconds_per_tick: f64,
    calibrated: bool,
    /// What one zone costs the collector, its begin and end recorded, as
    /// subtracted from the zones around it.
    zone_cost_ticks: f64,
    zone_cost_without_counters_ticks: f64,
    zone_cost_with_counters_ticks: ?f64,
    frame_interval_ns: f64,
    symbolizer: symbols.Symbolizer,

    pub const default_frame_interval_ns: f64 = 16_666_667;

    pub fn nanoseconds(analysis: *const Analysis, ticks: u64) f64 {
        return @as(f64, @floatFromInt(ticks)) * analysis.nanoseconds_per_tick;
    }

    pub fn milliseconds(analysis: *const Analysis, ticks: u64) f64 {
        return analysis.nanoseconds(ticks) / std.time.ns_per_ms;
    }

    /// The zone's time, less the collector's cost of the zones inside it.
    pub fn inclusiveNanoseconds(analysis: *const Analysis, instance: ZoneInstance) f64 {
        const raw = analysis.nanoseconds(instance.inclusiveTicks());
        return @max(0, raw - analysis.zone_cost_ticks * @as(f64, @floatFromInt(instance.descendants)) * analysis.nanoseconds_per_tick);
    }

    /// The zone's own time: less its children, the collector's cost of
    /// them, and its waits.
    pub fn selfNanoseconds(analysis: *const Analysis, instance: ZoneInstance) f64 {
        const own_ticks = @as(f64, @floatFromInt(instance.inclusiveTicks())) - @as(f64, @floatFromInt(instance.children_ticks + instance.waits_ticks)) -
            analysis.zone_cost_ticks * @as(f64, @floatFromInt(instance.direct_children));
        return @max(0, own_ticks * analysis.nanoseconds_per_tick);
    }

    pub fn roleOf(analysis: *const Analysis, ring: u16) Role {
        for (analysis.rings) |summary| if (summary.index == ring) return summary.role;
        return .{ .ring = ring };
    }

    pub fn zoneName(analysis: *const Analysis, id: u16) []const u8 {
        return if (analysis.trace.zone(id)) |entry| entry.name else "?";
    }

    pub fn zoneKind(analysis: *const Analysis, id: u16) format.ZoneKind {
        return if (analysis.trace.zone(id)) |entry| entry.kind else @enumFromInt(255);
    }

    /// The source of a zone: its call site for the application's, its name
    /// alone for the core's and the collector's.
    pub fn zoneLocation(analysis: *const Analysis, id: u16) Location {
        const entry = analysis.trace.zone(id) orelse return .unknown;
        if (entry.file.len == 0) return .{ .function = entry.name };
        return .{ .function = entry.name, .file = entry.file, .line = entry.line };
    }

    /// The frame whose span holds `ticks`.
    pub fn frameAt(analysis: *const Analysis, ticks: u64) ?u32 {
        const frames = analysis.frames;
        var low: usize = 0;
        var high: usize = frames.len;
        while (low < high) {
            const middle = (low + high) / 2;
            if (frames[middle].begin <= ticks) low = middle + 1 else high = middle;
        }
        if (low == 0) return null;
        const frame = frames[low - 1];
        return if (ticks < frame.end) frame.number else null;
    }

    pub fn taskOf(analysis: *const Analysis, id: u32) ?Task {
        if (id == 0) return null;
        for (analysis.tasks) |task| if (task.id == id) return task;
        return null;
    }

    /// The innermost of the application's zones around a zone instance,
    /// itself included.
    pub fn applicationZoneAround(analysis: *const Analysis, instance_index: ?u32) ?u32 {
        var at = instance_index;
        while (at) |index| {
            const instance = analysis.zones[index];
            if (analysis.zoneKind(instance.zone) == .application_zone) return index;
            at = instance.parent;
        }
        return null;
    }

    /// The first frame of a walked stack that is the application's own,
    /// past the standard library's and the collector's, also where their
    /// code was inlined into the application's.
    pub fn callSite(analysis: *Analysis, addresses: []const u64) Location {
        var first_known: ?Location = null;
        for (addresses) |address| {
            const location = analysis.symbolizer.locateReturn(address);
            if (location.isUnknown()) continue;
            if (first_known == null) first_known = location;
            if (!symbols.isLibraryFile(location.file orelse continue)) return location;
            const holder = analysis.symbolizer.locateHolder(address -| 1) orelse continue;
            if (!symbols.isLibraryFile(holder.file orelse continue)) return holder;
        }
        return first_known orelse .unknown;
    }
};

const OpenZone = struct { instance: u32 };
const OpenIo = struct { zone: u16, task: u32, begin: u64, enclosing: ?u32 };
const OpenAwait = struct { zone: u16, task: u32, begin: u64, enclosing: ?u32, addresses: std.ArrayList(u64) };

const Boundary = union(enum) { none, begin: u32, end: u32 };

pub fn analyze(arena: std.mem.Allocator, io: std.Io, trace: *const Trace) !Analysis {
    var zones: std.ArrayList(ZoneInstance) = .empty;
    var ios: std.ArrayList(IoOperation) = .empty;
    var awaits: std.ArrayList(Await) = .empty;
    var spawns: std.ArrayList(Spawn) = .empty;
    var tasks: std.ArrayList(Task) = .empty;
    var marks: std.ArrayList(Mark) = .empty;
    var regions: std.ArrayList(Region) = .empty;
    var usages: std.ArrayList(Usage) = .empty;
    var samples: std.ArrayList(RingSample) = .empty;

    for (trace.rings) |*ring| {
        var open_zones: std.ArrayList(OpenZone) = .empty;
        var open_ios: std.ArrayList(OpenIo) = .empty;
        var open_awaits: std.ArrayList(OpenAwait) = .empty;
        var high_halves: [counter_count]u32 = @splat(0);
        var boundary: Boundary = .none;
        var region_start: ?u64 = null;
        var last_ticks: u64 = 0;
        var handovers_passed: usize = 0;

        for (ring.records.items, 0..) |record, record_index| {
            while (handovers_passed < ring.handovers.items.len and ring.handovers.items[handovers_passed] == record_index) : (handovers_passed += 1) {
                while (open_zones.items.len > 0) closeZone(zones.items, &open_zones, last_ticks, true);
                open_ios.clearRetainingCapacity();
                open_awaits.clearRetainingCapacity();
                boundary = .none;
            }
            const is_address = record.kind == .address or record.kind == .region;
            switch (record.kind) {
                .begin => {
                    const parent: ?u32 = if (open_zones.items.len > 0) open_zones.items[open_zones.items.len - 1].instance else null;
                    try zones.append(arena, .{ .zone = record.zone, .ring = ring.index, .begin = record.ticks, .end = record.ticks, .depth = @intCast(open_zones.items.len), .parent = parent });
                    const index: u32 = @intCast(zones.items.len - 1);
                    try open_zones.append(arena, .{ .instance = index });
                    boundary = .{ .begin = index };
                },
                .end => {
                    boundary = .none;
                    const position = for (0..open_zones.items.len) |back| {
                        const at = open_zones.items.len - 1 - back;
                        if (zones.items[open_zones.items[at].instance].zone == record.zone) break at;
                    } else continue;
                    while (open_zones.items.len > position + 1) closeZone(zones.items, &open_zones, record.ticks, true);
                    const closed = open_zones.items[position].instance;
                    closeZone(zones.items, &open_zones, record.ticks, false);
                    boundary = .{ .end = closed };
                },
                .counter_high => {
                    if (record.detail < counter_count) high_halves[record.detail] = record.value;
                },
                .counter => {
                    if (record.detail >= counter_count) continue;
                    const value = (@as(u64, high_halves[record.detail]) << 32) | record.value;
                    switch (boundary) {
                        .begin => |index| zones.items[index].counters_at_begin[record.detail] = value,
                        .end => |index| zones.items[index].counters_at_end[record.detail] = value,
                        .none => {},
                    }
                },
                .mark => try marks.append(arena, .{ .zone = record.zone, .ring = ring.index, .ticks = record.ticks }),
                .io_begin => try open_ios.append(arena, .{ .zone = record.zone, .task = record.value, .begin = record.ticks, .enclosing = innermost(open_zones.items) }),
                .io_end => {
                    const position = for (0..open_ios.items.len) |back| {
                        const at = open_ios.items.len - 1 - back;
                        if (open_ios.items[at].zone == record.zone) break at;
                    } else continue;
                    const begun = open_ios.items[position];
                    open_ios.shrinkRetainingCapacity(position);
                    try ios.append(arena, .{
                        .zone = record.zone,
                        .ring = ring.index,
                        .task = begun.task,
                        .begin = begun.begin,
                        .end = record.ticks,
                        .outcome = @enumFromInt(record.detail),
                        .bytes = record.value,
                        .enclosing = begun.enclosing,
                    });
                },
                .spawn => try spawns.append(arena, .{ .zone = record.zone, .ring = ring.index, .ticks = record.ticks, .task = record.value }),
                .task_begin => try tasks.append(arena, .{ .id = record.value, .ring = ring.index, .begin = record.ticks, .end = null }),
                .task_end => {
                    for (0..tasks.items.len) |back| {
                        const task = &tasks.items[tasks.items.len - 1 - back];
                        if (task.id == record.value and task.ring == ring.index and task.end == null) {
                            task.end = record.ticks;
                            break;
                        }
                    }
                },
                .await_begin => try open_awaits.append(arena, .{ .zone = record.zone, .task = record.value, .begin = record.ticks, .enclosing = innermost(open_zones.items), .addresses = .empty }),
                .address => {
                    if (open_awaits.items.len > 0) try open_awaits.items[open_awaits.items.len - 1].addresses.append(arena, record.ticks);
                },
                .await_end => {
                    const position = for (0..open_awaits.items.len) |back| {
                        const at = open_awaits.items.len - 1 - back;
                        if (open_awaits.items[at].zone == record.zone and open_awaits.items[at].task == record.value) break at;
                    } else continue;
                    const begun = open_awaits.items[position];
                    open_awaits.shrinkRetainingCapacity(position);
                    if (begun.enclosing) |index| zones.items[index].waits_ticks += record.ticks -| begun.begin;
                    try awaits.append(arena, .{
                        .zone = record.zone,
                        .ring = ring.index,
                        .task = record.value,
                        .begin = begun.begin,
                        .end = record.ticks,
                        .addresses = begun.addresses.items,
                        .enclosing = begun.enclosing,
                    });
                },
                .region => {
                    if (record.detail == format.region_start) {
                        region_start = record.ticks;
                    } else if (region_start) |start| {
                        try regions.append(arena, .{ .zone = record.zone, .start = start, .end = record.ticks });
                        region_start = null;
                    }
                },
                .usage => try usages.append(arena, .{ .zone = record.zone, .ticks = record.ticks, .value = record.value }),
                .gap => {
                    while (open_zones.items.len > 0) closeZone(zones.items, &open_zones, last_ticks, true);
                    open_ios.clearRetainingCapacity();
                    open_awaits.clearRetainingCapacity();
                    boundary = .none;
                },
                _ => {},
            }
            if (!is_address and record.kind != .gap) last_ticks = @max(last_ticks, record.ticks);
        }
        while (open_zones.items.len > 0) closeZone(zones.items, &open_zones, last_ticks, true);
        for (ring.samples.items) |sample| try samples.append(arena, .{ .ring = ring.index, .sample = sample });
    }

    for (awaits.items) |*waited| {
        for (tasks.items) |task| {
            if (task.id != waited.task or waited.task == 0) continue;
            if ((task.end orelse std.math.maxInt(u64)) > waited.begin) waited.waited = true;
        }
    }

    var analysis: Analysis = .{
        .trace = trace,
        .arena = arena,
        .rings = &.{},
        .ui_ring = null,
        .zones = zones.items,
        .ios = ios.items,
        .awaits = awaits.items,
        .spawns = spawns.items,
        .tasks = tasks.items,
        .marks = marks.items,
        .regions = regions.items,
        .usages = usages.items,
        .frames = &.{},
        .samples = samples.items,
        .nanoseconds_per_tick = 1,
        .calibrated = false,
        .zone_cost_ticks = 0,
        .zone_cost_without_counters_ticks = 0,
        .zone_cost_with_counters_ticks = null,
        .frame_interval_ns = Analysis.default_frame_interval_ns,
        .symbolizer = try .init(arena, io, trace.modules()),
    };
    calibrate(&analysis);
    try summarizeRings(&analysis);
    try findFrames(&analysis);
    return analysis;
}

fn innermost(open_zones: []const OpenZone) ?u32 {
    return if (open_zones.len > 0) open_zones[open_zones.len - 1].instance else null;
}

fn closeZone(zones: []ZoneInstance, open_zones: *std.ArrayList(OpenZone), ticks: u64, cut: bool) void {
    const closed_index = open_zones.pop().?.instance;
    const closed = &zones[closed_index];
    closed.end = @max(ticks, closed.begin);
    closed.cut = cut;
    if (closed.parent) |parent_index| {
        const parent = &zones[parent_index];
        parent.children_ticks += closed.inclusiveTicks();
        parent.direct_children += 1;
        parent.descendants += 1 + closed.descendants;
        for (0..counter_count) |counter| {
            const at_begin = closed.counters_at_begin[counter] orelse continue;
            const at_end = closed.counters_at_end[counter] orelse continue;
            parent.children_counters[counter] +%= at_end -% at_begin;
        }
    }
}

fn medianCost(batches: format.CostBatches) f64 {
    var values: [64]u64 = undefined;
    const count = @min(batches.count(), values.len);
    if (count == 0 or batches.zones_per_batch == 0) return 0;
    for (0..count) |index| values[index] = batches.batch(index);
    std.mem.sortUnstable(u64, values[0..count], {}, std.sort.asc(u64));
    return @as(f64, @floatFromInt(values[count / 2])) / @as(f64, @floatFromInt(batches.zones_per_batch));
}

fn calibrate(analysis: *Analysis) void {
    const trace = analysis.trace;
    if (trace.run.clock == .monotonic) {
        analysis.nanoseconds_per_tick = 1;
        analysis.calibrated = true;
    } else if (trace.calibration_at_init) |at_init| {
        if (trace.calibration_at_deinit) |at_deinit| {
            if (at_deinit.ticks > at_init.ticks and at_deinit.nanoseconds > at_init.nanoseconds) {
                analysis.nanoseconds_per_tick = @as(f64, @floatFromInt(at_deinit.nanoseconds - at_init.nanoseconds)) / @as(f64, @floatFromInt(at_deinit.ticks - at_init.ticks));
                analysis.calibrated = true;
            }
        }
    }
    if (trace.cost) |cost| {
        analysis.zone_cost_without_counters_ticks = medianCost(cost.without_counters);
        if (cost.with_counters) |with_counters| analysis.zone_cost_with_counters_ticks = medianCost(with_counters);
    }
    const counted = trace.has(.counters) and analysis.zone_cost_with_counters_ticks != null;
    analysis.zone_cost_ticks = if (counted) analysis.zone_cost_with_counters_ticks.? else analysis.zone_cost_without_counters_ticks;
}

fn summarizeRings(analysis: *Analysis) !void {
    const trace = analysis.trace;
    const begin_frame = if (trace.zoneNamed("begin_frame")) |entry| entry.id else null;
    const writer_zone = if (trace.zoneNamed("profile_writer")) |entry| entry.id else null;
    var begin_frames: std.AutoArrayHashMapUnmanaged(u16, usize) = .empty;
    var writer_rings: std.AutoArrayHashMapUnmanaged(u16, void) = .empty;
    for (analysis.zones) |instance| {
        if (begin_frame != null and instance.zone == begin_frame.?) {
            const entry = try begin_frames.getOrPutValue(analysis.arena, instance.ring, 0);
            entry.value_ptr.* += 1;
        }
        if (writer_zone != null and instance.zone == writer_zone.?) try writer_rings.put(analysis.arena, instance.ring, {});
    }
    var most: usize = 0;
    for (begin_frames.keys(), begin_frames.values()) |ring, count| {
        if (count > most) {
            most = count;
            analysis.ui_ring = ring;
        }
    }
    const summaries = try analysis.arena.alloc(RingSummary, trace.rings.len);
    for (trace.rings, summaries) |ring, *summary| {
        const role: Role = if (analysis.ui_ring == ring.index) .ui else if (writer_rings.contains(ring.index)) .writer else .{ .ring = ring.index };
        summary.* = .{
            .index = ring.index,
            .os_id = ring.os_id,
            .role = role,
            .records = ring.records.items.len,
            .dropped = if (trace.limitRow(.records_per_ring, ring.index)) |row| row.dropped else 0,
        };
    }
    analysis.rings = summaries;
}

fn findFrames(analysis: *Analysis) !void {
    const ui_ring = analysis.ui_ring orelse return;
    const trace = analysis.trace;
    const begin_frame = trace.zoneNamed("begin_frame").?.id;
    const wait_for_frame = if (trace.zoneNamed("wait_for_frame")) |entry| entry.id else null;
    const end_frame = if (trace.zoneNamed("end_frame")) |entry| entry.id else null;
    var starts: std.ArrayList(u64) = .empty;
    var last_ticks: u64 = 0;
    for (analysis.zones) |instance| {
        if (instance.ring != ui_ring) continue;
        if (instance.zone == begin_frame) try starts.append(analysis.arena, instance.begin);
        last_ticks = @max(last_ticks, instance.end);
    }
    const frames = try analysis.arena.alloc(Frame, starts.items.len);
    for (frames, 0..) |*frame, index| {
        const end = if (index + 1 < starts.items.len) starts.items[index + 1] else last_ticks;
        frame.* = .{ .number = @intCast(index), .begin = starts.items[index], .end = @max(end, starts.items[index]), .work_ns = 0 };
    }
    analysis.frames = frames;

    var idle_ticks = try analysis.arena.alloc(u64, frames.len);
    @memset(idle_ticks, 0);
    var frame_end_ticks = try analysis.arena.alloc(u64, frames.len);
    @memset(frame_end_ticks, 0);
    for (analysis.zones) |*instance| {
        instance.frame = analysis.frameAt(instance.begin);
        if (instance.ring != ui_ring) continue;
        const frame = instance.frame orelse continue;
        const kind = analysis.zoneKind(instance.zone);
        if ((wait_for_frame != null and instance.zone == wait_for_frame.?) or (kind == .collector and instance.depth == 0)) {
            idle_ticks[frame] += instance.inclusiveTicks();
        }
        if (end_frame != null and instance.zone == end_frame.?) frame_end_ticks[frame] = @max(frame_end_ticks[frame], instance.end);
    }
    for (analysis.ios) |*operation| {
        operation.frame = analysis.frameAt(operation.begin);
        if (operation.ring != ui_ring or operation.enclosing != null) continue;
        const frame = operation.frame orelse continue;
        if (frame_end_ticks[frame] != 0 and operation.begin >= frame_end_ticks[frame]) idle_ticks[frame] += operation.end -| operation.begin;
    }
    for (frames, idle_ticks) |*frame, idle| frame.work_ns = analysis.nanoseconds((frame.end - frame.begin) -| idle);
    for (analysis.awaits) |*waited| waited.frame = analysis.frameAt(waited.begin);
    for (analysis.marks) |*mark| mark.frame = analysis.frameAt(mark.ticks);
    for (analysis.usages) |*usage| usage.frame = analysis.frameAt(usage.ticks);
    for (analysis.samples) |*sampled| sampled.frame = analysis.frameAt(sampled.sample.ticks);
}

const std = @import("std");
const Io = std.Io;
const format = @import("zui_profile").format;
const analysis = @import("analysis.zig");
const trace_module = @import("trace.zig");
const Trace = trace_module.Trace;

const ns_per_us = std.time.ns_per_us;
const ns_per_ms = std.time.ns_per_ms;

/// What one call of a zone, or of an I/O operation, takes on a `Clock`.
pub const Charge = struct {
    /// The zone's name in the trace's zone table, or the I/O operation's.
    name: []const u8,
    nanoseconds: u64,
    /// What each hardware counter counts in one call, when the clock
    /// charges the counters too.
    counted: std.EnumArray(format.Counter, u64) = .initFill(0),
};

/// What the injected fixture's zones and reads take on the test's clock,
/// as long as it spins or reads for them on a machine with nothing else
/// to do; `sumTideTable` counted as its loop over the packed array.
pub const fixture_charges = [_]Charge{
    .{ .name = "planBerths", .nanoseconds = 500 * ns_per_us },
    .{ .name = "chartCourse", .nanoseconds = 12 * ns_per_ms },
    .{ .name = "sumTideTable", .nanoseconds = 200 * ns_per_us, .counted = .initDefault(0, .{ .cycles = 100_000, .instructions = 200_000, .llc_misses = 10 }) },
    .{ .name = "fileReadPositional", .nanoseconds = 2 * ns_per_ms },
};

/// `fixture_charges` with `name` slower by `percent`.
pub fn fixtureChargesSlowedDown(name: []const u8, percent: u64) [fixture_charges.len]Charge {
    var charges = fixture_charges;
    for (&charges) |*charge| {
        if (std.mem.eql(u8, charge.name, name)) charge.nanoseconds = charge.nanoseconds * (100 + percent) / 100;
    }
    return charges;
}

/// A clock a test sets, in place of the one a run read: on each thread,
/// every zone and I/O operation in `charges` takes what it is charged,
/// and every other record `step_nanoseconds` after the thread's last, so
/// no verdict on the trace depends on how busy the machine was when it
/// ran. A thread that wakes behind another's latest record starts from
/// it, as a thread waiting for another does.
pub const Clock = struct {
    charges: []const Charge = &fixture_charges,
    step_nanoseconds: u64 = ns_per_us,
    /// Each charged call takes up to this share of its charge more or
    /// less, drawn from `seed`, as two runs of one build differ.
    jitter_percent: u64 = 0,
    seed: u64 = 0,
    counters: enum { as_read, charged } = .as_read,
};

const first_tick: u64 = 1_000_000_000;

const Retimed = struct { original: u64, retimed: u64 };

/// `bytes`, a trace, with every timed record and sample moved onto
/// `clock`, one nanosecond a tick, and the collector's measured cost
/// taken out, since the clock charges nothing for it. The records keep
/// their order on each thread, and across threads the order the run's
/// clock gave them.
pub fn retime(arena: std.mem.Allocator, bytes: []const u8, clock: Clock) ![]const u8 {
    const trace = try Trace.read(arena, bytes);
    const charge_of_zone = try arena.alloc(?*const Charge, trace.zones.len);
    for (charge_of_zone, trace.zones) |*charge_of, entry| {
        charge_of.* = null;
        const zone = entry orelse continue;
        for (clock.charges) |*charge| {
            if (std.mem.eql(u8, charge.name, zone.name)) charge_of.* = charge;
        }
    }

    const rings = trace.rings;
    const next_record = try arena.alloc(usize, rings.len);
    @memset(next_record, 0);
    const timelines = try arena.alloc(std.ArrayList(Retimed), rings.len);
    @memset(timelines, .empty);
    const counted = try arena.alloc([analysis.counter_count]u64, rings.len);
    @memset(counted, @splat(0));
    var prng: std.Random.DefaultPrng = .init(clock.seed);
    const random = prng.random();
    const ring_now = try arena.alloc(u64, rings.len);
    @memset(ring_now, first_tick);
    var latest = first_tick;

    for (rings, next_record, counted) |*ring, *next, *ring_counted| try retimeUntimed(ring.records.items, next, first_tick, ring_counted, clock);
    while (true) {
        var earliest: ?usize = null;
        for (rings, next_record, 0..) |ring, next, index| {
            if (next == ring.records.items.len) continue;
            if (earliest == null or ring.records.items[next].ticks < rings[earliest.?].records.items[next_record[earliest.?]].ticks) earliest = index;
        }
        const index = earliest orelse break;
        const record = &rings[index].records.items[next_record[index]];
        next_record[index] += 1;
        const ends_a_call = record.kind == .end or record.kind == .io_end;
        const charge = if (ends_a_call and record.zone < charge_of_zone.len) charge_of_zone[record.zone] else null;
        var taken = clock.step_nanoseconds;
        if (charge) |charged| {
            taken = jittered(charged.nanoseconds, clock.jitter_percent, random);
            if (clock.counters == .charged) {
                for (&counted[index], 0..) |*total, counter| total.* += charged.counted.values[counter];
            }
        }
        const stamped = @max(ring_now[index] + taken, latest);
        ring_now[index] = stamped;
        latest = stamped;
        try timelines[index].append(arena, .{ .original = record.ticks, .retimed = stamped });
        record.ticks = stamped;
        try retimeUntimed(rings[index].records.items, &next_record[index], stamped, &counted[index], clock);
    }

    for (rings, timelines) |*ring, timeline| {
        for (ring.samples.items) |*sample| sample.ticks = retimedAt(timeline.items, sample.ticks);
    }
    return write(arena, bytes, rings, first_tick, latest + clock.step_nanoseconds);
}

/// Stamps the counters read at the timed record before them with its
/// time, `now`; an address's ticks hold no time, and stay.
fn retimeUntimed(records: []format.Record, next: *usize, now: u64, counted: *const [analysis.counter_count]u64, clock: Clock) !void {
    while (next.* < records.len) : (next.* += 1) {
        const record = &records[next.*];
        switch (record.kind) {
            .address, .region => {},
            .counter => {
                record.ticks = now;
                if (clock.counters == .charged and record.detail < analysis.counter_count) {
                    record.value = std.math.cast(u32, counted[record.detail]) orelse return error.ChargedCountersPastLowHalf;
                }
            },
            .counter_high => {
                record.ticks = now;
                if (clock.counters == .charged) record.value = 0;
            },
            else => return,
        }
    }
}

fn jittered(nanoseconds: u64, jitter_percent: u64, random: std.Random) u64 {
    const spread = nanoseconds * jitter_percent / 100;
    return nanoseconds - spread + random.uintAtMost(u64, 2 * spread);
}

/// Where `original` falls on the new clock: at the last record of its
/// thread stamped at or before it.
fn retimedAt(timeline: []const Retimed, original: u64) u64 {
    var low: usize = 0;
    var high: usize = timeline.len;
    while (low < high) {
        const middle = (low + high) / 2;
        if (timeline[middle].original <= original) low = middle + 1 else high = middle;
    }
    return if (low == 0) first_tick else timeline[low - 1].retimed;
}

fn write(arena: std.mem.Allocator, bytes: []const u8, rings: []const trace_module.Ring, clock_start: u64, clock_end: u64) ![]const u8 {
    var written: Io.Writer.Allocating = .init(arena);
    const out = &written.writer;
    try out.writeAll(bytes[0..@sizeOf(format.Header)]);
    var reader = try format.open(bytes);
    var chunks_written = false;
    var samples_written = false;
    while (reader.next()) |section| {
        const tag = section.known() orelse {
            try out.writeStruct(format.SectionHeader{ .tag = section.tag, .length = section.payload.len }, .little);
            try out.writeAll(section.payload);
            try format.writePadding(out, section.payload.len);
            continue;
        };
        switch (tag) {
            .chunk => {
                if (chunks_written) continue;
                chunks_written = true;
                for (rings) |ring| {
                    const length = 8 + ring.records.items.len * @sizeOf(format.Record);
                    try format.writeSectionHeader(out, .chunk, length);
                    try out.writeInt(u16, ring.index, .little);
                    try out.writeInt(u16, 0, .little);
                    try out.writeInt(u32, @intCast(ring.records.items.len), .little);
                    try format.writeRecords(out, ring.records.items);
                    try format.writePadding(out, length);
                }
            },
            .samples => {
                if (samples_written) continue;
                samples_written = true;
                for (rings) |ring| {
                    if (ring.samples.items.len == 0) continue;
                    var samples_length: u64 = 0;
                    for (ring.samples.items) |sample| samples_length += format.Sample.length(sample.depth);
                    try format.writeSamplesHeader(out, ring.index, @intCast(ring.samples.items.len), samples_length);
                    for (ring.samples.items) |sample| {
                        try sample.writeHead(out);
                        try out.writeAll(sample.addresses);
                    }
                    try format.writePadding(out, 8 + samples_length);
                }
            },
            .calibration_at_init, .calibration_at_deinit => {
                const at = if (tag == .calibration_at_init) clock_start else clock_end;
                try format.writeSectionHeader(out, tag, 16);
                try out.writeInt(u64, at, .little);
                try out.writeInt(u64, at, .little);
            },
            .cost => {
                const cost = format.Cost.parse(section.payload) orelse return error.UnreadableCost;
                const halves = [_]?format.CostBatches{ cost.without_counters, cost.with_counters };
                var length: u64 = 0;
                for (halves) |half| length += 4 + 8 * if (half) |batches| batches.count() else 0;
                try format.writeSectionHeader(out, .cost, length);
                for (halves) |half| {
                    const batches = half orelse format.CostBatches{ .zones_per_batch = 0, .ticks = &.{} };
                    try out.writeInt(u16, @intCast(batches.count()), .little);
                    try out.writeInt(u16, batches.zones_per_batch, .little);
                    try out.splatByteAll(0, 8 * batches.count());
                }
                try format.writePadding(out, length);
            },
            else => {
                try format.writeSectionHeader(out, tag, section.payload.len);
                try out.writeAll(section.payload);
                try format.writePadding(out, section.payload.len);
            },
        }
    }
    return written.written();
}

const std = @import("std");
const format = @import("zui_profile").format;
const report_file = @import("report.zig");

pub const Report = report_file.Report;

/// What a thread was: the one that ran `begin_frame`, the collector's
/// writer, or another, by its ring.
pub const Role = union(enum) {
    ui,
    writer,
    ring: u16,
};

/// One zone from its begin to its end on one thread, in nanoseconds from
/// the run's first record.
pub const Span = struct {
    begin: u64,
    end: u64,
    zone: u16,
    depth: u16,
    /// Ended by a gap in the records, not by its own end.
    cut: bool,
};

pub const IoSpan = struct {
    begin: u64,
    end: u64,
    zone: u16,
    bytes: u32,
    /// Begun outside every zone of its thread.
    outside_zones: bool,
};

/// An await whose task was still running when it began, so its thread
/// stood waiting.
pub const Wait = struct {
    begin: u64,
    end: u64,
    zone: u16,
    task: u32,
};

pub const Mark = struct {
    at: u64,
    zone: u16,
};

pub const Thread = struct {
    ring: u16,
    os_id: ?u64,
    role: Role,
    /// In the order they began.
    spans: []Span,
    /// The latest end among the spans up to each index, so
    /// `firstSpanEndingAfter` halves.
    latest_end_up_to: []u64,
    ios: []IoSpan,
    waits: []Wait,
    marks: []Mark,
    /// The deepest nesting of its spans, plus one; 0 without spans.
    levels: u16,

    pub fn firstSpanEndingAfter(thread: *const Thread, instant: u64) usize {
        return std.sort.partitionPoint(u64, thread.latest_end_up_to, instant, struct {
            fn before(at: u64, latest_end: u64) bool {
                return latest_end <= at;
            }
        }.before);
    }
};

/// A frame of the UI thread, from its `begin_frame` to the next.
pub const Frame = struct {
    begin: u64,
    end: u64,
    /// The UI thread's time on it, less its waits for the next frame.
    work_ns: u64,
};

pub const ZoneEntry = struct {
    name: []const u8 = "?",
    file: []const u8 = "",
    line: u32 = 0,
    kind: format.ZoneKind = @enumFromInt(255),
};

pub const EventKind = enum { zone, io, wait, mark };

/// One thing a frame did, as `zui-profile query --explain-frame` lists it.
pub const Event = struct {
    at: u64,
    kind: EventKind,
    thread: u16,
    zone: u16,
    depth: u16 = 0,
    duration: u64 = 0,
    bytes: u32 = 0,
};

pub const LoadError = error{ NotATrace, UnknownVersion, NoRunSection, NotAReport, UnknownSchema, OutOfMemory };

/// A trace and its analysis, read whole at `load`: every allocation is
/// made there, sized by what the trace holds, and freed at `deinit`.
pub const Model = struct {
    arena_state: std.heap.ArenaAllocator,
    report: Report,
    complete: bool,
    zones: []ZoneEntry,
    threads: []Thread,
    frames: []Frame,
    ui_thread: ?u16,
    /// The run's length, from its first record to its last.
    duration_ns: u64,
    nanoseconds_per_tick: f64,
    /// The most events any one frame holds, which `explainFrame` fills at
    /// most.
    most_events_in_a_frame: usize,
    bytes_allocated: usize,

    /// Reads `trace_bytes`, a raw trace, and `report_bytes`, its
    /// `report.json`; neither is kept, so both may be freed after.
    pub fn load(gpa: std.mem.Allocator, trace_bytes: []const u8, report_bytes: []const u8) LoadError!Model {
        var model: Model = undefined;
        model.arena_state = .init(gpa);
        errdefer model.arena_state.deinit();
        const arena = model.arena_state.allocator();
        model.report = report_file.parse(arena, report_bytes) catch |err| return err;
        try model.readTrace(arena, trace_bytes);
        model.bytes_allocated = model.arena_state.queryCapacity();
        return model;
    }

    pub fn deinit(model: *Model) void {
        model.arena_state.deinit();
        model.* = undefined;
    }

    pub fn zone(model: *const Model, id: u16) ZoneEntry {
        return if (id < model.zones.len) model.zones[id] else .{};
    }

    pub fn zoneName(model: *const Model, id: u16) []const u8 {
        return model.zone(id).name;
    }

    /// The frame whose span holds `instant`.
    pub fn frameAt(model: *const Model, instant: u64) ?u32 {
        const after = std.sort.partitionPoint(Frame, model.frames, instant, struct {
            fn atOrBefore(at: u64, frame: Frame) bool {
                return frame.begin <= at;
            }
        }.atOrBefore);
        if (after == 0) return null;
        return if (instant < model.frames[after - 1].end) @intCast(after - 1) else null;
    }

    /// The slowest frame by its work; null without frames.
    pub fn slowestFrame(model: *const Model) ?u32 {
        if (model.frames.len == 0) return null;
        var slowest: u32 = 0;
        for (model.frames, 0..) |frame, index| {
            if (frame.work_ns > model.frames[slowest].work_ns) slowest = @intCast(index);
        }
        return slowest;
    }

    /// Everything frame `number` did on every thread, in the order it
    /// began, written into `into`, which holds `most_events_in_a_frame`.
    pub fn explainFrame(model: *const Model, number: u32, into: []Event) []Event {
        const frame = model.frames[number];
        var count: usize = 0;
        for (model.threads, 0..) |*thread, thread_index| {
            const index: u16 = @intCast(thread_index);
            var at = thread.firstSpanEndingAfter(frame.begin);
            while (at < thread.spans.len and thread.spans[at].begin < frame.end) : (at += 1) {
                const span = thread.spans[at];
                if (span.begin < frame.begin or count == into.len) continue;
                into[count] = .{ .at = span.begin, .kind = .zone, .thread = index, .zone = span.zone, .depth = span.depth, .duration = span.end - span.begin };
                count += 1;
            }
            for (inFrame(IoSpan, thread.ios, frame)) |done| {
                if (count == into.len) break;
                into[count] = .{ .at = done.begin, .kind = .io, .thread = index, .zone = done.zone, .duration = done.end -| done.begin, .bytes = done.bytes };
                count += 1;
            }
            for (inFrame(Wait, thread.waits, frame)) |waited| {
                if (count == into.len) break;
                into[count] = .{ .at = waited.begin, .kind = .wait, .thread = index, .zone = waited.zone, .duration = waited.end -| waited.begin };
                count += 1;
            }
            for (inFrame(Mark, thread.marks, frame)) |mark| {
                if (count == into.len) break;
                into[count] = .{ .at = mark.at, .kind = .mark, .thread = index, .zone = mark.zone };
                count += 1;
            }
        }
        std.sort.pdq(Event, into[0..count], {}, struct {
            fn lessThan(_: void, a: Event, b: Event) bool {
                return if (a.at != b.at) a.at < b.at else a.depth < b.depth;
            }
        }.lessThan);
        return into[0..count];
    }

    fn readTrace(model: *Model, arena: std.mem.Allocator, bytes: []const u8) LoadError!void {
        var reader = try format.open(bytes);
        const first = reader.next() orelse return error.NoRunSection;
        if (first.known() != .run) return error.NoRunSection;
        const run = format.RunInfo.parse(first.payload) orelse return error.NoRunSection;
        model.complete = false;

        var calibration_at_init: ?format.Calibration = null;
        var calibration_at_deinit: ?format.Calibration = null;
        var ring_count: usize = 0;
        var zone_count: usize = 0;
        var earliest: u64 = std.math.maxInt(u64);
        var sections = reader;
        while (sections.next()) |section| switch (section.known() orelse continue) {
            .calibration_at_init => calibration_at_init = format.Calibration.parse(section.payload),
            .calibration_at_deinit => calibration_at_deinit = format.Calibration.parse(section.payload),
            .thread => if (format.Thread.parse(section.payload)) |thread| {
                ring_count = @max(ring_count, @as(usize, thread.ring) + 1);
            },
            .chunk => if (format.Chunk.parse(section.payload)) |chunk| {
                ring_count = @max(ring_count, @as(usize, chunk.ring) + 1);
                for (0..chunk.count) |index| {
                    const record = chunk.record(index);
                    if (record.kind != .address and record.kind != .region and record.kind != .gap) earliest = @min(earliest, record.ticks);
                }
            },
            .zone_table => if (format.ZoneTable.parse(section.payload)) |table| {
                var entries = table;
                while (entries.next()) |entry| zone_count = @max(zone_count, @as(usize, entry.id) + 1);
            },
            .end => model.complete = true,
            else => {},
        };
        model.nanoseconds_per_tick = ticksToNanoseconds(run.clock, calibration_at_init, calibration_at_deinit);
        if (earliest == std.math.maxInt(u64)) earliest = 0;

        model.zones = try arena.alloc(ZoneEntry, zone_count);
        @memset(model.zones, .{});
        const counts = try arena.alloc(RingCounts, ring_count);
        @memset(counts, .{});
        const os_ids = try arena.alloc(?u64, ring_count);
        @memset(os_ids, null);
        sections = reader;
        while (sections.next()) |section| switch (section.known() orelse continue) {
            .thread => if (format.Thread.parse(section.payload)) |thread| {
                os_ids[thread.ring] = thread.os_id;
            },
            .chunk => if (format.Chunk.parse(section.payload)) |chunk| {
                for (0..chunk.count) |index| counts[chunk.ring].add(chunk.record(index).kind);
            },
            .zone_table => if (format.ZoneTable.parse(section.payload)) |table| {
                var entries = table;
                while (entries.next()) |entry| model.zones[entry.id] = .{ .name = try arena.dupe(u8, entry.name), .file = try arena.dupe(u8, entry.file), .line = entry.line, .kind = entry.kind };
            },
            else => {},
        };

        var task_total: usize = 0;
        for (counts) |count| task_total += count.task_begins;
        var tasks: Tasks = .{ .entries = try arena.alloc(Task, task_total) };
        const pairers = try arena.alloc(Pairer, ring_count);
        model.threads = try arena.alloc(Thread, ring_count);
        for (model.threads, pairers, counts, os_ids, 0..) |*thread, *pairer, count, os_id, ring| {
            thread.* = .{
                .ring = @intCast(ring),
                .os_id = os_id,
                .role = .{ .ring = @intCast(ring) },
                .spans = try arena.alloc(Span, count.begins),
                .latest_end_up_to = try arena.alloc(u64, count.begins),
                .ios = try arena.alloc(IoSpan, count.io_begins),
                .waits = try arena.alloc(Wait, count.await_begins),
                .marks = try arena.alloc(Mark, count.marks),
                .levels = 0,
            };
            pairer.* = .{
                .open_spans = try arena.alloc(u32, count.begins),
                .open_ios = try arena.alloc(OpenIo, count.io_begins),
                .open_awaits = try arena.alloc(OpenAwait, count.await_begins),
            };
        }
        const scale: Scale = .{ .origin = earliest, .nanoseconds_per_tick = model.nanoseconds_per_tick };
        sections = reader;
        while (sections.next()) |section| switch (section.known() orelse continue) {
            .chunk => if (format.Chunk.parse(section.payload)) |chunk| {
                const thread = &model.threads[chunk.ring];
                const pairer = &pairers[chunk.ring];
                for (0..chunk.count) |index| pairer.take(thread, &tasks, scale, chunk.record(index));
            },
            else => {},
        };
        for (model.threads, pairers) |*thread, *pairer| pairer.finish(thread);
        tasks.sort();
        for (model.threads) |*thread| keepWaits(thread, &tasks);

        model.duration_ns = 0;
        for (model.threads) |*thread| {
            var latest_end: u64 = 0;
            for (thread.spans, thread.latest_end_up_to) |span, *latest_end_up_to_span| {
                latest_end = @max(latest_end, span.end);
                latest_end_up_to_span.* = latest_end;
                thread.levels = @max(thread.levels, span.depth + 1);
            }
            model.duration_ns = @max(model.duration_ns, latest_end);
            for (thread.ios) |done| model.duration_ns = @max(model.duration_ns, done.end);
            sortByBegin(IoSpan, thread.ios);
            sortByBegin(Wait, thread.waits);
        }
        try model.findFrames(arena);
        model.most_events_in_a_frame = model.mostEventsInAFrame();
    }

    fn findFrames(model: *Model, arena: std.mem.Allocator) !void {
        model.ui_thread = null;
        model.frames = &.{};
        const begin_frame = model.zoneNamed("begin_frame");
        const writer_zone = model.zoneNamed("profile_writer");
        var most: usize = 0;
        for (model.threads, 0..) |*thread, index| {
            var frames: usize = 0;
            var writes = false;
            for (thread.spans) |span| {
                if (begin_frame != null and span.zone == begin_frame.?) frames += 1;
                if (writer_zone != null and span.zone == writer_zone.?) writes = true;
            }
            if (writes) thread.role = .writer;
            if (frames > most) {
                most = frames;
                model.ui_thread = @intCast(index);
            }
        }
        const ui_index = model.ui_thread orelse return;
        const ui = &model.threads[ui_index];
        ui.role = .ui;
        const frames = try arena.alloc(Frame, most);
        var count: usize = 0;
        var last_end: u64 = 0;
        for (ui.spans) |span| {
            if (span.zone == begin_frame.?) {
                frames[count] = .{ .begin = span.begin, .end = span.begin, .work_ns = 0 };
                count += 1;
            }
            last_end = @max(last_end, span.end);
        }
        for (frames, 0..) |*frame, index| frame.end = @max(frame.begin, if (index + 1 < frames.len) frames[index + 1].begin else last_end);
        model.frames = frames;

        const idle = try arena.alloc(u64, frames.len);
        @memset(idle, 0);
        const frame_ends = try arena.alloc(u64, frames.len);
        @memset(frame_ends, 0);
        const wait_for_frame = model.zoneNamed("wait_for_frame");
        const end_frame = model.zoneNamed("end_frame");
        for (ui.spans) |span| {
            const number = model.frameAt(span.begin) orelse continue;
            const waits_for_next = wait_for_frame != null and span.zone == wait_for_frame.?;
            if (waits_for_next or (model.zone(span.zone).kind == .collector and span.depth == 0)) idle[number] += span.end - span.begin;
            if (end_frame != null and span.zone == end_frame.?) frame_ends[number] = @max(frame_ends[number], span.end);
        }
        for (ui.ios) |done| {
            if (!done.outside_zones) continue;
            const number = model.frameAt(done.begin) orelse continue;
            if (frame_ends[number] != 0 and done.begin >= frame_ends[number]) idle[number] += done.end -| done.begin;
        }
        for (frames, idle) |*frame, idle_ns| frame.work_ns = (frame.end - frame.begin) -| idle_ns;
    }

    fn zoneNamed(model: *const Model, name: []const u8) ?u16 {
        for (model.zones, 0..) |entry, id| {
            if (std.mem.eql(u8, entry.name, name)) return @intCast(id);
        }
        return null;
    }

    fn mostEventsInAFrame(model: *const Model) usize {
        var most: usize = 0;
        for (model.frames) |frame| {
            var count: usize = 0;
            for (model.threads) |*thread| {
                var at = thread.firstSpanEndingAfter(frame.begin);
                while (at < thread.spans.len and thread.spans[at].begin < frame.end) : (at += 1) {
                    count += @intFromBool(thread.spans[at].begin >= frame.begin);
                }
                count += inFrame(IoSpan, thread.ios, frame).len + inFrame(Wait, thread.waits, frame).len + inFrame(Mark, thread.marks, frame).len;
            }
            most = @max(most, count);
        }
        return most;
    }
};

fn ticksToNanoseconds(clock: ?format.ClockSource, at_init: ?format.Calibration, at_deinit: ?format.Calibration) f64 {
    if (clock == .monotonic) return 1;
    const first = at_init orelse return 1;
    const last = at_deinit orelse return 1;
    if (last.ticks <= first.ticks or last.nanoseconds <= first.nanoseconds) return 1;
    return @as(f64, @floatFromInt(last.nanoseconds - first.nanoseconds)) / @as(f64, @floatFromInt(last.ticks - first.ticks));
}

/// The items that start in `frame`.
fn inFrame(comptime Item: type, sorted_by_start: []const Item, frame: Frame) []const Item {
    const startOf = struct {
        fn of(item: Item) u64 {
            return if (@hasField(Item, "begin")) item.begin else item.at;
        }
    }.of;
    const first = std.sort.partitionPoint(Item, sorted_by_start, frame.begin, struct {
        fn before(at: u64, item: Item) bool {
            return startOf(item) < at;
        }
    }.before);
    const last = std.sort.partitionPoint(Item, sorted_by_start, frame.end, struct {
        fn before(at: u64, item: Item) bool {
            return startOf(item) < at;
        }
    }.before);
    return sorted_by_start[first..@max(first, last)];
}

fn sortByBegin(comptime Item: type, items: []Item) void {
    std.sort.pdq(Item, items, {}, struct {
        fn lessThan(_: void, a: Item, b: Item) bool {
            return a.begin < b.begin;
        }
    }.lessThan);
}

const RingCounts = struct {
    begins: usize = 0,
    io_begins: usize = 0,
    await_begins: usize = 0,
    marks: usize = 0,
    task_begins: usize = 0,

    fn add(counts: *RingCounts, kind: format.Kind) void {
        switch (kind) {
            .begin => counts.begins += 1,
            .io_begin => counts.io_begins += 1,
            .await_begin => counts.await_begins += 1,
            .mark => counts.marks += 1,
            .task_begin => counts.task_begins += 1,
            else => {},
        }
    }
};

const Scale = struct {
    origin: u64,
    nanoseconds_per_tick: f64,

    fn of(scale: Scale, ticks: u64) u64 {
        return std.math.lossyCast(u64, @as(f64, @floatFromInt(ticks -| scale.origin)) * scale.nanoseconds_per_tick);
    }
};

const Task = struct { id: u32, ring: u16, end: ?u64 };

/// Each task begun, and when it ended, for telling an await that waited
/// from one whose task had already ended.
const Tasks = struct {
    entries: []Task,
    count: usize = 0,

    fn begin(tasks: *Tasks, id: u32, ring: u16) void {
        if (tasks.count == tasks.entries.len) return;
        tasks.entries[tasks.count] = .{ .id = id, .ring = ring, .end = null };
        tasks.count += 1;
    }

    fn end(tasks: *Tasks, id: u32, ring: u16, at: u64) void {
        var back = tasks.count;
        while (back > 0) {
            back -= 1;
            const task = &tasks.entries[back];
            if (task.id == id and task.ring == ring and task.end == null) {
                task.end = at;
                return;
            }
        }
    }

    fn sort(tasks: *Tasks) void {
        std.sort.pdq(Task, tasks.entries[0..tasks.count], {}, struct {
            fn lessThan(_: void, a: Task, b: Task) bool {
                return a.id < b.id;
            }
        }.lessThan);
    }

    /// Whether a task `id` was still running at `instant`.
    fn runningAt(tasks: *const Tasks, id: u32, instant: u64) bool {
        if (id == 0) return false;
        const sorted = tasks.entries[0..tasks.count];
        var at = std.sort.lowerBound(Task, sorted, id, struct {
            fn order(wanted: u32, task: Task) std.math.Order {
                return std.math.order(wanted, task.id);
            }
        }.order);
        while (at < sorted.len and sorted[at].id == id) : (at += 1) {
            if ((sorted[at].end orelse std.math.maxInt(u64)) > instant) return true;
        }
        return false;
    }
};

const OpenIo = struct { zone: u16, begin: u64, outside_zones: bool };
const OpenAwait = struct { zone: u16, task: u32, begin: u64 };

/// Pairs one ring's begins with their ends, as the analyzer does: an end
/// closes the innermost open zone of its id and cuts those inside it, and
/// a gap cuts every open zone at the last instant before it.
const Pairer = struct {
    open_spans: []u32,
    open_ios: []OpenIo,
    open_awaits: []OpenAwait,
    open_span_count: usize = 0,
    open_io_count: usize = 0,
    open_await_count: usize = 0,
    span_count: usize = 0,
    io_count: usize = 0,
    await_count: usize = 0,
    mark_count: usize = 0,
    last: u64 = 0,

    fn take(pairer: *Pairer, thread: *Thread, tasks: *Tasks, scale: Scale, record: format.Record) void {
        const at = scale.of(record.ticks);
        switch (record.kind) {
            .begin => {
                thread.spans[pairer.span_count] = .{ .begin = at, .end = at, .zone = record.zone, .depth = @intCast(@min(pairer.open_span_count, std.math.maxInt(u16))), .cut = false };
                pairer.open_spans[pairer.open_span_count] = @intCast(pairer.span_count);
                pairer.open_span_count += 1;
                pairer.span_count += 1;
            },
            .end => {
                var position = pairer.open_span_count;
                const found = while (position > 0) {
                    position -= 1;
                    if (thread.spans[pairer.open_spans[position]].zone == record.zone) break true;
                } else false;
                if (found) {
                    while (pairer.open_span_count > position + 1) pairer.close(thread, at, true);
                    pairer.close(thread, at, false);
                }
            },
            .mark => {
                thread.marks[pairer.mark_count] = .{ .at = at, .zone = record.zone };
                pairer.mark_count += 1;
            },
            .io_begin => {
                pairer.open_ios[pairer.open_io_count] = .{ .zone = record.zone, .begin = at, .outside_zones = pairer.open_span_count == 0 };
                pairer.open_io_count += 1;
            },
            .io_end => {
                var position = pairer.open_io_count;
                while (position > 0) {
                    position -= 1;
                    const begun = pairer.open_ios[position];
                    if (begun.zone != record.zone) continue;
                    pairer.open_io_count = position;
                    thread.ios[pairer.io_count] = .{ .begin = begun.begin, .end = at, .zone = record.zone, .bytes = record.value, .outside_zones = begun.outside_zones };
                    pairer.io_count += 1;
                    break;
                }
            },
            .task_begin => tasks.begin(record.value, thread.ring),
            .task_end => tasks.end(record.value, thread.ring, at),
            .await_begin => {
                pairer.open_awaits[pairer.open_await_count] = .{ .zone = record.zone, .task = record.value, .begin = at };
                pairer.open_await_count += 1;
            },
            .await_end => {
                var position = pairer.open_await_count;
                while (position > 0) {
                    position -= 1;
                    const begun = pairer.open_awaits[position];
                    if (begun.zone != record.zone or begun.task != record.value) continue;
                    pairer.open_await_count = position;
                    thread.waits[pairer.await_count] = .{ .begin = begun.begin, .end = at, .zone = record.zone, .task = record.value };
                    pairer.await_count += 1;
                    break;
                }
            },
            .gap => {
                while (pairer.open_span_count > 0) pairer.close(thread, pairer.last, true);
                pairer.open_io_count = 0;
                pairer.open_await_count = 0;
            },
            else => {},
        }
        if (record.kind != .address and record.kind != .region and record.kind != .gap) pairer.last = @max(pairer.last, at);
    }

    fn close(pairer: *Pairer, thread: *Thread, at: u64, cut: bool) void {
        pairer.open_span_count -= 1;
        const span = &thread.spans[pairer.open_spans[pairer.open_span_count]];
        span.end = @max(at, span.begin);
        span.cut = cut;
    }

    fn finish(pairer: *Pairer, thread: *Thread) void {
        while (pairer.open_span_count > 0) pairer.close(thread, pairer.last, true);
        thread.spans = thread.spans[0..pairer.span_count];
        thread.latest_end_up_to = thread.latest_end_up_to[0..pairer.span_count];
        thread.ios = thread.ios[0..pairer.io_count];
        thread.waits = thread.waits[0..pairer.await_count];
        thread.marks = thread.marks[0..pairer.mark_count];
    }
};

fn keepWaits(thread: *Thread, tasks: *const Tasks) void {
    var kept: usize = 0;
    for (thread.waits) |waited| {
        if (!tasks.runningAt(waited.task, waited.begin)) continue;
        thread.waits[kept] = waited;
        kept += 1;
    }
    thread.waits = thread.waits[0..kept];
}

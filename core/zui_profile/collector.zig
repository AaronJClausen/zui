const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const format = @import("trace_format.zig");
const clock = @import("clock.zig");
const machine = @import("machine.zig");
const configuration = @import("config.zig");
const checks = @import("checks.zig");

const Config = configuration.Config;
const Output = configuration.Output;
const InitError = configuration.InitError;
const Record = format.Record;

/// The collector's own zones, after the core's in the zone table.
pub const CollectorZone = enum { profile_calibration, profile_writer, profile_flush };

/// Where each kind of zone starts in the zone table: the core's, the
/// collector's, each field of `std.Io.VTable` and `task`, each
/// `zui.Limit`, then the application's in the order of their first call.
pub const zone_ids = struct {
    pub const io_names = std.meta.fieldNames(std.Io.VTable).* ++ [_][:0]const u8{"task"};
    pub const first_collector = std.meta.fields(zui.TraceZone).len;
    pub const first_io = first_collector + std.meta.fields(CollectorZone).len;
    pub const first_limit = first_io + io_names.len;
    pub const first_application = first_limit + std.meta.fields(zui.Limit).len;

    pub fn core(zone: zui.TraceZone) u16 {
        return @intFromEnum(zone);
    }

    pub fn collector(zone: CollectorZone) u16 {
        return @intCast(first_collector + @intFromEnum(zone));
    }

    pub fn limit(of: zui.Limit) u16 {
        return @intCast(first_limit + @intFromEnum(of));
    }
};

const assigning: u16 = 0xFFFD;
const refused: u16 = 0xFFFE;
const off: u16 = 0xFFFF;
const first_sentinel = assigning;

comptime {
    std.debug.assert(zone_ids.first_application + 60000 < first_sentinel);
}

const limit_count = std.meta.fields(zui.Limit).len;
const core_zone_count = std.meta.fields(zui.TraceZone).len;
const cost_batches = 10;
const zones_per_cost_batch = 100;

const SiteInfo = struct {
    kind: format.ZoneKind,
    name: []const u8,
    file: []const u8 = "",
    module: []const u8 = "",
    line: u32 = 0,
    column: u32 = 0,
};

/// One call site's entry: its id in this run's zone table, beside the
/// run it was given in.
const Site = struct {
    info: SiteInfo,
    /// The run's generation in the high half, the id in the low.
    state: std.atomic.Value(u32) = .init(0),
};

fn SiteOf(comptime info: SiteInfo) type {
    return struct {
        var site: Site = .{ .info = info };
    };
}

/// The collector, built whether `-Dzui-profile` is given or not, so its
/// tests run in every build: `zui_profile`'s API is `Collector(enabled)`.
pub fn Collector(comptime enabled: bool) type {
    return struct {
        /// A zone begun by `zone`; `end` ends it.
        pub const Zone = if (enabled) RecordedZone else EmptyZone;

        const RecordedZone = struct {
            id: u16,

            pub inline fn end(self: RecordedZone) void {
                endZone(self.id);
            }
        };

        const EmptyZone = struct {
            pub inline fn end(_: EmptyZone) void {}
        };

        /// Begins a zone named by its call site, `source` being `@src()`.
        pub inline fn zone(comptime source: anytype) Zone {
            comptime checks.zoneSource(@TypeOf(source));
            if (!enabled) return .{};
            const Static = SiteOf(.{ .kind = .application_zone, .name = source.fn_name, .file = source.file, .module = source.module, .line = source.line, .column = source.column });
            return beginSite(&Static.site);
        }

        /// Records an instant labelled `label`, a comptime-known string.
        pub inline fn mark(comptime label: anytype) void {
            comptime checks.label("mark", @TypeOf(label));
            if (!enabled) return;
            const Static = SiteOf(.{ .kind = .mark, .name = label });
            recordSite(&Static.site, .mark);
        }

        /// Labels the memory `bytes` spans as `label`.
        pub inline fn region(comptime label: anytype, bytes: []const u8) void {
            comptime checks.label("region", @TypeOf(label));
            if (!enabled) return;
            const Static = SiteOf(.{ .kind = .region, .name = label });
            recordRegion(&Static.site, bytes);
        }

        /// Keeps, for each `zui.Limit`, the most a frame of a `Ui` has
        /// needed beside its value in `Ui.limits`, recorded as it rises.
        pub fn observe(comptime Ui: type, diagnostics: *const zui.Diagnostics) void {
            comptime checks.context(Ui);
            if (!enabled) return;
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return;
            const ring = ringOf(generation) orelse return;
            for (std.enums.values(zui.Limit), 0..) |limit, index| {
                const allowed: usize = switch (limit) {
                    inline else => |field| @intCast(@field(Ui.limits, @tagName(field))),
                };
                run.limit_values[index].store(allowed, .monotonic);
                const needed = diagnostics.needed.get(limit);
                const most_before = run.limit_needed[index].fetchMax(needed, .monotonic);
                if (needed > most_before) ring.push(.{ .ticks = now(), .zone = zone_ids.limit(limit), .kind = .usage, .value = needed });
            }
        }

        /// A tracer that records each of the core's zones and passes it on
        /// to `Inner`, a tracer or `void`.
        pub fn TracerOver(comptime Inner: type) type {
            comptime checks.tracerOver(Inner);
            if (!enabled) return Inner;
            return struct {
                const InnerSpan = if (Inner == void) void else @TypeOf(Inner.zuiBegin(zui.TraceZone.begin_frame));

                /// A zone begun, and the ticks it began at; 0 when it was
                /// not recorded.
                pub const Span = struct {
                    zone: zui.TraceZone,
                    began: u64,
                    inner: InnerSpan,
                };

                pub fn zuiBegin(comptime zone_begun: zui.TraceZone) Span {
                    const began = recordFixed(zone_ids.core(zone_begun), .begin);
                    if (zone_begun == .begin_frame) this_thread.frame_ticks = @splat(0);
                    return .{ .zone = zone_begun, .began = began, .inner = if (Inner == void) {} else Inner.zuiBegin(zone_begun) };
                }

                pub fn zuiEnd(span: Span) void {
                    if (Inner != void) Inner.zuiEnd(span.inner);
                    const ended = recordFixed(zone_ids.core(span.zone), .end);
                    if (span.began != 0 and ended != 0) this_thread.frame_ticks[@intFromEnum(span.zone)] +%= ended -% span.began;
                }
            };
        }

        /// `TracerOver(void)`.
        pub const Tracer = TracerOver(void);

        /// `inner`, for the application to pass where it passed its own.
        /// Its operations are not recorded yet, so it is `inner` itself.
        pub fn Io(inner: anytype) std.Io {
            comptime checks.io(@TypeOf(inner));
            return inner;
        }

        /// Starts a run: allocates every ring and table from `gpa`, once,
        /// calibrates the clock, measures its own cost, reads the machine,
        /// writes the trace's first sections to `output`, starts the
        /// writer on `io`'s concurrency, and turns recording on.
        pub fn init(gpa: std.mem.Allocator, io: std.Io, output: Output, comptime config: Config) InitError!void {
            comptime checks.config(config);
            if (!enabled) return;
            if (started.cmpxchgStrong(false, true, .acquire, .monotonic) != null) return error.AlreadyRunning;
            errdefer started.store(false, .release);
            try start(gpa, io, output, config);
        }

        /// Ends the run: turns recording off, stops the writer, copies what
        /// the rings hold, writes the closing sections and frees what
        /// `init` allocated. Call it once the other threads that record
        /// have stopped.
        pub fn deinit() void {
            if (!enabled) return;
            if (!started.load(.acquire)) return;
            stop();
            started.store(false, .release);
        }

        /// Copies the rings to the trace on the calling thread, for an `Io`
        /// that runs no work concurrently; recorded as `profile_flush`.
        pub fn flush() void {
            if (!enabled) return;
            if (generation_in_use.load(.acquire) == 0) return;
            copyAsZone(.profile_flush);
        }

        /// The nanoseconds the calling thread's frame, from its last
        /// `begin_frame`, spent in each zone, by the calibration so far.
        pub fn frameTimes() std.EnumArray(zui.TraceZone, u64) {
            var times: std.EnumArray(zui.TraceZone, u64) = .initFill(0);
            if (!enabled) return times;
            const generation = generation_in_use.load(.acquire);
            if (generation == 0 or this_thread.generation != generation) return times;
            const rate = clock.ticksPerNanosecond(run.calibration_at_init, .{ .ticks = now(), .nanoseconds = clock.monotonicNanoseconds(run.io) });
            for (std.enums.values(zui.TraceZone)) |traced| {
                const ticks: f64 = @floatFromInt(this_thread.frame_ticks[@intFromEnum(traced)]);
                times.set(traced, std.math.lossyCast(u64, ticks / rate));
            }
            return times;
        }

        /// What one zone costs, its begin and end recorded: the median of
        /// the batches `init` timed, as the analyzer takes it.
        pub const OwnCost = struct {
            ticks_per_zone: f64 = 0,
            ticks_per_nanosecond: f64 = 1,
            clock_source: format.ClockSource = .monotonic,

            pub fn nanosecondsPerZone(cost: OwnCost) f64 {
                return cost.ticks_per_zone / cost.ticks_per_nanosecond;
            }
        };

        /// The running run's `OwnCost`, by the calibration so far; zero
        /// while no run is.
        pub fn ownCost() OwnCost {
            if (!enabled or !started.load(.acquire)) return .{};
            var sorted = run.cost_batches;
            std.mem.sortUnstable(u64, &sorted, {}, std.sort.asc(u64));
            return .{
                .ticks_per_zone = @as(f64, @floatFromInt(sorted[cost_batches / 2])) / zones_per_cost_batch,
                .ticks_per_nanosecond = clock.ticksPerNanosecond(run.calibration_at_init, .{ .ticks = now(), .nanoseconds = clock.monotonicNanoseconds(run.io) }),
                .clock_source = run.clock_source,
            };
        }

        const Ring = struct {
            records: []Record,
            mask: u32,
            /// The calls of each id in the zone table on this ring's thread,
            /// which only it adds to, so a call costs no atomic operation.
            calls: []u64,
            producer: Producer align(std.atomic.cache_line) = .{},
            consumer: Consumer align(std.atomic.cache_line) = .{},

            const Producer = struct {
                head: std.atomic.Value(u32) = .init(0),
                /// The writer's tail as last read, which can only lag.
                cached_tail: u32 = 0,
                /// Records dropped since the ring filled; 0 while it records.
                dropping: u32 = 0,
                dropping_since: u64 = 0,
                high_water: u32 = 0,
                dropped: std.atomic.Value(usize) = .init(0),
                thread_id: u64 = 0,
                claimed: std.atomic.Value(bool) = .init(false),
            };

            const Consumer = struct {
                tail: std.atomic.Value(u32) = .init(0),
                announced: bool = false,
            };

            inline fn push(ring: *Ring, record: Record) void {
                const producer = &ring.producer;
                if (producer.dropping != 0) return ring.pushAfterDropping(record);
                const head = producer.head.raw;
                if (head -% producer.cached_tail > ring.mask) {
                    producer.cached_tail = ring.consumer.tail.load(.acquire);
                    if (head -% producer.cached_tail > ring.mask) {
                        producer.dropping = 1;
                        producer.dropping_since = record.ticks;
                        return;
                    }
                }
                ring.records[head & ring.mask] = record;
                ring.publish(head +% 1);
            }

            noinline fn pushAfterDropping(ring: *Ring, record: Record) void {
                const producer = &ring.producer;
                const head = producer.head.raw;
                producer.cached_tail = ring.consumer.tail.load(.acquire);
                if (head -% producer.cached_tail > (ring.mask + 1) / 2) {
                    producer.dropping +|= 1;
                    return;
                }
                ring.records[head & ring.mask] = gapOf(producer);
                ring.records[(head +% 1) & ring.mask] = record;
                ring.publish(head +% 2);
            }

            fn gapOf(producer: *Producer) Record {
                producer.dropped.store(producer.dropped.raw + producer.dropping, .monotonic);
                defer producer.dropping = 0;
                return .{ .ticks = producer.dropping_since, .zone = 0, .kind = .gap, .value = producer.dropping };
            }

            inline fn publish(ring: *Ring, head: u32) void {
                const producer = &ring.producer;
                if (head -% producer.cached_tail > producer.high_water) {
                    producer.cached_tail = ring.consumer.tail.load(.acquire);
                    producer.high_water = @max(producer.high_water, head -% producer.cached_tail);
                }
                producer.head.store(head, .release);
            }

            fn rewind(ring: *Ring, head: u32) void {
                ring.producer.head.store(head, .release);
                ring.producer.dropping = 0;
                ring.producer.high_water = 0;
            }
        };

        const Run = struct {
            gpa: std.mem.Allocator,
            io: std.Io,
            config: Config,
            clock_source: format.ClockSource,
            calibration_at_init: clock.Pair,
            cost_batches: [cost_batches]u64,
            record_storage: []Record,
            rings: []Ring,
            rings_claimed: std.atomic.Value(u32),
            sites: []*Site,
            sites_assigned: std.atomic.Value(u32),
            call_storage: []u64,
            /// The calls of threads past `max_threads`, which have no ring.
            calls_without_ring: []std.atomic.Value(usize),
            output: *std.Io.Writer,
            output_file: ?std.Io.File,
            file_writer: std.Io.File.Writer,
            output_buffer: []u8,
            output_failed: bool,
            output_mutex: std.Io.Mutex,
            writer_task: ?std.Io.Future(void),
            writer_stop: std.Io.Event,
            records_of_threads_past_max: std.atomic.Value(usize),
            records_of_sites_past_max: std.atomic.Value(usize),
            regions_labelled: std.atomic.Value(u32),
            regions_past_max: std.atomic.Value(usize),
            limit_needed: [limit_count]std.atomic.Value(u32),
            limit_values: [limit_count]std.atomic.Value(usize),
        };

        const ThisThread = struct {
            generation: u32 = 0,
            ring: ?*Ring = null,
            frame_ticks: [core_zone_count]u64 = @splat(0),
        };

        var run: Run = undefined;
        var started: std.atomic.Value(bool) = .init(false);
        /// The running run's generation, 1 to 65535; 0 while not recording.
        var generation_in_use: std.atomic.Value(u32) = .init(0);
        var last_generation: u16 = 0;
        threadlocal var this_thread: ThisThread = .{};
        var calibration_site: Site = .{ .info = .{ .kind = .collector, .name = "profile_calibration" } };

        inline fn now() u64 {
            return clock.read(run.clock_source, run.io);
        }

        inline fn ringOf(generation: u32) ?*Ring {
            if (this_thread.generation != generation) claimRing(generation);
            if (this_thread.ring) |ring| return ring;
            _ = run.records_of_threads_past_max.fetchAdd(1, .monotonic);
            return null;
        }

        inline fn countCall(ring: ?*Ring, id: u16) void {
            if (ring) |counted| {
                counted.calls[id] += 1;
            } else {
                _ = run.calls_without_ring[id].fetchAdd(1, .monotonic);
            }
        }

        fn callsOf(id: u16) u64 {
            var calls: u64 = run.calls_without_ring[id].load(.monotonic);
            for (run.rings) |*ring| calls += ring.calls[id];
            return calls;
        }

        noinline fn claimRing(generation: u32) void {
            this_thread = .{ .generation = generation };
            const index = run.rings_claimed.fetchAdd(1, .monotonic);
            if (index >= run.rings.len) return;
            const ring = &run.rings[index];
            ring.producer.thread_id = machine.threadId();
            ring.producer.claimed.store(true, .release);
            this_thread.ring = ring;
        }

        inline fn siteId(site: *Site, generation: u32) u16 {
            const seen = site.state.load(.acquire);
            if (seen >> 16 == generation) return @truncate(seen);
            return assignSite(site, seen, generation);
        }

        noinline fn assignSite(site: *Site, seen: u32, generation: u32) u16 {
            if (site.state.cmpxchgStrong(seen, generation << 16 | assigning, .acquire, .acquire)) |assigned_meanwhile| {
                return if (assigned_meanwhile >> 16 == generation) @truncate(assigned_meanwhile) else assigning;
            }
            const index = run.sites_assigned.fetchAdd(1, .monotonic);
            var id = refused;
            if (index < run.sites.len) {
                run.sites[index] = site;
                id = @intCast(zone_ids.first_application + index);
            }
            site.state.store(generation << 16 | id, .release);
            return id;
        }

        inline fn beginSite(site: *Site) RecordedZone {
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return .{ .id = off };
            const ring = ringOf(generation);
            const id = siteId(site, generation);
            if (id >= first_sentinel) {
                if (ring != null) _ = run.records_of_sites_past_max.fetchAdd(1, .monotonic);
                return .{ .id = refused };
            }
            countCall(ring, id);
            if (ring) |recording| recording.push(.{ .ticks = now(), .zone = id, .kind = .begin });
            return .{ .id = id };
        }

        inline fn endZone(id: u16) void {
            if (id == off) return;
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return;
            const ring = ringOf(generation) orelse return;
            if (id >= first_sentinel) {
                _ = run.records_of_sites_past_max.fetchAdd(1, .monotonic);
                return;
            }
            ring.push(.{ .ticks = now(), .zone = id, .kind = .end });
        }

        fn recordSite(site: *Site, kind: format.Kind) void {
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return;
            const ring = ringOf(generation);
            const id = siteId(site, generation);
            if (id >= first_sentinel) {
                if (ring != null) _ = run.records_of_sites_past_max.fetchAdd(1, .monotonic);
                return;
            }
            countCall(ring, id);
            if (ring) |recording| recording.push(.{ .ticks = now(), .zone = id, .kind = kind });
        }

        fn recordRegion(site: *Site, bytes: []const u8) void {
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return;
            if (run.regions_labelled.fetchAdd(1, .monotonic) >= run.config.max_regions) {
                _ = run.regions_past_max.fetchAdd(1, .monotonic);
                return;
            }
            const ring = ringOf(generation);
            const id = siteId(site, generation);
            if (id >= first_sentinel) {
                if (ring != null) _ = run.records_of_sites_past_max.fetchAdd(1, .monotonic);
                return;
            }
            countCall(ring, id);
            const recording = ring orelse return;
            const start_address: u64 = @intFromPtr(bytes.ptr);
            recording.push(.{ .ticks = start_address, .zone = id, .kind = .region, .detail = format.region_start });
            recording.push(.{ .ticks = start_address + bytes.len, .zone = id, .kind = .region, .detail = format.region_end });
        }

        /// Records a zone of the core's or the collector's, and returns
        /// the ticks it read; 0 when it recorded nothing.
        inline fn recordFixed(id: u16, kind: format.Kind) u64 {
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return 0;
            const ring = ringOf(generation);
            if (kind == .begin) countCall(ring, id);
            const recording = ring orelse return 0;
            const ticks = now();
            recording.push(.{ .ticks = ticks, .zone = id, .kind = kind });
            return ticks;
        }

        fn start(gpa: std.mem.Allocator, io: std.Io, output: Output, config: Config) InitError!void {
            run = .{
                .gpa = gpa,
                .io = io,
                .config = config,
                .clock_source = clock.detect(),
                .calibration_at_init = undefined,
                .cost_batches = @splat(0),
                .record_storage = &.{},
                .rings = &.{},
                .rings_claimed = .init(0),
                .sites = &.{},
                .sites_assigned = .init(0),
                .call_storage = &.{},
                .calls_without_ring = &.{},
                .output = undefined,
                .output_file = null,
                .file_writer = undefined,
                .output_buffer = &.{},
                .output_failed = false,
                .output_mutex = .init,
                .writer_task = null,
                .writer_stop = .unset,
                .records_of_threads_past_max = .init(0),
                .records_of_sites_past_max = .init(0),
                .regions_labelled = .init(0),
                .regions_past_max = .init(0),
                .limit_needed = @splat(.init(0)),
                .limit_values = @splat(.init(0)),
            };
            run.record_storage = try gpa.alloc(Record, @as(usize, config.max_threads) * config.records_per_ring);
            errdefer gpa.free(run.record_storage);
            const ids_in_table = zone_ids.first_application + config.max_zones;
            run.call_storage = try gpa.alloc(u64, @as(usize, config.max_threads) * ids_in_table);
            errdefer gpa.free(run.call_storage);
            @memset(run.call_storage, 0);
            run.calls_without_ring = try gpa.alloc(std.atomic.Value(usize), ids_in_table);
            errdefer gpa.free(run.calls_without_ring);
            @memset(run.calls_without_ring, .init(0));
            run.rings = try gpa.alloc(Ring, config.max_threads);
            errdefer gpa.free(run.rings);
            for (run.rings, 0..) |*ring, index| {
                ring.* = .{
                    .records = run.record_storage[index * config.records_per_ring ..][0..config.records_per_ring],
                    .mask = config.records_per_ring - 1,
                    .calls = run.call_storage[index * ids_in_table ..][0..ids_in_table],
                };
            }
            run.sites = try gpa.alloc(*Site, config.max_zones);
            errdefer gpa.free(run.sites);
            switch (output) {
                .writer => |writer| run.output = writer,
                .path => |path| {
                    if (builtin.os.tag == .freestanding) return error.OutputUnavailable;
                    run.output_buffer = try gpa.alloc(u8, 64 * 1024);
                    errdefer gpa.free(run.output_buffer);
                    const file = std.Io.Dir.cwd().createFile(io, path, .{}) catch return error.OutputUnavailable;
                    run.output_file = file;
                    run.file_writer = file.writer(io, run.output_buffer);
                    run.output = &run.file_writer.interface;
                },
            }
            errdefer closeOutput();

            run.calibration_at_init = clock.calibrate(run.clock_source, io);
            last_generation +%= 1;
            if (last_generation == 0) last_generation = 1;
            const generation: u32 = last_generation;
            generation_in_use.store(generation, .release);
            errdefer generation_in_use.store(0, .release);
            measureCost(generation);
            const read_machine = machine.read(io);

            run.output_mutex.lockUncancelable(io);
            run.writer_task = io.concurrent(writeEveryInterval, .{}) catch null;
            const opened = writeOpening(&read_machine);
            run.output_mutex.unlock(io);
            opened catch {
                stopWriter();
                return error.OutputUnavailable;
            };
        }

        fn measureCost(generation: u32) void {
            const ring = ringOf(generation) orelse return;
            const id = zone_ids.collector(.profile_calibration);
            calibration_site.state.store(generation << 16 | id, .release);
            const head = ring.producer.head.raw;
            const began = now();
            for (&run.cost_batches) |*batch| {
                const batch_began = now();
                for (0..zones_per_cost_batch) |_| beginSite(&calibration_site).end();
                batch.* = now() -% batch_began;
                ring.rewind(head);
            }
            ring.calls[id] = 1;
            ring.push(.{ .ticks = began, .zone = id, .kind = .begin });
            ring.push(.{ .ticks = now(), .zone = id, .kind = .end });
        }

        fn stop() void {
            generation_in_use.store(0, .release);
            stopWriter();
            copyRings();
            writeGapsOfDroppingRings();
            writeClosing() catch {
                run.output_failed = true;
            };
            flushOutput();
            closeOutput();
            const gpa = run.gpa;
            gpa.free(run.sites);
            gpa.free(run.rings);
            gpa.free(run.calls_without_ring);
            gpa.free(run.call_storage);
            gpa.free(run.record_storage);
        }

        fn stopWriter() void {
            var task = run.writer_task orelse return;
            run.writer_stop.set(run.io);
            task.await(run.io);
            run.writer_task = null;
        }

        fn closeOutput() void {
            if (run.output_file) |file| file.close(run.io);
            run.output_file = null;
            run.gpa.free(run.output_buffer);
            run.output_buffer = &.{};
        }

        fn writeEveryInterval() void {
            const interval: std.Io.Timeout = .{ .duration = .{ .raw = .fromNanoseconds(run.config.writer_interval_ns), .clock = .awake } };
            while (true) {
                run.writer_stop.waitTimeout(run.io, interval) catch |err| switch (err) {
                    error.Timeout => {
                        copyAsZone(.profile_writer);
                        continue;
                    },
                    error.Canceled => return,
                };
                return;
            }
        }

        fn copyAsZone(comptime as: CollectorZone) void {
            const id = zone_ids.collector(as);
            _ = recordFixed(id, .begin);
            run.output_mutex.lockUncancelable(run.io);
            copyRings();
            flushOutput();
            run.output_mutex.unlock(run.io);
            _ = recordFixed(id, .end);
        }

        fn flushOutput() void {
            if (run.output_failed) return;
            run.output.flush() catch {
                run.output_failed = true;
            };
        }

        fn copyRings() void {
            const claimed = @min(run.rings_claimed.load(.acquire), run.rings.len);
            for (run.rings[0..claimed], 0..) |*ring, index| {
                if (!ring.producer.claimed.load(.acquire)) continue;
                if (!ring.consumer.announced) {
                    ring.consumer.announced = true;
                    attempt(writeThread(index, ring.producer.thread_id));
                }
                var tail = ring.consumer.tail.raw;
                const head = ring.producer.head.load(.acquire);
                while (head != tail) {
                    const count = @min(head -% tail, run.config.chunk_records);
                    const first_index = tail & ring.mask;
                    const first_count = @min(count, ring.mask + 1 - first_index);
                    attempt(writeChunk(index, ring.records[first_index..][0..first_count], ring.records[0 .. count - first_count]));
                    tail +%= count;
                    ring.consumer.tail.store(tail, .release);
                }
            }
        }

        fn writeGapsOfDroppingRings() void {
            const claimed = @min(run.rings_claimed.load(.acquire), run.rings.len);
            for (run.rings[0..claimed], 0..) |*ring, index| {
                if (ring.producer.dropping == 0) continue;
                const gap = Ring.gapOf(&ring.producer);
                attempt(writeChunk(index, &.{gap}, &.{}));
            }
        }

        fn attempt(written: std.Io.Writer.Error!void) void {
            written catch {
                run.output_failed = true;
            };
        }

        const Writer = std.Io.Writer;
        const WriteError = Writer.Error;

        fn writeThread(ring_index: usize, os_id: u64) WriteError!void {
            if (run.output_failed) return;
            const out = run.output;
            try format.writeSectionHeader(out, .thread, 10);
            try out.writeInt(u16, @intCast(ring_index), .little);
            try out.writeInt(u64, os_id, .little);
            try format.writePadding(out, 10);
        }

        fn writeChunk(ring_index: usize, first: []const Record, second: []const Record) WriteError!void {
            if (run.output_failed) return;
            const out = run.output;
            const count = first.len + second.len;
            const length: u64 = 8 + count * @sizeOf(Record);
            try format.writeSectionHeader(out, .chunk, length);
            try out.writeInt(u16, @intCast(ring_index), .little);
            try out.writeInt(u16, 0, .little);
            try out.writeInt(u32, @intCast(count), .little);
            try format.writeRecords(out, first);
            try format.writeRecords(out, second);
        }

        const target_triple = @tagName(builtin.cpu.arch) ++ "-" ++ @tagName(builtin.os.tag) ++ "-" ++ @tagName(builtin.abi);

        fn capacityValues(config: Config) [9]u32 {
            return .{ config.max_threads, config.records_per_ring, config.max_zones, config.max_wrapped_ios, config.wait_frames, config.max_modules, config.max_regions, config.sampling.bytes_per_thread, config.sampling.stack_depth };
        }

        fn writeOpening(read_machine: *const machine.Machine) WriteError!void {
            const out = run.output;
            const io = run.io;
            try out.writeStruct(format.Header{}, .little);

            var os_buffer: [128]u8 = undefined;
            const operating_system = machine.writeOperatingSystem(&os_buffer);
            var path_buffer: [1024]u8 = undefined;
            const executable_path: []const u8 = if (builtin.os.tag == .freestanding) "" else path_buffer[0 .. std.process.executablePath(io, &path_buffer) catch 0];
            const strings = [_][]const u8{ run.config.name, run.config.commit, target_triple, operating_system, executable_path };
            var run_length: u64 = 8 + 4 + 8 + 1 + 1 + 9 * 4;
            for (strings) |text| run_length += format.stringLength(text);
            try format.writeSectionHeader(out, .run, run_length);
            try out.writeInt(i64, clock.wallClockNanoseconds(io), .little);
            try out.writeInt(u32, machine.processId(), .little);
            try out.writeInt(u64, 0, .little);
            try out.writeByte(@intFromEnum(format.BuildMode.of(builtin.mode)));
            try out.writeByte(@intFromEnum(run.clock_source));
            for (capacityValues(run.config)) |value| try out.writeInt(u32, value, .little);
            for (strings) |text| try format.writeString(out, text);
            try format.writePadding(out, run_length);

            const machine_length = read_machine.payloadLength();
            try format.writeSectionHeader(out, .machine, machine_length);
            try read_machine.write(out);
            try format.writePadding(out, machine_length);

            try writeCapabilities(read_machine);

            try writeCalibration(.calibration_at_init, run.calibration_at_init);

            const cost_length: u64 = 2 + 2 + cost_batches * 8 + 2 + 2;
            try format.writeSectionHeader(out, .cost, cost_length);
            try out.writeInt(u16, cost_batches, .little);
            try out.writeInt(u16, zones_per_cost_batch, .little);
            for (run.cost_batches) |ticks| try out.writeInt(u64, ticks, .little);
            try out.writeInt(u16, 0, .little);
            try out.writeInt(u16, 0, .little);
            try format.writePadding(out, cost_length);

            try format.writeSectionHeader(out, .modules, 0);
            try out.flush();
        }

        const Lacking = struct { capability: format.Capability, reason: []const u8 };

        fn writeCapabilities(read_machine: *const machine.Machine) WriteError!void {
            var had: std.EnumSet(format.Capability) = .initEmpty();
            if (run.clock_source != .monotonic) had.insert(.timestamp_counter);
            if (run.writer_task != null) had.insert(.writer);
            if (read_machine.state_known) had.insert(.machine_state);
            const reasons = [_]Lacking{
                .{ .capability = .timestamp_counter, .reason = if (builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64) "the timestamp counter: cpuid does not report it invariant" else "the timestamp counter: the monotonic clock is read on this processor" },
                .{ .capability = .writer, .reason = "the writer: the Io runs no work concurrently" },
                .{ .capability = .counters, .reason = "counters: zui_profile reads none yet" },
                .{ .capability = .sampling, .reason = "sampling: zui_profile samples nothing yet" },
                .{ .capability = .call_stacks, .reason = "call stacks: zui_profile samples nothing yet" },
                .{ .capability = .scheduler_switches, .reason = "the scheduler's switches: zui_profile records none yet" },
                .{ .capability = .precise_loads, .reason = "precise loads: zui_profile samples nothing yet" },
                .{ .capability = .machine_state, .reason = if (builtin.os.tag == .linux) "the machine's state: /sys could not be read" else "the machine's state: read only on Linux" },
                .{ .capability = .io_wrapped, .reason = "an Io wrapped: Io(inner) records nothing yet" },
                .{ .capability = .debug_information, .reason = "the executable's debug information: not looked for yet" },
            };
            var length: u64 = 4 + 1;
            for (reasons) |lacking| {
                if (!had.contains(lacking.capability)) length += 1 + format.stringLength(lacking.reason);
            }
            const out = run.output;
            try format.writeSectionHeader(out, .capabilities, length);
            var bits: u32 = 0;
            var had_iterator = had.iterator();
            while (had_iterator.next()) |capability| bits |= @as(u32, 1) << @intFromEnum(capability);
            try out.writeInt(u32, bits, .little);
            try out.writeByte(@intFromEnum(format.CounterReading.none));
            for (reasons) |lacking| {
                if (had.contains(lacking.capability)) continue;
                try out.writeByte(@intFromEnum(lacking.capability));
                try format.writeString(out, lacking.reason);
            }
            try format.writePadding(out, length);
        }

        fn writeCalibration(tag: format.Tag, pair: clock.Pair) WriteError!void {
            const out = run.output;
            try format.writeSectionHeader(out, tag, 16);
            try out.writeInt(u64, pair.ticks, .little);
            try out.writeInt(u64, pair.nanoseconds, .little);
        }

        fn writeClosing() WriteError!void {
            if (run.output_failed) return;
            const out = run.output;
            try format.writeSectionHeader(out, .modules, 0);
            try writeZoneTable();
            try writeCalibration(.calibration_at_deinit, clock.calibrate(run.clock_source, run.io));
            try writeLimits();
            try format.writeSectionHeader(out, .end, 0);
        }

        const ZoneTableEntry = struct {
            info: SiteInfo,
            id: u16,
            value: u64 = 0,

            fn length(entry: ZoneTableEntry) u64 {
                return 2 + 1 + 1 + 4 + 4 + 8 + 8 + format.stringLength(entry.info.name) + format.stringLength(entry.info.file) + format.stringLength(entry.info.module);
            }

            fn write(entry: ZoneTableEntry, out: *Writer) WriteError!void {
                try out.writeInt(u16, entry.id, .little);
                try out.writeByte(@intFromEnum(entry.info.kind));
                try out.writeByte(0);
                try out.writeInt(u32, entry.info.line, .little);
                try out.writeInt(u32, entry.info.column, .little);
                try out.writeInt(u64, callsOf(entry.id), .little);
                try out.writeInt(u64, entry.value, .little);
                try format.writeString(out, entry.info.name);
                try format.writeString(out, entry.info.file);
                try format.writeString(out, entry.info.module);
            }
        };

        /// Calls `visit` with each entry of the zone table, in id order.
        fn eachZoneTableEntry(context: anytype, comptime visit: fn (@TypeOf(context), ZoneTableEntry) WriteError!void) WriteError!void {
            for (std.enums.values(zui.TraceZone)) |traced| {
                try visit(context, .{ .id = zone_ids.core(traced), .info = .{ .kind = .core, .name = @tagName(traced), .module = "zui" } });
            }
            for (std.enums.values(CollectorZone)) |own| {
                try visit(context, .{ .id = zone_ids.collector(own), .info = .{ .kind = .collector, .name = @tagName(own), .module = "zui_profile" } });
            }
            for (zone_ids.io_names, 0..) |name, index| {
                try visit(context, .{ .id = @intCast(zone_ids.first_io + index), .info = .{ .kind = .io, .name = name, .module = "std.Io" } });
            }
            for (std.enums.values(zui.Limit), 0..) |limit, index| {
                try visit(context, .{ .id = zone_ids.limit(limit), .info = .{ .kind = .limit, .name = @tagName(limit), .module = "zui" }, .value = run.limit_values[index].load(.monotonic) });
            }
            const assigned = @min(run.sites_assigned.load(.acquire), run.sites.len);
            for (run.sites[0..assigned], 0..) |site, index| {
                try visit(context, .{ .id = @intCast(zone_ids.first_application + index), .info = site.info });
            }
        }

        fn writeZoneTable() WriteError!void {
            const Measure = struct {
                length: u64 = 2,
                count: u16 = 0,

                fn add(measure: *@This(), entry: ZoneTableEntry) WriteError!void {
                    measure.length += entry.length();
                    measure.count += 1;
                }
            };
            var measure: Measure = .{};
            try eachZoneTableEntry(&measure, Measure.add);
            const out = run.output;
            try format.writeSectionHeader(out, .zone_table, measure.length);
            try out.writeInt(u16, measure.count, .little);
            try eachZoneTableEntry(out, writeZoneTableEntry);
            try format.writePadding(out, measure.length);
        }

        fn writeZoneTableEntry(out: *Writer, entry: ZoneTableEntry) WriteError!void {
            try entry.write(out);
        }

        const LimitRow = struct { row: format.CapacityRow, ring: u16 = format.whole_run, high_water: u64 = 0, dropped: u64 = 0 };

        fn writeLimits() WriteError!void {
            const claimed = @min(run.rings_claimed.load(.acquire), run.rings.len);
            const whole_run_rows = [_]LimitRow{
                .{ .row = .max_threads, .high_water = run.rings_claimed.load(.monotonic), .dropped = run.records_of_threads_past_max.load(.monotonic) },
                .{ .row = .max_zones, .high_water = run.sites_assigned.load(.monotonic), .dropped = run.records_of_sites_past_max.load(.monotonic) },
                .{ .row = .max_wrapped_ios },
                .{ .row = .wait_frames },
                .{ .row = .max_modules },
                .{ .row = .max_regions, .high_water = run.regions_labelled.load(.monotonic), .dropped = run.regions_past_max.load(.monotonic) },
                .{ .row = .sampling_bytes_per_thread },
                .{ .row = .sampling_stack_depth },
            };
            const row_bytes = 2 + 2 + 3 * 8;
            const length: u64 = (whole_run_rows.len + claimed) * row_bytes;
            const out = run.output;
            const values = capacityValues(run.config);
            try format.writeSectionHeader(out, .limits, length);
            for (whole_run_rows) |row| try writeLimitRow(out, row, values[@intFromEnum(row.row)]);
            for (run.rings[0..claimed], 0..) |*ring, index| {
                try writeLimitRow(out, .{ .row = .records_per_ring, .ring = @intCast(index), .high_water = ring.producer.high_water, .dropped = ring.producer.dropped.load(.monotonic) }, run.config.records_per_ring);
            }
            try format.writePadding(out, length);
        }

        fn writeLimitRow(out: *Writer, row: LimitRow, value: u64) WriteError!void {
            try out.writeInt(u16, @intFromEnum(row.row), .little);
            try out.writeInt(u16, row.ring, .little);
            try out.writeInt(u64, value, .little);
            try out.writeInt(u64, row.high_water, .little);
            try out.writeInt(u64, row.dropped, .little);
        }
    };
}

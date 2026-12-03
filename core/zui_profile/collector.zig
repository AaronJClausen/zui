const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const format = @import("trace_format.zig");
const clock = @import("clock.zig");
const machine = @import("machine.zig");
const configuration = @import("config.zig");
const checks = @import("checks.zig");
const wrapped_io = @import("wrapped_io.zig");
const perf_events = @import("perf_events.zig");
const modules = @import("modules.zig");
const build_options = @import("zui_profile_options");

const Config = configuration.Config;
const Output = configuration.Output;
const InitError = configuration.InitError;
const Record = format.Record;

/// The collector's own zones, after the core's in the zone table.
pub const CollectorZone = enum { profile_calibration, profile_writer, profile_flush };

/// Where each kind of zone starts in the zone table: the core's, the
/// collector's, each field of `std.Io.VTable`, `task` and
/// `wait_for_events`, each `zui.Limit`, then the application's in the
/// order of their first call.
pub const zone_ids = struct {
    const operations_of_no_vtable_field = [_][:0]const u8{ "task", "wait_for_events" };
    pub const io_names = std.meta.fieldNames(std.Io.VTable).* ++ operations_of_no_vtable_field;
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

    /// The id of the `std.Io.VTable` field `field`, of `task` or of
    /// `wait_for_events`.
    pub fn io(comptime field: []const u8) u16 {
        const index = comptime for (io_names, 0..) |name, index| {
            if (std.mem.eql(u8, name, field)) break index;
        } else @compileError("zui_profile: no operation of the zone table is named " ++ field);
        return @intCast(first_io + index);
    }
};

/// The most `Io`s `Io(inner)` wraps in a process, over every run.
const most_wrapped_ios = std.math.maxInt(u8);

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

        /// The host's wait begun by `waitForEvents`; `end` ends it.
        /// Zero-sized when not enabled.
        pub const EventWait = if (enabled) RecordedEventWait else EmptyEventWait;

        const RecordedEventWait = struct {
            pub inline fn end(_: RecordedEventWait) void {
                IoRecorder.endOperation(zone_ids.io("wait_for_events"), .done, 0);
            }
        };

        const EmptyEventWait = struct {
            pub inline fn end(_: EmptyEventWait) void {}
        };

        /// Begins the host's wait for events, a system call of its own that
        /// no `Io` sees, recorded as the operation `wait_for_events`, so the
        /// analyzer leaves it out of the frame's work.
        ///
        /// ```zig
        /// const waiting = zui_profile.waitForEvents();
        /// host.zuiWait(next);
        /// waiting.end();
        /// ```
        pub inline fn waitForEvents() EventWait {
            if (!enabled) return .{};
            IoRecorder.beginOperation(zone_ids.io("wait_for_events"));
            return .{};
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

        /// An `Io` that records each of `inner`'s operations, its tasks and
        /// its awaits, for the application to pass where it passed `inner`.
        /// `inner` itself when not enabled, while no run is going, or past
        /// `max_wrapped_ios`; wrapping the same `inner` again gives the
        /// same `Io`.
        pub fn Io(inner: anytype) std.Io {
            comptime checks.io(@TypeOf(inner));
            if (!enabled) return inner;
            return wrap(inner);
        }

        const Wrapper = wrapped_io.Wrapper(IoRecorder);

        const WrappedSlot = struct {
            slot: wrapped_io.Slot,
            /// The generation of the last run it was counted in.
            counted_in: u32 = 0,
        };

        var wrapped_slots: [most_wrapped_ios]WrappedSlot = undefined;
        var wrapped_slots_used: usize = 0;
        var wrapping: std.atomic.Value(bool) = .init(false);

        fn wrap(inner: std.Io) std.Io {
            if (Wrapper.isWrapped(inner)) return inner;
            const generation = generation_in_use.load(.acquire);
            if (generation == 0) return inner;
            while (wrapping.cmpxchgWeak(false, true, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
            defer wrapping.store(false, .release);
            const wrapped = slotFor(inner) orelse {
                run.wraps_past_max += 1;
                return inner;
            };
            if (wrapped.counted_in != generation) {
                if (run.ios_wrapped >= run.config.max_wrapped_ios) {
                    run.wraps_past_max += 1;
                    return inner;
                }
                run.ios_wrapped += 1;
                wrapped.counted_in = generation;
            }
            return .{ .userdata = &wrapped.slot, .vtable = &Wrapper.vtable };
        }

        fn slotFor(inner: std.Io) ?*WrappedSlot {
            for (wrapped_slots[0..wrapped_slots_used]) |*wrapped| {
                if (wrapped.slot.inner.userdata == inner.userdata and wrapped.slot.inner.vtable == inner.vtable) return wrapped;
            }
            if (wrapped_slots_used == wrapped_slots.len) return null;
            const wrapped = &wrapped_slots[wrapped_slots_used];
            wrapped.* = .{ .slot = .{ .inner = inner } };
            wrapped_slots_used += 1;
            return wrapped;
        }

        /// The task the calling thread runs, 0 for none.
        threadlocal var current_task: u32 = 0;

        /// Windows on x86-64 keeps a frame pointer at an offset into its
        /// frame rather than at the saved one, so its frames do not chain;
        /// Windows unwinds them for the collector instead.
        const unwinds_through_ntdll = builtin.os.tag == .windows and switch (builtin.cpu.arch) {
            .x86_64, .aarch64 => true,
            else => false,
        };
        const chains_frame_pointers = !builtin.omit_frame_pointer and switch (builtin.cpu.arch) {
            .x86, .x86_64, .aarch64 => true,
            else => false,
        };
        /// Whether a wait's call stack is recorded. Where it is not, a
        /// wait records no addresses, and none is counted as cut short.
        pub const can_walk_frames = unwinds_through_ntdll or chains_frame_pointers;
        const most_wait_frames = 32;
        /// The frames of the collector between the capture of a stack and
        /// the wrapped function that began the wait.
        const most_recorder_frames = 8;
        /// A frame further than this from the one inside it is taken for
        /// the end of the stack.
        const most_frame_bytes = 1 << 20;

        const PendingTask = struct {
            future: std.atomic.Value(usize) = .init(no_future),
            task: std.atomic.Value(u32) = .init(0),
        };
        const no_future: usize = 0;
        const taken_future: usize = 1;

        /// What `Io(inner)` records, into the calling thread's ring.
        const IoRecorder = struct {
            pub fn operationId(comptime field: []const u8) u16 {
                return zone_ids.io(field);
            }

            inline fn record(id: u16, kind: format.Kind, detail: u8, value: u32, counted: bool) ?*Ring {
                const generation = generation_in_use.load(.acquire);
                if (generation == 0) return null;
                const ring = ringOf(generation);
                if (counted) countCall(ring, id);
                const recording = ring orelse return null;
                recording.push(.{ .ticks = now(), .zone = id, .kind = kind, .detail = detail, .value = value });
                return recording;
            }

            pub fn beginOperation(id: u16) void {
                _ = record(id, .io_begin, 0, current_task, true);
            }

            pub fn endOperation(id: u16, outcome: format.IoOutcome, bytes: u64) void {
                _ = record(id, .io_end, @intFromEnum(outcome), std.math.lossyCast(u32, bytes), false);
            }

            pub fn spawn(id: u16) u32 {
                if (generation_in_use.load(.acquire) == 0) return 0;
                var task = run.next_task.fetchAdd(1, .monotonic);
                if (task == 0) task = run.next_task.fetchAdd(1, .monotonic);
                _ = record(id, .spawn, 0, task, true);
                return task;
            }

            pub fn beginTask(task: u32) u32 {
                const previous = current_task;
                current_task = task;
                _ = record(zone_ids.io("task"), .task_begin, 0, task, true);
                return previous;
            }

            pub fn endTask(task: u32, previous: u32) void {
                _ = record(zone_ids.io("task"), .task_end, 0, task, false);
                current_task = previous;
                if (previous == 0) giveBackRingTakenInTask();
            }

            pub fn taskUnfollowed() void {
                if (generation_in_use.load(.acquire) == 0) return;
                _ = run.tasks_unfollowed.fetchAdd(1, .monotonic);
            }

            fn firstSlot(future: usize) usize {
                const mixed = @as(u64, future) *% 0x9E37_79B9_7F4A_7C15;
                return @intCast((mixed >> 32) & run.pending_mask);
            }

            pub fn rememberPending(future: usize, task: u32) void {
                if (generation_in_use.load(.acquire) == 0) return;
                const pending = run.pending_count.fetchAdd(1, .monotonic);
                if (pending >= run.config.max_pending_tasks) {
                    _ = run.pending_count.fetchSub(1, .monotonic);
                    return;
                }
                _ = run.pending_high_water.fetchMax(pending + 1, .monotonic);
                const first = firstSlot(future);
                for (0..run.pending.len) |probe| {
                    const slot = &run.pending[(first + probe) & run.pending_mask];
                    const seen = slot.future.load(.monotonic);
                    if (seen != no_future and seen != taken_future) continue;
                    if (slot.future.cmpxchgStrong(seen, future, .acquire, .monotonic) != null) continue;
                    slot.task.store(task, .release);
                    return;
                }
                _ = run.pending_count.fetchSub(1, .monotonic);
            }

            pub fn takePending(future: usize) u32 {
                if (generation_in_use.load(.acquire) == 0) return 0;
                const first = firstSlot(future);
                for (0..run.pending.len) |probe| {
                    const slot = &run.pending[(first + probe) & run.pending_mask];
                    const seen = slot.future.load(.acquire);
                    if (seen == no_future) break;
                    if (seen != future) continue;
                    const task = slot.task.load(.acquire);
                    slot.future.store(taken_future, .release);
                    _ = run.pending_count.fetchSub(1, .monotonic);
                    return task;
                }
                _ = run.awaits_without_task.fetchAdd(1, .monotonic);
                return 0;
            }

            pub fn beginAwait(id: u16, task: u32, frame_address: usize, return_address: usize) void {
                const ring = record(id, .await_begin, 0, task, true) orelse return;
                recordCallStack(ring, id, frame_address, return_address);
            }

            pub fn endAwait(id: u16, task: u32) void {
                _ = record(id, .await_end, 0, task, false);
            }

            fn recordCallStack(ring: *Ring, id: u16, frame_address: usize, return_address: usize) void {
                const wanted = run.config.wait_frames;
                if (wanted == 0 or !can_walk_frames) return;
                const kept = if (unwinds_through_ntdll)
                    recordUnwoundStack(ring, id, wanted, return_address)
                else
                    recordChainedFrames(ring, id, wanted, frame_address);
                _ = run.deepest_wait.fetchMax(kept, .monotonic);
            }

            fn recordChainedFrames(ring: *Ring, id: u16, wanted: u8, frame_address: usize) u8 {
                var frame = frame_address;
                var kept: u8 = 0;
                while (frame != 0 and std.mem.isAligned(frame, @alignOf(usize))) {
                    const words: *const [2]usize = @ptrFromInt(frame);
                    const return_address = words[1];
                    if (return_address <= 1) break;
                    if (kept == wanted) {
                        _ = run.waits_cut_short.fetchAdd(1, .monotonic);
                        break;
                    }
                    ring.push(.{ .ticks = return_address, .zone = id, .kind = .address, .detail = kept });
                    kept += 1;
                    const outer = words[0];
                    if (outer <= frame or outer - frame > most_frame_bytes) break;
                    frame = outer;
                }
                return kept;
            }

            fn recordUnwoundStack(ring: *Ring, id: u16, wanted: u8, return_address: usize) u8 {
                var captured: [most_recorder_frames + most_wait_frames + 1]usize = undefined;
                const to_capture: u32 = most_recorder_frames + @as(u32, wanted) + 1;
                const count = std.os.windows.ntdll.RtlCaptureStackBackTrace(0, to_capture, @ptrCast(&captured), null);
                const waiter_index = std.mem.indexOfScalar(usize, captured[0..count], return_address) orelse return 0;
                const outward = captured[waiter_index..count];
                const kept: u8 = @intCast(@min(outward.len, wanted));
                for (outward[0..kept], 0..) |address, position| {
                    ring.push(.{ .ticks = address, .zone = id, .kind = .address, .detail = @intCast(position) });
                }
                if (outward.len > wanted) _ = run.waits_cut_short.fetchAdd(1, .monotonic);
                return kept;
            }
        };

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
        /// have stopped. A trace written to a file is then opened with
        /// `zui-profile view`, which writes its reports and starts the
        /// viewer, without waiting for it; without `zui-profile` on the
        /// `PATH`, the command is printed instead.
        pub fn deinit() void {
            if (!enabled) return;
            if (!started.load(.acquire)) return;
            stop();
            started.store(false, .release);
            if (run.output_path) |path| {
                if (!run.output_failed) startViewer(run.io, path);
            }
        }

        fn startViewer(io: std.Io, trace_path: []const u8) void {
            if (comptime !builtin.is_test and builtin.os.tag != .freestanding and std.process.can_spawn) {
                const argv = [_][]const u8{ "zui-profile", "view", trace_path };
                _ = std.process.spawn(io, .{ .argv = &argv }) catch {
                    std.debug.print("zui-profile is not on the PATH; to see the run, build it with zig build in profile/ and run: zui-profile view {s}\n", .{trace_path});
                };
            }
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
            /// With the counters read at both boundaries; 0 when the run
            /// reads none.
            ticks_per_zone_with_counters: f64 = 0,
            ticks_per_nanosecond: f64 = 1,
            clock_source: format.ClockSource = .monotonic,

            pub fn nanosecondsPerZone(cost: OwnCost) f64 {
                return cost.ticks_per_zone / cost.ticks_per_nanosecond;
            }

            pub fn nanosecondsPerZoneWithCounters(cost: OwnCost) f64 {
                return cost.ticks_per_zone_with_counters / cost.ticks_per_nanosecond;
            }
        };

        fn medianPerZone(batches: [cost_batches]u64) f64 {
            var sorted = batches;
            std.mem.sortUnstable(u64, &sorted, {}, std.sort.asc(u64));
            return @as(f64, @floatFromInt(sorted[cost_batches / 2])) / zones_per_cost_batch;
        }

        /// The running run's `OwnCost`, by the calibration so far; zero
        /// while no run is.
        pub fn ownCost() OwnCost {
            if (!enabled or !started.load(.acquire)) return .{};
            return .{
                .ticks_per_zone = medianPerZone(run.cost_batches),
                .ticks_per_zone_with_counters = if (run.cost_batches_with_counters) |with_counters| medianPerZone(with_counters) else 0,
                .ticks_per_nanosecond = clock.ticksPerNanosecond(run.calibration_at_init, .{ .ticks = now(), .nanoseconds = clock.monotonicNanoseconds(run.io) }),
                .clock_source = run.clock_source,
            };
        }

        const Ring = struct {
            records: []Record,
            mask: u32,
            /// Who records into it, in `Lease`'s bits.
            lease: std.atomic.Value(u32) = .init(Lease.unclaimed),
            /// Whether each zone's boundaries read the thread's counters.
            counting: bool = false,
            /// The calls of each id in the zone table on this ring's thread,
            /// which only it adds to, so a call costs no atomic operation.
            calls: []u64,
            producer: Producer align(std.atomic.cache_line) = .{},
            consumer: Consumer align(std.atomic.cache_line) = .{},
            /// The scheduler's switches of the ring's thread, which it opens
            /// as it claims the ring and the writer reads.
            switches: ?perf_events.Stream = null,
            samples_switch_out: bool = false,
            /// The thread's counters, and its cycles and loads sampled,
            /// which it opens as it claims the ring.
            events: perf_events.ThreadEvents = .{},
            /// The writer's own thread, whose loads are the collector's.
            writes_the_trace: bool = false,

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
                /// Each recorded counter's high half as last written.
                counter_highs: [perf_events.max_counters]u64 = @splat(unknown_high),
            };

            /// A high half no counter has, so the next is written.
            const unknown_high = std.math.maxInt(u64);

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
                producer.counter_highs = @splat(unknown_high);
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
                ring.producer.counter_highs = @splat(unknown_high);
            }

            /// Pushes a zone's begin or end, with the thread's counters
            /// after it when it reads them.
            inline fn pushBoundary(ring: *Ring, record: Record) void {
                if (ring.counting) return ring.pushBoundaryWithCounters(record);
                ring.push(record);
            }

            /// The counters are read after a begin is pushed and before an
            /// end is, so neither push is counted in the zone; their records
            /// follow the boundary's either way.
            noinline fn pushBoundaryWithCounters(ring: *Ring, record: Record) void {
                var values: perf_events.Counters.Values = undefined;
                const counters = &ring.events.counters;
                const read = if (record.kind == .begin) begun: {
                    ring.push(record);
                    break :begun counters.read(&values);
                } else ending: {
                    const read_before = counters.read(&values);
                    ring.push(record);
                    break :ending read_before;
                };
                if (!read) return;
                const highs = &ring.producer.counter_highs;
                for (counters.recordedCounters(), values[0..counters.recorded_count], highs[0..counters.recorded_count]) |counter, value, *last_high| {
                    const high = value >> 32;
                    if (last_high.* != high) {
                        last_high.* = high;
                        ring.push(.{ .ticks = record.ticks, .zone = record.zone, .kind = .counter_high, .detail = @intFromEnum(counter), .value = @truncate(high) });
                    }
                    ring.push(.{ .ticks = record.ticks, .zone = record.zone, .kind = .counter, .detail = @intFromEnum(counter), .value = @truncate(value) });
                }
            }
        };

        /// A ring's state in its low two bits, and above them how many times
        /// another thread has taken it over, so a thread taking back the ring
        /// it gave back finds whether it is still the one it left.
        const Lease = struct {
            const State = enum(u2) { unclaimed, recording, given_back, _ };
            const unclaimed: u32 = 0;

            fn of(state: State, takeovers: u32) u32 {
                return takeovers << 2 | @intFromEnum(state);
            }

            fn stateOf(lease: u32) State {
                return @enumFromInt(@as(u2, @truncate(lease)));
            }

            fn takeoversOf(lease: u32) u32 {
                return lease >> 2;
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
            /// Rings a thread has claimed at least once, from the first.
            rings_claimed: std.atomic.Value(u32),
            rings_given_back: std.atomic.Value(u32),
            threads_holding_rings: std.atomic.Value(u32),
            most_threads_holding_rings: std.atomic.Value(u32),
            /// The loads of the threads whose rings others took over.
            loads_of_threads_gone: perf_events.LoadsTally,
            sites: []*Site,
            sites_assigned: std.atomic.Value(u32),
            call_storage: []u64,
            /// The calls of threads past `max_threads`, which have no ring.
            calls_without_ring: []std.atomic.Value(usize),
            output: *std.Io.Writer,
            output_file: ?std.Io.File,
            file_writer: std.Io.File.Writer,
            output_buffer: []u8,
            /// The file the trace went to, which `deinit` opens the viewer
            /// on; null for a writer.
            output_path: ?[]const u8,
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
            ios_wrapped: u32,
            wraps_past_max: usize,
            next_task: std.atomic.Value(u32),
            /// From the inner `Io`'s future to the task it runs, open
            /// addressed in twice `max_pending_tasks` slots or more.
            pending: []PendingTask,
            pending_mask: usize,
            pending_count: std.atomic.Value(u32),
            pending_high_water: std.atomic.Value(u32),
            awaits_without_task: std.atomic.Value(usize),
            tasks_unfollowed: std.atomic.Value(usize),
            waits_cut_short: std.atomic.Value(usize),
            deepest_wait: std.atomic.Value(u8),
            switches_tried: std.atomic.Value(bool),
            switches_refusal: ?perf_events.Refusal,
            samples_lost: u64,
            sample_stacks_cut_short: u64,
            deepest_sample_stack: u8,
            /// What each thread opens as it claims its ring, as `init`
            /// found the kernel and the processor allow.
            event_plan: perf_events.Plan,
            counters_missing: ?Missing,
            sampling_missing: ?Missing,
            loads_missing: ?Missing,
            /// What the run had is not what `init` wrote, so `deinit`
            /// writes it again.
            capabilities_changed: bool,
            machine_state_known: bool,
            counters_read_by: format.CounterReading,
            cost_batches_with_counters: ?[cost_batches]u64,
            modules: modules.Table,
        };

        /// Why the run lacks its counters, its sampling or its precise
        /// loads.
        const Missing = union(enum) {
            not_asked,
            not_sampling,
            not_on_linux,
            no_load_event,
            refused: perf_events.Refusal,
            not_counted_at_once,
            no_counter_left,
            counted_no_load,
        };

        const ThisThread = struct {
            /// The run `ring` is of; while it is not the running run's, the
            /// next record claims a ring.
            generation: u32 = 0,
            ring: ?*Ring = null,
            /// Whether the thread claimed `ring` inside a task, and gives
            /// it back when its outermost task ends.
            gives_ring_back: bool = false,
            /// The ring the thread gave back, under the lease it left, of
            /// the run `given_back_in`: the first it tries to take back.
            given_back: ?*Ring = null,
            given_back_lease: u32 = 0,
            given_back_in: u32 = 0,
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

        /// Takes back the ring the thread gave back, or claims one no thread
        /// has, or takes over one another thread gave back; with none, the
        /// thread records nothing and tries again at its next record.
        noinline fn claimRing(generation: u32) void {
            this_thread.ring = null;
            this_thread.generation = 0;
            const ring = takeBackRing(generation) orelse fresh: {
                this_thread.frame_ticks = @splat(0);
                break :fresh claimUnusedRing() orelse takeOverRing() orelse {
                    _ = run.most_threads_holding_rings.fetchMax(@intCast(run.rings.len + 1), .monotonic);
                    return;
                };
            };
            this_thread.generation = generation;
            this_thread.ring = ring;
            this_thread.gives_ring_back = current_task != 0;
            const holding = run.threads_holding_rings.fetchAdd(1, .monotonic) + 1;
            _ = run.most_threads_holding_rings.fetchMax(holding, .monotonic);
        }

        fn takeBackRing(generation: u32) ?*Ring {
            const ring = this_thread.given_back orelse return null;
            this_thread.given_back = null;
            if (this_thread.given_back_in != generation) return null;
            const left = this_thread.given_back_lease;
            if (ring.lease.cmpxchgStrong(left, Lease.of(.recording, Lease.takeoversOf(left)), .acquire, .monotonic) != null) return null;
            _ = run.rings_given_back.fetchSub(1, .monotonic);
            return ring;
        }

        fn claimUnusedRing() ?*Ring {
            var index = run.rings_claimed.load(.monotonic);
            while (index < run.rings.len) {
                index = run.rings_claimed.cmpxchgWeak(index, index + 1, .monotonic, .monotonic) orelse {
                    const ring = &run.rings[index];
                    ring.producer.thread_id = machine.threadId();
                    if (perf_events.supported) {
                        openSwitches(ring);
                        openEvents(ring);
                    }
                    ring.lease.store(Lease.of(.recording, 0), .release);
                    return ring;
                };
            }
            return null;
        }

        fn takeOverRing() ?*Ring {
            if (run.rings_given_back.load(.monotonic) == 0) return null;
            const claimed = run.rings_claimed.load(.monotonic);
            for (run.rings[0..claimed], 0..) |*ring, index| {
                const lease = ring.lease.load(.monotonic);
                if (Lease.stateOf(lease) != .given_back) continue;
                if (ring.lease.cmpxchgStrong(lease, Lease.of(.recording, Lease.takeoversOf(lease) +% 1), .acquire, .monotonic) != null) continue;
                _ = run.rings_given_back.fetchSub(1, .monotonic);
                handOver(ring, index);
                return ring;
            }
            return null;
        }

        /// Copies what the ring's last thread recorded, and its samples, to
        /// the trace, closes that thread's events, and writes a `THRD` naming
        /// the calling thread, whose records follow it.
        fn handOver(ring: *Ring, index: usize) void {
            run.output_mutex.lockUncancelable(run.io);
            defer run.output_mutex.unlock(run.io);
            copyRing(ring, index);
            if (!ring.writes_the_trace) {
                if (ring.events.readLoads()) |reading| run.loads_of_threads_gone.add(reading);
            }
            closeRingEvents(ring);
            ring.producer.thread_id = machine.threadId();
            ring.producer.counter_highs = @splat(Ring.unknown_high);
            ring.consumer.announced = true;
            attempt(writeThread(index, ring.producer.thread_id));
            if (perf_events.supported) {
                openSwitches(ring);
                openEvents(ring);
            }
        }

        /// A thread of an `Io`'s pool runs a task now and then, so a ring
        /// claimed in a task is given back as the outermost task ends, to be
        /// taken back by this thread or taken over by another.
        fn giveBackRingTakenInTask() void {
            if (!this_thread.gives_ring_back) return;
            const ring = this_thread.ring orelse return;
            const generation = this_thread.generation;
            if (generation != generation_in_use.load(.acquire)) return;
            const lease = Lease.of(.given_back, Lease.takeoversOf(ring.lease.load(.monotonic)));
            this_thread = .{ .given_back = ring, .given_back_lease = lease, .given_back_in = generation, .frame_ticks = this_thread.frame_ticks };
            ring.lease.store(lease, .release);
            _ = run.rings_given_back.fetchAdd(1, .monotonic);
            _ = run.threads_holding_rings.fetchSub(1, .monotonic);
        }

        fn openSwitches(ring: *Ring) void {
            const switches = perf_events.openContextSwitches(run.config.sampling.bytes_per_thread, run.config.sampling.stack_depth);
            const first = run.switches_tried.cmpxchgStrong(false, true, .monotonic, .monotonic) == null;
            switch (switches.opened) {
                .stream => |stream| {
                    ring.switches = stream;
                    ring.samples_switch_out = switches.samples_switch_out;
                },
                .refused => |refusal| if (first) {
                    run.switches_refusal = refusal;
                },
            }
        }

        fn openEvents(ring: *Ring) void {
            var refusals: perf_events.Refusals = .{};
            ring.events = perf_events.ThreadEvents.open(run.event_plan, &refusals);
            ring.counting = ring.events.counters.recorded_count > 0;
        }

        fn noteLoadsCountedNone() void {
            if (run.loads_missing != null) return;
            var tally = run.loads_of_threads_gone;
            for (run.rings) |*ring| {
                if (ring.writes_the_trace) continue;
                if (ring.events.readLoads()) |reading| tally.add(reading);
            }
            if (!tally.ranButCountedNone()) return;
            run.loads_missing = .counted_no_load;
            run.capabilities_changed = true;
        }

        fn closeEvents() void {
            for (run.rings) |*ring| closeRingEvents(ring);
        }

        fn closeRingEvents(ring: *Ring) void {
            ring.counting = false;
            if (ring.switches) |*stream| stream.close();
            ring.switches = null;
            ring.events.close();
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
            if (ring) |recording| recording.pushBoundary(.{ .ticks = now(), .zone = id, .kind = .begin });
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
            ring.pushBoundary(.{ .ticks = now(), .zone = id, .kind = .end });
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
            recording.pushBoundary(.{ .ticks = ticks, .zone = id, .kind = kind });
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
                .rings_given_back = .init(0),
                .threads_holding_rings = .init(0),
                .most_threads_holding_rings = .init(0),
                .loads_of_threads_gone = .{},
                .sites = &.{},
                .sites_assigned = .init(0),
                .call_storage = &.{},
                .calls_without_ring = &.{},
                .output = undefined,
                .output_file = null,
                .file_writer = undefined,
                .output_buffer = &.{},
                .output_path = switch (output) {
                    .path => |path| path,
                    .writer => null,
                },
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
                .ios_wrapped = 0,
                .wraps_past_max = 0,
                .next_task = .init(1),
                .pending = &.{},
                .pending_mask = 0,
                .pending_count = .init(0),
                .pending_high_water = .init(0),
                .awaits_without_task = .init(0),
                .tasks_unfollowed = .init(0),
                .waits_cut_short = .init(0),
                .deepest_wait = .init(0),
                .switches_tried = .init(false),
                .switches_refusal = null,
                .samples_lost = 0,
                .sample_stacks_cut_short = 0,
                .deepest_sample_stack = 0,
                .event_plan = .{},
                .counters_missing = null,
                .sampling_missing = null,
                .loads_missing = null,
                .capabilities_changed = false,
                .machine_state_known = false,
                .counters_read_by = .none,
                .cost_batches_with_counters = null,
                .modules = undefined,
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
            run.pending = try gpa.alloc(PendingTask, std.math.ceilPowerOfTwoAssert(usize, 2 * @as(usize, config.max_pending_tasks)));
            errdefer gpa.free(run.pending);
            @memset(run.pending, .{});
            run.pending_mask = run.pending.len - 1;
            run.modules = try .init(gpa, config.max_modules);
            errdefer run.modules.deinit(gpa);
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

            decideEvents(io);
            run.modules.read(io);
            run.calibration_at_init = clock.calibrate(run.clock_source, io);
            last_generation +%= 1;
            if (last_generation == 0) last_generation = 1;
            const generation: u32 = last_generation;
            generation_in_use.store(generation, .release);
            errdefer generation_in_use.store(0, .release);
            errdefer closeEvents();
            measureCost(generation);
            const read_machine = machine.read(io);
            run.machine_state_known = read_machine.state_known;

            run.output_mutex.lockUncancelable(io);
            run.writer_task = io.concurrent(writeEveryInterval, .{}) catch null;
            const opened = writeOpening(&read_machine);
            run.output_mutex.unlock(io);
            opened catch {
                stopWriter();
                return error.OutputUnavailable;
            };
        }

        /// Decides what each thread opens as it claims its ring: what the
        /// `Config` asks for, less what the kernel refuses the calling
        /// thread, and the counters if the processor cannot count them all
        /// at once.
        fn decideEvents(io: std.Io) void {
            const config = run.config;
            const sampling = config.sampling;
            run.counters_missing = if (config.counters.eql(.initEmpty())) .not_asked else if (!perf_events.supported) .not_on_linux else null;
            run.sampling_missing = if (sampling.frequency_hz == 0) .not_asked else if (!perf_events.supported) .not_on_linux else null;
            run.loads_missing = if (!sampling.precise_loads) .not_asked else if (sampling.frequency_hz == 0) .not_sampling else if (!perf_events.supported) .not_on_linux else null;
            var load_event: ?perf_events.LoadEvent = null;
            if (run.loads_missing == null) {
                load_event = perf_events.readLoadEvent(io, sampling.load_latency_cycles);
                if (load_event == null) run.loads_missing = .no_load_event;
            }
            const plan = &run.event_plan;
            plan.* = .{
                .counters = if (run.counters_missing == null) config.counters else .initEmpty(),
                .sample_cycles = run.sampling_missing == null,
                .frequency_hz = sampling.frequency_hz,
                .stack_depth = sampling.stack_depth,
                .ring_bytes = sampling.bytes_per_thread,
                .loads = load_event,
            };
            if (!perf_events.supported) return;
            if (!plan.sample_cycles and plan.loads == null and plan.counters.eql(.initEmpty())) return;

            var refusals: perf_events.Refusals = .{};
            var probed = perf_events.ThreadEvents.open(plan.*, &refusals);
            defer probed.close();
            // A switch off the processor and back brings each event's page
            // up to date, and the spin after it gives each its time on the
            // processor, or shows it got none.
            io.sleep(.fromMilliseconds(1), .awake) catch {};
            spin(io, std.time.ns_per_ms);
            if (refusals.sampling) |refusal| {
                run.sampling_missing = .{ .refused = refusal };
                plan.sample_cycles = false;
            }
            if (refusals.counters) |refusal| {
                run.counters_missing = .{ .refused = refusal };
                plan.counters = .initEmpty();
            } else if (refusals.counters_not_together) {
                run.counters_missing = .not_counted_at_once;
                plan.counters = .initEmpty();
            } else if (!plan.counters.eql(.initEmpty())) {
                if (probed.counters.countedThroughout()) {
                    run.counters_read_by = if (probed.counters.readableByRdpmc()) .rdpmc else .group_read;
                } else {
                    run.counters_missing = .not_counted_at_once;
                    plan.counters = .initEmpty();
                }
            }
            if (refusals.loads) |refusal| {
                run.loads_missing = .{ .refused = refusal };
                plan.loads = null;
            } else if (plan.loads != null and !probed.loadsRan()) {
                run.loads_missing = .no_counter_left;
                plan.loads = null;
            }
        }

        fn spin(io: std.Io, nanoseconds: u64) void {
            const began = clock.monotonicNanoseconds(io);
            while (clock.monotonicNanoseconds(io) -| began < nanoseconds) std.atomic.spinLoopHint();
        }

        fn measureCost(generation: u32) void {
            const ring = ringOf(generation) orelse return;
            const id = zone_ids.collector(.profile_calibration);
            calibration_site.state.store(generation << 16 | id, .release);
            const head = ring.producer.head.raw;
            const began = now();
            const counting = ring.counting;
            ring.counting = false;
            timeCalibrationZones(ring, head, &run.cost_batches);
            ring.counting = counting;
            if (counting) {
                var with_counters: [cost_batches]u64 = undefined;
                timeCalibrationZones(ring, head, &with_counters);
                run.cost_batches_with_counters = with_counters;
            }
            ring.calls[id] = 1;
            ring.push(.{ .ticks = began, .zone = id, .kind = .begin });
            ring.push(.{ .ticks = now(), .zone = id, .kind = .end });
        }

        fn timeCalibrationZones(ring: *Ring, head: u32, batches: *[cost_batches]u64) void {
            for (batches) |*batch| {
                const batch_began = now();
                for (0..zones_per_cost_batch) |_| beginSite(&calibration_site).end();
                batch.* = now() -% batch_began;
                ring.rewind(head);
            }
        }

        fn stop() void {
            generation_in_use.store(0, .release);
            stopWriter();
            copyRings();
            writeGapsOfDroppingRings();
            noteLoadsCountedNone();
            closeEvents();
            writeClosing() catch {
                run.output_failed = true;
            };
            flushOutput();
            closeOutput();
            const gpa = run.gpa;
            run.modules.deinit(gpa);
            gpa.free(run.pending);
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
            if (as == .profile_writer) {
                if (this_thread.ring) |ring| ring.writes_the_trace = true;
            }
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
            const claimed = run.rings_claimed.load(.acquire);
            for (run.rings[0..claimed], 0..) |*ring, index| {
                if (Lease.stateOf(ring.lease.load(.acquire)) == .unclaimed) continue;
                copyRing(ring, index);
            }
        }

        /// Copies a claimed ring's records and samples; the caller holds the
        /// output, or the run has stopped.
        fn copyRing(ring: *Ring, index: usize) void {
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
            if (perf_events.supported) {
                if (ring.switches) |*stream| attempt(writeSamples(index, stream, .{ .switches = .{ .samples_switch_out = ring.samples_switch_out } }));
                if (ring.events.cycles) |*stream| attempt(writeSamples(index, stream, .cycles));
                if (ring.events.loads) |*stream| attempt(writeSamples(index, stream, .loads));
            }
        }

        /// The kernel's stream a `SAMP` is copied from.
        const SampleSource = union(enum) {
            switches: struct { samples_switch_out: bool },
            cycles,
            loads,
        };

        /// What a record of a stream is in `SAMP`, or null for one it leaves
        /// out.
        const StreamSample = struct {
            kind: format.SampleKind,
            nanoseconds: u64,
            /// The word of the record its call stack starts at.
            stack_word: usize = 0,
            /// Return addresses in the record, context markers included.
            stack_entries: u64 = 0,
            user_frames: u64 = 0,
            depth: u8 = 0,
            address: u64 = 0,
            weight: u32 = 0,
            data_source: u64 = 0,

            /// A sample's words: its thread, its time, its address when it
            /// is a load's, its stack's length and its stack, then a load's
            /// weight and data source.
            fn of(record: perf_events.Record, source: SampleSource, stack_depth: u8) ?StreamSample {
                switch (record.kind) {
                    perf_events.record_sample => switch (source) {
                        .switches => |switches| {
                            if (!switches.samples_switch_out) return null;
                            return stacked(record, .switched_out, 2, 0, stack_depth);
                        },
                        .cycles => return stacked(record, .cycles, 2, 0, stack_depth),
                        .loads => {
                            var sample = stacked(record, .load, 3, 2, stack_depth);
                            const after_stack = sample.stack_word + @as(usize, @intCast(sample.stack_entries));
                            sample.address = record.word(2);
                            sample.weight = std.math.lossyCast(u32, record.word(after_stack));
                            sample.data_source = record.word(after_stack + 1);
                            return sample;
                        },
                    },
                    perf_events.record_switch => switch (source) {
                        .switches => |switches| {
                            const switched_out = record.misc & perf_events.misc_switch_out != 0;
                            if (switched_out and switches.samples_switch_out) return null;
                            return .{ .kind = if (switched_out) .switched_out else .switched_in, .nanoseconds = record.word(1) };
                        },
                        else => return null,
                    },
                    else => return null,
                }
            }

            fn stacked(record: perf_events.Record, kind: format.SampleKind, length_word: usize, words_after_stack: usize, stack_depth: u8) StreamSample {
                const stack_word = length_word + 1;
                const entries = @min(record.word(length_word), (record.words -| 1) -| (stack_word + words_after_stack));
                var user_frames: u64 = 0;
                for (0..@intCast(entries)) |entry| {
                    if (record.word(stack_word + entry) < perf_events.context_marker_least) user_frames += 1;
                }
                return .{ .kind = kind, .nanoseconds = record.word(1), .stack_word = stack_word, .stack_entries = entries, .user_frames = user_frames, .depth = @intCast(@min(user_frames, stack_depth)) };
            }

            fn addresses(sample: StreamSample, record: perf_events.Record, out: *Writer) WriteError!void {
                var written: u8 = 0;
                for (0..@intCast(sample.stack_entries)) |entry| {
                    if (written == sample.depth) return;
                    const address = record.word(sample.stack_word + entry);
                    if (address >= perf_events.context_marker_least) continue;
                    try out.writeInt(u64, address, .little);
                    written += 1;
                }
            }
        };

        /// Copies what the kernel wrote to one of ring `ring_index`'s streams
        /// into a `SAMP`, their times in the clock's ticks.
        fn writeSamples(ring_index: usize, stream: *perf_events.Stream, source: SampleSource) WriteError!void {
            var records = stream.pending();
            defer stream.release(records);
            if (run.output_failed) return;
            const stack_depth = run.config.sampling.stack_depth;
            var count: u32 = 0;
            var length: u64 = 0;
            while (records.next()) |record| {
                switch (record.kind) {
                    perf_events.record_lost => {
                        run.samples_lost +|= record.word(1);
                        continue;
                    },
                    perf_events.record_lost_samples => {
                        run.samples_lost +|= record.word(0);
                        continue;
                    },
                    else => {},
                }
                const sample = StreamSample.of(record, source, stack_depth) orelse continue;
                count += 1;
                length += format.Sample.length(sample.depth);
                run.deepest_sample_stack = @max(run.deepest_sample_stack, sample.depth);
                if (sample.user_frames > sample.depth) run.sample_stacks_cut_short += 1;
            }
            if (count == 0) return;
            const out = run.output;
            const at = clock.Pair{ .ticks = now(), .nanoseconds = clock.monotonicNanoseconds(run.io) };
            const rate = clock.ticksPerNanosecond(run.calibration_at_init, at);
            try format.writeSamplesHeader(out, @intCast(ring_index), count, length);
            records.rewind();
            while (records.next()) |record| {
                const sample = StreamSample.of(record, source, stack_depth) orelse continue;
                const head: format.Sample = .{ .ticks = ticksAt(sample.nanoseconds, at, rate), .kind = sample.kind, .depth = sample.depth, .weight = sample.weight, .address = sample.address, .data_source = sample.data_source, .addresses = &.{} };
                try head.writeHead(out);
                try sample.addresses(record, out);
            }
            try format.writePadding(out, 8 + length);
        }

        /// The clock's reading at `nanoseconds` of the monotonic clock.
        fn ticksAt(nanoseconds: u64, at: clock.Pair, rate: f64) u64 {
            if (run.clock_source == .monotonic) return nanoseconds;
            const offset: f64 = (@as(f64, @floatFromInt(nanoseconds)) - @as(f64, @floatFromInt(at.nanoseconds))) * rate;
            return std.math.lossyCast(u64, @as(f64, @floatFromInt(at.ticks)) + offset);
        }

        fn writeGapsOfDroppingRings() void {
            const claimed = run.rings_claimed.load(.acquire);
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

        fn capacityValues(config: Config) [format.capacity_count]u32 {
            return .{ config.max_threads, config.records_per_ring, config.max_zones, config.max_wrapped_ios, config.wait_frames, config.max_modules, config.max_regions, config.sampling.bytes_per_thread, config.sampling.stack_depth, config.max_pending_tasks };
        }

        fn writeOpening(read_machine: *const machine.Machine) WriteError!void {
            const out = run.output;
            const io = run.io;
            try out.writeStruct(format.Header{}, .little);

            var os_buffer: [128]u8 = undefined;
            const operating_system = machine.writeOperatingSystem(&os_buffer);
            var path_buffer: [1024]u8 = undefined;
            const executable_path: []const u8 = if (builtin.os.tag == .freestanding) "" else path_buffer[0 .. std.process.executablePath(io, &path_buffer) catch 0];
            const name = nameOf(run.config.name, executable_path);
            const commit = commitOf(run.config.commit);
            const strings = [_][]const u8{ name.value, commit.value, target_triple, operating_system, executable_path, name.source, commit.source };
            var run_length: u64 = 8 + 4 + 8 + 1 + 1 + format.capacity_count * 4;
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

            try writeCapabilities();

            try writeCalibration(.calibration_at_init, run.calibration_at_init);

            const counted_batches: u64 = if (run.cost_batches_with_counters != null) cost_batches else 0;
            const cost_length: u64 = 2 + 2 + cost_batches * 8 + 2 + 2 + counted_batches * 8;
            try format.writeSectionHeader(out, .cost, cost_length);
            try writeCostBatches(out, &run.cost_batches);
            if (run.cost_batches_with_counters) |*with_counters| {
                try writeCostBatches(out, with_counters);
            } else {
                try out.writeInt(u16, 0, .little);
                try out.writeInt(u16, 0, .little);
            }
            try format.writePadding(out, cost_length);

            try writeModules();
            try out.flush();
        }

        /// A value `RUN` names, and where it came from, or why it is empty.
        const Named = struct { value: []const u8, source: []const u8 };

        fn nameOf(configured: []const u8, executable_path: []const u8) Named {
            if (configured.len > 0) return .{ .value = configured, .source = "Config.name" };
            const file_name = std.fs.path.basename(executable_path);
            if (file_name.len == 0) return .{ .value = "", .source = "Config.name is empty and the run has no executable" };
            return .{ .value = if (builtin.os.tag == .windows) std.fs.path.stem(file_name) else file_name, .source = "the executable's name" };
        }

        fn commitOf(configured: []const u8) Named {
            if (configured.len > 0) return .{ .value = configured, .source = "Config.commit" };
            if (build_options.commit.len > 0) return .{ .value = build_options.commit, .source = "git, at build time" };
            return .{ .value = "", .source = build_options.commit_unknown_because };
        }

        fn writeCostBatches(out: *Writer, batches: *const [cost_batches]u64) WriteError!void {
            try out.writeInt(u16, cost_batches, .little);
            try out.writeInt(u16, zones_per_cost_batch, .little);
            for (batches) |ticks| try out.writeInt(u64, ticks, .little);
        }

        fn writeModules() WriteError!void {
            const out = run.output;
            const length = run.modules.payloadLength();
            try format.writeSectionHeader(out, .modules, length);
            try run.modules.write(out);
            try format.writePadding(out, length);
        }

        const Lacking = struct { capability: format.Capability, reason: []const u8 };

        fn writeCapabilities() WriteError!void {
            var had: std.EnumSet(format.Capability) = .initEmpty();
            if (run.clock_source != .monotonic) had.insert(.timestamp_counter);
            if (run.writer_task != null) had.insert(.writer);
            if (run.machine_state_known) had.insert(.machine_state);
            if (run.config.max_wrapped_ios > 0) had.insert(.io_wrapped);
            if (perf_events.supported and run.switches_refusal == null and run.switches_tried.load(.monotonic)) had.insert(.scheduler_switches);
            if (run.counters_missing == null) had.insert(.counters);
            if (run.sampling_missing == null) {
                had.insert(.sampling);
                had.insert(.call_stacks);
            }
            if (run.loads_missing == null) had.insert(.precise_loads);
            var switches_reason_buffer: [160]u8 = undefined;
            const switches_reason = switchesReason(&switches_reason_buffer);
            var reason_buffers: [4][192]u8 = undefined;
            const off_linux = "read only on Linux";
            const sampling_off_linux = if (builtin.os.tag == .windows) "an ETW session is not built yet" else off_linux;
            const not_sampling = "Config.sampling.frequency_hz is 0";
            const reasons = [_]Lacking{
                .{ .capability = .timestamp_counter, .reason = if (builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64) "the timestamp counter: cpuid does not report it invariant" else "the timestamp counter: the monotonic clock is read on this processor" },
                .{ .capability = .writer, .reason = "the writer: the Io runs no work concurrently" },
                .{ .capability = .counters, .reason = missingReason(&reason_buffers[0], .{ .name = "counters", .not_asked = "Config.counters is empty", .off_linux = off_linux }, run.counters_missing) },
                .{ .capability = .sampling, .reason = missingReason(&reason_buffers[1], .{ .name = "sampling", .not_asked = not_sampling, .off_linux = sampling_off_linux }, run.sampling_missing) },
                .{ .capability = .call_stacks, .reason = missingReason(&reason_buffers[2], .{ .name = "call stacks", .not_asked = not_sampling, .off_linux = sampling_off_linux }, run.sampling_missing) },
                .{ .capability = .scheduler_switches, .reason = switches_reason },
                .{ .capability = .precise_loads, .reason = missingReason(&reason_buffers[3], .{ .name = "precise loads", .not_asked = "Config.sampling.precise_loads is false", .off_linux = off_linux }, run.loads_missing) },
                .{ .capability = .machine_state, .reason = if (builtin.os.tag == .linux) "the machine's state: /sys could not be read" else "the machine's state: read only on Linux" },
                .{ .capability = .io_wrapped, .reason = "an Io wrapped: Config.max_wrapped_ios is 0" },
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
            try out.writeByte(@intFromEnum(if (run.counters_missing == null) run.counters_read_by else format.CounterReading.none));
            for (reasons) |lacking| {
                if (had.contains(lacking.capability)) continue;
                try out.writeByte(@intFromEnum(lacking.capability));
                try format.writeString(out, lacking.reason);
            }
            try format.writePadding(out, length);
        }

        fn switchesReason(buffer: []u8) []const u8 {
            if (!perf_events.supported) return "the scheduler's switches: read only on Linux";
            const refusal = run.switches_refusal orelse return "the scheduler's switches: no thread claimed a ring";
            var paranoid_contents: [16]u8 = undefined;
            return std.fmt.bufPrint(buffer, "the scheduler's switches: {s} failed with {s}; /proc/sys/kernel/perf_event_paranoid is {s}", .{
                refusal.call,
                refusal.errno,
                paranoidSetting(&paranoid_contents),
            }) catch "the scheduler's switches: perf_event_open failed";
        }

        fn paranoidSetting(buffer: []u8) []const u8 {
            if (!perf_events.supported) return "unreadable";
            const paranoid = std.Io.Dir.cwd().readFile(run.io, "/proc/sys/kernel/perf_event_paranoid", buffer) catch "";
            return if (paranoid.len == 0) "unreadable" else std.mem.trim(u8, paranoid, " \n");
        }

        const MissingWords = struct {
            name: []const u8,
            not_asked: []const u8,
            off_linux: []const u8,
        };

        /// Why the run lacks what `words` names, in `CAPS`; empty for what it had.
        fn missingReason(buffer: []u8, words: MissingWords, missing: ?Missing) []const u8 {
            var said: Writer = .fixed(buffer);
            sayMissing(&said, words, missing orelse return "") catch {};
            return said.buffered();
        }

        fn sayMissing(out: *Writer, words: MissingWords, missing: Missing) WriteError!void {
            try out.print("{s}: ", .{words.name});
            switch (missing) {
                .not_asked => try out.writeAll(words.not_asked),
                .not_sampling => try out.writeAll("Config.sampling.frequency_hz is 0"),
                .not_on_linux => try out.writeAll(words.off_linux),
                .no_load_event => try out.writeAll("the processor lists no mem-loads event"),
                .refused => |refusal| {
                    var paranoid_contents: [16]u8 = undefined;
                    try out.print("{s} failed with {s}; /proc/sys/kernel/perf_event_paranoid is {s}", .{ refusal.call, refusal.errno, paranoidSetting(&paranoid_contents) });
                },
                .not_counted_at_once => {
                    try out.writeAll("the processor cannot count ");
                    var listed: usize = 0;
                    var asked = run.config.counters.iterator();
                    while (asked.next()) |counter| : (listed += 1) {
                        if (listed > 0) try out.writeAll(", ");
                        try out.writeAll(@tagName(counter));
                    }
                    try out.writeAll(" at once");
                },
                .no_counter_left => try out.writeAll("no counter of the processor is left beside Config.counters"),
                .counted_no_load => try out.print("the processor counted no load slower than {d} cycles", .{run.config.sampling.load_latency_cycles}),
            }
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
            run.modules.read(run.io);
            try writeModules();
            try writeZoneTable();
            try writeCalibration(.calibration_at_deinit, clock.calibrate(run.clock_source, run.io));
            try writeLimits();
            if (run.capabilities_changed) try writeCapabilities();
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
                const id: u16 = @intCast(zone_ids.first_io + index);
                try visit(context, .{ .id = id, .info = .{ .kind = .io, .name = name, .module = if (id == zone_ids.io("wait_for_events")) "host" else "std.Io" } });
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
            const claimed = run.rings_claimed.load(.acquire);
            const whole_run_rows = [_]LimitRow{
                .{ .row = .max_threads, .high_water = run.most_threads_holding_rings.load(.monotonic), .dropped = run.records_of_threads_past_max.load(.monotonic) },
                .{ .row = .max_zones, .high_water = run.sites_assigned.load(.monotonic), .dropped = run.records_of_sites_past_max.load(.monotonic) },
                .{ .row = .max_wrapped_ios, .high_water = run.ios_wrapped, .dropped = run.wraps_past_max },
                .{ .row = .wait_frames, .high_water = run.deepest_wait.load(.monotonic), .dropped = run.waits_cut_short.load(.monotonic) },
                .{ .row = .max_modules, .high_water = run.modules.most_found, .dropped = run.modules.most_left_out },
                .{ .row = .max_regions, .high_water = run.regions_labelled.load(.monotonic), .dropped = run.regions_past_max.load(.monotonic) },
                .{ .row = .sampling_bytes_per_thread, .dropped = run.samples_lost },
                .{ .row = .sampling_stack_depth, .high_water = run.deepest_sample_stack, .dropped = run.sample_stacks_cut_short },
                .{ .row = .max_pending_tasks, .high_water = run.pending_high_water.load(.monotonic), .dropped = run.awaits_without_task.load(.monotonic) + run.tasks_unfollowed.load(.monotonic) },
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

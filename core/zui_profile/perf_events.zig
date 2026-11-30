const std = @import("std");
const builtin = @import("builtin");
const format = @import("trace_format.zig");

/// Whether this target has `perf_event_open`; everything else here is
/// compiled only when it does.
pub const supported = builtin.os.tag == .linux;

const linux = if (supported) std.os.linux else struct {};
const is_x86 = builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64;
const MmapPage = if (supported) linux.perf_event_mmap_page else void;

pub const Counter = format.Counter;
pub const max_counters = std.meta.fields(Counter).len;

/// What to open: an event of the calling thread, in user mode, sampled
/// every `sample_period` occurrences (or `sample_period` times a second with
/// `frequency`) into the stream's ring, with the fields of `sample_type`
/// (`PERF_SAMPLE_*`).
pub const Event = struct {
    type: u32,
    config: u64,
    config1: u64 = 0,
    sample_period: u64 = 1,
    frequency: bool = false,
    sample_type: u64 = sample_tid | sample_time,
    read_format: u64 = 0,
    /// Adds a record for each switch onto and off the processor.
    context_switch: bool = false,
    /// Samples in the kernel too, for call stacks taken where the kernel
    /// switched the thread out; its stacks keep only user frames.
    include_kernel: bool = false,
    /// On the processor whenever its thread is, or in error: never
    /// sharing a counter with another event by turns.
    pinned: bool = false,
    precise_ip: u2 = 0,
    max_stack: u16 = 0,
};

pub const type_hardware: u32 = 0;
/// `PERF_TYPE_SOFTWARE`, the kernel's own events.
pub const type_software: u32 = 1;
pub const type_hardware_cache: u32 = 3;
/// `PERF_COUNT_SW_CONTEXT_SWITCHES`.
pub const software_context_switches: u64 = 3;
/// `PERF_SAMPLE_*`.
pub const sample_tid: u64 = 2;
pub const sample_time: u64 = 4;
pub const sample_addr: u64 = 8;
pub const sample_callchain: u64 = 32;
pub const sample_weight: u64 = 16384;
pub const sample_data_source: u64 = 32768;
/// `PERF_FORMAT_*`.
const read_total_time_enabled: u64 = 1;
const read_total_time_running: u64 = 2;
const read_group: u64 = 8;

/// The `PERF_RECORD_*` kinds a stream's reader handles.
pub const record_lost: u32 = 2;
pub const record_sample: u32 = 9;
pub const record_lost_samples: u32 = 13;
pub const record_switch: u32 = 14;
/// `PERF_RECORD_MISC_SWITCH_OUT`: a switch record is the thread leaving
/// the processor, not coming back to it.
pub const misc_switch_out: u16 = 1 << 13;
/// Call-stack entries at or above it mark a context (kernel, user), not a
/// return address.
pub const context_marker_least: u64 = @bitCast(@as(i64, -4095));
/// The most return addresses the kernel keeps by default
/// (`perf_event_max_stack`).
const most_stack_entries = 127;

/// Ways to make every event fail, or the counters be read by the group's
/// system call, for the collector's tests and its cost.
pub const Hooks = struct {
    refuse_every_event: bool = false,
    read_counters_by_group: bool = false,
};
pub var hooks: Hooks = .{};

/// Why an event could not be opened: the errno of `perf_event_open` or of
/// `mmap`, by name.
pub const Refusal = struct {
    call: []const u8,
    errno: []const u8,
};

/// A stream opened, or why it was not.
pub const Opened = union(enum) {
    stream: Stream,
    refused: Refusal,
};

const Descriptor = union(enum) {
    fd: i32,
    refused: Refusal,
};

fn openDescriptor(event: Event, group_fd: i32) Descriptor {
    if (!supported) return .{ .refused = .{ .call = "perf_event_open", .errno = "unsupported" } };
    if (hooks.refuse_every_event) return .{ .refused = .{ .call = "perf_event_open", .errno = "a refusal the test asked for" } };
    var attr: linux.perf_event_attr = .{
        .type = @enumFromInt(event.type),
        .config = event.config,
        .config1 = event.config1,
        .sample_period_or_freq = event.sample_period,
        .sample_type = event.sample_type,
        .read_format = event.read_format,
        .clockid = .MONOTONIC,
        .sample_max_stack = event.max_stack,
    };
    attr.flags.exclude_kernel = !event.include_kernel;
    attr.flags.exclude_hv = true;
    attr.flags.exclude_callchain_kernel = true;
    attr.flags.sample_id_all = true;
    attr.flags.use_clockid = true;
    attr.flags.context_switch = event.context_switch;
    attr.flags.freq = event.frequency;
    attr.flags.pinned = event.pinned;
    attr.flags.precise_ip = event.precise_ip;
    const opened = linux.perf_event_open(&attr, 0, -1, group_fd, linux.PERF.FLAG.FD_CLOEXEC);
    if (linux.errno(opened) != .SUCCESS) return .{ .refused = .{ .call = "perf_event_open", .errno = @tagName(linux.errno(opened)) } };
    return .{ .fd = @intCast(opened) };
}

fn closeDescriptor(fd: i32) void {
    if (supported) _ = linux.close(fd);
}

/// One event's ring, mapped from the kernel, read by a single consumer.
pub const Stream = struct {
    fd: i32,
    mapping: []align(std.heap.page_size_min) u8,
    data_offset: usize,
    data_size: usize,
    tail: u64 = 0,

    /// Opens `event` for the calling thread with a ring of `ring_bytes`, a
    /// power of two.
    pub fn open(event: Event, ring_bytes: u32) Opened {
        const fd = switch (openDescriptor(event, -1)) {
            .fd => |fd| fd,
            .refused => |refusal| return .{ .refused = refusal },
        };
        const page_bytes = std.heap.pageSize();
        const data_size = @max(ring_bytes, page_bytes);
        const mapped = linux.mmap(null, page_bytes + data_size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
        if (linux.errno(mapped) != .SUCCESS) {
            closeDescriptor(fd);
            return .{ .refused = .{ .call = "mmap", .errno = @tagName(linux.errno(mapped)) } };
        }
        const mapping: [*]align(std.heap.page_size_min) u8 = @ptrFromInt(mapped);
        return .{ .stream = .{ .fd = fd, .mapping = mapping[0 .. page_bytes + data_size], .data_offset = page_bytes, .data_size = data_size } };
    }

    /// Unmaps the ring and closes the event.
    pub fn close(stream: *Stream) void {
        if (!supported) return;
        _ = linux.munmap(stream.mapping.ptr, stream.mapping.len);
        closeDescriptor(stream.fd);
    }

    fn page(stream: *const Stream) *linux.perf_event_mmap_page {
        return @ptrCast(stream.mapping.ptr);
    }

    /// The records the kernel has written since the last `release`; they
    /// stay in place until it.
    pub fn pending(stream: *const Stream) Records {
        return .{ .stream = stream, .position = stream.tail, .head = loadAcquire(&stream.page().data_head) };
    }

    /// Gives the ring up to `records`' head back to the kernel.
    pub fn release(stream: *Stream, records: Records) void {
        stream.tail = records.head;
        storeRelease(&stream.page().data_tail, records.head);
    }

    /// The event's count and times since it opened; null for a stream
    /// opened with `read_format` 0.
    fn readCountAndTimes(stream: *const Stream) ?CountReading {
        if (!supported) return null;
        var words: [3]u64 = undefined;
        const result = linux.read(stream.fd, @ptrCast(&words), @sizeOf(@TypeOf(words)));
        if (linux.errno(result) != .SUCCESS or result != @sizeOf(@TypeOf(words))) return null;
        return .{ .counted = words[0], .time_enabled = words[1], .time_running = words[2] };
    }

    const low_half = if (builtin.cpu.arch.endian() == .little) 0 else 1;

    /// A 64-bit load on every target: where atomics are 32 bits wide, the
    /// low half is the acquire, and the high half is read on both sides of
    /// it until they agree.
    fn loadAcquire(pointer: *const u64) u64 {
        if (@sizeOf(usize) >= 8) return @atomicLoad(u64, pointer, .acquire);
        const halves: *const volatile [2]u32 = @ptrCast(pointer);
        while (true) {
            const high = halves[1 - low_half];
            const low = @atomicLoad(u32, @volatileCast(&halves[low_half]), .acquire);
            if (halves[1 - low_half] == high) return @as(u64, high) << 32 | low;
        }
    }

    fn storeRelease(pointer: *u64, value: u64) void {
        if (@sizeOf(usize) >= 8) return @atomicStore(u64, pointer, value, .release);
        const halves: *volatile [2]u32 = @ptrCast(pointer);
        halves[1 - low_half] = @truncate(value >> 32);
        @atomicStore(u32, @volatileCast(&halves[low_half]), @truncate(value), .release);
    }

    fn int(stream: *const Stream, comptime T: type, position: u64) T {
        const at = stream.data_offset + @as(usize, @intCast(position % stream.data_size));
        return std.mem.readInt(T, stream.mapping[at..][0..@sizeOf(T)], builtin.cpu.arch.endian());
    }
};

/// Iterates a stream's records from its tail to the head read at
/// `pending`; each record's words are read in place, across the ring's end.
pub const Records = struct {
    stream: *const Stream,
    position: u64,
    head: u64,

    /// The next whole record; null at the head.
    pub fn next(records: *Records) ?Record {
        if (records.head -% records.position < 8) return null;
        const stream = records.stream;
        const size = stream.int(u16, records.position + 6);
        if (size < 8 or records.head -% records.position < size) return null;
        defer records.position +%= size;
        return .{ .stream = stream, .start = records.position, .kind = stream.int(u32, records.position), .misc = stream.int(u16, records.position + 4), .words = size / 8 };
    }

    /// Back to the first record, to read them again.
    pub fn rewind(records: *Records) void {
        records.position = records.stream.tail;
    }
};

/// One record of a stream, read in place.
pub const Record = struct {
    stream: *const Stream,
    start: u64,
    kind: u32,
    misc: u16,
    /// The words after the header.
    words: u16,

    /// The `index`th 8-byte word after the record's header; 0 past its end.
    pub fn word(record: Record, index: usize) u64 {
        if (index + 1 >= record.words) return 0;
        return record.stream.int(u64, record.start + 8 * (index + 1));
    }
};

/// Opens the scheduler's switches of the calling thread: a sample with
/// its call stack at each switch off the processor where the kernel lets
/// a process sample there, and a record at each switch either way.
pub fn openContextSwitches(ring_bytes: u32, max_stack: u16) struct { opened: Opened, samples_switch_out: bool } {
    const sampled: Event = .{
        .type = type_software,
        .config = software_context_switches,
        .sample_type = sample_tid | sample_time | sample_callchain,
        .context_switch = true,
        .include_kernel = true,
        .max_stack = max_stack,
    };
    const with_stacks = Stream.open(sampled, ring_bytes);
    if (with_stacks == .stream) return .{ .opened = with_stacks, .samples_switch_out = true };
    var user_only = sampled;
    user_only.include_kernel = false;
    return .{ .opened = Stream.open(user_only, ring_bytes), .samples_switch_out = false };
}

/// The `perf_event_attr` type and configuration counting `counter`.
fn counterEvent(counter: Counter) struct { u32, u64 } {
    const l1d: u64 = 0;
    const read: u64 = 0 << 8;
    const access: u64 = 0 << 16;
    const miss: u64 = 1 << 16;
    return switch (counter) {
        .cycles => .{ type_hardware, 0 },
        .instructions => .{ type_hardware, 1 },
        .l1d_reads => .{ type_hardware_cache, l1d | read | access },
        .l1d_read_misses => .{ type_hardware_cache, l1d | read | miss },
        .llc_references => .{ type_hardware, 2 },
        .llc_misses => .{ type_hardware, 3 },
        .branch_misses => .{ type_hardware, 5 },
    };
}

/// The precise event of loads that miss, as the processor's PMU encodes
/// it.
pub const LoadEvent = struct {
    type: u32,
    config: u64,
    config1: u64,
};

/// What a thread opens as it claims its ring.
pub const Plan = struct {
    counters: std.EnumSet(Counter) = .initEmpty(),
    sample_cycles: bool = false,
    /// Samples a second of the cycles and of the loads.
    frequency_hz: u32 = 0,
    stack_depth: u8 = 1,
    ring_bytes: u32 = 4096,
    loads: ?LoadEvent = null,

    /// The most return addresses asked of the kernel: one past what a
    /// sample keeps, so a stack cut short is seen.
    fn maxStack(plan: Plan) u16 {
        return @min(@as(u16, plan.stack_depth) + 1, most_stack_entries);
    }
};

/// The group of counters a thread reads at each zone's boundaries.
pub const Counters = struct {
    /// The group's events in the order they joined it, the leader first,
    /// with the page of each that `rdpmc` reads.
    fds: [max_counters]i32 = @splat(-1),
    pages: [max_counters]?*const MmapPage = @splat(null),
    joined: u8 = 0,
    /// The leader is the cycles stream's, and closed with it.
    leader_is_sampled: bool = false,
    /// The counters recorded, and each one's place in the group.
    recorded: [max_counters]Counter = undefined,
    places: [max_counters]u8 = undefined,
    recorded_count: u8 = 0,
    by_rdpmc: bool = false,

    pub const Values = [max_counters]u64;

    pub fn recordedCounters(counters: *const Counters) []const Counter {
        return counters.recorded[0..counters.recorded_count];
    }

    /// Each recorded counter's count, in `recordedCounters`' order; false when
    /// the group could not be read.
    pub fn read(counters: *const Counters, values: *Values) bool {
        if (supported and is_x86 and counters.by_rdpmc) {
            for (counters.places[0..counters.recorded_count], 0..) |place, index| {
                values[index] = readByRdpmc(counters.pages[place].?) orelse return counters.readGroup(values);
            }
            return true;
        }
        return counters.readGroup(values);
    }

    const GroupReading = extern struct {
        joined: u64,
        time_enabled: u64,
        time_running: u64,
        values: [max_counters]u64,
    };

    fn readGroupWithTimes(counters: *const Counters, reading: *GroupReading) bool {
        if (!supported) return false;
        if (counters.joined == 0) return false;
        const expected = 3 * 8 + @as(usize, counters.joined) * 8;
        const result = linux.read(counters.fds[0], @ptrCast(reading), expected);
        return linux.errno(result) == .SUCCESS and result == expected and reading.joined == counters.joined;
    }

    fn readGroup(counters: *const Counters, values: *Values) bool {
        var reading: GroupReading = undefined;
        if (!counters.readGroupWithTimes(&reading)) return false;
        for (counters.places[0..counters.recorded_count], 0..) |place, index| values[index] = reading.values[place];
        return true;
    }

    /// Whether the group has been on the processor for all the time it
    /// was enabled, so its counts were never shared out by turns.
    pub fn countedThroughout(counters: *const Counters) bool {
        var reading: GroupReading = undefined;
        if (!counters.readGroupWithTimes(&reading)) return false;
        return reading.time_enabled > 0 and reading.time_running >= reading.time_enabled;
    }

    /// Whether every recorded counter reads by `rdpmc` now.
    pub fn readableByRdpmc(counters: *const Counters) bool {
        if (!supported or !is_x86) return false;
        if (!counters.by_rdpmc) return false;
        for (counters.places[0..counters.recorded_count]) |place| {
            if (readByRdpmc(counters.pages[place].?) == null) return false;
        }
        return true;
    }

    fn close(counters: *Counters) void {
        if (!supported) return;
        const first_owned: usize = if (counters.leader_is_sampled) 1 else 0;
        for (counters.fds[first_owned..counters.joined], counters.pages[first_owned..counters.joined]) |fd, page| {
            if (page) |mapped| _ = linux.munmap(@ptrCast(mapped), std.heap.pageSize());
            closeDescriptor(fd);
        }
        counters.* = .{};
    }

    fn join(counters: *Counters, fd: i32, page: ?*const MmapPage, counter: Counter, recorded: bool) void {
        const place = counters.joined;
        counters.fds[place] = fd;
        counters.pages[place] = page;
        counters.joined += 1;
        if (!recorded) return;
        counters.recorded[counters.recorded_count] = counter;
        counters.places[counters.recorded_count] = place;
        counters.recorded_count += 1;
    }
};

/// The count of the event whose page is `page`, read on its own thread by
/// `rdpmc` under the page's sequence lock; null when the event is off the
/// processor or the kernel does not allow it.
inline fn readByRdpmc(page: *const MmapPage) ?u64 {
    const shared: *const volatile MmapPage = page;
    while (true) {
        const sequence = shared.lock;
        const index = shared.index;
        const offset = shared.offset;
        if (index == 0 or !shared.capabilities.user_rdpmc) return null;
        const width = shared.pcm_width;
        if (width == 0 or width > 64) return null;
        const shift: u6 = @intCast(64 - width);
        const raw: u64 = rdpmc(index - 1);
        const count: i64 = @as(i64, @bitCast(raw << shift)) >> shift;
        if (shared.lock == sequence) return @bitCast(offset +% count);
    }
}

inline fn rdpmc(counter: u32) u64 {
    var low: u32 = undefined;
    var high: u32 = undefined;
    asm volatile ("rdpmc"
        : [low] "={eax}" (low),
          [high] "={edx}" (high),
        : [counter] "{ecx}" (counter),
        : .{ .memory = true });
    return @as(u64, high) << 32 | low;
}

/// An event's count, and the nanoseconds it was enabled and on the
/// processor, as `read` gives them.
pub const CountReading = struct {
    counted: u64 = 0,
    time_enabled: u64 = 0,
    time_running: u64 = 0,
};

/// The precise loads of a run's threads, added as each closes.
pub const LoadsTally = struct {
    ran: bool = false,
    counted: bool = false,

    /// Counts one thread's precise loads into the tally.
    pub fn add(tally: *LoadsTally, reading: CountReading) void {
        tally.ran = tally.ran or reading.time_running > 0;
        tally.counted = tally.counted or reading.counted > 0;
    }

    /// Whether the events were on the processor and yet counted no load on
    /// any thread added. On a loaded machine the processor can count no load for
    /// seconds while the event is on it, so the run has none to sample.
    pub fn ranButCountedNone(tally: LoadsTally) bool {
        return tally.ran and !tally.counted;
    }
};

/// What failed of a thread's counters, sampling and precise loads.
pub const Refusals = struct {
    counters: ?Refusal = null,
    /// Each counter opens alone, and not in one group: the processor
    /// has too few counters for them all.
    counters_not_together: bool = false,
    sampling: ?Refusal = null,
    loads: ?Refusal = null,
};

/// The counters, the sampling of cycles and the precise loads of one
/// thread.
pub const ThreadEvents = struct {
    counters: Counters = .{},
    cycles: ?Stream = null,
    loads: ?Stream = null,

    /// Opens what `plan` asks for on the calling thread. With counters, the
    /// cycles sampled lead their group, which is pinned, so the counters
    /// share no counter by turns and need one fewer.
    pub fn open(plan: Plan, refusals: *Refusals) ThreadEvents {
        var events: ThreadEvents = .{};
        if (!supported) return events;
        const counting = !plan.counters.eql(.initEmpty());
        if (plan.sample_cycles and plan.frequency_hz > 0) {
            const sampled: Event = .{
                .type = type_hardware,
                .config = 0,
                .sample_period = plan.frequency_hz,
                .frequency = true,
                .sample_type = sample_tid | sample_time | sample_callchain,
                .read_format = if (counting) read_group | read_total_time_enabled | read_total_time_running else 0,
                .pinned = counting,
                .max_stack = plan.maxStack(),
            };
            switch (Stream.open(sampled, plan.ring_bytes)) {
                .stream => |stream| events.cycles = stream,
                .refused => |refusal| refusals.sampling = refusal,
            }
        }
        if (counting) {
            if (events.openCounters(plan.counters)) |failed| {
                events.counters.close();
                if (failed.opens_alone) refusals.counters_not_together = true else refusals.counters = failed.refusal;
            }
        }
        if (plan.loads) |load_event| {
            const loads: Event = .{
                .type = load_event.type,
                .config = load_event.config,
                .config1 = load_event.config1,
                .sample_period = plan.frequency_hz,
                .frequency = true,
                .sample_type = sample_tid | sample_time | sample_addr | sample_callchain | sample_weight | sample_data_source,
                .read_format = read_total_time_enabled | read_total_time_running,
                .precise_ip = 2,
                .max_stack = plan.maxStack(),
            };
            switch (Stream.open(loads, plan.ring_bytes)) {
                .stream => |stream| events.loads = stream,
                .refused => |refusal| refusals.loads = refusal,
            }
        }
        return events;
    }

    const CountersFailed = struct { refusal: Refusal, opens_alone: bool };

    fn openCounters(events: *ThreadEvents, wanted: std.EnumSet(Counter)) ?CountersFailed {
        const counters = &events.counters;
        counters.by_rdpmc = is_x86 and !hooks.read_counters_by_group;
        if (events.cycles) |*stream| {
            counters.leader_is_sampled = true;
            counters.join(stream.fd, stream.page(), .cycles, wanted.contains(.cycles));
        }
        for (std.enums.values(Counter)) |counter| {
            if (!wanted.contains(counter)) continue;
            if (counter == .cycles and counters.leader_is_sampled) continue;
            const leading = counters.joined == 0;
            const kind, const config = counterEvent(counter);
            const event: Event = .{ .type = kind, .config = config, .sample_period = 0, .sample_type = 0, .read_format = read_group | read_total_time_enabled | read_total_time_running, .pinned = leading };
            const fd = switch (openDescriptor(event, if (leading) -1 else counters.fds[0])) {
                .fd => |fd| fd,
                .refused => |refusal| return .{ .refusal = refusal, .opens_alone = !leading and opensAlone(event) },
            };
            const mapped = linux.mmap(null, std.heap.pageSize(), .{ .READ = true }, .{ .TYPE = .SHARED }, fd, 0);
            const page: ?*const MmapPage = if (linux.errno(mapped) == .SUCCESS) @ptrFromInt(mapped) else null;
            if (page == null) counters.by_rdpmc = false;
            counters.join(fd, page, counter, true);
        }
        return null;
    }

    fn opensAlone(event: Event) bool {
        var alone = event;
        alone.pinned = false;
        const fd = switch (openDescriptor(alone, -1)) {
            .fd => |fd| fd,
            .refused => return false,
        };
        closeDescriptor(fd);
        return true;
    }

    /// Whether the precise loads have been on the processor since they
    /// opened: beside a pinned group they get only the counters it leaves.
    pub fn loadsRan(events: *const ThreadEvents) bool {
        const reading = events.readLoads() orelse return false;
        return reading.time_running > 0;
    }

    /// The precise loads counted since they opened, and their times; null
    /// without them.
    pub fn readLoads(events: *const ThreadEvents) ?CountReading {
        const loads = &(events.loads orelse return null);
        return loads.readCountAndTimes();
    }

    pub fn closeCounters(events: *ThreadEvents) void {
        events.counters.close();
    }

    pub fn closeLoads(events: *ThreadEvents) void {
        if (events.loads) |*stream| stream.close();
        events.loads = null;
    }

    pub fn close(events: *ThreadEvents) void {
        events.counters.close();
        if (events.cycles) |*stream| stream.close();
        events.cycles = null;
        events.closeLoads();
    }
};

/// The PMU's `mem-loads` event with `latency_cycles` as its least
/// latency, from `/sys/bus/event_source/devices/cpu`; null where the PMU lists
/// none.
pub fn readLoadEvent(io: std.Io, latency_cycles: u16) ?LoadEvent {
    if (!supported) return null;
    const pmu = "/sys/bus/event_source/devices/cpu/";
    var type_contents: [16]u8 = undefined;
    const pmu_type = std.fmt.parseInt(u32, readTrimmed(io, pmu ++ "type", &type_contents) orelse return null, 10) catch return null;
    var event_contents: [128]u8 = undefined;
    const terms = readTrimmed(io, pmu ++ "events/mem-loads", &event_contents) orelse return null;
    var event: LoadEvent = .{ .type = pmu_type, .config = 0, .config1 = 0 };
    var latency_placed = false;
    var each_term = std.mem.tokenizeScalar(u8, terms, ',');
    while (each_term.next()) |term| {
        const equals = std.mem.indexOfScalar(u8, term, '=');
        const name = term[0 .. equals orelse term.len];
        const is_latency = std.mem.eql(u8, name, "ldlat");
        const value: u64 = if (is_latency) latency_cycles else if (equals) |at| parseNumber(term[at + 1 ..]) orelse return null else 1;
        var path_buffer: [128]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buffer, pmu ++ "format/{s}", .{name}) catch return null;
        var format_contents: [64]u8 = undefined;
        const field = readTrimmed(io, path, &format_contents) orelse return null;
        if (!placeBits(&event, field, value)) return null;
        if (is_latency) latency_placed = true;
    }
    return if (latency_placed) event else null;
}

fn parseNumber(text: []const u8) ?u64 {
    if (std.mem.startsWith(u8, text, "0x")) return std.fmt.parseInt(u64, text[2..], 16) catch null;
    return std.fmt.parseInt(u64, text, 10) catch null;
}

/// Puts `value`'s bits where a PMU's format file, such as `config:0-7` or
/// `config1:0-15`, says, the lowest first.
fn placeBits(event: *LoadEvent, field: []const u8, value: u64) bool {
    const colon = std.mem.indexOfScalar(u8, field, ':') orelse return false;
    const target: *u64 = if (std.mem.eql(u8, field[0..colon], "config")) &event.config else if (std.mem.eql(u8, field[0..colon], "config1")) &event.config1 else return false;
    var remaining = value;
    var ranges = std.mem.tokenizeScalar(u8, field[colon + 1 ..], ',');
    while (ranges.next()) |range| {
        const dash = std.mem.indexOfScalar(u8, range, '-');
        const low = std.fmt.parseInt(u6, range[0 .. dash orelse range.len], 10) catch return false;
        const high = if (dash) |at| std.fmt.parseInt(u6, range[at + 1 ..], 10) catch return false else low;
        if (high < low) return false;
        const width: u7 = @as(u7, high) - low + 1;
        const mask: u64 = if (width == 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(width)) - 1;
        target.* |= (remaining & mask) << low;
        remaining = if (width == 64) 0 else remaining >> @intCast(width);
    }
    return true;
}

fn readTrimmed(io: std.Io, path: []const u8, buffer: []u8) ?[]const u8 {
    const contents = std.Io.Dir.cwd().readFile(io, path, buffer) catch return null;
    return std.mem.trim(u8, contents, " \t\r\n");
}

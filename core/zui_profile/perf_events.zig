const std = @import("std");
const builtin = @import("builtin");

/// Whether this target has `perf_event_open`; everything else here is
/// compiled only when it does.
pub const supported = builtin.os.tag == .linux;

const linux = if (supported) std.os.linux else struct {};

/// What to open: a software or hardware event of the calling thread, in
/// user mode, sampled every `sample_period` occurrences into the stream's
/// ring, with the fields of `sample_type` (`PERF_SAMPLE_*`).
pub const Event = struct {
    type: u32,
    config: u64,
    sample_period: u64 = 1,
    sample_type: u64 = sample_tid | sample_time,
    /// Adds a record for each switch onto and off the processor.
    context_switch: bool = false,
    /// Samples in the kernel too, for call stacks taken where the kernel
    /// switched the thread out; its stacks keep only user frames.
    include_kernel: bool = false,
    max_stack: u16 = 0,
};

/// `PERF_TYPE_SOFTWARE`, the kernel's own events.
pub const type_software: u32 = 1;
/// `PERF_COUNT_SW_CONTEXT_SWITCHES`.
pub const software_context_switches: u64 = 3;
/// `PERF_SAMPLE_TID`, `PERF_SAMPLE_TIME` and `PERF_SAMPLE_CALLCHAIN`.
pub const sample_tid: u64 = 2;
pub const sample_time: u64 = 4;
pub const sample_callchain: u64 = 32;

/// The `PERF_RECORD_*` kinds a stream's reader handles.
pub const record_lost: u32 = 2;
pub const record_sample: u32 = 9;
pub const record_switch: u32 = 14;
/// `PERF_RECORD_MISC_SWITCH_OUT`: a switch record is the thread leaving
/// the processor, not coming back to it.
pub const misc_switch_out: u16 = 1 << 13;
/// Call-stack entries at or above it mark a context (kernel, user), not a
/// return address.
pub const context_marker_least: u64 = @bitCast(@as(i64, -4095));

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
        if (!supported) return .{ .refused = .{ .call = "perf_event_open", .errno = "unsupported" } };
        var attr: linux.perf_event_attr = .{
            .type = @enumFromInt(event.type),
            .config = event.config,
            .sample_period_or_freq = event.sample_period,
            .sample_type = event.sample_type,
            .clockid = .MONOTONIC,
            .sample_max_stack = event.max_stack,
        };
        attr.flags.exclude_kernel = !event.include_kernel;
        attr.flags.exclude_hv = true;
        attr.flags.exclude_callchain_kernel = true;
        attr.flags.sample_id_all = true;
        attr.flags.use_clockid = true;
        attr.flags.context_switch = event.context_switch;
        const opened = linux.perf_event_open(&attr, 0, -1, -1, linux.PERF.FLAG.FD_CLOEXEC);
        if (linux.errno(opened) != .SUCCESS) return .{ .refused = .{ .call = "perf_event_open", .errno = @tagName(linux.errno(opened)) } };
        const fd: i32 = @intCast(opened);
        const page_bytes = std.heap.pageSize();
        const data_size = @max(ring_bytes, page_bytes);
        const mapped = linux.mmap(null, page_bytes + data_size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
        if (linux.errno(mapped) != .SUCCESS) {
            _ = linux.close(fd);
            return .{ .refused = .{ .call = "mmap", .errno = @tagName(linux.errno(mapped)) } };
        }
        const mapping: [*]align(std.heap.page_size_min) u8 = @ptrFromInt(mapped);
        return .{ .stream = .{ .fd = fd, .mapping = mapping[0 .. page_bytes + data_size], .data_offset = page_bytes, .data_size = data_size } };
    }

    /// Unmaps the ring and closes the event.
    pub fn close(stream: *Stream) void {
        if (!supported) return;
        _ = linux.munmap(stream.mapping.ptr, stream.mapping.len);
        _ = linux.close(stream.fd);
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

const std = @import("std");
const format = @import("trace_format.zig");

pub const Counter = format.Counter;

/// None: each counter read by `rdpmc` adds about 32 ns to a zone, and a
/// processor counter left free samples the precise loads.
pub const default_counters: std.EnumSet(Counter) = .initEmpty();

/// The counters Intel's and AMD's processors count at once, for an
/// application that asks for them: a zone then costs about 170 ns by
/// `rdpmc` on an i9-10900K, against about 14 ns without.
///
/// ```zig
/// pub const profile: zui_profile.Config = .{ .counters = zui_profile.suggested_counters };
/// ```
pub const suggested_counters: std.EnumSet(Counter) = .initMany(&.{ .cycles, .instructions, .l1d_read_misses, .llc_misses, .branch_misses });

/// A run's capacities and what it reads. Every capacity is fixed at `init`.
pub const Config = struct {
    /// The application's name, in the trace and both reports.
    name: []const u8 = "",
    /// The application's commit; empty is reported as unknown.
    commit: []const u8 = "",
    /// Threads that may record; 1 to 1024.
    max_threads: u16 = 16,
    /// 16-byte records in each thread's ring; a power of two, 64 to 1 << 24.
    records_per_ring: u32 = 1 << 16,
    /// Records the writer copies at once; a power of two, at most `records_per_ring`.
    chunk_records: u32 = 1 << 12,
    writer_interval_ns: u64 = 10 * std.time.ns_per_ms,
    /// The application's zones, marks and regions; 1 to 60000.
    max_zones: u16 = 4096,
    /// `Io`s wrapped by `Io(inner)`; 0 wraps none.
    max_wrapped_ios: u8 = 4,
    /// Return addresses kept with each wait; 0 to 32.
    wait_frames: u8 = 8,
    /// Tasks started by `async` or `concurrent` and not yet awaited
    /// whose ids an await can find; 1 to 65535.
    max_pending_tasks: u16 = 1024,
    /// Loaded executables and libraries named in the trace; 1 to 4096.
    max_modules: u16 = 256,
    /// Labelled ranges of memory; 0 to 4096.
    max_regions: u16 = 256,
    /// None by default; `suggested_counters` reads five.
    counters: std.EnumSet(Counter) = default_counters,
    sampling: Sampling = .{},
    /// The display's frame interval, until the frame clock gives it.
    frame_interval_ns: u64 = 16_666_667,
};

pub const Sampling = struct {
    /// Samples a second of each thread's cycles; 0 samples none.
    frequency_hz: u32 = 1000,
    /// Return addresses kept with each sample; 1 to 127.
    stack_depth: u8 = 64,
    /// The kernel's ring for each thread; a power of two of at least 4096.
    bytes_per_thread: u32 = 256 * 1024,
    /// Where the processor can, the loads that miss.
    precise_loads: bool = true,
    /// The least latency a sampled load has.
    load_latency_cycles: u16 = 30,
};

/// Where `init` writes the trace.
pub const Output = union(enum) {
    /// A file created through the `Io`, relative to its working directory.
    path: []const u8,
    /// Where the `Io` has no files, as in a browser.
    writer: *std.Io.Writer,
};

pub const InitError = error{ AlreadyRunning, OutputUnavailable } || std.mem.Allocator.Error;

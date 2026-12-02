const std = @import("std");

/// The version of `report.json` the viewer reads.
pub const schema_version = 2;

pub const SourceLocation = struct {
    function: []const u8 = "",
    file: ?[]const u8 = null,
    line: ?u32 = null,
};

/// The parts of `zui-profile report`'s `report.json` the viewer shows;
/// fields it does not show are skipped.
pub const Report = struct {
    schema: u32,
    run: Run,
    collector: Collector,
    findings: []const Finding = &.{},
    frames: Frames,
    zones: []const Zone = &.{},
    functions: []const Function = &.{},
    io: Io = .{},
    waits: []const Wait = &.{},
    limits: []const Limit = &.{},
};

pub const Run = struct {
    trace: []const u8 = "",
    application: []const u8 = "",
    application_source: ?[]const u8 = null,
    commit: ?[]const u8 = null,
    commit_source: ?[]const u8 = null,
    build_mode: ?[]const u8 = null,
    target: []const u8 = "",
    os: []const u8 = "",
    duration_ms: ?f64 = null,
    machine: Machine = .{},
    steady: bool = false,
    unsteady_reasons: []const []const u8 = &.{},
    missing: []const Missing = &.{},
    complete: bool = true,
};

pub const Machine = struct {
    cpu: ?[]const u8 = null,
};

pub const Missing = struct {
    capability: []const u8 = "",
    reason: []const u8 = "",
};

pub const Collector = struct {
    clock: []const u8 = "",
    zone_cost_ns: f64 = 0,
    zone_cost_with_counters_ns: ?f64 = null,
};

pub const Finding = struct {
    id: []const u8 = "",
    kind: []const u8 = "",
    rank: u32 = 0,
    title: []const u8 = "",
    cost: Cost = .{},
    location: SourceLocation = .{},
    frames: []const u32 = &.{},
    frames_count: u32 = 0,
};

pub const Cost = struct {
    ui_thread_ms: f64 = 0,
    per_occurrence_ms: f64 = 0,
    occurrences: u64 = 0,
    frames_missed: u32 = 0,
    saving_estimate_ms: f64 = 0,
};

pub const Frames = struct {
    count: u32 = 0,
    display_interval_ms: f64 = 16.667,
    median_ms: ?f64 = null,
    p95_ms: ?f64 = null,
    p99_ms: ?f64 = null,
    max_ms: ?f64 = null,
    missed: u32 = 0,
};

pub const Zone = struct {
    name: []const u8 = "",
    kind: []const u8 = "",
    thread: []const u8 = "",
    location: SourceLocation = .{},
    count: u64 = 0,
    total_ms: f64 = 0,
    self_ms: f64 = 0,
    median_us: f64 = 0,
    p95_us: f64 = 0,
    max_us: f64 = 0,
    llc_misses_per_kilo_instruction: ?f64 = null,
    l1d_misses_per_kilo_instruction: ?f64 = null,

    /// Misses per thousand instructions, the last level's where counted and
    /// the first's otherwise; null without counters.
    pub fn misses(zone: Zone) ?f64 {
        return zone.llc_misses_per_kilo_instruction orelse zone.l1d_misses_per_kilo_instruction;
    }
};

pub const Function = struct {
    location: SourceLocation = .{},
    samples: u64 = 0,
    share: f64 = 0,
    self_share: f64 = 0,
    count: ?u64 = null,
};

pub const Io = struct {
    operations: []const Operation = &.{},
};

pub const Operation = struct {
    kind: []const u8 = "",
    count: u64 = 0,
    bytes: u64 = 0,
    total_ms: f64 = 0,
    max_ms: f64 = 0,
};

pub const Wait = struct {
    location: SourceLocation = .{},
    thread: []const u8 = "",
    count: u64 = 0,
    total_ms: f64 = 0,
    max_ms: f64 = 0,
    frames: []const u32 = &.{},
    waited_for: ?[]const u8 = null,
};

pub const Limit = struct {
    name: []const u8 = "",
    owner: []const u8 = "",
    value: u64 = 0,
    high_water: u64 = 0,
    frame: ?u32 = null,
    dropped: u64 = 0,

    /// The high-water mark as a share of the value; 0 for a value of 0.
    pub fn used(limit: Limit) f64 {
        if (limit.value == 0) return 0;
        return @as(f64, @floatFromInt(limit.high_water)) / @as(f64, @floatFromInt(limit.value));
    }
};

pub const ParseError = error{ NotAReport, UnknownSchema } || std.mem.Allocator.Error;

/// Reads `bytes`, a `report.json`, into `arena`, which the report keeps
/// pointing into; refuses a schema other than `schema_version`.
pub fn parse(arena: std.mem.Allocator, bytes: []const u8) ParseError!Report {
    const Versioned = struct { schema: u32 };
    const versioned = std.json.parseFromSliceLeaky(Versioned, arena, bytes, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.NotAReport,
    };
    if (versioned.schema != schema_version) return error.UnknownSchema;
    return std.json.parseFromSliceLeaky(Report, arena, bytes, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.NotAReport,
    };
}

pub const version = 2;

pub const SourceLocation = struct {
    function: []const u8,
    file: ?[]const u8 = null,
    line: ?u32 = null,
};

pub const Report = struct {
    schema: u32 = version,
    run: Run,
    collector: Collector,
    findings: []const Finding,
    frames: Frames,
    zones: []const Zone,
    functions: []const Function,
    io: Io,
    waits: []const Wait,
    cache: Cache,
    limits: []const Limit,
    startup: ?Unfilled = null,
    closing: ?Unfilled = null,
    steps: ?Unfilled = null,
};

/// A part a later item fills; `null` until then.
pub const Unfilled = struct {};

pub const Run = struct {
    trace: []const u8,
    trace_format: u16,
    application: []const u8,
    /// Where `application` came from, or, when it is empty, why.
    application_source: ?[]const u8,
    commit: ?[]const u8,
    /// Where `commit` came from, or, when it is null, why.
    commit_source: ?[]const u8,
    build_mode: ?[]const u8,
    target: []const u8,
    os: []const u8,
    started: ?[]const u8,
    duration_ms: ?f64,
    machine: Machine,
    state: State,
    steady: bool,
    unsteady_reasons: []const []const u8,
    capabilities: []const []const u8,
    counters_read_by: ?[]const u8,
    missing: []const Missing,
    complete: bool,
    threads: []const Thread,
};

pub const Machine = struct {
    cpu: ?[]const u8,
    logical_cores: ?u16,
    physical_cores: ?u16,
    cache_line_bytes: ?u32,
    l1d_bytes: ?u32,
    l2_bytes: ?u32,
    llc_bytes: ?u32,
};

pub const State = struct {
    turbo: ?[]const u8,
    governor: ?[]const u8,
    power_plan: ?[]const u8,
    processor_cap_percent: ?u8,
    boost_mode: ?u8,
    power_source: ?[]const u8,
    thermal_throttling_events: ?u64,
};

pub const Missing = struct {
    capability: []const u8,
    reason: []const u8,
};

pub const Thread = struct {
    index: u16,
    os_id: ?u64,
    role: []const u8,
    records: u64,
    dropped: u64,
};

pub const Collector = struct {
    clock: []const u8,
    ticks_per_second: ?f64,
    calibration_drift_ppm: ?f64 = null,
    zone_cost_ns: f64,
    zone_cost_with_counters_ns: ?f64,
    subtracted: bool,
    dropped: Dropped,
};

pub const Dropped = struct {
    records: u64,
    threads: u64,
    zones: u64,
    ios: u64,
    samples: u64,
};

pub const FindingKind = enum {
    slow_zone,
    hot_function,
    ui_thread_wait,
    serial_io,
    cache_misses,
    limit_near,
    limit_exceeded,
    collector_dropped,
};

pub const Finding = struct {
    id: []const u8,
    kind: FindingKind,
    rank: u32,
    title: []const u8,
    cost: Cost,
    location: SourceLocation,
    frames: []const u32,
    frames_count: u32,
    evidence: Evidence,
};

pub const Cost = struct {
    ui_thread_ms: f64,
    per_occurrence_ms: f64,
    occurrences: u64,
    frames_missed: u32,
    saving_estimate_ms: f64,
};

pub const Evidence = struct {
    zone: ?[]const u8 = null,
    io: ?[]const u8 = null,
    bytes: ?u64 = null,
    stack: ?[]const SourceLocation = null,
    counters: ?Counters = null,
    region: ?[]const u8 = null,
};

pub const Counters = struct {
    ipc: ?f64,
    l1d_misses_per_kilo_instruction: ?f64,
    llc_misses_per_kilo_instruction: ?f64,
    branch_misses_per_kilo_instruction: ?f64,
};

pub const Frames = struct {
    count: u32,
    display_interval_ms: f64,
    median_ms: ?f64,
    p95_ms: ?f64,
    p99_ms: ?f64,
    max_ms: ?f64,
    missed: u32,
    slowest: []const FrameTime,
};

pub const FrameTime = struct {
    frame: u32,
    ms: f64,
};

pub const ZoneKind = enum { core, application, io };

pub const Zone = struct {
    name: []const u8,
    kind: ZoneKind,
    thread: []const u8,
    location: SourceLocation,
    count: u64,
    total_ms: f64,
    self_ms: f64,
    median_us: f64,
    p95_us: f64,
    max_us: f64,
    ipc: ?f64,
    l1d_misses_per_kilo_instruction: ?f64,
    llc_misses_per_kilo_instruction: ?f64,
    branch_misses_per_kilo_instruction: ?f64,
};

pub const Function = struct {
    location: SourceLocation,
    samples: u64,
    share: f64,
    self_share: f64,
    count: ?u64,
    callers: []const Caller,
    hot_path: bool,
    simd_candidate: bool,
};

pub const Caller = struct {
    function: []const u8,
    share: f64,
};

pub const Io = struct {
    operations: []const Operation,
    could_overlap: []const Overlap,
};

pub const Operation = struct {
    kind: []const u8,
    count: u64,
    bytes: u64,
    total_ms: f64,
    max_ms: f64,
};

pub const Overlap = struct {
    first: SourceLocation,
    second: SourceLocation,
    saving_estimate_ms: f64,
};

pub const Wait = struct {
    location: SourceLocation,
    thread: []const u8,
    count: u64,
    total_ms: f64,
    max_ms: f64,
    frames: []const u32,
    waited_for: ?[]const u8,
};

pub const Cache = struct {
    loads_sampled: u64,
    misses_by_target: []const Target,
};

pub const TargetKind = enum { region, global, unlabelled };

pub const Target = struct {
    name: []const u8,
    kind: TargetKind,
    location: ?SourceLocation,
    samples: u64,
    mean_latency_cycles: f64,
};

pub const Limit = struct {
    name: []const u8,
    owner: []const u8,
    value: u64,
    high_water: u64,
    frame: ?u32,
    dropped: u64,
};

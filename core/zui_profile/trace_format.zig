//! The raw trace `zui_profile` writes and `zui-profile` reads: a 16-byte
//! header, then sections, every integer little-endian on every target.
//!
//! ```zig
//! var reader = try format.open(bytes);
//! while (reader.next()) |section| switch (section.known() orelse continue) {
//!     .chunk => {
//!         const chunk = format.Chunk.parse(section.payload) orelse continue;
//!         for (0..chunk.count) |index| inspect(chunk.record(index));
//!     },
//!     else => {},
//! };
//! ```

const std = @import("std");

pub const magic = "ZUIPROF\n".*;
pub const version: u16 = 1;
pub const oldest_readable_version: u16 = 1;

pub const Header = extern struct {
    magic: [8]u8 = magic,
    version: u16 = version,
    zeros: [6]u8 = @splat(0),
};

pub const SectionHeader = extern struct {
    tag: [4]u8,
    zero: u32 = 0,
    length: u64,
};

comptime {
    std.debug.assert(@sizeOf(Header) == 16);
    std.debug.assert(@sizeOf(SectionHeader) == 16);
    std.debug.assert(@sizeOf(Record) == 16);
}

pub const Tag = enum {
    run,
    machine,
    capabilities,
    calibration_at_init,
    cost,
    modules,
    thread,
    chunk,
    samples,
    zone_table,
    calibration_at_deinit,
    limits,
    end,

    pub fn bytes(tag: Tag) [4]u8 {
        return switch (tag) {
            .run => "RUN ".*,
            .machine => "MACH".*,
            .capabilities => "CAPS".*,
            .calibration_at_init => "CAL0".*,
            .cost => "COST".*,
            .modules => "MODS".*,
            .thread => "THRD".*,
            .chunk => "CHNK".*,
            .samples => "SAMP".*,
            .zone_table => "ZONE".*,
            .calibration_at_deinit => "CAL1".*,
            .limits => "LIMS".*,
            .end => "END ".*,
        };
    }

    pub fn of(tag_bytes: [4]u8) ?Tag {
        for (std.enums.values(Tag)) |tag| {
            if (std.mem.eql(u8, &tag.bytes(), &tag_bytes)) return tag;
        }
        return null;
    }
};

pub const Kind = enum(u8) {
    begin = 0,
    end = 1,
    mark = 2,
    /// A counter read at the `begin` or `end` it follows, with the other
    /// counters read there: its number in `detail`, its low half in
    /// `value`.
    counter = 3,
    /// The high half of the `counter` after it, written when it changed
    /// since the thread's last; after a `gap`, written again.
    counter_high = 4,
    io_begin = 5,
    io_end = 6,
    spawn = 7,
    task_begin = 8,
    task_end = 9,
    await_begin = 10,
    await_end = 11,
    address = 12,
    region = 13,
    usage = 14,
    gap = 15,
    _,
};

/// For `address` and `region` records, `ticks` holds an address.
pub const Record = extern struct {
    ticks: u64,
    zone: u16,
    kind: Kind,
    detail: u8 = 0,
    value: u32 = 0,
};

pub const region_start: u8 = 0;
pub const region_end: u8 = 1;

/// An `io_end` record's `detail`.
pub const IoOutcome = enum(u8) { done = 0, failed = 1, canceled = 2, _ };

pub const ClockSource = enum(u8) { rdtsc = 0, cntvct_el0 = 1, monotonic = 2 };

pub const BuildMode = enum(u8) {
    debug = 0,
    release_safe = 1,
    release_fast = 2,
    release_small = 3,

    pub fn of(mode: std.builtin.OptimizeMode) BuildMode {
        return switch (mode) {
            .Debug => .debug,
            .ReleaseSafe => .release_safe,
            .ReleaseFast => .release_fast,
            .ReleaseSmall => .release_small,
        };
    }
};

pub const ZoneKind = enum(u8) {
    core = 0,
    collector = 1,
    io = 2,
    application_zone = 3,
    mark = 4,
    region = 5,
    limit = 6,
    _,
};

/// The bits of `CAPS`'s set, which say what the run had.
pub const Capability = enum(u5) {
    timestamp_counter = 0,
    writer = 1,
    counters = 2,
    sampling = 3,
    call_stacks = 4,
    scheduler_switches = 5,
    precise_loads = 6,
    machine_state = 7,
    io_wrapped = 8,
    debug_information = 9,
};

pub const CounterReading = enum(u8) { none = 0, rdpmc = 1, group_read = 2 };

/// A hardware counter, by the number a `counter` record's `detail` holds.
pub const Counter = enum(u8) {
    cycles = 0,
    instructions = 1,
    l1d_reads = 2,
    l1d_read_misses = 3,
    llc_references = 4,
    llc_misses = 5,
    branch_misses = 6,
};

pub const Turbo = enum(u8) { off = 0, on = 1, unknown = 2 };
pub const PowerSource = enum(u8) { mains = 0, battery = 1, unknown = 2 };

/// A capacity's row in `LIMS`, in the order `RUN` lists the capacities.
pub const CapacityRow = enum(u16) {
    max_threads = 0,
    records_per_ring = 1,
    max_zones = 2,
    max_wrapped_ios = 3,
    wait_frames = 4,
    max_modules = 5,
    max_regions = 6,
    sampling_bytes_per_thread = 7,
    sampling_stack_depth = 8,
    max_pending_tasks = 9,
};

/// The capacities `RUN` lists, each a `u32`, and `LIMS` reports.
pub const capacity_count = std.meta.fields(CapacityRow).len;

/// A `LIMS` row's ring index when the row covers the whole run.
pub const whole_run: u16 = 0xFFFF;

pub const unknown_u8: u8 = 255;
pub const unknown_throttle_events: u64 = std.math.maxInt(u64);

pub const OpenError = error{ NotATrace, UnknownVersion };

/// Reads a trace's sections in order, stopping at its end or at the first
/// section the bytes hold only part of.
pub const Reader = struct {
    bytes: []const u8,
    position: usize,
    version: u16,

    pub fn next(reader: *Reader) ?Section {
        if (reader.bytes.len - reader.position < @sizeOf(SectionHeader)) return null;
        var payload_reader: Payload = .{ .bytes = reader.bytes[reader.position..] };
        const tag = payload_reader.bytesOf(4).?[0..4].*;
        _ = payload_reader.int(u32);
        const length = payload_reader.int(u64).?;
        const start = reader.position + @sizeOf(SectionHeader);
        if (length > reader.bytes.len - start) return null;
        const padded = std.mem.alignForward(u64, length, 8);
        reader.position = @intCast(@min(reader.bytes.len, start + padded));
        return .{ .tag = tag, .payload = reader.bytes[start..][0..@intCast(length)] };
    }
};

pub const Section = struct {
    tag: [4]u8,
    payload: []const u8,

    /// Null for a tag this reader does not know, which it skips.
    pub fn known(section: Section) ?Tag {
        return Tag.of(section.tag);
    }
};

pub fn open(bytes: []const u8) OpenError!Reader {
    if (bytes.len < @sizeOf(Header) or !std.mem.eql(u8, bytes[0..8], &magic)) return error.NotATrace;
    const found = std.mem.readInt(u16, bytes[8..10], .little);
    if (found < oldest_readable_version or found > version) return error.UnknownVersion;
    return .{ .bytes = bytes, .position = @sizeOf(Header), .version = found };
}

/// The message a reader refuses `bytes`, the trace named `file_name`, with.
pub fn writeRefusal(writer: *std.Io.Writer, file_name: []const u8, bytes: []const u8, refused: OpenError) std.Io.Writer.Error!void {
    switch (refused) {
        error.NotATrace => try writer.print("zui-profile: {s} is not a zui_profile trace", .{file_name}),
        error.UnknownVersion => try writer.print("zui-profile: {s} is format version {d}; this zui-profile reads versions {d} to {d}", .{
            file_name,
            std.mem.readInt(u16, bytes[8..10], .little),
            oldest_readable_version,
            version,
        }),
    }
}

/// Reads a section's payload front to back; each read is null once the
/// payload runs out.
pub const Payload = struct {
    bytes: []const u8,
    position: usize = 0,

    pub fn int(payload: *Payload, comptime T: type) ?T {
        const taken = payload.bytesOf(@sizeOf(T)) orelse return null;
        return std.mem.readInt(T, taken[0..@sizeOf(T)], .little);
    }

    pub fn string(payload: *Payload) ?[]const u8 {
        const length = payload.int(u16) orelse return null;
        return payload.bytesOf(length);
    }

    pub fn bytesOf(payload: *Payload, count: usize) ?[]const u8 {
        if (payload.bytes.len - payload.position < count) return null;
        defer payload.position += count;
        return payload.bytes[payload.position..][0..count];
    }

    pub fn record(payload: *Payload) ?Record {
        const taken = payload.bytesOf(@sizeOf(Record)) orelse return null;
        return recordFrom(taken[0..@sizeOf(Record)]);
    }
};

fn recordFrom(bytes: *const [16]u8) Record {
    return .{
        .ticks = std.mem.readInt(u64, bytes[0..8], .little),
        .zone = std.mem.readInt(u16, bytes[8..10], .little),
        .kind = @enumFromInt(bytes[10]),
        .detail = bytes[11],
        .value = std.mem.readInt(u32, bytes[12..16], .little),
    };
}

/// A `CHNK`: one ring's records, copied in order.
pub const Chunk = struct {
    ring: u16,
    count: u32,
    records: []const u8,

    pub fn parse(payload_bytes: []const u8) ?Chunk {
        var payload: Payload = .{ .bytes = payload_bytes };
        const ring = payload.int(u16) orelse return null;
        _ = payload.int(u16) orelse return null;
        const count = payload.int(u32) orelse return null;
        const records = payload.bytesOf(@as(usize, count) * @sizeOf(Record)) orelse return null;
        return .{ .ring = ring, .count = count, .records = records };
    }

    pub fn record(chunk: Chunk, index: usize) Record {
        return recordFrom(chunk.records[index * @sizeOf(Record) ..][0..@sizeOf(Record)]);
    }
};

/// What a sample in `SAMP` is.
pub const SampleKind = enum(u8) {
    cycles = 0,
    switched_out = 1,
    switched_in = 2,
    load = 3,
    _,
};

/// One sample of `SAMP`, its return addresses read with `address`.
pub const Sample = struct {
    ticks: u64,
    kind: SampleKind,
    depth: u8,
    weight: u32,
    address: u64,
    data_source: u64,
    addresses: []const u8,

    /// The bytes a sample of `depth` return addresses takes.
    pub fn length(depth: u8) u64 {
        return 8 + 1 + 1 + 2 + 4 + 8 + 8 + @as(u64, depth) * 8;
    }

    /// The `index`th return address, the first the sampled instruction.
    pub fn returnAddress(sample: Sample, index: usize) u64 {
        return std.mem.readInt(u64, sample.addresses[index * 8 ..][0..8], .little);
    }

    /// Writes the sample's fixed part; its `depth` return addresses follow.
    pub fn writeHead(sample: Sample, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeInt(u64, sample.ticks, .little);
        try writer.writeByte(@intFromEnum(sample.kind));
        try writer.writeByte(sample.depth);
        try writer.writeInt(u16, 0, .little);
        try writer.writeInt(u32, sample.weight, .little);
        try writer.writeInt(u64, sample.address, .little);
        try writer.writeInt(u64, sample.data_source, .little);
    }
};

/// A `SAMP`: one ring's samples, in the order the kernel wrote them.
pub const Samples = struct {
    ring: u16,
    count: u32,
    payload: Payload,
    read: u32 = 0,

    pub fn parse(payload_bytes: []const u8) ?Samples {
        var payload: Payload = .{ .bytes = payload_bytes };
        const ring = payload.int(u16) orelse return null;
        _ = payload.int(u16) orelse return null;
        const count = payload.int(u32) orelse return null;
        return .{ .ring = ring, .count = count, .payload = payload };
    }

    pub fn next(samples: *Samples) ?Sample {
        if (samples.read == samples.count) return null;
        samples.read += 1;
        const payload = &samples.payload;
        const ticks = payload.int(u64) orelse return null;
        const kind: SampleKind = @enumFromInt(payload.int(u8) orelse return null);
        const depth = payload.int(u8) orelse return null;
        _ = payload.int(u16) orelse return null;
        return .{
            .ticks = ticks,
            .kind = kind,
            .depth = depth,
            .weight = payload.int(u32) orelse return null,
            .address = payload.int(u64) orelse return null,
            .data_source = payload.int(u64) orelse return null,
            .addresses = payload.bytesOf(@as(usize, depth) * 8) orelse return null,
        };
    }
};

/// Writes a `SAMP` section's header and the start of its payload, for
/// `count` samples whose bytes, by `Sample.length`, sum to `samples_length`.
pub fn writeSamplesHeader(writer: *std.Io.Writer, ring: u16, count: u32, samples_length: u64) std.Io.Writer.Error!void {
    try writeSectionHeader(writer, .samples, 8 + samples_length);
    try writer.writeInt(u16, ring, .little);
    try writer.writeInt(u16, 0, .little);
    try writer.writeInt(u32, count, .little);
}

/// A `THRD`: a ring the writer first saw claimed, and its thread.
pub const Thread = struct {
    ring: u16,
    os_id: u64,

    pub fn parse(payload_bytes: []const u8) ?Thread {
        var payload: Payload = .{ .bytes = payload_bytes };
        return .{ .ring = payload.int(u16) orelse return null, .os_id = payload.int(u64) orelse return null };
    }
};

/// One module of `MODS`: an executable or library loaded. Its base is the
/// lowest address its file is mapped at, where the file's first page is,
/// and its size reaches the end of its last mapping.
pub const Module = struct {
    base: u64,
    size: u64,
    build_id: []const u8,
    path: []const u8,

    pub fn length(module: Module) u64 {
        return 8 + 8 + 1 + @as(u64, @min(module.build_id.len, std.math.maxInt(u8))) + stringLength(module.path);
    }

    pub fn write(module: Module, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const build_id = module.build_id[0..@min(module.build_id.len, std.math.maxInt(u8))];
        try writer.writeInt(u64, module.base, .little);
        try writer.writeInt(u64, module.size, .little);
        try writer.writeByte(@intCast(build_id.len));
        try writer.writeAll(build_id);
        try writeString(writer, module.path);
    }

    /// Whether `address` falls in the module's mappings.
    pub fn holds(module: Module, address: u64) bool {
        return address >= module.base and address - module.base < module.size;
    }
};

/// Iterates the modules of a `MODS` section.
pub const Modules = struct {
    payload: Payload,

    pub fn parse(payload_bytes: []const u8) Modules {
        return .{ .payload = .{ .bytes = payload_bytes } };
    }

    pub fn next(modules: *Modules) ?Module {
        const payload = &modules.payload;
        const base = payload.int(u64) orelse return null;
        const size = payload.int(u64) orelse return null;
        const build_id_length = payload.int(u8) orelse return null;
        return .{
            .base = base,
            .size = size,
            .build_id = payload.bytesOf(build_id_length) orelse return null,
            .path = payload.string() orelse return null,
        };
    }
};

/// One entry of the `ZONE` table.
pub const ZoneEntry = struct {
    id: u16,
    kind: ZoneKind,
    line: u32,
    column: u32,
    calls: u64,
    /// A limit's value in the context's `Config.limits`; 0 for the rest.
    value: u64,
    name: []const u8,
    file: []const u8,
    module: []const u8,
};

/// Iterates the entries of a `ZONE` section.
pub const ZoneTable = struct {
    payload: Payload,
    count: u16,
    read: u16 = 0,

    pub fn parse(payload_bytes: []const u8) ?ZoneTable {
        var payload: Payload = .{ .bytes = payload_bytes };
        const count = payload.int(u16) orelse return null;
        return .{ .payload = payload, .count = count };
    }

    pub fn next(table: *ZoneTable) ?ZoneEntry {
        if (table.read == table.count) return null;
        table.read += 1;
        const payload = &table.payload;
        const id = payload.int(u16) orelse return null;
        const kind: ZoneKind = @enumFromInt(payload.int(u8) orelse return null);
        _ = payload.int(u8) orelse return null;
        return .{
            .id = id,
            .kind = kind,
            .line = payload.int(u32) orelse return null,
            .column = payload.int(u32) orelse return null,
            .calls = payload.int(u64) orelse return null,
            .value = payload.int(u64) orelse return null,
            .name = payload.string() orelse return null,
            .file = payload.string() orelse return null,
            .module = payload.string() orelse return null,
        };
    }
};

/// One row of `LIMS`.
pub const LimitRow = struct {
    row: CapacityRow,
    ring: u16,
    value: u64,
    high_water: u64,
    dropped: u64,
};

pub const LimitRows = struct {
    payload: Payload,

    pub fn parse(payload_bytes: []const u8) LimitRows {
        return .{ .payload = .{ .bytes = payload_bytes } };
    }

    pub fn next(rows: *LimitRows) ?LimitRow {
        const payload = &rows.payload;
        return .{
            .row = @enumFromInt(payload.int(u16) orelse return null),
            .ring = payload.int(u16) orelse return null,
            .value = payload.int(u64) orelse return null,
            .high_water = payload.int(u64) orelse return null,
            .dropped = payload.int(u64) orelse return null,
        };
    }
};

/// What `RUN` says of the run.
pub const RunInfo = struct {
    wall_clock_ns: i64,
    process_id: u32,
    created_ns: u64,
    build_mode: ?BuildMode,
    clock: ?ClockSource,
    capacities: [capacity_count]u32,
    name: []const u8,
    commit: []const u8,
    target: []const u8,
    operating_system: []const u8,
    executable_path: []const u8,
    /// Where the name came from, or why it is empty; empty in a trace
    /// written before `RUN ` said.
    name_source: []const u8,
    /// Where the commit came from, or why it is empty; empty in a trace
    /// written before `RUN ` said.
    commit_source: []const u8,

    pub fn parse(payload_bytes: []const u8) ?RunInfo {
        var payload: Payload = .{ .bytes = payload_bytes };
        var info: RunInfo = undefined;
        info.wall_clock_ns = payload.int(i64) orelse return null;
        info.process_id = payload.int(u32) orelse return null;
        info.created_ns = payload.int(u64) orelse return null;
        info.build_mode = std.enums.fromInt(BuildMode, payload.int(u8) orelse return null);
        info.clock = std.enums.fromInt(ClockSource, payload.int(u8) orelse return null);
        for (&info.capacities) |*value| value.* = payload.int(u32) orelse return null;
        info.name = payload.string() orelse return null;
        info.commit = payload.string() orelse return null;
        info.target = payload.string() orelse return null;
        info.operating_system = payload.string() orelse return null;
        info.executable_path = payload.string() orelse return null;
        info.name_source = payload.string() orelse "";
        info.commit_source = payload.string() orelse "";
        return info;
    }

    pub fn capacity(info: RunInfo, row: CapacityRow) u32 {
        return info.capacities[@intFromEnum(row)];
    }
};

/// What `MACH` says of the machine; a field at its unknown value was not
/// read.
pub const MachineInfo = struct {
    model: []const u8,
    logical_cores: u16,
    physical_cores: u16,
    cache_line_bytes: u32,
    l1d_bytes: u32,
    l2_bytes: u32,
    last_level_bytes: u32,
    turbo: Turbo,
    governor: []const u8,
    power_plan: []const u8,
    cap_percent: u8,
    boost_mode: u8,
    power_source: PowerSource,
    throttle_events: u64,

    pub fn parse(payload_bytes: []const u8) ?MachineInfo {
        var payload: Payload = .{ .bytes = payload_bytes };
        var info: MachineInfo = undefined;
        info.model = payload.string() orelse return null;
        info.logical_cores = payload.int(u16) orelse return null;
        info.physical_cores = payload.int(u16) orelse return null;
        info.cache_line_bytes = payload.int(u32) orelse return null;
        info.l1d_bytes = payload.int(u32) orelse return null;
        info.l2_bytes = payload.int(u32) orelse return null;
        info.last_level_bytes = payload.int(u32) orelse return null;
        info.turbo = std.enums.fromInt(Turbo, payload.int(u8) orelse return null) orelse .unknown;
        info.governor = payload.string() orelse return null;
        info.power_plan = payload.string() orelse return null;
        info.cap_percent = payload.int(u8) orelse return null;
        info.boost_mode = payload.int(u8) orelse return null;
        info.power_source = std.enums.fromInt(PowerSource, payload.int(u8) orelse return null) orelse .unknown;
        info.throttle_events = payload.int(u64) orelse return null;
        return info;
    }
};

/// A capability the run lacked, and why.
pub const Lacking = struct {
    capability: ?Capability,
    reason: []const u8,
};

/// What `CAPS` says the run had, and the reason for each it lacked.
pub const Capabilities = struct {
    had: u32,
    counters_read_by: CounterReading,
    lacking: Payload,

    pub fn parse(payload_bytes: []const u8) ?Capabilities {
        var payload: Payload = .{ .bytes = payload_bytes };
        const had = payload.int(u32) orelse return null;
        const read_by = std.enums.fromInt(CounterReading, payload.int(u8) orelse return null) orelse .none;
        return .{ .had = had, .counters_read_by = read_by, .lacking = payload };
    }

    pub fn has(capabilities: Capabilities, capability: Capability) bool {
        return capabilities.had & (@as(u32, 1) << @intFromEnum(capability)) != 0;
    }

    pub fn nextLacking(capabilities: *Capabilities) ?Lacking {
        const bit = capabilities.lacking.int(u8) orelse return null;
        const reason = capabilities.lacking.string() orelse return null;
        return .{ .capability = if (bit < 32) std.enums.fromInt(Capability, @as(u5, @intCast(bit))) else null, .reason = reason };
    }
};

/// One half of `COST`: the ticks of each batch of empty zones.
pub const CostBatches = struct {
    zones_per_batch: u16,
    ticks: []const u8,

    pub fn count(batches: CostBatches) usize {
        return batches.ticks.len / 8;
    }

    pub fn batch(batches: CostBatches, index: usize) u64 {
        return std.mem.readInt(u64, batches.ticks[index * 8 ..][0..8], .little);
    }

    fn parse(payload: *Payload) ?CostBatches {
        const count_of_batches = payload.int(u16) orelse return null;
        const zones_per_batch = payload.int(u16) orelse return null;
        return .{ .zones_per_batch = zones_per_batch, .ticks = payload.bytesOf(@as(usize, count_of_batches) * 8) orelse return null };
    }
};

/// `COST`: the batches timed without counters and, when counters were
/// read, with them.
pub const Cost = struct {
    without_counters: CostBatches,
    with_counters: ?CostBatches,

    pub fn parse(payload_bytes: []const u8) ?Cost {
        var payload: Payload = .{ .bytes = payload_bytes };
        const without_counters = CostBatches.parse(&payload) orelse return null;
        const with_counters = CostBatches.parse(&payload) orelse return null;
        return .{ .without_counters = without_counters, .with_counters = if (with_counters.count() == 0) null else with_counters };
    }
};

/// `CAL0` or `CAL1`: the clock read between two readings of the
/// monotonic clock.
pub const Calibration = struct {
    ticks: u64,
    nanoseconds: u64,

    pub fn parse(payload_bytes: []const u8) ?Calibration {
        var payload: Payload = .{ .bytes = payload_bytes };
        return .{ .ticks = payload.int(u64) orelse return null, .nanoseconds = payload.int(u64) orelse return null };
    }
};

/// The bytes a string takes in a payload, cut to what a `u16` length holds.
pub fn stringLength(text: []const u8) u64 {
    return 2 + @min(text.len, std.math.maxInt(u16));
}

pub fn writeString(writer: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    const kept = text[0..@min(text.len, std.math.maxInt(u16))];
    try writer.writeInt(u16, @intCast(kept.len), .little);
    try writer.writeAll(kept);
}

pub fn writeSectionHeader(writer: *std.Io.Writer, tag: Tag, length: u64) std.Io.Writer.Error!void {
    try writer.writeStruct(SectionHeader{ .tag = tag.bytes(), .length = length }, .little);
}

/// Pads a payload of `length` bytes to the next multiple of 8.
pub fn writePadding(writer: *std.Io.Writer, length: u64) std.Io.Writer.Error!void {
    try writer.splatByteAll(0, @intCast(std.mem.alignForward(u64, length, 8) - length));
}

pub fn writeRecords(writer: *std.Io.Writer, records: []const Record) std.Io.Writer.Error!void {
    try writer.writeSliceEndian(Record, records, .little);
}

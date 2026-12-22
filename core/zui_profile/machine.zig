const std = @import("std");
const builtin = @import("builtin");
const format = @import("trace_format.zig");
const clock = @import("zui_clock");

/// The four registers of one CPUID call.
pub const CpuidLeaf = clock.CpuidLeaf;
/// Runs CPUID for `leaf` and `subleaf`; x86 only.
pub const cpuid = clock.cpuid;

/// Every field left at its default is unknown.
pub const Machine = struct {
    model: Text(64) = .{},
    logical_cores: u16 = 0,
    physical_cores: u16 = 0,
    cache_line_bytes: u32 = 0,
    l1d_bytes: u32 = 0,
    l2_bytes: u32 = 0,
    last_level_bytes: u32 = 0,
    turbo: format.Turbo = .unknown,
    governor: Text(32) = .{},
    power_plan: Text(32) = .{},
    cap_percent: u8 = format.unknown_u8,
    boost_mode: u8 = format.unknown_u8,
    power_source: format.PowerSource = .unknown,
    throttle_events: u64 = format.unknown_throttle_events,
    state_known: bool = false,

    pub fn payloadLength(machine: *const Machine) u64 {
        return format.stringLength(machine.model.slice()) + 2 + 2 + 4 * 4 + 1 + format.stringLength(machine.governor.slice()) +
            format.stringLength(machine.power_plan.slice()) + 1 + 1 + 1 + 8;
    }

    pub fn write(machine: *const Machine, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try format.writeString(writer, machine.model.slice());
        try writer.writeInt(u16, machine.logical_cores, .little);
        try writer.writeInt(u16, machine.physical_cores, .little);
        for ([_]u32{ machine.cache_line_bytes, machine.l1d_bytes, machine.l2_bytes, machine.last_level_bytes }) |bytes| try writer.writeInt(u32, bytes, .little);
        try writer.writeByte(@intFromEnum(machine.turbo));
        try format.writeString(writer, machine.governor.slice());
        try format.writeString(writer, machine.power_plan.slice());
        try writer.writeByte(machine.cap_percent);
        try writer.writeByte(machine.boost_mode);
        try writer.writeByte(@intFromEnum(machine.power_source));
        try writer.writeInt(u64, machine.throttle_events, .little);
    }
};

pub fn Text(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        bytes: [capacity]u8 = undefined,
        len: usize = 0,

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }

        pub fn set(self: *Self, text: []const u8) void {
            self.len = @min(text.len, capacity);
            @memcpy(self.bytes[0..self.len], text[0..self.len]);
        }
    };
}

pub fn read(io: std.Io) Machine {
    var machine: Machine = .{};
    if (builtin.cpu.arch == .x86 or builtin.cpu.arch == .x86_64) readProcessorBrand(&machine);
    if (builtin.os.tag == .linux) readLinux(io, &machine);
    return machine;
}

fn readProcessorBrand(machine: *Machine) void {
    const leaves = processorBrandLeaves() orelse return;
    var brand: [48]u8 = undefined;
    machine.model.set(brandFromCpuidLeaves(leaves, &brand));
}

/// CPUID's three brand leaves, or null when the processor has no brand string.
pub fn processorBrandLeaves() ?[3]CpuidLeaf {
    if (clock.highestExtendedLeaf() < 0x8000_0004) return null;
    var leaves: [3]CpuidLeaf = undefined;
    for (&leaves, 0..) |*leaf, part| leaf.* = clock.cpuid(0x8000_0002 + @as(u32, @intCast(part)), 0);
    return leaves;
}

/// The brand text of CPUID's brand leaves, written into `buffer` without its padding.
pub fn brandFromCpuidLeaves(leaves: [3]CpuidLeaf, buffer: *[48]u8) []const u8 {
    for (leaves, 0..) |leaf, part| {
        for ([_]u32{ leaf.eax, leaf.ebx, leaf.ecx, leaf.edx }, 0..) |register, index| {
            std.mem.writeInt(u32, buffer[part * 16 + index * 4 ..][0..4], register, .little);
        }
    }
    return std.mem.trim(u8, std.mem.sliceTo(buffer, 0), " ");
}

const max_cpus_read = 1024;

fn readLinux(io: std.Io, machine: *Machine) void {
    const logical = presentCpus(io) orelse 0;
    machine.logical_cores = std.math.lossyCast(u16, logical);
    const cpus_read = @min(logical, max_cpus_read);
    var physical: u16 = 0;
    for (0..cpus_read) |cpu| {
        var path: PathBuffer = .{};
        var contents: [64]u8 = undefined;
        const siblings = readTrimmed(io, path.of("/sys/devices/system/cpu/cpu{d}/topology/thread_siblings_list", .{cpu}), &contents) orelse continue;
        if (isFirstSibling(cpu, siblings)) physical += 1;
    }
    machine.physical_cores = physical;
    readCaches(io, machine);

    if (readNumber(io, "/sys/devices/system/cpu/intel_pstate/no_turbo")) |no_turbo| {
        machine.turbo = if (no_turbo == 1) .off else .on;
    } else if (readNumber(io, "/sys/devices/system/cpu/cpufreq/boost")) |boost| {
        machine.turbo = if (boost == 1) .on else .off;
    }
    readGovernor(io, machine, cpus_read);
    machine.power_source = powerSource(io);
    machine.state_known = machine.turbo != .unknown or machine.governor.len != 0 or machine.power_source != .unknown;

    var throttle_events: u64 = 0;
    var throttle_read = false;
    for (0..cpus_read) |cpu| {
        var path: PathBuffer = .{};
        const count = readNumber(io, path.of("/sys/devices/system/cpu/cpu{d}/thermal_throttle/core_throttle_count", .{cpu})) orelse continue;
        throttle_events += count;
        throttle_read = true;
    }
    if (throttle_read) machine.throttle_events = throttle_events;
}

fn readGovernor(io: std.Io, machine: *Machine, cpus_read: usize) void {
    for (0..cpus_read) |cpu| {
        var path: PathBuffer = .{};
        var contents: [32]u8 = undefined;
        const governor = readTrimmed(io, path.of("/sys/devices/system/cpu/cpu{d}/cpufreq/scaling_governor", .{cpu}), &contents) orelse continue;
        if (machine.governor.len == 0) {
            machine.governor.set(governor);
        } else if (!std.mem.eql(u8, machine.governor.slice(), governor)) {
            machine.governor.set("mixed");
            return;
        }
    }
}

fn readCaches(io: std.Io, machine: *Machine) void {
    var sizes: CacheSizes = .{};
    for (0..8) |index| {
        var path: PathBuffer = .{};
        const level = readNumber(io, path.of("/sys/devices/system/cpu/cpu0/cache/index{d}/level", .{index})) orelse continue;
        var type_contents: [32]u8 = undefined;
        const kind = readTrimmed(io, path.of("/sys/devices/system/cpu/cpu0/cache/index{d}/type", .{index}), &type_contents) orelse continue;
        var size_contents: [32]u8 = undefined;
        const bytes = parseCacheSize(readTrimmed(io, path.of("/sys/devices/system/cpu/cpu0/cache/index{d}/size", .{index}), &size_contents) orelse continue) orelse continue;
        if (readNumber(io, path.of("/sys/devices/system/cpu/cpu0/cache/index{d}/coherency_line_size", .{index}))) |line| machine.cache_line_bytes = line;
        sizes.include(level, kind, bytes);
    }
    machine.l1d_bytes = sizes.l1d_bytes;
    machine.l2_bytes = sizes.l2_bytes;
    machine.last_level_bytes = sizes.last_level_bytes;
}

/// The caches of one core, taken from its `/sys` cache indexes one at a time.
pub const CacheSizes = struct {
    l1d_bytes: u32 = 0,
    l2_bytes: u32 = 0,
    /// The size of the highest level seen that holds data.
    last_level_bytes: u32 = 0,
    last_level: u32 = 0,

    /// Takes one index's `level`, `type` text (`Data`, `Instruction` or `Unified`) and size.
    pub fn include(sizes: *CacheSizes, level: u32, kind: []const u8, bytes: u32) void {
        if (level == 1 and std.mem.eql(u8, kind, "Data")) sizes.l1d_bytes = bytes;
        if (level == 2) sizes.l2_bytes = bytes;
        if (!std.mem.eql(u8, kind, "Instruction") and level >= sizes.last_level) {
            sizes.last_level = level;
            sizes.last_level_bytes = bytes;
        }
    }
};

/// A cache's size in bytes from `/sys` text such as `32K`, `1024K` or `20M`; null when it is not one.
pub fn parseCacheSize(size: []const u8) ?u32 {
    if (size.len == 0) return null;
    const scale: u32 = switch (size[size.len - 1]) {
        'K' => 1024,
        'M' => 1024 * 1024,
        else => 1,
    };
    const digits = if (scale == 1) size else size[0 .. size.len - 1];
    return std.math.mul(u32, std.fmt.parseInt(u32, digits, 10) catch return null, scale) catch null;
}

/// Mains when a supply of type `Mains` is online, or when no battery is
/// discharging; a machine with no supply listed at all is on mains.
fn powerSource(io: std.Io) format.PowerSource {
    const supplies_path = "/sys/class/power_supply";
    var supplies = std.Io.Dir.openDirAbsolute(io, supplies_path, .{ .iterate = true }) catch return .unknown;
    defer supplies.close(io);
    var discharging = false;
    var iterator = supplies.iterate();
    while (iterator.next(io) catch return .unknown) |entry| {
        var path: PathBuffer = .{};
        var kind_contents: [32]u8 = undefined;
        const kind = readTrimmed(io, path.of(supplies_path ++ "/{s}/type", .{entry.name}), &kind_contents) orelse continue;
        if (std.mem.eql(u8, kind, "Mains")) {
            if (readNumber(io, path.of(supplies_path ++ "/{s}/online", .{entry.name})) == 1) return .mains;
        } else if (std.mem.eql(u8, kind, "Battery")) {
            var status_contents: [32]u8 = undefined;
            const status = readTrimmed(io, path.of(supplies_path ++ "/{s}/status", .{entry.name}), &status_contents) orelse continue;
            if (std.mem.eql(u8, status, "Discharging")) discharging = true;
        }
    }
    return if (discharging) .battery else .mains;
}

fn presentCpus(io: std.Io) ?u32 {
    var contents: [256]u8 = undefined;
    return parsePresentCpus(readTrimmed(io, "/sys/devices/system/cpu/present", &contents) orelse return null);
}

/// How many CPUs a list such as `0-19` or `0-3,8-11` names, as `/sys/devices/system/cpu/present` writes it;
/// null when a range is reversed, too large or not a number.
pub fn parsePresentCpus(list: []const u8) ?u32 {
    var count: u32 = 0;
    var ranges = std.mem.tokenizeScalar(u8, list, ',');
    while (ranges.next()) |range| {
        const dash = std.mem.indexOfScalar(u8, range, '-');
        const first = std.fmt.parseInt(u32, range[0 .. dash orelse range.len], 10) catch return null;
        const last = if (dash) |at| std.fmt.parseInt(u32, range[at + 1 ..], 10) catch return null else first;
        if (last < first) return null;
        const cpus_in_range = std.math.add(u32, last - first, 1) catch return null;
        count = std.math.add(u32, count, cpus_in_range) catch return null;
    }
    return count;
}

/// Whether `cpu` is the first of the logical CPUs that share its core, as `thread_siblings_list` names them.
pub fn isFirstSibling(cpu: usize, siblings_list: []const u8) bool {
    const siblings = std.mem.trim(u8, siblings_list, " \t\r\n");
    const first = std.fmt.parseInt(usize, siblings[0 .. std.mem.indexOfAny(u8, siblings, ",-") orelse siblings.len], 10) catch return false;
    return first == cpu;
}

const PathBuffer = struct {
    bytes: [256]u8 = undefined,

    fn of(buffer: *PathBuffer, comptime pattern: []const u8, arguments: anytype) []const u8 {
        return std.fmt.bufPrint(&buffer.bytes, pattern, arguments) catch "";
    }
};

fn readTrimmed(io: std.Io, path: []const u8, buffer: []u8) ?[]const u8 {
    if (path.len == 0) return null;
    const contents = std.Io.Dir.cwd().readFile(io, path, buffer) catch return null;
    return std.mem.trim(u8, contents, " \t\r\n");
}

fn readNumber(io: std.Io, path: []const u8) ?u32 {
    var contents: [32]u8 = undefined;
    return std.fmt.parseInt(u32, readTrimmed(io, path, &contents) orelse return null, 10) catch null;
}

pub fn writeOperatingSystem(buffer: []u8) []const u8 {
    if (builtin.os.tag == .linux) {
        var uts: std.os.linux.utsname = undefined;
        if (std.os.linux.errno(std.os.linux.uname(&uts)) == .SUCCESS) {
            return std.fmt.bufPrint(buffer, "linux {s}", .{std.mem.sliceTo(&uts.release, 0)}) catch "linux";
        }
    }
    return @tagName(builtin.os.tag);
}

pub fn processId() u32 {
    if (builtin.os.tag == .linux) return @bitCast(std.os.linux.getpid());
    return 0;
}

pub fn threadId() u64 {
    if (builtin.single_threaded or builtin.os.tag == .freestanding) return 0;
    return std.Thread.getCurrentId();
}

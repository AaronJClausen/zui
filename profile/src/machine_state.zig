const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const powercfg = @import("powercfg.zig");
const sysfs = @import("sysfs.zig");

pub const Turbo = enum { on, off, unknown };

pub const PowerSource = enum { mains, battery, unknown };

/// The file that switches Turbo Boost on Linux: Intel's `intel_pstate`
/// driver's `no_turbo`, or the generic `cpufreq` driver's `boost`, whose
/// values mean the opposite.
pub const TurboSwitch = enum {
    intel_pstate,
    cpufreq_boost,

    pub fn path(turbo_switch: TurboSwitch) []const u8 {
        return switch (turbo_switch) {
            .intel_pstate => "/sys/devices/system/cpu/intel_pstate/no_turbo",
            .cpufreq_boost => "/sys/devices/system/cpu/cpufreq/boost",
        };
    }

    pub fn value(turbo_switch: TurboSwitch, turbo: Turbo) []const u8 {
        const turbo_on = turbo == .on;
        return switch (turbo_switch) {
            .intel_pstate => if (turbo_on) "0" else "1",
            .cpufreq_boost => if (turbo_on) "1" else "0",
        };
    }

    fn turboOf(turbo_switch: TurboSwitch, switch_value: u32) Turbo {
        const switch_on = switch_value == 1;
        return switch (turbo_switch) {
            .intel_pstate => if (switch_on) .off else .on,
            .cpufreq_boost => if (switch_on) .on else .off,
        };
    }
};

pub const CoreGovernor = struct {
    core: u32,
    governor: []const u8,
};

/// Windows: a power plan, by its GUID and the name Windows gives it.
pub const PowerPlan = struct {
    guid: []const u8,
    name: []const u8,
};

/// Why a machine's state does not give measurements that repeat.
pub const UnsteadyReason = enum {
    turbo_on,
    turbo_unknown,
    governor_not_performance,
    on_battery,
    throttled,

    pub fn description(reason: UnsteadyReason) []const u8 {
        return switch (reason) {
            .turbo_on => "Turbo Boost is on",
            .turbo_unknown => "Turbo Boost is unknown",
            .governor_not_performance => "a core's governor is not performance",
            .on_battery => "the machine runs on battery",
            .throttled => "the CPU was thermally throttled during the run",
        };
    }
};

pub const UnsteadyReasons = std.EnumSet(UnsteadyReason);

/// The settings that decide whether a run's times repeat, as `setup` reads
/// them and a trace records them. A field the platform does not have, or
/// could not be read, is null or empty.
pub const MachineState = struct {
    turbo: Turbo = .unknown,
    /// Linux: the file that switches Turbo Boost.
    turbo_switch: ?TurboSwitch = null,
    /// Linux: each core's cpufreq governor, by core number; a core without
    /// cpufreq, such as one offline, has none.
    governors: []const CoreGovernor = &.{},
    power_source: PowerSource = .unknown,
    /// Windows: the active power plan.
    power_plan: ?PowerPlan = null,
    /// Windows: the active plan's `PERFBOOSTMODE` for the power source in
    /// use; 0 turns Turbo Boost off.
    boost_mode: ?u32 = null,
    /// Windows: the active plan's `PROCTHROTTLEMAX` for the power source in
    /// use, the maximum processor state.
    processor_cap_percent: ?u32 = null,
    /// Linux: the CPU's thermal throttling events since boot, each core's
    /// and each package's counted once.
    thermal_throttling_events: ?u64 = null,

    /// Reads the state of the machine this runs on. `root` is `/` except in
    /// tests, which read a directory laid out like `/sys`; Windows reads its
    /// power settings through `powercfg` and ignores it.
    pub fn read(io: Io, arena: std.mem.Allocator, root: []const u8) !MachineState {
        return switch (builtin.os.tag) {
            .windows => readWindows(io, arena),
            else => readSysfs(io, arena, root),
        };
    }

    /// The state as Linux's `/sys` gives it, under `root`.
    pub fn readSysfs(io: Io, arena: std.mem.Allocator, root: []const u8) !MachineState {
        var state: MachineState = .{};
        for ([_]TurboSwitch{ .intel_pstate, .cpufreq_boost }) |turbo_switch| {
            const switch_value = sysfs.readNumber(io, arena, try sysfs.under(arena, root, turbo_switch.path())) orelse continue;
            state.turbo_switch = turbo_switch;
            state.turbo = turbo_switch.turboOf(switch_value);
            break;
        }
        state.governors = try readGovernors(io, arena, root);
        state.power_source = try readPowerSource(io, arena, root);
        state.thermal_throttling_events = try readThrottlingEvents(io, arena, root);
        return state;
    }

    /// The governor every core runs, or null when the cores differ or none
    /// has one.
    pub fn governor(state: *const MachineState) ?[]const u8 {
        if (state.governors.len == 0) return null;
        const first = state.governors[0].governor;
        for (state.governors[1..]) |core| {
            if (!std.mem.eql(u8, core.governor, first)) return null;
        }
        return first;
    }

    /// Each reason this state, read once, is not steady. Throttling needs two
    /// readings, and is `steadinessOfRun`'s.
    pub fn steadiness(state: *const MachineState) UnsteadyReasons {
        var reasons: UnsteadyReasons = .initEmpty();
        switch (state.turbo) {
            .on => reasons.insert(.turbo_on),
            .unknown => reasons.insert(.turbo_unknown),
            .off => {},
        }
        for (state.governors) |core| {
            if (!std.mem.eql(u8, core.governor, "performance")) reasons.insert(.governor_not_performance);
        }
        if (state.power_source == .battery) reasons.insert(.on_battery);
        return reasons;
    }

    /// Each reason a run between the two readings, as a trace records them at
    /// its start and its end, was not steady.
    pub fn steadinessOfRun(at_start: *const MachineState, at_end: *const MachineState) UnsteadyReasons {
        var reasons = at_start.steadiness();
        reasons.setUnion(at_end.steadiness());
        if (at_start.thermal_throttling_events) |before| {
            if (at_end.thermal_throttling_events) |after| {
                if (after > before) reasons.insert(.throttled);
            }
        }
        return reasons;
    }
};

fn readGovernors(io: Io, arena: std.mem.Allocator, root: []const u8) ![]const CoreGovernor {
    var governors: std.ArrayList(CoreGovernor) = .empty;
    for (try sysfs.cores(io, arena, root)) |core| {
        const path = try sysfs.under(arena, root, try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/cpufreq/scaling_governor", .{core}));
        const core_governor = sysfs.readTrimmed(io, arena, path) orelse continue;
        try governors.append(arena, .{ .core = core, .governor = core_governor });
    }
    return governors.items;
}

/// A peripheral's battery, such as a wireless mouse's, has the scope
/// `Device` and says nothing of the machine's power.
fn readPowerSource(io: Io, arena: std.mem.Allocator, root: []const u8) !PowerSource {
    const supplies_path = try sysfs.under(arena, root, "/sys/class/power_supply");
    const supplies = sysfs.entries(io, arena, supplies_path) catch return .unknown;
    var mains_online = false;
    var battery_discharging = false;
    for (supplies) |supply| {
        const directory = try std.fs.path.join(arena, &.{ supplies_path, supply });
        const kind = sysfs.readTrimmed(io, arena, try std.fs.path.join(arena, &.{ directory, "type" })) orelse continue;
        if (std.mem.eql(u8, kind, "Mains")) {
            if (sysfs.readNumber(io, arena, try std.fs.path.join(arena, &.{ directory, "online" })) == 1) mains_online = true;
        } else if (std.mem.eql(u8, kind, "Battery")) {
            const scope = sysfs.readTrimmed(io, arena, try std.fs.path.join(arena, &.{ directory, "scope" })) orelse "System";
            if (std.mem.eql(u8, scope, "Device")) continue;
            const status = sysfs.readTrimmed(io, arena, try std.fs.path.join(arena, &.{ directory, "status" })) orelse continue;
            if (std.mem.eql(u8, status, "Discharging")) battery_discharging = true;
        }
    }
    return if (battery_discharging and !mains_online) .battery else .mains;
}

fn readThrottlingEvents(io: Io, arena: std.mem.Allocator, root: []const u8) !?u64 {
    var events: ?u64 = null;
    var packages_counted: std.ArrayList(u32) = .empty;
    for (try sysfs.cores(io, arena, root)) |core| {
        const directory = try sysfs.under(arena, root, try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}", .{core}));
        if (sysfs.readNumber(io, arena, try std.fs.path.join(arena, &.{ directory, "thermal_throttle/core_throttle_count" }))) |count| {
            events = (events orelse 0) + count;
        }
        const package = sysfs.readNumber(io, arena, try std.fs.path.join(arena, &.{ directory, "topology/physical_package_id" })) orelse 0;
        if (std.mem.indexOfScalar(u32, packages_counted.items, package) != null) continue;
        if (sysfs.readNumber(io, arena, try std.fs.path.join(arena, &.{ directory, "thermal_throttle/package_throttle_count" }))) |count| {
            events = (events orelse 0) + count;
            try packages_counted.append(arena, package);
        }
    }
    return events;
}

fn readWindows(io: Io, arena: std.mem.Allocator) !MachineState {
    var state: MachineState = .{ .power_source = windowsPowerSource() };
    const active = (try powercfg.activePlan(io, arena)) orelse return state;
    state.power_plan = .{ .guid = active.guid, .name = active.name };
    const on_battery = state.power_source == .battery;
    if (try powercfg.querySetting(io, arena, active.guid, .boost_mode)) |indices| state.boost_mode = indices.forSource(on_battery);
    if (try powercfg.querySetting(io, arena, active.guid, .processor_cap)) |indices| state.processor_cap_percent = indices.forSource(on_battery);
    state.turbo = powercfg.turboOf(state.boost_mode, state.processor_cap_percent);
    return state;
}

fn windowsPowerSource() PowerSource {
    var status: win.SYSTEM_POWER_STATUS = undefined;
    if (!win.GetSystemPowerStatus(&status).toBool()) return .unknown;
    return switch (status.ACLineStatus) {
        0 => .battery,
        1 => .mains,
        else => .unknown,
    };
}

const win = struct {
    const SYSTEM_POWER_STATUS = extern struct {
        ACLineStatus: u8,
        BatteryFlag: u8,
        BatteryLifePercent: u8,
        SystemStatusFlag: u8,
        BatteryLifeTime: u32,
        BatteryFullLifeTime: u32,
    };
    extern "kernel32" fn GetSystemPowerStatus(status: *SYSTEM_POWER_STATUS) callconv(.winapi) std.os.windows.BOOL;
};

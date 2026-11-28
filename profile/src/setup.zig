const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Context = @import("context.zig").Context;
const cannot_fix = @import("cannot_fix.zig");
const elevation = @import("elevation.zig");
const machine_state = @import("machine_state.zig");
const MachineState = machine_state.MachineState;
const powercfg = @import("powercfg.zig");
const restore_file = @import("restore_file.zig");
const SavedFile = restore_file.SavedFile;
const sysfs = @import("sysfs.zig");

/// `zui-profile setup`: reads the machine's state, says what it would
/// change and why, saves what it found, and changes it only once the user
/// says yes; then lists what it cannot change.
pub fn run(context: *const Context, arguments: []const []const u8) !u8 {
    const out = context.out;
    if (arguments.len != 0) {
        try out.writeAll("zui-profile: setup takes no arguments\n");
        return 2;
    }
    if (try restore_file.load(context.io, context.arena, context.restore_path)) |saved| {
        try restore_file.writeUnrestored(out, saved);
        return 1;
    }
    const state = try MachineState.read(context.io, context.arena, context.root);
    try out.writeAll("zui-profile setup reads the machine's state:\n");
    try writeState(out, &state);
    const status = switch (builtin.os.tag) {
        .windows => try setUpWindows(context, &state),
        else => try setUpSysfs(context, &state),
    };
    if (builtin.os.tag == .windows) {
        try out.writeAll("On Windows it does not yet watch the processes or the thermal limits; close what you do not need while measuring.\n");
    } else {
        try cannot_fix.write(context.io, context.arena, context.root, context.process_watch, context.own_pid, state.thermal_throttling_events, out);
    }
    try out.flush();
    return status;
}

pub fn writeState(out: *Io.Writer, state: *const MachineState) !void {
    try out.print("  Turbo Boost    {t}", .{state.turbo});
    if (state.turbo_switch) |turbo_switch| try out.print(", by {s}", .{turbo_switch.path()});
    try out.writeByte('\n');
    if (state.governors.len > 0) {
        try out.writeAll("  governor       ");
        try writeGovernors(out, state.governors);
        try out.writeByte('\n');
    }
    if (state.power_plan) |plan| try out.print("  power plan     {s} ({s})\n", .{ plan.name, plan.guid });
    if (state.boost_mode) |mode| try out.print("  boost mode     {d}\n", .{mode});
    if (state.processor_cap_percent) |cap| try out.print("  processor cap  {d}%\n", .{cap});
    try out.print("  power source   {t}\n", .{state.power_source});
}

/// Each governor and the cores that run it, such as
/// `powersave on cpu0-9, performance on cpu10-19`.
fn writeGovernors(out: *Io.Writer, governors: []const machine_state.CoreGovernor) !void {
    var buffer: [4096]u32 = undefined;
    for (governors, 0..) |core, index| {
        const first_with_it = for (governors[0..index]) |earlier| {
            if (std.mem.eql(u8, earlier.governor, core.governor)) break false;
        } else true;
        if (!first_with_it) continue;
        var count: usize = 0;
        for (governors) |other| {
            if (!std.mem.eql(u8, other.governor, core.governor) or count == buffer.len) continue;
            buffer[count] = other.core;
            count += 1;
        }
        if (index > 0) try out.writeAll(", ");
        try out.print("{s} on ", .{core.governor});
        try sysfs.writeCoreRanges(out, buffer[0..count]);
    }
}

/// What `setup` would write on Linux: each file's value as found, and the
/// value it wants, in the same order.
pub const SysfsPlan = struct {
    found: []const SavedFile,
    wanted: []const SavedFile,
    /// The cores whose governor it changes.
    cores: []const u32,
};

pub fn planSysfs(arena: std.mem.Allocator, state: *const MachineState) !SysfsPlan {
    var found: std.ArrayList(SavedFile) = .empty;
    var wanted: std.ArrayList(SavedFile) = .empty;
    var cores: std.ArrayList(u32) = .empty;
    if (state.turbo_switch) |turbo_switch| {
        if (state.turbo == .on) {
            try found.append(arena, .{ .path = turbo_switch.path(), .value = turbo_switch.value(.on) });
            try wanted.append(arena, .{ .path = turbo_switch.path(), .value = turbo_switch.value(.off) });
        }
    }
    for (state.governors) |core| {
        if (std.mem.eql(u8, core.governor, "performance")) continue;
        const path = try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/cpufreq/scaling_governor", .{core.core});
        try found.append(arena, .{ .path = path, .value = core.governor });
        try wanted.append(arena, .{ .path = path, .value = "performance" });
        try cores.append(arena, core.core);
    }
    return .{ .found = found.items, .wanted = wanted.items, .cores = cores.items };
}

fn writeBatteryAdvice(out: *Io.Writer, state: *const MachineState) !void {
    if (state.power_source == .battery) try out.writeAll("  and you should run on mains: on battery the CPU is held back to save power, and zui-profile cannot switch that\n");
}

fn writeNothingToChange(out: *Io.Writer, state: *const MachineState) !u8 {
    if (state.power_source == .battery) {
        try out.writeAll("zui-profile: nothing it can change; run on mains\n");
    } else {
        try out.writeAll("zui-profile: the machine is already steady; nothing to change\n");
    }
    return 0;
}

fn setUpSysfs(context: *const Context, state: *const MachineState) !u8 {
    const out = context.out;
    const arena = context.arena;
    if (state.turbo == .unknown) try out.writeAll("Turbo Boost is unknown: neither intel_pstate/no_turbo nor cpufreq/boost can be read, so a run here is not steady.\n");
    const plan = try planSysfs(arena, state);
    if (plan.found.len == 0) {
        try writeBatteryAdvice(out, state);
        return writeNothingToChange(out, state);
    }
    try out.writeAll("For measurements that repeat, it would\n");
    if (state.turbo == .on and state.turbo_switch != null) {
        try out.writeAll("  turn Turbo Boost off: a boosting clock follows the CPU's temperature, so the same code times differently from one minute to the next\n");
    }
    if (plan.cores.len > 0) {
        try out.writeAll("  set the performance governor on ");
        try sysfs.writeCoreRanges(out, plan.cores);
        try out.writeAll(": another governor moves the clock with the load\n");
    }
    try writeBatteryAdvice(out, state);
    try out.writeAll("It writes them by running:\n");
    try context.elevation.writeCommands(arena, out, plan.wanted);

    const saved: restore_file.Saved = .{ .set_up_at = try now(context), .files = plan.found };
    try restore_file.save(context.io, arena, context.restore_path, saved);
    try out.print("It saved the values it found in {s}; zui-profile restore puts them back.\n", .{context.restore_path});
    if (!try context.confirm("Change them now?")) {
        try restore_file.remove(context.io, context.restore_path);
        try out.writeAll("zui-profile: nothing changed\n");
        return 0;
    }

    context.elevation.writeFiles(context.io, arena, context.root, plan.wanted) catch |err| {
        try out.print("zui-profile: the change failed: {t}\n", .{err});
        return keepOrRemoveAfterFailure(context, plan.found);
    };
    const differing = try differingFiles(context, plan.wanted);
    if (differing.len > 0) {
        try writeDiffering(out, differing);
        try out.writeAll("zui-profile: the change did not take; run zui-profile restore to put back what changed\n");
        return 1;
    }
    try out.writeAll("zui-profile: set up; run zui-profile restore when you are done measuring\n");
    return 0;
}

/// After a failed change, keeps the restore file only if something changed.
fn keepOrRemoveAfterFailure(context: *const Context, found: []const SavedFile) !u8 {
    if ((try differingFiles(context, found)).len == 0) {
        try restore_file.remove(context.io, context.restore_path);
        try context.out.writeAll("zui-profile: nothing changed\n");
    } else {
        try context.out.writeAll("zui-profile: some values changed; run zui-profile restore to put them back\n");
    }
    return 1;
}

pub const Differing = struct {
    expected: SavedFile,
    actual: ?[]const u8,
};

/// The files whose value, read again, is not the one given.
pub fn differingFiles(context: *const Context, files: []const SavedFile) ![]const Differing {
    var differing: std.ArrayList(Differing) = .empty;
    for (files) |expected| {
        const actual = sysfs.readTrimmed(context.io, context.arena, try sysfs.under(context.arena, context.root, expected.path));
        if (actual) |value| {
            if (std.mem.eql(u8, value, expected.value)) continue;
        }
        try differing.append(context.arena, .{ .expected = expected, .actual = actual });
    }
    return differing.items;
}

pub fn writeDiffering(out: *Io.Writer, differing: []const Differing) !void {
    for (differing) |file| {
        try out.print("zui-profile: {s} is {s}, not {s}\n", .{ file.expected.path, file.actual orelse "unreadable", file.expected.value });
    }
}

fn now(context: *const Context) ![]const u8 {
    return restore_file.timestamp(context.arena, Io.Clock.real.now(context.io).toSeconds());
}

pub const PlanChoice = struct {
    active: powercfg.Plan,
    /// High performance where the machine has it, which some machines do
    /// not; the active plan otherwise.
    changed: powercfg.Plan,
};

/// The active plan, and the plan `setup` makes active and changes.
pub fn choosePlans(plans: []const powercfg.Plan) ?PlanChoice {
    const active = for (plans) |plan| {
        if (plan.active) break plan;
    } else return null;
    const changed = for (plans) |plan| {
        if (std.ascii.eqlIgnoreCase(plan.guid, powercfg.high_performance_plan)) break plan;
    } else active;
    return .{ .active = active, .changed = changed };
}

/// The changed plan, active, with boost off and the cap at 100%.
pub fn wantedPowerSettings(changed_plan: []const u8) powercfg.PowerSettings {
    return .{
        .active_plan = changed_plan,
        .changed_plan = changed_plan,
        .boost_mode_ac = 0,
        .boost_mode_dc = 0,
        .processor_cap_ac = 100,
        .processor_cap_dc = 100,
    };
}

fn setUpWindows(context: *const Context, state: *const MachineState) !u8 {
    const out = context.out;
    const arena = context.arena;
    const io = context.io;
    const choice = choosePlans(try powercfg.listPlans(io, arena)) orelse {
        try out.writeAll("zui-profile: powercfg names no active power plan\n");
        return 1;
    };
    const active = choice.active;
    const changed = choice.changed;
    const found = (try powercfg.readSettings(io, arena, active.guid, changed.guid)) orelse {
        try out.writeAll("zui-profile: powercfg gives no boost mode or processor cap\n");
        return 1;
    };
    const wanted = wantedPowerSettings(changed.guid);
    if (found.eql(wanted)) {
        try writeBatteryAdvice(out, state);
        return writeNothingToChange(out, state);
    }
    try out.writeAll("For measurements that repeat, it would\n");
    if (!std.ascii.eqlIgnoreCase(active.guid, changed.guid)) try out.print("  make {s} the active plan, in place of {s}: it keeps the processor from parking and slowing\n", .{ changed.name, active.name });
    if (found.boost_mode_ac != 0 or found.boost_mode_dc != 0) try out.print("  turn boost off in {s} (PERFBOOSTMODE {d} on mains and {d} on battery, to 0): a boosting clock follows the CPU's temperature\n", .{ changed.name, found.boost_mode_ac, found.boost_mode_dc });
    if (found.processor_cap_ac != 100 or found.processor_cap_dc != 100) try out.print("  lift {s}'s processor cap to 100% (PROCTHROTTLEMAX {d}% on mains and {d}% on battery): a cap holds the clock below its base\n", .{ changed.name, found.processor_cap_ac, found.processor_cap_dc });
    try writeBatteryAdvice(out, state);
    try out.writeAll("It changes them through an elevated copy of zui-profile, which Windows asks you to allow, running:\n");
    for (try wanted.commands(arena)) |argv| {
        try out.writeAll(" ");
        for (argv) |word| try out.print(" {s}", .{word});
        try out.writeByte('\n');
    }

    const saved: restore_file.Saved = .{ .set_up_at = try now(context), .power = found };
    try restore_file.save(io, arena, context.restore_path, saved);
    try out.print("It saved the values it found in {s}; zui-profile restore puts them back.\n", .{context.restore_path});
    if (!try context.confirm("Change them now?")) {
        try restore_file.remove(io, context.restore_path);
        try out.writeAll("zui-profile: nothing changed\n");
        return 0;
    }
    elevation.applyPowerElevated(io, arena, wanted) catch |err| {
        try out.print("zui-profile: the change failed: {t}\n", .{err});
        if (try powerSettingsAre(context, found)) {
            try restore_file.remove(io, context.restore_path);
            try out.writeAll("zui-profile: nothing changed\n");
        } else {
            try out.writeAll("zui-profile: some values changed; run zui-profile restore to put them back\n");
        }
        return 1;
    };
    if (!try powerSettingsAre(context, wanted)) {
        try out.writeAll("zui-profile: the change did not take; run zui-profile restore to put back what changed\n");
        return 1;
    }
    try out.writeAll("zui-profile: set up; run zui-profile restore when you are done measuring\n");
    return 0;
}

/// Whether the power settings, read again, are `expected`.
pub fn powerSettingsAre(context: *const Context, expected: powercfg.PowerSettings) !bool {
    const active = (try powercfg.activePlan(context.io, context.arena)) orelse return false;
    const actual = (try powercfg.readSettings(context.io, context.arena, active.guid, expected.changed_plan)) orelse return false;
    return actual.eql(expected);
}

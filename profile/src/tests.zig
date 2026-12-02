const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const testing = std.testing;
const cannot_fix = @import("cannot_fix.zig");
const Context = @import("context.zig").Context;
const elevation = @import("elevation.zig");
const machine_state = @import("machine_state.zig");
const MachineState = machine_state.MachineState;
const main = @import("main.zig");
const powercfg = @import("powercfg.zig");
const restore = @import("restore.zig");
const restore_file = @import("restore_file.zig");
const setup = @import("setup.zig");
const sysfs = @import("sysfs.zig");

test {
    _ = @import("analyzer_tests.zig");
    _ = @import("query_tests.zig");
}

const FakeMachineOptions = struct {
    turbo_switch: machine_state.TurboSwitch = .intel_pstate,
    turbo: machine_state.Turbo = .on,
    governors: []const []const u8 = &.{ "powersave", "powersave", "performance", "schedutil" },
    battery_status: ?[]const u8 = null,
};

/// A directory laid out like a Linux machine's `/sys` and `/proc`, and a
/// context that runs a command against it, typing `answers`.
const FakeMachine = struct {
    arena_state: std.heap.ArenaAllocator,
    tmp: testing.TmpDir,
    root: []const u8,
    answers: Io.Reader,
    output: Io.Writer.Allocating,

    fn init(fake: *FakeMachine, options: FakeMachineOptions) !void {
        fake.arena_state = .init(testing.allocator);
        fake.tmp = testing.tmpDir(.{});
        const arena = fake.arena_state.allocator();
        fake.root = try fake.tmp.dir.realPathFileAlloc(testing.io, ".", arena);
        fake.answers = .fixed("");
        fake.output = .init(arena);

        try fake.put(options.turbo_switch.path(), options.turbo_switch.value(options.turbo));
        for (options.governors, 0..) |governor, core| {
            try fake.put(try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/cpufreq/scaling_governor", .{core}), governor);
            try fake.put(try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/thermal_throttle/core_throttle_count", .{core}), "0");
            try fake.put(try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/thermal_throttle/package_throttle_count", .{core}), "3");
            try fake.put(try std.fmt.allocPrint(arena, "/sys/devices/system/cpu/cpu{d}/topology/physical_package_id", .{core}), "0");
        }
        try fake.put("/sys/devices/system/cpu/cpufreq/policy0/scaling_governor", "untouched");
        try fake.put("/sys/class/power_supply/AC/type", "Mains");
        try fake.put("/sys/class/power_supply/AC/online", if (options.battery_status == null) "1" else "0");
        try fake.put("/sys/class/power_supply/hidpp_battery_1/type", "Battery");
        try fake.put("/sys/class/power_supply/hidpp_battery_1/scope", "Device");
        try fake.put("/sys/class/power_supply/hidpp_battery_1/status", "Discharging");
        if (options.battery_status) |status| {
            try fake.put("/sys/class/power_supply/BAT0/type", "Battery");
            try fake.put("/sys/class/power_supply/BAT0/status", status);
        }
        try fake.put("/sys/class/thermal/thermal_zone0/type", "acpitz");
        try fake.put("/sys/class/thermal/thermal_zone0/temp", "45000");
        try fake.put("/sys/class/thermal/thermal_zone0/trip_point_0_temp", "105000");
        try fake.put("/sys/class/thermal/thermal_zone0/trip_point_0_type", "critical");
        try fake.put("/sys/class/thermal/thermal_zone0/trip_point_1_temp", "50000");
        try fake.put("/sys/class/thermal/thermal_zone0/trip_point_1_type", "active");
        try fake.put("/sys/class/thermal/thermal_zone1/type", "x86_pkg_temp");
        try fake.put("/sys/class/thermal/thermal_zone1/temp", "91000");
        try fake.put("/sys/class/thermal/thermal_zone1/trip_point_0_temp", "-274000");
        try fake.put("/sys/class/thermal/thermal_zone1/trip_point_0_type", "passive");
        try fake.put("/sys/class/thermal/thermal_zone1/trip_point_1_temp", "95000");
        try fake.put("/sys/class/thermal/thermal_zone1/trip_point_1_type", "passive");
        try fake.put("/proc/1/comm", "systemd");
        try fake.put("/proc/1/stat", "1 (systemd) S 0 1 1 0 -1 4194560 1 2 3 4 120 80 0 0 20 0 1 0 5 6 7");
        try fake.put("/proc/1340/comm", "Hyprland");
        try fake.put("/proc/1340/stat", "1340 (Hyprland) S 1 1340 1340 0 -1 4194560 1 2 3 4 900 300 0 0 20 0 1 0 5 6 7");
    }

    fn deinit(fake: *FakeMachine) void {
        fake.tmp.cleanup();
        fake.arena_state.deinit();
    }

    fn put(fake: *FakeMachine, path: []const u8, contents: []const u8) !void {
        const relative = std.mem.trimStart(u8, path, "/");
        if (std.fs.path.dirname(relative)) |parent| try fake.tmp.dir.createDirPath(testing.io, parent);
        try fake.tmp.dir.writeFile(testing.io, .{ .sub_path = relative, .data = try std.fmt.allocPrint(fake.arena_state.allocator(), "{s}\n", .{contents}) });
    }

    fn get(fake: *FakeMachine, path: []const u8) ![]const u8 {
        const arena = fake.arena_state.allocator();
        return sysfs.readTrimmed(testing.io, arena, try sysfs.under(arena, fake.root, path)) orelse error.FileNotFound;
    }

    fn restorePath(fake: *FakeMachine) ![]const u8 {
        return sysfs.under(fake.arena_state.allocator(), fake.root, "/state/zui-profile/restore.json");
    }

    fn hasRestoreFile(fake: *FakeMachine) !bool {
        Io.Dir.cwd().access(testing.io, try fake.restorePath(), .{}) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        return true;
    }

    fn state(fake: *FakeMachine) !MachineState {
        return MachineState.readSysfs(testing.io, fake.arena_state.allocator(), fake.root);
    }

    /// Runs a command typing `answers`, and returns its exit status; its
    /// output is `fake.output`'s.
    fn run(fake: *FakeMachine, command: *const fn (*const Context, []const []const u8) anyerror!u8, answers: []const u8) !u8 {
        fake.answers = .fixed(answers);
        fake.output.clearRetainingCapacity();
        const context: Context = .{
            .io = testing.io,
            .arena = fake.arena_state.allocator(),
            .root = fake.root,
            .restore_path = try fake.restorePath(),
            .elevation = .{ .tee = &.{"tee"} },
            .answers = &fake.answers,
            .out = &fake.output.writer,
            .process_watch = .zero,
            .own_pid = null,
        };
        return command(&context, &.{});
    }

    fn printed(fake: *FakeMachine) []const u8 {
        return fake.output.written();
    }
};

fn expectSameSettings(expected: MachineState, actual: MachineState) !void {
    try testing.expectEqual(expected.turbo, actual.turbo);
    try testing.expectEqual(expected.turbo_switch, actual.turbo_switch);
    try testing.expectEqual(expected.governors.len, actual.governors.len);
    for (expected.governors, actual.governors) |before, after| {
        try testing.expectEqual(before.core, after.core);
        try testing.expectEqualStrings(before.governor, after.governor);
    }
    try testing.expectEqual(expected.power_source, actual.power_source);
}

fn expectContains(haystack: []const u8, needle: []const u8) !void {
    if (std.mem.indexOf(u8, haystack, needle) == null) {
        std.debug.print("expected to find\n  {s}\nin\n{s}\n", .{ needle, haystack });
        return error.TestExpectedContains;
    }
}

fn expectEqualWords(expected: []const []const u8, actual: []const []const u8) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |expected_word, actual_word| try testing.expectEqualStrings(expected_word, actual_word);
}

fn skipUnlessLinux() !void {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
}

test "the state is read from sysfs, and a peripheral's battery is not the machine's" {
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    const state = try fake.state();
    try testing.expectEqual(.on, state.turbo);
    try testing.expectEqual(machine_state.TurboSwitch.intel_pstate, state.turbo_switch.?);
    try testing.expectEqual(4, state.governors.len);
    try testing.expectEqualStrings("schedutil", state.governors[3].governor);
    try testing.expectEqual(null, state.governor());
    try testing.expectEqual(.mains, state.power_source);
    try testing.expectEqual(3, state.thermal_throttling_events.?);
}

test "a discharging system battery is a battery" {
    var fake: FakeMachine = undefined;
    try fake.init(.{ .battery_status = "Discharging" });
    defer fake.deinit();
    try testing.expectEqual(.battery, (try fake.state()).power_source);
}

test "steadiness names each reason" {
    const steady: MachineState = .{ .turbo = .off, .governors = &.{ .{ .core = 0, .governor = "performance" }, .{ .core = 1, .governor = "performance" } }, .power_source = .mains, .thermal_throttling_events = 3 };
    try testing.expectEqual(0, steady.steadiness().count());
    try testing.expectEqualStrings("performance", steady.governor().?);

    const unsteady: MachineState = .{ .turbo = .unknown, .governors = &.{ .{ .core = 0, .governor = "performance" }, .{ .core = 1, .governor = "powersave" } }, .power_source = .battery };
    const reasons = unsteady.steadiness();
    try testing.expect(reasons.contains(.turbo_unknown));
    try testing.expect(reasons.contains(.governor_not_performance));
    try testing.expect(reasons.contains(.on_battery));
    try testing.expect(!reasons.contains(.throttled));
    try testing.expect(!reasons.contains(.turbo_on));

    var throttled_at_end = steady;
    throttled_at_end.thermal_throttling_events = 4;
    const run_reasons = MachineState.steadinessOfRun(&steady, &throttled_at_end);
    try testing.expect(run_reasons.contains(.throttled));
    try testing.expectEqual(1, run_reasons.count());
    try testing.expectEqual(0, MachineState.steadinessOfRun(&steady, &steady).count());
}

test "setup declined prints its plan, changes nothing and leaves no restore file" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    const before = try fake.state();
    try testing.expectEqual(0, try fake.run(setup.run, "n\n"));
    const printed = fake.printed();
    try expectContains(printed, "  Turbo Boost    on, by /sys/devices/system/cpu/intel_pstate/no_turbo\n");
    try expectContains(printed, "  governor       powersave on cpu0-1, performance on cpu2, schedutil on cpu3\n");
    try expectContains(printed, "  turn Turbo Boost off");
    try expectContains(printed, "  set the performance governor on cpu0-1,3");
    try expectContains(printed, "  echo 1 | tee /sys/devices/system/cpu/intel_pstate/no_turbo\n");
    try expectContains(printed, "  echo performance | tee \\\n    /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor \\\n");
    try expectContains(printed, "Change them now? [y/N] ");
    try expectContains(printed, "zui-profile: nothing changed\n");
    try expectSameSettings(before, try fake.state());
    try testing.expect(!try fake.hasRestoreFile());
}

test "setup without an answer changes nothing" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    const before = try fake.state();
    try testing.expectEqual(0, try fake.run(setup.run, ""));
    try expectContains(fake.printed(), "zui-profile: nothing changed\n");
    try expectSameSettings(before, try fake.state());
    try testing.expect(!try fake.hasRestoreFile());
}

test "setup confirmed, then restore, leaves every value as it was" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    const before = try fake.state();

    try testing.expectEqual(0, try fake.run(setup.run, "y\n"));
    try expectContains(fake.printed(), "zui-profile: set up; run zui-profile restore when you are done measuring\n");
    try testing.expect(try fake.hasRestoreFile());
    const set_up = try fake.state();
    try testing.expectEqual(.off, set_up.turbo);
    try testing.expectEqualStrings("performance", set_up.governor().?);
    try testing.expectEqual(0, set_up.steadiness().count());
    try testing.expectEqualStrings("untouched", try fake.get("/sys/devices/system/cpu/cpufreq/policy0/scaling_governor"));

    try testing.expectEqual(0, try fake.run(restore.run, ""));
    try expectContains(fake.printed(), "zui-profile restore puts back what setup found on ");
    try expectContains(fake.printed(), "zui-profile: restored\n");
    try expectSameSettings(before, try fake.state());
    try testing.expectEqualStrings("0", try fake.get("/sys/devices/system/cpu/intel_pstate/no_turbo"));
    try testing.expect(!try fake.hasRestoreFile());
}

test "setup over an unrestored file refuses" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    try testing.expectEqual(0, try fake.run(setup.run, "y\n"));
    const set_up = try fake.state();
    try testing.expectEqual(1, try fake.run(setup.run, "y\n"));
    try expectContains(fake.printed(), "zui-profile: the machine was set up on ");
    try expectContains(fake.printed(), " and not restored; run zui-profile restore first\n");
    try expectSameSettings(set_up, try fake.state());
}

test "the refusal gives the date and time from the restore file" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    try fake.put("/state/zui-profile/restore.json",
        \\{ "set_up_at": "2026-11-28T06:00:00Z", "files": [] }
    );
    try testing.expectEqual(1, try fake.run(setup.run, "y\n"));
    try testing.expectEqualStrings("zui-profile: the machine was set up on 2026-11-28 at 06:00 and not restored; run zui-profile restore first\n", fake.printed());
}

test "restore without a restore file says so" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    try testing.expectEqual(0, try fake.run(restore.run, ""));
    try testing.expectEqualStrings("zui-profile: nothing to restore\n", fake.printed());
}

test "cpufreq's boost switch is set and restored the opposite way round" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{ .turbo_switch = .cpufreq_boost });
    defer fake.deinit();
    const before = try fake.state();
    try testing.expectEqual(machine_state.TurboSwitch.cpufreq_boost, before.turbo_switch.?);
    try testing.expectEqual(.on, before.turbo);
    try testing.expectEqualStrings("1", try fake.get("/sys/devices/system/cpu/cpufreq/boost"));

    try testing.expectEqual(0, try fake.run(setup.run, "yes\n"));
    try expectContains(fake.printed(), "  echo 0 | tee /sys/devices/system/cpu/cpufreq/boost\n");
    try testing.expectEqualStrings("0", try fake.get("/sys/devices/system/cpu/cpufreq/boost"));
    try testing.expectEqual(.off, (try fake.state()).turbo);

    try testing.expectEqual(0, try fake.run(restore.run, ""));
    try testing.expectEqualStrings("1", try fake.get("/sys/devices/system/cpu/cpufreq/boost"));
    try expectSameSettings(before, try fake.state());
}

test "a machine already steady is left alone" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{ .turbo = .off, .governors = &.{ "performance", "performance" } });
    defer fake.deinit();
    const before = try fake.state();
    try testing.expectEqual(0, try fake.run(setup.run, "y\n"));
    try expectContains(fake.printed(), "zui-profile: the machine is already steady; nothing to change\n");
    try testing.expect(std.mem.indexOf(u8, fake.printed(), "Change them now?") == null);
    try expectSameSettings(before, try fake.state());
    try testing.expect(!try fake.hasRestoreFile());
}

test "on battery, setup says to run on mains" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{ .turbo = .off, .governors = &.{"performance"}, .battery_status = "Discharging" });
    defer fake.deinit();
    try testing.expectEqual(0, try fake.run(setup.run, "y\n"));
    try expectContains(fake.printed(), "  and you should run on mains");
    try expectContains(fake.printed(), "zui-profile: nothing it can change; run on mains\n");
}

test "setup lists the compositor, a hot thermal zone and throttling" {
    try skipUnlessLinux();
    var fake: FakeMachine = undefined;
    try fake.init(.{});
    defer fake.deinit();
    _ = try fake.run(setup.run, "n\n");
    try expectContains(fake.printed(), "It cannot change these; close or pause them while measuring:\n");
    try expectContains(fake.printed(), "  the compositor, Hyprland: ");
    try expectContains(fake.printed(), "  x86_pkg_temp is at 91.0 °C, within ten degrees of its passive trip point at 95.0 °C\n");
    try expectContains(fake.printed(), "  the CPU was thermally throttled 3 times since boot");
    try testing.expect(std.mem.indexOf(u8, fake.printed(), "acpitz") == null);
}

test "a process stat's CPU time is read after its name" {
    try testing.expectEqual(200, cannot_fix.parseStatTicks("1 (systemd) S 0 1 1 0 -1 4194560 1 2 3 4 120 80 0 0 20"));
    try testing.expectEqual(7, cannot_fix.parseStatTicks("42 (a) (b) c) R 0 1 1 0 -1 0 1 2 3 4 5 2 0 0"));
    try testing.expectEqual(null, cannot_fix.parseStatTicks("42 (short) R 0 1"));
    try testing.expectEqual(null, cannot_fix.parseStatTicks("no name"));
}

test "a process over a twentieth of a core is busy" {
    const before = [_]cannot_fix.ProcessTime{ .{ .pid = 1, .ticks = 100 }, .{ .pid = 7, .ticks = 0 }, .{ .pid = 9, .ticks = 10 }, .{ .pid = 12, .ticks = 0 } };
    const after = [_]cannot_fix.ProcessTime{ .{ .pid = 1, .ticks = 105 }, .{ .pid = 7, .ticks = 6 }, .{ .pid = 9, .ticks = 90 }, .{ .pid = 11, .ticks = 500 }, .{ .pid = 12, .ticks = 50 } };
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const busy = try cannot_fix.busyProcesses(arena_state.allocator(), &before, &after, 1.0, 12);
    try testing.expectEqual(2, busy.len);
    try testing.expectEqual(9, busy[0].pid);
    try testing.expectApproxEqAbs(0.8, busy[0].share_of_core, 1e-9);
    try testing.expectEqual(7, busy[1].pid);
}

test "the compositor is named by its process" {
    try testing.expectEqualStrings("KWin", cannot_fix.compositorOf("kwin_wayland").?);
    try testing.expectEqualStrings("Weston", cannot_fix.compositorOf("weston").?);
    try testing.expectEqual(null, cannot_fix.compositorOf("bash"));
}

test "cores are written as ranges" {
    var buffer: [64]u8 = undefined;
    var writer: Io.Writer = .fixed(&buffer);
    try sysfs.writeCoreRanges(&writer, &.{ 0, 1, 2, 3, 8, 10, 11 });
    try testing.expectEqualStrings("cpu0-3,8,10-11", writer.buffered());
}

test "the restore file is kept in the state directory" {
    var environ: std.process.Environ.Map = .init(testing.allocator);
    defer environ.deinit();
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    if (builtin.os.tag == .windows) {
        try environ.put("LOCALAPPDATA", "C:\\Users\\a\\AppData\\Local");
        try testing.expectEqualStrings("C:\\Users\\a\\AppData\\Local\\zui-profile", try restore_file.directory(arena, &environ));
        return;
    }
    try environ.put("HOME", "/home/a");
    try testing.expectEqualStrings("/home/a/.local/state/zui-profile", try restore_file.directory(arena, &environ));
    try environ.put("XDG_STATE_HOME", "");
    try testing.expectEqualStrings("/home/a/.local/state/zui-profile", try restore_file.directory(arena, &environ));
    try environ.put("XDG_STATE_HOME", "/var/state");
    try testing.expectEqualStrings("/var/state/zui-profile", try restore_file.directory(arena, &environ));
    try testing.expectEqualStrings("/var/state/zui-profile/restore.json", try restore_file.pathIn(arena, try restore_file.directory(arena, &environ)));
}

test "timestamps are UTC to the second" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    try testing.expectEqualStrings("2026-11-28T06:00:00Z", try restore_file.timestamp(arena_state.allocator(), 1795845600));
    const date, const time = restore_file.dateAndTime("2026-11-28T06:00:00Z");
    try testing.expectEqualStrings("2026-11-28", date);
    try testing.expectEqualStrings("06:00", time);
}

const powercfg_list =
    \\
    \\Existing Power Schemes (* Active)
    \\-----------------------------------
    \\Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) *
    \\Power Scheme GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  (High performance)
    \\Power Scheme GUID: a1841308-3541-4fab-bc81-f71556f20b4a  (Power saver)
    \\
;

const powercfg_list_without_high_performance =
    "Vorhandene Energieschemas (* Aktiv)\r\n" ++
    "-----------------------------------\r\n" ++
    "GUID des Energieschemas: 381b4222-f694-41f0-9685-ff5bb260df2e  (Ausbalanciert) *\r\n";

const powercfg_boost_mode =
    \\Power Scheme GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c  (High performance)
    \\  GUID Alias: SCHEME_MIN
    \\  Subgroup GUID: 54533251-82be-4824-96c1-47b60b740d00  (Processor power management)
    \\    GUID Alias: SUB_PROCESSOR
    \\    Power Setting GUID: be337238-0d82-4146-a960-4f3749d470c7  (Processor performance boost mode)
    \\      GUID Alias: PERFBOOSTMODE
    \\      Possible Setting Index: 000
    \\      Possible Setting Friendly Name: Disabled
    \\      Possible Setting Index: 001
    \\      Possible Setting Friendly Name: Enabled
    \\      Possible Setting Index: 002
    \\      Possible Setting Friendly Name: Aggressive
    \\    Current AC Power Setting Index: 0x00000002
    \\    Current DC Power Setting Index: 0x00000001
    \\
;

const powercfg_processor_cap =
    "Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)\r\n" ++
    "  GUID Alias: SCHEME_BALANCED\r\n" ++
    "  Subgroup GUID: 54533251-82be-4824-96c1-47b60b740d00  (Processor power management)\r\n" ++
    "    GUID Alias: SUB_PROCESSOR\r\n" ++
    "    Power Setting GUID: bc5038f7-23e0-4960-96da-33abaf5935ec  (Maximum processor state)\r\n" ++
    "      GUID Alias: PROCTHROTTLEMAX\r\n" ++
    "      Minimum Possible Setting: 0x00000000\r\n" ++
    "      Maximum Possible Setting: 0x00000064\r\n" ++
    "      Possible Settings increment: 0x00000001\r\n" ++
    "      Possible Settings units: %\r\n" ++
    "    Current AC Power Setting Index: 0x00000063\r\n" ++
    "    Current DC Power Setting Index: 0x00000064\r\n";

test "powercfg's plans are read by their GUIDs, in any language" {
    var iterator = powercfg.plans(powercfg_list);
    const balanced = iterator.next().?;
    try testing.expectEqualStrings("381b4222-f694-41f0-9685-ff5bb260df2e", balanced.guid);
    try testing.expectEqualStrings("Balanced", balanced.name);
    try testing.expect(balanced.active);
    const high_performance = iterator.next().?;
    try testing.expectEqualStrings(powercfg.high_performance_plan, high_performance.guid);
    try testing.expectEqualStrings("High performance", high_performance.name);
    try testing.expect(!high_performance.active);
    try testing.expectEqualStrings("Power saver", iterator.next().?.name);
    try testing.expectEqual(null, iterator.next());

    var german = powercfg.plans(powercfg_list_without_high_performance);
    const ausbalanciert = german.next().?;
    try testing.expectEqualStrings("Ausbalanciert", ausbalanciert.name);
    try testing.expect(ausbalanciert.active);
    try testing.expectEqual(null, german.next());
}

test "setup changes High performance where there is one, and the active plan where not" {
    var plans: [3]powercfg.Plan = undefined;
    var iterator = powercfg.plans(powercfg_list);
    for (&plans) |*plan| plan.* = iterator.next().?;
    const choice = setup.choosePlans(&plans).?;
    try testing.expectEqualStrings("Balanced", choice.active.name);
    try testing.expectEqualStrings("High performance", choice.changed.name);

    var german = powercfg.plans(powercfg_list_without_high_performance);
    const only = [_]powercfg.Plan{german.next().?};
    const fallback = setup.choosePlans(&only).?;
    try testing.expectEqualStrings("Ausbalanciert", fallback.changed.name);
    try testing.expectEqual(null, setup.choosePlans(&.{}));

    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const wanted = setup.wantedPowerSettings(powercfg.high_performance_plan);
    const commands = try wanted.commands(arena_state.allocator());
    try testing.expectEqual(5, commands.len);
    try expectEqualWords(&.{ "powercfg", "/setacvalueindex", powercfg.high_performance_plan, "SUB_PROCESSOR", "PERFBOOSTMODE", "0" }, commands[0]);
    try testing.expectEqualStrings("100", commands[3][5]);
    try expectEqualWords(&.{ "powercfg", "/setactive", powercfg.high_performance_plan }, commands[4]);
}

test "powercfg's indices are its last two numbers, on mains and on battery" {
    const boost = powercfg.parseIndices(powercfg_boost_mode).?;
    try testing.expectEqual(2, boost.ac);
    try testing.expectEqual(1, boost.dc);
    try testing.expectEqual(1, boost.forSource(true));
    const cap = powercfg.parseIndices(powercfg_processor_cap).?;
    try testing.expectEqual(99, cap.ac);
    try testing.expectEqual(100, cap.dc);
    try testing.expectEqual(null, powercfg.parseIndices("Invalid Parameters -- try \"/?\" for help"));
}

test "Windows' Turbo Boost follows its boost mode and its cap" {
    try testing.expectEqual(.off, powercfg.turboOf(0, 100));
    try testing.expectEqual(.off, powercfg.turboOf(2, 99));
    try testing.expectEqual(.on, powercfg.turboOf(2, 100));
    try testing.expectEqual(.unknown, powercfg.turboOf(null, 100));
    try testing.expectEqual(.off, powercfg.turboOf(null, 50));
}

test "the elevated copy is given its settings as arguments" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const settings: powercfg.PowerSettings = .{
        .active_plan = "381b4222-f694-41f0-9685-ff5bb260df2e",
        .changed_plan = powercfg.high_performance_plan,
        .boost_mode_ac = 2,
        .boost_mode_dc = 1,
        .processor_cap_ac = 99,
        .processor_cap_dc = 100,
    };
    const arguments = try elevation.powerArguments(arena, settings);
    try testing.expect(elevation.parsePowerArguments(arguments).?.eql(settings));
    try testing.expectEqual(null, elevation.parsePowerArguments(&.{ "setup", "a", "b", "1", "2", "3", "4" }));
    try testing.expectEqual(null, elevation.parsePowerArguments(arguments[0..3]));

    const command = try elevation.powerShellCommand(arena, "C:\\Program Files\\it's\\zui-profile.exe", arguments[0..2]);
    try testing.expectEqualStrings("$process = Start-Process -FilePath 'C:\\Program Files\\it''s\\zui-profile.exe' -ArgumentList 'elevated-power-settings','381b4222-f694-41f0-9685-ff5bb260df2e' -Verb RunAs -Wait -PassThru -WindowStyle Hidden; exit $process.ExitCode", command);
}

test "an unknown command lists the commands" {
    var buffer: [4096]u8 = undefined;
    var writer: Io.Writer = .fixed(&buffer);
    try main.writeUsage(&writer);
    try testing.expectEqualStrings(
        \\usage: zui-profile <command> [<argument>...]
        \\
        \\  report <trace> [--out <dir>]                         reads the trace and writes report.md and report.json beside it, or in <dir>; the trace is kept
        \\  query <trace> <query> [--json]                       answers one query over the trace, as text or as JSON: --top, --zone, --frames, --explain-frame or --compare
        \\  setup                                                reads the machine's state, says what it would change, and changes it on confirmation
        \\  restore                                              puts back what setup changed
        \\  view <trace>                                         writes the trace's reports beside it and opens the viewer on the trace and its analysis
        \\  record --out <session> -- <program> [<argument>...]  runs the program with the profiler on and saves its session (planned: 26-profile:09-scripted-runs)
        \\  run --script <session> -- <program> [<argument>...]  replays a session through the program with the profiler on (planned: 26-profile:09-scripted-runs)
        \\
    , writer.buffered());
}

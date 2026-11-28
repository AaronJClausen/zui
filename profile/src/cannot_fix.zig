const std = @import("std");
const Io = std.Io;
const sysfs = @import("sysfs.zig");

/// The clock ticks `/proc/<pid>/stat` counts CPU time in, which Linux fixes
/// at 100 a second for every program, whatever the kernel's own rate.
const ticks_per_second = 100;

/// A process is busy when it uses more than this share of a core.
const busy_share_of_core = 1.0 / 20.0;

/// A thermal zone this close to a trip point is reported.
const thermal_headroom_millicelsius = 10_000;

pub const ProcessTime = struct {
    pid: u32,
    ticks: u64,
};

pub const BusyProcess = struct {
    pid: u32,
    name: []const u8,
    share_of_core: f64,
};

/// The CPU time, user and system, in a `/proc/<pid>/stat` line: its 14th and
/// 15th fields, counted after the name, which may hold spaces and
/// parentheses of its own.
pub fn parseStatTicks(stat: []const u8) ?u64 {
    const name_end = std.mem.lastIndexOfScalar(u8, stat, ')') orelse return null;
    var fields = std.mem.tokenizeScalar(u8, stat[name_end + 1 ..], ' ');
    var index: usize = 0;
    var ticks: u64 = 0;
    while (fields.next()) |field| : (index += 1) {
        const first_field_after_name = 3;
        const field_number = index + first_field_after_name;
        if (field_number == 14 or field_number == 15) ticks += std.fmt.parseInt(u64, field, 10) catch return null;
        if (field_number == 15) return ticks;
    }
    return null;
}

pub fn processTimes(io: Io, arena: std.mem.Allocator, root: []const u8) ![]const ProcessTime {
    const proc = try sysfs.under(arena, root, "/proc");
    var times: std.ArrayList(ProcessTime) = .empty;
    for (try sysfs.numberedEntries(io, arena, proc, "")) |pid| {
        const stat = sysfs.readTrimmed(io, arena, try std.fmt.allocPrint(arena, "{s}/{d}/stat", .{ proc, pid })) orelse continue;
        try times.append(arena, .{ .pid = pid, .ticks = parseStatTicks(stat) orelse continue });
    }
    return times.items;
}

/// The processes, other than `own_pid`, that used more than a twentieth of
/// a core between the two readings, the busiest first; both are sorted by
/// pid, as `processTimes` gives them.
pub fn busyProcesses(arena: std.mem.Allocator, before: []const ProcessTime, after: []const ProcessTime, elapsed_seconds: f64, own_pid: ?u32) ![]BusyProcess {
    var busy: std.ArrayList(BusyProcess) = .empty;
    if (elapsed_seconds <= 0) return busy.items;
    var before_index: usize = 0;
    for (after) |later| {
        while (before_index < before.len and before[before_index].pid < later.pid) before_index += 1;
        if (before_index == before.len or before[before_index].pid != later.pid) continue;
        if (own_pid) |own| {
            if (later.pid == own) continue;
        }
        const ticks = later.ticks -| before[before_index].ticks;
        const share = @as(f64, @floatFromInt(ticks)) / ticks_per_second / elapsed_seconds;
        if (share > busy_share_of_core) try busy.append(arena, .{ .pid = later.pid, .name = "", .share_of_core = share });
    }
    std.mem.sort(BusyProcess, busy.items, {}, busierFirst);
    return busy.items;
}

fn busierFirst(_: void, a: BusyProcess, b: BusyProcess) bool {
    return a.share_of_core > b.share_of_core;
}

/// Compositors by the name `/proc/<pid>/comm` gives their process.
const compositors = [_]struct { process: []const u8, name: []const u8 }{
    .{ .process = "Hyprland", .name = "Hyprland" },
    .{ .process = "kwin_wayland", .name = "KWin" },
    .{ .process = "kwin_x11", .name = "KWin" },
    .{ .process = "gnome-shell", .name = "Mutter, in GNOME Shell" },
    .{ .process = "mutter", .name = "Mutter" },
    .{ .process = "weston", .name = "Weston" },
    .{ .process = "sway", .name = "Sway" },
    .{ .process = "niri", .name = "niri" },
    .{ .process = "wayfire", .name = "Wayfire" },
    .{ .process = "labwc", .name = "labwc" },
    .{ .process = "river", .name = "river" },
    .{ .process = "cosmic-comp", .name = "COSMIC" },
    .{ .process = "picom", .name = "picom" },
    .{ .process = "compiz", .name = "Compiz" },
    .{ .process = "xfwm4", .name = "xfwm4" },
};

pub fn compositorOf(process_name: []const u8) ?[]const u8 {
    for (compositors) |compositor| {
        if (std.mem.eql(u8, compositor.process, process_name)) return compositor.name;
    }
    return null;
}

fn processName(io: Io, arena: std.mem.Allocator, root: []const u8, pid: u32) ![]const u8 {
    return sysfs.readTrimmed(io, arena, try sysfs.under(arena, root, try std.fmt.allocPrint(arena, "/proc/{d}/comm", .{pid}))) orelse "";
}

/// The first compositor running, by its name.
pub fn findCompositor(io: Io, arena: std.mem.Allocator, root: []const u8) !?[]const u8 {
    for (try sysfs.numberedEntries(io, arena, try sysfs.under(arena, root, "/proc"), "")) |pid| {
        if (compositorOf(try processName(io, arena, root, pid))) |name| return name;
    }
    return null;
}

pub const HotZone = struct {
    name: []const u8,
    millicelsius: i64,
    trip_millicelsius: i64,
    trip_kind: []const u8,
};

/// The thermal zones within ten degrees of a trip point that slows or stops
/// the machine: a `passive`, `hot` or `critical` one. A trip point at or
/// below zero is disabled.
pub fn hotZones(io: Io, arena: std.mem.Allocator, root: []const u8) ![]const HotZone {
    const thermal = try sysfs.under(arena, root, "/sys/class/thermal");
    var hot: std.ArrayList(HotZone) = .empty;
    for (try sysfs.numberedEntries(io, arena, thermal, "thermal_zone")) |zone| {
        const directory = try std.fmt.allocPrint(arena, "{s}/thermal_zone{d}", .{ thermal, zone });
        const millicelsius = sysfs.readSignedNumber(io, arena, try std.fs.path.join(arena, &.{ directory, "temp" })) orelse continue;
        const name = sysfs.readTrimmed(io, arena, try std.fs.path.join(arena, &.{ directory, "type" })) orelse "";
        var nearest: ?HotZone = null;
        var trip: u32 = 0;
        while (true) : (trip += 1) {
            const trip_millicelsius = sysfs.readSignedNumber(io, arena, try std.fmt.allocPrint(arena, "{s}/trip_point_{d}_temp", .{ directory, trip })) orelse break;
            const trip_kind = sysfs.readTrimmed(io, arena, try std.fmt.allocPrint(arena, "{s}/trip_point_{d}_type", .{ directory, trip })) orelse continue;
            const slows = std.mem.eql(u8, trip_kind, "passive") or std.mem.eql(u8, trip_kind, "hot") or std.mem.eql(u8, trip_kind, "critical");
            if (!slows or trip_millicelsius <= 0) continue;
            if (nearest) |found| {
                if (found.trip_millicelsius <= trip_millicelsius) continue;
            }
            nearest = .{ .name = name, .millicelsius = millicelsius, .trip_millicelsius = trip_millicelsius, .trip_kind = trip_kind };
        }
        const zone_nearest = nearest orelse continue;
        if (zone_nearest.trip_millicelsius - millicelsius <= thermal_headroom_millicelsius) try hot.append(arena, zone_nearest);
    }
    return hot.items;
}

/// Lists what `setup` cannot change and should be closed or paused, after
/// watching the processes for `watch`.
pub fn write(io: Io, arena: std.mem.Allocator, root: []const u8, watch: Io.Duration, own_pid: ?u32, thermal_throttling_events: ?u64, writer: *Io.Writer) !void {
    const before = try processTimes(io, arena, root);
    const started = Io.Clock.awake.now(io);
    try io.sleep(watch, .awake);
    const elapsed = started.durationTo(Io.Clock.awake.now(io));
    const after = try processTimes(io, arena, root);
    const elapsed_seconds = @as(f64, @floatFromInt(elapsed.nanoseconds)) / std.time.ns_per_s;
    const busy = try busyProcesses(arena, before, after, elapsed_seconds, own_pid);
    const compositor = try findCompositor(io, arena, root);
    const hot = try hotZones(io, arena, root);
    const throttled = (thermal_throttling_events orelse 0) > 0;

    if (busy.len == 0 and compositor == null and hot.len == 0 and !throttled) {
        try writer.writeAll("Nothing else it watched would disturb a measurement.\n");
        return;
    }
    try writer.writeAll("It cannot change these; close or pause them while measuring:\n");
    for (busy) |process| {
        try writer.print("  {s} (pid {d}) used {d:.0}% of a core while it watched\n", .{ try processName(io, arena, root, process.pid), process.pid, process.share_of_core * 100 });
    }
    if (compositor) |name| try writer.print("  the compositor, {s}: its animations, blur and shadows draw while the application runs\n", .{name});
    for (hot) |zone| {
        try writer.print("  {s} is at {d:.1} °C, within ten degrees of its {s} trip point at {d:.1} °C\n", .{ zone.name, celsius(zone.millicelsius), zone.trip_kind, celsius(zone.trip_millicelsius) });
    }
    if (throttled) try writer.print("  the CPU was thermally throttled {d} times since boot; a run that throttles is not steady\n", .{thermal_throttling_events.?});
}

fn celsius(millicelsius: i64) f64 {
    return @as(f64, @floatFromInt(millicelsius)) / 1000;
}

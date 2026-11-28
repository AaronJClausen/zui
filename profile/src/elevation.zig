const std = @import("std");
const Io = std.Io;
const powercfg = @import("powercfg.zig");
const PowerSettings = powercfg.PowerSettings;
const SavedFile = @import("restore_file.zig").SavedFile;
const sysfs = @import("sysfs.zig");

/// How `setup` and `restore` write what only an administrator may: on
/// Linux, by piping each value into `tee` through `sudo`; on Windows,
/// through an elevated copy of zui-profile.
pub const Elevation = struct {
    /// The command a value is piped into, followed by the files it goes to.
    /// A test names `tee` alone, writing into its own directory.
    tee: []const []const u8,

    pub const sudo: Elevation = .{ .tee = &.{ "sudo", "tee" } };

    /// Writes each file under `root`, one command for each value.
    pub fn writeFiles(elevation: Elevation, io: Io, arena: std.mem.Allocator, root: []const u8, writes: []const SavedFile) !void {
        for (try groupByValue(arena, writes)) |group| {
            var argv: std.ArrayList([]const u8) = .empty;
            try argv.appendSlice(arena, elevation.tee);
            for (group.paths) |path| try argv.append(arena, try sysfs.under(arena, root, path));
            var child = try std.process.spawn(io, .{ .argv = argv.items, .stdin = .pipe, .stdout = .ignore, .stderr = .inherit });
            const stdin = child.stdin.?;
            child.stdin = null;
            const written = stdin.writeStreamingAll(io, try std.fmt.allocPrint(arena, "{s}\n", .{group.value}));
            stdin.close(io);
            const term = try child.wait(io);
            try written;
            if (term != .exited or term.exited != 0) return error.ElevatedWriteFailed;
        }
    }

    /// Writes the commands `writeFiles` runs, as a shell would take them.
    pub fn writeCommands(elevation: Elevation, arena: std.mem.Allocator, writer: *Io.Writer, writes: []const SavedFile) !void {
        for (try groupByValue(arena, writes)) |group| {
            try writer.print("  echo {s} |", .{group.value});
            for (elevation.tee) |word| try writer.print(" {s}", .{word});
            if (group.paths.len == 1) {
                try writer.print(" {s}\n", .{group.paths[0]});
                continue;
            }
            for (group.paths) |path| try writer.print(" \\\n    {s}", .{path});
            try writer.writeByte('\n');
        }
    }
};

const Group = struct {
    value: []const u8,
    paths: []const []const u8,
};

fn groupByValue(arena: std.mem.Allocator, writes: []const SavedFile) ![]const Group {
    var values: std.ArrayList([]const u8) = .empty;
    for (writes) |write| {
        for (values.items) |value| {
            if (std.mem.eql(u8, value, write.value)) break;
        } else try values.append(arena, write.value);
    }
    const groups = try arena.alloc(Group, values.items.len);
    for (groups, values.items) |*group, value| {
        var paths: std.ArrayList([]const u8) = .empty;
        for (writes) |write| {
            if (std.mem.eql(u8, write.value, value)) try paths.append(arena, write.path);
        }
        group.* = .{ .value = value, .paths = paths.items };
    }
    return groups;
}

/// The hidden command the elevated copy of zui-profile runs.
pub const elevated_power_command = "elevated-power-settings";

pub fn powerArguments(arena: std.mem.Allocator, settings: PowerSettings) ![]const []const u8 {
    return arena.dupe([]const u8, &.{
        elevated_power_command,
        settings.active_plan,
        settings.changed_plan,
        try std.fmt.allocPrint(arena, "{d}", .{settings.boost_mode_ac}),
        try std.fmt.allocPrint(arena, "{d}", .{settings.boost_mode_dc}),
        try std.fmt.allocPrint(arena, "{d}", .{settings.processor_cap_ac}),
        try std.fmt.allocPrint(arena, "{d}", .{settings.processor_cap_dc}),
    });
}

/// The settings `powerArguments` gave, or null when they are not its.
pub fn parsePowerArguments(arguments: []const []const u8) ?PowerSettings {
    if (arguments.len != 7 or !std.mem.eql(u8, arguments[0], elevated_power_command)) return null;
    if (!powercfg.isGuid(arguments[1]) or !powercfg.isGuid(arguments[2])) return null;
    var numbers: [4]u32 = undefined;
    for (&numbers, arguments[3..]) |*number, text| number.* = std.fmt.parseInt(u32, text, 10) catch return null;
    return .{
        .active_plan = arguments[1],
        .changed_plan = arguments[2],
        .boost_mode_ac = numbers[0],
        .boost_mode_dc = numbers[1],
        .processor_cap_ac = numbers[2],
        .processor_cap_dc = numbers[3],
    };
}

/// The PowerShell command that starts `executable` elevated, through
/// Windows' consent prompt, and waits for it.
pub fn powerShellCommand(arena: std.mem.Allocator, executable: []const u8, arguments: []const []const u8) ![]const u8 {
    var command: Io.Writer.Allocating = .init(arena);
    const writer = &command.writer;
    try writer.writeAll("$process = Start-Process -FilePath ");
    try writeQuoted(writer, executable);
    try writer.writeAll(" -ArgumentList ");
    for (arguments, 0..) |argument, index| {
        if (index > 0) try writer.writeByte(',');
        try writeQuoted(writer, argument);
    }
    try writer.writeAll(" -Verb RunAs -Wait -PassThru -WindowStyle Hidden; exit $process.ExitCode");
    return command.written();
}

fn writeQuoted(writer: *Io.Writer, text: []const u8) Io.Writer.Error!void {
    try writer.writeByte('\'');
    for (text) |character| {
        if (character == '\'') try writer.writeByte('\'');
        try writer.writeByte(character);
    }
    try writer.writeByte('\'');
}

/// Applies the settings through an elevated copy of this executable.
pub fn applyPowerElevated(io: Io, arena: std.mem.Allocator, settings: PowerSettings) !void {
    const executable = try std.process.executablePathAlloc(io, arena);
    const command = try powerShellCommand(arena, executable, try powerArguments(arena, settings));
    var child = try std.process.spawn(io, .{ .argv = &.{ "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command } });
    const term = try child.wait(io);
    if (term != .exited or term.exited != 0) return error.ElevatedWriteFailed;
}

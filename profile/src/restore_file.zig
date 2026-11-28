const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const PowerSettings = @import("powercfg.zig").PowerSettings;

/// A file's value as `setup` found it, its path absolute on the machine.
pub const SavedFile = struct {
    path: []const u8,
    value: []const u8,
};

/// What `setup` found before it changed anything, and `restore` puts back.
pub const Saved = struct {
    /// UTC, as `2026-11-28T06:00:00Z`.
    set_up_at: []const u8,
    /// Linux: each file `setup` changes.
    files: []const SavedFile = &.{},
    /// Windows: the power plan and its settings.
    power: ?PowerSettings = null,
};

/// The directory the restore file is kept in: `$XDG_STATE_HOME/zui-profile`,
/// `~/.local/state/zui-profile` without it, and on Windows
/// `%LOCALAPPDATA%\zui-profile`.
pub fn directory(arena: std.mem.Allocator, environ: *const std.process.Environ.Map) ![]const u8 {
    if (builtin.os.tag == .windows) {
        const local_app_data = nonEmpty(environ.get("LOCALAPPDATA")) orelse return error.NoLocalAppData;
        return std.fs.path.join(arena, &.{ local_app_data, "zui-profile" });
    }
    if (nonEmpty(environ.get("XDG_STATE_HOME"))) |state_home| return std.fs.path.join(arena, &.{ state_home, "zui-profile" });
    const home = nonEmpty(environ.get("HOME")) orelse return error.NoHome;
    return std.fs.path.join(arena, &.{ home, ".local", "state", "zui-profile" });
}

fn nonEmpty(value: ?[]const u8) ?[]const u8 {
    const text = value orelse return null;
    return if (text.len == 0) null else text;
}

pub fn pathIn(arena: std.mem.Allocator, restore_directory: []const u8) ![]const u8 {
    return std.fs.path.join(arena, &.{ restore_directory, "restore.json" });
}

/// The saved state, or null when there is no restore file.
pub fn load(io: Io, arena: std.mem.Allocator, path: []const u8) !?Saved {
    const contents = Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(1 << 20)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    return try std.json.parseFromSliceLeaky(Saved, arena, contents, .{ .ignore_unknown_fields = true, .allocate = .alloc_always });
}

pub fn save(io: Io, arena: std.mem.Allocator, path: []const u8, saved: Saved) !void {
    if (std.fs.path.dirname(path)) |parent| try Io.Dir.cwd().createDirPath(io, parent);
    const json = try std.json.Stringify.valueAlloc(arena, saved, .{ .whitespace = .indent_2 });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = json });
}

pub fn remove(io: Io, path: []const u8) !void {
    try Io.Dir.cwd().deleteFile(io, path);
}

/// `seconds` since the Unix epoch as UTC, `2026-11-28T06:00:00Z`.
pub fn timestamp(arena: std.mem.Allocator, seconds: i64) ![]const u8 {
    const epoch_seconds: std.time.epoch.EpochSeconds = .{ .secs = @intCast(@max(seconds, 0)) };
    const year_day = epoch_seconds.getEpochDay().calculateYearDay();
    const month_day = year_day.calculateMonthDay();
    const day_seconds = epoch_seconds.getDaySeconds();
    return std.fmt.allocPrint(arena, "{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
        year_day.year,
        month_day.month.numeric(),
        month_day.day_index + 1,
        day_seconds.getHoursIntoDay(),
        day_seconds.getMinutesIntoHour(),
        day_seconds.getSecondsIntoMinute(),
    });
}

/// The date and the time to the minute of a timestamp `timestamp` wrote,
/// or the whole text and nothing when it is not one.
pub fn dateAndTime(set_up_at: []const u8) struct { []const u8, []const u8 } {
    if (set_up_at.len < 16 or set_up_at[10] != 'T') return .{ set_up_at, "an unknown time" };
    return .{ set_up_at[0..10], set_up_at[11..16] };
}

pub fn writeUnrestored(writer: *Io.Writer, saved: Saved) Io.Writer.Error!void {
    const date, const time = dateAndTime(saved.set_up_at);
    try writer.print("zui-profile: the machine was set up on {s} at {s} and not restored; run zui-profile restore first\n", .{ date, time });
}

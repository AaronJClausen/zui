const std = @import("std");
const builtin = @import("builtin");
const Context = @import("context.zig").Context;
const report_command = @import("report_command.zig");

pub const usage = "view <trace>";

pub const viewer_name = "zui-profile-viewer" ++ builtin.target.exeFileExt();

/// Returns the viewer's exit status. Without the viewer, says how to build it
/// and exits with status 1.
pub fn run(context: *const Context, arguments: []const []const u8) !u8 {
    if (arguments.len != 1 or std.mem.startsWith(u8, arguments[0], "--")) {
        try context.out.print("usage: zui-profile {s}\n", .{usage});
        return 2;
    }
    const path = arguments[0];
    const bytes = try report_command.readTrace(context, path) orelse return 1;
    const analyzed = try report_command.analyzeOrRefuse(context, path, bytes) orelse return 1;
    const directory = std.fs.path.dirname(path) orelse ".";
    try report_command.writeReports(context.io, context.arena, &analyzed.report, directory);
    const report_path = try std.fs.path.join(context.arena, &.{ directory, "report.json" });
    try context.out.print("zui-profile: wrote {s}{c}report.md and report.json, {d} findings\n", .{ directory, std.fs.path.sep, analyzed.report.findings.len });
    try context.out.flush();

    const argv = [_][]const u8{ context.viewer, path, report_path };
    var viewer = std.process.spawn(context.io, .{ .argv = &argv }) catch |err| switch (err) {
        error.FileNotFound => {
            try context.out.print("zui-profile: {s} is neither beside zui-profile nor on the PATH; build it with zig build profile-viewer in hosts/native, then run: {s} {s} {s}\n", .{ viewer_name, viewer_name, path, report_path });
            return 1;
        },
        else => |other| return other,
    };
    return switch (try viewer.wait(context.io)) {
        .exited => |status| status,
        else => 1,
    };
}

/// Beside this executable when it is there, else the bare name for the `PATH`.
pub fn locateViewer(io: std.Io, arena: std.mem.Allocator) ![]const u8 {
    const own_directory = std.process.executableDirPathAlloc(io, arena) catch return viewer_name;
    const beside = try std.fs.path.join(arena, &.{ own_directory, viewer_name });
    std.Io.Dir.cwd().access(io, beside, .{}) catch return viewer_name;
    return beside;
}

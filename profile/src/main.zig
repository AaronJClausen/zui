const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Context = @import("context.zig").Context;
const elevation = @import("elevation.zig");
const powercfg = @import("powercfg.zig");
const planned = @import("planned.zig");
const query = @import("query.zig");
const report_command = @import("report_command.zig");
const restore = @import("restore.zig");
const restore_file = @import("restore_file.zig");
const setup = @import("setup.zig");
const view = @import("view.zig");

/// One of zui-profile's commands. Each runs on the arguments after its
/// name and returns the process's exit status.
pub const Command = struct {
    name: []const u8,
    usage: []const u8,
    summary: []const u8,
    run: *const fn (context: *const Context, arguments: []const []const u8) anyerror!u8,
};

pub const commands = [_]Command{
    .{ .name = "report", .usage = report_command.usage, .summary = "reads the trace and writes report.md and report.json beside it, or in <dir>; the trace is kept", .run = report_command.run },
    .{ .name = "query", .usage = query.usage, .summary = "answers one query over the trace, as text or as JSON: --top, --zone, --frames, --explain-frame or --compare", .run = query.run },
    .{ .name = "setup", .usage = "setup", .summary = "reads the machine's state, says what it would change, and changes it on confirmation", .run = setup.run },
    .{ .name = "restore", .usage = "restore", .summary = "puts back what setup changed", .run = restore.run },
    .{ .name = "view", .usage = view.usage, .summary = "writes the trace's reports beside it and opens the viewer on the trace and its analysis", .run = view.run },
    .{ .name = "record", .usage = "record --out <session> -- <program> [<argument>...]", .summary = "runs the program with the profiler on and saves its session (planned: 26-profile:09-scripted-runs)", .run = planned.scriptedRuns },
    .{ .name = "run", .usage = "run --script <session> -- <program> [<argument>...]", .summary = "replays a session through the program with the profiler on (planned: 26-profile:09-scripted-runs)", .run = planned.scriptedRuns },
};

pub fn writeUsage(writer: *Io.Writer) Io.Writer.Error!void {
    try writer.writeAll("usage: zui-profile <command> [<argument>...]\n\n");
    var widest: usize = 0;
    for (commands) |command| widest = @max(widest, command.usage.len);
    for (commands) |command| {
        try writer.print("  {s}", .{command.usage});
        try writer.splatByteAll(' ', widest - command.usage.len + 2);
        try writer.print("{s}\n", .{command.summary});
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const terminated_arguments = try init.minimal.args.toSlice(arena);
    const arguments = try arena.alloc([]const u8, terminated_arguments.len);
    for (arguments, terminated_arguments) |*argument, terminated| argument.* = terminated;
    const command_name: []const u8 = if (arguments.len > 1) arguments[1] else "";
    const command_arguments: []const []const u8 = if (arguments.len > 2) arguments[2..] else &.{};

    if (builtin.os.tag == .windows) {
        if (elevation.parsePowerArguments(if (arguments.len > 1) arguments[1..] else &.{})) |settings| {
            powercfg.apply(io, arena, settings) catch std.process.exit(1);
            return;
        }
    }

    var stdout_buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout.interface;
    const command = for (commands) |command| {
        if (std.mem.eql(u8, command.name, command_name)) break command;
    } else {
        try writeUsage(out);
        try out.flush();
        std.process.exit(2);
    };

    var stdin_buffer: [256]u8 = undefined;
    var stdin = Io.File.stdin().readerStreaming(io, &stdin_buffer);
    const context: Context = .{
        .io = io,
        .arena = arena,
        .root = "/",
        .restore_path = try restore_file.pathIn(arena, try restore_file.directory(arena, init.environ_map)),
        .elevation = .sudo,
        .answers = &stdin.interface,
        .out = out,
        .process_watch = .fromSeconds(1),
        .own_pid = if (builtin.os.tag == .linux) @intCast(std.os.linux.getpid()) else null,
        .viewer = try view.locateViewer(io, arena),
    };
    const status = command.run(&context, command_arguments) catch |err| {
        try out.print("zui-profile: {s} failed: {t}\n", .{ command.name, err });
        try out.flush();
        std.process.exit(1);
    };
    try out.flush();
    std.process.exit(status);
}

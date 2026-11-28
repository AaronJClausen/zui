const std = @import("std");
const Io = std.Io;
const format = @import("zui_profile").format;
const Context = @import("context.zig").Context;
const markdown = @import("markdown.zig");
const report = @import("report.zig");

pub const usage = "report <trace> [--out <dir>]";

/// The largest trace read: a run of hours at the default capacities.
const most_trace_bytes = 8 << 30;

/// Reads the trace a command names, or says why it cannot.
pub fn readTrace(context: *const Context, path: []const u8) !?[]const u8 {
    return Io.Dir.cwd().readFileAlloc(context.io, path, context.arena, .limited(most_trace_bytes)) catch |err| {
        try context.out.print("zui-profile: cannot read {s}: {t}\n", .{ path, err });
        return null;
    };
}

/// Analyzes the trace `bytes` read from `path`, or says why it refuses.
pub fn analyzeOrRefuse(context: *const Context, path: []const u8, bytes: []const u8) !?report.Analyzed {
    return report.analyze(context.arena, context.io, bytes, std.fs.path.basename(path)) catch |err| switch (err) {
        error.NotATrace, error.UnknownVersion => |refused| {
            try format.writeRefusal(context.out, path, bytes, refused);
            try context.out.writeByte('\n');
            return null;
        },
        error.NoRunSection => {
            try context.out.print("zui-profile: {s} does not begin with a RUN section\n", .{path});
            return null;
        },
        else => |other| return other,
    };
}

pub fn run(context: *const Context, arguments: []const []const u8) !u8 {
    var trace_path: ?[]const u8 = null;
    var out_directory: ?[]const u8 = null;
    var index: usize = 0;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        if (std.mem.eql(u8, argument, "--out") and index + 1 < arguments.len) {
            index += 1;
            out_directory = arguments[index];
        } else if (trace_path == null and !std.mem.startsWith(u8, argument, "--")) {
            trace_path = argument;
        } else {
            try context.out.print("usage: zui-profile {s}\n", .{usage});
            return 2;
        }
    }
    const path = trace_path orelse {
        try context.out.print("usage: zui-profile {s}\n", .{usage});
        return 2;
    };
    const bytes = try readTrace(context, path) orelse return 1;
    const analyzed = try analyzeOrRefuse(context, path, bytes) orelse return 1;
    const directory = out_directory orelse std.fs.path.dirname(path) orelse ".";
    try writeReports(context.io, context.arena, &analyzed.report, directory);
    try context.out.print("zui-profile: wrote {s}{c}report.md and report.json, {d} findings\n", .{ directory, std.fs.path.sep, analyzed.report.findings.len });
    return 0;
}

/// Writes `report.md` and `report.json` into `directory`, made if need be.
pub fn writeReports(io: Io, arena: std.mem.Allocator, analyzed_report: *const report.Report, directory: []const u8) !void {
    try Io.Dir.cwd().createDirPath(io, directory);
    var written: Io.Writer.Allocating = .init(arena);
    try markdown.write(analyzed_report, &written.writer);
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(arena, &.{ directory, "report.md" }), .data = written.written() });
    written.clearRetainingCapacity();
    try report.writeJson(analyzed_report, &written.writer);
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fs.path.join(arena, &.{ directory, "report.json" }), .data = written.written() });
}

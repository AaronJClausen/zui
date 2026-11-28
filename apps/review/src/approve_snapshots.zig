const std = @import("std");
const scripted = @import("scripted.zig");

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len != 2) {
        std.log.err("approve-snapshots takes the directory to write the snapshots into", .{});
        return error.UnknownArgument;
    }
    var directory = try std.Io.Dir.cwd().createDirPathOpen(init.io, arguments[1], .{});
    defer directory.close(init.io);

    const harness = try init.gpa.create(scripted.Harness);
    defer init.gpa.destroy(harness);
    harness.* = .{ .gpa = init.gpa, .io = init.io };
    try harness.init();
    defer harness.deinit();

    var verdicts: std.Io.Writer.Allocating = .init(init.gpa);
    defer verdicts.deinit();
    var markdown: std.Io.Writer.Allocating = .init(init.gpa);
    defer markdown.deinit();
    var html: std.Io.Writer.Allocating = .init(init.gpa);
    defer html.deinit();
    try scripted.runAndWrite(harness, .{ .verdicts = &verdicts.writer, .markdown = &markdown.writer, .html = &html.writer });

    for ([_]struct { []const u8, []const u8 }{
        .{ "session.verdicts.zon", verdicts.written() },
        .{ "session.markdown.txt", markdown.written() },
        .{ "session.html", html.written() },
    }) |snapshot| {
        try directory.writeFile(init.io, .{ .sub_path = snapshot[0], .data = snapshot[1] });
        std.log.info("wrote {s}", .{snapshot[0]});
    }
}

//! Examines every `zui_widgets`, `zui_widgets_data` and
//! `zui_widgets_views` permutation at `glance` against a verdict file, prints each one stale, unanswered,
//! flagged or failing the audit, and fails when there is one:
//!
//! ```sh
//! zig build check-verdicts -- review.zon                   # fail on a permutation that needs work
//! zig build check-verdicts -- review.zon --report review   # and write review/review.md and review/review.html
//! ```

const std = @import("std");
const zui_design = @import("zui_design");
const zui_review = @import("zui_review");
const zui_truetype = @import("zui_truetype");

const Reviewed = zui_review.Catalog(zui_review.widget_components, .glance);
const Examined = zui_review.Examination(Reviewed, zui_truetype.Text);

const verdict_capacity = 2048;
const finding_capacity = 8192;

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const usage = "check-verdicts takes a verdict file, and --report <dir> to write the report there";
    if (arguments.len != 2 and !(arguments.len == 4 and std.mem.eql(u8, arguments[2], "--report"))) {
        std.log.err("{s}", .{usage});
        return error.UnknownArgument;
    }
    const gpa = init.gpa;
    const io = init.io;

    const examination = try gpa.create(Examined);
    defer gpa.destroy(examination);
    const finding_room = try gpa.alloc(zui_review.StoredFinding, finding_capacity);
    defer gpa.free(finding_room);
    try examination.init(gpa, io, finding_room);
    defer examination.deinit(gpa);
    examination.examineAll(zui_design.default);

    const verdict_room = try gpa.alloc(zui_review.Verdict, verdict_capacity);
    defer gpa.free(verdict_room);
    var verdicts: zui_review.Verdicts = .init(verdict_room);
    const source = try std.Io.Dir.cwd().readFileAllocOptions(io, arguments[1], gpa, .limited(64 << 20), .of(u8), 0);
    defer gpa.free(source);
    const outcome = verdicts.read(source);
    if (outcome.problem) |problem| {
        std.log.err("{s}:{d}:{d}: expected {s}", .{ arguments[1], problem.line, problem.column, problem.expected });
        std.process.exit(2);
    }

    var hashes: [Reviewed.count]u64 = undefined;
    for (&hashes, examination.results) |*hash, result| hash.* = result.hash;
    const session: zui_review.Session(Reviewed) = .{ .verdicts = &verdicts, .hashes = &hashes };

    var stderr_buffer: [4096]u8 = undefined;
    var stderr = std.Io.File.stderr().writer(io, &stderr_buffer);
    const summary = try zui_review.writeCheck(Reviewed, examination, &session, &stderr.interface);
    try stderr.interface.flush();

    if (arguments.len == 4) {
        var directory = try std.Io.Dir.cwd().createDirPathOpen(io, arguments[3], .{});
        defer directory.close(io);
        var report: std.Io.Writer.Allocating = .init(gpa);
        defer report.deinit();
        try zui_review.writeMarkdownReport(Reviewed, examination, &session, &report.writer, .{});
        try directory.writeFile(io, .{ .sub_path = "review.md", .data = report.written() });
        report.clearRetainingCapacity();
        try zui_review.writeHtmlReport(Reviewed, examination, &session, &report.writer, .{});
        try directory.writeFile(io, .{ .sub_path = "review.html", .data = report.written() });
    }
    if (!summary.passes()) std.process.exit(1);
}

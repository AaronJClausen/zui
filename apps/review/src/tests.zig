const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_review = @import("zui_review");
const review_snapshots = @import("review_snapshots");
const scripted = @import("scripted.zig");

const testing = std.testing;
const io = if (builtin.os.tag == .freestanding) std.Io.failing else testing.io;
const Review = scripted.Review;
const Reviewed = Review.Reviewed;

fn startedHarness() !*scripted.Harness {
    const harness = try testing.allocator.create(scripted.Harness);
    errdefer testing.allocator.destroy(harness);
    harness.* = .{ .gpa = testing.allocator, .io = io };
    try harness.init();
    return harness;
}

fn stopHarness(harness: *scripted.Harness) void {
    harness.deinit();
    testing.allocator.destroy(harness);
}

fn componentNamed(name: []const u8) usize {
    for (0..Reviewed.component_count) |component| {
        if (std.mem.eql(u8, Reviewed.componentName(component), name)) return component;
    }
    unreachable;
}

test "a scripted session keeps its verdicts, and a changed token makes stale exactly the permutations it touched" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    var verdicts: std.Io.Writer.Allocating = .init(testing.allocator);
    defer verdicts.deinit();
    var markdown: std.Io.Writer.Allocating = .init(testing.allocator);
    defer markdown.deinit();
    var html: std.Io.Writer.Allocating = .init(testing.allocator);
    defer html.deinit();

    scripted.run(harness);
    const review = &harness.review;
    const answered = review.session().counts();
    try testing.expectEqual(Reviewed.count - 2, answered.accepted);
    try testing.expectEqual(2, answered.flagged);
    try testing.expectEqual(0, answered.stale + answered.unanswered);
    try testing.expectEqual(.flagged, review.session().status(2));
    const remarked = review.session().verdictOf(4).?;
    try testing.expectEqual(.flagged, remarked.judgement);
    try testing.expectEqualStrings("The label crowds the edge", remarked.remark());
    try testing.expectEqual(zui.Rect{ .x = 20, .y = 16, .width = 160, .height = 48 }, remarked.region.?);
    try testing.expect(review.diagnosticsOk());

    try review.writeVerdicts(&verdicts.writer);
    try testing.expectEqualStrings(review_snapshots.of("session.verdicts.zon"), verdicts.written());

    var room: [64]zui_review.Verdict = undefined;
    var read_back: zui_review.Verdicts = .init(&room);
    const source = try testing.allocator.dupeZ(u8, verdicts.written());
    defer testing.allocator.free(source);
    const outcome = read_back.read(source);
    try testing.expectEqual(null, outcome.problem);
    try testing.expectEqual(Reviewed.count, outcome.in_file);
    var rewritten: std.Io.Writer.Allocating = .init(testing.allocator);
    defer rewritten.deinit();
    try read_back.write(&rewritten.writer);
    try testing.expectEqualStrings(verdicts.written(), rewritten.written());

    var hashes_before: [Reviewed.count]u64 = undefined;
    for (&hashes_before, review.examination().results) |*hash, result| hash.* = result.hash;
    review.examine(scripted.restyled());
    const chip = componentNamed("zui_widgets.previews.Chip");
    var stale: usize = 0;
    for (0..Reviewed.count) |index| {
        const is_stale = review.session().status(index) == .stale;
        stale += @intFromBool(is_stale);
        try testing.expectEqual(hashes_before[index] != review.examination().results[index].hash, is_stale);
        try testing.expectEqual(Reviewed.componentOf(index) == chip, is_stale);
    }
    try testing.expectEqual(Reviewed.starts[chip + 1] - Reviewed.starts[chip], stale);

    try review.writeMarkdown(&markdown.writer, .{});
    try testing.expectEqualStrings(review_snapshots.of("session.markdown.txt"), markdown.written());
    try review.writeHtml(&html.writer, .{});
    try testing.expectEqualStrings(review_snapshots.of("session.html"), html.written());

    var check: std.Io.Writer.Allocating = .init(testing.allocator);
    defer check.deinit();
    const summary = try zui_review.writeCheck(Reviewed, review.examination(), review.session(), &check.writer);
    try testing.expect(!summary.passes());
    try testing.expectEqual(stale, summary.asked);
    try testing.expect(std.mem.endsWith(u8, check.written(), "; the review fails\n"));
}

test "a session asks again about a permutation whose verdict is stale, and accepting it makes the review pass for that permutation" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    scripted.run(harness);
    harness.review.examine(scripted.restyled());
    const first_stale = harness.review.session().nextAsked(Reviewed.count - 1).?;
    try testing.expectEqual(.stale, harness.review.session().status(first_stale));
    harness.review.session().cursor = first_stale;
    harness.press(.y, "y");
    try testing.expectEqual(.accepted, harness.review.session().status(first_stale));
    try testing.expect(harness.review.session().cursor != first_stale);
}

test "brackets choose an axis, and up and down move along it to the nearest permutation" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    harness.frame(&.{});
    const session = harness.review.session();
    try testing.expectEqual(0, session.cursor);
    harness.press(.down, null);
    try testing.expectEqual(Reviewed.starts[1], session.cursor);
    harness.press(.up, null);
    try testing.expectEqual(0, session.cursor);
    harness.press(.right_bracket, "]");
    try testing.expectEqual(.theme, session.selector);
    harness.press(.down, null);
    try testing.expectEqual(zui_design.Axes{ .theme = .dark }, Reviewed.permutation(session.cursor).axes);
    harness.press(.left_bracket, "[");
    harness.press(.left_bracket, "[");
    try testing.expectEqual(.preview, session.selector);
    harness.press(.down, null);
    try testing.expectEqual(1, Reviewed.permutation(session.cursor).preview);
    try testing.expectEqual(zui_design.Axes{}, Reviewed.permutation(session.cursor).axes);
    harness.press(.right, null);
    harness.press(.left, null);
    try testing.expectEqual(1, Reviewed.permutation(session.cursor).preview);
    try testing.expectEqual(0, session.counts().accepted);
}

test "a remark is dropped with Escape, and typing in one reaches neither the review's keys nor the stage" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    harness.frame(&.{});
    harness.press(.r, "r");
    harness.press(.y, "y");
    harness.press(.backspace, null);
    harness.frame(&.{.{ .text = "ok" }});
    try testing.expectEqualStrings("ok", harness.review.session().draft.?.text());
    harness.press(.escape, null);
    try testing.expectEqual(null, harness.review.session().draft);
    try testing.expectEqual(Reviewed.count, harness.review.session().counts().unanswered);
}

test "examining twice hashes every permutation the same" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    var first: [Reviewed.count]u64 = undefined;
    for (&first, harness.review.examination().results) |*hash, result| hash.* = result.hash;
    harness.review.examine(zui_design.default);
    for (first, harness.review.examination().results) |hash, result| try testing.expectEqual(hash, result.hash);
    var distinct: usize = 0;
    for (first, 0..) |hash, index| distinct += @intFromBool(std.mem.indexOfScalar(u64, first[0..index], hash) == null);
    try testing.expect(distinct > Reviewed.count / 2);
}

test "verdicts past the room are left out and counted, and a long remark is cut at a character" {
    var room: [2]zui_review.Verdict = undefined;
    var verdicts: zui_review.Verdicts = .init(&room);
    try testing.expect(verdicts.put(.{ .key = "b/x/k", .hash = 2, .judgement = .accepted }));
    try testing.expect(verdicts.put(.{ .key = "a/x/k", .hash = 1, .judgement = .flagged, .remark = "x" ++ "é" ** 200 }));
    try testing.expect(!verdicts.put(.{ .key = "c/x/k", .hash = 3, .judgement = .accepted }));
    try testing.expect(verdicts.put(.{ .key = "b/x/k", .hash = 4, .judgement = .flagged }));
    try testing.expect(!verdicts.put(.{ .key = "k" ** (zui_review.max_key_bytes + 1), .hash = 5, .judgement = .accepted }));
    try testing.expectEqual(1, verdicts.dropped);
    try testing.expectEqual(1, verdicts.keys_too_long);
    try testing.expectEqual(1, verdicts.remarks_cut);
    try testing.expectEqualStrings("a/x/k", verdicts.slice()[0].key());
    try testing.expectEqual(4, verdicts.find("b/x/k").?.hash);
    try testing.expectEqual(255, verdicts.find("a/x/k").?.remark().len);

    var source_room: [4096]u8 = undefined;
    var source: std.Io.Writer = .fixed(&source_room);
    try source.writeAll(".{ .verdicts = .{ ");
    for ([_][]const u8{ "a", "b", "c", "d" }) |name| try source.print(".{{ .key = \"{s}/x/k\", .hash = 0x10, .judgement = .accepted }}, ", .{name});
    try source.writeAll("} }");
    try source.writeByte(0);
    const outcome = verdicts.read(source.buffered()[0 .. source.buffered().len - 1 :0]);
    try testing.expectEqual(null, outcome.problem);
    try testing.expectEqual(4, outcome.in_file);
    try testing.expectEqual(2, verdicts.len);
    try testing.expectEqual(2, verdicts.dropped);
}

test "a file that is not a verdict file keeps the verdicts before the problem and says where it is" {
    var room: [4]zui_review.Verdict = undefined;
    var verdicts: zui_review.Verdicts = .init(&room);
    const source =
        \\.{
        \\    .verdicts = .{
        \\        .{ .key = "a/x/k", .hash = 0x1, .judgement = .accepted, .remark = "fine \u{2713}", .region = .{ 1, 2, 3.5, 4 } },
        \\        .{ .key = "b/x/k", .hash = 0x2, .judgement = .maybe },
        \\    },
        \\}
    ;
    const outcome = verdicts.read(source);
    try testing.expectEqual(1, verdicts.len);
    try testing.expectEqualStrings("fine \u{2713}", verdicts.slice()[0].remark());
    try testing.expectEqual(zui.Rect{ .x = 1, .y = 2, .width = 3.5, .height = 4 }, verdicts.slice()[0].region.?);
    const problem = outcome.problem.?;
    try testing.expectEqual(4, problem.line);
    try testing.expectEqual(55, problem.column);
    try testing.expectEqualStrings("`.accepted` or `.flagged`", problem.expected);

    try testing.expectEqual(null, verdicts.read(".{}").problem);
    try testing.expectEqual(0, verdicts.len);
    try testing.expect(verdicts.read(".{ .verdicts = .{ .{ .key = \"a\" } } }").problem != null);
}

test "options name the target's files" {
    const options = try zui_review.Options.parse(&.{ "review", "--verdicts", "review.zon", "--report", "out", "--frames", "4" });
    try testing.expectEqualStrings("review.zon", options.verdicts_path.?);
    try testing.expectEqualStrings("out", options.report_directory.?);
    try testing.expectEqual(4, options.frame_limit.?);
    try testing.expect(!options.hidden);
    try testing.expect((try zui_review.Options.parse(&.{ "review", "--images", "images" })).hidden);
    try testing.expectError(error.UnknownArgument, zui_review.Options.parse(&.{ "review", "--level" }));
}

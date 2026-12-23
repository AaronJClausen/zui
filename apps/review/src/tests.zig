const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const zui_review = @import("zui_review");
const zui_testing = @import("zui_testing");
const zui_themes = @import("zui_themes");
const zui_truetype = @import("zui_truetype");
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
    try testing.expectEqual(Reviewed.count, outcome.verdicts_in_file);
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

test "a remark typed past its room is cut and counted" {
    const harness = try startedHarness();
    defer stopHarness(harness);
    harness.frame(&.{});
    harness.press(.r, "r");
    harness.frame(&.{.{ .text = "x" ** (zui_review.max_remark_bytes + 44) }});
    harness.press(.enter, null);
    try testing.expectEqual(null, harness.review.session().draft);
    try testing.expectEqual(1, harness.review.storage.verdicts.remarks_cut);
    try testing.expectEqual(zui_review.max_remark_bytes, harness.review.session().verdictOf(0).?.remark().len);
}

test "the host's environment the review drops is exactly the environment it sets" {
    const Tag = std.meta.Tag(zui.EnvironmentChange);
    const set_by_review = [_]Tag{ .theme, .contrast, .text_scale, .reduced_motion, .reduced_transparency, .direction, .accent };
    for (std.enums.values(Tag)) |tag| {
        const expected = std.mem.indexOfScalar(Tag, &set_by_review, tag) != null;
        try testing.expectEqual(expected, zui_review.setsEnvironmentTag(tag));
    }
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

test "every component's glance permutations pass the audit in zui's default and in each of zui_themes' designs, at every border width" {
    const WidgetPermutations = zui_review.Catalog(zui_review.widget_components, .glance);
    try testing.expect(every_design.len >= 10);
    inline for (.{ WidgetPermutations, AtBorderWidth(WidgetPermutations, .none), AtBorderWidth(WidgetPermutations, .thick) }) |Catalogued| {
        try zui_testing.expectEach(io, every_design.len, {}, GlanceAudit(Catalogued).expectCleanIn);
    }
}

const every_design: []const zui.design.Design = listed: {
    var listed: []const zui.design.Design = &.{zui_design.default};
    for (@typeInfo(zui_themes).@"struct".decls) |declaration| {
        const declared = @field(zui_themes, declaration.name);
        if (@TypeOf(declared) == zui.design.Design) listed = listed ++ .{declared};
    }
    break :listed listed;
};

fn AtBorderWidth(comptime Catalogued: type, comptime step: zui_design.BorderWidthStep) type {
    return struct {
        pub const count = Catalogued.count;
        pub const componentName = Catalogued.componentName;
        pub const componentOf = Catalogued.componentOf;
        pub const openStage = Catalogued.openStage;
        pub const declare = Catalogued.declare;

        pub fn permutation(index: usize) zui_design.Permutation {
            var at_step = Catalogued.permutation(index);
            at_step.axes.border_width = step;
            return at_step;
        }
    };
}

fn GlanceAudit(comptime Catalogued: type) type {
    return struct {
        fn expectCleanIn(_: void, design_index: usize) !void {
            const design = every_design[design_index];
            const examination = try testing.allocator.create(zui_review.Examination(Catalogued, zui_truetype.Text));
            defer testing.allocator.destroy(examination);
            const finding_room = try testing.allocator.alloc(zui_review.StoredFinding, 256);
            defer testing.allocator.free(finding_room);
            try examination.init(testing.allocator, io, finding_room);
            defer examination.deinit(testing.allocator);

            examination.examineAll(design);
            var failing: usize = 0;
            for (examination.results, 0..) |result, index| {
                if (!result.failsAudit()) continue;
                failing += 1;
                const permutation = Catalogued.permutation(index);
                std.debug.print("{s}: {s} preview {d}, {any}: {d} findings\n", .{ design.name, Catalogued.componentName(Catalogued.componentOf(index)), permutation.preview, permutation.axes, result.finding_count + result.findings_dropped });
            }
            try testing.expectEqual(0, failing);
            try testing.expect(examination.diagnosticsOk());
            try testing.expectEqual(0, examination.missingIcons());
        }
    };
}

const MisplacementsAtGlance = struct {
    const Catalogued = zui_review.Catalog(zui_review.widget_components, .glance);
    const Kinds = std.EnumSet(zui_testing.MisplacementKind);

    /// At every scale together; lower a count when its component has fewer.
    const recorded = [_]struct { []const u8, zui_testing.MisplacementCounts }{
        .{ "zui_widgets_data.previews.Calendar", .{ .centering = 49, .ink = 132 } },
        .{ "zui_widgets_data.previews.Clock", .{ .centering = 10, .floating_centering = 260, .ink = 60 } },
        .{ "zui_widgets_data.previews.ColorPicker", .{ .centering = 18 } },
        .{ "zui_widgets_data.previews.CommandPalette", .{ .inset = 11, .centering = 31, .floating_centering = 7, .gap = 1, .ink = 11 } },
        .{ "zui_widgets_data.previews.DatePicker", .{ .centering = 7 } },
        .{ "zui_widgets_data.previews.DropZone", .{ .centering = 6 } },
        .{ "zui_widgets_data.previews.PlaceClocks", .{ .centering = 2, .floating_centering = 202, .gap = 6, .ink = 51 } },
        .{ "zui_widgets_data.previews.PropertyGrid", .{ .centering = 77, .floating_centering = 7 } },
        .{ "zui_widgets_data.previews.Table", .{ .centering = 176, .gap = 10 } },
        .{ "zui_widgets_data.previews.TimePicker", .{ .centering = 35 } },
        .{ "zui_widgets_data.previews.Toolbar", .{ .centering = 34 } },
        .{ "zui_widgets_data.previews.Tree", .{ .centering = 5 } },
        .{ "zui_widgets.previews.AsyncImage", .{ .centering = 2, .ink = 4 } },
        .{ "zui_widgets.previews.Avatar", .{ .centering = 6, .ink = 14 } },
        .{ "zui_widgets.previews.AvatarStack", .{ .centering = 13, .ink = 23 } },
        .{ "zui_widgets.previews.Badge", .{ .inset = 1, .ink = 14 } },
        .{ "zui_widgets.previews.Banner", .{ .inset = 2, .centering = 11 } },
        .{ "zui_widgets.previews.Button", .{ .centering = 17, .ink = 30 } },
        .{ "zui_widgets.previews.Checkbox", .{ .centering = 5 } },
        .{ "zui_widgets.previews.Chip", .{ .centering = 8, .ink = 6 } },
        .{ "zui_widgets.previews.Dialog", .{ .inset = 4, .floating_centering = 7, .ink = 33 } },
        .{ "zui_widgets.previews.Divider", .{ .gap = 10 } },
        .{ "zui_widgets.previews.Dropdown", .{ .centering = 14 } },
        .{ "zui_widgets.previews.EmptyState", .{ .centering = 2, .ink = 11 } },
        .{ "zui_widgets.previews.IconButton", .{ .centering = 5, .ink = 15 } },
        .{ "zui_widgets.previews.LabeledRow", .{ .floating_centering = 13 } },
        .{ "zui_widgets.previews.Menu", .{ .inset = 1, .centering = 9, .ink = 8 } },
        .{ "zui_widgets.previews.NavigationList", .{ .centering = 15, .ink = 1 } },
        .{ "zui_widgets.previews.NumberStepper", .{ .centering = 26 } },
        .{ "zui_widgets.previews.Popover", .{ .centering = 7, .ink = 18 } },
        .{ "zui_widgets.previews.SearchField", .{ .centering = 18, .ink = 8 } },
        .{ "zui_widgets.previews.Segmented", .{ .centering = 12 } },
        .{ "zui_widgets.previews.Slider", .{ .floating_centering = 3 } },
        .{ "zui_widgets.previews.Tabs", .{ .centering = 9 } },
        .{ "zui_widgets.previews.TextField", .{ .centering = 19, .gap = 2, .ink = 4 } },
        .{ "zui_widgets.previews.Toasts", .{ .inset = 15, .centering = 22 } },
        .{ "zui_widgets.previews.Toggle", .{ .floating_centering = 7 } },
        .{ "zui_widgets.previews.Tooltip", .{ .centering = 9, .ink = 16 } },
        .{ "zui_widgets_views.previews.CodeView", .{ .centering = 1, .ink = 10 } },
        .{ "zui_widgets_views.previews.Sparkline", .{ .gap = 70 } },
    };

    fn recordedFor(component: []const u8) zui_testing.MisplacementCounts {
        for (recorded) |entry| if (std.mem.eql(u8, entry[0], component)) return entry[1];
        return .{};
    }

    const Finder = struct {
        ink: zui_testing.GlyphInk(zui_glyphs),
        scale: f32,
        printed: Kinds,
        counts: zui_testing.MisplacementCounts = .{},
        failure: ?std.mem.Allocator.Error = null,

        pub fn paint(finder: *Finder, index: usize, frame: anytype) void {
            const found = zui_testing.findMisplacements(testing.allocator, frame, &.{}, finder.ink) catch |failure| {
                finder.failure = failure;
                return;
            };
            defer testing.allocator.free(found);
            zui_testing.countMisplacements(&finder.counts, found);
            const permutation = Catalogued.permutation(index);
            for (found) |misplacement| {
                if (finder.printed.contains(misplacement.kind)) std.debug.print("{s} preview {d}, permutation {d}, at {d}: {f}\n", .{ Catalogued.componentName(Catalogued.componentOf(index)), permutation.preview, index, finder.scale, misplacement });
            }
        }
    };

    fn countOf(component: usize, printed: Kinds) !zui_testing.MisplacementCounts {
        const examination = try testing.allocator.create(zui_review.Examination(Catalogued, zui_truetype.Text));
        defer testing.allocator.destroy(examination);
        var finding_room: [16]zui_review.StoredFinding = undefined;
        try examination.init(testing.allocator, io, &finding_room);
        defer examination.deinit(testing.allocator);
        var finder: Finder = .{ .ink = .{ .fonts = examination.text.glyphFonts() }, .scale = 1, .printed = printed };
        for (zui_testing.reference_scales) |scale| {
            examination.scale = scale;
            finder.scale = scale;
            examination.examineRange(zui_design.default, Catalogued.starts[component], Catalogued.starts[component + 1], &finder);
        }
        if (finder.failure) |failure| return failure;
        return finder.counts;
    }

    fn expectNoMoreThanRecorded(_: void, component: usize) !void {
        const name = Catalogued.componentName(component);
        const counts = try countOf(component, .initEmpty());
        const risen = zui_testing.risenMisplacements(counts, recordedFor(name));
        if (risen.count() == 0) return;
        _ = try countOf(component, risen);
        std.debug.print("{s} counts {any}, recorded {any}\n", .{ name, counts, recordedFor(name) });
        return error.MoreMisplaced;
    }
};

test "no component's glance permutations draw more parts designed equal a device pixel apart than recorded, at scales 1 to 2" {
    try zui_testing.expectEach(io, MisplacementsAtGlance.Catalogued.component_count, {}, MisplacementsAtGlance.expectNoMoreThanRecorded);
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
    try testing.expectEqual(4, outcome.verdicts_in_file);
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

test "a --frames run is clean when every frame was ok and nothing overflowed, and not after a frame that was not" {
    for ([_]bool{ true, false }) |every_frame_ok| {
        const harness = try testing.allocator.create(scripted.Harness);
        defer testing.allocator.destroy(harness);
        harness.* = .{ .gpa = testing.allocator, .io = io };
        try harness.initWith(.{ .frame_limit = 3 });
        for (0..3) |_| harness.frame(&.{});
        try testing.expect(harness.host.closed);
        harness.review.diagnostics_ok = every_frame_ok;
        harness.deinit();
        try testing.expectEqual(every_frame_ok, harness.review.runWasClean());
    }
}

test "a run without a frame limit is clean even after a frame that was not ok" {
    const harness = try startedHarness();
    defer testing.allocator.destroy(harness);
    harness.review.diagnostics_ok = false;
    harness.deinit();
    try testing.expect(harness.review.runWasClean());
}

const WorkbenchHarness = scripted.HarnessOf(scripted.WorkbenchReview);

fn startedWorkbench(component: []const u8) !*WorkbenchHarness {
    const harness = try testing.allocator.create(WorkbenchHarness);
    errdefer testing.allocator.destroy(harness);
    harness.* = .{ .gpa = testing.allocator, .io = io };
    try harness.initWith(.{ .workbench_component = component, .design_path = "designs/workbench.zon" });
    return harness;
}

fn stopWorkbench(harness: *WorkbenchHarness) void {
    harness.deinit();
    testing.allocator.destroy(harness);
}

const WorkbenchSeen = struct {
    tiles: std.StaticBitSet(64) = .initEmpty(),
    badges: std.StaticBitSet(64) = .initEmpty(),

    pub fn see(seen: *WorkbenchSeen, frame: anytype) void {
        seen.* = .{};
        for (0..64) |slot| {
            seen.tiles.setValue(slot, frame.rectOf(.indexed("zui_review.workbench_tile", slot)) != null);
            seen.badges.setValue(slot, frame.rectOf(zui_review.workbenchBadgeId(slot)) != null);
        }
    }
};

const restyled_design_file =
    \\.{
    \\    .seeds = .{ .neutral = .{ .lightness = 0.5, .chroma = 0.05, .hue = 30 } },
    \\    .shapes = .{ .control = .square },
    \\}
;

const oversized_type_design_file = ".{ .type = .{ .body_size = 90 } }";

test "the workbench restyles every permutation when its design file is saved, and badges each that fails a check in the same frame" {
    const harness = try startedWorkbench("Button");
    defer stopWorkbench(harness);
    const review = &harness.review;
    const bench = review.workbench.?;
    const count = bench.imageCount();
    try testing.expectEqual(Reviewed.componentNamed("Button").?, bench.component);
    for (0..count) |slot| review.setImage(slot, @intCast(slot));
    var seen: WorkbenchSeen = .{};
    harness.frameSeen(&.{}, &seen);
    try testing.expectEqualStrings("designs", harness.host.watchedDirectory());
    try testing.expectEqual(count, seen.tiles.count());
    try testing.expectEqual(0, seen.badges.count());
    try testing.expect(!review.designCheckDue());

    const drawn_before = try testing.allocator.dupe([4]u8, bench.texels);
    defer testing.allocator.free(drawn_before);
    try testing.expectEqual(.needed, harness.host.save("workbench.zon"));
    try testing.expectEqual(.already_pending, harness.host.save("workbench.zon"));
    try testing.expect(review.designCheckDue());
    try testing.expect(!review.designCheckDue());
    try testing.expectEqual(.already_pending, harness.host.save("another.zon"));
    try testing.expect(!review.designCheckDue());

    const wakes_before = harness.wakes;
    try testing.expectEqual(null, review.loadDesign(restyled_design_file));
    try testing.expect(harness.wakes > wakes_before);
    try testing.expectEqual(2, bench.restyle_count);
    for (0..count) |slot| {
        const before = drawn_before[slot * bench.grid.texelsPerImage() ..][0..bench.grid.texelsPerImage()];
        try testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(before), std.mem.sliceAsBytes(bench.imageTexels(slot))));
    }
    harness.frameSeen(&.{}, &seen);
    try testing.expectEqual(bench.restyle_count, review.declared_restyle_count);
    try testing.expectEqual(0, seen.badges.count());

    try testing.expectEqual(.needed, harness.host.save("workbench.zon"));
    try testing.expect(review.designCheckDue());
    try testing.expectEqual(null, review.loadDesign(oversized_type_design_file));
    harness.frameSeen(&.{}, &seen);
    try testing.expectEqual(bench.restyle_count, review.declared_restyle_count);
    var failing: usize = 0;
    for (0..count) |slot| {
        const fails = review.examination().results[bench.first() + slot].failsAudit();
        failing += @intFromBool(fails);
        try testing.expectEqual(fails, seen.badges.isSet(slot));
    }
    try testing.expect(failing > 0 and failing < count);
    try testing.expect(review.diagnosticsOk());
    try testing.expectEqual(0, bench.frames_drawn_incompletely);
}

test "a design file that is not one keeps the last good design, and the workbench says where the problem is" {
    const harness = try startedWorkbench("Chip");
    defer stopWorkbench(harness);
    const review = &harness.review;
    const bench = review.workbench.?;
    try testing.expectEqual(null, review.loadDesign(restyled_design_file));
    const drawn = try testing.allocator.dupe([4]u8, bench.texels);
    defer testing.allocator.free(drawn);
    const restyles_before = bench.restyle_count;

    const problem = review.loadDesign(
        \\.{
        \\    .shapes = .{ .chip = .round },
        \\}
    ).?;
    try testing.expectEqual(2, problem.line);
    try testing.expectEqual(27, problem.column);
    try testing.expectEqualStrings("`.square`, `.sharp`, `.smooth`, `.soft` or `.bubble`", problem.expected);
    try testing.expectEqual(restyles_before, bench.restyle_count);
    try testing.expect(std.mem.eql(u8, std.mem.sliceAsBytes(drawn), std.mem.sliceAsBytes(bench.texels)));
    try testing.expectEqual(zui.design.CornerSize.square, bench.design.shapes.get(.control));
    harness.frame(&.{});
    try testing.expectEqual(problem, bench.problem.?);

    try testing.expectEqual(null, review.loadDesign(".{}"));
    try testing.expectEqual(null, bench.problem);
    try testing.expectEqual(restyles_before + 1, bench.restyle_count);

    try testing.expectEqual(null, review.loadDesign(".{ .pins = .{ .{ .role = \"surface\", .light = .{ .checked = .rgb(0xf0f0f0) } } } }"));
    try testing.expect(review.loadDesign(".{ .pins = .{ .{ .role = \"accent\", .light = 2 } } }") != null);
    try testing.expectEqualStrings("surface", bench.design.pins[0].role);
    try testing.expectEqual(zui.Color.rgb(0xf0f0f0), bench.design.pins[0].light.?.checked);
}

test "a design file sets any part of the design, the rest kept, and names what it expected where it is not one" {
    const read = zui_review.readDesign(zui_design.default, &test_design_pins,
        \\.{
        \\    .seeds = .{ .accent = .{ .hue = 30, .chroma = 0.2 }, .danger_hue = -20 },
        \\    .type = .{ .ratio = 1.25, .fonts = .{ .italic = 3 } },
        \\    .shapes = .{ .chip = .smooth, .control = .soft, },
        \\    .factors = .{ .corner_shape = .chamfer, .corner_radius = .soft, .face = .monospace },
        \\    .spacing = .{ .steps = .{ .compact = .{ .space = .{ .s = 6 } } } },
        \\    .motion = .{ .press = .{ .easing = .linear }, .press_scale = 0.95 },
        \\    .categories = .{ .teal = .{ .hue = 180 } },
        \\}
    );
    const design = read.design;
    const default = zui_design.default;
    try testing.expectEqual(zui.design.Oklch{ .lightness = default.seeds.accent.lightness, .chroma = 0.2, .hue = 30 }, design.seeds.accent);
    try testing.expectEqual(default.seeds.neutral, design.seeds.neutral);
    try testing.expectEqual(-20, design.seeds.danger_hue.?);
    try testing.expectEqual(1.25, design.type.ratio);
    try testing.expectEqual(3, design.type.fonts.italic.?);
    try testing.expectEqual(default.type.body_size, design.type.body_size);
    try testing.expectEqual(.smooth, design.shapes.get(.chip));
    try testing.expectEqual(.soft, design.shapes.get(.control));
    try testing.expectEqual(default.shapes.get(.container), design.shapes.get(.container));
    try testing.expectEqual(.chamfer, design.factors.corner_shape);
    try testing.expectEqual(.soft, design.factors.corner_radius);
    try testing.expectEqual(.monospace, design.factors.face);
    try testing.expectEqual(default.factors.spacing, design.factors.spacing);
    try testing.expectEqual(6, design.spacing.get(.compact).space.get(.s));
    try testing.expectEqual(default.spacing.get(.compact).space.get(.m), design.spacing.get(.compact).space.get(.m));
    try testing.expectEqual(default.spacing.get(.compact).control_heights, design.spacing.get(.compact).control_heights);
    try testing.expectEqual(.linear, design.motion.press.easing);
    try testing.expectEqual(default.motion.press.duration, design.motion.press.duration);
    try testing.expectEqual(0.95, design.motion.press_scale);
    try testing.expectEqual(180, design.categories.get(.teal).hue);
    try testing.expectEqualStrings(default.name, design.name);

    try testing.expectEqual(default, zui_review.readDesign(default, &test_design_pins, ".{}").design);
    const named = zui_review.readDesign(default, &test_design_pins, ".{ .name = \"mine\" }").problem;
    try testing.expectEqual(1, named.line);
    try testing.expectEqual(5, named.column);
    try testing.expect(std.mem.startsWith(u8, named.expected, "one of `.factors`, `.seeds`, `.type`, `.shapes`"));
    const not_a_number = zui_review.readDesign(default, &test_design_pins, ".{ .seeds = .{ .accent = .{ .hue = .red } } }").problem;
    try testing.expectEqual(36, not_a_number.column);
    try testing.expectEqualStrings("a number", not_a_number.expected);
    try testing.expectEqualStrings("the end of the file", zui_review.readDesign(default, &test_design_pins, ".{} .{}").problem.expected);
    try testing.expectEqualStrings("`.{` opening `.ratio`, `.body_size`, `.x_height`, `.fonts` or `.faces`", zui_review.readDesign(default, &test_design_pins, ".{ .type = 2 }").problem.expected);
}

var test_design_pins: zui_review.DesignPins = .{};

const pinned_design_file =
    \\.{
    \\    .pins = .{
    \\        .{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x2a2f3a) } },
    \\        .{ .role = "accent", .light = .{ .unchecked = .{ .color = .rgba(0xff00ff80), .reason = "the brand's \"logo\"" } } },
    \\    },
    \\    .factors = .{ .accent = .{ .r = 10, .g = 20, .b = 30, .a = 255 } },
    \\}
;

test "a design file's pins replace the design's, kept with their names and reasons after the file's bytes are gone" {
    const default = zui_design.default;
    const source = try testing.allocator.dupeZ(u8, pinned_design_file);
    const design = zui_review.readDesign(default, &test_design_pins, source).design;
    @memset(source, 0);
    testing.allocator.free(source);
    try testing.expectEqual(2, design.pins.len);
    try testing.expectEqualStrings("surface_raised", design.pins[0].role);
    try testing.expectEqual(null, design.pins[0].light);
    try testing.expectEqual(zui.Color.rgb(0x2a2f3a), design.pins[0].dark.?.checked);
    try testing.expectEqualStrings("accent", design.pins[1].role);
    const unchecked = design.pins[1].light.?.unchecked;
    try testing.expectEqual(zui.Color.rgba(0xff00ff80), unchecked.color);
    try testing.expectEqualStrings("the brand's \"logo\"", unchecked.reason);
    try testing.expectEqual(zui.Color{ .r = 10, .g = 20, .b = 30 }, design.factors.accent.?);

    var tokens: zui.design.Tokens(zui.Context(.{}), void) = .{};
    _ = zui_design.resolve(design, .{ .theme = .dark }, &tokens);
    try testing.expectEqual(zui.Color.rgb(0x2a2f3a), tokens.colors.get(.idle).get(.surface_raised));

    try testing.expectEqual(0, zui_review.readDesign(design, &test_design_pins, ".{ .pins = .{} }").design.pins.len);
    const color_problem = zui_review.readDesign(default, &test_design_pins, ".{ .pins = .{ .{ .role = \"accent\", .light = .{ .checked = .rgb(-1) } } } }").problem;
    try testing.expectEqualStrings("a color as 0xRRGGBB", color_problem.expected);
    const tag_problem = zui_review.readDesign(default, &test_design_pins, ".{ .pins = .{ .{ .role = \"accent\", .light = .{ .pinned = .rgb(0) } } } }").problem;
    try testing.expectEqualStrings("one of `.checked` or `.unchecked`", tag_problem.expected);
    const named = zui_review.readDesign(default, &test_design_pins, ".{ .pins = .{ .{ .role = accent } } }").problem;
    try testing.expectEqualStrings("a string", named.expected);
}

test "a workbench's component is named by its type name or the last part of it" {
    try testing.expectEqual(componentNamed("zui_widgets.previews.Chip"), Reviewed.componentNamed("Chip").?);
    try testing.expectEqual(componentNamed("zui_widgets.previews.Chip"), Reviewed.componentNamed("previews.Chip").?);
    try testing.expectEqual(componentNamed("zui_widgets.previews.Chip"), Reviewed.componentNamed("zui_widgets.previews.Chip").?);
    try testing.expectEqual(null, Reviewed.componentNamed("hip"));
    const options = try zui_review.Options.parse(&.{ "review", "--workbench", "Chip", "--design", "design.zon", "--measure-restyle", "20" });
    try testing.expectEqualStrings("Chip", options.workbench_component.?);
    try testing.expectEqualStrings("design.zon", options.design_path.?);
    try testing.expectEqual(20, options.restyle_measurements.?);
}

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

/// The examined frame again, with its lengths as they are before rounding.
fn unroundedFrame(comptime Catalogued: type, examination: anytype, index: usize) *const @TypeOf(examination.*).Ui.Frame {
    examination.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = zui_review.stage_size, .scale = @splat(examination.scale * 1024) } });
    Catalogued.openStage(&examination.ui, &examination.tokens, index);
    Catalogued.declare(&examination.ui, &examination.tokens, index);
    examination.ui.close();
    return examination.ui.endFrame();
}

const MisplacementsAtEverySetting = struct {
    const Catalogued = zui_review.Catalog(zui_review.widget_components, .glance);

    const Setting = struct { spacing: zui.design.Density, text_scale: zui_design.TextScale, direction: zui.ReadingDirection };

    const every_setting = settings: {
        const spacings = std.enums.values(zui.design.Density);
        const text_scales = std.enums.values(zui_design.TextScale);
        const directions = std.enums.values(zui.ReadingDirection);
        var settings: [spacings.len * text_scales.len * directions.len]Setting = undefined;
        for (&settings, 0..) |*setting, index| setting.* = .{
            .spacing = spacings[index % spacings.len],
            .text_scale = text_scales[index / spacings.len % text_scales.len],
            .direction = directions[index / spacings.len / text_scales.len],
        };
        break :settings settings;
    };

    /// The catalog's permutations, each at every setting in turn.
    const AtEverySetting = struct {
        pub const count = Catalogued.count * every_setting.len;

        pub fn permutation(index: usize) zui_design.Permutation {
            const setting = every_setting[index % every_setting.len];
            var shown = Catalogued.permutation(index / every_setting.len);
            shown.axes.spacing = setting.spacing;
            shown.axes.text_scale = setting.text_scale;
            shown.axes.direction = setting.direction;
            return shown;
        }

        pub fn openStage(ui: anytype, tokens: anytype, index: usize) void {
            Catalogued.openStageReading(every_setting[index % every_setting.len].direction, ui, tokens);
        }

        pub fn declare(ui: anytype, tokens: anytype, index: usize) void {
            Catalogued.declare(ui, tokens, index / every_setting.len);
        }
    };

    const most_printed = 24;

    const Examination = zui_review.Examination(AtEverySetting, zui_truetype.Text);

    /// Every numbered line of a code view stands on its number's baseline.
    const CodeBaselines = struct {
        ink: zui_testing.GlyphInk(zui_glyphs),
        scale: f32,
        compared: usize = 0,
        apart: usize = 0,

        fn baselineOf(baselines: *const CodeBaselines, command: anytype) ?f32 {
            const ink = baselines.ink.inkOf(command.bounds, command.payload.text, @splat(baselines.scale)) orelse return null;
            return ink.baseline;
        }

        pub fn paint(baselines: *CodeBaselines, index: usize, frame: anytype) void {
            for ([_]zui.Id{ .of("preview.log"), .of("preview.code") }) |view| for (0..32) |line| {
                const row = frame.rectOf(view.indexedChild("line", line)) orelse continue;
                var number_bytes: [4]u8 = undefined;
                const number = std.fmt.bufPrint(&number_bytes, "{d}", .{line + 1}) catch unreachable;
                var numbered: ?f32 = null;
                var written: ?f32 = null;
                for (frame.commands()) |command| {
                    if (command.payload != .text or command.z != 0) continue;
                    const middle = command.bounds.y + command.bounds.height / 2;
                    if (middle < row.y or middle > row.y + row.height) continue;
                    if (command.bounds.x >= row.x) written = baselines.baselineOf(command) orelse continue else if (std.mem.eql(u8, command.payload.text.content, number)) numbered = baselines.baselineOf(command);
                }
                const apart = (written orelse continue) - (numbered orelse continue);
                baselines.compared += 1;
                if (@abs(apart) < 0.5) continue;
                baselines.apart += 1;
                if (baselines.apart <= most_printed) std.debug.print("preview {d}, {any}, at {d}: line {d} is {d} pixels below its number\n", .{ AtEverySetting.permutation(index).preview, every_setting[index % every_setting.len], baselines.scale, line + 1, apart });
            };
        }
    };

    fn expectLinesOnTheirNumbers() !void {
        const component = for (0..Catalogued.component_count) |component| {
            if (std.mem.endsWith(u8, Catalogued.componentName(component), ".CodeView")) break component;
        } else unreachable;
        for (zui_testing.reference_scales) |scale| {
            const examination = try testing.allocator.create(Examination);
            defer testing.allocator.destroy(examination);
            var finding_room: [16]zui_review.StoredFinding = undefined;
            try examination.init(testing.allocator, io, &finding_room);
            defer examination.deinit(testing.allocator);
            examination.scale = scale;
            var baselines: CodeBaselines = .{ .ink = .{ .fonts = examination.text.glyphFonts() }, .scale = scale };
            examination.examineRange(zui_design.default, Catalogued.starts[component] * every_setting.len, Catalogued.starts[component + 1] * every_setting.len, &baselines);
            try testing.expect(baselines.compared > 0);
            try testing.expectEqual(0, baselines.apart);
        }
    }

    const Finder = struct {
        examination: *Examination,
        ink: zui_testing.GlyphInk(zui_glyphs),
        scale: f32,
        found: usize = 0,
        failure: ?std.mem.Allocator.Error = null,

        pub fn paint(finder: *Finder, index: usize, frame: anytype) void {
            const unrounded = unroundedFrame(AtEverySetting, finder.examination, index);
            defer finder.examination.ui.release(unrounded);
            const found = zui_testing.findMisplacements(testing.allocator, frame, unrounded, &.{}, finder.ink) catch |failure| {
                finder.failure = failure;
                return;
            };
            defer testing.allocator.free(found);
            const component = Catalogued.componentName(Catalogued.componentOf(index / every_setting.len));
            for (found) |misplacement| {
                finder.found += 1;
                if (finder.found <= most_printed) std.debug.print("{s} preview {d}, {any}, at {d}: {f}\n", .{ component, AtEverySetting.permutation(index).preview, every_setting[index % every_setting.len], finder.scale, misplacement });
            }
        }
    };

    const checks = Catalogued.component_count * zui_testing.reference_scales.len;

    fn expectNone(_: void, index: usize) !void {
        const component = index / zui_testing.reference_scales.len;
        const scale = zui_testing.reference_scales[index % zui_testing.reference_scales.len];
        const examination = try testing.allocator.create(Examination);
        defer testing.allocator.destroy(examination);
        var finding_room: [16]zui_review.StoredFinding = undefined;
        try examination.init(testing.allocator, io, &finding_room);
        defer examination.deinit(testing.allocator);
        examination.scale = scale;
        var finder: Finder = .{ .examination = examination, .ink = .{ .fonts = examination.text.glyphFonts() }, .scale = scale };
        examination.examineRange(zui_design.default, Catalogued.starts[component] * every_setting.len, Catalogued.starts[component + 1] * every_setting.len, &finder);
        if (finder.failure) |failure| return failure;
        try testing.expectEqual(0, finder.found);
    }
};

test "a code view's lines, with a level's tag or without, stand on their numbers' baselines at every scale" {
    try MisplacementsAtEverySetting.expectLinesOnTheirNumbers();
}

test "no component's parts designed equal or aligned are drawn a device pixel apart, at every spacing, text scale and direction and at scales 1 to 2" {
    try zui_testing.expectEach(io, MisplacementsAtEverySetting.checks, {}, MisplacementsAtEverySetting.expectNone);
}

const LateMoves = struct {
    const Catalogued = zui_review.Catalog(zui_review.widget_components, .glance);
    const Examination = zui_review.Examination(Catalogued, zui_truetype.Text);
    const Frame = Examination.Ui.Frame;

    const most_printed = 24;

    const by_its_size = "its marks are placed by its size, which only a finished frame has";
    const by_its_room = "it takes the form its room allows, and only a finished frame has measured the room";

    fn inside(part: zui.Id, because: []const u8) zui_testing.LateMoveException {
        return .{ .part = .{ .inside = part }, .because = because };
    }

    const excused = [_]zui_testing.LateMoveException{
        inside(.of("preview.chart"), by_its_size),
        inside(.of("preview.node_graph"), by_its_size),
        inside(.of("preview.toolbar"), by_its_room),
        inside(zui.Id.of("preview.code").child("columns").child("bar"), zui_testing.scrollbar_exceptions[0].because),
        inside(.of("preview.log"), "the way back to the latest line shows once a frame has measured how far the end is"),
        inside(zui.Id.of("preview.command_palette").child("panel"), "it opens with an empty query, which its preview then fills"),
    };

    var needed: [excused.len]std.atomic.Value(bool) = @splat(.init(false));

    fn isExcused(frame: *const Frame, element: Examination.Ui.Index) bool {
        for (zui_testing.scrollbar_exceptions) |exception| if (exception.covers(frame, element)) return true;
        for (excused, &needed) |exception, *was_needed| if (exception.covers(frame, element)) {
            was_needed.store(true, .monotonic);
            return true;
        };
        return false;
    }

    /// Every frame is drawn at one instant without motion, so what moves
    /// waited for a frame rather than for time.
    fn frameOf(examination: *Examination, index: usize, events: []const zui.Event) *const Frame {
        examination.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = zui_review.stage_size, .scale = @splat(examination.scale) }, .events = events });
        Catalogued.openStage(&examination.ui, &examination.tokens, index);
        Catalogued.declare(&examination.ui, &examination.tokens, index);
        examination.ui.close();
        return examination.ui.endFrame();
    }

    /// Without anything declared, so no state of the last permutation reaches
    /// the next.
    fn clear(examination: *Examination) void {
        for (0..3) |_| {
            examination.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = zui_review.stage_size, .scale = @splat(examination.scale) } });
            examination.ui.release(examination.ui.endFrame());
        }
    }

    fn countIn(examination: *Examination, index: usize) !usize {
        const axes = Catalogued.permutation(index).axes;
        _ = zui_design.resolve(zui_review.designInFonts(zui_design.default, examination.text.fonts), axes.preferences(zui_design.default.factors, .{}), &examination.tokens);
        clear(examination);
        const changes = zui_review.environmentOf(axes);
        var events: [changes.len]zui.Event = undefined;
        for (changes, &events) |change, *event| event.* = .{ .environment = change };
        const first = frameOf(examination, index, &events);
        defer examination.ui.release(first);
        const component = Catalogued.componentName(Catalogued.componentOf(index));
        var moved: usize = 0;
        for ([_][]const u8{ "second", "third" }) |later_name| {
            const later = frameOf(examination, index, &.{});
            defer examination.ui.release(later);
            const found = try zui_testing.findLateMoves(testing.allocator, first, later);
            defer testing.allocator.free(found);
            for (found) |move| {
                if (isExcused(if (move.kind == .vanished) first else later, move.element)) continue;
                moved += 1;
                if (moved <= most_printed) std.debug.print("{s} preview {d}, {any}, at {d}, in the {s} frame: {f}\n", .{ component, Catalogued.permutation(index).preview, axes, examination.scale, later_name, move });
            }
        }
        return moved;
    }

    fn expectNone(_: void, component: usize) !void {
        const examination = try testing.allocator.create(Examination);
        defer testing.allocator.destroy(examination);
        try examination.init(testing.allocator, io, &.{});
        defer examination.deinit(testing.allocator);
        var moved: usize = 0;
        for ([_]f32{ 1, 1.25 }) |scale| {
            examination.scale = scale;
            for (Catalogued.starts[component]..Catalogued.starts[component + 1]) |index| moved += try countIn(examination, index);
        }
        try testing.expectEqual(0, moved);
    }
};

test "no component's part moves or changes size a frame late, in any permutation at a glance" {
    try zui_testing.expectEach(io, LateMoves.Catalogued.component_count, {}, LateMoves.expectNone);
    for (LateMoves.excused, &LateMoves.needed) |exception, *was_needed| {
        errdefer std.debug.print("nothing of {any} moves late any more\n", .{exception.part});
        try testing.expect(was_needed.load(.monotonic));
    }
}

const Misaligned = struct {
    const kinds = [_]zui_testing.MisplacementKind{ .ink, .baseline, .label_edge, .inset, .row_middle };

    const Parts = struct {
        pub const count = kinds.len;

        pub fn permutation(_: usize) zui_design.Permutation {
            return .{};
        }

        pub fn openStage(ui: anytype, _: anytype, _: usize) void {
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(16), .sizing = .grow_both } });
        }

        pub fn declare(ui: anytype, _: anytype, index: usize) void {
            const box: @TypeOf(ui.*).Decoration = .{ .background = .rgb(0xdddddd) };
            switch (kinds[index]) {
                .ink => {
                    ui.open(.{ .decoration = box, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(40) }, .child_alignment = .{ .x = .center, .y = .center } } });
                    textPaddedBy(ui, "12", 16, .{ .top = 6 });
                },
                .baseline => {
                    ui.open(.{ .layout = .{ .child_gap = 8 } });
                    ui.text("240", .{ .size = 24 });
                    ui.text("boxes", .{ .size = 12 });
                },
                .label_edge => {
                    ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
                    ui.text("Berth", .{ .size = 16 });
                    textPaddedBy(ui, "Bow", 16, .{ .left = 3 });
                },
                .inset => {
                    ui.open(.{ .decoration = box, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(40) }, .padding = .all(8) } });
                    ui.box(.{ .id = inset_id, .decoration = .{ .background = .rgb(0x333333) }, .layout = .{ .sizing = .grow_both } });
                },
                .row_middle => {
                    ui.open(.{ .layout = .{ .child_gap = 8 } });
                    for ([_]zui.Id{ .of("date"), .of("time") }, [_]f32{ 32, 96 }) |id, height| {
                        ui.box(.{ .id = id, .focusable = true, .layout = .{ .sizing = .{ .width = .fixed(80), .height = .fixed(height) } } });
                    }
                },
                else => unreachable,
            }
            ui.close();
        }

        fn textPaddedBy(ui: anytype, content: []const u8, size: f32, padding: zui.Edges) void {
            ui.open(.{ .layout = .{ .padding = padding } });
            ui.text(content, .{ .size = size });
            ui.close();
        }
    };

    const inset_id: zui.Id = .of("inset");

    const Examination = zui_review.Examination(Parts, zui_truetype.Text);

    const Auditor = struct {
        examination: *Examination,
        ink: zui_testing.GlyphInk(zui_glyphs),
        written: [kinds.len][160]u8 = undefined,
        lines: [kinds.len][]const u8 = @splat(""),

        pub fn paint(auditor: *Auditor, index: usize, frame: anytype) void {
            if (kinds[index] == .inset) shiftAPixel(frame);
            const unrounded = unroundedFrame(Parts, auditor.examination, index);
            defer auditor.examination.ui.release(unrounded);
            const misplaced = zui_testing.findMisplacements(testing.allocator, frame, unrounded, &.{}, auditor.ink) catch return;
            defer testing.allocator.free(misplaced);
            var room: [4]zui_design.Finding = undefined;
            var findings: zui_design.Findings = .init(&room);
            zui_design.auditAlignment(misplaced, &findings);
            if (findings.slice().len != 1) return;
            var line: std.Io.Writer = .fixed(&auditor.written[index]);
            zui_review.writeFinding(&line, .{ .finding = findings.slice()[0] }) catch return;
            auditor.lines[index] = line.buffered();
        }

        fn shiftAPixel(frame: anytype) void {
            for (@constCast(frame).render_commands[0..frame.command_count]) |*command| {
                if (command.id == inset_id.hash) command.bounds.x += 1;
            }
        }
    };
};

test "a component misaligned in each way is found by the alignment audit and described" {
    const examination = try testing.allocator.create(Misaligned.Examination);
    defer testing.allocator.destroy(examination);
    var finding_room: [16]zui_review.StoredFinding = undefined;
    try examination.init(testing.allocator, io, &finding_room);
    defer examination.deinit(testing.allocator);
    var auditor: Misaligned.Auditor = .{ .examination = examination, .ink = .{ .fonts = examination.text.glyphFonts() } };
    examination.examineRange(zui_design.default, 0, Misaligned.Parts.count, &auditor);
    for (auditor.lines, [_][]const u8{
        "ink off the middle of its box, ",
        "neighbors on two baselines, ",
        "labels that start apart, ",
        "insets that differ, 9.0 and 7.0 device pixels across",
        "controls with two middles, 32.0 and 64.0 device pixels down",
    }) |line, start| {
        errdefer std.debug.print("\"{s}\"\n", .{line});
        try testing.expect(std.mem.startsWith(u8, line, start));
        try testing.expect(std.mem.indexOf(u8, line, "; the part at element ") != null);
    }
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

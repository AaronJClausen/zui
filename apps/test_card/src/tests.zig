const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const zui_truetype = @import("zui_truetype");
const zui_testing = @import("zui_testing");
const test_card = @import("zui_test_card");
const approved_snapshots = @import("test_card_snapshots");

const testing = std.testing;
const io = if (builtin.os.tag == .freestanding) std.Io.failing else testing.io;
const headless = @import("headless.zig");
const FakeRenderer = headless.FakeRenderer;
const cells = headless.cells;

const renderers = .{
    FakeRenderer(true, .pixel_grid),
    FakeRenderer(false, .pixel_grid),
    FakeRenderer(true, cells),
    FakeRenderer(false, cells),
};

/// The checks of the card's scenes on `Renderer`.
fn SceneChecks(comptime Renderer: type) type {
    return struct {
        const Harness = headless.Harness(Renderer);
        const Ui = Harness.Ui;

        fn expectSceneState(harness: *Harness, scene: test_card.Scene, drawn: *const Ui.Frame) !void {
            const ui = &harness.ui;
            try testing.expect(drawn.diagnostics.ok());
            try testing.expectEqual(scene == .hovered, ui.hovered(test_card.ids.button) and !ui.pressed(test_card.ids.button));
            try testing.expectEqual(scene == .pressed, ui.pressed(test_card.ids.button));
            try testing.expectEqual(scene == .focused, ui.focused(test_card.ids.tooltip_anchor));
            try testing.expectEqual(scene == .focused, drawn.rectOf(test_card.ids.tooltip_anchor.child("tooltip")) != null);
            try testing.expectEqual(scene == .dialog, drawn.rectOf(test_card.ids.dialog.child("panel")) != null);
            if (scene != .focused and scene != .pressed) try testing.expect(ui.focusedId().isNone());
            try testing.expectEqual(@as(f32, if (scene == .scrolled) 52 else 20), ui.scrollOffset(test_card.ids.scroll_box)[1]);
        }

        fn expectEverySceneInTurnThenHeld() !void {
            var harness: Harness = .{};
            try harness.init(testing.allocator, io);
            defer harness.deinit();
            for (0..2 * test_card.Scene.count) |index| {
                const scene: test_card.Scene = .inTurn(index);
                const drawn = harness.frame(scene, .inTurn(index + 1));
                defer harness.ui.release(drawn);
                try expectSceneState(&harness, scene, drawn);
            }
            try testing.expectEqual(test_card.Values{}, harness.card.values);
            try testing.expectEqualStrings("zui", harness.card.field.slice());

            for (std.enums.values(test_card.Scene)) |scene| {
                var held: Harness = .{};
                try held.init(testing.allocator, io);
                defer held.deinit();
                const drawn = held.heldFrame(scene);
                defer held.ui.release(drawn);
                try expectSceneState(&held, scene, drawn);
            }
        }

        const expected_regions = [_]struct { test_card.Region, zui.Rect }{
            .{ .identity, .{ .x = 0, .y = 0, .width = 640, .height = 32 } },
            .{ .swatches, .{ .x = 0, .y = 32, .width = 640, .height = 64 } },
            .{ .text, .{ .x = 0, .y = 96, .width = 320, .height = 208 } },
            .{ .geometry, .{ .x = 0, .y = 304, .width = 320, .height = 80 } },
            .{ .clip_and_scroll, .{ .x = 320, .y = 96, .width = 320, .height = 96 } },
            .{ .layers, .{ .x = 320, .y = 192, .width = 320, .height = 96 } },
            .{ .controls, .{ .x = 320, .y = 288, .width = 320, .height = 96 } },
        };

        fn expectRegionsWhereTheyBelong() !void {
            var harness: Harness = .{};
            try harness.init(testing.allocator, io);
            defer harness.deinit();
            for (std.enums.values(test_card.Scene)) |scene| {
                const drawn = harness.heldFrame(scene);
                defer harness.ui.release(drawn);
                try testing.expectEqual(zui.Rect{ .width = test_card.size[0], .height = test_card.size[1] }, drawn.rectOf(test_card.ids.card).?);
                for (expected_regions) |expected| {
                    const region_id = expected[0].id();
                    try testing.expectEqual(expected[1], drawn.rectOf(region_id).?);
                    const content = drawn.content_size[drawn.lookup(region_id.hash).?];
                    if (content[0] > expected[1].width or content[1] > expected[1].height) {
                        std.debug.print("{t}: content {d}x{d} in {d}x{d}\n", .{ expected[0], content[0], content[1], expected[1].width, expected[1].height });
                        return error.TestUnexpectedResult;
                    }
                }
            }
        }

        fn expectEverySceneAlikeInTurnAndHeld() !void {
            var in_turn: Harness = .{};
            try in_turn.init(testing.allocator, io);
            defer in_turn.deinit();
            // A context's first frame has no layout before it to place a scrollbar from, so the first scene follows the last.
            in_turn.ui.release(in_turn.frame(.inTurn(test_card.Scene.count - 1), .inTurn(0)));
            for (0..test_card.Scene.count) |index| {
                const scene: test_card.Scene = .inTurn(index);
                var held: Harness = .{};
                try held.init(testing.allocator, io);
                defer held.deinit();
                const drawn_held = held.heldFrame(scene);
                defer held.ui.release(drawn_held);
                const drawn_in_turn = in_turn.frame(scene, .inTurn(index + 1));
                defer in_turn.ui.release(drawn_in_turn);
                try expectSameCommands(scene, drawn_held, drawn_in_turn);
            }
        }

        fn expectEverySceneToAuditClean() !void {
            var harness: Harness = .{};
            try harness.init(testing.allocator, io);
            defer harness.deinit();
            var room: [64]zui_design.Finding = undefined;
            var finding_count: usize = 0;
            for (std.enums.values(test_card.Scene)) |scene| {
                const drawn = harness.heldFrame(scene);
                defer harness.ui.release(drawn);
                const findings = zui_design.audit(drawn, .{
                    .checks = .initMany(&.{ .text_contrast, .focus_ring_contrast }),
                    .page_background = harness.card.background(),
                    .focus_ring_color = harness.tokens.colors.get(.focused).get(.focus),
                }, &room);
                try testing.expectEqual(0, findings.dropped);
                for (findings.slice()) |finding| std.debug.print("{t}: {any}\n", .{ scene, finding });
                finding_count += findings.slice().len;
            }
            try testing.expectEqual(0, finding_count);
        }
    };
}

fn expectSameCommands(scene: test_card.Scene, expected: anytype, actual: anytype) !void {
    const expected_commands = expected.commands();
    const actual_commands = actual.commands();
    var expected_line: [4096]u8 = undefined;
    var actual_line: [4096]u8 = undefined;
    for (expected_commands[0..@min(expected_commands.len, actual_commands.len)], actual_commands[0..@min(expected_commands.len, actual_commands.len)], 0..) |expected_command, actual_command, index| {
        const expected_text = try std.fmt.bufPrint(&expected_line, "{any}", .{expected_command});
        const actual_text = try std.fmt.bufPrint(&actual_line, "{any}", .{actual_command});
        if (!std.mem.eql(u8, expected_text, actual_text)) {
            std.debug.print("{t}, command {d}:\n  held:    {s}\n  in turn: {s}\n", .{ scene, index, expected_text, actual_text });
            return error.TestExpectedEqual;
        }
    }
    try testing.expectEqual(expected_commands.len, actual_commands.len);
}

test "every scene declares within its limits, in turn and held, on renderers that draw every command and none, in pixels and in cells" {
    inline for (renderers) |Renderer| try SceneChecks(Renderer).expectEverySceneInTurnThenHeld();
}

test "each region is where the card puts it, its content inside it, in every scene" {
    inline for (renderers) |Renderer| try SceneChecks(Renderer).expectRegionsWhereTheyBelong();
}

test "a scene drawn in turn, after the one before it, is the scene held" {
    inline for (renderers) |Renderer| try SceneChecks(Renderer).expectEverySceneAlikeInTurnAndHeld();
}

test "every scene's text and focus ring meet their contrast targets" {
    inline for (renderers) |Renderer| try SceneChecks(Renderer).expectEverySceneToAuditClean();
}

test "every scene's frame is its approved snapshot, in pixels and in cells" {
    var written: std.Io.Writer.Allocating = .init(testing.allocator);
    defer written.deinit();
    inline for (comptime std.enums.values(headless.SnapshotPlacement)) |placement| {
        const Harness = headless.Harness(placement.Renderer());
        inline for (comptime std.enums.values(test_card.Scene)) |scene| {
            const harness = try testing.allocator.create(Harness);
            defer testing.allocator.destroy(harness);
            harness.* = .{};
            try harness.init(testing.allocator, io);
            defer harness.deinit();
            const drawn = harness.heldFrame(scene);
            defer harness.ui.release(drawn);
            written.clearRetainingCapacity();
            try harness.writeSnapshot(&written.writer, drawn);
            const regions = headless.regionsOf(drawn);
            zui_testing.expectSnapshotMatches(approved_snapshots.of(scene, placement), written.written(), &regions) catch |err| {
                std.debug.print("in snapshots/{t}.{t}.txt; `zig build approve` writes every snapshot again\n", .{ scene, placement });
                return err;
            };
        }
    }
}

/// The script run headlessly on `Renderer`, each input handed to the card
/// as the event a host would make of it.
fn ScriptChecks(comptime Renderer: type) type {
    return struct {
        const Harness = headless.Harness(Renderer);
        const Run = test_card.script.Run(Harness.Ui);
        const most_frames = 200;

        fn outcomeOf(button_ignores_press: bool) !test_card.script.Outcome {
            const harness = try testing.allocator.create(Harness);
            defer testing.allocator.destroy(harness);
            harness.* = .{};
            try harness.init(testing.allocator, io);
            defer harness.deinit();
            harness.card.button_ignores_press = button_ignores_press;
            const run = try Run.create(testing.allocator, io, &harness.text, &harness.card);
            defer run.destroy(testing.allocator);
            var delivery: ?test_card.script.Delivery = null;
            for (0..most_frames) |_| {
                var events: [1]zui.Event = undefined;
                const drawn = harness.card.declareScriptedWithoutHost(&harness.ui, &harness.builder, eventsOf(delivery, &events));
                defer harness.ui.release(drawn);
                try testing.expect(drawn.diagnostics.ok());
                delivery = run.afterFrame(&harness.card, &harness.ui, drawn);
                if (run.finished()) break;
            }
            return run.outcome;
        }

        fn expectScriptPasses() !void {
            const outcome = try outcomeOf(false);
            if (outcome == .failed) std.debug.print("{s}\n", .{outcome.failed.message()});
            try testing.expect(outcome == .passed);
        }

        fn expectBrokenButtonFailsAtItsPress() !void {
            const outcome = try outcomeOf(true);
            try testing.expect(outcome == .failed);
            try testing.expectEqual(test_card.script.step_failed_by_broken_button, outcome.failed.step_index);
            try testing.expect(std.mem.indexOf(u8, outcome.failed.message(), "press the button") != null);
        }
    };
}

fn eventsOf(delivery: ?test_card.script.Delivery, buffer: *[1]zui.Event) []const zui.Event {
    const input = (delivery orelse return &.{}).input orelse return &.{};
    const mouse = struct {
        fn at(position: [2]f32) zui.Pointer {
            return .{ .id = .mouse, .kind = .mouse, .position = position, .at = .zero };
        }
    };
    buffer[0] = switch (input) {
        .pointer_move => |position| .{ .pointer_move = .{ .pointer = mouse.at(position) } },
        .press => |position| .{ .pointer_down = .{ .pointer = mouse.at(position) } },
        .release => |position| .{ .pointer_up = .{ .pointer = mouse.at(position) } },
        .key => |key| .{ .key_down = .{ .key = key, .at = .zero } },
        .text => |typed| .{ .text = typed },
    };
    return buffer[0..1];
}

test "the script passes, each step's values, focus and scene as expected, in pixels and in cells" {
    inline for (renderers) |Renderer| try ScriptChecks(Renderer).expectScriptPasses();
}

test "a button that ignores its press fails the script at the press" {
    try ScriptChecks(FakeRenderer(true, .pixel_grid)).expectBrokenButtonFailsAtItsPress();
}

test "every color role has a swatch label of its own" {
    const roles = std.enums.values(zui.design.ColorRole);
    for (roles, 0..) |role, index| {
        try testing.expect(test_card.swatchCode(role).len <= 4);
        for (roles[index + 1 ..]) |other| try testing.expect(!std.mem.eql(u8, test_card.swatchCode(role), test_card.swatchCode(other)));
    }
}

test "the card's options are its flags" {
    const options = try test_card.Options.parse(&.{ "test-card", "--scene", "dialog", "--frames", "6", "--hidden" });
    try testing.expectEqual(test_card.Scene.dialog, options.scene);
    try testing.expectEqual(6, options.frame_limit);
    try testing.expect(options.hidden);
    try testing.expectEqual(test_card.Scene.dialog, options.sceneOf(4));
    const in_turn = try test_card.Options.parse(&.{ "test-card", "--frames", "6" });
    for (std.enums.values(test_card.Scene), 0..) |scene, index| try testing.expectEqual(scene, in_turn.sceneOf(index));
    try testing.expectEqual(test_card.Scene.rest, (test_card.Options{}).sceneOf(4));
    try testing.expectError(error.UnknownScene, test_card.Options.parse(&.{ "test-card", "--scene", "sideways" }));
    try testing.expectError(error.UnknownArgument, test_card.Options.parse(&.{ "test-card", "--dump" }));
    try testing.expect((try test_card.Options.parse(&.{ "test-card", "--script", "--hidden" })).script);
}

/// Opens a window of the card's size that closes after five frames, and
/// hands the card a pointer and a key of its own, which it ignores.
const TestHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    polls: u32 = 0,

    pub fn init(_: *TestHost, _: std.Io, _: zui.WindowOptions) !void {}

    pub fn deinit(_: *TestHost) void {}

    pub fn zuiPoll(self: *TestHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        if (self.polls == 5) return false;
        self.polls += 1;
        const at: zui.Instant = .fromNanoseconds(self.polls * 7 * std.time.ns_per_ms);
        record.begin(.{ .now = at, .viewport = .{ 1280, 720 } });
        record.append(.{ .key_down = .{ .key = .tab, .at = at } });
        record.append(.{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 400, 330 }, .at = at } } });
        return true;
    }

    pub fn zuiWaker(self: *TestHost) zui.Waker {
        return .{ .context = self, .wakeFn = ignoreWake };
    }

    pub fn zuiWait(_: *TestHost, _: zui.NextFrame) void {}

    pub fn zuiSurface(_: *TestHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1280, 720 }, .format = .sdr });
    }

    pub fn zuiApply(_: *TestHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn ignoreWake(_: *anyopaque) void {}
};

fn ignoreNotice(_: zui_app.Notice) void {}

test "a target runs the card through zui_app at its own size, ignoring the host's input" {
    if (builtin.os.tag == .freestanding) return error.SkipZigTest;
    inline for (.{ FakeRenderer(true, .pixel_grid), FakeRenderer(false, cells) }) |Renderer| {
        const App = test_card.App(.{ .Host = TestHost, .Renderer = Renderer, .Text = zui_truetype.Text, .renderer_name = "a fake renderer" });
        var session: zui_app.Session(App) = undefined;
        try session.start(.{ .gpa = testing.allocator, .io = testing.io }, .{ .notify = ignoreNotice });
        defer session.stop();
        while (try session.frame()) {}
        try testing.expectEqual(5, session.app.frames_drawn);
        try testing.expect(session.app.diagnostics_ok);
        try testing.expectEqual(zui.Rect{ .width = test_card.size[0], .height = test_card.size[1] }, session.ui.rectOf(test_card.ids.card).?);
        try testing.expectEqual(session.app.card.background(), session.renderer.clear_color);
        try testing.expect(session.ui.focusedId().isNone());
        try testing.expect(!session.ui.hovered(test_card.ids.button));
    }
}

test "a --frames run is clean when every frame was ok and nothing overflowed, and not after a frame that was not" {
    if (builtin.os.tag == .freestanding) return error.SkipZigTest;
    inline for (.{ FakeRenderer(true, .pixel_grid), FakeRenderer(false, cells) }) |Renderer| {
        const App = test_card.App(.{ .Host = TestHost, .Renderer = Renderer, .Text = zui_truetype.Text, .renderer_name = "a fake renderer" });
        var session: zui_app.Session(App) = undefined;
        try session.start(.{ .gpa = testing.allocator, .io = testing.io }, .{ .notify = ignoreNotice });
        // Past the host's five frames, so the card never asks a host that cannot close to close.
        session.app.options.frame_limit = 6;
        while (try session.frame()) {}
        session.stop();
        try testing.expect(session.app.runWasClean());
        session.app.diagnostics_ok = false;
        try testing.expect(!session.app.runWasClean());
    }
}

fn expectLines(expected: []const test_card.review.DifferingLine, actual: []const test_card.review.DifferingLine) !void {
    try testing.expectEqual(expected.len, actual.len);
    for (expected, actual) |expected_line, actual_line| {
        try testing.expectEqual(expected_line.change, actual_line.change);
        try testing.expectEqual(expected_line.number, actual_line.number);
        try testing.expectEqualStrings(expected_line.text, actual_line.text);
    }
}

test "the lines that differ between two texts are named with their neighbours and the lines left out" {
    const same = "a\nb\nc\n";
    try expectLines(&.{}, try test_card.review.differingLines(testing.allocator, same, same));

    const ten = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n";
    const changed = try test_card.review.differingLines(testing.allocator, ten, "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n");
    defer testing.allocator.free(changed);
    try expectLines(&.{
        .{ .change = .gap, .number = 3, .text = "" },
        .{ .change = .unchanged, .number = 4, .text = "4" },
        .{ .change = .unchanged, .number = 5, .text = "5" },
        .{ .change = .approved_only, .number = 6, .text = "6" },
        .{ .change = .drawn_only, .number = 6, .text = "six" },
        .{ .change = .unchanged, .number = 7, .text = "7" },
        .{ .change = .unchanged, .number = 8, .text = "8" },
        .{ .change = .gap, .number = 2, .text = "" },
    }, changed);

    const inserted = try test_card.review.differingLines(testing.allocator, "a\nb\n", "a\nnew\nb\nc\n");
    defer testing.allocator.free(inserted);
    try expectLines(&.{
        .{ .change = .unchanged, .number = 1, .text = "a" },
        .{ .change = .drawn_only, .number = 2, .text = "new" },
        .{ .change = .unchanged, .number = 2, .text = "b" },
        .{ .change = .drawn_only, .number = 4, .text = "c" },
    }, inserted);

    const missing = try test_card.review.differingLines(testing.allocator, "", "only\n");
    defer testing.allocator.free(missing);
    try expectLines(&.{.{ .change = .drawn_only, .number = 1, .text = "only" }}, missing);
}

/// The review on `Renderer`'s context, declared without a host and driven by keys.
fn ReviewChecks(comptime Renderer: type) type {
    return struct {
        const Harness = headless.Harness(Renderer);
        const Ui = Harness.Ui;
        const Screen = test_card.review.Screen(Ui);

        const Fixture = struct {
            harness: Harness = .{},
            screen: Screen = undefined,

            fn init(fixture: *Fixture) !void {
                try fixture.harness.init(testing.allocator, io);
                fixture.screen.init(&fixture.harness.tokens);
            }

            fn deinit(fixture: *Fixture) void {
                fixture.harness.deinit();
            }

            fn frame(fixture: *Fixture, events: []const zui.Event) !void {
                const builder = &fixture.harness.builder;
                builder.begin(.{ .now = .zero, .viewport = .{ @floatFromInt(test_card.review.window_size[0]), @floatFromInt(test_card.review.window_size[1]) } });
                for (events) |event| builder.append(event);
                fixture.harness.ui.beginFrame(&builder.record());
                fixture.screen.declare(&fixture.harness.ui);
                const drawn = fixture.harness.ui.endFrame();
                defer fixture.harness.ui.release(drawn);
                try testing.expect(drawn.diagnostics.ok());
            }

            fn press(fixture: *Fixture, key: zui.Key) !void {
                try fixture.frame(&.{ .{ .key_down = .{ .key = key, .at = .zero } }, .{ .key_up = .{ .key = key, .at = .zero } } });
            }

            fn settle(fixture: *Fixture) !void {
                for (0..test_card.settling_frames) |_| try fixture.frame(&.{});
            }

            fn shows(fixture: *Fixture, id: zui.Id) bool {
                return fixture.harness.ui.rectOf(id) != null;
            }
        };

        fn differenceOf(scene: test_card.Scene, files: []const test_card.review.FileDifference) test_card.review.SceneDifference {
            return .{
                .scene = scene,
                .differing_pixels = 12,
                .regions = &.{.{ .region = .geometry, .pixels = 12, .largest_difference = 255 }},
                .files = files,
                .terminal_snapshot_stale = true,
            };
        }

        fn expectNothingToReviewSaysSo() !void {
            const fixture = try testing.allocator.create(Fixture);
            defer testing.allocator.destroy(fixture);
            fixture.* = .{};
            try fixture.init();
            defer fixture.deinit();
            fixture.screen.setDifferences(&.{});
            try fixture.settle();
            try testing.expect(fixture.shows(test_card.review.ids.quit));
            try testing.expect(!fixture.shows(test_card.review.ids.approve));
            try testing.expect(!fixture.shows(test_card.review.ids.approved_pane));
            try fixture.press(.a);
            try fixture.press(.right);
            try testing.expectEqual(null, fixture.screen.takeApprovalRequest());
            try testing.expect(!fixture.screen.quit_requested);
            try fixture.press(.q);
            try testing.expect(fixture.screen.quit_requested);
        }

        fn expectOneSceneIsReviewedByKeys() !void {
            const fixture = try testing.allocator.create(Fixture);
            defer testing.allocator.destroy(fixture);
            fixture.* = .{};
            try fixture.init();
            defer fixture.deinit();
            const lines = [_]test_card.review.DifferingLine{
                .{ .change = .approved_only, .number = 3, .text = "rectangle id=card x=0" },
                .{ .change = .drawn_only, .number = 3, .text = "rectangle id=card x=1" },
            };
            const files = [_]test_card.review.FileDifference{.{ .name = "hovered.pixels.txt", .lines = &lines }};
            fixture.screen.setDifferences(&.{differenceOf(.hovered, &files)});
            try fixture.settle();
            for ([_]zui.Id{ test_card.review.ids.approved_pane, test_card.review.ids.drawn_pane, test_card.review.ids.approve, test_card.review.ids.text_list }) |id| try testing.expect(fixture.shows(id));
            try testing.expectEqual(test_card.Scene.hovered, fixture.screen.selectedScene().?);

            try fixture.press(.right);
            try fixture.press(.left);
            try testing.expectEqual(0, fixture.screen.selected);
            try testing.expect(!fixture.screen.showing_difference);
            try fixture.press(.d);
            try testing.expect(fixture.screen.showing_difference);
            try fixture.press(.d);
            try testing.expect(!fixture.screen.showing_difference);

            try testing.expectEqual(null, fixture.screen.takeApprovalRequest());
            try fixture.press(.a);
            try testing.expectEqual(test_card.Scene.hovered, fixture.screen.takeApprovalRequest().?);
            try testing.expectEqual(null, fixture.screen.takeApprovalRequest());

            fixture.screen.setDifferences(&.{});
            try fixture.settle();
            try testing.expect(!fixture.shows(test_card.review.ids.approve));
        }

        fn expectSeveralScenesAreWalkedAndApprovedByKeys() !void {
            const fixture = try testing.allocator.create(Fixture);
            defer testing.allocator.destroy(fixture);
            fixture.* = .{};
            try fixture.init();
            defer fixture.deinit();
            var long_lines: [300]test_card.review.DifferingLine = undefined;
            for (&long_lines, 0..) |*line, index| line.* = .{ .change = if (index % 2 == 0) .approved_only else .drawn_only, .number = @intCast(index), .text = "rectangle id=text x=0 y=96 w=320 h=208 color=#f5f8fe" };
            const long_files = [_]test_card.review.FileDifference{.{ .name = "pixels", .lines = &long_lines }};
            const short_files = [_]test_card.review.FileDifference{.{ .name = "pixels", .lines = long_lines[0..2] }};
            const differences = [_]test_card.review.SceneDifference{
                differenceOf(.rest, &long_files),
                differenceOf(.pressed, &short_files),
                differenceOf(.scrolled, &long_files),
            };
            fixture.screen.setDifferences(&differences);
            try fixture.settle();
            try testing.expectEqual(test_card.Scene.rest, fixture.screen.selectedScene().?);

            try fixture.press(.right);
            try testing.expectEqual(test_card.Scene.pressed, fixture.screen.selectedScene().?);
            try fixture.press(.n);
            try testing.expectEqual(test_card.Scene.scrolled, fixture.screen.selectedScene().?);
            try fixture.press(.right);
            try testing.expectEqual(test_card.Scene.scrolled, fixture.screen.selectedScene().?);
            try fixture.settle();

            try testing.expectEqual(0, fixture.harness.ui.scrollOffset(test_card.review.ids.text_list)[1]);
            try fixture.press(.page_down);
            try fixture.settle();
            try testing.expect(fixture.harness.ui.scrollOffset(test_card.review.ids.text_list)[1] > 0);

            try fixture.press(.a);
            try testing.expectEqual(test_card.Scene.scrolled, fixture.screen.takeApprovalRequest().?);
            fixture.screen.setDifferences(differences[0..2]);
            try testing.expectEqual(test_card.Scene.pressed, fixture.screen.selectedScene().?);
            try fixture.settle();
            try fixture.press(.p);
            try testing.expectEqual(test_card.Scene.rest, fixture.screen.selectedScene().?);
            try fixture.press(.left);
            try testing.expectEqual(test_card.Scene.rest, fixture.screen.selectedScene().?);
        }
    };
}

test "the review says so when no scene differs, and quits by key" {
    inline for (renderers) |Renderer| try ReviewChecks(Renderer).expectNothingToReviewSaysSo();
}

test "the review of one differing scene toggles its difference and asks for its approval by key" {
    inline for (renderers) |Renderer| try ReviewChecks(Renderer).expectOneSceneIsReviewedByKeys();
}

test "the review of several differing scenes walks them, scrolls the differing lines and asks for each approval by key" {
    inline for (renderers) |Renderer| try ReviewChecks(Renderer).expectSeveralScenesAreWalkedAndApprovedByKeys();
}

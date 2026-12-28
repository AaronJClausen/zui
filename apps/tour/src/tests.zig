const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_design = @import("zui_design");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const tour = @import("zui_tour");

test {
    _ = @import("port_feed_tests.zig");
    _ = @import("schedule_tests.zig");
    _ = @import("harbour_map_tests.zig");
    _ = @import("schedule_and_harbour_tests.zig");
    _ = @import("captain_portal_tests.zig");
    _ = @import("dashboard_tests.zig");
    _ = @import("vessels_tests.zig");
    _ = @import("manifests_tests.zig");
    _ = @import("inspections_tests.zig");
    _ = @import("cargo_flow_tests.zig");
    _ = @import("telemetry_tests.zig");
    _ = @import("incidents_tests.zig");
    _ = @import("stress_tests.zig");
    _ = @import("watch_tests.zig");
    _ = @import("host_services_tests.zig");
    _ = @import("designs_tests.zig");
    _ = @import("rules_tests.zig");
    _ = @import("about_tests.zig");
    _ = @import("pseudo_states_tests.zig");
    _ = @import("corners_tests.zig");
    _ = @import("misplacement_tests.zig");
    _ = @import("table_columns_tests.zig");
    _ = @import("late_moves_tests.zig");
    _ = @import("reach_tests.zig");
}

const testing = std.testing;

const harness_frames_per_second = 60;
const most_decode_waits = 2000;
const decode_wait_milliseconds = 10;
const port_speedup = 30;
pub const frames_per_model_tick = harness_frames_per_second * tour.port.tick_seconds / port_speedup;

/// Twenty seconds of the tour's time: ten minutes of the port's at 30×.
const ten_model_minutes = 20 * std.time.ns_per_s;

pub const default_window: [2]f32 = .{ 1440, 900 };
const cells: zui_glyphs.Placement = .{ .cells = .{ 8, 16 } };

/// A pattern between two colors, as a renderer's `MaterialHandle` offers
/// the Harbour map one.
const PatternMaterial = struct {
    pattern: Pattern = .flat,
    first: zui.Color,
    second: zui.Color = .transparent,
    phase: f32 = 0,
    scale: f32 = 48,

    pub const Pattern = enum { flat, stripes };
};

pub fn FakeRenderer(comptime draws_every_command: bool, comptime placement: zui_glyphs.Placement) type {
    return struct {
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands: zui.CommandSet = if (draws_every_command) .initFull() else .initEmpty();
        pub const zui_corner_shapes: zui.CornerShapeSet = if (draws_every_command) .initFull() else .initOne(.round);
        pub const MaterialHandle = if (draws_every_command) PatternMaterial else void;
        pub const glyph_placement = placement;

        clear_color: zui.Color = .black,

        pub fn zuiSubmit(_: *@This(), _: zui.Surface, _: anytype) !void {}
    };
}

pub fn KitFor(comptime Renderer: type) type {
    return tour.Kit(.{ .Renderer = Renderer, .FontSystem = zui_truetype.Text, .inspector = true, .renderer_name = "a fake renderer" });
}

pub fn Harness(comptime kit: type) type {
    return struct {
        const Self = @This();
        const Ui = kit.Ui;

        text: kit.Text = .{},
        ui: Ui = undefined,
        tour: *tour.Tour(kit) = undefined,
        frame_number: u64 = 0,
        scale: f32 = 1,

        pub fn init(harness: *Self) !void {
            try harness.text.init();
            harness.ui = try .init(testing.allocator, testing.io, &harness.text);
            harness.tour = try testing.allocator.create(tour.Tour(kit));
            harness.tour.init(testing.io, .zero, harness.text.fonts);
            harness.tour.port_feed.stepOnFrames();
        }

        pub fn deinit(harness: *Self) void {
            harness.tour.deinit();
            testing.allocator.destroy(harness.tour);
            harness.ui.deinit(testing.allocator);
        }

        pub fn frame(harness: *Self, viewport: [2]f32) *const Ui.Frame {
            return harness.frameWith(viewport, &.{});
        }

        pub fn frameWith(harness: *Self, viewport: [2]f32, input: []const zui.Event) *const Ui.Frame {
            harness.frame_number += 1;
            var events: [16]zui.Event = undefined;
            @memcpy(events[0..input.len], input);
            var event_count: usize = input.len;
            harness.tour.followSystem(input);
            for (harness.tour.environment_changes.drain()) |change| {
                events[event_count] = .{ .environment = change };
                event_count += 1;
            }
            const params: zui.FrameParams = .{ .now = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60), .viewport = viewport, .scale = @splat(harness.scale) };
            harness.ui.beginFrame(&.{ .params = params, .events = events[0..event_count] }, &harness.tour.sources);
            harness.tour.declare(&harness.ui);
            const result = harness.ui.endFrame();
            harness.tour.observe(&harness.ui, result);
            harness.tour.afterFrame(&harness.ui);
            return result;
        }

        pub fn click(harness: *Self, element_id: zui.Id) !void {
            const placed = harness.frame(default_window);
            const rect = placed.rectOf(element_id) orelse return error.NotPlaced;
            harness.ui.release(placed);
            const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ rect.x + rect.width / 2, rect.y + rect.height / 2 }, .at = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60) };
            harness.ui.release(harness.frameWith(default_window, &.{
                .{ .pointer_move = .{ .pointer = pointer } },
                .{ .pointer_down = .{ .pointer = pointer } },
                .{ .pointer_up = .{ .pointer = pointer } },
            }));
            harness.ui.release(harness.frame(default_window));
        }

        pub fn pressChord(harness: *Self, key: zui.Key, modifiers: zui.Modifiers) void {
            const at: zui.Instant = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60);
            harness.ui.release(harness.frameWith(default_window, &.{ .{ .key_down = .{ .key = key, .modifiers = modifiers, .at = at } }, .{ .key_up = .{ .key = key, .modifiers = modifiers, .at = at } } }));
            harness.ui.release(harness.frame(default_window));
        }

        pub fn pressKey(harness: *Self, key: zui.Key) void {
            const at: zui.Instant = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60);
            harness.ui.release(harness.frameWith(default_window, &.{ .{ .key_down = .{ .key = key, .at = at } }, .{ .key_up = .{ .key = key, .at = at } } }));
            harness.ui.release(harness.frame(default_window));
        }

        pub fn followNextFrame(harness: *Self) !void {
            switch (harness.ui.nextFrame(&harness.tour.sources)) {
                .immediately, .next_display_frame => {},
                .at => |deadline| harness.frame_number = @max(harness.frame_number, std.math.divCeil(u64, deadline.nanoseconds * 60, std.time.ns_per_s) catch unreachable) - 1,
                .on_event => return error.NoFrameAskedFor,
            }
            harness.ui.release(harness.frame(default_window));
        }

        pub fn settledFrame(harness: *Self, screen: tour.Screen, viewport: [2]f32) *const Ui.Frame {
            harness.tour.show(screen);
            for (0..3) |_| harness.ui.release(harness.frame(viewport));
            return harness.frame(viewport);
        }

        /// Frames, with short sleeps between, until every photo decode has landed
        /// or been refused, so that none arrives in a frame drawn next.
        pub fn awaitDecodes(harness: *Self, viewport: [2]f32) !void {
            for (0..most_decode_waits) |_| {
                harness.ui.release(harness.frame(viewport));
                if (!harness.hasDecodesInFlight()) return;
                try std.Io.sleep(testing.io, .fromMilliseconds(decode_wait_milliseconds), .awake);
            }
            return error.DecodesNeverFinished;
        }

        fn hasDecodesInFlight(harness: *const Self) bool {
            for (harness.tour.sources.gate_photos.slots) |slot| switch (slot.state) {
                .wanted, .loading, .abandoned => return true,
                .free, .ready, .releasing => {},
            };
            return false;
        }

        /// Clips deeper inside a screen, like the marquee's, are deliberate and
        /// not counted.
        pub fn textPastStage(frame_to_check: *const Ui.Frame) u32 {
            const stage = frame_to_check.rectOf(tour.stage_id).?;
            const rail = frame_to_check.rectOf(tour.rail_id).?;
            var clip_depth: usize = 0;
            var cut_off: u32 = 0;
            for (frame_to_check.commands()) |command| switch (command.payload) {
                .clip_begin => clip_depth += 1,
                .clip_end => clip_depth -= 1,
                .text => {
                    const inside_window_and_stage_clips_only = clip_depth == 2;
                    const left = command.bounds.x;
                    const right = command.bounds.x + command.bounds.width;
                    const in_rail = left >= rail.x - 1 and right <= rail.x + rail.width + 1;
                    const past_an_edge = right > stage.x + stage.width + 1 or left < stage.x - 1;
                    if (inside_window_and_stage_clips_only and !in_rail and past_an_edge) cut_off += 1;
                },
                else => {},
            };
            return cut_off;
        }

        pub fn stageOverflow(frame_to_check: *const Ui.Frame) [2]f32 {
            const stage = frame_to_check.rectOf(tour.stage_id).?;
            const content = frame_to_check.content_size[frame_to_check.lookup(tour.stage_id.hash).?];
            return .{ @max(0, content[0] - stage.width), @max(0, content[1] - stage.height) };
        }

        pub fn reportSystemMaterial(harness: *Self, shows: bool) void {
            harness.ui.release(harness.frameWith(default_window, &.{.{ .environment = .{ .system_material = shows } }}));
        }

        /// Tab focuses the first control so its ring shows; the caller releases
        /// the frame.
        pub fn frameToAudit(harness: *Self, screen: tour.Screen, theme: zui.Environment.Theme) *const Ui.Frame {
            harness.tour.show(screen);
            harness.ui.release(harness.frame(default_window));
            harness.ui.release(harness.frameWith(default_window, &.{.{ .environment = .{ .theme = theme } }}));
            for (0..30) |_| harness.ui.release(harness.frame(default_window));
            const tab: zui.Event = .{ .key_down = .{ .key = .tab, .at = .zero } };
            harness.ui.release(harness.frameWith(default_window, &.{tab}));
            return harness.frame(default_window);
        }

        pub fn expectTheStatusBarStill() !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            const Timing = struct { total_us: f32, frames: u32, next: zui.NextFrame, shown: []const u8 };
            const timings = [_]Timing{
                .{ .total_us = 50, .frames = 1, .next = .on_event, .shown = "0.05" },
                .{ .total_us = 12340, .frames = 120, .next = .{ .at = .zero }, .shown = "12.34" },
                .{ .total_us = 1234567, .frames = 999, .next = .immediately, .shown = "999+" },
                .{ .total_us = 420, .frames = 60, .next = .on_event, .shown = "0.42" },
            };
            const still = [_]zui.Id{ tour.status_bar_id, tour.performance_readout_id, tour.stage_id } ++ tour.performance_readout_ids ++ tour.port_readout_ids ++ tour.port_status_ids;
            for (kit.offered_screens) |screen| {
                harness.ui.release(harness.settledFrame(screen, default_window));
                var placed: [still.len]zui.Rect = undefined;
                for (timings, 0..) |timing, index| {
                    harness.tour.perf.record(.{ .declare_us = timing.total_us });
                    harness.tour.perf.frames_last_second = timing.frames;
                    harness.tour.perf.next_frame = timing.next;
                    harness.frame_number += 600;
                    const declared = harness.frame(default_window);
                    defer harness.ui.release(declared);
                    try testing.expect(textOf(declared, timing.shown));
                    for (still, &placed) |element_id, *rect| {
                        const now_placed = declared.rectOf(element_id).?;
                        if (index == 0) rect.* = now_placed else try testing.expectEqual(rect.*, now_placed);
                    }
                }
            }
        }

        pub fn expectThePerformancePanelFits() !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            const panel_id = tour.performance_panel_id.child("panel");
            harness.ui.release(harness.settledFrame(kit.offered_screens[0], default_window));
            for ([_]bool{ true, false }) |by_click| {
                if (by_click) try harness.click(tour.performance_readout_id) else harness.pressChord(.i, .{ .control = true });
                try testing.expect(harness.tour.performance_open);
                for (0..10) |_| harness.ui.release(harness.frame(default_window));
                const opened = harness.frame(default_window);
                harness.ui.release(opened);
                if (by_click) try harness.click(tour.performance_readout_id) else harness.pressChord(.i, .{ .control = true });
                try testing.expect(!harness.tour.performance_open);
                const closed = harness.frame(default_window);
                defer harness.ui.release(closed);
                try testing.expect(closed.rectOf(panel_id) == null);
            }

            harness.pressChord(.i, .{ .control = true });
            for (kit.offered_screens) |screen| {
                const opened = harness.settledFrame(screen, default_window);
                defer harness.ui.release(opened);
                try testing.expect(harness.tour.performance_open);
                try testing.expect(opened.diagnostics.ok());
                const panel = opened.rectOf(panel_id).?;
                const status_bar = opened.rectOf(tour.status_bar_id).?;
                try testing.expect(panel.x >= 0 and panel.y >= 0 and panel.x + panel.width <= default_window[0] + 0.01);
                try testing.expect(panel.y + panel.height <= status_bar.y + 0.01);
                const counters = opened.rectOf(tour.performance_counters_id).?;
                try testing.expect(counters.y + counters.height <= panel.y + panel.height + 0.01);
            }
            harness.pressChord(.i, .{ .control = true });
            try testing.expect(!harness.tour.performance_open);

            try harness.click(tour.performance_readout_id);
            try testing.expect(harness.tour.performance_open);
            harness.pressKey(.escape);
            try testing.expect(!harness.tour.performance_open);

            harness.tour.performance_open = true;
            harness.ui.release(harness.settledFrame(.handbook, .{ 1100, 700 }));
            const small = harness.frame(.{ 1100, 700 });
            defer harness.ui.release(small);
            const panel = small.rectOf(panel_id).?;
            try testing.expect(panel.y >= 0 and panel.y + panel.height <= small.rectOf(tour.status_bar_id).?.y + 0.01);
        }

        pub fn expectEveryScreenWithinLimits() !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            for ([_][2]f32{ default_window, .{ 1100, 700 } }) |viewport| {
                for (kit.offered_screens) |screen| {
                    const settled = harness.settledFrame(screen, viewport);
                    defer harness.ui.release(settled);
                    try testing.expectEqual(screen, harness.tour.current);
                    try testing.expect(settled.diagnostics.ok());
                    try testing.expect(settled.elementCount() > 20);
                    _ = harness.tour.port_feed.advanceBy(ten_model_minutes);
                }
            }
        }

        pub fn expectNoScreenMissesAnIcon() !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            for (0..kit.designs.all.len) |design_index| {
                harness.tour.appearance.chooseDesign(design_index);
                for (kit.offered_screens) |screen| {
                    const settled = harness.settledFrame(screen, default_window);
                    defer harness.ui.release(settled);
                    try testing.expectEqual(screen, harness.tour.current);
                    try testing.expect(harness.tour.appearance.tokens.icon_font != null);
                    try testing.expectEqual(0, settled.diagnostics.missing_icons);
                }
            }
        }

        pub fn chooseLanguage(harness: *Self, tag: []const u8) void {
            harness.tour.chooseLanguage(tag);
            harness.ui.release(harness.frame(default_window));
            harness.ui.release(harness.frame(default_window));
        }

        pub fn expectEveryScreenFitsBeneathTheShell(tag: []const u8) !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            harness.chooseLanguage(tag);
            try testing.expectEqualStrings(tag, harness.tour.messages.selected());
            for ([_][2]f32{ default_window, .{ 1100, 700 } }) |viewport| {
                for (kit.offered_screens) |screen| {
                    _ = harness.tour.port_feed.advanceBy(ten_model_minutes);
                    const settled = harness.settledFrame(screen, viewport);
                    defer harness.ui.release(settled);
                    const shown: Shown = .{ .language = tag, .screen = screen, .viewport = viewport };
                    try shown.expect(settled.diagnostics.ok(), "its frame's diagnostics are not ok");
                    try shown.expect(harness.tour.messages.diagnostics().cut_arguments == 0, "a message's text argument was cut");
                    const root = settled.rectOf(tour.root_id).?;
                    try shown.expect(root.width <= viewport[0] and root.height <= viewport[1], "the shell is larger than the window");
                    for ([_]zui.Id{ tour.title_bar_id, tour.banner_id, tour.scenario_dropdown_id, tour.rail_id, tour.status_bar_id, tour.stage_id }) |part| {
                        const placed = settled.rectOf(part).?;
                        try shown.expect(placed.x >= -0.01 and placed.y >= -0.01 and placed.x + placed.width <= viewport[0] + 0.01 and placed.y + placed.height <= viewport[1] + 0.01, "a part of the shell is outside the window");
                    }
                    const overflow = stageOverflow(settled);
                    try shown.expect(overflow[1] == 0, "the page scrolls vertically");
                    if (viewport[0] != default_window[0]) continue;
                    try shown.expect(overflow[0] == 0, "the page scrolls sideways");
                    try shown.expect(textPastStage(settled) == 0, "text runs past the stage");
                }
            }
            try harness.tour.messages.diagnostics().check();
        }

        pub fn expectEveryScreenMirrored() !void {
            var harness: Self = .{};
            try harness.init();
            defer harness.deinit();
            harness.tour.settings.layout_direction = .right_to_left;
            var segmented_controls: usize = 0;
            for (kit.offered_screens) |screen| {
                const settled = harness.settledFrame(screen, default_window);
                defer harness.ui.release(settled);
                try testing.expect(settled.flags[settled.lookup(tour.root_id.hash).?].mirrored);
                try testing.expect(settled.rectOf(tour.rail_id).?.x > settled.rectOf(tour.stage_id).?.x);
                if (zui_testing.frame_queries.rowOutOfOrder(settled)) |row| {
                    std.debug.print("on {t}, the row at {d}, id {x}, is out of order\n", .{ screen, row, settled.element_id[row] });
                    return error.RowNotMirrored;
                }
                segmented_controls += try expectSegmentedThumbsUnderTheirChoice(settled);
            }
            try testing.expect(segmented_controls > 0);
        }

        /// Returns how many segmented controls it found.
        fn expectSegmentedThumbsUnderTheirChoice(settled: *const Ui.Frame) !usize {
            var found: usize = 0;
            for (0..settled.elementCount()) |index| {
                const bar_index: Ui.Index = @intCast(index);
                const bar: zui.Id = .{ .hash = settled.element_id[bar_index] };
                const first = settled.lookup(bar.indexedChild("segment", 0).hash) orelse continue;
                if (settled.parent[first] != bar_index) continue;
                var children = settled.children(bar_index);
                const thumb = while (children.next()) |child| {
                    if (settled.flags[child].floating) break settled.inspect(child).rect;
                } else return error.NoThumb;
                const middle: [2]f32 = .{ thumb.x + thumb.width / 2, thumb.y + thumb.height / 2 };
                var under: ?usize = null;
                var checked: ?usize = null;
                var segment_index: usize = 0;
                while (settled.lookup(bar.indexedChild("segment", segment_index).hash)) |segment| : (segment_index += 1) {
                    if (settled.inspect(segment).rect.contains(middle)) under = segment_index;
                    const node = try zui_testing.frame_queries.nodeOf(settled, bar.indexedChild("segment", segment_index));
                    if (node.state.checked == .checked) checked = segment_index;
                }
                try testing.expect(checked != null);
                try testing.expectEqual(checked, under);
                found += 1;
            }
            return found;
        }
    };
}

pub const renderers = .{
    FakeRenderer(true, .pixel_grid),
    FakeRenderer(false, .pixel_grid),
    FakeRenderer(true, cells),
    FakeRenderer(false, cells),
};

test "right to left, every screen's rows run in reverse and each segmented control's thumb sits under its choice" {
    try Harness(KitFor(FakeRenderer(true, .pixel_grid))).expectEveryScreenMirrored();
}

test "the layout direction chosen in the settings mirrors the tour, and a click on the thumb keeps the choice" {
    const Kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(Kit) = .{};
    try harness.init();
    defer harness.deinit();
    const tall_window: [2]f32 = .{ 1440, 1600 };
    const direction_id: zui.Id = .of("settings.direction");
    const right_to_left_segment = direction_id.indexedChild("segment", 1);
    const Clicks = struct {
        fn at(clicked: *Harness(Kit), position: [2]f32) void {
            const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = .fromNanoseconds(clicked.frame_number * std.time.ns_per_s / 60) };
            clicked.ui.release(clicked.frameWith(tall_window, &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } }, .{ .pointer_up = .{ .pointer = pointer } } }));
            for (0..30) |_| clicked.ui.release(clicked.frame(tall_window));
        }
    };

    harness.tour.openSettings(.appearance);
    const shown = harness.settledFrame(.settings, tall_window);
    const segment = shown.rectOf(right_to_left_segment).?;
    harness.ui.release(shown);
    Clicks.at(&harness, .{ segment.x + segment.width / 2, segment.y + segment.height / 2 });
    try testing.expectEqual(zui.ReadingDirection.right_to_left, harness.tour.settings.layout_direction.?);

    const mirrored = harness.frame(tall_window);
    try testing.expect(mirrored.flags[mirrored.lookup(tour.root_id.hash).?].mirrored);
    const chosen = mirrored.rectOf(right_to_left_segment).?;
    try testing.expect(chosen.x < mirrored.rectOf(direction_id.indexedChild("segment", 0)).?.x);
    harness.ui.release(mirrored);
    Clicks.at(&harness, .{ chosen.x + chosen.width / 2, chosen.y + chosen.height / 2 });
    try testing.expectEqual(zui.ReadingDirection.right_to_left, harness.tour.settings.layout_direction.?);
}

test "every screen a renderer is offered declares within its limits, in the default window and a small one" {
    inline for (renderers) |Renderer| try Harness(KitFor(Renderer)).expectEveryScreenWithinLimits();
}

test "every screen fits beneath the shell in the default window, and its height in a small one, in pixels and in cells" {
    inline for (renderers) |Renderer| try Harness(KitFor(Renderer)).expectEveryScreenFitsBeneathTheShell("en");
}

test "every screen fits beneath the shell in en-XA and ar-XB, in pixels and in cells" {
    inline for (renderers) |Renderer| {
        for (tour.messages.tags[1..]) |tag| try Harness(KitFor(Renderer)).expectEveryScreenFitsBeneathTheShell(tag);
    }
}

test "formatted text past its buffer keeps the whole characters that fit and counts the cut" {
    const Shell = KitFor(FakeRenderer(true, .pixel_grid)).Shell;
    var buffer: [Shell.printed_text_capacity]u8 = undefined;
    const before = Shell.printedTextCuts();

    const plain = "a" ** 600;
    try testing.expectEqualStrings(plain[0..512], Shell.printFitting(&buffer, "{s}", .{plain}));
    try testing.expectEqual(before + 1, Shell.printedTextCuts());

    const accented = "é" ** 300;
    try testing.expectEqualStrings(accented[0..512], Shell.printFitting(&buffer, "{s}", .{accented}));
    const odd_offset = "x" ++ accented;
    try testing.expectEqualStrings(odd_offset[0..511], Shell.printFitting(&buffer, "{s}", .{odd_offset}));
    try testing.expectEqual(before + 3, Shell.printedTextCuts());

    try testing.expectEqualStrings("12 fits", Shell.printFitting(&buffer, "{d} fits", .{12}));
    try testing.expectEqual(before + 3, Shell.printedTextCuts());
}

pub fn printFinding(theme: zui.Environment.Theme, screen: tour.Screen, finding: zui_design.Finding) void {
    switch (finding.measured) {
        .text_contrast => |text| std.debug.print("{t} {t}: element {?d}, text #{x:0>2}{x:0>2}{x:0>2} on #{x:0>2}{x:0>2}{x:0>2}, Lc {d:.1} and {d:.2}:1\n", .{
            theme,                            screen,              finding.element,
            text.foreground.r,                text.foreground.g,   text.foreground.b,
            text.background.r,                text.background.g,   text.background.b,
            text.measured.lightness_contrast, text.measured.ratio,
        }),
        .target_size => |size| std.debug.print("{t} {t}: element {?d}, a target {d:.1} by {d:.1}, under {d}\n", .{ theme, screen, finding.element, size.size[0], size.size[1], size.floor }),
        else => std.debug.print("{t} {t}: {any}\n", .{ theme, screen, finding }),
    }
}

test "no screen of the tour misses an icon in any design, in pixels and in cells" {
    inline for (renderers) |Renderer| try Harness(KitFor(Renderer)).expectNoScreenMissesAnIcon();
}

test "the status bar keeps its place and its readouts' width over frames of different timings, on every screen" {
    inline for (renderers) |Renderer| try Harness(KitFor(Renderer)).expectTheStatusBarStill();
}

test "the status bar's readout and Ctrl+I open the performance panel inside the window above the status bar, and close it, in pixels and in cells" {
    inline for (renderers) |Renderer| try Harness(KitFor(Renderer)).expectThePerformancePanelFits();
}

pub const Desktop = enum {
    hidden,
    /// Through a material that may come to any color.
    blurred,
    /// Through a material tinted to the system's theme, as Mica.
    tinted,

    fn range(desktop: Desktop, theme: zui.Environment.Theme) ?zui.ColorRange {
        if (desktop != .tinted) return null;
        return switch (theme) {
            .light => .{ .darkest = .rgb(0xdde7ba), .lightest = .white },
            .dark => .{ .darkest = .rgb(0x121212), .lightest = .rgb(0x372c55) },
        };
    }

    pub fn changesIn(desktop: Desktop, theme: zui.Environment.Theme) [3]zui.Event {
        return .{
            .{ .environment = .{ .theme = theme } },
            .{ .environment = .{ .system_material = desktop != .hidden } },
            .{ .environment = .{ .system_material_range = desktop.range(theme) } },
        };
    }

    pub fn auditOptions(desktop: Desktop, theme: zui.Environment.Theme, tokens: anytype) zui_design.AuditOptions {
        const any_color: zui.ColorRange = .{ .darkest = .black, .lightest = .white };
        return .{
            .page_background = tokens.colors.get(.idle).get(.background),
            .page_stands_for = if (desktop == .hidden) null else desktop.range(theme) orelse any_color,
            .focus_ring_color = tokens.colors.get(.focused).get(.focus),
        };
    }
};

const ScreenAudit = struct {
    tag: []const u8,
    desktop: Desktop,
};

fn expectEveryScreenAuditsClean(comptime Renderer: type, desktop: Desktop) !void {
    try zui_testing.expectEach(testing.io, KitFor(Renderer).designs.all.len, ScreenAudit{ .tag = "en", .desktop = desktop }, AuditOn(Renderer).expectEveryScreenCleanIn);
}

fn AuditOn(comptime Renderer: type) type {
    const kit = KitFor(Renderer);
    return struct {
        fn expectEveryScreenCleanIn(shown: ScreenAudit, design_index: usize) !void {
            var harness: Harness(kit) = .{};
            try harness.init();
            defer harness.deinit();
            harness.chooseLanguage(shown.tag);
            try testing.expectEqualStrings(shown.tag, harness.tour.messages.selected());
            const room = try testing.allocator.alloc(zui_design.Finding, 1024);
            defer testing.allocator.free(room);
            var finding_count: usize = 0;
            harness.tour.appearance.chooseDesign(design_index);
            for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
                harness.ui.release(harness.frameWith(default_window, &shown.desktop.changesIn(theme)));
                for (kit.offered_screens) |screen| {
                    const audited = harness.frameToAudit(screen, theme);
                    defer harness.ui.release(audited);
                    try testing.expectEqual(theme, harness.tour.appearance.preferences.?.theme);
                    try testing.expectEqual(design_index, harness.tour.appearance.chosen_design);
                    try testing.expectEqual(shown.desktop != .hidden, harness.tour.showsSystemMaterial());
                    try testing.expect(audited.diagnostics.ok());
                    const findings = zui_design.audit(audited, shown.desktop.auditOptions(theme, &harness.tour.appearance.tokens), room);
                    try testing.expectEqual(0, findings.dropped);
                    for (findings.slice()) |finding| {
                        std.debug.print("{s}, {s}, {s}: ", .{ shown.tag, kit.designs.all[design_index].name, @typeName(Renderer) });
                        printFinding(theme, screen, finding);
                    }
                    finding_count += findings.slice().len;
                }
            }
            try testing.expectEqual(0, finding_count);
        }
    };
}

test "every screen audits clean in every design, in light and dark, after Tab focuses a control, in pixels and in cells" {
    inline for (renderers) |Renderer| try expectEveryScreenAuditsClean(Renderer, .hidden);
}

test "every screen audits clean over a black and a white desktop shown by the system's material, in every design, in light and dark" {
    try expectEveryScreenAuditsClean(renderers[0], .blurred);
}

test "every screen audits clean over all that a material tinted to the system's theme may come to, in every design, in light and dark" {
    try expectEveryScreenAuditsClean(renderers[0], .tinted);
}

fn expectOpaque(color: ?zui.Color) !void {
    try testing.expectEqual(255, (color orelse return error.NoBackground).a);
}

fn backgroundOf(frame: anytype, element_id: zui.Id) ?zui.Color {
    const decoration = frame.decorationOf(frame.lookup(element_id.hash).?) orelse return null;
    return decoration.background;
}

test "the system's material shows behind the title bar, the rail, the page and the status bar as one surface, and through cards, until the host, the user's transparency or a high contrast hides it" {
    var harness: Harness(KitFor(renderers[0])) = .{};
    try harness.init();
    defer harness.deinit();
    const chrome = [_]zui.Id{ tour.title_bar_id, tour.rail_id, tour.status_bar_id };

    const Hidden = enum { by_the_host, by_transparency, by_contrast };
    for ([_]?Hidden{ .by_the_host, null, .by_transparency, null, .by_contrast, null }) |hidden| {
        harness.reportSystemMaterial(hidden != .by_the_host);
        harness.tour.appearance.choices.transparency = if (hidden == .by_transparency) 0 else null;
        harness.tour.appearance.choices.contrast = if (hidden == .by_contrast) 1 else null;
        const shown = harness.settledFrame(.settings, default_window);
        defer harness.ui.release(shown);
        try testing.expect(shown.diagnostics.ok());
        try testing.expectEqual(hidden == null, harness.tour.showsSystemMaterial());
        const card = harness.tour.shell(&harness.ui).cardSurface();
        if (hidden != null) {
            try expectOpaque(backgroundOf(shown, tour.root_id));
            for (chrome) |element_id| try expectOpaque(backgroundOf(shown, element_id));
            try expectOpaque(card);
            try testing.expectEqual(harness.tour.background(), harness.tour.clearColor());
        } else {
            try testing.expect(backgroundOf(shown, tour.root_id).?.a < 255);
            for (chrome) |element_id| try testing.expectEqual(null, backgroundOf(shown, element_id));
            try testing.expect(card.a < 255);
            try testing.expectEqual(zui.Color.transparent, harness.tour.clearColor());
        }
    }
}

test "the tour's tint is nearly clear only over a material tinted to the theme it shows, and cards stay a step lighter there" {
    const kit = KitFor(renderers[0]);
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const least_step_of_three_channels = 6;
    for ([_]zui.Environment.Theme{ .light, .dark }) |system_theme| {
        for ([_]Desktop{ .blurred, .tinted }) |desktop| {
            for ([_]?zui.Environment.Theme{ null, .light, .dark }) |chosen_theme| {
                harness.tour.appearance.choices.theme = chosen_theme;
                harness.ui.release(harness.frameWith(default_window, &desktop.changesIn(system_theme)));
                harness.ui.release(harness.settledFrame(.settings, default_window));
                const shown = chosen_theme orelse system_theme;
                const nearly_clear = desktop == .tinted and shown == system_theme;
                const design_sets = &harness.tour.design_sets;
                const designs = if (nearly_clear) &design_sets.on_tinted_material else &design_sets.on_material;
                try testing.expectEqual(&designs.getPtrConst(shown)[0], &harness.tour.appearance.designs[0]);
                if (!nearly_clear) continue;
                const range = desktop.range(system_theme).?;
                const page = if (system_theme == .dark) range.lightest else range.darkest;
                const card = harness.tour.shell(&harness.ui).cardSurface();
                var solid = card;
                solid.a = 255;
                const drawn = page.mix(solid, @as(f32, @floatFromInt(card.a)) / 255);
                const before = @as(u32, page.r) + page.g + page.b;
                try testing.expect(@as(u32, drawn.r) + drawn.g + drawn.b >= before + least_step_of_three_channels);
            }
        }
    }
}

test "popups stay opaque over the system's material" {
    var harness: Harness(KitFor(renderers[0])) = .{};
    try harness.init();
    defer harness.deinit();
    harness.reportSystemMaterial(true);
    harness.tour.openWatch();
    const shown = harness.settledFrame(.dashboard, default_window);
    defer harness.ui.release(shown);
    try expectOpaque(backgroundOf(shown, tour.watch_id.child("panel")));
}

test "once the system's material is gone every screen is drawn as if it had never shown" {
    const kit = KitFor(renderers[0]);
    var never: Harness(kit) = .{};
    try never.init();
    defer never.deinit();
    var once: Harness(kit) = .{};
    try once.init();
    defer once.deinit();
    once.reportSystemMaterial(true);
    never.reportSystemMaterial(false);
    once.reportSystemMaterial(false);
    never.reportSystemMaterial(false);
    for (kit.offered_screens) |screen| {
        const expected = never.settledFrame(screen, default_window);
        defer never.ui.release(expected);
        const actual = once.settledFrame(screen, default_window);
        defer once.ui.release(actual);
        try testing.expectEqualDeep(expected.commands(), actual.commands());
    }
}

const pseudo_locales = tour.messages.tags[1..];

fn expectEveryScreenCleanInAPseudoLocale(_: void, index: usize) !void {
    const tag = pseudo_locales[index % pseudo_locales.len];
    inline for (renderers, 0..) |Renderer, renderer_index| {
        if (index / pseudo_locales.len == renderer_index) try AuditOn(Renderer).expectEveryScreenCleanIn(.{ .tag = tag, .desktop = .hidden }, 0);
    }
}

test "every screen audits clean in en-XA and ar-XB, in the default design, in light and dark, after Tab focuses a control, in pixels and in cells" {
    try zui_testing.expectEach(testing.io, renderers.len * pseudo_locales.len, {}, expectEveryScreenCleanInAPseudoLocale);
}

const Shown = struct {
    language: []const u8,
    screen: tour.Screen,
    viewport: [2]f32,

    fn expect(shown: Shown, condition: bool, comptime failure: []const u8) !void {
        if (condition) return;
        std.debug.print("{s}, {t}, {d} by {d}: " ++ failure ++ "\n", .{ shown.language, shown.screen, shown.viewport[0], shown.viewport[1] });
        return error.TestUnexpectedResult;
    }
};

pub fn Driven(comptime kit: type) type {
    return struct {
        const Self = @This();
        const Tour = tour.Tour(kit);

        text: kit.Text = .{},
        ui: kit.Ui = undefined,
        tour: *Tour = undefined,
        driver: zui_testing.Driver(kit.Ui) = undefined,

        pub fn init(driven: *Self) !void {
            try driven.text.init();
            driven.ui = try .init(testing.allocator, testing.io, &driven.text);
            driven.tour = try testing.allocator.create(Tour);
            driven.tour.init(testing.io, .zero, driven.text.fonts);
            driven.driver = .{ .ui = &driven.ui, .sources = &driven.tour.sources, .viewport = default_window };
        }

        pub fn deinit(driven: *Self) void {
            driven.tour.deinit();
            testing.allocator.destroy(driven.tour);
            driven.ui.deinit(testing.allocator);
        }

        pub fn frames(driven: *Self, count: usize) !void {
            for (0..count) |_| _ = try driven.driver.frame(driven.tour, Tour.declare, &.{});
        }

        pub fn press(driven: *Self, keys: []const zui.Key) !void {
            _ = try driven.driver.pressKeys(driven.tour, Tour.declare, keys);
            try driven.frames(1);
        }

        pub fn chord(driven: *Self, key: zui.Key) !void {
            driven.driver.modifiers = .{ .control = true };
            defer driven.driver.modifiers = .{};
            try driven.press(&.{key});
        }

        pub fn click(driven: *Self, element_id: zui.Id) !void {
            _ = try driven.driver.click(driven.tour, Tour.declare, element_id);
            try driven.frames(1);
        }

        pub fn systemReports(driven: *Self, reported: []const zui.EnvironmentChange) !*const kit.Ui.Frame {
            var events: [32]zui.Event = undefined;
            for (reported, events[0..reported.len]) |change, *event| event.* = .{ .environment = change };
            driven.tour.followSystem(events[0..reported.len]);
            var event_count = reported.len;
            for (driven.tour.environment_changes.drain()) |change| {
                events[event_count] = .{ .environment = change };
                event_count += 1;
            }
            return driven.driver.frame(driven.tour, Tour.declare, events[0..event_count]);
        }

        pub fn focused(driven: *const Self, element_id: zui.Id) bool {
            return driven.ui.focused(element_id);
        }

        pub fn tabReaches(driven: *Self, element_id: zui.Id, most: usize) !bool {
            for (0..most) |_| {
                try driven.press(&.{.tab});
                if (driven.focused(element_id)) return true;
            }
            return false;
        }
    };
}

fn queuedCount(queue: *const tour.Kit(.{ .Renderer = FakeRenderer(true, .pixel_grid), .FontSystem = zui_truetype.Text, .inspector = true, .renderer_name = "a fake renderer" }).EnvironmentQueue, change: zui.EnvironmentChange) usize {
    var count: usize = 0;
    for (queue.changes[0..queue.count]) |queued| {
        if (std.meta.eql(queued, change)) count += 1;
    }
    return count;
}

test "every setting of the Settings page is reached and changed by keyboard" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    try driven.frames(3);

    try driven.chord(.comma);
    try testing.expectEqual(tour.Screen.settings, app.current);
    const sections = tour.settings_sections_id;
    const most = 60;

    try testing.expect(try driven.tabReaches(.of("settings.name"), most));
    _ = try driven.driver.typeText(driven.tour, @TypeOf(driven.tour.*).declare, "!");
    try testing.expect(std.mem.endsWith(u8, app.settings.profile.name.slice(), "!"));
    try testing.expect(try driven.tabReaches(.of("settings.email"), most));
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.role").indexedChild("segment", 0), most));
    try driven.press(&.{.right});
    try testing.expectEqual(tour.Role.captain, app.settings.profile.role);

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 0), most));
    try driven.press(&.{.down});
    try testing.expectEqual(@as(usize, 1), @intFromEnum(app.screens.settings.section));
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.direction").indexedChild("segment", 0), most));
    try driven.press(&.{.right});
    try testing.expectEqual(@as(usize, 1), queuedCount(&app.environment_changes, .{ .direction = .right_to_left }));
    const zoom_before = app.zoom;
    try testing.expect(try driven.tabReaches(.of("settings.zoom_in"), most));
    try driven.press(&.{.enter});
    try testing.expect(app.zoom > zoom_before);
    try testing.expect(try driven.tabReaches(.of("settings.zoom_reset"), most));
    try driven.press(&.{.enter});
    try testing.expectEqual(@as(f32, 1), app.zoom);

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 1), most));
    try driven.press(&.{.down});
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.delivery").indexedChild("category", 0).indexedChild("segment", 0), most));
    try driven.press(&.{.left});
    try testing.expectEqual(tour.Delivery.desktop, app.settings.notifications.delivery.get(.requests));
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.quiet_from").child("hour"), most));
    try driven.press(&.{.up});
    try testing.expectEqual(@as(u8, 23), app.settings.notifications.quiet_from.hour);
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.quiet_until").child("hour"), most));
    try driven.press(&.{.down});
    try testing.expectEqual(@as(u8, 5), app.settings.notifications.quiet_until.hour);
    try testing.expect(try driven.tabReaches(.of("settings.send_test"), most));
    try driven.press(&.{.enter});
    try testing.expectEqual(@as(usize, 1), app.toasts.waiting().len);

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 2), most));
    try driven.press(&.{.down});
    inline for (.{ "settings.units.Speed", "settings.units.Depth", "settings.units.Clock", "settings.units.Hours" }) |unit| {
        try testing.expect(try driven.tabReaches(zui.Id.of(unit).indexedChild("segment", 0), most));
        try driven.press(&.{.left});
    }
    try testing.expectEqualDeep(tour.Units{ .speed = .kilometres_per_hour, .depth = .feet, .clock = .utc, .hours = .twelve }, app.settings.units);

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 3), most));
    try driven.press(&.{.down});
    try testing.expect(try driven.tabReaches(tour.settings_rules_id.child("under_keel_clearance"), most));
    try driven.press(&.{.up});
    try testing.expectEqual(@as(u16, 9), app.screens.settings.sent_rules.?.rules.under_keel_clearance_decimetres);
    try testing.expect(try driven.tabReaches(tour.settings_rules_id.child("grid_priority"), most));
    try driven.press(&.{.down});
    try testing.expect(app.screens.settings.sent_rules.?.reefers_first);

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 4), most));
    try driven.press(&.{.down});
    try testing.expect(try driven.tabReaches(.of("settings.simulation.weather"), most));
    try driven.press(&.{.right});
    try testing.expectEqual(@as(u16, 125), app.port_feed.conditions.weather_severity_percent);
    try testing.expect(try driven.tabReaches(.of("settings.simulation.traffic"), most));
    try driven.press(&.{.left});
    try testing.expectEqual(@as(u16, 75), app.port_feed.conditions.traffic_percent);

    app.openSettings(.appearance);
    try driven.frames(2);
    try testing.expect(try driven.tabReaches(zui.Id.of("settings.readout").indexedChild("segment", 1), most));
    try driven.press(&.{.left}); // the direction step above left the page right to left
    try testing.expectEqual(tour.PerformanceReadout.status_bar_and_strip, app.settings.performance_readout);
    try testing.expect(try driven.tabReaches(.of("settings.live"), most));
    try driven.press(&.{.space});
    try testing.expect(app.live);
    try testing.expect(try driven.tabReaches(.of("settings.heartbeat"), most));
    try driven.press(&.{.space});
    try testing.expect(!app.heartbeat);
    try testing.expect(try driven.tabReaches(.of("settings.open_performance"), most));
    try driven.press(&.{.enter});
    try testing.expect(app.performance_open);

    app.openSettings(.simulation);
    try driven.frames(2);
    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 5), most));
    try driven.press(&.{.down});
    try testing.expect(try driven.tabReaches(.of("settings.zui_debug"), most));
    try driven.press(&.{.space});
    try testing.expect(app.zui_debug_open);
    try driven.press(&.{.space});
    try testing.expect(try driven.tabReaches(.of("settings.watch.open"), most));
    try driven.press(&.{.enter});
    try testing.expect(app.watch_open);
    try testing.expect(try driven.tabReaches(.of("settings.stress.vessels"), most));
    try driven.press(&.{.right});
    try testing.expectEqual(@as(u32, 100), app.settings.stress.extra_vessels);
    try testing.expect(try driven.tabReaches(.of("settings.stress.rings"), most));
    try driven.press(&.{.right});
    try testing.expectEqual(@as(u32, 500), app.settings.stress.range_rings);
    try testing.expect(try driven.tabReaches(.of("settings.stress.reset"), most));
    try driven.press(&.{.enter});
    try testing.expect(!app.settings.stress.active());

    try testing.expect(try driven.tabReaches(sections.indexedChild("item", 6), most));
    try driven.press(&.{.down});
    try testing.expect(try driven.tabReaches(.of("settings.about.zui"), most));
    try driven.press(&.{.enter});
    try testing.expect(app.about_open);
}

test "a theme fixed by the user and set back to the system's follows the next change of the system's theme" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    try driven.frames(2);
    try testing.expectEqual(zui.Environment.Theme.dark, app.appearance.preferences.?.theme);
    _ = try driven.systemReports(&.{.{ .theme = .light }});
    _ = try driven.frames(1);
    try testing.expectEqual(zui.Environment.Theme.light, app.appearance.preferences.?.theme);

    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);
    try testing.expect(try driven.tabReaches(tour.settings_appearance_id.child("theme").indexedChild("segment", 0), 120));
    try driven.press(&.{.right});
    try driven.press(&.{.right});
    try testing.expectEqual(@as(?zui.Environment.Theme, .dark), app.appearance.choices.theme);
    _ = try driven.systemReports(&.{.{ .theme = .light }});
    _ = try driven.frames(1);
    try testing.expectEqual(zui.Environment.Theme.dark, app.appearance.preferences.?.theme);
    try driven.press(&.{.left});
    try driven.press(&.{.left});
    try testing.expectEqual(@as(?zui.Environment.Theme, null), app.appearance.choices.theme);
    try driven.frames(1);
    try testing.expectEqual(zui.Environment.Theme.light, app.appearance.preferences.?.theme);

    _ = try driven.systemReports(&.{.{ .theme = .dark }});
    _ = try driven.frames(1);
    try testing.expectEqual(zui.Environment.Theme.dark, app.appearance.preferences.?.theme);
    try testing.expectEqual(zui.Environment.Theme.dark, driven.ui.environment().theme);
    _ = try driven.systemReports(&.{.{ .theme = .light }});
    _ = try driven.frames(1);
    try testing.expectEqual(zui.Environment.Theme.light, app.appearance.preferences.?.theme);
}

test "a page chosen in Settings is every screen's background and makes the theme its side, and a theme chosen after returns the design's page" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    _ = try driven.systemReports(&.{.{ .theme = .dark }});
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);
    const page_control = tour.settings_appearance_id.child("page");
    const paper_swatch = 1;
    const paper = app.appearance.page_swatches[paper_swatch];
    try testing.expect(try driven.tabReaches(page_control.indexedChild("swatch", paper_swatch), 150));
    try driven.press(&.{.space});
    try driven.frames(1);
    try testing.expectEqual(@as(?zui.Color, paper), app.appearance.choices.page);
    try testing.expectEqual(paper, app.appearance.tokens.colors.get(.idle).get(.background));
    try testing.expectEqual(zui.Environment.Theme.light, app.appearance.preferences.?.theme);
    try testing.expectEqual(@as(?zui.Environment.Theme, .light), app.appearance.shown(.theme));

    try testing.expect(try driven.tabReaches(tour.settings_appearance_id.child("theme").indexedChild("segment", 1), 150));
    try driven.press(&.{.right});
    try driven.frames(1);
    try testing.expectEqual(@as(?zui.Color, null), app.appearance.choices.page);
    try testing.expectEqual(zui.Environment.Theme.dark, app.appearance.preferences.?.theme);
    try testing.expectEqual(app.appearance.designPage(), app.appearance.tokens.colors.get(.idle).get(.background));
}

test "a degree of reduced motion the user chooses holds through the system's changes, and set back follows the system's" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    try driven.frames(2);
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);
    const reduced_motion = tour.settings_appearance_id.child("reduced_motion");
    try testing.expect(try driven.tabReaches(reduced_motion, 60));
    inline for (0..2) |_| try driven.press(&.{.down});
    try testing.expectEqual(@as(?zui.ReducedMotion, .some), app.appearance.choices.reduced_motion);
    _ = try driven.systemReports(&.{});
    try testing.expectEqual(zui.ReducedMotion.some, driven.ui.environment().reducedMotion());

    _ = try driven.systemReports(&.{.{ .reduced_motion = true }});
    _ = try driven.systemReports(&.{});
    try testing.expectEqual(zui.ReducedMotion.some, driven.ui.environment().reducedMotion());

    inline for (0..2) |_| try driven.press(&.{.up});
    try testing.expectEqual(@as(?zui.ReducedMotion, null), app.appearance.choices.reduced_motion);
    _ = try driven.systemReports(&.{});
    try testing.expectEqual(zui.ReducedMotion.all, driven.ui.environment().reducedMotion());
    _ = try driven.systemReports(&.{.{ .reduced_motion = false }});
    try testing.expectEqual(zui.ReducedMotion.none, driven.ui.environment().reducedMotion());
    try testing.expectEqual(zui.ReducedMotion.none, app.appearance.preferences.?.reduced_motion);
}

const window_as_tall_as_appearance: [2]f32 = .{ 1440, 4000 };

test "the animations and animation style settings say what each option does, and a chosen Off disables the style and speed with the reason" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    driven.driver.viewport = window_as_tall_as_appearance;
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);
    const settings = app.appearance.words.settings;
    inline for (.{ .motion_style, .motion_target, .reduced_motion }) |which| {
        inline for (@typeInfo(zui_design.ValueOf(which)).@"enum".fields) |tag| {
            try testing.expect(!std.mem.eql(u8, "None", @field(@field(settings, @tagName(which)).values, tag.name)));
        }
    }
    try testing.expectEqualStrings("Animation style", settings.motion_style.label);
    try testing.expectEqualStrings("Instant", settings.motion_style.values.none);
    try testing.expectEqualStrings("Smooth", settings.motion_style.values.smooth);
    try testing.expectEqualStrings("Bouncy", settings.motion_style.values.bouncy);
    try testing.expectEqualStrings("Animation speed", settings.motion_target.label);
    try testing.expectEqualStrings("Animations", settings.reduced_motion.label);
    try testing.expectEqualStrings("All", settings.reduced_motion.values.none);
    try testing.expectEqualStrings("No slow ones", settings.reduced_motion.values.some);
    try testing.expectEqualStrings("Quick ones only", settings.reduced_motion.values.most);
    try testing.expectEqualStrings("Off", settings.reduced_motion.values.all);

    var page = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
    try testing.expect(textOf(page, "Animations"));
    try testing.expect(textOf(page, "System (All)"));
    try testing.expect(!(try zui_testing.frame_queries.nodeOf(page, tour.settings_appearance_id.child("motion_style"))).state.disabled);
    try testing.expect(page.rectOf(tour.settings_appearance_id.child("motion_sample").child("track")) != null);

    app.appearance.write(.reduced_motion, .all);
    try driven.frames(2);
    page = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
    try testing.expect((try zui_testing.frame_queries.nodeOf(page, tour.settings_appearance_id.child("motion_style"))).state.disabled);
    try testing.expect((try zui_testing.frame_queries.nodeOf(page, tour.settings_appearance_id.child("motion_target"))).state.disabled);
    try testing.expect(textOf(page, "Animations are off."));
}

test "Appearance offers the motion style and the animation speed, and a bouncy style loosens the springs" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    driven.driver.viewport = window_as_tall_as_appearance;
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);
    const appearance = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
    try testing.expect(textOf(appearance, "Animation style"));
    try testing.expect(appearance.rectOf(tour.settings_appearance_id.child("motion_style")) != null);
    try testing.expect(appearance.rectOf(tour.settings_appearance_id.child("motion_target")) != null);

    try testing.expectEqual(1, app.appearance.tokens.motion.toggle.damping_ratio);
    app.appearance.write(.motion_style, .bouncy);
    try driven.frames(2);
    try testing.expect(app.appearance.tokens.motion.toggle.damping_ratio < 1);
}

test "Color adjustments and the contrast dial are changed by keyboard, in pixels and in cells" {
    inline for (.{ FakeRenderer(true, .pixel_grid), FakeRenderer(true, cells) }) |Renderer| {
        const kit = KitFor(Renderer);
        var driven: Driven(kit) = .{};
        try driven.init();
        defer driven.deinit();
        const app = driven.tour;
        driven.driver.viewport = window_as_tall_as_appearance;
        try driven.chord(.comma);
        app.screens.settings.section = .appearance;
        try driven.frames(2);
        const page = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
        try testing.expect(textOf(page, "Contrast"));
        try testing.expect(textOf(page, "Color adjustments"));
        try testing.expect(textStartingWith(page, "Hold the colors") != null);
        try testing.expect(!textOf(page, "Color vision"));

        const contrast = tour.settings_appearance_id.child("contrast");
        try testing.expect(try driven.tabReaches(contrast.child("system"), 150));
        try driven.press(&.{.space});
        try testing.expectEqual(@as(?f32, 0), app.appearance.choices.contrast);
        try testing.expect(try driven.tabReaches(contrast, 2));
        try driven.press(&.{.right});
        const turned_up = app.appearance.choices.contrast.?;
        try testing.expect(turned_up > 0 and turned_up < 0.1);
        try testing.expectEqual(turned_up, app.appearance.preferences.?.contrast);
        try testing.expect(try driven.tabReaches(contrast.child("system"), 150));
        try driven.press(&.{.space});
        try testing.expectEqual(@as(?f32, null), app.appearance.choices.contrast);
        try testing.expectEqual(@as(?f32, turned_up), app.appearance.choices.kept.contrast);

        try testing.expect(try driven.tabReaches(tour.settings_appearance_id.child("color_adjustment"), 150));
        inline for (.{ .red_green_protan, .red_green_deutan, .blue_yellow, .monochrome }, .{ "Red–green (protan)", "Red–green (deutan)", "Blue–yellow (tritan)", "Monochrome" }) |expected, label| {
            try driven.press(&.{.down});
            try testing.expectEqual(@as(zui_design.ColorAdjustment, expected), app.appearance.choices.color_adjustment);
            try driven.frames(2);
            const shown = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
            try testing.expect(textOf(shown, label));
        }
        inline for (0..4) |_| try driven.press(&.{.up});
        try testing.expectEqual(zui_design.ColorAdjustment.off, app.appearance.choices.color_adjustment);
    }
}

test "every preference the system reports offers the system's first, saying what the system says" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    driven.driver.viewport = window_as_tall_as_appearance;
    _ = try driven.systemReports(&.{ .{ .theme = .dark }, .{ .contrast = .high }, .{ .text_scale = 1.25 }, .{ .reduced_motion = true }, .{ .reduced_transparency = true }, .{ .accent = .rgb(0x3584e4) } });
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    _ = try driven.frames(2);
    const appearance = try driven.driver.frame(app, @TypeOf(app.*).declare, &.{});
    try testing.expect(textOf(appearance, "System (#3584e4)"));
    try testing.expectEqualStrings("System (Dark)", semanticLabel(appearance, settingControl(.theme).indexedChild("segment", 0)).?);
    inline for (.{ "System (100%)", "System (0%)", "System (All)", "System (125%)", "System (Standard)" }) |expected| {
        if (!textOf(appearance, expected)) {
            std.debug.print("no \"{s}\" in Appearance\n", .{expected});
            return error.NoSystemOption;
        }
    }
    try testing.expect(!textOf(appearance, "System"));
}

fn settingControl(comptime which: zui_design.Setting) zui.Id {
    return tour.settings_appearance_id.child(@tagName(which));
}

fn followsSystem(comptime which: zui_design.Setting) bool {
    return zui_design.descriptionOf(which).follows_system != null;
}

/// Null while the control shows "System" or "Custom".
fn shownPosition(comptime which: zui_design.Setting, appearance: anytype) ?usize {
    const shown = appearance.shown(which) orelse return null;
    const Value = zui_design.ValueOf(which);
    if (which == .design) return shown;
    return std.mem.indexOfScalar(Value, std.enums.values(Value), shown).?;
}

fn valueCount(comptime which: zui_design.Setting, appearance: anytype) usize {
    if (which == .design) return appearance.designs.len;
    return std.enums.values(zui_design.ValueOf(which)).len;
}

/// Where the keyboard starts to change `which`: the selected segment of a
/// choice among few, the dropdown, the "System" checkbox of a slider or a
/// switch that follows the system, the slider, and the first swatch of a
/// color that is not the one shown.
fn keyboardStartOf(comptime which: zui_design.Setting, appearance: anytype) zui.Id {
    const id = settingControl(which);
    return switch (comptime zui_design.descriptionOf(which).kind) {
        .few => id.indexedChild("segment", if (shownPosition(which, appearance)) |position|
            position + @intFromBool(followsSystem(which))
        else if (followsSystem(which)) 0 else valueCount(which, appearance)),
        .many => id,
        .steps, .range, .on_off => if (comptime followsSystem(which)) id.child("system") else id,
        .color => color: {
            for (appearance.swatches(which), 0..) |swatch, index| {
                if (!std.meta.eql(appearance.shown(which), @as(?zui.Color, swatch))) break :color id.indexedChild("swatch", index);
            }
            unreachable;
        },
    };
}

/// Toward the other end from the last value or "Custom", and the next value
/// from any other.
fn keysFor(comptime which: zui_design.Setting, appearance: anytype) []const zui.Key {
    return switch (comptime zui_design.descriptionOf(which).kind) {
        .few, .steps => if (atLastValue(which, appearance)) &.{.left} else &.{.right},
        .many => if (atLastValue(which, appearance)) &.{.up} else &.{.down},
        .range, .on_off => if (comptime followsSystem(which)) &.{.space} else &.{.right},
        .color => &.{.space},
    };
}

fn atLastValue(comptime which: zui_design.Setting, appearance: anytype) bool {
    const position = shownPosition(which, appearance) orelse return !followsSystem(which);
    return position + 1 == valueCount(which, appearance);
}

const Chosen = struct { choices: zui_design.Choices, design: usize };

test "every setting zui_design describes is reached and changed by keyboard in Settings, in pixels and in cells" {
    inline for (.{ FakeRenderer(true, .pixel_grid), FakeRenderer(true, cells) }) |Renderer| {
        const kit = KitFor(Renderer);
        var driven: Driven(kit) = .{};
        try driven.init();
        defer driven.deinit();
        const app = driven.tour;
        try driven.chord(.comma);
        inline for (kit.zui_appearance.all) |which| {
            app.screens.settings.section = .appearance;
            try driven.frames(2);
            const before: Chosen = .{ .choices = app.appearance.choices, .design = app.appearance.chosen_design };
            if (!try driven.tabReaches(keyboardStartOf(which, &app.appearance), 150)) {
                std.debug.print("{t}: Tab does not reach its control\n", .{which});
                return error.NotReached;
            }
            try driven.press(keysFor(which, &app.appearance));
            const after: Chosen = .{ .choices = app.appearance.choices, .design = app.appearance.chosen_design };
            if (std.meta.eql(before, after)) {
                std.debug.print("{t}, {s}: not changed by keyboard\n", .{ which, @typeName(Renderer) });
                return error.NotChangedByKeyboard;
            }
        }
    }
}

fn semanticNode(frame: anytype, element_id: zui.Id) ?zui.SemanticNode {
    for (frame.semantics()) |node| {
        if (node.id == element_id.hash) return node;
    }
    return null;
}

test "choosing Professional shows its factors in their rows; a corner radius then makes the design Custom and keeps the density, and a spacing makes the density Custom" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var driven: Driven(kit) = .{};
    try driven.init();
    defer driven.deinit();
    const app = driven.tour;
    const Tour = @TypeOf(app.*);
    try driven.chord(.comma);
    app.screens.settings.section = .appearance;
    try driven.frames(2);

    const professional = tour.designs.indexOf("professional").?;
    const design = settingControl(.design);
    try testing.expect(try driven.tabReaches(design, 120));
    for (0..professional) |_| try driven.press(&.{.down});
    try testing.expectEqual(professional, app.appearance.chosen_design);
    try testing.expectEqual(@as(?zui.design.Factors, null), app.appearance.choices.factors);
    var frame = try driven.driver.frame(app, Tour.declare, &.{});
    try testing.expectEqualStrings("Professional", semanticNode(frame, design).?.value.text);
    const presets = tour.designs.all[professional].design.factors;
    inline for (kit.zui_appearance.all) |which| {
        const name = @tagName(which);
        if (comptime !@hasField(zui.design.Factors, name)) continue;
        const Value = zui_design.ValueOf(which);
        if (@typeInfo(Value) != .@"enum") continue;
        const position = std.mem.indexOfScalar(Value, std.enums.values(Value), @field(presets, name)).?;
        switch (comptime zui_design.descriptionOf(which).kind) {
            .steps => try testing.expectEqual(@as(f64, @floatFromInt(position)), semanticNode(frame, settingControl(which)).?.value.range.value),
            .few => try testing.expect(semanticNode(frame, settingControl(which).indexedChild("segment", position)).?.state.checked == .checked),
            else => {},
        }
    }
    const density = app.appearance.shown(.density).?;

    const radii = std.enums.values(zui.design.CornerSize);
    const custom_radius = custom: for (radii, 0..) |radius, index| {
        var moved = presets;
        moved.corner_radius = radius;
        if (zui_design.designIndexOf(moved, tour.designs.all_designs, professional) == null) break :custom index;
    } else return error.EveryRadiusNamesADesign;
    const preset_radius = std.mem.indexOfScalar(zui.design.CornerSize, radii, presets.corner_radius).?;
    try testing.expect(try driven.tabReaches(settingControl(.corner_radius), 120));
    for (0..@max(custom_radius, preset_radius) - @min(custom_radius, preset_radius)) |_| try driven.press(&.{if (custom_radius > preset_radius) zui.Key.right else zui.Key.left});
    frame = try driven.driver.frame(app, Tour.declare, &.{});
    try testing.expectEqual(@as(?usize, null), app.appearance.shown(.design));
    try testing.expectEqualStrings("Custom", semanticNode(frame, design).?.value.text);
    try testing.expectEqual(@as(?zui.design.Density, density), app.appearance.shown(.density));

    try testing.expect(try driven.tabReaches(settingControl(.spacing), 120));
    try driven.press(keysFor(.spacing, &app.appearance));
    frame = try driven.driver.frame(app, Tour.declare, &.{});
    try testing.expectEqual(@as(?zui.design.Density, null), app.appearance.shown(.density));
    const custom_density = settingControl(.density).indexedChild("segment", std.enums.values(zui.design.Density).len);
    try testing.expectEqualStrings("Custom", semanticNode(frame, custom_density).?.label);
    try testing.expect(semanticNode(frame, custom_density).?.state.checked == .checked);
}

test "Settings has one page of appearance: every setting and the tour's own in its group's box, and no accessibility or performance section" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    const Section = @FieldType(@FieldType(@FieldType(tour.Tour(kit), "screens"), "settings"), "section");
    try testing.expect(!@hasField(Section, "accessibility") and !@hasField(Section, "performance"));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.openSettings(.appearance);
    const shown = harness.settledFrame(.settings, window_as_tall_as_appearance);
    defer harness.ui.release(shown);
    const Group = zui_design.SettingGroup;
    const own = [_]struct { zui.Id, Group }{
        .{ .of("settings.direction"), .text_and_layout },
        .{ .of("settings.zoom_in"), .text_and_layout },
        .{ .of("settings.map_rendering"), .motion_and_performance },
        .{ .of("settings.readout"), .motion_and_performance },
        .{ .of("settings.live"), .motion_and_performance },
        .{ .of("settings.heartbeat"), .motion_and_performance },
        .{ .of("settings.open_performance"), .motion_and_performance },
    };
    inline for (comptime std.enums.values(Group)) |group| {
        const box = shown.rectOf(tour.settings_appearance_id.child(@tagName(group))).?;
        inline for (kit.zui_appearance.all) |which| {
            try testing.expectEqual(zui_design.descriptionOf(which).group == group, holds(box, shown.rectOf(settingControl(which)).?));
        }
        for (own) |row| try testing.expectEqual(row[1] == group, holds(box, shown.rectOf(row[0]).?));
    }
}

test "the tour's own rows in an open group start their controls where the settings' rows do, at every scale and mirrored" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        for (std.enums.values(zui.ReadingDirection)) |direction| {
            var harness: Harness(kit) = .{ .scale = scale };
            try harness.init();
            defer harness.deinit();
            harness.tour.environment_changes.push(.{ .direction = direction });
            harness.tour.settings.layout_direction = direction;
            harness.tour.openSettings(.appearance);
            const shown = harness.settledFrame(.settings, window_as_tall_as_appearance);
            defer harness.ui.release(shown);
            const setting = shown.rectOf(settingControl(.face)).?;
            for ([_]zui.Id{ .of("settings.direction"), .of("settings.map_rendering"), .of("settings.readout") }) |own_id| {
                const own = shown.rectOf(own_id).?;
                switch (direction) {
                    .left_to_right => try testing.expectApproxEqAbs(setting.x, own.x, 0.01),
                    .right_to_left => try testing.expectApproxEqAbs(setting.x + setting.width, own.x + own.width, 0.01),
                }
            }
        }
    }
}

fn holds(box: zui.Rect, part: zui.Rect) bool {
    return part.y >= box.y and part.y + part.height <= box.y + box.height;
}

test "each button of the Settings page's index brings its group to the top, however far the page was scrolled, until the page ends" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.openSettings(.appearance);
    harness.ui.release(harness.settledFrame(.settings, default_window));
    const Group = zui_design.SettingGroup;
    inline for (.{ Group.text_and_layout, Group.presets, Group.size_spacing_and_shape, Group.color_and_theme, Group.motion_and_performance }) |group| {
        try harness.click(tour.settings_appearance_id.child("index").child(@tagName(group)));
        const shown = harness.settledFrame(.settings, default_window);
        defer harness.ui.release(shown);
        const view = shown.rectOf(.of("settings.scroll")).?;
        const content = shown.rectOf(zui.Id.of("settings.scroll").child("content")).?;
        const box = shown.rectOf(tour.settings_appearance_id.child(@tagName(group))).?;
        const at_the_end = content.y + content.height <= view.y + view.height + 1;
        try testing.expect(@abs(box.y - view.y) <= 1 or (at_the_end and box.y >= view.y and box.y < view.y + view.height));
    }
}

test "the Settings page audits clean in every design, in light and dark, with each section open" {
    try zui_testing.expectEach(testing.io, KitFor(FakeRenderer(true, .pixel_grid)).designs.all.len, {}, expectSettingsCleanIn);
}

fn expectSettingsCleanIn(_: void, design_index: usize) !void {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    const Section = @FieldType(@FieldType(@FieldType(tour.Tour(kit), "screens"), "settings"), "section");
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const room = try testing.allocator.alloc(zui_design.Finding, 1024);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    harness.tour.appearance.chooseDesign(design_index);
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        for (std.enums.values(Section)) |section| {
            harness.tour.screens.settings.section = section;
            const audited = harness.frameToAudit(.settings, theme);
            defer harness.ui.release(audited);
            try testing.expect(audited.diagnostics.ok());
            const tokens = &harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            try testing.expectEqual(0, findings.dropped);
            for (findings.slice()) |finding| {
                std.debug.print("{s}, {t}: ", .{ kit.designs.all[design_index].name, section });
                printFinding(theme, .settings, finding);
            }
            finding_count += findings.slice().len;
        }
    }
    try testing.expectEqual(0, finding_count);
}

test "Ctrl+K and the search box open the command palette, and choosing a page shows it" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.dashboard, default_window));
    harness.pressChord(.k, .{ .control = true });
    try testing.expect(harness.tour.palette_open);
    const opened = harness.frame(default_window);
    try testing.expect(opened.rectOf(tour.palette_id.child("panel")) != null);
    try testing.expect(textOf(opened, tour.messages.titleOf(&harness.tour.messages, kit.offered_screens[0])));
    harness.ui.release(opened);
    harness.pressKey(.down);
    harness.pressKey(.down);
    harness.pressKey(.enter);
    try testing.expect(!harness.tour.palette_open);
    try testing.expectEqual(kit.offered_screens[2], harness.tour.current);

    try harness.click(tour.search_id);
    try testing.expect(harness.tour.palette_open);
    const pages_listed = kit.offered_screens.len - 1;
    for (0..pages_listed + 2) |_| harness.pressKey(.down);
    harness.pressKey(.enter);
    try testing.expect(harness.tour.shortcuts_open);
}

test "the avatar's menu shows Settings at Profile, switches the role, lists the shortcuts, shows About zui and explains signing out" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.dashboard, default_window));
    const Item = enum { profile, switch_role, settings, shortcuts, about, sign_out };
    for (std.enums.values(Item)) |item| {
        try harness.click(tour.account_id);
        try testing.expect(harness.tour.account_menu_open);
        for (0..@intFromEnum(item)) |_| harness.pressKey(.down);
        harness.pressKey(.enter);
        try testing.expect(!harness.tour.account_menu_open);
        switch (item) {
            .profile => {
                try testing.expectEqual(tour.Screen.settings, harness.tour.current);
                try testing.expectEqual(@as(usize, 0), @intFromEnum(harness.tour.screens.settings.section));
            },
            .switch_role => try testing.expectEqual(tour.Role.captain, harness.tour.settings.profile.role),
            .settings => try testing.expectEqual(tour.Screen.settings, harness.tour.current),
            .shortcuts => {
                try testing.expect(harness.tour.shortcuts_open);
                const listed = harness.frame(default_window);
                defer harness.ui.release(listed);
                try testing.expect(listed.rectOf(tour.shortcuts_dialog_id.child("panel")) != null);
                try testing.expect(textOf(listed, "Ctrl+K") and textOf(listed, "Ctrl+PgUp / Ctrl+PgDn"));
                harness.pressKey(.escape);
                try testing.expect(!harness.tour.shortcuts_open);
            },
            .about => {
                try testing.expect(harness.tour.about_open);
                const shown = harness.frame(default_window);
                defer harness.ui.release(shown);
                try testing.expect(shown.rectOf(tour.about_dialog_id.child("panel")) != null);
                try testing.expect(textOf(shown, "About zui"));
                harness.pressKey(.escape);
                try testing.expect(!harness.tour.about_open);
            },
            .sign_out => {
                try testing.expect(harness.tour.sign_out_open);
                harness.pressKey(.enter);
                try testing.expect(!harness.tour.sign_out_open);
            },
        }
    }
}

test "View options shows a screen's own toggles only on that screen, and they work" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const toggles = [_]struct { tour.Screen, zui.Id }{
        .{ .telemetry, .of("menu.telemetry.follow") },
        .{ .handbook, .of("menu.handbook.compact") },
        .{ .clickable_chaos, .of("menu.clickable_chaos.layout_boxes") },
    };
    for (kit.offered_screens) |screen| {
        harness.ui.release(harness.settledFrame(screen, default_window));
        const has_toggles = for (toggles) |toggle| {
            if (toggle[0] == screen) break true;
        } else false;
        const placed = harness.frame(default_window);
        const has_button = placed.rectOf(tour.view_options_id) != null;
        harness.ui.release(placed);
        try testing.expectEqual(has_toggles, has_button);
        if (!has_button) continue;
        try harness.click(tour.view_options_id);
        try testing.expect(harness.tour.view_options_open);
        const opened = harness.frame(default_window);
        defer harness.ui.release(opened);
        for (toggles) |toggle| try testing.expectEqual(toggle[0] == screen, opened.rectOf(toggle[1]) != null);
    }
    harness.ui.release(harness.settledFrame(.telemetry, default_window));
    try testing.expect(harness.tour.screens.telemetry.following);
    try harness.click(tour.view_options_id);
    try harness.click(.of("menu.telemetry.follow"));
    try testing.expect(!harness.tour.screens.telemetry.following);
}

test "the title bar's clock, tide and wind follow Units and time, and the readout choice hides the readout or docks the strip" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const first = harness.settledFrame(.handbook, default_window);
    try testing.expect(textOf(first, "05:40"));
    try testing.expect(textOf(first, "kn") and textOf(first, "m"));
    try testing.expect(first.rectOf(tour.strip_id) == null);
    harness.ui.release(first);

    harness.tour.settings.units = .{ .speed = .kilometres_per_hour, .depth = .feet, .clock = .utc, .hours = .twelve };
    harness.tour.settings.performance_readout = .status_bar_and_strip;
    harness.frame_number += 30;
    const changed = harness.settledFrame(.handbook, default_window);
    try testing.expect(textOf(changed, "4:40 AM") and textOf(changed, "UTC"));
    try testing.expect(textOf(changed, "km/h") and textOf(changed, "ft"));
    try testing.expect(changed.rectOf(tour.strip_id).?.y + changed.rectOf(tour.strip_id).?.height <= changed.rectOf(tour.status_bar_id).?.y + 0.01);
    try testing.expect(changed.diagnostics.ok());
    harness.ui.release(changed);

    harness.tour.settings.performance_readout = .hidden;
    const hidden = harness.settledFrame(.handbook, default_window);
    defer harness.ui.release(hidden);
    try testing.expect(hidden.rectOf(tour.performance_readout_id) == null);
    try testing.expect(hidden.rectOf(tour.strip_id) == null);
}

test "with the heartbeat on, the port clock's minute turns in a heartbeat's frame instead of one of its own" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const half_a_second_of_frames = 30;
    harness.frame_number = half_a_second_of_frames;
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    const startup_frames = 3 * 60;
    for (0..10 * startup_frames) |_| {
        if (harness.frame_number >= startup_frames) break;
        try harness.followNextFrame();
    } else return error.TheTourNeverWentIdle;

    var shown_minute = harness.tour.port_snapshot.now / std.time.s_per_min;
    var minutes_turned: u32 = 0;
    const wakes = 12;
    for (0..wakes) |_| {
        const most_catch_up_frames = 8;
        for (0..most_catch_up_frames) |_| {
            if (harness.ui.nextFrame(&harness.tour.sources) != .immediately) break;
            try harness.followNextFrame();
        } else return error.TheTourNeverWentIdle;
        const next = harness.ui.nextFrame(&harness.tour.sources);
        try testing.expect(next == .at);
        const minute_turn = harness.tour.port_feed.nextChangeAt(next.at).?;
        if (next.at.nanoseconds == minute_turn.nanoseconds) {
            const since_start = next.at.nanoseconds - harness.tour.started_at.nanoseconds;
            try testing.expectEqual(0, since_start % std.time.ns_per_s);
        }
        try harness.followNextFrame();
        const minute = harness.tour.port_snapshot.now / std.time.s_per_min;
        if (minute != shown_minute) minutes_turned += 1;
        shown_minute = minute;
    }
    try testing.expect(minutes_turned >= wakes / 3);
}

test "the shell shows the model stepped on the frames, the same every run and as the model stepped alone" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var checksums: [2]u64 = undefined;
    for (&checksums) |*checksum| {
        var harness: Harness(kit) = .{};
        try harness.init();
        defer harness.deinit();
        harness.ui.release(harness.settledFrame(.handbook, default_window));
        for (0..7) |_| {
            harness.frame_number += 600;
            harness.ui.release(harness.frame(default_window));
        }
        const first_stepped_at = 1 * std.time.ns_per_s / 60;
        const last_stepped_at = harness.frame_number * std.time.ns_per_s / 60;
        const ticks = (last_stepped_at - first_stepped_at) * 30 / (tour.port.tick_seconds * std.time.ns_per_s);
        harness.tour.port_feed.setSpeed(.paused);
        harness.frame_number += 30;
        harness.ui.release(harness.frame(default_window));
        harness.frame_number += 30;
        const shown = harness.frame(default_window);
        defer harness.ui.release(shown);
        const snapshot = harness.tour.port_snapshot;
        try testing.expectEqual(tour.port.scenarios.spring_tides.starts_at + @as(u32, @intCast(ticks)) * tour.port.tick_seconds, snapshot.now);
        var clock_bytes: [8]u8 = undefined;
        try testing.expect(textOf(shown, try std.fmt.bufPrint(&clock_bytes, "{d:0>2}:{d:0>2}", .{ snapshot.timeOfDay() / 3600, snapshot.timeOfDay() / 60 % 60 })));

        const direct = try testing.allocator.create(tour.port_feed.Model);
        defer testing.allocator.destroy(direct);
        direct.init(&tour.port.scenarios.spring_tides);
        direct.advance(harness.tour.port_feed.model.tick * tour.port.tick_seconds);
        try testing.expectEqual(direct.checksum(), harness.tour.port_feed.model.checksum());
        try testing.expectEqual(direct.vesselCount(), snapshot.vessel_count);
        try testing.expectEqual(direct.tideMillimetres(), snapshot.tide_millimetres);
        checksum.* = harness.tour.port_feed.model.checksum();
    }
    try testing.expectEqual(checksums[0], checksums[1]);
}

test "a command sent through the shell's port reaches the model, and a refused one comes back as an event with its reason" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    const view = harness.tour.port_feed.viewOf(harness.tour.port_snapshot, 0);
    const aster_meridian = for (view.snapshot.vesselList()) |vessel| {
        if (vessel.master_files_request) break vessel;
    } else return error.NoVesselFilesItsOwnRequest;
    try testing.expectEqual(tour.port.Phase.announced, aster_meridian.phase);
    const working = for (view.snapshot.vesselList()) |vessel| {
        if (vessel.phase == .working) break vessel;
    } else return error.NoVesselWorking;

    try testing.expect(view.submit(.{ .request_berth = .{ .vessel = aster_meridian.serial, .eta = aster_meridian.estimated_eta, .tugs = 2 } }));
    try testing.expect(view.submit(.{ .accept = .{ .vessel = working.serial } }));
    var filed = false;
    var refusal: ?tour.port.Refusal = null;
    for (0..3) |_| {
        harness.frame_number += 30;
        harness.ui.release(harness.frame(default_window));
        for (harness.tour.port_feed.frame_events[0..harness.tour.port_feed.frame_event_count]) |event| {
            if (event.kind == .request_filed and event.vessel == aster_meridian.serial) filed = true;
            if (event.kind == .command_refused and event.vessel == working.serial) refusal = @enumFromInt(event.value);
        }
    }
    try testing.expect(filed);
    try testing.expectEqual(tour.port.Refusal.wrong_phase, refusal.?);
    try testing.expect(harness.tour.port_snapshot.vesselBySerial(aster_meridian.serial).?.phase != .announced);
}

test "a full command ring refuses and counts, and the snapshot reports it" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    const view = harness.tour.port_feed.viewOf(harness.tour.port_snapshot, 0);
    for (0..tour.port_feed.command_ring_capacity) |_| try testing.expect(view.submit(.{ .pause_crane_shift = .{ .paused = false } }));
    try testing.expect(!view.submit(.{ .pause_crane_shift = .{ .paused = true } }));
    harness.frame_number += 600;
    harness.ui.release(harness.frame(default_window));
    const reported = harness.frame(default_window);
    defer harness.ui.release(reported);
    try testing.expectEqual(@as(u32, 1), harness.tour.port_snapshot.feed.commands_refused);
    try testing.expect(reported.diagnostics.ok());
}

test "the port switcher and the banner's Scenario dropdown start the model again on their scenario, from its start" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    harness.frame_number += 1200;
    harness.ui.release(harness.frame(default_window));
    harness.ui.release(harness.frame(default_window));
    const first_run = harness.tour.port_snapshot.run;
    try testing.expect(harness.tour.port_snapshot.now > tour.port.scenarios.spring_tides.starts_at);

    try harness.click(tour.port_switcher_id);
    try harness.click(tour.port_switcher_id.indexedChild("option", 1));
    harness.frame_number += 20;
    const brennock = harness.frame(default_window);
    try testing.expectEqualStrings("Quiet Sunday", harness.tour.port_snapshot.scenario().name);
    try testing.expect(harness.tour.port_snapshot.run != first_run);
    try testing.expect(harness.tour.port_snapshot.now - tour.port.scenarios.quiet_sunday.starts_at < 60);
    try testing.expect(textOf(brennock, "07:00"));
    try testing.expect(textStartingWith(brennock, "TRAINING ENVIRONMENT · simulated at 30× · scenario \"Quiet Sunday\"") != null);
    harness.ui.release(brennock);

    try harness.click(tour.scenario_dropdown_id);
    try harness.click(tour.scenario_dropdown_id.indexedChild("option", 1));
    harness.frame_number += 20;
    const gale = harness.frame(default_window);
    defer harness.ui.release(gale);
    try testing.expectEqualStrings("Night gale", harness.tour.port_snapshot.scenario().name);
    try testing.expect(textOf(gale, "02:40"));
    for (harness.tour.port_feed.frame_events[0..harness.tour.port_feed.frame_event_count]) |event| try testing.expect(event.at >= tour.port.scenarios.night_gale.starts_at);
    try testing.expect(gale.diagnostics.ok());
}

test "the status bar says the port is connected, how many vessels it tracks and the grid's load, and that the telemetry no page reads is paused" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    harness.frame_number += 600;
    harness.ui.release(harness.frame(default_window));
    const shown = harness.frame(default_window);
    defer harness.ui.release(shown);
    const snapshot = harness.tour.port_snapshot;
    var count_bytes: [8]u8 = undefined;
    var grid_bytes: [8]u8 = undefined;
    try testing.expect(textOf(shown, "Connected") and textOf(shown, "vessels tracked"));
    try testing.expect(textOf(shown, try std.fmt.bufPrint(&count_bytes, "{d}", .{snapshot.vessel_count})));
    try testing.expect(textOf(shown, try std.fmt.bufPrint(&grid_bytes, "{d}", .{snapshot.gridPercent()})));
    try testing.expect(textOf(shown, "· Telemetry paused: off screen"));
    try testing.expect(!harness.tour.port_feed.telemetryDemanded());
}

test "the training banner is dismissed for the session" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.dashboard, default_window));
    try harness.click(tour.banner_id.child("close"));
    try testing.expect(harness.tour.banner_dismissed);
    const after = harness.settledFrame(.handbook, default_window);
    defer harness.ui.release(after);
    try testing.expect(after.rectOf(tour.banner_id) == null);
}

test "the Settings page's choices resolve the tour's tokens again, over the environment's, and Settings › Appearance audits clean" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.screens.settings.section = .appearance;
    harness.ui.release(harness.frameToAudit(.settings, .light));
    const before = harness.tour.appearance.tokens;
    const before_preferences = harness.tour.appearance.preferences.?;
    try testing.expectEqual(null, before_preferences.factors);

    harness.tour.appearance.choices = .{ .color_adjustment = .red_green_protan, .contrast = 1, .text_scale = 1.5 };
    harness.tour.appearance.write(.density, .compact);
    const audited = harness.frameToAudit(.settings, .light);
    defer harness.ui.release(audited);
    const after = harness.tour.appearance.preferences.?;
    try testing.expectEqual(zui.design.Density.compact, zui_design.densityOf(after.factors.?).?);
    try testing.expectEqual(zui_design.ColorAdjustment.red_green_protan, after.color_adjustment);
    try testing.expectEqual(@as(f32, 1), after.contrast);
    try testing.expectEqual(@as(f32, 1.5), after.text_scale);
    try testing.expectEqual(zui.Environment.Contrast.normal, harness.ui.environment().contrast);
    const tokens = &harness.tour.appearance.tokens;
    try testing.expect(tokens.space(.m) < before.space(.m));
    try testing.expect(!tokens.colors.get(.idle).get(.danger).eql(before.colors.get(.idle).get(.danger)));
    try testing.expect(!tokens.colors.get(.idle).get(.outline_muted).eql(before.colors.get(.idle).get(.outline_muted)));

    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
    for (findings.slice()) |finding| printFinding(.light, .settings, finding);
    try testing.expectEqual(0, findings.slice().len + findings.dropped);
}

test "the rail lists Operations, Cargo, Systems and More in order, each with its screens, and Ctrl+digits, Ctrl+PgUp/PgDn, a click and Down follow it" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    const rail = tour.RailRows(kit);
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const captain_pages = 2;
    var headings: [4][]const u8 = undefined;
    var heading_count: usize = 0;
    var listed: usize = 0;
    const items = rail.itemsIn(&harness.tour.messages);
    for (items, rail.screens) |item, screen| {
        if (item.heading) {
            headings[heading_count] = item.label;
            heading_count += 1;
            continue;
        }
        try testing.expectEqual(kit.offered_screens[listed], screen);
        try testing.expectEqualStrings(tour.messages.sectionNameOf(&harness.tour.messages, kit.info(screen).section), headings[heading_count - 1]);
        try testing.expectEqualStrings(tour.messages.titleOf(&harness.tour.messages, screen), item.label);
        listed += 1;
    }
    const easter_eggs = 1;
    try testing.expectEqual(kit.offered_screens.len - captain_pages - easter_eggs, listed);
    try testing.expectEqualDeep([4][]const u8{ "Operations", "Cargo", "Systems", "More" }, headings);
    try testing.expectEqualStrings("Ctrl+1", items[rail.rowOf(kit.offered_screens[0])].shortcut);
    try testing.expectEqualStrings("Ctrl+9", items[rail.rowOf(kit.offered_screens[8])].shortcut);
    try testing.expectEqualStrings("Ctrl+,", items[rail.rowOf(.settings)].shortcut);
    try testing.expectEqualStrings("F1", items[rail.rowOf(.handbook)].shortcut);
    try testing.expectEqual(@as(?usize, null), rail.findRow(.clickable_chaos));

    harness.ui.release(harness.frame(default_window));
    try testing.expectEqual(tour.Screen.dashboard, harness.tour.current);
    const control: zui.Modifiers = .{ .control = true };
    harness.pressChord(.digit_7, control);
    try testing.expectEqual(kit.offered_screens[6], harness.tour.current);
    harness.pressChord(.page_down, control);
    try testing.expectEqual(kit.offered_screens[7], harness.tour.current);
    harness.pressChord(.digit_1, control);
    harness.pressChord(.page_up, control);
    try testing.expectEqual(tour.Screen.voyage_plan, harness.tour.current);
    harness.pressChord(.comma, control);
    try testing.expectEqual(tour.Screen.settings, harness.tour.current);
    try harness.click(tour.rail_screens_id.indexedChild("item", rail.rowOf(kit.offered_screens[1])));
    try testing.expectEqual(kit.offered_screens[1], harness.tour.current);
    harness.pressKey(.down);
    try testing.expectEqual(kit.offered_screens[2], harness.tour.current);
    harness.pressKey(.down);
    try testing.expectEqual(kit.offered_screens[3], harness.tour.current);
    harness.pressKey(.down);
    try testing.expectEqual(kit.offered_screens[4], harness.tour.current);
}

test "the rail's rows are the xs tier apart at every density, and every one a target of at least 24" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    const rail = tour.RailRows(kit);
    const expected_gaps = std.EnumArray(zui.design.Density, f32).init(.{ .compact = 2, .comfortable = 4, .roomy = 6 });
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    for (std.enums.values(zui.design.Density)) |density| {
        harness.tour.appearance.write(.density, density);
        const settled = harness.settledFrame(.handbook, default_window);
        defer harness.ui.release(settled);
        try testing.expectEqual(expected_gaps.get(density), harness.tour.appearance.tokens.space(.xs));
        const settings = settled.rectOf(tour.rail_screens_id.indexedChild("item", rail.rowOf(.settings))).?;
        const handbook = settled.rectOf(tour.rail_screens_id.indexedChild("item", rail.rowOf(.handbook))).?;
        try testing.expectApproxEqAbs(expected_gaps.get(density), handbook.y - (settings.y + settings.height), 0.01);
        for (rail.headings, 0..) |heading, row| {
            if (heading) continue;
            const placed = settled.rectOf(tour.rail_screens_id.indexedChild("item", row)).?;
            try testing.expect(placed.height >= 24);
        }
    }
}

pub fn textOf(frame: anytype, content: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return true;
    }
    return false;
}

fn textStartingWith(frame: anytype, prefix: []const u8) ?[]const u8 {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return command.payload.text.content;
    }
    return null;
}

fn textEndingWith(frame: anytype, suffix: []const u8) ?[]const u8 {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, suffix)) return command.payload.text.content;
    }
    return null;
}

fn semanticLabel(frame: anytype, element_id: zui.Id) ?[]const u8 {
    for (frame.semantics()) |node| {
        if (node.id == element_id.hash) return node.label;
    }
    return null;
}

test "each section of the handbook shows its own procedures, counted truly, and the trail follows the selection" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));
    const sections: zui.Id = .of("handbook.sections");
    const views: zui.Id = .of("handbook.views");
    const path: zui.Id = .of("handbook.path");
    const section_count = 6;

    var first_guides: [section_count][]const u8 = undefined;
    for (0..section_count) |section| {
        try harness.click(sections.indexedChild("tab", section));
        const shown = harness.frame(default_window);
        defer harness.ui.release(shown);
        var guides: usize = 0;
        while (shown.rectOf(.indexed("handbook.guide", guides)) != null) guides += 1;
        try testing.expect(guides >= 3);
        first_guides[section] = semanticLabel(shown, .indexed("handbook.guide", 0)).?;

        const title = semanticLabel(shown, sections.indexedChild("tab", section)).?;
        var expected_count: [64]u8 = undefined;
        try testing.expectEqualStrings(try std.fmt.bufPrint(&expected_count, "{d} procedures in {s}", .{ guides, title }), textStartingWith(shown, try std.fmt.bufPrint(&expected_count, "{d} procedure", .{guides})).?);
        try testing.expectEqualStrings(title, semanticLabel(shown, path.indexedChild("crumb", 2)).?);
    }
    for (first_guides[0 .. section_count - 1], 1..) |guide, next| {
        for (first_guides[next..]) |other| try testing.expect(!std.mem.eql(u8, guide, other));
    }

    try harness.click(views.indexedChild("tab", 1));
    const examples = harness.frame(default_window);
    defer harness.ui.release(examples);
    try testing.expect(examples.rectOf(.of("handbook.example")) != null);
    try testing.expect(examples.rectOf(.indexed("handbook.guide", 0)) == null);
    var examples_shown: usize = 0;
    for (examples.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, "Example")) examples_shown += 1;
    }
    try testing.expectEqual(@as(usize, 2), examples_shown);
}

test "a renderer is offered the screens and the frost it draws everything of" {
    const every = KitFor(FakeRenderer(true, .pixel_grid));
    const plain = KitFor(FakeRenderer(false, cells));
    try testing.expectEqualSlices(tour.Screen, std.enums.values(tour.Screen), every.offered_screens);
    try testing.expect(every.draws_frost);
    try testing.expect(std.mem.indexOfScalar(tour.Screen, plain.offered_screens, .clickable_chaos) == null);
    try testing.expectEqual(std.enums.values(tour.Screen).len - 1, plain.offered_screens.len);
    try testing.expect(!plain.draws_frost);

    var harness: Harness(plain) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.show(.clickable_chaos);
    try testing.expectEqual(plain.offered_screens[0], harness.tour.current);
}

test "the Dashboard's continuous corners are drawn by a renderer that draws them, and drawn round and reported by one that does not" {
    inline for (.{ FakeRenderer(true, .pixel_grid), FakeRenderer(false, .pixel_grid) }) |Renderer| {
        const kit = KitFor(Renderer);
        var harness: Harness(kit) = .{};
        try harness.init();
        defer harness.deinit();
        const settled = harness.settledFrame(.dashboard, default_window);
        defer harness.ui.release(settled);
        const lowered = settled.diagnostics.lowered_corner_shapes;
        if (kit.draws_every_corner_shape) {
            try testing.expectEqual(0, lowered.count());
        } else {
            try testing.expectEqual(zui.CornerShapeSet.initOne(kit.panel_corner_shape), lowered);
        }
        try testing.expect(settled.diagnostics.ok());
    }
}

test "a material without patterns is not shown as one" {
    const NumberedMaterials = struct {
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands: zui.CommandSet = .initOne(.material);
        pub const MaterialHandle = u32;

        pub fn zuiSubmit(_: *@This(), _: zui.Surface, _: anytype) !void {}
    };
    try testing.expect(!KitFor(NumberedMaterials).draws_material_patterns);
}

test "a material handle that declares the patterns it makes itself from is shown as one" {
    const PatternedMaterials = struct {
        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands: zui.CommandSet = .initOne(.material);
        pub const MaterialHandle = NamedMaterial;

        const NamedMaterial = struct {
            pattern_index: u8,

            pub const PatternMaterial = struct {
                pattern: Pattern = .flat,
                first: zui.Color,
                second: zui.Color = .transparent,
                phase: f32 = 0,
                scale: f32 = 48,

                pub const Pattern = enum { flat, waves };

                pub fn material(self: @This()) NamedMaterial {
                    return .{ .pattern_index = @intFromEnum(self.pattern) };
                }
            };
        };

        pub fn zuiSubmit(_: *@This(), _: zui.Surface, _: anytype) !void {}
    };
    const kit = KitFor(PatternedMaterials);
    try testing.expect(kit.draws_material_patterns);
    try testing.expectEqual(1, kit.materialOfPattern(.{ .pattern = .waves, .first = .black }).pattern_index);
}

test "F12 opens zui_debug's panel over the overview, listing its elements, and closes it" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.handbook, default_window));

    const f12: zui.Event = .{ .key_down = .{ .key = .f12, .at = .zero } };
    harness.ui.release(harness.frameWith(default_window, &.{f12}));
    const opened = harness.frame(default_window);
    defer harness.ui.release(opened);
    try testing.expect(opened.diagnostics.ok());
    const panel = opened.lookup(kit.Inspector.default_panel_id.hash).?;
    const panel_elements = opened.inspect(panel).subtree_end - panel;
    try testing.expectEqual(opened.elementCount() - panel_elements, harness.tour.zui_debug_inspector.rows().len);
    var rail_titles: usize = 0;
    for (harness.tour.zui_debug_inspector.rows()) |row| {
        if (row.kind == .text and std.mem.eql(u8, row.textPreview(), "Vessels")) rail_titles += 1;
    }
    try testing.expect(rail_titles > 0);

    harness.ui.release(harness.frameWith(default_window, &.{f12}));
    const closed = harness.frame(default_window);
    defer harness.ui.release(closed);
    try testing.expectEqual(@as(?kit.Ui.Index, null), closed.lookup(kit.Inspector.default_panel_id.hash));
}

test "without the inspector, F12 opens nothing and every screen still declares" {
    const kit = tour.Kit(.{ .Renderer = FakeRenderer(true, .pixel_grid), .FontSystem = zui_truetype.Text, .inspector = false, .renderer_name = "a fake renderer" });
    try testing.expect(kit.Inspector == void and kit.ZoneTimer == void);
    try Harness(kit).expectEveryScreenWithinLimits();
}

test "the tour's fonts come from adding them, and measure proportionally or monospaced" {
    const Text = KitFor(FakeRenderer(true, .pixel_grid)).Text;
    var text: Text = .{};
    try text.init();
    try testing.expectEqual(std.enums.values(tour.Typeface).len, text.font_system.face_count);
    for ([_]u16{ text.fonts.body, text.fonts.bold }) |font| {
        const narrow = text.zuiMeasure("iiii", .{ .font = font, .size = 16, .letter_spacing = 0 });
        const wide = text.zuiMeasure("WWWW", .{ .font = font, .size = 16, .letter_spacing = 0 });
        try testing.expect(narrow[0] * 2 < wide[0]);
        try testing.expectEqual(@as(f32, 16), narrow[1]);
    }
    const regular = text.zuiMeasure("Hello", .{ .font = text.fonts.body, .size = 16, .letter_spacing = 0 });
    const bold = text.zuiMeasure("Hello", .{ .font = text.fonts.bold, .size = 16, .letter_spacing = 0 });
    try testing.expect(bold[0] > regular[0]);
    const mono_narrow = text.zuiMeasure("iiii", .{ .font = text.fonts.mono, .size = 16, .letter_spacing = 0 });
    const mono_wide = text.zuiMeasure("WWWW", .{ .font = text.fonts.mono, .size = 16, .letter_spacing = 0 });
    try testing.expectApproxEqAbs(mono_narrow[0], mono_wide[0], 0.001);
}

test "on a renderer that draws cells, every glyph of every font measures one cell" {
    const Text = KitFor(FakeRenderer(false, cells)).Text;
    var text: Text = .{};
    try text.init();
    try testing.expectEqual(cells, text.font_system.placement);
    for ([_]u16{ text.fonts.body, text.fonts.bold, text.fonts.mono }) |font| {
        try testing.expectEqual([2]f32{ 4 * 8, 16 }, text.zuiMeasure("iiWW", .{ .font = font, .size = 16, .letter_spacing = 0 }));
    }
}

const ScriptedHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    polls: u64 = 0,
    closed: bool = false,

    pub fn init(self: *ScriptedHost, _: std.Io, _: zui.WindowOptions) !void {
        self.* = .{};
    }

    pub fn deinit(_: *ScriptedHost) void {}

    pub fn close(self: *ScriptedHost) void {
        self.closed = true;
    }

    pub fn zuiPoll(self: *ScriptedHost, _: zui.WindowId, record: *zui.RecordBuilder) bool {
        if (self.closed) return false;
        self.polls += 1;
        record.begin(.{ .now = .fromNanoseconds(self.polls * std.time.ns_per_s / 60), .viewport = default_window, .scale = @splat(1) });
        return true;
    }

    pub fn zuiWaker(self: *ScriptedHost) zui.Waker {
        return .{ .context = self, .wakeFn = ignoreWake };
    }

    pub fn zuiWait(_: *ScriptedHost, _: zui.NextFrame) void {}

    pub fn zuiSurface(_: *ScriptedHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1440, 900 } });
    }

    pub fn zuiApply(_: *ScriptedHost, _: zui.WindowId, _: zui.HostRequests) void {}

    fn ignoreWake(_: *anyopaque) void {}
};

test "zui_app runs the tour through every screen it is offered, and stops at the frame limit" {
    const App = tour.App(.{ .Host = ScriptedHost, .Renderer = FakeRenderer(false, .pixel_grid), .Text = zui_truetype.Text, .renderer_name = "a fake renderer" });
    const cycle_every = 3;
    const frame_limit = tour.framesToVisitEveryScreen(cycle_every, App.kit.offered_screens.len);
    const session = try testing.allocator.create(zui_app.Session(App));
    defer testing.allocator.destroy(session);
    try session.start(.{ .gpa = testing.allocator, .io = testing.io }, .{ .notify = ignoreNotice });
    var stopped = false;
    defer if (!stopped) session.stop();
    session.app.options.frame_limit = frame_limit;
    session.app.tour.cycle_every = cycle_every;

    var frames_shown_of: std.EnumArray(tour.Screen, u64) = .initFill(0);
    while (true) {
        const screen_declared = session.app.tour.current;
        if (!try session.frame()) break;
        frames_shown_of.getPtr(screen_declared).* += 1;
    }
    try testing.expectEqual(frame_limit, session.app.frames_drawn);
    for (std.enums.values(tour.Screen)) |screen| {
        const offered = std.mem.indexOfScalar(tour.Screen, App.kit.offered_screens, screen) != null;
        try testing.expectEqual(@as(u64, if (offered) cycle_every else 0), frames_shown_of.get(screen));
    }
    try testing.expect(session.app.every_frame_ok);
    try testing.expectEqual(frame_limit, session.app.tour.perf.zui_frames);
    try testing.expectEqual(session.app.tour.background(), session.renderer.clear_color);
    try testing.expectEqual(App.kit.backgroundOf(&.{ .theme = .dark }), session.renderer.clear_color);
    session.stop();
    stopped = true;
    try testing.expect(session.app.runWasClean());
}

test "a run with a frame limit is not clean after a frame that was not ok, and a run without one always is" {
    const App = tour.App(.{ .Host = ScriptedHost, .Renderer = FakeRenderer(false, .pixel_grid), .Text = zui_truetype.Text, .renderer_name = "a fake renderer" });
    for ([_]?u64{ 4, null }) |frame_limit| {
        const session = try testing.allocator.create(zui_app.Session(App));
        defer testing.allocator.destroy(session);
        try session.start(.{ .gpa = testing.allocator, .io = testing.io }, .{ .notify = ignoreNotice });
        session.app.options.frame_limit = frame_limit;
        for (0..4) |_| _ = try session.frame();
        session.app.every_frame_ok = false;
        session.stop();
        try testing.expectEqual(frame_limit == null, session.app.runWasClean());
    }
}

fn ignoreNotice(_: zui_app.Notice) void {}

test "the options take the targets' flags" {
    const arguments = [_][:0]const u8{ "tour", "--screen", "inspections", "--frames", "600", "--cycle", "50", "--zui-debug", "--watch", "--screenshot", "tour.png" };
    const options: tour.Options = try .parse(&arguments);
    try testing.expectEqual(tour.Screen.inspections, options.screen.?);
    try testing.expectEqual(@as(u64, 600), options.frame_limit.?);
    try testing.expectEqual(@as(u32, 50), options.cycle_every.?);
    try testing.expect(options.zui_debug and options.hidden and options.watch);
    try testing.expectEqualStrings("tour.png", options.screenshot_path.?);
    try testing.expectError(error.UnknownScreen, tour.Options.parse(&.{ "tour", "--screen", "nowhere" }));
    try testing.expectError(error.UnknownArgument, tour.Options.parse(&.{ "tour", "--fast" }));

    const visiting: tour.Options = try .parse(&.{ "tour", "--visit-every-screen", "30", "--list-screens" });
    try testing.expectEqual(@as(u32, 30), visiting.visit_every_screen.?);
    try testing.expect(visiting.list_screens);
    try testing.expectEqual(@as(?u64, null), visiting.frame_limit);
    try testing.expectError(error.ConflictingArguments, tour.Options.parse(&.{ "tour", "--visit-every-screen", "30", "--frames", "600" }));
    try testing.expectError(error.ConflictingArguments, tour.Options.parse(&.{ "tour", "--cycle", "50", "--visit-every-screen", "30" }));
}

test "the option --locale takes the tour's languages, in any case, and no other" {
    const pseudo: tour.Options = try .parse(&.{ "tour", "--locale", "en-XA" });
    try testing.expectEqualStrings("en-XA", pseudo.locale.?);
    const mirrored: tour.Options = try .parse(&.{ "tour", "--design", "default", "--locale", "ar-xb" });
    try testing.expectEqualStrings("ar-xb", mirrored.locale.?);
    try testing.expectEqual(@as(?[]const u8, null), (try tour.Options.parse(&.{"tour"})).locale);
    try testing.expectError(error.UnknownLocale, tour.Options.parse(&.{ "tour", "--locale", "fr" }));
    try testing.expectError(error.UnknownArgument, tour.Options.parse(&.{ "tour", "--locale" }));
}

test "every language the tour offers is a language its messages select" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    for (tour.messages.tags) |tag| {
        harness.tour.messages.select(tag);
        try testing.expectEqualStrings(tag, harness.tour.messages.selected());
    }
}

test "the tour follows the environment's locale, and the right-to-left pseudo-locale mirrors the shell" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.incidents, default_window));
    const english = harness.tour.messages.text(.incidents_title, .{});
    try testing.expectEqualStrings("Incidents", english);
    try testing.expectEqualStrings("en", harness.tour.messages.selected());
    {
        const frame = harness.frame(default_window);
        defer harness.ui.release(frame);
        try testing.expect(textOf(frame, "Incidents"));
        try testing.expect(frame.rectOf(tour.rail_id).?.x < frame.rectOf(tour.stage_id).?.x);
    }

    harness.ui.release(harness.frameWith(default_window, &.{.{ .environment = .{ .locale = try .parse("en-XA") } }}));
    {
        const frame = harness.frame(default_window);
        defer harness.ui.release(frame);
        try testing.expectEqualStrings("en-XA", harness.tour.messages.selected());
        try testing.expect(!textOf(frame, "Incidents"));
        try testing.expect(textOf(frame, harness.tour.messages.text(.incidents_title, .{})));
        try testing.expect(std.mem.startsWith(u8, harness.tour.messages.text(.incidents_title, .{}), "["));
        try testing.expect(frame.rectOf(tour.rail_id).?.x < frame.rectOf(tour.stage_id).?.x);
    }

    harness.ui.release(harness.frameWith(default_window, &.{.{ .environment = .{ .locale = try .parse("ar-XB") } }}));
    {
        const frame = harness.frame(default_window);
        defer harness.ui.release(frame);
        try testing.expectEqualStrings("ar-XB", harness.tour.messages.selected());
        try testing.expect(frame.rectOf(tour.rail_id).?.x > frame.rectOf(tour.stage_id).?.x);
        try testing.expect(frame.rectOf(tour.account_id).?.x < frame.rectOf(tour.search_id).?.x);
    }

    harness.tour.chooseLanguage("en");
    harness.ui.release(harness.frame(default_window));
    try testing.expectEqualStrings("en", harness.tour.messages.selected());
}

test "the pseudo-locales bracket every message of a screen, so text built by joining messages shows" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.chooseLanguage("en-XA");
    const frame = harness.settledFrame(.incidents, default_window);
    defer harness.ui.release(frame);
    try testing.expect(textStartingWith(frame, "[") != null);
    try testing.expect(textEndingWith(frame, "]") != null);
    try testing.expect(textOf(frame, harness.tour.messages.text(.incidents_recorded_heading, .{})));
    try testing.expect(textOf(frame, harness.tour.messages.text(.incidents_play, .{})));
}

test "every page shows its text from the catalog, in brackets in en-XA" {
    const kit = KitFor(FakeRenderer(true, .pixel_grid));
    var harness: Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.chooseLanguage("en-XA");
    const probes = .{
        .{ tour.Screen.handbook, .handbook_start_here_guide_1_title },
        .{ tour.Screen.handbook, .handbook_view_procedures },
        .{ tour.Screen.settings, .settings_profile_description },
        .{ tour.Screen.dashboard, .dashboard_needs_you },
        .{ tour.Screen.dashboard, .dashboard_activity },
        .{ tour.Screen.telemetry, .telemetry_controls },
        .{ tour.Screen.telemetry, .telemetry_following_newest },
        .{ tour.Screen.cargo_flow, .cargo_flow_boxes_an_hour },
        .{ tour.Screen.cargo_flow, .cargo_flow_port_cargo },
        .{ tour.Screen.vessels, .vessels_open },
        .{ tour.Screen.vessels, .vessels_filter_hazmat },
        .{ tour.Screen.schedule, .schedule_you_plan },
        .{ tour.Screen.schedule, .schedule_column_pilot },
        .{ tour.Screen.manifests, .manifests_import },
        .{ tour.Screen.manifests, .manifests_select_a_container },
        .{ tour.Screen.inspections, .inspections_captures },
        .{ tour.Screen.inspections, .inspections_next_unsorted },
        .{ tour.Screen.request_berth, .captain_request_heading },
        .{ tour.Screen.voyage_plan, .captain_route },
        .{ tour.Screen.harbour_map, .harbour_map_legend_title },
        .{ tour.Screen.harbour_map, .harbour_map_none_selected },
        .{ tour.Screen.handbook, .handbook_for_developers_title },
        .{ tour.Screen.settings, .role_captain },
        .{ tour.Screen.schedule, .schedule_tab_timeline },
        .{ tour.Screen.inspections, .inspections_filter_flagged },
        .{ tour.Screen.request_berth, .captain_cargo_kind_ro_ro },
        .{ tour.Screen.voyage_plan, .captain_delay_reason_weather },
    };
    inline for (probes) |probe| {
        const frame = harness.settledFrame(probe[0], default_window);
        defer harness.ui.release(frame);
        const message = harness.tour.messages.text(probe[1], .{});
        try testing.expect(std.mem.startsWith(u8, message, "["));
        if (!textOf(frame, message)) std.debug.print("{t} does not show {s}\n", .{ probe[0], message });
        try testing.expect(textOf(frame, message));
    }
    harness.tour.screens.vessels.openLive(harness.tour.port_snapshot.vesselList()[0].serial);
    const open_vessel = harness.settledFrame(.vessels, default_window);
    defer harness.ui.release(open_vessel);
    try testing.expect(textOf(open_vessel, harness.tour.messages.text(.vessels_tab_ship_link, .{})));
}

test "the frames to visit every screen are each screen's frames, once for every screen" {
    try testing.expectEqual(@as(u64, 390), tour.framesToVisitEveryScreen(30, 13));
    try testing.expectEqual(@as(u64, 0), tour.framesToVisitEveryScreen(30, 0));
}

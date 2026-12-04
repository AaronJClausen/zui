const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const default_window = tests.default_window;

fn PageOf(comptime kit: type) type {
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), "harbour_map");
}

/// The page's state and the frames around it, for one renderer.
fn Page(comptime Renderer: type) type {
    return struct {
        const Self = @This();
        const kit = tests.KitFor(Renderer);
        const HarbourMap = PageOf(kit);

        harness: tests.Harness(kit) = .{},

        fn init(page: *Self) !void {
            try page.harness.init();
            page.harness.ui.release(page.harness.settledFrame(.harbour_map, default_window));
        }

        fn deinit(page: *Self) void {
            page.harness.deinit();
        }

        fn map(page: *Self) *HarbourMap {
            return &page.harness.tour.screens.harbour_map;
        }

        fn snapshot(page: *Self) *const tour.port_feed.Snapshot {
            return page.harness.tour.port_snapshot;
        }

        fn frame(page: *Self) *const kit.Ui.Frame {
            return page.harness.frame(default_window);
        }

        fn frames(page: *Self, count: usize) void {
            for (0..count) |_| page.harness.ui.release(page.frame());
        }

        /// The port's clock moves on by about `ticks` of the model's.
        fn advance(page: *Self, ticks: u64) void {
            page.harness.frame_number += ticks * tour.port.tick_seconds * 60 / 30;
            page.frames(2);
        }

        fn at(page: *const Self) zui.Instant {
            return .fromNanoseconds((page.harness.frame_number + 1) * std.time.ns_per_s / 60);
        }

        fn pointer(page: *const Self, kind: zui.PointerKind, position: [2]f32) zui.Pointer {
            return .{ .id = if (kind == .mouse) .mouse else @enumFromInt(7), .kind = kind, .position = position, .at = page.at() };
        }

        /// Presses at `from`, moves to `to` over a few frames, and lifts.
        fn drag(page: *Self, kind: zui.PointerKind, path: []const [2]f32) void {
            page.harness.ui.release(page.harness.frameWith(default_window, &.{
                .{ .pointer_move = .{ .pointer = page.pointer(kind, path[0]) } },
                .{ .pointer_down = .{ .pointer = page.pointer(kind, path[0]) } },
            }));
            for (path[1..]) |point| page.harness.ui.release(page.harness.frameWith(default_window, &.{.{ .pointer_move = .{ .pointer = page.pointer(kind, point) } }}));
            page.harness.ui.release(page.harness.frameWith(default_window, &.{.{ .pointer_up = .{ .pointer = page.pointer(kind, path[path.len - 1]) } }}));
            page.frames(2);
        }

        fn tap(page: *Self, position: [2]f32, button: zui.Button) void {
            const pressed = page.pointer(.mouse, position);
            page.harness.ui.release(page.harness.frameWith(default_window, &.{
                .{ .pointer_move = .{ .pointer = pressed } },
                .{ .pointer_down = .{ .pointer = pressed, .button = button } },
                .{ .pointer_up = .{ .pointer = pressed, .button = button } },
            }));
        }

        /// Where the map draws a point of the world, from the window's top-left.
        fn onScreen(page: *Self, frame_placed: *const kit.Ui.Frame, world: [2]f32) [2]f32 {
            const placed = frame_placed.rectOf(HarbourMap.map).?;
            const camera = page.map().camera;
            return .{ placed.x + (world[0] - camera.center[0]) * camera.zoom + placed.width / 2, placed.y + (world[1] - camera.center[1]) * camera.zoom + placed.height / 2 };
        }

        fn mapPoint(frame_placed: *const kit.Ui.Frame, fractions: [2]f32) [2]f32 {
            const placed = frame_placed.rectOf(HarbourMap.map).?;
            return .{ placed.x + placed.width * fractions[0], placed.y + placed.height * fractions[1] };
        }
    };
}

fn worldOf(position_decimetres: [2]i32) [2]f32 {
    return .{ @as(f32, @floatFromInt(position_decimetres[0])) / 10, -@as(f32, @floatFromInt(position_decimetres[1])) / 10 };
}

fn within(inner: zui.Rect, outer: zui.Rect) bool {
    return inner.x >= outer.x and inner.y >= outer.y and inner.x + inner.width <= outer.x + outer.width and inner.y + inner.height <= outer.y + outer.height;
}

fn middleOf(rect: zui.Rect) [2]f32 {
    return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
}

fn semanticsOf(frame: anytype, element_id: zui.Id) ?zui.SemanticNode {
    for (frame.semantics()) |node| {
        if (node.id == element_id.hash) return node;
    }
    return null;
}

fn minimapView(frame: anytype, comptime HarbourMap: type) []const u8 {
    return semanticsOf(frame, HarbourMap.minimap).?.value.text;
}

test "each vessel on the chart is drawn where the map's transform puts its snapshot position, and one alongside lies inside its berth" {
    inline for (tests.renderers) |Renderer| {
        var page: Page(Renderer) = .{};
        try page.init();
        defer page.deinit();
        page.harness.tour.port_feed.setSpeed(.paused);
        page.frames(4);
        const placed = page.frame();
        defer page.harness.ui.release(placed);
        var drawn: usize = 0;
        var alongside: usize = 0;
        for (page.snapshot().vesselList()) |vessel| {
            const rect = placed.rectOf(Page(Renderer).HarbourMap.vessel_id(vessel.serial)) orelse continue;
            drawn += 1;
            const expected = page.onScreen(placed, worldOf(vessel.position_decimetres));
            const center = middleOf(rect);
            try testing.expectApproxEqAbs(expected[0], center[0], 0.5);
            try testing.expectApproxEqAbs(expected[1], center[1], 0.5);
            if (vessel.motion != .alongside) continue;
            alongside += 1;
            try testing.expect(placed.rectOf(Page(Renderer).HarbourMap.berth_id(vessel.berth.?)).?.contains(center));
            try testing.expect(std.mem.indexOf(u8, semanticsOf(placed, Page(Renderer).HarbourMap.vessel_id(vessel.serial)).?.label, "working cargo at berth") != null);
        }
        try testing.expectEqual(page.map().counts.vessels_drawn, drawn);
        try testing.expect(alongside >= 3);
        try testing.expect(placed.diagnostics.ok());
    }
}

test "clicking a vessel fills the side panel, and Hold at anchor sends her back to the queue in a later snapshot" {
    const Renderer = tests.renderers[0];
    const P = Page(Renderer);
    var page: P = .{};
    try page.init();
    defer page.deinit();

    const working = for (page.snapshot().vesselList()) |vessel| {
        if (vessel.phase == .working) break vessel;
    } else return error.NoVesselWorking;
    try page.harness.click(P.HarbourMap.vessel_id(working.serial));
    try testing.expectEqual(working.serial, page.map().selection.serials[0]);
    {
        const shown = page.frame();
        defer page.harness.ui.release(shown);
        var name_bytes: [48]u8 = undefined;
        try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&name_bytes, "MV {f}", .{working.name})));
        try testing.expect(tests.textOf(shown, "Working cargo"));
        try testing.expect(shown.rectOf(P.HarbourMap.hold) != null);
        try testing.expect(tests.textOf(shown, "Past the approach: she is in the harbour's hands."));
    }

    const most_frames = 2 * 24 * 360 / 30;
    const holdable = found: for (0..most_frames) |_| {
        page.advance(30);
        for (page.snapshot().vesselList()) |vessel| {
            if (vessel.phase == .cleared and !vessel.pilot_aboard and vessel.motion == .underway) break :found vessel;
        }
    } else return error.NoVesselHoldable;
    page.harness.tour.port_feed.setSpeed(.paused);
    page.map().camera = .{ .center = worldOf(holdable.position_decimetres), .zoom = 1 };
    page.harness.frame_number += 600;
    page.frames(2);
    try page.harness.click(P.HarbourMap.vessel_id(holdable.serial));
    try testing.expectEqual(holdable.serial, page.map().selection.serials[0]);
    try page.harness.click(P.HarbourMap.hold);
    page.harness.tour.port_feed.setSpeed(.thirty);
    page.advance(1);
    const held = page.snapshot().vesselBySerial(holdable.serial).?;
    try testing.expectEqual(tour.port.Phase.queued, held.phase);
    const shown = page.frame();
    defer page.harness.ui.release(shown);
    try testing.expect(tests.textOf(shown, "Approach queue") or tests.textOf(shown, "At anchor"));
}

test "a drag and the wheel pan the chart and the minimap follows, a double tap zooms, and nothing beside the map moves while vessels move" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const P = Page(Renderer);
        var page: P = .{};
        try page.init();
        defer page.deinit();
        const before = page.frame();
        const start = P.mapPoint(before, .{ 0.8, 0.55 });
        const view_before = try testing.allocator.dupe(u8, minimapView(before, P.HarbourMap));
        defer testing.allocator.free(view_before);
        page.harness.ui.release(before);
        const camera = page.map().camera;

        page.drag(.mouse, &.{ start, .{ start[0] - 40, start[1] }, .{ start[0] - 80, start[1] }, .{ start[0] - 120, start[1] } });
        const panned = page.map().camera;
        try testing.expect(panned.center[0] > camera.center[0] + 60 / camera.zoom);
        try testing.expectApproxEqAbs(camera.center[1], panned.center[1], 1 / camera.zoom);
        {
            const after = page.frame();
            defer page.harness.ui.release(after);
            try testing.expect(!std.mem.eql(u8, view_before, minimapView(after, P.HarbourMap)));
        }

        page.harness.ui.release(page.harness.frameWith(default_window, &.{.{ .wheel = .{ .position = start, .delta = .{ 0, 120 }, .at = page.at() } }}));
        page.frames(2);
        try testing.expect(page.map().camera.center[1] > panned.center[1]);

        const zoom = page.map().camera.zoom;
        page.tap(start, .primary);
        page.tap(start, .primary);
        page.frames(30);
        try testing.expectApproxEqAbs(zoom * 2, page.map().camera.zoom, 0.001);

        page.harness.ui.release(page.harness.settledFrame(.harbour_map, default_window));
        const still = [_]zui.Id{ P.HarbourMap.split, P.HarbourMap.side_panel, P.HarbourMap.layer_id(.traffic), P.HarbourMap.fit, P.HarbourMap.map, tour.status_bar_id };
        var placed: [still.len]zui.Rect = undefined;
        var moved_vessels: usize = 0;
        for (0..12) |round| {
            page.harness.frame_number += 120;
            const declared = page.frame();
            defer page.harness.ui.release(declared);
            for (still, &placed) |element_id, *rect| {
                const now_placed = declared.rectOf(element_id).?;
                if (round == 0) rect.* = now_placed else try testing.expectEqual(rect.*, now_placed);
            }
            for (page.snapshot().vesselList()) |vessel| moved_vessels += @intFromBool(vessel.motion == .underway);
        }
        try testing.expect(moved_vessels > 0);
    }
}

test "a pen's lasso selects the vessels inside it, and the panel offers to hold them all" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    page.harness.tour.port_feed.setSpeed(.paused);
    page.map().camera = .{ .center = .{ 0, 0 }, .zoom = 0.4 };
    page.frames(3);
    const placed = page.frame();
    const quay = page.onScreen(placed, .{ 0, 0 });
    page.harness.ui.release(placed);
    const half: [2]f32 = .{ 0.4 * 900, 30 };
    page.drag(.pen, &.{
        .{ quay[0] - half[0], quay[1] - half[1] },
        .{ quay[0] + half[0], quay[1] - half[1] },
        .{ quay[0] + half[0], quay[1] + half[1] },
        .{ quay[0] - half[0], quay[1] + half[1] },
        .{ quay[0] - half[0], quay[1] - half[1] },
    });
    var alongside: u8 = 0;
    for (page.snapshot().vesselList()) |vessel| alongside += @intFromBool(vessel.motion == .alongside);
    try testing.expectEqual(alongside, page.map().selection.count);
    const shown = page.frame();
    defer page.harness.ui.release(shown);
    var heading_bytes: [32]u8 = undefined;
    try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&heading_bytes, "{d} vessels selected", .{alongside})));
    try testing.expect(shown.rectOf(P.HarbourMap.hold_all) != null);
}

test "a right click on the water opens the chart's menu, whose hazards wait for the model and whose measure measures" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    const placed = page.frame();
    const from = P.mapPoint(placed, .{ 0.85, 0.5 });
    page.harness.ui.release(placed);
    page.tap(from, .secondary);
    page.frames(2);
    try testing.expect(page.map().chart_menu_open);
    {
        const opened = page.frame();
        defer page.harness.ui.release(opened);
        try testing.expect(semanticsOf(opened, P.HarbourMap.chart_menu.indexedChild("item", 0)).?.state.disabled);
        try testing.expect(semanticsOf(opened, P.HarbourMap.chart_menu.indexedChild("item", 1)).?.state.disabled);
        try testing.expect(!semanticsOf(opened, P.HarbourMap.chart_menu.indexedChild("item", 2)).?.state.disabled);
    }
    try page.harness.click(P.HarbourMap.chart_menu.indexedChild("item", 2));
    try testing.expect(page.map().measure.from != null);
    page.tap(.{ from[0], from[1] - 100 }, .primary);
    page.frames(30);
    try testing.expect(page.map().measure.to != null);
    const measured = page.frame();
    defer page.harness.ui.release(measured);
    var found = false;
    for (measured.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, " nm")) found = true;
    }
    try testing.expect(found);
}

test "with the Weather layer off the map stops reading the telemetry, and the status bar says the feed is paused" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    page.advance(6);
    try testing.expect(page.harness.tour.port_feed.telemetryDemanded());
    try page.harness.click(P.HarbourMap.layer_id(.weather));
    try testing.expect(!page.map().layers.get(.weather));
    page.advance(6);
    try testing.expect(!page.harness.tour.port_feed.telemetryDemanded());
    const shown = page.frame();
    defer page.harness.ui.release(shown);
    try testing.expect(tests.textOf(shown, "· Telemetry paused: off screen"));
}

fn inCells(comptime Renderer: type) bool {
    return switch (Renderer.glyph_placement) {
        .cells => true,
        else => false,
    };
}

const OptionalCounts = struct {
    gradient: u32 = 0,
    shadow: u32 = 0,
    glow: u32 = 0,
    backdrop_blur: u32 = 0,
    transform: u32 = 0,
    material: u32 = 0,

    fn total(counts: OptionalCounts) u32 {
        return counts.gradient + counts.shadow + counts.backdrop_blur + counts.transform + counts.material;
    }
};

/// The optional commands the chart drew, but for the minimap's own frame,
/// which the design styles.
fn optionalCommandsOnTheChart(frame: anytype, comptime HarbourMap: type) OptionalCounts {
    const chart = frame.rectOf(HarbourMap.map).?;
    var counts: OptionalCounts = .{};
    for (frame.commands()) |command| {
        if (command.id == HarbourMap.minimap.hash) continue;
        if (!chart.contains(middleOf(command.bounds))) continue;
        switch (command.payload) {
            inline else => |payload, tag| {
                const name = @tagName(tag);
                if (comptime std.mem.eql(u8, name, "gradient")) counts.gradient += 1;
                if (comptime std.mem.eql(u8, name, "backdrop_blur")) counts.backdrop_blur += 1;
                if (comptime std.mem.eql(u8, name, "transform_begin")) counts.transform += 1;
                if (comptime std.mem.eql(u8, name, "material")) counts.material += 1;
                if (comptime std.mem.eql(u8, name, "shadow")) {
                    counts.shadow += 1;
                    if (payload.offset[0] == 0 and payload.offset[1] == 0) counts.glow += 1;
                }
            },
        }
    }
    return counts;
}

test "each Map rendering draws only the commands the renderer is offered, Reduced leaves out frost and glows, and Flat draws none of them" {
    inline for (tests.renderers) |Renderer| {
        const P = Page(Renderer);
        const offered = P.kit.config.commands;
        var page: P = .{};
        try page.init();
        defer page.deinit();
        page.harness.tour.restartPort(1);
        page.frames(3);
        page.map().layers.set(.cranes, true);
        page.map().map_style = if (P.kit.draws_material_patterns) .satellite else .chart;
        for (std.enums.values(@FieldType(P.HarbourMap, "rendering"))) |rendering| {
            page.map().rendering = rendering;
            page.frames(3);
            const drawn = page.frame();
            defer page.harness.ui.release(drawn);
            try testing.expect(drawn.diagnostics.ok());
            const counts = optionalCommandsOnTheChart(drawn, P.HarbourMap);
            switch (rendering) {
                .flat => try testing.expectEqual(@as(u32, 0), counts.total()),
                .reduced => {
                    try testing.expectEqual(@as(u32, 0), counts.backdrop_blur + counts.glow);
                    try testing.expectEqual(offered.contains(.material), counts.material > 0);
                    if (offered.contains(.transform) and !inCells(Renderer)) try testing.expect(counts.transform > 0);
                },
                .full => {
                    try testing.expectEqual(offered.contains(.backdrop_blur), counts.backdrop_blur > 0);
                    try testing.expectEqual(offered.contains(.shadow), counts.glow > 0);
                    try testing.expectEqual(offered.contains(.material), counts.material > 0);
                    if (offered.contains(.transform) and !inCells(Renderer)) try testing.expect(counts.transform > 0);
                },
            }
        }
    }
}

test "by day the crane booms cast shadows, and by night the berths and buoys glow, where the renderer draws shadows" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    page.map().layers.set(.cranes, true);
    page.advance(360 * 3);
    page.frames(2);
    {
        const day = page.frame();
        defer page.harness.ui.release(day);
        const counts = optionalCommandsOnTheChart(day, P.HarbourMap);
        try testing.expect(counts.shadow > counts.glow);
        try testing.expectEqual(@as(u32, 0), counts.glow);
    }
    page.harness.tour.restartPort(1);
    page.frames(3);
    const night = page.frame();
    defer page.harness.ui.release(night);
    const counts = optionalCommandsOnTheChart(night, P.HarbourMap);
    try testing.expect(counts.glow > 0);
    try testing.expectEqual(counts.glow, counts.shadow);
}

test "Flat draws on a renderer that offers every command what the core gives one that offers none" {
    const Every = Page(tests.renderers[0]);
    const None = Page(tests.renderers[1]);
    var every: Every = .{};
    try every.init();
    defer every.deinit();
    var none: None = .{};
    try none.init();
    defer none.deinit();
    every.map().rendering = .flat;
    every.frames(3);
    none.frames(3);
    const flat = every.frame();
    defer every.harness.ui.release(flat);
    const lowered = none.frame();
    defer none.harness.ui.release(lowered);
    const Drawn = struct { tag: []const u8, bounds: zui.Rect };
    var flat_drawn: [4096]Drawn = undefined;
    var lowered_drawn: [4096]Drawn = undefined;
    const flat_count = chartCommands(flat, Every.HarbourMap, &flat_drawn);
    const lowered_count = chartCommands(lowered, None.HarbourMap, &lowered_drawn);
    try testing.expectEqual(lowered_count, flat_count);
    for (flat_drawn[0..flat_count], lowered_drawn[0..lowered_count]) |a, b| {
        try testing.expectEqualStrings(b.tag, a.tag);
        try testing.expectEqual(b.bounds, a.bounds);
    }
}

/// The commands drawn wholly inside the chart, from its top-left, but for
/// the minimap's, which the design styles.
fn chartCommands(frame: anytype, comptime HarbourMap: type, into: anytype) usize {
    const chart = frame.rectOf(HarbourMap.map).?;
    const minimap = frame.rectOf(HarbourMap.minimap).?;
    var count: usize = 0;
    for (frame.commands()) |command| {
        if (!within(command.bounds, chart) or within(command.bounds, minimap)) continue;
        if (count == into.len) break;
        into[count] = .{ .tag = @tagName(command.payload), .bounds = .{ .x = command.bounds.x - chart.x, .y = command.bounds.y - chart.y, .width = command.bounds.width, .height = command.bounds.height } };
        count += 1;
    }
    return count;
}

test "Settings › Appearance › Map rendering sets what the map draws" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    page.harness.tour.screens.settings.section = .appearance;
    page.harness.ui.release(page.harness.settledFrame(.settings, default_window));
    const full = zui.Id.of("settings.map_rendering").indexedChild("segment", 0);
    for (0..150) |_| {
        if (page.harness.ui.focused(full)) break;
        page.harness.pressKey(.tab);
    } else return error.NotReached;
    page.harness.pressKey(.right);
    page.harness.pressKey(.right);
    try testing.expectEqual(.flat, page.map().rendering);
}

test "the map declares within its limits and fits, in pixels and in cells, in the default window and a small one" {
    inline for (tests.renderers) |Renderer| {
        var page: Page(Renderer) = .{};
        try page.init();
        defer page.deinit();
        for ([_][2]f32{ default_window, .{ 1100, 700 } }) |viewport| {
            for ([_]f32{ 0.03, 0.08, 1.2 }) |zoom| {
                page.map().camera.zoom = zoom;
                const settled = page.harness.settledFrame(.harbour_map, viewport);
                defer page.harness.ui.release(settled);
                try testing.expect(settled.diagnostics.ok());
                const overflow = tests.Harness(Page(Renderer).kit).stageOverflow(settled);
                try testing.expectEqual(@as(f32, 0), overflow[1]);
                if (viewport[0] == default_window[0]) {
                    try testing.expectEqual(@as(f32, 0), overflow[0]);
                    try testing.expectEqual(@as(u32, 0), tests.Harness(Page(Renderer).kit).textPastStage(settled));
                }
                const counts = page.map().counts;
                try testing.expect(counts.vessels_drawn + counts.vessels_off_chart + counts.vessels_out_of_view + counts.vessels_over_the_limit == page.snapshot().vessel_count);
            }
        }
    }
}

test "the map audits clean in light and dark, by day and by night" {
    const P = Page(tests.renderers[0]);
    var page: P = .{};
    try page.init();
    defer page.deinit();
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]u8{ 0, 1 }) |scenario| {
        page.harness.tour.restartPort(scenario);
        page.frames(3);
        page.map().layers.set(.cranes, true);
        page.map().layers.set(.grid, true);
        for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
            const audited = page.harness.frameToAudit(.harbour_map, theme);
            defer page.harness.ui.release(audited);
            const tokens = &page.harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            try testing.expectEqual(0, findings.dropped);
            for (findings.slice()) |finding| tests.printFinding(theme, .harbour_map, finding);
            finding_count += findings.slice().len;
        }
    }
    try testing.expectEqual(0, finding_count);
}

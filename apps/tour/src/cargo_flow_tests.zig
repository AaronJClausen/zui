const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");
const dragBetween = @import("inspections_tests.zig").dragBetween;

const testing = std.testing;
const window = tests.default_window;
const ticks_per_hour = 360;
const ticks_per_minute = 6;

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = @FieldType(manifests_tests.ScreensOf(kit), "cargo_flow").parts;

        tour_fixture: manifests_tests.Fixture(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.tour_fixture.init();
            fixture.harness().ui.release(fixture.harness().settledFrame(.cargo_flow, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.tour_fixture.deinit();
        }

        fn harness(fixture: *Self) *tests.Harness(kit) {
            return &fixture.tour_fixture.harness;
        }

        fn page(fixture: *Self) *@FieldType(manifests_tests.ScreensOf(kit), "cargo_flow") {
            return &fixture.harness().tour.screens.cargo_flow;
        }

        fn snapshot(fixture: *Self) *const tour.port_feed.Snapshot {
            return fixture.tour_fixture.snapshot();
        }
    };
}

test "the graph shows the berths, cranes, yard, reefer stack, gate, rail and trucks, each crane's edges labelled with its moves an hour" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.tour_fixture.step(ticks_per_hour);
        fixture.tour_fixture.step(ticks_per_hour);
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(shown.diagnostics.ok());
        for (0..parts.node_count) |index| try testing.expect(shown.rectOf(parts.nodeId(index)) != null);
        var labelled: usize = 0;
        for (fixture.snapshot().crane_berths, 0..) |berth, crane| {
            const vessel = fixture.snapshot().vesselBySerial(fixture.snapshot().berths[berth].occupant) orelse continue;
            if (vessel.phase != .working or vessel.discharged >= vessel.released) continue;
            try testing.expect(shown.rectOf(parts.edgeLabelId(crane * 2)) != null);
            labelled += 1;
        }
        try testing.expect(labelled >= 2);
        var rate_shown = false;
        for (shown.commands()) |command| {
            if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, "/h") and !std.mem.eql(u8, command.payload.text.content, "0/h")) rate_shown = true;
        }
        try testing.expect(rate_shown);
    }
}

test "the yard's edges to the gate and the rail carry the port's yard flows, and the gate's edges empty once its hours end" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.tour_fixture.step(ticks_per_hour);
    fixture.tour_fixture.step(ticks_per_hour);
    try testing.expect(fixture.snapshot().gateOpen());
    const first_yard_edge = tour.port.crane_count * 2;
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        for (0..tour.port.yard_block_count) |block| {
            try testing.expect(shown.rectOf(parts.edgeLabelId(first_yard_edge + block * 2)) != null);
            try testing.expect(shown.rectOf(parts.edgeLabelId(first_yard_edge + block * 2 + 1)) != null);
        }
        try testing.expect(!tests.textOf(shown, "Out by road (gate shut)"));
    }

    var rules = fixture.snapshot().rules;
    rules.gate_closes_at = fixture.snapshot().timeOfDay();
    try fixture.tour_fixture.submit(.{ .set_rules = rules });
    for (0..40) |_| fixture.tour_fixture.step(ticks_per_minute);
    try testing.expect(!fixture.snapshot().gateOpen());
    const shown = fixture.harness().frame(window);
    defer fixture.harness().ui.release(shown);
    for (0..tour.port.yard_block_count) |block| {
        try testing.expect(shown.rectOf(parts.edgeLabelId(first_yard_edge + block * 2)) == null);
        try testing.expect(shown.rectOf(parts.edgeLabelId(first_yard_edge + block * 2 + 1)) != null);
    }
    try testing.expect(tests.textOf(shown, "Out by road (gate shut)"));
}

test "dragging a crane onto another berth reassigns it in the port, and it goes back to its place" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        const crane = 2;
        const home = fixture.page().nodes[parts.craneNode(crane)].position;
        try testing.expect(fixture.snapshot().crane_berths[crane] != 5);
        const placed = fixture.harness().frame(window);
        const from = placed.rectOf(parts.nodeId(parts.craneNode(crane))).?;
        const to = placed.rectOf(parts.nodeId(parts.berthNode(5))).?;
        fixture.harness().ui.release(placed);
        dragBetween(fixture.harness(), .{ from.x + from.width / 2, from.y + from.height / 2 }, .{ to.x + to.width / 2, to.y + to.height / 2 });
        fixture.tour_fixture.step(1);
        try testing.expectEqual(@as(u8, 5), fixture.snapshot().crane_berths[crane]);
        try testing.expectEqual(home, fixture.page().nodes[parts.craneNode(crane)].position);
        try testing.expectEqual(@as(?usize, null), fixture.page().dragging_crane);
    }
}

test "a crane that cannot work glows amber while the shift is paused, and stops once it resumes" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const crane = for (fixture.snapshot().crane_berths, 0..) |berth, index| {
        const vessel = fixture.snapshot().vesselBySerial(fixture.snapshot().berths[berth].occupant) orelse continue;
        if (vessel.phase == .working and vessel.discharged < vessel.released) break index;
    } else return error.NoCraneWorking;
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(shown.rectOf(parts.glowId(parts.craneNode(crane))) == null);
    }
    try fixture.tour_fixture.submit(.{ .pause_crane_shift = .{ .paused = true } });
    fixture.tour_fixture.step(1);
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(shown.rectOf(parts.glowId(parts.craneNode(crane))) != null);
        var name_bytes: [40]u8 = undefined;
        try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&name_bytes, "Crane {d}: shift paused", .{crane + 1})));
    }
    try fixture.tour_fixture.submit(.{ .pause_crane_shift = .{ .paused = false } });
    fixture.tour_fixture.step(1);
    const shown = fixture.harness().frame(window);
    defer fixture.harness().ui.release(shown);
    try testing.expect(shown.rectOf(parts.glowId(parts.craneNode(crane))) == null);
}

test "Cargo flow audits clean in light and dark with a crane selected, fits the default window and a small one, and the selected crane offers its berths" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.tour_fixture.step(ticks_per_hour);
    try fixture.harness().click(parts.nodeId(parts.craneNode(0)));
    try testing.expectEqual(@as(?usize, parts.craneNode(0)), fixture.page().view.selected);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness().frameToAudit(.cargo_flow, theme);
        defer fixture.harness().ui.release(audited);
        const tokens = &fixture.harness().tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .cargo_flow, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
        const settled = fixture.harness().settledFrame(.cargo_flow, viewport);
        defer fixture.harness().ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
        try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[0]);
        try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[1]);
    }
    try testing.expectEqual(@as(?usize, parts.craneNode(0)), fixture.page().view.selected);
    const selected = fixture.harness().frame(window);
    defer fixture.harness().ui.release(selected);
    try testing.expect(selected.diagnostics.ok());
    try testing.expect(selected.rectOf(parts.assign_id) != null);
    try testing.expect(tests.textOf(selected, "moves an hour"));
}

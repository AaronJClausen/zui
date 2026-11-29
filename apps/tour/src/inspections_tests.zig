const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");

const testing = std.testing;
const window = tests.default_window;
const ticks_per_hour = 360;
const most_decode_waits = 200;
const decode_wait_milliseconds = 25;

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = @FieldType(manifests_tests.ScreensOf(kit), "inspections").parts;

        tour_fixture: manifests_tests.Fixture(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.tour_fixture.init();
            fixture.harness().ui.release(fixture.harness().settledFrame(.inspections, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.tour_fixture.deinit();
        }

        fn harness(fixture: *Self) *tests.Harness(kit) {
            return &fixture.tour_fixture.harness;
        }

        fn page(fixture: *Self) *@FieldType(manifests_tests.ScreensOf(kit), "inspections") {
            return &fixture.harness().tour.screens.inspections;
        }

        fn verdictAt(fixture: *Self, position: u32) parts.Verdict {
            return fixture.page().verdictOf(fixture.page().captures().at(position));
        }

        fn outcomes(fixture: *Self) parts.PhotoOutcomes {
            return fixture.harness().tour.sources.gate_photo_outcomes.zuiView().get() orelse .{};
        }

        /// Frames, with a pause between each, until `done` holds of the
        /// decoder's outcomes.
        fn waitForDecodes(fixture: *Self, comptime done: anytype) !void {
            for (0..most_decode_waits) |_| {
                fixture.harness().ui.release(fixture.harness().frame(window));
                if (done(fixture.outcomes())) return;
                try std.Io.sleep(testing.io, .fromMilliseconds(decode_wait_milliseconds), .awake);
            }
            return error.DecodesNeverFinished;
        }

        /// A mouse pressed on `from`'s centre, moved in two steps to
        /// `to`'s, and released there.
        fn drag(fixture: *Self, from: zui.Id, to: zui.Id) !void {
            const placed = fixture.harness().frame(window);
            const start = placed.rectOf(from) orelse return error.NotPlaced;
            const end = placed.rectOf(to) orelse return error.NotPlaced;
            fixture.harness().ui.release(placed);
            dragBetween(fixture.harness(), .{ start.x + start.width / 2, start.y + start.height / 2 }, .{ end.x + end.width / 2, end.y + end.height / 2 });
        }
    };
}

/// A mouse pressed at `start`, moved in two steps to `end`, and
/// released there, a frame for each.
pub fn dragBetween(harness: anytype, start: [2]f32, end: [2]f32) void {
    const middle: [2]f32 = .{ (start[0] + end[0]) / 2, (start[1] + end[1]) / 2 };
    const steps = [_]struct { at: [2]f32, kind: enum { down, move, up } }{
        .{ .at = start, .kind = .down },
        .{ .at = middle, .kind = .move },
        .{ .at = end, .kind = .move },
        .{ .at = end, .kind = .up },
    };
    for (steps) |step| {
        const pointer: zui.Pointer = .{ .id = .mouse, .kind = .mouse, .position = step.at, .at = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60) };
        const events: []const zui.Event = switch (step.kind) {
            .down => &.{ .{ .pointer_move = .{ .pointer = pointer } }, .{ .pointer_down = .{ .pointer = pointer } } },
            .move => &.{.{ .pointer_move = .{ .pointer = pointer } }},
            .up => &.{.{ .pointer_up = .{ .pointer = pointer } }},
        };
        harness.ui.release(harness.frameWith(window, events));
    }
    harness.ui.release(harness.frame(window));
}

fn abandonedSome(outcomes: anytype) bool {
    return outcomes.abandoned != 0;
}

fn loadedSome(outcomes: anytype) bool {
    return outcomes.loaded != 0;
}

test "the grid declares only the captures in view, decodes them through KeyedLoads and abandons those scrolled away" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(shown.diagnostics.ok());
        var placed: usize = 0;
        for (0..400) |position| placed += @intFromBool(shown.rectOf(parts.captureId(@intCast(position))) != null);
        try testing.expect(placed >= 12 and placed < 120);
        try testing.expect(shown.rectOf(parts.captureId(parts.gate_capture_count - 1)) == null);
    }
    fixture.harness().ui.setScrollOffset(parts.grid_id, .{ 0, 1e7 });
    for (0..30) |_| fixture.harness().ui.release(fixture.harness().frame(window));
    try fixture.waitForDecodes(abandonedSome);
    try fixture.waitForDecodes(loadedSome);
    const shown = fixture.harness().frame(window);
    defer fixture.harness().ui.release(shown);
    try testing.expect(shown.rectOf(parts.captureId(parts.gate_capture_count - 1)) != null);
    try testing.expect(shown.rectOf(parts.captureId(0)) == null);
}

test "C, D and H judge the selected capture, a drag onto a bin files it, and Ctrl+Z undoes them in order" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.harness().pressKey(.c);
        try testing.expectEqual(parts.Verdict.clear, fixture.verdictAt(0));
        fixture.harness().pressKey(.right);
        fixture.harness().pressKey(.d);
        try testing.expectEqual(parts.Verdict.damage, fixture.verdictAt(1));
        try testing.expectEqual(@as(u32, 1), fixture.page().claims_raised);
        try fixture.drag(parts.captureId(2), parts.hold_bin_id);
        try testing.expectEqual(parts.Verdict.hold, fixture.verdictAt(2));
        {
            const shown = fixture.harness().frame(window);
            defer fixture.harness().ui.release(shown);
            try testing.expect(shown.diagnostics.ok());
            try testing.expect(tests.textOf(shown, "Claims · 1"));
        }
        const control: zui.Modifiers = .{ .control = true };
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(2));
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(1));
        fixture.harness().pressChord(.z, control);
        try testing.expectEqual(parts.Verdict.unsorted, fixture.verdictAt(0));
    }
}

fn workingAndDischarged(vessel: ?*const tour.port.Vessel) bool {
    const known = vessel orelse return false;
    return known.phase == .working and known.discharged >= known.moves;
}

fn departingOrGone(vessel: ?*const tour.port.Vessel) bool {
    const known = vessel orelse return true;
    return known.phase == .departing or known.phase == .departed;
}

test "a customs hold set in Manifests and cleared in Inspections lets the vessel depart, and not before" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const manifest_parts = manifests_tests.Fixture(kit).parts;
        const parts = Fixture(kit).parts;
        var fixture: manifests_tests.Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        var nearest: ?*const tour.port.Vessel = null;
        for (fixture.snapshot().vesselList()) |*vessel| {
            if (vessel.phase != .working) continue;
            if (nearest == null or vessel.discharged * 1000 / vessel.moves > nearest.?.discharged * 1000 / nearest.?.moves) nearest = vessel;
        }
        const serial = nearest.?.serial;
        fixture.page().choose(.{ .serial = serial });
        fixture.settle();
        try fixture.harness.click(manifest_parts.table_id.indexedChild("row", 0));
        try fixture.harness.click(manifest_parts.hold_id);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 1), fixture.vessel(serial).?.customs_holds);

        try fixture.stepUntil(serial, 12, workingAndDischarged);
        for (0..2) |_| {
            fixture.step(ticks_per_hour);
            try testing.expectEqual(tour.port.Phase.working, fixture.vessel(serial).?.phase);
        }

        fixture.harness.ui.release(fixture.harness.settledFrame(.inspections, window));
        const inspections = &fixture.harness.tour.screens.inspections;
        const held = inspections.captures().at(0);
        try testing.expectEqual(serial, held.container.serial);
        try testing.expectEqual(parts.Verdict.unsorted, inspections.verdictOf(held));
        inspections.selected = 0;
        fixture.harness.pressKey(.c);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 0), fixture.vessel(serial).?.customs_holds);
        fixture.harness.pressChord(.z, .{ .control = true });
        fixture.step(1);
        try testing.expectEqual(@as(u16, 1), fixture.vessel(serial).?.customs_holds);
        try testing.expectEqual(tour.port.Phase.working, fixture.vessel(serial).?.phase);
        fixture.harness.pressKey(.c);
        fixture.step(1);
        try testing.expectEqual(@as(u16, 0), fixture.vessel(serial).?.customs_holds);

        try fixture.stepUntil(serial, 3, departingOrGone);
        fixture.harness.ui.release(fixture.harness.settledFrame(.manifests, window));
        try testing.expectEqual(manifest_parts.Inspection.cleared, fixture.page().ledger.entries[0].inspection);
    }
}

test "a Damage verdict on a held box raises a claim in the port, and her History lists it" {
    const kit = tests.KitFor(tests.renderers[0]);
    const manifest_parts = manifests_tests.Fixture(kit).parts;
    var fixture: manifests_tests.Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const working = for (fixture.snapshot().vesselList()) |vessel| {
        if (vessel.phase == .working) break vessel;
    } else return error.NoVesselWorking;
    const serial = working.serial;
    const kind = working.kind;
    fixture.page().choose(.{ .serial = serial });
    fixture.settle();
    try fixture.harness.click(manifest_parts.table_id.indexedChild("row", 0));
    try fixture.harness.click(manifest_parts.hold_id);
    fixture.step(1);

    fixture.harness.ui.release(fixture.harness.settledFrame(.inspections, window));
    const inspections = &fixture.harness.tour.screens.inspections;
    const held = inspections.captures().at(0);
    try testing.expectEqual(serial, held.container.serial);
    inspections.selected = 0;
    fixture.harness.pressKey(.d);
    fixture.step(1);
    try testing.expectEqual(@as(u32, 1), fixture.harness.tour.port_feed.model.damage_claims);

    fixture.harness.ui.release(fixture.harness.settledFrame(.vessels, window));
    const vessels = &fixture.harness.tour.screens.vessels;
    vessels.openLive(serial);
    vessels.tab = .history;
    fixture.settle();
    const listed = fixture.harness.frame(window);
    defer fixture.harness.ui.release(listed);
    const claimed: manifest_parts.Container = .{ .serial = serial, .index = held.container.index, .kind = kind };
    var said_bytes: [64]u8 = undefined;
    const said = try std.fmt.bufPrint(&said_bytes, "  damage claim raised on {f}", .{claimed});
    const listed_claim = for (listed.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, said)) break true;
    } else false;
    try testing.expect(listed_claim);
}

test "Space opens the loupe over the grid and Escape closes it, and Inspections audits clean in light and dark with it open" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.harness().pressKey(.space);
    try testing.expect(fixture.page().loupe_open);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness().frameToAudit(.inspections, theme);
        defer fixture.harness().ui.release(audited);
        try testing.expect(audited.rectOf(parts.loupe_id) != null);
        const tokens = &fixture.harness().tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .inspections, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    fixture.harness().pressKey(.escape);
    try testing.expect(!fixture.page().loupe_open);
}

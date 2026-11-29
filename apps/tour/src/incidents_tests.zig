const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");
const telemetry_tests = @import("telemetry_tests.zig");

const testing = std.testing;
const window = tests.default_window;
const port = tour.port;
const frames_per_tick = 20;

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const Page = @FieldType(manifests_tests.ScreensOf(kit), "incidents");
        const parts = Page.parts;

        harness: tests.Harness(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.harness.init();
            fixture.harness.ui.release(fixture.harness.settledFrame(.incidents, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.harness.deinit();
        }

        fn page(fixture: *Self) *Page {
            return &fixture.harness.tour.screens.incidents;
        }

        fn markerIndex(fixture: *Self, kind: parts.MarkerKind) usize {
            for (fixture.page().recording.markerList(), 0..) |marker, index| {
                if (marker.kind == kind) return index;
            }
            unreachable;
        }

        fn shows(fixture: *Self, prefix: []const u8) bool {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            for (shown.commands()) |command| {
                if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return true;
            }
            return false;
        }
    };
}

/// The tour's own model, stepped alone from the recorded scenario's start.
fn checksumOfTheToursModelAt(scenario: *const port.Scenario, tick: u32) !u64 {
    const model = try testing.allocator.create(tour.port_feed.Model);
    defer testing.allocator.destroy(model);
    model.init(scenario);
    while (model.tick < tick) model.step();
    return model.checksum();
}

test "Incidents replays Night gale's allision: at each marker, back and forth, the replay's checksum is the recording's and the tour's own model's" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    const recording = &fixture.page().recording;
    const incident = recording.incident.?;
    try testing.expectEqual(port.IncidentKind.allision, incident.kind);
    try testing.expectEqual(F.parts.recorded_vessel, incident.vessel);
    try testing.expectEqual(F.parts.MarkerKind.contact, recording.markerList()[recording.marker_count - 1].kind);
    try testing.expect(fixture.shows("Allision at B4 · 03:15:10 · MV Kestrel Ore"));

    const order = [_]F.parts.MarkerKind{ .tug_released, .cleared, .contact, .tugs_fast };
    for (order) |kind| {
        const index = fixture.markerIndex(kind);
        try fixture.harness.click(F.parts.markerId(index));
        const tick = recording.markerList()[index].tick;
        try testing.expectEqual(tick, fixture.page().replay.tick);
        try testing.expect(fixture.page().replayMatches());
        try testing.expectEqual(recording.ticks[tick].checksum, fixture.page().replay.checksum());
        try testing.expectEqual(try checksumOfTheToursModelAt(F.parts.recorded_scenario, tick), fixture.page().replay.checksum());
        try testing.expect(fixture.shows("Replay matches the recorded run"));
    }
    try testing.expectEqual(@as(u8, 2), recording.ticks[recording.markerOf(.tugs_fast).?.tick].tugs_fast);
    try testing.expectEqual(@as(u8, 1), recording.ticks[recording.markerOf(.tug_released).?.tick].tugs_fast);
}

test "What if: from before 03:08 two tugs kept fast bring Kestrel Ore alongside without contact, and one strikes the quay again" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    try fixture.harness.click(F.parts.markerId(fixture.markerIndex(.tugs_fast)));
    const from = page.playheadTick();
    try testing.expect(F.parts.instantOf(from) < page.recording.markerOf(.tug_released).?.at);
    try testing.expectEqual(@as(u8, 2), page.tugs_kept);

    try fixture.harness.click(F.parts.run_id);
    const kept_both = page.outcome.?;
    try testing.expectEqual(from, kept_both.from_tick);
    try testing.expectEqual(page.recording.ticks[from].checksum, kept_both.checksum_at_branch);
    try testing.expect(!kept_both.contact);
    try testing.expect(kept_both.alongside_at != null);
    try testing.expect(fixture.shows("From 03:04:00 with 2 tugs: alongside at"));

    try fixture.harness.click(F.parts.tugs_id.child("decrement"));
    try testing.expectEqual(@as(u8, 1), page.tugs_kept);
    try fixture.harness.click(F.parts.run_id);
    try testing.expect(page.outcome.?.contact);
    try testing.expect(fixture.shows("From 03:04:00 with 1 tugs: contact at"));

    try fixture.harness.click(F.parts.markerId(fixture.markerIndex(.cleared)));
    try fixture.harness.click(F.parts.tugs_id.child("increment"));
    page.runBranch(0, 2);
    try testing.expect(!page.outcome.?.contact);
    try testing.expectEqual(page.recording.ticks[0].checksum, page.outcome.?.checksum_at_branch);
}

test "Ctrl+Right and Ctrl+Left on the scrubber jump the replay between its markers" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    const recording = &page.recording;
    try fixture.harness.click(F.parts.timeline_id.child("track"));
    try testing.expect(fixture.harness.ui.focused(F.parts.timeline_id.child("track")));
    const start = page.playheadTick();
    try testing.expect(start > recording.markerOf(.cleared).?.tick and start < recording.markerOf(.tugs_fast).?.tick);

    const control: zui.Modifiers = .{ .control = true };
    fixture.harness.pressChord(.right, control);
    try testing.expectEqual(recording.markerOf(.tugs_fast).?.tick, page.playheadTick());
    try testing.expectEqual(page.playheadTick(), page.replay.tick);
    fixture.harness.pressChord(.right, control);
    try testing.expectEqual(recording.markerOf(.tug_released).?.tick, page.playheadTick());
    fixture.harness.pressChord(.right, control);
    try testing.expectEqual(recording.markerOf(.contact).?.tick, page.playheadTick());
    fixture.harness.pressChord(.left, control);
    fixture.harness.pressChord(.left, control);
    fixture.harness.pressChord(.left, control);
    try testing.expectEqual(recording.markerOf(.cleared).?.tick, page.playheadTick());
    try testing.expectEqual(page.playheadTick(), page.replay.tick);
    try testing.expect(page.replayMatches());
}

test "Play runs the replay on, asking for a frame only at each of its ticks, and stops at the recording's end" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    fixture.harness.tour.heartbeat = false;
    try fixture.harness.click(F.parts.play_id);
    try testing.expect(page.playing);
    const started = page.replay.tick;
    for (0..12) |_| try fixture.harness.followNextFrame();
    try testing.expect(page.replay.tick > started);
    try testing.expect(page.replay.tick <= started + 12);
    try testing.expect(page.replayMatches());
    while (page.playing) try fixture.harness.followNextFrame();
    try testing.expectEqual(@as(u32, F.parts.recording_ticks), page.replay.tick);
}

test "an allision in the live run is listed beside the recorded one, and opens its account" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    try testing.expect(fixture.shows("None yet."));
    const night_gale = for (port.scenarios.all, 0..) |scenario, index| {
        if (scenario == &port.scenarios.night_gale) break index;
    } else unreachable;
    fixture.harness.tour.restartPort(@intCast(night_gale));
    fixture.harness.ui.release(fixture.harness.frame(window));
    for (0..8) |_| {
        fixture.harness.frame_number += 40 * frames_per_tick;
        for (0..10) |_| fixture.harness.ui.release(fixture.harness.frame(window));
    }
    try testing.expectEqual(@as(u16, 1), fixture.harness.tour.port_snapshot.incident_count);
    try testing.expectEqual(@as(usize, 1), fixture.page().liveIncidents().len);
    try testing.expectEqual(port.IncidentKind.allision, fixture.page().liveIncidents()[0].kind);
    try testing.expect(fixture.shows("Allision at B4 · 03:15:10"));
    try fixture.harness.click(F.parts.incidentRowId(1));
    try testing.expectEqual(@as(usize, 1), fixture.page().selected);
    try testing.expect(fixture.shows("She closed the quay at"));
}

test "Incidents audits clean in light and dark, and draws in a few hundred layers at any window size" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.harness.click(Fixture(kit).parts.run_id);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness.frameToAudit(.incidents, theme);
        defer fixture.harness.ui.release(audited);
        const tokens = &fixture.harness.tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .incidents, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    for ([_][2]f32{ window, .{ 1100, 700 }, .{ 1920, 1080 }, .{ 2560, 1440 } }) |viewport| {
        const settled = fixture.harness.settledFrame(.incidents, viewport);
        defer fixture.harness.ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
        try testing.expect(telemetry_tests.layersStartedAtClips(settled) <= 256);
    }
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");
const telemetry_tests = @import("telemetry_tests.zig");

const testing = std.testing;
const window = tests.default_window;

fn HarbourMapOf(comptime kit: type) type {
    return @FieldType(manifests_tests.ScreensOf(kit), "harbour_map");
}

fn textStartingWith(frame: anytype, prefix: []const u8) ?[]const u8 {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return command.payload.text.content;
    }
    return null;
}

/// A frame whose `Diagnostics` the status bar shows from the next, as
/// `zui_app` hands them to the tour.
fn observedFrame(harness: anytype) *const @TypeOf(harness.ui).Frame {
    const frame = harness.frame(window);
    harness.tour.perf.diagnostics = frame.diagnostics;
    return frame;
}

/// Every part of the shell and of the map that a stress scenario must
/// leave whole.
fn expectTheShellAndTheMapWhole(frame: anytype, comptime kit: type) !void {
    const Map = HarbourMapOf(kit);
    for ([_]zui.Id{ tour.title_bar_id, tour.banner_id, tour.rail_id, tour.status_bar_id, tour.performance_readout_id, Map.map, Map.side_panel, Map.minimap, Map.fit }) |part| {
        try testing.expect(frame.rectOf(part) != null);
    }
}

test "a stress scenario past the limits keeps each frame within them, says on the map and in Diagnostics what it dropped, and recovers when its sliders go back" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const Map = HarbourMapOf(kit);
        var harness: tests.Harness(kit) = .{};
        try harness.init();
        defer harness.deinit();
        const before = harness.settledFrame(.harbour_map, window);
        try testing.expect(before.diagnostics.ok());
        const vessels_drawn_before = harness.tour.screens.harbour_map.counts.vessels_drawn;
        harness.ui.release(before);

        harness.tour.openSettings(.developer);
        harness.ui.release(harness.frame(window));
        try testing.expectEqual(tour.Screen.settings, harness.tour.current);
        for ([_]zui.Id{ .of("settings.stress.vessels"), .of("settings.stress.rings") }) |slider| {
            try harness.click(slider);
            harness.pressKey(.end);
        }
        const stress = harness.tour.settings.stress;
        try testing.expectEqual(@as(u32, kit.Stress.most_extra_vessels), stress.extra_vessels);
        try testing.expect(stress.range_rings > kit.Ui.limits.max_elements);
        try harness.click(.of("settings.stress.open_map"));
        try testing.expectEqual(tour.Screen.harbour_map, harness.tour.current);

        for (0..3) |_| harness.ui.release(harness.frame(window));
        const stressed = observedFrame(&harness);
        const map = &harness.tour.screens.harbour_map;
        try testing.expect(stressed.diagnostics.exceeded.contains(.max_elements));
        try testing.expect(stressed.elementCount() <= kit.Ui.limits.max_elements);
        try testing.expectEqual(@as(u32, Map.stress_targets_drawn_most), map.counts.stress_targets_drawn);
        try testing.expect(map.counts.stress_targets_over_the_limit > 0);
        try testing.expectEqual(vessels_drawn_before, map.counts.vessels_drawn);
        try expectTheShellAndTheMapWhole(stressed, kit);
        try testing.expect(textStartingWith(stressed, "showing 4,") != null);
        try testing.expect(std.mem.endsWith(u8, textStartingWith(stressed, "showing 4,").?, "vessels: display limit"));
        var rings_notice_buffer: [96]u8 = undefined;
        const dropped = stressed.diagnostics.needed.get(.max_elements) - kit.Ui.limits.max_elements;
        harness.ui.release(stressed);
        const reported = observedFrame(&harness);
        var kept_buffer: [16]u8 = undefined;
        var asked_buffer: [16]u8 = undefined;
        const expected = try std.fmt.bufPrint(&rings_notice_buffer, "showing {s} of {s} range rings: the frame's element limit, in Diagnostics", .{ groupedThousands(&kept_buffer, stress.range_rings - dropped), groupedThousands(&asked_buffer, stress.range_rings) });
        try testing.expect(textStartingWith(reported, expected) != null);
        try testing.expect(textStartingWith(reported, "Diagnostics: 1 problem") != null);
        try testing.expect(reported.rectOf(tour.diagnostics_warning_id) != null);
        harness.ui.release(reported);

        try harness.click(tour.diagnostics_warning_id);
        try testing.expect(harness.tour.performance_open);
        {
            const opened = harness.frame(window);
            defer harness.ui.release(opened);
            try testing.expect(opened.rectOf(tour.performance_panel_id.child("panel")) != null);
        }
        harness.tour.performance_open = false;

        harness.tour.openSettings(.developer);
        harness.ui.release(harness.frame(window));
        try harness.click(.of("settings.stress.reset"));
        try testing.expect(!harness.tour.settings.stress.active());
        harness.tour.show(.harbour_map);
        harness.ui.release(observedFrame(&harness));
        const recovered = observedFrame(&harness);
        defer harness.ui.release(recovered);
        try testing.expect(recovered.diagnostics.ok());
        try testing.expectEqual(@as(u32, 0), map.counts.stress_targets_drawn);
        try testing.expectEqual(vessels_drawn_before, map.counts.vessels_drawn);
        try testing.expect(recovered.rectOf(Map.stress_notice) == null);
        try testing.expect(recovered.rectOf(tour.diagnostics_warning_id) == null);
        try expectTheShellAndTheMapWhole(recovered, kit);
    }
}

fn groupedThousands(buffer: []u8, value: u32) []const u8 {
    if (value < 1000) return std.fmt.bufPrint(buffer, "{d}", .{value}) catch "";
    return std.fmt.bufPrint(buffer, "{d},{d:0>3}", .{ value / 1000, value % 1000 }) catch "";
}

test "the stress scenario's thousands of targets start no layer of their own, at any window size" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const calm = harness.settledFrame(.harbour_map, window);
    const calm_layers = telemetry_tests.layersStartedAtClips(calm);
    harness.ui.release(calm);
    harness.tour.settings.stress.extra_vessels = 6_000;
    for ([_][2]f32{ window, .{ 1100, 700 }, .{ 1920, 1080 }, .{ 2560, 1440 } }) |viewport| {
        const stressed = harness.settledFrame(.harbour_map, viewport);
        defer harness.ui.release(stressed);
        try testing.expect(stressed.diagnostics.ok());
        try testing.expect(telemetry_tests.layersStartedAtClips(stressed) <= calm_layers + 16);
    }
}

test "Settings › Developer audits clean in light and dark with a stress scenario on" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.screens.settings.section = .developer;
    harness.tour.settings.stress = .{ .extra_vessels = 2_000, .range_rings = 500 };
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        for ([_]tour.Screen{ .settings, .harbour_map }) |screen| {
            const audited = harness.frameToAudit(screen, theme);
            defer harness.ui.release(audited);
            try testing.expect(audited.diagnostics.ok());
            const tokens = &harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            for (findings.slice()) |finding| tests.printFinding(theme, screen, finding);
            finding_count += findings.slice().len + findings.dropped;
        }
    }
    try testing.expectEqual(0, finding_count);
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const telemetry_tests = @import("telemetry_tests.zig");

const testing = std.testing;
const window = tests.default_window;
const dashboard_watch_id: zui.Id = .of("dashboard.watch");
const watch_panel_id = tour.watch_id.child("panel");

/// Every text a frame shows but the watch's count of frames, which
/// changes with each frame by what it counts.
fn shownText(frame: anytype) u64 {
    var hasher = std.hash.Wyhash.init(0);
    for (frame.commands()) |command| {
        if (command.payload != .text) continue;
        const content = command.payload.text.content;
        if (std.mem.indexOf(u8, content, "in the last minute") != null) continue;
        hasher.update(content);
        hasher.update("|");
    }
    return hasher.final();
}

/// The frame a host that sleeps between frames runs next, as
/// `Harness.followNextFrame` does, for the caller to look at and release.
fn nextHostFrame(harness: anytype) !*const @TypeOf(harness.ui).Frame {
    switch (harness.ui.nextFrame(&harness.tour.sources)) {
        .immediately, .next_display_frame => {},
        .at => |deadline| harness.frame_number = @max(harness.frame_number, std.math.divCeil(u64, deadline.nanoseconds * 60, std.time.ns_per_s) catch unreachable) - 1,
        .on_event => return error.NoFrameAskedFor,
    }
    return harness.frame(window);
}

test "Watch on the Dashboard opens the watch pinned above the status bar, on every page, until Close" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        var harness: tests.Harness(kit) = .{};
        try harness.init();
        defer harness.deinit();
        harness.ui.release(harness.settledFrame(.dashboard, window));
        try harness.click(dashboard_watch_id);
        try testing.expect(harness.tour.watch_open);
        for (kit.offered_screens) |screen| {
            for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
                const shown = harness.settledFrame(screen, viewport);
                defer harness.ui.release(shown);
                try testing.expect(shown.diagnostics.ok());
                const panel = shown.rectOf(watch_panel_id).?;
                const status_bar = shown.rectOf(tour.status_bar_id).?;
                try testing.expect(panel.x >= 0 and panel.y >= 0 and panel.x + panel.width <= viewport[0] + 0.01);
                try testing.expect(panel.y + panel.height <= status_bar.y + 0.01);
                for (tour.watch_readout_ids) |readout_id| try testing.expect(shown.rectOf(readout_id) != null);
            }
        }
        harness.ui.release(harness.settledFrame(.dashboard, window));
        try harness.click(tour.rail_screens_id.indexedChild("item", kit.rail.rowOf(.schedule)));
        try testing.expectEqual(tour.Screen.schedule, harness.tour.current);
        try testing.expect(harness.tour.watch_open);
        try harness.click(tour.watch_close_id);
        try testing.expect(!harness.tour.watch_open);
        const closed = harness.frame(window);
        defer harness.ui.release(closed);
        try testing.expect(closed.rectOf(watch_panel_id) == null);
    }
}

// The frames step the model here, as they do where the Io has no
// concurrency: the frame at the deadline steps it, and the frame its wake
// asks for at once shows the change. A producer's wake shows it in one.
test "with the watch open the tour declares a frame only to show a value that changed, and Compare runs it as a game loop" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.tour.heartbeat = false;
    harness.ui.release(harness.settledFrame(.handbook, window));
    harness.tour.openWatch();
    for (0..120) |_| harness.ui.release(harness.frame(window));

    const settled = harness.frame(window);
    var before = shownText(settled);
    harness.ui.release(settled);
    const started_at = harness.frame_number;
    harness.tour.watch_frames = .{};
    const frames = 40;
    var stepping_frames: usize = 0;
    var stepped = false;
    for (0..frames) |_| {
        const shown = try nextHostFrame(&harness);
        defer harness.ui.release(shown);
        const now = shownText(shown);
        if (before == now) {
            try testing.expect(!stepped);
            try testing.expectEqual(zui.NextFrame.immediately, harness.ui.nextFrame(&harness.tour.sources));
            stepping_frames += 1;
            stepped = true;
        } else stepped = false;
        before = now;
    }
    try testing.expect(stepping_frames <= frames / 2);
    const seconds = @as(f64, @floatFromInt(harness.frame_number - started_at)) / 60;
    try testing.expect(seconds > frames / 2);
    try testing.expect(seconds < 60);
    try testing.expectEqual(@as(u32, frames), harness.tour.watch_frames.total());

    try harness.click(tour.watch_compare_id);
    try testing.expect(harness.tour.watch_compare);
    try testing.expectEqual(zui.NextFrame.next_display_frame, harness.ui.nextFrame(&harness.tour.sources));
    try harness.click(tour.watch_compare_id);
    for (0..60) |_| harness.ui.release(harness.frame(window));
    try testing.expect(harness.ui.nextFrame(&harness.tour.sources) != .next_display_frame);
}

test "the watch counts the frames of the last minute in its foot" {
    var frames: tour.FramesPerMinute = .{};
    for (0..12) |index| frames.count(@floatFromInt(index * 5));
    try testing.expectEqual(@as(u32, 12), frames.total());
    frames.count(75);
    try testing.expectEqual(@as(u32, 9), frames.total());
    frames.count(400);
    try testing.expectEqual(@as(u32, 1), frames.total());
}

test "the watch audits clean in light and dark, and draws in a few layers more than its page" {
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const calm = harness.settledFrame(.handbook, window);
    const calm_layers = telemetry_tests.layersStartedAtClips(calm);
    harness.ui.release(calm);
    harness.tour.openWatch();
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = harness.frameToAudit(.handbook, theme);
        defer harness.ui.release(audited);
        const tokens = &harness.tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .handbook, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    for ([_][2]f32{ window, .{ 1100, 700 }, .{ 1920, 1080 }, .{ 2560, 1440 } }) |viewport| {
        const settled = harness.settledFrame(.handbook, viewport);
        defer harness.ui.release(settled);
        try testing.expect(telemetry_tests.layersStartedAtClips(settled) <= calm_layers + 16);
    }
}

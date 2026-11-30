const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const telemetry_tests = @import("telemetry_tests.zig");

const testing = std.testing;
const window = tests.default_window;
/// Frames of the harness are a sixtieth of a second, and the port runs at
/// 30x, so this many frames are one tick of the model.
const frames_per_tick = 20;
const frames_per_hour = 7200;

fn PageOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), "dashboard");
}

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = PageOf(kit).parts;

        harness: tests.Harness(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.harness.init();
            fixture.harness.ui.release(fixture.harness.settledFrame(.dashboard, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.harness.deinit();
        }

        fn snapshot(fixture: *const Self) *const tour.port_feed.Snapshot {
            return fixture.harness.tour.port_snapshot;
        }

        fn page(fixture: *Self) *PageOf(kit) {
            return &fixture.harness.tour.screens.dashboard;
        }

        /// Steps the model `ticks` ticks, then settles the readouts, whose
        /// text holds a quarter of a second.
        fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * frames_per_tick;
            fixture.settle();
        }

        fn settle(fixture: *Self) void {
            for (0..30) |_| fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn planByHand(fixture: *Self) !void {
            var rules = fixture.snapshot().rules;
            rules.automatic_planning = false;
            try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(.{ .set_rules = rules }));
            fixture.step(1);
        }

        /// Files the berth request Aster Meridian's master files from the
        /// captain portal, and returns her serial.
        fn fileAsterMeridiansRequest(fixture: *Self) !u32 {
            const aster = for (fixture.snapshot().vesselList()) |vessel| {
                if (vessel.master_files_request) break vessel;
            } else return error.NoVesselFilesItsOwnRequest;
            try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(.{ .request_berth = .{ .vessel = aster.serial, .eta = aster.estimated_eta, .tugs = 2 } }));
            fixture.step(1);
            return aster.serial;
        }
    };
}

fn textContaining(frame: anytype, part: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.indexOf(u8, command.payload.text.content, part) != null) return true;
    }
    return false;
}

/// The texts drawn inside `element_id`, joined by spaces.
fn textsInside(frame: anytype, element_id: zui.Id, buffer: []u8) ![]const u8 {
    const rect = frame.rectOf(element_id) orelse return error.NotPlaced;
    var written: std.Io.Writer = .fixed(buffer);
    for (frame.commands()) |command| {
        if (command.payload != .text) continue;
        const middle: [2]f32 = .{ command.bounds.x + command.bounds.width / 2, command.bounds.y + command.bounds.height / 2 };
        if (!rect.contains(middle)) continue;
        try written.print("{s} ", .{command.payload.text.content});
    }
    return written.buffered();
}

fn expectTextInside(frame: anytype, element_id: zui.Id, comptime format: []const u8, arguments: anytype) !void {
    var expected_bytes: [64]u8 = undefined;
    const expected = try std.fmt.bufPrint(&expected_bytes, format, arguments);
    var inside_bytes: [512]u8 = undefined;
    const inside = try textsInside(frame, element_id, &inside_bytes);
    if (std.mem.indexOf(u8, inside, expected) == null) {
        std.debug.print("expected \"{s}\" inside, found \"{s}\"\n", .{ expected, inside });
        return error.TextNotFound;
    }
}

test "the Dashboard's tiles and berths say what the snapshot says, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.step(3 * 360);
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        try testing.expect(shown.diagnostics.ok());
        const snapshot = fixture.snapshot();

        var in_port: u32 = 0;
        var waiting: u32 = 0;
        for (snapshot.vesselList()) |vessel| {
            if (vessel.phase == .berthing or vessel.phase == .working or vessel.phase == .departing) in_port += 1;
            if (vessel.motion == .anchored or vessel.motion == .waiting_for_pilot or vessel.motion == .waiting_for_water) waiting += 1;
        }
        var taken: u32 = 0;
        for (snapshot.berths) |berth| taken += @intFromBool(berth.occupant != 0);
        try testing.expect(in_port != 0);
        try expectTextInside(shown, parts.kpiValueId(.in_port), "{d}", .{in_port});
        try expectTextInside(shown, parts.kpiValueId(.waiting), "{d}", .{waiting});
        try expectTextInside(shown, parts.kpiValueId(.berth_use), "{d}", .{taken * 100 / tour.port.berth_count});
        try expectTextInside(shown, parts.kpiValueId(.grid), "{d}", .{snapshot.grid.load_kilowatts * 100 / snapshot.rules.grid_soft_cap_kilowatts});
        try testing.expect(fixture.page().history.count >= 2);

        for (snapshot.berths, 0..) |berth, index| {
            try expectTextInside(shown, parts.berthRowId(index), "{s}", .{tour.port.berth_plans[index].name});
            if (snapshot.vesselBySerial(berth.occupant)) |vessel| {
                try expectTextInside(shown, parts.berthRowId(index), "{f}", .{vessel.name});
            } else try expectTextInside(shown, parts.berthRowId(index), "free", .{});
        }
    }
}

test "a berth's row opens her vessel in the Harbour page's side panel" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const berth_index = for (fixture.snapshot().berths, 0..) |berth, index| {
        if (berth.occupant != 0) break index;
    } else return error.NoBerthTaken;
    const occupant = fixture.snapshot().berths[berth_index].occupant;
    try fixture.harness.click(parts.berthRowId(berth_index));
    try testing.expectEqual(tour.Screen.harbour_map, fixture.harness.tour.current);
    const map = &fixture.harness.tour.screens.harbour_map;
    try testing.expectEqual(@as(u8, 1), map.selection.count);
    try testing.expectEqual(occupant, map.selection.serials[0]);
    const shown = fixture.harness.frame(window);
    defer fixture.harness.ui.release(shown);
    var name_bytes: [48]u8 = undefined;
    try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&name_bytes, "MV {f}", .{fixture.snapshot().vesselBySerial(occupant).?.name})));
}

test "Needs you lists a berth request waiting, and its action opens the Schedule at her card" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand();
        {
            const before = fixture.harness.frame(window);
            defer fixture.harness.ui.release(before);
            try testing.expect(before.rectOf(parts.open_requests_id) == null);
        }
        const aster = try fixture.fileAsterMeridiansRequest();
        {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            try expectTextInside(shown, parts.needs_id, "1 berth request waiting", .{});
            try testing.expect(textContaining(shown, "things need you"));
        }
        try fixture.harness.click(parts.open_requests_id);
        try testing.expectEqual(tour.Screen.schedule, fixture.harness.tour.current);
        fixture.settle();
        const Schedule = @FieldType(@FieldType(tour.Tour(kit), "screens"), "schedule");
        try testing.expect(fixture.harness.ui.focused(Schedule.parts.cardId(aster)));
    }
}

test "a vessel reporting a delay shows in Needs you, whose View opens her page on Vessels" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const delayed = for (fixture.snapshot().vesselList()) |vessel| {
        if (vessel.motion == .at_sea) break vessel;
    } else return error.NoVesselAtSea;
    try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(.{ .report_delay = .{ .vessel = delayed.serial, .seconds = 2 * 3600 } }));
    fixture.step(180);
    const late = fixture.snapshot().vesselBySerial(delayed.serial).?.minutesLate();
    try testing.expect(late >= 60);
    {
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        try expectTextInside(shown, parts.needs_id, "min behind", .{});
    }
    try fixture.harness.click(parts.open_late_vessel_id);
    try testing.expectEqual(tour.Screen.vessels, fixture.harness.tour.current);
    const Vessels = @FieldType(@FieldType(tour.Tour(kit), "screens"), "vessels");
    try testing.expectEqual(@as(?u64, Vessels.parts.liveKey(delayed.serial)), fixture.harness.tour.screens.vessels.open_key);
}

test "the activity feed shows a phase change once it happens, newest first, and the berths keep their place as it grows" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand();
        const placed = fixture.harness.frame(window);
        const berths = placed.rectOf(parts.berths_id).?;
        const activity = placed.rectOf(parts.activity_list_id).?;
        fixture.harness.ui.release(placed);
        const kept = fixture.page().activity_count;

        const aster = try fixture.fileAsterMeridiansRequest();
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        const newest = fixture.page().activityAt(0).?;
        try testing.expectEqual(tour.port.EventKind.request_filed, newest.kind);
        try testing.expect(fixture.page().activity_count > kept);
        var line_bytes: [64]u8 = undefined;
        try expectTextInside(shown, parts.activity_list_id, "{s}", .{try std.fmt.bufPrint(&line_bytes, "{f} filed a berth request", .{fixture.snapshot().vesselBySerial(aster).?.name})});
        try testing.expectEqual(berths, shown.rectOf(parts.berths_id).?);
        try testing.expectEqual(activity, shown.rectOf(parts.activity_list_id).?);
    }
}

test "the feed keeps what happened while another page was shown" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand();
    fixture.harness.ui.release(fixture.harness.settledFrame(.settings, window));
    _ = try fixture.fileAsterMeridiansRequest();
    try testing.expectEqual(tour.port.EventKind.request_filed, fixture.page().activityAt(0).?.kind);
}

test "the Dashboard idles: a host following its frame requests declares a frame or so a port minute" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.harness.tour.heartbeat = false;
        fixture.settle();
        const port_minutes = 10;
        const seconds_of_tour = port_minutes * 60 / 30;
        const ends_at = fixture.harness.frame_number + seconds_of_tour * 60;
        var frames: u32 = 0;
        while (fixture.harness.frame_number < ends_at) {
            switch (fixture.harness.ui.nextFrame(&fixture.harness.tour.sources)) {
                .immediately, .next_display_frame => {},
                .on_event => return error.NoFrameAskedFor,
                .at => |instant| {
                    const frame_at = std.math.divCeil(u64, instant.nanoseconds * 60, std.time.ns_per_s) catch unreachable;
                    fixture.harness.frame_number = @max(fixture.harness.frame_number, frame_at - 1);
                },
            }
            fixture.harness.ui.release(fixture.harness.frame(window));
            frames += 1;
        }
        try testing.expect(frames <= port_minutes * 3);
    }
}

test "Export shift report runs a task with a progress bar, then keeps the report for Copy in a toast" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.harness.click(parts.export_id);
    {
        const running = fixture.harness.frame(window);
        defer fixture.harness.ui.release(running);
        try testing.expect(running.rectOf(parts.export_progress_id) != null);
    }
    for (0..120) |_| fixture.harness.ui.release(fixture.harness.frame(window));
    const done = fixture.harness.frame(window);
    defer fixture.harness.ui.release(done);
    try testing.expect(done.rectOf(parts.export_progress_id) == null);
    try testing.expect(tests.textOf(done, "Copy"));
    const report = fixture.page().report();
    try testing.expect(std.mem.startsWith(u8, report, "Berthline shift report, Spring tides"));
    try testing.expect(std.mem.indexOf(u8, report, "B1 ") != null);
    try testing.expect(done.diagnostics.ok());
}

test "the Dashboard draws in a few hundred layers at any window size once its trends have filled" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    for (0..6 * 6) |_| fixture.step(60);
    try testing.expectEqual(@as(usize, 36), fixture.page().history.count);
    const most_layers = 512;
    for ([_][2]f32{ .{ 1100, 700 }, window, .{ 1920, 1080 }, .{ 2560, 1440 } }) |viewport| {
        const settled = fixture.harness.settledFrame(.dashboard, viewport);
        defer fixture.harness.ui.release(settled);
        const layers = telemetry_tests.layersStartedAtClips(settled);
        try testing.expect(layers <= most_layers);
    }
}

test "the Dashboard declares within its limits and fits beneath the shell, in pixels and in cells, and audits clean in light and dark" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand();
        _ = try fixture.fileAsterMeridiansRequest();
        fixture.step(2 * 360);
        for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
            const settled = fixture.harness.settledFrame(.dashboard, viewport);
            defer fixture.harness.ui.release(settled);
            try testing.expect(settled.diagnostics.ok());
            try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[1]);
            if (viewport[0] == window[0]) {
                try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[0]);
                try testing.expectEqual(@as(u32, 0), tests.Harness(kit).textPastStage(settled));
            }
        }
    }
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand();
    _ = try fixture.fileAsterMeridiansRequest();
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness.frameToAudit(.dashboard, theme);
        defer fixture.harness.ui.release(audited);
        const tokens = &fixture.harness.tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .dashboard, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
}

const std = @import("std");
const zui = @import("zui");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
/// A tenth of the tour's second: three seconds of the port's at 30×, so
/// four frames step it at least a tick.
const frame_interval_ns = std.time.ns_per_s / 10;
const most_under_keel_clearance = "3";
const no_water_for_her = "No tide in the next two days gives her the water she needs.";

/// The tour as `zui_testing.Driver` runs it, with the loaders a host runs
/// after each frame, so the port steps on the frames.
fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const Tour = tour.Tour(kit);
        const Frame = kit.Ui.Frame;
        const schedule_parts = ScreenOf(kit, "schedule").parts;

        driven: tests.Driven(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.driven.init();
            fixture.driven.tour.port_feed.stepOnFrames();
            fixture.driven.driver.frame_interval_ns = frame_interval_ns;
            _ = try fixture.frame();
        }

        fn deinit(fixture: *Self) void {
            fixture.driven.deinit();
        }

        fn app(fixture: *Self) *Tour {
            return fixture.driven.tour;
        }

        fn snapshot(fixture: *Self) *const tour.port_feed.Snapshot {
            return fixture.app().port_snapshot;
        }

        fn loaded(fixture: *Self, ended: *const Frame) *const Frame {
            fixture.app().afterFrame(&fixture.driven.ui);
            return ended;
        }

        fn frame(fixture: *Self) !*const Frame {
            return fixture.loaded(try fixture.driven.driver.frame(fixture.app(), Tour.declare, &.{}));
        }

        /// Frames enough for the port to take what was sent and step a
        /// tick, then the frame that shows it.
        fn settle(fixture: *Self) !*const Frame {
            for (0..8) |_| _ = try fixture.frame();
            return fixture.frame();
        }

        fn show(fixture: *Self, screen: tour.Screen) !*const Frame {
            fixture.app().show(screen);
            return fixture.settle();
        }

        fn submit(fixture: *Self, command: tour.port.Command) !void {
            try testing.expect(fixture.app().port_feed.viewOf(fixture.snapshot(), 0).submit(command));
            _ = try fixture.settle();
        }

        fn vesselNamed(fixture: *Self, first: u8, second: u8) !*const tour.port.Vessel {
            for (fixture.snapshot().vesselList()) |*vessel| {
                if (vessel.name.first == first and vessel.name.second == second) return vessel;
            }
            return error.NoSuchVessel;
        }

        /// What each page that plans by the tide shows of it.
        const TideShown = struct { hollis_bay_window: bool, any_card_without_window: bool, safe_band_closed: bool, portal_without_window: bool };

        fn tideShown(fixture: *Self, hollis_bay: u32) !TideShown {
            fixture.app().settings.profile.role = .harbourmaster;
            const schedule = try fixture.show(.schedule);
            const hollis_bay_window = schedule.rectOf(schedule_parts.cardId(hollis_bay).child("window")) != null;
            const any_card_without_window = tests.textOf(schedule, "no tide window");
            const map = try fixture.show(.harbour_map);
            const safe_band_closed = tests.textOf(map, "closed");
            fixture.app().settings.profile.role = .captain;
            const portal = try fixture.show(.request_berth);
            const portal_without_window = tests.textOf(portal, no_water_for_her);
            try testing.expect(portal.diagnostics.ok());
            fixture.app().settings.profile.role = .harbourmaster;
            _ = try fixture.settle();
            return .{ .hollis_bay_window = hollis_bay_window, .any_card_without_window = any_card_without_window, .safe_band_closed = safe_band_closed, .portal_without_window = portal_without_window };
        }
    };
}

fn ScreenOf(comptime kit: type, comptime name: []const u8) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), name);
}

fn textStartingWith(frame: anytype, prefix: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return true;
    }
    return false;
}

test "raising the under-keel clearance in Settings › Port rules withdraws tide windows in the Schedule, the Harbour map and the captain portal, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        var rules = fixture.snapshot().rules;
        rules.automatic_planning = false;
        try fixture.submit(.{ .set_rules = rules });
        const hollis_bay = (try fixture.vesselNamed(1, 1)).serial;
        try fixture.submit(.{ .queue = .{ .vessel = hollis_bay, .berth = 1 } });
        try testing.expectEqual(tour.port.Phase.queued, fixture.snapshot().vesselBySerial(hollis_bay).?.phase);

        const before = try fixture.tideShown(hollis_bay);
        try testing.expect(before.hollis_bay_window and !before.any_card_without_window);
        try testing.expect(!before.safe_band_closed);
        try testing.expect(!before.portal_without_window);

        fixture.app().openSettings(.port_rules);
        _ = try fixture.settle();
        const clearance = tour.settings_rules_id.child("under_keel_clearance");
        _ = fixture.loaded(try fixture.driven.driver.focus(fixture.app(), @TypeOf(fixture).Tour.declare, clearance));
        _ = fixture.loaded(try fixture.driven.driver.typeText(fixture.app(), @TypeOf(fixture).Tour.declare, most_under_keel_clearance));
        const applied = try fixture.settle();
        try testing.expectEqual(@as(u16, 30), fixture.snapshot().rules.under_keel_clearance_decimetres);
        try testing.expect(!fixture.snapshot().rules.automatic_planning);
        try testing.expect(tests.textOf(applied, "Applied: under-keel clearance 3.0 m, 1 tide window withdrawn."));

        const after = try fixture.tideShown(hollis_bay);
        try testing.expect(!after.hollis_bay_window and after.any_card_without_window);
        try testing.expect(after.safe_band_closed);
        try testing.expect(after.portal_without_window);

        const telemetry = try fixture.show(.telemetry);
        try testing.expect(textStartingWith(telemetry, "rules       UKC 3.0 m"));
    }
}

test "Restart scenario in Settings › Simulation runs the port again the same, under the weather and traffic chosen" {
    const kit = tests.KitFor(tests.FakeRenderer(true, .pixel_grid));
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try testing.expect(fixture.app().port_feed.setConditions(.{ .weather_severity_percent = 150, .traffic_percent = 200 }));
    fixture.app().openSettings(.simulation);
    _ = try fixture.settle();

    var checksums: [2]u64 = undefined;
    for (&checksums) |*checksum| {
        _ = fixture.loaded(try fixture.driven.driver.click(fixture.app(), @TypeOf(fixture).Tour.declare, tour.settings_restart_banner_id.child("action")));
        fixture.app().port_feed.setSpeed(.paused);
        _ = try fixture.settle();
        try testing.expectEqual(tour.port.scenarios.spring_tides.starts_at, fixture.snapshot().now);
        try testing.expectEqual(@as(u16, 150), fixture.snapshot().conditions.weather_severity_percent);
        fixture.app().port_feed.setSpeed(.one_twenty);
        for (0..60) |_| _ = try fixture.frame();
        fixture.app().port_feed.setSpeed(.paused);
        _ = try fixture.settle();
        checksum.* = fixture.app().port_feed.model.checksum();
    }
    try testing.expectEqual(checksums[0], checksums[1]);

    const plain = try testing.allocator.create(tour.port_feed.Model);
    defer testing.allocator.destroy(plain);
    plain.init(&tour.port.scenarios.spring_tides);
    plain.advance(fixture.app().port_feed.model.now - tour.port.scenarios.spring_tides.starts_at);
    try testing.expect(plain.checksum() != checksums[0]);
}

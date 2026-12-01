const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");
const manifests_tests = @import("manifests_tests.zig");

const testing = std.testing;
const window = tests.default_window;
const port = tour.port;
const ticks_per_hour = 360;

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const Page = @FieldType(manifests_tests.ScreensOf(kit), "telemetry");
        const parts = Page.parts;

        tour_fixture: manifests_tests.Fixture(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.tour_fixture.init();
            fixture.harness().ui.release(fixture.harness().settledFrame(.telemetry, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.tour_fixture.deinit();
        }

        fn harness(fixture: *Self) *tests.Harness(kit) {
            return &fixture.tour_fixture.harness;
        }

        fn page(fixture: *Self) *Page {
            return &fixture.harness().tour.screens.telemetry;
        }

        fn snapshot(fixture: *Self) *const tour.port_feed.Snapshot {
            return fixture.tour_fixture.snapshot();
        }

        fn feed(fixture: *Self) *tour.port_feed.PortFeed {
            return &fixture.harness().tour.port_feed;
        }

        fn published(fixture: *Self, source: port.TelemetrySource) u32 {
            return fixture.feed().source_counts.getPtrConst(source).published.load(.monotonic);
        }

        fn droppedInAll(fixture: *Self) u32 {
            var dropped: u32 = 0;
            for (&fixture.feed().source_counts.values) |*counts| dropped += counts.dropped.load(.monotonic);
            return dropped;
        }

        /// The kept lines the page shows that begin with `prefix`.
        fn shownLinesStartingWith(fixture: *Self, prefix: []const u8) usize {
            var count: usize = 0;
            for (0..fixture.page().matchCount()) |index| count += @intFromBool(std.mem.startsWith(u8, fixture.page().matchAt(index).text(), prefix));
            return count;
        }
    };
}

fn textStartingWith(frame: anytype, prefix: []const u8) ?[]const u8 {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, prefix)) return command.payload.text.content;
    }
    return null;
}

/// What the quay draws with no crane working: its base and the reefers cooling.
fn loadWithoutCranes(snapshot: *const tour.port_feed.Snapshot) u32 {
    var load: u32 = port.base_kilowatts;
    for (snapshot.reefers) |stack| {
        if (stack.cooling) load += @as(u32, stack.units) * port.reefer_kilowatts_per_unit;
    }
    return load;
}

/// The serials of the vessels a crane is working, and what each has discharged.
const CraneWork = struct {
    serials: [port.crane_count]u32 = @splat(0),
    discharged: [port.crane_count]u32 = @splat(0),

    fn of(snapshot: *const tour.port_feed.Snapshot) CraneWork {
        var work: CraneWork = .{};
        for (snapshot.crane_berths, 0..) |berth, crane| {
            const vessel = snapshot.vesselBySerial(snapshot.berths[berth].occupant) orelse continue;
            if (vessel.phase != .working or vessel.discharged >= vessel.released) continue;
            work.serials[crane] = vessel.serial;
            work.discharged[crane] = vessel.discharged;
        }
        return work;
    }

    fn any(work: CraneWork) bool {
        for (work.serials) |serial| if (serial != 0) return true;
        return false;
    }
};

test "Telemetry shows each feed's readings as lines from its own producer, and a feed's chip off hides its lines and stops its producer" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const F = Fixture(kit);
        var fixture: F = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.tour_fixture.step(ticks_per_hour);
        try testing.expect(fixture.page().matchCount() > 100);
        try testing.expect(fixture.shownLinesStartingWith("ais ") > 0);
        try testing.expect(fixture.shownLinesStartingWith("grid ") > 0);
        try testing.expect(fixture.shownLinesStartingWith("tide.gauge ") > 0);
        try testing.expectEqual(tour.port_feed.TelemetrySources.initFull(), fixture.feed().sources_demanded);
        {
            const shown = fixture.harness().frame(window);
            defer fixture.harness().ui.release(shown);
            try testing.expect(shown.diagnostics.ok());
            try testing.expect(textStartingWith(shown, "ais ") != null);
            try testing.expect(shown.rectOf(F.parts.grid_chart_id) != null);
        }

        try fixture.harness().click(F.parts.feedChipId(.ais));
        try testing.expect(!fixture.page().shown_feeds.get(.ais));
        fixture.tour_fixture.step(1);
        try testing.expect(!fixture.feed().sources_demanded.contains(.ais));
        try testing.expectEqual(@as(usize, 0), fixture.shownLinesStartingWith("ais "));
        const ais_published = fixture.published(.ais);
        const grid_published = fixture.published(.grid);
        fixture.tour_fixture.step(60);
        try testing.expectEqual(ais_published, fixture.published(.ais));
        try testing.expect(fixture.published(.grid) > grid_published);

        try fixture.harness().click(F.parts.feedChipId(.ais));
        fixture.tour_fixture.step(60);
        try testing.expect(fixture.published(.ais) > ais_published);
        try testing.expect(fixture.shownLinesStartingWith("ais ") > 0);
    }
}

test "Pause crane shift on Telemetry lowers the grid's load, stalls discharge and quiets the crane feed, and Resume starts them again" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.tour_fixture.step(6);
    var hours: usize = 0;
    while (!CraneWork.of(fixture.snapshot()).any() and hours < 24) : (hours += 1) fixture.tour_fixture.step(ticks_per_hour);
    const working = CraneWork.of(fixture.snapshot());
    try testing.expect(working.any());
    try testing.expect(fixture.snapshot().grid.load_kilowatts > loadWithoutCranes(fixture.snapshot()));

    try fixture.harness().click(F.parts.pause_cranes_id);
    fixture.tour_fixture.step(1);
    try testing.expect(fixture.snapshot().crane_shift_paused);
    const paused = CraneWork.of(fixture.snapshot());
    const crane_lines = fixture.shownLinesStartingWith("crane.Q");
    fixture.tour_fixture.step(30);
    try testing.expectEqual(loadWithoutCranes(fixture.snapshot()), fixture.snapshot().grid.load_kilowatts);
    for (paused.serials, paused.discharged) |serial, discharged| {
        if (serial == 0) continue;
        try testing.expectEqual(discharged, fixture.snapshot().vesselBySerial(serial).?.discharged);
    }
    try testing.expectEqual(crane_lines, fixture.shownLinesStartingWith("crane.Q"));
    try testing.expect(fixture.shownLinesStartingWith("cranes      shift paused") > 0);
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(tests.textOf(shown, "Resume crane shift"));
    }

    try fixture.harness().click(F.parts.pause_cranes_id);
    fixture.tour_fixture.step(30);
    try testing.expect(!fixture.snapshot().crane_shift_paused);
    try testing.expect(fixture.shownLinesStartingWith("crane.Q") > crane_lines);
}

test "a burst past the stream's capacity is refused and counted, and the status line says how many lines it dropped" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    for (0..12) |_| fixture.tour_fixture.step(ticks_per_hour / 12);
    try testing.expectEqual(@as(u32, 0), fixture.droppedInAll());
    try testing.expectEqual(@as(u32, 0), fixture.page().drops.total());

    const most_ticks_seconds = tour.port_feed.most_ticks_per_catch_up * port.tick_seconds / 30;
    _ = fixture.feed().advanceBy(most_ticks_seconds * std.time.ns_per_s);
    const dropped = fixture.droppedInAll();
    try testing.expect(dropped > 0);

    const swapped = fixture.harness().frame(window);
    try testing.expect(swapped.diagnostics.refused_publishes >= dropped);
    fixture.harness().ui.release(swapped);
    const shown = fixture.harness().frame(window);
    defer fixture.harness().ui.release(shown);
    try testing.expectEqual(dropped, fixture.page().drops.total());
    try testing.expect(shown.rectOf(F.parts.drops_id) != null);
    var count_buffer: [16]u8 = undefined;
    var notice_buffer: [64]u8 = undefined;
    const feed_name = F.parts.feedName(&fixture.harness().tour.messages, fixture.page().drops.loudest());
    const notice = try std.fmt.bufPrint(&notice_buffer, "dropped {s} lines during the {s} burst", .{ F.parts.groupedThousands(&count_buffer, dropped), feed_name });
    try testing.expect(textStartingWith(shown, notice) != null);
    try testing.expect(fixture.page().matchCount() >= tour.port_feed.telemetry_stream_capacity);
}

test "Pause holds the log while lines arrive, and Jump to latest follows it again" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.tour_fixture.step(ticks_per_hour);
    try testing.expect(fixture.page().following);
    try fixture.harness().click(F.parts.follow_id);
    try testing.expect(!fixture.page().following);
    const held_offset = fixture.harness().ui.scrollOffset(F.parts.list_id)[1];
    fixture.tour_fixture.step(30);
    try testing.expect(fixture.page().arrived_while_held > 0);
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(textStartingWith(shown, "Held: ") != null);
        try testing.expect(shown.rectOf(F.parts.jump_id) != null);
    }
    try testing.expect(fixture.harness().ui.scrollOffset(F.parts.list_id)[1] <= held_offset);
    try fixture.harness().click(F.parts.jump_id);
    try testing.expect(fixture.page().following);
    const following = fixture.harness().frame(window);
    defer fixture.harness().ui.release(following);
    try testing.expect(tests.textOf(following, "Following the newest line"));
}

test "Restore reefers puts them before the cranes, and the grid cap's stepper changes the port's soft cap" {
    const kit = tests.KitFor(tests.renderers[0]);
    const F = Fixture(kit);
    var fixture: F = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.harness().click(F.parts.reefers_first_id);
    fixture.tour_fixture.step(1);
    try testing.expect(fixture.snapshot().grid.reefers_first);
    try testing.expect(fixture.shownLinesStartingWith("reefers     restored") > 0);
    {
        const shown = fixture.harness().frame(window);
        defer fixture.harness().ui.release(shown);
        try testing.expect(tests.textOf(shown, "Defer reefers again"));
    }
    const cap = fixture.snapshot().rules.grid_soft_cap_kilowatts;
    try fixture.harness().click(F.parts.grid_cap_id.child("increment"));
    fixture.tour_fixture.step(1);
    try testing.expectEqual(cap + F.parts.grid_cap_step_kilowatts, fixture.snapshot().rules.grid_soft_cap_kilowatts);
    try testing.expect(fixture.shownLinesStartingWith("rules       UKC") > 0);
}

test "Telemetry audits clean in light and dark, and fits the default window and a small one" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.tour_fixture.step(ticks_per_hour);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness().frameToAudit(.telemetry, theme);
        defer fixture.harness().ui.release(audited);
        const tokens = &fixture.harness().tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .telemetry, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
        const settled = fixture.harness().settledFrame(.telemetry, viewport);
        defer fixture.harness().ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
        try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[1]);
        if (viewport[0] == window[0]) try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[0]);
    }
}

/// The layers a renderer that starts one at each clip after drawing, as
/// the sokol renderer does, draws `frame` in.
pub fn layersStartedAtClips(frame: anytype) usize {
    var layers: usize = 1;
    var drawn = false;
    for (frame.commands()) |command| switch (command.payload) {
        .clip_begin, .clip_end => if (drawn) {
            layers += 1;
            drawn = false;
        },
        else => drawn = true,
    };
    return layers;
}

test "Telemetry draws in a few hundred layers at any window size, its sparklines and chart as wide in every window" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    for (0..12) |_| fixture.tour_fixture.step(30);
    const most_layers = 512;
    var layers_in_the_default_window: usize = 0;
    for ([_][2]f32{ window, .{ 1100, 700 }, .{ 1920, 1080 }, .{ 2560, 1440 } }) |viewport| {
        const settled = fixture.harness().settledFrame(.telemetry, viewport);
        defer fixture.harness().ui.release(settled);
        const layers = layersStartedAtClips(settled);
        try testing.expect(layers <= most_layers);
        if (viewport[0] == window[0]) layers_in_the_default_window = layers else try testing.expect(layers <= layers_in_the_default_window + 8);
    }
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
const frames_per_tick = 20;
const ticks_per_hour = 360;

pub fn ScreensOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(tour.Tour(kit), "screens");
}

/// The tour on Manifests, stepping the port model on its frames.
pub fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        pub const parts = @FieldType(ScreensOf(kit), "manifests").parts;
        pub const schedule_parts = @FieldType(ScreensOf(kit), "schedule").parts;

        harness: tests.Harness(kit) = .{},

        pub fn init(fixture: *Self) !void {
            try fixture.harness.init();
            fixture.harness.ui.release(fixture.harness.settledFrame(.manifests, window));
        }

        pub fn deinit(fixture: *Self) void {
            fixture.harness.deinit();
        }

        pub fn snapshot(fixture: *const Self) *const tour.port_feed.Snapshot {
            return fixture.harness.tour.port_snapshot;
        }

        pub fn page(fixture: *Self) *@FieldType(ScreensOf(kit), "manifests") {
            return &fixture.harness.tour.screens.manifests;
        }

        pub fn vessel(fixture: *const Self, serial: u32) ?*const tour.port.Vessel {
            return fixture.snapshot().vesselBySerial(serial);
        }

        pub fn submit(fixture: *Self, command: tour.port.Command) !void {
            try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(command));
        }

        pub fn settle(fixture: *Self) void {
            for (0..30) |_| fixture.harness.ui.release(fixture.harness.frame(window));
        }

        pub fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * frames_per_tick;
            fixture.settle();
        }

        /// Steps an hour at a time until `done` holds of the vessel, or
        /// fails after `most_hours`.
        pub fn stepUntil(fixture: *Self, serial: u32, most_hours: usize, comptime done: fn (?*const tour.port.Vessel) bool) !void {
            for (0..most_hours) |_| {
                if (done(fixture.vessel(serial))) return;
                fixture.step(ticks_per_hour);
            }
            if (!done(fixture.vessel(serial))) return error.NotReachedInTime;
        }

        pub fn dischargedOnTheSchedule(fixture: *Self, serial: u32) !f64 {
            const shown = fixture.harness.settledFrame(.schedule, window);
            defer fixture.harness.ui.release(shown);
            const progress_id = schedule_parts.cardId(serial).child("progress");
            for (shown.semantics()) |node| {
                if (node.id == progress_id.hash) return node.value.range.value;
            }
            return error.CardNotShown;
        }
    };
}

fn working(vessel: ?*const tour.port.Vessel) bool {
    return if (vessel) |known| known.phase == .working else false;
}

test "a manifest's containers carry ISO 6346 check digits, its TEU are counted without walking it, and a big ship's runs to a million rows" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    try testing.expectEqual(@as(u8, 3), parts.checkDigitOf("CSQU", 305438));
    for (0..200) |index| {
        const container: parts.Container = .{ .serial = 7, .index = @intCast(index) };
        try testing.expectEqual(container.checkDigit(), parts.checkDigitOf(container.owner(), container.serialNumber()));
        var id_bytes: [24]u8 = undefined;
        const id = try std.fmt.bufPrint(&id_bytes, "{f}", .{container});
        try testing.expectEqual(@as(usize, 13), id.len);
        try testing.expect(std.ascii.isUpper(id[0]) and id[3] == 'U' and id[4] == ' ' and id[11] == ' ');
    }
    inline for (.{ .container, .reefer }) |kind| {
        var walked: u64 = 0;
        for (0..1234) |index| walked += (parts.Container{ .serial = 3, .index = @intCast(index), .kind = kind }).size().teu();
        try testing.expectEqual(walked, parts.teuOf(kind, 1234));
    }

    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    var biggest: ?*const tour.port.Vessel = null;
    for (fixture.snapshot().vesselList()) |*vessel| {
        if (biggest == null or vessel.moves > biggest.?.moves) biggest = vessel;
    }
    try testing.expect(parts.containerCount(biggest.?) >= 1_000_000);
}

test "the holds tree lists each vessel in port, the table declares only the rows in view, and a row's papers show in the property grid" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        var in_port: usize = 0;
        for (fixture.snapshot().vesselList()) |vessel| in_port += @intFromBool(vessel.phase == .working);
        try testing.expect(in_port >= 3);
        const scope = fixture.page().chosenScope(fixture.snapshot()).?;
        const vessel = fixture.vessel(scope.serial).?;
        try testing.expect(parts.containerCount(vessel) >= 300_000);
        {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            try testing.expect(shown.diagnostics.ok());
            try testing.expect(shown.elementCount() < 2000);
            try testing.expect(shown.rectOf(parts.holds_id) != null);
            try testing.expect(shown.rectOf(parts.table_id.indexedChild("row", 0)) != null);
            try testing.expect(shown.rectOf(parts.table_id.indexedChild("row", 200)) == null);
            var name_bytes: [40]u8 = undefined;
            try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&name_bytes, "{f}", .{vessel.name})));
        }

        try fixture.harness.click(parts.table_id.indexedChild("row", 8));
        try testing.expectEqual(@as(usize, 1), fixture.page().selected.len);
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        try testing.expect(shown.rectOf(parts.properties_id) != null);
        const container: parts.Container = .{ .serial = vessel.serial, .index = 8, .kind = vessel.kind };
        var id_bytes: [24]u8 = undefined;
        try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&id_bytes, "{f}", .{container})));
        try testing.expect(tests.textOf(shown, if (container.size().isReefer()) "Set point, °C" else "Hazmat class"));
        try testing.expect(tests.textOf(shown, "Customs"));
    }
}

test "releasing a vessel's containers for discharge in Manifests moves her Schedule card's progress" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        var rules = fixture.snapshot().rules;
        rules.automatic_planning = false;
        try fixture.submit(.{ .set_rules = rules });
        fixture.step(1);
        const queued = for (fixture.snapshot().vesselList()) |vessel| {
            if (vessel.phase == .queued) break vessel;
        } else return error.NoVesselQueued;
        try fixture.submit(.{ .clear_to_approach = .{ .vessel = queued.serial, .tugs = fixture.snapshot().minimumTugsNow(queued.length_metres) } });
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.cleared, fixture.vessel(queued.serial).?.phase);
        try fixture.stepUntil(queued.serial, 24, working);
        try testing.expectEqual(@as(u32, 0), fixture.vessel(queued.serial).?.released);
        fixture.step(ticks_per_hour);
        try testing.expectEqual(@as(u32, 0), fixture.vessel(queued.serial).?.discharged);
        try testing.expectEqual(@as(f64, 0), try fixture.dischargedOnTheSchedule(queued.serial));

        fixture.harness.ui.release(fixture.harness.settledFrame(.manifests, window));
        fixture.page().choose(.{ .serial = queued.serial });
        fixture.settle();
        try testing.expectEqual(fixture.vessel(queued.serial).?.moves, fixture.page().movesToRelease(fixture.page().chosenScope(fixture.snapshot()), fixture.vessel(queued.serial)));
        try fixture.harness.click(parts.release_id);
        fixture.step(1);
        const released = fixture.vessel(queued.serial).?;
        try testing.expectEqual(released.moves, released.released);
        fixture.step(ticks_per_hour);
        const discharging = fixture.vessel(queued.serial).?;
        try testing.expect(discharging.discharged > 0);
        const progress = try fixture.dischargedOnTheSchedule(queued.serial);
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(discharging.discharged)) / @as(f64, @floatFromInt(discharging.moves)), progress, 0.01);
        try testing.expect(progress > 0);
    }
}

test "a reefer's set point changed in its papers reaches its stack in the port, and the papers show the port's" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const scope = fixture.page().chosenScope(fixture.snapshot()).?;
    const vessel = fixture.vessel(scope.serial).?;
    const container: parts.Container = .{ .serial = vessel.serial, .index = 8, .kind = vessel.kind };
    const stack = container.reeferStack() orelse return error.NotAReefer;
    try fixture.harness.click(parts.table_id.indexedChild("row", 8));
    const before = fixture.snapshot().reefers[stack].set_point_decidegrees;
    try testing.expectEqual(@as(i8, @intCast(@divTrunc(before, 10))), fixture.page().reefer_papers.set_point);
    try fixture.harness.click(parts.properties_id.child("set_point"));
    const sent = fixture.page().reefer_papers.set_point;
    try testing.expect(@as(i16, sent) * 10 != before);
    fixture.step(1);
    try testing.expectEqual(@as(i16, sent) * 10, fixture.snapshot().reefers[stack].set_point_decidegrees);
    try testing.expect(fixture.page().sent_set_point == null);
    try testing.expectEqual(sent, fixture.page().reefer_papers.set_point);
}

test "Customs hold holds the selected containers in the port and the ledger, and their rows say so" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const scope = fixture.page().chosenScope(fixture.snapshot()).?;
    try fixture.harness.click(parts.table_id.indexedChild("row", 2));
    try fixture.harness.click(parts.hold_id);
    fixture.step(1);
    try testing.expectEqual(@as(u16, 1), fixture.vessel(scope.serial).?.customs_holds);
    const ledger = &fixture.page().ledger;
    try testing.expectEqual(@as(u16, 1), ledger.heldOf(scope.serial));
    try testing.expectEqual(parts.Inspection.awaiting, ledger.entries[0].inspection);
    try testing.expectEqual(@as(u32, 2), ledger.entries[0].index);
    const shown = fixture.harness.frame(window);
    defer fixture.harness.ui.release(shown);
    try testing.expect(tests.textOf(shown, "On hold"));
}

test "the toolbar spills its last items into More as the window narrows" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    {
        const wide = fixture.harness.settledFrame(.manifests, window);
        defer fixture.harness.ui.release(wide);
        for ([_]zui.Id{ parts.import_id, parts.release_id, parts.hold_id, parts.weigh_id, parts.seal_id, parts.commands_id }) |item| try testing.expect(wide.rectOf(item) != null);
    }
    const narrow = fixture.harness.settledFrame(.manifests, .{ 900, 700 });
    defer fixture.harness.ui.release(narrow);
    try testing.expect(narrow.diagnostics.ok());
    try testing.expect(narrow.rectOf(parts.import_id) != null);
    try testing.expect(narrow.rectOf(parts.commands_id) == null);
    try testing.expect(tests.textOf(narrow, "More"));
}

test "a manifest dropped on Import is parsed in a task with progress and lists the next vessel inbound" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const listed_before = fixture.page().vessel_node_count;
    try fixture.harness.click(parts.import_id);
    try testing.expect(fixture.page().import_open);
    const placed = fixture.harness.frame(window);
    const zone = placed.rectOf(parts.drop_id) orelse return error.NoDropZone;
    fixture.harness.ui.release(placed);
    const at: zui.Instant = .fromNanoseconds(fixture.harness.frame_number * std.time.ns_per_s / 60);
    fixture.harness.ui.release(fixture.harness.frameWith(window, &.{.{ .files_dropped = .{ .position = .{ zone.x + zone.width / 2, zone.y + zone.height / 2 }, .path_list = "/var/tmp/pre-arrival.csv\x00", .at = at } }}));
    for (0..3) |_| fixture.harness.ui.release(fixture.harness.frame(window));
    {
        const parsing = fixture.harness.frame(window);
        defer fixture.harness.ui.release(parsing);
        try testing.expect(tests.textOf(parsing, "Parsing pre-arrival.csv"));
    }
    fixture.harness.frame_number += 120;
    fixture.settle();
    try testing.expect(!fixture.page().import_open);
    try testing.expectEqual(listed_before + 1, fixture.page().vessel_node_count);
    const listed = fixture.harness.frame(window);
    defer fixture.harness.ui.release(listed);
    var found_inbound = false;
    for (listed.commands()) |command| {
        if (command.payload == .text and std.mem.endsWith(u8, command.payload.text.content, " (inbound)")) found_inbound = true;
    }
    try testing.expect(found_inbound);
}

test "Manifests audits clean in light and dark with a container's papers open, beside the table and beneath it" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.harness.click(parts.table_id.indexedChild("row", 8));
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const audited = fixture.harness.frameToAudit(.manifests, theme);
        defer fixture.harness.ui.release(audited);
        const tokens = &fixture.harness.tour.appearance.tokens;
        const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
        for (findings.slice()) |finding| tests.printFinding(theme, .manifests, finding);
        finding_count += findings.slice().len + findings.dropped;
    }
    try testing.expectEqual(0, finding_count);
    for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
        const settled = fixture.harness.settledFrame(.manifests, viewport);
        defer fixture.harness.ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
        try testing.expect(settled.rectOf(parts.properties_id) != null);
        try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[1]);
        try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[0]);
    }
}

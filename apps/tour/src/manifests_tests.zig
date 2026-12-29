const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
const ticks_per_hour = 360;
const most_sort_waits = 20_000;
const sort_wait_milliseconds = 1;

pub fn ScreensOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(tour.Tour(kit), "screens");
}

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

        const Rows = parts.ContainerRows;

        fn rows(fixture: *Self) Rows {
            const chosen = fixture.page().chosenScope(fixture.snapshot()).?;
            return fixture.page().containerRows(&fixture.harness.tour.messages, chosen, fixture.vessel(chosen.serial).?);
        }

        fn chooseBiggestVessel(fixture: *Self) void {
            var biggest = &fixture.snapshot().vesselList()[0];
            for (fixture.snapshot().vesselList()) |*vessel_listed| {
                if (vessel_listed.moves > biggest.moves) biggest = vessel_listed;
            }
            const page_shown = fixture.page();
            page_shown.imported[0] = biggest.serial;
            page_shown.imported_count = 1;
            page_shown.choose(.{ .serial = biggest.serial });
            fixture.settle();
        }

        fn sortByTitle(fixture: *Self, column: parts.Column) !void {
            try fixture.harness.click(parts.table_id.indexedChild("column", @intFromEnum(column)));
        }

        fn awaitSort(fixture: *Self) !void {
            for (0..most_sort_waits) |_| {
                fixture.harness.ui.release(fixture.harness.frame(window));
                if (!fixture.page().text_sort.isWaiting()) return;
                try std.Io.sleep(testing.io, .fromMilliseconds(sort_wait_milliseconds), .awake);
            }
            return error.SortNeverLanded;
        }

        fn expectRowsInOrderOfTheirText(fixture: *Self, direction: std.math.Order) !void {
            const sorted = fixture.rows();
            try testing.expect(sorted.count() > 1);
            var before_bytes: parts.CellText = undefined;
            var after_bytes: parts.CellText = undefined;
            var before = sorted.row(0).idText(&before_bytes);
            for (1..sorted.count()) |index| {
                const after = sorted.row(index).idText(&after_bytes);
                const order = std.mem.order(u8, before, after);
                if (order != .eq and order != direction) {
                    std.debug.print("row {d}: {s} comes before {s}\n", .{ index, before, after });
                    return error.RowsOutOfOrder;
                }
                @memcpy(before_bytes[0..after.len], after);
                before = before_bytes[0..after.len];
            }
        }

        fn expectEveryLineOnce(fixture: *Self) !void {
            const sorted = fixture.rows();
            var seen: std.DynamicBitSetUnmanaged = try .initEmpty(testing.allocator, sorted.count());
            defer seen.deinit(testing.allocator);
            for (0..sorted.count()) |index| seen.set(sorted.row(index).container.index - sorted.lines.first);
            try testing.expectEqual(sorted.count(), seen.count());
        }

        pub fn submit(fixture: *Self, command: tour.port.Command) !void {
            try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(command));
        }

        pub fn settle(fixture: *Self) void {
            for (0..30) |_| fixture.harness.ui.release(fixture.harness.frame(window));
        }

        pub fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * tests.frames_per_model_tick;
            fixture.settle();
        }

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
    fixture.harness.ui.release(fixture.harness.frameWith(window, &.{.{ .data_dropped = .{ .position = .{ zone.x + zone.width / 2, zone.y + zone.height / 2 }, .items = "\x00/var/tmp/pre-arrival.csv\x00", .at = at } }}));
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

test "a container's text key orders as its text does" {
    const parts = Fixture(tests.KitFor(tests.renderers[0])).parts;
    const TextAndKey = struct {
        bytes: [13]u8,
        key: u64,

        fn before(_: void, left: @This(), right: @This()) bool {
            return left.key < right.key;
        }
    };
    var pairs: [6000]TextAndKey = undefined;
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    for (&pairs, 0..) |*pair, index| {
        if (index % 2 == 0) {
            const container: parts.Container = .{ .serial = random.uintLessThan(u32, 50), .index = random.uintLessThan(u32, parts.sorted_rows_capacity) };
            _ = try std.fmt.bufPrint(&pair.bytes, "{f}", .{container});
            pair.key = container.textKey();
        } else {
            var line: parts.ImportedLine = undefined;
            for (&line.owner) |*letter| letter.* = 'A' + random.uintLessThan(u8, 3) * 12;
            line.serial_number = random.uintLessThan(u32, 40) * 25_641;
            line.check_digit = parts.checkDigitOf(&line.owner, line.serial_number);
            _ = try std.fmt.bufPrint(&pair.bytes, "{f}", .{line});
            pair.key = line.textKey();
        }
    }
    std.mem.sort(TextAndKey, &pairs, {}, TextAndKey.before);
    for (pairs[0 .. pairs.len - 1], pairs[1..]) |left, right| {
        try testing.expectEqual(std.math.order(left.key, right.key), std.mem.order(u8, &left.bytes, &right.bytes));
    }
}

test "every vessel's manifest fits the memory reserved for its sort" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    for (0..24 * 7) |_| {
        for (fixture.snapshot().vesselList()) |*vessel| try testing.expect(parts.containerCount(vessel) <= parts.sorted_rows_capacity);
        fixture.harness.frame_number += ticks_per_hour * tests.frames_per_model_tick;
        fixture.harness.ui.release(fixture.harness.frame(window));
    }
}

test "the containers open in their loading order, and sort by the ID shown, both ways, in a hold, a bay and an imported manifest" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    const serial = page.chosenScope(fixture.snapshot()).?.serial;
    for (0..100) |index| try testing.expectEqual(@as(u32, @intCast(index)), fixture.rows().row(index).container.index);
    try testing.expectEqual(@as(?usize, @intFromEnum(parts.Column.order)), page.sort.column);

    const scopes = [_]parts.Scope{ .{ .serial = serial, .hold = 1 }, .{ .serial = serial, .hold = 3, .bay = 2 }, .{ .serial = serial, .hold = 0, .bay = 0 } };
    for (scopes, 0..) |scope, step| {
        page.sort = .{ .column = @intFromEnum(parts.Column.order) };
        page.choose(scope);
        fixture.harness.ui.release(fixture.harness.frame(window));
        const imports = step == scopes.len - 1;
        if (imports) {
            for (page.imported_lines.lines[0..100], 0..) |*line, index| {
                var text_bytes: [64]u8 = undefined;
                const owner = [4]u8{ 'Z' - @as(u8, @intCast(index % 26)), 'A', 'Q', 'U' };
                const number: u32 = @intCast(index * 7919 % 1_000_000);
                line.* = parts.ImportedLine.parse(try std.fmt.bufPrint(&text_bytes, "{s} {d:0>6} {d},40HC,24.5,Machinery", .{ &owner, number, parts.checkDigitOf(&owner, number) })).?;
            }
            page.imported_lines.count = 100;
            page.imported_lines.serial = serial;
            page.import_revision += 1;
        }
        try fixture.sortByTitle(.id);
        try fixture.awaitSort();
        try fixture.expectRowsInOrderOfTheirText(.lt);
        try fixture.expectEveryLineOnce();
        if (imports) {
            const first = fixture.rows().row(0);
            try testing.expect(first.imported != null);
        }
        {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            var id_bytes: parts.CellText = undefined;
            try testing.expect(tests.textOf(shown, fixture.rows().row(0).idText(&id_bytes)));
            try testing.expect(shown.diagnostics.ok());
        }
        try fixture.sortByTitle(.id);
        try testing.expect(page.sort.descending);
        try testing.expect(!page.text_sort.isWaiting());
        try fixture.expectRowsInOrderOfTheirText(.gt);
        try fixture.sortByTitle(.order);
        try testing.expectEqual(fixture.rows().lines.first, fixture.rows().row(0).container.index);
        try fixture.sortByTitle(.order);
        const last = fixture.rows().lines.first + fixture.rows().lines.count - 1;
        try testing.expectEqual(last, fixture.rows().row(0).container.index);
    }
}

test "the chosen containers stay chosen through a change of sort, and the keyboard goes on from its place in the table" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    try fixture.harness.click(parts.table_id.indexedChild("row", 5));
    const chosen = fixture.rows().row(5).container;
    _ = page.selected.insert(fixture.rows().row(9).container.key());
    const keys_before = page.selected.keys()[0..2].*;

    try fixture.sortByTitle(.id);
    try fixture.awaitSort();
    try testing.expect(fixture.rows().row(5).container.index != chosen.index);
    try testing.expectEqualSlices(u64, &keys_before, page.selected.keys());
    try fixture.sortByTitle(.id);
    try testing.expectEqualSlices(u64, &keys_before, page.selected.keys());
    {
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        var id_bytes: [24]u8 = undefined;
        try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&id_bytes, "{f}", .{chosen})));
    }

    fixture.harness.ui.requestFocus(parts.table_id.child("body"));
    fixture.harness.ui.release(fixture.harness.frame(window));
    fixture.harness.pressKey(.down);
    try testing.expectEqualSlices(u64, &.{fixture.rows().row(6).container.key()}, page.selected.keys());
}

test "a million rows sort while frames go on in the earlier order, which changes at once" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.chooseBiggestVessel();
    try testing.expect(fixture.rows().count() >= 1_000_000);
    const page = fixture.page();
    const reserved = page.text_sort.memory;

    try fixture.sortByTitle(.id);
    var frames_while_sorting: usize = 0;
    while (page.text_sort.isWaiting()) : (frames_while_sorting += 1) {
        if (frames_while_sorting == most_sort_waits) return error.SortNeverLanded;
        const earlier = fixture.rows();
        if (!page.text_sort.isWaiting()) break;
        for ([_]usize{ 0, 1, 500_000 }) |index| try testing.expectEqual(@as(u32, @intCast(index)), earlier.row(index).container.index);
        fixture.harness.ui.release(fixture.harness.frame(window));
        try std.Io.sleep(testing.io, .fromMilliseconds(sort_wait_milliseconds), .awake);
    }
    try testing.expect(frames_while_sorting > 1);
    try fixture.expectRowsInOrderOfTheirText(.lt);
    try testing.expectEqual(reserved, page.text_sort.memory);
}

test "a million rows sort a step a frame where the Io has no task for them" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.chooseBiggestVessel();
    fixture.harness.tour.io = .failing;
    defer fixture.harness.tour.io = testing.io;
    try fixture.sortByTitle(.id);
    var frames_while_sorting: usize = 0;
    while (fixture.page().text_sort.isWaiting()) : (frames_while_sorting += 1) {
        try testing.expect(frames_while_sorting < 100);
        const earlier = fixture.rows();
        if (!fixture.page().text_sort.isWaiting()) break;
        try testing.expectEqual(@as(u32, 0), earlier.row(0).container.index);
        fixture.harness.ui.release(fixture.harness.frame(window));
    }
    try testing.expect(frames_while_sorting > 30);
    try fixture.expectRowsInOrderOfTheirText(.lt);
}

test "a sort of a manifest no longer shown is dropped for the one shown" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const page = fixture.page();
    const port_vessel = page.chosenScope(fixture.snapshot()).?.serial;
    fixture.chooseBiggestVessel();
    try fixture.sortByTitle(.id);
    try testing.expect(page.text_sort.isWaiting());
    page.choose(.{ .serial = port_vessel, .hold = 2 });
    try fixture.awaitSort();
    try testing.expectEqual(port_vessel, page.text_sort.landed_for.?.serial);
    try fixture.expectRowsInOrderOfTheirText(.lt);
}

test "the containers' table stands clear of the divider beside the holds at every scale and in both directions" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const second_pane = zui.Id.of("manifests.panes").child("second");
    for (zui_testing.reference_scales) |scale| for (std.enums.values(zui.ReadingDirection)) |direction| {
        fixture.harness.scale = scale;
        fixture.harness.tour.settings.layout_direction = direction;
        const shown = fixture.harness.settledFrame(.manifests, window);
        defer fixture.harness.ui.release(shown);
        const pane = shown.rectOf(second_pane).?;
        const table = shown.rectOf(parts.table_id).?;
        const gap = if (direction == .left_to_right) table.x - pane.x else pane.x + pane.width - table.x - table.width;
        const device_pixel = 1 / scale;
        try testing.expectApproxEqAbs(fixture.harness.tour.appearance.tokens.space(.m), gap, device_pixel);
    };
}

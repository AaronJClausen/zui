const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;

fn PageOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), "vessels");
}

fn Fixture(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = PageOf(kit).parts;

        harness: tests.Harness(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.harness.init();
            fixture.harness.ui.release(fixture.harness.settledFrame(.vessels, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.harness.deinit();
        }

        fn snapshot(fixture: *const Self) *const tour.port_feed.Snapshot {
            return fixture.harness.tour.port_snapshot;
        }

        fn page(fixture: *Self) *PageOf(kit) {
            return &fixture.harness.tour.screens.vessels;
        }

        fn rows(fixture: *Self) @TypeOf(fixture.page().shownRows(fixture.snapshot(), .{}, &fixture.harness.tour.messages)) {
            return fixture.page().shownRows(fixture.snapshot(), .{}, &fixture.harness.tour.messages);
        }

        fn settle(fixture: *Self) void {
            for (0..30) |_| fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * tests.frames_per_model_tick;
            fixture.settle();
        }
    };
}

fn textContaining(frame: anytype, part: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.indexOf(u8, command.payload.text.content, part) != null) return true;
    }
    return false;
}

test "the register lists the port's vessels and the region's, made row by row with IMO numbers, and sorts by a column's title" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        const vessel_count = fixture.snapshot().vessel_count;
        try testing.expectEqual(parts.register_size + vessel_count, fixture.rows().count());
        for (0..vessel_count) |index| try testing.expect(fixture.rows().row(index).isLive());
        for (0..fixture.rows().count()) |index| try testing.expect(parts.isImoNumber(fixture.rows().row(index).imo));

        try fixture.harness.click(parts.table_id.indexedChild("column", @intFromEnum(parts.Column.imo)));
        try testing.expectEqual(@as(?usize, @intFromEnum(parts.Column.imo)), fixture.page().sort.column);
        fixture.settle();
        var previous: u32 = 0;
        for (0..fixture.rows().count()) |index| {
            const imo = fixture.rows().row(index).imo;
            try testing.expect(imo >= previous);
            previous = imo;
        }
        try fixture.harness.click(parts.table_id.indexedChild("column", @intFromEnum(parts.Column.imo)));
        try testing.expect(fixture.page().sort.descending);
        fixture.settle();
        try testing.expect(fixture.rows().row(0).imo >= fixture.rows().row(fixture.rows().count() - 1).imo);
        const shown = fixture.harness.frame(window);
        defer fixture.harness.ui.release(shown);
        var imo_bytes: [12]u8 = undefined;
        try testing.expect(tests.textOf(shown, try std.fmt.bufPrint(&imo_bytes, "{d}", .{fixture.rows().row(0).imo})));
        try testing.expect(shown.diagnostics.ok());
    }
}

test "a column of numbers, names or types sorts the register by the text it shows, and Status keeps equal texts together, both ways" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    for ([_]bool{ false, true }) |descending| for ([_]parts.Column{ .name, .imo, .length, .draft, .kind, .status }) |column| {
        fixture.page().sort = .{ .column = @intFromEnum(column), .descending = descending };
        fixture.harness.ui.release(fixture.harness.frame(window));
        const rows = fixture.rows();
        const direction: std.math.Order = if (descending) .gt else .lt;
        var runs: usize = 1;
        for (1..rows.count()) |index| {
            const before = rows.row(index - 1);
            const after = rows.row(index);
            const order: std.math.Order = switch (column) {
                .name => name: {
                    var name_bytes: [2][40]u8 = undefined;
                    break :name std.mem.order(u8, try std.fmt.bufPrint(&name_bytes[0], "{f}", .{before.name}), try std.fmt.bufPrint(&name_bytes[1], "{f}", .{after.name}));
                },
                .imo => std.math.order(before.imo, after.imo),
                .length => std.math.order(before.length_metres, after.length_metres),
                .draft => std.math.order(before.draft_decimetres, after.draft_decimetres),
                .kind => kind: {
                    var kind_bytes: [2][128]u8 = undefined;
                    break :kind std.mem.order(u8, before.kindText(&kind_bytes[0]), after.kindText(&kind_bytes[1]));
                },
                .status => {
                    runs += @intFromBool(before.status != after.status);
                    continue;
                },
                .eta, .late => unreachable,
            };
            try testing.expect(order == .eq or order == direction);
        }
        try testing.expect(runs <= @typeInfo(@TypeOf(rows.row(0).status)).@"enum".fields.len);
    };
}

test "the filter chips and the search keep only the vessels they name" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = Fixture(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.step(360);

    try fixture.harness.click(parts.filterId(.in_port));
    try testing.expect(fixture.page().filters.get(.in_port));
    fixture.settle();
    var in_port: usize = 0;
    for (fixture.snapshot().vesselList()) |vessel| in_port += @intFromBool(vessel.phase == .berthing or vessel.phase == .working or vessel.phase == .departing);
    try testing.expect(in_port != 0);
    try testing.expectEqual(in_port, fixture.rows().count());
    for (0..fixture.rows().count()) |index| try testing.expect(fixture.rows().row(index).isLive());

    try fixture.harness.click(parts.filterId(.in_port));
    try fixture.harness.click(parts.filterId(.hazmat));
    fixture.settle();
    try testing.expect(fixture.rows().count() > 100 and fixture.rows().count() < parts.register_size / 4);
    for (0..fixture.rows().count()) |index| try testing.expect(fixture.rows().row(index).hazmat);
    try fixture.harness.click(parts.filterId(.hazmat));

    fixture.page().query.set("kestrel");
    fixture.settle();
    try testing.expect(fixture.rows().count() > 100);
    for (0..fixture.rows().count()) |index| {
        var name_bytes: [40]u8 = undefined;
        const row = fixture.rows().row(index);
        const name = try std.fmt.bufPrint(&name_bytes, "{f}", .{row.name});
        try testing.expect(std.mem.startsWith(u8, name, "Kestrel") or row.operator == 4);
    }
    const shown = fixture.harness.frame(window);
    defer fixture.harness.ui.release(shown);
    try testing.expect(textContaining(shown, "in the regional AIS register"));
}

test "a vessel opened from the register shows her page, whose Δ and Voyage say the model's minutes late, and the crumbs lead back" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.step(2 * 360);
        const vessel = for (fixture.snapshot().vesselList(), 0..) |vessel, index| {
            if (vessel.phase.isPlanned() and vessel.minutesLate() != 0) break .{ vessel, index };
        } else return error.NoVesselLate;
        const late = vessel[0].minutesLate();
        const row = fixture.rows().row(vessel[1]);
        try testing.expectEqual(vessel[0].serial, row.serial);
        try testing.expectEqual(late, row.minutes_late);
        {
            const listed = fixture.harness.frame(window);
            defer fixture.harness.ui.release(listed);
            var delta_bytes: [12]u8 = undefined;
            try testing.expect(tests.textOf(listed, try std.fmt.bufPrint(&delta_bytes, "{s}{d}m", .{ if (late < 0) "-" else "+", @abs(late) })));
        }

        try fixture.harness.click(parts.table_id.indexedChild("row", vessel[1]));
        try testing.expectEqual(@as(usize, 1), fixture.page().selection.len);
        try fixture.harness.click(parts.open_id);
        try testing.expectEqual(@as(?u64, row.key), fixture.page().open_key);
        fixture.settle();
        const opened = fixture.harness.frame(window);
        var name_bytes: [40]u8 = undefined;
        try testing.expect(tests.textOf(opened, try std.fmt.bufPrint(&name_bytes, "{f}", .{row.name})));
        var late_bytes: [12]u8 = undefined;
        try testing.expect(tests.textOf(opened, try std.fmt.bufPrint(&late_bytes, "{d}", .{fixture.snapshot().vesselBySerial(row.serial).?.minutesLate()})));
        try testing.expect(opened.rectOf(parts.late_id) != null);
        try testing.expect(opened.diagnostics.ok());
        fixture.harness.ui.release(opened);

        try fixture.harness.click(parts.crumbs_id.indexedChild("crumb", 0));
        if (fixture.page().open_key != null) {
            fixture.page().open_key = null;
            return error.CrumbsDidNotLeadBack;
        }
    }
}

test "each of a vessel's tabs declares within its limits and fits, Papers load behind skeletons, and History lists her events" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        const working = for (fixture.snapshot().vesselList()) |vessel| {
            if (vessel.phase == .working) break vessel;
        } else return error.NoVesselWorking;
        fixture.page().openLive(working.serial);
        fixture.step(360);
        inline for (.{ .voyage, .ship_link, .papers, .history }) |tab| {
            fixture.page().tab = tab;
            for ([_][2]f32{ window, .{ 1100, 700 } }) |viewport| {
                const settled = fixture.harness.settledFrame(.vessels, viewport);
                defer fixture.harness.ui.release(settled);
                try testing.expect(settled.diagnostics.ok());
                try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[1]);
                if (viewport[0] == window[0]) try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(settled)[0]);
            }
        }

        const other = for (fixture.snapshot().vesselList()) |vessel| {
            if (vessel.serial != working.serial) break vessel;
        } else return error.NoOtherVessel;
        fixture.page().openLive(other.serial);
        fixture.page().tab = .papers;
        {
            const loading = fixture.harness.frame(window);
            defer fixture.harness.ui.release(loading);
            try testing.expect(loading.rectOf(parts.crew_id.child("loading")) != null);
        }
        fixture.settle();
        fixture.settle();
        {
            const loaded = fixture.harness.frame(window);
            defer fixture.harness.ui.release(loaded);
            try testing.expect(loaded.rectOf(parts.crew_id.child("loading")) == null);
            try testing.expect(textContaining(loaded, "aboard"));
            try testing.expect(textContaining(loaded, "moves over"));
        }

        var history_rules = fixture.snapshot().rules;
        history_rules.automatic_planning = false;
        try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(.{ .set_rules = history_rules }));
        fixture.step(1);
        const aster = for (fixture.snapshot().vesselList()) |vessel| {
            if (vessel.master_files_request) break vessel;
        } else return error.NoVesselFilesItsOwnRequest;
        try testing.expect(fixture.harness.tour.port_feed.viewOf(fixture.snapshot(), 0).submit(.{ .request_berth = .{ .vessel = aster.serial, .eta = aster.estimated_eta, .tugs = 2 } }));
        fixture.step(1);
        fixture.page().openLive(aster.serial);
        fixture.page().tab = .history;
        fixture.settle();
        const listed = fixture.harness.frame(window);
        defer fixture.harness.ui.release(listed);
        try testing.expect(textContaining(listed, "filed a berth request"));
    }
}

test "a vessel's page audits clean in light and dark, on each tab" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    const working = for (fixture.snapshot().vesselList()) |vessel| {
        if (vessel.phase == .working) break vessel;
    } else return error.NoVesselWorking;
    fixture.page().openLive(working.serial);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    inline for (.{ .voyage, .ship_link, .papers, .history }) |tab| {
        fixture.page().tab = tab;
        for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
            const audited = fixture.harness.frameToAudit(.vessels, theme);
            defer fixture.harness.ui.release(audited);
            const tokens = &fixture.harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            for (findings.slice()) |finding| tests.printFinding(theme, .vessels, finding);
            finding_count += findings.slice().len + findings.dropped;
        }
    }
    try testing.expectEqual(0, finding_count);
}

test "Preview as the master sees it shows her port dues statement in six views of one state, which fit and audit clean in light and dark, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = Fixture(kit).parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        fixture.page().openLive(fixture.snapshot().vesselList()[0].serial);
        fixture.page().tab = .papers;
        fixture.settle();
        try fixture.harness.click(parts.master_preview_id);
        try testing.expect(fixture.page().master_preview);
        fixture.settle();
        {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            for (0..parts.dues.view_count) |index| try testing.expect(shown.rectOf(parts.dues.viewId(index)) != null);
            try testing.expect(textContaining(shown, "Port dues"));
            try testing.expectEqual(@as(f32, 0), tests.Harness(kit).stageOverflow(shown)[1]);
            try testing.expect(shown.diagnostics.ok());
        }

        fixture.harness.ui.requestFocus(parts.dues.settleId(0));
        fixture.harness.ui.release(fixture.harness.frame(window));
        fixture.harness.pressKey(.enter);
        try testing.expect(fixture.page().dues.settled);
        {
            const settled = fixture.harness.frame(window);
            defer fixture.harness.ui.release(settled);
            var settled_views: usize = 0;
            for (settled.commands()) |command| {
                if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, "Settled")) settled_views += 1;
            }
            try testing.expectEqual(parts.dues.view_count, settled_views);
        }

        const room = try testing.allocator.alloc(zui_design.Finding, 256);
        defer testing.allocator.free(room);
        var finding_count: usize = 0;
        for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
            const audited = fixture.harness.frameToAudit(.vessels, theme);
            defer fixture.harness.ui.release(audited);
            try testing.expect(fixture.page().master_preview);
            try testing.expect(audited.diagnostics.ok());
            const tokens = &fixture.harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            for (findings.slice()) |finding| tests.printFinding(theme, .vessels, finding);
            finding_count += findings.slice().len + findings.dropped;
        }
        try testing.expectEqual(0, finding_count);

        try fixture.harness.click(parts.master_preview_id);
        try testing.expect(!fixture.page().master_preview);
    }
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

fn Pages(comptime Renderer: type) type {
    const kit = tests.KitFor(Renderer);
    return struct {
        const Self = @This();
        const Harness = tests.Harness(kit);

        harness: Harness = .{},
        tag: []const u8 = "",
        desktop: tests.Desktop = .hidden,
        findings: [256]zui_design.Finding = undefined,

        fn init(pages: *Self, tag: []const u8, desktop: tests.Desktop) !void {
            try pages.harness.init();
            pages.tag = tag;
            pages.desktop = desktop;
            pages.harness.chooseLanguage(tag);
            for (0..3) |_| _ = pages.harness.tour.port_feed.advanceBy(20 * std.time.ns_per_s);
        }

        fn deinit(pages: *Self) void {
            pages.harness.deinit();
        }

        fn expectFits(pages: *Self, screen: tour.Screen, state: []const u8) !void {
            try pages.expectFitsIn(.light, screen, state);
            if (pages.desktop != .hidden) try pages.expectFitsIn(.dark, screen, state);
        }

        fn expectFitsIn(pages: *Self, theme: zui.Environment.Theme, screen: tour.Screen, state: []const u8) !void {
            const harness = &pages.harness;
            harness.ui.release(harness.frameWith(tests.default_window, &pages.desktop.changesIn(theme)));
            const audited = harness.frameToAudit(screen, theme);
            defer harness.ui.release(audited);
            const findings = zui_design.audit(audited, pages.desktop.auditOptions(theme, &harness.tour.appearance.tokens), &pages.findings);
            for (findings.slice()) |finding| {
                std.debug.print("{s}, {s}, {s}, {s}: ", .{ pages.tag, @typeName(Renderer), @tagName(screen), state });
                tests.printFinding(theme, screen, finding);
                for (audited.commands()) |command| {
                    if (command.id == finding.id and command.payload == .text) std.debug.print("    its text: {s} at {d} {d}\n", .{ command.payload.text.content, command.bounds.x, command.bounds.y });
                }
            }
            const where = .{ pages.tag, @tagName(screen), state, @typeName(Renderer) };
            try expect(audited.diagnostics.ok(), "its frame's diagnostics are not ok", where);
            try expect(harness.tour.messages.diagnostics().cut_arguments == 0, "a message's text argument was cut", where);
            try expect(Harness.stageOverflow(audited)[0] == 0, "the page scrolls sideways", where);
            try expect(Harness.textPastStage(audited) == 0, "text runs past the stage", where);
            try expect(findings.slice().len == 0, "the audit found something", where);
        }

        fn expect(ok: bool, reason: []const u8, where: anytype) !void {
            if (ok) return;
            std.debug.print("{s}, {s}, {s}, {s}: {s}\n", .{ where[0], where[1], where[2], where[3], reason });
            return error.TestUnexpectedResult;
        }

        fn expectEveryStateFits(pages: *Self) !void {
            try pages.vessels();
            try pages.schedule();
            try pages.manifests();
            try pages.inspections();
            try pages.captainPortal();
            try pages.harbourMap();
            try pages.settings();
            try pages.handbook();
        }

        fn vessels(pages: *Self) !void {
            const page = &pages.harness.tour.screens.vessels;
            const serial = pages.harness.tour.port_snapshot.vesselList()[0].serial;
            for (std.enums.values(@TypeOf(page.tab))) |tab| {
                page.openLive(serial);
                page.tab = tab;
                try pages.expectFits(.vessels, @tagName(tab));
            }
            page.openLive(serial);
            page.tab = .papers;
            page.master_preview = true;
            try pages.expectFits(.vessels, "her dues as her master sees them");
            page.open_key = 7;
            page.tab = .voyage;
            page.master_preview = false;
            try pages.expectFits(.vessels, "a vessel outside the port's care");
            page.open_key = null;
        }

        fn schedule(pages: *Self) !void {
            const page = &pages.harness.tour.screens.schedule;
            page.tab = .timeline;
            try pages.expectFits(.schedule, "the timeline");
            page.tab = .board;
            const refusal = &pages.harness.tour.messages;
            const said = refusal.text(.schedule_refused_unnamed, .{ .reason = refusal.text(.schedule_refusal_wrong_phase, .{}) });
            @memcpy(page.refusal_bytes[0..said.len], said);
            page.refusal_len = @intCast(said.len);
            try pages.expectFits(.schedule, "a refusal's banner");
            page.refusal_len = 0;
            for (pages.harness.tour.port_snapshot.vesselList()) |vessel| {
                switch (vessel.phase) {
                    .requested, .accepted, .queued => {},
                    else => continue,
                }
                page.clearing = .{ .serial = vessel.serial, .tugs = 1 };
                page.dialog_open = true;
                try pages.expectFits(.schedule, "the clearance dialog");
                page.dialog_open = false;
                break;
            }
        }

        fn manifests(pages: *Self) !void {
            const page = &pages.harness.tour.screens.manifests;
            page.import_open = true;
            try pages.expectFits(.manifests, "the import panel");
            page.import_open = false;
            page.palette_open = true;
            try pages.expectFits(.manifests, "the command palette");
            page.palette_open = false;
            const scope = page.chosenScope(pages.harness.tour.port_snapshot) orelse return;
            for ([_]u64{ 0, 5, 8 }) |line| {
                page.selected.only(@as(u64, scope.serial) << 32 | line);
                try pages.expectFits(.manifests, "a container's papers");
            }
        }

        fn inspections(pages: *Self) !void {
            const page = &pages.harness.tour.screens.inspections;
            page.loupe_open = true;
            try pages.expectFits(.inspections, "the loupe");
            page.loupe_open = false;
        }

        fn captainPortal(pages: *Self) !void {
            const page = &pages.harness.tour.screens.captain_portal;
            page.tariff_opened = true;
            page.form.dangerous_goods_open = true;
            page.submit_refused = true;
            page.choosing_manifest = true;
            try pages.expectFits(.request_berth, "the form's notes");
            page.delay_outcome = .no_window;
            try pages.expectFits(.voyage_plan, "a delay with no window to lose");
            page.delay_outcome = .{ .lost = .{ .window = .{ .opens = 100, .closes = 200 }, .next = .{ .opens = 4 * std.time.s_per_day, .closes = 4 * std.time.s_per_day + 100 } } };
            try pages.expectFits(.voyage_plan, "a delay that costs the window");
            page.delay_outcome = .{ .refused = .wrong_phase };
            try pages.expectFits(.voyage_plan, "a delay the port refused");
        }

        fn settings(pages: *Self) !void {
            const page = &pages.harness.tour.screens.settings;
            for (std.enums.values(@TypeOf(page.section))) |section| {
                page.section = section;
                try pages.expectFits(.settings, @tagName(section));
            }
            page.section = .profile;
        }

        fn handbook(pages: *Self) !void {
            const page = &pages.harness.tour.screens.handbook;
            for (std.enums.values(@TypeOf(page.section))) |section| {
                for (std.enums.values(@TypeOf(page.view))) |view| {
                    page.section = section;
                    page.view = view;
                    try pages.expectFits(.handbook, @tagName(view));
                }
            }
            page.section = .start_here;
            page.view = .procedures;
        }

        fn harbourMap(pages: *Self) !void {
            const page = &pages.harness.tour.screens.harbour_map;
            const vessels_listed = pages.harness.tour.port_snapshot.vesselList();
            page.showVessel(vessels_listed[0].serial);
            try pages.expectFits(.harbour_map, "a vessel selected");
            const several = @min(3, vessels_listed.len);
            for (page.selection.serials[0..several], vessels_listed[0..several]) |*serial, vessel| serial.* = vessel.serial;
            page.selection.count = @intCast(several);
            page.selection.left_out = 2;
            try pages.expectFits(.harbour_map, "several vessels selected");
            page.showVessel(0);
            page.chart_menu_open = true;
            try pages.expectFits(.harbour_map, "the chart's menu");
            page.chart_menu_open = false;
        }
    };
}

const pseudo_locales = tour.messages.tags[1..];
const desktops_with_material = [_]tests.Desktop{ .blurred, .tinted };

fn expectEveryStateFitsWith(comptime Renderer: type, tag: []const u8, desktop: tests.Desktop) !void {
    var pages: Pages(Renderer) = .{};
    try pages.init(tag, desktop);
    defer pages.deinit();
    try pages.expectEveryStateFits();
}

fn expectEveryStateFitsInAPseudoLocale(_: void, index: usize) !void {
    const tag = pseudo_locales[index % pseudo_locales.len];
    inline for (tests.renderers, 0..) |Renderer, renderer_index| {
        if (index / pseudo_locales.len == renderer_index) try expectEveryStateFitsWith(Renderer, tag, .hidden);
    }
}

fn expectEveryStateFitsOnMaterial(_: void, index: usize) !void {
    try expectEveryStateFitsWith(tests.renderers[0], "en", desktops_with_material[index]);
}

test "the pages' other states fit and audit clean in en-XA and ar-XB, in pixels and in cells" {
    try zui_testing.expectEach(testing.io, tests.renderers.len * pseudo_locales.len, {}, expectEveryStateFitsInAPseudoLocale);
}

test "the pages' other states audit clean on the system's material, tinted to its theme or not, in light and dark" {
    try zui_testing.expectEach(testing.io, desktops_with_material.len, {}, expectEveryStateFitsOnMaterial);
}

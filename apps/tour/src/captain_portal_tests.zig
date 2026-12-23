const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
const small_window: [2]f32 = .{ 1100, 700 };
const contact_address = "master@aster-meridian.example";

fn ScreensOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(tour.Tour(kit), "screens");
}

fn PortalOf(comptime kit: type) type {
    return @FieldType(ScreensOf(kit), "captain_portal");
}

fn Fixture(comptime kit: type) type {
    const parts = PortalOf(kit).parts;
    const schedule = @FieldType(ScreensOf(kit), "schedule").parts;
    return struct {
        const Self = @This();

        harness: tests.Harness(kit) = .{},

        fn init(fixture: *Self) !void {
            try fixture.harness.init();
            fixture.harness.ui.release(fixture.harness.settledFrame(.schedule, window));
        }

        fn deinit(fixture: *Self) void {
            fixture.harness.deinit();
        }

        fn snapshot(fixture: *const Self) *const tour.port_feed.Snapshot {
            return fixture.harness.tour.port_snapshot;
        }

        fn view(fixture: *Self) tour.port_feed.PortView {
            return fixture.harness.tour.port_feed.viewOf(fixture.harness.tour.port_snapshot, 0);
        }

        fn portal(fixture: *Self) *PortalOf(kit) {
            return &fixture.harness.tour.screens.captain_portal;
        }

        fn commandsSent(fixture: *const Self) u32 {
            return fixture.harness.tour.port_feed.commands.written.load(.monotonic);
        }

        fn planByHand(fixture: *Self) !void {
            var rules = fixture.snapshot().rules;
            rules.automatic_planning = false;
            try testing.expect(fixture.view().submit(.{ .set_rules = rules }));
            fixture.step(1);
        }

        fn asterMeridian(fixture: *const Self) !*const tour.port.Vessel {
            for (fixture.snapshot().vesselList()) |*vessel| {
                if (vessel.master_files_request) return vessel;
            }
            return error.NoVesselFilesItsOwnRequest;
        }

        fn phaseOf(fixture: *const Self, serial: u32) ?tour.port.Phase {
            return if (fixture.snapshot().vesselBySerial(serial)) |vessel| vessel.phase else null;
        }

        fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * tests.frames_per_model_tick;
            fixture.harness.ui.release(fixture.harness.frame(window));
            fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn switchRoleFromTheMenu(fixture: *Self) !void {
            try fixture.harness.click(tour.account_id);
            fixture.harness.pressKey(.down);
            fixture.harness.pressKey(.enter);
            fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn typeText(fixture: *Self, text: []const u8) void {
            fixture.harness.ui.release(fixture.harness.frameWith(window, &.{.{ .text = text }}));
            fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn tabTo(fixture: *Self, element_id: zui.Id) !void {
            for (0..400) |_| {
                fixture.harness.pressKey(.tab);
                if (fixture.harness.ui.focused(element_id)) return;
            }
            return error.NotInTabOrder;
        }

        fn shows(fixture: *Self, part: []const u8) bool {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            return textContaining(shown, part);
        }

        fn cardIn(fixture: *Self, serial: u32, column: schedule.Column) bool {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            const card = shown.rectOf(schedule.cardId(serial)) orelse return false;
            const placed = shown.rectOf(schedule.columnId(column)) orelse return false;
            return card.x >= placed.x and card.x + card.width <= placed.x + placed.width + 0.01;
        }

        fn showFilledRequest(fixture: *Self) void {
            fixture.harness.tour.settings.profile.role = .captain;
            fixture.harness.ui.release(fixture.harness.settledFrame(.request_berth, window));
            const page = fixture.portal();
            page.contact.set(contact_address);
            page.form.tariff_accepted = true;
            fixture.harness.ui.release(fixture.harness.frame(window));
        }

        fn delayBy(fixture: *Self, seconds: u32) !void {
            const eta = (try fixture.asterMeridian()).estimated_eta + seconds;
            const page = fixture.portal();
            page.delay_date = parts.first_port_day.addDays(eta / tour.port.seconds_per_day);
            page.delay_time = .fromMinutes(@intCast(eta % tour.port.seconds_per_day / 60));
            fixture.harness.ui.release(fixture.harness.frame(window));
        }
    };
}

fn textContaining(frame: anytype, part: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.indexOf(u8, command.payload.text.content, part) != null) return true;
    }
    return false;
}

test "a request the captain files by pointer and keyboard waits in the harbourmaster's Requested, and her confirmation there shows in the portal, in pixels and in cells" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = PortalOf(kit).parts;
        const schedule = @FieldType(ScreensOf(kit), "schedule").parts;
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand();
        const aster = (try fixture.asterMeridian()).serial;
        const app = fixture.harness.tour;

        try fixture.switchRoleFromTheMenu();
        try testing.expectEqual(tour.Role.captain, app.settings.profile.role);
        try testing.expectEqual(tour.Screen.request_berth, app.current);
        {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            try testing.expect(shown.rectOf(parts.role_strip_id) != null);
            try testing.expect(textContaining(shown, "Captain portal · MV Aster Meridian"));
            try testing.expect(textContaining(shown, "Voyage plan") and !textContaining(shown, "Operations"));
            try testing.expect(textContaining(shown, "Enter a whole address"));
        }
        const filed_before = app.requests_filed;
        const page = fixture.portal();
        try testing.expectEqual(fixture.snapshot().minimumTugsAt(294, page.form.arrival_time.minutesOfDay() * 60), page.form.tugs);

        try fixture.harness.click(parts.contact_id);
        fixture.typeText(contact_address);
        try testing.expectEqualStrings(contact_address, page.contact.slice());
        try fixture.tabTo(parts.tariff_id);
        fixture.harness.pressKey(.space);
        try testing.expect(page.form.tariff_accepted);
        try testing.expect(!fixture.shows("Enter a whole address"));
        try fixture.harness.click(parts.submit_id);
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.requested, fixture.phaseOf(aster).?);
        try testing.expect(fixture.shows("Pending: with the harbourmaster"));
        try testing.expectEqual(filed_before + 1, app.requests_filed);
        try testing.expectEqual(aster, app.latest_request_serial);

        const before_switch = fixture.snapshot().now;
        try fixture.harness.click(parts.role_strip_switch_id);
        fixture.harness.ui.release(fixture.harness.frame(window));
        try testing.expectEqual(tour.Role.harbourmaster, app.settings.profile.role);
        try testing.expectEqual(tour.Screen.dashboard, app.current);
        try testing.expect(fixture.shows("Operations") and !fixture.shows("Voyage plan"));
        try testing.expect(app.unseenRequests() >= 1);
        app.show(.schedule);
        fixture.harness.ui.release(fixture.harness.frame(window));
        try testing.expect(fixture.cardIn(aster, .requested));
        app.notifications_open = true;
        try testing.expect(fixture.shows("Request: MV Aster Meridian"));
        try testing.expectEqual(@as(u32, 0), app.unseenRequests());
        app.notifications_open = false;

        for (0..400) |_| {
            fixture.harness.pressKey(.tab);
            if (fixture.harness.ui.focused(schedule.cardId(aster))) break;
        } else return error.NotInTabOrder;
        const control: zui.Modifiers = .{ .control = true };
        fixture.harness.pressChord(.right, control);
        fixture.step(1);
        try testing.expect(fixture.cardIn(aster, .inbound));
        fixture.harness.pressChord(.right, control);
        fixture.harness.ui.release(fixture.harness.frame(window));
        try testing.expect(fixture.harness.ui.focused(schedule.clear_confirm_id));
        fixture.harness.pressKey(.enter);
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.cleared, fixture.phaseOf(aster).?);
        const berth = fixture.snapshot().vesselBySerial(aster).?.berth.?;

        try fixture.switchRoleFromTheMenu();
        try testing.expectEqual(tour.Screen.request_berth, app.current);
        try testing.expect(fixture.snapshot().now > before_switch);
        var confirmed_bytes: [32]u8 = undefined;
        try testing.expect(fixture.shows(try std.fmt.bufPrint(&confirmed_bytes, "Berth {d} confirmed, ", .{berth + 1})));
        try testing.expectEqual(berth, page.requestList()[0].confirmation.?.berth);
        const settled = fixture.harness.frame(window);
        defer fixture.harness.ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
    }
}

test "Submit waits while the tugs are fewer than the rules ask or the contact is not an address, and the errors say why" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PortalOf(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand();
    const aster = (try fixture.asterMeridian()).serial;
    fixture.showFilledRequest();
    const page = fixture.portal();
    const least = page.form.tugs;
    try testing.expect(least >= 2);

    page.form.tugs = least - 1;
    var reason_bytes: [64]u8 = undefined;
    try testing.expect(fixture.shows(try std.fmt.bufPrint(&reason_bytes, "The port's rules ask {d} tugs of a 294 m ship", .{least})));
    const sent = fixture.commandsSent();
    try fixture.harness.click(parts.submit_id);
    try testing.expectEqual(sent, fixture.commandsSent());

    page.form.tugs = least;
    page.contact.set("master@");
    try testing.expect(fixture.shows("Enter a whole address"));
    try fixture.harness.click(parts.submit_id);
    try testing.expectEqual(sent, fixture.commandsSent());

    page.form.tariff_accepted = false;
    page.contact.set(contact_address);
    try fixture.harness.click(parts.submit_id);
    try testing.expectEqual(sent, fixture.commandsSent());

    page.form.tariff_accepted = true;
    try fixture.harness.click(parts.submit_id);
    try testing.expectEqual(sent + 1, fixture.commandsSent());
    fixture.step(1);
    try testing.expectEqual(tour.port.Phase.requested, fixture.phaseOf(aster).?);
    try testing.expectEqual(least, fixture.snapshot().vesselBySerial(aster).?.tugs_requested);
}

test "Save draft keeps the request in My requests for the session, and Open fills the form from it" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PortalOf(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.showFilledRequest();
    const page = fixture.portal();
    page.notes.set("Bow thruster slow to answer");
    try fixture.harness.click(parts.save_id);
    try testing.expectEqual(@as(usize, 1), page.requestList().len);
    try testing.expectEqual(parts.RequestStatus.draft, page.requestList()[0].status);
    try testing.expect(fixture.shows("Draft, not sent"));

    page.notes.set("");
    page.contact.set("");
    fixture.harness.ui.release(fixture.harness.settledFrame(.schedule, window));
    fixture.harness.ui.release(fixture.harness.settledFrame(.request_berth, window));
    try fixture.harness.click(parts.requestEntryId(0).child("open"));
    try testing.expectEqualStrings("Bow thruster slow to answer", page.notes.slice());
    try testing.expectEqualStrings(contact_address, page.contact.slice());
}

test "a delay reported in the voyage plan moves her ETA in the model, and the portal says plainly when it costs her the tide window" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PortalOf(kit).parts;
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    fixture.harness.tour.settings.profile.role = .captain;
    fixture.harness.ui.release(fixture.harness.settledFrame(.voyage_plan, window));
    const page = fixture.portal();

    const first_eta = (try fixture.asterMeridian()).estimated_eta;
    try fixture.delayBy(30 * 60);
    try fixture.harness.click(parts.report_delay_id);
    fixture.step(1);
    fixture.harness.ui.release(fixture.harness.frame(window));
    try testing.expect((try fixture.asterMeridian()).estimated_eta >= first_eta + 30 * 60);
    try testing.expect(page.delay_outcome == .kept);
    try testing.expect(fixture.shows("She still makes the tide window"));

    const window_closes = page.delay_outcome.kept.closes;
    const second_eta = (try fixture.asterMeridian()).estimated_eta;
    try fixture.delayBy(window_closes - second_eta + 2 * 3600);
    try fixture.harness.click(parts.report_delay_id);
    fixture.step(1);
    fixture.harness.ui.release(fixture.harness.frame(window));
    try testing.expect((try fixture.asterMeridian()).estimated_eta >= window_closes);
    try testing.expect(page.delay_outcome == .lost);
    try testing.expect(fixture.shows("The delay costs her the tide window"));
}

test "the role switch keeps the port running, and the bell counts the requests filed until the harbourmaster opens it" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand();
    const app = fixture.harness.tour;
    var now = fixture.snapshot().now;
    for (0..3) |_| {
        try fixture.switchRoleFromTheMenu();
        fixture.step(3);
        try testing.expect(fixture.snapshot().now > now);
        now = fixture.snapshot().now;
    }
    try testing.expectEqual(tour.Role.captain, app.settings.profile.role);
    fixture.showFilledRequest();
    try fixture.harness.click(PortalOf(kit).parts.submit_id);
    fixture.step(1);
    const unseen = app.unseenRequests();
    try testing.expect(unseen >= 1);
    app.notifications_open = true;
    fixture.harness.ui.release(fixture.harness.frame(window));
    try testing.expectEqual(unseen, app.unseenRequests());
    app.notifications_open = false;
    try fixture.switchRoleFromTheMenu();
    app.notifications_open = true;
    fixture.harness.ui.release(fixture.harness.frame(window));
    try testing.expectEqual(@as(u32, 0), app.unseenRequests());
}

fn fillBothPages(fixture: anytype) !void {
    fixture.showFilledRequest();
    const page = fixture.portal();
    page.form.dangerous_goods_open = true;
    try fixture.harness.click(@TypeOf(page.*).parts.save_id);
    try fixture.harness.click(@TypeOf(page.*).parts.submit_id);
    fixture.step(200);
}

test "both pages of the portal declare within their limits and fit beneath the shell, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const Harness = tests.Harness(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fillBothPages(&fixture);
        for ([_]tour.Screen{ .request_berth, .voyage_plan }) |screen| {
            for ([_][2]f32{ window, small_window }) |viewport| {
                const settled = fixture.harness.settledFrame(screen, viewport);
                defer fixture.harness.ui.release(settled);
                try testing.expect(settled.diagnostics.ok());
                const overflow = Harness.stageOverflow(settled);
                try testing.expectEqual(@as(f32, 0), overflow[1]);
                if (viewport[0] != window[0]) continue;
                try testing.expectEqual(@as(f32, 0), overflow[0]);
                try testing.expectEqual(@as(u32, 0), Harness.textPastStage(settled));
            }
        }
    }
}

test "both pages of the portal audit clean in light and dark" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fillBothPages(&fixture);
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        for ([_]tour.Screen{ .request_berth, .voyage_plan }) |screen| {
            const audited = fixture.harness.frameToAudit(screen, theme);
            defer fixture.harness.ui.release(audited);
            const tokens = &fixture.harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            try testing.expectEqual(0, findings.dropped);
            for (findings.slice()) |finding| std.debug.print("{t} {t}: {any}\n", .{ theme, screen, finding });
            finding_count += findings.slice().len;
        }
    }
    try testing.expectEqual(0, finding_count);
}

test "the delay report's date and time share a middle, and neither covers the other" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PortalOf(kit).parts;
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    for ([_]f32{ 1, 1.5, 2 }) |text_scale| for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        harness.scale = scale;
        harness.tour.appearance.choices.text_scale = text_scale;
        const frame = harness.settledFrame(.voyage_plan, window);
        defer harness.ui.release(frame);
        const date = frame.rectOf(parts.delay_date_id).?;
        const time = frame.rectOf(parts.delay_time_id).?;
        try testing.expect(date.x + date.width <= time.x);
        const middles_apart = (date.y + date.height / 2) - (time.y + time.height / 2);
        try testing.expect(@abs(middles_apart) * scale <= 0.5 + 1e-3);
    };
}

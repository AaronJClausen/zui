const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
const small_window: [2]f32 = .{ 1100, 700 };
/// Frames of the harness are a sixtieth of a second, and the port runs at
/// 30x, so this many frames are one tick of the model.
const frames_per_tick = 20;
/// The most a frame catches up: an hour of the port's time.
const frames_per_hour = 7200;

fn PageOf(comptime kit: type) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), "schedule");
}

fn PartsOf(comptime kit: type) type {
    return PageOf(kit).parts;
}

fn Fixture(comptime kit: type) type {
    const parts = PartsOf(kit);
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

        fn page(fixture: *Self) *PageOf(kit) {
            return &fixture.harness.tour.screens.schedule;
        }

        fn commandsSent(fixture: *const Self) u32 {
            return fixture.harness.tour.port_feed.commands.written.load(.monotonic);
        }

        /// The planner stops, so only the page plans, under `rules` with
        /// the change `change` makes to them.
        fn planByHand(fixture: *Self, change: fn (*tour.port.Rules) void) !void {
            var rules = fixture.snapshot().rules;
            rules.automatic_planning = false;
            change(&rules);
            try testing.expect(fixture.view().submit(.{ .set_rules = rules }));
            fixture.step(1);
        }

        /// Files the berth request Aster Meridian's master files from the
        /// captain portal, and returns her serial.
        fn fileAsterMeridiansRequest(fixture: *Self) !u32 {
            const aster = for (fixture.snapshot().vesselList()) |vessel| {
                if (vessel.master_files_request) break vessel;
            } else return error.NoVesselFilesItsOwnRequest;
            try testing.expect(fixture.view().submit(.{ .request_berth = .{ .vessel = aster.serial, .eta = aster.estimated_eta, .tugs = 2 } }));
            fixture.step(1);
            try testing.expectEqual(tour.port.Phase.requested, fixture.phaseOf(aster.serial));
            return aster.serial;
        }

        fn vesselNamed(fixture: *const Self, first: u8, second: u8) !*const tour.port.Vessel {
            for (fixture.snapshot().vesselList()) |*vessel| {
                if (vessel.name.first == first and vessel.name.second == second) return vessel;
            }
            return error.NoSuchVessel;
        }

        fn phaseOf(fixture: *const Self, serial: u32) ?tour.port.Phase {
            return if (fixture.snapshot().vesselBySerial(serial)) |vessel| vessel.phase else null;
        }

        /// Half a second of frames, in which the cards' springs come to rest.
        fn settle(fixture: *Self) void {
            for (0..30) |_| fixture.harness.ui.release(fixture.harness.frame(window));
        }

        /// Steps the model `ticks` ticks, then declares a frame that shows them.
        fn step(fixture: *Self, ticks: u64) void {
            fixture.harness.frame_number += ticks * frames_per_tick;
            fixture.harness.ui.release(fixture.harness.frame(window));
            fixture.harness.ui.release(fixture.harness.frame(window));
        }

        /// Steps the model an hour at a time until `serial` reaches `phase`.
        fn stepUntil(fixture: *Self, serial: u32, phase: tour.port.Phase, most_hours: usize) !void {
            for (0..most_hours) |_| {
                if (fixture.phaseOf(serial) == phase) return;
                fixture.harness.frame_number += frames_per_hour;
                fixture.harness.ui.release(fixture.harness.frame(window));
            }
            if (fixture.phaseOf(serial) != phase) return error.NeverReachedThePhase;
        }

        fn pointerAt(fixture: *const Self, position: [2]f32) zui.Pointer {
            return .{ .id = .mouse, .kind = .mouse, .position = position, .at = .fromNanoseconds(fixture.harness.frame_number * std.time.ns_per_s / 60) };
        }

        fn centerOf(rect: zui.Rect) [2]f32 {
            return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
        }

        /// Presses on `from` and drags over `to`, holding there for a
        /// frame, which the caller looks at and releases.
        fn dragOver(fixture: *Self, from: zui.Id, to: zui.Id) !*const kit.Ui.Frame {
            const harness = &fixture.harness;
            fixture.settle();
            const placed = harness.frame(window);
            const start = centerOf(placed.rectOf(from) orelse return error.NotPlaced);
            const end = centerOf(placed.rectOf(to) orelse return error.NotPlaced);
            harness.ui.release(placed);
            harness.ui.release(harness.frameWith(window, &.{ .{ .pointer_move = .{ .pointer = fixture.pointerAt(start) } }, .{ .pointer_down = .{ .pointer = fixture.pointerAt(start) } } }));
            const between: [2]f32 = .{ (start[0] + end[0]) / 2, (start[1] + end[1]) / 2 };
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = fixture.pointerAt(between) } }}));
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = fixture.pointerAt(end) } }}));
            return harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = fixture.pointerAt(end) } }});
        }

        /// Lets go of a drag where `dragOver` left it, over `to`.
        fn release(fixture: *Self, to: zui.Id) !void {
            const harness = &fixture.harness;
            const placed = harness.frame(window);
            const end = centerOf(placed.rectOf(to) orelse return error.NotPlaced);
            harness.ui.release(placed);
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_up = .{ .pointer = fixture.pointerAt(end) } }}));
            harness.ui.release(harness.frame(window));
        }

        fn drag(fixture: *Self, from: zui.Id, to: zui.Id) !void {
            fixture.harness.ui.release(try fixture.dragOver(from, to));
            try fixture.release(to);
        }

        fn dialogOpen(fixture: *Self) bool {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            return shown.rectOf(parts.clear_dialog_id.child("panel")) != null;
        }

        /// Whether the card of `serial` lies inside `column`, as the last
        /// frame placed both.
        fn cardIn(fixture: *Self, serial: u32, column: parts.Column) bool {
            const shown = fixture.harness.frame(window);
            defer fixture.harness.ui.release(shown);
            const card = shown.rectOf(parts.cardId(serial)) orelse return false;
            const placed = shown.rectOf(parts.columnId(column)) orelse return false;
            return card.x >= placed.x and card.x + card.width <= placed.x + placed.width + 0.01;
        }

        /// Focuses the card of `serial` with Tab, as a keyboard user would.
        fn tabTo(fixture: *Self, serial: u32) !void {
            for (0..400) |_| {
                fixture.harness.pressKey(.tab);
                if (fixture.harness.ui.focused(parts.cardId(serial))) return;
            }
            return error.NotInTabOrder;
        }
    };
}

fn keepRules(_: *tour.port.Rules) void {}

fn askTwentyMetresUnderTheKeel(rules: *tour.port.Rules) void {
    rules.under_keel_clearance_decimetres = 200;
}

fn textContaining(frame: anytype, part: []const u8) bool {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.indexOf(u8, command.payload.text.content, part) != null) return true;
    }
    return false;
}

test "a requested vessel dragged to Inbound and on to the Approach queue is cleared by the dialog, and the ship carries her card to Working cargo, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = PartsOf(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand(keepRules);
        const aster = try fixture.fileAsterMeridiansRequest();
        try testing.expect(fixture.cardIn(aster, .requested));

        try fixture.drag(parts.cardId(aster), parts.columnListId(.inbound));
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.accepted, fixture.phaseOf(aster).?);
        try testing.expect(fixture.cardIn(aster, .inbound));

        const over_the_queue = try fixture.dragOver(parts.cardId(aster), parts.columnListId(.approach_queue));
        try testing.expect(over_the_queue.rectOf(parts.refusedDropId(.approach_queue)) == null);
        fixture.harness.ui.release(over_the_queue);
        try fixture.release(parts.columnListId(.approach_queue));
        try testing.expect(fixture.dialogOpen());
        try testing.expectEqual(@as(u8, 2), fixture.page().clearing.tugs);
        try fixture.harness.click(parts.clear_confirm_id);
        try testing.expect(!fixture.dialogOpen());
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.cleared, fixture.phaseOf(aster).?);
        try testing.expectEqual(@as(?u8, 1), fixture.snapshot().vesselBySerial(aster).?.berth);
        try testing.expect(fixture.cardIn(aster, .pilot));

        try fixture.stepUntil(aster, .working, 16);
        try testing.expect(fixture.cardIn(aster, .working_cargo));
        fixture.settle();
        const settled = fixture.harness.frame(window);
        defer fixture.harness.ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
    }
}

test "a drop the conflict check refuses says why as it hovers and after, and sends the port nothing" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = PartsOf(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand(askTwentyMetresUnderTheKeel);
        const hollis_bay = try fixture.vesselNamed(1, 1);
        const serial = hollis_bay.serial;
        try testing.expectEqual(tour.port.Phase.accepted, hollis_bay.phase);
        try testing.expect(PartsOf(kit).checkApproach(fixture.snapshot(), hollis_bay.*) == .refused);

        const sent = fixture.commandsSent();
        const hovering = try fixture.dragOver(parts.cardId(serial), parts.columnListId(.approach_queue));
        try testing.expect(hovering.rectOf(parts.refusedDropId(.approach_queue)) != null);
        try testing.expect(textContaining(hovering, "No tide"));
        fixture.harness.ui.release(hovering);
        try fixture.release(parts.columnListId(.approach_queue));
        const refused = fixture.harness.frame(window);
        try testing.expect(refused.rectOf(parts.refusedDropId(.approach_queue)) != null);
        try testing.expect(refused.rectOf(parts.clear_dialog_id.child("panel")) == null);
        fixture.harness.ui.release(refused);
        try testing.expectEqual(sent, fixture.commandsSent());
        try testing.expectEqual(@as(u32, 0), fixture.snapshot().feed.commands_refused);

        fixture.harness.frame_number += 120;
        fixture.harness.ui.release(fixture.harness.frame(window));
        const later = fixture.harness.frame(window);
        defer fixture.harness.ui.release(later);
        try testing.expect(later.rectOf(parts.refusedDropId(.approach_queue)) == null);
        try testing.expectEqual(tour.port.Phase.accepted, fixture.phaseOf(serial).?);
        try testing.expectEqual(sent, fixture.commandsSent());
    }
}

test "a clearance the port refuses shows in a banner with its reason" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PartsOf(kit);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand(keepRules);
    const hollis_bay = (try fixture.vesselNamed(1, 1)).serial;
    try fixture.drag(parts.cardId(hollis_bay), parts.columnListId(.approach_queue));
    try testing.expect(fixture.dialogOpen());
    const page = fixture.page();
    const occupied_berth = 0;
    try testing.expect(fixture.snapshot().berths[occupied_berth].occupant != 0);
    page.clearing.berth_choice = 0;
    try fixture.harness.click(parts.clear_confirm_id);
    fixture.step(1);
    try testing.expectEqual(tour.port.Phase.queued, fixture.phaseOf(hollis_bay).?);
    const shown = fixture.harness.frame(window);
    defer fixture.harness.ui.release(shown);
    try testing.expect(shown.rectOf(parts.refusal_banner_id) != null);
    try testing.expect(textContaining(shown, "her berth is still taken"));
}

test "the keyboard alone accepts a requested vessel, clears her through the dialog, and sees her reach Working cargo" {
    inline for (.{ tests.renderers[0], tests.renderers[3] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = PartsOf(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand(keepRules);
        const aster = try fixture.fileAsterMeridiansRequest();
        try fixture.tabTo(aster);
        const control: zui.Modifiers = .{ .control = true };
        fixture.harness.pressChord(.right, control);
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.accepted, fixture.phaseOf(aster).?);
        try testing.expect(fixture.harness.ui.focused(parts.cardId(aster)));
        try testing.expect(fixture.cardIn(aster, .inbound));

        fixture.harness.pressChord(.right, control);
        try testing.expect(fixture.dialogOpen());
        fixture.harness.ui.release(fixture.harness.frame(window));
        try testing.expect(fixture.harness.ui.focused(parts.clear_confirm_id));
        fixture.harness.pressKey(.enter);
        try testing.expect(!fixture.dialogOpen());
        fixture.step(1);
        try testing.expectEqual(tour.port.Phase.cleared, fixture.phaseOf(aster).?);
        try fixture.stepUntil(aster, .working, 16);
        try testing.expect(fixture.cardIn(aster, .working_cargo));
    }
}

test "Ctrl+Up and Ctrl+Down reorder the approach queue through the model, which the board then shows" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PartsOf(kit);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand(keepRules);
    const corran_light = (try fixture.vesselNamed(3, 3)).serial;
    const hollis_bay = (try fixture.vesselNamed(1, 1)).serial;
    try testing.expect(fixture.view().submit(.{ .queue = .{ .vessel = hollis_bay, .berth = 1 } }));
    fixture.step(1);
    try testing.expectEqual(@as(u8, 0), fixture.snapshot().vesselBySerial(corran_light).?.queue_position);
    try testing.expectEqual(@as(u8, 1), fixture.snapshot().vesselBySerial(hollis_bay).?.queue_position);
    try fixture.tabTo(hollis_bay);
    fixture.harness.pressChord(.up, .{ .control = true });
    fixture.step(1);
    try testing.expectEqual(@as(u8, 0), fixture.snapshot().vesselBySerial(hollis_bay).?.queue_position);
    const shown = fixture.harness.frame(window);
    defer fixture.harness.ui.release(shown);
    try testing.expect(shown.rectOf(parts.cardId(hollis_bay)).?.y < shown.rectOf(parts.cardId(corran_light)).?.y);
}

test "Undo in the toast withdraws a clearance before the ship acts on it" {
    const kit = tests.KitFor(tests.renderers[0]);
    const parts = PartsOf(kit);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand(keepRules);
    const aster = try fixture.fileAsterMeridiansRequest();
    try fixture.drag(parts.cardId(aster), parts.columnListId(.approach_queue));
    try fixture.harness.click(parts.clear_confirm_id);
    fixture.step(1);
    try testing.expectEqual(tour.port.Phase.cleared, fixture.phaseOf(aster).?);
    const toast = parts.toasts_id.indexedChild("toast", fixture.page().toasts.waiting()[0].key);
    try fixture.harness.click(toast.child("action"));
    fixture.step(1);
    try testing.expectEqual(tour.port.Phase.queued, fixture.phaseOf(aster).?);
    try testing.expect(fixture.cardIn(aster, .approach_queue));
}

test "the Schedule declares within its limits and fits beneath the shell with its dialog open and on its Timeline, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const Harness = tests.Harness(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        try fixture.planByHand(keepRules);
        const hollis_bay = (try fixture.vesselNamed(1, 1)).serial;
        for ([_]enum { board, dialog, timeline }{ .board, .dialog, .timeline }) |shown| {
            const page = fixture.page();
            page.tab = if (shown == .timeline) .timeline else .board;
            if (shown == .dialog) {
                page.clearing = .{ .serial = hollis_bay, .tugs = 1 };
                page.dialog_open = true;
            }
            for ([_][2]f32{ window, small_window }) |viewport| {
                const settled = fixture.harness.settledFrame(.schedule, viewport);
                defer fixture.harness.ui.release(settled);
                try testing.expect(settled.diagnostics.ok());
                const overflow = Harness.stageOverflow(settled);
                try testing.expectEqual(@as(f32, 0), overflow[1]);
                if (viewport[0] != window[0]) continue;
                try testing.expectEqual(@as(f32, 0), overflow[0]);
                try testing.expectEqual(@as(u32, 0), Harness.textPastStage(settled));
            }
            page.dialog_open = false;
        }
    }
}

test "the Schedule audits clean in light and dark, on its Board, its Timeline and with its dialog open" {
    const kit = tests.KitFor(tests.renderers[0]);
    var fixture: Fixture(kit) = .{};
    try fixture.init();
    defer fixture.deinit();
    try fixture.planByHand(keepRules);
    const hollis_bay = (try fixture.vesselNamed(1, 1)).serial;
    const room = try testing.allocator.alloc(zui_design.Finding, 256);
    defer testing.allocator.free(room);
    var finding_count: usize = 0;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        for ([_]enum { board, dialog, timeline }{ .board, .dialog, .timeline }) |shown| {
            const page = fixture.page();
            page.tab = if (shown == .timeline) .timeline else .board;
            page.dialog_open = shown == .dialog;
            if (shown == .dialog) page.clearing = .{ .serial = hollis_bay, .tugs = 1 };
            const audited = fixture.harness.frameToAudit(.schedule, theme);
            defer fixture.harness.ui.release(audited);
            const tokens = &fixture.harness.tour.appearance.tokens;
            const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            try testing.expectEqual(0, findings.dropped);
            for (findings.slice()) |finding| std.debug.print("{t} {t}: {any}\n", .{ theme, shown, finding });
            finding_count += findings.slice().len;
        }
    }
    try testing.expectEqual(0, finding_count);
}

test "the Board's columns and the status bar keep their places while the ships move their cards" {
    inline for (.{ tests.renderers[0], tests.renderers[2] }) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const parts = PartsOf(kit);
        var fixture: Fixture(kit) = .{};
        try fixture.init();
        defer fixture.deinit();
        const still = [_]zui.Id{ tour.status_bar_id, parts.board_id } ++ columnIds(parts);
        var placed: [still.len]zui.Rect = undefined;
        const first = fixture.harness.frame(window);
        for (still, &placed) |element_id, *rect| rect.* = first.rectOf(element_id).?;
        fixture.harness.ui.release(first);
        var moved: usize = 0;
        for (0..24) |_| {
            fixture.harness.frame_number += frames_per_hour / 2;
            for (0..4) |_| {
                const declared = fixture.harness.frame(window);
                defer fixture.harness.ui.release(declared);
                for (still, placed) |element_id, rect| try testing.expectEqual(rect, declared.rectOf(element_id).?);
            }
            moved += fixture.harness.tour.port_feed.frame_event_count;
        }
        try testing.expect(moved > 0);
    }
}

fn columnIds(comptime parts: type) [@typeInfo(parts.Column).@"enum".fields.len]zui.Id {
    var listed: [@typeInfo(parts.Column).@"enum".fields.len]zui.Id = undefined;
    for (std.enums.values(parts.Column), &listed) |column, *column_id| column_id.* = parts.columnId(column);
    return listed;
}

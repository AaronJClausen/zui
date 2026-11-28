const std = @import("std");
const zui = @import("zui");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
/// Frames of the harness are a sixtieth of a second, and the port runs at
/// 30x, so this many frames are one tick of the model.
const frames_per_tick = 20;
/// The most a frame catches up: an hour of the port's time.
const frames_per_hour = 7200;

fn ScreenOf(comptime kit: type, comptime name: []const u8) type {
    @setEvalBranchQuota(100_000);
    return @FieldType(@FieldType(tour.Tour(kit), "screens"), name);
}

/// The tour on the Schedule, planned by hand, with the pointer the user
/// drags its cards with.
fn Port(comptime kit: type) type {
    return struct {
        const Self = @This();
        const parts = ScreenOf(kit, "schedule").parts;
        const HarbourMap = ScreenOf(kit, "harbour_map");

        harness: tests.Harness(kit) = .{},

        fn init(port: *Self, change: fn (*tour.port.Rules) void) !void {
            try port.harness.init();
            port.harness.ui.release(port.harness.settledFrame(.schedule, window));
            var rules = port.snapshot().rules;
            rules.automatic_planning = false;
            change(&rules);
            try testing.expect(port.view().submit(.{ .set_rules = rules }));
            port.step(1);
        }

        fn deinit(port: *Self) void {
            port.harness.deinit();
        }

        fn snapshot(port: *const Self) *const tour.port_feed.Snapshot {
            return port.harness.tour.port_snapshot;
        }

        fn view(port: *Self) tour.port_feed.PortView {
            return port.harness.tour.port_feed.viewOf(port.harness.tour.port_snapshot, 0);
        }

        fn commandsSent(port: *const Self) u32 {
            return port.harness.tour.port_feed.commands.written.load(.monotonic);
        }

        fn phaseOf(port: *const Self, serial: u32) ?tour.port.Phase {
            return if (port.snapshot().vesselBySerial(serial)) |vessel| vessel.phase else null;
        }

        fn frames(port: *Self, count: usize) void {
            for (0..count) |_| port.harness.ui.release(port.harness.frame(window));
        }

        fn step(port: *Self, ticks: u64) void {
            port.harness.frame_number += ticks * frames_per_tick;
            port.frames(2);
        }

        fn stepUntil(port: *Self, serial: u32, phase: tour.port.Phase, most_hours: usize) !void {
            for (0..most_hours) |_| {
                if (port.phaseOf(serial) == phase) return;
                port.harness.frame_number += frames_per_hour;
                port.frames(1);
            }
            if (port.phaseOf(serial) != phase) return error.NeverReachedThePhase;
        }

        fn pointerAt(port: *const Self, position: [2]f32) zui.Pointer {
            return .{ .id = .mouse, .kind = .mouse, .position = position, .at = .fromNanoseconds(port.harness.frame_number * std.time.ns_per_s / 60) };
        }

        /// Presses on `from`, drags over `to` and holds there: the frame
        /// that shows the hover, for the caller to look at and release.
        fn dragOver(port: *Self, from: zui.Id, to: zui.Id) !*const kit.Ui.Frame {
            const harness = &port.harness;
            port.frames(30);
            const placed = harness.frame(window);
            const start = middleOf(placed.rectOf(from) orelse return error.NotPlaced);
            const end = middleOf(placed.rectOf(to) orelse return error.NotPlaced);
            harness.ui.release(placed);
            harness.ui.release(harness.frameWith(window, &.{ .{ .pointer_move = .{ .pointer = port.pointerAt(start) } }, .{ .pointer_down = .{ .pointer = port.pointerAt(start) } } }));
            const between: [2]f32 = .{ (start[0] + end[0]) / 2, (start[1] + end[1]) / 2 };
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = port.pointerAt(between) } }}));
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = port.pointerAt(end) } }}));
            return harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = port.pointerAt(end) } }});
        }

        fn drop(port: *Self, to: zui.Id) !void {
            const harness = &port.harness;
            const placed = harness.frame(window);
            const end = middleOf(placed.rectOf(to) orelse return error.NotPlaced);
            harness.ui.release(placed);
            harness.ui.release(harness.frameWith(window, &.{.{ .pointer_up = .{ .pointer = port.pointerAt(end) } }}));
            port.frames(1);
        }

        fn drag(port: *Self, from: zui.Id, to: zui.Id) !void {
            port.harness.ui.release(try port.dragOver(from, to));
            try port.drop(to);
        }

        fn cardIn(port: *Self, serial: u32, column: parts.Column) bool {
            const shown = port.harness.frame(window);
            defer port.harness.ui.release(shown);
            const card = shown.rectOf(parts.cardId(serial)) orelse return false;
            const placed = shown.rectOf(parts.columnId(column)) orelse return false;
            return card.x >= placed.x and card.x + card.width <= placed.x + placed.width + 0.01;
        }
    };
}

fn middleOf(rect: zui.Rect) [2]f32 {
    return .{ rect.x + rect.width / 2, rect.y + rect.height / 2 };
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

test "a vessel dragged from Inbound to the Approach queue and cleared reaches Working cargo on the Schedule and her berth on the Harbour map, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const P = Port(kit);
        const parts = P.parts;
        var port: P = .{};
        try port.init(keepRules);
        defer port.deinit();
        const aster = for (port.snapshot().vesselList()) |vessel| {
            if (vessel.master_files_request) break vessel.serial;
        } else return error.NoVesselFilesItsOwnRequest;
        try testing.expect(port.view().submit(.{ .request_berth = .{ .vessel = aster, .eta = port.snapshot().vesselBySerial(aster).?.estimated_eta, .tugs = 2 } }));
        port.step(1);
        try port.drag(parts.cardId(aster), parts.columnListId(.inbound));
        port.step(1);
        try testing.expect(port.cardIn(aster, .inbound));

        try port.drag(parts.cardId(aster), parts.columnListId(.approach_queue));
        try port.harness.click(parts.clear_confirm_id);
        port.step(1);
        try testing.expectEqual(tour.port.Phase.cleared, port.phaseOf(aster).?);
        const berth = port.snapshot().vesselBySerial(aster).?.berth.?;

        try port.stepUntil(aster, .working, 16);
        try testing.expect(port.cardIn(aster, .working_cargo));

        const map = port.harness.settledFrame(.harbour_map, window);
        defer port.harness.ui.release(map);
        const drawn = map.rectOf(P.HarbourMap.vessel_id(aster)) orelse return error.NotOnTheMap;
        try testing.expect(map.rectOf(P.HarbourMap.berth_id(berth)).?.contains(middleOf(drawn)));
        try testing.expect(map.diagnostics.ok());
    }
}

test "a drop on the Approach queue the rules refuse says why and sends the port no command, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        const P = Port(kit);
        const parts = P.parts;
        var port: P = .{};
        try port.init(askTwentyMetresUnderTheKeel);
        defer port.deinit();
        const inbound = for (port.snapshot().vesselList()) |vessel| {
            if (vessel.phase == .accepted) break vessel.serial;
        } else return error.NoVesselInbound;
        try testing.expect(port.cardIn(inbound, .inbound));

        const sent = port.commandsSent();
        const hovering = try port.dragOver(parts.cardId(inbound), parts.columnListId(.approach_queue));
        try testing.expect(hovering.rectOf(parts.refusedDropId(.approach_queue)) != null);
        try testing.expect(textContaining(hovering, "No tide"));
        port.harness.ui.release(hovering);
        try port.drop(parts.columnListId(.approach_queue));
        const refused = port.harness.frame(window);
        defer port.harness.ui.release(refused);
        try testing.expect(refused.rectOf(parts.refusedDropId(.approach_queue)) != null);
        try testing.expect(refused.rectOf(parts.clear_dialog_id.child("panel")) == null);
        try testing.expectEqual(sent, port.commandsSent());
        try testing.expectEqual(tour.port.Phase.accepted, port.phaseOf(inbound).?);
    }
}

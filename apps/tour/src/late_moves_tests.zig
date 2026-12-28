const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

const kit = tests.KitFor(tests.renderers[0]);
const Frame = kit.Ui.Frame;

const windows = [_][2]f32{ tests.default_window, .{ 900, 700 } };
const scales = [_]f32{ 1, 1.25 };
const directions = std.enums.values(zui.ReadingDirection);
const Opening = enum { as_the_first_screen, from_another };

const Case = struct {
    screen: tour.Screen,
    window: [2]f32,
    scale: f32,
    direction: zui.ReadingDirection,
    opening: Opening,

    const count = kit.offered_screens.len * windows.len * scales.len * directions.len * std.enums.values(Opening).len;

    fn at(index: usize) Case {
        var rest = index;
        const screen = kit.offered_screens[taken(&rest, kit.offered_screens.len)];
        const window = windows[taken(&rest, windows.len)];
        const scale = scales[taken(&rest, scales.len)];
        const direction = directions[taken(&rest, directions.len)];
        return .{ .screen = screen, .window = window, .scale = scale, .direction = direction, .opening = @enumFromInt(rest) };
    }

    fn taken(rest: *usize, choices: usize) usize {
        defer rest.* /= choices;
        return rest.* % choices;
    }
};

const Excused = struct {
    screen: tour.Screen,
    exception: zui_testing.LateMoveException,
};

const by_its_size = "its marks are placed by its size, which only a finished frame has";
const by_its_room = "it takes the form its room allows, and only a finished frame has measured the room";
const by_the_view = "it declares what its view shows, and only a finished frame has measured the view";
const loads_from_its_first_frame = "a photograph's load begins in the frame that first shows it, and what stands in for it follows";
const asked_for_late = "the port sends a feed from the frame after a screen first reads it";

fn inside(screen: tour.Screen, part: zui.Id, because: []const u8) Excused {
    return .{ .screen = screen, .exception = .{ .part = .{ .inside = part }, .because = because } };
}

const excused = [_]Excused{
    inside(.dashboard, .of("dashboard.tide.chart"), by_its_size),
    inside(.telemetry, .of("telemetry.grid_chart"), by_its_size),
    inside(.telemetry, .of("status_bar"), asked_for_late),
    inside(.harbour_map, .of("status_bar"), asked_for_late),
    inside(.harbour_map, .of("harbour_map.map"), by_its_size),
    inside(.inspections, .of("inspections.grid"), by_the_view),
    inside(.inspections, .of("inspections.side"), loads_from_its_first_frame),
    inside(.manifests, .of("manifests.toolbar"), by_its_room),
    inside(.manifests, .of("manifests.containers"), by_the_view),
    inside(.vessels, .of("vessels.table"), by_the_view),
    inside(.incidents, .of("incidents.timeline"), by_its_room),
    inside(.cargo_flow, .of("cargo_flow.canvas"), by_its_size),
    inside(.voyage_plan, .of("captain.progress"), by_its_room),
    inside(.voyage_plan, .of("captain.speed_chart"), by_its_size),
    inside(.request_berth, .of("captain.tide_chart"), by_its_size),
};

var needed: [excused.len]std.atomic.Value(bool) = @splat(.init(false));

fn isExcused(screen: tour.Screen, frame: *const Frame, element: kit.Ui.Index) bool {
    for (zui_testing.scrollbar_exceptions) |exception| if (exception.covers(frame, element)) return true;
    for (excused, &needed) |one, *was_needed| if (one.screen == screen and one.exception.covers(frame, element)) {
        was_needed.store(true, .monotonic);
        return true;
    };
    return false;
}

const most_printed = 24;

/// Every frame is drawn at one instant, so what moves waited for a frame
/// rather than for time.
fn frameAtTheSameInstant(harness: *tests.Harness(kit), window: [2]f32) *const Frame {
    harness.frame_number -= 1;
    return harness.frame(window);
}

fn expectNoneMovesLate(_: void, index: usize) !void {
    const case: Case = .at(index);
    var harness: tests.Harness(kit) = .{ .scale = case.scale };
    try harness.init();
    defer harness.deinit();
    harness.tour.appearance.choices.reduced_motion = .all;
    harness.tour.settings.layout_direction = case.direction;
    if (case.opening == .from_another) harness.ui.release(harness.settledFrame(if (case.screen == .dashboard) .settings else .dashboard, case.window));
    harness.tour.show(case.screen);
    const first = harness.frame(case.window);
    defer harness.ui.release(first);
    var moved: usize = 0;
    for ([_][]const u8{ "second", "third" }) |later_name| {
        const later = frameAtTheSameInstant(&harness, case.window);
        defer harness.ui.release(later);
        const found = try zui_testing.findLateMoves(testing.allocator, first, later);
        defer testing.allocator.free(found);
        for (found) |move| {
            if (isExcused(case.screen, if (move.kind == .vanished) first else later, move.element)) continue;
            moved += 1;
            if (moved <= most_printed) std.debug.print("{t} {t}, {any}, at {d}, {t}, in the {s} frame: {f}\n", .{ case.screen, case.opening, case.window, case.scale, case.direction, later_name, move });
        }
    }
    try testing.expectEqual(0, moved);
}

test "nothing on a screen just opened moves or changes size a frame late, in either direction, in two windows, as the first screen or after another" {
    try zui_testing.expectEach(testing.io, Case.count, {}, expectNoneMovesLate);
    for (excused, &needed) |one, *was_needed| {
        errdefer std.debug.print("{t}: nothing of {any} moves late any more\n", .{ one.screen, one.exception.part });
        try testing.expect(was_needed.load(.monotonic));
    }
}

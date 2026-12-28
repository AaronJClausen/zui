const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const tests = @import("tests.zig");

const testing = std.testing;

const sizes = std.enums.values(zui.design.CornerSize);
const shapes = std.enums.values(zui.CornerShape);

fn expectNoChildCrossesACorner(_: void, corner_index: usize) !void {
    const size = sizes[corner_index / shapes.len];
    const shape = shapes[corner_index % shapes.len];
    const kit = tests.KitFor(tests.renderers[0]);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    var crossings: usize = 0;
    for (std.enums.values(zui.design.Spacing)) |spacing| for (std.enums.values(zui.design.TextSize)) |text_size| {
        harness.tour.appearance.choices.factors = .{ .corner_radius = size, .corner_shape = shape, .spacing = spacing, .text_size = text_size };
        for (kit.offered_screens) |screen| {
            const settled = harness.settledFrame(screen, tests.default_window);
            defer harness.ui.release(settled);
            const least_padding = harness.tour.appearance.tokens.space(.xs);
            var start: @TypeOf(settled.elementCount()) = 0;
            while (zui_testing.frame_queries.childAcrossCorner(settled, start, least_padding)) |crossing| : (start = crossing.container + 1) {
                const container = settled.inspect(crossing.container);
                const child = settled.inspect(crossing.child);
                std.debug.print("{t}, {t} corners, {t}, {t} text: on {t}, {x}'s child {x} at {d},{d} crosses its corner of radius {d}\n", .{ size, shape, spacing, text_size, screen, container.id, child.id, child.rect.x - container.rect.x, child.rect.y - container.rect.y, settled.drawnCornerRadius(crossing.container).top_left });
                crossings += 1;
            }
        }
    };
    try testing.expectEqual(0, crossings);
}

test "no child crosses its container's rounded corner on any screen, at every corner size and shape, spacing and text size" {
    try zui_testing.expectEach(testing.io, sizes.len * shapes.len, {}, expectNoChildCrossesACorner);
}

const TourKit = tests.KitFor(tests.renderers[0]);
const TourFrame = TourKit.Ui.Frame;
const within_corner = 6;

fn mouseAt(position: [2]f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = position, .at = .zero } } };
}

fn enclosesChildren(frame: *const TourFrame, element: TourKit.Ui.Index) bool {
    const decoration = frame.decorationOf(element) orelse return false;
    const nested = decoration.nested_corners orelse return false;
    return nested.lead == .children;
}

/// A point just inside the padding at each corner, where a child at the
/// corner is hovered.
fn pointsInsideCorners(bounds: zui.Rect, padding: zui.Edges) [4][2]f32 {
    const left = bounds.x + padding.left + within_corner;
    const right = bounds.x + bounds.width - padding.right - within_corner;
    const top = bounds.y + padding.top + within_corner;
    const bottom = bounds.y + bounds.height - padding.bottom - within_corner;
    return .{ .{ left, top }, .{ right, top }, .{ left, bottom }, .{ right, bottom } };
}

fn expectCornersHoldStillUnderThePointer(_: void, screen_index: usize) !void {
    const screen = TourKit.offered_screens[screen_index];
    var harness: tests.Harness(TourKit) = .{};
    try harness.init();
    defer harness.deinit();
    const settled = harness.settledFrame(screen, tests.default_window);
    const window: zui.Rect = .{ .width = tests.default_window[0], .height = tests.default_window[1] };
    var moved: usize = 0;
    for (0..settled.elementCount()) |index| {
        const element: TourKit.Ui.Index = @intCast(index);
        if (!enclosesChildren(settled, element)) continue;
        const container = settled.inspect(element);
        const resting = settled.drawnCornerRadius(element);
        for (pointsInsideCorners(container.rect, settled.layoutOf(element).padding)) |point| {
            if (!window.contains(point)) continue;
            for (0..2) |_| {
                const hovered = harness.frameWith(tests.default_window, &.{mouseAt(point)});
                defer harness.ui.release(hovered);
                const found = hovered.lookup(container.id) orelse continue;
                const drawn = hovered.drawnCornerRadius(found);
                if (std.meta.eql(resting, drawn)) continue;
                std.debug.print("on {t}, hovering {d},{d} changes the corners of {x} from {any} to {any}\n", .{ screen, point[0], point[1], container.id, resting, drawn });
                moved += 1;
            }
        }
    }
    harness.ui.release(settled);
    try testing.expectEqual(0, moved);
}

test "no container's corners change while the child at one is hovered, on any screen" {
    try zui_testing.expectEach(testing.io, TourKit.offered_screens.len, {}, expectCornersHoldStillUnderThePointer);
}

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

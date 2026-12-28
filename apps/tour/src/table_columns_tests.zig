const std = @import("std");
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

const windows = [_][2]f32{ tests.default_window, .{ 1100, 700 }, .{ 900, 700 } };
const text_scales = [_]f32{ 1, 1.5, 2 };
const table_count = 2;
const most_printed = 12;

fn TablesOn(comptime Renderer: type) type {
    return struct {
        const kit = tests.KitFor(Renderer);
        const Screens = @FieldType(tour.Tour(kit), "screens");

        const tables = [table_count]struct { screen: tour.Screen, id: zui.Id }{
            .{ .screen = .manifests, .id = @FieldType(Screens, "manifests").parts.table_id },
            .{ .screen = .vessels, .id = @FieldType(Screens, "vessels").parts.table_id },
        };

        fn expectColumnsLineUp(scales: []const f32, index: usize) !void {
            const table = tables[index % tables.len];
            const scale = scales[index / tables.len];
            var harness: tests.Harness(kit) = .{};
            try harness.init();
            defer harness.deinit();
            harness.scale = scale;
            harness.tour.appearance.choices.reduced_motion = .some;
            var off: usize = 0;
            for (windows) |window| for (std.enums.values(zui.design.Spacing)) |spacing| for (std.enums.values(zui.design.TextSize)) |text_size| for (text_scales) |text_scale| for (std.enums.values(zui.ReadingDirection)) |direction| {
                harness.tour.appearance.write(.spacing, spacing);
                harness.tour.appearance.write(.text_size, text_size);
                harness.tour.appearance.choices.text_scale = text_scale;
                harness.tour.settings.layout_direction = direction;
                const frame = harness.settledFrame(table.screen, window);
                defer harness.ui.release(frame);
                try testing.expect(!frame.diagnostics.exceeded.contains(.max_text_bytes));
                const found = try zui_testing.frame_queries.cellOffColumn(frame, table.id) orelse continue;
                off += 1;
                if (off <= most_printed) std.debug.print("{t}, {d} wide, {t} spacing, {t} text at {d}, {t}, at {d}: {any}\n", .{ table.screen, window[0], spacing, text_size, text_scale, direction, scale, found });
            };
            try testing.expectEqual(0, off);
        }
    };
}

test "every cell of the tour's tables starts and ends where its column's title does, at every window, spacing, text size and direction and at scales 1 to 2" {
    const scales: []const f32 = &zui_testing.reference_scales;
    try zui_testing.expectEach(testing.io, table_count * zui_testing.reference_scales.len, scales, TablesOn(tests.renderers[0]).expectColumnsLineUp);
}

test "every cell of the tour's tables starts and ends where its column's title does in a terminal's cells" {
    const scales: []const f32 = &.{1};
    try zui_testing.expectEach(testing.io, table_count, scales, TablesOn(tests.renderers[2]).expectColumnsLineUp);
}

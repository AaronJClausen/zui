const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;

const row_count = 1_000_000;
const row_height = 20;
const rows_declared = 48;
const page_padding = 13;
const page_gap = 7;
const title_height = 41;
const header_height = 21;
const footer_height = 23;

const ids = struct {
    const page = zui.Id.of("page");
    const table = zui.Id.of("table");
    const body = zui.Id.of("table.body");
};

fn spacer(ui: *Ui, height: f32) void {
    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(height) } } });
}

/// A page of a title, a table and a footer, its table a header above a
/// body that declares only the rows its scroll offset shows, between
/// spacers as tall as the rows it leaves out.
fn declareVirtualTablePage(ui: *Ui) void {
    const first_shown: u32 = @intFromFloat(@min(@floor(ui.scrollOffset(ids.body)[1] / row_height), row_count - rows_declared));
    ui.open(.{ .id = ids.page, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow }, .padding = .all(page_padding), .child_gap = page_gap } });
    spacer(ui, title_height);
    ui.open(.{ .id = ids.table, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow } } });
    spacer(ui, header_height);
    ui.open(.{ .id = ids.body, .scroll = .{ .vertical = true }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .grow } } });
    if (first_shown != 0) spacer(ui, @floatFromInt(first_shown * row_height));
    for (0..rows_declared) |_| spacer(ui, row_height);
    spacer(ui, @floatFromInt((row_count - first_shown - rows_declared) * row_height));
    ui.close();
    ui.close();
    spacer(ui, footer_height);
    ui.close();
}

fn expectVirtualTableFitsViewport(viewport: [2]f32, scale: f32) !void {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    const scroll_offsets = [_]f32{ 0, row_count * row_height / 2, std.math.inf(f32) };
    for (scroll_offsets) |scroll_offset| {
        harness.ui.setScrollOffset(ids.body, .{ 0, scroll_offset });
        for (0..2) |_| {
            harness.now = harness.now.addNanoseconds(support.frame_interval_ns);
            harness.ui.beginFrame(&.{ .params = .{ .now = harness.now, .viewport = viewport, .scale = @splat(scale) } });
            declareVirtualTablePage(&harness.ui);
            const frame = try harness.end();
            try testing.expectEqual(null, frame.sweep());

            const page = frame.rectOf(ids.page).?;
            try testing.expectEqual(viewport[1], page.height);
            const table_height = viewport[1] - 2 * page_padding - 2 * page_gap - title_height - footer_height;
            try testing.expectEqual(table_height, frame.rectOf(ids.table).?.height);
            try testing.expectEqual(table_height - header_height, frame.rectOf(ids.body).?.height);
        }
    }
}

test "a virtual table of a million rows fills a growing page exactly, in pixels and in cells" {
    try expectVirtualTableFitsViewport(.{ 1440, 900 }, 2);
    try expectVirtualTableFitsViewport(.{ 640, 384 }, 1);
}

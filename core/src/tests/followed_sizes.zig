const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const expectRect = support.expectRect;

const view: zui.Id = .of("view");
const content: zui.Id = .of("content");
const heading: zui.Id = .of("heading");
const row: zui.Id = .of("row");
const field: zui.Id = .of("field");
const list: zui.Id = .of("list");

const Rows = struct {
    count: usize,
    width: f32 = 0,
    view_size: [2]f32 = .{ 200, 95 },

    /// A heading over a view that scrolls both ways, each making room for a bar.
    fn declare(rows: Rows, ui: *Ui) void {
        ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(rows.view_size[0]) } } });
        defer ui.close();
        ui.open(.{ .id = heading, .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
        ui.padWhenOverflowing(view, .y, 12);
        ui.box(.{ .id = heading.child("title"), .layout = .{ .sizing = .grow_both } });
        ui.close();
        ui.open(.{ .id = view, .scroll = .both, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow, .height = .fixed(rows.view_size[1]) } } });
        defer ui.close();
        ui.open(.{ .id = content, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        defer ui.close();
        ui.padWhenOverflowing(view, .y, 12);
        ui.padWhenOverflowing(view, .x, 10);
        for (0..rows.count) |index| ui.box(.{ .id = row.indexedChild("at", index), .layout = .{ .sizing = .{ .width = .{ .rule = .grow, .amount = 1, .min = rows.width }, .height = .fixed(30) } } });
    }

    fn frame(rows: Rows, harness: *support.Harness) !*const Ui.Frame {
        rows.declare(harness.begin());
        return harness.end();
    }
};

test "room beside an overflowing view's content and its heading is made in the frame it overflows, and taken back in the frame it fits" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    for ([_]Rows{ .{ .count = 4 }, .{ .count = 3 }, .{ .count = 4 }, .{ .count = 4 } }) |rows| {
        const frame = try rows.frame(&harness);
        const width: f32 = if (rows.count == 4) 188 else 200;
        try expectRect(frame, heading.child("title"), 0, 0, width, 20);
        try expectRect(frame, row.indexedChild("at", 0), 0, 20, width, 30);
        try expectRect(frame, content, 0, 20, 200, @floatFromInt(30 * rows.count));
    }
}

test "room for one bar that makes the other axis overflow makes room for the other's too" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const beneath_makes_it_taller: Rows = .{ .count = 3, .width = 220 };
    const beside_makes_it_wider: Rows = .{ .count = 4, .width = 190 };
    for (0..2) |_| {
        const taller = try beneath_makes_it_taller.frame(&harness);
        try expectRect(taller, content, 0, 20, 232, 100);
        const wider = try beside_makes_it_wider.frame(&harness);
        try expectRect(wider, content, 0, 20, 202, 130);
    }
}

fn declareList(ui: *Ui, field_width: zui.Sizing, option: []const u8, list_first: bool) void {
    ui.open(.{ .layout = support.fixedColumn(300, 200) });
    defer ui.close();
    for ([_]bool{ list_first, !list_first }) |declares_list| {
        if (!declares_list) {
            ui.box(.{ .id = field, .layout = .{ .sizing = .{ .width = field_width, .height = .fixed(20) } } });
            continue;
        }
        ui.open(.{ .id = list, .floating = .{ .attach_to = .{ .element = field }, .attach_point = .bottom_left }, .layout = .{ .direction = .top_to_bottom } });
        defer ui.close();
        ui.keepAsWideAs(field);
        ui.open(.{ .id = row, .layout = .{ .sizing = .{ .width = .grow } } });
        ui.text(option, .{ .wrap = .none });
        ui.close();
    }
}

test "a list kept as wide as its field is so in its first frame and the frame the field changes, and wider where its content is" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    for ([_]bool{ false, true }) |list_first| {
        for ([_]zui.Sizing{ .fixed(120), .grow, .percent(0.5), .fixed(80), .fixed(80) }, [_]f32{ 120, 300, 150, 80, 80 }) |field_width, width| {
            declareList(harness.begin(), field_width, "abc", list_first);
            const frame = try harness.end();
            try expectRect(frame, list, 0, 20, width, 16);
            try expectRect(frame, row, 0, 20, width, 16);
        }
        declareList(harness.begin(), .fixed(40), "ten letter", list_first);
        try expectRect(try harness.end(), list, 0, 20, 80, 16);
    }
}

test "an element that follows one never declared keeps the lengths it was given" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = harness.begin();
    ui.open(.{ .id = list, .layout = .{ .sizing = .{ .width = .fitBetween(30, 100) }, .padding = .all(4) } });
    ui.keepAsWideAs(.of("absent"));
    ui.padWhenOverflowing(.of("absent"), .y, 12);
    ui.padWhenOverflowing(list, .y, 12);
    ui.close();
    try expectRect(try harness.end(), list, 0, 0, 30, 8);
}

test "followed lengths are whole device pixels, and a text cut in the room left is cut once" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    var first_bytes: ?u32 = null;
    for (0..3) |_| {
        harness.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 800, 600 }, .scale = .{ 1.25, 1.25 } } });
        const ui = &harness.ui;
        ui.open(.{ .id = view, .scroll = .{}, .layout = support.fixedColumn(101, 50) });
        ui.open(.{ .id = content, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
        ui.padWhenOverflowing(view, .y, 11);
        for (0..5) |_| {
            ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
            ui.text("a line much longer than its room", .{ .wrap = .ellipsis });
            ui.close();
        }
        ui.close();
        ui.close();
        const frame = try harness.end();
        const inside = frame.rectOf(content).?.width - frame.layoutOf(frame.lookup(content.hash).?).padding.right;
        try testing.expectApproxEqAbs(@round(inside * 1.25), inside * 1.25, 0.001);
        try testing.expect(frame.layoutOf(frame.lookup(content.hash).?).padding.right > 0);
        if (first_bytes) |bytes| try testing.expectEqual(bytes, frame.text_bytes_used) else first_bytes = frame.text_bytes_used;
    }
}

const TracedUi = zui.Context(.{
    .limits = .{ .max_elements = 16, .max_render_commands = 32 },
    .features = .{ .Tracer = support.RecordingTracer },
});

fn sizingsOf(ui: *TracedUi, row_count: usize) !usize {
    support.RecordingTracer.clear();
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 800, 600 } } });
    ui.open(.{ .id = view, .scroll = .{}, .layout = support.fixedColumn(100, 50) });
    ui.open(.{ .id = content, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .grow } } });
    ui.padWhenOverflowing(view, .y, 12);
    for (0..row_count) |_| ui.box(.{ .layout = support.fixedLayout(10, 30) });
    ui.close();
    ui.close();
    ui.release(ui.endFrame());
    var sizings: usize = 0;
    for (try support.RecordingTracer.recorded()) |mark| {
        if (mark.zone == .fit_widths and mark.edge == .begin) sizings += 1;
    }
    return sizings;
}

test "only a frame that changes a followed length is sized again" {
    var ui: TracedUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    for ([_]usize{ 1, 2, 2, 2, 1, 1 }, [_]usize{ 1, 2, 1, 1, 2, 1 }) |row_count, sizings| {
        try testing.expectEqual(sizings, try sizingsOf(&ui, row_count));
    }
}

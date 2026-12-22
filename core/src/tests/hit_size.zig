const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const Harness = support.Harness;

const ids = zui.ids(.{ "first", "second", "card", "inside", "edge", "plain" });

const swatch_side = 16;
const swatch_hit: [2]f32 = @splat(24);

fn swatch(ui: *Ui, id: zui.Id, hit_size: ?[2]f32) void {
    ui.box(.{ .id = id, .interactive = true, .hit_size = hit_size, .layout = .{ .sizing = .{ .width = .fixed(swatch_side), .height = .fixed(swatch_side) } } });
}

/// Two swatches at x 20 and 20 + 16 + `gap`, both at y 20 to 36.
fn neighbours(ui: *Ui, gap: f32, hit_size: ?[2]f32) void {
    ui.open(.{ .layout = .{ .padding = .all(20), .child_gap = gap } });
    swatch(ui, ids.first, hit_size);
    swatch(ui, ids.second, hit_size);
    ui.close();
}

fn hoveredAt(harness: *Harness, point: [2]f32, comptime declare: anytype, arguments: anytype) !*Ui {
    var ui = harness.beginWith(.{ .pointer = point });
    @call(.auto, declare, .{ui} ++ arguments);
    _ = try harness.end();
    ui = harness.beginWith(.{ .pointer = point });
    @call(.auto, declare, .{ui} ++ arguments);
    return ui;
}

test "a hit size grows the hit region past the box, leaving its layout and drawing alone" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = try hoveredAt(&harness, .{ 17, 28 }, neighbours, .{ 6, swatch_hit });
    try testing.expect(ui.hovered(ids.first));
    const frame = try harness.end();
    const first = frame.inspect(frame.lookup(ids.first.hash).?);
    try testing.expectEqual(zui.Rect{ .x = 20, .y = 20, .width = 16, .height = 16 }, first.rect);
    try testing.expectEqual(zui.Rect{ .x = 16, .y = 16, .width = 24, .height = 24 }, first.hit_rect);
    try testing.expectEqual(zui.Rect{ .x = 42, .y = 20, .width = 16, .height = 16 }, frame.rectOf(ids.second).?);
}

test "without a hit size the region is the box, as before" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = try hoveredAt(&harness, .{ 17, 28 }, neighbours, .{ 6, null });
    try testing.expect(!ui.hovered(ids.first));
    const frame = try harness.end();
    const first = frame.inspect(frame.lookup(ids.first.hash).?);
    try testing.expectEqual(first.rect, first.hit_rect);
}

test "where two hit sizes overlap, the pointer goes to the nearer box, a tie to the later" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const Case = struct { x: f32, first: bool };
    for ([_]Case{ .{ .x = 38.5, .first = true }, .{ .x = 39.5, .first = false }, .{ .x = 39, .first = false }, .{ .x = 41, .first = false } }) |case| {
        const ui = try hoveredAt(&harness, .{ case.x, 28 }, neighbours, .{ 6, swatch_hit });
        try testing.expectEqual(case.first, ui.hovered(ids.first));
        try testing.expectEqual(!case.first, ui.hovered(ids.second));
        _ = try harness.end();
    }
}

test "a hit size never reaches over a neighbour's drawn box" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = try hoveredAt(&harness, .{ 39, 28 }, neighbours, .{ 2, swatch_hit });
    try testing.expect(ui.hovered(ids.second));
    try testing.expect(!ui.hovered(ids.first));
    _ = try harness.end();
}

fn cardWithSwatch(ui: *Ui) void {
    ui.open(.{ .id = ids.card, .interactive = true, .layout = .{ .padding = .all(10) } });
    swatch(ui, ids.inside, swatch_hit);
    ui.close();
}

test "a hit size reaches over the box of an element it lies inside" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    const ui = try hoveredAt(&harness, .{ 7, 18 }, cardWithSwatch, .{});
    try testing.expect(ui.hovered(ids.inside));
    try testing.expect(ui.hovered(ids.card));
    _ = try harness.end();
}

fn clippedSwatch(ui: *Ui) void {
    ui.open(.{ .layout = .{ .padding = .all(20) } });
    ui.open(.{ .clip = .both });
    swatch(ui, ids.edge, swatch_hit);
    ui.close();
    ui.close();
}

test "a clip cuts a hit size" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = try hoveredAt(&harness, .{ 18, 28 }, clippedSwatch, .{});
    try testing.expect(!ui.hovered(ids.edge));
    _ = try harness.end();
    ui = try hoveredAt(&harness, .{ 21, 28 }, clippedSwatch, .{});
    try testing.expect(ui.hovered(ids.edge));
    _ = try harness.end();
}

test "a press across a hit size clicks the element" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var ui = harness.beginWith(.{});
    neighbours(ui, 6, swatch_hit);
    _ = try harness.end();
    ui = harness.beginWith(.{ .pointer = .{ 17, 17 }, .buttons = support.primaryDown() });
    neighbours(ui, 6, swatch_hit);
    _ = try harness.end();
    ui = harness.beginWith(.{ .pointer = .{ 17, 17 } });
    try testing.expect(ui.clicked(ids.first));
    neighbours(ui, 6, swatch_hit);
    _ = try harness.end();
}

const SemanticUi = zui.Context(.{
    .limits = .{ .max_elements = 8, .max_text_bytes = 64, .max_depth = 4, .max_render_commands = 16, .measure_cache_entries = 16 },
    .Text = support.FixedMetricsText,
    .features = .{ .semantics = true },
});

test "an element's accessible bounds are its hit region" {
    var text: support.FixedMetricsText = .{};
    var ui: SemanticUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&support.record(.zero, &.{}));
    ui.open(.{ .layout = .{ .padding = .all(20) } });
    ui.box(.{ .id = ids.first, .focusable = true, .hit_size = swatch_hit, .layout = .{ .sizing = .{ .width = .fixed(swatch_side), .height = .fixed(swatch_side) } }, .semantics = .{ .role = .button, .label = "Swatch" } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(zui.Rect{ .x = 16, .y = 16, .width = 24, .height = 24 }, frame.semantics()[0].bounds);
}

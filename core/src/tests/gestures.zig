//! Gestures are arbitrated against the previous frame's hit regions, so each
//! test declares a frame before the one whose input it checks.

const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Ui = support.Ui;
const Harness = support.Harness;

const list: zui.Id = .of("list");
const carousel: zui.Id = .of("carousel");
const button: zui.Id = .of("button");
const slider: zui.Id = .of("slider");
const map: zui.Id = .of("map");

fn fixed(width: f32, height: f32) zui.Layout {
    return .{ .sizing = .{ .width = .fixed(width), .height = .fixed(height) } };
}

/// A 200×300 list that scrolls vertically over 1,100 units of rows: a
/// carousel 100 tall at the top, scrolling horizontally over five 150-wide
/// cards, then a button and a slider 50 tall each, then filler.
fn feed(ui: *Ui) void {
    ui.open(.{ .id = list, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200), .height = .fixed(300) } } });
    ui.open(.{ .id = carousel, .scroll = .{ .horizontal = true, .vertical = false }, .layout = fixed(200, 100) });
    for (0..5) |_| ui.box(.{ .layout = fixed(150, 100) });
    ui.close();
    ui.box(.{ .id = button, .interactive = true, .layout = fixed(200, 50) });
    ui.box(.{ .id = slider, .gestures = .{ .pan = .horizontal }, .layout = fixed(200, 50) });
    for (0..9) |_| ui.box(.{ .layout = fixed(200, 100) });
    ui.close();
}

fn frame(harness: *Harness, events: []const zui.Event) !*Ui {
    const ui = harness.beginEvents(events);
    feed(ui);
    _ = try harness.end();
    return ui;
}

fn down(finger: u32, position: [2]f32) zui.Event {
    return .{ .pointer_down = .{ .pointer = support.touch(finger, position) } };
}

fn move(finger: u32, position: [2]f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = support.touch(finger, position) } };
}

fn up(finger: u32, position: [2]f32) zui.Event {
    return .{ .pointer_up = .{ .pointer = support.touch(finger, position) } };
}

test "a vertical drag on a horizontal carousel scrolls the list it is in" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    _ = try frame(&harness, &.{ down(1, .{ 100, 80 }), move(1, .{ 102, 60 }), move(1, .{ 103, 40 }) });
    var ui = try frame(&harness, &.{up(1, .{ 103, 40 })});
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(list));
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(carousel));

    _ = try frame(&harness, &.{ down(1, .{ 150, 50 }), move(1, .{ 120, 52 }), move(1, .{ 90, 53 }) });
    ui = try frame(&harness, &.{up(1, .{ 90, 53 })});
    try testing.expectEqual([2]f32{ 60, 0 }, ui.scrollOffset(carousel));
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(list));
}

test "a pan reports what it moved, and the list scrolls in the frame of the move" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    const ui = harness.beginEvents(&.{ down(1, .{ 100, 200 }), move(1, .{ 100, 170 }) });
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 0, -30 } }, ui.manipulation(list).?);
    try testing.expectEqual([2]f32{ 0, 30 }, ui.scrollOffset(list));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(carousel));
    feed(ui);
    _ = try harness.end();
}

test "a tap on a button in a list clicks it, and a drag scrolls the list instead" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var ui = try frame(&harness, &.{ down(1, .{ 100, 125 }), move(1, .{ 103, 128 }), up(1, .{ 103, 128 }) });
    try testing.expect(ui.clicked(button));

    ui = try frame(&harness, &.{ down(1, .{ 100, 125 }), move(1, .{ 100, 122 }) });
    try testing.expect(ui.pressed(button)); // within the slop, it could still be a tap
    ui = try frame(&harness, &.{move(1, .{ 100, 90 })});
    try testing.expect(!ui.pressed(button));
    try testing.expectEqual([2]f32{ 0, 35 }, ui.scrollOffset(list));
    ui = try frame(&harness, &.{up(1, .{ 100, 90 })});
    try testing.expect(!ui.clicked(button));
}

test "a slider in a drag-scrolled list keeps a horizontal drag and gives up a vertical one" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var ui = try frame(&harness, &.{ down(1, .{ 50, 175 }), move(1, .{ 80, 177 }) });
    try testing.expect(ui.pressed(slider));
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 30, 0 } }, ui.manipulation(slider).?);
    ui = try frame(&harness, &.{move(1, .{ 90, 140 })});
    try testing.expect(ui.pressed(slider)); // the axis stays locked
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 10, 0 } }, ui.manipulation(slider).?);
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));
    ui = try frame(&harness, &.{up(1, .{ 90, 140 })});
    try testing.expect(!ui.clicked(slider)); // a pan is not a tap

    ui = try frame(&harness, &.{ down(1, .{ 50, 175 }), move(1, .{ 52, 150 }) });
    try testing.expect(!ui.pressed(slider));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(slider));
    try testing.expectEqual([2]f32{ 0, 25 }, ui.scrollOffset(list));
    _ = try frame(&harness, &.{up(1, .{ 52, 150 })});
}

test "a drag toward a list's end it has reached goes to the list around it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    harness.ui.setScrollOffset(carousel, .{ 530, 0 });
    _ = try frame(&harness, &.{});
    var ui = try frame(&harness, &.{ down(1, .{ 100, 50 }), move(1, .{ 60, 50 }) });
    try testing.expectEqual([2]f32{ 550, 0 }, ui.scrollOffset(carousel)); // clamped to its end
    ui = try frame(&harness, &.{up(1, .{ 60, 50 })});

    // Left would move the carousel past its end; the list does not pan
    // horizontally, so nothing takes the pointer.
    ui = try frame(&harness, &.{ down(1, .{ 100, 50 }), move(1, .{ 60, 50 }) });
    try testing.expectEqual([2]f32{ 550, 0 }, ui.scrollOffset(carousel));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(carousel));
    _ = try frame(&harness, &.{up(1, .{ 60, 50 })});

    // Down would move the list before its start.
    ui = try frame(&harness, &.{ down(1, .{ 100, 200 }), move(1, .{ 100, 260 }) });
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(list));
    _ = try frame(&harness, &.{up(1, .{ 100, 260 })});
}

test "the mouse scrolls a list with the wheel, not by dragging" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    const at: [2]f32 = .{ 100, 200 };
    var ui = try frame(&harness, &.{
        .{ .pointer_move = .{ .pointer = support.mouse(at) } },
        .{ .pointer_down = .{ .pointer = support.mouse(at) } },
        .{ .pointer_move = .{ .pointer = support.mouse(.{ 100, 150 }) } },
        .{ .pointer_up = .{ .pointer = support.mouse(.{ 100, 150 }) } },
    });
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));

    ui = try frame(&harness, &.{.{ .wheel = .{ .position = at, .delta = .{ 0, 40 }, .at = .zero } }});
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(list));
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 0, -40 } }, ui.manipulation(list).?);
}

/// A 400×300 map that pans on both axes, with a pin button on it.
fn mapView(ui: *Ui) void {
    ui.open(.{ .id = map, .gestures = .{ .pan = .both }, .layout = fixed(400, 300) });
    ui.box(.{ .id = button, .interactive = true, .layout = fixed(40, 40) });
    ui.close();
}

fn mapFrame(harness: *Harness, events: []const zui.Event) !*Ui {
    const ui = harness.beginEvents(events);
    mapView(ui);
    _ = try harness.end();
    return ui;
}

test "an element that pans on both axes follows the pointer freely, the wheel too" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try mapFrame(&harness, &.{});
    const start: [2]f32 = .{ 200, 150 };
    var ui = try mapFrame(&harness, &.{
        .{ .pointer_move = .{ .pointer = support.mouse(start) } },
        .{ .pointer_down = .{ .pointer = support.mouse(start) } },
        .{ .pointer_move = .{ .pointer = support.mouse(.{ 210, 160 }) } },
        .{ .pointer_move = .{ .pointer = support.mouse(.{ 230, 140 }) } },
    });
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 30, -10 } }, ui.manipulation(map).?);
    try testing.expect(ui.pressed(map));
    try testing.expect(ui.hovered(map));
    ui = try mapFrame(&harness, &.{.{ .pointer_up = .{ .pointer = support.mouse(.{ 230, 140 }) } }});
    try testing.expect(!ui.clicked(map));

    ui = try mapFrame(&harness, &.{.{ .wheel = .{ .position = start, .delta = .{ 5, 20 }, .at = .zero } }});
    try testing.expectEqual(zui.Manipulation{ .translation = .{ -5, -20 } }, ui.manipulation(map).?);
}

test "a press on a button on a map clicks it within the slop, and pans the map past it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try mapFrame(&harness, &.{});
    var ui = try mapFrame(&harness, &.{ down(1, .{ 20, 20 }), move(1, .{ 24, 23 }), up(1, .{ 24, 23 }) });
    try testing.expect(ui.clicked(button));
    try testing.expect(!ui.clicked(map));

    ui = try mapFrame(&harness, &.{ down(1, .{ 20, 20 }), move(1, .{ 60, 20 }), up(1, .{ 60, 20 }) });
    try testing.expect(!ui.clicked(button));
    try testing.expectEqual(zui.Manipulation{ .translation = .{ 40, 0 } }, ui.manipulation(map).?);
}

test "without the feature, gestures are ignored and a touch drag scrolls nothing" {
    const PlainUi = zui.Context(.{ .features = .{ .gestures = false } });
    var ui = try PlainUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    var now: zui.Instant = .zero;
    for (0..3) |frame_number| {
        now = now.addNanoseconds(support.frame_interval_ns);
        const events: []const zui.Event = if (frame_number == 1) &.{ down(1, .{ 100, 200 }), move(1, .{ 100, 150 }) } else &.{};
        ui.beginFrame(&.{ .params = .{ .now = now, .viewport = .{ 800, 600 } }, .events = events });
        ui.open(.{ .id = list, .scroll = .{}, .gestures = .{ .pan = .both }, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200), .height = .fixed(300) } } });
        ui.box(.{ .layout = fixed(200, 1000) });
        ui.close();
        if (frame_number == 2) {
            try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));
            try testing.expect(!ui.hovered(list));
        }
        ui.release(ui.endFrame());
    }
    try testing.expectEqual(0, @sizeOf(@FieldType(PlainUi.Frame, "gestures")));
}

const atlas: zui.Id = .of("atlas");
const places: zui.Id = .of("places");
const place: zui.Id = .of("place");

/// A 400×400 map that pans and zooms, with a list of places 200×200 at
/// (100, 100) that scrolls over 600 units and starts with a 50-tall button.
fn atlasView(ui: *Ui) void {
    ui.open(.{ .id = atlas, .gestures = .{ .pan = .both, .zoom = true }, .layout = .{ .sizing = .{ .width = .fixed(400), .height = .fixed(400) }, .padding = .all(100) } });
    ui.open(.{ .id = places, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200), .height = .fixed(200) } } });
    ui.box(.{ .id = place, .interactive = true, .layout = fixed(200, 50) });
    ui.box(.{ .layout = fixed(200, 550) });
    ui.close();
    ui.close();
}

fn atlasFrame(harness: *Harness, events: []const zui.Event) !*Ui {
    const ui = harness.beginEvents(events);
    atlasView(ui);
    _ = try harness.end();
    return ui;
}

fn expectManipulation(expected: zui.Manipulation, actual: ?zui.Manipulation) !void {
    const moved = actual orelse return error.NotManipulated;
    const tolerance = 1e-4;
    try testing.expectApproxEqAbs(expected.translation[0], moved.translation[0], tolerance);
    try testing.expectApproxEqAbs(expected.translation[1], moved.translation[1], tolerance);
    try testing.expectApproxEqAbs(expected.scale, moved.scale, tolerance);
    try testing.expectApproxEqAbs(expected.rotation, moved.rotation, tolerance);
    try testing.expectApproxEqAbs(expected.pivot[0], moved.pivot[0], tolerance);
    try testing.expectApproxEqAbs(expected.pivot[1], moved.pivot[1], tolerance);
}

test "a button in a list in a zoomable map: a tap clicks it, and each motion goes to its own element" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try atlasFrame(&harness, &.{});
    var ui = try atlasFrame(&harness, &.{ down(1, .{ 150, 125 }), up(1, .{ 150, 125 }) });
    try testing.expect(ui.clicked(place));

    ui = try atlasFrame(&harness, &.{ down(1, .{ 150, 140 }), move(1, .{ 150, 100 }), up(1, .{ 150, 100 }) });
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(places));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(atlas));
    try testing.expect(!ui.clicked(place));

    ui = try atlasFrame(&harness, &.{ down(1, .{ 150, 140 }), move(1, .{ 190, 150 }), up(1, .{ 190, 150 }) });
    try expectManipulation(.{ .translation = .{ 40, 10 } }, ui.manipulation(atlas));
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(places));

    ui = try atlasFrame(&harness, &.{ down(1, .{ 120, 125 }), down(2, .{ 180, 125 }) });
    try testing.expect(!ui.pressed(place));
    ui = try atlasFrame(&harness, &.{ move(1, .{ 100, 125 }), move(2, .{ 200, 125 }) });
    try expectManipulation(.{ .translation = .{ 0, 0 }, .scale = 100.0 / 60.0, .pivot = .{ 150, 125 } }, ui.manipulation(atlas));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(places));
    ui = try atlasFrame(&harness, &.{ up(1, .{ 100, 125 }), up(2, .{ 200, 125 }) });
    try testing.expect(!ui.clicked(place));
    try testing.expect(!ui.clicked(atlas));
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(places));
}

test "a pinch that starts on a list goes to the map around it" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try atlasFrame(&harness, &.{});
    var ui = try atlasFrame(&harness, &.{ down(1, .{ 150, 200 }), move(1, .{ 150, 170 }) });
    try testing.expectEqual([2]f32{ 0, 30 }, ui.scrollOffset(places)); // one finger scrolls the list
    ui = try atlasFrame(&harness, &.{ down(2, .{ 150, 260 }), move(1, .{ 150, 150 }), move(2, .{ 150, 280 }) });
    try testing.expectEqual([2]f32{ 0, 30 }, ui.scrollOffset(places));
    try expectManipulation(.{ .translation = .{ 0, 0 }, .scale = 130.0 / 90.0, .pivot = .{ 150, 215 } }, ui.manipulation(atlas));

    // Lifting one finger leaves the other panning the map.
    ui = try atlasFrame(&harness, &.{ up(1, .{ 150, 150 }), move(2, .{ 170, 290 }) });
    try expectManipulation(.{ .translation = .{ 20, 10 } }, ui.manipulation(atlas));
    try testing.expectEqual([2]f32{ 0, 30 }, ui.scrollOffset(places));
    _ = try atlasFrame(&harness, &.{up(2, .{ 170, 290 })});
}

test "two pointers turning about each other rotate the map clockwise" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try atlasFrame(&harness, &.{});
    _ = try atlasFrame(&harness, &.{ down(1, .{ 120, 200 }), down(2, .{ 180, 200 }) });
    const ui = try atlasFrame(&harness, &.{ move(1, .{ 150, 170 }), move(2, .{ 150, 230 }) });
    try expectManipulation(.{ .translation = .{ 0, 0 }, .rotation = std.math.pi / 2.0, .pivot = .{ 150, 200 } }, ui.manipulation(atlas));
    _ = try atlasFrame(&harness, &.{ up(1, .{ 150, 170 }), up(2, .{ 150, 230 }) });
}

fn wheelAt(position: [2]f32, delta_y: f32, modifiers: zui.Modifiers) zui.Event {
    return .{ .wheel = .{ .position = position, .delta = .{ 0, delta_y }, .unit = .steps, .modifiers = modifiers, .at = .zero } };
}

test "Control and the wheel zoom the map around a list about the wheel, and scroll what does not zoom" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try atlasFrame(&harness, &.{});
    var ui = try atlasFrame(&harness, &.{wheelAt(.{ 150, 200 }, 1, .{})});
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(places));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(atlas));

    ui = try atlasFrame(&harness, &.{ wheelAt(.{ 150, 200 }, -1, .{ .control = true }), wheelAt(.{ 160, 210 }, -1, .{ .control = true }) });
    try expectManipulation(.{ .scale = zui.Wheel.zoom_per_step * zui.Wheel.zoom_per_step, .pivot = .{ 160, 210 } }, ui.manipulation(atlas));
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(places));

    var coasting = wheelAt(.{ 150, 200 }, 1, .{ .control = true });
    coasting.wheel.phase = .momentum;
    ui = try atlasFrame(&harness, &.{coasting});
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(atlas));
    try testing.expectEqual([2]f32{ 0, 80 }, ui.scrollOffset(places));

    var plain: Harness = .{};
    try plain.init();
    defer plain.deinit();
    _ = try frame(&plain, &.{});
    ui = try frame(&plain, &.{wheelAt(.{ 100, 200 }, 1, .{ .control = true })});
    try testing.expectEqual([2]f32{ 0, 40 }, ui.scrollOffset(list));
}

fn pinchAt(phase: zui.OsGesture.Phase, position: [2]f32, scale: f32, rotation: f32) zui.Event {
    return .{ .os_gesture = .{ .kind = .pinch, .phase = phase, .position = position, .fingers = 2, .scale = scale, .rotation = rotation, .at = .zero } };
}

test "a touchpad's pinch zooms the map it began on by what changed since the last event, until it ends" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try atlasFrame(&harness, &.{});
    var ui = try atlasFrame(&harness, &.{ pinchAt(.began, .{ 150, 200 }, 1, 0), pinchAt(.changed, .{ 150, 200 }, 1.5, 0.25) });
    try expectManipulation(.{ .scale = 1.5, .rotation = 0.25, .pivot = .{ 150, 200 } }, ui.manipulation(atlas));
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(places));

    var moved = pinchAt(.changed, .{ 600, 200 }, 3, 0.5);
    moved.os_gesture.translation = .{ 7, -3 };
    ui = try atlasFrame(&harness, &.{moved});
    try expectManipulation(.{ .translation = .{ 7, -3 }, .scale = 2, .rotation = 0.25, .pivot = .{ 600, 200 } }, ui.manipulation(atlas));

    ui = try atlasFrame(&harness, &.{pinchAt(.changed, .{ 150, 200 }, 0, 0.5)});
    try testing.expectEqual(@as(f32, 1), ui.manipulation(atlas).?.scale);
    ui = try atlasFrame(&harness, &.{ pinchAt(.ended, .{ 150, 200 }, 1, 0), pinchAt(.changed, .{ 150, 200 }, 5, 0) });
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(atlas));
    ui = try atlasFrame(&harness, &.{ pinchAt(.began, .{ 600, 200 }, 1, 0), pinchAt(.changed, .{ 150, 200 }, 2, 0) });
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(atlas));
    try testing.expectEqual(@as(usize, 2), ui.osGestures().len);
}

test "the environment sets how far a press moves before it pans" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var ui = try frame(&harness, &.{ .{ .environment = .{ .drag_threshold = 30 } }, down(1, .{ 100, 125 }), move(1, .{ 100, 100 }) });
    try testing.expect(ui.pressed(button));
    ui = try frame(&harness, &.{move(1, .{ 100, 90 })});
    try testing.expect(!ui.pressed(button));
    try testing.expectEqual([2]f32{ 0, 35 }, ui.scrollOffset(list));
    ui = try frame(&harness, &.{up(1, .{ 100, 90 })});

    ui = try frame(&harness, &.{ .{ .environment = .{ .drag_threshold = 0 } }, down(1, .{ 100, 90 }), move(1, .{ 100, 90 }) });
    try testing.expect(ui.pressed(button));
    ui = try frame(&harness, &.{move(1, .{ 100, 89 })});
    try testing.expectEqual([2]f32{ 0, 36 }, ui.scrollOffset(list));
}

test "two pointers on an element that does not zoom each do what one would" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var ui = try frame(&harness, &.{ down(1, .{ 150, 50 }), down(2, .{ 100, 250 }), move(1, .{ 110, 50 }), move(2, .{ 100, 220 }) });
    try testing.expectEqual([2]f32{ 40, 0 }, ui.scrollOffset(carousel));
    try testing.expectEqual([2]f32{ 0, 30 }, ui.scrollOffset(list));
    ui = try frame(&harness, &.{ up(1, .{ 110, 50 }), up(2, .{ 100, 220 }) });
}

const single: zui.Id = .of("single");
const double: zui.Id = .of("double");
const held: zui.Id = .of("held");
const dialog: zui.Id = .of("dialog");

/// `single` at (0, 0) and `double`, which accepts double taps, at
/// (100, 0), both 100×40; `held`, which accepts a long press, 200×50 at
/// (0, 40); all three in a dialog's focus scope.
fn photoActions(ui: *Ui) void {
    ui.open(.{ .id = dialog, .focus_scope = true, .layout = .{ .direction = .top_to_bottom } });
    ui.open(.{});
    ui.box(.{ .id = single, .focusable = true, .layout = fixed(100, 40) });
    ui.box(.{ .id = double, .focusable = true, .gestures = .{ .double_tap = true }, .layout = fixed(100, 40) });
    ui.close();
    ui.box(.{ .id = held, .gestures = .{ .long_press = true }, .layout = fixed(200, 50) });
    ui.close();
}

fn actionsFrame(harness: *Harness, events: []const zui.Event) !*Ui {
    const ui = harness.beginEvents(events);
    photoActions(ui);
    _ = try harness.end();
    return ui;
}

/// A finger at `position` when the harness's last frame began.
fn fingerNow(harness: *const Harness, position: [2]f32) zui.Pointer {
    return .{ .id = @enumFromInt(1), .kind = .touch, .position = position, .at = harness.now };
}

fn tapAt(harness: *const Harness, position: [2]f32) [2]zui.Event {
    return .{ .{ .pointer_down = .{ .pointer = fingerNow(harness, position) } }, .{ .pointer_up = .{ .pointer = fingerNow(harness, position) } } };
}

test "a press held still asks for the context menu once it is due, and is not a tap" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try actionsFrame(&harness, &.{});
    const pressed_at = harness.now;
    var ui = try actionsFrame(&harness, &.{.{ .pointer_down = .{ .pointer = fingerNow(&harness, .{ 50, 60 }) } }});
    const due = pressed_at.addSeconds((zui.Environment{}).long_press_seconds);
    try testing.expectEqual(zui.NextFrame{ .at = due }, ui.nextFrame());

    var requests: u32 = 0;
    while (harness.now.isBefore(due.addSeconds(0.1))) {
        ui = try actionsFrame(&harness, &.{});
        if (ui.contextRequested(held)) {
            requests += 1;
            try testing.expect(!harness.now.isBefore(due));
        }
    }
    try testing.expectEqual(@as(u32, 1), requests);
    ui = try actionsFrame(&harness, &.{.{ .pointer_up = .{ .pointer = fingerNow(&harness, .{ 50, 60 }) } }});
    try testing.expect(!ui.clicked(held));
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());
}

test "a long press released in the frame it falls due still asks for the menu, and a short one taps" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try actionsFrame(&harness, &.{});
    var down_pointer = fingerNow(&harness, .{ 50, 60 });
    var up_pointer = down_pointer;
    up_pointer.at = down_pointer.at.addSeconds(0.6);
    var ui = try actionsFrame(&harness, &.{ .{ .pointer_down = .{ .pointer = down_pointer } }, .{ .pointer_up = .{ .pointer = up_pointer } } });
    try testing.expect(ui.contextRequested(held));
    try testing.expect(!ui.clicked(held));

    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 50, 60 }));
    try testing.expect(ui.clicked(held));
    try testing.expect(!ui.contextRequested(held));

    // Moving past the slop is not holding still.
    down_pointer = fingerNow(&harness, .{ 50, 60 });
    ui = try actionsFrame(&harness, &.{ .{ .pointer_down = .{ .pointer = down_pointer } }, .{ .pointer_move = .{ .pointer = fingerNow(&harness, .{ 80, 60 }) } } });
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());
    harness.now = harness.now.addSeconds(1);
    ui = try actionsFrame(&harness, &.{.{ .pointer_up = .{ .pointer = fingerNow(&harness, .{ 80, 60 }) } }});
    try testing.expect(!ui.contextRequested(held));
}

test "a double tap next to a single tap: one clicks at once, the other waits for a second tap" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try actionsFrame(&harness, &.{});
    var ui = try actionsFrame(&harness, &tapAt(&harness, .{ 50, 20 }));
    try testing.expect(ui.clicked(single));
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());

    const tapped_at = harness.now;
    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    try testing.expect(!ui.clicked(double));
    const due = tapped_at.addSeconds((zui.Environment{}).double_click_seconds);
    try testing.expectEqual(zui.NextFrame{ .at = due }, ui.nextFrame());
    var clicks: u32 = 0;
    while (harness.now.isBefore(due.addSeconds(0.1))) {
        ui = try actionsFrame(&harness, &.{});
        if (ui.clicked(double)) clicks += 1;
        try testing.expect(!ui.doubleTapped(double));
    }
    try testing.expectEqual(@as(u32, 1), clicks);

    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 152, 22 }));
    try testing.expect(ui.doubleTapped(double));
    try testing.expect(!ui.clicked(double));
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());
    for (0..30) |_| {
        ui = try actionsFrame(&harness, &.{});
        try testing.expect(!ui.clicked(double));
        try testing.expect(!ui.doubleTapped(double));
    }

    // A second tap after the window is a click of its own, late.
    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    harness.now = harness.now.addSeconds(0.5);
    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    try testing.expect(ui.clicked(double));
    try testing.expect(!ui.doubleTapped(double));
}

test "the environment sets how long a long press and a double tap wait" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try actionsFrame(&harness, &.{ .{ .environment = .{ .long_press_seconds = 2 } }, .{ .environment = .{ .double_click_seconds = 1 } } });
    const pressed_at = harness.now;
    var ui = try actionsFrame(&harness, &.{.{ .pointer_down = .{ .pointer = fingerNow(&harness, .{ 50, 60 }) } }});
    try testing.expectEqual(zui.NextFrame{ .at = pressed_at.addSeconds(2) }, ui.nextFrame());
    harness.now = pressed_at.addSeconds(1.9);
    ui = try actionsFrame(&harness, &.{});
    try testing.expect(!ui.contextRequested(held));
    harness.now = pressed_at.addSeconds(2);
    ui = try actionsFrame(&harness, &.{});
    try testing.expect(ui.contextRequested(held));
    _ = try actionsFrame(&harness, &.{.{ .pointer_up = .{ .pointer = fingerNow(&harness, .{ 50, 60 }) } }});

    const tapped_at = harness.now;
    _ = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    harness.now = tapped_at.addSeconds(0.9);
    ui = try actionsFrame(&harness, &tapAt(&harness, .{ 150, 20 }));
    try testing.expect(ui.doubleTapped(double));
}

test "a right click and the menu key ask for the context menu; Escape dismisses; arrows adjust and navigate" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try actionsFrame(&harness, &.{});
    const at = support.mouse(.{ 50, 20 });
    var ui = try actionsFrame(&harness, &.{
        .{ .pointer_move = .{ .pointer = at } },
        .{ .pointer_down = .{ .pointer = at, .button = .secondary } },
        .{ .pointer_up = .{ .pointer = at, .button = .secondary } },
    });
    try testing.expect(ui.contextRequested(single));
    try testing.expect(!ui.clicked(single));

    harness.ui.requestFocus(single);
    ui = try actionsFrame(&harness, &.{});
    try testing.expect(!ui.contextRequested(single));
    const key = struct {
        fn down(pressed: zui.Key) zui.Event {
            return .{ .key_down = .{ .key = pressed, .at = .zero } };
        }
    }.down;
    ui = try actionsFrame(&harness, &.{key(.menu)});
    try testing.expect(ui.contextRequested(single));

    ui = try actionsFrame(&harness, &.{ key(.right), key(.right), key(.left), key(.down) });
    try testing.expectEqual(@as(?i32, 0), ui.adjusted(single));
    try testing.expectEqual(@as(?zui.NavigationDirection, .down), ui.navigated(single));
    try testing.expectEqual(@as(?i32, null), ui.adjusted(double));
    ui = try actionsFrame(&harness, &.{key(.up)});
    try testing.expectEqual(@as(?i32, 1), ui.adjusted(single));
    ui = try actionsFrame(&harness, &.{key(.enter)});
    try testing.expectEqual(@as(?i32, null), ui.adjusted(single));
    try testing.expectEqual(@as(?zui.NavigationDirection, null), ui.navigated(single));

    ui = try actionsFrame(&harness, &.{key(.escape)});
    try testing.expect(ui.dismissed(single));
    try testing.expect(ui.dismissed(dialog));
    try testing.expect(!ui.dismissed(double));
}

/// Touch events of one finger at instants `step_ms` apart from `start`:
/// down at the first point, moves through the rest, and up at the last.
fn flick(start: zui.Instant, step_ms: u64, points: []const [2]f32, buffer: []zui.Event) []const zui.Event {
    for (points, 0..) |point, index| {
        const pointer: zui.Pointer = .{ .id = @enumFromInt(1), .kind = .touch, .position = point, .at = start.addNanoseconds(index * step_ms * std.time.ns_per_ms) };
        buffer[index] = if (index == 0) .{ .pointer_down = .{ .pointer = pointer } } else .{ .pointer_move = .{ .pointer = pointer } };
    }
    var last = buffer[points.len - 1];
    const lifted: zui.Pointer = switch (last) {
        .pointer_down => |pressed| pressed.pointer,
        .pointer_move => |moved| moved.pointer,
        else => unreachable,
    };
    last = .{ .pointer_up = .{ .pointer = lifted } };
    buffer[points.len] = last;
    return buffer[0 .. points.len + 1];
}

test "a flick within one frame coasts on, slowing, until it stops" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var buffer: [8]zui.Event = undefined;
    var ui = try frame(&harness, flick(harness.now, 10, &.{ .{ 100, 280 }, .{ 100, 260 }, .{ 100, 240 }, .{ 100, 220 }, .{ 100, 200 } }, &buffer));
    try testing.expectEqual([2]f32{ 0, 80 }, ui.scrollOffset(list));
    try testing.expect(ui.nextFrame() == .at);

    // The release came after its frame's `now`, so the next frame waits
    // for it and the one after moves part of a frame's way; from then on,
    // each frame moves less.
    var previous_offset: f32 = 80;
    var previous_step: f32 = std.math.inf(f32);
    var frames: u32 = 0;
    while (ui.nextFrame() != .on_event) : (frames += 1) {
        if (frames == 200) return error.NeverStopped;
        ui = try frame(&harness, &.{});
        const offset = ui.scrollOffset(list)[1];
        const step_moved = offset - previous_offset;
        try testing.expect(step_moved >= 0);
        if (frames >= 3) try testing.expect(step_moved <= previous_step);
        previous_offset = offset;
        previous_step = step_moved;
    }
    // About the release speed, 2,000 units a second, times the momentum time.
    try testing.expectApproxEqAbs(80 + 2000 * zui.Gestures.momentum_seconds, previous_offset, 20);
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(carousel));
}

test "a slow release does not coast, and a press stops a coasting list" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try frame(&harness, &.{});
    var buffer: [8]zui.Event = undefined;
    var ui = try frame(&harness, flick(harness.now, 400, &.{ .{ 100, 280 }, .{ 100, 260 } }, &buffer));
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());

    ui = try frame(&harness, flick(harness.now, 10, &.{ .{ 100, 280 }, .{ 100, 260 }, .{ 100, 240 } }, &buffer));
    ui = try frame(&harness, &.{});
    ui = try frame(&harness, &.{down(2, .{ 100, 250 })});
    try testing.expectEqual(zui.NextFrame.on_event, ui.nextFrame());
    const offset = ui.scrollOffset(list);
    ui = try frame(&harness, &.{up(2, .{ 100, 250 })});
    try testing.expectEqual(offset, ui.scrollOffset(list));
}

test "a flung map coasts as manipulations, and stops when it is no longer declared" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try mapFrame(&harness, &.{});
    var buffer: [8]zui.Event = undefined;
    var ui = try mapFrame(&harness, flick(harness.now, 10, &.{ .{ 200, 150 }, .{ 220, 150 }, .{ 240, 150 } }, &buffer));
    ui = try mapFrame(&harness, &.{});
    const coasted = ui.manipulation(map) orelse return error.NotCoasting;
    try testing.expect(coasted.translation[0] > 0);
    try testing.expectEqual(@as(f32, 0), coasted.translation[1]);

    ui = harness.beginEvents(&.{});
    try testing.expect(ui.manipulation(map) != null);
    _ = try harness.end(); // the map is not declared
    ui = harness.beginEvents(&.{});
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(map));
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());
}

const canvas: zui.Id = .of("canvas");
const tool: zui.Id = .of("tool");

/// A 200×300 list that scrolls by touch over a 200×200 canvas with its own
/// recognizer, holding a 50×50 tool button, then filler.
fn sketchbook(ui: *Ui) void {
    ui.open(.{ .id = list, .scroll = .{}, .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(200), .height = .fixed(300) } } });
    ui.open(.{ .id = canvas, .gestures = .{ .custom = true }, .layout = fixed(200, 200) });
    ui.box(.{ .id = tool, .interactive = true, .layout = fixed(50, 50) });
    ui.close();
    ui.box(.{ .layout = fixed(200, 800) });
    ui.close();
}

const Decision = enum { wait, claim, decline };

fn sketchFrame(harness: *Harness, events: []const zui.Event, decision: Decision, seen: *u32) !*Ui {
    const ui = harness.beginEvents(events);
    var recognized = ui.pointerEvents(canvas);
    while (recognized.next()) |event| {
        seen.* += 1;
        const pointer = switch (event) {
            .pointer_down, .pointer_up => |pressed| pressed.pointer.id,
            .pointer_move => |moved| moved.pointer.id,
            .pointer_cancel => |pointer_id| pointer_id,
            else => unreachable,
        };
        switch (decision) {
            .wait => {},
            .claim => ui.claim(pointer),
            .decline => ui.decline(pointer),
        }
    }
    sketchbook(ui);
    _ = try harness.end();
    return ui;
}

test "a custom recognizer holds the list off until it declines, and nothing moved meanwhile is lost" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var seen: u32 = 0;
    _ = try sketchFrame(&harness, &.{}, .wait, &seen);
    var ui = try sketchFrame(&harness, &.{ down(1, .{ 100, 150 }), move(1, .{ 100, 120 }) }, .wait, &seen);
    try testing.expectEqual(@as(u32, 2), seen);
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));
    ui = try sketchFrame(&harness, &.{move(1, .{ 100, 100 })}, .decline, &seen);
    try testing.expectEqual(@as(u32, 3), seen);
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));
    ui = try sketchFrame(&harness, &.{}, .wait, &seen);
    try testing.expectEqual([2]f32{ 0, 50 }, ui.scrollOffset(list));
    ui = try sketchFrame(&harness, &.{ move(1, .{ 100, 90 }), up(1, .{ 100, 90 }) }, .wait, &seen);
    try testing.expectEqual(@as(u32, 3), seen); // declined pointers are no longer the recognizer's
    try testing.expectEqual([2]f32{ 0, 60 }, ui.scrollOffset(list));
}

const board: zui.Id = .of("board");

/// A 400×400 board that zooms and has its own recognizer, which waits on
/// every pointer until `decision` says otherwise.
fn pinchFrame(harness: *Harness, events: []const zui.Event, decision: Decision) !*Ui {
    const ui = harness.beginEvents(events);
    var recognized = ui.pointerEvents(board);
    while (recognized.next()) |event| switch (event) {
        .pointer_move => |moved| switch (decision) {
            .wait => {},
            .claim => ui.claim(moved.pointer.id),
            .decline => ui.decline(moved.pointer.id),
        },
        else => {},
    };
    ui.box(.{ .id = board, .gestures = .{ .zoom = true, .custom = true }, .layout = fixed(400, 400) });
    _ = try harness.end();
    return ui;
}

test "a pinch on an element with its own recognizer zooms once the recognizer declines, with all its motion" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = try pinchFrame(&harness, &.{}, .wait);
    var ui = try pinchFrame(&harness, &.{ down(1, .{ 150, 200 }), down(2, .{ 250, 200 }) }, .wait);
    ui = try pinchFrame(&harness, &.{ move(1, .{ 100, 200 }), move(2, .{ 300, 200 }) }, .decline);
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(board));
    ui = try pinchFrame(&harness, &.{}, .wait);
    try expectManipulation(.{ .translation = .{ 0, 0 }, .scale = 2, .pivot = .{ 200, 200 } }, ui.manipulation(board));
    ui = try pinchFrame(&harness, &.{move(2, .{ 500, 200 })}, .wait);
    try expectManipulation(.{ .translation = .{ 100, 0 }, .scale = 2, .pivot = .{ 300, 200 } }, ui.manipulation(board));
    _ = try pinchFrame(&harness, &.{ up(1, .{ 100, 200 }), up(2, .{ 500, 200 }) }, .wait);
}

test "a claimed pointer is the recognizer's alone, and one released undecided is a tap" {
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();

    var seen: u32 = 0;
    _ = try sketchFrame(&harness, &.{}, .wait, &seen);
    var ui = try sketchFrame(&harness, &.{down(1, .{ 25, 25 })}, .claim, &seen);
    try testing.expect(ui.pressed(tool));
    ui = try sketchFrame(&harness, &.{move(1, .{ 25, 5 })}, .wait, &seen);
    try testing.expect(!ui.pressed(tool));
    ui = try sketchFrame(&harness, &.{move(1, .{ 25, 150 })}, .wait, &seen);
    try testing.expectEqual([2]f32{ 0, 0 }, ui.scrollOffset(list));
    ui = try sketchFrame(&harness, &.{up(1, .{ 25, 150 })}, .wait, &seen);
    try testing.expect(!ui.clicked(tool));
    try testing.expectEqual(@as(u32, 4), seen);

    ui = try sketchFrame(&harness, &.{ down(1, .{ 25, 25 }), up(1, .{ 25, 25 }) }, .wait, &seen);
    try testing.expect(ui.clicked(tool));
    try testing.expectEqual(@as(u32, 6), seen);
}

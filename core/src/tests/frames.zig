const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const Io = std.Io;

test "nextFrame: on input only, unless a frame is requested now or later" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = harness.begin();
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());

    var ui = harness.begin();
    ui.requestFrame();
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.next_display_frame, harness.ui.nextFrame());

    ui = harness.begin();
    const blink = ui.now().addSeconds(0.5);
    ui.requestFrameAt(ui.now().addSeconds(2));
    ui.requestFrameAt(blink);
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame{ .at = blink }, harness.ui.nextFrame());

    _ = harness.begin();
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());
}

test "dt is the time between two records" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    try testing.expectEqual(@as(f32, 0), harness.begin().dt());
    _ = try harness.end();
    const ui = harness.begin();
    try testing.expectApproxEqAbs(@as(f32, 0.016), ui.dt(), 1e-6);
    _ = try harness.end();
}

fn millisecondsIn(milliseconds: u64) zui.Instant {
    return .fromNanoseconds(milliseconds * std.time.ns_per_ms);
}

fn beginPredicted(harness: *support.Harness, polled_ms: u64, predicted_ms: ?u64) *support.Ui {
    var record = support.record(millisecondsIn(polled_ms), &.{});
    record.params.predicted = if (predicted_ms) |milliseconds| millisecondsIn(milliseconds) else null;
    harness.ui.beginFrame(&record);
    return &harness.ui;
}

test "dt and a tween read when each frame is expected on screen, while now stays when it was polled" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const slide_id: zui.Id = .of("slide");
    const delayed_id: zui.Id = .of("delayed");
    const two_frames: zui.motion.TweenOptions = .{ .duration = 0.032, .easing = .linear };

    var ui = beginPredicted(&harness, 16, 40);
    try testing.expectEqual(millisecondsIn(16), ui.now());
    try testing.expectEqual(millisecondsIn(40), ui.expectedOnScreen());
    try testing.expectEqual(0, zui.motion.tween(ui, slide_id, f32, 0, two_frames));
    _ = zui.motion.tween(ui, delayed_id, f32, 0, two_frames);
    _ = try harness.end();

    ui = beginPredicted(&harness, 20, 56);
    try testing.expectApproxEqAbs(@as(f32, 0.016), ui.dt(), 1e-6);
    try testing.expectEqual(0, zui.motion.tween(ui, slide_id, f32, 16, two_frames));
    _ = try harness.end();

    ui = beginPredicted(&harness, 50, 72);
    try testing.expectApproxEqAbs(@as(f32, 0.016), ui.dt(), 1e-6);
    try testing.expectApproxEqAbs(@as(f32, 8), zui.motion.tween(ui, slide_id, f32, 16, two_frames), 1e-4);
    _ = zui.motion.tween(ui, delayed_id, f32, 16, .{ .duration = 0.032, .easing = .linear, .delay = 0.125 });
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame.next_display_frame, harness.ui.nextFrame());

    const delayed_starts_on_screen_ms = 72 + 125;
    ui = beginPredicted(&harness, 70, 100);
    try testing.expectEqual(16, zui.motion.tween(ui, slide_id, f32, 16, two_frames));
    _ = zui.motion.tween(ui, delayed_id, f32, 16, .{ .duration = 0.032, .easing = .linear, .delay = 0.125 });
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame{ .at = millisecondsIn(70 + delayed_starts_on_screen_ms - 100) }, harness.ui.nextFrame());

    ui = beginPredicted(&harness, 80, null);
    try testing.expectEqual(millisecondsIn(80), ui.expectedOnScreen());
    try testing.expectEqual(@as(f32, 0), ui.dt());
    _ = zui.motion.tween(ui, delayed_id, f32, 16, .{ .duration = 0.032, .easing = .linear, .delay = 0.125 });
    _ = try harness.end();
    try testing.expectEqual(zui.NextFrame{ .at = millisecondsIn(delayed_starts_on_screen_ms) }, harness.ui.nextFrame());
}

test "a redraw event begins a frame that changes nothing but is declared and drawn" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const panel: zui.Id = .of("panel");
    const white_panel: zui.Element = .{ .id = panel, .decoration = .{ .background = .white }, .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(20) } } };

    harness.begin().box(white_panel);
    const commands_before = (try harness.end()).commands().len;

    const ui = harness.beginEvents(&.{.redraw});
    try testing.expectApproxEqAbs(@as(f32, 0.016), ui.dt(), 1e-6);
    ui.box(white_panel);
    const redrawn = try harness.end();
    try testing.expect(commands_before != 0);
    try testing.expectEqual(commands_before, redrawn.commands().len);
    try testing.expect(redrawn.diagnostics.ok());
    try testing.expectEqual(zui.NextFrame.on_event, harness.ui.nextFrame());
}

test "frames are numbered from 0" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    _ = harness.begin();
    try testing.expectEqual(@as(u64, 0), (try harness.end()).number);
    _ = harness.begin();
    try testing.expectEqual(@as(u64, 1), (try harness.end()).number);
}

test "commands snap to physical pixels at scale times zoom" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    for ([_]f32{ 1, 2 }) |scale| {
        harness.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 100, 10 }, .scale = @splat(scale) } });
        harness.ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(10) } } });
        for (0..3) |_| harness.ui.box(.{ .decoration = .{ .background = .white }, .layout = .{ .sizing = .{ .width = .grow, .height = .grow } } });
        harness.ui.close();
        const frame = try harness.end();

        var widths: [3]f32 = undefined;
        for (frame.commands(), &widths) |command, *width| width.* = command.bounds.width;
        const expected: [3]f32 = if (scale == 1) .{ 33, 34, 33 } else .{ 33.5, 33, 33.5 };
        try testing.expectEqual(expected, widths);
        try testing.expectEqual(@as(f32, 100), frame.commands()[2].bounds.x + frame.commands()[2].bounds.width);
    }
}

const terminal_cell_scale: [2]f32 = .{ 1.0 / 8.0, 1.0 / 16.0 };

test "at a terminal's scale, lengths round to whole cells on each axis" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    harness.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 80, 48 }, .scale = terminal_cell_scale } });
    harness.ui.open(.{ .layout = .{ .padding = .{ .left = 3, .top = 5 } } });
    harness.ui.box(.{ .decoration = .{ .background = .white }, .layout = .{ .sizing = .{ .width = .fixed(18), .height = .fixed(20) } } });
    harness.ui.close();
    const frame = try harness.end();

    try testing.expectEqual(zui.Rect{ .x = 0, .y = 0, .width = 16, .height = 16 }, frame.commands()[0].bounds);
}

/// The one-unit divider between two children of a box laid out in
/// `direction` inside a one-unit border, as emitted at `scale`.
fn oneUnitDividerAt(harness: *support.Harness, scale: [2]f32, direction: zui.Direction) !zui.Rect {
    harness.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 160, 96 }, .scale = scale } });
    harness.ui.open(.{
        .layout = .{ .direction = direction, .sizing = .{ .width = .fixed(160), .height = .fixed(96) }, .padding = .all(1), .child_gap = 16 },
        .decoration = .{ .border = .{ .color = .white, .widths = .all(1), .between_children = 1 } },
    });
    for (0..2) |_| harness.ui.box(.{ .layout = .{ .sizing = .grow_both } });
    harness.ui.close();
    const frame = try harness.end();
    for (frame.commands()) |command| if (command.payload == .rectangle) return command.bounds;
    return error.NoDivider;
}

test "a one-unit divider is one whole cell thick at a terminal's scale, on each axis" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    try testing.expectEqual(zui.Rect{ .x = 72, .y = 16, .width = 8, .height = 64 }, try oneUnitDividerAt(&harness, terminal_cell_scale, .left_to_right));
    try testing.expectEqual(zui.Rect{ .x = 8, .y = 48, .width = 144, .height = 16 }, try oneUnitDividerAt(&harness, terminal_cell_scale, .top_to_bottom));
}

test "a one-unit divider stays one unit thick at a pixel scale" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    try testing.expectEqual(zui.Rect{ .x = 79, .y = 1, .width = 1, .height = 94 }, try oneUnitDividerAt(&harness, .{ 1, 1 }, .left_to_right));
    try testing.expectEqual(zui.Rect{ .x = 1, .y = 47.5, .width = 158, .height = 1 }, try oneUnitDividerAt(&harness, .{ 2, 2 }, .top_to_bottom));
}

test "zoom measures text at the zoomed size and keeps layout in layout units" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();

    for ([_]f32{ 0.5, 1, 2 }) |zoom| {
        harness.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 300 }, .zoom = zoom } });
        harness.ui.open(.{ .id = .of("label") });
        harness.ui.text("zoomed", .{});
        harness.ui.close();
        try support.expectRect(try harness.end(), .of("label"), 0, 0, 48, 16);
    }
}

test "tryBeginFrame refuses instead of waiting" {
    var ui = try SingleFrameUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    const record: zui.FrameRecord = .{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } } };
    try testing.expect(ui.hasFreeFrame());
    try ui.tryBeginFrame(&record);
    const held = ui.endFrame();
    try testing.expect(!ui.hasFreeFrame());
    try testing.expectError(error.NoFreeFrame, ui.tryBeginFrame(&record));
    ui.release(held);
    try testing.expect(ui.hasFreeFrame());
    try ui.tryBeginFrame(&record);
    ui.release(ui.endFrame());
}

const SingleFrameUi = zui.Context(.{ .limits = .{ .max_elements = 16 }, .frames_in_flight = 1 });

fn releaseLater(io: Io, ui: *SingleFrameUi, frame: *const SingleFrameUi.Frame) void {
    io.sleep(.fromMilliseconds(30), .awake) catch {};
    ui.release(frame);
}

test "beginFrame waits until a render thread releases a frame" {
    var ui = try SingleFrameUi.init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    const record: zui.FrameRecord = .{ .params = .{ .now = .zero, .viewport = .{ 10, 10 } } };
    ui.beginFrame(&record);
    const held = ui.endFrame();
    var render_thread = try testing.io.concurrent(releaseLater, .{ testing.io, &ui, held });

    const start: Io.Timestamp = .now(testing.io, .awake);
    ui.beginFrame(&record); // blocks until releaseLater runs
    const waited = start.untilNow(testing.io, .awake);
    render_thread.await(testing.io);
    ui.release(ui.endFrame());

    try testing.expect(waited.toMilliseconds() >= 20);
}

test "features default as the spec says, and an on feature's API answers" {
    const defaults: zui.Features = .{};
    try testing.expect(!defaults.semantics);
    try testing.expect(defaults.gestures);
    try testing.expect(!defaults.flex_wrap);
    try testing.expectEqual(std.debug.runtime_safety, defaults.safety_sweeps);

    const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .features = .{ .semantics = true } });
    var ui: Ui = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 100, 100 } } });
    ui.box(.{ .id = .of("map") });
    try testing.expectEqual(@as(?zui.Manipulation, null), ui.manipulation(.of("map")));
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(@as(usize, 0), frame.semantics().len);
}

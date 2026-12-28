//! Where a floating element beside its target goes. The viewport is 800 by 600.

const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;
const expectRect = support.expectRect;
const fixedLayout = support.fixedLayout;

const target_id: zui.Id = .of("target");
const panel_id: zui.Id = .of("panel");

const Scene = struct {
    target: zui.Rect = .{ .x = 300, .y = 200, .width = 80, .height = 30 },
    panel: [2]f32 = .{ 200, 100 },
    beside: zui.Beside,
    mirrored: bool = false,
    target_comes_later: bool = false,

    fn frame(scene: Scene, harness: *support.Harness) !*const support.Ui.Frame {
        const ui = harness.begin();
        ui.open(.{ .layout = .{ .sizing = .grow_both, .mirrored = if (scene.mirrored) .yes else .no } });
        if (!scene.target_comes_later) scene.declareTarget(ui);
        ui.open(.{ .id = panel_id, .floating = .{ .attach_to = .{ .element = target_id }, .beside = scene.beside }, .layout = fixedLayout(scene.panel[0], scene.panel[1]) });
        ui.box(.{ .id = .of("content"), .layout = fixedLayout(20, 10) });
        ui.close();
        if (scene.target_comes_later) scene.declareTarget(ui);
        ui.close();
        return harness.end();
    }

    fn declareTarget(scene: Scene, ui: *support.Ui) void {
        const x = if (scene.mirrored) 800 - scene.target.x - scene.target.width else scene.target.x;
        ui.box(.{ .id = target_id, .floating = .{ .attach_to = .root, .offset = .{ x, scene.target.y } }, .layout = fixedLayout(scene.target.width, scene.target.height) });
    }
};

fn expectPanelAt(harness: *support.Harness, scene: Scene, x: f32, y: f32) !void {
    try expectRect(try scene.frame(harness), target_id, scene.target.x, scene.target.y, scene.target.width, scene.target.height);
    try expectRect(try scene.frame(harness), panel_id, x, y, scene.panel[0], scene.panel[1]);
}

test "a floating element takes the side it asks for, then its opposite, then the two across it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const below: zui.Beside = .{ .gap = 4, .margin = 8 };

    try expectPanelAt(&harness, .{ .beside = below }, 300, 234);
    try expectPanelAt(&harness, .{ .beside = below, .target = .{ .x = 300, .y = 500, .width = 80, .height = 30 } }, 300, 396);
    try expectPanelAt(&harness, .{ .beside = below, .panel = .{ 200, 400 } }, 384, 192);
    try expectPanelAt(&harness, .{ .beside = below, .panel = .{ 200, 400 }, .target = .{ .x = 600, .y = 200, .width = 80, .height = 30 } }, 396, 192);

    const leading: zui.Beside = .{ .sides = .around(.leading), .gap = 4, .margin = 8 };
    try expectPanelAt(&harness, .{ .beside = leading }, 96, 200);
    try expectPanelAt(&harness, .{ .beside = leading, .mirrored = true }, 384, 200);
    try expectPanelAt(&harness, .{ .beside = leading, .target = .{ .x = 100, .y = 200, .width = 80, .height = 30 } }, 184, 200);
}

test "a floating element with room on no side takes the one it runs over least, moved onto the viewport unless it may not slide" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const upright: zui.Beside = .{ .sides = .of(&.{ .below, .above }), .margin = 8 };
    var fixed = upright;
    fixed.slide = false;

    try expectPanelAt(&harness, .{ .beside = upright, .panel = .{ 200, 400 } }, 300, 192);
    try expectPanelAt(&harness, .{ .beside = fixed, .panel = .{ 200, 400 } }, 300, 230);
    try expectPanelAt(&harness, .{ .beside = upright, .panel = .{ 200, 400 }, .target = .{ .x = 300, .y = 350, .width = 80, .height = 30 } }, 300, 8);
}

test "a floating element lines up with its target's other edge where only that keeps it whole, and slides where neither does" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const near_the_right: zui.Rect = .{ .x = 700, .y = 200, .width = 80, .height = 30 };
    const near_the_left: zui.Rect = .{ .x = 20, .y = 200, .width = 80, .height = 30 };

    try expectPanelAt(&harness, .{ .beside = .{ .margin = 8 }, .target = near_the_right }, 580, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .margin = 8 }, .target = near_the_right, .panel = .{ 775, 100 } }, 17, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .margin = 8 }, .target = near_the_left, .mirrored = true }, 20, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .margin = 8 }, .mirrored = true }, 180, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .alignment = .center, .margin = 8 } }, 240, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .alignment = .center, .margin = 8 }, .target = near_the_right }, 592, 230);
    try expectPanelAt(&harness, .{ .beside = .{ .alignment = .end, .margin = 8 } }, 180, 230);
}

test "a floating element longer than the viewport keeps its leading edge and its top in view" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const beside: zui.Beside = .{ .sides = .of(&.{.below}), .margin = 8 };
    try expectPanelAt(&harness, .{ .beside = beside, .panel = .{ 900, 700 } }, 8, 8);
    try expectPanelAt(&harness, .{ .beside = beside, .panel = .{ 900, 700 }, .mirrored = true }, 800 - 8 - 900, 8);
}

test "a target declared later is found all the same, and what is inside the floating element moves with it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    for ([_]bool{ false, true }) |mirrored| {
        const scene: Scene = .{ .beside = .{ .margin = 8 }, .target = .{ .x = 300, .y = 550, .width = 80, .height = 30 }, .mirrored = mirrored };
        var later = scene;
        later.target_comes_later = true;
        var expected: [2]zui.Rect = undefined;
        const earlier_frame = try scene.frame(&harness);
        for (&expected, [_]zui.Id{ panel_id, .of("content") }) |*rect, id| rect.* = earlier_frame.rectOf(id).?;
        const later_frame = try later.frame(&harness);
        for (expected, [_]zui.Id{ panel_id, .of("content") }) |rect, id| try testing.expectEqual(rect, later_frame.rectOf(id).?);
    }
}

test "at a point a floating element runs the way that has more room where neither has enough" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const cases = [_]struct { at: [2]f32, panel: [2]f32 = .{ 200, 100 }, expected: [2]f32, expected_mirrored: [2]f32 }{
        .{ .at = .{ 300, 200 }, .expected = .{ 300, 200 }, .expected_mirrored = .{ 100, 200 } },
        .{ .at = .{ 700, 550 }, .expected = .{ 500, 450 }, .expected_mirrored = .{ 500, 450 } },
        .{ .at = .{ 100, 200 }, .expected = .{ 100, 200 }, .expected_mirrored = .{ 100, 200 } },
        .{ .at = .{ 450, 200 }, .panel = .{ 600, 100 }, .expected = .{ 8, 200 }, .expected_mirrored = .{ 8, 200 } },
        .{ .at = .{ 350, 200 }, .panel = .{ 600, 100 }, .expected = .{ 192, 200 }, .expected_mirrored = .{ 192, 200 } },
    };
    for (cases) |case| for ([_]bool{ false, true }) |mirrored| {
        errdefer std.debug.print("{any} {}\n", .{ case, mirrored });
        const ui = harness.begin();
        ui.open(.{ .layout = .{ .sizing = .grow_both, .mirrored = if (mirrored) .yes else .no } });
        ui.box(.{ .id = panel_id, .floating = .{ .attach_to = .root, .beside = .{ .sides = .of(&.{ .below, .above }), .at = case.at, .margin = 8 } }, .layout = fixedLayout(case.panel[0], case.panel[1]) });
        ui.close();
        const expected = if (mirrored) case.expected_mirrored else case.expected;
        try expectRect(try harness.end(), panel_id, expected[0], expected[1], case.panel[0], case.panel[1]);
    };
}

test "a finished frame holds the anchor, attach point and offset the layout chose, whatever was declared" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = harness.begin();
    ui.box(.{ .id = target_id, .layout = fixedLayout(80, 30) });
    ui.box(.{ .id = panel_id, .floating = .{ .attach_to = .{ .element = target_id }, .anchor = .bottom_right, .attach_point = .center, .offset = .{ 50, 50 }, .beside = .{ .gap = 4, .short_by = 1 } }, .layout = fixedLayout(200, 100) });
    const frame = try harness.end();
    try expectRect(frame, panel_id, 0, 33, 200, 100);
    const chosen = frame.floatingOf(frame.lookup(panel_id.hash).?);
    try testing.expectEqual(zui.AnchorPoint.top_left, chosen.anchor);
    try testing.expectEqual(zui.AnchorPoint.bottom_left, chosen.attach_point);
    try testing.expectEqual([2]f32{ 0, 3 }, chosen.offset);
}

test "every length between a floating element and what it is beside is whole device pixels at every scale" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    for ([_]f32{ 1, 1.25, 1.5, 1.75, 2 }) |scale| for ([_]zui.Alignment{ .start, .center, .end }) |alignment| for ([_]f32{ 0, 303.3, 700.7 }) |x| for (std.enums.values(zui.Side)) |side| {
        errdefer std.debug.print("{d} {t} {d} {t}\n", .{ scale, alignment, x, side });
        harness.now = harness.now.addNanoseconds(support.frame_interval_ns);
        harness.ui.beginFrame(&.{ .params = .{ .now = harness.now, .viewport = .{ 800, 600 }, .scale = @splat(scale) } });
        const ui = &harness.ui;
        ui.box(.{ .id = target_id, .floating = .{ .attach_to = .root, .offset = .{ x, 250.3 } }, .layout = fixedLayout(81.3, 30.7) });
        ui.box(.{ .id = panel_id, .floating = .{ .attach_to = .{ .element = target_id }, .beside = .{ .sides = .around(side), .alignment = alignment, .gap = 3.3, .margin = 7.7 } }, .layout = fixedLayout(120.1, 60.9) });
        const panel = (try harness.end()).rectOf(panel_id).?;
        for ([_]f32{ panel.x, panel.y, panel.width, panel.height }) |length| try testing.expectApproxEqAbs(@round(length * scale), length * scale, 0.01);
        try testing.expect(panel.x >= 7 and panel.x + panel.width <= 793);
    };
}

const TransformUi = zui.Context(.{ .limits = .{ .max_elements = 32, .max_render_commands = 64 }, .commands = .initOne(.transform) });

test "a floating element grows from the side the layout chose, and from its transform's own origin unless asked" {
    var ui: TransformUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    const cases = [_]struct { target_y: f32, grows_from_target: bool, origin: [2]f32 }{
        .{ .target_y = 200, .grows_from_target = true, .origin = .{ 0, 0 } },
        .{ .target_y = 550, .grows_from_target = true, .origin = .{ 0, 1 } },
        .{ .target_y = 550, .grows_from_target = false, .origin = .{ 0.5, 0.25 } },
    };
    for (cases) |case| {
        ui.beginFrame(&support.record(.zero, &.{}));
        ui.box(.{ .id = target_id, .floating = .{ .attach_to = .root, .offset = .{ 300, case.target_y } }, .layout = fixedLayout(80, 30) });
        ui.box(.{
            .id = panel_id,
            .floating = .{ .attach_to = .{ .element = target_id }, .beside = .{ .grows_from_target = case.grows_from_target } },
            .effects = &.{ .transform = .{ .scale = @splat(0.5), .origin = .{ 0.5, 0.25 } } },
            .layout = fixedLayout(200, 100),
        });
        const frame = ui.endFrame();
        defer ui.release(frame);
        try frame.diagnostics.check();
        for (frame.commands()) |command| {
            if (command.payload == .transform_begin) break try testing.expectEqual(case.origin, command.payload.transform_begin.origin);
        } else return error.NoTransform;
    }
}

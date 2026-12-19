const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;

const limits: zui.Limits = .{ .max_elements = 32, .max_render_commands = 64 };
const RoundUi = zui.Context(.{ .limits = limits, .ImageHandle = u32 });
const ChamferingUi = zui.Context(.{ .limits = limits, .ImageHandle = u32, .corner_shapes = .initMany(&.{ .round, .chamfer }) });
const EveryShapeUi = zui.Context(.{ .limits = limits, .commands = .initOne(.shadow), .corner_shapes = .initFull() });

const card_size: zui.Sizing2 = .{ .width = .fixed(100), .height = .fixed(40) };

fn beginFrame(ui: anytype) void {
    ui.beginFrame(&support.record(.zero, &.{}));
}

fn declareShapedCards(ui: anytype) void {
    ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
    for ([_]zui.CornerShape{ .round, .continuous, .chamfer }) |shape| ui.box(.{
        .layout = .{ .sizing = card_size },
        .decoration = .{ .background = .white, .border = .{ .color = .black, .widths = .all(1) }, .corner_radius = .all(8), .corner_shape = shape },
    });
    ui.image(.{ .handle = 7, .corner_radius = .all(8), .corner_shape = .continuous }, .{ .layout = .{ .sizing = card_size } });
    ui.close();
}

test "a context whose renderer draws only round corners emits commands without a shape" {
    try testing.expect(!RoundUi.RenderCommand.carries_corner_shape);
    try testing.expect(RoundUi.RenderCommand.CornerShape == void);
    try testing.expect(@FieldType(RoundUi.RenderCommand.Rectangle, "corner_shape") == void);
    try testing.expect(@FieldType(RoundUi.RenderCommand.Border, "corner_shape") == void);
    try testing.expect(@FieldType(RoundUi.RenderCommand.Image, "corner_shape") == void);
    try testing.expect(ChamferingUi.RenderCommand.carries_corner_shape);
    try testing.expect(@FieldType(ChamferingUi.RenderCommand.Rectangle, "corner_shape") == zui.CornerShape);
}

test "emission clamps each corner to half the element's shorter side" {
    var ui: RoundUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    var pill: zui.CornerRadius = .all(1000);
    pill.top_left = 6;
    ui.box(.{ .layout = .{ .sizing = card_size }, .decoration = .{ .background = .white, .border = .{ .color = .black, .widths = .all(1) }, .corner_radius = pill } });
    const frame = ui.endFrame();
    defer ui.release(frame);

    const clamped: zui.CornerRadius = .{ .top_left = 6, .top_right = 20, .bottom_left = 20, .bottom_right = 20 };
    const commands = frame.commands();
    try testing.expectEqual(2, commands.len);
    try testing.expectEqual(clamped, commands[0].payload.rectangle.corner_radius);
    try testing.expectEqual(clamped, commands[1].payload.border.corner_radius);
}

test "a shape the renderer does not draw is emitted round and reported lowered" {
    var ui: RoundUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    declareShapedCards(&ui);
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expect(frame.diagnostics.ok());
    try testing.expectEqual(zui.CornerShapeSet.initMany(&.{ .continuous, .chamfer }), frame.diagnostics.lowered_corner_shapes);
    try testing.expectEqual(7, frame.commands().len);

    beginFrame(&ui);
    ui.box(.{ .layout = .{ .sizing = card_size }, .decoration = .{ .background = .white, .corner_radius = .all(8) } });
    const plain = ui.endFrame();
    defer ui.release(plain);
    try testing.expectEqual(0, plain.diagnostics.lowered_corner_shapes.count());
}

test "a renderer that draws some shapes gets them in its commands, and the rest round" {
    var ui: ChamferingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    declareShapedCards(&ui);
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(zui.CornerShapeSet.initOne(.continuous), frame.diagnostics.lowered_corner_shapes);

    const commands = frame.commands();
    const expected = [_]struct { zui.CornerShape, zui.CornerShape }{ .{ .round, .round }, .{ .round, .round }, .{ .chamfer, .chamfer } };
    for (expected, 0..) |shapes, card| {
        const fill_shape, const border_shape = shapes;
        try testing.expectEqual(fill_shape, commands[2 * card].payload.rectangle.corner_shape);
        try testing.expectEqual(border_shape, commands[2 * card + 1].payload.border.corner_shape);
    }
    try testing.expectEqual(zui.CornerShape.round, commands[6].payload.image.corner_shape);
}

test "a renderer that draws every shape gets each as declared, on its effects too, and nothing lowered" {
    var ui: EveryShapeUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.box(.{
        .layout = .{ .sizing = card_size },
        .decoration = .{ .background = .white, .corner_radius = .all(8), .corner_shape = .continuous },
        .effects = &.{ .shadow = .{ .color = .black, .blur = 4 } },
    });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(0, frame.diagnostics.lowered_corner_shapes.count());
    const commands = frame.commands();
    try testing.expectEqual(zui.CornerShape.continuous, commands[0].payload.shadow.corner_shape);
    try testing.expectEqual(zui.CornerShape.continuous, commands[1].payload.rectangle.corner_shape);
}

test "a part whose every rounded corner is half its shorter side is drawn round, a circle or a capsule, and one short of that keeps its shape" {
    const capsule: zui.Rect = .{ .x = 0, .y = 0, .width = 60, .height = 20 };
    for ([_]zui.CornerShape{ .round, .continuous, .chamfer }) |shape| {
        try testing.expectEqual(zui.CornerShape.round, shape.drawnAt(.all(10), capsule));
        try testing.expectEqual(zui.CornerShape.round, shape.drawnAt(.{ .top_left = 10, .bottom_left = 10 }, capsule));
        try testing.expectEqual(shape, shape.drawnAt(.all(9), capsule));
        try testing.expectEqual(shape, shape.drawnAt(.{ .top_left = 10, .top_right = 4, .bottom_left = 10, .bottom_right = 10 }, capsule));
        try testing.expectEqual(shape, shape.drawnAt(.zero, capsule));
    }

    var ui: EveryShapeUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .all(10) } });
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(20) } },
        .decoration = .{ .background = .white, .corner_radius = .all(1000), .corner_shape = .continuous, .border = .{ .color = .black, .widths = .all(2), .offset = 2 } },
        .effects = &.{ .shadow = .{ .color = .black, .blur = 4 } },
    });
    ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(20) } },
        .decoration = .{ .background = .white, .corner_radius = .all(9), .corner_shape = .chamfer, .border = .{ .color = .black, .widths = .all(2), .offset = 2 } },
    });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const commands = frame.commands();
    try testing.expectEqual(5, commands.len);
    try testing.expectEqual(zui.CornerShape.round, commands[0].payload.shadow.corner_shape);
    try testing.expectEqual(zui.CornerShape.round, commands[1].payload.rectangle.corner_shape);
    try testing.expectEqual(zui.CornerShape.round, commands[2].payload.border.corner_shape);
    try testing.expectEqual(zui.CornerRadius.all(14), commands[2].payload.border.corner_radius);
    try testing.expectEqual(zui.CornerShape.chamfer, commands[3].payload.rectangle.corner_shape);
    try testing.expectEqual(zui.CornerShape.chamfer, commands[4].payload.border.corner_shape);
}

test "a circle in a shape the renderer does not draw is round, so nothing is lowered" {
    var ui: RoundUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(24), .height = .fixed(24) } }, .decoration = .{ .background = .white, .corner_radius = .all(12), .corner_shape = .continuous } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(0, frame.diagnostics.lowered_corner_shapes.count());
}

test "a corner around or within one of another shape keeps the gap at their 45° points that their sides keep" {
    const shapes = [_]zui.CornerShape{ .round, .continuous, .chamfer };
    for (shapes) |outer_shape| for (shapes) |inner_shape| {
        const gap: f32 = 5;
        const inner: f32 = 12;
        const outer = outer_shape.radiusAround(inner_shape, inner, gap);
        const along_diagonal = (gap + inner * inner_shape.insetAtDiagonal() - outer * outer_shape.insetAtDiagonal()) * std.math.sqrt2;
        try testing.expectApproxEqAbs(gap, along_diagonal, 1e-4);
        try testing.expectApproxEqAbs(inner, inner_shape.radiusWithin(outer_shape, outer, gap), 1e-4);
    };
}

const NestingUi = zui.Context(.{ .limits = limits, .corner_shapes = .initFull(), .features = .{ .nested_corners = true } });

const nested_card_size: zui.Sizing2 = .{ .width = .fixed(100), .height = .fixed(60) };
const fills_parent: zui.Sizing2 = .{ .width = .grow, .height = .grow };

fn openCard(ui: *NestingUi, radius: f32, padding: zui.Edges, shape: zui.CornerShape) void {
    ui.open(.{
        .layout = .{ .sizing = nested_card_size, .padding = padding },
        .decoration = .{ .background = .white, .corner_radius = .all(radius), .corner_shape = shape },
    });
}

fn nestedBox(ui: *NestingUi, sizing: zui.Sizing2, nested: zui.NestedCorners, shape: zui.CornerShape) void {
    ui.box(.{ .layout = .{ .sizing = sizing }, .decoration = .{ .background = .black, .corner_shape = shape, .nested_corners = nested } });
}

fn rectangleRadius(frame: *const NestingUi.Frame, command: usize) zui.CornerRadius {
    return frame.commands()[command].payload.rectangle.corner_radius;
}

test "without the feature a decoration holds no nested corners and stays its size" {
    try testing.expectEqual(0, @sizeOf(@FieldType(zui.Decoration, "nested_corners")));
    try testing.expectEqual(56, @sizeOf(zui.Decoration));
    try testing.expect(RoundUi.Decoration == zui.Decoration);
    try testing.expect(NestingUi.Decoration != zui.Decoration);
}

test "a card of radius 16 and padding 6 gives its filling child radius 10" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openCard(&ui, 16, .all(6), .round);
    nestedBox(&ui, fills_parent, .{}, .round);
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expect(frame.diagnostics.ok());
    try testing.expectEqual(zui.CornerRadius.all(16), rectangleRadius(frame, 0));
    try testing.expectEqual(zui.CornerRadius.all(10), rectangleRadius(frame, 1));
}

test "a child that touches only the card's top edge follows only the top corners" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openCard(&ui, 16, .{ .left = 6, .right = 6 }, .continuous);
    nestedBox(&ui, .{ .width = .grow, .height = .fixed(20) }, .{ .minimum = 2 }, .continuous);
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const followed = 16 - 6 * zui.CornerShape.continuous.radiusPerGap();
    const radius = rectangleRadius(frame, 1);
    try testing.expectApproxEqAbs(followed, radius.top_left, 1e-4);
    try testing.expectApproxEqAbs(followed, radius.top_right, 1e-4);
    try testing.expectEqual(2, radius.bottom_left);
    try testing.expectEqual(2, radius.bottom_right);
}

test "a chamfer's cut is held to a third of the part's shorter side, a full one draws round, and round corners are only clamped" {
    var ui: EveryShapeUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
    const boxes = [_]struct { zui.CornerShape, f32, f32 }{ .{ .chamfer, 9, 21 }, .{ .chamfer, 9, 40 }, .{ .chamfer, 11, 21 }, .{ .round, 9, 21 } };
    for (boxes) |box| ui.box(.{
        .layout = .{ .sizing = .{ .width = .fixed(60), .height = .fixed(box[2]) } },
        .decoration = .{ .background = .white, .corner_radius = .all(box[1]), .corner_shape = box[0] },
    });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const expected = [_]struct { f32, zui.CornerShape }{ .{ 7, .chamfer }, .{ 9, .chamfer }, .{ 10.5, .round }, .{ 9, .round } };
    for (frame.commands(), expected, 0..) |command, drawn, index| {
        errdefer std.debug.print("box {d}\n", .{index});
        try testing.expectEqual(zui.CornerRadius.all(drawn[0]), command.payload.rectangle.corner_radius);
        try testing.expectEqual(drawn[1], command.payload.rectangle.corner_shape);
        try testing.expectEqual(zui.CornerRadius.all(drawn[0]), frame.drawnCornerRadius(@intCast(index + 2)));
    }
}

test "a chamfer nests by (2 - sqrt 2) times its inset" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openCard(&ui, 12, .all(6), .chamfer);
    nestedBox(&ui, fills_parent, .{}, .chamfer);
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const shortened_cut = 12 - (2 - std.math.sqrt2) * 6.0;
    const radius = rectangleRadius(frame, 1);
    inline for (.{ "top_left", "top_right", "bottom_left", "bottom_right" }) |corner| {
        try testing.expectApproxEqAbs(shortened_cut, @field(radius, corner), 1e-4);
    }
    try testing.expectEqual(zui.CornerShape.chamfer, frame.commands()[1].payload.rectangle.corner_shape);
}

test "three nested levels resolve outermost first, past an undecorated wrapper" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openCard(&ui, 16, .all(4), .round);
    ui.open(.{ .layout = .{ .sizing = fills_parent, .padding = .all(4) }, .decoration = .{ .background = .black, .nested_corners = .{} } });
    ui.open(.{ .layout = .{ .sizing = fills_parent } });
    nestedBox(&ui, fills_parent, .{}, .round);
    ui.close();
    ui.close();
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(3, frame.commands().len);
    try testing.expectEqual(zui.CornerRadius.all(12), rectangleRadius(frame, 1));
    try testing.expectEqual(zui.CornerRadius.all(8), rectangleRadius(frame, 2));
}

test "a corner below its minimum, or past the parent's radius, or with no decorated parent, takes the minimum" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .direction = .top_to_bottom } });
    openCard(&ui, 16, .all(12), .round);
    nestedBox(&ui, fills_parent, .{ .minimum = 6 }, .round);
    ui.close();
    openCard(&ui, 16, .all(20), .round);
    nestedBox(&ui, fills_parent, .{ .minimum = 3 }, .round);
    ui.close();
    nestedBox(&ui, nested_card_size, .{ .minimum = 5 }, .round);
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(5, frame.commands().len);
    try testing.expectEqual(zui.CornerRadius.all(6), rectangleRadius(frame, 1));
    try testing.expectEqual(zui.CornerRadius.all(3), rectangleRadius(frame, 3));
    try testing.expectEqual(zui.CornerRadius.all(5), rectangleRadius(frame, 4));
}

test "nested corners follow on a border and on effects too" {
    const NestingEffectsUi = zui.Context(.{ .limits = limits, .commands = .initOne(.shadow), .features = .{ .nested_corners = true } });
    var ui: NestingEffectsUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .sizing = nested_card_size, .padding = .all(6) }, .decoration = .{ .background = .white, .corner_radius = .all(16) } });
    ui.box(.{
        .layout = .{ .sizing = fills_parent },
        .decoration = .{ .border = .{ .color = .black, .widths = .all(1) }, .nested_corners = .{} },
        .effects = &.{ .shadow = .{ .color = .black, .blur = 4 } },
    });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const commands = frame.commands();
    try testing.expectEqual(3, commands.len);
    try testing.expectEqual(zui.CornerRadius.all(10), commands[1].payload.shadow.corner_radius);
    try testing.expectEqual(zui.CornerRadius.all(10), commands[2].payload.border.corner_radius);
}

test "a corner's 45° point keeps the gap its sides keep, in each shape, across a radius changed by radiusPerGap" {
    for ([_]zui.CornerShape{ .round, .continuous, .chamfer }) |shape| {
        const outer: f32 = 20;
        const gap: f32 = 5;
        const inner = outer - gap * shape.radiusPerGap();
        const along_diagonal = (gap + inner * shape.insetAtDiagonal() - outer * shape.insetAtDiagonal()) * std.math.sqrt2;
        try testing.expectApproxEqAbs(gap, along_diagonal, 1e-4);
    }
}

test "the radius that clears a point puts the point on the corner's curve" {
    const points = [_][2]f32{ .{ 4, 4 }, .{ 3, 9 }, .{ 12, 2 } };
    for (points) |point| {
        const across, const down = point;
        const round = zui.CornerShape.round.radiusClearing(across, down);
        try testing.expectApproxEqAbs(round * round, (round - across) * (round - across) + (round - down) * (round - down), 1e-2);
        try testing.expectApproxEqAbs(across + down, zui.CornerShape.chamfer.radiusClearing(across, down), 1e-5);
        const continuous = zui.CornerShape.continuous.radiusClearing(across, down);
        const reach = std.math.pow(f32, continuous - across, 4) + std.math.pow(f32, continuous - down, 4);
        try testing.expectApproxEqRel(std.math.pow(f32, continuous, 4), reach, 1e-3);
    }
    try testing.expectApproxEqAbs(4 / zui.CornerShape.continuous.insetAtDiagonal(), zui.CornerShape.continuous.radiusClearing(4, 4), 1e-3);
    try testing.expectEqual(0, zui.CornerShape.round.radiusClearing(0, 6));
}

fn openEnclosing(ui: *NestingUi, sizing: zui.Sizing2, radius: zui.CornerRadius, shape: zui.CornerShape) void {
    ui.open(.{
        .layout = .{ .sizing = sizing, .padding = .all(4), .direction = .top_to_bottom, .child_gap = 4 },
        .decoration = .{ .background = .white, .corner_radius = radius, .corner_shape = shape, .nested_corners = .{ .lead = .children } },
    });
}

fn roundedBox(ui: *NestingUi, radius: f32, shape: zui.CornerShape) void {
    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } }, .decoration = .{ .background = .black, .corner_radius = .all(radius), .corner_shape = shape } });
}

const enclosing_width: zui.Sizing2 = .{ .width = .fixed(100), .height = .fit };

test "a part that encloses takes at each corner the radius of the child there plus the gap, by its shape's factor" {
    for ([_]zui.CornerShape{ .round, .continuous, .chamfer }) |shape| {
        var ui: NestingUi = try .init(testing.allocator, testing.io);
        defer ui.deinit(testing.allocator);
        beginFrame(&ui);
        openEnclosing(&ui, enclosing_width, .all(2), shape);
        roundedBox(&ui, 8, shape);
        roundedBox(&ui, 6, shape);
        ui.close();
        const frame = ui.endFrame();
        defer ui.release(frame);
        const per_gap = shape.radiusPerGap();
        const child_box: zui.Rect = .{ .width = 92, .height = 20 };
        const upper = shape.radiusIn(.all(8), child_box).top_left;
        const lower = shape.radiusIn(.all(6), child_box).top_left;
        const radius = rectangleRadius(frame, 0);
        try testing.expectApproxEqAbs(upper + 4 * per_gap, radius.top_left, 1e-4);
        try testing.expectApproxEqAbs(upper + 4 * per_gap, radius.top_right, 1e-4);
        try testing.expectApproxEqAbs(lower + 4 * per_gap, radius.bottom_left, 1e-4);
        try testing.expectApproxEqAbs(lower + 4 * per_gap, radius.bottom_right, 1e-4);
        try testing.expectEqual(zui.CornerRadius.all(upper), rectangleRadius(frame, 1));
        try testing.expectEqual(radius, frame.drawnCornerRadius(1));
    }
}

test "a child keeps its own radius and the part around it nests around it, and a child that follows counts as its minimum" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openEnclosing(&ui, enclosing_width, .all(30), .round);
    roundedBox(&ui, 6, .round);
    nestedBox(&ui, .{ .width = .grow, .height = .fixed(20) }, .{ .minimum = 3 }, .round);
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const expected: zui.CornerRadius = .{ .top_left = 10, .top_right = 10, .bottom_left = 7, .bottom_right = 7 };
    try testing.expectEqual(expected, rectangleRadius(frame, 0));
    try testing.expectEqual(zui.CornerRadius.all(6), rectangleRadius(frame, 1));
    try testing.expectEqual(zui.CornerRadius.all(3), rectangleRadius(frame, 2));
}

test "a corner no child leads keeps its target held clear of the children near it, and a square target stays square" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openEnclosing(&ui, .{ .width = .fixed(100), .height = .fixed(64) }, .{ .top_left = 30, .top_right = 0, .bottom_left = 30, .bottom_right = 30 }, .round);
    ui.box(.{ .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(20) } } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const radius = rectangleRadius(frame, 0);
    try testing.expectApproxEqAbs(8 + @sqrt(32.0), radius.top_left, 1e-4);
    try testing.expectEqual(0, radius.top_right);
    try testing.expectEqual(30, radius.bottom_left);
    try testing.expectEqual(30, radius.bottom_right);
}

test "a part encloses through an undecorated row and around a child that encloses its own" {
    var ui: NestingUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openEnclosing(&ui, enclosing_width, .all(2), .round);
    ui.open(.{ .layout = .{ .sizing = .{ .width = .grow } } });
    openEnclosing(&ui, .{ .width = .grow, .height = .fit }, .all(2), .round);
    roundedBox(&ui, 8, .round);
    ui.close();
    ui.close();
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(zui.CornerRadius.all(16), rectangleRadius(frame, 0));
    try testing.expectEqual(zui.CornerRadius.all(12), rectangleRadius(frame, 1));
    try testing.expectEqual(zui.CornerRadius.all(8), rectangleRadius(frame, 2));
}

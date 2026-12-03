const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;

const path_limits: zui.Limits = .{ .max_elements = 32, .max_render_commands = 64, .max_path_points = 64, .max_paths = 8 };

const PathUi = zui.Context(.{
    .limits = path_limits,
    .commands = .initMany(&.{ .gradient, .path }),
    .features = .{ .trails = true, .safety_sweeps = true },
});

const LoweringUi = zui.Context(.{ .limits = path_limits });

const SmallUi = zui.Context(.{
    .limits = .{ .max_elements = 32, .max_render_commands = 64, .max_path_points = 8, .max_paths = 2 },
    .commands = .initOne(.path),
});

const ink: zui.Color = .rgb(0x203040);
const wash: zui.Color = .rgb(0xd0e0f0);
const sparkline = [_][2]f32{ .{ 0, 0 }, .{ 10, 5 }, .{ 20, 0 } };

fn beginFrame(ui: anytype) void {
    ui.beginFrame(&support.record(.zero, &.{}));
}

fn openPanel(ui: anytype) void {
    ui.open(.{ .id = .of("panel"), .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) }, .padding = .{ .left = 10, .top = 6 } } });
}

fn pathsOf(frame: anytype) []const PathUi.RenderCommand.Path {
    const static = struct {
        var found: [16]PathUi.RenderCommand.Path = undefined;
    };
    var count: usize = 0;
    for (frame.commands()) |command| if (command.payload == .path) {
        static.found[count] = command.payload.path;
        count += 1;
    };
    return static.found[0..count];
}

test "a polyline's points and verbs land in the frame's columns, from the content box's top left" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&sparkline, .{ .stroke = .{ .width = 2, .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const commands = frame.commands();
    try testing.expectEqual(1, commands.len);
    const path = commands[0].payload.path;
    try testing.expectEqual(PathUi.RenderCommand.Path{
        .origin = .{ 10, 6 },
        .tolerance = 0.25,
        .first_point = 0,
        .point_count = 3,
        .first_verb = 0,
        .verb_count = 3,
        .first_weight = 0,
        .paint = 0,
    }, path);
    try testing.expectEqual(zui.Id.of("panel").hash, commands[0].id);
    const data = frame.paths();
    try testing.expectEqualSlices([2]f32, &sparkline, data.points);
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .line }, data.verbs);
    try testing.expectEqual(0, data.weights.len);
    try testing.expectEqual(ink, data.paints[path.paint].stroke.color);
    try testing.expectEqual(.none, data.paints[path.paint].stroke.trail);

    const reach = std.math.sqrt2;
    const bounds = commands[0].bounds;
    try testing.expectApproxEqAbs(10 - reach, bounds.x, 1e-5);
    try testing.expectApproxEqAbs(6 - reach, bounds.y, 1e-5);
    try testing.expectApproxEqAbs(20 + 2 * reach, bounds.width, 1e-5);
    try testing.expectApproxEqAbs(5 + 2 * reach, bounds.height, 1e-5);
}

test "a closed path ends with a close, and its fill's command comes before its stroke's" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&sparkline, .{ .fill = .{ .color = wash, .rule = .even_odd }, .stroke = .{ .color = ink }, .closed = true });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const data = frame.paths();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .line, .close }, data.verbs);
    const paths = pathsOf(frame);
    try testing.expectEqual(2, paths.len);
    try testing.expectEqual(PathUi.PathPaint{ .fill = .{ .color = wash, .rule = .even_odd } }, data.paints[paths[0].paint]);
    try testing.expectEqual(ink, data.paints[paths[1].paint].stroke.color);
    try testing.expectEqual(paths[0].first_point, paths[1].first_point);
    try testing.expectEqual(4, paths[1].verb_count);
    try testing.expectEqual(zui.Rect{ .x = 10, .y = 6, .width = 20, .height = 5 }, frame.commands()[0].bounds);
}

test "the builder writes every verb, its weights, and an arc as conics" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    var shape = ui.beginPath(.{ .fill = .{ .color = wash } });
    shape.lineTo(.{ 4, 0 });
    shape.moveTo(.{ 0, 0 });
    shape.lineTo(.{ 10, 0 });
    shape.quadraticTo(.{ 15, 0 }, .{ 15, 5 });
    shape.cubicTo(.{ 15, 10 }, .{ 10, 15 }, .{ 5, 15 });
    shape.conicTo(.{ 0, 15 }, .{ 0, 10 }, 0.5);
    shape.rationalCubicTo(.{ 0, 5 }, .{ 2, 2 }, .{ 3, 1 }, .{ 2, 3 });
    shape.close();
    shape.arc(.{ 30, 20 }, .{ 10, 10 }, 0, std.math.pi);
    shape.arc(.{ 30, 20 }, .{ 5, 5 }, std.math.pi, -std.math.pi / 2.0);
    shape.end();
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const data = frame.paths();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .line, .move, .line, .quadratic, .cubic, .conic, .rational_cubic, .close, .move, .conic, .conic, .line, .conic }, data.verbs);
    try testing.expectEqual(1 + 1 + 1 + 2 + 3 + 2 + 3 + 1 + 2 * 2 + 1 + 2, data.points.len);
    const quarter_turn_weight = @cos(@as(f32, std.math.pi) / 4);
    try testing.expectEqualSlices(f32, &.{ 0.5, 2, 3, quarter_turn_weight, quarter_turn_weight, quarter_turn_weight }, data.weights);

    const arc_start = 1 + 1 + 1 + 2 + 3 + 2 + 3;
    try testing.expectApproxEqAbs(40, data.points[arc_start][0], 1e-5);
    try testing.expectApproxEqAbs(20, data.points[arc_start][1], 1e-5);
    const first_control = data.points[arc_start + 1];
    try testing.expectApproxEqAbs(40, first_control[0], 1e-4);
    try testing.expectApproxEqAbs(30, first_control[1], 1e-4);
    const half_turn_end = data.points[arc_start + 4];
    try testing.expectApproxEqAbs(20, half_turn_end[0], 1e-4);
    try testing.expectApproxEqAbs(20, half_turn_end[1], 1e-4);
    const inner_start = data.points[arc_start + 5];
    try testing.expectApproxEqAbs(25, inner_start[0], 1e-5);
    try testing.expectApproxEqAbs(20, inner_start[1], 1e-5);

    const path = pathsOf(frame)[0];
    try testing.expectEqual(13, path.verb_count);
    try testing.expectEqual(data.points.len, path.point_count);
}

test "an element's paths paint after its background and gradient and before its children, though declared after them" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } }, .decoration = .{ .background = .white }, .effects = &.{ .gradient = .{ .from = .black, .to = .white } } });
    ui.box(.{ .layout = .{ .sizing = .{ .width = .fixed(10), .height = .fixed(10) } }, .decoration = .{ .background = .black } });
    ui.path(&sparkline, .{ .stroke = .{ .color = ink } });
    ui.path(&sparkline, .{ .fill = .{ .color = wash }, .stroke = .{ .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    var kinds: [8]std.meta.Tag(PathUi.RenderCommand.Payload) = undefined;
    for (frame.commands(), 0..) |command, index| kinds[index] = command.payload;
    try testing.expectEqualSlices(std.meta.Tag(PathUi.RenderCommand.Payload), &.{ .rectangle, .gradient, .path, .path, .path, .rectangle }, kinds[0..frame.commands().len]);
    const data = frame.paths();
    const paths = pathsOf(frame);
    try testing.expect(data.paints[paths[0].paint] == .stroke);
    try testing.expect(data.paints[paths[1].paint] == .fill);
    try testing.expect(data.paints[paths[2].paint] == .stroke);
    try testing.expectEqual(3, paths[1].first_point);
}

test "a mitre join grows a stroke's bounds by its limit, a trail's by its widest point" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&sparkline, .{ .stroke = .{ .width = 2, .color = ink, .join = .mitre, .mitre_limit = 4 } });
    ui.path(&sparkline, .{ .stroke = .{ .color = ink, .join = .mitre, .widths = &.{ 1, 6, 2 }, .colors = &.{ ink, wash, ink } } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const commands = frame.commands();
    try testing.expectEqual(zui.Rect{ .x = 10 - 4, .y = 6 - 4, .width = 20 + 8, .height = 5 + 8 }, commands[0].bounds);
    const trail_reach = 3 * std.math.sqrt2;
    try testing.expectApproxEqAbs(20 + 2 * trail_reach, commands[1].bounds.width, 1e-5);

    const data = frame.paths();
    const trail = commands[1].payload.path;
    try testing.expectEqual(.widths_and_colors, data.paints[trail.paint].stroke.trail);
    try testing.expectEqualSlices(f32, &.{ 1, 6, 2 }, data.widths[trail.first_point..][0..trail.point_count]);
    try testing.expectEqualSlices(zui.Color, &.{ ink, wash, ink }, data.colors[trail.first_point..][0..trail.point_count]);
}

test "a path's tolerance is a quarter of a device pixel" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 800, 600 }, .scale = .{ 2, 2 }, .zoom = 1.5 } });
    openPanel(&ui);
    ui.path(&sparkline, .{ .stroke = .{ .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(0.25 / 3.0, frame.commands()[0].payload.path.tolerance);
}

test "a path past max_path_points is left out whole, and a later one that fits is still drawn" {
    var ui: SmallUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    const five = [_][2]f32{ .{ 0, 0 }, .{ 1, 1 }, .{ 2, 0 }, .{ 3, 1 }, .{ 4, 0 } };
    ui.path(&five, .{ .stroke = .{ .color = ink } });
    ui.path(&five, .{ .stroke = .{ .color = ink } });
    ui.path(&sparkline, .{ .stroke = .{ .color = wash } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);

    try testing.expectError(error.CapacityExceeded, frame.diagnostics.check());
    try testing.expect(frame.diagnostics.exceeded.contains(.max_path_points));
    try testing.expectEqual(13, frame.diagnostics.needed.get(.max_path_points));
    try testing.expectEqual(3, frame.diagnostics.needed.get(.max_paths));
    try testing.expectEqual(zui.Id.of("panel").hash, frame.diagnostics.first_dropped_id);
    const data = frame.paths();
    try testing.expectEqual(8, data.points.len);
    try testing.expectEqualSlices([2]f32, &sparkline, data.points[5..]);
    const paths = pathsOf(frame);
    try testing.expectEqual(2, paths.len);
    try testing.expectEqual(5, paths[1].first_point);
}

test "a path past max_paths is left out and counted" {
    var ui: SmallUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{.{ 0, 0 }}, .{ .stroke = .{ .color = ink, .cap = .round } });
    ui.path(&.{.{ 1, 1 }}, .{ .stroke = .{ .color = ink, .cap = .round } });
    var third = ui.beginPath(.{ .stroke = .{ .color = ink } });
    third.lineTo(.{ 2, 2 });
    third.end();
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);

    try testing.expect(frame.diagnostics.exceeded.contains(.max_paths));
    try testing.expect(!frame.diagnostics.exceeded.contains(.max_path_points));
    try testing.expectEqual(3, frame.diagnostics.needed.get(.max_paths));
    try testing.expectEqual(2, frame.paths().points.len);
    try testing.expectEqual(2, pathsOf(frame).len);
}

test "a builder that outgrows the columns leaves its path out whole, and the paths after it are drawn" {
    var ui: SmallUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    var long = ui.beginPath(.{ .stroke = .{ .color = ink } });
    long.moveTo(.{ 0, 0 });
    for (0..4) |step| long.quadraticTo(.{ @floatFromInt(step), 1 }, .{ @floatFromInt(step + 1), 0 });
    long.end();
    ui.path(&sparkline, .{ .stroke = .{ .color = wash } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);

    try testing.expect(frame.diagnostics.exceeded.contains(.max_path_points));
    try testing.expectEqual(12, frame.diagnostics.needed.get(.max_path_points));
    const data = frame.paths();
    try testing.expectEqualSlices([2]f32, &sparkline, data.points);
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .line }, data.verbs);
    try testing.expectEqual(1, pathsOf(frame).len);
}

test "a renderer that does not draw paths gets none, and the frame says they were lowered" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } }, .decoration = .{ .background = .white } });
    ui.path(&sparkline, .{ .stroke = .{ .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    try testing.expectEqual(1, frame.commands().len);
    try testing.expectEqual(zui.CommandSet.initOne(.path), frame.diagnostics.lowered);
    try testing.expectEqual(3, frame.paths().points.len);
}

test "a path outside its element's clip is culled by its own bounds" {
    var ui: PathUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } }, .clip = .both });
    ui.path(&.{ .{ 200, 0 }, .{ 300, 10 } }, .{ .stroke = .{ .color = ink } });
    ui.path(&.{ .{ -20, 0 }, .{ 20, 10 } }, .{ .stroke = .{ .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const paths = pathsOf(frame);
    try testing.expectEqual(1, paths.len);
    try testing.expectEqual(2, paths[0].first_point);
}

test "a context without paths reserves nothing for them" {
    const PlainUi = zui.Context(.{ .limits = .{ .max_elements = 32, .max_render_commands = 64 }, .commands = .initOne(.path) });
    comptime std.debug.assert(!PlainUi.has_paths);
    comptime std.debug.assert(!@hasField(PlainUi.RenderCommand.Payload, "path"));
    comptime std.debug.assert(@sizeOf(@FieldType(PlainUi, "open_path")) == 0);
    var ui: PlainUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(0, frame.paths().points.len);
}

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

fn rectanglesOf(frame: anytype, buffer: []zui.Rect) []zui.Rect {
    var count: usize = 0;
    for (frame.commands()) |command| if (command.payload == .rectangle) {
        buffer[count] = command.bounds;
        count += 1;
    };
    return buffer[0..count];
}

test "a renderer that does not draw paths gets each stroke as dots every half width along it, the frame saying it was lowered" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{ .{ 0, 0 }, .{ 10, 0 } }, .{ .stroke = .{ .width = 2, .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    try testing.expectEqual(zui.CommandSet.initOne(.path), frame.diagnostics.lowered);
    const commands = frame.commands();
    try testing.expectEqual(11, commands.len);
    for (commands, 0..) |command, index| {
        try testing.expectEqual(zui.Rect{ .x = 9 + @as(f32, @floatFromInt(index)), .y = 5, .width = 2, .height = 2 }, command.bounds);
        try testing.expectEqual(ink, command.payload.rectangle.color);
        try testing.expectEqual(zui.CornerRadius.all(1), command.payload.rectangle.corner_radius);
        try testing.expectEqual(zui.Id.of("panel").hash, command.id);
    }
    try testing.expectEqual(2, frame.paths().points.len);
}

test "a lowered fill is a rectangle one device step tall for each run of a row inside it" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{ .{ 0, 0 }, .{ 4, 0 }, .{ 4, 3 }, .{ 0, 3 } }, .{ .fill = .{ .color = wash } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    var buffer: [8]zui.Rect = undefined;
    try testing.expectEqualSlices(zui.Rect, &.{
        .{ .x = 10, .y = 6, .width = 4, .height = 1 },
        .{ .x = 10, .y = 7, .width = 4, .height = 1 },
        .{ .x = 10, .y = 8, .width = 4, .height = 1 },
    }, rectanglesOf(frame, &buffer));
    try testing.expectEqual(wash, frame.commands()[0].payload.rectangle.color);
}

fn squareWithHole(ui: anytype, rule: zui.FillRule) void {
    var shape = ui.beginPath(.{ .fill = .{ .color = wash, .rule = rule } });
    for ([_][2][2]f32{ .{ .{ 0, 0 }, .{ 6, 6 } }, .{ .{ 2, 2 }, .{ 4, 4 } } }) |square| {
        const low = square[0];
        const high = square[1];
        shape.moveTo(low);
        shape.lineTo(.{ high[0], low[1] });
        shape.lineTo(high);
        shape.lineTo(.{ low[0], high[1] });
        shape.close();
    }
    shape.end();
}

test "a lowered fill keeps its rule: a hole wound the same way is filled by non_zero and left by even_odd" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var buffer: [16]zui.Rect = undefined;

    beginFrame(&ui);
    openPanel(&ui);
    squareWithHole(&ui, .non_zero);
    ui.close();
    const non_zero = ui.endFrame();
    try non_zero.diagnostics.check();
    const filled = rectanglesOf(non_zero, &buffer);
    try testing.expectEqual(6, filled.len);
    for (filled) |row| try testing.expectEqual(6, row.width);
    ui.release(non_zero);

    beginFrame(&ui);
    openPanel(&ui);
    squareWithHole(&ui, .even_odd);
    ui.close();
    const even_odd = ui.endFrame();
    defer ui.release(even_odd);
    try even_odd.diagnostics.check();
    const holed = rectanglesOf(even_odd, &buffer);
    try testing.expectEqual(8, holed.len);
    try testing.expectEqual(zui.Rect{ .x = 10, .y = 8, .width = 2, .height = 1 }, holed[2]);
    try testing.expectEqual(zui.Rect{ .x = 14, .y = 8, .width = 2, .height = 1 }, holed[3]);
}

test "a lowered stroke's dots follow its dashes" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{ .{ 0, 0 }, .{ 10, 0 } }, .{ .stroke = .{ .color = ink, .dashes = .of(&.{ 2, 2 }) } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    var buffer: [32]zui.Rect = undefined;
    const dots = rectanglesOf(frame, &buffer);
    try testing.expectEqual(12, dots.len);
    const centres = [_]f32{ 0, 0.5, 1, 1.5, 4, 4.5, 5, 5.5, 8, 8.5, 9, 9.5 };
    for (dots, centres) |dot, centre| try testing.expectEqual(@round(10 + centre - 0.5), dot.x);
}

test "a lowered trail's dots take its width and color at each point" {
    const TrailLoweringUi = zui.Context(.{ .limits = path_limits, .features = .{ .trails = true } });
    var ui: TrailLoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{ .{ 0, 0 }, .{ 10, 0 } }, .{ .stroke = .{ .color = ink, .widths = &.{ 1, 3 }, .colors = &.{ ink, wash } } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    const commands = frame.commands();
    const first = commands[0];
    const last = commands[commands.len - 1];
    try testing.expectEqual(1, first.bounds.width);
    try testing.expectEqual(ink, first.payload.rectangle.color);
    try testing.expectEqual(3, last.bounds.width);
    try testing.expectEqual(wash, last.payload.rectangle.color);
    const middle = commands[commands.len / 2].payload.rectangle.color;
    try testing.expect(middle.r != ink.r and middle.r != wash.r);
}

test "a lowered path of one point is a dot when its cap is round, and nothing otherwise" {
    var ui: LoweringUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    openPanel(&ui);
    ui.path(&.{.{ 5, 5 }}, .{ .stroke = .{ .width = 4, .color = ink, .cap = .round } });
    ui.path(&.{.{ 5, 5 }}, .{ .stroke = .{ .width = 4, .color = ink } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try frame.diagnostics.check();

    var buffer: [4]zui.Rect = undefined;
    try testing.expectEqualSlices(zui.Rect, &.{.{ .x = 13, .y = 9, .width = 4, .height = 4 }}, rectanglesOf(frame, &buffer));
}

test "a lowered path whose rectangles do not all fit is left out whole, and a later one that fits is drawn" {
    const TightUi = zui.Context(.{ .limits = .{ .max_elements = 32, .max_render_commands = 16, .max_path_points = 16, .max_paths = 4 } });
    var ui: TightUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    beginFrame(&ui);
    ui.open(.{ .id = .of("panel"), .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } }, .decoration = .{ .background = .white } });
    ui.path(&.{ .{ 0, 0 }, .{ 20, 0 } }, .{ .stroke = .{ .color = ink } });
    ui.path(&.{.{ 5, 5 }}, .{ .stroke = .{ .color = wash, .cap = .round } });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);

    try testing.expect(frame.diagnostics.exceeded.contains(.max_render_commands));
    try testing.expect(frame.diagnostics.needed.get(.max_render_commands) >= 1 + 41 + 1);
    const commands = frame.commands();
    try testing.expectEqual(2, commands.len);
    try testing.expectEqual(zui.Color.white, commands[0].payload.rectangle.color);
    try testing.expectEqual(wash, commands[1].payload.rectangle.color);
}

const HitUi = zui.Context(.{ .limits = path_limits, .commands = .initOne(.path) });
const edge: zui.Id = .of("edge");

const HitScene = struct {
    points: []const [2]f32,
    hit: zui.PathHit,
    clips: bool = false,
};

/// Declares the scene twice with the pointer at `pointer`, and answers
/// whether the second frame finds the edge hovered, as the first drew it.
fn hoversEdge(scene: HitScene, pointer: [2]f32) !bool {
    var ui: HitUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var sampler: zui.InputSampler = .{};
    var events: [8]zui.Event = undefined;
    var hovered = false;
    for (1..3) |frame_number| {
        const now = zui.Instant.zero.addNanoseconds(frame_number * support.frame_interval_ns);
        ui.beginFrame(&support.record(now, sampler.sample(now, .{ .pointer = pointer }, &events)));
        hovered = ui.hovered(edge);
        ui.open(.{ .id = edge, .interactive = true, .clip = if (scene.clips) .both else .none, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } } });
        ui.path(scene.points, .{ .stroke = .{ .color = ink, .width = 2 }, .hit = scene.hit });
        ui.close();
        const frame = ui.endFrame();
        try frame.diagnostics.check();
        ui.release(frame);
    }
    return hovered;
}

test "an element hit along its stroke is hit within reach of its line and not elsewhere in its box" {
    const line: HitScene = .{ .points = &.{ .{ 10, 25 }, .{ 90, 25 } }, .hit = .{ .stroke = 4 } };
    try testing.expect(try hoversEdge(line, .{ 50, 27 }));
    try testing.expect(try hoversEdge(line, .{ 50, 21.5 }));
    try testing.expect(!try hoversEdge(line, .{ 50, 40 }));
    try testing.expect(try hoversEdge(line, .{ 7, 25 }));
    try testing.expect(!try hoversEdge(line, .{ 5, 25 }));

    const across_box: HitScene = .{ .points = line.points, .hit = .none };
    try testing.expect(try hoversEdge(across_box, .{ 50, 40 }));
}

test "a stroke hit at a join reaches round its outside and stops short inside the bend" {
    const bend: HitScene = .{ .points = &.{ .{ 10, 10 }, .{ 50, 40 }, .{ 90, 10 } }, .hit = .{ .stroke = 4 } };
    try testing.expect(try hoversEdge(bend, .{ 50, 43 }));
    try testing.expect(!try hoversEdge(bend, .{ 50, 46 }));
    try testing.expect(try hoversEdge(bend, .{ 50, 35.5 }));
    try testing.expect(!try hoversEdge(bend, .{ 50, 34 }));
}

test "a stroke hit reaches past its element's box, but not past its clip" {
    const long: HitScene = .{ .points = &.{ .{ 10, 25 }, .{ 150, 25 } }, .hit = .{ .stroke = 4 } };
    try testing.expect(try hoversEdge(long, .{ 120, 25 }));
    const clipped: HitScene = .{ .points = long.points, .hit = long.hit, .clips = true };
    try testing.expect(!try hoversEdge(clipped, .{ 120, 25 }));
    try testing.expect(try hoversEdge(clipped, .{ 80, 25 }));
}

test "a stroke hit follows a curve as it is flattened" {
    const points: [3][2]f32 = .{ .{ 10, 40 }, .{ 50, 0 }, .{ 90, 40 } };
    var ui: HitUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    var sampler: zui.InputSampler = .{};
    var events: [8]zui.Event = undefined;
    const apex: [2]f32 = .{ 50, 20 };
    for (1..3) |frame_number| {
        const now = zui.Instant.zero.addNanoseconds(frame_number * support.frame_interval_ns);
        ui.beginFrame(&support.record(now, sampler.sample(now, .{ .pointer = apex }, &events)));
        if (frame_number == 2) try testing.expect(ui.hovered(edge));
        ui.open(.{ .id = edge, .interactive = true, .layout = .{ .sizing = .{ .width = .fixed(100), .height = .fixed(50) } } });
        var arch = ui.beginPath(.{ .stroke = .{ .color = ink }, .hit = .{ .stroke = 1 } });
        arch.moveTo(points[0]);
        arch.quadraticTo(points[1], points[2]);
        arch.end();
        ui.close();
        const frame = ui.endFrame();
        try frame.diagnostics.check();
        ui.release(frame);
    }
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

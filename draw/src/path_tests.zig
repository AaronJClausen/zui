const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("root.zig");
const reference = zui_draw.reference;

const testing = std.testing;

const fonts: zui_glyphs.testing.BoxFonts = .{};

const Ui = zui.Context(.{
    .limits = .{ .max_path_points = 64, .max_paths = 8 },
    .commands = .initMany(&.{ .transform, .path }),
    .features = .{ .trails = true },
});
const Command = Ui.RenderCommand;
const Builder = zui_draw.SceneBuilder(Command);
const Paint = zui.PathPaint;
const Primitives = zui_draw.Primitives(zui.Color);

const white: zui.Color = .white;
const half_white: zui.Color = .rgba(0xffffff80);
const on_device: zui_draw.Device = .{ .materials = false, .paths = true };

fn rect(x: f32, y: f32, width: f32, height: f32) zui.Rect {
    return .{ .x = x, .y = y, .width = width, .height = height };
}

fn strokeOf(width: f32, color: zui.Color, join: zui.Join, cap: zui.Cap) Paint.Stroke {
    return .{ .width = width, .color = color, .join = join, .mitre_limit = 4, .cap = cap, .dashes = .none, .dash_offset = 0, .trail = .none };
}

/// A frame's path columns and the commands that index them, each path's
/// bounds the whole viewport.
const Paths = struct {
    points: [256][2]f32 = undefined,
    point_count: u32 = 0,
    verbs: [256]zui.PathVerb = undefined,
    verb_count: u32 = 0,
    weights: [16]f32 = undefined,
    weight_count: u32 = 0,
    widths: [256]f32 = @splat(0),
    colors: [256]zui.Color = @splat(.transparent),
    paints: [16]Paint = undefined,
    paint_count: u32 = 0,
    commands: [32]Command = undefined,
    command_count: u32 = 0,
    scale: f32 = 1,

    fn add(paths: *Paths, points: []const [2]f32, verbs: []const zui.PathVerb, weights: []const f32, paint: Paint) void {
        @memcpy(paths.points[paths.point_count..][0..points.len], points);
        @memcpy(paths.verbs[paths.verb_count..][0..verbs.len], verbs);
        @memcpy(paths.weights[paths.weight_count..][0..weights.len], weights);
        paths.paints[paths.paint_count] = paint;
        paths.commands[paths.command_count] = .{ .bounds = rect(0, 0, 1000, 1000), .id = paths.command_count + 1, .payload = .{ .path = .{
            .origin = .{ 0, 0 },
            .tolerance = 0.25 / paths.scale,
            .first_point = paths.point_count,
            .point_count = @intCast(points.len),
            .first_verb = paths.verb_count,
            .verb_count = @intCast(verbs.len),
            .first_weight = paths.weight_count,
            .paint = paths.paint_count,
        } } };
        paths.point_count += @intCast(points.len);
        paths.verb_count += @intCast(verbs.len);
        paths.weight_count += @intCast(weights.len);
        paths.paint_count += 1;
        paths.command_count += 1;
    }

    /// A move and a line to each point after the first, closed when
    /// `closed`.
    fn polyline(paths: *Paths, points: []const [2]f32, closed: bool, paint: Paint) void {
        var verbs: [64]zui.PathVerb = undefined;
        verbs[0] = .move;
        for (verbs[1..points.len]) |*verb| verb.* = .line;
        var count = points.len;
        if (closed) {
            verbs[count] = .close;
            count += 1;
        }
        paths.add(points, verbs[0..count], &.{}, paint);
    }

    fn stroke(paths: *Paths, points: []const [2]f32, closed: bool, paint: Paint.Stroke) void {
        paths.polyline(points, closed, .{ .stroke = paint });
    }

    fn fill(paths: *Paths, points: []const [2]f32, color: zui.Color, rule: zui.FillRule) void {
        paths.polyline(points, true, .{ .fill = .{ .color = color, .rule = rule } });
    }

    /// An open polyline whose stroke takes a width and a color at each
    /// point.
    fn trail(paths: *Paths, points: []const [2]f32, widths: []const f32, colors: []const zui.Color, paint: Paint.Stroke) void {
        @memcpy(paths.widths[paths.point_count..][0..widths.len], widths);
        @memcpy(paths.colors[paths.point_count..][0..colors.len], colors);
        var trailed = paint;
        trailed.trail = if (colors.len == 0) .widths else if (widths.len == 0) .colors else .widths_and_colors;
        paths.stroke(points, false, trailed);
    }

    fn command(paths: *Paths, payload: Command.Payload) void {
        paths.commands[paths.command_count] = .{ .bounds = rect(0, 0, 1000, 1000), .id = paths.command_count + 1, .payload = payload };
        paths.command_count += 1;
    }

    fn data(paths: *const Paths) Builder.PathData {
        return .{
            .points = paths.points[0..paths.point_count],
            .verbs = paths.verbs[0..paths.verb_count],
            .weights = paths.weights[0..paths.weight_count],
            .widths = paths.widths[0..paths.point_count],
            .colors = paths.colors[0..paths.point_count],
            .paints = paths.paints[0..paths.paint_count],
        };
    }
};

/// Paths built and drawn by the reference into a target cleared to black.
fn Drawing(comptime format: zui.OutputFormat) type {
    return struct {
        const Self = @This();
        const Texel = reference.Target(format).Texel;

        builder: Builder,
        texels: []Texel,
        target: reference.Target(format),

        fn init(size: [2]u32, capacities: zui_draw.Capacities) !Self {
            var builder: Builder = try .init(testing.allocator, capacities);
            errdefer builder.deinit(testing.allocator);
            const texels = try testing.allocator.alloc(Texel, @as(usize, size[0]) * size[1]);
            return .{ .builder = builder, .texels = texels, .target = .{ .texels = texels, .width = size[0], .height = size[1] } };
        }

        fn deinit(self: *Self) void {
            testing.allocator.free(self.texels);
            self.builder.deinit(testing.allocator);
        }

        fn draw(self: *Self, paths: *const Paths, device: zui_draw.Device) !Builder.Scene {
            const scale = paths.scale;
            const viewport: [2]f32 = .{ @as(f32, @floatFromInt(self.target.width)) / scale, @as(f32, @floatFromInt(self.target.height)) / scale };
            self.builder.buildWithPaths(paths.commands[0..paths.command_count], paths.data(), .{ .now = .zero, .viewport = viewport, .scale = @splat(scale) }, &fonts, device);
            const scene = self.builder.scene();
            try zui_draw.testing.expectGuarantees(scene);
            reference.clear(self.target, zui.Color.black);
            reference.drawScene(scene, self.target, {});
            return scene;
        }

        fn level(self: *const Self, x: u32, y: u32) u8 {
            return self.target.texel(x, y)[0];
        }

        fn brightest(self: *const Self) u8 {
            var most: u8 = 0;
            for (self.texels) |texel| most = @max(most, texel[0]);
            return most;
        }

        /// The coverage down column `x`, summed: a stroke's thickness
        /// there.
        fn columnCoverage(self: *const Self, x: u32) f32 {
            var sum: f32 = 0;
            for (0..self.target.height) |y| sum += @as(f32, @floatFromInt(self.level(x, @intCast(y)))) / 255;
            return sum;
        }
    };
}

fn drawn(size: [2]u32, paths: *const Paths) !Drawing(.sdr) {
    var drawing: Drawing(.sdr) = try .init(size, .{});
    errdefer drawing.deinit();
    _ = try drawing.draw(paths, on_device);
    return drawing;
}

fn kindCount(scene: Builder.Scene, kind: zui_draw.Kind) usize {
    var count: usize = 0;
    for (scene.primitives) |primitive| count += @intFromBool(primitive.header.kind == kind);
    return count;
}

test "a straight polyline read from its points makes the records the flattening's walk makes" {
    const points = [_][2]f32{ .{ -6, 10 }, .{ 10, 10 }, .{ 10, 10.0001 }, .{ 10, 2 }, .{ 30, 26 }, .{ 31, 2 }, .{ 50, 14 }, .{ 70, 14 } };
    const widths = [_]f32{ 1, 3, 3, std.math.nan(f32), 8, 2, 5, 1 };
    const colors = [_]zui.Color{ .rgb(0xff0000), .rgb(0x00ff00), .rgb(0x00ff00), half_white, .transparent, .rgb(0x0000ff), white, .rgb(0x102030) };
    const strokes = [_]Paint.Stroke{ strokeOf(3, white, .mitre, .square), strokeOf(2, half_white, .bevel, .round), strokeOf(4, white, .round, .butt) };
    for ([_]f32{ 0, 16 }, [_][2]u32{ .{ 64, 32 }, .{ 112, 64 } }) |shift, size| for (strokes) |paint| for ([_]Paint.Trail{ .none, .widths_and_colors }) |trail| {
        var shifted = points;
        for (&shifted) |*point| point.* = .{ point[0] + shift, point[1] + shift };
        var straight: Paths = .{};
        var walked: Paths = .{};
        for ([_]*Paths{ &straight, &walked }) |paths| {
            @memcpy(paths.widths[0..widths.len], &widths);
            @memcpy(paths.colors[0..colors.len], &colors);
        }
        var trailed = paint;
        trailed.trail = trail;
        const verbs = [_]zui.PathVerb{ .move, .line, .line, .line, .line, .line, .line, .line };
        straight.add(&shifted, &verbs, &.{}, .{ .stroke = trailed });
        walked.add(&(shifted ++ [_][2]f32{.{ -100, -100 }}), &(verbs ++ [_]zui.PathVerb{.move}), &.{}, .{ .stroke = trailed });
        var straight_drawing = try drawn(size, &straight);
        defer straight_drawing.deinit();
        var walked_drawing = try drawn(size, &walked);
        defer walked_drawing.deinit();
        const made_straight = straight_drawing.builder.scene();
        const made_walking = walked_drawing.builder.scene();
        try testing.expect(made_straight.primitives.len >= 4);
        try testing.expectEqual(made_walking.diagnostics.segments, made_straight.diagnostics.segments);
        const culled_dot: u32 = @intFromBool(paint.cap == .round);
        try testing.expectEqual(made_walking.diagnostics.culled, made_straight.diagnostics.culled + culled_dot);
        try testing.expectEqual(made_walking.primitives.len, made_straight.primitives.len);
        for (made_straight.primitives, made_walking.primitives) |a, b| try testing.expectEqual(std.mem.toBytes(a), std.mem.toBytes(b));
    };
}

test "an open subpath of curves read from its points makes the records the flattening's walk makes" {
    const points = [_][2]f32{
        .{ 4, 20 },
        .{ 20, 20 },
        .{ 10, 2 },
        .{ 30, 4 },
        .{ 30, 4.0001 },
        .{ 44, 30 },
        .{ 50, 6 },
        .{ 50, 6 },
        .{ 50, 6 },
        .{ 50, 6 },
        .{ 58, 6 },
        .{ 120, 40 },
        .{ 2, 40 },
        .{ 66, 18 },
    };
    const verbs = [_]zui.PathVerb{ .move, .cubic, .line, .quadratic, .cubic, .cubic, .line };
    const widths = [_]f32{ 1, 3, 3, 2, 6, 4, 4, 2, 2, 2, 5, 1, 1, 3 };
    const colors = [_]zui.Color{ .rgb(0xff0000), .rgb(0x00ff00), .rgb(0x00ff00), half_white, .transparent, .rgb(0x0000ff), white, white, white, white, .rgb(0x102030), half_white, half_white, white };
    const strokes = [_]Paint.Stroke{ strokeOf(3, white, .mitre, .square), strokeOf(2, half_white, .bevel, .round), strokeOf(4, white, .round, .butt) };
    for ([_]f32{ 0, 16 }, [_][2]u32{ .{ 80, 48 }, .{ 128, 80 } }) |shift, size| for (strokes) |paint| for ([_]Paint.Trail{ .none, .widths_and_colors }) |trail| {
        var shifted = points;
        for (&shifted) |*point| point.* = .{ point[0] + shift, point[1] + shift };
        var read: Paths = .{};
        var walked: Paths = .{};
        for ([_]*Paths{ &read, &walked }) |paths| {
            @memcpy(paths.widths[0..widths.len], &widths);
            @memcpy(paths.colors[0..colors.len], &colors);
        }
        var trailed = paint;
        trailed.trail = trail;
        read.add(&shifted, &verbs, &.{}, .{ .stroke = trailed });
        walked.add(&(shifted ++ [_][2]f32{.{ -100, -100 }}), &(verbs ++ [_]zui.PathVerb{.move}), &.{}, .{ .stroke = trailed });
        var read_drawing = try drawn(size, &read);
        defer read_drawing.deinit();
        var walked_drawing = try drawn(size, &walked);
        defer walked_drawing.deinit();
        const made_reading = read_drawing.builder.scene();
        const made_walking = walked_drawing.builder.scene();
        try testing.expect(made_reading.primitives.len >= 12);
        try testing.expectEqual(made_walking.diagnostics.segments, made_reading.diagnostics.segments);
        const culled_dot: u32 = @intFromBool(paint.cap == .round);
        try testing.expectEqual(made_walking.diagnostics.culled, made_reading.diagnostics.culled + culled_dot);
        try testing.expectEqual(made_walking.primitives.len, made_reading.primitives.len);
        for (made_reading.primitives, made_walking.primitives) |a, b| try testing.expectEqual(std.mem.toBytes(a), std.mem.toBytes(b));
    };
}

test "a line longer than is read at once makes the records the flattening's walk makes, wherever points are dropped, and at any room for them" {
    var random: std.Random.DefaultPrng = .init(18);
    var points: [241][2]f32 = undefined;
    for (&points, 0..) |*point, index| point.* = if (index > 0 and random.random().uintLessThan(u8, 24) == 0)
        .{ points[index - 1][0] + 0.0002, points[index - 1][1] }
    else
        .{ 20 + 80 * random.random().float(f32), 20 + 60 * random.random().float(f32) };
    const lines = [_]zui.PathVerb{.line} ** 240;
    const curves = [_]zui.PathVerb{ .cubic, .line, .quadratic } ** 40;
    for ([_][]const zui.PathVerb{ &lines, &curves }) |verbs| for ([_]f32{ 0.75, 1 }) |scale| for ([_]Paint.Trail{ .none, .widths, .colors, .widths_and_colors }) |trail| for ([_]zui.Join{ .round, .mitre }) |join| {
        var paint = strokeOf(3, half_white, join, .square);
        paint.trail = trail;
        var read: Paths = .{ .scale = scale };
        for (&read.widths, &read.colors, 0..) |*width, *color, index| {
            width.* = switch (index % 37) {
                0, 1 => 0,
                9 => std.math.nan(f32),
                17 => std.math.inf(f32),
                26 => -2,
                else => 0.3 * @as(f32, @floatFromInt(1 + index % 11)),
            };
            color.* = if (index % 23 < 3) .transparent else .rgba(0x10203040 +% 0x01030507 *% @as(u32, @intCast(index)));
        }
        var walked = read;
        read.add(&points, &[_]zui.PathVerb{.move}, &.{}, .{ .stroke = paint });
        @memcpy(read.verbs[1..][0..verbs.len], verbs);
        read.commands[0].payload.path.verb_count += @intCast(verbs.len);
        read.verb_count += @intCast(verbs.len);
        walked.add(&(points ++ [_][2]f32{.{ -100, -100 }}), read.verbs[0..read.verb_count], &.{}, .{ .stroke = paint });
        walked.verbs[walked.verb_count] = .move;
        walked.verb_count += 1;
        walked.commands[0].payload.path.verb_count += 1;

        var made: usize = 0;
        for ([_]?u32{ null, 0, 1, 100, 126, 200 }) |room| {
            var read_drawing: Drawing(.sdr) = try .init(.{ 100, 80 }, .{ .primitives = room orelse 4096 });
            defer read_drawing.deinit();
            var walked_drawing: Drawing(.sdr) = try .init(.{ 100, 80 }, .{ .primitives = room orelse 4096 });
            defer walked_drawing.deinit();
            const made_reading = try read_drawing.draw(&read, on_device);
            const made_walking = try walked_drawing.draw(&walked, on_device);
            if (room == null) made = made_reading.primitives.len;
            try testing.expect(made > 150);
            try testing.expectEqual(made_walking.diagnostics.segments, made_reading.diagnostics.segments);
            try testing.expectEqual(made_walking.diagnostics.culled, made_reading.diagnostics.culled);
            try testing.expectEqual(made_walking.diagnostics.needed, made_reading.diagnostics.needed);
            try testing.expectEqual(made_walking.diagnostics.left_out, made_reading.diagnostics.left_out);
            try testing.expectEqual(made_walking.batches.len, made_reading.batches.len);
            try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(made_walking.primitives), std.mem.sliceAsBytes(made_reading.primitives));
        }
    };
}

test "a stroke's pieces are segments, each holding its neighbours, the two records of a joint the same there" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 2, 10 }, .{ 10, 10 }, .{ 10, 2 }, .{ 20, 2 } }, false, strokeOf(2, white, .mitre, .square));
    var drawing = try drawn(.{ 24, 16 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expectEqual(3, scene.primitives.len);
    try testing.expectEqual(3, scene.diagnostics.segments);
    const first = scene.primitives[0].segment;
    const second = scene.primitives[1].segment;
    try testing.expectEqual(zui_draw.End.square, first.header.start);
    try testing.expectEqual(zui_draw.End.mitre_join, first.header.finish);
    try testing.expectEqual([4][2]f32{ .{ 0, 0 }, .{ 2, 10 }, .{ 10, 10 }, .{ 10, 2 } }, first.points);
    try testing.expectEqual([4]f32{ 0, 1, 1, 1 }, first.half_widths);
    try testing.expectEqual(first.header.finish, second.header.start);
    try testing.expectEqualSlices([2]f32, first.points[1..4], second.points[0..3]);
    try testing.expectEqual(zui_draw.End.square, scene.primitives[2].segment.header.finish);
}

test "a join's pixels are owned once when their distances tie" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 2, 10 }, .{ 10, 10 }, .{ 10, 2 } }, false, strokeOf(4, half_white, .mitre, .butt));
    var drawing = try drawn(.{ 16, 16 }, &paths);
    defer drawing.deinit();
    for (8..12) |y| for (8..12) |x| try testing.expectEqual(128, drawing.level(@intCast(x), @intCast(y)));
    try testing.expectEqual(128, drawing.brightest());
    try testing.expectEqual(0, drawing.level(12, 10));
    try testing.expectEqual(0, drawing.level(10, 12));
}

/// Whether `point` lies within `reach` of the piece from `a` to `b`,
/// short of `b` by `margin` when `ends_at_b`, and of `a` when
/// `ends_at_a`.
fn nearPiece(point: [2]f32, a: [2]f32, b: [2]f32, reach: f32, ends_at_a: bool, ends_at_b: bool, margin: f32) bool {
    const d: [2]f32 = .{ b[0] - a[0], b[1] - a[1] };
    const length = @sqrt(d[0] * d[0] + d[1] * d[1]);
    const along = ((point[0] - a[0]) * d[0] + (point[1] - a[1]) * d[1]) / length;
    if (ends_at_a and along < margin) return false;
    if (ends_at_b and along > length - margin) return false;
    const t = std.math.clamp(along / length, 0, 1);
    const nearest: [2]f32 = .{ a[0] + d[0] * t, a[1] + d[1] * t };
    const off: [2]f32 = .{ point[0] - nearest[0], point[1] - nearest[1] };
    return off[0] * off[0] + off[1] * off[1] <= reach * reach;
}

test "a mitre and a bevel have no seam, and only the mitre reaches past the bevel's cut" {
    const joint: [2]f32 = .{ 40.5, 40.5 };
    const turn: f32 = std.math.pi / 3.0;
    const start: [2]f32 = .{ 10.5, 40.5 };
    const finish: [2]f32 = .{ joint[0] + 30 * @cos(turn), joint[1] - 30 * @sin(turn) };
    const half_width: f32 = 8;
    const core_reach = half_width * @cos(turn / 2) - 0.75;
    for ([_]zui.Join{ .mitre, .bevel }) |join| {
        var paths: Paths = .{};
        paths.stroke(&.{ start, joint, finish }, false, strokeOf(2 * half_width, white, join, .butt));
        var drawing = try drawn(.{ 80, 60 }, &paths);
        defer drawing.deinit();
        var solid_pixels: u32 = 0;
        for (0..60) |y| for (0..80) |x| {
            const centre: [2]f32 = .{ @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5 };
            const in_core = nearPiece(centre, start, joint, core_reach, true, false, 0.75) or nearPiece(centre, joint, finish, core_reach, false, true, 0.75);
            if (!in_core) continue;
            try testing.expectEqual(255, drawing.level(@intCast(x), @intCast(y)));
            solid_pixels += 1;
        };
        try testing.expect(solid_pixels > 400);
        const past_the_cut = drawing.level(44, 47);
        if (join == .mitre) try testing.expect(past_the_cut > 128) else try testing.expectEqual(0, past_the_cut);
    }
}

test "a hairline of a quarter pixel keeps its exact area, across a row and at a slope" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 2, 5.3 }, .{ 30, 5.3 } }, false, strokeOf(0.25, white, .round, .butt));
    paths.stroke(&.{ .{ 5, 40 }, .{ 75, 10 } }, false, strokeOf(0.25, white, .round, .butt));
    var drawing = try drawn(.{ 80, 48 }, &paths);
    defer drawing.deinit();
    for (3..29) |x| {
        try testing.expectEqual(64, drawing.level(@intCast(x), 5));
        try testing.expectEqual(0, drawing.level(@intCast(x), 4));
        try testing.expectEqual(0, drawing.level(@intCast(x), 6));
    }
    const slope: f32 = 30.0 / 70.0;
    const thickness = 0.25 * @sqrt(1 + slope * slope);
    for ([_]u32{ 20, 40, 60 }) |x| {
        var sum: f32 = 0;
        for (8..42) |y| sum += @as(f32, @floatFromInt(drawing.level(x, @intCast(y)))) / 255;
        try testing.expectApproxEqAbs(thickness, sum, 3.0 / 510.0 + 1e-4);
    }
}

test "a trail tapering from 1 to 12 is as thick at each column as its exact outline" {
    var paths: Paths = .{};
    paths.trail(&.{ .{ 10, 30 }, .{ 110, 30 } }, &.{ 1, 12 }, &.{}, strokeOf(1, white, .round, .butt));
    var drawing = try drawn(.{ 120, 60 }, &paths);
    defer drawing.deinit();
    const tilt: f32 = (0.5 - 6.0) / 100.0;
    const lean = @sqrt(1 - tilt * tilt);
    for ([_]u32{ 12, 20, 40, 60, 80, 100, 107 }) |x| {
        const along = @as(f32, @floatFromInt(x)) + 0.5 - 10;
        const thickness = 2 * (0.5 - along * tilt) / lean;
        try testing.expectApproxEqAbs(thickness, drawing.columnCoverage(x), 14.0 / 510.0);
    }
}

test "a trail's joints are round, each record holding the trail's width at each of its points" {
    var paths: Paths = .{};
    paths.trail(&.{ .{ 10, 30 }, .{ 40, 20 }, .{ 70, 30 } }, &.{ 1, 6, 12 }, &.{ .rgb(0xff0000), .rgb(0x00ff00), .rgb(0x0000ff) }, strokeOf(1, white, .mitre, .butt));
    var drawing = try drawn(.{ 80, 48 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expectEqual(2, scene.primitives.len);
    const first = scene.primitives[0].segment;
    const second = scene.primitives[1].segment;
    try testing.expectEqual(zui_draw.End.round_join, first.header.finish);
    try testing.expectEqual(zui_draw.End.round_join, second.header.start);
    try testing.expectEqual([4]f32{ 0, 0.5, 3, 6 }, first.half_widths);
    try testing.expectEqual([4]f32{ 0.5, 3, 6, 0 }, second.half_widths);
    try testing.expectEqual(zui.Color.rgb(0x00ff00), first.to_color);
    try testing.expectEqual(zui.Color.rgb(0x00ff00), second.from_color);
    const near_joint = drawing.target.texel(40, 20);
    try testing.expect(near_joint[1] > 240 and near_joint[0] < 16);
}

test "an extended trail's colors at its points are its own exactly, where a mix in OKLab would stray" {
    const ExtendedUi = zui.Context(.{
        .limits = .{ .max_path_points = 8, .max_paths = 1 },
        .Color = zui.ExtendedColor,
        .extended_color = true,
        .commands = .initOne(.path),
        .features = .{ .trails = true },
    });
    const ExtendedBuilder = zui_draw.SceneBuilder(ExtendedUi.RenderCommand);
    const blue: zui.ExtendedColor = .linear(0, 0, 0.75, 1);
    const dark: zui.ExtendedColor = .linear(0, 0, 0.1, 1);
    try testing.expect(!std.meta.eql(dark.mixOklab(blue, 1), blue));
    try testing.expect(!std.meta.eql(blue.mixOklab(dark, 0), blue));

    const points = [_][2]f32{ .{ 4, 10 }, .{ 20, 10 }, .{ 36, 10 } };
    const colors = [_]zui.ExtendedColor{ blue, dark, blue };
    const paints = [_]zui.PathPaintWith(zui.ExtendedColor){.{ .stroke = .{ .width = 2, .color = .white, .join = .round, .mitre_limit = 4, .cap = .butt, .dashes = .none, .dash_offset = 0, .trail = .colors } }};
    const commands = [_]ExtendedUi.RenderCommand{.{ .bounds = rect(0, 0, 40, 20), .id = 1, .payload = .{ .path = .{
        .origin = .{ 0, 0 },
        .tolerance = 0.25,
        .first_point = 0,
        .point_count = points.len,
        .first_verb = 0,
        .verb_count = 3,
        .first_weight = 0,
        .paint = 0,
    } } }};
    var builder: ExtendedBuilder = try .init(testing.allocator, .{ .primitives = 8, .edges = 8 });
    defer builder.deinit(testing.allocator);
    builder.buildWithPaths(&commands, .{ .points = &points, .verbs = &.{ .move, .line, .line }, .weights = &.{}, .widths = &.{}, .colors = &colors, .paints = &paints }, .{ .now = .zero, .viewport = .{ 40, 20 }, .scale = @splat(1) }, &fonts, .{ .paths = true, .extended_range = true });
    const scene = builder.scene();
    try testing.expectEqual(2, scene.primitives.len);
    try testing.expectEqual(blue, scene.primitives[0].segment.from_color);
    try testing.expectEqual(dark, scene.primitives[0].segment.to_color);
    try testing.expectEqual(dark, scene.primitives[1].segment.from_color);
    try testing.expectEqual(blue, scene.primitives[1].segment.to_color);
}

test "a translucent zig-zag blends once at every joint, and a line crossing itself twice where it crosses" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 5, 30 }, .{ 25, 10 }, .{ 45, 30 }, .{ 65, 10 }, .{ 85, 30 } }, false, strokeOf(4, half_white, .mitre, .butt));
    var gentle = try drawn(.{ 90, 40 }, &paths);
    defer gentle.deinit();
    try testing.expectEqual(128, gentle.brightest());
    try testing.expectEqual(128, gentle.level(25, 11));
    try testing.expectEqual(128, gentle.level(45, 29));

    var crossing: Paths = .{};
    crossing.stroke(&.{ .{ 5, 5 }, .{ 25, 25 }, .{ 25, 5 }, .{ 5, 25 } }, false, strokeOf(4, half_white, .round, .butt));
    var crossed = try drawn(.{ 30, 30 }, &crossing);
    defer crossed.deinit();
    try testing.expectEqual(192, crossed.level(15, 15));
    try testing.expectEqual(128, crossed.level(8, 8));
}

test "a closed stroke joins its last piece to its first, and a lone point under a round cap is a dot" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } }, true, strokeOf(4, white, .mitre, .butt));
    paths.stroke(&.{.{ 50, 20 }}, false, strokeOf(6, white, .round, .round));
    paths.stroke(&.{.{ 50, 40 }}, false, strokeOf(6, white, .round, .butt));
    var drawing = try drawn(.{ 64, 48 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expectEqual(4, kindCount(scene, .segment));
    for (scene.primitives[0..4]) |primitive| {
        try testing.expectEqual(zui_draw.End.mitre_join, primitive.segment.header.start);
        try testing.expectEqual(zui_draw.End.mitre_join, primitive.segment.header.finish);
    }
    try testing.expectEqual(scene.primitives[3].segment.points[2], scene.primitives[0].segment.points[1]);
    try testing.expectEqual(255, drawing.level(8, 8));
    try testing.expectEqual(255, drawing.level(31, 31));
    try testing.expectEqual(1, kindCount(scene, .rectangle));
    try testing.expectEqual([4]f32{ 47, 17, 53, 23 }, scene.primitives[4].rectangle.bounds);
    try testing.expectEqual(255, drawing.level(50, 20));
    try testing.expectEqual(0, drawing.level(50, 40));
}

test "a dash that covers a closed stroke's start joins its last piece to its first there" {
    var paths: Paths = .{};
    var dashed = strokeOf(4, white, .mitre, .butt);
    dashed.dashes = .of(&.{ 6, 4 });
    dashed.dash_offset = 3;
    paths.stroke(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } }, true, dashed);
    var drawing = try drawn(.{ 40, 40 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    const first = scene.primitives[0].segment;
    const last = scene.primitives[scene.primitives.len - 1].segment;
    try testing.expectEqual(zui_draw.End.mitre_join, first.header.start);
    try testing.expectEqual(zui_draw.End.mitre_join, last.header.finish);
    try testing.expectEqualSlices([2]f32, last.points[1..4], first.points[0..3]);
    try testing.expectEqual(255, drawing.level(8, 8));
}

test "a mitre past its limit is a bevel" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 2, 20 }, .{ 40, 20 }, .{ 2, 24 } }, false, strokeOf(2, white, .mitre, .butt));
    var drawing = try drawn(.{ 48, 32 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expectEqual(zui_draw.End.bevel_join, scene.primitives[0].segment.header.finish);
    try testing.expectEqual(zui_draw.End.bevel_join, scene.primitives[1].segment.header.start);
}

test "dashes split the line where they end, each end a cap, and a dash of no length is a dot under a round cap" {
    var paths: Paths = .{};
    var dashed = strokeOf(2, white, .round, .butt);
    dashed.dashes = .of(&.{ 4, 4 });
    paths.stroke(&.{ .{ 2, 10 }, .{ 20, 10 }, .{ 42, 10 } }, false, dashed);
    var dotted = strokeOf(2, white, .round, .round);
    dotted.dashes = .of(&.{ 0, 6 });
    paths.stroke(&.{ .{ 2, 30 }, .{ 32, 30 } }, false, dotted);
    var drawing = try drawn(.{ 48, 40 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expectEqual(6, kindCount(scene, .segment));
    try testing.expectEqual(6, kindCount(scene, .rectangle));
    for ([_]u32{ 3, 11, 13, 19, 20, 27, 35 }) |x| try testing.expectEqual(255, drawing.level(x, 9));
    for ([_]u32{ 7, 23, 31, 39, 41 }) |x| try testing.expectEqual(0, drawing.level(x, 9));
    const split = scene.primitives[2].segment;
    try testing.expectEqual(zui_draw.End.round_join, split.header.finish);
    try testing.expectEqual(zui_draw.End.butt, scene.primitives[3].segment.header.finish);
    for ([_]u32{ 2, 8, 14, 20, 26, 32 }) |x| try testing.expect(drawing.level(x, 30) > 128);
    try testing.expectEqual(0, drawing.level(5, 30));
}

test "a fill is bands 8 device rows tall, its winding filled by its rule" {
    const outer = [_][2]f32{ .{ 4, 4 }, .{ 28, 4 }, .{ 28, 28 }, .{ 4, 28 } };
    const inner = [_][2]f32{ .{ 10, 10 }, .{ 22, 10 }, .{ 22, 22 }, .{ 10, 22 } };
    for ([_]zui.FillRule{ .non_zero, .even_odd }) |rule| {
        var paths: Paths = .{};
        var verbs: [10]zui.PathVerb = .{ .move, .line, .line, .line, .close, .move, .line, .line, .line, .close };
        paths.add(&(outer ++ inner), &verbs, &.{}, .{ .fill = .{ .color = white, .rule = rule } });
        var drawing = try drawn(.{ 32, 32 }, &paths);
        defer drawing.deinit();
        const scene = drawing.builder.scene();
        try testing.expectEqual(4, scene.primitives.len);
        try testing.expectEqual(4, scene.diagnostics.bands);
        try testing.expectEqual([4]f32{ 4, 4, 28, 8 }, scene.primitives[0].fill.bounds);
        try testing.expectEqual([4]f32{ 4, 24, 28, 28 }, scene.primitives[3].fill.bounds);
        try testing.expectEqual(2, scene.primitives[0].fill.edge_count);
        try testing.expectEqual(4, scene.primitives[1].fill.edge_count);
        try testing.expectEqual(@as(u8, if (rule == .non_zero) 255 else 0), drawing.level(15, 15));
        try testing.expectEqual(255, drawing.level(6, 15));
        try testing.expectEqual(255, drawing.level(4, 4));
        try testing.expectEqual(0, drawing.level(3, 15));
        try testing.expectEqual(0, drawing.level(28, 15));
    }
}

test "a fill's edge pixels are covered by their exact area, and a circle's by its own" {
    var paths: Paths = .{};
    paths.fill(&.{ .{ 4.5, 4.5 }, .{ 12.5, 4.5 }, .{ 12.5, 12.5 }, .{ 4.5, 12.5 } }, white, .non_zero);
    const circle = zui.paths.Arc.of(.{ 40, 20 }, .{ 10, 10 }, 0, 2 * std.math.pi);
    var points: [9][2]f32 = undefined;
    var weights: [4]f32 = undefined;
    points[0] = circle.startPoint();
    for (0..4) |index| {
        const conic = circle.conic(@intCast(index));
        points[1 + 2 * index] = conic.control;
        points[2 + 2 * index] = conic.end;
        weights[index] = conic.weight;
    }
    paths.add(&points, &.{ .move, .conic, .conic, .conic, .conic, .close }, &weights, .{ .fill = .{ .color = white, .rule = .non_zero } });
    var drawing = try drawn(.{ 56, 36 }, &paths);
    defer drawing.deinit();
    try testing.expectEqual(64, drawing.level(4, 4));
    try testing.expectEqual(128, drawing.level(4, 8));
    try testing.expectEqual(255, drawing.level(8, 8));
    var area: f32 = 0;
    for (0..36) |y| for (28..54) |x| {
        area += @as(f32, @floatFromInt(drawing.level(@intCast(x), @intCast(y)))) / 255;
    };
    var flattening: zui.paths.Flattening = .init(&points, &.{ .move, .conic, .conic, .conic, .conic, .close }, &weights, .{ .tolerance = 0.25, .pixels_per_unit = 1, .closes_subpaths = true });
    var flattened_area: f32 = 0;
    var previous: [2]f32 = undefined;
    while (flattening.next()) |step| switch (step) {
        .start => |start| previous = start.point,
        .line => |line| {
            flattened_area += (previous[0] * line.point[1] - line.point[0] * previous[1]) * 0.5;
            previous = line.point;
        },
        .end => {},
    };
    try testing.expectApproxEqAbs(@abs(flattened_area), area, 0.25);
    try testing.expectApproxEqRel(std.math.pi * 100, area, 0.02);
}

test "a fill under a transform is cut into bands on the device, and keeps its area" {
    var paths: Paths = .{};
    paths.command(.{ .transform_begin = .{ .rotation = 0.3 } });
    paths.commands[0].bounds = rect(10, 10, 20, 20);
    paths.fill(&.{ .{ 15, 15 }, .{ 25, 15 }, .{ 25, 25 }, .{ 15, 25 } }, white, .non_zero);
    paths.command(.transform_end);
    var drawing = try drawn(.{ 40, 40 }, &paths);
    defer drawing.deinit();
    const scene = drawing.builder.scene();
    try testing.expect(kindCount(scene, .fill) >= 2);
    var area: f32 = 0;
    for (drawing.texels) |texel| area += @as(f32, @floatFromInt(texel[0])) / 255;
    try testing.expectApproxEqAbs(100, area, 0.5);
}

test "a fill's bands are the same when its outline is walked again for each band" {
    var paths: Paths = .{};
    const circle = zui.paths.Arc.of(.{ 20, 18 }, .{ 15, 22 }, 0, 2 * std.math.pi);
    var points: [9][2]f32 = undefined;
    var weights: [4]f32 = undefined;
    points[0] = circle.startPoint();
    for (0..4) |index| {
        const conic = circle.conic(@intCast(index));
        points[1 + 2 * index] = conic.control;
        points[2 + 2 * index] = conic.end;
        weights[index] = conic.weight;
    }
    paths.add(&points, &.{ .move, .conic, .conic, .conic, .conic, .close }, &weights, .{ .fill = .{ .color = white, .rule = .even_odd } });
    paths.command(.{ .transform_begin = .{ .rotation = 0.3 } });
    paths.commands[1].bounds = rect(10, 10, 20, 20);
    paths.fill(&.{ .{ 15, 15 }, .{ 25, 12 }, .{ 27, 25 }, .{ 13, 28 }, .{ 20, 20 } }, half_white, .non_zero);
    paths.command(.transform_end);

    var roomy: Drawing(.sdr) = try .init(.{ 40, 36 }, .{});
    defer roomy.deinit();
    const once = try roomy.draw(&paths, on_device);
    try testing.expect(once.diagnostics.bands >= 8);
    var tight: Drawing(.sdr) = try .init(.{ 40, 36 }, .{ .edges = @intCast(once.edges.len) });
    defer tight.deinit();
    const walked = try tight.draw(&paths, on_device);
    try testing.expectEqual(once.diagnostics.bands, walked.diagnostics.bands);
    try testing.expectEqual(once.diagnostics.needed.get(.edges), walked.diagnostics.needed.get(.edges));
    try testing.expectEqualSlices(zui_draw.FillEdge, once.edges, walked.edges);
    try testing.expectEqual(once.primitives.len, walked.primitives.len);
    for (once.primitives, walked.primitives) |made_once, made_walking| try testing.expectEqual(std.mem.toBytes(made_once), std.mem.toBytes(made_walking));
    try testing.expectEqualSlices([4]u8, roomy.texels, tight.texels);
}

test "a fill's pieces banded once make the bands the outline walked again for each band makes, at any room in the edge table" {
    const points = [_][2]f32{
        .{ 2, -30 }, .{ 10, 8 },  .{ 14, 8 },   .{ 18, 16 }, .{ 20, 13.5 }, .{ 22, 24 },  .{ 26, 24 },   .{ 27, 23.9 },
        .{ 30, 70 }, .{ 33, 31 }, .{ 35, 2.5 }, .{ 36, 32 }, .{ 37, 0 },    .{ 38, 40 },  .{ 38, 7.99 }, .{ 30, 8.01 },
        .{ 28, 4 },  .{ 24, 33 }, .{ 20, 17 },  .{ 15, 30 }, .{ 9, 30 },    .{ 4, 5.25 },
    };
    for ([_]zui.FillRule{ .non_zero, .even_odd }) |rule| {
        var paths: Paths = .{};
        paths.fill(&points, half_white, rule);
        var roomy: Drawing(.sdr) = try .init(.{ 40, 36 }, .{});
        defer roomy.deinit();
        const once = try roomy.draw(&paths, on_device);
        try testing.expect(once.diagnostics.bands >= 4);
        for (once.edges.len..once.edges.len + points.len + 8) |room| {
            var tight: Drawing(.sdr) = try .init(.{ 40, 36 }, .{ .edges = @intCast(room) });
            defer tight.deinit();
            const made = try tight.draw(&paths, on_device);
            try testing.expectEqual(once.diagnostics.bands, made.diagnostics.bands);
            try testing.expectEqual(once.diagnostics.needed.get(.edges), made.diagnostics.needed.get(.edges));
            try testing.expectEqualSlices(zui_draw.FillEdge, once.edges, made.edges);
            try testing.expectEqual(once.primitives.len, made.primitives.len);
            for (once.primitives, made.primitives) |made_roomy, made_tight| try testing.expectEqual(std.mem.toBytes(made_roomy), std.mem.toBytes(made_tight));
            try testing.expectEqualSlices([4]u8, roomy.texels, tight.texels);
        }
    }
}

test "a straight path with a point past reach, or not a number, is walked as the flattening walks it, wherever the point is" {
    var points: [11][2]f32 = undefined;
    for (&points, 0..) |*point, index| point.* = .{ 4 + 5 * @as(f32, @floatFromInt(index)), if (index % 2 == 0) 6 else 20 };
    const verbs = [_]zui.PathVerb{.move} ++ [_]zui.PathVerb{.line} ** (points.len - 1);
    for ([_]f32{ 1e30, std.math.nan(f32), -std.math.inf(f32) }) |stray| for ([_]usize{ 0, 3, 9, 10 }) |strayed| for ([_]bool{ false, true }) |filled| {
        var with_stray = points;
        with_stray[strayed][strayed % 2] = stray;
        const paint: Paint = if (filled) .{ .fill = .{ .color = half_white, .rule = .non_zero } } else .{ .stroke = strokeOf(2, white, .round, .round) };
        var read: Paths = .{};
        read.add(&with_stray, &verbs, &.{}, paint);
        var walked: Paths = .{};
        walked.add(&(with_stray ++ [_][2]f32{.{ -100, -100 }}), &(verbs ++ [_]zui.PathVerb{.move}), &.{}, paint);
        var read_drawing: Drawing(.sdr) = try .init(.{ 64, 32 }, .{});
        defer read_drawing.deinit();
        const made_reading = try read_drawing.draw(&read, on_device);
        var walked_drawing: Drawing(.sdr) = try .init(.{ 64, 32 }, .{});
        defer walked_drawing.deinit();
        const made_walking = try walked_drawing.draw(&walked, on_device);
        try testing.expect(made_reading.primitives.len >= 1);
        try testing.expectEqual(made_walking.diagnostics.segments, made_reading.diagnostics.segments);
        try testing.expectEqualSlices(zui_draw.FillEdge, made_walking.edges, made_reading.edges);
        try testing.expectEqual(made_walking.primitives.len, made_reading.primitives.len);
        for (made_reading.primitives, made_walking.primitives) |a, b| try testing.expectEqual(std.mem.toBytes(a), std.mem.toBytes(b));
    };
}

test "a straight fill read from its points makes the edges and bands the flattening's walk makes" {
    const points = [_][2]f32{ .{ 4, 30 }, .{ 4, 6.5 }, .{ 4, 6.5001 }, .{ 13, 21 }, .{ 22, 3 }, .{ 31, 27 }, .{ 36, 11 }, .{ 36, 30 }, .{ 4, 30.00001 } };
    const lines = [_]zui.PathVerb{.line} ** (points.len - 1);
    for ([_]bool{ false, true }) |closed| for ([_]bool{ false, true }) |transformed| for ([_]zui.FillRule{ .non_zero, .even_odd }) |rule| {
        var read: Paths = .{};
        var walked: Paths = .{};
        const ending: []const zui.PathVerb = if (closed) &.{.close} else &.{};
        for ([_]*Paths{ &read, &walked }, [_]bool{ false, true }) |paths, walks| {
            if (transformed) {
                paths.command(.{ .transform_begin = .{ .rotation = 0.3, .scale = .{ 1.1, 0.9 } } });
                paths.commands[0].bounds = rect(4, 4, 32, 26);
            }
            var verbs: [points.len + 2]zui.PathVerb = undefined;
            verbs[0] = .move;
            @memcpy(verbs[1..points.len], &lines);
            @memcpy(verbs[points.len..][0..ending.len], ending);
            var count = points.len + ending.len;
            const lone: [1][2]f32 = .{.{ -100, -100 }};
            if (walks) {
                verbs[count] = .move;
                count += 1;
            }
            paths.add(if (walks) &(points ++ lone) else &points, verbs[0..count], &.{}, .{ .fill = .{ .color = half_white, .rule = rule } });
            if (transformed) paths.command(.transform_end);
        }
        var read_drawing: Drawing(.sdr) = try .init(.{ 48, 40 }, .{});
        defer read_drawing.deinit();
        const made_reading = try read_drawing.draw(&read, on_device);
        var walked_drawing: Drawing(.sdr) = try .init(.{ 48, 40 }, .{});
        defer walked_drawing.deinit();
        const made_walking = try walked_drawing.draw(&walked, on_device);
        try testing.expect(made_reading.diagnostics.bands >= 4);
        try testing.expectEqual(made_walking.diagnostics.bands, made_reading.diagnostics.bands);
        try testing.expectEqual(made_walking.diagnostics.culled, made_reading.diagnostics.culled);
        try testing.expectEqual(made_walking.diagnostics.needed.get(.edges), made_reading.diagnostics.needed.get(.edges));
        try testing.expectEqualSlices(zui_draw.FillEdge, made_walking.edges, made_reading.edges);
        try testing.expectEqual(made_walking.primitives.len, made_reading.primitives.len);
        for (made_reading.primitives, made_walking.primitives) |a, b| try testing.expectEqual(std.mem.toBytes(a), std.mem.toBytes(b));
        try testing.expectEqualSlices([4]u8, walked_drawing.texels, read_drawing.texels);
    };
}

test "a fill longer than is read at once makes the edges and bands the flattening's walk makes, wherever points are dropped, at any room in the edge table" {
    var random: std.Random.DefaultPrng = .init(18);
    var points: [200][2]f32 = undefined;
    for (&points, 0..) |*point, index| point.* = if (index > 0 and random.random().uintLessThan(u8, 24) == 0)
        .{ points[index - 1][0] + 0.0002, points[index - 1][1] }
    else if (index > 0 and index % 13 == 0)
        .{ 60 * random.random().float(f32), points[index - 1][1] }
    else
        .{ 60 * random.random().float(f32), 90 * random.random().float(f32) - 10 };
    const one_subpath = [_]zui.PathVerb{.move} ++ [_]zui.PathVerb{.line} ** (points.len - 1);
    const four_subpaths = ([_]zui.PathVerb{.move} ++ [_]zui.PathVerb{.line} ** 49) ** 4;
    for ([_][]const zui.PathVerb{ &one_subpath, &four_subpaths }) |verbs| for ([_]f32{ 0.75, 1 }) |scale| for ([_]bool{ false, true }) |transformed| {
        var read: Paths = .{ .scale = scale };
        var walked: Paths = .{ .scale = scale };
        for ([_]*Paths{ &read, &walked }, [_]usize{ 0, 1 }) |paths, lone_moves| {
            if (transformed) {
                paths.command(.{ .transform_begin = .{ .rotation = 0.3, .scale = .{ 1.1, 0.9 } } });
                paths.commands[0].bounds = rect(4, 4, 32, 26);
            }
            const with_lone = points ++ [_][2]f32{.{ -100, -100 }};
            var with_move: [points.len + 1]zui.PathVerb = undefined;
            @memcpy(with_move[0..verbs.len], verbs);
            with_move[verbs.len] = .move;
            paths.add(with_lone[0 .. points.len + lone_moves], with_move[0 .. verbs.len + lone_moves], &.{}, .{ .fill = .{ .color = half_white, .rule = .even_odd } });
            if (transformed) paths.command(.transform_end);
        }
        var roomy_drawing: Drawing(.sdr) = try .init(.{ 56, 60 }, .{});
        defer roomy_drawing.deinit();
        const edge_count = (try roomy_drawing.draw(&walked, on_device)).edges.len;
        try testing.expect(edge_count > 400);
        var walked_drawing: Drawing(.sdr) = try .init(.{ 56, 60 }, .{ .edges = @intCast(edge_count) });
        defer walked_drawing.deinit();
        const made_walking = try walked_drawing.draw(&walked, on_device);
        try made_walking.diagnostics.check();
        for ([_]usize{ 0, 60, 120, 150, 170, 190, 210, 1000 }) |spare| {
            var read_drawing: Drawing(.sdr) = try .init(.{ 56, 60 }, .{ .edges = @intCast(edge_count + spare) });
            defer read_drawing.deinit();
            const made_reading = try read_drawing.draw(&read, on_device);
            try testing.expectEqual(made_walking.diagnostics.bands, made_reading.diagnostics.bands);
            try testing.expectEqual(made_walking.diagnostics.needed, made_reading.diagnostics.needed);
            try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(made_walking.edges), std.mem.sliceAsBytes(made_reading.edges));
            try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(made_walking.primitives), std.mem.sliceAsBytes(made_reading.primitives));
            try testing.expectEqualSlices([4]u8, walked_drawing.texels, read_drawing.texels);
        }
    };
}

test "a path past a capacity is left out whole and counted, and the commands after it still drawn" {
    var paths: Paths = .{};
    var zig_zag: [12][2]f32 = undefined;
    for (&zig_zag, 0..) |*point, index| point.* = .{ 2 + 3 * @as(f32, @floatFromInt(index)), if (index % 2 == 0) 4 else 8 };
    paths.stroke(&zig_zag, false, strokeOf(1, white, .round, .butt));
    paths.fill(&.{ .{ 2, 20 }, .{ 10, 18 }, .{ 18, 20 }, .{ 18, 26 }, .{ 10, 28 }, .{ 2, 26 } }, white, .non_zero);
    paths.stroke(&.{ .{ 2, 34 }, .{ 30, 34 } }, false, strokeOf(2, white, .round, .butt));
    var drawing: Drawing(.sdr) = try .init(.{ 40, 40 }, .{ .primitives = 8, .edges = 6 });
    defer drawing.deinit();
    const scene = try drawing.draw(&paths, on_device);
    const diagnostics = scene.diagnostics;
    try testing.expectEqual(1, diagnostics.left_out.get(.primitives));
    try testing.expectEqual(1, diagnostics.first_left_out_id.get(.primitives));
    try testing.expectEqual(1, diagnostics.left_out.get(.edges));
    try testing.expectEqual(2, diagnostics.first_left_out_id.get(.edges));
    try testing.expectError(error.CapacityExceeded, diagnostics.check());
    try testing.expectEqual(1, scene.primitives.len);
    try testing.expectEqual(0, scene.edges.len);
    try testing.expectEqual(1, diagnostics.segments);
    try testing.expectEqual(255, drawing.level(10, 33));
    try testing.expectEqual(0, drawing.level(10, 6));
    try testing.expect(diagnostics.needed.get(.edges) > 6);

    var fewer: Paths = .{};
    fewer.stroke(&.{ .{ 2, 34 }, .{ 30, 34 } }, false, strokeOf(2, white, .round, .butt));
    const later = try drawing.draw(&fewer, on_device);
    try testing.expectEqual(1, later.diagnostics.needed.get(.primitives));
    try testing.expectEqual(diagnostics.needed.get(.primitives), later.diagnostics.peak_needed.get(.primitives));
    try testing.expectEqual(diagnostics.needed.get(.edges), later.diagnostics.peak_needed.get(.edges));
}

test "a device that draws no paths gets each as rectangles, listed as lowered" {
    var paths: Paths = .{};
    paths.fill(&.{ .{ 4, 4 }, .{ 20, 4 }, .{ 20, 12 }, .{ 4, 12 } }, white, .non_zero);
    paths.stroke(&.{ .{ 4, 20 }, .{ 30, 20 } }, false, strokeOf(2, white, .round, .butt));
    var drawing: Drawing(.sdr) = try .init(.{ 40, 32 }, .{});
    defer drawing.deinit();
    const scene = try drawing.draw(&paths, .{ .materials = false });
    try testing.expectEqual(2, scene.diagnostics.lowered.get(.path));
    try testing.expectEqual(scene.primitives.len, kindCount(scene, .rectangle));
    try testing.expectEqual(0, scene.edges.len);
    try testing.expect(kindCount(scene, .rectangle) >= 8 + 26);
    try testing.expectEqual(255, drawing.level(10, 8));
    try testing.expect(drawing.level(15, 20) > 192);
    try testing.expectEqual(0, drawing.level(15, 15));
}

test "building paths allocates nothing after init" {
    var paths: Paths = .{};
    paths.stroke(&.{ .{ 2, 10 }, .{ 10, 10 }, .{ 10, 2 } }, false, strokeOf(2, white, .bevel, .square));
    paths.fill(&.{ .{ 4, 20 }, .{ 20, 20 }, .{ 12, 30 } }, white, .even_odd);
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var builder: Builder = try .init(failing.allocator(), .{ .primitives = 64, .edges = 64 });
    defer builder.deinit(testing.allocator);
    failing.fail_index = failing.alloc_index;
    const allocations = failing.allocations;
    for (0..3) |_| builder.buildWithPaths(paths.commands[0..paths.command_count], paths.data(), .{ .now = .zero, .viewport = .{ 32, 32 }, .scale = @splat(1) }, &fonts, on_device);
    try testing.expectEqual(allocations, failing.allocations);
    try testing.expect(builder.scene().primitives.len >= 4);
}

/// One of each part of a path: every join and cap, a mitre past its
/// limit, dashes, a trail of widths and colors, translucent strokes over
/// each other, curves, both fill rules and a fill under a transform.
fn everyPart(scale: f32) Paths {
    var paths: Paths = .{ .scale = scale };
    paths.stroke(&.{ .{ 4, 6 }, .{ 20, 6 }, .{ 12, 16 } }, false, strokeOf(3, .rgb(0xff4020), .round, .round));
    paths.stroke(&.{ .{ 24, 6 }, .{ 40, 6 }, .{ 32, 16 } }, false, strokeOf(3, .rgb(0x20ff40), .mitre, .square));
    paths.stroke(&.{ .{ 44, 6 }, .{ 60, 6 }, .{ 52, 16 } }, false, strokeOf(3, .rgb(0x4020ff), .bevel, .butt));
    paths.stroke(&.{ .{ 64, 6 }, .{ 80, 8 }, .{ 64, 10 } }, false, strokeOf(2, .rgb(0xffff40), .mitre, .butt));
    var dashed = strokeOf(1.5, .rgba(0x80c0ffc0), .round, .round);
    dashed.dashes = .of(&.{ 5, 2, 0, 2 });
    dashed.dash_offset = 1.5;
    paths.add(&.{ .{ 4, 24 }, .{ 30, 40 }, .{ 50, 10 }, .{ 76, 24 } }, &.{ .move, .cubic }, &.{}, .{ .stroke = dashed });
    paths.trail(&.{ .{ 4, 50 }, .{ 20, 44 }, .{ 40, 52 }, .{ 76, 46 } }, &.{ 0.5, 3, 6, 1 }, &.{ .rgba(0xff000040), .rgba(0x00ff0080), .rgba(0x0000ffc0), .rgba(0xffffffff) }, strokeOf(1, white, .round, .butt));
    paths.stroke(&.{ .{ 4, 60 }, .{ 40, 56 }, .{ 76, 62 } }, false, strokeOf(4, .rgba(0xffffff60), .round, .butt));
    paths.stroke(&.{ .{ 30, 52 }, .{ 30, 66 } }, false, strokeOf(4, .rgba(0xff00ff60), .round, .butt));
    paths.add(&.{ .{ 6, 70 }, .{ 20, 60 }, .{ 34, 70 }, .{ 20, 80 }, .{ 6, 70 } }, &.{ .move, .quadratic, .quadratic, .close }, &.{}, .{ .fill = .{ .color = .rgba(0x40a0ffc0), .rule = .non_zero } });
    paths.fill(&.{ .{ 40, 66 }, .{ 56, 84 }, .{ 60, 64 }, .{ 40, 80 }, .{ 62, 76 } }, .rgb(0xffa040), .even_odd);
    paths.command(.{ .transform_begin = .{ .rotation = 0.4, .scale = .{ 1.2, 0.8 } } });
    paths.commands[paths.command_count - 1].bounds = rect(62, 64, 16, 16);
    paths.fill(&.{ .{ 64, 66 }, .{ 76, 66 }, .{ 70, 78 } }, .rgb(0x60ff80), .non_zero);
    paths.stroke(&.{ .{ 64, 66 }, .{ 76, 66 }, .{ 70, 78 } }, true, strokeOf(1, .rgb(0x103010), .mitre, .butt));
    paths.command(.transform_end);
    return paths;
}

fn everyPartHash(comptime format: zui.OutputFormat, scale: f32) !u64 {
    const paths = everyPart(scale);
    const size: [2]u32 = .{ @intFromFloat(@round(80 * scale)), @intFromFloat(@round(88 * scale)) };
    var drawing: Drawing(format) = try .init(size, .{});
    defer drawing.deinit();
    const scene = try drawing.draw(&paths, on_device);
    try scene.diagnostics.check();
    return reference.texelHash(drawing.target);
}

test "every part of a path draws the same pixels, bit for bit, in every optimize mode and on every target" {
    const drawn_hashes = [_]u64{
        try everyPartHash(.sdr, 1),
        try everyPartHash(.sdr, 1.5),
        try everyPartHash(.scrgb_fp16, 2),
    };
    const approved = [_]u64{ 2730565071575571217, 12289766001967725951, 7653945212423674981 };
    testing.expectEqualSlices(u64, &approved, &drawn_hashes) catch |err| {
        std.debug.print("the reference drew every part of a path differently: {any}\n", .{drawn_hashes});
        return err;
    };
}

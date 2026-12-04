const std = @import("std");
const zui = @import("../root.zig");

const testing = std.testing;
const paths = zui.paths;

const Collected = struct {
    steps: [2048]paths.FlatStep = undefined,
    count: usize = 0,

    fn of(flattening: *paths.Flattening) Collected {
        var collected: Collected = .{};
        while (flattening.next()) |step| {
            collected.steps[collected.count] = step;
            collected.count += 1;
        }
        return collected;
    }

    fn all(self: *const Collected) []const paths.FlatStep {
        return self.steps[0..self.count];
    }

    /// The points the steps reach, in order, starts included.
    fn points(self: *const Collected, buffer: [][2]f32) [][2]f32 {
        var count: usize = 0;
        for (self.all()) |step| switch (step) {
            .start, .line => |reached| {
                buffer[count] = reached.point;
                count += 1;
            },
            .end => {},
        };
        return buffer[0..count];
    }
};

fn flatten(points: []const [2]f32, verbs: []const zui.PathVerb, weights: []const f32, options: paths.FlatteningOptions) Collected {
    var flattening: paths.Flattening = .init(points, verbs, weights, options);
    return .of(&flattening);
}

fn distanceToPolyline(point: [2]f32, polyline: []const [2]f32) f32 {
    var nearest = std.math.inf(f32);
    for (polyline[0 .. polyline.len - 1], polyline[1..]) |from, to| nearest = @min(nearest, paths.distanceToPieceSquared(point, from, to));
    return @sqrt(nearest);
}

/// Samples the exact curve densely, in f64, and returns how far it strays
/// from the flattened polyline at most.
fn largestStray(controls: []const [2]f32, weights: []const f32, polyline: []const [2]f32) f32 {
    var largest: f32 = 0;
    const samples = 4000;
    for (0..samples + 1) |sample| {
        const t = @as(f64, @floatFromInt(sample)) / samples;
        const s = 1 - t;
        const basis: [4]f64 = if (controls.len == 3) .{ s * s, 2 * s * t, t * t, 0 } else .{ s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t };
        var sum: [3]f64 = @splat(0);
        for (controls, weights, 0..) |control, weight, i| {
            const b = basis[i] * weight;
            sum[0] += b * control[0];
            sum[1] += b * control[1];
            sum[2] += b;
        }
        const exact: [2]f32 = .{ @floatCast(sum[0] / sum[2]), @floatCast(sum[1] / sum[2]) };
        largest = @max(largest, distanceToPolyline(exact, polyline));
    }
    return largest;
}

const Curve = struct { verb: zui.PathVerb, controls: []const [2]f32, weights: []const f32 };

test "every kind of curve stays within its tolerance of its pieces, at every scale and curvature" {
    const curves = [_]Curve{
        .{ .verb = .quadratic, .controls = &.{ .{ 0, 0 }, .{ 50, 120 }, .{ 100, 0 } }, .weights = &.{} },
        .{ .verb = .quadratic, .controls = &.{ .{ 0, 0 }, .{ 2, 3 }, .{ 4, 0 } }, .weights = &.{} },
        .{ .verb = .cubic, .controls = &.{ .{ 0, 0 }, .{ 0, 100 }, .{ 100, -100 }, .{ 100, 0 } }, .weights = &.{} },
        .{ .verb = .cubic, .controls = &.{ .{ 0, 0 }, .{ 300, 40 }, .{ -200, 40 }, .{ 100, 0 } }, .weights = &.{} },
        .{ .verb = .conic, .controls = &.{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } }, .weights = &.{@sqrt(0.5)} },
        .{ .verb = .conic, .controls = &.{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } }, .weights = &.{0.05} },
        .{ .verb = .conic, .controls = &.{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } }, .weights = &.{20} },
        .{ .verb = .rational_cubic, .controls = &.{ .{ 0, 0 }, .{ 30, 80 }, .{ 70, 80 }, .{ 100, 0 } }, .weights = &.{ 3, 0.2 } },
    };
    for ([_]f32{ 1, 2, 3.5 }) |scale| for (curves) |curve| {
        const tolerance = 0.25 / scale;
        const verbs = [_]zui.PathVerb{ .move, curve.verb };
        var all_weights: [4]f32 = @splat(1);
        @memcpy(all_weights[1..][0..curve.weights.len], curve.weights);
        const collected = flatten(curve.controls, &verbs, curve.weights, .{ .tolerance = tolerance, .pixels_per_unit = scale });
        var buffer: [2048][2]f32 = undefined;
        const polyline = collected.points(&buffer);
        const expected_pieces = paths.pieceCount(curve.controls, all_weights[0..curve.controls.len], tolerance);
        try testing.expect(expected_pieces < paths.most_pieces);
        try testing.expectEqual(expected_pieces + 1, polyline.len);
        const stray = largestStray(curve.controls, all_weights[0..curve.controls.len], polyline);
        try testing.expect(stray <= tolerance * 1.001);
        try testing.expectEqual(curve.controls[curve.controls.len - 1], polyline[polyline.len - 1]);
    };
}

test "a quarter of a circle of radius 100 pixels takes 15 pieces at a weight of √½, and 119 at 0.01 or 50" {
    const controls = [_][2]f32{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } };
    try testing.expectEqual(15, paths.pieceCount(&controls, &.{ 1, @sqrt(0.5), 1 }, 0.25));
    try testing.expectEqual(119, paths.pieceCount(&controls, &.{ 1, 0.01, 1 }, 0.25));
    try testing.expectEqual(119, paths.pieceCount(&controls, &.{ 1, 50, 1 }, 0.25));
}

test "curvePoints gives each lane the point curvePoint gives, bit for bit" {
    const Lanes = @Vector(8, f32);
    const cubic = [_][2]f32{ .{ -3.25, 7 }, .{ 130.5, -0.0 }, .{ -90, 41.75 }, .{ 12, 0.125 } };
    const quadratic = [_][2]f32{ .{ 0, -0.0 }, .{ 100.125, 300 }, .{ -7, 1e-3 } };
    const curves = [_]struct { controls: []const [2]f32, weights: []const f32 }{
        .{ .controls = &cubic, .weights = &.{ 1, 1, 1, 1 } },
        .{ .controls = &cubic, .weights = &.{ 1, 0.3, 2.5, 1 } },
        .{ .controls = &quadratic, .weights = &.{ 1, 1, 1 } },
        .{ .controls = &quadratic, .weights = &.{ 1, @sqrt(0.5), 1 } },
    };
    for (curves) |curve| for ([_]u32{ 3, 7, 61, 1024 }) |piece_count| {
        var first: u32 = 0;
        while (first < piece_count) : (first += 8) {
            const pieces = @as(@Vector(8, u32), @splat(first)) + std.simd.iota(u32, 8);
            const amounts = @as(Lanes, @floatFromInt(pieces)) / @as(Lanes, @splat(@floatFromInt(piece_count)));
            const xs: [8]f32, const ys: [8]f32 = paths.curvePoints(Lanes, curve.controls, curve.weights, amounts);
            const each_amount: [8]f32 = amounts;
            for (each_amount, xs, ys) |amount, x, y| {
                const alone = paths.curvePoint(curve.controls, curve.weights, amount);
                try testing.expectEqual(@as(u32, @bitCast(alone[0])), @as(u32, @bitCast(x)));
                try testing.expectEqual(@as(u32, @bitCast(alone[1])), @as(u32, @bitCast(y)));
            }
        }
    };
}

test "pieces grow with the square root of the scale and stop at most_pieces" {
    const controls = [_][2]f32{ .{ 0, 0 }, .{ 50, 100 }, .{ 100, 0 } };
    const at_one = paths.pieceCount(&controls, &.{ 1, 1, 1 }, 0.25);
    const at_four = paths.pieceCount(&controls, &.{ 1, 1, 1 }, 0.25 / 4.0);
    try testing.expect(at_four >= 2 * at_one - 1 and at_four <= 2 * at_one + 1);
    try testing.expectEqual(paths.most_pieces, paths.pieceCount(&controls, &.{ 1, 1, 1 }, 1e-9));
    try testing.expectEqual(1, paths.pieceCount(&.{ .{ 0, 0 }, .{ 0, 0 }, .{ 0, 0 } }, &.{ 1, 1, 1 }, 0));
}

test "an arc's conics stay within the tolerance of its circle" {
    const arc: paths.Arc = .of(.{ 0, 0 }, .{ 40, 40 }, 0.3, 5);
    var points: [16][2]f32 = undefined;
    var verbs: [16]zui.PathVerb = undefined;
    var weights: [8]f32 = undefined;
    points[0] = arc.startPoint();
    verbs[0] = .move;
    for (0..arc.conic_count) |index| {
        const conic = arc.conic(@intCast(index));
        points[1 + 2 * index] = conic.control;
        points[2 + 2 * index] = conic.end;
        verbs[1 + index] = .conic;
        weights[index] = conic.weight;
    }
    const tolerance = 0.125;
    const collected = flatten(points[0 .. 1 + 2 * arc.conic_count], verbs[0 .. 1 + arc.conic_count], weights[0..arc.conic_count], .{ .tolerance = tolerance, .pixels_per_unit = 2 });
    var buffer: [2048][2]f32 = undefined;
    for (collected.points(&buffer)) |point| try testing.expectApproxEqAbs(40, @sqrt(point[0] * point[0] + point[1] * point[1]), 1e-3);
    const polyline = collected.points(&buffer);
    for (0..1000) |sample| {
        const angle = 0.3 + 5 * @as(f32, @floatFromInt(sample)) / 1000;
        try testing.expect(distanceToPolyline(.{ 40 * @cos(angle), 40 * @sin(angle) }, polyline) <= tolerance * 1.01);
    }
}

test "a polyline is its points, each piece a line, from the origin it is given" {
    const collected = flatten(&.{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 5 } }, &.{ .move, .line, .line }, &.{}, .{ .origin = .{ 100, 200 }, .tolerance = 0.25, .pixels_per_unit = 1 });
    try testing.expectEqual(4, collected.count);
    try testing.expectEqual(paths.FlatStep{ .start = .{ .point = .{ 100, 200 }, .from = 0, .to = 0, .amount = 0 } }, collected.steps[0]);
    try testing.expectEqual(paths.FlatStep{ .line = .{ .point = .{ 110, 200 }, .from = 0, .to = 1, .amount = 1 } }, collected.steps[1]);
    try testing.expectEqual(paths.FlatStep{ .line = .{ .point = .{ 110, 205 }, .from = 1, .to = 2, .amount = 1 } }, collected.steps[2]);
    try testing.expectEqual(paths.FlatStep{ .end = .{ .closed = false } }, collected.steps[3]);
}

test "a curve's pieces say how far along it they are, for a trail" {
    const collected = flatten(&.{ .{ 0, 0 }, .{ 50, 50 }, .{ 100, 0 } }, &.{ .move, .quadratic }, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1 });
    const pieces = collected.count - 2;
    for (collected.all()[1 .. collected.count - 1], 1..) |step, index| {
        try testing.expectEqual(0, step.line.from);
        try testing.expectEqual(2, step.line.to);
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(index)) / @as(f32, @floatFromInt(pieces)), step.line.amount, 1e-6);
    }
}

test "a close joins the subpath to its start, and a fill closes every subpath" {
    const points = [_][2]f32{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 20, 20 }, .{ 30, 20 } };
    const verbs = [_]zui.PathVerb{ .move, .line, .line, .close, .move, .line };
    const stroked = flatten(&points, &verbs, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1 });
    try testing.expectEqual(8, stroked.count);
    try testing.expectEqual([2]f32{ 0, 0 }, stroked.steps[3].line.point);
    try testing.expectEqual(2, stroked.steps[3].line.from);
    try testing.expectEqual(0, stroked.steps[3].line.to);
    try testing.expect(stroked.steps[4].end.closed);
    try testing.expect(!stroked.steps[7].end.closed);

    const filled = flatten(&points, &verbs, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1, .closes_subpaths = true });
    try testing.expectEqual(9, filled.count);
    try testing.expectEqual([2]f32{ 20, 20 }, filled.steps[7].line.point);
    try testing.expect(filled.steps[8].end.closed);
}

test "subpathMayClose is false only for a subpath that ends open, read just past its start" {
    const nan = std.math.nan(f32);
    const points = [_][2]f32{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 20, 20 }, .{ 30, 20 }, .{ nan, 0 }, .{ 40, 0 }, .{ 50, 5 }, .{ 60, 0 }, .{ 70, 0 } };
    const verbs = [_]zui.PathVerb{ .move, .line, .line, .close, .move, .line, .line, .line, .close, .line, .close, .move, .line };
    for ([_]bool{ false, true }) |closes_subpaths| {
        var flattening: paths.Flattening = .init(&points, &verbs, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1, .closes_subpaths = closes_subpaths });
        var may_close: bool = undefined;
        var subpaths: usize = 0;
        var surely_open: usize = 0;
        while (flattening.next()) |step| switch (step) {
            .start => {
                may_close = flattening.subpathMayClose();
                subpaths += 1;
                if (!may_close) surely_open += 1;
            },
            .line => {},
            .end => |end| if (end.closed) try testing.expect(may_close),
        };
        try testing.expectEqual(5, subpaths);
        try testing.expectEqual(@as(usize, if (closes_subpaths) 0 else 1), surely_open);
    }
}

test "a verb with no subpath open starts one at the origin" {
    const collected = flatten(&.{.{ 4, 0 }}, &.{.line}, &.{}, .{ .origin = .{ 1, 1 }, .tolerance = 0.25, .pixels_per_unit = 1 });
    try testing.expectEqual(3, collected.count);
    try testing.expectEqual([2]f32{ 1, 1 }, collected.steps[0].start.point);
    try testing.expectEqual([2]f32{ 5, 1 }, collected.steps[1].line.point);
}

test "a piece shorter than 1/1024 of a pixel is dropped, leaving a lone point for a dot" {
    const pixels_per_unit = 2;
    const collected = flatten(
        &.{ .{ 0, 0 }, .{ 1.0 / 4096.0, 0 }, .{ 1.0 / 1024.0, 0 }, .{ 5, 5 }, .{ 5, 5 } },
        &.{ .move, .line, .line, .move, .line },
        &.{},
        .{ .tolerance = 0.125, .pixels_per_unit = pixels_per_unit },
    );
    try testing.expectEqual(5, collected.count);
    try testing.expectEqual([2]f32{ 1.0 / 1024.0, 0 }, collected.steps[1].line.point);
    try testing.expectEqual([2]f32{ 5, 5 }, collected.steps[3].start.point);
    try testing.expect(collected.steps[4] == .end);
}

test "a move alone, and a move then a close, are each a lone point" {
    const collected = flatten(&.{ .{ 1, 1 }, .{ 2, 2 } }, &.{ .move, .move, .close }, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1 });
    try testing.expectEqual(4, collected.count);
    try testing.expectEqual([2]f32{ 1, 1 }, collected.steps[0].start.point);
    try testing.expect(!collected.steps[1].end.closed);
    try testing.expectEqual([2]f32{ 2, 2 }, collected.steps[2].start.point);
    try testing.expect(collected.steps[3].end.closed);
}

test "a point that is not finite, or past 2^24 pixels, ends its subpath, and the next verb starts one at its end" {
    const nan = std.math.nan(f32);
    const collected = flatten(
        &.{ .{ 0, 0 }, .{ 10, 0 }, .{ nan, 5 }, .{ 20, 0 }, .{ 30, 0 }, .{ 0, 1 << 24 }, .{ 40, 0 }, .{ 50, 0 } },
        &.{ .move, .line, .line, .line, .line, .line, .line, .line },
        &.{},
        .{ .tolerance = 0.125, .pixels_per_unit = 2 },
    );
    var buffer: [16][2]f32 = undefined;
    try testing.expectEqualSlices([2]f32, &.{ .{ 0, 0 }, .{ 10, 0 }, .{ 20, 0 }, .{ 30, 0 }, .{ 40, 0 }, .{ 50, 0 } }, collected.points(&buffer));
    try testing.expectEqual(9, collected.count);
    try testing.expect(collected.steps[2] == .end);
    try testing.expect(collected.steps[3] == .start);
    try testing.expect(collected.steps[5] == .end);
    try testing.expect(collected.steps[6] == .start);
}

test "a weight that is not finite and above 0 ends its subpath before the curve" {
    for ([_]f32{ 0, -1, std.math.inf(f32), std.math.nan(f32) }) |weight| {
        const collected = flatten(&.{ .{ 0, 0 }, .{ 10, 0 }, .{ 15, 5 }, .{ 20, 0 }, .{ 30, 0 }, .{ 40, 0 } }, &.{ .move, .line, .conic, .line, .line }, &.{weight}, .{ .tolerance = 0.25, .pixels_per_unit = 1 });
        var buffer: [16][2]f32 = undefined;
        try testing.expectEqualSlices([2]f32, &.{ .{ 0, 0 }, .{ 10, 0 }, .{ 30, 0 }, .{ 40, 0 } }, collected.points(&buffer));
        try testing.expectEqual(6, collected.count);
        try testing.expect(collected.steps[2] == .end);
    }
}

test "a path whose columns end early stops where they do" {
    const collected = flatten(&.{ .{ 0, 0 }, .{ 10, 0 } }, &.{ .move, .line, .cubic }, &.{}, .{ .tolerance = 0.25, .pixels_per_unit = 1 });
    try testing.expectEqual(3, collected.count);
}

test "reaches finds a point within reach of a piece or of a lone point" {
    const points = [_][2]f32{ .{ 0, 0 }, .{ 10, 0 }, .{ 30, 30 } };
    const verbs = [_]zui.PathVerb{ .move, .line, .move };
    const options: paths.FlatteningOptions = .{ .tolerance = 0.25, .pixels_per_unit = 1 };
    var near: paths.Flattening = .init(&points, &verbs, &.{}, options);
    try testing.expect(near.reaches(.{ 5, 2 }, 2));
    var off: paths.Flattening = .init(&points, &verbs, &.{}, options);
    try testing.expect(!off.reaches(.{ 5, 2.5 }, 2));
    var beyond: paths.Flattening = .init(&points, &verbs, &.{}, options);
    try testing.expect(!beyond.reaches(.{ 12.5, 0 }, 2));
    var dot: paths.Flattening = .init(&.{ .{ 30, 30 }, .{ 30, 30 } }, &.{ .move, .line }, &.{}, options);
    try testing.expect(dot.reaches(.{ 31, 31 }, 2));
}

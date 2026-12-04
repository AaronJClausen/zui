const std = @import("std");
const zui = @import("zui");
const zui_curves = @import("zui_curves.zig");

const testing = std.testing;

const Ui = zui.Context(.{
    .limits = .{ .max_elements = 8, .max_path_points = 4096, .max_paths = 4 },
    .commands = .initOne(.path),
});

/// The tolerance a renderer flattens at, a quarter of a pixel at a scale
/// of 1.
const flattening_tolerance = 0.25;

/// How far a converted curve may stray from the exact one: the f32
/// arithmetic of the conversion, far inside the flattening tolerance.
const conversion_tolerance = 0.002;

/// One path declared in a frame of its own, its columns kept until
/// `deinit`.
const DeclaredPath = struct {
    ui: Ui,
    frame: *const Ui.Frame,

    fn declare(gpa: std.mem.Allocator, context: anytype, comptime declarePath: fn (*Ui.PathBuilder, @TypeOf(context)) void) !*DeclaredPath {
        const declared = try gpa.create(DeclaredPath);
        errdefer gpa.destroy(declared);
        declared.ui = try .init(gpa, testing.io);
        declared.ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 400, 400 } } });
        declared.ui.open(.{ .layout = .{ .sizing = .grow_both } });
        var builder = declared.ui.beginPath(.{ .stroke = .{ .color = .black } });
        declarePath(&builder, context);
        builder.end();
        declared.ui.close();
        declared.frame = declared.ui.endFrame();
        return declared;
    }

    fn deinit(declared: *DeclaredPath, gpa: std.mem.Allocator) void {
        declared.ui.release(declared.frame);
        declared.ui.deinit(gpa);
        gpa.destroy(declared);
    }

    fn data(declared: *const DeclaredPath) zui.PathData {
        return declared.frame.paths();
    }
};

/// A span of a declared path: its controls from the point it starts at,
/// and their weights.
const Span = struct {
    verb: zui.PathVerb,
    controls: [4][2]f32,
    weights: [4]f32,
    count: usize,

    fn point(span: Span, t: f32) [2]f32 {
        return switch (span.count) {
            2 => .{ span.controls[0][0] + t * (span.controls[1][0] - span.controls[0][0]), span.controls[0][1] + t * (span.controls[1][1] - span.controls[0][1]) },
            else => zui.paths.curvePoint(span.controls[0..span.count], span.weights[0..span.count], t),
        };
    }
};

fn spansOf(data: zui.PathData, spans: []Span) []Span {
    var count: usize = 0;
    var next_point: usize = 0;
    var next_weight: usize = 0;
    var current: [2]f32 = .{ 0, 0 };
    for (data.verbs) |verb| {
        const point_count: usize = switch (verb) {
            .move, .line => 1,
            .quadratic, .conic => 2,
            .cubic, .rational_cubic => 3,
            .close => 0,
        };
        const weight_count: usize = switch (verb) {
            .conic => 1,
            .rational_cubic => 2,
            else => 0,
        };
        const points = data.points[next_point..][0..point_count];
        const weights = data.weights[next_weight..][0..weight_count];
        next_point += point_count;
        next_weight += weight_count;
        if (verb != .move and verb != .close) {
            var span: Span = .{ .verb = verb, .controls = undefined, .weights = @splat(1), .count = point_count + 1 };
            span.controls[0] = current;
            @memcpy(span.controls[1..][0..point_count], points);
            if (verb == .conic) span.weights[1] = weights[0];
            if (verb == .rational_cubic) @memcpy(span.weights[1..3], weights);
            spans[count] = span;
            count += 1;
        }
        if (point_count != 0) current = points[point_count - 1];
    }
    return spans[0..count];
}

/// The exact point of `curve` at `u`, by de Boor's algorithm in f64.
fn nurbsPoint(comptime degree: usize, curve: zui_curves.Nurbs, u: f64) [2]f64 {
    const knots = curve.knots;
    var span: usize = degree;
    while (span + 1 < curve.points.len and !(u < knots[span + 1])) span += 1;
    var homogeneous: [degree + 1][3]f64 = undefined;
    for (&homogeneous, span - degree..) |*control, index| {
        const weight: f64 = curve.weights[index];
        control.* = .{ weight * curve.points[index][0], weight * curve.points[index][1], weight };
    }
    for (1..degree + 1) |level| {
        var j: usize = degree;
        while (j >= level) : (j -= 1) {
            const low: f64 = knots[j + span - degree];
            const high: f64 = knots[j + 1 + span - level];
            const alpha = (u - low) / (high - low);
            for (0..3) |axis| homogeneous[j][axis] = (1 - alpha) * homogeneous[j - 1][axis] + alpha * homogeneous[j][axis];
        }
    }
    return .{ homogeneous[degree][0] / homogeneous[degree][2], homogeneous[degree][1] / homogeneous[degree][2] };
}

fn distanceToPolyline(point: [2]f32, polyline: []const [2]f32) f32 {
    var nearest = std.math.inf(f32);
    for (polyline[0 .. polyline.len - 1], polyline[1..]) |from, to| nearest = @min(nearest, zui.paths.distanceToPieceSquared(point, from, to));
    return @sqrt(nearest);
}

const sample_count = 8192;

/// Each curve's samples checked against the other's: a sparser set, so
/// the check stays quick against lines that hug their curve.
const checked_every = 8;

/// Each curve within `tolerance` of the other: points sampled on one
/// near the line through the points sampled on the other.
fn expectSameCurve(exact: []const [2]f32, converted: []const [2]f32, tolerance: f32) !void {
    var farthest: f32 = 0;
    var index: usize = 0;
    while (index < exact.len) : (index += checked_every) farthest = @max(farthest, distanceToPolyline(exact[index], converted));
    index = 0;
    while (index < converted.len) : (index += checked_every) farthest = @max(farthest, distanceToPolyline(converted[index], exact));
    if (farthest > tolerance) {
        std.debug.print("the converted curve strays {d} from the exact one, past {d}\n", .{ farthest, tolerance });
        return error.TestUnexpectedResult;
    }
}

fn sampleSpans(spans: []const Span, samples: [][2]f32) [][2]f32 {
    const per_span = samples.len / spans.len;
    var count: usize = 0;
    for (spans) |span| {
        for (0..per_span) |index| {
            samples[count] = span.point(@as(f32, @floatFromInt(index)) / @as(f32, @floatFromInt(per_span - 1)));
            count += 1;
        }
    }
    return samples[0..count];
}

fn sampleNurbs(comptime degree: usize, curve: zui_curves.Nurbs, samples: [][2]f32) void {
    const start: f64 = curve.knots[degree];
    const end: f64 = curve.knots[curve.points.len];
    for (samples, 0..) |*sample, index| {
        const u = start + (end - start) * @as(f64, @floatFromInt(index)) / @as(f64, @floatFromInt(samples.len - 1));
        const exact = nurbsPoint(degree, curve, u);
        sample.* = .{ @floatCast(exact[0]), @floatCast(exact[1]) };
    }
}

/// Every point of `curve` within the flattening tolerance of the path
/// flattened as a renderer flattens it.
fn expectFlattenedWithinTolerance(data: zui.PathData, exact: []const [2]f32) !void {
    var flattened: [4096][2]f32 = undefined;
    var flattened_count: usize = 0;
    var flattening: zui.paths.Flattening = .init(data.points, data.verbs, data.weights, .{ .tolerance = flattening_tolerance, .pixels_per_unit = 1 });
    while (flattening.next()) |step| switch (step) {
        .start, .line => |reached| {
            flattened[flattened_count] = reached.point;
            flattened_count += 1;
        },
        .end => {},
    };
    for (exact) |point| try testing.expect(distanceToPolyline(point, flattened[0..flattened_count]) <= flattening_tolerance * 1.01);
}

fn expectNurbsConverted(comptime degree: u8, curve: zui_curves.Nurbs, expected_spans: usize) !void {
    const declared = try DeclaredPath.declare(testing.allocator, curve, struct {
        fn declare(builder: *Ui.PathBuilder, nurbs: zui_curves.Nurbs) void {
            zui_curves.nurbs(builder, degree, nurbs);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqual(zui.PathVerb.move, data.verbs[0]);
    var span_buffer: [64]Span = undefined;
    const spans = spansOf(data, &span_buffer);
    try testing.expectEqual(expected_spans, spans.len);
    const expected_verb: zui.PathVerb = switch (degree) {
        1 => .line,
        2 => .conic,
        else => .rational_cubic,
    };
    for (spans) |span| try testing.expectEqual(expected_verb, span.verb);

    var exact: [sample_count][2]f32 = undefined;
    sampleNurbs(degree, curve, &exact);
    var converted_buffer: [sample_count][2]f32 = undefined;
    const converted = sampleSpans(spans, &converted_buffer);
    try expectSameCurve(&exact, converted, conversion_tolerance);
    try expectFlattenedWithinTolerance(data, &exact);
}

test "a quarter circle of degree 2 becomes one conic of weight √½" {
    const curve: zui_curves.Nurbs = .{
        .points = &.{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } },
        .weights = &.{ 1, std.math.sqrt1_2, 1 },
        .knots = &.{ 0, 0, 0, 1, 1, 1 },
    };
    const declared = try DeclaredPath.declare(testing.allocator, curve, struct {
        fn declare(builder: *Ui.PathBuilder, nurbs: zui_curves.Nurbs) void {
            zui_curves.nurbs(builder, 2, nurbs);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .conic }, data.verbs);
    try testing.expectEqualSlices([2]f32, &.{ .{ 100, 0 }, .{ 100, 100 }, .{ 0, 100 } }, data.points);
    try testing.expectApproxEqAbs(std.math.sqrt1_2, data.weights[0], 1e-6);
    try expectNurbsConverted(2, curve, 1);
}

test "a whole circle of degree 2 in nine points becomes four conics, each point on its circle" {
    const w = std.math.sqrt1_2;
    try expectNurbsConverted(2, .{
        .points = &.{ .{ 300, 200 }, .{ 300, 300 }, .{ 200, 300 }, .{ 100, 300 }, .{ 100, 200 }, .{ 100, 100 }, .{ 200, 100 }, .{ 300, 100 }, .{ 300, 200 } },
        .weights = &.{ 1, w, 1, w, 1, w, 1, w, 1 },
        .knots = &.{ 0, 0, 0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1, 1, 1 },
    }, 4);
}

test "a uniform cubic B-spline, open at both ends, becomes a span for each knot of its domain" {
    try expectNurbsConverted(3, .{
        .points = &.{ .{ 10, 200 }, .{ 60, 20 }, .{ 120, 380 }, .{ 180, 40 }, .{ 240, 300 }, .{ 300, 60 }, .{ 380, 220 } },
        .weights = &.{ 1, 1, 1, 1, 1, 1, 1 },
        .knots = &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 },
    }, 4);
}

test "a rational cubic with uneven knots, a double knot and a zero-length span keeps every span's shape" {
    try expectNurbsConverted(3, .{
        .points = &.{ .{ 20, 20 }, .{ 80, 300 }, .{ 150, 60 }, .{ 200, 350 }, .{ 260, 120 }, .{ 330, 330 }, .{ 380, 40 }, .{ 300, 10 } },
        .weights = &.{ 1, 2.5, 0.4, 1.5, 0.7, 3, 1, 0.8 },
        .knots = &.{ 0, 0.5, 1, 1, 2.5, 3, 3, 3.25, 4, 5, 6, 7 },
    }, 4);
}

test "a rational quadratic with its domain's ends left open matches de Boor's evaluation" {
    try expectNurbsConverted(2, .{
        .points = &.{ .{ 20, 380 }, .{ 100, 20 }, .{ 200, 380 }, .{ 300, 20 }, .{ 380, 380 } },
        .weights = &.{ 1, 4, 0.5, 2, 1 },
        .knots = &.{ 0, 1, 2, 3.5, 4, 6, 7, 9 },
    }, 3);
}

test "a polyline of degree 1 is a line for each span, a gap where a knot is deeper than the degree joined by a line" {
    const curve: zui_curves.Nurbs = .{
        .points = &.{ .{ 0, 0 }, .{ 50, 0 }, .{ 50, 50 }, .{ 0, 50 } },
        .weights = &.{ 1, 1, 1, 1 },
        .knots = &.{ 0, 0, 1, 1, 2, 2 },
    };
    const declared = try DeclaredPath.declare(testing.allocator, curve, struct {
        fn declare(builder: *Ui.PathBuilder, nurbs: zui_curves.Nurbs) void {
            zui_curves.nurbs(builder, 1, nurbs);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .line, .line }, data.verbs);
    try testing.expectEqualSlices([2]f32, &.{ .{ 0, 0 }, .{ 50, 0 }, .{ 50, 50 }, .{ 0, 50 } }, data.points);
}

test "a curve begun with a subpath open joins it by a line, and one with an empty domain writes nothing" {
    const declared = try DeclaredPath.declare(testing.allocator, {}, struct {
        fn declare(builder: *Ui.PathBuilder, _: void) void {
            builder.moveTo(.{ 0, 0 });
            zui_curves.nurbs(builder, 2, .{
                .points = &.{ .{ 10, 0 }, .{ 20, 10 }, .{ 30, 0 } },
                .weights = &.{ 1, 1, 1 },
                .knots = &.{ 0, 0, 0, 1, 1, 1 },
            });
            zui_curves.nurbs(builder, 2, .{
                .points = &.{ .{ 90, 0 }, .{ 90, 10 }, .{ 90, 20 } },
                .weights = &.{ 1, 1, 1 },
                .knots = &.{ 0, 0, 0, 0, 1, 1 },
            });
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .conic }, data.verbs);
    try testing.expectEqualSlices([2]f32, &.{ .{ 0, 0 }, .{ 10, 0 }, .{ 20, 10 }, .{ 30, 0 } }, data.points);
    try testing.expectEqual(1, data.weights[0]);
}

const catmull_rom_points = [_][2]f32{ .{ 0, 100 }, .{ 40, 20 }, .{ 120, 160 }, .{ 200, 40 }, .{ 280, 200 }, .{ 360, 120 } };

fn catmullRomPoint(points: []const [2]f32, span: usize, t: f32) [2]f32 {
    var result: [2]f32 = undefined;
    for (0..2) |axis| {
        const p0 = points[span][axis];
        const p1 = points[span + 1][axis];
        const p2 = points[span + 2][axis];
        const p3 = points[span + 3][axis];
        result[axis] = 0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t);
    }
    return result;
}

test "a Catmull-Rom spline is a cubic for each span from its second point to its last but one, each the spline's own" {
    const declared = try DeclaredPath.declare(testing.allocator, {}, struct {
        fn declare(builder: *Ui.PathBuilder, _: void) void {
            zui_curves.catmullRom(builder, &catmull_rom_points);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .cubic, .cubic, .cubic }, data.verbs);
    try testing.expectEqual(catmull_rom_points[1], data.points[0]);
    var span_buffer: [8]Span = undefined;
    const spans = spansOf(data, &span_buffer);
    var exact: [sample_count][2]f32 = undefined;
    for (spans, 0..) |span, span_index| {
        try testing.expectEqual(catmull_rom_points[span_index + 2], span.controls[3]);
        for (0..65) |step| {
            const t = @as(f32, @floatFromInt(step)) / 64;
            const expected = catmullRomPoint(&catmull_rom_points, span_index, t);
            const converted = span.point(t);
            try testing.expectApproxEqAbs(expected[0], converted[0], conversion_tolerance);
            try testing.expectApproxEqAbs(expected[1], converted[1], conversion_tolerance);
        }
    }
    const per_span = sample_count / spans.len;
    for (0..spans.len) |span_index| {
        for (0..per_span) |step| exact[span_index * per_span + step] = catmullRomPoint(&catmull_rom_points, span_index, @as(f32, @floatFromInt(step)) / @as(f32, @floatFromInt(per_span - 1)));
    }
    try expectFlattenedWithinTolerance(data, exact[0 .. per_span * spans.len]);
}

test "a Catmull-Rom spline of fewer than four points writes nothing" {
    const declared = try DeclaredPath.declare(testing.allocator, {}, struct {
        fn declare(builder: *Ui.PathBuilder, _: void) void {
            zui_curves.catmullRom(builder, catmull_rom_points[0..3]);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    try testing.expectEqual(0, declared.data().verbs.len);
}

test "a Hermite spline leaves each point along its tangent and arrives along the next's" {
    const points = [_][2]f32{ .{ 20, 200 }, .{ 150, 50 }, .{ 260, 300 }, .{ 380, 100 } };
    const tangents = [_][2]f32{ .{ 300, 0 }, .{ 100, -200 }, .{ 0, 400 }, .{ 200, 200 } };
    const Context = struct { points: []const [2]f32, tangents: []const [2]f32 };
    const declared = try DeclaredPath.declare(testing.allocator, Context{ .points = &points, .tangents = &tangents }, struct {
        fn declare(builder: *Ui.PathBuilder, context: Context) void {
            builder.moveTo(.{ 0, 0 });
            zui_curves.hermite(builder, context.points, context.tangents);
        }
    }.declare);
    defer declared.deinit(testing.allocator);
    const data = declared.data();
    try testing.expectEqualSlices(zui.PathVerb, &.{ .move, .line, .cubic, .cubic, .cubic }, data.verbs);
    var span_buffer: [8]Span = undefined;
    const spans = spansOf(data, &span_buffer)[1..];
    for (spans, 0..) |span, index| {
        for (0..65) |step| {
            const t = @as(f32, @floatFromInt(step)) / 64;
            const t2 = t * t;
            const t3 = t2 * t;
            const from_basis = 2 * t3 - 3 * t2 + 1;
            const leaving_basis = t3 - 2 * t2 + t;
            const to_basis = -2 * t3 + 3 * t2;
            const arriving_basis = t3 - t2;
            const converted = span.point(t);
            for (0..2) |axis| {
                const expected = from_basis * points[index][axis] + leaving_basis * tangents[index][axis] + to_basis * points[index + 1][axis] + arriving_basis * tangents[index + 1][axis];
                try testing.expectApproxEqAbs(expected, converted[axis], conversion_tolerance);
            }
        }
    }
}

//! The curves a path's verbs do not name, each converted exactly, a span
//! at a time, onto a `Ui.PathBuilder`: NURBS of degree 1 to 3, and uniform
//! Catmull-Rom and Hermite splines.
//!
//! ```zig
//! var outline = ui.beginPath(.{ .stroke = .{ .width = 2, .color = ink } });
//! zui_curves.nurbs(&outline, 2, .{
//!     .points = &.{ .{ 0, 40 }, .{ 0, 0 }, .{ 40, 0 } },
//!     .weights = &.{ 1, std.math.sqrt1_2, 1 },
//!     .knots = &.{ 0, 0, 0, 1, 1, 1 },
//! });
//! zui_curves.catmullRom(&outline, &.{ .{ 40, 0 }, .{ 40, 0 }, .{ 80, 20 }, .{ 120, 0 }, .{ 120, 0 } });
//! outline.end();
//! ```

const std = @import("std");

/// A rational B-spline: its control points, a weight for each, and its
/// knots, `points.len + degree + 1` of them, never decreasing. A uniform
/// B-spline has weights of 1 and evenly spaced knots.
pub const Nurbs = struct {
    points: []const [2]f32,
    /// One for each point, above 0.
    weights: []const f32,
    knots: []const f32,
};

/// Writes `curve` onto `builder`, a `*Ui.PathBuilder`, over its domain,
/// `knots[degree]` to `knots[points.len]`: each span of non-zero length a
/// `lineTo` at degree 1, a `conicTo` at 2 and a `rationalCubicTo` at 3,
/// the first beginning with a `moveTo`, or a `lineTo` when a subpath is
/// open. A curve whose weights or knots do not match its points and degree
/// panics naming the counts in safe builds, and is left out otherwise; a
/// weight not above 0 ends the subpath where the scene builder meets it.
pub fn nurbs(builder: anytype, comptime degree: u8, curve: Nurbs) void {
    if (degree < 1 or degree > 3) @compileError(std.fmt.comptimePrint("zui_curves: a NURBS curve's degree is 1, 2 or 3, got {d}", .{degree}));
    if (!countsMatch(degree, curve)) return;
    var spans = Decomposition(degree).init(curve) orelse return;
    var first_span = true;
    while (spans.next()) |span| {
        const start = projected(span.controls[0]);
        if (first_span) {
            startAt(builder, start);
            first_span = false;
        } else if (span.after_gap) builder.lineTo(start);
        writeSpan(builder, degree, span.controls);
    }
}

/// Writes the uniform Catmull-Rom spline through `points[1]` to
/// `points[len - 2]` onto `builder`, a `*Ui.PathBuilder`, a `cubicTo` for
/// each span, the first beginning with a `moveTo`, or a `lineTo` when a
/// subpath is open. Fewer than 4 points make no span, and write nothing.
pub fn catmullRom(builder: anytype, points: []const [2]f32) void {
    if (points.len < 4) return;
    startAt(builder, points[1]);
    for (points[0 .. points.len - 3], points[1 .. points.len - 2], points[2 .. points.len - 1], points[3..]) |before, from, to, after| {
        builder.cubicTo(
            plus(from, scaled(minus(to, before), 1.0 / 6.0)),
            minus(to, scaled(minus(after, from), 1.0 / 6.0)),
            to,
        );
    }
}

/// Writes the Hermite spline through `points`, leaving each along its
/// tangent and arriving at the next along that one's, onto `builder`, a
/// `*Ui.PathBuilder`: a `cubicTo` for each span, the first beginning with
/// a `moveTo`, or a `lineTo` when a subpath is open. Tangents whose count
/// is not the points' panic naming both in safe builds, and are left out
/// otherwise.
pub fn hermite(builder: anytype, points: []const [2]f32, tangents: []const [2]f32) void {
    if (points.len != tangents.len) {
        if (std.debug.runtime_safety) std.debug.panic("zui_curves: a Hermite spline has {d} tangents for {d} points", .{ tangents.len, points.len });
        return;
    }
    if (points.len == 0) return;
    startAt(builder, points[0]);
    for (points[0 .. points.len - 1], tangents[0 .. tangents.len - 1], points[1..], tangents[1..]) |from, leaving, to, arriving| {
        builder.cubicTo(plus(from, scaled(leaving, 1.0 / 3.0)), minus(to, scaled(arriving, 1.0 / 3.0)), to);
    }
}

fn countsMatch(comptime degree: u8, curve: Nurbs) bool {
    const knots_needed = curve.points.len + degree + 1;
    const matches = curve.points.len > degree and curve.weights.len == curve.points.len and curve.knots.len == knots_needed;
    if (!matches) {
        if (std.debug.runtime_safety) std.debug.panic("zui_curves: a NURBS curve of degree {d} has {d} points, {d} weights and {d} knots; it needs more than {d} points, a weight for each and {d} knots", .{
            degree, curve.points.len, curve.weights.len, curve.knots.len, degree, knots_needed,
        });
        return false;
    }
    for (curve.knots[0 .. curve.knots.len - 1], curve.knots[1..], 0..) |knot, next_knot, index| {
        if (next_knot < knot) {
            if (std.debug.runtime_safety) std.debug.panic("zui_curves: a NURBS curve's knots decrease, from {d} at {d} to {d} at {d}", .{ knot, index, next_knot, index + 1 });
            return false;
        }
    }
    return true;
}

/// A point in homogeneous coordinates: (w·x, w·y, w).
const Homogeneous = [3]f32;

fn homogeneous(point: [2]f32, weight: f32) Homogeneous {
    return .{ weight * point[0], weight * point[1], weight };
}

fn projected(point: Homogeneous) [2]f32 {
    return .{ point[0] / point[2], point[1] / point[2] };
}

fn blend(alpha: f32, toward: Homogeneous, from: Homogeneous) Homogeneous {
    var result: Homogeneous = undefined;
    for (&result, toward, from) |*coordinate, a, b| coordinate.* = alpha * a + (1.0 - alpha) * b;
    return result;
}

fn writeSpan(builder: anytype, comptime degree: u8, controls: [degree + 1]Homogeneous) void {
    switch (degree) {
        1 => builder.lineTo(projected(controls[1])),
        2 => builder.conicTo(projected(controls[1]), projected(controls[2]), controls[1][2] / @sqrt(controls[0][2] * controls[2][2])),
        3 => {
            const first_cube_root = std.math.cbrt(controls[0][2]);
            const last_cube_root = std.math.cbrt(controls[3][2]);
            builder.rationalCubicTo(projected(controls[1]), projected(controls[2]), projected(controls[3]), .{
                controls[1][2] / (first_cube_root * first_cube_root * last_cube_root),
                controls[2][2] / (first_cube_root * last_cube_root * last_cube_root),
            });
        },
        else => unreachable,
    }
}

/// A NURBS curve's Bézier spans, one at a time, by Piegl and Tiller's
/// `DecomposeCurve` (The NURBS Book, A5.6) in homogeneous coordinates,
/// keeping only the span being finished and the next.
fn Decomposition(comptime degree: u8) type {
    return struct {
        const Self = @This();
        const Controls = [degree + 1]Homogeneous;

        curve: Nurbs,
        /// The knot index where the span being finished starts.
        span_start: usize,
        /// The knot index the next run of equal knots starts at.
        next_knot: usize,
        current: Controls,
        upcoming: Controls = undefined,
        after_gap: bool = false,
        finished: bool = false,

        const Span = struct { controls: Controls, after_gap: bool };

        /// Null when the domain has no span of non-zero length.
        fn init(curve: Nurbs) ?Self {
            const knots = curve.knots;
            const domain_end = curve.points.len;
            var span_start: usize = degree;
            while (span_start < domain_end and !(knots[span_start] < knots[span_start + 1])) span_start += 1;
            if (span_start == domain_end) return null;
            var decomposition: Self = .{ .curve = curve, .span_start = span_start, .next_knot = span_start + 1, .current = undefined };
            for (&decomposition.current, span_start - degree..) |*control, point_index| {
                control.* = homogeneous(curve.points[point_index], curve.weights[point_index]);
            }
            decomposition.clampStart();
            return decomposition;
        }

        /// Inserts the domain's first knot until it is `degree` deep, as
        /// Boehm's insertion (The NURBS Book, A5.1) does, so the first span's
        /// controls are its Bézier controls.
        fn clampStart(self: *Self) void {
            const knots = self.curve.knots;
            const span = self.span_start;
            const knot = knots[span];
            var multiplicity: usize = 0;
            while (multiplicity <= span and knots[span - multiplicity] == knot) multiplicity += 1;
            if (multiplicity >= degree) return;
            const insertions = degree - multiplicity;
            for (1..insertions + 1) |insertion| {
                const left = span - degree + insertion;
                for (0..insertions - insertion + 1) |i| {
                    const alpha = (knot - knots[left + i]) / (knots[i + span + 1] - knots[left + i]);
                    self.current[i] = blend(alpha, self.current[i + 1], self.current[i]);
                }
            }
        }

        fn next(self: *Self) ?Span {
            if (self.finished) return null;
            const knots = self.curve.knots;
            const domain_end = self.curve.points.len;
            const run_start = self.next_knot;
            var run_end = run_start;
            while (run_end < domain_end and knots[run_end + 1] == knots[run_end]) run_end += 1;
            const at_domain_end = run_end == domain_end;
            const multiplicity = run_end - run_start + 1;
            const span_start = self.span_start;
            if (multiplicity < degree) {
                var alphas: [degree]f32 = undefined;
                const numerator = knots[run_end] - knots[span_start];
                var j: usize = degree;
                while (j > multiplicity) : (j -= 1) alphas[j - multiplicity - 1] = numerator / (knots[span_start + j] - knots[span_start]);
                const insertions = degree - multiplicity;
                for (1..insertions + 1) |insertion| {
                    const saved = insertions - insertion;
                    const lowest = multiplicity + insertion;
                    var k: usize = degree;
                    while (k >= lowest) : (k -= 1) self.current[k] = blend(alphas[k - lowest], self.current[k], self.current[k - 1]);
                    if (!at_domain_end) self.upcoming[saved] = self.current[degree];
                }
            }
            const finished_span: Span = .{ .controls = self.current, .after_gap = self.after_gap };
            if (at_domain_end) {
                self.finished = true;
                return finished_span;
            }
            const points_from = degree - @min(multiplicity, degree);
            for (points_from..degree + 1) |i| {
                const point_index = run_end - degree + i;
                self.upcoming[i] = homogeneous(self.curve.points[point_index], self.curve.weights[point_index]);
            }
            self.after_gap = multiplicity > degree;
            self.current = self.upcoming;
            self.span_start = run_end;
            self.next_knot = run_end + 1;
            return finished_span;
        }
    };
}

/// A `moveTo` to `point`, or a `lineTo` when `builder`'s path has a
/// subpath open, which joins the curve to what came before.
fn startAt(builder: anytype, point: [2]f32) void {
    if (builder.context.open_path.subpath_open) builder.lineTo(point) else builder.moveTo(point);
}

fn plus(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ a[0] + b[0], a[1] + b[1] };
}

fn minus(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ a[0] - b[0], a[1] - b[1] };
}

fn scaled(a: [2]f32, factor: f32) [2]f32 {
    return .{ a[0] * factor, a[1] * factor };
}

test {
    _ = @import("tests.zig");
}

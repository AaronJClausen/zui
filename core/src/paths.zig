const std = @import("std");

/// One step of a path, a byte in the frame's verb column. A `move` takes
/// one point and starts a subpath; a `line` one; a `quadratic` and a
/// `conic` two, the control and the end, and a conic one weight; a
/// `cubic` and a `rational_cubic` three, and a rational cubic two
/// weights, its inner controls'; a `close` none. A verb other than
/// `move` with no subpath open starts one at the origin.
pub const PathVerb = enum(u8) { move, line, quadratic, cubic, conic, rational_cubic, close };

pub const FillRule = enum(u8) { non_zero, even_odd };

pub const Join = enum(u8) { round, mitre, bevel };

pub const Cap = enum(u8) { butt, round, square };

/// A stroke's dash pattern in layout units: on, off, on, …; an odd count
/// is repeated once. A count of 0 draws the line whole.
///
/// ```zig
/// .stroke = .{ .color = grid, .dashes = .of(&.{ 4, 2 }) },
/// ```
pub const Dashes = struct {
    lengths: [max_lengths]f32 = @splat(0),
    count: u8 = 0,

    pub const max_lengths = 8;
    pub const none: Dashes = .{};

    pub fn of(comptime lengths: []const f32) Dashes {
        if (lengths.len > max_lengths) @compileError(std.fmt.comptimePrint("zui: a dash pattern has at most {d} lengths, got {d}", .{ max_lengths, lengths.len }));
        var dashes: Dashes = .{ .count = lengths.len };
        @memcpy(dashes.lengths[0..lengths.len], lengths);
        return dashes;
    }
};

/// How an interactive element with the path is hit: across its box, or
/// within `stroke` layout units of the path's line.
pub const PathHit = union(enum) {
    none,
    stroke: f32,
};

/// `Ui.PathFill`, in the context's colors.
pub fn PathFillWith(comptime Color: type) type {
    return struct {
        color: Color,
        rule: FillRule = .non_zero,
    };
}

/// `Stroke.widths` and `colors` in a context without trails: each holds
/// nothing. A field's coercion can raise no `@compileError`, so the type
/// is named by the message, which Zig's error for any value declared
/// there quotes.
const @"zui: Stroke.widths needs Config.features.trails = true" = enum { off };
const @"zui: Stroke.colors needs Config.features.trails = true" = enum { off };

/// `Ui.Stroke`, in the context's colors. With `trails`, `widths` and
/// `colors` give a width and a color at each point of a path, one for each
/// of its points, in place of `width` and `color` there; its joins are
/// then round whatever `join` says.
///
/// ```zig
/// ui.path(trail_points, .{ .stroke = .{ .color = ink, .widths = &.{ 1, 4, 8, 4, 1 } } });
/// ```
pub fn StrokeWith(comptime Color: type, comptime trails: bool) type {
    return struct {
        /// Layout units, centred on the line.
        width: f32 = 1,
        color: Color,
        join: Join = .round,
        /// The longest mitre, in widths; a longer one is drawn as a bevel.
        mitre_limit: f32 = 4,
        /// At each end of an open subpath, and of each dash.
        cap: Cap = .butt,
        dashes: Dashes = .none,
        /// Layout units into the pattern where each subpath starts.
        dash_offset: f32 = 0,
        widths: if (trails) []const f32 else @"zui: Stroke.widths needs Config.features.trails = true" = if (trails) &.{} else .off,
        colors: if (trails) []const Color else @"zui: Stroke.colors needs Config.features.trails = true" = if (trails) &.{} else .off,
    };
}

/// `Ui.PathStyle`: what a path paints, the fill first, and how it is hit.
pub fn PathStyleWith(comptime Color: type, comptime trails: bool) type {
    return struct {
        fill: ?PathFillWith(Color) = null,
        stroke: ?StrokeWith(Color, trails) = null,
        /// `path` only: a last piece from the last point back to the first.
        closed: bool = false,
        hit: PathHit = .none,
    };
}

/// One paint of a path, in `PathData.paints`: a `path` command with a
/// fill and a stroke is two commands, each naming its own.
pub fn PathPaintWith(comptime Color: type) type {
    return union(enum) {
        fill: Fill,
        stroke: Stroke,

        pub const Fill = struct { color: Color, rule: FillRule };

        pub const Stroke = struct {
            width: f32,
            color: Color,
            join: Join,
            mitre_limit: f32,
            cap: Cap,
            dashes: Dashes,
            dash_offset: f32,
            /// Which of `PathData.widths` and `colors` hold this stroke's
            /// own, from the command's `first_point`.
            trail: Trail,
        };

        pub const Trail = enum(u8) { none, widths, colors, widths_and_colors };
    };
}

/// `Frame.paths()`: the columns every path of the frame shares, which a
/// `path` command indexes.
pub fn PathDataWith(comptime Color: type) type {
    return struct {
        points: []const [2]f32,
        verbs: []const PathVerb,
        weights: []const f32,
        /// Empty without `Config.features.trails`.
        widths: []const f32,
        /// Empty without `Config.features.trails`.
        colors: []const Color,
        paints: []const PathPaintWith(Color),

        pub const empty: @This() = .{ .points = &.{}, .verbs = &.{}, .weights = &.{}, .widths = &.{}, .colors = &.{}, .paints = &.{} };
    };
}

/// How far a linear map stretches any length: its largest singular
/// value, for (x, y) to (a·x + c·y, b·x + d·y).
pub fn stretch(a: f32, b: f32, c: f32, d: f32) f32 {
    const p = a * a + b * b;
    const q = c * c + d * d;
    const r = a * c + b * d;
    return @sqrt((p + q + @sqrt((p - q) * (p - q) + 4 * (r * r))) * 0.5);
}

/// An elliptical arc written as conics, a quarter turn or less each, so an
/// application never writes a weight. Angles are radians clockwise from
/// the positive x axis, y down; `sweep` is clamped to a whole turn.
pub const Arc = struct {
    centre: [2]f32,
    radii: [2]f32,
    start: f32,
    /// Of each conic.
    step: f32,
    conic_count: u32,

    pub const Conic = struct { control: [2]f32, end: [2]f32, weight: f32 };

    pub fn of(centre: [2]f32, radii: [2]f32, start: f32, sweep: f32) Arc {
        const whole_turn = 2 * std.math.pi;
        const clamped = if (std.math.isNan(sweep)) 0 else std.math.clamp(sweep, -whole_turn, whole_turn);
        const conic_count: u32 = @intFromFloat(@max(1, @ceil(@abs(clamped) / (std.math.pi / 2.0))));
        return .{ .centre = centre, .radii = radii, .start = start, .step = clamped / @as(f32, @floatFromInt(conic_count)), .conic_count = conic_count };
    }

    pub fn startPoint(self: Arc) [2]f32 {
        return self.pointAt(self.start, 1);
    }

    pub fn conic(self: Arc, index: u32) Conic {
        const from = self.start + @as(f32, @floatFromInt(index)) * self.step;
        const weight = @cos(self.step / 2);
        return .{
            .control = self.pointAt(from + self.step / 2, weight),
            .end = self.pointAt(from + self.step, 1),
            .weight = weight,
        };
    }

    fn pointAt(self: Arc, angle: f32, divisor: f32) [2]f32 {
        return .{
            self.centre[0] + self.radii[0] * @cos(angle) / divisor,
            self.centre[1] + self.radii[1] * @sin(angle) / divisor,
        };
    }
};

/// The most pieces one curve is cut into, however tight its tolerance.
pub const most_pieces = 1024;

/// How many pieces flatten a curve of 3 or 4 controls within
/// `tolerance`: Wang's formula, with every weight 1 for a polynomial
/// curve, and for a rational one bounded by its lightest weight and how
/// its weights bend. The curve stays within the tolerance of its pieces
/// below `most_pieces`.
pub fn pieceCount(controls: []const [2]f32, weights: []const f32, tolerance: f32) u32 {
    var low = controls[0];
    var high = controls[0];
    for (controls[1..]) |control| {
        low = .{ @min(low[0], control[0]), @min(low[1], control[1]) };
        high = .{ @max(high[0], control[0]), @max(high[1], control[1]) };
    }
    const centre: [2]f32 = .{ (low[0] + high[0]) * 0.5, (low[1] + high[1]) * 0.5 };
    var reach: f32 = 0;
    var lightest = weights[0];
    for (controls, weights) |control, weight| {
        const from_centre: [2]f32 = .{ control[0] - centre[0], control[1] - centre[1] };
        reach = @max(reach, @sqrt(from_centre[0] * from_centre[0] + from_centre[1] * from_centre[1]));
        lightest = @min(lightest, weight);
    }
    var bend: f32 = 0;
    for (0..controls.len - 2) |i| {
        var second: [2]f32 = undefined;
        for (0..2) |axis| second[axis] = (weights[i] * (controls[i][axis] - centre[axis]) -
            2 * (weights[i + 1] * (controls[i + 1][axis] - centre[axis]))) +
            weights[i + 2] * (controls[i + 2][axis] - centre[axis]);
        const weight_second = (weights[i] - 2 * weights[i + 1]) + weights[i + 2];
        bend = @max(bend, @sqrt(second[0] * second[0] + second[1] * second[1]) + reach * @abs(weight_second));
    }
    const degree: f32 = @floatFromInt(controls.len - 1);
    const count = @ceil(@sqrt((degree * (degree - 1)) * bend / ((8 * tolerance) * lightest)));
    // A NaN, from a tolerance of 0 on a straight curve, takes one piece.
    if (!(count >= 1)) return 1;
    return @intFromFloat(@min(count, most_pieces));
}

/// The point at `t` of a rational Bézier curve of 3 or 4 controls.
pub fn curvePoint(controls: []const [2]f32, weights: []const f32, t: f32) [2]f32 {
    return curvePoints(f32, controls, weights, t);
}

/// `curvePoint` at each lane of `t`, `T` being `f32` or a vector of
/// them: every lane's point is the one `curvePoint` gives, bit for bit.
///
/// ```zig
/// const amounts: @Vector(8, f32) = .{ 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8 };
/// const xs, const ys = zui.paths.curvePoints(@Vector(8, f32), &controls, &weights, amounts);
/// ```
pub fn curvePoints(comptime T: type, controls: []const [2]f32, weights: []const f32, t: T) [2]T {
    const s = every(T, 1) - t;
    const basis: [4]T = if (controls.len == 3)
        .{ s * s, every(T, 2) * (s * t), t * t, every(T, 0) }
    else
        .{ (s * s) * s, every(T, 3) * ((s * s) * t), every(T, 3) * (s * (t * t)), (t * t) * t };
    var x = every(T, 0);
    var y = every(T, 0);
    var w = every(T, 0);
    for (controls, weights, 0..) |control, weight, i| {
        const b = basis[i] * every(T, weight);
        x += b * every(T, control[0]);
        y += b * every(T, control[1]);
        w += b;
    }
    return .{ x / w, y / w };
}

fn every(comptime T: type, value: f32) T {
    return if (@typeInfo(T) == .vector) @splat(value) else value;
}

/// How a `Flattening` reads a path, besides its columns.
pub const FlatteningOptions = struct {
    /// Added to every point first, as a `path` command's `origin` is.
    origin: [2]f32 = .{ 0, 0 },
    /// How far a piece may stray from its curve, in the points' units.
    tolerance: f32,
    /// Device pixels per unit of the points: a point within 1/1024 of a
    /// pixel of the one before it is dropped, and a coordinate past ±2²⁴
    /// pixels ends its subpath.
    pixels_per_unit: f32,
    /// Ends every subpath with a piece back to its start, as a fill does.
    closes_subpaths: bool = false,
};

/// A point a `Flattening` reaches, and where a trail's width and color
/// there come from: `amount` of the way from the path's point `from` to
/// its point `to`, each an index into the path's points.
pub const FlatPoint = struct {
    point: [2]f32,
    from: u32,
    to: u32,
    amount: f32,
};

/// One step of a flattened path: a subpath starts at a point, goes on to
/// the next point in a straight piece, or ends.
pub const FlatStep = union(enum) {
    start: FlatPoint,
    line: FlatPoint,
    end: struct { closed: bool },
};

/// A path's verbs cut into straight pieces, one step at a time, with no
/// memory but its own: each curve into `pieceCount` pieces of equal
/// parameter, a piece shorter than 1/1024 of a pixel dropped, and a
/// coordinate or a weight that is not usable ending its subpath before
/// its verb, the next verb that is starting a new subpath at its end
/// point. A subpath left with one point, as a `move` alone, is a
/// `start` and its `end`, which a stroke with round caps draws as a dot.
///
/// ```zig
/// var flattening: zui.paths.Flattening = .init(points, verbs, weights, .{ .tolerance = path.tolerance, .pixels_per_unit = scale, .origin = path.origin });
/// var previous: [2]f32 = undefined;
/// while (flattening.next()) |step| switch (step) {
///     .start => |start| previous = start.point,
///     .line => |line| {
///         drawLine(previous, line.point);
///         previous = line.point;
///     },
///     .end => {},
/// };
/// ```
pub const Flattening = struct {
    points: []const [2]f32,
    verbs: []const PathVerb,
    weights: []const f32,
    options: FlatteningOptions,
    shortest_squared: f32,
    farthest: f32,
    next_verb: u32 = 0,
    next_point: u32 = 0,
    next_weight: u32 = 0,
    subpath: Subpath = .none,
    current: [2]f32 = .{ 0, 0 },
    current_index: u32 = 0,
    subpath_start: [2]f32 = .{ 0, 0 },
    subpath_start_index: u32 = 0,
    last_kept: [2]f32 = .{ 0, 0 },
    curve: Curve = .{},
    queued: [queue_capacity]FlatStep = undefined,
    queued_first: u8 = 0,
    queued_count: u8 = 0,

    /// A closing piece and an end, then a start and its first piece.
    const queue_capacity = 4;

    const Subpath = enum(u8) {
        none,
        /// A point or weight that is not usable ended it: the next verb
        /// starts a new one at its end point rather than drawing to it.
        broken,
        open,
    };

    const Curve = struct {
        controls: [4][2]f32 = undefined,
        weights: [4]f32 = undefined,
        control_count: u8 = 0,
        piece_count: u32 = 0,
        next_piece: u32 = 0,
        from: u32 = 0,
        to: u32 = 0,
    };

    /// `points`, `verbs` and `weights` are one path's, as a `path`
    /// command's ranges of `Frame.paths()` are.
    pub fn init(points: []const [2]f32, verbs: []const PathVerb, weights: []const f32, options: FlatteningOptions) Flattening {
        const shortest = 1.0 / (1024.0 * options.pixels_per_unit);
        return .{
            .points = points,
            .verbs = verbs,
            .weights = weights,
            .options = options,
            .shortest_squared = shortest * shortest,
            .farthest = (1 << 24) / options.pixels_per_unit,
        };
    }

    /// The next step, or null once the path's verbs are spent.
    pub fn next(self: *Flattening) ?FlatStep {
        while (true) {
            if (self.queued_count != 0) {
                const step = self.queued[self.queued_first];
                self.queued_first = (self.queued_first + 1) % queue_capacity;
                self.queued_count -= 1;
                return step;
            }
            if (self.curve.next_piece != 0) {
                if (self.nextCurvePiece()) |reached| return .{ .line = reached };
                continue;
            }
            if (self.subpath == .open) {
                if (self.nextLine()) |reached| return .{ .line = reached };
            }
            if (self.next_verb == self.verbs.len) {
                if (self.subpath != .open) return null;
                self.endSubpath();
                continue;
            }
            self.readVerb();
        }
    }

    /// False when the subpath open now surely ends without closing: it
    /// closes only through a `close` verb before the next `move`, or a
    /// fill's closing of every subpath. True says only that it may.
    pub fn subpathMayClose(self: *const Flattening) bool {
        if (self.options.closes_subpaths) return true;
        for (0..self.queued_count) |offset| switch (self.queued[(self.queued_first + offset) % queue_capacity]) {
            .end => |end| return end.closed,
            .start, .line => {},
        };
        for (self.verbs[self.next_verb..]) |verb| switch (verb) {
            .close => return true,
            .move => return false,
            .line, .quadratic, .conic, .cubic, .rational_cubic => {},
        };
        return false;
    }

    /// Whether `point` lies within `reach` of any piece or lone point.
    pub fn reaches(self: *Flattening, point: [2]f32, reach: f32) bool {
        const reach_squared = reach * reach;
        var previous: [2]f32 = undefined;
        while (self.next()) |step| switch (step) {
            .start => |start| {
                previous = start.point;
                if (distanceSquared(point, previous) <= reach_squared) return true;
            },
            .line => |line| {
                if (distanceToPieceSquared(point, previous, line.point) <= reach_squared) return true;
                previous = line.point;
            },
            .end => {},
        };
        return false;
    }

    fn readVerb(self: *Flattening) void {
        const verb = self.verbs[self.next_verb];
        const point_count: u32 = switch (verb) {
            .move, .line => 1,
            .quadratic, .conic => 2,
            .cubic, .rational_cubic => 3,
            .close => 0,
        };
        const weight_count: u32 = switch (verb) {
            .conic => 1,
            .rational_cubic => 2,
            else => 0,
        };
        if (point_count > self.points.len - self.next_point or weight_count > self.weights.len - self.next_weight) {
            self.next_verb = @intCast(self.verbs.len);
            return;
        }
        const first_point = self.next_point;
        const first_weight = self.next_weight;
        self.next_verb += 1;
        self.next_point += point_count;
        self.next_weight += weight_count;

        if (verb == .close) return self.closeSubpath();
        var controls: [3][2]f32 = undefined;
        for (controls[0..point_count], self.points[first_point..][0..point_count]) |*control, point| control.* = self.placed(point);
        const weights = self.weights[first_weight..][0..weight_count];
        if (!self.usable(controls[0..point_count], weights)) {
            self.endSubpath();
            self.subpath = .broken;
            return;
        }
        const end_index = first_point + point_count - 1;
        const end = controls[point_count - 1];
        if (verb == .move or self.subpath == .broken) {
            self.endSubpath();
            self.openSubpath(end, end_index);
            return;
        }
        if (self.subpath == .none) self.openSubpath(self.options.origin, first_point);
        if (verb == .line) {
            self.addPoint(.{ .point = end, .from = self.current_index, .to = end_index, .amount = 1 });
            self.current = end;
            self.current_index = end_index;
            return;
        }
        const curve = &self.curve;
        curve.control_count = @intCast(point_count + 1);
        curve.controls[0] = self.current;
        @memcpy(curve.controls[1..][0..point_count], controls[0..point_count]);
        curve.weights = @splat(1);
        if (weight_count != 0) @memcpy(curve.weights[1..][0..weight_count], weights);
        curve.piece_count = pieceCount(curve.controls[0..curve.control_count], curve.weights[0..curve.control_count], self.options.tolerance);
        curve.next_piece = 1;
        curve.from = self.current_index;
        curve.to = end_index;
    }

    /// The open subpath's `line` verbs read on to the first point kept,
    /// as `readVerb` reads them; null at any other verb, or at a point
    /// `readVerb` must end the subpath before.
    inline fn nextLine(self: *Flattening) ?FlatPoint {
        while (self.next_verb < self.verbs.len and self.verbs[self.next_verb] == .line and self.next_point < self.points.len) {
            const index = self.next_point;
            const end = self.placed(self.points[index]);
            if (!(@abs(end[0]) <= self.farthest) or !(@abs(end[1]) <= self.farthest)) return null;
            self.next_verb += 1;
            self.next_point += 1;
            const reached: FlatPoint = .{ .point = end, .from = self.current_index, .to = index, .amount = 1 };
            self.current = end;
            self.current_index = index;
            if (self.keeps(end)) return reached;
        }
        return null;
    }

    /// The curve's next point, or null where it is dropped.
    fn nextCurvePiece(self: *Flattening) ?FlatPoint {
        const curve = &self.curve;
        const last = curve.controls[curve.control_count - 1];
        if (curve.next_piece == curve.piece_count) {
            curve.next_piece = 0;
            self.current = last;
            self.current_index = curve.to;
            return if (self.keeps(last)) .{ .point = last, .from = curve.from, .to = curve.to, .amount = 1 } else null;
        }
        const amount = @as(f32, @floatFromInt(curve.next_piece)) / @as(f32, @floatFromInt(curve.piece_count));
        const point = curvePoint(curve.controls[0..curve.control_count], curve.weights[0..curve.control_count], amount);
        curve.next_piece += 1;
        return if (self.keeps(point)) .{ .point = point, .from = curve.from, .to = curve.to, .amount = amount } else null;
    }

    fn placed(self: *const Flattening, point: [2]f32) [2]f32 {
        return .{ self.options.origin[0] + point[0], self.options.origin[1] + point[1] };
    }

    fn usable(self: *const Flattening, points: []const [2]f32, weights: []const f32) bool {
        for (points) |point| for (point) |coordinate| {
            if (!(@abs(coordinate) <= self.farthest)) return false;
        };
        for (weights) |weight| if (!(weight > 0) or !std.math.isFinite(weight)) return false;
        return true;
    }

    fn openSubpath(self: *Flattening, start: [2]f32, start_index: u32) void {
        self.subpath = .open;
        self.last_kept = start;
        self.queue(.{ .start = .{ .point = start, .from = start_index, .to = start_index, .amount = 0 } });
        self.current = start;
        self.current_index = start_index;
        self.subpath_start = start;
        self.subpath_start_index = start_index;
    }

    fn closeSubpath(self: *Flattening) void {
        if (self.subpath == .broken) return;
        if (self.subpath == .none) self.openSubpath(self.options.origin, self.next_point -| 1);
        self.addPoint(.{ .point = self.subpath_start, .from = self.current_index, .to = self.subpath_start_index, .amount = 1 });
        self.queue(.{ .end = .{ .closed = true } });
        self.subpath = .none;
    }

    fn endSubpath(self: *Flattening) void {
        if (self.subpath != .open) {
            self.subpath = .none;
            return;
        }
        if (self.options.closes_subpaths) self.addPoint(.{ .point = self.subpath_start, .from = self.current_index, .to = self.subpath_start_index, .amount = 1 });
        self.queue(.{ .end = .{ .closed = self.options.closes_subpaths } });
        self.subpath = .none;
    }

    fn addPoint(self: *Flattening, reached: FlatPoint) void {
        if (self.keeps(reached.point)) self.queue(.{ .line = reached });
    }

    /// Whether `point` is far enough from the last point kept to be kept
    /// in its place.
    inline fn keeps(self: *Flattening, point: [2]f32) bool {
        if (distanceSquared(point, self.last_kept) < self.shortest_squared) return false;
        self.last_kept = point;
        return true;
    }

    fn queue(self: *Flattening, step: FlatStep) void {
        self.queued[(self.queued_first + self.queued_count) % queue_capacity] = step;
        self.queued_count += 1;
    }
};

fn distanceSquared(a: [2]f32, b: [2]f32) f32 {
    const along: [2]f32 = .{ a[0] - b[0], a[1] - b[1] };
    return along[0] * along[0] + along[1] * along[1];
}

/// From `point` to the nearest point of the piece from `from` to `to`.
pub fn distanceToPieceSquared(point: [2]f32, from: [2]f32, to: [2]f32) f32 {
    const piece: [2]f32 = .{ to[0] - from[0], to[1] - from[1] };
    const length_squared = piece[0] * piece[0] + piece[1] * piece[1];
    if (length_squared == 0) return distanceSquared(point, from);
    const along = std.math.clamp(((point[0] - from[0]) * piece[0] + (point[1] - from[1]) * piece[1]) / length_squared, 0, 1);
    return distanceSquared(point, .{ from[0] + piece[0] * along, from[1] + piece[1] * along });
}

test "an arc is a conic for each quarter turn or less of its sweep" {
    try std.testing.expectEqual(1, Arc.of(.{ 0, 0 }, .{ 1, 1 }, 0, 0).conic_count);
    try std.testing.expectEqual(1, Arc.of(.{ 0, 0 }, .{ 1, 1 }, 0, std.math.pi / 2.0).conic_count);
    try std.testing.expectEqual(2, Arc.of(.{ 0, 0 }, .{ 1, 1 }, 0, -std.math.pi / 2.0 - 0.01).conic_count);
    try std.testing.expectEqual(4, Arc.of(.{ 0, 0 }, .{ 1, 1 }, 0, 100).conic_count);
    try std.testing.expectEqual(1, Arc.of(.{ 0, 0 }, .{ 1, 1 }, 0, std.math.nan(f32)).conic_count);
}

test "a quarter of a circle is one conic of weight cos(π/4), its control at the corner" {
    const quarter = Arc.of(.{ 10, 20 }, .{ 5, 5 }, 0, std.math.pi / 2.0);
    const tolerance = 1e-5;
    try std.testing.expectApproxEqAbs(15, quarter.startPoint()[0], tolerance);
    try std.testing.expectApproxEqAbs(20, quarter.startPoint()[1], tolerance);
    const conic = quarter.conic(0);
    try std.testing.expectApproxEqAbs(@sqrt(0.5), conic.weight, tolerance);
    try std.testing.expectApproxEqAbs(15, conic.control[0], tolerance);
    try std.testing.expectApproxEqAbs(25, conic.control[1], tolerance);
    try std.testing.expectApproxEqAbs(10, conic.end[0], tolerance);
    try std.testing.expectApproxEqAbs(25, conic.end[1], tolerance);
}

test "an ellipse's half turn ends where the next conic starts" {
    const half = Arc.of(.{ 0, 0 }, .{ 4, 2 }, std.math.pi, -std.math.pi);
    try std.testing.expectEqual(2, half.conic_count);
    const tolerance = 1e-5;
    const first = half.conic(0);
    try std.testing.expectApproxEqAbs(0, first.end[0], tolerance);
    try std.testing.expectApproxEqAbs(2, first.end[1], tolerance);
    try std.testing.expectApproxEqAbs(-4, first.control[0], tolerance);
    try std.testing.expectApproxEqAbs(2, first.control[1], tolerance);
    const second = half.conic(1);
    try std.testing.expectApproxEqAbs(4, second.end[0], tolerance);
    try std.testing.expectApproxEqAbs(0, second.end[1], tolerance);
}

test "Dashes.of keeps its lengths and their count" {
    const dashes: Dashes = .of(&.{ 4, 2, 1 });
    try std.testing.expectEqual(3, dashes.count);
    try std.testing.expectEqualSlices(f32, &.{ 4, 2, 1, 0, 0, 0, 0, 0 }, &dashes.lengths);
    try std.testing.expectEqual(0, Dashes.none.count);
}

test "stretch is the largest singular value of a linear map" {
    try std.testing.expectApproxEqAbs(1, stretch(1, 0, 0, 1), 1e-6);
    try std.testing.expectApproxEqAbs(3, stretch(3, 0, 0, 2), 1e-6);
    const turn = std.math.pi / 6.0;
    try std.testing.expectApproxEqAbs(2, stretch(2 * @cos(turn), 2 * @sin(turn), -2 * @sin(turn), 2 * @cos(turn)), 1e-5);
}

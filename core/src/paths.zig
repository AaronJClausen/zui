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

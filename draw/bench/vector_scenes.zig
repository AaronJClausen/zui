const std = @import("std");
const zui = @import("zui");

/// A point in layout units, x to the right and y down.
pub const Point = [2]f32;

/// A line through `count` points of the scene's `points` from `first`.
pub const Polyline = struct { first: u32, count: u32, width: f32, color: zui.Color };

/// A closed polygon through `count` points of the scene's `points`, filled
/// by the non-zero rule.
pub const Polygon = struct { first: u32, count: u32, color: zui.Color };

/// A cubic Bézier from its first control point to its last.
pub const Cubic = struct { controls: [4]Point, width: f32, color: zui.Color };

/// An outline of the scene's `icon_outlines`, filled in a square of
/// `size` units from `origin`.
pub const Icon = struct { origin: Point, size: f32, outline: u8, color: zui.Color };

/// A quadratic piece of an icon's outline in the unit square: from, control
/// and to. A straight piece has its control at its middle.
pub const Quadratic = [3]Point;

/// The pieces of one icon's closed contours, filled by the non-zero rule.
pub const Outline = []const Quadratic;

/// A line whose width and alpha change at every point, newest last.
pub const Trail = struct { first: u32, count: u32, color: zui.Color };

/// An element a shape between elements is anchored to: left, top, right,
/// bottom.
pub const Element = [4]f32;

/// The six scenes of lines, curves, shapes and trails that the drawing
/// stage's vector benchmark builds.
pub const Kind = enum {
    chart,
    sparklines,
    node_graph,
    icons,
    trail,
    connectors,

    /// The name the benchmark prints.
    pub fn title(kind: Kind) []const u8 {
        return switch (kind) {
            .chart => "chart, 16 x 2000 points",
            .sparklines => "200 sparklines",
            .node_graph => "500 node-graph edges",
            .icons => "300 icons",
            .trail => "trail of 1000 points",
            .connectors => "100 shapes between elements",
        };
    }
};

/// The scenes' viewport, in layout units.
pub const viewport: [2]f32 = .{ 1440, 900 };

const chart_series = 16;
const chart_points = 2000;
const chart_plot: [4]f32 = .{ 100, 100, 1340, 800 };
const sparkline_count = 200;
const sparkline_points = 100;
const sparkline_size: [2]f32 = .{ 128, 32 };
const edge_count = 500;
const icon_count = 300;
const icon_size = 24;
const trail_points = 1000;
const trail_widest = 12;
const connector_count = 100;
const element_count = 200;

/// One scene's geometry in layout units, made once at `init` and the same
/// on every run.
pub const Scene = struct {
    kind: Kind,
    points: std.ArrayList(Point) = .empty,
    /// A trail's width at each of its points; empty in every other scene.
    widths: std.ArrayList(f32) = .empty,
    /// A trail's alpha at each of its points, from 0 to 1.
    alphas: std.ArrayList(f32) = .empty,
    /// A trail's color at each of its points, its alpha among them.
    trail_colors: std.ArrayList(zui.Color) = .empty,
    polylines: std.ArrayList(Polyline) = .empty,
    polygons: std.ArrayList(Polygon) = .empty,
    cubics: std.ArrayList(Cubic) = .empty,
    icons: std.ArrayList(Icon) = .empty,
    trails: std.ArrayList(Trail) = .empty,
    elements: std.ArrayList(Element) = .empty,

    /// The scene of `kind`, its geometry allocated from `gpa`.
    pub fn init(gpa: std.mem.Allocator, kind: Kind) !Scene {
        var scene: Scene = .{ .kind = kind };
        errdefer scene.deinit(gpa);
        var random: Random = .{};
        switch (kind) {
            .chart => try scene.makeChart(gpa),
            .sparklines => try scene.makeSparklines(gpa, &random),
            .node_graph => try scene.makeNodeGraph(gpa, &random),
            .icons => try scene.makeIcons(gpa),
            .trail => try scene.makeTrail(gpa),
            .connectors => try scene.makeConnectors(gpa, &random),
        }
        return scene;
    }

    pub fn deinit(scene: *Scene, gpa: std.mem.Allocator) void {
        scene.points.deinit(gpa);
        scene.widths.deinit(gpa);
        scene.alphas.deinit(gpa);
        scene.trail_colors.deinit(gpa);
        scene.polylines.deinit(gpa);
        scene.polygons.deinit(gpa);
        scene.cubics.deinit(gpa);
        scene.icons.deinit(gpa);
        scene.trails.deinit(gpa);
        scene.elements.deinit(gpa);
    }

    /// The points `line` goes through.
    pub fn polylinePoints(scene: *const Scene, line: Polyline) []const Point {
        return scene.points.items[line.first..][0..line.count];
    }

    /// The points around `area`.
    pub fn polygonPoints(scene: *const Scene, area: Polygon) []const Point {
        return scene.points.items[area.first..][0..area.count];
    }

    /// The points a path of this scene would carry: every polyline's,
    /// polygon's and trail's, four for each cubic, and each icon's
    /// outline's three a piece.
    pub fn pointCount(scene: *const Scene) usize {
        var count = scene.points.items.len + scene.cubics.items.len * 4;
        for (scene.icons.items) |icon| count += icon_outlines[icon.outline].len * 3;
        return count;
    }

    fn makeChart(scene: *Scene, gpa: std.mem.Allocator) !void {
        const left, const top, const right, const bottom = chart_plot;
        for (0..chart_series) |series| {
            const first: u32 = @intCast(scene.points.items.len);
            const phase: f32 = @floatFromInt(series);
            for (0..chart_points) |index| {
                const t = @as(f32, @floatFromInt(index)) / (chart_points - 1);
                const wave = @sin(t * 19 + phase) * 0.25 + @sin(t * 97 + phase * 3) * 0.08 + @sin(t * 413 + phase * 7) * 0.03;
                const level = (phase + 0.5) / chart_series + wave * 0.3;
                try scene.points.append(gpa, .{ left + t * (right - left), bottom - std.math.clamp(level, 0, 1) * (bottom - top) });
            }
            try scene.polylines.append(gpa, .{ .first = first, .count = chart_points, .width = 1.5, .color = palette[series % palette.len] });
        }
    }

    fn makeSparklines(scene: *Scene, gpa: std.mem.Allocator, random: *Random) !void {
        const grid_columns = 10;
        const pitch: [2]f32 = .{ viewport[0] / grid_columns, viewport[1] / (sparkline_count / grid_columns) };
        for (0..sparkline_count) |index| {
            const origin: Point = .{ @as(f32, @floatFromInt(index % grid_columns)) * pitch[0] + 8, @as(f32, @floatFromInt(index / grid_columns)) * pitch[1] + 6 };
            const width, const height = sparkline_size;
            const line_first: u32 = @intCast(scene.points.items.len);
            var level: f32 = 0.5;
            for (0..sparkline_points) |point| {
                level = std.math.clamp(level + (random.float() - 0.5) * 0.2, 0, 1);
                const x = origin[0] + width * @as(f32, @floatFromInt(point)) / (sparkline_points - 1);
                try scene.points.append(gpa, .{ x, origin[1] + height * (1 - level) });
            }
            const area_first: u32 = @intCast(scene.points.items.len);
            try scene.points.ensureUnusedCapacity(gpa, sparkline_points + 2);
            scene.points.appendSliceAssumeCapacity(scene.points.items[line_first..][0..sparkline_points]);
            try scene.points.append(gpa, .{ origin[0] + width, origin[1] + height });
            try scene.points.append(gpa, .{ origin[0], origin[1] + height });
            const color = palette[index % palette.len];
            try scene.polygons.append(gpa, .{ .first = area_first, .count = sparkline_points + 2, .color = .{ .r = color.r, .g = color.g, .b = color.b, .a = 64 } });
            try scene.polylines.append(gpa, .{ .first = line_first, .count = sparkline_points, .width = 1.5, .color = color });
        }
    }

    fn makeNodeGraph(scene: *Scene, gpa: std.mem.Allocator, random: *Random) !void {
        for (0..edge_count) |index| {
            const start: Point = .{ 40 + random.float() * 600, 20 + random.float() * 860 };
            const end: Point = .{ 760 + random.float() * 640, 20 + random.float() * 860 };
            const reach = @max(@abs(end[0] - start[0]) / 2, 40);
            try scene.cubics.append(gpa, .{
                .controls = .{ start, .{ start[0] + reach, start[1] }, .{ end[0] - reach, end[1] }, end },
                .width = 2,
                .color = palette[index % palette.len],
            });
        }
    }

    fn makeIcons(scene: *Scene, gpa: std.mem.Allocator) !void {
        const grid_columns = 20;
        const pitch: [2]f32 = .{ viewport[0] / grid_columns, viewport[1] / (icon_count / grid_columns) };
        for (0..icon_count) |index| {
            try scene.icons.append(gpa, .{
                .origin = .{ @as(f32, @floatFromInt(index % grid_columns)) * pitch[0] + 20, @as(f32, @floatFromInt(index / grid_columns)) * pitch[1] + 16 },
                .size = icon_size,
                .outline = @intCast(index % icon_outlines.len),
                .color = palette[index % palette.len],
            });
        }
    }

    fn makeTrail(scene: *Scene, gpa: std.mem.Allocator) !void {
        for (0..trail_points) |index| {
            const t = @as(f32, @floatFromInt(index)) / (trail_points - 1);
            const angle = t * 6 * std.math.pi;
            const radius = 80 + 320 * t;
            try scene.points.append(gpa, .{ viewport[0] / 2 + @cos(angle) * radius * 1.4, viewport[1] / 2 + @sin(angle * 1.5) * radius });
            try scene.widths.append(gpa, 1 + (trail_widest - 1) * t);
            try scene.alphas.append(gpa, t);
        }
        const trail: Trail = .{ .first = 0, .count = trail_points, .color = .rgb(0x40a0ff) };
        for (scene.alphas.items) |alpha| {
            var color = trail.color;
            color.a = @intFromFloat(@round(alpha * 255));
            try scene.trail_colors.append(gpa, color);
        }
        try scene.trails.append(gpa, trail);
    }

    /// Elements in a grid, and between pairs of them a route from the
    /// middle of one's right side to the middle of the other's left side:
    /// every other one orthogonal, the rest a curve, each ending in an
    /// arrowhead.
    fn makeConnectors(scene: *Scene, gpa: std.mem.Allocator, random: *Random) !void {
        const grid_columns = 20;
        const pitch: [2]f32 = .{ viewport[0] / grid_columns, viewport[1] / (element_count / grid_columns) };
        for (0..element_count) |index| {
            const left = @as(f32, @floatFromInt(index % grid_columns)) * pitch[0] + 8;
            const top = @as(f32, @floatFromInt(index / grid_columns)) * pitch[1] + 24;
            try scene.elements.append(gpa, .{ left, top, left + 48, top + 36 });
        }
        for (0..connector_count) |index| {
            const rows = element_count / grid_columns;
            const from = scene.elements.items[random.below(rows) * grid_columns + random.below(grid_columns / 2)];
            const to = scene.elements.items[random.below(rows) * grid_columns + grid_columns / 2 + random.below(grid_columns / 2)];
            const start: Point = .{ from[2], (from[1] + from[3]) / 2 };
            const end: Point = .{ to[0] - 6, (to[1] + to[3]) / 2 };
            const color = palette[index % palette.len];
            if (index % 2 == 0) {
                const middle = (start[0] + end[0]) / 2;
                const first: u32 = @intCast(scene.points.items.len);
                try scene.points.appendSlice(gpa, &.{ start, .{ middle, start[1] }, .{ middle, end[1] }, end });
                try scene.polylines.append(gpa, .{ .first = first, .count = 4, .width = 1.5, .color = color });
            } else {
                const reach = @max(@abs(end[0] - start[0]) / 2, 40);
                try scene.cubics.append(gpa, .{ .controls = .{ start, .{ start[0] + reach, start[1] }, .{ end[0] - reach, end[1] }, end }, .width = 1.5, .color = color });
            }
            const head: u32 = @intCast(scene.points.items.len);
            try scene.points.appendSlice(gpa, &.{ .{ end[0] - 1, end[1] - 5 }, .{ end[0] + 6, end[1] }, .{ end[0] - 1, end[1] + 5 } });
            try scene.polygons.append(gpa, .{ .first = head, .count = 3, .color = color });
        }
    }
};

const palette = [_]zui.Color{ .rgb(0x4e79a7), .rgb(0xf28e2b), .rgb(0xe15759), .rgb(0x76b7b2), .rgb(0x59a14f), .rgb(0xedc948), .rgb(0xb07aa1), .rgb(0xff9da7) };

/// A xorshift generator, so every run makes the same scene.
const Random = struct {
    state: u32 = 0x9e3779b9,

    fn next(random: *Random) u32 {
        random.state ^= random.state << 13;
        random.state ^= random.state >> 17;
        random.state ^= random.state << 5;
        return random.state;
    }

    fn float(random: *Random) f32 {
        return @as(f32, @floatFromInt(random.next() >> 8)) / (1 << 24);
    }

    fn below(random: *Random, bound: usize) usize {
        return random.next() % bound;
    }
};

/// The icons' outlines: a ring, a five-pointed star, a rounded square with
/// a square hole, and a drop, each in the unit square.
pub const icon_outlines = [_]Outline{ &ring, &star, &framed_square, &drop };

const ring = circle(.{ 0.5, 0.5 }, 0.45, false) ++ circle(.{ 0.5, 0.5 }, 0.28, true);
const star = polygon(&starPoints());
const framed_square = roundedSquare(0.08, 0.92, 0.2) ++ polygon(&.{ .{ 0.32, 0.32 }, .{ 0.32, 0.68 }, .{ 0.68, 0.68 }, .{ 0.68, 0.32 } });
const drop = [_]Quadratic{
    .{ .{ 0.5, 0.05 }, .{ 0.62, 0.3 }, .{ 0.82, 0.55 } },
    .{ .{ 0.82, 0.55 }, .{ 0.95, 0.95 }, .{ 0.5, 0.95 } },
    .{ .{ 0.5, 0.95 }, .{ 0.05, 0.95 }, .{ 0.18, 0.55 } },
    .{ .{ 0.18, 0.55 }, .{ 0.38, 0.3 }, .{ 0.5, 0.05 } },
};

/// A circle in eight quadratic pieces, clockwise on the screen, or
/// counter-clockwise for a hole.
fn circle(centre: Point, radius: f32, hole: bool) [8]Quadratic {
    var pieces: [8]Quadratic = undefined;
    const step = std.math.pi / 4.0;
    const control_radius = radius / @cos(step / 2.0);
    for (&pieces, 0..) |*piece, index| {
        const at: f32 = @floatFromInt(index);
        const sign: f32 = if (hole) -1 else 1;
        const from = at * step * sign;
        const to = (at + 1) * step * sign;
        const middle = (from + to) / 2;
        piece.* = .{
            .{ centre[0] + radius * @cos(from), centre[1] + radius * @sin(from) },
            .{ centre[0] + control_radius * @cos(middle), centre[1] + control_radius * @sin(middle) },
            .{ centre[0] + radius * @cos(to), centre[1] + radius * @sin(to) },
        };
    }
    return pieces;
}

fn starPoints() [10]Point {
    var points: [10]Point = undefined;
    for (&points, 0..) |*point, index| {
        const angle = -std.math.pi / 2.0 + @as(f32, @floatFromInt(index)) * std.math.pi / 5.0;
        const radius: f32 = if (index % 2 == 0) 0.48 else 0.2;
        point.* = .{ 0.5 + radius * @cos(angle), 0.52 + radius * @sin(angle) };
    }
    return points;
}

fn polygon(comptime points: []const Point) [points.len]Quadratic {
    var pieces: [points.len]Quadratic = undefined;
    for (&pieces, 0..) |*piece, index| {
        const from = points[index];
        const to = points[(index + 1) % points.len];
        piece.* = .{ from, .{ (from[0] + to[0]) / 2, (from[1] + to[1]) / 2 }, to };
    }
    return pieces;
}

fn roundedSquare(low: f32, high: f32, radius: f32) [8]Quadratic {
    const a = low + radius;
    const b = high - radius;
    return .{
        .{ .{ a, low }, .{ (a + b) / 2, low }, .{ b, low } },
        .{ .{ b, low }, .{ high, low }, .{ high, a } },
        .{ .{ high, a }, .{ high, (a + b) / 2 }, .{ high, b } },
        .{ .{ high, b }, .{ high, high }, .{ b, high } },
        .{ .{ b, high }, .{ (a + b) / 2, high }, .{ a, high } },
        .{ .{ a, high }, .{ low, high }, .{ low, b } },
        .{ .{ low, b }, .{ low, (a + b) / 2 }, .{ low, a } },
        .{ .{ low, a }, .{ low, low }, .{ a, low } },
    };
}

/// Declares `scene` as the views draw lines and curves today: a line that
/// is a function of x as a column of boxes every 2 units, at most 240 to a
/// line, any other line and every curve as a box over each short piece of
/// it, at most 64 to a curve, an icon as a glyph, and an element as a
/// rounded, bordered box.
pub fn declareInBoxes(scene: *const Scene, ui: anytype) void {
    ui.open(.{ .layout = .{ .sizing = .grow_both } });
    defer ui.close();
    for (scene.elements.items) |element| {
        box(ui, .{ element[0], element[1] }, .{ element[2] - element[0], element[3] - element[1] }, .{
            .background = .rgb(0x30303c),
            .border = .{ .color = .rgb(0x50505c), .widths = .all(1) },
            .corner_radius = .all(6),
        });
    }
    for (scene.polygons.items) |area| {
        const points = scene.polygonPoints(area);
        if (scene.kind == .sparklines) {
            columnsOf(ui, points[0 .. points.len - 2], 0, points[points.len - 1][1], area.color);
        } else {
            const bounds = boundsOf(points);
            box(ui, .{ bounds[0], bounds[1] }, .{ bounds[2] - bounds[0], bounds[3] - bounds[1] }, .{ .background = area.color });
        }
    }
    for (scene.polylines.items) |line| {
        const points = scene.polylinePoints(line);
        if (scene.kind == .connectors) {
            for (points[0 .. points.len - 1], points[1..]) |from, to| pieceBox(ui, from, to, line.width, line.color);
        } else {
            columnsOf(ui, points, line.width, null, line.color);
        }
    }
    for (scene.cubics.items) |curve| {
        const rough_length = distance(curve.controls[0], curve.controls[1]) + distance(curve.controls[1], curve.controls[2]) + distance(curve.controls[2], curve.controls[3]);
        const pieces: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(rough_length / 4))), 2, 64);
        var previous = curve.controls[0];
        for (1..pieces + 1) |piece| {
            const next = cubicAt(curve.controls, @as(f32, @floatFromInt(piece)) / @as(f32, @floatFromInt(pieces)));
            pieceBox(ui, previous, next, curve.width, curve.color);
            previous = next;
        }
    }
    for (scene.trails.items) |trail| {
        const points = scene.points.items[trail.first..][0..trail.count];
        for (1..points.len) |index| {
            var color = trail.color;
            color.a = @intFromFloat(@round(scene.alphas.items[trail.first + index] * 255));
            pieceBox(ui, points[index - 1], points[index], scene.widths.items[trail.first + index], color);
        }
    }
    for (scene.icons.items) |icon| {
        ui.open(.{ .floating = .{ .offset = icon.origin, .capture = false }, .layout = .{ .sizing = .{ .width = .fixed(icon.size), .height = .fixed(icon.size) } } });
        ui.text("A", .{ .size = icon.size, .color = icon.color });
        ui.close();
    }
}

/// Declares `scene` as paths in a context whose `Config.limits` hold its
/// points and paths and whose features include trails: a line as a
/// stroke, an area or an arrowhead as a fill by the non-zero rule, a curve
/// as a cubic, an icon as a fill of its outline's contours, a trail with a
/// width and a color at each point, and an element as a rounded, bordered
/// box, as in boxes.
pub fn declareAsPaths(scene: *const Scene, ui: anytype) void {
    ui.open(.{ .layout = .{ .sizing = .grow_both } });
    defer ui.close();
    for (scene.elements.items) |element| {
        box(ui, .{ element[0], element[1] }, .{ element[2] - element[0], element[3] - element[1] }, .{
            .background = .rgb(0x30303c),
            .border = .{ .color = .rgb(0x50505c), .widths = .all(1) },
            .corner_radius = .all(6),
        });
    }
    for (scene.polygons.items) |area| {
        ui.path(scene.polygonPoints(area), .{ .fill = .{ .color = area.color }, .closed = true });
    }
    for (scene.polylines.items) |line| {
        ui.path(scene.polylinePoints(line), .{ .stroke = .{ .width = line.width, .color = line.color } });
    }
    for (scene.cubics.items) |curve| {
        var path = ui.beginPath(.{ .stroke = .{ .width = curve.width, .color = curve.color, .cap = .round } });
        path.moveTo(curve.controls[0]);
        path.cubicTo(curve.controls[1], curve.controls[2], curve.controls[3]);
        path.end();
    }
    for (scene.trails.items) |trail| {
        ui.path(scene.points.items[trail.first..][0..trail.count], .{ .stroke = .{
            .color = trail.color,
            .widths = scene.widths.items[trail.first..][0..trail.count],
            .colors = scene.trail_colors.items[trail.first..][0..trail.count],
        } });
    }
    for (scene.icons.items) |icon| {
        var path = ui.beginPath(.{ .fill = .{ .color = icon.color } });
        var contour_end: ?Point = null;
        for (icon_outlines[icon.outline]) |piece| {
            const from, const control, const to = piece;
            if (contour_end == null or !std.meta.eql(contour_end.?, from)) {
                if (contour_end != null) path.close();
                path.moveTo(placed(icon, from));
            }
            path.quadraticTo(placed(icon, control), placed(icon, to));
            contour_end = to;
        }
        path.close();
        path.end();
    }
}

fn placed(icon: Icon, unit_point: Point) Point {
    return .{ icon.origin[0] + unit_point[0] * icon.size, icon.origin[1] + unit_point[1] * icon.size };
}

/// A line that is a function of x, or the area beneath it down to `floor`,
/// as one box per column of at least 2 units, at most 240.
fn columnsOf(ui: anytype, points: []const Point, width: f32, floor: ?f32, color: zui.Color) void {
    const start = points[0][0];
    const span = points[points.len - 1][0] - start;
    const count: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(span / 2))), 1, 240);
    const column_width = span / @as(f32, @floatFromInt(count));
    var point: usize = 0;
    for (0..count) |column| {
        const left = start + @as(f32, @floatFromInt(column)) * column_width;
        const right = left + column_width;
        var top = yAt(points, left);
        var bottom = top;
        const at_right = yAt(points, right);
        top = @min(top, at_right);
        bottom = @max(bottom, at_right);
        while (point < points.len and points[point][0] < left) point += 1;
        var inside = point;
        while (inside < points.len and points[inside][0] < right) : (inside += 1) {
            top = @min(top, points[inside][1]);
            bottom = @max(bottom, points[inside][1]);
        }
        if (floor) |down_to| {
            box(ui, .{ left, top }, .{ column_width, down_to - top }, .{ .background = color });
        } else {
            box(ui, .{ left, top - width / 2 }, .{ column_width, bottom - top + width }, .{ .background = color });
        }
    }
}

fn yAt(points: []const Point, x: f32) f32 {
    var index: usize = 1;
    while (index < points.len - 1 and points[index][0] < x) index += 1;
    const from = points[index - 1];
    const to = points[index];
    const share = if (to[0] == from[0]) 0 else std.math.clamp((x - from[0]) / (to[0] - from[0]), 0, 1);
    return from[1] + (to[1] - from[1]) * share;
}

fn pieceBox(ui: anytype, from: Point, to: Point, width: f32, color: zui.Color) void {
    box(ui, .{ @min(from[0], to[0]) - width / 2, @min(from[1], to[1]) - width / 2 }, .{ @abs(to[0] - from[0]) + width, @abs(to[1] - from[1]) + width }, .{ .background = color });
}

fn box(ui: anytype, offset: Point, size: [2]f32, decoration: @TypeOf(ui.*).Decoration) void {
    ui.box(.{
        .floating = .{ .offset = offset, .capture = false },
        .decoration = decoration,
        .layout = .{ .sizing = .{ .width = .fixed(@max(size[0], 0)), .height = .fixed(@max(size[1], 0)) } },
    });
}

fn boundsOf(points: []const Point) [4]f32 {
    var bounds: [4]f32 = .{ std.math.floatMax(f32), std.math.floatMax(f32), -std.math.floatMax(f32), -std.math.floatMax(f32) };
    for (points) |point| {
        bounds[0] = @min(bounds[0], point[0]);
        bounds[1] = @min(bounds[1], point[1]);
        bounds[2] = @max(bounds[2], point[0]);
        bounds[3] = @max(bounds[3], point[1]);
    }
    return bounds;
}

fn cubicAt(controls: [4]Point, t: f32) Point {
    const u = 1 - t;
    const weights = [4]f32{ u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t };
    var point: Point = .{ 0, 0 };
    for (controls, weights) |control, weight| {
        point[0] += control[0] * weight;
        point[1] += control[1] * weight;
    }
    return point;
}

fn distance(a: Point, b: Point) f32 {
    return @sqrt((b[0] - a[0]) * (b[0] - a[0]) + (b[1] - a[1]) * (b[1] - a[1]));
}

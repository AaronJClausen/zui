const std = @import("std");
const Outline = @import("outline.zig").Outline;

/// How far, in pixels, a curve's straight pieces may stray from it.
pub const flatness = 0.35;
const max_subdivisions = 10;

/// From font units, y up, to the pixels of a box, y down, whose top-left
/// corner is `origin` pixels from the pen.
pub const Placement = struct {
    scale: f32,
    origin: [2]f32,

    fn apply(self: Placement, point: [2]f32) [2]f32 {
        return .{ point[0] * self.scale - self.origin[0], -point[1] * self.scale - self.origin[1] };
    }
};

/// The cells one row of a box `width` pixels wide accumulates into.
pub fn cellsPerRow(width: u32) usize {
    return @as(usize, width) + 2;
}

/// Writes the coverage of `outline` filled by the non-zero rule, one byte
/// per pixel, `stride` bytes per row, for every pixel of the `width` by
/// `height` box. `cells` holds at least one row's `cellsPerRow`; a box
/// taller than the rows it holds is filled a band of rows at a time.
pub fn fill(outline: Outline, placement: Placement, width: u32, height: u32, coverage: []u8, stride: usize, cells: []f32) void {
    const band_rows: u32 = @intCast(@min(height, cells.len / cellsPerRow(width)));
    std.debug.assert(band_rows > 0);
    var band_top: u32 = 0;
    while (band_top < height) : (band_top += band_rows) {
        const rows = @min(band_rows, height - band_top);
        var band: Band = .{ .cells = cells[0 .. rows * cellsPerRow(width)], .width = width, .top = band_top, .rows = rows, .placement = placement };
        @memset(band.cells, 0);
        outline.walk(&band);
        band.writeCoverage(coverage[band_top * stride ..], stride);
    }
}

/// Rows of signed area, accumulated per pixel from each line of the
/// outline as it crosses them, which summed along a row give the winding
/// at each pixel.
const Band = struct {
    cells: []f32,
    width: u32,
    top: u32,
    rows: u32,
    placement: Placement,

    pub fn line(self: *Band, from: [2]f32, to: [2]f32) void {
        self.addLine(self.placement.apply(from), self.placement.apply(to));
    }

    pub fn quadratic(self: *Band, from: [2]f32, control: [2]f32, to: [2]f32) void {
        const tolerance = flatness / self.placement.scale;
        self.flatten(from, control, to, tolerance * tolerance, 0);
    }

    /// Halves the curve until each half's middle lies within the tolerance
    /// of its chord, in font units, so a curve is cut the same at any
    /// placement.
    fn flatten(self: *Band, from: [2]f32, control: [2]f32, to: [2]f32, tolerance_squared: f32, depth: u32) void {
        const middle: [2]f32 = .{ (from[0] + 2 * control[0] + to[0]) / 4, (from[1] + 2 * control[1] + to[1]) / 4 };
        const bend: [2]f32 = .{ (from[0] + to[0]) / 2 - middle[0], (from[1] + to[1]) / 2 - middle[1] };
        if (depth < max_subdivisions and bend[0] * bend[0] + bend[1] * bend[1] > tolerance_squared) {
            self.flatten(from, .{ (from[0] + control[0]) / 2, (from[1] + control[1]) / 2 }, middle, tolerance_squared, depth + 1);
            self.flatten(middle, .{ (control[0] + to[0]) / 2, (control[1] + to[1]) / 2 }, to, tolerance_squared, depth + 1);
        } else {
            self.line(from, to);
        }
    }

    fn addLine(self: *Band, from: [2]f32, to: [2]f32) void {
        for (from ++ to) |coordinate| if (!std.math.isFinite(coordinate)) return;
        if (from[1] == to[1]) return;
        const direction: f32 = if (from[1] < to[1]) 1 else -1;
        const upper, const lower = if (from[1] < to[1]) .{ from, to } else .{ to, from };
        const x_per_y = (lower[0] - upper[0]) / (lower[1] - upper[1]);
        const band_top: f32 = @floatFromInt(self.top);
        const band_bottom: f32 = @floatFromInt(self.top + self.rows);
        const y_start = @max(upper[1], band_top);
        const y_end = @min(lower[1], band_bottom);
        if (!(y_start < y_end)) return;
        var row: u32 = @intFromFloat(@floor(y_start));
        while (@as(f32, @floatFromInt(row)) < y_end) : (row += 1) {
            const row_top = @max(@as(f32, @floatFromInt(row)), y_start);
            const row_bottom = @min(@as(f32, @floatFromInt(row + 1)), y_end);
            const x_top = upper[0] + x_per_y * (row_top - upper[1]);
            const x_bottom = upper[0] + x_per_y * (row_bottom - upper[1]);
            const cells = self.cells[(row - self.top) * cellsPerRow(self.width) ..][0..cellsPerRow(self.width)];
            addClipped(cells, @floatFromInt(self.width), x_top, x_bottom, (row_bottom - row_top) * direction);
        }
    }

    fn writeCoverage(self: *const Band, coverage: []u8, stride: usize) void {
        for (0..self.rows) |row| {
            const cells = self.cells[row * cellsPerRow(self.width) ..][0..self.width];
            var winding: f32 = 0;
            for (cells, coverage[row * stride ..][0..self.width]) |cell, *pixel| {
                winding += cell;
                pixel.* = @intFromFloat(@min(@abs(winding) * 255 + 0.5, 255));
            }
        }
    }
};

/// Adds a line's piece within one row, from `x_top` to `x_bottom`, its
/// height `height` signed by its direction: what lies left of the box
/// covers its first pixel and every one after it, and what lies right of
/// it covers none.
fn addClipped(cells: []f32, width: f32, x_top: f32, x_bottom: f32, height: f32) void {
    if (x_top == x_bottom) return addSpan(cells, @min(x_top, width), @min(x_bottom, width), height, x_top < 0);
    var breaks: [4]f32 = .{ 0, 1, 1, 1 };
    var break_count: usize = 1;
    for ([_]f32{ 0, width }) |edge| {
        const t = (edge - x_top) / (x_bottom - x_top);
        if (t > 0 and t < 1) {
            breaks[break_count] = t;
            break_count += 1;
        }
    }
    breaks[break_count] = 1;
    std.mem.sort(f32, breaks[1..break_count], {}, std.sort.asc(f32));
    for (breaks[0..break_count], breaks[1 .. break_count + 1]) |t_start, t_end| {
        const x_start = x_top + (x_bottom - x_top) * t_start;
        const x_end = x_top + (x_bottom - x_top) * t_end;
        const middle = (x_start + x_end) / 2;
        if (middle > width) continue;
        addSpan(cells, std.math.clamp(x_start, 0, width), std.math.clamp(x_end, 0, width), height * (t_end - t_start), middle < 0);
    }
}

fn addSpan(cells: []f32, x_start: f32, x_end: f32, height: f32, left_of_box: bool) void {
    if (left_of_box or (x_start <= 0 and x_end <= 0)) {
        cells[0] += height;
        return;
    }
    if (x_start >= @as(f32, @floatFromInt(cells.len - 2)) and x_end >= @as(f32, @floatFromInt(cells.len - 2))) return;
    const x0 = @min(x_start, x_end);
    const x1 = @max(x_start, x_end);
    const x0_floor = @floor(x0);
    const x0_cell: usize = @intFromFloat(x0_floor);
    const x1_ceil = @ceil(x1);
    const x1_cell: usize = @intFromFloat(x1_ceil);
    if (x1_cell <= x0_cell + 1) {
        const middle_in_cell = (x_start + x_end) / 2 - x0_floor;
        cells[x0_cell] += height * (1 - middle_in_cell);
        cells[x0_cell + 1] += height * middle_in_cell;
        return;
    }
    const per_pixel = 1 / (x1 - x0);
    const x0_fraction = x0 - x0_floor;
    const first_area = 0.5 * per_pixel * (1 - x0_fraction) * (1 - x0_fraction);
    const x1_fraction = x1 - x1_ceil + 1;
    const last_area = 0.5 * per_pixel * x1_fraction * x1_fraction;
    cells[x0_cell] += height * first_area;
    if (x1_cell == x0_cell + 2) {
        cells[x0_cell + 1] += height * (1 - first_area - last_area);
    } else {
        const second_area = per_pixel * (1.5 - x0_fraction);
        cells[x0_cell + 1] += height * (second_area - first_area);
        for (cells[x0_cell + 2 .. x1_cell - 1]) |*cell| cell.* += height * per_pixel;
        const before_last = second_area + @as(f32, @floatFromInt(x1_cell - x0_cell - 3)) * per_pixel;
        cells[x1_cell - 1] += height * (1 - before_last - last_area);
    }
    cells[x1_cell] += height * last_area;
}

const testing = std.testing;
const Point = @import("outline.zig").Point;

fn square(points: *[4]Point, left: f32, top: f32, right: f32, bottom: f32) Outline {
    points.* = .{
        .{ .x = left, .y = top, .flags = 1 },
        .{ .x = right, .y = top, .flags = 1 },
        .{ .x = right, .y = bottom, .flags = 1 },
        .{ .x = left, .y = bottom, .flags = 1 },
    };
    return .{ .points = points, .contour_ends = &.{4} };
}

test "a square on the pixel grid covers its pixels whole and nothing else" {
    var points: [4]Point = undefined;
    const outline = square(&points, 1, -1, 3, -4);
    var coverage = [_]u8{0xaa} ** (5 * 5);
    var cells: [cellsPerRow(5) * 5]f32 = undefined;
    fill(outline, .{ .scale = 1, .origin = .{ 0, 0 } }, 5, 5, &coverage, 5, &cells);
    for (0..5) |row| for (0..5) |column| {
        const inside = column >= 1 and column < 3 and row >= 1 and row < 4;
        try testing.expectEqual(@as(u8, if (inside) 255 else 0), coverage[row * 5 + column]);
    };
}

test "a square half a pixel off the grid covers its edge pixels by half" {
    var points: [4]Point = undefined;
    const outline = square(&points, 0.5, -0.5, 2.5, -2.5);
    var coverage: [3 * 3]u8 = undefined;
    var cells: [cellsPerRow(3)]f32 = undefined;
    fill(outline, .{ .scale = 1, .origin = .{ 0, 0 } }, 3, 3, &coverage, 3, &cells);
    try testing.expectEqualSlices(u8, &.{ 64, 128, 64, 128, 255, 128, 64, 128, 64 }, &coverage);
}

test "an outline reaching past the box is clipped to it" {
    var points: [4]Point = undefined;
    const outline = square(&points, -10, 10, 1.5, -10);
    var coverage: [2 * 2]u8 = undefined;
    var cells: [cellsPerRow(2) * 2]f32 = undefined;
    fill(outline, .{ .scale = 1, .origin = .{ 0, 0 } }, 2, 2, &coverage, 2, &cells);
    try testing.expectEqualSlices(u8, &.{ 255, 128, 255, 128 }, &coverage);
}

test "contours wound alike fill once, and one wound against them cuts a hole" {
    var outer: [4]Point = undefined;
    var hole: [4]Point = undefined;
    _ = square(&outer, 0, 0, 4, -4);
    _ = square(&hole, 1, -1, 3, -3);
    var coverage: [4 * 4]u8 = undefined;
    var cells: [cellsPerRow(4) * 4]f32 = undefined;
    const twice = outer ++ outer;
    fill(.{ .points = &twice, .contour_ends = &.{ 4, 8 } }, .{ .scale = 1, .origin = .{ 0, 0 } }, 4, 4, &coverage, 4, &cells);
    try testing.expectEqualSlices(u8, &([_]u8{255} ** 16), &coverage);
    std.mem.reverse(Point, &hole);
    const holed = outer ++ hole;
    fill(.{ .points = &holed, .contour_ends = &.{ 4, 8 } }, .{ .scale = 1, .origin = .{ 0, 0 } }, 4, 4, &coverage, 4, &cells);
    try testing.expectEqual(255, coverage[0]);
    try testing.expectEqual(0, coverage[1 * 4 + 1]);
    try testing.expectEqual(0, coverage[2 * 4 + 2]);
    try testing.expectEqual(255, coverage[3 * 4 + 3]);
}

/// The area of the convex `polygon` inside the pixel whose top-left corner
/// is at `left`, `top`, by clipping it to each of the pixel's sides.
fn areaInPixel(polygon: []const [2]f64, left: f64, top: f64) f64 {
    var buffer_a: [32][2]f64 = undefined;
    var buffer_b: [32][2]f64 = undefined;
    var current: [][2]f64 = buffer_a[0..polygon.len];
    @memcpy(current, polygon);
    const edges = [_]struct { axis: usize, value: f64, keep_greater: bool }{
        .{ .axis = 0, .value = left, .keep_greater = true },
        .{ .axis = 0, .value = left + 1, .keep_greater = false },
        .{ .axis = 1, .value = top, .keep_greater = true },
        .{ .axis = 1, .value = top + 1, .keep_greater = false },
    };
    var use_b = true;
    for (edges) |edge| {
        const out: [][2]f64 = if (use_b) &buffer_b else &buffer_a;
        var count: usize = 0;
        for (current, 0..) |point, index| {
            const next = current[(index + 1) % current.len];
            const inside_point = if (edge.keep_greater) point[edge.axis] >= edge.value else point[edge.axis] <= edge.value;
            const inside_next = if (edge.keep_greater) next[edge.axis] >= edge.value else next[edge.axis] <= edge.value;
            if (inside_point) {
                out[count] = point;
                count += 1;
            }
            if (inside_point != inside_next) {
                const t = (edge.value - point[edge.axis]) / (next[edge.axis] - point[edge.axis]);
                out[count] = .{ point[0] + (next[0] - point[0]) * t, point[1] + (next[1] - point[1]) * t };
                count += 1;
            }
        }
        current = out[0..count];
        use_b = !use_b;
        if (count == 0) return 0;
    }
    var area: f64 = 0;
    for (current, 0..) |point, index| {
        const next = current[(index + 1) % current.len];
        area += point[0] * next[1] - next[0] * point[1];
    }
    return @abs(area) / 2;
}

test "coverage is each pixel's share of a polygon, to within rounding" {
    var prng: std.Random.DefaultPrng = .init(0x5eed);
    const random = prng.random();
    const side = 12;
    var coverage: [side * side]u8 = undefined;
    var cells: [cellsPerRow(side) * side]f32 = undefined;
    for (0..500) |_| {
        var triangle: [3][2]f64 = undefined;
        for (&triangle) |*corner| corner.* = .{ 1 + random.float(f64) * 10, 1 + random.float(f64) * 10 };
        if (random.boolean()) triangle[1][1] = triangle[0][1] + (random.float(f64) - 0.5) * 0.2;
        var points: [3]Point = undefined;
        for (&points, triangle) |*point, corner| point.* = .{ .x = @floatCast(corner[0]), .y = @floatCast(-corner[1]), .flags = 1 };
        fill(.{ .points = &points, .contour_ends = &.{3} }, .{ .scale = 1, .origin = .{ 0, 0 } }, side, side, &coverage, side, &cells);
        for (0..side) |row| for (0..side) |column| {
            const exact = areaInPixel(&triangle, @floatFromInt(column), @floatFromInt(row)) * 255;
            try testing.expectApproxEqAbs(exact, @as(f64, @floatFromInt(coverage[row * side + column])), 0.5 + 1e-3);
        };
    }
}

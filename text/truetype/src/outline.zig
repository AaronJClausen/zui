const std = @import("std");
const sfnt = @import("sfnt.zig");
const Font = sfnt.Font;
const Cursor = sfnt.Cursor;
const Error = sfnt.Error;

/// A point of an outline, in font units, y up.
pub const Point = struct {
    x: f32,
    y: f32,
    flags: u8,

    const on_curve = 0x01;
    const x_is_byte = 0x02;
    const y_is_byte = 0x04;
    const repeat = 0x08;
    const x_is_same_or_positive = 0x10;
    const y_is_same_or_positive = 0x20;

    pub fn isOnCurve(self: Point) bool {
        return self.flags & on_curve != 0;
    }

    fn position(self: Point) [2]f32 {
        return .{ self.x, self.y };
    }
};

/// A glyph's contours, with its components' placed as their composite
/// places them.
pub const Outline = struct {
    points: []const Point,
    /// One past each contour's last point.
    contour_ends: []const u32,

    /// Calls `sink.line(from, to)` and `sink.quadratic(from, control, to)`
    /// for each piece of every contour, closing each, in font units.
    pub fn walk(self: Outline, sink: anytype) void {
        var contour_start: u32 = 0;
        for (self.contour_ends) |contour_end| {
            if (contour_end > contour_start + 1) walkContour(self.points[contour_start..contour_end], sink);
            contour_start = contour_end;
        }
    }

    fn walkContour(points: []const Point, sink: anytype) void {
        const first_on_curve = for (points, 0..) |candidate, index| {
            if (candidate.isOnCurve()) break index;
        } else null;
        const start = if (first_on_curve) |index| points[index].position() else midpoint(points[points.len - 1].position(), points[0].position());
        const first_after_start = if (first_on_curve) |index| index + 1 else 0;
        const after_start_count = if (first_on_curve != null) points.len - 1 else points.len;
        var pen: Pen = .{ .position = start };
        for (0..after_start_count) |step| {
            const next = points[(first_after_start + step) % points.len];
            pen.visit(next.position(), next.isOnCurve(), sink);
        }
        pen.visit(start, true, sink);
    }

    const Pen = struct {
        position: [2]f32,
        control: ?[2]f32 = null,

        fn visit(self: *Pen, position: [2]f32, on_curve: bool, sink: anytype) void {
            if (on_curve) {
                if (self.control) |control| sink.quadratic(self.position, control, position) else sink.line(self.position, position);
                self.position = position;
                self.control = null;
                return;
            }
            if (self.control) |control| {
                const implied = midpoint(control, position);
                sink.quadratic(self.position, control, implied);
                self.position = implied;
            }
            self.control = position;
        }
    };
};

fn midpoint(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 };
}

/// The most points a glyph's outline may have, its components' included.
pub const max_points = 1 << 16;
/// How deeply composites may nest; a composite that includes itself
/// reaches this.
pub const max_depth = 8;
/// The most components a glyph may be built from, at every depth.
pub const max_components = 1024;

/// What an outline needs room for.
pub const Size = struct { points: u32 = 0, contours: u32 = 0 };

/// What `decode` needs room for. Refuses a glyph that nests too deeply,
/// has too many components or points, or whose header does not fit.
pub fn sizeOf(font: *const Font, glyph: u32) Error!Size {
    var components_left: u32 = max_components;
    return sizeAtDepth(font, glyph, 0, &components_left);
}

fn sizeAtDepth(font: *const Font, glyph: u32, depth: u32, components_left: *u32) Error!Size {
    const data = font.glyphData(glyph) orelse return .{};
    const contour_count = sfnt.readInt(i16, data, 0) orelse return error.InvalidFont;
    if (contour_count == 0) return .{};
    if (contour_count > 0) {
        const contours: u32 = @intCast(contour_count);
        const last_point = sfnt.readInt(u16, data, 10 + 2 * (contours - 1)) orelse return error.InvalidFont;
        return .{ .points = @as(u32, last_point) + 1, .contours = contours };
    }
    if (depth == max_depth) return error.InvalidFont;
    var total: Size = .{};
    var components: Components = .of(data);
    while (try components.next()) |component| {
        if (components_left.* == 0) return error.InvalidFont;
        components_left.* -= 1;
        const part = try sizeAtDepth(font, component.glyph, depth + 1, components_left);
        total.points += part.points;
        total.contours += part.contours;
        if (total.points > max_points or total.contours > max_points) return error.InvalidFont;
    }
    return total;
}

/// The glyph's outline, written into `points` and `contour_ends`, which
/// hold at least what `sizeOf` asked for.
pub fn decode(font: *const Font, glyph: u32, points: []Point, contour_ends: []u32) Error!Outline {
    var builder: Builder = .{ .points = points, .contour_ends = contour_ends };
    try builder.addGlyph(font, glyph, 0);
    return .{ .points = points[0..builder.point_count], .contour_ends = contour_ends[0..builder.contour_count] };
}

const Builder = struct {
    points: []Point,
    contour_ends: []u32,
    point_count: u32 = 0,
    contour_count: u32 = 0,

    fn addGlyph(self: *Builder, font: *const Font, glyph: u32, depth: u32) Error!void {
        const data = font.glyphData(glyph) orelse return;
        const contour_count = sfnt.readInt(i16, data, 0) orelse return error.InvalidFont;
        if (contour_count > 0) return self.addSimple(data, @intCast(contour_count));
        if (contour_count < 0) {
            if (depth == max_depth) return error.InvalidFont;
            return self.addComposite(font, data, depth);
        }
    }

    fn addSimple(self: *Builder, data: []const u8, contour_count: u32) Error!void {
        if (contour_count > self.contour_ends.len - self.contour_count) return error.InvalidFont;
        const first_point = self.point_count;
        var cursor: Cursor = .{ .bytes = data, .position = 10 };
        var point_count: u32 = 0;
        for (self.contour_ends[self.contour_count..][0..contour_count]) |*contour_end| {
            const last_point = cursor.read(u16) orelse return error.InvalidFont;
            if (@as(u32, last_point) + 1 < point_count) return error.InvalidFont;
            point_count = @as(u32, last_point) + 1;
            contour_end.* = first_point + point_count;
        }
        if (point_count > self.points.len - first_point) return error.InvalidFont;
        const instruction_length = cursor.read(u16) orelse return error.InvalidFont;
        cursor.skip(instruction_length) orelse return error.InvalidFont;

        const points = self.points[first_point..][0..point_count];
        var index: usize = 0;
        while (index < points.len) {
            const flags = cursor.read(u8) orelse return error.InvalidFont;
            const repeats: usize = if (flags & Point.repeat != 0) cursor.read(u8) orelse return error.InvalidFont else 0;
            const end = @min(points.len, index + repeats + 1);
            for (points[index..end]) |*point| point.flags = flags;
            index = end;
        }
        var x: i16 = 0;
        for (points) |*point| {
            x +%= try coordinateDelta(&cursor, point.flags, Point.x_is_byte, Point.x_is_same_or_positive);
            point.x = @floatFromInt(x);
        }
        var y: i16 = 0;
        for (points) |*point| {
            y +%= try coordinateDelta(&cursor, point.flags, Point.y_is_byte, Point.y_is_same_or_positive);
            point.y = @floatFromInt(y);
        }
        self.point_count += point_count;
        self.contour_count += contour_count;
    }

    fn coordinateDelta(cursor: *Cursor, flags: u8, comptime is_byte: u8, comptime is_same_or_positive: u8) Error!i16 {
        if (flags & is_byte != 0) {
            const magnitude: i16 = cursor.read(u8) orelse return error.InvalidFont;
            return if (flags & is_same_or_positive != 0) magnitude else -magnitude;
        }
        if (flags & is_same_or_positive != 0) return 0;
        return cursor.read(i16) orelse error.InvalidFont;
    }

    fn addComposite(self: *Builder, font: *const Font, data: []const u8, depth: u32) Error!void {
        const composite_start = self.point_count;
        var components: Components = .of(data);
        while (try components.next()) |component| {
            const component_start = self.point_count;
            try self.addGlyph(font, component.glyph, depth + 1);
            const placed = self.points[component_start..self.point_count];
            for (placed) |*point| {
                const x = point.x;
                const y = point.y;
                point.x = component.matrix[0] * x + component.matrix[2] * y;
                point.y = component.matrix[1] * x + component.matrix[3] * y;
            }
            const offset: [2]f32 = switch (component.placement) {
                .offset => |offset| if (component.scaled_offset)
                    .{ component.matrix[0] * offset[0] + component.matrix[2] * offset[1], component.matrix[1] * offset[0] + component.matrix[3] * offset[1] }
                else
                    offset,
                .anchors => |anchors| anchors: {
                    const placed_before = self.points[composite_start..component_start];
                    if (anchors[0] >= placed_before.len or anchors[1] >= placed.len) return error.InvalidFont;
                    const anchor = placed_before[anchors[0]];
                    const own_anchor = placed[anchors[1]];
                    break :anchors .{ anchor.x - own_anchor.x, anchor.y - own_anchor.y };
                },
            };
            for (placed) |*point| {
                point.x += offset[0];
                point.y += offset[1];
            }
        }
    }
};

const Component = struct {
    glyph: u16,
    /// Applied as `x' = m[0]·x + m[2]·y`, `y' = m[1]·x + m[3]·y`.
    matrix: [4]f32 = .{ 1, 0, 0, 1 },
    placement: union(enum) { offset: [2]f32, anchors: [2]u16 },
    scaled_offset: bool,
};

const Components = struct {
    cursor: Cursor,
    more: bool = true,

    const arguments_are_words = 0x0001;
    const arguments_are_offsets = 0x0002;
    const has_scale = 0x0008;
    const more_components = 0x0020;
    const has_x_and_y_scale = 0x0040;
    const has_two_by_two = 0x0080;
    const scaled_component_offset = 0x0800;

    fn of(data: []const u8) Components {
        return .{ .cursor = .{ .bytes = data, .position = @min(data.len, 10) } };
    }

    fn next(self: *Components) Error!?Component {
        if (!self.more) return null;
        const flags = self.cursor.read(u16) orelse return error.InvalidFont;
        const glyph = self.cursor.read(u16) orelse return error.InvalidFont;
        var component: Component = .{ .glyph = glyph, .placement = undefined, .scaled_offset = flags & scaled_component_offset != 0 };
        const words = flags & arguments_are_words != 0;
        if (flags & arguments_are_offsets != 0) {
            const first, const second = if (words) .{ try self.read(i16), try self.read(i16) } else .{ try self.read(i8), try self.read(i8) };
            component.placement = .{ .offset = .{ @floatFromInt(first), @floatFromInt(second) } };
        } else {
            const first, const second = if (words) .{ try self.read(u16), try self.read(u16) } else .{ try self.read(u8), try self.read(u8) };
            component.placement = .{ .anchors = .{ first, second } };
        }
        if (flags & has_scale != 0) {
            const scale = try self.readTwoDotFourteen();
            component.matrix = .{ scale, 0, 0, scale };
        } else if (flags & has_x_and_y_scale != 0) {
            component.matrix = .{ try self.readTwoDotFourteen(), 0, 0, try self.readTwoDotFourteen() };
        } else if (flags & has_two_by_two != 0) {
            component.matrix = .{ try self.readTwoDotFourteen(), try self.readTwoDotFourteen(), try self.readTwoDotFourteen(), try self.readTwoDotFourteen() };
        }
        self.more = flags & more_components != 0;
        return component;
    }

    fn read(self: *Components, comptime T: type) Error!T {
        return self.cursor.read(T) orelse error.InvalidFont;
    }

    fn readTwoDotFourteen(self: *Components) Error!f32 {
        return @as(f32, @floatFromInt(try self.read(i16))) / 16384;
    }
};

const Recorder = struct {
    pieces: [16]Piece = undefined,
    count: usize = 0,

    const Piece = struct { kind: enum { line, quadratic }, from: [2]f32, to: [2]f32 };

    pub fn line(self: *Recorder, from: [2]f32, to: [2]f32) void {
        self.pieces[self.count] = .{ .kind = .line, .from = from, .to = to };
        self.count += 1;
    }

    pub fn quadratic(self: *Recorder, from: [2]f32, control: [2]f32, to: [2]f32) void {
        _ = control;
        self.pieces[self.count] = .{ .kind = .quadratic, .from = from, .to = to };
        self.count += 1;
    }
};

fn testPoint(x: f32, y: f32, on_curve: bool) Point {
    return .{ .x = x, .y = y, .flags = if (on_curve) Point.on_curve else 0 };
}

test "a contour is walked closed, with a midpoint between two controls" {
    const points = [_]Point{ testPoint(0, 0, true), testPoint(10, 0, false), testPoint(10, 10, false), testPoint(0, 10, true) };
    var recorder: Recorder = .{};
    (Outline{ .points = &points, .contour_ends = &.{4} }).walk(&recorder);
    try std.testing.expectEqual(3, recorder.count);
    try std.testing.expectEqual(.quadratic, recorder.pieces[0].kind);
    try std.testing.expectEqual([2]f32{ 10, 5 }, recorder.pieces[0].to);
    try std.testing.expectEqual(.quadratic, recorder.pieces[1].kind);
    try std.testing.expectEqual([2]f32{ 0, 10 }, recorder.pieces[1].to);
    try std.testing.expectEqual(.line, recorder.pieces[2].kind);
    try std.testing.expectEqual([2]f32{ 0, 0 }, recorder.pieces[2].to);
}

test "a contour of controls alone starts between its last and first" {
    const points = [_]Point{ testPoint(0, 0, false), testPoint(10, 0, false), testPoint(10, 10, false), testPoint(0, 10, false) };
    var recorder: Recorder = .{};
    (Outline{ .points = &points, .contour_ends = &.{4} }).walk(&recorder);
    try std.testing.expectEqual(4, recorder.count);
    try std.testing.expectEqual([2]f32{ 0, 5 }, recorder.pieces[0].from);
    try std.testing.expectEqual([2]f32{ 5, 0 }, recorder.pieces[0].to);
    try std.testing.expectEqual([2]f32{ 0, 5 }, recorder.pieces[3].to);
}

test "a contour starting off the curve begins at its first point on it" {
    const points = [_]Point{ testPoint(0, 0, false), testPoint(10, 0, true), testPoint(10, 10, true) };
    var recorder: Recorder = .{};
    (Outline{ .points = &points, .contour_ends = &.{ 0, 3, 3 } }).walk(&recorder);
    try std.testing.expectEqual(2, recorder.count);
    try std.testing.expectEqual([2]f32{ 10, 0 }, recorder.pieces[0].from);
    try std.testing.expectEqual(.quadratic, recorder.pieces[1].kind);
    try std.testing.expectEqual([2]f32{ 10, 0 }, recorder.pieces[1].to);
}

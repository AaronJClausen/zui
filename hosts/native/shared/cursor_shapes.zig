const std = @import("std");
const zui = @import("zui");

pub const Shape = struct {
    polygons: []const []const [2]f32,
    /// In grid units.
    hotspot: [2]f32,
    turn_radians: f32 = 0,

    pub const grid = 24;
    const outline_units = 1.25;
    const black: u32 = 0xff00_0000;
    const white: u32 = 0xffff_ffff;

    pub fn draw(self: Shape, pixels: []u32, size: u32) void {
        const units_per_pixel = @as(f32, grid) / @as(f32, @floatFromInt(size));
        const center = @as(f32, grid) / 2;
        const cos = @cos(-self.turn_radians);
        const sin = @sin(-self.turn_radians);
        for (0..size) |row| for (0..size) |column| {
            const x = (@as(f32, @floatFromInt(column)) + 0.5) * units_per_pixel - center;
            const y = (@as(f32, @floatFromInt(row)) + 0.5) * units_per_pixel - center;
            const point: [2]f32 = .{ x * cos - y * sin + center, x * sin + y * cos + center };
            pixels[row * size + column] = self.colorAt(point);
        };
    }

    fn colorAt(self: Shape, point: [2]f32) u32 {
        var nearest: f32 = std.math.inf(f32);
        for (self.polygons) |polygon| {
            if (contains(polygon, point)) return black;
            nearest = @min(nearest, distanceToEdges(polygon, point));
        }
        return if (nearest <= outline_units) white else 0;
    }

    pub fn turnedHotspot(self: Shape) [2]f32 {
        const center = @as(f32, grid) / 2;
        const x = self.hotspot[0] - center;
        const y = self.hotspot[1] - center;
        const cos = @cos(self.turn_radians);
        const sin = @sin(self.turn_radians);
        return .{ x * cos - y * sin + center, x * sin + y * cos + center };
    }

    fn contains(polygon: []const [2]f32, point: [2]f32) bool {
        var inside = false;
        var previous = polygon[polygon.len - 1];
        for (polygon) |vertex| {
            if ((vertex[1] > point[1]) != (previous[1] > point[1])) {
                const crossing = (previous[0] - vertex[0]) * (point[1] - vertex[1]) / (previous[1] - vertex[1]) + vertex[0];
                if (point[0] < crossing) inside = !inside;
            }
            previous = vertex;
        }
        return inside;
    }

    fn distanceToEdges(polygon: []const [2]f32, point: [2]f32) f32 {
        var nearest: f32 = std.math.inf(f32);
        var previous = polygon[polygon.len - 1];
        for (polygon) |vertex| {
            const edge: [2]f32 = .{ vertex[0] - previous[0], vertex[1] - previous[1] };
            const to_point: [2]f32 = .{ point[0] - previous[0], point[1] - previous[1] };
            const length_squared = edge[0] * edge[0] + edge[1] * edge[1];
            const along = if (length_squared == 0) 0 else std.math.clamp((to_point[0] * edge[0] + to_point[1] * edge[1]) / length_squared, 0, 1);
            const dx = to_point[0] - along * edge[0];
            const dy = to_point[1] - along * edge[1];
            nearest = @min(nearest, @sqrt(dx * dx + dy * dy));
            previous = vertex;
        }
        return nearest;
    }
};

fn rectangle(left: f32, top: f32, right: f32, bottom: f32) [4][2]f32 {
    return .{ .{ left, top }, .{ right, top }, .{ right, bottom }, .{ left, bottom } };
}

const arrow_outline = [_][2]f32{ .{ 2, 2 }, .{ 2, 19 }, .{ 6, 15 }, .{ 9, 22 }, .{ 11, 21 }, .{ 8, 14 }, .{ 14, 14 } };
const arrow: Shape = .{ .polygons = &.{&arrow_outline}, .hotspot = .{ 2, 2 } };

const ibeam_stem = rectangle(11, 4, 13, 20);
const ibeam_top = rectangle(8, 3, 16, 5);
const ibeam_bottom = rectangle(8, 19, 16, 21);
const ibeam: Shape = .{ .polygons = &.{ &ibeam_stem, &ibeam_top, &ibeam_bottom }, .hotspot = .{ 12, 12 } };

const hand_finger = rectangle(9, 2, 12, 13);
const hand_fingers = rectangle(12, 8, 18, 13);
const hand_palm = [_][2]f32{ .{ 6, 12 }, .{ 18, 12 }, .{ 18, 18 }, .{ 15, 22 }, .{ 9, 22 }, .{ 4, 15 } };
const hand: Shape = .{ .polygons = &.{ &hand_finger, &hand_fingers, &hand_palm }, .hotspot = .{ 10, 2 } };

const open_index = rectangle(5, 4, 8, 13);
const open_middle = rectangle(9, 2, 12, 13);
const open_ring = rectangle(13, 3, 16, 13);
const open_little = rectangle(17, 6, 20, 13);
const open_thumb = [_][2]f32{ .{ 1, 12 }, .{ 3, 10 }, .{ 7, 15 }, .{ 7, 19 } };
const open_palm = [_][2]f32{ .{ 5, 12 }, .{ 20, 12 }, .{ 20, 17 }, .{ 17, 22 }, .{ 9, 22 }, .{ 5, 18 } };
const open_hand: Shape = .{ .polygons = &.{ &open_index, &open_middle, &open_ring, &open_little, &open_thumb, &open_palm }, .hotspot = .{ 12, 12 } };

const closed_index = rectangle(5, 9, 8, 14);
const closed_middle = rectangle(9, 8, 12, 14);
const closed_ring = rectangle(13, 8, 16, 14);
const closed_little = rectangle(17, 9, 20, 14);
const closed_thumb = [_][2]f32{ .{ 3, 14 }, .{ 6, 13 }, .{ 6, 19 }, .{ 3, 17 } };
const closed_palm = [_][2]f32{ .{ 5, 13 }, .{ 20, 13 }, .{ 20, 18 }, .{ 17, 22 }, .{ 8, 22 }, .{ 5, 19 } };
const closed_hand: Shape = .{ .polygons = &.{ &closed_index, &closed_middle, &closed_ring, &closed_little, &closed_thumb, &closed_palm }, .hotspot = .{ 12, 12 } };

const cross_vertical = rectangle(11, 3, 13, 21);
const cross_horizontal = rectangle(3, 11, 21, 13);
const crosshair: Shape = .{ .polygons = &.{ &cross_vertical, &cross_horizontal }, .hotspot = .{ 12, 12 } };

const sideways_bar = rectangle(6, 11, 18, 13);
const left_head = [_][2]f32{ .{ 2, 12 }, .{ 7, 7 }, .{ 7, 17 } };
const right_head = [_][2]f32{ .{ 22, 12 }, .{ 17, 7 }, .{ 17, 17 } };
const sideways = [_][]const [2]f32{ &sideways_bar, &left_head, &right_head };
const resize_horizontal: Shape = .{ .polygons = &sideways, .hotspot = .{ 12, 12 } };
const resize_vertical: Shape = .{ .polygons = &sideways, .hotspot = .{ 12, 12 }, .turn_radians = std.math.pi / 2.0 };
const resize_nwse: Shape = .{ .polygons = &sideways, .hotspot = .{ 12, 12 }, .turn_radians = std.math.pi / 4.0 };
const resize_nesw: Shape = .{ .polygons = &sideways, .hotspot = .{ 12, 12 }, .turn_radians = -std.math.pi / 4.0 };

const up_head = [_][2]f32{ .{ 12, 2 }, .{ 7, 7 }, .{ 17, 7 } };
const down_head = [_][2]f32{ .{ 12, 22 }, .{ 7, 17 }, .{ 17, 17 } };
const move_bar_vertical = rectangle(11, 6, 13, 18);
const move: Shape = .{ .polygons = &.{ &sideways_bar, &left_head, &right_head, &move_bar_vertical, &up_head, &down_head }, .hotspot = .{ 12, 12 } };

pub fn shapeOf(cursor: zui.Cursor) Shape {
    return switch (cursor) {
        .default, .help, .progress, .wait, .not_allowed => arrow,
        .pointer => hand,
        .grab => open_hand,
        .grabbing => closed_hand,
        .text => ibeam,
        .crosshair => crosshair,
        .move => move,
        .resize_horizontal => resize_horizontal,
        .resize_vertical => resize_vertical,
        .resize_nwse => resize_nwse,
        .resize_nesw => resize_nesw,
    };
}

/// A shape as the two one-bit masks of a cursor of `size` pixels a side,
/// rows top down, each padded to 16 bits, the leftmost pixel in a byte's
/// highest bit. A pixel set in `and_mask` alone is clear, in `xor_mask`
/// alone white, and in neither black.
pub const MaskedCursor = struct {
    pub const largest_size = 128;
    const mask_bytes = largest_size * largest_size / 8;

    size: u32,
    hotspot: [2]u32,
    and_mask: [mask_bytes]u8 = @splat(0xff),
    xor_mask: [mask_bytes]u8 = @splat(0),

    /// The shape fills three quarters of the cursor from its top left, as
    /// a system's own do, whose cells are 32 pixels for a 24-pixel shape.
    pub fn of(shape: Shape, cursor_size: u32) MaskedCursor {
        const size = std.math.clamp(cursor_size, 32, largest_size);
        const drawn_size = size * 3 / 4;
        const pixels_per_unit = @as(f32, @floatFromInt(drawn_size)) / Shape.grid;
        const hotspot = shape.turnedHotspot();
        var masked: MaskedCursor = .{ .size = size, .hotspot = .{ @intFromFloat(hotspot[0] * pixels_per_unit), @intFromFloat(hotspot[1] * pixels_per_unit) } };
        var pixels: [largest_size * largest_size]u32 = undefined;
        shape.draw(&pixels, drawn_size);
        for (0..drawn_size) |row| for (0..drawn_size) |column| {
            const color = pixels[row * drawn_size + column];
            if (color == 0) continue;
            const byte = row * masked.rowBytes() + column / 8;
            const bit = @as(u8, 0x80) >> @intCast(column % 8);
            masked.and_mask[byte] &= ~bit;
            if (color == Shape.white) masked.xor_mask[byte] |= bit;
        };
        return masked;
    }

    fn rowBytes(self: *const MaskedCursor) usize {
        return std.mem.alignForward(usize, self.size, 16) / 8;
    }

    fn colorAt(self: *const MaskedCursor, column: usize, row: usize) u32 {
        const byte = row * self.rowBytes() + column / 8;
        const bit = @as(u8, 0x80) >> @intCast(column % 8);
        if (self.and_mask[byte] & bit != 0) return 0;
        return if (self.xor_mask[byte] & bit != 0) Shape.white else Shape.black;
    }
};

test "every cursor's image is black outlined in white and clear at a corner, with its hotspot on the grid" {
    var pixels: [Shape.grid * Shape.grid]u32 = undefined;
    inline for (std.meta.fields(zui.Cursor)) |field| {
        const shape = shapeOf(@field(zui.Cursor, field.name));
        shape.draw(&pixels, Shape.grid);
        try std.testing.expectEqual(@as(u32, 0), pixels[Shape.grid * Shape.grid - 1]);
        var black: usize = 0;
        var white: usize = 0;
        for (pixels) |pixel| {
            if (pixel == Shape.black) black += 1;
            if (pixel == Shape.white) white += 1;
        }
        try std.testing.expect(black > 20 and white > 20);
        const hotspot = shape.turnedHotspot();
        try std.testing.expect(hotspot[0] >= 0 and hotspot[0] <= Shape.grid and hotspot[1] >= 0 and hotspot[1] <= Shape.grid);
    }
}

test "the arrow points up and to the left, where its hotspot is" {
    var pixels: [Shape.grid * Shape.grid]u32 = undefined;
    arrow.draw(&pixels, Shape.grid);
    try std.testing.expectEqual(Shape.black, pixels[3 * Shape.grid + 2]);
    try std.testing.expectEqual(@as(u32, 0), pixels[3 * Shape.grid + 20]);
}

test "the pointing, open and closed hands differ in many pixels" {
    var pointing: [Shape.grid * Shape.grid]u32 = undefined;
    var open: [Shape.grid * Shape.grid]u32 = undefined;
    var closed: [Shape.grid * Shape.grid]u32 = undefined;
    shapeOf(.pointer).draw(&pointing, Shape.grid);
    shapeOf(.grab).draw(&open, Shape.grid);
    shapeOf(.grabbing).draw(&closed, Shape.grid);
    for ([_][2][]const u32{ .{ &pointing, &open }, .{ &pointing, &closed }, .{ &open, &closed } }) |pair| {
        var different: usize = 0;
        for (pair[0], pair[1]) |first, second| different += @intFromBool(first != second);
        try std.testing.expect(different > 40);
    }
}

test "an open and a closed hand keep their hotspot in place, on the hand" {
    const open = shapeOf(.grab);
    const closed = shapeOf(.grabbing);
    try std.testing.expectEqual(open.hotspot, closed.hotspot);
    try std.testing.expectEqual(Shape.black, open.colorAt(.{ 12, 14 }));
    try std.testing.expectEqual(Shape.black, closed.colorAt(.{ 12, 14 }));
}

test "a masked cursor holds the shape's pixels at every size, clear around them" {
    var pixels: [MaskedCursor.largest_size * MaskedCursor.largest_size]u32 = undefined;
    for ([_]zui.Cursor{ .grab, .grabbing }) |cursor| for ([_]u32{ 32, 40, 48, 64, 100, 128 }) |size| {
        const shape = shapeOf(cursor);
        const masked: MaskedCursor = .of(shape, size);
        try std.testing.expectEqual(size, masked.size);
        const drawn_size = size * 3 / 4;
        shape.draw(&pixels, drawn_size);
        for (0..size) |row| for (0..size) |column| {
            const expected = if (row < drawn_size and column < drawn_size) pixels[row * drawn_size + column] else 0;
            try std.testing.expectEqual(expected, masked.colorAt(column, row));
        };
        try std.testing.expect(masked.hotspot[0] < drawn_size and masked.hotspot[1] < drawn_size);
    };
}

test "a masked cursor's size stays within what its masks hold" {
    try std.testing.expectEqual(32, MaskedCursor.of(shapeOf(.grab), 0).size);
    try std.testing.expectEqual(MaskedCursor.largest_size, MaskedCursor.of(shapeOf(.grab), 4096).size);
}

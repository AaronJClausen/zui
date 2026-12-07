const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const shm = @import("shm.zig");
const Proxy = wayland.Proxy;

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
        .pointer, .grab, .grabbing => hand,
        .text => ibeam,
        .crosshair => crosshair,
        .move => move,
        .resize_horizontal => resize_horizontal,
        .resize_vertical => resize_vertical,
        .resize_nwse => resize_nwse,
        .resize_nesw => resize_nesw,
    };
}

pub const ImageCursor = struct {
    pub const largest_scale = 4;
    const largest_size = Shape.grid * largest_scale;
    pub const Memory = shm.Pool(1, largest_size * largest_size * 4);

    surface: *Proxy,
    memory: Memory,
    shown: ?Shown = null,
    awaits_buffer_release: bool = false,

    pub const Shown = struct { cursor: zui.Cursor, scale: i32 };

    pub fn init(compositor: *Proxy, wl_shm: *Proxy) ?ImageCursor {
        const surface = wayland.create(compositor, wayland.compositor_create_surface, &wayland.wl_surface_interface, wayland.wl_proxy_get_version(compositor), .{wayland.no_id}) orelse return null;
        const memory = Memory.init(wl_shm) catch {
            wayland.destroy(surface, wayland.surface_destroy);
            return null;
        };
        return .{ .surface = surface, .memory = memory };
    }

    pub fn deinit(self: *ImageCursor) void {
        self.memory.deinit();
        wayland.destroy(self.surface, wayland.surface_destroy);
    }

    /// While the compositor holds every buffer, shows nothing new and sets
    /// `awaits_buffer_release`.
    pub fn show(self: *ImageCursor, pointer: *Proxy, serial: u32, cursor: zui.Cursor, pixels_per_surface_coordinate: f32) error{NotShown}!void {
        self.awaits_buffer_release = false;
        const scale = shm.bufferScaleFor(self.surface, pixels_per_surface_coordinate, largest_scale);
        const wanted: Shown = .{ .cursor = cursor, .scale = scale };
        const shape = shapeOf(cursor);
        if (!std.meta.eql(self.shown, @as(?Shown, wanted))) {
            const size: u32 = @intCast(Shape.grid * scale);
            const only_surface = 0;
            const slot = self.memory.writableSlot(only_surface) orelse {
                self.awaits_buffer_release = true;
                return error.NotShown;
            };
            const pixels = self.memory.pixels(slot, .{ size, size }) orelse return error.NotShown;
            shape.draw(pixels, size);
            self.memory.show(slot, .{ size, size }, self.surface, scale) catch return error.NotShown;
            self.shown = wanted;
        }
        const hotspot = shape.turnedHotspot();
        wayland.send(pointer, wayland.pointer_set_cursor, .{ serial, self.surface, @as(i32, @intFromFloat(hotspot[0])), @as(i32, @intFromFloat(hotspot[1])) });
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

const FakeCompositor = @import("compositor_testing.zig").FakeCompositor;

test "a cursor's image is not written while the compositor holds it, and is drawn once a buffer is released" {
    var fake: FakeCompositor = try .open();
    defer fake.close();
    const compositor = try fake.bind(&wayland.wl_compositor_interface);
    defer wayland.wl_proxy_destroy(compositor);
    const wl_shm = try fake.bind(&wayland.wl_shm_interface);
    defer wayland.wl_proxy_destroy(wl_shm);
    const pointer = try fake.bind(&wayland.wl_pointer_interface);
    defer wayland.wl_proxy_destroy(pointer);
    var image_cursor = ImageCursor.init(compositor, wl_shm) orelse return error.NoImageCursor;
    defer image_cursor.deinit();

    const serial = 1;
    try image_cursor.show(pointer, serial, .default, 1);
    try image_cursor.show(pointer, serial, .text, 1);
    const held_pixels = std.hash.Wyhash.hash(0, image_cursor.memory.memory);
    try std.testing.expectError(error.NotShown, image_cursor.show(pointer, serial, .move, 1));
    try std.testing.expect(image_cursor.awaits_buffer_release);
    try std.testing.expectEqual(held_pixels, std.hash.Wyhash.hash(0, image_cursor.memory.memory));
    try std.testing.expectEqual(zui.Cursor.text, image_cursor.shown.?.cursor);

    try fake.releaseBuffer(image_cursor.memory.buffers[0].?);
    try image_cursor.show(pointer, serial, .move, 1);
    try std.testing.expectEqual(zui.Cursor.move, image_cursor.shown.?.cursor);
}

const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const shm = @import("shm.zig");
const cursor_shapes = @import("../shared/cursor_shapes.zig");
const Shape = cursor_shapes.Shape;
const Proxy = wayland.Proxy;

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
        const shape = cursor_shapes.shapeOf(cursor);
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

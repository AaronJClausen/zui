const std = @import("std");
const linux = std.os.linux;
const wayland = @import("wayland.zig");
const Proxy = wayland.Proxy;

const argb8888 = 0;

/// Memory shared with the compositor, mapped once and cut into `slot_count`
/// buffers of up to `slot_bytes` each, so drawing into one allocates
/// nothing.
pub fn Pool(comptime slot_count: usize, comptime slot_bytes: usize) type {
    return struct {
        const Self = @This();
        pub const bytes = slot_count * slot_bytes;

        pool: *Proxy,
        memory: []align(std.heap.page_size_min) u8,
        /// Each slot's `wl_buffer` as last drawn, null before.
        buffers: [slot_count]?*Proxy = @splat(null),

        pub fn init(shm: *Proxy) error{SharedMemoryUnavailable}!Self {
            const created = linux.memfd_create("zui-host", linux.MFD.CLOEXEC);
            if (linux.errno(created) != .SUCCESS) return error.SharedMemoryUnavailable;
            const fd: i32 = @intCast(created);
            defer _ = linux.close(fd);
            if (linux.errno(linux.ftruncate(fd, bytes)) != .SUCCESS) return error.SharedMemoryUnavailable;
            const memory = std.posix.mmap(null, bytes, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0) catch return error.SharedMemoryUnavailable;
            const pool = wayland.create(shm, wayland.shm_create_pool, &wayland.wl_shm_pool_interface, 1, .{ wayland.no_id, fd, @as(i32, bytes) }) orelse {
                std.posix.munmap(memory);
                return error.SharedMemoryUnavailable;
            };
            return .{ .pool = pool, .memory = memory };
        }

        pub fn deinit(self: *Self) void {
            for (&self.buffers) |*slot_buffer| if (slot_buffer.*) |drawn| {
                wayland.destroy(drawn, wayland.buffer_destroy);
                slot_buffer.* = null;
            };
            wayland.destroy(self.pool, wayland.shm_pool_destroy);
            std.posix.munmap(self.memory);
        }

        /// The premultiplied ARGB pixels of `slot`, `size[0]` to a row, to
        /// draw before `buffer`. Null when they do not fit.
        pub fn pixels(self: *Self, slot: usize, size: [2]u32) ?[]u32 {
            const count = @as(usize, size[0]) * size[1];
            if (count == 0 or count * 4 > slot_bytes) return null;
            const start = slot * slot_bytes;
            return @as([*]u32, @ptrCast(@alignCast(self.memory[start..].ptr)))[0..count];
        }

        /// A `wl_buffer` of what `pixels` drew into `slot`, replacing the
        /// one the slot gave before, which the compositor no longer reads
        /// once a newer one is attached in its place.
        pub fn buffer(self: *Self, slot: usize, size: [2]u32) ?*Proxy {
            if (self.buffers[slot]) |previous| wayland.destroy(previous, wayland.buffer_destroy);
            const width: i32 = @intCast(size[0]);
            const height: i32 = @intCast(size[1]);
            const offset: i32 = @intCast(slot * slot_bytes);
            self.buffers[slot] = wayland.create(self.pool, wayland.shm_pool_create_buffer, &wayland.wl_buffer_interface, 1, .{ wayland.no_id, offset, width, height, width * 4, @as(u32, argb8888) });
            return self.buffers[slot];
        }
    };
}

/// Attaches `buffer` to `surface` at `scale` buffer pixels per surface
/// coordinate, damages all of it and commits it.
pub fn show(surface: *Proxy, buffer: *Proxy, scale: i32) void {
    if (wayland.wl_proxy_get_version(surface) >= 3) wayland.send(surface, wayland.surface_set_buffer_scale, .{scale});
    const origin: i32 = 0;
    wayland.send(surface, wayland.surface_attach, .{ buffer, origin, origin });
    const everything: i32 = std.math.maxInt(i32);
    wayland.send(surface, wayland.surface_damage, .{ origin, origin, everything, everything });
    wayland.send(surface, wayland.surface_commit, .{});
}

/// The buffer scale to draw at for a surface shown at `pixels_per_surface_coordinate`.
pub fn bufferScaleFor(surface: *Proxy, pixels_per_surface_coordinate: f32, largest: i32) i32 {
    if (wayland.wl_proxy_get_version(surface) < 3) return 1;
    return std.math.clamp(@as(i32, @intFromFloat(@ceil(pixels_per_surface_coordinate))), 1, largest);
}

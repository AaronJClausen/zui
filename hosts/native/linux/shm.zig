const std = @import("std");
const linux = std.os.linux;
const wayland = @import("wayland.zig");
const Proxy = wayland.Proxy;

const argb8888 = 0;

pub const slots_per_surface = 2;

const buffer_listener: wayland.BufferListener = .{
    .release = struct {
        fn release(data: ?*anyopaque, _: ?*Proxy) callconv(.c) void {
            const held_by_compositor: *bool = @ptrCast(data.?);
            held_by_compositor.* = false;
        }
    }.release,
};

/// Must not move after `show`: each buffer's listener points into it.
pub fn Pool(comptime surface_count: usize, comptime slot_bytes: usize) type {
    return struct {
        const Self = @This();
        const slot_count = surface_count * slots_per_surface;
        pub const bytes = slot_count * slot_bytes;

        pool: *Proxy,
        memory: []align(std.heap.page_size_min) u8,
        buffers: [slot_count]?*Proxy = @splat(null),
        held_by_compositor: [slot_count]bool = @splat(false),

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

        /// Null while the compositor holds every slot of the surface.
        pub fn writableSlot(self: *const Self, surface_index: usize) ?usize {
            const first_slot = surface_index * slots_per_surface;
            for (first_slot..first_slot + slots_per_surface) |slot| if (!self.held_by_compositor[slot]) return slot;
            return null;
        }

        /// Premultiplied ARGB, `size[0]` to a row. Draw only into a `writableSlot`.
        /// Null when `size` is empty or does not fit.
        pub fn pixels(self: *Self, slot: usize, size: [2]u32) ?[]u32 {
            const count = @as(usize, size[0]) * size[1];
            if (count == 0 or count * 4 > slot_bytes) return null;
            const start = slot * slot_bytes;
            return @as([*]u32, @ptrCast(@alignCast(self.memory[start..].ptr)))[0..count];
        }

        /// Shows what was drawn into `slot`, which the compositor then holds until
        /// it releases the buffer.
        pub fn show(self: *Self, slot: usize, size: [2]u32, surface: *Proxy, scale: i32) error{NoBuffer}!void {
            if (self.buffers[slot]) |released| wayland.destroy(released, wayland.buffer_destroy);
            const width: i32 = @intCast(size[0]);
            const height: i32 = @intCast(size[1]);
            const offset: i32 = @intCast(slot * slot_bytes);
            self.buffers[slot] = wayland.create(self.pool, wayland.shm_pool_create_buffer, &wayland.wl_buffer_interface, 1, .{ wayland.no_id, offset, width, height, width * 4, @as(u32, argb8888) });
            const buffer = self.buffers[slot] orelse return error.NoBuffer;
            wayland.addListener(buffer, &buffer_listener, &self.held_by_compositor[slot]);
            self.held_by_compositor[slot] = true;
            attachWholeAndCommit(surface, buffer, scale);
        }
    };
}

fn attachWholeAndCommit(surface: *Proxy, buffer: *Proxy, scale: i32) void {
    if (wayland.wl_proxy_get_version(surface) >= 3) wayland.send(surface, wayland.surface_set_buffer_scale, .{scale});
    const origin: i32 = 0;
    wayland.send(surface, wayland.surface_attach, .{ buffer, origin, origin });
    const everything: i32 = std.math.maxInt(i32);
    wayland.send(surface, wayland.surface_damage, .{ origin, origin, everything, everything });
    wayland.send(surface, wayland.surface_commit, .{});
}

pub fn bufferScaleFor(surface: *Proxy, pixels_per_surface_coordinate: f32, largest: i32) i32 {
    if (wayland.wl_proxy_get_version(surface) < 3) return 1;
    return std.math.clamp(@as(i32, @intFromFloat(@ceil(pixels_per_surface_coordinate))), 1, largest);
}

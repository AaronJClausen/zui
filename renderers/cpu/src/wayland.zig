const std = @import("std");
const library = @import("library.zig");
const shared_memory = @import("shared_memory.zig");
const PixelLayout = @import("pixel_layout.zig").PixelLayout;
const PresentedPixels = @import("pixel_layout.zig").PresentedPixels;

pub const Proxy = opaque {};
const EventQueue = opaque {};

pub const Interface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?*const anyopaque,
    event_count: c_int,
    events: ?*const anyopaque,
};

pub const Client = struct {
    wl_display_create_queue: *const fn (display: *Proxy) callconv(.c) ?*EventQueue,
    wl_event_queue_destroy: *const fn (queue: *EventQueue) callconv(.c) void,
    wl_display_prepare_read_queue: *const fn (display: *Proxy, queue: *EventQueue) callconv(.c) c_int,
    wl_display_dispatch_queue_pending: *const fn (display: *Proxy, queue: *EventQueue) callconv(.c) c_int,
    wl_display_read_events: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_cancel_read: *const fn (display: *Proxy) callconv(.c) void,
    wl_display_flush: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_get_fd: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_display_get_error: *const fn (display: *Proxy) callconv(.c) c_int,
    wl_proxy_create_wrapper: *const fn (proxy: *Proxy) callconv(.c) ?*Proxy,
    wl_proxy_wrapper_destroy: *const fn (wrapper: *Proxy) callconv(.c) void,
    wl_proxy_set_queue: *const fn (proxy: *Proxy, queue: ?*EventQueue) callconv(.c) void,
    wl_proxy_marshal_flags: *const fn (proxy: *Proxy, opcode: u32, interface: ?*const Interface, version: u32, flags: u32, ...) callconv(.c) ?*Proxy,
    wl_proxy_add_listener: *const fn (proxy: *Proxy, implementation: *const anyopaque, data: ?*anyopaque) callconv(.c) c_int,
    wl_proxy_destroy: *const fn (proxy: *Proxy) callconv(.c) void,
    wl_proxy_get_version: *const fn (proxy: *Proxy) callconv(.c) u32,
    wl_registry_interface: *const Interface,
    wl_callback_interface: *const Interface,
    wl_shm_interface: *const Interface,
    wl_shm_pool_interface: *const Interface,
    wl_buffer_interface: *const Interface,
};

pub const RegistryListener = extern struct {
    global: *const fn (data: ?*anyopaque, registry: *Proxy, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void,
    global_remove: *const fn (data: ?*anyopaque, registry: *Proxy, name: u32) callconv(.c) void,
};
pub const CallbackListener = extern struct {
    done: *const fn (data: ?*anyopaque, callback: *Proxy, serial: u32) callconv(.c) void,
};

/// The host's process has it loaded already, so its proxies are the ones
/// this library makes requests on.
pub const ClientLibrary = library.SharedLibrary(Client);
pub const client_library_name = "libwayland-client.so.0";

pub const display_sync = 0;
pub const display_get_registry = 1;
pub const registry_bind = 0;
const shm_create_pool = 0;
const shm_pool_create_buffer = 0;
const shm_pool_destroy = 1;
const buffer_destroy = 0;
const surface_attach = 1;
const surface_damage = 2;
const surface_commit = 6;
const surface_damage_buffer = 9;
pub const marshal_flag_destroy = 1;
const argb8888 = 0;
const xrgb8888 = 1;

pub const answer_timeout_milliseconds = 5000;
pub const release_timeout_milliseconds = 100;

/// A `wl_shm` pool of `buffer_count` buffers of the largest size, on an
/// event queue of its own so the host's queue is never dispatched. It keeps
/// pointers into itself, so it is initialized where it stays.
pub const Window = struct {
    client: *const Client,
    display: *Proxy,
    surface: *Proxy,
    queue: *EventQueue,
    display_on_queue: *Proxy,
    registry: *Proxy,
    shm: *Proxy,
    pool: *Proxy,
    memory: shared_memory.SharedMemory,
    buffer_bytes: usize,
    transparent: bool,
    buffers: [buffer_count]Buffer = @splat(.{}),
    last_presented: ?usize = null,
    shm_name: ?u32 = null,

    pub const buffer_count = 2;

    const Buffer = struct {
        proxy: ?*Proxy = null,
        size: [2]u32 = .{ 0, 0 },
        held_by_compositor: bool = false,
    };

    const BufferListener = extern struct {
        release: *const fn (data: ?*anyopaque, buffer: *Proxy) callconv(.c) void,
    };

    fn onGlobal(data: ?*anyopaque, _: *Proxy, name: u32, interface: [*:0]const u8, _: u32) callconv(.c) void {
        const shm_name: *?u32 = @ptrCast(@alignCast(data.?));
        if (std.mem.eql(u8, std.mem.span(interface), "wl_shm")) shm_name.* = name;
    }
    fn onGlobalRemove(_: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {}
    fn onDone(data: ?*anyopaque, _: *Proxy, _: u32) callconv(.c) void {
        const done: *bool = @ptrCast(@alignCast(data.?));
        done.* = true;
    }
    fn onRelease(data: ?*anyopaque, _: *Proxy) callconv(.c) void {
        const buffer: *Buffer = @ptrCast(@alignCast(data.?));
        buffer.held_by_compositor = false;
    }
    const registry_listener: RegistryListener = .{ .global = onGlobal, .global_remove = onGlobalRemove };
    const callback_listener: CallbackListener = .{ .done = onDone };
    const buffer_listener: BufferListener = .{ .release = onRelease };

    pub fn init(window: *Window, client: *const Client, display: *Proxy, surface: *Proxy, transparent: bool, largest_size: [2]u32) !void {
        const queue = client.wl_display_create_queue(display) orelse return error.WaylandRequestFailed;
        errdefer client.wl_event_queue_destroy(queue);
        const display_on_queue = client.wl_proxy_create_wrapper(display) orelse return error.WaylandRequestFailed;
        errdefer client.wl_proxy_wrapper_destroy(display_on_queue);
        client.wl_proxy_set_queue(display_on_queue, queue);
        const registry = client.wl_proxy_marshal_flags(display_on_queue, display_get_registry, client.wl_registry_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        errdefer client.wl_proxy_destroy(registry);
        window.* = .{ .client = client, .display = display, .surface = surface, .queue = queue, .display_on_queue = display_on_queue, .registry = registry, .shm = undefined, .pool = undefined, .memory = undefined, .buffer_bytes = 0, .transparent = transparent };
        _ = client.wl_proxy_add_listener(registry, &registry_listener, &window.shm_name);
        try window.roundtrip();
        const name = window.shm_name orelse return error.NoSharedMemoryGlobal;
        const shm = client.wl_proxy_marshal_flags(registry, registry_bind, client.wl_shm_interface, 1, 0, name, client.wl_shm_interface.name, @as(u32, 1), @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        errdefer client.wl_proxy_destroy(shm);
        const buffer_bytes = @as(usize, largest_size[0]) * largest_size[1] * 4;
        var memory: shared_memory.SharedMemory = try .map("zui-cpu-renderer", buffer_count * buffer_bytes);
        errdefer memory.unmap();
        const pool = client.wl_proxy_marshal_flags(shm, shm_create_pool, client.wl_shm_pool_interface, 1, 0, @as(?*anyopaque, null), memory.descriptor, @as(i32, @intCast(buffer_count * buffer_bytes))) orelse return error.WaylandRequestFailed;
        window.shm = shm;
        window.pool = pool;
        window.memory = memory;
        window.buffer_bytes = buffer_bytes;
        _ = client.wl_display_flush(display);
    }

    pub fn deinit(window: *Window) void {
        const client = window.client;
        for (&window.buffers) |*buffer| if (buffer.proxy) |proxy| destroyProxy(client, proxy, buffer_destroy);
        destroyProxy(client, window.pool, shm_pool_destroy);
        client.wl_proxy_destroy(window.shm);
        client.wl_proxy_destroy(window.registry);
        client.wl_proxy_wrapper_destroy(window.display_on_queue);
        _ = client.wl_display_flush(window.display);
        client.wl_event_queue_destroy(window.queue);
        window.memory.unmap();
    }

    fn destroyProxy(client: *const Client, proxy: *Proxy, destructor: u32) void {
        _ = client.wl_proxy_marshal_flags(proxy, destructor, null, client.wl_proxy_get_version(proxy), marshal_flag_destroy);
    }

    /// `error.EveryBufferHeld` when the compositor holds every buffer past
    /// `release_timeout_milliseconds`.
    pub fn present(window: *Window, texels: []const [4]u8, size: [2]u32) error{ SurfaceLost, EveryBufferHeld, PresentFailed }!void {
        const client = window.client;
        if (client.wl_display_get_error(window.display) != 0) return error.SurfaceLost;
        const index = try window.freeBuffer();
        const buffer = &window.buffers[index];
        const stride = @as(usize, size[0]) * 4;
        layout.encodeRows(texels, size, window.memory.bytes[index * window.buffer_bytes ..][0 .. stride * size[1]], stride);
        if (buffer.proxy == null or !std.mem.eql(u32, &buffer.size, &size)) {
            if (buffer.proxy) |stale| destroyProxy(client, stale, buffer_destroy);
            buffer.proxy = null;
            const format: u32 = if (window.transparent) argb8888 else xrgb8888;
            const made = client.wl_proxy_marshal_flags(window.pool, shm_pool_create_buffer, client.wl_buffer_interface, 1, 0, @as(?*anyopaque, null), @as(i32, @intCast(index * window.buffer_bytes)), @as(i32, @intCast(size[0])), @as(i32, @intCast(size[1])), @as(i32, @intCast(stride)), format) orelse return error.PresentFailed;
            _ = client.wl_proxy_add_listener(made, &buffer_listener, buffer);
            buffer.proxy = made;
            buffer.size = size;
        }
        const origin: i32 = 0;
        const everything: i32 = std.math.maxInt(i32);
        _ = client.wl_proxy_marshal_flags(window.surface, surface_attach, null, client.wl_proxy_get_version(window.surface), 0, buffer.proxy.?, origin, origin);
        const damage: u32 = if (client.wl_proxy_get_version(window.surface) >= 4) surface_damage_buffer else surface_damage;
        _ = client.wl_proxy_marshal_flags(window.surface, damage, null, client.wl_proxy_get_version(window.surface), 0, origin, origin, everything, everything);
        _ = client.wl_proxy_marshal_flags(window.surface, surface_commit, null, client.wl_proxy_get_version(window.surface), 0);
        buffer.held_by_compositor = true;
        window.last_presented = index;
        _ = client.wl_display_flush(window.display);
    }

    pub const layout: PixelLayout = .blue_first;

    pub fn presented(window: *const Window) ?PresentedPixels {
        const index = window.last_presented orelse return null;
        const size = window.buffers[index].size;
        const stride = @as(usize, size[0]) * 4;
        return .{ .bytes = window.memory.bytes[index * window.buffer_bytes ..][0 .. stride * size[1]], .size = size, .stride = stride, .layout = layout, .through = .wayland_shared_memory };
    }

    fn freeBuffer(window: *Window) error{ SurfaceLost, EveryBufferHeld }!usize {
        const deadline: shared_memory.Deadline = .after(release_timeout_milliseconds);
        while (true) {
            if (window.client.wl_display_dispatch_queue_pending(window.display, window.queue) < 0) return error.SurfaceLost;
            for (window.buffers, 0..) |buffer, index| if (!buffer.held_by_compositor) return index;
            if (deadline.passed()) return error.EveryBufferHeld;
            window.readEvents(deadline) catch |err| switch (err) {
                error.ConnectionLost => return error.SurfaceLost,
            };
        }
    }

    fn readEvents(window: *Window, deadline: shared_memory.Deadline) error{ConnectionLost}!void {
        const client = window.client;
        while (client.wl_display_prepare_read_queue(window.display, window.queue) != 0) {
            if (client.wl_display_dispatch_queue_pending(window.display, window.queue) < 0) return error.ConnectionLost;
        }
        _ = client.wl_display_flush(window.display);
        if (!shared_memory.waitReadable(client.wl_display_get_fd(window.display), deadline.remainingMilliseconds(10))) {
            client.wl_display_cancel_read(window.display);
            return;
        }
        if (client.wl_display_read_events(window.display) < 0) return error.ConnectionLost;
    }

    fn roundtrip(window: *Window) !void {
        const client = window.client;
        const callback = client.wl_proxy_marshal_flags(window.display_on_queue, display_sync, client.wl_callback_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        defer client.wl_proxy_destroy(callback);
        var done = false;
        _ = client.wl_proxy_add_listener(callback, &callback_listener, &done);
        const deadline: shared_memory.Deadline = .after(answer_timeout_milliseconds);
        while (true) {
            if (client.wl_display_dispatch_queue_pending(window.display, window.queue) < 0) return error.WaylandConnectionLost;
            if (done) return;
            if (deadline.passed()) return error.CompositorDidNotAnswer;
            window.readEvents(deadline) catch return error.WaylandConnectionLost;
        }
    }
};

const std = @import("std");
const zui = @import("zui");

/// How long the compositor or X server has to answer before the harness
/// gives up on it.
const answer_timeout_milliseconds = 5000;

pub const Backend = enum { wayland, x11 };

/// Wayland, or X11 where `ZUI_HOST_BACKEND=x11`, as the native host
/// chooses.
pub fn chosenBackend() Backend {
    const named = std.c.getenv("ZUI_HOST_BACKEND") orelse return .wayland;
    return if (std.mem.eql(u8, std.mem.span(named), "x11")) .x11 else .wayland;
}

/// A connection to the display server and windows no one sees on it: Wayland
/// surfaces with no role, or X11 windows never mapped, through the client
/// libraries opened at run time, so the harness links nothing either.
pub const Display = union(Backend) {
    wayland: WaylandDisplay,
    x11: X11Display,

    /// Null where there is no display server, having said why.
    pub fn open() !?Display {
        return switch (chosenBackend()) {
            .wayland => .{ .wayland = try WaylandDisplay.open() orelse return null },
            .x11 => .{ .x11 = try X11Display.open() orelse return null },
        };
    }

    pub fn close(display: *Display) void {
        switch (display.*) {
            inline else => |*opened| opened.close(),
        }
    }

    pub fn openWindow(display: *Display, size: [2]u32) !Window {
        return switch (display.*) {
            .wayland => |*wayland| .{ .wayland = .{ .display = wayland, .surface = try wayland.createSurface() } },
            .x11 => |*x11| .{ .x11 = .{ .display = x11, .window = x11.createWindow(size) } },
        };
    }
};

pub const Window = union(Backend) {
    wayland: struct { display: *WaylandDisplay, surface: *WaylandProxy, destroyed: bool = false },
    x11: struct { display: *X11Display, window: c_ulong, destroyed: bool = false },

    pub fn native(window: *const Window, transparent: bool) zui.Surface.NativeWindow {
        return switch (window.*) {
            .wayland => |wayland| .{ .wayland = .{ .display = wayland.display.display, .surface = wayland.surface, .transparent = transparent } },
            .x11 => |x11| .{ .x11 = .{ .display = x11.display.display, .window = x11.window, .transparent = transparent } },
        };
    }

    /// A Wayland surface's size is the buffer's attached to it, so only an
    /// X11 window is resized.
    pub fn resize(window: *const Window, size: [2]u32) void {
        switch (window.*) {
            .wayland => {},
            .x11 => |x11| {
                _ = x11.display.xlib.XResizeWindow(x11.display.display, x11.window, size[0], size[1]);
                _ = x11.display.xlib.XSync(x11.display.display, 0);
            },
        }
    }

    /// Whether the renderer can see the window gone: an X11 window can be
    /// destroyed under it, a Wayland surface only once its host detached it.
    pub fn canBeDestroyedUnderRenderer(window: *const Window) bool {
        return window.* == .x11;
    }

    pub fn destroy(window: *Window) void {
        switch (window.*) {
            .wayland => |*wayland| if (!wayland.destroyed) {
                wayland.display.destroySurface(wayland.surface);
                wayland.destroyed = true;
            },
            .x11 => |*x11| if (!x11.destroyed) {
                _ = x11.display.xlib.XDestroyWindow(x11.display.display, x11.window);
                _ = x11.display.xlib.XSync(x11.display.display, 0);
                x11.destroyed = true;
            },
        }
    }
};

pub const WaylandProxy = opaque {};

const WaylandInterface = extern struct {
    name: [*:0]const u8,
    version: c_int,
    method_count: c_int,
    methods: ?*const anyopaque,
    event_count: c_int,
    events: ?*const anyopaque,
};

/// libwayland-client's, each field the function or interface of its name.
const WaylandClient = struct {
    wl_display_connect: *const fn (name: ?[*:0]const u8) callconv(.c) ?*WaylandProxy,
    wl_display_disconnect: *const fn (display: *WaylandProxy) callconv(.c) void,
    wl_display_get_fd: *const fn (display: *WaylandProxy) callconv(.c) c_int,
    wl_display_flush: *const fn (display: *WaylandProxy) callconv(.c) c_int,
    wl_display_prepare_read: *const fn (display: *WaylandProxy) callconv(.c) c_int,
    wl_display_read_events: *const fn (display: *WaylandProxy) callconv(.c) c_int,
    wl_display_cancel_read: *const fn (display: *WaylandProxy) callconv(.c) void,
    wl_display_dispatch_pending: *const fn (display: *WaylandProxy) callconv(.c) c_int,
    wl_proxy_marshal_flags: *const fn (proxy: *WaylandProxy, opcode: u32, interface: ?*const WaylandInterface, version: u32, flags: u32, ...) callconv(.c) ?*WaylandProxy,
    wl_proxy_add_listener: *const fn (proxy: *WaylandProxy, implementation: *const anyopaque, data: ?*anyopaque) callconv(.c) c_int,
    wl_proxy_destroy: *const fn (proxy: *WaylandProxy) callconv(.c) void,
    wl_registry_interface: *const WaylandInterface,
    wl_compositor_interface: *const WaylandInterface,
    wl_surface_interface: *const WaylandInterface,
    wl_callback_interface: *const WaylandInterface,
};

const display_sync = 0;
const display_get_registry = 1;
const registry_bind = 0;
const compositor_create_surface = 0;
const surface_destroy = 0;
const marshal_flag_destroy = 1;

pub const WaylandDisplay = struct {
    library: std.DynLib,
    client: WaylandClient,
    display: *WaylandProxy,
    registry: *WaylandProxy,
    compositor: *WaylandProxy,
    compositor_version: u32,

    const RegistryListener = extern struct {
        global: *const fn (data: ?*anyopaque, registry: *WaylandProxy, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void,
        global_remove: *const fn (data: ?*anyopaque, registry: *WaylandProxy, name: u32) callconv(.c) void,
    };
    const CallbackListener = extern struct {
        done: *const fn (data: ?*anyopaque, callback: *WaylandProxy, serial: u32) callconv(.c) void,
    };

    fn onGlobal(data: ?*anyopaque, _: *WaylandProxy, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void {
        const compositor: *?[2]u32 = @ptrCast(@alignCast(data.?));
        if (std.mem.eql(u8, std.mem.span(interface), "wl_compositor")) compositor.* = .{ name, version };
    }
    fn onGlobalRemove(_: ?*anyopaque, _: *WaylandProxy, _: u32) callconv(.c) void {}
    fn onDone(data: ?*anyopaque, _: *WaylandProxy, _: u32) callconv(.c) void {
        const done: *bool = @ptrCast(@alignCast(data.?));
        done.* = true;
    }
    const registry_listener: RegistryListener = .{ .global = onGlobal, .global_remove = onGlobalRemove };
    const callback_listener: CallbackListener = .{ .done = onDone };

    fn open() !?WaylandDisplay {
        if (std.c.getenv("WAYLAND_DISPLAY") == null) {
            std.debug.print("skipped, as WAYLAND_DISPLAY names no compositor\n", .{});
            return null;
        }
        var library = std.DynLib.openZ("libwayland-client.so.0") catch {
            std.debug.print("skipped, as libwayland-client.so.0 does not load\n", .{});
            return null;
        };
        errdefer library.close();
        var client: WaylandClient = undefined;
        inline for (@typeInfo(WaylandClient).@"struct".fields) |field| {
            @field(client, field.name) = library.lookup(field.type, field.name) orelse {
                std.debug.print("libwayland-client.so.0 has no {s}\n", .{field.name});
                return error.WaylandClientIncomplete;
            };
        }
        const display = client.wl_display_connect(null) orelse {
            std.debug.print("skipped, as no Wayland compositor accepts a connection\n", .{});
            library.close();
            return null;
        };
        errdefer client.wl_display_disconnect(display);
        const registry = client.wl_proxy_marshal_flags(display, display_get_registry, client.wl_registry_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        var compositor_global: ?[2]u32 = null;
        _ = client.wl_proxy_add_listener(registry, &registry_listener, &compositor_global);
        try roundtrip(&client, display);
        const global = compositor_global orelse return error.NoWaylandCompositorGlobal;
        const version: u32 = @min(global[1], 4);
        const compositor = client.wl_proxy_marshal_flags(registry, registry_bind, client.wl_compositor_interface, version, 0, global[0], client.wl_compositor_interface.name, version, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        return .{ .library = library, .client = client, .display = display, .registry = registry, .compositor = compositor, .compositor_version = version };
    }

    fn createSurface(display: *WaylandDisplay) !*WaylandProxy {
        const client = &display.client;
        const surface = client.wl_proxy_marshal_flags(display.compositor, compositor_create_surface, client.wl_surface_interface, display.compositor_version, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        try roundtrip(client, display.display);
        return surface;
    }

    fn destroySurface(display: *WaylandDisplay, surface: *WaylandProxy) void {
        _ = display.client.wl_proxy_marshal_flags(surface, surface_destroy, null, 1, marshal_flag_destroy);
        _ = display.client.wl_display_flush(display.display);
    }

    /// Waits for the compositor to answer every request sent, at most
    /// `answer_timeout_milliseconds`.
    fn roundtrip(client: *const WaylandClient, display: *WaylandProxy) !void {
        const callback = client.wl_proxy_marshal_flags(display, display_sync, client.wl_callback_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        defer client.wl_proxy_destroy(callback);
        var done = false;
        _ = client.wl_proxy_add_listener(callback, &callback_listener, &done);
        var waited_milliseconds: i64 = 0;
        while (!done) {
            if (client.wl_display_dispatch_pending(display) < 0) return error.WaylandConnectionLost;
            if (done) break;
            while (client.wl_display_prepare_read(display) != 0) {
                if (client.wl_display_dispatch_pending(display) < 0) return error.WaylandConnectionLost;
            }
            _ = client.wl_display_flush(display);
            var descriptors = [_]std.posix.pollfd{.{ .fd = client.wl_display_get_fd(display), .events = std.posix.POLL.IN, .revents = 0 }};
            const step_milliseconds = 100;
            const ready = std.posix.poll(&descriptors, step_milliseconds) catch 0;
            if (ready == 0) {
                client.wl_display_cancel_read(display);
                waited_milliseconds += step_milliseconds;
                if (waited_milliseconds >= answer_timeout_milliseconds) return error.CompositorDidNotAnswer;
                continue;
            }
            if (client.wl_display_read_events(display) < 0) return error.WaylandConnectionLost;
        }
    }

    fn close(display: *WaylandDisplay) void {
        const client = &display.client;
        client.wl_proxy_destroy(display.compositor);
        client.wl_proxy_destroy(display.registry);
        client.wl_display_disconnect(display.display);
        display.library.close();
    }
};

/// libX11's, each field the function of its name.
const Xlib = struct {
    XOpenDisplay: *const fn (name: ?[*:0]const u8) callconv(.c) ?*anyopaque,
    XCloseDisplay: *const fn (display: *anyopaque) callconv(.c) c_int,
    XDefaultScreen: *const fn (display: *anyopaque) callconv(.c) c_int,
    XRootWindow: *const fn (display: *anyopaque, screen: c_int) callconv(.c) c_ulong,
    XCreateSimpleWindow: *const fn (display: *anyopaque, parent: c_ulong, x: c_int, y: c_int, width: c_uint, height: c_uint, border_width: c_uint, border: c_ulong, background: c_ulong) callconv(.c) c_ulong,
    XResizeWindow: *const fn (display: *anyopaque, window: c_ulong, width: c_uint, height: c_uint) callconv(.c) c_int,
    XDestroyWindow: *const fn (display: *anyopaque, window: c_ulong) callconv(.c) c_int,
    XSync: *const fn (display: *anyopaque, discard: c_int) callconv(.c) c_int,
};

pub const X11Display = struct {
    library: std.DynLib,
    xlib: Xlib,
    display: *anyopaque,

    fn open() !?X11Display {
        if (std.c.getenv("DISPLAY") == null) {
            std.debug.print("skipped, as DISPLAY names no X server\n", .{});
            return null;
        }
        var library = std.DynLib.openZ("libX11.so.6") catch {
            std.debug.print("skipped, as libX11.so.6 does not load\n", .{});
            return null;
        };
        errdefer library.close();
        var xlib: Xlib = undefined;
        inline for (@typeInfo(Xlib).@"struct".fields) |field| {
            @field(xlib, field.name) = library.lookup(field.type, field.name) orelse {
                std.debug.print("libX11.so.6 has no {s}\n", .{field.name});
                return error.XlibIncomplete;
            };
        }
        const display = xlib.XOpenDisplay(null) orelse {
            std.debug.print("skipped, as no X server accepts a connection\n", .{});
            library.close();
            return null;
        };
        return .{ .library = library, .xlib = xlib, .display = display };
    }

    fn createWindow(display: *X11Display, size: [2]u32) c_ulong {
        const xlib = &display.xlib;
        const root = xlib.XRootWindow(display.display, xlib.XDefaultScreen(display.display));
        const window = xlib.XCreateSimpleWindow(display.display, root, 0, 0, size[0], size[1], 0, 0, 0);
        _ = xlib.XSync(display.display, 0);
        return window;
    }

    fn close(display: *X11Display) void {
        _ = display.xlib.XCloseDisplay(display.display);
        display.library.close();
    }
};

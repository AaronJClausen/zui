const std = @import("std");
const zui = @import("zui");

const is_windows = @import("builtin").os.tag == .windows;

/// How long the compositor or X server has to answer before a test gives
/// up on it.
const answer_timeout_milliseconds = 5000;

/// Where a test's windows are made, none of them ever shown: Win32 on
/// Windows; elsewhere Wayland, or X11 where `ZUI_HOST_BACKEND=x11`, as the
/// native host chooses, through the client libraries opened at run time,
/// so the tests link nothing for them.
pub const Display = union(enum) {
    win32: Win32Display,
    wayland: WaylandDisplay,
    x11: X11Display,

    /// Skips the test, saying why, where no display server is reachable.
    pub fn open() !Display {
        if (is_windows) return .{ .win32 = .open() };
        const named = std.c.getenv("ZUI_HOST_BACKEND");
        if (named != null and std.mem.eql(u8, std.mem.span(named.?), "x11")) {
            return .{ .x11 = try X11Display.open() orelse return error.SkipZigTest };
        }
        return .{ .wayland = try WaylandDisplay.open() orelse return error.SkipZigTest };
    }

    pub fn close(display: *Display) void {
        switch (display.*) {
            inline else => |*opened| opened.close(),
        }
    }

    /// A window of `size`; a Wayland surface takes its size from the
    /// swapchain made for it instead.
    pub fn openWindow(display: *Display, size: [2]u32) !Window {
        const handle: Window.Handle = switch (display.*) {
            .win32 => |*win32| .{ .win32 = try win32.openWindow(size) },
            .wayland => |*wayland| .{ .wayland = try wayland.openSurface() },
            .x11 => |*x11| .{ .x11 = x11.openWindow(size) },
        };
        return .{ .display = display, .handle = handle };
    }
};

pub const Window = struct {
    display: *Display,
    handle: ?Handle,

    const Handle = union(enum) {
        win32: *anyopaque,
        wayland: *WaylandProxy,
        x11: c_ulong,
    };

    /// The window as a host hands it to the renderer, as window `id`.
    pub fn surface(window: *const Window, id: zui.WindowId, size: [2]u32, format: zui.OutputFormat) zui.Surface {
        const native_window: zui.Surface.NativeWindow = switch (window.handle.?) {
            .win32 => |hwnd| .{ .win32 = .{ .hwnd = hwnd } },
            .wayland => |wayland_surface| .{ .wayland = .{ .display = window.display.wayland.display, .surface = wayland_surface } },
            .x11 => |x11_window| .{ .x11 = .{ .display = window.display.x11.display, .window = x11_window } },
        };
        return .{ .window = id, .pixel_size = size, .scale = 1, .format = format, .path = .{ .native_window = native_window } };
    }

    /// The window's size changed, as its user would drag it. A Wayland
    /// surface is sized by the buffers attached to it, which the renderer
    /// resizes.
    pub fn resize(window: *const Window, size: [2]u32) !void {
        switch (window.handle.?) {
            .win32 => |hwnd| try Win32Display.resize(hwnd, size),
            .wayland => {},
            .x11 => |x11_window| window.display.x11.resize(x11_window, size),
        }
    }

    pub fn close(window: *Window) void {
        const handle = window.handle orelse return;
        switch (handle) {
            .win32 => |hwnd| Win32Display.destroy(hwnd),
            .wayland => |wayland_surface| window.display.wayland.destroySurface(wayland_surface),
            .x11 => |x11_window| window.display.x11.destroy(x11_window),
        }
        window.handle = null;
    }
};

/// Windows of a class of its own, never shown, which DirectComposition
/// composes all the same.
const Win32Display = struct {
    instance: ?*anyopaque,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_gpu_renderer_conformance");
    const popup_style = 0x80000000;

    fn open() Win32Display {
        if (!is_windows) unreachable;
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        _ = user32.RegisterClassExW(&class);
        return .{ .instance = instance };
    }

    fn close(display: *Win32Display) void {
        if (!is_windows) unreachable;
        _ = user32.UnregisterClassW(class_name, display.instance);
    }

    fn openWindow(display: *Win32Display, size: [2]u32) !*anyopaque {
        if (!is_windows) unreachable;
        return user32.CreateWindowExW(0, class_name, class_name, popup_style, 0, 0, @intCast(size[0]), @intCast(size[1]), null, null, display.instance, null) orelse error.WindowNotMade;
    }

    fn resize(hwnd: *anyopaque, size: [2]u32) !void {
        if (!is_windows) unreachable;
        const no_move_no_z_order_no_activate = 0x2 | 0x4 | 0x10;
        if (user32.SetWindowPos(hwnd, null, 0, 0, @intCast(size[0]), @intCast(size[1]), no_move_no_z_order_no_activate) == 0) return error.WindowNotResized;
    }

    fn destroy(hwnd: *anyopaque) void {
        if (!is_windows) unreachable;
        _ = user32.DestroyWindow(hwnd);
    }
};

const user32 = if (is_windows) struct {
    const WindowProcedure = *const fn (window: *anyopaque, message: u32, w_param: usize, l_param: isize) callconv(.winapi) isize;

    const WindowClass = extern struct {
        cbSize: u32 = @sizeOf(WindowClass),
        style: u32 = 0,
        lpfnWndProc: WindowProcedure,
        cbClsExtra: i32 = 0,
        cbWndExtra: i32 = 0,
        hInstance: ?*anyopaque,
        hIcon: ?*anyopaque = null,
        hCursor: ?*anyopaque = null,
        hbrBackground: ?*anyopaque = null,
        lpszMenuName: ?[*:0]const u16 = null,
        lpszClassName: [*:0]const u16,
        hIconSm: ?*anyopaque = null,
    };

    extern "kernel32" fn GetModuleHandleW(name: ?[*:0]const u16) callconv(.winapi) ?*anyopaque;
    extern "user32" fn RegisterClassExW(class: *const WindowClass) callconv(.winapi) u16;
    extern "user32" fn UnregisterClassW(name: [*:0]const u16, instance: ?*anyopaque) callconv(.winapi) i32;
    extern "user32" fn CreateWindowExW(extended_style: u32, class: [*:0]const u16, title: [*:0]const u16, style: u32, x: i32, y: i32, width: i32, height: i32, parent: ?*anyopaque, menu: ?*anyopaque, instance: ?*anyopaque, parameter: ?*anyopaque) callconv(.winapi) ?*anyopaque;
    extern "user32" fn DestroyWindow(window: *anyopaque) callconv(.winapi) i32;
    extern "user32" fn DefWindowProcW(window: *anyopaque, message: u32, w_param: usize, l_param: isize) callconv(.winapi) isize;
    extern "user32" fn SetWindowPos(window: *anyopaque, insert_after: ?*anyopaque, x: i32, y: i32, width: i32, height: i32, flags: u32) callconv(.winapi) i32;
} else struct {};

const WaylandProxy = opaque {};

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

/// Surfaces with no role, which the compositor never shows.
const WaylandDisplay = struct {
    library: std.DynLib,
    client: WaylandClient,
    display: *WaylandProxy,
    registry: *WaylandProxy,
    compositor: *WaylandProxy,

    const RegistryListener = extern struct {
        global: *const fn (data: ?*anyopaque, registry: *WaylandProxy, name: u32, interface: [*:0]const u8, version: u32) callconv(.c) void,
        global_remove: *const fn (data: ?*anyopaque, registry: *WaylandProxy, name: u32) callconv(.c) void,
    };

    const CallbackListener = extern struct {
        done: *const fn (data: ?*anyopaque, callback: *WaylandProxy, serial: u32) callconv(.c) void,
    };

    fn onGlobal(data: ?*anyopaque, _: *WaylandProxy, name: u32, interface: [*:0]const u8, _: u32) callconv(.c) void {
        const compositor_name: *?u32 = @ptrCast(@alignCast(data.?));
        if (std.mem.eql(u8, std.mem.span(interface), "wl_compositor")) compositor_name.* = name;
    }

    fn onGlobalRemove(_: ?*anyopaque, _: *WaylandProxy, _: u32) callconv(.c) void {}

    fn onDone(data: ?*anyopaque, _: *WaylandProxy, _: u32) callconv(.c) void {
        const done: *bool = @ptrCast(@alignCast(data.?));
        done.* = true;
    }

    const registry_listener: RegistryListener = .{ .global = onGlobal, .global_remove = onGlobalRemove };
    const callback_listener: CallbackListener = .{ .done = onDone };

    /// Null where no compositor answers.
    fn open() !?WaylandDisplay {
        if (is_windows) unreachable;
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
        var compositor_name: ?u32 = null;
        _ = client.wl_proxy_add_listener(registry, &registry_listener, &compositor_name);
        try roundtrip(&client, display);
        const name = compositor_name orelse return error.NoWaylandCompositorGlobal;
        const compositor = client.wl_proxy_marshal_flags(registry, registry_bind, client.wl_compositor_interface, 1, 0, name, client.wl_compositor_interface.name, @as(u32, 1), @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        return .{ .library = library, .client = client, .display = display, .registry = registry, .compositor = compositor };
    }

    fn openSurface(wayland: *WaylandDisplay) !*WaylandProxy {
        const client = &wayland.client;
        const surface = client.wl_proxy_marshal_flags(wayland.compositor, compositor_create_surface, client.wl_surface_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        try roundtrip(client, wayland.display);
        return surface;
    }

    fn destroySurface(wayland: *WaylandDisplay, surface: *WaylandProxy) void {
        _ = wayland.client.wl_proxy_marshal_flags(surface, surface_destroy, null, 1, marshal_flag_destroy);
        _ = wayland.client.wl_display_flush(wayland.display);
    }

    /// Waits for the compositor to answer every request sent, at most
    /// `answer_timeout_milliseconds`.
    fn roundtrip(client: *const WaylandClient, display: *WaylandProxy) !void {
        if (is_windows) unreachable;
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

    fn close(wayland: *WaylandDisplay) void {
        if (is_windows) unreachable;
        const client = &wayland.client;
        client.wl_proxy_destroy(wayland.compositor);
        client.wl_proxy_destroy(wayland.registry);
        client.wl_display_disconnect(wayland.display);
        wayland.library.close();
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

/// Windows never mapped.
const X11Display = struct {
    library: std.DynLib,
    xlib: Xlib,
    display: *anyopaque,

    /// Null where no X server takes a connection.
    fn open() !?X11Display {
        if (is_windows) unreachable;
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

    fn openWindow(x11: *X11Display, size: [2]u32) c_ulong {
        const root = x11.xlib.XRootWindow(x11.display, x11.xlib.XDefaultScreen(x11.display));
        const window = x11.xlib.XCreateSimpleWindow(x11.display, root, 0, 0, size[0], size[1], 0, 0, 0);
        _ = x11.xlib.XSync(x11.display, 0);
        return window;
    }

    fn resize(x11: *X11Display, window: c_ulong, size: [2]u32) void {
        _ = x11.xlib.XResizeWindow(x11.display, window, size[0], size[1]);
        _ = x11.xlib.XSync(x11.display, 0);
    }

    fn destroy(x11: *X11Display, window: c_ulong) void {
        _ = x11.xlib.XDestroyWindow(x11.display, window);
        _ = x11.xlib.XSync(x11.display, 0);
    }

    fn close(x11: *X11Display) void {
        if (is_windows) unreachable;
        _ = x11.xlib.XCloseDisplay(x11.display);
        x11.library.close();
    }
};

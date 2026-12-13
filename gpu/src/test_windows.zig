const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");

const is_windows = builtin.os.tag == .windows;

const answer_timeout_milliseconds = 5000;

/// The display system a test window opens on.
pub const Backend = enum { win32, wayland, x11 };

/// Win32 on Windows; elsewhere Wayland, or X11 where `ZUI_HOST_BACKEND=x11`.
pub fn chosenBackend() Backend {
    if (is_windows) return .win32;
    const named = std.c.getenv("ZUI_HOST_BACKEND") orelse return .wayland;
    return if (std.mem.eql(u8, std.mem.span(named), "x11")) .x11 else .wayland;
}

/// A window no one sees, on the chosen backend: never shown, given no role, or never mapped.
pub const Window = union(Backend) {
    win32: Win32Window,
    wayland: WaylandWindow,
    x11: X11Window,

    /// Opens a window of `pixel_size`, skipping the test where its display system cannot be reached.
    pub fn open(pixel_size: [2]u32) !Window {
        if (is_windows) return .{ .win32 = try Win32Window.open(pixel_size) };
        return switch (chosenBackend()) {
            .win32 => unreachable,
            .wayland => .{ .wayland = try WaylandWindow.open(pixel_size) orelse return error.SkipZigTest },
            .x11 => .{ .x11 = try X11Window.open(pixel_size) orelse return error.SkipZigTest },
        };
    }

    /// The window's surface; a Win32 window's swapchain keeps no alpha, whatever `transparent` asks.
    pub fn surface(window: *const Window, format: zui.OutputFormat, transparent: bool) zui.Surface {
        return switch (window.*) {
            .win32 => |*win32| win32.surface(format),
            .wayland => |*wayland| windowSurface(.{ .wayland = .{ .display = wayland.display, .surface = wayland.surface, .transparent = transparent } }, wayland.pixel_size, format),
            .x11 => |*x11| windowSurface(.{ .x11 = .{ .display = x11.display, .window = x11.window, .transparent = transparent } }, x11.pixel_size, format),
        };
    }

    /// Closes the window and what opened it.
    pub fn close(window: *Window) void {
        switch (window.*) {
            inline else => |*opened| opened.close(),
        }
    }
};

fn windowSurface(native_window: zui.Surface.NativeWindow, pixel_size: [2]u32, format: zui.OutputFormat) zui.Surface {
    return .{ .window = .main, .pixel_size = pixel_size, .scale = 1, .format = format, .path = .{ .native_window = native_window } };
}

/// A Win32 popup window, never shown; DirectComposition composes it all the same.
pub const Win32Window = struct {
    handle: ?*anyopaque,
    instance: ?*anyopaque,
    pixel_size: [2]u32,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_gpu_test_window");
    const popup_style = 0x80000000;

    /// Registers the window's class and makes the window, at `pixel_size`.
    pub fn open(pixel_size: [2]u32) !Win32Window {
        if (!is_windows) unreachable;
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        if (user32.RegisterClassExW(&class) == 0) return error.WindowClassNotRegistered;
        errdefer _ = user32.UnregisterClassW(class_name, instance);
        const handle = user32.CreateWindowExW(0, class_name, class_name, popup_style, 0, 0, @intCast(pixel_size[0]), @intCast(pixel_size[1]), null, null, instance, null) orelse return error.WindowNotMade;
        return .{ .handle = handle, .instance = instance, .pixel_size = pixel_size };
    }

    /// The window's surface, at the size it was opened or last resized to.
    pub fn surface(window: *const Win32Window, format: zui.OutputFormat) zui.Surface {
        return windowSurface(.{ .win32 = .{ .hwnd = window.handle.? } }, window.pixel_size, format);
    }

    /// Resizes the window behind any swapchain's back.
    pub fn resize(window: *Win32Window, size: [2]u32) !void {
        if (!is_windows) unreachable;
        const no_move_no_z_order_no_activate = 0x2 | 0x4 | 0x10;
        if (user32.SetWindowPos(window.handle.?, null, 0, 0, @intCast(size[0]), @intCast(size[1]), no_move_no_z_order_no_activate) == 0) return error.WindowNotResized;
        window.pixel_size = size;
    }

    /// Destroys the window behind any swapchain's back, keeping its class for `close`.
    pub fn destroy(window: *Win32Window) void {
        if (!is_windows) unreachable;
        if (window.handle) |handle| _ = user32.DestroyWindow(handle);
        window.handle = null;
    }

    /// Destroys the window, if it still stands, and unregisters its class.
    pub fn close(window: *Win32Window) void {
        if (!is_windows) unreachable;
        window.destroy();
        _ = user32.UnregisterClassW(class_name, window.instance);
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

/// Each field is looked up in the library by its name.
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

const WaylandWindow = struct {
    library: std.DynLib,
    client: WaylandClient,
    display: *WaylandProxy,
    registry: *WaylandProxy,
    compositor: *WaylandProxy,
    surface: *WaylandProxy,
    pixel_size: [2]u32,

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

    /// Null, after printing why, where no compositor can be reached; one that
    /// does not answer is `error.CompositorDidNotAnswer`.
    fn open(pixel_size: [2]u32) !?WaylandWindow {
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
        const surface = client.wl_proxy_marshal_flags(compositor, compositor_create_surface, client.wl_surface_interface, 1, 0, @as(?*anyopaque, null)) orelse return error.WaylandRequestFailed;
        try roundtrip(&client, display);
        return .{ .library = library, .client = client, .display = display, .registry = registry, .compositor = compositor, .surface = surface, .pixel_size = pixel_size };
    }

    /// Unlike `wl_display_roundtrip`, gives up after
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

    fn close(window: *WaylandWindow) void {
        if (is_windows) unreachable;
        const client = &window.client;
        _ = client.wl_proxy_marshal_flags(window.surface, surface_destroy, null, 1, marshal_flag_destroy);
        client.wl_proxy_destroy(window.compositor);
        client.wl_proxy_destroy(window.registry);
        client.wl_display_disconnect(window.display);
        window.library.close();
    }
};

/// Each field is looked up in the library by its name.
const Xlib = struct {
    XOpenDisplay: *const fn (name: ?[*:0]const u8) callconv(.c) ?*anyopaque,
    XCloseDisplay: *const fn (display: *anyopaque) callconv(.c) c_int,
    XDefaultScreen: *const fn (display: *anyopaque) callconv(.c) c_int,
    XRootWindow: *const fn (display: *anyopaque, screen: c_int) callconv(.c) c_ulong,
    XCreateSimpleWindow: *const fn (display: *anyopaque, parent: c_ulong, x: c_int, y: c_int, width: c_uint, height: c_uint, border_width: c_uint, border: c_ulong, background: c_ulong) callconv(.c) c_ulong,
    XDestroyWindow: *const fn (display: *anyopaque, window: c_ulong) callconv(.c) c_int,
    XSync: *const fn (display: *anyopaque, discard: c_int) callconv(.c) c_int,
};

const X11Window = struct {
    library: std.DynLib,
    xlib: Xlib,
    display: *anyopaque,
    window: c_ulong,
    pixel_size: [2]u32,

    /// Null, after printing why, where no X server can be reached.
    fn open(pixel_size: [2]u32) !?X11Window {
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
        const root = xlib.XRootWindow(display, xlib.XDefaultScreen(display));
        const window = xlib.XCreateSimpleWindow(display, root, 0, 0, pixel_size[0], pixel_size[1], 0, 0, 0);
        _ = xlib.XSync(display, 0);
        return .{ .library = library, .xlib = xlib, .display = display, .window = window, .pixel_size = pixel_size };
    }

    fn close(window: *X11Window) void {
        if (is_windows) unreachable;
        _ = window.xlib.XDestroyWindow(window.display, window.window);
        _ = window.xlib.XCloseDisplay(window.display);
        window.library.close();
    }
};

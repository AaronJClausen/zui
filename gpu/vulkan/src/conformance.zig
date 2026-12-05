const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const Vulkan = @import("zui_gpu_vulkan").Vulkan;
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");

const testing = std.testing;
const is_windows = builtin.os.tag == .windows;

/// How long the compositor or X server has to answer before the harness
/// gives up on it.
const answer_timeout_milliseconds = 5000;

const Backend = enum { win32, wayland, x11 };

/// Win32 on Windows; elsewhere Wayland, or X11 where
/// `ZUI_HOST_BACKEND=x11`, as the native host chooses.
fn chosenBackend() Backend {
    if (is_windows) return .win32;
    const named = std.c.getenv("ZUI_HOST_BACKEND") orelse return .wayland;
    return if (std.mem.eql(u8, std.mem.span(named), "x11")) .x11 else .wayland;
}

/// A window no one sees, of `card_drawing.card_size`: a Win32 window
/// never shown, a Wayland surface with no role, or an X11 window never
/// mapped, the last two through the client libraries opened at run time,
/// so the harness links nothing for them.
const Window = union(Backend) {
    win32: Win32Window,
    wayland: WaylandWindow,
    x11: X11Window,

    /// Skips the test, saying why, where there is no display server.
    fn open() !Window {
        if (is_windows) return .{ .win32 = try Win32Window.open() };
        return switch (chosenBackend()) {
            .win32 => unreachable,
            .wayland => .{ .wayland = try WaylandWindow.open() orelse return error.SkipZigTest },
            .x11 => .{ .x11 = try X11Window.open() orelse return error.SkipZigTest },
        };
    }

    /// A Win32 window's swapchain keeps no alpha, whatever `transparent` asks.
    fn surface(window: *const Window, format: zui.OutputFormat, transparent: bool) zui.Surface {
        return switch (window.*) {
            .win32 => |*win32| windowSurface(.{ .win32 = .{ .hwnd = win32.handle.? } }, format),
            .wayland => |*wayland| windowSurface(.{ .wayland = .{ .display = wayland.display, .surface = wayland.surface, .transparent = transparent } }, format),
            .x11 => |*x11| windowSurface(.{ .x11 = .{ .display = x11.display, .window = x11.window, .transparent = transparent } }, format),
        };
    }

    fn windowSurface(native_window: zui.Surface.NativeWindow, format: zui.OutputFormat) zui.Surface {
        return .{ .window = .main, .pixel_size = card_drawing.card_size, .scale = 1, .format = format, .path = .{ .native_window = native_window } };
    }

    fn close(window: *Window) void {
        switch (window.*) {
            inline else => |*opened| opened.close(),
        }
    }
};

/// A window of a class of its own, never shown.
const Win32Window = struct {
    handle: ?*anyopaque,
    instance: ?*anyopaque,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_gpu_vulkan_conformance");
    const popup_style = 0x80000000;

    fn open() !Win32Window {
        if (!is_windows) unreachable;
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        if (user32.RegisterClassExW(&class) == 0) return error.WindowClassNotRegistered;
        errdefer _ = user32.UnregisterClassW(class_name, instance);
        const size = card_drawing.card_size;
        const handle = user32.CreateWindowExW(0, class_name, class_name, popup_style, 0, 0, @intCast(size[0]), @intCast(size[1]), null, null, instance, null) orelse return error.WindowNotMade;
        return .{ .handle = handle, .instance = instance };
    }

    /// The window's size changed, as its user would drag it.
    fn resize(window: *const Win32Window, size: [2]u32) !void {
        if (!is_windows) unreachable;
        const no_move_no_z_order_no_activate = 0x2 | 0x4 | 0x10;
        if (user32.SetWindowPos(window.handle.?, null, 0, 0, @intCast(size[0]), @intCast(size[1]), no_move_no_z_order_no_activate) == 0) return error.WindowNotResized;
    }

    fn destroy(window: *Win32Window) void {
        if (!is_windows) unreachable;
        if (window.handle) |handle| _ = user32.DestroyWindow(handle);
        window.handle = null;
    }

    fn close(window: *Win32Window) void {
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

const WaylandWindow = struct {
    library: std.DynLib,
    client: WaylandClient,
    display: *WaylandProxy,
    registry: *WaylandProxy,
    compositor: *WaylandProxy,
    surface: *WaylandProxy,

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
    fn open() !?WaylandWindow {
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
        return .{ .library = library, .client = client, .display = display, .registry = registry, .compositor = compositor, .surface = surface };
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

/// libX11's, each field the function of its name.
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

    /// Null where no X server takes a connection.
    fn open() !?X11Window {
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
        const window = xlib.XCreateSimpleWindow(display, root, 0, 0, card_drawing.card_size[0], card_drawing.card_size[1], 0, 0, 0);
        _ = xlib.XSync(display, 0);
        return .{ .library = library, .xlib = xlib, .display = display, .window = window };
    }

    fn close(window: *X11Window) void {
        if (is_windows) unreachable;
        _ = window.xlib.XDestroyWindow(window.display, window.window);
        _ = window.xlib.XCloseDisplay(window.display);
        window.library.close();
    }
};

test "Vulkan keeps the GPU contract on a window's swapchain" {
    var window = try Window.open();
    defer window.close();
    const surface = window.surface(.sdr, false);
    try skipWithoutDevice(surface);
    try zui_gpu.expectGpuConforms(Vulkan, testing.allocator, .{ .pipeline = zui_gpu.pipelines.primitives(.{}), .surface = surface });
}

test "every scene of the test card, drawn into a window by Vulkan, is its approved image within the reference's tolerance for each kind" {
    var window = try Window.open();
    defer window.close();
    const card = try testing.allocator.create(card_drawing.CardOn(Vulkan));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .{ .window = window.surface(.sdr, false) });
    defer card.deinit(testing.allocator);
    std.debug.print("drawing with Vulkan on {s}, into a window of {t}\n", .{ card.backend.zuiCapabilities().adapter, chosenBackend() });
    const draws = try testing.allocator.alloc(zui_gpu.Draw, card_drawing.scene_capacities.batches);
    defer testing.allocator.free(draws);
    var failed = false;
    inline for (comptime std.enums.values(card_drawing.Scene)) |scene| {
        try card.draw(scene, draws);
        const distance = try card.distanceFromApproved(testing.allocator, approved.of(@tagName(scene)));
        if (!distance.passes()) failed = true;
        distance.report(scene, card.backend.zuiCapabilities());
    }
    if (failed) return error.TestUnexpectedResult;
}

test "Vulkan draws and presents to a transparent window's swapchain, and to an scRGB one where the window offers it" {
    var window = try Window.open();
    defer window.close();
    const transparent = window.surface(.sdr, true);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, transparent);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, transparent, .of(transparent));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0, 0.6 } } }});
    var read: [8 * 8][4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 8, 8 }), std.mem.sliceAsBytes(&read));
    try testing.expectEqual([4]u8{ 51, 102, 0, 153 }, read[0]);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    backend.zuiDestroySwapchain(swapchain);

    const extended = window.surface(.scrgb_fp16, false);
    backend.zuiCreateSwapchain(swapchain, extended, .of(extended)) catch |err| {
        try testing.expectEqual(error.SurfaceUnsupported, err);
        try testing.expectStringStartsWith(backend.failureMessage(), "the window offers no rgba16_float format in extended linear sRGB");
        std.debug.print("skipped scRGB, as {s}\n", .{backend.failureMessage()});
        return;
    };
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 2, 0.5, 0, 1 } } }});
    var extended_read: [4]f16 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 1, 1 }), std.mem.sliceAsBytes(&extended_read));
    try testing.expectEqual([4]f16{ 2, 0.5, 0, 1 }, extended_read);
    try backend.zuiPresent(swapchain);
}

test "a window's swapchain resized draws and presents at its new size" {
    var window = try Window.open();
    defer window.close();
    const surface = window.surface(.sdr, false);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    for (0..3) |_| {
        try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
        try backend.zuiPresent(swapchain);
    }
    const resized: [2]u32 = .{ 320, 200 };
    try backend.zuiResizeSwapchain(swapchain, resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    var read: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = resized[0] - 1, .y = resized[1] - 1, .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(4, backend.presentedCount(swapchain));
}

test "a window resized behind its swapchain's back is out of date until the swapchain is resized, and a window destroyed is lost" {
    if (!is_windows) {
        std.debug.print("skipped, as only a Win32 window is resized and destroyed behind its swapchain's back here\n", .{});
        return error.SkipZigTest;
    }
    var window = try Window.open();
    defer window.close();
    const surface = window.surface(.sdr, false);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try backend.zuiPresent(swapchain);

    const resized: [2]u32 = .{ 320, 200 };
    try window.win32.resize(resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try testing.expectError(error.OutOfDate, backend.zuiPresent(swapchain));
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    try backend.zuiResizeSwapchain(swapchain, resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    var read: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = resized[0] - 1, .y = resized[1] - 1, .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try backend.zuiPresent(swapchain);

    window.win32.destroy();
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try testing.expectError(error.SurfaceLost, backend.zuiPresent(swapchain));
    try testing.expectError(error.SurfaceLost, backend.zuiResizeSwapchain(swapchain, .{ 16, 16 }));
}

fn startOrSkip(backend: *Vulkan, surface: zui.Surface) !void {
    backend.zuiStart(testing.allocator, &.{ .capacities = .{ .textures = 4, .buffers = 2, .pipelines = 2, .swapchains = 1 }, .surface = surface }) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Vulkan did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn skipWithoutDevice(surface: zui.Surface) !void {
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    backend.zuiStop();
}

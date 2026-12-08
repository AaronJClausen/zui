const std = @import("std");
const builtin = @import("builtin");
const zui_gpu = @import("zui_gpu");
const Message = @import("message.zig").Message;

const Display = *opaque {};
const Config = *opaque {};
const EglContext = *opaque {};
const Surface = *opaque {};
const Device = *opaque {};
const Boolean = c_uint;
const Int = i32;

const NONE = 0x3038;
const EXTENSIONS = 0x3055;
pub const OPENGL_API = 0x30A2;
pub const OPENGL_ES_API = 0x30A0;
const SURFACE_TYPE = 0x3033;
const PBUFFER_BIT = 0x0001;
const WINDOW_BIT = 0x0004;
const RENDERABLE_TYPE = 0x3040;
const OPENGL_BIT = 0x0008;
const OPENGL_ES3_BIT = 0x0040;
const RED_SIZE = 0x3024;
const GREEN_SIZE = 0x3023;
const BLUE_SIZE = 0x3022;
const ALPHA_SIZE = 0x3021;
const SAMPLE_BUFFERS = 0x3032;
const WIDTH = 0x3057;
const HEIGHT = 0x3056;
const DRAW = 0x3059;
const CONTEXT_MAJOR_VERSION = 0x3098;
const CONTEXT_MINOR_VERSION = 0x30FB;
const CONTEXT_OPENGL_PROFILE_MASK = 0x30FD;
const CONTEXT_OPENGL_CORE_PROFILE_BIT = 0x0001;
const CONTEXT_OPENGL_DEBUG = 0x31B0;
const PLATFORM_DEVICE_EXT = 0x313F;
const PLATFORM_SURFACELESS_MESA = 0x31DD;
const PLATFORM_WAYLAND = 0x31D8;
const PLATFORM_X11 = 0x31D5;
const BAD_NATIVE_WINDOW = 0x300B;
const BAD_SURFACE = 0x300D;
const CONTEXT_LOST = 0x300E;

/// Where the system's EGL is, or null where there is none to open.
const library_name: ?[:0]const u8 = switch (builtin.os.tag) {
    .linux, .freebsd, .netbsd, .openbsd, .dragonfly => "libEGL.so.1",
    else => null,
};

const wayland_egl_library_name = "libwayland-egl.so.1";

/// `std.DynLib` where there is a library to open; it does not compile
/// elsewhere.
const Library = if (library_name != null) std.DynLib else void;

const context_attribute_count = 9;
const one_pixel_attributes = [_]Int{ WIDTH, 1, HEIGHT, 1, NONE };

const max_devices = 16;
const max_window_configs = 64;

/// Each field is the EGL 1.4 function of its name.
const Functions = struct {
    eglGetProcAddress: *const fn (name: [*:0]const u8) callconv(.c) ?*const anyopaque,
    eglGetError: *const fn () callconv(.c) Int,
    eglQueryString: *const fn (display: ?Display, name: Int) callconv(.c) ?[*:0]const u8,
    eglGetDisplay: *const fn (native_display: ?*anyopaque) callconv(.c) ?Display,
    eglInitialize: *const fn (display: Display, major: ?*Int, minor: ?*Int) callconv(.c) Boolean,
    eglTerminate: *const fn (display: Display) callconv(.c) Boolean,
    eglBindAPI: *const fn (api: c_uint) callconv(.c) Boolean,
    eglChooseConfig: *const fn (display: Display, attributes: [*]const Int, configs: [*]Config, capacity: Int, count: *Int) callconv(.c) Boolean,
    eglGetConfigAttrib: *const fn (display: Display, config: Config, attribute: Int, value: *Int) callconv(.c) Boolean,
    eglCreateContext: *const fn (display: Display, config: ?Config, share: ?EglContext, attributes: [*]const Int) callconv(.c) ?EglContext,
    eglDestroyContext: *const fn (display: Display, context: EglContext) callconv(.c) Boolean,
    eglCreatePbufferSurface: *const fn (display: Display, config: Config, attributes: [*]const Int) callconv(.c) ?Surface,
    eglDestroySurface: *const fn (display: Display, surface: Surface) callconv(.c) Boolean,
    eglMakeCurrent: *const fn (display: Display, draw: ?Surface, read: ?Surface, context: ?EglContext) callconv(.c) Boolean,
    eglGetCurrentContext: *const fn () callconv(.c) ?EglContext,
    eglGetCurrentSurface: *const fn (which: Int) callconv(.c) ?Surface,
    eglSwapBuffers: *const fn (display: Display, surface: Surface) callconv(.c) Boolean,
    eglSwapInterval: *const fn (display: Display, interval: Int) callconv(.c) Boolean,
    eglReleaseThread: *const fn () callconv(.c) Boolean,
};

/// `EGL_EXT_platform_base`'s and `EGL_EXT_device_enumeration`'s, found
/// through `eglGetProcAddress` where the client offers them.
const GetPlatformDisplay = *const fn (platform: c_uint, native_display: ?*anyopaque, attributes: ?[*]const Int) callconv(.c) ?Display;
const CreatePlatformWindowSurface = *const fn (display: Display, config: Config, native_window: *anyopaque, attributes: ?[*]const Int) callconv(.c) ?Surface;
const QueryDevices = *const fn (capacity: Int, devices: [*]Device, count: *Int) callconv(.c) Boolean;

const WaylandEglWindow = opaque {};

/// libwayland-egl's, which sizes the buffers EGL makes for a `wl_surface`.
const WaylandEgl = struct {
    library: Library,
    wl_egl_window_create: *const fn (surface: *anyopaque, width: c_int, height: c_int) callconv(.c) ?*WaylandEglWindow,
    wl_egl_window_resize: *const fn (window: *WaylandEglWindow, width: c_int, height: c_int, dx: c_int, dy: c_int) callconv(.c) void,
    wl_egl_window_destroy: *const fn (window: *WaylandEglWindow) callconv(.c) void,
};

/// The API a context is made for: OpenGL 3.3 core, or OpenGL ES 3.0.
pub const ClientApi = enum {
    opengl,
    opengl_es,

    fn bindCode(api: ClientApi) c_uint {
        return switch (api) {
            .opengl => OPENGL_API,
            .opengl_es => OPENGL_ES_API,
        };
    }

    fn renderableBit(api: ClientApi) Int {
        return switch (api) {
            .opengl => OPENGL_BIT,
            .opengl_es => OPENGL_ES3_BIT,
        };
    }

    pub fn description(api: ClientApi) []const u8 {
        return switch (api) {
            .opengl => "OpenGL 3.3 core",
            .opengl_es => "OpenGL ES 3.0",
        };
    }
};

/// Where the display a context was made on came from: the window's own
/// display for `wayland` and `x11`, which can present to that window's
/// surfaces and no one else's.
pub const Platform = enum { device, surfaceless, default_display, wayland, x11 };

/// A host's native display, which a context presenting to its windows is
/// made on: a `wl_display`, or an Xlib `Display`.
pub const NativeDisplay = union(enum) {
    wayland: *anyopaque,
    x11: *anyopaque,

    fn platform(native: NativeDisplay) Platform {
        return switch (native) {
            .wayland => .wayland,
            .x11 => .x11,
        };
    }
};

/// A host's window: a `wl_surface`, or an X11 window's id, on its display.
pub const NativeWindow = union(enum) {
    wayland: struct { display: *anyopaque, surface: *anyopaque },
    x11: struct { display: *anyopaque, window: u64 },

    pub fn display(window: NativeWindow) NativeDisplay {
        return switch (window) {
            .wayland => |wayland| .{ .wayland = wayland.display },
            .x11 => |x11| .{ .x11 = x11.display },
        };
    }
};

/// A window's EGL surface, whose back buffer is the window's default
/// framebuffer.
pub const WindowSurface = struct {
    surface: Surface,
    /// Null for an X11 window, which its server sizes.
    wayland_window: ?*WaylandEglWindow,
    /// Its configuration has alpha, which the compositor blends by.
    holds_alpha: bool,
};

pub const SharedContext = struct {
    context: EglContext,
    /// Null where the display makes a context current without a surface.
    pbuffer: ?Surface,
};

pub const WindowError = error{ SurfaceUnsupported, SurfaceLost, DeviceLost };
pub const SwapError = error{ SurfaceLost, DeviceLost };

/// A context of its `ClientApi` through the system's EGL opened at run
/// time. Made for a window, it is on that window's display; made for none,
/// it is on an EGL device, else Mesa's surfaceless platform, else the
/// default display, current on a 1 × 1 pbuffer where the display cannot
/// make a context current without a surface.
pub const Context = struct {
    library: Library,
    egl: Functions,
    display: Display,
    context: EglContext,
    /// Null where the display makes a context current without a surface.
    pbuffer: ?Surface,
    platform: Platform,
    api: ClientApi,
    /// The native display the context was made on, for a window's.
    native_display: ?NativeDisplay = null,
    /// Null where the context was made with `EGL_KHR_no_config_context`,
    /// so it draws into a window surface of any configuration.
    config: ?Config = null,
    pbuffer_config: Config,
    attributes: [context_attribute_count]Int,
    create_window_surface: ?CreatePlatformWindowSurface = null,
    /// Opened when a Wayland window's surface is first made.
    wayland_egl: ?WaylandEgl = null,

    /// Opens EGL and makes a context, current on the calling thread: on
    /// `for_display` where one is named, and with no window otherwise. On
    /// failure, `message` says why.
    pub fn create(message: *Message, api: ClientApi, debug: bool, for_display: ?NativeDisplay) zui_gpu.StartError!Context {
        if (comptime library_name == null) {
            message.set("this system has no EGL", .{});
            return error.DriverMissing;
        }
        const name = library_name.?;
        var library = std.DynLib.openZ(name) catch {
            message.set("{s} is not there or does not load", .{name});
            return error.DriverMissing;
        };
        errdefer library.close();
        var egl: Functions = undefined;
        inline for (@typeInfo(Functions).@"struct".fields) |field| {
            @field(egl, field.name) = library.lookup(field.type, field.name) orelse {
                message.set("{s} has no {s}", .{ name, field.name });
                return error.DriverMissing;
            };
        }
        var made: Made = .{ .egl = egl, .api = api, .debug = debug, .message = message };
        const context = if (for_display) |native|
            made.onNativeDisplay(native)
        else
            made.onDevices() orelse made.onSurfaceless() orelse made.onDefaultDisplay();
        if (context) |found| {
            var kept = found;
            kept.library = library;
            return kept;
        }
        return made.failure;
    }

    /// A context in this one's share group, for another thread, current on
    /// none; null where the display makes none.
    pub fn createShared(self: *const Context) ?SharedContext {
        const context = self.egl.eglCreateContext(self.display, self.config, self.context, &self.attributes) orelse return null;
        if (self.pbuffer == null) return .{ .context = context, .pbuffer = null };
        const pbuffer = self.egl.eglCreatePbufferSurface(self.display, self.pbuffer_config, &one_pixel_attributes) orelse {
            _ = self.egl.eglDestroyContext(self.display, context);
            return null;
        };
        return .{ .context = context, .pbuffer = pbuffer };
    }

    pub fn destroyShared(self: *const Context, shared: SharedContext) void {
        if (shared.pbuffer) |pbuffer| _ = self.egl.eglDestroySurface(self.display, pbuffer);
        _ = self.egl.eglDestroyContext(self.display, shared.context);
    }

    pub fn destroy(self: *Context) void {
        const egl = self.egl;
        _ = egl.eglMakeCurrent(self.display, null, null, null);
        if (self.pbuffer) |pbuffer| _ = egl.eglDestroySurface(self.display, pbuffer);
        _ = egl.eglDestroyContext(self.display, self.context);
        _ = egl.eglTerminate(self.display);
        _ = egl.eglReleaseThread();
        if (Library != void) {
            if (self.wayland_egl) |*wayland_egl| wayland_egl.library.close();
            self.library.close();
        }
        self.* = undefined;
    }

    /// Whether the context is current on the calling thread, made so if it
    /// was not.
    pub fn makeCurrent(self: *const Context) bool {
        if (self.egl.eglGetCurrentContext() == self.context) return true;
        return self.egl.eglMakeCurrent(self.display, self.pbuffer, self.pbuffer, self.context) != 0;
    }

    /// Whether the context is current on `window`, made so if it was not.
    pub fn makeCurrentOn(self: *const Context, window: *const WindowSurface) bool {
        if (self.egl.eglGetCurrentContext() == self.context and self.egl.eglGetCurrentSurface(DRAW) == window.surface) return true;
        return self.egl.eglMakeCurrent(self.display, window.surface, window.surface, self.context) != 0;
    }

    /// An OpenGL entry point, as `zui_gpu_gl`'s table loads it.
    pub fn find(self: *const Context, name: [:0]const u8) ?*const anyopaque {
        return self.egl.eglGetProcAddress(name);
    }

    /// `window`'s surface, `size` pixels where its platform lets the
    /// client size it, holding alpha when `transparent` and the display
    /// has a configuration with alpha for it. A window on a display other
    /// than the context's is refused, `message` saying why.
    pub fn createWindowSurface(self: *Context, message: *Message, window: NativeWindow, size: [2]u32, transparent: bool) WindowError!WindowSurface {
        const window_display = window.display();
        const started_on = self.native_display orelse {
            message.set("a {t} window cannot be presented to by a context made on the {t} display: start the backend with StartOptions.surface naming a window of that display", .{ window_display.platform(), self.platform });
            return error.SurfaceUnsupported;
        };
        if (!std.meta.eql(started_on, window_display)) {
            message.set("a {t} window on display 0x{x} cannot be presented to by a context made on the {t} display 0x{x}", .{ window_display.platform(), nativeAddress(window_display), started_on.platform(), nativeAddress(started_on) });
            return error.SurfaceUnsupported;
        }
        const createSurface = self.create_window_surface orelse {
            message.set("EGL offers no eglCreatePlatformWindowSurfaceEXT", .{});
            return error.SurfaceUnsupported;
        };
        var wayland_window: ?*WaylandEglWindow = null;
        var x11_window: c_ulong = 0;
        const native_window: *anyopaque = switch (window) {
            .wayland => |wayland| native: {
                const wayland_egl = try self.openWaylandEgl(message);
                wayland_window = wayland_egl.wl_egl_window_create(wayland.surface, clampedSide(size[0]), clampedSide(size[1])) orelse {
                    message.set("wl_egl_window_create refused the window's wl_surface", .{});
                    return error.SurfaceLost;
                };
                break :native wayland_window.?;
            },
            .x11 => |x11| native: {
                x11_window = @intCast(x11.window);
                break :native &x11_window;
            },
        };
        errdefer if (wayland_window) |made| self.wayland_egl.?.wl_egl_window_destroy(made);

        var configs: [max_window_configs]Config = undefined;
        const candidates = self.windowConfigs(&configs, transparent);
        if (candidates.len == 0) {
            message.set("the {t} display has no configuration of 8-bit red, green and blue that draws {s} into a window", .{ self.platform, self.api.description() });
            return error.SurfaceUnsupported;
        }
        for (candidates) |config| {
            const surface = createSurface(self.display, config, native_window, null) orelse continue;
            if (self.egl.eglMakeCurrent(self.display, surface, surface, self.context) == 0) {
                _ = self.egl.eglDestroySurface(self.display, surface);
                continue;
            }
            // A Wayland swap that waits for the compositor blocks until a
            // hidden window is shown, so its host paces the frames instead.
            _ = self.egl.eglSwapInterval(self.display, switch (window) {
                .wayland => 0,
                .x11 => 1,
            });
            return .{ .surface = surface, .wayland_window = wayland_window, .holds_alpha = self.attribute(config, ALPHA_SIZE) > 0 };
        }
        message.set("no configuration of the {t} display makes a surface for the window that its context draws into (EGL error 0x{x})", .{ self.platform, self.egl.eglGetError() });
        return error.SurfaceUnsupported;
    }

    /// The configurations a window surface is tried in, best first: those
    /// with alpha first for a `transparent` window and last otherwise,
    /// since a compositor blends a surface by the alpha its buffer holds.
    /// A context made with a configuration has that one alone.
    fn windowConfigs(self: *const Context, configs: *[max_window_configs]Config, transparent: bool) []const Config {
        if (self.config) |config| {
            configs[0] = config;
            return configs[0..1];
        }
        const attributes = [_]Int{
            SURFACE_TYPE,    WINDOW_BIT,
            RENDERABLE_TYPE, self.api.renderableBit(),
            RED_SIZE,        8,
            GREEN_SIZE,      8,
            BLUE_SIZE,       8,
            SAMPLE_BUFFERS,  0,
            NONE,
        };
        var count: Int = 0;
        if (self.egl.eglChooseConfig(self.display, &attributes, configs, max_window_configs, &count) == 0) return &.{};
        var kept: usize = 0;
        for (configs[0..@intCast(count)]) |config| {
            const eight_bits = self.attribute(config, RED_SIZE) == 8 and self.attribute(config, GREEN_SIZE) == 8 and self.attribute(config, BLUE_SIZE) == 8;
            const alpha = self.attribute(config, ALPHA_SIZE);
            if (eight_bits and (alpha == 0 or alpha == 8)) {
                configs[kept] = config;
                kept += 1;
            }
        }
        const kept_configs = configs[0..kept];
        const AlphaFirst = struct {
            context: *const Context,
            alpha_first: bool,
            fn lessThan(order: @This(), left: Config, right: Config) bool {
                const left_has_alpha = order.context.attribute(left, ALPHA_SIZE) > 0;
                const right_has_alpha = order.context.attribute(right, ALPHA_SIZE) > 0;
                return left_has_alpha != right_has_alpha and left_has_alpha == order.alpha_first;
            }
        };
        std.sort.insertion(Config, kept_configs, AlphaFirst{ .context = self, .alpha_first = transparent }, AlphaFirst.lessThan);
        return kept_configs;
    }

    fn attribute(self: *const Context, config: Config, name: Int) Int {
        var value: Int = -1;
        return if (self.egl.eglGetConfigAttrib(self.display, config, name, &value) != 0) value else -1;
    }

    fn openWaylandEgl(self: *Context, message: *Message) WindowError!*const WaylandEgl {
        if (self.wayland_egl) |*opened| return opened;
        if (Library == void) {
            message.set("{s} is not there to open on this system", .{wayland_egl_library_name});
            return error.SurfaceUnsupported;
        }
        var library = std.DynLib.openZ(wayland_egl_library_name) catch {
            message.set("{s} is not there or does not load", .{wayland_egl_library_name});
            return error.SurfaceUnsupported;
        };
        var opened: WaylandEgl = undefined;
        opened.library = library;
        inline for (@typeInfo(WaylandEgl).@"struct".fields[1..]) |field| {
            @field(opened, field.name) = library.lookup(field.type, field.name) orelse {
                message.set("{s} has no {s}", .{ wayland_egl_library_name, field.name });
                library.close();
                return error.SurfaceUnsupported;
            };
        }
        self.wayland_egl = opened;
        return &self.wayland_egl.?;
    }

    /// A Wayland window's buffers are sized by the client; an X11 window's
    /// follow the window, so its resize changes nothing here.
    pub fn resizeWindowSurface(self: *const Context, window: *const WindowSurface, size: [2]u32) void {
        const wayland_window = window.wayland_window orelse return;
        self.wayland_egl.?.wl_egl_window_resize(wayland_window, clampedSide(size[0]), clampedSide(size[1]), 0, 0);
    }

    /// Leaves the context current on its pbuffer, or on no surface, when
    /// `window` was current.
    pub fn destroyWindowSurface(self: *const Context, window: *const WindowSurface) void {
        if (self.egl.eglGetCurrentSurface(DRAW) == window.surface) {
            if (self.egl.eglMakeCurrent(self.display, self.pbuffer, self.pbuffer, self.context) == 0) _ = self.egl.eglMakeCurrent(self.display, null, null, null);
        }
        _ = self.egl.eglDestroySurface(self.display, window.surface);
        if (window.wayland_window) |wayland_window| self.wayland_egl.?.wl_egl_window_destroy(wayland_window);
    }

    /// Presents what was drawn into `window`'s back buffer, current on it.
    pub fn swap(self: *const Context, message: *Message, window: *const WindowSurface) SwapError!void {
        if (self.makeCurrentOn(window) and self.egl.eglSwapBuffers(self.display, window.surface) != 0) return;
        const code = self.egl.eglGetError();
        message.set("eglSwapBuffers failed (EGL error 0x{x})", .{code});
        return switch (code) {
            BAD_NATIVE_WINDOW, BAD_SURFACE => error.SurfaceLost,
            else => error.DeviceLost,
        };
    }
};

fn clampedSide(side: u32) c_int {
    return @intCast(std.math.clamp(side, 1, std.math.maxInt(c_int)));
}

fn nativeAddress(native: NativeDisplay) usize {
    return switch (native) {
        inline else => |pointer| @intFromPtr(pointer),
    };
}

/// The attempts of one `create`, the reason the last one failed kept in
/// `message` and `failure`.
const Made = struct {
    egl: Functions,
    api: ClientApi,
    debug: bool,
    message: *Message,
    failure: zui_gpu.StartError = error.NoSuitableAdapter,

    fn clientExtensions(made: *const Made) []const u8 {
        return std.mem.span(made.egl.eglQueryString(null, EXTENSIONS) orelse return "");
    }

    fn getPlatformDisplay(made: *const Made) ?GetPlatformDisplay {
        if (!hasExtension(made.clientExtensions(), "EGL_EXT_platform_base")) return null;
        return @ptrCast(made.egl.eglGetProcAddress("eglGetPlatformDisplayEXT") orelse return null);
    }

    fn onNativeDisplay(made: *Made, native: NativeDisplay) ?Context {
        const extensions = made.clientExtensions();
        const platform_extensions: [2][]const u8 = switch (native) {
            .wayland => .{ "EGL_KHR_platform_wayland", "EGL_EXT_platform_wayland" },
            .x11 => .{ "EGL_KHR_platform_x11", "EGL_EXT_platform_x11" },
        };
        const getDisplay = made.getPlatformDisplay() orelse {
            made.fail(error.NoSuitableAdapter, "EGL offers no EGL_EXT_platform_base, so it makes no display on a window's", .{});
            return null;
        };
        if (!hasExtension(extensions, platform_extensions[0]) and !hasExtension(extensions, platform_extensions[1])) {
            made.fail(error.NoSuitableAdapter, "EGL offers neither {s} nor {s}", .{ platform_extensions[0], platform_extensions[1] });
            return null;
        }
        const native_pointer: *anyopaque = switch (native) {
            inline else => |pointer| pointer,
        };
        const platform_code: c_uint = switch (native) {
            .wayland => PLATFORM_WAYLAND,
            .x11 => PLATFORM_X11,
        };
        const display = getDisplay(platform_code, native_pointer, null) orelse {
            made.fail(error.NoSuitableAdapter, "EGL makes no display on the window's {t} display", .{native.platform()});
            return null;
        };
        var context = made.contextOn(display, native.platform()) orelse return null;
        context.native_display = native;
        context.create_window_surface = @ptrCast(made.egl.eglGetProcAddress("eglCreatePlatformWindowSurfaceEXT"));
        return context;
    }

    fn onDevices(made: *Made) ?Context {
        const extensions = made.clientExtensions();
        if (!hasExtension(extensions, "EGL_EXT_platform_device") or !hasExtension(extensions, "EGL_EXT_device_enumeration")) return null;
        const getDisplay = made.getPlatformDisplay() orelse return null;
        const queryDevices: QueryDevices = @ptrCast(made.egl.eglGetProcAddress("eglQueryDevicesEXT") orelse return null);
        var devices: [max_devices]Device = undefined;
        var count: Int = 0;
        if (queryDevices(max_devices, &devices, &count) == 0) return null;
        for (devices[0..@intCast(count)]) |device| {
            const display = getDisplay(PLATFORM_DEVICE_EXT, device, null) orelse continue;
            if (made.contextOn(display, .device)) |context| return context;
        }
        return null;
    }

    fn onSurfaceless(made: *Made) ?Context {
        if (!hasExtension(made.clientExtensions(), "EGL_MESA_platform_surfaceless")) return null;
        const getDisplay = made.getPlatformDisplay() orelse return null;
        const display = getDisplay(PLATFORM_SURFACELESS_MESA, null, null) orelse return null;
        return made.contextOn(display, .surfaceless);
    }

    fn onDefaultDisplay(made: *Made) ?Context {
        const display = made.egl.eglGetDisplay(null) orelse {
            made.fail(error.NoSuitableAdapter, "EGL has no display", .{});
            return null;
        };
        return made.contextOn(display, .default_display);
    }

    fn fail(made: *Made, failure: zui_gpu.StartError, comptime format: []const u8, arguments: anytype) void {
        made.failure = failure;
        made.message.set(format, arguments);
        made.message.append(" (EGL error 0x{x})", .{made.egl.eglGetError()});
    }

    /// On a window's display, the context is made without a configuration
    /// where the display offers `EGL_KHR_no_config_context`, so it draws
    /// into windows with alpha and without.
    fn contextOn(made: *Made, display: Display, platform: Platform) ?Context {
        const egl = made.egl;
        if (egl.eglInitialize(display, null, null) == 0) {
            made.fail(error.NoSuitableAdapter, "eglInitialize refused the {t} display", .{platform});
            return null;
        }
        var context_made = false;
        defer if (!context_made) {
            _ = egl.eglTerminate(display);
        };
        if (egl.eglBindAPI(made.api.bindCode()) == 0) {
            made.fail(error.FeatureMissing, "the {t} display has no {s}", .{ platform, made.api.description() });
            return null;
        }
        const display_extensions = std.mem.span(egl.eglQueryString(display, EXTENSIONS) orelse "");
        const surfaceless = hasExtension(display_extensions, "EGL_KHR_surfaceless_context");
        const for_windows = platform == .wayland or platform == .x11;
        const surface_types: Int = @as(Int, if (surfaceless) 0 else PBUFFER_BIT) | @as(Int, if (for_windows) WINDOW_BIT else 0);
        const config_attributes = [_]Int{ RENDERABLE_TYPE, made.api.renderableBit(), SURFACE_TYPE, surface_types, NONE };
        var config: [1]Config = undefined;
        var config_count: Int = 0;
        if (egl.eglChooseConfig(display, &config_attributes, &config, 1, &config_count) == 0 or config_count == 0) {
            made.fail(error.FeatureMissing, "the {t} display has no configuration that draws {s}", .{ platform, made.api.description() });
            return null;
        }
        const context_config: ?Config = if (for_windows and hasExtension(display_extensions, "EGL_KHR_no_config_context")) null else config[0];
        // EGL 1.4's EGL_KHR_create_context refuses CONTEXT_OPENGL_DEBUG, so it is named only when asked for.
        const debug_or_end: Int = if (made.debug) CONTEXT_OPENGL_DEBUG else NONE;
        const context_attributes: [context_attribute_count]Int = switch (made.api) {
            .opengl => .{
                CONTEXT_MAJOR_VERSION,       3,
                CONTEXT_MINOR_VERSION,       3,
                CONTEXT_OPENGL_PROFILE_MASK, CONTEXT_OPENGL_CORE_PROFILE_BIT,
                debug_or_end,                1,
                NONE,
            },
            .opengl_es => .{
                CONTEXT_MAJOR_VERSION, 3,
                CONTEXT_MINOR_VERSION, 0,
                debug_or_end,          1,
                NONE,                  NONE,
                NONE,
            },
        };
        const context = egl.eglCreateContext(display, context_config, null, &context_attributes) orelse {
            made.fail(error.FeatureMissing, "the {t} display makes no {s} context", .{ platform, made.api.description() });
            return null;
        };
        var pbuffer: ?Surface = null;
        if (!surfaceless) {
            pbuffer = egl.eglCreatePbufferSurface(display, config[0], &one_pixel_attributes) orelse {
                made.fail(error.NoSuitableAdapter, "the {t} display makes no pbuffer to make its context current on", .{platform});
                _ = egl.eglDestroyContext(display, context);
                return null;
            };
        }
        if (egl.eglMakeCurrent(display, pbuffer, pbuffer, context) == 0) {
            made.fail(error.NoSuitableAdapter, "the {t} display's context is not made current", .{platform});
            if (pbuffer) |surface| _ = egl.eglDestroySurface(display, surface);
            _ = egl.eglDestroyContext(display, context);
            return null;
        }
        context_made = true;
        return .{ .library = undefined, .egl = egl, .display = display, .context = context, .pbuffer = pbuffer, .platform = platform, .api = made.api, .config = context_config, .pbuffer_config = config[0], .attributes = context_attributes };
    }
};

fn hasExtension(extensions: []const u8, name: []const u8) bool {
    var names = std.mem.tokenizeScalar(u8, extensions, ' ');
    while (names.next()) |offered| {
        if (std.mem.eql(u8, offered, name)) return true;
    }
    return false;
}

test "an extension is found by its whole name" {
    try std.testing.expect(hasExtension("EGL_EXT_platform_base EGL_EXT_platform_device", "EGL_EXT_platform_device"));
    try std.testing.expect(!hasExtension("EGL_EXT_platform_device_extra", "EGL_EXT_platform_device"));
}

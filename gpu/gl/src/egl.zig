//! An OpenGL 3.3 core context with no window, through the system's EGL
//! opened at run time: on an EGL device, else on Mesa's surfaceless
//! platform, else on the default display, current on a 1 × 1 pbuffer
//! where the display cannot make a context current without a surface.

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
const OPENGL_API = 0x30A2;
const SURFACE_TYPE = 0x3033;
const PBUFFER_BIT = 0x0001;
const RENDERABLE_TYPE = 0x3040;
const OPENGL_BIT = 0x0008;
const WIDTH = 0x3057;
const HEIGHT = 0x3056;
const CONTEXT_MAJOR_VERSION = 0x3098;
const CONTEXT_MINOR_VERSION = 0x30FB;
const CONTEXT_OPENGL_PROFILE_MASK = 0x30FD;
const CONTEXT_OPENGL_CORE_PROFILE_BIT = 0x0001;
const CONTEXT_OPENGL_DEBUG = 0x31B0;
const PLATFORM_DEVICE_EXT = 0x313F;
const PLATFORM_SURFACELESS_MESA = 0x31DD;

/// Where the system's EGL is, or null where there is none to open.
const library_name: ?[:0]const u8 = switch (builtin.os.tag) {
    .linux, .freebsd, .netbsd, .openbsd, .dragonfly => "libEGL.so.1",
    else => null,
};

/// `std.DynLib` where there is a library to open; it does not compile
/// elsewhere.
const Library = if (library_name != null) std.DynLib else void;

const max_devices = 16;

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
    eglCreateContext: *const fn (display: Display, config: Config, share: ?EglContext, attributes: [*]const Int) callconv(.c) ?EglContext,
    eglDestroyContext: *const fn (display: Display, context: EglContext) callconv(.c) Boolean,
    eglCreatePbufferSurface: *const fn (display: Display, config: Config, attributes: [*]const Int) callconv(.c) ?Surface,
    eglDestroySurface: *const fn (display: Display, surface: Surface) callconv(.c) Boolean,
    eglMakeCurrent: *const fn (display: Display, draw: ?Surface, read: ?Surface, context: ?EglContext) callconv(.c) Boolean,
    eglGetCurrentContext: *const fn () callconv(.c) ?EglContext,
    eglReleaseThread: *const fn () callconv(.c) Boolean,
};

/// `EGL_EXT_platform_base`'s and `EGL_EXT_device_enumeration`'s, found
/// through `eglGetProcAddress` where the client offers them.
const GetPlatformDisplay = *const fn (platform: c_uint, native_display: ?*anyopaque, attributes: ?[*]const Int) callconv(.c) ?Display;
const QueryDevices = *const fn (capacity: Int, devices: [*]Device, count: *Int) callconv(.c) Boolean;

/// Where the display a context was made on came from.
pub const Platform = enum { device, surfaceless, default_display };

pub const Context = struct {
    library: Library,
    egl: Functions,
    display: Display,
    context: EglContext,
    /// Null where the display makes a context current without a surface.
    pbuffer: ?Surface,
    platform: Platform,

    /// Opens EGL and makes a context, current on the calling thread; on
    /// failure, `message` says why.
    pub fn create(message: *Message, debug: bool) zui_gpu.StartError!Context {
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
        var made: Made = .{ .egl = egl, .debug = debug, .message = message };
        if (made.onDevices() orelse made.onSurfaceless() orelse made.onDefaultDisplay()) |context| {
            var kept = context;
            kept.library = library;
            return kept;
        }
        return made.failure;
    }

    pub fn destroy(self: *Context) void {
        const egl = self.egl;
        _ = egl.eglMakeCurrent(self.display, null, null, null);
        if (self.pbuffer) |pbuffer| _ = egl.eglDestroySurface(self.display, pbuffer);
        _ = egl.eglDestroyContext(self.display, self.context);
        _ = egl.eglTerminate(self.display);
        _ = egl.eglReleaseThread();
        if (Library != void) self.library.close();
        self.* = undefined;
    }

    /// Whether the context is current on the calling thread, made so if it
    /// was not.
    pub fn makeCurrent(self: *const Context) bool {
        if (self.egl.eglGetCurrentContext() == self.context) return true;
        return self.egl.eglMakeCurrent(self.display, self.pbuffer, self.pbuffer, self.context) != 0;
    }

    /// An OpenGL entry point, as `zui_gpu_gl`'s table loads it.
    pub fn find(self: *const Context, name: [:0]const u8) ?*const anyopaque {
        return self.egl.eglGetProcAddress(name);
    }
};

/// The attempts of one `create`, the reason the last one failed kept in
/// `message` and `failure`.
const Made = struct {
    egl: Functions,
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
        if (egl.eglBindAPI(OPENGL_API) == 0) {
            made.fail(error.FeatureMissing, "the {t} display has no desktop OpenGL", .{platform});
            return null;
        }
        const display_extensions = std.mem.span(egl.eglQueryString(display, EXTENSIONS) orelse "");
        const surfaceless = hasExtension(display_extensions, "EGL_KHR_surfaceless_context");
        const config_attributes = [_]Int{ RENDERABLE_TYPE, OPENGL_BIT, SURFACE_TYPE, if (surfaceless) 0 else PBUFFER_BIT, NONE };
        var config: [1]Config = undefined;
        var config_count: Int = 0;
        if (egl.eglChooseConfig(display, &config_attributes, &config, 1, &config_count) == 0 or config_count == 0) {
            made.fail(error.FeatureMissing, "the {t} display has no configuration that draws OpenGL", .{platform});
            return null;
        }
        // EGL 1.4's EGL_KHR_create_context refuses CONTEXT_OPENGL_DEBUG, so it is named only when asked for.
        const context_attributes = [_]Int{
            CONTEXT_MAJOR_VERSION,                          3,
            CONTEXT_MINOR_VERSION,                          3,
            CONTEXT_OPENGL_PROFILE_MASK,                    CONTEXT_OPENGL_CORE_PROFILE_BIT,
            if (made.debug) CONTEXT_OPENGL_DEBUG else NONE, 1,
            NONE,
        };
        const context = egl.eglCreateContext(display, config[0], null, &context_attributes) orelse {
            made.fail(error.FeatureMissing, "the {t} display makes no OpenGL 3.3 core context", .{platform});
            return null;
        };
        var pbuffer: ?Surface = null;
        if (!surfaceless) {
            const pbuffer_attributes = [_]Int{ WIDTH, 1, HEIGHT, 1, NONE };
            pbuffer = egl.eglCreatePbufferSurface(display, config[0], &pbuffer_attributes) orelse {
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
        return .{ .library = undefined, .egl = egl, .display = display, .context = context, .pbuffer = pbuffer, .platform = platform };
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

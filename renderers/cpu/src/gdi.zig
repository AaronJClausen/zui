const std = @import("std");
const builtin = @import("builtin");

const winapi: std.builtin.CallingConvention = .winapi;
const is_windows = builtin.os.tag == .windows;

pub const Handle = *anyopaque;
const Bool = i32;

/// What a library or an entry point that did not load was called.
pub const Missing = union(enum) {
    library: []const u8,
    entry_point: []const u8,
};

/// GDI and user32, opened at run time, which write pixels into a window's
/// device context and say whether a window is still there.
pub const WindowLibrary = struct {
    gdi32: Handle,
    user32: Handle,
    setDeviceIndependentBitsToDevice: *const fn (Handle, i32, i32, u32, u32, i32, i32, u32, u32, *const anyopaque, *const BitmapInfo, u32) callconv(winapi) i32,
    getDeviceContext: *const fn (?Handle) callconv(winapi) ?Handle,
    releaseDeviceContext: *const fn (?Handle, Handle) callconv(winapi) i32,
    isWindow: *const fn (?Handle) callconv(winapi) Bool,

    const EntryPoint = struct { field: []const u8, in_user32: bool, symbol: [:0]const u8 };
    const entry_points = [_]EntryPoint{
        .{ .field = "setDeviceIndependentBitsToDevice", .in_user32 = false, .symbol = "SetDIBitsToDevice" },
        .{ .field = "getDeviceContext", .in_user32 = true, .symbol = "GetDC" },
        .{ .field = "releaseDeviceContext", .in_user32 = true, .symbol = "ReleaseDC" },
        .{ .field = "isWindow", .in_user32 = true, .symbol = "IsWindow" },
    };

    pub fn load(missing: *Missing) ?WindowLibrary {
        if (!is_windows) unreachable;
        const gdi32 = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("gdi32.dll")) orelse {
            missing.* = .{ .library = "gdi32.dll" };
            return null;
        };
        const user32 = kernel32.LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("user32.dll")) orelse {
            _ = kernel32.FreeLibrary(gdi32);
            missing.* = .{ .library = "user32.dll" };
            return null;
        };
        var library: WindowLibrary = .{ .gdi32 = gdi32, .user32 = user32, .setDeviceIndependentBitsToDevice = undefined, .getDeviceContext = undefined, .releaseDeviceContext = undefined, .isWindow = undefined };
        inline for (entry_points) |entry_point| {
            const address = kernel32.GetProcAddress(if (entry_point.in_user32) user32 else gdi32, entry_point.symbol) orelse {
                library.unload();
                missing.* = .{ .entry_point = entry_point.symbol };
                return null;
            };
            @field(library, entry_point.field) = @ptrCast(address);
        }
        return library;
    }

    pub fn unload(library: *const WindowLibrary) void {
        if (!is_windows) unreachable;
        _ = kernel32.FreeLibrary(library.user32);
        _ = kernel32.FreeLibrary(library.gdi32);
    }

    /// Writes `texels`, `size` pixels packed in rows from the top, each
    /// red, green, blue and alpha, into `window`'s client area from its
    /// top-left, all four bytes as they are. GDI copies them before it
    /// returns, and `texels` are as they were.
    pub fn writeWindowPixels(library: *const WindowLibrary, window: Handle, texels: [][4]u8, size: [2]u32) error{ SurfaceLost, PresentFailed }!void {
        if (library.isWindow(window) == 0) return error.SurfaceLost;
        const device_context = library.getDeviceContext(window) orelse return error.SurfaceLost;
        defer _ = library.releaseDeviceContext(window, device_context);
        return library.writePixels(device_context, texels, size);
    }

    /// `writeWindowPixels` into any device context.
    pub fn writePixels(library: *const WindowLibrary, device_context: Handle, texels: [][4]u8, size: [2]u32) error{PresentFailed}!void {
        std.debug.assert(texels.len == @as(usize, size[0]) * size[1]);
        const info: BitmapInfo = .topDownBlueFirst(size);
        // Only a 32-bit bitmap in GDI's own byte order reaches the device with
        // its alpha; one described by masks is converted, its alpha zeroed.
        swapRedAndBlue(texels);
        defer swapRedAndBlue(texels);
        const rows_written = library.setDeviceIndependentBitsToDevice(device_context, 0, 0, size[0], size[1], 0, 0, 0, size[1], texels.ptr, &info, device_independent_rgb_colors);
        if (rows_written <= 0) return error.PresentFailed;
    }
};

const device_independent_rgb_colors = 0;

/// Each texel's bytes red, green, blue and alpha, as the CPU reference
/// stores them, swapped to blue, green, red and alpha, or back.
pub fn swapRedAndBlue(texels: [][4]u8) void {
    for (texels) |*texel| std.mem.swap(u8, &texel[0], &texel[2]);
}

/// A 32-bit bitmap's header, and the color table it does not use.
pub const BitmapInfo = extern struct {
    header: BitmapInfoHeader,
    unused_colors: [1]u32 = .{0},

    const uncompressed = 0;

    /// Rows from the top, as a negative height says; each pixel's bytes
    /// blue, green, red and alpha.
    pub fn topDownBlueFirst(size: [2]u32) BitmapInfo {
        return .{ .header = .{ .biWidth = @intCast(size[0]), .biHeight = -@as(i32, @intCast(size[1])), .biBitCount = 32, .biCompression = uncompressed } };
    }
};

pub const BitmapInfoHeader = extern struct {
    biSize: u32 = @sizeOf(BitmapInfoHeader),
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16 = 1,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32 = 0,
    biXPelsPerMeter: i32 = 0,
    biYPelsPerMeter: i32 = 0,
    biClrUsed: u32 = 0,
    biClrImportant: u32 = 0,
};

const kernel32 = if (is_windows) struct {
    extern "kernel32" fn LoadLibraryW(name: [*:0]const u16) callconv(winapi) ?Handle;
    extern "kernel32" fn FreeLibrary(module: Handle) callconv(winapi) Bool;
    extern "kernel32" fn GetProcAddress(module: Handle, name: [*:0]const u8) callconv(winapi) ?*const anyopaque;
} else struct {};

comptime {
    std.debug.assert(@sizeOf(BitmapInfoHeader) == 40);
    std.debug.assert(@sizeOf(BitmapInfo) == 44);
}

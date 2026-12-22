const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const wayland = if (reads_wayland) @import("wayland_reference_white.zig") else struct {};

const reads_wayland = builtin.os.tag == .linux and builtin.link_libc;

/// The white other windows show at on the monitor a window is on, in
/// scRGB, where 1 is 80 nits: what an `.scrgb_fp16` frame's SDR white is
/// presented at, and 1 where it cannot be read. On Win32 it is read again
/// at most every half second, as the user may change it or move the
/// window; on Wayland it is the reference white of the surface's preferred
/// image description, read again when the compositor says it changed.
pub const SdrWhite = struct {
    scale: f32 = 1,
    read_at_ms: ?u64 = null,
    wayland_surface: if (reads_wayland) WaylandSurface else void = if (reads_wayland) .{} else {},

    const read_interval_ms = 500;

    pub fn of(self: *SdrWhite, window: zui.Surface.NativeWindow) f32 {
        switch (window) {
            .win32 => |handles| if (builtin.os.tag == .windows) return self.ofWin32(handles.hwnd),
            .wayland => |handles| if (reads_wayland) return self.wayland_surface.scaleOf(handles.display, handles.surface),
            else => {},
        }
        return 1;
    }

    /// Destroys what reading a Wayland surface's white made; call before
    /// its display closes.
    pub fn deinit(self: *SdrWhite) void {
        if (reads_wayland) self.wayland_surface.forget();
    }

    fn ofWin32(self: *SdrWhite, hwnd: *anyopaque) f32 {
        const now = win32.GetTickCount64();
        if (self.read_at_ms) |read_at| if (now -% read_at < read_interval_ms) return self.scale;
        self.read_at_ms = now;
        self.scale = if (readScale(hwnd)) |scale| @max(scale, 1) else 1;
        return self.scale;
    }
};

/// scRGB's 1.0 in cd/m².
const scrgb_one_luminance = 80;

/// What a Wayland compositor said about a surface's reference white.
const Reading = union(enum) {
    no_color_manager,
    unanswered,
    no_reference_luminance,
    reference_luminance: u32,
};

fn scaleOfReading(reading: Reading) f32 {
    return switch (reading) {
        .no_color_manager, .unanswered, .no_reference_luminance => 1,
        .reference_luminance => |luminance| @max(@as(f32, @floatFromInt(luminance)) / scrgb_one_luminance, 1),
    };
}

/// One surface's feedback, bound on its first read and kept until the
/// surface changes; a compositor without the color manager is asked once.
const WaylandSurface = struct {
    surface: ?*anyopaque = null,
    feedback: ?wayland.SurfaceFeedback = null,
    scale: f32 = 1,

    fn scaleOf(self: *WaylandSurface, display: *anyopaque, surface: *anyopaque) f32 {
        if (self.surface != surface) {
            self.forget();
            self.surface = surface;
            self.scale = scaleOfReading(self.firstReading(display, surface));
            return self.scale;
        }
        if (self.feedback) |*feedback| if (feedback.preferredChanged()) {
            self.scale = scaleOfReading(readingOf(feedback));
        };
        return self.scale;
    }

    fn firstReading(self: *WaylandSurface, display: *anyopaque, surface: *anyopaque) Reading {
        var feedback = wayland.SurfaceFeedback.open(display, surface) orelse return .unanswered;
        feedback.bind() catch |err| {
            feedback.close();
            return switch (err) {
                error.NoColorManager => .no_color_manager,
                error.Unanswered => .unanswered,
            };
        };
        self.feedback = feedback;
        return readingOf(&self.feedback.?);
    }

    fn readingOf(feedback: *wayland.SurfaceFeedback) Reading {
        const luminance = feedback.readReferenceLuminance() catch return .unanswered;
        return if (luminance) |reference| .{ .reference_luminance = reference } else .no_reference_luminance;
    }

    fn forget(self: *WaylandSurface) void {
        if (self.feedback) |*feedback| feedback.close();
        self.* = .{};
    }
};

/// With more displays than this, no SDR white is read.
const max_display_paths = 32;

fn readScale(hwnd: *anyopaque) ?f32 {
    var monitor: win32.MonitorInfo = .{};
    if (win32.GetMonitorInfoW(win32.MonitorFromWindow(hwnd, win32.monitor_default_to_nearest) orelse return null, &monitor) == 0) return null;
    var paths: [max_display_paths]win32.PathInfo = undefined;
    var modes: [2 * max_display_paths]win32.ModeInfo = undefined;
    var path_count: u32 = paths.len;
    var mode_count: u32 = modes.len;
    if (win32.QueryDisplayConfig(win32.query_only_active_paths, &path_count, &paths, &mode_count, &modes, null) != 0) return null;
    for (paths[0..path_count]) |path| {
        var source_name: win32.SourceDeviceName = .{ .header = .{
            .type = win32.device_info_get_source_name,
            .size = @sizeOf(win32.SourceDeviceName),
            .adapter_id = path.source_adapter_id,
            .id = path.source_id,
        } };
        if (win32.DisplayConfigGetDeviceInfo(&source_name.header) != 0) continue;
        if (!std.mem.eql(u16, std.mem.sliceTo(&source_name.view_gdi_device_name, 0), std.mem.sliceTo(&monitor.device_name, 0))) continue;
        var white: win32.SdrWhiteLevel = .{ .header = .{
            .type = win32.device_info_get_sdr_white_level,
            .size = @sizeOf(win32.SdrWhiteLevel),
            .adapter_id = path.target_adapter_id,
            .id = path.target_id,
        } };
        if (win32.DisplayConfigGetDeviceInfo(&white.header) != 0) return null;
        return @as(f32, @floatFromInt(white.thousandths_of_80_nits)) / 1000;
    }
    return null;
}

const win32 = if (builtin.os.tag == .windows) struct {
    const monitor_default_to_nearest = 2;
    const query_only_active_paths = 2;
    const device_info_get_source_name = 1;
    const device_info_get_sdr_white_level = 11;

    const Luid = extern struct { low: u32, high: i32 };

    const MonitorInfo = extern struct {
        size: u32 = @sizeOf(MonitorInfo),
        monitor: [4]i32 = @splat(0),
        work: [4]i32 = @splat(0),
        flags: u32 = 0,
        device_name: [32]u16 = @splat(0),
    };

    const PathInfo = extern struct {
        source_adapter_id: Luid,
        source_id: u32,
        source_mode_index: u32,
        source_status_flags: u32,
        target_adapter_id: Luid,
        target_id: u32,
        target_mode_index: u32,
        output_technology: u32,
        rotation: u32,
        scaling: u32,
        refresh_rate: [2]u32,
        scan_line_ordering: u32,
        target_available: i32,
        target_status_flags: u32,
        flags: u32,
    };

    const ModeInfo = extern struct {
        info_type: u32,
        id: u32,
        adapter_id: Luid,
        mode: [6]u64,
    };

    const DeviceInfoHeader = extern struct {
        type: u32,
        size: u32,
        adapter_id: Luid,
        id: u32,
    };

    const SourceDeviceName = extern struct {
        header: DeviceInfoHeader,
        view_gdi_device_name: [32]u16 = @splat(0),
    };

    const SdrWhiteLevel = extern struct {
        header: DeviceInfoHeader,
        thousandths_of_80_nits: u32 = 0,
    };

    extern "kernel32" fn GetTickCount64() callconv(.winapi) u64;
    extern "user32" fn MonitorFromWindow(window: *anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
    extern "user32" fn GetMonitorInfoW(monitor: *anyopaque, info: *MonitorInfo) callconv(.winapi) i32;
    extern "user32" fn QueryDisplayConfig(flags: u32, path_count: *u32, paths: [*]PathInfo, mode_count: *u32, modes: [*]ModeInfo, topology: ?*u32) callconv(.winapi) i32;
    extern "user32" fn DisplayConfigGetDeviceInfo(packet: *DeviceInfoHeader) callconv(.winapi) i32;
} else struct {};

test "a Wayland surface's SDR white is its reference white over scRGB's 80 cd/m², at least 1" {
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.{ .reference_luminance = 80 }));
    try std.testing.expectApproxEqAbs(@as(f32, 2.5375), scaleOfReading(.{ .reference_luminance = 203 }), 1e-6);
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.{ .reference_luminance = 40 }));
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.{ .reference_luminance = 0 }));
}

test "a Wayland surface's SDR white is 1 without the color manager or an answer" {
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.no_color_manager));
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.unanswered));
    try std.testing.expectEqual(@as(f32, 1), scaleOfReading(.no_reference_luminance));
}

test "an X11 window's SDR white is 1" {
    var sdr_white: SdrWhite = .{};
    defer sdr_white.deinit();
    var never_read: u8 = 0;
    try std.testing.expectEqual(@as(f32, 1), sdr_white.of(.{ .x11 = .{ .display = &never_read, .window = 1 } }));
}

test "the layouts Windows reads and writes" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    try std.testing.expectEqual(104, @sizeOf(win32.MonitorInfo));
    try std.testing.expectEqual(72, @sizeOf(win32.PathInfo));
    try std.testing.expectEqual(64, @sizeOf(win32.ModeInfo));
    try std.testing.expectEqual(84, @sizeOf(win32.SourceDeviceName));
    try std.testing.expectEqual(24, @sizeOf(win32.SdrWhiteLevel));
}

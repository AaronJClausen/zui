const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");

/// The white other windows show at on the monitor a window is on, in
/// scRGB, where 1 is 80 nits: what an `.scrgb_fp16` frame's SDR white is
/// presented at. It is read again at most every half second, as the user
/// may change it or move the window, and is 1 where it cannot be read.
pub const SdrWhite = struct {
    scale: f32 = 1,
    read_at_ms: ?u64 = null,

    const read_interval_ms = 500;

    pub fn of(self: *SdrWhite, window: zui.Surface.NativeWindow) f32 {
        if (builtin.os.tag != .windows) return 1;
        const hwnd = switch (window) {
            .win32 => |handles| handles.hwnd,
            else => return 1,
        };
        const now = win32.GetTickCount64();
        if (self.read_at_ms) |read_at| if (now -% read_at < read_interval_ms) return self.scale;
        self.read_at_ms = now;
        self.scale = if (readScale(hwnd)) |scale| @max(scale, 1) else 1;
        return self.scale;
    }
};

/// More displays than this are read as SDR.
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

test "the layouts Windows reads and writes" {
    if (builtin.os.tag != .windows) return error.SkipZigTest;
    try std.testing.expectEqual(104, @sizeOf(win32.MonitorInfo));
    try std.testing.expectEqual(72, @sizeOf(win32.PathInfo));
    try std.testing.expectEqual(64, @sizeOf(win32.ModeInfo));
    try std.testing.expectEqual(84, @sizeOf(win32.SourceDeviceName));
    try std.testing.expectEqual(24, @sizeOf(win32.SdrWhiteLevel));
}

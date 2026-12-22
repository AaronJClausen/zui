const std = @import("std");
const zui = @import("zui");
const win32 = @import("win32.zig");

/// The adapter driving the display the window is on most, or null where
/// DXGI lists no such display, as in a remote session.
pub fn ofWindow(hwnd: win32.HWND) ?zui.AdapterId {
    const monitor = win32.MonitorFromWindow(hwnd, win32.MONITOR_DEFAULTTONEAREST) orelse return null;
    return ofMonitor(monitor);
}

fn ofMonitor(monitor: win32.HMONITOR) ?zui.AdapterId {
    var created: ?*Factory = null;
    if (CreateDXGIFactory1(&Factory.iid, &created) < 0) return null;
    const factory = created.?;
    defer _ = factory.vtable.Release(factory);
    var adapter_index: u32 = 0;
    while (true) : (adapter_index += 1) {
        var listed: ?*Adapter = null;
        if (factory.vtable.EnumAdapters1(factory, adapter_index, &listed) < 0) return null;
        const adapter = listed.?;
        defer _ = adapter.vtable.Release(adapter);
        if (!adapter.drives(monitor)) continue;
        var description: AdapterDescription = undefined;
        if (adapter.vtable.GetDesc1(adapter, &description) < 0) return null;
        return .ofLuid(description.luid);
    }
}

const Slot = *const anyopaque;

const Factory = extern struct {
    vtable: *const extern struct {
        query_interface_and_add_reference: [2]Slot,
        Release: *const fn (*Factory) callconv(.winapi) u32,
        object_to_create_software_adapter: [9]Slot,
        EnumAdapters1: *const fn (*Factory, u32, *?*Adapter) callconv(.winapi) win32.HRESULT,
    },

    const iid: win32.GUID = .{ .data1 = 0x770aae78, .data2 = 0xf26f, .data3 = 0x4dba, .data4 = .{ 0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87 } };
};

const Adapter = extern struct {
    vtable: *const extern struct {
        query_interface_and_add_reference: [2]Slot,
        Release: *const fn (*Adapter) callconv(.winapi) u32,
        object: [4]Slot,
        EnumOutputs: *const fn (*Adapter, u32, *?*Output) callconv(.winapi) win32.HRESULT,
        description_and_interface_support: [2]Slot,
        GetDesc1: *const fn (*Adapter, *AdapterDescription) callconv(.winapi) win32.HRESULT,
    },

    fn drives(adapter: *Adapter, monitor: win32.HMONITOR) bool {
        var output_index: u32 = 0;
        while (true) : (output_index += 1) {
            var listed: ?*Output = null;
            if (adapter.vtable.EnumOutputs(adapter, output_index, &listed) < 0) return false;
            const output = listed.?;
            defer _ = output.vtable.Release(output);
            var description: OutputDescription = undefined;
            if (output.vtable.GetDesc(output, &description) >= 0 and description.monitor == monitor) return true;
        }
    }
};

const Output = extern struct {
    vtable: *const extern struct {
        query_interface_and_add_reference: [2]Slot,
        Release: *const fn (*Output) callconv(.winapi) u32,
        object: [4]Slot,
        GetDesc: *const fn (*Output, *OutputDescription) callconv(.winapi) win32.HRESULT,
    },
};

const OutputDescription = extern struct {
    device_name: [32]u16,
    desktop_coordinates: win32.RECT,
    attached_to_desktop: win32.BOOL,
    rotation: u32,
    monitor: ?win32.HMONITOR,
};

const AdapterDescription = extern struct {
    description: [128]u16,
    vendor_device_subsystem_revision: [4]u32,
    dedicated_video_dedicated_system_shared_system_memory: [3]usize,
    luid: [8]u8,
    flags: u32,
};

extern "dxgi" fn CreateDXGIFactory1(riid: *const win32.GUID, factory: *?*Factory) callconv(.winapi) win32.HRESULT;

test "the desktop is on a display an adapter drives, named by a LUID with nothing after it" {
    try std.testing.expectEqual(@as(usize, if (@sizeOf(usize) == 8) 312 else 292), @sizeOf(AdapterDescription));
    const primary = win32.MonitorFromWindow(GetDesktopWindow(), win32.MONITOR_DEFAULTTONEAREST) orelse return error.SkipZigTest;
    const adapter = ofMonitor(primary) orelse {
        std.debug.print("skipped, as DXGI lists no adapter driving the display\n", .{});
        return error.SkipZigTest;
    };
    try std.testing.expect(!std.mem.allEqual(u8, adapter.bytes[0..8], 0));
    try std.testing.expect(std.mem.allEqual(u8, adapter.bytes[8..], 0));
}

extern "user32" fn GetDesktopWindow() callconv(.winapi) win32.HWND;

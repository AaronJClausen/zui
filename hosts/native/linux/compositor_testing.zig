const std = @import("std");
const linux = std.os.linux;
const wayland = @import("wayland.zig");
const Proxy = wayland.Proxy;

extern "wayland-client" fn wl_display_connect_to_fd(fd: c_int) callconv(.c) ?*wayland.Display;
extern "wayland-client" fn wl_proxy_get_id(proxy: *Proxy) callconv(.c) u32;

/// Reads no request and sends only what a test tells it to, so it holds every
/// buffer it is shown until `releaseBuffer`.
pub const FakeCompositor = struct {
    display: *wayland.Display,
    registry: *Proxy,
    compositor_end: i32,

    const buffer_release_event = 0;

    pub fn open() !FakeCompositor {
        var ends: [2]i32 = undefined;
        if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &ends)) != .SUCCESS) return error.NoSocketPair;
        errdefer _ = linux.close(ends[1]);
        const display = wl_display_connect_to_fd(ends[0]) orelse return error.NoDisplay;
        errdefer wayland.wl_display_disconnect(display);
        const registry = wayland.create(wayland.displayProxy(display), wayland.display_get_registry, &wayland.wl_registry_interface, 1, .{wayland.no_id}) orelse return error.NoRegistry;
        return .{ .display = display, .registry = registry, .compositor_end = ends[1] };
    }

    pub fn close(self: *FakeCompositor) void {
        wayland.wl_proxy_destroy(self.registry);
        wayland.wl_display_disconnect(self.display);
        _ = linux.close(self.compositor_end);
    }

    pub fn bind(self: *FakeCompositor, interface: *const wayland.Interface) !*Proxy {
        const any_name = 1;
        return wayland.bind(self.registry, any_name, interface, 1) orelse error.NoProxy;
    }

    pub fn releaseBuffer(self: *FakeCompositor, buffer: *Proxy) !void {
        const message_bytes = 8;
        const message = [2]u32{ wl_proxy_get_id(buffer), message_bytes << 16 | buffer_release_event };
        if (linux.write(self.compositor_end, std.mem.asBytes(&message), message_bytes) != message_bytes) return error.NotSent;
        if (wayland.wl_display_prepare_read(self.display) != 0) return error.EventsPending;
        if (wayland.wl_display_read_events(self.display) < 0) return error.NotRead;
        if (wayland.wl_display_dispatch_pending(self.display) != 1) return error.NotDispatched;
    }
};

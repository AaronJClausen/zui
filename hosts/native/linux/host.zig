const std = @import("std");
const zui = @import("zui");
pub const wayland = @import("wayland.zig");
pub const x11 = @import("x11.zig");
pub const xkb = @import("xkb.zig");
pub const keys = @import("keys.zig");
pub const dbus = @import("dbus.zig");
pub const desktop_bus = @import("desktop_bus.zig");
pub const locale = @import("locale.zig");
pub const data_device = @import("data_device.zig");
pub const text_input = @import("text_input.zig");
pub const ibus = @import("ibus.zig");
pub const file_watch = @import("file_watch.zig");
pub const services = @import("services.zig");
pub const chrome = @import("chrome.zig");
pub const x11_chrome = @import("x11_chrome.zig");
pub const x11_material = @import("x11_material.zig");
pub const material = @import("material.zig");
const session_services = @import("session_services.zig");
const Session = @import("session.zig").Session;
const field_defaults = @import("../shared/field_defaults.zig");
pub const InteractionSettings = @import("../shared/interaction_settings.zig").InteractionSettings;
pub const WaylandHost = @import("wayland_host.zig").WaylandHost;
pub const X11Host = @import("x11_host.zig").X11Host;
pub const HostTitleBar = @import("host_title_bar.zig").HostTitleBar;

/// The display server a Linux host shows its windows on.
pub const Backend = enum { wayland, x11 };

/// The environment variable that forces a backend: `wayland` or `x11`.
pub const backend_variable = "ZUI_HOST_BACKEND";

/// zui's host on Linux. `init` tries Wayland, then X11 where no compositor
/// answers and `DISPLAY` is set. `forced_backend` forces one, and otherwise
/// `ZUI_HOST_BACKEND` does. Must not move after `init`.
///
/// ```zig
/// const App = struct {
///     pub const Host = zui_host.Host;
///     pub const Renderer = zui_gpu_renderer.Default;
///     // ...
/// };
/// ```
pub const Host = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .wayland, .x11 });
    pub const zui_capabilities: zui.HostCapabilities = WaylandHost.zui_capabilities;
    /// Includes `.main`.
    pub const max_windows = WaylandHost.max_windows;

    comptime {
        std.debug.assert(X11Host.max_windows == max_windows);
    }

    pub const zuiClipboard = struct {
        pub fn write(host: *Host, text: []const u8) zui.ServiceError!void {
            return switch (host.backend) {
                inline else => |*chosen| @TypeOf(chosen.*).zuiClipboard.write(chosen, text),
            };
        }

        pub fn read(host: *Host, request: zui.ServiceRequest, sink: zui.ServiceSink) zui.ServiceError!void {
            return switch (host.backend) {
                inline else => |*chosen| @TypeOf(chosen.*).zuiClipboard.read(chosen, request, sink),
            };
        }
    };

    pub const zuiFileWatch = session_services.FileWatch(Host);
    pub const zuiOpenUrl = session_services.OpenUrl(Host);
    pub const zuiNotifications = session_services.Notifications(Host);
    pub const zuiFileDialogs = session_services.FileDialogs(Host);
    pub const zuiTimeZones = session_services.TimeZones(Host);

    /// Wins over `ZUI_HOST_BACKEND`. `init` reads each field above `backend`.
    forced_backend: ?Backend = null,
    /// Physical pixels per layout unit, in place of the display's.
    forced_scale: ?f32 = null,
    forced_bus_addresses: ?desktop_bus.Addresses = null,
    /// Answers services as a test says, so nothing shows or opens.
    service_fake: ?*services.ServiceFake = null,
    /// Acts as a desktop that blurs behind no window, to show the fallback.
    system_material_unavailable: bool = false,
    /// Wayland only. `init` then binds no blur manager.
    forced_blur_offers: ?material.BlurOffers = null,
    /// Wayland only. Treated as not offered, with those `ZUI_HOST_WAYLAND_IGNORE` names.
    ignored_wayland_globals: WaylandHost.IgnoredGlobals = .{},

    backend: union(Backend) { wayland: WaylandHost, x11: X11Host },

    /// Call before `init` on a host made from undefined memory.
    pub fn setFieldsToDefaults(self: *Host) void {
        field_defaults.setToDefaults(Host, self);
    }

    pub const Choice = enum { wayland_then_x11, wayland, x11 };

    pub fn choiceOf(variable: ?[]const u8) Choice {
        const named = variable orelse return .wayland_then_x11;
        const backend = std.meta.stringToEnum(Backend, named) orelse return .wayland_then_x11;
        return switch (backend) {
            .wayland => .wayland,
            .x11 => .x11,
        };
    }

    pub fn init(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        const choice: Choice = if (self.forced_backend) |backend| switch (backend) {
            .wayland => .wayland,
            .x11 => .x11,
        } else choiceOf(if (std.c.getenv(backend_variable)) |value| std.mem.span(value) else null);
        if (choice != .x11) {
            if (self.initWayland(io, options)) return else |err| switch (err) {
                error.NoWaylandDisplay, error.CompositorUnreachable => if (choice == .wayland or std.c.getenv("DISPLAY") == null) return err,
                else => return err,
            }
        }
        try self.initX11(io, options);
    }

    fn initWayland(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        self.backend = .{ .wayland = undefined };
        const chosen = &self.backend.wayland;
        chosen.setFieldsToDefaults();
        chosen.forced_scale = self.forced_scale;
        chosen.forced_bus_addresses = self.forced_bus_addresses;
        chosen.service_fake = self.service_fake;
        chosen.system_material_unavailable = self.system_material_unavailable;
        chosen.forced_blur_offers = self.forced_blur_offers;
        chosen.ignored_globals = self.ignored_wayland_globals;
        try chosen.init(io, options);
    }

    fn initX11(self: *Host, io: std.Io, options: zui.WindowOptions) !void {
        self.backend = .{ .x11 = undefined };
        const chosen = &self.backend.x11;
        chosen.setFieldsToDefaults();
        chosen.forced_scale = self.forced_scale;
        chosen.forced_bus_addresses = self.forced_bus_addresses;
        chosen.service_fake = self.service_fake;
        chosen.system_material_unavailable = self.system_material_unavailable;
        try chosen.init(io, options);
    }

    /// Call after the renderer's `deinit`: its EGL objects live on this display.
    pub fn deinit(self: *Host) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.deinit(),
        }
    }

    pub fn backendInUse(self: *const Host) Backend {
        return self.backend;
    }

    pub fn now(self: *const Host) zui.Instant {
        return switch (self.backend) {
            inline else => |*chosen| chosen.now(),
        };
    }

    pub fn zuiPoll(self: *Host, id: zui.WindowId, record: *zui.RecordBuilder) bool {
        return switch (self.backend) {
            inline else => |*chosen| chosen.zuiPoll(id, record),
        };
    }

    pub fn zuiWait(self: *Host, next: zui.NextFrame) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.zuiWait(next),
        }
    }

    pub fn desktopSession(self: *Host) *Session {
        return switch (self.backend) {
            inline else => |*chosen| chosen.desktopSession(),
        };
    }

    pub fn hasOpenWindow(self: *Host, id: zui.WindowId) bool {
        return switch (self.backend) {
            inline else => |*chosen| chosen.hasOpenWindow(id),
        };
    }

    pub fn zuiWaker(self: *Host) zui.Waker {
        return switch (self.backend) {
            inline else => |*chosen| chosen.zuiWaker(),
        };
    }

    /// Panics for a window that is not open.
    pub fn zuiSurface(self: *Host, id: zui.WindowId) zui.Surface {
        return switch (self.backend) {
            inline else => |*chosen| chosen.zuiSurface(id),
        };
    }

    pub fn zuiApply(self: *Host, id: zui.WindowId, requests: zui.HostRequests) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.zuiApply(id, requests),
        }
    }

    pub fn zuiFrameClock(self: *Host, id: zui.WindowId) zui.FrameClock {
        return switch (self.backend) {
            inline else => |*chosen| chosen.zuiFrameClock(id),
        };
    }

    pub fn zuiPresenting(self: *Host, id: zui.WindowId, frame: zui.PresentedFrame) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.zuiPresenting(id, frame),
        }
    }

    pub fn zuiOpenWindow(self: *Host, options: zui.WindowOptions) zui.OpenWindowError!zui.WindowId {
        return switch (self.backend) {
            inline else => |*chosen| chosen.zuiOpenWindow(options),
        };
    }

    pub fn zuiCloseWindow(self: *Host, id: zui.WindowId) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.zuiCloseWindow(id),
        }
    }

    pub fn zuiChromeRegions(self: *Host, id: zui.WindowId, regions: []const zui.ChromeRegion) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.zuiChromeRegions(id, regions),
        }
    }

    /// `position` is in surface coordinates, which are physical pixels on X11.
    /// Null where a press reaches zui.
    pub fn chromeKindAt(self: *Host, id: zui.WindowId, position: [2]f32) ?zui.ChromeKind {
        return switch (self.backend) {
            inline else => |*chosen| chosen.chromeKindAt(id, position),
        };
    }

    /// As of the window's last poll, or 1 for a window that is not open.
    pub fn surfaceCoordinatesPerUnit(self: *Host, id: zui.WindowId) f32 {
        return switch (self.backend) {
            inline else => |*chosen| chosen.surfaceCoordinatesPerUnit(id),
        };
    }

    /// Answers services through `fake` instead of the bus, from the next call on.
    pub fn fakeServices(self: *Host, fake: *services.ServiceFake) void {
        self.service_fake = fake;
        switch (self.backend) {
            inline else => |*chosen| chosen.fakeServices(fake),
        }
    }

    /// Acts as the main window's close button: its next poll returns false.
    pub fn close(self: *Host) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.close(),
        }
    }

    /// Asks the window manager to minimize the main window.
    pub fn minimize(self: *Host) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.minimize(),
        }
    }

    /// Asks the window manager to maximize or restore the main window.
    pub fn toggleMaximized(self: *Host) void {
        switch (self.backend) {
            inline else => |*chosen| chosen.toggleMaximized(),
        }
    }
};

test {
    _ = keys;
    _ = dbus;
    _ = desktop_bus;
    _ = locale;
    _ = @import("session.zig");
    _ = @import("frame_pacing.zig");
    _ = data_device;
    _ = text_input;
    _ = ibus;
    _ = file_watch;
    _ = @import("time_zones.zig");
    _ = services;
    _ = chrome;
    _ = x11_chrome;
    _ = x11_material;
    _ = material;
    _ = @import("cursor.zig");
    _ = @import("host_title_bar.zig");
    _ = @import("x11_host.zig");
    _ = @import("x11_selections.zig");
}

test "ZUI_HOST_BACKEND forces wayland or x11, and anything else leaves the choice to the compositor" {
    try std.testing.expectEqual(Host.Choice.wayland_then_x11, Host.choiceOf(null));
    try std.testing.expectEqual(Host.Choice.wayland, Host.choiceOf("wayland"));
    try std.testing.expectEqual(Host.Choice.x11, Host.choiceOf("x11"));
    try std.testing.expectEqual(Host.Choice.wayland_then_x11, Host.choiceOf("X11"));
    try std.testing.expectEqual(Host.Choice.wayland_then_x11, Host.choiceOf(""));
}

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");

const OffscreenHost = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn init(_: *OffscreenHost, _: std.Io, _: zui.WindowOptions) !void {}
    pub fn deinit(_: *OffscreenHost) void {}
    pub fn zuiPoll(_: *OffscreenHost, _: zui.WindowId, _: *zui.RecordBuilder) bool {
        return false;
    }
    pub fn zuiWaker(self: *OffscreenHost) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }
    pub fn zuiWait(_: *OffscreenHost, _: zui.NextFrame) void {}
    pub fn zuiSurface(_: *OffscreenHost, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1, 1 } });
    }
    pub fn zuiApply(_: *OffscreenHost, _: zui.WindowId, _: zui.HostRequests) void {}
    fn wake(_: *anyopaque) void {}
};

const SurfaceRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pixel_size: [2]u32 = .{ 0, 0 },

    pub fn init(self: *SurfaceRenderer, first_surface: zui.Surface) error{OutOfMemory}!void {
        self.pixel_size = first_surface.pixel_size;
    }
    pub fn zuiSubmit(_: *SurfaceRenderer, _: zui.Surface, _: anytype) !void {}
};

const Ui = zui.Context(zui_app.contextConfig(SurfaceRenderer, .{}));

const App = struct {
    pub const Host = OffscreenHost;
    pub const Renderer = SurfaceRenderer;

    pub fn zuiDeclare(_: *App, _: *Ui) void {}
};

comptime {
    _ = zui_app.Session(App);
}

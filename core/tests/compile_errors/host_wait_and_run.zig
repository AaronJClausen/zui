const std = @import("std");
const zui = @import("zui");

const Host = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiPoll(_: *Host, _: zui.WindowId, _: *zui.RecordBuilder) bool {
        return false;
    }
    pub fn zuiWaker(_: *Host) zui.Waker {
        return undefined;
    }
    pub fn zuiWait(_: *Host, _: zui.NextFrame) void {}
    pub fn zuiRun(_: *Host, _: std.Io, _: zui.WindowOptions, _: zui.Driver) !void {}
    pub fn zuiSurface(_: *Host, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1, 1 } });
    }
    pub fn zuiApply(_: *Host, _: zui.WindowId, _: zui.HostRequests) void {}
};

comptime {
    zui.checkHost(Host);
}

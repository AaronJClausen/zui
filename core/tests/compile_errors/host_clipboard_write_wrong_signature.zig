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

    pub fn zuiSurface(_: *Host, _: zui.WindowId) zui.Surface {
        return .offscreen(.{ .pixel_size = .{ 1, 1 } });
    }

    pub fn zuiApply(_: *Host, _: zui.WindowId, _: zui.HostRequests) void {}

    pub const zuiClipboard = struct {
        pub fn write(_: *Host, _: []const u8) void {}

        pub fn read(_: *Host, _: zui.ServiceRequest, _: zui.ServiceSink) zui.ServiceError!void {}
    };
};

comptime {
    zui.checkHost(Host);
}

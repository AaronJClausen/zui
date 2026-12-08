const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiStreamReport(_: *const Renderer, _: zui.StreamId) zui.StreamReport {
        return .{ .path = .pixels_copied, .reason = .cpu_producer };
    }
};

comptime {
    zui.checkRenderer(Renderer);
}

const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiExportStream(_: *Renderer, _: zui.StreamId) zui.StreamError!zui.StreamExport {
        return error.Unsupported;
    }
};

comptime {
    zui.checkRenderer(Renderer);
}

const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiMakeStream(_: *Renderer, _: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
        return error.Unsupported;
    }
};

comptime {
    zui.checkRenderer(Renderer);
}

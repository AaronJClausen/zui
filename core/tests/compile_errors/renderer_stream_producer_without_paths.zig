const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiStreamProducer(_: *Renderer, _: zui.StreamId) zui.StreamProducer {
        return .none;
    }
};

comptime {
    zui.checkRenderer(Renderer);
}

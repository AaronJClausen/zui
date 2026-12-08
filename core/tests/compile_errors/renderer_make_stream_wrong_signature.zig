const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_stream_paths: zui.StreamPaths = .initOne(.pixels_copied);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
    pub fn zuiMakeStream(_: *Renderer) void {}
};

comptime {
    zui.checkRenderer(Renderer);
}

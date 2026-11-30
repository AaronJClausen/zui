const zui = @import("zui");

const Renderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initMany(&.{ .wayland, .x11 });
    pub const zui_present_paths: zui.PresentPaths = .initOne(.host_buffers);

    pub fn zuiSubmit(_: *Renderer, _: zui.Surface, _: anytype) !void {}
};

comptime {
    zui.checkRenderer(Renderer);
}

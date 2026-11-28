const zui = @import("zui");
const zui_review = @import("zui_review");

const OffscreenRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *OffscreenRenderer, _: zui.Surface, _: anytype) !void {}
};

comptime {
    _ = zui_review.Text(u16, OffscreenRenderer);
}

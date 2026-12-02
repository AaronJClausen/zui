const zui = @import("zui");
const zui_profile_viewer = @import("zui_profile_viewer");

const OffscreenRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *OffscreenRenderer, _: zui.Surface, _: anytype) !void {}
};

comptime {
    _ = zui_profile_viewer.Text(u16, OffscreenRenderer);
}

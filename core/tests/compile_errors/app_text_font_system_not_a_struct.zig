const zui = @import("zui");
const zui_app = @import("zui_app");

const OffscreenRenderer = struct {
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);

    pub fn zuiSubmit(_: *OffscreenRenderer, _: zui.Surface, _: anytype) !void {}
};

const Typeface = enum { regular };
const unused_glyphs = struct {};

comptime {
    _ = zui_app.Text(u16, OffscreenRenderer, Typeface, unused_glyphs, "zui_gallery", "the gallery's");
}

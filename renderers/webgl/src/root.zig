const builtin = @import("builtin");

const renderer = @import("renderer.zig");
pub const Renderer = renderer.Renderer;
pub const RendererOn = renderer.RendererOn;
pub const BrowserPage = renderer.BrowserPage;
pub const DrawnFrame = renderer.DrawnFrame;
pub const DrawnBatch = renderer.DrawnBatch;
pub const DrawnMaterial = renderer.DrawnMaterial;
pub const DrawnBackdropBlur = renderer.DrawnBackdropBlur;
pub const DrawnBlurTap = renderer.DrawnBlurTap;
pub const Image = renderer.Image;
pub const Material = renderer.Material;

test {
    _ = renderer;
    if (comptime !builtin.cpu.arch.isWasm()) _ = @import("conformance.zig");
}

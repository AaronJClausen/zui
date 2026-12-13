const renderer = @import("renderer.zig");
const image_table = @import("image_table.zig");

pub const Renderer = renderer.Renderer;
pub const RendererWith = renderer.RendererWith;
pub const Options = renderer.Options;
pub const Presentation = renderer.Presentation;
pub const PresentedPixels = renderer.PresentedPixels;
pub const ImageCapacities = image_table.ImageCapacities;
pub const ImageTable = image_table.ImageTable;

test {
    _ = @import("tests.zig");
}

const renderer = @import("renderer.zig");
const image_table = @import("image_table.zig");

pub const Renderer = renderer.Renderer;
pub const RendererWith = renderer.RendererWith;
pub const Options = renderer.Options;
pub const Presentation = renderer.Presentation;
pub const StreamLimit = renderer.StreamLimit;
pub const StreamRefusal = renderer.StreamRefusal;
pub const PresentedPixels = renderer.PresentedPixels;
pub const ImageCapacities = image_table.ImageCapacities;
pub const ImageTable = image_table.ImageTable;

/// The Wayland client bindings the renderer loads at run time, which its test windows share.
pub const wayland = @import("wayland.zig");
/// The run-time loading of a shared library's functions, which the Wayland bindings and the test windows share.
pub const library = @import("library.zig");

test {
    _ = @import("tests.zig");
}

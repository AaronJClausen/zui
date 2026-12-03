//! The CPU renderer: zui's CPU reference drawing every frame and
//! presenting it into a window with the platform's own 2D call, for a
//! machine where no GPU backend starts.
//!
//! ```zig
//! const zui_cpu_renderer = @import("zui_cpu_renderer");
//! const App = struct {
//!     pub const Host = zui_host.Host;
//!     pub const Renderer = zui_cpu_renderer.Renderer;
//!     pub const Text = zui_truetype.Text;
//! };
//! ```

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

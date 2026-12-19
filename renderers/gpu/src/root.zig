//! zui's GPU renderer: frames built by `zui_draw`, drawn by the first backend
//! that starts, or by the CPU renderer.
//!
//! ```zig
//! const zui_gpu_renderer = @import("zui_gpu_renderer");
//! const Ui = zui.Context(zui_app.contextConfig(zui_gpu_renderer.Default, .{ .Text = zui_truetype.Text }));
//! var renderer: zui_gpu_renderer.Default = .{};
//! try renderer.init(.{ .gpa = gpa, .io = io, .surface = null }, &text);
//! defer renderer.deinit();
//! ```

const builtin = @import("builtin");
const zui_gpu = @import("zui_gpu");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_gl = @import("zui_gpu_gl");
const zui_gpu_vulkan = @import("zui_gpu_vulkan");
const renderer = @import("renderer.zig");

pub const Renderer = renderer.Renderer;
pub const Options = renderer.Options;
pub const MaterialTarget = renderer.MaterialTarget;
pub const StreamCapacities = @import("streams.zig").StreamCapacities;
pub const StreamLimit = @import("streams.zig").StreamLimit;
pub const StreamRefusal = @import("streams.zig").StreamRefusal;
pub const FrameCounts = renderer.FrameCounts;
pub const DrawingThrough = renderer.DrawingThrough;
pub const ReportText = renderer.ReportText;
/// What an `.scrgb_fp16` window's SDR white is presented at, as the renderer reads it.
pub const SdrWhite = @import("sdr_white.zig").SdrWhite;

/// This target's backends, in the order they are tried: Direct3D 12, then
/// Vulkan, on Windows; Vulkan, then OpenGL, then OpenGL ES, on Linux;
/// OpenGL, then OpenGL ES, elsewhere, where EGL opens.
pub const default_backends: []const type = switch (builtin.os.tag) {
    .windows => &.{ zui_gpu_direct3d.Direct3D12, zui_gpu_vulkan.Vulkan },
    .linux => &.{ zui_gpu_vulkan.Vulkan, zui_gpu_gl.OpenGl, zui_gpu_gl.OpenGlEs },
    else => &.{ zui_gpu_gl.OpenGl, zui_gpu_gl.OpenGlEs },
};

/// `Renderer` on `default_backends`, its one material zui's pattern material,
/// which `zui_gpu.Material.PatternMaterial` names.
pub const Default = Renderer(.{ .backends = default_backends, .materials = &.{zui_gpu.pipelines.patternMaterial(.color)} });

test {
    _ = renderer;
    _ = @import("drawing_pipelines.zig");
    _ = @import("streams.zig");
    _ = @import("sdr_white.zig");
    _ = @import("backend_switch.zig");
    _ = @import("backend_memory.zig");
    _ = @import("tests.zig");
}

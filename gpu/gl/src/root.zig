//! zui's GPU backend on OpenGL 3.3 core, through EGL opened at run time.
//!
//! ```zig
//! const zui_gpu_gl = @import("zui_gpu_gl");
//! var gpu: zui_gpu.Gpu(.{zui_gpu_gl.OpenGl}) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! ```

pub const OpenGl = @import("open_gl.zig").OpenGl;
/// Where an `OpenGl`'s context was made.
pub const Platform = @import("egl.zig").Platform;

test {
    _ = @import("gl.zig");
    _ = @import("egl.zig");
    _ = @import("message.zig");
    _ = @import("tests.zig");
}

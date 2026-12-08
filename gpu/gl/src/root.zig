//! zui's GPU backends on OpenGL 3.3 core and OpenGL ES 3.0, through EGL
//! opened at run time.
//!
//! ```zig
//! const zui_gpu_gl = @import("zui_gpu_gl");
//! var gpu: zui_gpu.Gpu(.{ zui_gpu_gl.OpenGl, zui_gpu_gl.OpenGlEs }) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! ```

pub const OpenGl = @import("open_gl.zig").OpenGl;
pub const OpenGlEs = @import("open_gl.zig").OpenGlEs;
pub const PictureProducer = @import("picture_producer.zig").PictureProducer;
/// Where an `OpenGl`'s or `OpenGlEs`'s context was made.
pub const Platform = @import("egl.zig").Platform;

test {
    _ = @import("gl.zig");
    _ = @import("egl.zig");
    _ = @import("message.zig");
    _ = @import("tests.zig");
    _ = @import("tests.zig").on_opengl;
    _ = @import("tests.zig").on_opengl_es;
}

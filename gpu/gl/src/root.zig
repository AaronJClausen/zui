pub const OpenGl = @import("open_gl.zig").OpenGl;
pub const OpenGlEs = @import("open_gl.zig").OpenGlEs;
pub const PictureProducer = @import("picture_producer.zig").PictureProducer;
/// Where the context's display came from.
pub const Platform = @import("egl.zig").Platform;

test {
    _ = @import("gl.zig");
    _ = @import("egl.zig");
    _ = @import("message.zig");
    _ = @import("tests.zig");
    _ = @import("tests.zig").on_opengl;
    _ = @import("tests.zig").on_opengl_es;
}

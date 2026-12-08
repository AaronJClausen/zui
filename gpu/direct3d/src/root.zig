//! zui's GPU backend on Direct3D 12, loaded at run time.
//!
//! ```zig
//! const zui_gpu_direct3d = @import("zui_gpu_direct3d");
//! var gpu: zui_gpu.Gpu(.{ zui_gpu_direct3d.Direct3D12, zui_gpu.Recording(.{}) }) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! ```

const direct3d12 = @import("direct3d12.zig");

pub const Direct3D12 = direct3d12.Direct3D12;
pub const PictureProducer = @import("picture_producer.zig").PictureProducer;
pub const forced_adapter_variable = direct3d12.forced_adapter_variable;

test {
    _ = @import("d3d12.zig");
    _ = @import("message.zig");
    _ = @import("tests.zig");
}

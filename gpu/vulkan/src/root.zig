//! zui's GPU backend on Vulkan 1.3, loaded at run time.
//!
//! ```zig
//! const zui_gpu_vulkan = @import("zui_gpu_vulkan");
//! var gpu: zui_gpu.Gpu(.{ zui_gpu_vulkan.Vulkan, zui_gpu.Recording(.{}) }) = .{};
//! try gpu.start(gpa, .{ .pipelines = &drawing_pipelines });
//! defer gpu.stop();
//! ```

pub const Vulkan = @import("vulkan.zig").Vulkan;
pub const PictureProducer = @import("picture_producer.zig").PictureProducer;

test {
    _ = @import("vk.zig");
    _ = @import("vulkan.zig");
    _ = @import("message.zig");
    _ = @import("tests.zig");
}

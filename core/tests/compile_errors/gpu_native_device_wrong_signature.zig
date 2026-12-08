const std = @import("std");
const zui = @import("zui");
const gpu = @import("gpu_vocabulary.zig");

const Backend = struct {
    pub const zui_api: gpu.Api = .vulkan;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
    pub const zui_sharing: gpu.SharingKinds = .initOne(.within_device);

    pub fn zuiStart(_: *Backend, _: std.mem.Allocator, _: *const gpu.StartOptions) gpu.StartError!void {}
    pub fn zuiStop(_: *Backend) void {}
    pub fn zuiCapabilities(_: *const Backend) gpu.Capabilities {
        return .{};
    }
    pub fn zuiCreatePipeline(_: *Backend, _: gpu.Pipeline, _: *const gpu.PipelineDescription) gpu.PipelineError!void {}
    pub fn zuiCreateTexture(_: *Backend, _: gpu.Texture, _: gpu.TextureDescription) gpu.ResourceError!void {}
    pub fn zuiWriteTexture(_: *Backend, _: gpu.Texture, _: gpu.PixelRegion, _: []const u8) gpu.WriteError!void {}
    pub fn zuiDestroyTexture(_: *Backend, _: gpu.Texture) void {}
    pub fn zuiCreateBuffer(_: *Backend, _: gpu.Buffer, _: gpu.BufferDescription) gpu.ResourceError!void {}
    pub fn zuiWriteBuffer(_: *Backend, _: gpu.Buffer, _: u32, _: []const u8) gpu.WriteError!void {}
    pub fn zuiDestroyBuffer(_: *Backend, _: gpu.Buffer) void {}
    pub fn zuiCreateSwapchain(_: *Backend, _: gpu.Swapchain, _: zui.Surface, _: gpu.SwapchainDescription) gpu.SwapchainError!void {}
    pub fn zuiResizeSwapchain(_: *Backend, _: gpu.Swapchain, _: [2]u32) gpu.SwapchainError!void {}
    pub fn zuiDestroySwapchain(_: *Backend, _: gpu.Swapchain) void {}
    pub fn zuiExecute(_: *Backend, _: []const gpu.Pass) gpu.ExecuteError!void {}
    pub fn zuiPresent(_: *Backend, _: gpu.Swapchain) gpu.PresentError!void {}
    pub fn zuiReadTexture(_: *Backend, _: gpu.Texture, _: gpu.PixelRegion, _: []u8) gpu.ReadError!void {}
    pub fn zuiCreateFence(_: *Backend, _: gpu.Fence) gpu.ResourceError!void {}
    pub fn zuiDestroyFence(_: *Backend, _: gpu.Fence) void {}
    pub fn zuiFenceCompleted(_: *Backend, _: gpu.Fence) u64 {
        return 0;
    }
    pub fn zuiNativeDevice(_: *const Backend) gpu.NativeDevice {
        return .recording;
    }
};

comptime {
    zui.checkGpu(Backend, gpu);
}

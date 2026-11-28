const std = @import("std");
const zui = @import("zui");
const gpu = @import("gpu_vocabulary.zig");

const Backend = struct {
    pub const zui_api: gpu.Api = .vulkan;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
};

comptime {
    zui.checkGpu(Backend, gpu);
}

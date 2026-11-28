const zui = @import("zui");
const gpu = @import("gpu_vocabulary.zig");

comptime {
    zui.checkGpu(u8, gpu);
}

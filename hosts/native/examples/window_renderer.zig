const std = @import("std");
const zui = @import("zui");

/// The renderer the tour and the test card draw this host's windows with.
pub const WindowRenderer = GpuRenderer;

/// The name the tour and the test card show `WindowRenderer` by.
pub const name = "gpu";

/// `zui_gpu_renderer.Default` as `zui_app` opens one on this host, with
/// the frames that left a command out counted for the tour's strip, and
/// the draws and bytes each frame sent the GPU logged when it stops, or
/// the frames the CPU renderer drew where no backend started.
const GpuRenderer = struct {
    const zui_gpu_renderer = @import("zui_gpu_renderer");
    const Gpu = zui_gpu_renderer.Default;

    pub const zui_surfaces = Gpu.zui_surfaces;
    pub const zui_commands = Gpu.zui_commands;
    pub const zui_corner_shapes = Gpu.zui_corner_shapes;
    pub const zui_extended_color = Gpu.zui_extended_color;
    pub const zui_output_formats = Gpu.zui_output_formats;
    pub const zui_render_thread = Gpu.zui_render_thread;
    pub const ImageHandle = Gpu.ImageHandle;
    pub const ImagePixels = Gpu.ImagePixels;
    pub const MaterialHandle = Gpu.MaterialHandle;

    gpu: Gpu = .{},
    /// What each frame's target is cleared to.
    clear_color: zui.Color = .black,
    /// Frames whose scene left a command out because a capacity was full,
    /// by the name the tour and the review count it under.
    layer_overflows: u32 = 0,
    sent: Sent = .{},

    /// What every frame drawn sent the GPU, in all and at most in one.
    const Sent = struct {
        frames: u64 = 0,
        draws: u64 = 0,
        most_draws: u32 = 0,
        bytes_uploaded: u64 = 0,
        most_bytes_uploaded: usize = 0,

        fn add(sent: *Sent, frame: zui_gpu_renderer.FrameCounts) void {
            sent.frames += 1;
            sent.draws += frame.draws;
            sent.most_draws = @max(sent.most_draws, frame.draws);
            sent.bytes_uploaded += frame.bytes_uploaded;
            sent.most_bytes_uploaded = @max(sent.most_bytes_uploaded, frame.bytes_uploaded);
        }
    };

    pub fn init(self: *GpuRenderer, setup: zui.RendererSetup, text: anytype) !void {
        self.* = .{};
        try self.gpu.init(setup, text);
    }

    pub fn deinit(self: *GpuRenderer) void {
        const sent = self.sent;
        if (self.gpu.drawing_through == .cpu_renderer) {
            std.log.info("the CPU renderer drew {d} frames, as no GPU backend started", .{sent.frames});
        } else if (sent.frames > 0) std.log.info("the GPU renderer drew {d} frames: {d} draws ({d} at most in a frame), {d} bytes uploaded ({d} at most in a frame)", .{
            sent.frames, sent.draws, sent.most_draws, sent.bytes_uploaded, sent.most_bytes_uploaded,
        });
        self.gpu.deinit();
    }

    pub fn zuiSubmit(self: *GpuRenderer, surface: zui.Surface, frame: anytype) !void {
        self.gpu.clear_color = self.clear_color;
        try self.gpu.zuiSubmit(surface, frame);
        self.layer_overflows = self.gpu.frames_left_out;
        self.sent.add(self.gpu.last_frame);
    }

    pub fn zuiAttachSurface(self: *GpuRenderer, surface: zui.Surface) !void {
        try self.gpu.zuiAttachSurface(surface);
    }

    pub fn zuiDetachSurface(self: *GpuRenderer, surface: zui.Surface) void {
        self.gpu.zuiDetachSurface(surface);
    }

    pub fn glyphOverflows(self: *const GpuRenderer) u32 {
        return self.gpu.glyphOverflows();
    }

    pub fn presentsAlpha(self: *GpuRenderer, surface: zui.Surface) bool {
        return self.gpu.presentsAlpha(surface);
    }

    pub fn makeImage(self: *GpuRenderer, pixels: ImagePixels) !ImageHandle {
        return self.gpu.makeImage(pixels);
    }

    pub fn destroyImage(self: *GpuRenderer, image: ImageHandle) void {
        self.gpu.destroyImage(image);
    }
};

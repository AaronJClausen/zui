const std = @import("std");
const zui = @import("zui");

pub const WindowRenderer = GpuRenderer;

pub const name = "gpu";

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
    clear_color: zui.Color = .black,
    /// The tour, test card and review read this field by name.
    layer_overflows: u32 = 0,
    sent: Sent = .{},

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
        self.layer_overflows = self.gpu.frames_over_scene_capacity;
        self.sent.add(self.gpu.last_frame);
    }

    pub fn zuiAttachSurface(self: *GpuRenderer, surface: zui.Surface) !void {
        try self.gpu.zuiAttachSurface(surface);
    }

    pub fn zuiDetachSurface(self: *GpuRenderer, surface: zui.Surface) void {
        self.gpu.zuiDetachSurface(surface);
    }

    /// The last frame drawn for the surface of `window`, read back whole into
    /// `into`, rows from the top, premultiplied: 4 bytes a pixel, or 4 half
    /// floats from an `.scrgb_fp16` surface.
    pub fn readFrame(self: *GpuRenderer, window: zui.WindowId, into: []u8) !void {
        return self.gpu.readFrame(window, into);
    }

    /// The last frame drawn for `surface` as `readFrame` gives an SDR one,
    /// whatever its format. Brighter than SDR white is white.
    pub fn readFrameInSdr(self: *GpuRenderer, gpa: std.mem.Allocator, surface: zui.Surface, into: [][4]u8) !void {
        if (surface.format == .sdr or self.gpu.drawing_through == .cpu_renderer) return self.readFrame(surface.window, std.mem.sliceAsBytes(into));
        const half_floats = try gpa.alloc([4]f16, into.len);
        defer gpa.free(half_floats);
        try self.readFrame(surface.window, std.mem.sliceAsBytes(half_floats));
        for (into, half_floats) |*levels, texel| {
            for (levels, texel) |*level, value| level.* = @intFromFloat(@round(std.math.clamp(@as(f32, value), 0, 1) * 255));
        }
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

const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_glyphs = @import("zui_glyphs");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const zui_gpu_webgl = @import("zui_gpu_webgl");

/// The browser's renderer: `zui_gpu_renderer` on `zui_gpu_webgl.WebGl2`,
/// drawing each frame through the drawing stage's GLSL ES pipelines into
/// the page's canvas that a `.web` surface names. The realm that
/// instantiates the module lends the backend the canvas first, by
/// `registerCanvas(id, canvas)` from `webgl2_backend.mjs`.
///
/// A WebGL context the browser takes away loses the device: frames
/// submitted while it is lost are dropped, and the surface attached again
/// once the context comes back starts the backend anew on its canvas.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_webgl.Renderer, .{ .Text = zui_truetype.Text }));
/// var renderer: zui_webgl.Renderer = .{};
/// const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 1280, 720 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 0 } } } };
/// try renderer.init(.{ .gpa = gpa, .io = io, .surface = canvas }, &text);
/// defer renderer.deinit();
/// try renderer.zuiSubmit(canvas, ui.endFrame());
/// ```
///
/// Its one material is zui's pattern material, the first, which
/// `zui_gpu.Material.PatternMaterial` names.
pub const Renderer = RendererWith(.{ .backends = &.{zui_gpu_webgl.WebGl2}, .materials = &.{zui_gpu.pipelines.patternMaterial(.color)} });

/// The browser's renderer built with `options`: the application's
/// materials, made with GLSL ES code, as `.materials`, or other backends,
/// the first that starts drawing.
///
/// ```zig
/// const Renderer = zui_webgl.RendererWith(.{ .backends = &.{zui_gpu_webgl.WebGl2}, .materials = &.{aurora} });
/// ```
pub fn RendererWith(comptime options: zui_gpu_renderer.Options) type {
    return struct {
        const Self = @This();

        /// What draws every frame, and starts again after a lost device.
        pub const Drawing = zui_gpu_renderer.Renderer(options);

        pub const zui_surfaces = Drawing.zui_surfaces;
        pub const zui_commands = Drawing.zui_commands;
        pub const zui_corner_shapes = Drawing.zui_corner_shapes;
        pub const zui_extended_color = Drawing.zui_extended_color;
        /// A canvas's drawing buffer holds SDR alone.
        pub const zui_output_formats: zui.OutputFormats = .initOne(.sdr);
        pub const zui_stream_paths = Drawing.zui_stream_paths;
        pub const ImageHandle = Drawing.ImageHandle;
        pub const ImagePixels = Drawing.ImagePixels;
        pub const MaterialHandle = Drawing.MaterialHandle;

        drawing: Drawing = .{},
        fonts: zui_glyphs.Fonts = .none,
        /// Frames dropped since `init` because the device was lost.
        frames_dropped_while_lost: u32 = 0,
        /// Times the backend started again on a surface given back after
        /// its device was lost.
        restarts_after_loss: u32 = 0,

        /// Starts the first of the backends that starts, on `setup.surface`'s
        /// canvas when it names one, reserving everything a frame needs.
        /// `text` is the frames' text contract, or anything
        /// `zui_glyphs.Fonts.of` erases, and must outlive the renderer.
        pub fn init(self: *Self, setup: zui.RendererSetup, text: anytype) !void {
            self.* = .{ .fonts = .of(text) };
            try self.drawing.init(setup, &self.fonts);
        }

        pub fn deinit(self: *Self) void {
            self.drawing.deinit();
        }

        /// Draws `frame` into `surface` and presents it; a frame drawn on a
        /// lost device is dropped and counted.
        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            self.drawing.zuiSubmit(surface, frame) catch |err| switch (err) {
                error.DeviceLost => self.frames_dropped_while_lost +%= 1,
                else => |other| return other,
            };
        }

        /// A surface given back, as after a lost WebGL context: on a device
        /// found lost, the backend is stopped and started again on it, in
        /// the memory `init` reserved.
        pub fn zuiAttachSurface(self: *Self, surface: zui.Surface) !void {
            if (!self.drawing.gpu.lost()) {
                self.drawing.zuiAttachSurface(surface) catch |err| switch (err) {
                    error.DeviceLost => return self.restartOn(surface),
                    else => |other| return other,
                };
                return;
            }
            return self.restartOn(surface);
        }

        fn restartOn(self: *Self, surface: zui.Surface) !void {
            try self.drawing.restartBackend(surface);
            self.restarts_after_loss +%= 1;
        }

        pub fn zuiDetachSurface(self: *Self, surface: zui.Surface) void {
            self.drawing.zuiDetachSurface(surface);
        }

        /// An image of `pixels`, sRGB-encoded with straight alpha, for the
        /// frames' `image` commands, until `destroyImage`.
        pub fn makeImage(self: *Self, pixels: zui_gpu.ImagePixels) !zui_gpu.Image {
            return self.drawing.makeImage(pixels);
        }

        /// Replaces `region` of `image` with `rgba`, as `makeImage` takes it.
        pub fn updateImage(self: *Self, image: zui_gpu.Image, region: zui_gpu.PixelRegion, rgba: []const u8) !void {
            return self.drawing.updateImage(image, region, rgba);
        }

        /// Frees `image`, which no frame drawn after it may name.
        pub fn destroyImage(self: *Self, image: zui_gpu.Image) void {
            self.drawing.destroyImage(image);
        }

        /// A content stream whose `.cpu` producer's pixels are copied into a
        /// texture.
        pub fn zuiMakeStream(self: *Self, stream_options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            return self.drawing.zuiMakeStream(stream_options);
        }

        /// Frees the stream's memory, once its producer has made its last
        /// call.
        pub fn zuiDestroyStream(self: *Self, stream: zui.StreamId) void {
            self.drawing.zuiDestroyStream(stream);
        }

        pub fn zuiStreamProducer(self: *Self, stream: zui.StreamId) zui.StreamProducer {
            return self.drawing.zuiStreamProducer(stream);
        }

        pub fn zuiExportStream(self: *Self, stream: zui.StreamId) zui.StreamError!zui.StreamExport {
            return self.drawing.zuiExportStream(stream);
        }

        pub fn zuiStreamReport(self: *const Self, stream: zui.StreamId) zui.StreamReport {
            return self.drawing.zuiStreamReport(stream);
        }

        /// Since `init`, the frames whose scene left a command out because
        /// a capacity was full, and the backdrop blurs drawn as their tint
        /// alone because the frame's blurs were.
        pub fn sceneOverflows(self: *const Self) u32 {
            return self.drawing.frames_over_scene_capacity +% self.drawing.backdrop_blurs_lowered;
        }

        /// Since `init`, how often a frame left glyphs out because the
        /// atlas was full, and glyphs that could not be rasterized or were
        /// too large for it.
        pub fn glyphOverflows(self: *const Self) u32 {
            return self.drawing.glyphOverflows();
        }

        /// What the last frame sent the GPU.
        pub fn lastFrame(self: *const Self) zui_gpu_renderer.FrameCounts {
            return self.drawing.last_frame;
        }
    };
}

const testing = std.testing;
const Recording = zui_gpu.Recording(.{ .memory_bytes = 16 << 20 });
const OnRecording = RendererWith(.{ .backends = &.{Recording} });

const FixedWidthText = struct {
    pub fn zuiMeasure(_: *FixedWidthText, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * 8, key.size };
    }
};

const TestUi = zui.Context(.{
    .Text = FixedWidthText,
    .commands = OnRecording.zui_commands,
    .extended_color = OnRecording.zui_extended_color,
    .corner_shapes = OnRecording.zui_corner_shapes,
    .ImageHandle = OnRecording.ImageHandle,
    .MaterialHandle = OnRecording.MaterialHandle,
    .limits = .{ .max_elements = 8 },
});

test "the renderer keeps the renderer contract, and draws the page's canvas" {
    comptime zui.checkRenderer(Renderer);
    comptime zui.checkRenderer(OnRecording);
    try testing.expect(Renderer.zui_surfaces.contains(.web));
    try testing.expect(Renderer.zui_stream_paths.eql(.initOne(.pixels_copied)));
}

test "a frame on a lost device is dropped, and the surface given back starts the backend again in the memory init reserved" {
    var renderer: OnRecording = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = .failing, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    var text: FixedWidthText = .{};
    var ui: TestUi = try .init(testing.allocator, .failing, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 20, 10 } } });
    ui.box(.{ .decoration = .{ .background = .rgb(0x336699) }, .layout = .{ .sizing = .{ .width = .fixed(20), .height = .fixed(10) } } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    const surface: zui.Surface = .offscreen(.{ .pixel_size = .{ 20, 10 } });

    try renderer.zuiSubmit(surface, frame);
    try testing.expect(renderer.lastFrame().draws > 0);
    const passes_reserved = renderer.drawing.passes.ptr;
    renderer.drawing.gpu.backendAt(0).?.loseDevice();
    try renderer.zuiSubmit(surface, frame);
    try testing.expectEqual(1, renderer.frames_dropped_while_lost);

    renderer.zuiDetachSurface(surface);
    try renderer.zuiAttachSurface(surface);
    try testing.expectEqual(1, renderer.restarts_after_loss);
    try testing.expectEqual(passes_reserved, renderer.drawing.passes.ptr);
    try renderer.zuiSubmit(surface, frame);
    try testing.expectEqual(1, renderer.frames_dropped_while_lost);
    var pixels: [20 * 10 * 4]u8 = undefined;
    try renderer.drawing.readFrame(.main, &pixels);
    try testing.expectEqual(0, renderer.sceneOverflows());
}

const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const SceneMemoryOf = @import("scene_memory.zig").SceneMemoryOf;
const scene_builder = @import("scene_builder.zig");
const reference = @import("reference.zig");
const Diagnostics = @import("diagnostics.zig").Diagnostics;
const PixelStreams = @import("pixel_streams.zig").PixelStreams;
const StreamCapacities = @import("pixel_streams.zig").StreamCapacities;

/// An offscreen renderer whose pixels are identical on every machine and
/// optimize mode; text sits on the pixel grid.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_draw.CpuRenderer, .{ .Text = MyText }));
/// var renderer: zui_draw.CpuRenderer = try .init(gpa, &text, .{ .target_size_limit = .{ 640, 384 } });
/// defer renderer.deinit(gpa);
/// try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
/// const drawn = renderer.sdrTarget(); // its texels, premultiplied, the top row first
/// ```
pub const CpuRenderer = CpuRendererWith(.{});

/// `CpuRenderer` with a deliberate mistake, for testing a suite.
pub fn CpuRendererWith(comptime draw_options: reference.DrawOptions) type {
    return CpuRendererOf(void, draw_options);
}

/// `CpuRenderer` whose image handles are `Images.Handle`, resolved by `fn
/// imageOf(images: Images, handle: Images.Handle) reference.Image`;
/// `Images` void draws `reference.Image`s.
///
/// ```zig
/// const SolidImages = struct {
///     pub const Handle = zui_gpu.Image;
///     texels: *const [16 * 16][4]u8,
///     pub fn imageOf(images: SolidImages, _: Handle) zui_draw.reference.Image {
///         return .{ .width = 16, .height = 16, .texels = images.texels };
///     }
/// };
/// var renderer: zui_draw.CpuRendererOf(SolidImages, .{}) = try .init(gpa, &text, .{});
/// renderer.images = .{ .texels = &red_texels };
/// ```
pub fn CpuRendererOf(comptime Images: type, comptime draw_options: reference.DrawOptions) type {
    return struct {
        const Self = @This();
        const Memory = SceneMemoryOf(ImageHandle, true);

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur, .transform, .path });
        pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
        pub const zui_extended_color = true;
        pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
        pub const zui_stream_paths: zui.StreamPaths = .initOne(.pixels_copied);
        pub const ImageHandle = if (Images == void) reference.Image else Images.Handle;
        pub const glyph_placement: zui_glyphs.Placement = .pixel_grid;

        pub const Options = struct {
            target_size_limit: [2]u32 = .{ 1440, 900 },
            /// A surface of a format not reserved is refused.
            output_formats: zui.OutputFormats = .initOne(.sdr),
            capacities: scene_builder.Capacities = .{},
            streams: StreamCapacities = .{},
        };

        clear_color: zui.Color = .black,
        fonts: zui_glyphs.Fonts,
        /// Set after `init`.
        images: Images = if (Images == void) {} else undefined,
        storage: Memory,
        streams: PixelStreams,
        sdr_texels: [][4]u8,
        half_float_texels: [][4]f16,
        blurred_rows: []reference.BlurredTexel,
        target_size_limit: [2]u32,
        drawn_size: [2]u32 = .{ 0, 0 },
        drawn_format: zui.OutputFormat = .sdr,
        diagnostics: Diagnostics = .{},

        /// Nothing is allocated after `init`; `text` must outlive the renderer.
        pub fn init(gpa: std.mem.Allocator, text: anytype, options: Options) error{OutOfMemory}!Self {
            const texel_count = @as(usize, options.target_size_limit[0]) * options.target_size_limit[1];
            const sdr_texels = try gpa.alloc([4]u8, if (options.output_formats.contains(.sdr)) texel_count else 0);
            errdefer gpa.free(sdr_texels);
            const half_float_texels = try gpa.alloc([4]f16, if (options.output_formats.contains(.scrgb_fp16)) texel_count else 0);
            errdefer gpa.free(half_float_texels);
            const blurred_rows = try gpa.alloc(reference.BlurredTexel, reference.blurredTexelCount(options.target_size_limit[0], options.target_size_limit[1]));
            errdefer gpa.free(blurred_rows);
            var streams: PixelStreams = try .init(gpa, options.streams);
            errdefer streams.deinit(gpa);
            return .{
                .fonts = .of(text),
                .streams = streams,
                .storage = try .init(gpa, options.capacities),
                .sdr_texels = sdr_texels,
                .half_float_texels = half_float_texels,
                .blurred_rows = blurred_rows,
                .target_size_limit = options.target_size_limit,
            };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.storage.deinit(gpa);
            self.streams.deinit(gpa);
            gpa.free(self.blurred_rows);
            gpa.free(self.half_float_texels);
            gpa.free(self.sdr_texels);
        }

        pub fn zuiMakeStream(self: *Self, options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            return self.streams.make(options);
        }

        pub fn zuiDestroyStream(self: *Self, stream: zui.StreamId) void {
            self.streams.destroy(stream);
        }

        pub fn zuiStreamProducer(self: *Self, stream: zui.StreamId) zui.StreamProducer {
            return self.streams.producer(stream);
        }

        /// Always `error.Unsupported`: its streams' memory is this
        /// process's.
        pub fn zuiExportStream(_: *Self, _: zui.StreamId) zui.StreamError!zui.StreamExport {
            return error.Unsupported;
        }

        pub fn zuiStreamReport(self: *const Self, stream: zui.StreamId) zui.StreamReport {
            return self.streams.report(stream);
        }

        const Sampled = struct {
            images: Images,
            streams: *const PixelStreams,

            pub fn imageOf(sampled: Sampled, handle: ImageHandle) reference.Image {
                return if (Images == void) handle else sampled.images.imageOf(handle);
            }

            pub fn streamFrameOf(sampled: Sampled, stream: zui.StreamId) ?reference.Image {
                return sampled.streams.frameOf(stream);
            }
        };

        /// `frame` is a `*const Ui.Frame`.
        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            return self.drawFrame(surface, frame, null);
        }

        /// `zuiSubmit`, then marks what drew each pixel in `kinds`, which holds
        /// at least the surface's pixels.
        pub fn submitMarkingKinds(self: *Self, surface: zui.Surface, frame: anytype, kinds: []reference.PixelKinds) !void {
            return self.drawFrame(surface, frame, kinds);
        }

        fn drawFrame(self: *Self, surface: zui.Surface, frame: anytype, kinds: ?[]reference.PixelKinds) !void {
            if (surface.kind() != .offscreen) return error.UnsupportedSurface;
            const size = surface.pixel_size;
            if (size[0] > self.target_size_limit[0] or size[1] > self.target_size_limit[1]) return error.TargetTooLarge;
            const commands = frame.commands();
            const RenderCommand = @typeInfo(@TypeOf(commands)).pointer.child;
            self.streams.beginFrame(surface.window, commands, frame.params);
            defer self.streams.endFrame();
            const sampled: Sampled = .{ .images = self.images, .streams = &self.streams };
            const Builder = scene_builder.SceneBuilder(RenderCommand);
            const builder = self.storage.builder(Builder);
            const device: scene_builder.Device = .{ .extended_range = surface.format == .scrgb_fp16, .materials = false, .backdrop_blurs = true, .paths = true };
            if (Builder.draws_paths) builder.buildWithPaths(commands, frame.textDecorations(), frame.paths(), frame.params, &self.fonts, device) else builder.build(commands, frame.textDecorations(), frame.params, &self.fonts, device);
            const scene = builder.scene();
            self.diagnostics = scene.diagnostics;
            self.diagnostics.streams.addReportsOf(self);
            switch (surface.format) {
                inline else => |format| {
                    const target = self.targetOf(format, size) orelse return error.OutputFormatNotReserved;
                    reference.clear(target, self.clear_color);
                    reference.drawSceneBlurringBackdropsWith(scene, target, sampled, self.blurred_rows, draw_options);
                },
            }
            if (kinds) |marked| {
                const map: reference.KindMap = .{ .kinds = marked, .width = size[0], .height = size[1] };
                map.clear();
                reference.markKinds(scene, map, sampled);
            }
            self.drawn_size = size;
            self.drawn_format = surface.format;
        }

        fn targetOf(self: *Self, comptime format: zui.OutputFormat, size: [2]u32) ?reference.Target(format) {
            const texels = switch (format) {
                .sdr => self.sdr_texels,
                .scrgb_fp16 => self.half_float_texels,
            };
            if (texels.len == 0) return null;
            return .{ .texels = texels[0 .. @as(usize, size[0]) * size[1]], .width = size[0], .height = size[1] };
        }

        /// The last `.sdr` frame drawn, premultiplied.
        pub fn sdrTarget(self: *Self) reference.SdrTarget {
            std.debug.assert(self.drawn_format == .sdr);
            return self.targetOf(.sdr, self.drawn_size).?;
        }

        /// The last `.scrgb_fp16` frame drawn, sRGB-encoded past SDR white and
        /// premultiplied.
        pub fn halfFloatTarget(self: *Self) reference.HalfFloatTarget {
            std.debug.assert(self.drawn_format == .scrgb_fp16);
            return self.targetOf(.scrgb_fp16, self.drawn_size).?;
        }

        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            const texel = self.sdrTarget().texel(x, y);
            return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
        }

        /// Decoded to linear scRGB, its alpha straight.
        pub fn extendedPixel(self: *Self, x: u32, y: u32) zui.ExtendedColor {
            const texel = self.halfFloatTarget().texel(x, y);
            const alpha: f32 = texel[3];
            if (alpha == 0) return .transparent;
            return .linear(
                reference.decode(texel[0] / alpha),
                reference.decode(texel[1] / alpha),
                reference.decode(texel[2] / alpha),
                alpha,
            );
        }
    };
}

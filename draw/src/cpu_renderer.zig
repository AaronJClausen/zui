const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const SceneMemoryOf = @import("scene_memory.zig").SceneMemoryOf;
const scene_builder = @import("scene_builder.zig");
const reference = @import("reference.zig");
const Diagnostics = @import("diagnostics.zig").Diagnostics;
const PixelStreams = @import("pixel_streams.zig").PixelStreams;
const StreamCapacities = @import("pixel_streams.zig").StreamCapacities;

/// The renderer for `offscreen` surfaces: each frame built into a scene
/// and executed by the CPU reference into a target of its own, reserved
/// at `init`, which the caller reads back. Its pixels are the same on
/// every machine and in every optimize mode. Its images are
/// `zui_draw.reference.Image`s, made with no GPU; it draws every corner
/// shape, gradients, shadows, transforms and paths, and colors past SDR white
/// into a `.scrgb_fp16` target. A content stream is drawn from the pixels its
/// producer writes on the processor. Text is drawn on the pixel grid, in the
/// fonts it is given at `init`.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_draw.CpuRenderer, .{ .Text = MyText }));
/// var renderer: zui_draw.CpuRenderer = try .init(gpa, &text, .{ .target_size_limit = .{ 640, 384 } });
/// defer renderer.deinit(gpa);
/// try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
/// const drawn = renderer.sdrTarget(); // its texels, premultiplied, the top row first
/// ```
pub const CpuRenderer = CpuRendererWith(.{});

/// `CpuRenderer` drawing with `options`, for a test that shows a suite
/// catches a mutation of the reference.
pub fn CpuRendererWith(comptime draw_options: reference.DrawOptions) type {
    return CpuRendererOf(void, draw_options);
}

/// `CpuRenderer` drawing frames whose images are `Images.Handle`, each
/// resolved to its texels by `fn imageOf(images: Images, handle:
/// Images.Handle) reference.Image`: a reference for a backend whose images
/// are its own. `Images` void draws `reference.Image`s.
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
        pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .transform, .path });
        pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
        pub const zui_extended_color = true;
        pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
        pub const zui_stream_paths: zui.StreamPaths = .initOne(.pixels_copied);
        pub const ImageHandle = if (Images == void) reference.Image else Images.Handle;
        pub const glyph_placement: zui_glyphs.Placement = .pixel_grid;

        pub const Options = struct {
            /// The largest surface it draws, on each side, in pixels.
            target_size_limit: [2]u32 = .{ 1440, 900 },
            /// The targets it reserves, one for each format: a surface of a
            /// format not reserved is refused.
            output_formats: zui.OutputFormats = .initOne(.sdr),
            capacities: scene_builder.Capacities = .{},
            streams: StreamCapacities = .{},
        };

        /// What every frame's target is cleared to before it is drawn.
        clear_color: zui.Color = .black,
        fonts: zui_glyphs.Fonts,
        /// What resolves each image handle to its texels; set after `init`.
        images: Images = if (Images == void) {} else undefined,
        storage: Memory,
        streams: PixelStreams,
        sdr_texels: [][4]u8,
        half_float_texels: [][4]f16,
        target_size_limit: [2]u32,
        /// The last surface drawn: its size and format.
        drawn_size: [2]u32 = .{ 0, 0 },
        drawn_format: zui.OutputFormat = .sdr,
        /// What building the last frame left out, culled and lowered.
        diagnostics: Diagnostics = .{},

        /// Reserves the targets and the scene builder's memory; nothing is
        /// allocated after it. `text` is the text contract the frames are
        /// measured with, or anything `zui_glyphs.Fonts.of` erases, and
        /// outlives the renderer.
        pub fn init(gpa: std.mem.Allocator, text: anytype, options: Options) error{OutOfMemory}!Self {
            const texel_count = @as(usize, options.target_size_limit[0]) * options.target_size_limit[1];
            const sdr_texels = try gpa.alloc([4]u8, if (options.output_formats.contains(.sdr)) texel_count else 0);
            errdefer gpa.free(sdr_texels);
            const half_float_texels = try gpa.alloc([4]f16, if (options.output_formats.contains(.scrgb_fp16)) texel_count else 0);
            errdefer gpa.free(half_float_texels);
            var streams: PixelStreams = try .init(gpa, options.streams);
            errdefer streams.deinit(gpa);
            return .{
                .fonts = .of(text),
                .streams = streams,
                .storage = try .init(gpa, options.capacities),
                .sdr_texels = sdr_texels,
                .half_float_texels = half_float_texels,
                .target_size_limit = options.target_size_limit,
            };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.storage.deinit(gpa);
            self.streams.deinit(gpa);
            gpa.free(self.half_float_texels);
            gpa.free(self.sdr_texels);
        }

        /// A content stream whose producer, on the processor, writes SDR
        /// pixels into memory reserved at `init`.
        pub fn zuiMakeStream(self: *Self, options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            return self.streams.make(options);
        }

        /// Frees the stream's memory, once its producer has made its last
        /// call.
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

        /// What the reference samples: the frame's images, and the newest
        /// frame of each stream.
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

        /// Builds `frame`, a `*const Ui.Frame`, into a scene and draws it into
        /// the target of the surface's size and format, cleared to
        /// `clear_color` first.
        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            return self.drawFrame(surface, frame, null);
        }

        /// `zuiSubmit`, then every kind that drew each pixel marked in
        /// `kinds`, cleared first, which holds at least the surface's pixels.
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
            const device: scene_builder.Device = .{ .extended_range = surface.format == .scrgb_fp16, .materials = false, .paths = true };
            if (Builder.draws_paths) builder.buildWithPaths(commands, frame.paths(), frame.params, &self.fonts, device) else builder.build(commands, frame.params, &self.fonts, device);
            const scene = builder.scene();
            self.diagnostics = scene.diagnostics;
            self.diagnostics.streams.addReportsOf(self);
            switch (surface.format) {
                inline else => |format| {
                    const target = self.targetOf(format, size) orelse return error.OutputFormatNotReserved;
                    reference.clear(target, self.clear_color);
                    reference.drawSceneWith(scene, target, sampled, draw_options);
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

        /// The last `.sdr` frame drawn: each texel 8 bits a channel, its color
        /// premultiplied by its alpha.
        pub fn sdrTarget(self: *Self) reference.SdrTarget {
            std.debug.assert(self.drawn_format == .sdr);
            return self.targetOf(.sdr, self.drawn_size).?;
        }

        /// The last `.scrgb_fp16` frame drawn: each texel in half floats, in
        /// sRGB's encoding extended past SDR white, premultiplied by its alpha.
        pub fn halfFloatTarget(self: *Self) reference.HalfFloatTarget {
            std.debug.assert(self.drawn_format == .scrgb_fp16);
            return self.targetOf(.scrgb_fp16, self.drawn_size).?;
        }

        /// The color drawn at `x`, `y` of the last `.sdr` frame, as stored.
        pub fn pixel(self: *Self, x: u32, y: u32) zui.Color {
            const texel = self.sdrTarget().texel(x, y);
            return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
        }

        /// The color drawn at `x`, `y` of the last `.scrgb_fp16` frame, as the
        /// display shows it: decoded to linear scRGB, its alpha straight.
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

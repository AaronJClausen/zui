const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_cpu_renderer = @import("zui_cpu_renderer");
const BackendMemory = @import("backend_memory.zig").BackendMemory;
const backend_switch = @import("backend_switch.zig");
const drawing_pipelines = @import("drawing_pipelines.zig");
const SdrWhite = @import("sdr_white.zig").SdrWhite;
const streams_module = @import("streams.zig");

const pipelines = zui_gpu.pipelines;
const Colors = pipelines.Colors;
const log = std.log.scoped(.zui_gpu_renderer);

/// The color type and output the materials' pipelines are made for. A
/// frame of the other color type, or drawn into a target of the other
/// format, draws each material as its fallback, which the scene's
/// `Diagnostics` lists as lowered.
pub const MaterialTarget = struct {
    /// `.color` for a context whose `Config.Color` is `zui.Color`;
    /// `.extended_color` for one that declares `zui.ExtendedColor`.
    colors: Colors = .color,
    output: zui.OutputFormat = .sdr,
};

/// What a `Renderer` is built with.
pub const Options = struct {
    /// The backends tried at `init`, in order; the first that starts
    /// draws every frame.
    backends: []const type,
    /// The application's materials: a `zui_gpu.Material` names one by its
    /// index here.
    materials: []const zui_gpu.MaterialDescription = &.{},
    material_target: MaterialTarget = .{},
    /// The most of each a frame's scene holds.
    scene_capacities: zui_draw.Capacities = .{},
    /// Backdrop blurs a frame blurs; each past them is drawn as its tint
    /// alone and counted in `backdrop_blurs_lowered`.
    max_backdrop_blurs: u16 = 16,
    /// Images made by `makeImage` alive at once.
    max_images: u32 = 256,
    /// Draws a frame makes past one a batch on a backend that
    /// `prefers_narrow_programs`: there each batch is drawn in runs of
    /// primitives that one narrow program draws, in order. A batch whose
    /// runs do not fit draws the rest by the program that draws every
    /// primitive, counted in `batches_past_variant_runs`. Null reserves
    /// 4,096 where a backend named is WebGL 2, the one that prefers them,
    /// and none elsewhere, where no narrow program is made either.
    variant_runs: ?u32 = null,
    /// Bytes written to the GPU between two frames, images included.
    staging_bytes: u32 = 16 << 20,
    frames_in_flight: u8 = 2,
    streams: streams_module.StreamCapacities = .{},
};

/// What draws a renderer's frames, decided at `init`.
pub const DrawingThrough = enum {
    /// Not started, or stopped.
    nothing,
    /// The first of its backends that started.
    gpu_backend,
    /// The CPU renderer, as no backend started.
    cpu_renderer,
};

/// What the last frame sent the GPU.
pub const FrameCounts = struct {
    passes: u32 = 0,
    draws: u32 = 0,
    bytes_uploaded: usize = 0,
};

/// The renderer contract on a `zui_gpu.Gpu` of `options.backends`: each
/// frame built into a `zui_draw` scene and drawn by the first backend
/// that started, through the drawing stage's pipelines, so its pixels are
/// the CPU reference's within `zui_testing.reference_tolerances`. It
/// draws every corner shape the device draws, gradients, shadows,
/// transforms, images, backdrop blurs in two passes, materials by their
/// pipelines, and colors past SDR white into a `.scrgb_fp16` target. A
/// content stream is drawn as an image of its producer's newest finished
/// frame, pixels copied or a texture drawn on the device, and no frame
/// waits for a producer.
/// Every surface's frame is drawn into a texture of its own, which
/// `readFrame` reads back; a native window's is then presented through
/// its swapchain, made for the window given to `init` and for each
/// attached after it, and resized to the size the host gives before a
/// frame is drawn at it. Everything it holds is reserved at `init`.
///
/// When no backend starts, or `ZUI_GPU_BACKENDS` switches every one off,
/// it draws every frame through `zui_cpu_renderer` instead,
/// the CPU reference presenting into the same windows, and logs why each
/// backend failed; `drawing_through` says which is drawing. Its images are
/// `zui_gpu.Image`s either way, and materials are drawn as their
/// fallbacks, counted in `diagnostics`.
///
/// ```zig
/// const Renderer = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu_direct3d.Direct3D12}, .materials = &.{aurora} });
/// const Ui = zui.Context(zui_app.contextConfig(Renderer, .{ .Text = zui_truetype.Text }));
/// var renderer: Renderer = .{};
/// try renderer.init(.{ .gpa = gpa, .io = io, .surface = null }, &text);
/// defer renderer.deinit();
/// const portrait = try renderer.makeImage(.{ .size = .{ 64, 64 }, .rgba = &pixels });
/// try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 640, 384 } }), frame);
/// ```
pub fn Renderer(comptime options: Options) type {
    const BackendsGpu = zui_gpu.Gpu(tupleOf(options.backends));
    return struct {
        const Self = @This();

        /// The backends named, of which the first that starts draws.
        pub const Gpu = BackendsGpu;
        pub const zui_surfaces: zui.SurfaceKinds = surfacesDrawnThrough(options.backends);
        pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .backdrop_blur, .transform, .material });
        pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
        pub const zui_extended_color = true;
        pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
        pub const zui_stream_paths: zui.StreamPaths = Streams.paths;
        pub const zui_render_thread = everyBackendDeclaresRenderThread(options.backends);
        pub const ImageHandle = zui_gpu.Image;
        pub const ImagePixels = zui_gpu.ImagePixels;
        pub const MaterialHandle = zui_gpu.Material;

        /// Surfaces drawn into, each with targets of its own.
        pub const max_surfaces = 8;
        /// What draws every frame when no backend starts.
        pub const CpuRenderer = zui_cpu_renderer.RendererWith(.{
            .capacities = options.scene_capacities,
            .images = .{ .count = @min(options.max_images, std.math.maxInt(u16)) },
            .streams = .{ .count = options.streams.copied, .texels = options.streams.copied_texels },
        });
        const Streams = streams_module.Streams(Gpu, options.streams);
        pub const scene_capacities = options.scene_capacities;

        const uniform_alignment = zui_gpu.uniform_alignment;
        const blur_uniforms_stride = std.mem.alignForward(u32, @sizeOf(pipelines.BlurUniforms), uniform_alignment);
        const batch_uniforms_bytes = scene_capacities.batches * uniform_alignment;
        /// Each batch's `DrawUniforms`, then what a pass reads besides: each
        /// material's parameters and each blur's taps.
        const uniform_bytes_capacity = 2 * batch_uniforms_bytes + @as(u32, options.max_backdrop_blurs) * blur_uniforms_stride + present_uniforms_bytes;
        const present_uniforms_bytes = std.mem.alignForward(u32, @sizeOf(pipelines.DrawUniforms), uniform_alignment) + uniform_alignment;
        const pass_capacity = 2 + 2 * @as(u16, options.max_backdrop_blurs);
        const variant_runs = options.variant_runs orelse defaultVariantRuns(options.backends);
        const narrow_pipelines: []const zui_gpu.PipelineDescription = if (variant_runs > 0) &drawing_pipelines.narrow else &.{};
        const made_by_every_backend: []const zui_gpu.PipelineDescription = if (options.streams.layers_below) &(drawing_pipelines.all ++ drawing_pipelines.holes) else &drawing_pipelines.all;
        const draw_capacity_without_runs = scene_capacities.batches + 2 * @as(u32, options.max_backdrop_blurs) + 1;
        const draw_capacity = draw_capacity_without_runs + variant_runs;
        const largest_primitive = @sizeOf(zui_draw.Primitives(zui.ExtendedColor).Primitive);
        const glyph_atlas_side = zui_draw.GlyphAtlas.side;

        const gpu_capacities: zui_gpu.Capacities = .{
            .textures = 3 + 2 * max_surfaces + options.max_images + Streams.texture_count,
            .buffers = 2,
            .pipelines = made_by_every_backend.len + narrow_pipelines.len + options.materials.len,
            .swapchains = max_surfaces,
            .fences = Streams.fence_count,
            .passes = pass_capacity,
            .draws = draw_capacity,
            .staging_bytes = options.staging_bytes,
            .frames_in_flight = options.frames_in_flight,
        };

        /// The textures and buffers every frame writes.
        const Tables = struct {
            clips: zui_gpu.Texture,
            transforms: zui_gpu.Texture,
            glyph_atlas: zui_gpu.Texture,
            instances: zui_gpu.Buffer,
            uniforms: zui_gpu.Buffer,
        };

        /// What the renderer keeps for one window: the swapchain a native
        /// window is presented through, and what its frames are drawn into.
        const SurfaceState = struct {
            window: zui.WindowId,
            target: ?SurfaceTarget = null,
            swapchain: ?WindowSwapchain = null,
        };

        const WindowSwapchain = struct {
            handle: zui_gpu.Swapchain,
            size: [2]u32,
            format: zui.OutputFormat,
            /// Its compositor blends the window by the alpha the frame holds.
            keeps_alpha: bool,
            /// A present found the window resized after the swapchain was,
            /// so the next frame resizes it even at the size it has.
            resize_due: bool = false,
            sdr_white: SdrWhite = .{},
        };

        /// What a surface's frame is drawn into, made at its first frame
        /// and again when its size or format changes.
        const SurfaceTarget = struct {
            size: [2]u32,
            format: zui.OutputFormat,
            scene: zui_gpu.Texture,
            /// What a backdrop blur's first pass draws into, made at the
            /// first frame with one.
            blurred_rows: ?zui_gpu.Texture = null,
        };

        gpu: Gpu = .{},
        drawing_through: DrawingThrough = .nothing,
        /// Holds a renderer only while `drawing_through` is `.cpu_renderer`.
        cpu_renderer: CpuRenderer = undefined,
        gpa: ?std.mem.Allocator = null,
        backend_memory: ?BackendMemory = null,
        /// The fonts of the text its frames were measured with.
        fonts: zui_glyphs.Fonts = .none,
        /// What each frame's target is cleared to before it is drawn.
        clear_color: zui.Color = .black,
        preferences: zui.RendererPreferences = .{},
        scene_memory: ?zui_draw.SceneMemory(zui_gpu.Image) = null,
        tables: ?Tables = null,
        streams: ?Streams = null,
        uniform_bytes: []align(16) u8 = &.{},
        passes: []zui_gpu.Pass = &.{},
        draws: []zui_gpu.Draw = &.{},
        surfaces: [max_surfaces]?SurfaceState = @splat(null),
        glyph_atlas_written: bool = false,
        /// What building the last frame's scene left out and lowered.
        diagnostics: zui_draw.Diagnostics = .{},
        /// Frames whose scene left out a command because a capacity was full.
        frames_left_out: u32 = 0,
        /// Backdrop blurs drawn as their tint alone, past
        /// `Options.max_backdrop_blurs` in a frame.
        backdrop_blurs_lowered: u32 = 0,
        /// Batches whose runs did not fit `Options.variant_runs`, the rest
        /// of each drawn by the program that draws every primitive.
        batches_past_variant_runs: u32 = 0,
        /// The backend that started made the narrow programs, so each batch
        /// is drawn in runs of one of them.
        draws_runs: bool = false,
        last_frame: FrameCounts = .{},
        /// Presents that found their window's size changed since its
        /// swapchain was sized, each answered by resizing the swapchain and
        /// presenting the frame again.
        presents_out_of_date: u32 = 0,

        /// Reserves the scene's memory and every table, and starts the first
        /// of the backends that starts, with the drawing stage's pipelines
        /// and the application's materials, logging which started and why
        /// each before it did not, those `ZUI_GPU_BACKENDS` names switched
        /// off and not tried, then makes the swapchain of
        /// `setup.surface` when it is a native window. `text` is the text
        /// contract frames are measured with, or anything
        /// `zui_glyphs.Fonts.of` erases, and outlives the renderer. Nothing
        /// is allocated after it. With no backend starting, it starts the CPU renderer on `setup`
        /// instead and logs why, `startReport()` saying why each backend
        /// failed.
        pub fn init(self: *Self, setup: zui.RendererSetup, text: anytype) !void {
            const gpa = setup.gpa;
            self.* = .{ .gpa = gpa, .backend_memory = .{ .gpa = gpa }, .fonts = .of(text), .preferences = setup.preferences };
            errdefer self.deinit();
            const started = self.startGpu(setup.surface);
            self.backend_memory.?.releaseUnused();
            started catch |err| switch (err) {
                error.NoBackendStarted => return self.drawThroughCpuRenderer(setup, text),
                else => {
                    log.warn("{f}", .{ReportText{ .report = self.gpu.report() }});
                    return err;
                },
            };
            self.drawing_through = .gpu_backend;
            log.info("{f}", .{ReportText{ .report = self.gpu.report() }});
            self.scene_memory = try .init(gpa, scene_capacities);
            self.uniform_bytes = try gpa.alignedAlloc(u8, .@"16", uniform_bytes_capacity);
            self.passes = try gpa.alloc(zui_gpu.Pass, pass_capacity);
            self.draws_runs = self.gpu.narrow_pipelines_made;
            self.draws = try gpa.alloc(zui_gpu.Draw, if (self.draws_runs) draw_capacity else draw_capacity_without_runs);
            self.tables = try self.makeTables();
            self.streams = @as(Streams, undefined);
            self.streams.?.init(gpa) catch |err| {
                self.streams = null;
                return err;
            };
            try self.streams.?.deviceStarted(&self.gpu);
            if (setup.surface) |surface| if (presentsTo(surface)) try self.zuiAttachSurface(surface);
        }

        fn startGpu(self: *Self, surface: ?zui.Surface) zui_gpu.StartFailure!void {
            try self.gpu.start(self.backend_memory.?.allocator(), .{
                .start = .{
                    .capacities = gpu_capacities,
                    .power = switch (self.preferences.power) {
                        inline else => |power| @field(zui_gpu.PowerPreference, @tagName(power)),
                    },
                    .validation = self.preferences.validation,
                    .surface = surface,
                    .sharing = Streams.sharing,
                },
                .pipelines = made_by_every_backend,
                .narrow_pipelines = narrow_pipelines,
                .materials = options.materials,
                .material_target = .{
                    .format = drawing_pipelines.textureFormatOf(options.material_target.output),
                    .instance_stride = pipelines.instanceStride(options.material_target.colors),
                },
                .switched_off = backend_switch.switchedOff(),
            });
        }

        /// Stops the backend and starts the same one again, on `surface`
        /// when it is a native window, in the memory `init` reserved: what a
        /// device that was lost and given back needs, as a page's WebGL
        /// context restored. Every surface,
        /// swapchain and image went with the old device; `surface`'s
        /// swapchain is made again, other windows at their next
        /// `zuiAttachSurface` or frame, and images by `makeImage`. A
        /// stream of pixels goes on; a `.gpu` producer stops drawing before
        /// the restart, is given no frame after it, and its stream is
        /// destroyed and made again. The
        /// first restart allocates what a backend that fails before the one
        /// that starts needs, and no other allocates.
        ///
        /// ```zig
        /// renderer.zuiSubmit(canvas, frame) catch |err| switch (err) {
        ///     error.DeviceLost => try renderer.restartBackend(canvas),
        ///     else => |other| return other,
        /// };
        /// ```
        pub fn restartBackend(self: *Self, surface: ?zui.Surface) !void {
            if (self.drawing_through != .gpu_backend) return error.RendererNotStarted;
            self.gpu.stop();
            self.streams.?.deviceGone();
            self.surfaces = @splat(null);
            self.tables = null;
            self.glyph_atlas_written = false;
            try self.startGpu(surface);
            self.draws_runs = self.gpu.narrow_pipelines_made and self.draws.len >= draw_capacity;
            self.tables = try self.makeTables();
            try self.streams.?.deviceStarted(&self.gpu);
            if (surface) |window| if (presentsTo(window)) try self.zuiAttachSurface(window);
        }

        fn drawThroughCpuRenderer(self: *Self, setup: zui.RendererSetup, text: anytype) !void {
            const why: ReportText = .{ .report = self.gpu.report() };
            self.cpu_renderer.init(setup, text) catch |err| {
                log.err("{f}; the CPU renderer did not start either: error.{t}", .{ why, err });
                return err;
            };
            self.drawing_through = .cpu_renderer;
            log.warn("drawing through the CPU renderer: {f}", .{why});
        }

        fn makeTables(self: *Self) !Tables {
            const gpu = &self.gpu;
            return .{
                .clips = try gpu.createTexture(.{ .size = tableSize(scene_capacities.clips), .format = .rgba32_float }),
                .transforms = try gpu.createTexture(.{ .size = tableSize(3 * @as(u32, scene_capacities.transforms)), .format = .rgba32_float }),
                .glyph_atlas = try gpu.createTexture(.{ .size = .{ glyph_atlas_side, glyph_atlas_side }, .format = .rg8_unorm }),
                .instances = try gpu.createBuffer(.{ .size = scene_capacities.primitives * largest_primitive, .use = .instances }),
                .uniforms = try gpu.createBuffer(.{ .size = uniform_bytes_capacity, .use = .uniforms }),
            };
        }

        /// Stops the backend, freeing every texture, buffer and image it
        /// held, and everything `init` reserved.
        pub fn deinit(self: *Self) void {
            const gpa = self.gpa orelse return;
            if (self.drawing_through == .cpu_renderer) self.cpu_renderer.deinit();
            self.gpu.stop();
            self.backend_memory.?.releaseUnused();
            if (self.streams) |*streams| streams.deinit(gpa);
            if (self.scene_memory) |*memory| memory.deinit(gpa);
            gpa.free(self.draws);
            gpa.free(self.passes);
            gpa.free(self.uniform_bytes);
            // The stopped Gpu keeps its attempts, so startReport() still says why none started.
            self.* = .{ .gpu = self.gpu };
        }

        /// Which backend started, and why each before it did not, those
        /// `ZUI_GPU_BACKENDS` names `.switched_off`.
        pub fn startReport(self: *const Self) zui_gpu.StartReport {
            return self.gpu.report();
        }

        /// What the backend refused since it started, and the materials
        /// drawn as their fallbacks because the device did not make their
        /// pipelines.
        pub fn gpuDiagnostics(self: *const Self) zui_gpu.Diagnostics {
            return self.gpu.diagnostics;
        }

        /// Times a frame needed more glyphs than the atlas holds, and glyphs
        /// that could not be rasterized or were too large for it; those were
        /// not drawn.
        pub fn glyphOverflows(self: *const Self) u32 {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.glyphOverflows();
            const atlas = self.scene_memory.?.glyph_atlas;
            return atlas.overflows + atlas.raster_refusals + atlas.oversize_glyphs;
        }

        /// An image of `pixels`, sRGB-encoded with straight alpha, for the
        /// frames' `image` commands, until `destroyImage`.
        pub fn makeImage(self: *Self, pixels: zui_gpu.ImagePixels) !zui_gpu.Image {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.makeImage(pixels);
            return self.gpu.makeImage(pixels);
        }

        /// Replaces `region` of `image` with `rgba`, as `makeImage` takes it;
        /// frames drawn after it show it.
        pub fn updateImage(self: *Self, image: zui_gpu.Image, region: zui_gpu.PixelRegion, rgba: []const u8) !void {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.updateImage(image, region, rgba);
            return self.gpu.updateImage(image, region, rgba);
        }

        /// Frees `image`, which no frame drawn after it may name.
        pub fn destroyImage(self: *Self, image: zui_gpu.Image) void {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.destroyImage(image);
            self.gpu.destroyImage(image);
        }

        /// The most bytes of one stream's frame copied with a scene's own.
        const largest_stream_copy = options.staging_bytes -| (uniform_bytes_capacity + glyph_atlas_bytes);
        const glyph_atlas_bytes = @sizeOf(@FieldType(zui_draw.GlyphAtlas, "texels"));

        /// A content stream of `stream_options.format` `.sdr`: of a
        /// `.cpu` producer, whose pixels are copied into a texture, or of a
        /// `.gpu` producer, which draws on `nativeDevice`.
        /// `error.Unsupported` for a `.gpu` one where
        /// `Options.streams.on_device` is 0 or the CPU renderer draws.
        pub fn zuiMakeStream(self: *Self, stream_options: zui.StreamOptions) zui.StreamError!zui.StreamHandle {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiMakeStream(stream_options);
            const streams = if (self.streams) |*held| held else return error.Unsupported;
            return streams.make(&self.gpu, stream_options, largest_stream_copy);
        }

        /// Frees the stream's memory, once its producer has made its last
        /// call and the GPU has finished what it submitted.
        pub fn zuiDestroyStream(self: *Self, stream: zui.StreamId) void {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiDestroyStream(stream);
            if (self.streams) |*streams| streams.destroy(&self.gpu, stream);
        }

        pub fn zuiStreamProducer(self: *Self, stream: zui.StreamId) zui.StreamProducer {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiStreamProducer(stream);
            return if (self.streams) |*streams| streams.producer(stream) else .none;
        }

        /// Always `error.Unsupported`: no stream is another process's yet.
        pub fn zuiExportStream(_: *Self, _: zui.StreamId) zui.StreamError!zui.StreamExport {
            return error.Unsupported;
        }

        pub fn zuiStreamReport(self: *const Self, stream: zui.StreamId) zui.StreamReport {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiStreamReport(stream);
            return if (self.streams) |*streams| streams.report(stream) else .{ .path = .pixels_copied, .reason = .cpu_producer };
        }

        /// The graphics API's device and queue that a `.gpu` stream's
        /// producer draws with on its own thread; null where
        /// `Options.streams.on_device` is 0 or the device shares nothing.
        ///
        /// ```zig
        /// const minimap = try renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = .{ 512, 512 } });
        /// try game.drawMinimapWith(renderer.nativeDevice().?.vulkan, renderer.zuiStreamProducer(minimap.id));
        /// ```
        pub fn nativeDevice(self: *Self) ?zui_gpu.NativeDevice {
            if (comptime !Streams.shares_textures) return null;
            if (self.drawing_through != .gpu_backend) return null;
            return self.gpu.nativeDevice();
        }

        /// Copies of streams' pixels that did not fit `staging_bytes` beside
        /// the scene's own, each leaving its element on its last frame.
        pub fn streamCopiesRefused(self: *const Self) u32 {
            return if (self.streams) |*streams| streams.copies_refused else 0;
        }

        /// Makes the swapchain of another native window, so `zuiSubmit` can
        /// present into it; one already made is left as it is. Up to
        /// `max_surfaces` surfaces are kept at once, past which it returns
        /// `error.TooManySurfaces`.
        pub fn zuiAttachSurface(self: *Self, surface: zui.Surface) !void {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiAttachSurface(surface);
            if (!presentsTo(surface)) return error.UnsupportedSurface;
            if (!self.gpu.isStarted()) return error.RendererNotStarted;
            const state = try self.stateFor(surface.window);
            if (state.swapchain != null) return;
            state.swapchain = self.makeSwapchain(surface) catch |err| {
                if (state.target == null) self.forget(state);
                return err;
            };
        }

        /// Frees what the renderer keeps for `surface`'s window, its
        /// swapchain and the textures its frames were drawn into, before the
        /// window closes.
        pub fn zuiDetachSurface(self: *Self, surface: zui.Surface) void {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.zuiDetachSurface(surface);
            if (!self.gpu.isStarted()) return;
            const state = self.stateOf(surface.window) orelse return;
            self.forget(state);
        }

        fn presentsTo(surface: zui.Surface) bool {
            const kind = surface.kind();
            return kind != .offscreen and zui_surfaces.contains(kind);
        }

        fn stateOf(self: *Self, window: zui.WindowId) ?*SurfaceState {
            for (&self.surfaces) |*slot| if (slot.*) |*state| if (state.window == window) return state;
            return null;
        }

        fn stateFor(self: *Self, window: zui.WindowId) error{TooManySurfaces}!*SurfaceState {
            if (self.stateOf(window)) |state| return state;
            for (&self.surfaces) |*slot| if (slot.* == null) {
                slot.* = .{ .window = window };
                return &slot.*.?;
            };
            return error.TooManySurfaces;
        }

        fn forget(self: *Self, state: *SurfaceState) void {
            if (state.target) |target| self.releaseTargets(target);
            if (state.swapchain) |swapchain| self.gpu.destroySwapchain(swapchain.handle);
            for (&self.surfaces) |*slot| if (slot.*) |*held| if (held == state) {
                slot.* = null;
                return;
            };
        }

        fn makeSwapchain(self: *Self, surface: zui.Surface) !WindowSwapchain {
            var description: zui_gpu.SwapchainDescription = .of(surface);
            // A Win32 host lays its system material behind the window without saying so, and it shows only through a premultiplied swapchain.
            if (surface.kind() == .win32) description.transparent = true;
            const handle = try self.gpu.createSwapchain(surface, description);
            return .{ .handle = handle, .size = surface.pixel_size, .format = surface.format, .keeps_alpha = description.transparent };
        }

        /// Draws `frame`, a `*const Ui.Frame`, into `surface`, cleared to
        /// `clear_color`, and presents it to a native window, whose
        /// swapchain is made or resized first where it is not the size and
        /// format of `surface`. A present that finds the window resized since
        /// is answered by resizing the swapchain and presenting the frame
        /// again. An error from the device, `error.DeviceLost` among them,
        /// `error.SurfaceLost` for a window that is gone, or
        /// `error.SurfaceUnsupported` for a window in a format its backend
        /// presents no swapchain in, such as `.scrgb_fp16` on OpenGL, is
        /// returned.
        pub fn zuiSubmit(self: *Self, surface: zui.Surface, frame: anytype) !void {
            if (self.drawing_through == .cpu_renderer) return self.submitThroughCpuRenderer(surface, frame);
            if (surface.kind() != .offscreen and !presentsTo(surface)) return error.UnsupportedSurface;
            if (!self.gpu.isStarted()) return error.RendererNotStarted;
            if (self.gpu.lost()) return error.DeviceLost;
            if (surface.pixel_size[0] == 0 or surface.pixel_size[1] == 0) {
                self.last_frame = .{};
                return;
            }
            const state = try self.stateFor(surface.window);
            const swapchain = try self.swapchainFor(state, surface);
            const target = try self.targetFor(state, surface);

            const commands = frame.commands();
            const Builder = zui_draw.SceneBuilder(@typeInfo(@TypeOf(commands)).pointer.child);
            const colors: Colors = if (Builder.Color == zui.ExtendedColor) .extended_color else .color;
            const capabilities = self.gpu.capabilities();
            const streams = &self.streams.?;
            streams.beginFrame(&self.gpu, surface.window, commands, frame.params);
            defer streams.endFrame();
            const builder = self.scene_memory.?.builder(Builder);
            builder.build(commands, frame.params, &self.fonts, .{
                .corner_shapes = capabilities.corner_shapes,
                .extended_range = surface.format == .scrgb_fp16,
                .materials = drawsMaterials(colors, surface.format),
                .backdrop_blurs = capabilities.render_target_formats.contains(.rgba16_float),
            });
            const scene = builder.scene();
            self.diagnostics = scene.diagnostics;
            self.diagnostics.streams.addReportsOf(self);
            if (scene.diagnostics.exceeded.count() > 0) self.frames_left_out += 1;

            var counts: FrameCounts = .{};
            if (scene.diagnostics.streams.count > 0) {
                counts.bytes_uploaded += try streams.copyNewestPixels(&self.gpu, options.staging_bytes -| (self.gpu.staged_bytes + self.sceneBytes(scene)));
                self.sampleDrawnPartOfStreams(scene, builder.primitive_storage);
            }
            try self.writeScene(scene, &counts);
            const presented_to: ?PresentedTo = if (swapchain) |held| .{ .swapchain = held, .window = surface.nativeWindow().?, .rows_count_up = windowRowsCountUp(capabilities.api) } else null;
            const recorded = try self.recordPasses(scene, commands, target, colors, presented_to, &counts);
            const passes = self.passes[0..recorded.passes];
            streams.fencePasses(passes);
            try self.gpu.execute(passes);
            counts.passes = recorded.passes;
            counts.draws = recorded.draws;
            self.last_frame = counts;
            if (swapchain) |held| try self.present(held, passes);
        }

        fn submitThroughCpuRenderer(self: *Self, surface: zui.Surface, frame: anytype) !void {
            const cpu_renderer = &self.cpu_renderer;
            cpu_renderer.clear_color = self.clear_color;
            self.last_frame = .{};
            try cpu_renderer.zuiSubmit(surface, frame);
            self.diagnostics = cpu_renderer.diagnostics;
            if (cpu_renderer.diagnostics.exceeded.count() > 0) self.frames_left_out += 1;
        }

        fn drawsMaterials(colors: Colors, output: zui.OutputFormat) bool {
            const target = options.material_target;
            return options.materials.len > 0 and colors == target.colors and output == target.output;
        }

        /// The swapchain `surface` is presented through, of its size and
        /// format, or null for an offscreen surface, whose window's swapchain
        /// is freed.
        fn swapchainFor(self: *Self, state: *SurfaceState, surface: zui.Surface) !?*WindowSwapchain {
            if (!presentsTo(surface)) {
                if (state.swapchain) |held| self.gpu.destroySwapchain(held.handle);
                state.swapchain = null;
                return null;
            }
            if (state.swapchain) |held| if (held.format != surface.format) {
                self.gpu.destroySwapchain(held.handle);
                state.swapchain = null;
            };
            if (state.swapchain == null) state.swapchain = try self.makeSwapchain(surface);
            const held = &state.swapchain.?;
            if (held.resize_due or !std.mem.eql(u32, &held.size, &surface.pixel_size)) {
                try self.gpu.resizeSwapchain(held.handle, surface.pixel_size);
                held.size = surface.pixel_size;
                held.resize_due = false;
            }
            return held;
        }

        fn present(self: *Self, swapchain: *WindowSwapchain, passes: []const zui_gpu.Pass) !void {
            self.gpu.present(swapchain.handle) catch |err| switch (err) {
                error.OutOfDate => {
                    self.presents_out_of_date += 1;
                    try self.gpu.resizeSwapchain(swapchain.handle, swapchain.size);
                    self.streams.?.executingAgain();
                    try self.gpu.execute(passes);
                    self.gpu.present(swapchain.handle) catch |again| switch (again) {
                        error.OutOfDate => swapchain.resize_due = true,
                        else => |other| return other,
                    };
                },
                else => |other| return other,
            };
        }

        fn targetFor(self: *Self, state: *SurfaceState, surface: zui.Surface) !*SurfaceTarget {
            if (state.target) |held| {
                if (std.mem.eql(u32, &held.size, &surface.pixel_size) and held.format == surface.format) return &state.target.?;
                self.releaseTargets(held);
                state.target = null;
            }
            const scene = try self.gpu.createTexture(.{
                .size = surface.pixel_size,
                .format = drawing_pipelines.textureFormatOf(surface.format),
                .uses = .initMany(&.{ .render_target, .sampled, .read_back }),
            });
            state.target = .{ .size = surface.pixel_size, .format = surface.format, .scene = scene };
            return &state.target.?;
        }

        fn releaseTargets(self: *Self, target: SurfaceTarget) void {
            self.gpu.destroyTexture(target.scene);
            if (target.blurred_rows) |blurred_rows| self.gpu.destroyTexture(blurred_rows);
        }

        fn blurredRowsOf(self: *Self, target: *SurfaceTarget) !zui_gpu.Texture {
            if (target.blurred_rows) |blurred_rows| return blurred_rows;
            const made = try self.gpu.createTexture(.{ .size = target.size, .format = .rgba16_float, .uses = .initMany(&.{ .render_target, .sampled }) });
            target.blurred_rows = made;
            return made;
        }

        /// At least what `writeScene` and `recordPasses` write.
        fn sceneBytes(self: *const Self, scene: anytype) u64 {
            const atlas_bytes: u64 = if (scene.glyph_atlas.texels_need_upload or !self.glyph_atlas_written) glyph_atlas_bytes else 0;
            return atlas_bytes + std.mem.sliceAsBytes(scene.clips).len + std.mem.sliceAsBytes(scene.transforms).len + std.mem.sliceAsBytes(scene.primitives).len + uniform_bytes_capacity;
        }

        /// Narrows each primitive that samples a stream to the part of its
        /// texture the producer drew, and hides one with nothing to show.
        fn sampleDrawnPartOfStreams(self: *const Self, scene: anytype, primitive_storage: anytype) void {
            for (scene.batches) |*batch| for (batch.textures()) |scene_texture| {
                if (scene.textures[scene_texture] != .stream) continue;
                const shown = self.streams.?.shownFrame(scene.textures[scene_texture].stream);
                for (primitive_storage[batch.first_primitive..][0..batch.primitive_count]) |*primitive| {
                    if (primitive.kind() != .image or primitive.image.texture != scene_texture) continue;
                    if (shown) |frame| {
                        primitive.image.source = .{ 0, 0, frame.drawn_part[0], frame.drawn_part[1] };
                    } else {
                        primitive.image.tint = .transparent;
                    }
                }
            };
        }

        fn writeScene(self: *Self, scene: anytype, counts: *FrameCounts) !void {
            const gpu = &self.gpu;
            const tables = self.tables.?;
            const atlas = self.scene_memory.?.glyph_atlas;
            if (atlas.texels_need_upload or !self.glyph_atlas_written) {
                const texels = std.mem.sliceAsBytes(&atlas.texels);
                try gpu.writeTexture(tables.glyph_atlas, .whole(.{ glyph_atlas_side, glyph_atlas_side }), texels);
                atlas.texels_need_upload = false;
                self.glyph_atlas_written = true;
                counts.bytes_uploaded += texels.len;
            }
            counts.bytes_uploaded += try writeTable(gpu, tables.clips, std.mem.sliceAsBytes(scene.clips));
            counts.bytes_uploaded += try writeTable(gpu, tables.transforms, std.mem.sliceAsBytes(scene.transforms));
            const primitive_bytes = std.mem.sliceAsBytes(scene.primitives);
            if (primitive_bytes.len > 0) try gpu.writeBuffer(tables.instances, 0, primitive_bytes);
            counts.bytes_uploaded += primitive_bytes.len;
        }

        const Recorded = struct { passes: u32, draws: u32 };

        /// The window a frame is presented to, and its swapchain.
        const PresentedTo = struct {
            swapchain: *WindowSwapchain,
            window: zui.Surface.NativeWindow,
            rows_count_up: bool,
        };

        /// One pass of the scene's batches, broken at each backdrop blur by
        /// the blur's pass along rows, then a window's present pass; each
        /// batch's uniforms written once.
        fn recordPasses(self: *Self, scene: anytype, commands: anytype, target: *SurfaceTarget, colors: Colors, presented_to: ?PresentedTo, counts: *FrameCounts) !Recorded {
            const tables = self.tables.?;
            const Primitive = @typeInfo(@TypeOf(scene.primitives)).pointer.child;
            const scene_target: zui_gpu.Target = .{ .texture = target.scene };
            var recorder: PassRecorder = .{ .passes = self.passes, .draws = self.draws };
            recorder.begin(.{ .target = scene_target, .load = .{ .clear = workingColor(self.clear_color) } });
            var uniforms: UniformWriter = .{ .bytes = self.uniform_bytes, .buffer = tables.uniforms };
            var blurs_drawn: u16 = 0;
            var variant_runs_left = variant_runs;
            for (scene.batches, 0..) |*batch, index| {
                if (batch.primitive_count == 0) continue;
                const instances: zui_gpu.BufferRange = .{
                    .buffer = tables.instances,
                    .offset = batch.first_primitive * @sizeOf(Primitive),
                    .size = batch.primitive_count * @sizeOf(Primitive),
                };
                var batch_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(target.size[0]), @floatFromInt(target.size[1]) } };
                var batch_draw: zui_gpu.Draw = .{ .pipeline = drawing_pipelines.primitives(colors, target.format), .vertex_count = pipelines.vertex_count, .instance_count = batch.primitive_count, .instances = instances };
                bindTables(&batch_draw, tables);
                for (batch.textures(), 0..) |scene_texture, slot| {
                    batch_uniforms.scene_texture_in_slot[slot] = scene_texture;
                    batch_draw.textures[pipelines.texture_slots.first_scene_texture + slot] = switch (scene.textures[scene_texture]) {
                        .glyph_atlas_page => tables.glyph_atlas,
                        .image => |image| if (@TypeOf(image) == void) unreachable else image.texture,
                        .stream => |stream| if (self.streams.?.shownFrame(stream)) |shown| shown.texture else tables.glyph_atlas,
                    };
                }
                const draw_uniforms = uniforms.writeBatch(index, batch_uniforms);
                batch_draw.uniforms[pipelines.uniform_ranges.draw] = draw_uniforms;

                if (batch.backdrop_blur_command) |command_index| blur: {
                    const region = within(scene.touchedPixels(&scene.primitives[batch.first_primitive]), target.size) orelse break :blur;
                    if (blurs_drawn == options.max_backdrop_blurs) {
                        self.backdrop_blurs_lowered += 1;
                        break :blur;
                    }
                    blurs_drawn += 1;
                    const blurred_rows = try self.blurredRowsOf(target);
                    const taps: zui_draw.BlurTaps = .gaussian(blurRadius(commands[command_index]) * scene.pixels_per_unit);
                    const blur_uniforms = uniforms.writePass(pipelines.BlurUniforms.init(region, taps.offsets[0..taps.count], taps.weights[0..taps.count]));

                    var along_rows: zui_gpu.Draw = .{ .pipeline = drawing_pipelines.blur_horizontally, .vertex_count = pipelines.vertex_count, .scissor = region };
                    along_rows.textures[pipelines.texture_slots.source] = target.scene;
                    along_rows.uniforms[pipelines.uniform_ranges.draw] = draw_uniforms;
                    along_rows.uniforms[pipelines.uniform_ranges.pass] = blur_uniforms;
                    recorder.begin(.{ .target = .{ .texture = blurred_rows }, .load = .{ .clear = @splat(0) } });
                    recorder.add(along_rows);

                    var along_columns: zui_gpu.Draw = .{ .pipeline = drawing_pipelines.blurredBackdrop(colors, target.format), .vertex_count = pipelines.vertex_count, .instance_count = batch.primitive_count, .instances = instances };
                    bindTables(&along_columns, tables);
                    along_columns.textures[pipelines.texture_slots.source] = blurred_rows;
                    along_columns.uniforms[pipelines.uniform_ranges.draw] = draw_uniforms;
                    along_columns.uniforms[pipelines.uniform_ranges.pass] = blur_uniforms;
                    recorder.begin(.{ .target = scene_target, .load = .keep });
                    recorder.add(along_columns);
                }
                if (batch.material_command) |command_index| if (materialOf(commands[command_index])) |material| {
                    if (self.gpu.materialPipeline(material)) |material_pipeline| {
                        batch_draw.pipeline = material_pipeline;
                        batch_draw.uniforms[pipelines.uniform_ranges.pass] = uniforms.writePass(material.parameters);
                        recorder.add(batch_draw);
                        continue;
                    }
                };
                if (batch.replaces) {
                    if (comptime !options.streams.layers_below) continue;
                    batch_draw.pipeline = drawing_pipelines.hole(colors, target.format);
                    recorder.add(batch_draw);
                    continue;
                }
                if (!self.draws_runs) {
                    recorder.add(batch_draw);
                    continue;
                }
                const batch_primitives = scene.primitives[batch.first_primitive..][0..batch.primitive_count];
                if (!recordRuns(&recorder, batch_draw, batch_primitives, colors, target.format, &variant_runs_left)) self.batches_past_variant_runs += 1;
            }
            if (presented_to) |presented| recordPresent(&recorder, &uniforms, target, presented);
            recorder.end();
            counts.bytes_uploaded += try uniforms.flush(&self.gpu, scene.batches.len);
            return .{ .passes = recorder.pass_count, .draws = recorder.draw_count };
        }

        /// `batch_draw` split into runs of `primitives` that one program
        /// draws, in order, each run past the first taking one of
        /// `variant_runs_left`; false when they ran out, the rest of the
        /// batch drawn by the program that draws every primitive.
        fn recordRuns(recorder: *PassRecorder, batch_draw: zui_gpu.Draw, primitives: anytype, colors: Colors, output: zui.OutputFormat, variant_runs_left: *u32) bool {
            var run_start: u32 = 0;
            var run_pipeline = drawing_pipelines.primitivesBy(made_by_every_backend.len, colors, output, variantOf(&primitives[0]));
            for (primitives[1..], 1..) |*primitive, index| {
                const pipeline = drawing_pipelines.primitivesBy(made_by_every_backend.len, colors, output, variantOf(primitive));
                if (pipeline == run_pipeline) continue;
                if (variant_runs_left.* == 0) {
                    recorder.add(runOf(batch_draw, primitives, run_start, @intCast(primitives.len), drawing_pipelines.primitives(colors, output)));
                    return false;
                }
                variant_runs_left.* -= 1;
                recorder.add(runOf(batch_draw, primitives, run_start, @intCast(index), run_pipeline));
                run_start = @intCast(index);
                run_pipeline = pipeline;
            }
            recorder.add(runOf(batch_draw, primitives, run_start, @intCast(primitives.len), run_pipeline));
            return true;
        }

        fn runOf(batch_draw: zui_gpu.Draw, primitives: anytype, start: u32, end: u32, pipeline: zui_gpu.Pipeline) zui_gpu.Draw {
            const primitive_size: u32 = @sizeOf(@TypeOf(primitives[0]));
            var run = batch_draw;
            run.pipeline = pipeline;
            run.instance_count = end - start;
            run.instances.?.offset += start * primitive_size;
            run.instances.?.size = (end - start) * primitive_size;
            return run;
        }

        /// The scene copied into the window's swapchain, an `.scrgb_fp16`
        /// one's at the monitor's SDR white.
        fn recordPresent(recorder: *PassRecorder, uniforms: *UniformWriter, target: *const SurfaceTarget, presented: PresentedTo) void {
            const swapchain_size: [2]f32 = .{ @floatFromInt(target.size[0]), @floatFromInt(target.size[1]) };
            var copy: zui_gpu.Draw = .{ .pipeline = drawing_pipelines.present(target.format), .vertex_count = pipelines.vertex_count };
            copy.textures[pipelines.texture_slots.source] = target.scene;
            copy.uniforms[pipelines.uniform_ranges.draw] = uniforms.writePass(pipelines.DrawUniforms{ .target_size = swapchain_size, .rows_count_up = @floatFromInt(@intFromBool(presented.rows_count_up)) });
            if (target.format == .scrgb_fp16) {
                copy.uniforms[pipelines.uniform_ranges.pass] = uniforms.writePass(pipelines.PresentUniforms{ .sdr_white = presented.swapchain.sdr_white.of(presented.window) });
            }
            recorder.begin(.{ .target = .{ .swapchain = presented.swapchain.handle }, .load = .{ .clear = @splat(0) } });
            recorder.add(copy);
        }

        fn bindTables(draw: *zui_gpu.Draw, tables: Tables) void {
            draw.textures[pipelines.texture_slots.clips] = tables.clips;
            draw.textures[pipelines.texture_slots.transforms] = tables.transforms;
        }

        /// Whether `surface`'s window is presented through a swapchain made to
        /// keep its alpha, as the surface asked for or, on Win32, as the
        /// host's system material needs, and so its compositor blends the
        /// window by the frame's alpha. False for a window with no swapchain.
        /// A backend whose display has no configuration with alpha falls
        /// back to one without, which this does not see.
        pub fn presentsAlpha(self: *Self, surface: zui.Surface) bool {
            if (self.drawing_through == .cpu_renderer) return self.cpu_renderer.presentsAlpha(surface);
            const state = self.stateOf(surface.window) orelse return false;
            const swapchain = state.swapchain orelse return false;
            return swapchain.keeps_alpha;
        }

        /// The swapchain the native window `window` is presented through,
        /// for reading back what it shows, or null for none.
        pub fn swapchainOf(self: *Self, window: zui.WindowId) ?zui_gpu.Swapchain {
            const state = self.stateOf(window) orelse return null;
            return if (state.swapchain) |held| held.handle else null;
        }

        /// The last frame drawn for the surface of `window`, before a native
        /// window's was presented, read back whole into `into`, rows from
        /// the top, premultiplied: 4 bytes a pixel for `.sdr`, holding sRGB's
        /// encoding, or 4 half floats for `.scrgb_fp16`, holding it extended
        /// past SDR white. Through the CPU renderer, which keeps one frame and
        /// draws every window in SDR, it is the last frame drawn for any
        /// window.
        pub fn readFrame(self: *Self, window: zui.WindowId, into: []u8) !void {
            if (self.drawing_through == .cpu_renderer) return self.readCpuRendererFrame(into);
            const state = self.stateOf(window) orelse return error.NothingDrawn;
            const target = state.target orelse return error.NothingDrawn;
            return self.gpu.readTexture(target.scene, .whole(target.size), into);
        }

        fn readCpuRendererFrame(self: *Self, into: []u8) error{ NothingDrawn, SizeMismatch }!void {
            const size = self.cpu_renderer.drawnSize();
            if (size[0] == 0 or size[1] == 0) return error.NothingDrawn;
            const drawn = std.mem.sliceAsBytes(self.cpu_renderer.drawnTexels());
            if (into.len != drawn.len) return error.SizeMismatch;
            @memcpy(into, drawn);
        }

        /// Uniforms gathered for a frame and written to the GPU at once: each
        /// batch's `DrawUniforms` at its index, and what each pass reads
        /// after them.
        const UniformWriter = struct {
            bytes: []align(16) u8,
            buffer: zui_gpu.Buffer,
            pass_end: u32 = batch_uniforms_bytes,

            fn writeBatch(writer: *UniformWriter, index: usize, uniforms: pipelines.DrawUniforms) zui_gpu.BufferRange {
                const offset: u32 = @intCast(index * uniform_alignment);
                @memcpy(writer.bytes[offset..][0..@sizeOf(pipelines.DrawUniforms)], std.mem.asBytes(&uniforms));
                return .{ .buffer = writer.buffer, .offset = offset, .size = @sizeOf(pipelines.DrawUniforms) };
            }

            fn writePass(writer: *UniformWriter, uniforms: anytype) zui_gpu.BufferRange {
                const size: u32 = @sizeOf(@TypeOf(uniforms));
                const offset = writer.pass_end;
                @memcpy(writer.bytes[offset..][0..size], std.mem.asBytes(&uniforms));
                writer.pass_end = std.mem.alignForward(u32, offset + size, uniform_alignment);
                return .{ .buffer = writer.buffer, .offset = offset, .size = size };
            }

            fn flush(writer: *const UniformWriter, gpu: *Gpu, batch_count: usize) !usize {
                const batch_bytes = batch_count * uniform_alignment;
                if (batch_bytes > 0) try gpu.writeBuffer(writer.buffer, 0, writer.bytes[0..batch_bytes]);
                const pass_bytes = writer.bytes[batch_uniforms_bytes..writer.pass_end];
                if (pass_bytes.len > 0) try gpu.writeBuffer(writer.buffer, batch_uniforms_bytes, pass_bytes);
                return batch_bytes + pass_bytes.len;
            }
        };
    };
}

/// A start report as a line of text: which backend started, and what
/// became of each named before it.
///
/// ```zig
/// std.log.info("{f}", .{zui_gpu_renderer.ReportText{ .report = renderer.startReport() }});
/// // direct3d12 started, after recording failed with error.DriverMissing
/// ```
pub const ReportText = struct {
    report: zui_gpu.StartReport,

    pub fn format(text: ReportText, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const report = text.report;
        if (report.startedApi()) |api| try writer.print("{t} started", .{api}) else try writer.writeAll("no backend started");
        var attempts_written: usize = 0;
        for (report.attempts) |attempt| {
            if (attempt.outcome == .not_tried or attempt.outcome == .started) continue;
            try writer.writeAll(if (attempts_written == 0) (if (report.started != null) ", after " else ": ") else ", ");
            switch (attempt.outcome) {
                .failed => |err| try writer.print("{t} failed with error.{t}", .{ attempt.api, err }),
                .switched_off => try writer.print("{t} switched off by {s}", .{ attempt.api, backend_switch.variable }),
                .not_tried, .started => unreachable,
            }
            attempts_written += 1;
        }
        if (report.materials_unavailable > 0) try writer.print("; {d} materials drawn as their fallbacks", .{report.materials_unavailable});
    }
};

/// Passes and their draws laid out in storage reserved for a frame, each
/// pass's draws following the last's.
const PassRecorder = struct {
    passes: []zui_gpu.Pass,
    draws: []zui_gpu.Draw,
    pass_count: u32 = 0,
    draw_count: u32 = 0,
    first_draw_of_pass: u32 = 0,

    fn begin(recorder: *PassRecorder, pass: zui_gpu.Pass) void {
        if (recorder.pass_count > 0) recorder.end();
        recorder.passes[recorder.pass_count] = pass;
        recorder.pass_count += 1;
        recorder.first_draw_of_pass = recorder.draw_count;
    }

    fn add(recorder: *PassRecorder, draw: zui_gpu.Draw) void {
        recorder.draws[recorder.draw_count] = draw;
        recorder.draw_count += 1;
    }

    fn end(recorder: *PassRecorder) void {
        recorder.passes[recorder.pass_count - 1].draws = recorder.draws[recorder.first_draw_of_pass..recorder.draw_count];
    }
};

fn defaultVariantRuns(comptime backends: []const type) u32 {
    for (backends) |Backend| {
        if (Backend.zui_api == .webgl2) return 4096;
    }
    return 0;
}

fn tupleOf(comptime types: []const type) @Tuple(&@as([types.len]type, @splat(type))) {
    var tuple: @Tuple(&@as([types.len]type, @splat(type))) = undefined;
    inline for (types, 0..) |T, index| tuple[index] = T;
    return tuple;
}

/// The native windows a renderer presents to, where one of its backends
/// does too.
const presented_window_kinds: zui.SurfaceKinds = .initMany(&.{ .win32, .wayland, .x11, .web });

fn surfacesDrawnThrough(comptime backends: []const type) zui.SurfaceKinds {
    var kinds: zui.SurfaceKinds = .initOne(.offscreen);
    for (backends) |Backend| kinds.setUnion(Backend.zui_surfaces.intersectWith(presented_window_kinds));
    return kinds;
}

/// Whether a window's framebuffer on `api` holds its rows from the bottom
/// up, as OpenGL's does.
fn windowRowsCountUp(api: zui_gpu.Api) bool {
    return switch (api) {
        .opengl, .opengl_es, .webgl2 => true,
        .direct3d12, .vulkan, .metal, .webgpu, .recording => false,
    };
}

fn everyBackendDeclaresRenderThread(comptime backends: []const type) bool {
    for (backends) |Backend| {
        if (!@hasDecl(Backend, "zui_render_thread") or !Backend.zui_render_thread) return false;
    }
    return true;
}

fn tableSize(entries: u32) [2]u32 {
    return .{ pipelines.table_row_texels, std.math.divCeil(u32, @max(entries, 1), pipelines.table_row_texels) catch unreachable };
}

/// `entries`, 16 bytes a texel, written along the table's rows from the
/// first: its whole rows, then what is left in one row more.
fn writeTable(gpu: anytype, table: zui_gpu.Texture, entries: []const u8) !usize {
    const texel_bytes = 16;
    const texel_count: u32 = @intCast(entries.len / texel_bytes);
    const whole_rows = texel_count / pipelines.table_row_texels;
    const row_bytes = pipelines.table_row_texels * texel_bytes;
    if (whole_rows > 0) try gpu.writeTexture(table, .{ .width = pipelines.table_row_texels, .height = whole_rows }, entries[0 .. whole_rows * row_bytes]);
    const rest = texel_count % pipelines.table_row_texels;
    if (rest > 0) try gpu.writeTexture(table, .{ .y = whole_rows, .width = rest, .height = 1 }, entries[whole_rows * row_bytes ..]);
    return entries.len;
}

/// The pixels of `box` within a target of `size`, or null for none.
fn within(box: zui_draw.PixelBox, size: [2]u32) ?zui_gpu.PixelRegion {
    const right = @min(box.right, @as(i32, @intCast(size[0])));
    const bottom = @min(box.bottom, @as(i32, @intCast(size[1])));
    const left = @max(box.left, 0);
    const top = @max(box.top, 0);
    if (left >= right or top >= bottom) return null;
    return .{ .x = @intCast(left), .y = @intCast(top), .width = @intCast(right - left), .height = @intCast(bottom - top) };
}

fn blurRadius(command: anytype) f32 {
    if (!@hasField(@TypeOf(command.payload), "backdrop_blur")) return 0;
    return switch (command.payload) {
        .backdrop_blur => |blur| blur.radius,
        else => 0,
    };
}

fn materialOf(command: anytype) ?zui_gpu.Material {
    if (!@hasField(@TypeOf(command.payload), "material")) return null;
    return switch (command.payload) {
        .material => |material| if (@TypeOf(material.handle) == zui_gpu.Material) material.handle else null,
        else => null,
    };
}

/// The variant of the primitive program that draws `primitive`, or null
/// for the program that draws every primitive.
fn variantOf(primitive: anytype) ?pipelines.PrimitiveVariant {
    const header = primitive.header;
    if (header.transform != 0) return null;
    return switch (header.kind) {
        .rectangle => switch (header.fill) {
            .solid => .{ .drawn = .solid_rectangles, .rounded = anyNonZero(primitive.rectangle.radii), .bordered = anyNonZero(primitive.rectangle.edge.border_widths) },
            .linear_gradient => .{ .drawn = .gradients, .rounded = anyNonZero(primitive.rectangle.radii) },
        },
        .glyph => .{ .drawn = .glyphs },
        .image => .{ .drawn = .images, .rounded = anyNonZero(primitive.image.radii) },
        .shadow => .{ .drawn = .shadows, .rounded = anyNonZero(primitive.shadow.radii) },
        .segment, .fill => null,
    };
}

fn anyNonZero(values: [4]f32) bool {
    return values[0] != 0 or values[1] != 0 or values[2] != 0 or values[3] != 0;
}

/// `color` as a pass clears to it: sRGB's encoding, premultiplied.
fn workingColor(color: zui.Color) [4]f32 {
    const alpha = @as(f32, @floatFromInt(color.a)) / 255;
    return .{
        @as(f32, @floatFromInt(color.r)) / 255 * alpha,
        @as(f32, @floatFromInt(color.g)) / 255 * alpha,
        @as(f32, @floatFromInt(color.b)) / 255 * alpha,
        alpha,
    };
}

test "a report names the backend that started and why each before it did not" {
    const attempts = [_]zui_gpu.Attempt{
        .{ .api = .recording, .outcome = .{ .failed = error.DriverMissing } },
        .{ .api = .direct3d12, .outcome = .started },
    };
    var buffer: [128]u8 = undefined;
    const written = try std.fmt.bufPrint(&buffer, "{f}", .{ReportText{ .report = .{ .attempts = &attempts, .started = 1, .materials_unavailable = 0 } }});
    try std.testing.expectEqualStrings("direct3d12 started, after recording failed with error.DriverMissing", written);
    const none = try std.fmt.bufPrint(&buffer, "{f}", .{ReportText{ .report = .{ .attempts = attempts[0..1], .started = null, .materials_unavailable = 0 } }});
    try std.testing.expectEqualStrings("no backend started: recording failed with error.DriverMissing", none);
}

test "a report names the backends switched off" {
    const attempts = [_]zui_gpu.Attempt{
        .{ .api = .vulkan, .outcome = .switched_off },
        .{ .api = .opengl, .outcome = .{ .failed = error.NoSuitableAdapter } },
        .{ .api = .opengl_es, .outcome = .started },
    };
    var buffer: [160]u8 = undefined;
    const written = try std.fmt.bufPrint(&buffer, "{f}", .{ReportText{ .report = .{ .attempts = &attempts, .started = 2, .materials_unavailable = 0 } }});
    try std.testing.expectEqualStrings("opengl_es started, after vulkan switched off by ZUI_GPU_BACKENDS, opengl failed with error.NoSuitableAdapter", written);
}

test "a target is cleared to its color premultiplied, in sRGB's encoding" {
    try std.testing.expectEqual([4]f32{ 1, 1, 1, 1 }, workingColor(.white));
    const translucent = workingColor(.rgba(0x80808080));
    try std.testing.expectApproxEqAbs(@as(f32, 128.0 / 255.0 * 128.0 / 255.0), translucent[0], 1e-6);
}

test "a blur's region is its touched pixels within the target, or none" {
    try std.testing.expectEqual(zui_gpu.PixelRegion{ .x = 0, .y = 2, .width = 10, .height = 3 }, within(.{ .left = -4, .top = 2, .right = 30, .bottom = 5 }, .{ 10, 10 }).?);
    try std.testing.expectEqual(null, within(.{ .left = 12, .top = 2, .right = 30, .bottom = 5 }, .{ 10, 10 }));
}

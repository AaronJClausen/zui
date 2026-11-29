const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const primitives = @import("primitives.zig");
const scene_ = @import("scene.zig");
const scene_builder = @import("scene_builder.zig");
const reference = @import("reference.zig");
const Diagnostics = @import("diagnostics.zig").Diagnostics;

/// The renderer for `offscreen` surfaces: each frame built into a scene
/// and executed by the CPU reference into a target of its own, reserved
/// at `init`, which the caller reads back. Its pixels are the same on
/// every machine and in every optimize mode. Its images are
/// `zui_draw.reference.Image`s, made with no GPU; it draws every corner
/// shape, gradients, shadows and transforms, and colors past SDR white
/// into a `.scrgb_fp16` target. Text is drawn on the pixel grid, in the
/// fonts it is given at `init`.
///
/// ```zig
/// const Ui = zui.Context(zui_app.contextConfig(zui_draw.CpuRenderer, .{ .Text = MyText }));
/// var renderer: zui_draw.CpuRenderer = try .init(gpa, &text, .{ .target_size_limit = .{ 640, 384 } });
/// defer renderer.deinit(gpa);
/// try renderer.zuiSubmit(.{ .offscreen = .{ .size = .{ 640, 384 } } }, frame);
/// const drawn = renderer.sdrTarget(); // its texels, premultiplied, the top row first
/// ```
pub const CpuRenderer = CpuRendererWith(.{});

/// `CpuRenderer` drawing with `options`, for a test that shows a suite
/// catches a mutation of the reference.
pub fn CpuRendererWith(comptime draw_options: reference.DrawOptions) type {
    return struct {
        const Self = @This();

        pub const zui_surfaces: zui.SurfaceKinds = .initOne(.offscreen);
        pub const zui_commands: zui.CommandSet = .initMany(&.{ .gradient, .shadow, .transform });
        pub const zui_corner_shapes: zui.CornerShapeSet = .initFull();
        pub const zui_extended_color = true;
        pub const zui_output_formats: zui.OutputFormats = .initMany(&.{ .sdr, .scrgb_fp16 });
        pub const ImageHandle = reference.Image;
        pub const glyph_placement: zui_glyphs.Placement = .pixel_grid;

        pub const Options = struct {
            /// The largest surface it draws, on each side, in pixels.
            target_size_limit: [2]u32 = .{ 1440, 900 },
            /// The targets it reserves, one for each format: a surface of a
            /// format not reserved is refused.
            output_formats: zui.OutputFormats = .initOne(.sdr),
            capacities: scene_builder.Capacities = .{},
        };

        /// What every frame's target is cleared to before it is drawn.
        clear_color: zui.Color = .black,
        fonts: zui_glyphs.Fonts,
        storage: BuilderStorage,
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
            return .{
                .fonts = .of(text),
                .storage = try .init(gpa, options.capacities),
                .sdr_texels = sdr_texels,
                .half_float_texels = half_float_texels,
                .target_size_limit = options.target_size_limit,
            };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.storage.deinit(gpa);
            gpa.free(self.half_float_texels);
            gpa.free(self.sdr_texels);
        }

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
            const offscreen = switch (surface) {
                .offscreen => |offscreen| offscreen,
                else => return error.UnsupportedSurface,
            };
            const size = offscreen.size;
            if (size[0] > self.target_size_limit[0] or size[1] > self.target_size_limit[1]) return error.TargetTooLarge;
            const commands = frame.commands();
            const RenderCommand = @typeInfo(@TypeOf(commands)).pointer.child;
            const Builder = scene_builder.SceneBuilder(RenderCommand);
            var builder = self.storage.builder(Builder);
            builder.build(commands, frame.params, &self.fonts, .{ .extended_range = offscreen.format == .scrgb_fp16, .materials = false });
            const scene = builder.scene();
            self.diagnostics = scene.diagnostics;
            switch (offscreen.format) {
                inline else => |format| {
                    const target = self.targetOf(format, size) orelse return error.OutputFormatNotReserved;
                    reference.clear(target, self.clear_color);
                    reference.drawSceneWith(scene, target, {}, draw_options);
                },
            }
            if (kinds) |marked| {
                const map: reference.KindMap = .{ .kinds = marked, .width = size[0], .height = size[1] };
                map.clear();
                reference.markKinds(scene, map, {});
            }
            self.drawn_size = size;
            self.drawn_format = offscreen.format;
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

/// The scene builder's memory, reserved once for a builder of any
/// context's commands: its records hold either color type, and its
/// textures images of `reference.Image` or none.
const BuilderStorage = struct {
    const alignment: std.mem.Alignment = .@"8";
    const largest_primitive = @sizeOf(primitives.Primitives(zui.ExtendedColor).Primitive);
    const largest_texture = @sizeOf(scene_.Texture(reference.Image));
    /// A transform stack's entry: an affine map and its index.
    const largest_transform_level = 32;

    capacities: scene_builder.Capacities,
    primitives: []align(8) u8,
    clips: []primitives.Clip,
    transforms: []primitives.Transform,
    textures: []align(8) u8,
    batches: []scene_.Batch,
    clip_stack: []u16,
    transform_stack: []align(8) u8,
    glyph_atlas: *scene_.GlyphAtlas,
    text_store: *scene_.TextStore,

    fn init(gpa: std.mem.Allocator, capacities: scene_builder.Capacities) error{OutOfMemory}!BuilderStorage {
        const clip_count = @max(1, capacities.clips);
        const transform_count = @max(1, capacities.transforms);
        const primitive_bytes = try gpa.alignedAlloc(u8, alignment, @as(usize, capacities.primitives) * largest_primitive);
        errdefer gpa.free(primitive_bytes);
        const clips = try gpa.alloc(primitives.Clip, clip_count);
        errdefer gpa.free(clips);
        const transforms = try gpa.alloc(primitives.Transform, transform_count);
        errdefer gpa.free(transforms);
        const texture_bytes = try gpa.alignedAlloc(u8, alignment, @as(usize, capacities.textures) * largest_texture);
        errdefer gpa.free(texture_bytes);
        const batches = try gpa.alloc(scene_.Batch, capacities.batches);
        errdefer gpa.free(batches);
        const clip_stack = try gpa.alloc(u16, clip_count);
        errdefer gpa.free(clip_stack);
        const transform_stack = try gpa.alignedAlloc(u8, alignment, @as(usize, transform_count) * largest_transform_level);
        errdefer gpa.free(transform_stack);
        const glyph_atlas: *scene_.GlyphAtlas = try .create(gpa);
        errdefer glyph_atlas.destroy(gpa);
        const text_store = try gpa.create(scene_.TextStore);
        errdefer gpa.destroy(text_store);
        text_store.* = try .init(gpa, capacities.text_store);
        return .{
            .capacities = capacities,
            .primitives = primitive_bytes,
            .clips = clips,
            .transforms = transforms,
            .textures = texture_bytes,
            .batches = batches,
            .clip_stack = clip_stack,
            .transform_stack = transform_stack,
            .glyph_atlas = glyph_atlas,
            .text_store = text_store,
        };
    }

    fn deinit(self: *BuilderStorage, gpa: std.mem.Allocator) void {
        self.text_store.deinit(gpa);
        gpa.destroy(self.text_store);
        self.glyph_atlas.destroy(gpa);
        gpa.free(self.transform_stack);
        gpa.free(self.clip_stack);
        gpa.free(self.batches);
        gpa.free(self.textures);
        gpa.free(self.transforms);
        gpa.free(self.clips);
        gpa.free(self.primitives);
    }

    /// A builder of `Builder`'s commands over this memory. Its glyph atlas
    /// and text store are kept between frames, so a glyph is rasterized
    /// once and a text laid out once.
    fn builder(self: *const BuilderStorage, comptime Builder: type) Builder {
        if (Builder.ImageHandle != reference.Image and Builder.ImageHandle != void) {
            @compileError("zui_draw: CpuRenderer draws frames whose images are zui_draw.reference.Image, got " ++ @typeName(Builder.ImageHandle));
        }
        const TransformLevel = @typeInfo(@FieldType(Builder, "transform_stack")).pointer.child;
        comptime std.debug.assert(@sizeOf(TransformLevel) <= largest_transform_level);
        return .{
            .primitive_storage = viewAs(Builder.Primitive, self.primitives, self.capacities.primitives),
            .clip_storage = self.clips,
            .transform_storage = self.transforms,
            .texture_storage = viewAs(Builder.Texture, self.textures, self.capacities.textures),
            .batch_storage = self.batches,
            .clip_stack = self.clip_stack,
            .transform_stack = viewAs(TransformLevel, self.transform_stack, self.transforms.len),
            .glyph_atlas = self.glyph_atlas,
            .text_store = self.text_store,
        };
    }

    fn viewAs(comptime T: type, bytes: []align(8) u8, count: usize) []T {
        comptime std.debug.assert(@alignOf(T) <= alignment.toByteUnits());
        std.debug.assert(count * @sizeOf(T) <= bytes.len);
        const elements: [*]T = @ptrCast(bytes.ptr);
        return elements[0..count];
    }
};

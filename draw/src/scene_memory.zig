const std = @import("std");
const zui = @import("zui");
const primitives = @import("primitives.zig");
const scene_ = @import("scene.zig");
const scene_builder = @import("scene_builder.zig");

/// A scene builder's memory, reserved by `init` before the commands it
/// builds are known, for a renderer that takes any context's frames: its
/// records hold either color type, and its textures images of
/// `ImageHandle` or none. The builder over it keeps its state, its texts
/// and its glyph atlas from one frame to the next, while its frames are of
/// one command type.
///
/// ```zig
/// var memory: zui_draw.SceneMemory(MyImage) = try .init(gpa, .{});
/// defer memory.deinit(gpa);
/// // Each frame, whatever context made it:
/// const commands = frame.commands();
/// const builder = memory.builder(zui_draw.SceneBuilder(@typeInfo(@TypeOf(commands)).pointer.child));
/// builder.build(commands, frame.params, &text, .{});
/// ```
pub fn SceneMemory(comptime ImageHandle: type) type {
    return SceneMemoryOf(ImageHandle, false);
}

/// `SceneMemory` that also reserves the edge table of `capacities.edges`
/// when `draws_paths`, for builders whose commands draw paths, as a
/// renderer declaring the `path` command needs:
///
/// ```zig
/// var memory: zui_draw.SceneMemoryOf(MyImage, true) = try .init(gpa, .{ .edges = 1 << 14 });
/// const builder = memory.builder(zui_draw.SceneBuilder(Ui.RenderCommand));
/// builder.buildWithPaths(frame.commands(), frame.paths(), frame.params, &text, .{ .paths = true });
/// ```
pub fn SceneMemoryOf(comptime ImageHandle: type, comptime draws_paths: bool) type {
    return struct {
        const Self = @This();
        const alignment: std.mem.Alignment = .@"8";
        const largest_primitive = @sizeOf(primitives.Primitives(zui.ExtendedColor).Primitive);
        const largest_texture = @max(@sizeOf(scene_.Texture(ImageHandle)), @sizeOf(scene_.Texture(void)));
        /// A transform stack's entry: an affine map and its index.
        const largest_transform_level = 32;
        const largest_kept_text = 192;
        const largest_builder = 1024;

        capacities: scene_builder.Capacities,
        primitives: []align(8) u8,
        clips: []primitives.Clip,
        transforms: []primitives.Transform,
        textures: []align(8) u8,
        batches: []scene_.Batch,
        edges: if (draws_paths) []primitives.FillEdge else void,
        clip_stack: []u16,
        transform_stack: []align(8) u8,
        kept_texts: []align(8) u8,
        glyph_atlas: *scene_.GlyphAtlas,
        text_store: *scene_.TextStore,
        /// The builder `builder` last gave, and the name of its type.
        builder_bytes: [largest_builder]u8 align(16) = undefined,
        builder_type: ?[]const u8 = null,

        pub fn init(gpa: std.mem.Allocator, capacities: scene_builder.Capacities) error{OutOfMemory}!Self {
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
            const edges = if (draws_paths) try gpa.alloc(primitives.FillEdge, capacities.edges) else {};
            errdefer if (draws_paths) gpa.free(edges);
            const clip_stack = try gpa.alloc(u16, clip_count);
            errdefer gpa.free(clip_stack);
            const transform_stack = try gpa.alignedAlloc(u8, alignment, @as(usize, transform_count) * largest_transform_level);
            errdefer gpa.free(transform_stack);
            const kept_texts = try gpa.alignedAlloc(u8, alignment, @as(usize, capacities.text_store.runs) * largest_kept_text);
            errdefer gpa.free(kept_texts);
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
                .edges = edges,
                .clip_stack = clip_stack,
                .transform_stack = transform_stack,
                .kept_texts = kept_texts,
                .glyph_atlas = glyph_atlas,
                .text_store = text_store,
            };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            self.text_store.deinit(gpa);
            gpa.destroy(self.text_store);
            self.glyph_atlas.destroy(gpa);
            gpa.free(self.kept_texts);
            gpa.free(self.transform_stack);
            gpa.free(self.clip_stack);
            if (draws_paths) gpa.free(self.edges);
            gpa.free(self.batches);
            gpa.free(self.textures);
            gpa.free(self.transforms);
            gpa.free(self.clips);
            gpa.free(self.primitives);
        }

        /// A builder of `Builder`'s commands over this memory: the one last
        /// given, while `Builder` is the same type, and otherwise a new one,
        /// which keeps no text from the last.
        pub fn builder(self: *Self, comptime Builder: type) *Builder {
            if (Builder.ImageHandle != ImageHandle and Builder.ImageHandle != void) {
                @compileError("zui_draw: this SceneMemory holds images of " ++ @typeName(ImageHandle) ++ ", got " ++ @typeName(Builder.ImageHandle));
            }
            if (Builder.draws_paths and !draws_paths) {
                @compileError("zui_draw: a builder that draws paths needs a SceneMemoryOf(" ++ @typeName(ImageHandle) ++ ", true)");
            }
            comptime std.debug.assert(@sizeOf(Builder) <= largest_builder and @alignOf(Builder) <= 16);
            const kept: *Builder = @ptrCast(@alignCast(&self.builder_bytes));
            const name = @typeName(Builder);
            if (self.builder_type) |built_for| if (std.mem.eql(u8, built_for, name)) return kept;
            const TransformLevel = @typeInfo(@FieldType(Builder, "transform_stack")).pointer.child;
            const KeptText = @typeInfo(@FieldType(Builder, "kept_texts")).pointer.child;
            comptime std.debug.assert(@sizeOf(TransformLevel) <= largest_transform_level);
            comptime std.debug.assert(@sizeOf(KeptText) <= largest_kept_text);
            const kept_texts = viewAs(KeptText, self.kept_texts, self.capacities.text_store.runs);
            for (kept_texts) |*kept_text| kept_text.frame = KeptText.never;
            kept.* = .{
                .primitive_storage = viewAs(Builder.Primitive, self.primitives, self.capacities.primitives),
                .clip_storage = self.clips,
                .transform_storage = self.transforms,
                .texture_storage = viewAs(Builder.Texture, self.textures, self.capacities.textures),
                .batch_storage = self.batches,
                .edge_storage = if (Builder.draws_paths) self.edges else &.{},
                .clip_stack = self.clip_stack,
                .transform_stack = viewAs(TransformLevel, self.transform_stack, self.transforms.len),
                .kept_texts = kept_texts,
                .glyph_atlas = self.glyph_atlas,
                .text_store = self.text_store,
            };
            self.builder_type = name;
            return kept;
        }

        fn viewAs(comptime T: type, bytes: []align(8) u8, count: usize) []T {
            comptime std.debug.assert(@alignOf(T) <= alignment.toByteUnits());
            std.debug.assert(count * @sizeOf(T) <= bytes.len);
            const elements: [*]T = @ptrCast(bytes.ptr);
            return elements[0..count];
        }
    };
}

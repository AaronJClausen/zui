const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const primitives = @import("primitives.zig");
const scene_ = @import("scene.zig");
const diagnostics_ = @import("diagnostics.zig");
const Clip = primitives.Clip;
const Transform = primitives.Transform;
const Batch = scene_.Batch;
const GlyphAtlas = scene_.GlyphAtlas;
const Capacity = diagnostics_.Capacity;
const Diagnostics = diagnostics_.Diagnostics;

/// What the device a scene is built for cannot draw, known only once it
/// has started. The builder draws each such thing another way and lists
/// it in `Diagnostics.lowered`.
pub const Device = struct {
    /// The corner shapes it draws; the others are drawn round.
    corner_shapes: zui.CornerShapeSet = .initFull(),
    /// Its target holds colors past SDR white and outside sRGB's gamut, as
    /// a half-float target does. Without, each `ExtendedColor` is clamped
    /// to 0 and 1.
    extended_range: bool = true,
    /// It has material pipelines, so each material is a batch of its own
    /// that its pipeline draws. Without, as on the processor, a material
    /// is a rectangle in its fallback among the others.
    materials: bool = true,
    /// It blurs what lies beneath a backdrop blur, so each is a batch of
    /// its own, a rectangle in its tint, that names its command. Without,
    /// as on the processor, a backdrop blur is a rectangle in its tint
    /// among the others.
    backdrop_blurs: bool = false,
    /// It draws segments and bands, so each path is built into them.
    /// Without, each path is drawn as rectangles and listed as lowered.
    paths: bool = false,
};

/// How much a scene builder reserves at `init`, and so the most a scene
/// holds of each. The clips and transforms each count their entry 0.
pub const Capacities = struct {
    primitives: u32 = 1 << 16,
    clips: u16 = 4096,
    transforms: u16 = 1024,
    textures: u16 = 256,
    batches: u32 = 1024,
    /// The fills' edges, 16 bytes each; reserved only by a builder whose
    /// commands draw paths.
    edges: u32 = 1 << 16,
    /// The texts whose glyphs and records are kept from one frame to
    /// the next.
    text_store: zui_glyphs.RunStoreCapacities = .{},
};

/// The largest magnitude of any coordinate, and of any radius or blur, a
/// scene holds.
pub const coordinate_limit: f32 = 0x1p24;
pub const radius_limit: f32 = 16384;
/// The most pixels a target has on a side.
pub const target_side_limit = 16384;
/// How far a chamfer's cut moves for each pixel its shape is grown by.
pub const chamfer_inset: f32 = 0.58578646;

/// Every command a frame can hold. A command the core adds fails to
/// compile in `kindOf` until the builder draws it.
const CommandKind = enum {
    rectangle,
    border,
    text,
    image,
    clip_begin,
    clip_end,
    custom,
    gradient,
    shadow,
    backdrop_blur,
    transform_begin,
    transform_end,
    material,
    path,
    stream,
};

fn kindOf(comptime tag_name: []const u8) CommandKind {
    if (!@hasField(CommandKind, tag_name)) @compileError("zui_draw: the scene builder makes nothing of the command `" ++ tag_name ++ "`");
    return @field(CommandKind, tag_name);
}

fn checkRenderCommand(comptime RenderCommand: type) void {
    const is_render_command = @typeInfo(RenderCommand) == .@"struct" and @hasDecl(RenderCommand, "Payload") and
        @hasDecl(RenderCommand, "Rectangle") and @hasField(RenderCommand, "payload") and @hasField(RenderCommand, "bounds");
    if (!is_render_command) @compileError("zui_draw: SceneBuilder takes a context's command type, such as Ui.RenderCommand, got " ++ @typeName(RenderCommand));
}

/// Builds a frame's commands into a `Scene`: primitives in paint order,
/// batches, and the clip, transform and texture tables. Its memory, the
/// glyph atlas among it, is reserved by `init`. A command whose
/// primitives do not all fit is left out whole and counted by the
/// capacity's name, and a clip or transform that does not fit leaves out
/// every command inside it.
///
/// ```zig
/// var builder: zui_draw.SceneBuilder(Ui.RenderCommand) = try .init(gpa, .{});
/// defer builder.deinit(gpa);
/// // Each frame:
/// builder.build(frame.commands(), frame.params, &text, .{ .corner_shapes = .initOne(.round) });
/// const scene = builder.scene();
/// ```
pub fn SceneBuilder(comptime RenderCommand: type) type {
    comptime checkRenderCommand(RenderCommand);
    return struct {
        const Self = @This();
        pub const Color = @FieldType(RenderCommand.Rectangle, "color");
        pub const ImageHandle = if (RenderCommand.has_image) @FieldType(RenderCommand.Image, "handle") else void;
        pub const Primitive = primitives.Primitives(Color).Primitive;
        pub const Scene = scene_.Scene(Color, ImageHandle);
        pub const Texture = scene_.Texture(ImageHandle);
        /// The columns a frame's `path` commands index, `Frame.paths()`.
        pub const PathData = zui.PathDataWith(Color);
        /// Whether the commands hold `path` commands, which only
        /// `buildWithPaths` builds, with their columns.
        pub const draws_paths = @hasDecl(RenderCommand, "draws_paths") and RenderCommand.draws_paths;
        const PathPaint = zui.PathPaintWith(Color);

        /// What a text command drew in a frame: a text whose key is the
        /// same the next frame draws the same records, as the key holds
        /// everything they are made of.
        const KeptText = struct {
            pub const never = std.math.maxInt(u64);

            key: KeptTextKey,
            /// The frame that drew it, or `never`.
            frame: u64,
            /// Where its records are; a frame reuses them in place, or
            /// copies them toward the start, while it has written no record
            /// past it.
            first_record: u32,
            /// The atlas's texture index its records hold.
            page: u16,
            placed: Pass.PlacedGlyphs,
        };

        /// Every float as its bits, so the same key is the same bytes.
        const KeptTextKey = extern struct {
            run_id: u32,
            atlas_resets: u32,
            pixels_per_unit: u32,
            header: primitives.Header,
            color: std.meta.Int(.unsigned, @bitSizeOf(Color)),
            rect: [4]u32,
            clip_box: [4]u32,
            /// Zero when no transform moves the text.
            to_device: [6]u32,
        };

        const TransformLevel = struct {
            /// From the layout units inside the transform to the device's
            /// layout units.
            to_device_units: zui.Affine,
            index: u16,
        };

        primitive_storage: []Primitive,
        clip_storage: []Clip,
        transform_storage: []Transform,
        texture_storage: []Texture,
        batch_storage: []Batch,
        /// Empty unless the commands draw paths.
        edge_storage: []primitives.FillEdge = &.{},
        clip_stack: []u16,
        transform_stack: []TransformLevel,
        /// Kept between frames, so a glyph is rasterized once. Whoever
        /// uploads its texels clears its `changed`.
        glyph_atlas: *GlyphAtlas,
        /// Kept between frames, so a text that has not changed is laid
        /// out once.
        text_store: *scene_.TextStore,
        /// What each text command drew, by its text ordinal: a text drawn
        /// the same way finds its records where the last frame left them.
        /// Empty, as `init` never leaves it, keeps none.
        kept_texts: []KeptText = &.{},
        /// Where this frame may have written records: the last frame's past
        /// it are as it left them. All of them once a command was taken back.
        rewritten_through: u32 = 0,
        /// Frames built.
        frame: u64 = 0,

        primitive_count: u32 = 0,
        edge_count: u32 = 0,
        clip_count: u16 = 0,
        transform_count: u16 = 0,
        texture_count: u16 = 0,
        batch_count: u32 = 0,
        target_size: [2]u32 = .{ 0, 0 },
        pixels_per_unit: f32 = 1,
        diagnostics: Diagnostics = .{},
        /// Kept across frames, which each start their diagnostics afresh.
        peak_needed: std.EnumArray(Capacity, u32) = .initFill(0),

        pub fn init(gpa: std.mem.Allocator, capacities: Capacities) error{OutOfMemory}!Self {
            const primitive_storage = try gpa.alloc(Primitive, capacities.primitives);
            errdefer gpa.free(primitive_storage);
            const clip_storage = try gpa.alloc(Clip, @max(1, capacities.clips));
            errdefer gpa.free(clip_storage);
            const transform_storage = try gpa.alloc(Transform, @max(1, capacities.transforms));
            errdefer gpa.free(transform_storage);
            const texture_storage = try gpa.alloc(Texture, capacities.textures);
            errdefer gpa.free(texture_storage);
            const batch_storage = try gpa.alloc(Batch, capacities.batches);
            errdefer gpa.free(batch_storage);
            const edge_storage = try gpa.alloc(primitives.FillEdge, if (draws_paths) capacities.edges else 0);
            errdefer gpa.free(edge_storage);
            const clip_stack = try gpa.alloc(u16, clip_storage.len);
            errdefer gpa.free(clip_stack);
            const transform_stack = try gpa.alloc(TransformLevel, transform_storage.len);
            errdefer gpa.free(transform_stack);
            const glyph_atlas: *GlyphAtlas = try .create(gpa);
            errdefer glyph_atlas.destroy(gpa);
            const text_store = try gpa.create(scene_.TextStore);
            errdefer gpa.destroy(text_store);
            text_store.* = try .init(gpa, capacities.text_store);
            errdefer text_store.deinit(gpa);
            const kept_texts = try gpa.alloc(KeptText, capacities.text_store.runs);
            for (kept_texts) |*kept| kept.frame = KeptText.never;
            return .{
                .kept_texts = kept_texts,
                .primitive_storage = primitive_storage,
                .clip_storage = clip_storage,
                .transform_storage = transform_storage,
                .texture_storage = texture_storage,
                .batch_storage = batch_storage,
                .edge_storage = edge_storage,
                .clip_stack = clip_stack,
                .transform_stack = transform_stack,
                .glyph_atlas = glyph_atlas,
                .text_store = text_store,
            };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.kept_texts);
            self.text_store.deinit(gpa);
            gpa.destroy(self.text_store);
            self.glyph_atlas.destroy(gpa);
            gpa.free(self.transform_stack);
            gpa.free(self.clip_stack);
            gpa.free(self.edge_storage);
            gpa.free(self.batch_storage);
            gpa.free(self.texture_storage);
            gpa.free(self.transform_storage);
            gpa.free(self.clip_storage);
            gpa.free(self.primitive_storage);
        }

        /// Replaces the scene with `commands`, a frame's, drawn into a
        /// target of `params.viewport` units at `params.scale ×
        /// params.zoom` pixels each, the same on both axes, its text in the fonts of `text`: the
        /// text contract the frame was measured with, or anything
        /// `zui_glyphs.Fonts.of` erases. The atlas gains the glyphs the
        /// frame needs. Commands that draw paths are built by
        /// `buildWithPaths`, which takes their columns.
        pub fn build(self: *Self, commands: []const RenderCommand, params: zui.FrameParams, text: anytype, device: Device) void {
            if (draws_paths) @compileError("zui_draw: a frame whose commands draw paths is built by buildWithPaths, with its Frame.paths()");
            self.buildWithPaths(commands, .empty, params, text, device);
        }

        /// `build` for commands that may draw paths, with the columns
        /// their `path` commands index.
        ///
        /// ```zig
        /// builder.buildWithPaths(frame.commands(), frame.paths(), frame.params, &text, .{ .paths = true });
        /// ```
        pub fn buildWithPaths(self: *Self, commands: []const RenderCommand, path_data: PathData, params: zui.FrameParams, text: anytype, device: Device) void {
            const fonts = zui_glyphs.Fonts.of(text);
            const pixels_per_unit = params.scale[0] * params.zoom;
            self.reset(params.viewport, pixels_per_unit);
            self.addFrameGlyphs(fonts, commands);
            var pass: Pass = .{ .builder = self, .fonts = fonts, .device = device, .pixels_per_unit = pixels_per_unit, .clip_box = self.clip_storage[0], .path_data = path_data };
            for (commands, 0..) |*command, index| pass.consume(command, @intCast(index));
            if (self.batch_count > 0) {
                const last = &self.batch_storage[self.batch_count - 1];
                if (last.primitive_count == 0 and last.then == .none) self.batch_count -= 1;
            }
            for (&self.peak_needed.values, self.diagnostics.needed.values) |*peak, needed| peak.* = @max(peak.*, needed);
            self.diagnostics.peak_needed = self.peak_needed;
        }

        pub fn scene(self: *const Self) Scene {
            return .{
                .target_size = self.target_size,
                .pixels_per_unit = self.pixels_per_unit,
                .primitives = self.primitive_storage[0..self.primitive_count],
                .clips = self.clip_storage[0..self.clip_count],
                .transforms = self.transform_storage[0..self.transform_count],
                .textures = self.texture_storage[0..self.texture_count],
                .batches = self.batch_storage[0..self.batch_count],
                .edges = self.edge_storage[0..self.edge_count],
                .glyph_atlas = self.glyph_atlas,
                .diagnostics = self.diagnostics,
            };
        }

        fn reset(self: *Self, viewport: [2]f32, pixels_per_unit: f32) void {
            self.frame += 1;
            self.rewritten_through = 0;
            self.pixels_per_unit = pixels_per_unit;
            for (&self.target_size, viewport) |*side, units| side.* = targetSide(units * pixels_per_unit);
            self.primitive_count = 0;
            self.edge_count = 0;
            self.clip_storage[0] = .{ 0, 0, @floatFromInt(self.target_size[0]), @floatFromInt(self.target_size[1]) };
            self.clip_count = 1;
            self.transform_storage[0] = .identity;
            self.transform_count = 1;
            self.texture_count = 0;
            self.batch_count = 0;
            self.diagnostics = .{};
            self.diagnostics.needed.set(.clips, 1);
            self.diagnostics.needed.set(.transforms, 1);
        }

        fn addFrameGlyphs(self: *Self, fonts: zui_glyphs.Fonts, commands: []const RenderCommand) void {
            const atlas = self.glyph_atlas;
            const overflows = atlas.overflows;
            const oversize_glyphs = atlas.oversize_glyphs;
            const raster_refusals = atlas.raster_refusals;
            self.text_store.addFrameGlyphs(atlas, fonts, commands, self.pixels_per_unit);
            self.diagnostics.texts_not_stored = self.text_store.texts_not_stored;
            self.diagnostics.glyph_atlas_full = atlas.overflows != overflows;
            self.diagnostics.oversize_glyphs = atlas.oversize_glyphs -% oversize_glyphs;
            self.diagnostics.refused_glyph_rasters = atlas.raster_refusals -% raster_refusals;
        }

        /// Where the scene stood before a command, so a command that does
        /// not fit is taken back whole.
        const Mark = struct {
            primitive_count: u32,
            edge_count: u32,
            texture_count: u16,
            batch_count: u32,
            /// What a command can change of the batch it begins in: a
            /// boundary is set only once nothing more can fail.
            last_batch_primitive_count: u32,
            last_batch_texture_slot_count: u8,
        };

        fn mark(self: *const Self) Mark {
            const last: ?*const Batch = if (self.batch_count > 0) &self.batch_storage[self.batch_count - 1] else null;
            return .{
                .primitive_count = self.primitive_count,
                .edge_count = self.edge_count,
                .texture_count = self.texture_count,
                .batch_count = self.batch_count,
                .last_batch_primitive_count = if (last) |batch| batch.primitive_count else 0,
                .last_batch_texture_slot_count = if (last) |batch| batch.texture_slot_count else 0,
            };
        }

        fn rollBack(self: *Self, to: Mark) void {
            self.primitive_count = to.primitive_count;
            self.edge_count = to.edge_count;
            self.texture_count = to.texture_count;
            self.batch_count = to.batch_count;
            if (to.batch_count > 0) {
                const last = &self.batch_storage[to.batch_count - 1];
                last.primitive_count = to.last_batch_primitive_count;
                last.texture_slot_count = to.last_batch_texture_slot_count;
            }
        }

        const Full = error{Full};

        /// Where a rectangle goes: in the open batch, or alone in a batch
        /// the material of the command at that index draws.
        const Placement = union(enum) {
            among_others,
            material_batch: u32,
            backdrop_blur_batch: BackdropBlurBatch,
            stream_hole_batch,
        };

        const BackdropBlurBatch = struct { command: u32, radius_pixels: f32 };

        /// A region of the frame drawn as nothing: the commands from a clip
        /// or transform to its end.
        const Skip = struct {
            depth: u32,
            /// The capacity that left the region out, or null when it is
            /// culled.
            left_out_for: ?Capacity,
        };

        /// What a stroke reads of a trail: a width and a color for each of
        /// its path's points, or none.
        const Trail = struct {
            widths: []const f32 = &.{},
            colors: []const Color = &.{},

            fn of(data: *const PathData, path: anytype, trail: PathPaint.Trail) Trail {
                const has_widths = trail == .widths or trail == .widths_and_colors;
                const has_colors = trail == .colors or trail == .widths_and_colors;
                return .{
                    .widths = if (has_widths) pointColumn(f32, data.widths, path) else &.{},
                    .colors = if (has_colors) pointColumn(Color, data.colors, path) else &.{},
                };
            }
        };

        /// The path's points, verbs and weights, flattened at
        /// `pixels_per_unit`; null when its ranges pass its columns.
        fn pathFlattening(data: *const PathData, path: anytype, pixels_per_unit: f32, closes_subpaths: bool) ?zui.paths.Flattening {
            if (path.first_point > data.points.len or path.point_count > data.points.len - path.first_point) return null;
            if (path.first_verb > data.verbs.len or path.verb_count > data.verbs.len - path.first_verb) return null;
            const verbs = data.verbs[path.first_verb..][0..path.verb_count];
            const weight_count = verbWeightCount(verbs);
            if (path.first_weight > data.weights.len or weight_count > data.weights.len - path.first_weight) return null;
            return .init(data.points[path.first_point..][0..path.point_count], verbs, data.weights[path.first_weight..][0..weight_count], .{
                .origin = path.origin,
                .tolerance = path.tolerance,
                .pixels_per_unit = pixels_per_unit,
                .closes_subpaths = closes_subpaths,
            });
        }

        /// A point of a stroke in the primitive's own pixels, with its half
        /// width and its color there.
        const StrokeVertex = struct {
            point: [2]f32,
            half_width: f32,
            color: Color,

            fn between(from: StrokeVertex, to: StrokeVertex, amount: f32) StrokeVertex {
                return .{
                    .point = .{ from.point[0] + (to.point[0] - from.point[0]) * amount, from.point[1] + (to.point[1] - from.point[1]) * amount },
                    .half_width = from.half_width + (to.half_width - from.half_width) * amount,
                    .color = if (std.meta.eql(from.color, to.color)) from.color else from.color.mixOklab(to.color, amount),
                };
            }
        };

        /// Records written one after another at the end of the open batch,
        /// as `addTouchingPrimitive` adds them, the batch found once and
        /// the counts kept until `finish`. Nothing else adds a record
        /// meanwhile.
        const SegmentWriter = struct {
            /// The records free when the writing began.
            records: []Primitive,
            made: u32 = 0,
            batch: ?*Batch = null,

            fn of(builder: *Self) SegmentWriter {
                return .{ .records = builder.primitive_storage[builder.primitive_count..] };
            }

            inline fn next(writer: *SegmentWriter, pass: *Pass) Full!*Primitive {
                if (writer.batch == null) writer.batch = try pass.openBatch();
                if (writer.made == writer.records.len) {
                    pass.builder.diagnostics.needed.getPtr(.primitives).* += writer.made + 1;
                    return pass.full(.primitives);
                }
                defer writer.made += 1;
                return &writer.records[writer.made];
            }

            /// The next `count` records, for `commit` to count those
            /// written, or null when fewer are free.
            fn reserve(writer: *const SegmentWriter, count: usize) ?[]Primitive {
                if (count > writer.records.len - writer.made) return null;
                return writer.records[writer.made..][0..count];
            }

            fn commit(writer: *SegmentWriter, pass: *Pass, count: usize) Full!void {
                if (count == 0) return;
                if (writer.batch == null) writer.batch = try pass.openBatch();
                writer.made += @intCast(count);
            }

            fn finish(writer: *const SegmentWriter, pass: *Pass) void {
                const batch = writer.batch orelse return;
                const builder = pass.builder;
                builder.primitive_count += writer.made;
                batch.primitive_count += writer.made;
                builder.diagnostics.needed.getPtr(.primitives).* += writer.made;
            }
        };

        /// A stroke's subpaths cut into runs, each a line between two caps,
        /// or a closed loop: the whole subpath, or each of its dashes. A
        /// run's pieces become segments as soon as the point after each is
        /// known, so each holds its neighbours; on a device that draws no
        /// paths, dots.
        const StrokeRun = struct {
            pass: *Pass,
            paint: *const PathPaint.Stroke,
            trail: Trail,
            dashes: ?DashPattern,
            clamped: *bool,
            dash_index: u8 = 0,
            /// How far the dash at `dash_index` runs on.
            dash_remaining: f32 = 0,
            vertex_count: u32 = 0,
            /// The point before `from`, or null where the run starts with a
            /// cap.
            before: ?StrokeVertex = null,
            from: StrokeVertex = undefined,
            to: StrokeVertex = undefined,
            /// The second point of the subpath's first run, which a closed
            /// loop's last piece joins.
            closure_after: ?StrokeVertex = null,
            in_first_run: bool = false,
            /// Walks the dashes without making anything.
            makes_nothing: bool = false,
            /// Every segment's painted area lies within the clip, which
            /// has area, so each touches a pixel without testing it.
            within_clip: bool = false,
            segments: u32 = 0,

            /// A path that is one open subpath, a `move` and then only
            /// `line`s, or on a device that draws paths `line`s,
            /// `quadratic`s and `cubic`s, every point within the
            /// flattening's reach, read from its points as `subpath` reads
            /// it through the flattening; false, having made nothing, for
            /// any other.
            fn openSubpath(run: *StrokeRun, flattening: *const zui.paths.Flattening) Full!bool {
                const points = flattening.points;
                const verbs = flattening.verbs;
                if (points.len == 0 or verbs.len == 0 or verbs[0] != .move) return false;
                const lines = verbCount(verbs[1..], .line);
                const curved = lines != verbs.len - 1;
                if (curved) {
                    if (!run.pass.device.paths) return false;
                    const quadratics = verbCount(verbs[1..], .quadratic);
                    const cubics = verbCount(verbs[1..], .cubic);
                    if (lines + quadratics + cubics != verbs.len - 1) return false;
                    if (1 + lines + 2 * quadratics + 3 * cubics != points.len) return false;
                } else if (verbs.len != points.len) return false;
                const origin = flattening.options.origin;
                const low, const high = placedBounds(points, origin, flattening.farthest) orelse return false;
                run.within_clip = run.reachesWithinClip(low, high);
                defer run.within_clip = false;
                const start: zui.paths.FlatPoint = .{ .point = .{ origin[0] + points[0][0], origin[1] + points[0][1] }, .from = 0, .to = 0, .amount = 0 };
                if (run.pass.device.paths) {
                    const trailed = run.trail.widths.len != 0 or run.trail.colors.len != 0;
                    const scale = run.pass.pixels_per_unit;
                    const farthest_pixel = scale * @max(@abs(low[0]), @abs(low[1]), @abs(high[0]), @abs(high[1]));
                    const pixels_tell_kept = farthest_pixel <= 8192 and scale >= 0x1p-20 and scale <= 0x1p20;
                    switch (@as(u2, @intFromBool(trailed)) << 1 | @intFromBool(curved)) {
                        0b00 => try run.straightSegments(.{ .trailed = false, .curved = false }, flattening, start, pixels_tell_kept),
                        0b01 => try run.straightSegments(.{ .trailed = false, .curved = true }, flattening, start, pixels_tell_kept),
                        0b10 => try run.straightSegments(.{ .trailed = true, .curved = false }, flattening, start, pixels_tell_kept),
                        0b11 => try run.straightSegments(.{ .trailed = true, .curved = true }, flattening, start, pixels_tell_kept),
                    }
                    return true;
                }
                run.closure_after = null;
                run.in_first_run = true;
                try run.beginSubpath(run.vertexAt(start), null);
                var last_kept = start.point;
                for (points[1..], 1..) |point, index| {
                    const reached: [2]f32 = .{ origin[0] + point[0], origin[1] + point[1] };
                    if (distanceSquared(last_kept, reached) < flattening.shortest_squared) continue;
                    last_kept = reached;
                    try run.push(run.vertexAt(.{ .point = reached, .from = @intCast(index - 1), .to = @intCast(index), .amount = 1 }));
                }
                try run.end(false);
                return true;
            }

            /// What an open subpath's reader is specialized for: a trail's
            /// widths or colors, and verbs other than `line`.
            const SubpathShape = struct { trailed: bool, curved: bool };

            /// `openSubpath`'s segments on a device that draws paths:
            /// its points kept and dropped, and each segment made, as
            /// `push`, `end` and `piece` make them, a run of points at a
            /// time, the records written one after another into the open
            /// batch and counted once the line is done.
            fn straightSegments(run: *StrokeRun, comptime shape: SubpathShape, flattening: *const zui.paths.Flattening, start: zui.paths.FlatPoint, pixels_tell_kept: bool) Full!void {
                const pass = run.pass;
                var writer: SegmentWriter = .of(pass.builder);
                const ends: StraightEnds = .{ .cap = run.cap(), .joint = run.fixedJoint() };
                const first = run.vertexAt(start);
                var reader: SubpathReader(shape) = .{
                    .run = run,
                    .points = flattening.points,
                    .verbs = flattening.verbs,
                    .origin = flattening.options.origin,
                    .tolerance = flattening.options.tolerance,
                    .shortest_squared = flattening.shortest_squared,
                    .last_kept = start.point,
                    .current = start.point,
                    .last = first.point,
                    .pixels_tell_kept = pixels_tell_kept,
                };
                var line: LineRun(shape.trailed) = .startingAt(first);
                var starts_line = true;
                while (true) {
                    const ends_line = reader.fill(&line);
                    if (ends_line) {
                        if (starts_line and line.count == 2) {
                            if (run.paint.cap == .round) try run.dot(first);
                            return;
                        }
                        line.endWithNoPoint();
                    }
                    try run.lineSegments(shape.trailed, &writer, ends, &line, starts_line, ends_line);
                    if (ends_line) break;
                    line.keepLastThree();
                    starts_line = false;
                }
                writer.finish(pass);
                run.segments += writer.made;
            }

            /// Consecutive points of a line in pixels, every four of them
            /// a segment's: before, from, to and after. A slot of zeros
            /// stands before the line's first point and after its last.
            fn LineRun(comptime trailed: bool) type {
                return struct {
                    points: [capacity][2]f32,
                    half_widths: if (trailed) [capacity]f32 else f32,
                    colors: if (trailed) [capacity]Color else Color,
                    count: usize,

                    const Line = @This();
                    const capacity = 128;

                    fn startingAt(first: StrokeVertex) Line {
                        var line: Line = undefined;
                        line.points[0] = .{ 0, 0 };
                        if (trailed) line.half_widths[0] = 0 else line.half_widths = first.half_width;
                        if (trailed) line.colors[0] = first.color else line.colors = first.color;
                        line.count = 1;
                        line.append(first);
                        return line;
                    }

                    inline fn append(line: *Line, vertex: StrokeVertex) void {
                        line.points[line.count] = vertex.point;
                        if (trailed) {
                            line.half_widths[line.count] = vertex.half_width;
                            line.colors[line.count] = vertex.color;
                        }
                        line.count += 1;
                    }

                    fn endWithNoPoint(line: *Line) void {
                        line.append(.{ .point = .{ 0, 0 }, .half_width = 0, .color = line.at(line.count - 1).color });
                    }

                    inline fn at(line: *const Line, index: usize) StrokeVertex {
                        return .{
                            .point = line.points[index],
                            .half_width = if (trailed) line.half_widths[index] else line.half_widths,
                            .color = if (trailed) line.colors[index] else line.colors,
                        };
                    }

                    fn keepLastThree(line: *Line) void {
                        const first_kept = line.count - 3;
                        line.points[0..3].* = line.points[first_kept..][0..3].*;
                        if (trailed) {
                            line.half_widths[0..3].* = line.half_widths[first_kept..][0..3].*;
                            line.colors[0..3].* = line.colors[first_kept..][0..3].*;
                        }
                        line.count = 3;
                    }
                };
            }

            /// Every segment `line` holds the four points of. Those
            /// between two joints that are all alike, within the clip, are
            /// written whole without a test of each.
            fn lineSegments(run: *StrokeRun, comptime trailed: bool, writer: *SegmentWriter, ends: StraightEnds, line: *const LineRun(trailed), starts_line: bool, ends_line: bool) Full!void {
                const pass = run.pass;
                const segment_count = line.count - 3;
                var index: usize = 0;
                if (starts_line) {
                    try run.straightSegment(trailed, writer, ends, line, 0, true, ends_line and segment_count == 1);
                    index = 1;
                }
                const jointed_end = segment_count - @intFromBool(ends_line);
                if (index < jointed_end and run.within_clip and (trailed or line.half_widths != 0)) if (ends.joint) |joint| {
                    if (writer.reserve(jointed_end - index)) |records| {
                        const header: primitives.SegmentHeader = .{ .start = joint, .finish = joint, .clip = pass.clip, .transform = pass.transform };
                        if (trailed) {
                            var made: usize = 0;
                            for (index..jointed_end) |before| {
                                const half_widths = line.half_widths[before..][0..4].*;
                                const colors = line.colors[before + 1 ..][0..2].*;
                                if ((half_widths[1] == 0 and half_widths[2] == 0) or (isTransparent(colors[0]) and isTransparent(colors[1]))) {
                                    pass.cull();
                                    continue;
                                }
                                records[made].segment = .{
                                    .header = header,
                                    .points = line.points[before..][0..4].*,
                                    .half_widths = half_widths,
                                    .from_color = pass.deviceColor(colors[0], run.clamped),
                                    .to_color = pass.deviceColor(colors[1], run.clamped),
                                };
                                made += 1;
                            }
                            try writer.commit(pass, made);
                        } else {
                            const color = pass.deviceColor(line.colors, run.clamped);
                            const half_widths: [4]f32 = @splat(line.half_widths);
                            for (records, index..) |*record, before| {
                                record.segment = .{ .header = header, .points = line.points[before..][0..4].*, .half_widths = half_widths, .from_color = color, .to_color = color };
                            }
                            try writer.commit(pass, records.len);
                        }
                        index = jointed_end;
                    }
                };
                while (index < segment_count) : (index += 1) {
                    try run.straightSegment(trailed, writer, ends, line, index, false, ends_line and index + 1 == segment_count);
                }
            }

            /// An open subpath's points in turn, each kept as the
            /// flattening keeps it and pushed as `push` pushes it.
            fn SubpathReader(comptime shape: SubpathShape) type {
                return struct {
                    run: *const StrokeRun,
                    points: []const [2]f32,
                    verbs: []const zui.PathVerb,
                    origin: [2]f32,
                    tolerance: f32,
                    shortest_squared: f32,
                    next_point: u32 = 1,
                    next_verb: u32 = 1,
                    last_kept: [2]f32,
                    /// Where the last verb read ends, kept or not.
                    current: [2]f32,
                    current_index: u32 = 0,
                    curve: Curve = .{},
                    /// The last point pushed, in pixels.
                    last: [2]f32,
                    /// Points `clearly_apart` in pixels are also far enough
                    /// apart in layout units to be kept: within 8192 pixels
                    /// of the origin, rounding moves two points by less
                    /// than `shortest_piece` against each other, and the
                    /// last point kept but not pushed is that near `last`.
                    pixels_tell_kept: bool,

                    const Reader = @This();
                    const Line = LineRun(shape.trailed);

                    const Curve = struct {
                        controls: [4][2]f32 = undefined,
                        control_count: u8 = 0,
                        piece_count: u32 = 0,
                        /// The first piece whose end is not yet read, or 0
                        /// once the curve is spent.
                        next_piece: u32 = 0,
                        from: u32 = 0,
                        to: u32 = 0,
                    };

                    const unit_weights: [4]f32 = @splat(1);

                    /// Reads points into `line` until it has no room for
                    /// `point_lanes` more and the slot past the line's end;
                    /// true once the subpath is read whole.
                    fn fill(reader: *Reader, line: *Line) bool {
                        while (line.count + point_lanes < Line.capacity) {
                            if (shape.curved) {
                                if (reader.curve.next_piece != 0) reader.readCurvePoints(line) else if (reader.next_verb < reader.verbs.len) reader.readVerb(line) else return true;
                                continue;
                            }
                            const first = reader.next_point;
                            const left = reader.points.len - first;
                            if (left == 0) return true;
                            if (left >= point_lanes) {
                                reader.next_point += point_lanes;
                                const placed_points = placedPoints(reader.points[first..][0..point_lanes], reader.origin);
                                if (reader.readsWhole(line, placed_points, point_lanes)) {
                                    if (shape.trailed) reader.readTrail(line, first);
                                    line.count += point_lanes;
                                } else for (@as([point_lanes][2]f32, @bitCast(placed_points)), first..) |point, index| {
                                    reader.read(line, .{ .point = point, .from = @intCast(index - 1), .to = @intCast(index), .amount = 1 });
                                }
                                continue;
                            }
                            for (first..reader.points.len) |index| {
                                reader.read(line, .{ .point = reader.placed(@intCast(index)), .from = @intCast(index - 1), .to = @intCast(index), .amount = 1 });
                            }
                            reader.next_point = @intCast(reader.points.len);
                        }
                        return false;
                    }

                    /// Writes the pixels of `placed_points` after the
                    /// line's last point, for the caller to count, when none
                    /// of the first `count` is dropped; false, having read
                    /// nothing, when one is.
                    inline fn readsWhole(reader: *Reader, line: *Line, placed_points: PointLanes, count: u32) bool {
                        const pixels = placed_points * @as(PointLanes, @splat(reader.run.pass.pixels_per_unit));
                        const counted = (@as(u32, 1) << @intCast(2 * count)) - 1;
                        if (!reader.pixels_tell_kept or fallsShort(reader.last, pixels, clearly_apart * clearly_apart) & counted != 0) {
                            if (fallsShort(reader.last_kept, placed_points, reader.shortest_squared) & counted != 0) return false;
                            if (fallsShort(reader.last, pixels, shortest_piece * shortest_piece) & counted != 0) return false;
                        }
                        const placed_pairs: [point_lanes][2]f32 = @bitCast(placed_points);
                        const pixel_pairs: [point_lanes][2]f32 = @bitCast(pixels);
                        line.points[line.count..][0..point_lanes].* = pixel_pairs;
                        reader.last_kept = placed_pairs[count - 1];
                        reader.last = pixel_pairs[count - 1];
                        return true;
                    }

                    inline fn read(reader: *Reader, line: *Line, point: zui.paths.FlatPoint) void {
                        if (distanceSquared(reader.last_kept, point.point) < reader.shortest_squared) return;
                        reader.last_kept = point.point;
                        const scale = reader.run.pass.pixels_per_unit;
                        const pixels: [2]f32 = .{ point.point[0] * scale, point.point[1] * scale };
                        if (distanceSquared(pixels, reader.last) < shortest_piece * shortest_piece) return;
                        reader.last = pixels;
                        line.append(if (shape.trailed) reader.run.vertexAt(point) else .{ .point = pixels, .half_width = undefined, .color = undefined });
                    }

                    /// The trail's widths and colors at the `point_lanes`
                    /// points from `first`, each as `vertexAt` finds it.
                    inline fn readTrail(reader: *const Reader, line: *Line, first: u32) void {
                        const run = reader.run;
                        const half_widths = line.half_widths[line.count..][0..point_lanes];
                        const colors = line.colors[line.count..][0..point_lanes];
                        const has_widths = first + point_lanes <= run.trail.widths.len;
                        const has_colors = Color == zui.Color and first + point_lanes <= run.trail.colors.len;
                        if (has_widths) {
                            const Lanes = @Vector(point_lanes, f32);
                            const from: Lanes = run.trail.widths[first - 1 ..][0..point_lanes].*;
                            const to: Lanes = run.trail.widths[first..][0..point_lanes].*;
                            half_widths.* = halfWidths(from + (to - from), run.pass.pixels_per_unit);
                        }
                        if (has_colors) colors.* = run.trail.colors[first..][0..point_lanes].*;
                        if (has_widths and has_colors) return;
                        for (half_widths, colors, first..) |*half_width, *color, index| {
                            const at: zui.paths.FlatPoint = .{ .point = undefined, .from = @intCast(index - 1), .to = @intCast(index), .amount = 1 };
                            if (!has_widths) half_width.* = halfWidth(run.widthAt(at), run.pass.pixels_per_unit);
                            if (!has_colors) color.* = run.colorAt(at);
                        }
                    }

                    fn readVerb(reader: *Reader, line: *Line) void {
                        const verb = reader.verbs[reader.next_verb];
                        reader.next_verb += 1;
                        const first = reader.next_point;
                        if (verb == .line) {
                            reader.next_point += 1;
                            const reached = reader.placed(first);
                            reader.read(line, .{ .point = reached, .from = reader.current_index, .to = first, .amount = 1 });
                            reader.current = reached;
                            reader.current_index = first;
                            return;
                        }
                        const curve = &reader.curve;
                        const control_count: u8 = if (verb == .quadratic) 3 else 4;
                        curve.control_count = control_count;
                        curve.controls[0] = reader.current;
                        for (curve.controls[1..control_count], first..) |*control, index| control.* = reader.placed(@intCast(index));
                        reader.next_point += control_count - 1;
                        curve.piece_count = zui.paths.pieceCount(curve.controls[0..control_count], unit_weights[0..control_count], reader.tolerance);
                        curve.next_piece = 1;
                        curve.from = reader.current_index;
                        curve.to = reader.next_point - 1;
                        reader.current = curve.controls[control_count - 1];
                        reader.current_index = curve.to;
                    }

                    /// The ends of the curve's next pieces, each as
                    /// `curvePoint` finds it, and the curve's own end its
                    /// last control.
                    fn readCurvePoints(reader: *Reader, line: *Line) void {
                        const Lanes = @Vector(point_lanes, f32);
                        const curve = &reader.curve;
                        const pieces = @as(@Vector(point_lanes, u32), @splat(curve.next_piece)) + std.simd.iota(u32, point_lanes);
                        const amounts = @as(Lanes, @floatFromInt(pieces)) / @as(Lanes, @splat(@floatFromInt(curve.piece_count)));
                        const xs, const ys = switch (curve.control_count) {
                            inline 3, 4 => |control_count| zui.paths.curvePoints(Lanes, curve.controls[0..control_count], unit_weights[0..control_count], amounts),
                            else => unreachable,
                        };
                        const curve_end = curve.controls[curve.control_count - 1];
                        const is_end = pieces == @as(@Vector(point_lanes, u32), @splat(curve.piece_count));
                        const placed_points = std.simd.interlace([2]Lanes{
                            @select(f32, is_end, @as(Lanes, @splat(curve_end[0])), xs),
                            @select(f32, is_end, @as(Lanes, @splat(curve_end[1])), ys),
                        });
                        const count = @min(point_lanes, curve.piece_count + 1 - curve.next_piece);
                        curve.next_piece = if (curve.next_piece + count > curve.piece_count) 0 else curve.next_piece + count;
                        if (!shape.trailed and reader.readsWhole(line, placed_points, count)) {
                            line.count += count;
                            return;
                        }
                        const placed_pairs: [point_lanes][2]f32 = @bitCast(placed_points);
                        const each_amount: [point_lanes]f32 = amounts;
                        for (placed_pairs[0..count], each_amount[0..count]) |point, amount| {
                            reader.read(line, .{ .point = point, .from = curve.from, .to = curve.to, .amount = amount });
                        }
                    }

                    inline fn placed(reader: *const Reader, index: u32) [2]f32 {
                        const point = reader.points[index];
                        return .{ reader.origin[0] + point[0], reader.origin[1] + point[1] };
                    }
                };
            }

            /// How a straight line's segments end: at a cap, and at a
            /// joint the same at every one unless null, for mitres.
            const StraightEnds = struct { cap: primitives.End, joint: ?primitives.End };

            /// The end `joinAt` gives at every joint, or null when it
            /// depends on the joint.
            fn fixedJoint(run: *const StrokeRun) ?primitives.End {
                if (run.paint.trail != .none) return .round_join;
                return switch (run.paint.join) {
                    .round => .round_join,
                    .bevel => .bevel_join,
                    .mitre => null,
                };
            }

            /// `piece` on a device that draws paths, for the segment of
            /// `line` whose four points start at `before`, its record from
            /// `writer`.
            fn straightSegment(run: *StrokeRun, comptime trailed: bool, writer: *SegmentWriter, ends: StraightEnds, line: *const LineRun(trailed), before: usize, starts_line: bool, ends_line: bool) Full!void {
                const pass = run.pass;
                const from = line.at(before + 1);
                const to = line.at(before + 2);
                if (from.half_width == 0 and to.half_width == 0) return pass.cull();
                if (trailed and isTransparent(from.color) and isTransparent(to.color)) return pass.cull();
                const points = line.points[before..][0..4].*;
                const start = if (starts_line) ends.cap else ends.joint orelse run.joinAt(points[0], points[1], points[2]);
                const finish = if (ends_line) ends.cap else ends.joint orelse run.joinAt(points[1], points[2], points[3]);
                const half_widths: [4]f32 = .{ if (starts_line) 0 else line.at(before).half_width, from.half_width, to.half_width, if (ends_line) 0 else line.at(before + 3).half_width };
                if (!run.within_clip and !pass.touchesAnyPixel(finiteBox(scene_.segmentPaintedArea(points, half_widths, start, finish)))) return pass.cull();
                (try writer.next(pass)).segment = .{
                    .header = .{ .start = start, .finish = finish, .clip = pass.clip, .transform = pass.transform },
                    .points = points,
                    .half_widths = half_widths,
                    .from_color = pass.deviceColor(from.color, run.clamped),
                    .to_color = pass.deviceColor(to.color, run.clamped),
                };
            }

            /// Whether every segment between points from `low` to `high`,
            /// in layout units, paints within the clip, which has area:
            /// the box grown by the widest half width the stroke takes
            /// times the furthest its ends reach, and by a pixel more for
            /// rounding. False under a transform, or with a reach that is
            /// not finite.
            fn reachesWithinClip(run: *const StrokeRun, low: [2]f32, high: [2]f32) bool {
                const pass = run.pass;
                const clip = pass.clip_box;
                if (pass.transform != 0 or !(clip[0] < clip[2] and clip[1] < clip[3])) return false;
                const scale = pass.pixels_per_unit;
                if (!(scale > 0)) return false;
                var widest = halfWidth(run.paint.width, scale);
                for (run.trail.widths) |width| widest = @max(widest, halfWidth(width, scale));
                const mitres = run.paint.trail == .none and run.paint.join == .mitre;
                const reach_per_width = if (mitres) @max(std.math.sqrt2, run.paint.mitre_limit) else std.math.sqrt2;
                const reach = widest * reach_per_width * 1.001 + 1;
                if (!std.math.isFinite(reach)) return false;
                return low[0] * scale - reach >= clip[0] and low[1] * scale - reach >= clip[1] and
                    high[0] * scale + reach <= clip[2] and high[1] * scale + reach <= clip[3];
            }

            /// Reads one subpath from `flattening`, just past its `start`,
            /// through its end. A closed subpath's last piece joins its
            /// first where the line runs on through its start: always
            /// without dashes, and with them when a dash covers it.
            fn subpath(run: *StrokeRun, flattening: *zui.paths.Flattening, start: zui.paths.FlatPoint) Full!void {
                var line_count: u32 = 0;
                var before_last = start;
                const closed = flattening.subpathMayClose() and closed: {
                    var ahead = flattening.*;
                    var last = start;
                    break :closed while (ahead.next()) |step| switch (step) {
                        .start => break false,
                        .line => |line| {
                            before_last = last;
                            last = line;
                            line_count += 1;
                        },
                        .end => |subpath_end| break subpath_end.closed,
                    } else false;
                };
                const loops = closed and line_count >= 2;
                const first = run.vertexAt(start);
                const closure_before: ?StrokeVertex = if (!loops)
                    null
                else if (run.dashes == null)
                    run.vertexAt(before_last)
                else
                    try run.dashedClosureBefore(flattening.*, first, line_count);
                run.closure_after = null;
                run.in_first_run = true;
                try run.beginSubpath(first, closure_before);
                try run.walkLines(flattening, first, if (loops) line_count else null);
                try run.end(closure_before != null);
            }

            /// Begins the subpath's first run at `first` where the line is
            /// on there.
            fn beginSubpath(run: *StrokeRun, first: StrokeVertex, closure_before: ?StrokeVertex) Full!void {
                if (run.dashes) |dashes| {
                    run.dash_index, run.dash_remaining = dashes.locate(dashes.offset);
                    if (!DashPattern.isOn(run.dash_index)) return;
                }
                run.begin(closure_before);
                try run.push(first);
            }

            /// Every piece of the subpath after `first`, its last point
            /// taken as `first` when it closes after `closing_line` lines.
            fn walkLines(run: *StrokeRun, flattening: *zui.paths.Flattening, first: StrokeVertex, closing_line: ?u32) Full!void {
                var previous = first;
                var lines_read: u32 = 0;
                while (flattening.next()) |step| switch (step) {
                    .start => unreachable,
                    .line => |line| {
                        lines_read += 1;
                        const vertex = if (closing_line == lines_read) first else run.vertexAt(line);
                        if (run.dashes) |dashes| try run.walkDashes(dashes, previous, vertex) else try run.push(vertex);
                        previous = vertex;
                    },
                    .end => return,
                };
            }

            /// The point before a dashed loop's start on the dash that
            /// covers it, or null when no dash does: found by walking the
            /// loop's dashes as `subpath` will, making nothing.
            fn dashedClosureBefore(run: *const StrokeRun, flattening: zui.paths.Flattening, first: StrokeVertex, line_count: u32) Full!?StrokeVertex {
                var walk = run.*;
                walk.makes_nothing = true;
                var ahead = flattening;
                try walk.beginSubpath(first, null);
                if (walk.vertex_count == 0) return null;
                try walk.walkLines(&ahead, first, line_count);
                if (!DashPattern.isOn(walk.dash_index) or walk.vertex_count < 2) return null;
                return walk.from;
            }

            /// Follows the piece from `from` to `to` through the dash
            /// pattern, ending a run where a dash ends and beginning one
            /// where a dash begins.
            fn walkDashes(run: *StrokeRun, dashes: DashPattern, from: StrokeVertex, to: StrokeVertex) Full!void {
                const length = distance(from.point, to.point);
                var consumed: f32 = 0;
                while (run.dash_remaining <= length - consumed) {
                    consumed += run.dash_remaining;
                    const boundary: StrokeVertex = .between(from, to, consumed / length);
                    if (DashPattern.isOn(run.dash_index)) {
                        try run.push(boundary);
                        try run.end(false);
                    }
                    run.dash_index = dashes.following(run.dash_index);
                    run.dash_remaining = dashes.lengths[run.dash_index];
                    if (DashPattern.isOn(run.dash_index)) {
                        run.begin(null);
                        try run.push(boundary);
                    }
                }
                run.dash_remaining -= length - consumed;
                if (DashPattern.isOn(run.dash_index)) try run.push(to);
            }

            fn begin(run: *StrokeRun, before: ?StrokeVertex) void {
                run.vertex_count = 0;
                run.before = before;
            }

            /// Adds a point to the run, making the piece before the last
            /// point a segment; a point within the shortest piece of the
            /// last is dropped.
            fn push(run: *StrokeRun, vertex: StrokeVertex) Full!void {
                if (run.vertex_count > 0) {
                    const last = if (run.vertex_count == 1) run.from else run.to;
                    if (distanceSquared(vertex.point, last.point) < shortest_piece * shortest_piece) return;
                }
                switch (run.vertex_count) {
                    0 => run.from = vertex,
                    1 => {
                        run.to = vertex;
                        if (run.in_first_run) run.closure_after = vertex;
                    },
                    else => {
                        try run.piece(run.before, run.from, run.to, vertex);
                        run.before = run.from;
                        run.from = run.to;
                        run.to = vertex;
                    },
                }
                run.vertex_count += 1;
            }

            /// Makes the run's last piece, joined to the first run's second
            /// point when `joins_closure`; a run of one point is a dot
            /// under a round cap.
            fn end(run: *StrokeRun, joins_closure: bool) Full!void {
                defer {
                    run.vertex_count = 0;
                    run.in_first_run = false;
                }
                switch (run.vertex_count) {
                    0 => {},
                    1 => if (run.paint.cap == .round) try run.dot(run.from),
                    else => try run.piece(run.before, run.from, run.to, if (joins_closure) run.closure_after else null),
                }
            }

            fn piece(run: *StrokeRun, before: ?StrokeVertex, from: StrokeVertex, to: StrokeVertex, after: ?StrokeVertex) Full!void {
                if (run.makes_nothing) return;
                const pass = run.pass;
                if (!pass.device.paths) return run.dots(from, to, after == null);
                if (from.half_width == 0 and to.half_width == 0) return pass.cull();
                if (isTransparent(from.color) and isTransparent(to.color)) return pass.cull();
                const start = if (before) |earlier| run.joinAt(earlier.point, from.point, to.point) else run.cap();
                const finish = if (after) |later| run.joinAt(from.point, to.point, later.point) else run.cap();
                const zero: [2]f32 = .{ 0, 0 };
                const points: [4][2]f32 = .{ if (before) |earlier| earlier.point else zero, from.point, to.point, if (after) |later| later.point else zero };
                const half_widths: [4]f32 = .{ if (before) |earlier| earlier.half_width else 0, from.half_width, to.half_width, if (after) |later| later.half_width else 0 };
                const painted_area = finiteBox(scene_.segmentPaintedArea(points, half_widths, start, finish));
                if (!run.within_clip and !pass.touchesAnyPixel(painted_area)) return pass.cull();
                const record = try pass.addTouchingPrimitive() orelse return;
                record.segment = .{
                    .header = .{ .start = start, .finish = finish, .clip = pass.clip, .transform = pass.transform },
                    .points = points,
                    .half_widths = half_widths,
                    .from_color = pass.deviceColor(from.color, run.clamped),
                    .to_color = pass.deviceColor(to.color, run.clamped),
                };
                run.segments += 1;
            }

            /// The same for both records of the joint, as each computes it
            /// from the same three points.
            fn joinAt(run: *const StrokeRun, before: [2]f32, joint: [2]f32, after: [2]f32) primitives.End {
                if (run.paint.trail != .none) return .round_join;
                return switch (run.paint.join) {
                    .round => .round_join,
                    .bevel => .bevel_join,
                    .mitre => {
                        const turn_sum = scene_.directionSum(before, joint, after);
                        const within_limit = @sqrt(turn_sum[0] * turn_sum[0] + turn_sum[1] * turn_sum[1]) * run.paint.mitre_limit >= 2;
                        return if (within_limit) .mitre_join else .bevel_join;
                    },
                };
            }

            fn cap(run: *const StrokeRun) primitives.End {
                return switch (run.paint.cap) {
                    .butt => .butt,
                    .round => .round,
                    .square => .square,
                };
            }

            /// A disc of the stroke's width at `vertex`, at least a pixel
            /// across on a device that draws no paths.
            fn dot(run: *StrokeRun, vertex: StrokeVertex) Full!void {
                if (run.makes_nothing) return;
                const pass = run.pass;
                const radius = if (pass.device.paths) vertex.half_width else @max(vertex.half_width, 0.5);
                if (radius == 0 or isTransparent(vertex.color)) return pass.cull();
                const centre = vertex.point;
                try pass.addSolidRectangle(.{ centre[0] - radius, centre[1] - radius, centre[0] + radius, centre[1] + radius }, @splat(radius), pass.deviceColor(vertex.color, run.clamped));
            }

            /// Dots along a piece, each half its width from the last, the
            /// one at `to` only when `includes_end`.
            fn dots(run: *StrokeRun, from: StrokeVertex, to: StrokeVertex, includes_end: bool) Full!void {
                const spacing = @max(@min(from.half_width, to.half_width), 0.5);
                const reach = @max(from.half_width, to.half_width, 0.5);
                const box: [4]f32 = .{ @min(from.point[0], to.point[0]) - reach, @min(from.point[1], to.point[1]) - reach, @max(from.point[0], to.point[0]) + reach, @max(from.point[1], to.point[1]) + reach };
                if (!run.pass.touchesAnyPixel(finiteBox(box))) return run.pass.cull();
                const count = @max(1, @ceil(distance(from.point, to.point) / spacing));
                const last = if (includes_end) count else count - 1;
                var index: f32 = 0;
                while (index <= last) : (index += 1) try run.dot(.between(from, to, index / count));
            }

            fn vertexAt(run: *const StrokeRun, point: zui.paths.FlatPoint) StrokeVertex {
                const scale = run.pass.pixels_per_unit;
                return .{
                    .point = .{ point.point[0] * scale, point.point[1] * scale },
                    .half_width = halfWidth(run.widthAt(point), scale),
                    .color = run.colorAt(point),
                };
            }

            /// A point the trail has no width for takes the stroke's.
            fn widthAt(run: *const StrokeRun, point: zui.paths.FlatPoint) f32 {
                const widths = run.trail.widths;
                if (widths.len == 0 or point.to >= widths.len or point.from >= widths.len) return run.paint.width;
                return widths[point.from] + (widths[point.to] - widths[point.from]) * point.amount;
            }

            fn colorAt(run: *const StrokeRun, point: zui.paths.FlatPoint) Color {
                const colors = run.trail.colors;
                if (colors.len == 0 or point.to >= colors.len or point.from >= colors.len) return run.paint.color;
                const from = colors[point.from];
                const to = colors[point.to];
                if (point.amount == 0 or std.meta.eql(from, to)) return from;
                if (point.amount == 1) return to;
                return from.mixOklab(to, point.amount);
            }
        };

        const Pass = struct {
            builder: *Self,
            fonts: zui_glyphs.Fonts,
            device: Device,
            pixels_per_unit: f32,
            clip_depth: u32 = 0,
            transform_depth: u32 = 0,
            /// The innermost clip's index and box, and the innermost
            /// transform's index, kept as the stacks change.
            clip: u16 = 0,
            clip_box: Clip,
            transform: u16 = 0,
            skip: ?Skip = null,
            /// The capacity a failed command ran out of.
            full_capacity: Capacity = .primitives,
            glyph_atlas_texture: ?u16 = null,
            /// Where `batchBinding` last bound a texture.
            last_binding: ?struct { batch_index: u32, slot: u8, texture: u16 } = null,
            /// Text commands before the current one, which the text store
            /// finds a frame's texts by.
            text_ordinal: u32 = 0,
            path_data: PathData,

            fn consume(pass: *Pass, command: *const RenderCommand, index: u32) void {
                const builder = pass.builder;
                builder.diagnostics.commands_consumed += 1;
                defer if (isText(command)) {
                    pass.text_ordinal += 1;
                };
                if (pass.skip) |*skip| return pass.skipCommand(skip, command);
                const before = builder.mark();
                pass.draw(command, index) catch {
                    builder.rollBack(before);
                    builder.rewritten_through = @intCast(builder.primitive_storage.len);
                    if (pass.glyph_atlas_texture) |texture| {
                        if (texture >= before.texture_count) pass.glyph_atlas_texture = null;
                    }
                    builder.diagnostics.leaveOut(pass.full_capacity, command.id);
                };
            }

            fn draw(pass: *Pass, command: *const RenderCommand, index: u32) Full!void {
                const bounds = command.bounds;
                switch (command.payload) {
                    inline else => |*payload, tag| switch (comptime kindOf(@tagName(tag))) {
                        .rectangle => try pass.fillRectangle(bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.color),
                        .border => try pass.strokeBorder(bounds, payload),
                        .text => try pass.drawText(bounds, payload),
                        .image => try pass.drawImage(bounds, payload),
                        .clip_begin => pass.beginClip(payload.*, command.id),
                        .clip_end => pass.endClip(),
                        .custom => try pass.handOver(index),
                        .gradient => try pass.fillGradient(bounds, payload),
                        .shadow => try pass.castShadow(bounds, payload),
                        .backdrop_blur => if (pass.device.backdrop_blurs) {
                            try pass.fillRectangleAs(.{ .backdrop_blur_batch = .{ .command = index, .radius_pixels = pass.pixelLength(payload.radius) } }, bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.tint);
                        } else {
                            pass.builder.diagnostics.lower(.backdrop_blur);
                            try pass.fillRectangle(bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.tint);
                        },
                        .transform_begin => pass.beginTransform(payload.affine(bounds), command.id),
                        .transform_end => pass.endTransform(),
                        .path => try pass.drawPath(bounds, payload),
                        .stream => try pass.drawStream(bounds, payload),
                        .material => if (pass.device.materials) {
                            try pass.fillRectangleAs(.{ .material_batch = index }, bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.fallback);
                        } else {
                            pass.builder.diagnostics.lower(.material);
                            try pass.fillRectangle(bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.fallback);
                        },
                    },
                }
            }

            fn skipCommand(pass: *Pass, skip: *Skip, command: *const RenderCommand) void {
                const diagnostics = &pass.builder.diagnostics;
                const nesting: i2 = switch (command.payload) {
                    inline else => |_, tag| switch (comptime kindOf(@tagName(tag))) {
                        .clip_begin, .transform_begin => 1,
                        .clip_end, .transform_end => -1,
                        .rectangle, .border, .text, .image, .custom, .gradient, .shadow, .backdrop_blur, .material, .path, .stream => 0,
                    },
                };
                if (nesting < 0) {
                    skip.depth -= 1;
                    if (skip.depth == 0) pass.skip = null;
                    return;
                }
                if (nesting > 0) skip.depth += 1;
                if (skip.left_out_for) |capacity| diagnostics.leaveOut(capacity, command.id) else diagnostics.culled += 1;
            }

            fn currentTransform(pass: *const Pass) TransformLevel {
                return if (pass.transform_depth == 0) .{ .to_device_units = .identity, .index = 0 } else pass.builder.transform_stack[pass.transform_depth - 1];
            }

            fn header(pass: *const Pass, kind: primitives.Kind, corner_shape: zui.CornerShape, fill: primitives.Fill) primitives.Header {
                return .{ .kind = kind, .corner_shape = corner_shape, .fill = fill, .clip = pass.clip, .transform = pass.transform };
            }

            fn pushClip(pass: *Pass, index: u16) void {
                pass.builder.clip_stack[pass.clip_depth] = index;
                pass.clip_depth += 1;
                pass.clip = index;
                pass.clip_box = pass.builder.clip_storage[index];
            }

            fn endClip(pass: *Pass) void {
                if (pass.clip_depth == 0) return;
                pass.clip_depth -= 1;
                pass.clip = if (pass.clip_depth == 0) 0 else pass.builder.clip_stack[pass.clip_depth - 1];
                pass.clip_box = pass.builder.clip_storage[pass.clip];
            }

            fn pushTransform(pass: *Pass, level: TransformLevel) void {
                pass.builder.transform_stack[pass.transform_depth] = level;
                pass.transform_depth += 1;
                pass.transform = level.index;
            }

            fn endTransform(pass: *Pass) void {
                if (pass.transform_depth == 0) return;
                pass.transform_depth -= 1;
                pass.transform = pass.currentTransform().index;
            }

            fn beginClip(pass: *Pass, rect: zui.Rect, id: u64) void {
                const builder = pass.builder;
                builder.diagnostics.needed.getPtr(.clips).* += 1;
                const local = pass.pixelBounds(rect) orelse return pass.beginSkip(null);
                const transform = pass.currentTransform();
                const device: Clip = if (transform.index == 0)
                    .{ @round(local[0]), @round(local[1]), @round(local[2]), @round(local[3]) }
                else
                    finiteBox(scene_.deviceBoundingBox(local, builder.transform_storage[transform.index].to_device));
                const enclosing = pass.clip_box;
                const clip: Clip = .{ @max(device[0], enclosing[0]), @max(device[1], enclosing[1]), @min(device[2], enclosing[2]), @min(device[3], enclosing[3]) };
                if (!(clip[0] < clip[2] and clip[1] < clip[3])) return pass.beginSkip(null);
                if (builder.clip_count == builder.clip_storage.len or pass.clip_depth == builder.clip_stack.len) {
                    builder.diagnostics.leaveOut(.clips, id);
                    return pass.beginSkip(.clips);
                }
                builder.clip_storage[builder.clip_count] = clip;
                builder.clip_count += 1;
                pass.pushClip(builder.clip_count - 1);
            }

            fn beginTransform(pass: *Pass, affine: zui.Affine, id: u64) void {
                const builder = pass.builder;
                builder.diagnostics.needed.getPtr(.transforms).* += 1;
                const enclosing = pass.currentTransform();
                if (pass.transform_depth == builder.transform_stack.len) {
                    builder.diagnostics.leaveOut(.transforms, id);
                    return pass.beginSkip(.transforms);
                }
                if (std.meta.eql(affine, zui.Affine.identity)) return pass.pushTransform(enclosing);
                const to_device_units = enclosing.to_device_units.after(affine);
                const scale = pass.pixels_per_unit;
                const to_device: zui.Affine = .{
                    .x_axis = to_device_units.x_axis,
                    .y_axis = to_device_units.y_axis,
                    .offset = .{ to_device_units.offset[0] * scale, to_device_units.offset[1] * scale },
                };
                const to_local = to_device.inverse() orelse return pass.beginSkip(null);
                if (builder.transform_count == builder.transform_storage.len) {
                    builder.diagnostics.leaveOut(.transforms, id);
                    return pass.beginSkip(.transforms);
                }
                builder.transform_storage[builder.transform_count] = .{ .to_device = affineMap(to_device), .to_local = affineMap(to_local) };
                builder.transform_count += 1;
                pass.pushTransform(.{ .to_device_units = to_device_units, .index = builder.transform_count - 1 });
            }

            fn beginSkip(pass: *Pass, left_out_for: ?Capacity) void {
                if (left_out_for == null) pass.builder.diagnostics.culled += 1;
                pass.skip = .{ .depth = 1, .left_out_for = left_out_for };
            }

            fn handOver(pass: *Pass, command_index: u32) Full!void {
                const batch = try pass.openBatch();
                batch.then = .{ .custom = .{ .command = command_index, .clip = pass.clip, .transform = pass.transform } };
            }

            fn drawPath(pass: *Pass, bounds: zui.Rect, path: anytype) Full!void {
                if (!pass.surelyTouchesAnyPixel(pass.pixelBox(bounds))) {
                    const area = pass.pixelBounds(bounds) orelse return pass.cull();
                    if (!pass.touchesAnyPixel(area)) return pass.cull();
                }
                const data = &pass.path_data;
                if (path.paint >= data.paints.len) return pass.cull();
                const paint = &data.paints[path.paint];
                const flattening = pathFlattening(data, path, pass.pixels_per_unit, paint.* == .fill) orelse return pass.cull();
                if (!pass.device.paths) pass.builder.diagnostics.lower(.path);
                var clamped = false;
                switch (paint.*) {
                    .fill => |fill| try pass.fillPath(&flattening, fill, &clamped),
                    .stroke => |*stroke| try pass.strokePath(&flattening, stroke, .of(data, path, stroke.trail), &clamped),
                }
                pass.countClamped(clamped);
            }

            fn strokePath(pass: *Pass, template: *const zui.paths.Flattening, paint: *const PathPaint.Stroke, trail: Trail, clamped: *bool) Full!void {
                if (trail.colors.len == 0 and isTransparent(paint.color)) return pass.cull();
                var run: StrokeRun = .{
                    .pass = pass,
                    .paint = paint,
                    .trail = trail,
                    .dashes = .of(paint.dashes, paint.dash_offset, pass.pixels_per_unit),
                    .clamped = clamped,
                };
                if (!(run.dashes == null and try run.openSubpath(template))) {
                    var flattening = template.*;
                    while (flattening.next()) |step| switch (step) {
                        .start => |start| try run.subpath(&flattening, start),
                        .line, .end => {},
                    };
                }
                pass.builder.diagnostics.segments += run.segments;
            }

            /// Bands 8 device rows tall, from the outline's top to its
            /// bottom within the clip, each made with the edges that cross
            /// its rows, each cut to them, so a band adds no winding to
            /// the rows of the next that its touched pixels reach.
            ///
            /// The outline is flattened once, its points kept at the free
            /// end of the edge table; once they and the bands' edges no
            /// longer fit there together, each band left walks the outline
            /// again.
            fn fillPath(pass: *Pass, template: *const zui.paths.Flattening, fill: PathPaint.Fill, clamped: *bool) Full!void {
                if (isTransparent(fill.color)) return pass.cull();
                if (!pass.device.paths) return pass.lowerFill(template, fill, clamped);
                const builder = pass.builder;
                const pixels: PixelPlacement = .{ .scale = pass.pixels_per_unit, .to_device = if (pass.transform == 0) null else &builder.transform_storage[pass.transform].to_device };
                const free_edges = builder.edge_storage[builder.edge_count..];
                const kept = keptOutline(free_edges, template, pixels);
                const top, const bottom = if (kept) |pieces| pieces.rows() else Outline.rows(.{ .flattening = template.*, .pixels = pixels });
                if (!(top < bottom)) return pass.cull();
                const clip = pass.clip_box;
                var band = bandIndex(@floor(@max(top, clip[1] - 1) / band_rows));
                const last_band = bandIndex(@ceil(@min(bottom, clip[3] + 1) / band_rows));
                const color = pass.deviceColor(fill.color, clamped);
                var bands: u32 = 0;
                if (kept) |pieces| while (band < last_band) : (band += 1) {
                    if (try pass.fillBandOfPieces(pieces, fill.rule, color, band, top, bottom) orelse break) bands += 1;
                };
                while (band < last_band) : (band += 1) {
                    if (try pass.fillBand(template, pixels, fill.rule, color, band, top, bottom)) bands += 1;
                }
                if (bands == 0) pass.cull();
                builder.diagnostics.bands += bands;
            }

            /// `fillBand` from the kept outline's `pieces`, eight at a
            /// time; null, having made nothing, when its edges may reach
            /// them.
            fn fillBandOfPieces(pass: *Pass, pieces: KeptPieces, rule: zui.FillRule, color: Color, band: i32, top: f32, bottom: f32) Full!?bool {
                const builder = pass.builder;
                const row_top = @as(f32, @floatFromInt(band)) * band_rows;
                const first_edge = builder.edge_count;
                const free_edges = builder.edge_storage[first_edge .. builder.edge_storage.len - pieces.edge_slots];
                var cut: CutEdges = .{ .free = free_edges };
                if (!pieces.cutInto(&cut, row_top, row_top + band_rows)) return null;
                builder.diagnostics.needed.getPtr(.edges).* += cut.count;
                return try pass.addBand(rule, color, row_top, top, bottom, cut.sides(), first_edge, cut.count);
            }

            /// The band from `row_top` with `edge_count` edges from
            /// `first_edge`, which reach from the left to the right of
            /// `sides`; false, its edges free again, when it would touch no
            /// pixel.
            fn addBand(pass: *Pass, rule: zui.FillRule, color: Color, row_top: f32, top: f32, bottom: f32, sides: [2]f32, first_edge: u32, edge_count: u32) Full!bool {
                const builder = pass.builder;
                builder.edge_count = first_edge;
                if (edge_count == 0) return false;
                const bounds: [4]f32 = .{ @floor(sides[0]), @max(row_top, @floor(top)), @ceil(sides[1]), @min(row_top + band_rows, @ceil(bottom)) };
                const record = if (bounds[0] < bounds[2] and pass.touchesAnyDevicePixel(bounds)) try pass.addTouchingPrimitive() else null;
                const made = record orelse return false;
                made.fill = .{
                    .header = .{ .rule = rule, .clip = pass.clip },
                    .bounds = bounds,
                    .first_edge = first_edge,
                    .edge_count = edge_count,
                    .color = color,
                };
                builder.edge_count = first_edge + edge_count;
                return true;
            }

            /// Whether the band of rows `8 × band` to `8 × band + 8` was
            /// made.
            fn fillBand(pass: *Pass, template: *const zui.paths.Flattening, pixels: PixelPlacement, rule: zui.FillRule, color: Color, band: i32, top: f32, bottom: f32) Full!bool {
                const builder = pass.builder;
                const row_top = @as(f32, @floatFromInt(band)) * band_rows;
                const row_bottom = row_top + band_rows;
                const first_edge = builder.edge_count;
                var left: f32 = std.math.inf(f32);
                var right: f32 = -std.math.inf(f32);
                var outline: Outline = .{ .flattening = template.*, .pixels = pixels };
                while (outline.next()) |ends| {
                    const piece: primitives.FillEdge = .{ ends[0][0], ends[0][1], ends[1][0], ends[1][1] };
                    if (piece[1] == piece[3]) continue;
                    if (!(@max(@min(piece[1], piece[3]), row_top) < @min(@max(piece[1], piece[3]), row_bottom))) continue;
                    const edge = cutEdge(piece, row_top, row_bottom);
                    try pass.appendEdge(edge);
                    left = @min(left, edge[0], edge[2]);
                    right = @max(right, edge[0], edge[2]);
                }
                return pass.addBand(rule, color, row_top, top, bottom, .{ left, right }, first_edge, builder.edge_count - first_edge);
            }

            fn appendEdge(pass: *Pass, edge: primitives.FillEdge) Full!void {
                const builder = pass.builder;
                builder.diagnostics.needed.getPtr(.edges).* += 1;
                if (builder.edge_count == builder.edge_storage.len) return pass.full(.edges);
                builder.edge_storage[builder.edge_count] = edge;
                builder.edge_count += 1;
            }

            /// A fill as rectangles one pixel tall, one for each run of
            /// each row where the rule finds the winding inside, the
            /// crossings found in order of x by walking the outline again
            /// for each.
            fn lowerFill(pass: *Pass, template: *const zui.paths.Flattening, fill: PathPaint.Fill, clamped: *bool) Full!void {
                const outline: Outline = .{ .flattening = template.*, .pixels = .{ .scale = pass.pixels_per_unit } };
                const top, const bottom = outline.rows();
                const visible = pass.clipInOwnPixels();
                const first_row = @floor(@max(top, visible[1]));
                const end_row = @ceil(@min(bottom, visible[3]));
                const color = pass.deviceColor(fill.color, clamped);
                var row = first_row;
                while (row < end_row) : (row += 1) {
                    const middle = row + 0.5;
                    var winding: i32 = 0;
                    var run_start: f32 = 0;
                    var previous: ?Crossing = null;
                    while (Crossing.next(template.*, pass.pixels_per_unit, middle, previous)) |crossing| {
                        const was_inside = isInsideWinding(winding, fill.rule);
                        winding += crossing.direction;
                        const is_inside = isInsideWinding(winding, fill.rule);
                        if (!was_inside and is_inside) run_start = crossing.x;
                        if (was_inside and !is_inside) try pass.addSolidRectangle(.{ run_start, row, crossing.x, row + 1 }, @splat(0), color);
                        previous = crossing;
                    }
                }
            }

            /// The clip's box in the primitive's own pixels.
            fn clipInOwnPixels(pass: *const Pass) [4]f32 {
                if (pass.transform == 0) return pass.clip_box;
                return finiteBox(scene_.deviceBoundingBox(pass.clip_box, pass.builder.transform_storage[pass.transform].to_local));
            }

            /// A solid rectangle with no border in the primitive's own
            /// pixels, culled where it has no area or touches no pixel.
            fn addSolidRectangle(pass: *Pass, box: [4]f32, radii: [4]f32, color: Color) Full!void {
                const bounds = boundsOf(box) orelse return pass.cull();
                const half_shorter = @min(bounds[2] - bounds[0], bounds[3] - bounds[1]) * 0.5;
                const record = try pass.addPrimitive(bounds) orelse return;
                record.rectangle = .{
                    .header = pass.header(.rectangle, .round, .solid),
                    .bounds = bounds,
                    .radii = .{ clampRadius(radii[0], half_shorter), clampRadius(radii[1], half_shorter), clampRadius(radii[2], half_shorter), clampRadius(radii[3], half_shorter) },
                    .edge = .{ .border_widths = @splat(0) },
                    .first = color,
                    .second = .transparent,
                };
            }

            /// Whether `device_area`, on the device, touches any pixel of
            /// the clip.
            inline fn touchesAnyDevicePixel(pass: *const Pass, device_area: [4]f32) bool {
                const clip = pass.clip_box;
                return overlapsPixels(@max(device_area[0] - 1, clip[0]), @min(device_area[2] + 1, clip[2])) and
                    overlapsPixels(@max(device_area[1] - 1, clip[1]), @min(device_area[3] + 1, clip[3]));
            }

            fn fillRectangle(pass: *Pass, rect: zui.Rect, corner_radius: zui.CornerRadius, corner_shape: zui.CornerShape, color: anytype) Full!void {
                return pass.fillRectangleAs(.among_others, rect, corner_radius, corner_shape, color);
            }

            fn fillRectangleAs(pass: *Pass, placement: Placement, rect: zui.Rect, corner_radius: zui.CornerRadius, corner_shape: zui.CornerShape, color: anytype) Full!void {
                const box: @Vector(4, f32) = pass.pixelBox(rect);
                const surely_touches = pass.surelyTouchesAnyPixel(box);
                const bounds: [4]f32 = if (surely_touches) box else pass.pixelBounds(rect) orelse return pass.cull();
                if (placement == .among_others and isTransparent(color)) return pass.cull();
                var clamped = false;
                const radii = pass.pixelRadii(corner_radius, bounds);
                const record = switch (placement) {
                    .among_others => if (surely_touches) try pass.addTouchingPrimitive() else try pass.addPrimitive(bounds),
                    .material_batch, .backdrop_blur_batch, .stream_hole_batch => try pass.addPrimitiveAlone(bounds, placement),
                } orelse return;
                record.rectangle = .{
                    .header = pass.header(.rectangle, pass.cornerShape(corner_shape, radii), .solid),
                    .bounds = bounds,
                    .radii = radii,
                    .edge = .{ .border_widths = @splat(0) },
                    .first = pass.deviceColor(color, &clamped),
                    .second = .transparent,
                };
                pass.countClamped(clamped);
            }

            fn strokeBorder(pass: *Pass, rect: zui.Rect, border: anytype) Full!void {
                const bounds = pass.pixelBounds(rect) orelse return pass.cull();
                const widths: [4]f32 = .{
                    pass.pixelLength(border.widths.left),
                    pass.pixelLength(border.widths.top),
                    pass.pixelLength(border.widths.right),
                    pass.pixelLength(border.widths.bottom),
                };
                if (isTransparent(border.color) or std.mem.allEqual(f32, &widths, 0)) return pass.cull();
                var clamped = false;
                const radii = pass.pixelRadii(border.corner_radius, bounds);
                const record = try pass.addPrimitive(bounds) orelse return;
                record.rectangle = .{
                    .header = pass.header(.rectangle, pass.cornerShape(zui.cornerShapeOf(border), radii), .solid),
                    .bounds = bounds,
                    .radii = radii,
                    .edge = .{ .border_widths = widths },
                    .first = .transparent,
                    .second = pass.deviceColor(border.color, &clamped),
                };
                pass.countClamped(clamped);
            }

            fn fillGradient(pass: *Pass, rect: zui.Rect, gradient: anytype) Full!void {
                const bounds = pass.pixelBounds(rect) orelse return pass.cull();
                if (isTransparent(gradient.from) and isTransparent(gradient.to)) return pass.cull();
                var clamped = false;
                const radii = pass.pixelRadii(gradient.corner_radius, bounds);
                const width = bounds[2] - bounds[0];
                const height = bounds[3] - bounds[1];
                const centre: [2]f32 = .{ (bounds[0] + bounds[2]) * 0.5, (bounds[1] + bounds[3]) * 0.5 };
                const direction: [2]f32 = .{ @cos(gradient.angle), @sin(gradient.angle) };
                const length = @abs(width * direction[0]) + @abs(height * direction[1]);
                const step: [2]f32 = if (length == 0) .{ 0, 0 } else .{ finite(direction[0] / length), finite(direction[1] / length) };
                const start: f32 = if (length == 0) 0.5 else finite(0.5 - (step[0] * centre[0] + step[1] * centre[1]));
                const record = try pass.addPrimitive(bounds) orelse return;
                record.rectangle = .{
                    .header = pass.header(.rectangle, pass.cornerShape(zui.cornerShapeOf(gradient), radii), .linear_gradient),
                    .bounds = bounds,
                    .radii = radii,
                    .edge = .{ .gradient = .{ step[0], step[1], start, 0 } },
                    .first = pass.deviceColor(gradient.from, &clamped),
                    .second = pass.deviceColor(gradient.to, &clamped),
                };
                pass.countClamped(clamped);
            }

            fn castShadow(pass: *Pass, rect: zui.Rect, shadow: anytype) Full!void {
                const caster = pass.pixelBounds(rect) orelse return pass.cull();
                if (isTransparent(shadow.color)) return pass.cull();
                const shorter = @min(caster[2] - caster[0], caster[3] - caster[1]);
                const spread = @max(finite(shadow.spread * pass.pixels_per_unit), -shorter * 0.5);
                const offset: [2]f32 = .{ finite(shadow.offset[0] * pass.pixels_per_unit), finite(shadow.offset[1] * pass.pixels_per_unit) };
                const bounds = boundsOf(.{ caster[0] + offset[0] - spread, caster[1] + offset[1] - spread, caster[2] + offset[0] + spread, caster[3] + offset[1] + spread }) orelse return pass.cull();
                const declared_radii = pass.pixelRadii(shadow.corner_radius, caster);
                const corner_shape = pass.cornerShape(zui.cornerShapeOf(shadow), declared_radii);
                const growth = spread * (if (corner_shape == .chamfer) chamfer_inset else 1);
                var radii: [4]f32 = undefined;
                const half_shorter = @min(bounds[2] - bounds[0], bounds[3] - bounds[1]) * 0.5;
                for (&radii, declared_radii) |*radius, declared| radius.* = clampRadius(declared + growth, half_shorter);
                const blur = std.math.clamp(finite(shadow.blur * pass.pixels_per_unit), 0, radius_limit);
                var clamped = false;
                const record = try pass.addPrimitive(scene_.shadowPaintedArea(bounds, blur)) orelse return;
                const cast = &zeroed(record).shadow;
                cast.header = pass.header(.shadow, corner_shape, .solid);
                cast.bounds = bounds;
                cast.radii = radii;
                cast.blur = blur;
                cast.color = pass.deviceColor(shadow.color, &clamped);
                pass.countClamped(clamped);
            }

            fn drawImage(pass: *Pass, rect: zui.Rect, image: anytype) Full!void {
                const bounds = pass.pixelBounds(rect) orelse return pass.cull();
                if (isTransparent(image.tint)) return pass.cull();
                var clamped = false;
                const radii = pass.pixelRadii(image.corner_radius, bounds);
                if (!pass.touchesAnyPixel(bounds)) return pass.cull();
                const texture = try pass.textureOf(.{ .image = image.handle });
                const record = try pass.addTexturedPrimitive(texture);
                const drawn = &zeroed(record).image;
                drawn.header = pass.header(.image, pass.cornerShape(zui.cornerShapeOf(image), radii), .solid);
                drawn.bounds = bounds;
                drawn.radii = radii;
                drawn.source = .{ 0, 0, 1, 1 };
                drawn.tint = pass.deviceColor(image.tint, &clamped);
                drawn.texture = texture;
                pass.countClamped(clamped);
            }

            fn drawStream(pass: *Pass, rect: zui.Rect, stream: anytype) Full!void {
                switch (stream.path) {
                    .texture => try pass.drawStreamTexture(rect, stream),
                    .layer_below => try pass.fillRectangleAs(.stream_hole_batch, rect, .zero, .round, Color.transparent),
                    .layer_above => {},
                }
                pass.builder.diagnostics.streams.add(.{
                    .stream = stream.id,
                    .path = if (stream.path == .texture) null else .layer,
                    .not_layer = stream.not_layer,
                });
            }

            fn drawStreamTexture(pass: *Pass, rect: zui.Rect, stream: anytype) Full!void {
                const bounds = pass.pixelBounds(rect) orelse return pass.cull();
                if (!pass.touchesAnyPixel(bounds)) return pass.cull();
                const radii = pass.pixelRadii(stream.corner_radius, bounds);
                const texture = try pass.textureOf(.{ .stream = stream.id });
                const drawn = &zeroed(try pass.addTexturedPrimitive(texture)).image;
                drawn.header = pass.header(.image, pass.cornerShape(zui.cornerShapeOf(stream), radii), .solid);
                drawn.bounds = bounds;
                drawn.radii = radii;
                drawn.source = .{ 0, 0, 1, 1 };
                drawn.tint = .white;
                drawn.texture = texture;
            }

            fn drawText(pass: *Pass, rect: zui.Rect, line: anytype) Full!void {
                const builder = pass.builder;
                const stored_run = builder.text_store.frameRun(pass.text_ordinal);
                if (stored_run == null and pass.fonts.fontMetrics(line.style.font) == null) {
                    builder.diagnostics.texts_without_font += 1;
                    return;
                }
                if (isTransparent(line.style.color)) return pass.cull();
                var clamped = false;
                const color = pass.deviceColor(line.style.color, &clamped);
                const records = builder.primitive_storage[builder.primitive_count..];
                const first_record = builder.primitive_count;
                if (stored_run) |run| if (pass.keptText(run.id, rect, color)) |kept| if (kept.first_record >= @max(first_record, builder.rewritten_through)) {
                    if (kept.first_record != first_record) {
                        for (records[0..kept.placed.written], builder.primitive_storage[kept.first_record..][0..kept.placed.written]) |*record, previous| record.* = previous;
                    }
                    try pass.commitGlyphs(kept.placed, kept.page);
                    kept.frame = builder.frame;
                    kept.first_record = first_record;
                    kept.page = pass.glyph_atlas_texture orelse 0;
                    return pass.countClamped(clamped);
                };
                const placement: GlyphPlacement = .init(pass, color);
                const reach = 2 * @abs(line.style.size);
                const reached = pass.pixelBox(.{ .x = rect.x - reach, .y = rect.y - reach, .width = rect.width + 2 * reach, .height = rect.height + 2 * reach });
                if (!placement.surelyTouchesAnyPixel(reached) and GlyphPlacement.touchingBoundsOf(pass, reached) == null) return pass.cull();
                const written_page = placement.template.glyph.page;
                if (stored_run) |run| {
                    const quads = run.quads(rect, pass.pixels_per_unit);
                    const placed = placeGlyphs(placement, quads.origin_x, quads.baseline, quads.units_per_raster_pixel, StoredGlyphs{ .glyphs = run.glyphs }, records);
                    try pass.commitGlyphs(placed, written_page);
                    pass.keep(pass.keptTextKey(run.id, rect, color), first_record, placed);
                } else {
                    const quads = zui_glyphs.glyphQuads(pass.fonts, builder.glyph_atlas, line.content, rect, line.style, pass.pixels_per_unit) orelse return;
                    const placed = placeGlyphs(placement, quads.origin_x, quads.baseline, quads.units_per_raster_pixel, LaidOutGlyphs(@TypeOf(quads)){ .quads = quads }, records);
                    try pass.commitGlyphs(placed, written_page);
                }
                pass.countClamped(clamped);
            }

            /// Everything a text's records are made of but its run's
            /// glyphs, which `run_id` stands for; a text drawn with the same
            /// key also passes the cull of its reach as it did.
            fn keptTextKey(pass: *const Pass, run_id: u32, rect: zui.Rect, color: Color) KeptTextKey {
                const builder = pass.builder;
                const no_transform: [6]f32 = @splat(0);
                return .{
                    .run_id = run_id,
                    .atlas_resets = builder.glyph_atlas.resets,
                    .pixels_per_unit = @bitCast(pass.pixels_per_unit),
                    .header = pass.header(.glyph, .round, .solid),
                    .color = @bitCast(color),
                    .rect = @bitCast([4]f32{ rect.x, rect.y, rect.width, rect.height }),
                    .clip_box = @bitCast(pass.clip_box),
                    .to_device = @bitCast(if (pass.transform == 0) no_transform else builder.transform_storage[pass.transform].to_device),
                };
            }

            /// What the text command with as many before it drew in the
            /// last frame, when its key is the one `keptTextKey` makes now:
            /// its records are where the last frame left them. Each part is
            /// compared where it is, as a key built for the comparison would
            /// be read back before its stores are done.
            fn keptText(pass: *const Pass, run_id: u32, rect: zui.Rect, color: Color) ?*KeptText {
                const builder = pass.builder;
                if (pass.text_ordinal >= builder.kept_texts.len) return null;
                const kept = &builder.kept_texts[pass.text_ordinal];
                if (kept.frame != builder.frame - 1) return null;
                const key = &kept.key;
                if (key.run_id != run_id or key.atlas_resets != builder.glyph_atlas.resets or key.pixels_per_unit != @as(u32, @bitCast(pass.pixels_per_unit))) return null;
                if (!std.meta.eql(key.header, pass.header(.glyph, .round, .solid)) or key.color != @as(@TypeOf(key.color), @bitCast(color))) return null;
                if (!std.meta.eql(key.rect, @as([4]u32, @bitCast([4]f32{ rect.x, rect.y, rect.width, rect.height })))) return null;
                if (!std.meta.eql(key.clip_box, @as([4]u32, @bitCast(pass.clip_box)))) return null;
                const no_transform: [6]u32 = @splat(0);
                const to_device: [6]u32 = if (pass.transform == 0) no_transform else @bitCast(builder.transform_storage[pass.transform].to_device);
                if (!std.meta.eql(key.to_device, to_device)) return null;
                return kept;
            }

            fn keep(pass: *const Pass, key: KeptTextKey, first_record: u32, placed: PlacedGlyphs) void {
                const builder = pass.builder;
                if (pass.text_ordinal >= builder.kept_texts.len) return;
                builder.kept_texts[pass.text_ordinal] = .{
                    .key = key,
                    .frame = builder.frame,
                    .first_record = first_record,
                    .page = pass.glyph_atlas_texture orelse 0,
                    .placed = placed,
                };
            }

            /// What a text's glyphs made of the records past the scene's.
            const PlacedGlyphs = struct {
                written: u32 = 0,
                culled: u32 = 0,
                /// The glyphs culled before the first that touches a pixel.
                culled_before_first: u32 = 0,
                touched_any: bool = false,
                /// A glyph that touches a pixel found no record.
                out_of_room: bool = false,

                /// False when `records` has no room for the glyph.
                inline fn append(placed: *PlacedGlyphs, placement: *const GlyphPlacement, records: []Primitive, bounds: [4]f32, glyph: GlyphAtlas.Glyph) bool {
                    if (!placed.touched_any) {
                        placed.touched_any = true;
                        placed.culled_before_first = placed.culled;
                    }
                    if (placed.written == records.len) {
                        placed.out_of_room = true;
                        return false;
                    }
                    placement.write(&records[placed.written], bounds, glyph);
                    placed.written += 1;
                    return true;
                }
            };

            /// What every glyph of a text is drawn with.
            const GlyphPlacement = struct {
                /// A glyph's record but its bounds and atlas rectangle,
                /// with the atlas's texture once it is known.
                template: Primitive,
                pixels_per_unit: f32,
                /// The clip's box when no transform moves the glyphs and
                /// the clip has area, so a glyph is tested against it by
                /// comparisons alone; NaN, which fails them, otherwise.
                untransformed_clip: @Vector(4, f32),
                pass: *const Pass,

                fn init(pass: *const Pass, color: Color) GlyphPlacement {
                    const clip = pass.clip_box;
                    const clip_has_area = clip[0] < clip[2] and clip[1] < clip[3];
                    var template: Primitive = undefined;
                    const glyph = &zeroed(&template).glyph;
                    glyph.header = pass.header(.glyph, .round, .solid);
                    glyph.color = color;
                    glyph.page = pass.glyph_atlas_texture orelse 0;
                    return .{
                        .template = template,
                        .pixels_per_unit = pass.pixels_per_unit,
                        .untransformed_clip = if (pass.transform == 0 and clip_has_area) clip else @splat(std.math.nan(f32)),
                        .pass = pass,
                    };
                }

                /// A glyph's coverage in pixels, from its quad at `position`,
                /// as `pixelBounds` would find it before its clamps.
                inline fn pixelBox(placement: *const GlyphPlacement, position: zui_glyphs.Edges, half_texel_units: f32) @Vector(4, f32) {
                    const coverage_near: @Vector(2, f32) = .{ position.left + half_texel_units, position.top + half_texel_units };
                    const coverage_far: @Vector(2, f32) = .{ position.right - half_texel_units, position.bottom - half_texel_units };
                    const scale: @Vector(2, f32) = @splat(placement.pixels_per_unit);
                    const near = coverage_near * scale;
                    const far = (coverage_near + (coverage_far - coverage_near)) * scale;
                    return .{ near[0], near[1], far[0], far[1] };
                }

                /// The bounds of `box` when it touches a pixel, for a box
                /// `surelyTouchesAnyPixel` cannot tell. Kept out of line, as
                /// few glyphs need it, so that the loop over a text's glyphs
                /// keeps its registers.
                noinline fn touchingBoundsOf(pass: *const Pass, box: [4]f32) ?[4]f32 {
                    @branchHint(.cold);
                    const bounds = boundsOf(box) orelse return null;
                    return if (pass.touchesAnyPixel(bounds)) bounds else null;
                }

                /// Whether `box` has area within the coordinate limit and
                /// `touchesAnyPixel` finds it touching a pixel of the
                /// clip, by comparisons alone: the largest of its low
                /// edges grown by a pixel and the clip's lies below the
                /// smallest of its high edges and the clip's. False when
                /// it cannot tell.
                inline fn surelyTouchesAnyPixel(placement: *const GlyphPlacement, box: @Vector(4, f32)) bool {
                    return surelyTouchesClip(box, placement.untransformed_clip);
                }

                inline fn write(placement: *const GlyphPlacement, record: *Primitive, bounds: [4]f32, glyph: GlyphAtlas.Glyph) void {
                    record.* = placement.template;
                    record.glyph.bounds = bounds;
                    record.glyph.atlas = .{ glyph.x, glyph.y, glyph.width, glyph.height };
                }
            };

            const StoredGlyphs = struct {
                glyphs: []const scene_.TextStore.StoredGlyph,
                next_index: usize = 0,

                inline fn next(source: *StoredGlyphs) ?*const scene_.TextStore.StoredGlyph {
                    if (source.next_index == source.glyphs.len) return null;
                    defer source.next_index += 1;
                    return &source.glyphs[source.next_index];
                }
            };

            fn LaidOutGlyphs(comptime Quads: type) type {
                return struct {
                    quads: Quads,

                    fn next(source: *@This()) ?scene_.TextStore.StoredGlyph {
                        const placed = source.quads.nextGlyph() orelse return null;
                        return .{ .pen_x = placed.pen_x, .extent = .of(placed.glyph, source.quads.units_per_raster_pixel), .glyph = placed.glyph };
                    }
                };
            }

            /// Writes the glyphs of `source` that touch a pixel into
            /// `records`, for `commitGlyphs` to add to the scene. Kept out
            /// of line, so a text's constants stay in registers across its
            /// glyphs.
            noinline fn placeGlyphs(placement: GlyphPlacement, origin_x: f32, baseline: f32, units_per_raster_pixel: f32, glyph_source: anytype, records: []Primitive) PlacedGlyphs {
                var source = glyph_source;
                const half_texel_units = 0.5 * units_per_raster_pixel;
                var placed: PlacedGlyphs = .{};
                while (source.next()) |stored| {
                    const position = zui_glyphs.glyphPositionOf(stored.extent, stored.pen_x, origin_x, baseline, units_per_raster_pixel, placement.pixels_per_unit);
                    const box = placement.pixelBox(position, half_texel_units);
                    if (placement.surelyTouchesAnyPixel(box)) {
                        if (!placed.append(&placement, records, box, stored.glyph)) return placed;
                    } else if (GlyphPlacement.touchingBoundsOf(placement.pass, box)) |bounds| {
                        if (!placed.append(&placement, records, bounds, stored.glyph)) return placed;
                    } else placed.culled += 1;
                }
                return placed;
            }

            /// Opens the batch of a text's placed glyphs and adds them to
            /// the scene, counting what was culled and needed as placing
            /// them one by one would: up to the first that touches a pixel
            /// when the batch does not open.
            inline fn commitGlyphs(pass: *Pass, placed: PlacedGlyphs, written_page: u16) Full!void {
                const builder = pass.builder;
                if (placed.touched_any and !placed.out_of_room and pass.glyph_atlas_texture == written_page) {
                    if (pass.boundBatch(written_page)) |batch| {
                        builder.diagnostics.culled += placed.culled;
                        builder.diagnostics.needed.getPtr(.primitives).* += placed.written;
                        builder.primitive_count += placed.written;
                        batch.primitive_count += placed.written;
                        return;
                    }
                }
                return pass.commitGlyphsBinding(placed, written_page);
            }

            fn commitGlyphsBinding(pass: *Pass, placed: PlacedGlyphs, written_page: u16) Full!void {
                const builder = pass.builder;
                if (!placed.touched_any) {
                    builder.diagnostics.culled += placed.culled;
                    return;
                }
                builder.diagnostics.culled += placed.culled_before_first;
                const page = try pass.glyphAtlasTexture();
                const batch = try pass.batchBinding(page);
                builder.diagnostics.culled += placed.culled - placed.culled_before_first;
                builder.diagnostics.needed.getPtr(.primitives).* += placed.written + @intFromBool(placed.out_of_room);
                if (placed.out_of_room) return pass.full(.primitives);
                const records = builder.primitive_storage[builder.primitive_count..][0..placed.written];
                if (written_page != page) for (records) |*record| {
                    record.glyph.page = page;
                };
                builder.primitive_count += placed.written;
                batch.primitive_count += placed.written;
            }

            fn glyphAtlasTexture(pass: *Pass) Full!u16 {
                if (pass.glyph_atlas_texture) |texture| return texture;
                const texture = try pass.textureOf(.{ .glyph_atlas_page = 0 });
                pass.glyph_atlas_texture = texture;
                return texture;
            }

            /// The texture's index, given one the first time it is drawn.
            fn textureOf(pass: *Pass, texture: Texture) Full!u16 {
                const builder = pass.builder;
                for (builder.texture_storage[0..builder.texture_count], 0..) |known, index| {
                    if (std.meta.eql(known, texture)) return @intCast(index);
                }
                builder.diagnostics.needed.set(.textures, @max(builder.diagnostics.needed.get(.textures), @as(u32, builder.texture_count) + 1));
                if (builder.texture_count == builder.texture_storage.len) return pass.full(.textures);
                builder.texture_storage[builder.texture_count] = texture;
                builder.texture_count += 1;
                return builder.texture_count - 1;
            }

            fn cull(pass: *Pass) void {
                pass.builder.diagnostics.culled += 1;
            }

            fn full(pass: *Pass, capacity: Capacity) Full {
                pass.full_capacity = capacity;
                return error.Full;
            }

            /// Whether `painted_area` touches any pixel, as `touchedPixelsOf`
            /// finds, without its pixels: every clip already lies within the
            /// target.
            inline fn touchesAnyPixel(pass: *const Pass, painted_area: [4]f32) bool {
                const device = if (pass.transform == 0) painted_area else scene_.deviceBoundingBox(painted_area, pass.builder.transform_storage[pass.transform].to_device);
                return pass.touchesAnyDevicePixel(device);
            }

            /// A record at the end of the open batch, or null when it would
            /// touch no pixel. Its bytes are what they were: the caller writes
            /// all of them.
            fn addPrimitive(pass: *Pass, painted_area: [4]f32) Full!?*Primitive {
                if (!pass.touchesAnyPixel(painted_area)) {
                    pass.cull();
                    return null;
                }
                return pass.addTouchingPrimitive();
            }

            /// `addPrimitive` for a painted area known to touch a pixel.
            fn addTouchingPrimitive(pass: *Pass) Full!?*Primitive {
                const batch = try pass.openBatch();
                return pass.appendTo(batch);
            }

            /// Whether `box`, a primitive's own pixels before
            /// `pixelBounds`'s clamps, is bounds within the coordinate
            /// limit that `touchesAnyPixel` finds touching a pixel, by
            /// comparisons alone; false when it cannot tell.
            inline fn surelyTouchesAnyPixel(pass: *const Pass, box: @Vector(4, f32)) bool {
                const clip = pass.clip_box;
                if (pass.transform != 0 or !(clip[0] < clip[2] and clip[1] < clip[3])) return false;
                return surelyTouchesClip(box, clip);
            }

            /// A record alone in a batch that names the material or backdrop
            /// blur command `placement` gives, or is a stream's hole, with a
            /// batch opened after it so nothing joins it; null when it would
            /// touch no pixel. Its bytes are what they were: the caller writes
            /// all of them.
            fn addPrimitiveAlone(pass: *Pass, painted_area: [4]f32, placement: Placement) Full!?*Primitive {
                if (!pass.touchesAnyPixel(painted_area)) {
                    pass.cull();
                    return null;
                }
                const batch_alone = try pass.openEmptyBatch();
                const record = try pass.appendTo(batch_alone);
                _ = try pass.openNewBatch();
                switch (placement) {
                    .among_others => unreachable,
                    .material_batch => |command_index| batch_alone.material_command = command_index,
                    .backdrop_blur_batch => |blur| {
                        batch_alone.backdrop_blur_command = blur.command;
                        batch_alone.backdrop_blur_radius = blur.radius_pixels;
                    },
                    .stream_hole_batch => batch_alone.replaces = true,
                }
                return record;
            }

            /// A record at the end of a batch that binds `texture`, the open
            /// one unless its slots are full of others. Its bytes are what
            /// they were: the caller writes all of them.
            fn addTexturedPrimitive(pass: *Pass, texture: u16) Full!*Primitive {
                return pass.appendTo(try pass.batchBinding(texture));
            }

            /// The open batch with `texture` in a slot, or a new one when
            /// its slots are full of others.
            fn batchBinding(pass: *Pass, texture: u16) Full!*Batch {
                if (pass.boundBatch(texture)) |batch| return batch;
                var batch = try pass.openBatch();
                if (batch.slotOf(texture) == null) {
                    if (batch.texture_slot_count == scene_.max_texture_slots) batch = try pass.openNewBatch();
                    batch.texture_slots[batch.texture_slot_count] = texture;
                    batch.texture_slot_count += 1;
                }
                pass.last_binding = .{ .batch_index = @intCast(batch - pass.builder.batch_storage.ptr), .slot = batch.slotOf(texture).?, .texture = texture };
                return batch;
            }

            /// The open batch when the last binding's slot in it still
            /// holds `texture`, as `batchBinding` would find it.
            fn boundBatch(pass: *const Pass, texture: u16) ?*Batch {
                const binding = pass.last_binding orelse return null;
                const builder = pass.builder;
                if (binding.texture != texture or binding.batch_index + 1 != builder.batch_count) return null;
                const batch = &builder.batch_storage[binding.batch_index];
                if (!batch.acceptsPrimitives()) return null;
                if (binding.slot >= batch.texture_slot_count or batch.texture_slots[binding.slot] != texture) return null;
                return batch;
            }

            fn appendTo(pass: *Pass, batch: *Batch) Full!*Primitive {
                const builder = pass.builder;
                builder.diagnostics.needed.getPtr(.primitives).* += 1;
                if (builder.primitive_count == builder.primitive_storage.len) return pass.full(.primitives);
                const record = &builder.primitive_storage[builder.primitive_count];
                builder.primitive_count += 1;
                batch.primitive_count += 1;
                return record;
            }

            /// The batch a primitive is added to: the last, unless it ends
            /// in a boundary or a material draws it.
            fn openBatch(pass: *Pass) Full!*Batch {
                const builder = pass.builder;
                if (builder.batch_count > 0) {
                    const last = &builder.batch_storage[builder.batch_count - 1];
                    if (last.acceptsPrimitives()) return last;
                }
                return pass.openNewBatch();
            }

            /// The last batch when it holds nothing yet, or a new one.
            fn openEmptyBatch(pass: *Pass) Full!*Batch {
                const builder = pass.builder;
                if (builder.batch_count > 0) {
                    const last = &builder.batch_storage[builder.batch_count - 1];
                    if (last.primitive_count == 0 and last.acceptsPrimitives()) return last;
                }
                return pass.openNewBatch();
            }

            fn openNewBatch(pass: *Pass) Full!*Batch {
                const builder = pass.builder;
                builder.diagnostics.needed.set(.batches, @max(builder.diagnostics.needed.get(.batches), builder.batch_count + 1));
                if (builder.batch_count == builder.batch_storage.len) return pass.full(.batches);
                const batch = &builder.batch_storage[builder.batch_count];
                batch.* = .{ .first_primitive = builder.primitive_count, .primitive_count = 0 };
                builder.batch_count += 1;
                return batch;
            }

            /// `rect` in the primitive's own pixels, left, top, right and
            /// bottom; null for a rectangle with no area, or with a NaN,
            /// which fails the comparisons.
            fn pixelBounds(pass: *const Pass, rect: zui.Rect) ?[4]f32 {
                return boundsOf(pass.pixelBox(rect));
            }

            /// `rect` in the primitive's own pixels, as `pixelBounds`
            /// finds it before its clamps.
            inline fn pixelBox(pass: *const Pass, rect: zui.Rect) [4]f32 {
                const scale = pass.pixels_per_unit;
                return .{ rect.x * scale, rect.y * scale, (rect.x + rect.width) * scale, (rect.y + rect.height) * scale };
            }

            fn pixelLength(pass: *const Pass, units: f32) f32 {
                return std.math.clamp(finite(units * pass.pixels_per_unit), 0, coordinate_limit);
            }

            fn pixelRadii(pass: *const Pass, corner_radius: zui.CornerRadius, bounds: [4]f32) [4]f32 {
                const half_shorter = @min(bounds[2] - bounds[0], bounds[3] - bounds[1]) * 0.5;
                const scale = pass.pixels_per_unit;
                return .{
                    clampRadius(corner_radius.top_left * scale, half_shorter),
                    clampRadius(corner_radius.top_right * scale, half_shorter),
                    clampRadius(corner_radius.bottom_right * scale, half_shorter),
                    clampRadius(corner_radius.bottom_left * scale, half_shorter),
                };
            }

            /// `round` for corners the device does not draw, counted when
            /// the corners have any radius.
            fn cornerShape(pass: *Pass, corner_shape: zui.CornerShape, radii: [4]f32) zui.CornerShape {
                if (pass.device.corner_shapes.contains(corner_shape)) return corner_shape;
                if (!std.mem.allEqual(f32, &radii, 0)) pass.builder.diagnostics.lower(.corner_shape);
                return .round;
            }

            fn deviceColor(pass: *const Pass, color: Color, clamped: *bool) Color {
                if (Color != zui.ExtendedColor or pass.device.extended_range) return color;
                const within: Color = .{
                    .r = std.math.clamp(color.r, 0, 1),
                    .g = std.math.clamp(color.g, 0, 1),
                    .b = std.math.clamp(color.b, 0, 1),
                    .a = std.math.clamp(color.a, 0, 1),
                };
                if (!std.meta.eql(within, color)) clamped.* = true;
                return within;
            }

            fn countClamped(pass: *Pass, clamped: bool) void {
                if (Color == zui.ExtendedColor and clamped) pass.builder.diagnostics.lower(.extended_color);
            }
        };
    };
}

/// The device rows a fill's band covers.
const band_rows: f32 = 8;

/// The shortest piece of a path, in pixels: a point nearer the one before
/// it is dropped.
const shortest_piece: f32 = 1.0 / 1024.0;
const clearly_apart = 4 * shortest_piece;

/// A flattened outline kept at the end of the edge table: its points in
/// pixels, their x and then their y, each two in turn a piece, and a point
/// that is not a number between one subpath and the next and after the
/// last, so that the pieces are whole groups of `point_lanes`.
const KeptPieces = struct {
    xs: [*]const f32,
    ys: [*]const f32,
    /// The highest and the lowest row of each group's points, in groups of
    /// `point_lanes` themselves, those past the last group crossing none.
    tops: []const RowBlock,
    bottoms: []const RowBlock,
    /// What the points and the rows take of the end of the edge table.
    edge_slots: usize,

    const no_point: [2]f32 = @splat(std.math.nan(f32));

    /// Where an outline's points are written, in the room for them.
    const Writer = struct {
        edges: []primitives.FillEdge,
        room: Room,
        xs: []f32,
        ys: []f32,
        count: usize = 0,

        /// Null when `edges` has no room for `most_points`.
        fn of(edges: []primitives.FillEdge, most_points: usize) ?Writer {
            const room: Room = .of(most_points);
            if (room.edge_slots > edges.len) return null;
            const coordinates: []f32 = @ptrCast(edges[edges.len - room.edge_slots ..]);
            return .{ .edges = edges, .room = room, .xs = coordinates[0..room.point_count], .ys = coordinates[room.point_count..][0..room.point_count] };
        }

        inline fn append(writer: *Writer, point: [2]f32) void {
            writer.xs[writer.count] = point[0];
            writer.ys[writer.count] = point[1];
            writer.count += 1;
        }
    };

    const Room = struct {
        point_count: usize,
        group_blocks: usize,
        edge_slots: usize,

        fn of(most_points: usize) Room {
            const groups = most_points / point_lanes + 1;
            const group_blocks = groups / point_lanes + 1;
            const point_count = groups * point_lanes + 1;
            return .{
                .point_count = point_count,
                .group_blocks = group_blocks,
                .edge_slots = (point_count + 1) / 2 + 2 * group_blocks * (@sizeOf(RowBlock) / @sizeOf(primitives.FillEdge)),
            };
        }
    };

    /// The points `writer` wrote, with those that are none after them and
    /// the groups' rows.
    fn finish(writer: Writer) KeptPieces {
        const room = writer.room;
        const row_slots = room.group_blocks * (@sizeOf(RowBlock) / @sizeOf(primitives.FillEdge));
        const row_storage = writer.edges[writer.edges.len - 2 * row_slots ..];
        const tops: []RowBlock = @ptrCast(row_storage[0..row_slots]);
        const bottoms: []RowBlock = @ptrCast(row_storage[row_slots..]);
        const groups = (writer.count + point_lanes - 2) / point_lanes;
        const used_blocks = (groups + point_lanes - 1) / point_lanes;
        for (writer.count..groups * point_lanes + 1) |index| {
            writer.xs[index] = no_point[0];
            writer.ys[index] = no_point[1];
        }
        @memset(tops[0..used_blocks], @splat(std.math.inf(f32)));
        @memset(bottoms[0..used_blocks], @splat(-std.math.inf(f32)));
        const group_tops: []f32 = @ptrCast(tops);
        const group_bottoms: []f32 = @ptrCast(bottoms);
        for (group_tops[0..groups], group_bottoms[0..groups], 0..) |*group_top, *group_bottom, group| {
            const first = group * point_lanes;
            const from_rows: RowLanes = writer.ys[first..][0..point_lanes].*;
            const to_rows: RowLanes = writer.ys[first + 1 ..][0..point_lanes].*;
            group_top.* = leastLane(lesser(to_rows, lesser(from_rows, @as(RowLanes, @splat(std.math.inf(f32))))));
            group_bottom.* = greatestLane(greater(to_rows, greater(from_rows, @as(RowLanes, @splat(-std.math.inf(f32))))));
        }
        return .{ .xs = writer.xs.ptr, .ys = writer.ys.ptr, .tops = tops[0..used_blocks], .bottoms = bottoms[0..used_blocks], .edge_slots = room.edge_slots };
    }

    /// The pieces' first row and their last.
    fn rows(pieces: KeptPieces) [2]f32 {
        var top: RowLanes = @splat(std.math.inf(f32));
        var bottom: RowLanes = @splat(-std.math.inf(f32));
        for (pieces.tops, pieces.bottoms) |tops, bottoms| {
            top = lesser(@as(RowLanes, tops), top);
            bottom = greater(@as(RowLanes, bottoms), bottom);
        }
        return .{ leastLane(top), greatestLane(bottom) };
    }

    /// Cuts every piece that crosses the rows from `row_top` to
    /// `row_bottom` to them, in the outline's order; false when they may
    /// not fit.
    fn cutInto(pieces: KeptPieces, cut: *CutEdges, row_top: f32, row_bottom: f32) bool {
        for (pieces.tops, pieces.bottoms, 0..) |tops, bottoms, block| {
            const starts_above: LaneBits = @bitCast(@as(RowLanes, tops) < @as(RowLanes, @splat(row_bottom)));
            const ends_below: LaneBits = @bitCast(@as(RowLanes, bottoms) > @as(RowLanes, @splat(row_top)));
            var groups = starts_above & ends_below;
            while (groups != 0) : (groups &= groups - 1) {
                if (cut.count + point_lanes > cut.free.len) return false;
                const group = block * point_lanes + @ctz(groups);
                const first = group * point_lanes;
                cut.add(pieces.xs[first..][0..point_lanes].*, pieces.ys[first..][0..point_lanes].*, pieces.xs[first + 1 ..][0..point_lanes].*, pieces.ys[first + 1 ..][0..point_lanes].*, row_top, row_bottom);
            }
        }
        return true;
    }
};

const RowLanes = @Vector(point_lanes, f32);
const RowBlock = [point_lanes]f32;
const LaneBits = std.meta.Int(.unsigned, point_lanes);

/// The edges of one band, cut from an outline's pieces a group at a time.
const CutEdges = struct {
    free: []primitives.FillEdge,
    count: u32 = 0,
    left: RowLanes = @splat(std.math.inf(f32)),
    right: RowLanes = @splat(-std.math.inf(f32)),

    /// Each of eight pieces that crosses the rows, as `cutEdge` cuts it.
    /// Writes past `count`, within `point_lanes`.
    inline fn add(cut: *CutEdges, from_xs: RowLanes, from_ys: RowLanes, to_xs: RowLanes, to_ys: RowLanes, row_top: f32, row_bottom: f32) void {
        const runs = (to_xs - from_xs) / (to_ys - from_ys);
        const cut_from_ys = withinRows(from_ys, row_top, row_bottom);
        const cut_to_ys = withinRows(to_ys, row_top, row_bottom);
        const cut_from_xs = from_xs + (cut_from_ys - from_ys) * runs;
        const cut_to_xs = from_xs + (cut_to_ys - from_ys) * runs;
        const crosses = @select(bool, cut_from_ys < cut_to_ys, @as(@Vector(point_lanes, bool), @splat(true)), cut_from_ys > cut_to_ys);
        cut.left = @select(f32, crosses, lesser(cut_to_xs, lesser(cut_from_xs, cut.left)), cut.left);
        cut.right = @select(f32, crosses, greater(cut_to_xs, greater(cut_from_xs, cut.right)), cut.right);
        const edges: [point_lanes]primitives.FillEdge = @bitCast(std.simd.interlace([4]RowLanes{ cut_from_xs, cut_from_ys, cut_to_xs, cut_to_ys }));
        const free = cut.free[cut.count..][0..point_lanes];
        const crossing: LaneBits = @bitCast(crosses);
        const free_bytes: [*]u8 = @ptrCast(free);
        inline for (edges, byte_places[crossing]) |edge, place| {
            const slot: *primitives.FillEdge = @ptrCast(@alignCast(free_bytes + place));
            slot.* = edge;
        }
        cut.count += @popCount(crossing);
    }

    /// For each group's crossing pieces, the bytes the edges of those
    /// before each piece take.
    const byte_places: [1 << point_lanes][point_lanes]u8 = places: {
        @setEvalBranchQuota(1 << point_lanes + 5);
        var places: [1 << point_lanes][point_lanes]u8 = undefined;
        for (&places, 0..) |*of_group, crossing| {
            for (of_group, 0..) |*place, lane| place.* = @sizeOf(primitives.FillEdge) * @as(u8, @popCount(crossing & ((1 << lane) - 1)));
        }
        break :places places;
    };

    fn sides(cut: *const CutEdges) [2]f32 {
        return .{ leastLane(cut.left), greatestLane(cut.right) };
    }
};

/// `rows` moved to the nearest from `row_top` to `row_bottom`; one that is
/// not a number stays so.
inline fn withinRows(rows: RowLanes, row_top: f32, row_bottom: f32) RowLanes {
    return lesser(@as(RowLanes, @splat(row_bottom)), greater(@as(RowLanes, @splat(row_top)), rows));
}

/// The lesser of `a` and `b` in each lane, or `b`'s where either is not a
/// number.
inline fn lesser(a: anytype, b: @TypeOf(a)) @TypeOf(a) {
    return @select(f32, a < b, a, b);
}

/// The greater of `a` and `b` in each lane, or `b`'s where either is not
/// a number.
inline fn greater(a: anytype, b: @TypeOf(a)) @TypeOf(a) {
    return @select(f32, a > b, a, b);
}

inline fn leastLane(lanes: RowLanes) f32 {
    const four = lesser(std.simd.extract(lanes, 0, 4), std.simd.extract(lanes, 4, 4));
    const two = lesser(std.simd.extract(four, 0, 2), std.simd.extract(four, 2, 2));
    return if (two[0] < two[1]) two[0] else two[1];
}

inline fn greatestLane(lanes: RowLanes) f32 {
    const four = greater(std.simd.extract(lanes, 0, 4), std.simd.extract(lanes, 4, 4));
    const two = greater(std.simd.extract(four, 0, 2), std.simd.extract(four, 2, 2));
    return if (two[0] > two[1]) two[0] else two[1];
}

/// The pieces of the outline `flattening` gives, kept at the end of
/// `edges`; null when they do not fit.
fn keptOutline(edges: []primitives.FillEdge, flattening: *const zui.paths.Flattening, pixels: PixelPlacement) ?KeptPieces {
    return straightOutline(edges, flattening, pixels) orelse walkedOutline(edges, .{ .flattening = flattening.*, .pixels = pixels });
}

/// `walkedOutline` for a path that is one subpath of `line`s, a `move`
/// and then only `line`s, perhaps ending in a `close`, every point within
/// the flattening's reach: read from its points as `Outline.next` reads
/// them through the flattening. Null for any other path.
fn straightOutline(edges: []primitives.FillEdge, flattening: *const zui.paths.Flattening, pixels: PixelPlacement) ?KeptPieces {
    const points = flattening.points;
    const verbs = flattening.verbs;
    if (points.len == 0 or verbs.len == 0 or verbs[0] != .move) return null;
    const closes = verbs[verbs.len - 1] == .close;
    const line_verbs = verbs[1 .. verbs.len - @intFromBool(closes)];
    if (line_verbs.len != points.len - 1 or verbCount(line_verbs, .line) != line_verbs.len) return null;
    if (!(closes or flattening.options.closes_subpaths)) return null;
    var kept = KeptPieces.Writer.of(edges, points.len + 1) orelse return null;
    const origin = flattening.options.origin;
    const start: [2]f32 = .{ origin[0] + points[0][0], origin[1] + points[0][1] };
    if (!(@abs(start[0]) <= flattening.farthest and @abs(start[1]) <= flattening.farthest)) return null;
    var last_kept = start;
    kept.append(pixels.of(start));
    var index: usize = 1;
    while (index + point_lanes <= points.len) : (index += point_lanes) {
        const placed_points = placedPoints(points[index..][0..point_lanes], origin);
        const placed_pixels = placed_points * @as(PointLanes, @splat(pixels.scale));
        // Half the limit in pixels is within the flattening's reach however
        // either is rounded.
        const well_within_reach = @reduce(.And, @abs(placed_pixels) <= @as(PointLanes, @splat(coordinate_limit / 2)));
        if (well_within_reach and pixels.to_device == null and fallsShort(last_kept, placed_points, flattening.shortest_squared) == 0) {
            const xs, const ys = std.simd.deinterlace(2, placed_pixels);
            kept.xs[kept.count..][0..point_lanes].* = xs;
            kept.ys[kept.count..][0..point_lanes].* = ys;
            kept.count += point_lanes;
            last_kept = std.simd.extract(placed_points, 2 * point_lanes - 2, 2);
        } else last_kept = @call(.never_inline, keepEach, .{ &kept, last_kept, points[index..][0..point_lanes], flattening, pixels }) orelse return null;
    }
    last_kept = @call(.always_inline, keepEach, .{ &kept, last_kept, points[index..], flattening, pixels }) orelse return null;
    if (!(distanceSquared(last_kept, start) < flattening.shortest_squared)) {
        kept.append(.{ kept.xs[0], kept.ys[0] });
    }
    return .finish(kept);
}

/// Each of `points` the flattening keeps after `last_kept`, one at a time;
/// the last kept, or null when one is past the flattening's reach.
fn keepEach(kept: *KeptPieces.Writer, last_kept: [2]f32, points: []const [2]f32, flattening: *const zui.paths.Flattening, pixels: PixelPlacement) ?[2]f32 {
    const origin = flattening.options.origin;
    var last = last_kept;
    for (points) |point| {
        const reached: [2]f32 = .{ origin[0] + point[0], origin[1] + point[1] };
        if (!(@abs(reached[0]) <= flattening.farthest and @abs(reached[1]) <= flattening.farthest)) return null;
        if (distanceSquared(last, reached) < flattening.shortest_squared) continue;
        last = reached;
        kept.append(pixels.of(reached));
    }
    return last;
}

/// The pieces of `outline` through its flattening, kept at the end of
/// `edges`; null when they do not fit.
fn walkedOutline(edges: []primitives.FillEdge, outline: Outline) ?KeptPieces {
    const free_points: [][2]f32 = @ptrCast(edges);
    var walk = outline;
    var count: usize = 0;
    while (walk.next()) |piece| {
        if (count + 3 > free_points.len) return null;
        if (walk.starts_subpath) {
            if (count > 0) {
                free_points[count] = KeptPieces.no_point;
                count += 1;
            }
            free_points[count] = piece[0];
            count += 1;
        }
        free_points[count] = piece[1];
        count += 1;
    }
    var kept = KeptPieces.Writer.of(edges, @max(count, 1)) orelse return null;
    if ((count + 1) / 2 > edges.len - kept.room.edge_slots) return null;
    if (count == 0) kept.append(KeptPieces.no_point);
    for (free_points[0..count]) |point| kept.append(point);
    return .finish(kept);
}

/// How many points of a line are read at once.
const point_lanes = 8;

/// `point_lanes` points, each its x and then its y.
const PointLanes = @Vector(2 * point_lanes, f32);

inline fn placedPoints(points: *const [point_lanes][2]f32, origin: [2]f32) PointLanes {
    return std.simd.repeat(2 * point_lanes, origin) + @as(PointLanes, @bitCast(points.*));
}

/// For each of `points`, two bits at twice its index, set when its
/// distance squared from the point before it, the first's `before`, is
/// less than `shortest_squared`.
inline fn fallsShort(before: [2]f32, points: PointLanes, shortest_squared: f32) u32 {
    const befores = std.simd.mergeShift(std.simd.repeat(2 * point_lanes, before), points, 2 * point_lanes - 2);
    const offsets = points - befores;
    const squares = offsets * offsets;
    const other_axis = comptime swapped: {
        var mask: [2 * point_lanes]i32 = undefined;
        for (&mask, 0..) |*lane, index| lane.* = index ^ 1;
        break :swapped mask;
    };
    const is_short = squares + @shuffle(f32, squares, undefined, other_axis) < @as(PointLanes, @splat(shortest_squared));
    return @as(std.meta.Int(.unsigned, 2 * point_lanes), @bitCast(is_short));
}

/// The lowest and highest coordinates of `points` moved by `origin`, four
/// points at a time; null when any is past `farthest` or not a number.
fn placedBounds(points: []const [2]f32, origin: [2]f32, farthest: f32) ?[2][2]f32 {
    const lanes = 8;
    const Lanes = @Vector(lanes, f32);
    const coordinates: []const f32 = @ptrCast(points);
    const origins: Lanes = std.simd.repeat(lanes, origin);
    var lows: Lanes = @splat(std.math.inf(f32));
    var highs: Lanes = @splat(-std.math.inf(f32));
    // A coordinate that is not a number leaves its lane's sum so, where
    // the comparisons pass over it.
    var sums: Lanes = @splat(0);
    var index: usize = 0;
    while (index + lanes <= coordinates.len) : (index += lanes) {
        const placed = origins + @as(Lanes, coordinates[index..][0..lanes].*);
        lows = lesser(placed, lows);
        highs = greater(placed, highs);
        sums += placed;
    }
    if (!@reduce(.And, sums == sums)) return null;
    const two_lows = lesser(std.simd.extract(lows, 0, 4), std.simd.extract(lows, 4, 4));
    const two_highs = greater(std.simd.extract(highs, 0, 4), std.simd.extract(highs, 4, 4));
    var lowest: @Vector(2, f32) = lesser(std.simd.extract(two_lows, 0, 2), std.simd.extract(two_lows, 2, 2));
    var highest: @Vector(2, f32) = greater(std.simd.extract(two_highs, 0, 2), std.simd.extract(two_highs, 2, 2));
    for (points[index / 2 ..]) |point| {
        const placed = @as(@Vector(2, f32), origin) + @as(@Vector(2, f32), point);
        if (!@reduce(.And, placed == placed)) return null;
        lowest = lesser(placed, lowest);
        highest = greater(placed, highest);
    }
    const reach: @Vector(2, f32) = @splat(farthest);
    if (!@reduce(.And, -reach <= lowest) or !@reduce(.And, highest <= reach)) return null;
    return .{ lowest, highest };
}

/// The part of `piece`, which is not horizontal, from `row_top` to
/// `row_bottom`, which it crosses.
fn cutEdge(piece: primitives.FillEdge, row_top: f32, row_bottom: f32) primitives.FillEdge {
    const from_x, const from_y, const to_x, const to_y = piece;
    const run = (to_x - from_x) / (to_y - from_y);
    const cut_from_y = @min(@max(from_y, row_top), row_bottom);
    const cut_to_y = @min(@max(to_y, row_top), row_bottom);
    return .{ from_x + (cut_from_y - from_y) * run, cut_from_y, from_x + (cut_to_y - from_y) * run, cut_to_y };
}

/// How many of `verbs` are `counted`.
fn verbCount(verbs: []const zui.PathVerb, comptime counted: zui.PathVerb) usize {
    return verbSum(verbs, &.{.{ counted, 1 }});
}

/// How many weights `verbs` take.
fn verbWeightCount(verbs: []const zui.PathVerb) usize {
    return verbSum(verbs, &.{ .{ .conic, 1 }, .{ .rational_cubic, 2 } });
}

const VerbValue = struct { zui.PathVerb, usize };

/// The sum over `verbs` of what `values` gives each, or 0, read 32 at a
/// time, the last 32 overlapping those before.
inline fn verbSum(verbs: []const zui.PathVerb, comptime values: []const VerbValue) usize {
    const lanes = 32;
    const bytes: []const u8 = @ptrCast(verbs);
    var sum: usize = 0;
    if (bytes.len < lanes) {
        for (verbs) |verb| inline for (values) |value| {
            sum += if (verb == value[0]) value[1] else 0;
        };
        return sum;
    }
    var index: usize = 0;
    while (index + lanes <= bytes.len) : (index += lanes) sum += chunkSum(bytes[index..][0..lanes].*, 0, values);
    if (index < bytes.len) sum += chunkSum(bytes[bytes.len - lanes ..][0..lanes].*, @intCast(index + lanes - bytes.len), values);
    return sum;
}

/// `verbSum` of the verbs in `chunk` past the first `skipped`.
inline fn chunkSum(chunk: @Vector(32, u8), skipped: u5, comptime values: []const VerbValue) usize {
    var sum: usize = 0;
    inline for (values) |value| {
        const found: u32 = @bitCast(chunk == @as(@Vector(32, u8), @splat(@intFromEnum(value[0]))));
        sum += value[1] * @as(usize, @popCount(found >> skipped));
    }
    return sum;
}

fn bandIndex(row_over_band_rows: f32) i32 {
    return @intFromFloat(std.math.clamp(row_over_band_rows, -0x1p22, 0x1p22));
}

fn isInsideWinding(winding: i32, rule: zui.FillRule) bool {
    return switch (rule) {
        .non_zero => winding != 0,
        .even_odd => @mod(winding, 2) != 0,
    };
}

/// A NaN or negative width is 0.
fn halfWidth(width: f32, pixels_per_unit: f32) f32 {
    if (!(width >= 0) or !std.math.isFinite(width)) return 0;
    return @min((width * 0.5) * pixels_per_unit, radius_limit);
}

/// `halfWidth` of each of `widths`.
inline fn halfWidths(widths: @Vector(point_lanes, f32), pixels_per_unit: f32) @Vector(point_lanes, f32) {
    const Lanes = @Vector(point_lanes, f32);
    const halves = lesser(widths * @as(Lanes, @splat(0.5)) * @as(Lanes, @splat(pixels_per_unit)), @as(Lanes, @splat(radius_limit)));
    const none: Lanes = @splat(0);
    const at_least_none = @select(f32, widths >= none, halves, none);
    return @select(f32, widths <= @as(Lanes, @splat(std.math.floatMax(f32))), at_least_none, none);
}

fn pointColumn(comptime T: type, column: []const T, path: anytype) []const T {
    if (path.first_point >= column.len) return &.{};
    return column[path.first_point..][0..@min(path.point_count, column.len - path.first_point)];
}

fn distanceSquared(a: [2]f32, b: [2]f32) f32 {
    const d: [2]f32 = .{ b[0] - a[0], b[1] - a[1] };
    return d[0] * d[0] + d[1] * d[1];
}

fn distance(a: [2]f32, b: [2]f32) f32 {
    return @sqrt(distanceSquared(a, b));
}

/// From a path's layout units to the primitive's own pixels, or to the
/// device through `to_device`.
const PixelPlacement = struct {
    scale: f32,
    to_device: ?*const primitives.AffineMap = null,

    fn of(pixels: PixelPlacement, point: [2]f32) [2]f32 {
        const own: [2]f32 = .{ point[0] * pixels.scale, point[1] * pixels.scale };
        const mapped = if (pixels.to_device) |map| Transform.apply(map.*, own) else own;
        return .{ finite(mapped[0]), finite(mapped[1]) };
    }
};

/// A flattened path's pieces, each point where `pixels` places it.
const Outline = struct {
    flattening: zui.paths.Flattening,
    pixels: PixelPlacement,
    previous: [2]f32 = .{ 0, 0 },
    at_start: bool = false,
    /// Whether the piece last returned is its subpath's first.
    starts_subpath: bool = false,

    /// The first row of the outline's pieces and their last.
    fn rows(outline: Outline) [2]f32 {
        var walk = outline;
        var top: f32 = std.math.inf(f32);
        var bottom: f32 = -std.math.inf(f32);
        while (walk.next()) |piece| {
            top = @min(top, piece[0][1], piece[1][1]);
            bottom = @max(bottom, piece[0][1], piece[1][1]);
        }
        return .{ top, bottom };
    }

    fn next(outline: *Outline) ?[2][2]f32 {
        while (outline.flattening.next()) |step| switch (step) {
            .start => |start| {
                outline.previous = outline.pixels.of(start.point);
                outline.at_start = true;
            },
            .line => |line| {
                outline.starts_subpath = outline.at_start;
                outline.at_start = false;
                const from = outline.previous;
                outline.previous = outline.pixels.of(line.point);
                return .{ from, outline.previous };
            },
            .end => {},
        };
        return null;
    }
};

/// Where the middle of a pixel row crosses a piece of a fill's outline,
/// in the primitive's own pixels.
const Crossing = struct {
    x: f32,
    /// Which piece of the outline, so crossings at the same x are each
    /// taken once.
    piece: u32,
    direction: i32,

    fn isAfter(self: Crossing, other: Crossing) bool {
        return self.x > other.x or (self.x == other.x and self.piece > other.piece);
    }

    /// The first crossing of `y = middle` after `previous`, each piece
    /// counted from its lower end up to but not including its upper one.
    fn next(template: zui.paths.Flattening, scale: f32, middle: f32, previous: ?Crossing) ?Crossing {
        var outline: Outline = .{ .flattening = template, .pixels = .{ .scale = scale } };
        var piece: u32 = 0;
        var best: ?Crossing = null;
        while (outline.next()) |ends| : (piece += 1) {
            const from, const to = ends;
            const direction: i32 = if (from[1] <= middle and to[1] > middle) 1 else if (to[1] <= middle and from[1] > middle) -1 else 0;
            if (direction == 0) continue;
            const crossing: Crossing = .{ .x = from[0] + (middle - from[1]) * (to[0] - from[0]) / (to[1] - from[1]), .piece = piece, .direction = direction };
            const follows = if (previous) |earlier| crossing.isAfter(earlier) else true;
            if (follows and (best == null or best.?.isAfter(crossing))) best = crossing;
        }
        return best;
    }
};

/// A stroke's dashes in the primitive's own pixels: on, off, on, …, an
/// odd count repeated once.
const DashPattern = struct {
    lengths: [2 * zui.Dashes.max_lengths]f32,
    count: u8,
    /// Where each subpath starts in the pattern, from 0 to its period.
    offset: f32,

    /// Null when the line is drawn whole: no lengths, one not finite or
    /// below 0, or a period shorter than the shortest piece, whose dashes
    /// no pixel could tell apart.
    fn of(dashes: zui.Dashes, offset: f32, pixels_per_unit: f32) ?DashPattern {
        if (dashes.count == 0) return null;
        var pattern: DashPattern = .{ .lengths = undefined, .count = dashes.count, .offset = 0 };
        var period: f32 = 0;
        for (dashes.lengths[0..dashes.count], 0..) |length, index| {
            if (!(length >= 0) or !std.math.isFinite(length)) return null;
            pattern.lengths[index] = length * pixels_per_unit;
            period += pattern.lengths[index];
        }
        if (dashes.count % 2 == 1) {
            @memcpy(pattern.lengths[dashes.count..][0..dashes.count], pattern.lengths[0..dashes.count]);
            pattern.count *= 2;
            period *= 2;
        }
        if (!(period >= shortest_piece) or !std.math.isFinite(period)) return null;
        pattern.offset = if (std.math.isFinite(offset)) @mod(offset * pixels_per_unit, period) else 0;
        return pattern;
    }

    fn isOn(index: u8) bool {
        return index % 2 == 0;
    }

    fn following(pattern: DashPattern, index: u8) u8 {
        return if (index + 1 == pattern.count) 0 else index + 1;
    }

    /// The length `into` the pattern lies in, and how far it runs on
    /// from there: at its end, a length that ends there, so a dash of no
    /// length there is not passed over.
    fn locate(pattern: DashPattern, into: f32) struct { u8, f32 } {
        var start: f32 = 0;
        for (pattern.lengths[0..pattern.count], 0..) |length, index| {
            const end = start + length;
            if (into <= end) return .{ @intCast(index), end - into };
            start = end;
        }
        return .{ pattern.count - 1, 0 };
    }
};

fn isText(command: anytype) bool {
    return switch (command.payload) {
        inline else => |_, tag| comptime kindOf(@tagName(tag)) == .text,
    };
}

/// A kind with bytes it does not name is written over zeros, so they stay
/// zero whatever its padding holds.
fn zeroed(record: anytype) @TypeOf(record) {
    @memset(std.mem.asBytes(record), 0);
    return record;
}

fn isTransparent(color: anytype) bool {
    return if (@TypeOf(color) == zui.ExtendedColor) !(color.a > 0) else color.a == 0;
}

/// A NaN becomes 0.
fn finite(value: f32) f32 {
    if (std.math.isNan(value)) return 0;
    return @min(@max(value, -coordinate_limit), coordinate_limit);
}

fn finiteBox(box: [4]f32) [4]f32 {
    return .{ finite(box[0]), finite(box[1]), finite(box[2]), finite(box[3]) };
}

/// Whether `box` has area within the coordinate limit, and grown by a
/// pixel touches `clip`, which has area: the largest of its low edges
/// and the clip's lies below the smallest of its high edges and the
/// clip's, so `boundsOf` keeps it as it is and `touchesAnyPixel` finds
/// it touching a pixel. False when it cannot tell, as for a NaN clip.
inline fn surelyTouchesClip(box: @Vector(4, f32), clip: @Vector(4, f32)) bool {
    const grown = box + @Vector(4, f32){ -1, -1, 1, 1 };
    const lows = @shuffle(f32, grown, clip, @Vector(4, i32){ 0, 1, -1, -2 });
    const highs = @shuffle(f32, clip, grown, @Vector(4, i32){ 2, 3, -3, -4 });
    const touches_clip = lows < highs;
    const has_area = @shuffle(f32, box, undefined, @Vector(4, i32){ 0, 1, 0, 1 }) < @shuffle(f32, box, undefined, @Vector(4, i32){ 2, 3, 2, 3 });
    const within_limit = @abs(box) <= @as(@Vector(4, f32), @splat(coordinate_limit));
    const none: @Vector(4, bool) = @splat(false);
    return @reduce(.And, @select(bool, touches_clip, @select(bool, has_area, within_limit, none), none));
}

/// Whether a pixel's centre lies in the span from `low` to `high`,
/// rounded out to whole pixels.
fn overlapsPixels(low: f32, high: f32) bool {
    return low < high or @floor(low) < @ceil(high);
}

/// A NaN radius becomes 0, since `@max` returns its other operand.
fn clampRadius(radius: f32, half_shorter: f32) f32 {
    return @min(@max(radius, 0), half_shorter, radius_limit);
}

/// Null for a box with no area or a NaN, which fails the comparisons; one
/// past the coordinate limit is clamped to it.
fn boundsOf(box: [4]f32) ?[4]f32 {
    if (!(box[0] < box[2] and box[1] < box[3])) return null;
    const clamped = finiteBox(box);
    return if (clamped[0] < clamped[2] and clamped[1] < clamped[3]) clamped else null;
}

fn affineMap(affine: zui.Affine) primitives.AffineMap {
    return finiteBox(.{ affine.x_axis[0], affine.x_axis[1], affine.y_axis[0], affine.y_axis[1] }) ++ [2]f32{ finite(affine.offset[0]), finite(affine.offset[1]) };
}

fn targetSide(pixels: f32) u32 {
    if (!(pixels > 0)) return 0;
    return @intFromFloat(@min(@round(pixels), target_side_limit));
}

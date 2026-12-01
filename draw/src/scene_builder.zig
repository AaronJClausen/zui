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
};

/// How much a scene builder reserves at `init`, and so the most a scene
/// holds of each. The clips and transforms each count their entry 0.
pub const Capacities = struct {
    primitives: u32 = 1 << 16,
    clips: u16 = 4096,
    transforms: u16 = 1024,
    textures: u16 = 256,
    batches: u32 = 1024,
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
        clip_count: u16 = 0,
        transform_count: u16 = 0,
        texture_count: u16 = 0,
        batch_count: u32 = 0,
        target_size: [2]u32 = .{ 0, 0 },
        pixels_per_unit: f32 = 1,
        diagnostics: Diagnostics = .{},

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
        /// frame needs.
        pub fn build(self: *Self, commands: []const RenderCommand, params: zui.FrameParams, text: anytype, device: Device) void {
            const fonts = zui_glyphs.Fonts.of(text);
            const pixels_per_unit = params.scale[0] * params.zoom;
            self.reset(params.viewport, pixels_per_unit);
            self.addFrameGlyphs(fonts, commands);
            var pass: Pass = .{ .builder = self, .fonts = fonts, .device = device, .pixels_per_unit = pixels_per_unit, .clip_box = self.clip_storage[0] };
            for (commands, 0..) |*command, index| pass.consume(command, @intCast(index));
            if (self.batch_count > 0) {
                const last = &self.batch_storage[self.batch_count - 1];
                if (last.primitive_count == 0 and last.then == .none) self.batch_count -= 1;
            }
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
                .texture_count = self.texture_count,
                .batch_count = self.batch_count,
                .last_batch_primitive_count = if (last) |batch| batch.primitive_count else 0,
                .last_batch_texture_slot_count = if (last) |batch| batch.texture_slot_count else 0,
            };
        }

        fn rollBack(self: *Self, to: Mark) void {
            self.primitive_count = to.primitive_count;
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
            backdrop_blur_batch: u32,
        };

        /// A region of the frame drawn as nothing: the commands from a clip
        /// or transform to its end.
        const Skip = struct {
            depth: u32,
            /// The capacity that left the region out, or null when it is
            /// culled.
            left_out_for: ?Capacity,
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
                            try pass.fillRectangleAs(.{ .backdrop_blur_batch = index }, bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.tint);
                        } else {
                            pass.builder.diagnostics.lower(.backdrop_blur);
                            try pass.fillRectangle(bounds, payload.corner_radius, zui.cornerShapeOf(payload), payload.tint);
                        },
                        .transform_begin => pass.beginTransform(payload.affine(bounds), command.id),
                        .transform_end => pass.endTransform(),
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
                        .rectangle, .border, .text, .image, .custom, .gradient, .shadow, .backdrop_blur, .material => 0,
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
                    .material_batch, .backdrop_blur_batch => try pass.addPrimitiveAlone(bounds, placement),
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
                const clip = pass.clip_box;
                return overlapsPixels(@max(device[0] - 1, clip[0]), @min(device[2] + 1, clip[2])) and
                    overlapsPixels(@max(device[1] - 1, clip[1]), @min(device[3] + 1, clip[3]));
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
            /// blur command `placement` gives, with a batch opened after it
            /// so nothing joins it; null when it would touch no pixel. Its
            /// bytes are what they were: the caller writes all of them.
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
                    .backdrop_blur_batch => |command_index| batch_alone.backdrop_blur_command = command_index,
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

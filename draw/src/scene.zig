const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const primitives = @import("primitives.zig");
const Clip = primitives.Clip;
const Transform = primitives.Transform;
const Diagnostics = @import("diagnostics.zig").Diagnostics;

/// The atlas a scene's glyphs sample: one page, `side` texels square, its
/// coverage in the second byte of each texel.
pub const GlyphAtlas = zui_glyphs.Atlas(.rg8);
/// Each text's glyphs in `GlyphAtlas`, kept from one frame to the next.
pub const TextStore = zui_glyphs.RunStore(GlyphAtlas);

/// The texture slots one batch binds.
pub const max_texture_slots = 8;

/// A run of consecutive primitives that one draw executes, each blending
/// over everything drawn before it.
pub const Batch = struct {
    first_primitive: u32,
    primitive_count: u32,
    /// Indices into the scene's textures, which its glyphs and images
    /// sample, in the order a backend binds them to its slots.
    texture_slots: [max_texture_slots]u16 = @splat(0),
    texture_slot_count: u8 = 0,
    /// What runs after its primitives, before the next batch's.
    then: Boundary = .none,
    /// Into the commands the scene was built from: the material command
    /// whose pipeline draws this batch's one rectangle in its place.
    material_command: ?u32 = null,
    /// Into the commands the scene was built from: the backdrop blur
    /// command whose blurred backdrop the renderer draws inside this
    /// batch's one rectangle, its tint, before drawing it.
    backdrop_blur_command: ?u32 = null,

    /// Whether a primitive added after this batch's may join it: not after
    /// a boundary, and never into a batch of one material or blur.
    pub fn acceptsPrimitives(batch: *const Batch) bool {
        return batch.then == .none and batch.material_command == null and batch.backdrop_blur_command == null;
    }

    pub fn textures(batch: *const Batch) []const u16 {
        return batch.texture_slots[0..batch.texture_slot_count];
    }

    /// The slot `texture` is bound to; null when the batch does not bind it.
    pub fn slotOf(batch: *const Batch, texture: u16) ?u8 {
        const index = std.mem.indexOfScalar(u16, batch.textures(), texture) orelse return null;
        return @intCast(index);
    }
};

pub const Boundary = union(enum) {
    none,
    /// The renderer draws the frame's command at `command` itself, under
    /// the clip and transform given.
    custom: CustomCommand,
};

pub const CustomCommand = struct {
    /// Into the commands the scene was built from.
    command: u32,
    clip: u16,
    transform: u16,
};

/// What a texture of the scene is.
pub fn Texture(comptime ImageHandle: type) type {
    return union(enum) {
        /// The glyph atlas, `Scene.glyph_atlas`; its only page is 0.
        glyph_atlas_page: u16,
        image: ImageHandle,
    };
}

/// Pixels by their indices, from `left` and `top` to before `right` and
/// `bottom`.
pub const PixelBox = struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,

    pub fn isEmpty(box: PixelBox) bool {
        return box.left >= box.right or box.top >= box.bottom;
    }
};

/// A built frame, read without copying: its primitives in paint order,
/// cut into batches, and the tables they index. Valid until the builder
/// builds again.
///
/// ```zig
/// const scene = builder.scene();
/// if (scene.glyph_atlas.changed) upload(&scene.glyph_atlas.texels);
/// for (scene.batches) |batch| {
///     bind(scene.textures, batch.textures());
///     const pipeline = if (batch.material_command) |index| materialPipeline(commands[index]) else drawing_pipeline;
///     draw(pipeline, scene.primitives[batch.first_primitive..][0..batch.primitive_count], scene.clips, scene.transforms);
///     switch (batch.then) {
///         .none => {},
///         .custom => |custom| drawCustom(commands[custom.command], scene.clips[custom.clip], scene.transforms[custom.transform]),
///     }
/// }
/// ```
pub fn Scene(comptime Color: type, comptime ImageHandle: type) type {
    return struct {
        const Self = @This();
        pub const Primitive = primitives.Primitives(Color).Primitive;

        /// Width and height, in device pixels.
        target_size: [2]u32,
        /// Device pixels per layout unit, the frame's `scale × zoom`.
        pixels_per_unit: f32,
        primitives: []const Primitive,
        clips: []const Clip,
        transforms: []const Transform,
        textures: []const Texture(ImageHandle),
        batches: []const Batch,
        glyph_atlas: *const GlyphAtlas,
        diagnostics: Diagnostics,

        /// The pixels `primitive` may cover; every other pixel's coverage
        /// is 0.
        pub fn touchedPixels(self: *const Self, primitive: *const Primitive) PixelBox {
            const header = primitive.header;
            const transform: ?Transform = if (header.transform == 0) null else self.transforms[header.transform];
            return touchedPixelsOf(paintedArea(Color, primitive), transform, self.clips[header.clip], self.target_size);
        }
    };
}

/// Where a primitive paints, in its own pixels: its bounds, and a blurred
/// shadow's grown by its reach.
pub fn paintedArea(comptime Color: type, primitive: *const primitives.Primitives(Color).Primitive) [4]f32 {
    return switch (primitive.header.kind) {
        .rectangle => primitive.rectangle.bounds,
        .glyph => primitive.glyph.bounds,
        .image => primitive.image.bounds,
        .shadow => shadowPaintedArea(primitive.shadow.bounds, primitive.shadow.blur),
    };
}

pub fn shadowPaintedArea(bounds: [4]f32, blur: f32) [4]f32 {
    if (blur <= 0) return bounds;
    const reach = @max(blur, 1);
    return .{ bounds[0] - reach, bounds[1] - reach, bounds[2] + reach, bounds[3] + reach };
}

/// The pixels whose centre lies in the device bounding box of
/// `painted_area`, grown by one pixel and rounded out, and that meet
/// `clip` and the target.
pub fn touchedPixelsOf(painted_area: [4]f32, transform: ?Transform, clip: Clip, target_size: [2]u32) PixelBox {
    const device = if (transform) |map| deviceBoundingBox(painted_area, map.to_device) else painted_area;
    const target: [2]i32 = .{ @intCast(target_size[0]), @intCast(target_size[1]) };
    return .{
        .left = @max(pixelFloor(device[0] - 1), pixelFloor(clip[0]), 0),
        .top = @max(pixelFloor(device[1] - 1), pixelFloor(clip[1]), 0),
        .right = @min(pixelCeil(device[2] + 1), pixelCeil(clip[2]), target[0]),
        .bottom = @min(pixelCeil(device[3] + 1), pixelCeil(clip[3]), target[1]),
    };
}

/// The smallest box holding all of `box` once mapped.
pub fn deviceBoundingBox(box: [4]f32, map: primitives.AffineMap) [4]f32 {
    const corners = [4][2]f32{
        Transform.apply(map, .{ box[0], box[1] }),
        Transform.apply(map, .{ box[2], box[1] }),
        Transform.apply(map, .{ box[2], box[3] }),
        Transform.apply(map, .{ box[0], box[3] }),
    };
    var low = corners[0];
    var high = corners[0];
    for (corners[1..]) |corner| for (0..2) |axis| {
        low[axis] = @min(low[axis], corner[axis]);
        high[axis] = @max(high[axis], corner[axis]);
    };
    return .{ low[0], low[1], high[0], high[1] };
}

const pixel_limit: f32 = 0x1p25;

fn pixelFloor(value: f32) i32 {
    return @intFromFloat(std.math.clamp(@floor(value), -pixel_limit, pixel_limit));
}

fn pixelCeil(value: f32) i32 {
    return @intFromFloat(std.math.clamp(@ceil(value), -pixel_limit, pixel_limit));
}

test "a box's touched pixels are grown by one and cut by the clip and the target" {
    const touched = touchedPixelsOf(.{ 10.5, 2, 20, 4 }, null, .{ 0, 0, 16, 100 }, .{ 100, 3 });
    try std.testing.expectEqual(PixelBox{ .left = 9, .top = 1, .right = 16, .bottom = 3 }, touched);
    try std.testing.expect(touchedPixelsOf(.{ 30, 30, 40, 40 }, null, .{ 0, 0, 16, 16 }, .{ 100, 100 }).isEmpty());
}

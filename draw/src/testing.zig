const std = @import("std");
const scene_ = @import("scene.zig");
const scene_builder = @import("scene_builder.zig");
const reference = @import("reference.zig");
const cpu_renderer = @import("cpu_renderer.zig");

const testing = std.testing;

/// `CpuRenderer` with one kind's drawing deliberately wrong, for a test
/// that shows a suite names that kind.
pub fn MutatedCpuRenderer(comptime mutation: reference.Mutation) type {
    return cpu_renderer.CpuRendererWith(.{ .mutation = mutation });
}

/// What the builder guarantees an executor, checked of every table and
/// primitive of `scene`, a `Scene`.
pub fn expectGuarantees(scene: anytype) !void {
    for (scene.clips) |clip| try expectFiniteBox(clip);
    try testing.expectEqualSlices(f32, &.{ 0, 0, @floatFromInt(scene.target_size[0]), @floatFromInt(scene.target_size[1]) }, &scene.clips[0]);
    for (scene.transforms) |transform| {
        for (transform.to_device ++ transform.to_local) |value| try expectFinite(value);
    }
    var next_primitive: u32 = 0;
    for (scene.batches) |batch| {
        try testing.expectEqual(next_primitive, batch.first_primitive);
        next_primitive += batch.primitive_count;
        try testing.expect(batch.texture_slot_count <= scene_.max_texture_slots);
        for (batch.textures()) |texture| try testing.expect(texture < scene.textures.len);
        if (batch.material_command != null or batch.backdrop_blur_command != null) {
            try testing.expect(batch.material_command == null or batch.backdrop_blur_command == null);
            try testing.expect(batch.primitive_count == 1 and batch.texture_slot_count == 0);
            const header = scene.primitives[batch.first_primitive].header;
            try testing.expect(header.kind == .rectangle and header.fill == .solid);
        }
        for (scene.primitives[batch.first_primitive..][0..batch.primitive_count]) |*primitive| {
            switch (primitive.header.kind) {
                .glyph => try testing.expect(batch.slotOf(primitive.glyph.page) != null),
                .image => try testing.expect(batch.slotOf(primitive.image.texture) != null),
                .rectangle, .shadow => {},
            }
        }
    }
    try testing.expectEqual(scene.primitives.len, next_primitive);
    for (scene.primitives) |*primitive| {
        const header = primitive.header;
        try testing.expect(header.clip < scene.clips.len);
        try testing.expect(header.transform < scene.transforms.len);
        try testing.expect(!scene.touchedPixels(primitive).isEmpty());
        switch (header.kind) {
            .rectangle => {
                const rectangle = primitive.rectangle;
                try expectShape(rectangle.bounds, rectangle.radii);
                if (header.fill == .solid) for (rectangle.edge.border_widths) |width| try testing.expect(width >= 0);
                for (rectangle.edge.gradient) |value| try expectFinite(value);
            },
            .glyph => {
                try expectShape(primitive.glyph.bounds, @splat(0));
                try testing.expect(primitive.glyph.page < scene.textures.len);
                try testing.expectEqual(header.fill, .solid);
            },
            .image => {
                try expectShape(primitive.image.bounds, primitive.image.radii);
                try testing.expect(primitive.image.texture < scene.textures.len);
            },
            .shadow => {
                try expectShape(primitive.shadow.bounds, primitive.shadow.radii);
                try testing.expect(primitive.shadow.blur >= 0 and primitive.shadow.blur <= scene_builder.radius_limit);
            },
        }
    }
}

fn expectFinite(value: f32) !void {
    try testing.expect(std.math.isFinite(value) and @abs(value) <= scene_builder.coordinate_limit);
}

fn expectFiniteBox(box: [4]f32) !void {
    for (box) |value| try expectFinite(value);
}

fn expectShape(bounds: [4]f32, radii: [4]f32) !void {
    try expectFiniteBox(bounds);
    try testing.expect(bounds[0] < bounds[2] and bounds[1] < bounds[3]);
    const half_shorter = @min(bounds[2] - bounds[0], bounds[3] - bounds[1]) / 2;
    for (radii) |radius| try testing.expect(radius >= 0 and radius <= half_shorter and radius <= scene_builder.radius_limit);
}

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
        if (batch.replaces) try testing.expect(batch.primitive_count == 1 and scene.primitives[batch.first_primitive].header.kind == .rectangle);
        for (scene.primitives[batch.first_primitive..][0..batch.primitive_count]) |*primitive| {
            switch (primitive.header.kind) {
                .glyph => try testing.expect(batch.slotOf(primitive.glyph.texture) != null),
                .image => try testing.expect(batch.slotOf(primitive.image.texture) != null),
                .rectangle, .shadow, .segment, .fill => {},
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
                try testing.expect(primitive.glyph.texture < scene.textures.len);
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
            .segment => try expectSegment(primitive.segment),
            .fill => {
                const band = primitive.fill;
                try testing.expectEqual(0, band.header.transform);
                try expectShape(band.bounds, @splat(0));
                for (band.bounds) |side| try testing.expectEqual(@floor(side), side);
                try testing.expect(band.bounds[3] - band.bounds[1] <= 8);
                try testing.expect(band.edge_count > 0 and band.first_edge + band.edge_count <= scene.edges.len);
                for (scene.edges[band.first_edge..][0..band.edge_count]) |edge| {
                    try expectFiniteBox(edge);
                    try testing.expect(edge[1] != edge[3]);
                }
            },
        }
    }
}

fn expectSegment(segment: anytype) !void {
    const header = segment.header;
    const starts_with_cap = !isJoin(header.start);
    const finishes_with_cap = !isJoin(header.finish);
    for (segment.points, segment.half_widths, 0..) |point, half_width, index| {
        try expectFiniteBox(point ++ point);
        try testing.expect(half_width >= 0 and half_width <= scene_builder.radius_limit);
        const is_zero = (index == 0 and starts_with_cap) or (index == 3 and finishes_with_cap);
        if (is_zero) {
            try testing.expectEqual([2]f32{ 0, 0 }, point);
            try testing.expectEqual(0, half_width);
        }
    }
    const shortest_squared = (1.0 / 1024.0) * (1.0 / 1024.0);
    const first: usize = if (starts_with_cap) 1 else 0;
    const last: usize = if (finishes_with_cap) 2 else 3;
    for (segment.points[first..last], segment.points[first + 1 .. last + 1]) |point, next| {
        const d: [2]f32 = .{ next[0] - point[0], next[1] - point[1] };
        try testing.expect(d[0] * d[0] + d[1] * d[1] >= shortest_squared);
    }
}

fn isJoin(end: anytype) bool {
    return end == .round_join or end == .mitre_join or end == .bevel_join;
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

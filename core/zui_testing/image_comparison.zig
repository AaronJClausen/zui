const std = @import("std");
const zui = @import("zui");
const reference_comparison = @import("reference_comparison.zig");
const SnapshotRegion = @import("snapshot.zig").SnapshotRegion;
const PixelKind = reference_comparison.PixelKind;

/// The most differing regions an `ImageComparison` names; the pixels of the
/// rest still count.
pub const max_differing_regions = 64;

/// The pixels of a rectangle, left and top first, right and bottom last.
pub const PixelBounds = struct {
    left: u32,
    top: u32,
    right: u32,
    bottom: u32,

    fn including(bounds: PixelBounds, x: u32, y: u32) PixelBounds {
        return .{ .left = @min(bounds.left, x), .top = @min(bounds.top, y), .right = @max(bounds.right, x), .bottom = @max(bounds.bottom, y) };
    }
};

/// The pixels of one area of an image that differ beyond what their kind
/// allows, all of one kind.
pub const DifferingRegion = struct {
    /// The area holding the pixels' centers, empty for none.
    area: []const u8,
    /// What the reference drew there, null where it drew nothing and the
    /// background changed.
    kind: ?PixelKind,
    count: usize,
    /// In levels of the sRGB encoding.
    largest_difference: f32,
    bounds: PixelBounds,
};

/// How a drawing of an image is from the one it is compared with: the
/// largest difference among the pixels the reference drew, in levels of the
/// sRGB encoding, and the pixels beyond their kinds' tolerance, gathered
/// into the regions they fall in.
pub const ImageComparison = struct {
    largest_difference: f32 = 0,
    largest_difference_at: [2]u32 = .{ 0, 0 },
    largest_difference_kind: PixelKind = .rectangle_interior,
    beyond_tolerance: usize = 0,
    first_beyond: ?[2]u32 = null,
    /// Pixels the reference drew nothing on that are not what the other
    /// image holds there.
    background_changed: usize = 0,
    regions: [max_differing_regions]DifferingRegion = undefined,
    region_count: usize = 0,
    /// Regions past `max_differing_regions`, not named.
    regions_left_out: usize = 0,

    pub fn passes(comparison: *const ImageComparison) bool {
        return comparison.beyond_tolerance == 0 and comparison.background_changed == 0;
    }

    pub fn differingRegions(comparison: *const ImageComparison) []const DifferingRegion {
        return comparison.regions[0..comparison.region_count];
    }

    /// The largest difference, the pixels beyond their tolerance and, a line
    /// each, the regions they fall in.
    pub fn format(comparison: ImageComparison, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("largest difference {d} at ({d}, {d}), the reference's {s}; {d} pixels beyond their tolerance, first at {any}; {d} pixels of the background changed", .{
            comparison.largest_difference,
            comparison.largest_difference_at[0],
            comparison.largest_difference_at[1],
            comparison.largest_difference_kind.description(),
            comparison.beyond_tolerance,
            comparison.first_beyond,
            comparison.background_changed,
        });
        for (comparison.differingRegions()) |region| {
            const kind_description = if (region.kind) |kind| kind.description() else "background";
            try writer.print("\n  {s}, {s}: {d} pixels, largest difference {d}, x {d} to {d}, y {d} to {d}", .{
                if (region.area.len == 0) "outside the areas" else region.area,
                kind_description,
                region.count,
                region.largest_difference,
                region.bounds.left,
                region.bounds.right,
                region.bounds.top,
                region.bounds.bottom,
            });
        }
        if (comparison.regions_left_out > 0) try writer.print("\n  and {d} regions more", .{comparison.regions_left_out});
    }

    fn add(comparison: *ImageComparison, area: ?usize, areas: []const SnapshotRegion, kind: ?PixelKind, difference: f32, x: u32, y: u32) void {
        const name = if (area) |index| areas[index].name else "";
        for (comparison.regions[0..comparison.region_count]) |*region| {
            if (region.kind != kind or !std.mem.eql(u8, region.area, name)) continue;
            region.count += 1;
            region.largest_difference = @max(region.largest_difference, difference);
            region.bounds = region.bounds.including(x, y);
            return;
        }
        if (comparison.region_count == max_differing_regions) {
            comparison.regions_left_out += 1;
            return;
        }
        comparison.regions[comparison.region_count] = .{ .area = name, .kind = kind, .count = 1, .largest_difference = difference, .bounds = .{ .left = x, .top = y, .right = x, .bottom = y } };
        comparison.region_count += 1;
    }
};

/// The colors of `writeDiff`: what matches, dimmed; what differs within its
/// tolerance; what differs beyond it; and what the reference left alone
/// that changed.
pub const diff_colors = struct {
    pub const within_tolerance: [4]u8 = .{ 255, 192, 0, 255 };
    pub const beyond_tolerance: [4]u8 = .{ 255, 0, 0, 255 };
    pub const background_changed: [4]u8 = .{ 255, 0, 255, 255 };

    fn matching(texel: [4]u8) [4]u8 {
        const grey: u8 = @intCast((@as(u32, texel[0]) + texel[1] + texel[2]) / 12);
        return .{ grey, grey, grey, 255 };
    }
};

/// `drawn` against `expected`, two images of `size` whose texels are 8 bits
/// a channel, premultiplied, the top row first, each pixel the reference
/// drew within the tolerance of the kinds that drew it, and each it drew
/// nothing on equal. `reference` has `fn kindsAt(self, x, y)`, as
/// `kindsOf` takes it. `areas` are rectangles in layout units, `scale`
/// pixels to a unit, which name where the pixels beyond tolerance fall.
/// When `diff` is given, it holds `size`'s texels, and each is set to its
/// `diff_colors`.
///
/// ```zig
/// const comparison = zui_testing.compareImages(&reference, .{ 640, 384 }, drawn, expected, &regions, .{ 1, 1 }, diff);
/// if (!comparison.passes()) std.debug.print("{f}\n", .{comparison});
/// ```
pub fn compareImages(reference: anytype, size: [2]u32, drawn: []const [4]u8, expected: []const [4]u8, areas: []const SnapshotRegion, scale: [2]f32, diff: ?[][4]u8) ImageComparison {
    std.debug.assert(drawn.len >= @as(usize, size[0]) * size[1] and expected.len >= @as(usize, size[0]) * size[1]);
    var comparison: ImageComparison = .{};
    for (0..size[1]) |row| for (0..size[0]) |column| {
        const x: u32 = @intCast(column);
        const y: u32 = @intCast(row);
        const index = row * size[0] + column;
        const found = drawn[index];
        const wanted = expected[index];
        const kinds, const topmost = reference_comparison.kindsOf(reference.kindsAt(x, y));
        var verdict: [4]u8 = diff_colors.matching(wanted);
        if (kinds.count() == 0) {
            if (!std.mem.eql(u8, &found, &wanted)) {
                comparison.background_changed += 1;
                comparison.add(areaHolding(areas, scale, x, y), areas, null, largestChannelDifference(found, wanted), x, y);
                verdict = diff_colors.background_changed;
            }
            if (diff) |image| image[index] = verdict;
            continue;
        }
        const difference = reference_comparison.levelDifference(reference_comparison.encodedLevels(colorOf(found)), reference_comparison.encodedLevels(colorOf(wanted)));
        if (difference > comparison.largest_difference) {
            comparison.largest_difference = difference;
            comparison.largest_difference_at = .{ x, y };
            comparison.largest_difference_kind = topmost;
        }
        if (difference > @as(f32, @floatFromInt(reference_comparison.toleranceOf(kinds)))) {
            comparison.beyond_tolerance += 1;
            if (comparison.first_beyond == null) comparison.first_beyond = .{ x, y };
            comparison.add(areaHolding(areas, scale, x, y), areas, topmost, difference, x, y);
            verdict = diff_colors.beyond_tolerance;
        } else if (!std.mem.eql(u8, &found, &wanted)) {
            verdict = diff_colors.within_tolerance;
        }
        if (diff) |image| image[index] = verdict;
    };
    return comparison;
}

fn largestChannelDifference(found: [4]u8, wanted: [4]u8) f32 {
    return reference_comparison.levelDifference(reference_comparison.encodedLevels(colorOf(found)), reference_comparison.encodedLevels(colorOf(wanted)));
}

fn areaHolding(areas: []const SnapshotRegion, scale: [2]f32, x: u32, y: u32) ?usize {
    const center_x = (@as(f32, @floatFromInt(x)) + 0.5) / scale[0];
    const center_y = (@as(f32, @floatFromInt(y)) + 0.5) / scale[1];
    for (areas, 0..) |area, index| {
        const rect = area.rect;
        if (center_x >= rect.x and center_x < rect.x + rect.width and center_y >= rect.y and center_y < rect.y + rect.height) return index;
    }
    return null;
}

fn colorOf(texel: [4]u8) zui.Color {
    return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
}

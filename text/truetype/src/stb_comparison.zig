const std = @import("std");
const stbtt = @import("stb_truetype");
const zui_glyphs = @import("zui_glyphs");
const zui_fonts = @import("zui_fonts");
const Face = @import("face.zig").Face;
const StbFace = @import("stb_face.zig").Face;

const bundled = [_]struct { name: []const u8, data: []const u8 }{
    .{ .name = "Atkinson Hyperlegible Regular", .data = zui_fonts.atkinson_hyperlegible_regular },
    .{ .name = "Atkinson Hyperlegible Bold", .data = zui_fonts.atkinson_hyperlegible_bold },
    .{ .name = "Atkinson Hyperlegible Italic", .data = zui_fonts.atkinson_hyperlegible_italic },
    .{ .name = "Atkinson Hyperlegible Bold Italic", .data = zui_fonts.atkinson_hyperlegible_bold_italic },
    .{ .name = "Liberation Mono", .data = zui_fonts.liberation_mono_regular },
    .{ .name = "Tabler Icons", .data = zui_fonts.tabler_icons },
};
const pixel_sizes = [_]f32{ 8, 11, 13, 16, 24, 48, zui_glyphs.max_pixel_size };
const max_side = 2 * zui_glyphs.max_pixel_size;

test "the Zig face reads and draws every bundled font as stb_truetype does" {
    if (@import("builtin").os.tag == .freestanding) return;
    const gpa = std.testing.allocator;
    const zig_coverage = try gpa.alloc(u8, max_side * max_side);
    defer gpa.free(zig_coverage);
    const stb_coverage = try gpa.alloc(u8, max_side * max_side);
    defer gpa.free(stb_coverage);
    const scratch = try gpa.alignedAlloc(u8, .@"16", 256 * 1024);
    defer gpa.free(scratch);

    for (bundled) |font| {
        const zig_face: Face = try .init(font.data);
        const stb_face: StbFace = try .init(font.data);
        try std.testing.expectEqual(stb_face.metrics, zig_face.metrics);
        var mapped: u32 = 0;
        for (0..0x110000) |codepoint_index| {
            const codepoint: u21 = @intCast(codepoint_index);
            const glyph = stb_face.glyphIndex(codepoint);
            try std.testing.expectEqual(glyph, zig_face.glyphIndex(codepoint));
            if (glyph != 0) mapped += 1;
            if (glyph != 0 or codepoint < 0x3000) try std.testing.expectEqual(stb_face.advance(codepoint), zig_face.advance(codepoint));
        }
        var histogram = [_]u64{0} ** 256;
        var rasters: u64 = 0;
        var worst_mean: f64 = 0;
        var worst_glyph: u32 = 0;
        var worst_total_share: f64 = 0;
        const glyph_count = zig_face.font.glyph_count;
        for (0..glyph_count + 2) |glyph_index| {
            const glyph: u32 = @intCast(glyph_index);
            var advance_width: c_int = 0;
            var left_side_bearing: c_int = 0;
            stbtt.stbtt_GetGlyphHMetrics(&stb_face.info, @intCast(@min(glyph, glyph_count - 1)), &advance_width, &left_side_bearing);
            try std.testing.expectEqual(advance_width, zig_face.font.advanceWidth(glyph));
            for (pixel_sizes) |pixel_size| {
                const box = stb_face.glyphBox(glyph, pixel_size);
                try std.testing.expectEqual(box, zig_face.glyphBox(glyph, pixel_size));
                if (box.width == 0 or box.height == 0 or box.width > max_side or box.height > max_side) continue;
                const pixels = box.width * box.height;
                @memset(zig_coverage[0..pixels], 0);
                @memset(stb_coverage[0..pixels], 0);
                try std.testing.expect(stb_face.rasterize(glyph, pixel_size, box, stb_coverage, box.width, scratch));
                try std.testing.expect(zig_face.rasterize(glyph, pixel_size, box, zig_coverage, box.width, scratch));
                var difference_sum: u64 = 0;
                var zig_total: u64 = 0;
                var stb_total: u64 = 0;
                for (zig_coverage[0..pixels], stb_coverage[0..pixels]) |zig_pixel, stb_pixel| {
                    const difference = @max(zig_pixel, stb_pixel) - @min(zig_pixel, stb_pixel);
                    histogram[difference] += 1;
                    difference_sum += difference;
                    zig_total += zig_pixel;
                    stb_total += stb_pixel;
                }
                rasters += 1;
                const mean = @as(f64, @floatFromInt(difference_sum)) / @as(f64, @floatFromInt(pixels));
                if (mean > worst_mean) {
                    worst_mean = mean;
                    worst_glyph = glyph;
                }
                if (stb_total > 0) {
                    const share = @abs(@as(f64, @floatFromInt(zig_total)) - @as(f64, @floatFromInt(stb_total))) / @as(f64, @floatFromInt(stb_total));
                    worst_total_share = @max(worst_total_share, share);
                }
            }
        }
        var max_difference: usize = 0;
        var total_pixels: u64 = 0;
        for (histogram, 0..) |count, difference| {
            total_pixels += count;
            if (count != 0) max_difference = difference;
        }
        const within_two = histogram[0] + histogram[1] + histogram[2];
        try std.testing.expect(@as(f64, @floatFromInt(within_two)) >= 0.98 * @as(f64, @floatFromInt(total_pixels)));
        try std.testing.expect(worst_mean <= 3.5);
        try std.testing.expect(worst_total_share <= 0.04);
        std.debug.print("{s}: {d} glyphs, {d} codepoints mapped, {d} rasters, {d} pixels; max |difference| {d}; pixels differing by 0: {d}, 1: {d}, 2: {d}, 3-4: {d}, 5-8: {d}, more: {d}; worst glyph mean {d:.4} (glyph {d}); worst total coverage difference {d:.5}\n", .{
            font.name,            glyph_count,         mapped,       rasters,      total_pixels,
            max_difference,       histogram[0],        histogram[1], histogram[2], histogram[3] + histogram[4],
            sum(histogram[5..9]), sum(histogram[9..]), worst_mean,   worst_glyph,  worst_total_share,
        });
    }
}

fn sum(counts: []const u64) u64 {
    var total: u64 = 0;
    for (counts) |count| total += count;
    return total;
}

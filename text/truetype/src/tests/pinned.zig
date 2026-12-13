const std = @import("std");
const zui_fonts = @import("zui_fonts");
const Face = @import("../face.zig").Face;
const GlyphBox = @import("zui_glyphs").GlyphBox;

const Pin = struct {
    font: []const u8,
    codepoint: u21,
    pixel_size: f32,
    glyph: u32,
    advance: f32,
    box: GlyphBox,
    stb_coverage_total: u64,
};

/// As stb_truetype read and drew them before the face replaced it.
const pins = [_]Pin{
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x41, .pixel_size = 11, .glyph = 15, .advance = 626, .box = .{ .offset_from_pen = .{ 0, -6 }, .width = 6, .height = 6 }, .stb_coverage_total = 2877 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x41, .pixel_size = 16, .glyph = 15, .advance = 626, .box = .{ .offset_from_pen = .{ 0, -9 }, .width = 8, .height = 9 }, .stb_coverage_total = 6085 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x41, .pixel_size = 48, .glyph = 15, .advance = 626, .box = .{ .offset_from_pen = .{ 0, -26 }, .width = 24, .height = 26 }, .stb_coverage_total = 54763 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x67, .pixel_size = 11, .glyph = 47, .advance = 560, .box = .{ .offset_from_pen = .{ 0, -5 }, .width = 5, .height = 7 }, .stb_coverage_total = 2969 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x67, .pixel_size = 16, .glyph = 47, .advance = 560, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 7, .height = 10 }, .stb_coverage_total = 6291 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x67, .pixel_size = 48, .glyph = 47, .advance = 560, .box = .{ .offset_from_pen = .{ 1, -20 }, .width = 18, .height = 28 }, .stb_coverage_total = 56653 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6f, .pixel_size = 11, .glyph = 55, .advance = 552, .box = .{ .offset_from_pen = .{ 0, -5 }, .width = 5, .height = 6 }, .stb_coverage_total = 2181 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6f, .pixel_size = 16, .glyph = 55, .advance = 552, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 7, .height = 8 }, .stb_coverage_total = 4612 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6f, .pixel_size = 48, .glyph = 55, .advance = 552, .box = .{ .offset_from_pen = .{ 1, -20 }, .width = 19, .height = 21 }, .stb_coverage_total = 41488 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6c, .pixel_size = 11, .glyph = 52, .advance = 239, .box = .{ .offset_from_pen = .{ 0, -6 }, .width = 2, .height = 6 }, .stb_coverage_total = 1199 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6c, .pixel_size = 16, .glyph = 52, .advance = 239, .box = .{ .offset_from_pen = .{ 0, -9 }, .width = 3, .height = 9 }, .stb_coverage_total = 2541 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x6c, .pixel_size = 48, .glyph = 52, .advance = 239, .box = .{ .offset_from_pen = .{ 2, -26 }, .width = 7, .height = 26 }, .stb_coverage_total = 22825 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x40, .pixel_size = 11, .glyph = 111, .advance = 780, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 7, .height = 8 }, .stb_coverage_total = 3723 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x40, .pixel_size = 16, .glyph = 111, .advance = 780, .box = .{ .offset_from_pen = .{ 0, -9 }, .width = 10, .height = 10 }, .stb_coverage_total = 7873 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x40, .pixel_size = 48, .glyph = 111, .advance = 780, .box = .{ .offset_from_pen = .{ 1, -27 }, .width = 28, .height = 28 }, .stb_coverage_total = 70842 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0xe9, .pixel_size = 11, .glyph = 209, .advance = 539, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 5, .height = 8 }, .stb_coverage_total = 2424 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0xe9, .pixel_size = 16, .glyph = 209, .advance = 539, .box = .{ .offset_from_pen = .{ 0, -10 }, .width = 7, .height = 11 }, .stb_coverage_total = 5126 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0xe9, .pixel_size = 48, .glyph = 209, .advance = 539, .box = .{ .offset_from_pen = .{ 1, -28 }, .width = 19, .height = 29 }, .stb_coverage_total = 46628 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x2014, .pixel_size = 11, .glyph = 173, .advance = 800, .box = .{ .offset_from_pen = .{ 0, -3 }, .width = 7, .height = 2 }, .stb_coverage_total = 1135 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x2014, .pixel_size = 16, .glyph = 173, .advance = 800, .box = .{ .offset_from_pen = .{ 0, -4 }, .width = 10, .height = 2 }, .stb_coverage_total = 2408 },
    .{ .font = zui_fonts.atkinson_hyperlegible_regular, .codepoint = 0x2014, .pixel_size = 48, .glyph = 173, .advance = 800, .box = .{ .offset_from_pen = .{ 1, -12 }, .width = 29, .height = 4 }, .stb_coverage_total = 21679 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x41, .pixel_size = 11, .glyph = 36, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 6, .height = 7 }, .stb_coverage_total = 3171 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x41, .pixel_size = 16, .glyph = 36, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -10 }, .width = 9, .height = 10 }, .stb_coverage_total = 6713 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x41, .pixel_size = 48, .glyph = 36, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -28 }, .width = 26, .height = 28 }, .stb_coverage_total = 60414 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x67, .pixel_size = 11, .glyph = 74, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -6 }, .width = 5, .height = 9 }, .stb_coverage_total = 3623 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x67, .pixel_size = 16, .glyph = 74, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -8 }, .width = 8, .height = 11 }, .stb_coverage_total = 7670 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x67, .pixel_size = 48, .glyph = 74, .advance = 1229, .box = .{ .offset_from_pen = .{ 2, -23 }, .width = 20, .height = 32 }, .stb_coverage_total = 71676 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6f, .pixel_size = 11, .glyph = 82, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -6 }, .width = 6, .height = 7 }, .stb_coverage_total = 2454 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6f, .pixel_size = 16, .glyph = 82, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -8 }, .width = 8, .height = 9 }, .stb_coverage_total = 5195 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6f, .pixel_size = 48, .glyph = 82, .advance = 1229, .box = .{ .offset_from_pen = .{ 2, -23 }, .width = 21, .height = 24 }, .stb_coverage_total = 50729 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6c, .pixel_size = 11, .glyph = 79, .advance = 1229, .box = .{ .offset_from_pen = .{ 1, -8 }, .width = 5, .height = 8 }, .stb_coverage_total = 2022 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6c, .pixel_size = 16, .glyph = 79, .advance = 1229, .box = .{ .offset_from_pen = .{ 1, -11 }, .width = 7, .height = 11 }, .stb_coverage_total = 4270 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x6c, .pixel_size = 48, .glyph = 79, .advance = 1229, .box = .{ .offset_from_pen = .{ 5, -31 }, .width = 19, .height = 31 }, .stb_coverage_total = 38730 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x40, .pixel_size = 11, .glyph = 35, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -8 }, .width = 6, .height = 10 }, .stb_coverage_total = 4631 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x40, .pixel_size = 16, .glyph = 35, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -11 }, .width = 9, .height = 13 }, .stb_coverage_total = 9762 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x40, .pixel_size = 48, .glyph = 35, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -31 }, .width = 25, .height = 37 }, .stb_coverage_total = 88963 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0xe9, .pixel_size = 11, .glyph = 171, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 6, .height = 8 }, .stb_coverage_total = 2906 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0xe9, .pixel_size = 16, .glyph = 171, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -11 }, .width = 8, .height = 12 }, .stb_coverage_total = 6146 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0xe9, .pixel_size = 48, .glyph = 171, .advance = 1229, .box = .{ .offset_from_pen = .{ 2, -31 }, .width = 21, .height = 32 }, .stb_coverage_total = 59553 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x416, .pixel_size = 11, .glyph = 966, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 6, .height = 7 }, .stb_coverage_total = 3957 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x416, .pixel_size = 16, .glyph = 966, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -10 }, .width = 9, .height = 10 }, .stb_coverage_total = 8377 },
    .{ .font = zui_fonts.liberation_mono_regular, .codepoint = 0x416, .pixel_size = 48, .glyph = 966, .advance = 1229, .box = .{ .offset_from_pen = .{ 0, -28 }, .width = 26, .height = 28 }, .stb_coverage_total = 75406 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xea5f, .pixel_size = 11, .glyph = 10, .advance = 1000, .box = .{ .offset_from_pen = .{ 0, -7 }, .width = 9, .height = 7 }, .stb_coverage_total = 1937 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xea5f, .pixel_size = 16, .glyph = 10, .advance = 1000, .box = .{ .offset_from_pen = .{ 0, -10 }, .width = 13, .height = 10 }, .stb_coverage_total = 4091 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xea5f, .pixel_size = 48, .glyph = 10, .advance = 1000, .box = .{ .offset_from_pen = .{ 0, -28 }, .width = 39, .height = 28 }, .stb_coverage_total = 36772 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xeb54, .pixel_size = 11, .glyph = 0, .advance = 0, .box = .{ .offset_from_pen = .{ 0, 0 }, .width = 0, .height = 0 }, .stb_coverage_total = 0 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xeb54, .pixel_size = 16, .glyph = 0, .advance = 0, .box = .{ .offset_from_pen = .{ 0, 0 }, .width = 0, .height = 0 }, .stb_coverage_total = 0 },
    .{ .font = zui_fonts.tabler_icons, .codepoint = 0xeb54, .pixel_size = 48, .glyph = 0, .advance = 0, .box = .{ .offset_from_pen = .{ 0, 0 }, .width = 0, .height = 0 }, .stb_coverage_total = 0 },
};

/// Coverage is exact where stb_truetype's scanlines approximate edges that
/// cross several pixels of a row, which moved no bundled glyph's total by
/// more than this share.
const coverage_total_tolerance = 0.04;

test "glyphs are indexed, advanced, boxed and covered as stb_truetype did" {
    const scratch = try std.testing.allocator.alignedAlloc(u8, .@"16", 256 * 1024);
    defer std.testing.allocator.free(scratch);
    var coverage: [64 * 64]u8 = undefined;
    for (pins) |pin| {
        const face: Face = try .init(pin.font);
        const glyph = face.glyphIndex(pin.codepoint);
        try std.testing.expectEqual(pin.glyph, glyph);
        try std.testing.expectEqual(pin.advance, face.advance(pin.codepoint));
        const box = face.glyphBox(glyph, pin.pixel_size);
        try std.testing.expectEqual(pin.box, box);
        try std.testing.expect(face.rasterize(glyph, pin.pixel_size, box, &coverage, box.width, scratch));
        var total: u64 = 0;
        for (coverage[0 .. box.width * box.height]) |pixel| total += pixel;
        const expected: f64 = @floatFromInt(pin.stb_coverage_total);
        try std.testing.expectApproxEqAbs(expected, @as(f64, @floatFromInt(total)), coverage_total_tolerance * expected);
    }
}

fn rasterized(face: *const Face, codepoint: u21, pixel_size: f32, coverage: []u8, scratch: []align(16) u8) !GlyphBox {
    const glyph = face.glyphIndex(codepoint);
    const box = face.glyphBox(glyph, pixel_size);
    try std.testing.expect(face.rasterize(glyph, pixel_size, box, coverage, box.width, scratch));
    return box;
}

test "an o is hollow and an l is solid down its middle" {
    const scratch = try std.testing.allocator.alignedAlloc(u8, .@"16", 256 * 1024);
    defer std.testing.allocator.free(scratch);
    var coverage: [64 * 64]u8 = undefined;
    for ([_][]const u8{ zui_fonts.atkinson_hyperlegible_regular, zui_fonts.liberation_mono_regular }) |font| {
        const face: Face = try .init(font);
        const o = try rasterized(&face, 'o', 48, &coverage, scratch);
        try std.testing.expectEqual(0, coverage[(o.height / 2) * o.width + o.width / 2]);
        try std.testing.expectEqual(255, std.mem.max(u8, coverage[(o.height / 2) * o.width ..][0..o.width]));
    }
    const face: Face = try .init(zui_fonts.atkinson_hyperlegible_regular);
    const l = try rasterized(&face, 'l', 48, &coverage, scratch);
    for (2..l.height - 2) |row| try std.testing.expectEqual(255, std.mem.max(u8, coverage[row * l.width ..][0..l.width]));
}

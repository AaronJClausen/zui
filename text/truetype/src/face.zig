const std = @import("std");
const zui_glyphs = @import("zui_glyphs");
const zui_fonts = @import("zui_fonts");
const sfnt = @import("sfnt.zig");
const outline = @import("outline.zig");
const raster = @import("raster.zig");
const FontMetrics = zui_glyphs.FontMetrics;
const GlyphBox = zui_glyphs.GlyphBox;
const GlyphId = zui_glyphs.GlyphId;

/// One TrueType font, read in place, with what measuring needs most read
/// once. Every read of the font's bytes is checked against their end, so
/// bytes that are not a font are refused or drawn blank, never read past.
/// Measuring and rasterizing only read it, so both are safe from many
/// threads at once.
pub const Face = struct {
    font: sfnt.Font,
    metrics: FontMetrics,
    ascii_advances: [128]f32,
    ascii_glyphs: [128]GlyphId,
    /// Of the font's bytes and its number in its collection, for a text's
    /// fingerprint.
    content_hash: u64,

    /// The font in `data`, or the first of a collection's. `data` must
    /// outlive the face.
    pub fn init(data: []const u8) error{InvalidFont}!Face {
        return initInCollection(data, 0);
    }

    /// The font numbered `face_index` of the collection in `data`, which
    /// must outlive the face; a font that is not in a collection is
    /// numbered 0. An index past the collection's last font is
    /// `error.InvalidFont`.
    pub fn initInCollection(data: []const u8, face_index: u32) error{InvalidFont}!Face {
        var face: Face = undefined;
        face.font = try .init(data, face_index);
        const ascent: f32 = @floatFromInt(face.font.ascent);
        const descent: f32 = @floatFromInt(face.font.descent);
        if (ascent - descent <= 0) return error.InvalidFont;
        const heights = typographicHeightsOf(&face.font, ascent);
        face.metrics = .{
            .ascent = ascent,
            .descent = descent,
            .line_gap = @floatFromInt(face.font.line_gap),
            .x_height = heights.x_height,
            .cap_height = heights.cap_height,
        };
        for (0..128) |codepoint| {
            face.ascii_glyphs[codepoint] = face.font.glyphIndex(@intCast(codepoint));
            face.ascii_advances[codepoint] = @floatFromInt(face.font.advanceWidth(face.ascii_glyphs[codepoint]));
        }
        face.content_hash = std.hash.Wyhash.hash(face_index, data);
        return face;
    }

    /// How many fonts `data` holds: 1 for a font, a collection's count, and
    /// 0 for bytes that are not a TrueType font or collection.
    pub fn countIn(data: []const u8) u32 {
        return sfnt.fontCount(data);
    }

    pub fn glyphIndex(self: *const Face, codepoint: u21) GlyphId {
        if (codepoint < 128) return self.ascii_glyphs[codepoint];
        return self.font.glyphIndex(codepoint);
    }

    /// In font units.
    pub fn advance(self: *const Face, codepoint: u21) f32 {
        if (codepoint < 128) return self.ascii_advances[codepoint];
        return @floatFromInt(self.font.advanceWidth(self.glyphIndex(codepoint)));
    }

    /// For the glyph rasterized so the font's ascent minus descent spans
    /// `pixel_size` pixels: every pixel its bounding box touches.
    pub fn glyphBox(self: *const Face, glyph: GlyphId, pixel_size: f32) GlyphBox {
        const scale = self.metrics.scaleFor(pixel_size);
        if (!(scale > 0) or !std.math.isFinite(scale)) return .{};
        const bounds = self.font.glyphBounds(glyph) orelse return .{};
        const left = pixelOf(@floor(@as(f32, @floatFromInt(bounds.x_min)) * scale));
        const top = pixelOf(@floor(@as(f32, @floatFromInt(-@as(i32, bounds.y_max))) * scale));
        const right = pixelOf(@ceil(@as(f32, @floatFromInt(bounds.x_max)) * scale));
        const bottom = pixelOf(@ceil(@as(f32, @floatFromInt(-@as(i32, bounds.y_min))) * scale));
        return .{ .offset_from_pen = .{ left, top }, .width = @intCast(@max(0, right - left)), .height = @intCast(@max(0, bottom - top)) };
    }

    /// Writes the glyph's coverage in `box`, one byte per pixel, `stride`
    /// bytes per row, with memory only from `scratch`. False, with the
    /// glyph left blank, when `scratch` ran out or the glyph's outline is
    /// malformed.
    pub fn rasterize(self: *const Face, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        std.debug.assert(stride >= box.width and coverage.len >= stride * box.height);
        if (box.width == 0 or box.height == 0) return true;
        if (self.rasterizeOutline(glyph, pixel_size, box, coverage, stride, scratch)) return true;
        for (0..box.height) |row| @memset(coverage[row * stride ..][0..box.width], 0);
        return false;
    }

    fn rasterizeOutline(self: *const Face, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        const scale = self.metrics.scaleFor(pixel_size);
        if (!(scale > 0) or !std.math.isFinite(scale)) return false;
        const size = outline.sizeOf(&self.font, glyph) catch return false;
        var fixed: std.heap.FixedBufferAllocator = .init(scratch);
        const allocator = fixed.allocator();
        const points = allocator.alloc(outline.Point, size.points) catch return false;
        const contour_ends = allocator.alloc(u32, size.contours) catch return false;
        const free_cells = (scratch.len - std.mem.alignForward(usize, fixed.end_index, @alignOf(f32))) / @sizeOf(f32);
        const band_rows = @min(box.height, free_cells / raster.cellsPerRow(box.width));
        if (band_rows == 0) return false;
        const cells = allocator.alloc(f32, band_rows * raster.cellsPerRow(box.width)) catch return false;
        const decoded = outline.decode(&self.font, glyph, points, contour_ends) catch return false;
        const placement: raster.Placement = .{ .scale = scale, .origin = .{ @floatFromInt(box.offset_from_pen[0]), @floatFromInt(box.offset_from_pen[1]) } };
        raster.fill(decoded, placement, box.width, box.height, coverage, stride, cells);
        return true;
    }
};

const furthest_pixel = 1 << 24;

fn pixelOf(coordinate: f32) i32 {
    return @intFromFloat(std.math.clamp(coordinate, -furthest_pixel, furthest_pixel));
}

const TypographicHeights = struct { x_height: f32, cap_height: f32 };

/// The OS/2 table's, which version 2 and later carry; else the tops of the
/// `x` and `H` glyphs; else shares of the ascent typical of text faces.
fn typographicHeightsOf(font: *const sfnt.Font, ascent: f32) TypographicHeights {
    if (os2HeightsOf(font.os2)) |heights| return heights;
    const estimated_from_ascent = heightsEstimatedFromAscent(ascent);
    return .{
        .x_height = glyphTopOf(font, 'x') orelse estimated_from_ascent.x_height,
        .cap_height = glyphTopOf(font, 'H') orelse estimated_from_ascent.cap_height,
    };
}

const os2_version_with_heights = 2;
const os2_x_height_offset = 86;
const os2_cap_height_offset = 88;

fn os2HeightsOf(os2: ?[]const u8) ?TypographicHeights {
    const table = os2 orelse return null;
    if ((sfnt.readInt(u16, table, 0) orelse return null) < os2_version_with_heights) return null;
    const x_height = sfnt.readInt(i16, table, os2_x_height_offset) orelse return null;
    const cap_height = sfnt.readInt(i16, table, os2_cap_height_offset) orelse return null;
    if (x_height <= 0 or cap_height <= 0) return null;
    return .{ .x_height = @floatFromInt(x_height), .cap_height = @floatFromInt(cap_height) };
}

fn glyphTopOf(font: *const sfnt.Font, codepoint: u8) ?f32 {
    const glyph = font.glyphIndex(codepoint);
    if (glyph == 0) return null;
    const bounds = font.glyphBounds(glyph) orelse return null;
    if (bounds.y_max <= 0) return null;
    return @floatFromInt(bounds.y_max);
}

fn heightsEstimatedFromAscent(ascent: f32) TypographicHeights {
    return .{ .x_height = 0.55 * ascent, .cap_height = 0.75 * ascent };
}

fn expectHeights(expected_x_height: f32, expected_cap_height: f32, font: []const u8) !void {
    const face: Face = try .init(font);
    try std.testing.expectEqual(expected_x_height, face.metrics.x_height);
    try std.testing.expectEqual(expected_cap_height, face.metrics.cap_height);
}

test "each bundled face reports the x-height and cap height of its OS/2 table" {
    try expectHeights(496, 668, zui_fonts.atkinson_hyperlegible_regular);
    try expectHeights(496, 668, zui_fonts.atkinson_hyperlegible_bold);
    try expectHeights(1082, 1349, zui_fonts.liberation_mono_regular);
}

test "a face whose OS/2 table predates the heights takes them from the tops of x and H" {
    for ([_][]const u8{ zui_fonts.atkinson_hyperlegible_regular, zui_fonts.liberation_mono_regular }) |bundled| {
        const font = try std.testing.allocator.dupe(u8, bundled);
        defer std.testing.allocator.free(font);
        const from_os2: Face = try .init(bundled);
        const os2_start = @intFromPtr(from_os2.font.os2.?.ptr) - @intFromPtr(bundled.ptr);
        std.mem.writeInt(u16, font[os2_start..][0..2], 1, .big);

        const estimated: Face = try .init(font);
        try std.testing.expectEqual(null, os2HeightsOf(estimated.font.os2));
        try std.testing.expectEqual(glyphTopOf(&estimated.font, 'x').?, estimated.metrics.x_height);
        try std.testing.expectEqual(glyphTopOf(&estimated.font, 'H').?, estimated.metrics.cap_height);
        try std.testing.expectApproxEqRel(from_os2.metrics.x_height, estimated.metrics.x_height, 0.03);
        try std.testing.expectApproxEqRel(from_os2.metrics.cap_height, estimated.metrics.cap_height, 0.03);
    }
}

test "a face with neither the heights nor an x or H estimates them from its ascent" {
    try std.testing.expectEqual(TypographicHeights{ .x_height = 550, .cap_height = 750 }, heightsEstimatedFromAscent(1000));
    try std.testing.expectEqual(null, os2HeightsOf("too short"));
    const face: Face = try .init(zui_fonts.atkinson_hyperlegible_regular);
    try std.testing.expectEqual(null, glyphTopOf(&face.font, ' '));
}

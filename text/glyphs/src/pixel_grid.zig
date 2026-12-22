const std = @import("std");
const layout_ = @import("layout.zig");
const Layout = layout_.Layout;
const layOut = layout_.layOut;
const measure = layout_.measure;
const FontMetrics = @import("fonts.zig").FontMetrics;
const DecorationMetrics = @import("fonts.zig").DecorationMetrics;

/// Text drawn larger than this many pixels is rasterized at this size and
/// scaled up.
pub const max_pixel_size = 160;

/// Text is rasterized at its size in physical pixels, so it is drawn one
/// texel per pixel, up to `max_pixel_size`.
pub fn rasterPixelSize(size: f32, pixels_per_unit: f32) u16 {
    return @intFromFloat(std.math.clamp(@round(size * pixels_per_unit), 1, max_pixel_size));
}

pub fn snapToPixel(value: f32, pixels_per_unit: f32) f32 {
    return @round(value * pixels_per_unit) / pixels_per_unit;
}

/// A rectangle by its edges, in layout units or texture coordinates.
pub const Edges = struct {
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,
};

/// Where a glyph is drawn, in layout units, and the part of the atlas it
/// shows, in texture coordinates from 0 to 1.
pub const GlyphQuad = struct {
    position: Edges,
    texture: Edges,
};

/// How a run in one style and at one scale sits on the pixel grid,
/// wherever it is drawn.
pub const RunMetrics = struct {
    pixel_size: u16,
    units_per_raster_pixel: f32,
    /// The font's ascent and the height of its glyph box, in layout units.
    ascent: f32,
    glyph_box_height: f32,

    pub fn of(metrics: FontMetrics, size: f32, pixels_per_unit: f32) RunMetrics {
        const pixel_size = rasterPixelSize(size, pixels_per_unit);
        const scale = metrics.scaleFor(size);
        return .{
            .pixel_size = pixel_size,
            .units_per_raster_pixel = size / @as(f32, @floatFromInt(pixel_size)),
            .ascent = metrics.ascent * scale,
            .glyph_box_height = (metrics.ascent - metrics.descent) * scale,
        };
    }

    /// The baseline of the run's glyph box centred down `bounds`, on a
    /// whole pixel.
    pub fn baselineIn(self: RunMetrics, bounds: anytype, pixels_per_unit: f32) f32 {
        return snapToPixel(bounds.y + (bounds.height - self.glyph_box_height) / 2 + self.ascent, pixels_per_unit);
    }
};

/// A glyph of an atlas, its pen `pen_x` layout units along its run's
/// baseline from the run's start.
pub fn PlacedGlyph(comptime AtlasGlyph: type) type {
    return struct {
        pen_x: f32,
        glyph: AtlasGlyph,
    };
}

/// Where an atlas's `glyph` is drawn, its pen `pen_x` units along a run that
/// starts at `origin_x`, and the texels it shows. The quad reaches half a
/// texel past the coverage into the blank texels between glyphs, so a
/// filtered sample at its edge is blank and a pixel centred on a turned or
/// scaled glyph's edge looks the same whether a rasterizer counts it in or out.
pub fn glyphQuadAt(comptime atlas_side: u32, glyph: anytype, pen_x: f32, origin_x: f32, baseline: f32, units_per_raster_pixel: f32, pixels_per_unit: f32) GlyphQuad {
    const texel: f32 = 1.0 / @as(f32, atlas_side);
    const texture_left = @as(f32, @floatFromInt(glyph.x)) * texel;
    const texture_top = @as(f32, @floatFromInt(glyph.y)) * texel;
    return .{
        .position = glyphPositionAt(glyph, pen_x, origin_x, baseline, units_per_raster_pixel, pixels_per_unit),
        .texture = .{
            .left = texture_left - 0.5 * texel,
            .top = texture_top - 0.5 * texel,
            .right = texture_left + (@as(f32, @floatFromInt(glyph.width)) + 0.5) * texel,
            .bottom = texture_top + (@as(f32, @floatFromInt(glyph.height)) + 0.5) * texel,
        },
    };
}

/// The position of `glyphQuadAt`'s quad alone, for a renderer that takes
/// a glyph's texels from the atlas's integers.
pub fn glyphPositionAt(glyph: anytype, pen_x: f32, origin_x: f32, baseline: f32, units_per_raster_pixel: f32, pixels_per_unit: f32) Edges {
    return glyphPositionOf(.of(glyph, units_per_raster_pixel), pen_x, origin_x, baseline, units_per_raster_pixel, pixels_per_unit);
}

/// `glyphPositionAt` of a glyph whose extent is already in layout units.
pub fn glyphPositionOf(extent: GlyphExtent, pen_x: f32, origin_x: f32, baseline: f32, units_per_raster_pixel: f32, pixels_per_unit: f32) Edges {
    const half_texel_units = 0.5 * units_per_raster_pixel;
    const left = snapToPixel(origin_x + pen_x, pixels_per_unit) + extent.left;
    const top = baseline + extent.top;
    return .{
        .left = left - half_texel_units,
        .top = top - half_texel_units,
        .right = left + extent.width + half_texel_units,
        .bottom = top + extent.height + half_texel_units,
    };
}

/// An atlas glyph's offset from its pen and baseline, and its size, in
/// layout units at a run's raster scale.
pub const GlyphExtent = struct {
    left: f32,
    top: f32,
    width: f32,
    height: f32,

    pub fn of(glyph: anytype, units_per_raster_pixel: f32) GlyphExtent {
        return .{
            .left = @as(f32, @floatFromInt(glyph.offset_from_pen[0])) * units_per_raster_pixel,
            .top = @as(f32, @floatFromInt(glyph.offset_from_pen[1])) * units_per_raster_pixel,
            .width = @as(f32, @floatFromInt(glyph.width)) * units_per_raster_pixel,
            .height = @as(f32, @floatFromInt(glyph.height)) * units_per_raster_pixel,
        };
    }
};

/// The quads of a text command's glyphs on the pixel grid, from `next`.
pub fn GlyphQuads(comptime FontSource: type, comptime AtlasType: type) type {
    return struct {
        const Self = @This();

        layout: Layout(FontSource),
        atlas: *const AtlasType,
        origin_x: f32,
        baseline: f32,
        pixel_size: u16,
        units_per_raster_pixel: f32,
        pixels_per_unit: f32,

        /// The next glyph that covers any pixel and is in the atlas, as
        /// `glyphQuadAt` places it.
        pub fn next(self: *Self) ?GlyphQuad {
            const placed = self.nextGlyph() orelse return null;
            return glyphQuadAt(AtlasType.side, placed.glyph, placed.pen_x, self.origin_x, self.baseline, self.units_per_raster_pixel, self.pixels_per_unit);
        }

        pub fn nextGlyph(self: *Self) ?PlacedGlyph(AtlasType.Glyph) {
            while (self.layout.next()) |placed| {
                const glyph = self.atlas.find(.{ .font = placed.font, .pixel_size = self.pixel_size, .codepoint = placed.codepoint }) orelse continue;
                if (glyph.width == 0) continue;
                return .{ .pen_x = placed.pen_x, .glyph = glyph };
            }
            return null;
        }
    };
}

/// A text command's glyphs as `layOut` places them, drawn from `atlas`,
/// which `addFrameGlyphs` filled: the run starts at `bounds.x`, its glyph
/// box is centered down `bounds` with its baseline on a whole pixel, and
/// each glyph starts on a whole pixel. Null when `style.font` is not one of
/// `fonts`, for the renderer to draw in a font of its own.
///
/// ```zig
/// var quads = zui_glyphs.glyphQuads(self.fonts, atlas, line.content, bounds, line.style, pixels_per_unit) orelse return drawOwnFont(line);
/// while (quads.next()) |quad| texturedQuad(quad.position, quad.texture, line.style.color);
/// ```
pub fn glyphQuads(fonts: anytype, atlas: anytype, content: []const u8, bounds: anytype, style: anytype, pixels_per_unit: f32) ?GlyphQuads(@TypeOf(fonts), @typeInfo(@TypeOf(atlas)).pointer.child) {
    const layout = layOut(fonts, content, style, .pixel_grid) orelse return null;
    const run_metrics: RunMetrics = .of(layout.fontMetrics().?, style.size, pixels_per_unit);
    return .{
        .layout = layout,
        .atlas = atlas,
        .origin_x = bounds.x,
        .baseline = run_metrics.baselineIn(bounds, pixels_per_unit),
        .pixel_size = run_metrics.pixel_size,
        .units_per_raster_pixel = run_metrics.units_per_raster_pixel,
        .pixels_per_unit = pixels_per_unit,
    };
}

/// The whole pixels a text command's decoration covers, its edges in pixels,
/// its glyphs drawn where `glyphQuads` puts them: from the run's start to the
/// end of its last glyph before any trailing spaces, without the spacing after
/// it, and at least a pixel thick. Null when `decoration.line` is `none`, the
/// text is blank or `style.font` is not one of `fonts`.
///
/// ```zig
/// const decoration = line.decorationIn(frame.textDecorations());
/// if (zui_glyphs.decorationPixels(fonts, line.content, bounds, line.style, decoration, pixels_per_unit)) |box| fillPixels(box, decoration.color orelse line.style.color);
/// ```
pub fn decorationPixels(fonts: Fonts, content: []const u8, bounds: anytype, style: anytype, decoration: anytype, pixels_per_unit: f32) ?Edges {
    if (decoration.line == .none) return null;
    const decorated = std.mem.trimEnd(u8, content, " ");
    if (decorated.len == 0) return null;
    const metrics = fonts.fontMetrics(style.font) orelse return null;
    const decoration_metrics = fonts.decorationMetrics(style.font).?;
    const width = measure(fonts, decorated, style, .pixel_grid).?[0] - style.letter_spacing;
    const left = @round(bounds.x * pixels_per_unit);
    const right = @round((bounds.x + width) * pixels_per_unit);

    const pixels_per_font_unit = metrics.scaleFor(style.size) * pixels_per_unit;
    const stroke: DecorationMetrics.Stroke = switch (decoration.line) {
        .none => unreachable,
        .underline => decoration_metrics.underline,
        .strike => decoration_metrics.strike,
    };
    const font_thickness = stroke.thickness * pixels_per_font_unit;
    const thickness = @max(1, @round(if (decoration.thickness > 0) decoration.thickness * pixels_per_unit else font_thickness));
    const top_above_baseline = switch (decoration.line) {
        .none => unreachable,
        .underline => stroke.top * pixels_per_font_unit,
        // A stroke of another thickness than the font's keeps its middle.
        .strike => stroke.top * pixels_per_font_unit + (thickness - font_thickness) / 2,
    };
    const run_metrics: RunMetrics = .of(metrics, style.size, pixels_per_unit);
    const baseline = @round(run_metrics.baselineIn(bounds, pixels_per_unit) * pixels_per_unit);
    const top = baseline - @round(top_above_baseline);
    return .{ .left = left, .top = top, .right = @max(left + 1, right), .bottom = top + thickness };
}

const BoxFonts = @import("box_fonts.zig").BoxFonts;
const Fonts = @import("fonts.zig").Fonts;
const Atlas = @import("atlas.zig").Atlas;

test "text is rasterized at its size in physical pixels, up to the largest size" {
    try std.testing.expectEqual(32, rasterPixelSize(16, 2));
    try std.testing.expectEqual(max_pixel_size, rasterPixelSize(400, 1));
    try std.testing.expectEqual(1, rasterPixelSize(0, 1));
    try std.testing.expectEqual(10.5, snapToPixel(10.4, 2));
}

test "a quad's texture edges turn back into its glyph's atlas integers exactly" {
    const side = Atlas(.rg8).side;
    const extremes = [_]Atlas(.rg8).Glyph{
        .{ .x = 0, .y = 0, .width = 1, .height = 1 },
        .{ .x = side - 1, .y = side - 1, .width = Atlas(.rg8).max_raster_side, .height = Atlas(.rg8).max_raster_side },
        .{ .x = 517, .y = 3, .width = 13, .height = 250 },
    };
    for (extremes) |glyph| {
        const texture = glyphQuadAt(side, glyph, 0, 0, 0, 1, 1).texture;
        const texels: [4]u16 = .{
            @intFromFloat(@round(texture.left * side + 0.5)),
            @intFromFloat(@round(texture.top * side + 0.5)),
            @intFromFloat(@round((texture.right - texture.left) * side) - 1),
            @intFromFloat(@round((texture.bottom - texture.top) * side) - 1),
        };
        try std.testing.expectEqual([4]u16{ glyph.x, glyph.y, glyph.width, glyph.height }, texels);
    }
}

test "glyph coverage starts on whole pixels from the run's start, its baseline on a whole pixel, and its quad half a texel wider" {
    const atlas = try Atlas(.rgba8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    const Style = struct { font: u16 = 0, size: f32 = 20, letter_spacing: f32 = 0.3 };
    const pixel_size = rasterPixelSize(20, 2);
    for ("Hi W") |codepoint| _ = try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = pixel_size, .codepoint = codepoint });
    const bounds = .{ .x = 10.3, .y = 5, .width = 100, .height = 30 };
    var quads = glyphQuads(fonts, atlas, "Hi W", bounds, Style{}, 2).?;
    var layout = layOut(fonts, "Hi W", Style{}, .pixel_grid).?;
    var drawn: u32 = 0;
    while (layout.next()) |placed| {
        if (placed.codepoint == ' ') continue;
        const quad = quads.next().?;
        const half_texel_units = 0.5 * quads.units_per_raster_pixel;
        try std.testing.expectEqual(snapToPixel(bounds.x + placed.pen_x, 2), quad.position.left + half_texel_units);
        const coverage_bottom = quad.position.bottom - half_texel_units;
        try std.testing.expectEqual(@round(coverage_bottom * 2), coverage_bottom * 2);
        drawn += 1;
    }
    try std.testing.expectEqual(null, quads.next());
    try std.testing.expectEqual(3, drawn);
    try std.testing.expectEqual(null, glyphQuads(fonts, atlas, "x", bounds, Style{ .font = 9 }, 2));
}

const TestStyle = struct {
    font: u16 = 0,
    size: f32 = 20,
    letter_spacing: f32 = 0,
};

const TestDecoration = struct {
    line: enum { none, underline, strike } = .none,
    thickness: f32 = 0,

    const underline: TestDecoration = .{ .line = .underline };
    const strike: TestDecoration = .{ .line = .strike };
};

test "a decoration is whole pixels at the font's position, at every scale, and at least one pixel thick" {
    const fonts = Fonts.of(&BoxFonts{});
    const bounds = .{ .x = 10, .y = 5, .width = 100, .height = 20 };
    for ([_]f32{ 0.25, 1, 1.25, 1.5, 2 }) |scale| {
        const baseline = @round(21 * scale);
        const underline = decorationPixels(fonts, "ab", bounds, TestStyle{}, TestDecoration.underline, scale).?;
        const strike = decorationPixels(fonts, "ab", bounds, TestStyle{}, TestDecoration.strike, scale).?;
        for ([_]Edges{ underline, strike }) |drawn| {
            try std.testing.expectEqual(@round(10 * scale), drawn.left);
            try std.testing.expectEqual(@round(30 * scale), drawn.right);
            try std.testing.expectEqual(@max(1, @round(scale)), drawn.bottom - drawn.top);
            try std.testing.expectEqual(@round(drawn.top), drawn.top);
        }
        try std.testing.expectApproxEqAbs(baseline + 1.5 * scale, underline.top, 0.5);
        try std.testing.expectApproxEqAbs(baseline - 5 * scale, (strike.top + strike.bottom) / 2, 0.5);
    }
}

test "a decoration ends with the last glyph before the trailing spaces, without the spacing after it" {
    const fonts = Fonts.of(&BoxFonts{});
    const bounds = .{ .x = 0, .y = 0, .width = 100, .height = 20 };
    const spaced: TestStyle = .{ .letter_spacing = 3 };
    const drawn = decorationPixels(fonts, "a b  ", bounds, spaced, TestDecoration.underline, 1).?;
    try std.testing.expectEqual(10 + 3 + 6 + 3 + 10, drawn.right);
    try std.testing.expectEqual(drawn, decorationPixels(fonts, "a b", bounds, spaced, TestDecoration.underline, 1).?);
    try std.testing.expectEqual(null, decorationPixels(fonts, "   ", bounds, spaced, TestDecoration.underline, 1));
    try std.testing.expectEqual(null, decorationPixels(fonts, "a", bounds, TestStyle{}, TestDecoration{}, 1));
    try std.testing.expectEqual(null, decorationPixels(fonts, "a", bounds, TestStyle{ .font = 9 }, TestDecoration.strike, 1));
}

test "a decoration's own thickness grows an underline downward and a strike about its middle" {
    const fonts = Fonts.of(&BoxFonts{});
    const bounds = .{ .x = 0, .y = 0, .width = 100, .height = 20 };
    const thin = decorationPixels(fonts, "a", bounds, TestStyle{}, TestDecoration.underline, 2).?;
    const thick = decorationPixels(fonts, "a", bounds, TestStyle{}, TestDecoration{ .line = .underline, .thickness = 3 }, 2).?;
    try std.testing.expectEqual(thin.top, thick.top);
    try std.testing.expectEqual(6, thick.bottom - thick.top);
    const thin_strike = decorationPixels(fonts, "a", bounds, TestStyle{}, TestDecoration.strike, 2).?;
    const thick_strike = decorationPixels(fonts, "a", bounds, TestStyle{}, TestDecoration{ .line = .strike, .thickness = 3 }, 2).?;
    try std.testing.expectEqual(thin_strike.top + thin_strike.bottom, thick_strike.top + thick_strike.bottom);
}

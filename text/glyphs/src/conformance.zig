const std = @import("std");
const layout = @import("layout.zig");
const fonts = @import("fonts.zig");
const Atlas = @import("atlas.zig").Atlas;
const Codepoints = @import("codepoints.zig").Codepoints;
const FontId = fonts.FontId;
const GlyphId = fonts.GlyphId;
const FontMetrics = fonts.FontMetrics;
const GlyphBox = fonts.GlyphBox;
const BoxFonts = @import("box_fonts.zig").BoxFonts;

pub const FontsViolation = error{
    NoFontZero,
    MetricsInverted,
    /// Not `0 < x_height <= cap_height <= ascent`.
    HeightsOutOfOrder,
    /// A stroke of `decorationMetrics` has no thickness, or is not a number.
    DecorationNotAStroke,
    /// `coverageIsInk` of a font whose `o` fills its box, or of a font it lacks.
    CoverageNotInk,
    LineHeightNotTheFonts,
    CellsNotOneCellWide,
    /// A run's width is not the sum of its parts' widths, split around its spaces.
    NotAdditive,
    DrawnOtherwiseThanMeasured,
    /// A part's glyphs differ from the same glyphs in the whole run.
    ShapedAcrossBreak,
    GlyphOutsideRun,
    /// A glyph's cluster is out of order or is not the first byte of a character.
    ClusterNotACharacter,
    /// `zuiShape` given too little room does not write only what fits and count every glyph.
    ShapedPastItsGlyphs,
    GlyphNotRasterized,
    UnknownFontAnswered,
};

/// What every font system must do for text to be drawn where it was measured,
/// checked on its font 0; `text` is a pointer to the font system.
///
/// ```zig
/// test "the fonts conform" {
///     var text: zui_truetype.Text = .{};
///     try zui_glyphs.expectFontsConform(&text, std.testing.allocator);
/// }
/// ```
pub fn expectFontsConform(text: anytype, gpa: std.mem.Allocator) !void {
    const metrics = text.fontMetrics(0) orelse return error.NoFontZero;
    if (!(metrics.ascent > 0 and metrics.descent <= 0 and metrics.line_gap >= 0)) return error.MetricsInverted;
    if (!(metrics.x_height > 0 and metrics.x_height <= metrics.cap_height and metrics.cap_height <= metrics.ascent)) return error.HeightsOutOfOrder;
    const decoration = fonts.Fonts.of(text).decorationMetrics(0).?;
    for ([_]fonts.DecorationMetrics.Stroke{ decoration.underline, decoration.strike }) |stroke| {
        if (!(stroke.thickness > 0 and std.math.isFinite(stroke.thickness) and std.math.isFinite(stroke.top))) return error.DecorationNotAStroke;
    }

    for ([_]f32{ 0, 1.5 }) |letter_spacing| {
        const key: Key = .{ .size = 17, .letter_spacing = letter_spacing };
        if (layout.measure(text, whole_run, key, .pixel_grid).?[1] != metrics.lineHeight(key.size)) return error.LineHeightNotTheFonts;
        const cells = layout.measure(text, "Hello, w\u{f6}rld", key, .{ .cells = .{ 8, 16 } }).?;
        if (cells[0] != 12 * (8 + letter_spacing) or cells[1] != 16) return error.CellsNotOneCellWide;
        try expectOneRunAcrossBreaks(text, key);
        if (@hasDecl(FontSystem(@TypeOf(text)), "zuiShape")) try expectShapingStopsAtItsRoom(text, key);
    }

    const atlas = try Atlas(.rg8).create(gpa);
    defer atlas.destroy(gpa);
    const glyph = atlas.findOrAdd(text, .{ .font = 0, .pixel_size = 32, .codepoint = 'M' }) catch return error.GlyphNotRasterized;
    if (glyph.width == 0 or glyph.height == 0 or atlas.raster_refusals != 0) return error.GlyphNotRasterized;
    var covered = false;
    for (0..glyph.height) |row| {
        for (atlas.texels[(@as(usize, glyph.y) + row) * Atlas(.rg8).side + glyph.x ..][0..glyph.width]) |texel| covered = covered or texel[1] != 0;
    }
    if (!covered) return error.GlyphNotRasterized;

    if (text.fontMetrics(std.math.maxInt(u16)) != null) return error.UnknownFontAnswered;
    try expectInkIsShaped(fonts.Fonts.of(text), atlas);
}

fn expectInkIsShaped(erased: fonts.Fonts, atlas: *Atlas(.rg8)) FontsViolation!void {
    if (erased.coverageIsInk(std.math.maxInt(u16))) return error.CoverageNotInk;
    if (!erased.coverageIsInk(0)) return;
    const glyph = atlas.findOrAdd(erased, .{ .font = 0, .pixel_size = 32, .codepoint = 'o' }) catch return error.GlyphNotRasterized;
    for (0..glyph.height) |row| {
        for (atlas.texels[(@as(usize, glyph.y) + row) * Atlas(.rg8).side + glyph.x ..][0..glyph.width]) |texel| if (texel[1] == 0) return;
    }
    return error.CoverageNotInk;
}

const Key = struct { font: FontId = 0, size: f32, letter_spacing: f32 };

const whole_run = "Hello, wide w\u{f6}rld\xff";
const whole_run_split_at_breaks = [_][]const u8{ "Hello,", " ", "wide", " ", "w\u{f6}rld\xff" };
const most_glyphs_of_a_run = 4 * whole_run.len;

const DrawnGlyph = struct { glyph: GlyphId, font: FontId, cluster: u32, x: f32 };

const DrawnRun = struct {
    glyphs: [most_glyphs_of_a_run]DrawnGlyph = undefined,
    glyph_count: u32 = 0,
    size: [2]f32 = undefined,

    fn drawn(self: *const DrawnRun) []const DrawnGlyph {
        return self.glyphs[0..self.glyph_count];
    }
};

fn FontSystem(comptime Pointer: type) type {
    return @typeInfo(Pointer).pointer.child;
}

fn ShapedGlyphOf(comptime Text: type) type {
    return @typeInfo(@typeInfo(@TypeOf(Text.zuiShape)).@"fn".params[3].type.?).pointer.child;
}

fn placementOfText(text: anytype) layout.Placement {
    return if (@hasField(FontSystem(@TypeOf(text)), "placement")) text.placement else .pixel_grid;
}

fn measured(text: anytype, run: []const u8, key: Key) [2]f32 {
    if (@hasDecl(FontSystem(@TypeOf(text)), "zuiMeasure")) return text.zuiMeasure(run, .{ .font = key.font, .size = key.size, .letter_spacing = key.letter_spacing });
    return layout.measure(text, run, key, placementOfText(text)).?;
}

fn drawnRun(text: anytype, run: []const u8, key: Key) FontsViolation!DrawnRun {
    var result: DrawnRun = .{};
    const Text = FontSystem(@TypeOf(text));
    if (@hasDecl(Text, "zuiShape")) {
        var shaped_glyphs: [most_glyphs_of_a_run]ShapedGlyphOf(Text) = undefined;
        const shaped = text.zuiShape(run, .{ .font = key.font, .size = key.size, .letter_spacing = key.letter_spacing }, &shaped_glyphs);
        if (shaped.glyph_count > most_glyphs_of_a_run) return error.ShapedPastItsGlyphs;
        for (shaped_glyphs[0..shaped.glyph_count], result.glyphs[0..shaped.glyph_count]) |shaped_glyph, *drawn| {
            drawn.* = .{ .glyph = shaped_glyph.glyph, .font = shaped_glyph.font, .cluster = shaped_glyph.cluster, .x = shaped_glyph.x };
        }
        result.glyph_count = shaped.glyph_count;
        result.size = shaped.size;
        return result;
    }
    var laid_out = layout.layOut(text, run, key, placementOfText(text)).?;
    while (true) {
        const cluster: u32 = @intCast(laid_out.codepoints.index);
        const glyph = laid_out.next() orelse break;
        if (result.glyph_count == most_glyphs_of_a_run) return error.ShapedPastItsGlyphs;
        result.glyphs[result.glyph_count] = .{ .glyph = glyph.glyph, .font = glyph.font, .cluster = cluster, .x = glyph.pen_x };
        result.glyph_count += 1;
    }
    result.size = laid_out.extent();
    return result;
}

fn checkedDrawnRun(text: anytype, run: []const u8, key: Key) FontsViolation!DrawnRun {
    const result = try drawnRun(text, run, key);
    if (!std.meta.eql(result.size, measured(text, run, key))) return error.DrawnOtherwiseThanMeasured;
    const tolerance = 1e-3 * key.size;
    var previous_cluster: u32 = 0;
    for (result.drawn()) |glyph| {
        if (glyph.x < -tolerance or glyph.x > result.size[0] + tolerance) return error.GlyphOutsideRun;
        if (glyph.cluster < previous_cluster or !isCharacterStart(run, glyph.cluster)) return error.ClusterNotACharacter;
        previous_cluster = glyph.cluster;
    }
    if (result.glyph_count > 0 and result.glyphs[0].cluster != 0) return error.ClusterNotACharacter;
    return result;
}

fn isCharacterStart(run: []const u8, offset: u32) bool {
    var codepoints: Codepoints = .init(run);
    while (codepoints.index < offset) _ = codepoints.next() orelse return false;
    return codepoints.index == offset and offset < run.len;
}

fn expectOneRunAcrossBreaks(text: anytype, key: Key) FontsViolation!void {
    const whole = try checkedDrawnRun(text, whole_run, key);
    var parts: [whole_run_split_at_breaks.len]DrawnRun = undefined;
    var summed_width: f32 = 0;
    for (whole_run_split_at_breaks, &parts) |part_bytes, *part| {
        part.* = try checkedDrawnRun(text, part_bytes, key);
        summed_width += part.size[0];
    }
    const tolerance = 1e-3 * key.size;
    if (@abs(whole.size[0] - summed_width) > tolerance) return error.NotAdditive;

    var width_before: f32 = 0;
    var bytes_before: u32 = 0;
    var glyphs_before: u32 = 0;
    for (whole_run_split_at_breaks, &parts) |part_bytes, *part| {
        if (glyphs_before + part.glyph_count > whole.glyph_count) return error.ShapedAcrossBreak;
        for (part.drawn(), whole.glyphs[glyphs_before..][0..part.glyph_count]) |alone, together| {
            if (alone.glyph != together.glyph or alone.font != together.font or alone.cluster + bytes_before != together.cluster) return error.ShapedAcrossBreak;
            if (@abs(alone.x + width_before - together.x) > tolerance) return error.ShapedAcrossBreak;
        }
        width_before += part.size[0];
        bytes_before += @intCast(part_bytes.len);
        glyphs_before += part.glyph_count;
    }
    if (glyphs_before != whole.glyph_count) return error.ShapedAcrossBreak;
}

fn expectShapingStopsAtItsRoom(text: anytype, key: Key) FontsViolation!void {
    const Text = FontSystem(@TypeOf(text));
    const ShapedGlyph = ShapedGlyphOf(Text);
    const shaped_key: @typeInfo(@TypeOf(Text.zuiShape)).@"fn".params[2].type.? = .{ .font = key.font, .size = key.size, .letter_spacing = key.letter_spacing };
    var all_glyphs: [most_glyphs_of_a_run]ShapedGlyph = undefined;
    const all = text.zuiShape(whole_run, shaped_key, &all_glyphs);
    var room: [4]ShapedGlyph = undefined;
    const untouched_byte = 0xa5;
    @memset(std.mem.asBytes(&room[3]), untouched_byte);
    const cut_short = text.zuiShape(whole_run, shaped_key, room[0..3]);
    if (cut_short.glyph_count != all.glyph_count or !std.meta.eql(cut_short.size, all.size)) return error.ShapedPastItsGlyphs;
    for (std.mem.asBytes(&room[3])) |byte| if (byte != untouched_byte) return error.ShapedPastItsGlyphs;
    for (room[0..@min(3, all.glyph_count)], all_glyphs[0..@min(3, all.glyph_count)]) |written, expected| {
        if (written.glyph != expected.glyph or written.cluster != expected.cluster or written.x != expected.x) return error.ShapedPastItsGlyphs;
    }
}

/// Box fonts that shape: `l` before `d` kerns closer.
const ShapingBoxFonts = struct {
    boxes: BoxFonts = .{},
    misbehaviour: Misbehaviour = .none,

    const Misbehaviour = enum { none, measures_without_kerning, kerns_across_spaces, substitutes_after_spaces, counts_only_what_fit };
    const ShapingKey = struct { font: FontId, size: f32, letter_spacing: f32 };
    const ShapedGlyph = struct { glyph: GlyphId, font: FontId, cluster: u32, x: f32, y: f32 = 0 };
    const Shaped = struct { size: [2]f32, glyph_count: u32 };
    const kerning_units = -100;
    const first_alternate_glyph = 0x110000;

    pub fn fontMetrics(self: *const ShapingBoxFonts, font: FontId) ?FontMetrics {
        return self.boxes.fontMetrics(font);
    }

    pub fn advance(self: *const ShapingBoxFonts, font: FontId, codepoint: u21) f32 {
        return self.boxes.advance(font, codepoint);
    }

    pub fn glyphIndex(self: *const ShapingBoxFonts, font: FontId, codepoint: u21) GlyphId {
        return self.boxes.glyphIndex(font, codepoint);
    }

    pub fn glyphBox(self: *const ShapingBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.boxes.glyphBox(font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const ShapingBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.boxes.rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
    }

    pub fn zuiMeasure(self: *ShapingBoxFonts, run: []const u8, key: ShapingKey) [2]f32 {
        if (self.misbehaviour == .measures_without_kerning) return layout.measure(&self.boxes, run, key, .pixel_grid).?;
        return self.zuiShape(run, key, &.{}).size;
    }

    pub fn zuiShape(self: *ShapingBoxFonts, run: []const u8, key: ShapingKey, glyphs: []ShapedGlyph) Shaped {
        const metrics = self.boxes.fontMetrics(key.font) orelse return .{ .size = .{ 0, key.size }, .glyph_count = 0 };
        const scale = metrics.scaleFor(key.size);
        var units: f32 = 0;
        var glyph_count: u32 = 0;
        var previous: ?u21 = null;
        var codepoints: Codepoints = .init(run);
        while (true) {
            const cluster: u32 = @intCast(codepoints.index);
            const codepoint = codepoints.next() orelse break;
            if (previous) |before| units += self.kerningBetween(before, codepoint);
            const after_space = previous != null and previous.? == ' ';
            const glyph: GlyphId = if (self.misbehaviour == .substitutes_after_spaces and after_space) first_alternate_glyph + codepoint else codepoint;
            if (glyph_count < glyphs.len) glyphs[glyph_count] = .{
                .glyph = glyph,
                .font = key.font,
                .cluster = cluster,
                .x = units * scale + @as(f32, @floatFromInt(glyph_count)) * key.letter_spacing,
            };
            units += self.boxes.advance(key.font, codepoint);
            glyph_count += 1;
            previous = codepoint;
        }
        const written: u32 = @intCast(@min(glyph_count, glyphs.len));
        return .{
            .size = .{ units * scale + @as(f32, @floatFromInt(glyph_count)) * key.letter_spacing, metrics.lineHeight(key.size) },
            .glyph_count = if (self.misbehaviour == .counts_only_what_fit) written else glyph_count,
        };
    }

    fn kerningBetween(self: *const ShapingBoxFonts, before: u21, after: u21) f32 {
        if (before == 'l' and after == 'd') return kerning_units;
        if (self.misbehaviour == .kerns_across_spaces and before == ' ' and after == 'w') return kerning_units;
        return 0;
    }
};

const PenDrawnKerningFonts = struct {
    shaping: ShapingBoxFonts = .{},

    pub fn fontMetrics(self: *const PenDrawnKerningFonts, font: FontId) ?FontMetrics {
        return self.shaping.fontMetrics(font);
    }

    pub fn advance(self: *const PenDrawnKerningFonts, font: FontId, codepoint: u21) f32 {
        return self.shaping.advance(font, codepoint);
    }

    pub fn glyphIndex(self: *const PenDrawnKerningFonts, font: FontId, codepoint: u21) GlyphId {
        return self.shaping.glyphIndex(font, codepoint);
    }

    pub fn glyphBox(self: *const PenDrawnKerningFonts, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.shaping.glyphBox(font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const PenDrawnKerningFonts, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.shaping.rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
    }

    pub fn zuiMeasure(self: *PenDrawnKerningFonts, run: []const u8, key: ShapingBoxFonts.ShapingKey) [2]f32 {
        return self.shaping.zuiMeasure(run, key);
    }
};

test "the box fonts conform" {
    try expectFontsConform(&BoxFonts{}, std.testing.allocator);
}

const InkClaimingBoxFonts = struct {
    boxes: BoxFonts = .{},

    pub fn fontMetrics(self: *const InkClaimingBoxFonts, font: FontId) ?FontMetrics {
        return self.boxes.fontMetrics(font);
    }

    pub fn advance(self: *const InkClaimingBoxFonts, font: FontId, codepoint: u21) f32 {
        return self.boxes.advance(font, codepoint);
    }

    pub fn glyphIndex(self: *const InkClaimingBoxFonts, font: FontId, codepoint: u21) GlyphId {
        return self.boxes.glyphIndex(font, codepoint);
    }

    pub fn glyphBox(self: *const InkClaimingBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.boxes.glyphBox(font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const InkClaimingBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.boxes.rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
    }

    pub fn coverageIsInk(_: *const InkClaimingBoxFonts, font: FontId) bool {
        return font < BoxFonts.font_count;
    }
};

test "fonts whose coverage fills each glyph's box do not conform if they call it ink" {
    const claiming: InkClaimingBoxFonts = .{};
    try std.testing.expectError(error.CoverageNotInk, expectFontsConform(&claiming, std.testing.allocator));
}

test "fonts that kern within a word conform, measured and drawn as one run" {
    var shaping: ShapingBoxFonts = .{};
    try expectFontsConform(&shaping, std.testing.allocator);
    const kerned = shaping.zuiMeasure("ld", .{ .font = 0, .size = 17, .letter_spacing = 0 })[0];
    const apart = shaping.zuiMeasure("l", .{ .font = 0, .size = 17, .letter_spacing = 0 })[0] + shaping.zuiMeasure("d", .{ .font = 0, .size = 17, .letter_spacing = 0 })[0];
    try std.testing.expect(kerned < apart);
}

test "fonts that measure one run and draw another do not conform" {
    var shaped_otherwise: ShapingBoxFonts = .{ .misbehaviour = .measures_without_kerning };
    try std.testing.expectError(error.DrawnOtherwiseThanMeasured, expectFontsConform(&shaped_otherwise, std.testing.allocator));
    var drawn_by_the_pen: PenDrawnKerningFonts = .{};
    try std.testing.expectError(error.DrawnOtherwiseThanMeasured, expectFontsConform(&drawn_by_the_pen, std.testing.allocator));
}

test "fonts that shape across a break do not conform" {
    var kerning_across: ShapingBoxFonts = .{ .misbehaviour = .kerns_across_spaces };
    try std.testing.expectError(error.NotAdditive, expectFontsConform(&kerning_across, std.testing.allocator));
    var substituting_across: ShapingBoxFonts = .{ .misbehaviour = .substitutes_after_spaces };
    try std.testing.expectError(error.ShapedAcrossBreak, expectFontsConform(&substituting_across, std.testing.allocator));
}

test "fonts that count only the glyphs that fit do not conform" {
    var miscounting: ShapingBoxFonts = .{ .misbehaviour = .counts_only_what_fit };
    try std.testing.expectError(error.ShapedPastItsGlyphs, expectFontsConform(&miscounting, std.testing.allocator));
}

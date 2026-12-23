const std = @import("std");

/// The number a text style names its font by.
pub const FontId = u16;
/// A glyph's number in its font.
pub const GlyphId = u32;

/// A font's vertical metrics, in font units; text of size 16 makes
/// `ascent - descent` 16 layout units tall.
pub const FontMetrics = struct {
    /// Above the baseline.
    ascent: f32,
    /// Below the baseline, so negative.
    descent: f32,
    line_gap: f32 = 0,
    /// The top of a flat lowercase letter such as `x`, above the baseline.
    x_height: f32,
    /// The top of a flat capital such as `H`, above the baseline.
    cap_height: f32,

    /// Layout units per font unit for text of `size`.
    pub fn scaleFor(self: FontMetrics, size: f32) f32 {
        return size / (self.ascent - self.descent);
    }

    pub fn lineHeight(self: FontMetrics, size: f32) f32 {
        return (self.ascent - self.descent + self.line_gap) * self.scaleFor(size);
    }
};

/// Where a font draws the lines that decorate its text, in font units.
pub const DecorationMetrics = struct {
    underline: Stroke,
    strike: Stroke,

    pub const Stroke = struct {
        /// The stroke's upper edge above the baseline, so negative below it.
        top: f32,
        thickness: f32,
    };

    /// For a font that gives none: an underline a little below the baseline,
    /// and a strike through the middle of the lowercase letters.
    pub fn estimatedFrom(metrics: FontMetrics) DecorationMetrics {
        const thickness = (metrics.ascent - metrics.descent) / 20;
        return .{
            .underline = .{ .top = -1.5 * thickness, .thickness = thickness },
            .strike = .{ .top = (metrics.x_height + thickness) / 2, .thickness = thickness },
        };
    }
};

/// The pixels a glyph's coverage covers when it is rasterized at a size.
pub const GlyphBox = struct {
    offset_from_pen: [2]i32 = .{ 0, 0 },
    width: u32 = 0,
    height: u32 = 0,
};

/// A font system's fonts behind a pointer, for a renderer that must not name
/// the font system's type.
///
/// ```zig
/// // A font system provides, on `*const Self`:
/// pub fn fontMetrics(self: *const Self, font: FontId) ?FontMetrics; // null: not one of its fonts
/// pub fn advance(self: *const Self, font: FontId, codepoint: u21) f32; // font units
/// pub fn glyphIndex(self: *const Self, font: FontId, codepoint: u21) GlyphId;
/// pub fn glyphBox(self: *const Self, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox;
/// // Writes one byte of coverage per pixel, `stride` bytes a row, allocating
/// // only from `scratch`; false when that ran out and the glyph is left blank.
/// pub fn rasterize(self: *const Self, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool;
///
/// // Optional; without it, or where it gives null, they are estimated from `fontMetrics`.
/// pub fn decorationMetrics(self: *const Self, font: FontId) ?DecorationMetrics;
/// // Optional; true where `rasterize` writes the glyphs' own shapes, which an
/// // underline then breaks around. Without it, underlines are solid.
/// pub fn coverageIsInk(self: *const Self, font: FontId) bool;
///
/// // A renderer keeps them as:
/// renderer.fonts = zui_glyphs.Fonts.of(&text);
/// ```
pub const Fonts = struct {
    context: ?*const anyopaque,
    functions: *const Functions,

    pub const Functions = struct {
        fontMetrics: *const fn (?*const anyopaque, FontId) ?FontMetrics,
        advance: *const fn (?*const anyopaque, FontId, u21) f32,
        glyphIndex: *const fn (?*const anyopaque, FontId, u21) GlyphId,
        glyphBox: *const fn (?*const anyopaque, FontId, GlyphId, f32) GlyphBox,
        rasterize: *const fn (?*const anyopaque, FontId, GlyphId, f32, GlyphBox, []u8, usize, []align(16) u8) bool,
        decorationMetrics: *const fn (?*const anyopaque, FontId) ?DecorationMetrics = noDecorationMetrics,
        coverageIsInk: *const fn (?*const anyopaque, FontId) bool = coverageIsNotInk,
    };

    /// No fonts at all: a renderer given these draws text only in fonts of
    /// its own.
    pub const none: Fonts = .{ .context = null, .functions = &.{
        .fontMetrics = noFontMetrics,
        .advance = noAdvance,
        .glyphIndex = noGlyphIndex,
        .glyphBox = noGlyphBox,
        .rasterize = noRaster,
    } };

    /// `provider`'s fonts, which must outlive what is made of them. A
    /// provider that declares `glyphFonts` makes its own.
    pub fn of(provider: anytype) Fonts {
        const Provider = @typeInfo(@TypeOf(provider)).pointer.child;
        if (Provider == Fonts) return provider.*;
        if (@hasDecl(Provider, "glyphFonts")) return provider.glyphFonts();
        const erased = struct {
            fn cast(context: ?*const anyopaque) *const Provider {
                return @ptrCast(@alignCast(context.?));
            }
            fn fontMetricsOf(context: ?*const anyopaque, font: FontId) ?FontMetrics {
                return cast(context).fontMetrics(font);
            }
            fn advanceOf(context: ?*const anyopaque, font: FontId, codepoint: u21) f32 {
                return cast(context).advance(font, codepoint);
            }
            fn glyphIndexOf(context: ?*const anyopaque, font: FontId, codepoint: u21) GlyphId {
                return cast(context).glyphIndex(font, codepoint);
            }
            fn glyphBoxOf(context: ?*const anyopaque, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
                return cast(context).glyphBox(font, glyph, pixel_size);
            }
            fn rasterizeOf(context: ?*const anyopaque, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
                return cast(context).rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
            }
            fn decorationMetricsOf(context: ?*const anyopaque, font: FontId) ?DecorationMetrics {
                return cast(context).decorationMetrics(font);
            }
            fn coverageIsInkOf(context: ?*const anyopaque, font: FontId) bool {
                return cast(context).coverageIsInk(font);
            }
            const functions: Functions = .{
                .fontMetrics = fontMetricsOf,
                .advance = advanceOf,
                .glyphIndex = glyphIndexOf,
                .glyphBox = glyphBoxOf,
                .rasterize = rasterizeOf,
                .decorationMetrics = if (@hasDecl(Provider, "decorationMetrics")) decorationMetricsOf else noDecorationMetrics,
                .coverageIsInk = if (@hasDecl(Provider, "coverageIsInk")) coverageIsInkOf else coverageIsNotInk,
            };
        };
        return .{ .context = provider, .functions = &erased.functions };
    }

    pub fn fontMetrics(self: *const Fonts, font: FontId) ?FontMetrics {
        return self.functions.fontMetrics(self.context, font);
    }

    /// The font's own, or estimated from its metrics when it gives none;
    /// null for a font that is not one of these.
    pub fn decorationMetrics(self: *const Fonts, font: FontId) ?DecorationMetrics {
        if (self.functions.decorationMetrics(self.context, font)) |given| return given;
        return .estimatedFrom(self.fontMetrics(font) orelse return null);
    }

    /// Whether the font's coverage shows where its glyphs' ink is; false for a
    /// font system that does not say.
    pub fn coverageIsInk(self: *const Fonts, font: FontId) bool {
        return self.functions.coverageIsInk(self.context, font);
    }

    pub fn advance(self: *const Fonts, font: FontId, codepoint: u21) f32 {
        return self.functions.advance(self.context, font, codepoint);
    }

    pub fn glyphIndex(self: *const Fonts, font: FontId, codepoint: u21) GlyphId {
        return self.functions.glyphIndex(self.context, font, codepoint);
    }

    pub fn glyphBox(self: *const Fonts, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.functions.glyphBox(self.context, font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const Fonts, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.functions.rasterize(self.context, font, glyph, pixel_size, box, coverage, stride, scratch);
    }
};

fn noFontMetrics(_: ?*const anyopaque, _: FontId) ?FontMetrics {
    return null;
}

fn noDecorationMetrics(_: ?*const anyopaque, _: FontId) ?DecorationMetrics {
    return null;
}

fn coverageIsNotInk(_: ?*const anyopaque, _: FontId) bool {
    return false;
}

fn noAdvance(_: ?*const anyopaque, _: FontId, _: u21) f32 {
    unreachable;
}

fn noGlyphIndex(_: ?*const anyopaque, _: FontId, _: u21) GlyphId {
    unreachable;
}

fn noGlyphBox(_: ?*const anyopaque, _: FontId, _: GlyphId, _: f32) GlyphBox {
    unreachable;
}

fn noRaster(_: ?*const anyopaque, _: FontId, _: GlyphId, _: f32, _: GlyphBox, _: []u8, _: usize, _: []align(16) u8) bool {
    unreachable;
}

const BoxFonts = @import("box_fonts.zig").BoxFonts;

test "erased fonts answer as the font system does" {
    const boxes: BoxFonts = .{};
    const fonts = Fonts.of(&boxes);
    try std.testing.expectEqual(boxes.fontMetrics(0), fonts.fontMetrics(0));
    try std.testing.expectEqual(boxes.advance(1, 'W'), fonts.advance(1, 'W'));
    try std.testing.expectEqual(null, fonts.fontMetrics(BoxFonts.font_count));
    try std.testing.expectEqual(null, Fonts.none.fontMetrics(0));
    try std.testing.expectEqual(fonts, Fonts.of(&fonts));
}

test "decoration metrics are the font system's where it gives them, and estimated where it does not" {
    const boxes: BoxFonts = .{};
    const estimated: DecorationMetrics = .estimatedFrom(BoxFonts.metrics);
    try std.testing.expectEqual(DecorationMetrics.Stroke{ .top = -75, .thickness = 50 }, estimated.underline);
    try std.testing.expectEqual(DecorationMetrics.Stroke{ .top = 275, .thickness = 50 }, estimated.strike);
    try std.testing.expectEqual(estimated, Fonts.of(&boxes).decorationMetrics(0));
    try std.testing.expectEqual(null, Fonts.of(&boxes).decorationMetrics(BoxFonts.font_count));
    try std.testing.expectEqual(null, Fonts.none.decorationMetrics(0));

    const decorated: DecoratedBoxFonts = .{};
    try std.testing.expectEqual(DecoratedBoxFonts.decoration, Fonts.of(&decorated).decorationMetrics(0));
    try std.testing.expectEqual(estimated, Fonts.of(&decorated).decorationMetrics(1));
}

test "coverage is ink only where the font system says so" {
    const decorated: DecoratedBoxFonts = .{};
    try std.testing.expect(Fonts.of(&decorated).coverageIsInk(0));
    try std.testing.expect(!Fonts.of(&decorated).coverageIsInk(1));
    try std.testing.expect(!Fonts.of(&BoxFonts{}).coverageIsInk(0));
    try std.testing.expect(!Fonts.none.coverageIsInk(0));
}

const DecoratedBoxFonts = struct {
    boxes: BoxFonts = .{},

    const decoration: DecorationMetrics = .{ .underline = .{ .top = -120, .thickness = 40 }, .strike = .{ .top = 260, .thickness = 60 } };

    pub fn fontMetrics(self: *const DecoratedBoxFonts, font: FontId) ?FontMetrics {
        return self.boxes.fontMetrics(font);
    }

    pub fn advance(self: *const DecoratedBoxFonts, font: FontId, codepoint: u21) f32 {
        return self.boxes.advance(font, codepoint);
    }

    pub fn glyphIndex(self: *const DecoratedBoxFonts, font: FontId, codepoint: u21) GlyphId {
        return self.boxes.glyphIndex(font, codepoint);
    }

    pub fn glyphBox(self: *const DecoratedBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.boxes.glyphBox(font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const DecoratedBoxFonts, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.boxes.rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
    }

    pub fn decorationMetrics(_: *const DecoratedBoxFonts, font: FontId) ?DecorationMetrics {
        return if (font == 0) decoration else null;
    }

    pub fn coverageIsInk(_: *const DecoratedBoxFonts, font: FontId) bool {
        return font == 0;
    }
};

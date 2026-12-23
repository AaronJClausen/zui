const std = @import("std");
const zui_glyphs = @import("zui_glyphs");
const zui_truetype = @import("zui_truetype");
const FontId = zui_glyphs.FontId;
const GlyphId = zui_glyphs.GlyphId;
const FontMetrics = zui_glyphs.FontMetrics;
const DecorationMetrics = zui_glyphs.DecorationMetrics;
const GlyphBox = zui_glyphs.GlyphBox;

/// The TrueType fonts the page hands over, in the order the stream's
/// application added them, which numbers each `FontId`.
pub const Text = struct {
    pub const max_font_bytes = 1 << 20;

    font_bytes: []u8,
    font_bytes_used: usize = 0,
    truetype: zui_truetype.Text = .{},

    pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Text {
        return .{ .font_bytes = try gpa.alloc(u8, max_font_bytes) };
    }

    pub fn deinit(self: *Text, gpa: std.mem.Allocator) void {
        gpa.free(self.font_bytes);
    }

    pub fn roomForFont(self: *Text, count: usize) ?[]u8 {
        if (count > self.font_bytes.len - self.font_bytes_used) return null;
        return self.font_bytes[self.font_bytes_used..][0..count];
    }

    pub fn addTrueTypeFont(self: *Text, count: usize) error{ InvalidFont, TooManyFonts, FontTooLarge }!FontId {
        const data = self.roomForFont(count) orelse return error.FontTooLarge;
        const font = try self.truetype.addFont(data);
        self.font_bytes_used += count;
        return font;
    }

    pub fn zuiFingerprint(self: *const Text) u64 {
        return self.truetype.addedFontsFingerprint();
    }

    fn face(self: *const Text, font: FontId) ?*const zui_truetype.Face {
        return self.truetype.addedFace(font);
    }

    pub fn fontMetrics(self: *const Text, font: FontId) ?FontMetrics {
        return if (self.face(font)) |found| found.metrics else null;
    }

    pub fn decorationMetrics(self: *const Text, font: FontId) ?DecorationMetrics {
        return if (self.face(font)) |found| found.decorationMetrics() else null;
    }

    /// True for each of its fonts: their coverage is made from the glyphs' outlines.
    pub fn coverageIsInk(self: *const Text, font: FontId) bool {
        return self.face(font) != null;
    }

    pub fn advance(self: *const Text, font: FontId, codepoint: u21) f32 {
        return self.face(font).?.advance(codepoint);
    }

    pub fn glyphIndex(self: *const Text, font: FontId, codepoint: u21) GlyphId {
        return self.face(font).?.glyphIndex(codepoint);
    }

    pub fn glyphBox(self: *const Text, font: FontId, glyph: GlyphId, pixel_size: f32) GlyphBox {
        return self.face(font).?.glyphBox(glyph, pixel_size);
    }

    pub fn rasterize(self: *const Text, font: FontId, glyph: GlyphId, pixel_size: f32, box: GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.face(font).?.rasterize(glyph, pixel_size, box, coverage, stride, scratch);
    }
};

test "bytes that are not a TrueType font are refused, and the room is kept for the next" {
    var text: Text = try .init(std.testing.allocator);
    defer text.deinit(std.testing.allocator);
    const not_a_font = "GET / HTTP/1.1\r\n";
    @memcpy(text.roomForFont(not_a_font.len).?, not_a_font);
    try std.testing.expectError(error.InvalidFont, text.addTrueTypeFont(not_a_font.len));
    try std.testing.expectEqual(0, text.font_bytes_used);
    try std.testing.expectEqual(null, text.roomForFont(Text.max_font_bytes + 1));
    try std.testing.expectEqual(null, text.fontMetrics(0));
    try std.testing.expectEqual(null, text.decorationMetrics(0));
}

test "fonts the page hands over are numbered from 0, fingerprint as zui_truetype's, and conform" {
    var text: Text = try .init(std.testing.allocator);
    defer text.deinit(std.testing.allocator);
    const regular = @import("zui_fonts").atkinson_hyperlegible_regular;
    @memcpy(text.roomForFont(regular.len).?, regular);
    try std.testing.expectEqual(0, try text.addTrueTypeFont(regular.len));
    try std.testing.expectEqual(null, text.fontMetrics(1));
    var measured_with: zui_truetype.Text = .{};
    _ = try measured_with.addFont(regular);
    try std.testing.expectEqual(measured_with.zuiFingerprint(), text.zuiFingerprint());
    try std.testing.expectEqual(measured_with.decorationMetrics(0), text.decorationMetrics(0));
    try std.testing.expectEqual(null, text.decorationMetrics(1));
    try std.testing.expect(text.coverageIsInk(0) and !text.coverageIsInk(1));
    try zui_glyphs.expectFontsConform(&text.truetype, std.testing.allocator);
}

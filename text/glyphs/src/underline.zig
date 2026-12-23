const std = @import("std");
const pixel_grid = @import("pixel_grid.zig");
const Edges = pixel_grid.Edges;

/// Coverage, of 255, fainter than this is a glyph's softened edge, which a
/// line may touch.
const least_ink_coverage = 64;

/// An underline's pieces, from `next`, broken where the glyphs of `Quads`
/// cross it. Made by `underlinePieces`.
pub fn UnderlinePieces(comptime AtlasType: type, comptime Quads: type) type {
    return struct {
        const Self = @This();

        atlas: *const AtlasType,
        quads: Quads,
        line: Edges,
        clearance: f32,
        crossing: ?Crossing = null,
        /// The last gap found, which the ink after it may still widen.
        gap: ?Span = null,
        piece_left: f32,
        finished: bool = false,

        const Span = struct { left: f32, right: f32 };

        /// The rows of a glyph's coverage that lie in the line, read from
        /// `next_column` on.
        const Crossing = struct {
            glyph: AtlasType.Glyph,
            left: f32,
            pixels_per_texel: f32,
            first_row: u32,
            end_row: u32,
            next_column: u32 = 0,

            fn nextInk(self: *Crossing, atlas: *const AtlasType) ?Span {
                while (self.next_column < self.glyph.width and !self.isInk(atlas, self.next_column)) self.next_column += 1;
                if (self.next_column == self.glyph.width) return null;
                const first_column = self.next_column;
                while (self.next_column < self.glyph.width and self.isInk(atlas, self.next_column)) self.next_column += 1;
                return .{ .left = self.pixelAt(first_column), .right = self.pixelAt(self.next_column) };
            }

            fn isInk(self: *const Crossing, atlas: *const AtlasType, column: u32) bool {
                for (self.first_row..self.end_row) |row| {
                    const texel = atlas.texels[(self.glyph.y + row) * AtlasType.side + self.glyph.x + column];
                    if (texel[texel.len - 1] >= least_ink_coverage) return true;
                }
                return false;
            }

            fn pixelAt(self: *const Crossing, column: u32) f32 {
                return @round(self.left + @as(f32, @floatFromInt(column)) * self.pixels_per_texel);
            }
        };

        /// The next piece, left to right, in pixels. One no wider than the
        /// clearance beside a gap is left out.
        pub fn next(self: *Self) ?Edges {
            while (self.nextInk()) |ink| {
                const gap: Span = .{ .left = ink.left - self.clearance, .right = ink.right + self.clearance };
                if (self.gap) |*last| if (gap.left <= last.right) {
                    last.* = .{ .left = @min(last.left, gap.left), .right = @max(last.right, gap.right) };
                    continue;
                };
                const piece = self.pieceBeforeGap();
                self.gap = gap;
                if (piece) |found| return found;
            }
            if (self.pieceBeforeGap()) |piece| return piece;
            if (self.finished) return null;
            self.finished = true;
            const is_whole = self.piece_left == self.line.left;
            return if (is_whole) self.line else self.pieceTo(self.line.right);
        }

        fn pieceBeforeGap(self: *Self) ?Edges {
            const gap = self.gap orelse return null;
            const piece = self.pieceTo(gap.left);
            self.piece_left = @max(self.piece_left, gap.right);
            self.gap = null;
            return piece;
        }

        fn pieceTo(self: *const Self, right: f32) ?Edges {
            if (right - self.piece_left <= self.clearance) return null;
            return .{ .left = self.piece_left, .top = self.line.top, .right = right, .bottom = self.line.bottom };
        }

        fn nextInk(self: *Self) ?Span {
            while (true) {
                if (self.crossing) |*crossing| if (crossing.nextInk(self.atlas)) |ink| return ink;
                const placed = self.quads.nextGlyph() orelse return null;
                self.crossing = self.crossingOf(placed);
            }
        }

        fn crossingOf(self: *const Self, placed: pixel_grid.PlacedGlyph(AtlasType.Glyph)) ?Crossing {
            const pixels_per_texel = self.quads.units_per_raster_pixel * self.quads.pixels_per_unit;
            const offset_x: f32 = @floatFromInt(placed.glyph.offset_from_pen[0]);
            const offset_y: f32 = @floatFromInt(placed.glyph.offset_from_pen[1]);
            const top = @round(self.quads.baseline * self.quads.pixels_per_unit) + offset_y * pixels_per_texel;
            const height: f32 = @floatFromInt(placed.glyph.height);
            const first_row = @round((self.line.top - top) / pixels_per_texel);
            const end_row = @max(first_row + 1, @round((self.line.bottom - top) / pixels_per_texel));
            if (!(first_row < height and end_row > 0)) return null;
            return .{
                .glyph = placed.glyph,
                .left = @round((self.quads.origin_x + placed.pen_x) * self.quads.pixels_per_unit) + offset_x * pixels_per_texel,
                .pixels_per_texel = pixels_per_texel,
                .first_row = @intFromFloat(@max(0, first_row)),
                .end_row = @intFromFloat(@min(height, end_row)),
            };
        }
    };
}

/// `line`, an underline's whole pixels from `decorationPixels`, broken where
/// the glyphs of `quads` have ink in it, by their coverage in `atlas`. Each
/// gap is wider than the ink by the line's thickness on either side. For a
/// font whose `coverageIsInk`.
///
/// ```zig
/// var pieces = zui_glyphs.underlinePieces(atlas, run.quads(bounds, pixels_per_unit), underline);
/// while (pieces.next()) |piece| fillPixels(piece, color);
/// ```
pub fn underlinePieces(atlas: anytype, quads: anytype, line: Edges) UnderlinePieces(@typeInfo(@TypeOf(atlas)).pointer.child, @TypeOf(quads)) {
    return .{ .atlas = atlas, .quads = quads, .line = line, .clearance = line.bottom - line.top, .piece_left = line.left };
}

const fonts_ = @import("fonts.zig");
const BoxFonts = @import("box_fonts.zig").BoxFonts;
const Atlas = @import("atlas.zig").Atlas;

/// Glyphs 10 pixels apart at size 20: `j` a bar and `u` two prongs from above
/// the baseline to 6 pixels below it, `v` as tall as they are and blank below
/// the baseline, `f` faint there, and `a` ending on it.
const DescenderFonts = struct {
    const rows_above_baseline = 10;

    pub fn fontMetrics(_: *const DescenderFonts, font: fonts_.FontId) ?fonts_.FontMetrics {
        return if (font == 0) BoxFonts.metrics else null;
    }

    pub fn advance(_: *const DescenderFonts, _: fonts_.FontId, _: u21) f32 {
        return 500;
    }

    pub fn glyphIndex(_: *const DescenderFonts, _: fonts_.FontId, codepoint: u21) fonts_.GlyphId {
        return codepoint;
    }

    pub fn glyphBox(_: *const DescenderFonts, _: fonts_.FontId, glyph: fonts_.GlyphId, _: f32) fonts_.GlyphBox {
        return switch (glyph) {
            ' ' => .{},
            'j' => .{ .offset_from_pen = .{ 0, -rows_above_baseline }, .width = 4, .height = 16 },
            'a' => .{ .offset_from_pen = .{ 0, -rows_above_baseline }, .width = 10, .height = 10 },
            else => .{ .offset_from_pen = .{ 0, -rows_above_baseline }, .width = 10, .height = 16 },
        };
    }

    pub fn rasterize(_: *const DescenderFonts, _: fonts_.FontId, glyph: fonts_.GlyphId, _: f32, box: fonts_.GlyphBox, coverage: []u8, stride: usize, _: []align(16) u8) bool {
        for (0..box.height) |row| for (0..box.width) |column| {
            const below: u8 = switch (glyph) {
                'u' => if (column < 2 or column >= 8) 255 else 0,
                'v' => 0,
                'f' => least_ink_coverage - 1,
                else => 255,
            };
            coverage[row * stride + column] = if (row < rows_above_baseline) 255 else below;
        };
        return true;
    }
};

const TestStyle = struct { font: u16 = 0, size: f32 = 20, letter_spacing: f32 = 0 };

const TestDecoration = struct {
    line: enum { none, underline, strike } = .underline,
    thickness: f32 = 0,
};

const test_bounds = .{ .x = 0, .y = 0, .width = 100, .height = 20 };

fn expectPieces(expected: []const [2]f32, content: []const u8, style: TestStyle, decoration: TestDecoration) !void {
    const fonts = fonts_.Fonts.of(&DescenderFonts{});
    inline for (.{ .rg8, .rgba8 }) |texel_layout| {
        const atlas = try Atlas(texel_layout).create(std.testing.allocator);
        defer atlas.destroy(std.testing.allocator);
        for (content) |codepoint| _ = try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = 20, .codepoint = codepoint });
        const line = pixel_grid.decorationPixels(fonts, content, test_bounds, style, decoration, 1).?;
        var pieces = underlinePieces(atlas, pixel_grid.glyphQuads(fonts, atlas, content, test_bounds, style, 1).?, line);
        for (expected) |edges| try std.testing.expectEqual(Edges{ .left = edges[0], .top = line.top, .right = edges[1], .bottom = line.bottom }, pieces.next().?);
        for (0..2) |_| try std.testing.expectEqual(null, pieces.next());
    }
}

test "an underline breaks around the ink that crosses it, and not for a glyph's box or its faint edge" {
    try expectPieces(&.{ .{ 0, 9 }, .{ 15, 40 } }, "ajaa", .{}, .{});
    try expectPieces(&.{.{ 0, 40 }}, "avfa", .{}, .{});
    try expectPieces(&.{ .{ 3, 7 }, .{ 13, 17 } }, "uu", .{}, .{});
}

test "a gap's clearance is the line's thickness" {
    try expectPieces(&.{ .{ 0, 7 }, .{ 17, 30 } }, "aja", .{}, .{ .thickness = 3 });
    try expectPieces(&.{}, "uu", .{}, .{ .thickness = 5 });
}

test "a piece no wider than the clearance beside a gap is left out, and a whole line never is" {
    try expectPieces(&.{.{ 12, 24 }}, "jja", .{ .letter_spacing = -3 }, .{});
    try expectPieces(&.{}, "j", .{}, .{ .thickness = 5 });
    try expectPieces(&.{.{ 0, 10 }}, "a", .{}, .{ .thickness = 20 });
}

test "a line is broken only where it lies in the ink's own rows" {
    const fonts = fonts_.Fonts.of(&DescenderFonts{});
    const atlas = try Atlas(.rg8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    _ = try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = 20, .codepoint = 'j' });
    const quads = pixel_grid.glyphQuads(fonts, atlas, "j", test_bounds, TestStyle{}, 1).?;
    const ink_bottom = quads.baseline + 6;
    const below: Edges = .{ .left = 0, .top = ink_bottom, .right = 10, .bottom = ink_bottom + 1 };
    var whole = underlinePieces(atlas, quads, below);
    try std.testing.expectEqual(below, whole.next());
    try std.testing.expectEqual(null, whole.next());
    const touching: Edges = .{ .left = 0, .top = ink_bottom - 1, .right = 10, .bottom = ink_bottom };
    var broken = underlinePieces(atlas, quads, touching);
    try std.testing.expectEqual(5, broken.next().?.left);
}

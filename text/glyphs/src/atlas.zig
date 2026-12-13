const std = @import("std");
const fonts_ = @import("fonts.zig");
const FontId = fonts_.FontId;
const pixel_grid = @import("pixel_grid.zig");
const Codepoints = @import("codepoints.zig").Codepoints;

/// How an atlas holds a texel, as the renderer's texture does.
pub const TexelLayout = enum {
    /// Four bytes: white, with the coverage in alpha, so a vertex color
    /// tints it. Between glyphs, all four are 0.
    rgba8,
    /// Two bytes: 255 inside a glyph and 0 between glyphs, then the
    /// coverage.
    rg8,

    pub fn Texel(comptime layout: TexelLayout) type {
        return switch (layout) {
            .rgba8 => [4]u8,
            .rg8 => [2]u8,
        };
    }

    fn inside(comptime layout: TexelLayout, coverage: u8) Texel(layout) {
        return switch (layout) {
            .rgba8 => .{ 255, 255, 255, coverage },
            .rg8 => .{ 255, coverage },
        };
    }
};

/// Glyphs rasterized on first use and packed into rows of one square
/// image, `side` texels wide, in the texels the renderer's texture takes.
/// Every byte it uses, the rasterizer's scratch among them, is reserved by
/// `create`. When a frame's glyphs do not fit
/// beside glyphs it no longer uses, it starts over with only that frame's;
/// when they would not fit even then, it keeps what fit.
///
/// ```zig
/// const atlas: *zui_glyphs.Atlas(.rgba8) = try .create(gpa);
/// // Each frame, before drawing it:
/// atlas.addFrameGlyphs(fonts, frame.commands(), pixels_per_unit);
/// if (atlas.texels_need_upload) upload(&atlas.texels);
/// atlas.texels_need_upload = false;
/// ```
pub fn Atlas(comptime texel_layout: TexelLayout) type {
    return struct {
        const Self = @This();

        pub const Texel = texel_layout.Texel();
        pub const side = 1024;
        /// Glyphs reach above the ascent and below the descent, so a raster
        /// may be taller than its pixel size.
        pub const max_raster_side = pixel_grid.max_pixel_size * 2;
        pub const scratch_bytes = 256 * 1024;
        const slot_count = 4096;
        const padding = 1;

        pub const Key = struct {
            font: FontId,
            pixel_size: u16,
            codepoint: u21,

            fn hash(key: Key) u64 {
                const packed_key = (@as(u64, key.font) << 48) | (@as(u64, key.pixel_size) << 32) | key.codepoint;
                return std.hash.int(packed_key);
            }
        };

        pub const Glyph = struct {
            x: u16 = 0,
            y: u16 = 0,
            width: u16 = 0,
            height: u16 = 0,
            offset_from_pen: [2]i16 = .{ 0, 0 },
        };

        const Slot = struct { key: Key, glyph: Glyph, last_used_frame: u32 };

        texels: [side * side]Texel,
        slots: [slot_count]?Slot,
        glyph_count: u32,
        frame: u32,
        glyphs_used_this_frame: u32,
        shelf_x: u32,
        shelf_y: u32,
        shelf_height: u32,
        coverage: [max_raster_side * max_raster_side]u8,
        scratch: [scratch_bytes]u8 align(16),
        /// The renderer clears this after uploading.
        texels_need_upload: bool,
        /// Frames that needed more glyphs than the atlas holds; the ones
        /// that did not fit were left out.
        overflows: u32,
        /// Glyphs left blank because the font system could not rasterize them.
        raster_refusals: u32,
        /// Glyphs left out because their box is wider or taller than
        /// `max_raster_side`. Each is kept as an empty glyph, so it is
        /// counted once until the atlas starts over.
        oversize_glyphs: u32,
        /// The times the atlas started over, each moving every glyph: a
        /// glyph found before the last one may no longer be where it was.
        resets: u32,

        pub fn create(gpa: std.mem.Allocator) error{OutOfMemory}!*Self {
            const atlas = try gpa.create(Self);
            atlas.overflows = 0;
            atlas.raster_refusals = 0;
            atlas.oversize_glyphs = 0;
            atlas.frame = 0;
            atlas.resets = 0;
            atlas.reset();
            return atlas;
        }

        pub fn destroy(self: *Self, gpa: std.mem.Allocator) void {
            gpa.destroy(self);
        }

        pub fn reset(self: *Self) void {
            @memset(&self.texels, std.mem.zeroes(Texel));
            self.slots = @splat(null);
            self.glyph_count = 0;
            self.glyphs_used_this_frame = 0;
            self.shelf_x = 0;
            self.shelf_y = 0;
            self.shelf_height = 0;
            self.texels_need_upload = true;
            self.resets +%= 1;
        }

        pub fn find(self: *const Self, key: Key) ?Glyph {
            const index = self.slotIndex(key) orelse return null;
            return self.slots[index].?.glyph;
        }

        fn slotIndex(self: *const Self, key: Key) ?usize {
            var index: usize = @intCast(key.hash() % slot_count);
            while (self.slots[index]) |slot| : (index = (index + 1) % slot_count) {
                if (std.meta.eql(slot.key, key)) return index;
            }
            return null;
        }

        /// The glyph, rasterized from `fonts` and packed first if it is new.
        /// A glyph too large for the atlas is kept empty, zero texels wide,
        /// and counted in `oversize_glyphs`; `error.Full` means there was
        /// no room left for it.
        pub fn findOrAdd(self: *Self, fonts: anytype, key: Key) error{Full}!Glyph {
            if (self.slotIndex(key)) |index| return self.useSlot(index);
            if (self.glyph_count * 4 >= slot_count * 3) return error.Full;
            const glyph_index = fonts.glyphIndex(key.font, key.codepoint);
            const pixel_size: f32 = @floatFromInt(key.pixel_size);
            const box = fonts.glyphBox(key.font, glyph_index, pixel_size);
            if (box.width > max_raster_side or box.height > max_raster_side) {
                self.oversize_glyphs += 1;
                self.insert(key, .{});
                return .{};
            }
            var glyph: Glyph = .{
                .width = @intCast(box.width),
                .height = @intCast(box.height),
                .offset_from_pen = .{ @intCast(box.offset_from_pen[0]), @intCast(box.offset_from_pen[1]) },
            };
            if (box.width != 0 and box.height != 0) {
                const position = try self.place(box.width, box.height);
                glyph.x = @intCast(position[0]);
                glyph.y = @intCast(position[1]);
                @memset(self.coverage[0 .. box.width * box.height], 0);
                if (!fonts.rasterize(key.font, glyph_index, pixel_size, box, &self.coverage, box.width, &self.scratch)) self.raster_refusals += 1;
                self.copyCoverage(glyph);
                self.texels_need_upload = true;
            }
            self.insert(key, glyph);
            return glyph;
        }

        /// Rasterizes every glyph that `commands`' text in `fonts` needs
        /// before any is drawn, so the texels are uploaded at most once a
        /// frame. If they do not all fit and the atlas holds glyphs this
        /// frame does not use, it starts over with only this frame's. If
        /// they still do not fit, the ones that did are kept and the frame
        /// is counted in `overflows`; the next frame with the same glyphs
        /// rasterizes nothing.
        pub fn addFrameGlyphs(self: *Self, fonts: anytype, commands: anytype, pixels_per_unit: f32) void {
            self.startFrame();
            if (self.addGlyphs(fonts, commands, pixels_per_unit)) return;
            if (self.holdsGlyphsThisFrameDoesNotUse()) {
                self.reset();
                if (self.addGlyphs(fonts, commands, pixels_per_unit)) return;
            }
            self.overflows += 1;
        }

        /// Begins a frame's use of glyphs, for a caller that adds them
        /// itself instead of through `addFrameGlyphs`, with `findOrAdd`
        /// and `markUsed`.
        pub fn startFrame(self: *Self) void {
            self.frame +%= 1;
            self.glyphs_used_this_frame = 0;
        }

        /// Counts the glyph as one this frame uses, as `findOrAdd` does,
        /// when the atlas holds it.
        pub fn markUsed(self: *Self, key: Key) void {
            if (self.slotIndex(key)) |index| _ = self.useSlot(index);
        }

        /// Whether starting over would make room: the atlas holds glyphs
        /// that this frame has not used.
        pub fn holdsGlyphsThisFrameDoesNotUse(self: *const Self) bool {
            return self.glyphs_used_this_frame < self.glyph_count;
        }

        fn useSlot(self: *Self, index: usize) Glyph {
            const slot = &self.slots[index].?;
            if (slot.last_used_frame != self.frame) {
                slot.last_used_frame = self.frame;
                self.glyphs_used_this_frame += 1;
            }
            return slot.glyph;
        }

        /// False when any glyph did not fit; every other one was still added.
        fn addGlyphs(self: *Self, fonts: anytype, commands: anytype, pixels_per_unit: f32) bool {
            var all_fit = true;
            for (commands) |command| switch (command.payload) {
                .text => |line| if (fonts.fontMetrics(line.style.font) != null) {
                    const pixel_size = pixel_grid.rasterPixelSize(line.style.size, pixels_per_unit);
                    var codepoints = Codepoints.init(line.content);
                    while (codepoints.next()) |codepoint| {
                        _ = self.findOrAdd(fonts, .{ .font = line.style.font, .pixel_size = pixel_size, .codepoint = codepoint }) catch {
                            all_fit = false;
                        };
                    }
                },
                else => {},
            };
            return all_fit;
        }

        fn place(self: *Self, width: u32, height: u32) error{Full}![2]u32 {
            if (self.shelf_x + width + padding > side) {
                self.shelf_y += self.shelf_height + padding;
                self.shelf_x = 0;
                self.shelf_height = 0;
            }
            if (self.shelf_y + height + padding > side) return error.Full;
            const position: [2]u32 = .{ self.shelf_x + padding, self.shelf_y + padding };
            self.shelf_x += width + padding;
            self.shelf_height = @max(self.shelf_height, height + padding);
            return position;
        }

        fn copyCoverage(self: *Self, glyph: Glyph) void {
            for (0..glyph.height) |row| {
                for (0..glyph.width) |column| {
                    self.texels[(@as(usize, glyph.y) + row) * side + glyph.x + column] = texel_layout.inside(self.coverage[row * glyph.width + column]);
                }
            }
        }

        fn insert(self: *Self, key: Key, glyph: Glyph) void {
            var index: usize = @intCast(key.hash() % slot_count);
            while (self.slots[index] != null) index = (index + 1) % slot_count;
            self.slots[index] = .{ .key = key, .glyph = glyph, .last_used_frame = self.frame };
            self.glyph_count += 1;
            self.glyphs_used_this_frame += 1;
        }
    };
}

const BoxFonts = @import("box_fonts.zig").BoxFonts;
const Fonts = fonts_.Fonts;

test "a full atlas refuses new glyphs and starts over empty after reset" {
    const atlas = try Atlas(.rg8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    var placed: u32 = 0;
    while (atlas.place(100, 100)) |_| placed += 1 else |_| {}
    try std.testing.expectEqual(@as(u32, 100), placed);
    atlas.reset();
    try std.testing.expectEqual([2]u32{ 1, 1 }, try atlas.place(100, 100));
}

test "a glyph is rasterized once, into texels of the layout asked for" {
    const atlas = try Atlas(.rgba8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    atlas.texels_need_upload = false;
    const glyph = try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = 20, .codepoint = 'W' });
    try std.testing.expect(atlas.texels_need_upload);
    try std.testing.expectEqual([4]u8{ 255, 255, 255, 255 }, atlas.texels[@as(usize, glyph.y) * 1024 + glyph.x]);
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0 }, atlas.texels[0]);
    atlas.texels_need_upload = false;
    try std.testing.expectEqual(glyph, try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = 20, .codepoint = 'W' }));
    try std.testing.expect(!atlas.texels_need_upload);
    const space = try atlas.findOrAdd(fonts, .{ .font = 0, .pixel_size = 20, .codepoint = ' ' });
    try std.testing.expectEqual(0, space.width);
    try std.testing.expect(!atlas.texels_need_upload);
}

const TestCommand = struct {
    payload: union(enum) {
        text: struct { content: []const u8, style: struct { font: FontId, size: f32 } },
        rectangle: void,
    },

    fn text(content: []const u8, font: FontId) TestCommand {
        return .{ .payload = .{ .text = .{ .content = content, .style = .{ .font = font, .size = 16 } } } };
    }
};

/// One font whose glyphs are squares of one side, one of them too large for
/// the atlas, counting what it rasterizes.
const SquareFonts = struct {
    square_side: u32,
    oversize_codepoint: ?u21 = null,
    rasterizations: *u32,

    pub fn fontMetrics(_: *const SquareFonts, font: FontId) ?fonts_.FontMetrics {
        return if (font == 0) BoxFonts.metrics else null;
    }

    pub fn advance(_: *const SquareFonts, _: FontId, _: u21) f32 {
        return 500;
    }

    pub fn glyphIndex(_: *const SquareFonts, _: FontId, codepoint: u21) fonts_.GlyphId {
        return codepoint;
    }

    pub fn glyphBox(self: *const SquareFonts, _: FontId, glyph: fonts_.GlyphId, _: f32) fonts_.GlyphBox {
        const square_side = if (self.oversize_codepoint != null and glyph == self.oversize_codepoint.?) Atlas(.rg8).max_raster_side + 1 else self.square_side;
        return .{ .offset_from_pen = .{ 0, -@as(i32, @intCast(square_side)) }, .width = square_side, .height = square_side };
    }

    pub fn rasterize(self: *const SquareFonts, _: FontId, _: fonts_.GlyphId, _: f32, box: fonts_.GlyphBox, coverage: []u8, stride: usize, _: []align(16) u8) bool {
        self.rasterizations.* += 1;
        for (0..box.height) |row| @memset(coverage[row * stride ..][0..box.width], 255);
        return true;
    }
};

const TextStyle = struct { font: FontId = 0, size: f32 = 16, letter_spacing: f32 = 0 };

fn expectGlyphWidth(atlas: anytype, codepoints: []const u8, width: ?u16) !void {
    for (codepoints) |codepoint| {
        const glyph = atlas.find(.{ .font = 0, .pixel_size = 16, .codepoint = codepoint });
        try std.testing.expectEqual(width, if (glyph) |found| found.width else null);
    }
}

test "a frame's glyphs are added before it is drawn, with nothing allocated after create" {
    var failing: std.testing.FailingAllocator = .init(std.testing.allocator, .{ .fail_index = 1 });
    const atlas = try Atlas(.rg8).create(failing.allocator());
    defer atlas.destroy(failing.allocator());
    const commands = [_]TestCommand{ .text("Hi", 1), .{ .payload = .rectangle }, .text("skipped", BoxFonts.font_count) };
    atlas.addFrameGlyphs(Fonts.of(&BoxFonts{}), &commands, 2);
    try std.testing.expect(atlas.find(.{ .font = 1, .pixel_size = 32, .codepoint = 'H' }) != null);
    try std.testing.expect(atlas.find(.{ .font = 1, .pixel_size = 32, .codepoint = 'i' }) != null);
    try std.testing.expectEqual(null, atlas.find(.{ .font = BoxFonts.font_count, .pixel_size = 32, .codepoint = 's' }));
    try std.testing.expectEqual(0, atlas.overflows);
    try std.testing.expectEqual(1, failing.allocations);
}

test "a glyph too large for the atlas is left out alone, and is not measured again" {
    const atlas = try Atlas(.rg8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    var rasterizations: u32 = 0;
    const square_fonts: SquareFonts = .{ .square_side = 10, .oversize_codepoint = 'M', .rasterizations = &rasterizations };
    const fonts = Fonts.of(&square_fonts);
    const commands = [_]TestCommand{ .text("AMB", 0), .text("CD", 0) };
    atlas.addFrameGlyphs(fonts, &commands, 1);
    try expectGlyphWidth(atlas, "ABCD", 10);
    try expectGlyphWidth(atlas, "M", 0);
    try std.testing.expectEqual(1, atlas.oversize_glyphs);
    try std.testing.expectEqual(0, atlas.overflows);
    try std.testing.expectEqual(4, rasterizations);

    var quads = pixel_grid.glyphQuads(fonts, atlas, "AMB", .{ .x = 0, .y = 0, .width = 100, .height = 20 }, TextStyle{}, 1).?;
    var drawn: u32 = 0;
    while (quads.next()) |_| drawn += 1;
    try std.testing.expectEqual(2, drawn);

    atlas.texels_need_upload = false;
    atlas.addFrameGlyphs(fonts, &commands, 1);
    try std.testing.expect(!atlas.texels_need_upload);
    try std.testing.expectEqual(4, rasterizations);
    try std.testing.expectEqual(1, atlas.oversize_glyphs);
}

test "a frame needing more glyphs than fit keeps what fit, and the next does not start over" {
    const atlas = try Atlas(.rg8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    var rasterizations: u32 = 0;
    const square_fonts: SquareFonts = .{ .square_side = 300, .rasterizations = &rasterizations };
    const commands = [_]TestCommand{.text("ABCDEFGHIJKL", 0)};
    atlas.addFrameGlyphs(Fonts.of(&square_fonts), &commands, 1);
    try expectGlyphWidth(atlas, "ABCDEFGHI", 300);
    try expectGlyphWidth(atlas, "JKL", null);
    try std.testing.expectEqual(1, atlas.overflows);
    try std.testing.expectEqual(9, rasterizations);

    atlas.texels_need_upload = false;
    atlas.addFrameGlyphs(Fonts.of(&square_fonts), &commands, 1);
    try std.testing.expect(!atlas.texels_need_upload);
    try expectGlyphWidth(atlas, "ABCDEFGHI", 300);
    try std.testing.expectEqual(2, atlas.overflows);
    try std.testing.expectEqual(9, rasterizations);
}

test "a frame that fits once the atlas starts over starts it over" {
    const atlas = try Atlas(.rg8).create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    var rasterizations: u32 = 0;
    const square_fonts: SquareFonts = .{ .square_side = 300, .rasterizations = &rasterizations };
    atlas.addFrameGlyphs(Fonts.of(&square_fonts), &[_]TestCommand{.text("ABCDEFGHI", 0)}, 1);
    atlas.addFrameGlyphs(Fonts.of(&square_fonts), &[_]TestCommand{.text("JKLMNOPQR", 0)}, 1);
    try expectGlyphWidth(atlas, "JKLMNOPQR", 300);
    try expectGlyphWidth(atlas, "ABCDEFGHI", null);
    try std.testing.expectEqual(0, atlas.overflows);
    try std.testing.expectEqual(18, rasterizations);
}

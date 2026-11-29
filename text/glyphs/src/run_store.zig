const std = @import("std");
const fonts_ = @import("fonts.zig");
const FontId = fonts_.FontId;
const layOut = @import("layout.zig").layOut;
const pixel_grid = @import("pixel_grid.zig");
const RunMetrics = pixel_grid.RunMetrics;
const GlyphQuad = pixel_grid.GlyphQuad;
const Codepoints = @import("codepoints.zig").Codepoints;

/// How much a `RunStore` reserves at `init`.
pub const RunStoreCapacities = struct {
    /// Texts kept, and the most text commands of one frame it serves.
    runs: u32 = 4096,
    /// Glyphs that cover a pixel, over every text kept.
    glyphs: u32 = 1 << 16,
    /// UTF-8 bytes, over every text kept.
    bytes: u32 = 1 << 17,
};

/// Each text's glyphs on the pixel grid, laid out and found in the atlas
/// once and kept from one frame to the next, so that a frame whose texts
/// have not changed lays none of them out. A text is kept by its bytes,
/// its style's `font`, `size` and `letter_spacing`, and the pixels per
/// unit; one the atlas started over without is laid out again. Every byte
/// is reserved by `init`. A text that does not fit beside the frame's
/// others is drawn as `glyphQuads` draws it and counted in
/// `texts_not_stored`. Its fonts are the same from frame to frame, as
/// the atlas's are.
///
/// ```zig
/// var store: zui_glyphs.RunStore(Atlas) = try .init(gpa, .{});
/// defer store.deinit(gpa);
/// // Each frame, in place of atlas.addFrameGlyphs:
/// store.addFrameGlyphs(atlas, fonts, frame.commands(), pixels_per_unit);
/// // For the frame's nth text command:
/// if (store.frameRun(text_ordinal)) |run| {
///     var quads = run.quads(command.bounds, pixels_per_unit);
///     while (quads.next()) |quad| texturedQuad(quad.position, quad.texture, line.style.color);
/// }
/// ```
pub fn RunStore(comptime AtlasType: type) type {
    return struct {
        const Self = @This();

        pub const StoredGlyph = struct {
            /// From the start of the run, along its baseline, in layout
            /// units.
            pen_x: f32,
            extent: pixel_grid.GlyphExtent,
            glyph: AtlasType.Glyph,
        };

        const Key = struct {
            hash: u64,
            text: TextKey,
        };

        /// What a text is kept by, but its bytes.
        const TextKey = struct {
            content_length: u32,
            font: FontId,
            size_bits: u32,
            letter_spacing_bits: u32,
            pixels_per_unit_bits: u32,
        };

        const Run = struct {
            key: Key,
            content_start: u32,
            glyph_start: u32,
            glyph_count: u32,
            metrics: RunMetrics,
            atlas_resets: u32,
            last_used_frame: u32,
            id: u32,
            /// Laid out again after the atlas started over, into a run of
            /// its own; dropped when the store is compacted.
            replaced: bool = false,
        };

        /// A text of the frame, as the store keeps it.
        pub const FrameRun = struct {
            glyphs: []const StoredGlyph,
            metrics: RunMetrics,
            /// The same for a text from one frame to the next for as long
            /// as the store keeps it, and never given to another: two
            /// frames' runs with the same id have the same glyphs.
            id: u32,

            /// Its glyphs' quads drawn in `bounds`, as `glyphQuads` gives
            /// them.
            pub fn quads(run: FrameRun, bounds: anytype, pixels_per_unit: f32) RunQuads {
                return .{
                    .glyphs = run.glyphs,
                    .origin_x = bounds.x,
                    .baseline = run.metrics.baselineIn(bounds, pixels_per_unit),
                    .units_per_raster_pixel = run.metrics.units_per_raster_pixel,
                    .pixels_per_unit = pixels_per_unit,
                };
            }
        };

        pub const RunQuads = struct {
            glyphs: []const StoredGlyph,
            next_index: usize = 0,
            origin_x: f32,
            baseline: f32,
            units_per_raster_pixel: f32,
            pixels_per_unit: f32,

            pub fn next(self: *RunQuads) ?GlyphQuad {
                if (self.next_index == self.glyphs.len) return null;
                const stored = self.glyphs[self.next_index];
                self.next_index += 1;
                return pixel_grid.glyphQuadAt(AtlasType.side, stored.glyph, stored.pen_x, self.origin_x, self.baseline, self.units_per_raster_pixel, self.pixels_per_unit);
            }
        };

        const no_run = std.math.maxInt(u32);

        runs: []Run,
        run_count: u32 = 0,
        /// Open addressing over `runs`: a run's index plus one, or 0.
        slots: []u32,
        glyphs: []StoredGlyph,
        glyph_count: u32 = 0,
        bytes: []u8,
        byte_count: u32 = 0,
        /// The run of each of the frame's text commands, in order, or
        /// `no_run`.
        frame_runs: []u32,
        frame_text_count: u32 = 0,
        /// The text commands of the pass before, whose runs `frame_runs`
        /// holds past `frame_text_count`.
        previous_text_count: u32 = 0,
        /// Where compaction moved each run.
        moved_runs: []u32,
        compacted_this_pass: bool = false,
        frame: u32 = 0,
        next_run_id: u32 = 0,
        /// The last frame's texts drawn without the store, which their
        /// frame filled: each was drawn the same, laid out again.
        texts_not_stored: u32 = 0,

        pub fn init(gpa: std.mem.Allocator, capacities: RunStoreCapacities) error{OutOfMemory}!Self {
            const runs = try gpa.alloc(Run, capacities.runs);
            errdefer gpa.free(runs);
            const slots = try gpa.alloc(u32, std.math.ceilPowerOfTwoAssert(u32, @max(2, capacities.runs * 2)));
            errdefer gpa.free(slots);
            const glyphs = try gpa.alloc(StoredGlyph, capacities.glyphs);
            errdefer gpa.free(glyphs);
            const bytes = try gpa.alloc(u8, capacities.bytes);
            errdefer gpa.free(bytes);
            const frame_runs = try gpa.alloc(u32, capacities.runs);
            errdefer gpa.free(frame_runs);
            const moved_runs = try gpa.alloc(u32, capacities.runs);
            @memset(slots, 0);
            return .{ .runs = runs, .slots = slots, .glyphs = glyphs, .bytes = bytes, .frame_runs = frame_runs, .moved_runs = moved_runs };
        }

        pub fn deinit(self: *Self, gpa: std.mem.Allocator) void {
            gpa.free(self.moved_runs);
            gpa.free(self.frame_runs);
            gpa.free(self.bytes);
            gpa.free(self.glyphs);
            gpa.free(self.slots);
            gpa.free(self.runs);
        }

        /// What `atlas.addFrameGlyphs` does, adding the glyphs of every
        /// text the store does not hold, and finding each of the frame's
        /// texts for `frameRun`.
        pub fn addFrameGlyphs(self: *Self, atlas: *AtlasType, fonts: anytype, commands: anytype, pixels_per_unit: f32) void {
            atlas.startFrame();
            self.frame +%= 1;
            if (self.addGlyphs(atlas, fonts, commands, pixels_per_unit)) return;
            self.markStoredGlyphsUsed(atlas);
            if (atlas.holdsGlyphsThisFrameDoesNotUse()) {
                atlas.reset();
                if (self.addGlyphs(atlas, fonts, commands, pixels_per_unit)) return;
            }
            atlas.overflows += 1;
        }

        /// The frame's text command with `text_ordinal` text commands
        /// before it, or null when the store does not hold it.
        pub inline fn frameRun(self: *const Self, text_ordinal: u32) ?FrameRun {
            if (text_ordinal >= @min(self.frame_text_count, self.frame_runs.len)) return null;
            const index = self.frame_runs[text_ordinal];
            if (index == no_run) return null;
            const run = &self.runs[index];
            return .{ .glyphs = self.glyphs[run.glyph_start..][0..run.glyph_count], .metrics = run.metrics, .id = run.id };
        }

        /// False when any glyph did not fit in the atlas.
        fn addGlyphs(self: *Self, atlas: *AtlasType, fonts: anytype, commands: anytype, pixels_per_unit: f32) bool {
            self.previous_text_count = self.frame_text_count;
            self.frame_text_count = 0;
            self.texts_not_stored = 0;
            self.compacted_this_pass = false;
            var all_fit = true;
            for (commands) |command| switch (command.payload) {
                .text => |line| {
                    const run_index = self.runOf(atlas, fonts, line.content, line.style, pixels_per_unit, &all_fit);
                    if (self.frame_text_count < self.frame_runs.len) self.frame_runs[self.frame_text_count] = run_index;
                    self.frame_text_count += 1;
                },
                else => {},
            };
            return all_fit;
        }

        fn runOf(self: *Self, atlas: *AtlasType, fonts: anytype, content: []const u8, style: anytype, pixels_per_unit: f32, all_fit: *bool) u32 {
            const ordinal_fits = self.frame_text_count < self.frame_runs.len;
            const text_key = textKeyOf(content, style, pixels_per_unit);
            if (ordinal_fits) if (self.previousPassRun(atlas, text_key, content)) |index| {
                self.runs[index].last_used_frame = self.frame;
                return index;
            };
            const key: Key = .{ .hash = hashOf(content, text_key), .text = text_key };
            if (ordinal_fits) if (self.find(key, content)) |slot| {
                const run = &self.runs[self.slots[slot] - 1];
                if (run.atlas_resets == atlas.resets) {
                    run.last_used_frame = self.frame;
                    return self.slots[slot] - 1;
                }
            };
            var layout = layOut(fonts, content, style, .pixel_grid) orelse return no_run;
            const metrics: RunMetrics = .of(layout.fontMetrics().?, style.size, pixels_per_unit);
            if (!self.hasRoomFor(content) and !self.compacted_this_pass) self.compact();
            const storable = ordinal_fits and self.hasRoomFor(content);
            if (!storable) self.texts_not_stored += 1;
            const glyph_start = self.glyph_count;
            var complete = true;
            while (layout.next()) |placed| {
                const glyph = atlas.findOrAdd(fonts, .{ .font = placed.font, .pixel_size = metrics.pixel_size, .codepoint = placed.codepoint }) catch {
                    complete = false;
                    continue;
                };
                if (!storable or glyph.width == 0) continue;
                self.glyphs[self.glyph_count] = .{ .pen_x = placed.x, .extent = .of(glyph, metrics.units_per_raster_pixel), .glyph = glyph };
                self.glyph_count += 1;
            }
            if (!complete) {
                all_fit.* = false;
                self.glyph_count = glyph_start;
                return no_run;
            }
            if (!storable) return no_run;
            const index = self.run_count;
            @memcpy(self.bytes[self.byte_count..][0..content.len], content);
            self.runs[index] = .{
                .key = key,
                .content_start = self.byte_count,
                .glyph_start = glyph_start,
                .glyph_count = self.glyph_count - glyph_start,
                .metrics = metrics,
                .atlas_resets = atlas.resets,
                .last_used_frame = self.frame,
                .id = self.next_run_id,
            };
            self.next_run_id +%= 1;
            self.byte_count += @intCast(content.len);
            self.run_count += 1;
            if (self.find(key, content)) |slot| {
                self.runs[self.slots[slot] - 1].replaced = true;
                self.slots[slot] = index + 1;
            } else self.insertSlot(index);
            return index;
        }

        /// A text has at most one glyph a byte.
        fn hasRoomFor(self: *const Self, content: []const u8) bool {
            return self.run_count < self.runs.len and
                content.len <= self.bytes.len - self.byte_count and
                content.len <= self.glyphs.len - self.glyph_count;
        }

        fn textKeyOf(content: []const u8, style: anytype, pixels_per_unit: f32) TextKey {
            return .{
                .content_length = @intCast(content.len),
                .font = style.font,
                .size_bits = @bitCast(@as(f32, style.size)),
                .letter_spacing_bits = @bitCast(@as(f32, style.letter_spacing)),
                .pixels_per_unit_bits = @bitCast(pixels_per_unit),
            };
        }

        fn hashOf(content: []const u8, text_key: TextKey) u64 {
            const style_bits: [4]u32 = .{ text_key.font, text_key.size_bits, text_key.letter_spacing_bits, text_key.pixels_per_unit_bits };
            var hasher: std.hash.Wyhash = .init(0);
            hasher.update(std.mem.asBytes(&style_bits));
            hasher.update(content);
            return hasher.final();
        }

        /// The run the pass before found for the text command with as many
        /// before it as this one, when it is still the run `find` would
        /// find for this text: a frame like the last finds each of its
        /// texts without hashing it.
        fn previousPassRun(self: *const Self, atlas: *const AtlasType, text_key: TextKey, content: []const u8) ?u32 {
            if (self.frame_text_count >= self.previous_text_count) return null;
            const index = self.frame_runs[self.frame_text_count];
            if (index >= self.run_count) return null;
            const run = &self.runs[index];
            if (run.replaced or run.atlas_resets != atlas.resets or !std.meta.eql(run.key.text, text_key)) return null;
            if (!std.mem.eql(u8, self.bytes[run.content_start..][0..text_key.content_length], content)) return null;
            return index;
        }

        /// The slot of the run kept for `key` and `content`, the last laid
        /// out if the atlas started over since.
        fn find(self: *const Self, key: Key, content: []const u8) ?usize {
            const mask = self.slots.len - 1;
            var slot: usize = @intCast(key.hash & mask);
            while (self.slots[slot] != 0) : (slot = (slot + 1) & mask) {
                const run = &self.runs[self.slots[slot] - 1];
                if (std.meta.eql(run.key, key) and std.mem.eql(u8, self.bytes[run.content_start..][0..run.key.text.content_length], content)) return slot;
            }
            return null;
        }

        fn insertSlot(self: *Self, index: u32) void {
            const mask = self.slots.len - 1;
            var slot: usize = @intCast(self.runs[index].key.hash & mask);
            while (self.slots[slot] != 0) slot = (slot + 1) & mask;
            self.slots[slot] = index + 1;
        }

        /// Keeps only the runs this frame has used, moving them to the
        /// front, once a pass.
        fn compact(self: *Self) void {
            self.compacted_this_pass = true;
            const runs_before = self.run_count;
            var kept: u32 = 0;
            var glyph_count: u32 = 0;
            var byte_count: u32 = 0;
            for (self.runs[0..self.run_count], self.moved_runs[0..self.run_count]) |run, *moved_to| {
                if (run.replaced or run.last_used_frame != self.frame) {
                    moved_to.* = no_run;
                    continue;
                }
                var moved = run;
                moved.glyph_start = glyph_count;
                moved.content_start = byte_count;
                std.mem.copyForwards(StoredGlyph, self.glyphs[glyph_count..][0..run.glyph_count], self.glyphs[run.glyph_start..][0..run.glyph_count]);
                std.mem.copyForwards(u8, self.bytes[byte_count..][0..run.key.text.content_length], self.bytes[run.content_start..][0..run.key.text.content_length]);
                glyph_count += run.glyph_count;
                byte_count += run.key.text.content_length;
                self.runs[kept] = moved;
                moved_to.* = kept;
                kept += 1;
            }
            self.run_count = kept;
            self.glyph_count = glyph_count;
            self.byte_count = byte_count;
            @memset(self.slots, 0);
            for (0..kept) |index| self.insertSlot(@intCast(index));
            const runs_of_both_passes = @max(self.frame_text_count, self.previous_text_count);
            for (self.frame_runs[0..@min(runs_of_both_passes, self.frame_runs.len)]) |*frame_run| {
                if (frame_run.* < runs_before) frame_run.* = self.moved_runs[frame_run.*];
            }
        }

        /// Counts the glyphs of the frame's texts found in the store as
        /// used, as laying them out would have.
        fn markStoredGlyphsUsed(self: *const Self, atlas: *AtlasType) void {
            for (self.frame_runs[0..@min(self.frame_text_count, self.frame_runs.len)]) |index| {
                if (index == no_run) continue;
                const run = &self.runs[index];
                var codepoints = Codepoints.init(self.bytes[run.content_start..][0..run.key.text.content_length]);
                while (codepoints.next()) |codepoint| atlas.markUsed(.{ .font = run.key.text.font, .pixel_size = run.metrics.pixel_size, .codepoint = codepoint });
            }
        }
    };
}

const BoxFonts = @import("box_fonts.zig").BoxFonts;
const Fonts = fonts_.Fonts;
const Atlas = @import("atlas.zig").Atlas(.rg8);
const Store = RunStore(Atlas);

const TestCommand = struct {
    payload: union(enum) {
        text: struct { content: []const u8, style: TestStyle },
        rectangle: void,
    },

    fn text(content: []const u8, style: TestStyle) TestCommand {
        return .{ .payload = .{ .text = .{ .content = content, .style = style } } };
    }
};

const TestStyle = struct { font: FontId = 0, size: f32 = 16, letter_spacing: f32 = 0 };

/// The box fonts, counting the advances asked of them.
const CountingFonts = struct {
    boxes: BoxFonts = .{},
    advances: u32 = 0,

    pub fn fontMetrics(self: *const CountingFonts, font: FontId) ?fonts_.FontMetrics {
        return self.boxes.fontMetrics(font);
    }

    pub fn advance(self: *const CountingFonts, font: FontId, codepoint: u21) f32 {
        @constCast(self).advances += 1;
        return self.boxes.advance(font, codepoint);
    }

    pub fn glyphIndex(self: *const CountingFonts, font: FontId, codepoint: u21) fonts_.GlyphId {
        return self.boxes.glyphIndex(font, codepoint);
    }

    pub fn glyphBox(self: *const CountingFonts, font: FontId, glyph: fonts_.GlyphId, pixel_size: f32) fonts_.GlyphBox {
        return self.boxes.glyphBox(font, glyph, pixel_size);
    }

    pub fn rasterize(self: *const CountingFonts, font: FontId, glyph: fonts_.GlyphId, pixel_size: f32, box: fonts_.GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
        return self.boxes.rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
    }
};

const test_bounds = .{ .x = 10.3, .y = 5.2, .width = 200, .height = 30 };

/// Every text of the frame the store holds draws as `glyphQuads` draws
/// it, and each that it lacks is one of `not_stored`.
fn expectQuadsOfGlyphQuads(store: *const Store, atlas: *const Atlas, fonts: Fonts, commands: []const TestCommand, pixels_per_unit: f32, not_stored: u32) !void {
    var text_ordinal: u32 = 0;
    var lacking: u32 = 0;
    for (commands) |command| switch (command.payload) {
        .text => |line| {
            defer text_ordinal += 1;
            const run = store.frameRun(text_ordinal) orelse {
                lacking += 1;
                continue;
            };
            var expected = pixel_grid.glyphQuads(fonts, atlas, line.content, test_bounds, line.style, pixels_per_unit).?;
            var stored = run.quads(test_bounds, pixels_per_unit);
            while (expected.next()) |quad| try std.testing.expectEqual(quad, stored.next().?);
            try std.testing.expectEqual(null, stored.next());
        },
        .rectangle => {},
    };
    try std.testing.expectEqual(not_stored, lacking);
}

test "a warm frame lays no text out again, and its quads are glyphQuads'" {
    var failing: std.testing.FailingAllocator = .init(std.testing.allocator, .{ .fail_index = 7 });
    const atlas: *Atlas = try .create(failing.allocator());
    defer atlas.destroy(failing.allocator());
    var store: Store = try .init(failing.allocator(), .{});
    defer store.deinit(failing.allocator());
    var counting: CountingFonts = .{};
    const fonts = Fonts.of(&counting);
    const commands = [_]TestCommand{ .text("Hi W", .{ .letter_spacing = 0.3 }), .{ .payload = .rectangle }, .text("Hi W", .{ .font = 1, .size = 20 }), .text("Hi W", .{ .letter_spacing = 0.3 }) };
    store.addFrameGlyphs(atlas, fonts, &commands, 1.5);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &commands, 1.5, 0);
    try std.testing.expectEqual(2, store.run_count);

    counting.advances = 0;
    atlas.changed = false;
    store.addFrameGlyphs(atlas, fonts, &commands, 1.5);
    try std.testing.expectEqual(0, counting.advances);
    try std.testing.expect(!atlas.changed);
    try std.testing.expectEqual(2, store.run_count);
    try std.testing.expectEqual(0, store.texts_not_stored);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &commands, 1.5, 0);

    store.addFrameGlyphs(atlas, fonts, &commands, 2);
    try std.testing.expectEqual(4, store.run_count);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &commands, 2, 0);
    try std.testing.expectEqual(7, failing.allocations);
}

test "a text in a font the fonts lack is not kept, and is not found" {
    var store: Store = try .init(std.testing.allocator, .{});
    defer store.deinit(std.testing.allocator);
    const atlas: *Atlas = try .create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    store.addFrameGlyphs(atlas, Fonts.of(&BoxFonts{}), &[_]TestCommand{ .text("missing", .{ .font = BoxFonts.font_count }), .text("kept", .{}) }, 1);
    try std.testing.expectEqual(null, store.frameRun(0));
    try std.testing.expect(store.frameRun(1) != null);
    try std.testing.expectEqual(null, store.frameRun(2));
    try std.testing.expectEqual(0, store.texts_not_stored);
}

test "texts that do not fit beside the frame's others are counted, and drawn as glyphQuads draws them" {
    var store: Store = try .init(std.testing.allocator, .{ .runs = 2, .glyphs = 64, .bytes = 10 });
    defer store.deinit(std.testing.allocator);
    const atlas: *Atlas = try .create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    const commands = [_]TestCommand{ .text("Wide", .{}), .text("Wider", .{}), .text("W", .{}), .text("i", .{}) };
    store.addFrameGlyphs(atlas, fonts, &commands, 1);
    try std.testing.expect(store.frameRun(0) != null);
    try std.testing.expect(store.frameRun(1) != null);
    try std.testing.expectEqual(null, store.frameRun(2));
    try std.testing.expectEqual(null, store.frameRun(3));
    try std.testing.expectEqual(2, store.texts_not_stored);
    for ("Wideri") |codepoint| try std.testing.expect(atlas.find(.{ .font = 0, .pixel_size = 16, .codepoint = codepoint }) != null);
}

test "texts no longer drawn make way for new ones" {
    var store: Store = try .init(std.testing.allocator, .{ .runs = 2, .glyphs = 64, .bytes = 10 });
    defer store.deinit(std.testing.allocator);
    const atlas: *Atlas = try .create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    store.addFrameGlyphs(atlas, fonts, &[_]TestCommand{ .text("Wide", .{}), .text("Wider", .{}) }, 1);
    const commands = [_]TestCommand{ .text("Wider", .{}), .text("Wid", .{}) };
    store.addFrameGlyphs(atlas, fonts, &commands, 1);
    try std.testing.expectEqual(0, store.texts_not_stored);
    try std.testing.expectEqual(2, store.run_count);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &commands, 1, 0);
}

test "texts that moved since the last frame, or were compacted away under it, are found by their bytes" {
    var store: Store = try .init(std.testing.allocator, .{ .runs = 3, .glyphs = 64, .bytes = 12 });
    defer store.deinit(std.testing.allocator);
    const atlas: *Atlas = try .create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    store.addFrameGlyphs(atlas, fonts, &[_]TestCommand{ .text("Wide", .{}), .text("Wider", .{}) }, 1);
    const swapped = [_]TestCommand{ .text("Wider", .{}), .text("Wide", .{}) };
    store.addFrameGlyphs(atlas, fonts, &swapped, 1);
    try std.testing.expectEqual(2, store.run_count);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &swapped, 1, 0);
    store.addFrameGlyphs(atlas, fonts, &swapped, 1);
    try std.testing.expectEqual(2, store.run_count);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &swapped, 1, 0);

    const crowded = [_]TestCommand{ .text("iiiiii", .{}), .text("Wide", .{}) };
    store.addFrameGlyphs(atlas, fonts, &crowded, 1);
    try std.testing.expectEqual(0, store.texts_not_stored);
    try std.testing.expectEqual(2, store.run_count);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &crowded, 1, 0);
}

test "a text the atlas started over without is laid out again" {
    var store: Store = try .init(std.testing.allocator, .{});
    defer store.deinit(std.testing.allocator);
    const atlas: *Atlas = try .create(std.testing.allocator);
    defer atlas.destroy(std.testing.allocator);
    const fonts = Fonts.of(&BoxFonts{});
    store.addFrameGlyphs(atlas, fonts, &[_]TestCommand{.text("iW", .{})}, 1);
    atlas.reset();
    const commands = [_]TestCommand{ .text("Wi", .{}), .text("iW", .{}) };
    store.addFrameGlyphs(atlas, fonts, &commands, 1);
    try expectQuadsOfGlyphQuads(&store, atlas, fonts, &commands, 1, 0);
    try std.testing.expectEqual(3, store.run_count);
}

/// One font whose glyphs are squares too large for more than nine to fit
/// in an atlas.
const LargeSquareFonts = struct {
    pub fn fontMetrics(_: *const LargeSquareFonts, font: FontId) ?fonts_.FontMetrics {
        return if (font == 0) BoxFonts.metrics else null;
    }

    pub fn advance(_: *const LargeSquareFonts, _: FontId, _: u21) f32 {
        return 500;
    }

    pub fn glyphIndex(_: *const LargeSquareFonts, _: FontId, codepoint: u21) fonts_.GlyphId {
        return codepoint;
    }

    pub fn glyphBox(_: *const LargeSquareFonts, _: FontId, _: fonts_.GlyphId, _: f32) fonts_.GlyphBox {
        return .{ .offset = .{ 0, -300 }, .width = 300, .height = 300 };
    }

    pub fn rasterize(_: *const LargeSquareFonts, _: FontId, _: fonts_.GlyphId, _: f32, _: fonts_.GlyphBox, _: []u8, _: usize, _: []align(16) u8) bool {
        return true;
    }
};

test "the atlas fills and starts over as it does without the store" {
    const fonts = Fonts.of(&LargeSquareFonts{});
    const frames = [_][]const TestCommand{
        &.{ .text("ABC", .{}), .text("DEF", .{}) },
        &.{ .text("ABC", .{}), .text("GHI", .{}) },
        &.{ .text("ABC", .{}), .text("JKL", .{}) },
        &.{ .text("ABC", .{}), .text("JKL", .{}), .text("MNOPQR", .{}) },
        &.{ .text("ABC", .{}), .text("JKL", .{}) },
    };
    const alone: *Atlas = try .create(std.testing.allocator);
    defer alone.destroy(std.testing.allocator);
    const beside_store: *Atlas = try .create(std.testing.allocator);
    defer beside_store.destroy(std.testing.allocator);
    var store: Store = try .init(std.testing.allocator, .{});
    defer store.deinit(std.testing.allocator);
    for (frames) |commands| {
        alone.addFrameGlyphs(fonts, commands, 1);
        store.addFrameGlyphs(beside_store, fonts, commands, 1);
        try std.testing.expectEqual(alone.overflows, beside_store.overflows);
        try std.testing.expectEqual(alone.resets, beside_store.resets);
        try std.testing.expectEqualSlices(?Atlas.Glyph, &glyphsOf(alone), &glyphsOf(beside_store));
        const incomplete: u32 = if (beside_store.overflows > 0 and commands.len == 3) 1 else 0;
        try expectQuadsOfGlyphQuads(&store, beside_store, fonts, commands, 1, incomplete);
    }
    try std.testing.expectEqual(1, alone.overflows);
    try std.testing.expectEqual(2, alone.resets);
}

fn glyphsOf(atlas: *const Atlas) [26]?Atlas.Glyph {
    var glyphs: [26]?Atlas.Glyph = undefined;
    for (&glyphs, 'A'..) |*glyph, codepoint| glyph.* = atlas.find(.{ .font = 0, .pixel_size = 16, .codepoint = @intCast(codepoint) });
    return glyphs;
}

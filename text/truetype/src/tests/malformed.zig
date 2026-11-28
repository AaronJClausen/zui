const std = @import("std");
const zui_glyphs = @import("zui_glyphs");
const zui_fonts = @import("zui_fonts");
const Face = @import("../face.zig").Face;
const collectionOf = @import("collections.zig").collectionOf;

const max_side = 2 * zui_glyphs.max_pixel_size;
const scratch_bytes = 256 * 1024;

/// What reading and drawing a font needs, made once for many fonts.
const Workspace = struct {
    coverage: []u8,
    scratch: []align(16) u8,

    fn init(gpa: std.mem.Allocator) !Workspace {
        const coverage = try gpa.alloc(u8, max_side * max_side);
        errdefer gpa.free(coverage);
        return .{ .coverage = coverage, .scratch = try gpa.alignedAlloc(u8, .@"16", scratch_bytes) };
    }

    fn deinit(self: Workspace, gpa: std.mem.Allocator) void {
        gpa.free(self.coverage);
        gpa.free(self.scratch);
    }

    /// Reads every face `data` holds and, of each one that loads, measures
    /// and rasterizes the glyphs `glyphs` names at two sizes: a box too
    /// large for an atlas is cut to one that fits, so its outline still
    /// reaches past it. A malformed font must fail here only by a panic,
    /// which Debug and ReleaseSafe raise on any read past the bytes.
    fn exercise(self: Workspace, data: []const u8, glyphs: anytype) void {
        const face_count = @min(Face.countIn(data), 4);
        for (0..face_count + 1) |face_index| {
            const face = Face.initInCollection(data, @intCast(face_index)) catch continue;
            for ([_]u21{ 0, 'A', 'o', 0xe9, 0x2014, 0xffff, 0x10000, 0x10ffff }) |codepoint| {
                std.mem.doNotOptimizeAway(face.advance(codepoint));
                std.mem.doNotOptimizeAway(face.glyphIndex(codepoint));
            }
            var glyph_choices = glyphs;
            while (glyph_choices.next(face.font.glyph_count + 2)) |glyph| for ([_]f32{ 9, 31 }) |pixel_size| {
                var box = face.glyphBox(glyph, pixel_size);
                box.width = @min(box.width, max_side);
                box.height = @min(box.height, max_side);
                std.mem.doNotOptimizeAway(face.rasterize(glyph, pixel_size, box, self.coverage, box.width, self.scratch));
            };
        }
    }
};

/// Every glyph id below the count it is given.
const EveryGlyph = struct {
    next_glyph: u32 = 0,

    fn next(self: *EveryGlyph, count: u32) ?u32 {
        if (self.next_glyph >= count) return null;
        defer self.next_glyph += 1;
        return self.next_glyph;
    }
};

/// Where a table lies in a font, read without the parser under test.
const TableLocation = struct { record: usize, start: usize, length: usize };

fn tableIn(font: []const u8, comptime tag: *const [4]u8) TableLocation {
    const table_count = std.mem.readInt(u16, font[4..6], .big);
    for (0..table_count) |index| {
        const record = 12 + 16 * index;
        if (!std.mem.eql(u8, font[record..][0..4], tag)) continue;
        return .{
            .record = record,
            .start = std.mem.readInt(u32, font[record + 8 ..][0..4], .big),
            .length = std.mem.readInt(u32, font[record + 12 ..][0..4], .big),
        };
    }
    unreachable;
}

fn subtableOf(font: []const u8, cmap: TableLocation, record: usize) usize {
    return cmap.start + std.mem.readInt(u32, font[cmap.start + 4 + 8 * record + 4 ..][0..4], .big);
}

fn writeAt(font: []u8, comptime T: type, offset: usize, value: T) void {
    std.mem.writeInt(T, font[offset..][0..@sizeOf(T)], value, .big);
}

/// Where glyph `glyph`'s bytes start in `font`.
fn glyphStart(font: []const u8, glyph: u32) usize {
    const face = Face.init(font) catch unreachable;
    return @intFromPtr(face.font.glyphData(glyph).?.ptr) - @intFromPtr(font.ptr);
}

fn contourCount(font: []const u8, glyph: u32) i16 {
    return std.mem.readInt(i16, font[glyphStart(font, glyph)..][0..2], .big);
}

/// The first glyphs, in order, with `count` contours or more, or composite
/// when `count` is negative.
fn glyphsWith(font: []const u8, count: i16, found: []u32) void {
    const face = Face.init(font) catch unreachable;
    var filled: usize = 0;
    for (0..face.font.glyph_count) |glyph| {
        if (filled == found.len) return;
        if (face.font.glyphData(@intCast(glyph)) == null) continue;
        const contours = contourCount(font, @intCast(glyph));
        if ((count < 0 and contours < 0) or (count > 0 and contours >= count)) {
            found[filled] = @intCast(glyph);
            filled += 1;
        }
    }
    unreachable;
}

/// A copy of `base` for one case to break, kept to be read until the test
/// ends.
const Corpus = struct {
    gpa: std.mem.Allocator,
    workspace: Workspace,
    cases: u32 = 0,
    refused: u32 = 0,

    fn copy(self: *Corpus, base: []const u8) ![]u8 {
        return self.gpa.dupe(u8, base);
    }

    fn check(self: *Corpus, font: []u8) void {
        defer self.gpa.free(font);
        self.cases += 1;
        if (Face.countIn(font) == 0 or (Face.init(font) catch null) == null) self.refused += 1;
        self.workspace.exercise(font, EveryGlyph{});
    }

    fn expectRefused(self: *Corpus, font: []u8) !void {
        defer self.gpa.free(font);
        self.cases += 1;
        self.refused += 1;
        try std.testing.expectError(error.InvalidFont, Face.init(font));
    }
};

const required_tables = [_]*const [4]u8{ "head", "hhea", "maxp", "hmtx", "loca", "glyf", "cmap" };

test "malformed fonts are refused, or read and drawn without reading past their bytes" {
    const gpa = std.testing.allocator;
    var corpus: Corpus = .{ .gpa = gpa, .workspace = try .init(gpa) };
    defer corpus.workspace.deinit(gpa);
    const base = zui_fonts.atkinson_hyperlegible_regular;
    const long_offsets_base = zui_fonts.liberation_mono_regular;

    for ([_]usize{ 0, 1, 4, 11, 12, 13, 12 + 16 * 3 + 7, 12 + 16 * 17 + 15 }) |length| corpus.check(try gpa.dupe(u8, base[0..length]));
    inline for (required_tables ++ [_]*const [4]u8{"OS/2"}) |tag| {
        const table = tableIn(base, tag);
        for ([_]usize{ table.start, table.start + 1, table.start + table.length / 2, table.start + table.length - 1 }) |length| {
            corpus.check(try gpa.dupe(u8, base[0..length]));
        }
        for ([_]u32{ @intCast(base.len - 2), @intCast(base.len), 0xffff_fff0 }) |start| {
            const font = try corpus.copy(base);
            writeAt(font, u32, table.record + 8, start);
            corpus.check(font);
        }
        for ([_]u32{ 0xffff_ffff, @intCast(base.len) }) |length| {
            const font = try corpus.copy(base);
            writeAt(font, u32, table.record + 12, length);
            corpus.check(font);
        }
        const overlapping = try corpus.copy(base);
        writeAt(overlapping, u32, table.record + 8, @intCast(tableIn(base, "glyf").start));
        corpus.check(overlapping);
    }
    inline for (required_tables) |tag| {
        const font = try corpus.copy(base);
        font[tableIn(base, tag).record] = 'x';
        try corpus.expectRefused(font);
    }

    const head = tableIn(base, "head");
    const units_per_em_zero = try corpus.copy(base);
    writeAt(units_per_em_zero, u16, head.start + 18, 0);
    try corpus.expectRefused(units_per_em_zero);
    for ([_]i16{ 2, -1 }) |format| {
        const font = try corpus.copy(base);
        writeAt(font, i16, head.start + 50, format);
        try corpus.expectRefused(font);
    }
    const short_offsets_read_long = try corpus.copy(base);
    writeAt(short_offsets_read_long, i16, head.start + 50, 1);
    corpus.check(short_offsets_read_long);

    const hhea = tableIn(base, "hhea");
    const no_metrics = try corpus.copy(base);
    writeAt(no_metrics, u16, hhea.start + 34, 0);
    try corpus.expectRefused(no_metrics);
    const metrics_past_the_table = try corpus.copy(base);
    writeAt(metrics_past_the_table, u16, hhea.start + 34, 0xffff);
    try corpus.expectRefused(metrics_past_the_table);
    const ascent_below_descent = try corpus.copy(base);
    writeAt(ascent_below_descent, i16, hhea.start + 4, -2000);
    try corpus.expectRefused(ascent_below_descent);

    const maxp = tableIn(base, "maxp");
    for ([_]u16{ 0, 0xffff }) |glyph_count| {
        const font = try corpus.copy(base);
        writeAt(font, u16, maxp.start + 4, glyph_count);
        corpus.check(font);
    }

    const loca = tableIn(base, "loca");
    const decreasing_offsets = try corpus.copy(base);
    for (0..20) |entry| writeAt(decreasing_offsets, u16, loca.start + 2 * (entry + 30), @intCast(1000 - 10 * entry));
    corpus.check(decreasing_offsets);
    const offsets_past_glyf = try corpus.copy(base);
    for (0..40) |entry| writeAt(offsets_past_glyf, u16, loca.start + 2 * (entry + 30), 0xffff);
    corpus.check(offsets_past_glyf);
    const long_loca = tableIn(long_offsets_base, "loca");
    const long_offsets_past_glyf = try corpus.copy(long_offsets_base);
    for (0..40) |entry| writeAt(long_offsets_past_glyf, u32, long_loca.start + 4 * (entry + 30), 0xffff_ff00 + @as(u32, @intCast(entry)));
    corpus.check(long_offsets_past_glyf);

    var simple: [1]u32 = undefined;
    glyphsWith(base, 2, &simple);
    const simple_start = glyphStart(base, simple[0]);
    for ([_]i16{ 0x7fff, 3000 }) |contours| {
        const font = try corpus.copy(base);
        writeAt(font, i16, simple_start, contours);
        corpus.check(font);
    }
    const simple_contours: usize = @intCast(contourCount(base, simple[0]));
    const instruction_length_at = simple_start + 10 + 2 * simple_contours;
    const decreasing_ends = try corpus.copy(base);
    writeAt(decreasing_ends, u16, simple_start + 12, 0);
    writeAt(decreasing_ends, u16, simple_start + 10, 40);
    corpus.check(decreasing_ends);
    const ends_past_the_data = try corpus.copy(base);
    writeAt(ends_past_the_data, u16, simple_start + 12, 0xfffe);
    corpus.check(ends_past_the_data);
    const instructions_past_the_data = try corpus.copy(base);
    writeAt(instructions_past_the_data, u16, instruction_length_at, 0xffff);
    corpus.check(instructions_past_the_data);
    const instruction_length = std.mem.readInt(u16, base[instruction_length_at..][0..2], .big);
    const flags_start = instruction_length_at + 2 + instruction_length;
    const flags_repeat_past_the_end = try corpus.copy(base);
    @memcpy(flags_repeat_past_the_end[flags_start..][0..4], &[_]u8{ 0x08 | 0x01, 0xff, 0x08 | 0x02 | 0x04, 0xff });
    corpus.check(flags_repeat_past_the_end);
    const coordinates_as_words = try corpus.copy(base);
    @memcpy(coordinates_as_words[flags_start..][0..2], &[_]u8{ 0x08 | 0x01, 0xff });
    corpus.check(coordinates_as_words);

    var composites: [12]u32 = undefined;
    glyphsWith(base, -1, &composites);
    const first_component_glyph = 12;
    const includes_itself = try corpus.copy(base);
    writeAt(includes_itself, u16, glyphStart(base, composites[0]) + first_component_glyph, @intCast(composites[0]));
    corpus.check(includes_itself);
    const cycle_of_two = try corpus.copy(base);
    writeAt(cycle_of_two, u16, glyphStart(base, composites[0]) + first_component_glyph, @intCast(composites[1]));
    writeAt(cycle_of_two, u16, glyphStart(base, composites[1]) + first_component_glyph, @intCast(composites[0]));
    corpus.check(cycle_of_two);
    const nested_too_deeply = try corpus.copy(base);
    for (composites[0 .. composites.len - 1], composites[1..]) |outer, inner| {
        writeAt(nested_too_deeply, u16, glyphStart(base, outer) + first_component_glyph, @intCast(inner));
    }
    corpus.check(nested_too_deeply);
    const anchored_past_its_points = try corpus.copy(base);
    const anchored_start = glyphStart(base, composites[2]) + 10;
    const anchored_flags = std.mem.readInt(u16, base[anchored_start..][0..2], .big);
    writeAt(anchored_past_its_points, u16, anchored_start, anchored_flags & ~@as(u16, 0x0002) | 0x0001);
    writeAt(anchored_past_its_points, u16, anchored_start + 4, 0xfff0);
    corpus.check(anchored_past_its_points);
    const glyph_past_the_count = try corpus.copy(base);
    writeAt(glyph_past_the_count, u16, glyphStart(base, composites[3]) + first_component_glyph, 0xfffe);
    corpus.check(glyph_past_the_count);

    const cmap = tableIn(base, "cmap");
    const subtable = subtableOf(base, cmap, 0);
    const segment_count_odd = try corpus.copy(base);
    for (0..2) |record| writeAt(segment_count_odd, u16, subtableOf(base, cmap, record) + 6, 7);
    try corpus.expectRefused(segment_count_odd);
    const segment_count = std.mem.readInt(u16, base[subtable + 6 ..][0..2], .big) / 2;
    const range_offsets = subtable + 16 + 6 * @as(usize, segment_count);
    const range_offsets_past_the_table = try corpus.copy(base);
    for (0..segment_count) |segment| writeAt(range_offsets_past_the_table, u16, range_offsets + 2 * segment, 0xfffe);
    corpus.check(range_offsets_past_the_table);
    const segment_count_past_the_table = try corpus.copy(base);
    writeAt(segment_count_past_the_table, u16, subtable + 6, 0xfffe);
    corpus.check(segment_count_past_the_table);
    for ([_]u32{ 0xffff_ffff, 3 }) |group_count| {
        const font = try corpus.copy(base);
        const microsoft_record = 1;
        writeAt(font, u16, cmap.start + 4 + 8 * microsoft_record + 2, 10);
        writeAt(font, u16, subtableOf(base, cmap, microsoft_record), 12);
        writeAt(font, u32, subtableOf(base, cmap, microsoft_record) + 12, group_count);
        corpus.check(font);
    }

    const collection = try collectionOf(gpa, &.{ base, zui_fonts.tabler_icons });
    defer gpa.free(collection);
    const too_many_fonts = try corpus.copy(collection);
    writeAt(too_many_fonts, u32, 8, 0xffff_ffff);
    corpus.check(too_many_fonts);
    for ([_]u32{ @intCast(collection.len), 0xffff_fff0, 0 }) |offset| {
        const font = try corpus.copy(collection);
        writeAt(font, u32, 12, offset);
        try std.testing.expectError(error.InvalidFont, Face.init(font));
        corpus.check(font);
    }

    try std.testing.expect(corpus.refused > 0);
}

/// Breaks a copy of a bundled font as `choices` choose, a few times over:
/// a byte flipped, a 16- or 32-bit value overwritten, anywhere or in the
/// table directory or at the start of a table, or the bytes cut short.
/// `choices` is a `std.testing.Smith` or a seeded `RandomChoices`.
fn mutate(font: []u8, choices: anytype) []u8 {
    var length = font.len;
    const table_count = std.mem.readInt(u16, font[4..6], .big);
    const directory_end = 12 + 16 * @as(usize, table_count);
    const mutation_count = 1 + choices.index(4);
    for (0..mutation_count) |_| {
        if (length < 4) break;
        const offset = switch (choices.index(4)) {
            0, 1 => choices.index(length),
            2 => choices.index(@min(length, directory_end)),
            else => table: {
                const record = 12 + 16 * choices.index(table_count);
                const start = std.mem.readInt(u32, font[record + 8 ..][0..4], .big);
                break :table @min(length - 1, start + choices.index(64));
            },
        };
        switch (choices.index(5)) {
            0 => font[offset] ^= @as(u8, 1) << @intCast(choices.index(8)),
            1 => font[offset] = choices.value(u8),
            2 => if (offset + 2 <= length) writeAt(font, u16, offset, choices.value(u16)),
            3 => if (offset + 4 <= length) writeAt(font, u32, offset, choices.value(u32)),
            else => length = offset,
        }
    }
    return font[0..length];
}

/// A seeded generator with the methods `mutate` and `SampledGlyphs` ask
/// of a `std.testing.Smith`.
const RandomChoices = struct {
    random: std.Random,

    fn index(self: RandomChoices, count: usize) usize {
        return if (count == 0) 0 else self.random.uintLessThan(usize, count);
    }

    fn value(self: RandomChoices, comptime T: type) T {
        return self.random.int(T);
    }
};

/// The first glyphs, then a few chosen anywhere below the count.
fn SampledGlyphs(comptime Choices: type) type {
    return struct {
        choices: Choices,
        given: u32 = 0,

        const first_glyphs = 4;
        const chosen_glyphs = 12;

        fn next(self: *@This(), count: u32) ?u32 {
            if (self.given == first_glyphs + chosen_glyphs) return null;
            defer self.given += 1;
            if (self.given < first_glyphs) return self.given;
            return @intCast(self.choices.index(count));
        }
    };
}

const fuzzed_fonts = [_][]const u8{ zui_fonts.atkinson_hyperlegible_regular, zui_fonts.tabler_icons, zui_fonts.liberation_mono_regular };

fn breakAndRead(gpa: std.mem.Allocator, workspace: Workspace, choices: anytype) !void {
    const font = try gpa.dupe(u8, fuzzed_fonts[choices.index(fuzzed_fonts.len)]);
    defer gpa.free(font);
    workspace.exercise(mutate(font, choices), SampledGlyphs(@TypeOf(choices)){ .choices = choices });
}

/// Enough to run in a few seconds in Debug.
const seeded_iterations = 6000;

test "fonts broken at random are refused, or read and drawn without reading past their bytes" {
    const gpa = std.testing.allocator;
    const workspace: Workspace = try .init(gpa);
    defer workspace.deinit(gpa);
    for ([_]u64{ 0x7a75_6901, 0x7a75_6902, 0x7a75_6903 }) |seed| {
        var generator: std.Random.DefaultPrng = .init(seed);
        const choices: RandomChoices = .{ .random = generator.random() };
        for (0..seeded_iterations / 3) |_| try breakAndRead(gpa, workspace, choices);
    }
}

fn fuzzOne(_: void, smith: *std.testing.Smith) anyerror!void {
    const gpa = std.testing.allocator;
    const workspace: Workspace = try .init(gpa);
    defer workspace.deinit(gpa);
    try breakAndRead(gpa, workspace, smith);
}

test "fuzz fonts broken as the fuzzer chooses" {
    try std.testing.fuzz({}, fuzzOne, .{});
}

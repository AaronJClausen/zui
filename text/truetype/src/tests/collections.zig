const std = @import("std");
const zui_fonts = @import("zui_fonts");
const Face = @import("../face.zig").Face;
const Text = @import("../root.zig").Text;

/// A TrueType collection of `fonts`, each font's tables copied after its
/// table directory, their offsets counted from the start of the file.
pub fn collectionOf(gpa: std.mem.Allocator, fonts: []const []const u8) ![]u8 {
    var bytes: std.ArrayList(u8) = .empty;
    errdefer bytes.deinit(gpa);
    try bytes.appendSlice(gpa, "ttcf" ++ [_]u8{ 0, 1, 0, 0 });
    try appendInt(gpa, &bytes, u32, @intCast(fonts.len));
    const offsets_start = bytes.items.len;
    try bytes.appendNTimes(gpa, 0, 4 * fonts.len);
    for (fonts, 0..) |font, index| {
        const directory_start = bytes.items.len;
        std.mem.writeInt(u32, bytes.items[offsets_start + 4 * index ..][0..4], @intCast(directory_start), .big);
        const table_count = std.mem.readInt(u16, font[4..6], .big);
        const directory_size = 12 + 16 * @as(usize, table_count);
        try bytes.appendSlice(gpa, font[0..directory_size]);
        for (0..table_count) |table| {
            const record = directory_start + 12 + 16 * table;
            const start = std.mem.readInt(u32, font[12 + 16 * table + 8 ..][0..4], .big);
            const length = std.mem.readInt(u32, font[12 + 16 * table + 12 ..][0..4], .big);
            while (bytes.items.len % 4 != 0) try bytes.append(gpa, 0);
            std.mem.writeInt(u32, bytes.items[record + 8 ..][0..4], @intCast(bytes.items.len), .big);
            try bytes.appendSlice(gpa, font[start..][0..length]);
        }
    }
    return bytes.toOwnedSlice(gpa);
}

fn appendInt(gpa: std.mem.Allocator, bytes: *std.ArrayList(u8), comptime T: type, value: T) !void {
    var encoded: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &encoded, value, .big);
    try bytes.appendSlice(gpa, &encoded);
}

fn expectSameFace(expected: *const Face, actual: *const Face, scratch: []align(16) u8) !void {
    try std.testing.expectEqual(expected.metrics, actual.metrics);
    for (0..0x3000) |codepoint_index| {
        const codepoint: u21 = @intCast(codepoint_index);
        try std.testing.expectEqual(expected.glyphIndex(codepoint), actual.glyphIndex(codepoint));
        try std.testing.expectEqual(expected.advance(codepoint), actual.advance(codepoint));
    }
    var expected_coverage: [64 * 64]u8 = undefined;
    var actual_coverage: [64 * 64]u8 = undefined;
    for ("Hamburgefonstiv@") |codepoint| {
        const glyph = expected.glyphIndex(codepoint);
        const box = expected.glyphBox(glyph, 40);
        try std.testing.expectEqual(box, actual.glyphBox(glyph, 40));
        try std.testing.expect(expected.rasterize(glyph, 40, box, &expected_coverage, box.width, scratch));
        try std.testing.expect(actual.rasterize(glyph, 40, box, &actual_coverage, box.width, scratch));
        try std.testing.expectEqualSlices(u8, expected_coverage[0 .. box.width * box.height], actual_coverage[0 .. box.width * box.height]);
    }
}

test "every face of a collection loads, and reads as its font does alone" {
    const gpa = std.testing.allocator;
    const fonts = [_][]const u8{ zui_fonts.atkinson_hyperlegible_bold, zui_fonts.liberation_mono_regular };
    const collection = try collectionOf(gpa, &fonts);
    defer gpa.free(collection);
    const scratch = try gpa.alignedAlloc(u8, .@"16", 256 * 1024);
    defer gpa.free(scratch);

    try std.testing.expectEqual(2, Face.countIn(collection));
    for (fonts, 0..) |font, index| {
        const alone: Face = try .init(font);
        const in_collection: Face = try .initInCollection(collection, @intCast(index));
        try expectSameFace(&alone, &in_collection, scratch);
    }
    const first: Face = try .init(collection);
    try std.testing.expectEqual((try Face.initInCollection(collection, 0)).metrics, first.metrics);
    try std.testing.expectError(error.InvalidFont, Face.initInCollection(collection, 2));
    try std.testing.expectError(error.InvalidFont, Face.initInCollection(collection, std.math.maxInt(u32)));
}

test "a collection's faces are told apart in a text and its fingerprint" {
    const gpa = std.testing.allocator;
    const collection = try collectionOf(gpa, &.{ zui_fonts.atkinson_hyperlegible_bold, zui_fonts.liberation_mono_regular });
    defer gpa.free(collection);
    var text: Text = .{};
    const bold = try text.addFontInCollection(collection, 0);
    const mono = try text.addFontInCollection(collection, 1);
    try std.testing.expectError(error.InvalidFont, text.addFontInCollection(collection, 2));
    var alone: Text = .{};
    _ = try alone.addFont(zui_fonts.atkinson_hyperlegible_bold);
    _ = try alone.addFont(zui_fonts.liberation_mono_regular);
    for ([_]@TypeOf(bold){ bold, mono }) |font| {
        const key: @import("zui").MeasureKey(@TypeOf(bold)) = .{ .font = font, .size = 16, .letter_spacing = 0 };
        try std.testing.expectEqual(alone.zuiMeasure("Hello", key), text.zuiMeasure("Hello", key));
    }

    var swapped: Text = .{};
    _ = try swapped.addFontInCollection(collection, 1);
    _ = try swapped.addFontInCollection(collection, 0);
    try std.testing.expect(swapped.zuiFingerprint() != text.zuiFingerprint());
}

test "bytes are counted as one font, a collection's fonts, or none" {
    try std.testing.expectEqual(1, Face.countIn(zui_fonts.atkinson_hyperlegible_regular));
    try std.testing.expectEqual(0, Face.countIn("GET / HTTP/1.1"));
    try std.testing.expectEqual(0, Face.countIn(""));
    try std.testing.expectEqual(0, Face.countIn("OTTO" ++ [_]u8{0} ** 12));
    const declares_more_than_it_holds = "ttcf" ++ [_]u8{ 0, 2, 0, 0, 0xff, 0xff, 0xff, 0xff } ++ [_]u8{ 0, 0, 0, 0 } ** 3;
    try std.testing.expectEqual(3, Face.countIn(declares_more_than_it_holds));
    try std.testing.expectError(error.InvalidFont, Face.initInCollection(declares_more_than_it_holds, 0));
}

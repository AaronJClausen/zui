const std = @import("std");

pub const Error = error{InvalidFont};

/// Big-endian; null when it would end past `bytes`.
pub fn readInt(comptime T: type, bytes: []const u8, offset: usize) ?T {
    if (offset > bytes.len or bytes.len - offset < @sizeOf(T)) return null;
    return std.mem.readInt(T, bytes[offset..][0..@sizeOf(T)], .big);
}

/// Null when the range does not lie in `bytes`.
pub fn sliceAt(bytes: []const u8, offset: u64, length: u64) ?[]const u8 {
    if (offset > bytes.len or bytes.len - offset < length) return null;
    return bytes[@intCast(offset)..][0..@intCast(length)];
}

pub const Cursor = struct {
    bytes: []const u8,
    position: usize = 0,

    pub fn read(self: *Cursor, comptime T: type) ?T {
        const value = readInt(T, self.bytes, self.position) orelse return null;
        self.position += @sizeOf(T);
        return value;
    }

    pub fn skip(self: *Cursor, count: usize) ?void {
        if (count > self.bytes.len - self.position) return null;
        self.position += count;
    }
};

const truetype_version = 0x00010000;
const apple_truetype_version = tagValue("true");
const collection_tag = tagValue("ttcf");

fn tagValue(comptime tag: *const [4]u8) u32 {
    return std.mem.readInt(u32, tag, .big);
}

pub fn fontCount(data: []const u8) u32 {
    const tag = readInt(u32, data, 0) orelse return 0;
    if (tag == truetype_version or tag == apple_truetype_version) return 1;
    if (tag != collection_tag) return 0;
    const version = readInt(u32, data, 4) orelse return 0;
    if (version != 0x00010000 and version != 0x00020000) return 0;
    const declared = readInt(u32, data, 8) orelse return 0;
    const offsets_that_fit = (data.len - 12) / 4;
    return @intCast(@min(declared, offsets_that_fit));
}

fn fontStart(data: []const u8, index: u32) Error!usize {
    if (index >= fontCount(data)) return error.InvalidFont;
    if (readInt(u32, data, 0).? != collection_tag) return 0;
    return readInt(u32, data, 12 + 4 * @as(usize, index)).?;
}

const TableDirectory = struct {
    data: []const u8,
    records: []const u8,

    const record_size = 16;

    fn at(data: []const u8, start: usize) Error!TableDirectory {
        const version = readInt(u32, data, start) orelse return error.InvalidFont;
        if (version != truetype_version and version != apple_truetype_version) return error.InvalidFont;
        const table_count = readInt(u16, data, start + 4) orelse return error.InvalidFont;
        const records = sliceAt(data, @as(u64, start) + 12, @as(u64, table_count) * record_size) orelse return error.InvalidFont;
        return .{ .data = data, .records = records };
    }

    /// Table offsets count from the start of the file, in a collection too.
    fn find(self: TableDirectory, comptime tag: *const [4]u8) ?[]const u8 {
        var record_start: usize = 0;
        while (record_start < self.records.len) : (record_start += record_size) {
            const record = self.records[record_start..][0..record_size];
            if (!std.mem.eql(u8, record[0..4], tag)) continue;
            return sliceAt(self.data, readInt(u32, record, 8).?, readInt(u32, record, 12).?);
        }
        return null;
    }
};

pub const CharacterMap = union(enum) {
    byte_encoding: []const u8,
    trimmed: struct { first_code: u16, glyphs: []const u8 },
    segments: Segments,
    groups: struct { records: []const u8, many_to_one: bool },

    const Segments = struct {
        count: u16,
        end_codes: []const u8,
        start_codes: []const u8,
        deltas: []const u8,
        /// Each range offset counts from where it is stored, so this runs to the end of the table.
        range_offsets_onward: []const u8,

        fn glyphOf(self: Segments, codepoint: u21) u32 {
            if (codepoint > 0xffff) return 0;
            var low: usize = 0;
            var high: usize = self.count;
            while (low < high) {
                const middle = low + (high - low) / 2;
                if (readInt(u16, self.end_codes, 2 * middle).? < codepoint) low = middle + 1 else high = middle;
            }
            if (low == self.count) return 0;
            const segment = low;
            const start_code = readInt(u16, self.start_codes, 2 * segment).?;
            if (codepoint < start_code) return 0;
            const delta = readInt(u16, self.deltas, 2 * segment).?;
            const range_offset = readInt(u16, self.range_offsets_onward, 2 * segment).?;
            const code: u16 = @intCast(codepoint);
            if (range_offset == 0) return code +% delta;
            const glyph_offset = 2 * segment + @as(usize, range_offset) + 2 * @as(usize, code - start_code);
            const glyph = readInt(u16, self.range_offsets_onward, glyph_offset) orelse return 0;
            return if (glyph == 0) 0 else glyph +% delta;
        }
    };

    const group_size = 12;

    fn at(table: []const u8, offset: u32) ?CharacterMap {
        const subtable = sliceAt(table, offset, table.len -| offset) orelse return null;
        return switch (readInt(u16, subtable, 0) orelse return null) {
            0 => .{ .byte_encoding = sliceAt(subtable, 6, 256) orelse return null },
            6 => .{ .trimmed = .{
                .first_code = readInt(u16, subtable, 6) orelse return null,
                .glyphs = sliceAt(subtable, 10, 2 * @as(u64, readInt(u16, subtable, 8) orelse return null)) orelse return null,
            } },
            4 => segmentsAt(subtable),
            12, 13 => |format| .{ .groups = .{
                .records = sliceAt(subtable, 16, group_size * @as(u64, readInt(u32, subtable, 12) orelse return null)) orelse return null,
                .many_to_one = format == 13,
            } },
            else => null,
        };
    }

    fn segmentsAt(subtable: []const u8) ?CharacterMap {
        const doubled_count = readInt(u16, subtable, 6) orelse return null;
        if (doubled_count == 0 or doubled_count % 2 != 0) return null;
        const array_size: usize = doubled_count;
        const end_codes_start = 14;
        const start_codes_start = end_codes_start + array_size + 2;
        const deltas_start = start_codes_start + array_size;
        const range_offsets_start = deltas_start + array_size;
        if (range_offsets_start + array_size > subtable.len) return null;
        return .{ .segments = .{
            .count = doubled_count / 2,
            .end_codes = subtable[end_codes_start..][0..array_size],
            .start_codes = subtable[start_codes_start..][0..array_size],
            .deltas = subtable[deltas_start..][0..array_size],
            .range_offsets_onward = subtable[range_offsets_start..],
        } };
    }

    /// Unchecked against the font's glyph count.
    fn glyphOf(self: CharacterMap, codepoint: u21) u32 {
        switch (self) {
            .byte_encoding => |glyphs| return if (codepoint < 256) glyphs[codepoint] else 0,
            .trimmed => |trimmed| {
                if (codepoint < trimmed.first_code) return 0;
                return readInt(u16, trimmed.glyphs, 2 * @as(usize, codepoint - trimmed.first_code)) orelse 0;
            },
            .segments => |segments| return segments.glyphOf(codepoint),
            .groups => |groups| {
                var low: usize = 0;
                var high: usize = groups.records.len / group_size;
                while (low < high) {
                    const middle = low + (high - low) / 2;
                    const group = groups.records[middle * group_size ..][0..group_size];
                    const first_code = readInt(u32, group, 0).?;
                    const last_code = readInt(u32, group, 4).?;
                    if (codepoint < first_code) {
                        high = middle;
                    } else if (codepoint > last_code) {
                        low = middle + 1;
                    } else {
                        const first_glyph = readInt(u32, group, 8).?;
                        return if (groups.many_to_one) first_glyph else first_glyph +| (codepoint - first_code);
                    }
                }
                return 0;
            },
        }
    }
};

fn preferenceOf(platform: u16, encoding: u16) u8 {
    const unicode_platform = 0;
    const microsoft_platform = 3;
    return switch (platform) {
        microsoft_platform => switch (encoding) {
            10 => 4,
            1 => 2,
            else => 0,
        },
        unicode_platform => switch (encoding) {
            4, 6 => 3,
            else => 1,
        },
        else => 0,
    };
}

fn characterMapOf(table: []const u8) Error!CharacterMap {
    const record_count = readInt(u16, table, 2) orelse return error.InvalidFont;
    var chosen: ?CharacterMap = null;
    var chosen_preference: u8 = 0;
    for (0..record_count) |index| {
        const record = sliceAt(table, 4 + 8 * @as(u64, index), 8) orelse return error.InvalidFont;
        const preference = preferenceOf(readInt(u16, record, 0).?, readInt(u16, record, 2).?);
        if (preference == 0 or preference < chosen_preference) continue;
        const map = CharacterMap.at(table, readInt(u32, record, 4).?) orelse continue;
        chosen = map;
        chosen_preference = preference;
    }
    return chosen orelse error.InvalidFont;
}

/// In font units.
pub const Bounds = struct { x_min: i16, y_min: i16, x_max: i16, y_max: i16 };

/// A line's upper edge above the baseline and its thickness, in font units.
pub const Stroke = struct { top: i16, thickness: i16 };

pub const Font = struct {
    glyph_count: u16,
    long_offsets: bool,
    loca: []const u8,
    glyf: []const u8,
    hmtx: []const u8,
    long_metric_count: u16,
    character_map: CharacterMap,
    ascent: i16,
    descent: i16,
    line_gap: i16,
    os2: ?[]const u8,
    post: ?[]const u8,

    pub fn init(data: []const u8, font_index: u32) Error!Font {
        const directory: TableDirectory = try .at(data, try fontStart(data, font_index));
        const head = directory.find("head") orelse return error.InvalidFont;
        const hhea = directory.find("hhea") orelse return error.InvalidFont;
        const maxp = directory.find("maxp") orelse return error.InvalidFont;
        const hmtx = directory.find("hmtx") orelse return error.InvalidFont;
        const loca = directory.find("loca") orelse return error.InvalidFont;
        const glyf = directory.find("glyf") orelse return error.InvalidFont;
        const cmap = directory.find("cmap") orelse return error.InvalidFont;

        const units_per_em = readInt(u16, head, 18) orelse return error.InvalidFont;
        if (units_per_em == 0) return error.InvalidFont;
        const long_offsets = switch (readInt(i16, head, 50) orelse return error.InvalidFont) {
            0 => false,
            1 => true,
            else => return error.InvalidFont,
        };
        const glyph_count = readInt(u16, maxp, 4) orelse return error.InvalidFont;
        const offset_size: u64 = if (long_offsets) 4 else 2;
        if (loca.len < (@as(u64, glyph_count) + 1) * offset_size) return error.InvalidFont;
        const long_metric_count = readInt(u16, hhea, 34) orelse return error.InvalidFont;
        if (long_metric_count == 0 or hmtx.len < 4 * @as(u64, long_metric_count)) return error.InvalidFont;

        return .{
            .glyph_count = glyph_count,
            .long_offsets = long_offsets,
            .loca = loca,
            .glyf = glyf,
            .hmtx = hmtx,
            .long_metric_count = long_metric_count,
            .character_map = try characterMapOf(cmap),
            .ascent = readInt(i16, hhea, 4).?,
            .descent = readInt(i16, hhea, 6).?,
            .line_gap = readInt(i16, hhea, 8).?,
            .os2 = directory.find("OS/2"),
            .post = directory.find("post"),
        };
    }

    /// 0, the missing glyph, when the font maps `codepoint` to none.
    pub fn glyphIndex(self: *const Font, codepoint: u21) u16 {
        const glyph = self.character_map.glyphOf(codepoint);
        return if (glyph < self.glyph_count) @intCast(glyph) else 0;
    }

    /// Glyphs past the last horizontal metric share its advance.
    pub fn advanceWidth(self: *const Font, glyph: u32) u16 {
        const metric = @min(glyph, self.long_metric_count - 1);
        return readInt(u16, self.hmtx, 4 * @as(usize, metric)).?;
    }

    pub fn glyphData(self: *const Font, glyph: u32) ?[]const u8 {
        if (glyph >= self.glyph_count) return null;
        const start: u64, const end: u64 = if (self.long_offsets)
            .{ readInt(u32, self.loca, 4 * glyph).?, readInt(u32, self.loca, 4 * glyph + 4).? }
        else
            .{ 2 * @as(u64, readInt(u16, self.loca, 2 * glyph).?), 2 * @as(u64, readInt(u16, self.loca, 2 * glyph + 2).?) };
        if (start >= end) return null;
        return sliceAt(self.glyf, start, end - start);
    }

    /// Null when the `post` table is missing or cut short.
    pub fn underline(self: *const Font) ?Stroke {
        return strokeAt(self.post orelse return null, 8, 10);
    }

    /// Null when the `OS/2` table is missing or cut short.
    pub fn strikeout(self: *const Font) ?Stroke {
        return strokeAt(self.os2 orelse return null, 28, 26);
    }

    fn strokeAt(table: []const u8, top_offset: usize, thickness_offset: usize) ?Stroke {
        return .{
            .top = readInt(i16, table, top_offset) orelse return null,
            .thickness = readInt(i16, table, thickness_offset) orelse return null,
        };
    }

    pub fn glyphBounds(self: *const Font, glyph: u32) ?Bounds {
        const data = self.glyphData(glyph) orelse return null;
        if (data.len < 10) return null;
        return .{
            .x_min = readInt(i16, data, 2).?,
            .y_min = readInt(i16, data, 4).?,
            .x_max = readInt(i16, data, 6).?,
            .y_max = readInt(i16, data, 8).?,
        };
    }
};

test "reads are refused rather than made past the end" {
    const bytes = [_]u8{ 0x12, 0x34, 0x56 };
    try std.testing.expectEqual(0x1234, readInt(u16, &bytes, 0));
    try std.testing.expectEqual(0x3456, readInt(u16, &bytes, 1));
    try std.testing.expectEqual(null, readInt(u16, &bytes, 2));
    try std.testing.expectEqual(null, readInt(u32, &bytes, 0));
    try std.testing.expectEqual(null, readInt(u8, &bytes, std.math.maxInt(usize)));
    try std.testing.expectEqual(null, sliceAt(&bytes, 2, std.math.maxInt(u64)));
    var cursor: Cursor = .{ .bytes = &bytes };
    try std.testing.expectEqual(0x12, cursor.read(u8));
    try std.testing.expectEqual(null, cursor.read(u32));
    try std.testing.expectEqual(null, cursor.skip(3));
    try std.testing.expectEqual(0x3456, cursor.read(u16));
}

test "a format 12 map finds each codepoint's group" {
    const subtable = [_]u8{ 0, 12, 0, 0 } ++ [_]u8{ 0, 0, 0, 40 } ++ [_]u8{ 0, 0, 0, 0 } ++ [_]u8{ 0, 0, 0, 2 } ++
        [_]u8{ 0, 0, 0, 0x41, 0, 0, 0, 0x43, 0, 0, 0, 5 } ++
        [_]u8{ 0, 1, 0xf6, 0x00, 0, 1, 0xf6, 0x10, 0, 0, 0, 9 };
    const map = CharacterMap.at(&subtable, 0).?;
    try std.testing.expectEqual(5, map.glyphOf('A'));
    try std.testing.expectEqual(7, map.glyphOf('C'));
    try std.testing.expectEqual(0, map.glyphOf('D'));
    try std.testing.expectEqual(9 + 0xf, map.glyphOf(0x1f60f));
    try std.testing.expectEqual(0, map.glyphOf(0x1f611));
    try std.testing.expectEqual(null, CharacterMap.at(subtable[0 .. subtable.len - 1], 0));
}

test "a format 6 map covers its range alone" {
    const subtable = [_]u8{ 0, 6, 0, 14, 0, 0, 0, 0x30, 0, 2, 0, 3, 0, 4 };
    const map = CharacterMap.at(&subtable, 0).?;
    try std.testing.expectEqual(3, map.glyphOf('0'));
    try std.testing.expectEqual(4, map.glyphOf('1'));
    try std.testing.expectEqual(0, map.glyphOf('2'));
    try std.testing.expectEqual(0, map.glyphOf('/'));
}

test "a format 4 map with an odd or zero segment count is not read" {
    var subtable = [_]u8{0} ** 32;
    subtable[1] = 4;
    subtable[7] = 3;
    try std.testing.expectEqual(null, CharacterMap.at(&subtable, 0));
    subtable[7] = 0;
    try std.testing.expectEqual(null, CharacterMap.at(&subtable, 0));
}

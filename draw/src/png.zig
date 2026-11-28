const std = @import("std");
const flate = std.compress.flate;

/// The reference's snapshot format: an 8-bit RGBA PNG, its rows filtered
/// and compressed the same way on every machine, so writing the same
/// pixels twice writes the same bytes.
///
/// ```zig
/// var encoded: std.Io.Writer.Allocating = .init(gpa);
/// defer encoded.deinit();
/// try zui_draw.png.write(gpa, &encoded.writer, .{ .width = 640, .height = 384, .texels = target.texels });
/// const decoded = try zui_draw.png.read(gpa, encoded.written());
/// defer decoded.deinit(gpa);
/// ```
pub const Pixels = struct {
    width: u32,
    height: u32,
    /// The top row first, each texel red, green, blue and alpha.
    texels: []const [4]u8,
};

/// A PNG read back, its texels the reader's to free.
pub const Decoded = struct {
    width: u32,
    height: u32,
    texels: [][4]u8,

    pub fn deinit(decoded: Decoded, gpa: std.mem.Allocator) void {
        gpa.free(decoded.texels);
    }

    pub fn pixels(decoded: Decoded) Pixels {
        return .{ .width = decoded.width, .height = decoded.height, .texels = decoded.texels };
    }
};

pub const ReadError = error{ NotAPng, UnsupportedPng, CorruptPng, OutOfMemory };

const signature = "\x89PNG\r\n\x1a\n";
const bytes_per_texel = 4;
const rgba_with_8_bits: [5]u8 = .{ 8, 6, 0, 0, 0 };

const Filter = enum(u8) { none, sub, up, average, paeth };

pub fn write(gpa: std.mem.Allocator, writer: *std.Io.Writer, image: Pixels) (std.Io.Writer.Error || error{OutOfMemory})!void {
    std.debug.assert(image.texels.len == @as(usize, image.width) * image.height);
    try writer.writeAll(signature);
    var header: [13]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], image.width, .big);
    std.mem.writeInt(u32, header[4..8], image.height, .big);
    header[8..13].* = rgba_with_8_bits;
    try writeChunk(writer, "IHDR", &header);

    var compressed: std.Io.Writer.Allocating = try .initCapacity(gpa, flate.max_window_len);
    defer compressed.deinit();
    const window = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(window);
    const compress = try gpa.create(flate.Compress);
    defer gpa.destroy(compress);
    compress.* = try .init(&compressed.writer, window, .zlib, .default);
    const row_bytes = @as(usize, image.width) * bytes_per_texel;
    const rows = try gpa.alloc(u8, 2 * row_bytes);
    defer gpa.free(rows);
    const filtered = rows[0..row_bytes];
    const best = rows[row_bytes..];
    const all_bytes = std.mem.sliceAsBytes(image.texels);
    for (0..image.height) |row| {
        const line = all_bytes[row * row_bytes ..][0..row_bytes];
        const above: ?[]const u8 = if (row == 0) null else all_bytes[(row - 1) * row_bytes ..][0..row_bytes];
        var best_filter: Filter = .none;
        var best_cost: u64 = std.math.maxInt(u64);
        for (std.enums.values(Filter)) |filter| {
            applyFilter(filter, line, above, filtered);
            const cost = filteredCost(filtered);
            if (cost < best_cost) {
                best_cost = cost;
                best_filter = filter;
                @memcpy(best, filtered);
            }
        }
        try compress.writer.writeByte(@intFromEnum(best_filter));
        try compress.writer.writeAll(best);
    }
    try compress.finish();
    try writeChunk(writer, "IDAT", compressed.written());
    try writeChunk(writer, "IEND", "");
}

fn writeChunk(writer: *std.Io.Writer, comptime kind: *const [4]u8, data: []const u8) std.Io.Writer.Error!void {
    try writer.writeInt(u32, @intCast(data.len), .big);
    try writer.writeAll(kind);
    try writer.writeAll(data);
    var crc: std.hash.Crc32 = .init();
    crc.update(kind);
    crc.update(data);
    try writer.writeInt(u32, crc.final(), .big);
}

/// The sum of each filtered byte's distance from zero, as a signed byte:
/// the row a compressor is likeliest to shrink has the smallest.
fn filteredCost(filtered: []const u8) u64 {
    var cost: u64 = 0;
    for (filtered) |byte| cost += @abs(@as(i8, @bitCast(byte)));
    return cost;
}

fn applyFilter(filter: Filter, line: []const u8, above: ?[]const u8, out: []u8) void {
    for (line, 0..) |byte, index| {
        const left: u8 = if (index >= bytes_per_texel) line[index - bytes_per_texel] else 0;
        const up: u8 = if (above) |row| row[index] else 0;
        const up_left: u8 = if (above != null and index >= bytes_per_texel) above.?[index - bytes_per_texel] else 0;
        out[index] = byte -% predict(filter, left, up, up_left);
    }
}

fn predict(filter: Filter, left: u8, up: u8, up_left: u8) u8 {
    return switch (filter) {
        .none => 0,
        .sub => left,
        .up => up,
        .average => @intCast((@as(u16, left) + up) / 2),
        .paeth => paeth(left, up, up_left),
    };
}

fn paeth(left: u8, up: u8, up_left: u8) u8 {
    const estimate = @as(i16, left) + up - up_left;
    const to_left = @abs(estimate - left);
    const to_up = @abs(estimate - up);
    const to_up_left = @abs(estimate - up_left);
    if (to_left <= to_up and to_left <= to_up_left) return left;
    if (to_up <= to_up_left) return up;
    return up_left;
}

/// Reads an 8-bit RGBA PNG without interlacing, as `write` writes one.
pub fn read(gpa: std.mem.Allocator, bytes: []const u8) ReadError!Decoded {
    if (!std.mem.startsWith(u8, bytes, signature)) return error.NotAPng;
    var rest = bytes[signature.len..];
    var size: ?[2]u32 = null;
    var compressed: std.ArrayList(u8) = .empty;
    defer compressed.deinit(gpa);
    while (true) {
        if (rest.len < 12) return error.CorruptPng;
        const length = std.mem.readInt(u32, rest[0..4], .big);
        if (rest.len - 12 < length) return error.CorruptPng;
        const kind = rest[4..8];
        const data = rest[8..][0..length];
        rest = rest[12 + length ..];
        if (std.mem.eql(u8, kind, "IHDR")) {
            if (length != 13) return error.CorruptPng;
            if (!std.mem.eql(u8, data[8..13], &rgba_with_8_bits)) return error.UnsupportedPng;
            size = .{ std.mem.readInt(u32, data[0..4], .big), std.mem.readInt(u32, data[4..8], .big) };
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            try compressed.appendSlice(gpa, data);
        } else if (std.mem.eql(u8, kind, "IEND")) {
            break;
        }
    }
    const width, const height = size orelse return error.CorruptPng;
    const row_bytes = @as(usize, width) * bytes_per_texel;
    const filtered = try gpa.alloc(u8, (row_bytes + 1) * height);
    defer gpa.free(filtered);
    var input: std.Io.Reader = .fixed(compressed.items);
    const window = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(window);
    const decompress = try gpa.create(flate.Decompress);
    defer gpa.destroy(decompress);
    decompress.* = .init(&input, .zlib, window);
    decompress.reader.readSliceAll(filtered) catch return error.CorruptPng;

    const texels = try gpa.alloc([4]u8, @as(usize, width) * height);
    errdefer gpa.free(texels);
    const out = std.mem.sliceAsBytes(texels);
    for (0..height) |row| {
        const line = filtered[row * (row_bytes + 1) ..][0 .. row_bytes + 1];
        const filter = std.enums.fromInt(Filter, line[0]) orelse return error.CorruptPng;
        const unfiltered = out[row * row_bytes ..][0..row_bytes];
        const above: ?[]const u8 = if (row == 0) null else out[(row - 1) * row_bytes ..][0..row_bytes];
        for (line[1..], 0..) |byte, index| {
            const left: u8 = if (index >= bytes_per_texel) unfiltered[index - bytes_per_texel] else 0;
            const up: u8 = if (above) |previous| previous[index] else 0;
            const up_left: u8 = if (above != null and index >= bytes_per_texel) above.?[index - bytes_per_texel] else 0;
            unfiltered[index] = byte +% predict(filter, left, up, up_left);
        }
    }
    return .{ .width = width, .height = height, .texels = texels };
}

test "a PNG written is read back as the same pixels, and the same pixels write the same bytes" {
    const gpa = std.testing.allocator;
    var texels: [37 * 11][4]u8 = undefined;
    for (&texels, 0..) |*texel, index| {
        const value: u32 = @intCast(index);
        texel.* = .{ @truncate(value *% 7), @truncate(value / 37 * 23), @truncate(value % 37 * 5), @truncate(255 - value % 3) };
    }
    const image: Pixels = .{ .width = 37, .height = 11, .texels = &texels };
    var first: std.Io.Writer.Allocating = .init(gpa);
    defer first.deinit();
    try write(gpa, &first.writer, image);
    var second: std.Io.Writer.Allocating = .init(gpa);
    defer second.deinit();
    try write(gpa, &second.writer, image);
    try std.testing.expectEqualSlices(u8, first.written(), second.written());
    const decoded = try read(gpa, first.written());
    defer decoded.deinit(gpa);
    try std.testing.expectEqual(37, decoded.width);
    try std.testing.expectEqual(11, decoded.height);
    try std.testing.expectEqualSlices([4]u8, &texels, decoded.texels);
    try std.testing.expectError(error.NotAPng, read(gpa, "GIF89a"));
}

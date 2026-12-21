const std = @import("std");
const flate = std.compress.flate;

pub const Pixels = struct {
    width: u32,
    height: u32,
    /// Top row first, RGBA.
    texels: []const [4]u8,
};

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

/// Writes an 8-bit RGBA PNG; the same pixels always give the same bytes.
///
/// ```zig
/// var encoded: std.Io.Writer.Allocating = .init(gpa);
/// defer encoded.deinit();
/// try zui_draw.png.write(gpa, &encoded.writer, .{ .width = 640, .height = 384, .texels = target.texels });
/// const decoded = try zui_draw.png.read(gpa, encoded.written());
/// defer decoded.deinit(gpa);
/// ```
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

/// Smallest cost is likeliest to compress best.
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

/// Reads a PNG of any color type, interlaced or not, into 8-bit RGBA as
/// stored: a palette's colors and a transparent color key become alpha, and
/// 16-bit samples keep their high byte.
pub fn read(gpa: std.mem.Allocator, bytes: []const u8) ReadError!Decoded {
    if (!std.mem.startsWith(u8, bytes, signature)) return error.NotAPng;
    var rest = bytes[signature.len..];
    var header: ?Header = null;
    var palette: Palette = .{};
    var color_key: ?[3]u16 = null;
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
            if (header != null) return error.CorruptPng;
            header = try .parse(data);
            continue;
        }
        const known = header orelse return error.CorruptPng;
        if (std.mem.eql(u8, kind, "PLTE")) {
            if (length == 0 or length % 3 != 0 or length / 3 > palette.colors.len) return error.CorruptPng;
            palette.count = @intCast(length / 3);
            for (palette.colors[0..palette.count], 0..) |*color, index| color.* = .{ data[index * 3], data[index * 3 + 1], data[index * 3 + 2], 255 };
        } else if (std.mem.eql(u8, kind, "tRNS")) {
            color_key = try known.readTransparency(data, &palette);
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            try compressed.appendSlice(gpa, data);
        } else if (std.mem.eql(u8, kind, "IEND")) {
            break;
        }
    }
    const known = header orelse return error.CorruptPng;
    if (known.color_type == .palette and palette.count == 0) return error.CorruptPng;

    const filtered = try gpa.alloc(u8, try known.filteredLength());
    defer gpa.free(filtered);
    var input: std.Io.Reader = .fixed(compressed.items);
    const window = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(window);
    const decompress = try gpa.create(flate.Decompress);
    defer gpa.destroy(decompress);
    decompress.* = .init(&input, .zlib, window);
    decompress.reader.readSliceAll(filtered) catch return error.CorruptPng;

    const texels = try gpa.alloc([4]u8, try texelCount(known.width, known.height));
    errdefer gpa.free(texels);
    const stride = known.filterStride();
    var offset: usize = 0;
    for (known.passes()) |pass| {
        const pass_width = pass.columns(known.width);
        const pass_height = pass.rows(known.height);
        if (pass_width == 0 or pass_height == 0) continue;
        const row_bytes: usize = @intCast(known.rowBytes(pass_width));
        var above: ?[]const u8 = null;
        for (0..pass_height) |pass_row| {
            const line = filtered[offset..][0 .. row_bytes + 1];
            offset += row_bytes + 1;
            const filter = std.enums.fromInt(Filter, line[0]) orelse return error.CorruptPng;
            const row = line[1..];
            unfilter(filter, row, above, stride);
            above = row;
            const y = pass.top + pass_row * pass.down;
            for (0..pass_width) |column| {
                const x = pass.left + column * pass.across;
                texels[y * known.width + x] = try known.texelAt(row, column, &palette, color_key);
            }
        }
    }
    return .{ .width = known.width, .height = known.height, .texels = texels };
}

const ColorType = enum(u8) { grey = 0, rgb = 2, palette = 3, grey_alpha = 4, rgba = 6, _ };

const Palette = struct {
    colors: [256][4]u8 = undefined,
    count: u16 = 0,
};

/// Where one of Adam7's passes takes its pixels from, every `across`
/// columns from `left` and every `down` rows from `top`.
const Pass = struct {
    left: u32,
    top: u32,
    across: u32,
    down: u32,

    fn columns(pass: Pass, width: u32) u32 {
        return if (width > pass.left) (width - pass.left + pass.across - 1) / pass.across else 0;
    }

    fn rows(pass: Pass, height: u32) u32 {
        return if (height > pass.top) (height - pass.top + pass.down - 1) / pass.down else 0;
    }
};

const whole_image = [_]Pass{.{ .left = 0, .top = 0, .across = 1, .down = 1 }};
const adam7 = [_]Pass{
    .{ .left = 0, .top = 0, .across = 8, .down = 8 },
    .{ .left = 4, .top = 0, .across = 8, .down = 8 },
    .{ .left = 0, .top = 4, .across = 4, .down = 8 },
    .{ .left = 2, .top = 0, .across = 4, .down = 4 },
    .{ .left = 0, .top = 2, .across = 2, .down = 4 },
    .{ .left = 1, .top = 0, .across = 2, .down = 2 },
    .{ .left = 0, .top = 1, .across = 1, .down = 2 },
};

const largest_side = std.math.maxInt(i32);

const Header = struct {
    width: u32,
    height: u32,
    bit_depth: u8,
    color_type: ColorType,
    interlaced: bool,

    fn parse(data: []const u8) ReadError!Header {
        if (data.len != 13) return error.CorruptPng;
        const header: Header = .{
            .width = std.mem.readInt(u32, data[0..4], .big),
            .height = std.mem.readInt(u32, data[4..8], .big),
            .bit_depth = data[8],
            .color_type = @enumFromInt(data[9]),
            .interlaced = data[12] == 1,
        };
        if (header.width == 0 or header.height == 0 or header.width > largest_side or header.height > largest_side) return error.CorruptPng;
        if (data[10] != 0 or data[11] != 0 or data[12] > 1) return error.CorruptPng;
        const depths_allowed: []const u8 = switch (header.color_type) {
            .grey => &.{ 1, 2, 4, 8, 16 },
            .palette => &.{ 1, 2, 4, 8 },
            .rgb, .grey_alpha, .rgba => &.{ 8, 16 },
            _ => return error.UnsupportedPng,
        };
        if (std.mem.indexOfScalar(u8, depths_allowed, header.bit_depth) == null) return error.UnsupportedPng;
        return header;
    }

    fn channels(header: Header) u8 {
        return switch (header.color_type) {
            .grey, .palette => 1,
            .grey_alpha => 2,
            .rgb => 3,
            .rgba => 4,
            _ => unreachable,
        };
    }

    fn bitsPerPixel(header: Header) usize {
        return @as(usize, header.channels()) * header.bit_depth;
    }

    fn rowBytes(header: Header, width: u32) u64 {
        return (@as(u64, width) * header.bitsPerPixel() + 7) / 8;
    }

    /// How far back the filters reach for the byte to the left.
    fn filterStride(header: Header) usize {
        return @max(1, header.bitsPerPixel() / 8);
    }

    fn passes(header: Header) []const Pass {
        return if (header.interlaced) &adam7 else &whole_image;
    }

    fn filteredLength(header: Header) ReadError!usize {
        var length: u64 = 0;
        for (header.passes()) |pass| {
            const pass_width = pass.columns(header.width);
            const pass_height = pass.rows(header.height);
            if (pass_width == 0 or pass_height == 0) continue;
            length += (header.rowBytes(pass_width) + 1) * pass_height;
        }
        return std.math.cast(usize, length) orelse error.OutOfMemory;
    }

    /// The transparent color key of a grey or RGB image, or none after
    /// setting a palette's alphas.
    fn readTransparency(header: Header, data: []const u8, palette: *Palette) ReadError!?[3]u16 {
        switch (header.color_type) {
            .palette => {
                if (palette.count == 0 or data.len > palette.count) return error.CorruptPng;
                for (data, palette.colors[0..data.len]) |alpha, *color| color[3] = alpha;
                return null;
            },
            .grey => {
                if (data.len != 2) return error.CorruptPng;
                const key = std.mem.readInt(u16, data[0..2], .big);
                return .{ key, key, key };
            },
            .rgb => {
                if (data.len != 6) return error.CorruptPng;
                return .{ std.mem.readInt(u16, data[0..2], .big), std.mem.readInt(u16, data[2..4], .big), std.mem.readInt(u16, data[4..6], .big) };
            },
            else => return error.CorruptPng,
        }
    }

    fn texelAt(header: Header, row: []const u8, column: usize, palette: *const Palette, color_key: ?[3]u16) ReadError![4]u8 {
        const first = column * header.channels();
        const depth = header.bit_depth;
        switch (header.color_type) {
            .grey => {
                const grey = sample(row, depth, first);
                const level = eightBits(grey, depth);
                const transparent = if (color_key) |key| key[0] == grey else false;
                return .{ level, level, level, if (transparent) 0 else 255 };
            },
            .grey_alpha => {
                const level = eightBits(sample(row, depth, first), depth);
                return .{ level, level, level, eightBits(sample(row, depth, first + 1), depth) };
            },
            .rgb => {
                const red = sample(row, depth, first);
                const green = sample(row, depth, first + 1);
                const blue = sample(row, depth, first + 2);
                const transparent = if (color_key) |key| key[0] == red and key[1] == green and key[2] == blue else false;
                return .{ eightBits(red, depth), eightBits(green, depth), eightBits(blue, depth), if (transparent) 0 else 255 };
            },
            .rgba => return .{
                eightBits(sample(row, depth, first), depth),
                eightBits(sample(row, depth, first + 1), depth),
                eightBits(sample(row, depth, first + 2), depth),
                eightBits(sample(row, depth, first + 3), depth),
            },
            .palette => {
                const index = sample(row, depth, first);
                if (index >= palette.count) return error.CorruptPng;
                return palette.colors[index];
            },
            _ => unreachable,
        }
    }
};

fn texelCount(width: u32, height: u32) ReadError!usize {
    return std.math.cast(usize, @as(u64, width) * height) orelse error.OutOfMemory;
}

/// The `index`th sample of a row, packed most significant bits first when
/// narrower than a byte.
fn sample(row: []const u8, bit_depth: u8, index: usize) u16 {
    return switch (bit_depth) {
        8 => row[index],
        16 => std.mem.readInt(u16, row[index * 2 ..][0..2], .big),
        else => {
            const bit = index * bit_depth;
            const shift: u3 = @intCast(8 - bit_depth - bit % 8);
            const mask = (@as(u8, 1) << @intCast(bit_depth)) - 1;
            return (row[bit / 8] >> shift) & mask;
        },
    };
}

fn eightBits(value: u16, bit_depth: u8) u8 {
    return switch (bit_depth) {
        16 => @intCast(value >> 8),
        8 => @intCast(value),
        else => @intCast(value * 255 / ((@as(u16, 1) << @intCast(bit_depth)) - 1)),
    };
}

fn unfilter(filter: Filter, row: []u8, above: ?[]const u8, stride: usize) void {
    for (row, 0..) |*byte, index| {
        const left: u8 = if (index >= stride) row[index - stride] else 0;
        const up: u8 = if (above) |previous| previous[index] else 0;
        const up_left: u8 = if (above != null and index >= stride) above.?[index - stride] else 0;
        byte.* +%= predict(filter, left, up, up_left);
    }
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

fn expectReadAs(comptime name: []const u8, comptime expected_name: []const u8) !void {
    const gpa = std.testing.allocator;
    const decoded = try read(gpa, @embedFile("testdata/png/" ++ name ++ ".png"));
    defer decoded.deinit(gpa);
    const expected = try read(gpa, @embedFile("testdata/png/" ++ expected_name ++ ".rgba8.png"));
    defer expected.deinit(gpa);
    errdefer std.debug.print("{s}.png differs from {s}.rgba8.png\n", .{ name, expected_name });
    try std.testing.expectEqual(expected.width, decoded.width);
    try std.testing.expectEqual(expected.height, decoded.height);
    try std.testing.expectEqualSlices([4]u8, expected.texels, decoded.texels);
}

test "a grey PNG of 1, 2, 4, 8 or 16 bits, keyed or interlaced, is read as ImageMagick reads it" {
    try expectReadAs("grey1", "grey1");
    try expectReadAs("grey2", "grey2");
    try expectReadAs("grey2-interlaced", "grey2");
    try expectReadAs("grey4", "grey4");
    try expectReadAs("grey8", "grey8");
    try expectReadAs("grey8-keyed", "grey8-keyed");
    try expectReadAs("grey16", "grey16");
    try expectReadAs("grey16-interlaced", "grey16");
}

test "a grey PNG with alpha of 8 or 16 bits, interlaced or not, is read as ImageMagick reads it" {
    try expectReadAs("grey-alpha8", "grey-alpha8");
    try expectReadAs("grey-alpha8-interlaced", "grey-alpha8");
    try expectReadAs("grey-alpha16", "grey-alpha16");
}

test "an RGB or RGBA PNG of 8 or 16 bits, keyed or interlaced, is read as ImageMagick reads it" {
    try expectReadAs("rgb8", "rgb8");
    try expectReadAs("rgb8-interlaced", "rgb8");
    try expectReadAs("rgb8-keyed", "rgb8-keyed");
    try expectReadAs("rgb16", "rgb16");
    try expectReadAs("rgba8", "rgba16");
    try expectReadAs("rgba16", "rgba16");
    try expectReadAs("rgba16-interlaced", "rgba16");
}

test "a palette PNG of 1, 2, 4 or 8 bits, with transparency or interlaced, is read as ImageMagick reads it" {
    try expectReadAs("palette1", "palette1");
    try expectReadAs("palette2", "palette2");
    try expectReadAs("palette4", "palette4");
    try expectReadAs("palette4-interlaced", "palette4");
    try expectReadAs("palette8", "palette8");
    try expectReadAs("palette8-interlaced", "palette8");
}

test "a screenshot Chromium wrote is read as ImageMagick reads it" {
    try expectReadAs("chromium-rgb8", "chromium-rgb8");
}

test "a PNG whose header, palette or data is malformed is refused without reading past it" {
    const gpa = std.testing.allocator;
    const good = @embedFile("testdata/png/palette2.png");
    try std.testing.expectError(error.CorruptPng, read(gpa, good[0 .. good.len - 20]));
    var no_palette: [good.len]u8 = good.*;
    const palette_at = std.mem.indexOf(u8, &no_palette, "PLTE").?;
    @memcpy(no_palette[palette_at..][0..4], "pLTe");
    try std.testing.expectError(error.CorruptPng, read(gpa, &no_palette));
    var sixty_four_bits: [good.len]u8 = good.*;
    sixty_four_bits[signature.len + 8 + 8] = 64;
    try std.testing.expectError(error.UnsupportedPng, read(gpa, &sixty_four_bits));
}

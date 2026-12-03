const std = @import("std");
const builtin = @import("builtin");

/// How a window's 32-bit pixels hold a color: where each channel's byte sits
/// in the pixel's value, and the order the value's bytes are stored in.
/// The CPU reference's texels are red, green, blue and alpha in that byte
/// order, premultiplied.
pub const PixelLayout = struct {
    red_shift: u5,
    green_shift: u5,
    blue_shift: u5,
    alpha_shift: u5,
    endian: std.builtin.Endian = .little,

    /// Wayland's ARGB8888 and XRGB8888, and an X server's usual 24- and
    /// 32-bit visuals on a little-endian machine: bytes blue, green, red and
    /// alpha.
    pub const blue_first: PixelLayout = .{ .red_shift = 16, .green_shift = 8, .blue_shift = 0, .alpha_shift = 24 };

    /// The layout of a visual's channel masks, each a byte wide, with alpha
    /// in the byte they leave; null for any other visual.
    pub fn ofMasks(red_mask: u32, green_mask: u32, blue_mask: u32, endian: std.builtin.Endian) ?PixelLayout {
        const red_shift = byteShiftOf(red_mask) orelse return null;
        const green_shift = byteShiftOf(green_mask) orelse return null;
        const blue_shift = byteShiftOf(blue_mask) orelse return null;
        const used = red_mask | green_mask | blue_mask;
        if (@popCount(used) != 24) return null;
        const alpha_shift: u5 = @intCast(@ctz(~used));
        return .{ .red_shift = red_shift, .green_shift = green_shift, .blue_shift = blue_shift, .alpha_shift = alpha_shift, .endian = endian };
    }

    fn byteShiftOf(mask: u32) ?u5 {
        const shift = @ctz(mask);
        if (shift >= 32 or shift % 8 != 0 or mask >> @intCast(shift) != 0xff) return null;
        return @intCast(shift);
    }

    pub fn encode(layout: PixelLayout, texel: [4]u8) [4]u8 {
        const value = @as(u32, texel[0]) << layout.red_shift | @as(u32, texel[1]) << layout.green_shift | @as(u32, texel[2]) << layout.blue_shift | @as(u32, texel[3]) << layout.alpha_shift;
        var bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &bytes, value, layout.endian);
        return bytes;
    }

    pub fn decode(layout: PixelLayout, bytes: [4]u8) [4]u8 {
        const value = std.mem.readInt(u32, &bytes, layout.endian);
        return .{ @truncate(value >> layout.red_shift), @truncate(value >> layout.green_shift), @truncate(value >> layout.blue_shift), @truncate(value >> layout.alpha_shift) };
    }

    /// Writes `texels`, `size` of them in rows from the top, into
    /// `destination` in this layout, `destination_stride` bytes to a row.
    pub fn encodeRows(layout: PixelLayout, texels: []const [4]u8, size: [2]u32, destination: []u8, destination_stride: usize) void {
        std.debug.assert(texels.len == @as(usize, size[0]) * size[1]);
        const row_bytes = @as(usize, size[0]) * 4;
        for (0..size[1]) |row| {
            const source = texels[row * size[0] ..][0..size[0]];
            const pixels: [][4]u8 = @ptrCast(destination[row * destination_stride ..][0..row_bytes]);
            if (std.meta.eql(layout, blue_first) and comptime builtin.cpu.arch.endian() == .little) {
                for (source, pixels) |texel, *pixel| pixel.* = .{ texel[2], texel[1], texel[0], texel[3] };
            } else {
                for (source, pixels) |texel, *pixel| pixel.* = layout.encode(texel);
            }
        }
    }
};

/// What a window was last given: its pixels as the compositor or X server
/// reads them, which `texel` reads back as the CPU reference drew them.
pub const PresentedPixels = struct {
    bytes: []const u8,
    size: [2]u32,
    stride: usize,
    layout: PixelLayout,
    through: Through,

    pub const Through = enum {
        /// A `wl_buffer` of a `wl_shm` pool, attached and committed.
        wayland_shared_memory,
        /// MIT-SHM's `ShmPutImage` from memory the X server maps too.
        x11_shared_memory,
        /// `PutImage` requests carrying the pixels.
        x11_put_image,
    };

    /// The texel at `x`, `y`, red, green, blue and alpha.
    pub fn texel(pixels: PresentedPixels, x: u32, y: u32) [4]u8 {
        return pixels.layout.decode(pixels.bytes[y * pixels.stride + @as(usize, x) * 4 ..][0..4].*);
    }
};

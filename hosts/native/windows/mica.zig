const std = @import("std");
const zui = @import("zui");

/// The gray Mica mixes the desktop into, and how much of it. WinUI's own Mica
/// publishes these values.
const Tint = struct { gray: f32, opacity: f32 };

const tints: std.EnumArray(zui.Environment.Theme, Tint) = .init(.{
    .light = .{ .gray = 243, .opacity = 0.5 },
    .dark = .{ .gray = 32, .opacity = 0.8 },
});

/// The shares of red, green and blue in the luminosity the blend keeps.
const luminosity_shares = [3]f32{ 0.3, 0.59, 0.11 };

/// Added at both ends, since the system may change its recipe a little.
const margin = 8;

pub const ranges: std.EnumArray(zui.Environment.Theme, zui.ColorRange) = .init(.{
    .light = rangeOver(tints.get(.light)),
    .dark = rangeOver(tints.get(.dark)),
});

/// Mica gives the blurred wallpaper the tint's luminosity, so a channel goes
/// farthest from the gray where the other two are both 0 or both full.
fn rangeOver(tint: Tint) zui.ColorRange {
    var least: [3]f32 = undefined;
    var most: [3]f32 = undefined;
    for (luminosity_shares, &least, &most) |share, *low, *high| {
        low.* = tinted(@max(0, (tint.gray - (1 - share) * 255) / share), tint) - margin;
        high.* = tinted(@min(255, tint.gray / share), tint) + margin;
    }
    return .{ .darkest = colorOf(least), .lightest = colorOf(most) };
}

fn tinted(wallpaper: f32, tint: Tint) f32 {
    return wallpaper * (1 - tint.opacity) + tint.gray * tint.opacity;
}

fn colorOf(channels: [3]f32) zui.Color {
    var bytes: [3]u8 = undefined;
    for (channels, &bytes) |channel, *byte| byte.* = @intFromFloat(@round(std.math.clamp(channel, 0, 255)));
    return .{ .r = bytes[0], .g = bytes[1], .b = bytes[2] };
}

const testing = std.testing;

fn luminosityOf(color: [3]f32) f32 {
    var luminosity: f32 = 0;
    for (color, luminosity_shares) |channel, share| luminosity += channel * share;
    return luminosity;
}

/// `wallpaper` moved to the tint's luminosity, brought back toward gray where
/// that leaves the range of a channel, then tinted.
fn micaOver(wallpaper: [3]f32, tint: Tint) [3]f32 {
    const shift = tint.gray - luminosityOf(wallpaper);
    var moved: [3]f32 = undefined;
    for (wallpaper, &moved) |channel, *out| out.* = channel + shift;
    const least = @min(moved[0], moved[1], moved[2]);
    const most = @max(moved[0], moved[1], moved[2]);
    for (&moved) |*channel| {
        const from_gray = channel.* - tint.gray;
        if (least < 0) channel.* = tint.gray + from_gray * tint.gray / (tint.gray - least);
        if (most > 255) channel.* = tint.gray + from_gray * (255 - tint.gray) / (most - tint.gray);
        channel.* = tinted(channel.*, tint);
    }
    return moved;
}

test "Mica over every wallpaper color lies within its theme's range, by the margin" {
    const step = 15;
    for (std.enums.values(zui.Environment.Theme)) |theme| {
        const range = ranges.get(theme);
        const least = [3]u8{ range.darkest.r, range.darkest.g, range.darkest.b };
        const most = [3]u8{ range.lightest.r, range.lightest.g, range.lightest.b };
        for (0..18) |r| for (0..18) |g| for (0..18) |b| {
            const wallpaper = [3]f32{ @floatFromInt(r * step), @floatFromInt(g * step), @floatFromInt(b * step) };
            for (micaOver(wallpaper, tints.get(theme)), least, most) |channel, low, high| {
                const within: f32 = margin - 1;
                try testing.expect(channel >= @as(f32, @floatFromInt(low)) + within);
                try testing.expect(channel <= @as(f32, @floatFromInt(high)) - within or high == 255);
            }
        };
    }
}

test "the recipe gives what was read off the screen over an orange sunset" {
    const sunset = [3]f32{ 177, 119, 107 };
    const read_off: std.EnumArray(zui.Environment.Theme, [3]f32) = .init(.{ .light = .{ 249, 241, 238 }, .dark = .{ 40, 30, 26 } });
    for (std.enums.values(zui.Environment.Theme)) |theme| {
        for (micaOver(sunset, tints.get(theme)), read_off.get(theme)) |derived, read| try testing.expectApproxEqAbs(read, derived, 2);
    }
}

test "the ranges stay on their theme's side" {
    try testing.expectEqual(zui.Color.rgb(0x121212), ranges.get(.dark).darkest);
    try testing.expectEqual(zui.Color.rgb(0x372c55), ranges.get(.dark).lightest);
    try testing.expectEqual(zui.Color.rgb(0xdde7ba), ranges.get(.light).darkest);
    try testing.expectEqual(zui.Color.white, ranges.get(.light).lightest);
}

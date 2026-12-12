const std = @import("std");
const zui = @import("zui");

/// What drew a pixel, as the renderer suite's tolerance sees it.
pub const PixelKind = enum {
    /// A rectangle's fill covering the whole pixel.
    rectangle_interior,
    /// A rectangle's fill covering part of the pixel.
    rectangle_edge,
    border,
    gradient,
    glyph,
    image,
    shadow,

    pub fn description(kind: PixelKind) []const u8 {
        return switch (kind) {
            .rectangle_interior => "rectangle's interior",
            .rectangle_edge => "rectangle's edge",
            .border => "border",
            .gradient => "gradient",
            .glyph => "glyph",
            .image => "image",
            .shadow => "shadow",
        };
    }
};

pub const PixelKinds = std.EnumSet(PixelKind);

/// How far each channel a backend draws may be from the reference's, in
/// 8-bit sRGB levels, by the kind that drew the pixel.
///
/// Each takes 1 level for the GPU's fixed-function blend, plus:
/// - interior: 0, as its coverage is exactly 1;
/// - edge, border: 3, a 16-pixel corner's area (2 levels) and half a level
///   of quantization;
/// - gradient: 1, an OKLab mix in binary32 with the GPU's `pow`;
/// - glyph, image: 1, bilinear weights in steps of 1/256;
/// - shadow: 1, smoothstep and distance in binary32 with fused operations.
pub const reference_tolerances: std.EnumArray(PixelKind, u8) = .init(.{
    .rectangle_interior = 1,
    .rectangle_edge = 4,
    .border = 4,
    .gradient = 2,
    .glyph = 2,
    .image = 2,
    .shadow = 2,
});

/// The scales the renderer suite draws each scene at given a reference; the
/// fractional ones put edges inside pixels.
pub const reference_scales = [_]f32{ 1, 1.25, 1.5, 2 };

/// The largest tolerance among `kinds`, or 0 for none.
pub fn toleranceOf(kinds: PixelKinds) u8 {
    var tolerance: u8 = 0;
    var each = kinds.iterator();
    while (each.next()) |kind| tolerance = @max(tolerance, reference_tolerances.get(kind));
    return tolerance;
}

/// Reads a reference's `kindsAt` result: a `bool` field per `PixelKind`,
/// and `topmost`, the kind drawn last, of an enum with `PixelKind`'s tags.
pub fn kindsOf(reported: anytype) struct { PixelKinds, PixelKind } {
    var kinds: PixelKinds = .initEmpty();
    inline for (comptime std.enums.values(PixelKind)) |kind| {
        if (@field(reported, @tagName(kind))) kinds.insert(kind);
    }
    const topmost = std.meta.stringToEnum(PixelKind, @tagName(reported.topmost)) orelse .rectangle_interior;
    return .{ kinds, topmost };
}

/// A color's channels in sRGB levels, past 255 beyond SDR white; a linear
/// `zui.ExtendedColor` is encoded first.
pub fn encodedLevels(color: anytype) [3]f32 {
    if (@TypeOf(color) == zui.Color) return .{ @floatFromInt(color.r), @floatFromInt(color.g), @floatFromInt(color.b) };
    return .{ encode(color.r) * 255, encode(color.g) * 255, encode(color.b) * 255 };
}

fn encode(linear: f32) f32 {
    const magnitude = @abs(linear);
    const encoded = if (magnitude <= 0.0031308) magnitude * 12.92 else 1.055 * std.math.pow(f32, magnitude, 1.0 / 2.4) - 0.055;
    return if (linear < 0) -encoded else encoded;
}

/// The largest difference between two colors' channels, in levels.
pub fn levelDifference(found: [3]f32, expected: [3]f32) f32 {
    var largest: f32 = 0;
    for (found, expected) |a, b| largest = @max(largest, @abs(a - b));
    return largest;
}

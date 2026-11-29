const std = @import("std");
const zui = @import("zui");

/// What drew a pixel, as far as the renderer suite's tolerance for it is
/// concerned: a solid rectangle's fill wholly covering the pixel or only
/// partly, a border, a gradient, a glyph, an image or a shadow.
pub const PixelKind = enum {
    rectangle_interior,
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

/// How far, in 8-bit levels of the sRGB encoding, each channel a backend
/// draws may be from the reference's where a primitive of each kind drew
/// the pixel. A pixel drawn by several takes the largest of theirs. Every
/// tolerance is one level for the blend, which a GPU rounds in its own
/// fixed-function unit, plus what the kind's own arithmetic may move:
/// - an interior: nothing more, since its coverage is exactly 1;
/// - an edge or a border: 3 more, a corner's coverage of 0.008 of the
///   pixel (2 levels) from a radius of 16 pixels, as a backend computing
///   the exact area may differ, and the quantization's half level;
/// - a gradient: 1 more, an OKLab mix in binary32 with a GPU's own
///   `pow`, within one 8-bit step;
/// - a glyph or an image: 1 more, a GPU's bilinear weights in steps of
///   1/256;
/// - a shadow: 1 more, its smoothstep and distance in binary32 with fused
///   operations.
pub const reference_tolerances: std.EnumArray(PixelKind, u8) = .init(.{
    .rectangle_interior = 1,
    .rectangle_edge = 4,
    .border = 4,
    .gradient = 2,
    .glyph = 2,
    .image = 2,
    .shadow = 2,
});

/// The scales the renderer suite draws each scene at when its harness
/// supplies a reference, fractional ones among them, so an edge falls
/// inside a pixel.
pub const reference_scales = [_]f32{ 1, 1.25, 1.5, 2 };

/// The largest tolerance among `kinds`, or 0 for none.
pub fn toleranceOf(kinds: PixelKinds) u8 {
    var tolerance: u8 = 0;
    var each = kinds.iterator();
    while (each.next()) |kind| tolerance = @max(tolerance, reference_tolerances.get(kind));
    return tolerance;
}

/// What a reference's `kindsAt` reports, read as `PixelKinds` and the
/// kind drawn last: `reported` has a `bool` field named after each
/// `PixelKind` and `topmost`, of an enum whose tags include `PixelKind`'s.
pub fn kindsOf(reported: anytype) struct { PixelKinds, PixelKind } {
    var kinds: PixelKinds = .initEmpty();
    inline for (comptime std.enums.values(PixelKind)) |kind| {
        if (@field(reported, @tagName(kind))) kinds.insert(kind);
    }
    const topmost = std.meta.stringToEnum(PixelKind, @tagName(reported.topmost)) orelse .rectangle_interior;
    return .{ kinds, topmost };
}

/// A channel as a level of the sRGB encoding, past 255 for a color past
/// SDR white: a `zui.Color`'s as stored, and a linear `zui.ExtendedColor`'s
/// encoded.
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

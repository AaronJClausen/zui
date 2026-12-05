const std = @import("std");
const zui = @import("zui");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const repairs_file = @import("repairs.zig");

const Category = zui.design.Category;
const ColorRole = zui.design.ColorRole;
const Oklch = zui.design.Oklch;
const Shade = palette.Shade;

/// A category's colors before they are encoded.
pub const CategoryShades = struct {
    fill: Shade,
    on_fill: Shade,
    container: Shade,
    on_container: Shade,
};

/// `category`'s colors in `scheme` from a page at `placed_page_lightness`:
/// the accent's rules on `seed`'s hue and chroma, each text moved, as a
/// role's is, until it meets its target on its fill or its container,
/// and each move recorded in `repairs`.
pub fn shadesOf(category: Category, seed: Oklch, placed_page_lightness: f32, scheme: palette.DialedScheme, repairs: *repairs_file.Repairs) CategoryShades {
    var shades: CategoryShades = .{
        .fill = palette.shadeOnSeed(.accent, seed, placed_page_lightness, scheme),
        .on_fill = palette.shadeOnSeed(.on_accent, seed, placed_page_lightness, scheme),
        .container = palette.shadeOnSeed(.accent_container, seed, placed_page_lightness, scheme),
        .on_container = palette.shadeOnSeed(.on_accent_container, seed, placed_page_lightness, scheme),
    };
    solvePair(category, .{ .foreground = .on_accent, .background = .accent }, &shades.on_fill, &shades.fill, scheme, repairs);
    solvePair(category, .{ .foreground = .on_accent_container, .background = .accent_container }, &shades.on_container, &shades.container, scheme, repairs);
    return shades;
}

/// The name of the category's color that takes its tone from `role`, as
/// a message names it.
pub fn colorNameOf(role: ColorRole) []const u8 {
    return switch (role) {
        .accent => "fill",
        .on_accent => "on_fill",
        .accent_container => "container",
        .on_accent_container => "on_container",
        else => @tagName(role),
    };
}

fn solvePair(category: Category, pair: contrast.Pair, foreground: *Shade, background: *Shade, scheme: palette.DialedScheme, repairs: *repairs_file.Repairs) void {
    const target = pair.target(scheme.contrast);
    const before: contrast.Contrast = .ofShades(foreground.color, background.color);
    if (before.meets(target)) return;
    const moves = contrast.moveUntilMet(&foreground.color, &background.color, target);
    repairs.record(.{
        .category = category,
        .foreground = pair.foreground,
        .background = pair.background,
        .scheme = scheme.nearerEnd(),
        .contrast = scheme.contrast,
        .target = target,
        .before = before,
        .foreground_moved = moves.foreground,
        .background_moved = moves.background,
    });
}

test "a category takes the accent's rules on its own hue" {
    var repairs: repairs_file.Repairs = .{};
    const seed: Oklch = .{ .lightness = 0.55, .chroma = 0.14, .hue = 150 };
    const shades = shadesOf(.green, seed, palette.default_light_page_lightness, palette.Scheme.light.dialed(), &repairs);
    try std.testing.expect(repairs.isEmpty());
    try std.testing.expectEqual(150, shades.container.color.hue);
    try std.testing.expectEqual(palette.shadeOnSeed(.accent_container, seed, palette.default_light_page_lightness, palette.Scheme.light.dialed()).color.lightness, shades.container.color.lightness);
}

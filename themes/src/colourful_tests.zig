const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.colourful;
const zui_color = @import("zui_color");

test "Colourful resolves at comptime in every scheme and density with nothing repaired" {
    try testing.expectEqual(0, checks.repairsAtComptime(language));
}

test "Colourful meets every contrast target in every scheme, density and color vision, keeps the default's tones, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0xc026d3, .neutral = 0xf0fff7, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

fn hueDistance(first: f32, second: f32) f32 {
    const apart = @abs(first - second);
    return @min(apart, 360 - apart);
}

test "Colourful's accent is vivid, and its tinted neutral is a second color on a hue far from the accent's" {
    try testing.expect(language.seeds.accent.chroma >= 0.22);
    try testing.expect(language.seeds.neutral.chroma >= 0.015);
    try testing.expect(hueDistance(language.seeds.accent.hue, language.seeds.neutral.hue) >= 90);
}

test "Colourful's seven hued categories are vivid and 40 degrees apart, and each fill is a color of its own in light and dark" {
    const hued = [_]design.Category{ .blue, .violet, .rose, .coral, .amber, .green, .teal };
    for (hued, 0..) |category, index| {
        const seed = language.categories.get(category);
        try testing.expect(seed.chroma >= 0.22);
        for (hued[index + 1 ..]) |other| try testing.expect(hueDistance(seed.hue, language.categories.get(other).hue) >= 40);
    }
    const least_fill_distance = 0.1;
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .theme = theme }, &tokens);
        for (hued, 0..) |category, index| {
            const fill: zui_color.Oklab = .fromColor(tokens.categories.get(category).fill);
            for (hued[index + 1 ..]) |other| {
                const other_fill: zui_color.Oklab = .fromColor(tokens.categories.get(other).fill);
                const distance = std.math.hypot(fill.green_red - other_fill.green_red, fill.blue_yellow - other_fill.blue_yellow);
                if (distance < least_fill_distance) {
                    std.debug.print("{t} and {t} are {d:.3} apart in {t}\n", .{ category, other, distance, theme });
                    return error.TestUnexpectedResult;
                }
            }
        }
    }
}

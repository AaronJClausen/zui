const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.maximalist;

test "Maximalist resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Maximalist meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x6a00f4, .neutral = 0xf8eefa, .danger = null, .warning = null, .success = null }, 0x107c10);
}

test "Maximalist's accent is as saturated as the default's rules hold and its neutral is visibly tinted" {
    try testing.expect(language.seeds.accent.chroma >= 0.25);
    try testing.expect(language.seeds.neutral.?.chroma >= 0.018);
    try testing.expect(language.seeds.neutral.?.chroma > 2 * zui_design.default.seeds.neutral.?.chroma);
}

test "Maximalist's categories are all vivid and 45 degrees apart, and its headings tower over its text" {
    const hued = [_]design.Category{ .blue, .violet, .rose, .coral, .amber, .green, .teal };
    for (hued, 0..) |category, index| {
        const seed = language.categories.get(category);
        try testing.expect(seed.chroma >= 0.24);
        for (hued[index + 1 ..]) |other| try testing.expect(checks.hueDistance(seed.hue, language.categories.get(other).hue) >= 45);
    }
    try testing.expect(language.categories.get(.graphite).chroma >= 0.1);
    try testing.expect(language.type.ratio >= 1.4);
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(language, .{}, &tokens);
    try testing.expect(tokens.text_styles.get(.display).size >= 5 * tokens.text_styles.get(.body).size);
}

test "Maximalist spaces every tier at least as wide as the default's, and its shapes do not agree" {
    for (std.enums.values(design.Density)) |density| {
        for (std.enums.values(design.Space)) |tier| {
            try testing.expect(language.spacing.get(checks.spacingOf(density)).space.get(tier) >= zui_design.default.spacing.get(checks.spacingOf(density)).space.get(tier));
        }
    }
    try testing.expectEqual(zui_design.default.spacing.get(.comfortable).space, language.spacing.get(.compact).space);
    try testing.expect(language.shapes.get(.control) != language.shapes.get(.container));
    try testing.expect(language.shapes.get(.container) != language.shapes.get(.popup));
}

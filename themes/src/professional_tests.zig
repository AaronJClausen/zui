const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.professional;

test "Professional resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Professional meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x3b5b8c, .neutral = 0xf5f6f8, .danger = null, .warning = null, .success = null }, 0x107c10);
}

test "Professional's comfortable column is the default's compact, and no tier at any density is wider than the default's" {
    const default_spacing = zui_design.default.spacing;
    try testing.expectEqual(default_spacing.get(.compact).space, language.spacing.get(.comfortable).space);
    for (std.enums.values(design.Density)) |density| {
        for (std.enums.values(design.Space)) |tier| {
            try testing.expect(language.spacing.get(checks.spacingOf(density)).space.get(tier) <= default_spacing.get(checks.spacingOf(density)).space.get(tier));
        }
    }
}

test "Professional's accent is restrained and its neutral all but grey" {
    try testing.expect(language.seeds.accent.chroma <= 0.1);
    try testing.expect(language.seeds.accent.chroma < zui_design.default.seeds.accent.chroma / 1.5);
    try testing.expect(language.seeds.neutral.?.chroma <= 0.005);
    try testing.expectEqual(zui_themes.Kind.application, zui_themes.profiles.professional.kind);
}

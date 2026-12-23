const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.tooling;

test "Tooling resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Tooling meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x0e7c86, .neutral = 0xf2f4f5, .danger = null, .warning = null, .success = null }, 0xc42b1c);
}

test "Tooling's corners are square on every role but the indicator, at every density" {
    for (std.enums.values(design.Density)) |density| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .factors = checks.factorsAt(language, density) }, &tokens);
        for (std.enums.values(design.ShapeRole)) |role| {
            const radius = tokens.corner_radii.get(role).top_left;
            if (role == .indicator) try testing.expectEqual(zui_design.bubble_radius, radius) else try testing.expectEqual(0, radius);
        }
    }
}

test "Tooling's roomy column is the default's compact, and its data is set in monospace at the body's size" {
    try testing.expectEqual(zui_design.default.spacing.get(.compact).space, language.spacing.get(.roomy).space);
    var with_fonts = language;
    with_fonts.type.fonts = .{ .regular = 1, .strong = 2, .monospace = 3 };
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(with_fonts, .{}, &tokens);
    for ([_]design.TypeRole{ .code, .numeric }) |role| {
        try testing.expectEqual(3, tokens.text_styles.get(role).font);
        try testing.expectEqual(tokens.text_styles.get(.body).size, tokens.text_styles.get(role).size);
    }
    try testing.expect(tokens.text_styles.get(.title).size - tokens.text_styles.get(.label).size < 4);
}

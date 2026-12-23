const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.boring;

test "Boring resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Boring meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x5f6b7a, .neutral = 0xf4f4f5, .danger = null, .warning = null, .success = null }, 0xc42b1c);
}

test "Boring's accent and neutral are all but grey, and its type scale is flatter than the default's" {
    try testing.expect(language.seeds.accent.chroma <= 0.03);
    try testing.expect(language.seeds.neutral.?.chroma <= 0.005);
    try testing.expect(language.type.ratio < zui_design.default.type.ratio);
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(language, .{}, &tokens);
    try testing.expect(tokens.text_styles.get(.display).size < 2 * tokens.text_styles.get(.body).size);
}

test "Boring animates nothing: every tween and spring lands at once and no control scales" {
    for (checks.tweensOf(checks.resolvedMotionOf(language))) |tween| try testing.expectEqual(0, tween.duration);
    for (checks.springsOf(checks.resolvedMotionOf(language))) |spring| try testing.expectEqual(zui.motion.Pace.instant, spring.pace);
    try testing.expectEqual(1, language.motion.press_scale);
}

test "Boring shapes and spaces as the default does" {
    for (std.enums.values(design.ShapeRole)) |role| {
        try testing.expectEqual(zui_design.default.shapes.get(role), language.shapes.get(role));
    }
    for (std.enums.values(design.Density)) |density| {
        try testing.expectEqual(zui_design.default.spacing.get(checks.spacingOf(density)).space, language.spacing.get(checks.spacingOf(density)).space);
    }
}

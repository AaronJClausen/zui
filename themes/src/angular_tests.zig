const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.angular;

test "Angular resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Angular meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0xe4572e, .neutral = 0xf2f2f2, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

test "Angular cuts every corner at every density, none square, its chips and indicators cut to hexagons and diamonds" {
    try testing.expectEqual(zui.CornerShape.chamfer, language.factors.corner_shape);
    for (std.enums.values(design.Density)) |density| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .factors = checks.factorsAt(language, density) }, &tokens);
        for (std.enums.values(design.ShapeRole)) |role| {
            try testing.expect(tokens.corner_radii.get(role).top_left > 0);
            try testing.expectEqual(zui.CornerShape.chamfer, tokens.corner_shapes.get(role));
        }
        for ([_]design.ShapeRole{ .chip, .indicator }) |role| {
            try testing.expectEqual(zui_design.bubble_radius, tokens.corner_radii.get(role).top_left);
        }
    }
}

test "Angular's tweens are all linear and its type scale is steep" {
    for (checks.tweensOf(language.motion)) |tween| try testing.expectEqual(zui.motion.Easing.linear, tween.easing);
    try testing.expect(language.type.ratio >= 1.3);
    try testing.expectEqual(0, language.seeds.neutral.?.chroma);
    try testing.expectEqual(zui_themes.Kind.application, zui_themes.profiles.angular.kind);
}

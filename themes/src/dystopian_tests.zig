const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.dystopian;

test "Dystopian resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Dystopian meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0xa39a3b, .neutral = 0xe6e6e1, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

test "Dystopian is set in monospace throughout, on muted sulfur and concrete" {
    try testing.expectEqual(zui.design.Face.monospace, language.factors.face);
    try testing.expectEqual(zui_themes.Kind.game, zui_themes.profiles.dystopian.kind);
    try testing.expect(language.seeds.accent.chroma <= 0.12);
    try testing.expect(language.seeds.neutral.?.chroma <= 0.01);
    try testing.expect(checks.hueDistance(language.seeds.accent.hue, language.seeds.neutral.?.hue) <= 5);
    try testing.expect(language.seeds.accent.hue >= 90 and language.seeds.accent.hue <= 120);
}

test "Dystopian's corners are square or sharp at every density, but its indicators'" {
    for (std.enums.values(design.Density)) |density| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .factors = checks.factorsAt(language, density) }, &tokens);
        for (std.enums.values(design.ShapeRole)) |role| {
            const radius = tokens.corner_radii.get(role).top_left;
            if (role == .indicator) try testing.expectEqual(zui_design.bubble_radius, radius) else try testing.expect(radius <= 4);
        }
    }
}

test "Dystopian is heavy: every tween is slower than the default's and eased in, every spring is looser" {
    for (checks.tweensOf(checks.resolvedMotionOf(language)), checks.tweensOf(checks.resolvedMotionOf(zui_design.default))) |tween, default| {
        try testing.expect(tween.duration >= 1.5 * default.duration);
        try testing.expect(tween.duration >= 0.2);
        try testing.expect(tween.easing != .ease_out);
    }
    for (checks.springsOf(checks.resolvedMotionOf(language)), checks.springsOf(checks.resolvedMotionOf(zui_design.default))) |spring, default| {
        try testing.expect(spring.settlingSeconds() >= 1.5 * default.settlingSeconds());
    }
    try testing.expectEqual(1, language.motion.press_scale);
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.futuristic;

test "Futuristic resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}
const zui_color = @import("zui_color");

test "Futuristic meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x00a8e8, .neutral = 0xe9f1f8, .danger = null, .warning = null, .success = null }, 0xc42b1c);
}

test "Futuristic is one cool family: a vivid cyan accent on a neutral within 15 degrees of its hue, in every scheme" {
    try testing.expect(language.seeds.accent.hue >= 200 and language.seeds.accent.hue <= 260);
    try testing.expect(language.seeds.accent.chroma >= 0.14);
    try testing.expect(checks.hueDistance(language.seeds.accent.hue, language.seeds.neutral.?.hue) <= 15);
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .theme = theme }, &tokens);
        const colors = tokens.colors.get(.idle);
        for ([_]design.ColorRole{ .background, .on_surface, .outline, .accent }) |role| {
            const seen: zui_color.Oklch = .fromColor(colors.get(role));
            try testing.expect(checks.hueDistance(seen.hue_degrees, language.seeds.accent.hue) <= 25);
        }
    }
}

test "Futuristic's corners are continuous and its motion crisp: no tween over 200 ms, every spring stiffer than the default's" {
    try testing.expectEqual(zui.CornerShape.continuous, language.factors.corner_shape);
    for (checks.tweensOf(checks.resolvedMotionOf(language))) |tween| try testing.expect(tween.duration <= 0.2);
    for (checks.springsOf(checks.resolvedMotionOf(language)), checks.springsOf(checks.resolvedMotionOf(zui_design.default))) |spring, default| {
        try testing.expect(spring.angular_frequency > default.angular_frequency);
    }
    try testing.expectEqual(zui_themes.Kind.game, zui_themes.profiles.futuristic.kind);
}

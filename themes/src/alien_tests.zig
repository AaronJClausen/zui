const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.alien;

test "Alien resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Alien meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x7ddf3a, .neutral = 0xede6f5, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

const resolver_danger_hue = 27;
const resolver_warning_hue = 75;
const resolver_success_hue = 150;

test "Alien's accent and neutral are near complements, and its status hues are none of the resolver's" {
    try testing.expect(checks.hueDistance(language.seeds.accent.hue, language.seeds.neutral.?.hue) >= 150);
    try testing.expect(language.seeds.neutral.?.chroma >= 0.02);
    const seeds = language.seeds;
    try testing.expect(checks.hueDistance(seeds.danger_hue.?, resolver_danger_hue) >= 20);
    try testing.expect(checks.hueDistance(seeds.warning_hue.?, resolver_warning_hue) >= 20);
    try testing.expect(checks.hueDistance(seeds.success_hue.?, resolver_success_hue) >= 20);
}

test "Alien has no edge: continuous corners, soft or pill on every role" {
    try testing.expectEqual(zui.CornerShape.continuous, language.factors.corner_shape);
    for (std.enums.values(design.ShapeRole)) |role| {
        try testing.expect(@intFromEnum(language.shapes.get(role)) >= @intFromEnum(design.CornerSize.soft));
    }
}

test "Alien sways: its springs are looser than the default's, and a pressed control swells" {
    for (checks.springsOf(language.motion), checks.springsOf(zui_design.default.motion)) |spring, default| {
        try testing.expect(spring.angular_frequency < default.angular_frequency);
    }
    for (checks.tweensOf(language.motion)) |tween| try testing.expectEqual(zui.motion.Easing.ease_in_out, tween.easing);
    try testing.expect(language.motion.press_scale > 1);
    try testing.expectEqual(zui_themes.Kind.game, zui_themes.profiles.alien.kind);
}

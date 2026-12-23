const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.nerdy;
const zui_color = @import("zui_color");

test "Nerdy resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Nerdy meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x00c853, .neutral = 0x0b140d, .danger = null, .warning = null, .success = null }, 0x3584e4);
}

test "Nerdy is set in monospace throughout, its page and its accent on one green" {
    try testing.expectEqual(zui.design.Face.monospace, language.factors.face);
    try testing.expect(@abs(language.seeds.accent.hue - language.seeds.neutral.?.hue) < 5);
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(language, .{ .theme = .dark }, &tokens);
    const colors = tokens.colors.get(.idle);
    for ([_]design.ColorRole{ .background, .on_surface, .outline, .accent }) |role| {
        const seen: zui_color.Oklch = .fromColor(colors.get(role));
        try testing.expect(@abs(seen.hue_degrees - language.seeds.accent.hue) < 8);
    }
}

test "Nerdy's success is a terminal's cyan, not taken for its green accent" {
    try testing.expect(@abs(language.seeds.success_hue.? - language.seeds.accent.hue) >= 40);
    try testing.expectEqual(zui.CornerShape.chamfer, language.factors.corner_shape);
}

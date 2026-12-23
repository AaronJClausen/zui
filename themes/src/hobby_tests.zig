const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.hobby;

test "Hobby resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}
const zui_color = @import("zui_color");

test "Hobby meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x8a5a2b, .neutral = 0xf3efe6, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

test "Hobby's accent and neutral are one warm family of browns and linens" {
    try testing.expect(language.seeds.accent.hue >= 40 and language.seeds.accent.hue <= 90);
    try testing.expect(checks.hueDistance(language.seeds.accent.hue, language.seeds.neutral.?.hue) <= 30);
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(language, .{ .theme = .light }, &tokens);
    const page: zui_color.Oklch = .fromColor(tokens.colors.get(.idle).get(.background));
    try testing.expect(checks.hueDistance(page.hue_degrees, language.seeds.accent.hue) <= 30);
}

test "Hobby's categories are earth tones, none above a chroma of 0.1, and each fill is still a color of its own" {
    for (std.enums.values(design.Category)) |category| {
        try testing.expect(language.categories.get(category).chroma <= 0.1);
    }
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .theme = theme }, &tokens);
        for (std.enums.values(design.Category)) |category| {
            const fill: zui_color.Oklch = .fromColor(tokens.categories.get(category).fill);
            try testing.expect(fill.chroma <= 0.14);
        }
    }
}

test "Hobby is unhurried: every hover and dialog takes longer than the default's" {
    const own = checks.resolvedMotionOf(language);
    const default = checks.resolvedMotionOf(zui_design.default);
    try testing.expect(own.state.duration > default.state.duration);
    try testing.expect(own.dialog_enter.duration > default.dialog_enter.duration);
    try testing.expect(own.disclosure.duration > default.disclosure.duration);
}

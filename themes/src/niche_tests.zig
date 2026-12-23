const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.niche;

test "Niche resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Niche meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x9acd00, .neutral = 0xf2eef2, .danger = null, .warning = null, .success = null }, 0xc42b1c);
}

const resolver_danger_hue = 27;
const resolver_warning_hue = 75;
const resolver_success_hue = 150;

test "Niche moves all three status hues from the resolver's, and far from the accent's" {
    const seeds = language.seeds;
    try testing.expect(checks.hueDistance(seeds.danger_hue.?, resolver_danger_hue) >= 20);
    try testing.expect(checks.hueDistance(seeds.warning_hue.?, resolver_warning_hue) >= 20);
    try testing.expect(checks.hueDistance(seeds.success_hue.?, resolver_success_hue) >= 20);
    for ([_]f32{ seeds.danger_hue.?, seeds.warning_hue.?, seeds.success_hue.? }) |hue| {
        try testing.expect(checks.hueDistance(hue, seeds.accent.hue) >= 40);
    }
}

test "Niche sets small text under steep headings, square boxes beside round tags and pictures" {
    try testing.expect(language.type.body_size <= 14);
    try testing.expect(language.type.ratio >= 1.5);
    for ([_]design.ShapeRole{ .control, .container, .popup }) |role| {
        try testing.expectEqual(design.CornerSize.square, language.shapes.get(role));
    }
    for ([_]design.ShapeRole{ .chip, .image, .indicator }) |role| {
        try testing.expectEqual(design.CornerSize.bubble, language.shapes.get(role));
    }
}

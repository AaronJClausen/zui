const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.social;

test "Social resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Social meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0xf7267a, .neutral = 0xf7f7fa, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

test "Social draws buttons, chips, avatars and indicators as pills and circles at every density and corner preference" {
    for (std.enums.values(design.Density)) |density| {
        for ([_]zui_design.CornerStep{ .sharper, .as_designed, .rounder }) |corners| {
            var tokens: checks.Tokens = .{};
            _ = zui_design.resolve(language, (zui_design.Axes{ .spacing = density, .corners = corners }).preferences(language.factors, .{}), &tokens);
            for ([_]design.ShapeRole{ .control, .chip, .image, .indicator }) |role| {
                const radius = tokens.corner_radii.get(role).top_left;
                if (corners == .sharper) try testing.expect(radius >= 16) else try testing.expectEqual(zui_design.bubble_radius, radius);
            }
        }
    }
}

test "Social's accent is bright" {
    try testing.expect(language.seeds.accent.chroma >= 0.22);
    try testing.expect(language.seeds.accent.chroma > zui_design.default.seeds.accent.chroma);
}

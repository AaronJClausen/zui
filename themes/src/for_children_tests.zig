const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.for_children;

test "For children resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "For children meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0x7c4dff, .neutral = 0xfff8e7, .danger = null, .warning = null, .success = null }, 0x0078d4);
}

test "For children spaces every density wider than the default's, its compact as the default's comfortable" {
    const default_spacing = zui_design.default.spacing;
    try testing.expectEqual(default_spacing.get(.comfortable).space, language.spacing.get(.compact).space);
    for (std.enums.values(design.Density)) |density| {
        for (std.enums.values(design.Space)) |tier| {
            try testing.expect(language.spacing.get(checks.spacingOf(density)).space.get(tier) >= default_spacing.get(checks.spacingOf(density)).space.get(tier));
        }
    }
}

test "For children sets its text large in Comic Neue, rounds every corner and squashes what is pressed" {
    var tokens: checks.Tokens = .{};
    _ = zui_design.resolve(language, .{}, &tokens);
    var default_tokens: checks.Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &default_tokens);
    for (std.enums.values(design.TypeRole)) |role| {
        try testing.expect(tokens.text_styles.get(role).size > default_tokens.text_styles.get(role).size);
    }
    for (std.enums.values(design.ShapeRole)) |role| {
        try testing.expect(@intFromEnum(language.shapes.get(role)) >= @intFromEnum(design.CornerSize.soft));
    }
    try testing.expect(language.motion.press_scale < zui_design.default.motion.press_scale);
    try testing.expectEqual(zui.design.Face.comic_neue, language.factors.face);
}

test "For children's targets are a finger's under a touch pointer at every density" {
    for (std.enums.values(design.Density)) |density| {
        var tokens: checks.Tokens = .{};
        _ = zui_design.resolve(language, .{ .factors = checks.factorsAt(language, density), .pointer = .coarse }, &tokens);
        for (tokens.control_heights.values) |height| try testing.expect(height >= zui_design.touch_floor);
        try testing.expectEqual(zui_design.touch_floor, tokens.target_floors.get(.pointer));
    }
}

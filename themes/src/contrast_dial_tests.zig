const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const design_checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;

const between_the_ends = [_]f32{ 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9 };

fn expectNotBelowNormal(target: zui_design.ContrastTarget, at_normal: zui_design.ContrastTarget) !void {
    try testing.expect(target.lightness_contrast >= at_normal.lightness_contrast);
    try testing.expect(target.ratio >= at_normal.ratio);
}

fn expectMeets(language: design.Design, side: zui.Environment.Theme, contrast_dial: f32, what: []const u8, measured: zui_design.Contrast, target: zui_design.ContrastTarget) !void {
    if (measured.meets(target)) return;
    std.debug.print("{s}: {s} in {t} at contrast {d} is Lc {d:.1}, {d:.2}:1, needs Lc {d:.1}, {d:.2}:1\n", .{ language.name, what, side, contrast_dial, measured.lightness_contrast, measured.ratio, target.lightness_contrast, target.ratio });
    return error.TestUnexpectedResult;
}

test "at nine positions between the contrast dial's ends, in light and dark, every checked pair of every shipped design meets its target in proportion, none below normal's" {
    for (design_checks.shipped) |language| {
        for ([_]zui.Environment.Theme{ .light, .dark }) |side| {
            for (between_the_ends) |contrast_dial| {
                var tokens: design_checks.Tokens = .{};
                var preferences = design_checks.preferencesOf(language, zui_design.Scheme.of(side, .normal), .comfortable);
                preferences.contrast = contrast_dial;
                _ = zui_design.resolve(language, preferences, &tokens);
                for ([_]zui.WidgetState{ .idle, .hovered, .focused, .pressed }) |state| {
                    const colors = tokens.colors.get(state);
                    for (zui_design.checked_pairs) |pair| {
                        const target = pair.target(contrast_dial);
                        try expectNotBelowNormal(target, pair.target(0));
                        try expectMeets(language, side, contrast_dial, @tagName(pair.foreground), .of(colors.get(pair.foreground), colors.get(pair.background)), target);
                    }
                }
                const text_target = zui_design.tierOf(.on_surface).?.target(contrast_dial);
                for (design.SurfaceKind.all) |kind| {
                    const colors = tokens.kind(kind);
                    for (std.enums.values(design.Emphasis)) |emphasis| {
                        try expectMeets(language, side, contrast_dial, @tagName(emphasis), .of(colors.text.get(emphasis), colors.surface), text_target);
                    }
                }
            }
        }
    }
}

fn alternateRowsRatio(language: design.Design, side: zui.Environment.Theme, contrast_dial: f32) f32 {
    var tokens: design_checks.Tokens = .{};
    var preferences = design_checks.preferencesOf(language, zui_design.Scheme.of(side, .normal), .comfortable);
    preferences.contrast = contrast_dial;
    _ = zui_design.resolve(language, preferences, &tokens);
    const idle = tokens.colors.get(.idle);
    return zui_design.Contrast.of(idle.get(.surface_alternate), idle.get(.surface)).ratio;
}

test "alternate rows stand at least as far from surface at high contrast as at normal, in light and dark, for every shipped design" {
    for (design_checks.shipped) |language| {
        for ([_]zui.Environment.Theme{ .light, .dark }) |side| {
            const at_normal = alternateRowsRatio(language, side, 0);
            const at_high = alternateRowsRatio(language, side, 1);
            if (at_high < at_normal) {
                std.debug.print("{s}: alternate rows in {t} are {d:.4}:1 from surface at high contrast, {d:.4}:1 at normal\n", .{ language.name, side, at_high, at_normal });
                return error.TestUnexpectedResult;
            }
        }
    }
}

test "each target lies in proportion between normal's and high's: body text at 0.5 needs Lc 82.5 and 5.75:1" {
    const body = zui_design.tierOf(.on_surface).?;
    try testing.expectEqual(zui_design.ContrastTarget{ .lightness_contrast = 82.5, .ratio = 5.75 }, body.target(0.5));
    try testing.expectEqual(body.targetAtEnd(.normal), body.target(0));
    try testing.expectEqual(body.targetAtEnd(.high), body.target(1));
}

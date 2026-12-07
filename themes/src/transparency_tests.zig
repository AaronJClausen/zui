const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const colors_recorded = @import("colors_recorded.zig");
const colors_tests = @import("colors_tests.zig");
const design_checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;

const dial_values = [_]f32{ 0, 0.25, 0.5, 0.75, 1 };
const material_roles = [_]design.ColorRole{ .surface_chrome, .surface_overlay };
const emphases = [_]design.ColorRole{ .on_surface, .on_surface_muted, .on_surface_accent };
const opaque_scrim_alpha = 217;

/// A material clearer than any text reads through, so the resolver must
/// raise it.
const clear_materials: design.Design.Materials = .{
    .chrome = .{ .blurred = .{ .alpha = 0.2, .radius = 30 } },
    .overlay = .{ .blurred = .{ .alpha = 0.2, .radius = 30 } },
};

test "at a transparency of 0 every shipped design draws the colors recorded, its scrim's alpha raised" {
    for (design_checks.shipped) |language| {
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            const recorded = colors_tests.recordedOf(language.name, scheme).?;
            for ([_]design.Design.Materials{ language.materials, clear_materials }) |materials| {
                var translucent = language;
                translucent.materials = materials;
                var preferences = design_checks.preferencesOf(language, scheme, .comfortable);
                preferences.transparency = 0;
                var tokens: design_checks.Tokens = .{};
                _ = zui_design.resolve(translucent, preferences, &tokens);
                for (std.enums.values(colors_recorded.RecordedRole)) |recorded_role| {
                    const role = colors_recorded.colorRoleOf(recorded_role);
                    var expected: zui.Color = .rgba(recorded.colors.get(recorded_role)[0]);
                    if (role == .scrim) expected.a = opaque_scrim_alpha;
                    try testing.expectEqual(expected, tokens.colors.get(.idle).get(role));
                }
            }
        }
    }
}

test "at five values of the transparency dial, text of each emphasis on each translucent kind of every shipped design meets its target over black and over white" {
    for (design_checks.shipped) |language| {
        for ([_]design.Design.Materials{ language.materials, clear_materials }) |materials| {
            var translucent = language;
            translucent.materials = materials;
            for ([_]zui.Environment.Theme{ .light, .dark }) |side| {
                for (dial_values) |transparency| {
                    for ([_]f32{ 0, 0.5, 1 }) |contrast_dial| {
                        var preferences = design_checks.preferencesOf(language, zui_design.Scheme.of(side, .normal), .comfortable);
                        preferences.transparency = transparency;
                        preferences.contrast = contrast_dial;
                        var tokens: design_checks.Tokens = .{};
                        _ = zui_design.resolve(translucent, preferences, &tokens);
                        errdefer std.debug.print("{s} in {t} at transparency {d}, contrast {d}\n", .{ language.name, side, transparency, contrast_dial });
                        try expectEachEmphasisMeetsItsTarget(&tokens, contrast_dial);
                        if (contrast_dial == 1) for (material_roles) |role| try testing.expectEqual(255, tokens.colors.get(.idle).get(role).a);
                    }
                }
            }
        }
    }
}

fn expectEachEmphasisMeetsItsTarget(tokens: *const design_checks.Tokens, contrast_dial: f32) !void {
    const colors = tokens.colors.getPtrConst(.idle);
    const target = zui_design.tierOf(.on_surface).?.target(contrast_dial);
    for (material_roles) |surface| {
        for (emphases) |text| try testing.expect(zui_design.weakestOverAnyBackdrop(colors.get(text), colors.get(surface)).meets(target));
    }
    const overlay = tokens.kind(.{ .depth = .overlay });
    for (std.enums.values(design.Emphasis)) |emphasis| try testing.expect(zui_design.weakestOverAnyBackdrop(overlay.text.get(emphasis), overlay.surface).meets(target));
}

test "Fluent's chrome and overlays are translucent and blurred, and opaque where the system reduces transparency" {
    var tokens: design_checks.Tokens = .{};
    const repairs = zui_design.resolve(zui_themes.fluent, .from(&.{}, .{}), &tokens);
    try testing.expectEqual(0, repairs.kept_count);
    for (material_roles) |role| {
        try testing.expect(tokens.colors.get(.idle).get(role).a < 255);
        try testing.expectEqual(@as(f32, 30), tokens.blurRadiusOf(role));
    }
    _ = zui_design.resolve(zui_themes.fluent, .from(&.{ .reduced_transparency = true }, .{}), &tokens);
    for (material_roles) |role| {
        try testing.expectEqual(255, tokens.colors.get(.idle).get(role).a);
        try testing.expectEqual(@as(f32, 0), tokens.blurRadiusOf(role));
    }
}

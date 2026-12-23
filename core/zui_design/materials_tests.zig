const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const testing = std.testing;
const design = zui.design;
const ColorRole = design.ColorRole;

const Ui = zui.Context(.{});
const Tokens = design.Tokens(Ui, void);
const material_roles = [_]ColorRole{ .surface_chrome, .surface_overlay };
const roles_drawn_on_materials = [_]ColorRole{ .on_surface, .on_surface_muted, .on_surface_accent, .on_danger_container, .focus };
const dial_values = [_]f32{ 0, 0.25, 0.5, 0.75, 1 };

fn harborWith(materials: design.Design.Materials) design.Design {
    var harbor = zui_design.default;
    harbor.name = "harbor";
    harbor.materials = materials;
    return harbor;
}

const frosted = harborWith(.{
    .chrome = .{ .translucent = .{ .alpha = 0.94 } },
    .overlay = .{ .blurred = .{ .alpha = 0.92, .radius = 24 } },
});
const glassy = harborWith(.{
    .chrome = .{ .translucent = .{ .alpha = 0.1 } },
    .overlay = .{ .blurred = .{ .alpha = 0.1, .radius = 24 } },
});

fn expectWhatIsDrawnMeetsItsTargetOverAnyBackdrop(tokens: *const Tokens, contrast_dial: f32) !void {
    const colors = tokens.colors.getPtrConst(.idle);
    for (material_roles) |surface| {
        if (colors.get(surface).a == 255) continue;
        for (roles_drawn_on_materials) |drawn| {
            const measured = zui_design.weakestOverAnyBackdrop(colors.get(drawn), colors.get(surface));
            const target = zui_design.tierOf(drawn).?.target(contrast_dial);
            if (!measured.meets(target)) {
                std.debug.print("{t} on {t}: {any}, target {any}\n", .{ drawn, surface, measured, target });
                return error.TooFaint;
            }
        }
    }
}

test "text and the focus ring on a translucent surface meet their targets over black and over white along both dials" {
    for ([_]design.Design{ frosted, glassy }) |harbor| {
        for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
            for (dial_values) |transparency| {
                for (dial_values) |contrast| {
                    var tokens: Tokens = .{};
                    _ = zui_design.resolve(harbor, .{ .theme = theme, .transparency = transparency, .contrast = contrast }, &tokens);
                    errdefer std.debug.print("{t}, transparency {d}, contrast {d}\n", .{ theme, transparency, contrast });
                    try expectWhatIsDrawnMeetsItsTargetOverAnyBackdrop(&tokens, contrast);
                }
            }
        }
    }
}

test "over the window's material text meets its target within the range beneath the chrome, whose tint stays as clear as asked, and overlays keep black and white" {
    const thin = harborWith(.{ .chrome = .{ .translucent = .{ .alpha = 0.05 } }, .overlay = .{ .translucent = .{ .alpha = 0.05 } } });
    const ranges: std.EnumArray(zui.Environment.Theme, zui.ColorRange) = .init(.{
        .light = .{ .darkest = .rgb(0xdde7ba), .lightest = .white },
        .dark = .{ .darkest = .rgb(0x121212), .lightest = .rgb(0x372c55) },
    });
    const drawn_on_the_page = roles_drawn_on_materials ++ [_]ColorRole{ .on_success_container, .on_warning_container };
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const range = ranges.get(theme);
        var tokens: Tokens = .{};
        _ = zui_design.resolve(thin, .{ .theme = theme, .beneath_chrome = range }, &tokens);
        const colors = tokens.colors.getPtrConst(.idle);
        try testing.expectEqual(13, colors.get(.surface_chrome).a);
        for (drawn_on_the_page) |drawn| {
            const measured = zui_design.weakestOver(colors.get(drawn), colors.get(.surface_chrome), range);
            try testing.expect(measured.meets(zui_design.tierOf(drawn).?.target(0)));
        }
        for (roles_drawn_on_materials) |drawn| {
            const measured = zui_design.weakestOverAnyBackdrop(colors.get(drawn), colors.get(.surface_overlay));
            try testing.expect(measured.meets(zui_design.tierOf(drawn).?.target(0)));
        }
        var over_any_color: Tokens = .{};
        _ = zui_design.resolve(thin, .{ .theme = theme }, &over_any_color);
        try testing.expect(over_any_color.colors.get(.idle).get(.surface_chrome).a > 13);
    }
}

test "a transparency of 0 or a contrast of 1 draws the opaque design" {
    for ([_]zui_design.Preferences{ .{ .transparency = 0 }, .{ .transparency = std.math.nan(f32) }, .{ .contrast = 1 } }) |preferences| {
        var translucent: Tokens = .{};
        var solid: Tokens = .{};
        _ = zui_design.resolve(frosted, preferences, &translucent);
        _ = zui_design.resolve(harborWith(.{}), preferences, &solid);
        try testing.expectEqual(solid.colors, translucent.colors);
        try testing.expectEqual(@as(f32, 0), translucent.overlay_blur_radius);
    }
}

test "a material too clear for any text is drawn less clear, and the raise is recorded" {
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(glassy, .{}, &tokens);
    var raised: usize = 0;
    for (repairs.slice()) |repair| {
        if (repair.kind != .material) continue;
        raised += 1;
        try testing.expectApproxEqAbs(@as(f32, 0.1), repair.alpha_raised.?.from, 0.001);
        try testing.expectEqual(tokens.colors.get(.idle).get(repair.background).a, @as(u8, @intFromFloat(@round(repair.alpha_raised.?.to * 255))));
    }
    try testing.expectEqual(material_roles.len, raised);
    try testing.expect(tokens.colors.get(.idle).get(.surface_overlay).a < 255);
}

const Flyout = struct {
    pub const Part = enum { panel };
    pub const zuiAppearance = design.Appearance(Part, .{ .panel = .{ .surface = .surface_overlay } });
};

test "a blurred material's look blurs in its tint and has no background" {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(frosted, .{}, &tokens);
    const overlay = tokens.look(Flyout, .panel, .idle);
    try testing.expectEqual(@as(f32, 24), overlay.backdrop_blur.?.radius);
    try testing.expectEqual(tokens.colors.get(.idle).get(.surface_overlay), overlay.backdrop_blur.?.tint);
    try testing.expectEqual(null, overlay.decoration.background);
    _ = zui_design.resolve(frosted, .{ .transparency = 0 }, &tokens);
    const solid = tokens.look(Flyout, .panel, .idle);
    try testing.expectEqual(null, solid.backdrop_blur);
    try testing.expectEqual(tokens.colors.get(.idle).get(.surface_overlay), solid.decoration.background.?);
}

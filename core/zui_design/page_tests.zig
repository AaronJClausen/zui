const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const Tokens = design.Tokens(Ui, void);

fn pageColor(lightness: f32, chroma: f32, hue: f32) zui.Color {
    const shade: palette.Shade = .{ .color = .{ .lightness = lightness, .chroma = chroma, .hue = hue } };
    return shade.encoded(zui.Color);
}

fn lightnessOf(color: zui.Color) f32 {
    return oklab.oklchOfColor(color).lightness;
}

fn pageRepairOf(repairs: *const zui_design.Repairs) ?zui_design.Repair {
    for (repairs.slice()) |repair| {
        if (repair.kind == .page) return repair;
    }
    return null;
}

fn expectEveryPairAndKindMeetsItsTarget(tokens: *const Tokens, contrast_dial: f32, chosen: zui.Color) !void {
    for ([_]zui.WidgetState{ .idle, .hovered, .focused, .pressed }) |state| {
        const colors = tokens.colors.get(state);
        for (zui_design.checked_pairs) |pair| {
            const measured: zui_design.Contrast = .of(colors.get(pair.foreground), colors.get(pair.background));
            if (!measured.meets(pair.target(contrast_dial))) {
                std.debug.print("page {any} at contrast {d}: {t} on {t} {t} is Lc {d:.1}, {d:.2}:1\n", .{ chosen, contrast_dial, pair.foreground, pair.background, state, measured.lightness_contrast, measured.ratio });
                return error.TestUnexpectedResult;
            }
        }
    }
    const text_target = zui_design.tierOf(.on_surface).?.target(contrast_dial);
    for (design.SurfaceKind.all) |kind| {
        const colors = tokens.kind(kind);
        for (std.enums.values(design.Emphasis)) |emphasis| {
            const measured: zui_design.Contrast = .of(colors.text.get(emphasis), colors.surface);
            if (!measured.meets(text_target)) {
                std.debug.print("page {any} at contrast {d}: {t} text on {any} is Lc {d:.1}, {d:.2}:1\n", .{ chosen, contrast_dial, emphasis, kind, measured.lightness_contrast, measured.ratio });
                return error.TestUnexpectedResult;
            }
        }
    }
}

/// The background is the chosen page placed by its side's rules, or, where
/// the page was repaired, the lightness the repair returned.
fn expectThePageMoveReturned(tokens: *const Tokens, repairs: *const zui_design.Repairs, chosen: zui.Color, contrast_dial: f32) !void {
    try testing.expectEqual(@as(u32, 0), repairs.dropped);
    for (repairs.slice()) |repair| {
        if (repair.kind == .contrast or repair.kind == .page) try testing.expect(!repair.before.meets(repair.target));
    }
    const chosen_lightness = lightnessOf(chosen);
    const scheme: zui_design.DialedScheme = .{ .side = zui_design.themeOfPage(chosen), .contrast = contrast_dial };
    const page_lightness = if (pageRepairOf(repairs)) |repair| moved: {
        const move = repair.background_moved.?;
        try testing.expectApproxEqAbs(chosen_lightness, move.from, 0.0001);
        break :moved move.to;
    } else chosen_lightness;
    const chosen_page = oklab.oklchOfColor(chosen);
    const placed_page: palette.Shade = .{ .color = .{ .lightness = palette.pageLightnessIn(page_lightness, scheme), .chroma = chosen_page.chroma, .hue = chosen_page.hue } };
    try testing.expectApproxEqAbs(lightnessOf(placed_page.encoded(zui.Color)), lightnessOf(tokens.colors.get(.idle).get(.background)), 0.01);
}

const six_hues = [_]f32{ 0, 60, 120, 180, 240, 300 };
const three_chromas = [_]f32{ 0, 0.04, 0.1 };

test "a chosen page at every 0.05 of lightness, in six hues at three chromas, resolves with every checked pair meeting its target and every repair returned" {
    for (0..21) |step| {
        const lightness = @as(f32, @floatFromInt(step)) * 0.05;
        for (six_hues) |hue| {
            for (three_chromas) |chroma| {
                const chosen = pageColor(lightness, chroma, hue);
                for ([_]f32{ 0, 1 }) |contrast_dial| {
                    var tokens: Tokens = .{};
                    const repairs = zui_design.resolve(zui_design.default, .{ .page = chosen, .theme = zui_design.themeOfPage(chosen), .contrast = contrast_dial }, &tokens);
                    try expectEveryPairAndKindMeetsItsTarget(&tokens, contrast_dial, chosen);
                    try expectThePageMoveReturned(&tokens, &repairs, chosen, contrast_dial);
                }
            }
        }
    }
}

test "a chosen page between the contrast dial's ends resolves with every checked pair meeting its target" {
    for (0..21) |step| {
        const chosen = pageColor(@as(f32, @floatFromInt(step)) * 0.05, 0.04, 30);
        for ([_]f32{ 0.25, 0.5, 0.75 }) |contrast_dial| {
            var tokens: Tokens = .{};
            const repairs = zui_design.resolve(zui_design.default, .{ .page = chosen, .theme = zui_design.themeOfPage(chosen), .contrast = contrast_dial }, &tokens);
            try expectEveryPairAndKindMeetsItsTarget(&tokens, contrast_dial, chosen);
            try expectThePageMoveReturned(&tokens, &repairs, chosen, contrast_dial);
        }
    }
}

test "a page lighter than the turn resolves by light's rules and one darker by dark's, and the theme reads as each, whatever theme was chosen" {
    const lighter = pageColor(0.8, 0.03, 90);
    const darker = pageColor(0.55, 0.03, 90);
    for ([_]zui.Color{ lighter, darker }, [_]zui.Environment.Theme{ .light, .dark }) |chosen, side| {
        for (std.enums.values(zui.Environment.Theme)) |chosen_theme| {
            const preferences: zui_design.Preferences = .from(&.{}, .{ .page = chosen, .theme = chosen_theme });
            try testing.expectEqual(side, preferences.theme);
            var tokens: Tokens = .{};
            _ = zui_design.resolve(zui_design.default, preferences, &tokens);
            const colors = tokens.colors.get(.idle);
            const page = lightnessOf(colors.get(.background));
            const text_is_darker = lightnessOf(colors.get(.on_surface)) < page;
            const inverse_is_darker = lightnessOf(colors.get(.surface_inverse)) < page;
            try testing.expectEqual(side == .light, text_is_darker);
            try testing.expectEqual(side == .light, inverse_is_darker);
        }
    }
}

test "a chosen page that carries its text is the background as it is, and tints every surface with its hue" {
    const paper = pageColor(0.96, 0.03, 85);
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(zui_design.default, .from(&.{}, .{ .page = paper }), &tokens);
    try testing.expectEqual(null, pageRepairOf(&repairs));
    const colors = tokens.colors.get(.idle);
    try testing.expectEqual(paper, colors.get(.background));
    for ([_]design.ColorRole{ .surface, .surface_sunken, .surface_raised, .on_surface }) |role| {
        const hue = oklab.oklchOfColor(colors.get(role)).hue;
        try testing.expect(@abs(hue - 85) < 10);
    }
}

test "a page near the middle of lightness moves away from its text, keeping its side, and the move is returned" {
    for ([_]f32{ 0.72, 0.66 }, [_]zui.Environment.Theme{ .light, .dark }) |lightness, side| {
        const chosen = pageColor(lightness, 0.02, 200);
        var tokens: Tokens = .{};
        const repairs = zui_design.resolve(zui_design.default, .from(&.{}, .{ .page = chosen }), &tokens);
        const repair = pageRepairOf(&repairs) orelse return error.TestExpectedPageRepair;
        try testing.expectEqual(design.ColorRole.on_surface, repair.foreground);
        try testing.expectEqual(side, repair.scheme.side());
        const move = repair.background_moved.?;
        if (side == .light) try testing.expect(move.to > move.from) else try testing.expect(move.to < move.from);
        try testing.expectEqual(side, zui_design.themeOfPage(tokens.colors.get(.idle).get(.background)));
        try expectEveryPairAndKindMeetsItsTarget(&tokens, 0, chosen);
    }
}

test "a chosen page is repaired, never a compile error, at comptime" {
    const repaired = comptime repaired: {
        var tokens: Tokens = .{};
        const repairs = zui_design.resolve(zui_design.default, .{ .page = pageColor(0.72, 0.02, 200), .contrast = 1 }, &tokens);
        break :repaired repairs;
    };
    try testing.expect(pageRepairOf(&repaired) != null);
}

test "set back to null, or with a theme chosen, the page is the design's again" {
    var design_page: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .from(&.{}, .{ .theme = .dark }), &design_page);

    var choices: zui_design.Choices = .{ .page = pageColor(0.9, 0.05, 30), .theme = .dark };
    var chosen_page: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .from(&.{}, choices), &chosen_page);
    try testing.expect(!std.meta.eql(design_page.colors, chosen_page.colors));

    choices.page = null;
    var set_back: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .from(&.{}, choices), &set_back);
    try testing.expectEqual(design_page.colors, set_back.colors);

    choices.page = pageColor(0.9, 0.05, 30);
    zui_design.choose(&choices, zui_design.default.factors, .theme, .dark);
    try testing.expectEqual(null, choices.page);
    choices.page = pageColor(0.9, 0.05, 30);
    zui_design.choose(&choices, zui_design.default.factors, .theme, null);
    try testing.expectEqual(null, choices.page);
}

test "the page setting is a color that follows no system, and the design's page is its first choice" {
    const description = zui_design.descriptionOf(.page);
    try testing.expectEqual(zui_design.SettingKind.color, description.kind);
    try testing.expectEqual(null, description.follows_system);
    for (std.enums.values(zui.Environment.Theme)) |theme| {
        const own = zui_design.pageColorOf(zui_design.default, theme);
        var tokens: Tokens = .{};
        _ = zui_design.resolve(zui_design.default, .{ .theme = theme }, &tokens);
        try testing.expectEqual(own, tokens.colors.get(.idle).get(.background));
        try testing.expectEqual(theme, zui_design.themeOfPage(own));
    }
}

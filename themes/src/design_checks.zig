const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_color = @import("zui_color");
const zui_themes = @import("zui_themes");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
pub const Tokens = design.Tokens(Ui, void);

/// zui's default design and every design of `zui_themes`.
pub const shipped = [_]design.Design{
    zui_design.default,      zui_themes.fluent,    zui_themes.libadwaita, zui_themes.breeze,
    zui_themes.professional, zui_themes.tooling,   zui_themes.colourful,  zui_themes.for_children,
    zui_themes.nerdy,        zui_themes.social,    zui_themes.angular,    zui_themes.boring,
    zui_themes.hobby,        zui_themes.fun,       zui_themes.maximalist, zui_themes.niche,
    zui_themes.futuristic,   zui_themes.dystopian, zui_themes.alien,
};

/// The sRGB colors a design publishes, which its seeds are converted from.
/// A null status is one whose hue the design moved.
pub const Sources = struct {
    accent: u24,
    neutral: u24,
    danger: ?u24,
    warning: ?u24,
    success: ?u24,
};

pub fn withoutMaterials(language: design.Design) design.Design {
    var opaque_language = language;
    opaque_language.materials = .{};
    return opaque_language;
}

pub fn factorsAt(language: design.Design, density: design.Density) design.Factors {
    var factors = language.factors;
    const named = zui_design.density_factors.get(density);
    factors.spacing = named.spacing;
    factors.text_size = named.text_size;
    return factors;
}

pub fn spacingOf(density: design.Density) design.Spacing {
    return zui_design.density_factors.get(density).spacing;
}

pub fn preferencesOf(language: design.Design, scheme: zui_design.Scheme, density: design.Density) zui_design.Preferences {
    return preferencesFor(language, scheme, density, .off);
}

/// `scheme` sets the theme side and its end of the contrast dial.
pub fn preferencesFor(language: design.Design, scheme: zui_design.Scheme, density: design.Density, color_adjustment: zui_design.ColorAdjustment) zui_design.Preferences {
    return .{
        .theme = scheme.side(),
        .contrast = scheme.dialed().contrast,
        .factors = factorsAt(language, density),
        .color_adjustment = color_adjustment,
    };
}

/// Every scheme at every density, and with its materials made opaque where
/// the design draws any.
pub fn expectNothingRepaired(language: design.Design) !void {
    const draws_materials = language.materials.chrome != .@"opaque" or language.materials.overlay != .@"opaque";
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        for (std.enums.values(design.Density)) |density| {
            try expectNoRepairsWith(language, preferencesOf(language, scheme, density));
        }
        if (!draws_materials) continue;
        var opaque_preferences = preferencesOf(language, scheme, .comfortable);
        opaque_preferences.transparency = 0;
        try expectNoRepairsWith(language, opaque_preferences);
    }
}

fn expectNoRepairsWith(language: design.Design, preferences: zui_design.Preferences) !void {
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(language, preferences, &tokens);
    if (repairs.isEmpty()) return;
    for (repairs.slice()) |repair| {
        std.debug.print("{s}: {t} {t} on {t}, {t} at contrast {d} and transparency {d}\n", .{ language.name, repair.kind, repair.foreground, repair.background, preferences.theme, preferences.contrast, preferences.transparency });
    }
    for (repairs.passed_over_pins.slice()) |role| std.debug.print("{s}: the pin of {s} is passed over\n", .{ language.name, role });
    return error.TestUnexpectedResult;
}

/// One comptime resolve, since each costs the build about half a second:
/// it runs the same code as `expectNothingRepaired`, whose every repair
/// would fail the build at comptime.
pub fn expectTheSameAtComptime(comptime language: design.Design) !void {
    const preferences = comptime preferencesOf(language, .light, .comfortable);
    const at_comptime = comptime resolved: {
        @setEvalBranchQuota(20_000_000);
        var tokens: Tokens = .{};
        _ = zui_design.resolve(language, preferences, &tokens);
        break :resolved tokens;
    };
    var at_run_time: Tokens = .{};
    _ = zui_design.resolve(language, preferences, &at_run_time);
    try testing.expectEqual(at_comptime.colors, at_run_time.colors);
}

pub fn expectEveryPairMeetsItsTarget(language: design.Design) !void {
    for (std.enums.values(zui_design.ColorAdjustment)) |color_adjustment| {
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            for (std.enums.values(design.Density)) |density| {
                var tokens: Tokens = .{};
                const repairs = zui_design.resolve(language, preferencesFor(language, scheme, density, color_adjustment), &tokens);
                for (repairs.slice()) |repair| {
                    if (repair.kind != .contrast) continue;
                    std.debug.print("{s}: {t} on {t} repaired for contrast in {s} at {t} for {t} color adjustment\n", .{ language.name, repair.foreground, repair.background, scheme.name(), density, color_adjustment });
                    return error.TestUnexpectedResult;
                }
                const colors = tokens.colors.get(.idle);
                for (zui_design.checked_pairs) |pair| {
                    const measured: zui_design.Contrast = .of(colors.get(pair.foreground), colors.get(pair.background));
                    if (!measured.meets(pair.target(scheme.dialed().contrast))) {
                        std.debug.print("{s}: {t} on {t} in {s} at {t} for {t} color adjustment is Lc {d:.1}, {d:.2}:1\n", .{ language.name, pair.foreground, pair.background, scheme.name(), density, color_adjustment, measured.lightness_contrast, measured.ratio });
                        return error.TestUnexpectedResult;
                    }
                }
            }
        }
    }
}

/// Under every color adjustment and scheme, the status fills stay apart in
/// lightness under every simulation, with no cue that is not color.
pub fn expectTheStatusRolesApartForEveryColorAdjustment(language: design.Design) !void {
    const status_roles = [_]design.ColorRole{ .danger, .warning, .success };
    const encoding_tolerance = 0.005;
    for (std.enums.values(zui_design.ColorAdjustment)) |color_adjustment| {
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            var tokens: Tokens = .{};
            const repairs = zui_design.resolve(language, preferencesFor(language, scheme, .comfortable, color_adjustment), &tokens);
            for (repairs.slice()) |repair| try testing.expect(repair.kind != .needs_non_color_cue);
            const colors = tokens.colors.get(.idle);
            for (status_roles, 0..) |first, index| {
                for (status_roles[index + 1 ..]) |second| {
                    const nearest = zui_design.nearestUnderSimulationOfColors(colors.get(first), colors.get(second));
                    if (!nearest.isApart(zui_design.least_lightness_difference - encoding_tolerance)) {
                        std.debug.print("{s}: {t} and {t} are {d:.3} apart under {t} in {s} for {t} color adjustment\n", .{ language.name, first, second, nearest.lightness_difference, nearest.deficiency, scheme.name(), color_adjustment });
                        return error.TestUnexpectedResult;
                    }
                }
            }
        }
    }
}

pub fn hueDistance(first: f32, second: f32) f32 {
    const apart = @abs(first - second);
    return @min(apart, 360 - apart);
}

/// The motion `language`'s tokens carry at its own presets.
pub fn resolvedMotionOf(language: design.Design) design.Motion {
    return zui_design.motionOf(language.motion, language.factors.motion_style, language.factors.motion_target);
}

pub fn tweensOf(motion: design.Motion) [9]zui.motion.TweenOptions {
    return .{ motion.state, motion.press, motion.check, motion.popover_enter, motion.popover_exit, motion.dialog_enter, motion.dialog_exit, motion.toast_exit, motion.disclosure };
}

pub fn springsOf(motion: design.Motion) [4]zui.motion.SpringOptions {
    return .{ motion.toggle, motion.toast_enter, motion.drawer, motion.reorder };
}

/// Each role lies where the default's rules place it from the design's own
/// bases, at the default's lightness and alpha, with nothing repaired.
pub fn expectTheDefaultsRules(language: design.Design) !void {
    var default_on_these_bases = zui_design.default;
    default_on_these_bases.bases = language.bases;
    const opaque_language = withoutMaterials(language);
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        var language_repairs: zui_design.Repairs = .{};
        var default_repairs: zui_design.Repairs = .{};
        const own = zui_design.palettesFor(opaque_language, preferencesOf(language, scheme, .comfortable), &language_repairs).get(.idle);
        const default = zui_design.palettesFor(default_on_these_bases, preferencesOf(default_on_these_bases, scheme, .comfortable), &default_repairs).get(.idle);
        try testing.expectEqual(0, language_repairs.kept_count);
        for (std.enums.values(design.ColorRole)) |role| {
            try testing.expectEqual(default.get(role).color.lightness, own.get(role).color.lightness);
            try testing.expectEqual(default.get(role).alpha, own.get(role).alpha);
        }
    }
}

pub fn expectSeedsConvertedFrom(language: design.Design, sources: Sources) !void {
    try expectSeedOf(sources.accent, language.seeds.accent);
    try expectSeedOf(sources.neutral, language.seeds.neutral.?);
    if (sources.danger) |danger| try expectHueOf(danger, language.seeds.danger_hue.?);
    if (sources.warning) |warning| try expectHueOf(warning, language.seeds.warning_hue.?);
    if (sources.success) |success| try expectHueOf(success, language.seeds.success_hue.?);
}

/// `hue` is within `most_moved` degrees of `hex`'s.
pub fn expectHueMovedFrom(hex: u24, hue: f32, most_moved: f32) !void {
    const converted: zui_color.Oklch = .fromColor(.rgb(hex));
    try testing.expect(@abs(converted.hue_degrees - hue) <= most_moved);
}

fn expectSeedOf(hex: u24, seed: design.Oklch) !void {
    const converted: zui_color.Oklch = .fromColor(.rgb(hex));
    try testing.expectApproxEqAbs(converted.lightness, seed.lightness, 0.0005);
    try testing.expectApproxEqAbs(converted.chroma, seed.chroma, 0.0005);
    if (converted.chroma > 0.001) try expectHueOf(hex, seed.hue);
}

fn expectHueOf(hex: u24, hue: f32) !void {
    const converted: zui_color.Oklch = .fromColor(.rgb(hex));
    try testing.expectApproxEqAbs(converted.hue_degrees, hue, 0.05);
}

/// The system's accent replaces the seed's hue in the accent fill.
pub fn expectTheSystemsAccent(language: design.Design, system_accent: u24) !void {
    const chosen: zui_color.Oklch = .fromColor(.rgb(system_accent));
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        const environment: zui.Environment = .{ .theme = theme, .accent = .rgb(system_accent) };
        var tokens: Tokens = .{};
        _ = zui_design.resolve(language, .from(&environment, .{}), &tokens);
        const accent: zui_color.Oklch = .fromColor(tokens.colors.get(.idle).get(.accent));
        try testing.expectApproxEqAbs(chosen.hue_degrees, accent.hue_degrees, 1);
        try testing.expect(@abs(accent.hue_degrees - language.seeds.accent.hue) > 1);
    }
}

pub fn expectTheDesignsShapesTypeAndMotion(language: design.Design) !void {
    try testing.expectEqual(language.shapes.get(.control), language.factors.corner_radius);
    try testing.expectEqual(null, language.factors.accent);
    try testing.expectEqual(design.Spacing.comfortable, language.factors.spacing);
    try testing.expectEqual(design.TextSize.regular, language.factors.text_size);
    for (std.enums.values(design.Spacing)) |spacing| {
        var factors = language.factors;
        factors.spacing = spacing;
        var tokens: Tokens = .{};
        _ = zui_design.resolve(language, .{ .factors = factors }, &tokens);
        try testing.expectEqual(language.spacing.get(spacing).space, tokens.spacing);
        try testing.expectEqual(language.spacing.get(spacing).control_heights, tokens.control_heights);
        for (std.enums.values(design.ShapeRole)) |role| {
            try testing.expectEqual(zui_design.cornerRadiusIn(language.factors.corner_shape, language.shapes.get(role), spacing), tokens.corner_radii.get(role).top_left);
            try testing.expectEqual(language.factors.corner_shape, tokens.corner_shapes.get(role));
        }
        try testing.expectApproxEqAbs(language.type.body_size, tokens.text_styles.get(.body).size, 0.001);
        try testing.expectApproxEqAbs(language.type.body_size * language.type.ratio, tokens.text_styles.get(.title).size, 0.001);
        try testing.expectEqual(resolvedMotionOf(language), tokens.motion);
    }
}

/// At every spacing step, each pair of tiers the containers pad their two
/// axes by lies within the widest ratio.
pub fn expectBalancedContainerPadding(language: design.Design) !void {
    for (std.enums.values(design.Spacing)) |spacing| {
        const lengths = language.spacing.get(spacing).space;
        for (zui_design.unequal_container_paddings) |pair| {
            const horizontal = lengths.get(pair[0]);
            const vertical = lengths.get(pair[1]);
            if (!zui_design.paddingIsBalanced(horizontal, vertical)) {
                std.debug.print("{s}: at {t} spacing, {t} is {d} and {t} is {d}, over {d}:1\n", .{ language.name, spacing, pair[0], horizontal, pair[1], vertical, zui_design.widest_padding_ratio });
                return error.TestUnexpectedResult;
            }
        }
    }
}

/// Each depth is lighter than the one below it or, where white stops it,
/// as light with the elevation's rim; every emphasis of text meets its target.
pub fn expectTheKinds(language: design.Design) !void {
    const deepest_first = [_]design.Depth{ .sunken, .page, .surface, .raised, .overlay };
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        for (std.enums.values(design.Density)) |density| {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(language, preferencesOf(language, scheme, density), &tokens);
            const light = scheme.side() == .light;
            for (deepest_first[0 .. deepest_first.len - 1], deepest_first[1..]) |deeper, nearer| {
                const deeper_lightness = lightnessOf(tokens.kind(.{ .depth = deeper }).surface);
                const nearer_lightness = lightnessOf(tokens.kind(.{ .depth = nearer }).surface);
                const toward_the_viewer = nearer_lightness - deeper_lightness;
                if (toward_the_viewer > 0) continue;
                const stopped_at_white = light and toward_the_viewer == 0 and nearer_lightness > 0.99 and tokens.elevations.get(.raised).rim != null;
                if (!stopped_at_white) {
                    std.debug.print("{s}: {t} is not a step from {t} in {s}\n", .{ language.name, nearer, deeper, scheme.name() });
                    return error.TestUnexpectedResult;
                }
            }
            const target = zui_design.tierOf(.on_surface).?.target(scheme.dialed().contrast);
            for (design.SurfaceKind.all) |kind| {
                const colors = tokens.kind(kind);
                for (std.enums.values(design.Emphasis)) |emphasis| {
                    const measured: zui_design.Contrast = .of(colors.text.get(emphasis), colors.surface);
                    if (!measured.meets(target)) {
                        std.debug.print("{s}: {t} text on {any} in {s} is Lc {d:.1}, {d:.2}:1\n", .{ language.name, emphasis, kind, scheme.name(), measured.lightness_contrast, measured.ratio });
                        return error.TestUnexpectedResult;
                    }
                }
            }
        }
    }
}

fn lightnessOf(color: zui.Color) f32 {
    return zui_color.Oklch.fromColor(color).lightness;
}

/// Every check but the comptime resolve, which each design's test calls
/// itself so a failure names it.
pub fn expectAll(language: design.Design, sources: Sources, system_accent: u24) !void {
    try expectEveryPairMeetsItsTarget(language);
    try expectTheStatusRolesApartForEveryColorAdjustment(language);
    try expectTheDefaultsRules(language);
    try expectSeedsConvertedFrom(language, sources);
    try expectTheSystemsAccent(language, system_accent);
    try expectTheDesignsShapesTypeAndMotion(language);
    try expectTheKinds(language);
}

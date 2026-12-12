const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");
const color_adjustment = @import("color_adjustment.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const Tokens = design.Tokens(Ui, void);
const ExtendedUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Color = zui.ExtendedColor });
const ExtendedTokens = design.Tokens(ExtendedUi, void);

const twelve_hues = [_]f32{ 0, 30, 60, 90, 120, 150, 180, 210, 240, 270, 300, 330 };
/// Below the status band, within it, and above it.
const three_chromas = [_]f32{ 0.05, 0.13, 0.22 };
const dial_positions = [_]f32{ 0, 0.25, 0.5, 0.75, 1 };
const every_theme = std.enums.values(zui.Environment.Theme);
const every_color_adjustment = std.enums.values(zui_design.ColorAdjustment);

fn accentAlone(hue: f32, chroma: f32) design.Design {
    return .{ .name = "accent alone", .seeds = .{ .accent = .{ .lightness = 0.6, .chroma = chroma, .hue = hue } } };
}

/// Nothing repaired, but for the status fills held further apart where the
/// user chose a color adjustment that asks it, as it does of every design.
fn expectNothingRepaired(repairs: *const zui_design.Repairs, about: design.Design, preferences: zui_design.Preferences) !void {
    const separation_asked = color_adjustment.leastStatusDifferenceFor(preferences.color_adjustment) > zui_design.least_lightness_difference;
    for (repairs.slice()) |repair| {
        if (separation_asked and repair.kind == .color_adjustment) continue;
        const accent = about.seeds.accent;
        std.debug.print("accent C {d} h {d}, {t} at contrast {d} adjusted {t}: {t} {t} on {t}\n", .{ accent.chroma, accent.hue, preferences.theme, preferences.contrast, preferences.color_adjustment, repair.kind, repair.foreground, repair.background });
        return error.TestUnexpectedResult;
    }
}

test "a design of an accent alone, at twelve hues and three chromas, resolves with nothing repaired in every scheme and under every color adjustment" {
    for (twelve_hues) |hue| {
        for (three_chromas) |chroma| {
            const accent_alone = accentAlone(hue, chroma);
            for (every_theme) |theme| {
                for ([_]f32{ 0, 1 }) |contrast_dial| {
                    for (every_color_adjustment) |adjustment| {
                        const preferences: zui_design.Preferences = .{ .theme = theme, .contrast = contrast_dial, .color_adjustment = adjustment };
                        var tokens: Tokens = .{};
                        const repairs = zui_design.resolve(accent_alone, preferences, &tokens);
                        try expectNothingRepaired(&repairs, accent_alone, preferences);
                    }
                }
            }
        }
    }
}

fn expectResolvesAtComptime(comptime hue: f32) void {
    comptime {
        @setEvalBranchQuota(100_000_000);
        for (three_chromas) |chroma| {
            for (every_theme) |theme| {
                for ([_]f32{ 0, 1 }) |contrast_dial| {
                    var tokens: Tokens = .{};
                    _ = zui_design.resolve(accentAlone(hue, chroma), .{ .theme = theme, .contrast = contrast_dial }, &tokens);
                }
            }
        }
    }
}

// A comptime resolve costs the build about a third of a second, so the
// other hues are left to the run-time test above, which fails on every
// repair a comptime resolve would fail on.
test "a design of an accent alone, at three hues and three chromas, resolves at comptime in every scheme" {
    inline for ([_]f32{ 30, 150, 270 }) |hue| expectResolvesAtComptime(hue);
}

test "a neutral left out is the accent's hue at a twentieth of its chroma, and the pages and their neutral roles take it" {
    const accent_alone = accentAlone(30, 0.2);
    const neutral = zui_design.neutralOf(accent_alone.seeds);
    try testing.expectEqual(@as(f32, 30), neutral.hue);
    try testing.expectApproxEqAbs(@as(f32, 0.01), neutral.chroma, 0.0001);
    for (every_theme) |theme| {
        const page = zui_design.pageOf(accent_alone, theme);
        try testing.expectEqual(neutral.hue, page.hue);
        try testing.expectEqual(neutral.chroma, page.chroma);
        var repairs: zui_design.Repairs = .{};
        const idle = zui_design.palettesFor(accent_alone, .{ .theme = theme }, &repairs).get(.idle);
        for ([_]design.ColorRole{ .background, .surface_sunken, .outline, .on_surface_muted }) |role| {
            try testing.expectEqual(neutral.hue, idle.get(role).color.hue);
            try testing.expect(idle.get(role).color.chroma > 0);
        }
    }
}

test "a design that gives its neutral keeps it" {
    const given: design.Oklch = .{ .lightness = 0.5, .chroma = 0.004, .hue = 90 };
    var with_neutral = accentAlone(30, 0.2);
    with_neutral.seeds.neutral = given;
    try testing.expectEqual(given, zui_design.neutralOf(with_neutral.seeds));
    try testing.expectEqual(given.hue, zui_design.pageOf(with_neutral, .light).hue);
}

/// The contrast of a step between two depths, the logarithm of their WCAG
/// 2 ratio, so two steps of one ratio are equal.
fn stepContrast(lower: [3]f32, higher: [3]f32) f32 {
    return @log((luminanceOf(higher) + 0.05) / (luminanceOf(lower) + 0.05));
}

fn luminanceOf(linear: [3]f32) f32 {
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2];
}

fn linearOf(color: zui.ExtendedColor) [3]f32 {
    return .{ color.r, color.g, color.b };
}

/// Each distinct depth from `surface_sunken` up stands one step from the
/// next, and every step is within a tenth of every other; a depth held at
/// black or white is left out, since a depth that would pass them stops
/// there.
fn expectEvenDepthSteps(tokens: *const ExtendedTokens, side: zui.Environment.Theme, about: []const u8) !void {
    const idle = tokens.colors.get(.idle);
    const ladder: []const design.ColorRole = switch (side) {
        .light => &.{ .surface_sunken, .background, .surface },
        .dark => &.{ .surface_sunken, .background, .surface, .surface_raised, .surface_overlay },
    };
    var steps: [4]f32 = undefined;
    var step_count: usize = 0;
    for (ladder[0 .. ladder.len - 1], ladder[1..]) |lower_role, higher_role| {
        const lower = linearOf(idle.get(lower_role));
        const higher = linearOf(idle.get(higher_role));
        if (isHeldAtAnEnd(lower) or isHeldAtAnEnd(higher)) continue;
        steps[step_count] = stepContrast(lower, higher);
        step_count += 1;
    }
    for (steps[0..step_count]) |step| {
        for (steps[0..step_count]) |other| {
            if (@abs(step - other) > 0.1 * @max(step, other)) {
                std.debug.print("{s}: depth steps {any}\n", .{ about, steps[0..step_count] });
                return error.TestUnexpectedResult;
            }
        }
    }
}

fn isHeldAtAnEnd(linear: [3]f32) bool {
    const luminance = luminanceOf(linear);
    return luminance <= 0.0001 or luminance >= 0.9999;
}

test "the depths of a page derived from the accent stand equal steps apart in contrast, in light and in dark, at every position of the dial" {
    for (twelve_hues) |hue| {
        for (three_chromas) |chroma| {
            for (every_theme) |theme| {
                for (dial_positions) |contrast_dial| {
                    var tokens: ExtendedTokens = .{};
                    _ = zui_design.resolve(accentAlone(hue, chroma), .{ .theme = theme, .contrast = contrast_dial }, &tokens);
                    try expectEvenDepthSteps(&tokens, theme, "a derived page");
                }
            }
        }
    }
}

test "the depths of a chosen page stand equal steps apart in contrast, from black to white, at every position of the dial" {
    for (0..21) |step| {
        const lightness = @as(f32, @floatFromInt(step)) * 0.05;
        for ([_]f32{ 60, 250 }) |hue| {
            const chosen = (palette.Shade{ .color = .{ .lightness = lightness, .chroma = 0.02, .hue = hue } }).encoded(zui.Color);
            for (dial_positions) |contrast_dial| {
                var tokens: ExtendedTokens = .{};
                _ = zui_design.resolve(zui_design.default, .{ .page = chosen, .contrast = contrast_dial }, &tokens);
                try expectEvenDepthSteps(&tokens, zui_design.themeOfPage(chosen), "a chosen page");
            }
        }
    }
}

test "a design of an accent alone carries less chroma toward white and black, and never more than sRGB holds" {
    const accent_alone = accentAlone(150, 0.22);
    var repairs: zui_design.Repairs = .{};
    const idle = zui_design.palettesFor(accent_alone, .{ .theme = .light }, &repairs).get(.idle);
    const fill = idle.get(.accent).color;
    const container = idle.get(.accent_container).color;
    try testing.expect(container.lightness > fill.lightness);
    try testing.expect(container.chroma < fill.chroma);
    for (std.enums.values(design.ColorRole)) |role| {
        const color = idle.get(role).color;
        try testing.expect(color.chroma <= oklab.mostChromaInSrgb(color.lightness, color.hue) + 0.0001);
    }
    try testing.expectEqual(@as(f32, 0), idle.get(.on_accent).color.chroma);
}

test "the status ramps' chroma is the accent seed's, held between 0.10 and 0.16, and a chosen accent changes none" {
    try testing.expectEqual(@as(f32, 0.10), zui_design.statusChromaBeside(0.03));
    try testing.expectEqual(@as(f32, 0.13), zui_design.statusChromaBeside(0.13));
    try testing.expectEqual(@as(f32, 0.16), zui_design.statusChromaBeside(0.25));
    const quiet = accentAlone(250, 0.12);
    const page: design.Oklch = .{ .lightness = 0.979, .chroma = 0, .hue = 0 };
    for ([_]?zui.Color{ null, .rgb(0xff0080) }) |chosen_accent| {
        const ramps = palette.rampSeeds(quiet.seeds, page, chosen_accent);
        for ([_]palette.Ramp{ .danger, .warning, .success }) |ramp| try testing.expectEqual(@as(f32, 0.12), ramps.get(ramp).chroma);
    }
}

test "the status roles stay apart under every simulated color vision at every chroma of the band, in every scheme and under every color adjustment" {
    const band = [_]f32{ 0.10, 0.11, 0.12, 0.13, 0.14, 0.15, 0.16 };
    for (band) |chroma| {
        for (twelve_hues) |hue| {
            var seeded = accentAlone(hue, chroma);
            for ([_]?design.Oklch{ null, .{ .lightness = 0.5, .chroma = 0.01, .hue = hue } }) |neutral| {
                seeded.seeds.neutral = neutral;
                for (every_theme) |theme| {
                    for ([_]f32{ 0, 1 }) |contrast_dial| {
                        for (every_color_adjustment) |adjustment| {
                            var tokens: Tokens = .{};
                            const repairs = zui_design.resolve(seeded, .{ .theme = theme, .contrast = contrast_dial, .color_adjustment = adjustment }, &tokens);
                            for (repairs.slice()) |repair| try testing.expect(repair.kind != .needs_non_color_cue);
                            const idle = tokens.colors.get(.idle);
                            const least = color_adjustment.leastStatusDifferenceFor(adjustment);
                            for (color_adjustment.status_roles, 0..) |first, index| {
                                for (color_adjustment.status_roles[index + 1 ..]) |second| {
                                    const nearest = zui_design.nearestUnderSimulationOfColors(idle.get(first), idle.get(second));
                                    if (!nearest.isApart(least)) {
                                        std.debug.print("C {d} h {d} {t} {d} {t}: {t} and {t} {d:.3} under {t}\n", .{ chroma, hue, theme, contrast_dial, adjustment, first, second, nearest.lightness_difference, nearest.deficiency });
                                        return error.TestUnexpectedResult;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

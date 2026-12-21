const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");
const kinds = @import("kinds.zig");
const oklab = @import("oklab.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const Tokens = design.Tokens(Ui, void);

const every_scheme = std.enums.values(zui_design.Scheme);

fn preferencesOf(scheme: zui_design.Scheme) zui_design.Preferences {
    return .{
        .theme = scheme.side(),
        .contrast = zui_design.contrastDialOf(scheme.environmentContrast()),
    };
}

fn resolvedIn(scheme: zui_design.Scheme) Tokens {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, preferencesOf(scheme), &tokens);
    return tokens;
}

fn lightnessOf(color: zui.Color) f32 {
    return oklab.oklchOfColor(color).lightness;
}

test "every kind is numbered once, the depths first" {
    for (design.SurfaceKind.all, 0..) |kind, index| try testing.expectEqual(index, kind.index());
    try testing.expectEqual(5 + 13 * 4, design.SurfaceKind.count);
    try testing.expectEqual(design.SurfaceKind{ .depth = .page }, design.SurfaceKind.all[1]);
    const teal_subtle: design.SurfaceKind = .{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } };
    try testing.expectEqual(teal_subtle, design.SurfaceKind.all[teal_subtle.index()]);
}

test "a kind a role names takes that role's color, and the text of each emphasis on a depth is the roles' text" {
    for (every_scheme) |scheme| {
        const tokens = resolvedIn(scheme);
        const idle = tokens.colors.get(.idle);
        for (design.SurfaceKind.all) |kind| {
            const role = kinds.roleOf(kind) orelse continue;
            const colors = tokens.kind(kind);
            try testing.expectEqual(idle.get(role), colors.surface);
            if (kind == .depth) {
                try testing.expectEqual(idle.get(.on_surface), colors.text.get(.regular));
                try testing.expectEqual(idle.get(.on_surface_muted), colors.text.get(.muted));
                try testing.expectEqual(idle.get(.on_surface_accent), colors.text.get(.accent));
            } else if (kind.tinted.tint != .neutral or kind.tinted.strength != .faint) {
                try testing.expectEqual(idle.get(zui_design.partnerOf(role)), colors.text.get(.regular));
            }
        }
        const teal = tokens.categories.get(.teal);
        const teal_subtle = tokens.kind(.{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } });
        try testing.expectEqual(teal.container, teal_subtle.surface);
        try testing.expectEqual(teal.on_container, teal_subtle.text.get(.regular));
    }
}

test "the text of each emphasis meets its target on every kind, in every scheme" {
    for (every_scheme) |scheme| {
        const tokens = resolvedIn(scheme);
        const target = zui_design.tierOf(.on_surface).?.target(zui_design.contrastDialOf(scheme.environmentContrast()));
        for (design.SurfaceKind.all) |kind| {
            const colors = tokens.kind(kind);
            for (std.enums.values(design.Emphasis)) |emphasis| {
                const measured: zui_design.Contrast = .of(colors.text.get(emphasis), colors.surface);
                if (!measured.meets(target)) {
                    std.debug.print("{t} text on {any} in {s}: Lc {d:.1}, {d:.2}:1\n", .{ emphasis, kind, scheme.name(), measured.lightness_contrast, measured.ratio });
                    return error.TestUnexpectedResult;
                }
            }
        }
    }
}

test "chrome is the page's color, and alternate rows lie between surface and its text, near surface" {
    for (every_scheme) |scheme| {
        const tokens = resolvedIn(scheme);
        const idle = tokens.colors.get(.idle);
        try testing.expectEqual(idle.get(.background), idle.get(.surface_chrome));
        const surface = lightnessOf(idle.get(.surface));
        const alternate = lightnessOf(idle.get(.surface_alternate));
        const text = lightnessOf(idle.get(.on_surface));
        const toward_text = (text - surface) * (alternate - surface);
        try testing.expect(toward_text > 0);
        try testing.expect(@abs(alternate - surface) < 0.06);
        try testing.expect(@abs(alternate - surface) > 0.008);
    }
}

fn alternateRowsRatioIn(scheme: zui_design.Scheme) f32 {
    const idle = resolvedIn(scheme).colors.get(.idle);
    return zui_design.Contrast.of(idle.get(.surface_alternate), idle.get(.surface)).ratio;
}

test "alternate rows stand at least as far from surface at high contrast as at normal, where black would hide a small step" {
    try testing.expect(alternateRowsRatioIn(.light_high_contrast) >= alternateRowsRatioIn(.light));
    try testing.expect(alternateRowsRatioIn(.dark_high_contrast) >= alternateRowsRatioIn(.dark));
}

test "an application's part reads a kind no role names, tinted by its category" {
    const tokens = resolvedIn(.light);
    const teal_strong = tokens.kind(.{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .strong } });
    const teal_faint = tokens.kind(.{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .faint } });
    try testing.expect(lightnessOf(teal_strong.surface) < lightnessOf(teal_faint.surface));
    const hue = oklab.oklchOfColor(teal_strong.surface).hue;
    try testing.expectApproxEqAbs(design.Design.default_categories.get(.teal).hue, hue, 3);
}

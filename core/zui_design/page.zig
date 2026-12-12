const std = @import("std");
const zui = @import("zui");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const repairs_file = @import("repairs.zig");

const ColorRole = zui.design.ColorRole;
const Oklch = zui.design.Oklch;
const Theme = zui.Environment.Theme;

pub fn sideOf(page_lightness: f32) Theme {
    return if (page_lightness >= palette.turn_lightness) .light else .dark;
}

pub const Placing = struct {
    contrast: f32,
    depth_spacing: palette.DepthSpacing = .offsets,
    role_chroma: palette.RoleChroma = .shares,
};

pub const PlacedPage = struct {
    page: Oklch,
    scheme: palette.DialedScheme,
    /// `page`'s lightness once the contrast dial moves it.
    lightness: f32,

    pub fn of(page: Oklch, placing: Placing) PlacedPage {
        const scheme: palette.DialedScheme = .{
            .side = sideOf(page.lightness),
            .contrast = placing.contrast,
            .depth_spacing = placing.depth_spacing,
            .role_chroma = placing.role_chroma,
        };
        return .{ .page = page, .scheme = scheme, .lightness = palette.pageLightnessIn(page.lightness, scheme) };
    }
};

/// Places `chosen` by its own side's rules, depths `.even_contrast` apart.
/// When no lightness of `on_surface` passes on one of its surfaces, the
/// page moves away from the text, within its side, to the nearest lightness
/// where all pass, recorded as a `.page` repair.
pub fn placeChosen(chosen: zui.Color, placing: Placing, repairs: *repairs_file.Repairs) PlacedPage {
    var evenly = placing;
    evenly.depth_spacing = .even_contrast;
    const contrast_dial = placing.contrast;
    const page = oklab.oklchOfColor(chosen);
    const placed: PlacedPage = .of(page, evenly);
    const check: TextOnSurfaces = .of(page, placed.scheme);
    const short = check.firstShortAt(page.lightness) orelse return placed;
    const repaired_lightness = check.nearestPassingLightness(page.lightness);
    repairs.record(.{
        .kind = .page,
        .foreground = .on_surface,
        .background = short.surface,
        .scheme = placed.scheme.nearerEnd(),
        .contrast = contrast_dial,
        .target = check.target,
        .before = short.measured,
        .background_moved = .{ .from = page.lightness, .to = repaired_lightness },
    });
    var repaired = page;
    repaired.lightness = repaired_lightness;
    return .of(repaired, evenly);
}

/// Black text on a light page, white on a dark one, measured on every
/// surface `on_surface` is checked on.
const TextOnSurfaces = struct {
    page: Oklch,
    scheme: palette.DialedScheme,
    text: Oklch,
    target: contrast.Target,

    const Short = struct { surface: ColorRole, measured: contrast.Contrast };

    fn of(page: Oklch, scheme: palette.DialedScheme) TextOnSurfaces {
        const text_lightness = textEndOf(scheme.side);
        return .{
            .page = page,
            .scheme = scheme,
            .text = .{ .lightness = text_lightness, .chroma = scheme.chromaOf(scheme.ruleOf(.on_surface), page, text_lightness), .hue = page.hue },
            .target = contrast.tierOf(.on_surface).?.target(scheme.contrast),
        };
    }

    fn textEndOf(side: Theme) f32 {
        return switch (side) {
            .light => 0,
            .dark => 1,
        };
    }

    fn firstShortAt(self: TextOnSurfaces, page_lightness: f32) ?Short {
        const placed_page_lightness = palette.pageLightnessIn(page_lightness, self.scheme);
        for (contrast.checked_pairs) |pair| {
            if (pair.foreground != .on_surface) continue;
            const surface = self.scheme.placedOn(self.scheme.ruleOf(pair.background), self.page, placed_page_lightness);
            const measured: contrast.Contrast = .ofShades(self.text, surface);
            if (!measured.meets(self.target)) return .{ .surface = pair.background, .measured = measured };
        }
        return null;
    }

    fn nearestPassingLightness(self: TextOnSurfaces, failing_lightness: f32) f32 {
        const farthest = 1 - self.text.lightness;
        if (self.firstShortAt(farthest) != null) return farthest;
        var failing = failing_lightness;
        var passing = farthest;
        for (0..contrast.lightness_search_steps) |_| {
            const middle = (failing + passing) / 2;
            if (self.firstShortAt(middle) == null) passing = middle else failing = middle;
        }
        return passing;
    }
};

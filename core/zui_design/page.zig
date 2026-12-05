const std = @import("std");
const zui = @import("zui");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const repairs_file = @import("repairs.zig");

const ColorRole = zui.design.ColorRole;
const Oklch = zui.design.Oklch;
const Theme = zui.Environment.Theme;

/// The side of the turn a page of `page_lightness` is drawn by: light's
/// rules at the turn or above, dark's below.
pub fn sideOf(page_lightness: f32) Theme {
    return if (page_lightness >= palette.turn_lightness) .light else .dark;
}

/// The page a palette is placed from, its side of the turn at the contrast
/// dial's position, and its lightness once that contrast moves it.
pub const PlacedPage = struct {
    page: Oklch,
    scheme: palette.DialedScheme,
    lightness: f32,

    /// `page` on its own side of the turn at `contrast_dial`, already held
    /// between 0 and 1.
    pub fn of(page: Oklch, contrast_dial: f32) PlacedPage {
        const scheme: palette.DialedScheme = .{ .side = sideOf(page.lightness), .contrast = contrast_dial };
        return .{ .page = page, .scheme = scheme, .lightness = palette.pageLightnessIn(page.lightness, scheme) };
    }
};

/// A page the user chose, placed at `contrast_dial` by the rules of its own
/// side of the turn. Where the text on one of the surfaces it gives meets
/// its target at no lightness, the page moves away from that text, keeping
/// its side, to the nearest lightness where every such surface can carry
/// it, and the move is recorded in `repairs` as a `.page` repair.
pub fn placeChosen(chosen: zui.Color, contrast_dial: f32, repairs: *repairs_file.Repairs) PlacedPage {
    const page = oklab.oklchOfColor(chosen);
    const placed: PlacedPage = .of(page, contrast_dial);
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
    return .of(repaired, contrast_dial);
}

/// The text at the end of its side, black on a light page and white on a
/// dark one, measured on every surface `on_surface` is checked on, each
/// placed from a page of a given lightness.
const TextOnSurfaces = struct {
    page: Oklch,
    scheme: palette.DialedScheme,
    text: Oklch,
    target: contrast.Target,

    const Short = struct { surface: ColorRole, measured: contrast.Contrast };

    fn of(page: Oklch, scheme: palette.DialedScheme) TextOnSurfaces {
        const text_rule = scheme.ruleOf(.on_surface);
        return .{
            .page = page,
            .scheme = scheme,
            .text = .{ .lightness = textEndOf(scheme.side), .chroma = page.chroma * text_rule.chroma_share, .hue = page.hue },
            .target = contrast.tierOf(.on_surface).?.target(scheme.contrast),
        };
    }

    fn textEndOf(side: Theme) f32 {
        return switch (side) {
            .light => 0,
            .dark => 1,
        };
    }

    /// The first surface whose text falls short when the page is at
    /// `page_lightness`, or null when the text meets its target on all.
    fn firstShortAt(self: TextOnSurfaces, page_lightness: f32) ?Short {
        const placed_page_lightness = palette.pageLightnessIn(page_lightness, self.scheme);
        for (contrast.checked_pairs) |pair| {
            if (pair.foreground != .on_surface) continue;
            const rule = self.scheme.ruleOf(pair.background);
            const surface: Oklch = .{
                .lightness = palette.lightnessOf(rule, placed_page_lightness, self.scheme),
                .chroma = self.page.chroma * rule.chroma_share,
                .hue = self.page.hue,
            };
            const measured: contrast.Contrast = .ofShades(self.text, surface);
            if (!measured.meets(self.target)) return .{ .surface = pair.background, .measured = measured };
        }
        return null;
    }

    /// The lightness nearest `failing_lightness`, away from the text, at
    /// which no surface falls short; the end of the page's side when even
    /// that falls short.
    fn nearestPassingLightness(self: TextOnSurfaces, failing_lightness: f32) f32 {
        const farthest = 1 - self.text.lightness;
        if (self.firstShortAt(farthest) != null) return farthest;
        var failing = failing_lightness;
        var passing = farthest;
        for (0..lightness_search_steps) |_| {
            const middle = (failing + passing) / 2;
            if (self.firstShortAt(middle) == null) passing = middle else failing = middle;
        }
        return passing;
    }
};

/// A search halves the lightness between failing and passing this many
/// times, to within 1/16384 of the distance it covers.
const lightness_search_steps = 14;

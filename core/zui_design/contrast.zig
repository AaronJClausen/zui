const std = @import("std");
const zui = @import("zui");
const zui_color = @import("zui_color");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");
const repairs_file = @import("repairs.zig");
const pins = @import("pins.zig");
const materials = @import("materials.zig");

const ColorRole = zui.design.ColorRole;
const Oklch = zui.design.Oklch;
const Repairs = repairs_file.Repairs;

pub const Contrast = struct {
    /// APCA's lightness contrast, Lc: positive for dark text on a lighter
    /// background, negative for light text on a darker one.
    lightness_contrast: f32,
    /// WCAG 2's contrast ratio, from 1 to 21.
    ratio: f32,

    /// Both measures of `text` on `background`, their alpha ignored.
    pub fn of(text: zui.Color, background: zui.Color) Contrast {
        return .{ .lightness_contrast = apcaLightnessContrast(text, background), .ratio = wcagRatio(text, background) };
    }

    /// Of two OKLCH colors, each gamut-mapped and encoded as it is drawn.
    pub fn ofShades(text: Oklch, background: Oklch) Contrast {
        return .of(encoded(text), encoded(background));
    }

    pub fn meets(self: Contrast, target: Target) bool {
        return @abs(self.lightness_contrast) >= target.lightness_contrast and self.ratio >= target.ratio;
    }
};

pub const Target = struct {
    lightness_contrast: f32,
    ratio: f32,
};

pub const Tier = enum {
    /// Text at body size and smaller.
    text,
    /// Text at `title` size and larger.
    large_text,
    /// Icons, outlines that show a state, and the focus ring.
    non_text,

    /// Normal contrast's target at 0, high contrast's at 1, in proportion
    /// between.
    pub fn target(self: Tier, contrast_dial: f32) Target {
        const at_normal = self.targetAtEnd(.normal);
        const at_high = self.targetAtEnd(.high);
        return .{
            .lightness_contrast = palette.proportionally(at_normal.lightness_contrast, at_high.lightness_contrast, contrast_dial),
            .ratio = palette.proportionally(at_normal.ratio, at_high.ratio, contrast_dial),
        };
    }

    pub fn targetAtEnd(self: Tier, end: zui.Environment.Contrast) Target {
        return switch (self) {
            .text => switch (end) {
                .normal => .{ .lightness_contrast = 75, .ratio = 4.5 },
                .high => .{ .lightness_contrast = 90, .ratio = 7 },
            },
            .large_text => switch (end) {
                .normal => .{ .lightness_contrast = 60, .ratio = 3 },
                .high => .{ .lightness_contrast = 75, .ratio = 4.5 },
            },
            .non_text => switch (end) {
                .normal => .{ .lightness_contrast = 45, .ratio = 3 },
                .high => .{ .lightness_contrast = 60, .ratio = 4.5 },
            },
        };
    }
};

pub fn tierOf(role: ColorRole) ?Tier {
    return switch (role) {
        .on_surface,
        .on_surface_muted,
        .on_surface_inverse,
        .on_surface_accent,
        .on_accent,
        .on_accent_container,
        .on_secondary_container,
        .on_danger,
        .on_danger_container,
        .on_warning,
        .on_warning_container,
        .on_success,
        .on_success_container,
        .on_selection,
        => .text,
        .outline, .focus => .non_text,
        .background,
        .surface,
        .surface_raised,
        .surface_sunken,
        .surface_overlay,
        .surface_inverse,
        .surface_chrome,
        .surface_alternate,
        .accent,
        .accent_container,
        .secondary_container,
        .danger,
        .danger_container,
        .warning,
        .warning_container,
        .success,
        .success_container,
        .selection,
        .outline_muted,
        .scrim,
        .shadow,
        .rim,
        => null,
    };
}

pub const Pair = struct {
    foreground: ColorRole,
    background: ColorRole,

    pub fn target(self: Pair, contrast_dial: f32) Target {
        return tierOf(self.foreground).?.target(contrast_dial);
    }
};

pub const checked_pairs: []const Pair = &checkedPairs();

fn checkedPairs() [checkedPairCount()]Pair {
    var pairs: [checkedPairCount()]Pair = undefined;
    var count: usize = 0;
    for (std.enums.values(ColorRole)) |role| {
        if (pairOf(role)) |pair| {
            pairs[count] = pair;
            count += 1;
        }
    }
    return pairs;
}

fn checkedPairCount() usize {
    var count: usize = 0;
    for (std.enums.values(ColorRole)) |role| count += @intFromBool(pairOf(role) != null);
    return count;
}

/// A background is listed by its foreground, unless that foreground's own
/// partner is another background.
fn pairOf(role: ColorRole) ?Pair {
    const partner = palette.partnerOf(role);
    if (tierOf(role) != null) return .{ .foreground = role, .background = partner };
    if (tierOf(partner) != null and palette.partnerOf(partner) != role) return .{ .foreground = partner, .background = role };
    return null;
}

/// Moves each checked pair of `shades` as `moveUntilMet` does until it
/// meets its target, recording each move in `repairs`.
///
/// A pinned color never moves, and a pair with an `.unchecked` pin is
/// skipped. Pairs with a pinned foreground are solved first, so other text
/// on their background is solved against where it lands. A pair still
/// short of its target is recorded as `.pinned`.
pub fn solve(shades: *palette.Palette, scheme: palette.DialedScheme, pinned: *const pins.PinnedRoles, repairs: *Repairs) void {
    if (pinned.any) for (checked_pairs) |pair| {
        if (pinned.get(pair.foreground) != .free and pinned.get(pair.background) == .free) solvePair(shades, pair, scheme, pinned, repairs);
    };
    for (checked_pairs) |pair| {
        if (pinned.get(pair.foreground) == .free or pinned.get(pair.background) != .free) solvePair(shades, pair, scheme, pinned, repairs);
    }
}

fn solvePair(shades: *palette.Palette, pair: Pair, scheme: palette.DialedScheme, pinned: *const pins.PinnedRoles, repairs: *Repairs) void {
    const foreground_pinning = pinned.get(pair.foreground);
    const background_pinning = pinned.get(pair.background);
    if (foreground_pinning == .unchecked or background_pinning == .unchecked) return;
    const target = pair.target(scheme.contrast);
    const foreground = shades.getPtr(pair.foreground);
    const background = shades.getPtr(pair.background);
    const before: Contrast = .ofShades(foreground.color, background.color);
    if (before.meets(target)) return;
    var repair: repairs_file.Repair = .{
        .foreground = pair.foreground,
        .background = pair.background,
        .scheme = scheme.nearerEnd(),
        .contrast = scheme.contrast,
        .target = target,
        .before = before,
        .foreground_pinned = foreground_pinning != .free,
        .background_pinned = background_pinning != .free,
    };
    if (foreground_pinning == .free and background_pinning == .free) {
        const moves = moveUntilMet(&foreground.color, &background.color, target);
        repair.foreground_moved = moves.foreground;
        repair.background_moved = moves.background;
    } else if (foreground_pinning == .free) {
        repair.foreground_moved = moveAlone(&foreground.color, background.color, .foreground, target, &repair.kind);
    } else if (background_pinning == .free) {
        repair.background_moved = moveAlone(&background.color, foreground.color, .background, target, &repair.kind);
    } else {
        repair.kind = .pinned;
    }
    repairs.record(repair);
}

/// Moves `moving` to the nearest lightness that meets `target` against
/// `pinned`; when none does, to white or black away from it, and sets
/// `kind` to `.pinned`.
pub fn moveAlone(moving: *Oklch, pinned: Oklch, side: Side, target: Target, kind: *repairs_file.Repair.Kind) repairs_file.LightnessMove {
    const from = moving.lightness;
    const foreground, const background = switch (side) {
        .foreground => .{ moving.*, pinned },
        .background => .{ pinned, moving.* },
    };
    moving.lightness = passingLightness(foreground, background, side, target) orelse lightness: {
        kind.* = .pinned;
        break :lightness farthestLightness(moving.*, pinned);
    };
    return .{ .from = from, .to = moving.lightness };
}

pub const Moves = struct {
    foreground: repairs_file.LightnessMove,
    /// Null when the foreground passed alone.
    background: ?repairs_file.LightnessMove = null,
};

/// Moves `foreground` in lightness until the pair meets `target`; when
/// none passes, it goes to white or black and `background` moves too.
pub fn moveUntilMet(foreground: *Oklch, background: *Oklch, target: Target) Moves {
    const foreground_from = foreground.lightness;
    var background_moved: ?repairs_file.LightnessMove = null;
    if (passingLightness(foreground.*, background.*, .foreground, target)) |lightness| {
        foreground.lightness = lightness;
    } else {
        foreground.lightness = farthestLightness(foreground.*, background.*);
        const background_from = background.lightness;
        background.lightness = passingLightness(foreground.*, background.*, .background, target) orelse farthestLightness(background.*, foreground.*);
        background_moved = .{ .from = background_from, .to = background.lightness };
    }
    return .{ .foreground = .{ .from = foreground_from, .to = foreground.lightness }, .background = background_moved };
}

/// Each layered role's share of the state layers, the most at which its
/// pairs still meet their targets when pressed. Below
/// `least_visible_layer_share`, the role moves away from its partner
/// instead, when that passes. A `translucent` role is measured over its
/// weakest backdrop.
pub fn layerShares(idle: palette.Palette, scheme: palette.DialedScheme, translucent: materials.TranslucentRoles, beneath: materials.BeneathMaterials) palette.LayerShares {
    var idle_encoded: std.EnumArray(ColorRole, zui.Color) = undefined;
    for (std.enums.values(ColorRole)) |role| idle_encoded.set(role, encoded(idle.get(role).color));
    var shares: palette.LayerShares = .initFill(1);
    for (std.enums.values(ColorRole)) |role| {
        if (!palette.isLayered(role)) continue;
        const layer: LayerCheck = .{ .idle = &idle, .idle_encoded = &idle_encoded, .role = role, .contrast_dial = scheme.contrast, .beneath = if (translucent.contains(role)) beneath.get(role) else null };
        if (layer.passesAt(1)) continue;
        var failing: f32 = 1;
        var passing: f32 = 0;
        for (0..layer_share_search_steps) |_| {
            const middle = (failing + passing) / 2;
            if (layer.passesAt(middle)) passing = middle else failing = middle;
        }
        shares.set(role, if (passing < least_visible_layer_share and layer.passesAt(-1)) -1 else passing);
    }
    return shares;
}

/// `fill`'s share of the state layers under `text`, as `layerShares`
/// finds a role's.
pub fn layerShareOf(fill: palette.Shade, text: Oklch, target: Target) f32 {
    const pair: PairLayerCheck = .{ .fill = fill, .text = encoded(text), .toward = text, .target = target };
    if (pair.passesAt(1)) return 1;
    var failing: f32 = 1;
    var passing: f32 = 0;
    for (0..layer_share_search_steps) |_| {
        const middle = (failing + passing) / 2;
        if (pair.passesAt(middle)) passing = middle else failing = middle;
    }
    return if (passing < least_visible_layer_share and pair.passesAt(-1)) -1 else passing;
}

const PairLayerCheck = struct {
    fill: palette.Shade,
    text: zui.Color,
    toward: Oklch,
    target: Target,

    fn passesAt(self: PairLayerCheck, share: f32) bool {
        const toward = if (share < 0) palette.awayFrom(self.fill.color, self.toward) else self.toward;
        const pressed = palette.layered(self.fill, toward, palette.pressed_layer * @abs(share));
        return Contrast.of(self.text, encoded(pressed.color)).meets(self.target);
    }
};

const layer_share_search_steps = 8;

/// Below this share, a pressed role would hardly differ from its idle one.
pub const least_visible_layer_share: f32 = 0.25;

const LayerCheck = struct {
    idle: *const palette.Palette,
    idle_encoded: *const std.EnumArray(ColorRole, zui.Color),
    role: ColorRole,
    contrast_dial: f32,
    /// Null for an opaque role.
    beneath: ?zui.ColorRange,

    fn passesAt(self: LayerCheck, share: f32) bool {
        const own = self.idle.get(self.role);
        const partner = self.idle.get(palette.partnerOf(self.role)).color;
        const toward = if (share < 0) palette.awayFrom(own.color, partner) else partner;
        const pressed = palette.layered(own, toward, palette.pressed_layer * @abs(share));
        const pressed_encoded = if (self.beneath != null) pressed.encoded(zui.Color) else encoded(pressed.color);
        for (checked_pairs) |pair| {
            if (pair.background != self.role) continue;
            const text = self.idle_encoded.get(pair.foreground);
            const contrast: Contrast = if (self.beneath) |beneath| weakestOver(text, pressed_encoded, beneath) else .of(text, pressed_encoded);
            if (!contrast.meets(pair.target(self.contrast_dial))) return false;
        }
        return true;
    }
};

pub const Side = enum { foreground, background };

pub fn passingLightness(foreground: Oklch, background: Oklch, moved: Side, target: Target) ?f32 {
    const moving, const fixed = switch (moved) {
        .foreground => .{ foreground, background },
        .background => .{ background, foreground },
    };
    const fixed_encoded = encoded(fixed);
    const search: LightnessSearch = .{ .moving = moving, .fixed = fixed_encoded, .moved = moved, .target = target };
    if (search.passesAt(moving.lightness)) return moving.lightness;
    const farthest = farthestLightness(moving, fixed);
    if (!search.passesAt(farthest)) return null;

    var failing = moving.lightness;
    var passing = farthest;
    for (0..lightness_search_steps) |_| {
        const middle = (failing + passing) / 2;
        if (search.passesAt(middle)) passing = middle else failing = middle;
    }
    return passing;
}

pub const lightness_search_steps = 14;

const LightnessSearch = struct {
    moving: Oklch,
    fixed: zui.Color,
    moved: Side,
    target: Target,

    fn passesAt(self: LightnessSearch, lightness: f32) bool {
        var tried = self.moving;
        tried.lightness = lightness;
        const contrast: Contrast = switch (self.moved) {
            .foreground => .of(encoded(tried), self.fixed),
            .background => .of(self.fixed, encoded(tried)),
        };
        return contrast.meets(self.target);
    }
};

fn farthestLightness(moving: Oklch, fixed: Oklch) f32 {
    const moving_luminance = relativeLuminanceOf(encoded(moving));
    const fixed_luminance = relativeLuminanceOf(encoded(fixed));
    const lighter = if (moving_luminance == fixed_luminance) fixed.lightness < 0.5 else moving_luminance > fixed_luminance;
    return if (lighter) 1 else 0;
}

pub fn encoded(color: Oklch) zui.Color {
    return zui_color.colorOfLinear(oklab.gamutMappedLinear(color), 1);
}

pub fn over(top: zui.Color, bottom: zui.Color) zui.Color {
    var blended = bottom.mix(top, @as(f32, @floatFromInt(top.a)) / 255);
    blended.a = 255;
    return blended;
}

pub fn weakestOverAnyBackdrop(text: zui.Color, tint: zui.Color) Contrast {
    return weakestOver(text, tint, .{ .darkest = .black, .lightest = .white });
}

pub fn weakestOver(text: zui.Color, tint: zui.Color, beneath: zui.ColorRange) Contrast {
    const over_darkest: Contrast = .of(text, over(tint, beneath.darkest));
    const over_lightest: Contrast = .of(text, over(tint, beneath.lightest));
    return .{
        .lightness_contrast = if (@abs(over_darkest.lightness_contrast) < @abs(over_lightest.lightness_contrast)) over_darkest.lightness_contrast else over_lightest.lightness_contrast,
        .ratio = @min(over_darkest.ratio, over_lightest.ratio),
    };
}

pub fn wcagRatio(first: zui.Color, second: zui.Color) f32 {
    const first_luminance = relativeLuminanceOf(first);
    const second_luminance = relativeLuminanceOf(second);
    return (@max(first_luminance, second_luminance) + 0.05) / (@min(first_luminance, second_luminance) + 0.05);
}

pub fn relativeLuminanceOf(color: zui.Color) f32 {
    const linear = zui_color.linear_of_byte;
    return 0.2126 * linear[color.r] + 0.7152 * linear[color.g] + 0.0722 * linear[color.b];
}

/// APCA's lightness contrast, Lc, of `text` on `background`, by APCA-W3
/// 0.0.98G-4g: about 106 for black on white, about −108 for white on black,
/// and 0 for a pair too close to tell apart.
pub fn apcaLightnessContrast(text: zui.Color, background: zui.Color) f32 {
    const text_luminance = blackSoftClamped(apcaLuminanceOf(text));
    const background_luminance = blackSoftClamped(apcaLuminanceOf(background));
    if (@abs(background_luminance - text_luminance) < apca.least_luminance_difference) return 0;
    if (background_luminance > text_luminance) {
        const contrast = (power(background_luminance, apca.normal_background_exponent) -
            power(text_luminance, apca.normal_text_exponent)) * apca.scale;
        return if (contrast < apca.low_clip) 0 else (contrast - apca.low_offset) * 100;
    }
    const contrast = (power(background_luminance, apca.reverse_background_exponent) -
        power(text_luminance, apca.reverse_text_exponent)) * apca.scale;
    return if (contrast > -apca.low_clip) 0 else (contrast + apca.low_offset) * 100;
}

const apca = struct {
    const normal_background_exponent = 0.56;
    const normal_text_exponent = 0.57;
    const reverse_text_exponent = 0.62;
    const reverse_background_exponent = 0.65;
    const black_threshold = 0.022;
    const black_clamp_exponent = 1.414;
    const scale = 1.14;
    const low_offset = 0.027;
    const least_luminance_difference = 0.0005;
    const low_clip = 0.1;
    const red = 0.2126729;
    const green = 0.7151522;
    const blue = 0.0721750;
};

fn apcaLuminanceOf(color: zui.Color) f32 {
    return apca.red * apca_linear_of_byte[color.r] + apca.green * apca_linear_of_byte[color.g] + apca.blue * apca_linear_of_byte[color.b];
}

/// For a positive `base`: `std.math.pow`'s special cases cost too much in
/// a resolve.
fn power(base: f32, exponent: f32) f32 {
    return @exp(@log(base) * exponent);
}

fn blackSoftClamped(luminance: f32) f32 {
    if (luminance > apca.black_threshold) return luminance;
    return luminance + power(apca.black_threshold - luminance, apca.black_clamp_exponent);
}

/// APCA linearizes each byte by a plain power of 2.4, not sRGB's piecewise
/// curve.
const apca_linear_of_byte: [256]f32 = apcaTransferTable();

fn apcaTransferTable() [256]f32 {
    @setEvalBranchQuota(256 * 1000);
    var table: [256]f32 = undefined;
    for (&table, 0..) |*linear, byte| linear.* = std.math.pow(f32, @as(f32, @floatFromInt(byte)) / 255, 2.4);
    return table;
}

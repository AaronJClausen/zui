const std = @import("std");
const zui = @import("zui");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const categories_file = @import("categories.zig");
const oklab = @import("oklab.zig");
const repairs_file = @import("repairs.zig");
const pins = @import("pins.zig");

const ColorRole = zui.design.ColorRole;
const Category = zui.design.Category;
const Emphasis = zui.design.Emphasis;
const Oklch = zui.design.Oklch;
const Strength = zui.design.Strength;
const SurfaceKind = zui.design.SurfaceKind;
const Shade = palette.Shade;

pub const KindShades = struct {
    surface: Shade,
    text: std.EnumArray(Emphasis, Shade),
};

pub const CategoryShadesByCategory = std.EnumArray(Category, categories_file.CategoryShades);

pub const Sources = struct {
    idle: *const palette.Palette,
    ramps: std.EnumArray(palette.Ramp, Oklch),
    category_seeds: std.EnumArray(Category, Oklch),
    categories: *const CategoryShadesByCategory,
    placed_page_lightness: f32,
    scheme: palette.DialedScheme,
    pinned: *const pins.PinnedRoles,
};

pub fn roleOf(kind: SurfaceKind) ?ColorRole {
    return switch (kind) {
        .depth => |depth| switch (depth) {
            .sunken => .surface_sunken,
            .page => .background,
            .surface => .surface,
            .raised => .surface_raised,
            .overlay => .surface_overlay,
        },
        .tinted => |tinted| switch (tinted.tint) {
            .neutral => switch (tinted.strength) {
                .faint => .surface_alternate,
                .solid => .surface_inverse,
                .subtle, .strong => null,
            },
            .accent => accentRoleOf(tinted.strength),
            .danger => statusRoleOf(tinted.strength, .danger_container, .danger),
            .warning => statusRoleOf(tinted.strength, .warning_container, .warning),
            .success => statusRoleOf(tinted.strength, .success_container, .success),
            .category => null,
        },
    };
}

fn accentRoleOf(strength: Strength) ColorRole {
    return switch (strength) {
        .faint => .secondary_container,
        .subtle => .accent_container,
        .strong => .selection,
        .solid => .accent,
    };
}

fn statusRoleOf(strength: Strength, container: ColorRole, fill: ColorRole) ?ColorRole {
    return switch (strength) {
        .subtle => container,
        .solid => fill,
        .faint, .strong => null,
    };
}

fn emphasisRoleOf(emphasis: Emphasis) ColorRole {
    return switch (emphasis) {
        .regular => .on_surface,
        .muted => .on_surface_muted,
        .accent => .on_surface_accent,
    };
}

fn takesTheSurfacesText(kind: SurfaceKind) bool {
    return switch (kind) {
        .depth => true,
        .tinted => |tinted| tinted.tint == .neutral and tinted.strength == .faint,
    };
}

/// About where `on_surface_muted` lies between `on_surface` and `surface`.
const muted_toward_surface: f32 = 0.3;

/// A kind a role names takes that role's colors; any other takes the
/// accent's rules at its strength on its tint's seed. Each text then moves
/// until it meets its target, moving an unnamed kind's surface too when it
/// must. Only moves of neutral surfaces' role text are recorded in
/// `repairs`.
pub fn shadesOf(kind: SurfaceKind, sources: Sources, repairs: *repairs_file.Repairs) KindShades {
    const named_role = roleOf(kind);
    var shades: KindShades = .{ .surface = undefined, .text = undefined };
    var regular: Shade = undefined;
    if (named_role) |role| {
        shades.surface = sources.idle.get(role);
        regular = sources.idle.get(palette.partnerOf(role));
    } else {
        const tinted = kind.tinted;
        if (tinted.tint == .category and (tinted.strength == .subtle or tinted.strength == .solid)) {
            const category = sources.categories.get(tinted.tint.category);
            shades.surface = if (tinted.strength == .solid) category.fill else category.container;
            regular = if (tinted.strength == .solid) category.on_fill else category.on_container;
        } else {
            const seed = seedOf(tinted.tint, sources);
            const role = accentRoleOf(tinted.strength);
            shades.surface = palette.shadeOnSeed(role, seed, sources.placed_page_lightness, sources.scheme);
            regular = palette.shadeOnSeed(palette.partnerOf(role), seed, sources.placed_page_lightness, sources.scheme);
        }
    }
    const neutral_text = takesTheSurfacesText(kind);
    const target = contrast.Tier.text.target(sources.scheme.contrast);
    const surface_unchecked = if (named_role) |role| sources.pinned.get(role) == .unchecked else false;
    for (std.enums.values(Emphasis)) |emphasis| {
        var text = if (neutral_text) sources.idle.get(emphasisRoleOf(emphasis)) else switch (emphasis) {
            .regular => regular,
            .muted => Shade{ .color = oklab.mix(regular.color, shades.surface.color, muted_toward_surface) },
            .accent => accentAt(sources.idle.get(.on_surface_accent).color, regular.color.lightness),
        };
        const text_unchecked = neutral_text and sources.pinned.get(emphasisRoleOf(emphasis)) == .unchecked;
        if (surface_unchecked or text_unchecked) {
            shades.text.set(emphasis, text);
            continue;
        }
        const before: contrast.Contrast = .ofShades(text.color, shades.surface.color);
        if (!before.meets(target)) {
            const from = text.color.lightness;
            if (passingLightnessEitherSide(text.color, shades.surface.color, target)) |lightness| {
                text.color.lightness = lightness;
            } else if (named_role == null) {
                _ = contrast.moveUntilMet(&text.color, &shades.surface.color, target);
            } else {
                text.color.lightness = farthestLightnessFrom(text.color, shades.surface.color);
            }
            text.pinned = null;
            if (neutral_text) repairs.record(.{
                .foreground = emphasisRoleOf(emphasis),
                .background = named_role.?,
                .scheme = sources.scheme.nearerEnd(),
                .contrast = sources.scheme.contrast,
                .target = target,
                .before = before,
                .foreground_moved = .{ .from = from, .to = text.color.lightness },
            });
        }
        shades.text.set(emphasis, .{ .color = text.color, .alpha = 1, .pinned = text.pinned });
    }
    return shades;
}

fn seedOf(tint: zui.design.Tint, sources: Sources) Oklch {
    return switch (tint) {
        .neutral => sources.ramps.get(.neutral),
        .accent => sources.ramps.get(.accent),
        .danger => sources.ramps.get(.danger),
        .warning => sources.ramps.get(.warning),
        .success => sources.ramps.get(.success),
        .category => |category| sources.category_seeds.get(category),
    };
}

fn accentAt(accent: Oklch, lightness: f32) Shade {
    return .{ .color = .{ .lightness = lightness, .chroma = accent.chroma, .hue = accent.hue } };
}

/// Searches away from `surface` first.
fn passingLightnessEitherSide(text: Oklch, surface: Oklch, target: contrast.Target) ?f32 {
    if (contrast.passingLightness(text, surface, .foreground, target)) |lightness| return lightness;
    return contrast.passingLightness(across(text, surface), surface, .foreground, target);
}

fn farthestLightnessFrom(text: Oklch, surface: Oklch) f32 {
    return across(text, surface).lightness;
}

fn across(text: Oklch, surface: Oklch) Oklch {
    var moved = text;
    moved.lightness = if (text.lightness > surface.lightness) 0 else 1;
    return moved;
}

pub const ShadesByKind = [SurfaceKind.count]KindShades;

pub fn allShadesOf(sources: Sources, repairs: *repairs_file.Repairs) ShadesByKind {
    var shades: ShadesByKind = undefined;
    for (SurfaceKind.all, &shades) |kind, *kind_shades| kind_shades.* = shadesOf(kind, sources, repairs);
    return shades;
}

pub fn extraShadeIn(coloring: palette.ExtraColoring, state: zui.WidgetState, palettes: *const palette.PalettesByState, kind_shades: *const ShadesByKind) Shade {
    return switch (coloring) {
        .built_in => |role| palettes.get(state).get(role),
        .kind => |kind| palette.fillIn(kind_shades[kind.index()].surface, kind_shades[kind.index()].text.get(.regular).color, state),
        .text_on => |kind| palette.foregroundIn(kind_shades[kind.index()].text.get(.regular), state),
    };
}

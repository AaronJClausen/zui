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

/// A kind's surface and the text of each emphasis on it, before they are
/// encoded.
pub const KindShades = struct {
    surface: Shade,
    text: std.EnumArray(Emphasis, Shade),
};

/// Every category's colors, as the resolve solved them.
pub const CategoryShadesByCategory = std.EnumArray(Category, categories_file.CategoryShades);

/// What a kind is placed from: the solved idle palette, each ramp's hue
/// and chroma, each category's, and the page in its scheme.
pub const Sources = struct {
    idle: *const palette.Palette,
    ramps: std.EnumArray(palette.Ramp, Oklch),
    category_seeds: std.EnumArray(Category, Oklch),
    categories: *const CategoryShadesByCategory,
    placed_page_lightness: f32,
    scheme: palette.DialedScheme,
    pinned: *const pins.PinnedRoles,
};

/// The role that names `kind`, or null for a kind no role names.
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

/// The accent's role at `strength`, whose rules a tint no role names is
/// placed by on its own ramp.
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

/// The text of each emphasis on a neutral surface, as the roles name it.
fn emphasisRoleOf(emphasis: Emphasis) ColorRole {
    return switch (emphasis) {
        .regular => .on_surface,
        .muted => .on_surface_muted,
        .accent => .on_surface_accent,
    };
}

/// A neutral surface, whose text of every emphasis is the roles' text on
/// `surface`.
fn takesTheSurfacesText(kind: SurfaceKind) bool {
    return switch (kind) {
        .depth => true,
        .tinted => |tinted| tinted.tint == .neutral and tinted.strength == .faint,
    };
}

/// Muted text on a tinted kind lies this share of the way from its
/// regular text toward the kind, about where `on_surface_muted` lies
/// between `on_surface` and `surface`.
const muted_toward_surface: f32 = 0.3;

/// `kind`'s colors: a kind a role names takes that role's surface and
/// text, and one no role names the rules of the accent's role at its
/// strength, on its tint's hue and chroma. Muted text is its regular text
/// moved toward the kind, and accent text the accent's hue at its regular
/// text's lightness, unless the surface is neutral, where they are
/// `on_surface_muted` and `on_surface_accent`. Each text is then moved in
/// lightness until it meets its target on the kind; on a kind no role
/// names where no lightness of it does, it goes to white or black and the
/// kind's surface moves too. Where text a role names, on the surface its
/// role names, cannot meet its target, the move is recorded in `repairs`.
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
            if (passingLightness(text.color, shades.surface.color, target)) |lightness| {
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

/// The lightness nearest `text`'s at which it meets `target` on
/// `surface`, searched away from the surface first and toward the other
/// end when that side has none; null when neither has one.
fn passingLightness(text: Oklch, surface: Oklch, target: contrast.Target) ?f32 {
    if (contrast.passingLightness(text, surface, .foreground, target)) |lightness| return lightness;
    return contrast.passingLightness(across(text, surface), surface, .foreground, target);
}

/// The end of lightness on the other side of `surface` from `text`.
fn farthestLightnessFrom(text: Oklch, surface: Oklch) f32 {
    return across(text, surface).lightness;
}

fn across(text: Oklch, surface: Oklch) Oklch {
    var moved = text;
    moved.lightness = if (text.lightness > surface.lightness) 0 else 1;
    return moved;
}

/// Every kind's colors, by its `index`.
pub const ShadesByKind = [SurfaceKind.count]KindShades;

/// Every kind's colors from `sources`, as `shadesOf` places each.
pub fn allShadesOf(sources: Sources, repairs: *repairs_file.Repairs) ShadesByKind {
    var shades: ShadesByKind = undefined;
    for (SurfaceKind.all, &shades) |kind, *kind_shades| kind_shades.* = shadesOf(kind, sources, repairs);
    return shades;
}

/// An extra role colored as `coloring`, in `state`'s layer: a kind is a
/// fill whose text is its regular text, and the text on one is that text.
pub fn extraShadeIn(coloring: palette.ExtraColoring, state: zui.WidgetState, palettes: *const palette.PalettesByState, kind_shades: *const ShadesByKind) Shade {
    return switch (coloring) {
        .built_in => |role| palettes.get(state).get(role),
        .kind => |kind| palette.fillIn(kind_shades[kind.index()].surface, kind_shades[kind.index()].text.get(.regular).color, state),
        .text_on => |kind| palette.foregroundIn(kind_shades[kind.index()].text.get(.regular), state),
    };
}

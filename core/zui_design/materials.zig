const std = @import("std");
const zui = @import("zui");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const pins = @import("pins.zig");
const repairs_file = @import("repairs.zig");

const ColorRole = zui.design.ColorRole;
const Design = zui.design.Design;
const Material = zui.design.Material;

/// The text drawn straight on chrome and overlays: each emphasis, and a
/// destructive menu item's.
const text_roles = [_]ColorRole{ .on_surface, .on_surface_muted, .on_surface_accent, .on_danger_container };

/// The roles drawn translucent.
pub const TranslucentRoles = std.EnumSet(ColorRole);

fn materialOf(materials: Design.Materials, role: ColorRole) Material {
    return switch (role) {
        .surface_chrome => materials.chrome,
        .surface_overlay => materials.overlay,
        else => .@"opaque",
    };
}

const material_roles = [_]ColorRole{ .surface_chrome, .surface_overlay };

/// Fails the build on a material whose alpha or radius is out of range.
pub fn failOnMaterialsOutOfRange(comptime resolved_design: Design) void {
    comptime {
        for (std.meta.fieldNames(Design.Materials)) |name| {
            const material: Material = @field(resolved_design.materials, name);
            const alpha = switch (material) {
                .@"opaque" => continue,
                inline else => |given| given.alpha,
            };
            const subject = "zui_design: " ++ resolved_design.name ++ "'s materials." ++ name;
            if (!(alpha > 0 and alpha <= 1))
                @compileError(std.fmt.comptimePrint("{s} has an alpha of {d}; give one above 0 and at most 1", .{ subject, alpha }));
            if (material == .blurred and !(material.blurred.radius > 0))
                @compileError(std.fmt.comptimePrint("{s} blurs by a radius of {d}; give one above 0, or make it .translucent", .{ subject, material.blurred.radius }));
        }
    }
}

/// The alpha `material` asks for at a `transparency` and a
/// `contrast_dial`, each from 0 to 1.
pub fn alphaAt(material: Material, transparency: f32, contrast_dial: f32) f32 {
    const least = switch (material) {
        .@"opaque" => return 1,
        inline else => |given| given.alpha,
    };
    if (std.math.isNan(least)) return 1;
    return 1 - (1 - std.math.clamp(least, 0, 1)) * transparency * (1 - contrast_dial);
}

/// Gives `idle`'s chrome and overlays the alpha of their material, then
/// moves the text drawn on them in lightness until it meets its target over
/// black and over white. Where no lightness of a text would, or a pinned
/// text does not, the alpha is raised until it does, and the raise is
/// recorded in `repairs`. A surface pinned `.unchecked` is left as given.
pub fn apply(idle: *palette.Palette, materials: Design.Materials, transparency: f32, scheme: palette.DialedScheme, pinned: *const pins.PinnedRoles, repairs: *repairs_file.Repairs) TranslucentRoles {
    var translucent: TranslucentRoles = .initEmpty();
    for (material_roles) |role| {
        if (pinned.get(role) == .unchecked) continue;
        const asked = alphaAt(materialOf(materials, role), transparency, scheme.contrast);
        const asked_byte = byteOfAlpha(asked);
        if (asked_byte == 255) continue;
        const surface = idle.getPtr(role);
        const floor: AlphaFloor = .{ .idle = idle, .surface = surface.*, .pinned = pinned, .contrast_dial = scheme.contrast };
        var alpha = asked;
        if (floor.firstShortAt(asked_byte)) |short| {
            alpha = @as(f32, @floatFromInt(floor.leastPassingFrom(asked_byte))) / 255;
            repairs.record(.{
                .kind = .material,
                .foreground = short.text,
                .background = role,
                .scheme = scheme.nearerEnd(),
                .contrast = scheme.contrast,
                .target = targetOf(short.text, scheme.contrast),
                .before = short.measured,
                .alpha_raised = .{ .from = asked, .to = alpha },
            });
        }
        if (alpha == 1) continue;
        surface.alpha = alpha;
        if (surface.pinned) |*given| given.a = byteOfAlpha(alpha);
        translucent.insert(role);
    }
    if (translucent.count() == 0) return translucent;
    for (text_roles) |role| {
        if (pinned.get(role) == .free) moveTextUntilMet(idle, role, translucent, targetOf(role, scheme.contrast));
    }
    return translucent;
}

/// Writes how far the chrome and the overlays of `idle` blur what lies
/// beneath them.
pub fn writeBlurRadii(materials: Design.Materials, idle: *const palette.Palette, tokens: anytype) void {
    tokens.chrome_blur_radius = blurRadiusOf(materials.chrome, idle.get(.surface_chrome));
    tokens.overlay_blur_radius = blurRadiusOf(materials.overlay, idle.get(.surface_overlay));
}

fn blurRadiusOf(material: Material, surface: palette.Shade) f32 {
    if (material != .blurred or surface.alpha == 1) return 0;
    return if (material.blurred.radius > 0) material.blurred.radius else 0;
}

fn targetOf(text: ColorRole, contrast_dial: f32) contrast.Target {
    return contrast.tierOf(text).?.target(contrast_dial);
}

fn byteOfAlpha(alpha: f32) u8 {
    return @intFromFloat(@round(alpha * 255));
}

const AlphaFloor = struct {
    idle: *const palette.Palette,
    surface: palette.Shade,
    pinned: *const pins.PinnedRoles,
    contrast_dial: f32,

    const Short = struct { text: ColorRole, measured: contrast.Contrast };

    /// The first text that cannot meet its target on the surface at `alpha`.
    fn firstShortAt(self: AlphaFloor, alpha: u8) ?Short {
        var tint = self.surface.encoded(zui.Color);
        tint.a = alpha;
        for (text_roles) |role| {
            const text = self.idle.get(role);
            const strongest = switch (self.pinned.get(role)) {
                .unchecked => continue,
                .checked => text.encoded(zui.Color),
                .free => contrast.encoded(palette.awayFrom(text.color, self.surface.color)),
            };
            const measured = contrast.weakestOverAnyBackdrop(strongest, tint);
            if (!measured.meets(targetOf(role, self.contrast_dial))) return .{ .text = role, .measured = measured };
        }
        return null;
    }

    fn leastPassingFrom(self: AlphaFloor, failing_alpha: u8) u8 {
        var failing: u8 = failing_alpha;
        var passing: u8 = 255;
        while (passing - failing > 1) {
            const middle = failing + (passing - failing) / 2;
            if (self.firstShortAt(middle) == null) passing = middle else failing = middle;
        }
        return passing;
    }
};

fn moveTextUntilMet(idle: *palette.Palette, role: ColorRole, translucent: TranslucentRoles, target: contrast.Target) void {
    const text = &idle.getPtr(role).color;
    var surfaces = translucent.iterator();
    while (surfaces.next()) |surface_role| {
        const surface = idle.get(surface_role);
        const tint = surface.encoded(zui.Color);
        if (meetsAt(text.*, text.lightness, tint, target)) continue;
        var failing = text.lightness;
        var passing = palette.awayFrom(text.*, surface.color).lightness;
        for (0..contrast.lightness_search_steps) |_| {
            const middle = (failing + passing) / 2;
            if (meetsAt(text.*, middle, tint, target)) passing = middle else failing = middle;
        }
        text.lightness = passing;
    }
}

fn meetsAt(text: zui.design.Oklch, lightness: f32, tint: zui.Color, target: contrast.Target) bool {
    var tried = text;
    tried.lightness = lightness;
    return contrast.weakestOverAnyBackdrop(contrast.encoded(tried), tint).meets(target);
}

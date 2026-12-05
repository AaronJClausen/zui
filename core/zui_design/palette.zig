//! Every role's color in every state, in OKLCH, from a design's bases: the
//! page, and each seed a tonal ramp. A role lies at an offset from the
//! page's lightness, or, a fill and the text on it, at a lightness of its
//! own on its ramp.

const std = @import("std");
const zui = @import("zui");
const zui_color = @import("zui_color");
const oklab = @import("oklab.zig");

const ColorRole = zui.design.ColorRole;
const SurfaceKind = zui.design.SurfaceKind;
const Oklch = zui.design.Oklch;
const Seeds = zui.design.Design.Seeds;
const WidgetState = zui.WidgetState;

/// A hue and chroma every role on it shares; only lightness varies along it.
pub const Ramp = enum { neutral, accent, danger, warning, success };

/// The side of the turn a palette's page is on, and the end of the
/// contrast dial it is resolved at.
pub const Scheme = enum {
    light,
    dark,
    light_high_contrast,
    dark_high_contrast,

    /// The scheme of a theme's rules and the environment's contrast.
    pub fn of(theme: zui.Environment.Theme, contrast: zui.Environment.Contrast) Scheme {
        return switch (contrast) {
            .normal => if (theme == .light) .light else .dark,
            .high => if (theme == .light) .light_high_contrast else .dark_high_contrast,
        };
    }

    /// The end of the dial this scheme is: `.normal` at 0, `.high` at 1.
    pub fn environmentContrast(self: Scheme) zui.Environment.Contrast {
        return switch (self) {
            .light, .dark => .normal,
            .light_high_contrast, .dark_high_contrast => .high,
        };
    }

    /// The side of the turn whose rules this scheme takes.
    pub fn side(self: Scheme) zui.Environment.Theme {
        return switch (self) {
            .light, .light_high_contrast => .light,
            .dark, .dark_high_contrast => .dark,
        };
    }

    /// This scheme as a position of the dial: its side at 0 or 1.
    pub fn dialed(self: Scheme) DialedScheme {
        return .{ .side = self.side(), .contrast = contrastDialOf(self.environmentContrast()) };
    }

    /// As a sentence names it: "dark high contrast".
    pub fn name(self: Scheme) []const u8 {
        return switch (self) {
            .light => "light",
            .dark => "dark",
            .light_high_contrast => "light high contrast",
            .dark_high_contrast => "dark high contrast",
        };
    }
};

/// The end of the contrast dial a system's contrast names: 0 for
/// `.normal`, 1 for `.high`.
///
/// ```zig
/// const preferences: zui_design.Preferences = .{ .contrast = zui_design.contrastDialOf(environment.contrast) };
/// ```
pub fn contrastDialOf(contrast: zui.Environment.Contrast) f32 {
    return switch (contrast) {
        .normal => 0,
        .high => 1,
    };
}

/// How the depths, `surface_sunken` to `surface_overlay`, stand from the
/// page.
pub const DepthSpacing = enum {
    /// At the rules' offsets in lightness, as a design that gives its page
    /// or its neutral seed has them.
    offsets,
    /// Equal steps apart in WCAG 2's ratio, each `Rules.depth_step`, as a
    /// page the user chose or one derived from the accent stands.
    even_contrast,
};

/// How much chroma each role keeps of its ramp's.
pub const RoleChroma = enum {
    /// Its rule's `chroma_share`, as a design that gives its neutral seed
    /// has it.
    shares,
    /// All of it, held to `carried_chroma_share` of the most sRGB carries
    /// at the role's lightness and hue, so it falls off toward white and
    /// black, as a design of an accent alone has it. The secondary
    /// container and its text keep their shares, which make them quieter
    /// than the accent's.
    carried,
};

/// One side of the turn at a position of the contrast dial, from 0,
/// normal contrast's rules, to 1, high contrast's: every rule and target
/// lies in proportion between the two.
pub const DialedScheme = struct {
    side: zui.Environment.Theme,
    /// From 0 to 1; resolve holds a value outside at the nearer end.
    contrast: f32,
    depth_spacing: DepthSpacing = .offsets,
    role_chroma: RoleChroma = .shares,

    /// The end of the dial nearer this position, which names its rules in
    /// a message; 0.5 is high contrast's.
    pub fn nearerEnd(self: DialedScheme) Scheme {
        return .of(self.side, if (self.contrast >= 0.5) .high else .normal);
    }

    /// How far the dial moves the page's lightness here.
    pub fn pageShift(self: DialedScheme) f32 {
        const ends = self.endsOfRules();
        return proportionally(ends.normal.page_shift, ends.high.page_shift, self.contrast);
    }

    /// The WCAG 2 ratio between two adjacent depths when they stand
    /// `.even_contrast` apart.
    pub fn depthStep(self: DialedScheme) f32 {
        const ends = self.endsOfRules();
        return proportionally(ends.normal.depth_step, ends.high.depth_step, self.contrast);
    }

    /// `role`'s rule here: its offset or lightness, its share of chroma and
    /// its alpha, each in proportion between the dial's ends.
    pub fn ruleOf(self: DialedScheme, role: ColorRole) Rule {
        const ends = self.endsOfRules();
        const at_normal = ends.normal.roles.get(role);
        const at_high = ends.high.roles.get(role);
        const at = self.contrast;
        var rule: Rule = .{
            .placement = switch (at_normal.placement) {
                .from_page => |offset| .{ .from_page = proportionally(offset, at_high.placement.from_page, at) },
                .on_ramp => |lightness| .{ .on_ramp = proportionally(lightness, at_high.placement.on_ramp, at) },
                .from_surface => |offset| .{ .from_surface = proportionally(offset, at_high.placement.from_surface, at) },
                .depth_steps => |steps| .{ .depth_steps = steps },
            },
            .chroma_share = proportionally(at_normal.chroma_share, at_high.chroma_share, at),
            .alpha = proportionally(at_normal.alpha, at_high.alpha, at),
        };
        if (self.depth_spacing == .even_contrast) {
            if (depthStepsOf(self.side, role)) |steps| rule.placement = .{ .depth_steps = steps };
        }
        if (self.role_chroma == .carried and !keepsItsShareOfChroma(role)) rule.chroma_share = 1;
        return rule;
    }

    /// `role`'s chroma at `lightness` on a ramp of `ramp`'s hue and chroma
    /// under `rule`.
    pub fn chromaOf(self: DialedScheme, rule: Rule, ramp: Oklch, lightness: f32) f32 {
        const shared = ramp.chroma * rule.chroma_share;
        return switch (self.role_chroma) {
            .shares => shared,
            .carried => @min(shared, carried_chroma_share * oklab.mostChromaInSrgb(lightness, ramp.hue)),
        };
    }

    /// A role's idle color under `rule`, its rule here, on a ramp of
    /// `ramp`'s hue and chroma, from a page at `placed_page_lightness`,
    /// before any pair is solved.
    pub fn placedOn(self: DialedScheme, rule: Rule, ramp: Oklch, placed_page_lightness: f32) Oklch {
        const lightness = lightnessOf(rule, placed_page_lightness, self);
        return .{ .lightness = lightness, .chroma = self.chromaOf(rule, ramp, lightness), .hue = ramp.hue };
    }

    fn endsOfRules(self: DialedScheme) struct { normal: *const Rules, high: *const Rules } {
        return .{
            .normal = rules.getPtrConst(.of(self.side, .normal)),
            .high = rules.getPtrConst(.of(self.side, .high)),
        };
    }
};

/// The share of the most chroma sRGB carries at a role's lightness and hue
/// that a role keeps under `.carried`, short of the gamut's edge.
pub const carried_chroma_share: f32 = 0.9;

/// A secondary container and its text are the accent's, quieted: their
/// share of chroma is what sets them apart from the accent's container.
fn keepsItsShareOfChroma(role: ColorRole) bool {
    return role == .secondary_container or role == .on_secondary_container;
}

/// How many depth steps `role` stands from the page on `side`, when it is
/// a depth: in light every depth above the page is one step up, stopping
/// at white, and in dark each depth is a step above the one below.
pub fn depthStepsOf(side: zui.Environment.Theme, role: ColorRole) ?f32 {
    return switch (role) {
        .surface_sunken => -1,
        .background, .surface_chrome => 0,
        .surface => 1,
        .surface_raised => if (side == .light) 1 else 2,
        .surface_overlay => if (side == .light) 1 else 3,
        else => null,
    };
}

/// The lightness `steps` depth steps from a page at `page_lightness`, each
/// step `step` in WCAG 2's ratio, toward white where `steps` is positive;
/// a grey's, held between black and white.
pub fn lightnessAtDepthSteps(page_lightness: f32, steps: f32, step: f32) f32 {
    const flare = 0.05;
    const page_luminance = page_lightness * page_lightness * page_lightness;
    const luminance = (page_luminance + flare) * std.math.pow(f32, step, steps) - flare;
    return std.math.cbrt(std.math.clamp(luminance, 0, 1));
}

/// The value `at` of the way from `at_normal` to `at_high`: exactly each
/// end at 0 and at 1.
pub fn proportionally(at_normal: f32, at_high: f32, at: f32) f32 {
    return at_normal * (1 - at) + at_high * at;
}

/// A page at this OKLab lightness or above is placed by light's rules,
/// a darker one by dark's: about where black and white body text are
/// equally far from Lc 75.
pub const turn_lightness: f32 = 0.70;
/// A design's page in light and in dark where it gives none, on its
/// neutral seed's hue and chroma.
pub const default_light_page_lightness: f32 = 0.979;
pub const default_dark_page_lightness: f32 = 0.185;

/// Where a role's lightness comes from.
pub const Placement = union(enum) {
    /// This far from the page's lightness, held between 0 and 1.
    from_page: f32,
    /// This lightness on the role's ramp, whatever the page.
    on_ramp: f32,
    /// This far from `surface`'s lightness as it is placed, held between 0
    /// and 1, so it still shows where white stops `surface`.
    from_surface: f32,
    /// This many of the scheme's `depthStep` from the page's lightness,
    /// toward white where positive.
    depth_steps: f32,
};

/// How a role is placed: its lightness, the share of its ramp's chroma it
/// keeps, and its alpha.
pub const Rule = struct {
    placement: Placement,
    chroma_share: f32 = 1,
    alpha: f32 = 1,
};

/// What one side of the turn does at one end of contrast.
pub const Rules = struct {
    /// How far contrast moves the page's lightness: toward white by
    /// light's rules, toward black by dark's.
    page_shift: f32,
    /// The WCAG 2 ratio between adjacent depths that stand
    /// `.even_contrast` apart: what the rules' depths span, from
    /// `surface_sunken` to the highest, divided into equal steps, from the
    /// resolver's own page.
    depth_step: f32,
    roles: std.EnumArray(ColorRole, Rule),
};

/// The page's lightness, held between 0 and 1, after `scheme`'s contrast
/// moves it.
pub fn pageLightnessIn(page_lightness: f32, scheme: DialedScheme) f32 {
    return std.math.clamp(page_lightness + scheme.pageShift(), 0, 1);
}

/// `rule`'s lightness from the page at `placed_page_lightness`, among
/// `scheme`'s rules.
pub fn lightnessOf(rule: Rule, placed_page_lightness: f32, scheme: DialedScheme) f32 {
    return switch (rule.placement) {
        .from_page => |offset| std.math.clamp(placed_page_lightness + offset, 0, 1),
        .on_ramp => |lightness| lightness,
        .from_surface => |offset| std.math.clamp(lightnessOf(scheme.ruleOf(.surface), placed_page_lightness, scheme) + offset, 0, 1),
        .depth_steps => |steps| lightnessAtDepthSteps(placed_page_lightness, steps, scheme.depthStep()),
    };
}

/// One resolved color, kept in OKLCH so a contrast repair can move its
/// lightness alone before it is encoded.
pub const Shade = struct {
    color: Oklch,
    alpha: f32 = 1,
    /// The design's own color, for a pinned role in a state that draws it
    /// as given, which `encoded` returns exactly.
    pinned: ?zui.Color = null,

    /// The shade of a color as given, `color` its OKLCH.
    pub fn ofPinned(given: zui.Color) Shade {
        return .{ .color = oklab.oklchOfColor(given), .alpha = @as(f32, @floatFromInt(given.a)) / 255, .pinned = given };
    }

    /// In a context's `Color`, brought into sRGB by reducing chroma; an
    /// `ExtendedColor` keeps it linear, unrounded.
    pub fn encoded(self: Shade, comptime Color: type) Color {
        if (self.pinned) |given| return if (Color == zui.ExtendedColor) .fromColor(given) else given;
        const linear = oklab.gamutMappedLinear(self.color);
        if (Color == zui.ExtendedColor) return .linear(linear[0], linear[1], linear[2], self.alpha);
        return zui_color.colorOfLinear(linear, self.alpha);
    }
};

/// A `Shade` for each built-in role.
pub const Palette = std.EnumArray(ColorRole, Shade);
/// A `Palette` for each state's layer.
pub const PalettesByState = std.EnumArray(WidgetState, Palette);

/// The share of the accent seed's chroma a neutral left out takes: the
/// default design's neutral is about a twentieth of its accent's.
pub const derived_neutral_share: f32 = 0.05;

/// `seeds`' neutral, or, where it gives none, the accent's hue at
/// `derived_neutral_share` of its chroma.
pub fn neutralOf(seeds: Seeds) Oklch {
    return seeds.neutral orelse .{ .lightness = seeds.accent.lightness, .chroma = seeds.accent.chroma * derived_neutral_share, .hue = seeds.accent.hue };
}

/// The hue of each status role when the design gives none: red, amber and
/// green in OKLCH.
pub const default_danger_hue: f32 = 27;
pub const default_warning_hue: f32 = 75;
pub const default_success_hue: f32 = 150;
/// The status ramps' chroma follows the accent seed's, held between these,
/// so a quiet design's status colors are quiet and still read as status.
pub const least_status_chroma: f32 = 0.10;
pub const most_status_chroma: f32 = 0.16;

/// The status ramps' chroma beside an accent seed of `accent_chroma`.
pub fn statusChromaBeside(accent_chroma: f32) f32 {
    return std.math.clamp(accent_chroma, least_status_chroma, most_status_chroma);
}

/// How far each state's layer moves a fill toward the role drawn on it,
/// in OKLab.
pub const hovered_layer: f32 = 0.08;
pub const focused_layer: f32 = 0.10;
pub const pressed_layer: f32 = 0.16;
/// A disabled role loses its chroma and keeps this share of its alpha.
pub const disabled_alpha: f32 = 0.38;
/// The least alpha of a translucent role under reduced transparency.
pub const reduced_transparency_alpha: f32 = 0.85;

/// Each ramp's hue and chroma, its lightness unused: the page's for the
/// neutral, and the design's seeds, the accent's replaced by `accent` when
/// the user chose one. The status ramps' chroma follows the design's
/// accent seed, whatever accent was chosen.
pub fn rampSeeds(seeds: Seeds, page: Oklch, accent: ?zui.Color) std.EnumArray(Ramp, Oklch) {
    const status_chroma = statusChromaBeside(seeds.accent.chroma);
    return .init(.{
        .neutral = page,
        .accent = if (accent) |chosen| oklab.oklchOfColor(chosen) else seeds.accent,
        .danger = .{ .lightness = 0, .chroma = status_chroma, .hue = seeds.danger_hue orelse default_danger_hue },
        .warning = .{ .lightness = 0, .chroma = status_chroma, .hue = seeds.warning_hue orelse default_warning_hue },
        .success = .{ .lightness = 0, .chroma = status_chroma, .hue = seeds.success_hue orelse default_success_hue },
    });
}

/// The ramp `role` is taken from: the neutral's is the page's hue and
/// chroma.
pub fn rampOf(role: ColorRole) Ramp {
    return switch (role) {
        .background, .surface, .surface_raised, .surface_sunken, .surface_overlay, .surface_inverse, .surface_chrome, .surface_alternate, .on_surface, .on_surface_muted, .on_surface_inverse, .on_selection, .outline, .outline_muted, .scrim, .shadow, .rim => .neutral,
        .on_surface_accent, .accent, .on_accent, .accent_container, .on_accent_container, .secondary_container, .on_secondary_container, .selection, .focus => .accent,
        .danger, .on_danger, .danger_container, .on_danger_container => .danger,
        .warning, .on_warning, .warning_container, .on_warning_container => .warning,
        .success, .on_success, .success_container, .on_success_container => .success,
    };
}

/// Each role's idle color in `scheme`, placed from a page at
/// `placed_page_lightness`, `pageLightnessIn` the scheme. A
/// `chosen_accent` is the accent fill as it is, its lightness included,
/// in every scheme.
pub fn idlePalette(ramps: std.EnumArray(Ramp, Oklch), placed_page_lightness: f32, scheme: DialedScheme, reduced_transparency: bool, chosen_accent: ?zui.Color) Palette {
    var palette: Palette = undefined;
    for (std.enums.values(ColorRole)) |role| {
        const rule = scheme.ruleOf(role);
        const alpha = if (reduced_transparency and rule.alpha < 1 and !keepsAlphaUnderReducedTransparency(role)) @max(rule.alpha, reduced_transparency_alpha) else rule.alpha;
        palette.set(role, .{ .color = scheme.placedOn(rule, ramps.get(rampOf(role)), placed_page_lightness), .alpha = alpha });
    }
    if (chosen_accent) |accent| palette.getPtr(.accent).color = oklab.oklchOfColor(accent);
    return palette;
}

/// `role`'s idle color in `scheme` on a ramp of `seed`'s hue and chroma,
/// from a page at `placed_page_lightness`: the accent's rule, for a hue
/// that is not the accent's.
pub fn shadeOnSeed(role: ColorRole, seed: Oklch, placed_page_lightness: f32, scheme: DialedScheme) Shade {
    const rule = scheme.ruleOf(role);
    return .{ .color = scheme.placedOn(rule, seed, placed_page_lightness), .alpha = rule.alpha };
}

/// A shadow or a rim is drawn translucent so the surface beneath shows
/// through its edge; raised to an opaque alpha it would read as a border.
fn keepsAlphaUnderReducedTransparency(role: ColorRole) bool {
    return role == .shadow or role == .rim;
}

/// How much of each state layer a role takes: 1 as `hovered_layer`,
/// `focused_layer` and `pressed_layer` give it, less to keep its pairs
/// passing, and negative to move toward white or black, away from its
/// partner, instead.
pub const LayerShares = std.EnumArray(ColorRole, f32);

/// Each state's layer of `idle`: a fill moves toward its `on_*` partner
/// as it is hovered, focused and pressed, by its share of each layer; text,
/// icons and outlines stay as they are. Disabled, every role but the page's
/// surfaces, the scrim, shadows and rims greys and fades.
pub fn stateLayers(idle: Palette, shares: LayerShares) PalettesByState {
    var layers: PalettesByState = .initFill(idle);
    for (std.enums.values(ColorRole)) |role| {
        const own = idle.get(role);
        switch (kindOf(role)) {
            .fill, .base_surface => {
                const share = shares.get(role);
                const toward = if (share < 0) awayFrom(own.color, idle.get(partnerOf(role)).color) else idle.get(partnerOf(role)).color;
                layers.getPtr(.hovered).set(role, layered(own, toward, hovered_layer * @abs(share)));
                layers.getPtr(.focused).set(role, layered(own, toward, focused_layer * @abs(share)));
                layers.getPtr(.pressed).set(role, layered(own, toward, pressed_layer * @abs(share)));
            },
            .foreground, .scrim => {},
        }
        switch (kindOf(role)) {
            .fill, .foreground => layers.getPtr(.disabled).set(role, disabled(own)),
            .base_surface, .scrim => {},
        }
    }
    return layers;
}

/// The role `role` is checked against: the `on_*` role drawn on a fill,
/// and the fill under text, an icon or an outline.
pub fn partnerOf(role: ColorRole) ColorRole {
    return switch (role) {
        .background, .surface, .surface_raised, .surface_sunken, .surface_overlay, .surface_chrome, .surface_alternate => .on_surface,
        .surface_inverse => .on_surface_inverse,
        .on_surface, .on_surface_muted, .on_surface_accent, .outline, .outline_muted, .focus, .scrim, .shadow, .rim => .surface,
        .on_surface_inverse => .surface_inverse,
        .accent => .on_accent,
        .on_accent => .accent,
        .accent_container => .on_accent_container,
        .on_accent_container => .accent_container,
        .secondary_container => .on_secondary_container,
        .on_secondary_container => .secondary_container,
        .danger => .on_danger,
        .on_danger => .danger,
        .danger_container => .on_danger_container,
        .on_danger_container => .danger_container,
        .warning => .on_warning,
        .on_warning => .warning,
        .warning_container => .on_warning_container,
        .on_warning_container => .warning_container,
        .success => .on_success,
        .on_success => .success,
        .success_container => .on_success_container,
        .on_success_container => .success_container,
        .selection => .on_selection,
        .on_selection => .selection,
    };
}

/// How an extra role is colored: as a built-in role, as the surface of a
/// kind, or as the regular text on one.
pub const ExtraColoring = union(enum) {
    built_in: ColorRole,
    kind: SurfaceKind,
    text_on: SurfaceKind,

    /// The coloring of the role drawn with this one: a role's partner, a
    /// kind's text, a text's kind.
    fn partner(self: ExtraColoring) ExtraColoring {
        return switch (self) {
            .built_in => |role| .{ .built_in = partnerOf(role) },
            .kind => |kind| .{ .text_on = kind },
            .text_on => |kind| .{ .kind = kind },
        };
    }
};

/// How an extra role is colored. One with a kind in `zuiKinds` is that
/// kind's surface, and one paired with it the regular text on it. One
/// paired with a built-in role takes that role's partner, as a
/// `chart_line` paired with `surface` is drawn as `on_surface`, and one
/// paired with an extra role takes that role's partner in turn. In a cycle
/// of extra roles, as `.brand = .on_brand, .on_brand = .brand`, the one
/// declared first is `accent` and the rest alternate `on_accent` and
/// `accent` around it.
pub fn extraColoringOf(comptime ExtraRoles: type, comptime role: ExtraRoles) ExtraColoring {
    comptime {
        if (declaredKindOf(ExtraRoles, role)) |kind| return .{ .kind = kind };
        const paired_name = @tagName(@field(ExtraRoles.zuiPairs, @tagName(role)));
        if (@hasField(ColorRole, paired_name)) return .{ .built_in = partnerOf(@field(ColorRole, paired_name)) };
        const paired = @field(ExtraRoles, paired_name);
        if (declaredKindOf(ExtraRoles, paired)) |kind| return .{ .text_on = kind };
        const cycle = cycleFrom(ExtraRoles, role);
        if (cycle.len == 0) return extraColoringOf(ExtraRoles, paired).partner();
        var first_declared: usize = 0;
        for (cycle, 0..) |member, index| {
            if (@intFromEnum(member) < @intFromEnum(cycle[first_declared])) first_declared = index;
        }
        const steps_after_first = (cycle.len - first_declared) % cycle.len;
        return .{ .built_in = if (steps_after_first % 2 == 0) .accent else .on_accent };
    }
}

/// The built-in role an extra role is colored as, as `extraColoringOf`
/// says; a role with a kind, or the text on one, fails to compile.
pub fn builtInRoleOf(comptime ExtraRoles: type, comptime role: ExtraRoles) ColorRole {
    return comptime switch (extraColoringOf(ExtraRoles, role)) {
        .built_in => |built_in| built_in,
        .kind, .text_on => @compileError("zui_design: " ++ @typeName(ExtraRoles) ++ "'s `" ++ @tagName(role) ++ "` is colored by a kind, not a built-in role"),
    };
}

fn declaredKindOf(comptime ExtraRoles: type, comptime role: ExtraRoles) ?SurfaceKind {
    if (!@hasDecl(ExtraRoles, "zuiKinds") or !@hasField(@TypeOf(ExtraRoles.zuiKinds), @tagName(role))) return null;
    return @field(ExtraRoles.zuiKinds, @tagName(role));
}

/// The roles from `role` along their pairs back to it, or none when the
/// pairs reach a built-in role, a kind or a cycle `role` is not in.
fn cycleFrom(comptime ExtraRoles: type, comptime role: ExtraRoles) []const ExtraRoles {
    var walked: []const ExtraRoles = &.{};
    var current = role;
    for (std.enums.values(ExtraRoles)) |_| {
        walked = walked ++ .{current};
        if (declaredKindOf(ExtraRoles, current) != null) return &.{};
        const paired_name = @tagName(@field(ExtraRoles.zuiPairs, @tagName(current)));
        if (@hasField(ColorRole, paired_name)) return &.{};
        current = @field(ExtraRoles, paired_name);
        if (current == role) return walked;
    }
    return &.{};
}

const RoleKind = enum { base_surface, fill, foreground, scrim };

/// A surface or a fill, which moves in each state's layer.
pub fn isLayered(role: ColorRole) bool {
    return switch (kindOf(role)) {
        .fill, .base_surface => true,
        .foreground, .scrim => false,
    };
}

fn kindOf(role: ColorRole) RoleKind {
    return switch (role) {
        .background, .surface, .surface_raised, .surface_sunken, .surface_overlay, .surface_inverse, .surface_chrome, .surface_alternate => .base_surface,
        .accent, .accent_container, .secondary_container, .danger, .danger_container, .warning, .warning_container, .success, .success_container, .selection => .fill,
        .scrim, .shadow, .rim => .scrim,
        else => .foreground,
    };
}

/// White when `own` is lighter than `partner`, black when darker.
pub fn awayFrom(own: Oklch, partner: Oklch) Oklch {
    return .{ .lightness = if (own.lightness > partner.lightness) 1 else 0, .chroma = 0, .hue = own.hue };
}

/// `own` moved `amount` of the way to `partner` in OKLab.
pub fn layered(own: Shade, partner: Oklch, amount: f32) Shade {
    return .{ .color = oklab.mix(own.color, partner, amount), .alpha = own.alpha };
}

/// `own`, a fill whose text is `partner`, in `state`'s layer at the full
/// share.
pub fn fillIn(own: Shade, partner: Oklch, state: WidgetState) Shade {
    return switch (state) {
        .idle => own,
        .hovered => layered(own, partner, hovered_layer),
        .focused => layered(own, partner, focused_layer),
        .pressed => layered(own, partner, pressed_layer),
        .disabled => disabled(own),
    };
}

/// `own`, a fill whose text is `partner`, in `state`'s layer at `share` of
/// it, a negative share moving it toward white or black instead, as
/// `stateLayers` moves a role.
pub fn fillAtShareIn(own: Shade, partner: Oklch, share: f32, state: WidgetState) Shade {
    const toward = if (share < 0) awayFrom(own.color, partner) else partner;
    return switch (state) {
        .idle => own,
        .hovered => layered(own, toward, hovered_layer * @abs(share)),
        .focused => layered(own, toward, focused_layer * @abs(share)),
        .pressed => layered(own, toward, pressed_layer * @abs(share)),
        .disabled => disabled(own),
    };
}

/// `own`, text, an icon or an outline, in `state`'s layer.
pub fn foregroundIn(own: Shade, state: WidgetState) Shade {
    return if (state == .disabled) disabled(own) else own;
}

fn disabled(own: Shade) Shade {
    var greyed = own;
    greyed.pinned = null;
    greyed.color.chroma = 0;
    greyed.alpha = own.alpha * disabled_alpha;
    return greyed;
}

fn fromPage(offset: f32, chroma_share: f32) Rule {
    return .{ .placement = .{ .from_page = offset }, .chroma_share = chroma_share };
}

fn fromSurface(offset: f32) Rule {
    return .{ .placement = .{ .from_surface = offset } };
}

fn translucent(offset: f32, alpha: f32) Rule {
    return .{ .placement = .{ .from_page = offset }, .alpha = alpha };
}

fn onRamp(lightness: f32, chroma_share: f32) Rule {
    return .{ .placement = .{ .on_ramp = lightness }, .chroma_share = chroma_share };
}

/// Each side of the turn at each end of the contrast dial. Dark is placed
/// from the same ramps, not inverted: its raised surfaces are lighter than
/// its page. In light every depth above the page stops at white, told apart
/// by its shadow and rim. High contrast moves the page and every pair
/// further apart. A role is placed the same way at both ends of a side, so
/// the dial can move it in proportion between them.
pub const rules: std.EnumArray(Scheme, Rules) = .init(.{
    .light = .{
        .page_shift = 0,
        .depth_step = 1.063,
        .roles = .init(.{
            .background = fromPage(0, 1),
            .surface = fromPage(0.021, 1),
            .surface_raised = fromPage(0.021, 1),
            .surface_sunken = fromPage(-0.021, 1),
            .surface_overlay = fromPage(0.021, 1),
            .surface_inverse = fromPage(-0.709, 1),
            .surface_chrome = fromPage(0, 1),
            .surface_alternate = fromSurface(-0.0105),
            .on_surface = fromPage(-0.759, 1),
            .on_surface_muted = fromPage(-0.529, 1),
            .on_surface_inverse = fromPage(-0.009, 1),
            .on_surface_accent = fromPage(-0.544, 1),
            .accent = onRamp(0.535, 1),
            .on_accent = onRamp(1, 0),
            .accent_container = fromPage(-0.049, 0.32),
            .on_accent_container = fromPage(-0.619, 0.85),
            .secondary_container = fromPage(-0.029, 0.1),
            .on_secondary_container = fromPage(-0.669, 0.25),
            .danger = onRamp(0.355, 1),
            .on_danger = onRamp(1, 0),
            .danger_container = fromPage(-0.024, 0.25),
            .on_danger_container = fromPage(-0.559, 0.9),
            .warning = onRamp(0.87, 1),
            .on_warning = onRamp(0.2, 0.45),
            .warning_container = fromPage(-0.019, 0.3),
            .on_warning_container = fromPage(-0.579, 0.75),
            .success = onRamp(0.53, 1),
            .on_success = onRamp(1, 0),
            .success_container = fromPage(-0.024, 0.25),
            .on_success_container = fromPage(-0.589, 0.8),
            .selection = fromPage(-0.089, 0.45),
            .on_selection = fromPage(-0.779, 1),
            .outline = fromPage(-0.359, 1),
            .outline_muted = fromPage(-0.074, 1),
            .focus = fromPage(-0.419, 1),
            .scrim = translucent(-0.819, 0.42),
            .shadow = fromPage(-0.819, 1),
            .rim = translucent(-0.819, 0.07),
        }),
    },
    .dark = .{
        .page_shift = 0,
        .depth_step = 1.074,
        .roles = .init(.{
            .background = fromPage(0, 1),
            .surface = fromPage(0.033, 1),
            .surface_raised = fromPage(0.067, 1),
            .surface_sunken = fromPage(-0.02, 1),
            .surface_overlay = fromPage(0.097, 1),
            .surface_inverse = fromPage(0.755, 1),
            .surface_chrome = fromPage(0, 1),
            .surface_alternate = fromSurface(0.017),
            .on_surface = fromPage(0.78, 1),
            .on_surface_muted = fromPage(0.69, 1),
            .on_surface_inverse = fromPage(0.045, 1),
            .on_surface_accent = fromPage(0.695, 0.45),
            .accent = onRamp(0.535, 1),
            .on_accent = onRamp(1, 0),
            .accent_container = fromPage(0.155, 0.5),
            .on_accent_container = fromPage(0.745, 0.3),
            .secondary_container = fromPage(0.105, 0.14),
            .on_secondary_container = fromPage(0.745, 0.12),
            .danger = onRamp(0.355, 0.95),
            .on_danger = onRamp(1, 0),
            .danger_container = fromPage(0.115, 0.45),
            .on_danger_container = fromPage(0.735, 0.3),
            .warning = onRamp(0.86, 0.9),
            .on_warning = onRamp(0.17, 0.45),
            .warning_container = fromPage(0.115, 0.35),
            .on_warning_container = fromPage(0.745, 0.35),
            .success = onRamp(0.53, 0.9),
            .on_success = onRamp(1, 0),
            .success_container = fromPage(0.105, 0.4),
            .on_success_container = fromPage(0.735, 0.3),
            .selection = fromPage(0.205, 0.6),
            .on_selection = fromPage(0.795, 1),
            .outline = fromPage(0.525, 1),
            .outline_muted = fromPage(0.15, 1),
            .focus = fromPage(0.575, 0.85),
            .scrim = translucent(-0.145, 0.62),
            .shadow = fromPage(-0.185, 1),
            .rim = translucent(0.815, 0.075),
        }),
    },
    .light_high_contrast = .{
        .page_shift = 0.021,
        .depth_step = 1.107,
        .roles = .init(.{
            .background = fromPage(0, 1),
            .surface = fromPage(0, 1),
            .surface_raised = fromPage(0, 1),
            .surface_sunken = fromPage(-0.035, 1),
            .surface_overlay = fromPage(0, 1),
            .surface_inverse = fromPage(-0.85, 1),
            .surface_chrome = fromPage(0, 1),
            .surface_alternate = fromSurface(-0.0175),
            .on_surface = fromPage(-0.87, 1),
            .on_surface_muted = fromPage(-0.7, 1),
            .on_surface_inverse = fromPage(0, 1),
            .on_surface_accent = fromPage(-0.685, 1),
            .accent = onRamp(0.4, 1),
            .on_accent = onRamp(1, 0),
            .accent_container = fromPage(-0.06, 0.3),
            .on_accent_container = fromPage(-0.78, 0.8),
            .secondary_container = fromPage(-0.035, 0.1),
            .on_secondary_container = fromPage(-0.8, 0.25),
            .danger = onRamp(0.24, 1),
            .on_danger = onRamp(1, 0),
            .danger_container = fromPage(-0.04, 0.2),
            .on_danger_container = fromPage(-0.7, 0.9),
            .warning = onRamp(0.93, 1),
            .on_warning = onRamp(0.08, 0.4),
            .warning_container = fromPage(-0.035, 0.3),
            .on_warning_container = fromPage(-0.73, 0.7),
            .success = onRamp(0.41, 1),
            .on_success = onRamp(1, 0),
            .success_container = fromPage(-0.04, 0.2),
            .on_success_container = fromPage(-0.73, 0.8),
            .selection = fromPage(-0.07, 0.4),
            .on_selection = fromPage(-0.92, 1),
            .outline = fromPage(-0.64, 1),
            .outline_muted = fromPage(-0.38, 1),
            .focus = fromPage(-0.6, 1),
            .scrim = translucent(-1, 0.6),
            .shadow = fromPage(-0.84, 1),
            .rim = translucent(-1, 0.2),
        }),
    },
    .dark_high_contrast = .{
        .page_shift = -0.105,
        .depth_step = 1.023,
        .roles = .init(.{
            .background = fromPage(0, 1),
            .surface = fromPage(0.02, 1),
            .surface_raised = fromPage(0.06, 1),
            .surface_sunken = fromPage(-0.02, 1),
            .surface_overlay = fromPage(0.09, 1),
            .surface_inverse = fromPage(0.92, 1),
            .surface_chrome = fromPage(0, 1),
            .surface_alternate = fromSurface(0.02),
            .on_surface = fromPage(0.92, 1),
            .on_surface_muted = fromPage(0.85, 1),
            .on_surface_inverse = fromPage(0.02, 1),
            .on_surface_accent = fromPage(0.85, 0.3),
            .accent = onRamp(0.4, 1),
            .on_accent = onRamp(1, 0),
            .accent_container = fromPage(0.19, 0.5),
            .on_accent_container = fromPage(0.89, 0.2),
            .secondary_container = fromPage(0.14, 0.15),
            .on_secondary_container = fromPage(0.89, 0.1),
            .danger = onRamp(0.24, 1),
            .on_danger = onRamp(1, 0),
            .danger_container = fromPage(0.16, 0.45),
            .on_danger_container = fromPage(0.88, 0.2),
            .warning = onRamp(0.93, 1),
            .on_warning = onRamp(0.08, 0.4),
            .warning_container = fromPage(0.16, 0.35),
            .on_warning_container = fromPage(0.89, 0.25),
            .success = onRamp(0.41, 1),
            .on_success = onRamp(1, 0),
            .success_container = fromPage(0.15, 0.4),
            .on_success_container = fromPage(0.88, 0.2),
            .selection = fromPage(0.25, 0.6),
            .on_selection = fromPage(0.92, 1),
            .outline = fromPage(0.7, 1),
            .outline_muted = fromPage(0.47, 1),
            .focus = fromPage(0.78, 0.7),
            .scrim = translucent(-0.08, 0.72),
            .shadow = fromPage(-0.08, 1),
            .rim = translucent(0.92, 0.22),
        }),
    },
});

comptime {
    @setEvalBranchQuota(100_000);
    for ([_]zui.Environment.Theme{ .light, .dark }) |side| {
        for (std.enums.values(ColorRole)) |role| {
            const at_normal = rules.get(.of(side, .normal)).roles.get(role).placement;
            const at_high = rules.get(.of(side, .high)).roles.get(role).placement;
            if (std.meta.activeTag(at_normal) != std.meta.activeTag(at_high))
                @compileError("zui_design: " ++ @tagName(role) ++ " is placed ." ++ @tagName(at_normal) ++ " at normal contrast but ." ++ @tagName(at_high) ++ " at high, so the dial cannot move it between them");
        }
    }
}

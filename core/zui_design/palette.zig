const std = @import("std");
const zui = @import("zui");
const zui_color = @import("zui_color");
const oklab = @import("oklab.zig");

const ColorRole = zui.design.ColorRole;
const SurfaceKind = zui.design.SurfaceKind;
const Oklch = zui.design.Oklch;
const Seeds = zui.design.Design.Seeds;
const WidgetState = zui.WidgetState;

pub const Ramp = enum { neutral, accent, danger, warning, success };

pub const Scheme = enum {
    light,
    dark,
    light_high_contrast,
    dark_high_contrast,

    pub fn of(theme: zui.Environment.Theme, contrast: zui.Environment.Contrast) Scheme {
        return switch (contrast) {
            .normal => if (theme == .light) .light else .dark,
            .high => if (theme == .light) .light_high_contrast else .dark_high_contrast,
        };
    }

    pub fn environmentContrast(self: Scheme) zui.Environment.Contrast {
        return switch (self) {
            .light, .dark => .normal,
            .light_high_contrast, .dark_high_contrast => .high,
        };
    }

    pub fn side(self: Scheme) zui.Environment.Theme {
        return switch (self) {
            .light, .light_high_contrast => .light,
            .dark, .dark_high_contrast => .dark,
        };
    }

    pub fn dialed(self: Scheme) DialedScheme {
        return .{ .side = self.side(), .contrast = contrastDialOf(self.environmentContrast()) };
    }

    /// "dark high contrast".
    pub fn name(self: Scheme) []const u8 {
        return switch (self) {
            .light => "light",
            .dark => "dark",
            .light_high_contrast => "light high contrast",
            .dark_high_contrast => "dark high contrast",
        };
    }
};

pub fn contrastDialOf(contrast: zui.Environment.Contrast) f32 {
    return switch (contrast) {
        .normal => 0,
        .high => 1,
    };
}

pub const DepthSpacing = enum {
    /// At the rules' offsets, for a design that gives its page or neutral.
    offsets,
    /// Equal steps of `Rules.depth_step` in WCAG 2's ratio, for a page the
    /// user chose or one derived from the accent.
    even_contrast,
};

pub const RoleChroma = enum {
    /// Its rule's `chroma_share`, for a design that gives its neutral seed.
    shares,
    /// All of it, held to `carried_chroma_share` of the most sRGB carries
    /// at the role's lightness and hue; the secondary container and its text
    /// keep their shares.
    carried,
};

pub const DialedScheme = struct {
    side: zui.Environment.Theme,
    /// From 0 to 1; resolve holds a value outside at the nearer end.
    contrast: f32,
    depth_spacing: DepthSpacing = .offsets,
    role_chroma: RoleChroma = .shares,

    /// 0.5 is high contrast's.
    pub fn nearerEnd(self: DialedScheme) Scheme {
        return .of(self.side, if (self.contrast >= 0.5) .high else .normal);
    }

    pub fn pageShift(self: DialedScheme) f32 {
        const ends = self.endsOfRules();
        return proportionally(ends.normal.page_shift, ends.high.page_shift, self.contrast);
    }

    /// The WCAG 2 ratio between adjacent `.even_contrast` depths.
    pub fn depthStep(self: DialedScheme) f32 {
        const ends = self.endsOfRules();
        return proportionally(ends.normal.depth_step, ends.high.depth_step, self.contrast);
    }

    /// Each part of the rule lies in proportion between the dial's ends.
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

    pub fn chromaOf(self: DialedScheme, rule: Rule, ramp: Oklch, lightness: f32) f32 {
        const shared = ramp.chroma * rule.chroma_share;
        return switch (self.role_chroma) {
            .shares => shared,
            .carried => @min(shared, carried_chroma_share * oklab.mostChromaInSrgb(lightness, ramp.hue)),
        };
    }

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

pub const carried_chroma_share: f32 = 0.9;

/// Their share of chroma is what sets them apart from the accent's container.
fn keepsItsShareOfChroma(role: ColorRole) bool {
    return role == .secondary_container or role == .on_secondary_container;
}

/// Null for a role that is not a depth. In light every depth above the page
/// is one step up, stopping at white; in dark each is a step above the one
/// below.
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

pub fn lightnessAtDepthSteps(page_lightness: f32, steps: f32, step: f32) f32 {
    const flare = 0.05;
    const page_luminance = page_lightness * page_lightness * page_lightness;
    const luminance = (page_luminance + flare) * std.math.pow(f32, step, steps) - flare;
    return std.math.cbrt(std.math.clamp(luminance, 0, 1));
}

pub fn proportionally(at_normal: f32, at_high: f32, at: f32) f32 {
    return at_normal * (1 - at) + at_high * at;
}

/// A page at this OKLab lightness or above is placed by light's rules, a
/// darker one by dark's: about where black and white body text are equally
/// far from Lc 75.
pub const turn_lightness: f32 = 0.70;
pub const default_light_page_lightness: f32 = 0.979;
pub const default_dark_page_lightness: f32 = 0.185;

pub const Placement = union(enum) {
    /// This far from the page's lightness, held between 0 and 1.
    from_page: f32,
    /// This lightness on the role's ramp, whatever the page.
    on_ramp: f32,
    /// This far from `surface`'s lightness as placed, held between 0 and 1,
    /// so it still shows where white stops `surface`.
    from_surface: f32,
    /// This many `depthStep`s from the page, toward white where positive.
    depth_steps: f32,
};

pub const Rule = struct {
    placement: Placement,
    chroma_share: f32 = 1,
    alpha: f32 = 1,
};

pub const Rules = struct {
    /// Toward white by light's rules, toward black by dark's.
    page_shift: f32,
    /// The WCAG 2 ratio of one `.even_contrast` step: the span of the rules'
    /// depths, `surface_sunken` to the highest, in equal steps.
    depth_step: f32,
    roles: std.EnumArray(ColorRole, Rule),
};

pub fn pageLightnessIn(page_lightness: f32, scheme: DialedScheme) f32 {
    return std.math.clamp(page_lightness + scheme.pageShift(), 0, 1);
}

pub fn lightnessOf(rule: Rule, placed_page_lightness: f32, scheme: DialedScheme) f32 {
    return switch (rule.placement) {
        .from_page => |offset| std.math.clamp(placed_page_lightness + offset, 0, 1),
        .on_ramp => |lightness| lightness,
        .from_surface => |offset| std.math.clamp(lightnessOf(scheme.ruleOf(.surface), placed_page_lightness, scheme) + offset, 0, 1),
        .depth_steps => |steps| lightnessAtDepthSteps(placed_page_lightness, steps, scheme.depthStep()),
    };
}

pub const Shade = struct {
    color: Oklch,
    alpha: f32 = 1,
    /// A pinned role's own color, which `encoded` returns exactly.
    pinned: ?zui.Color = null,

    pub fn ofPinned(given: zui.Color) Shade {
        return .{ .color = oklab.oklchOfColor(given), .alpha = @as(f32, @floatFromInt(given.a)) / 255, .pinned = given };
    }

    /// Brought into sRGB by reducing chroma; an `ExtendedColor` keeps it
    /// linear, unrounded.
    pub fn encoded(self: Shade, comptime Color: type) Color {
        if (self.pinned) |given| return if (Color == zui.ExtendedColor) .fromColor(given) else given;
        const linear = oklab.gamutMappedLinear(self.color);
        if (Color == zui.ExtendedColor) return .linear(linear[0], linear[1], linear[2], self.alpha);
        return zui_color.colorOfLinear(linear, self.alpha);
    }
};

pub const Palette = std.EnumArray(ColorRole, Shade);
pub const PalettesByState = std.EnumArray(WidgetState, Palette);

pub const derived_neutral_share: f32 = 0.05;

pub fn neutralOf(seeds: Seeds) Oklch {
    return seeds.neutral orelse .{ .lightness = seeds.accent.lightness, .chroma = seeds.accent.chroma * derived_neutral_share, .hue = seeds.accent.hue };
}

pub const default_danger_hue: f32 = 27;
pub const default_warning_hue: f32 = 75;
pub const default_success_hue: f32 = 150;
pub const least_status_chroma: f32 = 0.10;
pub const most_status_chroma: f32 = 0.16;

pub fn statusChromaBeside(accent_chroma: f32) f32 {
    return std.math.clamp(accent_chroma, least_status_chroma, most_status_chroma);
}

/// How far each state's layer mixes a fill toward its partner, in OKLab.
pub const hovered_layer: f32 = 0.08;
pub const focused_layer: f32 = 0.10;
pub const pressed_layer: f32 = 0.16;
pub const disabled_alpha: f32 = 0.38;
pub const scrim_alpha_at_no_transparency: f32 = 0.85;

/// Each ramp's hue and chroma, its lightness unused. The status ramps' chroma
/// follows the design's accent seed, whatever accent was chosen.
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

pub fn rampOf(role: ColorRole) Ramp {
    return switch (role) {
        .background, .surface, .surface_raised, .surface_sunken, .surface_overlay, .surface_inverse, .surface_chrome, .surface_alternate, .on_surface, .on_surface_muted, .on_surface_inverse, .on_selection, .outline, .outline_muted, .scrim, .shadow, .rim => .neutral,
        .on_surface_accent, .accent, .on_accent, .accent_container, .on_accent_container, .secondary_container, .on_secondary_container, .selection, .focus => .accent,
        .danger, .on_danger, .danger_container, .on_danger_container => .danger,
        .warning, .on_warning, .warning_container, .on_warning_container => .warning,
        .success, .on_success, .success_container, .on_success_container => .success,
    };
}

/// A `chosen_accent` is placed as it is, its lightness included, in every
/// scheme, before any pair is solved. The scrim's alpha lies between
/// `scrim_alpha_at_no_transparency` and its rule's by `transparency`.
pub fn idlePalette(ramps: std.EnumArray(Ramp, Oklch), placed_page_lightness: f32, scheme: DialedScheme, transparency: f32, chosen_accent: ?zui.Color) Palette {
    var palette: Palette = undefined;
    for (std.enums.values(ColorRole)) |role| {
        const rule = scheme.ruleOf(role);
        palette.set(role, .{ .color = scheme.placedOn(rule, ramps.get(rampOf(role)), placed_page_lightness), .alpha = rule.alpha });
    }
    const scrim = palette.getPtr(.scrim);
    scrim.alpha = proportionally(@max(scrim.alpha, scrim_alpha_at_no_transparency), scrim.alpha, transparency);
    if (chosen_accent) |accent| palette.getPtr(.accent).color = oklab.oklchOfColor(accent);
    return palette;
}

pub fn shadeOnSeed(role: ColorRole, seed: Oklch, placed_page_lightness: f32, scheme: DialedScheme) Shade {
    const rule = scheme.ruleOf(role);
    return .{ .color = scheme.placedOn(rule, seed, placed_page_lightness), .alpha = rule.alpha };
}

/// 1 takes each state layer in full, less keeps the role's pairs passing, and
/// negative moves it toward white or black, away from its partner.
pub const LayerShares = std.EnumArray(ColorRole, f32);

/// Fills move toward their partner by their share of each layer; text, icons
/// and outlines stay. Disabled greys and fades every role but the surfaces,
/// scrim, shadows and rims.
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

pub const ExtraColoring = union(enum) {
    built_in: ColorRole,
    kind: SurfaceKind,
    text_on: SurfaceKind,

    fn partner(self: ExtraColoring) ExtraColoring {
        return switch (self) {
            .built_in => |role| .{ .built_in = partnerOf(role) },
            .kind => |kind| .{ .text_on = kind },
            .text_on => |kind| .{ .kind = kind },
        };
    }
};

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

/// Empty unless the pairs lead from `role` back to it.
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

pub fn awayFrom(own: Oklch, partner: Oklch) Oklch {
    return .{ .lightness = if (own.lightness > partner.lightness) 1 else 0, .chroma = 0, .hue = own.hue };
}

pub fn layered(own: Shade, partner: Oklch, amount: f32) Shade {
    return .{ .color = oklab.mix(own.color, partner, amount), .alpha = own.alpha };
}

pub fn fillIn(own: Shade, partner: Oklch, state: WidgetState) Shade {
    return switch (state) {
        .idle => own,
        .hovered => layered(own, partner, hovered_layer),
        .focused => layered(own, partner, focused_layer),
        .pressed => layered(own, partner, pressed_layer),
        .disabled => disabled(own),
    };
}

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

/// Dark is placed from the same ramps, not inverted: its raised surfaces are
/// lighter than its page. In light every depth above the page stops at white,
/// told apart by its shadow and rim.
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
            .surface_alternate = fromSurface(0.055),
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

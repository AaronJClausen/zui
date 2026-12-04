//! A design's own colors for its roles: which roles it pins in a theme,
//! the checks a design's pins must pass, and an extra role's pin solved
//! with the role it pairs with.

const std = @import("std");
const zui = @import("zui");
const palette = @import("palette.zig");
const contrast = @import("contrast.zig");
const repairs_file = @import("repairs.zig");
const kinds_file = @import("kinds.zig");

const ColorRole = zui.design.ColorRole;
const Design = zui.design.Design;
const Pin = zui.design.Pin;
const PinnedColor = zui.design.PinnedColor;
const Theme = zui.Environment.Theme;
const WidgetState = zui.WidgetState;
const Shade = palette.Shade;
const Repairs = repairs_file.Repairs;
const Repair = repairs_file.Repair;

/// How a role's color is held: placed by the resolver, or pinned, checked
/// or not.
pub const Pinning = enum { free, checked, unchecked };

fn pinningOf(pinned: PinnedColor) Pinning {
    return switch (pinned) {
        .checked => .checked,
        .unchecked => .unchecked,
    };
}

/// True when no pin before `index` names the role it names, so it is the
/// pin a resolve keeps.
fn isFirstPinOfItsRole(pins: []const Pin, index: usize) bool {
    for (pins[0..index]) |earlier| {
        if (std.mem.eql(u8, earlier.role, pins[index].role)) return false;
    }
    return true;
}

/// Each built-in role's pinning in one theme, and the shade of each pinned
/// one.
pub const PinnedRoles = struct {
    pinnings: std.EnumArray(ColorRole, Pinning) = .initFill(.free),
    shades: std.EnumArray(ColorRole, Shade) = .initFill(.{ .color = .{ .lightness = 0, .chroma = 0, .hue = 0 } }),
    /// False when no built-in role is pinned, so nothing need ask.
    any: bool = false,

    pub fn get(self: *const PinnedRoles, role: ColorRole) Pinning {
        return self.pinnings.get(role);
    }

    /// Sets each pinned role of `idle` to its pinned color.
    pub fn applyTo(self: *const PinnedRoles, idle: *palette.Palette) void {
        if (!self.any) return;
        for (std.enums.values(ColorRole)) |role| {
            if (self.get(role) != .free) idle.set(role, self.shades.get(role));
        }
    }

    /// Draws each role pinned `.unchecked` as given in every state.
    pub fn holdUnchecked(self: *const PinnedRoles, layers: *palette.PalettesByState) void {
        if (!self.any) return;
        for (std.enums.values(ColorRole)) |role| {
            if (self.get(role) != .unchecked) continue;
            for (std.enums.values(WidgetState)) |state| layers.getPtr(state).set(role, self.shades.get(role));
        }
    }
};

/// The built-in roles `resolved_design` pins in `theme`: of two pins of one
/// role, the first, and a pin that names no built-in role left out.
pub fn pinnedRolesOf(resolved_design: Design, theme: Theme) PinnedRoles {
    var pinned: PinnedRoles = .{};
    for (resolved_design.pins, 0..) |pin, index| {
        const role = std.meta.stringToEnum(ColorRole, pin.role) orelse continue;
        if (!isFirstPinOfItsRole(resolved_design.pins, index)) continue;
        const color = pin.colorIn(theme == .dark) orelse continue;
        pinned.pinnings.set(role, pinningOf(color));
        pinned.shades.set(role, .ofPinned(color.color()));
        pinned.any = true;
    }
    return pinned;
}

fn namesARole(comptime ExtraRoles: type, name: []const u8) bool {
    if (std.meta.stringToEnum(ColorRole, name) != null) return true;
    return ExtraRoles != void and std.meta.stringToEnum(ExtraRoles, name) != null;
}

/// Records in `repairs` each pin a resolve passes over: one that names no
/// role, or a role an earlier pin named.
pub fn passOverPins(resolved_design: Design, comptime ExtraRoles: type, repairs: *Repairs) void {
    for (resolved_design.pins, 0..) |pin, index| {
        if (!namesARole(ExtraRoles, pin.role) or !isFirstPinOfItsRole(resolved_design.pins, index)) repairs.passed_over_pins.record(pin.role);
    }
}

/// Fails the build on a pin that names no role, a role pinned twice, or an
/// `.unchecked` pin that gives no reason.
pub fn failOnPinsThatDoNotHold(comptime resolved_design: Design, comptime ExtraRoles: type) void {
    comptime {
        const name = resolved_design.name;
        for (resolved_design.pins, 0..) |pin, index| {
            if (!namesARole(ExtraRoles, pin.role)) {
                const not_a_role = if (ExtraRoles == void) "which is not a zui.design.ColorRole" else "which is neither a zui.design.ColorRole nor a role of " ++ @typeName(ExtraRoles);
                @compileError("zui_design: " ++ name ++ " pins `" ++ pin.role ++ "`, " ++ not_a_role);
            }
            if (!isFirstPinOfItsRole(resolved_design.pins, index)) @compileError("zui_design: " ++ name ++ " pins `" ++ pin.role ++ "` twice");
            for ([_]?PinnedColor{ pin.light, pin.dark }) |given| {
                const pinned = given orelse continue;
                if (pinned == .unchecked and pinned.unchecked.reason.len == 0)
                    @compileError("zui_design: " ++ name ++ "'s pin of `" ++ pin.role ++ "` is `.unchecked` but gives no reason");
            }
        }
    }
}

/// A role a design pins `.unchecked`, in one theme, with its color and
/// reason.
pub const UncheckedPin = struct {
    role: []const u8,
    theme: Theme,
    unchecked: zui.design.Unchecked,
};

/// Each `.unchecked` pin of a design, in light then in dark for each pin,
/// as the audit lists them.
pub const UncheckedPins = struct {
    pins: []const Pin,
    index: usize = 0,
    dark_next: bool = false,

    pub fn next(self: *UncheckedPins) ?UncheckedPin {
        while (self.index < self.pins.len) {
            const pin = self.pins[self.index];
            const theme: Theme = if (self.dark_next) .dark else .light;
            if (self.dark_next) self.index += 1;
            self.dark_next = !self.dark_next;
            const pinned = pin.colorIn(theme == .dark) orelse continue;
            if (pinned == .unchecked) return .{ .role = pin.role, .theme = theme, .unchecked = pinned.unchecked };
        }
        return null;
    }
};

/// The `.unchecked` pins of `resolved_design`, each with its reason: the
/// audit lists them as it lists a part's `.unchecked` colors, since no
/// check measures them.
///
/// ```zig
/// var unchecked = zui_design.uncheckedPins(app.design);
/// while (unchecked.next()) |pin| log.info("{s} in {t} is drawn as given: {s}", .{ pin.role, pin.theme, pin.unchecked.reason });
/// ```
pub fn uncheckedPins(resolved_design: Design) UncheckedPins {
    return .{ .pins = resolved_design.pins };
}

/// Each extra role's shade in each state's layer.
pub fn ExtraShades(comptime ExtraRoles: type) type {
    return std.EnumArray(WidgetState, std.EnumArray(ExtraRoles, Shade));
}

/// What an extra role's shades are made from.
pub const ExtraSources = struct {
    palettes: *const palette.PalettesByState,
    kinds: *const kinds_file.ShadesByKind,
    pinned: *const PinnedRoles,
    scheme: palette.Scheme,
    theme: Theme,
};

/// Each extra role's shades, as its coloring gives them, and then each
/// pinned one's. A pinned role takes its own color, and the extra role it
/// pairs with is solved against it, as a built-in role's partner is, its
/// moves recorded in `repairs`; a built-in role it pairs with is shared by
/// every component, so it does not move. Their state layers derive from
/// where they land, and a role pinned `.unchecked` is drawn as given in
/// every state, outside every check.
pub fn extraShadesOf(comptime ExtraRoles: type, resolved_design: Design, sources: ExtraSources, repairs: *Repairs) ExtraShades(ExtraRoles) {
    const colorings = comptime coloringsOf(ExtraRoles);
    var shades: ExtraShades(ExtraRoles) = undefined;
    for (std.enums.values(WidgetState)) |state| {
        const layer = shades.getPtr(state);
        for (std.enums.values(ExtraRoles)) |role| layer.set(role, kinds_file.extraShadeIn(colorings.get(role), state, sources.palettes, sources.kinds));
    }
    var pinnings: std.EnumArray(ExtraRoles, Pinning) = .initFill(.free);
    var any = false;
    for (resolved_design.pins, 0..) |pin, index| {
        const role = std.meta.stringToEnum(ExtraRoles, pin.role) orelse continue;
        if (!isFirstPinOfItsRole(resolved_design.pins, index)) continue;
        const color = pin.colorIn(sources.theme == .dark) orelse continue;
        pinnings.set(role, pinningOf(color));
        shades.getPtr(.idle).set(role, .ofPinned(color.color()));
        any = true;
    }
    if (!any) return shades;

    const Pairs = ExtraPairs(ExtraRoles);
    const pairs: Pairs = .{ .idle = shades.getPtr(.idle), .built_in_idle = sources.palettes.getPtrConst(.idle), .pinnings = &pinnings, .built_in_pinned = sources.pinned };
    var touched: std.EnumSet(ExtraRoles) = .initEmpty();
    for (comptime extraPairsOf(ExtraRoles)) |pair| pairs.solve(pair, sources.scheme, &touched, repairs);

    const contrast_setting = sources.scheme.environmentContrast();
    var touched_roles = touched.iterator();
    while (touched_roles.next()) |role| {
        const own = shades.get(.idle).get(role);
        if (pinnings.get(role) == .unchecked) {
            for (std.enums.values(WidgetState)) |state| shades.getPtr(state).set(role, own);
            continue;
        }
        const coloring = colorings.get(role);
        if (!isLayeredColoring(coloring)) {
            for (std.enums.values(WidgetState)) |state| shades.getPtr(state).set(role, palette.foregroundIn(own, state));
            continue;
        }
        const partner = pairs.layerPartnerOf(role, coloring, sources.kinds);
        const share = if (partner.tier) |tier| contrast.layerShareOf(own, partner.color, tier.target(contrast_setting)) else 1;
        for (std.enums.values(WidgetState)) |state| shades.getPtr(state).set(role, palette.fillAtShareIn(own, partner.color, share, state));
    }
    return shades;
}

fn coloringsOf(comptime ExtraRoles: type) std.EnumArray(ExtraRoles, palette.ExtraColoring) {
    var colorings: std.EnumArray(ExtraRoles, palette.ExtraColoring) = undefined;
    for (std.enums.values(ExtraRoles)) |role| colorings.set(role, palette.extraColoringOf(ExtraRoles, role));
    return colorings;
}

fn isLayeredColoring(coloring: palette.ExtraColoring) bool {
    return switch (coloring) {
        .built_in => |role| palette.isLayered(role),
        .kind => true,
        .text_on => false,
    };
}

fn tierOfColoring(coloring: palette.ExtraColoring) ?contrast.Tier {
    return switch (coloring) {
        .built_in => |role| contrast.tierOf(role),
        .kind => null,
        .text_on => .text,
    };
}

/// The built-in role a repair names for an extra role colored as
/// `coloring`.
fn builtInRoleOfColoring(coloring: palette.ExtraColoring) ColorRole {
    return switch (coloring) {
        .built_in => |role| role,
        .kind => |kind| kinds_file.roleOf(kind) orelse .surface,
        .text_on => |kind| if (kinds_file.roleOf(kind)) |role| palette.partnerOf(role) else .on_surface,
    };
}

fn ExtraSide(comptime ExtraRoles: type) type {
    return union(enum) { extra: ExtraRoles, built_in: ColorRole };
}

fn ExtraPair(comptime ExtraRoles: type) type {
    return struct { foreground: ExtraSide(ExtraRoles), background: ExtraSide(ExtraRoles), tier: contrast.Tier };
}

fn pairedSideOf(comptime ExtraRoles: type, comptime role: ExtraRoles) ?ExtraSide(ExtraRoles) {
    if (!@hasDecl(ExtraRoles, "zuiPairs") or !@hasField(@TypeOf(ExtraRoles.zuiPairs), @tagName(role))) return null;
    const paired_name = @tagName(@field(ExtraRoles.zuiPairs, @tagName(role)));
    return if (@hasField(ColorRole, paired_name)) .{ .built_in = @field(ColorRole, paired_name) } else .{ .extra = @field(ExtraRoles, paired_name) };
}

fn tierOfSide(comptime ExtraRoles: type, comptime side: ExtraSide(ExtraRoles)) ?contrast.Tier {
    return switch (side) {
        .built_in => |role| contrast.tierOf(role),
        .extra => |role| tierOfColoring(palette.extraColoringOf(ExtraRoles, role)),
    };
}

/// Every pair of an extra role and the role it pairs with where one of
/// them has a tier, listed once, by its foreground where the background's
/// own pair is that foreground.
fn extraPairsOf(comptime ExtraRoles: type) []const ExtraPair(ExtraRoles) {
    comptime {
        var pairs: []const ExtraPair(ExtraRoles) = &.{};
        for (std.enums.values(ExtraRoles)) |role| {
            const partner = pairedSideOf(ExtraRoles, role) orelse continue;
            const own: ExtraSide(ExtraRoles) = .{ .extra = role };
            if (tierOfSide(ExtraRoles, own)) |tier| {
                pairs = pairs ++ .{ExtraPair(ExtraRoles){ .foreground = own, .background = partner, .tier = tier }};
            } else if (tierOfSide(ExtraRoles, partner)) |tier| {
                const listed_by_partner = partner == .extra and if (pairedSideOf(ExtraRoles, partner.extra)) |back| back == .extra and back.extra == role else false;
                if (!listed_by_partner) pairs = pairs ++ .{ExtraPair(ExtraRoles){ .foreground = partner, .background = own, .tier = tier }};
            }
        }
        return pairs;
    }
}

fn ExtraPairs(comptime ExtraRoles: type) type {
    return struct {
        const Self = @This();
        const Side = ExtraSide(ExtraRoles);
        const colorings = coloringsOf(ExtraRoles);

        idle: *std.EnumArray(ExtraRoles, Shade),
        built_in_idle: *const palette.Palette,
        pinnings: *const std.EnumArray(ExtraRoles, Pinning),
        built_in_pinned: *const PinnedRoles,

        fn shadeOf(self: Self, side: Side) Shade {
            return switch (side) {
                .extra => |role| self.idle.get(role),
                .built_in => |role| self.built_in_idle.get(role),
            };
        }

        fn pinningOfSide(self: Self, side: Side) Pinning {
            return switch (side) {
                .extra => |role| self.pinnings.get(role),
                .built_in => |role| self.built_in_pinned.get(role),
            };
        }

        fn isPinnedExtra(self: Self, side: Side) bool {
            return side == .extra and self.pinnings.get(side.extra) != .free;
        }

        fn movable(self: Self, side: Side) ?*Shade {
            return switch (side) {
                .extra => |role| if (self.pinnings.get(role) == .free) self.idle.getPtr(role) else null,
                .built_in => null,
            };
        }

        fn repairFor(side: Side) struct { ColorRole, ?[]const u8 } {
            return switch (side) {
                .extra => |role| .{ builtInRoleOfColoring(colorings.get(role)), @tagName(role) },
                .built_in => |role| .{ role, null },
            };
        }

        fn solve(self: Self, pair: ExtraPair(ExtraRoles), scheme: palette.Scheme, touched: *std.EnumSet(ExtraRoles), repairs: *Repairs) void {
            if (!self.isPinnedExtra(pair.foreground) and !self.isPinnedExtra(pair.background)) return;
            for ([_]Side{ pair.foreground, pair.background }) |side| if (side == .extra) touched.insert(side.extra);
            const foreground_pinning = self.pinningOfSide(pair.foreground);
            const background_pinning = self.pinningOfSide(pair.background);
            if (foreground_pinning == .unchecked or background_pinning == .unchecked) return;
            const target = pair.tier.target(scheme.environmentContrast());
            const before: contrast.Contrast = .ofShades(self.shadeOf(pair.foreground).color, self.shadeOf(pair.background).color);
            if (before.meets(target)) return;
            const foreground_role, const foreground_name = repairFor(pair.foreground);
            const background_role, const background_name = repairFor(pair.background);
            var repair: Repair = .{
                .foreground = foreground_role,
                .background = background_role,
                .foreground_name = foreground_name,
                .background_name = background_name,
                .scheme = scheme,
                .target = target,
                .before = before,
                .foreground_pinned = foreground_pinning != .free,
                .background_pinned = background_pinning != .free,
            };
            if (self.movable(pair.foreground)) |foreground| {
                foreground.pinned = null;
                repair.foreground_moved = contrast.moveAlone(&foreground.color, self.shadeOf(pair.background).color, .foreground, target, &repair.kind);
            } else if (self.movable(pair.background)) |background| {
                background.pinned = null;
                repair.background_moved = contrast.moveAlone(&background.color, self.shadeOf(pair.foreground).color, .background, target, &repair.kind);
            } else {
                repair.kind = .pinned;
            }
            repairs.record(repair);
        }

        const LayerPartner = struct { color: zui.design.Oklch, tier: ?contrast.Tier };

        /// What a fill's state layers move toward: the role it pairs
        /// with, or a kind's regular text, and that one's tier.
        fn layerPartnerOf(self: Self, role: ExtraRoles, coloring: palette.ExtraColoring, kind_shades: *const kinds_file.ShadesByKind) LayerPartner {
            inline for (comptime std.enums.values(ExtraRoles)) |candidate| {
                if (candidate == role) if (comptime pairedSideOf(ExtraRoles, candidate)) |side| {
                    return .{ .color = self.shadeOf(side).color, .tier = comptime tierOfSide(ExtraRoles, side) };
                };
            }
            return switch (coloring) {
                .kind => |kind| .{ .color = kind_shades[kind.index()].text.get(.regular).color, .tier = .text },
                .built_in => |built_in| .{ .color = self.built_in_idle.get(palette.partnerOf(built_in)).color, .tier = contrast.tierOf(palette.partnerOf(built_in)) },
                .text_on => unreachable,
            };
        }
    };
}

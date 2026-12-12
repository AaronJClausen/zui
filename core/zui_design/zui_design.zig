//! The default maker of `zui.design.Tokens`: the user's preferences, from
//! the environment and their choices in the application, resolved against
//! a `zui.design.Design` when one of them changes, never during a frame.
//!
//! ```zig
//! const preferences: zui_design.Preferences = .from(ui.environment(), app.choices);
//! if (!std.meta.eql(preferences, app.preferences)) {
//!     app.preferences = preferences;
//!     _ = zui_design.resolve(app.design, preferences, &app.tokens);
//! }
//! ```

const std = @import("std");
const zui = @import("zui");
const palette = @import("palette.zig");
const oklab = @import("oklab.zig");
const contrast = @import("contrast.zig");
const repairs_file = @import("repairs.zig");
const color_adjustment = @import("color_adjustment.zig");
const distinguish = @import("distinguish.zig");
const audit_file = @import("audit.zig");
const permutations_file = @import("permutations.zig");
const default_file = @import("default.zig");
const elevation = @import("elevation.zig");
const categories_file = @import("categories.zig");
const kinds_file = @import("kinds.zig");
const settings_file = @import("settings.zig");
const pins_file = @import("pins.zig");
const page_file = @import("page.zig");
const materials_file = @import("materials.zig");

const design = zui.design;
const Design = design.Design;
const CornerSize = design.CornerSize;
const ControlSize = design.ControlSize;
const Factors = design.Factors;
const Target = design.Target;
const TypeRole = design.TypeRole;

/// zui's own design, which a design language or an application starts
/// from.
pub const default = default_file.default;

/// The adjustment the user chose to hold the status roles apart: the
/// `red_green_*` ones move danger toward orange and success to azure;
/// `blue_yellow` and `monochrome` hold them further apart in lightness;
/// `off` leaves the design's.
pub const ColorAdjustment = color_adjustment.ColorAdjustment;

/// What the user chose in the application: the look, as factors, and the
/// needs. Each need the system also reports is null while it follows the
/// system's, and the user's value while they fix it; set back to null, it
/// follows the system's again, whatever the system says by then.
///
/// ```zig
/// zui_design.choose(&app.choices, app.design.factors, .spacing, .compact);
/// zui_design.choose(&app.choices, app.design.factors, .theme, .dark); // fixed by the user
/// zui_design.choose(&app.choices, app.design.factors, .theme, null); // the system's again
/// const preferences: zui_design.Preferences = .from(ui.environment(), app.choices);
/// ```
///
/// A need the environment gains joins as a field here and in
/// `Preferences`, and its description in `settings`, which says what it
/// follows; a field without a description fails the build.
pub const Choices = struct {
    /// Null for the design's presets.
    factors: ?Factors = null,
    /// The page as it is, which decides the theme by its lightness; null
    /// for the design's page in the theme. Choosing a theme writes it null.
    page: ?zui.Color = null,
    theme: ?zui.Environment.Theme = null,
    /// The contrast dial, from 0, normal contrast, to 1, high; null
    /// follows the system's, 0 at `.normal` and 1 at `.high`.
    contrast: ?f32 = null,
    /// The transparency dial, from 0, every surface opaque, to 1, all the
    /// design's materials allow; null follows the system's, 0 where it asks
    /// for reduced transparency and 1 where it does not.
    transparency: ?f32 = null,
    text_scale: ?f32 = null,
    /// Core's motion and the widgets read reduced motion from
    /// `ui.environment()`, not from the preferences, so an application
    /// that fixes it also sends the user's value to the environment as a
    /// `zui.EnvironmentChange` in its next record, and the system's
    /// again when it is set back to null.
    reduced_motion: ?bool = null,
    pointer: ?design.Pointer = null,
    color_adjustment: ColorAdjustment = .off,
};

/// Everything a resolve reads besides the design. Two are equal when
/// `std.meta.eql` says so, which is when the tokens need resolving again.
pub const Preferences = struct {
    /// Null for the design's presets.
    factors: ?Factors = null,
    /// The page the user chose, null for the design's page in `theme`.
    page: ?zui.Color = null,
    /// A chosen page's own side of the turn, whatever `Choices.theme` says.
    theme: zui.Environment.Theme = .light,
    /// The contrast dial: 0 for normal contrast's rules and targets, 1 for
    /// high contrast's, and each in proportion between. A resolve takes a
    /// value outside at the nearer end, and fails to compile on one at
    /// comptime.
    contrast: f32 = 0,
    /// The transparency dial: how much of the design's materials is drawn,
    /// less as contrast rises and none at a contrast of 1. A resolve takes a
    /// value outside 0 to 1 at the nearer end, and fails to compile on one
    /// at comptime.
    transparency: f32 = 1,
    /// What text is multiplied by, 1 at the user's normal size, whatever
    /// the text size factor.
    text_scale: f32 = 1,
    /// Read by no resolve: core's motion reads the environment's.
    reduced_motion: bool = false,
    /// `.coarse` raises every target floor and control height to a
    /// finger's.
    pointer: design.Pointer = .fine,
    /// The environment's accent, drawn while `factors.accent` is null.
    system_accent: ?zui.Color = null,
    color_adjustment: ColorAdjustment = .off,

    /// The user's `choices`, each need left null following the system
    /// as its description in `settings` says.
    ///
    /// ```zig
    /// const preferences: zui_design.Preferences = .from(ui.environment(), .{ .theme = .dark });
    /// ```
    pub fn from(environment: *const zui.Environment, choices: Choices) Preferences {
        var preferences: Preferences = .{ .factors = choices.factors };
        inline for (comptime needFieldNames()) |name| {
            const chosen = @field(choices, name);
            @field(preferences, name) = if (@typeInfo(@TypeOf(chosen)) != .optional)
                chosen
            else if (chosen) |fixed|
                fixed
            else if (comptime @field(settings, name).follows_system) |follow|
                follow(environment) orelse @field(Preferences{}, name)
            else
                @field(Preferences{}, name);
        }
        preferences.system_accent = (comptime settings.accent.follows_system.?)(environment);
        if (preferences.page) |page| preferences.theme = themeOfPage(page);
        return preferences;
    }

    fn needFieldNames() []const []const u8 {
        comptime {
            settings_file.checkDescribed(@TypeOf(settings));
            var names: []const []const u8 = &.{};
            for (std.meta.fieldNames(Choices)) |name| {
                if (!std.mem.eql(u8, name, "factors")) names = names ++ .{name};
            }
            return names;
        }
    }
};

/// A setting a panel offers: a factor, a need, or a name read from them.
pub const Setting = settings_file.Setting;
/// The control a setting is drawn as.
pub const SettingKind = settings_file.SettingKind;
/// Whether a setting is of the look or a need.
pub const SettingGroup = settings_file.SettingGroup;
/// What a setting is, as data a panel draws it from.
pub const SettingDescription = settings_file.SettingDescription;
/// Each `Setting`'s description, as a field of its name.
pub const settings = settings_file.settings;
/// A setting's value, without the `?` of its choice.
pub const ValueOf = settings_file.ValueOf;
/// `setting`'s description in `settings`.
pub const descriptionOf = settings_file.descriptionOf;
/// What `choose` takes for a setting.
pub const ChoiceOf = settings_file.ChoiceOf;
/// Writes one setting into the user's choices.
pub const choose = settings_file.choose;
/// The density the factors make, or null.
pub const densityOf = settings_file.densityOf;
/// The index of the design among `designs` whose presets `factors` equals,
/// `last_chosen` first, or null, shown as "Custom".
///
/// ```zig
/// const shown = zui_design.designIndexOf(app.choices.factors orelse app.design.factors, &offered, app.design_index);
/// ```
pub const designIndexOf = settings_file.designIndexOf;
/// The spacing and text size each density names.
pub const density_factors = settings_file.density_factors;
/// Fails the build on a field of `zui.design.Factors` or of `Choices`
/// that `Settings` has no field for.
pub const checkDescribed = settings_file.checkDescribed;

/// The theme a page of `page`'s color is drawn as: light at OKLab L 0.70
/// or above, dark below.
///
/// ```zig
/// const shown_theme = if (app.choices.page) |page| zui_design.themeOfPage(page) else app.choices.theme;
/// ```
pub fn themeOfPage(page: zui.Color) zui.Environment.Theme {
    return page_file.sideOf(oklab.oklchOfColor(page).lightness);
}

/// `resolved_design`'s page in `theme` as a color, the first choice a
/// page setting offers.
pub fn pageColorOf(resolved_design: Design, theme: zui.Environment.Theme) zui.Color {
    const page_shade: palette.Shade = .{ .color = pageOf(resolved_design, theme) };
    return page_shade.encoded(zui.Color);
}

/// What a resolve changed from its design to meet a target.
pub const Repairs = repairs_file.Repairs;
/// One pair a resolve moved, with its contrast before and the lightness
/// it took.
pub const Repair = repairs_file.Repair;
/// The pins a resolve passed over, by their roles' names.
pub const PassedOverPins = repairs_file.PassedOverPins;

/// The `.unchecked` pins of a design, each with its reason, as the audit
/// lists them.
pub const uncheckedPins = pins_file.uncheckedPins;
/// Each `.unchecked` pin of a design in turn.
pub const UncheckedPins = pins_file.UncheckedPins;
/// A role a design pins `.unchecked` in one theme, with its reason.
pub const UncheckedPin = pins_file.UncheckedPin;

/// Writes every field of `tokens`, a `*zui.design.Tokens(Ui, ExtraRoles)`,
/// from `resolved_design` under `preferences`, allocating nothing. It runs
/// at comptime too, which checks a static design during the build.
///
/// Every color is placed from `preferences.page`, else the design's page in
/// `preferences.theme` (`pageOf`): a page at L 0.70 or above by light's
/// rules, a darker one by dark's, and high contrast moves the page toward
/// white or black. A chosen page on whose surfaces no text meets its target
/// moves away from the text, keeping its side, until text does, and the
/// move is returned in `Repairs` as a `.page` repair. The
/// surfaces, their text and outlines, and the containers lie at offsets
/// from the page's lightness, the neutral ones on its hue and chroma; the
/// fills and the text on them lie at a lightness of their own on their
/// seed's tonal ramp, whose own lightness is not read. Every rule, the
/// page's move among them, and every target lies in proportion between
/// normal contrast's, at `preferences.contrast` 0, and high contrast's, at
/// 1. At comptime a design whose light page is below L 0.70, or whose dark
/// page is not, fails to compile. An extra role is colored as `extraColoringOf` says.
///
/// Each of `Design.pins` gives its role, in the page's theme, its own
/// color, which no repair moves: the role it pairs with is solved against
/// it, and its state layers derive from it. A pin `.unchecked` is drawn as
/// given in every state and checked against nothing, and the status fill
/// it pins is not held apart from the others. A pair whose pins keep it
/// from its target is returned in `Repairs` as `.pinned`. At comptime a
/// pin that names no role, a role pinned twice, an `.unchecked` pin with
/// no reason, and every repair a pin needs fail to compile; at run time
/// the first two are passed over, and listed in `Repairs.passed_over_pins`.
///
/// Every pair of `checked_pairs` is moved in lightness until it meets its
/// target in APCA and WCAG 2, then each pair of status fills is moved
/// apart until they differ in lightness under every simulated color
/// vision, and the returned `Repairs` lists each move.
/// At comptime a move the design's own seeds or pages need at either end
/// of the contrast dial is a compile error that names the lightness that
/// passes; one a chosen accent, a chosen page, a chosen color vision or a
/// contrast between the ends needs is repaired.
///
/// `Design.materials` gives `surface_chrome` and `surface_overlay` an
/// alpha of 1 − (1 − alpha) × transparency × (1 − contrast), and the text
/// drawn on them is moved in lightness until it meets its target over black
/// and over white, whatever lies beneath. An alpha too low for any text is
/// raised, and the raise returned in `Repairs` as `.material`, which never
/// fails to compile.
///
/// Each `Elevation` is one shadow, the `shadow` role at the level's alpha,
/// and a rim in the `rim` role, from `elevation_levels`.
///
/// The look is `preferences.factors`, or the design's presets where it is
/// null; at comptime a design whose `factors.corner_radius` is not its
/// `shapes`' control's fails to compile. The accent is the factors', else
/// `system_accent`, else the seed's.
///
/// Spacing, control heights and icon sizes are the design's
/// `Design.spacing` at the spacing step, and a part that draws text pads
/// by its tiers times half of `text_scale` past 1 added to 1. Past a
/// `text_scale` of 1 a control is as tall as its line of text and the room
/// its height leaves around one at 1, scaled as that padding is. No spacing
/// lowers the target floors, `pointer_floor` and `touch_floor`, or
/// narrows `focus_ring_width`; the outlines and the ring are as wide as
/// `borderWidthsOf` makes `border_width`. Every shape role moves from its size in
/// `shapes` by as many steps as `corner_radius` is from the control's,
/// held at `square` and `bubble`, in `corner_shape`.
///
/// Each type role is a step of the design's modular scale from body text,
/// in the typeface of `factors.face` where the design gives
/// `type.typefaces`, sized in each font whose face is given so its
/// x-height is the design's (`bodySizeIn`), multiplied by the text size's
/// factor and by `text_scale` to a power of 1 up to `body`, falling to
/// 0.5 at `display`. Its line height is `lineHeightFor` and its letter
/// spacing `trackingFor` its size. The measure is 66 characters of half
/// the body size.
///
/// Each of `Design.categories` takes the accent's rules for its fill, its
/// container and the text on each, on its own hue and chroma, and each
/// text is moved until it meets its target on its fill or container, as a
/// role's is, the move returned in `Repairs` with its category. The
/// categories are not held apart from one another under a color adjustment:
/// what each marks is named in text beside it.
///
/// The motion is the design's as it declares it: under reduced motion
/// `zui.motion.tween` and `zui.motion.spring` land at once by themselves.
/// The icons are the design's icon font and its codepoints, when it gives
/// both.
///
/// ```zig
/// var tokens: zui.design.Tokens(Ui, void) = .{};
/// _ = zui_design.resolve(app.design, .from(ui.environment(), app.choices), &tokens);
///
/// const dark_tokens = comptime dark: {
///     var resolved: zui.design.Tokens(Ui, void) = .{};
///     _ = zui_design.resolve(app.design, .{ .theme = .dark }, &resolved);
///     break :dark resolved;
/// };
/// ```
pub fn resolve(resolved_design: Design, preferences: Preferences, tokens: anytype) Repairs {
    @setEvalBranchQuota(4_000_000);
    if (@inComptime()) failOnPresetsTheShapesContradict(resolved_design);
    if (@inComptime()) failOnPagesAcrossTheTurn(resolved_design);
    if (@inComptime()) failOffTheDial("contrast", preferences.contrast);
    if (@inComptime()) failOffTheDial("transparency", preferences.transparency);
    if (@inComptime()) materials_file.failOnMaterialsOutOfRange(resolved_design);
    const ExtraRoles = ExtraRolesOf(@TypeOf(tokens));
    var repairs: Repairs = .{};
    if (@inComptime()) pins_file.failOnPinsThatDoNotHold(resolved_design, ExtraRoles) else pins_file.passOverPins(resolved_design, ExtraRoles, &repairs);
    const factors = preferences.factors orelse resolved_design.factors;
    const placed_page = placedPageOf(resolved_design, preferences, &repairs);
    const palettes = palettesOn(resolved_design, preferences, placed_page, &repairs);
    const category_shades = categoryShadesOf(resolved_design.categories, placed_page, &repairs);
    const kind_shades = kindShadesOf(resolved_design, preferences, placed_page, &palettes, &category_shades, &repairs);
    const theme = pinsThemeOf(preferences, placed_page);
    const pinned = pins_file.pinnedRolesOf(resolved_design, theme);
    const extra_shades = if (ExtraRoles == void) {} else pins_file.extraShadesOf(ExtraRoles, resolved_design, .{
        .palettes = &palettes,
        .kinds = &kind_shades,
        .pinned = &pinned,
        .scheme = placed_page.scheme,
        .theme = theme,
    }, &repairs);
    writeColors(&palettes, &extra_shades, tokens);
    writeCategories(&category_shades, tokens);
    writeKinds(&kind_shades, tokens);
    elevation.write(palettes.get(.idle), placed_page.scheme, tokens);
    materials_file.writeBlurRadii(resolved_design.materials, palettes.getPtrConst(.idle), tokens);
    if (@inComptime()) failOnRepairsTheDesignNeeds(resolved_design, preferences, &repairs);
    const lengths = resolved_design.spacing.get(factors.spacing);
    tokens.spacing = lengths.space;
    tokens.text_padding_scale = 1 + (preferences.text_scale - 1) / 2;
    writeTextStyles(resolved_design.type, factors, preferences.text_scale, tokens);
    const corner_steps = @as(i8, @intFromEnum(factors.corner_radius)) - @intFromEnum(resolved_design.shapes.get(.control));
    for (std.enums.values(design.ShapeRole)) |role| {
        const size = cornerSizeMovedBy(resolved_design.shapes.get(role), corner_steps);
        tokens.corner_radii.set(role, .all(cornerRadiusOf(size, factors.spacing)));
        tokens.corner_shapes.set(role, factors.corner_shape);
    }
    tokens.target_floors = targetFloorsFor(preferences.pointer);
    const control_line_at_one = tallestControlLine(resolved_design.type, factors, 1);
    const control_line = tallestControlLine(resolved_design.type, factors, preferences.text_scale);
    for (std.enums.values(ControlSize)) |size| {
        const spaced_height = lengths.control_heights.get(size);
        const least_height = if (preferences.pointer == .coarse) @max(spaced_height, touch_floor) else spaced_height;
        const room_around_line = @max(spaced_height - control_line_at_one, 0) * tokens.text_padding_scale;
        const height = if (preferences.text_scale > 1) @max(least_height, @round(control_line + room_around_line)) else least_height;
        tokens.control_heights.set(size, height);
        tokens.control_height_growth.set(size, height - least_height);
        tokens.icon_sizes.set(size, lengths.icon_sizes.get(size));
    }
    const border_widths = borderWidthsOf(factors.border_width, placed_page.scheme.contrast);
    tokens.outline_width = border_widths.outline;
    tokens.state_outline_width = border_widths.state_outline;
    tokens.focus_ring_width = border_widths.focus_ring;
    tokens.focus_ring_offset = focus_ring_offset;
    tokens.measure = measure_characters * average_character_width * tokens.text_styles.get(.body).size;
    tokens.motion = resolved_design.motion;
    writeIcons(resolved_design, tokens);
    return repairs;
}

/// A design with an icon font but no icons, or icons but no font, draws
/// none; resolved at comptime, it fails to compile.
fn writeIcons(resolved_design: Design, tokens: anytype) void {
    const font = resolved_design.type.fonts.icons;
    if (@inComptime()) failOnHalfAnIconFont(resolved_design);
    if (font != null and resolved_design.icons != null) {
        tokens.icon_font = font;
        tokens.icon_codepoints = resolved_design.icons.?.codepoints;
    } else {
        tokens.icon_font = null;
    }
}

fn failOnHalfAnIconFont(resolved_design: Design) void {
    if (resolved_design.type.fonts.icons != null and resolved_design.icons == null)
        @compileError("zui_design: " ++ resolved_design.name ++ " names an icon font in type.fonts.icons but gives no icons, each zui.design.Icon's codepoint in it");
    if (resolved_design.icons != null and resolved_design.type.fonts.icons == null)
        @compileError("zui_design: " ++ resolved_design.name ++ " gives icons but names no icon font in type.fonts.icons to draw them in");
}

fn failOffTheDial(comptime name: []const u8, dial: f32) void {
    if (!(dial >= 0 and dial <= 1))
        @compileError(std.fmt.comptimePrint("zui_design: Preferences.{s} is {d}; a dial is from 0 to 1", .{ name, dial }));
}

/// `contrast_dial` held at the nearer end when it is outside 0 to 1, and
/// at 1, the end that asks more, when it is not a number.
fn contrastDialIn(contrast_dial: f32) f32 {
    if (std.math.isNan(contrast_dial)) return 1;
    return std.math.clamp(contrast_dial, 0, 1);
}

/// `transparency_dial` held at the nearer end when it is outside 0 to 1,
/// and at 0, the opaque end, when it is not a number.
fn transparencyDialIn(transparency_dial: f32) f32 {
    if (std.math.isNan(transparency_dial)) return 0;
    return std.math.clamp(transparency_dial, 0, 1);
}

fn failOnPagesAcrossTheTurn(resolved_design: Design) void {
    const turn = hundredths(palette.turn_lightness);
    if (resolved_design.bases.light_page) |page| if (page.lightness < palette.turn_lightness)
        @compileError("zui_design: " ++ resolved_design.name ++ "'s light page is L " ++ hundredths(page.lightness) ++ ", darker than the turn at L " ++ turn ++ "; give a light page at L " ++ turn ++ " or above");
    if (resolved_design.bases.dark_page) |page| if (page.lightness >= palette.turn_lightness)
        @compileError("zui_design: " ++ resolved_design.name ++ "'s dark page is L " ++ hundredths(page.lightness) ++ ", at or above the turn at L " ++ turn ++ "; give a dark page below L " ++ turn);
}

fn hundredths(comptime value: f32) []const u8 {
    const whole: u32 = @intFromFloat(@round(value * 100));
    return std.fmt.comptimePrint("{d}.{d:0>2}", .{ whole / 100, whole % 100 });
}

fn failOnPresetsTheShapesContradict(resolved_design: Design) void {
    const preset = resolved_design.factors.corner_radius;
    const control = resolved_design.shapes.get(.control);
    if (preset != control)
        @compileError("zui_design: " ++ resolved_design.name ++ "'s factors.corner_radius is ." ++ @tagName(preset) ++ ", but its shapes.control is ." ++ @tagName(control) ++ "; give the control the size its factors preset");
}

/// The accent drawn: the factors', else the system's; null for the seed's.
fn chosenAccentOf(resolved_design: Design, preferences: Preferences) ?zui.Color {
    const factors = preferences.factors orelse resolved_design.factors;
    return factors.accent orelse preferences.system_accent;
}

fn isBetweenItsEnds(dial: f32) bool {
    return dial > 0 and dial < 1;
}

fn failOnRepairsTheDesignNeeds(resolved_design: Design, preferences: Preferences, repairs: *const Repairs) void {
    const between_the_dials_ends = isBetweenItsEnds(preferences.contrast) or isBetweenItsEnds(preferences.transparency);
    if (between_the_dials_ends or preferences.page != null) return;
    for (repairs.slice()) |repair| {
        const moves_chosen_accent = chosenAccentOf(resolved_design, preferences) != null and repair.category == null and
            (palette.rampOf(repair.foreground) == .accent or palette.rampOf(repair.background) == .accent);
        const adapts_to_chosen_color_adjustment = repair.nearest != null and preferences.color_adjustment != .off;
        if (moves_chosen_accent or adapts_to_chosen_color_adjustment or repair.kind == .material) continue;
        @compileError(switch (repair.kind) {
            .contrast, .page => repairMessage(resolved_design.name, repair),
            .color_adjustment, .needs_non_color_cue => separationMessage(resolved_design.name, repair),
            .pinned => pinnedMessage(resolved_design.name, repair),
            .material => unreachable,
        });
    }
}

/// "zui_design: demo.design's danger and success are 0.08 apart in
/// lightness under deuteranopia in light, need 0.15; success at L 0.61
/// passes"
fn separationMessage(comptime design_name: []const u8, comptime repair: Repair) []const u8 {
    const measured = separationMeasured(design_name, repair);
    if (repair.kind == .needs_non_color_cue) return measured ++ "; no lightness of either keeps its contrast, so they need a cue that is not color";
    const moved_role, const move = if (repair.foreground_moved) |move| .{ repair.foreground, move } else .{ repair.background, repair.background_moved.? };
    return std.fmt.comptimePrint("{s}; {t} at L {s} passes", .{ measured, moved_role, hundredthsPast(move) });
}

fn separationMeasured(comptime design_name: []const u8, comptime repair: Repair) []const u8 {
    const nearest = repair.nearest.?;
    return std.fmt.comptimePrint("zui_design: {s}'s {t} and {t} are {s} apart in lightness under {s} in {s}, need {s}", .{
        design_name,               repair.foreground,    repair.background,                                                          distinguish.flooredHundredths(nearest.lightness_difference),
        nearest.deficiency.name(), repair.scheme.name(), distinguish.flooredHundredths(color_adjustment.least_lightness_difference),
    });
}

/// "zui_design: demo.design's on_danger on danger is Lc 73 in light, needs
/// 75; on_danger at L 1.00 passes"
fn repairMessage(comptime design_name: []const u8, comptime repair: Repair) []const u8 {
    const fmt = std.fmt.comptimePrint;
    const foreground = foregroundNameOf(repair);
    const background = backgroundNameOf(repair);
    const passing = if (repair.foreground_moved != null and repair.background_moved != null)
        fmt("{s} at L {s} and {s} at L {s} pass", .{ foreground, hundredthsPast(repair.foreground_moved.?), background, hundredthsPast(repair.background_moved.?) })
    else if (repair.foreground_moved) |move|
        fmt("{s} at L {s} passes", .{ foreground, hundredthsPast(move) })
    else
        fmt("{s} at L {s} passes", .{ background, hundredthsPast(repair.background_moved.?) });
    return fmt("{s}; {s}", .{ contrastMeasured(design_name, repair), passing });
}

/// "zui_design: demo.design's on_brand on brand is Lc 58 in light, needs
/// 75, and both are pinned; give one another color, or mark its pin
/// `.unchecked` with its reason"
fn pinnedMessage(comptime design_name: []const u8, comptime repair: Repair) []const u8 {
    const measured = if (repair.nearest != null) separationMeasured(design_name, repair) else contrastMeasured(design_name, repair);
    const remedy = "mark its pin `.unchecked` with its reason";
    if (repair.foreground_pinned and repair.background_pinned) return measured ++ ", and both are pinned; give one another color, or " ++ remedy;
    const pinned, const other = if (repair.foreground_pinned) .{ foregroundNameOf(repair), backgroundNameOf(repair) } else .{ backgroundNameOf(repair), foregroundNameOf(repair) };
    const why = if (repair.foreground_moved != null or repair.background_moved != null)
        "no lightness of " ++ other ++ " passes with it"
    else
        other ++ ", which every component shares, does not move for it";
    return measured ++ "; " ++ pinned ++ " is pinned, and " ++ why ++ "; give " ++ pinned ++ " another color, or " ++ remedy;
}

/// "zui_design: demo.design's on_danger on danger is Lc 73 in light, needs
/// 75"
fn contrastMeasured(comptime design_name: []const u8, comptime repair: Repair) []const u8 {
    const fmt = std.fmt.comptimePrint;
    const lightness_contrast: u32 = @intFromFloat(@floor(@abs(repair.before.lightness_contrast)));
    const needed_lightness_contrast: u32 = @intFromFloat(repair.target.lightness_contrast);
    const measured = if (lightness_contrast < needed_lightness_contrast)
        fmt("Lc {d} in {s}, needs {d}", .{ lightness_contrast, repair.scheme.name(), needed_lightness_contrast })
    else
        fmt("{s}:1 in {s}, needs {s}:1", .{ tenths(@floor(repair.before.ratio * 10)), repair.scheme.name(), tenths(repair.target.ratio * 10) });
    return fmt("zui_design: {s}'s {s} on {s} is {s}", .{ design_name, foregroundNameOf(repair), backgroundNameOf(repair), measured });
}

fn foregroundNameOf(comptime repair: Repair) []const u8 {
    if (repair.category != null) return categoryPrefixOf(repair) ++ categories_file.colorNameOf(repair.foreground);
    return repair.foregroundName();
}

fn backgroundNameOf(comptime repair: Repair) []const u8 {
    if (repair.category != null) return categories_file.colorNameOf(repair.background);
    return repair.backgroundName();
}

fn categoryPrefixOf(comptime repair: Repair) []const u8 {
    const category = repair.category orelse return "";
    return @tagName(category) ++ " ";
}

fn tenths(comptime value_in_tenths: f32) []const u8 {
    const whole: u32 = @intFromFloat(@round(value_in_tenths));
    return std.fmt.comptimePrint("{d}.{d}", .{ whole / 10, whole % 10 });
}

/// Rounded on in the direction of the move, so the lightness written passes
/// too.
fn hundredthsPast(comptime move: repairs_file.LightnessMove) []const u8 {
    const lightness_in_hundredths = move.to * 100;
    const whole: u32 = @intFromFloat(if (move.to > move.from) @ceil(lightness_in_hundredths) else @floor(lightness_in_hundredths));
    return std.fmt.comptimePrint("{d}.{d:0>2}", .{ whole / 100, whole % 100 });
}

/// A radius larger than any element, so emission's clamp to half the
/// shorter side makes a pill.
pub const bubble_radius: f32 = 1 << 16;

/// The widths the tokens draw outlines and the focus ring at.
pub const BorderWidths = struct {
    outline: f32,
    state_outline: f32,
    focus_ring: f32,
};

/// The widths `border_width` draws at: the factor's for an outline, a rim
/// and a divider, never below 1 for an outline that shows a state, and the
/// focus ring the wider of 2 and that outline and 1 more. A need wins: at
/// a `contrast_dial` of c every outline is at least c wide, so at 1, high
/// contrast, none is narrower than 1.
///
/// | `BorderWidth` | outline | state outline | focus ring |
/// |---|---|---|---|
/// | `none` | 0 | 1 | 2 |
/// | `thin` | 1 | 1 | 2 |
/// | `medium` | 1.5 | 1.5 | 2.5 |
/// | `thick` | 2 | 2 | 3 |
pub fn borderWidthsOf(border_width: design.BorderWidth, contrast_dial: f32) BorderWidths {
    const factor: f32 = switch (border_width) {
        .none => 0,
        .thin => 1,
        .medium => 1.5,
        .thick => 2,
    };
    const state_outline = @max(factor, 1);
    return .{
        .outline = @max(factor, contrast_dial),
        .state_outline = state_outline,
        .focus_ring = @max(2, state_outline + 1),
    };
}

/// The gap between a part's edge and its focus ring, so the ring shows on
/// a fill of any color.
pub const focus_ring_offset: f32 = 2;

/// Each elevation's shadow and rim in each scheme.
pub const elevation_levels = elevation.levels;
/// One elevation's shadow and rim in one scheme.
pub const ElevationLevel = elevation.Level;

/// A part a pointer hits is at least this wide and tall, whatever the
/// spacing.
pub const pointer_floor: f32 = 24;
/// A part a finger hits, or any part a pointer hits under
/// `Preferences.pointer = .coarse`, is at least this wide and tall.
pub const touch_floor: f32 = 44;

/// `size` moved `steps` rounder, or sharper where negative, held at
/// `square` and `bubble`.
pub fn cornerSizeMovedBy(size: CornerSize, steps: i8) CornerSize {
    const largest: i8 = @intFromEnum(CornerSize.bubble);
    return @enumFromInt(std.math.clamp(@as(i8, @intFromEnum(size)) + steps, 0, largest));
}

/// The radius of each corner of a shape role at `size`.
pub fn cornerRadiusOf(size: CornerSize, spacing: design.Spacing) f32 {
    return switch (size) {
        .square => 0,
        .sharp => if (spacing == .compact) 2 else 4,
        .smooth => 8,
        .soft => 16,
        .bubble => bubble_radius,
    };
}

/// A resolved color in OKLCH with its alpha.
pub const Shade = palette.Shade;
/// A `Shade` for each built-in role.
pub const Palette = palette.Palette;
/// The built-in role an extra role is colored as, from its `zuiPairs`.
pub const builtInRoleOf = palette.builtInRoleOf;
/// How an extra role is colored: as a built-in role, a kind, or the text
/// on one.
pub const ExtraColoring = palette.ExtraColoring;
/// An extra role's coloring, from its `zuiKinds` and `zuiPairs`.
pub const extraColoringOf = palette.extraColoringOf;
/// The role each built-in role is checked against.
pub const partnerOf = palette.partnerOf;

/// Every built-in role's color in every state, before it is encoded in a
/// context's color type, with each checked pair's contrast solved and the
/// status fills held apart for color adjustment in the idle palette, so the
/// state layers derive from solved colors.
pub fn palettesFor(resolved_design: Design, preferences: Preferences, repairs: *Repairs) palette.PalettesByState {
    return palettesOn(resolved_design, preferences, placedPageOf(resolved_design, preferences, repairs), repairs);
}

fn palettesOn(resolved_design: Design, preferences: Preferences, placed_page: PlacedPage, repairs: *Repairs) palette.PalettesByState {
    const chosen_accent = chosenAccentOf(resolved_design, preferences);
    const scheme = placed_page.scheme;
    const ramps = rampsOf(resolved_design, preferences, placed_page);
    const transparency = transparencyDialIn(preferences.transparency);
    var idle = palette.idlePalette(ramps, placed_page.lightness, scheme, transparency, chosen_accent);
    const pinned = pins_file.pinnedRolesOf(resolved_design, pinsThemeOf(preferences, placed_page));
    pinned.applyTo(&idle);
    contrast.solve(&idle, scheme, &pinned, repairs);
    color_adjustment.separateStatusRoles(&idle, scheme, color_adjustment.leastStatusDifferenceFor(preferences.color_adjustment), &pinned, repairs);
    const translucent = materials_file.apply(&idle, resolved_design.materials, transparency, scheme, &pinned, repairs);
    var layers = palette.stateLayers(idle, contrast.layerShares(idle, scheme, translucent));
    pinned.holdUnchecked(&layers);
    return layers;
}

fn kindShadesOf(resolved_design: Design, preferences: Preferences, placed_page: PlacedPage, palettes: *const palette.PalettesByState, category_shades: *const kinds_file.CategoryShadesByCategory, repairs: *Repairs) kinds_file.ShadesByKind {
    const pinned = pins_file.pinnedRolesOf(resolved_design, pinsThemeOf(preferences, placed_page));
    return kinds_file.allShadesOf(.{
        .idle = palettes.getPtrConst(.idle),
        .ramps = rampsOf(resolved_design, preferences, placed_page),
        .category_seeds = resolved_design.categories,
        .categories = category_shades,
        .placed_page_lightness = placed_page.lightness,
        .scheme = placed_page.scheme,
        .pinned = &pinned,
    }, repairs);
}

fn rampsOf(resolved_design: Design, preferences: Preferences, placed_page: PlacedPage) std.EnumArray(palette.Ramp, design.Oklch) {
    return palette.rampSeeds(seedsFor(resolved_design.seeds, preferences.color_adjustment), placed_page.page, chosenAccentOf(resolved_design, preferences));
}

const PlacedPage = page_file.PlacedPage;

/// The theme whose pins apply: a chosen page's side, else the theme.
fn pinsThemeOf(preferences: Preferences, placed_page: PlacedPage) zui.Environment.Theme {
    return if (preferences.page != null) placed_page.scheme.side else preferences.theme;
}

/// The page the user chose, repaired where its text cannot pass, else the
/// design's page in the theme. A chosen page, and one derived from a
/// design of an accent alone, stands its depths `.even_contrast` apart; a
/// design of an accent alone carries each role's chroma as its lightness
/// allows.
fn placedPageOf(resolved_design: Design, preferences: Preferences, repairs: *Repairs) PlacedPage {
    const role_chroma: palette.RoleChroma = if (resolved_design.seeds.neutral == null) .carried else .shares;
    const placing: page_file.Placing = .{ .contrast = contrastDialIn(preferences.contrast), .role_chroma = role_chroma };
    if (preferences.page) |chosen| return page_file.placeChosen(chosen, placing, repairs);
    var design_placing = placing;
    if (pageIsDerived(resolved_design, preferences.theme)) design_placing.depth_spacing = .even_contrast;
    return .of(pageOf(resolved_design, preferences.theme), design_placing);
}

/// Whether `resolved_design`'s page in `theme` is derived from its accent:
/// it gives neither that page nor a neutral seed.
fn pageIsDerived(resolved_design: Design, theme: zui.Environment.Theme) bool {
    const given_page = switch (theme) {
        .light => resolved_design.bases.light_page,
        .dark => resolved_design.bases.dark_page,
    };
    return given_page == null and resolved_design.seeds.neutral == null;
}

/// `resolved_design`'s page in `theme`: its own, or the resolver's
/// lightness on its neutral's hue and chroma (`neutralOf`).
pub fn pageOf(resolved_design: Design, theme: zui.Environment.Theme) design.Oklch {
    const neutral = neutralOf(resolved_design.seeds);
    return switch (theme) {
        .light => resolved_design.bases.light_page orelse .{ .lightness = palette.default_light_page_lightness, .chroma = neutral.chroma, .hue = neutral.hue },
        .dark => resolved_design.bases.dark_page orelse .{ .lightness = palette.default_dark_page_lightness, .chroma = neutral.chroma, .hue = neutral.hue },
    };
}

/// The status ramps' chroma beside an accent seed's chroma: the accent's,
/// held between `least_status_chroma` and `most_status_chroma`.
pub const statusChromaBeside = palette.statusChromaBeside;
pub const least_status_chroma = palette.least_status_chroma;
pub const most_status_chroma = palette.most_status_chroma;

/// A design's neutral seed, or, where it gives none, the accent seed's hue
/// at `derived_neutral_share` of its chroma.
pub const neutralOf = palette.neutralOf;
/// The share of the accent seed's chroma a neutral left out takes.
pub const derived_neutral_share = palette.derived_neutral_share;

/// `seeds` with the status hues `color_adjustment` replaces them with.
fn seedsFor(seeds: Design.Seeds, chosen_color_adjustment: ColorAdjustment) Design.Seeds {
    const hues = color_adjustment.statusHuesFor(chosen_color_adjustment) orelse return seeds;
    var adapted = seeds;
    adapted.danger_hue = hues.danger;
    adapted.warning_hue = hues.warning;
    adapted.success_hue = hues.success;
    return adapted;
}

/// Fails the build on each entry of a component's `zuiDistinguish` that
/// `resolved_design`, in any scheme, does not show apart under every
/// simulated color vision, by at least `least_lightness_difference` in
/// OKLab lightness in some color the two draw, when neither part declares
/// a `cue` that is not color. The roles are shared by every component, so
/// a pair is checked, not moved. Two parts are compared idle, since a
/// state's layer is feedback on one part at a time; a part in two states,
/// in those two.
///
/// ```zig
/// comptime zui_design.checkDistinguished(app.design, .{ Checkbox, Tab, StatusBadge });
/// ```
pub fn checkDistinguished(comptime resolved_design: Design, comptime components: anytype) void {
    comptime {
        @setEvalBranchQuota(20_000_000);
        var shades: distinguish.ShadesBySchemes = undefined;
        for (std.enums.values(Scheme)) |scheme| {
            var ignored: Repairs = .{};
            const preferences: Preferences = .{ .theme = scheme.side(), .contrast = contrastDialOf(scheme.environmentContrast()) };
            const placed_page = placedPageOf(resolved_design, preferences, &ignored);
            const palettes = palettesOn(resolved_design, preferences, placed_page, &ignored);
            const category_shades = categoryShadesOf(resolved_design.categories, placed_page, &ignored);
            shades.set(scheme, .{ .palettes = palettes, .kinds = kindShadesOf(resolved_design, preferences, placed_page, &palettes, &category_shades, &ignored) });
        }
        for (components) |Component| distinguish.checkComponent(resolved_design.name, Component, shades);
    }
}

/// Checks a finished frame: text and focus ring contrast against what is
/// painted beneath, target sizes, text cut short and overlapping controls.
pub const audit = audit_file.audit;
/// Checks each component's `zuiDistinguish` pairs in a resolve's tokens.
pub const auditDistinguished = audit_file.auditDistinguished;
/// What the audit checks.
pub const AuditCheck = audit_file.Check;
/// What the audit holds a frame to.
pub const AuditOptions = audit_file.Options;
/// One thing the audit found, naming its element, check and value.
pub const Finding = audit_file.Finding;
/// What a finding measured, by its check.
pub const Measured = audit_file.Measured;
/// The findings an audit kept in its caller's room, and those it dropped.
pub const Findings = audit_file.Findings;

/// One value of every axis a component is seen under but its content.
pub const Axes = permutations_file.Axes;
/// An axis of `Axes`, or the component's preview.
pub const Axis = permutations_file.Axis;
/// The control's corner radius a step either side of a design's preset.
pub const CornerStep = permutations_file.CornerStep;
/// The border widths a component is seen at: none, thin and thick.
pub const BorderWidthStep = permutations_file.BorderWidthStep;
/// The transparency dial's ends a component is seen at.
pub const TransparencyEnd = permutations_file.TransparencyEnd;
/// The text scales a component is seen at.
pub const TextScale = permutations_file.TextScale;
/// One way a component is seen: its axes and its preview.
pub const Permutation = permutations_file.Permutation;
/// How many permutations a review steps through.
pub const Level = permutations_file.Level;
/// Every permutation of a component at a level.
pub const Permutations = permutations_file.Permutations;
/// A permutation's name from one build to the next, which formats and
/// parses.
pub const PermutationKey = permutations_file.PermutationKey;
/// A hash of a frame's commands, the same in every mode and on every target.
pub const hashCommands = permutations_file.hashCommands;
/// The values an axis has, for a component with that many previews.
pub const valueCount = permutations_file.valueCount;
/// The index of a permutation's value of an axis.
pub const valueIndex = permutations_file.valueIndex;

/// A dichromacy at full severity, or achromatopsia, as a color is
/// simulated for it.
pub const Deficiency = color_adjustment.Deficiency;
/// A linear sRGB color as seen with a `Deficiency`, by Machado et al.'s
/// matrices at full severity.
pub const simulatedLinear = color_adjustment.simulatedLinear;
/// A color's OKLab lightness as seen with a `Deficiency`.
pub const simulatedLightness = color_adjustment.simulatedLightness;
/// An encoded color's OKLab lightness as seen with a `Deficiency`.
pub const simulatedLightnessOfColor = color_adjustment.simulatedLightnessOfColor;
/// Two encoded colors' nearest approach in lightness over every simulation.
pub const nearestUnderSimulationOfColors = color_adjustment.nearestUnderSimulationOfColors;
/// Two OKLCH colors' nearest approach in lightness over every simulation.
pub const nearestUnderSimulation = color_adjustment.nearestUnderSimulation;
/// Where two colors are nearest in lightness, and by how much.
pub const Nearest = color_adjustment.Nearest;
/// How far apart in lightness two colors are told apart without hue.
pub const least_lightness_difference = color_adjustment.least_lightness_difference;
/// The status roles' hues for a chosen color adjustment.
pub const statusHuesFor = color_adjustment.statusHuesFor;

/// A `Palette` for each state's layer.
pub const PalettesByState = palette.PalettesByState;
/// The side of the turn a palette is resolved by, at one end of the
/// contrast dial.
pub const Scheme = palette.Scheme;
/// A side of the turn at any position of the contrast dial.
pub const DialedScheme = palette.DialedScheme;
/// The end of the contrast dial a system's contrast names: 0 for
/// `.normal`, 1 for `.high`.
pub const contrastDialOf = palette.contrastDialOf;
/// The measures of a pair's contrast, APCA's Lc and WCAG 2's ratio.
pub const Contrast = contrast.Contrast;
/// The least `Contrast` a pair needs.
pub const ContrastTarget = contrast.Target;
/// A text's contrast on a translucent tint over black and over white, the
/// weaker of each measure.
pub const weakestOverAnyBackdrop = contrast.weakestOverAnyBackdrop;
/// The tier of a foreground role, which sets its `ContrastTarget`.
pub const tierOf = contrast.tierOf;
/// Every foreground role and the background it is checked on.
pub const checked_pairs = contrast.checked_pairs;
/// The lightness at which a pair meets a target, moving one of its colors.
pub const passingLightness = contrast.passingLightness;

/// The `ExtraRoles` of a `*zui.design.Tokens(Ui, ExtraRoles)`.
fn ExtraRolesOf(comptime TokensPointer: type) type {
    const ExtraColors = @FieldType(@typeInfo(TokensPointer).pointer.child, "extra_colors");
    return if (ExtraColors == void) void else ExtraColors.Value.Key;
}

fn writeColors(palettes: *const palette.PalettesByState, extra_shades: anytype, tokens: anytype) void {
    const Color = @TypeOf(tokens.colors).Value.Value;
    for (std.enums.values(zui.WidgetState)) |state| {
        const shades = palettes.getPtrConst(state);
        const colors = tokens.colors.getPtr(state);
        for (std.enums.values(design.ColorRole)) |role| colors.set(role, shades.get(role).encoded(Color));
    }
    if (@TypeOf(tokens.extra_colors) == void) return;
    const ExtraRoles = @TypeOf(tokens.extra_colors).Value.Key;
    for (std.enums.values(zui.WidgetState)) |state| {
        const extra_colors = tokens.extra_colors.getPtr(state);
        for (std.enums.values(ExtraRoles)) |role| extra_colors.set(role, extra_shades.get(state).get(role).encoded(Color));
    }
}

fn categoryShadesOf(seeds: std.EnumArray(design.Category, design.Oklch), placed_page: PlacedPage, repairs: *Repairs) kinds_file.CategoryShadesByCategory {
    var shades: kinds_file.CategoryShadesByCategory = undefined;
    for (std.enums.values(design.Category)) |category| {
        shades.set(category, categories_file.shadesOf(category, seeds.get(category), placed_page.lightness, placed_page.scheme, repairs));
    }
    return shades;
}

fn writeCategories(category_shades: *const kinds_file.CategoryShadesByCategory, tokens: anytype) void {
    const Color = @TypeOf(tokens.colors).Value.Value;
    for (std.enums.values(design.Category)) |category| {
        const shades = category_shades.get(category);
        tokens.categories.set(category, .{
            .fill = shades.fill.encoded(Color),
            .on_fill = shades.on_fill.encoded(Color),
            .container = shades.container.encoded(Color),
            .on_container = shades.on_container.encoded(Color),
        });
    }
}

fn writeKinds(kind_shades: *const kinds_file.ShadesByKind, tokens: anytype) void {
    const Color = @TypeOf(tokens.colors).Value.Value;
    for (kind_shades, &tokens.kinds) |shades, *colors| {
        colors.surface = shades.surface.encoded(Color);
        for (std.enums.values(design.Emphasis)) |emphasis| colors.text.set(emphasis, shades.text.get(emphasis).encoded(Color));
    }
}

fn targetFloorsFor(pointer: design.Pointer) std.EnumArray(Target, f32) {
    return .init(.{
        .none = 0,
        .pointer = if (pointer == .coarse) touch_floor else pointer_floor,
        .touch = touch_floor,
    });
}

/// The body text's measure is this many average characters, each taken
/// as half the body size wide, a figure close to running text's mean
/// advance in most text faces.
const measure_characters = 66;
const average_character_width = 0.5;

/// Each role's step of the modular scale.
fn scaleStepOf(role: TypeRole) f32 {
    return switch (role) {
        .caption => -2,
        .label, .label_strong => -1,
        .body, .body_strong, .code, .numeric => 0,
        .title => 1,
        .headline => 2,
        .display => 4,
    };
}

/// `text_scale` reaches `caption` to `body` fully and `display` by its
/// square root, so headings do not outgrow the screen.
fn textScalePowerOf(role: TypeRole) f32 {
    const highest_step = scaleStepOf(.display);
    return 1 - 0.5 * @max(0, scaleStepOf(role)) / highest_step;
}

/// The size body text takes in `face`, so its x-height is the scale's; in
/// a face not given, `body_size`.
pub fn bodySizeIn(scale: Design.TypeScale, face: ?design.FaceMetrics) f32 {
    const x_height_per_size = if (face) |given| given.xHeightPerSize() else 0;
    return if (x_height_per_size > 0) scale.x_height / x_height_per_size else scale.body_size;
}

/// Every line is a whole number of these tall.
pub const line_grid: f32 = 4;

/// A line of text of `size`: 1.5 times it at 14 and below, falling in
/// proportion to 1.15 times it at 40 and above, rounded to `line_grid`.
pub fn lineHeightFor(size: f32) f32 {
    const leading = interpolated(size, .{ 14, 1.5 }, .{ 40, 1.15 });
    return @max(line_grid, @round(size * leading / line_grid) * line_grid);
}

/// The letter spacing of text of `size`: +1% of it at 12 and below, none
/// at 16, and −2% at 32 and above, in proportion between.
pub fn trackingFor(size: f32) f32 {
    const share = if (size <= 16)
        interpolated(size, .{ 12, 0.01 }, .{ 16, 0 })
    else
        interpolated(size, .{ 16, 0 }, .{ 32, -0.02 });
    return size * share;
}

/// The value at `at`, in proportion between two points and held beyond them.
fn interpolated(at: f32, from: [2]f32, to: [2]f32) f32 {
    const progress = std.math.clamp((at - from[0]) / (to[0] - from[0]), 0, 1);
    return from[1] + (to[1] - from[1]) * progress;
}

const FontSlot = enum { regular, strong, monospace };

/// Labels that lead and headings from `title` up are set in the strong font.
fn fontSlotOf(role: TypeRole) FontSlot {
    return switch (role) {
        .label_strong, .body_strong, .title, .headline, .display => .strong,
        .code, .numeric => .monospace,
        .caption, .label, .body => .regular,
    };
}

const FontAndFace = struct { font_index: u32, face: ?design.FaceMetrics };

fn uprightFontOf(scale: Design.TypeScale, slot: FontSlot) FontAndFace {
    return switch (slot) {
        .regular => .{ .font_index = scale.fonts.regular, .face = scale.faces.regular },
        .strong => .{ .font_index = scale.fonts.strong, .face = scale.faces.strong },
        .monospace => .{ .font_index = scale.fonts.monospace, .face = scale.faces.monospace },
    };
}

/// The italic of `slot`'s font, or the upright font where the design gives
/// none; an italic whose face is not given is sized by its upright's.
fn italicFontOf(scale: Design.TypeScale, slot: FontSlot) FontAndFace {
    const upright = uprightFontOf(scale, slot);
    const italic_index, const italic_face = switch (slot) {
        .regular => .{ scale.fonts.italic, scale.faces.italic },
        .strong => .{ scale.fonts.strong_italic, scale.faces.strong_italic },
        .monospace => return upright,
    };
    const font_index = italic_index orelse return upright;
    return .{ .font_index = font_index, .face = italic_face orelse upright.face };
}

/// `scale` with the fonts and faces of `face`'s typeface, or of
/// `application`'s where it has none, keeping its icon font; as given
/// where the design gives no typefaces.
fn typeScaleIn(scale: Design.TypeScale, face: design.Face) Design.TypeScale {
    const typefaces = scale.typefaces orelse return scale;
    const typeface = typefaces.get(face) orelse typefaces.get(.application) orelse return scale;
    var set = scale;
    set.fonts = typeface.fonts;
    set.fonts.icons = scale.fonts.icons;
    set.faces = typeface.faces;
    return set;
}

fn writeTextStyles(design_scale: Design.TypeScale, factors: Factors, text_scale: f32, tokens: anytype) void {
    @setEvalBranchQuota(100_000);
    const TextStyle = @TypeOf(tokens.text_styles).Value;
    const text_color = tokens.colors.get(.idle).get(.on_surface);
    const scale = typeScaleIn(design_scale, factors.face);
    for (std.enums.values(TypeRole)) |role| {
        const role_scale = roleScaleOf(role, scale.ratio, factors.text_size, text_scale);
        const slot = fontSlotOf(role);
        tokens.text_styles.set(role, textStyleIn(TextStyle, scale, uprightFontOf(scale, slot), role_scale, text_color));
        tokens.italic_text_styles.set(role, textStyleIn(TextStyle, scale, italicFontOf(scale, slot), role_scale, text_color));
    }
}

fn roleScaleOf(role: TypeRole, ratio: f32, text_size: design.TextSize, text_scale: f32) f32 {
    return std.math.pow(f32, ratio, scaleStepOf(role)) * text_size.factor() * std.math.pow(f32, text_scale, textScalePowerOf(role));
}

/// Of the roles controls are labelled in, whose fonts may differ in size.
fn tallestControlLine(design_scale: Design.TypeScale, factors: Factors, text_scale: f32) f32 {
    const scale = typeScaleIn(design_scale, factors.face);
    var tallest: f32 = 0;
    for ([_]TypeRole{ .label, .label_strong, .body, .body_strong, .numeric }) |role| {
        const face = uprightFontOf(scale, fontSlotOf(role)).face;
        tallest = @max(tallest, lineHeightFor(bodySizeIn(scale, face) * roleScaleOf(role, scale.ratio, factors.text_size, text_scale)));
    }
    return tallest;
}

fn textStyleIn(comptime TextStyle: type, scale: Design.TypeScale, font: FontAndFace, role_scale: f32, color: @FieldType(TextStyle, "color")) TextStyle {
    const size = bodySizeIn(scale, font.face) * role_scale;
    return .{
        .font = fontIdOf(@FieldType(TextStyle, "font"), font.font_index),
        .size = size,
        .letter_spacing = trackingFor(size),
        .line_height = lineHeightFor(size),
        .color = color,
    };
}

fn fontIdOf(comptime FontId: type, index: u32) FontId {
    return switch (@typeInfo(FontId)) {
        .int => @intCast(index),
        .@"enum" => @enumFromInt(index),
        else => comptime unreachable,
    };
}

test {
    _ = @import("tests.zig");
    _ = @import("audit_tests.zig");
    _ = @import("permutations_tests.zig");
    _ = @import("default_tests.zig");
    _ = @import("categories.zig");
    _ = @import("kinds_tests.zig");
    _ = @import("settings_tests.zig");
    _ = @import("pins_tests.zig");
    _ = @import("page_tests.zig");
    _ = @import("automatic_tests.zig");
    _ = @import("materials_tests.zig");
}

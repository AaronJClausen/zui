const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const design = zui.design;
const Factors = design.Factors;
const Choices = zui_design.Choices;
const Environment = zui.Environment;

/// Each setting a panel may offer, in the order zui lays them out: the
/// names of the look, its factors, then the needs.
pub const Setting = enum {
    design,
    density,
    spacing,
    text_size,
    face,
    corner_shape,
    corner_radius,
    border_width,
    accent,
    theme,
    page,
    contrast,
    reduced_transparency,
    text_scale,
    color_adjustment,
    reduced_motion,
    pointer,
};

/// The control a setting is drawn as: a segmented control for `few`, a
/// dropdown for `many`, a slider stopping at each step for `steps`, a
/// slider between its ends for `range`, swatches for `color` and a
/// switch for `on_off`.
pub const SettingKind = enum { few, many, steps, range, color, on_off };

/// The look, which a design presets, or a need, the user's or the
/// system's.
pub const SettingGroup = enum { look, needs };

/// One setting as data: what it is drawn as, its group, what it reads
/// while it follows the system, and the settings it is a name for.
pub fn SettingDescription(comptime Value: type) type {
    return struct {
        /// The setting's value, without the `?` of its choice.
        pub const Chosen = Value;

        kind: SettingKind,
        group: SettingGroup,
        /// What a null choice reads; null where the system says nothing.
        follows_system: ?*const fn (environment: *const Environment) ?Value = null,
        /// The settings this is a name for, "Custom" when they match none.
        named_from: []const Setting = &.{},
        /// A range's ends.
        range: [2]f32 = .{ 0, 1 },
    };
}

const every_factor = [_]Setting{ .spacing, .text_size, .face, .corner_shape, .corner_radius, .border_width, .accent };

fn environmentTheme(environment: *const Environment) ?Environment.Theme {
    return environment.theme;
}

fn environmentContrast(environment: *const Environment) ?f32 {
    return zui_design.contrastDialOf(environment.contrast);
}

fn environmentReducedTransparency(environment: *const Environment) ?bool {
    return environment.reduced_transparency;
}

fn environmentTextScale(environment: *const Environment) ?f32 {
    return environment.text_scale;
}

fn environmentReducedMotion(environment: *const Environment) ?bool {
    return environment.reduced_motion;
}

fn environmentAccent(environment: *const Environment) ?zui.Color {
    return environment.accent;
}

/// The environment reports no pointer yet, so every pointer is fine
/// until the user asks for coarse.
fn environmentPointer(_: *const Environment) ?design.Pointer {
    return .fine;
}

/// Each `Setting`'s description, as a field of its name.
///
/// ```zig
/// const text_scale = zui_design.descriptionOf(.text_scale);
/// const ends = text_scale.range; // .{ 0.5, 2 }
/// ```
pub const settings = .{
    .design = SettingDescription(usize){ .kind = .many, .group = .look, .named_from = &every_factor },
    .density = SettingDescription(design.Density){ .kind = .few, .group = .look, .named_from = &.{ .spacing, .text_size } },
    .spacing = SettingDescription(design.Spacing){ .kind = .steps, .group = .look },
    .text_size = SettingDescription(design.TextSize){ .kind = .steps, .group = .look },
    .face = SettingDescription(design.Face){ .kind = .few, .group = .look },
    .corner_shape = SettingDescription(zui.CornerShape){ .kind = .few, .group = .look },
    .corner_radius = SettingDescription(design.CornerSize){ .kind = .steps, .group = .look },
    .border_width = SettingDescription(design.BorderWidth){ .kind = .steps, .group = .look },
    .accent = SettingDescription(zui.Color){ .kind = .color, .group = .look, .follows_system = &environmentAccent },
    .theme = SettingDescription(Environment.Theme){ .kind = .few, .group = .needs, .follows_system = &environmentTheme },
    .page = SettingDescription(zui.Color){ .kind = .color, .group = .needs },
    .contrast = SettingDescription(f32){ .kind = .range, .group = .needs, .follows_system = &environmentContrast },
    .reduced_transparency = SettingDescription(bool){ .kind = .on_off, .group = .needs, .follows_system = &environmentReducedTransparency },
    .text_scale = SettingDescription(f32){ .kind = .range, .group = .needs, .follows_system = &environmentTextScale, .range = .{ 0.5, 2 } },
    .color_adjustment = SettingDescription(zui_design.ColorAdjustment){ .kind = .many, .group = .needs },
    .reduced_motion = SettingDescription(bool){ .kind = .on_off, .group = .needs, .follows_system = &environmentReducedMotion },
    .pointer = SettingDescription(design.Pointer){ .kind = .few, .group = .needs, .follows_system = &environmentPointer },
};

comptime {
    checkDescribed(@TypeOf(settings));
}

/// Fails the build, naming the field, on a field of `zui.design.Factors`,
/// or of `zui_design.Choices` but `factors`, that `Settings` has no field
/// for, so a factor or a need joins by its description.
pub fn checkDescribed(comptime Settings: type) void {
    comptime {
        for (std.meta.fieldNames(Factors)) |name| {
            if (!@hasField(Settings, name)) @compileError("zui_design: zui.design.Factors." ++ name ++ " has no description in zui_design.settings");
        }
        for (std.meta.fieldNames(Choices)) |name| {
            if (std.mem.eql(u8, name, "factors")) continue;
            if (!@hasField(Settings, name)) @compileError("zui_design: zui_design.Choices." ++ name ++ " has no description in zui_design.settings");
        }
    }
}

/// `setting`'s value, without the `?` of its choice.
pub fn ValueOf(comptime setting: Setting) type {
    return @TypeOf(@field(settings, @tagName(setting))).Chosen;
}

/// How `settings` describes `setting`.
pub fn descriptionOf(comptime setting: Setting) SettingDescription(ValueOf(setting)) {
    return @field(settings, @tagName(setting));
}

/// What `choose` takes for `setting`: its field's type in `Factors` or
/// `Choices`, so a need takes null to follow the system again, and
/// `Density` for `density`.
pub fn ChoiceOf(comptime setting: Setting) type {
    const name = @tagName(setting);
    return switch (setting) {
        .design => usize,
        .density => design.Density,
        else => if (@hasField(Factors, name)) @FieldType(Factors, name) else @FieldType(Choices, name),
    };
}

/// The spacing and the text size a density names.
pub const DensityFactors = struct { spacing: design.Spacing, text_size: design.TextSize };

/// Each density's spacing and text size; every one keeps the design's
/// text size.
pub const density_factors: std.EnumArray(design.Density, DensityFactors) = .init(.{
    .compact = .{ .spacing = .compact, .text_size = .regular },
    .comfortable = .{ .spacing = .comfortable, .text_size = .regular },
    .roomy = .{ .spacing = .roomy, .text_size = .regular },
});

/// Writes `value` for `setting` into `choices`. A factor, or a density,
/// which writes its spacing and its text size, first copies `presets`,
/// the design's factors, where the user has chosen none, so the others
/// stay. A theme, or null, writes `page` null, so the design's page in
/// that theme returns. A design is chosen by resolving it with
/// `Choices.factors` null.
///
/// ```zig
/// zui_design.choose(&app.choices, app.design.factors, .density, .compact);
/// zui_design.choose(&app.choices, app.design.factors, .text_scale, null); // the system's again
/// ```
pub fn choose(choices: *Choices, presets: Factors, comptime setting: Setting, value: ChoiceOf(setting)) void {
    const name = @tagName(setting);
    if (setting == .design) @compileError("zui_design: choose cannot choose a design; resolve that design and set Choices.factors to null");
    if (setting == .density) {
        var factors = choices.factors orelse presets;
        const named = density_factors.get(value);
        factors.spacing = named.spacing;
        factors.text_size = named.text_size;
        choices.factors = factors;
    } else if (comptime @hasField(Factors, name)) {
        var factors = choices.factors orelse presets;
        @field(factors, name) = value;
        choices.factors = factors;
    } else {
        @field(choices, name) = value;
        if (setting == .theme) choices.page = null;
    }
}

/// The density whose spacing and text size `factors` has, or null, shown
/// as "Custom".
pub fn densityOf(factors: Factors) ?design.Density {
    for (std.enums.values(design.Density)) |density| {
        const named = density_factors.get(density);
        if (factors.spacing == named.spacing and factors.text_size == named.text_size) return density;
    }
    return null;
}

/// The index of the design among `designs` whose presets `factors` equals,
/// `last_chosen` ahead of the others, or null, shown as "Custom".
///
/// ```zig
/// const shown = zui_design.designOf(app.choices.factors orelse app.design.factors, &offered, app.design_index);
/// ```
pub fn designOf(factors: Factors, designs: []const design.Design, last_chosen: ?usize) ?usize {
    if (last_chosen) |index| {
        if (index < designs.len and designs[index].factors.eql(factors)) return index;
    }
    for (designs, 0..) |candidate, index| {
        if (candidate.factors.eql(factors)) return index;
    }
    return null;
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const design = zui.design;
const Factors = design.Factors;
const Choices = zui_design.Choices;
const KeptValues = zui_design.KeptValues;
const Environment = zui.Environment;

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
    motion_style,
    motion_target,
    theme,
    page,
    contrast,
    transparency,
    text_scale,
    color_adjustment,
    reduced_motion,
    pointer,
};

pub const SettingKind = enum { few, many, steps, range, color, on_off };

pub const SettingGroup = enum { look, needs };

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

const every_factor = [_]Setting{ .spacing, .text_size, .face, .corner_shape, .corner_radius, .border_width, .accent, .motion_style, .motion_target };

fn environmentTheme(environment: *const Environment) ?Environment.Theme {
    return environment.theme;
}

fn environmentContrast(environment: *const Environment) ?f32 {
    return zui_design.contrastDialOf(environment.contrast);
}

fn environmentTransparency(environment: *const Environment) ?f32 {
    return if (environment.reduced_transparency) 0 else 1;
}

fn environmentTextScale(environment: *const Environment) ?f32 {
    return environment.text_scale;
}

fn environmentReducedMotion(environment: *const Environment) ?zui.ReducedMotion {
    return if (environment.reduced_motion) .all else .none;
}

fn environmentAccent(environment: *const Environment) ?zui.Color {
    return environment.accent;
}

/// The environment reports no pointer yet.
fn environmentPointer(_: *const Environment) ?design.Pointer {
    return .fine;
}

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
    .motion_style = SettingDescription(design.MotionStyle){ .kind = .few, .group = .look },
    .motion_target = SettingDescription(design.MotionTarget){ .kind = .steps, .group = .look },
    .theme = SettingDescription(Environment.Theme){ .kind = .few, .group = .needs, .follows_system = &environmentTheme },
    .page = SettingDescription(zui.Color){ .kind = .color, .group = .needs },
    .contrast = SettingDescription(f32){ .kind = .range, .group = .needs, .follows_system = &environmentContrast },
    .transparency = SettingDescription(f32){ .kind = .range, .group = .needs, .follows_system = &environmentTransparency },
    .text_scale = SettingDescription(f32){ .kind = .range, .group = .needs, .follows_system = &environmentTextScale, .range = .{ 0.5, 2 } },
    .color_adjustment = SettingDescription(zui_design.ColorAdjustment){ .kind = .many, .group = .needs },
    .reduced_motion = SettingDescription(zui.ReducedMotion){ .kind = .many, .group = .needs, .follows_system = &environmentReducedMotion },
    .pointer = SettingDescription(design.Pointer){ .kind = .few, .group = .needs, .follows_system = &environmentPointer },
};

comptime {
    checkDescribed(@TypeOf(settings));
}

pub fn checkDescribed(comptime Settings: type) void {
    comptime {
        for (std.meta.fieldNames(Factors)) |name| {
            if (!@hasField(Settings, name)) @compileError("zui_design: zui.design.Factors." ++ name ++ " has no description in zui_design.settings");
        }
        for (needNames()) |name| {
            if (!@hasField(Settings, name)) @compileError("zui_design: zui_design.Choices." ++ name ++ " has no description in zui_design.settings");
        }
    }
}

pub fn needNames() []const []const u8 {
    comptime {
        var names: []const []const u8 = &.{};
        for (std.meta.fields(Choices)) |field| {
            if (field.type != ?Factors and field.type != KeptValues) names = names ++ .{field.name};
        }
        return names;
    }
}

pub fn ValueOf(comptime setting: Setting) type {
    return @TypeOf(@field(settings, @tagName(setting))).Chosen;
}

pub fn descriptionOf(comptime setting: Setting) SettingDescription(ValueOf(setting)) {
    return @field(settings, @tagName(setting));
}

pub fn ChoiceOf(comptime setting: Setting) type {
    const name = @tagName(setting);
    return switch (setting) {
        .design => usize,
        .density => design.Density,
        else => if (@hasField(Factors, name)) @FieldType(Factors, name) else @FieldType(Choices, name),
    };
}

pub const DensityFactors = struct { spacing: design.Spacing, text_size: design.TextSize };

pub const density_factors: std.EnumArray(design.Density, DensityFactors) = .init(.{
    .compact = .{ .spacing = .compact, .text_size = .regular },
    .comfortable = .{ .spacing = .comfortable, .text_size = .regular },
    .roomy = .{ .spacing = .roomy, .text_size = .regular },
});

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
        if (comptime @hasField(KeptValues, name)) {
            const kept = &@field(choices.kept, name);
            kept.* = if (value == null) @field(choices, name) orelse kept.* else null;
        }
        @field(choices, name) = value;
        if (setting == .theme) choices.page = null;
    }
}

pub fn densityOf(factors: Factors) ?design.Density {
    for (std.enums.values(design.Density)) |density| {
        const named = density_factors.get(density);
        if (factors.spacing == named.spacing and factors.text_size == named.text_size) return density;
    }
    return null;
}

pub fn designIndexOf(factors: Factors, designs: []const design.Design, last_chosen: ?usize) ?usize {
    if (last_chosen) |index| {
        if (index < designs.len and designs[index].factors.eql(factors)) return index;
    }
    for (designs, 0..) |candidate, index| {
        if (candidate.factors.eql(factors)) return index;
    }
    return null;
}

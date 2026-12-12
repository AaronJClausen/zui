const std = @import("std");
const zui = @import("zui");
const oklab = @import("oklab.zig");
const palette = @import("palette.zig");
const kinds_file = @import("kinds.zig");
const color_adjustment = @import("color_adjustment.zig");

const Oklch = zui.design.Oklch;
const WidgetState = zui.WidgetState;
const Deficiency = color_adjustment.Deficiency;

pub const SchemeShades = struct {
    palettes: palette.PalettesByState,
    kinds: kinds_file.ShadesByKind,
};

pub const ShadesBySchemes = std.EnumArray(palette.Scheme, SchemeShades);

const Drawn = struct {
    surface: ?Oklch,
    foreground: ?Oklch,
    outline: ?Oklch,
};

const Collapse = struct {
    scheme: palette.Scheme,
    deficiency: Deficiency,
    lightness_difference: f32,
};

/// Fails the build on each `Component.zuiDistinguish` entry told apart in no
/// drawn color, in some scheme and simulation, unless a part declares a
/// `cue`. Two parts are compared idle, as a state's layer is feedback on one
/// part; one part is compared in its two states.
pub fn checkComponent(comptime design_name: []const u8, comptime Component: type, comptime shades_by_scheme: ShadesBySchemes) void {
    if (!@hasDecl(Component, "zuiDistinguish")) return;
    const Appearance = Component.zuiAppearance;
    const least = flooredHundredths(color_adjustment.least_lightness_difference);
    inline for (Component.zuiDistinguish) |entry| {
        const first_part: Component.Part = entry[0];
        if (entry.len == 2) {
            const second_part: Component.Part = entry[1];
            if (hasCue(Appearance.of(first_part)) or hasCue(Appearance.of(second_part))) continue;
            if (collapseOf(Appearance, first_part, .idle, second_part, .idle, shades_by_scheme)) |collapse| {
                @compileError(std.fmt.comptimePrint("zui_design: under {s}, {s}'s {t} and {t} are {s} apart in lightness under {s} in {s}, need {s}; give one a `.cue` that is not color", .{
                    design_name,                @typeName(Component),   first_part, second_part, flooredHundredths(collapse.lightness_difference),
                    collapse.deficiency.name(), collapse.scheme.name(), least,
                }));
            }
        } else {
            const first_state: WidgetState = entry[1];
            const second_state: WidgetState = entry[2];
            if (hasCue(Appearance.of(first_part))) continue;
            if (collapseOf(Appearance, first_part, first_state, first_part, second_state, shades_by_scheme)) |collapse| {
                @compileError(std.fmt.comptimePrint("zui_design: under {s}, {s}.{t}'s {t} and {t} layers are {s} apart in lightness under {s} in {s}, need {s}; give it a `.cue` that is not color", .{
                    design_name,                @typeName(Component),   first_part, first_state, second_state, flooredHundredths(collapse.lightness_difference),
                    collapse.deficiency.name(), collapse.scheme.name(), least,
                }));
            }
        }
    }
}

fn hasCue(comptime part: anytype) bool {
    const cue = part.cue orelse return false;
    return cue.len > 0;
}

/// Floored, so a difference just short of the least is not shown as it.
pub fn flooredHundredths(comptime value: f32) []const u8 {
    const whole: u32 = @intFromFloat(@floor(value * 100));
    return std.fmt.comptimePrint("{d}.{d:0>2}", .{ whole / 100, whole % 100 });
}

fn collapseOf(
    comptime Appearance: type,
    comptime first_part: anytype,
    comptime first_state: WidgetState,
    comptime second_part: anytype,
    comptime second_state: WidgetState,
    comptime shades_by_scheme: ShadesBySchemes,
) ?Collapse {
    for (std.enums.values(palette.Scheme)) |scheme| {
        const shades = shades_by_scheme.getPtrConst(scheme);
        const first = drawnOf(Appearance, first_part, first_state, shades);
        const second = drawnOf(Appearance, second_part, second_state, shades);
        var farthest: std.EnumArray(Deficiency, f32) = .initFill(0);
        for (.{ "surface", "foreground", "outline" }) |channel| {
            if (@field(first, channel) != null and @field(second, channel) != null) {
                const differences = color_adjustment.lightnessDifferences(@field(first, channel).?, @field(second, channel).?);
                for (std.enums.values(Deficiency)) |deficiency| farthest.set(deficiency, @max(farthest.get(deficiency), differences.get(deficiency)));
            }
        }
        for (std.enums.values(Deficiency)) |deficiency| {
            if (farthest.get(deficiency) < color_adjustment.least_lightness_difference) {
                return .{ .scheme = scheme, .deficiency = deficiency, .lightness_difference = farthest.get(deficiency) };
            }
        }
    }
    return null;
}

fn drawnOf(comptime Appearance: type, comptime part: anytype, comptime state: WidgetState, comptime shades: *const SchemeShades) Drawn {
    const declared = Appearance.of(part);
    const colors = declared.colorsIn(state);
    const beneath: ?Oklch = if (declared.on) |on| beneath: {
        const surface = Appearance.of(@field(Appearance.Part, @tagName(on))).colorsIn(state).surface orelse break :beneath null;
        break :beneath shadeOf(Appearance.ExtraRoles, surface, state, shades);
    } else null;
    const surface = if (colors.surface) |own| shadeOf(Appearance.ExtraRoles, own, state, shades) else beneath;
    const foreground_choice = colors.text orelse colors.icon;
    return .{
        .surface = surface,
        .foreground = if (foreground_choice) |choice| shadeOf(Appearance.ExtraRoles, choice, state, shades) else null,
        .outline = if (colors.outline) |outline| shadeOf(Appearance.ExtraRoles, outline, state, shades) else surface,
    };
}

fn shadeOf(comptime ExtraRoles: type, comptime choice: anytype, comptime state: WidgetState, comptime shades: *const SchemeShades) Oklch {
    if (choice.colorRole()) |role| return shades.palettes.get(state).get(role).color;
    return switch (choice) {
        .extra_role => |role| kinds_file.extraShadeIn(palette.extraColoringOf(ExtraRoles, role), state, &shades.palettes, &shades.kinds).color,
        .unchecked_color => |unchecked| oklab.oklchOfColor(unchecked.color),
        else => unreachable,
    };
}

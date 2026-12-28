const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const Tokens = design.Tokens(Ui, void);

const harbor: design.Design = .{
    .name = "harbor",
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 } },
    .factors = .{ .corner_shape = .continuous },
};

const pier: design.Design = .{
    .name = "pier",
    .seeds = harbor.seeds,
    .factors = .{ .corner_shape = .chamfer, .spacing = .roomy, .corner_radius = .soft },
    .shapes = .init(.{ .control = .soft, .container = .soft, .popup = .soft, .chip = .bubble, .image = .soft, .indicator = .bubble }),
};

test "choosing each density writes its spacing and its text size, and densityOf names it" {
    for (std.enums.values(design.Density)) |density| {
        var choices: zui_design.Choices = .{};
        var presets = harbor.factors;
        presets.text_size = .larger;
        zui_design.choose(&choices, presets, .density, density);
        const named = zui_design.density_factors.get(density);
        try testing.expectEqual(named.spacing, choices.factors.?.spacing);
        try testing.expectEqual(named.text_size, choices.factors.?.text_size);
        try testing.expectEqual(presets.corner_shape, choices.factors.?.corner_shape);
        try testing.expectEqual(density, zui_design.densityOf(choices.factors.?).?);

        var moved_spacing = choices.factors.?;
        moved_spacing.spacing = .snug;
        try testing.expectEqual(null, zui_design.densityOf(moved_spacing));
        var moved_text = choices.factors.?;
        moved_text.text_size = .smaller;
        try testing.expectEqual(null, zui_design.densityOf(moved_text));
    }
}

test "each density keeps the design's text size, so no text changes at a named density" {
    for (std.enums.values(design.Density)) |density| {
        try testing.expectEqual(design.TextSize.regular, zui_design.density_factors.get(density).text_size);
    }
}

test "moving one factor copies the presets first, so the others stay" {
    var choices: zui_design.Choices = .{};
    zui_design.choose(&choices, pier.factors, .corner_shape, .round);
    var expected = pier.factors;
    expected.corner_shape = .round;
    try testing.expect(choices.factors.?.eql(expected));
    zui_design.choose(&choices, harbor.factors, .spacing, .airy);
    expected.spacing = .airy;
    try testing.expect(choices.factors.?.eql(expected));
}

test "choosing a need writes it, and null follows the system again" {
    var choices: zui_design.Choices = .{};
    zui_design.choose(&choices, harbor.factors, .theme, .dark);
    zui_design.choose(&choices, harbor.factors, .text_scale, 1.5);
    zui_design.choose(&choices, harbor.factors, .color_adjustment, .monochrome);
    try testing.expectEqual(null, choices.factors);
    const environment: zui.Environment = .{ .theme = .light, .text_scale = 1.25 };
    var preferences: zui_design.Preferences = .from(&environment, choices);
    try testing.expectEqual(zui.Environment.Theme.dark, preferences.theme);
    try testing.expectEqual(1.5, preferences.text_scale);
    try testing.expectEqual(zui_design.ColorAdjustment.monochrome, preferences.color_adjustment);
    zui_design.choose(&choices, harbor.factors, .theme, null);
    preferences = .from(&environment, choices);
    try testing.expectEqual(zui.Environment.Theme.light, preferences.theme);
}

test "designIndexOf names the design whose presets the factors are, the one last chosen first, and null for any other" {
    const designs = [_]design.Design{ harbor, pier, harbor };
    try testing.expectEqual(0, zui_design.designIndexOf(harbor.factors, &designs, null).?);
    try testing.expectEqual(2, zui_design.designIndexOf(harbor.factors, &designs, 2).?);
    try testing.expectEqual(0, zui_design.designIndexOf(harbor.factors, &designs, 1).?);
    try testing.expectEqual(1, zui_design.designIndexOf(pier.factors, &designs, 0).?);
    for (std.enums.values(zui_design.Setting)) |setting| {
        switch (setting) {
            inline .spacing, .text_size, .face, .corner_shape, .corner_radius, .border_width => |factor| {
                var choices: zui_design.Choices = .{};
                const current = @field(pier.factors, @tagName(factor));
                const values = std.enums.values(@TypeOf(current));
                const other = values[(@intFromEnum(current) + 1) % values.len];
                zui_design.choose(&choices, pier.factors, factor, other);
                try testing.expectEqual(null, zui_design.designIndexOf(choices.factors.?, &designs, 1));
                zui_design.choose(&choices, pier.factors, factor, current);
                try testing.expectEqual(1, zui_design.designIndexOf(choices.factors.?, &designs, 1).?);
            },
            else => {},
        }
    }
    var accented = pier.factors;
    accented.accent = .rgb(0xff8800);
    try testing.expectEqual(null, zui_design.designIndexOf(accented, &designs, 1));
}

test "a text scale of 1.5 multiplies every text size, and choosing a density or a design leaves it at 1.5" {
    var choices: zui_design.Choices = .{ .text_scale = 1.5 };
    zui_design.choose(&choices, harbor.factors, .density, .compact);
    try testing.expectEqual(1.5, choices.text_scale.?);
    choices.factors = null;
    try testing.expectEqual(1.5, choices.text_scale.?);
    var unscaled: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &unscaled);
    var scaled: Tokens = .{};
    _ = zui_design.resolve(harbor, .from(&.{}, choices), &scaled);
    for (std.enums.values(design.TypeRole)) |role| {
        const power: f32 = switch (role) {
            .title => 1 - 0.5 * 1.0 / 4.0,
            .headline => 1 - 0.5 * 2.0 / 4.0,
            .display => 0.5,
            else => 1,
        };
        try testing.expectApproxEqAbs(unscaled.text_styles.get(role).size * std.math.pow(f32, 1.5, power), scaled.text_styles.get(role).size, 0.001);
    }
}

test "the text size factor multiplies every role by 1.125 a step, and moves the measure with it" {
    var regular: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &regular);
    for (std.enums.values(design.TextSize), [_]f32{ 1.0 / (1.125 * 1.125), 1.0 / 1.125, 1, 1.125, 1.125 * 1.125 }) |text_size, factor| {
        var factors = harbor.factors;
        factors.text_size = text_size;
        var sized: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = factors }, &sized);
        for (std.enums.values(design.TypeRole)) |role| {
            try testing.expectApproxEqAbs(regular.text_styles.get(role).size * factor, sized.text_styles.get(role).size, 0.0001);
        }
        try testing.expectApproxEqAbs(regular.measure * factor, sized.measure, 0.001);
    }
    try testing.expectEqual(@as(f32, 1), design.TextSize.regular.factor());
}

test "a typeface sets every role in the fonts of the face, the icon font kept, and a face with none in the application's" {
    const typefaces: design.Typefaces = .init(.{
        .application = .{ .fonts = .{ .regular = 1, .strong = 2, .monospace = 3 } },
        .monospace = .{ .fonts = .{ .regular = 3, .strong = 3, .monospace = 3 } },
        .comic_neue = null,
    });
    var faced = harbor;
    faced.type.typefaces = &typefaces;
    faced.type.fonts = .{ .regular = 9, .strong = 9, .monospace = 9, .icons = 7 };
    faced.icons = .{ .codepoints = .initFill('x') };
    const FontUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .FontId = u32 });
    for ([_]design.Face{ .application, .monospace, .comic_neue }, [_]u32{ 1, 3, 1 }) |face, regular_font| {
        var factors = faced.factors;
        factors.face = face;
        var tokens: design.Tokens(FontUi, void) = .{};
        _ = zui_design.resolve(faced, .{ .factors = factors }, &tokens);
        try testing.expectEqual(regular_font, tokens.text_styles.get(.body).font);
        try testing.expectEqual(@as(u32, 3), tokens.text_styles.get(.code).font);
        try testing.expectEqual(@as(?u32, 7), tokens.icon_font);
    }
}

test "following the system keeps the value the user had set, following twice does not lose it, and a new value replaces it" {
    var choices: zui_design.Choices = .{};
    inline for (comptime std.meta.fieldNames(zui_design.KeptValues)) |name| {
        const need = @field(zui_design.Setting, name);
        zui_design.choose(&choices, harbor.factors, need, 0.75);
        try testing.expectEqual(@as(?f32, null), @field(choices.kept, name));
        for (0..2) |_| {
            zui_design.choose(&choices, harbor.factors, need, null);
            try testing.expectEqual(@as(?f32, null), @field(choices, name));
            try testing.expectEqual(@as(?f32, 0.75), @field(choices.kept, name));
        }
        try testing.expectEqual(@field(zui_design.Preferences{}, name), @field(zui_design.Preferences.from(&.{}, choices), name));
        zui_design.choose(&choices, harbor.factors, need, 0.5);
        try testing.expectEqual(@as(?f32, 0.5), @field(choices, name));
        try testing.expectEqual(@as(?f32, null), @field(choices.kept, name));
    }
}

test "every setting is in one group, and Setting lists the groups one after another in zui's order" {
    const Setting = zui_design.Setting;
    const groups = [_]struct { zui_design.SettingGroup, []const Setting }{
        .{ .presets, &.{ .design, .density } },
        .{ .color_and_theme, &.{ .theme, .page, .accent, .contrast, .transparency, .color_adjustment } },
        .{ .size_spacing_and_shape, &.{ .spacing, .pointer, .corner_shape, .corner_radius, .border_width } },
        .{ .text_and_layout, &.{ .text_size, .text_scale, .face } },
        .{ .motion_and_performance, &.{ .motion_style, .motion_target, .reduced_motion } },
    };
    const in_order = std.enums.values(Setting);
    var position: usize = 0;
    for (groups, std.enums.values(zui_design.SettingGroup)) |expected, group| {
        try testing.expectEqual(expected[0], group);
        for (expected[1]) |setting| {
            try testing.expectEqual(setting, in_order[position]);
            switch (setting) {
                inline else => |known| try testing.expectEqual(group, zui_design.descriptionOf(known).group),
            }
            position += 1;
        }
    }
    try testing.expectEqual(in_order.len, position);
}

fn valueUnlikeTheSystems(comptime Value: type) Value {
    if (Value == zui.Color) return .rgb(0x142434);
    return switch (@typeInfo(Value)) {
        .@"enum" => std.enums.values(Value)[std.enums.values(Value).len - 1],
        .bool => true,
        else => 0.625,
    };
}

test "a need is a choice of the user's that no design has a factor for, and it wins over every design and density" {
    inline for (comptime std.enums.values(zui_design.Setting)) |setting| {
        const name = @tagName(setting);
        const is_name = setting == .design or setting == .density;
        try testing.expectEqual(!is_name and !@hasField(design.Factors, name), zui_design.descriptionOf(setting).is_need);
        if (comptime zui_design.descriptionOf(setting).is_need) {
            const chosen = valueUnlikeTheSystems(zui_design.ValueOf(setting));
            var choices: zui_design.Choices = .{};
            zui_design.choose(&choices, harbor.factors, setting, chosen);
            zui_design.choose(&choices, harbor.factors, .density, .roomy);
            for ([_]design.Factors{ harbor.factors, pier.factors }) |factors| {
                choices.factors = factors;
                const preferences: zui_design.Preferences = .from(&.{}, choices);
                try testing.expectEqual(@as(@TypeOf(@field(preferences, name)), chosen), @field(preferences, name));
            }
        }
    }
}

test "every factor and need has a description, and each setting's value type is its choice's" {
    zui_design.checkDescribed(@TypeOf(zui_design.settings));
    for (std.enums.values(zui_design.Setting)) |setting| {
        switch (setting) {
            inline else => |known| {
                const description = zui_design.descriptionOf(known);
                const Choice = zui_design.ChoiceOf(known);
                const Value = zui_design.ValueOf(known);
                try testing.expect(Choice == Value or Choice == ?Value);
                try testing.expect(description.range[0] < description.range[1]);
            },
        }
    }
    try testing.expectEqual(zui_design.SettingKind.range, zui_design.descriptionOf(.text_scale).kind);
    try testing.expectEqual([2]f32{ 0.5, 2 }, zui_design.descriptionOf(.text_scale).range);
    const density_names = zui_design.descriptionOf(.density).named_from;
    try testing.expectEqualSlices(zui_design.Setting, &.{ .spacing, .text_size }, density_names);
    try testing.expectEqual(null, zui_design.descriptionOf(.color_adjustment).follows_system);
}

test "a need that follows the system reads it through its description" {
    const environment: zui.Environment = .{ .theme = .dark, .contrast = .high, .text_scale = 1.25, .reduced_motion = true, .reduced_transparency = true, .accent = .rgb(0x3584e4) };
    try testing.expectEqual(zui.Environment.Theme.dark, zui_design.descriptionOf(.theme).follows_system.?(&environment).?);
    try testing.expectEqual(@as(f32, 1.25), zui_design.descriptionOf(.text_scale).follows_system.?(&environment).?);
    try testing.expectEqual(design.Pointer.fine, zui_design.descriptionOf(.pointer).follows_system.?(&environment).?);
    const preferences: zui_design.Preferences = .from(&environment, .{});
    try testing.expectEqual(zui.Color.rgb(0x3584e4), preferences.system_accent.?);
    try testing.expectEqual(zui.ReducedMotion.all, preferences.reduced_motion);
    try testing.expectEqual(@as(f32, 0), preferences.transparency);
    try testing.expectEqual(@as(f32, 1), preferences.contrast);
}

fn resolvedAtDensity(density: design.Density) Tokens {
    var factors = pier.factors;
    factors.spacing = zui_design.density_factors.get(density).spacing;
    var tokens: Tokens = .{};
    _ = zui_design.resolve(pier, .{ .factors = factors }, &tokens);
    return tokens;
}

test "resolve allocates nothing and runs at comptime for a design at every named density" {
    for (std.enums.values(design.Density)) |density| {
        const tokens = resolvedAtDensity(density);
        try testing.expectEqual(design.Design.default_spacing.get(zui_design.density_factors.get(density).spacing).space, tokens.spacing);
        try testing.expectEqual(zui.CornerShape.chamfer, tokens.corner_shapes.get(.control));
    }
    const roomy_at_comptime = comptime resolvedAtDensity(.roomy);
    try testing.expectEqual(design.Design.default_spacing.get(.roomy).space, roomy_at_comptime.spacing);
}

const compact_at_comptime: zui_design.Choices = choices: {
    var choices: zui_design.Choices = .{};
    zui_design.choose(&choices, zui_design.default.factors, .density, .compact);
    break :choices choices;
};

test "choices made at comptime are an application's constant, resolved through Preferences.from" {
    try testing.expectEqual(design.Spacing.compact, compact_at_comptime.factors.?.spacing);
    try testing.expectEqual(zui_design.default.factors.corner_shape, compact_at_comptime.factors.?.corner_shape);
    const environment: zui.Environment = .{};
    const preferences: zui_design.Preferences = .from(&environment, compact_at_comptime);
    try testing.expectEqual(design.Density.compact, zui_design.densityOf(preferences.factors.?).?);
}

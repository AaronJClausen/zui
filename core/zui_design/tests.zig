const std = @import("std");
const zui = @import("zui");
const zui_color = @import("zui_color");
const zui_design = @import("zui_design.zig");
const oklab = @import("oklab.zig");
const contrast_solver = @import("contrast.zig");
const color_adjustment = @import("color_adjustment.zig");
const palette = @import("palette.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const FontIdUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .FontId = FontId });
const FontId = enum(u8) { regular, strong, monospace, italic, strong_italic };
const ExtendedUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Color = zui.ExtendedColor });
const Tokens = design.Tokens(Ui, void);

const harbor: design.Design = .{
    .seeds = .{ .accent = .{ .lightness = 0.55, .chroma = 0.14, .hue = 250 }, .neutral = .{ .lightness = 0.5, .chroma = 0.01, .hue = 250 } },
    .factors = .{ .corner_shape = .continuous },
};

const every_spacing = std.enums.values(design.Spacing);

fn spacedAt(presets: design.Factors, spacing: design.Spacing) design.Factors {
    var factors = presets;
    factors.spacing = spacing;
    return factors;
}
const every_theme = std.enums.values(zui.Environment.Theme);
const every_contrast = [_]f32{ 0, 1 };

const poison: zui.Color = .rgba(0x12345601);

/// Tokens whose every field holds a value no resolve writes, so a field
/// still holding it was not written.
fn poisonedTokens() Tokens {
    return .{
        .colors = .initFill(.initFill(poison)),
        .spacing = .initFill(-1),
        .text_padding_scale = -1,
        .text_styles = .initFill(.{ .size = -1 }),
        .italic_text_styles = .initFill(.{ .size = -1 }),
        .corner_radii = .initFill(.all(-1)),
        .corner_shapes = .initFill(.chamfer),
        .target_floors = .initFill(-1),
        .outline_width = -1,
        .state_outline_width = -1,
        .focus_ring_width = -1,
        .measure = -1,
        .motion = .{ .press_scale = -1 },
        .icon_font = std.math.maxInt(u32),
        .kinds = @splat(.{ .surface = poison, .text = .initFill(poison) }),
    };
}

fn expectEveryFieldWritten(tokens: *const Tokens) !void {
    for (tokens.colors.values) |by_role| {
        for (by_role.values) |color| try testing.expect(!color.eql(poison));
    }
    for (tokens.spacing.values) |length| try testing.expect(length >= 0);
    try testing.expect(tokens.text_padding_scale > 0);
    for (tokens.text_styles.values) |text_style| try testing.expect(text_style.size > 0);
    for (tokens.italic_text_styles.values) |text_style| try testing.expect(text_style.size > 0);
    for (tokens.corner_radii.values) |radius| try testing.expect(radius.top_left >= 0 and radius.bottom_right >= 0);
    for (tokens.corner_shapes.values) |shape| try testing.expectEqual(harbor.factors.corner_shape, shape);
    for (tokens.target_floors.values) |floor| try testing.expect(floor >= 0);
    try testing.expect(tokens.outline_width > 0);
    try testing.expect(tokens.state_outline_width > 0);
    try testing.expect(tokens.focus_ring_width > 0);
    try testing.expect(tokens.measure > 0);
    try testing.expect(tokens.motion.press_scale > 0);
    try testing.expectEqual(null, tokens.icon_font);
    for (tokens.kinds) |kind| {
        try testing.expect(!kind.surface.eql(poison));
        for (kind.text.values) |color| try testing.expect(!color.eql(poison));
    }
}

test "Preferences.from takes the environment's settings and the user's choices" {
    const environment: zui.Environment = .{ .theme = .dark, .contrast = .high, .text_scale = 1.5, .reduced_motion = true, .reduced_transparency = true, .accent = .rgb(0x0078d4) };
    const factors: design.Factors = .{ .spacing = .roomy, .corner_radius = .smooth, .accent = .rgb(0xff8800) };
    const preferences: zui_design.Preferences = .from(&environment, .{ .factors = factors, .color_adjustment = .red_green_deutan, .pointer = .coarse });
    try testing.expectEqual(zui_design.Preferences{
        .factors = factors,
        .theme = .dark,
        .contrast = 1,
        .text_scale = 1.5,
        .reduced_motion = .all,
        .transparency = 0,
        .system_accent = .rgb(0x0078d4),
        .color_adjustment = .red_green_deutan,
        .pointer = .coarse,
    }, preferences);
    try testing.expectEqual(zui_design.Preferences{}, zui_design.Preferences.from(&.{}, .{}));
}

test "Preferences.from keeps every preference the user fixed over the system's" {
    const environment: zui.Environment = .{ .theme = .dark, .contrast = .high, .text_scale = 1.5, .reduced_motion = true, .reduced_transparency = true, .accent = .rgb(0x0078d4) };
    const fixed: zui_design.Choices = .{ .theme = .light, .contrast = 0, .text_scale = 0.75, .reduced_motion = .some, .transparency = 0.5, .pointer = .coarse };
    const preferences: zui_design.Preferences = .from(&environment, fixed);
    try testing.expectEqual(zui.Environment.Theme.light, preferences.theme);
    try testing.expectEqual(@as(f32, 0), preferences.contrast);
    try testing.expectEqual(@as(f32, 0.75), preferences.text_scale);
    try testing.expectEqual(zui.ReducedMotion.some, preferences.reduced_motion);
    try testing.expectEqual(@as(f32, 0.5), preferences.transparency);
    try testing.expectEqual(design.Pointer.coarse, preferences.pointer);
}

test "a preference set back to the system's follows the system's next change" {
    var environment: zui.Environment = .{ .theme = .light };
    var choices: zui_design.Choices = .{ .theme = .dark };
    try testing.expectEqual(zui.Environment.Theme.dark, zui_design.Preferences.from(&environment, choices).theme);
    choices.theme = null;
    try testing.expectEqual(zui.Environment.Theme.light, zui_design.Preferences.from(&environment, choices).theme);
    environment.apply(.{ .theme = .dark });
    try testing.expectEqual(zui.Environment.Theme.dark, zui_design.Preferences.from(&environment, choices).theme);
}

test "resolve writes every field in every theme and contrast at every spacing" {
    for (every_theme) |theme| {
        for (every_contrast) |contrast| {
            for (every_spacing) |spacing| {
                var tokens = poisonedTokens();
                _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast, .factors = spacedAt(harbor.factors, spacing) }, &tokens);
                try expectEveryFieldWritten(&tokens);
            }
        }
    }
}

test "a design's own paces, curves and press scale reach the tokens in every theme, each time written from its pace" {
    var springy = harbor;
    springy.motion.state = .{ .pace = .slow, .easing = .linear, .delay = 0.05 };
    springy.motion.drawer = .{ .pace = .quick, .rest_distance = 0.01 };
    springy.motion.press_scale = 0.9;
    for (every_theme) |theme| {
        var tokens = poisonedTokens();
        _ = zui_design.resolve(springy, .{ .theme = theme }, &tokens);
        const target = springy.factors.motion_target;
        try testing.expectEqual(zui.motion.TweenOptions{ .pace = .slow, .easing = .linear, .delay = 0.05, .duration = target.secondsOf(.slow) }, tokens.motion.state);
        try testing.expectEqual(zui.motion.Pace.quick, tokens.motion.drawer.pace);
        try testing.expectEqual(0.01, tokens.motion.drawer.rest_distance);
        try testing.expectApproxEqAbs(target.secondsOf(.quick), tokens.motion.drawer.settlingSeconds(), 1e-5);
        try testing.expectEqual(0.9, tokens.motion.press_scale);
    }
}

const MotionTime = struct { pace: zui.motion.Pace, seconds: f32 };
const motion_kind_count = std.meta.fields(design.Motion).len - 1;

fn motionSecondsOf(motion: design.Motion) [motion_kind_count]MotionTime {
    var times: [motion_kind_count]MotionTime = undefined;
    var count: usize = 0;
    inline for (std.meta.fields(design.Motion)) |field| {
        const kind = @field(motion, field.name);
        if (field.type == zui.motion.TweenOptions) {
            times[count] = .{ .pace = kind.pace, .seconds = kind.duration };
            count += 1;
        } else if (field.type == zui.motion.SpringOptions) {
            times[count] = .{ .pace = kind.pace, .seconds = if (kind.pace == .instant) 0 else kind.settlingSeconds() };
            count += 1;
        }
    }
    return times;
}

test "at every motion style and duration target, every motion's time lies between the target's floor and ceiling" {
    for (std.enums.values(design.MotionStyle)) |motion_style| {
        for (std.enums.values(design.MotionTarget)) |target| {
            var factors = zui_design.default.factors;
            factors.motion_style = motion_style;
            factors.motion_target = target;
            var tokens = poisonedTokens();
            _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &tokens);
            for (motionSecondsOf(tokens.motion)) |time| {
                if (motion_style == .none) {
                    try testing.expectEqual(zui.motion.Pace.instant, time.pace);
                    try testing.expectEqual(0, time.seconds);
                    continue;
                }
                try testing.expect(time.pace != .instant);
                try testing.expect(time.seconds >= target.floorSeconds() - 1e-5);
                try testing.expect(time.seconds <= target.ceilingSeconds() + 1e-5);
            }
        }
    }
}

test "a slower duration target makes every motion take longer, and only a bouncy style passes its target" {
    var times: [2][motion_kind_count]f32 = undefined;
    for ([_]design.MotionTarget{ .faster, .slower }, &times) |target, *row| {
        var factors = zui_design.default.factors;
        factors.motion_target = target;
        var tokens = poisonedTokens();
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &tokens);
        for (motionSecondsOf(tokens.motion), row) |time, *seconds| seconds.* = time.seconds;
    }
    for (times[0], times[1]) |faster, slower| try testing.expect(slower > faster);

    for ([_]design.MotionStyle{ .smooth, .bouncy }) |motion_style| {
        var factors = zui_design.default.factors;
        factors.motion_style = motion_style;
        var tokens = poisonedTokens();
        _ = zui_design.resolve(zui_design.default, .{ .factors = factors }, &tokens);
        const bouncy = motion_style == .bouncy;
        try testing.expectEqual(bouncy, tokens.motion.toggle.damping_ratio < 1);
        try testing.expectEqual(bouncy, tokens.motion.dialog_enter.easing == .overshoot);
        try testing.expect(tokens.motion.state.easing != .overshoot);
        try testing.expect(tokens.motion.dialog_exit.easing != .overshoot);
    }
}

test "spacing, control heights and icon sizes are the design's spacing table at the step" {
    for (every_spacing) |spacing| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, spacing) }, &tokens);
        const lengths = design.Design.default_spacing.get(spacing);
        try testing.expectEqual(lengths.space, tokens.spacing);
        try testing.expectEqual(lengths.control_heights, tokens.control_heights);
        try testing.expectEqual(lengths.icon_sizes, tokens.icon_sizes);
    }
    var custom = harbor;
    custom.spacing.steps.getPtr(.snug).space = .initFill(3);
    var tokens: Tokens = .{};
    _ = zui_design.resolve(custom, .{ .factors = spacedAt(harbor.factors, .snug) }, &tokens);
    try testing.expectEqual(3, tokens.space(.xl));
}

test "past a text scale of 1 a control is its line of text and the room around one at 1, scaled as padding is" {
    const heights_at_two: std.EnumArray(design.Spacing, [3]f32) = .init(.{
        .compact = .{ 40, 46, 58 },
        .snug = .{ 43, 52, 64 },
        .comfortable = .{ 46, 58, 70 },
        .airy = .{ 49, 64, 76 },
        .roomy = .{ 52, 70, 82 },
    });
    for (every_spacing) |spacing| {
        const lengths = design.Design.default_spacing.get(spacing);
        const factors = spacedAt(harbor.factors, spacing);
        var tokens: Tokens = .{};
        for ([_]f32{ 0.5, 1 }) |text_scale| {
            _ = zui_design.resolve(harbor, .{ .factors = factors, .text_scale = text_scale }, &tokens);
            try testing.expectEqual(lengths.control_heights, tokens.control_heights);
            try testing.expectEqual(@TypeOf(tokens.control_height_growth).initFill(0), tokens.control_height_growth);
        }
        for ([_]design.Pointer{ .fine, .coarse }) |pointer| {
            _ = zui_design.resolve(harbor, .{ .factors = factors, .text_scale = 2, .pointer = pointer }, &tokens);
            for (std.enums.values(design.ControlSize), heights_at_two.get(spacing)) |size, height_at_two| {
                const floor: f32 = if (pointer == .coarse) zui_design.touch_floor else 0;
                const least = @max(lengths.control_heights.get(size), floor);
                try testing.expectEqual(@max(height_at_two, floor), tokens.control_heights.get(size));
                try testing.expectEqual(tokens.control_heights.get(size) - least, tokens.control_height_growth.get(size));
            }
        }
    }
}

test "at every text size and text scale past 1 a control holds every line it is labelled in" {
    for (every_spacing) |spacing| for (std.enums.values(design.TextSize)) |text_size| for ([_]f32{ 1.1, 1.5, 2 }) |text_scale| {
        var factors = spacedAt(harbor.factors, spacing);
        factors.text_size = text_size;
        var tokens: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = factors, .text_scale = text_scale }, &tokens);
        for ([_]design.TypeRole{ .label, .label_strong, .body, .body_strong, .numeric }) |role| for (tokens.control_heights.values) |height| {
            try testing.expect(height >= tokens.text_styles.get(role).line_height);
        };
    };
}

test "a design's own spacing at the presets is what it resolves when no factors are chosen" {
    var roomy_by_default = harbor;
    roomy_by_default.factors.spacing = .roomy;
    var tokens: Tokens = .{};
    _ = zui_design.resolve(roomy_by_default, .{}, &tokens);
    try testing.expectEqual(design.Design.default_spacing.get(.roomy).space, tokens.spacing);
}

fn withCornerRadius(presets: design.Factors, corner_radius: design.CornerSize) design.Factors {
    var factors = presets;
    factors.corner_radius = corner_radius;
    return factors;
}

test "corners follow the shape table, and every role moves with the control's corner radius" {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(4), tokens.corner_radii.get(.control));
    try testing.expectEqual(zui.CornerRadius.all(8), tokens.corner_radii.get(.container));
    try testing.expectEqual(zui.CornerRadius.all(zui_design.bubble_radius), tokens.corner_radii.get(.chip));

    _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, .compact) }, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(2), tokens.corner_radii.get(.control));
    _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, .snug) }, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(4), tokens.corner_radii.get(.control));

    _ = zui_design.resolve(harbor, .{ .factors = withCornerRadius(harbor.factors, .square) }, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(0), tokens.corner_radii.get(.control));
    try testing.expectEqual(zui.CornerRadius.all(4), tokens.corner_radii.get(.container));
    try testing.expectEqual(zui.CornerRadius.all(16), tokens.corner_radii.get(.chip));

    _ = zui_design.resolve(harbor, .{ .factors = withCornerRadius(harbor.factors, .smooth) }, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(8), tokens.corner_radii.get(.control));
    try testing.expectEqual(zui.CornerRadius.all(16), tokens.corner_radii.get(.container));
    try testing.expectEqual(zui.CornerRadius.all(zui_design.bubble_radius), tokens.corner_radii.get(.chip));

    _ = zui_design.resolve(harbor, .{ .factors = withCornerRadius(harbor.factors, .bubble) }, &tokens);
    try testing.expectEqual(zui.CornerRadius.all(zui_design.bubble_radius), tokens.corner_radii.get(.control));
    try testing.expectEqual(zui.CornerRadius.all(zui_design.bubble_radius), tokens.corner_radii.get(.container));

    for (std.enums.values(design.CornerSize)) |size| {
        try testing.expectEqual(size, zui_design.cornerSizeMovedBy(size, 0));
    }
    try testing.expectEqual(.square, zui_design.cornerSizeMovedBy(.square, -1));
    try testing.expectEqual(.bubble, zui_design.cornerSizeMovedBy(.bubble, 1));
    try testing.expectEqual(.soft, zui_design.cornerSizeMovedBy(.sharp, 2));
}

test "the corner shape is a factor, and the design's preset where none is chosen" {
    var tokens: Tokens = .{};
    var factors = harbor.factors;
    factors.corner_shape = .chamfer;
    _ = zui_design.resolve(harbor, .{ .factors = factors }, &tokens);
    for (tokens.corner_shapes.values) |shape| try testing.expectEqual(zui.CornerShape.chamfer, shape);
    _ = zui_design.resolve(harbor, .{}, &tokens);
    for (tokens.corner_shapes.values) |shape| try testing.expectEqual(zui.CornerShape.continuous, shape);
}

test "every role's chamfer, at every corner size and spacing, leaves a straight third of every side on the shortest part it is drawn on, or the part is round" {
    var tokens: Tokens = .{};
    var factors = harbor.factors;
    factors.corner_shape = .chamfer;
    for (std.enums.values(design.CornerSize)) |size| for (every_spacing) |spacing| {
        factors.corner_radius = size;
        factors.spacing = spacing;
        _ = zui_design.resolve(harbor, .{ .factors = factors }, &tokens);
        for (std.enums.values(design.ShapeRole)) |role| {
            errdefer std.debug.print("the {t} role at corner size {t}, {t} spacing\n", .{ role, size, spacing });
            const radius = tokens.corner_radii.get(role);
            var shorter_side: f32 = 1;
            while (shorter_side <= 128) : (shorter_side += 1) {
                for ([_]zui.Rect{ .{ .width = shorter_side, .height = shorter_side }, .{ .width = shorter_side * 3, .height = shorter_side } }) |part| {
                    const cut = zui.CornerShape.chamfer.radiusIn(radius, part);
                    switch (zui.CornerShape.chamfer.drawnAt(cut, part)) {
                        .round => try testing.expectEqual(shorter_side / 2, cut.top_left),
                        .chamfer => try testing.expect(shorter_side - 2 * cut.top_left >= shorter_side / 3 - 1e-4),
                        .continuous => unreachable,
                    }
                }
            }
        }
    };
}

test "a chamfer cuts as much as a round corner of its size takes away, and round and continuous radii are the size table's" {
    var tokens: Tokens = .{};
    var factors = harbor.factors;
    for (std.enums.values(zui.CornerShape)) |shape| for (std.enums.values(design.CornerSize)) |size| for (every_spacing) |spacing| {
        factors.corner_shape = shape;
        factors.corner_radius = size;
        factors.spacing = spacing;
        _ = zui_design.resolve(harbor, .{ .factors = factors }, &tokens);
        for (std.enums.values(design.ShapeRole)) |role| {
            const role_size = zui_design.cornerSizeMovedBy(harbor.shapes.get(role), @as(i8, @intFromEnum(size)) - @intFromEnum(harbor.shapes.get(.control)));
            const round_radius = zui_design.cornerRadiusOf(role_size, spacing);
            const radius = tokens.corner_radii.get(role).top_left;
            if (shape != .chamfer or role_size == .bubble) {
                try testing.expectEqual(round_radius, radius);
                continue;
            }
            const round_area = (1 - std.math.pi / 4.0) * round_radius * round_radius;
            try testing.expectApproxEqAbs(round_area, radius * radius / 2, 1e-3);
        }
    };
}

test "target floors hold at every spacing, and a coarse pointer raises them" {
    for (every_spacing) |spacing| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, spacing) }, &tokens);
        try testing.expectEqual(0, tokens.target_floors.get(.none));
        try testing.expectEqual(24, tokens.target_floors.get(.pointer));
        try testing.expectEqual(44, tokens.target_floors.get(.touch));
        try testing.expectEqual(2, tokens.focus_ring_width);

        _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, spacing), .pointer = .coarse }, &tokens);
        try testing.expectEqual(44, tokens.target_floors.get(.pointer));
        for (tokens.control_heights.values) |height| try testing.expect(height >= zui_design.touch_floor);
    }
}

test "border width sets the outlines and the ring, which is wider than the outline it replaces at every step" {
    const expected: std.EnumArray(zui.design.BorderWidth, [3]f32) = .init(.{
        .none = .{ 0, 1, 2 },
        .thin = .{ 1, 1, 2 },
        .medium = .{ 1.5, 1.5, 2.5 },
        .thick = .{ 2, 2, 3 },
    });
    for (std.enums.values(zui.design.BorderWidth)) |border_width| {
        var factors = harbor.factors;
        factors.border_width = border_width;
        var tokens: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = factors }, &tokens);
        const widths = expected.get(border_width);
        try testing.expectEqual(widths[0], tokens.outline_width);
        try testing.expectEqual(widths[1], tokens.state_outline_width);
        try testing.expectEqual(widths[2], tokens.focus_ring_width);
        try testing.expect(tokens.focus_ring_width > tokens.state_outline_width);
        try testing.expectEqual(zui_design.focus_ring_offset, tokens.focus_ring_offset);

        _ = zui_design.resolve(harbor, .{ .factors = factors, .contrast = 1 }, &tokens);
        try testing.expect(tokens.outline_width >= 1);
        try testing.expect(tokens.state_outline_width >= 1);
        try testing.expect(tokens.focus_ring_width > tokens.state_outline_width);
    }
}

test "text scale reaches padding by half, captions fully and display by its square root" {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    try testing.expectEqual(1, tokens.text_padding_scale);
    try testing.expectEqual(15, tokens.text_styles.get(.body).size);
    try testing.expectApproxEqAbs(15 * 1.2, tokens.text_styles.get(.title).size, 0.001);
    try testing.expectApproxEqAbs(15.0 / (1.2 * 1.2), tokens.text_styles.get(.caption).size, 0.001);
    const caption = tokens.text_styles.get(.caption).size;
    const display = tokens.text_styles.get(.display).size;

    _ = zui_design.resolve(harbor, .{ .text_scale = 2 }, &tokens);
    try testing.expectEqual(1.5, tokens.text_padding_scale);
    try testing.expectApproxEqAbs(caption * 2, tokens.text_styles.get(.caption).size, 0.001);
    try testing.expectApproxEqAbs(display * @sqrt(2.0), tokens.text_styles.get(.display).size, 0.001);
}

test "the default spacing table is the spec's tier, height and icon tables, cell by cell, and resolves as it is" {
    const ByStep = [5]f32;
    const TierRow = struct { tier: design.Space, steps: ByStep };
    const spec_tiers = [_]TierRow{
        .{ .tier = .none, .steps = .{ 0, 0, 0, 0, 0 } },
        .{ .tier = .hair, .steps = .{ 1, 1, 1, 1, 2 } },
        .{ .tier = .xs, .steps = .{ 2, 3, 4, 5, 6 } },
        .{ .tier = .s, .steps = .{ 4, 6, 8, 9, 10 } },
        .{ .tier = .m, .steps = .{ 8, 10, 12, 14, 16 } },
        .{ .tier = .l, .steps = .{ 12, 14, 16, 20, 24 } },
        .{ .tier = .xl, .steps = .{ 16, 20, 24, 28, 32 } },
        .{ .tier = .xxl, .steps = .{ 24, 28, 32, 40, 48 } },
    };
    const SizeRow = struct { size: design.ControlSize, heights: ByStep, icons: ByStep };
    const spec_sizes = [_]SizeRow{
        .{ .size = .small, .heights = .{ 24, 26, 28, 30, 32 }, .icons = .{ 12, 14, 16, 16, 16 } },
        .{ .size = .medium, .heights = .{ 28, 32, 36, 40, 44 }, .icons = .{ 16, 18, 20, 22, 24 } },
        .{ .size = .large, .heights = .{ 36, 40, 44, 48, 52 }, .icons = .{ 20, 22, 24, 26, 28 } },
    };
    try testing.expectEqual(std.enums.values(design.Space).len, spec_tiers.len);
    const table = design.Design.default_spacing;
    for (every_spacing, 0..) |spacing, column| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, spacing) }, &tokens);
        for (spec_tiers) |row| {
            try testing.expectEqual(row.steps[column], table.get(spacing).space.get(row.tier));
            try testing.expectEqual(row.steps[column], tokens.space(row.tier));
        }
        for (spec_sizes) |row| {
            try testing.expectEqual(row.heights[column], tokens.control_heights.get(row.size));
            try testing.expectEqual(row.icons[column], tokens.icon_sizes.get(row.size));
        }
    }
}

test "fromSpaces makes the steps between from three columns, with the default's heights and icons" {
    const compact: std.EnumArray(design.Space, f32) = .initFill(2);
    const comfortable: std.EnumArray(design.Space, f32) = .initFill(5);
    const roomy: std.EnumArray(design.Space, f32) = .initFill(10);
    const table: design.SpacingTable = .fromSpaces(compact, comfortable, roomy);
    try testing.expectEqual(3, table.get(.snug).space.get(.m));
    try testing.expectEqual(7, table.get(.airy).space.get(.m));
    try testing.expectEqual(design.Design.default_spacing.get(.airy).control_heights, table.get(.airy).control_heights);
    try testing.expectEqual(design.Design.default_spacing.get(.compact).icon_sizes, table.get(.compact).icon_sizes);
}

test "spacing is not one factor: xs and s grow more than xl and xxl from compact to roomy, and shrink more to compact" {
    const table = design.Design.default_spacing;
    const small_tiers = [_]design.Space{ .xs, .s };
    const large_tiers = [_]design.Space{ .xl, .xxl };
    for (small_tiers) |small| {
        for (large_tiers) |large| {
            const small_growth = table.get(.roomy).space.get(small) / table.get(.compact).space.get(small);
            const large_growth = table.get(.roomy).space.get(large) / table.get(.compact).space.get(large);
            try testing.expect(small_growth > large_growth);

            const small_shrink = table.get(.compact).space.get(small) / table.get(.comfortable).space.get(small);
            const large_shrink = table.get(.compact).space.get(large) / table.get(.comfortable).space.get(large);
            try testing.expect(small_shrink < large_shrink);
        }
    }
}

const DensityProbe = struct {
    pub const Part = enum { button, label, close, panel };

    pub const zuiAppearance = design.Appearance(Part, .{
        .button = .{ .surface = .accent, .shape = .control, .padding = .{ .x = .m, .y = .s }, .gap = .xs, .target = .pointer },
        .label = .{ .text = .on_accent, .type = .label, .on = .button, .padding = .{ .x = .s, .y = .xs } },
        .close = .{ .icon = .on_accent, .on = .button, .padding = .{ .x = .xs, .y = .xs }, .target = .touch },
        .panel = .{ .surface = .surface, .padding = .{ .x = .xl, .y = .l }, .gap = .m },
    });
};

const every_text_scale = [_]f32{ 1, 1.5, 2 };

test "a pointer target is 24 on each side and a touch target 44, at every spacing, and focused parts ring 2 wide" {
    for (every_theme) |theme| {
        for (every_contrast) |contrast| {
            for (every_spacing) |spacing| {
                for (every_text_scale) |text_scale| {
                    for ([_]design.Pointer{ .fine, .coarse }) |pointer| {
                        var tokens: Tokens = .{};
                        _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast, .factors = spacedAt(harbor.factors, spacing), .text_scale = text_scale, .pointer = pointer }, &tokens);
                        const pointer_floor: f32 = if (pointer == .coarse) 44 else 24;
                        for (std.enums.values(zui.WidgetState)) |state| {
                            try testing.expectEqual([2]f32{ pointer_floor, pointer_floor }, tokens.look(DensityProbe, .button, state).min_size);
                            try testing.expectEqual([2]f32{ 44, 44 }, tokens.look(DensityProbe, .close, state).min_size);
                            try testing.expectEqual([2]f32{ 0, 0 }, tokens.look(DensityProbe, .panel, state).min_size);
                        }
                        const focus = tokens.colors.get(.focused).get(.focus);
                        for ([_]DensityProbe.Part{ .button, .close }) |part| {
                            const ring = tokens.look(DensityProbe, part, .focused).decoration.border.?;
                            try testing.expectEqual(zui.Edges.all(2), ring.widths);
                            try testing.expect(ring.color.eql(focus));
                        }
                        try testing.expectEqual(null, tokens.look(DensityProbe, .panel, .focused).decoration.border);
                    }
                }
            }
        }
    }
}

test "a part that draws text pads by its tiers times half of text scale past 1, and no other part is scaled" {
    for (every_spacing) |spacing| {
        const tiers = design.Design.default_spacing.get(spacing).space;
        for (every_text_scale) |text_scale| {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(harbor, .{ .factors = spacedAt(harbor.factors, spacing), .text_scale = text_scale }, &tokens);
            const text_padding_scale = 1 + (text_scale - 1) / 2;
            for (std.enums.values(zui.WidgetState)) |state| {
                try testing.expectEqual(
                    zui.Edges.symmetric(tiers.get(.s) * text_padding_scale, tiers.get(.xs) * text_padding_scale),
                    tokens.look(DensityProbe, .label, state).padding,
                );
                try testing.expectEqual(zui.Edges.symmetric(tiers.get(.m), tiers.get(.s)), tokens.look(DensityProbe, .button, state).padding);
                try testing.expectEqual(tiers.get(.xs), tokens.look(DensityProbe, .button, state).gap);
                try testing.expectEqual(zui.Edges.all(tiers.get(.xs)), tokens.look(DensityProbe, .close, state).padding);
                try testing.expectEqual(zui.Edges.symmetric(tiers.get(.xl), tiers.get(.l)), tokens.look(DensityProbe, .panel, state).padding);
            }
        }
    }
    var doubled: Tokens = .{};
    _ = zui_design.resolve(harbor, .{ .text_scale = 2 }, &doubled);
    try testing.expectEqual(zui.Edges.symmetric(12, 6), doubled.look(DensityProbe, .label, .idle).padding);
}

const atkinson_hyperlegible_regular: design.FaceMetrics = .{ .ascent = 950, .descent = -290, .x_height = 496, .cap_height = 668 };
const liberation_mono_regular: design.FaceMetrics = .{ .ascent = 1705, .descent = -615, .x_height = 1082, .cap_height = 1349 };

fn xHeightOf(text_style: anytype, face: design.FaceMetrics) f32 {
    return text_style.size * face.xHeightPerSize();
}

fn withFaces(faces: design.Design.Faces) design.Design {
    var with_faces = harbor;
    with_faces.type.faces = faces;
    return with_faces;
}

test "two bundled faces of different x-heights set body text at the design's x-height" {
    const faces = [_]design.FaceMetrics{ atkinson_hyperlegible_regular, liberation_mono_regular };
    try testing.expect(@abs(15 * faces[0].xHeightPerSize() - 15 * faces[1].xHeightPerSize()) > 0.5);
    var body_x_heights: [faces.len]f32 = undefined;
    for (faces, &body_x_heights) |face, *body_x_height| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(withFaces(.{ .regular = face }), .{}, &tokens);
        body_x_height.* = xHeightOf(tokens.text_styles.get(.body), face);
        try testing.expectApproxEqAbs(harbor.type.x_height, body_x_height.*, 0.001);
    }
    try testing.expect(@abs(body_x_heights[0] - body_x_heights[1]) <= 0.5);

    var tokens: Tokens = .{};
    _ = zui_design.resolve(withFaces(.{ .regular = atkinson_hyperlegible_regular, .monospace = liberation_mono_regular }), .{}, &tokens);
    try testing.expectApproxEqAbs(xHeightOf(tokens.text_styles.get(.body), atkinson_hyperlegible_regular), xHeightOf(tokens.text_styles.get(.code), liberation_mono_regular), 0.001);
    try testing.expectApproxEqAbs(15, tokens.text_styles.get(.body).size, 0.001);
    try testing.expectApproxEqAbs(15, tokens.text_styles.get(.body_strong).size, 0.001);
    try testing.expect(tokens.text_styles.get(.numeric).size < 15);
}

test "FaceMetrics takes a font system's metrics, and metrics with no height leave body_size" {
    const FontSystemMetrics = struct { ascent: f32, descent: f32, line_gap: f32, x_height: f32, cap_height: f32 };
    const measured: FontSystemMetrics = .{ .ascent = 950, .descent = -290, .line_gap = 0, .x_height = 496, .cap_height = 668 };
    try testing.expectEqual(atkinson_hyperlegible_regular, design.FaceMetrics.of(measured));
    try testing.expectApproxEqAbs(0.4, atkinson_hyperlegible_regular.xHeightPerSize(), 0.0001);
    const flat: design.FaceMetrics = .{ .ascent = 0, .descent = 0, .x_height = 0, .cap_height = 0 };
    try testing.expectEqual(harbor.type.body_size, zui_design.bodySizeIn(harbor.type, flat));
    try testing.expectEqual(harbor.type.body_size, zui_design.bodySizeIn(harbor.type, null));
}

test "at text_scale 2 body text doubles and display grows by at most 1.5 times" {
    for ([_]design.Design.Faces{ .{}, .{ .regular = liberation_mono_regular, .monospace = liberation_mono_regular } }) |faces| {
        var normal: Tokens = .{};
        _ = zui_design.resolve(withFaces(faces), .{}, &normal);
        var doubled: Tokens = .{};
        _ = zui_design.resolve(withFaces(faces), .{ .text_scale = 2 }, &doubled);
        for ([_]design.TypeRole{ .caption, .label, .body, .body_strong, .code, .numeric }) |role| {
            try testing.expectApproxEqAbs(2 * normal.text_styles.get(role).size, doubled.text_styles.get(role).size, 0.001);
        }
        var growth_before: f32 = 2;
        for ([_]design.TypeRole{ .title, .headline, .display }) |role| {
            const growth = doubled.text_styles.get(role).size / normal.text_styles.get(role).size;
            try testing.expect(growth < growth_before);
            growth_before = growth;
        }
        try testing.expect(growth_before <= 1.5);
    }
}

test "every role's line height is on the 4-unit grid, from 1.5 times its size at 14 to 1.15 at 40" {
    for ([_]f32{ 1, 1.5, 2, 3 }) |text_scale| {
        for ([_]design.Design.Faces{ .{}, .{ .regular = atkinson_hyperlegible_regular, .monospace = liberation_mono_regular } }) |faces| {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(withFaces(faces), .{ .text_scale = text_scale }, &tokens);
            for (tokens.text_styles.values) |text_style| {
                try testing.expectEqual(0, @rem(text_style.line_height, 4));
                try testing.expect(text_style.line_height >= text_style.size);
                try testing.expectEqual(zui_design.lineHeightFor(text_style.size), text_style.line_height);
            }
        }
    }
    try testing.expectEqual(16, zui_design.lineHeightFor(10));
    try testing.expectEqual(20, zui_design.lineHeightFor(14));
    try testing.expectEqual(48, zui_design.lineHeightFor(40));
    try testing.expectEqual(68, zui_design.lineHeightFor(60));
    for ([_]f32{ 8, 14, 20, 27, 33, 40, 52 }) |size| {
        const leading: f32 = if (size <= 14) 1.5 else if (size >= 40) 1.15 else 1.5 - 0.35 * (size - 14) / 26;
        try testing.expect(@abs(zui_design.lineHeightFor(size) - size * leading) <= 2);
    }
}

test "tracking is +1% at 12 and below, none at 16, and -2% at 32 and above, in proportion between" {
    try testing.expectApproxEqAbs(0.08, zui_design.trackingFor(8), 0.0001);
    try testing.expectApproxEqAbs(0.12, zui_design.trackingFor(12), 0.0001);
    try testing.expectApproxEqAbs(0.07, zui_design.trackingFor(14), 0.0001);
    try testing.expectEqual(0, zui_design.trackingFor(16));
    try testing.expectApproxEqAbs(-0.24, zui_design.trackingFor(24), 0.0001);
    try testing.expectApproxEqAbs(-0.64, zui_design.trackingFor(32), 0.0001);
    try testing.expectApproxEqAbs(-0.96, zui_design.trackingFor(48), 0.0001);

    var tokens: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    for (tokens.text_styles.values) |text_style| try testing.expectEqual(zui_design.trackingFor(text_style.size), text_style.letter_spacing);
    try testing.expect(tokens.text_styles.get(.caption).letter_spacing > 0);
    try testing.expect(tokens.text_styles.get(.display).letter_spacing < 0);
}

test "the measure is 66 characters of half the body size, in the body face" {
    for ([_]design.Design.Faces{ .{}, .{ .regular = liberation_mono_regular } }) |faces| {
        for ([_]f32{ 1, 2 }) |text_scale| {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(withFaces(faces), .{ .text_scale = text_scale }, &tokens);
            try testing.expectApproxEqAbs(66 * 0.5 * tokens.text_styles.get(.body).size, tokens.measure, 0.001);
        }
    }
}

test "text styles take the design's fonts in the context's FontId" {
    var with_fonts = harbor;
    with_fonts.type.fonts = .{ .regular = 0, .strong = 1, .monospace = 2 };
    var tokens: design.Tokens(FontIdUi, void) = .{};
    _ = zui_design.resolve(with_fonts, .{}, &tokens);
    try testing.expectEqual(FontId.regular, tokens.text_styles.get(.body).font);
    try testing.expectEqual(FontId.strong, tokens.text_styles.get(.body_strong).font);
    try testing.expectEqual(FontId.monospace, tokens.text_styles.get(.code).font);
}

test "every type role's italic is its upright style when the design gives no italics" {
    var with_fonts = harbor;
    with_fonts.type.fonts = .{ .regular = 0, .strong = 1, .monospace = 2 };
    for ([_]design.Design.Faces{ .{}, .{ .regular = atkinson_hyperlegible_regular, .strong = atkinson_hyperlegible_regular, .monospace = liberation_mono_regular } }) |faces| {
        with_fonts.type.faces = faces;
        var tokens: design.Tokens(FontIdUi, void) = .{};
        _ = zui_design.resolve(with_fonts, .{ .text_scale = 1.5 }, &tokens);
        for (std.enums.values(design.TypeRole)) |role| {
            try testing.expectEqual(tokens.text_styles.get(role), tokens.italic_text_styles.get(role));
        }
    }
}

test "every type role's italic is set in its font's italic, sized by the italic's own face" {
    const narrower_italic: design.FaceMetrics = .{ .ascent = 950, .descent = -290, .x_height = 470, .cap_height = 668 };
    var with_italics = harbor;
    with_italics.type.fonts = .{ .regular = 0, .strong = 1, .monospace = 2, .italic = 3, .strong_italic = 4 };
    with_italics.type.faces = .{ .regular = atkinson_hyperlegible_regular, .strong = atkinson_hyperlegible_regular, .monospace = liberation_mono_regular, .italic = narrower_italic };
    var tokens: design.Tokens(FontIdUi, void) = .{};
    _ = zui_design.resolve(with_italics, .{}, &tokens);
    for (std.enums.values(design.TypeRole)) |role| {
        const upright = tokens.text_styles.get(role);
        const italic = tokens.italic_text_styles.get(role);
        switch (upright.font) {
            .regular => {
                try testing.expectEqual(FontId.italic, italic.font);
                try testing.expectApproxEqAbs(xHeightOf(upright, atkinson_hyperlegible_regular), xHeightOf(italic, narrower_italic), 0.001);
                try testing.expect(italic.size > upright.size);
            },
            .strong => {
                try testing.expectEqual(FontId.strong_italic, italic.font);
                try testing.expectEqual(upright.size, italic.size);
            },
            .monospace => try testing.expectEqual(upright, italic),
            .italic, .strong_italic => return error.TestUnexpectedResult,
        }
        try testing.expectEqual(zui_design.lineHeightFor(italic.size), italic.line_height);
        try testing.expectEqual(zui_design.trackingFor(italic.size), italic.letter_spacing);
    }
}

test "resolve runs at comptime in every theme and contrast" {
    const resolved = comptime resolved: {
        var all: [2][2]Tokens = undefined;
        for (every_theme, &all) |theme, *by_contrast| {
            for (every_contrast, by_contrast) |contrast, *tokens| {
                tokens.* = poisonedTokens();
                _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast }, tokens);
            }
        }
        break :resolved all;
    };
    for (resolved) |by_contrast| {
        for (by_contrast) |tokens| try expectEveryFieldWritten(&tokens);
    }
}

test "OKLab round-trips sRGB and keeps a mapped color in gamut" {
    for ([_]zui.Color{ .rgb(0x000000), .rgb(0xffffff), .rgb(0x3366ff), .rgb(0xff8800), .rgb(0x10a050) }) |color| {
        const linear = oklab.gamutMappedLinear(oklab.oklchOfColor(color));
        const back = zui_color.colorOfLinear(linear, 1);
        inline for (.{ "r", "g", "b" }) |channel| {
            try testing.expect(@abs(@as(i16, @field(color, channel)) - @as(i16, @field(back, channel))) <= 1);
        }
    }
    const too_vivid: design.Oklch = .{ .lightness = 0.9, .chroma = 0.4, .hue = 264 };
    try testing.expect(zui_color.isInGamut(oklab.gamutMappedLinear(too_vivid)));
}

const Roles = enum {
    brand,
    on_brand,
    chart_line,
    badge,
    on_badge,
    on_chart_label,

    pub const zuiPairs = .{
        .brand = .on_brand,
        .on_brand = .brand,
        .chart_line = .surface,
        .badge = .on_badge,
        .on_badge = .accent_container,
        .on_chart_label = .chart_line,
    };
};

fn palettesOf(seeds: design.Design.Seeds, preferences: zui_design.Preferences) zui_design.PalettesByState {
    var repairs: zui_design.Repairs = .{};
    return zui_design.palettesFor(.{ .seeds = seeds }, preferences, &repairs);
}

fn withAccent(accent: zui.Color) design.Factors {
    var factors = harbor.factors;
    factors.accent = accent;
    return factors;
}

fn hueDistance(from: f32, to: f32) f32 {
    const apart = @abs(from - to);
    return @min(apart, 360 - apart);
}

fn relativeLuminance(color: zui.ExtendedColor) f32 {
    return 0.2126 * @as(f32, color.r) + 0.7152 * @as(f32, color.g) + 0.0722 * @as(f32, color.b);
}

fn wcagRatio(foreground: zui.ExtendedColor, background: zui.ExtendedColor) f32 {
    const lighter = @max(relativeLuminance(foreground), relativeLuminance(background));
    const darker = @min(relativeLuminance(foreground), relativeLuminance(background));
    return (lighter + 0.05) / (darker + 0.05);
}

test "a seed of each of twelve hues resolves in gamut and without NaN in every scheme" {
    for (0..12) |step| {
        const hue: f32 = @floatFromInt(step * 30);
        var seeded = harbor;
        seeded.seeds = .{ .accent = .{ .lightness = 0.6, .chroma = 0.25, .hue = hue }, .neutral = .{ .lightness = 0.5, .chroma = 0.03, .hue = hue }, .danger_hue = hue };
        for (every_theme) |theme| {
            for (every_contrast) |contrast| {
                for ([_]f32{ 0, 1 }) |transparency| {
                    var tokens: design.Tokens(ExtendedUi, void) = .{};
                    _ = zui_design.resolve(seeded, .{ .theme = theme, .contrast = contrast, .transparency = transparency }, &tokens);
                    for (tokens.colors.values) |by_role| {
                        for (by_role.values) |color| {
                            inline for (.{ "r", "g", "b", "a" }) |channel| {
                                const value: f32 = @field(color, channel);
                                try testing.expect(!std.math.isNan(value));
                                try testing.expect(value >= 0 and value <= 1);
                            }
                        }
                    }
                }
            }
        }
    }
}

test "roles take their seed's hue, and a chosen accent replaces it" {
    const palettes = palettesOf(harbor.seeds, .{});
    const idle = palettes.get(.idle);
    try testing.expectEqual(250, idle.get(.accent).color.hue);
    try testing.expectEqual(250, idle.get(.surface).color.hue);
    try testing.expectApproxEqAbs(0.01, idle.get(.surface).color.chroma, 0.0001);
    try testing.expect(hueDistance(idle.get(.danger).color.hue, 27) < 1);

    const orange: zui.Color = .rgb(0xff8800);
    const chosen = palettesOf(harbor.seeds, .{ .factors = withAccent(orange) }).get(.idle);
    const orange_hue = oklab.oklchOfColor(orange).hue;
    try testing.expectApproxEqAbs(orange_hue, chosen.get(.accent).color.hue, 0.01);
    try testing.expectApproxEqAbs(orange_hue, chosen.get(.focus).color.hue, 0.01);
    try testing.expectEqual(idle.get(.surface), chosen.get(.surface));

    var with_hues = harbor;
    with_hues.seeds.success_hue = 180;
    try testing.expectEqual(180, palettesOf(with_hues.seeds, .{}).get(.idle).get(.success).color.hue);
}

test "dark raises its surfaces lighter, and high contrast moves text further from its surface" {
    for (every_contrast) |contrast| {
        const dark = palettesOf(harbor.seeds, .{ .theme = .dark, .contrast = contrast }).get(.idle);
        try testing.expect(dark.get(.surface_raised).color.lightness > dark.get(.surface).color.lightness);
        try testing.expect(dark.get(.surface).color.lightness > dark.get(.background).color.lightness);
        try testing.expect(dark.get(.on_surface).color.lightness > dark.get(.surface).color.lightness);
        const light = palettesOf(harbor.seeds, .{ .contrast = contrast }).get(.idle);
        try testing.expect(light.get(.on_surface).color.lightness < light.get(.surface).color.lightness);
    }
    for (every_theme) |theme| {
        const normal = palettesOf(harbor.seeds, .{ .theme = theme }).get(.idle);
        const high = palettesOf(harbor.seeds, .{ .theme = theme, .contrast = 1 }).get(.idle);
        const normal_apart = @abs(normal.get(.on_surface).color.lightness - normal.get(.surface).color.lightness);
        const high_apart = @abs(high.get(.on_surface).color.lightness - high.get(.surface).color.lightness);
        try testing.expect(high_apart > normal_apart);
    }
}

test "on_surface on surface meets WCAG 2's 4.5:1 before contrast is solved" {
    for (every_theme) |theme| {
        for (every_contrast) |contrast| {
            var tokens: design.Tokens(ExtendedUi, void) = .{};
            _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast }, &tokens);
            const idle = tokens.colors.get(.idle);
            try testing.expect(wcagRatio(idle.get(.on_surface), idle.get(.surface)) >= 4.5);
        }
    }
}

test "a fill's state layers differ from idle, its text stays, and disabled greys and fades" {
    for (every_theme) |theme| {
        for (every_contrast) |contrast| {
            var tokens: Tokens = .{};
            _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast }, &tokens);
            for ([_]design.ColorRole{ .surface, .accent, .accent_container, .secondary_container, .danger, .warning, .success }) |fill| {
                const idle = tokens.colors.get(.idle).get(fill);
                const hovered = tokens.colors.get(.hovered).get(fill);
                const pressed = tokens.colors.get(.pressed).get(fill);
                try testing.expect(!hovered.eql(idle));
                try testing.expect(!pressed.eql(idle));
                try testing.expect(!pressed.eql(hovered));
                try testing.expect(!tokens.colors.get(.focused).get(fill).eql(idle));
            }
            for ([_]design.ColorRole{ .accent, .on_accent, .on_surface, .outline }) |role| {
                const disabled = tokens.colors.get(.disabled).get(role);
                try testing.expect(disabled.a < tokens.colors.get(.idle).get(role).a);
                try testing.expect(disabled.r == disabled.g or @abs(@as(i16, disabled.r) - @as(i16, disabled.g)) <= 2);
            }
            try testing.expectEqual(tokens.colors.get(.idle).get(.on_accent), tokens.colors.get(.hovered).get(.on_accent));
            try testing.expectEqual(tokens.colors.get(.idle).get(.background), tokens.colors.get(.disabled).get(.background));
        }
    }
}

test "the scrim grows more opaque as transparency falls" {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &tokens);
    const translucent = tokens.colors.get(.idle).get(.scrim).a;
    _ = zui_design.resolve(harbor, .{ .transparency = 0.5 }, &tokens);
    const between = tokens.colors.get(.idle).get(.scrim).a;
    _ = zui_design.resolve(harbor, .{ .transparency = 0 }, &tokens);
    try testing.expect(between > translucent and tokens.colors.get(.idle).get(.scrim).a > between);
}

test "extra roles take the colors of the built-in roles their pairs name" {
    try testing.expectEqual(.accent, comptime zui_design.builtInRoleOf(Roles, .brand));
    try testing.expectEqual(.on_accent, comptime zui_design.builtInRoleOf(Roles, .on_brand));
    try testing.expectEqual(.on_surface, comptime zui_design.builtInRoleOf(Roles, .chart_line));
    try testing.expectEqual(.on_accent_container, comptime zui_design.builtInRoleOf(Roles, .on_badge));
    try testing.expectEqual(.accent_container, comptime zui_design.builtInRoleOf(Roles, .badge));
    try testing.expectEqual(.surface, comptime zui_design.builtInRoleOf(Roles, .on_chart_label));

    var tokens: design.Tokens(Ui, Roles) = .{};
    _ = zui_design.resolve(harbor, .{ .theme = .dark }, &tokens);
    for (std.enums.values(zui.WidgetState)) |state| {
        try testing.expectEqual(tokens.colors.get(state).get(.accent), tokens.extra_colors.get(state).get(.brand));
        try testing.expectEqual(tokens.colors.get(state).get(.on_surface), tokens.extra_colors.get(state).get(.chart_line));
    }
}

const KindRoles = enum {
    panel,
    on_panel,
    well,
    on_well,

    pub const zuiKinds = .{
        .panel = design.SurfaceKind{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } },
        .well = design.SurfaceKind{ .depth = .sunken },
    };
    pub const zuiPairs = .{ .on_panel = .panel, .on_well = .well };
};

test "an extra role that declares a kind takes that kind's color, and its pair the text on it, layered as a fill" {
    try testing.expectEqual(zui_design.ExtraColoring{ .text_on = KindRoles.zuiKinds.panel }, comptime zui_design.extraColoringOf(KindRoles, .on_panel));
    for (every_theme) |theme| {
        var tokens: design.Tokens(Ui, KindRoles) = .{};
        _ = zui_design.resolve(harbor, .{ .theme = theme }, &tokens);
        const panel = tokens.kind(KindRoles.zuiKinds.panel);
        const well = tokens.kind(.{ .depth = .sunken });
        const idle = tokens.extra_colors.get(.idle);
        try testing.expectEqual(panel.surface, idle.get(.panel));
        try testing.expectEqual(panel.text.get(.regular), idle.get(.on_panel));
        try testing.expectEqual(well.surface, idle.get(.well));
        try testing.expectEqual(tokens.colors.get(.idle).get(.surface_sunken), idle.get(.well));
        try testing.expectEqual(panel.text.get(.regular), tokens.extra_colors.get(.pressed).get(.on_panel));
        const pressed = oklab.oklchOfColor(tokens.extra_colors.get(.pressed).get(.panel)).lightness;
        const resting = oklab.oklchOfColor(panel.surface).lightness;
        const text = oklab.oklchOfColor(panel.text.get(.regular)).lightness;
        try testing.expect(@abs(pressed - text) < @abs(resting - text));
        try testing.expect(tokens.extra_colors.get(.disabled).get(.panel).a < panel.surface.a);
    }
}

const pale_raised_surface: design.Design = .{
    .name = "demo.design",
    .seeds = harbor.seeds,
    .pins = &.{.{ .role = "surface_raised", .dark = .{ .checked = .rgb(0x687080) } }},
};

const between_the_dials_ends = [_]zui_design.Preferences{
    .{ .theme = .dark, .contrast = 0.5 },
    .{ .theme = .dark, .transparency = 0.5 },
};

fn repairsOfPaleRaisedSurface(comptime preferences: zui_design.Preferences) zui_design.Repairs {
    var tokens: Tokens = .{};
    return zui_design.resolve(pale_raised_surface, preferences, &tokens);
}

test "a design whose pin misses a target compiles at comptime between a dial's ends, its miss returned as a repair" {
    const all_repairs = comptime resolved: {
        var all: [between_the_dials_ends.len]zui_design.Repairs = undefined;
        for (between_the_dials_ends, &all) |preferences, *repairs| repairs.* = repairsOfPaleRaisedSurface(preferences);
        break :resolved all;
    };
    for (all_repairs) |repairs| {
        var on_raised_surface: usize = 0;
        for (repairs.slice()) |repair| on_raised_surface += @intFromBool(repair.foreground == .on_surface and repair.background == .surface_raised);
        try testing.expect(on_raised_surface > 0);
    }
}

test "a design whose pin misses a target compiles at comptime on a chosen page, its repairs returned" {
    const repairs = comptime repairsOfPaleRaisedSurface(.{ .theme = .dark, .page = .rgb(0x14161a) });
    try testing.expect(!repairs.isEmpty());
}

test "a resolve at comptime matches one at run time" {
    const at_comptime = comptime resolved: {
        var tokens: design.Tokens(Ui, Roles) = .{};
        _ = zui_design.resolve(harbor, .{ .theme = .dark, .contrast = 1, .factors = withAccent(.rgb(0x10a050)) }, &tokens);
        break :resolved tokens;
    };
    var at_run_time: design.Tokens(Ui, Roles) = .{};
    _ = zui_design.resolve(harbor, .{ .theme = .dark, .contrast = 1, .factors = withAccent(.rgb(0x10a050)) }, &at_run_time);
    try testing.expectEqual(at_comptime.colors, at_run_time.colors);
    try testing.expectEqual(at_comptime.extra_colors, at_run_time.extra_colors);
}

test "APCA and WCAG 2 match their published values" {
    const black: zui.Color = .rgb(0x000000);
    const white: zui.Color = .rgb(0xffffff);
    try testing.expectApproxEqAbs(106.04, contrast_solver.apcaLightnessContrast(black, white), 0.05);
    try testing.expectApproxEqAbs(-107.88, contrast_solver.apcaLightnessContrast(white, black), 0.05);
    try testing.expectApproxEqAbs(63.06, contrast_solver.apcaLightnessContrast(.rgb(0x888888), white), 0.05);
    try testing.expectEqual(0, contrast_solver.apcaLightnessContrast(.rgb(0x888888), .rgb(0x888888)));
    try testing.expectApproxEqAbs(21, contrast_solver.wcagRatio(black, white), 0.001);
    try testing.expectApproxEqAbs(21, contrast_solver.wcagRatio(white, black), 0.001);
    try testing.expectApproxEqAbs(4.48, contrast_solver.wcagRatio(.rgb(0x777777), white), 0.005);
    try testing.expectEqual(1, contrast_solver.wcagRatio(.rgb(0x336699), .rgb(0x336699)));
}

test "text roles take the text tier, outlines and the focus ring the non-text tier, and decoration none" {
    try testing.expectEqual(.text, zui_design.tierOf(.on_accent));
    try testing.expectEqual(.text, zui_design.tierOf(.on_surface_muted));
    try testing.expectEqual(.non_text, zui_design.tierOf(.focus));
    try testing.expectEqual(null, zui_design.tierOf(.outline_muted));
    try testing.expectEqual(null, zui_design.tierOf(.scrim));
    try testing.expectEqual(null, zui_design.tierOf(.accent));
    try testing.expectEqual(contrast_solver.Target{ .lightness_contrast = 90, .ratio = 7 }, contrast_solver.Tier.text.target(1));
    try testing.expectEqual(contrast_solver.Target{ .lightness_contrast = 45, .ratio = 3 }, contrast_solver.Tier.non_text.target(0));
    for (zui_design.checked_pairs) |pair| try testing.expect(zui_design.tierOf(pair.foreground) != null);
    for (zui_design.checked_pairs, 0..) |pair, index| {
        for (zui_design.checked_pairs[index + 1 ..]) |other| try testing.expect(!std.meta.eql(pair, other));
    }
    var on_surface_backgrounds: usize = 0;
    for (zui_design.checked_pairs) |pair| on_surface_backgrounds += @intFromBool(pair.foreground == .on_surface);
    try testing.expectEqual(7, on_surface_backgrounds);
    try testing.expectEqual(22, zui_design.checked_pairs.len);
}

fn expectEveryPairMeetsItsTarget(tokens: *const Tokens, contrast_setting: f32) !void {
    for ([_]zui.WidgetState{ .idle, .hovered, .focused, .pressed }) |state| {
        const colors = tokens.colors.get(state);
        for (zui_design.checked_pairs) |pair| {
            const measured: zui_design.Contrast = .of(colors.get(pair.foreground), colors.get(pair.background));
            if (!measured.meets(pair.target(contrast_setting))) {
                std.debug.print("{t} on {t} {t}: Lc {d:.1}, {d:.2}:1\n", .{ pair.foreground, pair.background, state, measured.lightness_contrast, measured.ratio });
                return error.TestUnexpectedResult;
            }
        }
    }
}

const dim: design.Design = .{
    .name = "dim",
    .seeds = harbor.seeds,
    .bases = .{ .dark_page = .{ .lightness = 0.30, .chroma = 0.012, .hue = 250 } },
};

const warm_paper: design.Design = .{
    .name = "warm paper",
    .seeds = harbor.seeds,
    .bases = .{ .light_page = .{ .lightness = 0.975, .chroma = 0.025, .hue = 88 } },
};

fn expectSurfacesInTheOrderOfTheirDepth(colors: std.EnumArray(design.ColorRole, zui.Color), theme: zui.Environment.Theme) !void {
    const deepest_first = [_]design.ColorRole{ .surface_sunken, .background, .surface, .surface_raised, .surface_overlay };
    for (deepest_first[0 .. deepest_first.len - 1], deepest_first[1..]) |deeper, nearer| {
        const deeper_lightness = oklab.oklchOfColor(colors.get(deeper)).lightness;
        const nearer_lightness = oklab.oklchOfColor(colors.get(nearer)).lightness;
        if (theme == .dark or deeper == .surface_sunken) {
            try testing.expect(deeper_lightness < nearer_lightness);
        } else {
            try testing.expect(deeper_lightness <= nearer_lightness);
        }
    }
}

test "a design's own page, dim or warm paper, resolves at comptime with every pair meeting its target and its surfaces by depth" {
    const resolved = comptime resolved: {
        var all: [2][2][2]Tokens = undefined;
        for ([_]design.Design{ dim, warm_paper }, &all) |own_page, *by_theme| {
            for (every_theme, by_theme) |theme, *by_contrast| {
                for (every_contrast, by_contrast) |contrast, *tokens| {
                    tokens.* = .{};
                    _ = zui_design.resolve(own_page, .{ .theme = theme, .contrast = contrast }, tokens);
                }
            }
        }
        break :resolved all;
    };
    for (resolved) |by_theme| {
        for (every_theme, by_theme) |theme, by_contrast| {
            for (every_contrast, by_contrast) |contrast, tokens| {
                try expectEveryPairMeetsItsTarget(&tokens, contrast);
                try expectSurfacesInTheOrderOfTheirDepth(tokens.colors.get(.idle), theme);
            }
        }
    }
}

test "a design's page is its background, on its hue, and its text lies the rules' distance from it" {
    for ([_]design.Design{ dim, warm_paper }) |own_page| {
        for (every_theme) |theme| {
            var tokens: Tokens = .{};
            const repairs = zui_design.resolve(own_page, .{ .theme = theme }, &tokens);
            try testing.expect(repairs.isEmpty());
            const page = zui_design.pageOf(own_page, theme);
            const page_shade: palette.Shade = .{ .color = page };
            try testing.expectEqual(page_shade.encoded(zui.Color), tokens.colors.get(.idle).get(.background));
            var text = page;
            text.lightness = std.math.clamp(page.lightness + palette.rules.get(.of(theme, .normal)).roles.get(.on_surface).placement.from_page, 0, 1);
            const text_shade: palette.Shade = .{ .color = text };
            try testing.expectEqual(text_shade.encoded(zui.Color), tokens.colors.get(.idle).get(.on_surface));
        }
    }
}

test "a page's lightness, not the theme, picks light's rules or dark's" {
    var light_page_as_dark = harbor;
    light_page_as_dark.bases.dark_page = .{ .lightness = 0.9, .chroma = 0.01, .hue = 250 };
    var tokens: Tokens = .{};
    _ = zui_design.resolve(light_page_as_dark, .{ .theme = .dark }, &tokens);
    const colors = tokens.colors.get(.idle);
    try testing.expect(oklab.oklchOfColor(colors.get(.on_surface)).lightness < 0.5);
    try testing.expect(oklab.oklchOfColor(colors.get(.surface_sunken)).lightness < oklab.oklchOfColor(colors.get(.background)).lightness);
}

test "no page gives the resolver's, L 0.979 in light and 0.185 in dark, on the neutral seed's hue and chroma" {
    try testing.expectEqual(design.Oklch{ .lightness = 0.979, .chroma = 0.01, .hue = 250 }, zui_design.pageOf(harbor, .light));
    try testing.expectEqual(design.Oklch{ .lightness = 0.185, .chroma = 0.01, .hue = 250 }, zui_design.pageOf(harbor, .dark));
}

test "a seed of every hue meets every target in every state of every scheme, with nothing repaired" {
    for (0..12) |step| {
        const hue: f32 = @floatFromInt(step * 30);
        for ([_]f32{ 0.05, 0.25, 0.37 }) |accent_chroma| {
            var seeded = harbor;
            seeded.seeds = .{ .accent = .{ .lightness = 0.6, .chroma = accent_chroma, .hue = hue }, .neutral = .{ .lightness = 0.5, .chroma = 0.03, .hue = hue } };
            for (every_theme) |theme| {
                for (every_contrast) |contrast_setting| {
                    var tokens: Tokens = .{};
                    const repairs = zui_design.resolve(seeded, .{ .theme = theme, .contrast = contrast_setting }, &tokens);
                    try testing.expect(repairs.isEmpty());
                    try expectEveryPairMeetsItsTarget(&tokens, contrast_setting);
                }
            }
        }
    }
}

test "the contrast dial is at the system's end while it follows, stays where the user sets it, and follows again when set back" {
    var environment: zui.Environment = .{ .contrast = .high };
    var choices: zui_design.Choices = .{};
    try testing.expectEqual(@as(f32, 1), zui_design.Preferences.from(&environment, choices).contrast);
    choices.contrast = 0.5;
    try testing.expectEqual(@as(f32, 0.5), zui_design.Preferences.from(&environment, choices).contrast);
    environment.apply(.{ .contrast = .normal });
    try testing.expectEqual(@as(f32, 0.5), zui_design.Preferences.from(&environment, choices).contrast);
    choices.contrast = null;
    try testing.expectEqual(@as(f32, 0), zui_design.Preferences.from(&environment, choices).contrast);
    environment.apply(.{ .contrast = .high });
    try testing.expectEqual(@as(f32, 1), zui_design.Preferences.from(&environment, choices).contrast);
}

test "a contrast outside the dial is taken at its nearer end at run time" {
    for ([_][2]f32{ .{ -0.5, 0 }, .{ 1.5, 1 } }) |outside_and_end| {
        var outside: Tokens = .{};
        var at_end: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .theme = .dark, .contrast = outside_and_end[0] }, &outside);
        _ = zui_design.resolve(harbor, .{ .theme = .dark, .contrast = outside_and_end[1] }, &at_end);
        try testing.expectEqual(at_end.colors, outside.colors);
        try testing.expectEqual(at_end.outline_width, outside.outline_width);
    }
}

test "a contrast between the dial's ends places every rule in proportion, the page's move included" {
    const light = palettesOf(harbor.seeds, .{ .contrast = 0 }).get(.idle);
    const halfway = palettesOf(harbor.seeds, .{ .contrast = 0.5 }).get(.idle);
    const high = palettesOf(harbor.seeds, .{ .contrast = 1 }).get(.idle);
    for ([_]design.ColorRole{ .background, .surface_sunken, .outline_muted }) |role| {
        const between = (light.get(role).color.lightness + high.get(role).color.lightness) / 2;
        try testing.expectApproxEqAbs(between, halfway.get(role).color.lightness, 0.0001);
    }
    try testing.expect(halfway.get(.background).color.lightness > light.get(.background).color.lightness);
}

test "a repair gives the contrast it was solved at, its scheme the nearer end, and a design between the ends is repaired at comptime too" {
    const yellow = comptime zui.Color.rgb(0xffff00);
    for ([_]f32{ 0.3, 0.7 }) |contrast_dial| {
        var tokens: Tokens = .{};
        const repairs = zui_design.resolve(harbor, .{ .contrast = contrast_dial, .factors = withAccent(yellow) }, &tokens);
        const repair = repairs.slice()[0];
        try testing.expectEqual(contrast_dial, repair.contrast);
        try testing.expectEqual(if (contrast_dial < 0.5) zui_design.Scheme.light else .light_high_contrast, repair.scheme);
        try testing.expectEqual(contrast_solver.Tier.text.target(contrast_dial), repair.target);
        try expectEveryPairMeetsItsTarget(&tokens, contrast_dial);
    }
    const resolved_between_the_ends = comptime between: {
        var at_comptime: Tokens = .{};
        _ = zui_design.resolve(harbor, .{ .theme = .dark, .contrast = 0.5 }, &at_comptime);
        break :between at_comptime;
    };
    try expectEveryPairMeetsItsTarget(&resolved_between_the_ends, 0.5);
}

test "at a contrast of c no outline is narrower than c, so none narrower than 1 at the high end" {
    try testing.expectEqual(@as(f32, 1), zui_design.borderWidthsOf(.none, 1).outline);
    try testing.expectEqual(@as(f32, 0.5), zui_design.borderWidthsOf(.none, 0.5).outline);
    try testing.expectEqual(@as(f32, 0), zui_design.borderWidthsOf(.none, 0).outline);
    try testing.expectEqual(@as(f32, 1), zui_design.borderWidthsOf(.thin, 0.5).outline);
    try testing.expectEqual(@as(f32, 2), zui_design.borderWidthsOf(.thick, 1).outline);
}

test "a chosen pure yellow accent keeps its lightness, and its pair is repaired and reported" {
    const yellow = comptime zui.Color.rgb(0xffff00);
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(harbor, .{ .factors = withAccent(yellow) }, &tokens);
    try testing.expectEqual(1, repairs.slice().len);
    const repair = repairs.slice()[0];
    try testing.expectEqual(.on_accent, repair.foreground);
    try testing.expectEqual(.accent, repair.background);
    try testing.expectEqual(.light, repair.scheme);
    try testing.expect(!repair.before.meets(repair.target));
    try testing.expectApproxEqAbs(oklab.oklchOfColor(yellow).lightness, repair.background_moved.?.from, 0.0001);
    try testing.expect(repair.background_moved.?.to < repair.background_moved.?.from);
    try testing.expectEqual(0, repairs.dropped);
    try expectEveryPairMeetsItsTarget(&tokens, 0);

    const repaired_at_comptime = comptime repaired: {
        var at_comptime: Tokens = .{};
        break :repaired zui_design.resolve(harbor, .{ .factors = withAccent(yellow) }, &at_comptime).kept_count;
    };
    try testing.expectEqual(1, repaired_at_comptime);
}

test "a chosen accent that meets its targets is the accent fill as it is" {
    const blue: zui.Color = .rgb(0x2050c0);
    for (every_theme) |theme| {
        var repairs: zui_design.Repairs = .{};
        const idle = zui_design.palettesFor(harbor, .{ .theme = theme, .factors = withAccent(blue) }, &repairs).get(.idle);
        try testing.expect(repairs.isEmpty());
        try testing.expectApproxEqAbs(oklab.oklchOfColor(blue).lightness, idle.get(.accent).color.lightness, 0.0001);
    }
}

test "passingLightness keeps a passing color and finds the nearest lightness that passes" {
    const white: design.Oklch = .{ .lightness = 1, .chroma = 0, .hue = 0 };
    const dark_grey: design.Oklch = .{ .lightness = 0.2, .chroma = 0, .hue = 0 };
    const mid_blue: design.Oklch = .{ .lightness = 0.65, .chroma = 0.12, .hue = 250 };
    const body = contrast_solver.Tier.text.target(0);
    try testing.expectEqual(0.2, zui_design.passingLightness(dark_grey, white, .foreground, body).?);

    const darker = zui_design.passingLightness(mid_blue, white, .foreground, body).?;
    try testing.expect(darker < mid_blue.lightness);
    var moved = mid_blue;
    moved.lightness = darker;
    try testing.expect(zui_design.Contrast.ofShades(moved, white).meets(body));
    moved.lightness = darker + 0.01;
    try testing.expect(!zui_design.Contrast.ofShades(moved, white).meets(body));

    const lighter_background = zui_design.passingLightness(dark_grey, mid_blue, .background, body).?;
    try testing.expect(lighter_background > mid_blue.lightness);
    try testing.expectEqual(null, zui_design.passingLightness(.{ .lightness = 0.5, .chroma = 0, .hue = 0 }, white, .background, contrast_solver.Tier.text.target(1)));
}

test "repairs past capacity are counted as dropped" {
    var repairs: zui_design.Repairs = .{};
    const repair: zui_design.Repair = .{ .foreground = .on_accent, .background = .accent, .scheme = .dark, .contrast = 0, .target = contrast_solver.Tier.text.target(0), .before = .{ .lightness_contrast = 50, .ratio = 3 } };
    for (0..zui_design.Repairs.capacity + 3) |_| repairs.record(repair);
    try testing.expectEqual(zui_design.Repairs.capacity, repairs.slice().len);
    try testing.expectEqual(3, repairs.dropped);
    try testing.expect(!repairs.isEmpty());
}

test "a fill whose text leaves no room toward it is layered toward white or black instead" {
    var repairs: zui_design.Repairs = .{};
    const palettes = zui_design.palettesFor(harbor, .{}, &repairs);
    const idle_warning = palettes.get(.idle).get(.warning).color.lightness;
    try testing.expect(palettes.get(.hovered).get(.warning).color.lightness > idle_warning);
    try testing.expect(palettes.get(.pressed).get(.warning).color.lightness > palettes.get(.hovered).get(.warning).color.lightness);
    try testing.expect(palettes.get(.pressed).get(.accent).color.lightness > palettes.get(.idle).get(.accent).color.lightness);
}

fn expectLinearApprox(expected: [3]f32, actual: [3]f32) !void {
    for (expected, actual) |expected_channel, actual_channel| try testing.expectApproxEqAbs(expected_channel, actual_channel, 0.000001);
}

test "each simulation applies Machado et al.'s matrix at full severity, or luminance alone" {
    try expectLinearApprox(.{ 0.152286, 0.114503, 0 }, color_adjustment.simulatedLinear(.{ 1, 0, 0 }, .protanopia));
    try expectLinearApprox(.{ 1, 0.786281, 0 }, color_adjustment.simulatedLinear(.{ 0, 1, 0 }, .protanopia));
    try expectLinearApprox(.{ 0.367322, 0.280085, 0 }, color_adjustment.simulatedLinear(.{ 1, 0, 0 }, .deuteranopia));
    try expectLinearApprox(.{ 0, 0.047413, 0.968881 }, color_adjustment.simulatedLinear(.{ 0, 0, 1 }, .deuteranopia));
    try expectLinearApprox(.{ 0, 0.147602, 0.303900 }, color_adjustment.simulatedLinear(.{ 0, 0, 1 }, .tritanopia));
    try expectLinearApprox(.{ 1, 0, 0.004733 }, color_adjustment.simulatedLinear(.{ 1, 0, 0 }, .tritanopia));
    try expectLinearApprox(.{ 0.2126, 0.2126, 0.2126 }, color_adjustment.simulatedLinear(.{ 1, 0, 0 }, .achromatopsia));
    try expectLinearApprox(.{ 0.25, 0.25, 0.25 }, color_adjustment.simulatedLinear(.{ 0.25, 0.25, 0.25 }, .deuteranopia));

    for (std.enums.values(zui_design.Deficiency)) |deficiency| {
        try testing.expectApproxEqAbs(1, zui_design.simulatedLightnessOfColor(.rgb(0xffffff), deficiency), 0.001);
        try testing.expectApproxEqAbs(0, zui_design.simulatedLightnessOfColor(.rgb(0x000000), deficiency), 0.001);
    }
    try testing.expectApproxEqAbs(std.math.cbrt(@as(f32, 0.2126)), zui_design.simulatedLightnessOfColor(.rgb(0xff0000), .achromatopsia), 0.001);
    try testing.expect(zui_design.simulatedLightnessOfColor(.rgb(0xff0000), .protanopia) < oklab.oklchOfColor(.rgb(0xff0000)).lightness - 0.1);
}

fn expectStatusRolesApart(tokens: *const Tokens, least: f32) !void {
    const idle = tokens.colors.get(.idle);
    for (color_adjustment.status_roles, 0..) |first, index| {
        for (color_adjustment.status_roles[index + 1 ..]) |second| {
            const nearest = zui_design.nearestUnderSimulationOfColors(idle.get(first), idle.get(second));
            if (!nearest.isApart(least)) {
                std.debug.print("{t} and {t}: {d:.3} under {t}\n", .{ first, second, nearest.lightness_difference, nearest.deficiency });
                return error.TestUnexpectedResult;
            }
        }
    }
}

test "the status fills stay apart in lightness under every simulation, for an accent of every hue, in every scheme" {
    for (0..12) |step| {
        const hue: f32 = @floatFromInt(step * 30);
        for ([_]f32{ 0.05, 0.25, 0.37 }) |accent_chroma| {
            var seeded = harbor;
            seeded.seeds = .{ .accent = .{ .lightness = 0.6, .chroma = accent_chroma, .hue = hue }, .neutral = .{ .lightness = 0.5, .chroma = 0.03, .hue = hue } };
            for (every_theme) |theme| {
                for (every_contrast) |contrast_setting| {
                    var tokens: Tokens = .{};
                    const repairs = zui_design.resolve(seeded, .{ .theme = theme, .contrast = contrast_setting }, &tokens);
                    try testing.expect(repairs.isEmpty());
                    try expectStatusRolesApart(&tokens, zui_design.least_lightness_difference);
                    try expectEveryPairMeetsItsTarget(&tokens, contrast_setting);
                }
            }
        }
    }
}

test "status fills that collapse are moved apart, keeping their contrast, and reported" {
    var red_success = harbor;
    red_success.seeds.accent.chroma = zui_design.most_status_chroma;
    red_success.seeds.success_hue = 20;
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(red_success, .{ .contrast = 1 }, &tokens);
    try testing.expectEqual(1, repairs.slice().len);
    const repair = repairs.slice()[0];
    try testing.expectEqual(.color_adjustment, repair.kind);
    try testing.expectEqual(.danger, repair.foreground);
    try testing.expectEqual(.success, repair.background);
    try testing.expectEqual(.light_high_contrast, repair.scheme);
    try testing.expect(!repair.nearest.?.isApart(zui_design.least_lightness_difference));
    try testing.expectEqual(null, repair.foreground_moved);
    try testing.expect(repair.background_moved.?.to > repair.background_moved.?.from);
    try expectStatusRolesApart(&tokens, zui_design.least_lightness_difference);
    try expectEveryPairMeetsItsTarget(&tokens, 1);
}

test "status fills no lightness can part while keeping their contrast are reported as needing a cue" {
    var shades = palettesOf(harbor.seeds, .{}).get(.idle);
    for (color_adjustment.status_roles) |role| {
        shades.getPtr(role).color.lightness = 0.93;
        shades.getPtr(zui_design.partnerOf(role)).color = .{ .lightness = 0, .chroma = 0, .hue = 0 };
    }
    var repairs: zui_design.Repairs = .{};
    color_adjustment.separateStatusRoles(&shades, zui_design.Scheme.light.dialed(), zui_design.least_lightness_difference, &.{}, &repairs);
    var needing_cue: usize = 0;
    for (repairs.slice()) |repair| needing_cue += @intFromBool(repair.kind == .needs_non_color_cue);
    try testing.expect(needing_cue > 0);
    for (color_adjustment.status_roles) |role| {
        const text = shades.get(zui_design.partnerOf(role)).color;
        try testing.expect(zui_design.Contrast.ofShades(text, shades.get(role).color).meets(contrast_solver.Tier.text.target(0)));
    }
}

fn simulatedChromaticDistance(first: zui.Color, second: zui.Color, deficiency: zui_design.Deficiency) f32 {
    const linear = zui_color.linear_of_byte;
    const first_seen = zui_color.Oklab.fromLinear(color_adjustment.simulatedLinear(.{ linear[first.r], linear[first.g], linear[first.b] }, deficiency), 1);
    const second_seen = zui_color.Oklab.fromLinear(color_adjustment.simulatedLinear(.{ linear[second.r], linear[second.g], linear[second.b] }, deficiency), 1);
    const green_red = first_seen.green_red - second_seen.green_red;
    const blue_yellow = first_seen.blue_yellow - second_seen.blue_yellow;
    return @sqrt(green_red * green_red + blue_yellow * blue_yellow);
}

fn statusChromaticDistance(first: design.ColorRole, second: design.ColorRole, chosen: zui_design.ColorAdjustment, deficiency: zui_design.Deficiency, theme: zui.Environment.Theme, contrast_setting: f32) f32 {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast_setting, .color_adjustment = chosen }, &tokens);
    const idle = tokens.colors.get(.idle);
    return simulatedChromaticDistance(idle.get(first), idle.get(second), deficiency);
}

test "a chosen color adjustment moves the status hues off its confused axis, or holds them further apart without color" {
    const confusions = [_]struct { zui_design.ColorAdjustment, zui_design.Deficiency, design.ColorRole, design.ColorRole }{
        .{ .red_green_protan, .protanopia, .danger, .success },
        .{ .red_green_deutan, .deuteranopia, .danger, .success },
    };
    for (every_theme) |theme| {
        for (every_contrast) |contrast_setting| {
            for (confusions) |confusion| {
                const chosen, const deficiency, const first, const second = confusion;
                const unadjusted = statusChromaticDistance(first, second, .off, deficiency, theme, contrast_setting);
                const adapted = statusChromaticDistance(first, second, chosen, deficiency, theme, contrast_setting);
                if (adapted <= unadjusted) {
                    std.debug.print("{t} {t} {d}: {t} and {t} {d:.3} -> {d:.3}\n", .{ chosen, theme, contrast_setting, first, second, unadjusted, adapted });
                    return error.TestUnexpectedResult;
                }
            }
            for ([_]zui_design.ColorAdjustment{ .red_green_protan, .red_green_deutan, .blue_yellow, .monochrome }) |chosen| {
                var tokens: Tokens = .{};
                _ = zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast_setting, .color_adjustment = chosen }, &tokens);
                try expectStatusRolesApart(&tokens, color_adjustment.leastStatusDifferenceFor(chosen));
                try expectEveryPairMeetsItsTarget(&tokens, contrast_setting);
            }
        }
    }
    const protan_hues = zui_design.statusHuesFor(.red_green_protan).?;
    try testing.expectEqual(230, protan_hues.success);
    try testing.expectEqual(null, zui_design.statusHuesFor(.off));
    try testing.expectEqual(null, zui_design.statusHuesFor(.monochrome));
    try testing.expectEqual(null, zui_design.statusHuesFor(.blue_yellow));
}

test "a chosen color adjustment is adapted for, never fatally, at comptime" {
    const repaired = comptime repaired: {
        var count: u32 = 0;
        for (every_theme) |theme| {
            for (every_contrast) |contrast_setting| {
                var tokens: Tokens = .{};
                count += zui_design.resolve(harbor, .{ .theme = theme, .contrast = contrast_setting, .color_adjustment = .monochrome }, &tokens).kept_count;
            }
        }
        break :repaired count;
    };
    try testing.expect(repaired > 0);
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(harbor, .{ .contrast = 1, .color_adjustment = .monochrome }, &tokens);
    for (repairs.slice()) |repair| try testing.expectEqual(.color_adjustment, repair.kind);
}

const StatusBanner = struct {
    pub const Part = enum { failed, passed, label };

    pub const zuiAppearance = design.Appearance(Part, .{
        .failed = .{ .surface = .danger, .shape = .container },
        .passed = .{ .surface = .success, .shape = .container },
        .label = .{ .text = .on_danger, .type = .label, .on = .failed },
    });

    pub const zuiDistinguish = .{
        .{ .failed, .passed },
    };
};

const CuedChip = struct {
    pub const Part = enum { container, container_selected, close };

    pub const zuiAppearance = design.Appearance(Part, .{
        .container = .{ .surface = .secondary_container, .shape = .chip },
        .container_selected = .{ .surface = .accent_container, .shape = .chip, .cue = "a check mark before its label" },
        .close = .{ .icon = .on_secondary_container, .on = .container, .target = .touch, .cue = "the pointer over it" },
    });

    pub const zuiDistinguish = .{
        .{ .container, .container_selected },
        .{ .close, .idle, .hovered },
    };
};

test "checkDistinguished passes pairs apart in lightness, and pairs with a cue that is not color" {
    comptime zui_design.checkDistinguished(harbor, .{ StatusBanner, CuedChip, Logo });
}

const Logo = struct {
    pub const Part = enum { mark };
    pub const zuiAppearance = design.Appearance(Part, .{ .mark = .{ .surface = .unchecked(.rgb(0xff00ff), "the brand's logo") } });
};

test "Preferences.from carries the system's accent" {
    const environment: zui.Environment = .{ .accent = .rgb(0x0078d4) };
    try testing.expectEqual(zui.Color.rgb(0x0078d4), zui_design.Preferences.from(&environment, .{}).system_accent.?);
    try testing.expectEqual(null, zui_design.Preferences.from(&.{}, .{}).system_accent);
}

test "the factors' accent is drawn over the system's, and the system's over the seed's" {
    const system: zui.Color = .rgb(0x0078d4);
    const chosen: zui.Color = .rgb(0xff8800);
    var seeded: Tokens = .{};
    _ = zui_design.resolve(harbor, .{}, &seeded);
    var followed: Tokens = .{};
    _ = zui_design.resolve(harbor, .{ .system_accent = system }, &followed);
    var fixed: Tokens = .{};
    _ = zui_design.resolve(harbor, .{ .system_accent = system, .factors = withAccent(chosen) }, &fixed);
    const hueOf = struct {
        fn of(color: zui.Color) f32 {
            return oklab.oklchOfColor(color).hue;
        }
    }.of;
    try testing.expectApproxEqAbs(hueOf(system), hueOf(followed.colors.get(.idle).get(.accent)), 1);
    try testing.expectApproxEqAbs(hueOf(chosen), hueOf(fixed.colors.get(.idle).get(.accent)), 1);
    try testing.expect(@abs(hueOf(seeded.colors.get(.idle).get(.accent)) - harbor.seeds.accent.hue) < 1);
}

const lettered_icons: design.IconSet = .{ .codepoints = .init(.{
    .chevron_down = 'v',
    .chevron_right = '>',
    .chevron_left = '<',
    .check = 0xea5e,
    .close = 'x',
    .search = '?',
    .alert = '!',
    .info = 'i',
    .success = 's',
    .warning = 'w',
    .danger = 'd',
    .arrow_up = '^',
    .arrow_down = '_',
    .broken_image = '#',
    .spinner = '@',
    .plus = '+',
    .minus = '-',
    .calendar = 'c',
    .clock = 'k',
    .sun = 'o',
    .moon = 'm',
    .sunrise = 'u',
    .sunset = 'z',
}) };

fn harborWithIcons(font: ?u32, icons: ?design.IconSet) design.Design {
    var with_icons = harbor;
    with_icons.type.fonts.icons = font;
    with_icons.icons = icons;
    return with_icons;
}

test "a design's icon font and codepoints resolve into tokens" {
    var tokens: Tokens = .{};
    _ = zui_design.resolve(harborWithIcons(7, lettered_icons), .{}, &tokens);
    const check = tokens.icon(.check).?;
    try testing.expectEqual(7, check.font);
    try testing.expectEqual(0xea5e, check.codepoint);
    try testing.expectEqualStrings("\u{ea5e}", check.utf8());
    for (std.enums.values(design.Icon)) |name| {
        try testing.expectEqual(lettered_icons.codepoints.get(name), tokens.icon(name).?.codepoint);
    }

    const resolved_at_comptime = comptime resolved: {
        var at_comptime: Tokens = .{};
        _ = zui_design.resolve(harborWithIcons(7, lettered_icons), .{ .theme = .dark }, &at_comptime);
        break :resolved at_comptime;
    };
    try testing.expectEqualStrings("x", resolved_at_comptime.icon(.close).?.utf8());
}

test "a design without both an icon font and its codepoints gives no icon" {
    for ([_]design.Design{ harbor, harborWithIcons(7, null), harborWithIcons(null, lettered_icons) }) |half_or_none| {
        var tokens = poisonedTokens();
        _ = zui_design.resolve(half_or_none, .{}, &tokens);
        try testing.expectEqual(null, tokens.icon(.check));
    }
}

test "a codepoint UTF-8 cannot encode is no icon glyph" {
    try testing.expectEqual(null, design.IconGlyph.of(0, 0xd800));
    try testing.expectEqualStrings("\u{10ffff}", design.IconGlyph.of(0, 0x10ffff).?.utf8());
}

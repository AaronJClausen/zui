const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const checks = @import("design_checks.zig");

const testing = std.testing;
const design = zui.design;
const language = zui_themes.fun;

test "Fun resolves in every scheme and density with nothing repaired, and at comptime as at run time" {
    try checks.expectNothingRepaired(language);
    try checks.expectTheSameAtComptime(language);
}

test "Fun meets every contrast target in every scheme, density and color adjustment, keeps the default's rules, and follows the system's accent" {
    try checks.expectAll(language, .{ .accent = 0xff7a1a, .neutral = 0xf2f8ff, .danger = null, .warning = null, .success = null }, 0x107c10);
}

test "Fun's accent is a warm orange on a cool sky, half the colour wheel apart" {
    try testing.expect(language.seeds.accent.chroma >= 0.18);
    try testing.expect(checks.hueDistance(language.seeds.accent.hue, language.seeds.neutral.?.hue) >= 150);
}

test "Fun squashes what is pressed further than any other design and sets its springs loose" {
    try testing.expect(language.motion.press_scale <= 0.9);
    try testing.expect(language.motion.press_scale < zui_themes.for_children.motion.press_scale);
    for (checks.springsOf(checks.resolvedMotionOf(language)), checks.springsOf(checks.resolvedMotionOf(zui_design.default))) |spring, default| {
        try testing.expect(spring.angular_frequency < default.angular_frequency);
        try testing.expect(spring.damping_ratio < 1);
    }
}

test "Fun's headings are big and its corners round, no role under `soft` but the pills" {
    try testing.expect(language.type.ratio >= 1.3);
    for (std.enums.values(design.ShapeRole)) |role| {
        try testing.expect(@intFromEnum(language.shapes.get(role)) >= @intFromEnum(design.CornerSize.soft));
    }
    try testing.expectEqual(zui.CornerShape.round, language.factors.corner_shape);
}

const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design.zig");

const testing = std.testing;
const design = zui.design;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 } });
const ExtendedUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Color = zui.ExtendedColor });
const Tokens = design.Tokens(Ui, void);

const Roles = enum {
    brand,
    on_brand,
    chart_line,
    panel,
    on_panel,

    pub const zuiPairs = .{ .brand = .on_brand, .on_brand = .brand, .chart_line = .surface, .on_panel = .panel };
    pub const zuiKinds = .{ .panel = design.SurfaceKind{ .tinted = .{ .tint = .{ .category = .teal }, .strength = .subtle } } };
};

const every_state = std.enums.values(zui.WidgetState);

fn pinned(pins: []const design.Pin) design.Design {
    var with_pins = zui_design.default;
    with_pins.pins = pins;
    return with_pins;
}

fn meets(text: zui.Color, background: zui.Color, contrast_end: zui.Environment.Contrast) bool {
    return zui_design.Contrast.of(text, background).meets(zui_design.tierOf(.on_surface).?.target(zui_design.contrastDialOf(contrast_end)));
}

test "a pinned surface_raised in dark keeps on_surface meeting its target on it, and its state layers derive from it" {
    const raised: zui.Color = .rgb(0x687080);
    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(pinned(&.{.{ .role = "surface_raised", .dark = .{ .checked = raised } }}), .{ .theme = .dark }, &tokens);
    const idle = tokens.colors.get(.idle);
    try testing.expectEqual(raised, idle.get(.surface_raised));
    for (every_state) |state| {
        if (state == .disabled) continue;
        try testing.expect(meets(idle.get(.on_surface), tokens.colors.get(state).get(.surface_raised), .normal));
    }
    try testing.expect(!std.meta.eql(raised, tokens.colors.get(.hovered).get(.surface_raised)));
    try testing.expect(!std.meta.eql(tokens.colors.get(.hovered).get(.surface_raised), tokens.colors.get(.pressed).get(.surface_raised)));
    const moved = for (repairs.slice()) |repair| {
        if (repair.foreground == .on_surface and repair.background == .surface_raised) break repair;
    } else return error.TestExpectedEqual;
    try testing.expect(moved.background_pinned);
    try testing.expectEqual(null, moved.background_moved);
    try testing.expect(moved.foreground_moved != null);

    var light_tokens: Tokens = .{};
    _ = zui_design.resolve(pinned(&.{.{ .role = "surface_raised", .dark = .{ .checked = raised } }}), .{}, &light_tokens);
    var unpinned_light_tokens: Tokens = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &unpinned_light_tokens);
    try testing.expectEqual(unpinned_light_tokens.colors, light_tokens.colors);
}

test "a pinned foreground moves its background, and a pair both of whose roles are pinned is left and reported" {
    var tokens: Tokens = .{};
    const on_accent: zui.Color = .rgb(0xc0ccf0);
    const repairs = zui_design.resolve(pinned(&.{.{ .role = "on_accent", .light = .{ .checked = on_accent } }}), .{}, &tokens);
    try testing.expectEqual(on_accent, tokens.colors.get(.idle).get(.on_accent));
    try testing.expect(meets(on_accent, tokens.colors.get(.idle).get(.accent), .normal));
    try testing.expect(meets(on_accent, tokens.colors.get(.pressed).get(.accent), .normal));
    const moved = for (repairs.slice()) |repair| {
        if (repair.foreground == .on_accent) break repair;
    } else return error.TestExpectedEqual;
    try testing.expectEqual(.contrast, moved.kind);
    try testing.expectEqual(null, moved.foreground_moved);
    try testing.expect(moved.background_moved != null);

    const accent: zui.Color = .rgb(0x7090ff);
    const both = zui_design.resolve(pinned(&.{
        .{ .role = "accent", .light = .{ .checked = accent } },
        .{ .role = "on_accent", .light = .{ .checked = on_accent } },
    }), .{}, &tokens);
    try testing.expectEqual(accent, tokens.colors.get(.idle).get(.accent));
    try testing.expectEqual(on_accent, tokens.colors.get(.idle).get(.on_accent));
    try testing.expectEqual(1, both.kept_count);
    try testing.expectEqual(.pinned, both.slice()[0].kind);
    try testing.expect(both.slice()[0].foreground_pinned and both.slice()[0].background_pinned);
}

const clashing_pins = pins: {
    const surfaces_and_fills = [_]design.ColorRole{
        .background,          .surface,           .surface_raised,    .surface_sunken, .surface_overlay,
        .surface_inverse,     .surface_chrome,    .surface_alternate, .accent,         .accent_container,
        .secondary_container, .danger,            .danger_container,  .warning,        .warning_container,
        .success,             .success_container, .selection,
    };
    var pins: [surfaces_and_fills.len]design.Pin = undefined;
    for (surfaces_and_fills, &pins, 0..) |role, *pin, index| {
        const color: zui.Color = .rgb(0xff00ff ^ @as(u24, index) * 0x0b0503);
        const unchecked: design.PinnedColor = .{ .unchecked = .{ .color = color, .reason = "a test of what clashes" } };
        pin.* = .{ .role = @tagName(role), .light = unchecked, .dark = unchecked };
    }
    break :pins pins;
};

test "a design with every surface and fill pinned unchecked to clashing colors resolves to exactly those colors, in every state" {
    const clashing = comptime pinned(&clashing_pins);
    const dark_at_comptime = comptime resolved: {
        var resolved: Tokens = .{};
        _ = zui_design.resolve(clashing, .{ .theme = .dark }, &resolved);
        break :resolved resolved;
    };
    for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(clashing, .{ .theme = theme }, &tokens);
        if (theme == .dark) try testing.expectEqual(dark_at_comptime.colors, tokens.colors);
        for (clashing_pins) |pin| {
            const role = std.meta.stringToEnum(design.ColorRole, pin.role).?;
            for (every_state) |state| try testing.expectEqual(pin.light.?.color(), tokens.colors.get(state).get(role));
        }
    }
    var unchecked = zui_design.uncheckedPins(clashing);
    var listed: usize = 0;
    while (unchecked.next()) |pin| {
        try testing.expectEqualStrings(clashing_pins[listed / 2].role, pin.role);
        try testing.expectEqual(if (listed % 2 == 0) zui.Environment.Theme.light else .dark, pin.theme);
        try testing.expectEqualStrings("a test of what clashes", pin.unchecked.reason);
        listed += 1;
    }
    try testing.expectEqual(clashing_pins.len * 2, listed);
}

test "a pin that misses its target as checked compiles marked unchecked, is drawn as given and listed by the audit with its reason" {
    const raised: zui.Color = comptime .rgb(0x687080);
    const unchecked_pin = comptime pinned(&.{.{ .role = "surface_raised", .dark = .{ .unchecked = .{ .color = raised, .reason = "the brand's slate" } } }});
    const tokens = comptime resolved: {
        var resolved: Tokens = .{};
        _ = zui_design.resolve(unchecked_pin, .{ .theme = .dark }, &resolved);
        break :resolved resolved;
    };
    for (every_state) |state| try testing.expectEqual(raised, tokens.colors.get(state).get(.surface_raised));
    try testing.expectEqual(raised, tokens.kind(.{ .depth = .raised }).surface);
    var unchecked = zui_design.uncheckedPins(unchecked_pin);
    const listed = unchecked.next().?;
    try testing.expectEqualStrings("surface_raised", listed.role);
    try testing.expectEqual(.dark, listed.theme);
    try testing.expectEqual(raised, listed.unchecked.color);
    try testing.expectEqualStrings("the brand's slate", listed.unchecked.reason);
    try testing.expectEqual(null, unchecked.next());
}

test "an extra role that is pinned draws its own color, and the extra role it pairs with is solved against it" {
    const brand: zui.Color = .rgb(0x7a1fa2);
    var tokens: design.Tokens(Ui, Roles) = .{};
    const repairs = zui_design.resolve(pinned(&.{.{ .role = "brand", .light = .{ .checked = brand }, .dark = .{ .checked = brand } }}), .{}, &tokens);
    const idle = tokens.extra_colors.get(.idle);
    try testing.expectEqual(brand, idle.get(.brand));
    try testing.expect(meets(idle.get(.on_brand), brand, .normal));
    try testing.expect(meets(idle.get(.on_brand), tokens.extra_colors.get(.pressed).get(.brand), .normal));
    try testing.expect(!std.meta.eql(brand, tokens.extra_colors.get(.hovered).get(.brand)));
    for (repairs.slice()) |repair| try testing.expect(repair.kind == .contrast);

    var unpinned: design.Tokens(Ui, Roles) = .{};
    _ = zui_design.resolve(zui_design.default, .{}, &unpinned);
    try testing.expectEqual(unpinned.colors, tokens.colors);
    try testing.expectEqual(unpinned.extra_colors.get(.idle).get(.chart_line), idle.get(.chart_line));
    try testing.expectEqual(unpinned.extra_colors.get(.hovered).get(.panel), tokens.extra_colors.get(.hovered).get(.panel));

    const panel: zui.Color = .rgb(0x204040);
    var panel_tokens: design.Tokens(ExtendedUi, Roles) = .{};
    _ = zui_design.resolve(pinned(&.{.{ .role = "panel", .light = .{ .checked = panel } }}), .{}, &panel_tokens);
    try testing.expectEqual(zui.ExtendedColor.fromColor(panel), panel_tokens.extra_colors.get(.idle).get(.panel));
    try testing.expect(meets(panel_tokens.extra_colors.get(.idle).get(.on_panel).toColor(), panel, .normal));
}

test "an extra role pinned on a built-in role leaves the built-in role, every component's, where it is" {
    const faint_line: zui.Color = .rgb(0xe8e8e8);
    var tokens: design.Tokens(Ui, Roles) = .{};
    const repairs = zui_design.resolve(pinned(&.{.{ .role = "chart_line", .light = .{ .checked = faint_line } }}), .{}, &tokens);
    try testing.expectEqual(faint_line, tokens.extra_colors.get(.idle).get(.chart_line));
    try testing.expectEqual(1, repairs.kept_count);
    const repair = repairs.slice()[0];
    try testing.expectEqual(.pinned, repair.kind);
    try testing.expectEqualStrings("chart_line", repair.foregroundName());
    try testing.expectEqualStrings("surface", repair.backgroundName());
    try testing.expect(repair.foreground_pinned and !repair.background_pinned);
}

test "at run time a pin that names no role, or a role pinned before, is passed over and reported" {
    const first: zui.Color = .rgb(0xfafafa);
    var tokens: design.Tokens(Ui, Roles) = .{};
    const repairs = zui_design.resolve(pinned(&.{
        .{ .role = "surface", .light = .{ .checked = first } },
        .{ .role = "brnad", .light = .{ .checked = .rgb(0x7a1fa2) } },
        .{ .role = "surface", .light = .{ .checked = .rgb(0xf0f0f0) } },
    }), .{}, &tokens);
    try testing.expectEqual(first, tokens.colors.get(.idle).get(.surface));
    const passed_over = repairs.passed_over_pins.slice();
    try testing.expectEqual(2, passed_over.len);
    try testing.expectEqualStrings("brnad", passed_over[0]);
    try testing.expectEqualStrings("surface", passed_over[1]);
    try testing.expect(!repairs.isEmpty());
}

test "a status fill pinned unchecked is not held apart from the others, and a checked one moves the other" {
    const success_red: zui.Color = comptime .rgb(0x8c1d18);
    const unchecked = comptime resolved: {
        var resolved: Tokens = .{};
        _ = zui_design.resolve(pinned(&.{.{ .role = "success", .light = .{ .unchecked = .{ .color = success_red, .reason = "the team's colors" } } }}), .{}, &resolved);
        break :resolved resolved;
    };
    try testing.expectEqual(success_red, unchecked.colors.get(.idle).get(.success));

    var tokens: Tokens = .{};
    const repairs = zui_design.resolve(pinned(&.{.{ .role = "success", .light = .{ .checked = success_red } }}), .{}, &tokens);
    try testing.expectEqual(success_red, tokens.colors.get(.idle).get(.success));
    for (repairs.slice()) |repair| {
        if (repair.kind != .color_adjustment) continue;
        try testing.expect(repair.background_pinned or repair.foreground_pinned);
        try testing.expect((repair.foreground == .success) == (repair.foreground_moved == null));
    }
}

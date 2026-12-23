const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");

pub const Named = struct {
    name: []const u8,
    label: []const u8,
    design: zui.design.Design,
    profile: zui_themes.Profile,
};

/// zui's default design, then every design `zui_themes` declares, grouped by
/// `zui_themes.Kind` in the kind's order.
pub const all: []const Named = listed: {
    var named: []const Named = &.{.{ .name = "default", .label = "Default", .design = zui_design.default, .profile = .{ .kind = .application } }};
    for (std.enums.values(zui_themes.Kind)) |kind| {
        for (@typeInfo(zui_themes).@"struct".decls) |declaration| {
            const declared = @field(zui_themes, declaration.name);
            if (@TypeOf(declared) != zui.design.Design) continue;
            const profile: zui_themes.Profile = @field(zui_themes.profiles, declaration.name);
            if (profile.kind != kind) continue;
            named = named ++ .{Named{ .name = declaration.name, .label = labelOf(declaration.name), .design = declared, .profile = profile }};
        }
    }
    break :listed named;
};

pub const all_designs: []const zui.design.Design = listed: {
    var listed: [all.len]zui.design.Design = undefined;
    for (all, &listed) |named, *design| design.* = named.design;
    const frozen = listed;
    break :listed &frozen;
};

const DesignsByTheme = std.EnumArray(zui.Environment.Theme, []const zui.design.Design);

/// `all_designs` over a material that may come to any color: each one's
/// chrome, which then tints the whole window, is thick enough for every
/// screen's text over black and over white.
pub const all_designs_on_material: DesignsByTheme = .init(.{
    .light = translucentAt(0.92),
    .dark = translucentAt(0.72),
});

/// `all_designs` over a material already tinted to the theme, which needs
/// hardly any tint more.
pub const all_designs_on_tinted_material: DesignsByTheme = .init(.{
    .light = translucentAt(0.05),
    .dark = translucentAt(0.05),
});

fn translucentAt(comptime alpha: f32) []const zui.design.Design {
    comptime {
        var listed: [all_designs.len]zui.design.Design = all_designs[0..all_designs.len].*;
        for (&listed) |*design| design.materials.chrome = .{ .translucent = .{ .alpha = alpha } };
        const frozen = listed;
        return &frozen;
    }
}

pub const labels: []const []const u8 = listed: {
    var listed: [all.len][]const u8 = undefined;
    for (all, &listed) |named, *label| label.* = named.label;
    const frozen = listed;
    break :listed &frozen;
};

pub fn indexOf(name: []const u8) ?usize {
    for (all, 0..) |named, index| {
        if (std.mem.eql(u8, named.name, name)) return index;
    }
    return null;
}

/// `for_children` as "For children".
fn labelOf(comptime name: []const u8) []const u8 {
    comptime {
        var label: [name.len]u8 = name[0..name.len].*;
        label[0] = std.ascii.toUpper(label[0]);
        for (&label) |*character| {
            if (character.* == '_') character.* = ' ';
        }
        const frozen = label;
        return &frozen;
    }
}

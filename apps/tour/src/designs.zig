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

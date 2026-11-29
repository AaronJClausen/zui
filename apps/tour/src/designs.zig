const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");

/// A design the tour can be drawn in, as its Settings page and `--design`
/// name it.
pub const Named = struct {
    /// `--design`'s name for it: the declaration's in `zui_themes`.
    name: []const u8,
    /// The Settings page's.
    label: []const u8,
    design: zui.design.Design,
};

/// zui's default design, then every design `zui_themes` declares, in its
/// order.
pub const all: []const Named = listed: {
    var named: []const Named = &.{.{ .name = "default", .label = "Default", .design = zui_design.default }};
    for (@typeInfo(zui_themes).@"struct".decls) |declaration| {
        const declared = @field(zui_themes, declaration.name);
        if (@TypeOf(declared) != zui.design.Design) continue;
        named = named ++ .{Named{ .name = declaration.name, .label = capitalized(declaration.name), .design = declared }};
    }
    break :listed named;
};

/// Each design's label, in `all`'s order.
pub const labels: []const []const u8 = listed: {
    var listed: [all.len][]const u8 = undefined;
    for (all, &listed) |named, *label| label.* = named.label;
    const frozen = listed;
    break :listed &frozen;
};

/// The place in `all` of the design `--design` names `name`.
pub fn indexOf(name: []const u8) ?usize {
    for (all, 0..) |named, index| {
        if (std.mem.eql(u8, named.name, name)) return index;
    }
    return null;
}

fn capitalized(comptime name: []const u8) []const u8 {
    comptime {
        var label: [name.len]u8 = name[0..name.len].*;
        label[0] = std.ascii.toUpper(label[0]);
        const frozen = label;
        return &frozen;
    }
}

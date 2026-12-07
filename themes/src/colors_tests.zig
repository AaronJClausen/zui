const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const design_checks = @import("design_checks.zig");
const colors_recorded = @import("colors_recorded.zig");

const design = zui.design;

const every_state = [_]zui.WidgetState{ .idle, .hovered, .focused, .pressed, .disabled };

pub fn recordedOf(name: []const u8, scheme: zui_design.Scheme) ?colors_recorded.Recorded {
    for (colors_recorded.recorded) |entry| {
        if (std.mem.eql(u8, entry.name, name) and entry.scheme == scheme) return entry;
    }
    return null;
}

test "every shipped design's every role, in every state and scheme, at the contrast dial's ends 0 and 1, encodes to the color the tables gave it" {
    var mismatched: usize = 0;
    for (design_checks.shipped) |language| {
        for (std.enums.values(zui_design.Scheme)) |scheme| {
            const recorded = recordedOf(language.name, scheme) orelse {
                std.debug.print("{s} has no recorded colors in {s}\n", .{ language.name, scheme.name() });
                mismatched += 1;
                continue;
            };
            var tokens: design_checks.Tokens = .{};
            _ = zui_design.resolve(design_checks.withoutMaterials(language), design_checks.preferencesOf(language, scheme, .comfortable), &tokens);
            for (std.enums.values(colors_recorded.RecordedRole)) |recorded_role| {
                const role = colors_recorded.colorRoleOf(recorded_role);
                for (every_state, recorded.colors.get(recorded_role)) |state, hex| {
                    const resolved = tokens.colors.get(state).get(role);
                    if (resolved.eql(.rgba(hex))) continue;
                    mismatched += 1;
                    std.debug.print("{s}'s {t} {t} in {s} is {x:0>2}{x:0>2}{x:0>2}{x:0>2}, was {x:0>8}\n", .{ language.name, role, state, scheme.name(), resolved.r, resolved.g, resolved.b, resolved.a, hex });
                }
            }
        }
    }
    try std.testing.expectEqual(0, mismatched);
}

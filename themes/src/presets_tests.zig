const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const zui_themes = @import("zui_themes");
const design_checks = @import("design_checks.zig");

const design = zui.design;
const Tokens = design_checks.Tokens;
const testing = std.testing;

/// A hash of every token of each shipped design at each density and scheme,
/// as resolved before the factors replaced the density table.
const recorded = [_]Recorded{
    .{ .name = "zui_design.default", .density = .compact, .hash = 0x1852462448d9129f },
    .{ .name = "zui_design.default", .density = .comfortable, .hash = 0x606a59a3582e7ebd },
    .{ .name = "zui_design.default", .density = .roomy, .hash = 0x37c6419d217ecfb7 },
    .{ .name = "zui_themes.fluent", .density = .compact, .hash = 0x0e60a7ead975b73f },
    .{ .name = "zui_themes.fluent", .density = .comfortable, .hash = 0x244071eea01208be },
    .{ .name = "zui_themes.fluent", .density = .roomy, .hash = 0xcd0f9718571c6a7a },
    .{ .name = "zui_themes.libadwaita", .density = .compact, .hash = 0x38bf22c43e9bf5cd },
    .{ .name = "zui_themes.libadwaita", .density = .comfortable, .hash = 0xa2afde4837a91b9d },
    .{ .name = "zui_themes.libadwaita", .density = .roomy, .hash = 0xe393784e56cf6d0e },
    .{ .name = "zui_themes.breeze", .density = .compact, .hash = 0x2e396ea865e77a01 },
    .{ .name = "zui_themes.breeze", .density = .comfortable, .hash = 0xe193bbb16e16c711 },
    .{ .name = "zui_themes.breeze", .density = .roomy, .hash = 0x668404e49be8e3b1 },
    .{ .name = "zui_themes.professional", .density = .compact, .hash = 0x1b8a13a10f2dc490 },
    .{ .name = "zui_themes.professional", .density = .comfortable, .hash = 0xa40479fe61af07b4 },
    .{ .name = "zui_themes.professional", .density = .roomy, .hash = 0x9fac8856e0bd8ccd },
    .{ .name = "zui_themes.tooling", .density = .compact, .hash = 0x1bb8206d00fe002a },
    .{ .name = "zui_themes.tooling", .density = .comfortable, .hash = 0x27e52b31d320cc2a },
    .{ .name = "zui_themes.tooling", .density = .roomy, .hash = 0x05a629fb920552ba },
    .{ .name = "zui_themes.colourful", .density = .compact, .hash = 0x6f1065e6214b2a59 },
    .{ .name = "zui_themes.colourful", .density = .comfortable, .hash = 0x8e702307de6d2f2f },
    .{ .name = "zui_themes.colourful", .density = .roomy, .hash = 0xe7608f32dc692d72 },
    .{ .name = "zui_themes.for_children", .density = .compact, .hash = 0x50c0a357b80622e1 },
    .{ .name = "zui_themes.for_children", .density = .comfortable, .hash = 0xc9203bbef301a759 },
    .{ .name = "zui_themes.for_children", .density = .roomy, .hash = 0x2111c13a9e26c02b },
    .{ .name = "zui_themes.nerdy", .density = .compact, .hash = 0xf401a458e63d64d3 },
    .{ .name = "zui_themes.nerdy", .density = .comfortable, .hash = 0xf51627c59f64f936 },
    .{ .name = "zui_themes.nerdy", .density = .roomy, .hash = 0x341b2a6f8b969aa3 },
    .{ .name = "zui_themes.social", .density = .compact, .hash = 0x8a91ff116ce5523c },
    .{ .name = "zui_themes.social", .density = .comfortable, .hash = 0xb1287cbabafff198 },
    .{ .name = "zui_themes.social", .density = .roomy, .hash = 0x6940210ce3aadd49 },
    .{ .name = "zui_themes.angular", .density = .compact, .hash = 0xcc01d2b3f4adba10 },
    .{ .name = "zui_themes.angular", .density = .comfortable, .hash = 0x21e486c05496fcb2 },
    .{ .name = "zui_themes.angular", .density = .roomy, .hash = 0x06a9ba85c2fdf9ce },
    .{ .name = "zui_themes.boring", .density = .compact, .hash = 0x658e180510590c7c },
    .{ .name = "zui_themes.boring", .density = .comfortable, .hash = 0x5dd7fe8505be2c98 },
    .{ .name = "zui_themes.boring", .density = .roomy, .hash = 0x83677af94eca20ab },
    .{ .name = "zui_themes.hobby", .density = .compact, .hash = 0x9c6da22a89e55e8b },
    .{ .name = "zui_themes.hobby", .density = .comfortable, .hash = 0xcf95081b3c6f44bb },
    .{ .name = "zui_themes.hobby", .density = .roomy, .hash = 0xba8c9e8d0a718037 },
    .{ .name = "zui_themes.fun", .density = .compact, .hash = 0x7c98cd87352fcad4 },
    .{ .name = "zui_themes.fun", .density = .comfortable, .hash = 0x78fd4deba0dd5fd6 },
    .{ .name = "zui_themes.fun", .density = .roomy, .hash = 0x34871d6f9fa5c7d1 },
    .{ .name = "zui_themes.maximalist", .density = .compact, .hash = 0x5ba3b5d389dc6a2e },
    .{ .name = "zui_themes.maximalist", .density = .comfortable, .hash = 0xd146b39b57372113 },
    .{ .name = "zui_themes.maximalist", .density = .roomy, .hash = 0xfba332ab2a195ad2 },
    .{ .name = "zui_themes.niche", .density = .compact, .hash = 0x2a6dab3db754132c },
    .{ .name = "zui_themes.niche", .density = .comfortable, .hash = 0x9ddac1042c407a22 },
    .{ .name = "zui_themes.niche", .density = .roomy, .hash = 0x751dbdc208da701e },
    .{ .name = "zui_themes.futuristic", .density = .compact, .hash = 0x14cf14c9f90a76e7 },
    .{ .name = "zui_themes.futuristic", .density = .comfortable, .hash = 0x70165ef60270f96a },
    .{ .name = "zui_themes.futuristic", .density = .roomy, .hash = 0xae067a01d87864c4 },
    .{ .name = "zui_themes.dystopian", .density = .compact, .hash = 0x87d8d888fc3eb26e },
    .{ .name = "zui_themes.dystopian", .density = .comfortable, .hash = 0x905b72b7c0570fa7 },
    .{ .name = "zui_themes.dystopian", .density = .roomy, .hash = 0x62d73467d56dfabe },
    .{ .name = "zui_themes.alien", .density = .compact, .hash = 0xb15f36a659b24899 },
    .{ .name = "zui_themes.alien", .density = .comfortable, .hash = 0xdc964f6766d8f39d },
    .{ .name = "zui_themes.alien", .density = .roomy, .hash = 0x3e3494d9a99bb466 },
};

const Recorded = struct { name: []const u8, density: design.Density, hash: u64 };

const shipped = design_checks.shipped;

/// Fields of `Tokens` added after `recorded` was written, which its hashes
/// leave out; the test checks each on its own.
const fields_added_after_recording = .{ "state_outline_width", "kinds", "chrome_blur_radius", "overlay_blur_radius", "control_height_growth", "decoration" };

/// Roles added after `recorded` was written, which its hashes leave out of
/// every color by role.
const roles_added_after_recording = [_]design.ColorRole{ .surface_chrome, .surface_alternate };
const ColorsByRole = std.EnumArray(design.ColorRole, zui.Color);

/// Icons added after `recorded` was written, which its hashes leave out of
/// every icon set.
const icons_added_after_recording = [_]design.Icon{ .plus, .minus, .chevron_left, .calendar, .clock, .sun, .moon, .sunrise, .sunset };
const IconCodepoints = std.EnumArray(design.Icon, u21);

fn isAddedAfterRecording(comptime name: []const u8) bool {
    inline for (fields_added_after_recording) |added| {
        if (comptime std.mem.eql(u8, added, name)) return true;
    }
    return false;
}

fn hashOf(hasher: *std.hash.Wyhash, value: anytype) void {
    const T = @TypeOf(value);
    switch (@typeInfo(T)) {
        .float => hasher.update(std.mem.asBytes(&@as(u32, @bitCast(@as(f32, value))))),
        .int => hasher.update(std.mem.asBytes(&@as(u64, @intCast(value)))),
        .bool => hasher.update(&.{@intFromBool(value)}),
        .@"enum" => hasher.update(@tagName(value)),
        .optional => if (value) |present| {
            hasher.update(&.{1});
            hashOf(hasher, present);
        } else hasher.update(&.{0}),
        .array => for (value) |item| hashOf(hasher, item),
        .@"struct" => |info| if (T == ColorsByRole) {
            for (std.enums.values(design.ColorRole)) |role| {
                if (std.mem.indexOfScalar(design.ColorRole, &roles_added_after_recording, role) == null) hashOf(hasher, value.get(role));
            }
        } else if (T == IconCodepoints) {
            for (std.enums.values(design.Icon)) |icon| {
                if (std.mem.indexOfScalar(design.Icon, &icons_added_after_recording, icon) == null) hashOf(hasher, value.get(icon));
            }
        } else inline for (info.fields) |field| {
            if (field.type != void and !comptime isAddedAfterRecording(field.name)) hashOf(hasher, @field(value, field.name));
        },
        .@"union" => switch (value) {
            inline else => |payload, tag| {
                hasher.update(@tagName(tag));
                hashOf(hasher, payload);
            },
        },
        else => @compileError("no hash for " ++ @typeName(T)),
    }
}

fn tokensHashAt(language: design.Design, density: design.Density) u64 {
    var hasher: std.hash.Wyhash = .init(0);
    for (std.enums.values(zui_design.Scheme)) |scheme| {
        var tokens: Tokens = .{};
        _ = zui_design.resolve(language, design_checks.preferencesOf(language, scheme, density), &tokens);
        hashOf(&hasher, tokens);
    }
    return hasher.final();
}

test "every shipped design's tokens at each named density, its surfaces opaque, are what they were before the factors" {
    var mismatched: usize = 0;
    for (shipped) |shipped_design| {
        const language = design_checks.withoutMaterials(shipped_design);
        for (std.enums.values(design.Density)) |density| {
            const hash = tokensHashAt(language, density);
            const expected: ?u64 = for (recorded) |entry| {
                if (std.mem.eql(u8, entry.name, language.name) and entry.density == density) break entry.hash;
            } else null;
            if (expected == null or expected.? != hash) {
                mismatched += 1;
                std.debug.print("    .{{ .name = \"{s}\", .density = .{t}, .hash = 0x{x:0>16} }},\n", .{ language.name, density, hash });
            }
            for (std.enums.values(zui_design.Scheme)) |scheme| {
                var tokens: Tokens = .{};
                _ = zui_design.resolve(language, design_checks.preferencesOf(language, scheme, density), &tokens);
                try std.testing.expectEqual(1, tokens.state_outline_width);
                try std.testing.expectEqual(0, tokens.chrome_blur_radius + tokens.overlay_blur_radius);
                try std.testing.expectEqual(@TypeOf(tokens.control_height_growth).initFill(0), tokens.control_height_growth);
                for (tokens.text_styles.values ++ tokens.italic_text_styles.values) |style| try std.testing.expectEqual(zui.TextDecorationLine.none, style.decoration.line);
                const idle = tokens.colors.get(.idle);
                try std.testing.expectEqual(idle.get(.background), idle.get(.surface_chrome));
                try std.testing.expectEqual(idle.get(.surface_raised), tokens.kind(.{ .depth = .raised }).surface);
            }
        }
    }
    try std.testing.expectEqual(0, mismatched);
}

test "designIndexOf names each shipped design by its presets, and moving a factor names it no more" {
    for (shipped, 0..) |language, index| {
        try testing.expectEqual(index, zui_design.designIndexOf(language.factors, &shipped, index).?);
        const first = zui_design.designIndexOf(language.factors, &shipped, null).?;
        try testing.expect(shipped[first].factors.eql(language.factors));
        inline for (.{ "spacing", "text_size", "face", "corner_shape", "corner_radius", "border_width" }) |factor| {
            var choices: zui_design.Choices = .{};
            const preset = @field(language.factors, factor);
            const steps = std.enums.values(@TypeOf(preset));
            zui_design.choose(&choices, language.factors, @field(zui_design.Setting, factor), steps[(@intFromEnum(preset) + 1) % steps.len]);
            const moved = choices.factors.?;
            if (zui_design.designIndexOf(moved, &shipped, index)) |named| {
                try testing.expect(named != index);
                try testing.expect(shipped[named].factors.eql(moved));
            }
            zui_design.choose(&choices, language.factors, @field(zui_design.Setting, factor), preset);
            try testing.expectEqual(index, zui_design.designIndexOf(choices.factors.?, &shipped, index).?);
        }
        var accented = language.factors;
        accented.accent = .rgb(0xc0ffee);
        try testing.expectEqual(null, zui_design.designIndexOf(accented, &shipped, index));
    }
}

test "choosing each density names it on every shipped design, and moving its spacing or text size reads Custom" {
    for (shipped) |language| {
        for (std.enums.values(design.Density)) |density| {
            var choices: zui_design.Choices = .{};
            zui_design.choose(&choices, language.factors, .density, density);
            try testing.expectEqual(density, zui_design.densityOf(choices.factors.?).?);
            zui_design.choose(&choices, language.factors, .text_size, .larger);
            try testing.expectEqual(null, zui_design.densityOf(choices.factors.?));
        }
        var snug = language.factors;
        snug.spacing = .snug;
        try testing.expectEqual(null, zui_design.densityOf(snug));
    }
}

test "every shipped design keeps its containers' padding within 2:1 at every spacing step" {
    for (shipped) |language| try design_checks.expectBalancedContainerPadding(language);
}

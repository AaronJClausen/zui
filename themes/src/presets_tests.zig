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
    .{ .name = "zui_design.default", .density = .compact, .hash = 0x39a894c707de6579 },
    .{ .name = "zui_design.default", .density = .comfortable, .hash = 0x16e52b1ac4685c2f },
    .{ .name = "zui_design.default", .density = .roomy, .hash = 0xfa2b55af3081dbe7 },
    .{ .name = "zui_themes.fluent", .density = .compact, .hash = 0x0e9c6833c5364fe8 },
    .{ .name = "zui_themes.fluent", .density = .comfortable, .hash = 0xf5ada5a7e3c6dfc9 },
    .{ .name = "zui_themes.fluent", .density = .roomy, .hash = 0x78b7eae9478d045b },
    .{ .name = "zui_themes.libadwaita", .density = .compact, .hash = 0x9edd83261e39fc3f },
    .{ .name = "zui_themes.libadwaita", .density = .comfortable, .hash = 0x9a70084035956ef7 },
    .{ .name = "zui_themes.libadwaita", .density = .roomy, .hash = 0x2d165c805643d532 },
    .{ .name = "zui_themes.breeze", .density = .compact, .hash = 0x90a5a585a9fe98c3 },
    .{ .name = "zui_themes.breeze", .density = .comfortable, .hash = 0x255975ab15eda036 },
    .{ .name = "zui_themes.breeze", .density = .roomy, .hash = 0x231e9c8e2c50d1aa },
    .{ .name = "zui_themes.professional", .density = .compact, .hash = 0x6588cd17bd8c6ffd },
    .{ .name = "zui_themes.professional", .density = .comfortable, .hash = 0x18c689b997d7e285 },
    .{ .name = "zui_themes.professional", .density = .roomy, .hash = 0x35b59c8688716276 },
    .{ .name = "zui_themes.tooling", .density = .compact, .hash = 0x67066f7661f3a940 },
    .{ .name = "zui_themes.tooling", .density = .comfortable, .hash = 0x686fb4998abd2b1f },
    .{ .name = "zui_themes.tooling", .density = .roomy, .hash = 0xbf6d2a9d7c049a98 },
    .{ .name = "zui_themes.colourful", .density = .compact, .hash = 0x1504e16ba02302d1 },
    .{ .name = "zui_themes.colourful", .density = .comfortable, .hash = 0x6218fd67bce2f412 },
    .{ .name = "zui_themes.colourful", .density = .roomy, .hash = 0x00550d848dc69d10 },
    .{ .name = "zui_themes.for_children", .density = .compact, .hash = 0x20bb65fa9d199679 },
    .{ .name = "zui_themes.for_children", .density = .comfortable, .hash = 0xca5ec96e0a0010d4 },
    .{ .name = "zui_themes.for_children", .density = .roomy, .hash = 0x7442408313f5c0d9 },
    .{ .name = "zui_themes.nerdy", .density = .compact, .hash = 0xa4c2a37571333f14 },
    .{ .name = "zui_themes.nerdy", .density = .comfortable, .hash = 0xf024f910c5b9a4c9 },
    .{ .name = "zui_themes.nerdy", .density = .roomy, .hash = 0xcb590ce751f92a11 },
    .{ .name = "zui_themes.social", .density = .compact, .hash = 0xb599c62a0a37a412 },
    .{ .name = "zui_themes.social", .density = .comfortable, .hash = 0x9cdb237c4a6f2c65 },
    .{ .name = "zui_themes.social", .density = .roomy, .hash = 0x5f109f73041a26da },
    .{ .name = "zui_themes.angular", .density = .compact, .hash = 0x8ed81fe1ab08d801 },
    .{ .name = "zui_themes.angular", .density = .comfortable, .hash = 0x49eff2643a7bba08 },
    .{ .name = "zui_themes.angular", .density = .roomy, .hash = 0xf0aadf777d96f5c5 },
    .{ .name = "zui_themes.boring", .density = .compact, .hash = 0x562ba7e81fcd06f4 },
    .{ .name = "zui_themes.boring", .density = .comfortable, .hash = 0x179c0601eb7ef6d5 },
    .{ .name = "zui_themes.boring", .density = .roomy, .hash = 0x49292cdff49c8309 },
    .{ .name = "zui_themes.hobby", .density = .compact, .hash = 0x62a8ca9e7492df12 },
    .{ .name = "zui_themes.hobby", .density = .comfortable, .hash = 0x5b3a7d1debe4476d },
    .{ .name = "zui_themes.hobby", .density = .roomy, .hash = 0xeb0354a38ae7b8f2 },
    .{ .name = "zui_themes.fun", .density = .compact, .hash = 0x037313e298f858b7 },
    .{ .name = "zui_themes.fun", .density = .comfortable, .hash = 0x2b800540455ef9c8 },
    .{ .name = "zui_themes.fun", .density = .roomy, .hash = 0x533ef0ffae33f090 },
    .{ .name = "zui_themes.maximalist", .density = .compact, .hash = 0x5fa7488ddeb36a43 },
    .{ .name = "zui_themes.maximalist", .density = .comfortable, .hash = 0xe73cf9de4897b8e5 },
    .{ .name = "zui_themes.maximalist", .density = .roomy, .hash = 0x39cfa628e0157264 },
    .{ .name = "zui_themes.niche", .density = .compact, .hash = 0xe907cceb9032a1af },
    .{ .name = "zui_themes.niche", .density = .comfortable, .hash = 0x94fc4bc45f86b1ed },
    .{ .name = "zui_themes.niche", .density = .roomy, .hash = 0xf5773e8901d2e9a8 },
    .{ .name = "zui_themes.futuristic", .density = .compact, .hash = 0xe6fac307c782716f },
    .{ .name = "zui_themes.futuristic", .density = .comfortable, .hash = 0x0731f0739dacbe93 },
    .{ .name = "zui_themes.futuristic", .density = .roomy, .hash = 0xc6da36055dfcce01 },
    .{ .name = "zui_themes.dystopian", .density = .compact, .hash = 0x544e78c21234b4c4 },
    .{ .name = "zui_themes.dystopian", .density = .comfortable, .hash = 0x6b009839c592d2f6 },
    .{ .name = "zui_themes.dystopian", .density = .roomy, .hash = 0xbdbae3976a54d58f },
    .{ .name = "zui_themes.alien", .density = .compact, .hash = 0x56fd30bc437c2be4 },
    .{ .name = "zui_themes.alien", .density = .comfortable, .hash = 0x8f5f8149b14350e6 },
    .{ .name = "zui_themes.alien", .density = .roomy, .hash = 0x8fba9851104b8671 },
};

const Recorded = struct { name: []const u8, density: design.Density, hash: u64 };

const shipped = design_checks.shipped;

/// Fields of `Tokens` added after `recorded` was written, which its hashes
/// leave out; the test checks each on its own.
const fields_added_after_recording = .{ "state_outline_width", "kinds", "chrome_blur_radius", "overlay_blur_radius", "control_height_growth" };

/// Roles added after `recorded` was written, which its hashes leave out of
/// every color by role.
const roles_added_after_recording = [_]design.ColorRole{ .surface_chrome, .surface_alternate };
const ColorsByRole = std.EnumArray(design.ColorRole, zui.Color);

/// Icons added after `recorded` was written, which its hashes leave out of
/// every icon set.
const icons_added_after_recording = [_]design.Icon{ .plus, .minus };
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

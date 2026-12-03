const std = @import("std");
const builtin = @import("builtin");
const zui_gpu = @import("zui_gpu");

const log = std.log.scoped(.zui_gpu_renderer);

/// The environment variable naming the backends the renderer does not
/// try, as a comma-separated list of `zui_gpu.Api` names in any case, or
/// `none` for every one, so a machine draws as one that lacks them:
///
/// ```sh
/// ZUI_GPU_BACKENDS=vulkan zig build tour                    # OpenGL draws
/// ZUI_GPU_BACKENDS=vulkan,opengl,opengl_es zig build tour   # the CPU renderer draws
/// ZUI_GPU_BACKENDS=none zig build tour                      # the CPU renderer draws
/// ```
pub const variable = "ZUI_GPU_BACKENDS";

const value_capacity = 256;

/// The backends `variable` switches off; each name in it that is no API
/// is logged as a warning and otherwise ignored.
pub fn switchedOff() std.EnumSet(zui_gpu.Api) {
    var value_bytes: [value_capacity]u8 = undefined;
    const value = valueOf(&value_bytes) catch {
        log.warn("{s} is longer than {d} bytes, so it switches no backend off", .{ variable, value_capacity });
        return .initEmpty();
    } orelse return .initEmpty();
    const parsed = parse(value);
    switch (parsed.unknown_names) {
        0 => {},
        1 => log.warn("{s}={s}: \"{s}\" is no GPU API ({s}) nor none, so it switches nothing off", .{ variable, value, parsed.first_unknown_name, api_names }),
        else => log.warn("{s}={s}: \"{s}\" and {d} other names are no GPU API ({s}) nor none, so they switch nothing off", .{ variable, value, parsed.first_unknown_name, parsed.unknown_names - 1, api_names }),
    }
    return parsed.switched_off;
}

const api_names = blk: {
    var names: []const u8 = "";
    for (std.meta.fieldNames(zui_gpu.Api), 0..) |name, index| names = names ++ (if (index == 0) "" else ", ") ++ name;
    break :blk names;
};

const Parsed = struct {
    switched_off: std.EnumSet(zui_gpu.Api) = .initEmpty(),
    unknown_names: u32 = 0,
    first_unknown_name: []const u8 = "",
};

fn parse(value: []const u8) Parsed {
    var parsed: Parsed = .{};
    var names = std.mem.splitScalar(u8, value, ',');
    while (names.next()) |untrimmed| {
        const name = std.mem.trim(u8, untrimmed, " \t");
        if (name.len == 0) continue;
        if (std.ascii.eqlIgnoreCase(name, "none")) {
            parsed.switched_off = .initFull();
        } else if (apiNamed(name)) |api| {
            parsed.switched_off.insert(api);
        } else {
            if (parsed.unknown_names == 0) parsed.first_unknown_name = name;
            parsed.unknown_names += 1;
        }
    }
    return parsed;
}

fn apiNamed(name: []const u8) ?zui_gpu.Api {
    var lower: [16]u8 = undefined;
    if (name.len > lower.len) return null;
    return std.meta.stringToEnum(zui_gpu.Api, std.ascii.lowerString(&lower, name));
}

/// The variable's value, or null where it is not set or cannot be read on
/// this target.
fn valueOf(into: []u8) error{TooLong}!?[]const u8 {
    if (builtin.os.tag == .windows) {
        var wide: [value_capacity]u16 = undefined;
        const length = kernel32.GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral(variable), &wide, wide.len);
        if (length == 0) return null;
        if (length > into.len) return error.TooLong;
        for (wide[0..length], into[0..length]) |unit, *byte| byte.* = if (unit > 0x7f) '?' else @intCast(unit);
        return into[0..length];
    }
    if (!builtin.link_libc) return null;
    const found = std.mem.span(std.c.getenv(variable) orelse return null);
    if (found.len > into.len) return error.TooLong;
    @memcpy(into[0..found.len], found);
    return into[0..found.len];
}

const kernel32 = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buffer: [*]u16, size: u32) callconv(.winapi) u32;
} else struct {};

test "none, in any case, switches every backend off" {
    try std.testing.expectEqual(std.EnumSet(zui_gpu.Api).initFull(), parse("none").switched_off);
    try std.testing.expectEqual(std.EnumSet(zui_gpu.Api).initFull(), parse("NONE").switched_off);
    try std.testing.expectEqual(std.EnumSet(zui_gpu.Api).initEmpty(), parse("").switched_off);
}

test "a list of APIs, in any case and spacing, switches those off" {
    const parsed = parse("Vulkan, opengl_es,,OPENGL ");
    try std.testing.expectEqual(std.EnumSet(zui_gpu.Api).initMany(&.{ .vulkan, .opengl, .opengl_es }), parsed.switched_off);
    try std.testing.expectEqual(0, parsed.unknown_names);
}

test "a name that is no API is counted, and the rest still switched off" {
    const parsed = parse("vulcan,opengl,gles");
    try std.testing.expectEqual(std.EnumSet(zui_gpu.Api).initOne(.opengl), parsed.switched_off);
    try std.testing.expectEqual(2, parsed.unknown_names);
    try std.testing.expectEqualStrings("vulcan", parsed.first_unknown_name);
}

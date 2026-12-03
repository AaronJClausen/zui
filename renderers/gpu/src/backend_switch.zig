const std = @import("std");
const builtin = @import("builtin");

/// The environment variable that, set to `none`, keeps the renderer from
/// trying any of its backends, so it draws through the CPU renderer as on
/// a machine where none starts.
pub const variable = "ZUI_GPU_BACKENDS";

/// Whether `variable` is `none`, ignoring the case of its letters.
pub fn everyBackendSwitchedOff() bool {
    var value: [8]u8 = undefined;
    return namesNone(valueOf(&value));
}

fn namesNone(value: ?[]const u8) bool {
    return std.ascii.eqlIgnoreCase(value orelse return false, "none");
}

/// The variable's value, or null where it is not set, is longer than
/// `into` or cannot be read on this target.
fn valueOf(into: []u8) ?[]const u8 {
    if (builtin.os.tag == .windows) {
        var wide: [8]u16 = undefined;
        const length = kernel32.GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral(variable), &wide, wide.len);
        if (length == 0 or length > into.len) return null;
        for (wide[0..length], into[0..length]) |unit, *byte| byte.* = if (unit > 0x7f) '?' else @intCast(unit);
        return into[0..length];
    }
    if (!builtin.link_libc) return null;
    const found = std.mem.span(std.c.getenv(variable) orelse return null);
    if (found.len > into.len) return null;
    @memcpy(into[0..found.len], found);
    return into[0..found.len];
}

const kernel32 = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buffer: [*]u16, size: u32) callconv(.winapi) u32;
} else struct {};

test "only none, in any case, switches every backend off" {
    try std.testing.expect(namesNone("none"));
    try std.testing.expect(namesNone("NONE"));
    try std.testing.expect(!namesNone(null));
    try std.testing.expect(!namesNone(""));
    try std.testing.expect(!namesNone("opengl"));
}

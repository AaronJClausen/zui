const std = @import("std");
const builtin = @import("builtin");

/// `ZUI_GPU_BACKENDS` set to `value` until `restore`, which gives it
/// back the value it had, or unsets it:
///
/// ```zig
/// const switched: BackendsSwitchedForTest = .set("vulkan");
/// defer switched.restore();
/// try renderer.init(setup, &text);
/// ```
pub const BackendsSwitchedForTest = struct {
    previous: [capacity:0]Unit = undefined,
    previous_length: ?usize = null,

    const capacity = 256;
    const Unit = if (is_windows) u16 else u8;
    const is_windows = builtin.os.tag == .windows;

    pub fn set(comptime value: []const u8) BackendsSwitchedForTest {
        var switched: BackendsSwitchedForTest = .{};
        if (is_windows) {
            const length = kernel32.GetEnvironmentVariableW(variable, &switched.previous, capacity);
            if (length > 0 and length < capacity) switched.previous_length = length;
            _ = kernel32.SetEnvironmentVariableW(variable, std.unicode.utf8ToUtf16LeStringLiteral(value));
            return switched;
        }
        if (std.c.getenv(variable)) |found| {
            const previous = std.mem.span(found);
            if (previous.len < capacity) {
                @memcpy(switched.previous[0..previous.len], previous);
                switched.previous[previous.len] = 0;
                switched.previous_length = previous.len;
            }
        }
        _ = libc.setenv(variable, value ++ "", 1);
        return switched;
    }

    pub fn restore(switched: *const BackendsSwitchedForTest) void {
        if (is_windows) {
            const previous: ?[*:0]const u16 = if (switched.previous_length) |length| switched.previous[0..length :0] else null;
            _ = kernel32.SetEnvironmentVariableW(variable, previous);
            return;
        }
        if (switched.previous_length) |length| {
            _ = libc.setenv(variable, switched.previous[0..length :0], 1);
        } else {
            _ = libc.unsetenv(variable);
        }
    }

    const variable_name = "ZUI_GPU_BACKENDS";
    const variable = if (is_windows) std.unicode.utf8ToUtf16LeStringLiteral(variable_name) else variable_name;
    const kernel32 = if (is_windows) struct {
        extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buffer: [*]u16, size: u32) callconv(.winapi) u32;
        extern "kernel32" fn SetEnvironmentVariableW(name: [*:0]const u16, value: ?[*:0]const u16) callconv(.winapi) i32;
    } else struct {};
    const libc = struct {
        extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
        extern "c" fn unsetenv(name: [*:0]const u8) c_int;
    };
};

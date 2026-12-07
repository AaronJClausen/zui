const std = @import("std");

/// Sets each field of `Struct` that has a default to it, and leaves the others as they are.
pub fn setToDefaults(comptime Struct: type, target: *Struct) void {
    inline for (@typeInfo(Struct).@"struct".fields) |field| {
        if (field.default_value_ptr) |pointer| {
            const default: *const field.type = @ptrCast(@alignCast(pointer));
            @field(target, field.name) = default.*;
        }
    }
}

test "only the fields with a default are set" {
    const Sample = struct {
        count: u32 = 7,
        name: ?[]const u8 = null,
        untouched: u32,
    };
    var sample: Sample = .{ .count = 1, .name = "x", .untouched = 3 };
    setToDefaults(Sample, &sample);
    try std.testing.expectEqual(@as(u32, 7), sample.count);
    try std.testing.expectEqual(@as(?[]const u8, null), sample.name);
    try std.testing.expectEqual(@as(u32, 3), sample.untouched);
}

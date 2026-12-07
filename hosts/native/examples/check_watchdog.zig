const std = @import("std");
const builtin = @import("builtin");

pub fn start(io: std.Io, check_name: []const u8, seconds: i64) !void {
    const thread = try std.Thread.spawn(.{}, failAfter, .{ io, check_name, seconds });
    thread.detach();
}

fn failAfter(io: std.Io, check_name: []const u8, seconds: i64) void {
    io.sleep(.fromSeconds(seconds), .awake) catch {};
    std.debug.print("{s}: still running after {d} s, so a frame or a wait blocked the host\n", .{ check_name, seconds });
    // libc's exit deadlocks: the GPU driver's exit handlers wait for the lock
    // that a frame blocked in its swap holds.
    if (builtin.link_libc) std.c._exit(1) else std.process.exit(1);
}

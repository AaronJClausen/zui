const std = @import("std");
const zui = @import("zui");

/// Closes a sample's window after the number of frames `--frames <count>`
/// gives, so a script can run it.
pub const Frames = struct {
    limit: ?u32 = null,
    drawn: u32 = 0,

    pub fn from(arguments: []const [:0]const u8) !Frames {
        for (arguments[1..], 1..) |argument, index| {
            if (!std.mem.eql(u8, argument, "--frames")) continue;
            if (index + 1 == arguments.len) return error.MissingFrameCount;
            return .{ .limit = try std.fmt.parseInt(u32, arguments[index + 1], 10) };
        }
        return .{};
    }

    /// Counts a frame drawn, and asks for another until the limit, so a
    /// window that would idle still reaches it.
    pub fn counted(frames: *Frames, waker: zui.Waker) enum { go_on, stop } {
        const limit = frames.limit orelse return .go_on;
        frames.drawn += 1;
        if (frames.drawn >= limit) return .stop;
        waker.wake();
        return .go_on;
    }
};

const std = @import("std");
const session_frames = @import("session_frames.zig");

pub fn main(init: std.process.Init) !void {
    try session_frames.writeFrames(@import("test_card_session").TestCardSession, init);
}

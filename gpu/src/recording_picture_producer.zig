const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");

/// A content stream's producer that writes a picture into each of the
/// recording backend's textures, on its own thread, for tests of streams.
pub const RecordingPictureProducer = struct {
    max_size: [2]u32,

    /// `max_size` is the size of the stream's textures.
    pub fn init(_: std.mem.Allocator, _: contract.NativeDevice, max_size: [2]u32) !RecordingPictureProducer {
        return .{ .max_size = max_size };
    }

    pub fn deinit(_: *RecordingPictureProducer) void {}

    pub fn draw(self: *RecordingPictureProducer, frame: *zui.NativeStreamTexture, picture: []const [4]u8, size: [2]u32) !void {
        const texels: [*][4]u8 = @ptrFromInt(@as(usize, @intCast(frame.texture)));
        for (0..size[1]) |row| @memcpy(texels[row * self.max_size[0] ..][0..size[0]], picture[row * size[0] ..][0..size[0]]);
        const reached: *std.atomic.Value(usize) = @ptrFromInt(@as(usize, @intCast(frame.fence)));
        reached.store(@intCast(frame.value), .release);
    }
};

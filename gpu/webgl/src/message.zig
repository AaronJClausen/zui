const std = @import("std");

/// Text held in the backend itself, so saying why something failed
/// allocates nothing; what does not fit is cut off.
pub const Message = struct {
    bytes: [4096]u8 = undefined,
    len: usize = 0,

    pub fn set(message: *Message, comptime format: []const u8, arguments: anytype) void {
        message.len = 0;
        message.append(format, arguments);
    }

    pub fn append(message: *Message, comptime format: []const u8, arguments: anytype) void {
        var writer: std.Io.Writer = .fixed(message.bytes[message.len..]);
        writer.print(format, arguments) catch {};
        message.len += writer.end;
    }

    /// Where text written in place, such as a driver's log, goes; `commit`
    /// keeps what was written.
    pub fn unused(message: *Message) []u8 {
        return message.bytes[message.len..];
    }

    pub fn commit(message: *Message, written: usize) void {
        message.len += @min(written, message.bytes.len - message.len);
    }

    pub fn text(message: *const Message) []const u8 {
        return message.bytes[0..message.len];
    }
};

test "a message past its capacity is cut off" {
    var message: Message = .{};
    message.set("{s}", .{"a" ** 5000});
    try std.testing.expectEqual(4096, message.text().len);
    message.set("start: {d}", .{3});
    message.append(", then {s}", .{"more"});
    try std.testing.expectEqualStrings("start: 3, then more", message.text());
}

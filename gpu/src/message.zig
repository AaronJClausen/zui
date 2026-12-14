const std = @import("std");

/// Fixed storage for a backend's failure text; text past it is cut off.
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

    /// Room for text written in place, such as a driver's log; `commit` keeps
    /// what was written.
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

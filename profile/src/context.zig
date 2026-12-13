const std = @import("std");
const Io = std.Io;
const Elevation = @import("elevation.zig").Elevation;

/// A test replaces `root` with a directory laid out like the machine's, and
/// gives its own restore file, an elevation that needs no password and
/// typed answers.
pub const Context = struct {
    io: Io,
    arena: std.mem.Allocator,
    root: []const u8,
    restore_path: []const u8,
    elevation: Elevation,
    answers: *Io.Reader,
    out: *Io.Writer,
    process_watch: Io.Duration,
    /// zui-profile's own process, left out of the watch.
    own_pid: ?u32,
    /// A path, or a name the `PATH` finds.
    viewer: []const u8 = "zui-profile-viewer",

    /// Anything but yes, the end of input included, is no.
    pub fn confirm(context: *const Context, question: []const u8) !bool {
        try context.out.print("{s} [y/N] ", .{question});
        try context.out.flush();
        const line = context.answers.takeDelimiter('\n') catch |err| switch (err) {
            error.StreamTooLong => return false,
            else => return err,
        };
        const answer = std.mem.trim(u8, line orelse "", " \t\r");
        try context.out.writeByte('\n');
        return std.ascii.eqlIgnoreCase(answer, "y") or std.ascii.eqlIgnoreCase(answer, "yes");
    }
};

const std = @import("std");
const Io = std.Io;
const Elevation = @import("elevation.zig").Elevation;

/// What a command runs against: the machine, the restore file, the user.
/// A test gives a directory laid out like the machine's, its own restore
/// file, an elevation that needs no password, and the answers it types.
pub const Context = struct {
    io: Io,
    arena: std.mem.Allocator,
    /// `/`, except in tests.
    root: []const u8,
    restore_path: []const u8,
    elevation: Elevation,
    answers: *Io.Reader,
    out: *Io.Writer,
    /// How long `setup` watches the processes for the busy ones.
    process_watch: Io.Duration,
    /// zui-profile's own process, which the watch leaves out.
    own_pid: ?u32,
    /// The viewer `view` starts: a path, or a name the `PATH` finds.
    viewer: []const u8 = "zui-profile-viewer",

    /// Asks a yes-or-no question; anything but yes, the end of input
    /// included, is no.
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

//! What the terminal targets share: `--dump`, which draws frames into
//! cells without a terminal and prints their glyphs, and the notices they
//! keep off the screen.

const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_terminal = @import("zui_terminal");

/// The arguments without `--dump`, when `--dump` is among them.
pub fn dumpArguments(arena: std.mem.Allocator, arguments: []const [:0]const u8) !?[]const [:0]const u8 {
    return withoutFlag(arena, arguments, "--dump");
}

/// The arguments without `flag`, when `flag` is among them.
pub fn withoutFlag(arena: std.mem.Allocator, arguments: []const [:0]const u8, flag: []const u8) !?[]const [:0]const u8 {
    var others: std.ArrayList([:0]const u8) = .empty;
    var found = false;
    for (arguments) |argument| {
        if (std.mem.eql(u8, argument, flag)) found = true else try others.append(arena, argument);
    }
    return if (found) others.items else null;
}

/// The value after `option` and the arguments without either, when
/// `option` and a value are among them.
pub fn withoutOption(arena: std.mem.Allocator, arguments: []const [:0]const u8, option: []const u8) !?struct { value: [:0]const u8, others: []const [:0]const u8 } {
    const index = for (arguments, 0..) |argument, index| {
        if (std.mem.eql(u8, argument, option)) break index;
    } else return null;
    if (index + 1 == arguments.len) return null;
    var others: std.ArrayList([:0]const u8) = .empty;
    try others.appendSlice(arena, arguments[0..index]);
    try others.appendSlice(arena, arguments[index + 2 ..]);
    return .{ .value = arguments[index + 1], .others = others.items };
}

/// The terminal's host, whose run Ctrl+Q ends as well as Ctrl+C.
pub const Host = zui_terminal.HostWith(.{ .closing_chords = &.{.{ .key = .q, .modifiers = .{ .control = true } }} });

/// The terminal is the screen: a line logged on it would stay among the
/// cells until they change.
pub fn noticeAfterStarting(notice: zui_app.Notice) void {
    if (notice != .started) zui_app.logNotice(notice);
}

/// A terminal of `size` cells that is not there: frames declared at
/// `zui_terminal.scale` are drawn into its cells, and `print` writes their
/// glyphs to stdout.
pub const Cells = struct {
    buffer: zui_terminal.CellBuffer = .{},
    size: [2]u16,

    pub fn init(gpa: std.mem.Allocator, size: [2]u16) !Cells {
        var cells: Cells = .{ .size = size };
        try cells.buffer.resize(gpa, size[0], size[1]);
        return cells;
    }

    pub fn deinit(self: *Cells, gpa: std.mem.Allocator) void {
        self.buffer.deinit(gpa);
    }

    /// The terminal's size in layout units at `zui_terminal.scale`.
    pub fn viewport(self: *const Cells) [2]f32 {
        return .{ @as(f32, @floatFromInt(self.size[0])) / zui_terminal.scale[0], @as(f32, @floatFromInt(self.size[1])) / zui_terminal.scale[1] };
    }

    pub fn draw(self: *Cells, background: zui.Color, frame: anytype) void {
        self.buffer.fill(.{ .foreground = background, .background = background });
        zui_terminal.render(&self.buffer, zui_terminal.cellsPerUnit(frame.params), frame.commands());
    }

    pub fn countTextLinesCutShort(self: *const Cells, frame: anytype) usize {
        return zui_terminal.countTextLinesCutShort(self.buffer.bounds(), frame);
    }

    pub fn print(self: *const Cells, io: std.Io) !void {
        var stdout_buffer: [16 * 1024]u8 = undefined;
        var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
        try self.buffer.writeGlyphs(&stdout_writer.interface);
        try stdout_writer.interface.flush();
    }
};

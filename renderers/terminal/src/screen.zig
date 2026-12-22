const std = @import("std");
const zui = @import("zui");
const cells = @import("cells.zig");
const Cell = cells.Cell;
const CellBuffer = cells.CellBuffer;
const CellDecoration = cells.CellDecoration;

/// Alternate screen, hidden cursor, no autowrap (so the bottom-right cell
/// can be written without scrolling), SGR mouse reports for every motion,
/// focus reports and bracketed paste.
pub const enter_sequence = "\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[?1003h\x1b[?1006h\x1b[?1004h\x1b[?2004h";
pub const leave_sequence = "\x1b[?2004l\x1b[?1004l\x1b[?1006l\x1b[?1003l\x1b[?7h\x1b[0m\x1b[?25h\x1b[?1049l";
const begin_synchronized_update = "\x1b[?2026h";
const end_synchronized_update = "\x1b[?2026l";

/// Double-buffered cells. Each `present` writes only the cells that changed.
pub const Screen = struct {
    back: CellBuffer = .{},
    front: CellBuffer = .{},
    needs_full_redraw: bool = true,
    /// Where the hidden cursor goes after each frame. A terminal puts an
    /// input method's window beside it.
    caret: ?[2]u16 = null,
    cursor_placed_at: ?[2]u16 = null,

    pub fn deinit(self: *Screen, gpa: std.mem.Allocator) void {
        self.back.deinit(gpa);
        self.front.deinit(gpa);
    }

    /// The buffer to render the next frame into, cleared to `background`.
    pub fn begin(self: *Screen, gpa: std.mem.Allocator, size: [2]u16, background: zui.Color) !*CellBuffer {
        if (size[0] != self.back.columns or size[1] != self.back.rows) {
            try self.back.resize(gpa, size[0], size[1]);
            try self.front.resize(gpa, size[0], size[1]);
            self.needs_full_redraw = true;
        }
        self.back.fill(.{ .foreground = background, .background = background });
        return &self.back;
    }

    pub fn present(self: *Screen, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.writeAll(begin_synchronized_update);
        var cursor: ?[2]usize = null;
        var foreground: ?zui.Color = null;
        var background: ?zui.Color = null;
        var decoration: CellDecoration = .none;
        for (0..self.back.rows) |row| {
            for (0..self.back.columns) |column| {
                const index = row * self.back.columns + column;
                const cell = self.back.cells[index];
                if (!self.needs_full_redraw and cell.eql(self.front.cells[index])) continue;

                if (cursor == null or cursor.?[0] != column or cursor.?[1] != row) try writer.print("\x1b[{d};{d}H", .{ row + 1, column + 1 });
                if (foreground == null or !foreground.?.eql(cell.foreground)) try writer.print("\x1b[38;2;{d};{d};{d}m", .{ cell.foreground.r, cell.foreground.g, cell.foreground.b });
                if (background == null or !background.?.eql(cell.background)) try writer.print("\x1b[48;2;{d};{d};{d}m", .{ cell.background.r, cell.background.g, cell.background.b });
                try changeDecoration(writer, decoration, cell.decoration);
                try writeCodepoint(writer, cell.codepoint);
                cursor = .{ column + 1, row };
                foreground = cell.foreground;
                background = cell.background;
                decoration = cell.decoration;
            }
        }
        try changeDecoration(writer, decoration, .none);
        if (cursor != null) self.cursor_placed_at = null;
        try self.placeCursor(writer);
        try writer.writeAll(end_synchronized_update);
        try writer.flush();
        @memcpy(self.front.cells, self.back.cells);
        self.needs_full_redraw = false;
    }

    fn placeCursor(self: *Screen, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const caret = self.caret orelse return;
        const column = @min(caret[0], self.back.columns -| 1);
        const row = @min(caret[1], self.back.rows -| 1);
        if (self.cursor_placed_at) |placed| if (placed[0] == column and placed[1] == row) return;
        try writer.print("\x1b[{d};{d}H", .{ row + 1, column + 1 });
        self.cursor_placed_at = .{ column, row };
    }
};

fn changeDecoration(writer: *std.Io.Writer, from: CellDecoration, to: CellDecoration) std.Io.Writer.Error!void {
    if (from.eql(to)) return;
    if (std.meta.activeTag(from) != to) {
        switch (from) {
            .none => {},
            .underline => try writer.writeAll("\x1b[24m"),
            .strike => try writer.writeAll("\x1b[29m"),
        }
        switch (to) {
            .none => {},
            .underline => try writer.writeAll("\x1b[4m"),
            .strike => try writer.writeAll("\x1b[9m"),
        }
    }
    const color_before = underlineColorOf(from);
    const color_after = underlineColorOf(to);
    if (std.meta.eql(color_before, color_after)) return;
    // In colons a terminal without underline colors ignores the whole
    // parameter; in semicolons it would read the parts as other attributes.
    if (color_after) |color| {
        try writer.print("\x1b[58:2::{d}:{d}:{d}m", .{ color.r, color.g, color.b });
    } else try writer.writeAll("\x1b[59m");
}

fn underlineColorOf(decoration: CellDecoration) ?zui.Color {
    return switch (decoration) {
        .none, .strike => null,
        .underline => |color| color,
    };
}

fn writeCodepoint(writer: *std.Io.Writer, codepoint: u21) std.Io.Writer.Error!void {
    var bytes: [4]u8 = undefined;
    const length = std.unicode.utf8Encode(codepoint, &bytes) catch return writer.writeByte('?');
    try writer.writeAll(bytes[0..length]);
}

test "the cursor goes to the caret after the cells, once while neither moves, and stays in the grid" {
    var screen: Screen = .{};
    defer screen.deinit(std.testing.allocator);
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();

    _ = try screen.begin(std.testing.allocator, .{ 3, 2 }, .black);
    screen.caret = .{ 1, 1 };
    try screen.present(&output.writer);
    try std.testing.expect(std.mem.endsWith(u8, output.written(), "\x1b[2;2H" ++ end_synchronized_update));
    output.clearRetainingCapacity();

    _ = try screen.begin(std.testing.allocator, .{ 3, 2 }, .black);
    try screen.present(&output.writer);
    try std.testing.expectEqualStrings(begin_synchronized_update ++ end_synchronized_update, output.written());
    output.clearRetainingCapacity();

    const buffer = try screen.begin(std.testing.allocator, .{ 3, 2 }, .black);
    buffer.at(0, 0).codepoint = 'x';
    try screen.present(&output.writer);
    try std.testing.expect(std.mem.endsWith(u8, output.written(), "x\x1b[2;2H" ++ end_synchronized_update));
    output.clearRetainingCapacity();

    _ = try screen.begin(std.testing.allocator, .{ 3, 2 }, .black);
    screen.caret = .{ 40, 9 };
    try screen.present(&output.writer);
    try std.testing.expect(std.mem.endsWith(u8, output.written(), " \x1b[2;3H" ++ end_synchronized_update));
}

test "only changed cells are written after the first present" {
    var screen: Screen = .{};
    defer screen.deinit(std.testing.allocator);
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();

    _ = try screen.begin(std.testing.allocator, .{ 3, 1 }, .black);
    try screen.present(&output.writer);
    output.clearRetainingCapacity();

    const buffer = try screen.begin(std.testing.allocator, .{ 3, 1 }, .black);
    buffer.at(2, 0).codepoint = 'x';
    try screen.present(&output.writer);
    try std.testing.expectEqualStrings(begin_synchronized_update ++ "\x1b[1;3H\x1b[38;2;0;0;0m\x1b[48;2;0;0;0mx" ++ end_synchronized_update, output.written());
}

test "a decorated cell is written with its attribute and underline color, which end with its run and the frame" {
    var screen: Screen = .{};
    defer screen.deinit(std.testing.allocator);
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();

    const buffer = try screen.begin(std.testing.allocator, .{ 6, 1 }, .black);
    for ("abcdef", buffer.cells) |byte, *cell| cell.codepoint = byte;
    for (buffer.cells[1..3]) |*cell| cell.decoration = .{ .underline = null };
    buffer.cells[3].decoration = .{ .underline = .rgb(0xff8000) };
    buffer.cells[5].decoration = .strike;
    try screen.present(&output.writer);
    try std.testing.expect(std.mem.endsWith(u8, output.written(), "a\x1b[4mbc\x1b[58:2::255:128:0md\x1b[24m\x1b[59me\x1b[9mf\x1b[29m" ++ end_synchronized_update));
    output.clearRetainingCapacity();

    const next = try screen.begin(std.testing.allocator, .{ 6, 1 }, .black);
    @memcpy(next.cells, screen.front.cells);
    next.cells[1].decoration = .none;
    try screen.present(&output.writer);
    try std.testing.expectEqualStrings(begin_synchronized_update ++ "\x1b[1;2H\x1b[38;2;0;0;0m\x1b[48;2;0;0;0mb" ++ end_synchronized_update, output.written());
}

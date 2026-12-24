const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");

/// The scale a terminal's record declares: a cell is 8 × 16 layout units, so
/// UIs written for pixel renderers lay out sensibly in a terminal too.
pub const scale: [2]f32 = .{ 1.0 / 8.0, 1.0 / 16.0 };

/// Layout units per cell on each axis at `scale`.
pub const units_per_cell: [2]f32 = .{ 1 / scale[0], 1 / scale[1] };

pub const Cell = struct {
    codepoint: u21 = ' ',
    foreground: zui.Color = .white,
    background: zui.Color = .black,
    decoration: CellDecoration = .none,

    pub fn eql(self: Cell, other: Cell) bool {
        return self.codepoint == other.codepoint and self.foreground.eql(other.foreground) and self.background.eql(other.background) and self.decoration.eql(other.decoration);
    }

    fn isBlankOrBoxDrawing(self: Cell) bool {
        return self.codepoint == ' ' or (self.codepoint >= 0x2500 and self.codepoint <= 0x257F);
    }
};

/// The attribute that underlines or strikes a cell. A terminal colors only
/// an underline apart from its text.
pub const CellDecoration = union(zui.TextDecorationLine) {
    none,
    /// Null for the foreground's color.
    underline: ?zui.Color,
    strike,

    pub fn eql(self: CellDecoration, other: CellDecoration) bool {
        return std.meta.eql(self, other);
    }
};

/// A half-open range of cells: `left..right` columns, `top..bottom` rows.
pub const CellRect = struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    /// The cells `rect` covers at `cells_per_unit`, each edge rounded to
    /// the nearer cell edge.
    pub fn fromLayout(rect: zui.Rect, cells_per_unit: [2]f32) CellRect {
        return .{
            .left = roundToCell(rect.x * cells_per_unit[0]),
            .top = roundToCell(rect.y * cells_per_unit[1]),
            .right = roundToCell((rect.x + rect.width) * cells_per_unit[0]),
            .bottom = roundToCell((rect.y + rect.height) * cells_per_unit[1]),
        };
    }

    pub fn intersect(self: CellRect, other: CellRect) CellRect {
        return .{
            .left = @max(self.left, other.left),
            .top = @max(self.top, other.top),
            .right = @min(self.right, other.right),
            .bottom = @min(self.bottom, other.bottom),
        };
    }

    pub fn isEmpty(self: CellRect) bool {
        return self.right <= self.left or self.bottom <= self.top;
    }

    pub fn contains(self: CellRect, column: i32, row: i32) bool {
        return column >= self.left and column < self.right and row >= self.top and row < self.bottom;
    }
};

fn roundToCell(value: f32) i32 {
    const limit: f32 = std.math.maxInt(i16);
    return @intFromFloat(@round(std.math.clamp(value, -limit, limit)));
}

pub const CellBuffer = struct {
    columns: u16 = 0,
    rows: u16 = 0,
    cells: []Cell = &.{},

    pub fn deinit(self: *CellBuffer, gpa: std.mem.Allocator) void {
        gpa.free(self.cells);
        self.* = .{};
    }

    pub fn resize(self: *CellBuffer, gpa: std.mem.Allocator, columns: u16, rows: u16) !void {
        const count = @as(usize, columns) * rows;
        if (count != self.cells.len) self.cells = try gpa.realloc(self.cells, count);
        self.columns = columns;
        self.rows = rows;
    }

    pub fn fill(self: *CellBuffer, cell: Cell) void {
        @memset(self.cells, cell);
    }

    pub fn bounds(self: *const CellBuffer) CellRect {
        return .{ .right = self.columns, .bottom = self.rows };
    }

    /// `column` and `row` must lie inside `bounds()`.
    pub fn at(self: *CellBuffer, column: i32, row: i32) *Cell {
        return &self.cells[@as(usize, @intCast(row)) * self.columns + @as(usize, @intCast(column))];
    }

    /// The glyphs alone, one line per row.
    pub fn writeGlyphs(self: *const CellBuffer, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        for (0..self.rows) |row| {
            for (self.cells[row * self.columns ..][0..self.columns]) |cell| {
                var bytes: [4]u8 = undefined;
                const length = std.unicode.utf8Encode(cell.codepoint, &bytes) catch {
                    try writer.writeByte('?');
                    continue;
                };
                try writer.writeAll(bytes[0..length]);
            }
            try writer.writeByte('\n');
        }
    }
};

/// Paints one frame's commands and `textDecorations()` into `buffer` at `cells_per_unit`, the
/// frame's `zui_terminal.cellsPerUnit`.
pub fn render(buffer: *CellBuffer, cells_per_unit: [2]f32, commands: anytype, text_decorations: []const zui.TextDecoration) void {
    var clips: ClipStack = .{ .whole_buffer = buffer.bounds() };
    for (commands) |command| {
        const area = CellRect.fromLayout(command.bounds, cells_per_unit);
        switch (command.payload) {
            .rectangle => |rectangle| fillRectangle(buffer, area.intersect(clips.current()), rectangle.color),
            .border => |border| drawBorder(buffer, area, clips.current(), border.color, border.widths, border.corner_radius),
            .text => |text| drawText(buffer, area, clips.current(), cells_per_unit, text.content, text.style, text.decorationIn(text_decorations)),
            .clip_begin => |clip| clips.push(CellRect.fromLayout(clip, cells_per_unit)),
            .clip_end => clips.pop(),
        }
    }
}

fn blend(below: zui.Color, above: zui.Color) zui.Color {
    if (above.a == 255) return above;
    return below.mix(.{ .r = above.r, .g = above.g, .b = above.b }, @as(f32, @floatFromInt(above.a)) / 255);
}

fn fillRectangle(buffer: *CellBuffer, area: CellRect, color: zui.Color) void {
    if (area.isEmpty()) return;
    var row = area.top;
    while (row < area.bottom) : (row += 1) {
        var column = area.left;
        while (column < area.right) : (column += 1) {
            const cell = buffer.at(column, row);
            cell.background = blend(cell.background, color);
            if (color.a == 255) {
                cell.codepoint = ' ';
                cell.decoration = .none;
            } else {
                cell.foreground = blend(cell.foreground, color);
                switch (cell.decoration) {
                    .none, .strike => {},
                    .underline => |*underline_color| if (underline_color.*) |below| {
                        underline_color.* = blend(below, color);
                    },
                }
            }
        }
    }
}

const BoxGlyphs = struct {
    horizontal: u21 = '─',
    vertical: u21 = '│',
    top_left: u21,
    top_right: u21,
    bottom_left: u21,
    bottom_right: u21,

    const square: BoxGlyphs = .{ .top_left = '┌', .top_right = '┐', .bottom_left = '└', .bottom_right = '┘' };
    const rounded: BoxGlyphs = .{ .top_left = '╭', .top_right = '╮', .bottom_left = '╰', .bottom_right = '╯' };
};

/// zui emits a border after its element's children, so border glyphs go only
/// on blank or box-drawing cells, never over the content.
fn drawBorder(buffer: *CellBuffer, area: CellRect, clip: CellRect, color: zui.Color, widths: zui.Edges, radius: zui.CornerRadius) void {
    if (area.isEmpty()) return;
    const is_rounded = radius.top_left > 0 or radius.top_right > 0 or radius.bottom_left > 0 or radius.bottom_right > 0;
    const glyphs: BoxGlyphs = if (is_rounded) .rounded else .square;
    const last_column = area.right - 1;
    const last_row = area.bottom - 1;
    const has_top = widths.top > 0;
    const has_bottom = widths.bottom > 0;
    const has_left = widths.left > 0;
    const has_right = widths.right > 0;

    const is_single_row = area.bottom - area.top == 1;
    if (is_single_row) {
        if (has_left) putBorderGlyph(buffer, clip, area.left, area.top, '[', color);
        if (has_right) putBorderGlyph(buffer, clip, last_column, area.top, ']', color);
        return;
    }

    var column = area.left;
    while (column <= last_column) : (column += 1) {
        if (has_top) putBorderGlyph(buffer, clip, column, area.top, glyphs.horizontal, color);
        if (has_bottom) putBorderGlyph(buffer, clip, column, last_row, glyphs.horizontal, color);
    }
    var row = area.top;
    while (row <= last_row) : (row += 1) {
        if (has_left) putBorderGlyph(buffer, clip, area.left, row, glyphs.vertical, color);
        if (has_right) putBorderGlyph(buffer, clip, last_column, row, glyphs.vertical, color);
    }
    if (has_top and has_left) putBorderGlyph(buffer, clip, area.left, area.top, glyphs.top_left, color);
    if (has_top and has_right) putBorderGlyph(buffer, clip, last_column, area.top, glyphs.top_right, color);
    if (has_bottom and has_left) putBorderGlyph(buffer, clip, area.left, last_row, glyphs.bottom_left, color);
    if (has_bottom and has_right) putBorderGlyph(buffer, clip, last_column, last_row, glyphs.bottom_right, color);
}

fn putBorderGlyph(buffer: *CellBuffer, clip: CellRect, column: i32, row: i32, glyph: u21, color: zui.Color) void {
    if (!clip.contains(column, row)) return;
    const cell = buffer.at(column, row);
    if (!cell.isBlankOrBoxDrawing()) return;
    cell.codepoint = glyph;
    cell.foreground = blend(cell.background, color);
    cell.decoration = .none;
}

fn drawText(buffer: *CellBuffer, area: CellRect, clip: CellRect, cells_per_unit: [2]f32, content: []const u8, style: anytype, decoration: zui.TextDecoration) void {
    const row = area.top;
    const decorated_length = if (decoration.line == .none) 0 else std.mem.trimEnd(u8, content, " ").len;
    var next_column = area.left;
    var glyphs = zui_glyphs.layOut({}, content, style, .{ .cells = units_per_cell }).?;
    while (true) {
        const is_decorated = glyphs.codepoints.index < decorated_length;
        const glyph = glyphs.next() orelse return;
        const column = area.left + roundToCell(glyph.pen_x * cells_per_unit[0]);
        if (is_decorated) decorateBlanks(buffer, clip, row, next_column, column, style.color, decoration);
        next_column = column + 1;
        if (column >= clip.right) return;
        if (!clip.contains(column, row)) continue;
        const cell = buffer.at(column, row);
        cell.codepoint = shownAs(glyph.codepoint);
        cell.foreground = blend(cell.background, style.color);
        cell.decoration = if (is_decorated) decorationOn(cell.background, decoration) else .none;
    }
}

/// The cells letter spacing skips between two glyphs, so their line is unbroken.
fn decorateBlanks(buffer: *CellBuffer, clip: CellRect, row: i32, first_column: i32, end_column: i32, text_color: zui.Color, decoration: zui.TextDecoration) void {
    var column = @max(first_column, clip.left);
    while (column < @min(end_column, clip.right)) : (column += 1) {
        if (!clip.contains(column, row)) return;
        const cell = buffer.at(column, row);
        if (cell.codepoint != ' ') continue;
        cell.foreground = blend(cell.background, text_color);
        cell.decoration = decorationOn(cell.background, decoration);
    }
}

fn decorationOn(background: zui.Color, decoration: zui.TextDecoration) CellDecoration {
    if (decoration.color) |color| if (color.a == 0) return .none;
    return switch (decoration.line) {
        .none => .none,
        .underline => .{ .underline = if (decoration.color) |color| blend(background, color) else null },
        .strike => .strike,
    };
}

/// What a cell holds for `codepoint`: a control is a space, and a private-use
/// codepoint, which an icon font draws and no terminal font is known to, a
/// small square.
fn shownAs(codepoint: u21) u21 {
    if (isControl(codepoint)) return ' ';
    if (codepoint >= private_use_first and codepoint <= private_use_last) return icon_stand_in;
    return codepoint;
}

const private_use_first = 0xE000;
const private_use_last = 0xF8FF;
const icon_stand_in = '▪';

/// A terminal acts on these instead of showing them.
fn isControl(codepoint: u21) bool {
    return codepoint < 0x20 or (codepoint >= 0x7F and codepoint <= 0x9F);
}

/// How many of `frame`'s text lines lose a glyph past a side of their clip.
/// A line scrolled out of view, vertically or sideways, is not counted.
pub fn countTextLinesCutShort(whole_buffer: CellRect, frame: anytype) usize {
    const cells_per_unit: [2]f32 = .{ frame.params.scale[0] * frame.params.zoom, frame.params.scale[1] * frame.params.zoom };
    var clips: ClipStack = .{ .whole_buffer = whole_buffer };
    var depths_scrolling_sideways: std.StaticBitSet(ClipStack.capacity) = .initEmpty();
    var lines_cut_short: usize = 0;
    for (frame.commands()) |command| {
        switch (command.payload) {
            .text => |text| {
                const inside_sideways_scroll = clips.depth > 0 and depths_scrolling_sideways.findFirstSet() != null;
                if (inside_sideways_scroll) continue;
                const clip = clips.current();
                const area = CellRect.fromLayout(command.bounds, cells_per_unit);
                if (area.top < clip.top or area.top >= clip.bottom) continue;
                var glyphs = zui_glyphs.layOut({}, text.content, text.style, .{ .cells = units_per_cell }).?;
                while (glyphs.next()) |glyph| {
                    const column = area.left + roundToCell(glyph.pen_x * cells_per_unit[0]);
                    if (column < clip.left or column >= clip.right) {
                        lines_cut_short += 1;
                        break;
                    }
                }
            },
            .clip_begin => |clip| {
                const fits = clips.depth < ClipStack.capacity;
                clips.push(CellRect.fromLayout(clip, cells_per_unit));
                if (fits) depths_scrolling_sideways.setValue(clips.depth - 1, scrollsSideways(frame, command.id));
            },
            .clip_end => {
                const pops_a_clip = clips.overflow == 0 and clips.depth > 0;
                clips.pop();
                if (pops_a_clip) depths_scrolling_sideways.unset(clips.depth);
            },
            else => {},
        }
    }
    return lines_cut_short;
}

/// How many of `frame`'s text lines share a row with a border or a divider that
/// an element around them draws across it. A box of two rows with a line in
/// each leaves its text no other row, and is not counted.
pub fn countTextLinesOnRules(frame: anytype) usize {
    const cells_per_unit: [2]f32 = .{ frame.params.scale[0] * frame.params.zoom, frame.params.scale[1] * frame.params.zoom };
    var lines_on_rules: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload != .text) continue;
        const line = CellRect.fromLayout(command.bounds, cells_per_unit);
        var element = for (0..frame.elementCount()) |index| {
            if (frame.element_id[index] == command.id) break frame.inspect(@intCast(index));
        } else continue;
        while (true) {
            if (drawsRuleAcross(frame, element, line, cells_per_unit)) {
                lines_on_rules += 1;
                break;
            }
            if (element.flags.floating) break;
            element = frame.inspect(element.parent orelse break);
        }
    }
    return lines_on_rules;
}

fn drawsRuleAcross(frame: anytype, element: anytype, line: CellRect, cells_per_unit: [2]f32) bool {
    const decoration = element.decoration orelse return false;
    const border = decoration.border orelse return false;
    const box = CellRect.fromLayout(element.rect, cells_per_unit);
    const rows = box.bottom - box.top;
    const leaves_a_row_free = rows > @as(i32, @intFromBool(border.widths.top > 0)) + @intFromBool(border.widths.bottom > 0);
    if (rows > 1 and leaves_a_row_free) {
        if (border.widths.top > 0 and line.top == box.top) return true;
        if (border.widths.bottom > 0 and line.top == box.bottom - 1) return true;
    }
    if (border.between_children == 0) return false;
    for (frame.commands()) |command| {
        if (command.id != element.id or command.payload != .rectangle) continue;
        const divider = CellRect.fromLayout(command.bounds, cells_per_unit);
        if (divider.bottom - divider.top == 1 and rows > 1 and divider.top == line.top and !divider.intersect(line).isEmpty()) return true;
    }
    return false;
}

fn scrollsSideways(frame: anytype, element_id: u64) bool {
    const index = frame.lookup(element_id) orelse return false;
    return frame.inspect(index).flags.scrolls(.x);
}

/// zui intersects each clip with its enclosing ones, so `clip_end` only
/// restores the enclosing clip.
const ClipStack = struct {
    const capacity = 64;

    whole_buffer: CellRect,
    rects: [capacity]CellRect = undefined,
    depth: usize = 0,
    overflow: usize = 0,

    fn current(self: *const ClipStack) CellRect {
        return if (self.depth == 0) self.whole_buffer else self.rects[self.depth - 1];
    }

    fn push(self: *ClipStack, rect: CellRect) void {
        if (self.depth == self.rects.len) {
            self.overflow += 1;
            return;
        }
        self.rects[self.depth] = rect.intersect(self.whole_buffer);
        self.depth += 1;
    }

    fn pop(self: *ClipStack) void {
        if (self.overflow > 0) {
            self.overflow -= 1;
        } else if (self.depth > 0) {
            self.depth -= 1;
        }
    }
};

const testing = std.testing;
const TestUi = zui.Context(.{ .Text = @import("zui_testing").FixedMetricsText(u16) });
const TestCommand = TestUi.RenderCommand;

fn testBuffer(columns: u16, rows: u16) !CellBuffer {
    var buffer: CellBuffer = .{};
    try buffer.resize(testing.allocator, columns, rows);
    buffer.fill(.{});
    return buffer;
}

fn rowText(buffer: *CellBuffer, row: i32, output: []u8) []const u8 {
    var length: usize = 0;
    for (0..buffer.columns) |column| {
        length += std.unicode.utf8Encode(buffer.at(@intCast(column), row).codepoint, output[length..]) catch unreachable;
    }
    return output[0..length];
}

test "an edge between two cells rounds to the nearer" {
    const area = CellRect.fromLayout(.{ .x = 3, .y = 9, .width = 18, .height = 30 }, scale);
    try testing.expectEqual(CellRect{ .left = 0, .top = 1, .right = 3, .bottom = 2 }, area);
}

test "text is clipped and borders do not overwrite it" {
    var buffer = try testBuffer(10, 3);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 80, .height = 48 }, .id = 0, .z = 0, .payload = .{ .clip_begin = .{ .x = 0, .y = 0, .width = 48, .height = 48 } } },
        .{ .bounds = .{ .x = 8, .y = 16, .width = 64, .height = 16 }, .id = 0, .z = 0, .payload = .{ .text = .{ .content = "clipped!", .style = .{}, .line = 0 } } },
        .{ .bounds = .{}, .id = 0, .z = 0, .payload = .clip_end },
        .{ .bounds = .{ .x = 0, .y = 0, .width = 80, .height = 48 }, .id = 0, .z = 0, .payload = .{ .border = .{ .color = .white, .widths = .all(1), .corner_radius = .zero } } },
    };
    render(&buffer, scale, &commands, &.{});
    var output: [64]u8 = undefined;
    try testing.expectEqualStrings("┌────────┐", rowText(&buffer, 0, &output));
    try testing.expectEqualStrings("│clipp   │", rowText(&buffer, 1, &output));
    try testing.expectEqualStrings("└────────┘", rowText(&buffer, 2, &output));
}

test "an icon font's private-use codepoints are painted as a small square" {
    var buffer = try testBuffer(4, 1);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 32, .height = 16 }, .id = 0, .z = 0, .payload = .{ .text = .{ .content = "a\u{ea5f}\u{f8ff}\u{e000}", .style = .{}, .line = 0 } } },
    };
    render(&buffer, scale, &commands, &.{});
    const codepoints = [_]u21{ 'a', '▪', '▪', '▪' };
    for (codepoints, 0..) |codepoint, column| try testing.expectEqual(codepoint, buffer.at(@intCast(column), 0).codepoint);
}

test "control characters are painted as spaces, C1 among them" {
    var buffer = try testBuffer(6, 1);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .x = 0, .y = 0, .width = 48, .height = 16 }, .id = 0, .z = 0, .payload = .{ .text = .{ .content = "a\x1b\x7f\u{9b}\u{85}\u{a0}", .style = .{}, .line = 0 } } },
    };
    render(&buffer, scale, &commands, &.{});
    const codepoints = [_]u21{ 'a', ' ', ' ', ' ', ' ', 0xA0 };
    for (codepoints, 0..) |codepoint, column| try testing.expectEqual(codepoint, buffer.at(@intCast(column), 0).codepoint);
}

test "a line past its clip's side is cut short, and one scrolled out of view is not" {
    var text: @import("zui_testing").FixedMetricsText(u16) = .{};
    var ui: TestUi = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 80, 48 }, .scale = scale } });
    ui.open(.{ .id = .of("narrow"), .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(16) } }, .clip = .both });
    ui.text("cut short here", .{ .wrap = .none });
    ui.close();
    ui.open(.{ .id = .of("marquee"), .layout = .{ .sizing = .{ .width = .fixed(40), .height = .fixed(16) } }, .scroll = .{ .horizontal = true, .vertical = false } });
    ui.text("scrolled sideways", .{ .wrap = .none });
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectEqual(@as(usize, 1), countTextLinesCutShort(.{ .right = 10, .bottom = 3 }, frame));
}

test "a text is on a rule when a border or a divider around it is drawn across its row, unless its box has no other" {
    const Case = struct { rows: f32, padding: f32 = 0, border: zui.Border, on_rules: usize };
    for ([_]Case{
        .{ .rows = 4, .border = .{ .color = .white, .widths = .all(1) }, .on_rules = 1 },
        .{ .rows = 4, .padding = 16, .border = .{ .color = .white, .widths = .all(1) }, .on_rules = 0 },
        .{ .rows = 2, .border = .{ .color = .white, .widths = .{ .bottom = 1 } }, .on_rules = 1 },
        .{ .rows = 2, .border = .{ .color = .white, .widths = .all(1) }, .on_rules = 0 },
        .{ .rows = 2, .border = .{ .color = .white, .between_children = 1 }, .on_rules = 1 },
        .{ .rows = 1, .border = .{ .color = .white, .widths = .all(1) }, .on_rules = 0 },
    }) |case| {
        var text: @import("zui_testing").FixedMetricsText(u16) = .{};
        var ui: TestUi = try .init(testing.allocator, testing.io, &text);
        defer ui.deinit(testing.allocator);
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 80, 64 }, .scale = scale } });
        ui.open(.{
            .layout = .{ .direction = .top_to_bottom, .sizing = .{ .width = .fixed(80), .height = .fixed(case.rows * 16) }, .padding = .{ .top = case.padding } },
            .decoration = .{ .border = case.border },
        });
        ui.text("above", .{ .wrap = .none });
        if (case.rows == 2) ui.text("below", .{ .wrap = .none });
        ui.close();
        const frame = ui.endFrame();
        defer ui.release(frame);
        try testing.expectEqual(case.on_rules, countTextLinesOnRules(frame));
    }
}

test "a one-row border becomes brackets" {
    var buffer = try testBuffer(4, 1);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .width = 32, .height = 16 }, .id = 0, .z = 0, .payload = .{ .border = .{ .color = .white, .widths = .all(1), .corner_radius = .zero } } },
    };
    render(&buffer, scale, &commands, &.{});
    var output: [16]u8 = undefined;
    try testing.expectEqualStrings("[  ]", rowText(&buffer, 0, &output));
}

test "translucent rectangles blend over what is below" {
    var buffer = try testBuffer(2, 1);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .width = 16, .height = 16 }, .id = 0, .z = 0, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        .{ .bounds = .{ .width = 8, .height = 16 }, .id = 0, .z = 0, .payload = .{ .rectangle = .{ .color = .rgba(0x00000080), .corner_radius = .zero } } },
    };
    render(&buffer, scale, &commands, &.{});
    try testing.expect(buffer.at(0, 0).background.r < 200);
    try testing.expectEqual(@as(u8, 255), buffer.at(1, 0).background.r);
}

test "letter spacing spreads glyphs over the cells it covers" {
    var buffer = try testBuffer(6, 1);
    defer buffer.deinit(testing.allocator);
    const commands = [_]TestCommand{
        .{ .bounds = .{ .width = 48, .height = 16 }, .id = 0, .z = 0, .payload = .{ .text = .{ .content = "abc", .style = .{ .letter_spacing = 8 }, .line = 0 } } },
    };
    render(&buffer, scale, &commands, &.{});
    var output: [16]u8 = undefined;
    try testing.expectEqualStrings("a b c ", rowText(&buffer, 0, &output));
}

fn decoratedText(bounds: zui.Rect, content: []const u8, letter_spacing: f32, decoration: @FieldType(TestCommand.Text, "decoration")) TestCommand {
    return .{ .bounds = bounds, .id = 0, .z = 0, .payload = .{ .text = .{ .content = content, .style = .{ .color = .white, .letter_spacing = letter_spacing }, .line = 0, .decoration = decoration } } };
}

test "decorated text sets its cells' attribute up to its trailing spaces, across the cells letter spacing skips" {
    var buffer = try testBuffer(8, 3);
    defer buffer.deinit(testing.allocator);
    const decorations = [_]zui.TextDecoration{ .underline, .{ .line = .underline, .color = .rgba(0xffffff80) }, .strike };
    const commands = [_]TestCommand{
        decoratedText(.{ .width = 64, .height = 16 }, "a b  ", 0, 0),
        decoratedText(.{ .y = 16, .width = 64, .height = 16 }, "ab", 8, 1),
        decoratedText(.{ .y = 32, .width = 64, .height = 16 }, "abc", 0, 2),
    };
    render(&buffer, scale, &commands, &decorations);
    for (0..8) |column| {
        const underlined: CellDecoration = .{ .underline = null };
        const faintly_underlined: CellDecoration = .{ .underline = blend(.black, .rgba(0xffffff80)) };
        for ([_]CellDecoration{ underlined, faintly_underlined, .strike }, 0..) |expected, row| {
            const cell = buffer.at(@intCast(column), @intCast(row));
            try testing.expectEqual(if (column < 3) expected else CellDecoration.none, cell.decoration);
            if (column < 3) try testing.expectEqual(zui.Color.white, cell.foreground);
        }
    }
}

test "what is drawn over decorated text takes its attribute away" {
    var buffer = try testBuffer(4, 2);
    defer buffer.deinit(testing.allocator);
    const row: zui.Rect = .{ .width = 32, .height = 16 };
    const decorations = [_]zui.TextDecoration{ .underline, .{ .line = .strike, .color = .transparent } };
    const commands = [_]TestCommand{
        decoratedText(row, "abcd", 0, 0),
        .{ .bounds = .{ .width = 8, .height = 16 }, .id = 0, .z = 0, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        decoratedText(.{ .x = 8, .width = 8, .height = 16 }, "x", 0, TestCommand.undecorated),
        decoratedText(.{ .x = 24, .width = 8, .height = 16 }, "y", 0, 1),
    };
    render(&buffer, scale, &commands, &decorations);
    for ([_]CellDecoration{ .none, .none, .{ .underline = null }, .none }, 0..) |expected, column| {
        try testing.expectEqual(expected, buffer.at(@intCast(column), 0).decoration);
    }
}

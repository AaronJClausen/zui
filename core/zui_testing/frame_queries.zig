const std = @import("std");
const zui = @import("zui");

/// The semantic node a frame lists for `id`, or `error.NotListed`.
pub fn nodeOf(frame: anytype, id: zui.Id) !zui.SemanticNode {
    for (frame.semantics()) |listed| {
        if (listed.id == id.hash) return listed;
    }
    return error.NotListed;
}

/// The first row of `frame` whose children in its flow are not placed one
/// after another in the order declared, from its right edge where it
/// places them right to left and from its left edge elsewhere, or null; a
/// wrapping row, and a child without width, are not judged.
///
/// ```zig
/// try std.testing.expectEqual(null, zui_testing.frame_queries.rowOutOfOrder(frame));
/// ```
pub fn rowOutOfOrder(frame: anytype) ?@TypeOf(frame.elementCount()) {
    const tolerance = 0.01;
    for (0..frame.elementCount()) |index| {
        const row: @TypeOf(frame.elementCount()) = @intCast(index);
        const flags = frame.flags[row];
        const row_layout = frame.layoutOf(row);
        if (flags.top_to_bottom or flags.wraps or row_layout.child_gap < 0) continue;
        const from_right = flags.mirrored != (row_layout.direction == .right_to_left);
        var children = frame.children(row);
        var previous: ?zui.Rect = null;
        while (children.next()) |child| {
            if (frame.flags[child].floating or frame.size[child][0] <= 0) continue;
            const placed = frame.inspect(child).rect;
            if (previous) |before| {
                const in_order = if (from_right) placed.x + placed.width <= before.x + tolerance else placed.x >= before.x + before.width - tolerance;
                if (!in_order) return row;
            }
            previous = placed;
        }
    }
    return null;
}

/// A table's cell that does not start and end where its column's title does.
pub const CellOffColumn = struct {
    /// Among the rows the frame declares, of which the first may be out of view.
    declared_row: usize,
    column: usize,
    title: zui.Rect,
    cell: zui.Rect,
};

/// The first cell of a `zui_widgets_data` table whose left or right edge is
/// not its column title's, or null; `error.NoRows` when `frame` declares no
/// row of `table`.
///
/// ```zig
/// try std.testing.expectEqual(null, try zui_testing.frame_queries.cellOffColumn(frame, .of("files")));
/// ```
pub fn cellOffColumn(frame: anytype, table: zui.Id) error{NoRows}!?CellOffColumn {
    const tolerance = 0.01;
    const header = frame.lookup(table.child("header").hash) orelse return error.NoRows;
    const rows = frame.lookup(table.child("rows").hash) orelse return error.NoRows;
    var row_count: usize = 0;
    var rows_and_spacers = frame.children(rows);
    while (rows_and_spacers.next()) |row| {
        var cells = frame.children(row);
        var titles = frame.children(header);
        var column: usize = 0;
        while (cells.next()) |cell_index| : (column += 1) {
            const title = frame.inspect(titles.next() orelse break).rect;
            const cell = frame.inspect(cell_index).rect;
            const is_off = @abs(cell.x - title.x) > tolerance or @abs(cell.x + cell.width - title.x - title.width) > tolerance;
            if (is_off) return .{ .declared_row = row_count, .column = column, .title = title, .cell = cell };
        }
        if (column > 0) row_count += 1;
    }
    return if (row_count == 0) error.NoRows else null;
}

/// A child whose rectangle reaches past the rounded outline of the element
/// it is placed in.
pub fn CornerCrossing(comptime Index: type) type {
    return struct { container: Index, child: Index };
}

/// The first child of `frame`, from element `start` on, whose rectangle
/// crosses the outline of a parent that pads every side by at least
/// `least_padding`, at a rounded corner, or null. The outline is the
/// parent's corner radius, clamped as emission clamps it, in its corner
/// shape: the radius it was drawn with, `frame.drawnCornerRadius`. A parent
/// that pads less, such as a track holding its fill or a segmented control
/// its thumb, means its children to meet its corners, and is not judged;
/// nor is a floating child, or one that leaves its parent's rectangle, as a
/// scrolled one does.
///
/// ```zig
/// try std.testing.expectEqual(null, zui_testing.frame_queries.childAcrossCorner(frame, 0, tokens.space(.xs)));
/// ```
pub fn childAcrossCorner(frame: anytype, start: @TypeOf(frame.elementCount()), least_padding: f32) ?CornerCrossing(@TypeOf(frame.elementCount())) {
    const Index = @TypeOf(frame.elementCount());
    for (start..frame.elementCount()) |index| {
        const container: Index = @intCast(index);
        const decoration = frame.decorationOf(container) orelse continue;
        const padding = frame.layoutOf(container).padding;
        if (@min(@min(padding.left, padding.right), @min(padding.top, padding.bottom)) < least_padding) continue;
        const bounds = frame.inspect(container).rect;
        const radii = frame.drawnCornerRadius(container);
        var children = frame.children(container);
        while (children.next()) |child| {
            if (frame.flags[child].floating) continue;
            const placed = frame.inspect(child).rect;
            if (placed.width <= 0 or placed.height <= 0 or !holds(bounds, placed)) continue;
            if (crossesCorners(bounds, radii, decoration.corner_shape, placed)) return .{ .container = container, .child = child };
        }
    }
    return null;
}

const corner_tolerance = 0.01;

fn holds(bounds: zui.Rect, placed: zui.Rect) bool {
    return placed.x >= bounds.x - corner_tolerance and placed.y >= bounds.y - corner_tolerance and
        placed.x + placed.width <= bounds.x + bounds.width + corner_tolerance and
        placed.y + placed.height <= bounds.y + bounds.height + corner_tolerance;
}

fn crossesCorners(bounds: zui.Rect, radii: zui.CornerRadius, shape: zui.CornerShape, placed: zui.Rect) bool {
    const left = placed.x - bounds.x;
    const top = placed.y - bounds.y;
    const right = bounds.x + bounds.width - (placed.x + placed.width);
    const bottom = bounds.y + bounds.height - (placed.y + placed.height);
    return outsideCorner(radii.top_left, shape, left, top) or outsideCorner(radii.top_right, shape, right, top) or
        outsideCorner(radii.bottom_left, shape, left, bottom) or outsideCorner(radii.bottom_right, shape, right, bottom);
}

fn outsideCorner(radius: f32, shape: zui.CornerShape, inset_across: f32, inset_down: f32) bool {
    const across = radius - inset_across;
    const down = radius - inset_down;
    if (across <= corner_tolerance or down <= corner_tolerance) return false;
    const reach = switch (shape) {
        .round => @sqrt(across * across + down * down),
        .continuous => @sqrt(@sqrt(across * across * across * across + down * down * down * down)),
        .chamfer => across + down,
    };
    return reach > radius + corner_tolerance;
}

/// The first text command whose content is exactly `content`.
pub fn textCommand(frame: anytype, content: []const u8) ?@TypeOf(frame.commands()[0]) {
    for (frame.commands()) |command| {
        if (command.payload == .text and std.mem.eql(u8, command.payload.text.content, content)) return command;
    }
    return null;
}

/// The color of the first rectangle drawn within a unit of `bounds` on every side.
pub fn rectangleColorAt(frame: anytype, bounds: zui.Rect) ?zui.Color {
    for (frame.commands()) |command| {
        const drawn = command.bounds;
        const covers = @abs(drawn.x - bounds.x) < 1 and @abs(drawn.y - bounds.y) < 1 and @abs(drawn.width - bounds.width) < 1 and @abs(drawn.height - bounds.height) < 1;
        if (command.payload == .rectangle and covers) return command.payload.rectangle.color;
    }
    return null;
}

/// How many rectangles the frame fills with exactly `color`; colors compare field by field, as `zui.Color.eql` does.
pub fn rectanglesOf(frame: anytype, color: zui.Color) usize {
    var count: usize = 0;
    for (frame.commands()) |command| {
        if (command.payload == .rectangle and command.payload.rectangle.color.eql(color)) count += 1;
    }
    return count;
}

/// Runs one frame with the driver's clock advanced by `seconds`, then restores the driver's frame interval.
pub fn waitFor(driver: anytype, app: anytype, comptime declare: anytype, seconds: f64) !*const @TypeOf(driver.ui.*).Frame {
    const interval = driver.frame_interval_ns;
    defer driver.frame_interval_ns = interval;
    driver.frame_interval_ns = @intFromFloat(seconds * std.time.ns_per_s);
    return driver.frame(app, declare, &.{});
}

/// A mouse pointer at `position`, stamped with the driver's current time.
pub fn mouse(driver: anytype, position: [2]f32) zui.Pointer {
    return .{ .id = .mouse, .kind = .mouse, .position = position, .at = driver.now };
}

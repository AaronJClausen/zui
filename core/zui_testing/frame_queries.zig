const std = @import("std");
const zui = @import("zui");

/// The semantic node a frame lists for `id`, or `error.NotListed`.
pub fn nodeOf(frame: anytype, id: zui.Id) !zui.SemanticNode {
    for (frame.semantics()) |listed| {
        if (listed.id == id.hash) return listed;
    }
    return error.NotListed;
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

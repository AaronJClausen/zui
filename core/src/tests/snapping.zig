const std = @import("std");
const zui = @import("../root.zig");

const testing = std.testing;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 32, .max_render_commands = 64 } });

const scales = [_]f32{ 1, 1.25, 1.5, 2 };
const offsets_per_step = 8;

const track_color: zui.Color = .black;
const thumb_color: zui.Color = .white;
const track_size: [2]f32 = .{ 44, 24 };
const thumb_side = 20;
const thumb_inset = (track_size[1] - thumb_side) / 2;

fn recordAt(scale: f32) zui.FrameRecord {
    return .{ .params = .{ .now = .zero, .viewport = .{ 800, 600 }, .scale = @splat(scale) } };
}

/// Each origin a fraction of a device pixel further on, until the last is
/// a whole pixel past the first.
fn originAt(scale: f32, offset: usize) [2]f32 {
    const fraction = @as(f32, @floatFromInt(offset)) / offsets_per_step / scale;
    return .{ 10.3 + fraction, 7.6 + fraction };
}

const PixelRect = struct {
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,

    fn of(rect: zui.Rect, scale: f32) PixelRect {
        return .{ .left = rect.x * scale, .top = rect.y * scale, .right = (rect.x + rect.width) * scale, .bottom = (rect.y + rect.height) * scale };
    }
};

fn rectangleColored(frame: anytype, color: zui.Color) !zui.Rect {
    for (frame.commands()) |command| if (command.payload == .rectangle and std.meta.eql(command.payload.rectangle.color, color)) return command.bounds;
    return error.CommandNotFound;
}

fn expectWholePixels(pixels: f32) !void {
    try testing.expectApproxEqAbs(@round(pixels), pixels, 1e-3);
}

const ThumbGaps = struct { start: f32, end: f32, top: f32, bottom: f32 };

fn declareToggle(ui: *Ui, origin: [2]f32, on: bool) void {
    ui.open(.{ .layout = .{ .padding = .{ .left = origin[0], .top = origin[1] } } });
    ui.open(.{ .layout = .{ .sizing = .{ .height = .fixed(32) }, .child_alignment = .{ .y = .center } } });
    ui.open(.{
        .layout = .{ .sizing = .{ .width = .fixed(track_size[0]), .height = .fixed(track_size[1]) } },
        .decoration = .{ .background = track_color, .corner_radius = .all(track_size[1] / 2) },
    });
    const travel = track_size[0] - 2 * thumb_inset - thumb_side;
    ui.box(.{
        .floating = .{ .attach_to = .parent, .anchor = .center_left, .attach_point = .center_left, .offset = .{ thumb_inset + if (on) travel else 0, 0 }, .z = 1, .capture = false },
        .layout = .{ .sizing = .{ .width = .fixed(thumb_side), .height = .fixed(thumb_side) } },
        .decoration = .{ .background = thumb_color, .corner_radius = .all(thumb_side / 2) },
    });
    ui.close();
    ui.close();
    ui.close();
}

fn thumbGaps(ui: *Ui, scale: f32, origin: [2]f32, on: bool) !ThumbGaps {
    ui.beginFrame(&recordAt(scale));
    declareToggle(ui, origin, on);
    const frame = ui.endFrame();
    defer ui.release(frame);
    const track = PixelRect.of(try rectangleColored(frame, track_color), scale);
    const thumb = PixelRect.of(try rectangleColored(frame, thumb_color), scale);
    try testing.expectApproxEqAbs(@round(thumb_side * scale), thumb.right - thumb.left, 1e-3);
    try testing.expectApproxEqAbs(@round(thumb_side * scale), thumb.bottom - thumb.top, 1e-3);
    return .{ .start = thumb.left - track.left, .end = track.right - thumb.right, .top = thumb.top - track.top, .bottom = track.bottom - thumb.bottom };
}

test "a toggle's thumb sits as far from the track's start when off as from its end when on, wherever it lands" {
    var ui: Ui = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    for (scales) |scale| {
        const first = try thumbGaps(&ui, scale, originAt(scale, 0), false);
        for (0..offsets_per_step + 1) |offset| {
            const origin = originAt(scale, offset);
            const off = try thumbGaps(&ui, scale, origin, false);
            const on = try thumbGaps(&ui, scale, origin, true);
            try expectWholePixels(off.start);
            try testing.expectApproxEqAbs(off.start, on.end, 1e-3);
            try testing.expectApproxEqAbs(first.start, off.start, 1e-3);
            try testing.expectApproxEqAbs(off.top, on.top, 1e-3);
            try testing.expectApproxEqAbs(first.top, off.top, 1e-3);
            const leftover = @round(track_size[1] * scale) - @round(thumb_side * scale);
            const centring_error: f32 = if (@mod(leftover, 2) == 0) 0 else 1;
            try testing.expectApproxEqAbs(centring_error, @abs(off.top - off.bottom), 1e-3);
        }
    }
}

fn separatorThickness(ui: *Ui, scale: f32, origin: [2]f32, width: f32, direction: zui.Direction) !f32 {
    ui.beginFrame(&recordAt(scale));
    ui.open(.{ .layout = .{ .padding = .{ .left = origin[0], .top = origin[1] } } });
    ui.open(.{ .layout = .{ .direction = direction, .sizing = .{ .width = .fixed(120.3), .height = .fixed(60.7) }, .padding = .all(3.3) } });
    ui.box(.{
        .layout = .{ .sizing = if (direction == .top_to_bottom) .{ .width = .grow, .height = .fixed(width) } else .{ .width = .fixed(width), .height = .grow } },
        .decoration = .{ .background = track_color },
    });
    ui.close();
    ui.close();
    const frame = ui.endFrame();
    defer ui.release(frame);
    const separator = PixelRect.of(try rectangleColored(frame, track_color), scale);
    return if (direction == .top_to_bottom) separator.bottom - separator.top else separator.right - separator.left;
}

test "a separator is the same whole number of pixels thick wherever it lands" {
    var ui: Ui = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    for (scales) |scale| for ([_]f32{ 1, 1.5, 2.25 }) |width| for ([_]zui.Direction{ .top_to_bottom, .left_to_right }) |direction| {
        for (0..offsets_per_step + 1) |offset| {
            const thickness = try separatorThickness(&ui, scale, originAt(scale, offset), width, direction);
            try testing.expectApproxEqAbs(@round(width * scale), thickness, 1e-3);
        }
    };
}

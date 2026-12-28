const std = @import("std");
const zui = @import("../root.zig");
const support = @import("support.zig");

const testing = std.testing;

const Ui = zui.Context(.{ .limits = .{ .max_elements = 32, .max_render_commands = 64 } });

const scales = [_]f32{ 1, 1.25, 1.5, 2 };
const offsets_per_step = 8;

const track_color: zui.Color = .black;
const thumb_color: zui.Color = .white;
const track_size: [2]f32 = .{ 44, 24 };
const thumb_side = 20;
const thumb_inset = (track_size[1] - thumb_side) / 2;

const terminal_cell: [2]f32 = .{ 8, 16 };
const terminal_scale: [2]f32 = .{ 1 / terminal_cell[0], 1 / terminal_cell[1] };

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

/// Declares a frame at `scale` whose content begins at `origin`.
fn beginAt(ui: *support.Ui, scale: [2]f32, origin: [2]f32) void {
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 800, 600 }, .scale = scale } });
    ui.open(.{ .layout = .{ .direction = .top_to_bottom, .padding = .{ .left = origin[0], .top = origin[1] } } });
}

fn endAt(ui: *support.Ui) !*const support.Ui.Frame {
    ui.close();
    const frame = ui.endFrame();
    ui.release(frame);
    try frame.diagnostics.check();
    return frame;
}

fn pixelsOf(frame: *const support.Ui.Frame, id: zui.Id, scale: f32) !PixelRect {
    const pixels: PixelRect = .of(frame.rectOf(id) orelse return error.ElementNotFound, scale);
    inline for (@typeInfo(PixelRect).@"struct".fields) |side| try expectWholePixels(@field(pixels, side.name));
    return pixels;
}

fn expectPixels(expected: f32, actual: f32) !void {
    try testing.expectApproxEqAbs(expected, actual, 1e-3);
}

test "content centered in a box leaves the odd pixel after it, on the left in a mirrored row, wherever it lands" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for (scales) |scale| for ([_]zui.Direction{ .left_to_right, .right_to_left, .top_to_bottom }) |direction| for ([_]f32{ 9, 10, 10.4 }) |side| {
        for (0..offsets_per_step + 1) |offset| {
            beginAt(ui, @splat(scale), originAt(scale, offset));
            ui.open(.{ .id = .of("box"), .layout = .{ .direction = direction, .sizing = support.fixedSizing(41, 24), .child_alignment = .{ .x = .center, .y = .center } } });
            ui.box(.{ .id = .of("content"), .layout = support.fixedLayout(side, side) });
            ui.close();
            const frame = try endAt(ui);
            const box = try pixelsOf(frame, .of("box"), scale);
            const content = try pixelsOf(frame, .of("content"), scale);
            const across_free = @round(41 * scale) - @round(side * scale);
            const down_free = @round(24 * scale) - @round(side * scale);
            const left = if (direction == .right_to_left) @ceil(across_free / 2) else @floor(across_free / 2);
            try expectPixels(left, content.left - box.left);
            try expectPixels(across_free - left, box.right - content.right);
            try expectPixels(@floor(down_free / 2), content.top - box.top);
            try expectPixels(@ceil(down_free / 2), box.bottom - content.bottom);
        }
    };
}

test "content that fills its box has equal insets, and children that share a row equal gaps, wherever they land" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const inset = 5.3;
    const gap = 2.7;
    for (scales) |scale| for (0..offsets_per_step + 1) |offset| {
        beginAt(ui, @splat(scale), originAt(scale, offset));
        ui.open(.{ .id = .of("box"), .layout = .{ .sizing = support.fixedSizing(101.7, 30.4), .padding = .all(inset), .child_gap = gap } });
        for (0..5) |index| ui.box(.{ .id = .indexed("part", index), .layout = .{ .sizing = .grow_both } });
        ui.close();
        const frame = try endAt(ui);
        const box = try pixelsOf(frame, .of("box"), scale);
        const inset_pixels = @round(inset * scale);
        var end = box.left + inset_pixels - @round(gap * scale);
        for (0..5) |index| {
            const part = try pixelsOf(frame, .indexed("part", index), scale);
            try expectPixels(@round(gap * scale), part.left - end);
            try expectPixels(inset_pixels, part.top - box.top);
            try expectPixels(inset_pixels, box.bottom - part.bottom);
            end = part.right;
        }
        try expectPixels(inset_pixels, box.right - end);
    };
}

test "neighbors that touch meet exactly and fill their row, however its space is shared" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const rows = [_][4]zui.Sizing{
        .{ .grow, .grow, .grow, .grow },
        .{ .growWeighted(1), .growWeighted(2), .growWeighted(0.7), .fixed(13.3) },
        .{ .percent(0.21), .percent(0.33), .percent(0.17), .percent(0.29) },
        .{ .percent(0.21), .grow, .fixed(7.9), .growWeighted(3) },
    };
    for (scales) |scale| for (0..offsets_per_step + 1) |offset| {
        beginAt(ui, @splat(scale), originAt(scale, offset));
        for (rows, 0..) |widths, row| {
            ui.open(.{ .id = .indexed("row", row), .layout = .{ .sizing = support.fixedSizing(151.3, 9.7) } });
            for (widths, 0..) |width, column| ui.box(.{ .id = .indexed("cell", row * 4 + column), .layout = .{ .sizing = .{ .width = width, .height = .grow } } });
            ui.close();
        }
        const frame = try endAt(ui);
        var bottom = (try pixelsOf(frame, .indexed("row", 0), scale)).top;
        for (0..rows.len) |row| {
            const bounds = try pixelsOf(frame, .indexed("row", row), scale);
            try expectPixels(bottom, bounds.top);
            bottom = bounds.bottom;
            var end = bounds.left;
            for (0..4) |column| {
                const cell = try pixelsOf(frame, .indexed("cell", row * 4 + column), scale);
                try expectPixels(end, cell.left);
                end = cell.right;
            }
            try expectPixels(bounds.right, end);
        }
    };
}

test "rows scrolled by any part of a pixel keep their height and the gaps between them" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const row_height = 21.4;
    const gap = 2.6;
    const list: zui.Id = .of("list");
    for (scales) |scale| {
        var previous_top: f32 = std.math.inf(f32);
        var first_top: f32 = undefined;
        for (0..200) |step| {
            beginAt(ui, @splat(scale), originAt(scale, 3));
            ui.setScrollOffset(list, .{ 0, @as(f32, @floatFromInt(step)) * 0.13 });
            ui.open(.{ .id = list, .scroll = .{ .vertical = true }, .layout = .{ .direction = .top_to_bottom, .sizing = support.fixedSizing(90, 80), .child_gap = gap } });
            for (0..12) |row| ui.box(.{ .id = .indexed("row", row), .layout = support.fixedLayout(90, row_height) });
            ui.close();
            const frame = try endAt(ui);
            var bottom: ?f32 = null;
            for (0..12) |row| {
                const pixels = try pixelsOf(frame, .indexed("row", row), scale);
                try expectPixels(@round(row_height * scale), pixels.bottom - pixels.top);
                if (bottom) |end| try expectPixels(@round(gap * scale), pixels.top - end);
                bottom = pixels.bottom;
            }
            const top = (try pixelsOf(frame, .indexed("row", 0), scale)).top;
            try testing.expect(top <= previous_top + 1e-3);
            if (step == 0) first_top = top;
            previous_top = top;
        }
        try expectPixels(@round(199 * 0.13 * scale), first_top - previous_top);
    }
}

test "boxes that share a width in different rows are drawn at one width and end on one edge" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const content_widths = [_]f32{ 30.3, 41.7, 12.2 };
    for (scales) |scale| for (0..offsets_per_step + 1) |offset| {
        beginAt(ui, @splat(scale), originAt(scale, offset));
        for (content_widths, 0..) |width, row| {
            ui.open(.{ .layout = .{ .padding = .{ .left = 3.3, .top = 1.3 }, .child_gap = 4.6 } });
            ui.open(.{ .id = .indexed("label", row) });
            ui.shareWidth(.of("label column"), .shared);
            ui.box(.{ .layout = support.fixedLayout(width, 10.7) });
            ui.close();
            ui.box(.{ .id = .indexed("field", row), .layout = support.fixedLayout(20.4, 10.7) });
            ui.close();
        }
        const frame = try endAt(ui);
        const first_label = try pixelsOf(frame, .indexed("label", 0), scale);
        const first_field = try pixelsOf(frame, .indexed("field", 0), scale);
        try expectPixels(@round(41.7 * scale), first_label.right - first_label.left);
        for (1..content_widths.len) |row| {
            const label = try pixelsOf(frame, .indexed("label", row), scale);
            const field = try pixelsOf(frame, .indexed("field", row), scale);
            try testing.expectEqual(first_label.left, label.left);
            try testing.expectEqual(first_label.right, label.right);
            try testing.expectEqual(first_field.left, field.left);
            try testing.expectEqual(first_field.right, field.right);
        }
    };
}

test "content centered in a centered group leaves one odd pixel in all" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for ([_]f32{ 1.25, 1.5 }) |scale| for ([_]f32{ 9, 10, 11 }) |content_side| for ([_]f32{ 17, 18, 19 }) |group_side| {
        beginAt(ui, @splat(scale), .{ 0, 0 });
        ui.open(.{ .id = .of("box"), .layout = .{ .sizing = support.fixedSizing(41, 41), .child_alignment = .{ .x = .center, .y = .center } } });
        ui.open(.{ .layout = .{ .sizing = support.fixedSizing(group_side, group_side), .child_alignment = .{ .x = .center, .y = .center } } });
        ui.box(.{ .id = .of("content"), .layout = support.fixedLayout(content_side, content_side) });
        ui.close();
        ui.close();
        const frame = try endAt(ui);
        const box = try pixelsOf(frame, .of("box"), scale);
        const content = try pixelsOf(frame, .of("content"), scale);
        const free = @round(41 * scale) - @round(content_side * scale);
        try expectPixels(@floor(free / 2), content.left - box.left);
        try expectPixels(@floor(free / 2), content.top - box.top);
    };
}

const LabelLength = enum { a_little_longer, much_longer };

fn overflowingText(ui: *support.Ui, id: zui.Id, wrapped: bool, length: LabelLength) void {
    const style: support.Ui.TextStyle = .{ .size = if (length == .much_longer) 31.4 else 21.4, .line_height = if (length == .much_longer) 31.4 else 21.4, .wrap = .none };
    ui.open(.{ .id = id });
    if (wrapped) ui.open(.{});
    ui.text("Tug", style);
    if (wrapped) ui.close();
    ui.close();
}

test "a lone label longer than the box that centers it reaches as far past both its ends, the odd pixel after it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for (scales) |scale| for (std.enums.values(zui.Direction)) |direction| for (std.enums.values(LabelLength)) |length| for ([_]bool{ false, true }) |wrapped| {
        for (0..offsets_per_step + 1) |offset| {
            errdefer std.debug.print("at {d}, {t}, {t}, wrapped: {}, offset {d}\n", .{ scale, direction, length, wrapped, offset });
            beginAt(ui, @splat(scale), originAt(scale, offset));
            ui.open(.{ .id = .of("box"), .layout = .{ .direction = direction, .sizing = support.fixedSizing(26, 19), .padding = .all(1), .child_alignment = .{ .x = .center, .y = .center } } });
            overflowingText(ui, .of("label"), wrapped, length);
            ui.close();
            const frame = try endAt(ui);
            const box = try pixelsOf(frame, .of("box"), scale);
            const label = try pixelsOf(frame, .of("label"), scale);
            const free_across = @round((box.right - box.left) - (label.right - label.left));
            const free_down = @round((box.bottom - box.top) - (label.bottom - label.top));
            try testing.expect(free_across < 0 and free_down < 0);
            const left = if (direction == .right_to_left) @ceil(free_across / 2) else @floor(free_across / 2);
            try expectPixels(left, label.left - box.left);
            try expectPixels(free_across - left, box.right - label.right);
            try expectPixels(@floor(free_down / 2), label.top - box.top);
            try expectPixels(@ceil(free_down / 2), box.bottom - label.bottom);
        }
    };
}

test "an overflowing label in a centered group leaves one odd pixel in all" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for ([_]f32{ 1.25, 1.5 }) |scale| for ([_]f32{ 13, 14, 15 }) |group_side| for (std.enums.values(LabelLength)) |length| {
        beginAt(ui, @splat(scale), .{ 0, 0 });
        ui.open(.{ .id = .of("box"), .layout = .{ .sizing = support.fixedSizing(41, 41), .child_alignment = .{ .x = .center, .y = .center } } });
        ui.open(.{ .layout = .{ .sizing = support.fixedSizing(group_side, group_side), .child_alignment = .{ .x = .center, .y = .center } } });
        overflowingText(ui, .of("label"), false, length);
        ui.close();
        ui.close();
        const frame = try endAt(ui);
        const box = try pixelsOf(frame, .of("box"), scale);
        const label = try pixelsOf(frame, .of("label"), scale);
        const free_across = @round((box.right - box.left) - (label.right - label.left));
        const free_down = @round((box.bottom - box.top) - (label.bottom - label.top));
        try expectPixels(@floor(free_across / 2), label.left - box.left);
        try expectPixels(@floor(free_down / 2), label.top - box.top);
    };
}

test "what is longer than its space starts where the space does unless it is a lone label the box centers and shows whole" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const Content = enum { box_beside_a_label, box, drawn_label, start_aligned, clipped, scrolled };
    for (scales) |scale| for (std.enums.values(Content)) |content| {
        errdefer std.debug.print("at {d}, {t}\n", .{ scale, content });
        beginAt(ui, @splat(scale), .{ 0, 0 });
        ui.open(.{
            .id = .of("box"),
            .clip = if (content == .clipped) .both else .none,
            .scroll = if (content == .scrolled) .{ .horizontal = true, .vertical = true } else null,
            .layout = .{ .sizing = support.fixedSizing(20, 10), .child_alignment = if (content == .start_aligned) .{} else .{ .x = .center, .y = .center } },
        });
        switch (content) {
            .box => ui.box(.{ .id = .of("content"), .layout = support.fixedLayout(40, 30) }),
            .drawn_label => {
                ui.open(.{ .id = .of("content"), .decoration = .{ .background = .black } });
                ui.text("Tug", .{ .size = 30, .wrap = .none });
                ui.close();
            },
            else => overflowingText(ui, .of("content"), false, .much_longer),
        }
        if (content == .box_beside_a_label) ui.box(.{ .layout = support.fixedLayout(4, 4) });
        ui.close();
        const frame = try endAt(ui);
        const box = try pixelsOf(frame, .of("box"), scale);
        const placed = try pixelsOf(frame, .of("content"), scale);
        try expectPixels(box.left, placed.left);
        try expectPixels(box.top, placed.top);
    };
}

test "a wrapping row's gap is whole columns between its children and whole rows between its lines" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const Case = struct { gap: f32, columns: f32, rows: f32 };
    for ([_]Case{ .{ .gap = 5, .columns = 1, .rows = 0 }, .{ .gap = 8, .columns = 1, .rows = 1 }, .{ .gap = 21, .columns = 3, .rows = 1 } }) |case| {
        beginAt(ui, terminal_scale, .{ 0, 0 });
        ui.open(.{ .id = .of("row"), .layout = .{ .sizing = .{ .width = .fixed(7 * terminal_cell[0]) }, .child_gap = case.gap } });
        ui.wrapChildren();
        for ([_]zui.Id{ .of("first"), .of("beside"), .of("below") }) |id| ui.box(.{ .id = id, .layout = support.fixedLayout(2 * terminal_cell[0], terminal_cell[1]) });
        ui.close();
        const frame = try endAt(ui);
        try support.expectRect(frame, .of("beside"), (2 + case.columns) * terminal_cell[0], 0, 2 * terminal_cell[0], terminal_cell[1]);
        try support.expectRect(frame, .of("below"), 0, (1 + case.rows) * terminal_cell[1], 2 * terminal_cell[0], terminal_cell[1]);
        try support.expectRect(frame, .of("row"), 0, 0, 7 * terminal_cell[0], (2 + case.rows) * terminal_cell[1]);
    }
}

test "a fraction that rounding a share or a place would hide is rounded as any other, at a whole scale" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const Case = struct { row_width: f32, padding_right: f32, child: zui.Sizing, child_count: u32 = 1, alignment: zui.Alignment = .start, last_child: [2]f32 };
    for ([_]Case{
        .{ .row_width = 100, .padding_right = 1.5, .child = .percent(0.9), .last_child = .{ 0, 88 } },
        .{ .row_width = 100, .padding_right = 1.5, .child = .grow_equal, .child_count = 2, .last_child = .{ 49, 98 } },
        .{ .row_width = 100, .padding_right = 1.5, .child = .grow, .child_count = 2, .last_child = .{ 49, 98 } },
        .{ .row_width = 101, .padding_right = 1.25, .child = .fixed(10), .alignment = .end, .last_child = .{ 90, 100 } },
    }) |case| for ([_]f32{ 1, 2 }) |scale| {
        beginAt(ui, @splat(scale), .{ 0, 0 });
        ui.open(.{ .layout = .{
            .sizing = support.fixedSizing(case.row_width / scale, 20),
            .padding = .{ .right = case.padding_right / scale },
            .child_alignment = .{ .x = case.alignment },
        } });
        var child = case.child;
        if (child.rule == .fixed) child = .fixed(child.amount / scale);
        for (0..case.child_count) |index| ui.box(.{ .id = .indexed("child", index), .layout = .{ .sizing = .{ .width = child, .height = .grow } } });
        ui.close();
        const last_child = try pixelsOf(try endAt(ui), .indexed("child", case.child_count - 1), scale);
        try expectPixels(case.last_child[0], last_child.left);
        try expectPixels(case.last_child[1], last_child.right);
    };
}

test "each axis rounds to its own cells at a terminal's scale" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    beginAt(ui, terminal_scale, .{ 9, 9 });
    ui.open(.{ .id = .of("row"), .layout = .{ .sizing = support.fixedSizing(100, 50), .padding = .all(8), .child_gap = 8, .child_alignment = .{ .y = .center } } });
    ui.box(.{ .id = .of("first"), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(16) } } });
    ui.box(.{ .id = .of("second"), .layout = .{ .sizing = .{ .width = .grow, .height = .fixed(16) } } });
    ui.close();
    const frame = try endAt(ui);
    try support.expectRect(frame, .of("row"), 8, 16, 104, 48);
    try support.expectRect(frame, .of("first"), 16, 32, 40, 16);
    try support.expectRect(frame, .of("second"), 64, 32, 40, 16);
}

fn expectTextInRow(frame: anytype, content: []const u8, row: f32) !void {
    for (frame.commands()) |command| switch (command.payload) {
        .text => |text| if (std.mem.eql(u8, text.content, content)) {
            try testing.expectEqual(row, command.bounds.y / terminal_cell[1]);
            return;
        },
        else => {},
    };
    return error.TextNotDrawn;
}

test "texts declared one row and a row and a half tall share the row a line above or below them leaves free" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const Case = struct { rows: f32, line: zui.Edges, row: f32 };
    for ([_]Case{
        .{ .rows = 2, .line = .{ .top = 1 }, .row = 1 },
        .{ .rows = 2, .line = .{ .bottom = 1 }, .row = 0 },
        .{ .rows = 2, .line = .zero, .row = 0 },
        .{ .rows = 3, .line = .{ .top = 1 }, .row = 1 },
        .{ .rows = 3, .line = .{ .bottom = 1 }, .row = 1 },
        .{ .rows = 3, .line = .all(1), .row = 1 },
    }) |case| for ([_]bool{ false, true }) |is_button_drawn| {
        beginAt(ui, terminal_scale, .{ 0, 0 });
        ui.open(.{
            .decoration = .{ .border = .{ .color = .white, .widths = case.line } },
            .layout = .{ .sizing = support.fixedSizing(400, case.rows * terminal_cell[1]), .child_alignment = .{ .y = .center } },
        });
        ui.text("one row", .{ .line_height = 16 });
        ui.open(.{ .decoration = if (is_button_drawn) .{ .background = .black } else null, .layout = .{ .child_alignment = .{ .y = .center } } });
        ui.text("row and a half", .{ .line_height = 24 });
        ui.text("beside", .{ .line_height = 16 });
        ui.close();
        ui.close();
        const frame = try endAt(ui);
        for ([_][]const u8{ "one row", "row and a half", "beside" }) |content| try expectTextInRow(frame, content, case.row);
    };
}

test "each line of text takes one row among cells, and its declared height on a grid of pixels" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    const caption_line = 16;
    const label_line = 20;
    const body_code_and_numeric_line = 24;
    const headline_line = 32;
    for ([_][2]f32{ .{ 1, 1 }, terminal_scale }) |scale| for ([_]f32{ caption_line, label_line, body_code_and_numeric_line, headline_line }) |line_height| {
        beginAt(ui, scale, .{ 0, 0 });
        ui.open(.{ .id = .of("paragraph"), .layout = .{ .direction = .top_to_bottom } });
        ui.text("above\nbelow", .{ .line_height = line_height });
        ui.close();
        const frame = try endAt(ui);
        const drawn_height = if (scale[1] == 1) line_height else terminal_cell[1];
        try testing.expectEqual(2 * drawn_height, frame.rectOf(.of("paragraph")).?.height);
        try expectTextInRow(frame, "below", drawn_height / terminal_cell[1]);
    };
}

test "a column among cells keeps a row of its padding for each border line, and a text a row for each of its lines" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for ([_]zui.Edges{ .all(6), .all(16) }) |padding| {
        const shared_layout: zui.Layout = .{ .direction = .top_to_bottom, .padding = padding };
        beginAt(ui, terminal_scale, .{ 0, 0 });
        for ([_]zui.Id{ .of("first"), .of("second") }) |id| {
            ui.open(.{ .id = id, .decoration = .{ .border = .{ .color = .white, .widths = .all(1) } }, .layout = shared_layout });
            ui.text("above\nbelow", .{ .line_height = 10 });
            ui.close();
        }
        const frame = try endAt(ui);
        try expectTextInRow(frame, "above", 1);
        try expectTextInRow(frame, "below", 2);
        for ([_]zui.Id{ .of("first"), .of("second") }) |id| try testing.expectEqual(4 * terminal_cell[1], frame.rectOf(id).?.height);
    }
}

/// Lengths that are whole on their own, and sum to boxes off the pixels.
fn declareHalvesFoundOnlyInPlacing(ui: *support.Ui) void {
    ui.open(.{ .layout = .{ .sizing = support.fixedSizing(101, 60), .padding = .all(4), .child_gap = 2 } });
    for (0..2) |index| {
        ui.open(.{ .id = .indexed("half", index), .layout = .{ .sizing = .grow_both, .direction = .top_to_bottom } });
        ui.text("a text too long for its half", .{ .wrap = .ellipsis });
        ui.text("a text of two or three lines", .{ .wrap = .words });
        ui.close();
    }
    ui.close();
}

test "a frame is laid out alike whether or not the frame before it had a length off the pixels" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    var after_whole: [4096]u8 = undefined;
    var after_fractions: [4096]u8 = undefined;
    var snapshots: [2][]const u8 = undefined;
    var text_bytes_used: [2]u32 = undefined;
    for ([_]f32{ 20, 20.5 }, [_][]u8{ &after_whole, &after_fractions }, 0..) |side, buffer, index| {
        beginAt(ui, .{ 1, 1 }, .{ 0, 0 });
        ui.box(.{ .layout = support.fixedLayout(side, side) });
        _ = try endAt(ui);
        beginAt(ui, .{ 1, 1 }, .{ 0, 0 });
        declareHalvesFoundOnlyInPlacing(ui);
        const frame = try endAt(ui);
        snapshots[index] = try support.snapshot(frame, buffer);
        text_bytes_used[index] = frame.text_bytes_used;
        const first = frame.rectOf(.indexed("half", 0)).?;
        const second = frame.rectOf(.indexed("half", 1)).?;
        try expectPixels(91, first.width + second.width);
        try expectPixels(@round(first.width), first.width);
    }
    try testing.expectEqualStrings(snapshots[0], snapshots[1]);
    try testing.expectEqual(text_bytes_used[0], text_bytes_used[1]);
}

test "whole lengths at a whole scale stay where they were declared" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for ([_]f32{ 1, 2, 3 }) |scale| {
        beginAt(ui, @splat(scale), .{ 7, 9 });
        ui.open(.{ .id = .of("box"), .layout = .{ .sizing = support.fixedSizing(40, 30), .padding = .all(5), .child_gap = 4, .child_alignment = .{ .y = .center } } });
        ui.box(.{ .id = .of("fixed"), .layout = support.fixedLayout(6, 8) });
        ui.box(.{ .id = .of("rest"), .layout = .{ .sizing = .grow_both } });
        ui.close();
        const frame = try endAt(ui);
        try support.expectRect(frame, .of("box"), 7, 9, 40, 30);
        try support.expectRect(frame, .of("fixed"), 12, 20, 6, 8);
        try support.expectRect(frame, .of("rest"), 22, 14, 20, 20);
    }
}

test "a child a pixel wider than its column starts where the column does, and its content is centered in it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for ([_]f32{ 1.25, 1.5 }) |scale| {
        const pixel = 1 / scale;
        beginAt(ui, @splat(scale), .{ 0, 0 });
        ui.open(.{ .id = .of("column"), .layout = .{ .direction = .top_to_bottom, .sizing = support.fixedSizing(10 * pixel, 30 * pixel), .padding = .{ .left = pixel }, .child_alignment = .{ .x = .center } } });
        ui.open(.{ .layout = .{ .sizing = support.fixedSizing(10 * pixel, 10 * pixel), .child_alignment = .{ .x = .center } } });
        ui.box(.{ .id = .of("content"), .layout = support.fixedLayout(7 * pixel, 7 * pixel) });
        ui.close();
        ui.close();
        const frame = try endAt(ui);
        const column = try pixelsOf(frame, .of("column"), scale);
        const content = try pixelsOf(frame, .of("content"), scale);
        try expectPixels(1 + @floor((10.0 - 7.0) / 2.0), content.left - column.left);
    }
}

test "elements that share a static style are placed as ones with that layout of their own" {
    const shared_style = zui.static(zui.Style{ .layout = .{
        .sizing = .{ .width = .fixed(13.3), .height = .growWeighted(1.3) },
        .padding = .{ .left = 1.7, .right = 2.2, .top = 0.7, .bottom = 1.2 },
        .child_gap = 1.3,
    } });
    const ids = [_]zui.Id{ .of("first"), .of("second"), .of("own"), .of("third") };
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = &harness.ui;
    for (scales) |scale| {
        var placed: [2][ids.len]PixelRect = undefined;
        for (&placed, [_]bool{ true, false }) |*rects, shares| {
            beginAt(ui, @splat(scale), .{ 0.3, 0.6 });
            ui.open(.{ .layout = .{ .direction = .top_to_bottom, .sizing = support.fixedSizing(90.7, 80.3), .child_gap = 0.9 } });
            for (ids) |id| {
                if (shares and !std.meta.eql(id, ids[2])) ui.open(.{ .id = id, .style = shared_style }) else ui.open(.{ .id = id, .layout = shared_style.value.layout });
                ui.text("ab", .{});
                ui.close();
            }
            ui.close();
            const frame = try endAt(ui);
            for (rects, ids) |*rect, id| rect.* = try pixelsOf(frame, id, scale);
        }
        try testing.expectEqualDeep(placed[1], placed[0]);
    }
}

const PaddedTextCase = struct {
    const contents = [_][]const u8{ "Pilot boards at the outer buoy", "7 kn", "Tug", "Berth 4" };
    const TextPadding = enum { inside, around };
    const shared_style = zui.static(zui.Style{ .layout = .{ .padding = .{ .top = 1.3 } }, .decoration = .{ .background = .black } });

    style: support.Ui.TextStyle,
    padding: zui.Edges,
    column_width: f32,
    direction: zui.Direction,
    alignment: zui.Alignment2,
    mirrored: zui.Mirrored,

    fn declare(case: PaddedTextCase, ui: *support.Ui, padded: TextPadding) void {
        ui.open(.{ .layout = .{
            .direction = case.direction,
            .mirrored = case.mirrored,
            .sizing = support.fixedSizing(case.column_width, 90.6),
            .padding = .all(2.3),
            .child_gap = 3.4,
            .child_alignment = case.alignment,
        } });
        defer ui.close();
        for (contents) |content| switch (padded) {
            .inside => ui.paddedText(content, case.style, case.padding),
            .around => {
                ui.open(.{ .layout = .{ .padding = case.padding } });
                ui.text(content, case.style);
                ui.close();
            },
        };
        ui.box(.{ .style = shared_style });
    }

    fn expectDrawnAlike(case: PaddedTextCase, ui: *support.Ui, scale: [2]f32) !void {
        errdefer std.debug.print("{any} at {any}\n", .{ case, scale });
        var frames: [2]*const support.Ui.Frame = undefined;
        for (&frames, [_]TextPadding{ .around, .inside }) |*frame, padded| {
            beginAt(ui, scale, .{ 10.3, 7.6 });
            case.declare(ui, padded);
            ui.close();
            frame.* = ui.endFrame();
        }
        defer for (frames) |frame| ui.release(frame);
        const around, const inside = frames;
        try testing.expectEqual(around.elementCount() - PaddedTextCase.contents.len, inside.elementCount());
        try testing.expectEqual(null, inside.sweep());
        try testing.expectEqual(around.commands().len, inside.commands().len);
        for (around.commands(), inside.commands()) |expected, drawn| {
            try testing.expectEqual(expected.bounds, drawn.bounds);
            if (expected.payload == .text) try testing.expectEqualStrings(expected.payload.text.content, drawn.payload.text.content);
        }
    }
};

test "a padded text draws its lines where a text in an element with that padding draws them" {
    var text_contract: support.FixedMetricsText = .{};
    var ui: support.Ui = try .init(testing.allocator, testing.io, &text_contract);
    defer ui.deinit(testing.allocator);
    const paddings = [_]zui.Edges{ .{ .left = 1.6, .bottom = 0.8 }, .{ .right = 0.5, .top = 0.5 }, .{ .left = 0.5, .right = 0.5, .top = 1.5, .bottom = 1.5 }, .{ .left = 3, .right = 7, .top = 2, .bottom = 1 } };
    for ([_][2]f32{ .{ 1, 1 }, .{ 1.25, 1.25 }, .{ 1.5, 1.5 }, .{ 2, 2 }, terminal_scale }) |scale| for (paddings) |padding| {
        for ([_]f32{ 420.5, 131 }) |column_width| for ([_]zui.TextWrap{ .words, .ellipsis }) |wrap| {
            for (std.enums.values(zui.Alignment)) |alignment| for (std.enums.values(zui.Mirrored)) |mirrored| for ([_]zui.Direction{ .left_to_right, .top_to_bottom }) |direction| {
                const case: PaddedTextCase = .{
                    .style = .{ .size = 13, .line_height = 17.4, .wrap = wrap, .alignment = alignment },
                    .padding = padding,
                    .column_width = column_width,
                    .direction = direction,
                    .alignment = .{ .x = alignment, .y = alignment },
                    .mirrored = mirrored,
                };
                try case.expectDrawnAlike(&ui, scale);
            };
        };
    };
}

test "a text padded by nothing is a text, and the padding of one is in what the frame says of it" {
    var harness: support.Harness = .{};
    try harness.init();
    defer harness.deinit();
    const ui = harness.begin();
    ui.paddedText("Berth", .{ .size = 10 }, .{});
    ui.paddedText("Berth", .{ .size = 10, .decoration = .underline }, .{ .left = 3, .right = 4, .top = 2, .bottom = 1 });
    const frame = try harness.end();
    try testing.expectEqual(3, frame.elementCount());
    const plain = frame.inspect(1);
    const padded = frame.inspect(2);
    try testing.expectEqual(zui.Edges.zero, plain.layout.padding);
    try testing.expectEqual(zui.Edges{ .left = 3, .right = 4, .top = 2, .bottom = 1 }, padded.layout.padding);
    try testing.expectEqual(plain.rect.width + 7, padded.rect.width);
    try testing.expectEqual(plain.rect.height + 3, padded.rect.height);
    try testing.expectEqual(plain.min_size[0] + 7, padded.min_size[0]);
    try testing.expectEqualStrings("Berth", padded.content.text.bytes);
    try testing.expectEqual(.underline, padded.content.text.style.decoration.line);
}

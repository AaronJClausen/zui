const std = @import("std");
const zui = @import("zui");

pub const capacity = 256;

pub const Kept = struct {
    kept: usize,
    dropped: usize,

    pub fn of(offered: usize) Kept {
        const kept = @min(offered, capacity);
        return .{ .kept = kept, .dropped = offered - kept };
    }
};

/// A chrome region in a surface's own coordinates, whose type is `Coordinate`.
pub fn Region(comptime Coordinate: type) type {
    return struct {
        left: Coordinate,
        top: Coordinate,
        right: Coordinate,
        bottom: Coordinate,
        kind: zui.ChromeKind,

        fn contains(self: @This(), point: [2]Coordinate) bool {
            return point[0] >= self.left and point[0] < self.right and point[1] >= self.top and point[1] < self.bottom;
        }
    };
}

/// The kind of the last region holding `point`, because the last region is on top.
pub fn kindAt(comptime Coordinate: type, regions: []const Region(Coordinate), point: [2]Coordinate) ?zui.ChromeKind {
    var index = regions.len;
    while (index > 0) {
        index -= 1;
        if (regions[index].contains(point)) return regions[index].kind;
    }
    return null;
}

/// The kind the window manager works, which is none for the client's own regions and, in a window that cannot be resized, for the resize kinds.
pub fn windowManagerKind(kind: ?zui.ChromeKind, resizable: bool) ?zui.ChromeKind {
    const found = kind orelse return null;
    if (!resizable and isResizeKind(found)) return null;
    return if (found == .client) null else found;
}

pub fn isResizeKind(kind: zui.ChromeKind) bool {
    return switch (kind) {
        .resize_top, .resize_bottom, .resize_left, .resize_right, .resize_top_left, .resize_top_right, .resize_bottom_left, .resize_bottom_right => true,
        .title_bar, .minimize_button, .maximize_button, .close_button, .client => false,
    };
}

fn square(left: i32, top: i32, size: i32, kind: zui.ChromeKind) Region(i32) {
    return .{ .left = left, .top = top, .right = left + size, .bottom = top + size, .kind = kind };
}

test "a count past the capacity keeps the capacity and counts the rest as dropped" {
    try std.testing.expectEqual(Kept{ .kept = 0, .dropped = 0 }, Kept.of(0));
    try std.testing.expectEqual(Kept{ .kept = capacity, .dropped = 0 }, Kept.of(capacity));
    try std.testing.expectEqual(Kept{ .kept = capacity, .dropped = 3 }, Kept.of(capacity + 3));
}

test "overlapping regions answer with the last one holding the point, and a region's far edges are outside it" {
    const regions = [_]Region(i32){ square(0, 0, 100, .title_bar), square(10, 10, 20, .client), square(15, 15, 5, .close_button) };
    try std.testing.expectEqual(zui.ChromeKind.title_bar, kindAt(i32, &regions, .{ 5, 5 }).?);
    try std.testing.expectEqual(zui.ChromeKind.client, kindAt(i32, &regions, .{ 10, 10 }).?);
    try std.testing.expectEqual(zui.ChromeKind.close_button, kindAt(i32, &regions, .{ 15, 15 }).?);
    try std.testing.expectEqual(zui.ChromeKind.client, kindAt(i32, &regions, .{ 20, 20 }).?);
    try std.testing.expectEqual(zui.ChromeKind.title_bar, kindAt(i32, &regions, .{ 99, 99 }).?);
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), kindAt(i32, &regions, .{ 100, 50 }));
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), kindAt(i32, regions[0..0], .{ 5, 5 }));
}

test "regions of fractional coordinates are held the same way" {
    const regions = [_]Region(f32){.{ .left = 0.5, .top = 0.5, .right = 1.5, .bottom = 1.5, .kind = .title_bar }};
    try std.testing.expectEqual(zui.ChromeKind.title_bar, kindAt(f32, &regions, .{ 0.5, 1.25 }).?);
    try std.testing.expectEqual(@as(?zui.ChromeKind, null), kindAt(f32, &regions, .{ 1.5, 1 }));
}

test "a window that cannot be resized hands no resize kind to the window manager, and no window hands it a client or no kind" {
    const resize_kinds = [_]zui.ChromeKind{ .resize_top, .resize_bottom, .resize_left, .resize_right, .resize_top_left, .resize_top_right, .resize_bottom_left, .resize_bottom_right };
    for (resize_kinds) |kind| {
        try std.testing.expectEqual(@as(?zui.ChromeKind, null), windowManagerKind(kind, false));
        try std.testing.expectEqual(kind, windowManagerKind(kind, true).?);
    }
    const other_kinds = [_]zui.ChromeKind{ .title_bar, .minimize_button, .maximize_button, .close_button };
    for (other_kinds) |kind| {
        try std.testing.expectEqual(kind, windowManagerKind(kind, false).?);
        try std.testing.expectEqual(kind, windowManagerKind(kind, true).?);
    }
    for ([_]bool{ false, true }) |resizable| {
        try std.testing.expectEqual(@as(?zui.ChromeKind, null), windowManagerKind(.client, resizable));
        try std.testing.expectEqual(@as(?zui.ChromeKind, null), windowManagerKind(null, resizable));
    }
}

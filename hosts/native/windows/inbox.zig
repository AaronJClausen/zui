const std = @import("std");
const zui = @import("zui");

/// What reached a window since its last poll, and the window's size, DPI
/// and surface format as the window thread last saw them. Positions are in
/// physical pixels until `drainInto` converts them; wheel deltas are
/// already in layout units.
pub const Inbox = struct {
    events: [event_capacity]zui.Event = undefined,
    event_count: usize = 0,
    text: [text_capacity]u8 = undefined,
    text_len: usize = 0,
    paths: [path_capacity]u8 = undefined,
    path_len: usize = 0,
    dropped_events: u32 = 0,
    dropped_bytes: u32 = 0,
    closed: bool = false,
    client_size: [2]u32 = .{ 0, 0 },
    dpi: u32 = unscaled_dpi,
    output_format: zui.OutputFormat = .sdr,

    pub const event_capacity = 512;
    pub const text_capacity = 1024;
    pub const path_capacity = 16 * 1024;
    /// The DPI at which a pixel is a layout unit.
    pub const unscaled_dpi = 96;

    /// A move replaces the moves and leaves of its pointer queued just before
    /// it, a leave replaces a leave, a redraw is dropped while one is
    /// queued, and a full inbox drops its oldest move
    /// or leave to make room, so no press or release is lost to a flood of
    /// them. Moves outside the window, such as a drag under capture, each
    /// re-arm `TrackMouseEvent`, which posts a leave straight away: a move,
    /// leave, move flood.
    pub fn push(self: *Inbox, event: zui.Event) void {
        switch (event) {
            .redraw => for (self.events[0..self.event_count]) |queued| if (queued == .redraw) return,
            .pointer_move => |move| while (self.event_count > 0 and hoveringPointer(self.events[self.event_count - 1]) == move.pointer.id) {
                self.event_count -= 1;
            },
            .pointer_leave => if (self.event_count > 0 and std.meta.eql(self.events[self.event_count - 1], event)) return,
            else => {},
        }
        if (!self.makeRoom()) {
            self.dropped_events +|= 1;
            return;
        }
        self.events[self.event_count] = event;
        self.event_count += 1;
    }

    fn makeRoom(self: *Inbox) bool {
        if (self.event_count < event_capacity) return true;
        const queued = self.events[0..self.event_count];
        const oldest_hover = for (queued, 0..) |kept, index| {
            if (hoveringPointer(kept) != null) break index;
        } else return false;
        std.mem.copyForwards(zui.Event, queued[oldest_hover .. queued.len - 1], queued[oldest_hover + 1 ..]);
        self.event_count -= 1;
        return true;
    }

    fn hoveringPointer(event: zui.Event) ?zui.PointerId {
        return switch (event) {
            .pointer_move => |move| move.pointer.id,
            .pointer_leave => |pointer| pointer,
            else => null,
        };
    }

    /// Consecutive characters become one text event.
    pub fn pushText(self: *Inbox, utf8: []const u8) void {
        if (utf8.len > text_capacity - self.text_len) {
            self.dropped_bytes +|= @intCast(utf8.len);
            return;
        }
        const start = self.text_len;
        @memcpy(self.text[start..][0..utf8.len], utf8);
        self.text_len += utf8.len;
        if (self.event_count > 0) {
            const last = &self.events[self.event_count - 1];
            if (last.* == .text and last.text.ptr + last.text.len == self.text[start..].ptr) {
                last.text = self.text[start - last.text.len .. self.text_len];
                return;
            }
        }
        self.push(.{ .text = self.text[start..self.text_len] });
    }

    /// Appends every event to `record`, its positions divided by
    /// `pixels_per_unit`, and empties the queue, keeping the window's size,
    /// DPI, format and whether it closed. True when one of them was a
    /// terminate request.
    pub fn drainInto(self: *Inbox, record: *zui.RecordBuilder, pixels_per_unit: f32) bool {
        var terminate_requested = false;
        for (self.events[0..self.event_count]) |queued| {
            const converted = inLayoutUnits(queued, pixels_per_unit);
            switch (converted) {
                .text => |text| record.appendText(text),
                .files_dropped => |drop| record.appendFilesDropped(drop),
                .lifecycle => |change| {
                    if (change == .terminate_requested) terminate_requested = true;
                    record.append(converted);
                },
                else => record.append(converted),
            }
        }
        record.dropped_events +|= self.dropped_events;
        record.dropped_text_bytes +|= self.dropped_bytes;
        self.event_count = 0;
        self.text_len = 0;
        self.path_len = 0;
        self.dropped_events = 0;
        self.dropped_bytes = 0;
        return terminate_requested;
    }

    fn inLayoutUnits(queued: zui.Event, pixels_per_unit: f32) zui.Event {
        var converted = queued;
        switch (converted) {
            .pointer_down, .pointer_up => |*press| scalePosition(&press.pointer.position, pixels_per_unit),
            .pointer_move => |*move| scalePosition(&move.pointer.position, pixels_per_unit),
            .wheel => |*wheel| scalePosition(&wheel.position, pixels_per_unit),
            .files_dropped => |*drop| scalePosition(&drop.position, pixels_per_unit),
            else => {},
        }
        return converted;
    }

    fn scalePosition(position: *[2]f32, pixels_per_unit: f32) void {
        position.* = .{ position[0] / pixels_per_unit, position[1] / pixels_per_unit };
    }
};

fn mouseMove(x: f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ x, 0 }, .at = .zero } } };
}

test "consecutive moves of one pointer become the last, and a full inbox drops its oldest move, never a press or a release" {
    var inbox: Inbox = .{};
    for (0..Inbox.event_capacity * 2) |index| inbox.push(mouseMove(@floatFromInt(index)));
    try std.testing.expectEqual(@as(usize, 1), inbox.event_count);
    try std.testing.expectEqual(@as(f32, Inbox.event_capacity * 2 - 1), inbox.events[0].pointer_move.pointer.position[0]);

    inbox = .{};
    const press: zui.PointerButton = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 1, 1 }, .at = .zero } };
    for (0..Inbox.event_capacity / 2) |index| {
        inbox.push(mouseMove(@floatFromInt(index)));
        inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
    }
    inbox.push(.{ .pointer_down = press });
    inbox.push(.{ .pointer_up = press });
    inbox.pushText("ok");
    try std.testing.expectEqual(@as(usize, Inbox.event_capacity), inbox.event_count);
    try std.testing.expectEqual(@as(u32, 0), inbox.dropped_events);
    const kept = inbox.events[0..inbox.event_count];
    try std.testing.expect(kept[kept.len - 3] == .pointer_down);
    try std.testing.expect(kept[kept.len - 2] == .pointer_up);
    try std.testing.expectEqualStrings("ok", kept[kept.len - 1].text);
    try std.testing.expect(kept[0] == .key_down);

    inbox = .{};
    for (0..Inbox.event_capacity + 1) |_| inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
    try std.testing.expectEqual(@as(u32, 1), inbox.dropped_events);
}

test "moves each followed by a leave become the last move and its leave, and a press after them is kept" {
    var inbox: Inbox = .{};
    const press: zui.PointerButton = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 1, 1 }, .at = .zero } };
    const moves = Inbox.event_capacity * 4;
    for (0..moves) |index| {
        inbox.push(mouseMove(@floatFromInt(index)));
        inbox.push(.{ .pointer_leave = .mouse });
        inbox.push(.{ .pointer_leave = .mouse });
    }
    inbox.push(.{ .pointer_down = press });
    try std.testing.expectEqual(@as(usize, 3), inbox.event_count);
    try std.testing.expectEqual(@as(f32, moves - 1), inbox.events[0].pointer_move.pointer.position[0]);
    try std.testing.expectEqual(zui.PointerId.mouse, inbox.events[1].pointer_leave);
    try std.testing.expect(inbox.events[2] == .pointer_down);

    inbox = .{};
    for (0..Inbox.event_capacity / 2) |_| {
        inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
        inbox.push(.{ .pointer_leave = .mouse });
    }
    inbox.push(.{ .pointer_down = press });
    try std.testing.expect(inbox.events[inbox.event_count - 1] == .pointer_down);
}

test "a move after a press is kept apart from the moves before it" {
    var inbox: Inbox = .{};
    const press: zui.PointerButton = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 5, 5 }, .at = .zero } };
    inbox.push(mouseMove(1));
    inbox.push(mouseMove(2));
    inbox.push(.{ .pointer_down = press });
    inbox.push(mouseMove(3));
    inbox.push(mouseMove(4));
    inbox.push(.{ .pointer_up = press });
    const kept = inbox.events[0..inbox.event_count];
    try std.testing.expectEqual(@as(usize, 4), kept.len);
    try std.testing.expectEqual(@as(f32, 2), kept[0].pointer_move.pointer.position[0]);
    try std.testing.expect(kept[1] == .pointer_down);
    try std.testing.expectEqual(@as(f32, 4), kept[2].pointer_move.pointer.position[0]);
    try std.testing.expect(kept[3] == .pointer_up);
}

test "draining converts positions to layout units, reports a terminate request, and keeps the window's state" {
    var inbox: Inbox = .{ .client_size = .{ 640, 480 }, .dpi = 192 };
    inbox.push(mouseMove(40));
    inbox.push(.{ .wheel = .{ .position = .{ 20, 60 }, .delta = .{ 0, 40 }, .at = .zero } });
    inbox.push(.{ .lifecycle = .terminate_requested });
    var events: [8]zui.Event = undefined;
    var text: [8]u8 = undefined;
    var record: zui.RecordBuilder = .init(&events, &text);
    try std.testing.expect(inbox.drainInto(&record, 2));
    const drained = record.events();
    try std.testing.expectEqual(@as(f32, 20), drained[0].pointer_move.pointer.position[0]);
    try std.testing.expectEqual([2]f32{ 10, 30 }, drained[1].wheel.position);
    try std.testing.expectEqual([2]f32{ 0, 40 }, drained[1].wheel.delta);
    try std.testing.expectEqual(@as(usize, 0), inbox.event_count);
    try std.testing.expectEqual([2]u32{ 640, 480 }, inbox.client_size);
    try std.testing.expectEqual(@as(u32, 192), inbox.dpi);
    try std.testing.expect(!inbox.drainInto(&record, 2));
}

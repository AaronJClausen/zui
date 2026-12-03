const std = @import("std");
const zui = @import("zui");
const data_device = @import("data_device.zig");

/// What reached a window since its last poll. Positions are in the
/// window's surface coordinates until `drainInto` converts them.
pub const Inbox = struct {
    events: [event_capacity]zui.Event = undefined,
    event_count: usize = 0,
    text: [text_capacity]u8 = undefined,
    text_len: usize = 0,
    paths: [path_capacity]u8 = undefined,
    path_len: usize = 0,
    dropped_events: u32 = 0,
    dropped_bytes: u32 = 0,

    pub const event_capacity = 512;
    pub const text_capacity = 1024;
    pub const path_capacity = 16 * 1024;

    /// A move following a move of the same pointer replaces it, a redraw
    /// is dropped while one is queued, and a full inbox drops its oldest
    /// move to make room, so no press or release is lost to a flood of
    /// moves.
    pub fn push(self: *Inbox, event: zui.Event) void {
        if (event == .redraw) {
            for (self.events[0..self.event_count]) |queued| if (queued == .redraw) return;
        }
        if (event == .pointer_move and self.event_count > 0) {
            const last = &self.events[self.event_count - 1];
            if (last.* == .pointer_move and last.pointer_move.pointer.id == event.pointer_move.pointer.id) {
                last.* = event;
                return;
            }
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
        const oldest_move = for (queued, 0..) |kept, index| {
            if (kept == .pointer_move) break index;
        } else return false;
        std.mem.copyForwards(zui.Event, queued[oldest_move .. queued.len - 1], queued[oldest_move + 1 ..]);
        self.event_count -= 1;
        return true;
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

    /// One event for the local files a URI list names; none when it
    /// names none that fit.
    pub fn pushFilesDropped(self: *Inbox, position: [2]f32, uri_list: []const u8, at: zui.Instant) void {
        const start = self.path_len;
        const decoded = data_device.pathsFromUriList(uri_list, self.paths[start..]);
        self.dropped_bytes +|= decoded.left_out_bytes;
        if (decoded.len == 0) return;
        self.path_len += decoded.len;
        self.push(.{ .files_dropped = .{ .position = position, .path_list = self.paths[start..self.path_len], .at = at } });
    }

    /// Appends every event to `record`, its positions and wheel deltas
    /// divided by `surface_coordinates_per_unit`, and empties the inbox. True when one
    /// of them was a terminate request.
    pub fn drainInto(self: *Inbox, record: *zui.RecordBuilder, surface_coordinates_per_unit: f32) bool {
        var terminate_requested = false;
        for (self.events[0..self.event_count]) |queued| {
            const converted = inLayoutUnits(queued, surface_coordinates_per_unit);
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
        self.* = .{};
        return terminate_requested;
    }

    fn inLayoutUnits(queued: zui.Event, surface_coordinates_per_unit: f32) zui.Event {
        var converted = queued;
        switch (converted) {
            .pointer_down, .pointer_up => |*press| scalePosition(&press.pointer.position, surface_coordinates_per_unit),
            .pointer_move => |*move| scalePosition(&move.pointer.position, surface_coordinates_per_unit),
            .wheel => |*wheel| {
                scalePosition(&wheel.position, surface_coordinates_per_unit);
                scalePosition(&wheel.delta, surface_coordinates_per_unit);
            },
            .files_dropped => |*drop| scalePosition(&drop.position, surface_coordinates_per_unit),
            else => {},
        }
        return converted;
    }

    fn scalePosition(position: *[2]f32, surface_coordinates_per_unit: f32) void {
        position.* = .{ position[0] / surface_coordinates_per_unit, position[1] / surface_coordinates_per_unit };
    }
};

fn drained(inbox: *Inbox, surface_coordinates_per_unit: f32, events: []zui.Event) []const zui.Event {
    var text: [64]u8 = undefined;
    var record: zui.RecordBuilder = .init(events, &text);
    _ = inbox.drainInto(&record, surface_coordinates_per_unit);
    return record.events();
}

fn mouseMove(x: f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ x, 0 }, .at = .zero } } };
}

test "a wheel's delta is converted as its position is, so it scrolls the same distance on screen at any zoom" {
    var inbox: Inbox = .{};
    var events: [4]zui.Event = undefined;
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        inbox.push(.{ .wheel = .{ .position = .{ 40, 80 }, .delta = .{ 0, 40 }, .at = .zero } });
        const wheel = drained(&inbox, surface_coordinates_per_unit, &events)[0].wheel;
        try std.testing.expectEqual([2]f32{ 40 / surface_coordinates_per_unit, 80 / surface_coordinates_per_unit }, wheel.position);
        try std.testing.expectEqual(@as(f32, 40), wheel.delta[1] * surface_coordinates_per_unit);
    }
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

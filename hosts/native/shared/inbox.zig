const std = @import("std");
const zui = @import("zui");

/// Queued text and paths point into the inbox, so it must not move while it
/// holds events. Positions are in surface coordinates until `drainInto`.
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

    pub const Conversion = struct {
        surface_coordinates_per_unit: f32,
        wheel_deltas_in: enum { surface_coordinates, layout_units },
    };

    /// A drag outside the window can send a leave after every move.
    /// Collapsing them, and dropping the oldest from a full inbox, keeps
    /// such a flood from costing a press or a release.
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

    /// Takes back the last character of the queued text. Returns its length in
    /// bytes, or null when no text is queued.
    pub fn takeBackTypedCharacter(self: *Inbox) ?usize {
        var index = self.event_count;
        while (index > 0) {
            index -= 1;
            const queued = &self.events[index];
            if (queued.* != .text or queued.text.len == 0) continue;
            const typed = queued.text;
            const start = lastCharacterStart(typed);
            queued.text = typed[0..start];
            return typed.len - start;
        }
        return null;
    }

    fn lastCharacterStart(utf8: []const u8) usize {
        var start = utf8.len - 1;
        while (start > 0 and utf8[start] & 0xC0 == 0x80) start -= 1;
        return start;
    }

    /// Replaces a composition queued last. Text that does not fit is cut at a
    /// character.
    pub fn pushComposition(self: *Inbox, composition: zui.Composition) void {
        if (self.event_count > 0 and self.events[self.event_count - 1] == .composition) {
            self.event_count -= 1;
            const replaced = self.events[self.event_count].composition.text;
            if (replaced.ptr + replaced.len == self.text[self.text_len..].ptr) self.text_len -= replaced.len;
        }
        const room = text_capacity - self.text_len;
        const kept = if (composition.text.len <= room) composition.text.len else lastCharacterStart(composition.text[0 .. room + 1]);
        self.dropped_bytes +|= std.math.lossyCast(u32, composition.text.len - kept);
        const copy = self.text[self.text_len..][0..kept];
        @memcpy(copy, composition.text[0..kept]);
        self.text_len += kept;
        var queued = composition;
        queued.text = copy;
        self.push(.{ .composition = queued });
    }

    /// Takes a drop's paths, each followed by a 0 byte.
    ///
    /// ```zig
    /// const path_list_len = writePaths(inbox.unusedPathBytes());
    /// inbox.pushFilesDropped(position, path_list_len, at);
    /// ```
    pub fn unusedPathBytes(self: *Inbox) []u8 {
        return self.paths[self.path_len..];
    }

    pub fn pushFilesDropped(self: *Inbox, position: [2]f32, path_list_len: usize, at: zui.Instant) void {
        if (path_list_len == 0) return;
        const path_list = self.unusedPathBytes()[0..path_list_len];
        self.path_len += path_list_len;
        self.push(.{ .files_dropped = .{ .position = position, .path_list = path_list, .at = at } });
    }

    pub fn drainInto(self: *Inbox, record: *zui.RecordBuilder, conversion: Conversion) bool {
        var terminate_requested = false;
        for (self.events[0..self.event_count]) |queued| {
            const converted = inLayoutUnits(queued, conversion);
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

    fn inLayoutUnits(queued: zui.Event, conversion: Conversion) zui.Event {
        const surface_coordinates_per_unit = conversion.surface_coordinates_per_unit;
        var converted = queued;
        switch (converted) {
            .pointer_down, .pointer_up => |*press| divide(&press.pointer.position, surface_coordinates_per_unit),
            .pointer_move => |*move| divide(&move.pointer.position, surface_coordinates_per_unit),
            .wheel => |*wheel| {
                divide(&wheel.position, surface_coordinates_per_unit);
                if (wheel.unit == .units) switch (conversion.wheel_deltas_in) {
                    .surface_coordinates => divide(&wheel.delta, surface_coordinates_per_unit),
                    .layout_units => {},
                };
            },
            .files_dropped => |*drop| divide(&drop.position, surface_coordinates_per_unit),
            else => {},
        }
        return converted;
    }

    fn divide(vector: *[2]f32, divisor: f32) void {
        vector.* = .{ vector[0] / divisor, vector[1] / divisor };
    }
};

const mouse_press: zui.PointerButton = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ 1, 1 }, .at = .zero } };

fn mouseMove(x: f32) zui.Event {
    return .{ .pointer_move = .{ .pointer = .{ .id = .mouse, .kind = .mouse, .position = .{ x, 0 }, .at = .zero } } };
}

fn drainedWheel(wheel: zui.Wheel, conversion: Inbox.Conversion) zui.Wheel {
    var inbox: Inbox = .{};
    inbox.push(.{ .wheel = wheel });
    var events: [1]zui.Event = undefined;
    var record: zui.RecordBuilder = .init(&events, &.{});
    _ = inbox.drainInto(&record, conversion);
    return record.events()[0].wheel;
}

test "a wheel's delta in surface coordinates is converted as its position is, so it scrolls the same distance on screen at any zoom" {
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        const wheel = drainedWheel(.{ .position = .{ 40, 80 }, .delta = .{ 0, 40 }, .at = .zero }, .{
            .surface_coordinates_per_unit = surface_coordinates_per_unit,
            .wheel_deltas_in = .surface_coordinates,
        });
        try std.testing.expectEqual([2]f32{ 40 / surface_coordinates_per_unit, 80 / surface_coordinates_per_unit }, wheel.position);
        try std.testing.expectEqual(@as(f32, 40), wheel.delta[1] * surface_coordinates_per_unit);
    }
}

test "a wheel's delta in layout units is kept while its position is converted" {
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        const wheel = drainedWheel(.{ .position = .{ 40, 80 }, .delta = .{ 0, 40 }, .at = .zero }, .{
            .surface_coordinates_per_unit = surface_coordinates_per_unit,
            .wheel_deltas_in = .layout_units,
        });
        try std.testing.expectEqual([2]f32{ 40 / surface_coordinates_per_unit, 80 / surface_coordinates_per_unit }, wheel.position);
        try std.testing.expectEqual([2]f32{ 0, 40 }, wheel.delta);
    }
}

test "a wheel's steps are kept at any zoom" {
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        const wheel = drainedWheel(.{ .position = .{ 40, 80 }, .delta = .{ 0, 1.5 }, .unit = .steps, .at = .zero }, .{
            .surface_coordinates_per_unit = surface_coordinates_per_unit,
            .wheel_deltas_in = .surface_coordinates,
        });
        try std.testing.expectEqual([2]f32{ 40 / surface_coordinates_per_unit, 80 / surface_coordinates_per_unit }, wheel.position);
        try std.testing.expectEqual([2]f32{ 0, 1.5 }, wheel.delta);
    }
}

test "consecutive compositions become the last, one after text is kept apart, and one that does not fit is cut at a character" {
    var inbox: Inbox = .{};
    for ([_][]const u8{ "n", "ni" }) |preedit| inbox.pushComposition(.{ .field = 1, .text = preedit, .caret = 0, .at = .zero });
    inbox.pushText("x");
    inbox.pushComposition(.{ .field = 1, .text = "h", .caret = 0, .at = .zero });
    try std.testing.expectEqual(@as(usize, 3), inbox.event_count);
    try std.testing.expectEqualStrings("ni", inbox.events[0].composition.text);
    try std.testing.expectEqualStrings("x", inbox.events[1].text);
    try std.testing.expectEqualStrings("h", inbox.events[2].composition.text);
    try std.testing.expectEqual(@as(usize, 4), inbox.text_len);

    inbox = .{};
    const too_long = "a" ** (Inbox.text_capacity - 1) ++ "\u{e9}";
    inbox.pushComposition(.{ .field = 1, .text = too_long, .caret = 0, .at = .zero });
    try std.testing.expectEqual(@as(usize, Inbox.text_capacity - 1), inbox.events[0].composition.text.len);
    try std.testing.expectEqual(@as(u32, 2), inbox.dropped_bytes);
}

test "consecutive moves of one pointer become the last, and a full inbox drops its oldest move, never a press or a release" {
    var inbox: Inbox = .{};
    for (0..Inbox.event_capacity * 2) |index| inbox.push(mouseMove(@floatFromInt(index)));
    try std.testing.expectEqual(@as(usize, 1), inbox.event_count);
    try std.testing.expectEqual(@as(f32, Inbox.event_capacity * 2 - 1), inbox.events[0].pointer_move.pointer.position[0]);

    inbox = .{};
    for (0..Inbox.event_capacity / 2) |index| {
        inbox.push(mouseMove(@floatFromInt(index)));
        inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
    }
    inbox.push(.{ .pointer_down = mouse_press });
    inbox.push(.{ .pointer_up = mouse_press });
    inbox.pushText("o");
    inbox.pushText("k");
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
    const moves = Inbox.event_capacity * 4;
    for (0..moves) |index| {
        inbox.push(mouseMove(@floatFromInt(index)));
        inbox.push(.{ .pointer_leave = .mouse });
        inbox.push(.{ .pointer_leave = .mouse });
    }
    inbox.push(.{ .pointer_down = mouse_press });
    try std.testing.expectEqual(@as(usize, 3), inbox.event_count);
    try std.testing.expectEqual(@as(f32, moves - 1), inbox.events[0].pointer_move.pointer.position[0]);
    try std.testing.expectEqual(zui.PointerId.mouse, inbox.events[1].pointer_leave);
    try std.testing.expect(inbox.events[2] == .pointer_down);

    inbox = .{};
    for (0..Inbox.event_capacity / 2) |_| {
        inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
        inbox.push(.{ .pointer_leave = .mouse });
    }
    inbox.push(.{ .pointer_down = mouse_press });
    try std.testing.expect(inbox.events[inbox.event_count - 1] == .pointer_down);
}

test "a move after a press is kept apart from the moves before it" {
    var inbox: Inbox = .{};
    inbox.push(mouseMove(1));
    inbox.push(mouseMove(2));
    inbox.push(.{ .pointer_down = mouse_press });
    inbox.push(mouseMove(3));
    inbox.push(mouseMove(4));
    inbox.push(.{ .pointer_up = mouse_press });
    const kept = inbox.events[0..inbox.event_count];
    try std.testing.expectEqual(@as(usize, 4), kept.len);
    try std.testing.expectEqual(@as(f32, 2), kept[0].pointer_move.pointer.position[0]);
    try std.testing.expect(kept[1] == .pointer_down);
    try std.testing.expectEqual(@as(f32, 4), kept[2].pointer_move.pointer.position[0]);
    try std.testing.expect(kept[3] == .pointer_up);
}

test "a cancel between a leave and a move survives, and so does the leave" {
    var inbox: Inbox = .{};
    inbox.push(.{ .pointer_leave = .mouse });
    inbox.push(.{ .pointer_cancel = .mouse });
    inbox.push(mouseMove(1));
    const kept = inbox.events[0..inbox.event_count];
    try std.testing.expectEqual(@as(usize, 3), kept.len);
    try std.testing.expect(kept[0] == .pointer_leave);
    try std.testing.expect(kept[1] == .pointer_cancel);
    try std.testing.expect(kept[2] == .pointer_move);
}

test "a second redraw is dropped while one is queued, whatever came between, and not counted" {
    var inbox: Inbox = .{};
    inbox.push(.redraw);
    inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
    inbox.push(.redraw);
    try std.testing.expectEqual(@as(usize, 2), inbox.event_count);
    try std.testing.expect(inbox.events[0] == .redraw);
    try std.testing.expect(inbox.events[1] == .key_down);
    try std.testing.expectEqual(@as(u32, 0), inbox.dropped_events);
}

test "each drop keeps the paths written for it, and one with none queues nothing" {
    var inbox: Inbox = .{};
    inbox.pushFilesDropped(.{ 0, 0 }, 0, .zero);
    try std.testing.expectEqual(@as(usize, 0), inbox.event_count);
    for ([_][]const u8{ "/first\x00", "/second\x00/third\x00" }) |path_list| {
        @memcpy(inbox.unusedPathBytes()[0..path_list.len], path_list);
        inbox.pushFilesDropped(.{ 3, 4 }, path_list.len, .zero);
    }
    try std.testing.expectEqual(@as(usize, 2), inbox.event_count);
    try std.testing.expectEqualStrings("/first\x00", inbox.events[0].files_dropped.path_list);
    try std.testing.expectEqualStrings("/second\x00/third\x00", inbox.events[1].files_dropped.path_list);
}

test "draining converts positions to layout units, reports a terminate request and what was dropped, and keeps nothing queued" {
    const conversion: Inbox.Conversion = .{ .surface_coordinates_per_unit = 2, .wheel_deltas_in = .layout_units };
    var inbox: Inbox = .{ .dropped_events = 3, .dropped_bytes = 5 };
    inbox.push(mouseMove(40));
    inbox.push(.{ .pointer_down = mouse_press });
    inbox.pushText("typed");
    const path_list = "/dropped\x00";
    @memcpy(inbox.unusedPathBytes()[0..path_list.len], path_list);
    inbox.pushFilesDropped(.{ 20, 60 }, path_list.len, .zero);
    inbox.push(.{ .lifecycle = .terminate_requested });

    var events: [8]zui.Event = undefined;
    var text: [64]u8 = undefined;
    var record: zui.RecordBuilder = .init(&events, &text);
    try std.testing.expect(inbox.drainInto(&record, conversion));
    const drained = record.events();
    try std.testing.expectEqual(@as(usize, 5), drained.len);
    try std.testing.expectEqual(@as(f32, 20), drained[0].pointer_move.pointer.position[0]);
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, drained[1].pointer_down.pointer.position);
    try std.testing.expectEqualStrings("typed", drained[2].text);
    try std.testing.expectEqual([2]f32{ 10, 30 }, drained[3].files_dropped.position);
    try std.testing.expectEqualStrings(path_list, drained[3].files_dropped.path_list);

    try std.testing.expect(!inbox.drainInto(&record, conversion));
    try std.testing.expectEqual(@as(usize, 5), record.events().len);
    try std.testing.expectEqual(@as(u32, 3), record.dropped_events);
    try std.testing.expectEqual(@as(u32, 5), record.dropped_text_bytes);
    try std.testing.expectEqual(@as(usize, 0), inbox.text_len);
    try std.testing.expectEqual(@as(usize, Inbox.path_capacity), inbox.unusedPathBytes().len);
}

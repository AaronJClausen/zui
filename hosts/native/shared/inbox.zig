const std = @import("std");
const zui = @import("zui");

/// Queued text and dropped items point into the inbox, so it must not move while it
/// holds events. Positions are in surface coordinates until `drainInto`.
pub const Inbox = struct {
    events: [event_capacity]zui.Event = undefined,
    event_count: usize = 0,
    text: [text_capacity]u8 = undefined,
    text_len: usize = 0,
    dropped_items: [dropped_item_capacity]u8 = undefined,
    dropped_item_len: usize = 0,
    dropped_events: u32 = 0,
    dropped_bytes: u32 = 0,
    /// Counts the terminate requests queued before it, which never move past
    /// each other, while an index into `events` would go stale.
    revocable_terminate_request: ?usize = null,

    pub const event_capacity = 512;
    pub const text_capacity = 1024;
    pub const dropped_item_capacity = 16 * 1024;

    /// A drag outside the window can send a leave after every move. Collapsing
    /// them, and dropping the oldest event from a full inbox, keeps such a flood
    /// from costing a press or a release.
    pub fn push(self: *Inbox, event: zui.Event) void {
        switch (event) {
            .redraw => for (self.events[0..self.event_count]) |queued| if (queued == .redraw) return,
            .pointer_move => |move| while (self.event_count > 0 and hoveringPointer(self.events[self.event_count - 1]) == move.pointer.id) {
                self.event_count -= 1;
            },
            .drag_over => |drag| if (drag.phase == .moved and self.event_count > 0) {
                const last = &self.events[self.event_count - 1];
                if (last.* == .drag_over and last.drag_over.phase == .moved) {
                    last.* = event;
                    return;
                }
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

    /// Queues an edit of the text the last frame showed before the text typed
    /// since, which would make it an edit of older text.
    pub fn pushBeforeTypedText(self: *Inbox, event: zui.Event) void {
        if (!self.makeRoom()) {
            self.dropped_events +|= 1;
            return;
        }
        self.events[self.event_count] = event;
        self.event_count += 1;
        const queued = self.events[0..self.event_count];
        for (queued, 0..) |before, index| if (before == .text and before.text.len != 0) {
            return std.mem.rotate(zui.Event, queued[index..], queued.len - index - 1);
        };
    }

    /// Queues a terminate request that `revokeTerminateRequest` can take back
    /// until it is drained.
    pub fn pushRevocableTerminateRequest(self: *Inbox) void {
        var requested_before: usize = 0;
        for (self.events[0..self.event_count]) |queued| {
            if (isTerminateRequest(queued)) requested_before += 1;
        }
        const dropped_before = self.dropped_events;
        self.push(.{ .lifecycle = .terminate_requested });
        if (self.dropped_events == dropped_before) self.revocable_terminate_request = requested_before;
    }

    pub fn revokeTerminateRequest(self: *Inbox) void {
        var requests_to_pass = self.revocable_terminate_request orelse return;
        self.revocable_terminate_request = null;
        const queued = self.events[0..self.event_count];
        for (queued, 0..) |event, index| if (isTerminateRequest(event)) {
            if (requests_to_pass == 0) {
                std.mem.copyForwards(zui.Event, queued[index .. queued.len - 1], queued[index + 1 ..]);
                self.event_count -= 1;
                return;
            }
            requests_to_pass -= 1;
        };
    }

    fn isTerminateRequest(event: zui.Event) bool {
        return event == .lifecycle and event.lifecycle == .terminate_requested;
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
        const kept_len: u32 = @intCast(kept);
        queued.caret = @min(composition.caret, kept_len);
        for (&queued.target) |*offset| offset.* = @min(offset.*, kept_len);
        self.push(.{ .composition = queued });
    }

    pub fn pushEnvironmentChange(self: *Inbox, change: zui.EnvironmentChange) void {
        var queued = change;
        if (queued == .ui_font) {
            const family = queued.ui_font.keptFamily();
            if (family.len > text_capacity - self.text_len) {
                self.dropped_bytes +|= @intCast(family.len);
                return;
            }
            const copy = self.text[self.text_len..][0..family.len];
            @memcpy(copy, family);
            self.text_len += family.len;
            queued.ui_font.family = copy;
        }
        self.push(.{ .environment = queued });
    }

    /// Takes a drop's items, written as `zui.DataDropped.items`.
    ///
    /// ```zig
    /// const items_len = writeItems(inbox.unusedItemBytes());
    /// inbox.pushDataDropped(position, items_len, at);
    /// ```
    pub fn unusedItemBytes(self: *Inbox) []u8 {
        return self.dropped_items[self.dropped_item_len..];
    }

    pub fn pushDataDropped(self: *Inbox, position: [2]f32, items_len: usize, at: zui.Instant) void {
        if (items_len == 0) return;
        const items = self.unusedItemBytes()[0..items_len];
        self.dropped_item_len += items_len;
        self.push(.{ .data_dropped = .{ .position = position, .items = items, .at = at } });
    }

    pub fn drainInto(self: *Inbox, record: *zui.RecordBuilder, surface_coordinates_per_unit: f32) bool {
        var terminate_requested = false;
        for (self.events[0..self.event_count]) |queued| {
            if (isTerminateRequest(queued)) terminate_requested = true;
            record.append(inLayoutUnits(queued, surface_coordinates_per_unit));
        }
        record.dropped_events +|= self.dropped_events;
        record.dropped_text_bytes +|= self.dropped_bytes;
        self.event_count = 0;
        self.text_len = 0;
        self.dropped_item_len = 0;
        self.dropped_events = 0;
        self.dropped_bytes = 0;
        self.revocable_terminate_request = null;
        return terminate_requested;
    }

    fn inLayoutUnits(queued: zui.Event, surface_coordinates_per_unit: f32) zui.Event {
        var converted = queued;
        switch (converted) {
            .pointer_down, .pointer_up => |*press| divide(&press.pointer.position, surface_coordinates_per_unit),
            .pointer_move => |*move| divide(&move.pointer.position, surface_coordinates_per_unit),
            .wheel => |*wheel| {
                divide(&wheel.position, surface_coordinates_per_unit);
                if (wheel.unit == .units) divide(&wheel.delta, surface_coordinates_per_unit);
            },
            .drag_over => |*drag| divide(&drag.position, surface_coordinates_per_unit),
            .data_dropped => |*drop| divide(&drop.position, surface_coordinates_per_unit),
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

fn drainedWheel(wheel: zui.Wheel, surface_coordinates_per_unit: f32) zui.Wheel {
    var inbox: Inbox = .{};
    inbox.push(.{ .wheel = wheel });
    var events: [1]zui.Event = undefined;
    var record: zui.RecordBuilder = .init(&events, &.{});
    _ = inbox.drainInto(&record, surface_coordinates_per_unit);
    return record.events()[0].wheel;
}

test "a wheel's delta in surface coordinates is converted as its position is, so it scrolls the same distance on screen at any zoom" {
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        const wheel = drainedWheel(.{ .position = .{ 40, 80 }, .delta = .{ 0, 40 }, .at = .zero }, surface_coordinates_per_unit);
        try std.testing.expectEqual([2]f32{ 40 / surface_coordinates_per_unit, 80 / surface_coordinates_per_unit }, wheel.position);
        try std.testing.expectEqual(@as(f32, 40), wheel.delta[1] * surface_coordinates_per_unit);
    }
}

test "a wheel's steps are kept at any zoom" {
    for ([_]f32{ 1, 2, 0.5 }) |surface_coordinates_per_unit| {
        const wheel = drainedWheel(.{ .position = .{ 40, 80 }, .delta = .{ 0, 1.5 }, .unit = .steps, .at = .zero }, surface_coordinates_per_unit);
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
    inbox.pushComposition(.{ .field = 1, .text = too_long, .caret = too_long.len, .target = .{ 1, too_long.len }, .at = .zero });
    try std.testing.expectEqual(@as(u32, Inbox.text_capacity - 1), inbox.events[0].composition.caret);
    try std.testing.expectEqual([2]u32{ 1, Inbox.text_capacity - 1 }, inbox.events[0].composition.target);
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

test "a UI font's family is kept until it is drained, apart from the text typed around it" {
    var inbox: Inbox = .{};
    inbox.pushText("a");
    var family = "Adwaita Sans".*;
    inbox.pushEnvironmentChange(.{ .ui_font = .{ .family = &family, .size = 15 } });
    @memset(&family, 'x');
    inbox.pushText("b");
    try std.testing.expectEqual(@as(usize, 3), inbox.event_count);
    try std.testing.expectEqualStrings("a", inbox.events[0].text);
    try std.testing.expectEqualStrings("Adwaita Sans", inbox.events[1].environment.ui_font.family);
    try std.testing.expectEqualStrings("b", inbox.events[2].text);
}

test "each drop keeps the items written for it, and one with none queues nothing" {
    var inbox: Inbox = .{};
    inbox.pushDataDropped(.{ 0, 0 }, 0, .zero);
    try std.testing.expectEqual(@as(usize, 0), inbox.event_count);
    for ([_][]const u8{ "\x00/first\x00", "\x00/second\x00\x02third\x00" }) |items| {
        @memcpy(inbox.unusedItemBytes()[0..items.len], items);
        inbox.pushDataDropped(.{ 3, 4 }, items.len, .zero);
    }
    try std.testing.expectEqual(@as(usize, 2), inbox.event_count);
    try std.testing.expectEqualStrings("\x00/first\x00", inbox.events[0].data_dropped.items);
    try std.testing.expectEqualStrings("\x00/second\x00\x02third\x00", inbox.events[1].data_dropped.items);
}

test "consecutive moves of a drag from outside become the last, and its entering and leaving are kept" {
    var inbox: Inbox = .{};
    for ([_]zui.DragOver.Phase{ .entered, .moved, .moved, .left }, 0..) |phase, index| {
        inbox.push(.{ .drag_over = .{ .phase = phase, .position = .{ @floatFromInt(index), 0 }, .kinds = .initEmpty(), .at = .zero } });
    }
    try std.testing.expectEqual(@as(usize, 3), inbox.event_count);
    try std.testing.expectEqual(@as(f32, 2), inbox.events[1].drag_over.position[0]);
    try std.testing.expectEqual(zui.DragOver.Phase.left, inbox.events[2].drag_over.phase);
}

test "edits pushed before typed text keep their order ahead of it, and stay after the keys before it" {
    var inbox: Inbox = .{};
    inbox.push(.{ .key_down = .{ .key = .a, .at = .zero } });
    inbox.pushText("a");
    for ([_]u32{ 1, 2 }) |revision| inbox.pushBeforeTypedText(.{ .text_edit = .{ .field = 1, .revision = revision, .replace = .{ 0, 0 }, .text = "", .at = .zero } });
    try std.testing.expectEqual(@as(usize, 4), inbox.event_count);
    try std.testing.expect(inbox.events[0] == .key_down);
    try std.testing.expectEqual(@as(u32, 1), inbox.events[1].text_edit.revision);
    try std.testing.expectEqual(@as(u32, 2), inbox.events[2].text_edit.revision);
    try std.testing.expectEqualStrings("a", inbox.events[3].text);
}

test "a terminate request that can be taken back leaves alone, wherever it was moved, and not once it is drained or dropped" {
    const terminate_requested: zui.Event = .{ .lifecycle = .terminate_requested };
    var inbox: Inbox = .{};
    inbox.push(terminate_requested);
    inbox.pushText("a");
    inbox.pushRevocableTerminateRequest();
    inbox.push(.redraw);
    inbox.push(terminate_requested);
    inbox.pushBeforeTypedText(.{ .text_edit = .{ .field = 1, .revision = 1, .replace = .{ 0, 0 }, .text = "", .at = .zero } });
    for (0..2) |_| {
        inbox.revokeTerminateRequest();
        try std.testing.expectEqual(@as(usize, 5), inbox.event_count);
    }
    try std.testing.expectEqual(terminate_requested, inbox.events[0]);
    try std.testing.expect(inbox.events[1] == .text_edit);
    try std.testing.expectEqualStrings("a", inbox.events[2].text);
    try std.testing.expect(inbox.events[3] == .redraw);
    try std.testing.expectEqual(terminate_requested, inbox.events[4]);

    inbox = .{};
    var events: [1]zui.Event = undefined;
    var record: zui.RecordBuilder = .init(&events, &.{});
    inbox.pushRevocableTerminateRequest();
    try std.testing.expect(inbox.drainInto(&record, 1));
    inbox.push(terminate_requested);
    inbox.revokeTerminateRequest();
    try std.testing.expectEqual(@as(usize, 1), inbox.event_count);

    inbox = .{};
    for (0..Inbox.event_capacity) |_| inbox.push(terminate_requested);
    inbox.pushRevocableTerminateRequest();
    inbox.revokeTerminateRequest();
    try std.testing.expectEqual(@as(usize, Inbox.event_capacity), inbox.event_count);
}

test "draining converts positions to layout units, reports a terminate request and what was dropped, and keeps nothing queued" {
    var inbox: Inbox = .{ .dropped_events = 3, .dropped_bytes = 5 };
    inbox.push(mouseMove(40));
    inbox.push(.{ .pointer_down = mouse_press });
    inbox.pushText("typed");
    const items = "\x00/dropped\x00";
    @memcpy(inbox.unusedItemBytes()[0..items.len], items);
    inbox.push(.{ .drag_over = .{ .phase = .left, .position = .{ 20, 60 }, .kinds = .initOne(.path), .at = .zero } });
    inbox.pushDataDropped(.{ 20, 60 }, items.len, .zero);
    inbox.push(.{ .lifecycle = .terminate_requested });

    var events: [8]zui.Event = undefined;
    var text: [64]u8 = undefined;
    var record: zui.RecordBuilder = .init(&events, &text);
    try std.testing.expect(inbox.drainInto(&record, 2));
    const drained = record.events();
    try std.testing.expectEqual(@as(usize, 6), drained.len);
    try std.testing.expectEqual(@as(f32, 20), drained[0].pointer_move.pointer.position[0]);
    try std.testing.expectEqual([2]f32{ 0.5, 0.5 }, drained[1].pointer_down.pointer.position);
    try std.testing.expectEqualStrings("typed", drained[2].text);
    try std.testing.expectEqual([2]f32{ 10, 30 }, drained[3].drag_over.position);
    try std.testing.expectEqual([2]f32{ 10, 30 }, drained[4].data_dropped.position);
    try std.testing.expectEqualStrings(items, drained[4].data_dropped.items);

    try std.testing.expect(!inbox.drainInto(&record, 2));
    try std.testing.expectEqual(@as(usize, 6), record.events().len);
    try std.testing.expectEqual(@as(u32, 3), record.dropped_events);
    try std.testing.expectEqual(@as(u32, 5), record.dropped_text_bytes);
    try std.testing.expectEqual(@as(usize, 0), inbox.text_len);
    try std.testing.expectEqual(@as(usize, Inbox.dropped_item_capacity), inbox.unusedItemBytes().len);
}

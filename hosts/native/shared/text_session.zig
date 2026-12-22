const std = @import("std");
const zui = @import("zui");
const Inbox = @import("inbox.zig").Inbox;

/// A window's text-input session, copied because the frame's text does not
/// outlive the frame. It follows the host's own edits until the next frame.
pub const TextSession = struct {
    field: u64 = 0,
    revision: u32 = 0,
    /// In layout units.
    caret: zui.Rect = .{},
    purpose: zui.TextPurpose = .text,
    hints: zui.TextHints = .{},
    text_buffer: [text_capacity]u8 = undefined,
    text_len: usize = 0,
    /// Where `text` starts in the field's text.
    text_start: u32 = 0,
    /// In the field's text.
    selection: [2]u32 = .{ 0, 0 },

    pub const text_capacity = zui.TextInputSession.surrounding_capacity;

    /// What an input method shows of its preedit. Offsets are bytes of `text`.
    pub const Preedit = struct {
        text: []const u8 = "",
        caret: u32 = 0,
        target: [2]u32 = .{ 0, 0 },
    };

    /// Leaves out text that is not UTF-8 or holds a 0 byte, which neither
    /// Wayland nor D-Bus carries.
    pub fn of(requested: zui.TextInputSession) TextSession {
        var session: TextSession = .{
            .field = requested.field,
            .revision = requested.revision,
            .caret = requested.caret,
            .purpose = requested.purpose,
            .hints = requested.hints,
            .text_start = requested.surrounding_start,
            .selection = requested.selection,
        };
        const surrounding = requested.surrounding;
        if (session.isConcealed() or surrounding.len > text_capacity) return session;
        if (!std.unicode.utf8ValidateSlice(surrounding) or std.mem.indexOfScalar(u8, surrounding, 0) != null) return session;
        @memcpy(session.text_buffer[0..surrounding.len], surrounding);
        session.text_len = surrounding.len;
        return session;
    }

    pub fn text(self: *const TextSession) []const u8 {
        return self.text_buffer[0..self.text_len];
    }

    /// The anchor and the active end, as offsets in `text`.
    pub fn selectionInText(self: *const TextSession) [2]usize {
        var offsets: [2]usize = undefined;
        for (&offsets, self.selection) |*offset, end| offset.* = self.characterStartAtOrBefore(end -| self.text_start);
        return offsets;
    }

    pub fn isConcealed(self: *const TextSession) bool {
        return self.hints.concealed or self.purpose == .password or self.purpose == .pin;
    }

    pub fn capitalization(self: *const TextSession) zui.TextHints.Capitalize {
        if (self.isConcealed()) return .none;
        return switch (self.purpose) {
            .text, .multiline, .name, .search, .address => self.hints.capitalize,
            .email, .url, .phone, .number, .decimal, .pin, .password, .date, .time, .one_time_code => .none,
        };
    }

    /// False when the input method must forget what it knew of `other`.
    pub fn continues(self: *const TextSession, other: *const TextSession) bool {
        return self.field == other.field and self.isConcealed() == other.isConcealed();
    }

    pub fn showsSameTextAs(self: *const TextSession, other: *const TextSession) bool {
        return std.mem.eql(u8, self.text(), other.text()) and std.meta.eql(self.selectionInText(), other.selectionInText());
    }

    pub fn composition(self: *const TextSession, preedit: Preedit, at: zui.Instant) zui.Composition {
        return .{ .field = self.field, .text = preedit.text, .caret = preedit.caret, .target = preedit.target, .at = at };
    }

    /// Deletes up to so many bytes on each side of the selection, taking back
    /// text typed since the last frame first.
    pub fn deleteAroundSelection(self: *TextSession, inbox: *Inbox, bytes_before: usize, bytes_after: usize, at: zui.Instant) void {
        var bytes_before_typed = bytes_before;
        while (bytes_before_typed > 0) bytes_before_typed -|= inbox.takeBackTypedCharacter() orelse break;
        const selection = self.selectionInText();
        const low = @min(selection[0], selection[1]);
        const high = @max(selection[0], selection[1]);
        self.delete(inbox, high, high +| bytes_after, at);
        self.delete(inbox, low -| bytes_before_typed, low, at);
    }

    /// Deletes `count` characters from `first`, counted from the selection's
    /// active end: -2 and 2 are the two before it.
    pub fn deleteCharacters(self: *TextSession, inbox: *Inbox, first: i32, count: u32, at: zui.Instant) void {
        var start: i64 = first;
        const end = start + count;
        if (end >= 0) while (start < 0) : (start += 1) {
            _ = inbox.takeBackTypedCharacter() orelse break;
        };
        const active = self.selectionInText()[1];
        self.delete(inbox, self.offsetByCharacters(active, start), self.offsetByCharacters(active, end), at);
    }

    /// Deletes `range`, in the field's text, and leaves the caret there for
    /// the text that takes its place.
    pub fn deleteForReplacement(self: *TextSession, inbox: *Inbox, range: [2]u32, at: zui.Instant) void {
        self.selection = .{ range[0], range[0] };
        self.delete(inbox, range[0] -| self.text_start, range[1] -| self.text_start, at);
    }

    fn delete(self: *TextSession, inbox: *Inbox, requested_start: usize, requested_end: usize, at: zui.Instant) void {
        const start = self.characterStartAtOrBefore(requested_start);
        const end = self.characterStartAtOrBefore(requested_end);
        if (start >= end) return;
        const replace: [2]u32 = .{ self.text_start + @as(u32, @intCast(start)), self.text_start + @as(u32, @intCast(end)) };
        for (&self.selection) |*offset| {
            if (offset.* > replace[0]) offset.* = @max(offset.*, replace[1]) - (replace[1] - replace[0]);
        }
        std.mem.copyForwards(u8, self.text_buffer[start..], self.text_buffer[end..self.text_len]);
        self.text_len -= end - start;
        inbox.pushBeforeTypedText(.{ .text_edit = .{ .field = self.field, .revision = self.revision, .replace = replace, .text = "", .selection = self.selection, .at = at } });
    }

    fn characterStartAtOrBefore(self: *const TextSession, offset: usize) usize {
        var start = @min(offset, self.text_len);
        while (start > 0 and start < self.text_len and isContinuation(self.text_buffer[start])) start -= 1;
        return start;
    }

    fn offsetByCharacters(self: *const TextSession, from: usize, characters: i64) usize {
        var offset = from;
        var remaining = characters;
        while (remaining < 0 and offset > 0) : (remaining += 1) offset = self.characterStartAtOrBefore(offset - 1);
        while (remaining > 0 and offset < self.text_len) : (remaining -= 1) {
            offset += 1;
            while (offset < self.text_len and isContinuation(self.text_buffer[offset])) offset += 1;
        }
        return offset;
    }
};

fn isContinuation(byte: u8) bool {
    return byte & 0xC0 == 0x80;
}

const testing = std.testing;

fn sessionAround(surrounding: []const u8, selection: [2]u32) TextSession {
    return .of(.{ .field = 7, .caret = .{}, .surrounding = surrounding, .surrounding_start = 100, .selection = selection, .revision = 3 });
}

fn expectEdit(expected_replace: [2]u32, expected_selection: [2]u32, event: zui.Event) !void {
    try testing.expectEqual(@as(u64, 7), event.text_edit.field);
    try testing.expectEqual(@as(u32, 3), event.text_edit.revision);
    try testing.expectEqual(expected_replace, event.text_edit.replace);
    try testing.expectEqual(expected_selection, event.text_edit.selection.?);
    try testing.expectEqualStrings("", event.text_edit.text);
}

test "a deletion in bytes is an edit of the field's text, and the next counts from what it left" {
    var session = sessionAround("a\u{e9}bc", .{ 103, 103 });
    var inbox: Inbox = .{};
    session.deleteAroundSelection(&inbox, 2, 0, .zero);
    try expectEdit(.{ 101, 103 }, .{ 101, 101 }, inbox.events[0]);
    session.deleteAroundSelection(&inbox, 9, 1, .zero);
    try expectEdit(.{ 101, 102 }, .{ 101, 101 }, inbox.events[1]);
    try expectEdit(.{ 100, 101 }, .{ 100, 100 }, inbox.events[2]);
    try testing.expectEqualStrings("c", session.text());
}

test "a deletion around a selection keeps the selected text" {
    var session = sessionAround("abcdef", .{ 104, 102 });
    var inbox: Inbox = .{};
    session.deleteAroundSelection(&inbox, 1, 1, .zero);
    try expectEdit(.{ 104, 105 }, .{ 104, 102 }, inbox.events[0]);
    try expectEdit(.{ 101, 102 }, .{ 103, 101 }, inbox.events[1]);
    try testing.expectEqualStrings("acdf", session.text());
}

test "a deletion in characters may start before the caret, reach past it, or leave a gap" {
    var session = sessionAround("\u{4f60}\u{597d}xy", .{ 106, 106 });
    var inbox: Inbox = .{};
    session.deleteCharacters(&inbox, -2, 1, .zero);
    try expectEdit(.{ 100, 103 }, .{ 103, 103 }, inbox.events[0]);
    session.deleteCharacters(&inbox, -1, 2, .zero);
    try expectEdit(.{ 100, 104 }, .{ 100, 100 }, inbox.events[1]);
    session.deleteCharacters(&inbox, -5, 5, .zero);
    try testing.expectEqual(@as(usize, 2), inbox.event_count);
    try testing.expectEqualStrings("y", session.text());
}

test "a range deleted for its replacement leaves the caret where it was, wherever the caret stood" {
    var session = sessionAround("abcdef", .{ 106, 106 });
    var inbox: Inbox = .{};
    session.deleteForReplacement(&inbox, .{ 101, 103 }, .zero);
    try expectEdit(.{ 101, 103 }, .{ 101, 101 }, inbox.events[0]);
    try testing.expectEqualStrings("adef", session.text());
}

test "a deletion takes back text typed since the last frame before it reaches into the field" {
    var session = sessionAround("ab", .{ 102, 102 });
    var inbox: Inbox = .{};
    inbox.pushText("x\u{e9}");
    inbox.push(.{ .key_up = .{ .key = .e, .at = .zero } });
    session.deleteAroundSelection(&inbox, 2, 0, .zero);
    try testing.expectEqualStrings("x", inbox.events[0].text);
    try testing.expectEqual(@as(usize, 2), inbox.event_count);
    session.deleteCharacters(&inbox, -2, 2, .zero);
    try testing.expectEqualStrings("", inbox.events[0].text);
    try expectEdit(.{ 101, 102 }, .{ 101, 101 }, inbox.events[2]);
}

test "a deletion after the caret goes ahead of text typed since the last frame" {
    var session = sessionAround("ab", .{ 101, 101 });
    var inbox: Inbox = .{};
    inbox.pushText("x");
    session.deleteAroundSelection(&inbox, 0, 1, .zero);
    try expectEdit(.{ 101, 102 }, .{ 101, 101 }, inbox.events[0]);
    try testing.expectEqualStrings("x", inbox.events[1].text);
}

test "a concealed field, and text that is not UTF-8 or holds a 0 byte, give the input method nothing" {
    const concealed: TextSession = .of(.{ .caret = .{}, .surrounding = "secret", .selection = .{ 6, 6 }, .purpose = .password });
    try testing.expectEqualStrings("", concealed.text());
    try testing.expectEqual([2]usize{ 0, 0 }, concealed.selectionInText());
    for ([_][]const u8{ "a\xff", "a\x00b" }) |unsendable| try testing.expectEqualStrings("", sessionAround(unsendable, .{ 101, 101 }).text());
}

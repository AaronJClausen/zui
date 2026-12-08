const std = @import("std");
const zui = @import("zui");
const wayland = @import("wayland.zig");
const TextSession = @import("../shared/text_session.zig").TextSession;
const Proxy = wayland.Proxy;

pub const TextInput = struct {
    proxy: ?*Proxy = null,
    /// The compositor ignores requests sent without text-input focus.
    entered: bool = false,
    /// Null when disabled. Enter and leave reset the compositor's state, so also this.
    committed_caret: ?CursorRectangle = null,
    committed_session: TextSession = .{},
    commits: u32 = 0,
    requests_sent: u32 = 0,

    pending_commit: Text = .{},
    pending_preedit: Preedit = .{},
    pending_deletion: Deletion = .{},
    preedit: Preedit = .{},
    pending_left_out_bytes: u32 = 0,

    /// The most a Wayland message carries.
    pub const text_capacity = 4096;

    pub const CursorRectangle = struct {
        x: i32,
        y: i32,
        width: i32,
        height: i32,

        pub fn covering(caret: zui.Rect, surface_coordinates_per_unit: f32) CursorRectangle {
            const left = surfaceCoordinate(@floor(caret.x * surface_coordinates_per_unit));
            const top = surfaceCoordinate(@floor(caret.y * surface_coordinates_per_unit));
            const right = surfaceCoordinate(@ceil((caret.x + caret.width) * surface_coordinates_per_unit));
            const bottom = surfaceCoordinate(@ceil((caret.y + caret.height) * surface_coordinates_per_unit));
            return .{ .x = left, .y = top, .width = @max(1, right - left), .height = @max(1, bottom - top) };
        }

        fn surfaceCoordinate(value: f32) i32 {
            const farthest = 1 << 30;
            return @intFromFloat(std.math.clamp(value, -farthest, farthest));
        }
    };

    pub const Text = struct {
        bytes: [text_capacity]u8 = undefined,
        len: usize = 0,

        pub fn slice(self: *const Text) []const u8 {
            return self.bytes[0..self.len];
        }

        pub fn set(self: *Text, utf8: []const u8) u32 {
            if (utf8.len > text_capacity) {
                self.len = 0;
                return @intCast(utf8.len);
            }
            @memcpy(self.bytes[0..utf8.len], utf8);
            self.len = utf8.len;
            return 0;
        }
    };

    /// The cursor is in bytes into `text`. Both ends are -1 to hide it.
    pub const Preedit = struct {
        text: Text = .{},
        cursor_begin: i32 = 0,
        cursor_end: i32 = 0,

        /// A cursor that spans text marks the clause being converted.
        fn shown(self: *const Preedit) TextSession.Preedit {
            const text = self.text.slice();
            const end: u32 = @intCast(text.len);
            if (self.cursor_begin < 0 or self.cursor_end < 0) return .{ .text = text, .caret = end };
            const cursor: [2]u32 = .{ @min(@as(u32, @intCast(self.cursor_begin)), end), @min(@as(u32, @intCast(self.cursor_end)), end) };
            return .{
                .text = text,
                .caret = cursor[1],
                .target = if (cursor[0] == cursor[1]) .{ 0, 0 } else .{ @min(cursor[0], cursor[1]), @max(cursor[0], cursor[1]) },
            };
        }

        fn eql(self: *const Preedit, other: *const Preedit) bool {
            return self.cursor_begin == other.cursor_begin and self.cursor_end == other.cursor_end and std.mem.eql(u8, self.text.slice(), other.text.slice());
        }
    };

    /// In bytes on each side of the selection.
    pub const Deletion = struct { before: u32 = 0, after: u32 = 0 };

    /// To deliver in the order of the fields. The text is valid until the next
    /// event.
    pub const Applied = struct {
        deletion: Deletion,
        committed_text: []const u8,
        /// Null when the field already shows it, as none after committed text.
        preedit: ?TextSession.Preedit,
        left_out_bytes: u32,
    };

    pub const ChangeCause = enum(u32) { input_method, other };

    pub const Wanted = struct { session: *const TextSession, caret: CursorRectangle };

    pub const ContentType = struct {
        hints: Hints,
        purpose: Purpose,

        pub const Purpose = enum(u32) { normal = 0, digits = 2, number = 3, phone = 4, url = 5, email = 6, name = 7, password = 8, pin = 9, date = 10, time = 11 };

        pub const Hints = packed struct(u32) {
            completion: bool = false,
            spellcheck: bool = false,
            auto_capitalization: bool = false,
            lowercase: bool = false,
            uppercase: bool = false,
            titlecase: bool = false,
            hidden_text: bool = false,
            sensitive_data: bool = false,
            latin: bool = false,
            multiline: bool = false,
            _: u22 = 0,
        };

        pub fn of(session: *const TextSession) ContentType {
            const concealed = session.isConcealed();
            const capitalize = session.capitalization();
            return .{
                .hints = .{
                    .completion = session.hints.predict and !concealed,
                    .spellcheck = session.hints.spellcheck and !concealed,
                    .auto_capitalization = capitalize == .sentences,
                    .uppercase = capitalize == .characters,
                    .titlecase = capitalize == .words,
                    .hidden_text = concealed,
                    .sensitive_data = concealed,
                    .multiline = session.purpose == .multiline,
                },
                .purpose = switch (session.purpose) {
                    .text, .multiline, .search, .address => .normal,
                    .name => .name,
                    .email => .email,
                    .url => .url,
                    .phone => .phone,
                    .number, .one_time_code => .digits,
                    .decimal => .number,
                    .pin => .pin,
                    .password => .password,
                    .date => .date,
                    .time => .time,
                },
            };
        }
    };

    pub fn open(self: *TextInput, manager: *Proxy, seat: *Proxy) ?*Proxy {
        self.proxy = wayland.create(manager, wayland.text_input_manager_get_text_input, &wayland.text_input_interface, 1, .{ wayland.no_id, seat });
        return self.proxy;
    }

    pub fn deinit(self: *TextInput) void {
        if (self.proxy) |proxy| wayland.destroy(proxy, wayland.text_input_destroy);
        self.proxy = null;
    }

    /// `change_cause` is what changed the field's text since the last call.
    pub fn apply(self: *TextInput, wanted: ?Wanted, change_cause: ChangeCause) void {
        if (!self.entered) return;
        const requested = wanted orelse {
            if (self.committed_caret == null) return;
            self.committed_caret = null;
            self.send(wayland.text_input_disable, .{});
            self.forgetComposition();
            return self.commit();
        };
        const session = requested.session;
        const enables = self.committed_caret == null or !session.continues(&self.committed_session);
        const sent_before = self.requests_sent;
        if (enables) {
            self.send(wayland.text_input_enable, .{});
            self.forgetComposition();
        }
        if (!session.isConcealed() and (enables or !session.showsSameTextAs(&self.committed_session))) {
            self.sendSurroundingText(session);
            if (!enables) self.send(wayland.text_input_set_text_change_cause, .{@intFromEnum(change_cause)});
        }
        const content_type: ContentType = .of(session);
        if (enables or !std.meta.eql(content_type, ContentType.of(&self.committed_session))) {
            self.send(wayland.text_input_set_content_type, .{ @as(u32, @bitCast(content_type.hints)), @intFromEnum(content_type.purpose) });
        }
        const caret = requested.caret;
        if (enables or !std.meta.eql(self.committed_caret, @as(?CursorRectangle, caret))) {
            self.send(wayland.text_input_set_cursor_rectangle, .{ caret.x, caret.y, caret.width, caret.height });
        }
        if (self.requests_sent == sent_before) return;
        self.committed_caret = caret;
        self.committed_session = session.*;
        self.commit();
    }

    fn sendSurroundingText(self: *TextInput, session: *const TextSession) void {
        var text: [TextSession.text_capacity:0]u8 = undefined;
        @memcpy(text[0..session.text_len], session.text());
        text[session.text_len] = 0;
        const selection = session.selectionInText();
        self.send(wayland.text_input_set_surrounding_text, .{ @as([*:0]const u8, &text), @as(i32, @intCast(selection[1])), @as(i32, @intCast(selection[0])) });
    }

    fn commit(self: *TextInput) void {
        self.send(wayland.text_input_commit, .{});
        self.commits +%= 1;
    }

    pub fn onEnter(self: *TextInput) void {
        self.entered = true;
        self.committed_caret = null;
    }

    pub fn onLeave(self: *TextInput) void {
        self.entered = false;
        self.committed_caret = null;
        self.forgetComposition();
    }

    pub fn onPreeditString(self: *TextInput, utf8: ?[]const u8, cursor_begin: i32, cursor_end: i32) void {
        self.pending_left_out_bytes +|= self.pending_preedit.text.set(utf8 orelse "");
        self.pending_preedit.cursor_begin = cursor_begin;
        self.pending_preedit.cursor_end = cursor_end;
    }

    pub fn onCommitString(self: *TextInput, utf8: ?[]const u8) void {
        self.pending_left_out_bytes +|= self.pending_commit.set(utf8 orelse "");
    }

    pub fn onDeleteSurroundingText(self: *TextInput, bytes_before: u32, bytes_after: u32) void {
        self.pending_deletion = .{ .before = bytes_before, .after = bytes_after };
    }

    pub fn onDone(self: *TextInput) Applied {
        const committed_text = self.pending_commit.slice();
        const shown: TextSession.Preedit = if (committed_text.len > 0) .{} else self.preedit.shown();
        const changed = if (shown.text.len == 0) self.pending_preedit.text.len > 0 else !self.preedit.eql(&self.pending_preedit);
        self.preedit = self.pending_preedit;
        self.pending_preedit = .{};
        const applied: Applied = .{
            .deletion = self.pending_deletion,
            .committed_text = committed_text,
            .preedit = if (changed) self.preedit.shown() else null,
            .left_out_bytes = self.pending_left_out_bytes,
        };
        self.pending_deletion = .{};
        self.pending_commit.len = 0;
        self.pending_left_out_bytes = 0;
        return applied;
    }

    pub fn preeditText(self: *const TextInput) []const u8 {
        return self.preedit.text.slice();
    }

    fn forgetComposition(self: *TextInput) void {
        self.pending_commit.len = 0;
        self.pending_preedit = .{};
        self.pending_deletion = .{};
        self.preedit = .{};
        self.pending_left_out_bytes = 0;
    }

    fn send(self: *TextInput, opcode: u32, arguments: anytype) void {
        self.requests_sent += 1;
        if (self.proxy) |proxy| wayland.send(proxy, opcode, arguments);
    }
};

test "a caret's rectangle covers it in whole surface coordinates, and is never empty" {
    const covered: TextInput.CursorRectangle = .covering(.{ .x = 10, .y = 20, .width = 0.5, .height = 16 }, 1.25);
    try std.testing.expectEqual(TextInput.CursorRectangle{ .x = 12, .y = 25, .width = 2, .height = 20 }, covered);
    const empty: TextInput.CursorRectangle = .covering(.{ .x = 4, .y = 4 }, 1);
    try std.testing.expectEqual(TextInput.CursorRectangle{ .x = 4, .y = 4, .width = 1, .height = 1 }, empty);
}

test "a commit string that does not fit is left out whole and counted" {
    var text_input: TextInput = .{};
    var too_long: [TextInput.text_capacity + 1]u8 = @splat('a');
    text_input.onCommitString(&too_long);
    const applied = text_input.onDone();
    try std.testing.expectEqualStrings("", applied.committed_text);
    try std.testing.expectEqual(@as(u32, too_long.len), applied.left_out_bytes);
}

test "what a field is for gives its content type: no capitals in an email, nothing offered or learned in a password" {
    const email: TextInput.ContentType = .of(&.{ .purpose = .email });
    try std.testing.expectEqual(TextInput.ContentType.Purpose.email, email.purpose);
    try std.testing.expectEqual(TextInput.ContentType.Hints{ .completion = true, .spellcheck = true }, email.hints);
    const password: TextInput.ContentType = .of(&.{ .purpose = .password });
    try std.testing.expectEqual(TextInput.ContentType.Purpose.password, password.purpose);
    try std.testing.expectEqual(TextInput.ContentType.Hints{ .hidden_text = true, .sensitive_data = true }, password.hints);
    const notes: TextInput.ContentType = .of(&.{ .purpose = .multiline, .hints = .{ .predict = false, .capitalize = .words } });
    try std.testing.expectEqual(TextInput.ContentType.Hints{ .spellcheck = true, .titlecase = true, .multiline = true }, notes.hints);
}

test "a preedit is reported when it changes or text was committed before it, a cursor that spans text as the clause being converted" {
    var text_input: TextInput = .{};
    text_input.onPreeditString("kana", 4, 1);
    const first = text_input.onDone().preedit.?;
    try std.testing.expectEqualStrings("kana", first.text);
    try std.testing.expectEqual(@as(u32, 1), first.caret);
    try std.testing.expectEqual([2]u32{ 1, 4 }, first.target);
    text_input.onPreeditString("kana", 4, 1);
    try std.testing.expectEqual(null, text_input.onDone().preedit);
    text_input.onCommitString("x");
    text_input.onPreeditString("kana", -1, -1);
    const hidden_cursor = text_input.onDone().preedit.?;
    try std.testing.expectEqual(@as(u32, 4), hidden_cursor.caret);
    try std.testing.expectEqual([2]u32{ 0, 0 }, hidden_cursor.target);
    text_input.onDeleteSurroundingText(2, 1);
    const ended = text_input.onDone();
    try std.testing.expectEqualStrings("", ended.preedit.?.text);
    try std.testing.expectEqual(TextInput.Deletion{ .before = 2, .after = 1 }, ended.deletion);
    try std.testing.expectEqual(TextInput.Deletion{}, text_input.onDone().deletion);
}

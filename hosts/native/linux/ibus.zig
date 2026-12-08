const std = @import("std");
const zui = @import("zui");
const linux = std.os.linux;
const dbus = @import("dbus.zig");
const keyboard = @import("keyboard.zig");
const text_input = @import("text_input.zig");
const BoundedText = @import("services.zig").BoundedText;
const TextSession = @import("../shared/text_session.zig").TextSession;

const bus_service: dbus.Header = .{ .type = .method_call, .destination = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus" };

/// Serves clients that cannot reach the input method's own bus.
pub const portal = struct {
    pub const service = "org.freedesktop.portal.IBus";
    pub const path = "/org/freedesktop/IBus";
    pub const interface = "org.freedesktop.IBus.Portal";
    const owner_changed_rule = "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" ++ service ++ "'";
};

pub const context_interface = "org.freedesktop.IBus.InputContext";
const context_signals_rule_start = "type='signal',interface='" ++ context_interface ++ "',path='";
const client_name = "zui";

pub const capabilities: u32 = capability_preedit_text | capability_focus | capability_surrounding_text;
const capability_preedit_text: u32 = 1 << 0;
const capability_focus: u32 = 1 << 3;
const capability_surrounding_text: u32 = 1 << 5;
pub const properties_interface = "org.freedesktop.DBus.Properties";
/// Marks a release. The other bits of a key's state are X's modifier mask.
pub const release_mask: u32 = 1 << 30;

pub const HeldKey = struct {
    window: zui.WindowId,
    event: zui.Event,
    pressed_key: ?keyboard.PressedKey,
    keysym: u32,
    evdev_code: u32,
    state: u32,
};

pub const ForwardedKey = struct {
    keysym: u32,
    evdev_code: u32,
    state: u32,

    pub fn isRelease(self: ForwardedKey) bool {
        return self.state & release_mask != 0;
    }
};

/// Characters from the caret: -1 and 1 are the one before it.
pub const Deletion = struct { first: i32, count: u32 };

pub const ContentType = struct {
    purpose: Purpose,
    hints: Hints,

    pub const Purpose = enum(u32) { free_form = 0, digits = 2, number = 3, phone = 4, url = 5, email = 6, name = 7, password = 8, pin = 9 };

    pub const Hints = packed struct(u32) {
        spellcheck: bool = false,
        no_spellcheck: bool = false,
        word_completion: bool = false,
        lowercase: bool = false,
        uppercase_characters: bool = false,
        uppercase_words: bool = false,
        uppercase_sentences: bool = false,
        _unused: u4 = 0,
        private: bool = false,
        _: u20 = 0,
    };

    pub fn of(session: *const TextSession) ContentType {
        const concealed = session.isConcealed();
        const spellcheck = session.hints.spellcheck and !concealed;
        const capitalize = session.capitalization();
        return .{
            .purpose = switch (session.purpose) {
                .text, .multiline, .search, .address, .date, .time => .free_form,
                .name => .name,
                .email => .email,
                .url => .url,
                .phone => .phone,
                .number, .one_time_code => .digits,
                .decimal => .number,
                .pin => .pin,
                .password => .password,
            },
            .hints = .{
                .spellcheck = spellcheck,
                .no_spellcheck = !spellcheck,
                .word_completion = session.hints.predict and !concealed,
                .uppercase_characters = capitalize == .characters,
                .uppercase_words = capitalize == .words,
                .uppercase_sentences = capitalize == .sentences,
                .private = concealed,
            },
        };
    }
};

pub const InputContext = struct {
    bus: dbus.Connection = .{},
    phase: Phase = .closed,
    create_serial: u32 = 0,
    /// Signals for the context from any other connection are ignored.
    input_method_name: BoundedText(name_capacity) = .{},
    path: BoundedText(path_capacity) = .{},
    wanted_caret: ?CursorRectangle = null,
    focused: bool = false,
    sent_caret: ?CursorRectangle = null,
    wanted_session: ?TextSession = null,
    /// Null after each loss of focus.
    sent_session: ?TextSession = null,
    input_method_responsive: bool = true,
    held: [held_capacity]Held = undefined,
    held_count: usize = 0,
    held_text: [held_text_capacity]u8 = undefined,
    held_text_len: usize = 0,
    preedit: text_input.TextInput.Text = .{},
    preedit_caret: u32 = 0,
    preedit_target: [2]u32 = .{ 0, 0 },
    preedit_visible: bool = false,
    left_out_events: u32 = 0,
    left_out_bytes: u32 = 0,
    message_body: [message_body_capacity]u8 = undefined,
    requests_sent: u32 = 0,

    pub const Phase = enum {
        closed,
        creating,
        ready,
    };

    pub const CursorRectangle = text_input.TextInput.CursorRectangle;

    pub const held_capacity = 64;
    pub const held_text_capacity = 4 * 1024;
    /// fcitx5 took at most 1.7 ms over 100 keys.
    pub const answer_bound_ns = 100 * std.time.ns_per_ms;
    const name_capacity = 255;
    const path_capacity = 255;
    const message_body_capacity = TextSession.text_capacity + 512;
    const send_timeout_ns = 100 * std.time.ns_per_ms;

    const Held = struct {
        entry: Entry,
        held_at: zui.Instant,
    };

    const Entry = union(enum) {
        key: struct { key: HeldKey, serial: u32, answer: Answer },
        commit: struct { window: zui.WindowId, text: HeldText },
        preedit: struct { window: zui.WindowId, text: HeldText, caret: u32, target: [2]u32 },
        deletion: struct { window: zui.WindowId, deletion: Deletion },
        forwarded: struct { window: zui.WindowId, key: ForwardedKey },
    };

    const HeldText = struct { start: usize, len: usize };

    const Answer = enum { awaited, consumed, not_consumed };

    pub fn open(self: *InputContext, io: std.Io, address: []const u8, deadline: zui.Instant) void {
        self.* = .{};
        self.connect(io, address, deadline) catch self.close();
    }

    fn connect(self: *InputContext, io: std.Io, address: []const u8, deadline: zui.Instant) !void {
        try self.bus.open(io, address, deadline);
        var hello = bus_service;
        hello.member = "Hello";
        _ = try self.bus.send(io, hello, "", deadline);
        try self.changeMatch(io, "AddMatch", &.{portal.owner_changed_rule}, deadline);
        try self.createContext(io, deadline);
    }

    fn createContext(self: *InputContext, io: std.Io, deadline: zui.Instant) !void {
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        body.string(client_name);
        self.create_serial = try self.bus.send(io, .{
            .type = .method_call,
            // Do not start an input method for one window.
            .flags = .{ .no_auto_start = true },
            .destination = portal.service,
            .path = portal.path,
            .interface = portal.interface,
            .member = "CreateInputContext",
            .signature = "s",
        }, body.buffer[0..body.len], deadline);
        self.phase = .creating;
    }

    pub fn close(self: *InputContext) void {
        self.bus.close();
        self.phase = .closed;
        self.forgetSentFocus();
    }

    fn forgetSentFocus(self: *InputContext) void {
        self.focused = false;
        self.sent_caret = null;
        self.sent_session = null;
    }

    pub fn descriptor(self: *const InputContext) i32 {
        return self.bus.fd;
    }

    /// Valid until the next `receive` or loss of focus.
    pub fn preeditText(self: *const InputContext) []const u8 {
        return if (self.preedit_visible) self.preedit.slice() else "";
    }

    fn shownPreedit(self: *const InputContext) TextSession.Preedit {
        if (!self.preedit_visible) return .{};
        return .{ .text = self.preedit.slice(), .caret = self.preedit_caret, .target = self.preedit_target };
    }

    /// `caret` is in root coordinates.
    pub fn sendFocusAndCaretChanges(self: *InputContext, io: std.Io, caret: ?CursorRectangle) void {
        self.wanted_caret = caret;
        self.apply(io);
    }

    pub fn sendSessionChanges(self: *InputContext, io: std.Io, session: *const TextSession, caret: CursorRectangle) void {
        self.wanted_session = session.*;
        self.sendFocusAndCaretChanges(io, caret);
    }

    fn apply(self: *InputContext, io: std.Io) void {
        if (self.phase != .ready) return;
        const caret = self.wanted_caret orelse {
            if (self.focused) {
                self.forgetSentFocus();
                self.forgetComposition();
                self.sendToContext(io, "FocusOut", "", "");
            }
            return;
        };
        if (!self.focused) {
            self.focused = true;
            self.sendToContext(io, "FocusIn", "", "");
        }
        if (self.wanted_session) |*session| self.applySession(io, session);
        if (self.sent_caret) |sent| if (std.meta.eql(sent, caret)) return;
        self.sent_caret = caret;
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        body.int32(caret.x);
        body.int32(caret.y);
        body.int32(caret.width);
        body.int32(caret.height);
        self.sendToContext(io, "SetCursorLocation", "iiii", body.buffer[0..body.len]);
    }

    fn applySession(self: *InputContext, io: std.Io, session: *const TextSession) void {
        const sent = self.sent_session;
        self.sent_session = session.*;
        const continues = if (sent) |*last| session.continues(last) else false;
        if (sent != null and !continues) {
            self.forgetComposition();
            self.sendToContext(io, "Reset", "", "");
        }
        const content_type: ContentType = .of(session);
        if (!continues or !std.meta.eql(content_type, ContentType.of(&sent.?))) self.sendContentType(io, content_type);
        if (!continues or !session.showsSameTextAs(&sent.?)) self.sendSurroundingText(io, session);
    }

    fn sendContentType(self: *InputContext, io: std.Io, content_type: ContentType) void {
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        body.string(context_interface);
        body.string("ContentType");
        body.signature("(uu)");
        body.beginStruct();
        body.uint32(@intFromEnum(content_type.purpose));
        body.uint32(@bitCast(content_type.hints));
        var header = self.contextCall("Set", "ssv", true);
        header.interface = properties_interface;
        _ = self.send(io, header, body.buffer[0..body.len]);
    }

    fn sendSurroundingText(self: *InputContext, io: std.Io, session: *const TextSession) void {
        const text = session.text();
        const selection = session.selectionInText();
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        writeText(&body, text);
        body.uint32(characterCount(text[0..selection[1]]));
        body.uint32(characterCount(text[0..selection[0]]));
        self.sendToContext(io, "SetSurroundingText", "vuu", body.buffer[0..body.len]);
    }

    fn forgetComposition(self: *InputContext) void {
        self.preedit.len = 0;
        self.preedit_caret = 0;
        self.preedit_target = .{ 0, 0 };
        self.preedit_visible = false;
    }

    pub fn takeKey(self: *InputContext, io: std.Io, key: HeldKey, now: zui.Instant, listener: anytype) void {
        const sends = self.phase == .ready and self.focused and self.input_method_responsive;
        if (!sends and self.held_count == 0) return listener.onKeyAnswered(&key, true);
        if (self.held_count == held_capacity) {
            self.left_out_events +|= 1;
            return self.reportLeftOut(listener);
        }
        var answer: Answer = .not_consumed;
        var serial: u32 = 0;
        if (sends) {
            var body: dbus.Writer = .{ .buffer = &self.message_body };
            body.uint32(key.keysym);
            body.uint32(key.evdev_code);
            body.uint32(key.state);
            if (self.send(io, self.contextCall("ProcessKeyEvent", "uuu", false), body.buffer[0..body.len])) |sent| {
                serial = sent;
                answer = .awaited;
            }
        }
        self.hold(.{ .key = .{ .key = key, .serial = serial, .answer = answer } }, now);
        self.deliverAnswered(listener);
    }

    fn hold(self: *InputContext, entry: Entry, now: zui.Instant) void {
        self.held[self.held_count] = .{ .entry = entry, .held_at = now };
        self.held_count += 1;
    }

    pub fn heldKeysDueAt(self: *const InputContext) ?zui.Instant {
        if (self.held_count == 0) return null;
        const oldest = self.held[0];
        return if (self.oldestHeldIsAwaited()) oldest.held_at.addNanoseconds(answer_bound_ns) else oldest.held_at;
    }

    fn oldestHeldIsAwaited(self: *const InputContext) bool {
        if (self.held_count == 0) return false;
        const oldest = self.held[0].entry;
        return oldest == .key and oldest.key.answer == .awaited;
    }

    pub fn expire(self: *InputContext, now: zui.Instant, listener: anytype) void {
        const due_at = self.heldKeysDueAt() orelse return;
        if (now.isBefore(due_at)) return;
        if (self.oldestHeldIsAwaited()) {
            self.input_method_responsive = false;
            self.answerAwaitedAsNotConsumed();
        }
        self.deliverAnswered(listener);
    }

    fn answerAwaitedAsNotConsumed(self: *InputContext) void {
        for (self.held[0..self.held_count]) |*held| switch (held.entry) {
            .key => |*key| if (key.answer == .awaited) {
                key.answer = .not_consumed;
            },
            else => {},
        };
    }

    fn deliverAnswered(self: *InputContext, listener: anytype) void {
        var delivered: usize = 0;
        while (delivered < self.held_count) : (delivered += 1) {
            switch (self.held[delivered].entry) {
                .key => |key| switch (key.answer) {
                    .awaited => break,
                    .consumed => listener.onKeyAnswered(&key.key, false),
                    .not_consumed => listener.onKeyAnswered(&key.key, true),
                },
                .commit => |commit_held| listener.onCommittedText(commit_held.window, self.heldText(commit_held.text)),
                .preedit => |preedit| listener.onPreedit(preedit.window, .{ .text = self.heldText(preedit.text), .caret = preedit.caret, .target = preedit.target }),
                .deletion => |deletion| listener.onDeletion(deletion.window, deletion.deletion),
                .forwarded => |forwarded| listener.onForwardedKey(forwarded.window, forwarded.key),
            }
        }
        std.mem.copyForwards(Held, self.held[0 .. self.held_count - delivered], self.held[delivered..self.held_count]);
        self.held_count -= delivered;
        if (self.held_count == 0) self.held_text_len = 0;
        self.reportLeftOut(listener);
    }

    fn heldText(self: *const InputContext, held: HeldText) []const u8 {
        return self.held_text[held.start..][0..held.len];
    }

    fn holdText(self: *InputContext, text: []const u8) ?HeldText {
        if (self.held_count == held_capacity or text.len > held_text_capacity - self.held_text_len) {
            self.left_out_bytes +|= std.math.lossyCast(u32, text.len);
            return null;
        }
        const held: HeldText = .{ .start = self.held_text_len, .len = text.len };
        @memcpy(self.held_text[held.start..][0..held.len], text);
        self.held_text_len += text.len;
        return held;
    }

    fn holdBehindLast(self: *InputContext, entry: Entry) void {
        self.hold(entry, self.held[self.held_count - 1].held_at);
    }

    /// The input method answers keys in order, so what it sends comes from the
    /// oldest held key. Null while none is held.
    fn windowOfOldestHeldKey(self: *const InputContext) ?zui.WindowId {
        for (self.held[0..self.held_count]) |held| if (held.entry == .key) return held.entry.key.key.window;
        return null;
    }

    fn reportLeftOut(self: *InputContext, listener: anytype) void {
        if (self.left_out_events == 0 and self.left_out_bytes == 0) return;
        listener.onLeftOut(self.left_out_events, self.left_out_bytes);
        self.left_out_events = 0;
        self.left_out_bytes = 0;
    }

    pub fn receive(self: *InputContext, io: std.Io, listener: anytype) void {
        if (!self.bus.isOpen()) return;
        var receiver: Receiver(@TypeOf(listener)) = .{ .context = self, .io = io, .listener = listener };
        self.bus.receive(&receiver) catch self.lose(listener);
    }

    fn Receiver(comptime Listener: type) type {
        return struct {
            context: *InputContext,
            io: std.Io,
            listener: Listener,

            pub fn onMessage(self: *@This(), message: dbus.Message) void {
                self.context.readMessage(self.io, message, self.listener);
            }

            pub fn onMessageTooLarge(self: *@This(), header: dbus.Header, len: usize) void {
                if (header.type == .signal and self.context.isFromContext(header) and std.mem.eql(u8, header.member orelse "", "CommitText")) {
                    self.context.left_out_bytes +|= std.math.lossyCast(u32, len);
                    self.context.reportLeftOut(self.listener);
                }
            }
        };
    }

    fn lose(self: *InputContext, listener: anytype) void {
        self.closeLeavingHeldKeysDue();
        self.deliverAnswered(listener);
    }

    fn closeLeavingHeldKeysDue(self: *InputContext) void {
        self.close();
        self.forgetComposition();
        self.answerAwaitedAsNotConsumed();
    }

    pub fn readMessage(self: *InputContext, io: std.Io, message: dbus.Message, listener: anytype) void {
        const header = message.header;
        var body = message.body;
        switch (header.type) {
            .method_return, .@"error" => {
                const reply_serial = header.reply_serial orelse return;
                if (self.phase == .creating and reply_serial == self.create_serial) return self.readCreated(io, header, &body);
                if (header.type == .method_return and std.mem.eql(u8, header.sender orelse "", self.input_method_name.slice())) self.input_method_responsive = true;
                self.readKeyAnswer(reply_serial, header, &body, listener);
            },
            .signal => {
                if (isSignal(header, "org.freedesktop.DBus", "NameOwnerChanged", "sss") and std.mem.eql(u8, header.sender orelse "", "org.freedesktop.DBus")) return self.readOwnerChanged(io, &body, listener) catch {};
                if (!self.isFromContext(header)) return;
                self.readContextSignal(header, &body, listener) catch {};
            },
            else => {},
        }
    }

    fn readCreated(self: *InputContext, io: std.Io, header: dbus.Header, body: *dbus.Reader) void {
        const path = if (header.type == .method_return and std.mem.eql(u8, header.signature, "o")) body.string() catch null else null;
        if (path == null or !self.path.set(path.?) or !self.input_method_name.set(header.sender orelse "")) {
            self.phase = .closed;
            return;
        }
        self.phase = .ready;
        self.forgetSentFocus();
        self.changeMatch(io, "AddMatch", &.{ context_signals_rule_start, self.path.slice(), "',sender='", self.input_method_name.slice(), "'" }, self.sendDeadline(io)) catch return self.close();
        var capability_body: dbus.Writer = .{ .buffer = &self.message_body };
        capability_body.uint32(capabilities);
        self.sendToContext(io, "SetCapabilities", "u", capability_body.buffer[0..capability_body.len]);
        self.apply(io);
    }

    fn readKeyAnswer(self: *InputContext, reply_serial: u32, header: dbus.Header, body: *dbus.Reader, listener: anytype) void {
        for (self.held[0..self.held_count]) |*held| switch (held.entry) {
            .key => |*key| if (key.answer == .awaited and key.serial == reply_serial) {
                const consumed = header.type == .method_return and std.mem.eql(u8, header.signature, "b") and (body.boolean() catch false);
                key.answer = if (consumed) .consumed else .not_consumed;
                return self.deliverAnswered(listener);
            },
            else => {},
        };
    }

    fn readOwnerChanged(self: *InputContext, io: std.Io, body: *dbus.Reader, listener: anytype) dbus.Reader.Error!void {
        if (!std.mem.eql(u8, try body.string(), portal.service)) return;
        _ = try body.string();
        const new_owner = try body.string();
        if (new_owner.len == 0) {
            if (self.phase == .closed) return;
            self.phase = .closed;
            self.forgetSentFocus();
            self.forgetComposition();
            self.answerAwaitedAsNotConsumed();
            self.deliverAnswered(listener);
        } else if (self.phase == .closed and self.bus.isOpen()) {
            self.input_method_responsive = true;
            self.createContext(io, self.sendDeadline(io)) catch self.lose(listener);
        }
    }

    fn isFromContext(self: *const InputContext, header: dbus.Header) bool {
        if (self.phase != .ready) return false;
        return std.mem.eql(u8, header.interface orelse "", context_interface) and
            std.mem.eql(u8, header.path orelse "", self.path.slice()) and
            std.mem.eql(u8, header.sender orelse "", self.input_method_name.slice());
    }

    fn readContextSignal(self: *InputContext, header: dbus.Header, body: *dbus.Reader, listener: anytype) dbus.Reader.Error!void {
        const member = header.member orelse return;
        const signature = header.signature;
        if (std.mem.eql(u8, member, "CommitText") and std.mem.eql(u8, signature, "v")) {
            const committed = try readText(body) orelse return;
            self.commit(committed.text, listener);
        } else if ((std.mem.eql(u8, member, "UpdatePreeditText") and std.mem.eql(u8, signature, "vub")) or
            (std.mem.eql(u8, member, "UpdatePreeditTextWithMode") and std.mem.eql(u8, signature, "vubu")))
        {
            const composing = try readText(body) orelse return;
            const cursor_characters = try body.uint32();
            self.preedit_visible = try body.boolean();
            self.left_out_bytes +|= self.preedit.set(composing.text);
            const preedit = self.preedit.slice();
            self.preedit_caret = byteOffsetOfCharacter(preedit, cursor_characters);
            for (&self.preedit_target, composing.highlighted_characters) |*offset, character| offset.* = byteOffsetOfCharacter(preedit, character);
            self.reportPreedit(listener);
        } else if (std.mem.eql(u8, member, "HidePreeditText") and signature.len == 0) {
            self.preedit_visible = false;
            self.reportPreedit(listener);
        } else if (std.mem.eql(u8, member, "ShowPreeditText") and signature.len == 0) {
            self.preedit_visible = true;
            self.reportPreedit(listener);
        } else if (std.mem.eql(u8, member, "DeleteSurroundingText") and std.mem.eql(u8, signature, "iu")) {
            const deletion: Deletion = .{ .first = @bitCast(try body.uint32()), .count = try body.uint32() };
            const window = self.windowOfOldestHeldKey() orelse return listener.onDeletion(null, deletion);
            if (self.held_count == held_capacity) {
                self.left_out_events +|= 1;
                return self.reportLeftOut(listener);
            }
            self.holdBehindLast(.{ .deletion = .{ .window = window, .deletion = deletion } });
        } else if (std.mem.eql(u8, member, "ForwardKeyEvent") and std.mem.eql(u8, signature, "uuu")) {
            const forwarded: ForwardedKey = .{ .keysym = try body.uint32(), .evdev_code = try body.uint32(), .state = try body.uint32() };
            const window = self.windowOfOldestHeldKey() orelse return listener.onForwardedKey(null, forwarded);
            if (self.held_count == held_capacity) {
                self.left_out_events +|= 1;
                return self.reportLeftOut(listener);
            }
            self.holdBehindLast(.{ .forwarded = .{ .window = window, .key = forwarded } });
        }
    }

    fn commit(self: *InputContext, committed: []const u8, listener: anytype) void {
        if (committed.len == 0) return;
        const window = self.windowOfOldestHeldKey() orelse return listener.onCommittedText(null, committed);
        const held = self.holdText(committed) orelse return self.reportLeftOut(listener);
        self.holdBehindLast(.{ .commit = .{ .window = window, .text = held } });
    }

    fn reportPreedit(self: *InputContext, listener: anytype) void {
        defer self.reportLeftOut(listener);
        const preedit = self.shownPreedit();
        const window = self.windowOfOldestHeldKey() orelse return listener.onPreedit(null, preedit);
        const held = self.holdText(preedit.text) orelse return;
        self.holdBehindLast(.{ .preedit = .{ .window = window, .text = held, .caret = preedit.caret, .target = preedit.target } });
    }

    fn contextCall(self: *const InputContext, member: []const u8, signature: []const u8, no_reply_expected: bool) dbus.Header {
        return .{
            .type = .method_call,
            .flags = .{ .no_reply_expected = no_reply_expected },
            .destination = self.input_method_name.slice(),
            .path = self.path.slice(),
            .interface = context_interface,
            .member = member,
            .signature = signature,
        };
    }

    fn sendToContext(self: *InputContext, io: std.Io, member: []const u8, signature: []const u8, body: []const u8) void {
        _ = self.send(io, self.contextCall(member, signature, true), body);
    }

    fn send(self: *InputContext, io: std.Io, header: dbus.Header, body: []const u8) ?u32 {
        self.requests_sent += 1;
        return self.bus.send(io, header, body, self.sendDeadline(io)) catch {
            self.closeLeavingHeldKeysDue();
            return null;
        };
    }

    fn sendDeadline(_: *const InputContext, io: std.Io) zui.Instant {
        return zui.Instant.fromTimestamp(std.Io.Timestamp.now(io, .awake)).addNanoseconds(send_timeout_ns);
    }

    fn changeMatch(self: *InputContext, io: std.Io, member: []const u8, rule_parts: []const []const u8, send_deadline: zui.Instant) !void {
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        body.stringOfParts(rule_parts);
        if (body.overflowed) return error.MessageTooLarge;
        var change = bus_service;
        change.member = member;
        change.signature = "s";
        change.flags.no_reply_expected = true;
        _ = try self.bus.send(io, change, body.buffer[0..body.len], send_deadline);
    }
};

pub const ReadText = struct {
    text: []const u8,
    /// What has a background of its own: the clause being converted.
    highlighted_characters: [2]u32,
};

pub fn readText(body: *dbus.Reader) dbus.Reader.Error!?ReadText {
    if (!try body.beginVariantStruct("(sa{sv}sv)")) return null;
    _ = try body.string();
    try body.skip("a{sv}");
    const text = try body.string();
    return .{ .text = text, .highlighted_characters = try readHighlight(body) };
}

fn readHighlight(body: *dbus.Reader) dbus.Reader.Error![2]u32 {
    var highlighted: [2]u32 = .{ 0, 0 };
    if (!try body.beginVariantStruct("(sa{sv}av)")) return highlighted;
    _ = try body.string();
    try body.skip("a{sv}");
    const attributes_end = try body.beginArray(1);
    while (body.position < attributes_end) {
        if (!try body.beginVariantStruct("(sa{sv}uuuu)")) continue;
        _ = try body.string();
        try body.skip("a{sv}");
        const kind = try body.uint32();
        _ = try body.uint32();
        const range: [2]u32 = .{ try body.uint32(), try body.uint32() };
        if (kind != background_attribute or range[0] >= range[1]) continue;
        highlighted = if (highlighted[0] == highlighted[1]) range else .{ @min(highlighted[0], range[0]), @max(highlighted[1], range[1]) };
    }
    return highlighted;
}

const background_attribute = 3;

fn characterCount(utf8: []const u8) u32 {
    return @intCast(std.unicode.utf8CountCodepoints(utf8) catch 0);
}

/// IBus counts characters, zui counts bytes.
fn byteOffsetOfCharacter(utf8: []const u8, character: u32) u32 {
    var characters: u32 = 0;
    var offset: usize = 0;
    while (offset < utf8.len and characters < character) : (characters += 1) {
        offset += std.unicode.utf8ByteSequenceLength(utf8[offset]) catch 1;
    }
    return @intCast(@min(offset, utf8.len));
}

fn isSignal(header: dbus.Header, interface: []const u8, member: []const u8, signature: []const u8) bool {
    return std.mem.eql(u8, header.interface orelse "", interface) and std.mem.eql(u8, header.member orelse "", member) and std.mem.eql(u8, header.signature, signature);
}

pub fn writeText(body: *dbus.Writer, text: []const u8) void {
    writeHighlightedText(body, text, null);
}

/// As an input method marks the clause it is converting.
pub fn writeHighlightedText(body: *dbus.Writer, text: []const u8, highlighted_characters: ?[2]u32) void {
    body.signature("(sa{sv}sv)");
    body.beginStruct();
    body.string("IBusText");
    const attachments = body.beginArray(8);
    body.endArray(attachments);
    body.string(text);
    body.signature("(sa{sv}av)");
    body.beginStruct();
    body.string("IBusAttrList");
    const attachments_of_attributes = body.beginArray(8);
    body.endArray(attachments_of_attributes);
    const attributes = body.beginArray(1);
    if (highlighted_characters) |range| {
        body.signature("(sa{sv}uuuu)");
        body.beginStruct();
        body.string("IBusAttribute");
        const attachments_of_attribute = body.beginArray(8);
        body.endArray(attachments_of_attribute);
        for ([_]u32{ background_attribute, 0xC8C8F0, range[0], range[1] }) |value| body.uint32(value);
    }
    body.endArray(attributes);
}

const testing = std.testing;

const Answered = struct {
    typed: [16]u8 = undefined,
    typed_len: usize = 0,
    committed_to: ?zui.WindowId = null,
    log: [32]Logged = undefined,
    count: usize = 0,
    left_out_events: u32 = 0,
    left_out_bytes: u32 = 0,

    const Logged = union(enum) { key: struct { evdev_code: u32, types: bool }, commit, forwarded: u32, preedit: struct { len: usize, caret: u32, target: [2]u32 }, deletion: Deletion };

    pub fn onKeyAnswered(self: *Answered, key: *const HeldKey, types: bool) void {
        self.append(.{ .key = .{ .evdev_code = key.evdev_code, .types = types } });
    }

    pub fn onCommittedText(self: *Answered, window: ?zui.WindowId, utf8: []const u8) void {
        self.committed_to = window;
        @memcpy(self.typed[self.typed_len..][0..utf8.len], utf8);
        self.typed_len += utf8.len;
        self.append(.commit);
    }

    pub fn onPreedit(self: *Answered, _: ?zui.WindowId, preedit: TextSession.Preedit) void {
        self.append(.{ .preedit = .{ .len = preedit.text.len, .caret = preedit.caret, .target = preedit.target } });
    }

    pub fn onDeletion(self: *Answered, _: ?zui.WindowId, deletion: Deletion) void {
        self.append(.{ .deletion = deletion });
    }

    pub fn onForwardedKey(self: *Answered, _: ?zui.WindowId, forwarded: ForwardedKey) void {
        self.append(.{ .forwarded = forwarded.keysym });
    }

    pub fn onLeftOut(self: *Answered, events: u32, bytes: u32) void {
        self.left_out_events += events;
        self.left_out_bytes += bytes;
    }

    fn append(self: *Answered, logged: Logged) void {
        self.log[self.count] = logged;
        self.count += 1;
    }

    fn all(self: *const Answered) []const Logged {
        return self.log[0..self.count];
    }
};

const PairedContext = struct {
    context: InputContext = .{},
    other_end: i32 = -1,

    fn open(self: *PairedContext) !void {
        var fds: [2]i32 = undefined;
        if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC | linux.SOCK.NONBLOCK, 0, &fds)) != .SUCCESS) return error.NoSocketPair;
        self.context.bus.adoptAuthenticated(fds[0]);
        self.other_end = fds[1];
        self.context.phase = .creating;
        self.context.create_serial = 9;
        var body_buffer: [64]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &body_buffer };
        body.string("/org/freedesktop/IBus/InputContext_3");
        var buffer: [256]u8 = undefined;
        var answered: Answered = .{};
        self.context.readMessage(testing.io, try dbus.decode(try dbus.encode(&buffer, .{ .type = .method_return, .reply_serial = 9, .sender = ":1.5", .signature = "o" }, body_buffer[0..body.len])), &answered);
    }

    fn close(self: *PairedContext) void {
        self.context.close();
        self.hangUp();
    }

    fn hangUp(self: *PairedContext) void {
        if (self.other_end >= 0) _ = linux.close(self.other_end);
        self.other_end = -1;
    }

    fn takeSentMembers(self: *PairedContext, members: *SentMembers) !void {
        members.* = .{};
        var reader: dbus.Connection = .{};
        reader.adoptAuthenticated(self.other_end);
        defer reader.fd = -1;
        try reader.receive(members);
    }

    fn signal(self: *PairedContext, member: []const u8, signature: []const u8, body: []const u8, answered: *Answered) !void {
        var buffer: [text_input.TextInput.text_capacity + 512]u8 = undefined;
        self.context.readMessage(testing.io, try dbus.decode(try dbus.encode(&buffer, .{
            .type = .signal,
            .sender = ":1.5",
            .path = "/org/freedesktop/IBus/InputContext_3",
            .interface = context_interface,
            .member = member,
            .signature = signature,
        }, body)), answered);
    }

    fn answer(self: *PairedContext, serial: u32, consumed: bool, answered: *Answered) !void {
        var body_buffer: [8]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &body_buffer };
        body.boolean(consumed);
        var buffer: [256]u8 = undefined;
        self.context.readMessage(testing.io, try dbus.decode(try dbus.encode(&buffer, .{ .type = .method_return, .reply_serial = serial, .sender = ":1.5", .signature = "b" }, body_buffer[0..body.len])), answered);
    }
};

const SentMembers = struct {
    members: [16][32]u8 = undefined,
    lens: [16]usize = undefined,
    serials: [16]u32 = undefined,
    count: usize = 0,

    pub fn onMessage(self: *SentMembers, message: dbus.Message) void {
        const member = message.header.member orelse return;
        @memcpy(self.members[self.count][0..member.len], member);
        self.lens[self.count] = member.len;
        self.serials[self.count] = message.header.serial;
        self.count += 1;
    }

    fn memberAt(self: *const SentMembers, index: usize) []const u8 {
        return self.members[index][0..self.lens[index]];
    }
};

fn keyOf(evdev_code: u32) HeldKey {
    return .{ .window = .main, .event = .{ .key_down = .{ .key = .a, .scancode = evdev_code, .at = .{ .nanoseconds = 0 } } }, .pressed_key = null, .keysym = 0x61, .evdev_code = evdev_code, .state = 0 };
}

fn instantAt(milliseconds: u64) zui.Instant {
    return .{ .nanoseconds = milliseconds * std.time.ns_per_ms };
}

test "the portal's answer makes the context ready: it watches its signals and sets its capabilities, then focus and the caret follow what the host wants, each sent once" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    try testing.expectEqual(InputContext.Phase.ready, paired.context.phase);
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);
    try testing.expectEqual(@as(usize, 2), sent.count);
    try testing.expectEqualStrings("AddMatch", sent.memberAt(0));
    try testing.expectEqualStrings("SetCapabilities", sent.memberAt(1));

    const caret: InputContext.CursorRectangle = .{ .x = 10, .y = 20, .width = 1, .height = 16 };
    paired.context.sendFocusAndCaretChanges(testing.io, caret);
    paired.context.sendFocusAndCaretChanges(testing.io, caret);
    try paired.takeSentMembers(&sent);
    try testing.expectEqual(@as(usize, 2), sent.count);
    try testing.expectEqualStrings("FocusIn", sent.memberAt(0));
    try testing.expectEqualStrings("SetCursorLocation", sent.memberAt(1));

    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 30, .y = 20, .width = 1, .height = 16 });
    paired.context.sendFocusAndCaretChanges(testing.io, null);
    paired.context.sendFocusAndCaretChanges(testing.io, null);
    try paired.takeSentMembers(&sent);
    try testing.expectEqual(@as(usize, 2), sent.count);
    try testing.expectEqualStrings("SetCursorLocation", sent.memberAt(0));
    try testing.expectEqualStrings("FocusOut", sent.memberAt(1));
}

test "keys are held in order until answered: a consumed one types nothing, and text committed behind a key waits for it" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);
    var answered: Answered = .{};

    paired.context.takeKey(testing.io, keyOf(1), instantAt(0), &answered);
    try testing.expectEqual(@as(usize, 1), answered.count);
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    try paired.takeSentMembers(&sent);
    paired.context.takeKey(testing.io, keyOf(2), instantAt(1), &answered);
    paired.context.takeKey(testing.io, keyOf(3), instantAt(2), &answered);
    try paired.takeSentMembers(&sent);
    try testing.expectEqual(@as(usize, 2), sent.count);
    try testing.expectEqualStrings("ProcessKeyEvent", sent.memberAt(0));

    var body_buffer: [256]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    writeText(&body, "\u{4f60}");
    try paired.signal("CommitText", "v", body_buffer[0..body.len], &answered);
    try paired.answer(sent.serials[1], false, &answered);
    try testing.expectEqual(@as(usize, 1), answered.count);
    try paired.answer(sent.serials[0], true, &answered);
    try testing.expectEqualStrings("\u{4f60}", answered.typed[0..answered.typed_len]);
    try testing.expectEqualDeep(&[_]Answered.Logged{
        .{ .key = .{ .evdev_code = 1, .types = true } },
        .{ .key = .{ .evdev_code = 2, .types = false } },
        .{ .key = .{ .evdev_code = 3, .types = true } },
        .commit,
    }, answered.all());
    try testing.expectEqual(@as(?zui.Instant, null), paired.context.heldKeysDueAt());
}

test "what the input method changes while it holds a key waits for the key and keeps its order, the clause being converted in bytes" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);
    paired.context.takeKey(testing.io, keyOf(1), instantAt(0), &answered);
    try paired.takeSentMembers(&sent);

    var body_buffer: [512]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    body.int32(-1);
    body.uint32(1);
    try paired.signal("DeleteSurroundingText", "iu", body_buffer[0..body.len], &answered);
    body = .{ .buffer = &body_buffer };
    writeText(&body, "x");
    try paired.signal("CommitText", "v", body_buffer[0..body.len], &answered);
    body = .{ .buffer = &body_buffer };
    writeHighlightedText(&body, "a\u{4f60}\u{597d}", .{ 1, 2 });
    body.uint32(2);
    body.boolean(true);
    try paired.signal("UpdatePreeditText", "vub", body_buffer[0..body.len], &answered);
    try testing.expectEqual(@as(usize, 0), answered.count);
    try paired.answer(sent.serials[0], true, &answered);
    try testing.expectEqualDeep(&[_]Answered.Logged{
        .{ .key = .{ .evdev_code = 1, .types = false } },
        .{ .deletion = .{ .first = -1, .count = 1 } },
        .commit,
        .{ .preedit = .{ .len = 7, .caret = 4, .target = .{ 1, 4 } } },
    }, answered.all());
    try paired.signal("HidePreeditText", "", "", &answered);
    try testing.expectEqualDeep(Answered.Logged{ .preedit = .{ .len = 0, .caret = 0, .target = .{ 0, 0 } } }, answered.log[answered.count - 1]);
}

test "the session's content type and text are sent when they change, and another field resets the input method" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);
    const caret: InputContext.CursorRectangle = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const name: TextSession = .of(.{ .field = 1, .caret = .{}, .surrounding = "Ad", .selection = .{ 2, 2 }, .purpose = .name });
    const longer_name: TextSession = .of(.{ .field = 1, .caret = .{}, .surrounding = "Ada", .selection = .{ 3, 3 }, .purpose = .name });
    const password: TextSession = .of(.{ .field = 2, .caret = .{}, .surrounding = "secret", .selection = .{ 6, 6 }, .purpose = .password });
    const steps = [_]struct { *const TextSession, []const []const u8 }{
        .{ &name, &.{ "FocusIn", "Set", "SetSurroundingText", "SetCursorLocation" } },
        .{ &name, &.{} },
        .{ &longer_name, &.{"SetSurroundingText"} },
        .{ &password, &.{ "Reset", "Set", "SetSurroundingText" } },
    };
    for (steps) |step| {
        paired.context.sendSessionChanges(testing.io, step[0], caret);
        try paired.takeSentMembers(&sent);
        try testing.expectEqual(step[1].len, sent.count);
        for (step[1], 0..) |member, index| try testing.expectEqualStrings(member, sent.memberAt(index));
    }
    try testing.expectEqualStrings("", paired.context.sent_session.?.text());
    try testing.expectEqual(ContentType{ .purpose = .password, .hints = .{ .no_spellcheck = true, .private = true } }, ContentType.of(&password));
}

test "text committed for a key held as the focus moved goes to that key's window" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);
    const first_window: zui.WindowId = .main;
    const second_window: zui.WindowId = @enumFromInt(@intFromEnum(first_window) + 1);
    for ([_]zui.WindowId{ first_window, second_window }, 1..) |window, evdev_code| {
        var key = keyOf(@intCast(evdev_code));
        key.window = window;
        paired.context.takeKey(testing.io, key, instantAt(0), &answered);
    }
    try paired.takeSentMembers(&sent);

    var body_buffer: [256]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    writeText(&body, "x");
    try paired.signal("CommitText", "v", body_buffer[0..body.len], &answered);
    for (sent.serials[0..2]) |serial| try paired.answer(serial, true, &answered);
    try testing.expectEqualStrings("x", answered.typed[0..answered.typed_len]);
    try testing.expectEqual(first_window, answered.committed_to.?);
}

test "a key unanswered past the bound is typed with every key behind it, the input method is passed over until it answers, and a forwarded key keeps its place" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);

    paired.context.takeKey(testing.io, keyOf(1), instantAt(0), &answered);
    var body_buffer: [16]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    for ([_]u32{ 0x62, 48, 0 }) |value| body.uint32(value);
    try paired.signal("ForwardKeyEvent", "uuu", body_buffer[0..body.len], &answered);
    paired.context.takeKey(testing.io, keyOf(2), instantAt(30), &answered);
    try paired.takeSentMembers(&sent);
    try testing.expectEqual(instantAt(100), paired.context.heldKeysDueAt().?);
    paired.context.expire(instantAt(99), &answered);
    try testing.expectEqual(@as(usize, 0), answered.count);
    paired.context.expire(instantAt(100), &answered);
    try testing.expectEqualDeep(&[_]Answered.Logged{
        .{ .key = .{ .evdev_code = 1, .types = true } },
        .{ .forwarded = 0x62 },
        .{ .key = .{ .evdev_code = 2, .types = true } },
    }, answered.all());
    try testing.expect(!paired.context.input_method_responsive);

    paired.context.takeKey(testing.io, keyOf(3), instantAt(200), &answered);
    try testing.expectEqual(@as(usize, 4), answered.count);
    var unsent: SentMembers = .{};
    try paired.takeSentMembers(&unsent);
    try testing.expectEqual(@as(usize, 0), unsent.count);

    try paired.answer(sent.serials[0], true, &answered);
    try testing.expect(paired.context.input_method_responsive);
    try testing.expectEqual(@as(usize, 4), answered.count);
}

test "the input method leaving the bus types the keys it held, and a new one is asked for a context" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    paired.context.takeKey(testing.io, keyOf(1), instantAt(0), &answered);
    var sent: SentMembers = .{};
    try paired.takeSentMembers(&sent);

    var buffer: [512]u8 = undefined;
    for ([_][]const u8{ "", ":1.9" }) |new_owner| {
        var body_buffer: [128]u8 = undefined;
        var body: dbus.Writer = .{ .buffer = &body_buffer };
        body.string(portal.service);
        body.string(":1.5");
        body.string(new_owner);
        paired.context.readMessage(testing.io, try dbus.decode(try dbus.encode(&buffer, .{ .type = .signal, .sender = "org.freedesktop.DBus", .path = "/org/freedesktop/DBus", .interface = "org.freedesktop.DBus", .member = "NameOwnerChanged", .signature = "sss" }, body_buffer[0..body.len])), &answered);
        if (new_owner.len == 0) {
            try testing.expectEqual(InputContext.Phase.closed, paired.context.phase);
            try testing.expectEqualDeep(&[_]Answered.Logged{.{ .key = .{ .evdev_code = 1, .types = true } }}, answered.all());
        }
    }
    try testing.expectEqual(InputContext.Phase.creating, paired.context.phase);
    try paired.takeSentMembers(&sent);
    try testing.expectEqualStrings("CreateInputContext", sent.memberAt(0));
}

test "keys held when a focus or caret request fails to send are typed in order by the next expire, due at once" {
    const caret: InputContext.CursorRectangle = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const moved_caret: InputContext.CursorRectangle = .{ .x = 5, .y = 0, .width = 1, .height = 1 };
    const FailedRequest = enum { focus_in, focus_out, set_cursor_location };
    for (std.enums.values(FailedRequest)) |failed_request| {
        var paired: PairedContext = .{};
        try paired.open();
        defer paired.close();
        var answered: Answered = .{};
        paired.context.sendFocusAndCaretChanges(testing.io, caret);
        paired.context.takeKey(testing.io, keyOf(1), instantAt(10), &answered);
        paired.context.takeKey(testing.io, keyOf(2), instantAt(20), &answered);
        if (failed_request == .focus_in) paired.context.sendFocusAndCaretChanges(testing.io, null);
        try testing.expectEqual(@as(usize, 0), answered.count);

        paired.hangUp();
        paired.context.sendFocusAndCaretChanges(testing.io, switch (failed_request) {
            .focus_in => caret,
            .focus_out => null,
            .set_cursor_location => moved_caret,
        });
        try testing.expectEqual(InputContext.Phase.closed, paired.context.phase);
        try testing.expect(!instantAt(20).isBefore(paired.context.heldKeysDueAt() orelse return error.HeldKeysNeverDue));
        paired.context.expire(instantAt(20), &answered);
        try testing.expectEqualDeep(&[_]Answered.Logged{
            .{ .key = .{ .evdev_code = 1, .types = true } },
            .{ .key = .{ .evdev_code = 2, .types = true } },
        }, answered.all());
        try testing.expectEqual(@as(?zui.Instant, null), paired.context.heldKeysDueAt());
    }
}

test "a request that fails to send ends the composition" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 0, .y = 0, .width = 1, .height = 1 });
    var body_buffer: [256]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    writeText(&body, "n\u{4f60}");
    body.uint32(2);
    body.boolean(true);
    try paired.signal("UpdatePreeditText", "vub", body_buffer[0..body.len], &answered);
    try testing.expectEqualStrings("n\u{4f60}", paired.context.preeditText());

    paired.hangUp();
    paired.context.sendFocusAndCaretChanges(testing.io, .{ .x = 5, .y = 0, .width = 1, .height = 1 });
    try testing.expectEqual(InputContext.Phase.closed, paired.context.phase);
    try testing.expectEqualStrings("", paired.context.preeditText());
}

test "the preedit is kept with its cursor in bytes, hidden and shown, and one that does not fit is left out and counted" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    var body_buffer: [text_input.TextInput.text_capacity + 256]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    writeText(&body, "n\u{4f60}h");
    body.uint32(2);
    body.boolean(true);
    try paired.signal("UpdatePreeditText", "vub", body_buffer[0..body.len], &answered);
    try testing.expectEqualStrings("n\u{4f60}h", paired.context.preeditText());
    try testing.expectEqual(@as(u32, 4), paired.context.preedit_caret);
    try paired.signal("HidePreeditText", "", "", &answered);
    try testing.expectEqualStrings("", paired.context.preeditText());
    try paired.signal("ShowPreeditText", "", "", &answered);
    try testing.expectEqualStrings("n\u{4f60}h", paired.context.preeditText());

    body = .{ .buffer = &body_buffer };
    writeText(&body, &@as([text_input.TextInput.text_capacity + 1]u8, @splat('x')));
    body.uint32(0);
    body.boolean(true);
    try paired.signal("UpdatePreeditText", "vub", body_buffer[0..body.len], &answered);
    try testing.expectEqualStrings("", paired.context.preeditText());
    try testing.expectEqual(@as(u32, text_input.TextInput.text_capacity + 1), answered.left_out_bytes);
}

test "a signal from another connection or for another context is ignored" {
    var paired: PairedContext = .{};
    try paired.open();
    defer paired.close();
    var answered: Answered = .{};
    var body_buffer: [128]u8 = undefined;
    var body: dbus.Writer = .{ .buffer = &body_buffer };
    writeText(&body, "x");
    var buffer: [512]u8 = undefined;
    for ([_][2][]const u8{ .{ ":1.6", "/org/freedesktop/IBus/InputContext_3" }, .{ ":1.5", "/org/freedesktop/IBus/InputContext_4" } }) |origin| {
        paired.context.readMessage(testing.io, try dbus.decode(try dbus.encode(&buffer, .{ .type = .signal, .sender = origin[0], .path = origin[1], .interface = context_interface, .member = "CommitText", .signature = "v" }, body_buffer[0..body.len])), &answered);
    }
    try testing.expectEqual(@as(usize, 0), answered.count);
    try paired.signal("CommitText", "v", body_buffer[0..body.len], &answered);
    try testing.expectEqualStrings("x", answered.typed[0..answered.typed_len]);
}

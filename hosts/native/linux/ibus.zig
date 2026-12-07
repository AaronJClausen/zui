const std = @import("std");
const zui = @import("zui");
const linux = std.os.linux;
const dbus = @import("dbus.zig");
const keyboard = @import("keyboard.zig");
const text_input = @import("text_input.zig");
const BoundedText = @import("services.zig").BoundedText;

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

pub const capabilities: u32 = capability_preedit_text | capability_focus;
const capability_preedit_text: u32 = 1 << 0;
const capability_focus: u32 = 1 << 3;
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
    input_method_responsive: bool = true,
    held: [held_capacity]Held = undefined,
    held_count: usize = 0,
    held_commits: [held_commit_capacity]u8 = undefined,
    held_commits_len: usize = 0,
    preedit: text_input.TextInput.Preedit = .{},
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
    pub const held_commit_capacity = 4 * 1024;
    /// fcitx5 took at most 1.7 ms over 100 keys.
    pub const answer_bound_ns = 100 * std.time.ns_per_ms;
    const name_capacity = 255;
    const path_capacity = 255;
    const message_body_capacity = 512;
    const send_timeout_ns = 100 * std.time.ns_per_ms;

    const Held = struct {
        entry: Entry,
        held_at: zui.Instant,
    };

    const Entry = union(enum) {
        key: struct { key: HeldKey, serial: u32, answer: Answer },
        commit: struct { window: zui.WindowId, start: usize, len: usize },
        forwarded: struct { window: zui.WindowId, key: ForwardedKey },
    };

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
        self.focused = false;
        self.sent_caret = null;
    }

    pub fn descriptor(self: *const InputContext) i32 {
        return self.bus.fd;
    }

    /// Valid until the next `receive` or loss of focus.
    pub fn preeditText(self: *const InputContext) []const u8 {
        return if (self.preedit_visible) self.preedit.text.slice() else "";
    }

    /// `caret` is in root coordinates.
    pub fn sendFocusAndCaretChanges(self: *InputContext, io: std.Io, caret: ?CursorRectangle) void {
        self.wanted_caret = caret;
        self.apply(io);
    }

    fn apply(self: *InputContext, io: std.Io) void {
        if (self.phase != .ready) return;
        const caret = self.wanted_caret orelse {
            if (self.focused) {
                self.focused = false;
                self.sent_caret = null;
                self.forgetComposition();
                self.sendToContext(io, "FocusOut", "", "");
            }
            return;
        };
        if (!self.focused) {
            self.focused = true;
            self.sendToContext(io, "FocusIn", "", "");
        }
        if (self.sent_caret) |sent| if (std.meta.eql(sent, caret)) return;
        self.sent_caret = caret;
        var body: dbus.Writer = .{ .buffer = &self.message_body };
        body.int32(caret.x);
        body.int32(caret.y);
        body.int32(caret.width);
        body.int32(caret.height);
        self.sendToContext(io, "SetCursorLocation", "iiii", body.buffer[0..body.len]);
    }

    fn forgetComposition(self: *InputContext) void {
        self.preedit = .{};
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
                .commit => |commit_held| listener.onCommittedText(commit_held.window, self.held_commits[commit_held.start..][0..commit_held.len]),
                .forwarded => |forwarded| listener.onForwardedKey(forwarded.window, forwarded.key),
            }
        }
        std.mem.copyForwards(Held, self.held[0 .. self.held_count - delivered], self.held[delivered..self.held_count]);
        self.held_count -= delivered;
        if (self.held_count == 0) self.held_commits_len = 0;
        self.reportLeftOut(listener);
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
        self.focused = false;
        self.sent_caret = null;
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
            self.focused = false;
            self.sent_caret = null;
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
            self.commit(committed, listener);
        } else if ((std.mem.eql(u8, member, "UpdatePreeditText") and std.mem.eql(u8, signature, "vub")) or
            (std.mem.eql(u8, member, "UpdatePreeditTextWithMode") and std.mem.eql(u8, signature, "vubu")))
        {
            const composing = try readText(body) orelse return;
            const cursor_characters = try body.uint32();
            self.preedit_visible = try body.boolean();
            self.left_out_bytes +|= self.preedit.text.set(composing);
            const cursor = byteOffsetOfCharacter(self.preedit.text.slice(), cursor_characters);
            self.preedit.cursor_begin = cursor;
            self.preedit.cursor_end = cursor;
            self.reportLeftOut(listener);
        } else if (std.mem.eql(u8, member, "HidePreeditText") and signature.len == 0) {
            self.preedit_visible = false;
        } else if (std.mem.eql(u8, member, "ShowPreeditText") and signature.len == 0) {
            self.preedit_visible = true;
        } else if (std.mem.eql(u8, member, "ForwardKeyEvent") and std.mem.eql(u8, signature, "uuu")) {
            const forwarded: ForwardedKey = .{ .keysym = try body.uint32(), .evdev_code = try body.uint32(), .state = try body.uint32() };
            const window = self.windowOfOldestHeldKey() orelse return listener.onForwardedKey(null, forwarded);
            if (self.held_count == held_capacity) {
                self.left_out_events +|= 1;
                return self.reportLeftOut(listener);
            }
            self.hold(.{ .forwarded = .{ .window = window, .key = forwarded } }, self.held[self.held_count - 1].held_at);
        }
    }

    fn commit(self: *InputContext, committed: []const u8, listener: anytype) void {
        if (committed.len == 0) return;
        const window = self.windowOfOldestHeldKey() orelse return listener.onCommittedText(null, committed);
        if (self.held_count == held_capacity or committed.len > held_commit_capacity - self.held_commits_len) {
            self.left_out_bytes +|= std.math.lossyCast(u32, committed.len);
            return self.reportLeftOut(listener);
        }
        const start = self.held_commits_len;
        @memcpy(self.held_commits[start..][0..committed.len], committed);
        self.held_commits_len += committed.len;
        self.hold(.{ .commit = .{ .window = window, .start = start, .len = committed.len } }, self.held[self.held_count - 1].held_at);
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

pub fn readText(body: *dbus.Reader) dbus.Reader.Error!?[]const u8 {
    if (!try body.beginVariantStruct("(sa{sv}sv)")) return null;
    _ = try body.string();
    try body.skip("a{sv}");
    const text = try body.string();
    try body.skip("v");
    return text;
}

/// IBus counts characters, the preedit counts bytes.
fn byteOffsetOfCharacter(utf8: []const u8, character: u32) i32 {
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

    const Logged = union(enum) { key: struct { evdev_code: u32, types: bool }, commit, forwarded: u32 };

    pub fn onKeyAnswered(self: *Answered, key: *const HeldKey, types: bool) void {
        self.append(.{ .key = .{ .evdev_code = key.evdev_code, .types = types } });
    }

    pub fn onCommittedText(self: *Answered, window: ?zui.WindowId, utf8: []const u8) void {
        self.committed_to = window;
        @memcpy(self.typed[self.typed_len..][0..utf8.len], utf8);
        self.typed_len += utf8.len;
        self.append(.commit);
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
    try testing.expectEqual(@as(i32, 4), paired.context.preedit.cursor_begin);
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

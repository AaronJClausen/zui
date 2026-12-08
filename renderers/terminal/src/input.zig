const std = @import("std");
const zui = @import("zui");
const units_per_cell = @import("cells.zig").units_per_cell;

/// Turns the bytes a terminal sends (UTF-8 text, VT key sequences, SGR
/// mouse reports, focus reports and bracketed pastes) into a frame record's
/// events, in the order they arrived. A press and release read together
/// stay in order, so zui sees a click. Ctrl+C is a key and a
/// `.terminate_requested` lifecycle event; Ctrl+Q is a key. A pointer is
/// at the center of the cell reported, in layout units at
/// `zui_terminal.scale` and a zoom of 1, with the modifiers the report
/// names and every button held after it. A wheel notch is one step of
/// `zui.WheelUnit.steps`, so `Environment.wheel_scroll` decides how far
/// it scrolls. A terminal composes text itself and sends only what it
/// commits, so no composition is reported.
///
/// ```zig
/// decoder.feed(terminal.readAvailable(&read_buffer), terminal.now());
/// ui.beginFrame(&.{ .params = .{ .now = now, .viewport = viewport, .scale = zui_terminal.scale }, .events = decoder.take() });
/// ```
pub const InputDecoder = struct {
    pub const event_capacity = 512;
    pub const text_capacity = 1024;

    /// Events that did not fit since the last `take`.
    dropped_events: u32 = 0,
    /// Bytes of text, typed or pasted, that did not fit since the last
    /// `take`.
    dropped_text_bytes: u32 = 0,

    events: [event_capacity]zui.Event = undefined,
    event_count: usize = 0,
    text: [text_capacity]u8 = undefined,
    text_length: usize = 0,
    /// When the bytes being fed arrived.
    arrived_at: zui.Instant = .zero,
    held_buttons: zui.Buttons = .{},
    /// ESC before a key: the next key is pressed with Alt.
    alt_pending: bool = false,
    incomplete_sequence: [32]u8 = undefined,
    incomplete_sequence_length: usize = 0,
    /// Between a paste's start and end markers, its text is held here, so
    /// the paste arrives as one text event however many reads it spans.
    pasting: bool = false,
    pasted: [text_capacity]u8 = undefined,
    pasted_length: usize = 0,
    pasted_bytes_dropped: u32 = 0,
    pasted_carriage_return_last: bool = false,

    /// The events fed since the last `take`. They point into the decoder,
    /// so they stay valid until the next `feed`; `beginFrame` copies them.
    pub fn take(self: *InputDecoder) []const zui.Event {
        const events = self.events[0..self.event_count];
        self.event_count = 0;
        self.text_length = 0;
        self.dropped_events = 0;
        self.dropped_text_bytes = 0;
        return events;
    }

    pub fn feed(self: *InputDecoder, bytes: []const u8, arrived_at: zui.Instant) void {
        self.arrived_at = arrived_at;
        var joined: [4096 + 32]u8 = undefined;
        var remaining = bytes;
        if (self.incomplete_sequence_length > 0) {
            const prefix = self.incomplete_sequence[0..self.incomplete_sequence_length];
            const take_length = @min(bytes.len, joined.len - prefix.len);
            @memcpy(joined[0..prefix.len], prefix);
            @memcpy(joined[prefix.len..][0..take_length], bytes[0..take_length]);
            remaining = joined[0 .. prefix.len + take_length];
            self.incomplete_sequence_length = 0;
        }
        while (remaining.len > 0) {
            const decoded = if (self.pasting) self.decodePasted(remaining) else self.decodeOne(remaining);
            const consumed = decoded orelse {
                const kept = @min(remaining.len, self.incomplete_sequence.len);
                @memcpy(self.incomplete_sequence[0..kept], remaining[0..kept]);
                self.incomplete_sequence_length = kept;
                return;
            };
            remaining = remaining[consumed..];
        }
    }

    /// Decodes the event at the start of `bytes` and returns its length,
    /// or null when `bytes` ends partway through it.
    fn decodeOne(self: *InputDecoder, bytes: []const u8) ?usize {
        const first = bytes[0];
        switch (first) {
            0x1B => return self.decodeEscape(bytes),
            '\t' => self.pushKey(.tab, .{}),
            '\r', '\n' => self.pushKey(.enter, .{}),
            0x7F, 0x08 => self.pushKey(.backspace, .{}),
            0x00 => self.pushKey(.space, .{ .control = true }),
            0x01...0x07, 0x0B, 0x0C, 0x0E...0x1A => {
                self.pushKey(letterKey(first - 0x01), .{ .control = true });
                if (first == control_c) self.push(.{ .lifecycle = .terminate_requested });
            },
            0x1C...0x1F => {},
            else => {
                const length = std.unicode.utf8ByteSequenceLength(first) catch return 1;
                if (bytes.len < length) return null;
                self.pushTyped(bytes[0..length]);
                return length;
            },
        }
        return 1;
    }

    /// A lone ESC at the end of a read is the Escape key: terminals send a
    /// whole sequence in one write, so a sequence never ends a read early
    /// in practice.
    fn decodeEscape(self: *InputDecoder, bytes: []const u8) ?usize {
        if (bytes.len == 1) {
            self.pushKey(.escape, .{});
            return 1;
        }
        switch (bytes[1]) {
            '[' => return self.decodeControlSequence(bytes),
            'O' => {
                if (bytes.len < 3) return null;
                if (keypadKeyForFinalByte(bytes[2])) |keypad| {
                    self.pushKey(keypad.key, .{});
                    if (keypad.character != 0) self.pushText(&.{keypad.character});
                } else if (keyForFinalByte(bytes[2])) |key| {
                    self.pushKey(key, .{});
                }
                return 3;
            },
            0x1B => {
                self.pushKey(.escape, .{});
                return 1;
            },
            else => {
                self.alt_pending = true;
                return 1;
            },
        }
    }

    fn decodeControlSequence(self: *InputDecoder, bytes: []const u8) ?usize {
        var end: usize = 2;
        while (end < bytes.len and (bytes[end] < 0x40 or bytes[end] > 0x7E)) end += 1;
        if (end == bytes.len) return if (bytes.len >= self.incomplete_sequence.len) bytes.len else null;
        const parameters = bytes[2..end];
        const final_byte = bytes[end];
        const length = end + 1;

        if (parameters.len > 0 and parameters[0] == '<') {
            self.decodeMouseReport(parameters[1..], final_byte);
            return length;
        }
        if (parameters.len == 0 and (final_byte == 'I' or final_byte == 'O')) {
            self.push(.{ .environment = .{ .window_focused = final_byte == 'I' } });
            return length;
        }

        var numbers: [4]u32 = @splat(0);
        const number_count = parseParameters(parameters, &numbers);
        const modifiers: zui.Modifiers = if (number_count >= 2) modifiersFromParameter(numbers[1]) else .{};

        if (final_byte == 'Z') {
            self.pushKey(.tab, .{ .shift = true });
        } else if (final_byte == '~' and numbers[0] == paste_start_parameter) {
            self.pasting = true;
        } else if (final_byte == '~') {
            if (keyForTildeParameter(numbers[0])) |pressed| self.pushKey(pressed, modifiers);
        } else if (keyForFinalByte(final_byte)) |key| {
            self.pushKey(key, modifiers);
        }
        return length;
    }

    /// The bytes of a paste up to its end marker, or up to what could be the
    /// start of one, which waits for the next read.
    fn decodePasted(self: *InputDecoder, bytes: []const u8) ?usize {
        if (std.mem.indexOf(u8, bytes, paste_end)) |end| {
            self.holdPasted(bytes[0..end]);
            self.endPaste();
            return end + paste_end.len;
        }
        const held_length = bytes.len - partialPasteEndLength(bytes);
        if (held_length == 0) return null;
        self.holdPasted(bytes[0..held_length]);
        return held_length;
    }

    /// A pasted line break is a newline in the text, whether the terminal
    /// sent CR, LF or CR LF.
    fn holdPasted(self: *InputDecoder, bytes: []const u8) void {
        for (bytes) |byte| {
            const follows_carriage_return = self.pasted_carriage_return_last;
            self.pasted_carriage_return_last = byte == '\r';
            if (byte == '\n' and follows_carriage_return) continue;
            if (self.pasted_length == self.pasted.len) {
                self.pasted_bytes_dropped +|= 1;
                continue;
            }
            self.pasted[self.pasted_length] = if (byte == '\r') '\n' else byte;
            self.pasted_length += 1;
        }
    }

    fn endPaste(self: *InputDecoder) void {
        const kept = completeUtf8PrefixLength(self.pasted[0..self.pasted_length]);
        self.dropped_text_bytes +|= self.pasted_bytes_dropped +| saturatingCount(self.pasted_length - kept);
        self.pushText(self.pasted[0..kept]);
        self.pasting = false;
        self.pasted_length = 0;
        self.pasted_bytes_dropped = 0;
        self.pasted_carriage_return_last = false;
    }

    /// SGR mouse reports: `ESC [ < code ; column ; row M` for a press or
    /// motion, `m` for a release. Columns and rows count from 1. The
    /// code's low two bits pick the button within its group, 32 marks
    /// motion, 4, 8 and 16 the Shift, Alt and Control held, 64 the wheel's
    /// four directions (buttons 4 to 7) and 128 buttons 8 to 11, which are
    /// back, forward and two numbered ones.
    fn decodeMouseReport(self: *InputDecoder, parameters: []const u8, final_byte: u8) void {
        var numbers: [3]u32 = @splat(0);
        if (parseParameters(parameters, &numbers) < 3) return;
        const code = numbers[0];
        const position: [2]f32 = .{
            (@as(f32, @floatFromInt(numbers[1] -| 1)) + 0.5) * units_per_cell[0],
            (@as(f32, @floatFromInt(numbers[2] -| 1)) + 0.5) * units_per_cell[1],
        };
        const modifiers: zui.Modifiers = .{
            .shift = code & mouse_shift != 0,
            .alt = code & mouse_alt != 0,
            .control = code & mouse_control != 0,
        };
        const is_motion = code & mouse_motion != 0;

        if (code & mouse_wheel != 0) {
            if (!is_motion and final_byte == 'M') self.pushWheelNotch(code, position, modifiers);
            return;
        }

        const reported_button = mouseButtonOf(code);
        if (is_motion) {
            self.held_buttons = if (reported_button) |button| self.held_buttons.with(button) else .{};
        } else {
            const button = reported_button orelse return;
            self.held_buttons = if (final_byte == 'M') self.held_buttons.with(button) else self.held_buttons.without(button);
        }
        const pointer: zui.Pointer = .{
            .id = .mouse,
            .kind = .mouse,
            .position = position,
            .at = self.arrived_at,
            .buttons = self.held_buttons,
            .modifiers = modifiers,
        };
        if (is_motion) {
            self.push(.{ .pointer_move = .{ .pointer = pointer } });
        } else {
            const press: zui.PointerButton = .{ .pointer = pointer, .button = reported_button.? };
            self.push(if (final_byte == 'M') .{ .pointer_down = press } else .{ .pointer_up = press });
        }
    }

    fn pushWheelNotch(self: *InputDecoder, code: u32, position: [2]f32, modifiers: zui.Modifiers) void {
        const delta: [2]f32 = switch (code & 3) {
            0 => .{ 0, -1 },
            1 => .{ 0, 1 },
            2 => .{ -1, 0 },
            else => .{ 1, 0 },
        };
        self.push(.{ .wheel = .{
            .position = position,
            .delta = delta,
            .unit = .steps,
            .device = .wheel,
            .modifiers = modifiers,
            .at = self.arrived_at,
        } });
    }

    fn pushKey(self: *InputDecoder, key: zui.Key, modifiers: zui.Modifiers) void {
        var held = modifiers;
        held.alt = held.alt or self.alt_pending;
        self.alt_pending = false;
        self.push(.{ .key_down = .{ .key = key, .modifiers = held, .at = self.arrived_at } });
    }

    /// A typed character is text, and also a key when it names one, so
    /// shortcuts such as Alt+S can be matched.
    fn pushTyped(self: *InputDecoder, bytes: []const u8) void {
        if (bytes.len == 1) {
            const byte = bytes[0];
            switch (byte) {
                'a'...'z' => self.pushKey(letterKey(byte - 'a'), .{}),
                'A'...'Z' => self.pushKey(letterKey(byte - 'A'), .{ .shift = true }),
                '0'...'9' => self.pushKey(digitKey(byte - '0'), .{}),
                ' ' => self.pushKey(.space, .{}),
                else => {},
            }
        }
        self.alt_pending = false;
        self.pushText(bytes);
    }

    /// Text typed in a row joins the previous text event. What does not fit
    /// is dropped from the first code point that does not.
    fn pushText(self: *InputDecoder, bytes: []const u8) void {
        const room = self.text.len - self.text_length;
        const kept = if (bytes.len <= room) bytes.len else completeUtf8PrefixLength(bytes[0..room]);
        self.dropped_text_bytes +|= saturatingCount(bytes.len - kept);
        if (kept == 0) return;
        const start = self.text_length;
        @memcpy(self.text[start..][0..kept], bytes[0..kept]);
        self.text_length += kept;
        if (self.event_count > 0) {
            const last = &self.events[self.event_count - 1];
            if (last.* == .text and @intFromPtr(last.text.ptr) + last.text.len == @intFromPtr(&self.text[start])) {
                last.text = self.text[start - last.text.len .. self.text_length];
                return;
            }
        }
        self.push(.{ .text = self.text[start..self.text_length] });
    }

    fn push(self: *InputDecoder, event: zui.Event) void {
        if (self.event_count == self.events.len) {
            self.dropped_events += 1;
            return;
        }
        self.events[self.event_count] = event;
        self.event_count += 1;
    }
};

const control_c = 0x03;
const mouse_shift = 4;
const mouse_alt = 8;
const mouse_control = 16;
const mouse_motion = 32;
const mouse_wheel = 64;
const mouse_extra_buttons = 128;
const paste_start_parameter = 200;
const paste_end = "\x1b[201~";

/// How many bytes at the end of `bytes` begin `paste_end` without
/// completing it.
fn partialPasteEndLength(bytes: []const u8) usize {
    var length = @min(bytes.len, paste_end.len - 1);
    while (length > 0) : (length -= 1) {
        if (std.mem.eql(u8, bytes[bytes.len - length ..], paste_end[0..length])) return length;
    }
    return 0;
}

/// The length of `bytes` without a code point cut short at its end.
fn completeUtf8PrefixLength(bytes: []const u8) usize {
    var start = bytes.len;
    while (start > 0 and bytes.len - start < 4) {
        start -= 1;
        const byte = bytes[start];
        if (byte & 0xC0 == 0x80) continue;
        const length = std.unicode.utf8ByteSequenceLength(byte) catch return bytes.len;
        return if (start + length <= bytes.len) bytes.len else start;
    }
    return bytes.len;
}

fn saturatingCount(count: usize) u32 {
    return std.math.lossyCast(u32, count);
}

fn letterKey(offset: u8) zui.Key {
    return @enumFromInt(@intFromEnum(zui.Key.a) + offset);
}

fn digitKey(offset: u8) zui.Key {
    return @enumFromInt(@intFromEnum(zui.Key.digit_0) + offset);
}

fn keyForFinalByte(final_byte: u8) ?zui.Key {
    return switch (final_byte) {
        'A' => .up,
        'B' => .down,
        'C' => .right,
        'D' => .left,
        'H' => .home,
        'F' => .end,
        'P' => .f1,
        'Q' => .f2,
        'R' => .f3,
        'S' => .f4,
        else => null,
    };
}

/// The button a mouse report's code names, or null for 3, which motion
/// with no button held and an X10-style release both use.
fn mouseButtonOf(code: u32) ?zui.Button {
    const within_group = code & 3;
    if (code & mouse_extra_buttons != 0) return switch (within_group) {
        0 => .back,
        1 => .forward,
        else => @enumFromInt(@intFromEnum(zui.Button.forward) + within_group - 1),
    };
    return switch (within_group) {
        0 => .primary,
        1 => .middle,
        2 => .secondary,
        else => null,
    };
}

/// xterm encodes held modifiers as `1 + bits`: 1 shift, 2 alt, 4 control, 8 super.
fn modifiersFromParameter(parameter: u32) zui.Modifiers {
    const bits = parameter -| 1;
    return .{ .shift = bits & 1 != 0, .alt = bits & 2 != 0, .control = bits & 4 != 0, .super = bits & 8 != 0 };
}

/// The key of `CSI number ~`. 29 is the menu key, as in xterm, so a
/// terminal's sixteenth function key has no sequence of its own here.
fn keyForTildeParameter(number: u32) ?zui.Key {
    return switch (number) {
        1, 7 => .home,
        2 => .insert,
        3 => .delete,
        4, 8 => .end,
        5 => .page_up,
        6 => .page_down,
        11 => .f1,
        12 => .f2,
        13 => .f3,
        14 => .f4,
        15 => .f5,
        17 => .f6,
        18 => .f7,
        19 => .f8,
        20 => .f9,
        21 => .f10,
        23 => .f11,
        24 => .f12,
        25 => .f13,
        26 => .f14,
        28 => .f15,
        29 => .menu,
        31 => .f17,
        32 => .f18,
        33 => .f19,
        34 => .f20,
        else => null,
    };
}

/// A key of the numeric keypad in application mode, with the character it
/// types in numeric mode, which is zero for Enter.
const KeypadKey = struct { key: zui.Key, character: u8 };

fn keypadKeyForFinalByte(final_byte: u8) ?KeypadKey {
    return switch (final_byte) {
        'p'...'y' => .{ .key = @enumFromInt(@intFromEnum(zui.Key.numpad_0) + (final_byte - 'p')), .character = '0' + (final_byte - 'p') },
        'j' => .{ .key = .numpad_multiply, .character = '*' },
        'k' => .{ .key = .numpad_add, .character = '+' },
        'm' => .{ .key = .numpad_subtract, .character = '-' },
        'n' => .{ .key = .numpad_decimal, .character = '.' },
        'o' => .{ .key = .numpad_divide, .character = '/' },
        'X' => .{ .key = .numpad_equals, .character = '=' },
        'M' => .{ .key = .numpad_enter, .character = 0 },
        else => null,
    };
}

/// Parses `12;34;5` into `numbers` and returns how many were present.
fn parseParameters(parameters: []const u8, numbers: []u32) usize {
    var count: usize = 0;
    var fields = std.mem.splitScalar(u8, parameters, ';');
    while (fields.next()) |field| {
        if (count == numbers.len) break;
        numbers[count] = std.fmt.parseInt(u32, field, 10) catch 0;
        count += 1;
    }
    return count;
}

const testing = std.testing;
const Tag = std.meta.Tag(zui.Event);

fn expectTags(expected: []const Tag, events: []const zui.Event) !void {
    try testing.expectEqual(expected.len, events.len);
    for (expected, events) |tag, event| try testing.expectEqual(tag, std.meta.activeTag(event));
}

fn chordOf(event: zui.Event) zui.Chord {
    return .{ .key = event.key_down.key, .modifiers = event.key_down.modifiers };
}

test "keys, text and shift-tab, in order" {
    var decoder: InputDecoder = .{};
    decoder.feed("hé\x1b[A\x1b[Z\x1b[3~\r", .fromNanoseconds(5));
    const events = decoder.take();
    try expectTags(&.{ .key_down, .text, .key_down, .key_down, .key_down, .key_down }, events);
    try testing.expectEqual(zui.Key.h, events[0].key_down.key);
    try testing.expectEqualStrings("hé", events[1].text);
    try testing.expectEqual(zui.Key.up, events[2].key_down.key);
    try testing.expectEqual(zui.Chord{ .key = .tab, .modifiers = .{ .shift = true } }, chordOf(events[3]));
    try testing.expectEqual(zui.Key.delete, events[4].key_down.key);
    try testing.expectEqual(zui.Key.enter, events[5].key_down.key);
    try testing.expectEqual(@as(u64, 5), events[5].key_down.at.nanoseconds);
}

test "control and alt make chords" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x13\x1bs", .zero);
    const events = decoder.take();
    try expectTags(&.{ .key_down, .key_down, .text }, events);
    try testing.expectEqual(zui.Chord{ .key = .s, .modifiers = .{ .control = true } }, chordOf(events[0]));
    try testing.expectEqual(zui.Chord{ .key = .s, .modifiers = .{ .alt = true } }, chordOf(events[1]));
}

test "Ctrl+C is a key and a terminate request, and Ctrl+Q only a key" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x03\x11", .zero);
    const events = decoder.take();
    try expectTags(&.{ .key_down, .lifecycle, .key_down }, events);
    try testing.expectEqual(zui.Chord{ .key = .c, .modifiers = .{ .control = true } }, chordOf(events[0]));
    try testing.expectEqual(zui.Lifecycle.terminate_requested, events[1].lifecycle);
    try testing.expectEqual(zui.Chord{ .key = .q, .modifiers = .{ .control = true } }, chordOf(events[2]));
}

test "a paste is one text event, its line breaks newlines, however the reads split it" {
    var decoder: InputDecoder = .{};
    decoder.feed("x\x1b[200~one\r\ntwo\rthr", .zero);
    try expectTags(&.{ .key_down, .text }, decoder.take());
    decoder.feed("ee\nfour\x1b[2", .zero);
    try expectTags(&.{}, decoder.take());
    decoder.feed("01~\r", .zero);
    const events = decoder.take();
    try expectTags(&.{ .text, .key_down }, events);
    try testing.expectEqualStrings("one\ntwo\nthree\nfour", events[0].text);
    try testing.expectEqual(zui.Key.enter, events[1].key_down.key);
}

test "keys and sequences inside a paste are text" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[200~a\x1b[A\x03\x1b[201~", .zero);
    const events = decoder.take();
    try expectTags(&.{.text}, events);
    try testing.expectEqualStrings("a\x1b[A\x03", events[0].text);
}

test "a paste longer than the text buffer keeps what fits, whole code points" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[200~", .zero);
    for (0..InputDecoder.text_capacity / 2 - 1) |_| decoder.feed("ab", .zero);
    decoder.feed("céd\x1b[201~", .zero);
    try testing.expectEqual(@as(u32, 3), decoder.dropped_text_bytes);
    const events = decoder.take();
    try expectTags(&.{.text}, events);
    try testing.expectEqual(@as(usize, InputDecoder.text_capacity - 1), events[0].text.len);
    try testing.expectEqual(@as(u8, 'c'), events[0].text[events[0].text.len - 1]);
}

test "typed text that does not fit is counted in bytes" {
    var decoder: InputDecoder = .{};
    for (0..InputDecoder.text_capacity) |_| decoder.feed("a", .zero);
    decoder.feed("é", .zero);
    try testing.expectEqual(@as(u32, 2), decoder.dropped_text_bytes);
}

test "a lone escape is the Escape key" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b", .zero);
    try testing.expectEqual(zui.Key.escape, decoder.take()[0].key_down.key);
}

test "a sequence split across reads is joined" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<0;5", .zero);
    decoder.feed(";3M", .zero);
    const events = decoder.take();
    try expectTags(&.{.pointer_down}, events);
    try testing.expectEqual([2]f32{ 4.5 * 8, 2.5 * 16 }, events[0].pointer_down.pointer.position);
    try testing.expectEqual(zui.Button.primary, events[0].pointer_down.button);
}

test "a click that arrives whole stays a press and a release in order" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<35;2;2M\x1b[<0;1;1M\x1b[<0;1;1m", .zero);
    try expectTags(&.{ .pointer_move, .pointer_down, .pointer_up }, decoder.take());
}

test "presses, releases and moves carry the modifiers the report names" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<4;1;1M\x1b[<8;1;1m\x1b[<16;1;1M\x1b[<28;1;1m\x1b[<39;1;1M", .zero);
    const events = decoder.take();
    try expectTags(&.{ .pointer_down, .pointer_up, .pointer_down, .pointer_up, .pointer_move }, events);
    try testing.expectEqual(zui.Modifiers{ .shift = true }, events[0].pointer_down.pointer.modifiers);
    try testing.expectEqual(zui.Modifiers{ .alt = true }, events[1].pointer_up.pointer.modifiers);
    try testing.expectEqual(zui.Modifiers{ .control = true }, events[2].pointer_down.pointer.modifiers);
    try testing.expectEqual(zui.Modifiers{ .shift = true, .alt = true, .control = true }, events[3].pointer_up.pointer.modifiers);
    try testing.expectEqual(zui.Modifiers{ .shift = true }, events[4].pointer_move.pointer.modifiers);
    decoder.feed("\x1b[<0;1;1M", .zero);
    try testing.expectEqual(zui.Modifiers{}, decoder.take()[0].pointer_down.pointer.modifiers);
}

test "buttons are the ones held once the event has applied" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<0;1;1M\x1b[<2;1;1M\x1b[<32;2;1M\x1b[<0;2;1m\x1b[<2;2;1m\x1b[<35;3;1M", .zero);
    const events = decoder.take();
    try expectTags(&.{ .pointer_down, .pointer_down, .pointer_move, .pointer_up, .pointer_up, .pointer_move }, events);
    try testing.expectEqual(zui.Buttons.of(&.{.primary}), events[0].pointer_down.pointer.buttons);
    try testing.expectEqual(zui.Buttons.of(&.{ .primary, .secondary }), events[1].pointer_down.pointer.buttons);
    try testing.expectEqual(zui.Buttons.of(&.{ .primary, .secondary }), events[2].pointer_move.pointer.buttons);
    try testing.expectEqual(zui.Buttons.of(&.{.secondary}), events[3].pointer_up.pointer.buttons);
    try testing.expectEqual(zui.Button.primary, events[3].pointer_up.button);
    try testing.expect(events[4].pointer_up.pointer.buttons.isEmpty());
    try testing.expect(events[5].pointer_move.pointer.buttons.isEmpty());
}

test "motion with no button held ends a press whose release was lost" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<1;1;1M\x1b[<35;2;1M", .zero);
    const events = decoder.take();
    try testing.expectEqual(zui.Buttons.of(&.{.middle}), events[0].pointer_down.pointer.buttons);
    try testing.expect(events[1].pointer_move.pointer.buttons.isEmpty());
}

test "the buttons past the third are back, forward and two numbered ones" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<128;1;1M\x1b[<129;1;1M\x1b[<130;1;1M\x1b[<131;1;1M\x1b[<128;1;1m\x1b[<160;3;1M", .zero);
    const events = decoder.take();
    try expectTags(&.{ .pointer_down, .pointer_down, .pointer_down, .pointer_down, .pointer_up, .pointer_move }, events);
    try testing.expectEqual(zui.Button.back, events[0].pointer_down.button);
    try testing.expectEqual(zui.Button.forward, events[1].pointer_down.button);
    try testing.expectEqual(@as(zui.Button, @enumFromInt(5)), events[2].pointer_down.button);
    try testing.expectEqual(@as(zui.Button, @enumFromInt(6)), events[3].pointer_down.button);
    try testing.expectEqual(zui.Buttons.of(&.{ .forward, @as(zui.Button, @enumFromInt(5)), @as(zui.Button, @enumFromInt(6)) }), events[4].pointer_up.pointer.buttons);
    try testing.expectEqual(zui.Button.back, events[4].pointer_up.button);
    try testing.expect(events[5].pointer_move.pointer.buttons.contains(.back));
}

test "a wheel notch is one step in each of four directions, with the modifiers held" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[<64;1;1M\x1b[<65;1;1M\x1b[<66;1;1M\x1b[<67;1;1M\x1b[<85;3;2M", .zero);
    const wheels = decoder.take();
    try expectTags(&.{ .wheel, .wheel, .wheel, .wheel, .wheel }, wheels);
    const expected_deltas = [_][2]f32{ .{ 0, -1 }, .{ 0, 1 }, .{ -1, 0 }, .{ 1, 0 }, .{ 0, 1 } };
    for (expected_deltas, wheels) |delta, event| {
        try testing.expectEqual(delta, event.wheel.delta);
        try testing.expectEqual(zui.WheelUnit.steps, event.wheel.unit);
        try testing.expectEqual(zui.WheelDevice.wheel, event.wheel.device);
        try testing.expectEqual(zui.WheelPhase.none, event.wheel.phase);
    }
    try testing.expectEqual(zui.Modifiers{}, wheels[0].wheel.modifiers);
    try testing.expectEqual(zui.Modifiers{ .shift = true, .control = true }, wheels[4].wheel.modifiers);
    try testing.expectEqual([2]f32{ 2.5 * 8, 1.5 * 16 }, wheels[4].wheel.position);
}

test "function keys past F12, the menu key and a modifier of super" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[15~\x1b[17~\x1b[24~\x1b[25~\x1b[26~\x1b[28~\x1b[31~\x1b[32~\x1b[33~\x1b[34~\x1b[29~", .zero);
    const events = decoder.take();
    const expected = [_]zui.Key{ .f5, .f6, .f12, .f13, .f14, .f15, .f17, .f18, .f19, .f20, .menu };
    try testing.expectEqual(expected.len, events.len);
    for (expected, events) |key, event| try testing.expectEqual(key, event.key_down.key);
    decoder.feed("\x1b[3;9~\x1b[1;13A\x1b[25;2~", .zero);
    const chorded = decoder.take();
    try testing.expectEqual(zui.Chord{ .key = .delete, .modifiers = .{ .super = true } }, chordOf(chorded[0]));
    try testing.expectEqual(zui.Chord{ .key = .up, .modifiers = .{ .super = true, .control = true } }, chordOf(chorded[1]));
    try testing.expectEqual(zui.Chord{ .key = .f13, .modifiers = .{ .shift = true } }, chordOf(chorded[2]));
}

test "the keypad in application mode is keys, and text where it types" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1bOp\x1bOy\x1bOM", .zero);
    var events = decoder.take();
    try expectTags(&.{ .key_down, .text, .key_down, .text, .key_down }, events);
    try testing.expectEqual(zui.Key.numpad_0, events[0].key_down.key);
    try testing.expectEqualStrings("0", events[1].text);
    try testing.expectEqualStrings("9", events[3].text);
    try testing.expectEqual(zui.Key.numpad_9, events[2].key_down.key);
    try testing.expectEqual(zui.Key.numpad_enter, events[4].key_down.key);

    const operators = [_]struct { byte: u8, key: zui.Key, text: []const u8 }{
        .{ .byte = 'j', .key = .numpad_multiply, .text = "*" },
        .{ .byte = 'k', .key = .numpad_add, .text = "+" },
        .{ .byte = 'm', .key = .numpad_subtract, .text = "-" },
        .{ .byte = 'n', .key = .numpad_decimal, .text = "." },
        .{ .byte = 'o', .key = .numpad_divide, .text = "/" },
        .{ .byte = 'X', .key = .numpad_equals, .text = "=" },
    };
    for (operators) |operator| {
        decoder.feed(&.{ 0x1b, 'O', operator.byte }, .zero);
        events = decoder.take();
        try expectTags(&.{ .key_down, .text }, events);
        try testing.expectEqual(operator.key, events[0].key_down.key);
        try testing.expectEqualStrings(operator.text, events[1].text);
    }
}

test "arrows and function keys in SS3 form stay what they were" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1bOA\x1bOP\x1bOH", .zero);
    const events = decoder.take();
    try expectTags(&.{ .key_down, .key_down, .key_down }, events);
    try testing.expectEqual(zui.Key.up, events[0].key_down.key);
    try testing.expectEqual(zui.Key.f1, events[1].key_down.key);
    try testing.expectEqual(zui.Key.home, events[2].key_down.key);
}

test "a key from a terminal names no physical key" {
    var decoder: InputDecoder = .{};
    decoder.feed("a\x1b[A\x1bOp", .zero);
    for (decoder.take()) |event| {
        if (event == .key_down) try testing.expectEqual(zui.PhysicalKey.unidentified, event.key_down.physical);
    }
}

test "focus reports change the environment" {
    var decoder: InputDecoder = .{};
    decoder.feed("\x1b[O\x1b[I", .zero);
    const events = decoder.take();
    try testing.expect(!events[0].environment.window_focused);
    try testing.expect(events[1].environment.window_focused);
}

test "events that do not fit are counted" {
    var decoder: InputDecoder = .{};
    for (0..InputDecoder.event_capacity + 3) |_| decoder.feed("\x1b[A", .zero);
    try testing.expectEqual(@as(u32, 3), decoder.dropped_events);
    try testing.expectEqual(@as(usize, InputDecoder.event_capacity), decoder.take().len);
}

const std = @import("std");
const win32 = @import("win32.zig");
const TextSession = @import("../shared/text_session.zig").TextSession;

/// An IME's composition, as its input context holds it. Offsets are UTF-16 units.
pub const Composition = struct {
    units: []const u16,
    /// One for each unit.
    attributes: []const u8,
    caret: usize,

    /// `utf8` holds the text, and needs `utf8Capacity` of the units' count.
    pub fn preedit(self: Composition, utf8: []u8) TextSession.Preedit {
        const target = targetClause(self.attributes);
        return .{
            .text = utf8FromUtf16(self.units, utf8),
            .caret = utf8LenBefore(self.units, self.caret),
            .target = .{ utf8LenBefore(self.units, target[0]), utf8LenBefore(self.units, target[1]) },
        };
    }
};

/// The most UTF-8 bytes that many UTF-16 units become.
pub fn utf8Capacity(unit_count: usize) usize {
    return unit_count * 3;
}

const Character = struct {
    /// Null for a lone surrogate.
    codepoint: ?u21,
    unit_count: usize = 1,

    fn at(units: []const u16, index: usize) Character {
        const unit = units[index];
        if (!std.unicode.utf16IsHighSurrogate(unit)) return .{ .codepoint = if (std.unicode.utf16IsLowSurrogate(unit)) null else unit };
        if (index + 1 == units.len) return .{ .codepoint = null };
        const codepoint = std.unicode.utf16DecodeSurrogatePair(&.{ unit, units[index + 1] }) catch return .{ .codepoint = null };
        return .{ .codepoint = codepoint, .unit_count = 2 };
    }
};

/// Leaves out lone surrogates.
pub fn utf8FromUtf16(units: []const u16, utf8: []u8) []u8 {
    std.debug.assert(utf8.len >= utf8Capacity(units.len));
    var len: usize = 0;
    var index: usize = 0;
    while (index < units.len) {
        const character: Character = .at(units, index);
        index += character.unit_count;
        const codepoint = character.codepoint orelse continue;
        len += std.unicode.utf8Encode(codepoint, utf8[len..]) catch unreachable;
    }
    return utf8[0..len];
}

/// An offset inside a surrogate pair counts as the pair's start.
fn utf8LenBefore(units: []const u16, unit_offset: usize) u32 {
    var len: u32 = 0;
    var index: usize = 0;
    while (index < units.len) {
        const character: Character = .at(units, index);
        index += character.unit_count;
        if (index > unit_offset) break;
        if (character.codepoint) |codepoint| len += std.unicode.utf8CodepointSequenceLength(codepoint) catch unreachable;
    }
    return len;
}

/// `.{ 0, 0 }` when no clause is being converted.
fn targetClause(attributes: []const u8) [2]usize {
    const start = for (attributes, 0..) |attribute, index| {
        if (isTarget(attribute)) break index;
    } else return .{ 0, 0 };
    var end = start;
    while (end < attributes.len and isTarget(attributes[end])) end += 1;
    return .{ start, end };
}

fn isTarget(attribute: u8) bool {
    return attribute == win32.ATTR_TARGET_CONVERTED or attribute == win32.ATTR_TARGET_NOTCONVERTED;
}

/// The bytes `fillReconversion` needs for `text`, which must be UTF-8.
pub fn reconversionSize(text: []const u8) usize {
    return @sizeOf(win32.RECONVERTSTRING) + (utf16Len(text) + 1) * @sizeOf(u16);
}

/// Gives the IME `text`, with `selection`, in bytes, as what it may convert again.
/// False when the block `destination` heads, `dwSize` bytes, is too small.
pub fn fillReconversion(destination: *win32.RECONVERTSTRING, text: []const u8, selection: [2]usize) bool {
    if (destination.dwSize < reconversionSize(text)) return false;
    const start = utf16Len(text[0..@min(selection[0], selection[1])]);
    const end = utf16Len(text[0..@max(selection[0], selection[1])]);
    const selected_len: u32 = @intCast(end - start);
    const selected_offset: u32 = @intCast(start * @sizeOf(u16));
    const text_len = utf16Len(text);
    destination.* = .{
        .dwSize = destination.dwSize,
        .dwStrLen = @intCast(text_len),
        .dwStrOffset = @sizeOf(win32.RECONVERTSTRING),
        .dwCompStrLen = selected_len,
        .dwCompStrOffset = selected_offset,
        .dwTargetStrLen = selected_len,
        .dwTargetStrOffset = selected_offset,
    };
    const block: [*]align(@alignOf(win32.RECONVERTSTRING)) u8 = @ptrCast(destination);
    const units: [*]u16 = @ptrCast(@alignCast(block + @sizeOf(win32.RECONVERTSTRING)));
    _ = std.unicode.utf8ToUtf16Le(units[0..text_len], text) catch unreachable;
    units[text_len] = 0;
    return true;
}

/// The bytes of `text` the IME asks to convert again, or null when it asks about another text.
pub fn reconversionRange(asked: *const win32.RECONVERTSTRING, text: []const u8) ?[2]usize {
    const text_len = utf16Len(text);
    const start: usize = asked.dwCompStrOffset / @sizeOf(u16);
    if (asked.dwStrLen != text_len or start > text_len or asked.dwCompStrLen > text_len - start) return null;
    return .{ utf8OffsetOf(text, start), utf8OffsetOf(text, start + asked.dwCompStrLen) };
}

fn utf16Len(text: []const u8) usize {
    return std.unicode.calcUtf16LeLen(text) catch unreachable;
}

fn utf8OffsetOf(text: []const u8, unit_offset: usize) usize {
    var units: usize = 0;
    var offset: usize = 0;
    while (offset < text.len) {
        const sequence_len = std.unicode.utf8ByteSequenceLength(text[offset]) catch unreachable;
        units += if (sequence_len == 4) 2 else 1;
        if (units > unit_offset) break;
        offset += sequence_len;
    }
    return offset;
}

/// A window's input context, or the test's stand-in for it.
pub const Context = union(enum) {
    system: struct { hwnd: win32.HWND, handle: win32.HIMC },
    fake: *ImeFake,

    pub const Units = struct {
        kept: []const u16,
        /// Units past the buffer.
        left_out: usize,
    };

    /// Null while the window has no IME.
    pub fn open(hwnd: win32.HWND, fake: ?*ImeFake) ?Context {
        if (fake) |stand_in| return .{ .fake = stand_in };
        return .{ .system = .{ .hwnd = hwnd, .handle = win32.ImmGetContext(hwnd) orelse return null } };
    }

    pub fn close(self: Context) void {
        switch (self) {
            .system => |system| _ = win32.ImmReleaseContext(system.hwnd, system.handle),
            .fake => {},
        }
    }

    pub fn result(self: Context, buffer: []u16) Units {
        return self.readUnits(win32.GCS_RESULTSTR, buffer);
    }

    pub fn composing(self: Context, buffer: []u16) Units {
        return self.readUnits(win32.GCS_COMPSTR, buffer);
    }

    pub fn attributes(self: Context, buffer: []u8) []const u8 {
        return buffer[0..@min(self.read(win32.GCS_COMPATTR, buffer), buffer.len)];
    }

    /// In UTF-16 units. Past the composition when the IME gives none.
    pub fn caret(self: Context) usize {
        return switch (self) {
            .system => |system| {
                const position = win32.ImmGetCompositionStringW(system.handle, win32.GCS_CURSORPOS, null, 0);
                return if (position < 0) std.math.maxInt(usize) else @as(u16, @truncate(@as(u32, @bitCast(position))));
            },
            .fake => |fake| fake.caret,
        };
    }

    pub fn cancel(self: Context) void {
        switch (self) {
            .system => |system| _ = win32.ImmNotifyIME(system.handle, win32.NI_COMPOSITIONSTR, win32.CPS_CANCEL, 0),
            .fake => |fake| fake.cancels += 1,
        }
    }

    /// In client pixels.
    pub fn placeWindowsAt(self: Context, caret_rect: win32.RECT) void {
        const candidates: win32.CANDIDATEFORM = .{ .dwStyle = win32.CFS_EXCLUDE, .ptCurrentPos = .{ .x = caret_rect.left, .y = caret_rect.bottom }, .rcArea = caret_rect };
        switch (self) {
            .system => |system| {
                _ = win32.ImmSetCompositionWindow(system.handle, &.{ .dwStyle = win32.CFS_FORCE_POSITION, .ptCurrentPos = .{ .x = caret_rect.left, .y = caret_rect.top } });
                _ = win32.ImmSetCandidateWindow(system.handle, &candidates);
            },
            .fake => |fake| {
                fake.placements += 1;
                fake.candidates = candidates;
            },
        }
    }

    fn readUnits(self: Context, kind: win32.DWORD, buffer: []u16) Units {
        const len = self.read(kind, std.mem.sliceAsBytes(buffer)) / @sizeOf(u16);
        const kept = @min(len, buffer.len);
        return .{ .kept = buffer[0..kept], .left_out = len - kept };
    }

    /// Fills as much of `buffer` as there is, and returns how many bytes there are.
    fn read(self: Context, kind: win32.DWORD, buffer: []u8) usize {
        switch (self) {
            .system => |system| {
                const copied = win32.ImmGetCompositionStringW(system.handle, kind, buffer.ptr, @intCast(buffer.len));
                if (copied < buffer.len) return @intCast(@max(copied, 0));
                return @intCast(@max(copied, win32.ImmGetCompositionStringW(system.handle, kind, null, 0)));
            },
            .fake => |fake| {
                const bytes = switch (kind) {
                    win32.GCS_RESULTSTR => std.mem.sliceAsBytes(fake.result),
                    win32.GCS_COMPSTR => std.mem.sliceAsBytes(fake.composing),
                    win32.GCS_COMPATTR => fake.attributes,
                    else => unreachable,
                };
                const copied = @min(bytes.len, buffer.len);
                @memcpy(buffer[0..copied], bytes[0..copied]);
                return bytes.len;
            },
        }
    }
};

/// Set its strings, then send the window the IME's messages.
pub const ImeFake = struct {
    result: []const u16 = &.{},
    composing: []const u16 = &.{},
    attributes: []const u8 = &.{},
    caret: usize = 0,
    cancels: u32 = 0,
    placements: u32 = 0,
    candidates: ?win32.CANDIDATEFORM = null,
};

const L = std.unicode.utf8ToUtf16LeStringLiteral;
const testing = std.testing;

test "an IME's UTF-16 becomes UTF-8 without its lone surrogates, and its offsets bytes" {
    const units = [_]u16{ 'a', 0xDE00, 0x65E5, 0xD83D, 0xDE00, 'b', 0xD83D };
    var utf8: [utf8Capacity(units.len)]u8 = undefined;
    try testing.expectEqualStrings("a\u{65e5}\u{1f600}b", utf8FromUtf16(&units, &utf8));
    for ([_]u32{ 0, 1, 1, 4, 4, 8, 9, 9, 9 }, 0..) |bytes, unit_offset| try testing.expectEqual(bytes, utf8LenBefore(&units, unit_offset));
}

test "an IME's target clause is the first run of units being converted" {
    try testing.expectEqual([2]usize{ 0, 0 }, targetClause(&.{ win32.ATTR_INPUT, win32.ATTR_CONVERTED }));
    try testing.expectEqual([2]usize{ 1, 3 }, targetClause(&.{ win32.ATTR_CONVERTED, win32.ATTR_TARGET_CONVERTED, win32.ATTR_TARGET_CONVERTED, win32.ATTR_CONVERTED }));
    try testing.expectEqual([2]usize{ 1, 2 }, targetClause(&.{ win32.ATTR_INPUT, win32.ATTR_TARGET_NOTCONVERTED }));
}

test "an IME's reconversion block holds the text and the selection, and a range asked for comes back in bytes" {
    const text = "a\u{1f600}\u{65e5}b";
    var block: [96]u8 align(@alignOf(win32.RECONVERTSTRING)) = @splat(0xAA);
    const reconversion: *win32.RECONVERTSTRING = @ptrCast(&block);
    reconversion.dwSize = @intCast(reconversionSize(text) - 1);
    try testing.expect(!fillReconversion(reconversion, text, .{ 0, 0 }));
    reconversion.dwSize = @intCast(reconversionSize(text));
    try testing.expect(fillReconversion(reconversion, text, .{ 8, 1 }));
    try testing.expectEqual(win32.RECONVERTSTRING{ .dwSize = 44, .dwStrLen = 5, .dwStrOffset = 32, .dwCompStrLen = 3, .dwCompStrOffset = 2, .dwTargetStrLen = 3, .dwTargetStrOffset = 2 }, reconversion.*);
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(L(text)[0..6]), block[32..44]);
    try testing.expectEqual(@as(u8, 0xAA), block[44]);

    try testing.expectEqual([2]usize{ 1, 8 }, reconversionRange(reconversion, text).?);
    reconversion.dwCompStrLen = 5;
    try testing.expectEqual(null, reconversionRange(reconversion, text));
    reconversion.dwCompStrLen = 1;
    try testing.expectEqual(null, reconversionRange(reconversion, "another text"));
}

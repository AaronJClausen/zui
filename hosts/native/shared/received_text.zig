const std = @import("std");

pub const Repaired = struct {
    /// Bytes written to the buffer.
    len: usize,
    /// Bytes of the received text not taken: what the buffer had no room for,
    /// and a character cut short.
    left_out_bytes: usize,
};

/// Copies `received` into `buffer` with each invalid sequence, a bad lead
/// byte or a lead with the continuation bytes after it, as U+FFFD. A
/// character cut off at the end of `received` is left out when
/// `received_is_cut_short`, and is invalid otherwise.
pub fn utf8Repaired(received: []const u8, received_is_cut_short: bool, buffer: []u8) Repaired {
    var read: usize = 0;
    var written: usize = 0;
    while (read < received.len) {
        const sequence = sequenceAt(received[read..], received_is_cut_short) orelse break;
        const bytes: []const u8 = if (sequence.valid) received[read..][0..sequence.len] else &std.unicode.replacement_character_utf8;
        if (bytes.len > buffer.len - written) break;
        @memcpy(buffer[written..][0..bytes.len], bytes);
        written += bytes.len;
        read += sequence.len;
    }
    return .{ .len = written, .left_out_bytes = received.len - read };
}

const Sequence = struct { len: usize, valid: bool };

fn sequenceAt(bytes: []const u8, is_cut_short: bool) ?Sequence {
    const expected_len: usize = std.unicode.utf8ByteSequenceLength(bytes[0]) catch return .{ .len = 1, .valid = false };
    if (expected_len <= bytes.len) {
        if (std.unicode.utf8Decode(bytes[0..expected_len])) |_| return .{ .len = expected_len, .valid = true } else |_| {}
    }
    var continuation_len: usize = 1;
    while (continuation_len < expected_len and continuation_len < bytes.len and isContinuation(bytes[continuation_len])) continuation_len += 1;
    if (is_cut_short and continuation_len == bytes.len and bytes.len < expected_len) return null;
    return .{ .len = continuation_len, .valid = false };
}

fn isContinuation(byte: u8) bool {
    return byte & 0xC0 == 0x80;
}

/// The byte two hexadecimal digits spell; null for anything else, a sign
/// included.
pub fn byteOfHexDigits(digits: *const [2]u8) ?u8 {
    const high = std.fmt.charToDigit(digits[0], 16) catch return null;
    const low = std.fmt.charToDigit(digits[1], 16) catch return null;
    return high << 4 | low;
}

const testing = std.testing;

fn expectRepaired(expected: []const u8, expected_left_out: usize, received: []const u8, is_cut_short: bool, capacity: usize) !void {
    var buffer: [64]u8 = undefined;
    const repaired = utf8Repaired(received, is_cut_short, buffer[0..capacity]);
    try testing.expectEqualStrings(expected, buffer[0..repaired.len]);
    try testing.expectEqual(expected_left_out, repaired.left_out_bytes);
}

test "valid text passes through, and each invalid sequence becomes one replacement character" {
    try expectRepaired("caf\u{E9} \u{2713} \u{1F600}", 0, "caf\u{E9} \u{2713} \u{1F600}", false, 64);
    try expectRepaired("caf\u{FFFD}!", 0, "caf\xe9!", false, 64);
    try expectRepaired("\u{FFFD}\u{FFFD}", 0, "\xff\xfe", false, 64);
    try expectRepaired("a\u{FFFD}b", 0, "a\xe2\x82b", false, 64);
    try expectRepaired("\u{FFFD}", 0, "\xed\xa0\x80", false, 64);
    try expectRepaired("\u{FFFD}", 0, "\xc0\x80", false, 64);
    try expectRepaired("\u{FFFD}\u{FFFD}", 0, "\x80\x80", false, 64);
}

test "a character cut off at the end is left out when the text is cut short, and invalid when it is not" {
    try expectRepaired("ab", 2, "ab\xe2\x82", true, 64);
    try expectRepaired("ab\u{FFFD}", 0, "ab\xe2\x82", false, 64);
    try expectRepaired("ab\u{FFFD}c", 0, "ab\xe2\x82c", true, 64);
}

test "text that does not fit the buffer is cut at a character, and the rest is counted" {
    try expectRepaired("a\u{FFFD}", 1, "a\xffb", false, 4);
    try expectRepaired("a", 3, "a\u{2713}", false, 3);
    try expectRepaired("", 1, "\xff", false, 2);
}

test "two hexadecimal digits spell a byte, and a sign or any other character does not" {
    try testing.expectEqual(@as(?u8, 0xff), byteOfHexDigits("fF"));
    try testing.expectEqual(@as(?u8, 0x05), byteOfHexDigits("05"));
    try testing.expectEqual(@as(?u8, null), byteOfHexDigits("+5"));
    try testing.expectEqual(@as(?u8, null), byteOfHexDigits("-5"));
    try testing.expectEqual(@as(?u8, null), byteOfHexDigits("zz"));
    try testing.expectEqual(@as(?u8, null), byteOfHexDigits("_5"));
}

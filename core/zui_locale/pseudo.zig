const std = @import("std");
const template = @import("template.zig");

pub const accented_tag = "en-XA";
pub const mirrored_tag = "ar-XB";

const accented_lowercase = [26]u21{ 'å', 'b', 'ç', 'ď', 'é', 'f', 'ĝ', 'ĥ', 'î', 'ĵ', 'ķ', 'ļ', 'm', 'ñ', 'ö', 'p', 'q', 'ŕ', 'š', 'ţ', 'û', 'v', 'ŵ', 'x', 'ý', 'ž' };
const accented_uppercase = [26]u21{ 'Å', 'B', 'Ç', 'Ď', 'É', 'F', 'Ĝ', 'Ĥ', 'Î', 'Ĵ', 'Ķ', 'Ļ', 'M', 'Ñ', 'Ö', 'P', 'Q', 'Ŕ', 'Š', 'Ţ', 'Û', 'V', 'Ŵ', 'X', 'Ý', 'Ž' };

fn accentedCodepoint(byte: u8) u21 {
    if (std.ascii.isLower(byte)) return accented_lowercase[byte - 'a'];
    if (std.ascii.isUpper(byte)) return accented_uppercase[byte - 'A'];
    return byte;
}

fn fortyPercentRoundedUp(codepoints: usize) usize {
    return (codepoints * 2 + 4) / 5;
}

/// An accented ASCII letter takes two bytes at most.
fn boundOf(comptime encoded: []const u8) usize {
    return encoded.len * 2 + fortyPercentRoundedUp(encoded.len) + 2;
}

/// Accents, lengthens and brackets `encoded`, leaving its placeholders as they
/// are.
pub fn message(comptime encoded: []const u8) []const u8 {
    var buffer: [boundOf(encoded)]u8 = undefined;
    var len: usize = 0;
    var codepoints: usize = 0;
    buffer[len] = '[';
    len += 1;
    var index: usize = 0;
    while (index < encoded.len) {
        if (encoded[index] == template.marker) {
            @memcpy(buffer[len..][0..template.encoded_placeholder_bytes], encoded[index..][0..template.encoded_placeholder_bytes]);
            len += template.encoded_placeholder_bytes;
            index += template.encoded_placeholder_bytes;
            continue;
        }
        const width = std.unicode.utf8ByteSequenceLength(encoded[index]) catch unreachable;
        if (width == 1) {
            len += std.unicode.utf8Encode(accentedCodepoint(encoded[index]), buffer[len..]) catch unreachable;
        } else {
            @memcpy(buffer[len..][0..width], encoded[index..][0..width]);
            len += width;
        }
        index += width;
        codepoints += 1;
    }
    for (0..fortyPercentRoundedUp(codepoints)) |_| {
        buffer[len] = '~';
        len += 1;
    }
    buffer[len] = ']';
    len += 1;
    const final = buffer[0..len].*;
    return &final;
}

const std = @import("std");
const template = @import("template.zig");

pub const accented_tag = "en-XA";
pub const mirrored_tag = "ar-XB";

/// Each letter's accented form; a letter with none in Latin-1 Supplement
/// or Latin Extended-A stays as it is.
const lowercase = [26]u21{ 'å', 'b', 'ç', 'ď', 'é', 'f', 'ĝ', 'ĥ', 'î', 'ĵ', 'ķ', 'ļ', 'm', 'ñ', 'ö', 'p', 'q', 'ŕ', 'š', 'ţ', 'û', 'v', 'ŵ', 'x', 'ý', 'ž' };
const uppercase = [26]u21{ 'Å', 'B', 'Ç', 'Ď', 'É', 'F', 'Ĝ', 'Ĥ', 'Î', 'Ĵ', 'Ķ', 'Ļ', 'M', 'Ñ', 'Ö', 'P', 'Q', 'Ŕ', 'Š', 'Ţ', 'Û', 'V', 'Ŵ', 'X', 'Ý', 'Ž' };

fn accentedCodepoint(byte: u8) u21 {
    if (std.ascii.isLower(byte)) return lowercase[byte - 'a'];
    if (std.ascii.isUpper(byte)) return uppercase[byte - 'A'];
    return byte;
}

/// The fewest `~` that lengthen `codepoints` by 40%: their 40%, rounded up.
fn lengtheningOf(codepoints: usize) usize {
    return (codepoints * 2 + 4) / 5;
}

/// The longest `encoded` can become: an ASCII letter gains a byte, and
/// the brackets and the lengthening are the rest.
fn boundOf(comptime encoded: []const u8) usize {
    return encoded.len * 2 + lengtheningOf(encoded.len) + 2;
}

/// `encoded`, a message whose placeholders are `template.marker`, an index
/// and an option, accented outside them, lengthened and bracketed.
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
    for (0..lengtheningOf(codepoints)) |_| {
        buffer[len] = '~';
        len += 1;
    }
    buffer[len] = ']';
    len += 1;
    const final = buffer[0..len].*;
    return &final;
}

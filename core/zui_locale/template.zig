const std = @import("std");
const formatting = @import("formatting.zig");
const Problem = @import("problem.zig").Problem;
const Output = formatting.Output;

pub const Kind = enum(u8) { text, int, number, percent, date, time, datetime };

pub const default_text_bytes = 64;
pub const max_text_bytes = 4096;
pub const max_placeholders = 255;

/// Starts a placeholder in an encoded message, followed by its index among
/// the base's placeholders and its option. UTF-8 never has this byte.
pub const marker: u8 = 0xFF;
pub const encoded_placeholder_bytes = 3;

pub const Placeholder = struct {
    name: []const u8,
    kind: Kind,
    /// A `text`'s most bytes; a `number`'s or `percent`'s fraction digits;
    /// a `date`'s, `time`'s or `datetime`'s `Length`.
    option: u16,
    /// As the catalog wrote it, braces included.
    written: []const u8,

    /// Whether `other` takes the same argument, so is the same placeholder
    /// in another language.
    pub fn matches(self: Placeholder, other: Placeholder) bool {
        return self.kind == other.kind and (self.kind != .text or self.option == other.option);
    }
};

pub const Rejected = error{Rejected};

pub fn reject(problem: *Problem, found: Problem) Rejected {
    problem.* = found;
    return error.Rejected;
}

pub const Token = union(enum) { literal: []const u8, placeholder: Placeholder };

/// A message's literal text and placeholders, `{{` and `}}` read as a brace.
pub const Tokenizer = struct {
    source: []const u8,
    index: usize = 0,

    pub fn next(self: *Tokenizer, problem: *Problem) Rejected!?Token {
        const source = self.source;
        if (self.index >= source.len) return null;
        const start = self.index;
        const byte = source[start];
        if (byte == '{' or byte == '}') {
            if (start + 1 < source.len and source[start + 1] == byte) {
                self.index += 2;
                return .{ .literal = source[start..][0..1] };
            }
            if (byte == '}') return reject(problem, .{ .unopened_brace = start });
            const close = std.mem.indexOfAnyPos(u8, source, start + 1, "{}") orelse return reject(problem, .{ .unclosed_brace = start });
            if (source[close] == '{') return reject(problem, .{ .unclosed_brace = start });
            self.index = close + 1;
            return .{ .placeholder = try parsePlaceholder(source[start .. close + 1], problem) };
        }
        const end = std.mem.indexOfAnyPos(u8, source, start, "{}") orelse source.len;
        self.index = end;
        return .{ .literal = source[start..end] };
    }
};

fn isName(name: []const u8) bool {
    if (name.len == 0 or std.ascii.isDigit(name[0])) return false;
    for (name) |byte| {
        if (!(std.ascii.isLower(byte) or std.ascii.isDigit(byte) or byte == '_')) return false;
    }
    return true;
}

fn parseOption(text: []const u8, lowest: u16, highest: u16) ?u16 {
    if (text.len == 0 or text.len > 4) return null;
    var value: u16 = 0;
    for (text) |byte| {
        if (!std.ascii.isDigit(byte)) return null;
        value = value * 10 + (byte - '0');
    }
    return if (value >= lowest and value <= highest) value else null;
}

fn parsePlaceholder(written: []const u8, problem: *Problem) Rejected!Placeholder {
    const inside = written[1 .. written.len - 1];
    const malformed: Problem = .{ .malformed_placeholder = written };
    const colon = std.mem.indexOfScalar(u8, inside, ':') orelse return reject(problem, malformed);
    const name = inside[0..colon];
    if (!isName(name)) return reject(problem, malformed);
    const typed = inside[colon + 1 ..];
    const dot = std.mem.indexOfScalar(u8, typed, '.');
    const kind = std.meta.stringToEnum(Kind, typed[0 .. dot orelse typed.len]) orelse return reject(problem, malformed);
    const out_of_range: Problem = .{ .option_out_of_range = .{ .written = written, .kind = kind } };
    const option: u16 = if (dot) |at| option: {
        const text = typed[at + 1 ..];
        const parsed: ?u16 = switch (kind) {
            .text => parseOption(text, 1, max_text_bytes),
            .int => null,
            .number, .percent => parseOption(text, 0, formatting.max_fraction_digits),
            .date, .time, .datetime => if (std.mem.eql(u8, text, "short")) 0 else if (std.mem.eql(u8, text, "medium")) 1 else null,
        };
        break :option parsed orelse return reject(problem, out_of_range);
    } else if (kind == .text) default_text_bytes else 0;
    return .{ .name = name, .kind = kind, .option = option, .written = written };
}

pub fn indexOf(placeholders: []const Placeholder, name: []const u8) ?usize {
    for (placeholders, 0..) |placeholder, index| {
        if (std.mem.eql(u8, placeholder.name, name)) return index;
    }
    return null;
}

/// The placeholders of one message, in the order they first appear.
pub const PlaceholderList = struct {
    items: [max_placeholders]Placeholder = undefined,
    len: usize = 0,

    pub fn slice(self: *const PlaceholderList) []const Placeholder {
        return self.items[0..self.len];
    }

    /// Adds `source`'s placeholders not yet in the list.
    pub fn collect(self: *PlaceholderList, source: []const u8, problem: *Problem) Rejected!void {
        var tokens: Tokenizer = .{ .source = source };
        while (try tokens.next(problem)) |token| switch (token) {
            .literal => {},
            .placeholder => |found| if (indexOf(self.slice(), found.name)) |index| {
                const first = self.items[index];
                if (!first.matches(found)) return reject(problem, .{ .placeholder_differs = .{ .written = found.written, .expected = first.written } });
            } else {
                if (self.len == max_placeholders) return reject(problem, .too_many_placeholders);
                self.items[self.len] = found;
                self.len += 1;
            },
        };
    }
};

pub const Seen = std.StaticBitSet(max_placeholders);

/// Writes `source` into `out` with each placeholder as `marker`, its index
/// in `expected` and its option. `out` may begin where `source` does: no
/// placeholder is written in more bytes than it is read from.
pub fn encode(source: []const u8, expected: []const Placeholder, seen: *Seen, out: *Output, problem: *Problem) Rejected!void {
    var tokens: Tokenizer = .{ .source = source };
    while (try tokens.next(problem)) |token| switch (token) {
        .literal => |literal| out.writeFromLaterInBuffer(literal),
        .placeholder => |found| {
            const index = indexOf(expected, found.name) orelse return reject(problem, .{ .extra_placeholder = found.written });
            if (!expected[index].matches(found)) return reject(problem, .{ .placeholder_differs = .{ .written = found.written, .expected = expected[index].written } });
            seen.set(index);
            const option: u8 = if (found.kind == .text) 0 else @intCast(found.option);
            out.writeFromLaterInBuffer(&.{ marker, @intCast(index), option });
        },
    };
}

/// Fails on the first of `expected` no form had.
pub fn checkSeen(expected: []const Placeholder, seen: *const Seen, problem: *Problem) Rejected!void {
    for (expected, 0..) |placeholder, index| {
        if (!seen.isSet(index)) return reject(problem, .{ .lacking_placeholder = placeholder.written });
    }
}

/// The longest result of `encoded` in a locale of `capacities`.
pub fn resultCapacity(encoded: []const u8, expected: []const Placeholder, capacities: *const formatting.Capacities) usize {
    var total: usize = 0;
    var index: usize = 0;
    while (index < encoded.len) {
        if (encoded[index] != marker) {
            total += 1;
            index += 1;
            continue;
        }
        const placeholder = expected[encoded[index + 1]];
        const option = encoded[index + 2];
        total += switch (placeholder.kind) {
            .text => placeholder.option,
            .int => capacities.int,
            .number => capacities.number[option],
            .percent => capacities.percent[option],
            .date => capacities.date[option],
            .time => capacities.time[option],
            .datetime => capacities.date_time[option],
        };
        index += encoded_placeholder_bytes;
    }
    return total;
}

const std = @import("std");

const Token = std.zig.Token;

/// Where a ZON file stopped being what its reader expected: its line and
/// column, counted from 1, and what was expected there.
pub const Problem = struct {
    line: u32,
    column: u32,
    expected: []const u8,
};

/// A ZON file's tokens, read one at a time through `std.zig.Tokenizer`
/// without allocating; the first failure is kept as a `Problem`.
pub const Cursor = struct {
    source: [:0]const u8,
    tokenizer: std.zig.Tokenizer,
    token: Token,
    problem: ?Problem = null,

    pub const Malformed = error{Malformed};

    /// On the first token of `source`.
    pub fn init(source: [:0]const u8) Cursor {
        var tokenizer: std.zig.Tokenizer = .init(source);
        const first = tokenizer.next();
        return .{ .source = source, .tokenizer = tokenizer, .token = first };
    }

    pub fn advance(cursor: *Cursor) void {
        cursor.token = cursor.tokenizer.next();
    }

    /// The current token's bytes.
    pub fn text(cursor: *const Cursor) []const u8 {
        return cursor.source[cursor.token.loc.start..cursor.token.loc.end];
    }

    /// Keeps the current token's place as the problem, `expected` there.
    pub fn fail(cursor: *Cursor, expected: []const u8) Malformed {
        var line: u32 = 1;
        var column: u32 = 1;
        for (cursor.source[0..cursor.token.loc.start]) |byte| {
            if (byte == '\n') {
                line += 1;
                column = 1;
            } else {
                column += 1;
            }
        }
        cursor.problem = .{ .line = line, .column = column, .expected = expected };
        return error.Malformed;
    }

    /// Steps past a token of `tag`, or fails with `expected`.
    pub fn expect(cursor: *Cursor, tag: Token.Tag, expected: []const u8) Malformed!void {
        if (cursor.token.tag != tag) return cursor.fail(expected);
        cursor.advance();
    }

    /// Steps past a token of `tag` if it is the current one.
    pub fn skipped(cursor: *Cursor, tag: Token.Tag) bool {
        if (cursor.token.tag != tag) return false;
        cursor.advance();
        return true;
    }

    /// A number literal, negative after a `-`, as its bytes and sign.
    pub fn number(cursor: *Cursor, expected: []const u8) Malformed!Number {
        const negative = cursor.skipped(.minus);
        if (cursor.token.tag != .number_literal) return cursor.fail(expected);
        return .{ .digits = cursor.text(), .negative = negative };
    }

    pub const Number = struct { digits: []const u8, negative: bool };
};

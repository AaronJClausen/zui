const std = @import("std");
const zui = @import("zui");

/// The longest key a verdict keeps.
pub const max_key_bytes = 384;

/// The longest remark a verdict keeps; a longer one is cut.
pub const max_remark_bytes = 256;

/// What a reviewer said of a permutation.
pub const Judgement = enum { accepted, flagged };

/// A reviewer's verdict on one permutation, as drawn when it was given:
/// its command hash. A verdict whose hash no longer matches is stale.
pub const Verdict = struct {
    key_bytes: [max_key_bytes]u8 = undefined,
    key_len: u16 = 0,
    hash: u64,
    judgement: Judgement,
    remark_bytes: [max_remark_bytes]u8 = undefined,
    remark_len: u16 = 0,
    /// The part of the stage the remark is about, in stage units.
    region: ?zui.Rect = null,

    /// The `PermutationKey`, formatted, the verdict was given under.
    pub fn key(verdict: *const Verdict) []const u8 {
        return verdict.key_bytes[0..verdict.key_len];
    }

    /// What the reviewer wrote, or nothing.
    pub fn remark(verdict: *const Verdict) []const u8 {
        return verdict.remark_bytes[0..verdict.remark_len];
    }
};

/// A verdict as given to `Verdicts.put`, its texts copied in.
pub const Given = struct {
    key: []const u8,
    hash: u64,
    judgement: Judgement,
    remark: []const u8 = "",
    region: ?zui.Rect = null,
};

/// What `Verdicts.read` found: how many verdicts the file held and, if it
/// is not a verdict file, where it stopped being one. Every verdict before
/// that point is kept.
pub const ReadOutcome = struct {
    in_file: u32 = 0,
    problem: ?Problem = null,

    pub const Problem = struct {
        line: u32,
        column: u32,
        expected: []const u8,
    };
};

/// The verdicts of a review, in room given at `init`, sorted by key. A
/// file or a session with more than fits keeps the first and counts the
/// rest in `dropped`, as every limit does. The file is ZON:
///
/// ```zig
/// .{
///     .verdicts = .{
///         .{ .key = "zui_widgets.previews.Button/short/theme=light,…", .hash = 0x5e1f0c2a9b7d4e33, .judgement = .accepted },
///         .{ .key = "zui_widgets.previews.Chip/long/theme=dark,…", .hash = 0x0b9d27c4e1f35a86, .judgement = .flagged, .remark = "The close button sits on the label", .region = .{ 120, 24, 32, 32 } },
///     },
/// }
/// ```
pub const Verdicts = struct {
    room: []Verdict,
    len: usize = 0,
    /// Verdicts left out for want of room.
    dropped: u32 = 0,
    /// Verdicts left out because their key was longer than `max_key_bytes`.
    keys_too_long: u32 = 0,
    /// Remarks cut at `max_remark_bytes`.
    remarks_cut: u32 = 0,

    /// No verdicts, in `room`, which outlives them.
    pub fn init(room: []Verdict) Verdicts {
        return .{ .room = room };
    }

    /// Forgets every verdict and every count.
    pub fn clear(verdicts: *Verdicts) void {
        verdicts.* = .init(verdicts.room);
    }

    /// Every verdict kept, sorted by key.
    pub fn slice(verdicts: *const Verdicts) []const Verdict {
        return verdicts.room[0..verdicts.len];
    }

    /// True when every verdict given or read was kept whole.
    pub fn keptEverything(verdicts: *const Verdicts) bool {
        return verdicts.dropped == 0 and verdicts.keys_too_long == 0 and verdicts.remarks_cut == 0;
    }

    /// The verdict on the permutation `key` names, a `PermutationKey`
    /// formatted.
    pub fn find(verdicts: *const Verdicts, key: []const u8) ?*const Verdict {
        const place = verdicts.placeOf(key);
        return if (place.found) &verdicts.room[place.index] else null;
    }

    const Place = struct { index: usize, found: bool };

    fn placeOf(verdicts: *const Verdicts, key: []const u8) Place {
        var low: usize = 0;
        var high: usize = verdicts.len;
        while (low < high) {
            const middle = low + (high - low) / 2;
            switch (std.mem.order(u8, verdicts.room[middle].key(), key)) {
                .lt => low = middle + 1,
                .gt => high = middle,
                .eq => return .{ .index = middle, .found = true },
            }
        }
        return .{ .index = low, .found = false };
    }

    /// Keeps `given`, replacing the verdict of its key; false when it is
    /// left out, as `dropped` or `keys_too_long` count.
    pub fn put(verdicts: *Verdicts, given: Given) bool {
        if (given.key.len > max_key_bytes) {
            verdicts.keys_too_long += 1;
            return false;
        }
        const place = verdicts.placeOf(given.key);
        if (!place.found) {
            if (verdicts.len == verdicts.room.len) {
                verdicts.dropped += 1;
                return false;
            }
            std.mem.copyBackwards(Verdict, verdicts.room[place.index + 1 .. verdicts.len + 1], verdicts.room[place.index..verdicts.len]);
            verdicts.len += 1;
        }
        const verdict = &verdicts.room[place.index];
        verdict.* = .{ .hash = given.hash, .judgement = given.judgement, .region = given.region };
        @memcpy(verdict.key_bytes[0..given.key.len], given.key);
        verdict.key_len = @intCast(given.key.len);
        const remark = cutAtCharacter(given.remark, max_remark_bytes);
        if (remark.len < given.remark.len) verdicts.remarks_cut += 1;
        @memcpy(verdict.remark_bytes[0..remark.len], remark);
        verdict.remark_len = @intCast(remark.len);
        return true;
    }

    /// Writes every verdict, sorted by key, one to a line.
    pub fn write(verdicts: *const Verdicts, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        if (verdicts.len == 0) return writer.writeAll(".{\n    .verdicts = .{},\n}\n");
        try writer.writeAll(".{\n    .verdicts = .{\n");
        for (verdicts.slice()) |*verdict| {
            try writer.print("        .{{ .key = \"{f}\", .hash = 0x{x:0>16}, .judgement = .{t}", .{ std.zig.fmtString(verdict.key()), verdict.hash, verdict.judgement });
            if (verdict.remark_len != 0) try writer.print(", .remark = \"{f}\"", .{std.zig.fmtString(verdict.remark())});
            if (verdict.region) |region| try writer.print(", .region = .{{ {d}, {d}, {d}, {d} }}", .{ region.x, region.y, region.width, region.height });
            try writer.writeAll(" },\n");
        }
        try writer.writeAll("    },\n}\n");
    }

    /// Replaces the verdicts with those `source`, a verdict file, holds.
    pub fn read(verdicts: *Verdicts, source: [:0]const u8) ReadOutcome {
        verdicts.clear();
        var parser: Parser = .{ .source = source, .tokenizer = .init(source), .verdicts = verdicts };
        parser.advance();
        parser.file() catch {};
        return parser.outcome;
    }
};

/// `text` cut to at most `limit` bytes, at a character's start.
pub fn cutAtCharacter(text: []const u8, limit: usize) []const u8 {
    if (text.len <= limit) return text;
    var kept = limit;
    while (kept > 0 and text[kept] & 0b1100_0000 == 0b1000_0000) kept -= 1;
    return text[0..kept];
}

fn withoutPartialCharacter(text: []const u8) []const u8 {
    var start = text.len;
    while (start > 0 and text.len - start < 4) {
        start -= 1;
        if (text[start] & 0b1100_0000 != 0b1000_0000) break;
    }
    if (start == text.len) return text;
    const length = std.unicode.utf8ByteSequenceLength(text[start]) catch return text[0..start];
    return if (start + length > text.len) text[0..start] else text;
}

const Token = std.zig.Token;

const Parser = struct {
    source: [:0]const u8,
    tokenizer: std.zig.Tokenizer,
    token: Token = undefined,
    verdicts: *Verdicts,
    outcome: ReadOutcome = .{},

    const Malformed = error{Malformed};

    fn advance(parser: *Parser) void {
        parser.token = parser.tokenizer.next();
    }

    fn text(parser: *const Parser) []const u8 {
        return parser.source[parser.token.loc.start..parser.token.loc.end];
    }

    fn fail(parser: *Parser, expected: []const u8) Malformed {
        var line: u32 = 1;
        var column: u32 = 1;
        for (parser.source[0..parser.token.loc.start]) |byte| {
            if (byte == '\n') {
                line += 1;
                column = 1;
            } else {
                column += 1;
            }
        }
        parser.outcome.problem = .{ .line = line, .column = column, .expected = expected };
        return error.Malformed;
    }

    fn expect(parser: *Parser, tag: Token.Tag, expected: []const u8) Malformed!void {
        if (parser.token.tag != tag) return parser.fail(expected);
        parser.advance();
    }

    fn skipped(parser: *Parser, tag: Token.Tag) bool {
        if (parser.token.tag != tag) return false;
        parser.advance();
        return true;
    }

    fn file(parser: *Parser) Malformed!void {
        try parser.expect(.period, "`.{` opening the file");
        try parser.expect(.l_brace, "`.{` opening the file");
        if (!parser.skipped(.r_brace)) {
            try parser.fieldName("verdicts", "`.verdicts =`");
            try parser.expect(.period, "`.{` opening the verdicts");
            try parser.expect(.l_brace, "`.{` opening the verdicts");
            while (!parser.skipped(.r_brace)) {
                try parser.verdict();
                if (!parser.skipped(.comma) and parser.token.tag != .r_brace) return parser.fail("`,` or `}` after a verdict");
            }
            _ = parser.skipped(.comma);
            try parser.expect(.r_brace, "`}` closing the file");
        }
        try parser.expect(.eof, "the end of the file");
    }

    fn fieldName(parser: *Parser, name: []const u8, expected: []const u8) Malformed!void {
        try parser.expect(.period, expected);
        if (parser.token.tag != .identifier or !std.mem.eql(u8, parser.text(), name)) return parser.fail(expected);
        parser.advance();
        try parser.expect(.equal, expected);
    }

    fn verdict(parser: *Parser) Malformed!void {
        var key_bytes: [max_key_bytes]u8 = undefined;
        var remark_bytes: [max_remark_bytes]u8 = undefined;
        var key: ?[]const u8 = null;
        var key_too_long = false;
        var hash: ?u64 = null;
        var judgement: ?Judgement = null;
        var remark: []const u8 = "";
        var remark_cut = false;
        var region: ?zui.Rect = null;

        try parser.expect(.period, "`.{` opening a verdict");
        try parser.expect(.l_brace, "`.{` opening a verdict");
        while (!parser.skipped(.r_brace)) {
            try parser.expect(.period, "a verdict's field, `.key`, `.hash`, `.judgement`, `.remark` or `.region`");
            if (parser.token.tag != .identifier) return parser.fail("a verdict's field, `.key`, `.hash`, `.judgement`, `.remark` or `.region`");
            const field = std.meta.stringToEnum(enum { key, hash, judgement, remark, region }, parser.text()) orelse
                return parser.fail("a verdict's field, `.key`, `.hash`, `.judgement`, `.remark` or `.region`");
            parser.advance();
            try parser.expect(.equal, "`=` after a verdict's field");
            switch (field) {
                .key => {
                    const decoded = try parser.string(&key_bytes);
                    key = decoded.text;
                    key_too_long = decoded.cut;
                },
                .hash => {
                    if (parser.token.tag != .number_literal) return parser.fail("a verdict's hash, a number");
                    hash = std.fmt.parseInt(u64, parser.text(), 0) catch return parser.fail("a verdict's hash, a number of 64 bits");
                    parser.advance();
                },
                .judgement => {
                    try parser.expect(.period, "`.accepted` or `.flagged`");
                    if (parser.token.tag != .identifier) return parser.fail("`.accepted` or `.flagged`");
                    judgement = std.meta.stringToEnum(Judgement, parser.text()) orelse return parser.fail("`.accepted` or `.flagged`");
                    parser.advance();
                },
                .remark => {
                    const decoded = try parser.string(&remark_bytes);
                    remark = decoded.text;
                    remark_cut = decoded.cut;
                },
                .region => region = try parser.rect(),
            }
            if (!parser.skipped(.comma) and parser.token.tag != .r_brace) return parser.fail("`,` or `}` after a verdict's field");
        }
        if (key == null or hash == null or judgement == null) return parser.fail("a verdict with `.key`, `.hash` and `.judgement`");
        parser.outcome.in_file += 1;
        if (key_too_long) {
            parser.verdicts.keys_too_long += 1;
            return;
        }
        if (parser.verdicts.put(.{ .key = key.?, .hash = hash.?, .judgement = judgement.?, .remark = remark, .region = region }) and remark_cut) parser.verdicts.remarks_cut += 1;
    }

    const Decoded = struct { text: []const u8, cut: bool };

    fn string(parser: *Parser, buffer: []u8) Malformed!Decoded {
        if (parser.token.tag != .string_literal) return parser.fail("a string");
        var writer: std.Io.Writer = .fixed(buffer);
        const cut = if (std.zig.string_literal.parseWrite(&writer, parser.text())) |result| switch (result) {
            .success => false,
            .failure => return parser.fail("a string with valid escapes"),
        } else |_| true;
        parser.advance();
        return .{ .text = if (cut) withoutPartialCharacter(writer.buffered()) else writer.buffered(), .cut = cut };
    }

    fn rect(parser: *Parser) Malformed!zui.Rect {
        const expected = "a region, `.{ x, y, width, height }`";
        try parser.expect(.period, expected);
        try parser.expect(.l_brace, expected);
        var values: [4]f32 = undefined;
        for (&values, 0..) |*value, index| {
            const negative = parser.skipped(.minus);
            if (parser.token.tag != .number_literal) return parser.fail(expected);
            const magnitude = std.fmt.parseFloat(f32, parser.text()) catch return parser.fail(expected);
            value.* = if (negative) -magnitude else magnitude;
            parser.advance();
            if (index < 3) try parser.expect(.comma, expected);
        }
        _ = parser.skipped(.comma);
        try parser.expect(.r_brace, expected);
        return .{ .x = values[0], .y = values[1], .width = values[2], .height = values[3] };
    }
};

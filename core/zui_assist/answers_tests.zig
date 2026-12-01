const std = @import("std");
const testing = std.testing;
const zui = @import("zui");
const zui_testing = @import("zui_testing");
const zui_assist = @import("zui_assist.zig");

const Piece = zui_assist.Piece;

const WakeCounter = struct {
    wakes: u32 = 0,

    fn waker(self: *WakeCounter) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const self: *WakeCounter = @ptrCast(@alignCast(context));
        self.wakes += 1;
    }
};

fn collect(view: anytype, copies: []Piece) []Piece {
    var pieces = view.pieces();
    var count: usize = 0;
    while (pieces.next()) |piece| : (count += 1) copies[count] = piece;
    return copies[0..count];
}

test "answers arrive in the order they were published, at the next swap, with one wake" {
    var answers: zui_assist.Answers(4096) = .{};
    var counter: WakeCounter = .{};
    const sink = answers.sink(@enumFromInt(1), counter.waker());
    try sink.publish(.{ .text = "Berth 4 " });
    try sink.publish(.{ .tool_call = .{ .id = "c1", .name = "outline", .arguments = "{}" } });
    try testing.expect(answers.zuiPending());
    try testing.expect(answers.zuiView().isEmpty());

    answers.zuiSwap();
    try sink.publish(.{ .text = "is free." });
    try sink.publish(.{ .ended = .finished });
    var copies: [8]Piece = undefined;
    const first = collect(answers.zuiView(), &copies);
    try testing.expectEqual(@as(usize, 2), first.len);
    try testing.expectEqualStrings("Berth 4 ", first[0].text);
    try testing.expectEqualStrings("outline", first[1].tool_call.name);

    answers.zuiSwap();
    const second = collect(answers.zuiView(), &copies);
    try testing.expectEqualStrings("is free.", second[0].text);
    try testing.expectEqual(Piece{ .ended = .finished }, second[1]);
    try testing.expectEqual(@as(u32, 2), counter.wakes);

    answers.zuiSwap();
    try testing.expect(answers.zuiView().isEmpty());
    try testing.expectError(error.TurnEnded, sink.publish(.{ .text = "late" }));
    try testing.expectEqual(@as(u32, 1), answers.zuiRefusedCount());
}

test "answers wrap around the ring and still arrive whole" {
    var answers: zui_assist.Answers(4096) = .{};
    var counter: WakeCounter = .{};
    var text: [1500]u8 = undefined;
    for (0..4) |turn| {
        const sink = answers.sink(@enumFromInt(turn), counter.waker());
        @memset(&text, 'a' + @as(u8, @intCast(turn)));
        try sink.publish(.{ .text = &text });
        try sink.publish(.{ .ended = .finished });
        answers.zuiSwap();
        var copies: [4]Piece = undefined;
        const pieces = collect(answers.zuiView(), &copies);
        try testing.expectEqualStrings(&text, pieces[0].text);
        try testing.expectEqual(Piece{ .ended = .finished }, pieces[1]);
    }
}

test "a piece past answer_bytes is kept up to what fits, and the turn ends cut short" {
    var answers: zui_assist.Answers(4096) = .{};
    var counter: WakeCounter = .{};
    const sink = answers.sink(@enumFromInt(1), counter.waker());
    var text: [5000]u8 = undefined;
    @memset(&text, 'x');
    const two_byte_letter = "é";
    @memcpy(text[4088..4090], two_byte_letter);
    try testing.expectError(error.TurnEnded, sink.publish(.{ .text = &text }));
    try testing.expectError(error.TurnEnded, sink.publish(.{ .ended = .finished }));

    answers.zuiSwap();
    try testing.expectEqual(@as(u32, 2), answers.zuiRefusedCount());
    var copies: [4]Piece = undefined;
    const pieces = collect(answers.zuiView(), &copies);
    try testing.expectEqual(@as(usize, 2), pieces.len);
    try testing.expectEqual(@as(usize, 4088), pieces[0].text.len);
    try testing.expect(std.unicode.utf8ValidateSlice(pieces[0].text));
    try testing.expectEqual(Piece{ .ended = .cut_short }, pieces[1]);
}

test "a tool call past answer_bytes is refused whole" {
    var answers: zui_assist.Answers(4096) = .{};
    var counter: WakeCounter = .{};
    const sink = answers.sink(@enumFromInt(1), counter.waker());
    var arguments: [4096]u8 = undefined;
    @memset(&arguments, ' ');
    try testing.expectError(error.TurnEnded, sink.publish(.{ .tool_call = .{ .id = "c1", .name = "propose_plan", .arguments = &arguments } }));
    answers.zuiSwap();
    var copies: [4]Piece = undefined;
    const pieces = collect(answers.zuiView(), &copies);
    try testing.expectEqual(@as(usize, 1), pieces.len);
    try testing.expectEqual(Piece{ .ended = .cut_short }, pieces[0]);
}

test "a delivery replays the pieces it relayed" {
    const TestAnswers = zui_assist.Answers(4096);
    var live: TestAnswers = .{};
    var counter: WakeCounter = .{};
    const sink = live.sink(@enumFromInt(1), counter.waker());
    try sink.publish(.{ .text = "Kestrel arrives first." });
    try sink.publish(.{ .ended = .finished });
    live.zuiSwap();
    var delivery: TestAnswers.Delivery = .{};
    live.zuiDelivery(&delivery);

    var replayed: TestAnswers = .{};
    replayed.zuiInject(&delivery);
    var copies: [4]Piece = undefined;
    const pieces = collect(replayed.zuiView(), &copies);
    try testing.expectEqualStrings("Kestrel arrives first.", pieces[0].text);
    try testing.expectEqual(Piece{ .ended = .finished }, pieces[1]);
}

test "bytes that are not pieces end the pieces, never read past them" {
    const lengths_past_the_end = [_]u8{ 0, 0xff, 0xff, 0, 0, 'a' };
    var damaged: zui_assist.PieceIterator = .{ .bytes = &lengths_past_the_end };
    try testing.expectEqual(@as(?Piece, null), damaged.next());

    const unknown_tag = [_]u8{ 7, 0 };
    var unknown: zui_assist.PieceIterator = .{ .bytes = &unknown_tag };
    try testing.expectEqual(@as(?Piece, null), unknown.next());
}

test "answers are a source a context swaps" {
    const AnswerSources = struct { answers: zui_assist.Answers(4096) = .{} };
    const Ui = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Sources = AnswerSources });
    _ = Ui.SourceField.answers;
}

const AnswersHarness = struct {
    const Source = zui_assist.Answers(4096);
    pub const order: zui_testing.SourceOrder = .every_item;
    pub const single_producer = true;

    sink: ?zui_assist.AnswerSink = null,
    turns_opened: u32 = 0,

    /// Each item is a text piece of its 8 bytes; a refused one cuts its
    /// turn short, so the next item opens another.
    pub fn publish(self: *AnswersHarness, source: *Source, item: u64, _: bool, waker: zui.Waker) error{Full}!void {
        const sink = self.sink orelse opened: {
            self.turns_opened += 1;
            const opened = source.sink(@enumFromInt(self.turns_opened), waker);
            self.sink = opened;
            break :opened opened;
        };
        var bytes: [8]u8 = undefined;
        std.mem.writeInt(u64, &bytes, item, .little);
        sink.publish(.{ .text = &bytes }) catch {
            self.sink = null;
            return error.Full;
        };
    }

    pub fn delivered(_: *AnswersHarness, delivery: *const Source.Delivery, items: []u64) []u64 {
        var pieces: zui_assist.PieceIterator = .{ .bytes = delivery.slice() };
        var count: usize = 0;
        while (pieces.next()) |piece| {
            if (piece != .text or piece.text.len != 8) continue;
            items[count] = std.mem.readInt(u64, piece.text[0..8], .little);
            count += 1;
        }
        return items[0..count];
    }

    pub fn expectViewShows(_: *AnswersHarness, view: Source.View, delivery: *const Source.Delivery) !void {
        var expected: zui_assist.PieceIterator = .{ .bytes = delivery.slice() };
        var shown = view.pieces();
        while (expected.next()) |piece| try testing.expectEqualDeep(piece, shown.next().?);
        try testing.expectEqual(null, shown.next());
    }
};

test "answers conform to the source contract" {
    var harness: AnswersHarness = .{};
    try zui_testing.expectSourceConforms(AnswersHarness.Source, &harness, .{ .io = testing.io });
}

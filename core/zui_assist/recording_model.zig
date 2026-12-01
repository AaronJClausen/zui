const std = @import("std");
const model = @import("model.zig");

const Conversation = model.Conversation;
const Piece = model.Piece;
const TurnId = model.TurnId;
const AnswerSink = model.AnswerSink;
const TurnError = model.TurnError;

/// A model that answers from a recording: JSON lines, one piece a line
/// under the hash of the conversation it answers, each turn ending at its
/// `ended` line. A test runs with it on no network, and fails when a
/// prompt, a tool or a view text the model was shown has changed, as the
/// turn's text, ending `.failed`: "RecordingModel: turn 1 was recorded
/// for conversation 9be4d07a, and is asked by 51f0c6e2; record it again
/// with ZUI_ASSIST_RECORD".
///
/// It takes the recording's bytes at `init`, so it opens nothing, and
/// parses one line at a time into `scratch`. It answers the whole turn
/// inside `zuiTurn`, checking before each piece whether `zuiCancel` was
/// called.
///
/// ```zig
/// var model: zui_assist.RecordingModel = .init(@embedFile("plan-week.jsonl"), &scratch);
/// ```
pub const RecordingModel = struct {
    recording: []const u8,
    scratch: []u8,
    /// Where the next turn's first line starts.
    next_line_start: usize = 0,
    next_line_number: u32 = 1,
    turns_asked: u32 = 0,
    in_turn: std.atomic.Value(bool) = .init(false),
    current_turn: std.atomic.Value(u32) = .init(0),
    cancel_requested: std.atomic.Value(bool) = .init(false),

    pub fn init(recording: []const u8, scratch: []u8) RecordingModel {
        return .{ .recording = recording, .scratch = scratch };
    }

    /// Publishes the recording's next turn into `answer`, if it was
    /// recorded for `conversation`.
    pub fn zuiTurn(self: *RecordingModel, _: std.Io, conversation: *const Conversation, answer: AnswerSink) TurnError!void {
        if (self.in_turn.swap(true, .acquire)) return error.Busy;
        defer self.in_turn.store(false, .release);
        self.current_turn.store(@intFromEnum(conversation.turn), .monotonic);
        self.cancel_requested.store(false, .monotonic);
        self.turns_asked += 1;
        var failure_buffer: [256]u8 = undefined;
        var failure: std.Io.Writer = .fixed(&failure_buffer);
        self.answerTurn(conversation.hash(), answer, &failure) catch |err| switch (err) {
            error.TurnEnded => {},
            error.Failed => {
                answer.publish(.{ .text = failure.buffered() }) catch return;
                answer.publish(.{ .ended = .failed }) catch return;
            },
        };
    }

    /// Ends `turn` at its next piece, with `.ended = .cancelled`.
    pub fn zuiCancel(self: *RecordingModel, turn: TurnId) void {
        if (self.in_turn.load(.acquire) and self.current_turn.load(.monotonic) == @intFromEnum(turn)) {
            self.cancel_requested.store(true, .monotonic);
        }
    }

    const AnswerError = AnswerSink.PublishError || error{Failed};

    fn answerTurn(self: *RecordingModel, conversation_hash: u32, answer: AnswerSink, failure: *std.Io.Writer) AnswerError!void {
        var asked_by: [8]u8 = undefined;
        _ = std.fmt.bufPrint(&asked_by, "{x:0>8}", .{conversation_hash}) catch unreachable;
        if (self.next_line_start == self.recording.len) {
            return fail(failure, "RecordingModel: turn {d} was not recorded; record it again with ZUI_ASSIST_RECORD", .{self.turns_asked});
        }
        while (self.next_line_start < self.recording.len) {
            if (self.cancel_requested.load(.monotonic)) {
                self.skipTurnAfter("");
                return answer.publish(.{ .ended = .cancelled });
            }
            const line_number = self.next_line_number;
            const line = self.takeLine();
            if (std.mem.trim(u8, line, " \t\r").len == 0) continue;
            var fixed_allocator: std.heap.FixedBufferAllocator = .init(self.scratch);
            const piece = parseLine(fixed_allocator.allocator(), line) catch |err| {
                self.skipTurnAfter(line);
                if (err == error.OutOfMemory) {
                    return fail(failure, "RecordingModel: line {d} does not fit the {d} bytes of scratch", .{ line_number, self.scratch.len });
                }
                return fail(failure, "RecordingModel: line {d} of the recording is not a piece", .{line_number});
            };
            if (!std.mem.eql(u8, piece.conversation, &asked_by)) {
                self.skipTurnAfter(line);
                return fail(failure, "RecordingModel: turn {d} was recorded for conversation {s}, and is asked by {s}; record it again with ZUI_ASSIST_RECORD", .{ self.turns_asked, piece.conversation, asked_by });
            }
            try answer.publish(piece.piece);
            if (piece.piece == .ended) return;
        }
        return fail(failure, "RecordingModel: turn {d} of the recording has no ended piece", .{self.turns_asked});
    }

    fn takeLine(self: *RecordingModel) []const u8 {
        const rest = self.recording[self.next_line_start..];
        const length = std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len;
        self.next_line_start += @min(length + 1, rest.len);
        self.next_line_number += 1;
        return rest[0..length];
    }

    /// Moves past the rest of the current turn, through its `ended` line,
    /// unless `line`, the one last taken, was it.
    fn skipTurnAfter(self: *RecordingModel, line: []const u8) void {
        var last = line;
        while (!isEndedLine(last) and self.next_line_start < self.recording.len) last = self.takeLine();
    }

    /// Writes one turn as `RecordingModel` reads it: a line for each of
    /// `pieces`, under `conversation`'s hash. Each tool call's arguments
    /// must be JSON.
    pub fn writeTurn(writer: *std.Io.Writer, conversation: *const Conversation, pieces: []const Piece) std.Io.Writer.Error!void {
        const conversation_hash = conversation.hash();
        for (pieces) |piece| {
            try writer.print("{{\"conversation\":\"{x:0>8}\",", .{conversation_hash});
            switch (piece) {
                .text => |text| {
                    try writer.writeAll("\"text\":");
                    try std.json.Stringify.value(text, .{}, writer);
                },
                .tool_call => |call| {
                    try writer.writeAll("\"tool_call\":{\"id\":");
                    try std.json.Stringify.value(call.id, .{}, writer);
                    try writer.writeAll(",\"name\":");
                    try std.json.Stringify.value(call.name, .{}, writer);
                    try writer.print(",\"arguments\":{s}}}", .{call.arguments});
                },
                .ended => |ending| try writer.print("\"ended\":\"{s}\"", .{@tagName(ending)}),
            }
            try writer.writeAll("}\n");
        }
    }
};

fn isEndedLine(line: []const u8) bool {
    return std.mem.indexOf(u8, line, "\"ended\"") != null;
}

fn fail(failure: *std.Io.Writer, comptime format: []const u8, arguments: anytype) error{Failed} {
    failure.print(format, arguments) catch {};
    return error.Failed;
}

const RecordedPiece = struct { conversation: []const u8, piece: Piece };

const RecordedLine = struct {
    conversation: []const u8,
    text: ?[]const u8 = null,
    tool_call: ?struct { id: []const u8, name: []const u8, arguments: std.json.Value } = null,
    ended: ?[]const u8 = null,
};

fn parseLine(allocator: std.mem.Allocator, line: []const u8) error{ OutOfMemory, NotAPiece }!RecordedPiece {
    const recorded = std.json.parseFromSliceLeaky(RecordedLine, allocator, line, .{}) catch |err| {
        return if (err == error.OutOfMemory) error.OutOfMemory else error.NotAPiece;
    };
    const kinds = @intFromBool(recorded.text != null) + @intFromBool(recorded.tool_call != null) + @intFromBool(recorded.ended != null);
    if (kinds != 1) return error.NotAPiece;
    const piece: Piece = if (recorded.text) |text|
        .{ .text = text }
    else if (recorded.tool_call) |call| piece: {
        var arguments: std.Io.Writer.Allocating = .init(allocator);
        std.json.Stringify.value(call.arguments, .{}, &arguments.writer) catch return error.OutOfMemory;
        break :piece .{ .tool_call = .{ .id = call.id, .name = call.name, .arguments = arguments.written() } };
    } else .{ .ended = std.meta.stringToEnum(Piece.Ending, recorded.ended.?) orelse return error.NotAPiece };
    return .{ .conversation = recorded.conversation, .piece = piece };
}

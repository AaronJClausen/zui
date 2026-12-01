const std = @import("std");
const zui = @import("zui");
const model = @import("model.zig");
const answers = @import("answers.zig");
const tool_call_check = @import("tool_call_check.zig");

const Conversation = model.Conversation;
const Piece = model.Piece;
const TurnId = model.TurnId;
const AnswerSink = model.AnswerSink;

/// The conversation `expectModelConforms` asks for two turns, the second
/// cancelled at its first piece. A recording for `RecordingModel` is made
/// for its hash.
pub const conformance_conversation: Conversation = .{
    .turn = @enumFromInt(1),
    .instructions = "zui_assist's conformance suite: answer the person, and propose a plan with propose_plan.",
    .messages = &.{.{ .role = .person, .text = "Plan Monday's berths." }},
    .tools = &.{
        .{
            .name = "outline",
            .description = "The outline of what the plan may touch.",
            .parameters =
            \\{"type":"object","properties":{},"additionalProperties":false}
            ,
        },
        .{
            .name = "propose_plan",
            .description = "Proposes a plan, which the person approves before it runs.",
            .parameters =
            \\{"type":"object","properties":{"title":{"type":"string"},"steps":{"type":"array","items":{"type":"string"}}},"required":["title","steps"],"additionalProperties":false}
            ,
        },
    },
};

pub const ModelConformance = struct {
    io: std.Io,
    /// How long a turn may take to end, as a model on another thread
    /// publishes its pieces.
    turn_timeout_ms: u32 = 5000,
};

pub const ModelViolation = error{
    TurnNotStarted,
    TurnNotEnded,
    PieceAfterEnd,
    AnsweredOutsideTools,
    UnknownToolAccepted,
    NothingToCancel,
    NotBusy,
    NotCancelled,
};

/// The model contract's suite, on any model: checks the contract at
/// comptime; asks a turn of `conformance_conversation` and checks its
/// pieces end with exactly one `.ended` and nothing after it, and that
/// each tool call names a tool of the conversation with arguments its
/// schema accepts, while a call of a tool outside it is refused; then
/// asks a second turn, and from inside the sink's first piece asks a
/// third, which must fail `Busy`, and cancels the second, which must end
/// `.cancelled`. So a model takes `zuiTurn` and `zuiCancel` while it
/// publishes, on the thread it publishes from.
///
/// ```zig
/// var harbour_model: HarbourModel = .init(.{ .endpoint = test_server.url() });
/// try zui_assist.testing.expectModelConforms(HarbourModel, &harbour_model, .{ .io = std.testing.io });
/// ```
pub fn expectModelConforms(comptime Model: type, subject: *Model, conformance: ModelConformance) ModelViolation!void {
    const found = findModelViolation(Model, subject, conformance) orelse return;
    std.debug.print("zui_assist.testing.expectModelConforms: {s} {s}\n", .{ @typeName(Model), found.description() });
    return found.kind;
}

/// `expectModelConforms` without printing: the first violation, or null.
pub fn findModelViolation(comptime Model: type, subject: *Model, conformance: ModelConformance) ?ModelViolationReport {
    comptime zui.checkModel(Model, @import("zui_assist.zig"));
    var collected: Collected = .{};
    expectAnswered(Model, subject, conformance, &collected) catch |kind| return collected.report(kind);
    expectInterrupted(Model, subject, conformance, &collected) catch |kind| return collected.report(kind);
    return null;
}

/// What a model did that the contract forbids.
pub const ModelViolationReport = struct {
    kind: ModelViolation,
    description_buffer: [256]u8,
    description_len: u16,

    /// "answered outside its tools, and was refused: there is no tool named delete_all; ..."
    pub fn description(self: *const ModelViolationReport) []const u8 {
        return self.description_buffer[0..self.description_len];
    }
};

const ConformanceAnswers = answers.Answers(16 * 1024);

const Collected = struct {
    answers: ConformanceAnswers = .{},
    ending: ?Piece.Ending = null,
    no_wake: u8 = 0,
    description_buffer: [256]u8 = undefined,
    description_len: u16 = 0,

    fn violation(self: *Collected, kind: ModelViolation, comptime format: []const u8, arguments: anytype) ModelViolation {
        const written = std.fmt.bufPrint(&self.description_buffer, format, arguments) catch &self.description_buffer;
        self.description_len = @intCast(written.len);
        return kind;
    }

    fn report(self: *const Collected, kind: ModelViolation) ModelViolationReport {
        return .{ .kind = kind, .description_buffer = self.description_buffer, .description_len = self.description_len };
    }

    fn sink(self: *Collected, turn: TurnId) AnswerSink {
        self.ending = null;
        return self.answers.sink(turn, .{ .context = &self.no_wake, .wakeFn = ignoreWake });
    }

    fn ignoreWake(_: *anyopaque) void {}
};

/// Swaps the collected answers until a turn's `.ended` arrives, checking
/// each tool call as it comes.
fn awaitEnd(conformance: ModelConformance, conversation: *const Conversation, collected: *Collected) !Piece.Ending {
    var scratch: [16 * 1024]u8 = undefined;
    var checker: tool_call_check.ToolCallChecker = .init(&scratch);
    var waited_ms: u32 = 0;
    while (true) {
        collected.answers.zuiSwap();
        if (collected.answers.zuiRefusedCount() != 0 and collected.ending != null) {
            return collected.violation(error.PieceAfterEnd, "published a piece after its turn's .ended", .{});
        }
        var pieces = collected.answers.zuiView().pieces();
        while (pieces.next()) |piece| {
            if (collected.ending != null) return collected.violation(error.PieceAfterEnd, "published a piece after its turn's .ended", .{});
            switch (piece) {
                .ended => |ending| collected.ending = ending,
                .tool_call => |call| switch (checker.check(conversation, call)) {
                    .accepted => {},
                    .refused => |*refusal| return collected.violation(error.AnsweredOutsideTools, "answered outside its tools, and was {s}", .{refusal.message()}),
                },
                .text => {},
            }
        }
        if (collected.ending) |ending| {
            collected.answers.zuiSwap();
            if (collected.answers.zuiRefusedCount() != 0 or !collected.answers.zuiView().isEmpty()) {
                return collected.violation(error.PieceAfterEnd, "published a piece after its turn's .ended", .{});
            }
            return ending;
        }
        if (waited_ms >= conformance.turn_timeout_ms) {
            return collected.violation(error.TurnNotEnded, "did not end its turn within {d} ms", .{conformance.turn_timeout_ms});
        }
        conformance.io.sleep(.fromMilliseconds(1), .awake) catch {};
        waited_ms += 1;
    }
}

fn expectAnswered(comptime Model: type, subject: *Model, conformance: ModelConformance, collected: *Collected) !void {
    const conversation = &conformance_conversation;
    subject.zuiTurn(conformance.io, conversation, collected.sink(conversation.turn)) catch |err| {
        return collected.violation(error.TurnNotStarted, "refused the first turn with {s}", .{@errorName(err)});
    };
    _ = try awaitEnd(conformance, conversation, collected);

    var scratch: [4096]u8 = undefined;
    var checker: tool_call_check.ToolCallChecker = .init(&scratch);
    const outside = checker.check(conversation, .{ .id = "conformance", .name = "zui_assist_conformance_unknown_tool", .arguments = "{}" });
    if (outside != .refused or outside.refused.reason != .unknown_tool) {
        return collected.violation(error.UnknownToolAccepted, "had a call of a tool outside its conversation accepted", .{});
    }
}

fn Interrupting(comptime Model: type) type {
    return struct {
        const Self = @This();

        subject: *Model,
        io: std.Io,
        inner: AnswerSink,
        interrupted: bool = false,
        busy: bool = false,
        ended_first: bool = false,
        discarded: Collected = .{},

        fn sink(self: *Self) AnswerSink {
            return .{ .context = self, .publishFn = publish, .turn = self.inner.turn };
        }

        fn publish(context: *anyopaque, turn: TurnId, piece: Piece) AnswerSink.PublishError!void {
            const self: *Self = @ptrCast(@alignCast(context));
            if (!self.interrupted) {
                self.interrupted = true;
                if (piece == .ended) {
                    self.ended_first = true;
                } else {
                    var third = conformance_conversation;
                    third.turn = @enumFromInt(3);
                    if (self.subject.zuiTurn(self.io, &third, self.discarded.sink(third.turn))) {
                        self.busy = false;
                    } else |err| {
                        self.busy = err == error.Busy;
                    }
                    self.subject.zuiCancel(turn);
                }
            }
            return self.inner.publishFn(self.inner.context, turn, piece);
        }
    };
}

fn expectInterrupted(comptime Model: type, subject: *Model, conformance: ModelConformance, collected: *Collected) !void {
    var second = conformance_conversation;
    second.turn = @enumFromInt(2);
    var interrupting: Interrupting(Model) = .{ .subject = subject, .io = conformance.io, .inner = collected.sink(second.turn) };
    subject.zuiTurn(conformance.io, &second, interrupting.sink()) catch |err| {
        return collected.violation(error.TurnNotStarted, "refused the second turn with {s}", .{@errorName(err)});
    };
    const ending = try awaitEnd(conformance, &second, collected);
    if (interrupting.ended_first) return collected.violation(error.NothingToCancel, "ended its second turn before any piece, so it could not be cancelled during it", .{});
    if (!interrupting.busy) return collected.violation(error.NotBusy, "started a third turn while its second had not ended, which must fail Busy", .{});
    if (ending != .cancelled) return collected.violation(error.NotCancelled, "ended a cancelled turn .{s}, which must end .cancelled", .{@tagName(ending)});
}

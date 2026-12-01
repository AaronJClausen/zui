const std = @import("std");
const testing = std.testing;
const zui_assist = @import("zui_assist.zig");

const Conversation = zui_assist.Conversation;
const Piece = zui_assist.Piece;
const conformance_conversation = zui_assist.testing.conformance_conversation;

const conformance_recording = @embedFile("testdata/conformance.jsonl");

const TestAnswers = zui_assist.Answers(16 * 1024);

fn ignoreWake(_: *anyopaque) void {}

/// Answers `conversation` with `subject`, and copies the pieces it
/// published into `copies`, whose bytes live in `answers`.
fn answerTurn(subject: anytype, conversation: *const Conversation, answers: *TestAnswers, copies: []Piece) ![]Piece {
    var no_wake: u8 = 0;
    try subject.zuiTurn(testing.io, conversation, answers.sink(conversation.turn, .{ .context = &no_wake, .wakeFn = ignoreWake }));
    answers.zuiSwap();
    var pieces = answers.zuiView().pieces();
    var count: usize = 0;
    while (pieces.next()) |piece| : (count += 1) copies[count] = piece;
    return copies[0..count];
}

test "the recording model passes the model contract's conformance suite" {
    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(conformance_recording, &scratch);
    try zui_assist.testing.expectModelConforms(zui_assist.RecordingModel, &recording, .{ .io = testing.io });
}

test "a model answering out of its tools is refused" {
    const out_of_tools =
        \\{"conversation":"94e9a391","tool_call":{"id":"c1","name":"delete_all","arguments":{}}}
        \\{"conversation":"94e9a391","ended":"finished"}
        \\
    ;
    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(out_of_tools, &scratch);
    var answers: TestAnswers = .{};
    var copies: [8]Piece = undefined;
    const pieces = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    try testing.expectEqual(@as(usize, 2), pieces.len);

    var check_scratch: [4096]u8 = undefined;
    var checker: zui_assist.ToolCallChecker = .init(&check_scratch);
    const verdict = checker.check(&conformance_conversation, pieces[0].tool_call);
    try testing.expectEqual(zui_assist.ToolCallRefusal.Reason.unknown_tool, verdict.refused.reason);
    try testing.expectEqualStrings("refused: there is no tool named delete_all; the tools are outline, propose_plan", verdict.refused.message());

    var suite_recording: zui_assist.RecordingModel = .init(out_of_tools, &scratch);
    const found = zui_assist.testing.findModelViolation(zui_assist.RecordingModel, &suite_recording, .{ .io = testing.io }).?;
    try testing.expectEqual(error.AnsweredOutsideTools, found.kind);
    try testing.expectEqualStrings("answered outside its tools, and was refused: there is no tool named delete_all; the tools are outline, propose_plan", found.description());
}

test "a recording made for another conversation fails, naming both" {
    var changed = conformance_conversation;
    changed.instructions = "Answer in French.";
    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(conformance_recording, &scratch);
    var answers: TestAnswers = .{};
    var copies: [8]Piece = undefined;
    const pieces = try answerTurn(&recording, &changed, &answers, &copies);
    var expected: [160]u8 = undefined;
    const message = try std.fmt.bufPrint(&expected, "RecordingModel: turn 1 was recorded for conversation 94e9a391, and is asked by {x:0>8}; record it again with ZUI_ASSIST_RECORD", .{changed.hash()});
    try testing.expectEqual(@as(usize, 2), pieces.len);
    try testing.expectEqualStrings(message, pieces[0].text);
    try testing.expectEqual(Piece{ .ended = .failed }, pieces[1]);

    const second = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    try testing.expectEqualStrings("Kestrel arrives first, at 06:10.", second[0].text);
}

test "a turn past the recording fails, saying it was not recorded" {
    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(conformance_recording, &scratch);
    var answers: TestAnswers = .{};
    var copies: [8]Piece = undefined;
    _ = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    _ = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    const third = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    try testing.expectEqualStrings("RecordingModel: turn 3 was not recorded; record it again with ZUI_ASSIST_RECORD", third[0].text);
    try testing.expectEqual(Piece{ .ended = .failed }, third[1]);
}

test "a recording line that is not a piece fails the turn, naming the line" {
    const damaged =
        \\{"conversation":"94e9a391","text":"Berth 4 is free."}
        \\{"conversation":"94e9a391","colour":"blue"}
        \\{"conversation":"94e9a391","ended":"finished"}
        \\
    ;
    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(damaged, &scratch);
    var answers: TestAnswers = .{};
    var copies: [8]Piece = undefined;
    const pieces = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    try testing.expectEqual(@as(usize, 3), pieces.len);
    try testing.expectEqualStrings("RecordingModel: line 2 of the recording is not a piece", pieces[1].text);
    try testing.expectEqual(Piece{ .ended = .failed }, pieces[2]);
}

test "what writeTurn writes, the recording model answers" {
    const turn = [_]Piece{
        .{ .text = "Berth 4 is \"free\" from 06:00." },
        .{ .tool_call = .{ .id = "c7", .name = "propose_plan", .arguments = "{\"title\":\"Monday\",\"steps\":[]}" } },
        .{ .ended = .finished },
    };
    var recording_bytes: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&recording_bytes);
    try zui_assist.RecordingModel.writeTurn(&writer, &conformance_conversation, &turn);
    try testing.expect(std.mem.startsWith(u8, writer.buffered(), "{\"conversation\":\"94e9a391\",\"text\":\"Berth 4 is \\\"free\\\" from 06:00.\"}\n"));

    var scratch: [4096]u8 = undefined;
    var recording: zui_assist.RecordingModel = .init(writer.buffered(), &scratch);
    var answers: TestAnswers = .{};
    var copies: [8]Piece = undefined;
    const pieces = try answerTurn(&recording, &conformance_conversation, &answers, &copies);
    try testing.expectEqual(@as(usize, 3), pieces.len);
    try testing.expectEqualStrings(turn[0].text, pieces[0].text);
    try testing.expectEqualStrings("c7", pieces[1].tool_call.id);
    try testing.expectEqualStrings(turn[1].tool_call.arguments, pieces[1].tool_call.arguments);
    try testing.expectEqual(turn[2], pieces[2]);
}

test "a conversation's hash is the first 8 hex digits of the SHA-256 of its parts" {
    try testing.expectEqual(@as(u32, 0x94e9a391), conformance_conversation.hash());
}

test "a conversation's hash changes with each part it covers, and not with the turn" {
    const original = conformance_conversation.hash();
    var other_turn = conformance_conversation;
    other_turn.turn = @enumFromInt(9);
    try testing.expectEqual(original, other_turn.hash());

    var instructions = conformance_conversation;
    instructions.instructions = "Answer briefly.";
    try testing.expect(instructions.hash() != original);

    const message_changes = [_]zui_assist.Message{
        .{ .role = .person, .text = "Plan Tuesday's berths." },
        .{ .role = .model, .text = "Plan Monday's berths." },
        .{ .role = .person, .text = "Plan Monday's berths.", .tool_call = .{ .id = "c1", .name = "outline", .arguments = "{}" } },
    };
    for (&message_changes) |*message| {
        var changed = conformance_conversation;
        changed.messages = message[0..1];
        try testing.expect(changed.hash() != original);
    }

    const base_tool = conformance_conversation.tools[0];
    const tool_changes = [_]zui_assist.Tool{
        .{ .name = "describe", .description = base_tool.description, .parameters = base_tool.parameters },
        .{ .name = base_tool.name, .description = "Every vessel.", .parameters = base_tool.parameters },
        .{ .name = base_tool.name, .description = base_tool.description, .parameters = "{\"type\":\"object\"}" },
    };
    for (tool_changes) |tool| {
        var tools = [_]zui_assist.Tool{ tool, conformance_conversation.tools[1] };
        var changed = conformance_conversation;
        changed.tools = &tools;
        try testing.expect(changed.hash() != original);
    }

    var one_fewer_tool = conformance_conversation;
    one_fewer_tool.tools = conformance_conversation.tools[1..];
    try testing.expect(one_fewer_tool.hash() != original);
}

test "a drafted action's budget counts turns and refused calls" {
    var budget: zui_assist.DraftBudget(.{ .max_model_turns = 2, .max_refused_calls = 1 }) = .{};
    try budget.startTurn();
    try budget.startTurn();
    try testing.expectError(error.TooManyTurns, budget.startTurn());
    try testing.expectEqual(.answer, budget.refuseCall());
    try testing.expectEqual(.cancel_turn, budget.refuseCall());
}

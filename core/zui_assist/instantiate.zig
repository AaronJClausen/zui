const std = @import("std");
const zui = @import("zui");
const zui_assist = @import("zui_assist");

const CheckAnswers = zui_assist.Answers(4096);
const CheckSources = struct { answers: CheckAnswers = .{} };
const CheckUi = zui.Context(.{ .limits = .{ .max_elements = 8 }, .Sources = CheckSources });

comptime {
    zui_assist.checkModel(zui_assist.RecordingModel);
    _ = CheckUi.SourceField.answers;
}

fn ignoreWake(_: *anyopaque) void {}

export fn zuiAssistCheck(recording_bytes: [*]const u8, recording_len: usize, scratch_bytes: [*]u8, scratch_len: usize) usize {
    const scratch = scratch_bytes[0..scratch_len];
    var answers: CheckAnswers = .{};
    var no_wake: u8 = 0;
    const conversation: zui_assist.Conversation = .{
        .turn = @enumFromInt(1),
        .instructions = "Plan the week's berths.",
        .messages = &.{.{ .role = .person, .text = "Plan Monday." }},
        .tools = &.{.{ .name = "outline", .description = "", .parameters = "{\"type\":\"object\"}" }},
    };
    var recording: zui_assist.RecordingModel = .init(recording_bytes[0..recording_len], scratch);
    recording.zuiTurn(std.Io.failing, &conversation, answers.sink(conversation.turn, .{ .context = &no_wake, .wakeFn = ignoreWake })) catch return 0;
    recording.zuiCancel(conversation.turn);
    answers.zuiSwap();
    var delivery: CheckAnswers.Delivery = .{};
    answers.zuiDelivery(&delivery);
    answers.zuiInject(&delivery);
    _ = answers.zuiRefusedCount();

    var checker: zui_assist.ToolCallChecker = .init(scratch);
    var budget: zui_assist.DraftBudget(.{}) = .{};
    var refused: usize = 0;
    var pieces = answers.zuiView().pieces();
    while (pieces.next()) |piece| switch (piece) {
        .tool_call => |call| if (checker.check(&conversation, call) == .refused and budget.refuseCall() == .cancel_turn) {
            refused += 1;
        },
        .text, .ended => {},
    };
    budget.startTurn() catch return refused;
    var written: [256]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&written);
    zui_assist.RecordingModel.writeTurn(&writer, &conversation, &.{.{ .ended = .finished }}) catch {};
    return refused + writer.end;
}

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

const CheckVessel = struct { id: u64, berth: u8 = 0, state: enum { at_sea, berthed } = .at_sea, pilot: ?u16 = null };

const CheckVessels = struct {
    rows: struct { buffer: [8]CheckVessel = undefined, len: u8 = 0 } = .{},

    pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
};

const CheckSchedule = struct {
    slots: []u8,

    pub fn zuiSnapshot(schedule: *const CheckSchedule, writer: *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void {
        try writer.whole(&.{@intCast(schedule.slots.len)});
        for (schedule.slots, 0..) |berth, slot| try writer.item(slot, &.{berth});
    }

    pub fn zuiRestore(schedule: *CheckSchedule, reader: *zui_assist.SnapshotReader) zui_assist.RestoreError!void {
        _ = reader.whole();
        for (reader.items()) |item| {
            if (item.key >= schedule.slots.len) return error.Corrupt;
            schedule.slots[@intCast(item.key)] = (item.bytes orelse return error.Corrupt)[0];
        }
    }
};

const CheckHarbour = struct {
    vessels: CheckVessels = .{},
    schedule: CheckSchedule,

    pub fn zuiJournal(harbour: *CheckHarbour) struct { vessels: *CheckVessels, schedule: *CheckSchedule } {
        return .{ .vessels = &harbour.vessels, .schedule = &harbour.schedule };
    }
};

fn ignoreCompensation(_: *anyopaque, _: zui_assist.Compensation) void {}

export fn zuiAssistJournalCheck(memory_bytes: [*]u8, memory_len: usize, slot_bytes: [*]u8, slot_len: usize) usize {
    var memory: std.heap.FixedBufferAllocator = .init(memory_bytes[0..memory_len]);
    const CheckJournal = zui_assist.Journal(CheckHarbour, .{ .run_bytes = 64 * 1024, .max_run_items = 16, .max_schema_entries = 32 });
    var journal = CheckJournal.init(memory.allocator()) catch return 0;
    defer journal.deinit(memory.allocator());
    var harbour: CheckHarbour = .{ .schedule = .{ .slots = slot_bytes[0..slot_len] } };
    var total = journal.bytesNeededToTake(&harbour, .vessels);
    _ = journal.beginRun(.{ .agent_id = 1, .agent_name = "check", .what = "check" }) catch return 0;
    journal.touch(&harbour, .vessels);
    journal.touch(&harbour, .schedule);
    journal.recordStep(.{ .line = "run send {}", .effect = .irreversible });
    if (zui_assist.needsConfirmation(.irreversible)) total += 1;
    total += @intFromBool(journal.runIsUndoable());
    const run = journal.endRun(&harbour, .done, 0);
    journal.open(run) catch return 0;
    total += journal.openedRun().?.step_count;
    var steps = journal.steps();
    while (steps.next()) |recorded| total += recorded.index;
    if (journal.changes(.vessels) catch null) |changes| {
        var iterator = changes;
        while (iterator.next()) |change| total += @intFromEnum(change.kind);
    }
    var no_context: u8 = 0;
    const report = journal.takeBack(&harbour, .run, .{ .compensator = .{ .context = &no_context, .compensateFn = ignoreCompensation } }) catch return 0;
    total += report.items_restored + journal.conflicts().len + journal.openedBytes().len + journal.diagnostics.restores_refused;
    total += report.restore.get(.vessels).listedEntries().len;
    return total;
}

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

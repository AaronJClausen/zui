const std = @import("std");
const testing = std.testing;
const zui_assist = @import("zui_assist.zig");

const Vessel = struct {
    id: u64,
    berth: u8 = 0,
    state: enum { at_sea, berthed, departed } = .at_sea,
};

const VesselTable = struct {
    rows: struct { buffer: [16]Vessel = undefined, len: u8 = 0 } = .{},
    next_id: u64 = 1,

    pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };

    fn add(self: *VesselTable, berth: u8) u64 {
        const id = self.next_id;
        self.next_id += 1;
        self.rows.buffer[self.rows.len] = .{ .id = id, .berth = berth };
        self.rows.len += 1;
        return id;
    }

    fn find(self: *VesselTable, id: u64) ?*Vessel {
        for (self.rows.buffer[0..self.rows.len]) |*vessel| {
            if (vessel.id == id) return vessel;
        }
        return null;
    }

    fn remove(self: *VesselTable, id: u64) void {
        for (self.rows.buffer[0..self.rows.len], 0..) |vessel, index| {
            if (vessel.id != id) continue;
            self.rows.buffer[index] = self.rows.buffer[self.rows.len - 1];
            self.rows.len -= 1;
            return;
        }
    }
};

/// A domain the journal cannot take by itself: its slots live behind a
/// slice, so it writes and restores them by its own pair, keyed by slot.
const Schedule = struct {
    week: u16 = 0,
    slots: []u8,

    pub fn zuiSnapshot(schedule: *const Schedule, writer: *zui_assist.SnapshotWriter) zui_assist.SnapshotError!void {
        try writer.whole(std.mem.asBytes(&schedule.week));
        for (schedule.slots, 0..) |berth, slot| try writer.item(slot, &.{berth});
    }

    pub fn zuiRestore(schedule: *Schedule, reader: *zui_assist.SnapshotReader) zui_assist.RestoreError!void {
        if (reader.whole()) |bytes| {
            if (bytes.len != 2) return error.Corrupt;
            schedule.week = std.mem.readInt(u16, bytes[0..2], .little);
        }
        for (reader.items()) |item| {
            if (item.key >= schedule.slots.len) return error.Corrupt;
            const bytes = item.bytes orelse return error.Corrupt;
            schedule.slots[@intCast(item.key)] = bytes[0];
        }
    }
};

const Harbour = struct {
    vessels: VesselTable = .{},
    schedule: Schedule,
    tides: [4]u8 = @splat(0),
    compensations: [4][]const u8 = undefined,
    compensation_count: usize = 0,
    vessel_two_berth_when_compensated: u8 = 0,

    pub fn zuiJournal(harbour: *Harbour) struct { vessels: *VesselTable, schedule: *Schedule, tides: *[4]u8 } {
        return .{ .vessels = &harbour.vessels, .schedule = &harbour.schedule, .tides = &harbour.tides };
    }

    fn compensator(harbour: *Harbour) zui_assist.Compensator {
        return .{ .context = harbour, .compensateFn = compensate };
    }

    fn compensate(context: *anyopaque, compensation: zui_assist.Compensation) void {
        const harbour: *Harbour = @ptrCast(@alignCast(context));
        harbour.compensations[harbour.compensation_count] = compensation.inverse;
        harbour.compensation_count += 1;
        harbour.vessel_two_berth_when_compensated = harbour.vessels.find(2).?.berth;
    }
};

const HarbourJournal = zui_assist.Journal(Harbour, .{
    .run_bytes = 64 * 1024,
    .max_run_steps = 8,
    .max_run_items = 32,
    .max_schema_entries = 64,
    .application_name = "Harbour",
    .application_version = "1.0",
});

const agent: zui_assist.RunStart = .{ .agent_id = 3, .agent_name = "Claude Code", .what = "Rearrange the berths" };

fn harbourWithFourVessels(slots: []u8) Harbour {
    var harbour: Harbour = .{ .schedule = .{ .slots = slots } };
    for (1..5) |berth| _ = harbour.vessels.add(@intCast(berth));
    return harbour;
}

fn berths(harbour: *Harbour) [4]u8 {
    var result: [4]u8 = undefined;
    for (&result, 1..) |*berth, id| berth.* = harbour.vessels.find(id).?.berth;
    return result;
}

/// Runs an agent that moves vessels 1, 2 and 3 to berths 11, 12 and 13,
/// and copies the run's bytes, as storage would keep them, into `stored`.
fn runThatMovesThreeVessels(journal: *HarbourJournal, harbour: *Harbour, stored: []u8) ![]const u8 {
    _ = try journal.beginRun(agent);
    journal.touch(harbour, .vessels);
    for (1..4) |id| {
        harbour.vessels.find(id).?.berth = @intCast(10 + id);
        journal.recordStep(.{ .line = "invoke #berth&field[Berth]" });
    }
    const run = journal.endRun(harbour, .done, 2_000);
    @memcpy(stored[0..run.len], run);
    return stored[0..run.len];
}

test "a run that changed three items is undone whole, and in another session one is taken back while the others keep the run's values" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    var stored: [64 * 1024]u8 = undefined;
    const run = try runThatMovesThreeVessels(&journal, &harbour, &stored);
    const as_the_run_left_it = harbour;
    try testing.expectEqual([4]u8{ 11, 12, 13, 4 }, berths(&harbour));

    try journal.open(run);
    var changes = (try journal.changes(.vessels)).?;
    var changed_keys: [3]u64 = undefined;
    var change_count: usize = 0;
    while (changes.next()) |change| : (change_count += 1) {
        try testing.expectEqual(.changed, change.kind);
        changed_keys[change_count] = change.key.?;
    }
    try testing.expectEqual(3, change_count);
    try testing.expectEqual([3]u64{ 1, 2, 3 }, changed_keys);

    const undone = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(3, undone.items_restored);
    try testing.expectEqual(0, undone.changed_since);
    try testing.expectEqual([4]u8{ 1, 2, 3, 4 }, berths(&harbour));

    var another_session: HarbourJournal = try .init(testing.allocator);
    defer another_session.deinit(testing.allocator);
    var harbour_in_another_session = as_the_run_left_it;
    try another_session.open(run);
    const taken_back = try another_session.takeBack(&harbour_in_another_session, .{ .item = .{ .domain = .vessels, .key = 2 } }, .{});
    try testing.expectEqual(1, taken_back.items_restored);
    try testing.expectEqual([4]u8{ 11, 2, 13, 4 }, berths(&harbour_in_another_session));
    try testing.expectEqual(4, harbour_in_another_session.vessels.rows.len);
}

test "an added item is removed and a removed item restored" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    _ = try journal.beginRun(agent);
    journal.touch(&harbour, .vessels);
    const added = harbour.vessels.add(20);
    harbour.vessels.find(4).?.state = .departed;
    harbour.vessels.remove(1);
    var stored: [64 * 1024]u8 = undefined;
    const run = journal.endRun(&harbour, .done, 0);
    @memcpy(stored[0..run.len], run);

    try journal.open(stored[0..run.len]);
    var changes = (try journal.changes(.vessels)).?;
    var kinds: [4]zui_assist.Change.Kind = undefined;
    var count: usize = 0;
    while (changes.next()) |change| : (count += 1) kinds[count] = change.kind;
    try testing.expectEqualSlices(zui_assist.Change.Kind, &.{ .changed, .removed, .changed, .added }, kinds[0..count]);

    _ = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(null, harbour.vessels.find(added));
    try testing.expectEqual(1, harbour.vessels.find(1).?.berth);
    try testing.expectEqual(.at_sea, harbour.vessels.find(4).?.state);
    try testing.expectEqual(4, harbour.vessels.rows.len);
    try testing.expectEqual(5, harbour.vessels.next_id);
}

test "a domain of its own pair is taken and given back by the keys it writes" {
    var slots: [3]u8 = .{ 1, 2, 3 };
    var harbour: Harbour = .{ .schedule = .{ .week = 47, .slots = &slots } };
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    _ = try journal.beginRun(agent);
    journal.touch(&harbour, .schedule);
    harbour.schedule.week = 48;
    slots = .{ 7, 8, 9 };
    var stored: [64 * 1024]u8 = undefined;
    const run = journal.endRun(&harbour, .done, 0);
    @memcpy(stored[0..run.len], run);

    try journal.open(stored[0..run.len]);
    _ = try journal.takeBack(&harbour, .{ .item = .{ .domain = .schedule, .key = 1 } }, .{});
    try testing.expectEqual([3]u8{ 7, 2, 9 }, slots);
    try testing.expectEqual(48, harbour.schedule.week);

    _ = try journal.takeBack(&harbour, .{ .domain = .schedule }, .{});
    try testing.expectEqual([3]u8{ 1, 2, 3 }, slots);
    try testing.expectEqual(47, harbour.schedule.week);
}

test "a domain of plain data that is one item is given back whole" {
    var slots: [2]u8 = @splat(0);
    var harbour: Harbour = .{ .schedule = .{ .slots = &slots }, .tides = .{ 1, 2, 3, 4 } };
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    _ = try journal.beginRun(agent);
    journal.touch(&harbour, .tides);
    harbour.tides = .{ 9, 9, 9, 9 };
    var stored: [64 * 1024]u8 = undefined;
    const run = journal.endRun(&harbour, .done, 0);
    @memcpy(stored[0..run.len], run);

    try journal.open(stored[0..run.len]);
    const report = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(1, report.wholes_restored);
    try testing.expectEqual([4]u8{ 1, 2, 3, 4 }, harbour.tides);
}

test "an item changed since the run is listed with its three values and taken back only when confirmed" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    var stored: [64 * 1024]u8 = undefined;
    const run = try runThatMovesThreeVessels(&journal, &harbour, &stored);
    harbour.vessels.find(2).?.berth = 22;

    try journal.open(run);
    const unconfirmed = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(2, unconfirmed.items_restored);
    try testing.expectEqual(1, unconfirmed.changed_since);
    try testing.expectEqual([4]u8{ 1, 22, 3, 4 }, berths(&harbour));
    const conflicts = journal.conflicts();
    try testing.expectEqual(1, conflicts.len);
    try testing.expectEqual(.vessels, conflicts[0].domain);
    try testing.expectEqual(2, conflicts[0].key.?);
    try testing.expectEqual(2, conflicts[0].before.?[8]);
    try testing.expectEqual(12, conflicts[0].after.?[8]);
    try testing.expectEqual(22, conflicts[0].now.?[8]);

    const confirmed = try journal.takeBack(&harbour, .{ .item = .{ .domain = .vessels, .key = 2 } }, .{ .confirm_changed_since = true });
    try testing.expectEqual(1, confirmed.items_restored);
    try testing.expectEqual([4]u8{ 1, 2, 3, 4 }, berths(&harbour));
}

test "an item already taken back is not taken back again" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    var stored: [64 * 1024]u8 = undefined;
    const run = try runThatMovesThreeVessels(&journal, &harbour, &stored);

    try journal.open(run);
    _ = try journal.takeBack(&harbour, .{ .item = .{ .domain = .vessels, .key = 1 } }, .{});
    harbour.vessels.find(1).?.berth = 31;
    const report = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(2, report.items_restored);
    try testing.expectEqual(0, report.changed_since);
    try testing.expectEqual([4]u8{ 31, 2, 3, 4 }, berths(&harbour));

    var reopened: HarbourJournal = try .init(testing.allocator);
    defer reopened.deinit(testing.allocator);
    try reopened.open(journal.openedBytes());
    const again = try reopened.takeBack(&harbour, .run, .{});
    try testing.expectEqual(0, again.items_restored);
    try testing.expectEqual(0, again.changed_since);
}

test "compensable steps are undone by their inverses, newest first, before the domains are restored" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    _ = try journal.beginRun(agent);
    journal.touch(&harbour, .vessels);
    harbour.vessels.find(2).?.berth = 12;
    journal.recordStep(.{ .line = "run berth {\"vessel\":2,\"berth\":12}", .effect = .{ .compensable = .{ .action = "berth", .inverse = "unberth", .parameters = "{\"vessel\":2,\"berth\":12}" } } });
    journal.recordStep(.{ .line = "run tow {\"vessel\":2}", .effect = .{ .compensable = .{ .action = "tow", .inverse = "untow", .parameters = "{\"vessel\":2}" } } });
    var stored: [64 * 1024]u8 = undefined;
    const run = journal.endRun(&harbour, .done, 0);
    @memcpy(stored[0..run.len], run);

    try journal.open(stored[0..run.len]);
    try testing.expectError(error.NeedsCompensator, journal.takeBack(&harbour, .run, .{}));
    const report = try journal.takeBack(&harbour, .run, .{ .compensator = harbour.compensator() });
    try testing.expectEqual(2, report.compensated_steps);
    try testing.expectEqual(2, harbour.compensation_count);
    try testing.expectEqualStrings("untow", harbour.compensations[0]);
    try testing.expectEqualStrings("unberth", harbour.compensations[1]);
    try testing.expectEqual(12, harbour.vessel_two_berth_when_compensated);
    try testing.expectEqual(2, harbour.vessels.find(2).?.berth);

    _ = try journal.takeBack(&harbour, .run, .{ .compensator = harbour.compensator() });
    try testing.expectEqual(2, harbour.compensation_count);
}

test "irreversible steps are listed as done, never undone, and ask on every run" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    const send_manifest: zui_assist.Step = .{ .line = "run send_manifest {}", .effect = .irreversible, .confirmed = true };

    var stored: [64 * 1024]u8 = undefined;
    var stored_len: usize = 0;
    for (0..2) |_| {
        _ = try journal.beginRun(agent);
        try testing.expect(zui_assist.needsConfirmation(send_manifest.effect));
        journal.recordStep(send_manifest);
        const run = journal.endRun(&harbour, .done, 0);
        @memcpy(stored[0..run.len], run);
        stored_len = run.len;
    }
    try testing.expect(!zui_assist.needsConfirmation(.reversible));
    try testing.expect(!zui_assist.needsConfirmation(.{ .compensable = .{ .action = "berth", .inverse = "unberth", .parameters = "{}" } }));

    try journal.open(stored[0..stored_len]);
    var steps = journal.steps();
    const listed = steps.next().?;
    try testing.expectEqual(.irreversible, listed.step.effect);
    try testing.expect(listed.step.confirmed);
    try testing.expectEqualStrings("run send_manifest {}", listed.step.line);
    try testing.expectEqual(null, steps.next());

    const report = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(1, report.irreversible_steps);
    try testing.expectEqual(0, report.compensated_steps);
}

test "a taking back is journaled as the person's run, and can be undone in turn" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    var stored: [64 * 1024]u8 = undefined;
    const run = try runThatMovesThreeVessels(&journal, &harbour, &stored);

    try journal.open(run);
    const report = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual([4]u8{ 1, 2, 3, 4 }, berths(&harbour));
    var person_run: [64 * 1024]u8 = undefined;
    @memcpy(person_run[0..report.person_run_bytes.len], report.person_run_bytes);

    try journal.open(person_run[0..report.person_run_bytes.len]);
    const summary = journal.openedRun().?;
    try testing.expectEqual(report.person_run, summary.number);
    try testing.expectEqual(zui_assist.person_agent_id, summary.agent_id);
    try testing.expectEqualStrings("Take back run 1", summary.what);

    _ = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual([4]u8{ 11, 12, 13, 4 }, berths(&harbour));
}

test "past a capacity, what fits is kept and reported" {
    var slots: [2]u8 = @splat(0);
    var harbour = harbourWithFourVessels(&slots);
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    _ = try journal.beginRun(agent);
    journal.touch(&harbour, .vessels);
    harbour.vessels.find(1).?.berth = 9;
    for (0..10) |_| journal.recordStep(.{ .line = "invoke #berth&field[Berth]" });
    var stored: [64 * 1024]u8 = undefined;
    const run = journal.endRun(&harbour, .done, 0);
    @memcpy(stored[0..run.len], run);
    try testing.expectEqual(2, journal.diagnostics.steps_left_out);

    try journal.open(stored[0..run.len]);
    try testing.expectEqual(8, journal.openedRun().?.step_count);
    _ = try journal.takeBack(&harbour, .run, .{});
    try testing.expectEqual(1, harbour.vessels.find(1).?.berth);
}

const Chart = struct { soundings: [70_000]u8 };

const Survey = struct {
    chart: Chart,

    pub fn zuiJournal(survey: *Survey) struct { chart: *Chart } {
        return .{ .chart = &survey.chart };
    }
};

test "a run whose state does not fit run_bytes runs as one that cannot be undone" {
    const survey = try testing.allocator.create(Survey);
    defer testing.allocator.destroy(survey);
    survey.chart.soundings = @splat(4);
    var journal: zui_assist.Journal(Survey, .{ .run_bytes = 64 * 1024 }) = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);

    try testing.expect(journal.measure(survey, .chart) > 64 * 1024);
    _ = try journal.beginRun(agent);
    journal.touch(survey, .chart);
    try testing.expect(!journal.runIsUndoable());
    survey.chart.soundings[0] = 5;
    const run = journal.endRun(survey, .done, 0);
    try testing.expectEqual(1, journal.diagnostics.runs_not_undoable);

    try journal.open(run);
    try testing.expect(!journal.openedRun().?.undoable);
    try testing.expectError(error.NotUndoable, journal.takeBack(survey, .run, .{}));
}

const VesselOfLastYear = struct {
    id: u64,
    berth: u8 = 0,
    pilot: bool = false,
    state: enum { at_sea, berthed, departed, scrapped } = .at_sea,
};

const VesselTableOfLastYear = struct {
    rows: struct { buffer: [16]VesselOfLastYear = undefined, len: u8 = 0 } = .{},
    next_id: u64 = 1,

    pub const zui_journal: zui_assist.DomainOptions(@This()) = .{ .items = .rows, .key = .id };
};

const HarbourOfLastYear = struct {
    vessels: VesselTableOfLastYear = .{},

    pub fn zuiJournal(harbour: *HarbourOfLastYear) struct { vessels: *VesselTableOfLastYear } {
        return .{ .vessels = &harbour.vessels };
    }
};

test "a run taken by an earlier build restores what the later build's type still has, and reports the rest" {
    var last_year: HarbourOfLastYear = .{};
    last_year.vessels.rows.len = 2;
    last_year.vessels.rows.buffer[0] = .{ .id = 1, .berth = 1, .pilot = true, .state = .berthed };
    last_year.vessels.rows.buffer[1] = .{ .id = 2, .berth = 2, .state = .berthed };
    last_year.vessels.next_id = 3;
    var old_journal: zui_assist.Journal(HarbourOfLastYear, .{ .run_bytes = 64 * 1024, .max_run_items = 32, .max_schema_entries = 64 }) = try .init(testing.allocator);
    defer old_journal.deinit(testing.allocator);
    _ = try old_journal.beginRun(agent);
    old_journal.touch(&last_year, .vessels);
    last_year.vessels.rows.buffer[0].berth = 7;
    last_year.vessels.rows.buffer[1].state = .scrapped;
    const run = old_journal.endRun(&last_year, .done, 0);

    var slots: [2]u8 = @splat(0);
    var harbour: Harbour = .{ .schedule = .{ .slots = &slots } };
    harbour.vessels.rows.len = 2;
    harbour.vessels.rows.buffer[0] = .{ .id = 1, .berth = 7, .state = .berthed };
    harbour.vessels.rows.buffer[1] = .{ .id = 2, .berth = 2, .state = .at_sea };
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    try journal.open(run);
    const report = try journal.takeBack(&harbour, .run, .{ .confirm_changed_since = true });

    try testing.expectEqual(1, harbour.vessels.find(1).?.berth);
    try testing.expectEqual(.berthed, harbour.vessels.find(2).?.state);
    const differences = report.restore.get(.vessels);
    try testing.expectEqual(2, differences.differences);
    try testing.expectEqualStrings("pilot", differences.listedEntries()[0].name);
    try testing.expectEqual(.field_dropped, differences.listedEntries()[0].difference);
    try testing.expectEqualStrings("scrapped", differences.listedEntries()[1].name);
    try testing.expectEqual(.case_dropped, differences.listedEntries()[1].difference);
}

test "a run is read back only from the journal's own bytes" {
    var journal: HarbourJournal = try .init(testing.allocator);
    defer journal.deinit(testing.allocator);
    try testing.expectError(error.NotAJournal, journal.open("not a journal at all"));
    const wrong_version: []const u8 = "ZUIJRNL\n" ++ &[_]u8{ 9, 0, 0, 0, 0, 0, 0, 0 };
    try testing.expectError(error.UnsupportedVersion, journal.open(wrong_version));
    const no_run: []const u8 = "ZUIJRNL\n" ++ &[_]u8{ 1, 0, 0, 0, 0, 0, 0, 0 };
    try testing.expectError(error.Corrupt, journal.open(no_run));
    try testing.expectError(error.NoRunOpen, journal.changes(.vessels));
}

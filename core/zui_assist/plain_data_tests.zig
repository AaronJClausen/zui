const std = @import("std");
const testing = std.testing;
const plain_data = @import("plain_data.zig");

const FixedSink = struct {
    bytes: [4096]u8 = undefined,
    len: usize = 0,

    pub fn append(self: *FixedSink, data: []const u8) error{NoRoom}!void {
        if (data.len > self.bytes.len - self.len) return error.NoRoom;
        @memcpy(self.bytes[self.len..][0..data.len], data);
        self.len += data.len;
    }

    fn written(self: *const FixedSink) []const u8 {
        return self.bytes[0..self.len];
    }
};

const Tables = struct {
    types: [64]plain_data.StoredType = undefined,
    members: [64]plain_data.StoredMember = undefined,
    shapes: [64]plain_data.StoredShape = undefined,

    fn view(self: *Tables) plain_data.Tables {
        return .{ .types = &self.types, .members = &self.members, .shapes = &self.shapes };
    }
};

fn write(comptime T: type, value: *const T) !FixedSink {
    var sink: FixedSink = .{};
    try sink.append(plain_data.schema(T, null));
    try plain_data.writeValue(T, value, &sink, null);
    return sink;
}

fn restoreInto(comptime T: type, bytes: []const u8, target: *T, report: *plain_data.RestoreReport) !void {
    var storage: Tables = .{};
    var tables = storage.view();
    const values_start = try tables.parse(bytes);
    if (!plain_data.resolve(T, null, &tables, report)) return;
    var reader: plain_data.ByteReader = .{ .bytes = bytes, .position = values_start };
    try plain_data.readRoot(T, null, &tables, &reader, target, report);
    try testing.expect(reader.isAtEnd());
}

const Berthing = union(enum) { at_sea, berthed: u8, towed: struct { tug: u16, berth: u8 } };

const Vessel = struct {
    id: u64,
    draught: f32,
    heading: i16,
    state: enum(u8) { at_sea = 3, berthed = 9, departed = 200 },
    pilot: ?u32,
    berthing: Berthing,
    crew: [3]u8,
    huge: u128,
    position: struct { x: f64, y: f64 },
    comptime kind: []const u8 = "vessel",
};

test "plain data restores what it wrote" {
    const written: Vessel = .{
        .id = 0x0102_0304_0506_0708,
        .draught = 7.25,
        .heading = -45,
        .state = .departed,
        .pilot = 77,
        .berthing = .{ .towed = .{ .tug = 2, .berth = 11 } },
        .crew = .{ 4, 5, 6 },
        .huge = std.math.maxInt(u128) - 5,
        .position = .{ .x = -1.5, .y = 2.5 },
    };
    const sink = try write(Vessel, &written);
    var restored: Vessel = .{ .id = 0, .draught = 0, .heading = 0, .state = .at_sea, .pilot = null, .berthing = .at_sea, .crew = @splat(0), .huge = 0, .position = .{ .x = 0, .y = 0 } };
    var report: plain_data.RestoreReport = .{};
    try restoreInto(Vessel, sink.written(), &restored, &report);
    try testing.expectEqualDeep(written, restored);
    try testing.expectEqual(0, report.differences);
}

const Row = struct { id: u64, berth: u8, name: [12]u8 };

test "values are written without names, so a row costs only its fields" {
    const row: Row = .{ .id = 1, .berth = 2, .name = @splat('a') };
    var sink: FixedSink = .{};
    try plain_data.writeValue(Row, &row, &sink, null);
    try testing.expectEqual(8 + 1 + 12, sink.len);
}

const ScheduleBefore = struct {
    week: u16,
    pilot: bool,
    tide: enum { low, high, spring },
    berths: [2]u8,
    window: u32,
};

const ScheduleAfter = struct {
    tide: enum { high, low },
    week: u16,
    berths: [2]u8,
    window: u64 = 9,
    draught: u16 = 5,
};

test "a type that gained and lost fields restores what it still has and reports the rest" {
    const before: ScheduleBefore = .{ .week = 48, .pilot = true, .tide = .low, .berths = .{ 3, 4 }, .window = 6 };
    const sink = try write(ScheduleBefore, &before);
    var after: ScheduleAfter = .{ .tide = .high, .week = 0, .berths = .{ 0, 0 } };
    var report: plain_data.RestoreReport = .{};
    try restoreInto(ScheduleAfter, sink.written(), &after, &report);

    try testing.expectEqual(48, after.week);
    try testing.expectEqual(.low, after.tide);
    try testing.expectEqual([2]u8{ 3, 4 }, after.berths);
    try testing.expectEqual(9, after.window);
    try testing.expectEqual(5, after.draught);
    try testing.expectEqual(3, report.differences);
    const entries = report.listedEntries();
    try testing.expectEqual(.field_dropped, entries[0].difference);
    try testing.expectEqualStrings("pilot", entries[0].name);
    try testing.expectEqual(.case_dropped, entries[1].difference);
    try testing.expectEqualStrings("spring", entries[1].name);
    try testing.expectEqual(.field_type_changed, entries[2].difference);
    try testing.expectEqualStrings("window", entries[2].name);
}

test "a stored case the type no longer has leaves the value as it is" {
    const before: ScheduleBefore = .{ .week = 1, .pilot = false, .tide = .spring, .berths = .{ 0, 0 }, .window = 0 };
    const sink = try write(ScheduleBefore, &before);
    var after: ScheduleAfter = .{ .tide = .high, .week = 0, .berths = .{ 0, 0 } };
    var report: plain_data.RestoreReport = .{};
    try restoreInto(ScheduleAfter, sink.written(), &after, &report);
    try testing.expectEqual(.high, after.tide);
    try testing.expectEqual(1, report.values_kept);
}

test "a domain that is no longer the kind of value it was restores nothing" {
    const before: ScheduleBefore = .{ .week = 1, .pilot = false, .tide = .low, .berths = .{ 0, 0 }, .window = 0 };
    const sink = try write(ScheduleBefore, &before);
    var berths: [4]u8 = @splat(7);
    var report: plain_data.RestoreReport = .{};
    try restoreInto([4]u8, sink.written(), &berths, &report);
    try testing.expect(report.domain_type_changed);
    try testing.expectEqual([4]u8{ 7, 7, 7, 7 }, berths);
}

test "a schema cut short or past the tables is refused, not read" {
    const vessel_schema = plain_data.schema(Vessel, null);
    var storage: Tables = .{};
    var tables = storage.view();
    for (0..vessel_schema.len) |length| {
        try testing.expectError(error.Corrupt, tables.parse(vessel_schema[0..length]));
    }
    var small: plain_data.Tables = .{ .types = storage.types[0..1], .members = &storage.members, .shapes = &storage.shapes };
    try testing.expectError(error.SchemaTooLarge, small.parse(vessel_schema));
}

test "values cut short, or with a case the schema lacks, are refused before any is read" {
    const vessel: Vessel = .{ .id = 1, .draught = 1, .heading = 1, .state = .berthed, .pilot = 3, .berthing = .{ .berthed = 4 }, .crew = @splat(1), .huge = 1, .position = .{ .x = 0, .y = 0 } };
    const sink = try write(Vessel, &vessel);
    var storage: Tables = .{};
    var tables = storage.view();
    const values_start = try tables.parse(sink.written());
    const values = sink.written()[values_start..];
    try plain_data.validate(&tables, tables.root_shape, values);
    for (0..values.len) |length| {
        try testing.expectError(error.Corrupt, plain_data.validate(&tables, tables.root_shape, values[0..length]));
    }
    var unknown_case = sink;
    const state_offset = 8 + 4 + 2;
    unknown_case.bytes[values_start + state_offset] = 1;
    try testing.expectError(error.Corrupt, plain_data.validate(&tables, tables.root_shape, unknown_case.written()[values_start..]));
}

test "plain data is what the journal takes by itself" {
    try testing.expect(plain_data.isPlainData(Vessel));
    try testing.expect(!plain_data.isPlainData(struct { owner: *u8 }));
    try testing.expect(!plain_data.isPlainData([]const u8));
    try testing.expect(!plain_data.isPlainData(union { a: u8, b: u16 }));
    try testing.expect(!plain_data.isPlainData(enum(u8) { a, _ }));
}

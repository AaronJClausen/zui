const std = @import("std");
const zui_profile = @import("zui_profile");

const format = zui_profile.format;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;

    const defaults = try measure(init, .{ .name = "zone-cost" });
    try out.print("clock: {s}, {d:.4} ticks per ns\n", .{ @tagName(defaults.cost.clock_source), defaults.cost.ticks_per_nanosecond });
    try out.print("a zone, its begin and end recorded: {d:.1} ticks, {d:.2} ns\n", .{ defaults.cost.ticks_per_zone, defaults.cost.nanosecondsPerZone() });
    const bare = try measure(init, .{ .name = "zone-cost", .counters = .initEmpty(), .sampling = .{ .frequency_hz = 0 } });
    try out.print("with no counters and no sampling: {d:.1} ticks, {d:.2} ns\n", .{ bare.cost.ticks_per_zone, bare.cost.nanosecondsPerZone() });
    const suggested = try measure(init, .{ .name = "zone-cost", .counters = zui_profile.suggested_counters });
    if (suggested.counters_lacking.len != 0) {
        try out.print("{s}\n", .{suggested.counters_lacking});
        try out.flush();
        return;
    }
    try printWithCounters(out, "the suggested counters", suggested);
    inline for (comptime std.enums.values(zui_profile.Counter)) |counter| {
        const alone = try measure(init, .{ .name = "zone-cost", .counters = .initOne(counter), .sampling = .{ .frequency_hz = 0 } });
        try printWithCounters(out, @tagName(counter) ++ " alone", alone);
    }
    zui_profile.testing_hooks.read_counters_by_group = true;
    const by_group = try measure(init, .{ .name = "zone-cost", .counters = zui_profile.suggested_counters });
    zui_profile.testing_hooks.read_counters_by_group = false;
    try printWithCounters(out, "the suggested counters", by_group);
    try out.flush();
}

const Measured = struct {
    cost: zui_profile.Collector(true).OwnCost,
    read_by: format.CounterReading = .none,
    counters_lacking: []const u8 = "",
    reason_buffer: [256]u8 = undefined,
};

fn measure(init: std.process.Init, comptime config: zui_profile.Config) !Measured {
    const io = init.io;
    var trace: std.Io.Writer.Allocating = .init(init.gpa);
    defer trace.deinit();
    try zui_profile.init(init.gpa, io, .{ .writer = &trace.writer }, config);
    // The rate is calibrated from init to now, so a longer wait reads it closer.
    try io.sleep(.fromMilliseconds(200), .awake);
    var measured: Measured = .{ .cost = zui_profile.ownCost() };
    zui_profile.deinit();

    var reader = try format.open(trace.written());
    while (reader.next()) |section| {
        if (section.known() != .capabilities) continue;
        var payload: format.Payload = .{ .bytes = section.payload };
        _ = payload.int(u32);
        measured.read_by = @enumFromInt(payload.int(u8).?);
        while (payload.int(u8)) |bit| {
            const reason = payload.string() orelse break;
            if (bit != @intFromEnum(format.Capability.counters)) continue;
            const kept = @min(reason.len, measured.reason_buffer.len);
            @memcpy(measured.reason_buffer[0..kept], reason[0..kept]);
            measured.counters_lacking = measured.reason_buffer[0..kept];
        }
    }
    return measured;
}

fn printWithCounters(out: *std.Io.Writer, counters: []const u8, measured: Measured) !void {
    if (measured.counters_lacking.len != 0) return out.print("with {s}: {s}\n", .{ counters, measured.counters_lacking });
    const by = switch (measured.read_by) {
        .rdpmc => "rdpmc",
        .group_read => "a read of the group",
        .none => "nothing",
    };
    try out.print("with {s}, read by {s}: {d:.1} ticks, {d:.2} ns\n", .{ counters, by, measured.cost.ticks_per_zone_with_counters, measured.cost.nanosecondsPerZoneWithCounters() });
}

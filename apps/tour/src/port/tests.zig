const std = @import("std");
const port = @import("port.zig");
const scenarios = port.scenarios;

const testing = std.testing;
const Port = port.Port(.{});

fn made(scenario: *const port.Scenario) !*Port {
    const created = try testing.allocator.create(Port);
    created.init(scenario);
    return created;
}

fn stepUntil(model: *Port, seconds: u32) void {
    while (model.now < seconds) model.step();
}

fn hours(count: u32) u32 {
    return count * 3600;
}

fn findByName(model: *Port, first: u8, second: u8) ?*port.Vessel {
    for (&model.vessels, model.vessel_in_use) |*candidate, in_use| {
        if (in_use and candidate.name.first == first and candidate.name.second == second) return candidate;
    }
    return null;
}

fn runWithCommands(scenario: *const port.Scenario) !u64 {
    const model = try made(scenario);
    defer testing.allocator.destroy(model);
    const announced = for (model.vessels, model.vessel_in_use) |candidate, in_use| {
        if (in_use and candidate.phase == .announced) break candidate.serial;
    } else 0;
    while (model.now < scenario.starts_at + 2 * port.seconds_per_day) {
        if (model.tick == 100) try testing.expect(model.submit(.{ .request_berth = .{ .vessel = announced, .eta = model.now + hours(8), .tugs = 2 } }));
        if (model.tick == 2_000) try testing.expect(model.submit(.{ .pause_crane_shift = .{ .paused = true } }));
        if (model.tick == 2_300) try testing.expect(model.submit(.{ .pause_crane_shift = .{ .paused = false } }));
        model.step();
    }
    return model.checksum();
}

test "a scenario run twice with the same commands ends in the same state" {
    for (scenarios.all) |scenario| {
        if (scenario == &scenarios.night_gale) continue;
        const first = try runWithCommands(scenario);
        const second = try runWithCommands(scenario);
        try testing.expectEqual(first, second);
    }
    var reseeded = scenarios.spring_tides;
    reseeded.seed +%= 1;
    try testing.expect(try runWithCommands(&reseeded) != try runWithCommands(&scenarios.spring_tides));
}

test "the tide stands highest at high water and lowest half a cycle later" {
    const tide: port.Tide = .{ .high_water_at = 1_000 };
    try testing.expectApproxEqAbs(@as(f32, 4200), @as(f32, @floatFromInt(tide.heightAt(1_000))), 2);
    try testing.expectApproxEqAbs(@as(f32, 1000), @as(f32, @floatFromInt(tide.heightAt(1_000 + tide.period_seconds / 2))), 2);
    try testing.expect(tide.isRising(1_000 - 600));
    try testing.expect(!tide.isRising(1_000 + 600));
    try testing.expectEqual(@as(u32, 1_000 + tide.period_seconds), tide.nextHighWater(1_001));
}

test "deep-draft arrivals bunch around high water" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var cursor = model.events.written;
    var deep: u32 = 0;
    var near_high_water: u32 = 0;
    const tide = scenarios.spring_tides.tide;
    while (model.now < scenarios.spring_tides.starts_at + 4 * port.seconds_per_day) {
        model.step();
        var events = model.events.read(&cursor);
        while (events.next()) |event| {
            if (event.kind != .vessel_announced) continue;
            const announced = model.vesselBySerial(event.vessel).?;
            const mean_depth = port.channel_depth_decimetres + @as(u32, @intCast(@divTrunc(tide.mean_millimetres, 100)));
            if (model.rules.requiredDepthDecimetres(announced.draft_decimetres) <= mean_depth) continue;
            deep += 1;
            const eta = announced.booked_eta;
            const high_water = tide.nextHighWater(eta -| tide.period_seconds / 2);
            const off: u32 = if (eta > high_water) eta - high_water else high_water - eta;
            if (off <= 5400) near_high_water += 1;
        }
    }
    try testing.expect(deep >= 5);
    try testing.expect(near_high_water * 10 >= deep * 8);
}

test "the grid controller brings the load back under its soft cap" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var cursor = model.events.written;
    var deferrals: u32 = 0;
    var ticks_over: u32 = 0;
    var longest_over: u32 = 0;
    while (model.now < scenarios.spring_tides.starts_at + port.seconds_per_day) {
        model.step();
        ticks_over = if (model.grid.load_kilowatts > model.rules.grid_soft_cap_kilowatts) ticks_over + 1 else 0;
        longest_over = @max(longest_over, ticks_over);
        var events = model.events.read(&cursor);
        while (events.next()) |event| deferrals += @intFromBool(event.kind == .reefers_deferred);
    }
    try testing.expect(deferrals > 0);
    try testing.expect(longest_over <= 6);
}

fn allisions(scenario: *const port.Scenario) !u16 {
    const model = try made(scenario);
    defer testing.allocator.destroy(model);
    stepUntil(model, hours(5));
    var count: u16 = 0;
    for (model.incidentList()) |incident| {
        if (incident.kind != .allision) continue;
        try testing.expectEqual(scenarios.night_gale_kestrel_ore, incident.vessel);
        try testing.expectEqual(@as(u8, 3), incident.berth);
        count += 1;
    }
    const kestrel = model.vesselBySerial(scenarios.night_gale_kestrel_ore).?;
    try testing.expectEqual(port.Phase.working, kestrel.phase);
    return count;
}

test "the night gale's allision happens as recorded, and not with two tugs held" {
    try testing.expectEqual(@as(u16, 1), try allisions(&scenarios.night_gale));

    var with_both_tugs = scenarios.night_gale;
    with_both_tugs.script = scenarios.night_gale.script[0..1];
    try testing.expectEqual(@as(u16, 0), try allisions(&with_both_tugs));

    var under_the_lesson = scenarios.night_gale;
    under_the_lesson.rules.tugs_in_high_wind = 2;
    try testing.expectEqual(@as(u16, 0), try allisions(&under_the_lesson));
}

test "planning automatically brings a vessel from the pilot station alongside and away" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    const corran = findByName(model, 3, 3).?.serial;
    var reached: [@typeInfo(port.Phase).@"enum".fields.len]bool = @splat(false);
    while (model.now < scenarios.spring_tides.starts_at + 2 * port.seconds_per_day) {
        model.step();
        const followed = model.vesselBySerial(corran) orelse break;
        reached[@intFromEnum(followed.phase)] = true;
    }
    for ([_]port.Phase{ .cleared, .berthing, .working, .departing }) |phase| try testing.expect(reached[@intFromEnum(phase)]);
    try testing.expect(model.vesselBySerial(corran) == null);
}

test "a request from the captain portal is accepted, queued and cleared" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    const aster = findByName(model, 0, 0).?;
    try testing.expectEqual(port.Phase.announced, aster.phase);
    stepUntil(model, scenarios.spring_tides.starts_at + hours(2));
    try testing.expectEqual(port.Phase.announced, aster.phase);
    try testing.expect(model.submit(.{ .request_berth = .{ .vessel = aster.serial, .eta = aster.estimated_eta, .tugs = 2 } }));
    stepUntil(model, scenarios.spring_tides.starts_at + hours(16));
    try testing.expect(@intFromEnum(aster.phase) >= @intFromEnum(port.Phase.cleared));
    try testing.expectEqual(@as(?u8, 1), aster.berth);
}

test "a command the model cannot take is refused and says why" {
    const model = try made(&scenarios.night_gale);
    defer testing.allocator.destroy(model);
    var cursor = model.events.written;
    try testing.expect(model.submit(.{ .accept = .{ .vessel = scenarios.night_gale_kestrel_ore } }));
    try testing.expect(model.submit(.{ .accept = .{ .vessel = 999 } }));
    model.step();
    var reasons: [2]port.Refusal = undefined;
    var found: usize = 0;
    var events = model.events.read(&cursor);
    while (events.next()) |event| {
        if (event.kind != .command_refused) continue;
        reasons[found] = @enumFromInt(event.value);
        found += 1;
    }
    try testing.expectEqual(@as(usize, 2), found);
    try testing.expectEqual(port.Refusal.wrong_phase, reasons[0]);
    try testing.expectEqual(port.Refusal.no_such_vessel, reasons[1]);
}

test "what does not fit is refused and counted" {
    const Small = port.Port(.{ .vessels = 4, .pending_commands = 2, .events = 8 });
    const model = try testing.allocator.create(Small);
    defer testing.allocator.destroy(model);
    model.init(&scenarios.peak_season);
    while (model.now < scenarios.peak_season.starts_at + port.seconds_per_day) model.step();
    try testing.expectEqual(@as(u16, 4), model.vesselCount());
    try testing.expect(model.refused_vessels > 0);

    try testing.expect(model.submit(.{ .pause_crane_shift = .{ .paused = true } }));
    try testing.expect(model.submit(.{ .pause_crane_shift = .{ .paused = false } }));
    const refused_before = model.refused_commands;
    try testing.expect(!model.submit(.{ .pause_crane_shift = .{ .paused = true } }));
    try testing.expectEqual(refused_before + 1, model.refused_commands);
}

test "a reader that falls behind the ring counts what it missed" {
    var ring: port.Ring(u32, 4) = .{};
    var cursor: u64 = 0;
    for (0..6) |value| ring.push(@intCast(value));
    var reader = ring.read(&cursor);
    try testing.expectEqual(@as(u64, 2), reader.missed);
    var seen: [4]u32 = undefined;
    var count: usize = 0;
    while (reader.next()) |value| : (count += 1) seen[count] = value;
    try testing.expectEqualSlices(u32, &.{ 2, 3, 4, 5 }, seen[0..count]);
    var again = ring.read(&cursor);
    try testing.expectEqual(@as(?u32, null), again.next());
}

test "the telemetry comes in waves" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var per_hour: [24]u64 = @splat(0);
    for (&per_hour) |*count| {
        const before = model.telemetry.written;
        model.advance(3600);
        count.* = model.telemetry.written - before;
    }
    const busiest = std.mem.max(u64, &per_hour);
    const quietest = std.mem.min(u64, &per_hour);
    try testing.expect(busiest >= quietest * 3 / 2);
}

test "a day of Spring tides ends in the same state on every target and in every optimize mode" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    stepUntil(model, scenarios.spring_tides.starts_at + port.seconds_per_day);
    try testing.expectEqual(@as(u64, 0xae34f586afb83463), model.checksum());
}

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
        if (model.tick == 2_600) try testing.expect(model.submit(.{ .put_reefers_first = .{ .first = true } }));
        if (model.tick == 3_000) try testing.expect(model.submit(.{ .put_reefers_first = .{ .first = false } }));
        if (model.tick == 3_200) try testing.expect(model.submit(.{ .set_reefer_set_point = .{ .stack = 2, .set_point_decidegrees = -120 } }));
        if (model.tick == 3_400) try testing.expect(model.submit(.{ .raise_damage_claim = .{ .vessel = 0, .manifest_line = 17 } }));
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

test "a vessel covers its speed times the tick in decimetres" {
    try testing.expectEqual(@as(u32, 1), port.decimetresPerTick(1));
    try testing.expectEqual(@as(u32, 40), port.decimetresPerTick(40));
    try testing.expectEqual(@as(u32, port.tick_seconds * 25 / 10), port.decimetresPerTick(25));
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
        try testing.expectEqual(scenarios.night_gale_kestrel_ore_serial, incident.vessel);
        try testing.expectEqual(@as(u8, 3), incident.berth);
        count += 1;
    }
    const kestrel = model.vesselBySerial(scenarios.night_gale_kestrel_ore_serial).?;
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
    try testing.expect(model.submit(.{ .accept = .{ .vessel = scenarios.night_gale_kestrel_ore_serial } }));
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
    try testing.expectEqual(@as(u64, 0xb8a49b3fdabb3698), model.checksum());
}

fn refusalsIn(model: *const Port, cursor: *u64, refusals: []port.Refusal) []port.Refusal {
    var found: usize = 0;
    var events = model.events.read(cursor);
    while (events.next()) |event| {
        if (event.kind != .command_refused or found == refusals.len) continue;
        refusals[found] = @enumFromInt(event.value);
        found += 1;
    }
    return refusals[0..found];
}

test "a damage claim is her event and counted, a claim on a box by road is the port's, and one on a vessel not here is refused" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    const working = for (model.vessels, model.vessel_in_use) |candidate, in_use| {
        if (in_use and candidate.phase == .working) break candidate.serial;
    } else return error.NoVesselWorking;
    var cursor = model.events.written;
    try testing.expect(model.submit(.{ .raise_damage_claim = .{ .vessel = working, .manifest_line = 4_321 } }));
    try testing.expect(model.submit(.{ .raise_damage_claim = .{ .vessel = 0, .manifest_line = 12 } }));
    try testing.expect(model.submit(.{ .raise_damage_claim = .{ .vessel = 999, .manifest_line = 1 } }));
    model.step();
    var claims: [2]port.Event = undefined;
    var claim_count: usize = 0;
    var refused: ?port.Refusal = null;
    var events = model.events.read(&cursor);
    while (events.next()) |event| switch (event.kind) {
        .damage_claim_raised => {
            claims[claim_count] = event;
            claim_count += 1;
        },
        .command_refused => refused = @enumFromInt(event.value),
        else => {},
    };
    try testing.expectEqual(@as(usize, 2), claim_count);
    try testing.expectEqual(working, claims[0].vessel);
    try testing.expectEqual(@as(i32, 4_321), claims[0].value);
    try testing.expectEqual(@as(u32, 0), claims[1].vessel);
    try testing.expectEqual(@as(?port.Refusal, .no_such_vessel), refused);
    try testing.expectEqual(@as(u32, 2), model.damage_claims);
}

test "a reefer stack's new set point is the one the grid controller holds it to, and one out of range or for no stack is refused" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    const stack = 1;
    var cursor = model.events.written;
    var reading_cursor = model.telemetry.written;
    try testing.expect(model.submit(.{ .set_reefer_set_point = .{ .stack = stack, .set_point_decidegrees = -50 } }));
    model.step();
    try testing.expectEqual(@as(i16, -50), model.reefers[stack].set_point_decidegrees);
    var change: ?port.SetPointChange = null;
    var events = model.events.read(&cursor);
    while (events.next()) |event| {
        if (event.kind == .reefer_set_point_changed) change = .fromValue(event.value);
    }
    try testing.expectEqual(@as(?port.SetPointChange, .{ .stack = stack, .set_point_decidegrees = -50 }), change);
    try testing.expect(countReadings(model, &reading_cursor, .reefer) >= 1);

    var cooled_while_far_below = false;
    for (0..360) |_| {
        model.step();
        const reefer = model.reefers[stack];
        if (reefer.cooling and reefer.temperature_decidegrees < -50 - 20) cooled_while_far_below = true;
    }
    try testing.expect(!cooled_while_far_below);
    try testing.expect(model.reefers[stack].temperature_decidegrees > -100);

    try testing.expect(model.submit(.{ .set_reefer_set_point = .{ .stack = stack, .set_point_decidegrees = port.reefer_set_point_lowest_decidegrees - 1 } }));
    try testing.expect(model.submit(.{ .set_reefer_set_point = .{ .stack = stack, .set_point_decidegrees = port.reefer_set_point_highest_decidegrees + 1 } }));
    try testing.expect(model.submit(.{ .set_reefer_set_point = .{ .stack = port.reefer_stack_names.len, .set_point_decidegrees = -180 } }));
    model.step();
    var refusals: [4]port.Refusal = undefined;
    try testing.expectEqualSlices(port.Refusal, &.{ .set_point_out_of_range, .set_point_out_of_range, .no_such_reefer_stack }, refusalsIn(model, &cursor, &refusals));
    try testing.expectEqual(@as(i16, -50), model.reefers[stack].set_point_decidegrees);
}

fn yardTotal(model: *const Port) u64 {
    var total: u64 = 0;
    for (model.yard) |part| total += part.boxes + part.to_gate + part.to_rail;
    return total;
}

fn sentToGate(model: *const Port) u64 {
    var sent: u64 = 0;
    for (model.yard) |part| sent += part.to_gate;
    return sent;
}

fn sentToRail(model: *const Port) u64 {
    var sent: u64 = 0;
    for (model.yard) |part| sent += part.to_rail;
    return sent;
}

test "the yard takes every box the cranes discharge and sends them by road only in the gate's hours, and by rail at any hour" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    const yard_before = yardTotal(model);
    var cursor = model.events.written;
    var gate_changes: [4]port.Event = undefined;
    var gate_change_count: usize = 0;
    var sent_by_road_while_shut: u64 = 0;
    var sent_by_road: u64 = 0;
    var sent_by_rail_while_shut: u64 = 0;
    while (model.now < scenarios.spring_tides.starts_at + port.seconds_per_day) {
        const gate_before = sentToGate(model);
        const rail_before = sentToRail(model);
        const open_before = model.rules.gateOpenAt(model.now % port.seconds_per_day);
        model.step();
        try testing.expectEqual(open_before, model.gate_open);
        const by_road = sentToGate(model) - gate_before;
        sent_by_road += by_road;
        if (!model.gate_open) {
            sent_by_road_while_shut += by_road;
            sent_by_rail_while_shut += sentToRail(model) - rail_before;
        }
        var events = model.events.read(&cursor);
        while (events.next()) |event| {
            if (event.kind != .gate_changed or gate_change_count == gate_changes.len) continue;
            gate_changes[gate_change_count] = event;
            gate_change_count += 1;
        }
    }
    var crane_moves: u64 = 0;
    for (model.crane_moves) |moves| crane_moves += moves;
    try testing.expectEqual(yard_before + crane_moves, yardTotal(model));
    try testing.expectEqual(@as(u32, 0), model.yard[port.reefer_yard_part].to_rail);
    try testing.expectEqual(@as(u64, 0), sent_by_road_while_shut);
    try testing.expect(sent_by_road > 0);
    try testing.expect(sent_by_rail_while_shut > 0);
    try testing.expectEqual(@as(usize, 2), gate_change_count);
    try testing.expectEqual(@as(u32, 6 * 3600), gate_changes[0].at % port.seconds_per_day);
    try testing.expectEqual(@as(i32, 1), gate_changes[0].value);
    try testing.expectEqual(@as(u32, 22 * 3600), gate_changes[1].at % port.seconds_per_day);
    try testing.expectEqual(@as(i32, 0), gate_changes[1].value);

    var rules = model.rules;
    rules.gate_opens_at = 0;
    rules.gate_closes_at = model.now % port.seconds_per_day;
    try testing.expect(model.submit(.{ .set_rules = rules }));
    model.step();
    try testing.expect(!model.gate_open);
}

fn workingCrane(model: *const Port) ?usize {
    for (model.crane_berths, 0..) |berth, crane| {
        const serial = model.berths[berth].occupant;
        for (model.vessels, model.vessel_in_use) |candidate, in_use| {
            if (in_use and candidate.serial == serial and serial != 0 and candidate.phase == .working and candidate.discharged < candidate.released) return crane;
        }
    }
    return null;
}

fn countReadings(model: *const Port, cursor: *u64, source: port.TelemetrySource) u32 {
    var count: u32 = 0;
    var readings = model.telemetry.read(cursor);
    while (readings.next()) |reading| count += @intFromBool(reading.source == source);
    return count;
}

test "pausing the crane shift lowers the grid's load, stops the cranes' readings and stalls their discharge" {
    const paused = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(paused);
    const running = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(running);
    while (workingCrane(paused) == null and paused.now < scenarios.spring_tides.starts_at + port.seconds_per_day) {
        paused.step();
        running.step();
    }
    try testing.expect(workingCrane(paused) != null);
    try testing.expect(paused.submit(.{ .pause_crane_shift = .{ .paused = true } }));
    const moves_before = paused.crane_moves;
    var paused_cursor = paused.telemetry.written;
    var running_cursor = running.telemetry.written;
    var paused_load: u64 = 0;
    var running_load: u64 = 0;
    for (0..60) |_| {
        paused.step();
        running.step();
        paused_load += paused.grid.load_kilowatts;
        running_load += running.grid.load_kilowatts;
    }
    try testing.expect(paused_load < running_load);
    try testing.expectEqual(moves_before, paused.crane_moves);
    try testing.expect(!std.meta.eql(moves_before, running.crane_moves));
    try testing.expectEqual(@as(u32, 0), countReadings(paused, &paused_cursor, .crane));
    try testing.expect(countReadings(running, &running_cursor, .crane) > 0);
}

test "with the reefers first the controller sheds cranes instead of deferring reefers, and puts them back as the load falls" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var rules = model.rules;
    rules.grid_soft_cap_kilowatts = 3_500;
    try testing.expect(model.submit(.{ .set_rules = rules }));
    try testing.expect(model.submit(.{ .put_reefers_first = .{ .first = true } }));
    var cursor = model.events.written;
    var deferrals: u32 = 0;
    var most_shed: u8 = 0;
    var all_restored = false;
    while (model.now < scenarios.spring_tides.starts_at + port.seconds_per_day) {
        model.step();
        most_shed = @max(most_shed, model.grid.shedCraneCount());
        var events = model.events.read(&cursor);
        while (events.next()) |event| {
            deferrals += @intFromBool(event.kind == .reefers_deferred);
            if (event.kind == .cranes_shed and event.value == 0) all_restored = true;
        }
    }
    try testing.expectEqual(@as(u32, 0), deferrals);
    try testing.expect(most_shed > 0);
    try testing.expect(all_restored);

    try testing.expect(model.submit(.{ .put_reefers_first = .{ .first = false } }));
    model.step();
    try testing.expectEqual(@as(u8, 0), model.grid.shedCraneCount());
}

test "a soft cap above the substation's rating lets the load trip its breaker, which stops the cranes" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var rules = model.rules;
    rules.grid_soft_cap_kilowatts = rules.grid_rating_kilowatts + 1_000;
    try testing.expect(model.submit(.{ .set_rules = rules }));
    try testing.expect(model.submit(.{ .put_reefers_first = .{ .first = true } }));
    while (model.incident_count == 0 and model.now < scenarios.spring_tides.starts_at + 2 * port.seconds_per_day) model.step();
    try testing.expectEqual(@as(u16, 1), model.incident_count);
    try testing.expectEqual(port.IncidentKind.breaker_trip, model.incidentList()[0].kind);
    try testing.expect(model.grid.breaker_open_until > model.now);
    const moves_at_trip = model.crane_moves;
    model.step();
    try testing.expectEqual(moves_at_trip, model.crane_moves);
}

test "under the rules as they stand the grid's breaker never trips" {
    for (scenarios.all) |scenario| {
        const model = try made(scenario);
        defer testing.allocator.destroy(model);
        while (model.now < scenario.starts_at + 2 * port.seconds_per_day) model.step();
        for (model.incidentList()) |incident| try testing.expect(incident.kind != .breaker_trip);
    }
}

test "a raised under-keel clearance counts the tide windows it withdraws from the vessels bound in" {
    const model = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(model);
    var rules = model.rules;
    rules.automatic_planning = false;
    try testing.expect(model.submit(.{ .set_rules = rules }));
    const hollis_bay = findByName(model, 1, 1).?;
    try testing.expect(model.submit(.{ .queue = .{ .vessel = hollis_bay.serial, .berth = 1 } }));
    model.step();
    try testing.expectEqual(port.Phase.queued, hollis_bay.phase);

    var cursor = model.events.written;
    rules.under_keel_clearance_decimetres = 30;
    try testing.expect(model.submit(.{ .set_rules = rules }));
    model.step();
    var events = model.events.read(&cursor);
    const withdrawn = while (events.next()) |event| {
        if (event.kind == .rules_changed) break event.value;
    } else return error.NoRulesChanged;
    try testing.expectEqual(@as(i32, 1), withdrawn);
    try testing.expect(model.nextTideWindow(hollis_bay.draft_decimetres, @max(model.now, hollis_bay.estimated_eta)) == null);
}

test "conditions scale the scenario's fronts and its arrivals, and at 100% leave the run as written" {
    const written = try made(&scenarios.spring_tides);
    defer testing.allocator.destroy(written);
    const as_written = try testing.allocator.create(Port);
    defer testing.allocator.destroy(as_written);
    as_written.initWith(&scenarios.spring_tides, .{});
    const harder = try testing.allocator.create(Port);
    defer testing.allocator.destroy(harder);
    harder.initWith(&scenarios.spring_tides, .{ .weather_severity_percent = 200, .traffic_percent = 300 });
    const front_peaks = hours(13);
    stepUntil(written, front_peaks);
    stepUntil(as_written, front_peaks);
    stepUntil(harder, front_peaks);
    try testing.expectEqual(written.checksum(), as_written.checksum());
    try testing.expect(harder.weather.wind_deciknots > written.weather.wind_deciknots);
    try testing.expect(harder.next_serial > written.next_serial);
}

const std = @import("std");
const tide_model = @import("tide.zig");
const weather_model = @import("weather.zig");

pub const Tide = tide_model.Tide;
pub const Front = weather_model.Front;
pub const Weather = weather_model.Weather;
pub const scenarios = @import("scenarios.zig");

/// Simulated seconds in one step of the model.
pub const tick_seconds = 10;
pub const seconds_per_day = 86_400;

/// How much the model holds, fixed when it is made.
pub const Capacity = struct {
    vessels: u16 = 96,
    events: u32 = 512,
    telemetry: u32 = 4096,
    pending_commands: u16 = 64,
    command_log: u32 = 1024,
    incidents: u16 = 16,
};

pub const Kind = enum(u8) { container, bulk, reefer, ro_ro };

/// Where a vessel's call stands. The first four are planned by the
/// harbourmaster; from `cleared` on, the ship reports them.
pub const Phase = enum(u8) {
    announced,
    requested,
    accepted,
    queued,
    cleared,
    berthing,
    working,
    departing,
    departed,

    pub fn isPlanned(phase: Phase) bool {
        return @intFromEnum(phase) <= @intFromEnum(Phase.queued);
    }
};

pub const Motion = enum(u8) { at_sea, underway, anchored, waiting_for_pilot, waiting_for_water, alongside };

pub const vessel_first_names = [_][]const u8{ "Aster", "Hollis", "Kestrel", "Corran", "Nordvik", "Saltire", "Brennock", "Halcyon", "Marram", "Tern", "Larch", "Solway", "Ardent", "Fulmar", "Gannet", "Orkney" };
pub const vessel_second_names = [_][]const u8{ "Meridian", "Bay", "Ore", "Light", "Spirit", "Star", "Trader", "Venture", "Pride", "Dawn", "Express", "Carrier" };

pub const VesselName = struct {
    first: u8,
    second: u8,

    pub fn format(name: VesselName, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        try writer.print("{s} {s}", .{ vessel_first_names[name.first], vessel_second_names[name.second] });
    }
};

pub const Vessel = struct {
    /// Unique for the run; commands name vessels by it.
    serial: u32,
    name: VesselName,
    kind: Kind,
    length_metres: u16,
    draft_decimetres: u16,
    /// Cargo moves to discharge here.
    moves: u32,
    reefer_units: u16 = 0,
    /// The master files the berth request from the captain portal, so the
    /// model files none for this vessel.
    master_files_request: bool = false,
    phase: Phase = .announced,
    motion: Motion = .at_sea,
    position_decimetres: [2]i32 = .{ 0, 0 },
    /// The direction it last moved in, in thousandths.
    heading: [2]i16 = .{ 0, -1000 },
    lane: u8 = 0,
    /// Sea still to cover before the pilot station.
    voyage_remaining_decimetres: u32 = 0,
    planned_speed_centimetres_per_second: u16 = 0,
    speed_centimetres_per_second: u16 = 0,
    booked_eta: u32 = 0,
    estimated_eta: u32 = 0,
    reported_eta: u32 = 0,
    berth: ?u8 = null,
    queue_position: u8 = 0,
    tugs_requested: u8 = 0,
    tugs_fast: u8 = 0,
    pilot_aboard: bool = false,
    approach_speed_millimetres_per_second: u16 = default_approach_speed,
    berthing_distance_millimetres: u32 = 0,
    closing_speed_millimetres_per_second: u32 = 0,
    released: u32 = 0,
    discharged: u32 = 0,
    customs_holds: u16 = 0,
    damaged: bool = false,
    unmooring_ticks: u16 = 0,

    pub fn minutesLate(vessel: Vessel) i32 {
        return @divTrunc(@as(i32, @intCast(vessel.estimated_eta)) - @as(i32, @intCast(vessel.booked_eta)), 60);
    }
};

pub const BerthPlan = struct {
    name: []const u8,
    length_metres: u16,
    depth_decimetres: u16,
    centre_decimetres: [2]i32,
};

const berth_gap_decimetres = 200;
const berth_lengths = [_]u16{ 300, 320, 280, 260, 200, 220 };
const berth_depths = [_]u16{ 150, 150, 150, 155, 110, 125 };

/// The six berths along the quay, west to east.
pub const berth_plans: [berth_lengths.len]BerthPlan = plans: {
    var plans: [berth_lengths.len]BerthPlan = undefined;
    var west: i32 = -8_400;
    for (&plans, berth_lengths, berth_depths, 0..) |*plan, length, depth, index| {
        const span: i32 = @as(i32, length) * 10;
        plan.* = .{ .name = &[_]u8{ 'B', '1' + index }, .length_metres = length, .depth_decimetres = depth, .centre_decimetres = .{ west + @divTrunc(span, 2), 0 } };
        west += span + berth_gap_decimetres;
    }
    break :plans plans;
};
pub const berth_count = berth_plans.len;

pub const Berth = struct {
    /// The serial of the vessel holding it, or 0.
    occupant: u32 = 0,
    closed_until: u32 = 0,
};

pub const crane_count = 8;
pub const tug_count = 4;
pub const pilot_count = 3;

pub const pilot_station_decimetres: [2]i32 = .{ 0, 60_000 };
pub const turning_basin_decimetres: [2]i32 = .{ 0, 4_000 };
pub const anchorage_decimetres: [2]i32 = .{ 30_000, 70_000 };
/// How far out the approach lanes are drawn: a vessel nearer than this is
/// on the chart.
pub const lane_length_decimetres = 540_000;
/// The approach lanes' directions from the pilot station, in thousandths.
pub const lane_directions = [_][2]i32{ .{ 0, 1000 }, .{ 707, 707 }, .{ -707, 707 } };
/// The channel's charted depth, before the tide.
pub const channel_depth_decimetres = 110;

const anchoring_distance_decimetres = 120_000;
const channel_speed_centimetres_per_second = 412;
const departure_speed_centimetres_per_second = 720;
const default_approach_speed = 200;
const berthing_distance_millimetres = 400_000;
const contact_speed_limit_millimetres_per_second = 150;
const tug_hold = 150_000;
const crane_move_seconds = 90;
const ramp_move_seconds = 60;
const request_lead_seconds = 12 * 3600;
const notice_seconds = 36 * 3600;
const eta_report_step_seconds = 600;

pub const ReeferStack = struct {
    units: u16,
    set_point_decidegrees: i16 = -180,
    temperature_decidegrees: i16,
    cooling: bool = false,
    deferred_until: u32 = 0,
};

pub const reefer_stack_names = [_][]const u8{ "A", "B", "C", "D" };
/// The coldest and warmest set points a reefer stack takes.
pub const reefer_set_point_lowest_decidegrees = -300;
pub const reefer_set_point_highest_decidegrees = 200;
const reefer_hysteresis_decidegrees = 15;
pub const reefer_kilowatts_per_unit = 4;
pub const crane_kilowatts = 350;
/// What the quay draws with every crane and reefer off.
pub const base_kilowatts = 1500;
const reefer_deferral_seconds = 90;

pub const Grid = struct {
    load_kilowatts: u32 = 0,
    cranes_throttled: bool = false,
    breaker_open_until: u32 = 0,
    /// The controller sheds cranes, not reefers, while the load is over
    /// the soft cap.
    reefers_first: bool = false,
    /// A bit per crane, by its index, that the controller has shed.
    shed_cranes: u8 = 0,

    comptime {
        std.debug.assert(crane_count <= @bitSizeOf(u8));
    }

    pub fn craneShed(grid: Grid, crane: usize) bool {
        return grid.shed_cranes & craneBit(crane) != 0;
    }

    pub fn shedCraneCount(grid: Grid) u8 {
        return @popCount(grid.shed_cranes);
    }
};

fn craneBit(crane: usize) u8 {
    return @as(u8, 1) << @intCast(crane);
}

/// What a `reefer_set_point_changed` event's value says: the stack and its
/// new set point.
///
/// ```zig
/// if (event.kind == .reefer_set_point_changed) {
///     const change: port.SetPointChange = .fromValue(event.value);
///     show(port.reefer_stack_names[change.stack], change.set_point_decidegrees);
/// }
/// ```
pub const SetPointChange = struct {
    stack: u8,
    set_point_decidegrees: i16,

    const stacks_per_value_step = 16;

    comptime {
        std.debug.assert(reefer_stack_names.len <= stacks_per_value_step);
    }

    pub fn toValue(change: SetPointChange) i32 {
        return @as(i32, change.set_point_decidegrees) * stacks_per_value_step + change.stack;
    }

    pub fn fromValue(value: i32) SetPointChange {
        return .{ .stack = @intCast(@mod(value, stacks_per_value_step)), .set_point_decidegrees = @intCast(@divFloor(value, stacks_per_value_step)) };
    }
};

pub const yard_block_names = [_][]const u8{ "A", "B", "C", "D" };
pub const yard_block_count = yard_block_names.len;
const truck_box_seconds = 60;
const train_box_seconds = 150;

/// The yard block a crane stacks its boxes in, when they are not reefers.
pub fn yardBlockOfCrane(crane: usize) usize {
    return crane * yard_block_count / crane_count;
}

/// The yard's parts: a block for each pair of cranes, then the reefer
/// rows, which leave by road alone. Trucks take boxes from each part while
/// the gate is open; trains take from each block at any hour.
pub const reefer_rows = yard_block_count;
pub const yard_part_count = yard_block_count + 1;

/// Boxes in a part of the yard, and how many it has sent on since the run
/// began.
pub const YardPart = struct {
    boxes: u32 = 0,
    to_gate: u32 = 0,
    to_rail: u32 = 0,

    fn loadTruck(part: *YardPart, progress: *u16) void {
        if (!loaded(part, progress, truck_box_seconds)) return;
        part.to_gate += 1;
    }

    fn loadTrain(part: *YardPart, progress: *u16) void {
        if (!loaded(part, progress, train_box_seconds)) return;
        part.to_rail += 1;
    }

    fn loaded(part: *YardPart, progress: *u16, box_seconds: u16) bool {
        if (part.boxes == 0) return false;
        progress.* += tick_seconds;
        if (progress.* < box_seconds) return false;
        progress.* = 0;
        part.boxes -= 1;
        return true;
    }
};

pub const Commodity = enum(u8) { bunker_fuel, freight_index, grain, iron_ore };

/// The port's rules, which the model, and so every page, follows.
pub const Rules = struct {
    under_keel_clearance_decimetres: u16 = 8,
    /// Above it, berthing is suspended; tenths of a knot.
    berthing_wind_limit: u16 = 350,
    tugs_for_small_vessels: u8 = 1,
    tugs_for_large_vessels: u8 = 2,
    large_vessel_metres: u16 = 200,
    /// Above this wind every vessel needs `tugs_in_high_wind`, if that is more.
    high_wind: u16 = 250,
    tugs_in_high_wind: u8 = 0,
    grid_soft_cap_kilowatts: u32 = 4_500,
    grid_rating_kilowatts: u32 = 5_000,
    /// How far above its set point a deferred reefer stack may warm.
    reefer_allowance_decidegrees: i16 = 40,
    /// The model accepts, queues, clears and releases vessels itself.
    automatic_planning: bool = true,
    /// Seconds after midnight, in port time; trucks leave only between.
    gate_opens_at: u32 = 6 * 3600,
    gate_closes_at: u32 = 22 * 3600,

    pub fn gateOpenAt(rules: Rules, time_of_day: u32) bool {
        return time_of_day >= rules.gate_opens_at and time_of_day < rules.gate_closes_at;
    }

    pub fn minimumTugs(rules: Rules, length_metres: u16, wind: u16) u8 {
        const by_length = if (length_metres > rules.large_vessel_metres) rules.tugs_for_large_vessels else rules.tugs_for_small_vessels;
        return if (wind > rules.high_wind) @max(by_length, rules.tugs_in_high_wind) else by_length;
    }

    pub fn requiredDepthDecimetres(rules: Rules, draft_decimetres: u16) u32 {
        return @as(u32, draft_decimetres) + rules.under_keel_clearance_decimetres;
    }
};

pub const Command = union(enum) {
    request_berth: struct { vessel: u32, eta: u32, tugs: u8 },
    accept: struct { vessel: u32 },
    queue: struct { vessel: u32, berth: u8 },
    reorder: struct { vessel: u32, position: u8 },
    clear_to_approach: struct { vessel: u32, tugs: u8, approach_speed_millimetres_per_second: u16 = default_approach_speed },
    hold: struct { vessel: u32 },
    release_tug: struct { vessel: u32 },
    release_for_discharge: struct { vessel: u32, moves: u32 },
    customs_hold: struct { vessel: u32, containers: u16 },
    clear_customs_hold: struct { vessel: u32, containers: u16 },
    report_delay: struct { vessel: u32, seconds: u32 },
    assign_crane: struct { crane: u8, berth: u8 },
    pause_crane_shift: struct { paused: bool },
    /// Restores every deferred reefer stack and has the grid's controller
    /// shed cranes instead, or, with `first` false, defer reefers again.
    put_reefers_first: struct { first: bool },
    /// Refused unless between the lowest and highest set points.
    set_reefer_set_point: struct { stack: u8, set_point_decidegrees: i16 },
    /// For a box an inspector found damaged; `vessel` is 0 for a box that
    /// came by road, and `container` its line of her manifest.
    raise_damage_claim: struct { vessel: u32, container: u32 },
    set_rules: Rules,
    set_conditions: Conditions,
};

/// How hard the training environment runs its scenario: how strong its
/// fronts blow and how many ships it sends, against the scenario as
/// written, which is 100%.
pub const Conditions = struct {
    weather_severity_percent: u16 = 100,
    traffic_percent: u16 = 100,

    pub const most_weather_severity_percent = 200;
    pub const most_traffic_percent = 300;

    /// A front's share of the wind, the gusts or the waves, at this severity.
    pub fn scaledByWeather(conditions: Conditions, value: u32) u32 {
        return value * conditions.weather_severity_percent / 100;
    }

    fn arrivalsPerDay(conditions: Conditions, scenario: *const Scenario) u32 {
        return @as(u32, scenario.arrivals_per_day) * conditions.traffic_percent / 100;
    }
};

pub const Refusal = enum(u8) {
    no_such_vessel,
    wrong_phase,
    berth_too_small,
    berth_taken,
    berth_closed,
    too_few_tugs,
    not_enough_tugs_in_port,
    wind_over_limit,
    no_such_crane,
    no_such_reefer_stack,
    set_point_out_of_range,
    log_full,
};

pub const EventKind = enum(u8) {
    vessel_announced,
    request_filed,
    accepted,
    queued,
    cleared,
    held,
    pilot_aboard,
    waiting_for_water,
    tugs_fast,
    tug_released,
    alongside,
    discharge_complete,
    customs_holds_changed,
    departing,
    departed,
    delay_reported,
    eta_changed,
    weather_warning,
    weather_cleared,
    reefers_deferred,
    reefers_restored,
    cranes_throttled,
    cranes_restored,
    crane_shift_changed,
    /// Its value is 1 once the reefers come first, 0 once they no longer do.
    reefer_priority_changed,
    /// Its value is how many cranes are shed now.
    cranes_shed,
    /// Its value is a `SetPointChange`'s.
    reefer_set_point_changed,
    /// Its value is the box's line of her manifest.
    damage_claim_raised,
    /// Its value is 1 as the gate opens, 0 as it closes.
    gate_changed,
    breaker_tripped,
    allision,
    /// Its value is how many vessels bound in lost their tide window.
    rules_changed,
    command_refused,
    vessel_refused,
};

pub const Event = struct {
    at: u32,
    kind: EventKind,
    /// The vessel's serial, or 0.
    vessel: u32 = 0,
    value: i32 = 0,
};

pub const TelemetrySource = enum(u8) { ais, weather, crane, reefer, grid, tide, market };

pub const Telemetry = struct {
    at: u32,
    source: TelemetrySource,
    subject: u32 = 0,
    value: i32 = 0,
    detail: i32 = 0,
};

pub const IncidentKind = enum(u8) { allision, breaker_trip };

pub const Incident = struct {
    at: u32,
    kind: IncidentKind,
    vessel: u32 = 0,
    berth: u8 = 0,
    impact_millimetres_per_second: u32 = 0,
    wind: u16 = 0,
};

/// When a vessel has the water she needs in the channel, in seconds of the
/// scenario.
pub const TideWindow = struct { opens: u32, closes: u32 };

/// A command and the tick it was applied at, so a run can be replayed.
pub const LoggedCommand = struct { tick: u32, command: Command };

/// A command a scenario gives at an instant, as a recorded run does.
pub const ScriptedCommand = struct { at: u32, command: Command };

/// A vessel a scenario starts with, at the stage of its call it gives.
pub const StartingVessel = struct {
    name: VesselName,
    kind: Kind,
    length_metres: u16,
    draft_decimetres: u16,
    moves: u32,
    reefer_units: u16 = 0,
    master_files_request: bool = false,
    phase: Phase,
    /// For a vessel still at sea: seconds from the start until it reaches
    /// the pilot station.
    arrives_in_seconds: u32 = 0,
    berth: ?u8 = null,
    discharged_permille: u16 = 0,
    lane: u8 = 0,
    at_pilot_station: bool = false,
};

pub const Scenario = struct {
    name: []const u8,
    seed: u64,
    starts_at: u32,
    tide: Tide = .{},
    base_wind: u16 = 120,
    base_direction_degrees: u16 = 230,
    base_waves_centimetres: u16 = 60,
    fronts: []const Front = &.{},
    arrivals_per_day: u16 = 10,
    fleet: []const StartingVessel = &.{},
    script: []const ScriptedCommand = &.{},
    rules: Rules = .{},
};

/// A ring that keeps its newest `capacity` items, each numbered from 0 in
/// the order written, so each reader keeps its own place.
pub fn Ring(comptime Item: type, comptime capacity: u32) type {
    return struct {
        const Self = @This();

        items: [capacity]Item = undefined,
        written: u64 = 0,

        pub fn push(ring: *Self, item: Item) void {
            ring.items[@intCast(ring.written % capacity)] = item;
            ring.written += 1;
        }

        /// The items written since `cursor.*`, oldest first; those
        /// overwritten before they were read are counted in `missed`.
        pub fn read(ring: *const Self, cursor: *u64) Reader {
            const oldest = ring.written -| capacity;
            const missed = oldest -| cursor.*;
            cursor.* = @max(cursor.*, oldest);
            return .{ .ring = ring, .cursor = cursor, .missed = missed };
        }

        pub const Reader = struct {
            ring: *const Self,
            cursor: *u64,
            missed: u64,

            pub fn next(reader: *Reader) ?Item {
                if (reader.cursor.* >= reader.ring.written) return null;
                const item = reader.ring.items[@intCast(reader.cursor.* % capacity)];
                reader.cursor.* += 1;
                return item;
            }
        };
    };
}

/// The Port of Saltmere: a pure function of its scenario, its seed and
/// the commands it is given, stepped `tick_seconds` at a time, in
/// storage fixed when it is made.
///
/// ```zig
/// var port: Port(.{}) = undefined;
/// port.init(&scenarios.spring_tides);
/// _ = port.submit(.{ .accept = .{ .vessel = serial } });
/// port.advance(60);
/// var cursor: u64 = 0;
/// var events = port.events.read(&cursor);
/// while (events.next()) |event| show(event);
/// ```
pub fn Port(comptime capacity: Capacity) type {
    return struct {
        const Self = @This();

        pub const EventRing = Ring(Event, capacity.events);
        pub const TelemetryRing = Ring(Telemetry, capacity.telemetry);

        scenario: *const Scenario,
        prng: std.Random.DefaultPrng,
        now: u32,
        tick: u32 = 0,
        carried_seconds: u32 = 0,
        next_serial: u32 = 1,
        next_arrival_at: u32,
        next_script_index: usize = 0,
        rules: Rules,
        conditions: Conditions = .{},
        weather: Weather = .{},
        warned_fronts: u32 = 0,

        vessels: [capacity.vessels]Vessel = undefined,
        vessel_in_use: [capacity.vessels]bool = @splat(false),
        berths: [berth_count]Berth = @splat(.{}),
        crane_berths: [crane_count]u8 = .{ 0, 0, 1, 1, 2, 2, 3, 3 },
        crane_progress: [crane_count]u16 = @splat(0),
        crane_moves: [crane_count]u32 = @splat(0),
        crane_shift_paused: bool = false,
        ramp_progress: [berth_count]u16 = @splat(0),
        tugs_in_use: u8 = 0,
        pilots_in_use: u8 = 0,
        reefers: [reefer_stack_names.len]ReeferStack,
        yard: [yard_part_count]YardPart = .{ .{ .boxes = 420 }, .{ .boxes = 380 }, .{ .boxes = 510 }, .{ .boxes = 290 }, .{ .boxes = 60 } },
        gate_open: bool,
        truck_progress: [yard_part_count]u16 = @splat(0),
        train_progress: [yard_block_count]u16 = @splat(0),
        damage_claims: u32 = 0,
        grid: Grid = .{},
        prices_cents: [@typeInfo(Commodity).@"enum".fields.len]i32 = .{ 61_500, 182_000, 24_800, 10_950 },

        pending: [capacity.pending_commands]Command = undefined,
        pending_count: u16 = 0,
        command_log: [capacity.command_log]LoggedCommand = undefined,
        logged_commands: u32 = 0,
        incidents: [capacity.incidents]Incident = undefined,
        incident_count: u16 = 0,

        events: EventRing = .{},
        telemetry: TelemetryRing = .{},

        refused_commands: u32 = 0,
        refused_vessels: u32 = 0,
        refused_incidents: u32 = 0,

        pub fn init(port: *Self, scenario: *const Scenario) void {
            port.initWith(scenario, .{});
        }

        /// `init`, with the scenario run under `conditions`.
        pub fn initWith(port: *Self, scenario: *const Scenario, conditions: Conditions) void {
            port.* = .{
                .scenario = scenario,
                .conditions = conditions,
                .prng = .init(scenario.seed),
                .now = scenario.starts_at,
                .next_arrival_at = scenario.starts_at,
                .rules = scenario.rules,
                .reefers = .{
                    .{ .units = 120, .temperature_decidegrees = -190 },
                    .{ .units = 212, .temperature_decidegrees = -172 },
                    .{ .units = 90, .temperature_decidegrees = -183 },
                    .{ .units = 160, .temperature_decidegrees = -166 },
                },
                .gate_open = scenario.rules.gateOpenAt(scenario.starts_at % seconds_per_day),
            };
            port.scheduleNextArrival();
            for (scenario.fleet) |starting| port.place(starting);
            port.updateWeather();
            port.grid.load_kilowatts = port.gridLoad();
        }

        /// Takes a command for the next tick; false when the queue is full,
        /// which is counted.
        pub fn submit(port: *Self, command: Command) bool {
            if (port.pending_count == capacity.pending_commands) {
                port.refused_commands += 1;
                return false;
            }
            port.pending[port.pending_count] = command;
            port.pending_count += 1;
            return true;
        }

        /// Steps the model through `seconds` of simulated time; what is left
        /// of a tick waits for the next call.
        pub fn advance(port: *Self, seconds: u32) void {
            port.carried_seconds += seconds;
            while (port.carried_seconds >= tick_seconds) {
                port.carried_seconds -= tick_seconds;
                port.step();
            }
        }

        pub fn step(port: *Self) void {
            port.applyScript();
            for (port.pending[0..port.pending_count]) |command| port.applyLogged(command);
            port.pending_count = 0;
            port.updateWeather();
            port.generateTraffic();
            if (port.rules.automatic_planning and port.tick % 6 == 0) port.planAutomatically();
            for (&port.vessels, &port.vessel_in_use) |*moving, in_use| {
                if (in_use) port.advanceVessel(moving);
            }
            port.releaseDeparted();
            port.workCargo();
            port.moveYard();
            port.balanceGrid();
            port.reportReadings();
            port.now += tick_seconds;
            port.tick += 1;
        }

        pub fn vesselBySerial(port: *Self, serial: u32) ?*Vessel {
            for (&port.vessels, port.vessel_in_use) |*candidate, in_use| {
                if (in_use and candidate.serial == serial) return candidate;
            }
            return null;
        }

        pub fn vesselCount(port: *const Self) u16 {
            var count: u16 = 0;
            for (port.vessel_in_use) |in_use| count += @intFromBool(in_use);
            return count;
        }

        pub fn tideMillimetres(port: *const Self) i32 {
            return port.scenario.tide.heightAt(port.now);
        }

        /// Whether a vessel of `draft_decimetres` has water in the channel at `seconds`.
        pub fn hasWater(port: *const Self, draft_decimetres: u16, seconds: u32) bool {
            return port.hasWaterUnder(port.rules, draft_decimetres, seconds);
        }

        fn hasWaterUnder(port: *const Self, rules: Rules, draft_decimetres: u16, seconds: u32) bool {
            const depth: i64 = @as(i64, channel_depth_decimetres) * 100 + port.scenario.tide.heightAt(seconds);
            return depth >= @as(i64, rules.requiredDepthDecimetres(draft_decimetres)) * 100;
        }

        /// The next span of at least half an hour from `from` in which a vessel
        /// of `draft_decimetres` has water, looking two days ahead.
        pub fn nextTideWindow(port: *const Self, draft_decimetres: u16, from: u32) ?TideWindow {
            return port.nextTideWindowUnder(port.rules, draft_decimetres, from);
        }

        fn nextTideWindowUnder(port: *const Self, rules: Rules, draft_decimetres: u16, from: u32) ?TideWindow {
            const step_seconds = 600;
            var at = from;
            var opens: ?u32 = null;
            while (at < from + 2 * seconds_per_day) : (at += step_seconds) {
                const water = port.hasWaterUnder(rules, draft_decimetres, at);
                if (water and opens == null) opens = at;
                if (!water) {
                    if (opens) |window_opens| {
                        if (at - window_opens >= 1800) return .{ .opens = window_opens, .closes = at };
                        opens = null;
                    }
                }
            }
            return if (opens) |window_opens| .{ .opens = window_opens, .closes = at } else null;
        }

        pub fn incidentList(port: *const Self) []const Incident {
            return port.incidents[0..port.incident_count];
        }

        pub fn loggedCommands(port: *const Self) []const LoggedCommand {
            return port.command_log[0..@min(port.logged_commands, capacity.command_log)];
        }

        /// A hash of everything the model holds, written byte by byte in
        /// little-endian order, so equal runs agree on every target.
        pub fn checksum(port: *const Self) u64 {
            var hasher = std.hash.Wyhash.init(port.scenario.seed);
            const hash = HashWriter{ .hasher = &hasher };
            hash.ints(.{ port.now, port.tick, port.next_serial, port.next_arrival_at, port.tugs_in_use, port.pilots_in_use, port.grid.load_kilowatts, port.grid.breaker_open_until, port.events.written, port.telemetry.written, port.incident_count, port.refused_vessels, port.refused_commands });
            hash.ints(.{ port.weather.wind, port.weather.gust, port.weather.waves_centimetres, @intFromBool(port.grid.cranes_throttled), @intFromBool(port.crane_shift_paused), @intFromBool(port.grid.reefers_first), port.grid.shed_cranes });
            for (port.vessels, port.vessel_in_use) |hashed, in_use| {
                if (!in_use) continue;
                hash.ints(.{ hashed.serial, @intFromEnum(hashed.phase), @intFromEnum(hashed.motion), hashed.position_decimetres[0], hashed.position_decimetres[1], hashed.voyage_remaining_decimetres, hashed.speed_centimetres_per_second, hashed.estimated_eta, hashed.booked_eta, hashed.berth orelse 0xff, hashed.tugs_fast, hashed.berthing_distance_millimetres, hashed.closing_speed_millimetres_per_second, hashed.released, hashed.discharged, hashed.customs_holds, @intFromBool(hashed.damaged) });
            }
            for (port.berths) |hashed_berth| hash.ints(.{ hashed_berth.occupant, hashed_berth.closed_until });
            for (port.reefers) |stack| hash.ints(.{ stack.set_point_decidegrees, stack.temperature_decidegrees, @intFromBool(stack.cooling), stack.deferred_until });
            for (port.yard, port.truck_progress) |part, truck_progress| hash.ints(.{ part.boxes, part.to_gate, part.to_rail, truck_progress });
            for (port.train_progress) |train_progress| hash.ints(.{train_progress});
            hash.ints(.{ @intFromBool(port.gate_open), port.damage_claims });
            for (port.crane_berths, port.crane_moves) |berth, moves| hash.ints(.{ berth, moves });
            for (port.prices_cents) |price| hash.ints(.{price});
            return hasher.final();
        }

        const HashWriter = struct {
            hasher: *std.hash.Wyhash,

            fn ints(writer: HashWriter, values: anytype) void {
                inline for (values) |value| {
                    const wide: i64 = @intCast(value);
                    var bytes: [8]u8 = undefined;
                    std.mem.writeInt(i64, &bytes, wide, .little);
                    writer.hasher.update(&bytes);
                }
            }
        };

        fn randomness(port: *Self) std.Random {
            return port.prng.random();
        }

        fn emit(port: *Self, kind: EventKind, vessel_serial: u32, value: i32) void {
            port.events.push(.{ .at = port.now, .kind = kind, .vessel = vessel_serial, .value = value });
        }

        fn report(port: *Self, source: TelemetrySource, subject: u32, value: i32, detail: i32) void {
            port.telemetry.push(.{ .at = port.now, .source = source, .subject = subject, .value = value, .detail = detail });
        }

        fn refuse(port: *Self, vessel_serial: u32, refusal: Refusal) void {
            port.emit(.command_refused, vessel_serial, @intFromEnum(refusal));
        }

        fn recordIncident(port: *Self, incident: Incident) void {
            if (port.incident_count == capacity.incidents) {
                port.refused_incidents += 1;
                return;
            }
            port.incidents[port.incident_count] = incident;
            port.incident_count += 1;
        }

        fn applyScript(port: *Self) void {
            const script = port.scenario.script;
            while (port.next_script_index < script.len and script[port.next_script_index].at <= port.now) : (port.next_script_index += 1) {
                port.apply(script[port.next_script_index].command);
            }
        }

        fn applyLogged(port: *Self, command: Command) void {
            if (port.logged_commands < capacity.command_log) {
                port.command_log[port.logged_commands] = .{ .tick = port.tick, .command = command };
                port.logged_commands += 1;
            } else {
                port.refused_commands += 1;
                port.refuse(0, .log_full);
                return;
            }
            port.apply(command);
        }

        fn apply(port: *Self, command: Command) void {
            switch (command) {
                .request_berth => |request| {
                    const requesting = port.vesselBySerial(request.vessel) orelse return port.refuse(request.vessel, .no_such_vessel);
                    if (requesting.phase != .announced) return port.refuse(request.vessel, .wrong_phase);
                    requesting.booked_eta = request.eta;
                    requesting.tugs_requested = request.tugs;
                    requesting.phase = .requested;
                    port.emit(.request_filed, requesting.serial, @intCast(request.eta));
                },
                .accept => |accept| {
                    const accepted = port.vesselBySerial(accept.vessel) orelse return port.refuse(accept.vessel, .no_such_vessel);
                    if (accepted.phase != .requested) return port.refuse(accept.vessel, .wrong_phase);
                    accepted.phase = .accepted;
                    port.emit(.accepted, accepted.serial, 0);
                },
                .queue => |queue| {
                    const queued = port.vesselBySerial(queue.vessel) orelse return port.refuse(queue.vessel, .no_such_vessel);
                    if (queued.phase != .accepted and queued.phase != .queued) return port.refuse(queue.vessel, .wrong_phase);
                    if (queue.berth >= berth_count or !fits(queued.*, queue.berth)) return port.refuse(queue.vessel, .berth_too_small);
                    if (queued.phase != .queued) queued.queue_position = port.queueLength();
                    queued.phase = .queued;
                    queued.berth = queue.berth;
                    port.emit(.queued, queued.serial, queue.berth);
                },
                .reorder => |reorder| {
                    const moved = port.vesselBySerial(reorder.vessel) orelse return port.refuse(reorder.vessel, .no_such_vessel);
                    if (moved.phase != .queued) return port.refuse(reorder.vessel, .wrong_phase);
                    port.moveInQueue(moved, reorder.position);
                },
                .clear_to_approach => |clearance| port.clear(clearance.vessel, clearance.tugs, clearance.approach_speed_millimetres_per_second),
                .hold => |hold| {
                    const held = port.vesselBySerial(hold.vessel) orelse return port.refuse(hold.vessel, .no_such_vessel);
                    if (held.phase != .cleared or held.pilot_aboard) return port.refuse(hold.vessel, .wrong_phase);
                    held.phase = .queued;
                    held.queue_position = 0;
                    port.tugs_in_use -= held.tugs_requested;
                    if (held.motion != .at_sea) held.motion = .underway;
                    port.emit(.held, held.serial, 0);
                },
                .release_tug => |release| {
                    const releasing = port.vesselBySerial(release.vessel) orelse return port.refuse(release.vessel, .no_such_vessel);
                    if (releasing.tugs_fast == 0) return port.refuse(release.vessel, .wrong_phase);
                    if (releasing.tugs_fast <= port.rules.minimumTugs(releasing.length_metres, port.weather.gust)) return port.refuse(release.vessel, .too_few_tugs);
                    releasing.tugs_fast -= 1;
                    port.tugs_in_use -= 1;
                    port.emit(.tug_released, releasing.serial, releasing.tugs_fast);
                },
                .release_for_discharge => |release| {
                    const releasing = port.vesselBySerial(release.vessel) orelse return port.refuse(release.vessel, .no_such_vessel);
                    releasing.released = @min(releasing.moves, releasing.released + release.moves);
                },
                .customs_hold => |hold| {
                    const holding = port.vesselBySerial(hold.vessel) orelse return port.refuse(hold.vessel, .no_such_vessel);
                    holding.customs_holds += hold.containers;
                    port.emit(.customs_holds_changed, holding.serial, holding.customs_holds);
                },
                .clear_customs_hold => |clearing| {
                    const holding = port.vesselBySerial(clearing.vessel) orelse return port.refuse(clearing.vessel, .no_such_vessel);
                    holding.customs_holds -|= clearing.containers;
                    port.emit(.customs_holds_changed, holding.serial, holding.customs_holds);
                },
                .report_delay => |delay| {
                    const delayed = port.vesselBySerial(delay.vessel) orelse return port.refuse(delay.vessel, .no_such_vessel);
                    if (delayed.motion != .at_sea) return port.refuse(delay.vessel, .wrong_phase);
                    delayed.voyage_remaining_decimetres += delay.seconds / tick_seconds * delayed.planned_speed_centimetres_per_second;
                    port.emit(.delay_reported, delayed.serial, @intCast(delay.seconds));
                },
                .assign_crane => |assignment| {
                    if (assignment.crane >= crane_count or assignment.berth >= berth_count) return port.refuse(0, .no_such_crane);
                    port.crane_berths[assignment.crane] = assignment.berth;
                },
                .pause_crane_shift => |shift| {
                    port.crane_shift_paused = shift.paused;
                    port.emit(.crane_shift_changed, 0, @intFromBool(shift.paused));
                },
                .put_reefers_first => |priority| {
                    port.grid.reefers_first = priority.first;
                    if (priority.first) {
                        for (&port.reefers) |*stack| stack.deferred_until = @min(stack.deferred_until, port.now);
                    } else if (port.grid.shed_cranes != 0) {
                        port.grid.shed_cranes = 0;
                        port.emit(.cranes_shed, 0, 0);
                    }
                    port.emit(.reefer_priority_changed, 0, @intFromBool(priority.first));
                },
                .set_reefer_set_point => |change| {
                    if (change.stack >= reefer_stack_names.len) return port.refuse(0, .no_such_reefer_stack);
                    if (change.set_point_decidegrees < reefer_set_point_lowest_decidegrees or change.set_point_decidegrees > reefer_set_point_highest_decidegrees) return port.refuse(0, .set_point_out_of_range);
                    const stack = &port.reefers[change.stack];
                    stack.set_point_decidegrees = change.set_point_decidegrees;
                    port.emit(.reefer_set_point_changed, 0, (SetPointChange{ .stack = change.stack, .set_point_decidegrees = change.set_point_decidegrees }).toValue());
                    port.report(.reefer, change.stack, stack.temperature_decidegrees, @intFromBool(stack.cooling));
                },
                .raise_damage_claim => |claim| {
                    if (claim.vessel != 0 and port.vesselBySerial(claim.vessel) == null) return port.refuse(claim.vessel, .no_such_vessel);
                    port.damage_claims += 1;
                    port.emit(.damage_claim_raised, claim.vessel, @intCast(@min(claim.container, std.math.maxInt(i32))));
                },
                .set_rules => |rules| {
                    const withdrawn = port.tideWindowsWithdrawnBy(rules);
                    port.rules = rules;
                    port.emit(.rules_changed, 0, @intCast(withdrawn));
                },
                .set_conditions => |conditions| port.conditions = conditions,
            }
        }

        fn clear(port: *Self, serial: u32, tugs: u8, approach_speed: u16) void {
            const cleared = port.vesselBySerial(serial) orelse return port.refuse(serial, .no_such_vessel);
            if (cleared.phase != .queued) return port.refuse(serial, .wrong_phase);
            const berth_index = cleared.berth orelse return port.refuse(serial, .wrong_phase);
            const occupant = port.berths[berth_index].occupant;
            if (occupant != 0 and occupant != serial) return port.refuse(serial, .berth_taken);
            if (port.berths[berth_index].closed_until > port.now) return port.refuse(serial, .berth_closed);
            if (tugs < port.rules.minimumTugs(cleared.length_metres, port.weather.wind)) return port.refuse(serial, .too_few_tugs);
            if (port.tugs_in_use + tugs > tug_count) return port.refuse(serial, .not_enough_tugs_in_port);
            if (port.weather.wind > port.rules.berthing_wind_limit) return port.refuse(serial, .wind_over_limit);
            port.berths[berth_index].occupant = serial;
            port.tugs_in_use += tugs;
            cleared.tugs_requested = tugs;
            cleared.approach_speed_millimetres_per_second = approach_speed;
            cleared.phase = .cleared;
            if (cleared.motion == .anchored) cleared.motion = .underway;
            port.closeQueueGap(cleared.queue_position);
            port.emit(.cleared, serial, berth_index);
        }

        /// The vessels bound in, from a request on to their clearance, that
        /// have a tide window under the rules now and would have none under
        /// `rules`.
        fn tideWindowsWithdrawnBy(port: *const Self, rules: Rules) u32 {
            var withdrawn: u32 = 0;
            for (port.vessels, port.vessel_in_use) |candidate, in_use| {
                if (!in_use or candidate.phase == .announced or !candidate.phase.isPlanned()) continue;
                const from = @max(port.now, candidate.estimated_eta);
                if (port.nextTideWindow(candidate.draft_decimetres, from) == null) continue;
                if (port.nextTideWindowUnder(rules, candidate.draft_decimetres, from) == null) withdrawn += 1;
            }
            return withdrawn;
        }

        fn fits(candidate: Vessel, berth_index: u8) bool {
            const plan = berth_plans[berth_index];
            return candidate.length_metres + 20 <= plan.length_metres and candidate.draft_decimetres + 5 <= plan.depth_decimetres;
        }

        fn queueLength(port: *const Self) u8 {
            var length: u8 = 0;
            for (port.vessels, port.vessel_in_use) |candidate, in_use| length += @intFromBool(in_use and candidate.phase == .queued);
            return length;
        }

        fn moveInQueue(port: *Self, moved: *Vessel, position: u8) void {
            const target = @min(position, port.queueLength() - 1);
            const from = moved.queue_position;
            for (&port.vessels, port.vessel_in_use) |*other, in_use| {
                if (!in_use or other.phase != .queued or other == moved) continue;
                if (target < from and other.queue_position >= target and other.queue_position < from) other.queue_position += 1;
                if (target > from and other.queue_position > from and other.queue_position <= target) other.queue_position -= 1;
            }
            moved.queue_position = target;
        }

        fn closeQueueGap(port: *Self, left: u8) void {
            for (&port.vessels, port.vessel_in_use) |*other, in_use| {
                if (in_use and other.phase == .queued and other.queue_position > left) other.queue_position -= 1;
            }
        }

        fn updateWeather(port: *Self) void {
            const scenario = port.scenario;
            var wind: u32 = scenario.base_wind;
            var gusts: u32 = 0;
            var waves: u32 = scenario.base_waves_centimetres;
            var direction: u16 = scenario.base_direction_degrees;
            var strongest: u32 = 0;
            for (scenario.fronts, 0..) |front, index| {
                const strength = front.strengthAt(port.now);
                wind += port.conditions.scaledByWeather(front.peak_wind * strength / 1000);
                gusts += port.conditions.scaledByWeather(front.gusts * strength / 1000);
                waves += port.conditions.scaledByWeather(front.waves_centimetres * strength / 1000);
                if (strength > strongest) {
                    strongest = strength;
                    direction = front.direction_degrees;
                }
                const bit = @as(u32, 1) << @intCast(index);
                if (port.warned_fronts & bit == 0 and port.now + 3 * 3600 >= front.starts_at and port.now < front.endsAt()) {
                    port.warned_fronts |= bit;
                    port.emit(.weather_warning, 0, @intCast(front.starts_at));
                }
                if (port.warned_fronts & bit != 0 and port.now >= front.endsAt() and port.now < front.endsAt() + tick_seconds) {
                    port.emit(.weather_cleared, 0, @intCast(index));
                }
            }
            const gust = if (gusts == 0) 0 else port.randomness().uintAtMost(u32, gusts);
            port.weather = .{ .wind = @intCast(wind), .gust = @intCast(wind + gust), .direction_degrees = direction, .waves_centimetres = @intCast(waves) };
        }

        fn scheduleNextArrival(port: *Self) void {
            const per_day: u32 = @max(1, port.conditions.arrivalsPerDay(port.scenario));
            const spacing = seconds_per_day / per_day;
            port.next_arrival_at += spacing / 2 + port.randomness().uintLessThan(u32, spacing);
        }

        fn generateTraffic(port: *Self) void {
            if (port.conditions.arrivalsPerDay(port.scenario) == 0 or port.now < port.next_arrival_at) return;
            port.scheduleNextArrival();
            const random = port.randomness();
            const kind = random.enumValueWithIndex(Kind, u8);
            const length: u16 = switch (kind) {
                .container => random.intRangeAtMost(u16, 200, 300),
                .bulk => random.intRangeAtMost(u16, 180, 240),
                .reefer => random.intRangeAtMost(u16, 140, 180),
                .ro_ro => random.intRangeAtMost(u16, 150, 190),
            };
            const draft: u16 = switch (kind) {
                .container => random.intRangeAtMost(u16, 100, 140),
                .bulk => random.intRangeAtMost(u16, 110, 145),
                .reefer => random.intRangeAtMost(u16, 80, 100),
                .ro_ro => random.intRangeAtMost(u16, 70, 90),
            };
            const deep = port.rules.requiredDepthDecimetres(draft) > channel_depth_decimetres + @as(u32, @intCast(@divTrunc(port.scenario.tide.mean_millimetres, 100)));
            const earliest = port.now + notice_seconds;
            const eta = if (deep)
                port.scenario.tide.nextHighWater(earliest) + random.uintAtMost(u32, 5400) -| 2700
            else
                earliest + random.uintLessThan(u32, 12 * 3600);
            const name: VesselName = .{ .first = random.uintLessThan(u8, vessel_first_names.len), .second = random.uintLessThan(u8, vessel_second_names.len) };
            const moves: u32 = switch (kind) {
                .container => random.intRangeAtMost(u32, 500, 1200),
                .bulk => random.intRangeAtMost(u32, 300, 700),
                .reefer => random.intRangeAtMost(u32, 200, 400),
                .ro_ro => random.intRangeAtMost(u32, 150, 350),
            };
            _ = port.addVessel(.{
                .name = name,
                .kind = kind,
                .length_metres = length,
                .draft_decimetres = draft,
                .moves = moves,
                .reefer_units = if (kind == .reefer) random.intRangeAtMost(u16, 80, 300) else 0,
                .phase = .announced,
                .arrives_in_seconds = eta - port.now,
                .lane = random.uintLessThan(u8, lane_directions.len),
            });
        }

        fn addVessel(port: *Self, starting: StartingVessel) ?*Vessel {
            const slot = std.mem.indexOfScalar(bool, &port.vessel_in_use, false) orelse {
                port.refused_vessels += 1;
                port.emit(.vessel_refused, 0, 0);
                return null;
            };
            const speed: u16 = switch (starting.kind) {
                .container => 925,
                .bulk => 720,
                .reefer => 1030,
                .ro_ro => 980,
            };
            const eta = port.now + starting.arrives_in_seconds;
            port.vessel_in_use[slot] = true;
            const added = &port.vessels[slot];
            added.* = .{
                .serial = port.next_serial,
                .name = starting.name,
                .kind = starting.kind,
                .length_metres = starting.length_metres,
                .draft_decimetres = starting.draft_decimetres,
                .moves = starting.moves,
                .reefer_units = starting.reefer_units,
                .master_files_request = starting.master_files_request,
                .lane = starting.lane,
                .planned_speed_centimetres_per_second = speed,
                .speed_centimetres_per_second = speed,
                .voyage_remaining_decimetres = starting.arrives_in_seconds / tick_seconds * speed,
                .booked_eta = eta,
                .estimated_eta = eta,
                .reported_eta = eta,
            };
            port.next_serial += 1;
            port.emit(.vessel_announced, added.serial, @intCast(eta));
            return added;
        }

        fn place(port: *Self, starting: StartingVessel) void {
            const placed = port.addVessel(starting) orelse return;
            placed.phase = starting.phase;
            placed.berth = starting.berth;
            if (starting.phase == .queued) placed.queue_position = port.queueLength() - 1;
            if (starting.at_pilot_station) {
                placed.voyage_remaining_decimetres = 0;
                placed.motion = .waiting_for_pilot;
                placed.position_decimetres = pilot_station_decimetres;
            }
            switch (starting.phase) {
                .working => {
                    const berth_index = starting.berth.?;
                    port.berths[berth_index].occupant = placed.serial;
                    placed.motion = .alongside;
                    placed.voyage_remaining_decimetres = 0;
                    placed.position_decimetres = berth_plans[berth_index].centre_decimetres;
                    placed.released = placed.moves;
                    placed.discharged = placed.moves * starting.discharged_permille / 1000;
                    placed.booked_eta = port.now -| 6 * 3600;
                    placed.estimated_eta = placed.booked_eta;
                    placed.reported_eta = placed.booked_eta;
                },
                else => {},
            }
        }

        fn planAutomatically(port: *Self) void {
            for (&port.vessels, port.vessel_in_use) |*planned, in_use| {
                if (!in_use) continue;
                switch (planned.phase) {
                    .announced => if (!planned.master_files_request and planned.estimated_eta <= port.now + request_lead_seconds) {
                        port.apply(.{ .request_berth = .{ .vessel = planned.serial, .eta = planned.booked_eta, .tugs = port.rules.minimumTugs(planned.length_metres, 0) } });
                    },
                    .requested => port.apply(.{ .accept = .{ .vessel = planned.serial } }),
                    .accepted => if (port.bestBerth(planned.*)) |best| port.apply(.{ .queue = .{ .vessel = planned.serial, .berth = best } }),
                    else => {},
                }
            }
            for (&port.vessels, port.vessel_in_use) |*planned, in_use| {
                if (!in_use or planned.phase != .queued or planned.queue_position != 0) continue;
                const planned_berth = planned.berth orelse continue;
                if (planned.estimated_eta > port.now + 2 * 3600) continue;
                if (port.berths[planned_berth].occupant != 0 or port.berths[planned_berth].closed_until > port.now) continue;
                const tugs = port.rules.minimumTugs(planned.length_metres, port.weather.gust);
                if (port.tugs_in_use + tugs > tug_count or port.weather.wind > port.rules.berthing_wind_limit) continue;
                port.clear(planned.serial, tugs, default_approach_speed);
            }
        }

        /// The free berth that fits it with the least room to spare, or the
        /// fitting berth that frees first.
        fn bestBerth(port: *const Self, candidate: Vessel) ?u8 {
            var best: ?u8 = null;
            for (berth_plans, 0..) |plan, index| {
                const candidate_berth: u8 = @intCast(index);
                if (!fits(candidate, candidate_berth)) continue;
                if (best) |chosen| {
                    const chosen_free = port.berths[chosen].occupant == 0;
                    const free = port.berths[candidate_berth].occupant == 0;
                    if (free and !chosen_free) best = candidate_berth;
                    if (free == chosen_free and plan.length_metres < berth_plans[chosen].length_metres) best = candidate_berth;
                } else best = candidate_berth;
            }
            return best;
        }

        fn advanceVessel(port: *Self, moving: *Vessel) void {
            switch (moving.motion) {
                .at_sea => port.sail(moving),
                .underway => port.steam(moving),
                .anchored => {},
                .waiting_for_pilot => if (moving.phase == .cleared and port.pilots_in_use < pilot_count) {
                    port.pilots_in_use += 1;
                    moving.pilot_aboard = true;
                    moving.motion = .waiting_for_water;
                    port.emit(.pilot_aboard, moving.serial, 0);
                },
                .waiting_for_water => if (port.hasWater(moving.draft_decimetres, port.now)) {
                    moving.motion = .underway;
                } else if (port.tick % 30 == 0) {
                    port.emit(.waiting_for_water, moving.serial, port.tideMillimetres());
                },
                .alongside => port.workAlongside(moving),
            }
        }

        fn sail(port: *Self, sailing: *Vessel) void {
            const head_sea_permille: u32 = @min(400, @as(u32, port.weather.waves_centimetres) * 6 / 10);
            const swell = port.randomness().uintAtMost(u32, 40);
            const speed: u32 = @as(u32, sailing.planned_speed_centimetres_per_second) * (1000 - head_sea_permille + swell) / 1000;
            sailing.speed_centimetres_per_second = @intCast(speed);
            sailing.voyage_remaining_decimetres -|= speed;
            sailing.estimated_eta = port.now + sailing.voyage_remaining_decimetres / @max(1, speed) * tick_seconds;
            const drift: i64 = @as(i64, sailing.estimated_eta) - sailing.reported_eta;
            if (@abs(drift) >= eta_report_step_seconds) {
                sailing.reported_eta = sailing.estimated_eta;
                port.emit(.eta_changed, sailing.serial, sailing.minutesLate());
            }
            if (sailing.voyage_remaining_decimetres <= lane_length_decimetres) {
                sailing.motion = .underway;
                sailing.position_decimetres = lanePoint(sailing.lane, sailing.voyage_remaining_decimetres);
            }
        }

        fn lanePoint(lane: u8, distance_from_pilot: u32) [2]i32 {
            const direction = lane_directions[lane];
            const along: i64 = distance_from_pilot;
            return .{
                pilot_station_decimetres[0] + @as(i32, @intCast(@divTrunc(direction[0] * along, 1000))),
                pilot_station_decimetres[1] + @as(i32, @intCast(@divTrunc(direction[1] * along, 1000))),
            };
        }

        fn steam(port: *Self, steaming: *Vessel) void {
            switch (steaming.phase) {
                .announced, .requested, .accepted, .queued => {
                    const to_pilot = distance(steaming.position_decimetres, pilot_station_decimetres);
                    if (to_pilot > anchoring_distance_decimetres) {
                        _ = moveToward(steaming, pilot_station_decimetres, steaming.planned_speed_centimetres_per_second);
                    } else if (moveToward(steaming, anchorage_decimetres, steaming.planned_speed_centimetres_per_second / 2)) {
                        steaming.motion = .anchored;
                        steaming.speed_centimetres_per_second = 0;
                    }
                    port.reestimate(steaming);
                },
                .cleared => if (!steaming.pilot_aboard) {
                    if (moveToward(steaming, pilot_station_decimetres, steaming.planned_speed_centimetres_per_second)) steaming.motion = .waiting_for_pilot;
                    port.reestimate(steaming);
                } else if (moveToward(steaming, turning_basin_decimetres, channel_speed_centimetres_per_second)) {
                    steaming.phase = .berthing;
                    steaming.tugs_fast = steaming.tugs_requested;
                    steaming.berthing_distance_millimetres = berthing_distance_millimetres;
                    steaming.closing_speed_millimetres_per_second = 0;
                    port.emit(.tugs_fast, steaming.serial, steaming.tugs_fast);
                },
                .berthing => port.bringAlongside(steaming),
                .departing => {
                    if (steaming.pilot_aboard and moveToward(steaming, pilot_station_decimetres, channel_speed_centimetres_per_second)) {
                        steaming.pilot_aboard = false;
                        port.pilots_in_use -= 1;
                    }
                    if (!steaming.pilot_aboard) {
                        const exit = lanePoint(steaming.lane, lane_length_decimetres);
                        if (moveToward(steaming, exit, departure_speed_centimetres_per_second)) {
                            steaming.phase = .departed;
                            port.emit(.departed, steaming.serial, 0);
                        }
                    }
                },
                .working, .departed => {},
            }
        }

        fn reestimate(port: *Self, estimated: *Vessel) void {
            if (estimated.motion == .anchored) return;
            const remaining = distance(estimated.position_decimetres, pilot_station_decimetres);
            estimated.estimated_eta = port.now + remaining / @max(1, estimated.speed_centimetres_per_second) * tick_seconds;
        }

        /// Wind pushes a vessel onto the quay; its tugs hold it off.
        fn bringAlongside(port: *Self, berthing: *Vessel) void {
            const berth_index = berthing.berth.?;
            const target = berth_plans[berth_index].centre_decimetres;
            const wind: u64 = port.weather.gust;
            const push = @as(u64, berthing.length_metres) * wind * wind / 100;
            const hold = @as(u64, berthing.tugs_fast) * tug_hold;
            const distance_left = berthing.berthing_distance_millimetres;
            const wanted: u32 = @min(berthing.approach_speed_millimetres_per_second, distance_left / 2_000 + 50);
            if (push > hold) {
                berthing.closing_speed_millimetres_per_second += @intCast((push - hold) / 2_000);
            } else if (berthing.closing_speed_millimetres_per_second > wanted) {
                berthing.closing_speed_millimetres_per_second -= @min(30, berthing.closing_speed_millimetres_per_second - wanted);
            } else {
                berthing.closing_speed_millimetres_per_second += @min(30, wanted - berthing.closing_speed_millimetres_per_second);
            }
            const travelled = berthing.closing_speed_millimetres_per_second * tick_seconds;
            berthing.berthing_distance_millimetres -|= travelled;
            const covered: i64 = berthing_distance_millimetres - berthing.berthing_distance_millimetres;
            const along: i64 = @divTrunc(@as(i64, target[0] - turning_basin_decimetres[0]) * covered, berthing_distance_millimetres);
            berthing.position_decimetres = .{ turning_basin_decimetres[0] + @as(i32, @intCast(along)), target[1] + @as(i32, @intCast(berthing.berthing_distance_millimetres / 100)) };
            if (berthing.berthing_distance_millimetres > 0) return;

            const impact = berthing.closing_speed_millimetres_per_second;
            berthing.motion = .alongside;
            berthing.phase = .working;
            berthing.speed_centimetres_per_second = 0;
            berthing.position_decimetres = target;
            port.tugs_in_use -= berthing.tugs_fast;
            berthing.tugs_fast = 0;
            berthing.pilot_aboard = false;
            port.pilots_in_use -= 1;
            if (impact > contact_speed_limit_millimetres_per_second) {
                berthing.damaged = true;
                port.berths[berth_index].closed_until = port.now + 18 * 3600;
                port.recordIncident(.{ .at = port.now, .kind = .allision, .vessel = berthing.serial, .berth = berth_index, .impact_millimetres_per_second = impact, .wind = port.weather.gust });
                port.emit(.allision, berthing.serial, @intCast(impact));
            }
            port.emit(.alongside, berthing.serial, berth_index);
            if (port.rules.automatic_planning) berthing.released = berthing.moves;
        }

        fn workAlongside(port: *Self, working: *Vessel) void {
            if (working.phase != .working or working.discharged < working.moves or working.customs_holds > 0) return;
            if (working.unmooring_ticks == 0) {
                if (port.tugs_in_use == tug_count or port.pilots_in_use == pilot_count) return;
                working.unmooring_ticks = 18;
                port.tugs_in_use += 1;
                port.pilots_in_use += 1;
                working.pilot_aboard = true;
                port.emit(.discharge_complete, working.serial, 0);
                return;
            }
            working.unmooring_ticks -= 1;
            if (working.unmooring_ticks > 0) return;
            port.tugs_in_use -= 1;
            working.phase = .departing;
            working.motion = .underway;
            if (working.berth) |berth_index| {
                if (port.berths[berth_index].occupant == working.serial) port.berths[berth_index].occupant = 0;
            }
            port.emit(.departing, working.serial, 0);
        }

        fn releaseDeparted(port: *Self) void {
            for (port.vessels, &port.vessel_in_use) |candidate, *in_use| {
                if (in_use.* and candidate.phase == .departed) in_use.* = false;
            }
        }

        fn workingVesselAt(port: *Self, berth_index: u8) ?*Vessel {
            const serial = port.berths[berth_index].occupant;
            if (serial == 0) return null;
            const occupant = port.vesselBySerial(serial) orelse return null;
            return if (occupant.phase == .working and occupant.discharged < occupant.released) occupant else null;
        }

        fn cranesWorking(port: *Self) bool {
            return !port.crane_shift_paused and port.grid.breaker_open_until <= port.now;
        }

        fn workCargo(port: *Self) void {
            const crane_seconds: u16 = if (port.grid.cranes_throttled) crane_move_seconds * 2 else crane_move_seconds;
            var crane_served: [berth_count]bool = @splat(false);
            for (port.crane_berths, &port.crane_progress, &port.crane_moves, 0..) |berth_index, *progress, *moves, crane| {
                crane_served[berth_index] = true;
                if (!port.cranesWorking() or port.grid.craneShed(crane)) continue;
                const working = port.workingVesselAt(berth_index) orelse continue;
                progress.* += tick_seconds;
                if (progress.* < crane_seconds) continue;
                progress.* = 0;
                moves.* += 1;
                working.discharged += 1;
                port.yard[if (working.kind == .reefer) reefer_rows else yardBlockOfCrane(crane)].boxes += 1;
                port.report(.crane, @intCast(crane), @intCast(moves.*), @intCast(working.serial));
            }
            for (&port.ramp_progress, crane_served, 0..) |*progress, served, berth_index| {
                if (served) continue;
                const working = port.workingVesselAt(@intCast(berth_index)) orelse continue;
                progress.* += tick_seconds;
                if (progress.* < ramp_move_seconds) continue;
                progress.* = 0;
                working.discharged += 1;
            }
        }

        fn moveYard(port: *Self) void {
            const gate_open = port.rules.gateOpenAt(port.now % seconds_per_day);
            if (gate_open != port.gate_open) {
                port.gate_open = gate_open;
                port.emit(.gate_changed, 0, @intFromBool(gate_open));
            }
            if (gate_open) {
                for (&port.yard, &port.truck_progress) |*part, *progress| part.loadTruck(progress);
            }
            for (port.yard[0..yard_block_count], &port.train_progress) |*block, *progress| block.loadTrain(progress);
        }

        fn activeCranes(port: *Self) u32 {
            if (!port.cranesWorking()) return 0;
            var active: u32 = 0;
            for (port.crane_berths, 0..) |berth_index, crane| active += @intFromBool(!port.grid.craneShed(crane) and port.workingVesselAt(berth_index) != null);
            return active;
        }

        /// The working crane the controller sheds next: the last by index.
        fn lastActiveCrane(port: *Self) ?usize {
            if (!port.cranesWorking()) return null;
            var crane: usize = crane_count;
            while (crane > 0) {
                crane -= 1;
                if (!port.grid.craneShed(crane) and port.workingVesselAt(port.crane_berths[crane]) != null) return crane;
            }
            return null;
        }

        fn kilowattsPerCrane(port: *const Self) u32 {
            return if (port.grid.cranes_throttled) crane_kilowatts / 2 else crane_kilowatts;
        }

        fn gridLoad(port: *Self) u32 {
            var load: u32 = base_kilowatts + port.activeCranes() * crane_kilowatts * @as(u32, if (port.grid.cranes_throttled) 1 else 2) / 2;
            for (port.reefers) |stack| {
                if (stack.cooling) load += @as(u32, stack.units) * reefer_kilowatts_per_unit;
            }
            return load;
        }

        /// Reefers cycle around their set points; when they and the cranes
        /// draw more than the soft cap, the controller defers the coldest
        /// stack, then slows the cranes, and restores both as load falls.
        /// With the reefers first it defers none, and sheds cranes instead.
        fn balanceGrid(port: *Self) void {
            for (&port.reefers, 0..) |*stack, index| {
                const deferred = stack.deferred_until > port.now;
                const too_warm = stack.temperature_decidegrees > stack.set_point_decidegrees + port.rules.reefer_allowance_decidegrees;
                if (deferred and too_warm) stack.deferred_until = port.now;
                const was_cooling = stack.cooling;
                if (stack.deferred_until > port.now) {
                    stack.cooling = false;
                } else if (stack.temperature_decidegrees > stack.set_point_decidegrees + reefer_hysteresis_decidegrees) {
                    stack.cooling = true;
                } else if (stack.temperature_decidegrees < stack.set_point_decidegrees - reefer_hysteresis_decidegrees) {
                    stack.cooling = false;
                }
                stack.temperature_decidegrees += if (stack.cooling) -2 else 1;
                if (was_cooling != stack.cooling) port.report(.reefer, @intCast(index), stack.temperature_decidegrees, @intFromBool(stack.cooling));
            }

            var load = port.gridLoad();
            const cap = port.rules.grid_soft_cap_kilowatts;
            if (load > cap and !port.grid.reefers_first) {
                if (port.coldestCoolingStack()) |index| {
                    port.reefers[index].deferred_until = port.now + reefer_deferral_seconds;
                    port.reefers[index].cooling = false;
                    port.emit(.reefers_deferred, 0, @intCast(index));
                    load = port.gridLoad();
                }
            }
            if (load > cap and !port.grid.cranes_throttled and port.activeCranes() > 0) {
                port.grid.cranes_throttled = true;
                port.emit(.cranes_throttled, 0, @intCast(load));
                load = port.gridLoad();
            } else if (port.grid.cranes_throttled and port.grid.shed_cranes == 0 and load + crane_kilowatts * 2 < cap) {
                port.grid.cranes_throttled = false;
                port.emit(.cranes_restored, 0, @intCast(load));
            }
            if (port.grid.reefers_first) load = port.shedOrRestoreCrane(load, cap);
            if (load > port.rules.grid_rating_kilowatts and port.grid.breaker_open_until <= port.now) {
                port.grid.breaker_open_until = port.now + 300;
                port.recordIncident(.{ .at = port.now, .kind = .breaker_trip, .wind = port.weather.wind });
                port.emit(.breaker_tripped, 0, @intCast(load));
                load = port.gridLoad();
            }
            if (port.grid.load_kilowatts > cap and load <= cap) port.emit(.reefers_restored, 0, @intCast(load));
            port.grid.load_kilowatts = load;
        }

        /// Sheds one more working crane while the load is over the cap, or
        /// puts the first shed one back once another crane fits under it;
        /// the grid's load after.
        fn shedOrRestoreCrane(port: *Self, load: u32, cap: u32) u32 {
            if (load > cap) {
                const crane = port.lastActiveCrane() orelse return load;
                port.grid.shed_cranes |= craneBit(crane);
            } else {
                if (port.grid.shed_cranes == 0 or load + port.kilowattsPerCrane() >= cap) return load;
                port.grid.shed_cranes &= ~craneBit(@ctz(port.grid.shed_cranes));
            }
            port.emit(.cranes_shed, 0, port.grid.shedCraneCount());
            return port.gridLoad();
        }

        fn coldestCoolingStack(port: *const Self) ?usize {
            var coldest: ?usize = null;
            for (port.reefers, 0..) |stack, index| {
                if (!stack.cooling) continue;
                const margin = stack.temperature_decidegrees - stack.set_point_decidegrees;
                if (coldest) |chosen| {
                    if (margin < port.reefers[chosen].temperature_decidegrees - port.reefers[chosen].set_point_decidegrees) coldest = index;
                } else coldest = index;
            }
            return coldest;
        }

        fn reportReadings(port: *Self) void {
            for (port.vessels, port.vessel_in_use) |reporting, in_use| {
                if (!in_use or reporting.motion == .at_sea) continue;
                const every: u32 = if (reporting.motion == .underway or reporting.phase == .berthing) 3 else 18;
                if ((port.tick + reporting.serial) % every == 0) port.report(.ais, reporting.serial, reporting.position_decimetres[0], reporting.position_decimetres[1]);
            }
            const stormy = port.weather.gust > port.scenario.base_wind + 60;
            if (stormy or port.tick % 6 == 0) port.report(.weather, 0, port.weather.wind, port.weather.gust);
            if (port.tick % 6 == 3) port.report(.tide, 0, port.tideMillimetres(), @intFromBool(port.scenario.tide.isRising(port.now)));
            if (port.tick % 3 == 0) port.report(.grid, 0, @intCast(port.grid.load_kilowatts), @intCast(port.rules.grid_soft_cap_kilowatts));
            if (port.tick % 30 == 0) {
                const random = port.randomness();
                const commodity = random.uintLessThan(u8, port.prices_cents.len);
                const step_cents: i32 = @divTrunc(port.prices_cents[commodity], 400);
                port.prices_cents[commodity] += random.intRangeAtMost(i32, -step_cents, step_cents);
                port.report(.market, @intCast(commodity), port.prices_cents[commodity], 0);
            }
        }
    };
}

/// Moves `moving` toward `target` by one tick at `speed`; true once it is there.
fn moveToward(moving: *Vessel, target: [2]i32, speed: u16) bool {
    const step_decimetres: i64 = speed;
    const dx: i64 = target[0] - moving.position_decimetres[0];
    const dy: i64 = target[1] - moving.position_decimetres[1];
    const length: i64 = @intCast(integerSquareRoot(@intCast(dx * dx + dy * dy)));
    moving.speed_centimetres_per_second = speed;
    if (length <= step_decimetres) {
        moving.position_decimetres = target;
        return true;
    }
    moving.heading = .{ @intCast(@divTrunc(dx * 1000, length)), @intCast(@divTrunc(dy * 1000, length)) };
    moving.position_decimetres[0] += @intCast(@divTrunc(dx * step_decimetres, length));
    moving.position_decimetres[1] += @intCast(@divTrunc(dy * step_decimetres, length));
    return false;
}

fn distance(from: [2]i32, to: [2]i32) u32 {
    const dx: i64 = to[0] - from[0];
    const dy: i64 = to[1] - from[1];
    return @intCast(integerSquareRoot(@intCast(dx * dx + dy * dy)));
}

fn integerSquareRoot(value: u64) u64 {
    if (value < 2) return value;
    var estimate: u64 = value;
    var next = (estimate + 1) / 2;
    while (next < estimate) {
        estimate = next;
        next = (estimate + value / estimate) / 2;
    }
    return estimate;
}

const port = @import("port.zig");

const hour = 3600;

fn at(hours: u32, minutes: u32) u32 {
    return hours * hour + minutes * 60;
}

/// A spring tide's morning: four vessels alongside or on their way, the
/// captain portal's Aster Meridian due at the afternoon's high water, and
/// a front from 11:00.
pub const spring_tides: port.Scenario = .{
    .name = "Spring tides",
    .seed = 0x5A17_3E2E,
    .starts_at = at(5, 40),
    .tide = .{ .amplitude_millimetres = 2000, .high_water_at = at(14, 10) },
    .fronts = &.{.{ .starts_at = at(11, 0), .rises_seconds = hour, .holds_seconds = 2 * hour, .eases_seconds = 2 * hour, .peak_wind_deciknots = 100, .gusts_deciknots = 40, .waves_centimetres = 80 }},
    .arrivals_per_day = 10,
    .fleet = &.{
        .{ .name = .{ .first = 2, .second = 2 }, .kind = .bulk, .length_metres = 229, .draft_decimetres = 139, .moves = 600, .phase = .working, .berth = 3, .discharged_permille = 620 },
        .{ .name = .{ .first = 8, .second = 9 }, .kind = .container, .length_metres = 240, .draft_decimetres = 120, .moves = 900, .phase = .working, .berth = 0, .discharged_permille = 200 },
        .{ .name = .{ .first = 5, .second = 5 }, .kind = .ro_ro, .length_metres = 180, .draft_decimetres = 82, .moves = 300, .phase = .working, .berth = 4, .discharged_permille = 300 },
        .{ .name = .{ .first = 3, .second = 3 }, .kind = .container, .length_metres = 260, .draft_decimetres = 118, .moves = 800, .phase = .queued, .berth = 2, .at_pilot_station = true },
        .{ .name = .{ .first = 0, .second = 0 }, .kind = .container, .length_metres = 294, .draft_decimetres = 128, .moves = 1100, .master_files_request = true, .phase = .announced, .arrives_in_seconds = at(8, 40), .lane = 0 },
        .{ .name = .{ .first = 1, .second = 1 }, .kind = .bulk, .length_metres = 229, .draft_decimetres = 139, .moves = 650, .phase = .accepted, .arrives_in_seconds = at(9, 25), .lane = 1 },
        .{ .name = .{ .first = 4, .second = 4 }, .kind = .reefer, .length_metres = 180, .draft_decimetres = 92, .moves = 320, .reefer_units = 300, .phase = .announced, .arrives_in_seconds = 2 * 24 * hour, .lane = 2 },
    },
};

pub const night_gale_kestrel_ore_serial = 1;

/// The night of the allision at berth 4, as recorded: Kestrel Ore cleared
/// with two tugs at 02:41 in a rising gale, and one of them cast off at
/// 03:08, under the rules of the time, which let a vessel under 250 m
/// berth with one.
pub const night_gale: port.Scenario = .{
    .name = "Night gale",
    .seed = 0x0312_B4B4,
    .starts_at = at(2, 40),
    .tide = .{ .amplitude_millimetres = 2000, .high_water_at = at(3, 0) },
    .base_wind_deciknots = 140,
    .base_direction_degrees = 300,
    .base_waves_centimetres = 120,
    .fronts = &.{.{ .starts_at = at(1, 30), .rises_seconds = hour, .holds_seconds = 2 * hour, .eases_seconds = hour, .peak_wind_deciknots = 140, .gusts_deciknots = 40, .waves_centimetres = 150, .direction_degrees = 310 }},
    .arrivals_per_day = 4,
    .fleet = &.{
        .{ .name = .{ .first = 2, .second = 2 }, .kind = .bulk, .length_metres = 229, .draft_decimetres = 139, .moves = 650, .phase = .queued, .berth = 3, .at_pilot_station = true },
        .{ .name = .{ .first = 9, .second = 7 }, .kind = .container, .length_metres = 220, .draft_decimetres = 110, .moves = 700, .phase = .working, .berth = 1, .discharged_permille = 450 },
    },
    .script = &.{
        .{ .at = at(2, 41), .command = .{ .clear_to_approach = .{ .vessel = night_gale_kestrel_ore_serial, .tugs = 2 } } },
        .{ .at = at(3, 8), .command = .{ .release_tug = .{ .vessel = night_gale_kestrel_ore_serial } } },
    },
    .rules = .{ .large_vessel_metres = 250, .automatic_planning = false },
};

/// The height of the season: forty arrivals a day and a tight grid.
pub const peak_season: port.Scenario = .{
    .name = "Peak season",
    .seed = 0x9EA5_0040,
    .starts_at = at(8, 0),
    .tide = .{ .high_water_at = at(10, 30) },
    .arrivals_per_day = 40,
    .fleet = &.{
        .{ .name = .{ .first = 11, .second = 10 }, .kind = .container, .length_metres = 280, .draft_decimetres = 125, .moves = 1200, .phase = .working, .berth = 1, .discharged_permille = 100 },
        .{ .name = .{ .first = 12, .second = 6 }, .kind = .container, .length_metres = 250, .draft_decimetres = 118, .moves = 1000, .phase = .working, .berth = 2, .discharged_permille = 50 },
    },
    .rules = .{ .grid_soft_cap_kilowatts = 4_000 },
};

/// A calm Sunday: three arrivals, light air, the gate shut.
pub const quiet_sunday: port.Scenario = .{
    .name = "Quiet Sunday",
    .seed = 0x5_0DA7,
    .starts_at = at(7, 0),
    .tide = .{ .amplitude_millimetres = 1200, .high_water_at = at(9, 15) },
    .base_wind_deciknots = 50,
    .base_waves_centimetres = 20,
    .arrivals_per_day = 3,
    .fleet = &.{
        .{ .name = .{ .first = 13, .second = 4 }, .kind = .reefer, .length_metres = 160, .draft_decimetres = 88, .moves = 240, .reefer_units = 200, .phase = .working, .berth = 4, .discharged_permille = 700 },
    },
};

pub const all = [_]*const port.Scenario{ &spring_tides, &night_gale, &peak_season, &quiet_sunday };

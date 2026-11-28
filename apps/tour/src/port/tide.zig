const std = @import("std");

/// A fraction of a turn: a whole turn is this many.
pub const turn: u32 = 1 << 16;
/// What `sine` returns at a quarter turn.
pub const sine_scale: i64 = 1 << 20;

const table_steps = 256;

const sine_table: [table_steps + 1]i64 = table: {
    @setEvalBranchQuota(10_000);
    var table: [table_steps + 1]i64 = undefined;
    for (&table, 0..) |*entry, index| {
        const angle = @as(f64, @floatFromInt(index)) / table_steps * 2 * std.math.pi;
        entry.* = @intFromFloat(@round(@sin(angle) * @as(f64, @floatFromInt(sine_scale))));
    }
    break :table table;
};

/// The sine of `phase` turns in `turn`ths, times `sine_scale`, the same on
/// every target and in every optimize mode.
pub fn sine(phase: u32) i64 {
    const wrapped = phase % turn;
    const index = wrapped >> 8;
    const fraction: i64 = wrapped & 0xff;
    const from = sine_table[index];
    const to = sine_table[index + 1];
    return from + @divTrunc((to - from) * fraction, 256);
}

/// A semidiurnal tide: two high waters a day, 12 h 25 min apart.
pub const Tide = struct {
    mean_millimetres: i32 = 2600,
    amplitude_millimetres: i32 = 1600,
    period_seconds: u32 = 44_712,
    /// The first high water, in seconds of the scenario's first day.
    high_water_at: u32 = 0,

    pub fn heightAt(tide: Tide, seconds: u32) i32 {
        const swing = @divTrunc(@as(i64, tide.amplitude_millimetres) * sine(tide.phaseAt(seconds)), sine_scale);
        return tide.mean_millimetres + @as(i32, @intCast(swing));
    }

    /// Rising water is the flood, falling the ebb.
    pub fn isRising(tide: Tide, seconds: u32) bool {
        const phase = tide.phaseAt(seconds);
        return phase >= 3 * turn / 4 or phase < turn / 4;
    }

    pub fn nextHighWater(tide: Tide, from: u32) u32 {
        if (from <= tide.high_water_at) return tide.high_water_at;
        const cycles = std.math.divCeil(u32, from - tide.high_water_at, tide.period_seconds) catch unreachable;
        return tide.high_water_at + cycles * tide.period_seconds;
    }

    fn phaseAt(tide: Tide, seconds: u32) u32 {
        const since_high_water = (@as(u64, seconds) + tide.period_seconds - tide.high_water_at % tide.period_seconds) % tide.period_seconds;
        return @intCast((turn / 4 + since_high_water * turn / tide.period_seconds) % turn);
    }
};

const std = @import("std");
const zui = @import("zui");
const zui_async = @import("zui_async");

/// The newest readings, oldest first: plain data, copied into the UI's frame.
pub const Readings = struct {
    values: [60]f32 = @splat(0),

    fn push(readings: *Readings, value: f32) void {
        std.mem.copyForwards(f32, readings.values[0 .. readings.values.len - 1], readings.values[1..]);
        readings.values[readings.values.len - 1] = value;
    }

    pub fn newest(readings: *const Readings) f32 {
        return readings.values[readings.values.len - 1];
    }
};

/// Only the newest value counts, so a slow frame skips what it missed. Use
/// `zui_async.Stream` where every item does, as in a log.
pub const Source = zui_async.Latest(Readings);

pub const Work = struct {
    state: enum { waiting, running, unavailable } = .waiting,

    pub fn start(work: *Work, source: *Source, group: *std.Io.Group, io: std.Io, waker: zui.Waker) void {
        if (work.state != .waiting) return;
        work.state = if (group.concurrent(io, produce, .{ source, io, waker })) .running else |_| .unavailable;
    }
};

/// Off the UI thread until the app closes: read the sensor or socket here.
fn produce(source: *Source, io: std.Io, waker: zui.Waker) std.Io.Cancelable!void {
    var readings: Readings = .{};
    var tick: f32 = 0;
    while (true) : (tick += 1) {
        readings.push(50 + 20 * @sin(tick / 5));
        waker.wakeIf(source.publish(readings));
        try io.sleep(.fromMilliseconds(500), .awake);
    }
}

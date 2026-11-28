const std = @import("std");
const zui_profile = @import("zui_profile");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var trace: std.Io.Writer.Allocating = .init(init.gpa);
    defer trace.deinit();
    try zui_profile.init(init.gpa, io, .{ .writer = &trace.writer }, .{ .name = "zone-cost" });
    defer zui_profile.deinit();
    // The rate is calibrated from init to now, so a longer wait reads it closer.
    try io.sleep(.fromMilliseconds(200), .awake);
    const cost = zui_profile.ownCost();

    var stdout_buffer: [512]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout_writer.interface;
    try out.print("clock: {s}, {d:.4} ticks per ns\n", .{ @tagName(cost.clock_source), cost.ticks_per_nanosecond });
    try out.print("a zone, its begin and end recorded: {d:.1} ticks, {d:.2} ns\n", .{ cost.ticks_per_zone, cost.nanosecondsPerZone() });
    try out.flush();
}

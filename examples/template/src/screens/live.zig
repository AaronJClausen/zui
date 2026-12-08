const std = @import("std");
const Harness = @import("../harness.zig").Harness;
const Kit = @import("../kit.zig").Kit;
const Readings = @import("../work/live.zig").Readings;
const Ui = @import("../ui.zig").Ui;

/// A value that changes by itself, which draws a frame only when it does.
pub const Screen = struct {
    pub const title = "Live";

    pub fn declare(_: *Screen, ui: *Ui, kit: Kit) void {
        const page = kit.page(ui, .of("live"), title);
        defer page.end(ui);
        if (kit.work.live.state == .unavailable) {
            _ = kit.widgets.banner(ui, .of("live.unavailable"), .{ .tone = .warning, .title = "No readings", .message = "This system cannot run them in the background." });
            return;
        }
        const readings = ui.source(.live).getPtr() orelse {
            kit.widgets.skeleton(ui, .of("live.waiting"), .{ .shape = .{ .lines = 2 } });
            return;
        };
        _ = kit.widgets.card(ui, .of("live.card"), .{});
        defer ui.close();
        kit.widgets.readout(ui, .of("live.newest"), .{ .widest = "999.9", .unit = "kW", .label = "Power" }, "{d:.1}", .{readings.newest()});
        kit.views().sparkline(ui, .of("live.history"), &readings.values, .{ .label = "Power, the last 30 seconds", .height = 96 });
    }
};

test "a reading that arrives is shown" {
    var harness: Harness = undefined;
    try harness.init(.live);
    defer harness.deinit();

    try std.testing.expect(!harness.shows("42.0"));
    const readings: Readings = .{ .values = @splat(42) };
    try harness.deliver(.{ .live = readings });
    try harness.settle();
    try std.testing.expect(harness.shows("42.0"));
}

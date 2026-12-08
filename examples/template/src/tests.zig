const std = @import("std");
const zui_design = @import("zui_design");
const App = @import("app.zig").App;
const Harness = @import("harness.zig").Harness;

const testing = std.testing;

fn expectGoodInEveryView(shown: Harness.Shown) !void {
    var harness: Harness = undefined;
    try harness.initShowing(testing.allocator, testing.io, shown);
    defer harness.deinit();
    for (Harness.views) |view| {
        errdefer std.debug.print("in the {s} view of {any}\n", .{ view.name, shown });
        try harness.look(view);
        try testing.expectEqual(null, harness.last_frame.sweep());
        try testing.expectEqual(0, harness.last_frame.diagnostics.missing_icons);
        var room: [16]zui_design.Finding = undefined;
        const findings = harness.audit(&room);
        for (findings.slice()) |finding| {
            const rect = if (finding.element) |element| harness.last_frame.inspect(@intCast(element)).rect else null;
            std.debug.print("{t} at {any}: {any}\n", .{ finding.check(), rect, finding.measured });
        }
        try testing.expect(findings.isEmpty());
    }
}

test "every screen is legible, fits, can be hit and goes idle in every view" {
    for (std.enums.values(App.ScreenName)) |screen| try expectGoodInEveryView(.{ .screen = screen });
}

test "every component is legible, fits, can be hit and goes idle in every view" {
    try expectGoodInEveryView(.components);
}

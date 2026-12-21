const std = @import("std");
const zui_design = @import("zui_design");
const zui_draw = @import("zui_draw");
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

test "a view passes when compared with its own look, and fails a changed one, naming the area changed" {
    var harness: Harness = undefined;
    try harness.init(.settings);
    defer harness.deinit();
    const view = Harness.views[0];
    const areas = [_]Harness.ReferenceArea{
        .{ .name = "page", .id = .of("settings") },
        .{ .name = "appearance", .id = .of("settings.appearance") },
    };
    var own_look: std.Io.Writer.Allocating = .init(testing.allocator);
    defer own_look.deinit();
    try harness.writeLook(view, &own_look.writer);
    try harness.expectLooksLike(view, own_look.written(), &areas, "settings-wide-itself", 0);

    const changed = try zui_draw.png.read(testing.allocator, own_look.written());
    defer changed.deinit(testing.allocator);
    const appearance = harness.last_frame.rectOf(.of("settings.appearance")).?;
    const left: usize = @intFromFloat(appearance.x);
    const top: usize = @intFromFloat(appearance.y);
    for (top..top + 24) |y| for (left..left + 24) |x| {
        const texel = &changed.texels[y * view.size[0] + x];
        texel.* = .{ 255 - texel[0], 255 - texel[1], 255 - texel[2], 255 };
    };
    var changed_look: std.Io.Writer.Allocating = .init(testing.allocator);
    defer changed_look.deinit();
    try zui_draw.png.write(testing.allocator, &changed_look.writer, changed.pixels());

    const comparison = try harness.compareWithReference(view, changed_look.written(), &areas, "settings-wide-changed");
    try testing.expectEqualStrings("appearance", comparison.worstBeyond(0).?.name);
    try testing.expect(comparison.worstBeyond(0).?.largest > 100);
}

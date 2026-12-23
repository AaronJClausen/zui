const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

const kit = tests.KitFor(tests.renderers[0]);

/// At every scale together; lower a count when its screen has fewer.
const recorded: std.EnumArray(tour.Screen, zui_testing.MisplacementCounts) = .initDefault(.{}, .{
    .cargo_flow = .{ .inset = 43, .centering = 7, .floating_centering = 2, .gap = 3, .ink = 3 },
    .clickable_chaos = .{ .inset = 11, .centering = 7, .floating_centering = 2, .gap = 3, .edge = 1, .ink = 6 },
    .dashboard = .{ .inset = 12, .centering = 12, .floating_centering = 2, .gap = 32, .ink = 4 },
    .handbook = .{ .inset = 11, .centering = 7, .floating_centering = 2, .ink = 2 },
    .harbour_map = .{ .inset = 17, .centering = 10, .floating_centering = 2, .gap = 10, .ink = 12 },
    .incidents = .{ .inset = 11, .centering = 13, .floating_centering = 2, .gap = 5, .ink = 4 },
    .inspections = .{ .inset = 12, .centering = 58, .floating_centering = 2, .gap = 2, .edge = 1, .ink = 3 },
    .manifests = .{ .inset = 11, .centering = 7, .floating_centering = 2, .ink = 2 },
    .request_berth = .{ .inset = 11, .centering = 13, .floating_centering = 2, .gap = 1, .ink = 8 },
    .schedule = .{ .inset = 14, .centering = 9, .floating_centering = 2, .gap = 2, .ink = 2 },
    .settings = .{ .inset = 11, .centering = 8, .floating_centering = 2, .gap = 1, .ink = 5 },
    .telemetry = .{ .inset = 12, .centering = 22, .floating_centering = 2, .gap = 1, .ink = 2 },
    .vessels = .{ .inset = 11, .centering = 7, .floating_centering = 2, .ink = 5 },
    .voyage_plan = .{ .inset = 11, .centering = 13, .floating_centering = 2, .gap = 7, .ink = 5 },
});

test "a label's ink reaches from its capitals' top to its baseline, and a sign's or an icon's is its own" {
    var text: kit.Text = .{};
    try text.init();
    const ink: zui_testing.GlyphInk(zui_glyphs) = .{ .fonts = text.glyphFonts() };
    const Line = struct {
        content: []const u8,
        style: struct { font: u16, size: f32 = 16, letter_spacing: f32 = 0 },
    };
    const bounds: zui.Rect = .{ .x = 10, .y = 10, .width = 60, .height = 20 };
    const inkOf = struct {
        fn of(finder: @TypeOf(ink), content: []const u8, font: u16) ?zui_testing.Ink {
            return finder.inkOf(bounds, Line{ .content = content, .style = .{ .font = font } }, .{ 1.25, 1.25 });
        }
    }.of;
    const capital = inkOf(ink, "H", text.fonts.body).?.edges;
    const descending = inkOf(ink, "Haggle", text.fonts.body).?.edges;
    try testing.expectEqual(capital[1], descending[1]);
    try testing.expectEqual(capital[0][0], descending[0][0]);
    try testing.expect(descending[0][1] > capital[0][1]);
    const minus = inkOf(ink, "-", text.fonts.body).?.edges;
    try testing.expect(minus[1][0] > capital[1][0] and minus[1][1] < capital[1][1]);
    try testing.expectEqual(null, inkOf(ink, " ", text.fonts.body));
}

fn countOn(screen: tour.Screen, printed: std.EnumSet(zui_testing.MisplacementKind)) !zui_testing.MisplacementCounts {
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    const ink: zui_testing.GlyphInk(zui_glyphs) = .{ .fonts = harness.text.glyphFonts() };
    var counts: zui_testing.MisplacementCounts = .{};
    for (zui_testing.reference_scales) |scale| {
        harness.scale = scale;
        const settled = harness.settledFrame(screen, tests.default_window);
        defer harness.ui.release(settled);
        try testing.expect(settled.diagnostics.ok());
        const found = try zui_testing.findMisplacements(testing.allocator, settled, settled.semantics(), ink);
        defer testing.allocator.free(found);
        zui_testing.countMisplacements(&counts, found);
        for (found) |misplacement| {
            if (printed.contains(misplacement.kind)) std.debug.print("{t} at {d}: {f}\n", .{ screen, scale, misplacement });
        }
    }
    return counts;
}

fn expectNoMoreMisplacedThanRecorded(_: void, index: usize) !void {
    const screen = kit.offered_screens[index];
    const counts = try countOn(screen, .initEmpty());
    const risen = zui_testing.risenMisplacements(counts, recorded.get(screen));
    if (risen.count() == 0) return;
    _ = try countOn(screen, risen);
    std.debug.print("{t} counts {any}, recorded {any}\n", .{ screen, counts, recorded.get(screen) });
    return error.MoreMisplaced;
}

test "no screen draws more parts designed equal a device pixel apart than recorded, at scales 1 to 2" {
    try zui_testing.expectEach(testing.io, kit.offered_screens.len, {}, expectNoMoreMisplacedThanRecorded);
}

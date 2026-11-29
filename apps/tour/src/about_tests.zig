const std = @import("std");
const zui = @import("zui");
const zui_design = @import("zui_design");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;
const window = tests.default_window;
const transforms = tests.FakeRenderer(true, .pixel_grid);
const no_transforms = tests.FakeRenderer(false, .pixel_grid);

fn clickTheWave(harness: anytype, times: usize) !void {
    for (0..times) |_| try harness.click(tour.about_wave_id);
}

test "About zui opens from the account menu, the command palette and Settings › About, and shows the paragraph and the frame" {
    const kit = tests.KitFor(transforms);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.dashboard, window));
    const panel_id = tour.about_dialog_id.child("panel");

    harness.tour.openAbout();
    const shown = harness.frame(window);
    try testing.expect(shown.rectOf(panel_id) != null);
    try testing.expect(tests.textOf(shown, "Declare") and tests.textOf(shown, "Lay out") and tests.textOf(shown, "Draw") and tests.textOf(shown, "Sleep"));
    try testing.expect(shown.diagnostics.ok());
    harness.ui.release(shown);
    harness.pressKey(.escape);
    try testing.expect(!harness.tour.about_open);

    harness.pressChord(.k, .{ .control = true });
    harness.ui.release(harness.frameWith(window, &.{.{ .text = "About zui" }}));
    harness.pressKey(.enter);
    harness.ui.release(harness.frame(window));
    try testing.expect(harness.tour.about_open);
    try testing.expect(harness.ui.focused(.of("about.close")));
    harness.pressKey(.escape);
    try testing.expect(!harness.tour.about_open);

    harness.tour.openSettings(.about);
    for (0..30) |_| harness.ui.release(harness.frame(window));
    try harness.click(.of("settings.about.zui"));
    try testing.expect(harness.tour.about_open);
}

test "three clicks on About zui's wave show Sea state 9, and Escape goes back to the page it came from" {
    const kit = tests.KitFor(transforms);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.manifests, window));
    harness.tour.openAbout();
    harness.ui.release(harness.frame(window));
    try clickTheWave(&harness, tour.wave_clicks_to_make_waves - 1);
    try testing.expectEqual(tour.Screen.manifests, harness.tour.current);
    try clickTheWave(&harness, 1);
    try testing.expectEqual(tour.Screen.clickable_chaos, harness.tour.current);
    try testing.expect(!harness.tour.about_open);
    const sea = harness.frame(window);
    try testing.expect(tests.textOf(sea, "Sea state 9"));
    try testing.expect(sea.diagnostics.ok());
    harness.ui.release(sea);

    harness.pressKey(.escape);
    try testing.expectEqual(tour.Screen.manifests, harness.tour.current);
}

test "make waves typed in the command palette shows Sea state 9, which no rail and no list of pages offers" {
    const kit = tests.KitFor(transforms);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.schedule, window));
    harness.pressChord(.k, .{ .control = true });
    harness.ui.release(harness.frameWith(window, &.{.{ .text = "Sea state" }}));
    const searched = harness.frame(window);
    try testing.expect(!tests.textOf(searched, "Sea state 9"));
    harness.ui.release(searched);
    for (0.."Sea state".len) |_| harness.pressKey(.backspace);
    harness.ui.release(harness.frameWith(window, &.{.{ .text = tour.make_waves_query }}));
    harness.pressKey(.enter);
    try testing.expectEqual(tour.Screen.clickable_chaos, harness.tour.current);
    harness.pressChord(.page_down, .{ .control = true });
    try testing.expect(harness.tour.current != .clickable_chaos);
}

test "where the renderer draws no transforms, the wave does nothing and make waves finds nothing" {
    const kit = tests.KitFor(no_transforms);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.dashboard, window));
    harness.tour.openAbout();
    harness.ui.release(harness.frame(window));
    try clickTheWave(&harness, tour.wave_clicks_to_make_waves);
    try testing.expectEqual(tour.Screen.dashboard, harness.tour.current);
    try testing.expect(harness.tour.about_open);
    harness.pressKey(.escape);

    harness.pressChord(.k, .{ .control = true });
    harness.ui.release(harness.frameWith(window, &.{.{ .text = tour.make_waves_query }}));
    harness.pressKey(.enter);
    try testing.expectEqual(tour.Screen.dashboard, harness.tour.current);
}

test "F1 opens the Handbook, and its For developers pad logs a tap and a drag" {
    const kit = tests.KitFor(transforms);
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.ui.release(harness.settledFrame(.vessels, window));
    harness.ui.release(harness.frameWith(window, &.{ .{ .key_down = .{ .key = .f1, .at = .zero } }, .{ .key_up = .{ .key = .f1, .at = .zero } } }));
    harness.ui.release(harness.frame(window));
    try testing.expectEqual(tour.Screen.handbook, harness.tour.current);

    harness.tour.screens.handbook.section = .for_developers;
    harness.ui.release(harness.frame(window));
    try harness.click(tour.handbook.gesture_pad_id);
    const past_the_double_tap_window = 40;
    for (0..past_the_double_tap_window) |_| harness.ui.release(harness.frame(window));
    const placed = harness.frame(window);
    const pad = placed.rectOf(tour.handbook.gesture_pad_id).?;
    harness.ui.release(placed);
    const at = struct {
        fn pointer(h: anytype, position: [2]f32) zui.Pointer {
            return .{ .id = .mouse, .kind = .mouse, .position = position, .at = .fromNanoseconds(h.frame_number * std.time.ns_per_s / 60) };
        }
    };
    const from: [2]f32 = .{ pad.x + 40, pad.y + pad.height / 2 };
    harness.ui.release(harness.frameWith(window, &.{ .{ .pointer_move = .{ .pointer = at.pointer(&harness, from) } }, .{ .pointer_down = .{ .pointer = at.pointer(&harness, from) } } }));
    for (1..6) |step| {
        const to: [2]f32 = .{ from[0] + @as(f32, @floatFromInt(step)) * 20, from[1] };
        harness.ui.release(harness.frameWith(window, &.{.{ .pointer_move = .{ .pointer = at.pointer(&harness, to) } }}));
    }
    harness.ui.release(harness.frameWith(window, &.{.{ .pointer_up = .{ .pointer = at.pointer(&harness, .{ from[0] + 100, from[1] }) } }}));
    const logged = harness.frame(window);
    defer harness.ui.release(logged);
    try testing.expect(tests.textOf(logged, "tap"));
    var dragged = false;
    for (logged.commands()) |command| {
        if (command.payload == .text and std.mem.startsWith(u8, command.payload.text.content, "drag by ")) dragged = true;
    }
    try testing.expect(dragged);
}

test "the Handbook's every section and About zui audit clean in light and dark, in pixels and in cells" {
    inline for (tests.renderers) |Renderer| {
        const kit = tests.KitFor(Renderer);
        var harness: tests.Harness(kit) = .{};
        try harness.init();
        defer harness.deinit();
        const room = try testing.allocator.alloc(zui_design.Finding, 256);
        defer testing.allocator.free(room);
        var finding_count: usize = 0;
        for ([_]zui.Environment.Theme{ .light, .dark }) |theme| {
            for (std.enums.values(tour.handbook.Section)) |section| {
                harness.tour.screens.handbook.section = section;
                const audited = harness.frameToAudit(.handbook, theme);
                defer harness.ui.release(audited);
                try testing.expect(audited.diagnostics.ok());
                const tokens = &harness.tour.appearance.tokens;
                const findings = zui_design.audit(audited, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
                for (findings.slice()) |finding| tests.printFinding(theme, .handbook, finding);
                finding_count += findings.slice().len + findings.dropped;
            }
            harness.tour.openAbout();
            const about = harness.frameToAudit(.handbook, theme);
            defer harness.ui.release(about);
            try testing.expect(about.rectOf(tour.about_dialog_id.child("panel")) != null);
            const tokens = &harness.tour.appearance.tokens;
            const findings = zui_design.audit(about, .{ .page_background = tokens.colors.get(.idle).get(.background), .focus_ring_color = tokens.colors.get(.focused).get(.focus) }, room);
            for (findings.slice()) |finding| tests.printFinding(theme, .handbook, finding);
            finding_count += findings.slice().len + findings.dropped;
            harness.tour.about_open = false;
        }
        try testing.expectEqual(0, finding_count);
    }
}

const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const tour = @import("zui_tour");
const tests = @import("tests.zig");

const testing = std.testing;

const kit = tests.KitFor(tests.renderers[0]);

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

/// A settled frame, and the same frame with its lengths as they are before
/// rounding. A list may declare a row more in one of them, or a line wrap in
/// one of them, where it only just fits; a window some units larger is tried
/// then, and the last is judged though a line wraps in one alone.
fn settledFrames(harness: *tests.Harness(kit), screen: tour.Screen) ![2]*const kit.Ui.Frame {
    const scale = harness.scale;
    const tried_larger = [_]f32{ 0, 5, 11, 17 };
    for (tried_larger, 1..) |larger, attempt| {
        const window: [2]f32 = .{ tests.default_window[0] + larger, tests.default_window[1] + larger };
        harness.scale = scale;
        harness.ui.release(harness.settledFrame(screen, window));
        try harness.awaitDecodes(window);
        const settled = harness.settledFrame(screen, window);
        harness.scale = scale * 1024;
        harness.frame_number -= 1;
        const unrounded = harness.frame(window);
        const is_last = attempt == tried_larger.len;
        const has_same_elements = settled.elementCount() == unrounded.elementCount();
        if (has_same_elements and (is_last or areLaidOutAlike(settled, unrounded, scale))) return .{ settled, unrounded };
        harness.ui.release(settled);
        harness.ui.release(unrounded);
    }
    return error.FramesDiffer;
}

/// Whether rounding alone tells the frames apart, each element between a
/// parent and its child moving the child by up to half a device pixel, and
/// those that share its line by some more. What a view scrolls is not compared
/// with the view: held at its end, it moves by the rounding of all its rows.
fn areLaidOutAlike(settled: *const kit.Ui.Frame, unrounded: *const kit.Ui.Frame, scale: f32) bool {
    for (1..settled.elementCount()) |element| {
        const parent = settled.parent[element];
        if (settled.flags[parent].scrolls(.x) or settled.flags[parent].scrolls(.y)) continue;
        const rounded_between: f32 = @floatFromInt(element - parent);
        for (settled.position[element], settled.position[parent], unrounded.position[element], unrounded.position[parent]) |drawn, drawn_parent, placed, placed_parent| {
            if (@abs((drawn - drawn_parent) - (placed - placed_parent)) * scale > 12 + rounded_between / 2) return false;
        }
    }
    return true;
}

const Setting = struct {
    spacing: zui.design.Spacing = .comfortable,
    text_size: zui.design.TextSize = .regular,
    text_scale: f32 = 1,
    direction: zui.ReadingDirection = .left_to_right,
};

/// Every spacing with every text size, the system's text scales among them,
/// in both directions.
const every_setting = settings: {
    const spacings = std.enums.values(zui.design.Spacing);
    const directions = std.enums.values(zui.ReadingDirection);
    const text_sizes = std.enums.values(zui.design.TextSize);
    const text_scales = [_]f32{ 1.5, 2 };
    const sizes_of_text = text_sizes.len + text_scales.len;
    var settings: [spacings.len * sizes_of_text * directions.len]Setting = undefined;
    for (&settings, 0..) |*setting, index| {
        const size = index / spacings.len % sizes_of_text;
        setting.* = .{ .spacing = spacings[index % spacings.len], .direction = directions[index / spacings.len / sizes_of_text] };
        if (size < text_sizes.len) setting.text_size = text_sizes[size] else setting.text_scale = text_scales[size - text_sizes.len];
    }
    break :settings settings;
};

const most_printed = 24;

/// Zooming the tour draws it at more device pixels a unit, as a finer
/// display does.
fn expectNoneOn(_: void, index: usize) !void {
    const screen = kit.offered_screens[index / zui_testing.reference_scales.len];
    var harness: tests.Harness(kit) = .{};
    try harness.init();
    defer harness.deinit();
    harness.scale = zui_testing.reference_scales[index % zui_testing.reference_scales.len];
    harness.tour.appearance.choices.reduced_motion = .some;
    const ink: zui_testing.GlyphInk(zui_glyphs) = .{ .fonts = harness.text.glyphFonts() };
    const scale = harness.scale;
    var misplaced: usize = 0;
    for (every_setting) |setting| {
        harness.scale = scale;
        harness.tour.appearance.write(.spacing, setting.spacing);
        harness.tour.appearance.write(.text_size, setting.text_size);
        harness.tour.appearance.choices.text_scale = setting.text_scale;
        harness.tour.settings.layout_direction = setting.direction;
        const frames = settledFrames(&harness, screen) catch |failure| {
            std.debug.print("{t}, {any}, at {d}: no two frames laid out alike\n", .{ screen, setting, scale });
            return failure;
        };
        defer for (frames) |frame| harness.ui.release(frame);
        const found = try zui_testing.findMisplacements(testing.allocator, frames[0], frames[1], frames[0].semantics(), ink);
        defer testing.allocator.free(found);
        for (found) |misplacement| {
            if (misplacement.kind == .overflow) continue;
            misplaced += 1;
            if (misplaced <= most_printed) std.debug.print("{t}, {any}, at {d}: {f}\n", .{ screen, setting, scale, misplacement });
        }
    }
    try testing.expectEqual(0, misplaced);
}

test "no screen's parts designed equal or aligned are drawn a device pixel apart, at every spacing, text size and direction and at scales 1 to 2" {
    try zui_testing.expectEach(testing.io, kit.offered_screens.len * zui_testing.reference_scales.len, {}, expectNoneOn);
}

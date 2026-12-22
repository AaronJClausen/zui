const std = @import("std");
const zui = @import("zui");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_truetype = @import("zui_truetype");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const tour = @import("zui_tour");

const testing = std.testing;

fn expectBuiltWhole(builder: anytype, frame: anytype, text: anytype) !void {
    builder.build(frame.commands(), frame.textDecorations(), frame.params, text, .{});
    const scene = builder.scene();
    const diagnostics = scene.diagnostics;
    if (!diagnostics.ok()) {
        std.debug.print("left out {any}, needed {any}, glyph atlas full {}\n", .{ diagnostics.left_out.values, diagnostics.needed.values, diagnostics.glyph_atlas_full });
        return error.TestUnexpectedResult;
    }
    try testing.expectEqual(frame.commands().len, diagnostics.commands_consumed);
    try testing.expectEqual(0, diagnostics.oversize_glyphs + diagnostics.refused_glyph_rasters + diagnostics.texts_without_font + diagnostics.texts_not_stored);
    try testing.expect(scene.primitives.len > 0);
    try zui_draw.testing.expectGuarantees(scene);
    var glyphs: usize = 0;
    for (scene.primitives) |*primitive| {
        if (primitive.header.kind == .glyph) glyphs += 1;
    }
    try testing.expect(glyphs > 0);
}

const pixel_renderers = .{
    headless.FakeRenderer(true, .pixel_grid),
    headless.FakeRenderer(false, .pixel_grid),
};

test "every scene of the test card becomes primitives, with nothing left out, on renderers that draw every command and none" {
    inline for (pixel_renderers) |Renderer| {
        const Harness = headless.Harness(Renderer);
        const harness = try testing.allocator.create(Harness);
        defer testing.allocator.destroy(harness);
        harness.* = .{};
        try harness.init(testing.allocator, testing.io);
        defer harness.deinit();
        var builder: zui_draw.SceneBuilder(Harness.Ui.RenderCommand) = try .init(testing.allocator, .{});
        defer builder.deinit(testing.allocator);
        for (std.enums.values(test_card.Scene)) |scene| {
            const drawn = harness.heldFrame(scene);
            defer harness.ui.release(drawn);
            try expectBuiltWhole(&builder, drawn, &harness.text);
        }
    }
}

test "the reference draws a decoration at the font's own position on each wrapped line, at every scale" {
    const ink: zui.Color = .rgb(0xff0000);
    const font = struct {
        const ascent = 950;
        const height = 950 + 290;
        const underline: [2]f32 = .{ -78, 57 };
        const strike: [2]f32 = .{ 258, 49 };
    };
    const Ui = zui.Context(.{ .Text = zui_truetype.Text, .limits = .{ .max_elements = 8 } });
    var text: zui_truetype.Text = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &text);
    defer ui.deinit(testing.allocator);
    var renderer: zui_draw.CpuRenderer = try .init(testing.allocator, &text, .{ .target_size_limit = .{ 320, 240 } });
    defer renderer.deinit(testing.allocator);

    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| for ([_]zui.TextDecorationLine{ .underline, .strike }) |decoration| {
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 160, 120 }, .scale = @splat(scale) } });
        ui.open(.{ .layout = .{ .padding = .all(10), .sizing = .{ .width = .fixed(110) } } });
        ui.text("Terms of carriage by sea", .{ .size = 17, .color = .white, .decoration = .{ .line = decoration, .color = ink } });
        ui.close();
        const frame = ui.endFrame();
        defer ui.release(frame);
        const size: [2]u32 = .{ @intFromFloat(160 * scale), @intFromFloat(120 * scale) };
        try renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        try renderer.diagnostics.check();
        const target = renderer.sdrTarget();

        const pixels_per_font_unit = 17 * scale / font.height;
        const top_units, const thickness_units = if (decoration == .underline) font.underline else font.strike;
        const thickness = @max(1, @round(thickness_units * pixels_per_font_unit));
        const lines = frame.commands();
        try testing.expect(lines.len >= 2);
        var ink_pixels_in_lines: usize = 0;
        for (lines) |line| {
            const bounds = line.bounds;
            const width = text.zuiMeasure(line.payload.text.content, .{ .font = 0, .size = 17, .letter_spacing = 0 })[0];
            const baseline = @round((bounds.y + (bounds.height - 17) / 2) * scale + font.ascent * pixels_per_font_unit);
            const middle = baseline - (top_units - thickness_units / 2) * pixels_per_font_unit;
            const left: usize = @intFromFloat(@round(bounds.x * scale));
            const right: usize = @intFromFloat(@round((bounds.x + width) * scale));
            var top: usize = @intFromFloat(@floor(middle - thickness / 2));
            while (!isInk(target, left, top)) top += 1;
            try testing.expectApproxEqAbs(middle, @as(f32, @floatFromInt(top)) + thickness / 2, 1);

            const bottom = top + @as(usize, @intFromFloat(thickness));
            var ink_pixels: usize = 0;
            for (top..bottom) |row| for (left..right) |column| {
                ink_pixels += @intFromBool(isInk(target, column, row));
            };
            const area = (bottom - top) * (right - left);
            if (decoration == .strike) try testing.expectEqual(area, ink_pixels) else try testing.expect(ink_pixels > area / 2);
            ink_pixels_in_lines += ink_pixels;
        }
        var ink_pixels_drawn: usize = 0;
        for (target.texels) |texel| ink_pixels_drawn += @intFromBool(std.mem.eql(u8, &texel, &.{ 255, 0, 0, 255 }));
        try testing.expectEqual(ink_pixels_in_lines, ink_pixels_drawn);
    };
}

fn isInk(target: anytype, column: usize, row: usize) bool {
    return std.mem.eql(u8, &target.texels[row * target.width + column], &.{ 255, 0, 0, 255 });
}

fn TourHarness(comptime Renderer: type) type {
    return struct {
        const Self = @This();
        const kit = tour.Kit(.{ .Renderer = Renderer, .FontSystem = zui_truetype.Text, .inspector = true, .renderer_name = "a fake renderer" });
        const Ui = kit.Ui;

        text: kit.Text = .{},
        ui: Ui = undefined,
        tour: *tour.Tour(kit) = undefined,
        frame_number: u64 = 0,

        fn init(harness: *Self) !void {
            try harness.text.init();
            harness.ui = try .init(testing.allocator, testing.io, &harness.text);
            harness.tour = try testing.allocator.create(tour.Tour(kit));
            harness.tour.init(testing.io, .zero, harness.text.fonts);
        }

        fn deinit(harness: *Self) void {
            harness.tour.deinit();
            testing.allocator.destroy(harness.tour);
            harness.ui.deinit(testing.allocator);
        }

        fn frame(harness: *Self, viewport: [2]f32) *const Ui.Frame {
            harness.frame_number += 1;
            var events: [16]zui.Event = undefined;
            var event_count: usize = 0;
            for (harness.tour.environment_changes.drain()) |change| {
                events[event_count] = .{ .environment = change };
                event_count += 1;
            }
            const params: zui.FrameParams = .{ .now = .fromNanoseconds(harness.frame_number * std.time.ns_per_s / 60), .viewport = viewport };
            harness.ui.beginFrame(&.{ .params = params, .events = events[0..event_count] }, &harness.tour.sources);
            harness.tour.declare(&harness.ui);
            const result = harness.ui.endFrame();
            harness.tour.observe(&harness.ui, result);
            harness.tour.afterFrame(&harness.ui);
            return result;
        }

        fn settledFrame(harness: *Self, screen: tour.Screen, viewport: [2]f32) *const Ui.Frame {
            harness.tour.show(screen);
            for (0..3) |_| harness.ui.release(harness.frame(viewport));
            return harness.frame(viewport);
        }
    };
}

test "every screen of the tour becomes primitives, with nothing left out, on renderers that draw every command and none" {
    inline for (pixel_renderers) |Renderer| {
        const Harness = TourHarness(Renderer);
        var harness: Harness = .{};
        try harness.init();
        defer harness.deinit();
        var builder: zui_draw.SceneBuilder(Harness.Ui.RenderCommand) = try .init(testing.allocator, .{});
        defer builder.deinit(testing.allocator);
        for (Harness.kit.offered_screens) |screen| {
            const settled = harness.settledFrame(screen, .{ 1440, 900 });
            defer harness.ui.release(settled);
            expectBuiltWhole(&builder, settled, &harness.text) catch |err| {
                std.debug.print("the tour's {t} screen\n", .{screen});
                return err;
            };
        }
    }
}

test "a frame drawn at a scale of 2 makes the same primitives as at 1, twice as large" {
    const Harness = TourHarness(headless.FakeRenderer(true, .pixel_grid));
    var harness: Harness = .{};
    try harness.init();
    defer harness.deinit();
    var builder: zui_draw.SceneBuilder(Harness.Ui.RenderCommand) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    const settled = harness.settledFrame(.dashboard, .{ 1440, 900 });
    defer harness.ui.release(settled);
    var doubled = settled.params;
    doubled.scale = @splat(2);
    builder.build(settled.commands(), settled.textDecorations(), doubled, &harness.text, .{});
    const scene = builder.scene();
    try testing.expectEqual([2]u32{ 2880, 1800 }, scene.target_size);
    try scene.diagnostics.check();
    try zui_draw.testing.expectGuarantees(scene);
}

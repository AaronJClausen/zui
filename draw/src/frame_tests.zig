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

/// `zui_truetype`'s fonts, whose underline may lie elsewhere, and which may
/// not say that their coverage is ink.
fn VariedText(comptime declares_ink: bool) type {
    return struct {
        const Self = @This();

        text: zui_truetype.Text = .{},
        underline_top: f32 = -78,

        pub fn zuiMeasure(self: *Self, run: []const u8, key: zui.MeasureKey(zui_glyphs.FontId)) [2]f32 {
            return self.text.zuiMeasure(run, key);
        }

        pub fn glyphFonts(self: *const Self) zui_glyphs.Fonts {
            return .{ .context = self, .functions = &functions };
        }

        const functions: zui_glyphs.Fonts.Functions = functions: {
            const Erased = struct {
                fn fontsOf(context: ?*const anyopaque) *const zui_truetype.Text {
                    return &selfOf(context).text;
                }
                fn selfOf(context: ?*const anyopaque) *const Self {
                    return @ptrCast(@alignCast(context.?));
                }
                fn fontMetrics(context: ?*const anyopaque, font: zui_glyphs.FontId) ?zui_glyphs.FontMetrics {
                    return fontsOf(context).fontMetrics(font);
                }
                fn advance(context: ?*const anyopaque, font: zui_glyphs.FontId, codepoint: u21) f32 {
                    return fontsOf(context).advance(font, codepoint);
                }
                fn glyphIndex(context: ?*const anyopaque, font: zui_glyphs.FontId, codepoint: u21) zui_glyphs.GlyphId {
                    return fontsOf(context).glyphIndex(font, codepoint);
                }
                fn glyphBox(context: ?*const anyopaque, font: zui_glyphs.FontId, glyph: zui_glyphs.GlyphId, pixel_size: f32) zui_glyphs.GlyphBox {
                    return fontsOf(context).glyphBox(font, glyph, pixel_size);
                }
                fn rasterize(context: ?*const anyopaque, font: zui_glyphs.FontId, glyph: zui_glyphs.GlyphId, pixel_size: f32, box: zui_glyphs.GlyphBox, coverage: []u8, stride: usize, scratch: []align(16) u8) bool {
                    return fontsOf(context).rasterize(font, glyph, pixel_size, box, coverage, stride, scratch);
                }
                fn decorationMetrics(context: ?*const anyopaque, font: zui_glyphs.FontId) ?zui_glyphs.DecorationMetrics {
                    var metrics = fontsOf(context).decorationMetrics(font) orelse return null;
                    metrics.underline.top = selfOf(context).underline_top;
                    return metrics;
                }
                fn coverageIsInk(context: ?*const anyopaque, font: zui_glyphs.FontId) bool {
                    return fontsOf(context).coverageIsInk(font);
                }
            };
            var made: zui_glyphs.Fonts.Functions = .{
                .fontMetrics = Erased.fontMetrics,
                .advance = Erased.advance,
                .glyphIndex = Erased.glyphIndex,
                .glyphBox = Erased.glyphBox,
                .rasterize = Erased.rasterize,
                .decorationMetrics = Erased.decorationMetrics,
            };
            if (declares_ink) made.coverageIsInk = Erased.coverageIsInk;
            break :functions made;
        };
    };
}

/// One line of text at (10, 10), built into primitives with its glyphs.
fn LineScene(comptime Color: type) type {
    return struct {
        const Self = @This();
        const Command = zui.Context(.{ .Color = Color, .extended_color = Color == zui.ExtendedColor }).RenderCommand;
        const Builder = zui_draw.SceneBuilder(Command);

        builder: Builder,

        fn init(capacities: zui_draw.Capacities) !Self {
            return .{ .builder = try .init(testing.allocator, capacities) };
        }

        fn deinit(self: *Self) void {
            self.builder.deinit(testing.allocator);
        }

        const Line = struct {
            content: []const u8,
            decoration: Builder.TextDecoration = .underline,
            scale: f32 = 1,
            letter_spacing: f32 = 0,
        };

        fn build(self: *Self, text: anytype, line: Line) Builder.Scene {
            const commands = [_]Command{.{ .bounds = .{ .x = 10, .y = 10, .width = 200, .height = 17 }, .id = 7, .payload = .{ .text = .{
                .content = line.content,
                .style = .{ .size = 17, .letter_spacing = line.letter_spacing, .color = .white },
                .line = 0,
                .decoration = 0,
            } } }};
            self.builder.build(&commands, &.{line.decoration}, .{ .now = .zero, .viewport = .{ 240, 40 }, .scale = @splat(line.scale) }, text, .{});
            return self.builder.scene();
        }

        /// Each solid rectangle's left and right edge.
        fn piecesOf(scene: Builder.Scene, storage: *[32][2]f32) []const [2]f32 {
            var count: usize = 0;
            for (scene.primitives) |*primitive| if (primitive.header.kind == .rectangle) {
                storage[count] = .{ primitive.rectangle.bounds[0], primitive.rectangle.bounds[2] };
                count += 1;
            };
            return storage[0..count];
        }

        /// Whether a glyph's coverage is at least `least` in column `x` of
        /// the rows from `top` to `bottom`.
        fn hasInk(scene: Builder.Scene, x: f32, top: f32, bottom: f32, least: u8) bool {
            for (scene.primitives) |*primitive| if (primitive.header.kind == .glyph) {
                const glyph = primitive.glyph;
                const pixels_per_texel = (glyph.bounds[2] - glyph.bounds[0]) / @as(f32, @floatFromInt(glyph.atlas[2]));
                const column = @floor((x + 0.5 - glyph.bounds[0]) / pixels_per_texel);
                if (column < 0 or column >= @as(f32, @floatFromInt(glyph.atlas[2]))) continue;
                var y = top;
                while (y < bottom) : (y += 1) {
                    const row = @floor((y + 0.5 - glyph.bounds[1]) / pixels_per_texel);
                    if (row < 0 or row >= @as(f32, @floatFromInt(glyph.atlas[3]))) continue;
                    const texel = (@as(usize, glyph.atlas[1]) + @as(usize, @intFromFloat(row))) * @TypeOf(scene.glyph_atlas.*).side + glyph.atlas[0] + @as(usize, @intFromFloat(column));
                    if (scene.glyph_atlas.texels[texel][1] >= least) return true;
                }
            };
            return false;
        }
    };
}

fn expectWholeLine(scene: anytype, pieces: []const [2]f32) !void {
    try scene.diagnostics.check();
    try testing.expectEqual(1, pieces.len);
}

test "an underline leaves its gaps at the ink of the letters that cross it, at every scale, in both color types" {
    var text: zui_truetype.Text = .{};
    inline for (.{ zui.Color, zui.ExtendedColor }) |Color| {
        const Lines = LineScene(Color);
        var lines: Lines = try .init(.{});
        defer lines.deinit();
        var storage: [32][2]f32 = undefined;
        for ([_]f32{ 1, 1.25, 1.5, 2 }, [_][4][2]f32{
            .{ .{ 10, 15 }, .{ 20, 27 }, .{ 32, 45 }, .{ 52, 67 } },
            .{ .{ 13, 20 }, .{ 26, 35 }, .{ 40, 56 }, .{ 65, 84 } },
            .{ .{ 15, 24 }, .{ 30, 42 }, .{ 48, 68 }, .{ 78, 101 } },
            .{ .{ 20, 30 }, .{ 41, 55 }, .{ 64, 90 }, .{ 105, 135 } },
        }) |scale, unspaced_pieces| {
            const whole = lines.build(&text, .{ .content = "abc", .scale = scale });
            try expectWholeLine(whole, Lines.piecesOf(whole, &storage));

            for ([_]f32{ 0, 1.3 }) |letter_spacing| {
                const solid = lines.build(&text, .{ .content = "ajaya gab", .scale = scale, .letter_spacing = letter_spacing, .decoration = .{ .line = .underline, .skips_ink = false } });
                const line = solid.primitives[0].rectangle.bounds;
                try expectWholeLine(solid, Lines.piecesOf(solid, &storage));

                const scene = lines.build(&text, .{ .content = "ajaya gab", .scale = scale, .letter_spacing = letter_spacing });
                try scene.diagnostics.check();
                try zui_draw.testing.expectGuarantees(scene);
                const pieces = Lines.piecesOf(scene, &storage);
                try testing.expectEqual(4, pieces.len);
                if (letter_spacing == 0) try testing.expectEqualSlices([2]f32, &unspaced_pieces, pieces);
                try testing.expectEqual(line[0], pieces[0][0]);
                try testing.expectEqual(line[2], pieces[pieces.len - 1][1]);
                const clearance = line[3] - line[1];
                for (pieces) |piece| {
                    try testing.expect(piece[1] - piece[0] > clearance);
                    var x = piece[0] - clearance;
                    while (x < piece[1] + clearance) : (x += 1) {
                        const beside_gap = x >= line[0] and x < line[2];
                        if (beside_gap) try testing.expect(!Lines.hasInk(scene, x, line[1], line[3], 128));
                    }
                }
                for (pieces[0 .. pieces.len - 1], pieces[1..]) |before, after| {
                    try testing.expect(Lines.hasInk(scene, before[1] + clearance, line[1], line[3], 1));
                    try testing.expect(Lines.hasInk(scene, after[0] - clearance - 1, line[1], line[3], 1));
                }
            }
        }
    }
}

test "an underline below every descender, one over ink and a strike are whole, and so is one of a font whose ink is unknown" {
    const Lines = LineScene(zui.Color);
    var lines: Lines = try .init(.{});
    defer lines.deinit();
    var storage: [32][2]f32 = undefined;

    var deep: VariedText(true) = .{};
    try testing.expect(Lines.piecesOf(lines.build(&deep, .{ .content = "ajyga", .scale = 2 }), &storage).len > 1);
    deep.underline_top = -400;
    const below = lines.build(&deep, .{ .content = "ajyga", .scale = 2 });
    try expectWholeLine(below, Lines.piecesOf(below, &storage));

    const unknown: VariedText(false) = .{};
    const solid = lines.build(&unknown, .{ .content = "ajyga", .scale = 2 });
    try expectWholeLine(solid, Lines.piecesOf(solid, &storage));

    const struck = lines.build(&deep, .{ .content = "ajyga", .scale = 2, .decoration = .strike });
    try expectWholeLine(struck, Lines.piecesOf(struck, &storage));
}

test "a thicker underline leaves wider gaps" {
    const Lines = LineScene(zui.Color);
    var lines: Lines = try .init(.{});
    defer lines.deinit();
    var text: zui_truetype.Text = .{};
    var storage: [32][2]f32 = undefined;
    var last_gap: f32 = 0;
    for ([_]f32{ 1, 2, 3 }) |thickness| {
        const pieces = Lines.piecesOf(lines.build(&text, .{ .content = "aaapaaa", .decoration = .{ .line = .underline, .thickness = thickness } }), &storage);
        try testing.expectEqual(2, pieces.len);
        const gap = pieces[1][0] - pieces[0][1];
        try testing.expect(gap >= last_gap + 2);
        last_gap = gap;
    }
}

test "a text drawn with no room to be kept has the gaps of a kept one" {
    const Lines = LineScene(zui.Color);
    var keeping: Lines = try .init(.{});
    defer keeping.deinit();
    var laying_out: Lines = try .init(.{ .text_store = .{ .runs = 0 } });
    defer laying_out.deinit();
    var text: zui_truetype.Text = .{};
    var storage: [2][32][2]f32 = undefined;
    for (0..2) |_| {
        const kept = keeping.build(&text, .{ .content = "ajyga", .scale = 1.25 });
        const laid_out = laying_out.build(&text, .{ .content = "ajyga", .scale = 1.25 });
        try testing.expectEqual(1, laid_out.diagnostics.texts_not_stored);
        try testing.expectEqualSlices([2]f32, Lines.piecesOf(kept, &storage[0]), Lines.piecesOf(laid_out, &storage[1]));
    }
}

test "without room for every piece of a broken underline its text is drawn alone, and all it needs is reported" {
    const Lines = LineScene(zui.Color);
    var text: zui_truetype.Text = .{};
    var roomy: Lines = try .init(.{});
    defer roomy.deinit();
    const whole = roomy.build(&text, .{ .content = "ajaya" });
    const needed = whole.primitives.len;
    try testing.expect(needed > 5 + 1);
    for (5..needed) |room| {
        var tight: Lines = try .init(.{ .primitives = @intCast(room) });
        defer tight.deinit();
        const scene = tight.build(&text, .{ .content = "ajaya" });
        try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(whole.primitives[needed - 5 ..]), std.mem.sliceAsBytes(scene.primitives));
        try testing.expectEqual(1, scene.diagnostics.left_out.get(.primitives));
        try testing.expectEqual(7, scene.diagnostics.first_left_out_id.get(.primitives));
        try testing.expectEqual(needed, scene.diagnostics.needed.get(.primitives));
    }
    var exact: Lines = try .init(.{ .primitives = @intCast(needed) });
    defer exact.deinit();
    try exact.build(&text, .{ .content = "ajaya" }).diagnostics.check();
}

test "an underline's gaps turn with its text" {
    const Ui = zui.Context(.{ .commands = .initMany(&.{.transform}), .Text = zui_truetype.Text, .limits = .{ .max_elements = 8 } });
    const Builder = zui_draw.SceneBuilder(Ui.RenderCommand);
    var builder: Builder = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    var text: zui_truetype.Text = .{};
    const bounds: zui.Rect = .{ .x = 10, .y = 10, .width = 200, .height = 17 };
    const line: Ui.RenderCommand = .{ .bounds = bounds, .id = 7, .payload = .{ .text = .{ .content = "ajyga", .style = .{ .size = 17, .color = .white }, .line = 0, .decoration = 0 } } };
    const turned = [_]Ui.RenderCommand{
        .{ .bounds = bounds, .id = 1, .payload = .{ .transform_begin = .{ .rotation = 0.1 } } },
        line,
        .{ .bounds = .{}, .id = 0, .payload = .transform_end },
    };
    const params: zui.FrameParams = .{ .now = .zero, .viewport = .{ 240, 60 } };
    var upright: [16][4]f32 = undefined;
    builder.build(&.{line}, &.{.underline}, params, &text, .{});
    const count = builder.scene().primitives.len;
    try testing.expect(count > 5 + 1);
    for (builder.scene().primitives, upright[0..count]) |*primitive, *kept| kept.* = primitive.rectangle.bounds;
    builder.build(&turned, &.{.underline}, params, &text, .{});
    try testing.expectEqual(count, builder.scene().primitives.len);
    for (builder.scene().primitives, upright[0..count]) |*primitive, expected| {
        try testing.expectEqual(expected, primitive.rectangle.bounds);
        try testing.expect(primitive.header.transform != 0);
    }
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

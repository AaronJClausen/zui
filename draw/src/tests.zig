const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("root.zig");

const testing = std.testing;
const BoxFonts = zui_glyphs.testing.BoxFonts;

const Every = zui.Context(.{
    .commands = .initFull(),
    .corner_shapes = .initFull(),
    .ImageHandle = u32,
    .CustomData = u8,
    .MaterialHandle = u8,
});
const Command = Every.RenderCommand;
const Builder = zui_draw.SceneBuilder(Command);

const Extended = zui.Context(.{ .Color = zui.ExtendedColor, .extended_color = true });
const ExtendedBuilder = zui_draw.SceneBuilder(Extended.RenderCommand);

const fonts: BoxFonts = .{};
const viewport: [2]f32 = .{ 400, 300 };
const params: zui.FrameParams = .{ .now = .zero, .viewport = viewport, .scale = @splat(2) };

fn rect(x: f32, y: f32, width: f32, height: f32) zui.Rect {
    return .{ .x = x, .y = y, .width = width, .height = height };
}

fn command(id: u64, bounds: zui.Rect, payload: Command.Payload) Command {
    return .{ .bounds = bounds, .id = id, .payload = payload };
}

fn filled(id: u64, bounds: zui.Rect, color: zui.Color) Command {
    return command(id, bounds, .{ .rectangle = .{ .color = color, .corner_radius = .zero } });
}

fn line(id: u64, bounds: zui.Rect, content: []const u8) Command {
    return command(id, bounds, .{ .text = .{ .content = content, .style = .{ .size = 16, .color = .white }, .line = 0 } });
}

fn image(id: u64, bounds: zui.Rect, handle: u32) Command {
    return command(id, bounds, .{ .image = .{ .handle = handle } });
}

fn clipBegin(bounds: zui.Rect) Command {
    return command(0, bounds, .{ .clip_begin = bounds });
}

const clip_end = command(0, .{}, .clip_end);
const transform_end = command(0, .{}, .transform_end);

const red: zui.Color = .rgb(0xff0000);
const blue: zui.Color = .rgb(0x0000ff);

fn built(builder: *Builder, commands: []const Command, device: zui_draw.Device) Builder.Scene {
    builder.build(commands, &test_decorations, params, &fonts, device);
    const scene = builder.scene();
    zui_draw.testing.expectGuarantees(scene) catch |err| std.debug.panic("a scene broke the builder's guarantees: {t}", .{err});
    return scene;
}

/// Reserved once, so each test does not reserve the glyph atlas again.
var shared_builder: ?Builder = null;

fn sharedBuilder() !*Builder {
    if (shared_builder == null) shared_builder = try .init(std.heap.page_allocator, .{});
    return &shared_builder.?;
}

test "a rectangle is a solid rectangle in its color, in device pixels, its border widths zero" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{command(7, rect(10, 20, 30, 4), .{ .rectangle = .{ .color = red, .corner_radius = .{ .top_left = 1, .top_right = 2, .bottom_right = 3, .bottom_left = 50 }, .corner_shape = .continuous } })}, .{});
    try testing.expectEqual(1, scene.primitives.len);
    const rectangle = scene.primitives[0].rectangle;
    try testing.expectEqual(zui_draw.Kind.rectangle, rectangle.header.kind);
    try testing.expectEqual(zui_draw.Fill.solid, rectangle.header.fill);
    try testing.expectEqual(zui.CornerShape.continuous, rectangle.header.corner_shape);
    try testing.expectEqual([4]f32{ 20, 40, 80, 48 }, rectangle.bounds);
    try testing.expectEqual([4]f32{ 2, 4, 4, 4 }, rectangle.radii);
    try testing.expectEqual([4]f32{ 0, 0, 0, 0 }, rectangle.edge.border_widths);
    try testing.expectEqual(red, rectangle.first);
    try testing.expectEqual(zui.Color.transparent, rectangle.second);
    try testing.expectEqual([2]u32{ 800, 600 }, scene.target_size);
}

test "a border is a solid rectangle, transparent first, its color second, its widths left, top, right and bottom" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{command(1, rect(10, 10, 40, 40), .{ .border = .{ .color = blue, .widths = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 }, .corner_radius = .all(4) } })}, .{});
    const rectangle = scene.primitives[0].rectangle;
    try testing.expectEqual(zui.Color.transparent, rectangle.first);
    try testing.expectEqual(blue, rectangle.second);
    try testing.expectEqual([4]f32{ 2, 4, 6, 8 }, rectangle.edge.border_widths);
    try testing.expectEqual([4]f32{ 8, 8, 8, 8 }, rectangle.radii);
}

test "a gradient is a linear_gradient rectangle whose amount is a half at its centre and runs from 0 to 1 across it" {
    const builder = try sharedBuilder();
    for ([_]f32{ 0, std.math.pi / 2.0, 0.7 }) |angle| {
        const scene = built(builder, &.{command(1, rect(10, 20, 100, 50), .{ .gradient = .{ .from = red, .to = blue, .angle = angle } })}, .{});
        const rectangle = scene.primitives[0].rectangle;
        try testing.expectEqual(zui_draw.Fill.linear_gradient, rectangle.header.fill);
        try testing.expectEqual(red, rectangle.first);
        try testing.expectEqual(blue, rectangle.second);
        const step_x, const step_y, const start, const unused = rectangle.edge.gradient;
        try testing.expectEqual(0, unused);
        const bounds = rectangle.bounds;
        const amountAt = struct {
            fn at(gradient: [4]f32, x: f32, y: f32) f32 {
                return gradient[0] * x + gradient[1] * y + gradient[2];
            }
        }.at;
        try testing.expectApproxEqAbs(0.5, amountAt(rectangle.edge.gradient, (bounds[0] + bounds[2]) / 2, (bounds[1] + bounds[3]) / 2), 1e-5);
        var lowest: f32 = 1;
        var highest: f32 = 0;
        for ([_][2]f32{ .{ bounds[0], bounds[1] }, .{ bounds[2], bounds[1] }, .{ bounds[2], bounds[3] }, .{ bounds[0], bounds[3] } }) |corner| {
            lowest = @min(lowest, amountAt(rectangle.edge.gradient, corner[0], corner[1]));
            highest = @max(highest, amountAt(rectangle.edge.gradient, corner[0], corner[1]));
        }
        try testing.expectApproxEqAbs(0, lowest, 1e-5);
        try testing.expectApproxEqAbs(1, highest, 1e-5);
        _ = .{ step_x, step_y, start };
    }
}

test "text is a glyph for each glyph that covers a pixel, at its atlas texels, in its style's color" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{line(3, rect(10, 10, 200, 20), "Hi W")}, .{});
    try testing.expectEqual(3, scene.primitives.len);
    try testing.expectEqual(1, scene.textures.len);
    try testing.expectEqual(Builder.Texture{ .glyph_atlas_page = 0 }, scene.textures[0]);
    for (scene.primitives, "HiW") |*primitive, codepoint| {
        const glyph = primitive.glyph;
        try testing.expectEqual(zui_draw.Kind.glyph, glyph.header.kind);
        try testing.expectEqual(zui.Color.white, glyph.color);
        try testing.expectEqual(0, glyph.texture);
        const atlas_glyph = scene.glyph_atlas.find(.{ .font = 0, .pixel_size = 32, .codepoint = codepoint }).?;
        try testing.expectEqual([4]u16{ atlas_glyph.x, atlas_glyph.y, atlas_glyph.width, atlas_glyph.height }, glyph.atlas);
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(atlas_glyph.width)), glyph.bounds[2] - glyph.bounds[0], 1e-4);
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(atlas_glyph.height)), glyph.bounds[3] - glyph.bounds[1], 1e-4);
        try testing.expectApproxEqAbs(@round(glyph.bounds[0]), glyph.bounds[0], 1e-4);
    }
}

/// What `decorated` indexes, given to every scene `built` builds.
const test_decorations = [_]zui.TextDecoration{
    .underline,
    .strike,
    .{ .line = .strike, .color = red, .thickness = 2 },
    .{ .line = .underline, .color = red },
    .{ .line = .strike, .color = .transparent },
};

fn decorated(plain: Command, decoration: zui.TextDecoration) Command {
    var with_decoration = plain;
    with_decoration.payload.text.decoration = for (test_decorations, 0..) |listed, index| {
        if (std.meta.eql(listed, decoration)) break @intCast(index);
    } else unreachable;
    return with_decoration;
}

fn copyOfPrimitives(scene: Builder.Scene, storage: []Builder.Primitive) []const Builder.Primitive {
    @memcpy(storage[0..scene.primitives.len], scene.primitives);
    return storage[0..scene.primitives.len];
}

fn expectSamePrimitives(expected: []const Builder.Primitive, actual: []const Builder.Primitive) !void {
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(expected), std.mem.sliceAsBytes(actual));
}

test "a decoration is one solid rectangle of whole pixels, an underline beneath the text's glyphs and a strike over them" {
    const builder = try sharedBuilder();
    const plain = line(3, rect(10, 10, 200, 20), "Hi W  ");
    var storage: [8]Builder.Primitive = undefined;
    const glyphs = copyOfPrimitives(built(builder, &.{plain}, .{}), &storage);

    const underlined = built(builder, &.{decorated(plain, .underline)}, .{}).primitives;
    try testing.expectEqual(4, underlined.len);
    try expectSamePrimitives(glyphs, underlined[1..]);
    try testing.expectEqual(zui.Color.white, underlined[0].rectangle.first);
    // At 0.032 pixels a font unit the run is 62.4 wide, its baseline at 49.6.
    try testing.expectEqual([4]f32{ 20, 50 + 2, 82, 50 + 2 + 2 }, underlined[0].rectangle.bounds);

    const struck = built(builder, &.{decorated(plain, .{ .line = .strike, .color = red, .thickness = 2 })}, .{}).primitives;
    try testing.expectEqual(4, struck.len);
    try expectSamePrimitives(glyphs, struck[0..3]);
    try testing.expectEqual(red, struck[3].rectangle.first);
    try testing.expectEqual(4, struck[3].rectangle.bounds[3] - struck[3].rectangle.bounds[1]);
}

test "a decoration turns with its text, whole pixels in the text's own space" {
    const builder = try sharedBuilder();
    const underlined = decorated(line(3, rect(10, 10, 200, 20), "Hi"), .underline);
    var storage: [8]Builder.Primitive = undefined;
    const upright = copyOfPrimitives(built(builder, &.{underlined}, .{}), &storage);
    const turned = built(builder, &.{ command(9, rect(0, 0, 400, 300), .{ .transform_begin = .{ .rotation = 0.1 } }), underlined, transform_end }, .{}).primitives;
    try testing.expectEqual(upright.len, turned.len);
    try testing.expectEqual(upright[0].rectangle.bounds, turned[0].rectangle.bounds);
    try testing.expectEqual(turned[1].header.transform, turned[0].header.transform);
    try testing.expect(turned[0].header.transform != 0);
}

test "a decoration with its own color is drawn under transparent text, and a transparent one is not drawn" {
    const builder = try sharedBuilder();
    var unseen = decorated(line(3, rect(10, 10, 200, 20), "Hi"), .{ .line = .underline, .color = red });
    unseen.payload.text.style.color = .transparent;
    const alone = built(builder, &.{unseen}, .{}).primitives;
    try testing.expectEqual(1, alone.len);
    try testing.expectEqual(red, alone[0].rectangle.first);
    const clear = built(builder, &.{decorated(line(3, rect(10, 10, 200, 20), "Hi"), .{ .line = .strike, .color = .transparent })}, .{}).primitives;
    try testing.expectEqual(2, clear.len);
}

test "a decoration past the primitives' capacity is left out and counted, and its text drawn without it" {
    const plain = line(7, rect(10, 10, 200, 20), "Hi");
    for ([_]zui.TextDecoration{ .underline, .strike }) |decoration| {
        var tight: Builder = try .init(testing.allocator, .{ .primitives = 2 });
        defer tight.deinit(testing.allocator);
        var storage: [2]Builder.Primitive = undefined;
        const glyphs = copyOfPrimitives(built(&tight, &.{plain}, .{}), &storage);
        for (0..2) |_| {
            const scene = built(&tight, &.{decorated(plain, decoration)}, .{});
            try expectSamePrimitives(glyphs, scene.primitives);
            try testing.expectEqual(1, scene.diagnostics.left_out.get(.primitives));
            try testing.expectEqual(7, scene.diagnostics.first_left_out_id.get(.primitives));
            try testing.expectEqual(3, scene.diagnostics.needed.get(.primitives));
            try testing.expectError(error.CapacityExceeded, scene.diagnostics.check());
        }
        try expectSamePrimitives(glyphs, built(&tight, &.{plain}, .{}).primitives);
    }
}

test "a decorated text's kept records are those laid out, with its decoration added, changed or taken away" {
    const underlined = [_]Command{ kept_lines[0], decorated(kept_lines[1], .underline), decorated(kept_lines[2], .strike), clip_end, kept_lines[4] };
    const struck = [_]Command{ kept_lines[0], decorated(kept_lines[1], .strike), kept_lines[2], clip_end, decorated(kept_lines[4], .underline) };
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &underlined }, .{ .commands = &underlined }, .{ .commands = &struck }, .{ .commands = &kept_lines } }, false, true);
}

test "text in a font the text has no face for makes no glyphs, and is counted" {
    const builder = try sharedBuilder();
    var unknown = line(3, rect(10, 10, 200, 20), "Hi");
    unknown.payload.text.style.font = BoxFonts.font_count;
    const scene = built(builder, &.{unknown}, .{});
    try testing.expectEqual(0, scene.primitives.len);
    try testing.expectEqual(1, scene.diagnostics.texts_without_font);
}

test "a text kept from the last frame, or with no room to be kept, makes the primitives it made laid out" {
    var roomy: Builder = try .init(testing.allocator, .{ .primitives = 256 });
    defer roomy.deinit(testing.allocator);
    var cramped: Builder = try .init(testing.allocator, .{ .primitives = 256, .text_store = .{ .runs = 1 } });
    defer cramped.deinit(testing.allocator);
    const commands = [_]Command{ line(1, rect(10.3, 10, 200, 20), "Hi"), line(2, rect(10, 40.7, 200, 20), "Wide"), line(3, rect(5.6, 80, 200, 20), "Hi") };
    roomy.build(&commands, &.{}, params, &fonts, .{});
    var laid_out: [8]Builder.Primitive = undefined;
    @memcpy(&laid_out, roomy.scene().primitives);
    for (0..2) |_| {
        roomy.build(&commands, &.{}, params, &fonts, .{});
        cramped.build(&commands, &.{}, params, &fonts, .{});
        try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(&laid_out), std.mem.sliceAsBytes(roomy.scene().primitives));
        try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(&laid_out), std.mem.sliceAsBytes(cramped.scene().primitives));
        try testing.expectEqual(0, roomy.scene().diagnostics.texts_not_stored);
        try testing.expectEqual(2, cramped.scene().diagnostics.texts_not_stored);
        try testing.expect(cramped.scene().diagnostics.ok());
    }
}

fn KeptFrame(comptime RenderCommand: type) type {
    return struct {
        commands: []const RenderCommand,
        params: zui.FrameParams = params,
        device: zui_draw.Device = .{},
        reset_atlas: bool = false,
    };
}

/// Builds `frames` with a keeping builder and a non-keeping one and expects
/// the same scenes. `poison_kept` overwrites kept records so a reuse shows;
/// `reused` says whether the last frame shows one.
fn expectKeptTextsExact(comptime SceneBuilder: type, frames: []const KeptFrame(@typeInfo(@typeInfo(@TypeOf(SceneBuilder.build)).@"fn".params[1].type.?).pointer.child), poison_kept: bool, reused: bool) !void {
    return expectKeptTextsExactWithin(SceneBuilder, .{ .primitives = 256 }, frames, poison_kept, reused);
}

fn expectKeptTextsExactWithin(comptime SceneBuilder: type, capacities: zui_draw.Capacities, frames: []const KeptFrame(@typeInfo(@typeInfo(@TypeOf(SceneBuilder.build)).@"fn".params[1].type.?).pointer.child), poison_kept: bool, reused: bool) !void {
    var keeping: SceneBuilder = try .init(testing.allocator, capacities);
    defer keeping.deinit(testing.allocator);
    var laying_out: SceneBuilder = try .init(testing.allocator, capacities);
    defer laying_out.deinit(testing.allocator);
    const kept_texts = laying_out.kept_texts;
    laying_out.kept_texts = kept_texts[0..0];
    defer laying_out.kept_texts = kept_texts;
    for (frames, 0..) |frame, index| {
        if (frame.reset_atlas) {
            keeping.glyph_atlas.reset();
            laying_out.glyph_atlas.reset();
        }
        keeping.build(frame.commands, if (SceneBuilder.TextDecoration == zui.TextDecoration) &test_decorations else &.{}, frame.params, &fonts, frame.device);
        laying_out.build(frame.commands, if (SceneBuilder.TextDecoration == zui.TextDecoration) &test_decorations else &.{}, frame.params, &fonts, frame.device);
        const kept = keeping.scene();
        const laid_out = laying_out.scene();

        const same_primitives = std.mem.eql(u8, std.mem.sliceAsBytes(kept.primitives), std.mem.sliceAsBytes(laid_out.primitives));
        const last = index == frames.len - 1;
        try testing.expectEqual(!(poison_kept and reused and last), same_primitives);
        if (!same_primitives) continue;
        try testing.expectEqualDeep(laid_out.batches, kept.batches);
        try testing.expectEqualDeep(laid_out.textures, kept.textures);
        try testing.expectEqualDeep(laid_out.clips, kept.clips);
        try testing.expectEqualDeep(laid_out.transforms, kept.transforms);
        try testing.expectEqualDeep(laid_out.diagnostics, kept.diagnostics);
        if (poison_kept) @memset(std.mem.sliceAsBytes(keeping.primitive_storage[0..keeping.primitive_count]), 0xaa);
    }
}

const kept_lines = [_]Command{
    clipBegin(rect(20, 20, 300, 200)),
    line(1, rect(30.3, 30, 200, 20), "Hi"),
    line(2, rect(30, 60.7, 200, 20), "Wide"),
    clip_end,
    line(3, rect(5.6, 280, 200, 20), "Cut off"),
};

test "a text drawn as in the last frame copies its records, the same as laid out" {
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &kept_lines }, .{ .commands = &kept_lines } }, false, true);
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &kept_lines } }, true, true);
}

test "a text is laid out again when its run, bounds, color, clip, transform, scale or atlas changed since the last frame" {
    const moved = [_]Command{ kept_lines[0], line(1, rect(30.4, 30, 200, 20), "Hi"), line(2, rect(30, 60.7, 200, 21), "Wide"), clip_end, line(3, rect(5.6, 279, 200, 20), "Cut off") };
    const other_text = [_]Command{ kept_lines[0], line(1, rect(30.3, 30, 200, 20), "Ho"), line(2, rect(30, 60.7, 200, 20), "Wider"), clip_end, line(3, rect(5.6, 280, 200, 20), "Cut of") };
    var recolored = kept_lines;
    for (&recolored) |*recolored_command| switch (recolored_command.payload) {
        .text => |*text| text.style.color = red,
        else => {},
    };
    const clipped_otherwise = [_]Command{ clipBegin(rect(20, 20, 300, 50)), kept_lines[1], kept_lines[2], clip_end };
    const turned = [_]Command{ command(9, rect(0, 0, 400, 300), .{ .transform_begin = .{ .rotation = 0.1 } }), kept_lines[0], kept_lines[1], kept_lines[2], clip_end, kept_lines[4], transform_end };
    const turned_further = [_]Command{ command(9, rect(0, 0, 400, 300), .{ .transform_begin = .{ .rotation = 0.2 } }), kept_lines[0], kept_lines[1], kept_lines[2], clip_end, kept_lines[4], transform_end };
    var zoomed = params;
    zoomed.zoom = 1.5;
    const changes = [_][2]KeptFrame(Command){
        .{ .{ .commands = &kept_lines }, .{ .commands = &moved } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &other_text } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &recolored } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &clipped_otherwise } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &turned } },
        .{ .{ .commands = &turned }, .{ .commands = &turned_further } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &kept_lines, .params = zoomed } },
        .{ .{ .commands = &kept_lines }, .{ .commands = &kept_lines, .reset_atlas = true } },
    };
    for (&changes) |frames| try expectKeptTextsExact(Builder, &frames, true, false);
}

test "a text drawn where the atlas's texture or its batch has moved copies its records with the texture it has now" {
    const after_an_image = [_]Command{ image(8, rect(0, 0, 10, 10), 1), kept_lines[0], kept_lines[1], kept_lines[2], clip_end, kept_lines[4] };
    const after_a_custom = [_]Command{ command(8, rect(0, 0, 10, 10), .{ .custom = 1 }), kept_lines[0], kept_lines[1], kept_lines[2], clip_end, kept_lines[4] };
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &after_an_image }, .{ .commands = &kept_lines } }, false, true);
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &after_a_custom }, .{ .commands = &kept_lines } }, false, true);
}

test "a text whose records moved toward the start copies them there, and one whose records were written over is laid out again" {
    const after_an_image = [_]Command{ image(8, rect(0, 0, 10, 10), 1), kept_lines[0], kept_lines[1], kept_lines[2], clip_end, kept_lines[4] };
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &after_an_image }, .{ .commands = &kept_lines } }, true, true);
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &after_an_image }, .{ .commands = &kept_lines }, .{ .commands = &kept_lines } }, false, true);
    try expectKeptTextsExact(Builder, &.{ .{ .commands = &kept_lines }, .{ .commands = &after_an_image } }, true, false);
}

test "a text after a command taken back is laid out again, as the command wrote over the last frame's records" {
    const short = [_]Command{ line(1, rect(10, 10, 300, 20), "Hi"), line(2, rect(10, 40, 300, 20), "Wide"), line(3, rect(10, 70, 300, 20), "Cut off") };
    const overflowing = [_]Command{ line(1, rect(10, 10, 300, 20), "WWWWWWWWWWWWWWWWWWWW"), short[1], short[2] };
    try expectKeptTextsExactWithin(Builder, .{ .primitives = 16 }, &.{ .{ .commands = &short }, .{ .commands = &overflowing }, .{ .commands = &short } }, false, true);
}

test "a text is laid out again when the device lowers its color otherwise" {
    const bright: zui.ExtendedColor = .linear(2.5, -0.25, 0.5, 1);
    const commands = [_]Extended.RenderCommand{.{ .bounds = rect(30.3, 30, 200, 20), .id = 1, .payload = .{ .text = .{ .content = "Hi", .style = .{ .size = 16, .color = bright }, .line = 0 } } }};
    try expectKeptTextsExact(ExtendedBuilder, &.{ .{ .commands = &commands }, .{ .commands = &commands, .device = .{ .extended_range = false } } }, true, false);
}

test "an image is drawn with its tint and corners from all of its source, its handle given a texture the first time" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        command(1, rect(0, 0, 50, 50), .{ .image = .{ .handle = 41, .tint = red, .corner_radius = .all(5) } }),
        image(2, rect(60, 0, 50, 50), 42),
        image(3, rect(120, 0, 50, 50), 41),
    }, .{});
    try testing.expectEqual(3, scene.primitives.len);
    try testing.expectEqualSlices(Builder.Texture, &.{ .{ .image = 41 }, .{ .image = 42 } }, scene.textures);
    const first = scene.primitives[0].image;
    try testing.expectEqual([4]f32{ 0, 0, 1, 1 }, first.source);
    try testing.expectEqual(red, first.tint);
    try testing.expectEqual([4]f32{ 10, 10, 10, 10 }, first.radii);
    try testing.expectEqual(0, first.texture);
    try testing.expectEqual(1, scene.primitives[1].image.texture);
    try testing.expectEqual(0, scene.primitives[2].image.texture);
    try testing.expectEqual(1, scene.batches.len);
}

test "a shadow is its bounds moved by the offset and grown by the spread, its radii grown with it" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        command(1, rect(50, 50, 20, 10), .{ .shadow = .{ .color = red, .offset = .{ 2, 3 }, .blur = 4, .spread = 1, .corner_radius = .all(2) } }),
        command(2, rect(50, 50, 20, 10), .{ .shadow = .{ .color = red, .spread = -20, .blur = 4, .corner_radius = .all(2), .corner_shape = .chamfer } }),
        command(3, rect(50, 50, 20, 10), .{ .shadow = .{ .color = red, .spread = -1, .corner_radius = .all(2), .corner_shape = .chamfer } }),
    }, .{});
    try testing.expectEqual(2, scene.primitives.len);
    const grown = scene.primitives[0].shadow;
    try testing.expectEqual([4]f32{ 102, 104, 146, 128 }, grown.bounds);
    try testing.expectEqual([4]f32{ 6, 6, 6, 6 }, grown.radii);
    try testing.expectEqual(8, grown.blur);
    const chamfered = scene.primitives[1].shadow;
    try testing.expectEqual([4]f32{ 102, 102, 138, 118 }, chamfered.bounds);
    try testing.expectEqual(4 - 2 * zui_draw.chamfer_inset, chamfered.radii[0]);
    try testing.expectEqual(0, chamfered.blur);
    try testing.expectEqual(1, scene.diagnostics.culled);
}

test "a clip is the device box of its rectangle through its transforms, cut by the clip around it, and makes no primitive" {
    const builder = try sharedBuilder();
    const half_turn: zui.Transform = .{ .rotation = std.math.pi / 4.0 };
    const scene = built(builder, &.{
        clipBegin(rect(10, 10, 100, 100)),
        filled(1, rect(0, 0, 50, 50), red),
        clipBegin(rect(50, 50, 200, 200)),
        filled(2, rect(60, 60, 10, 10), red),
        clip_end,
        command(0, rect(20, 20, 20, 20), .{ .transform_begin = half_turn }),
        clipBegin(rect(20, 20, 20, 20)),
        filled(3, rect(25, 25, 10, 10), red),
        clip_end,
        transform_end,
        clip_end,
        filled(4, rect(300, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(4, scene.clips.len);
    try testing.expectEqual([4]f32{ 20, 20, 220, 220 }, scene.clips[1]);
    try testing.expectEqual([4]f32{ 100, 100, 220, 220 }, scene.clips[2]);
    const diagonal: f32 = 40 * std.math.sqrt2;
    try testing.expectApproxEqAbs(60 - diagonal / 2, scene.clips[3][0], 1e-3);
    try testing.expectApproxEqAbs(60 + diagonal / 2, scene.clips[3][2], 1e-3);
    const clip_of = [_]u16{ 1, 2, 3, 0 };
    for (scene.primitives, clip_of) |*primitive, clip| try testing.expectEqual(clip, primitive.header.clip);
}

test "a transform's entry maps the primitive's own pixels to the device's, and back" {
    const builder = try sharedBuilder();
    const turn: zui.Transform = .{ .rotation = 0.3, .scale = .{ 1.5, 0.5 }, .translation = .{ 7, -3 } };
    const bounds = rect(40, 60, 30, 20);
    const scene = built(builder, &.{
        command(0, bounds, .{ .transform_begin = turn }),
        filled(1, rect(45, 65, 10, 10), red),
        command(0, bounds, .{ .transform_begin = .{} }),
        filled(2, rect(45, 65, 10, 10), red),
        transform_end,
        transform_end,
        filled(3, rect(45, 65, 10, 10), red),
    }, .{});
    try testing.expectEqual(2, scene.transforms.len);
    try testing.expectEqualSlices(f32, &zui_draw.Transform.identity.to_device, &scene.transforms[0].to_device);
    const transform = scene.transforms[1];
    const affine = turn.affine(bounds);
    const corner = scene.primitives[0].rectangle.bounds;
    const in_units = affine.apply(.{ corner[0] / 2, corner[1] / 2 });
    const on_device = zui_draw.Transform.apply(transform.to_device, .{ corner[0], corner[1] });
    try testing.expectApproxEqAbs(in_units[0] * 2, on_device[0], 1e-3);
    try testing.expectApproxEqAbs(in_units[1] * 2, on_device[1], 1e-3);
    const back = zui_draw.Transform.apply(transform.to_local, on_device);
    try testing.expectApproxEqAbs(corner[0], back[0], 1e-3);
    try testing.expectApproxEqAbs(corner[1], back[1], 1e-3);
    try testing.expectEqual([4]f32{ 90, 130, 110, 150 }, corner);
    for (scene.primitives, [_]u16{ 1, 1, 0 }) |*primitive, index| try testing.expectEqual(index, primitive.header.transform);
}

fn material(id: u64, bounds: zui.Rect) Command {
    return command(id, bounds, .{ .material = .{ .handle = 1, .fallback = blue, .corner_radius = .all(2) } });
}

test "a backdrop blur, and a material on a device without material pipelines, are drawn as solid rectangles in their tint and fallback, and listed as lowered" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        command(1, rect(0, 0, 10, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = red } }),
        material(2, rect(0, 0, 10, 10)),
    }, .{ .materials = false });
    try testing.expectEqual(2, scene.primitives.len);
    try testing.expectEqual(red, scene.primitives[0].rectangle.first);
    try testing.expectEqual(blue, scene.primitives[1].rectangle.first);
    try testing.expectEqual([4]f32{ 4, 4, 4, 4 }, scene.primitives[1].rectangle.radii);
    try testing.expectEqual(1, scene.diagnostics.lowered.get(.backdrop_blur));
    try testing.expectEqual(1, scene.diagnostics.lowered.get(.material));
    try scene.diagnostics.check();
    try testing.expectEqual(1, scene.batches.len);
}

test "a material is a batch of its own, one rectangle in its fallback that names its command, and is not lowered" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        material(2, rect(0, 0, 10, 10)),
        material(3, rect(20, 0, 10, 10)),
        filled(4, rect(0, 0, 10, 10), red),
        command(5, rect(0, 0, 10, 10), .{ .custom = 9 }),
        material(6, rect(0, 0, 10, 10)),
    }, .{});
    try testing.expectEqual(5, scene.primitives.len);
    try testing.expectEqual(5, scene.batches.len);
    const material_commands = [_]?u32{ null, 1, 2, null, 5 };
    for (scene.batches, material_commands) |batch, material_command| try testing.expectEqual(material_command, batch.material_command);
    for (scene.batches) |batch| try testing.expectEqual(1, batch.primitive_count);
    try testing.expectEqual(zui_draw.Boundary{ .custom = .{ .command = 4, .clip = 0, .transform = 0 } }, scene.batches[3].then);
    const rectangle = scene.primitives[1].rectangle;
    try testing.expectEqual(blue, rectangle.first);
    try testing.expectEqual([4]f32{ 4, 4, 4, 4 }, rectangle.radii);
    try testing.expectEqual(0, scene.diagnostics.loweredCount());
    try scene.diagnostics.check();
}

test "on a device that blurs, a backdrop blur is a batch of its own, its tint even when clear, that names its command, and is not lowered" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        command(2, rect(0, 0, 10, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = .transparent } }),
        filled(3, rect(0, 0, 10, 10), red),
    }, .{ .backdrop_blurs = true });
    try testing.expectEqual(3, scene.batches.len);
    const blur_commands = [_]?u32{ null, 1, null };
    for (scene.batches, blur_commands) |batch, blur_command| {
        try testing.expectEqual(blur_command, batch.backdrop_blur_command);
        try testing.expectEqual(null, batch.material_command);
        try testing.expectEqual(1, batch.primitive_count);
    }
    try testing.expectEqual(zui.Color.transparent, scene.primitives[1].rectangle.first);
    try testing.expectEqual(0, scene.diagnostics.loweredCount());
    try zui_draw.testing.expectGuarantees(scene);
}

test "a blur's batch holds its tint in its own shape, after what lies beneath it and before what is drawn over it" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 40, 40), blue),
        command(2, rect(4, 6, 20, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = red, .corner_radius = .all(3) } }),
        filled(3, rect(30, 30, 4, 4), blue),
    }, .{ .backdrop_blurs = true });
    try testing.expectEqual(3, scene.batches.len);
    try testing.expectEqual(1, scene.batches[1].first_primitive);
    const tint = scene.primitives[1].rectangle;
    try testing.expectEqual([4]f32{ 8, 12, 48, 32 }, tint.bounds);
    try testing.expectEqual(16, scene.batches[1].backdrop_blur_radius);
    try testing.expectEqual([4]f32{ 6, 6, 6, 6 }, tint.radii);
    try testing.expectEqual(red, tint.first);
    try testing.expectEqual(blue, scene.primitives[2].rectangle.first);
}

test "without blurs, a backdrop blur's tint joins the batch around it, as it always has" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        command(2, rect(0, 0, 10, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = blue } }),
        command(3, rect(0, 0, 10, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = .transparent } }),
        filled(4, rect(0, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqual(null, scene.batches[0].backdrop_blur_command);
    try testing.expectEqual(3, scene.primitives.len);
    try testing.expectEqual(2, scene.diagnostics.lowered.get(.backdrop_blur));
    try testing.expectEqual(1, scene.diagnostics.culled);
}

test "a blur that touches no pixel is culled and ends no batch" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        command(2, rect(500, 10, 10, 10), .{ .backdrop_blur = .{ .radius = 8, .tint = blue } }),
        filled(3, rect(0, 0, 10, 10), red),
    }, .{ .backdrop_blurs = true });
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqual(1, scene.diagnostics.culled);
}

test "a material that touches no pixel is culled and ends no batch" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        material(2, rect(500, 10, 10, 10)),
        filled(3, rect(0, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqual(2, scene.primitives.len);
    try testing.expectEqual(1, scene.diagnostics.culled);
}

test "a material whose batch, or the batch after it, does not fit is left out whole under batches" {
    var builder: Builder = try .init(testing.allocator, .{ .batches = 2 });
    defer builder.deinit(testing.allocator);
    const scene = built(&builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        material(2, rect(0, 0, 10, 10)),
        filled(3, rect(0, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqual(2, scene.batches[0].primitive_count);
    try testing.expectEqual(null, scene.batches[0].material_command);
    try testing.expectEqual(1, scene.diagnostics.left_out.get(.batches));
    try testing.expectEqual(2, scene.diagnostics.first_left_out_id.get(.batches));
    try testing.expectEqual(3, scene.diagnostics.needed.get(.batches));
}

test "a material's batch holding more than its one rectangle, or binding a texture, breaks the guarantees" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        material(1, rect(0, 0, 10, 10)),
        line(2, rect(0, 20, 100, 16), "Hi"),
    }, .{});
    try testing.expect(scene.batches[0].material_command != null);
    var batches: [2]zui_draw.Batch = scene.batches[0..2].*;
    var broken = scene;
    broken.batches = &batches;
    batches[0].primitive_count += 1;
    batches[1].first_primitive += 1;
    batches[1].primitive_count -= 1;
    try testing.expectError(error.TestUnexpectedResult, zui_draw.testing.expectGuarantees(broken));
    batches = scene.batches[0..2].*;
    batches[0].texture_slots[0] = 0;
    batches[0].texture_slot_count = 1;
    try testing.expectError(error.TestUnexpectedResult, zui_draw.testing.expectGuarantees(broken));
}

test "a custom command ends its batch and hands the command over in its place, under its clip and transform" {
    const builder = try sharedBuilder();
    const commands = [_]Command{
        filled(1, rect(0, 0, 10, 10), red),
        clipBegin(rect(0, 0, 100, 100)),
        command(2, rect(0, 0, 10, 10), .{ .custom = 9 }),
        command(3, rect(0, 0, 10, 10), .{ .custom = 10 }),
        clip_end,
        filled(4, rect(0, 0, 10, 10), red),
    };
    const scene = built(builder, &commands, .{});
    try testing.expectEqual(3, scene.batches.len);
    try testing.expectEqual(zui_draw.Boundary{ .custom = .{ .command = 2, .clip = 1, .transform = 0 } }, scene.batches[0].then);
    try testing.expectEqual(0, scene.batches[1].primitive_count);
    try testing.expectEqual(zui_draw.Boundary{ .custom = .{ .command = 3, .clip = 1, .transform = 0 } }, scene.batches[1].then);
    try testing.expectEqual(1, scene.batches[2].primitive_count);
    try testing.expectEqual(zui_draw.Boundary.none, scene.batches[2].then);
}

test "a frame with one atlas page and no image, material, blur or custom command is one batch" {
    const builder = try sharedBuilder();
    var commands: [300]Command = undefined;
    for (&commands, 0..) |*each, index| {
        const y: f32 = @floatFromInt(index);
        each.* = if (index % 3 == 0) line(index, rect(0, y, 100, 16), "Hello") else if (index % 3 == 1) clipBegin(rect(0, 0, 400, 300)) else clip_end;
    }
    const scene = built(builder, &commands, .{});
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqualSlices(u16, &.{0}, scene.batches[0].textures());
}

test "a batch ends where a primitive needs a ninth texture" {
    const builder = try sharedBuilder();
    var commands: [10]Command = undefined;
    for (commands[0..9], 0..) |*each, index| each.* = image(index, rect(@floatFromInt(index * 20), 0, 10, 10), @intCast(index));
    commands[9] = line(10, rect(0, 100, 100, 16), "a");
    const scene = built(builder, &commands, .{});
    try testing.expectEqual(2, scene.batches.len);
    try testing.expectEqual(8, scene.batches[0].primitive_count);
    try testing.expectEqualSlices(u16, &.{ 8, 9 }, scene.batches[1].textures());
}

test "what touches no pixel, is transparent or has no area makes no primitive, and is culled" {
    const builder = try sharedBuilder();
    const scene = built(builder, &.{
        filled(1, rect(500, 10, 10, 10), red),
        filled(2, rect(10, 10, 10, 10), .transparent),
        filled(3, rect(10, 10, 0, 10), red),
        clipBegin(rect(10, 10, 0, 10)),
        filled(4, rect(10, 10, 10, 10), red),
        line(5, rect(10, 10, 100, 10), "hidden"),
        clip_end,
        command(0, rect(0, 0, 10, 10), .{ .transform_begin = .{ .scale = .{ 0, 1 } } }),
        filled(6, rect(10, 10, 10, 10), red),
        transform_end,
        filled(7, rect(10, 10, 10, 10), red),
    }, .{});
    try testing.expectEqual(1, scene.primitives.len);
    try testing.expectEqual(0, scene.clips[scene.primitives[0].header.clip][0]);
    try testing.expectEqual(8, scene.diagnostics.culled);
    try testing.expectEqual(11, scene.diagnostics.commands_consumed);
    try scene.diagnostics.check();
}

test "every coordinate is finite and within range, and every radius within half the shorter side" {
    const builder = try sharedBuilder();
    const huge = 1e30;
    const nan = std.math.nan(f32);
    const scene = built(builder, &.{
        filled(1, rect(nan, 10, 10, 10), red),
        filled(2, rect(-huge, -huge, 2 * huge, 2 * huge), red),
        command(3, rect(10, 10, 20, 8), .{ .rectangle = .{ .color = red, .corner_radius = .{ .top_left = huge, .top_right = -4, .bottom_right = nan, .bottom_left = 3 } } }),
        command(4, rect(10, 10, 20, 8), .{ .shadow = .{ .color = red, .blur = huge, .spread = huge, .offset = .{ nan, 1 } } }),
        command(5, rect(10, 10, 20, 8), .{ .border = .{ .color = red, .widths = .{ .left = -1, .top = nan, .right = huge, .bottom = 1 }, .corner_radius = .zero } }),
    }, .{});
    try testing.expectEqual(4, scene.primitives.len);
    try testing.expectEqual([4]f32{ -zui_draw.coordinate_limit, -zui_draw.coordinate_limit, zui_draw.coordinate_limit, zui_draw.coordinate_limit }, scene.primitives[0].rectangle.bounds);
    try testing.expectEqual([4]f32{ 8, 0, 0, 6 }, scene.primitives[1].rectangle.radii);
    try testing.expectEqual(zui_draw.radius_limit, scene.primitives[2].shadow.blur);
    try testing.expectEqual([4]f32{ 0, 0, zui_draw.coordinate_limit, 2 }, scene.primitives[3].rectangle.edge.border_widths);
}

test "primitives past their capacity leave out whole commands, counted by name, and the rest of the frame is still built" {
    var builder: Builder = try .init(testing.allocator, .{ .primitives = 4 });
    defer builder.deinit(testing.allocator);
    const scene = built(&builder, &.{
        filled(1, rect(0, 0, 10, 10), red),
        line(2, rect(0, 20, 100, 16), "Hello"),
        filled(3, rect(0, 40, 10, 10), red),
        line(4, rect(0, 60, 100, 16), "Hi"),
        filled(5, rect(0, 80, 10, 10), red),
    }, .{});
    try testing.expectEqual(4, scene.primitives.len);
    for (scene.primitives, [_]zui_draw.Kind{ .rectangle, .rectangle, .glyph, .glyph }) |*primitive, kind| try testing.expectEqual(kind, primitive.header.kind);
    const diagnostics = scene.diagnostics;
    try testing.expect(diagnostics.exceeded.contains(.primitives));
    try testing.expectEqual(2, diagnostics.left_out.get(.primitives));
    try testing.expectEqual(2, diagnostics.first_left_out_id.get(.primitives));
    try testing.expect(diagnostics.needed.get(.primitives) > 4);
    try testing.expectEqual(1, scene.batches.len);
    try testing.expectEqual(4, scene.batches[0].primitive_count);
    try testing.expectError(error.CapacityExceeded, diagnostics.check());
}

test "a clip past its capacity leaves out everything inside it, and the commands after it are drawn" {
    var builder: Builder = try .init(testing.allocator, .{ .clips = 2 });
    defer builder.deinit(testing.allocator);
    const scene = built(&builder, &.{
        clipBegin(rect(0, 0, 100, 100)),
        filled(1, rect(0, 0, 10, 10), red),
        clipBegin(rect(0, 0, 50, 50)),
        filled(2, rect(0, 0, 10, 10), red),
        clipBegin(rect(0, 0, 20, 20)),
        filled(3, rect(0, 0, 10, 10), red),
        clip_end,
        clip_end,
        filled(4, rect(0, 0, 10, 10), red),
        clip_end,
        filled(5, rect(0, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(3, scene.primitives.len);
    for (scene.primitives, [_]u16{ 1, 1, 0 }) |*primitive, clip| try testing.expectEqual(clip, primitive.header.clip);
    try testing.expectEqual(4, scene.diagnostics.left_out.get(.clips));
    try testing.expectEqual(3, scene.diagnostics.needed.get(.clips));
    try testing.expectError(error.CapacityExceeded, scene.diagnostics.check());
}

test "a transform past its capacity leaves out everything inside it" {
    var builder: Builder = try .init(testing.allocator, .{ .transforms = 1 });
    defer builder.deinit(testing.allocator);
    const scene = built(&builder, &.{
        command(8, rect(0, 0, 10, 10), .{ .transform_begin = .{ .rotation = 0.1 } }),
        filled(1, rect(0, 0, 10, 10), red),
        transform_end,
        filled(2, rect(0, 0, 10, 10), red),
    }, .{});
    try testing.expectEqual(1, scene.primitives.len);
    try testing.expectEqual(2, scene.diagnostics.left_out.get(.transforms));
    try testing.expectEqual(8, scene.diagnostics.first_left_out_id.get(.transforms));
}

test "textures and batches past their capacity leave out the commands that needed them" {
    var builder: Builder = try .init(testing.allocator, .{ .textures = 1, .batches = 1 });
    defer builder.deinit(testing.allocator);
    const scene = built(&builder, &.{
        line(1, rect(0, 0, 100, 16), "Hi"),
        image(2, rect(0, 20, 10, 10), 5),
        command(3, rect(0, 0, 10, 10), .{ .custom = 1 }),
        filled(4, rect(0, 0, 10, 10), red),
        command(5, rect(0, 0, 10, 10), .{ .custom = 1 }),
    }, .{});
    try testing.expectEqual(2, scene.primitives.len);
    try testing.expectEqual(1, scene.diagnostics.left_out.get(.textures));
    try testing.expectEqual(2, scene.diagnostics.first_left_out_id.get(.textures));
    try testing.expectEqual(2, scene.diagnostics.left_out.get(.batches));
    try testing.expectEqual(4, scene.diagnostics.first_left_out_id.get(.batches));
    try testing.expectEqual(zui_draw.Boundary{ .custom = .{ .command = 2, .clip = 0, .transform = 0 } }, scene.batches[0].then);
    try testing.expectEqual(1, scene.batches.len);
}

test "what the device cannot draw is lowered at run time and listed by name" {
    const builder = try sharedBuilder();
    const continuous = command(1, rect(0, 0, 40, 40), .{ .rectangle = .{ .color = red, .corner_radius = .all(8), .corner_shape = .continuous } });
    const square_continuous = command(2, rect(0, 0, 40, 40), .{ .rectangle = .{ .color = red, .corner_radius = .zero, .corner_shape = .continuous } });
    const round_only: zui_draw.Device = .{ .corner_shapes = .initOne(.round) };
    const lowered = built(builder, &.{ continuous, square_continuous }, round_only);
    try testing.expectEqual(zui.CornerShape.round, lowered.primitives[0].header.corner_shape);
    try testing.expectEqual(1, lowered.diagnostics.lowered.get(.corner_shape));
    try lowered.diagnostics.check();
    const drawn = built(builder, &.{continuous}, .{});
    try testing.expectEqual(zui.CornerShape.continuous, drawn.primitives[0].header.corner_shape);
    try testing.expectEqual(0, drawn.diagnostics.loweredCount());
}

test "an ExtendedColor past what the target holds is clamped, and listed as lowered" {
    var builder: ExtendedBuilder = try .init(testing.allocator, .{ .primitives = 16 });
    defer builder.deinit(testing.allocator);
    const bright: zui.ExtendedColor = .linear(2.5, -0.25, 0.5, 1);
    const commands = [_]Extended.RenderCommand{.{ .bounds = rect(0, 0, 10, 10), .id = 1, .payload = .{ .rectangle = .{ .color = bright, .corner_radius = .zero } } }};
    builder.build(&commands, &.{}, params, &fonts, .{});
    try testing.expectEqual(bright, builder.scene().primitives[0].rectangle.first);
    try testing.expectEqual(72, @sizeOf(ExtendedBuilder.Primitive));
    builder.build(&commands, &.{}, params, &fonts, .{ .extended_range = false });
    try testing.expectEqual(zui.ExtendedColor.linear(1, 0, 0.5, 1), builder.scene().primitives[0].rectangle.first);
    try testing.expectEqual(1, builder.scene().diagnostics.lowered.get(.extended_color));
}

const every_kind = [_]Command{
    command(1, rect(10, 10, 100, 40), .{ .shadow = .{ .color = .rgba(0x00000080), .offset = .{ 0, 2 }, .blur = 6, .corner_radius = .all(6) } }),
    command(2, rect(10, 10, 100, 40), .{ .gradient = .{ .from = red, .to = blue, .angle = 0.4, .corner_radius = .all(6), .corner_shape = .continuous } }),
    command(3, rect(10, 10, 100, 40), .{ .border = .{ .color = .white, .widths = .all(1), .corner_radius = .all(6), .corner_shape = .chamfer } }),
    clipBegin(rect(20, 20, 300, 200)),
    command(4, rect(40, 40, 120, 80), .{ .transform_begin = .{ .rotation = 0.2, .scale = .{ 1.1, 0.9 } } }),
    line(5, rect(40, 40, 120, 18), "Primitives"),
    image(6, rect(40, 60, 32, 32), 3),
    transform_end,
    clip_end,
};

test "every byte a kind does not name is zero" {
    var builder: Builder = try .init(testing.allocator, .{ .primitives = 64 });
    defer builder.deinit(testing.allocator);
    @memset(std.mem.sliceAsBytes(builder.primitive_storage), 0xaa);
    const scene = built(&builder, &every_kind, .{});
    try testing.expectEqual(6, std.enums.values(zui_draw.Kind).len);
    var kinds_seen: std.EnumSet(zui_draw.Kind) = .initEmpty();
    for (scene.primitives) |*primitive| {
        kinds_seen.insert(primitive.header.kind);
        const bytes = std.mem.asBytes(primitive);
        try testing.expectEqual(0, primitive.header.reserved);
        const named_end: usize = switch (primitive.header.kind) {
            .rectangle => @sizeOf(Builder.Primitive),
            .glyph => @offsetOf(zui_draw.Primitives(zui.Color).Glyph, "texture") + 2,
            .image => @offsetOf(zui_draw.Primitives(zui.Color).Image, "texture") + 2,
            .shadow => @offsetOf(zui_draw.Primitives(zui.Color).Shadow, "color") + 4,
            .segment => @sizeOf(Builder.Primitive),
            .fill => @offsetOf(zui_draw.Primitives(zui.Color).FillBand, "color") + 4,
        };
        try testing.expect(std.mem.allEqual(u8, bytes[named_end..], 0));
        switch (primitive.header.kind) {
            .glyph => try testing.expect(std.mem.allEqual(u8, bytes[32..56], 0)),
            .shadow => try testing.expect(std.mem.allEqual(u8, bytes[44..56], 0)),
            .fill => try testing.expect(std.mem.allEqual(u8, bytes[32..56], 0)),
            .rectangle, .image, .segment => {},
        }
    }
    try testing.expectEqual(std.EnumSet(zui_draw.Kind).initMany(&.{ .rectangle, .glyph, .image, .shadow }), kinds_seen);
}

test "the same frame makes the same primitives, byte for byte, in every optimize mode and on every target" {
    const builder = try sharedBuilder();
    const scene = built(builder, &every_kind, .{});
    var hash: std.hash.Wyhash = .init(0);
    hash.update(std.mem.sliceAsBytes(scene.primitives));
    for (scene.clips) |clip| hash.update(std.mem.asBytes(&clip));
    for (scene.transforms) |transform| hash.update(std.mem.asBytes(&transform));
    try testing.expectEqual(6018417993601782919, hash.final());
}

test "building allocates nothing after init" {
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var builder: Builder = try .init(failing.allocator(), .{ .primitives = 256 });
    defer builder.deinit(testing.allocator);
    failing.fail_index = failing.alloc_index;
    const allocations = failing.allocations;
    for (0..3) |_| _ = built(&builder, &every_kind, .{});
    try testing.expectEqual(allocations, failing.allocations);
    try testing.expect(builder.scene().primitives.len > 4);
}

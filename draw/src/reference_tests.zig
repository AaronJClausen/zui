const std = @import("std");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("root.zig");
const reference = zui_draw.reference;

const testing = std.testing;
const Image = reference.Image;

const fonts: zui_glyphs.testing.BoxFonts = .{};

fn ReferenceContext(comptime Color: type) type {
    return zui.Context(.{
        .Color = Color,
        .extended_color = Color == zui.ExtendedColor,
        .commands = .initMany(&.{ .gradient, .shadow, .transform }),
        .corner_shapes = .initFull(),
        .ImageHandle = Image,
    });
}

const Command = ReferenceContext(zui.Color).RenderCommand;
const ExtendedCommand = ReferenceContext(zui.ExtendedColor).RenderCommand;

fn rect(x: f32, y: f32, width: f32, height: f32) zui.Rect {
    return .{ .x = x, .y = y, .width = width, .height = height };
}

fn command(comptime RenderCommand: type, bounds: zui.Rect, payload: RenderCommand.Payload) RenderCommand {
    return .{ .bounds = bounds, .id = 1, .payload = payload };
}

fn Drawing(comptime RenderCommand: type, comptime format: zui.OutputFormat) type {
    return struct {
        const Self = @This();
        const Builder = zui_draw.SceneBuilder(RenderCommand);
        const Texel = reference.Target(format).Texel;

        builder: Builder,
        texels: []Texel,
        target: reference.Target(format) = undefined,

        fn init(viewport: [2]f32, scale: f32) !Self {
            var builder: Builder = try .init(testing.allocator, .{});
            errdefer builder.deinit(testing.allocator);
            const width: usize = @intFromFloat(@round(viewport[0] * scale));
            const height: usize = @intFromFloat(@round(viewport[1] * scale));
            const texels = try testing.allocator.alloc(Texel, width * height);
            return .{ .builder = builder, .texels = texels, .target = .{ .texels = texels, .width = @intCast(width), .height = @intCast(height) } };
        }

        fn deinit(self: *Self) void {
            testing.allocator.free(self.texels);
            self.builder.deinit(testing.allocator);
        }

        fn draw(self: *Self, commands: []const RenderCommand, viewport: [2]f32, scale: f32, clear_color: anytype) !void {
            self.builder.build(commands, &.{}, .{ .now = .zero, .viewport = viewport, .scale = @splat(scale) }, &fonts, .{ .extended_range = format == .scrgb_fp16, .materials = false });
            const scene = self.builder.scene();
            try scene.diagnostics.check();
            try zui_draw.testing.expectGuarantees(scene);
            reference.clear(self.target, clear_color);
            reference.drawScene(scene, self.target, {});
        }

        fn texel(self: *const Self, x: u32, y: u32) Texel {
            return self.target.texel(x, y);
        }
    };
}

fn drawnAlone(comptime format: zui.OutputFormat, commands: []const Command, viewport: [2]f32, scale: f32, clear_color: zui.Color) !Drawing(Command, format) {
    var drawing: Drawing(Command, format) = try .init(viewport, scale);
    errdefer drawing.deinit();
    try drawing.draw(commands, viewport, scale, clear_color);
    return drawing;
}

const red: zui.Color = .rgb(0xff0000);
const white: zui.Color = .white;
const black: zui.Color = .black;

test "an axis-aligned box on whole pixels covers each pixel wholly or not at all" {
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(2, 3, 4, 5), .{ .rectangle = .{ .color = red, .corner_radius = .zero } }),
    }, .{ 10, 10 }, 1, black);
    defer drawing.deinit();
    for (0..10) |y| for (0..10) |x| {
        const inside = x >= 2 and x < 6 and y >= 3 and y < 8;
        try testing.expectEqual(if (inside) [4]u8{ 255, 0, 0, 255 } else [4]u8{ 0, 0, 0, 255 }, drawing.texel(@intCast(x), @intCast(y)));
    };
}

test "black at half alpha over white blends in the sRGB encoding, to #808080, in an SDR and a half-float target alike" {
    const half_black: zui.ExtendedColor = .linear(0, 0, 0, 0.5);
    const commands = [_]ExtendedCommand{command(ExtendedCommand, rect(0, 0, 4, 4), .{ .rectangle = .{ .color = half_black, .corner_radius = .zero } })};
    var sdr: Drawing(ExtendedCommand, .sdr) = try .init(.{ 4, 4 }, 1);
    defer sdr.deinit();
    try sdr.draw(&commands, .{ 4, 4 }, 1, zui.ExtendedColor.white);
    try testing.expectEqual([4]u8{ 0x80, 0x80, 0x80, 255 }, sdr.texel(1, 1));
    var half_float: Drawing(ExtendedCommand, .scrgb_fp16) = try .init(.{ 4, 4 }, 1);
    defer half_float.deinit();
    try half_float.draw(&commands, .{ 4, 4 }, 1, zui.ExtendedColor.white);
    const texel = half_float.texel(1, 1);
    try testing.expectEqual(0.5, texel[0]);
    try testing.expectEqual(1, texel[3]);
}

test "a box at a half pixel covers its edge pixels by half, and a hairline there keeps its weight" {
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(1.5, 1, 2, 2), .{ .rectangle = .{ .color = white, .corner_radius = .zero } }),
        command(Command, rect(6.5, 0, 1, 8), .{ .rectangle = .{ .color = white, .corner_radius = .zero } }),
    }, .{ 10, 8 }, 1, black);
    defer drawing.deinit();
    try testing.expectEqual(128, drawing.texel(1, 1)[0]);
    try testing.expectEqual(255, drawing.texel(2, 1)[0]);
    try testing.expectEqual(128, drawing.texel(3, 1)[0]);
    try testing.expectEqual(128, drawing.texel(6, 4)[0]);
    try testing.expectEqual(128, drawing.texel(7, 4)[0]);
}

test "a fill and its border meet with no seam, and the inside of a border is not drawn" {
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(0, 0, 20, 20), .{ .rectangle = .{ .color = white, .corner_radius = .all(6) } }),
        command(Command, rect(0, 0, 20, 20), .{ .border = .{ .color = white, .widths = .all(1.5), .corner_radius = .all(6) } }),
        command(Command, rect(30, 0, 20, 20), .{ .border = .{ .color = white, .widths = .all(2), .corner_radius = .zero } }),
    }, .{ 50, 20 }, 1, black);
    defer drawing.deinit();
    try testing.expectEqual(255, drawing.texel(1, 10)[0]);
    try testing.expectEqual(255, drawing.texel(10, 10)[0]);
    try testing.expectEqual(255, drawing.texel(31, 10)[0]);
    try testing.expectEqual(0, drawing.texel(40, 10)[0]);
    try testing.expectEqual(0, drawing.texel(0, 0)[0]);
}

test "a clip on whole pixels cuts as a scissor does, and is restored when it ends" {
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(2, 2, 4, 4), .{ .clip_begin = rect(2, 2, 4, 4) }),
        command(Command, rect(0, 0, 10, 10), .{ .rectangle = .{ .color = red, .corner_radius = .zero } }),
        command(Command, .{}, .clip_end),
        command(Command, rect(8, 8, 2, 2), .{ .rectangle = .{ .color = white, .corner_radius = .zero } }),
    }, .{ 10, 10 }, 1, black);
    defer drawing.deinit();
    try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, drawing.texel(2, 2));
    try testing.expectEqual([4]u8{ 0, 0, 0, 255 }, drawing.texel(6, 2));
    try testing.expectEqual([4]u8{ 0, 0, 0, 255 }, drawing.texel(1, 5));
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, drawing.texel(9, 9));
}

test "a gradient's color at each pixel is its colors mixed in OKLab" {
    const from: zui.Color = .rgb(0xff0000);
    const to: zui.Color = .rgb(0x0000ff);
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(0, 0, 64, 4), .{ .gradient = .{ .from = from, .to = to } }),
    }, .{ 64, 4 }, 1, black);
    defer drawing.deinit();
    for ([_]u32{ 0, 31, 63 }) |x| {
        const expected = from.mixOklab(to, (@as(f32, @floatFromInt(x)) + 0.5) / 64);
        try testing.expectEqual([4]u8{ expected.r, expected.g, expected.b, 255 }, drawing.texel(x, 2));
    }
}

test "an image is sampled bilinearly, clamped to its edges and multiplied by its tint" {
    const texels = [_][4]u8{ .{ 255, 0, 0, 255 }, .{ 0, 0, 255, 255 } };
    const picture: Image = .{ .width = 2, .height = 1, .texels = &texels };
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(0, 0, 4, 2), .{ .image = .{ .handle = picture, .tint = .rgb(0xff8080) } }),
    }, .{ 4, 2 }, 1, black);
    defer drawing.deinit();
    try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, drawing.texel(0, 0));
    try testing.expectEqual([4]u8{ 191, 0, 32, 255 }, drawing.texel(1, 1));
    try testing.expectEqual([4]u8{ 0, 0, 128, 255 }, drawing.texel(3, 0));
}

test "a blurred shadow is solid within its shape and fades to nothing at its reach" {
    var drawing = try drawnAlone(.sdr, &.{
        command(Command, rect(20, 20, 20, 20), .{ .shadow = .{ .color = white, .blur = 8, .corner_radius = .all(4) } }),
    }, .{ 60, 60 }, 1, black);
    defer drawing.deinit();
    try testing.expectEqual(255, drawing.texel(30, 30)[0]);
    try testing.expectEqual(255, drawing.texel(20, 30)[0]);
    try testing.expectEqual(104, drawing.texel(15, 30)[0]);
    try testing.expectEqual(0, drawing.texel(11, 30)[0]);
}

test "a backdrop blur averages what lies beneath its tint within its region, and draws nothing but its tint without the first pass's memory" {
    const Blurred = zui.Context(.{ .commands = .initOne(.backdrop_blur), .limits = .{ .max_elements = 8 } }).RenderCommand;
    var builder: zui_draw.SceneBuilder(Blurred) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    var commands: [9]Blurred = undefined;
    for (commands[0..8], 0..) |*stripe, index| {
        stripe.* = command(Blurred, rect(@floatFromInt(index * 4), 0, 4, 16), .{ .rectangle = .{ .color = if (index % 2 == 0) white else black, .corner_radius = .zero } });
    }
    commands[8] = command(Blurred, rect(4, 4, 24, 8), .{ .backdrop_blur = .{ .radius = 4, .tint = .transparent } });
    builder.build(&commands, &.{}, .{ .now = .zero, .viewport = .{ 32, 16 } }, &fonts, .{ .backdrop_blurs = true });
    const scene = builder.scene();
    try testing.expectEqual(4, scene.batches[1].backdrop_blur_radius);

    var texels: [32 * 16][4]u8 = undefined;
    const target: reference.SdrTarget = .{ .texels = &texels, .width = 32, .height = 16 };
    var blurred_rows: [32 * 16]reference.BlurredTexel = undefined;
    reference.clear(target, black);
    reference.drawSceneBlurringBackdrops(scene, target, {}, &blurred_rows);
    for (8..12) |x| try testing.expect(texels[8 * 32 + x][0] > 64 and texels[8 * 32 + x][0] < 192);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, texels[1 * 32 + 1]);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, texels[8 * 32 + 1]);

    reference.clear(target, black);
    reference.drawSceneBlurringBackdrops(scene, target, {}, blurred_rows[0..4]);
    try testing.expectEqual([4]u8{ 0, 0, 0, 255 }, texels[8 * 32 + 5]);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, texels[8 * 32 + 9]);
}

test "a wide backdrop blur, drawn from a reduced copy, is the Gaussian of its radius with the region's edges extended" {
    const Blurred = zui.Context(.{ .commands = .initOne(.backdrop_blur), .limits = .{ .max_elements = 8 } }).RenderCommand;
    const width = 160;
    const height = 24;
    var builder: zui_draw.SceneBuilder(Blurred) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    const texels = try testing.allocator.create([width * height][4]u8);
    defer testing.allocator.destroy(texels);
    const blurred_rows = try testing.allocator.create([width * height]reference.BlurredTexel);
    defer testing.allocator.destroy(blurred_rows);
    const target: reference.SdrTarget = .{ .texels = texels, .width = width, .height = height };
    for ([_]f32{ 8, 13, 16, 30, 70 }) |radius| {
        const white_from = 70;
        builder.build(&.{
            command(Blurred, rect(white_from, 0, width - white_from, height), .{ .rectangle = .{ .color = white, .corner_radius = .zero } }),
            command(Blurred, rect(0, 0, width, height), .{ .backdrop_blur = .{ .radius = radius, .tint = .transparent } }),
        }, &.{}, .{ .now = .zero, .viewport = .{ width, height } }, &fonts, .{ .backdrop_blurs = true });
        reference.clear(target, black);
        reference.drawSceneBlurringBackdrops(builder.scene(), target, {}, blurred_rows);
        for (0..width) |x| {
            var covered: f32 = 0;
            var total: f32 = 0;
            for (0..1001) |step| {
                const distance = @as(f32, @floatFromInt(step)) - 500;
                const weight = @exp(-distance * distance / (2 * radius * radius));
                total += weight;
                if (@as(f32, @floatFromInt(x)) + distance >= white_from) covered += weight;
            }
            try testing.expectApproxEqAbs(255 * covered / total, @as(f32, @floatFromInt(target.texel(@intCast(x), height / 2)[0])), 1.5);
        }
    }
}

test "a half-float target keeps a color past SDR white, and an SDR one holds it as white" {
    const hdr_white: zui.ExtendedColor = .linear(4, 4, 4, 1);
    const commands = [_]ExtendedCommand{command(ExtendedCommand, rect(0, 0, 4, 4), .{ .rectangle = .{ .color = hdr_white, .corner_radius = .zero } })};
    var half_float: Drawing(ExtendedCommand, .scrgb_fp16) = try .init(.{ 4, 4 }, 1);
    defer half_float.deinit();
    try half_float.draw(&commands, .{ 4, 4 }, 1, zui.ExtendedColor.black);
    const texel = half_float.texel(1, 1);
    try testing.expectApproxEqAbs(reference.encode(4), @as(f32, texel[0]), 1e-2);
    try testing.expectApproxEqAbs(4, reference.decode(texel[0]), 2e-2);
    var sdr: Drawing(ExtendedCommand, .sdr) = try .init(.{ 4, 4 }, 1);
    defer sdr.deinit();
    try sdr.draw(&commands, .{ 4, 4 }, 1, zui.ExtendedColor.black);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, sdr.texel(1, 1));
}

fn everyKind(comptime RenderCommand: type, picture: Image) [24]RenderCommand {
    const Color = @FieldType(RenderCommand.Rectangle, "color");
    const P = RenderCommand.Payload;
    const c = struct {
        fn of(hex: u32) Color {
            return .rgba(hex);
        }
    }.of;
    const turn: zui.Transform = .{ .rotation = 0.3, .scale = .{ 1.25, 0.75 } };
    return .{
        command(RenderCommand, rect(0, 0, 160, 120), P{ .rectangle = .{ .color = c(0x203040ff), .corner_radius = .zero } }),
        command(RenderCommand, rect(4, 4, 30, 24), P{ .rectangle = .{ .color = c(0xff3020ff), .corner_radius = .all(9), .corner_shape = .round } }),
        command(RenderCommand, rect(38, 4, 30, 24), P{ .rectangle = .{ .color = c(0x20ff30ff), .corner_radius = .all(9), .corner_shape = .continuous } }),
        command(RenderCommand, rect(72, 4, 30, 24), P{ .rectangle = .{ .color = c(0x3020ffff), .corner_radius = .{ .top_left = 9, .top_right = 2, .bottom_right = 0, .bottom_left = 5 }, .corner_shape = .chamfer } }),
        command(RenderCommand, rect(106, 4.3, 30.6, 24), P{ .border = .{ .color = c(0xffcc00ff), .widths = .{ .left = 1, .top = 2.5, .right = 0.5, .bottom = 4 }, .corner_radius = .all(7) } }),
        command(RenderCommand, rect(4, 32, 60, 20), P{ .gradient = .{ .from = c(0xff0000ff), .to = c(0x0000ff80), .angle = 0.6, .corner_radius = .all(4) } }),
        command(RenderCommand, rect(68, 34, 80, 16), P{ .text = .{ .content = "Hxgy 0.5", .style = .{ .size = 11, .color = c(0xffffffff) }, .line = 0 } }),
        command(RenderCommand, rect(4, 56, 28, 22), P{ .image = .{ .handle = picture, .tint = c(0xffe0c0ff), .corner_radius = .all(6), .corner_shape = .continuous } }),
        command(RenderCommand, rect(40, 58, 24, 18), P{ .shadow = .{ .color = c(0x000000c0), .offset = .{ 3, 4 }, .blur = 6, .spread = 1, .corner_radius = .all(5) } }),
        command(RenderCommand, rect(40, 58, 24, 18), P{ .rectangle = .{ .color = c(0xf0f0f0ff), .corner_radius = .all(5) } }),
        command(RenderCommand, rect(70, 58, 24, 18), P{ .shadow = .{ .color = c(0x00ff00a0), .offset = .{ 2, 2 }, .corner_radius = .all(3), .corner_shape = .chamfer } }),
        command(RenderCommand, rect(100, 56, 50, 30), P{ .clip_begin = rect(100, 56, 50, 30) }),
        command(RenderCommand, rect(90, 50, 40, 40), P{ .rectangle = .{ .color = c(0xff00ff90), .corner_radius = .all(20) } }),
        command(RenderCommand, rect(115, 60, 50, 20), P{ .clip_begin = rect(115, 60, 50, 20) }),
        command(RenderCommand, rect(100, 56, 60, 40), P{ .rectangle = .{ .color = c(0x00ffff70), .corner_radius = .zero } }),
        command(RenderCommand, .{}, .clip_end),
        command(RenderCommand, .{}, .clip_end),
        command(RenderCommand, rect(20, 84, 60, 28), P{ .transform_begin = turn }),
        command(RenderCommand, rect(24, 88, 52, 20), P{ .rectangle = .{ .color = c(0xffa040ff), .corner_radius = .all(6) } }),
        command(RenderCommand, rect(30, 92, 30, 12), P{ .clip_begin = rect(30, 92, 30, 12) }),
        command(RenderCommand, rect(20, 84, 60, 28), P{ .border = .{ .color = c(0x101010ff), .widths = .all(1), .corner_radius = .all(3), .corner_shape = .chamfer } }),
        command(RenderCommand, .{}, .clip_end),
        command(RenderCommand, .{}, .transform_end),
        command(RenderCommand, rect(96, 92, 60, 24), P{ .text = .{ .content = "Wq", .style = .{ .size = 17, .color = c(0x40c0ffd0) }, .line = 0 } }),
    };
}

/// The color cube's eight corners and a grey; four are translucent.
const color_cube_texels = [_][4]u8{
    .{ 255, 0, 0, 255 },   .{ 0, 255, 0, 128 },     .{ 0, 0, 255, 255 },
    .{ 255, 255, 0, 64 },  .{ 255, 255, 255, 255 }, .{ 0, 255, 255, 0 },
    .{ 255, 0, 255, 255 }, .{ 0, 0, 0, 200 },       .{ 128, 128, 128, 255 },
};
const color_cube_image: Image = .{ .width = 3, .height = 3, .texels = &color_cube_texels };

fn everyKindHash(comptime Color: type, comptime format: zui.OutputFormat, scale: f32) !u64 {
    const RenderCommand = ReferenceContext(Color).RenderCommand;
    const commands = everyKind(RenderCommand, color_cube_image);
    const viewport: [2]f32 = .{ 160, 120 };
    var drawing: Drawing(RenderCommand, format) = try .init(viewport, scale);
    defer drawing.deinit();
    try drawing.draw(&commands, viewport, scale, Color.transparent);
    return reference.texelHash(drawing.target);
}

test "one of every kind draws the same pixels, bit for bit, in every optimize mode and on every target" {
    const drawn = [_]u64{
        try everyKindHash(zui.Color, .sdr, 1),
        try everyKindHash(zui.Color, .sdr, 1.25),
        try everyKindHash(zui.Color, .scrgb_fp16, 1.5),
        try everyKindHash(zui.ExtendedColor, .scrgb_fp16, 2),
        try everyKindHash(zui.ExtendedColor, .sdr, 1),
    };
    const approved = [_]u64{ 6950743644950087602, 12318147222261302690, 4287067399134730787, 10034935183438471016, 14320138905611650974 };
    testing.expectEqualSlices(u64, &approved, &drawn) catch |err| {
        std.debug.print("the reference drew one of every kind differently: Color into .sdr at 1 and 1.25, into .scrgb_fp16 at 1.5; ExtendedColor into .scrgb_fp16 at 2 and .sdr at 1\n", .{});
        return err;
    };
}

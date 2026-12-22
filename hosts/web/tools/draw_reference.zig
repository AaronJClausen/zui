const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const tour_session = @import("tour_session");
const image_frame = @import("image_frame");
const test_card = @import("zui_test_card");
const test_card_headless = @import("test_card_headless");
const zui_webgl = @import("zui_webgl");
const kit = tour_session.kit;
const Ui = kit.Ui;
const Command = Ui.RenderCommand;

const not_drawn = 255;

fn isDrawnInBrowser(command: Command, draws_text: bool) bool {
    return switch (command.payload) {
        .rectangle, .border, .gradient, .shadow, .backdrop_blur, .material, .clip_begin, .clip_end, .transform_begin, .transform_end => true,
        .text => draws_text,
        // The tour made the textures its images and streams name, and the client has none of them.
        .image, .stream => false,
    };
}

const Drawn = enum { @"with-text", @"without-text", @"image-frame", @"test-card" };

const FrameHeading = struct {
    number: u32,
    name: []const u8,
    regions_innermost_first: []const Region = &.{},

    const Region = struct {
        name: []const u8,
        rect: zui.Rect,

        fn isSmaller(_: void, region: Region, other: Region) bool {
            return region.rect.width * region.rect.height < other.rect.width * other.rect.height;
        }
    };
};

const NoImages = struct {
    pub fn imageOf(_: NoImages, _: anytype) zui_draw.reference.Image {
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};

const ImageFrameImages = struct {
    pub fn imageOf(_: ImageFrameImages, _: anytype) zui_draw.reference.Image {
        return .{ .width = image_frame.image_size[0], .height = image_frame.image_size[1], .texels = &image_frame.texels };
    }
};

const Drawing = struct {
    gpa: std.mem.Allocator,
    out: *std.Io.Writer,
    texels: std.ArrayList([4]u8) = .empty,
    blurred_rows: std.ArrayList(zui_draw.reference.BlurredTexel) = .empty,
    kinds: std.ArrayList(zui_draw.reference.PixelKinds) = .empty,
    row_bytes: std.ArrayList(u8) = .empty,

    fn deinit(drawing: *Drawing) void {
        drawing.texels.deinit(drawing.gpa);
        drawing.blurred_rows.deinit(drawing.gpa);
        drawing.kinds.deinit(drawing.gpa);
        drawing.row_bytes.deinit(drawing.gpa);
    }

    fn writeKinds(drawing: *Drawing) !void {
        const out = drawing.out;
        const pixel_kinds = comptime std.enums.values(zui_testing.PixelKind);
        try out.writeByte(not_drawn);
        try out.writeByte(pixel_kinds.len);
        for (pixel_kinds) |kind| {
            try out.writeByte(zui_testing.reference_tolerances.get(kind));
            try drawing.writeName(@tagName(kind));
        }
    }

    fn writeName(drawing: *Drawing, name: []const u8) !void {
        try drawing.out.writeByte(@intCast(name.len));
        try drawing.out.writeAll(name);
    }

    fn writeHeading(drawing: *Drawing, heading: FrameHeading) !void {
        const out = drawing.out;
        try out.writeInt(u32, heading.number, .little);
        try drawing.writeName(heading.name);
        try out.writeByte(@intCast(heading.regions_innermost_first.len));
        for (heading.regions_innermost_first) |region| {
            try drawing.writeName(region.name);
            const rect = region.rect;
            for ([_]f32{ rect.x, rect.y, rect.x + rect.width, rect.y + rect.height }) |edge| try out.writeInt(u32, @bitCast(edge), .little);
        }
    }

    fn writeFrame(drawing: *Drawing, heading: FrameHeading, scene: anytype, images: anytype) !void {
        const gpa = drawing.gpa;
        const out = drawing.out;
        try scene.diagnostics.check();
        const size = scene.target_size;
        const pixel_count = @as(usize, size[0]) * size[1];
        try drawing.texels.resize(gpa, pixel_count);
        try drawing.blurred_rows.resize(gpa, pixel_count);
        try drawing.kinds.resize(gpa, pixel_count);
        const target: zui_draw.reference.SdrTarget = .{ .texels = drawing.texels.items, .width = size[0], .height = size[1] };
        zui_draw.reference.clear(target, zui.Color.black);
        zui_draw.reference.drawSceneBlurringBackdrops(scene, target, images, drawing.blurred_rows.items);
        const map: zui_draw.reference.KindMap = .{ .kinds = drawing.kinds.items, .width = size[0], .height = size[1] };
        map.clear();
        zui_draw.reference.markKinds(scene, map, images);

        try drawing.writeHeading(heading);
        try out.writeInt(u32, size[0], .little);
        try out.writeInt(u32, size[1], .little);
        // WebGL reads the bottom row first.
        for (0..size[1]) |from_bottom| {
            const row = size[1] - 1 - from_bottom;
            try out.writeAll(std.mem.sliceAsBytes(drawing.texels.items[row * size[0] ..][0..size[0]]));
        }
        try drawing.row_bytes.resize(gpa, @as(usize, size[0]) * 2);
        for (0..size[1]) |from_bottom| {
            const row = size[1] - 1 - from_bottom;
            for (drawing.kinds.items[row * size[0] ..][0..size[0]], 0..) |drawn, column| {
                const tolerance, const topmost = toleranceAndTopmost(drawn);
                drawing.row_bytes.items[column * 2] = tolerance;
                drawing.row_bytes.items[column * 2 + 1] = topmost;
            }
            try out.writeAll(drawing.row_bytes.items);
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const gpa = init.gpa;
    const io = init.io;
    const arguments = try init.minimal.args.toSlice(arena);
    if (arguments.len < 4) return usage();
    const drawn = std.meta.stringToEnum(Drawn, arguments[3]) orelse return usage();
    const draws_stream = drawn == .@"with-text" or drawn == .@"without-text";
    if (draws_stream != (arguments.len > 4)) return usage();

    const reference_file = try std.Io.Dir.cwd().createFile(io, arguments[2], .{});
    defer reference_file.close(io);
    var reference_buffer: [64 * 1024]u8 = undefined;
    var reference_writer = reference_file.writer(io, &reference_buffer);
    var drawing: Drawing = .{ .gpa = gpa, .out = &reference_writer.interface };
    defer drawing.deinit();
    try drawing.writeKinds();
    switch (drawn) {
        .@"image-frame" => try drawImageFrame(gpa, &drawing),
        .@"test-card" => try drawTestCard(gpa, &drawing),
        .@"with-text", .@"without-text" => {
            const frame_numbers = try arena.alloc(u64, arguments.len - 4);
            for (arguments[4..], frame_numbers) |argument, *number| number.* = try std.fmt.parseInt(u64, argument, 10);
            if (!std.sort.isSorted(u64, frame_numbers, {}, std.sort.asc(u64))) return error.FrameNumbersOutOfOrder;
            const stream = try std.Io.Dir.cwd().readFileAlloc(io, arguments[1], arena, .unlimited);
            try drawStreamFrames(gpa, &drawing, stream, frame_numbers, drawn == .@"with-text");
        },
    }
    try reference_writer.interface.flush();
}

fn usage() error{UnknownArgument} {
    std.debug.print("expected <stream path> <reference path> <with-text | without-text> <frame number>..., or <stream path> <reference path> <image-frame | test-card>\n", .{});
    return error.UnknownArgument;
}

/// The reference draws a material as its fallback.
const drawn_by_page: zui_draw.Device = .{ .extended_range = false, .materials = false, .backdrop_blurs = true };

fn drawStreamFrames(gpa: std.mem.Allocator, drawing: *Drawing, stream: []const u8, frame_numbers: []const u64, draws_text: bool) !void {
    var text: kit.Text = undefined;
    try text.init();
    defer text.deinit();
    var fonts: zui_glyphs.Fonts = .of(&text);
    var builder: zui_draw.SceneBuilder(Command) = try .init(gpa, .{});
    defer builder.deinit(gpa);
    var decoder: zui_wire.Decoder(Ui) = try .init(gpa, .of(Ui));
    defer decoder.deinit(gpa);
    const kept = try gpa.alloc(Command, Ui.limits.max_render_commands);
    defer gpa.free(kept);

    var reader: std.Io.Reader = .fixed(stream);
    try zui_wire.readHeader(&reader, null);
    var next_number: usize = 0;
    while (next_number < frame_numbers.len) {
        const message = try decoder.next(&reader) orelse return error.FrameMissing;
        const frame = switch (message) {
            .frame => |frame| frame,
            .record => return error.UnexpectedRecord,
        };
        if (frame.number != frame_numbers[next_number]) continue;
        next_number += 1;

        var kept_count: usize = 0;
        for (frame.commands()) |command| if (isDrawnInBrowser(command, draws_text)) {
            kept[kept_count] = command;
            kept_count += 1;
        };
        builder.build(kept[0..kept_count], frame.textDecorations(), frame.params, &fonts, drawn_by_page);
        var name_buffer: [32]u8 = undefined;
        try drawing.writeFrame(.{ .number = @intCast(frame.number), .name = try std.fmt.bufPrint(&name_buffer, "frame {d}", .{frame.number}) }, builder.scene(), NoImages{});
    }
}

fn drawImageFrame(gpa: std.mem.Allocator, drawing: *Drawing) !void {
    var ui: image_frame.ImageUi = try .init(gpa, .failing);
    defer ui.deinit(gpa);
    const frame = image_frame.declare(&ui, .{ .texture = @enumFromInt(0), .size = image_frame.image_size });
    defer ui.release(frame);
    var builder: zui_draw.SceneBuilder(image_frame.ImageUi.RenderCommand) = try .init(gpa, .{});
    defer builder.deinit(gpa);
    var no_fonts: zui_glyphs.Fonts = .none;
    builder.build(frame.commands(), frame.textDecorations(), frame.params, &no_fonts, .{ .extended_range = false });
    try drawing.writeFrame(.{ .number = 0, .name = "the frame" }, builder.scene(), ImageFrameImages{});
}

fn drawTestCard(gpa: std.mem.Allocator, drawing: *Drawing) !void {
    const Card = test_card_headless.Harness(zui_webgl.Renderer);
    var card: Card = .{};
    try card.init(gpa, .failing);
    defer card.deinit();
    var fonts: zui_glyphs.Fonts = .of(&card.text);
    var builder: zui_draw.SceneBuilder(Card.Ui.RenderCommand) = try .init(gpa, .{});
    defer builder.deinit(gpa);
    for (std.enums.values(test_card.Scene)) |scene| {
        const frame = card.heldFrame(scene);
        defer card.ui.release(frame);
        try frame.diagnostics.check();

        const card_regions = comptime std.enums.values(test_card.Region);
        var regions: [card_regions.len]FrameHeading.Region = undefined;
        for (&regions, card_regions) |*region, card_region| {
            region.* = .{ .name = card_region.idName(), .rect = frame.rectOf(card_region.id()) orelse return error.RegionMissing };
        }
        std.mem.sort(FrameHeading.Region, &regions, {}, FrameHeading.Region.isSmaller);

        builder.build(frame.commands(), frame.textDecorations(), frame.params, &fonts, drawn_by_page);
        var name_buffer: [32]u8 = undefined;
        const name = try std.fmt.bufPrint(&name_buffer, "the {t} scene", .{scene});
        try drawing.writeFrame(.{ .number = @intFromEnum(scene), .name = name, .regions_innermost_first = &regions }, builder.scene(), NoImages{});
    }
}

fn toleranceAndTopmost(drawn: zui_draw.reference.PixelKinds) struct { u8, u8 } {
    if (drawn.isEmpty()) return .{ not_drawn, 0 };
    const kinds, const topmost = zui_testing.kindsOf(drawn);
    return .{ zui_testing.toleranceOf(kinds), @intFromEnum(topmost) };
}

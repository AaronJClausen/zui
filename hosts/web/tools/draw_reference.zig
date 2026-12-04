//! ```sh
//! draw-reference <stream path> <reference path> <with-text | without-text> <frame number>...
//! draw-reference <stream path> <reference path> image-frame
//! ```
//! Draws each frame named with the CPU reference, keeping only the
//! commands the browser's client draws, and its text only `with-text`, in
//! the fonts the tour added; or, for `image-frame`, `image_frame`'s frame
//! alone, as frame 0, its image's texels `image_frame.texels`. A backdrop
//! blur blurs what lies beneath it, as the browser's renderer does. It
//! writes, little-endian, the kinds of primitive the renderer suite's
//! tolerances name: their count (u8), and for each its tolerance in 8-bit
//! levels (u8) and its name's length (u8) and bytes; then for each frame
//! its number (u64), its width and height in pixels (u32 each), its RGBA
//! pixels, and for each pixel the tolerance of the kinds that drew it
//! (u8), 255 where nothing did, and the index of the kind drawn last (u8).
//! Rows are bottom first, as WebGL reads them back.

const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const tour_session = @import("tour_session");
const image_frame = @import("image_frame");
const kit = tour_session.kit;
const Ui = kit.Ui;
const Command = Ui.RenderCommand;

const not_drawn = 255;

/// What the browser's client draws of the tour's stream: every command
/// but the images, which name textures the tour made and the client did not.
fn isDrawnInBrowser(command: Command, draws_text: bool) bool {
    return switch (command.payload) {
        .rectangle, .border, .gradient, .shadow, .backdrop_blur, .material, .clip_begin, .clip_end, .transform_begin, .transform_end => true,
        .text => draws_text,
        .image => false,
    };
}

const Drawn = enum { @"with-text", @"without-text", @"image-frame" };

const NoImages = struct {
    pub fn imageOf(_: NoImages, _: anytype) zui_draw.reference.Image {
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};

/// `image_frame`'s one image, whatever its handle.
const ImageFrameImages = struct {
    pub fn imageOf(_: ImageFrameImages, _: anytype) zui_draw.reference.Image {
        return .{ .width = image_frame.image_size[0], .height = image_frame.image_size[1], .texels = &image_frame.texels };
    }
};

/// Where each frame is drawn, and what each of its pixels was drawn by.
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
        try out.writeByte(pixel_kinds.len);
        for (pixel_kinds) |kind| {
            try out.writeByte(zui_testing.reference_tolerances.get(kind));
            try out.writeByte(@intCast(@tagName(kind).len));
            try out.writeAll(@tagName(kind));
        }
    }

    fn writeFrame(drawing: *Drawing, number: u64, scene: anytype, images: anytype) !void {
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

        try out.writeInt(u64, number, .little);
        try out.writeInt(u32, size[0], .little);
        try out.writeInt(u32, size[1], .little);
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
    if ((drawn == .@"image-frame") != (arguments.len == 4)) return usage();

    const reference_file = try std.Io.Dir.cwd().createFile(io, arguments[2], .{});
    defer reference_file.close(io);
    var reference_buffer: [64 * 1024]u8 = undefined;
    var reference_writer = reference_file.writer(io, &reference_buffer);
    var drawing: Drawing = .{ .gpa = gpa, .out = &reference_writer.interface };
    defer drawing.deinit();
    try drawing.writeKinds();
    switch (drawn) {
        .@"image-frame" => try drawImageFrame(gpa, &drawing),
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
    std.debug.print("expected <stream path> <reference path> <with-text | without-text> <frame number>..., or <stream path> <reference path> image-frame\n", .{});
    return error.UnknownArgument;
}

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
        builder.build(kept[0..kept_count], frame.params, &fonts, .{ .extended_range = false, .materials = false, .backdrop_blurs = true });
        try drawing.writeFrame(frame.number, builder.scene(), NoImages{});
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
    builder.build(frame.commands(), frame.params, &no_fonts, .{ .extended_range = false });
    try drawing.writeFrame(0, builder.scene(), ImageFrameImages{});
}

fn toleranceAndTopmost(drawn: zui_draw.reference.PixelKinds) struct { u8, u8 } {
    if (drawn.isEmpty()) return .{ not_drawn, 0 };
    const kinds, const topmost = zui_testing.kindsOf(drawn);
    return .{ zui_testing.toleranceOf(kinds), @intFromEnum(topmost) };
}

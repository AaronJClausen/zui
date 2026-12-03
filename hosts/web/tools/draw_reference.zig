//! ```sh
//! draw-reference <stream path> <reference path> <with-text | without-text> <frame number>...
//! ```
//! Draws each frame named with the CPU reference, keeping only the
//! commands the browser's client draws, and its text only `with-text`, in
//! the fonts the tour added. It writes, little-endian, the kinds of
//! primitive the renderer suite's tolerances name: their count (u8), and
//! for each its tolerance in 8-bit levels (u8) and its name's length (u8)
//! and bytes; then for each frame its number (u64), its width and height
//! in pixels (u32 each), its RGBA pixels, and for each pixel the tolerance
//! of the kinds that drew it (u8), 255 where nothing did, and the index of
//! the kind drawn last (u8). Rows are bottom first, as WebGL reads them
//! back. A backdrop blur's region is not compared: the browser blurs what
//! lies beneath it, and the reference draws its tint alone.

const std = @import("std");
const zui = @import("zui");
const zui_wire = @import("zui_wire");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const tour_session = @import("tour_session");
const kit = tour_session.kit;
const Ui = kit.Ui;
const Command = Ui.RenderCommand;

const not_drawn = 255;

/// What the browser's client draws so far.
fn isDrawnInBrowser(command: Command, draws_text: bool) bool {
    return switch (command.payload) {
        .rectangle, .border, .gradient, .shadow, .backdrop_blur, .material, .clip_begin, .clip_end, .transform_begin, .transform_end => true,
        .text => draws_text,
        .image => false,
    };
}

const TextChoice = enum { @"with-text", @"without-text" };

/// The frames' images, which the browser's client does not draw yet.
const NoImages = struct {
    pub fn imageOf(_: NoImages, _: anytype) zui_draw.reference.Image {
        return .{ .width = 0, .height = 0, .texels = &.{} };
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const gpa = init.gpa;
    const io = init.io;
    const arguments = try init.minimal.args.toSlice(arena);
    if (arguments.len < 5) {
        std.debug.print("expected <stream path> <reference path> <with-text | without-text> <frame number>...\n", .{});
        return error.UnknownArgument;
    }
    const text_choice = std.meta.stringToEnum(TextChoice, arguments[3]) orelse return error.UnknownArgument;
    const draws_text = text_choice == .@"with-text";
    const frame_numbers = try arena.alloc(u64, arguments.len - 4);
    for (arguments[4..], frame_numbers) |argument, *number| number.* = try std.fmt.parseInt(u64, argument, 10);
    if (!std.sort.isSorted(u64, frame_numbers, {}, std.sort.asc(u64))) return error.FrameNumbersOutOfOrder;
    const stream = try std.Io.Dir.cwd().readFileAlloc(io, arguments[1], arena, .unlimited);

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
    var texels: std.ArrayList([4]u8) = .empty;
    defer texels.deinit(gpa);
    var kinds: std.ArrayList(zui_draw.reference.PixelKinds) = .empty;
    defer kinds.deinit(gpa);
    var row_bytes: std.ArrayList(u8) = .empty;
    defer row_bytes.deinit(gpa);

    const reference_file = try std.Io.Dir.cwd().createFile(io, arguments[2], .{});
    defer reference_file.close(io);
    var reference_buffer: [64 * 1024]u8 = undefined;
    var reference_writer = reference_file.writer(io, &reference_buffer);
    const out = &reference_writer.interface;
    const pixel_kinds = comptime std.enums.values(zui_testing.PixelKind);
    try out.writeByte(pixel_kinds.len);
    for (pixel_kinds) |kind| {
        try out.writeByte(zui_testing.reference_tolerances.get(kind));
        try out.writeByte(@intCast(@tagName(kind).len));
        try out.writeAll(@tagName(kind));
    }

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
        const scene = builder.scene();
        try scene.diagnostics.check();
        const size = scene.target_size;
        const pixel_count = @as(usize, size[0]) * size[1];
        try texels.resize(gpa, pixel_count);
        try kinds.resize(gpa, pixel_count);
        const target: zui_draw.reference.SdrTarget = .{ .texels = texels.items, .width = size[0], .height = size[1] };
        zui_draw.reference.clear(target, zui.Color.black);
        zui_draw.reference.drawScene(scene, target, NoImages{});
        const map: zui_draw.reference.KindMap = .{ .kinds = kinds.items, .width = size[0], .height = size[1] };
        map.clear();
        zui_draw.reference.markKinds(scene, map, NoImages{});
        for (scene.batches) |batch| {
            if (batch.backdrop_blur_command == null or batch.primitive_count == 0) continue;
            leaveOutBlurredRegion(scene, &scene.primitives[batch.first_primitive], map);
        }

        try out.writeInt(u64, frame.number, .little);
        try out.writeInt(u32, size[0], .little);
        try out.writeInt(u32, size[1], .little);
        for (0..size[1]) |from_bottom| {
            const row = size[1] - 1 - from_bottom;
            try out.writeAll(std.mem.sliceAsBytes(texels.items[row * size[0] ..][0..size[0]]));
        }
        try row_bytes.resize(gpa, @as(usize, size[0]) * 2);
        for (0..size[1]) |from_bottom| {
            const row = size[1] - 1 - from_bottom;
            for (kinds.items[row * size[0] ..][0..size[0]], 0..) |drawn, column| {
                const tolerance, const topmost = toleranceAndTopmost(drawn);
                row_bytes.items[column * 2] = tolerance;
                row_bytes.items[column * 2 + 1] = topmost;
            }
            try out.writeAll(row_bytes.items);
        }
    }
    try out.flush();
}

/// The pixels the browser blurs beneath `tint`, as its renderer finds them.
fn leaveOutBlurredRegion(scene: anytype, tint: anytype, map: zui_draw.reference.KindMap) void {
    const bounds = tint.rectangle.bounds;
    const device = if (tint.header.transform == 0)
        bounds
    else
        zui_draw.deviceBoundingBox(bounds, scene.transforms[tint.header.transform].to_device);
    const width: f32 = @floatFromInt(map.width);
    const height: f32 = @floatFromInt(map.height);
    const left: u32 = @intFromFloat(std.math.clamp(@floor(device[0]), 0, width));
    const top: u32 = @intFromFloat(std.math.clamp(@floor(device[1]), 0, height));
    const right: u32 = @intFromFloat(std.math.clamp(@ceil(device[2]), 0, width));
    const bottom: u32 = @intFromFloat(std.math.clamp(@ceil(device[3]), 0, height));
    for (top..bottom) |row| @memset(map.kinds[row * map.width ..][left..right], .none);
}

fn toleranceAndTopmost(drawn: zui_draw.reference.PixelKinds) struct { u8, u8 } {
    if (drawn.isEmpty()) return .{ not_drawn, 0 };
    const kinds, const topmost = zui_testing.kindsOf(drawn);
    return .{ zui_testing.toleranceOf(kinds), @intFromEnum(topmost) };
}

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_gpu = @import("zui_gpu");
const gdi = @import("gdi.zig");
const PixelLayout = @import("pixel_layout.zig").PixelLayout;
const PresentedPixels = @import("pixel_layout.zig").PresentedPixels;
const ServerFormats = @import("x11.zig").ServerFormats;
const RendererWith = @import("renderer.zig").RendererWith;
const Renderer = @import("renderer.zig").Renderer;
const StreamRefusal = @import("renderer.zig").StreamRefusal;
const ImageTable = @import("image_table.zig").ImageTable;

const testing = std.testing;
const is_windows = builtin.os.tag == .windows;

const SmallRenderer = RendererWith(.{ .target_size_limit = .{ 64, 48 }, .images = .{ .count = 4, .texels = 64 }, .streams = .{ .count = 1, .texels = 256 } });
const Ui = zui.Context(.{
    .Text = zui_testing.FixedMetricsText(u16),
    .commands = SmallRenderer.zui_commands,
    .ImageHandle = SmallRenderer.ImageHandle,
    .extended_color = true,
    .Color = zui.ExtendedColor,
});

fn solidRgba(comptime count: usize, texel: [4]u8) [count * 4]u8 {
    var rgba: [count * 4]u8 = undefined;
    for (0..count) |index| rgba[index * 4 ..][0..4].* = texel;
    return rgba;
}

test "the image table keeps each image's pixels in the first run of texels that fits, and reuses what an image destroyed freed" {
    var table: ImageTable = try .init(testing.allocator, .{ .count = 3, .texels = 16 });
    defer table.deinit(testing.allocator);
    const red = try table.make(.{ .size = .{ 2, 2 }, .rgba = &solidRgba(4, .{ 255, 0, 0, 255 }) });
    const green = try table.make(.{ .size = .{ 4, 2 }, .rgba = &solidRgba(8, .{ 0, 255, 0, 255 }) });
    try testing.expectError(error.CapacityExceeded, table.make(.{ .size = .{ 3, 2 }, .rgba = &solidRgba(6, .{ 0, 0, 255, 255 }) }));
    table.destroy(red);
    const blue = try table.make(.{ .size = .{ 2, 1 }, .rgba = &solidRgba(2, .{ 0, 0, 255, 255 }) });
    try testing.expectEqual(red.texture, blue.texture);
    try testing.expectEqual([4]u8{ 0, 0, 255, 255 }, table.imageOf(blue).texels[1]);
    try testing.expectEqual([4]u8{ 0, 255, 0, 255 }, table.imageOf(green).texels[7]);
    try testing.expectEqual(2, table.liveCount());

    try table.update(green, .{ .x = 1, .y = 1, .width = 2, .height = 1 }, &solidRgba(2, .{ 9, 9, 9, 9 }));
    const updated = table.imageOf(green);
    try testing.expectEqual([4]u8{ 0, 255, 0, 255 }, updated.texels[4]);
    try testing.expectEqual([4]u8{ 9, 9, 9, 9 }, updated.texels[5]);
    try testing.expectEqual([4]u8{ 9, 9, 9, 9 }, updated.texels[6]);
    try testing.expectEqual([4]u8{ 0, 255, 0, 255 }, updated.texels[7]);
}

test "an image destroyed, or a handle the table never made, draws as one transparent texel and is not updated" {
    var table: ImageTable = try .init(testing.allocator, .{ .count = 2, .texels = 8 });
    defer table.deinit(testing.allocator);
    const image = try table.make(.{ .size = .{ 2, 2 }, .rgba = &solidRgba(4, .{ 1, 2, 3, 4 }) });
    table.destroy(image);
    table.destroy(image);
    const stale = table.imageOf(image);
    try testing.expectEqual(1, stale.width);
    try testing.expectEqual([4]u8{ 0, 0, 0, 0 }, stale.texels[0]);
    try testing.expectError(error.UnknownImage, table.update(image, .whole(.{ 2, 2 }), &solidRgba(4, .{ 0, 0, 0, 0 })));
    const never_made: zui_gpu.Image = .{ .texture = @enumFromInt(7), .size = .{ 1, 1 } };
    try testing.expectEqual(1, table.imageOf(never_made).width);
    try testing.expectEqual(0, table.liveCount());
}

test "every slot taken is a capacity exceeded, and so is an image larger than every texel" {
    var table: ImageTable = try .init(testing.allocator, .{ .count = 1, .texels = 4 });
    defer table.deinit(testing.allocator);
    try testing.expectError(error.CapacityExceeded, table.make(.{ .size = .{ 5, 1 }, .rgba = &solidRgba(5, .{ 0, 0, 0, 0 }) }));
    _ = try table.make(.{ .size = .{ 1, 1 }, .rgba = &solidRgba(1, .{ 0, 0, 0, 0 }) });
    try testing.expectError(error.CapacityExceeded, table.make(.{ .size = .{ 1, 1 }, .rgba = &solidRgba(1, .{ 0, 0, 0, 0 }) }));
}

/// A frame of `size` with an 8 by 8 `image` 4 pixels in from its top-left.
fn declareImageFrame(ui: *Ui, size: [2]u32, image: zui_gpu.Image) *const Ui.Frame {
    const width: f32 = @floatFromInt(size[0]);
    const height: f32 = @floatFromInt(size[1]);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ width, height } } });
    ui.open(.{ .layout = .{ .sizing = .{ .width = .fixed(width), .height = .fixed(height) }, .padding = .all(4) } });
    ui.image(.{ .handle = image }, .{ .layout = .{ .sizing = .{ .width = .fixed(8), .height = .fixed(8) } } });
    ui.close();
    return ui.endFrame();
}

test "a frame drawn offscreen draws the renderer's images and its clear color, allocating nothing after init" {
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: SmallRenderer = undefined;
    try renderer.init(.{ .gpa = failing.allocator(), .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    const allocations_at_init = failing.allocations;
    renderer.clear_color = .rgb(0x203040);

    var measuring: zui_testing.FixedMetricsText(u16) = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &measuring);
    defer ui.deinit(testing.allocator);
    const orange = try renderer.makeImage(.{ .size = .{ 2, 2 }, .rgba = &solidRgba(4, .{ 255, 128, 0, 255 }) });
    for ([_][2]u32{ .{ 32, 24 }, .{ 64, 48 }, .{ 16, 16 } }) |size| {
        const frame = declareImageFrame(&ui, size, orange);
        defer ui.release(frame);
        try renderer.zuiSubmit(.offscreen(.{ .pixel_size = size }), frame);
        try renderer.diagnostics.check();
        try testing.expectEqual(size, renderer.drawnSize());
        try testing.expectEqual(zui.Color.rgb(0x203040), renderer.pixel(0, 0));
        try testing.expectEqual(zui.Color.rgb(0xff8000), renderer.pixel(6, 6));
    }
    renderer.destroyImage(orange);
    try testing.expectEqual(allocations_at_init, failing.allocations);
}

/// Finishes one frame of one color, then holds another until told to stop.
const StallingProducer = struct {
    producer: zui.StreamProducer,
    stalled: std.atomic.Value(bool) = .init(false),
    stopping: std.atomic.Value(bool) = .init(false),
    was_refused_a_second_frame: bool = false,

    fn run(self: *StallingProducer) void {
        const first = self.producer.acquire().?;
        @memcpy(first.pixels.bytes, &solidRgba(64, .{ 255, 128, 0, 255 }));
        self.producer.finish(first, .{ 8, 8 });
        _ = self.producer.acquire().?;
        self.was_refused_a_second_frame = self.producer.acquire() == null;
        self.stalled.store(true, .release);
        while (!self.stopping.load(.acquire)) std.atomic.spinLoopHint();
    }
};

test "a producer thread that stalls leaves the element on its last frame, waited for by no call and allocating nothing" {
    if (builtin.single_threaded) return error.SkipZigTest;
    const StreamUi = zui.Context(.{ .commands = SmallRenderer.zui_commands, .ImageHandle = SmallRenderer.ImageHandle, .stream_paths = SmallRenderer.zui_stream_paths });
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: SmallRenderer = undefined;
    try renderer.init(.{ .gpa = failing.allocator(), .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    const allocations_at_init = failing.allocations;
    var ui: StreamUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);

    const stream = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 2 });
    var stalling: StallingProducer = .{ .producer = renderer.zuiStreamProducer(stream.id) };
    const thread = try std.Thread.spawn(.{}, StallingProducer.run, .{&stalling});
    defer thread.join();
    defer stalling.stopping.store(true, .release);
    while (!stalling.stalled.load(.acquire)) std.atomic.spinLoopHint();

    // The thread stops only after these frames, so one that waited for it would never return.
    for (0..10) |_| {
        ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 16, 16 } } });
        ui.stream(.{ .handle = stream }, .{ .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } } });
        const frame = ui.endFrame();
        defer ui.release(frame);
        try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 16, 16 } }), frame);
        try testing.expectEqual(zui.Color.rgb(0xff8000), renderer.pixel(8, 8));
    }
    try testing.expect(stalling.was_refused_a_second_frame);
    try testing.expectEqual(zui.StreamReport{ .path = .pixels_copied, .reason = .cpu_producer, .frames_finished = 1, .acquires_refused = 1 }, renderer.zuiStreamReport(stream.id));
    try testing.expectEqual(allocations_at_init, failing.allocations);
}

test "a surface the renderer does not draw is refused, at init and at submit" {
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: SmallRenderer = undefined;
    var discarded: [16]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&discarded);
    try testing.expectError(error.UnsupportedSurface, renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = .cells(.main, 4, 4, &writer) }, &boxes));
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    var measuring: zui_testing.FixedMetricsText(u16) = .{};
    var ui: Ui = try .init(testing.allocator, testing.io, &measuring);
    defer ui.deinit(testing.allocator);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 16, 16 } } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.embedded(.{ .pixel_size = .{ 16, 16 } }), frame));
    try testing.expectError(error.UnsupportedSurface, renderer.zuiSubmit(.cells(.main, 4, 4, &writer), frame));
    try testing.expectError(error.OutputFormatNotReserved, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 16, 16 }, .format = .scrgb_fp16 }), frame));
    try testing.expectError(error.TargetTooLarge, renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 65, 16 } }), frame));
}

test "GDI reads the reference's pixels, alpha included, in rows from the top, at any size up to the reserved one, and leaves them as they were" {
    if (!is_windows) return error.SkipZigTest;
    var missing: gdi.Missing = undefined;
    const library = gdi.WindowLibrary.load(&missing) orelse return error.LibraryMissing;
    defer library.unload();
    const size: [2]u32 = .{ 3, 2 };
    var bitmap: MemoryBitmap = try .init(size);
    defer bitmap.deinit();
    @memset(bitmap.blue_first_texels[0..6], .{ 7, 7, 7, 7 });
    const drawn = [_][4]u8{
        .{ 255, 0, 0, 255 },  .{ 0, 128, 0, 128 }, .{ 0, 0, 255, 255 },
        .{ 10, 20, 30, 255 }, .{ 0, 0, 0, 0 },     .{ 70, 80, 90, 200 },
    };
    var presented = drawn;
    try library.writePixels(bitmap.device_context, presented[0..4], .{ 2, 2 });
    _ = memory_gdi.GdiFlush();
    try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, bitmap.blue_first_texels[3]);
    try testing.expectEqual([4]u8{ 7, 7, 7, 7 }, bitmap.blue_first_texels[5]);
    try library.writePixels(bitmap.device_context, &presented, size);
    _ = memory_gdi.GdiFlush();
    try testing.expectEqualSlices([4]u8, &drawn, &presented);
    for (drawn, bitmap.blue_first_texels[0..6]) |red_first, blue_first| {
        try testing.expectEqual([4]u8{ red_first[2], red_first[1], red_first[0], red_first[3] }, blue_first);
    }
}

/// A 32-bit bitmap GDI draws into, blue first, rows from the top.
const MemoryBitmap = struct {
    device_context: *anyopaque,
    bitmap: *anyopaque,
    blue_first_texels: [*][4]u8,

    fn init(size: [2]u32) !MemoryBitmap {
        const device_context = memory_gdi.CreateCompatibleDC(null) orelse return error.NoDeviceContext;
        errdefer _ = memory_gdi.DeleteDC(device_context);
        const info: gdi.BitmapInfoHeader = .{ .biWidth = @intCast(size[0]), .biHeight = -@as(i32, @intCast(size[1])), .biBitCount = 32, .biCompression = 0 };
        var bits: ?*anyopaque = null;
        const bitmap = memory_gdi.CreateDIBSection(device_context, &info, 0, &bits, null, 0) orelse return error.NoBitmap;
        _ = memory_gdi.SelectObject(device_context, bitmap);
        return .{ .device_context = device_context, .bitmap = bitmap, .blue_first_texels = @ptrCast(@alignCast(bits.?)) };
    }

    fn deinit(memory: *MemoryBitmap) void {
        _ = memory_gdi.DeleteDC(memory.device_context);
        _ = memory_gdi.DeleteObject(memory.bitmap);
    }
};

const memory_gdi = if (is_windows) struct {
    extern "gdi32" fn CreateCompatibleDC(device_context: ?*anyopaque) callconv(.winapi) ?*anyopaque;
    extern "gdi32" fn DeleteDC(device_context: *anyopaque) callconv(.winapi) i32;
    extern "gdi32" fn CreateDIBSection(device_context: ?*anyopaque, info: *const gdi.BitmapInfoHeader, usage: u32, bits: *?*anyopaque, section: ?*anyopaque, offset: u32) callconv(.winapi) ?*anyopaque;
    extern "gdi32" fn SelectObject(device_context: *anyopaque, object: *anyopaque) callconv(.winapi) ?*anyopaque;
    extern "gdi32" fn DeleteObject(object: *anyopaque) callconv(.winapi) i32;
    extern "gdi32" fn GdiFlush() callconv(.winapi) i32;
} else struct {};

test "the renderer presents into each kind of native window its platform has" {
    const surfaces = SmallRenderer.zui_surfaces;
    try testing.expect(surfaces.contains(.offscreen));
    try testing.expectEqual(is_windows, surfaces.contains(.win32));
    const is_linux = builtin.os.tag == .linux;
    try testing.expectEqual(is_linux, surfaces.contains(.wayland));
    try testing.expectEqual(is_linux, surfaces.contains(.x11));
}

test "a window's pixel layout writes the reference's texels as its channel masks and byte order say, and reads them back" {
    const texels = [_][4]u8{ .{ 0x11, 0x22, 0x33, 0x44 }, .{ 0xff, 0x80, 0x00, 0xc0 }, .{ 1, 2, 3, 4 }, .{ 5, 6, 7, 8 } };
    const blue_first: PixelLayout = .blue_first;
    try testing.expectEqual([4]u8{ 0x33, 0x22, 0x11, 0x44 }, blue_first.encode(texels[0]));
    try testing.expectEqual(blue_first, PixelLayout.ofMasks(0xff0000, 0x00ff00, 0x0000ff, .little).?);
    const red_first_big = PixelLayout.ofMasks(0x0000ff, 0x00ff00, 0xff0000, .big).?;
    try testing.expectEqual(@as(u5, 24), red_first_big.alpha_shift);
    try testing.expectEqual([4]u8{ 0x44, 0x33, 0x22, 0x11 }, red_first_big.encode(texels[0]));
    try testing.expectEqual(null, PixelLayout.ofMasks(0xf800, 0x07e0, 0x001f, .little));

    var bytes: [3 * 2 * 4]u8 = @splat(0xaa);
    blue_first.encodeRows(&texels, .{ 2, 2 }, &bytes, 3 * 4);
    try testing.expectEqualSlices(u8, &.{ 0xaa, 0xaa, 0xaa, 0xaa }, bytes[8..12]);
    const presented: PresentedPixels = .{ .bytes = &bytes, .size = .{ 2, 2 }, .stride = 3 * 4, .layout = blue_first, .through = .x11_shared_memory };
    for (0..2) |y| for (0..2) |x| {
        try testing.expectEqual(texels[y * 2 + x], presented.texel(@intCast(x), @intCast(y)));
    };
    red_first_big.encodeRows(&texels, .{ 2, 2 }, &bytes, 3 * 4);
    try testing.expectEqual(texels[3], (PresentedPixels{ .bytes = &bytes, .size = .{ 2, 2 }, .stride = 3 * 4, .layout = red_first_big, .through = .x11_put_image }).texel(1, 1));
}

/// An X server's connection setup: the vendor `zui`, depths 24 and 32 at
/// 32 bits a pixel and 16 at 16, and one screen with a 24-bit visual 0x21
/// and a 16-bit visual 0x22.
fn testSetup() [8 + 4 * 41]u8 {
    var setup: [8 + 4 * 41]u8 = @splat(0);
    const native = builtin.cpu.arch.endian();
    std.mem.writeInt(u16, setup[6..8], 41, native);
    std.mem.writeInt(u16, setup[24..26], 3, native);
    std.mem.writeInt(u16, setup[26..28], 0xffff, native);
    setup[28] = 1;
    setup[29] = 3;
    setup[30] = if (native == .little) 0 else 1;
    @memcpy(setup[40..43], "zui");
    const formats = [_][2]u8{ .{ 24, 32 }, .{ 32, 32 }, .{ 16, 16 } };
    for (formats, 0..) |format, index| setup[44 + index * 8 ..][0..2].* = format;
    const screen = 44 + 3 * 8;
    setup[screen + 39] = 2;
    var offset: usize = screen + 40;
    const visuals = [_]struct { depth: u8, id: u32, masks: [3]u32 }{
        .{ .depth = 24, .id = 0x21, .masks = .{ 0xff0000, 0x00ff00, 0x0000ff } },
        .{ .depth = 16, .id = 0x22, .masks = .{ 0xf800, 0x07e0, 0x001f } },
    };
    for (visuals) |visual| {
        setup[offset] = visual.depth;
        std.mem.writeInt(u16, setup[offset + 2 ..][0..2], 1, native);
        offset += 8;
        std.mem.writeInt(u32, setup[offset..][0..4], visual.id, native);
        for (visual.masks, 0..) |mask, index| std.mem.writeInt(u32, setup[offset + 8 + index * 4 ..][0..4], mask, native);
        offset += 24;
    }
    return setup;
}

test "an X server's setup says the layout of a 32-bit visual's pixels and its largest request, and no layout for any other" {
    const setup = testSetup();
    const server = ServerFormats.of(&setup);
    try testing.expectEqual(0xffff * 4, server.max_request_bytes);
    try testing.expectEqual(PixelLayout.ofMasks(0xff0000, 0x00ff00, 0x0000ff, builtin.cpu.arch.endian()).?, server.layoutOf(24, 0x21).?);
    try testing.expectEqual(null, server.layoutOf(16, 0x22));
    try testing.expectEqual(null, server.layoutOf(24, 0x99));
    try testing.expectEqual(null, ServerFormats.parse(setup[0..60]).layoutOf(24, 0x21));
}

fn paintHalves(producer: zui.StreamProducer, size: [2]u32, left: [4]u8, right: [4]u8) void {
    const frame = producer.acquire().?;
    for (0..size[1]) |row| for (0..size[0]) |column| {
        const texel = if (column < size[0] / 2) left else right;
        frame.pixels.bytes[row * frame.pixels.stride + column * 4 ..][0..4].* = texel;
    };
    producer.finish(frame, size);
}

test "a frame half its placement's size is drawn stretched over the element" {
    const StreamUi = zui.Context(.{ .commands = SmallRenderer.zui_commands, .ImageHandle = SmallRenderer.ImageHandle, .stream_paths = SmallRenderer.zui_stream_paths });
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: SmallRenderer = undefined;
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    var ui: StreamUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    const stream = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 2 });
    defer renderer.zuiDestroyStream(stream.id);
    paintHalves(renderer.zuiStreamProducer(stream.id), .{ 8, 8 }, .{ 255, 0, 0, 255 }, .{ 0, 0, 255, 255 });

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 16, 16 } } });
    ui.stream(.{ .handle = stream }, .{ .layout = .{ .sizing = .{ .width = .fixed(16), .height = .fixed(16) } } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 16, 16 } }), frame);
    try testing.expectEqual(zui.Color.rgb(0xff0000), renderer.pixel(2, 8));
    try testing.expectEqual(zui.Color.rgb(0xff0000), renderer.pixel(6, 8));
    try testing.expectEqual(zui.Color.rgb(0x0000ff), renderer.pixel(10, 8));
    try testing.expectEqual(zui.Color.rgb(0x0000ff), renderer.pixel(14, 14));
}

test "a 1920 by 1080 stream is made and shown by the renderer with its default options" {
    const DefaultUi = zui.Context(.{ .commands = Renderer.zui_commands, .ImageHandle = Renderer.ImageHandle, .stream_paths = Renderer.zui_stream_paths });
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    const renderer = try testing.allocator.create(Renderer);
    defer testing.allocator.destroy(renderer);
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    var ui: DefaultUi = try .init(testing.allocator, testing.io);
    defer ui.deinit(testing.allocator);
    const stream = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 1920, 1080 } });
    defer renderer.zuiDestroyStream(stream.id);
    paintHalves(renderer.zuiStreamProducer(stream.id), .{ 1920, 1080 }, .{ 255, 128, 0, 255 }, .{ 0, 0, 255, 255 });

    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ 32, 16 } } });
    ui.stream(.{ .handle = stream }, .{ .layout = .{ .sizing = .{ .width = .fixed(32), .height = .fixed(16) } } });
    const frame = ui.endFrame();
    defer ui.release(frame);
    try renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 32, 16 } }), frame);
    try testing.expectEqual(zui.Color.rgb(0xff8000), renderer.pixel(4, 8));
    try testing.expectEqual(zui.Color.rgb(0x0000ff), renderer.pixel(28, 8));
    try testing.expectEqual(null, renderer.lastStreamRefusal());
}

test "a stream past the texels reserved names texels, and past the longest side names side_length" {
    var boxes: zui_glyphs.testing.BoxFonts = .{};
    var renderer: SmallRenderer = undefined;
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &boxes);
    defer renderer.deinit();
    try testing.expectEqual(null, renderer.lastStreamRefusal());
    try testing.expectError(error.TooLarge, renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 16, 16 }, .ring = 2 }));
    try testing.expectEqual(StreamRefusal{ .limit = .texels, .held = 256, .needed = 512 }, renderer.lastStreamRefusal().?);
    try testing.expectError(error.TooLarge, renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 20000, 1 } }));
    try testing.expectEqual(StreamRefusal{ .limit = .side_length, .held = 16384, .needed = 20000 }, renderer.lastStreamRefusal().?);
    const fitting = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 4 });
    renderer.zuiDestroyStream(fitting.id);
}

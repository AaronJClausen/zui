const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_gl = @import("zui_gpu_gl");
const zui_gpu_vulkan = @import("zui_gpu_vulkan");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const backend_under_test = @import("backend_under_test.zig");

const testing = std.testing;
const viewport: [2]u32 = .{ 64, 48 };
const stream_size: [2]u32 = .{ 8, 8 };
const picture_size: [2]u32 = .{ 5, 3 };
/// A `.gpu` producer repeats its last column and row past the part drawn.
const extended_size: [2]u32 = .{ picture_size[0] + 1, picture_size[1] + 1 };
const longest_wait_ms = 5000;
const stall_ms = 1000;

const Recording = zui_gpu.Recording(.{ .memory_bytes = 16 << 20 });
const RecordingHoldingFullHdFrames = zui_gpu.Recording(.{ .memory_bytes = 64 << 20 });
const full_hd: [2]u32 = .{ 1920, 1080 };

const FixedWidthText = struct {
    pub fn zuiMeasure(_: *FixedWidthText, run: []const u8, key: zui.MeasureKey(u16)) [2]f32 {
        return .{ @as(f32, @floatFromInt(run.len)) * 8, key.size };
    }
};

fn PictureProducerOf(comptime Backend: type) type {
    return switch (Backend.zui_api) {
        .direct3d12 => zui_gpu_direct3d.PictureProducer,
        .vulkan => zui_gpu_vulkan.PictureProducer,
        .opengl, .opengl_es => zui_gpu_gl.PictureProducer,
        .recording => zui_gpu.RecordingPictureProducer,
        else => unreachable,
    };
}

fn texelOf(seed: u8, x: usize, y: usize) [4]u8 {
    const step: u8 = @intCast(@min(y, picture_size[1] - 1) * picture_size[0] + @min(x, picture_size[0] - 1));
    return .{ seed +% step *% 41, seed *% 3 +% step *% 17, 255 - step *% 13, 255 - step * 9 };
}

fn pictureOf(comptime size: [2]u32, seed: u8) [size[0] * size[1]][4]u8 {
    var texels: [size[0] * size[1]][4]u8 = undefined;
    for (&texels, 0..) |*texel, index| texel.* = texelOf(seed, index % size[0], index / size[0]);
    return texels;
}

fn drawPixels(producer: zui.StreamProducer, seed: u8) !void {
    const frame = producer.acquire() orelse return error.NoFrame;
    const picture = pictureOf(picture_size, seed);
    for (0..picture_size[1]) |row| {
        @memcpy(frame.pixels.bytes[row * frame.pixels.stride ..][0 .. picture_size[0] * 4], std.mem.sliceAsBytes(picture[row * picture_size[0] ..][0..picture_size[0]]));
    }
    producer.finish(frame, picture_size);
}

const CountedWakes = struct {
    count: std.atomic.Value(u32) = .init(0),

    fn waker(self: *CountedWakes) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const self: *CountedWakes = @ptrCast(@alignCast(context));
        _ = self.count.fetchAdd(1, .monotonic);
    }
};

/// A renderer on `Backend` alone, drawing one element. It stays where it
/// was initialized.
fn Fixture(comptime Backend: type, comptime streams: zui_gpu_renderer.StreamCapacities) type {
    return struct {
        const Self = @This();
        const OnBackend = zui_gpu_renderer.Renderer(.{ .backends = &.{Backend}, .streams = streams });
        const Ui = zui.Context(.{
            .Text = FixedWidthText,
            .commands = OnBackend.zui_commands,
            .corner_shapes = OnBackend.zui_corner_shapes,
            .ImageHandle = OnBackend.ImageHandle,
            .MaterialHandle = OnBackend.MaterialHandle,
            .stream_paths = OnBackend.zui_stream_paths,
            .limits = .{ .max_elements = 16 },
        });
        const Content = union(enum) { none, image: zui_gpu.Image, stream: zui.StreamHandle };
        const Pixels = [viewport[0] * viewport[1]][4]u8;

        text: FixedWidthText = .{},
        ui: Ui = undefined,
        failing_after_init: testing.FailingAllocator = undefined,
        renderer: OnBackend = .{},

        fn init(self: *Self) !void {
            self.* = .{ .failing_after_init = .init(testing.allocator, .{}) };
            self.ui = try .init(testing.allocator, testing.io, &self.text);
            errdefer self.ui.deinit(testing.allocator);
            try backend_under_test.initOrSkip(&self.renderer, self.failing_after_init.allocator(), testing.io, null, &zui_glyphs.Fonts.none);
            self.renderer.clear_color = .rgb(0x405060);
            self.failing_after_init.fail_index = self.failing_after_init.alloc_index;
        }

        fn deinit(self: *Self) void {
            self.renderer.deinit();
            self.ui.deinit(testing.allocator);
        }

        fn submit(self: *Self, content: Content) !void {
            const ui = &self.ui;
            ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ viewport[0], viewport[1] } } });
            const element: Ui.Element = .{
                .layout = .{ .sizing = .{ .width = .{ .min = 37, .max = 37 }, .height = .{ .min = 31, .max = 31 } } },
                .effects = &.{ .transform = .{ .rotation = 0.4, .scale = .{ 1.25, 1.1 } } },
            };
            ui.open(.{ .clip = .both, .layout = .{ .sizing = .{ .width = .fixed(50), .height = .fixed(40) }, .padding = .all(7) } });
            switch (content) {
                .none => {},
                .image => |image| ui.image(.{ .handle = image, .corner_radius = .all(9), .corner_shape = .continuous }, element),
                .stream => |handle| ui.stream(.{ .handle = handle, .corner_radius = .all(9), .corner_shape = .continuous }, element),
            }
            ui.close();
            const frame = ui.endFrame();
            defer ui.release(frame);
            try frame.diagnostics.check();
            try self.renderer.zuiSubmit(.offscreen(.{ .pixel_size = viewport }), frame);
            try self.renderer.diagnostics.check();
        }

        fn draw(self: *Self, content: Content) !Pixels {
            try self.submit(content);
            var pixels: Pixels = undefined;
            try self.renderer.readFrame(.main, std.mem.sliceAsBytes(&pixels));
            return pixels;
        }

        fn drawPictureAsImage(self: *Self, seed: u8) !Pixels {
            const picture = pictureOf(picture_size, seed);
            const image = try self.renderer.makeImage(.{ .size = picture_size, .rgba = std.mem.sliceAsBytes(&picture) });
            defer self.renderer.destroyImage(image);
            return self.draw(.{ .image = image });
        }

        /// Draws frames until one shows `expected`: the producer's newest frame may
        /// still be in flight on the GPU.
        fn expectShownSoon(self: *Self, stream: zui.StreamHandle, expected: *const Pixels) !void {
            var waited_ms: u32 = 0;
            while (true) : (waited_ms += 1) {
                const drawn = try self.draw(.{ .stream = stream });
                if (largestDifference(&drawn, expected) <= zui_testing.reference_tolerances.get(.image)) return;
                if (waited_ms == longest_wait_ms) return error.StreamNotDrawnAsItsImage;
                try testing.io.sleep(.fromMilliseconds(1), .awake);
            }
        }

        fn largestDifference(drawn: *const Pixels, expected: *const Pixels) u8 {
            var largest: u8 = 0;
            for (drawn, expected) |drawn_texel, expected_texel| for (drawn_texel, expected_texel) |a, b| {
                largest = @max(largest, if (a > b) a - b else b - a);
            };
            return largest;
        }
    };
}

fn DrawingThread(comptime Backend: type) type {
    return struct {
        const Self = @This();

        producer: zui.StreamProducer,
        device: zui_gpu.NativeDevice,
        seeds: []const u8,
        /// How long it holds a texture it never finishes, after the last one.
        stall_ms: u32 = 0,
        finished: std.atomic.Value(u32) = .init(0),
        allowed: std.atomic.Value(u32) = .init(0),
        stopped: std.atomic.Value(bool) = .init(false),
        failure: ?anyerror = null,

        fn run(self: *Self) void {
            self.produce() catch |err| {
                self.failure = err;
            };
            self.stopped.store(true, .release);
        }

        fn produce(self: *Self) !void {
            var pictures: PictureProducerOf(Backend) = try .init(testing.allocator, self.device, stream_size);
            defer pictures.deinit();
            for (self.seeds, 1..) |seed, count| {
                try self.waitUntilAllowed(@intCast(count));
                var frame = self.producer.acquire() orelse return error.NoFrame;
                try pictures.draw(&frame.texture, &pictureOf(extended_size, seed), extended_size);
                self.producer.finish(frame, picture_size);
                self.finished.store(@intCast(count), .release);
            }
            if (self.stall_ms == 0) return;
            try self.waitUntilAllowed(@intCast(self.seeds.len + 1));
            if (self.producer.acquire() == null) return error.NoFrame;
            try testing.io.sleep(.fromMilliseconds(self.stall_ms), .awake);
        }

        fn waitUntilAllowed(self: *Self, count: u32) !void {
            for (0..longest_wait_ms) |_| {
                if (self.allowed.load(.acquire) >= count) return;
                try testing.io.sleep(.fromMilliseconds(1), .awake);
            }
            return error.NotAllowedInTime;
        }

        fn allow(self: *Self, count: u32) void {
            self.allowed.store(count, .release);
        }
    };
}

fn expectDrawnAsImage(comptime Backend: type) !void {
    if (comptime !backend_under_test.isTriedHere(Backend)) return backend_under_test.skipNotTried(Backend);
    const Drawn = Fixture(Backend, .{ .on_device = 1 });
    const fixture = try testing.allocator.create(Drawn);
    defer testing.allocator.destroy(fixture);
    try fixture.init();
    defer fixture.deinit();
    const nothing = try fixture.draw(.none);
    const seeds = [_]u8{ 3, 90, 200 };

    const copied = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size });
    defer fixture.renderer.zuiDestroyStream(copied.id);
    try testing.expectEqual(nothing, try fixture.draw(.{ .stream = copied }));
    for (seeds) |seed| {
        const expected = try fixture.drawPictureAsImage(seed);
        try testing.expect(Drawn.largestDifference(&nothing, &expected) > 50);
        try drawPixels(fixture.renderer.zuiStreamProducer(copied.id), seed);
        const drawn = try fixture.draw(.{ .stream = copied });
        try testing.expect(Drawn.largestDifference(&drawn, &expected) <= zui_testing.reference_tolerances.get(.image));
    }
    try testing.expectEqual(zui.StreamPath.pixels_copied, fixture.renderer.diagnostics.streams.slice()[0].path);

    const on_device = try fixture.renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size });
    defer fixture.renderer.zuiDestroyStream(on_device.id);
    try testing.expectEqual(nothing, try fixture.draw(.{ .stream = on_device }));
    var drawing: DrawingThread(Backend) = .{ .producer = fixture.renderer.zuiStreamProducer(on_device.id), .device = fixture.renderer.nativeDevice().?, .seeds = &seeds };
    {
        const thread = try std.Thread.spawn(.{}, DrawingThread(Backend).run, .{&drawing});
        defer thread.join();
        defer drawing.allow(std.math.maxInt(u32));
        for (seeds, 1..) |seed, count| {
            const expected = try fixture.drawPictureAsImage(seed);
            drawing.allow(@intCast(count));
            fixture.expectShownSoon(on_device, &expected) catch |err| return drawing.failure orelse err;
        }
    }
    if (drawing.failure) |failure| return failure;
    const listed = fixture.renderer.diagnostics.streams.slice()[0];
    try testing.expectEqual(zui_draw.DrawnStream{ .stream = on_device.id, .path = .texture_on_device, .not_layer = .not_asked, .reason = .first }, listed);
    try testing.expect(!fixture.failing_after_init.has_induced_failure);
    try backend_under_test.expectNoValidationErrors(&fixture.renderer);
}

fn expectStallUnnoticed(comptime Backend: type) !void {
    if (comptime Backend != Recording and !backend_under_test.isTriedHere(Backend)) return backend_under_test.skipNotTried(Backend);
    const rasterizes = Backend != Recording;
    const Drawn = Fixture(Backend, .{ .on_device = 1 });
    const fixture = try testing.allocator.create(Drawn);
    defer testing.allocator.destroy(fixture);
    try fixture.init();
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size });
    defer fixture.renderer.zuiDestroyStream(stream.id);
    var drawing: DrawingThread(Backend) = .{ .producer = fixture.renderer.zuiStreamProducer(stream.id), .device = fixture.renderer.nativeDevice().?, .seeds = &.{120}, .stall_ms = stall_ms };
    {
        const thread = try std.Thread.spawn(.{}, DrawingThread(Backend).run, .{&drawing});
        defer thread.join();
        defer drawing.allow(std.math.maxInt(u32));
        const expected = if (rasterizes) try fixture.drawPictureAsImage(120) else {};
        drawing.allow(1);
        if (rasterizes) {
            fixture.expectShownSoon(stream, &expected) catch |err| return drawing.failure orelse err;
        } else {
            for (0..longest_wait_ms) |_| {
                if (drawing.finished.load(.acquire) == 1) break;
                try testing.io.sleep(.fromMilliseconds(1), .awake);
            }
            try fixture.submit(.{ .stream = stream });
        }
        const shown = fixture.renderer.streams.?.shownFrame(stream.id).?;

        drawing.allow(2);
        var frames_drawn: u32 = 0;
        var longest_ns: u64 = 0;
        while (!drawing.stopped.load(.acquire)) : (frames_drawn += 1) {
            const started = std.Io.Clock.awake.now(testing.io);
            if (rasterizes) {
                const drawn = try fixture.draw(.{ .stream = stream });
                try testing.expect(Drawn.largestDifference(&drawn, &expected) <= zui_testing.reference_tolerances.get(.image));
            } else {
                try fixture.submit(.{ .stream = stream });
            }
            try testing.expectEqual(shown, fixture.renderer.streams.?.shownFrame(stream.id).?);
            longest_ns = @max(longest_ns, @as(u64, @intCast(started.durationTo(std.Io.Clock.awake.now(testing.io)).nanoseconds)));
            try testing.io.sleep(.fromMilliseconds(4), .awake);
        }
        try testing.expect(frames_drawn >= 20);
        try testing.expect(longest_ns < stall_ms * std.time.ns_per_ms / 2);
    }
    if (drawing.failure) |failure| return failure;
    try backend_under_test.expectNoValidationErrors(&fixture.renderer);
}

test "streams of pixels and of textures, under a clip, a rounded corner and a transform, are drawn as the same image on Direct3D 12" {
    try expectDrawnAsImage(zui_gpu_direct3d.Direct3D12);
}

test "streams of pixels and of textures, under a clip, a rounded corner and a transform, are drawn as the same image on Vulkan" {
    try expectDrawnAsImage(zui_gpu_vulkan.Vulkan);
}

test "streams of pixels and of textures, under a clip, a rounded corner and a transform, are drawn as the same image on OpenGL" {
    try expectDrawnAsImage(zui_gpu_gl.OpenGl);
}

test "streams of pixels and of textures, under a clip, a rounded corner and a transform, are drawn as the same image on OpenGL ES" {
    try expectDrawnAsImage(zui_gpu_gl.OpenGlEs);
}

test "a producer that stalls for a second holds up no frame and leaves its element on the last one finished on Direct3D 12" {
    try expectStallUnnoticed(zui_gpu_direct3d.Direct3D12);
}

test "a producer that stalls for a second holds up no frame and leaves its element on the last one finished on Vulkan" {
    try expectStallUnnoticed(zui_gpu_vulkan.Vulkan);
}

test "a producer that stalls for a second holds up no frame and leaves its element on the last one finished on OpenGL" {
    try expectStallUnnoticed(zui_gpu_gl.OpenGl);
}

test "a producer that stalls for a second holds up no frame and leaves its element on the last one finished on OpenGL ES" {
    try expectStallUnnoticed(zui_gpu_gl.OpenGlEs);
}

test "a producer that stalls for a second holds up no frame and leaves its element on the last one finished on the recording backend" {
    try expectStallUnnoticed(Recording);
}

fn expectHoleCleared(comptime Backend: type) !void {
    if (comptime !backend_under_test.isTriedHere(Backend)) return backend_under_test.skipNotTried(Backend);
    const Drawn = Fixture(Backend, .{ .layers_below = true });
    const fixture = try testing.allocator.create(Drawn);
    defer testing.allocator.destroy(fixture);
    try fixture.init();
    defer fixture.deinit();
    const Command = Drawn.Ui.RenderCommand;
    const hole: zui.Rect = .{ .x = 2, .y = 2, .width = 4.5, .height = 4 };
    const Commands = struct {
        params: zui.FrameParams = .{ .now = .zero, .viewport = .{ 8, 8 } },
        list: [3]Command,

        pub fn commands(self: *const @This()) []const Command {
            return &self.list;
        }

        pub fn textDecorations(_: *const @This()) []const Command.TextDecoration {
            return &.{};
        }
    };
    const frame: Commands = .{ .list = .{
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 2, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } },
        .{ .bounds = hole, .id = 1, .payload = .{ .stream = .{ .id = @enumFromInt(1), .path = .layer_below, .not_layer = .none, .clip = hole } } },
        .{ .bounds = .{ .x = 3, .y = 3, .width = 1, .height = 1 }, .id = 3, .payload = .{ .rectangle = .{ .color = .rgb(0xff0000), .corner_radius = .zero } } },
    } };
    try fixture.renderer.zuiSubmit(.offscreen(.{ .pixel_size = .{ 8, 8 } }), &frame);
    var drawn: [8][8][4]u8 = undefined;
    try fixture.renderer.readFrame(.main, std.mem.sliceAsBytes(&drawn));
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, drawn[1][1]);
    try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, drawn[3][3]);
    try testing.expectEqual([4]u8{ 0, 0, 0, 0 }, drawn[4][4]);
    for (drawn[4][6]) |channel| try testing.expectApproxEqAbs(127.5, @as(f32, @floatFromInt(channel)), 1);
    try testing.expectEqual(zui.StreamPath.layer, fixture.renderer.diagnostics.streams.slice()[0].path);
    try backend_under_test.expectNoValidationErrors(&fixture.renderer);
}

test "a layer below is a hole cleared through what lies beneath it on Direct3D 12" {
    try expectHoleCleared(zui_gpu_direct3d.Direct3D12);
}

test "a layer below is a hole cleared through what lies beneath it on Vulkan" {
    try expectHoleCleared(zui_gpu_vulkan.Vulkan);
}

test "a layer below is a hole cleared through what lies beneath it on OpenGL" {
    try expectHoleCleared(zui_gpu_gl.OpenGl);
}

test "a layer below is a hole cleared through what lies beneath it on OpenGL ES" {
    try expectHoleCleared(zui_gpu_gl.OpenGlEs);
}

test "a renderer that keeps no stream on its device asks its backend for no queue or context to share" {
    var fixture: Fixture(Recording, .{}) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const Plain = @TypeOf(fixture.renderer);
    comptime std.debug.assert(Plain.zui_stream_paths.eql(.initOne(.pixels_copied)));
    try testing.expectEqual(0, fixture.renderer.gpu.capabilities().sharing.count());
    try testing.expectEqual(null, fixture.renderer.nativeDevice());
    try testing.expectError(error.Unsupported, fixture.renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size }));
}

test "a frame whose producer's texture is unfinished keeps the last one and asks for another frame" {
    var fixture: Fixture(Recording, .{ .on_device = 1 }) = undefined;
    try fixture.init();
    defer fixture.deinit();
    var wakes: CountedWakes = .{};
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size, .waker = wakes.waker() });
    defer fixture.renderer.zuiDestroyStream(stream.id);
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    var pictures: zui_gpu.RecordingPictureProducer = try .init(testing.allocator, fixture.renderer.nativeDevice().?, stream_size);
    var first = producer.acquire().?;
    try pictures.draw(&first.texture, &pictureOf(extended_size, 1), extended_size);
    producer.finish(first, picture_size);
    try testing.expectEqual(1, wakes.count.raw);
    try fixture.submit(.{ .stream = stream });
    try testing.expectEqual(1, wakes.count.raw);
    const shown = fixture.renderer.streams.?.shownFrame(stream.id).?;

    var late = producer.acquire().?;
    producer.finish(late, picture_size);
    try testing.expectEqual(2, wakes.count.raw);
    for (3..5) |expected_wakes| {
        try fixture.submit(.{ .stream = stream });
        try testing.expectEqual(expected_wakes, wakes.count.raw);
        try testing.expectEqual(shown, fixture.renderer.streams.?.shownFrame(stream.id).?);
    }
    try pictures.draw(&late.texture, &pictureOf(extended_size, 2), extended_size);
    try fixture.submit(.{ .stream = stream });
    try testing.expectEqual(4, wakes.count.raw);
    try testing.expect(!std.meta.eql(shown, fixture.renderer.streams.?.shownFrame(stream.id).?));
}

test "a copy that does not fit beside the scene keeps the stream's last frame, is counted, and is made by a later frame with room" {
    var fixture: Fixture(Recording, .{}) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size });
    defer fixture.renderer.zuiDestroyStream(stream.id);
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    try drawPixels(producer, 1);
    try fixture.submit(.{ .stream = stream });
    const streams = &fixture.renderer.streams.?;
    const copied_before = streams.copies[0].ordinal;

    try drawPixels(producer, 2);
    streams.pixels.slots[0].held_frame = streams.pixels.slots[0].ring.holdNewest({}, zui.StreamRing.everyFrame);
    try testing.expectEqual(0, try streams.copyNewestPixels(&fixture.renderer.gpu, 8));
    streams.pixels.endFrame();
    try testing.expectEqual(copied_before, streams.copies[0].ordinal);
    try testing.expectEqual(1, fixture.renderer.streamCopiesRefused());
    try fixture.submit(.{ .stream = stream });
    try testing.expectEqual(copied_before + 1, streams.copies[0].ordinal);
}

test "a device made again copies a stream's pixels again, and closes the producers that drew on the old one" {
    var fixture: Fixture(Recording, .{ .on_device = 1 }) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const renderer = &fixture.renderer;
    const copied = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size });
    const on_device = try renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size });
    try testing.expectError(error.TooManyStreams, renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size }));
    try drawPixels(renderer.zuiStreamProducer(copied.id), 1);
    try fixture.submit(.{ .stream = copied });

    renderer.gpu.backendAt(0).?.loseDevice();
    try testing.expectError(error.DeviceLost, renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size }));
    try renderer.restartBackend(null);
    try fixture.submit(.{ .stream = copied });
    try testing.expect(renderer.streams.?.shownFrame(copied.id) != null);
    try fixture.submit(.{ .stream = on_device });
    try testing.expectEqual(null, renderer.zuiStreamProducer(on_device.id).acquire());
    try testing.expect(renderer.zuiStreamReport(on_device.id).producer_lost);
    renderer.zuiDestroyStream(on_device.id);
    const again = try renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size });
    try testing.expect(again.id != on_device.id);
    try testing.expect(renderer.zuiStreamProducer(again.id).acquire() != null);
}

test "with no backend starting, a stream of pixels is the CPU renderer's" {
    const OnFailing = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing })}, .streams = .{ .on_device = 1 } });
    var renderer: OnFailing = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectEqual(null, renderer.nativeDevice());
    try testing.expectError(error.Unsupported, renderer.zuiMakeStream(.{ .producer = .gpu, .max_pixel_size = stream_size }));
    const stream = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size });
    defer renderer.zuiDestroyStream(stream.id);
    try drawPixels(renderer.zuiStreamProducer(stream.id), 1);
    try testing.expectEqual(1, renderer.zuiStreamReport(stream.id).frames_finished);
}

test "a 1920 by 1080 stream of pixels is made and shown with the default options" {
    var fixture: Fixture(RecordingHoldingFullHdFrames, .{}) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = full_hd });
    defer fixture.renderer.zuiDestroyStream(stream.id);
    const frame = fixture.renderer.zuiStreamProducer(stream.id).acquire().?;
    @memset(frame.pixels.bytes, 0x80);
    fixture.renderer.zuiStreamProducer(stream.id).finish(frame, full_hd);
    try fixture.submit(.{ .stream = stream });
    try testing.expectEqual(0, fixture.renderer.streamCopiesRefused());
    try testing.expect(fixture.renderer.last_frame.bytes_uploaded >= full_hd[0] * full_hd[1] * 4);
    try testing.expectEqual([2]f32{ 1, 1 }, fixture.renderer.streams.?.shownFrame(stream.id).?.drawn_part);
    try testing.expectEqual(null, fixture.renderer.lastStreamRefusal());
}

test "a 1920 by 1080 stream of pixels is made with the default options when the CPU renderer draws" {
    const OnFailing = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing })} });
    var renderer: OnFailing = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    const stream = try renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = full_hd });
    defer renderer.zuiDestroyStream(stream.id);
    const frame = renderer.zuiStreamProducer(stream.id).acquire().?;
    renderer.zuiStreamProducer(stream.id).finish(frame, full_hd);
    try testing.expectEqual(1, renderer.zuiStreamReport(stream.id).frames_finished);
    try testing.expectEqual(null, renderer.lastStreamRefusal());
}

test "a stream past the texels reserved names copied_texels, the texels it needs and those reserved" {
    var fixture: Fixture(Recording, .{ .copied_texels = 1024 }) = undefined;
    try fixture.init();
    defer fixture.deinit();
    try testing.expectEqual(null, fixture.renderer.lastStreamRefusal());
    try testing.expectError(error.TooLarge, fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 32, 32 } }));
    try testing.expectEqual(zui_gpu_renderer.StreamRefusal{ .limit = .copied_texels, .held = 1024, .needed = 32 * 32 * 4 }, fixture.renderer.lastStreamRefusal().?);
    const fitting = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 16, 16 } });
    fixture.renderer.zuiDestroyStream(fitting.id);
}

test "a stream whose frame staging memory cannot hold names staging_bytes" {
    const OnSmallStaging = zui_gpu_renderer.Renderer(.{ .backends = &.{Recording}, .staging_bytes = 1 << 20 });
    var renderer: OnSmallStaging = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectError(error.TooLarge, renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 1024, 1024 } }));
    const refusal = renderer.lastStreamRefusal().?;
    try testing.expectEqual(zui_gpu_renderer.StreamLimit.staging_bytes, refusal.limit);
    try testing.expectEqual(1 << 20, refusal.held);
    try testing.expect(refusal.needed > 1024 * 1024 * 4);
}

test "a stream past the longest side of a texture is refused as side_length" {
    var fixture: Fixture(Recording, .{ .copied_texels = 1 << 24 }) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const largest_side = fixture.renderer.gpu.capabilities().max_texture_side;
    try testing.expectError(error.TooLarge, fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ largest_side + 1, 1 } }));
    try testing.expectEqual(zui_gpu_renderer.StreamRefusal{ .limit = .side_length, .held = largest_side, .needed = largest_side + 1 }, fixture.renderer.lastStreamRefusal().?);
}

test "a stream through the CPU renderer names copied_texels when it is refused" {
    const OnFailing = zui_gpu_renderer.Renderer(.{ .backends = &.{zui_gpu.Recording(.{ .fail_at_start = error.DriverMissing })}, .streams = .{ .copied_texels = 1024 } });
    var renderer: OnFailing = .{};
    try renderer.init(.{ .gpa = testing.allocator, .io = testing.io, .surface = null }, &zui_glyphs.Fonts.none);
    defer renderer.deinit();
    try testing.expectError(error.TooLarge, renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 32, 32 } }));
    try testing.expectEqual(zui_gpu_renderer.StreamRefusal{ .limit = .copied_texels, .held = 1024, .needed = 32 * 32 * 4 }, renderer.lastStreamRefusal().?);
}

test "a frame smaller than its texture is sampled by the part drawn, which the element stretches over its box" {
    var fixture: Fixture(Recording, .{}) = undefined;
    try fixture.init();
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = stream_size });
    defer fixture.renderer.zuiDestroyStream(stream.id);
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    const half = [2]u32{ stream_size[0] / 2, stream_size[1] / 2 };
    const frame = producer.acquire().?;
    @memset(frame.pixels.bytes, 0xff);
    producer.finish(frame, half);
    try fixture.submit(.{ .stream = stream });
    try testing.expectEqual([2]f32{ 0.5, 0.5 }, fixture.renderer.streams.?.shownFrame(stream.id).?.drawn_part);
}

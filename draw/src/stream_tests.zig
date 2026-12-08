const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_draw = @import("root.zig");
const reference = zui_draw.reference;

const testing = std.testing;
const CpuRenderer = zui_draw.CpuRenderer;

const fonts: zui_glyphs.testing.BoxFonts = .{};
const unused_io: std.Io = undefined;
const viewport: [2]u32 = .{ 64, 48 };

const StreamUi = zui.Context(.{
    .limits = .{ .max_elements = 16, .max_render_commands = 32 },
    .commands = CpuRenderer.zui_commands,
    .corner_shapes = CpuRenderer.zui_corner_shapes,
    .ImageHandle = CpuRenderer.ImageHandle,
    .stream_paths = CpuRenderer.zui_stream_paths,
});

const Content = union(enum) { none, image: reference.Image, stream: zui.StreamHandle };

/// A frame that shows `content` turned and scaled, with rounded corners,
/// cut off by a clip.
fn declare(ui: *StreamUi, content: Content) *const StreamUi.Frame {
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ viewport[0], viewport[1] } } });
    const element: StreamUi.Element = .{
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
    return ui.endFrame();
}

const Fixture = struct {
    ui: StreamUi,
    renderer: CpuRenderer,

    fn init(streams: zui_draw.StreamCapacities) !Fixture {
        var ui: StreamUi = try .init(testing.allocator, unused_io);
        errdefer ui.deinit(testing.allocator);
        return .{ .ui = ui, .renderer = try .init(testing.allocator, &fonts, .{ .target_size_limit = viewport, .streams = streams }) };
    }

    fn deinit(self: *Fixture) void {
        self.renderer.deinit(testing.allocator);
        self.ui.deinit(testing.allocator);
    }

    fn draw(self: *Fixture, content: Content) !u64 {
        return self.drawInto(.main, content);
    }

    fn drawInto(self: *Fixture, window: zui.WindowId, content: Content) !u64 {
        const frame = declare(&self.ui, content);
        defer self.ui.release(frame);
        try frame.diagnostics.check();
        self.renderer.clear_color = .rgb(0x405060);
        try self.renderer.zuiSubmit(.offscreen(.{ .window = window, .pixel_size = viewport }), frame);
        return reference.texelHash(self.renderer.sdrTarget());
    }
};

const image_size: [2]u32 = .{ 5, 3 };

fn testTexels(seed: u8) [image_size[0] * image_size[1]][4]u8 {
    var texels: [image_size[0] * image_size[1]][4]u8 = undefined;
    for (&texels, 0..) |*texel, index| {
        const step: u8 = @intCast(index);
        texel.* = .{ seed +% step *% 41, seed *% 3 +% step *% 17, 255 - step *% 13, 255 - step * 9 };
    }
    return texels;
}

/// The producer drawing `texels` in the top-left of the frame it is given.
fn produce(producer: zui.StreamProducer, texels: []const [4]u8) !void {
    const frame = producer.acquire() orelse return error.NoFrame;
    for (0..image_size[1]) |row| {
        @memcpy(frame.pixels.bytes[row * frame.pixels.stride ..][0 .. image_size[0] * 4], std.mem.sliceAsBytes(texels[row * image_size[0] ..][0..image_size[0]]));
    }
    producer.finish(frame, image_size);
}

fn imageOf(texels: []const [4]u8) Content {
    return .{ .image = .{ .width = image_size[0], .height = image_size[1], .texels = texels } };
}

test "a stream under a clip, a rounded corner and a transform is drawn exactly as the same image" {
    var fixture: Fixture = try .init(.{});
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 } });
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    const nothing = try fixture.draw(.none);
    try testing.expectEqual(nothing, try fixture.draw(.{ .stream = stream }));
    for ([_]u8{ 3, 90, 200 }) |seed| {
        const texels = testTexels(seed);
        try produce(producer, &texels);
        const drawn = try fixture.draw(.{ .stream = stream });
        try testing.expectEqual(try fixture.draw(imageOf(&texels)), drawn);
        try testing.expect(drawn != nothing);
    }
    _ = try fixture.draw(.{ .stream = stream });
    const listed = fixture.renderer.diagnostics.streams.slice();
    try testing.expectEqual(1, listed.len);
    try testing.expectEqual(zui_draw.DrawnStream{ .stream = stream.id, .path = .pixels_copied, .not_layer = .not_asked, .reason = .cpu_producer }, listed[0]);
}

test "a producer that stalls or closes leaves its stream on the last frame it finished" {
    var fixture: Fixture = try .init(.{});
    defer fixture.deinit();
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 2 });
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    const texels = testTexels(50);
    try produce(producer, &texels);
    const expected = try fixture.draw(imageOf(&texels));
    const never_finished = producer.acquire().?;
    @memset(never_finished.pixels.bytes, 0xff);
    try testing.expectEqual(null, producer.acquire());
    for (0..3) |_| try testing.expectEqual(expected, try fixture.draw(.{ .stream = stream }));
    producer.close();
    producer.finish(never_finished, .{ 8, 8 });
    try testing.expectEqual(null, producer.acquire());
    try testing.expectEqual(expected, try fixture.draw(.{ .stream = stream }));
    try testing.expectEqual(zui.StreamReport{ .path = .pixels_copied, .reason = .cpu_producer, .frames_finished = 1, .acquires_refused = 1 }, fixture.renderer.zuiStreamReport(stream.id));
}

test "a stream's frame is held from its producer while it is sampled" {
    var streams: zui_draw.PixelStreams = try .init(testing.allocator, .{ .count = 1, .texels = 512 });
    defer streams.deinit(testing.allocator);
    var ui: StreamUi = try .init(testing.allocator, unused_io);
    defer ui.deinit(testing.allocator);
    const stream = try streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 2 });
    const producer = streams.producer(stream.id);
    const first = testTexels(1);
    try produce(producer, &first);
    const frame = declare(&ui, .{ .stream = stream });
    defer ui.release(frame);
    streams.beginFrame(.main, frame.commands(), frame.params);
    try produce(producer, &testTexels(2));
    try testing.expectEqual(null, producer.acquire());
    try testing.expectEqual(first[0], streams.frameOf(stream.id).?.texels[0]);
    streams.endFrame();
    try testing.expect(producer.acquire() != null);
}

test "a frame copied into a texture repeats its last column and row, and keeps its ordinal until a newer one is finished" {
    var streams: zui_draw.PixelStreams = try .init(testing.allocator, .{ .count = 1, .texels = 512 });
    defer streams.deinit(testing.allocator);
    var ui: StreamUi = try .init(testing.allocator, unused_io);
    defer ui.deinit(testing.allocator);
    const stream = try streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 } });
    const texels = testTexels(7);
    const frame = declare(&ui, .{ .stream = stream });
    defer ui.release(frame);
    for ([_]usize{ 1, 2 }) |ordinal| {
        try produce(streams.producer(stream.id), &texels);
        for (0..2) |_| {
            streams.beginFrame(.main, frame.commands(), frame.params);
            defer streams.endFrame();
            const rows = streams.rowsToCopy(stream.id).?;
            try testing.expectEqual(ordinal, rows.ordinal);
            try testing.expectEqual(image_size, rows.drawn);
            try testing.expectEqual(image_size[1] + 1, rows.row_count);
            const last = texels[texels.len - 1];
            try testing.expectEqualSlices([4]u8, &.{ last, last }, rows.texels[8 * 2 + 4 ..][0..2]);
            try testing.expectEqualSlices([4]u8, &.{ last, last }, rows.texels[8 * 3 + 4 ..][0..2]);
        }
    }
}

const CountedWakes = struct {
    count: u32 = 0,

    fn waker(self: *CountedWakes) zui.Waker {
        return .{ .context = self, .wakeFn = wake };
    }

    fn wake(context: *anyopaque) void {
        const self: *CountedWakes = @ptrCast(@alignCast(context));
        self.count += 1;
    }
};

test "finished frames wake the host once between two frames that draw the stream" {
    var fixture: Fixture = try .init(.{});
    defer fixture.deinit();
    var wakes: CountedWakes = .{};
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .waker = wakes.waker() });
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    for (1..4) |round| {
        for (0..5) |_| try produce(producer, &testTexels(1));
        try testing.expectEqual(round, wakes.count);
        _ = try fixture.draw(.{ .stream = stream });
    }
}

test "a producer reads where the last frame of its window placed its stream" {
    var fixture: Fixture = try .init(.{});
    defer fixture.deinit();
    const other_window: zui.WindowId = @enumFromInt(1);
    const stream = try fixture.renderer.zuiMakeStream(.{ .producer = .cpu, .max_pixel_size = .{ 64, 64 } });
    const producer = fixture.renderer.zuiStreamProducer(stream.id);
    try testing.expectEqual(null, producer.placement());
    _ = try fixture.draw(.{ .stream = stream });
    try testing.expectEqual([2]u32{ 37, 31 }, producer.placement().?.bounds.size);
    _ = try fixture.drawInto(other_window, .none);
    try testing.expect(producer.placement() != null);
    _ = try fixture.draw(.none);
    try testing.expectEqual(null, producer.placement());
}

test "a stream that does not fit the memory reserved, or has no path here, is refused, and one destroyed frees its place" {
    var streams: zui_draw.PixelStreams = try .init(testing.allocator, .{ .count = 2, .texels = 64 });
    defer streams.deinit(testing.allocator);
    const small: zui.StreamOptions = .{ .producer = .cpu, .max_pixel_size = .{ 4, 4 }, .ring = 2 };
    var changed = small;
    changed.ring = 17;
    try testing.expectError(error.RingOutOfRange, streams.make(changed));
    changed = small;
    changed.producer = .gpu;
    try testing.expectError(error.Unsupported, streams.make(changed));
    changed = small;
    changed.max_pixel_size = .{ 8, 8 };
    try testing.expectError(error.TooLarge, streams.make(changed));
    const first = try streams.make(small);
    changed.max_pixel_size = .{ 4, 5 };
    try testing.expectError(error.OutOfMemory, streams.make(changed));
    _ = try streams.make(small);
    try testing.expectError(error.TooManyStreams, streams.make(small));
    streams.destroy(first.id);
    const third = try streams.make(small);
    try testing.expect(third.id != first.id);
    try testing.expectEqual(null, streams.producer(first.id).acquire());
    try testing.expect(streams.producer(third.id).acquire() != null);
}

test "a producer thread that stalls never holds up a frame, and one that runs is never torn" {
    if (builtin.single_threaded) return error.SkipZigTest;
    const Producing = struct {
        producer: zui.StreamProducer,
        stopping: std.atomic.Value(bool) = .init(false),
        finished: std.atomic.Value(u32) = .init(0),

        fn run(self: *@This()) void {
            var level: u8 = 0;
            while (!self.stopping.load(.monotonic)) {
                const frame = self.producer.acquire() orelse continue;
                level +%= 1;
                @memset(frame.pixels.bytes, level);
                self.producer.finish(frame, .{ 8, 8 });
                _ = self.finished.fetchAdd(1, .release);
            }
            _ = self.producer.acquire();
        }
    };
    var streams: zui_draw.PixelStreams = try .init(testing.allocator, .{ .count = 1, .texels = 1024 });
    defer streams.deinit(testing.allocator);
    var ui: StreamUi = try .init(testing.allocator, unused_io);
    defer ui.deinit(testing.allocator);
    const stream = try streams.make(.{ .producer = .cpu, .max_pixel_size = .{ 8, 8 }, .ring = 3 });
    const frame = declare(&ui, .{ .stream = stream });
    defer ui.release(frame);

    var producing: Producing = .{ .producer = streams.producer(stream.id) };
    const thread = try std.Thread.spawn(.{}, Producing.run, .{&producing});
    var torn = false;
    var shown_frames: u32 = 0;
    while (shown_frames < 2000) {
        streams.beginFrame(.main, frame.commands(), frame.params);
        defer streams.endFrame();
        const shown = streams.frameOf(stream.id) orelse continue;
        for (shown.texels) |texel| torn = torn or !std.mem.eql(u8, &texel, &shown.texels[0]);
        shown_frames += 1;
    }
    producing.stopping.store(true, .monotonic);
    thread.join();
    try testing.expect(!torn);

    streams.beginFrame(.main, frame.commands(), frame.params);
    const last_level: u8 = @truncate(producing.finished.load(.acquire));
    try testing.expectEqual([4]u8{ last_level, last_level, last_level, last_level }, streams.frameOf(stream.id).?.texels[0]);
    streams.endFrame();
}

const Command = StreamUi.RenderCommand;

fn layerCommand(path: zui.StreamPlacementPath) Command {
    const bounds: zui.Rect = .{ .x = 2, .y = 2, .width = 4.5, .height = 4 };
    return .{ .bounds = bounds, .id = 1, .payload = .{ .stream = .{ .id = @enumFromInt(1), .path = path, .not_layer = .none, .clip = bounds } } };
}

test "a layer below is a hole cleared through what lies beneath it, alone in its batch, and a layer above is nothing" {
    const box: Command = .{ .bounds = .{ .width = 8, .height = 8 }, .id = 2, .payload = .{ .rectangle = .{ .color = .white, .corner_radius = .zero } } };
    const dot: Command = .{ .bounds = .{ .x = 3, .y = 3, .width = 1, .height = 1 }, .id = 3, .payload = .{ .rectangle = .{ .color = .rgb(0xff0000), .corner_radius = .zero } } };
    var builder: zui_draw.SceneBuilder(Command) = try .init(testing.allocator, .{});
    defer builder.deinit(testing.allocator);
    var texels: [64][4]u8 = undefined;
    const target: reference.SdrTarget = .{ .texels = &texels, .width = 8, .height = 8 };
    for ([_]zui.StreamPlacementPath{ .layer_below, .layer_above }) |path| {
        builder.build(&.{ box, layerCommand(path), dot }, .{ .now = .zero, .viewport = .{ 8, 8 } }, &fonts, .{});
        const scene = builder.scene();
        try zui_draw.testing.expectGuarantees(scene);
        try testing.expectEqual(zui.StreamPath.layer, scene.diagnostics.streams.slice()[0].path);
        reference.clear(target, zui.Color.black);
        reference.drawScene(scene, target, {});
        try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, target.texel(1, 1));
        try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, target.texel(3, 3));
        const covered_whole: u8 = if (path == .layer_below) 0 else 255;
        const covered_half: u8 = if (path == .layer_below) 127 else 255;
        try testing.expectEqual([4]u8{ covered_whole, covered_whole, covered_whole, covered_whole }, target.texel(4, 4));
        try testing.expectEqual([4]u8{ covered_half, covered_half, covered_half, covered_half }, target.texel(6, 4));
        try testing.expectEqual(@as(usize, if (path == .layer_below) 3 else 1), scene.batches.len);
    }
}

test "streams past the list of a frame's diagnostics are counted" {
    var drawn: zui_draw.DrawnStreams = .{};
    for (0..zui_draw.DrawnStreams.capacity + 2) |index| {
        for (0..2) |_| drawn.add(.{ .stream = @enumFromInt(index), .path = null, .not_layer = .not_asked });
        if (index == 0) try testing.expectEqual(1, drawn.count);
    }
    try testing.expectEqual(zui_draw.DrawnStreams.capacity, drawn.slice().len);
    try testing.expect(drawn.count > zui_draw.DrawnStreams.capacity);
}

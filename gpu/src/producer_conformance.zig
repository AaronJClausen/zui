const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");
const embedding = @import("embedding.zig");
const pipelines = @import("pipelines.zig");

const testing = std.testing;

const size: [2]u32 = .{ 8, 8 };
const ring_length = 4;
const frame_count = 24;
const target: contract.Texture = @enumFromInt(ring_length);
const producer_fence: contract.Fence = @enumFromInt(0);
const frame_fence: contract.Fence = @enumFromInt(1);
const uniforms: contract.Buffer = @enumFromInt(0);
const wait_interval_ms = 1;
const longest_wait_ms = 5000;

/// What `expectProducerConforms` needs a backend started with.
pub const producer_start_options: contract.StartOptions = .{
    .capacities = .{ .textures = ring_length + 1, .buffers = 1, .pipelines = 1, .swapchains = 1, .fences = 2, .passes = 1, .draws = 1, .staging_bytes = 1 << 16 },
    .sharing = .initOne(.within_device),
    .validation = true,
};

/// Fails unless `PictureProducer`, drawing with the API itself on a thread
/// of its own, reaches `backend`'s passes through a `TextureRing`: every
/// frame whole, in order and up to the last. `backend` was started with
/// `producer_start_options`.
///
/// ```zig
/// try backend.zuiStart(testing.allocator, &zui_gpu.producer_start_options);
/// defer backend.zuiStop();
/// try zui_gpu.expectProducerConforms(&backend, PictureProducer, testing.allocator, testing.io);
/// ```
pub fn expectProducerConforms(backend: anytype, comptime PictureProducer: type, gpa: std.mem.Allocator, io: std.Io) !void {
    const Backend = @TypeOf(backend.*);
    try testing.expect(backend.zuiCapabilities().sharing.contains(.within_device));
    const rasterizes = Backend.zui_api != .recording;
    var textures: [ring_length]contract.Texture = undefined;
    for (&textures, 0..) |*made, index| {
        made.* = @enumFromInt(index);
        const uses: contract.TextureUses = if (rasterizes) .initMany(&.{ .sampled, .drawn_into }) else .initMany(&.{ .sampled, .drawn_into, .read_back });
        try backend.zuiCreateTexture(made.*, .{ .size = size, .format = .rgba8_unorm, .uses = uses });
    }
    defer for (textures) |made| backend.zuiDestroyTexture(made);
    try backend.zuiCreateTexture(target, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    defer backend.zuiDestroyTexture(target);
    try backend.zuiCreateFence(producer_fence);
    defer backend.zuiDestroyFence(producer_fence);
    try backend.zuiCreateFence(frame_fence);
    defer backend.zuiDestroyFence(frame_fence);
    const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ size[0], size[1] } };
    try backend.zuiCreateBuffer(uniforms, .{ .size = @sizeOf(pipelines.DrawUniforms), .use = .uniforms });
    defer backend.zuiDestroyBuffer(uniforms);
    try backend.zuiWriteBuffer(uniforms, 0, std.mem.asBytes(&draw_uniforms));
    const pipeline: contract.Pipeline = @enumFromInt(0);
    if (rasterizes) try backend.zuiCreatePipeline(pipeline, &pipelines.present(.{}));

    var producing: Producing(PictureProducer) = .{ .ring = .init(&textures, producer_fence), .device = backend.zuiNativeDevice(), .gpa = gpa, .io = io };
    const ring = &producing.ring;
    ring.native_fence = backend.zuiNativeFence(producer_fence);
    for (textures, ring.native_textures[0..ring_length]) |made, *native| native.* = backend.zuiNativeTexture(made).texture;

    const Asked = struct {
        fn isFinished(asked: @TypeOf(backend), signal: contract.FenceValue, signalled_with: u64) bool {
            return asked.zuiProducerFinished(signal, signalled_with);
        }
    };
    const thread = try std.Thread.spawn(.{}, Producing(PictureProducer).run, .{&producing});
    defer thread.join();
    defer producing.stopping.store(true, .release);
    var last_shown: u8 = 0;
    var waited_ms: u32 = 0;
    var frame: u64 = 0;
    while (last_shown < frame_count) {
        frame += 1;
        ring.releaseThrough(backend.zuiFenceCompleted(frame_fence));
        const shown = ring.holdNewest(backend, Asked.isFinished, frame) orelse {
            if (waited_ms >= longest_wait_ms or producing.failed.load(.acquire)) return error.ProducerShowedNothing;
            waited_ms += wait_interval_ms;
            try io.sleep(.fromMilliseconds(wait_interval_ms), .awake);
            continue;
        };
        var draw: contract.Draw = .{ .pipeline = pipeline };
        draw.textures[pipelines.texture_slots.source] = textures[shown];
        draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = uniforms, .size = @sizeOf(pipelines.DrawUniforms) };
        try backend.zuiExecute(&.{.{
            .target = .{ .texture = target },
            .load = .{ .clear = @splat(0) },
            .draws = if (rasterizes) (&draw)[0..1] else &.{},
            .waits = if (ring.native_fence != 0) &.{.{ .fence = producer_fence, .value = ring.finished_at[shown] }} else &.{},
            .signals = &.{.{ .fence = frame_fence, .value = frame }},
        }});
        var read: [size[0] * size[1]][4]u8 = undefined;
        try backend.zuiReadTexture(if (rasterizes) target else textures[shown], .whole(size), std.mem.sliceAsBytes(&read));
        const number = read[0][0];
        for (read, 0..) |texel, index| try testing.expectEqual(pictureTexel(number, index), texel);
        try testing.expect(number >= last_shown);
        if (number == last_shown) {
            if (waited_ms >= longest_wait_ms or producing.failed.load(.acquire)) return error.ProducerStopped;
            waited_ms += wait_interval_ms;
            try io.sleep(.fromMilliseconds(wait_interval_ms), .awake);
        }
        last_shown = number;
    }
}

fn pictureTexel(number: u8, index: usize) [4]u8 {
    return .{ number, @intCast(index), 255 - number, 255 };
}

fn Producing(comptime PictureProducer: type) type {
    return struct {
        ring: embedding.TextureRing,
        device: contract.NativeDevice,
        gpa: std.mem.Allocator,
        io: std.Io,
        stopping: std.atomic.Value(bool) = .init(false),
        failed: std.atomic.Value(bool) = .init(false),

        fn run(producing: *@This()) void {
            producing.produce() catch |err| {
                std.debug.print("the producer failed: {t}\n", .{err});
                producing.failed.store(true, .release);
            };
        }

        fn produce(producing: *@This()) !void {
            var pictures: PictureProducer = try .init(producing.gpa, producing.device, size);
            defer pictures.deinit();
            var number: u8 = 1;
            while (number <= frame_count and !producing.stopping.load(.acquire)) {
                var lent = producing.ring.acquire() orelse {
                    try producing.io.sleep(.fromMilliseconds(wait_interval_ms), .awake);
                    continue;
                };
                var picture: [size[0] * size[1]][4]u8 = undefined;
                for (&picture, 0..) |*texel, index| texel.* = pictureTexel(number, index);
                try pictures.draw(&lent, &picture, size);
                if (producing.ring.finish(lent) == null) return error.FrameNotLent;
                number += 1;
            }
        }
    };
}

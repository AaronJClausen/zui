const std = @import("std");
const zui = @import("zui");
const contract = @import("contract.zig");
const embedding = @import("embedding.zig");

const testing = std.testing;
const Allocator = std.mem.Allocator;

pub const ConformanceOptions = struct {
    /// A pipeline the backend can make; without one, nothing is drawn.
    pipeline: ?contract.PipelineDescription = null,
    /// A surface to start for and present to, for a backend whose device
    /// must be made on the window's own display; without one, swapchains
    /// are not checked.
    surface: ?zui.Surface = null,
    /// A device the test made, to start on.
    adopt: ?zui.AdoptedDevice = null,
    /// Work on another queue of `adopt`, which the backend must never wait
    /// for; needs `surface`.
    other_work: ?OtherWork = null,
};

/// A job on a queue of the device that is not the backend's, in many short
/// submissions, as the system resets a device over one that is long.
pub const OtherWork = struct {
    /// How long the job runs on an idle device.
    pub const duration_ns = 3 * std.time.ns_per_s / 2;

    io: std.Io,
    context: *anyopaque,
    start: *const fn (context: *anyopaque) anyerror!void,
    isRunning: *const fn (context: *anyopaque) bool,
    waitUntilDone: *const fn (context: *anyopaque) void,
};

const capacities: contract.Capacities = .{
    .textures = 8,
    .buffers = 4,
    .pipelines = 2,
    .swapchains = 1,
    .fences = 2,
    .passes = 4,
    .draws = 8,
    .staging_bytes = 1 << 16,
};

const empty_pipeline: contract.PipelineDescription = .{ .name = "no code", .shaders = .{}, .target_format = .rgba8_unorm };

/// Fails unless `Backend` keeps the GPU contract, allocating nothing after
/// `zuiStart`; it checks no pixel a draw computes.
///
/// ```zig
/// test "the Vulkan backend keeps the GPU contract" {
///     try zui_gpu.expectGpuConforms(VulkanBackend, std.testing.allocator, .{ .pipeline = conformance_pipeline, .surface = window.surface() });
/// }
/// ```
pub fn expectGpuConforms(comptime Backend: type, gpa: Allocator, options: ConformanceOptions) !void {
    comptime zui.checkGpu(Backend, contract);
    var counting: std.testing.FailingAllocator = .init(gpa, .{});
    var backend: Backend = .{};
    try backend.zuiStart(counting.allocator(), &.{ .capacities = capacities, .surface = options.surface, .sharing = .initOne(.within_device), .adopt = options.adopt });
    {
        errdefer backend.zuiStop();
        const allocations_at_start = counting.allocations;
        const capabilities = backend.zuiCapabilities();
        try expectCapabilities(Backend, capabilities);
        try expectTexturesUpdateInPart(&backend, capabilities);
        try expectRefusals(&backend, capabilities);
        try expectClearsAndKeeps(&backend, capabilities);
        try expectPipelinesAndDraws(&backend, options.pipeline);
        if (comptime declaredSharing(Backend).contains(.within_device)) {
            if (capabilities.sharing.contains(.within_device)) try expectTextureRing(&backend, capabilities);
        }
        if (options.surface) |surface| try expectSwapchain(&backend, surface);
        if (options.other_work) |other_work| try expectNoWaitForOtherWork(&backend, options.surface.?, other_work);
        try testing.expectEqual(allocations_at_start, counting.allocations);
    }
    backend.zuiStop();
    try testing.expectEqual(counting.allocations, counting.deallocations);

    try backend.zuiStart(counting.allocator(), &.{ .capacities = capacities, .surface = options.surface, .adopt = options.adopt });
    defer backend.zuiStop();
    try testing.expectEqual(0, backend.zuiCapabilities().sharing.count());
    try backend.zuiCreateTexture(texture(0), .{ .size = .{ 4, 4 }, .format = .rgba8_unorm });
}

fn texture(index: u32) contract.Texture {
    return @enumFromInt(index);
}

fn buffer(index: u32) contract.Buffer {
    return @enumFromInt(index);
}

fn expectCapabilities(comptime Backend: type, capabilities: contract.Capabilities) !void {
    try testing.expectEqual(Backend.zui_api, capabilities.api);
    try testing.expect(capabilities.max_texture_side >= 2048);
    try testing.expect(capabilities.sampled_formats.contains(.rgba8_unorm));
    try testing.expect(capabilities.sampled_formats.contains(.rg8_unorm));
    try testing.expect(capabilities.render_target_formats.contains(.rgba8_unorm));
    try testing.expect(capabilities.output_formats.contains(.sdr));
    try testing.expect(capabilities.corner_shapes.contains(.round));
    try testing.expect(capabilities.sharing.subsetOf(declaredSharing(Backend)));
}

fn declaredSharing(comptime Backend: type) contract.SharingKinds {
    return if (@hasDecl(Backend, "zui_sharing")) Backend.zui_sharing else .initEmpty();
}

fn expectTexturesUpdateInPart(backend: anytype, capabilities: contract.Capabilities) !void {
    const uses: contract.TextureUses = if (capabilities.read_back) .initMany(&.{ .sampled, .read_back }) else .initOne(.sampled);
    const size: [2]u32 = .{ 8, 8 };
    try backend.zuiCreateTexture(texture(0), .{ .size = size, .format = .rgba8_unorm, .uses = uses });
    defer backend.zuiDestroyTexture(texture(0));
    var expected: [8 * 8 * 4]u8 = undefined;
    for (&expected, 0..) |*byte, index| byte.* = @intCast(index % 251);
    try backend.zuiWriteTexture(texture(0), .whole(size), &expected);
    const region: contract.PixelRegion = .{ .x = 2, .y = 3, .width = 3, .height = 2 };
    const patch: [3 * 2 * 4]u8 = @splat(0xaa);
    try backend.zuiWriteTexture(texture(0), region, &patch);
    for (region.y..region.y + region.height) |row| @memset(expected[(row * size[0] + region.x) * 4 ..][0 .. region.width * 4], 0xaa);
    if (!capabilities.read_back) return;
    var read: [expected.len]u8 = undefined;
    try backend.zuiReadTexture(texture(0), .whole(size), &read);
    try testing.expectEqualSlices(u8, &expected, &read);
    var read_patch: [patch.len]u8 = undefined;
    try backend.zuiReadTexture(texture(0), region, &read_patch);
    try testing.expectEqualSlices(u8, &patch, &read_patch);

    try backend.zuiCreateTexture(texture(1), .{ .size = .{ 4, 2 }, .format = .rg8_unorm, .uses = uses });
    defer backend.zuiDestroyTexture(texture(1));
    const coverage: [4 * 2 * 2]u8 = .{ 0, 255, 0, 128, 0, 64, 0, 0, 0, 1, 0, 2, 0, 3, 0, 4 };
    try backend.zuiWriteTexture(texture(1), .whole(.{ 4, 2 }), &coverage);
    var read_coverage: [coverage.len]u8 = undefined;
    try backend.zuiReadTexture(texture(1), .whole(.{ 4, 2 }), &read_coverage);
    try testing.expectEqualSlices(u8, &coverage, &read_coverage);
}

fn expectRefusals(backend: anytype, capabilities: contract.Capabilities) !void {
    const oversize: contract.TextureDescription = .{ .size = .{ capabilities.max_texture_side + 1, 1 }, .format = .rgba8_unorm };
    try testing.expectError(error.Unsupported, backend.zuiCreateTexture(texture(0), oversize));
    try backend.zuiCreateTexture(texture(0), oversize.withSize(.{ capabilities.max_texture_side, 1 }));
    backend.zuiDestroyTexture(texture(0));

    const size: [2]u32 = .{ 256, 128 };
    try backend.zuiCreateTexture(texture(0), .{ .size = size, .format = .rgba8_unorm });
    defer backend.zuiDestroyTexture(texture(0));
    var past_staging: [256 * 128 * 4]u8 = undefined;
    @memset(&past_staging, 0);
    try testing.expectError(error.StagingFull, backend.zuiWriteTexture(texture(0), .whole(size), &past_staging));
    try backend.zuiExecute(&.{});
    try backend.zuiWriteTexture(texture(0), .whole(.{ 256, 64 }), past_staging[0 .. 256 * 64 * 4]);
    try backend.zuiExecute(&.{});
}

fn expectClearsAndKeeps(backend: anytype, capabilities: contract.Capabilities) !void {
    try expectClear(backend, capabilities, .rgba8_unorm, .{ 0.2, 0.4, 0.6, 1 }, &.{ 51, 102, 153, 255 });
    if (!capabilities.render_target_formats.contains(.rgba16_float)) return;
    var past_white: [8]u8 = undefined;
    for ([_]f16{ 1.5, 0.5, 0.25, 1 }, 0..) |channel, index| std.mem.writeInt(u16, past_white[index * 2 ..][0..2], @bitCast(channel), .little);
    try expectClear(backend, capabilities, .rgba16_float, .{ 1.5, 0.5, 0.25, 1 }, &past_white);
}

fn expectClear(backend: anytype, capabilities: contract.Capabilities, format: contract.TextureFormat, color: [4]f32, expected_texel: []const u8) !void {
    const size: [2]u32 = .{ 4, 4 };
    const uses: contract.TextureUses = if (capabilities.read_back) .initMany(&.{ .render_target, .read_back }) else .initOne(.render_target);
    try backend.zuiCreateTexture(texture(2), .{ .size = size, .format = format, .uses = uses });
    defer backend.zuiDestroyTexture(texture(2));
    try backend.zuiExecute(&.{.{ .target = .{ .texture = texture(2) }, .load = .{ .clear = color } }});
    try backend.zuiExecute(&.{.{ .target = .{ .texture = texture(2) } }});
    if (!capabilities.read_back) return;
    var read: [4 * 4 * 16]u8 = undefined;
    const texels = read[0 .. 4 * 4 * format.bytesPerTexel()];
    try backend.zuiReadTexture(texture(2), .whole(size), texels);
    var offset: usize = 0;
    while (offset < texels.len) : (offset += expected_texel.len) try testing.expectEqualSlices(u8, expected_texel, texels[offset..][0..expected_texel.len]);
}

fn expectPipelinesAndDraws(backend: anytype, maybe_pipeline: ?contract.PipelineDescription) !void {
    try testing.expectError(error.ShaderMissing, backend.zuiCreatePipeline(@enumFromInt(0), &empty_pipeline));
    const description = maybe_pipeline orelse return;
    const pipeline: contract.Pipeline = @enumFromInt(1);
    try backend.zuiCreatePipeline(pipeline, &description);

    const stride = @max(description.instance_stride, 1);
    try backend.zuiCreateBuffer(buffer(0), .{ .size = 2 * stride, .use = .instances });
    defer backend.zuiDestroyBuffer(buffer(0));
    try backend.zuiCreateBuffer(buffer(1), .{ .size = contract.uniform_alignment * 2, .use = .uniforms });
    defer backend.zuiDestroyBuffer(buffer(1));
    const zeros: [contract.uniform_alignment]u8 = @splat(0);
    try backend.zuiWriteBuffer(buffer(1), contract.uniform_alignment, &zeros);

    const size: [2]u32 = .{ 8, 8 };
    try backend.zuiCreateTexture(texture(3), .{ .size = size, .format = description.target_format, .uses = .initOne(.render_target) });
    defer backend.zuiDestroyTexture(texture(3));
    try backend.zuiCreateTexture(texture(4), .{ .size = .{ 2, 2 }, .format = .rgba8_unorm });
    defer backend.zuiDestroyTexture(texture(4));
    var draw: contract.Draw = .{
        .pipeline = pipeline,
        .instance_count = 2,
        .instances = .{ .buffer = buffer(0), .size = 2 * stride },
        .scissor = .{ .x = 2, .y = 2, .width = 4, .height = 4 },
    };
    draw.uniforms[0] = .{ .buffer = buffer(1), .offset = contract.uniform_alignment, .size = contract.uniform_alignment };
    draw.textures[0] = texture(4);
    try backend.zuiExecute(&.{
        .{ .target = .{ .texture = texture(3) }, .load = .{ .clear = .{ 0, 0, 0, 1 } }, .draws = &.{draw} },
        .{ .target = .{ .texture = texture(3) }, .draws = &.{ draw, draw } },
    });
}

const ring_length = 3;

/// The suite's passes stand in for the producer.
fn expectTextureRing(backend: anytype, capabilities: contract.Capabilities) !void {
    const Backend = @TypeOf(backend.*);
    const size: [2]u32 = .{ 4, 4 };
    const drawn_fence: contract.Fence = @enumFromInt(0);
    const shown_fence: contract.Fence = @enumFromInt(1);
    try backend.zuiCreateFence(drawn_fence);
    defer backend.zuiDestroyFence(drawn_fence);
    try backend.zuiCreateFence(shown_fence);
    defer backend.zuiDestroyFence(shown_fence);
    try testing.expectEqual(0, backend.zuiFenceCompleted(drawn_fence));
    const uses: contract.TextureUses = if (capabilities.read_back) .initMany(&.{ .sampled, .render_target, .read_back }) else .initMany(&.{ .sampled, .render_target });
    var textures: [ring_length]contract.Texture = undefined;
    for (&textures, 0..) |*made, index| {
        made.* = texture(@intCast(index));
        try backend.zuiCreateTexture(made.*, .{ .size = size, .format = .rgba8_unorm, .uses = uses });
    }
    defer for (textures) |made| backend.zuiDestroyTexture(made);
    const target = texture(ring_length);
    try backend.zuiCreateTexture(target, .{ .size = size, .format = .rgba8_unorm, .uses = uses });
    defer backend.zuiDestroyTexture(target);
    const for_producer = texture(ring_length + 1);
    try backend.zuiCreateTexture(for_producer, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .drawn_into }) });
    defer backend.zuiDestroyTexture(for_producer);
    if (Backend.zui_api != .recording) try testing.expect(backend.zuiNativeDevice() != .recording);
    try testing.expect(backend.zuiNativeTexture(for_producer).texture != 0);

    const Reached = struct {
        fn isFinished(asked: @TypeOf(backend), signal: contract.FenceValue, _: u64) bool {
            return asked.zuiFenceCompleted(signal.fence) >= signal.value;
        }
    };
    var ring: embedding.TextureRing = .init(&textures, drawn_fence);
    try testing.expectEqual(null, ring.holdNewest(backend, Reached.isFinished, 1));
    var last_shown: ?u8 = null;
    for (1..8) |frame| {
        const lent = ring.acquire() orelse return error.RingLentNothing;
        const index = ring.indexBeingDrawn(lent.value).?;
        try testing.expect(index != last_shown);
        const level: f32 = @as(f32, @floatFromInt(frame * 20)) / 255.0;
        try backend.zuiExecute(&.{.{
            .target = .{ .texture = textures[index] },
            .load = .{ .clear = .{ level, 0, 0, 1 } },
            .signals = &.{.{ .fence = drawn_fence, .value = lent.value }},
        }});
        _ = ring.finish(lent);
        if (capabilities.read_back) {
            var read: [4 * 4 * 4]u8 = undefined;
            try backend.zuiReadTexture(textures[index], .whole(size), &read);
            try testing.expectEqualSlices(u8, &.{ @intCast(frame * 20), 0, 0, 255 }, read[0..4]);
            try testing.expect(backend.zuiFenceCompleted(drawn_fence) >= lent.value);
        }
        const shown = ring.holdNewest(backend, Reached.isFinished, frame) orelse continue;
        if (capabilities.read_back) try testing.expectEqual(index, shown);
        try backend.zuiExecute(&.{.{
            .target = .{ .texture = target },
            .load = .{ .clear = @splat(0) },
            .waits = &.{.{ .fence = drawn_fence, .value = ring.finished_at[shown] }},
            .signals = &.{.{ .fence = shown_fence, .value = frame }},
        }});
        last_shown = shown;
        if (capabilities.read_back) {
            var read: [4 * 4 * 4]u8 = undefined;
            try backend.zuiReadTexture(target, .whole(size), &read);
        }
        ring.releaseThrough(backend.zuiFenceCompleted(shown_fence));
    }
}

fn expectSwapchain(backend: anytype, surface: zui.Surface) !void {
    const swapchain: contract.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try backend.zuiPresent(swapchain);
    try backend.zuiResizeSwapchain(swapchain, .{ 32, 8 });
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    try backend.zuiPresent(swapchain);
}

const TimedCall = enum { create_texture, write_texture, destroy_texture, create_swapchain, execute, present, resize_swapchain, destroy_swapchain };

const CallTimes = struct {
    io: std.Io,
    quickest_ns: std.EnumArray(TimedCall, u64) = .initFill(std.math.maxInt(u64)),
    longest_ns: u64 = 0,
    longest_call: TimedCall = .execute,
    started: std.Io.Timestamp = .zero,

    fn begin(times: *CallTimes) void {
        times.started = std.Io.Clock.awake.now(times.io);
    }

    fn end(times: *CallTimes, call: TimedCall) void {
        const elapsed: u64 = @intCast(times.started.durationTo(std.Io.Clock.awake.now(times.io)).nanoseconds);
        times.quickest_ns.set(call, @min(times.quickest_ns.get(call), elapsed));
        if (elapsed <= times.longest_ns) return;
        times.longest_ns = elapsed;
        times.longest_call = call;
    }
};

const frame_ns = std.time.ns_per_s / 60;
const other_work_rounds = 6;

/// A call that waited for the other queue would end only after its job, so
/// the job still running at the end proves that none did, however busy the
/// machine. Each call's quickest round is held to a frame, as a slower one
/// may be the machine's.
fn expectNoWaitForOtherWork(backend: anytype, surface: zui.Surface, other_work: OtherWork) !void {
    const swapchain: contract.Swapchain = @enumFromInt(0);
    const sizes = [2][2]u32{ .{ 64, 32 }, .{ 96, 48 } };
    const texture_size: [2]u32 = .{ 64, 64 };
    const texels: [64 * 64 * 4]u8 = @splat(0x7f);
    var times: CallTimes = .{ .io = other_work.io };
    try other_work.start(other_work.context);
    defer other_work.waitUntilDone(other_work.context);
    for (0..other_work_rounds) |round| {
        times.begin();
        try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
        times.end(.create_swapchain);
        times.begin();
        try backend.zuiCreateTexture(texture(0), .{ .size = texture_size, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .render_target, .read_back }) });
        times.end(.create_texture);
        times.begin();
        try backend.zuiWriteTexture(texture(0), .whole(texture_size), &texels);
        times.end(.write_texture);
        for (sizes) |size| {
            times.begin();
            try backend.zuiExecute(&.{
                .{ .target = .{ .texture = texture(0) }, .load = .{ .clear = @splat(1) } },
                .{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } },
            });
            times.end(.execute);
            times.begin();
            try backend.zuiPresent(swapchain);
            times.end(.present);
            times.begin();
            try backend.zuiResizeSwapchain(swapchain, size);
            times.end(.resize_swapchain);
        }
        var read: [4]u8 = undefined;
        try backend.zuiReadTexture(texture(0), .{ .width = 1, .height = 1 }, &read);
        try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
        times.begin();
        backend.zuiDestroyTexture(texture(0));
        times.end(.destroy_texture);
        times.begin();
        backend.zuiDestroySwapchain(swapchain);
        times.end(.destroy_swapchain);
        if (!other_work.isRunning(other_work.context)) {
            std.debug.print("the other queue's job ended in round {d} of {d}: a call waited for it, or it is shorter than a second; {t} took longest, {d} us\n", .{ round + 1, other_work_rounds, times.longest_call, times.longest_ns / std.time.ns_per_us });
            return error.WaitedForOtherWork;
        }
    }
    for (std.enums.values(TimedCall)) |call| {
        if (times.quickest_ns.get(call) <= frame_ns) continue;
        std.debug.print("{t} took {d} us at its quickest, longer than a frame\n", .{ call, times.quickest_ns.get(call) / std.time.ns_per_us });
        return error.CallLongerThanAFrame;
    }
}

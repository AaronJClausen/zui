const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("root.zig");

const testing = std.testing;

const wgsl_code: zui_gpu.ShaderCode = .{
    .vertex = .{ .code = "@vertex fn vertex_main() {}", .entry = "vertex_main" },
    .fragment = .{ .code = "@fragment fn fragment_main() {}", .entry = "fragment_main" },
};

const primitives_pipeline: zui_gpu.PipelineDescription = .{
    .name = "primitives",
    .shaders = .{ .wgsl = wgsl_code },
    .target_format = .rgba8_unorm,
    .instance_stride = 64,
};

const drawing_pipelines = [_]zui_gpu.PipelineDescription{primitives_pipeline};

const aurora: zui_gpu.MaterialDescription = .{ .name = "aurora", .shaders = .{ .wgsl = wgsl_code } };
const sheen: zui_gpu.MaterialDescription = .{ .name = "sheen", .shaders = .{ .wgsl = wgsl_code } };

const failing_vulkan = zui_gpu.Recording(.{ .api = .vulkan, .fail_at_start = error.DriverMissing });
const opengl = zui_gpu.Recording(.{ .api = .opengl });

test "the recording backend keeps the GPU contract" {
    try zui_gpu.expectGpuConforms(zui_gpu.Recording(.{}), testing.allocator, .{
        .pipeline = primitives_pipeline,
        .surface = .offscreen(.{ .pixel_size = .{ 16, 16 } }),
    });
}

test "the recording backend checks as a backend of the contract" {
    comptime zui_gpu.check(zui_gpu.Recording(.{}));
    comptime zui.checkGpu(zui_gpu.Recording(.{}), zui_gpu);
}

test "a renderer built with two backends starts the second when the first fails, and says why" {
    var gpu: zui_gpu.Gpu(.{ failing_vulkan, opengl }) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(1, report.started);
    try testing.expectEqual(zui_gpu.Api.opengl, report.startedApi());
    try testing.expectEqual(zui_gpu.Api.vulkan, report.attempts[0].api);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.DriverMissing }, report.attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Outcome.started, report.attempts[1].outcome);
    try testing.expectEqual(zui_gpu.Api.opengl, gpu.capabilities().api);
    try testing.expect(gpu.backendAt(0) == null);
    try testing.expect(gpu.backendAt(1) != null);
}

const vulkan_device: zui.AdoptedDevice = .{ .vulkan = .{
    .get_instance_proc_addr = 1,
    .instance = 1,
    .physical_device = 1,
    .device = 1,
    .api_version = 0,
    .queue_family = 0,
    .queue_index = 0,
    .extensions = &.{},
    .features = 0,
} };

test "a set of backends given a device tries only those that adopt its API" {
    const direct3d12 = zui_gpu.Recording(.{ .api = .direct3d12 });
    const vulkan = zui_gpu.Recording(.{ .api = .vulkan });
    var gpu: zui_gpu.Gpu(.{ direct3d12, opengl, vulkan }) = .{};
    try gpu.start(testing.allocator, .{ .start = .{ .adopt = vulkan_device }, .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.CannotAdopt }, report.attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.CannotAdopt }, report.attempts[1].outcome);
    try testing.expectEqual(zui_gpu.Api.vulkan, report.startedApi());
}

test "a start past its memory budget fails, and the diagnostics name the capacity that did not fit" {
    const memory_bytes = 1 << 20;
    var gpu: zui_gpu.Gpu(.{zui_gpu.Recording(.{ .memory_bytes = memory_bytes })}) = .{};
    try testing.expectError(error.NoBackendStarted, gpu.start(testing.allocator, .{ .start = .{ .memory_budget_bytes = memory_bytes - 1 } }));
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.OutOfMemory }, gpu.report().attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Capacity.textures, gpu.diagnostics.over_budget);
    try gpu.start(testing.allocator, .{ .start = .{ .memory_budget_bytes = memory_bytes } });
    defer gpu.stop();
    try testing.expectEqual(null, gpu.diagnostics.over_budget);
    try testing.expectEqual(memory_bytes, gpu.diagnostics.memory.held_bytes);
    try testing.expectEqual(memory_bytes, gpu.capabilities().device_memory_bytes);
    try testing.expectEqual(zui_gpu.QueuePriority.high, gpu.capabilities().queue_priority);
}

test "device memory is refused past its limit, naming the capacity, and the system's budget is read at most once a second" {
    var memory: zui_gpu.DeviceMemory = .{ .limit_bytes = 100 };
    try memory.take(60, .staging_bytes);
    try testing.expectError(error.OutOfMemory, memory.take(41, .buffers));
    try testing.expectEqual(zui_gpu.Capacity.buffers, memory.over_budget);
    memory.give(20);
    try memory.take(60, .textures);
    try testing.expect(memory.takeReading(5_000));
    try testing.expect(!memory.takeReading(5_999));
    try testing.expect(memory.takeReading(6_000));
    try testing.expect(!memory.report().exceedsSystemBudget());
    memory.system_budget_bytes = 99;
    try testing.expect(memory.report().exceedsSystemBudget());
}

test "the recording backend waits only for its own executes: the last presented at a resize, and the last at a read back" {
    var backend: zui_gpu.Recording(.{}) = .{};
    try backend.zuiStart(testing.allocator, &.{});
    defer backend.zuiStop();
    const surface: zui.Surface = .offscreen(.{ .pixel_size = .{ 16, 16 } });
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    const texture: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    try backend.zuiCreateTexture(texture, .{ .size = .{ 1, 1 }, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain } }});
    try backend.zuiPresent(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .texture = texture } }});
    try backend.zuiResizeSwapchain(swapchain, .{ 8, 8 });
    var read: [4]u8 = undefined;
    try backend.zuiReadTexture(texture, .whole(.{ 1, 1 }), &read);
    backend.zuiDestroyTexture(texture);
    backend.zuiDestroySwapchain(swapchain);
    var waits: [2]u64 = undefined;
    var wait_count: usize = 0;
    for (backend.calls()) |call| if (call == .wait) {
        waits[wait_count] = call.wait;
        wait_count += 1;
    };
    try testing.expectEqualSlices(u64, &.{ 1, 2 }, waits[0..wait_count]);
}

test "a backend switched off is not tried, the next is started, and the report says it was switched off" {
    const vulkan = zui_gpu.Recording(.{ .api = .vulkan });
    var gpu: zui_gpu.Gpu(.{ vulkan, opengl }) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines, .switched_off = .initOne(.vulkan) });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Outcome.switched_off, report.attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Api.opengl, report.startedApi());
}

test "with every backend switched off, start says none started" {
    var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .vulkan }), opengl }) = .{};
    try testing.expectError(error.NoBackendStarted, gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines, .switched_off = .initFull() }));
    defer gpu.stop();
    for (gpu.report().attempts) |attempt| try testing.expectEqual(zui_gpu.Outcome.switched_off, attempt.outcome);
    try testing.expect(!gpu.isStarted());
}

test "a backend that refuses a drawing pipeline is stopped and the next one started" {
    const refusing = zui_gpu.Recording(.{ .api = .direct3d12, .reject_pipeline = "primitives" });
    var gpu: zui_gpu.Gpu(.{ refusing, opengl }) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.PipelineRejected }, report.attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Api.opengl, report.startedApi());
}

test "with every backend failing, start says none started and why each failed" {
    const no_adapter = zui_gpu.Recording(.{ .api = .webgpu, .fail_at_start = error.NoSuitableAdapter });
    var gpu: zui_gpu.Gpu(.{ failing_vulkan, no_adapter }) = .{};
    try testing.expectError(error.NoBackendStarted, gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines }));
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(null, report.started);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.DriverMissing }, report.attempts[0].outcome);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.NoSuitableAdapter }, report.attempts[1].outcome);
    try testing.expect(!gpu.isStarted());
}

test "a lost device is reported by every call after it, and by the set of backends" {
    var gpu: zui_gpu.Gpu(.{opengl}) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const target = try gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm, .uses = .initOne(.render_target) });
    try gpu.execute(&.{.{ .target = .{ .texture = target }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try testing.expect(!gpu.lost());

    gpu.backendAt(0).?.loseDevice();
    try testing.expectError(error.DeviceLost, gpu.execute(&.{.{ .target = .{ .texture = target } }}));
    try testing.expect(gpu.lost());
    try testing.expectError(error.DeviceLost, gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm }));
    try testing.expectError(error.DeviceLost, gpu.writeTexture(target, .whole(.{ 4, 4 }), &@as([64]u8, @splat(0))));
    gpu.destroyTexture(target);

    gpu.stop();
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines });
    try testing.expect(!gpu.lost());
    _ = try gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm });
}

fn makePortraitAndAurora(gpu: anytype, phase: f32) !struct { zui_gpu.Image, zui_gpu.Material } {
    var pixels: [2 * 2 * 4]u8 = undefined;
    for (&pixels, 0..) |*byte, index| byte.* = @intCast(index * 16);
    const portrait = try gpu.makeImage(.{ .size = .{ 2, 2 }, .rgba = &pixels });
    const material: zui_gpu.Material = .{ .description = 0, .parameters = .{ phase, 0, 0, 0, 0, 0, 0, 0 } };
    return .{ portrait, material };
}

const Ui = zui.Context(.{
    .commands = .initOne(.material),
    .ImageHandle = zui_gpu.Image,
    .MaterialHandle = zui_gpu.Material,
});

test "an application makes an image and a material without naming a backend's types" {
    var gpu: zui_gpu.Gpu(.{ failing_vulkan, opengl }) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
    defer gpu.stop();
    const portrait, const material = try makePortraitAndAurora(&gpu, 0.25);
    defer gpu.destroyImage(portrait);

    const commands = [_]Ui.RenderCommand{
        .{ .bounds = .{ .width = 2, .height = 2 }, .id = 1, .payload = .{ .image = .{ .handle = portrait } } },
        .{ .bounds = .{ .width = 8, .height = 8 }, .id = 2, .payload = .{ .material = .{ .handle = material, .fallback = .rgb(0x10304a) } } },
    };
    try testing.expectEqual(portrait, commands[0].payload.image.handle);
    try testing.expectEqual(@as(zui_gpu.Pipeline, @enumFromInt(drawing_pipelines.len)), gpu.materialPipeline(commands[1].payload.material.handle, .rgba8_unorm));

    var updated: [4]u8 = .{ 1, 2, 3, 4 };
    try gpu.updateImage(portrait, .{ .x = 1, .y = 1, .width = 1, .height = 1 }, &updated);
    const backend = gpu.backendAt(1).?;
    try testing.expectEqual(zui_gpu.Call{ .write_texture = .{ .texture = portrait.texture, .region = .{ .x = 1, .y = 1, .width = 1, .height = 1 } } }, backend.calls()[backend.calls().len - 1]);
}

test "a material whose pipeline the device did not make is drawn as its fallback and counted" {
    const refusing_sheen = zui_gpu.Recording(.{ .reject_pipeline = "sheen" });
    var gpu: zui_gpu.Gpu(.{refusing_sheen}) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines, .materials = &.{ aurora, sheen } });
    defer gpu.stop();
    try testing.expectEqual(1, gpu.report().materials_unavailable);
    try testing.expect(gpu.materialPipeline(.{ .description = 0 }, .rgba8_unorm) != null);
    try testing.expectEqual(null, gpu.materialPipeline(.{ .description = 1 }, .rgba8_unorm));
    try testing.expectEqual(1, gpu.diagnostics.lowered_materials);
}

test "each material has a pipeline for each target format, and one refused is one material unavailable" {
    const refusing_sheen = zui_gpu.Recording(.{ .reject_pipeline = "sheen" });
    var gpu: zui_gpu.Gpu(.{refusing_sheen}) = .{};
    try gpu.start(testing.allocator, .{
        .pipelines = &drawing_pipelines,
        .materials = &.{ aurora, sheen },
        .material_target = .{ .formats = &.{ .rgba8_unorm, .rgba16_float } },
    });
    defer gpu.stop();
    try testing.expectEqual(1, gpu.report().materials_unavailable);
    try testing.expectEqual(@as(zui_gpu.Pipeline, @enumFromInt(drawing_pipelines.len)), gpu.materialPipeline(.{ .description = 0 }, .rgba8_unorm).?);
    try testing.expectEqual(@as(zui_gpu.Pipeline, @enumFromInt(drawing_pipelines.len + 2)), gpu.materialPipeline(.{ .description = 0 }, .rgba16_float).?);
    try testing.expectEqual(null, gpu.materialPipeline(.{ .description = 1 }, .rgba16_float));
    try testing.expectEqual(null, gpu.materialPipeline(.{ .description = 0 }, .rg8_unorm));
}

test "a texture past its capacity is refused and counted with the peak it needed" {
    var gpu: zui_gpu.Gpu(.{opengl}) = .{};
    try gpu.start(testing.allocator, .{ .start = .{ .capacities = .{ .textures = 2 } }, .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const description: zui_gpu.TextureDescription = .{ .size = .{ 1, 1 }, .format = .rgba8_unorm };
    const first = try gpu.createTexture(description);
    _ = try gpu.createTexture(description);
    try testing.expectError(error.CapacityExceeded, gpu.createTexture(description));
    try testing.expectEqual(1, gpu.diagnostics.refused.get(.textures));
    try testing.expectEqual(3, gpu.diagnostics.peak.get(.textures));
    try testing.expectError(error.CapacityExceeded, gpu.diagnostics.check());
    gpu.destroyTexture(first);
    try testing.expectEqual(first, try gpu.createTexture(description));
}

test "more pipelines than the capacity is refused before any backend starts" {
    var gpu: zui_gpu.Gpu(.{opengl}) = .{};
    try testing.expectError(error.CapacityExceeded, gpu.start(testing.allocator, .{
        .start = .{ .capacities = .{ .pipelines = 1 } },
        .pipelines = &drawing_pipelines,
        .materials = &.{aurora},
    }));
    try testing.expectEqual(zui_gpu.Outcome.not_tried, gpu.report().attempts[0].outcome);
}

test "an execute of more draws than its capacity is refused whole" {
    var gpu: zui_gpu.Gpu(.{opengl}) = .{};
    try gpu.start(testing.allocator, .{ .start = .{ .capacities = .{ .draws = 1 } }, .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const target = try gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm, .uses = .initOne(.render_target) });
    const draw: zui_gpu.Draw = .{ .pipeline = @enumFromInt(0), .instance_count = 0 };
    try gpu.execute(&.{.{ .target = .{ .texture = target }, .draws = &.{draw} }});
    try testing.expectError(error.CapacityExceeded, gpu.execute(&.{.{ .target = .{ .texture = target }, .draws = &.{ draw, draw } }}));
    try testing.expectEqual(2, gpu.diagnostics.peak.get(.draws));
}

test "nothing is allocated after start" {
    var counting: std.testing.FailingAllocator = .init(testing.allocator, .{});
    var gpu: zui_gpu.Gpu(.{ failing_vulkan, opengl }) = .{};
    try gpu.start(counting.allocator(), .{ .pipelines = &drawing_pipelines, .materials = &.{aurora} });
    const allocations = counting.allocations;
    for (0..3) |_| {
        const target = try gpu.createTexture(.{ .size = .{ 8, 8 }, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
        const swapchain = try gpu.createSwapchain(.offscreen(.{ .pixel_size = .{ 8, 8 } }), .{ .size = .{ 8, 8 } });
        try gpu.execute(&.{
            .{ .target = .{ .texture = target }, .load = .{ .clear = .{ 1, 0, 0, 1 } } },
            .{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 1, 0, 1 } } },
        });
        try gpu.present(swapchain);
        var read: [8 * 8 * 4]u8 = undefined;
        try gpu.readTexture(target, .whole(.{ 8, 8 }), &read);
        gpu.destroySwapchain(swapchain);
        gpu.destroyTexture(target);
    }
    try testing.expectEqual(allocations, counting.allocations);
    gpu.stop();
    try testing.expectEqual(counting.allocations, counting.deallocations);
}

test "a swapchain is drawn into, presented, and resized" {
    var gpu: zui_gpu.Gpu(.{opengl}) = .{};
    try gpu.start(testing.allocator, .{ .pipelines = &drawing_pipelines });
    defer gpu.stop();
    const surface: zui.Surface = .offscreen(.{ .pixel_size = .{ 2, 1 } });
    const swapchain = try gpu.createSwapchain(surface, .of(surface));
    try gpu.execute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0.6, 1 } } }});
    try gpu.present(swapchain);
    const backend = gpu.backendAt(0).?;
    try testing.expectEqualSlices(u8, &.{ 51, 102, 153, 255, 51, 102, 153, 255 }, backend.swapchainTexels(swapchain));
    try gpu.resizeSwapchain(swapchain, .{ 3, 3 });
    try testing.expectEqual(3 * 3 * 4, backend.swapchainTexels(swapchain).len);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    try testing.expectError(error.SurfaceUnsupported, gpu.createSwapchain(.{ .window = .main, .pixel_size = .{ 16, 16 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 1 } } } }, .{ .size = .{ 2, 2 } }));
}

test "a backend makes nothing to share unless it is asked to" {
    var gpu: zui_gpu.Gpu(.{zui_gpu.Recording(.{})}) = .{};
    try gpu.start(testing.allocator, .{});
    try testing.expectEqual(null, gpu.nativeDevice());
    try testing.expectError(error.Unsupported, gpu.createFence());
    try testing.expectError(error.Unsupported, gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .drawn_into }) }));
    gpu.stop();

    try gpu.start(testing.allocator, .{ .start = .{ .sharing = .initOne(.within_device) } });
    defer gpu.stop();
    try testing.expectEqual(zui_gpu.NativeDevice.recording, gpu.nativeDevice().?);
    const fence = try gpu.createFence();
    const texture = try gpu.createTexture(.{ .size = .{ 4, 4 }, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .render_target }) });
    try gpu.execute(&.{.{ .target = .{ .texture = texture }, .signals = &.{.{ .fence = fence, .value = 7 }} }});
    try testing.expectEqual(7, gpu.fenceCompleted(fence));
    gpu.destroyFence(fence);
}

test "a producer's pictures reach the recording backend from another thread" {
    if (@import("builtin").single_threaded or @import("builtin").os.tag == .freestanding) return error.SkipZigTest;
    var backend: zui_gpu.Recording(.{}) = .{};
    try backend.zuiStart(testing.allocator, &zui_gpu.producer_start_options);
    defer backend.zuiStop();
    try zui_gpu.expectProducerConforms(&backend, zui_gpu.RecordingPictureProducer, testing.allocator, testing.io);
}

/// Declares what content drawn in another process needs, implemented by
/// nothing: the contract can express it before any backend does.
const SharingBackend = struct {
    pub const zui_api: zui_gpu.Api = .vulkan;
    pub const zui_surfaces: zui.SurfaceKinds = .initOne(.wayland);
    pub const zui_sharing: zui_gpu.SharingKinds = .initFull();

    pub fn zuiStart(_: *SharingBackend, _: std.mem.Allocator, _: *const zui_gpu.StartOptions) zui_gpu.StartError!void {
        return error.DriverMissing;
    }
    pub fn zuiStop(_: *SharingBackend) void {}
    pub fn zuiCapabilities(_: *const SharingBackend) zui_gpu.Capabilities {
        unreachable;
    }
    pub fn zuiCreatePipeline(_: *SharingBackend, _: zui_gpu.Pipeline, _: *const zui_gpu.PipelineDescription) zui_gpu.PipelineError!void {}
    pub fn zuiCreateTexture(_: *SharingBackend, _: zui_gpu.Texture, _: zui_gpu.TextureDescription) zui_gpu.ResourceError!void {}
    pub fn zuiWriteTexture(_: *SharingBackend, _: zui_gpu.Texture, _: zui_gpu.PixelRegion, _: []const u8) zui_gpu.WriteError!void {}
    pub fn zuiDestroyTexture(_: *SharingBackend, _: zui_gpu.Texture) void {}
    pub fn zuiCreateBuffer(_: *SharingBackend, _: zui_gpu.Buffer, _: zui_gpu.BufferDescription) zui_gpu.ResourceError!void {}
    pub fn zuiWriteBuffer(_: *SharingBackend, _: zui_gpu.Buffer, _: u32, _: []const u8) zui_gpu.WriteError!void {}
    pub fn zuiDestroyBuffer(_: *SharingBackend, _: zui_gpu.Buffer) void {}
    pub fn zuiCreateSwapchain(_: *SharingBackend, _: zui_gpu.Swapchain, _: zui.Surface, _: zui_gpu.SwapchainDescription) zui_gpu.SwapchainError!void {}
    pub fn zuiResizeSwapchain(_: *SharingBackend, _: zui_gpu.Swapchain, _: [2]u32) zui_gpu.SwapchainError!void {}
    pub fn zuiDestroySwapchain(_: *SharingBackend, _: zui_gpu.Swapchain) void {}
    pub fn zuiExecute(_: *SharingBackend, _: []const zui_gpu.Pass) zui_gpu.ExecuteError!void {}
    pub fn zuiPresent(_: *SharingBackend, _: zui_gpu.Swapchain) zui_gpu.PresentError!void {}
    pub fn zuiReadTexture(_: *SharingBackend, _: zui_gpu.Texture, _: zui_gpu.PixelRegion, _: []u8) zui_gpu.ReadError!void {}
    pub fn zuiCreateFence(_: *SharingBackend, _: zui_gpu.Fence) zui_gpu.ResourceError!void {}
    pub fn zuiDestroyFence(_: *SharingBackend, _: zui_gpu.Fence) void {}
    pub fn zuiFenceCompleted(_: *SharingBackend, _: zui_gpu.Fence) u64 {
        return 0;
    }
    pub fn zuiNativeDevice(_: *SharingBackend) zui_gpu.NativeDevice {
        return .recording;
    }
    pub fn zuiNativeTexture(_: *SharingBackend, _: zui_gpu.Texture) zui_gpu.NativeTexture {
        return .{ .texture = 0 };
    }
    pub fn zuiNativeFence(_: *SharingBackend, _: zui_gpu.Fence) u64 {
        return 0;
    }
    pub fn zuiProducerFinished(_: *SharingBackend, _: zui_gpu.FenceValue, _: u64) bool {
        return false;
    }
    pub fn zuiExport(_: *SharingBackend, _: zui_gpu.Shareable) zui_gpu.ShareError!zui_gpu.SharedHandle {
        return error.Unsupported;
    }
    pub fn zuiImport(_: *SharingBackend, _: zui_gpu.Shareable, _: zui_gpu.SharedHandle) zui_gpu.ShareError!void {
        return error.Unsupported;
    }
};

test "a texture and a fence shared with another process are expressible in the contract" {
    comptime zui_gpu.check(SharingBackend);
    const description: zui_gpu.TextureDescription = .{ .size = .{ 256, 256 }, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .render_target }) };
    const minimap: zui_gpu.Shareable = .{ .texture = .{ .texture = @enumFromInt(3), .description = description } };
    const finished: zui_gpu.Shareable = .{ .fence = @enumFromInt(1) };
    const handles = [_]zui_gpu.SharedHandle{
        .{ .windows_handle = 0x1234 },
        .{ .dma_buf = .{ .file_descriptor = 7, .modifier = 0x0100000000000001, .stride = 1024 } },
        .{ .sync_file = 8 },
        .{ .io_surface = 42 },
        .{ .mach_port = 9 },
    };
    var backend: SharingBackend = .{};
    try testing.expectError(error.Unsupported, backend.zuiImport(minimap, handles[1]));
    try testing.expectError(error.Unsupported, backend.zuiExport(finished));
    try testing.expectEqual(5, handles.len);

    var gpu: zui_gpu.Gpu(.{SharingBackend}) = .{};
    try testing.expectError(error.NoBackendStarted, gpu.start(testing.allocator, .{}));
}

const every_primitive_pipeline = pipelines: {
    var descriptions: []const zui_gpu.PipelineDescription = &.{};
    for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        for ([_]zui_gpu.TextureFormat{ .rgba8_unorm, .rgba16_float }) |target_format| {
            for (std.enums.values(zui_gpu.Blend)) |blend| {
                descriptions = descriptions ++ .{zui_gpu.pipelines.primitives(.{ .colors = colors, .target_format = target_format, .blend = blend })};
            }
        }
    }
    break :pipelines descriptions[0..].*;
};

test "the primitive pipelines have code in every language" {
    try testing.expectEqual(8, every_primitive_pipeline.len);
    for (&every_primitive_pipeline) |*description| {
        for (std.enums.values(zui_gpu.ShaderLanguage)) |language| {
            try testing.expect(description.codeFor(language) != null);
        }
        const glsl = description.shaders.glsl.?;
        const glsl_es = description.shaders.glsl_es.?;
        try testing.expectStringStartsWith(glsl.vertex.code, "#version 330 core\n");
        try testing.expectStringStartsWith(glsl.fragment.code, "#version 330 core\n");
        try testing.expectStringStartsWith(glsl_es.vertex.code, "#version 300 es\n");
        try testing.expectStringStartsWith(glsl_es.fragment.code, "#version 300 es\n");
    }
}

test "a primitive variant's HLSL and MSL are the one program's, and its GLSL and WGSL its own" {
    inline for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        const every_primitive = zui_gpu.pipelines.primitives(.{ .colors = colors });
        inline for (zui_gpu.pipelines.PrimitiveVariant.all, 0..) |variant, index| {
            try testing.expectEqual(index, variant.index());
            const variant_pipeline = zui_gpu.pipelines.primitiveVariant(.{ .colors = colors, .variant = variant });
            for (std.enums.values(zui_gpu.ShaderLanguage)) |language| try testing.expect(variant_pipeline.codeFor(language) != null);
            try testing.expectEqual(every_primitive.instance_stride, variant_pipeline.instance_stride);
            try testing.expectEqualSlices(u8, every_primitive.shaders.hlsl.?.fragment.code, variant_pipeline.shaders.hlsl.?.fragment.code);
            try testing.expectEqualStrings(every_primitive.shaders.msl.?.fragment.code, variant_pipeline.shaders.msl.?.fragment.code);
            try testing.expectEqualStrings(every_primitive.shaders.glsl.?.vertex.code, variant_pipeline.shaders.glsl.?.vertex.code);
            try testing.expect(std.mem.indexOf(u8, variant_pipeline.shaders.glsl.?.fragment.code, "#define ZUI_UNTRANSFORMED\n") != null);
            try testing.expect(std.mem.indexOf(u8, variant_pipeline.shaders.wgsl.?.fragment.code, "const ZUI_UNTRANSFORMED = true;\n") != null);
            try testing.expect(!std.mem.eql(u8, every_primitive.shaders.spirv.?.fragment.code, variant_pipeline.shaders.spirv.?.fragment.code));
        }
        try testing.expect(std.mem.indexOf(u8, every_primitive.shaders.glsl.?.fragment.code, "#define ZUI_UNTRANSFORMED") == null);
        try testing.expect(std.mem.indexOf(u8, every_primitive.shaders.wgsl.?.fragment.code, "const ZUI_UNTRANSFORMED = false;\n") != null);
    }
}

test "a backend that prefers narrow programs makes them after the drawing pipelines, before the materials, and one that does not makes none" {
    inline for (.{ false, true }) |prefers| {
        var gpu: zui_gpu.Gpu(.{zui_gpu.Recording(.{ .prefers_narrow_programs = prefers })}) = .{};
        try gpu.start(testing.allocator, .{
            .pipelines = &.{zui_gpu.pipelines.primitives(.{})},
            .narrow_pipelines = &.{zui_gpu.pipelines.primitiveVariant(.{ .variant = .{ .drawn = .glyphs } })},
            .materials = &.{sheen_materials[0]},
        });
        defer gpu.stop();
        try testing.expectEqual(prefers, gpu.capabilities().prefers_narrow_programs);
        try testing.expectEqual(prefers, gpu.narrow_pipelines_made);
        const sheen_pipeline: zui_gpu.Pipeline = @enumFromInt(if (prefers) 2 else 1);
        try testing.expectEqual(sheen_pipeline, gpu.materialPipeline(.{ .description = 0 }, .rgba8_unorm).?);
    }
}

const every_pass_pipeline = [_]zui_gpu.PipelineDescription{
    zui_gpu.pipelines.blurHorizontally(.{}),
    zui_gpu.pipelines.blurHorizontally(.{ .target_format = .rgba8_unorm }),
    zui_gpu.pipelines.blurredBackdrop(.{}),
    zui_gpu.pipelines.blurredBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
    zui_gpu.pipelines.reducedBackdrop(),
    zui_gpu.pipelines.blurVertically(),
    zui_gpu.pipelines.enlargedBackdrop(.{}),
    zui_gpu.pipelines.enlargedBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
    zui_gpu.pipelines.present(.{}),
    zui_gpu.pipelines.present(.{ .output = .scrgb_fp16 }),
};

const sheen_materials = [_]zui_gpu.MaterialDescription{
    zui_gpu.pipelines.sheenMaterial(.color),
    zui_gpu.pipelines.sheenMaterial(.extended_color),
};

const every_drawing_pipeline = every_primitive_pipeline ++ every_pass_pipeline ++ .{
    pipelineOfMaterial(sheen_materials[0], .rgba8_unorm, 64),
    pipelineOfMaterial(sheen_materials[1], .rgba16_float, 72),
};

fn pipelineOfMaterial(material: zui_gpu.MaterialDescription, format: zui_gpu.TextureFormat, instance_stride: u32) zui_gpu.PipelineDescription {
    return .{ .name = material.name, .shaders = material.shaders, .target_format = format, .instance_stride = instance_stride };
}

test "the blur's passes, the sheen material and the present have code in every language" {
    for (every_drawing_pipeline[every_primitive_pipeline.len..]) |description| {
        for (std.enums.values(zui_gpu.ShaderLanguage)) |language| {
            try testing.expect(description.codeFor(language) != null);
        }
        try testing.expectStringStartsWith(description.shaders.glsl.?.fragment.code, "#version 330 core\n");
        try testing.expectStringStartsWith(description.shaders.glsl_es.?.fragment.code, "#version 300 es\n");
    }
}

test "the pattern material has code in every language" {
    const pattern = zui_gpu.pipelines.patternMaterial(.color);
    try testing.expectEqualStrings("pattern", pattern.name);
    for (std.enums.values(zui_gpu.ShaderLanguage)) |language| {
        try testing.expect(pipelineOfMaterial(pattern, .rgba8_unorm, 64).codeFor(language) != null);
    }
    const primitive_shaders = zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders;
    try testing.expectEqual(primitive_shaders.spirv.?.vertex.code, zui_gpu.pipelines.patternMaterial(.extended_color).shaders.spirv.?.vertex.code);
}

test "a pattern material packs its colors two channels to a parameter, then its pattern, phase and wave" {
    const sea: zui_gpu.Material.PatternMaterial = .{ .pattern = .aurora, .first = .rgba(0x10304aff), .second = .rgba(0x40e0a080), .phase = 0.25, .scale = 64, .description = 2 };
    const material = sea.material();
    try testing.expectEqual(2, material.description);
    try testing.expectEqual(zui_gpu.MaterialParameters{ 0x10 * 256 + 0x30, 0x4a * 256 + 0xff, 0x40 * 256 + 0xe0, 0xa0 * 256 + 0x80, 2, 0.25, 64, 0 }, material.parameters);
}

test "a pass with no instances covers its target, and a pass over a primitive reads its record" {
    for ([_]zui_gpu.PipelineDescription{ zui_gpu.pipelines.blurHorizontally(.{}), zui_gpu.pipelines.present(.{}) }) |description| {
        try testing.expectEqual(0, description.instance_stride);
        try testing.expect(std.mem.indexOf(u8, description.shaders.glsl.?.vertex.code, "in uvec4 instance_header") == null);
    }
    try testing.expectEqual(64, zui_gpu.pipelines.blurredBackdrop(.{}).instance_stride);
    try testing.expectEqual(72, zui_gpu.pipelines.blurredBackdrop(.{ .colors = .extended_color }).instance_stride);
    const primitive_vertex = zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders.spirv.?.vertex.code;
    try testing.expectEqual(primitive_vertex, zui_gpu.pipelines.blurredBackdrop(.{ .colors = .extended_color }).shaders.spirv.?.vertex.code);
    try testing.expectEqual(primitive_vertex, zui_gpu.pipelines.sheenMaterial(.extended_color).shaders.spirv.?.vertex.code);
    const primitive_hlsl_vertex = zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders.hlsl.?.vertex.code;
    try testing.expectEqual(primitive_hlsl_vertex, zui_gpu.pipelines.blurredBackdrop(.{ .colors = .extended_color }).shaders.hlsl.?.vertex.code);
    try testing.expectEqual(primitive_hlsl_vertex, zui_gpu.pipelines.sheenMaterial(.extended_color).shaders.hlsl.?.vertex.code);
    try testing.expectEqual(zui_gpu.TextureFormat.rgba8_unorm, zui_gpu.pipelines.present(.{}).target_format);
    try testing.expectEqual(zui_gpu.TextureFormat.rgba16_float, zui_gpu.pipelines.present(.{ .output = .scrgb_fp16 }).target_format);
}

test "each pass reads its source and its own uniforms by the names an OpenGL backend looks up" {
    const names = zui_gpu.pipelines.opengl_names;
    const source = names.textures[zui_gpu.pipelines.texture_slots.source];
    const draw = names.uniform_blocks[zui_gpu.pipelines.uniform_ranges.draw];
    const pass = names.uniform_blocks[zui_gpu.pipelines.uniform_ranges.pass];
    for ([_]zui_gpu.PipelineDescription{ zui_gpu.pipelines.blurHorizontally(.{}), zui_gpu.pipelines.blurredBackdrop(.{}), zui_gpu.pipelines.reducedBackdrop(), zui_gpu.pipelines.enlargedBackdrop(.{}), zui_gpu.pipelines.present(.{ .output = .scrgb_fp16 }) }) |description| {
        const fragment = description.shaders.glsl_es.?.fragment.code;
        for ([_][]const u8{ source, draw, pass }) |name| try testing.expect(std.mem.indexOf(u8, fragment, name) != null);
    }
    const sdr_present = zui_gpu.pipelines.present(.{}).shaders.glsl.?.fragment.code;
    try testing.expect(std.mem.indexOf(u8, sdr_present, "#define ZUI_PRESENT_SCRGB\n") == null);
    const sheen_fragment = zui_gpu.pipelines.sheenMaterial(.color).shaders.glsl.?.fragment.code;
    try testing.expect(std.mem.indexOf(u8, sheen_fragment, pass) != null);
    try testing.expect(std.mem.indexOf(u8, sheen_fragment, source) == null);
}

test "a reduced backdrop's uniforms hold the region's edges and the square's side" {
    const uniforms: zui_gpu.pipelines.BackdropReductionUniforms = .init(.{ .x = 4, .y = 6, .width = 20, .height = 10 }, 8);
    try testing.expectEqual([4]f32{ 4, 6, 24, 16 }, uniforms.region);
    try testing.expectEqual(8, uniforms.factor);
}

test "a blur's uniforms hold its region and two taps to an element" {
    const offsets = [_]f32{ 0, 1.4, -1.4 };
    const weights = [_]f32{ 0.5, 0.25, 0.25 };
    const uniforms: zui_gpu.pipelines.BlurUniforms = .init(.{ .x = 4, .y = 6, .width = 20, .height = 10 }, &offsets, &weights);
    try testing.expectEqual([4]f32{ 4, 6, 24, 16 }, uniforms.region);
    try testing.expectEqual(3, uniforms.tap_count);
    try testing.expectEqual([4]f32{ 0, 0.5, 1.4, 0.25 }, uniforms.taps[0]);
    try testing.expectEqual([4]f32{ -1.4, 0.25, 0, 0 }, uniforms.taps[1]);
    try testing.expectEqual([4]f32{ 0, 0, 0, 0 }, uniforms.taps[64]);
}

test "an application's material is the hook's fragment stage around its color function" {
    const color_function = "vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) { return fallback; }\n";
    const glsl_only = zui_gpu.pipelines.material(.{ .name = "plain", .color_function = color_function });
    try testing.expectEqual(null, glsl_only.shaders.spirv);
    try testing.expectEqual(null, glsl_only.shaders.hlsl);
    try testing.expectEqual(null, glsl_only.shaders.wgsl);
    try testing.expectEqual(null, glsl_only.shaders.msl);
    try testing.expect(std.mem.endsWith(u8, glsl_only.shaders.glsl.?.fragment.code, color_function));
    try testing.expectStringStartsWith(zui_gpu.pipelines.materialVulkanSource("plain", color_function), "#version 450\n");
    const sheen_shaders = comptime zui_gpu.pipelines.sheenMaterial(.color).shaders;
    const precompiled = zui_gpu.pipelines.material(.{
        .name = "plain",
        .colors = .extended_color,
        .color_function = color_function,
        .spirv_fragment = sheen_shaders.spirv.?.fragment.code,
        .hlsl_fragment = sheen_shaders.hlsl.?.fragment.code,
    });
    const primitive_shaders = zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders;
    try testing.expectEqual(sheen_shaders.spirv.?.fragment.code, precompiled.shaders.spirv.?.fragment.code);
    try testing.expectEqual(primitive_shaders.spirv.?.vertex.code, precompiled.shaders.spirv.?.vertex.code);
    try testing.expectEqual(sheen_shaders.hlsl.?.fragment.code, precompiled.shaders.hlsl.?.fragment.code);
    try testing.expectEqual(primitive_shaders.hlsl.?.vertex.code, precompiled.shaders.hlsl.?.vertex.code);
}

test "an application's HLSL material is the hook's fragment stage around its color function" {
    const color_function = "float4 zuiMaterialColor(float2 position, float2 size, float4 fallback) { return fallback; }\n";
    const source = zui_gpu.pipelines.materialHlslSource("plain", color_function);
    try testing.expect(std.mem.endsWith(u8, source, color_function));
    try testing.expect(std.mem.indexOf(u8, source, "float4 main(Varyings varyings) : SV_Target") != null);
    try testing.expect(std.mem.indexOf(u8, source, "cbuffer zui_uniforms_1 : register(b1)") != null);
}

test "an application's WGSL material is the hook's fragment stage around its color function" {
    const color_function = "fn zuiMaterialColor(point: vec2<f32>, size: vec2<f32>, fallback: vec4<f32>) -> vec4<f32> { return fallback; }\n";
    const source = zui_gpu.pipelines.materialWgslSource("plain", color_function);
    try testing.expect(std.mem.endsWith(u8, source, color_function));
    try testing.expect(std.mem.indexOf(u8, source, "@group(1) @binding(1) var<uniform> material_uniforms: MaterialUniforms;") != null);
    const with_wgsl = zui_gpu.pipelines.material(.{
        .name = "plain",
        .colors = .extended_color,
        .color_function = "vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) { return fallback; }\n",
        .wgsl_color_function = color_function,
    });
    try testing.expectEqualStrings(source, with_wgsl.shaders.wgsl.?.fragment.code);
    try testing.expectEqualStrings(zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders.wgsl.?.vertex.code, with_wgsl.shaders.wgsl.?.vertex.code);
}

test "each WGSL stage is one entry point, named as its description names it" {
    for (&every_drawing_pipeline) |*description| {
        const wgsl = description.shaders.wgsl.?;
        for ([_]struct { zui_gpu.ShaderStage, []const u8, []const u8 }{
            .{ wgsl.vertex, "@vertex\nfn ", "@fragment" },
            .{ wgsl.fragment, "@fragment\nfn ", "@vertex" },
        }) |stage_and_attributes| {
            const stage, const attribute, const other_attribute = stage_and_attributes;
            try testing.expectEqual(1, std.mem.count(u8, stage.code, attribute));
            try testing.expectEqual(0, std.mem.count(u8, stage.code, other_attribute));
            const entry_at = std.mem.indexOf(u8, stage.code, attribute).? + attribute.len;
            try testing.expectStringStartsWith(stage.code[entry_at..], stage.entry);
            try testing.expectEqual('(', stage.code[entry_at + stage.entry.len]);
        }
    }
}

test "the WGSL binds each texture, the sampler and each uniform block where webgpu_bindings says" {
    const bindings = zui_gpu.pipelines.webgpu_bindings;
    var texture_slots_seen: std.StaticBitSet(zui_gpu.max_texture_bindings) = .initEmpty();
    var declarations: usize = 0;
    for (&every_drawing_pipeline) |*description| {
        const wgsl = description.shaders.wgsl.?;
        for ([_][]const u8{ wgsl.vertex.code, wgsl.fragment.code }) |code| {
            var rest = code;
            while (std.mem.indexOf(u8, rest, "@group(")) |at| {
                rest = rest[at..];
                const line = rest[0 .. std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len];
                var numbers = std.mem.tokenizeAny(u8, line, "@group() binding");
                const group = try std.fmt.parseInt(u32, numbers.next().?, 10);
                const binding = try std.fmt.parseInt(u32, numbers.next().?, 10);
                const declared = line[std.mem.indexOf(u8, line, " var").? + " var".len ..];
                const name = std.mem.trimStart(u8, declared[0..std.mem.indexOfScalar(u8, declared, ':').?], "<uniform> ");
                if (std.mem.startsWith(u8, declared, "<uniform> ")) {
                    try testing.expectEqual(bindings.uniform_group, group);
                    const range: u32 = if (std.mem.eql(u8, name, "draw_uniforms")) zui_gpu.pipelines.uniform_ranges.draw else zui_gpu.pipelines.uniform_ranges.pass;
                    try testing.expectEqual(range, binding);
                } else if (std.mem.eql(u8, name, "zui_sampler")) {
                    try testing.expectEqual(bindings.texture_group, group);
                    try testing.expectEqual(bindings.sampler_binding, binding);
                } else {
                    try testing.expectEqual(bindings.texture_group, group);
                    try testing.expectEqual(binding, try std.fmt.parseInt(u32, name["zui_texture_".len..], 10));
                    try testing.expectStringEndsWith(line, ": texture_2d<f32>;");
                    texture_slots_seen.set(binding);
                }
                declarations += 1;
                rest = rest[line.len..];
            }
        }
    }
    try testing.expect(declarations > 2 * every_drawing_pipeline.len);
    try testing.expectEqual(zui_gpu.pipelines.texture_slots.source + 1, texture_slots_seen.count());
    try testing.expect(texture_slots_seen.isSet(zui_gpu.pipelines.texture_slots.source));
}

test "the WGSL vertex stage reads each instance attribute at its location, as its format arrives" {
    for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        const vertex = switch (colors) {
            inline else => |tag| zui_gpu.pipelines.primitives(.{ .colors = tag }).shaders.wgsl.?.vertex.code,
        };
        const attributes = zui_gpu.pipelines.instanceAttributes(colors);
        var rest = vertex[std.mem.indexOf(u8, vertex, "@vertex").?..];
        for (attributes) |attribute| {
            const at = std.mem.indexOf(u8, rest, "@location(").?;
            rest = rest[at + "@location(".len ..];
            const line = rest[0..std.mem.indexOfScalar(u8, rest, '\n').?];
            try testing.expectEqual(attribute.location, try std.fmt.parseInt(u32, line[0..std.mem.indexOfScalar(u8, line, ')').?], 10));
            try testing.expectStringStartsWith(line[std.mem.indexOfScalar(u8, line, ' ').? + 1 ..], "instance_");
            const scalar = switch (attribute.format) {
                .uint8x4, .uint16x2, .uint16x4 => "<u32>,",
                .unorm8x4, .float16x4, .float32x4 => "<f32>,",
            };
            try testing.expectStringEndsWith(line, scalar);
        }
        try testing.expectEqual(null, std.mem.indexOf(u8, rest, "@location("));
    }
}

const WgslLayout = struct {
    alignment: u32,
    size: u32,

    fn ofType(type_name: []const u8) !WgslLayout {
        if (std.mem.eql(u8, type_name, "f32") or std.mem.eql(u8, type_name, "u32") or std.mem.eql(u8, type_name, "i32")) return .{ .alignment = 4, .size = 4 };
        if (std.mem.startsWith(u8, type_name, "vec")) {
            const components = type_name[3] - '0';
            return .{ .alignment = if (components == 2) 8 else 16, .size = 4 * components };
        }
        if (std.mem.startsWith(u8, type_name, "array<")) {
            const inside = type_name["array<".len .. type_name.len - 1];
            const comma = std.mem.lastIndexOfScalar(u8, inside, ',').?;
            const element = try ofType(inside[0..comma]);
            const count = try std.fmt.parseInt(u32, std.mem.trim(u8, inside[comma + 1 ..], " "), 10);
            const stride = std.mem.alignForward(u32, element.size, element.alignment);
            try testing.expectEqual(0, stride % 16);
            return .{ .alignment = std.mem.alignForward(u32, element.alignment, 16), .size = count * stride };
        }
        return error.UnknownWgslType;
    }
};

fn expectWgslStructMatches(comptime Zig: type, code: []const u8, struct_name: []const u8, wgsl_to_zig: []const [2][]const u8) !void {
    const header = try std.mem.concat(testing.allocator, u8, &.{ "struct ", struct_name, " {\n" });
    defer testing.allocator.free(header);
    const body_at = std.mem.indexOf(u8, code, header).? + header.len;
    const body = code[body_at .. body_at + std.mem.indexOf(u8, code[body_at..], "};").?];
    var offset: u32 = 0;
    var largest_alignment: u32 = 1;
    var members = std.mem.tokenizeScalar(u8, body, '\n');
    var paired: usize = 0;
    while (members.next()) |line| {
        const member = std.mem.trim(u8, line, " ,");
        const colon = std.mem.indexOf(u8, member, ": ").?;
        const layout = try WgslLayout.ofType(member[colon + 2 ..]);
        offset = std.mem.alignForward(u32, offset, layout.alignment);
        largest_alignment = @max(largest_alignment, layout.alignment);
        const zig_name = for (wgsl_to_zig) |pair| {
            if (std.mem.eql(u8, pair[0], member[0..colon])) break pair[1];
        } else return error.UnpairedWgslMember;
        inline for (@typeInfo(Zig).@"struct".fields) |field| {
            if (std.mem.eql(u8, field.name, zig_name)) {
                try testing.expectEqual(@as(u32, @offsetOf(Zig, field.name)), offset);
                try testing.expectEqual(@as(u32, @sizeOf(field.type)), layout.size);
                paired += 1;
            }
        }
        offset += layout.size;
    }
    try testing.expectEqual(wgsl_to_zig.len, paired);
    try testing.expect(std.mem.alignForward(u32, offset, largest_alignment) <= @sizeOf(Zig));
}

test "each WGSL uniform block lays out the bytes of its Zig struct" {
    const pipelines = zui_gpu.pipelines;
    try expectWgslStructMatches(pipelines.DrawUniforms, pipelines.primitives(.{}).shaders.wgsl.?.vertex.code, "DrawUniforms", &.{
        .{ "target_size", "target_size" },
        .{ "rows_count_up", "rows_count_up" },
        .{ "reserved_frame_word", "reserved" },
        .{ "scene_texture_in_slot", "scene_texture_in_slot" },
    });
    for ([_]zui_gpu.PipelineDescription{ pipelines.reducedBackdrop(), pipelines.enlargedBackdrop(.{}) }) |description| {
        try expectWgslStructMatches(pipelines.BackdropReductionUniforms, description.shaders.wgsl.?.fragment.code, "BackdropReductionUniforms", &.{
            .{ "reduced_region", "region" },
            .{ "reduction_factor", "factor" },
        });
    }
    try expectWgslStructMatches(pipelines.BlurUniforms, pipelines.blurHorizontally(.{}).shaders.wgsl.?.fragment.code, "BlurUniforms", &.{
        .{ "blur_region", "region" },
        .{ "blur_tap_count", "tap_count" },
        .{ "blur_taps", "taps" },
    });
    try expectWgslStructMatches(extern struct { parameters: zui_gpu.MaterialParameters }, pipelines.sheenMaterial(.color).shaders.wgsl.?.fragment.code, "MaterialUniforms", &.{
        .{ "material_parameters", "parameters" },
    });
    try expectWgslStructMatches(pipelines.PresentUniforms, pipelines.present(.{ .output = .scrgb_fp16 }).shaders.wgsl.?.fragment.code, "PresentUniforms", &.{
        .{ "sdr_white", "sdr_white" },
    });
}

test "an application's MSL material is the hook's fragment stage around its color function" {
    const color_function = "float4 zuiMaterialColor(float2 position, float2 size, float4 fallback, constant MaterialUniforms& material_uniforms) { return fallback; }\n";
    const source = zui_gpu.pipelines.materialMslSource("plain", color_function);
    try testing.expect(std.mem.endsWith(u8, source, color_function));
    try testing.expect(std.mem.indexOf(u8, source, "constant MaterialUniforms& material_uniforms [[buffer(1)]]") != null);
    const with_msl = zui_gpu.pipelines.material(.{
        .name = "plain",
        .colors = .extended_color,
        .color_function = "vec4 zuiMaterialColor(vec2 point, vec2 size, vec4 fallback) { return fallback; }\n",
        .msl_color_function = color_function,
    });
    const msl = with_msl.shaders.msl.?;
    try testing.expectEqualStrings(source, msl.fragment.code);
    try testing.expectEqualStrings(zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).shaders.msl.?.vertex.code, msl.vertex.code);
    try testing.expectEqualStrings(zui_gpu.pipelines.metal_bindings.entry_point, msl.fragment.entry);
}

test "each MSL stage's entry points are of its stage, named as its description names them" {
    for (&every_drawing_pipeline) |*description| {
        const msl = description.shaders.msl.?;
        for ([_]struct { zui_gpu.ShaderStage, []const u8, []const u8 }{
            .{ msl.vertex, "\nvertex ", "\nfragment " },
            .{ msl.fragment, "\nfragment ", "\nvertex " },
        }) |stage_and_qualifiers| {
            const stage, const qualifier, const other_qualifier = stage_and_qualifiers;
            try testing.expectStringStartsWith(stage.code, "#include <metal_stdlib>\nusing namespace metal;\n");
            try testing.expectEqualStrings(zui_gpu.pipelines.metal_bindings.entry_point, stage.entry);
            try testing.expectEqual(0, std.mem.count(u8, stage.code, other_qualifier));
            const entry_points = std.mem.count(u8, stage.code, qualifier);
            const has_alternatives = std.mem.indexOf(u8, stage.code, "\n#ifdef ZUI_") != null;
            try testing.expect(entry_points == 1 or (entry_points == 2 and has_alternatives));
            var rest = stage.code;
            while (std.mem.indexOf(u8, rest, qualifier)) |qualifier_at| {
                rest = rest[qualifier_at + qualifier.len ..];
                const declaration = rest[0..std.mem.indexOfScalar(u8, rest, '(').?];
                try testing.expect(std.mem.endsWith(u8, declaration, " " ++ zui_gpu.pipelines.metal_bindings.entry_point));
            }
        }
    }
}

/// The number of the attribute `[[<attribute>(n)]]` that ends `line`.
fn mslAttributeIndex(line: []const u8, attribute: []const u8) !u32 {
    const attribute_at = std.mem.lastIndexOf(u8, line, "[[").? + "[[".len;
    const opening = line[attribute_at..];
    try testing.expectStringStartsWith(opening, attribute);
    try testing.expectEqual('(', opening[attribute.len]);
    return std.fmt.parseInt(u32, opening[attribute.len + 1 .. std.mem.indexOfScalar(u8, opening, ')').?], 10);
}

test "the MSL binds each texture, the sampler and each uniform block where metal_bindings says" {
    const bindings = zui_gpu.pipelines.metal_bindings;
    const texture_prefix = "texture2d<float> zui_texture_";
    var texture_slots_seen: std.StaticBitSet(zui_gpu.max_texture_bindings) = .initEmpty();
    var declarations: usize = 0;
    for (&every_drawing_pipeline) |*description| {
        const msl = description.shaders.msl.?;
        for ([_][]const u8{ msl.vertex.code, msl.fragment.code }) |code| {
            var lines = std.mem.tokenizeScalar(u8, code, '\n');
            while (lines.next()) |untrimmed_line| {
                const line = std.mem.trim(u8, untrimmed_line, " ,){");
                if (std.mem.indexOf(u8, line, "[[texture(") != null) {
                    const slot = try mslAttributeIndex(line, "texture");
                    try testing.expectStringStartsWith(line, texture_prefix);
                    const numbered = line[texture_prefix.len..];
                    try testing.expectEqual(slot, try std.fmt.parseInt(u32, numbered[0..std.mem.indexOfScalar(u8, numbered, ' ').?], 10));
                    texture_slots_seen.set(slot);
                } else if (std.mem.indexOf(u8, line, "[[buffer(") != null) {
                    const buffer = try mslAttributeIndex(line, "buffer");
                    try testing.expectStringStartsWith(line, "constant ");
                    const range: u32 = if (std.mem.indexOf(u8, line, "& draw_uniforms ") != null) zui_gpu.pipelines.uniform_ranges.draw else zui_gpu.pipelines.uniform_ranges.pass;
                    try testing.expectEqual(range, buffer);
                    try testing.expect(buffer != bindings.instance_buffer);
                } else if (std.mem.indexOf(u8, line, "[[sampler(") != null) {
                    try testing.expectStringStartsWith(line, "sampler zui_sampler ");
                    try testing.expectEqual(bindings.sampler, try mslAttributeIndex(line, "sampler"));
                } else continue;
                declarations += 1;
            }
        }
    }
    try testing.expect(declarations > 3 * every_drawing_pipeline.len);
    try testing.expectEqual(zui_gpu.pipelines.texture_slots.source + 1, texture_slots_seen.count());
    try testing.expect(texture_slots_seen.isSet(zui_gpu.pipelines.texture_slots.source));
}

test "the MSL vertex stage reads each instance attribute at its index, as its format arrives" {
    for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        const vertex = switch (colors) {
            inline else => |tag| zui_gpu.pipelines.primitives(.{ .colors = tag }).shaders.msl.?.vertex.code,
        };
        try testing.expect(std.mem.indexOf(u8, vertex, "Instance instance [[stage_in]]") != null);
        const header = "struct Instance {\n";
        const body_at = std.mem.indexOf(u8, vertex, header).? + header.len;
        const body = vertex[body_at..][0..std.mem.indexOf(u8, vertex[body_at..], "};").?];
        var members = std.mem.tokenizeScalar(u8, body, '\n');
        for (zui_gpu.pipelines.instanceAttributes(colors)) |attribute| {
            const member = std.mem.trim(u8, members.next().?, " ;");
            try testing.expectEqual(attribute.location, try mslAttributeIndex(member, "attribute"));
            const scalar = switch (attribute.format) {
                .uint8x4, .uint16x2, .uint16x4 => "uint",
                .unorm8x4, .float16x4, .float32x4 => "float",
            };
            try testing.expectStringStartsWith(member, scalar);
        }
        try testing.expectEqual(null, members.next());
    }
}

const MslLayout = struct {
    alignment: u32,
    size: u32,

    /// Each scalar or vector type's alignment and size in MSL's `constant`
    /// address space, where a 3-vector takes a 4-vector's room.
    fn ofType(type_name: []const u8) !MslLayout {
        for ([_][]const u8{ "float", "uint", "int" }) |scalar_name| {
            if (!std.mem.startsWith(u8, type_name, scalar_name)) continue;
            const components_text = type_name[scalar_name.len..];
            if (components_text.len == 0) return .{ .alignment = 4, .size = 4 };
            const components = try std.fmt.parseInt(u32, components_text, 10);
            const room: u32 = if (components == 3) 4 else components;
            return .{ .alignment = 4 * room, .size = 4 * room };
        }
        return error.UnknownMslType;
    }
};

fn expectMslStructMatches(comptime Zig: type, code: []const u8, struct_name: []const u8, msl_to_zig: []const [2][]const u8) !void {
    const header = try std.mem.concat(testing.allocator, u8, &.{ "struct ", struct_name, " {\n" });
    defer testing.allocator.free(header);
    const body_at = std.mem.indexOf(u8, code, header).? + header.len;
    const body = code[body_at .. body_at + std.mem.indexOf(u8, code[body_at..], "};").?];
    var offset: u32 = 0;
    var largest_alignment: u32 = 1;
    var members = std.mem.tokenizeScalar(u8, body, '\n');
    var paired: usize = 0;
    while (members.next()) |line| {
        const member = std.mem.trim(u8, line, " ;");
        const space = std.mem.indexOfScalar(u8, member, ' ').?;
        const element = try MslLayout.ofType(member[0..space]);
        const declarator = member[space + 1 ..];
        const bracket = std.mem.indexOfScalar(u8, declarator, '[');
        const name = declarator[0 .. bracket orelse declarator.len];
        const count = if (bracket) |at| try std.fmt.parseInt(u32, declarator[at + 1 .. declarator.len - 1], 10) else 1;
        const size = count * element.size;
        offset = std.mem.alignForward(u32, offset, element.alignment);
        largest_alignment = @max(largest_alignment, element.alignment);
        const zig_name = for (msl_to_zig) |pair| {
            if (std.mem.eql(u8, pair[0], name)) break pair[1];
        } else return error.UnpairedMslMember;
        inline for (@typeInfo(Zig).@"struct".fields) |field| {
            if (std.mem.eql(u8, field.name, zig_name)) {
                try testing.expectEqual(@as(u32, @offsetOf(Zig, field.name)), offset);
                try testing.expectEqual(@as(u32, @sizeOf(field.type)), size);
                paired += 1;
            }
        }
        offset += size;
    }
    try testing.expectEqual(msl_to_zig.len, paired);
    try testing.expect(std.mem.alignForward(u32, offset, largest_alignment) <= @sizeOf(Zig));
}

test "each MSL uniform block lays out the bytes of its Zig struct" {
    const pipelines = zui_gpu.pipelines;
    try expectMslStructMatches(pipelines.DrawUniforms, pipelines.primitives(.{}).shaders.msl.?.vertex.code, "DrawUniforms", &.{
        .{ "target_size", "target_size" },
        .{ "rows_count_up", "rows_count_up" },
        .{ "reserved_frame_word", "reserved" },
        .{ "scene_texture_in_slot", "scene_texture_in_slot" },
    });
    for ([_]zui_gpu.PipelineDescription{ pipelines.reducedBackdrop(), pipelines.enlargedBackdrop(.{}) }) |description| {
        try expectMslStructMatches(pipelines.BackdropReductionUniforms, description.shaders.msl.?.fragment.code, "BackdropReductionUniforms", &.{
            .{ "reduced_region", "region" },
            .{ "reduction_factor", "factor" },
        });
    }
    try expectMslStructMatches(pipelines.BlurUniforms, pipelines.blurHorizontally(.{}).shaders.msl.?.fragment.code, "BlurUniforms", &.{
        .{ "blur_region", "region" },
        .{ "blur_tap_count", "tap_count" },
        .{ "blur_taps", "taps" },
    });
    try expectMslStructMatches(extern struct { parameters: zui_gpu.MaterialParameters }, pipelines.sheenMaterial(.color).shaders.msl.?.fragment.code, "MaterialUniforms", &.{
        .{ "material_parameters", "parameters" },
    });
    try expectMslStructMatches(pipelines.PresentUniforms, pipelines.present(.{ .output = .scrgb_fp16 }).shaders.msl.?.fragment.code, "PresentUniforms", &.{
        .{ "sdr_white", "sdr_white" },
    });
}

test "each SPIR-V stage is whole words, aligned, starting with SPIR-V's magic number" {
    for (&every_drawing_pipeline) |*description| {
        const spirv = description.shaders.spirv.?;
        for ([_][]const u8{ spirv.vertex.code, spirv.fragment.code }) |code| {
            try testing.expect(code.len > 20);
            try testing.expectEqual(0, code.len % 4);
            try testing.expectEqual(0, @intFromPtr(code.ptr) % 4);
            try testing.expectEqual(0x07230203, std.mem.readInt(u32, code[0..4], .little));
        }
    }
}

test "each HLSL stage is a whole DXBC container, aligned, its size what its header says" {
    for (&every_drawing_pipeline) |*description| {
        const hlsl = description.shaders.hlsl.?;
        for ([_][]const u8{ hlsl.vertex.code, hlsl.fragment.code }) |code| {
            try testing.expect(code.len > 32);
            try testing.expectEqual(0, @intFromPtr(code.ptr) % 4);
            try testing.expectEqualStrings("DXBC", code[0..4]);
            try testing.expectEqual(1, std.mem.readInt(u32, code[20..24], .little));
            try testing.expectEqual(code.len, std.mem.readInt(u32, code[24..28], .little));
            try testing.expect(std.mem.readInt(u32, code[28..32], .little) > 0);
        }
    }
}

const DxbcInput = struct { semantic: []const u8, index: u32, component_type: enum(u32) { uint = 1, float = 3, _ } };

/// The entries of a DXBC container's input signature, its `ISGN` chunk.
fn dxbcInputs(code: []const u8, inputs: []DxbcInput) ![]DxbcInput {
    const chunk_count = std.mem.readInt(u32, code[28..32], .little);
    for (0..chunk_count) |chunk| {
        const offset = std.mem.readInt(u32, code[32 + 4 * chunk ..][0..4], .little);
        if (!std.mem.eql(u8, code[offset..][0..4], "ISGN")) continue;
        const signature = code[offset + 8 ..];
        const count = std.mem.readInt(u32, signature[0..4], .little);
        for (inputs[0..count], 0..) |*input, entry| {
            const fields = signature[8 + 24 * entry ..];
            const name_offset = std.mem.readInt(u32, fields[0..4], .little);
            input.* = .{
                .semantic = std.mem.sliceTo(signature[name_offset..], 0),
                .index = std.mem.readInt(u32, fields[4..8], .little),
                .component_type = @enumFromInt(std.mem.readInt(u32, fields[12..16], .little)),
            };
        }
        return inputs[0..count];
    }
    return error.NoInputSignature;
}

test "the HLSL vertex stage reads each instance attribute at its semantic index, as its format arrives" {
    const semantic = zui_gpu.pipelines.direct3d_registers.instance_semantic;
    for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        const vertex = switch (colors) {
            inline else => |tag| zui_gpu.pipelines.primitives(.{ .colors = tag }).shaders.hlsl.?.vertex.code,
        };
        var storage: [16]DxbcInput = undefined;
        const inputs = try dxbcInputs(vertex, &storage);
        try testing.expectEqualStrings("SV_VertexID", inputs[0].semantic);
        const attributes = zui_gpu.pipelines.instanceAttributes(colors);
        try testing.expectEqual(attributes.len + 1, inputs.len);
        for (attributes, inputs[1..]) |attribute, input| {
            try testing.expectEqualStrings(semantic, input.semantic);
            try testing.expectEqual(attribute.location, input.index);
            try testing.expectEqual(@as(@TypeOf(input.component_type), switch (attribute.format) {
                .uint8x4, .uint16x2, .uint16x4 => .uint,
                .unorm8x4, .float16x4, .float32x4 => .float,
            }), input.component_type);
        }
    }
}

test "an instance is a primitive record: 64 bytes with zui.Color, 72 with zui.ExtendedColor" {
    try testing.expectEqual(64, zui_gpu.pipelines.instanceStride(.color));
    try testing.expectEqual(72, zui_gpu.pipelines.instanceStride(.extended_color));
    try testing.expectEqual(64, zui_gpu.pipelines.primitives(.{}).instance_stride);
    try testing.expectEqual(72, zui_gpu.pipelines.primitives(.{ .colors = .extended_color }).instance_stride);
    for (std.enums.values(zui_gpu.pipelines.Colors)) |colors| {
        const stride = zui_gpu.pipelines.instanceStride(colors);
        const attributes = zui_gpu.pipelines.instanceAttributes(colors);
        for (attributes, 0..) |attribute, location| {
            try testing.expectEqual(location, attribute.location);
            const size: u32 = switch (attribute.format) {
                .uint8x4, .uint16x2, .unorm8x4 => 4,
                .uint16x4, .float16x4 => 8,
                .float32x4 => 16,
            };
            try testing.expect(attribute.offset + size <= stride);
        }
        const color_size = (stride - 56) / 2;
        try testing.expectEqual(56, attributes[6].offset);
        try testing.expectEqual(56 + color_size, attributes[7].offset);
        try testing.expectEqual(56 + color_size, attributes[8].offset);
    }
}

test "the replacing pipelines share one fragment stage, which writes coverage alone" {
    const over = zui_gpu.pipelines.primitives(.{ .colors = .extended_color });
    const replace = zui_gpu.pipelines.primitives(.{ .colors = .extended_color, .blend = .replace });
    const replace_with_8_bit_colors = zui_gpu.pipelines.primitives(.{ .blend = .replace });
    try testing.expectEqual(zui_gpu.Blend.replace, replace.blend);
    try testing.expectEqualStrings(over.shaders.glsl.?.vertex.code, replace.shaders.glsl.?.vertex.code);
    try testing.expectEqualStrings(replace.shaders.glsl.?.fragment.code, replace_with_8_bit_colors.shaders.glsl.?.fragment.code);
    try testing.expect(std.mem.indexOf(u8, replace.shaders.glsl.?.fragment.code, "#define ZUI_REPLACE\n") != null);
    try testing.expect(std.mem.indexOf(u8, over.shaders.glsl.?.fragment.code, "#define ZUI_REPLACE\n") == null);
    try testing.expect(!std.mem.eql(u8, over.name, replace.name));
}

test "the GLSL declares each binding by the name an OpenGL backend looks up" {
    const names = zui_gpu.pipelines.opengl_names;
    const slots = zui_gpu.pipelines.texture_slots;
    const code = zui_gpu.pipelines.primitives(.{}).shaders.glsl.?;
    try testing.expectEqualStrings("zui_texture_15", names.textures[15]);
    try testing.expectEqualStrings("zui_uniforms_3", names.uniform_blocks[3]);
    for ([_]usize{ slots.clips, slots.transforms }) |slot| {
        try testing.expect(std.mem.indexOf(u8, code.vertex.code, names.textures[slot]) != null);
    }
    for (slots.first_scene_texture..slots.first_scene_texture + slots.scene_textures) |slot| {
        try testing.expect(std.mem.indexOf(u8, code.fragment.code, names.textures[slot]) != null);
    }
    try testing.expect(std.mem.indexOf(u8, code.vertex.code, names.uniform_blocks[zui_gpu.pipelines.uniform_ranges.draw]) != null);
}

test "the recording backend makes every drawing pipeline and the sheen material, and keeps the contract with one" {
    var gpu: zui_gpu.Gpu(.{zui_gpu.Recording(.{ .api = .vulkan })}) = .{};
    try gpu.start(testing.allocator, .{
        .pipelines = &(every_primitive_pipeline ++ every_pass_pipeline),
        .materials = &.{sheen_materials[1]},
        .material_target = .{ .formats = &.{.rgba16_float}, .instance_stride = 72 },
    });
    defer gpu.stop();
    try testing.expectEqual(zui_gpu.Outcome.started, gpu.report().attempts[0].outcome);
    try testing.expectEqual(0, gpu.report().materials_unavailable);

    try zui_gpu.expectGpuConforms(zui_gpu.Recording(.{}), testing.allocator, .{
        .pipeline = zui_gpu.pipelines.primitives(.{}),
        .surface = .offscreen(.{ .pixel_size = .{ 16, 16 } }),
    });
}

fn expectViolationText(expected: []const u8, reason: ?zui_gpu.validation.Violation) !void {
    var text: [128]u8 = undefined;
    try testing.expectEqualStrings(expected, try std.fmt.bufPrint(&text, "{f}", .{reason.?}));
}

const validation = zui_gpu.validation;
const some_buffer: zui_gpu.Buffer = @enumFromInt(3);
const some_texture: zui_gpu.Texture = @enumFromInt(5);
const sampled_only: zui_gpu.TextureUses = .initOne(.sampled);

test "a validated range is refused when its buffer holds another use or the range runs past its end" {
    const uniforms: zui_gpu.BufferDescription = .{ .size = 512, .use = .uniforms };
    try testing.expectEqual(null, validation.rangeViolation(.{ .buffer = some_buffer, .offset = 256, .size = 256 }, .uniforms, uniforms));
    try expectViolationText("buffer 3 holds uniforms, not instances", validation.rangeViolation(.{ .buffer = some_buffer, .size = 16 }, .instances, uniforms));
    try expectViolationText("a range past buffer 3", validation.rangeViolation(.{ .buffer = some_buffer, .offset = 256, .size = 257 }, .uniforms, uniforms));
    try expectViolationText("a range past buffer 3", validation.rangeViolation(.{ .buffer = some_buffer, .offset = 513, .size = 0 }, .uniforms, uniforms));
}

test "a validated region is refused outside its texture or with the wrong byte count" {
    const region: zui_gpu.PixelRegion = .{ .x = 2, .y = 2, .width = 2, .height = 2 };
    try testing.expectEqual(null, validation.regionViolation(region, .{ 4, 4 }, .rgba8_unorm, 16));
    try expectViolationText("a region outside its texture", validation.regionViolation(region, .{ 3, 4 }, .rgba8_unorm, 16));
    try expectViolationText("15 bytes for a region of 16", validation.regionViolation(region, .{ 4, 4 }, .rgba8_unorm, 15));
}

test "a validated buffer write is refused past the buffer's end" {
    try testing.expectEqual(null, validation.writeViolation(some_buffer, 64, 32, 32));
    try expectViolationText("a write of 33 bytes at 32 into buffer 3 of 64", validation.writeViolation(some_buffer, 64, 32, 33));
    try testing.expect(validation.writeViolation(some_buffer, 64, 65, 0) != null);
}

test "a validated read back is refused from a texture without .read_back" {
    try testing.expectEqual(null, validation.readBackViolation(some_texture, .initMany(&.{ .sampled, .read_back })));
    try expectViolationText("texture 5 is read back without .read_back", validation.readBackViolation(some_texture, sampled_only));
}

test "a validated pass target is refused for a texture without .render_target" {
    try testing.expectEqual(null, validation.renderTargetViolation(some_texture, .initOne(.render_target)));
    try expectViolationText("texture 5 is drawn into without .render_target", validation.renderTargetViolation(some_texture, sampled_only));
}

test "a validated execute is refused past its pass and draw capacities" {
    const capacities: zui_gpu.Capacities = .{ .passes = 2, .draws = 10 };
    try testing.expectEqual(null, validation.passCountViolation(2, capacities));
    try testing.expectEqual(null, validation.drawCountViolation(10, capacities));
    try expectViolationText("an execute of 3 passes, past its capacity of 2", validation.passCountViolation(3, capacities));
    try expectViolationText("an execute of 11 draws, past its capacity of 10", validation.drawCountViolation(11, capacities));
}

test "validated uniforms are refused off their alignment or longer than a uniform range" {
    try testing.expectEqual(null, validation.uniformsViolation(.{ .buffer = some_buffer, .offset = zui_gpu.uniform_alignment, .size = zui_gpu.max_uniform_range }));
    try expectViolationText("uniforms at 16, 64 long", validation.uniformsViolation(.{ .buffer = some_buffer, .offset = 16, .size = 64 }));
    try testing.expect(validation.uniformsViolation(.{ .buffer = some_buffer, .size = zui_gpu.max_uniform_range + 1 }) != null);
}

test "a validated scissor is refused outside its target" {
    try testing.expectEqual(null, validation.scissorViolation(.{ .x = 8, .width = 8, .height = 8 }, .{ 16, 8 }));
    try expectViolationText("a scissor outside its target", validation.scissorViolation(.{ .x = 9, .width = 8, .height = 8 }, .{ 16, 8 }));
}

test "a validated sampled texture is refused without .sampled or when its own pass draws into it" {
    try testing.expectEqual(null, validation.samplingViolation(some_texture, sampled_only, false));
    try expectViolationText("texture 5 is sampled without .sampled", validation.samplingViolation(some_texture, .initOne(.render_target), false));
    try expectViolationText("texture 5 is sampled by the pass that draws into it", validation.samplingViolation(some_texture, sampled_only, true));
}

test "a validated table refuses a handle past its capacity, an entry not made and an entry made twice" {
    var table: validation.Table(.texture, u32) = try .reserve(testing.allocator, 2);
    defer table.deinit(testing.allocator);
    const first: zui_gpu.Texture = @enumFromInt(1);
    const past: zui_gpu.Texture = @enumFromInt(2);

    try expectViolationText("texture 2 is past its capacity of 2", table.slot(past).refused);
    try expectViolationText("texture 2 is past its capacity of 2", table.at(past).refused);
    try expectViolationText("texture 1 was not made", table.at(first).refused);
    try testing.expectEqual(null, table.slot(first).found.*);

    table.vacantSlot(first).found.* = 7;
    try testing.expectEqual(7, table.at(first).found.*);
    try expectViolationText("texture 1 is made twice", table.vacantSlot(first).refused);

    try testing.expectEqual(7, table.remove(first).found);
    try expectViolationText("texture 1 was not made", table.remove(first).refused);
}

test "a validated draw is refused when its pipeline was made for another target format" {
    const some_pipeline: zui_gpu.Pipeline = @enumFromInt(2);
    try testing.expectEqual(null, validation.targetFormatViolation(some_pipeline, .rgba16_float, .rgba16_float));
    try expectViolationText("pipeline 2 draws rgba8_unorm into a rgba16_float target", validation.targetFormatViolation(some_pipeline, .rgba8_unorm, .rgba16_float));
}

const FencesSignalledBefore = struct {
    values: [2]u64,

    fn lastSignalled(signalled: *const FencesSignalledBefore, fence: zui_gpu.Fence) u64 {
        return signalled.values[@intFromEnum(fence)];
    }
};

fn fenceOrderOf(passes: []const zui_gpu.Pass) ?validation.Violation {
    const signalled_before: FencesSignalledBefore = .{ .values = .{ 4, 0 } };
    return validation.fenceOrderViolation(passes, &signalled_before, FencesSignalledBefore.lastSignalled);
}

test "validated fences are refused when a pass waits for its own execute or signals a value out of order" {
    const fence: zui_gpu.Fence = @enumFromInt(0);
    const other_fence: zui_gpu.Fence = @enumFromInt(1);
    const target: zui_gpu.Target = .{ .texture = some_texture };

    try testing.expectEqual(null, fenceOrderOf(&.{
        .{ .target = target, .waits = &.{.{ .fence = fence, .value = 4 }}, .signals = &.{.{ .fence = fence, .value = 5 }} },
        .{ .target = target, .waits = &.{.{ .fence = other_fence, .value = 9 }}, .signals = &.{ .{ .fence = fence, .value = 6 }, .{ .fence = other_fence, .value = 1 } } },
    }));
    try expectViolationText("a pass waits for value 5 of fence 0, which nothing has reached", fenceOrderOf(&.{
        .{ .target = target, .signals = &.{.{ .fence = fence, .value = 5 }} },
        .{ .target = target, .waits = &.{.{ .fence = fence, .value = 5 }} },
    }));
    try expectViolationText("a pass waits for value 6 of fence 0, which nothing has reached", fenceOrderOf(&.{
        .{ .target = target, .waits = &.{.{ .fence = fence, .value = 6 }} },
        .{ .target = target, .signals = &.{.{ .fence = fence, .value = 7 }} },
    }));
    try expectViolationText("fence 0 is signalled at 4 after 4", fenceOrderOf(&.{
        .{ .target = target, .signals = &.{.{ .fence = fence, .value = 4 }} },
    }));
    try expectViolationText("fence 0 is signalled at 6 after 6", fenceOrderOf(&.{
        .{ .target = target, .signals = &.{.{ .fence = fence, .value = 6 }} },
        .{ .target = target, .signals = &.{.{ .fence = fence, .value = 6 }} },
    }));
    try expectViolationText("fence 1 is signalled at 2 after 3", fenceOrderOf(&.{
        .{ .target = target, .signals = &.{ .{ .fence = other_fence, .value = 3 }, .{ .fence = other_fence, .value = 2 } } },
    }));
}

test "a message past its capacity is cut off" {
    var message: zui_gpu.Message = .{};
    message.set("{s}", .{"a" ** 5000});
    try testing.expectEqual(4096, message.text().len);
    message.set("start: {d}", .{3});
    message.append(", then {s}", .{"more"});
    try testing.expectEqualStrings("start: 3, then more", message.text());
}

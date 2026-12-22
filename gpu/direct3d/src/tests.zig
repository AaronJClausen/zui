const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const test_support = @import("zui_gpu_test_support");
const Direct3D12 = @import("direct3d12.zig").Direct3D12;
const ProgramDevice = @import("program_device.zig").ProgramDevice;
const d3d12 = @import("d3d12.zig");

const testing = std.testing;
const pipelines = zui_gpu.pipelines;
const Primitive = zui_draw.Primitives(zui.Color).Primitive;
const materialPipeline = test_support.materialPipeline;
const rectangle = test_support.rectangle;
const writeInstances = test_support.writeInstances;
const Tables = test_support.Tables;
const Uniforms = test_support.Uniforms;
const expectNoValidationErrors = test_support.expectNoValidationErrors;

const offscreen: zui.Surface = .offscreen(.{ .pixel_size = .{ 16, 16 } });

const capacities: zui_gpu.Capacities = .{
    .textures = 16,
    .buffers = 4,
    .pipelines = 20,
    .swapchains = 1,
    .passes = 4,
    .draws = 8,
    .staging_bytes = 1 << 20,
};

/// Skipped where no adapter, WARP among them, starts.
fn startOrSkip(backend: *Direct3D12, gpa: std.mem.Allocator, start_capacities: zui_gpu.Capacities) !void {
    return startWithOrSkip(backend, gpa, &.{ .capacities = start_capacities, .validation = true });
}

fn startWithOrSkip(backend: *Direct3D12, gpa: std.mem.Allocator, options: *const zui_gpu.StartOptions) !void {
    backend.zuiStart(gpa, options) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Direct3D 12 did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn skipWithoutAdapter() !void {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    backend.zuiStop();
}

test "the backend keeps the GPU contract, drawing primitives of either color into either format" {
    try skipWithoutAdapter();
    try zui_gpu.expectGpuConforms(Direct3D12, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = offscreen });
    try zui_gpu.expectGpuConforms(Direct3D12, testing.allocator, .{ .pipeline = pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }), .surface = offscreen });
}

test "a producer drawing with Direct3D 12 on its own thread reaches the backend's passes, every frame whole and in order" {
    var backend: Direct3D12 = .{};
    try startWithOrSkip(&backend, testing.allocator, &zui_gpu.producer_start_options);
    defer backend.zuiStop();
    try zui_gpu.expectProducerConforms(&backend, @import("picture_producer.zig").PictureProducer, testing.allocator, testing.io);
    try expectNoValidationErrors(&backend);
}

test "zui_gpu.Gpu starts the backend before the next, with the drawing stage's pipelines and a material" {
    try skipWithoutAdapter();
    var gpu: zui_gpu.Gpu(.{ Direct3D12, zui_gpu.Recording(.{}) }) = .{};
    try gpu.start(testing.allocator, .{
        .start = .{ .capacities = capacities },
        .pipelines = &.{ pipelines.primitives(.{}), pipelines.blurHorizontally(.{}), pipelines.blurredBackdrop(.{}), pipelines.present(.{}) },
        .materials = &.{pipelines.sheenMaterial(.color)},
    });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Api.direct3d12, report.startedApi().?);
    try testing.expectEqual(0, report.materials_unavailable);
    const image = try gpu.makeImage(.{ .size = .{ 2, 2 }, .rgba = &@as([16]u8, @splat(0xff)) });
    gpu.destroyImage(image);
}

test "a swapchain for a window that is no window is lost, and one for a surface it cannot draw to is refused with a reason" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    var window_stand_in: u8 = 0;
    const window: zui.Surface = .{ .window = .main, .pixel_size = .{ 16, 16 }, .scale = 1, .path = .{ .native_window = .{ .win32 = .{ .hwnd = &window_stand_in } } } };
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try testing.expectError(error.SurfaceLost, backend.zuiCreateSwapchain(swapchain, window, .of(window)));
    try testing.expectEqualStrings("the swapchain's window is gone", backend.failureMessage());
    const canvas: zui.Surface = .{ .window = .main, .pixel_size = .{ 16, 16 }, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = 1 } } } };
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(swapchain, canvas, .of(canvas)));
    try testing.expectEqualStrings("a web surface is not one Direct3D 12 presents to", backend.failureMessage());
    try backend.zuiCreateSwapchain(swapchain, offscreen, .of(offscreen));
    backend.zuiDestroySwapchain(swapchain);
}

test "a program's device is drawn on without a debug layer error, keeps its name and memory in the report, and is left to the program" {
    var program: ProgramDevice = .{};
    try program.init(testing.io, .{ .debug_layer = true });
    defer program.deinit();
    var backend: Direct3D12 = .{};
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .adopt = program.adopted(), .validation = true, .sharing = .initOne(.within_device) });
    const capabilities = backend.zuiCapabilities();
    try testing.expect(capabilities.adapter.len != 0);
    try testing.expectEqual(zui_gpu.QueuePriority.high, capabilities.queue_priority);
    try testing.expect(capabilities.device_memory_bytes > capacities.staging_bytes);
    try backend.zuiCreateSwapchain(@enumFromInt(0), offscreen, .of(offscreen));
    const memory = backend.zuiDeviceReport().memory;
    try testing.expect(memory.held_bytes > capabilities.device_memory_bytes);
    try testing.expect(memory.system_budget_bytes.? > memory.held_bytes);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = @enumFromInt(0) }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    var read: [4]u8 = undefined;
    try backend.readSwapchain(@enumFromInt(0), .{ .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try expectNoValidationErrors(&backend);
    backend.zuiStop();
    try testing.expect(d3d12.succeeded(program.device.?.removedReason()));
}

const DeviceBelowGraphicsLevel = struct {
    device: d3d12.Device,
    references: i32 = 0,

    const VTable = @typeInfo(@FieldType(d3d12.Device, "vtable")).pointer.child;
    const vtable: VTable = made: {
        var table: VTable = undefined;
        table.AddRef = addReference;
        table.Release = release;
        table.CheckFeatureSupport = checkFeatureSupport;
        break :made table;
    };

    fn addReference(device: *d3d12.Device) callconv(d3d12.winapi) u32 {
        const self: *DeviceBelowGraphicsLevel = @fieldParentPtr("device", device);
        self.references += 1;
        return 1;
    }

    fn release(device: *d3d12.Device) callconv(d3d12.winapi) u32 {
        const self: *DeviceBelowGraphicsLevel = @fieldParentPtr("device", device);
        self.references -= 1;
        return 1;
    }

    fn checkFeatureSupport(_: *d3d12.Device, _: i32, _: *anyopaque, _: u32) callconv(d3d12.winapi) d3d12.HRESULT {
        const invalid_argument: u32 = 0x80070057;
        return @bitCast(invalid_argument);
    }
};

test "a program's device below feature level 11_0 is refused, naming the level, and released" {
    if (!d3d12.is_windows) return error.SkipZigTest;
    var given: DeviceBelowGraphicsLevel = .{ .device = .{ .vtable = &DeviceBelowGraphicsLevel.vtable } };
    var gpu: zui_gpu.Gpu(.{Direct3D12}) = .{};
    try testing.expectError(error.NoBackendStarted, gpu.start(testing.allocator, .{ .start = .{ .adopt = .{ .direct3d12 = .{ .device = @intFromPtr(&given.device) } } } }));
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.FeatureMissing }, gpu.report().attempts[0].outcome);
    try testing.expectEqualStrings("D3D_FEATURE_LEVEL_11_0", gpu.diagnostics.missing.?);
    try testing.expectEqual(0, given.references);
}

test "a memory budget bounds the start and each texture, naming what did not fit" {
    try skipWithoutAdapter();
    try expectMemoryBudgetKept();
}

fn expectMemoryBudgetKept() !void {
    var backend: Direct3D12 = .{};
    try testing.expectError(error.OutOfMemory, backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .memory_budget_bytes = capacities.staging_bytes }));
    try testing.expectEqual(zui_gpu.Capacity.staging_bytes, backend.zuiDeviceReport().over_budget);
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities });
    const at_start = backend.zuiCapabilities().device_memory_bytes;
    backend.zuiStop();
    const texture_bytes = 4 << 20;
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .memory_budget_bytes = at_start + texture_bytes });
    defer backend.zuiStop();
    const description: zui_gpu.TextureDescription = .{ .size = .{ 512, 512 }, .format = .rgba8_unorm, .uses = .initOne(.sampled) };
    var made: u32 = 0;
    while (made < capacities.textures) : (made += 1) backend.zuiCreateTexture(@enumFromInt(made), description) catch |err| {
        try testing.expectEqual(error.OutOfMemory, err);
        break;
    };
    try testing.expect(made > 0 and made < capacities.textures);
    try testing.expectEqual(zui_gpu.Capacity.textures, backend.zuiDeviceReport().over_budget);
    backend.zuiDestroyTexture(@enumFromInt(0));
    try backend.zuiCreateTexture(@enumFromInt(0), description);
}

test "a backend without validation starts" {
    try skipWithoutAdapter();
    var backend: Direct3D12 = .{};
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .power = .low_power });
    backend.zuiStop();
}

test "every pipeline of the drawing stage is made from its DXBC" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    const all = [_]zui_gpu.PipelineDescription{
        pipelines.primitives(.{}),
        pipelines.primitives(.{ .colors = .extended_color }),
        pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }),
        pipelines.primitives(.{ .blend = .replace }),
        pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float, .blend = .replace }),
        pipelines.blurHorizontally(.{}),
        pipelines.blurHorizontally(.{ .target_format = .rgba8_unorm }),
        pipelines.blurredBackdrop(.{}),
        pipelines.blurredBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
        pipelines.reducedBackdrop(),
        pipelines.blurVertically(),
        pipelines.enlargedBackdrop(.{}),
        pipelines.enlargedBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
        materialPipeline(pipelines.sheenMaterial(.color)),
        materialPipeline(pipelines.sheenMaterial(.extended_color)),
        pipelines.present(.{}),
        pipelines.present(.{ .output = .scrgb_fp16 }),
    };
    for (&all, 0..) |*description, index| {
        backend.zuiCreatePipeline(@enumFromInt(index), description) catch |err| {
            std.debug.print("{s}\n", .{backend.failureMessage()});
            return err;
        };
    }
    try expectNoValidationErrors(&backend);
}

test "a pipeline the device refuses is refused, saying which" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    var broken = pipelines.present(.{});
    broken.name = "broken";
    broken.shaders.hlsl.?.fragment.code = "DXBC, but not";
    try testing.expectError(error.PipelineRejected, backend.zuiCreatePipeline(@enumFromInt(0), &broken));
    try testing.expect(std.mem.startsWith(u8, backend.failureMessage(), "broken: the device refused it"));
    try testing.expectError(error.ShaderMissing, backend.zuiCreatePipeline(@enumFromInt(1), &.{ .name = "SPIR-V only", .shaders = .{ .spirv = broken.shaders.spirv }, .target_format = .rgba8_unorm }));
}

test "a write past a frame's staging region is submitted in parts, and a read wider than the readback buffer in bands" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, .{ .textures = 2, .buffers = 1, .staging_bytes = 64 << 10, .frames_in_flight = 1 });
    defer backend.zuiStop();
    const size: [2]u32 = .{ 2, 4096 };
    const texture: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(texture, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .sampled, .read_back }) });
    const texels = try testing.allocator.alloc(u8, 2 * 4096 * 4);
    defer testing.allocator.free(texels);
    for (texels, 0..) |*byte, index| byte.* = @truncate(index *% 7);
    try backend.zuiWriteTexture(texture, .whole(size), texels);
    try backend.zuiExecute(&.{});
    const read = try testing.allocator.alloc(u8, texels.len);
    defer testing.allocator.free(read);
    try backend.zuiReadTexture(texture, .whole(size), read);
    try testing.expectEqualSlices(u8, texels, read);
    try expectNoValidationErrors(&backend);
}

test "the present pass copies an SDR scene exactly, and decodes a half-float one into scRGB" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    const size: [2]u32 = .{ 16, 8 };
    const scene: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(scene, .{ .size = size, .format = .rgba8_unorm });
    var texels: [16 * 8 * 4]u8 = undefined;
    for (&texels, 0..) |*byte, index| byte.* = @intCast((index * 37) % 256);
    @memcpy(texels[0..8], &[8]u8{ 255, 255, 255, 255, 0, 0, 0, 0 });
    try backend.zuiWriteTexture(scene, .whole(size), &texels);

    var uniforms: Uniforms = try .init(&backend, size);
    try uniforms.write(&backend, 1, pipelines.PresentUniforms{ .sdr_white = 2.5 });
    const targets: [2]zui_gpu.Texture = .{ @enumFromInt(1), @enumFromInt(2) };
    try backend.zuiCreateTexture(targets[0], .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    try backend.zuiCreateTexture(targets[1], .{ .size = size, .format = .rgba16_float, .uses = .initMany(&.{ .render_target, .read_back }) });
    try backend.zuiCreatePipeline(@enumFromInt(0), &pipelines.present(.{}));
    try backend.zuiCreatePipeline(@enumFromInt(1), &pipelines.present(.{ .output = .scrgb_fp16 }));
    var draws: [2]zui_gpu.Draw = undefined;
    for (&draws, 0..) |*draw, index| {
        draw.* = .{ .pipeline = @enumFromInt(index) };
        draw.textures[pipelines.texture_slots.source] = scene;
        uniforms.bind(draw);
    }
    try backend.zuiExecute(&.{
        .{ .target = .{ .texture = targets[0] }, .load = .{ .clear = @splat(0) }, .draws = draws[0..1] },
        .{ .target = .{ .texture = targets[1] }, .load = .{ .clear = @splat(0) }, .draws = draws[1..2] },
    });

    var copied: [texels.len]u8 = undefined;
    try backend.zuiReadTexture(targets[0], .whole(size), &copied);
    try testing.expectEqualSlices(u8, &texels, &copied);
    var decoded: [16 * 8 * 4]f16 = undefined;
    try backend.zuiReadTexture(targets[1], .whole(size), std.mem.sliceAsBytes(&decoded));
    try testing.expectEqualSlices(f16, &.{ 2.5, 2.5, 2.5, 1, 0, 0, 0, 0 }, decoded[0..8]);
    try expectNoValidationErrors(&backend);
}

test "a backdrop blur of one color leaves that color, inside the blur's rectangle alone" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    const size: [2]u32 = .{ 16, 16 };
    const region: zui_gpu.PixelRegion = .{ .x = 2, .y = 3, .width = 10, .height = 9 };
    const scene: zui_gpu.Texture = @enumFromInt(0);
    const intermediate: zui_gpu.Texture = @enumFromInt(1);
    const blurred: zui_gpu.Texture = @enumFromInt(2);
    try backend.zuiCreateTexture(scene, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .sampled }) });
    try backend.zuiCreateTexture(intermediate, .{ .size = size, .format = .rgba16_float, .uses = .initMany(&.{ .render_target, .sampled }) });
    try backend.zuiCreateTexture(blurred, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    const tables: Tables = try .init(&backend, size, 3);

    var uniforms: Uniforms = try .init(&backend, size);
    const taps: zui_draw.BlurTaps = .gaussian(3);
    try uniforms.write(&backend, 1, pipelines.BlurUniforms.init(region, taps.offsets[0..taps.count], taps.weights[0..taps.count]));
    const instances = try writeInstances(&backend, Primitive, &.{rectangle(Primitive, region, .rgba(0xffffffff))});

    try backend.zuiCreatePipeline(@enumFromInt(0), &pipelines.blurHorizontally(.{}));
    try backend.zuiCreatePipeline(@enumFromInt(1), &pipelines.blurredBackdrop(.{}));
    var along_rows: zui_gpu.Draw = .{ .pipeline = @enumFromInt(0), .scissor = region };
    along_rows.textures[pipelines.texture_slots.source] = scene;
    uniforms.bind(&along_rows);
    var along_columns: zui_gpu.Draw = .{ .pipeline = @enumFromInt(1), .instances = instances };
    tables.bind(&along_columns);
    along_columns.textures[pipelines.texture_slots.source] = intermediate;
    uniforms.bind(&along_columns);
    try backend.zuiExecute(&.{
        .{ .target = .{ .texture = scene }, .load = .{ .clear = .{ 0.2, 0.4, 0.6, 1 } } },
        .{ .target = .{ .texture = intermediate }, .load = .{ .clear = @splat(0) }, .draws = &.{along_rows} },
        .{ .target = .{ .texture = blurred }, .load = .{ .clear = @splat(0) }, .draws = &.{along_columns} },
    });

    var read: [16 * 16][4]u8 = undefined;
    try backend.zuiReadTexture(blurred, .whole(size), std.mem.sliceAsBytes(&read));
    for (read, 0..) |texel, index| {
        const x: u32 = @intCast(index % size[0]);
        const y: u32 = @intCast(index / size[0]);
        const inside = x >= region.x and x < region.x + region.width and y >= region.y and y < region.y + region.height;
        const expected: [4]u8 = if (inside) .{ 51, 102, 153, 255 } else @splat(0);
        for (texel, expected) |found, wanted| {
            if (@abs(@as(i16, found) - wanted) > 1) {
                std.debug.print("({d}, {d}) is {any}, not {any}\n", .{ x, y, texel, expected });
                return error.TestExpectedEqual;
            }
        }
    }
    try expectNoValidationErrors(&backend);
}

test "the sheen material draws its rectangle with no error" {
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    const size: [2]u32 = .{ 16, 16 };
    const target: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(target, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    const tables: Tables = try .init(&backend, size, 1);
    var uniforms: Uniforms = try .init(&backend, size);
    try uniforms.write(&backend, 1, zui_gpu.MaterialParameters{ 1, 1, 1, 1, 0.25, 0, 0, 0 });
    const instances = try writeInstances(&backend, Primitive, &.{rectangle(Primitive, .{ .x = 4, .y = 4, .width = 8, .height = 8 }, .rgb(0x204080))});
    try backend.zuiCreatePipeline(@enumFromInt(0), &materialPipeline(pipelines.sheenMaterial(.color)));
    var draw: zui_gpu.Draw = .{ .pipeline = @enumFromInt(0), .instances = instances };
    tables.bind(&draw);
    uniforms.bind(&draw);
    try backend.zuiExecute(&.{.{ .target = .{ .texture = target }, .load = .{ .clear = @splat(0) }, .draws = &.{draw} }});
    var read: [16 * 16][4]u8 = undefined;
    try backend.zuiReadTexture(target, .whole(size), std.mem.sliceAsBytes(&read));
    try testing.expectEqual(255, read[8 * 16 + 8][3]);
    try testing.expectEqual([4]u8{ 0, 0, 0, 0 }, read[0]);
    try expectNoValidationErrors(&backend);
}

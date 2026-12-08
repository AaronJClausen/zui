const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const Vulkan = @import("vulkan.zig").Vulkan;

const testing = std.testing;
const pipelines = zui_gpu.pipelines;
const Primitive = zui_draw.Primitives(zui.Color).Primitive;

const offscreen: zui.Surface = .offscreen(.{ .pixel_size = .{ 16, 16 } });

const capacities: zui_gpu.Capacities = .{
    .textures = 16,
    .buffers = 4,
    .pipelines = 16,
    .swapchains = 1,
    .passes = 4,
    .draws = 8,
    .staging_bytes = 1 << 20,
};

/// Started with the validation layer where it is installed, or the test
/// skipped, saying why, where no loader or physical device starts.
fn startOrSkip(backend: *Vulkan, gpa: std.mem.Allocator, start_capacities: zui_gpu.Capacities) !void {
    return startWithOrSkip(backend, gpa, &.{ .capacities = start_capacities, .validation = true });
}

fn startWithOrSkip(backend: *Vulkan, gpa: std.mem.Allocator, options: *const zui_gpu.StartOptions) !void {
    backend.zuiStart(gpa, options) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Vulkan did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn skipWithoutAdapter() !void {
    var backend: Vulkan = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    backend.zuiStop();
}

fn expectNoValidationErrors(backend: *Vulkan) !void {
    const errors = backend.validationErrorCount();
    if (errors == 0) return;
    std.debug.print("the validation layer reported {d} errors: {s}\n", .{ errors, backend.failureMessage() });
    return error.TestUnexpectedResult;
}

test "the backend keeps the GPU contract, drawing primitives of either color into either format" {
    try skipWithoutAdapter();
    try zui_gpu.expectGpuConforms(Vulkan, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = offscreen });
    try zui_gpu.expectGpuConforms(Vulkan, testing.allocator, .{ .pipeline = pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }), .surface = offscreen });
}

test "zui_gpu.Gpu starts the backend before the next, with the drawing stage's pipelines and a material" {
    try skipWithoutAdapter();
    var gpu: zui_gpu.Gpu(.{ Vulkan, zui_gpu.Recording(.{}) }) = .{};
    try gpu.start(testing.allocator, .{
        .start = .{ .capacities = capacities },
        .pipelines = &.{ pipelines.primitives(.{}), pipelines.blurHorizontally(.{}), pipelines.blurredBackdrop(.{}), pipelines.present(.{}) },
        .materials = &.{pipelines.sheenMaterial(.color)},
    });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Api.vulkan, report.startedApi().?);
    try testing.expectEqual(0, report.materials_unavailable);
    const image = try gpu.makeImage(.{ .size = .{ 2, 2 }, .rgba = &@as([16]u8, @splat(0xff)) });
    gpu.destroyImage(image);
}

test "a backend that fails to start is skipped, with its reason, for the next" {
    try skipWithoutAdapter();
    var gpu: zui_gpu.Gpu(.{ zui_gpu.Recording(.{ .api = .opengl, .fail_at_start = error.DriverMissing }), Vulkan, zui_gpu.Recording(.{}) }) = .{};
    try gpu.start(testing.allocator, .{ .start = .{ .capacities = capacities }, .pipelines = &.{pipelines.primitives(.{})} });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Api.vulkan, report.startedApi().?);
    try testing.expectEqual(zui_gpu.Outcome{ .failed = error.DriverMissing }, report.attempts[0].outcome);
}

test "a producer drawing with Vulkan on its own thread reaches the backend's passes, every frame whole and in order" {
    var backend: Vulkan = .{};
    try startWithOrSkip(&backend, testing.allocator, &zui_gpu.producer_start_options);
    defer backend.zuiStop();
    try zui_gpu.expectProducerConforms(&backend, @import("picture_producer.zig").PictureProducer, testing.allocator, testing.io);
    try expectNoValidationErrors(&backend);
}

test "a swapchain for a window Vulkan does not present to is refused with a reason, and an offscreen one is a texture of its own" {
    var backend: Vulkan = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    var stand_in: u8 = 0;
    const window: zui.Surface = .{ .window = .main, .pixel_size = .{ 16, 16 }, .scale = 1, .path = .{ .native_window = .{ .cocoa = .{ .view = &stand_in } } } };
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(swapchain, window, .of(window)));
    try testing.expectEqualStrings("a cocoa surface is not one Vulkan presents to", backend.failureMessage());
    try backend.zuiCreateSwapchain(swapchain, offscreen, .of(offscreen));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0.6, 1 } } }});
    var read: [16 * 16][4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 16, 16 }), std.mem.sliceAsBytes(&read));
    try testing.expectEqual([4]u8{ 51, 102, 153, 255 }, read[0]);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    backend.zuiDestroySwapchain(swapchain);
}

test "a backend without validation starts" {
    try skipWithoutAdapter();
    var backend: Vulkan = .{};
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .power = .low_power });
    backend.zuiStop();
}

test "every pipeline of the drawing stage is made from its SPIR-V" {
    var backend: Vulkan = .{};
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
    var backend: Vulkan = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    var broken = pipelines.present(.{});
    broken.name = "broken";
    broken.shaders.spirv.?.fragment.code = "SPIR-V, but not";
    try testing.expectError(error.PipelineRejected, backend.zuiCreatePipeline(@enumFromInt(0), &broken));
    try testing.expectEqualStrings("broken: its fragment stage is not SPIR-V", backend.failureMessage());
    try testing.expectError(error.ShaderMissing, backend.zuiCreatePipeline(@enumFromInt(1), &.{ .name = "HLSL only", .shaders = .{ .hlsl = broken.shaders.hlsl }, .target_format = .rgba8_unorm }));
}

test "a write past a frame's staging region is submitted in parts, and a read wider than the readback buffer in bands" {
    var backend: Vulkan = .{};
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
    var backend: Vulkan = .{};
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
    var backend: Vulkan = .{};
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
    const instances = try writeInstances(&backend, &.{rectangle(region, .rgba(0xffffffff))});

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
    var backend: Vulkan = .{};
    try startOrSkip(&backend, testing.allocator, capacities);
    defer backend.zuiStop();
    const size: [2]u32 = .{ 16, 16 };
    const target: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(target, .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    const tables: Tables = try .init(&backend, size, 1);
    var uniforms: Uniforms = try .init(&backend, size);
    try uniforms.write(&backend, 1, zui_gpu.MaterialParameters{ 1, 1, 1, 1, 0.25, 0, 0, 0 });
    const instances = try writeInstances(&backend, &.{rectangle(.{ .x = 4, .y = 4, .width = 8, .height = 8 }, .rgb(0x204080))});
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

fn materialPipeline(material: zui_gpu.MaterialDescription) zui_gpu.PipelineDescription {
    return .{ .name = material.name, .shaders = material.shaders, .target_format = .rgba8_unorm, .instance_stride = pipelines.instanceStride(.color) };
}

fn rectangle(region: zui_gpu.PixelRegion, color: zui.Color) Primitive {
    const left: f32 = @floatFromInt(region.x);
    const top: f32 = @floatFromInt(region.y);
    return .{ .rectangle = .{
        .header = .{ .kind = .rectangle, .clip = 0, .transform = 0 },
        .bounds = .{ left, top, left + @as(f32, @floatFromInt(region.width)), top + @as(f32, @floatFromInt(region.height)) },
        .radii = @splat(0),
        .edge = .{ .border_widths = @splat(0) },
        .first = color,
        .second = .transparent,
    } };
}

const instance_buffer: zui_gpu.Buffer = @enumFromInt(1);

fn writeInstances(backend: anytype, primitives: []const Primitive) !zui_gpu.BufferRange {
    const bytes = std.mem.sliceAsBytes(primitives);
    try backend.zuiCreateBuffer(instance_buffer, .{ .size = @intCast(bytes.len), .use = .instances });
    try backend.zuiWriteBuffer(instance_buffer, 0, bytes);
    return .{ .buffer = instance_buffer, .size = @intCast(bytes.len) };
}

/// The clips' table, entry 0 the whole target, and an empty table of
/// transforms, as textures made after the first `first_texture`.
const Tables = struct {
    clips: zui_gpu.Texture,
    transforms: zui_gpu.Texture,

    fn init(backend: anytype, size: [2]u32, first_texture: u32) !Tables {
        const tables: Tables = .{ .clips = @enumFromInt(first_texture), .transforms = @enumFromInt(first_texture + 1) };
        try backend.zuiCreateTexture(tables.clips, .{ .size = .{ 1, 1 }, .format = .rgba32_float });
        const whole: [4]f32 = .{ 0, 0, @floatFromInt(size[0]), @floatFromInt(size[1]) };
        try backend.zuiWriteTexture(tables.clips, .whole(.{ 1, 1 }), std.mem.asBytes(&whole));
        try backend.zuiCreateTexture(tables.transforms, .{ .size = .{ 3, 1 }, .format = .rgba32_float });
        return tables;
    }

    fn bind(tables: Tables, draw: *zui_gpu.Draw) void {
        draw.textures[pipelines.texture_slots.clips] = tables.clips;
        draw.textures[pipelines.texture_slots.transforms] = tables.transforms;
    }
};

/// One buffer of uniforms: `DrawUniforms` for a target of `size` at range
/// 0, and a pass's own at range 1.
const Uniforms = struct {
    const buffer: zui_gpu.Buffer = @enumFromInt(0);
    const pass_offset = zui_gpu.uniform_alignment;

    pass_size: u32 = 0,

    fn init(backend: anytype, size: [2]u32) !Uniforms {
        try backend.zuiCreateBuffer(buffer, .{ .size = pass_offset + @sizeOf(pipelines.BlurUniforms), .use = .uniforms });
        const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) } };
        try backend.zuiWriteBuffer(buffer, 0, std.mem.asBytes(&draw_uniforms));
        return .{};
    }

    fn write(uniforms: *Uniforms, backend: anytype, comptime range: u32, value: anytype) !void {
        comptime std.debug.assert(range == pipelines.uniform_ranges.pass);
        try backend.zuiWriteBuffer(buffer, pass_offset, std.mem.asBytes(&value));
        uniforms.pass_size = @sizeOf(@TypeOf(value));
    }

    fn bind(uniforms: Uniforms, draw: *zui_gpu.Draw) void {
        draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = buffer, .size = @sizeOf(pipelines.DrawUniforms) };
        if (uniforms.pass_size != 0) draw.uniforms[pipelines.uniform_ranges.pass] = .{ .buffer = buffer, .offset = pass_offset, .size = uniforms.pass_size };
    }
};

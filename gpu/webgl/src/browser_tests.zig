const std = @import("std");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const WebGl2 = @import("zui_gpu_webgl").WebGl2;

const testing = std.testing;
const pipelines = zui_gpu.pipelines;

const offscreen: zui.Surface = .offscreen(.{ .pixel_size = .{ 16, 16 } });

const page = struct {
    /// Makes a canvas, transfers its control to an `OffscreenCanvas` as
    /// the web host does, and registers that with the executor.
    extern "zui_test" fn zuiTestRegisterCanvas() u32;
    extern "zui_test" fn zuiTestUnregisterCanvas(canvas: u32) void;
    extern "zui_test" fn zuiTestLoseCanvasContext(canvas: u32) void;
};

fn canvasSurface(canvas: u32, size: [2]u32) zui.Surface {
    return .{ .window = .main, .pixel_size = size, .scale = 1, .path = .{ .native_window = .{ .web = .{ .canvas = canvas } } } };
}

const capacities: zui_gpu.Capacities = .{
    .textures = 16,
    .buffers = 4,
    .pipelines = 16,
    .swapchains = 2,
    .passes = 4,
    .draws = 8,
    .staging_bytes = 1 << 20,
};

fn start(backend: *WebGl2) !void {
    backend.zuiStart(testing.allocator, &.{ .capacities = capacities }) catch |err| {
        std.debug.print("WebGL 2 did not start ({t}): {s}\n", .{ err, backend.failureMessage() });
        return err;
    };
}

fn expectMade(backend: *WebGl2, pipeline: zui_gpu.Pipeline, description: *const zui_gpu.PipelineDescription) !void {
    backend.zuiCreatePipeline(pipeline, description) catch |err| {
        std.debug.print("{s}\n", .{backend.failureMessage()});
        return err;
    };
}

test "the backend keeps the GPU contract, drawing primitives of either color into either format" {
    var backend: WebGl2 = .{};
    try start(&backend);
    const capabilities = backend.zuiCapabilities();
    const draws_half_float = capabilities.render_target_formats.contains(.rgba16_float);
    std.debug.print("on {s}, drawing into half floats: {}\n", .{ capabilities.adapter, draws_half_float });
    backend.zuiStop();
    try zui_gpu.expectGpuConforms(WebGl2, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = offscreen });
    if (!draws_half_float) {
        std.debug.print("no half-float target without EXT_color_buffer_float, so extended color is not drawn\n", .{});
        return;
    }
    try zui_gpu.expectGpuConforms(WebGl2, testing.allocator, .{ .pipeline = pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }), .surface = offscreen });
}

test "the backend keeps the GPU contract on a registered canvas's swapchain" {
    const canvas = page.zuiTestRegisterCanvas();
    defer page.zuiTestUnregisterCanvas(canvas);
    try zui_gpu.expectGpuConforms(WebGl2, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = canvasSurface(canvas, .{ 16, 16 }) });
}

test "zui_gpu.Gpu starts WebGL 2 before the next backend, with the drawing stage's pipelines and materials" {
    var gpu: zui_gpu.Gpu(.{ WebGl2, zui_gpu.Recording(.{}) }) = .{};
    try gpu.start(testing.allocator, .{
        .start = .{ .capacities = capacities },
        .pipelines = &.{ pipelines.primitives(.{}), pipelines.blurHorizontally(.{}), pipelines.blurredBackdrop(.{}), pipelines.present(.{}) },
        .materials = &.{ pipelines.sheenMaterial(.color), pipelines.patternMaterial(.color) },
    });
    defer gpu.stop();
    const report = gpu.report();
    try testing.expectEqual(zui_gpu.Api.webgl2, report.startedApi().?);
    try testing.expectEqual(0, report.materials_unavailable);
    const image = try gpu.makeImage(.{ .size = .{ 2, 2 }, .rgba = &@as([16]u8, @splat(0xff)) });
    gpu.destroyImage(image);
}

test "every pipeline of the drawing stage compiles and links" {
    var backend: WebGl2 = .{};
    try start(&backend);
    defer backend.zuiStop();
    const all = [_]zui_gpu.PipelineDescription{
        pipelines.primitives(.{}),
        pipelines.primitives(.{ .colors = .extended_color }),
        pipelines.primitives(.{ .colors = .extended_color, .target_format = .rgba16_float }),
        pipelines.primitives(.{ .blend = .replace }),
        pipelines.blurHorizontally(.{}),
        pipelines.blurHorizontally(.{ .target_format = .rgba8_unorm }),
        pipelines.blurredBackdrop(.{}),
        pipelines.blurredBackdrop(.{ .colors = .extended_color, .target_format = .rgba16_float }),
        materialPipeline(pipelines.sheenMaterial(.color)),
        materialPipeline(pipelines.sheenMaterial(.extended_color)),
        materialPipeline(pipelines.patternMaterial(.color)),
        materialPipeline(pipelines.patternMaterial(.extended_color)),
        pipelines.present(.{}),
        pipelines.present(.{ .output = .scrgb_fp16 }),
    };
    for (&all, 0..) |*description, index| try expectMade(&backend, @enumFromInt(index), description);
}

test "a pipeline that does not compile is refused, with WebGL's log" {
    var backend: WebGl2 = .{};
    try start(&backend);
    defer backend.zuiStop();
    var broken = pipelines.present(.{});
    broken.name = "broken";
    broken.shaders.glsl_es.?.fragment.code = "#version 300 es\nvoid main() { undeclared = 1.0; }\n";
    try testing.expectError(error.PipelineRejected, backend.zuiCreatePipeline(@enumFromInt(0), &broken));
    const reason = "broken: its fragment stage does not compile:\n";
    try testing.expect(std.mem.startsWith(u8, backend.failureMessage(), reason));
    try testing.expect(backend.failureMessage().len > reason.len);
    try testing.expectError(error.ShaderMissing, backend.zuiCreatePipeline(@enumFromInt(1), &.{ .name = "SPIR-V only", .shaders = .{ .spirv = broken.shaders.spirv }, .target_format = .rgba8_unorm }));
}

test "a canvas the backend did not start on, or one not registered, is refused with a reason, and an offscreen surface's swapchain made" {
    var backend: WebGl2 = .{};
    try start(&backend);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    const registered = page.zuiTestRegisterCanvas();
    defer page.zuiTestUnregisterCanvas(registered);
    const other_window = canvasSurface(registered, .{ 16, 16 });
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(swapchain, other_window, .of(other_window)));
    var expected: [128]u8 = undefined;
    try testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "canvas {d} is not the one the backend started on, whose context alone draws it", .{registered}), backend.failureMessage());

    const unregistered = page.zuiTestRegisterCanvas();
    page.zuiTestUnregisterCanvas(unregistered);
    const unknown_window = canvasSurface(unregistered, .{ 16, 16 });
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(swapchain, unknown_window, .of(unknown_window)));
    try testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "canvas {d} is not registered with the executor", .{unregistered}), backend.failureMessage());

    try backend.zuiCreateSwapchain(swapchain, offscreen, .of(offscreen));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0.6, 1 } } }});
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    var texel: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = 3, .y = 5, .width = 1, .height = 1 }, &texel);
    try testing.expectEqual([4]u8{ 51, 102, 153, 255 }, texel);
    backend.zuiDestroySwapchain(swapchain);
}

test "a registered canvas's swapchain is drawn and scissored with rows from the top, read back, resized and presented" {
    const canvas = page.zuiTestRegisterCanvas();
    defer page.zuiTestUnregisterCanvas(canvas);
    const size: [2]u32 = .{ 16, 8 };
    const window = canvasSurface(canvas, size);
    var backend: WebGl2 = .{};
    backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .surface = window }) catch |err| {
        std.debug.print("WebGL 2 did not start on canvas {d} ({t}): {s}\n", .{ canvas, err, backend.failureMessage() });
        return err;
    };
    defer backend.zuiStop();

    const scene: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(scene, .{ .size = size, .format = .rgba8_unorm });
    var texels: [16 * 8 * 4]u8 = undefined;
    for (&texels, 0..) |*byte, index| byte.* = if (index % 4 == 3) 255 else @intCast((index * 37) % 256);
    try backend.zuiWriteTexture(scene, .whole(size), &texels);
    const uniforms: zui_gpu.Buffer = @enumFromInt(0);
    try backend.zuiCreateBuffer(uniforms, .{ .size = @sizeOf(pipelines.DrawUniforms), .use = .uniforms });
    const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) }, .rows_count_up = 1 };
    try backend.zuiWriteBuffer(uniforms, 0, std.mem.asBytes(&draw_uniforms));
    try expectMade(&backend, @enumFromInt(0), &pipelines.present(.{}));

    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, window, .of(window));
    var copy_of_top_rows: zui_gpu.Draw = .{ .pipeline = @enumFromInt(0), .scissor = .{ .x = 0, .y = 0, .width = size[0], .height = 3 } };
    copy_of_top_rows.textures[pipelines.texture_slots.source] = scene;
    copy_of_top_rows.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = uniforms, .size = @sizeOf(pipelines.DrawUniforms) };
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0.6, 1 } }, .draws = &.{copy_of_top_rows} }});
    var drawn: [16 * 8 * 4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(size), &drawn);
    const top_rows_bytes = 3 * size[0] * 4;
    try testing.expectEqualSlices(u8, texels[0..top_rows_bytes], drawn[0..top_rows_bytes]);
    for (0..(drawn.len - top_rows_bytes) / 4) |texel| try testing.expectEqual([4]u8{ 51, 102, 153, 255 }, drawn[top_rows_bytes + texel * 4 ..][0..4].*);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));

    const second: zui_gpu.Swapchain = @enumFromInt(1);
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(second, window, .of(window)));
    var expected: [64]u8 = undefined;
    try testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "canvas {d} is already swapchain 0's", .{canvas}), backend.failureMessage());

    try backend.zuiResizeSwapchain(swapchain, .{ 4, 2 });
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 0, 0, 1 } } }});
    var resized: [4 * 2 * 4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 4, 2 }), &resized);
    for (0..8) |texel| try testing.expectEqual([4]u8{ 255, 0, 0, 255 }, resized[texel * 4 ..][0..4].*);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(2, backend.presentedCount(swapchain));
    backend.zuiDestroySwapchain(swapchain);
}

test "a canvas whose context is lost loses the device, presenting and drawing" {
    const canvas = page.zuiTestRegisterCanvas();
    defer page.zuiTestUnregisterCanvas(canvas);
    const window = canvasSurface(canvas, .{ 8, 8 });
    var backend: WebGl2 = .{};
    try backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .surface = window });
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, window, .of(window));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    page.zuiTestLoseCanvasContext(canvas);
    try testing.expectError(error.DeviceLost, backend.zuiPresent(swapchain));
    try testing.expectEqualStrings("the WebGL context was lost", backend.failureMessage());
    try testing.expectError(error.DeviceLost, backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }}));
    backend.zuiDestroySwapchain(swapchain);
}

test "the present pass copies an SDR scene exactly, and decodes a half-float one into scRGB" {
    var backend: WebGl2 = .{};
    try start(&backend);
    defer backend.zuiStop();
    if (!backend.zuiCapabilities().render_target_formats.contains(.rgba16_float)) {
        std.debug.print("no half-float target without EXT_color_buffer_float\n", .{});
        return error.SkipZigTest;
    }
    const size: [2]u32 = .{ 16, 8 };
    const scene: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(scene, .{ .size = size, .format = .rgba8_unorm });
    var texels: [16 * 8 * 4]u8 = undefined;
    for (&texels, 0..) |*byte, index| byte.* = @intCast((index * 37) % 256);
    @memcpy(texels[0..8], &[8]u8{ 255, 255, 255, 255, 0, 0, 0, 0 });
    try backend.zuiWriteTexture(scene, .whole(size), &texels);

    const uniforms: zui_gpu.Buffer = @enumFromInt(0);
    const pass_offset = zui_gpu.uniform_alignment;
    try backend.zuiCreateBuffer(uniforms, .{ .size = pass_offset + @sizeOf(pipelines.PresentUniforms), .use = .uniforms });
    const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) } };
    try backend.zuiWriteBuffer(uniforms, 0, std.mem.asBytes(&draw_uniforms));
    const present_uniforms: pipelines.PresentUniforms = .{ .sdr_white = 2.5 };
    try backend.zuiWriteBuffer(uniforms, pass_offset, std.mem.asBytes(&present_uniforms));

    const targets: [2]zui_gpu.Texture = .{ @enumFromInt(1), @enumFromInt(2) };
    try backend.zuiCreateTexture(targets[0], .{ .size = size, .format = .rgba8_unorm, .uses = .initMany(&.{ .render_target, .read_back }) });
    try backend.zuiCreateTexture(targets[1], .{ .size = size, .format = .rgba16_float, .uses = .initMany(&.{ .render_target, .read_back }) });
    try expectMade(&backend, @enumFromInt(0), &pipelines.present(.{}));
    try expectMade(&backend, @enumFromInt(1), &pipelines.present(.{ .output = .scrgb_fp16 }));
    var draws: [2]zui_gpu.Draw = undefined;
    for (&draws, 0..) |*draw, index| {
        draw.* = .{ .pipeline = @enumFromInt(index) };
        draw.textures[pipelines.texture_slots.source] = scene;
        draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = uniforms, .size = @sizeOf(pipelines.DrawUniforms) };
        draw.uniforms[pipelines.uniform_ranges.pass] = .{ .buffer = uniforms, .offset = pass_offset, .size = @sizeOf(pipelines.PresentUniforms) };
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
}

fn materialPipeline(material: zui_gpu.MaterialDescription) zui_gpu.PipelineDescription {
    return .{ .name = material.name, .shaders = material.shaders, .target_format = .rgba8_unorm, .instance_stride = pipelines.instanceStride(.color) };
}

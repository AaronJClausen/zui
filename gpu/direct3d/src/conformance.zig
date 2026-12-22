const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const test_card = @import("zui_gpu_test_card");
const test_windows = @import("zui_gpu_test_windows");
const expectNoValidationErrors = @import("zui_gpu_test_support").expectNoValidationErrors;

const testing = std.testing;
const pipelines = zui_gpu.pipelines;
const Direct3D12 = zui_gpu_direct3d.Direct3D12;
const is_windows = builtin.os.tag == .windows;

/// Skipped off Windows, where no Win32 window opens.
fn openWindow() !test_windows.Win32Window {
    if (!is_windows) {
        std.debug.print("skipped, as a Win32 window is Windows' own\n", .{});
        return error.SkipZigTest;
    }
    return .open(test_card.card_size);
}

const capacities: zui_gpu.Capacities = .{ .textures = 4, .buffers = 2, .pipelines = 2, .swapchains = 1, .passes = 2, .draws = 2 };
const swapchain: zui_gpu.Swapchain = @enumFromInt(0);

/// Skipped where no adapter, WARP among them, starts.
fn startOrSkip(backend: *Direct3D12, surface: zui.Surface) !void {
    backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .surface = surface, .validation = true }) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Direct3D 12 did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn clear(backend: *Direct3D12, color: [4]f32) !void {
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = color } }});
}

test "Direct3D 12 keeps the GPU contract on a window's swapchain" {
    var window = try openWindow();
    defer window.close();
    try zui_gpu.expectGpuConforms(Direct3D12, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = window.surface(.sdr) });
}

test "Direct3D 12 keeps the GPU contract on a program's device, and waits for none of the work on its compute queue" {
    var window = try openWindow();
    defer window.close();
    var program: zui_gpu_direct3d.ProgramDevice = .{};
    try program.init(testing.io, .{});
    defer program.deinit();
    // DXGI itself waits for every queue of a WARP device when it resizes a swapchain that has presented.
    const other_work = if (program.is_software) null else program.otherWork();
    if (other_work == null) std.debug.print("the check beside another queue's work is left out, as the adapter is software, on which DXGI's resize waits for every queue\n", .{});
    try zui_gpu.expectGpuConforms(Direct3D12, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = window.surface(.sdr), .adopt = program.adopted(), .other_work = other_work });
}

test "every scene of the test card, drawn into a window by Direct3D 12, is its approved image within the reference's tolerance for each kind" {
    var window = try openWindow();
    defer window.close();
    const card = try testing.allocator.create(test_card.CardOn(Direct3D12, .{}));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .{ .window = window.surface(.sdr) });
    defer card.deinit(testing.allocator);
    try card.expectEveryScene(testing.allocator, .every_scene);
    try expectNoValidationErrors(&card.backend);
}

test "a transparent window's swapchain keeps the alpha drawn into it, through a resize" {
    var window = try openWindow();
    defer window.close();
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, window.surface(.sdr));
    defer backend.zuiStop();
    try backend.zuiCreateSwapchain(swapchain, window.surface(.sdr), .{ .size = test_card.card_size, .transparent = true });
    defer backend.zuiDestroySwapchain(swapchain);
    for ([_][2]u32{ test_card.card_size, .{ 32, 8 } }, 0..) |size, presented| {
        if (presented != 0) try backend.zuiResizeSwapchain(swapchain, size);
        try clear(&backend, .{ 0.2, 0.4, 0, 0.6 });
        var read: [8 * 8][4]u8 = undefined;
        try backend.readSwapchain(swapchain, .whole(.{ 8, 8 }), std.mem.sliceAsBytes(&read));
        try testing.expectEqual([4]u8{ 51, 102, 0, 153 }, read[0]);
        try testing.expectEqual(read[0], read[read.len - 1]);
        try backend.zuiPresent(swapchain);
        try testing.expectEqual(presented + 1, backend.presentedCount(swapchain));
    }
    try expectNoValidationErrors(&backend);
}

test "an scRGB window's swapchain holds the half floats the present pass decodes into it" {
    var window = try openWindow();
    defer window.close();
    const surface = window.surface(.scrgb_fp16);
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    const size: [2]u32 = .{ 16, 8 };
    try backend.zuiCreateSwapchain(swapchain, surface, .{ .size = size, .format = .scrgb_fp16 });
    defer backend.zuiDestroySwapchain(swapchain);

    const scene: zui_gpu.Texture = @enumFromInt(0);
    try backend.zuiCreateTexture(scene, .{ .size = size, .format = .rgba8_unorm });
    var texels: [16 * 8 * 4]u8 = @splat(0x80);
    @memcpy(texels[0..8], &[8]u8{ 255, 255, 255, 255, 0, 0, 0, 0 });
    try backend.zuiWriteTexture(scene, .whole(size), &texels);
    const uniforms: zui_gpu.Buffer = @enumFromInt(0);
    const pass_offset = zui_gpu.uniform_alignment;
    try backend.zuiCreateBuffer(uniforms, .{ .size = pass_offset + @sizeOf(pipelines.PresentUniforms), .use = .uniforms });
    const draw_uniforms: pipelines.DrawUniforms = .{ .target_size = .{ @floatFromInt(size[0]), @floatFromInt(size[1]) } };
    try backend.zuiWriteBuffer(uniforms, 0, std.mem.asBytes(&draw_uniforms));
    const present_uniforms: pipelines.PresentUniforms = .{ .sdr_white = 2.5 };
    try backend.zuiWriteBuffer(uniforms, pass_offset, std.mem.asBytes(&present_uniforms));
    try backend.zuiCreatePipeline(@enumFromInt(0), &pipelines.present(.{ .output = .scrgb_fp16 }));
    var draw: zui_gpu.Draw = .{ .pipeline = @enumFromInt(0) };
    draw.textures[pipelines.texture_slots.source] = scene;
    draw.uniforms[pipelines.uniform_ranges.draw] = .{ .buffer = uniforms, .size = @sizeOf(pipelines.DrawUniforms) };
    draw.uniforms[pipelines.uniform_ranges.pass] = .{ .buffer = uniforms, .offset = pass_offset, .size = @sizeOf(pipelines.PresentUniforms) };
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = @splat(0) }, .draws = &.{draw} }});

    var decoded: [16 * 8 * 4]f16 = undefined;
    try backend.readSwapchain(swapchain, .whole(size), std.mem.sliceAsBytes(&decoded));
    try testing.expectEqualSlices(f16, &.{ 2.5, 2.5, 2.5, 1, 0, 0, 0, 0 }, decoded[0..8]);
    try backend.zuiPresent(swapchain);
    try expectNoValidationErrors(&backend);
}

test "a window resized behind its swapchain's back is out of date until the swapchain is resized, and a window destroyed is lost" {
    var window = try openWindow();
    defer window.close();
    const surface = window.surface(.sdr);
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    try clear(&backend, .{ 0, 0, 0, 1 });
    try backend.zuiPresent(swapchain);

    const resized: [2]u32 = .{ 320, 200 };
    try window.resize(resized);
    try clear(&backend, .{ 0, 0, 0, 1 });
    try testing.expectError(error.OutOfDate, backend.zuiPresent(swapchain));
    try testing.expectEqual(2, backend.presentedCount(swapchain));
    try backend.zuiResizeSwapchain(swapchain, resized);
    try clear(&backend, .{ 1, 1, 1, 1 });
    var read: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = resized[0] - 1, .y = resized[1] - 1, .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try backend.zuiPresent(swapchain);

    window.destroy();
    try testing.expectError(error.SurfaceLost, backend.zuiPresent(swapchain));
    try testing.expectError(error.SurfaceLost, backend.zuiResizeSwapchain(swapchain, .{ 16, 16 }));
    try expectNoValidationErrors(&backend);
}

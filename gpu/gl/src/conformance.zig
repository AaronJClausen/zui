const std = @import("std");
const zui_gpu = @import("zui_gpu");
const zui_gpu_gl = @import("zui_gpu_gl");
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");
const test_windows = @import("zui_gpu_test_windows");

const testing = std.testing;

const Window = test_windows.Window;

test "OpenGL keeps the GPU contract on a window's swapchain" {
    try expectConformsOnWindow(zui_gpu_gl.OpenGl);
}

test "OpenGL ES keeps the GPU contract on a window's swapchain" {
    try expectConformsOnWindow(zui_gpu_gl.OpenGlEs);
}

test "every scene of the test card, drawn into a window by OpenGL, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneOnWindow(zui_gpu_gl.OpenGl);
}

test "every scene of the test card, drawn into a window by OpenGL ES, is its approved image within the reference's tolerance for each kind" {
    try expectEverySceneOnWindow(zui_gpu_gl.OpenGlEs);
}

test "OpenGL draws and presents to a transparent window's swapchain, and refuses an scRGB one with a reason" {
    try expectTransparentWindow(zui_gpu_gl.OpenGl);
}

test "OpenGL ES draws and presents to a transparent window's swapchain, and refuses an scRGB one with a reason" {
    try expectTransparentWindow(zui_gpu_gl.OpenGlEs);
}

fn expectConformsOnWindow(comptime GpuBackend: type) !void {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    try zui_gpu.expectGpuConforms(GpuBackend, testing.allocator, .{ .pipeline = zui_gpu.pipelines.primitives(.{}), .surface = window.surface(.sdr, false) });
}

fn expectEverySceneOnWindow(comptime GpuBackend: type) !void {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const card = try testing.allocator.create(card_drawing.CardOn(GpuBackend));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .{ .window = window.surface(.sdr, false) });
    defer card.deinit(testing.allocator);
    std.debug.print("drawing with {t} on the {t} display of {t}\n", .{ GpuBackend.zui_api, card.backend.platform(), test_windows.chosenBackend() });
    const draws = try testing.allocator.alloc(zui_gpu.Draw, card_drawing.scene_capacities.batches);
    defer testing.allocator.free(draws);
    var failed = false;
    inline for (comptime std.enums.values(card_drawing.Scene)) |scene| {
        try card.draw(scene, draws);
        const distance = try card.distanceFromApproved(testing.allocator, approved.of(@tagName(scene)));
        if (!distance.passes()) failed = true;
        distance.report(scene, card.backend.zuiCapabilities());
    }
    if (failed) return error.TestUnexpectedResult;
}

fn expectTransparentWindow(comptime GpuBackend: type) !void {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const transparent = window.surface(.sdr, true);
    var backend: GpuBackend = .{};
    backend.zuiStart(testing.allocator, &.{ .capacities = .{ .textures = 4, .buffers = 2, .pipelines = 2, .swapchains = 1 }, .surface = transparent }) catch |err| {
        const skipped = GpuBackend.zui_api == .opengl_es and err == error.FeatureMissing;
        std.debug.print("{s}{t} did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", GpuBackend.zui_api, err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, transparent, .of(transparent));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0, 0.6 } } }});
    var read: [8 * 8][4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 8, 8 }), std.mem.sliceAsBytes(&read));
    try testing.expectEqual([3]u8{ 51, 102, 0 }, read[0][0..3].*);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    backend.zuiDestroySwapchain(swapchain);

    const extended = window.surface(.scrgb_fp16, false);
    try testing.expectError(error.SurfaceUnsupported, backend.zuiCreateSwapchain(swapchain, extended, .of(extended)));
    try testing.expectEqualStrings("a window's swapchain is sdr, not scrgb_fp16", backend.failureMessage());
}

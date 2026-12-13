const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const Vulkan = @import("zui_gpu_vulkan").Vulkan;
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");
const test_windows = @import("zui_gpu_test_windows");

const testing = std.testing;
const is_windows = builtin.os.tag == .windows;

const Window = test_windows.Window;

test "Vulkan keeps the GPU contract on a window's swapchain" {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const surface = window.surface(.sdr, false);
    try skipWithoutDevice(surface);
    try zui_gpu.expectGpuConforms(Vulkan, testing.allocator, .{ .pipeline = zui_gpu.pipelines.primitives(.{}), .surface = surface });
}

test "every scene of the test card, drawn into a window by Vulkan, is its approved image within the reference's tolerance for each kind" {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const card = try testing.allocator.create(card_drawing.CardOn(Vulkan));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .{ .window = window.surface(.sdr, false) });
    defer card.deinit(testing.allocator);
    std.debug.print("drawing with Vulkan on {s}, into a window of {t}\n", .{ card.backend.zuiCapabilities().adapter, test_windows.chosenBackend() });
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

test "Vulkan draws and presents to a transparent window's swapchain, and to an scRGB one where the window offers it" {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const transparent = window.surface(.sdr, true);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, transparent);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, transparent, .of(transparent));
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0.2, 0.4, 0, 0.6 } } }});
    var read: [8 * 8][4]u8 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 8, 8 }), std.mem.sliceAsBytes(&read));
    try testing.expectEqual([4]u8{ 51, 102, 0, 153 }, read[0]);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    backend.zuiDestroySwapchain(swapchain);

    const extended = window.surface(.scrgb_fp16, false);
    backend.zuiCreateSwapchain(swapchain, extended, .of(extended)) catch |err| {
        try testing.expectEqual(error.SurfaceUnsupported, err);
        try testing.expectStringStartsWith(backend.failureMessage(), "the window offers no rgba16_float format in extended linear sRGB");
        std.debug.print("skipped scRGB, as {s}\n", .{backend.failureMessage()});
        return;
    };
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 2, 0.5, 0, 1 } } }});
    var extended_read: [4]f16 = undefined;
    try backend.readSwapchain(swapchain, .whole(.{ 1, 1 }), std.mem.sliceAsBytes(&extended_read));
    try testing.expectEqual([4]f16{ 2, 0.5, 0, 1 }, extended_read);
    try backend.zuiPresent(swapchain);
}

test "a window's swapchain resized draws and presents at its new size" {
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const surface = window.surface(.sdr, false);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    for (0..3) |_| {
        try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
        try backend.zuiPresent(swapchain);
    }
    const resized: [2]u32 = .{ 320, 200 };
    try backend.zuiResizeSwapchain(swapchain, resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    var read: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = resized[0] - 1, .y = resized[1] - 1, .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try backend.zuiPresent(swapchain);
    try testing.expectEqual(4, backend.presentedCount(swapchain));
}

test "a window resized behind its swapchain's back is out of date until the swapchain is resized, and a window destroyed is lost" {
    if (!is_windows) {
        std.debug.print("skipped, as only a Win32 window is resized and destroyed behind its swapchain's back here\n", .{});
        return error.SkipZigTest;
    }
    var window = try Window.open(card_drawing.card_size);
    defer window.close();
    const surface = window.surface(.sdr, false);
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    defer backend.zuiStop();
    const swapchain: zui_gpu.Swapchain = @enumFromInt(0);
    try backend.zuiCreateSwapchain(swapchain, surface, .of(surface));
    defer backend.zuiDestroySwapchain(swapchain);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try backend.zuiPresent(swapchain);

    const resized: [2]u32 = .{ 320, 200 };
    try window.win32.resize(resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try testing.expectError(error.OutOfDate, backend.zuiPresent(swapchain));
    try testing.expectEqual(1, backend.presentedCount(swapchain));
    try backend.zuiResizeSwapchain(swapchain, resized);
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 1, 1, 1, 1 } } }});
    var read: [4]u8 = undefined;
    try backend.readSwapchain(swapchain, .{ .x = resized[0] - 1, .y = resized[1] - 1, .width = 1, .height = 1 }, &read);
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, read);
    try backend.zuiPresent(swapchain);

    window.win32.destroy();
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = .{ 0, 0, 0, 1 } } }});
    try testing.expectError(error.SurfaceLost, backend.zuiPresent(swapchain));
    try testing.expectError(error.SurfaceLost, backend.zuiResizeSwapchain(swapchain, .{ 16, 16 }));
}

fn startOrSkip(backend: *Vulkan, surface: zui.Surface) !void {
    backend.zuiStart(testing.allocator, &.{ .capacities = .{ .textures = 4, .buffers = 2, .pipelines = 2, .swapchains = 1 }, .surface = surface }) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Vulkan did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn skipWithoutDevice(surface: zui.Surface) !void {
    var backend: Vulkan = .{};
    try startOrSkip(&backend, surface);
    backend.zuiStop();
}

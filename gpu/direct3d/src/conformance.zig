const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_gpu = @import("zui_gpu");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");

const testing = std.testing;
const pipelines = zui_gpu.pipelines;
const Direct3D12 = zui_gpu_direct3d.Direct3D12;
const is_windows = builtin.os.tag == .windows;

/// A Win32 window of a class of its own, never shown, which
/// DirectComposition composes all the same.
const Window = struct {
    handle: ?*anyopaque,
    instance: ?*anyopaque,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_gpu_direct3d_conformance");
    const popup_style = 0x80000000;

    /// Skips the test, saying why, on any system but Windows.
    fn open() !Window {
        if (!is_windows) {
            std.debug.print("skipped, as a Win32 window is Windows' own\n", .{});
            return error.SkipZigTest;
        }
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        if (user32.RegisterClassExW(&class) == 0) return error.WindowClassNotRegistered;
        errdefer _ = user32.UnregisterClassW(class_name, instance);
        const size = card_drawing.card_size;
        const handle = user32.CreateWindowExW(0, class_name, class_name, popup_style, 0, 0, @intCast(size[0]), @intCast(size[1]), null, null, instance, null) orelse return error.WindowNotMade;
        return .{ .handle = handle, .instance = instance };
    }

    fn surface(window: *const Window, format: zui.OutputFormat) zui.Surface {
        return .{ .window = .main, .pixel_size = card_drawing.card_size, .scale = 1, .format = format, .path = .{ .native_window = .{ .win32 = .{ .hwnd = window.handle.? } } } };
    }

    /// The window's size changed, as its user would drag it.
    fn resize(window: *const Window, size: [2]u32) !void {
        if (!is_windows) unreachable;
        const no_move_no_z_order_no_activate = 0x2 | 0x4 | 0x10;
        if (user32.SetWindowPos(window.handle.?, null, 0, 0, @intCast(size[0]), @intCast(size[1]), no_move_no_z_order_no_activate) == 0) return error.WindowNotResized;
    }

    fn destroy(window: *Window) void {
        if (!is_windows) unreachable;
        if (window.handle) |handle| _ = user32.DestroyWindow(handle);
        window.handle = null;
    }

    fn close(window: *Window) void {
        if (!is_windows) unreachable;
        window.destroy();
        _ = user32.UnregisterClassW(class_name, window.instance);
    }
};

const user32 = if (is_windows) struct {
    const WindowProcedure = *const fn (window: *anyopaque, message: u32, w_param: usize, l_param: isize) callconv(.winapi) isize;

    const WindowClass = extern struct {
        cbSize: u32 = @sizeOf(WindowClass),
        style: u32 = 0,
        lpfnWndProc: WindowProcedure,
        cbClsExtra: i32 = 0,
        cbWndExtra: i32 = 0,
        hInstance: ?*anyopaque,
        hIcon: ?*anyopaque = null,
        hCursor: ?*anyopaque = null,
        hbrBackground: ?*anyopaque = null,
        lpszMenuName: ?[*:0]const u16 = null,
        lpszClassName: [*:0]const u16,
        hIconSm: ?*anyopaque = null,
    };

    extern "kernel32" fn GetModuleHandleW(name: ?[*:0]const u16) callconv(.winapi) ?*anyopaque;
    extern "user32" fn RegisterClassExW(class: *const WindowClass) callconv(.winapi) u16;
    extern "user32" fn UnregisterClassW(name: [*:0]const u16, instance: ?*anyopaque) callconv(.winapi) i32;
    extern "user32" fn CreateWindowExW(extended_style: u32, class: [*:0]const u16, title: [*:0]const u16, style: u32, x: i32, y: i32, width: i32, height: i32, parent: ?*anyopaque, menu: ?*anyopaque, instance: ?*anyopaque, parameter: ?*anyopaque) callconv(.winapi) ?*anyopaque;
    extern "user32" fn DestroyWindow(window: *anyopaque) callconv(.winapi) i32;
    extern "user32" fn DefWindowProcW(window: *anyopaque, message: u32, w_param: usize, l_param: isize) callconv(.winapi) isize;
    extern "user32" fn SetWindowPos(window: *anyopaque, insert_after: ?*anyopaque, x: i32, y: i32, width: i32, height: i32, flags: u32) callconv(.winapi) i32;
} else struct {};

const capacities: zui_gpu.Capacities = .{ .textures = 4, .buffers = 2, .pipelines = 2, .swapchains = 1, .passes = 2, .draws = 2 };
const swapchain: zui_gpu.Swapchain = @enumFromInt(0);

/// Started with the debug layer where it is installed, or the test
/// skipped, saying why, where no adapter, WARP among them, starts.
fn startOrSkip(backend: *Direct3D12, surface: zui.Surface) !void {
    backend.zuiStart(testing.allocator, &.{ .capacities = capacities, .surface = surface, .validation = true }) catch |err| {
        const skipped = err == error.DriverMissing or err == error.NoSuitableAdapter;
        std.debug.print("{s}Direct3D 12 did not start ({t}): {s}\n", .{ if (skipped) "skipped, as " else "", err, backend.failureMessage() });
        return if (skipped) error.SkipZigTest else err;
    };
}

fn expectNoValidationErrors(backend: *Direct3D12) !void {
    const errors = backend.validationErrorCount();
    if (errors == 0) return;
    std.debug.print("the debug layer reported {d} errors: {s}\n", .{ errors, backend.failureMessage() });
    return error.TestUnexpectedResult;
}

fn clear(backend: *Direct3D12, color: [4]f32) !void {
    try backend.zuiExecute(&.{.{ .target = .{ .swapchain = swapchain }, .load = .{ .clear = color } }});
}

test "Direct3D 12 keeps the GPU contract on a window's swapchain" {
    var window = try Window.open();
    defer window.close();
    try zui_gpu.expectGpuConforms(Direct3D12, testing.allocator, .{ .pipeline = pipelines.primitives(.{}), .surface = window.surface(.sdr) });
}

test "every scene of the test card, drawn into a window by Direct3D 12, is its approved image within the reference's tolerance for each kind" {
    var window = try Window.open();
    defer window.close();
    const card = try testing.allocator.create(card_drawing.CardOn(Direct3D12));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .{ .window = window.surface(.sdr) });
    defer card.deinit(testing.allocator);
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
    try expectNoValidationErrors(&card.backend);
}

test "a transparent window's swapchain keeps the alpha drawn into it, through a resize" {
    var window = try Window.open();
    defer window.close();
    var backend: Direct3D12 = .{};
    try startOrSkip(&backend, window.surface(.sdr));
    defer backend.zuiStop();
    try backend.zuiCreateSwapchain(swapchain, window.surface(.sdr), .{ .size = card_drawing.card_size, .transparent = true });
    defer backend.zuiDestroySwapchain(swapchain);
    for ([_][2]u32{ card_drawing.card_size, .{ 32, 8 } }, 0..) |size, presented| {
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
    var window = try Window.open();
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
    var window = try Window.open();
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

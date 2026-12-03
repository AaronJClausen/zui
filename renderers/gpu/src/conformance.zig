const std = @import("std");
const zui = @import("zui");
const zui_app = @import("zui_app");
const zui_gpu = @import("zui_gpu");
const zui_draw = @import("zui_draw");
const zui_testing = @import("zui_testing");
const zui_truetype = @import("zui_truetype");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const zui_gpu_renderer = @import("zui_gpu_renderer");
const solid_material = @import("solid_material.zig");

const testing = std.testing;
const is_windows = @import("builtin").os.tag == .windows;
const OnDirect3D12 = zui_gpu_renderer.Renderer(.{
    .backends = &.{zui_gpu_direct3d.Direct3D12},
    .materials = &.{solid_material.description(.extended_color)},
    .material_target = .{ .colors = .extended_color },
});
const largest = zui_testing.largest_reference_target;
const image_side = 16;

/// The renderer and the text its frames are measured in, which both
/// harnesses draw through.
const Drawing = struct {
    text: zui_truetype.Text = .{},
    renderer: OnDirect3D12 = .{},
    read_failure: ?anyerror = null,

    /// Started with the debug layer where it is installed, or the test
    /// skipped, saying why, where no adapter, WARP among them, starts.
    fn init(drawing: *Drawing) !void {
        return drawing.initPresentingTo(testing.allocator, null);
    }

    /// Started for `window`, which it makes a swapchain for, with its
    /// memory from `gpa`.
    fn initPresentingTo(drawing: *Drawing, gpa: std.mem.Allocator, window: ?zui.Surface) !void {
        drawing.* = .{};
        drawing.renderer.init(.{ .gpa = gpa, .io = testing.io, .surface = window, .preferences = .{ .validation = true } }, &drawing.text) catch |err| {
            const outcome = drawing.renderer.startReport().attempts[0].outcome;
            if (outcome == .failed and (outcome.failed == error.DriverMissing or outcome.failed == error.NoSuitableAdapter)) {
                std.debug.print("skipped, as Direct3D 12 did not start ({t})\n", .{outcome.failed});
                return error.SkipZigTest;
            }
            return err;
        };
    }

    fn deinit(drawing: *Drawing) void {
        drawing.renderer.deinit();
    }

    fn read(drawing: *Drawing, into: []u8) void {
        drawing.renderer.readFrame(.main, into) catch |err| {
            drawing.read_failure = err;
        };
    }

    fn solidImage(drawing: *Drawing, color: zui.Color) zui_gpu.Image {
        const texels: [image_side * image_side]zui.Color = @splat(color);
        return drawing.renderer.makeImage(.{ .size = .{ image_side, image_side }, .rgba = std.mem.sliceAsBytes(&texels) }) catch |err| {
            std.debug.panic("the renderer made no image: error.{t}", .{err});
        };
    }

    fn expectNoValidationErrors(drawing: *Drawing) !void {
        if (drawing.read_failure) |failure| return failure;
        const backend = drawing.renderer.gpu.backendAt(0).?;
        const errors = backend.validationErrorCount();
        if (errors == 0) return;
        std.debug.print("the debug layer reported {d} errors: {s}\n", .{ errors, backend.failureMessage() });
        return error.TestUnexpectedResult;
    }
};

/// The suite on its own, at a scale of 1 into `.sdr` offscreen surfaces,
/// where it checks that a backdrop blur averages what lies beneath it
/// and a material is drawn in place of its fallback.
const DrawnHarness = struct {
    pub const config = zui_app.contextConfig(OnDirect3D12, .{ .Text = zui_truetype.Text });

    drawing: *Drawing,
    read_back: zui_testing.ReadBack(.sdr) = .{ .rows = .top_down },

    pub fn renderer(self: *DrawnHarness) *OnDirect3D12 {
        return &self.drawing.renderer;
    }

    pub fn text(self: *DrawnHarness) *zui_truetype.Text {
        return &self.drawing.text;
    }

    pub fn beginDraw(_: *DrawnHarness, size: [2]u32) zui.Surface {
        return .offscreen(.{ .pixel_size = size });
    }

    pub fn endDraw(self: *DrawnHarness) void {
        self.drawing.read(self.read_back.bytes());
    }

    pub fn pixel(self: *DrawnHarness, x: u32, y: u32) zui.Color {
        return self.read_back.pixel(x, y);
    }

    pub fn image(self: *DrawnHarness, color: zui.Color) zui_gpu.Image {
        return self.drawing.solidImage(color);
    }

    pub fn material(_: *DrawnHarness, color: zui.Color) zui_gpu.Material {
        return solid_material.of(color);
    }
};

/// The suite compared with the CPU reference at every scale, into
/// surfaces of `format`: offscreen, or `window` resized to each frame's
/// size and presented to. The reference draws a backdrop blur as its tint
/// and a material as its fallback, so the frames it compares have neither.
const ComparedHarness = struct {
    pub const config = config: {
        var compared = DrawnHarness.config;
        compared.commands.remove(.backdrop_blur);
        compared.commands.remove(.material);
        compared.MaterialHandle = void;
        break :config compared;
    };

    drawing: *Drawing,
    format: zui.OutputFormat,
    window: ?*Window = null,
    size: [2]u32 = .{ 0, 0 },
    cpu_reference: MeasuringReference = undefined,
    sdr_texels: [largest[0] * largest[1]][4]u8 = undefined,
    half_float_texels: [largest[0] * largest[1]][4]f16 = undefined,
    solid_images: [SolidImages.capacity]SolidImages.Solid = undefined,
    solid_image_count: usize = 0,

    /// Each image the suite asks for is one color, so the reference draws
    /// it from texels of that color.
    const SolidImages = struct {
        pub const Handle = zui_gpu.Image;
        const capacity = 4;

        harness: *const ComparedHarness,

        const Solid = struct { texture: zui_gpu.Texture, texels: [image_side * image_side][4]u8 };

        pub fn imageOf(images: SolidImages, handle: Handle) zui_draw.reference.Image {
            for (images.harness.solid_images[0..images.harness.solid_image_count]) |*solid| {
                if (solid.texture == handle.texture) return .{ .width = image_side, .height = image_side, .texels = &solid.texels };
            }
            return .{ .width = 0, .height = 0, .texels = &.{} };
        }
    };

    fn init(self: *ComparedHarness) !void {
        try self.cpu_reference.compared.init(testing.allocator, &self.drawing.text, largest, .{ .harness = self });
        self.cpu_reference.harness = self;
        self.cpu_reference.largest_differences = @splat(0);
    }

    fn deinit(self: *ComparedHarness) void {
        self.cpu_reference.compared.deinit(testing.allocator);
    }

    pub fn renderer(self: *ComparedHarness) *OnDirect3D12 {
        return &self.drawing.renderer;
    }

    pub fn text(self: *ComparedHarness) *zui_truetype.Text {
        return &self.drawing.text;
    }

    pub fn reference(self: *ComparedHarness) *MeasuringReference {
        return &self.cpu_reference;
    }

    pub fn beginDraw(self: *ComparedHarness, size: [2]u32) zui.Surface {
        self.size = size;
        const window = self.window orelse return .offscreen(.{ .pixel_size = size, .format = self.format });
        window.resize(size) catch |err| std.debug.panic("the window was not resized: error.{t}", .{err});
        return window.surface(size, self.format);
    }

    pub fn endDraw(self: *ComparedHarness) void {
        const texel_count = @as(usize, self.size[0]) * self.size[1];
        switch (self.format) {
            .sdr => self.drawing.read(std.mem.sliceAsBytes(self.sdr_texels[0..texel_count])),
            .scrgb_fp16 => self.drawing.read(std.mem.sliceAsBytes(self.half_float_texels[0..texel_count])),
        }
    }

    pub fn pixel(self: *ComparedHarness, x: u32, y: u32) zui.Color {
        const texel = self.sdr_texels[@as(usize, y) * self.size[0] + x];
        return .{ .r = texel[0], .g = texel[1], .b = texel[2], .a = texel[3] };
    }

    /// Decoded to linear scRGB with straight alpha, as the CPU reference
    /// reads its own half floats.
    pub fn extendedPixel(self: *ComparedHarness, x: u32, y: u32) zui.ExtendedColor {
        const texel = self.half_float_texels[@as(usize, y) * self.size[0] + x];
        const alpha: f32 = texel[3];
        if (alpha == 0) return .transparent;
        const decode = zui_draw.reference.decode;
        return .linear(decode(texel[0] / alpha), decode(texel[1] / alpha), decode(texel[2] / alpha), alpha);
    }

    pub fn image(self: *ComparedHarness, color: zui.Color) zui_gpu.Image {
        const made = self.drawing.solidImage(color);
        const solid = &self.solid_images[self.solid_image_count];
        solid.* = .{ .texture = made.texture, .texels = @splat(.{ color.r, color.g, color.b, color.a }) };
        self.solid_image_count += 1;
        return made;
    }
};

/// The CPU reference, which also keeps the largest difference between the
/// renderer's pixels and its own at each scale, over the pixels it drew.
const MeasuringReference = struct {
    compared: zui_draw.ConformanceReferenceOf(ComparedHarness.SolidImages),
    harness: *ComparedHarness,
    largest_differences: [zui_testing.reference_scales.len]f32,

    pub fn draw(self: *MeasuringReference, frame: anytype, size: [2]u32, format: zui.OutputFormat) !void {
        try self.compared.draw(frame, size, format);
        const scale_index = for (zui_testing.reference_scales, 0..) |scale, index| {
            if (std.mem.eql(u32, &zui_testing.targetSizeAt(scale), &size)) break index;
        } else unreachable;
        const largest_difference = &self.largest_differences[scale_index];
        for (0..size[1]) |row| for (0..size[0]) |column| {
            const x: u32 = @intCast(column);
            const y: u32 = @intCast(row);
            const kinds, _ = zui_testing.kindsOf(self.compared.kindsAt(x, y));
            if (kinds.count() == 0) continue;
            const found, const expected = switch (format) {
                .sdr => .{ zui_testing.encodedLevels(self.harness.pixel(x, y)), zui_testing.encodedLevels(self.compared.pixel(x, y)) },
                .scrgb_fp16 => .{ zui_testing.encodedLevels(self.harness.extendedPixel(x, y)), zui_testing.encodedLevels(self.compared.extendedPixel(x, y)) },
            };
            largest_difference.* = @max(largest_difference.*, zui_testing.levelDifference(found, expected));
        };
    }

    pub fn pixel(self: *MeasuringReference, x: u32, y: u32) zui.Color {
        return self.compared.pixel(x, y);
    }

    pub fn extendedPixel(self: *MeasuringReference, x: u32, y: u32) zui.ExtendedColor {
        return self.compared.extendedPixel(x, y);
    }

    pub fn kindsAt(self: *const MeasuringReference, x: u32, y: u32) zui_draw.reference.PixelKinds {
        return self.compared.kindsAt(x, y);
    }
};

test {
    _ = solid_material;
}

const conformance: zui_testing.RendererConformance = .{ .gpa = testing.allocator, .io = testing.io };

test "the renderer passes zui's renderer suite on Direct3D 12 into an offscreen surface, drawing backdrop blurs and materials" {
    var drawing: Drawing = undefined;
    try drawing.init();
    defer drawing.deinit();
    var harness: DrawnHarness = .{ .drawing = &drawing };
    try zui_testing.expectRendererConforms(OnDirect3D12, &harness, conformance);
    try testing.expectEqual(0, drawing.renderer.backdrop_blurs_lowered);
    try testing.expectEqual(0, drawing.renderer.gpuDiagnostics().lowered_materials);
    try drawing.expectNoValidationErrors();
}

test "the renderer's pixels on Direct3D 12 are the CPU reference's within its tolerances, at every scale, into .sdr and .scrgb_fp16 offscreen surfaces" {
    var drawing: Drawing = undefined;
    try drawing.init();
    defer drawing.deinit();
    const harness = try testing.allocator.create(ComparedHarness);
    defer testing.allocator.destroy(harness);
    for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| {
        harness.* = .{ .drawing = &drawing, .format = format };
        try harness.init();
        defer harness.deinit();
        try zui_testing.expectRendererConforms(OnDirect3D12, harness, conformance);
        const capabilities = drawing.renderer.gpu.capabilities();
        std.debug.print("{t} on {s}, {t}: the largest difference from the reference, in levels, at each scale of {any}: {any}\n", .{
            capabilities.api, capabilities.adapter, format, zui_testing.reference_scales, harness.cpu_reference.largest_differences,
        });
    }
    try drawing.expectNoValidationErrors();
}

test "the renderer's pixels presented to a Win32 window on Direct3D 12 are the CPU reference's within its tolerances, at every scale, in .sdr and .scrgb_fp16" {
    var window = try Window.open(largest);
    defer window.close();
    var drawing: Drawing = undefined;
    try drawing.initPresentingTo(testing.allocator, window.surface(largest, .sdr));
    defer drawing.deinit();
    const harness = try testing.allocator.create(ComparedHarness);
    defer testing.allocator.destroy(harness);
    for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| {
        harness.* = .{ .drawing = &drawing, .format = format, .window = &window };
        try harness.init();
        defer harness.deinit();
        try zui_testing.expectRendererConforms(OnDirect3D12, harness, conformance);
        const capabilities = drawing.renderer.gpu.capabilities();
        std.debug.print("{t} on {s}, a window in {t}: the largest difference from the reference, in levels, at each scale of {any}: {any}\n", .{
            capabilities.api, capabilities.adapter, format, zui_testing.reference_scales, harness.cpu_reference.largest_differences,
        });
    }
    try testing.expectEqual(0, drawing.renderer.presents_out_of_date);
    try drawing.expectNoValidationErrors();
}

const Ui = zui.Context(DrawnHarness.config);
const window_size: [2]u32 = .{ 96, 64 };

/// A frame of `window_size`: white on its left half, translucent red on
/// its right.
fn twoHalves(ui: *Ui) *const Ui.Frame {
    const half: f32 = @floatFromInt(window_size[0] / 2);
    const height: f32 = @floatFromInt(window_size[1]);
    ui.beginFrame(&.{ .params = .{ .now = .zero, .viewport = .{ @floatFromInt(window_size[0]), height } } });
    ui.open(.{ .layout = .{ .direction = .left_to_right, .sizing = .{ .width = .grow, .height = .grow } } });
    ui.box(.{ .decoration = .{ .background = .white }, .layout = .{ .sizing = .{ .width = .fixed(half), .height = .fixed(height) } } });
    ui.box(.{ .decoration = .{ .background = .rgba(0xff000080) }, .layout = .{ .sizing = .{ .width = .fixed(half), .height = .fixed(height) } } });
    ui.close();
    return ui.endFrame();
}

/// The renderer, started for a window, with the context its frames are
/// declared in, and an allocator that fails once both are made.
const WindowDrawing = struct {
    failing_after_init: std.testing.FailingAllocator,
    drawing: Drawing = undefined,
    ui: Ui = undefined,

    fn init(self: *WindowDrawing, first: zui.Surface) !void {
        self.* = .{ .failing_after_init = .init(testing.allocator, .{}) };
        try self.drawing.initPresentingTo(self.failing_after_init.allocator(), first);
        errdefer self.drawing.deinit();
        self.ui = try .init(testing.allocator, testing.io, &self.drawing.text);
        self.drawing.renderer.clear_color = .black;
        self.failing_after_init.fail_index = self.failing_after_init.alloc_index;
        self.failing_after_init.resize_fail_index = self.failing_after_init.resize_index;
    }

    fn deinit(self: *WindowDrawing) void {
        self.ui.deinit(testing.allocator);
        self.drawing.deinit();
    }

    fn submit(self: *WindowDrawing, surface: zui.Surface) !void {
        const frame = twoHalves(&self.ui);
        defer self.ui.release(frame);
        try frame.diagnostics.check();
        try self.drawing.renderer.zuiSubmit(surface, frame);
        try self.drawing.renderer.diagnostics.check();
    }

    fn presentedCount(self: *WindowDrawing, window: zui.WindowId) u32 {
        return self.drawing.renderer.gpu.backendAt(0).?.presentedCount(self.drawing.renderer.swapchainOf(window).?);
    }

    fn expectNoInducedFailure(self: *const WindowDrawing) !void {
        try testing.expect(!self.failing_after_init.has_induced_failure);
    }
};

test "a second window is attached, drawn and detached, and a window drawn at a new size has its swapchain resized first, all with an allocator that fails after init" {
    var first = try Window.open(window_size);
    defer first.close();
    var second = try Window.open(window_size);
    defer second.close();
    var drawn: WindowDrawing = undefined;
    try drawn.init(first.surface(window_size, .sdr));
    defer drawn.deinit();
    const renderer = &drawn.drawing.renderer;
    var second_surface = second.surface(window_size, .scrgb_fp16);
    second_surface.window = @enumFromInt(1);

    try renderer.zuiAttachSurface(second_surface);
    try renderer.zuiAttachSurface(second_surface);
    try testing.expectEqual(2, renderer.gpu.swapchains.count);
    try drawn.submit(first.surface(window_size, .sdr));
    try drawn.submit(second_surface);
    try testing.expectEqual(1, drawn.presentedCount(.main));
    try testing.expectEqual(1, drawn.presentedCount(second_surface.window));
    var half_floats: [window_size[0] * window_size[1]][4]f16 = undefined;
    try renderer.readFrame(second_surface.window, std.mem.sliceAsBytes(&half_floats));
    try testing.expectEqualSlices(f16, &.{ 1, 1, 1, 1 }, &half_floats[0]);

    renderer.zuiDetachSurface(second_surface);
    try testing.expectEqual(1, renderer.gpu.swapchains.count);
    try testing.expectError(error.NothingDrawn, renderer.readFrame(second_surface.window, std.mem.sliceAsBytes(&half_floats)));

    const larger: [2]u32 = .{ 160, 120 };
    try first.resize(larger);
    try drawn.submit(first.surface(larger, .sdr));
    var resized: [160 * 120][4]u8 = undefined;
    try renderer.readFrame(.main, std.mem.sliceAsBytes(&resized));
    try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, resized[0]);
    try testing.expectEqual(0, renderer.presents_out_of_date);
    try drawn.expectNoInducedFailure();
    try drawn.drawing.expectNoValidationErrors();
}

test "a window's swapchain holds the frame the present pass copied into it, an scRGB one's at the monitor's SDR white" {
    var window = try Window.open(window_size);
    defer window.close();
    var drawn: WindowDrawing = undefined;
    try drawn.init(window.surface(window_size, .sdr));
    defer drawn.deinit();
    const renderer = &drawn.drawing.renderer;
    for ([_]zui.OutputFormat{ .sdr, .scrgb_fp16 }) |format| {
        // Two buffers take turns, so after the second present the one read is the first's, which shows the same frame.
        for (0..2) |_| try drawn.submit(window.surface(window_size, format));
        const backend = renderer.gpu.backendAt(0).?;
        const swapchain = renderer.swapchainOf(.main).?;
        const right_half = window_size[0] - 1;
        switch (format) {
            .sdr => {
                var presented: [window_size[0] * window_size[1]][4]u8 = undefined;
                try backend.readSwapchain(swapchain, .whole(window_size), std.mem.sliceAsBytes(&presented));
                try testing.expectEqual([4]u8{ 255, 255, 255, 255 }, presented[0]);
                try testing.expectEqual([4]u8{ 128, 0, 0, 255 }, presented[right_half]);
            },
            .scrgb_fp16 => {
                var presented: [window_size[0] * window_size[1]][4]f16 = undefined;
                try backend.readSwapchain(swapchain, .whole(window_size), std.mem.sliceAsBytes(&presented));
                const sdr_white: f32 = presented[0][0];
                try testing.expect(sdr_white >= 1);
                try testing.expectEqual(presented[0][0], presented[0][2]);
                try testing.expectEqual(@as(f16, 1), presented[0][3]);
                const red: f32 = presented[right_half][0];
                try testing.expectApproxEqRel(zui_draw.reference.decode(128.0 / 255.0) * sdr_white, red, 0.01);
                std.debug.print("an scRGB window's white was presented at {d} times scRGB's 1.0\n", .{sdr_white});
            },
        }
    }
    try drawn.expectNoInducedFailure();
    try drawn.drawing.expectNoValidationErrors();
}

test "a present that finds its window resized is answered by resizing the swapchain and presenting again, and a window gone is error.SurfaceLost" {
    var window = try Window.open(window_size);
    defer window.close();
    var drawn: WindowDrawing = undefined;
    try drawn.init(window.surface(window_size, .sdr));
    defer drawn.deinit();
    const renderer = &drawn.drawing.renderer;
    try drawn.submit(window.surface(window_size, .sdr));
    try testing.expectEqual(1, drawn.presentedCount(.main));

    try window.resize(.{ 200, 150 });
    try drawn.submit(window.surface(window_size, .sdr));
    try testing.expectEqual(1, renderer.presents_out_of_date);
    try testing.expectEqual(3, drawn.presentedCount(.main));
    try drawn.submit(window.surface(window_size, .sdr));
    try testing.expectEqual(1, renderer.presents_out_of_date);

    const gone = window.surface(window_size, .sdr);
    window.destroy();
    try testing.expectError(error.SurfaceLost, drawn.submit(gone));
    renderer.zuiDetachSurface(gone);
    try testing.expectEqual(0, renderer.gpu.swapchains.count);
    try drawn.expectNoInducedFailure();
    try drawn.drawing.expectNoValidationErrors();
}

/// A Win32 window of a class of its own, never shown, which
/// DirectComposition composes all the same.
const Window = struct {
    handle: ?*anyopaque,
    instance: ?*anyopaque,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_gpu_renderer_conformance");
    const popup_style = 0x80000000;

    /// Skips the test, saying why, on any system but Windows.
    fn open(size: [2]u32) !Window {
        if (!is_windows) {
            std.debug.print("skipped, as a Win32 window is Windows' own\n", .{});
            return error.SkipZigTest;
        }
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        // A second window of the class finds it registered already.
        _ = user32.RegisterClassExW(&class);
        const handle = user32.CreateWindowExW(0, class_name, class_name, popup_style, 0, 0, @intCast(size[0]), @intCast(size[1]), null, null, instance, null) orelse return error.WindowNotMade;
        return .{ .handle = handle, .instance = instance };
    }

    fn surface(window: *const Window, size: [2]u32, format: zui.OutputFormat) zui.Surface {
        return .{ .window = .main, .pixel_size = size, .scale = 1, .format = format, .path = .{ .native_window = .{ .win32 = .{ .hwnd = window.handle.? } } } };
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

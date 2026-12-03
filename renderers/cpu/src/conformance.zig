const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const zui_glyphs = @import("zui_glyphs");
const zui_testing = @import("zui_testing");
const zui_draw = @import("zui_draw");
const zui_cpu_renderer = @import("zui_cpu_renderer");
const test_card = @import("zui_test_card");
const headless = @import("test_card_headless");
const approved = @import("test_card_approved_images");

const testing = std.testing;
const is_windows = builtin.os.tag == .windows;
const card_size = test_card.window_size;

/// A Win32 window of a class of its own, never shown.
const Window = struct {
    handle: ?*anyopaque,
    instance: ?*anyopaque,

    const class_name = std.unicode.utf8ToUtf16LeStringLiteral("zui_cpu_renderer_conformance");
    const popup_style = 0x80000000;

    /// Skips the test, saying why, on any system but Windows.
    fn open(size: [2]u32) !Window {
        if (!is_windows) {
            std.debug.print("skipped, as a Win32 window is Windows' own\n", .{});
            return error.SkipZigTest;
        }
        const instance = user32.GetModuleHandleW(null);
        const class: user32.WindowClass = .{ .lpfnWndProc = user32.DefWindowProcW, .hInstance = instance, .lpszClassName = class_name };
        if (user32.RegisterClassExW(&class) == 0) return error.WindowClassNotRegistered;
        errdefer _ = user32.UnregisterClassW(class_name, instance);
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
    }

    fn close(window: *Window) void {
        if (!is_windows) unreachable;
        if (window.handle) |handle| if (user32.IsWindow(handle) != 0) window.destroy();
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
    extern "user32" fn IsWindow(window: ?*anyopaque) callconv(.winapi) i32;
    extern "user32" fn DefWindowProcW(window: *anyopaque, message: u32, w_param: usize, l_param: isize) callconv(.winapi) isize;
    extern "user32" fn SetWindowPos(window: *anyopaque, insert_after: ?*anyopaque, x: i32, y: i32, width: i32, height: i32, flags: u32) callconv(.winapi) i32;
} else struct {};

const CardRenderer = zui_cpu_renderer.RendererWith(.{ .target_size_limit = card_size });
const CardHarness = headless.Harness(CardRenderer);

/// The test card's scenes, drawn by `CardRenderer` into `window`.
/// It keeps pointers into itself, so it is initialized where it stays.
const CardInWindow = struct {
    harness: CardHarness = .{},
    renderer: CardRenderer = undefined,

    fn init(card: *CardInWindow, gpa: std.mem.Allocator, renderer_gpa: std.mem.Allocator, window: *const Window) !void {
        card.* = .{};
        try card.harness.init(gpa, testing.io);
        errdefer card.harness.deinit();
        try card.renderer.init(.{ .gpa = renderer_gpa, .io = testing.io, .surface = window.surface(card_size, .sdr) }, &card.harness.text);
        card.renderer.clear_color = card.harness.card.background();
    }

    fn deinit(card: *CardInWindow) void {
        card.renderer.deinit();
        card.harness.deinit();
    }

    fn present(card: *CardInWindow, scene: test_card.Scene, surface: zui.Surface) !void {
        const frame = card.harness.heldFrame(scene);
        defer card.harness.ui.release(frame);
        try frame.diagnostics.check();
        try card.renderer.zuiSubmit(surface, frame);
        try card.renderer.diagnostics.check();
    }
};

/// Null when what the renderer presented is `scene`'s approved image,
/// pixel for pixel; otherwise how many pixels differ and the first.
fn differenceFromApproved(renderer: *CardRenderer, approved_png: []const u8) !?struct { count: usize, first: [2]u32 } {
    const decoded = try zui_draw.png.read(testing.allocator, approved_png);
    defer decoded.deinit(testing.allocator);
    const expected = decoded.pixels();
    try testing.expectEqual(card_size, renderer.drawnSize());
    try testing.expectEqual(card_size, [2]u32{ expected.width, expected.height });
    var count: usize = 0;
    var first: [2]u32 = .{ 0, 0 };
    for (renderer.drawnTexels(), expected.texels, 0..) |presented, wanted, index| {
        if (std.mem.eql(u8, &presented, &wanted)) continue;
        if (count == 0) first = .{ @intCast(index % card_size[0]), @intCast(index / card_size[0]) };
        count += 1;
    }
    return if (count == 0) null else .{ .count = count, .first = first };
}

/// What the renderer presented, `drawn` pixels, is the top-left of
/// `expected`, pixel for pixel: the scene, its layout at the card's size,
/// kept as far as the window reaches.
fn expectApprovedFromTopLeft(renderer: *CardRenderer, expected: zui_draw.png.Pixels, drawn: [2]u32) !void {
    const presented = renderer.drawnTexels();
    for (0..drawn[1]) |row| {
        const presented_row = presented[row * drawn[0] ..][0..drawn[0]];
        const expected_row = expected.texels[row * expected.width ..][0..drawn[0]];
        try testing.expectEqualSlices([4]u8, expected_row, presented_row);
    }
}

test "every scene of the test card, presented into a window through GDI, is its approved image, pixel for pixel" {
    var window = try Window.open(card_size);
    defer window.close();
    const card = try testing.allocator.create(CardInWindow);
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.allocator, &window);
    defer card.deinit();
    var failed = false;
    inline for (comptime std.enums.values(test_card.Scene)) |scene| {
        try card.present(scene, window.surface(card_size, .sdr));
        if (try differenceFromApproved(&card.renderer, approved.of(@tagName(scene)))) |difference| {
            failed = true;
            std.debug.print("the test card's {t} scene, presented into a window, differs from its approved image in {d} pixels, first at ({d}, {d})\n", .{ scene, difference.count, difference.first[0], difference.first[1] });
        }
    }
    if (failed) return error.TestUnexpectedResult;
    try testing.expectEqual(std.enums.values(test_card.Scene).len, card.renderer.presentation.presented_frames);
}

test "a window resized, past the size reserved and back, is drawn at each size the host gives, allocating nothing after init" {
    var window = try Window.open(card_size);
    defer window.close();
    var failing: std.testing.FailingAllocator = .init(testing.allocator, .{});
    const card = try testing.allocator.create(CardInWindow);
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, failing.allocator(), &window);
    defer card.deinit();
    const allocations_at_init = failing.allocations;
    const last_scene = comptime std.enums.values(test_card.Scene)[std.enums.values(test_card.Scene).len - 1];
    const approved_last = try zui_draw.png.read(testing.allocator, approved.of(@tagName(last_scene)));
    defer approved_last.deinit(testing.allocator);

    inline for (comptime std.enums.values(test_card.Scene)) |scene| try card.present(scene, window.surface(card_size, .sdr));
    const sizes = [_][2]u32{ .{ 320, 200 }, .{ card_size[0] + 64, card_size[1] + 32 }, card_size };
    for (sizes) |size| {
        try window.resize(size);
        try card.present(last_scene, window.surface(size, .sdr));
        const drawn: [2]u32 = .{ @min(size[0], card_size[0]), @min(size[1], card_size[1]) };
        try testing.expectEqual(drawn, card.renderer.drawnSize());
        try expectApprovedFromTopLeft(&card.renderer, approved_last.pixels(), drawn);
    }
    try testing.expectEqual(1, card.renderer.presentation.cropped_frames);
    try card.present(last_scene, window.surface(card_size, .scrgb_fp16));
    try testing.expectEqual(1, card.renderer.presentation.sdr_in_place_of_scrgb);
    try expectApprovedFromTopLeft(&card.renderer, approved_last.pixels(), card_size);
    try testing.expectEqual(allocations_at_init, failing.allocations);
}

test "a window destroyed is a surface lost, and a window of no size is drawn not at all" {
    var window = try Window.open(card_size);
    defer window.close();
    const card = try testing.allocator.create(CardInWindow);
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.allocator, &window);
    defer card.deinit();
    try card.present(.rest, window.surface(.{ 0, 0 }, .sdr));
    try testing.expectEqual(0, card.renderer.presentation.presented_frames);
    try card.present(.rest, window.surface(card_size, .sdr));
    try testing.expectEqual(1, card.renderer.presentation.presented_frames);
    window.destroy();
    try testing.expectError(error.SurfaceLost, card.present(.rest, window.surface(card_size, .sdr)));
    try testing.expectEqual(1, card.renderer.presentation.presented_frames);
}

const SuiteRenderer = zui_cpu_renderer.RendererWith(.{ .target_size_limit = zui_testing.largest_reference_target, .images = .{ .count = 2, .texels = 16 } });

/// The renderer suite's frames presented into `window`, resized to each
/// size the suite draws, read back as presented and compared with the
/// reference. It keeps pointers into itself, so it is initialized where it
/// stays.
const WindowHarness = struct {
    pub const config: zui.Config = .{
        .Text = zui_testing.FixedMetricsText(u16),
        .commands = SuiteRenderer.zui_commands,
        .ImageHandle = SuiteRenderer.ImageHandle,
    };

    window: *const Window,
    measuring: zui_testing.FixedMetricsText(u16) = .{},
    boxes: zui_glyphs.testing.BoxFonts = .{},
    drawn: SuiteRenderer = undefined,
    cpu_reference: zui_draw.ConformanceReferenceOf(zui_cpu_renderer.ImageTable) = undefined,
    image_made: ?SuiteRenderer.ImageHandle = null,

    fn init(harness: *WindowHarness, gpa: std.mem.Allocator, window: *const Window) !void {
        harness.* = .{ .window = window };
        try harness.drawn.init(.{ .gpa = gpa, .io = testing.io, .surface = window.surface(card_size, .sdr) }, &harness.boxes);
        errdefer harness.drawn.deinit();
        try harness.cpu_reference.init(gpa, &harness.boxes, zui_testing.largest_reference_target, harness.drawn.images);
    }

    fn deinit(harness: *WindowHarness, gpa: std.mem.Allocator) void {
        harness.cpu_reference.deinit(gpa);
        harness.drawn.deinit();
    }

    pub fn renderer(harness: *WindowHarness) *SuiteRenderer {
        return &harness.drawn;
    }

    pub fn text(harness: *WindowHarness) *zui_testing.FixedMetricsText(u16) {
        return &harness.measuring;
    }

    pub fn reference(harness: *WindowHarness) *zui_draw.ConformanceReferenceOf(zui_cpu_renderer.ImageTable) {
        return &harness.cpu_reference;
    }

    pub fn beginDraw(harness: *WindowHarness, size: [2]u32) zui.Surface {
        harness.window.resize(size) catch |err| std.debug.panic("the window was not resized to {any}: {t}", .{ size, err });
        return harness.window.surface(size, .sdr);
    }

    pub fn pixel(harness: *WindowHarness, x: u32, y: u32) zui.Color {
        return harness.drawn.pixel(x, y);
    }

    pub fn image(harness: *WindowHarness, color: zui.Color) SuiteRenderer.ImageHandle {
        if (harness.image_made) |made| harness.drawn.destroyImage(made);
        const rgba = [4]u8{ color.r, color.g, color.b, color.a };
        harness.image_made = harness.drawn.makeImage(.{ .size = .{ 1, 1 }, .rgba = &rgba }) catch unreachable;
        return harness.image_made.?;
    }
};

test "the renderer keeps the renderer contract presenting into a window, compared with the CPU reference at every scale" {
    var window = try Window.open(card_size);
    defer window.close();
    const harness = try testing.allocator.create(WindowHarness);
    defer testing.allocator.destroy(harness);
    try harness.init(testing.allocator, &window);
    defer harness.deinit(testing.allocator);
    try zui_testing.expectRendererConforms(SuiteRenderer, harness, .{ .gpa = testing.allocator, .io = testing.io });
    try testing.expect(harness.drawn.presentation.presented_frames > 0);
}

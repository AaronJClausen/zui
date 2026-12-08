const std = @import("std");
const test_card = @import("zui_test_card");
const test_card_headless = @import("test_card_headless");
const zui_webgl = @import("zui_webgl");
const browser = @import("browser.zig");
const image_frame = @import("image_frame.zig");

comptime {
    _ = browser;
}

pub const std_options = browser.std_options;

var image_ui: ?image_frame.ImageUi = null;

export fn zuiWebDrawImageFrame() bool {
    drawImageFrame() catch |err| {
        browser.last_error = err;
        return false;
    };
    return true;
}

fn drawImageFrame() !void {
    const drawing = &(browser.renderer orelse return error.NoCanvasAttached);
    if (image_ui == null) image_ui = try .init(std.heap.wasm_allocator, .failing);
    const image = try drawing.makeImage(.{ .size = image_frame.image_size, .rgba = std.mem.sliceAsBytes(&image_frame.texels) });
    defer drawing.destroyImage(image);
    const frame = image_frame.declare(&image_ui.?, image);
    defer image_ui.?.release(frame);
    const pixel_size: [2]u32 = .{ @intFromFloat(image_frame.viewport[0]), @intFromFloat(image_frame.viewport[1]) };
    try drawing.zuiSubmit(browser.canvasSurface(browser.attached_canvas, pixel_size, 1), frame);
}

var card: test_card_headless.Harness(zui_webgl.Renderer) = .{};

export fn zuiWebAttachCanvasToTestCard(canvas: u32) bool {
    card.init(std.heap.wasm_allocator, .failing) catch |err| {
        browser.last_error = err;
        return false;
    };
    return browser.attachCanvas(canvas, &card.text);
}

export fn zuiWebDrawTestCardScene(scene: u32) bool {
    drawTestCardScene(@enumFromInt(scene)) catch |err| {
        browser.last_error = err;
        return false;
    };
    return true;
}

fn drawTestCardScene(scene: test_card.Scene) !void {
    const drawing = &(browser.renderer orelse return error.NoCanvasAttached);
    const frame = card.heldFrame(scene);
    defer card.ui.release(frame);
    try frame.diagnostics.check();
    try drawing.zuiSubmit(browser.canvasSurface(browser.attached_canvas, test_card.window_size, 1), frame);
}

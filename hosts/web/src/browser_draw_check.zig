const std = @import("std");
const browser = @import("browser.zig");
const image_frame = @import("image_frame.zig");

comptime {
    _ = browser;
}

pub const std_options = browser.std_options;

var image_ui: ?image_frame.ImageUi = null;

/// Draws `image_frame`'s frame on the canvas the client attached, its
/// image made from `image_frame.texels`, and presents it: false, drawing
/// nothing, before the canvas or when the image or the frame was refused,
/// as `zuiWebErrorName` says.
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

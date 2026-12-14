const std = @import("std");
const zui_gpu = @import("zui_gpu");
const zui_gpu_gl = @import("zui_gpu_gl");
const test_card = @import("zui_gpu_test_card");

const testing = std.testing;

test "every scene of the test card, drawn by OpenGL, is its approved image within the reference's tolerance for each kind" {
    try expectEveryScene(zui_gpu_gl.OpenGl);
}

test "every scene of the test card, drawn by OpenGL ES, is its approved image within the reference's tolerance for each kind" {
    try expectEveryScene(zui_gpu_gl.OpenGlEs);
}

/// Skipped where EGL has no device, and for OpenGL ES where the display
/// has no ES context.
fn hasNoDevice(api: zui_gpu.Api, err: anyerror) bool {
    return test_card.noDevice(api, err) or (api == .opengl_es and err == error.FeatureMissing);
}

fn expectEveryScene(comptime Backend: type) !void {
    const card = try testing.allocator.create(test_card.CardOn(Backend, .{ .validation = false, .skips = hasNoDevice }));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .texture);
    defer card.deinit(testing.allocator);
    try card.expectEveryScene(testing.allocator, .failing_scenes);
}

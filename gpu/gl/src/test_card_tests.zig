const std = @import("std");
const zui_gpu = @import("zui_gpu");
const zui_gpu_gl = @import("zui_gpu_gl");
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");

const testing = std.testing;

test "every scene of the test card, drawn by OpenGL, is its approved image within the reference's tolerance for each kind" {
    try expectEveryScene(zui_gpu_gl.OpenGl);
}

test "every scene of the test card, drawn by OpenGL ES, is its approved image within the reference's tolerance for each kind" {
    try expectEveryScene(zui_gpu_gl.OpenGlEs);
}

fn expectEveryScene(comptime Backend: type) !void {
    const card = try testing.allocator.create(card_drawing.CardOn(Backend));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .texture);
    defer card.deinit(testing.allocator);
    const draws = try testing.allocator.alloc(zui_gpu.Draw, card_drawing.scene_capacities.batches);
    defer testing.allocator.free(draws);
    var failed = false;
    inline for (comptime std.enums.values(card_drawing.Scene)) |scene| {
        try card.draw(scene, draws);
        const distance = try card.distanceFromApproved(testing.allocator, approved.of(@tagName(scene)));
        if (!distance.passes()) failed = true;
        if (failed or report_distances) distance.report(scene, card.backend.zuiCapabilities());
    }
    if (failed) return error.TestUnexpectedResult;
}

/// Prints each scene's distance from its approved image, which a
/// passing test otherwise keeps quiet.
const report_distances = false;

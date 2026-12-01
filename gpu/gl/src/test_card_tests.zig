const std = @import("std");
const zui_gpu = @import("zui_gpu");
const approved = @import("test_card_approved_images");
const card_drawing = @import("card_drawing.zig");

const testing = std.testing;

test "every scene of the test card, drawn by OpenGL, is its approved image within the reference's tolerance for each kind" {
    const card = try testing.allocator.create(card_drawing.CardOnOpenGl);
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
        if (failed or report_distances) distance.report(scene, card.backend.zuiCapabilities().adapter);
    }
    if (failed) return error.TestUnexpectedResult;
}

/// Prints each scene's distance from its approved image, which a
/// passing test otherwise keeps quiet.
const report_distances = false;

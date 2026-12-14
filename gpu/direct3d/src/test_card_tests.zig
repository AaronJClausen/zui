const std = @import("std");
const zui_gpu_direct3d = @import("zui_gpu_direct3d");
const test_card = @import("zui_gpu_test_card");

const testing = std.testing;

test "every scene of the test card, drawn by Direct3D 12, is its approved image within the reference's tolerance for each kind" {
    const card = try testing.allocator.create(test_card.CardOn(zui_gpu_direct3d.Direct3D12, .{}));
    defer testing.allocator.destroy(card);
    try card.init(testing.allocator, testing.io, .texture);
    defer card.deinit(testing.allocator);
    try card.expectEveryScene(testing.allocator, .failing_scenes);
}
